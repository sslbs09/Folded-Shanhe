[CmdletBinding()]
param(
    [string]$OutputDirectory,
    [string]$Godot = 'E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64_console.exe',
    [string]$Node = (Get-Command node -ErrorAction Stop).Source,
    [string]$NodeLicense,
    [string]$VersionTag = '2026-12-25-dual-edition'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $root 'builds\Spatial-Atlas-20261225-dual-edition' }
$out = [IO.Path]::GetFullPath($OutputDirectory)
$licenseDir = Join-Path $out 'Notices'
$teacher = Join-Path $out 'Teacher'

foreach ($path in @(
    'Notices',
    'Teacher\tools\teacher\guide',
    'Teacher\runtime',
    'Teacher\assets\terrain',
    'Teacher\data\editions\lecture',
    'Teacher\data\editions\maoxuan',
    'Teacher\data\experience',
    'Teacher\data\history',
    'Teacher\data\prototype',
    'Teacher\data\terrain_real\hillshade'
)) {
    New-Item -ItemType Directory -Force -Path (Join-Path $out $path) | Out-Null
}

function Invoke-Engine([string[]]$Options) {
    & $Godot @Options
    if ($LASTEXITCODE -ne 0) { throw "Godot failed (exit $LASTEXITCODE)." }
}

# 1. History guard (if present) + import + Unified Desktop export
$guardScript = Join-Path $root 'tools_src\history_guard.gd'
if (Test-Path $guardScript) {
    Invoke-Engine @('--headless','--path',$root,'--script','res://tools_src/history_guard.gd')
}
Invoke-Engine @('--headless','--path',$root,'--import')
$exeOut = Join-Path $out 'ShanheUnified.exe'
Invoke-Engine @('--headless','--path',$root,'--export-release','Unified Desktop',$exeOut)
if (-not (Test-Path $exeOut)) { throw "Export failed: missing $exeOut" }

# 2. Root launchers (ensure CRLF for Windows cmd.exe)
foreach ($cmdName in @('Start-Host.cmd','启动-正常讲座版.cmd','启动-毛选讲课版.cmd')) {
    $src = Join-Path $root $cmdName
    $dst = Join-Path $out $cmdName
    $text = [IO.File]::ReadAllText($src, [Text.UTF8Encoding]::new($false))
    $text = ($text -replace "`r`n", "`n" -replace "`r", "`n") -replace "`n", "`r`n"
    [IO.File]::WriteAllText($dst, $text, [Text.UTF8Encoding]::new($false))
}

# 3. Complete Teacher web console, student web client, guide images, 3D terrain & runtime data
$teacherFiles = @(
    'tools/teacher/server.js',
    'tools/teacher/index.html',
    'tools/teacher/student.html',
    'tools/teacher/anniversary.html',
    'tools/teacher/make_qr.py',
    'assets/terrain/shanhe_terrain.glb',
    'data/editions/lecture/timeline_nodes.json',
    'data/editions/maoxuan/lectures.json',
    'data/experience/timeline_nodes.json',
    'data/experience/map_view.json',
    'data/history/sources.json',
    'data/history/documents.json',
    'data/history/anniversary_slice.json',
    'data/history/canonical_facts.json',
    'data/history/events.json',
    'data/history/evidence_items.json',
    'data/history/fact_cards.json',
    'data/history/places.json',
    'data/history/review_task.json',
    'data/history/teaching_flow.json',
    'data/prototype/locations_v09.json',
    'data/prototype/ops_v09.json',
    'data/prototype/battle_map_v08.json',
    'data/prototype/campaign_routes_1935.json',
    'data/prototype/provinces_plan.json',
    'data/prototype/gouba_meeting.json',
    'data/prototype/gouba_snapshots.json',
    'data/terrain_real/chishui_river_layer.json',
    'data/terrain_real/hillshade/manifest.json',
    'data/terrain_real/hillshade/global_relief.jpg',
    'data/terrain_real/hillshade/zg_relief.jpg'
)
foreach ($rel in $teacherFiles) {
    $src = Join-Path $root $rel
    if (-not (Test-Path $src)) { throw "Missing required package file: $src" }
    $dst = Join-Path $teacher $rel
    $dstDir = Split-Path -Parent $dst
    if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
    Copy-Item -LiteralPath $src -Destination $dst -Force
}

# Copy all guide images
$guideSrc = Join-Path $root 'tools\teacher\guide'
Get-ChildItem -LiteralPath $guideSrc -File | ForEach-Object {
    Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $teacher "tools\teacher\guide\$($_.Name)") -Force
}

# Bundled Node runtime + Teacher\Start-Teacher.cmd helper
Copy-Item -LiteralPath $Node -Destination (Join-Path $teacher 'runtime\node.exe') -Force
$nodeVersion = (& $Node --version).Trim()
$teacherLaunch = @(
    '@echo off',
    'chcp 65001 >nul',
    'cd /d "%~dp0"',
    'start "" /min "%~dp0runtime\node.exe" "%~dp0tools\teacher\server.js" %*',
    'timeout /t 2 /nobreak >nul',
    'start "" "http://127.0.0.1:8765/"'
) -join "`r`n"
[IO.File]::WriteAllText((Join-Path $teacher 'Start-Teacher.cmd'), $teacherLaunch + "`r`n", [Text.UTF8Encoding]::new($false))

# Ensure no runtime/temp artifacts leak into Teacher
foreach ($dirty in @(
    (Join-Path $teacher 'data\copy_overrides'),
    (Join-Path $teacher 'tools\teacher\student-qr.png')
)) {
    if (Test-Path $dirty) { Remove-Item -LiteralPath $dirty -Recurse -Force }
}

# 4. Documentation & Notices
Copy-Item -LiteralPath (Join-Path $root 'docs\Spatial-Atlas.md') -Destination (Join-Path $out '使用说明.md') -Force
Copy-Item -LiteralPath (Join-Path $root 'docs\纪念稿_四渡赤水.md') -Destination (Join-Path $out '纪念稿_四渡赤水.md') -Force

$licenseOut = Join-Path $licenseDir "Node-$nodeVersion-LICENSE.txt"
$nodeDirLicense = Join-Path (Split-Path -Parent $Node) 'LICENSE'
if ($NodeLicense -and (Test-Path $NodeLicense)) {
    Copy-Item -LiteralPath $NodeLicense -Destination $licenseOut -Force
} elseif (Test-Path $nodeDirLicense) {
    Copy-Item -LiteralPath $nodeDirLicense -Destination $licenseOut -Force
} else {
    try {
        Invoke-WebRequest "https://raw.githubusercontent.com/nodejs/node/$nodeVersion/LICENSE" -OutFile $licenseOut -TimeoutSec 20
    } catch {
        $fallbackLic = Get-ChildItem -Path (Join-Path (Split-Path -Parent (Split-Path -Parent $root)) 'releases') -Filter 'Node-*-LICENSE.txt' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($fallbackLic) { Copy-Item -LiteralPath $fallbackLic.FullName -Destination $licenseOut -Force }
        else { throw }
    }
}

foreach ($file in @(
    'assets/fonts/NotoSerifSC-OFL.txt',
    'assets/fonts/SourceHanSans-OFL.txt',
    'assets/figures/source/LICENSE-MAKEHUMAN-CC0.md',
    'docs/GeoAudit-01_地理审查报告.md',
    'docs/苟坝会议人物肖像与授权档案.md',
    'docs/FACT_AUDIT_REPORT_20261225.md'
)) {
    $src = Join-Path $root $file
    if (Test-Path $src) { Copy-Item -LiteralPath $src -Destination $licenseDir -Force }
}
Copy-Item -LiteralPath (Join-Path $root 'assets/figures/README.md') -Destination (Join-Path $licenseDir 'Figures.md') -Force
Copy-Item -LiteralPath (Join-Path $root 'data/prototype/campaign_routes_1935.json') -Destination (Join-Path $licenseDir 'Campaign-sources.json') -Force
Invoke-Engine @('--headless','--path',$PSScriptRoot,'--script',(Join-Path $PSScriptRoot 'export_engine_notices.gd'),'--',(Join-Path $licenseDir 'Godot.txt'))

# 5. RELEASE_INFO.json
$guardReportPath = Join-Path $root 'docs\evidence\HISTORYGUARD\history_guard_report.json'
$guardInfo = $null
if (Test-Path $guardReportPath) {
    $gr = Get-Content -LiteralPath $guardReportPath -Raw | ConvertFrom-Json
    $guardInfo = [ordered]@{
        result = [string]$gr.result
        checks = [int]$gr.checks
        failures = [int]$gr.failure_count
        report = 'docs/evidence/HISTORYGUARD/history_guard_report.json'
    }
}

$artifactRelPaths = @(
    'ShanheUnified.exe',
    'Start-Host.cmd',
    '启动-正常讲座版.cmd',
    '启动-毛选讲课版.cmd',
    'Teacher\tools\teacher\server.js',
    'Teacher\tools\teacher\index.html',
    'Teacher\tools\teacher\student.html',
    'Teacher\tools\teacher\anniversary.html',
    'Teacher\assets\terrain\shanhe_terrain.glb',
    'Teacher\runtime\node.exe'
)
if (Test-Path (Join-Path $out 'ShanheUnified.pck')) { $artifactRelPaths += 'ShanheUnified.pck' }

$artifacts = @()
foreach ($rel in $artifactRelPaths) {
    $full = Join-Path $out $rel
    if (Test-Path $full) {
        $artifacts += [ordered]@{
            path = $rel.Replace('\','/')
            bytes = (Get-Item -LiteralPath $full).Length
            sha256 = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLower()
        }
    }
}

$godotVer = ((& $Godot --version) | Select-Object -First 1).Trim()
$sourceHead = (& git -C $root rev-parse HEAD).Trim()
$sourceShort = (& git -C $root rev-parse --short HEAD).Trim()
$sourceBranch = (& git -C $root rev-parse --abbrev-ref HEAD).Trim()

$manifest = [ordered]@{
    product = 'Spatial Atlas / 折叠的山河（双版本统一课堂包）'
    version = $VersionTag
    built_at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    source_head = $sourceHead
    source_head_short = $sourceShort
    git_branch = $sourceBranch
    godot = $godotVer
    node_bundled = $nodeVersion
    export_preset = 'Unified Desktop'
    editions = [ordered]@{
        lecture = [ordered]@{
            label = '正常讲座版（档案纸 + 黄铜）'
            one_click = '双击 启动-正常讲座版.cmd（默认端口 8765，自动生成随机配对码并打开浏览器）'
            cli_server = 'Start-Host.cmd --server --edition lecture --port 8765 --lan'
            cli_host = 'ShanheUnified.exe -- --edition=lecture --teacher-host=<IP> --teacher-port=8765 --teacher-token=<配对码>'
        }
        maoxuan = [ordered]@{
            label = '毛选讲课版（宣纸 + 朱砂）'
            one_click = '双击 启动-毛选讲课版.cmd（默认端口 8800，自动生成随机配对码并打开浏览器）'
            cli_server = 'Start-Host.cmd --server --edition maoxuan --port 8800 --lan'
            cli_host = 'ShanheUnified.exe -- --edition=maoxuan --teacher-host=<IP> --teacher-port=8800 --teacher-token=<配对码>'
        }
    }
    history_guard = $guardInfo
    map_review = [ordered]@{
        status = 'unapproved'
        review_number = ''
        note = '底图：AWS Terrain Tiles（DEM）；省界：简化今省界示意（provinces_plan.json）；河道：© OpenStreetMap contributors（802点干流）；路线：天地图“图”步长征路专题（源图审图号 GS（2026）5208号，本项目派生图未送审）。公开前须按《地图管理条例》送审或改用标准地图/天地图。'
    }
    route_source = [ordered]@{
        name = '天地图“图”步长征路专题'
        url = 'https://www.tianditu.gov.cn/changzheng/'
        source_map_review_number = 'GS（2026）5208号'
        note = '源图审图号不等于本项目派生图审图号；派生图未送审。'
    }
    boundaries = @(
        '局域网 /ws、/api/pairing、/api/data 需要本次启动的随机配对码；无码/错码返回 403。',
        '地图为公里级教学示意，审图状态 unapproved，仅校内教学/评审使用。',
        '真 OpenXR 头显未实测；无头显环境自动走桌面模式或单眼模拟演示视野。',
        '正常讲座版与毛选讲课版内容、主题、文案覆盖稿严格按版本隔离保存。'
    )
    artifacts = $artifacts
}
[IO.File]::WriteAllText((Join-Path $out 'RELEASE_INFO.json'), ($manifest | ConvertTo-Json -Depth 8) + "`r`n", [Text.UTF8Encoding]::new($false))
Write-Output "EXPORT_DONE: $out"
