; Instalador do indicador de bateria: por usuário, sem pedir admin.
; A versão chega por /DMyVersion=x.y.z (scripts/release.ps1).
#ifndef MyVersion
  #define MyVersion "0.0.0"
#endif

; O indicador roda num PowerShell sem janela (conhost --headless). -ExecutionPolicy Bypass vale só
; para este processo: não muda a política do usuário. Aspas dobradas porque o valor vai entre aspas.
#define MyLaunchArgs '--headless ""{sys}\WindowsPowerShell\v1.0\powershell.exe"" -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File ""{app}\bateria-bandeja.ps1""'
; Menu Iniciar e fim da instalação: abre o painel (se já estiver rodando, pede à cópia aberta).
#define MyOpenArgs MyLaunchArgs + ' -Abrir'

[Setup]
AppId={{4F2B8C1D-7E3A-4B9F-A6D5-2C8E1F0B3A7D}
AppName=Bateria na Bandeja
AppVersion={#MyVersion}
AppVerName=Bateria na Bandeja {#MyVersion}
VersionInfoVersion={#MyVersion}
AppPublisher=L-Vasconcelos
AppPublisherURL=https://github.com/L-Vasconcelos/bateria-status
AppSupportURL=https://github.com/L-Vasconcelos/bateria-status/issues
DefaultDirName={localappdata}\Programs\BateriaBandeja
DefaultGroupName=Bateria na Bandeja
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; conhost --headless existe a partir do Windows 10 1809
MinVersion=10.0.17763
OutputDir=..\dist
OutputBaseFilename=BateriaBandeja-Setup-{#MyVersion}
SetupIconFile=icone.ico
UninstallDisplayIcon={app}\icone.ico
UninstallDisplayName=Bateria na Bandeja
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; O indicador aberto é fechado pelo [Code] abaixo, depois da confirmação.
CloseApplications=no
RestartApplications=no

[Languages]
Name: "ptbr"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "startup"; Description: "Iniciar junto com o Windows"

[Files]
Source: "..\bateria-bandeja.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\bateria.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "icone.ico"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\Bateria na Bandeja"; Filename: "{sys}\conhost.exe"; Parameters: "{#MyOpenArgs}"; WorkingDir: "{app}"; IconFilename: "{app}\icone.ico"; Comment: "Bateria do teclado e do mouse na barra de tarefas"
; Mesmo nome do atalho criado pelo instalar.ps1: instalar por cima substitui em vez de duplicar.
Name: "{userstartup}\BateriaBandeja"; Filename: "{sys}\conhost.exe"; Parameters: "{#MyLaunchArgs}"; WorkingDir: "{app}"; IconFilename: "{app}\icone.ico"; Comment: "Bateria do teclado e do mouse na barra de tarefas"; Tasks: startup

[Run]
Filename: "{sys}\conhost.exe"; Parameters: "{#MyOpenArgs}"; WorkingDir: "{app}"; Description: "Abrir o indicador agora"; Flags: nowait postinstall skipifsilent runhidden

[UninstallDelete]
Type: files; Name: "{userstartup}\BateriaBandeja.lnk"
Type: filesandordirs; Name: "{app}"

[Code]
// Fecha o indicador aberto (qualquer PowerShell rodando bateria-bandeja.ps1) para poder
// substituir/remover os arquivos. Não há estado salvo a perder.
procedure CloseIndicador();
var
  ResultCode: Integer;
begin
  Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoProfile -NonInteractive -Command "Get-CimInstance Win32_Process | ' +
    'Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like ''*bateria-bandeja.ps1*'' } | ' +
    'ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Sleep(500);
end;

// Chamado depois que o usuário clica em Instalar (cancelar antes não fecha nada).
function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  CloseIndicador();
  Result := '';
end;

// Chamado depois da confirmação da desinstalação, antes de remover os arquivos.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
    CloseIndicador();
end;
