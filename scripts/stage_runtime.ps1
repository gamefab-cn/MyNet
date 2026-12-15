param(
    [ValidateSet('Debug', 'Release')]
    [string]$Configuration = 'Release'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$runtime = Join-Path $root 'tooling\runtime'
$exeDir = Join-Path $root "build\windows\x64\runner\$Configuration"
if (-not (Test-Path $exeDir)) {
    throw "Flutter build directory not found: $exeDir. Run flutter build windows --$($Configuration.ToLower()) first."
}
if (-not (Test-Path (Join-Path $runtime '云梭助手.exe'))) {
    & (Join-Path $PSScriptRoot 'prepare_runtime.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Preparing runtime failed' }
}

Copy-Item (Join-Path $runtime '云梭助手.exe') (Join-Path $exeDir '云梭助手.exe') -Force
$legacyHelper = Join-Path $exeDir 'mynet-helper.exe'
if (Test-Path $legacyHelper) { Remove-Item $legacyHelper -Force }
$coreTarget = Join-Path $exeDir 'core'
New-Item -ItemType Directory -Force -Path $coreTarget | Out-Null
foreach ($name in @('sing-box.exe', 'libcronet.dll', 'wintun.dll', 'mihomo.exe', 'sing-box.LICENSE.txt', 'wintun.LICENSE.txt', 'mihomo.LICENSE.txt')) {
    if (-not (Test-Path (Join-Path $runtime "core\$name"))) { continue }
    Copy-Item (Join-Path $runtime "core\$name") (Join-Path $coreTarget $name) -Force
}
Write-Host "Staged core and 云梭助手.exe into: $exeDir"
