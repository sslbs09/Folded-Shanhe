# V12 Windows 导出脚本（桌面包 + XR 包）
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File tools\export_windows.ps1
# 说明：
#   - export_presets.cfg 与 builds/ 均在 .gitignore，不进入仓库。
#   - 两个包使用同一工程，仅主场景不同：完整体验 / XR 入口。
#   - 需要已安装与引擎同版本的导出模板（4.7.2.stable）。

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$godot = "E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
$out = Join-Path $root "builds"
New-Item -ItemType Directory -Force -Path $out | Out-Null

$preset = @"
[preset.0]

name="Windows Desktop"
platform="Windows Desktop"
runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter="*.png"
exclude_filter=""
export_path=""
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false

[preset.0.options]

custom_template/debug=""
custom_template/release=""
debug/export_console_wrapper=1
binary_format/embed_pck=true
texture_format/s3tc_bptc=true
texture_format/etc2_astc=false
binary_format/architecture="x86_64"
codesign/enable=false
application/modify_resources=false
"@
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Join-Path $root "export_presets.cfg"), $preset, $utf8NoBom)

$projectFile = Join-Path $root "project.godot"
$backup = Get-Content $projectFile -Raw -Encoding UTF8

function Export-Scene($scene, $dir, $name) {
    $content = $backup -replace 'run/main_scene="[^"]+"', ('run/main_scene="' + $scene + '"')
    Set-Content -Path $projectFile -Value $content -Encoding UTF8 -NoNewline
    New-Item -ItemType Directory -Force -Path (Join-Path $out $dir) | Out-Null
    $target = Join-Path $out "$dir\$name.exe"
    & $godot --headless --path $root --export-release "Windows Desktop" $target
    if ($LASTEXITCODE -ne 0) { throw "导出失败：$name (exit $LASTEXITCODE)" }
    Write-Host "导出完成：$target"
}

try {
    Export-Scene "res://scenes/experience/research_room.tscn" "LongMarchV12" "LongMarchV12"
    Export-Scene "res://scenes/xr/research_room_xr.tscn" "LongMarchV12_XR" "LongMarchXR"
}
finally {
    Set-Content -Path $projectFile -Value $backup -Encoding UTF8 -NoNewline
}

Write-Host "完成：$out"