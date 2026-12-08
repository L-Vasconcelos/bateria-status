# Release do indicador: instalador -> (release no GitHub).
# Uso:  powershell -File scripts/release.ps1 -Version 0.1.0
#       powershell -File scripts/release.ps1 -Version 0.1.0 -Publish   (cria a release no GitHub com o instalador)
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$Version,
    [switch]$Publish   # sem esta flag nada é enviado ao GitHub
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $repo 'dist'

$iscc = @(
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
    'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
    'C:\Program Files\Inno Setup 6\ISCC.exe'
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'ISCC.exe (Inno Setup 6) não encontrado. Instale com: winget install JRSoftware.InnoSetup --scope user' }

# 1) Instalador
New-Item -ItemType Directory -Force $dist | Out-Null
Get-ChildItem "$dist\*.exe" -ErrorAction SilentlyContinue | Remove-Item -Force
& $iscc /Q (Join-Path $repo 'installer\BateriaBandeja.iss') "/DMyVersion=$Version"
if ($LASTEXITCODE) { throw 'ISCC falhou' }
$setup = Join-Path $dist "BateriaBandeja-Setup-$Version.exe"
Write-Host ('OK -> {0} ({1:N1} MB)' -f $setup, ((Get-Item $setup).Length / 1MB))

# 2) Release no GitHub (só com -Publish)
if ($Publish) {
    gh release create "v$Version" $setup --title "Bateria na Bandeja $Version" --notes "Instalador do indicador de bateria Bluetooth para Windows 10/11."
} else {
    Write-Host "DRY-RUN: nada enviado. Confira $dist e rode de novo com -Publish." -ForegroundColor Yellow
}
