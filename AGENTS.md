# AGENTS.md

Three-script repo: `autospeed.ps1` self-bootstraps librespeed-cli (via Chocolatey, pinned at 1.0.14), runs one real speed test, and appends one row to `speedtest.csv`. `speedtest.csv` is live accumulated output, not a fixture. `solospeed.ps1` is the engineer-facing one-off: same bootstrap, three consecutive speed tests with per-run results plus a console average — no CSV write, no Ninja mirroring. `makereport.ps1` is the workstation-side report generator: it reads the `speedtestHistory` device custom field back through the NinjaOne REST API with a read-only API key and writes one `report-<org>.csv` per organization, under the same file invariants as `autospeed.ps1`.

There is no build, test, lint, or CI. Do not add scaffolding to compensate; verification means running the script.

## Running

- `powershell -ExecutionPolicy Bypass -File .\autospeed.ps1` (or `pwsh`); the script takes no parameters.
- Each run performs a real network test and appends one row; there is no dry-run mode.
- Needs choco (throws with a setup URL if absent). If librespeed-cli is missing, a non-elevated run throws "run elevated and re-run" — the script does not self-elevate. Running from an Administrator prompt installs, pins, and proceeds with the test in the same run; when the CLI is already present it runs non-elevated.
- `librespeed-cli --csv-header` prints the CLI header and exits without running a test. The script uses it as a schema-drift guard; use it to verify the header string, never to generate the file.
- `powershell -ExecutionPolicy Bypass -File .\solospeed.ps1`: three consecutive runs (an extra run after the first failure; a second failure throws "flaky network"), per-run lines plus an average, written only to the console.
- `powershell -ExecutionPolicy Bypass -File .\makereport.ps1`: reads the `speedtestHistory` device custom field via the NinjaOne REST API v2 and writes one `report-<org>.csv` per organization into the current directory. Auth is a read-only API key (`accessKeyID:accessKeySecret`) in `$env:NINJA_API_KEY` or `-ApiKey`; `-Instance` defaults to `app.ninjarmm.com`; `-Org` is a name or numeric id, omitted for all orgs. Per-org 10000-row page cap; orgs with no data are warned and skipped.

## CSV schema

- Repo CSV is 7 columns: `Timestamp,Server Name,Address,Ping,Jitter,Download,Upload`. The CLI emits 9 (plus `Share,IP`); the append step strips the last two fields. That strip is safe because `Share,IP` are never quoted, while quoted commas inside `Server Name` survive the re-join. Dropping Share/IP is deliberate (stats only); don't "restore" them or add a share/telemetry flag.
- Invariants: UTF-8 without BOM, CRLF, unquoted header exactly as above. Never append via `>` redirection (UTF-16 in 5.1) or raw `Export-Csv` (BOM, quoted header on 5.1); write via `[IO.File]` with an explicit `[Text.UTF8Encoding]::new($false)`.
- `speedtest.csv` is append-only. A missing or zero-byte file (killed run) gets its header re-seeded; an existing file whose first line is not the exact 7-column header throws. A legacy 9-column file must be renamed aside (e.g. `speedtest-legacy.csv`) before re-running — never hand-convert or mix schemas.
- `report-<org>.csv` from makereport.ps1 has 8 columns: `Device,Timestamp,Server Name,Address,Ping,Jitter,Download,Upload` — the repo 7-column row with a `Device` label prepended. Same UTF-8-no-BOM, CRLF, unquoted-header invariants.

## Constraints when editing the scripts

- Must work on both Windows PowerShell 5.1 and PowerShell 7+. Most oddities in the file are 5.1 compatibility workarounds; do not modernize them away (e.g. `Export-Csv -Encoding utf8NoBOM` is PS7-only). `Set-StrictMode -Version Latest` is in effect.
- The expected CLI version (`1.0.14`) is matched inline. Version/pin drift only ever warns; the script never re-pins. Changing the version requires the manual choco pin command shown in the script's own warning message (the embedded single quotes are deliberate) — and the CLI's `--csv-header` output must still match the guard string.
- Rows with fewer than 9 fields are refused before the append; that guard exists because field counts on rows cannot detect schema drift when a `Server Name` contains a comma — the `--csv-header` comparison is the real guard.
- `solospeed.ps1` duplicates autospeed's bootstrap on purpose (standalone-script convention; no shared module). It parses `--json` rather than `--csv` and sets `$ErrorActionPreference = 'Stop'`: schema drift (missing properties) and success-with-empty-output both hard-stop instead of silently averaging zeros; a JSON-null field throws by explicit check. It has one session-wide retry — the first failed run is re-run once, and any second failure throws "flaky network". Do not add CSV output or Ninja mirroring to it.

## Agent skills

### Issue tracker

Issues are tracked in this repo's GitHub Issues (`peafd/autospeed`), via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Domain docs

Single-context: `GLOSSARY.md` at the repo root plus `docs/adr/`, created lazily as terms and decisions get resolved. See `docs/agents/domain.md`.
