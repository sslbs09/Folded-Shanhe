[CmdletBinding()]
param(
    [string]$OutputDirectory,
    [string]$Godot = 'E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64_console.exe',
    [string]$Node = (Get-Command node -ErrorAction Stop).Source,
    [string]$NodeLicense
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $root 'builds\SpatialAtlas' }
$out = [IO.Path]::GetFullPath($OutputDirectory)
$licenseDir = Join-Path $out 'Notices'
$teacher = Join-Path $out 'Teacher'
foreach ($path in @('Windows','XR','Notices','Teacher\tools\teacher','Teacher\runtime','Teacher\data\prototype','Teacher\data\experience','Teacher\data\history','Teacher\data\terrain_real\hillshade')) {
    New-Item -ItemType Directory -Force -Path (Join-Path $out $path) | Out-Null
}
function Invoke-Engine([string[]]$Options) {
    & $Godot @Options
    if ($LASTEXITCODE -ne 0) { throw "Godot failed (exit $LASTEXITCODE)." }
}
Invoke-Engine @('--headless','--path',$root,'--script','res://tools_src/history_guard.gd')
Invoke-Engine @('--headless','--path',$root,'--import')
Invoke-Engine @('--headless','--path',$root,'--export-release','Student Desktop',(Join-Path $out 'Windows\Shanhe.exe'))
Invoke-Engine @('--headless','--path',$root,'--export-release','Student OpenXR',(Join-Path $out 'XR\ShanheXR.exe'))
# The web server resolves these files relative to its own location.
$webFiles = @(
    'tools/teacher/server.js','tools/teacher/index.html',
    'data/prototype/locations_v09.json','data/prototype/ops_v09.json','data/prototype/battle_map_v08.json','data/prototype/campaign_routes_1935.json',
    'data/experience/timeline_nodes.json','data/experience/map_view.json','data/history/sources.json',
    'data/terrain_real/chishui_river_layer.json','data/terrain_real/hillshade/manifest.json',
    'data/terrain_real/hillshade/global_relief.jpg','data/terrain_real/hillshade/zg_relief.jpg'
)
foreach ($file in $webFiles) {
    Copy-Item -LiteralPath (Join-Path $root $file) -Destination (Join-Path $teacher $file)
}
Copy-Item -LiteralPath $Node -Destination (Join-Path $teacher 'runtime\node.exe')
$nodeVersion = (& $Node --version).Trim()
$licenseOut = Join-Path $licenseDir "Node-$nodeVersion-LICENSE.txt"
if ($NodeLicense) { Copy-Item -LiteralPath $NodeLicense -Destination $licenseOut }
else { Invoke-WebRequest "https://raw.githubusercontent.com/nodejs/node/$nodeVersion/LICENSE" -OutFile $licenseOut }
$utf = [Text.UTF8Encoding]::new($false)
$teacherLaunch = @('@echo off','cd /d "%~dp0"','start "" /min "%~dp0runtime\node.exe" "%~dp0tools\teacher\server.js"','timeout /t 2 /nobreak >nul','start "" "http://127.0.0.1:8765/"') -join "`r`n"
[IO.File]::WriteAllText((Join-Path $teacher 'Start-Teacher.cmd'),$teacherLaunch + "`r`n",[Text.Encoding]::ASCII)
foreach ($file in @('assets/fonts/NotoSerifSC-OFL.txt','assets/fonts/SourceHanSans-OFL.txt','assets/figures/source/LICENSE-MAKEHUMAN-CC0.md')) {
    Copy-Item -LiteralPath (Join-Path $root $file) -Destination $licenseDir
}
Copy-Item -LiteralPath (Join-Path $root 'assets/figures/README.md') -Destination (Join-Path $licenseDir 'Figures.md')
Copy-Item -LiteralPath (Join-Path $root 'data/prototype/campaign_routes_1935.json') -Destination (Join-Path $licenseDir 'Campaign-sources.json')
foreach ($file in @('docs/GeoAudit-01_地理审查报告.md','docs/苟坝会议人物肖像与授权档案.md')) {
    Copy-Item -LiteralPath (Join-Path $root $file) -Destination $licenseDir
}
Copy-Item -LiteralPath (Join-Path $root 'docs/Spatial-Atlas.md') -Destination (Join-Path $out '使用说明.md')
Invoke-Engine @('--headless','--path',$PSScriptRoot,'--script',(Join-Path $PSScriptRoot 'export_engine_notices.gd'),'--',(Join-Path $licenseDir 'Godot.txt'))
$guardReportPath = Join-Path $root 'docs\evidence\HISTORYGUARD\history_guard_report.json'
$guardReport = Get-Content -LiteralPath $guardReportPath -Raw | ConvertFrom-Json
$artifactPaths = @(
    'Windows\Shanhe.exe',
    'XR\ShanheXR.exe',
    'Teacher\Start-Teacher.cmd'
)
$artifacts = @()
foreach ($rel in $artifactPaths) {
    $full = Join-Path $out $rel
    $artifacts += [ordered]@{
        path = $rel.Replace('\','/')
        bytes = (Get-Item -LiteralPath $full).Length
        sha256 = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLower()
    }
}
$manifest = [ordered]@{
    product = 'Spatial Atlas / 折叠的山河'
    version = Split-Path -Leaf $out
    built_at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    git_commit = (& git -C $root rev-parse --short HEAD).Trim()
    git_branch = (& git -C $root rev-parse --abbrev-ref HEAD).Trim()
    history_guard = [ordered]@{
        result = [string]$guardReport.result
        checks = [int]$guardReport.checks
        failures = [int]$guardReport.failure_count
        report = 'docs/evidence/HISTORYGUARD/history_guard_report.json'
    }
    map_review = [ordered]@{
        status = 'unapproved'
        review_number = ''
        note = '底图：AWS Terrain Tiles（DEM）；河道：© OpenStreetMap contributors；路线：天地图“图”步长征路专题（源图审图号 GS（2026）5208号，本项目派生图未送审）。公开前须按《地图管理条例》送审或改用标准地图/天地图。'
    }
    route_source = [ordered]@{
        name = '天地图“图”步长征路专题'
        url = 'https://www.tianditu.gov.cn/changzheng/'
        source_map_review_number = 'GS（2026）5208号'
        note = '源图审图号不等于本项目派生图审图号；派生图未送审。'
    }
    artifacts = $artifacts
}
[IO.File]::WriteAllText((Join-Path $out 'RELEASE_INFO.json'), ($manifest | ConvertTo-Json -Depth 6) + "`r`n", [Text.UTF8Encoding]::new($false))
Write-Output $out