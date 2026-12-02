#!/usr/bin/env bash
# USB starter: VirtualBox, Miniconda, Python 3.8.11, venv, ML libs, SSH, MT5 installer.
# Run from the USB copy of DEMO-runtime. Safe to re-run.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
USB="$(cd "$(dirname "$0")" && pwd)"
DL="$USB/downloads"
mkdir -p "$DL"

say() { printf '\n== %s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }

retry() {
  local n=0 max=3
  until "$@"; do
    n=$((n + 1))
    if [[ $n -ge $max ]]; then
      warn "failed after $max tries: $*"
      return 1
    fi
    echo "retry $n/$max..."
    sleep 2
  done
}

fetch() {
  local url="$1" dest="$2"
  if [[ -s "$dest" ]]; then
    echo "cached $(basename "$dest")"
    return 0
  fi
  retry curl -fL --retry 3 --retry-delay 2 -o "$dest.part" "$url" && mv "$dest.part" "$dest"
}

# Prefer the USB. Fall back to home when the stick is not writable.
RUNTIME="$USB/runtime"
if ! mkdir -p "$RUNTIME" 2>/dev/null || ! touch "$RUNTIME/.w" 2>/dev/null; then
  RUNTIME="${HOME}/FXJEFE-USB-runtime"
  mkdir -p "$RUNTIME"
  warn "USB not writable. Using $RUNTIME"
fi
rm -f "$RUNTIME/.w" "$USB/runtime/.w" 2>/dev/null || true

OS="$(uname -s)"
ARCH="$(uname -m)"
say "host $OS $ARCH"
say "project $ROOT"
say "runtime $RUNTIME"

say "base tools"
case "$OS" in
  Linux)
    if command -v apt-get >/dev/null 2>&1; then
      sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq || true
      sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
        curl ca-certificates git build-essential openssh-server || warn "apt packages incomplete"
      sudo systemctl enable --now ssh 2>/dev/null || sudo systemctl enable --now sshd 2>/dev/null || true
    elif command -v dnf >/dev/null 2>&1; then
      sudo dnf install -y curl ca-certificates git gcc gcc-c++ make openssh-server || warn "dnf packages incomplete"
      sudo systemctl enable --now sshd || true
    else
      warn "no apt or dnf. Install curl, git, a C compiler, and openssh-server yourself."
    fi
    ;;
  Darwin)
    if ! xcode-select -p >/dev/null 2>&1; then
      echo "Requesting Apple command line tools (a dialog may appear)."
      xcode-select --install || true
    fi
    sudo systemsetup -setremotelogin on 2>/dev/null || \
      warn "SSH not enabled. On the Mac: System Settings -> General -> Sharing -> Remote Login."
    ;;
  *)
    warn "This shell script is for macOS and Linux. On Windows run usb/usb-starter.ps1."
    ;;
esac

say "VirtualBox 7.2.22"
VBOX_BASE="https://download.virtualbox.org/virtualbox/7.2.22"
case "$OS" in
  Darwin)
    if [[ "$ARCH" == "arm64" ]]; then
      VBOX_NAME="VirtualBox-7.2.22-175245-macOSArm64.dmg"
    else
      VBOX_NAME="VirtualBox-7.2.22-175245-OSX.dmg"
    fi
    ;;
  Linux)
    VBOX_NAME="VirtualBox-7.2.22-175245-Linux_amd64.run"
    ;;
  *)
    VBOX_NAME=""
    ;;
esac
if [[ -n "$VBOX_NAME" ]]; then
  fetch "$VBOX_BASE/$VBOX_NAME" "$DL/$VBOX_NAME" || warn "VirtualBox download failed"
  if [[ -f "$DL/$VBOX_NAME" ]]; then
    echo "Installer saved: $DL/$VBOX_NAME"
    if [[ "$OS" == "Darwin" ]]; then
      hdiutil attach "$DL/$VBOX_NAME" -nobrowse || warn "could not mount the dmg. Open it yourself."
      echo "Finish the VirtualBox installer in the mounted disk image, then eject it."
    elif [[ "$OS" == "Linux" ]]; then
      echo "Install with: sudo sh \"$DL/$VBOX_NAME\""
    fi
  fi
fi

say "Miniconda"
CONDA_ROOT="$RUNTIME/miniconda"
case "$OS-$ARCH" in
  Darwin-arm64) CONDA_NAME="Miniconda3-latest-MacOSX-arm64.sh" ;;
  Darwin-*)     CONDA_NAME="Miniconda3-latest-MacOSX-x86_64.sh" ;;
  Linux-aarch64|Linux-arm64) CONDA_NAME="Miniconda3-latest-Linux-aarch64.sh" ;;
  Linux-*)      CONDA_NAME="Miniconda3-latest-Linux-x86_64.sh" ;;
  *)            CONDA_NAME="" ;;
esac
if [[ -n "$CONDA_NAME" && ! -x "$CONDA_ROOT/bin/conda" ]]; then
  fetch "https://repo.anaconda.com/miniconda/$CONDA_NAME" "$DL/$CONDA_NAME" || warn "Miniconda download failed"
  if [[ -f "$DL/$CONDA_NAME" ]]; then
    bash "$DL/$CONDA_NAME" -b -p "$CONDA_ROOT" || warn "Miniconda install failed"
  fi
fi

if [[ -x "$CONDA_ROOT/bin/conda" ]]; then
  # shellcheck disable=SC1091
  source "$CONDA_ROOT/etc/profile.d/conda.sh"
  if ! conda env list | awk '{print $1}' | grep -qx fxjefe38; then
    say "conda env fxjefe38 (Python 3.8.11)"
    if ! conda create -y -n fxjefe38 python=3.8.11; then
      warn "python=3.8.11 not in the channel. Falling back to 3.8.10."
      conda create -y -n fxjefe38 python=3.8.10 || warn "conda env was not created"
    fi
  fi
  conda activate fxjefe38 || true
  PY="$(command -v python || true)"
  echo "conda python: $($PY -V 2>/dev/null || echo missing)"

  say "venv fxjefe38"
  VENV="$RUNTIME/fxjefe38"
  if [[ ! -x "$VENV/bin/python" ]]; then
    "$PY" -m venv "$VENV" || warn "venv creation failed"
  fi
  if [[ -x "$VENV/bin/pip" ]]; then
    "$VENV/bin/python" -m pip install -q --upgrade "pip<25" "setuptools<70" wheel || true
    say "pip production requirements"
    "$VENV/bin/pip" install -r "$ROOT/requirements.txt" || \
      warn "some ML packages failed. TensorFlow 2.10 is amd64-only; Apple Silicon often cannot install it."
  fi
  conda install -y -n fxjefe38 -c conda-forge \
    numpy=1.24.4 pandas=2.0.3 scipy=1.10.1 scikit-learn=1.3.2 xgboost=2.0.3 \
    || warn "conda ML install incomplete; the venv pip install is the one that matters"
else
  warn "conda is not available. Python 3.8.11 was not installed."
fi

say "MetaTrader 5 installer"
MT5="$DL/mt5setup.exe"
fetch "https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe" "$MT5" || \
  warn "MT5 download failed. Get mt5setup.exe from https://www.metatrader5.com/en/download"
if [[ -f "$MT5" ]]; then
  echo "Saved $MT5"
  if [[ "$OS" == "Linux" || "$OS" == "Darwin" ]]; then
    echo "MT5 runs on Windows. Install this exe inside the VirtualBox Windows guest,"
    echo "then in that guest: pip install -r requirements-win-py38.txt"
  fi
fi

say "done"
echo "conda : $CONDA_ROOT  (env name fxjefe38)"
echo "venv  : $RUNTIME/fxjefe38"
echo "SSH   : ssh $(whoami)@$(hostname)"
echo "Activate later:"
echo "  source \"$CONDA_ROOT/etc/profile.d/conda.sh\" && conda activate fxjefe38"
echo "  source \"$RUNTIME/fxjefe38/bin/activate\""
