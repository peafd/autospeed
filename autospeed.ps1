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

$csvHeader = 'Timestamp,Server Name,Address,Ping,Jitter,Download,Upload'
$csvOutputPath = Join-Path -Path $PSScriptRoot -ChildPath 'speedtest.csv'

# first run checks if file exist and populates table headers if not.
# subsequent runs confirm file headers are accurate and up to date.
if (-not (Test-Path -LiteralPath $csvOutputPath) -or (Get-Item -LiteralPath $csvOutputPath).Length -eq 0) {
    [IO.File]::WriteAllText($csvOutputPath, "$csvHeader`r`n", [Text.UTF8Encoding]::new($false))
}
else {
    $firstLine = Get-Content -LiteralPath $csvOutputPath -TotalCount 1
    if ($firstLine -ne $csvHeader) {
        throw "Existing '$csvOutputPath' is corrupt."
    }
}

# schema drift guard
$cliHeader = 'Timestamp,Server Name,Address,Ping,Jitter,Download,Upload,Share,IP'
$actualHeader = ((librespeed-cli --csv-header) -join ' ').Trim()
if ($actualHeader -ne $cliHeader) {
    throw "librespeed-cli's CSV schema has drifted; header is '$actualHeader'."
}

# writes UTF-16 in PS 5.1 appended as explicit UTF-8 without BOM
$output = & librespeed-cli --csv
if ($LASTEXITCODE -ne 0) {
    throw "librespeed-cli speed test failed with exit code $LASTEXITCODE."
}
foreach ($line in $output) {
    $fields = @($line -split ',')
    if ($fields.Count -lt 9) {
        throw "Unexpected CSV row ($($fields.Count) fields, expected at least 9); refusing to append '$line'."
    }
    # drop unwanted table columns
    $row = ($fields[0..($fields.Count - 3)]) -join ','
    [IO.File]::AppendAllText($csvOutputPath, $row + "`r`n", [Text.UTF8Encoding]::new($false))
}

# mirror the latest rows into the Ninja agent's device custom field so makereport.ps1 can
# collect them centrally. Gate on the agent CLI file - the exact path Ninja's own CLI shim
# looks for - so machines with leftover CLI shims but no agent skip this silently
$agentCliPath = Join-Path -Path $env:ProgramData -ChildPath 'NinjaRMMAgent\ninjarmm-cli.exe'
if ((Test-Path -LiteralPath $agentCliPath -PathType Leaf -ErrorAction SilentlyContinue) -and (Get-Command Ninja-Property-Set-Piped -ErrorAction SilentlyContinue)) {
    # shortcut: field holds the last 100 rows; raise -Last if reports need more history
    $lastRows = @(Get-Content -LiteralPath $csvOutputPath | Select-Object -Skip 1 | Select-Object -Last 100)
    # 2>&1 | Out-Null keeps the shim's own Write-Error chatter out of the run output
    ($lastRows -join "`n") | Ninja-Property-Set-Piped -Name speedtestHistory 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Ninja-Property-Set-Piped failed with exit code $LASTEXITCODE; custom field 'speedtestHistory' not updated"
    }
}
