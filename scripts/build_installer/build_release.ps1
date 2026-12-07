# scripts/build_installer/build_release.ps1
#
# Genshin Impact Wish Gacha Analyzer — Windows 一鍵打包腳本
#
# 流程：
#   1. 從 pubspec.yaml 讀版本號
#   2. 偵測 Inno Setup 7 與 Rust toolchain (cargo) 是否安裝
#   3. flutter pub get + flutter build windows --release
#   4. 呼叫 ISCC.exe 編譯 installer.iss
#   5. 報告產物路徑
#
# 用法：
#   .\scripts\build_installer\build_release.ps1

$ErrorActionPreference = 'Stop'

# 切到專案根目錄（以本腳本為基準往上一層）
$ProjectRoot = Resolve-Path (Join-Path $PSScriptRoot '..\..')
Set-Location $ProjectRoot

# --- 1. 讀版本號 -------------------------------------------------------------
$PubspecPath = Join-Path $ProjectRoot 'pubspec.yaml'
if (-not (Test-Path $PubspecPath)) {
    throw "pubspec.yaml not found at: $PubspecPath"
}

$VersionLine = Select-String -Path $PubspecPath -Pattern '^version:\s*([^\s+]+)' | Select-Object -First 1
if (-not $VersionLine) {
    throw "Failed to parse version from pubspec.yaml"
}
$Version = $VersionLine.Matches[0].Groups[1].Value
Write-Host "Version: $Version" -ForegroundColor Cyan

# --- 2. 偵測 ISCC.exe ---------------------------------------------------------
function Find-ISCC {
    # 註冊表
    $RegKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 7_is1',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 7_is1',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Inno Setup 7_is1'
    )
    foreach ($key in $RegKeys) {
        if (Test-Path $key) {
            $loc = (Get-ItemProperty $key -ErrorAction SilentlyContinue).InstallLocation
            if ($loc) {
                $iscc = Join-Path $loc 'ISCC.exe'
                if (Test-Path $iscc) { return $iscc }
            }
        }
    }

    # 預設安裝路徑（x64 版裝在 Program Files，x86 版在 Program Files (x86)）
    $FallbackPaths = @(
        (Join-Path $env:ProgramFiles 'Inno Setup 7\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 7\ISCC.exe')
    )
    foreach ($p in $FallbackPaths) {
        if (Test-Path $p) { return $p }
    }

    # PATH lookup（CI 把安裝目錄加進 PATH 走這條）
    $onPath = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if ($onPath) { return $onPath.Source }

    return $null
}

$ISCC = Find-ISCC
$IsccVersion = if ($ISCC) { & $ISCC --version 2>$null }
# PATH 上可能只有 Inno 6：它不認得 --version（印出說明並回傳 1），一律當成沒裝 7。
if (-not $ISCC -or $LASTEXITCODE -ne 0 -or "$IsccVersion" -notmatch '^7\.') {
    Write-Host ""
    if ($ISCC) { Write-Host "Found $ISCC, but it is not Inno Setup 7." -ForegroundColor Red }
    Write-Host "Inno Setup 7 not found. Please install:" -ForegroundColor Red
    Write-Host "  https://jrsoftware.org/isdl.php" -ForegroundColor Yellow
    Write-Host "  (requires 7.1.1 or above)" -ForegroundColor Yellow
    exit 1
}
Write-Host "Inno Setup: $ISCC ($IsccVersion)" -ForegroundColor Cyan

# --- 2b. 偵測 cargo (Rust) ----------------------------------------------------
# Rust 編譯透過 cargokit 掛在 `flutter build windows` 的 CMake 流程上，缺 cargo
# 會在建置中段才爆且錯誤埋在 CMake log 裡，故先在此早早給出清楚提示。
$Cargo = Get-Command cargo -ErrorAction SilentlyContinue
if (-not $Cargo) {
    Write-Host ""
    Write-Host "Rust toolchain (cargo) not found. Please install:" -ForegroundColor Red
    Write-Host "  https://rustup.rs/" -ForegroundColor Yellow
    exit 1
}
Write-Host "Cargo: $($Cargo.Source)" -ForegroundColor Cyan

# --- 3. Flutter build --------------------------------------------------------
Write-Host ""
Write-Host "==> flutter pub get" -ForegroundColor Green
flutter pub get
if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed" }

Write-Host ""
Write-Host "==> flutter build windows --release" -ForegroundColor Green

# 雲端同步 OAuth 憑證不進 repo（會被 GitHub push protection 攔），改由建置時
# dart-define 注入：本機放 git-ignored 的 secrets/cloud_sync_defines.json，
# CI 於建置前由 repo secrets 產生同一路徑檔案。檔案不存在時照常建置，
# 僅雲端同步功能停用（isCloudSyncConfigured = false）。
$BuildArgs = @('build', 'windows', '--release')
$CloudSyncDefines = Join-Path $ProjectRoot 'secrets/cloud_sync_defines.json'
if (Test-Path $CloudSyncDefines) {
    Write-Host "cloud sync defines: $CloudSyncDefines" -ForegroundColor DarkGray
    $BuildArgs += "--dart-define-from-file=$CloudSyncDefines"
} else {
    Write-Host "cloud sync defines not found; cloud sync will be disabled in this build" -ForegroundColor Yellow
}
flutter @BuildArgs
if ($LASTEXITCODE -ne 0) { throw "flutter build failed" }

# --- 3a. (Optional) Sign app exe before packaging --------------------------
if ($env:WINDOWS_SIGN_PFX_BASE64 -and $env:WINDOWS_SIGN_PASSWORD) {
    Write-Host ""
    Write-Host "==> Signing app exe (TODO: signtool)" -ForegroundColor Yellow
    # TODO(signing): 用 base64 還原 pfx, 呼叫 signtool sign /f ... /p ... build\windows\x64\runner\Release\*.exe
}
else {
    Write-Host ""
    Write-Host "==> Skip app exe signing (no cert configured)" -ForegroundColor DarkGray
}

# --- 4. 編譯安裝檔 ----------------------------------------------------------
$InstallerDir = Join-Path $ProjectRoot 'build\installer'
New-Item -ItemType Directory -Force $InstallerDir | Out-Null

$IssPath = Join-Path $ProjectRoot 'scripts\build_installer\installer.iss'

Write-Host ""
Write-Host "==> ISCC compile" -ForegroundColor Green
& $ISCC "/DMyAppVersion=$Version" $IssPath
if ($LASTEXITCODE -ne 0) { throw "ISCC compile failed" }

# --- 4a. (Optional) Sign installer after ISCC ------------------------------
if ($env:WINDOWS_SIGN_PFX_BASE64 -and $env:WINDOWS_SIGN_PASSWORD) {
    Write-Host ""
    Write-Host "==> Signing installer (TODO: signtool)" -ForegroundColor Yellow
    # TODO(signing): signtool sign /f ... /p ... <installer.exe>
}
else {
    Write-Host ""
    Write-Host "==> Skip installer signing (no cert configured)" -ForegroundColor DarkGray
}

# --- 5. 報告產物 -------------------------------------------------------------
$Output = Join-Path $InstallerDir "Genshin_Impact_Wish_Gacha_Analyzer-Setup-$Version.exe"
Write-Host ""
Write-Host "Done! Output:" -ForegroundColor Green
Write-Host "  $Output" -ForegroundColor Cyan
