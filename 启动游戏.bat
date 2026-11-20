@echo off
title 折叠的山河 - 第一关：一封电报与一条河
set GODOT=E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64.exe
if not exist "%GODOT%" (
  echo [!] 未找到 Godot 引擎: %GODOT%
  echo     请先按 docs/启动与构建方法.md 安装引擎
  pause
  exit /b 1
)
echo 正在启动游戏（无头显时自动进入桌面调试模式）...
start "" "%GODOT%" --path "%~dp0."
exit /b 0
