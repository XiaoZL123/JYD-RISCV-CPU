# =============================================================================
# JYD RISC-V Competition Environment Installer (Windows Host Side)
# Target Directory: D:\gctools\FPGA\riscv_env
#
# Usage: Double-click install_env_to_D.bat (auto-requests Administrator UAC).
# - Run #1 (Before reboot): Enables WSL2 + VirtualMachinePlatform & WSL engine.
# - Run #2 (After reboot) : Installs Ubuntu-24.04 VHDX into D:\gctools\FPGA\riscv_env\ubuntu
#                           and provisions Verilator + RISC-V GCC + Spike inside D:.
# =============================================================================

$ErrorActionPreference = "Stop"

$TargetRoot   = "D:\gctools\FPGA\riscv_env"
$UbuntuDir    = Join-Path $TargetRoot "ubuntu"
$DownloadDir  = Join-Path $TargetRoot "downloads"
$DistroName   = "Ubuntu-24.04"
$ScriptDir    = Split-Path -Parent $MyInvocation.MyCommand.Definition
$BashSource   = Join-Path $ScriptDir "setup_ubuntu_riscv.sh"
$BashStaged   = Join-Path $TargetRoot "setup_ubuntu_riscv.sh"

# 1. Request Administrator elevation via standard Windows UAC if not elevated
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "[INFO] Requesting Administrator privileges (please click Yes in UAC prompt)..." -ForegroundColor Yellow
    Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", "`"$PSCommandPath`""
    )
    exit 0
}

Write-Host "============================================================================" -ForegroundColor Cyan
Write-Host "  JYD RISC-V Toolchain Setup -> $TargetRoot" -ForegroundColor Cyan
Write-Host "============================================================================" -ForegroundColor Cyan

# 2. Prepare directories on D: drive & grant current user R/W access for non-admin WSL daily use
New-Item -ItemType Directory -Force -Path $TargetRoot, $UbuntuDir, $DownloadDir | Out-Null
& icacls.exe $TargetRoot /grant "${env:USERNAME}:(OI)(CI)F" /Q | Out-Null
Write-Host "[OK] Created target folders & granted user permissions under $TargetRoot" -ForegroundColor Green

# Stage pure-LF bash provisioning script onto D: (avoids non-ASCII path & CRLF issues)
if (-not (Test-Path $BashSource)) {
    Write-Host "[ERROR] Missing $BashSource" -ForegroundColor Red
    Read-Host "Press Enter to exit"
    exit 1
}
$rawBash = [System.IO.File]::ReadAllText($BashSource, [System.Text.Encoding]::UTF8)
$lfBash  = $rawBash.Replace("`r`n", "`n").Replace("`r", "`n")
[System.IO.File]::WriteAllText($BashStaged, $lfBash, (New-Object System.Text.UTF8Encoding($false)))

# 3. Configure ~/.wslconfig for mirrored networking (shares Windows proxy 127.0.0.1:7897)
$wslConfigPath = Join-Path $env:USERPROFILE ".wslconfig"
if (-not (Test-Path $wslConfigPath)) {
    $wslCfg = "[wsl2]`r`nnetworkingMode=mirrored`r`ndnsTunneling=true`r`nautoProxy=true`r`n"
    [System.IO.File]::WriteAllText($wslConfigPath, $wslCfg, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "[OK] Created $wslConfigPath (mirrored networking enabled)" -ForegroundColor Green
}

# 4. Check & Enable Windows Optional Features for WSL2
$needReboot = $false

foreach ($feat in @("Microsoft-Windows-Subsystem-Linux", "VirtualMachinePlatform")) {
    $state = (Get-WindowsOptionalFeature -Online -FeatureName $feat).State
    if ($state -ne "Enabled") {
        Write-Host "[STEP] Enabling Windows feature: $feat ..." -ForegroundColor Yellow
        & dism.exe /online /enable-feature "/featurename:$feat" /all /norestart
        if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 3010) {
            Write-Host "[ERROR] DISM failed for $feat with exit code $LASTEXITCODE" -ForegroundColor Red
            Read-Host "Press Enter to exit"
            exit 1
        }
        $needReboot = $true
    } else {
        Write-Host "[OK] Windows feature already enabled: $feat" -ForegroundColor Green
    }
}

# 5. Ensure modern Microsoft WSL engine is installed
$env:WSL_UTF8 = "1"
$wslReady = $false
try {
    $verOut = & wsl.exe --version 2>&1
    if ($LASTEXITCODE -eq 0) {
        $wslReady = $true
    }
} catch {
    $wslReady = $false
}

if (-not $wslReady) {
    Write-Host "[STEP] Installing Microsoft WSL2 engine (without C-drive distro)..." -ForegroundColor Yellow
    $ErrorActionPreference = "Continue"
    & wsl.exe --install --no-distribution
    $wslInstallCode = $LASTEXITCODE

    & wsl.exe --version >$null 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[STEP] Installing Microsoft.WSL package via winget..." -ForegroundColor Yellow
        & winget.exe install --id Microsoft.WSL --exact --source winget --accept-package-agreements --accept-source-agreements
    }
    $ErrorActionPreference = "Stop"
}

# Check if Host Compute Service (vmcompute) is present & runnable yet
$vmc = Get-Service -Name "vmcompute" -ErrorAction SilentlyContinue
if ($needReboot -or ($null -eq $vmc)) {
    Write-Host ""
    Write-Host "============================================================================" -ForegroundColor Yellow
    Write-Host "  [STAGE 1/2 COMPLETE] Windows WSL2 base has been enabled!" -ForegroundColor Green
    Write-Host "  ACTION REQUIRED:" -ForegroundColor Yellow
    Write-Host "    1. Please REBOOT your computer now so Windows activates WSL2 virtualization." -ForegroundColor White
    Write-Host "    2. After rebooting, double-click install_env_to_D.bat ONE MORE TIME." -ForegroundColor White
    Write-Host "       It will automatically install Ubuntu-24.04 + Verilator + RISC-V GCC + Spike" -ForegroundColor White
    Write-Host "       directly into: $UbuntuDir" -ForegroundColor Cyan
    Write-Host "============================================================================" -ForegroundColor Yellow
    Read-Host "Press Enter to close this window"
    exit 0
}

if ($vmc.Status -ne "Running") {
    Start-Service -Name "vmcompute" -ErrorAction SilentlyContinue
}

# 6. Stage 2: Install Ubuntu-24.04 directly into D:\gctools\FPGA\riscv_env\ubuntu
Write-Host "[STEP] Setting WSL default version to 2..." -ForegroundColor Cyan
& wsl.exe --set-default-version 2 | Out-Null

$ErrorActionPreference = "Continue"
$existingDistros = (& wsl.exe --list --quiet 2>$null) -replace "`0", "" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
$ErrorActionPreference = "Stop"

if ($existingDistros -notcontains $DistroName) {
    # Download Ubuntu 24.04 WSL image directly from Tsinghua TUNA mirror to D:\gctools\FPGA\riscv_env\downloads
    # (Avoids Microsoft Store 403 error and downloads at full domestic mirror speed)
    $WslArchive = Join-Path $DownloadDir "ubuntu-24.04.5-wsl-amd64.wsl"
    if (-not (Test-Path $WslArchive)) {
        $TunaUrl     = "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-releases/24.04/ubuntu-24.04.5-wsl-amd64.wsl"
        $OfficialUrl = "https://cloud-images.ubuntu.com/wsl/releases/24.04/current/ubuntu-noble-wsl-amd64-24.04lts.rootfs.tar.gz"
        Write-Host "[STEP] Downloading Ubuntu 24.04 WSL image from Tsinghua TUNA mirror to D: drive..." -ForegroundColor Yellow
        $ErrorActionPreference = "Continue"
        & curl.exe -fL --retry 3 -o "$WslArchive.part" $TunaUrl
        if ($LASTEXITCODE -ne 0) {
            Write-Host "[WARN] TUNA mirror failed, trying official Ubuntu cloud mirror..." -ForegroundColor Yellow
            & curl.exe -fL --retry 3 -o "$WslArchive.part" $OfficialUrl
        }
        $ErrorActionPreference = "Stop"
        if (-not (Test-Path "$WslArchive.part")) {
            Write-Host "[ERROR] Failed to download Ubuntu 24.04 WSL image." -ForegroundColor Red
            Read-Host "Press Enter to exit"
            exit 1
        }
        Move-Item -Force "$WslArchive.part" $WslArchive
    } else {
        Write-Host "[OK] Found cached Ubuntu 24.04 archive: $WslArchive" -ForegroundColor Green
    }

    Write-Host "[STEP] Importing $DistroName directly into $UbuntuDir ..." -ForegroundColor Yellow
    $ErrorActionPreference = "Continue"
    & wsl.exe --import $DistroName $UbuntuDir $WslArchive --version 2
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[WARN] Retrying via wsl --install --from-file..." -ForegroundColor Yellow
        & wsl.exe --install --from-file $WslArchive --name $DistroName --location $UbuntuDir --no-launch
    }
    $ErrorActionPreference = "Stop"

    & icacls.exe $TargetRoot /grant "${env:USERNAME}:(OI)(CI)F" /T /Q | Out-Null
} else {
    Write-Host "[OK] $DistroName is already registered in WSL." -ForegroundColor Green
}

$vhdxFiles = Get-ChildItem -Path $UbuntuDir -Filter "*.vhdx" -Recurse -ErrorAction SilentlyContinue
if ($vhdxFiles) {
    Write-Host "[OK] Verified virtual disk on D drive: $($vhdxFiles[0].FullName)" -ForegroundColor Green
}

# 7. Run inside Ubuntu-24.04 to install Verilator + RISC-V GCC + Spike
Write-Host ""
Write-Host "[STEP] Provisioning Verilator + RISC-V GCC + Spike inside $DistroName ..." -ForegroundColor Cyan
& wsl.exe -d $DistroName -u root -- bash /mnt/d/gctools/FPGA/riscv_env/setup_ubuntu_riscv.sh
if ($LASTEXITCODE -ne 0) {
    Write-Host "[ERROR] Ubuntu toolchain provisioning exited with code $LASTEXITCODE" -ForegroundColor Red
    Read-Host "Press Enter to exit"
    exit $LASTEXITCODE
}

& wsl.exe --set-default $DistroName

Write-Host ""
Write-Host "============================================================================" -ForegroundColor Green
Write-Host "  [ALL DONE] WSL2 Ubuntu + Verilator + RISC-V GCC + Spike are ready!" -ForegroundColor Green
Write-Host "  Storage Path : $UbuntuDir" -ForegroundColor Cyan
Write-Host "  Vivado 2026.1: D:\gctools\FPGA\2026.1\Vivado" -ForegroundColor Cyan
Write-Host "============================================================================" -ForegroundColor Green
Read-Host "Press Enter to finish"
