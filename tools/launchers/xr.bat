@echo off
chcp 65001 >nul
cd /d "%~dp0"
set "EXE=%~1"
reg query "HKLM\SOFTWARE\Khronos\OpenXR\1" /v ActiveRuntime >nul 2>&1
if errorlevel 1 reg query "HKCU\SOFTWARE\Khronos\OpenXR\1" /v ActiveRuntime >nul 2>&1
if errorlevel 1 (
  echo [XR] 未检测到 OpenXR ActiveRuntime。请安装/启动头显运行时，或改用桌面入口。
  echo [XR] 退出码 2（未启动引擎，避免 --xr-mode on 挂起）。
  exit /b 2
)
start "" "%~dp0%EXE%" --xr-mode on
