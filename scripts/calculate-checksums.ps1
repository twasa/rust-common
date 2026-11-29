<#
.SYNOPSIS
    calculate-checksums.ps1 - 自動生成與校驗 SHA256SUMS.txt 清單

.PARAMETER ArtifactsDir
    目標產物目錄 (預設為當前目錄下的 release-artifacts)
#>

[CmdletBinding()]
param(
    [string]$ArtifactsDir = "release-artifacts"
)

$ErrorActionPreference = "Stop"

$CommonModule = Join-Path $PSScriptRoot "common/BuildCore.psm1"
if (Test-Path $CommonModule) {
    Import-Module $CommonModule -Force
}

$targetPath = if ([System.IO.Path]::IsPathRooted($ArtifactsDir)) {
    $ArtifactsDir
} else {
    Join-Path (Get-Location) $ArtifactsDir
}

New-ArtifactChecksums -ArtifactsDir $targetPath
