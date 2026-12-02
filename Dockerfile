## REF: https://hub.docker.com/_/debian
FROM docker.io/debian:stable-slim

RUN /bin/bash -o pipefail -c '\
  ## Update package index
    apt-get update && \
  ## Update OS
    #apt-get -y dist-upgrade && \
  #
  ## Install OS packages
  ##   REF: ./README.md
  #
    env DEBIAN_FRONTEND=noninteractive apt-get install --yes --no-install-recommends \
      # > debos: command not found
        debos \
      # > exec: "mkfs.ext4": executable file not found in $PATH
        e2fsprogs \
      # > open /lib/modules: no such file or directory
        linux-image-amd64 \
      # > /build/scripts/export-raw.sh: 34: xz: not found
        xz-utils \
      # > exec: "parted": executable file not found in $PATH
        parted \
      # > exec: "mkfs.vfat": executable file not found in $PATH
        dosfstools \
      # > /build/scripts/export-hyperv.sh: 106: 7zr: not found
        7zip \
      # > /build/scripts/export-raw.sh: 31: bmaptool: not found
        bmap-tools \
      # > /build/scripts/export-hyperv.sh: 26: qemu-img: not found
        qemu-utils \
      # > /build/scripts/zerofree.sh: 16: zerofree: not found
        zerofree \
      ## Optional, see: ./README.md
      # > WARNING: Skipping keyboard validation: /usr/share/X11/xkb/rules/xorg.lst missing
        xkb-data \
      ## If using a HTTPS mirror
      # > ERROR: The certificate of 'http.kali.org' is not trusted.
      # > ERROR: The certificate of 'http.kali.org' doesn't have a known issuer.
        ca-certificates \
      && \
  #
  ## Clean up
  #
    apt-get --quiet --yes --purge autoremove && \
    apt-get --quiet --yes clean && \
    rm -rfv \
      /usr/share/doc \
      /usr/share/man \
      /var/lib/apt/lists/* \
      /tmp/* \
      /var/tmp/*'
