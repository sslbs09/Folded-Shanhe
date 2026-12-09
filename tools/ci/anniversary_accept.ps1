param(
    [string]$Godot = "E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64_console.exe",
    [string]$Package = ""
)

$ErrorActionPreference = "Stop"
$Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if ([string]::IsNullOrWhiteSpace($Package)) {
    $Package = Join-Path $Repo "builds\AnniversarySlice\AnniversarySlice.exe"
}
$OutDir = Join-Path $Repo "docs\accept"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$script:Failures = New-Object System.Collections.Generic.List[string]
$script:Checks = 0

function Invoke-Checked {
    param(
        [string]$Name,
        [string]$LogName,
        [scriptblock]$Action,
        [string]$Expect = ""
    )
    $script:Checks++
    $log = Join-Path $OutDir $LogName
    Write-Host "[ACCEPT] $Name ..."
    $output = & $Action 2>&1
    $code = $LASTEXITCODE
    $output | Tee-Object -FilePath $log
    $text = ($output | Out-String)
    if ($code -ne 0) {
        $script:Failures.Add("$Name (exit $code)")
        Write-Host "[ACCEPT] FAIL: $Name (exit $code)"
        return $false
    }
    if (-not [string]::IsNullOrWhiteSpace($Expect) -and $text -notmatch $Expect) {
        $script:Failures.Add("$Name (missing expected output: $Expect)")
        Write-Host "[ACCEPT] FAIL: $Name (missing expected output: $Expect)"
        return $false
    }
    Write-Host "[ACCEPT] PASS: $Name"
    return $true
}

function Invoke-PackageChecked {
    param(
        [string]$Name,
        [string]$LogName,
        [string[]]$ArgList,
        [string]$Expect = "",
        [string]$Forbid = ""
    )
    $script:Checks++
    $log = Join-Path $OutDir $LogName
    $err = Join-Path $OutDir ($LogName -replace '\.log$', '.err')
    Remove-Item -LiteralPath $log, $err -Force -ErrorAction SilentlyContinue
    Write-Host "[ACCEPT] $Name ..."
    $proc = Start-Process -FilePath $Package -ArgumentList $ArgList `
        -RedirectStandardOutput $log -RedirectStandardError $err -PassThru -Wait
    $output = ""
    if (Test-Path -LiteralPath $log) { $output += [string](Get-Content -LiteralPath $log -Raw) }
    if (Test-Path -LiteralPath $err) { $output += [string](Get-Content -LiteralPath $err -Raw) }
    Write-Host $output
    if ($null -eq $proc.ExitCode -or $proc.ExitCode -ne 0) {
        $script:Failures.Add("$Name (exit $($proc.ExitCode))")
        Write-Host "[ACCEPT] FAIL: $Name (exit $($proc.ExitCode))"
        return $false
    }
    if (-not [string]::IsNullOrWhiteSpace($Expect) -and $output -notmatch $Expect) {
        $script:Failures.Add("$Name (missing expected output: $Expect)")
        Write-Host "[ACCEPT] FAIL: $Name (missing expected output: $Expect)"
        return $false
    }
    if (-not [string]::IsNullOrWhiteSpace($Forbid) -and $output -match $Forbid) {
        $script:Failures.Add("$Name (forbidden output: $Forbid)")
        Write-Host "[ACCEPT] FAIL: $Name (forbidden output: $Forbid)"
        return $false
    }
    Write-Host "[ACCEPT] PASS: $Name"
    return $true
}

if (-not (Test-Path -LiteralPath $Godot)) { throw "Godot not found: $Godot" }
if (-not (Test-Path -LiteralPath $Package)) { throw "Package not found: $Package" }

$releasePath = Join-Path (Split-Path -Parent $Package) "RELEASE_INFO.json"
if (Test-Path -LiteralPath $releasePath) {
    $release = Get-Content -LiteralPath $releasePath -Raw | ConvertFrom-Json
    if ($null -eq $release.artifact -or [string]::IsNullOrWhiteSpace($release.artifact.sha256)) {
        throw "RELEASE_INFO.json missing artifact.sha256"
    }
    $actual = Get-Item -LiteralPath $Package
    $actualHash = (Get-FileHash -LiteralPath $Package -Algorithm SHA256).Hash
    if ($actual.Length -ne [int64]$release.artifact.bytes -or $actualHash -ne [string]$release.artifact.sha256) {
        throw "Artifact mismatch: bytes=$($actual.Length) sha256=$actualHash"
    }
    Write-Host "[ACCEPT] artifact OK: $($actual.Length) bytes, SHA256 $actualHash"
} else {
    throw "RELEASE_INFO.json not found next to package: $releasePath"
}

Invoke-Checked "history_guard" "history_guard.log" -Expect 'HISTORYGUARD_PASS' {
    & $Godot --headless --path $Repo --script res://tools_src/history_guard.gd
} | Out-Null

Invoke-Checked "source_autotest" "source_autotest.log" -Expect 'ANNIV-AUTOTEST\] PASS' {
    & $Godot --headless --path $Repo "res://scenes/experience/anniversary_slice.tscn" -- --anniversary --anniv-autotest
} | Out-Null

Invoke-PackageChecked "package_autotest" "package_autotest.log" @("--headless", "--", "--anniversary", "--anniv-autotest") -Expect 'ANNIV-AUTOTEST\] PASS' | Out-Null

Invoke-PackageChecked "package_intro" "package_intro.log" @("--headless", "--", "--anniversary", "--anniv-introtest") -Expect 'ANNIV-INTRO\] PASS' | Out-Null

Invoke-PackageChecked "package_layout_1600" "package_layout_1600.log" @("--resolution", "1600x900", "--", "--anniversary", "--anniv-layoutcheck") -Expect 'ANNIV-LAYOUT:A08 初始' -Forbid 'overflow=true|overlap_footer=true|footer_offscreen=true' | Out-Null

Invoke-PackageChecked "package_layout_1366" "package_layout_1366.log" @("--resolution", "1366x768", "--", "--anniversary", "--anniv-layoutcheck") -Expect 'ANNIV-LAYOUT:A08 初始' -Forbid 'overflow=true|overlap_footer=true|footer_offscreen=true' | Out-Null

Invoke-PackageChecked "package_record" "package_record.log" @("--headless", "--", "--anniversary", "--anniv-recordtest") -Expect 'exported=true.*exists=true' | Out-Null

# Window path: launch at A08, wait for the boot log, then close the test process.
$script:Checks++
$winOut = Join-Path $OutDir "package_window_a08.log"
$winErr = Join-Path $OutDir "package_window_a08.err"
Remove-Item -LiteralPath $winOut, $winErr -Force -ErrorAction SilentlyContinue
$proc = Start-Process -FilePath $Package -ArgumentList "--", "--anniversary", "--chapter=A08" `
    -RedirectStandardOutput $winOut -RedirectStandardError $winErr -PassThru
Start-Sleep -Seconds 12
$windowText = ""
$windowErrText = ""
if (Test-Path -LiteralPath $winOut) { $windowText = [string](Get-Content -LiteralPath $winOut -Raw) }
if (Test-Path -LiteralPath $winErr) { $windowErrText = [string](Get-Content -LiteralPath $winErr -Raw) }
if ($null -eq $windowText) { $windowText = "" }
if ($null -eq $windowErrText) { $windowErrText = "" }
if (-not $proc.HasExited) { $proc.Kill(); Start-Sleep -Milliseconds 300 }
if ($windowText -notmatch "chapter A08" -or $windowErrText.Trim().Length -ne 0) {
    $script:Failures.Add("package_window_a08")
    Write-Host "[ACCEPT] FAIL: package_window_a08"
} else {
    Write-Host "[ACCEPT] PASS: package_window_a08"
}

Write-Host ""
Write-Host "[ACCEPT] checks=$script:Checks failures=$($script:Failures.Count)"
if ($script:Failures.Count -eq 0) {
    Write-Host "ANNIVERSARY_ACCEPT_PASS"
    exit 0
}
$script:Failures | ForEach-Object { Write-Host " - $_" }
Write-Host "ANNIVERSARY_ACCEPT_FAIL"
exit 1
