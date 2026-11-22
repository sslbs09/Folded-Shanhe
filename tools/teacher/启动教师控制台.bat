@echo off
chcp 65001 >nul
cd /d "%~dp0..\.."
start "teacher-session" cmd /k node tools\teacher\server.js %*
timeout /t 2 >nul
rem 本机回环免配对；局域网请复制服务窗口打印的随机配对码链接。
start "" "http://127.0.0.1:8765/"