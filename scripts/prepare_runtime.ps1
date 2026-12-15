param(
    [switch]$SkipHelperBuild
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$runtime = Join-Path $root 'tooling\runtime'
$coreDir = Join-Path $runtime 'core'
New-Item -ItemType Directory -Force -Path $coreDir | Out-Null

$singBox = Join-Path $root 'tooling\sing-box-1.14.9\sing-box-1.14.9-windows-amd64\sing-box.exe'
$libcronet = Join-Path $root 'tooling\sing-box-1.14.9\sing-box-1.14.9-windows-amd64\libcronet.dll'
$wintun = Join-Path $root 'tooling\wintun\wintun\bin\amd64\wintun.dll'
$mihomo = Join-Path $root 'tooling\mihomo-1.19.35\mihomo-windows-amd64-compatible.exe'
$mihomoLicense = Join-Path $root 'tooling\mihomo-1.19.35\LICENSE'
$singBoxLicense = Join-Path $root 'tooling\sing-box-1.14.9\sing-box-1.14.9-windows-amd64\LICENSE'
$wintunLicense = Join-Path $root 'tooling\wintun\wintun\LICENSE.txt'
foreach ($file in @($singBox, $libcronet, $wintun, $mihomo)) {
    if (-not (Test-Path $file)) {
        throw "Missing runtime file: $file"
    }
}

Copy-Item $singBox (Join-Path $coreDir 'sing-box.exe') -Force
Copy-Item $libcronet (Join-Path $coreDir 'libcronet.dll') -Force
Copy-Item $wintun (Join-Path $coreDir 'wintun.dll') -Force
Copy-Item $mihomo (Join-Path $coreDir 'mihomo.exe') -Force
if (Test-Path $singBoxLicense) {
    Copy-Item $singBoxLicense (Join-Path $coreDir 'sing-box.LICENSE.txt') -Force
}
if (Test-Path $wintunLicense) {
    Copy-Item $wintunLicense (Join-Path $coreDir 'wintun.LICENSE.txt') -Force
}
if (Test-Path $mihomoLicense) {
    Copy-Item $mihomoLicense (Join-Path $coreDir 'mihomo.LICENSE.txt') -Force
}

if (-not $SkipHelperBuild) {
    Push-Location (Join-Path $root 'helper')
    try {
        $tmpExe = Join-Path $runtime 'helper-build.tmp.exe'
        $helperExe = Join-Path $runtime '云梭助手.exe'
        $legacyHelperExe = Join-Path $runtime 'mynet-helper.exe'
        if (Test-Path $tmpExe) { Remove-Item $tmpExe -Force }
        dart compile exe bin/main.dart -o $tmpExe 2>&1 | Select-Object -Last 3
        if ($LASTEXITCODE -ne 0) { throw '云梭助手.exe 编译失败' }
        Move-Item $tmpExe $helperExe -Force
        if (Test-Path $legacyHelperExe) { Remove-Item $legacyHelperExe -Force }
    } finally {
        Pop-Location
    }
}

$hash = (Get-FileHash (Join-Path $coreDir 'sing-box.exe') -Algorithm SHA256).Hash.ToLower()
Set-Content -Path (Join-Path $runtime 'runtime-version.txt') -Encoding ASCII -Value @(
    'sing-box 1.14.9'
    "sing-box.exe sha256=$hash"
    'mihomo 1.19.35 windows-amd64-compatible (upstream adapter for SSR / Hysteria v1)'
    'wintun 0.14.1 (sha256 07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51)'
)
Write-Host "Runtime prepared: $runtime"
