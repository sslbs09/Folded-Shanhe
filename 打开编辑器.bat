@echo off
title 打开 Godot 编辑器 - 折叠的山河
set GODOT=E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64.exe
if not exist "%GODOT%" (
  echo [!] 未找到 Godot 引擎: %GODOT%
  pause
  exit /b 1
)
echo 正在打开编辑器... 打开后按 F5 运行游戏
start "" "%GODOT%" -e --path "%~dp0."
exit /b 0
