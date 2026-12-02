---
name: vboxmanage
description: Build and control an Oracle VirtualBox VM with VBoxManage for the FXJEFE Windows guest. Use when the user says VBoxManage, create a Windows 11 VM, headless start, Guest Additions, or extension pack. Do not paste the full manual back.
---

# VBoxManage

Binary locations:

- macOS: `/Applications/VirtualBox.app/Contents/MacOS/VBoxManage`
- Linux: `/usr/bin/VBoxManage`
- Windows: `C:\Program Files\Oracle\VirtualBox\VBoxManage.exe`

One VBoxManage invocation runs one command. Quote VM names that contain spaces.

## Host limit

Apple Silicon VirtualBox runs ARM guests. A Windows 11 x64 guest needs an x86 host (the Windows node or a Linux box), not the M1. On an ARM host, `createvm` must pass `--platform-architecture=arm`.

## Windows guest used for MT5

Create and register only if that VM name is not already in `VBoxManage list vms`.

```bash
VBoxManage createvm --name "FXJEFE-Win11" --ostype Windows11_64 --register
VBoxManage modifyvm "FXJEFE-Win11" --memory 8192 --cpus 4 --vram 128 \
  --firmware efi --nic1 nat --audio-driver none
VBoxManage createmedium disk --filename "$HOME/VirtualBox VMs/FXJEFE-Win11/disk.vdi" --size 81920
VBoxManage storagectl "FXJEFE-Win11" --name SATA --add sata --controller IntelAHCI --portcount 2
VBoxManage storageattach "FXJEFE-Win11" --storagectl SATA --port 0 --device 0 --type hdd --medium "$HOME/VirtualBox VMs/FXJEFE-Win11/disk.vdi"
VBoxManage storageattach "FXJEFE-Win11" --storagectl SATA --port 1 --device 0 --type dvddrive --medium /path/to/windows.iso
VBoxManage startvm "FXJEFE-Win11" --type headless
```

`modifyvm` requires the VM to be powered off. `controlvm` is for a running VM (`pause`, `resume`, `poweroff`, `acpipowerbutton`).

## Tools

- Extension pack is a host install: `VBoxManage extpack install --replace <file>.vbox-extpack`. It needs the license accepted.
- Guest Additions install inside the guest. Attach them with `--medium additions` on the DVD drive, or Devices, Insert Guest Additions CD Image.
- Shared folder: `VBoxManage sharedfolder add "FXJEFE-Win11" --name fxjefe --hostpath "$HOME/Documents/FXJEFE_Project" --automount`
- Snapshot before a risky guest change: `VBoxManage snapshot "FXJEFE-Win11" take before-mt5`

Do not unregister a VM with `--delete` unless the user explicitly asked to destroy that VM's disks.
