@echo off
chcp 65001 >nul
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0..\.."
set "PORT=8765"
set "NEXT_PORT=0"
for %%A in (%*) do (
  set "ARG=%%~A"
  if "!NEXT_PORT!"=="1" (
    set "PORT=!ARG!"
    set "NEXT_PORT=0"
  ) else if /i "!ARG!"=="--port" (
    set "NEXT_PORT=1"
  ) else if /i "!ARG:~0,7!"=="--port=" (
    set "PORT=!ARG:~7!"
  )
)
start "teacher-session" cmd /k node tools\teacher\server.js %*
timeout /t 2 >nul
rem 本机回环免配对；局域网请复制服务窗口打印的随机配对码链接。
start "" "http://127.0.0.1:!PORT!/"
