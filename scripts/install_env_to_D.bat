@echo off
title JYD RISC-V FPGA Toolchain Installer (Target: D:\gctools\FPGA\riscv_env)
echo ============================================================================
echo   JYD RISC-V Competition Environment Installer
echo   Target Directory: D:\gctools\FPGA\riscv_env
echo ============================================================================
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_env_to_D.ps1"
if %ERRORLEVEL% NEQ 0 (
    echo.
    echo [WARN] Installer exited with code %ERRORLEVEL%.
    pause
)
