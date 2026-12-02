# Kali-VM Build-Script

_Kali Linux Virtual Machine (VM) image builder, via `debos` (with `fakemachine` and `KVM`)._

These are the same [build-scripts](https://gitlab.com/kalilinux/build-scripts) that the [Kali team](https://www.kali.org/) uses to generate the official Kali Linux VM images, found on [kali.org/get-kali/](https://www.kali.org/get-kali/).

For more information, please see: [kali.org/docs/virtualization/](https://www.kali.org/docs/virtualization/).

_Build [your Kali](https://www.kali.org/docs/introduction/kali-linux-image-overview/), today!_

## Prerequisites

_We recommend building on a Linux-based host, which matches the desired architecture._

There are various ways to get ready to use kali-vm build-script. You can either:

- `build.sh` - [Build straight from your machine](#build-from-the-host-kali)
- `build-in-container.sh` - [Build from within a container](#build-from-within-a-container) _(such as Docker or Podman)_ <!-- Should be able to use other alts, but they are untested -->

For this script to work, it **will require KVM**. However, super user access isn't required.
_We will skip over enabling KVM in BIOS/UEFI._ <!-- Technically it's possible to build without it (QEMU vs QEMU+KVM), but it's slooooooow -->

The reason why KVM is required is the build actually happens from within a virtual machine (VM), that is created on-the-fly by the build tool [debos](https://github.com/go-debos/debos).
_Debos uses [fakemachine](https://github.com/go-debos/fakemachine) under the hood, which in turn relies on QEMU+KVM._

- - -

First install git, and make sure that the repository is cloned locally:

```console
$ sudo apt-get install --no-install-recommends \
    git ca-certificates
$ git clone https://gitlab.com/kalilinux/build-scripts/kali-vm.git
$ cd ./kali-vm/
```

- - -

Due to the requirements of QEMU/KVM, you must be part of the `kvm` group.
You can check by doing:

```console
$ # Not a part of the group
$ grep kvm /etc/group
kvm:x:104:
$
$ # In the group
$ grep kvm /etc/group
kvm:x:104:kali
$
```

If your username does not appear in the line returned (e.g. `kali`), it means that you are not in the group, and you must add yourself to the `kvm` group.
You can do that by doing:

```console
$ sudo adduser $USER kvm
```

Then **log out and log back in** for the change to take effect. <!-- That's not closing down the terminal app and re-opening it, but rather logging out of Xfce! -->
...or

```console
$ newgrp kvm
```

<!-- libvirt == If using rootless podman -->

### Build From The Host (Kali)

To build directly on your host, with `build.sh`, install the build dependencies:

```console
$ sudo apt-get install --no-install-recommends \
    debos \
    linux-image-amd64 \
    parted \
    dosfstools e2fsprogs \
    zerofree \
    7zip bmap-tools qemu-utils xz-utils \
    xkb-data
```
<!-- This should match what is in: [Dockerfile](./Dockerfile) & [kali.org/docs/virtualization/](https://www.kali.org/docs/virtualization/)
     Alt: $ sudo apt-get install 7zip debos dosfstools qemu-utils zerofree

     xkb-data is optional, just helps to validate settings - doesn't take up that much space
-->

- - -

Now you can use `./build.sh`, which will build a Kali VM image straight on your machine.

### Build From Within A Container

_We will skip over setting up any container software._

If you prefer to build from within a container, you will need to install and configure either `docker` or `podman` on your machine.

- `docker` requires the user to be added to the Docker group, or using the root account (e.g. `$ sudo ./build-in-container.sh`).
- `podman` has been tested with both as rootful (e.g. `$ sudo ./build-in-container.sh`) and rootless (e.g. `$ ./build-in-container.sh`). Rootless additionally needs `crun` (e.g. `$ sudo apt install crun`), as `runc` cannot reach `/dev/kvm` from a user namespace.

- - -

`build-in-container.sh` is a wrapper on top of `build.sh`. It detects which OCI-compliant container engine to use, takes care of creating the [container image](./Dockerfile) if missing, and then it starts the container to perform the build from within.

You have three ways to provide the container image:

```console
$ # Option #1 - Automated build (recommended)
$ ./build-in-container.sh
$ ./build-in-container.sh --force   # If you need to rebuild the image from scratch
$
$
$
$ # Option #2 - Manual build
$ docker build -t kali-build/kali-vm .
$ # ...OR...
$ podman build -t kali-build/kali-vm .
$
$
$
$ # Option #3 - Use the pre-generated
$ docker pull registry.gitlab.com/kalilinux/build-scripts/kali-vm:latest
$ docker tag registry.gitlab.com/kalilinux/build-scripts/kali-vm:latest kali-build/kali-vm
$ # ...OR...
$ podman pull registry.gitlab.com/kalilinux/build-scripts/kali-vm:latest
$ podman tag registry.gitlab.com/kalilinux/build-scripts/kali-vm:latest kali-build/kali-vm
$
$ # ...then point the build at it:
$ ./build-in-container.sh                                                                    # Locally built (automated or manual)
$ IMAGE=registry.gitlab.com/kalilinux/build-scripts/kali-vm:latest ./build-in-container.sh   # Pre-generated
```

- - -

If you have both `docker` and `podman` installed, `build-in-container.sh` will default to using `podman`. To change this, prefix `CONTAINER=docker` before `./build-in-container.sh`:

```console
$ CONTAINER=docker ./build-in-container.sh [...]
```

- - -

Now you can use `./build-in-container.sh` (rather than `./build.sh`), to build an image.

## Help

```console
$ ./build.sh --help
Usage: build.sh [OPTIONS] [-- <debos options>]

Build a Kali Linux VM image.

Build options:
  -a, --arch ARCH              Build an image for this architecture (default: amd64)
                               Supported: amd64
  -b, --branch BRANCH          Kali branch used to build the image (default: kali-rolling)
                               Supported: kali-rolling kali-dev kali-last-snapshot
  -f, --format FORMAT          Format to export the image to (default: ...depends on --variant)
                               Supported: hyperv ova ovf qemu raw vagrant virtualbox vmware
  -k, --keep                   Keep intermediary build artifacts
  -m, --mirror URL             Mirror used to build the image (default: http://http.kali.org/kali)
  -o, --output DIR             Output directory (default: /home/kali/kali-vm/output)
  -r, --rootfs ROOTFS          Rootfs to use to build the image (default: none)
  -v, --variant VARIANT        Variant of image to build, see below for details (default: generic)
                               Supported: generic hyperv qemu rootfs virtualbox vmware
  -x, --version VERSION        What to name the image release as (default: rolling)
  -z, --zip                    Compress image and metadata files after the build
  -h, --help                   Show this help and exit

VM options:
  -D, --desktop DESKTOP        Desktop environment installed in the image (default: xfce)
                               Supported: xfce e17 gnome i3 kde lxde mate none
  -H, --hostname HOSTNAME      Set system host name (default: kali)
  -K, --keyboard KEYBOARD      Set keyboard layout (default: us)
                               See README.md for details
  -L, --locale LOCALE          Set locale (default: en_US.UTF-8)
  -P, --packages PKGS          Install extra packages (comma/space separated list)
  -s, --size SIZE              Size of the disk image in GB (default: 86)
  -S, --swap SWAP              Swap as a partition, a file, or none (default: file)
                               Supported: partition file none
  -T, --toolset TOOLSET        The selection of tools to include in the image (default: default)
                               Supported: default everything headless large none
  -U, --userpass USERPASS      Username and password, separated by a colon (default: kali:kali)
  -Z, --timezone TIMEZONE      Set timezone (default: America/New_York)

  Use "same" as the value for -K/-L/-Z to inherit the host's current setting.

The different variants of images are:
  generic     Image with all virtualization support pre-installed, default format: raw
  hyperv      Image pre-configured for Hyper-V "Enhanced Session Mode", default format: hyperv
  qemu        Image with QEMU and SPICE guest agents pre-installed, default format: qemu
  rootfs      Not an image, a root filesystem (no bootloader/kernel), packed in a .tar.gz
  virtualbox  Image with VirtualBox guest utilities pre-installed, default format: virtualbox
  vmware      Image with Open VM Tools pre-installed, default format: vmware

The different formats are:
  hyperv      VHDX disk image, powershell install scripts
  ova         streamOptimized VMDK disk image, OVF metadata file, packed in an OVA archive
  ovf         monolithicSparse VMDK disk image, OVF metadata file
  qemu        QCOW2 disk image, no metadata
  raw         sparse disk image, no metadata
  vagrant     underlying variant's disk image, metadata.json + Vagrantfile, packed in a box archive
  virtualbox  VDI disk image, .vbox metadata file
  vmware      2GbMaxExtentSparse VMDK disk image, VMX metadata file

Apt caching proxy:
  Auto-detected: localhost:3142 (apt-cacher-ng), localhost:8000 (squid-deb-proxy).
  If detected and http_proxy is not set, http_proxy is exported automatically.

Supported environment variables:
  http_proxy  HTTP proxy URL, see README.md for details
  DEBUG       Print extra debug output
  Any --flag value can be pre-set via its env var (e.g. ARCH, BUILD_MIRROR, OUT_DIR)

Most useful debos options:
  --artifactdir DIR   Set artifact directory (default: /home/kali/kali-vm/output)
  --memory SIZE       Memory to build VM, e.g. 4G or 4096M (default: 4G)
  --scratchsize SIZE  Scratch disk to build VM, e.g. 45G (default: 45G)
  --verbose           Make output more detailed
  --debug-shell       Get a shell on the VM
  --help, -h          See all debos options

Examples:
  build.sh
  build.sh --branch kali-rolling --variant qemu
  build.sh -b kali-dev -v vmware -D gnome -T headless
  build.sh -b kali-last-snapshot -v rootfs
  build.sh -r ./output/rootfs-last_snapshot-amd64.tar.gz -f vagrant -v qemu
  build.sh -v virtualbox -- --memory 8G --scratchsize 60G
  build.sh -v hyperv -- --debug-shell
```

_NOTE: Three flags do not share their variable's name: `--mirror` is `BUILD_MIRROR`, `--hostname` is `KALI_HOSTNAME` (bash already sets `HOSTNAME`) and `--output` is `OUT_DIR`. Every other flag is its own name, upper-cased (e.g. `--branch` is `BRANCH`)._

<!-- _NOTE: Setting a "--flag" value as an environment variable only really works on the host (e.g. `./build.sh`). `build-in-container.sh` passes `OUT_DIR` and `SCRATCHPAD_DIR` through, plus its own `HOST_UID`/`HOST_GID`; every other variable you set is dropped._ -->

For more information and/or examples, please see:

- [kali.org/docs/virtualization/](https://www.kali.org/docs/virtualization/)

## Build + Custom Values

Use either `build.sh` or `build-in-container.sh`, at your preference.
From this point we will use `build.sh` for brevity.

The default options will build a [Kali rolling](https://www.kali.org/docs/general-use/kali-branches/) generic VM image, using [Xfce as desktop environment](https://www.kali.org/docs/general-use/switching-desktop-environments/), and the [default toolset](https://www.kali.org/docs/general-use/metapackages/) for AMD64 architecture.

The generic VM option contains as many virtualization tools pre-installed as possible, in a RAW disk image <!-- plain binary image --> (giving the biggest/best compatibility).
Later, we can tailor this to be a more specific solution, but for now, able to use [QEMU](https://www.kali.org/docs/virtualization/install-qemu-guest-vm/).

```console
$ ./build.sh
┏━━(Kali VM image)
┃  * Building a Kali Linux generic VM image for amd64 architecture
┃ # System:
┃  * Build environment is host (bare metal)
┃  * Host architecture is amd64
┃ # Build:
┃  * Branch              : kali-rolling
┃  * Build mirror        : http://http.kali.org/kali/
┃  * Format              : raw
┃  * Keep temporary files: false
┃  * Output              : /home/kali/kali-vm/output/kali-linux-rolling-generic-amd64*
┃  * Variant             : generic
┃  * Version             : rolling
┃  * Zip artifacts       : false
┃ # VM:
┃  * Additional packages :
┃  * Desktop environment : xfce
┃  * Disk size           : 86GB
┃  * Hostname            : kali
┃  * Keyboard            : us
┃  * Locale              : en_US.UTF-8
┃  * Swap                : file
┃  * Timezone            : America/New_York
┃  * Toolset             : default
┃  * UEFI                : false
┃  * Username & password : kali:kali
┃ # VM build resources:
┃  * Memory              : 4G
┃  * Scratch size        : 45G
┃ # Proxy configuration:
┃  * No apt caching proxy detected
┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
[...]
```

- - -

Now, we are going to build it from the [last stable release (last snapshot)](https://www.kali.org/docs/general-use/kali-branches/) of Kali, using `-b`/`--branch`, and using GNOME as the desktop environment, using `-D`/`--desktop`.

Also, we can tailor a build for [VMware](https://www.kali.org/docs/virtualization/install-vmware-guest-vm/), using `-v`/`--variant`. It means that it comes with the Open VM Tools pre-installed, disk in its preferred format so the image produced is ready to be imported "as is" straight in VMware.

```console
$ ./build.sh -b kali-last-snapshot -D gnome -v vmware
```

- - -

This time, we want a 150 GB virtual disk (`-s`/`--size`), install the "everything" tool selection (`-T`/`--toolset`) and as we know we are only going to be using it for VirtualBox, select that with `-v`/`--variant`:

```console
$ ./build.sh -s 150 -T everything -v virtualbox
```

_NOTE: You can drop `kali-linux-` from the metapackage name._

You can use `-T`/`--toolset` and/or `-P`/`--packages` to include additional packages and/or [metapackages](https://www.kali.org/docs/general-use/metapackages/).

The default disk size will accommodate the default tooling. However, should you choose a larger tooling, you may need to increase the disk size with `-s`/`--size` (See [kali.org/docs/installation/installation-sizes/](https://www.kali.org/docs/installation/installation-sizes/) for rough sizing guide):

```console
$ ./build.sh -T large -s 40
$
$ ./build.sh --toolset everything --size 60
```

- - -

If we want a very lightweight build of Kali, which has no desktop environment (`-D`/`--desktop none`) and no default toolset (`-T`/`--toolset none`), other than what we call out.
We will once again, make it a generic image (`-v`/`--variant`), so it has support for most VM engines out there and export it to the OVA format (`-f`/`--format`), so suitable for both VMware and VirtualBox.

Rather than using Kali's metapackages, we can do certain packages by using `-P`/`--packages`.
Either use the option several times (e.g. `-P pkg1 -P pkg2 ...`), or give a comma/space separated value (e.g. `-P "pkg1,pkg2, pkg3 pkg4"`), or a mix of both.

```console
$ ./build.sh -D none -T none -P metasploit-framework,nmap -v generic -f ova
```

- - -

When building a series of images, it's faster to split the build in two: first build a rootfs with `./build.sh -v rootfs` (`-v`/`--variant`), then build each image from it with `./build.sh -r ROOTFS_NAME.tar.gz` (`-r`/`--rootfs`). The rootfs is the slow part, so building it once and reusing it pays off as soon as you need a second image.

In the example below, we built a kali-rolling rootfs first (`-b`/`--branch`, `-v`/`--variant`), and then we build a series of Vagrant images (`-r`/`--rootfs`, `-f`/`--format`, `-v`/`--variant`):

```console
$ ./build.sh -b kali-rolling -v rootfs
$
$ ./build.sh -r output/rootfs-rolling-amd64.tar.gz -f vagrant -v hyperv
$ ./build.sh -r output/rootfs-rolling-amd64.tar.gz -f vagrant -v qemu
$ ./build.sh -r output/rootfs-rolling-amd64.tar.gz -f vagrant -v virtualbox
$ ./build.sh -r output/rootfs-rolling-amd64.tar.gz -f vagrant -v vmware
```

_NOTE: If doing multiple builds parallel/simultaneously, use either `-r/--rootfs` or `--artifactdir` (e.g. `$ ./build.sh -v hyperv -- --artifactdir output/hyperv`)._

<!-- Bulk build easy copy/paste example:

```console
release=YYYY.X
./build.sh -b kali-last-snapshot -v rootfs -x "${release}"
for variant in hyperv qemu virtualbox vmware; do
  ./build.sh -r "output/rootfs-${release}-amd64.tar.gz" -f vagrant -v "${variant}" 2>&1 | tee "${variant}.log" &
done
wait
``` -->

- - -

To set the `keyboard settings`, use `-K`/`--keyboard`.
The setting is of the form `<layouts>/<models>/<variants>/<options>`. Each setting can be omitted (in that case the default is used), or can have multiple values separated by commas. In the most simple case, you might just want to change the keyboard layout, so you'd set `us` for a US keyboard layout, `de` for a German keyboard layout, and so on. Longer explanations and examples can be found in the `keyboard(5)` manual page.
For the list of supported values, you can refer to the file `/usr/share/X11/xkb/rules/xorg.lst` (provided by the package `xkb-data` on Debian and Debian-like systems). This file has different sections (`! layout`,  `! model`, `!variant` and `!option`) that list the possible values for each setting.
You can also check what's configured on your system with `cat /etc/default/keyboard`.
There is also a shortcut of `-K same` to match the host system (i.e. what's set in the file `/etc/default/keyboard`).

To set the `locale`, use `-L`/`--locale`.
Pick a value in the 1st column of `/usr/share/i18n/SUPPORTED`, or check what's configured on your system with `grep -v ^# /etc/locale.gen`, or `echo $LANG`.
There is also a shortcut of `-L same` to match the host system.

To set the `timezone`, use `-Z`/`--timezone`.
Look into `/usr/share/zoneinfo` and pick a directory and a sub-directory.
In doubt, run `tzselect` to guide you, or look at what's configured on your system with `realpath /etc/localtime`.
There is also a shortcut of `-Z same` to match the host system.

To set the name and password for the unprivileged user, use `-U`/`--userpass`.
The value is a single string and the `:` is used to separate the username from the password.

Here we will build a Kali image, and configure it to mimic the host system: same locale and same timezone and same username (with the password of `password`):

```console
$ ./build.sh -K same -L same -Z same -U $USER:password
```

- - -

If you wish to debug a failed run, it might be handy to keep the intermediary build artifacts around afterwards (`-k`/`--keep`), as well as to pull from a specific [Kali mirror](https://www.kali.org/docs/community/kali-linux-mirrors/) (`-m`/`--mirror`) with as much output as possible (`DEBUG=1`):

```console
$ DEBUG=1 ./build.sh --keep --mirror http://kali.download/kali
```

### Variants and formats

Different variants of image can be built, depending on what VM engine you want to run the Kali image in.
The VARIANT mostly defines what extra package gets installed into the image, to add support for a particular VM engine.
Then the FORMAT defines what format for the virtual disk, and what additional metadata files to produce.

If unset, the format (`-f`/`--format`) is automatically set according to the variant (`-v`/`--variant`).
Not every combination of variant and format makes sense, so the table below tries to summarize the most common combinations.

| variant    | format     | disk format             | metadata | pack |
| ---------- | ---------- | ----------------------- | -------- | ---- |
| generic    | raw        |       raw (sparse file) |     none |      |
| generic    | ova        |    streamOptimized VMDK |      OVF |  OVA |
| generic    | ovf        |   monolithicSparse VMDK |      OVF |      |
| qemu       | qemu       |                   QCOW2 |     none |      |
| virtualbox | virtualbox |                     VDI |     VBOX |      |
| vmware     | vmware     | 2GbMaxExtentSparse VMDK |      VMX |      |

The `generic` images come with virtualization support packages pre-installed for QEMU, VirtualBox and VMware, hence the name "generic".
While other images, that target a specific VM engine, only come with support for this particular virtualization engine.

Only the format `ova` defines a container: the result of the build is a `.ova` file, which is a tar archive.
For other formats, the build produces separate files.
They can be bundled together in a 7z archive with `-z`/`--zip`.

There is also a `rootfs` type: this is not an image.
It's a Kali Linux root filesystem tree, without the kernel and the bootloader, and packed in a `.tar.gz` archive.
The main use-case is to reuse it as input to build an OS image, and it's not meant to be used outside of the build system.

## Caching Proxy Configuration

When building OS images, it is useful to have a caching mechanism in place, to avoid downloading all the packages from the Internet, again and again.
To this effect, the build script attempts to detect known caching proxies that would be running on the local host. It first refers to the local APT configuration `Acquire::http::Proxy`. If not set, it then tries to detect `apt-cacher-ng` and `squid-deb-proxy` by checking if a service is listening on their default port. This mechanism doesn't work for `approx` (a well-known APT caching proxy), as it's auto-started on demand.

_NOTE: This detection only runs when using the default mirror. If you pass your own `-m/--mirror` value, detection is skipped._

To override this detection, you can export the environment variable `http_proxy` yourself.
However, you should remember that `debos` does the build within a QEMU Virtual Machine, therefore `localhost` in the build environment refers to the guest VM, not to the host running the build-script. If you want to reach the host from the VM, you will want to use: `http://10.0.2.2`.
For example, if you want to use a proxy that is running on your machine on the port `9876`, use: `export http_proxy=http://10.0.2.2:9876`.
If you want to make sure that no proxy is used, use: `$ http_proxy= ./build.sh`.

Refer to <https://github.com/go-debos/debos#environment-variables> for more details.

Alternatively, you can set up a [local Kali mirror](https://www.kali.org/docs/community/setting-up-a-kali-linux-mirror/).

## Deploy VM Image

`-f`/`--format` decides the output file you get, and how it will be imported.
If it's not set, the output will be based on `-v`/`--variant`. The exception is generic, which gives the `raw` format (`*.img`).

| Format        | File             | Imported with                                                   |
| ------------- | ---------------- | --------------------------------------------------------------- |
| `qemu`        | `.qcow2`         | `qemu-system-x86_64` directly, or `virt-manager`                |
| `virtualbox`  | `.vdi` + `.vbox` | Open the generated `.vbox` machine definition                   |
| `vmware`      | `.vmdk` + `.vmx` | Open the generated `.vmx` machine definition                    |
| `hyperv`      | `.vhdx` + `.ps1` | Run the generated `install-vm.bat`, which calls `create-vm.ps1` |
| `ova` / `ovf` | `.ova` / `.ovf`  | File -> Import Appliance                                        |
| `vagrant`     | `.box`           | `vagrant box add`                                               |
| `raw`         | `.img`           | `dd`, or attach as a raw disk                                   |

### Running in QEMU

This is built with `-v`/`--variant` qemu, so the output is a `.qcow2`.
The image is MBR with `grub-pc`, so the default firmware (SeaBIOS) boots it. Only `-v`/`--variant` hyperv is built for UEFI.

```console
$ sudo apt-get install --no-install-recommends \
    qemu-system-x86
$ qemu-system-x86_64 \
    -drive file=output/kali-linux-rolling-qemu-amd64.qcow2,format=qcow2,if=virtio \
    -enable-kvm \
    -cpu host \
    -m 4096 \
    -smp cores=4
```

_NOTE: The default `-v`/`--variant` generic gives a raw `.img` instead. To boot that, change the `-drive` to `file=output/kali-linux-rolling-generic-amd64.img,format=raw`._

### Vagrant

Built with `-f`/`--format` vagrant, so the output is a `.box` (which really is just a compressed archive made up of the variant's disk image, `metadata.json` and a `Vagrantfile` file).
You can use the pre-built [official HashiCorp Vagrant boxes](https://portal.cloud.hashicorp.com/vagrant/discover/kalilinux), or build one yourself. To spin up a box you built yourself:

```console
$ vagrant box add --name kali-linux-rolling output/kali-linux-rolling-qemu-amd64.box
$ vagrant init kali-linux-rolling
$ vagrant up
```

See:

- [kali.org/docs/virtualization/](https://www.kali.org/docs/virtualization/)
- [kali.org/docs/virtualization/install-vagrant-guest-vm/](https://www.kali.org/docs/virtualization/install-vagrant-guest-vm/)
- [kali.org/docs/virtualization/customizing-kali-vagrant/](https://www.kali.org/docs/virtualization/customizing-kali-vagrant/)

## Troubleshooting

### Build-Script

#### Not Enough Scratch Space

When the scratch area gets full (i.e. the `--scratchsize` value is too low), the build might fail with this kind of error message:

```console
[...]: failed to write (No space left on device)
[...]: Cannot write: No space left on device
```

Solution: bump the value of `--scratchsize`.
You can pass arguments to debos after the special character `--`, so if you need for example 50G, you can do `$ ./build.sh [...] -- --scratchsize=50G`.

### Get A Shell In The VM When The Build Fails

When debugging build failures, it's convenient to be dropped in a shell within the VM where the build takes place.
This is possible by giving the option `--debug-shell` to debos: `$ ./build.sh [...] -- --debug-shell`.

### ovf not compatible with VMware ESXI

This is a known issue, refer to <https://gitlab.com/kalilinux/build-scripts/kali-vm/-/work_items/25#note_1301070132> for a workaround.

## Structure

- `./build.sh` - the main entrypoint _(calls `debos`)_
- `./build-in-container.sh` - wraps `./build.sh` inside the build-helper container environment _(using [`./Dockerfile`](./Dockerfile))_
- `./Dockerfile` - the build-helper container
- `./main.yaml` - the top-level `debos` recipe actually invoked _(calls `./rootfs.yaml` then `./image.yaml`)_
- `./rootfs.yaml` - the `debootstrap`/package-install stage of the recipe
- `./image.yaml` - the partitioning/bootloader/export stage of the recipe
- `./scripts/` - helper scripts used _(`export-*.sh` per format, `setup-*.sh`, `finish-install*.sh`, `generate-*.sh`, `zerofree.sh`)_
- `./overlays/` - files overlaid directly onto the built image's filesystem
- `./kali-archive-keyring.gpg` - the Kali keyring baked into the recipe for package installation

## CI Overview

The [`./.gitlab-ci.yml`](./.gitlab-ci.yml) pipeline: <!-- Note, need a KVM-capable runner to build the images, which isn't on offer with GitLab SaaS -->

- **`lint`** - `shellcheck`/`yamllint`/`hadolint` against the scripts and Dockerfile
- **`build_push_container`** - builds the build-helper container ([`./Dockerfile`](./Dockerfile)) and [publishes it](https://gitlab.com/kalilinux/build-scripts/kali-vm/container_registry)

## Known Limitations

There are a few known limitations of using this build-script:

- [Docker rootless](https://docs.docker.com/engine/security/rootless/) is untested

_If you find something, [let us know](https://gitlab.com/kalilinux/build-scripts/kali-vm/-/work_items)!_
