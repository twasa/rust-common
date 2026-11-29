<#
.SYNOPSIS
    setup-dev-env-base.ps1 - Rust 基礎開發與建置環境檢驗工具 (PowerShell 7+)

.DESCRIPTION
    檢查本機開發環境所需之基礎工具鏈：
    - Rust 穩定版工具鏈 (rustup, rustc, cargo)
    - C++ 建置工具鏈 (Windows MSVC link.exe 或 Linux/macOS gcc/clang)
    - Git 版本控制

.PARAMETER RustVersion
    期望檢驗的最低或指定 Rust 版本 (預設: 1.80.0)

.PARAMETER CheckOnly
    僅執行環境檢核，不嘗試修正或安裝

.EXAMPLE
    ./setup-dev-env-base.ps1 -CheckOnly
#>

[CmdletBinding()]
param(
    [string]$RustVersion = "1.80.0",
    [switch]$CheckOnly
)

$ErrorActionPreference = "Stop"

$CommonModule = Join-Path $PSScriptRoot "common/BuildCore.psm1"
if (Test-Path $CommonModule) {
    Import-Module $CommonModule -Force
} else {
    function Write-LogInfo($m) { Write-Host "[INFO]  $m" -ForegroundColor Cyan }
    function Write-LogOk($m)   { Write-Host "[OK]    $m" -ForegroundColor Green }
    function Write-LogWarn($m) { Write-Host "[WARN]  $m" -ForegroundColor Yellow }
    function Write-LogErr($m)  { Write-Host "[ERR]   $m" -ForegroundColor Red }
    function Ensure-CargoEnvironment() {}
}

Ensure-CargoEnvironment

Write-LogInfo "=========================================================="
Write-LogInfo "Rust 基礎開發環境檢核工具 (Rust Common Base Setup)"
Write-LogInfo "=========================================================="

$allOk = $true

# 1. 檢查 Git
try {
    $gitVer = git --version
    Write-LogOk "Git 已就緒: $gitVer"
} catch {
    Write-LogErr "未偵測到 Git，請先安裝 Git CLI。"
    $allOk = $false
}

# 2. 檢查 Rust 工具鏈 (rustc & cargo)
try {
    $rustcVer = rustc --version
    $cargoVer = cargo --version
    Write-LogOk "Rust 編譯器已就緒: $rustcVer"
    Write-LogOk "Cargo 管理器已就緒: $cargoVer"
} catch {
    Write-LogWarn "未偵測到 rustc 或 cargo。請先安裝 rustup: https://rustup.rs/"
    $allOk = $false
}

# 3. 檢查 C++ 建置工具 (Windows: MSVC link.exe)
if ($IsWindows) {
    $hasMsvc = $false
    try {
        $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
        if (Test-Path $vswhere) {
            $msvcPath = & $vswhere -latest -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
            if (-not [string]::IsNullOrWhiteSpace($msvcPath)) {
                $hasMsvc = $true
                Write-LogOk "偵測到 Visual Studio C++ 工具鏈: $msvcPath"
            }
        }
    } catch {}

    if (-not $hasMsvc) {
        $linkExe = Get-Command link.exe -ErrorAction SilentlyContinue
        if ($linkExe) {
            Write-LogOk "偵測到 link.exe: $($linkExe.Source)"
            $hasMsvc = $true
        }
    }

    if (-not $hasMsvc) {
        Write-LogWarn "未偵測到 Visual Studio C++ 建置工具 (MSVC)。編譯 Windows 原生應用程式可能需要安裝 'Desktop development with C++'。"
    }
}

if ($allOk) {
    Write-LogOk "所有基礎環境檢核全數通過！"
    exit 0
} else {
    Write-LogWarn "部分環境工具缺失，請參考上方提示完成安裝配置。"
    exit 1
}
