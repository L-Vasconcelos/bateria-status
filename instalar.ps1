# Instala o indicador de bateria: cria o atalho de inicializacao e abre o programa.
# Usa a pasta onde este arquivo esta. Nao pede administrador e nao altera a politica de execucao.
$ErrorActionPreference = 'Stop'

function Stop-Instalacao([string]$mensagem) {
    Write-Host ''
    Write-Host "NAO INSTALADO: $mensagem" -ForegroundColor Yellow
    Write-Host 'Veja o arquivo LEIA-ME.txt.'
    exit 1
}

$programa = Join-Path $PSScriptRoot 'bateria-bandeja.ps1'
if (-not (Test-Path -LiteralPath $programa)) {
    Stop-Instalacao 'o arquivo bateria-bandeja.ps1 nao esta nesta pasta.'
}

# O atalho abre um PowerShell novo, entao uma liberacao valida so nesta janela nao basta
$regra = Get-ExecutionPolicy -List |
    Where-Object { "$($_.Scope)" -ne 'Process' -and "$($_.ExecutionPolicy)" -ne 'Undefined' } |
    Select-Object -First 1
$politica = 'Restricted'
if ($regra) { $politica = "$($regra.ExecutionPolicy)" }
if ($politica -eq 'Restricted' -or $politica -eq 'AllSigned') {
    Stop-Instalacao "a politica de execucao do PowerShell ($politica) impede o programa de abrir com o Windows."
}

# Arquivo marcado como vindo da internet seria barrado na inicializacao
if ($politica -eq 'RemoteSigned' -and (Get-Item -LiteralPath $programa -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue)) {
    Stop-Instalacao 'o Windows marcou bateria-bandeja.ps1 como bloqueado.'
}

# Cria (ou atualiza) o atalho na pasta Inicializar
$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$atalho = Join-Path ([Environment]::GetFolderPath('Startup')) 'BateriaBandeja.lnk'
$s = (New-Object -ComObject WScript.Shell).CreateShortcut($atalho)
# conhost --headless: roda sem abrir janela do Terminal
$s.TargetPath = Join-Path $env:SystemRoot 'System32\conhost.exe'
$s.Arguments = "--headless `"$powershell`" -NoProfile -STA -WindowStyle Hidden -File `"$programa`""
$s.WorkingDirectory = $PSScriptRoot
$s.WindowStyle = 7
$s.Description = 'Bateria do teclado e do mouse na barra de tarefas'
$s.Save()
Write-Host "Atalho criado: $atalho"

function Get-Indicador {
    @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*-File*bateria-bandeja.ps1*' })
}

# Fecha uma copia ja aberta e abre pelo atalho, como o Windows fara
foreach ($p in (Get-Indicador)) {
    Stop-Process -Id $p.ProcessId -Confirm:$false
    Wait-Process -Id $p.ProcessId -Timeout 10 -ErrorAction SilentlyContinue
}
Start-Process explorer.exe "`"$atalho`""

Write-Host 'Abrindo o indicador...'
$limite = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $limite -and (Get-Indicador).Count -eq 0) { Start-Sleep -Milliseconds 500 }
Start-Sleep -Seconds 10   # confirma que nao fechou logo depois de abrir

if ((Get-Indicador).Count -eq 0) {
    Write-Host ''
    Write-Host 'O atalho foi criado, mas o indicador nao ficou aberto.' -ForegroundColor Yellow
    Write-Host 'Veja o arquivo LEIA-ME.txt.'
    exit 1
}

Write-Host ''
Write-Host 'Indicador aberto. Confira as baterias ao lado da seta ^ na barra de tarefas.' -ForegroundColor Green
Write-Host 'Nao mova nem renomeie esta pasta. Se mover, execute instalar.ps1 de novo.'
