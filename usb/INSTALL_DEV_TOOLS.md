# Node 205 (Vantage Live 14) dev stack

Run elevated PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\usb\install_dev_stack.ps1
```

Or the same packages one by one:

```powershell
winget install --id Git.Git -e --accept-package-agreements --accept-source-agreements --silent
winget install --id GitHub.cli -e --accept-package-agreements --accept-source-agreements --silent
winget install --id OpenJS.NodeJS -e --accept-package-agreements --accept-source-agreements --silent
winget install --id Docker.DockerCLI -e --accept-package-agreements --accept-source-agreements --silent
winget install --id RedHat.Podman -e --accept-package-agreements --accept-source-agreements --silent
winget install --id Anaconda.Miniconda3 -e --accept-package-agreements --accept-source-agreements --silent
winget install --id Oracle.VirtualBox -e --accept-package-agreements --accept-source-agreements --silent
winget install --id Mega.MEGASync -e --accept-package-agreements --accept-source-agreements --silent
winget install --id SQLite.SQLite -e --accept-package-agreements --accept-source-agreements --silent
winget install --id Microsoft.VisualStudio.2022.BuildTools -e --accept-package-agreements --accept-source-agreements --silent --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools;includeRecommended"
```

Python 3.8.11 is installed from python.org. `Python.Python.3.8` on winget is only the fallback and is often 3.8.10.

Hyper-V (Pro or Enterprise, reboot after):

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -NoRestart
```

MT5 on this node is the Vantage Markets terminal. Typical path: `C:\Program Files\Vantage Markets MT5 Terminal\`. Confirm the terminal and the account after install.

VirtualBox Guest Additions are installed inside the guest: Devices, Insert Guest Additions CD Image. The host script only downloads the Extension Pack.

If MEGAsync fails the hash check, rerun that one package with `--ignore-security-hash`.

Open a new terminal after the installs. Reboot after Hyper-V and Build Tools.
