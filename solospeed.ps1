Set-StrictMode -Version Latest

# console-only one-off twin of autospeed.ps1: no CSV, no Ninja mirroring.

$cli = Get-Command librespeed-cli -ErrorAction SilentlyContinue
if ($cli) {
    $version = ((& $cli --version) -join ' ')
    if ($version -notmatch '1\.0\.14\b') {
        Write-Warning "librespeed-cli is '$version', expected 1.0.14; continuing"
    }
    $choco = Get-Command choco -ErrorAction SilentlyContinue
    if ($choco -and -not (((& choco pin list --limit-output) -join ' ') -match 'librespeed-cli\|')) {
        Write-Warning "librespeed-cli is not pinned; 'choco upgrade all' may move it off 1.0.14. Pin: choco pin add --name=""'librespeed-cli'"" --version=""'1.0.14'"""
    }
}
else {
    $choco = Get-Command choco -ErrorAction SilentlyContinue
    if ($choco) {
        $admin = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
        if (-not $admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            throw 'Administrator rights required; run elevated and re-run'
        }
        & choco install librespeed-cli --version 1.0.14 -y
        if ($LASTEXITCODE -ne 0) {
            throw "choco install failed with exit code $LASTEXITCODE."
        }
        # Pin while still elevated; unpinned installs drift off 1.0.14 on 'choco upgrade all'.
        & choco pin add --name="'librespeed-cli'" --version="'1.0.14'"
    }
    else {
        throw 'choco is not installed; install it first (https://docs.chocolatey.org/en-us/choco/setup)'
    }
}

# StrictMode property misses on CLI schema drift are non-terminating by default and
# would silently average zeros; escalate so a drifted or empty response hard-stops.
$ErrorActionPreference = 'Stop'

# one retry budget per session: first failure is re-run once, then any failure aborts as flaky.
$retried = $false
$isRetry = $false
$run = 1
$pingSum = 0.0
$jitterSum = 0.0
$downSum = 0.0
$upSum = 0.0
#dimSum :clueless:
$count = 0

while ($run -le 3) {
    $heading = "Running test $run of 3"
    $rowLabel = "run $run"
    if ($isRetry) {
        $heading = "$heading (retry)"
        $rowLabel = "$rowLabel (retry)"
    }
    Write-Host ($heading + '...')

    $output = & librespeed-cli --json
    if ($LASTEXITCODE -ne 0) {
        if ($retried) {
            throw 'Network appears flaky (a second failed run); no average printed.'
        }
        $retried = $true
        $isRetry = $true
        Write-Warning "run $run failed with exit code $LASTEXITCODE; re-running once"
        continue
    }

    $results = @((($output -join "`n") | ConvertFrom-Json))
    # empty stdout yields $null, "[]" yields an empty array -- both falsy as a whole.
    if (-not $results) {
        # exit code 0 but nothing parsed cannot be averaged -- hard stop, not flaky.
        throw "run $run returned no results."
    }

    foreach ($r in $results) {
        # a JSON-null field would otherwise enter the sums as a silent zero.
        if ($null -eq $r.ping -or $null -eq $r.jitter -or $null -eq $r.download -or $null -eq $r.upload) {
            throw "run $run returned a result with null fields."
        }
        $pingSum += $r.ping
        $jitterSum += $r.jitter
        $downSum += $r.download
        $upSum += $r.upload
        $count++
        Write-Host "${rowLabel}: ping $([math]::Round($r.ping, 1)) ms, jitter $([math]::Round($r.jitter, 1)) ms, down $([math]::Round($r.download, 1)) Mbps, up $([math]::Round($r.upload, 1)) Mbps ($($r.server.name))"
    }

    $isRetry = $false
    $run++
}

Write-Host "AVERAGE: ping $([math]::Round($pingSum / $count, 1)) ms, jitter $([math]::Round($jitterSum / $count, 1)) ms, down $([math]::Round($downSum / $count, 1)) Mbps, up $([math]::Round($upSum / $count, 1)) Mbps"
