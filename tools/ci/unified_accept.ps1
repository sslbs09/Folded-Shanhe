# 统一入口包一键验收：入口、切片、完整课程、VR 全作品、苟坝会议、全局菜单
$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$pkg = Join-Path $root "builds\Unified\ShanheUnified.exe"
$infoPath = Join-Path $root "builds\Unified\RELEASE_INFO.json"
$logDir = Join-Path $root "docs\accept_unified"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null

if (-not (Test-Path -LiteralPath $pkg)) { throw "统一包不存在：$pkg" }
$info = Get-Content -LiteralPath $infoPath -Raw | ConvertFrom-Json
$hash = (Get-FileHash -LiteralPath $pkg -Algorithm SHA256).Hash
if ($hash -ne $info.artifact.sha256) {
    throw "包体 SHA256 不匹配：期望 $($info.artifact.sha256)，实际 $hash"
}
Write-Host "[UNIFIED] artifact OK: $($info.artifact.bytes) bytes, SHA256 $hash"

$script:checks = 0
$script:failures = 0

function Invoke-Checked([string]$name, [string[]]$argv) {
    $log = Join-Path $logDir "$name.log"
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $pkg
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    foreach ($a in $argv) { $psi.ArgumentList.Add($a) }
    $proc = [System.Diagnostics.Process]::new()
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    $text = $stdout + "`n" + $stderr
    $text | Set-Content -LiteralPath $log -Encoding utf8
    return [pscustomobject]@{ Code = $proc.ExitCode; Text = $text; Log = $log }
}

function Assert-Pass([string]$name, $result, [string]$pattern) {
    if ($result.Code -eq 0 -and $result.Text -match $pattern) {
        Write-Host "[UNIFIED] PASS: $name"
        $script:checks++
    } else {
        Write-Host "[UNIFIED] FAIL: $name (exit=$($result.Code), log=$($result.Log))"
        $script:failures++
    }
}

$hub = Invoke-Checked "hub" @("--headless", "--", "--hubtest")
Assert-Pass "hub" $hub '\[HUB\] PASS'
Assert-Pass "global_menu" $hub '\[APPNAV\] enabled=true'

$slice = Invoke-Checked "slice" @("--headless", "--", "--hubroute=slice", "--anniv-autotest")
Assert-Pass "slice" $slice '\[ANNIV-AUTOTEST\] PASS'

$course = Invoke-Checked "course" @("--headless", "--quit-after", "300", "--", "--hubroute=course")
Assert-Pass "course" $course '\[BOOT\] 6/6'

$vr = Invoke-Checked "vr" @("--headless", "--quit-after", "300", "--", "--hubroute=vr")
Assert-Pass "vr" $vr '\[VRWHOLE\] route=research_room_xr'

$meeting = Invoke-Checked "meeting" @("--headless", "--quit-after", "300", "--", "--hubroute=meeting")
Assert-Pass "meeting" $meeting '\[GOUBA\] entry dialogue=true'

if ($script:failures -gt 0) {
    Write-Host "[UNIFIED-ACCEPT] checks=$($script:checks) failures=$($script:failures)"
    exit 1
}
Write-Host "[UNIFIED-ACCEPT] checks=$($script:checks) failures=0"
Write-Host "UNIFIED_ACCEPT_PASS"
exit 0
