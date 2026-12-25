@echo off
chcp 65001 >nul
setlocal EnableExtensions EnableDelayedExpansion
title 折叠的山河 · 启动入口（课堂服务 / 学生主机）
cd /d "%~dp0"

set "EDITION=lecture"
set "PORT=8765"
set "LAN=0"
set "MODE=auto"
set "TH="
set "TK="
set "HN="
set "DRYRUN=0"
set "POS_IDX=0"

:parse_args
if "%~1"=="" goto :args_done
set "ARG=%~1"

if /i "!ARG!"=="--help" goto :usage
if /i "!ARG!"=="-h" goto :usage
if /i "!ARG!"=="/?" goto :usage
if /i "!ARG!"=="--lan" (
  set "LAN=1"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--server" (
  set "MODE=server"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--host" (
  set "MODE=host"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--dry-run" (
  set "DRYRUN=1"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--edition" (
  if "%~2"=="" (
    echo [X] 参数错误：--edition 缺少取值，请指定 lecture（正常讲座版）或 maoxuan（毛选讲课版）。
    exit /b 2
  )
  set "EDITION=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,10!"=="--edition=" (
  set "EDITION=!ARG:~10!"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--port" (
  if "%~2"=="" (
    echo [X] 参数错误：--port 缺少端口号，请输入 1-65535 之间的整数。
    exit /b 2
  )
  set "PORT=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,7!"=="--port=" (
  set "PORT=!ARG:~7!"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--teacher-host" (
  if "%~2"=="" (
    echo [X] 参数错误：--teacher-host 缺少教师机 IP。
    exit /b 2
  )
  set "TH=%~2"
  set "MODE=host"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,15!"=="--teacher-host=" (
  set "TH=!ARG:~15!"
  set "MODE=host"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--teacher-port" (
  if "%~2"=="" (
    echo [X] 参数错误：--teacher-port 缺少端口号。
    exit /b 2
  )
  set "PORT=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,15!"=="--teacher-port=" (
  set "PORT=!ARG:~15!"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--teacher-token" (
  if "%~2"=="" (
    echo [X] 参数错误：--teacher-token 缺少配对码。
    exit /b 2
  )
  set "TK=%~2"
  set "MODE=host"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,16!"=="--teacher-token=" (
  set "TK=!ARG:~16!"
  set "MODE=host"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--token" (
  if "%~2"=="" (
    echo [X] 参数错误：--token 缺少配对码。
    exit /b 2
  )
  set "TK=%~2"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,8!"=="--token=" (
  set "TK=!ARG:~8!"
  shift
  goto :parse_args
)
if /i "!ARG!"=="--host-name" (
  if "%~2"=="" (
    echo [X] 参数错误：--host-name 缺少主机名。
    exit /b 2
  )
  set "HN=%~2"
  set "MODE=host"
  shift
  shift
  goto :parse_args
)
if /i "!ARG:~0,12!"=="--host-name=" (
  set "HN=!ARG:~12!"
  set "MODE=host"
  shift
  goto :parse_args
)
if "!ARG:~0,1!"=="-" (
  echo [X] 未知参数：!ARG!
  echo     支持参数：--edition lecture^|maoxuan  --port 8765  --lan  --teacher-host IP  --teacher-token 配对码  --host-name 主机名
  exit /b 2
)

rem 兼容旧位置参数：Start-Host.cmd ^<教师机IP^> ^<配对码^> [主机名] [端口] [版本]
set /a POS_IDX+=1
set "MODE=host"
if !POS_IDX!==1 set "TH=!ARG!"
if !POS_IDX!==2 set "TK=!ARG!"
if !POS_IDX!==3 set "HN=!ARG!"
if !POS_IDX!==4 set "PORT=!ARG!"
if !POS_IDX!==5 set "EDITION=!ARG!"
if !POS_IDX! GTR 5 (
  echo [X] 参数过多：!ARG!
  exit /b 2
)
shift
goto :parse_args

:args_done
rem 校验版本参数
if /i "!EDITION!"=="lecture" set "EDITION=lecture"
if /i "!EDITION!"=="maoxuan" set "EDITION=maoxuan"
if not "!EDITION!"=="lecture" if not "!EDITION!"=="maoxuan" (
  echo [X] 参数错误：--edition 只支持 lecture（正常讲座版）或 maoxuan（毛选讲课版），收到：!EDITION!
  exit /b 2
)

rem 校验端口参数（必须全数字且在 1-65535 之间）
for /f "delims=0123456789" %%i in ("!PORT!") do (
  echo [X] 参数错误：--port 必须是 1-65535 之间的整数，收到：!PORT!
  exit /b 2
)
if "!PORT!"=="" (
  echo [X] 参数错误：--port 不能为空。
  exit /b 2
)
set /a PORT_NUM=!PORT! 2>nul
if !PORT_NUM! LSS 1 (
  echo [X] 参数错误：--port 必须在 1-65535 之间，收到：!PORT!
  exit /b 2
)
if !PORT_NUM! GTR 65535 (
  echo [X] 参数错误：--port 必须在 1-65535 之间，收到：!PORT!
  exit /b 2
)

rem 自动判定模式：传了 --lan 且未传教师机 IP 时，启动教师端课堂服务；否则启动学生主机（或交互输入）
if "!MODE!"=="auto" (
  if "!LAN!"=="1" if "!TH!"=="" set "MODE=server"
)
if "!MODE!"=="auto" (
  if exist "%~dp0ShanheUnified.exe" (
    set "MODE=host"
  ) else if exist "%~dp0tools\teacher\server.js" (
    set "MODE=server"
  ) else if exist "%~dp0Teacher\tools\teacher\server.js" (
    set "MODE=server"
  ) else (
    set "MODE=host"
  )
)

if "!MODE!"=="server" goto :run_server
goto :run_host

:run_server
set "SRV_JS="
if exist "%~dp0tools\teacher\server.js" set "SRV_JS=%~dp0tools\teacher\server.js"
if "!SRV_JS!"=="" if exist "%~dp0Teacher\tools\teacher\server.js" set "SRV_JS=%~dp0Teacher\tools\teacher\server.js"
if "!SRV_JS!"=="" (
  echo [X] 找不到 tools\teacher\server.js 或 Teacher\tools\teacher\server.js，无法启动课堂服务。
  exit /b 1
)
set "NODE_BIN=node"
if exist "%~dp0Teacher\runtime\node.exe" set "NODE_BIN=%~dp0Teacher\runtime\node.exe"
set "SRV_ARGS=--edition !EDITION! --port !PORT!"
if "!LAN!"=="1" set "SRV_ARGS=!SRV_ARGS! --lan"
if not "!TK!"=="" set "SRV_ARGS=!SRV_ARGS! --token !TK!"
if "!DRYRUN!"=="1" (
  echo [DRY-RUN] mode=server edition=!EDITION! port=!PORT! lan=!LAN! cmd="!NODE_BIN!" "!SRV_JS!" !SRV_ARGS!
  exit /b 0
)
echo 正在启动课堂服务（版本：!EDITION!，端口：!PORT!，局域网：!LAN!）…
"!NODE_BIN!" "!SRV_JS!" !SRV_ARGS!
exit /b !ERRORLEVEL!

:run_host
set "EXE="
if exist "%~dp0ShanheUnified.exe" set "EXE=%~dp0ShanheUnified.exe"
if "!EXE!"=="" if exist "%~dp0Windows\Shanhe.exe" set "EXE=%~dp0Windows\Shanhe.exe"
if "!EXE!"=="" if defined GODOT_EXE if exist "!GODOT_EXE!" set "EXE=!GODOT_EXE!"
if "!EXE!"=="" if exist "E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64.exe" set "EXE=E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64.exe"

if "!EXE!"=="" (
  echo [X] 找不到 ShanheUnified.exe 或 Godot 4.7.2 可执行文件；请设置环境变量 GODOT_EXE 或将本脚本放入发布包根目录。
  exit /b 1
)

if "!TH!"=="" if "!DRYRUN!"=="0" set /p "TH=教师机 IP（例如 192.168.0.232，本机可填 127.0.0.1）: "
if "!TH!"=="" if "!DRYRUN!"=="1" set "TH=127.0.0.1"
set "TH=!TH: =!"
if "!TH!"=="" (
  echo [X] 缺少教师机 IP。
  exit /b 2
)

if not "!TH!"=="127.0.0.1" if not "!TH!"=="localhost" (
  if "!TK!"=="" if "!DRYRUN!"=="0" set /p "TK=教师端「学生主机」卡片上的配对码: "
  set "TK=!TK: =!"
  if "!TK!"=="" (
    echo [X] 连接非本机教师服务（!TH!）必须提供配对码（--teacher-token）。
    exit /b 2
  )
)

if "!HN!"=="" set "HN=%COMPUTERNAME%"

set "GODOT_PATH_ARG="
if /i "!EXE:~-9!"=="win64.exe" set "GODOT_PATH_ARG=--path "%~dp0.""
if /i "!EXE:~-11!"=="console.exe" set "GODOT_PATH_ARG=--path "%~dp0.""

set "USER_ARGS=--edition=!EDITION! --teacher-host=!TH! --teacher-port=!PORT! --host-name=!HN!"
if not "!TK!"=="" set "USER_ARGS=!USER_ARGS! --teacher-token=!TK!"

if "!DRYRUN!"=="1" (
  echo [DRY-RUN] mode=host edition=!EDITION! port=!PORT! lan=!LAN! host=!TH! name=!HN! cmd="!EXE!" !GODOT_PATH_ARG! -- !USER_ARGS!
  exit /b 0
)

echo 正在连接教师机 !TH!:!PORT!（版本：!EDITION!，主机名：!HN!）…
if defined GODOT_PATH_ARG (
  start "" "!EXE!" --path "%~dp0." -- !USER_ARGS! %SHANHE_HOST_ARGS%
) else (
  start "" "!EXE!" -- !USER_ARGS! %SHANHE_HOST_ARGS%
)
exit /b 0

:usage
echo 用法：
echo   1）启动课堂教师服务（源码仓库）：
echo      Start-Host.cmd --edition lecture^|maoxuan --port 8765 [--lan] [--token 配对码]
echo   2）启动 Godot 学生主机连接教师机：
echo      Start-Host.cmd --host --edition lecture^|maoxuan --teacher-host 192.168.1.10 --port 8765 --teacher-token 配对码 [--host-name 教室1号]
echo      或兼容旧位置参数：Start-Host.cmd ^<教师机IP^> ^<配对码^> [主机名] [端口] [版本]
exit /b 0
