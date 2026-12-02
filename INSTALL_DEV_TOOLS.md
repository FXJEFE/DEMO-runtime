# Dev Tools Install Commands (Windows / Node 205)

Run in **elevated PowerShell**. Prefer winget. Reboot after Hyper-V and PATH changes.

## Individual winget commands

```powershell
# Git
winget install --id Git.Git -e --accept-package-agreements --accept-source-agreements --silent

# GitHub CLI
winget install --id GitHub.cli -e --accept-package-agreements --accept-source-agreements --silent

# Node.js (npx comes with npm)
winget install --id OpenJS.NodeJS -e --accept-package-agreements --accept-source-agreements --silent

# Docker CLI
winget install --id Docker.DockerCLI -e --accept-package-agreements --accept-source-agreements --silent

# Podman
winget install --id RedHat.Podman -e --accept-package-agreements --accept-source-agreements --silent

# Miniconda
winget install --id Anaconda.Miniconda3 -e --accept-package-agreements --accept-source-agreements --silent

# VirtualBox
winget install --id Oracle.VirtualBox -e --accept-package-agreements --accept-source-agreements --silent

# MEGAsync
winget install --id Mega.MEGASync -e --accept-package-agreements --accept-source-agreements --silent

# Python 3.8 (winget package; closest to 3.8.11)
winget install --id Python.Python.3.8 -e --accept-package-agreements --accept-source-agreements --silent

# SQLite
winget install --id SQLite.SQLite -e --accept-package-agreements --accept-source-agreements --silent

# Visual Studio 2022 Build Tools + C++ workload (dev/sdk tools)
winget install --id Microsoft.VisualStudio.2022.BuildTools -e --accept-package-agreements --accept-source-agreements --silent --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools;includeRecommended"
```

## Hyper-V

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -NoRestart
# Reboot after
```

Requires Windows Pro/Enterprise/Education and BIOS virtualization enabled.

## VirtualBox Guest Additions

Installed **inside** the guest VM:
- Devices menu → Insert Guest Additions CD Image
- Or download matching version from virtualbox.org

## MetaTrader 5

Broker-specific. On Node 205 (Vantage):
- Download from Vantage Markets portal
- Or use existing install: `C:\Program Files\Vantage Markets MT5 Terminal\terminal64.exe`
- Confirm terminal ID / account before use. Do not mix with Pepperstone terminal.

## Full script

Use `install_dev_stack.ps1` (same folder) for one-shot run.

## Notes

- Python 3.8.11 exact: winget package is 3.8.x (latest 3.8.10 typically). For exact 3.8.11 download from python.org/ftp/python/3.8.11/
- Docker Desktop (full) vs CLI: Docker.DockerDesktop if GUI needed; DockerCLI is lighter.
- Podman on Windows uses WSL2 or a machine; ensure WSL is enabled.
- MEGAsync may need `--ignore-security-hash` if hash mismatch occurs.
- After install open new terminal for PATH.
