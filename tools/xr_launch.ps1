param(
    [ValidateSet("desktop", "auto", "on", "fallback")]
    [string]$Mode = "auto",
    [switch]$DryRun
)

# 《折叠的山河》XR 启动器（V11 收口）
# desktop：完全桌面，不请求 OpenXR（主场景，零运行时依赖）
# auto   ：预检 ActiveRuntime；有运行时请求 OpenXR，失败回退桌面模拟并继续
# on     ：必须 XR；无运行时在启动前退出 2，有运行时但初始化失败由 Godot 脚本退出 3
#
# Godot 内建 --xr-mode 只有 default/off/on，没有 auto，因此 auto 的判定在这里完成。
# 不假定具体头显型号，只检查 OpenXR 标准 ActiveRuntime 注册项。

$ErrorActionPreference = "Stop"
$project = Split-Path -Parent $PSScriptRoot
$godot = "E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
$logDir = "E:\ZCODE\work\V11_xr_startup"
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$log = Join-Path $logDir ("xr_start_{0}_{1}.log" -f $Mode, $stamp)

New-Item -ItemType Directory -Force -Path $logDir | Out-Null

function Get-OpenXRRuntime {
    $keys = @(
        "HKLM:\SOFTWARE\Khronos\OpenXR\1",
        "HKCU:\SOFTWARE\Khronos\OpenXR\1"
    )
    foreach ($key in $keys) {
        try {
            $value = (Get-ItemProperty -Path $key -Name ActiveRuntime -ErrorAction Stop).ActiveRuntime
            if ($value) { return [string]$value }
        } catch {
            # 该 hive 没有注册项是正常情况
        }
    }
    return $null
}

function Write-Preflight([string]$text) {
    Add-Content -Path $log -Value $text -Encoding UTF8
    Write-Host $text
}

if (-not (Test-Path $godot)) {
    Write-Error "未找到 Godot 引擎：$godot"
    exit 1
}

$runtime = Get-OpenXRRuntime
Write-Preflight ("[{0}] mode={1}" -f (Get-Date -Format "s"), $Mode)
Write-Preflight ("[XR-PREFLIGHT] ActiveRuntime={0}" -f ($(if ($runtime) { $runtime } else { "<none>" })))
if ($runtime -and -not (Test-Path $runtime)) {
    Write-Preflight ("[XR-PREFLIGHT] 警告：注册项指向的文件不存在：{0}" -f $runtime)
}

$common = @("--path", $project, "--log-file", $log)
$sceneArgs = @()
$desc = ""
switch ($Mode) {
    "desktop" {
        $sceneArgs = @("--scene", "res://scenes/experience/research_room.tscn")
        $desc = "desktop：不请求 OpenXR，研究室双桌"
    }
    "auto" {
        $sceneArgs = @("--scene", "res://scenes/xr/research_room_xr.tscn")
        if ($runtime) {
            $sceneArgs += @("--xr-mode", "on", "--", "--xr-auto")
            $desc = "xr-auto：检测到运行时，请求 OpenXR；失败回退桌面模拟"
        } else {
            $sceneArgs += @("--", "--xr-auto")
            $desc = "xr-auto：未检测到运行时，直接桌面模拟回退"
        }
    }
    "on" {
        $sceneArgs = @("--scene", "res://scenes/xr/research_room_xr.tscn")
        if (-not $runtime) {
            $msg = "[XR-PREFLIGHT] FAIL：xr-on 需要 OpenXR 运行时，但 ActiveRuntime 未注册。退出码=2"
            Write-Preflight $msg
            [Console]::Error.WriteLine($msg)
            exit 2
        }
        $sceneArgs += @("--xr-mode", "on")
        $desc = "xr-on：强制 OpenXR；初始化失败退出码=3"
    }
    "fallback" {
        # 无头显时验收「头显里会看到什么」：把世界空间课程板+舒适度晕影摆进研究室，
        # 自动截图到 E:\ZCODE\work\V19\deliver\xr\after\（脚本内建，非真实立体渲染）。
        $shotDir = "E:\ZCODE\work\V19\deliver\xr\after"
        $sceneArgs = @("--scene", "res://scenes/xr/research_room_xr.tscn", "--", "--xrfallbackshot=$shotDir")
        $desc = "fallback：桌面模拟头显视野，自动截图（非双眼立体、非手柄追踪）"
    }
}

$allArgs = $common + $sceneArgs
Write-Preflight ("[XR-PREFLIGHT] {0}" -f $desc)
Write-Preflight ("[XR-PREFLIGHT] command=`"{0}`" {1}" -f $godot, ($allArgs -join " "))
if ($DryRun) {
    Write-Preflight "[XR-PREFLIGHT] DryRun：不启动引擎"
    exit 0
}

Start-Process -FilePath $godot -ArgumentList $allArgs -WorkingDirectory $project | Out-Null
exit 0