# Rust Common (twasa/rust-common)

共通 Rust 專案打包、數位簽章、環境檢核與 CI/CD 集中維護儲存庫。

本儲存庫旨在為多個 Rust 專案（如 `rust_ram_disk`、`rust_file_manager` 等）提供統一的建置與維運架構，支援透過 **Git Submodule** 與 **GitHub Actions Reusable Workflows / Composite Actions** 實現如同 GitLab CI `include` 的模組化複用。

---

## 目錄結構 (Directory Structure)

```text
rust-common/
├── .github/
│   └── workflows/
│       ├── rust-ci-reusable.yml          # 【可重複使用 CI 工作流】格式檢查、Clippy 與單元測試
│       └── rust-release-reusable.yml     # 【可重複使用 Release 工作流】簽章還原、發布打包與發布資產
├── actions/                              # 【GitHub Actions 複合動作 (Composite Actions)】
│   ├── setup-rust/
│   │   └── action.yml                    # 統一安裝 Rust 工具鏈與 Swatinem/rust-cache 快取
│   └── code-sign/
│       └── action.yml                    # 統一還原 PFX 數位憑證至環境目錄 ($HOME/.code-signing)
├── scripts/                              # 【PowerShell 跨平台建置與維運工具】
│   ├── common/
│   │   └── BuildCore.psm1                # 核心模組 (版號讀取、路徑處理、雜湊計算、日誌輸出)
│   ├── manage-code-signing.ps1           # 集中維護的代碼簽署核心管理腳本
│   ├── setup-dev-env-base.ps1            # 基礎工具鏈環境檢查與元件安裝 (Rust / rustfmt + MSVC)
│   └── calculate-checksums.ps1           # SHA256SUMS.txt 自動生成工具
├── crates/                               # (可選) 共通 Rust 程式模組
└── README.md                             # 本說明文件
```

---

## 整合方式 (Integration Guide)

### 1. 以 Git Submodule 引入專案
在您的 Rust 專案根目錄下執行：
```powershell
git submodule add https://github.com/twasa/rust-common.git common
```

日後同步更新 Submodule：
```powershell
git submodule update --remote --merge
```

### 2. 在打包腳本中使用 `BuildCore.psm1`
專案內的 `build-release.ps1` 或 `build-local.ps1` 可直接載入共通模組：
```powershell
$CommonModule = Join-Path $PSScriptRoot "../common/scripts/common/BuildCore.psm1"
Import-Module $CommonModule -Force

# 取得 Cargo.toml 版號
$Version = Get-ProjectCargoVersion -CargoTomlPath "$ProjectRoot/Cargo.toml"
Write-LogInfo "當前專案版號: v$Version"

# 自動生成產物 SHA256 校驗表
New-ArtifactChecksums -ArtifactsDir "$ProjectRoot/release-artifacts"
```

### 3. 在 GitHub Actions 中使用（類似 GitLab CI include）

#### 做法 A：使用本地 Submodule 的 Composite Actions（推薦）
```yaml
steps:
  - name: Checkout repository with submodules
    uses: actions/checkout@v4
    with:
      submodules: recursive

  - name: Setup Rust & Cache
    uses: ./common/actions/setup-rust
    with:
      cache-key: "my-project"

  - name: Provision Code Signing Certificate
    uses: ./common/actions/code-sign
    with:
      certificate-base64: ${{ secrets.WINDOWS_CERTIFICATE_BASE64 }}
      certificate-password: ${{ secrets.WINDOWS_CERTIFICATE_PASSWORD }}
```

#### 做法 B：跨儲存庫呼叫 Reusable Workflow
```yaml
jobs:
  run-ci:
    uses: twasa/rust-common/.github/workflows/rust-ci-reusable.yml@main
    with:
      os: "windows-latest"
      working-directory: "."
```

### 4. Windows 代碼簽署與信任配置 (Code Signing & Trust Management)

專案提供完整的 Authenticode 數位代碼簽名工具鏈：

```powershell
# 1. 檢測工具鏈 (signtool.exe) 與本機憑證存放區信任狀態
./common/scripts/manage-code-signing.ps1 -Action Status

# 2. 建立自簽代碼簽章憑證 (.pfx 與 .cer，有效期限 5 年)
./common/scripts/manage-code-signing.ps1 -Action Create

# 3. 將公鑰匯入本機信任存放區 (消除 SmartScreen 與 UAC 未知發行者)
# 一般使用者執行：匯入 CurrentUser\Root 與 CurrentUser\TrustedPublisher
./common/scripts/manage-code-signing.ps1 -Action InstallTrust

# 4. (選用) 提權至 LocalMachine 信任 (讓 MSI 安裝之 UAC 提權對話框完全顯示藍色已驗證發行者)
Start-Process pwsh -Verb RunAs -ArgumentList "-ExecutionPolicy Bypass -File ./common/scripts/manage-code-signing.ps1 -Action InstallTrust"

# 5. 簽署 MSI 安裝檔或 EXE 二進位檔
./common/scripts/manage-code-signing.ps1 -Action Sign -Path ./release-artifacts/MyApp-x64.msi

# 6. 匯出適用於 GitHub Secrets 之 Base64 金鑰 (用於 CI/CD 自動簽名)
./common/scripts/manage-code-signing.ps1 -Action ExportSecret
```

---

## 授權與維護
- 作者：William Wang (twasa)
- 授權：MIT / Apache 2.0
