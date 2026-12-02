# DEMO-runtime

USB starter for a new machine. It downloads VirtualBox, installs Miniconda, creates a **Python 3.8.11** conda env plus a venv, installs the production ML libraries, turns on SSH, and downloads the MetaTrader 5 installer.

Python 3.8 is end-of-life. The pipeline stays on 3.8.11 because TensorFlow 2.10 and the TA-Lib cp38 wheel require it. Do not upgrade that pin unless the models are rebuilt.

## From the USB stick

Mac or Linux, inside this folder:

```bash
bash usb/usb-starter.sh
```

Windows, inside this folder (PowerShell):

```powershell
powershell -ExecutionPolicy Bypass -File .\usb\usb-starter.ps1
```

Or double-click `usb/Start-USB.bat`.

Safe to run again. Downloads are cached under `usb/downloads/`. Runtimes land in `usb/runtime/` when the stick is writable, otherwise in `~/FXJEFE-USB-runtime`.

## What it installs

| Piece | Where |
| --- | --- |
| VirtualBox 7.2.22 | `usb/downloads/`, then the OS installer is opened |
| Miniconda | `runtime/miniconda` |
| conda env `fxjefe38` | Python 3.8.11 + ML libs from `environment.yml` |
| venv `fxjefe38` | same interpreter, pip packages from `requirements.txt` |
| OpenSSH server | enabled when the OS allows it |
| MT5 installer | `usb/downloads/mt5setup.exe` |

MetaTrader 5 itself is a Windows program. On a Mac or Linux host the script only downloads `mt5setup.exe`. Install that inside the VirtualBox Windows guest, then `pip install -r requirements-win-py38.txt` in the guest.

## Official downloads the script uses

- VirtualBox 7.2.22: https://download.virtualbox.org/virtualbox/7.2.22/
- Python 3.8.11 Windows: https://www.python.org/ftp/python/3.8.11/python-3.8.11-amd64.exe
- Miniconda: https://repo.anaconda.com/miniconda/
- MT5 setup: https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe

There is no official macOS installer for Python 3.8.11 (the last macOS pkg is 3.8.10). Miniconda supplies 3.8.11 on Mac and Linux.

## Node 205 (Vantage Live 14)

Elevated PowerShell on that Windows node:

```powershell
powershell -ExecutionPolicy Bypass -File .\usb\install_dev_stack.ps1
```

The individual winget lines are in `usb/INSTALL_DEV_TOOLS.md`. MT5 on this node is the Vantage Markets terminal.

## Skills

- `skills/skill-creator/SKILL.md`
- `skills/fxjefe-setup/SKILL.md`
- `skills/fxjefe-session-lock/SKILL.md`
- `skills/fxjefe-signal-contract/SKILL.md`
- `skills/vboxmanage/SKILL.md`
