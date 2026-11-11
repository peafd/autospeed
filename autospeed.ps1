Set-StrictMode -Version Latest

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

# CSV schema: the network stats only. The CLI's full row ends in Share,IP;
# the run step strips those two fields before appending.
$csvHeader = 'Timestamp,Server Name,Address,Ping,Jitter,Download,Upload'
$csvOutputPath = Join-Path -Path $PSScriptRoot -ChildPath 'speedtest.csv'

# First run: no file yet. Also re-seeds a zero-byte file left by a killed run.
# Existing file: only accept our exact schema — a legacy 9-column file must be
# renamed aside first, or 7-column rows would mix into its history.
if (-not (Test-Path -LiteralPath $csvOutputPath) -or (Get-Item -LiteralPath $csvOutputPath).Length -eq 0) {
    [IO.File]::WriteAllText($csvOutputPath, "$csvHeader`r`n", [Text.UTF8Encoding]::new($false))
}
else {
    $firstLine = Get-Content -LiteralPath $csvOutputPath -TotalCount 1
    if ($firstLine -ne $csvHeader) {
        throw "Existing '$csvOutputPath' does not match the current 7-column schema; if it is a legacy 9-column file, rename it aside (e.g. speedtest-legacy.csv) and re-run."
    }
}

# Schema-drift guard before trimming: ask the CLI for its own header (exits
# without running a test) and require the exact canonical 9-column string.
# A naive split count on rows cannot do this job: a comma inside a quoted
# 'Server Name' looks like an extra field.
$cliHeader = 'Timestamp,Server Name,Address,Ping,Jitter,Download,Upload,Share,IP'
$actualHeader = ((librespeed-cli --csv-header) -join ' ').Trim()
if ($actualHeader -ne $cliHeader) {
    throw "librespeed-cli's CSV schema has drifted; header is '$actualHeader'."
}

# Run the test and append one row. Captured instead of '>' redirection ('>'
# writes UTF-16 in PS 5.1); appended as explicit UTF-8 without BOM.
$output = & librespeed-cli --csv
if ($LASTEXITCODE -ne 0) {
    throw "librespeed-cli speed test failed with exit code $LASTEXITCODE."
}
foreach ($line in $output) {
    $fields = @($line -split ',')
    if ($fields.Count -lt 9) {
        throw "Unexpected CSV row ($($fields.Count) fields, expected at least 9); refusing to append '$line'."
    }
    # Drop Share,IP: these last two fields are never quoted, so trimming from
    # the right is comma-safe; quoted commas elsewhere (Server Name) survive
    # the re-join intact.
    $row = ($fields[0..($fields.Count - 3)]) -join ','
    [IO.File]::AppendAllText($csvOutputPath, $row + "`r`n", [Text.UTF8Encoding]::new($false))
}