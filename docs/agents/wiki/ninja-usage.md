# NinjaOne usage

How the autospeed toolkit maps onto NinjaOne in practice; conventions from Josh, noted 2026-12-09.

- On 2026-12-09, Josh set the production status: `solospeed.ps1` is the only script engineers run today. `autospeed.ps1` is **not ready for production**; it and `makereport.ps1` work together but are not yet the live path.
- On 2026-12-09, Josh described the intended deployment: `autospeed.ps1` is installed within NinjaOne as a script and runs on agents; `makereport.ps1` runs on an engineering workstation and pulls reports via the NinjaOne REST API.
- Engineers run `solospeed.ps1` on client endpoints from the NinjaOne web console — no RDP: navigate to the `>_` symbol → PowerShell → System 64-bit, which spawns a system PowerShell CLI rendered in the web interface. Engineers upload the script first if it is not already there; the convention (2026-12-09, Josh) is `C:\solospeed.ps1` at the drive root, invoked in the console as `C:\solospeed.ps1`.
- Audience split for docs (2026-12-09, Josh): engineers first (top of README); maintainer-only material goes to the bottom of the README or CONTRIBUTING.md.

Related: [index](index.md), [glossary](../../GLOSSARY.md), [AGENTS.md](../../AGENTS.md)
