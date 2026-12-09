# Glossary

Single-context domain glossary (`docs/agents/domain.md`); terms are added here as they are resolved.

## solospeed

`solospeed.ps1` — the engineer-facing one-off speed test. Runs librespeed-cli three times back-to-back and prints each run plus a ping/jitter/download/upload average to the console. One session-wide retry: the first failed run is re-run once, and any second failure aborts as a flaky network with no average. Parses the CLI's `--json` output rather than `--csv`; with `$ErrorActionPreference = 'Stop'`, schema drift (missing properties) and success-with-empty-output hard-stop, and a JSON-null field throws by explicit check — never a silently wrong average. Console-only by design — no CSV write, no Ninja mirroring; those belong to autospeed.

## autospeed

`autospeed.ps1` — the agent-facing collector, run by NinjaOne as a script on endpoints. Runs one real speed test per invocation and appends one row to `speedtest.csv` beside the script; same bootstrap as solospeed (Chocolatey, librespeed-cli pinned at 1.0.14 — a missing CLI on a non-elevated run throws "run elevated and re-run"). The repo CSV is 7 columns: the CLI's 9-column row is stripped of `Share,IP` on append — deliberate, stats only. `speedtest.csv` is append-only: a missing or zero-byte file gets its header re-seeded, a first line that is not the exact 7-column header throws, and a legacy 9-column file must be renamed aside, never hand-converted. The real schema guard is comparing `librespeed-cli --csv-header` output against the expected header — field counts cannot detect drift when a quoted `Server Name` contains a comma; version drift only warns, the script never re-pins. When the Ninja agent's CLI shim is present (gated on `%ProgramData%\NinjaRMMAgent\ninjarmm-cli.exe` and `Ninja-Property-Set-Piped`), the last 100 rows are mirrored into the `speedtestHistory` device custom field for makereport to read. Not in production yet — solospeed is the live engineer path today.

## makereport

`makereport.ps1` — the workstation-side report generator, the read half of the pipeline autospeed writes into. Reads the `speedtestHistory` device custom field through the NinjaOne REST API (read-only key `accessKeyID:accessKeySecret` in `$env:NINJA_API_KEY` or `-ApiKey`; `-Instance` defaults to `app.ninjarmm.com`; `-Org` takes a name or numeric id, omitted means every organization) and writes one `report-<org>.csv` per organization into the current directory: rows as the 7-column row with a `Device` label prepended (from systemName/dnsName/hostname, falling back to `device <id>`), under the same UTF-8-no-BOM, CRLF, unquoted-header invariants as autospeed. Reads a single 10000-row page per org — a deliberate shortcut until an org outgrows it; orgs with no `speedtestHistory` data are warned and skipped.
