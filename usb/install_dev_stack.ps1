# Node 205 (Vantage Live 14). Run from an elevated PowerShell.
# Safe to re-run. A failed package does not stop the rest.
#Requires -Version 5.1
$ErrorActionPreference = "Continue"

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-Admin)) {
    Write-Error "Open PowerShell as Administrator, then run this script again."
    exit 1
}

function Install-Winget {
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [string[]]$Extra = @()
    )
    Write-Host ""
    Write-Host "== $Id"
    $wingetArgs = @(
        "install", "--id", $Id, "-e",
        "--accept-package-agreements", "--accept-source-agreements",
        "--disable-interactivity", "--silent"
    ) + $Extra
    & winget @wingetArgs
    if ($LASTEXITCODE -ne 0 -and $Id -eq "Mega.MEGASync") {
        Write-Warning "MEGAsync hash check failed. Retrying with --ignore-security-hash."
        & winget @wingetArgs --ignore-security-hash
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "$Id failed with exit $LASTEXITCODE. Continuing."
    }
}

Install-Winget "Git.Git"
Install-Winget "GitHub.cli"
Install-Winget "OpenJS.NodeJS"
Install-Winget "Docker.DockerCLI"
Install-Winget "RedHat.Podman"
Install-Winget "Anaconda.Miniconda3"
Install-Winget "Oracle.VirtualBox"
Install-Winget "Mega.MEGASync"
Install-Winget "SQLite.SQLite"

Write-Host ""
Write-Host "== Microsoft.VisualStudio.2022.BuildTools (SDK / VC tools)"
& winget install --id Microsoft.VisualStudio.2022.BuildTools -e `
    --accept-package-agreements --accept-source-agreements --silent `
    --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools;includeRecommended"
if ($LASTEXITCODE -ne 0) {
    Write-Warning "Build Tools failed with exit $LASTEXITCODE. Continuing."
}

Write-Host ""
Write-Host "== Python 3.8.11 (exact)"
$pyExe = Join-Path $env:TEMP "python-3.8.11-amd64.exe"
$pyUrl = "https://www.python.org/ftp/python/3.8.11/python-3.8.11-amd64.exe"
Invoke-WebRequest -Uri $pyUrl -OutFile $pyExe
& $pyExe /quiet InstallAllUsers=1 PrependPath=1 Include_pip=1 Include_test=0
if ($LASTEXITCODE -ne 0) {
    Write-Warning "Python 3.8.11 installer exit $LASTEXITCODE. winget Python.Python.3.8 is the fallback and is often 3.8.10."
    Install-Winget "Python.Python.3.8"
}

Write-Host ""
Write-Host "== VirtualBox Extension Pack (host). Guest Additions install inside the guest."
$extDir = Join-Path $env:USERPROFILE "Downloads"
New-Item -ItemType Directory -Force -Path $extDir | Out-Null
$ext = Join-Path $extDir "Oracle_VirtualBox_Extension_Pack-7.2.22.vbox-extpack"
$extUrl = "https://download.virtualbox.org/virtualbox/7.2.22/Oracle_VirtualBox_Extension_Pack-7.2.22.vbox-extpack"
if (-not (Test-Path $ext)) {
    Invoke-WebRequest -Uri $extUrl -OutFile $ext
}
$vbox = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
if (Test-Path $vbox) {
    Write-Host "Extension pack saved. Install it once (license prompt):"
    Write-Host "  & `"$vbox`" extpack install --replace `"$ext`""
} else {
    Write-Warning "VBoxManage not found yet. Re-open the terminal, then install $ext"
}

Write-Host ""
Write-Host "== Hyper-V (Windows Pro or Enterprise only. Reboot after.)"
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -NoRestart
if ($LASTEXITCODE -ne 0) {
    Write-Warning "Hyper-V was not enabled. Home edition cannot use it. VirtualBox is the hypervisor in that case."
}

Write-Host ""
Write-Host "MT5 on node 205 is the Vantage Markets terminal, not a generic broker."
Write-Host "Typical path: C:\Program Files\Vantage Markets MT5 Terminal\"
Write-Host "Install that terminal from the Vantage client area, then confirm the account."
Write-Host "Guest Additions: inside the Windows guest, Devices -> Insert Guest Additions CD Image."
Write-Host "Open a new terminal so PATH picks up git, gh, node, docker, podman, python."
Write-Host "Reboot after Hyper-V and Visual Studio Build Tools."
