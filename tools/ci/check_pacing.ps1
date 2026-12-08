param(
    [string]$Doc = ""
)

$ErrorActionPreference = "Stop"
$Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if ([string]::IsNullOrWhiteSpace($Doc)) {
    $Doc = Join-Path $Repo "docs\ANNIVERSARY_SLICE_讲授节奏.md"
}
if (-not (Test-Path -LiteralPath $Doc)) { throw "Pacing doc not found: $Doc" }

$lines = Get-Content -LiteralPath $Doc -Encoding UTF8
$rows = @()
foreach ($line in $lines) {
    if ($line -match '^##\s+(\d+):(\d+)[–-](\d+):(\d+)\s*｜\s*(.+)$') {
        $start = [int]$Matches[1] * 60 + [int]$Matches[2]
        $end = [int]$Matches[3] * 60 + [int]$Matches[4]
        $rows += [pscustomobject]@{ Start = $start; End = $end; Title = $Matches[5].Trim() }
    }
}

if ($rows.Count -ne 8) {
    Write-Host "PACING_FAIL: expected 8 chapters, got $($rows.Count)"
    exit 1
}

$errors = @()
for ($i = 0; $i -lt $rows.Count; $i++) {
    if ($rows[$i].End -le $rows[$i].Start) { $errors += "chapter $($i + 1) has non-positive duration" }
    if ($i -gt 0 -and $rows[$i].Start -ne $rows[$i - 1].End) {
        $errors += "chapter $($i + 1) does not start at previous end"
    }
}
$total = $rows[-1].End - $rows[0].Start
if ($total -ne 1470) { $errors += "total is $total seconds, expected 1470 (24:30)" }

$report = @()
$rows | ForEach-Object {
    $duration = $_.End - $_.Start
    $report += ("{0:mm\:ss}-{1:mm\:ss}  {2,4}s  {3}" -f [timespan]::FromSeconds($_.Start), [timespan]::FromSeconds($_.End), $duration, $_.Title)
}
$report += "TOTAL=$total seconds (24:30 expected)"
if ($errors.Count -gt 0) {
    $errors | ForEach-Object { $report += "PACING_FAIL: $_" }
} else {
    $report += "PACING_PASS"
}

$report | ForEach-Object { Write-Host $_ }
$logDir = Join-Path $Repo "docs\accept"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir "pacing_check.log"
[System.IO.File]::WriteAllLines($log, $report, [System.Text.UTF8Encoding]::new($false))

if ($errors.Count -gt 0) { exit 1 }
exit 0
