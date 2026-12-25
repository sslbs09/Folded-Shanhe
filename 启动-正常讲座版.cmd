@echo off
chcp 65001 >nul
setlocal EnableExtensions EnableDelayedExpansion
title 折叠的山河 · 正常讲座版（课堂一键启动）
cd /d "%~dp0"

set "PORT=8765"
set "DRYRUN=0"

:parse
if "%~1"=="" goto :done
if /i "%~1"=="--dry-run" (
  set "DRYRUN=1"
  shift
  goto :parse
)
if /i "%~1"=="--port" (
  if "%~2"=="" (
    echo [X] 参数错误：--port 缺少端口号。
    exit /b 2
  )
  set "PORT=%~2"
  shift
  shift
  goto :parse
)
echo [X] 未知参数：%~1（仅支持 --port 端口号 / --dry-run）
exit /b 2

:done
if exist "%~dp0Teacher\runtime\node.exe" set "PATH=%~dp0Teacher\runtime;!PATH!"
for /f "delims=" %%t in ('node -e "process.stdout.write(require('crypto').randomBytes(12).toString('base64url'))"') do set "TK=%%t"
if "!TK!"=="" (
  echo [X] 无法调用 Node.js 生成配对码，请确认已安装 Node.js 18+ 或使用发布包内 Teacher\runtime\node.exe。
  exit /b 1
)
if "!DRYRUN!"=="1" (
  call "%~dp0Start-Host.cmd" --server --edition lecture --port !PORT! --lan --token !TK! --dry-run
  echo [DRY-RUN] browser=http://127.0.0.1:!PORT!/?token=!TK!
  exit /b !ERRORLEVEL!
)
echo 正在启动《折叠的山河 · 正常讲座版》课堂服务（端口 !PORT!，局域网可连）…
echo 约 2 秒后将自动打开带当次配对码的教师端浏览器。
start "" /b cmd /c "timeout /t 2 /nobreak >nul & start \"\" \"http://127.0.0.1:!PORT!/?token=!TK!\""
call "%~dp0Start-Host.cmd" --server --edition lecture --port !PORT! --lan --token !TK!
exit /b !ERRORLEVEL!
