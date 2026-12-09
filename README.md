# autospeed

Windows speed-test toolkit. `solospeed.ps1` is a one-off speed test engineers run on client endpoints; `autospeed.ps1` and `makereport.ps1` form a NinjaOne reporting pipeline that is not in production yet.

## Run a speed test (engineers)

`solospeed.ps1` runs three consecutive speed tests and prints each result plus an average. It writes nothing to disk and reports nothing anywhere — everything goes to the console only.

1. If it is not already on the workstation, upload `solospeed.ps1` to the C:\ drive root (`C:\solospeed.ps1`).
2. Open NinjaOne's web console: `>_` symbol → PowerShell → System 64-bit. The console is rendered in the web interface; no RDP.
3. Invoke: `C:\solospeed.ps1`

On a machine without librespeed-cli, the first run installs it via Chocolatey, which needs administrator rights. Later runs install nothing.

### Reading the output

Each run prints a line like this (values and server name are examples):

    run 1: ping 12.3 ms, jitter 1.2 ms, down 45.6 Mbps, up 9.8 Mbps (LibreSpeed - Frankfurt)

The final `AVERAGE:` line is the mean of the three runs — that is the number to report back.

A failed run is re-run once automatically. If a second run fails, the script ends with "Network appears flaky (a second failed run); no average printed." — there is no average from that session; run it again later. A run whose output cannot be averaged (empty output, or a null measurement) stops with an error instead of printing an average of zeros.

## The reporting pipeline (not in production)

`autospeed.ps1` is not ready for production. Today, engineers use only `solospeed.ps1` (above). `autospeed.ps1` and `makereport.ps1` work together as the future pipeline:

- `autospeed.ps1` is installed in NinjaOne as a script and runs on agents. Each run performs one speed test, appends the row to `speedtest.csv` next to the script, and — on machines with the Ninja agent CLI present — mirrors the last 100 CSV rows into the `speedtestHistory` device custom field.
- `makereport.ps1` runs on an engineering workstation. It reads `speedtestHistory` back through the NinjaOne REST API and writes one client-facing `report-<org name>.csv` per organization in the current directory, each row prefixed with the device name.

### Running makereport.ps1

```
powershell -ExecutionPolicy Bypass -File .\makereport.ps1
```

- Auth: a read-only NinjaOne API key in `accessKeyID:accessKeySecret` form, in `$env:NINJA_API_KEY` or passed as `-ApiKey`.
- `-Instance` selects the API host: default `app.ninjarmm.com`; other regions pass theirs, e.g. `eu.ninjarmm.com`.
- `-Org` takes an organization name or numeric id; omit it for every organization. An unknown or ambiguous name throws.
- Each organization is read in a single 10000-row page; orgs whose devices have no `speedtestHistory` data are warned and skipped.
- Reports use the 8-column header `Device,Timestamp,Server Name,Address,Ping,Jitter,Download,Upload` and the same file invariants as `speedtest.csv` (below).

## Technical reference

### Prerequisites

- Windows PowerShell 5.1 or PowerShell 7+ — every script runs on both.
- Chocolatey (`choco`); if missing, the scripts throw with the Chocolatey setup URL.
- librespeed-cli pinned at 1.0.14 — installed and pinned automatically on first elevated run.

### CSV output and invariants

- `speedtest.csv` (autospeed, written next to the script) has 7 columns: `Timestamp,Server Name,Address,Ping,Jitter,Download,Upload`. The CLI emits 9 (plus `Share,IP`); the last two fields are stripped on append.
- makereport's reports prepend a `Device` column, giving 8 columns.
- Every written file is UTF-8 without BOM, CRLF line endings, unquoted header.
- `speedtest.csv` is append-only. A missing or zero-byte file (killed run) gets its header re-seeded. An existing file whose first line is not the exact 7-column header throws as corrupt; a legacy 9-column file must be renamed aside (e.g. `speedtest-legacy.csv`), never hand-converted.

### Schema-drift guard

Before each autospeed test, the `librespeed-cli --csv-header` output is compared against the expected 9-column CLI header; a mismatch throws instead of writing rows. Rows with fewer than 9 fields are refused too. CLI version drift against 1.0.14 only warns — the script never re-pins; moving the pin requires the manual `choco pin add` command shown in that warning.

### Troubleshooting

| Message | Meaning / fix |
| --- | --- |
| `choco is not installed; install it first` | Install Chocolatey (setup URL is in the message). |
| `Administrator rights required; run elevated and re-run` | librespeed-cli is missing; re-run elevated for the one-time install. |
| `Existing '...\speedtest.csv' is corrupt.` | The first line is not the 7-column header — usually a legacy 9-column file; rename it aside. |
| `librespeed-cli is '...', expected 1.0.14; continuing` | Version drift warning; the companion warning shows the pin command. |
| `Network appears flaky (a second failed run); no average printed.` | solospeed aborted; run it again later. |
| `No API key; put accessKeyID:accessKeySecret in $env:NINJA_API_KEY or pass -ApiKey.` | makereport needs the read-only key. |
| `No 'speedtestHistory' data for organization '...'; skipping` | That org's devices have no mirrored data yet; makereport skips it. |
| `librespeed-cli's CSV schema has drifted` | The CLI moved off the pinned version; re-pin 1.0.14 (command in the pin warning). |

## Maintainer notes

- `AGENTS.md` — repo conventions: what the scripts must and must not do, and the constraints for editing them.
- `GLOSSARY.md` — domain terms.
- `docs/agents/` — working notes for agents, including `docs/agents/wiki/ninja-usage.md` on how the toolkit maps onto NinjaOne.
