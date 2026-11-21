@echo off
setlocal
set MODE=%~1
if "%MODE%"=="" set MODE=auto
if /i not "%MODE%"=="desktop" if /i not "%MODE%"=="auto" if /i not "%MODE%"=="on" (
  echo 用法：启动_XR.bat [desktop^|auto^|on]
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\xr_launch.ps1" -Mode %MODE%
exit /b %ERRORLEVEL%