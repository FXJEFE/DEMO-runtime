# USB starter for Windows: VirtualBox, Python 3.8.11, Miniconda, venv, ML libs, SSH, MT5.
# Run:  powershell -ExecutionPolicy Bypass -File .\usb\usb-starter.ps1
$ErrorActionPreference = "Continue"

$Usb = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $Usb
$Dl = Join-Path $Usb "downloads"
New-Item -ItemType Directory -Force -Path $Dl | Out-Null

$Runtime = Join-Path $Usb "runtime"
try {
  New-Item -ItemType Directory -Force -Path $Runtime | Out-Null
  $probe = Join-Path $Runtime ".w"
  Set-Content -Path $probe -Value "ok" -ErrorAction Stop
  Remove-Item $probe -Force
} catch {
  $Runtime = Join-Path $env:USERPROFILE "FXJEFE-USB-runtime"
  New-Item -ItemType Directory -Force -Path $Runtime | Out-Null
  Write-Host "USB not writable. Using $Runtime"
}

function Get-File($Url, $Dest) {
  if ((Test-Path $Dest) -and ((Get-Item $Dest).Length -gt 0)) {
    Write-Host "cached $(Split-Path $Dest -Leaf)"
    return
  }
  $part = "$Dest.part"
  $ok = $false
  foreach ($try in 1..3) {
    try {
      Write-Host "download $Url"
      Invoke-WebRequest -Uri $Url -OutFile $part -UseBasicParsing
      Move-Item -Force $part $Dest
      $ok = $true
      break
    } catch {
      Write-Host "retry $try : $($_.Exception.Message)"
      Start-Sleep -Seconds 2
    }
  }
  if (-not $ok) { Write-Host "WARN: failed $Url" }
}

Write-Host "== OpenSSH server"
$cap = Get-WindowsCapability -Online | Where-Object Name -Like "OpenSSH.Server*"
if ($cap -and $cap.State -ne "Installed") {
  Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0
}
Set-Service -Name sshd -StartupType Automatic -ErrorAction SilentlyContinue
Start-Service sshd -ErrorAction SilentlyContinue
if (-not (Get-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -ErrorAction SilentlyContinue)) {
  New-NetFirewallRule -Name "OpenSSH-Server-In-TCP" -DisplayName "OpenSSH Server (sshd)" `
    -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 -ErrorAction SilentlyContinue
}

Write-Host "== VirtualBox 7.2.22"
$vbox = Join-Path $Dl "VirtualBox-7.2.22-175245-Win.exe"
Get-File "https://download.virtualbox.org/virtualbox/7.2.22/VirtualBox-7.2.22-175245-Win.exe" $vbox
if (Test-Path $vbox) { Start-Process $vbox }

Write-Host "== Python 3.8.11"
$pyExe = Join-Path $Dl "python-3.8.11-amd64.exe"
Get-File "https://www.python.org/ftp/python/3.8.11/python-3.8.11-amd64.exe" $pyExe
$py = Get-Command python -ErrorAction SilentlyContinue
$needPy = $true
if ($py) {
  $ver = & python -c "import sys; print('%d.%d.%d' % sys.version_info[:3])" 2>$null
  if ($ver -eq "3.8.11") { $needPy = $false }
}
if ($needPy -and (Test-Path $pyExe)) {
  Start-Process -FilePath $pyExe -ArgumentList "/quiet","InstallAllUsers=0","PrependPath=1","Include_test=0" -Wait
}

Write-Host "== Miniconda"
$condaRoot = Join-Path $Runtime "miniconda"
$condaExe = Join-Path $Dl "Miniconda3-latest-Windows-x86_64.exe"
if (-not (Test-Path (Join-Path $condaRoot "Scripts\conda.exe"))) {
  Get-File "https://repo.anaconda.com/miniconda/Miniconda3-latest-Windows-x86_64.exe" $condaExe
  if (Test-Path $condaExe) {
    Start-Process -FilePath $condaExe -ArgumentList "/S","/InstallationType=JustMe","/AddToPath=0","/RegisterPython=0","/D=$condaRoot" -Wait
  }
}
$conda = Join-Path $condaRoot "Scripts\conda.exe"
if (Test-Path $conda) {
  & $conda create -y -n fxjefe38 python=3.8.11
  if ($LASTEXITCODE -ne 0) {
    Write-Host "WARN: python=3.8.11 unavailable, trying 3.8.10"
    & $conda create -y -n fxjefe38 python=3.8.10
  }
  & $conda install -y -n fxjefe38 -c conda-forge numpy=1.24.4 pandas=2.0.3 scipy=1.10.1 scikit-learn=1.3.2 xgboost=2.0.3
}

Write-Host "== venv fxjefe38"
$venv = Join-Path $Runtime "fxjefe38"
$venvPy = Join-Path $venv "Scripts\python.exe"
if (-not (Test-Path $venvPy)) {
  $base = Join-Path $condaRoot "envs\fxjefe38\python.exe"
  if (Test-Path $base) { & $base -m venv $venv } else { py -3.8 -m venv $venv }
}
if (Test-Path $venvPy) {
  & $venvPy -m pip install -q --upgrade "pip<25" "setuptools<70" wheel
  $req = Join-Path $Root "requirements-win-py38.txt"
  & $venvPy -m pip install -r $req
}

Write-Host "== MetaTrader 5"
$mt5 = Join-Path $Dl "mt5setup.exe"
Get-File "https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe" $mt5
if (Test-Path $mt5) { Start-Process $mt5 }

Write-Host ""
Write-Host "done"
Write-Host "venv : $venv"
Write-Host "conda: $condaRoot  (env fxjefe38)"
Write-Host "SSH  : ssh $env:USERNAME@localhost"
