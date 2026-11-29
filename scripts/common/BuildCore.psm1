<#
.SYNOPSIS
    BuildCore.psm1 - 共通建置、打包、簽署與發布輔助模組 (Rust Common Build Core Module)

.DESCRIPTION
    提供 Rust 專案在本地與 CI/CD 流程中通用的建置與打包輔助函式：
    - 統一終端機日誌輸出 (Write-LogInfo, Write-LogOk, Write-LogWarn, Write-LogErr)
    - 讀取 Cargo.toml 專案版號 (Get-ProjectCargoVersion)
    - Cargo 與工具鏈環境自動修補 (Ensure-CargoEnvironment)
    - 目錄維護與清理 (Ensure-CleanDirectory)
    - 數位簽章執行器 (Invoke-BinarySigning)
    - SHA-256 校驗清單生成 (New-ArtifactChecksums)
    - 磁碟空間檢測 (Get-DriveHealthInfo)
#>

function Write-LogInfo([string]$Message) {
    Write-Host "[INFO]  $Message" -ForegroundColor Cyan
}

function Write-LogOk([string]$Message) {
    Write-Host "[OK]    $Message" -ForegroundColor Green
}

function Write-LogWarn([string]$Message) {
    Write-Host "[WARN]  $Message" -ForegroundColor Yellow
}

function Write-LogErr([string]$Message) {
    Write-Host "[ERR]   $Message" -ForegroundColor Red
}

function Get-ProjectCargoVersion {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CargoTomlPath
    )

    if (-not (Test-Path $CargoTomlPath)) {
        Write-LogWarn "找不到指定的 Cargo.toml: $CargoTomlPath，退回預設版號 0.1.0"
        return "0.1.0"
    }

    $content = Get-Content -LiteralPath $CargoTomlPath -Raw
    # 支援標準 [package] 區段下的 version = "x.y.z"
    if ($content -match '(?ms)\[package\].*?version\s*=\s*"([^"]+)"') {
        return $matches[1]
    }

    # 備選：任意第一個 version = "..."
    if ($content -match 'version\s*=\s*"([^"]+)"') {
        return $matches[1]
    }

    return "0.1.0"
}

function Ensure-CargoEnvironment {
    [CmdletBinding()]
    param()

    $CargoBinDir = Join-Path $HOME ".cargo/bin"
    if (-not (Test-Path $CargoBinDir)) {
        New-Item -ItemType Directory -Force -Path $CargoBinDir | Out-Null
    }

    $PathSep = [System.IO.Path]::PathSeparator
    $CurrentPaths = $env:Path -split [regex]::Escape($PathSep)
    if ($CurrentPaths -notcontains $CargoBinDir) {
        $env:Path = "$CargoBinDir$PathSep$env:Path"
        Write-LogInfo "已將 Cargo bin 加入當前執行階段 PATH: $CargoBinDir"
    }
}

function Ensure-CleanDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [switch]$Clean
    )

    if (-not (Test-Path $Path)) {
        New-Item -ItemType Directory -Force -Path $Path | Out-Null
        Write-LogInfo "已建立目標目錄: $Path"
    } elseif ($Clean) {
        Write-LogInfo "清理目標目錄舊有檔案: $Path"
        Get-ChildItem -LiteralPath $Path -Force -Recurse -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force
    }
}

function Get-DriveHealthInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    try {
        $fullPath = [System.IO.Path]::GetFullPath($Path)
        $root = [System.IO.Path]::GetPathRoot($fullPath)
        $driveInfo = [System.IO.DriveInfo]::new($root)
        return [PSCustomObject]@{
            Root               = $root
            AvailableFreeBytes = $driveInfo.AvailableFreeSpace
            TotalBytes         = $driveInfo.TotalSize
            AvailableFreeGB    = [math]::Round($driveInfo.AvailableFreeSpace / 1GB, 2)
        }
    } catch {
        return $null
    }
}

function Invoke-BinarySigning {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$TargetFile,
        [string]$SignScriptPath = "",
        [string]$Description = ""
    )

    if (-not $IsWindows) {
        Write-LogInfo "非 Windows 環境，略過 Windows 數位簽署: $TargetFile"
        return $true
    }

    if (-not (Test-Path $TargetFile)) {
        Write-LogWarn "簽署目標檔案不存在: $TargetFile"
        return $false
    }

    # 自動定位 manage-code-signing.ps1
    $resolvedSignScript = $SignScriptPath
    if ([string]::IsNullOrWhiteSpace($resolvedSignScript) -or -not (Test-Path $resolvedSignScript)) {
        # 嘗試相對位置
        $candidate = Join-Path $PSScriptRoot "../manage-code-signing.ps1"
        if (Test-Path $candidate) {
            $resolvedSignScript = [System.IO.Path]::GetFullPath($candidate)
        }
    }

    if (-not (Test-Path $resolvedSignScript)) {
        Write-LogWarn "找不到數位簽章管理腳本 (manage-code-signing.ps1)，略過簽名流程。"
        return $false
    }

    $signParams = @{
        Action = "Sign"
        Path   = $TargetFile
    }
    if (-not [string]::IsNullOrWhiteSpace($Description)) {
        $signParams["Description"] = $Description
    }

    Write-LogInfo "對產出物執行代碼簽名: $(Split-Path -Leaf $TargetFile)..."
    try {
        & $resolvedSignScript @signParams
        if ($LASTEXITCODE -eq 0) {
            $sig = Get-AuthenticodeSignature -FilePath $TargetFile -ErrorAction SilentlyContinue
            if ($sig -and $sig.Status -eq "Valid") {
                Write-LogOk "代碼簽署成功且已通過本機 Authenticode 驗證: $(Split-Path -Leaf $TargetFile)"
            } else {
                Write-LogWarn "檔案已簽章，Authenticode 狀態: $($sig.Status)"
            }
            return $true
        } else {
            Write-LogWarn "代碼簽署返回非零退出碼 ($LASTEXITCODE)，請確認憑證配置。"
            return $false
        }
    } catch {
        Write-LogWarn "執行簽名遭遇例外: $_"
        return $false
    }
}

function New-ArtifactChecksums {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ArtifactsDir,
        [string]$OutputFile = "SHA256SUMS.txt",
        [string[]]$Extensions = @("*.msi", "*.exe", "*.zip", "*.deb", "*.rpm", "*.AppImage", "*.dmg", "*.tar.gz")
    )

    if (-not (Test-Path $ArtifactsDir)) {
        Write-LogWarn "產出目錄不存在，無法生成校驗清單: $ArtifactsDir"
        return
    }

    $outFilePath = Join-Path $ArtifactsDir $OutputFile
    $matchedFiles = @()

    foreach ($ext in $Extensions) {
        $files = Get-ChildItem -Path $ArtifactsDir -Filter $ext -File | Where-Object { $_.Name -ne $OutputFile }
        $matchedFiles += $files
    }

    # 去重
    $uniqueFiles = $matchedFiles | Sort-Object -Property FullName -Unique

    if ($uniqueFiles.Count -eq 0) {
        Write-LogWarn "在 $ArtifactsDir 中未找到符合比對的產物檔案。"
        return
    }

    $checksumLines = @()
    foreach ($file in $uniqueFiles) {
        $hash = (Get-FileHash -Path $file.FullName -Algorithm SHA256).Hash.ToLower()
        $line = "$hash  $($file.Name)"
        $checksumLines += $line
        Write-LogOk "SHA256: $line"
    }

    $checksumLines | Out-File -FilePath $outFilePath -Encoding utf8 -Force
    Write-LogOk "已成功生成雜湊校驗清單: $outFilePath"
}

Export-ModuleMember -Function Write-LogInfo, Write-LogOk, Write-LogWarn, Write-LogErr, `
                            Get-ProjectCargoVersion, Ensure-CargoEnvironment, Ensure-CleanDirectory, `
                            Get-DriveHealthInfo, Invoke-BinarySigning, New-ArtifactChecksums
