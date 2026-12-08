# Generates client-facing speed-test reports from NinjaOne.
#
# autospeed.ps1 (run by the Ninja agent on each endpoint) mirrors its last 100 rows into the
# 'speedtestHistory' device custom field. This script reads that field back through the
# NinjaOne REST API and writes one CSV per organization, ready to be sent to the client.
#
# Expects a read-only API key ('accessKeyID:accessKeySecret') in $env:NINJA_API_KEY or -ApiKey.
# Instance defaults to app.ninjarmm.com; accounts on other regions pass theirs, e.g. eu.ninjarmm.com.
param(
    [string]$Org,       # organization name or numeric id; omit for every organization
    [string]$Instance = 'app.ninjarmm.com',
    [string]$ApiKey
)

Set-StrictMode -Version Latest
# Windows PowerShell 5.1 does not negotiate TLS 1.2 by default
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$field = 'speedtestHistory'
$reportHeader = 'Device,Timestamp,Server Name,Address,Ping,Jitter,Download,Upload'
$base = "https://$Instance/v2"

$key = if ($ApiKey) { $ApiKey } else { $env:NINJA_API_KEY }
if (-not $key) {
    throw 'No API key; put accessKeyID:accessKeySecret in $env:NINJA_API_KEY or pass -ApiKey.'
}
$auth = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($key))

function Get-Ninja([string]$path, [hashtable]$query) {
    $parts = foreach ($pair in $query.GetEnumerator()) {
        "$($pair.Key)=$([uri]::EscapeDataString([string]$pair.Value))"
    }
    $separator = if ($parts) { '?' } else { '' }
    Invoke-RestMethod -Uri "$base/$path$separator$($parts -join '&')" -Headers @{ Authorization = $auth }
}

function Get-PropertyValue([object]$object, [string]$name) {
    # PSObject.Properties[k] is $null for missing properties, and '.Value' on $null throws under StrictMode
    $property = $object.PSObject.Properties[$name]
    if ($property) { $property.Value }
}

# resolve -Org (numeric id, exact name, or omitted = every organization)
if ($Org -match '^\d+$') {
    $orgs = @([pscustomobject]@{ id = [int]$Org; name = 'org ' + $Org })
}
else {
    $allOrgs = @(Get-Ninja 'organizations' @{ pageSize = 10000 })
    if ($Org) {
        $found = @($allOrgs | Where-Object { $_.name -eq $Org })
        if ($found.Count -ne 1) {
            throw "Organization '$Org' not found or not unique; organizations: $(($allOrgs | ForEach-Object { $_.name }) -join ', ')"
        }
        $orgs = $found
    }
    else {
        $orgs = $allOrgs
    }
}

foreach ($org in $orgs) {
    $filter = "org = $($org.id)"

    $labels = @{}
    # [array] cast keeps a single-device response iterable the same way as a multi-device one
    foreach ($device in [array](Get-Ninja 'devices-detailed' @{ df = $filter; pageSize = 10000 })) {
        # the API omits fields that do not apply to a device class
        $label = @(
            Get-PropertyValue $device 'systemName'
            Get-PropertyValue $device 'dnsName'
            Get-PropertyValue $device 'hostname'
        ) | Where-Object { $_ } | Select-Object -First 1
        $labels[[int]$device.id] = $label
    }

    # shortcut: single 10000-row page per org; add cursor paging only if an org outgrows it
    $response = Get-Ninja 'queries/custom-fields' @{ df = $filter; fields = $field; pageSize = 10000 }
    # [array] cast wraps a single collapsed record, and an absent 'results' key simply yields no iterations
    $entries = [array](Get-PropertyValue $response 'results')

    $rows = @()
    foreach ($entry in $entries) {
        $fields = Get-PropertyValue $entry 'fields'
        $history = if ($fields) { [string](Get-PropertyValue $fields $field) } else { '' }
        if (-not $history) {
            continue
        }
        $label = $labels[[int]$entry.deviceId]
        if (-not $label) {
            $label = 'device ' + $entry.deviceId
        }
        foreach ($line in ($history -split '\r?\n')) {
            if ($line.Trim()) {
                $rows += '"' + $label + '",' + $line.Trim()
            }
        }
    }

    if ($rows.Count -eq 0) {
        Write-Warning "No '$field' data for organization '$($org.name)'; skipping"
        continue
    }

    $fileName = ('report-' + $org.name + '.csv') -replace '[^\w\-. ]', '_'
    # same file invariants as autospeed.ps1: UTF-8 without BOM, CRLF, unquoted header
    [IO.File]::WriteAllText((Join-Path -Path $PWD -ChildPath $fileName), $reportHeader + "`r`n" + ($rows -join "`r`n") + "`r`n", [Text.UTF8Encoding]::new($false))
    Write-Output "Wrote $fileName ($($rows.Count) rows)"
}
