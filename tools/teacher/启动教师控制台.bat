@echo off
chcp 65001 >nul
cd /d "%~dp0..\.."
start "teacher-session" cmd /k node tools\teacher\server.js %*
timeout /t 2 >nul
start "" "http://127.0.0.1:8765/?token=shanhe"