---
name: fxjefe-setup
description: Ready-to-run FXJEFE setup commands for a new Mac, Linux host, or Windows node 205. Use when the user says setup, install the stack, USB starter, winget, WSL2, or Podman. Do not overwrite files already in FXJEFE_Project.
---

# FXJEFE setup

Run only the block for the machine you are on. Do not overwrite an existing `~/Documents/FXJEFE_Project` or `%USERPROFILE%\Documents\FXJEFE_Project`. A failed install step does not stop the next one.

## Fetch the repo

No GitHub login.

Mac or Linux:

```bash
curl -fsSL -o /tmp/DEMO-runtime.zip https://github.com/FXJEFE/DEMO-runtime/archive/refs/heads/main.zip
unzip -o /tmp/DEMO-runtime.zip -d "$HOME"
cd "$HOME/DEMO-runtime-main"
```

Windows (PowerShell):

```powershell
cd $env:USERPROFILE
curl.exe -fsSL -o DEMO-runtime.zip https://github.com/FXJEFE/DEMO-runtime/archive/refs/heads/main.zip
tar -xf DEMO-runtime.zip
cd .\DEMO-runtime-main
```

## Mac or Linux host

```bash
bash usb/usb-starter.sh
mkdir -p "$HOME/.fxjefe" "$HOME/.local/bin"
cp usb/fxjefe-aliases.sh "$HOME/.fxjefe/fxjefe-aliases.sh" 2>/dev/null || true
grep -q "FXJEFE python/pip aliases" "$HOME/.zshrc" 2>/dev/null || cat >> "$HOME/.zshrc" << 'EOF'

# >>> FXJEFE python/pip aliases >>>
export PATH="$HOME/.local/bin:$PATH"
[ -f "$HOME/.fxjefe/fxjefe-aliases.sh" ] && . "$HOME/.fxjefe/fxjefe-aliases.sh"
# <<< FXJEFE python/pip aliases <<<
EOF
grep -q "FXJEFE python/pip aliases" "$HOME/.bashrc" 2>/dev/null || cat >> "$HOME/.bashrc" << 'EOF'

# >>> FXJEFE python/pip aliases >>>
export PATH="$HOME/.local/bin:$PATH"
[ -f "$HOME/.fxjefe/fxjefe-aliases.sh" ] && . "$HOME/.fxjefe/fxjefe-aliases.sh"
# <<< FXJEFE python/pip aliases <<<
EOF
source "$HOME/.zshrc" 2>/dev/null || source "$HOME/.bashrc"
python --version
pip --version
```

If `usb/fxjefe-aliases.sh` is not in the zip yet, define the aliases in this terminal:

```bash
python() { command python3 "$@"; }
pip() { python -m pip "$@"; }
pip3() { python -m pip "$@"; }
```

MT5 on a Mac or Linux host is only the downloaded `usb/downloads/mt5setup.exe`. Install that inside the Windows guest.

## Node 205 (Windows, elevated PowerShell)

```powershell
cd $env:USERPROFILE\DEMO-runtime-main
powershell -ExecutionPolicy Bypass -File .\usb\install_dev_stack.ps1
```

That installs Git, GitHub CLI, Node (npx), Docker CLI, Podman, Miniconda, VirtualBox, MEGAsync, SQLite, Visual Studio Build Tools, and Python 3.8.11. It enables Hyper-V on Pro or Enterprise. Reboot after it finishes.

MT5 on this node is the Vantage Markets terminal, usually `C:\Program Files\Vantage Markets MT5 Terminal\`. Install it from the Vantage client area. The script does not download that installer.

## WSL2, then Podman

After the reboot, elevated PowerShell:

```powershell
wsl --install -d Ubuntu --no-launch
wsl --set-default-version 2
```

Reboot if Windows asks. Then:

```powershell
podman machine init
podman machine start
podman compose version
```

`docker` from `Docker.DockerCLI` is a client only. It does not start containers until Podman (or Docker Desktop) is running. Use `podman compose` for this repo.

Check from Windows:

```powershell
wsl -e python3 --version
podman info
```

VirtualBox stays installed, but with WSL2 enabled its VMs use the Windows hypervisor and do not get GPU passthrough.
