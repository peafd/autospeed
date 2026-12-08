# Glossary

Single-context domain glossary (`docs/agents/domain.md`); terms are added here as they are resolved.

## solospeed

`solospeed.ps1` — the engineer-facing one-off speed test. Runs librespeed-cli three times back-to-back and prints each run plus a ping/jitter/download/upload average to the console. One session-wide retry: the first failed run is re-run once, and any second failure aborts as a flaky network with no average. Parses the CLI's `--json` output rather than `--csv`; with `$ErrorActionPreference = 'Stop'`, schema drift (missing properties) and success-with-empty-output hard-stop, and a JSON-null field throws by explicit check — never a silently wrong average. Console-only by design — no CSV write, no Ninja mirroring; those belong to autospeed.
