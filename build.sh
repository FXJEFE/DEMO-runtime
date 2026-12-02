#!/usr/bin/env bash
#
# $ ./$0
# $ ./$0 --branch kali-rolling --variant qemu
# $ ./$0 -b kali-dev -v vmware -D gnome -T headless
# $ ./$0 -b kali-last-snapshot -v rootfs
# $ ./$0 -r ./output/rootfs-last_snapshot-amd64.tar.gz -f vagrant -v qemu
# $ ./$0 -v virtualbox -- --memory 8G --scratchsize 60G
# $ ./$0 -v hyperv -- --debug-shell
# $ BUILD_MIRROR=http://kali.download/kali ./$0
# $ http_proxy= ./$0
# $ DEBUG=1 ./$0
#
# REF:
#   - https://gitlab.com/kalilinux/build-scripts/kali-vm
#   - https://gitlab.com/kalilinux/nethunter/build-scripts/kali-nethunter-pro
#

# - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -

#
## Environment
#

set -euEo pipefail
trap 'echo "ERROR: ${BASH_SOURCE[0]}:${LINENO} (status ${?})" >&2' ERR
trap 'cleanup_perms' EXIT
trap 'cleanup_ps; cleanup_fs' INT TERM

cd "$( dirname "$( readlink -f "${BASH_SOURCE[0]}" )" )"

# - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -

#
## Variables
#

## Defaults
DEFAULT_ARCH="amd64"
DEFAULT_BRANCH="kali-rolling"
DEFAULT_BUILD_MIRROR="http://http.kali.org/kali"
DEFAULT_DESKTOP="xfce"
DEFAULT_KALI_HOSTNAME="kali"
DEFAULT_KEEP="false"
DEFAULT_KEYBOARD="us"
DEFAULT_LOCALE="en_US.UTF-8"
DEFAULT_MEMORY="4G"   # 2G isn't enough, which is debos's default
DEFAULT_OUT_DIR="${PWD}/output"
DEFAULT_PACKAGES=
DEFAULT_SCRATCHSIZE="45G"
DEFAULT_SWAP="file"
DEFAULT_SIZE="86"
DEFAULT_TIMEZONE="America/New_York"
DEFAULT_TOOLSET="default"   # Its value depends on ${DESKTOP}  See: default_toolset()
DEFAULT_USERPASS="kali:kali"
DEFAULT_VARIANT="generic"
DEFAULT_ZIP="false"

ARCH="${ARCH:-$DEFAULT_ARCH}"
BRANCH="${BRANCH:-$DEFAULT_BRANCH}"
BUILD_MIRROR="${BUILD_MIRROR:-$DEFAULT_BUILD_MIRROR}"
DEBUG="${DEBUG:-}"
DESKTOP="${DESKTOP:-$DEFAULT_DESKTOP}"
FORMAT="${FORMAT:-}"
HOST_ARCH=$( dpkg --print-architecture 2>/dev/null || true )   # Alt: $( uname -m )
KALI_HOSTNAME="${KALI_HOSTNAME:-$DEFAULT_KALI_HOSTNAME}"
KEEP="${KEEP:-$DEFAULT_KEEP}"
KEYBOARD="${KEYBOARD:-$DEFAULT_KEYBOARD}"
LOCALE="${LOCALE:-$DEFAULT_LOCALE}"
MEMORY="${MEMORY:-$DEFAULT_MEMORY}"
OUT_DIR="${OUT_DIR:-$DEFAULT_OUT_DIR}"
OUT_FILENAME=
PACKAGES="${PACKAGES:-$DEFAULT_PACKAGES}"
PASSWORD=   # Will come from ${USERPASS}
PLATFORM="image"
PROJECT="VM"
PROMPT="$"
ROOTFS="${ROOTFS:-}"
SCRATCHPAD_DIR="${SCRATCHPAD_DIR:-}"   # Build working directory. This is also debos/fakemachine's TMPDIR variable
SCRATCHSIZE="${SCRATCHSIZE:-$DEFAULT_SCRATCHSIZE}"
SIZE="${SIZE:-$DEFAULT_SIZE}"
SWAP="${SWAP:-$DEFAULT_SWAP}"
TIMEZONE="${TIMEZONE:-$DEFAULT_TIMEZONE}"
TOOLSET="${TOOLSET:-$DEFAULT_TOOLSET}"
UEFI=
USERNAME=   # Will come from ${USERPASS}
USERPASS="${USERPASS:-$DEFAULT_USERPASS}"
VARIANT="${VARIANT:-$DEFAULT_VARIANT}"
VERSION="${VERSION:-}"   # Its default value depends on ${BRANCH}  See: default_version()
ZIP="${ZIP:-$DEFAULT_ZIP}"

## Apt caching proxies to auto-detect
KNOWN_CACHING_PROXIES="\
3142 apt-cacher-ng
8000 squid-deb-proxy"
DETECTED_CACHING_PROXY=

## Supported values
SUPPORTED_ARCHITECTURES="amd64"
SUPPORTED_BRANCHES="kali-rolling kali-dev kali-last-snapshot"
SUPPORTED_DESKTOPS="xfce e17 gnome i3 kde lxde mate none"
SUPPORTED_SWAP="partition file none"
SUPPORTED_FORMATS="hyperv ova ovf qemu raw vagrant virtualbox vmware"
SUPPORTED_TOOLSETS="default everything headless large none"
SUPPORTED_VARIANTS="generic hyperv qemu rootfs virtualbox vmware"

# - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -

#
## Functions
#

## display_help - print usage info and exit
display_help() {
  cat <<EOF
Usage: $( basename "${0}" ) [OPTIONS] [-- <debos options>]

Build a Kali Linux ${PROJECT} ${PLATFORM}.

Build options:
  -a, --arch ARCH              Build an ${PLATFORM} for this architecture (default: $( b "${DEFAULT_ARCH}" ))
                               Supported: ${SUPPORTED_ARCHITECTURES}
  -b, --branch BRANCH          Kali branch used to build the ${PLATFORM} (default: $( b "${DEFAULT_BRANCH}" ))
                               Supported: ${SUPPORTED_BRANCHES}
  -f, --format FORMAT          Format to export the ${PLATFORM} to (default: ...depends on --variant)
                               Supported: ${SUPPORTED_FORMATS}
  -k, --keep                   Keep intermediary build artifacts
  -m, --mirror URL             Mirror used to build the ${PLATFORM} (default: $( b "${DEFAULT_BUILD_MIRROR}" ))
  -o, --output DIR             Output directory (default: $( b "${DEFAULT_OUT_DIR}" ))
  -r, --rootfs ROOTFS          Rootfs to use to build the ${PLATFORM} (default: $( b none ))
  -v, --variant VARIANT        Variant of ${PLATFORM} to build, see below for details (default: $( b "${DEFAULT_VARIANT}" ))
                               Supported: ${SUPPORTED_VARIANTS}
  -x, --version VERSION        What to name the ${PLATFORM} release as (default: $( b "$( default_version )" ))
  -z, --zip                    Compress ${PLATFORM} and metadata files after the build
  -h, --help                   Show this help and exit

${PROJECT} options:
  -D, --desktop DESKTOP        Desktop environment installed in the ${PLATFORM} (default: $( b "${DEFAULT_DESKTOP}" ))
                               Supported: ${SUPPORTED_DESKTOPS}
  -H, --hostname HOSTNAME      Set system host name (default: $( b "${DEFAULT_KALI_HOSTNAME}" ))
  -K, --keyboard KEYBOARD      Set keyboard layout (default: $( b "${DEFAULT_KEYBOARD}" ))
                               See README.md for details
  -L, --locale LOCALE          Set locale (default: $( b "${DEFAULT_LOCALE}" ))
  -P, --packages PKGS          Install extra packages (comma/space separated list)
  -s, --size SIZE              Size of the disk image in GB (default: $( b "${DEFAULT_SIZE}" ))
  -S, --swap SWAP              Swap as a partition, a file, or none (default: $( b "${DEFAULT_SWAP}" ))
                               Supported: ${SUPPORTED_SWAP}
  -T, --toolset TOOLSET        The selection of tools to include in the ${PLATFORM} (default: $( b "$( default_toolset )" ))
                               Supported: ${SUPPORTED_TOOLSETS}
  -U, --userpass USERPASS      Username and password, separated by a colon (default: $( b "${DEFAULT_USERPASS}" ))
  -Z, --timezone TIMEZONE      Set timezone (default: $( b "${DEFAULT_TIMEZONE}" ))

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
  --artifactdir DIR   Set artifact directory (default: $( b "${DEFAULT_OUT_DIR}" ))
  --memory SIZE       Memory to build VM, e.g. 4G or 4096M (default: $( b "${DEFAULT_MEMORY}" ))
  --scratchsize SIZE  Scratch disk to build VM, e.g. 45G (default: $( b "${DEFAULT_SCRATCHSIZE}" ))
  --verbose           Make output more detailed
  --debug-shell       Get a shell on the VM
  --help, -h          See all debos options

Examples:
  $( basename "${0}" )
  $( basename "${0}" ) --branch kali-rolling --variant qemu
  $( basename "${0}" ) -b kali-dev -v vmware -D gnome -T headless
  $( basename "${0}" ) -b kali-last-snapshot -v rootfs
  $( basename "${0}" ) -r ./output/rootfs-last_snapshot-amd64.tar.gz -f vagrant -v qemu
  $( basename "${0}" ) -v virtualbox -- --memory 8G --scratchsize 60G
  $( basename "${0}" ) -v hyperv -- --debug-shell
EOF
  exit 0
}

## b <text> - bold-wrap text if writing to a TTY, else pass through
if [ -t 1 ] && [ -t 2 ]; then
  b() { tput bold; echo -n "${*}"; tput sgr0; }
else
  b() { echo -n "${*}"; }
fi

## vrun <cmd> [args] - log timestamped command, then execute it
##   Using pipes with vrun() doesn't work too well
vrun() { { echo -n "[$( date -u +'%H:%M:%S' )] ${PROJECT// /}:~${PROMPT} "; b "${*}"; echo; } 1>&2; "${@}" <&0 & child_pid=${!}; local _rc=0; wait "${child_pid}" || _rc=${?}; return "${_rc}"; }

## point <text> - print a bullet-prefixed line
point() { echo " * ${*}"; }
## warn <msg> - print WARNING-prefixed message to stderr
warn()  { echo "WARNING: ${*}" 1>&2; }
## fail <msg> - print ERROR-prefixed message to stderr and exit 1
fail()  { echo "ERROR: ${*}" 1>&2; exit 1; }
## debug <msg> - print DEBUG-prefixed message to stderr
debug() { [ -n "${DEBUG}" ] && echo "DEBUG: ${*}" 1>&2; return 0; }

## require_arg <flag> <value> - fail if value is empty
require_arg() {
  [ -n "${2:-}" ] || fail "Option ${1} requires an argument";
}

## fail_invalid <flag> <value> [extra...] - fail with "Invalid value 'X' for option Y (...)"
fail_invalid() {
  local _msg="Invalid value '${2}' for option ${1}"

  shift 2
  [ "${#}" -gt 0 ] \
    && _msg="${_msg} (${*})"
  fail "${_msg}"
}

## in_list <word> <list> - return 0 if word matches any item, else 1
in_list() {
  local _word="${1}"
  local _list="${2}"
  local _item=

  # shellcheck disable=SC2086  # ${list} is intentionally word-split
  for _item in ${_list}; do
    [ "${_item}" = "${_word}" ] \
      && return 0
  done
  return 1
}

## kali_message <title> - wrap piped lines in a kali-themed box with bold title
kali_message() {
  local _line=

  echo   "┏━━($( b "$*" ))"
  while IFS= read -r _line; do
    echo "┃ ${_line}"
  done
  echo   "┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
}

## default_version - return BRANCH minus "kali-" prefix (e.g. "last_snapshot" from "kali-last-snapshot")
default_version() {
  local _version="${BRANCH#kali-}"
  #[ -n "${CI_COMMIT_SHORT_SHA:-}" ] \
  #  && _version="${_version}_${CI_COMMIT_SHORT_SHA}"
  echo "${_version//-/_}";   # Alt: echo "${_version//-/_}_$( date -u +%Y_%m_%d )"
}

## is_cross_build - return 0 if HOST_ARCH and ARCH require cross-architecture builds, else 1
is_cross_build() {
  [ "${HOST_ARCH}" != "${ARCH}" ]
}

## cleanup_ps - kill vrun() processes
cleanup_ps() {
  if [ -n "${child_pid:-}" ]; then
    #pkill -TERM -P "${child_pid}" 2>/dev/null || true
    kill -TERM "${child_pid}"     2>/dev/null || true
  fi
}

## cleanup_perms - chown ${OUT_DIR} back to non-root who ran ./build*.sh (matters more if ran with sudo)
cleanup_perms() {
  local _uid="${HOST_UID:-${SUDO_UID:-}}"
  local _gid="${HOST_GID:-${SUDO_GID:-${_uid}}}"

  [ -n "${_uid}" ]      || return 0
  [ -d "${OUT_DIR:-}" ] || return 0
  chown -R "${_uid}:${_gid}" "${OUT_DIR}/" || true   # Skipping: $ chown -v [...]   ...too noisy
}

## detect_container - return engine name if running in a container, else empty
detect_container() {
  local _engine=

  if [ -e /.dockerenv ]; then
    echo "docker"
    return
  fi

  if [ -e /run/.containerenv ]; then
    _engine=$( grep -oE '^engine="?[^"]*"?' /run/.containerenv 2>/dev/null \
                  | sed -E 's/^engine="?([^"]*)"?/\1/' \
                  | head -1 \
                || true )
    echo "${_engine:-podman}"
    return
  fi

  if [ -r /proc/1/environ ]; then
    _engine=$( tr '\0' '\n' < /proc/1/environ 2>/dev/null \
                  | sed -n 's/^container=//p' \
                  | head -1 )
    if [ -n "${_engine}" ]; then
      echo "${_engine}"
      return
    fi
  fi

  if [ -r /proc/1/cgroup ]; then
    _engine=$( grep -oE '(docker|containerd|podman|lxc|kubepods)' /proc/1/cgroup 2>/dev/null \
                  | head -1 \
                || true )
    if [ -n "${_engine}" ]; then
      echo "${_engine}"
      return
    fi
  fi

  return 0
}

## detect_apt_caching_proxy - return "PORT NAME" of a local apt-caching proxy, or empty
detect_apt_caching_proxy() {
  local _port=
  local _proxy=

  ## Use APT's configured proxy if set
  if [ -x /usr/bin/apt-config ]; then
    _proxy=$( apt-config dump --format '%v%n' Acquire::http::Proxy )
    _proxy="${_proxy%/}"
    [[ "${_proxy}" == *:*:* ]] && _port="${_proxy##*:}"
    if [[ "${_port}" =~ ^[0-9]+$ ]]; then
      echo "${_port} apt-config"
      return
    fi
  fi

  ## Attempt to detect well-known http caching proxies on localhost
  ##   See bash(1) section "REDIRECTION". This is not bullet-proof.
  while read -r _port _proxy; do
    ( : </dev/tcp/localhost/"${_port}" ) 2>/dev/null \
      || continue
    echo "${_port} ${_proxy}"
    return
  done <<< "${KNOWN_CACHING_PROXIES}"
}

## create_image <debos_args> - main magic
create_image() {
  local _cmd_args=()

  [ -n "${DEBUG}" ] && _cmd_args+=(--verbose)

  ## debos/fakemachine reads $TMPDIR directly for its scratchpad (temp/working dir/artifacts)
  ##   ./fake-scratch.img.* is always in ${PWD}
  [ -n "${SCRATCHPAD_DIR}" ] \
    && export TMPDIR="${SCRATCHPAD_DIR}" \
    && mkdir -pv "${SCRATCHPAD_DIR}/"

  vrun debos "${@}" \
    -t arch:"${ARCH}" \
    -t branch:"${BRANCH}" \
    -t desktop:"${DESKTOP}" \
    -t format:"${FORMAT}" \
    -t hostname:"${KALI_HOSTNAME}" \
    -t imagename:"${OUT_FILENAME}" \
    -t imagesize:"${SIZE}" \
    -t keep:"${KEEP}" \
    -t keyboard:"${KEYBOARD}" \
    -t locale:"${LOCALE}" \
    -t mirror:"${BUILD_MIRROR}" \
    -t packages:"${PACKAGES}" \
    -t password:"${PASSWORD}" \
    -t rootfs:"${ROOTFS}" \
    -t timezone:"${TIMEZONE}" \
    -t swap:"${SWAP}" \
    -t toolset:"${TOOLSET}" \
    -t uefi:"${UEFI}" \
    -t username:"${USERNAME}" \
    -t variant:"${VARIANT}" \
    -t zip:"${ZIP}" \
    "${_cmd_args[@]}" \
    main.yaml
}

## check_os - check the host
check_os() {
  if grep -q -e "^ID=debian" -e "^ID_LIKE=debian" /usr/lib/os-release; then
    # shellcheck disable=SC1091
    debug "OS: $( . /usr/lib/os-release && echo "${NAME}" "${VERSION}" )"
  elif [ -e /etc/debian_version ]; then
    debug "OS: $( cat /etc/debian_version )"
  else
    fail "Non Debian-based OS"
  fi
}

## valid_hostname <name> - check name is letters/digits/hyphens, no leading/trailing hyphen
valid_hostname() {
  ## See hostname(7) and netcfg/netcfg-common.c from debian-installer
  local _name="${1}"

  [[ "${_name}" =~ ^[A-Za-z0-9-]+$ ]] \
    || return 1

  ## Alt: [[ "${_name}" =~ ^-|-$ ]]
  [[ "${_name}" == -* || "${_name}" == *- ]] \
    && return 1

  return 0
}

## cleanup_fs - rm temp files
cleanup_fs() {
  rm -f "${PWD}"/fake-scratch.img.*
}

## fail_mismatch <opt1> <opt2> [extra...] - fail with "Option mismatch, X cannot be used together with Y [...]"
fail_mismatch() {
  local _msg="Option mismatch, ${1} cannot be used together with ${2}"

  shift 2
  [ "${#}" -gt 0 ] \
    && _msg="${_msg} (${*})"
  fail "${_msg}"
}

## parse_size <input> [default_unit] - normalize a size to "<digits><unit>"
parse_size() {
  local _input="${1}"
  local _default_unit="${2:-G}"

  if [[ "${_input}" =~ ^([0-9]+)([KMGTkmgt][Bb]?)?$ ]]; then
    local _digits="${BASH_REMATCH[1]}"
    local _unit="${BASH_REMATCH[2]:-$_default_unit}"

    echo "${_digits}${_unit^^}"
  else
    return 1
  fi
}

## default_toolset - return the toolset to use when -T isn't given (depends on DESKTOP)
##   REF: https://www.kali.org/tools/kali-meta/
default_toolset() {
  [ "${DESKTOP}" = "none" ] \
    && echo "headless" \
    || echo "default";
}

## valid_username <name> - check username is valid
valid_username() {
  local _name="${1}"
  [[ "${_name}" =~ ^[a-z_][a-z0-9_-]*$ ]]
}

## get_keyboard - return the host's X11 keyboard config (layout/model/variant/options)
# shellcheck source=/dev/null
get_keyboard() {
  ( . /etc/default/keyboard 2>/dev/null \
    && [ -n "${XKBLAYOUT:-}" ] \
    && echo "${XKBLAYOUT}/${XKBMODEL:-}/${XKBVARIANT:-}/${XKBOPTIONS:-}" \
    || echo "${DEFAULT_KEYBOARD}"
  ) \
   | sed 's:/*$::';
}

## get_locale - return the host's ${LANG}
get_locale() { [ -n "${LANG:-}" ] \
  && echo "${LANG}" \
  || echo "${DEFAULT_LOCALE}"; }

## get_timezone - return the host's /etc/localtime target
get_timezone() { [ -h /etc/localtime ] \
  && realpath --relative-to /usr/share/zoneinfo /etc/localtime \
  || echo "${DEFAULT_TIMEZONE}"; }

## valid_keyboard <layout/model/variant/options> - check against /usr/share/X11/xkb/rules/xorg.lst, return 0 if X11 isn't installed
valid_keyboard() {
  ## See keyboard(5) and xkeyboard-config(7)
  local _layouts _model _variants _options
  local _valid_layouts _valid_models _valid_variants _valid_options
  local _layout _variant _option
  local _layout_array _variant_array _option_array

  if [ -e /usr/share/X11/xkb/rules/xorg.lst ]; then
    IFS='/' read -r _layouts _model _variants _options <<< "${1}"

    if [[ -n "${_layouts}" ]]; then
      _valid_layouts=$( sed -n '/^! layout/,/^$/p' /usr/share/X11/xkb/rules/xorg.lst | awk 'NR > 1 && NF {print $1}' )
      IFS=',' read -r -a _layout_array <<< "${_layouts}"
      for _layout in "${_layout_array[@]}"; do
        if ! echo "${_valid_layouts}" | grep -qxF "${_layout}"; then
          echo "Invalid layout: ${_layout}"
          return 1
        fi
      done
    fi

    if [[ -n "${_model}" ]]; then
      _valid_models=$( sed -n '/^! model/,/^$/p' /usr/share/X11/xkb/rules/xorg.lst | awk 'NR > 1 && NF {print $1}' )
      if ! echo "${_valid_models}" | grep -qxF "${_model}"; then
        echo "Invalid model: ${_model}"
        return 1
      fi
    fi

    if [[ -n "${_variants}" ]]; then
      _valid_variants=$( sed -n '/^! variant/,/^$/p' /usr/share/X11/xkb/rules/xorg.lst | awk 'NR > 1 && NF {print $1}' )
      IFS=',' read -r -a _variant_array <<< "${_variants}"
      for _variant in "${_variant_array[@]}"; do
        if ! echo "${_valid_variants}" | grep -qxF "${_variant}"; then
          echo "Invalid variant: ${_variant}"
          return 1
        fi
      done
    fi

    if [[ -n "${_options}" ]]; then
      _valid_options=$( sed -n '/^! option/,/^$/p' /usr/share/X11/xkb/rules/xorg.lst | awk 'NR > 1 && NF {print $1}' )
      IFS=',' read -r -a _option_array <<< "${_options}"
      for _option in "${_option_array[@]}"; do
        if ! echo "${_valid_options}" | grep -qxF "${_option}"; then
          echo "Invalid option: ${_option}"
          return 1
        fi
      done
    fi

    return 0
  else
    ## X11/XKB may not be installed (like in containers) - the layout could still be valid, so no need to exit here
    warn "Skipping keyboard validation: /usr/share/X11/xkb/rules/xorg.lst missing"
    warn "X11 is likely not installed (e.g. building in a container)"
    warn "Build may fail later if keyboard settings are invalid"
    return 0
  fi
}

# - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -

#
## Parse & validate arguments
#

## What's left on the command-line after `--` is forwarded verbatim to debos
_debos_args=()
while [ "${#}" -gt 0 ]; do
  ## "Fix" any user-input
  case "${1}" in
    ## Boolean flags, behave as if the user just toggled them
    --help=*|--keep=*|--zip=*)
        set -- "${1%%=*}" "${@:2}" ;;
    ## Pre-normalize, drop "=".
    ##   E.g.: "--foo=bar" -> "--foo bar"
    --*=*)
        set -- "${1%%=*}" "${1#*=}" "${@:2}" ;;
  esac

  case "${1}" in
    -a|--arch)             require_arg "${1}" "${2:-}"; ARCH="${2}";                 shift 2 ;;
    -b|--branch)           require_arg "${1}" "${2:-}"; BRANCH="${2}";               shift 2 ;;
    -D|--desktop)          require_arg "${1}" "${2:-}"; DESKTOP="${2}";              shift 2 ;;
    -f|--format)           require_arg "${1}" "${2:-}"; FORMAT="${2}";               shift 2 ;;
    -h|--help)             display_help ;;
    -H|--hostname)         require_arg "${1}" "${2:-}"; KALI_HOSTNAME="${2}";        shift 2 ;;
    -k|--keep)             KEEP=true;                                                shift ;;
    -K|--keyboard)         require_arg "${1}" "${2:-}"; KEYBOARD="${2}";             shift 2 ;;
    -L|--locale)           require_arg "${1}" "${2:-}"; LOCALE="${2}";               shift 2 ;;
    -m|--mirror)           require_arg "${1}" "${2:-}"; BUILD_MIRROR="${2}";         shift 2 ;;
    -o|--output)           require_arg "${1}" "${2:-}"; OUT_DIR="${2}";              shift 2 ;;
    -P|--packages)         require_arg "${1}" "${2:-}"; PACKAGES="${PACKAGES} ${2}"; shift 2 ;;
    -r|--rootfs)           require_arg "${1}" "${2:-}"; ROOTFS="${2}";               shift 2 ;;
    -s|--size)             require_arg "${1}" "${2:-}"; SIZE="${2}";                 shift 2 ;;
    -S|--swap)             require_arg "${1}" "${2:-}"; SWAP="${2}";                 shift 2 ;;
    -T|--toolset)          require_arg "${1}" "${2:-}"; TOOLSET="${2}";              shift 2 ;;
    -U|--userpass)         require_arg "${1}" "${2:-}"; USERPASS="${2}";             shift 2 ;;
    -v|--variant)          require_arg "${1}" "${2:-}"; VARIANT="${2}";              shift 2 ;;
    -x|--version)          require_arg "${1}" "${2:-}"; VERSION="${2}";              shift 2 ;;
    -Z|--timezone)         require_arg "${1}" "${2:-}"; TIMEZONE="${2}";             shift 2 ;;
    -z|--zip)              ZIP=true;                                                 shift ;;
    --)                    shift; _debos_args=("${@}"); break ;;
    *)                     fail "Unknown option: ${1}" ;;
  esac
done
set -- "${_debos_args[@]}"
unset _debos_args

## Link/sync ${OUT_DIR} with debos's --artifactdir
## Method #1 - issue is, doesn't like spaces
#ARTIFACTDIR_ARG=$( echo "${@}" | grep -o -- "--artifactdir[= ][^ ]\+" || : )
#if [ -n "${ARTIFACTDIR_ARG}" ]; then
#  OUT_DIR="${ARTIFACTDIR_ARG##*[= ]}"   # Alt: OUT_DIR="$( echo "${ARTIFACTDIR_ARG}" | sed "s/^.*[= ]//" )"
#  point "Using --artifactdir from debos args: $( b "${OUT_DIR}" )"
#else
#  set -- "${@}" --artifactdir="${OUT_DIR}"
#fi
## Method #2
_args=( "${@}" )
_found=
for (( _i=0; _i < ${#_args[@]}; _i++ )); do
  case "${_args[_i]}" in
    --artifactdir=*) _found="${_args[_i]#*=}" ;;
    --artifactdir)   _found="${_args[_i+1]:-}" ;;
  esac
done
if [ -n "${_found}" ]; then
  OUT_DIR="${_found}"
  point "Using --artifactdir from debos args: $( b "${OUT_DIR}" )"
else
  set -- "${@}" --artifactdir="${OUT_DIR}"
fi
unset _args _found _i

## Remaining command-line args go to debos
## We will set some options for debos, unless it was already set by the caller
## There is less validation done on these inputs

MEMORY="$( parse_size "${MEMORY}" G )" \
  || fail_invalid --memory "${MEMORY}" "must be a number, optionally followed by K/M/G/T (+ optional B)"

SCRATCHSIZE="$( parse_size "${SCRATCHSIZE}" G )" \
  || fail_invalid --scratchsize "${SCRATCHSIZE}" "must be a number, optionally followed by K/M/G/T (+ optional B)"

## Inject debos defaults for: --memory and --scratchsize (if the user didn't)
## The scratchsize needed to build a Kali Linux image (kali-rolling branch & Xfce desktop) from scratch (ie. in one step/build, no intermediary rootfs) as of June 2022:
##   - Default toolset   : 14G
##   - Large toolset     : 24G
##   - Everything toolset: 40G
_args=( "${@}" )
_have_memory=0
_have_scratch=0
for (( _i=0; _i < ${#_args[@]}; _i++ )); do
  case "${_args[_i]}" in
    -m=*|--memory=*)  _have_memory=1;  MEMORY="${_args[_i]#*=}" ;;
    -m|--memory)      _have_memory=1;  MEMORY="${_args[_i+1]:-${MEMORY}}" ;;
    --scratchsize=*)  _have_scratch=1; SCRATCHSIZE="${_args[_i]#*=}" ;;
    --scratchsize)    _have_scratch=1; SCRATCHSIZE="${_args[_i+1]:-${SCRATCHSIZE}}" ;;
  esac
done
[ "${_have_memory}"  = 1 ] || set -- "${@}" --memory="${MEMORY}"
[ "${_have_scratch}" = 1 ] || set -- "${@}" --scratchsize="${SCRATCHSIZE}"
unset _args _have_memory _have_scratch _i

## Normalize ARCH
case "${ARCH,,}" in
  x64|x86_64|x86-64|amd64)
    ARCH=amd64
    ;;
esac

## Normalize BRANCH
case ${BRANCH,,} in
  kali-last-release|kali-last-snapshot)
    BRANCH=kali-last-snapshot
    ;;
esac

## Normalize OUT_DIR
OUT_DIR="${OUT_DIR%/}"

## Normalize BUILD_MIRROR
BUILD_MIRROR="${BUILD_MIRROR%/}/"

## Normalize TOOLSET: strip "kali-linux-" prefix if present
TOOLSET="${TOOLSET#kali-linux-}"

## When building from an existing rootfs, ARCH/VERSION come from the rootfs name.
## Other options (DESKTOP, BRANCH, etc.) are ignored - the rootfs already baked them in.
if [ -n "${ROOTFS}" ]; then
  ## Asked to build a rootfs and passed in an existing rootfs
  [ "${VARIANT}" == "rootfs" ] \
    && fail_mismatch -r "'-v rootfs'"

  [ "$( realpath "$( dirname "${ROOTFS}" )" )" = "$( realpath "${OUT_DIR}" )" ] \
    || fail "rootfs must be within: ${OUT_DIR}"

  ROOTFS="$( basename "${ROOTFS}" )"
  [[ "${ROOTFS}" =~ ^rootfs-.+-[a-z0-9]+\.tar\.gz$ ]] \
    || fail_invalid -r "${ROOTFS}" "must match the pattern 'rootfs-<version>-<arch>.tar.gz'"

  [ -f "${OUT_DIR}/${ROOTFS}" ] \
    || fail_invalid -r "${ROOTFS}" "no such file: ${OUT_DIR}/${ROOTFS}"

  ARCH="$( echo "${ROOTFS}" | sed "s/\.tar\.gz$//" | awk -F- '{print $NF}' )"       # Alt: ARCH="${ROOTFS%.tar.gz}"; ARCH="${ARCH##*-}"
  VERSION="$( echo "${ROOTFS}" | sed -E "s/^rootfs-(.*)-${ARCH}\.tar\.gz$/\1/" )"   # Alt: VERSION="${ROOTFS#rootfs-}"; VERSION="${VERSION%-${ARCH}.tar.gz}"
else
  ## Validate some options
  in_list "${BRANCH}" "${SUPPORTED_BRANCHES}" \
    || fail_invalid -b "${BRANCH}"

  in_list "${DESKTOP}" "${SUPPORTED_DESKTOPS}" \
    || fail_invalid -D "${DESKTOP}"

  valid_hostname "${KALI_HOSTNAME}" \
    || fail_invalid -H "${KALI_HOSTNAME}" "must contain only letters, digits and hyphens"

  in_list "${TOOLSET}" "${SUPPORTED_TOOLSETS}" \
    || fail_invalid -T "${TOOLSET}"

  ## Unpack USERPASS to USERNAME and PASSWORD
  echo "${USERPASS}" | grep -q ":" \
    || fail_invalid -U "${USERPASS}" "must be of the form <username>:<password>"
  USERNAME="$( echo "${USERPASS}" | cut -d: -f1 )"
  PASSWORD="$( echo "${USERPASS}" | cut -d: -f2- )"

  valid_username "${USERNAME}" \
    || fail_invalid -U "${USERPASS}" "username must start with a lowercase letter or underscore, followed by lowercase letters, digits, underscores or hyphens"

  [ -n "${PASSWORD}" ] \
    || fail_invalid -U "${USERPASS}" "password cannot be empty"

  unset USERPASS

  ## TOOLSET/VERSION depend on other vars, set them now
  [ "${TOOLSET}" = "default" ] && TOOLSET="$( default_toolset )"
  [ -n "${VERSION}" ] || VERSION="$( default_version )"

  ## 'same' magic values - match the host system
  [ "${KEYBOARD}" = "same" ] && KEYBOARD="$( get_keyboard )" && point "Resolved keyboard from host: $( b "${KEYBOARD}" )"
  [ "${LOCALE}"   = "same" ] && LOCALE="$( get_locale )" && point "Resolved locale from host: $( b "${LOCALE}" )"
  [ "${TIMEZONE}" = "same" ] && TIMEZONE="$( get_timezone )" && point "Resolved timezone from host: $( b "${TIMEZONE}" )"

  _kb_err="$( valid_keyboard "${KEYBOARD}" )" \
    || fail_invalid -K "${KEYBOARD}" "${_kb_err}; expected form <layouts>/<models>/<variants>/<options>, see README.md"
  unset _kb_err
fi

## Validate VERSION - it ends up in OUT_FILENAME, so a "/" would escape ${OUT_DIR}
[[ "${VERSION}" == *[[:space:]/]* ]] \
  && fail_invalid -x "${VERSION}" "must not contain spaces or '/'"

## Validate BUILD_MIRROR - it gets handed to apt/debootstrap, where a malformed URL fails late and opaquely
[[ "${BUILD_MIRROR}" =~ ^[A-Za-z][A-Za-z0-9+.-]*://[^[:space:]]+$ ]] \
  || fail_invalid -m "${BUILD_MIRROR}" "must be a URL with no spaces (e.g. http://host/path)"

## Pick a default format from the variant if none set
## No format allowed when building a rootfs
if [ "${VARIANT}" != "rootfs" ]; then
  if [ -z "${FORMAT}" ]; then
    case "${VARIANT}" in
      generic)    FORMAT=raw ;;
      hyperv)     FORMAT=hyperv ;;
      qemu)       FORMAT=qemu ;;
      virtualbox) FORMAT=virtualbox ;;
      vmware)     FORMAT=vmware ;;
      *)          fail_invalid -v "${VARIANT}" ;;
    esac
  fi
  in_list "${FORMAT}" "${SUPPORTED_FORMATS}" \
    || fail_invalid -f "${FORMAT}"
else
  [ -n "${FORMAT}" ] \
    && fail_mismatch -f "'-v rootfs'"
fi

## Decide whether it will be a UEFI image, according to the variant
if [ "${VARIANT}" = "hyperv" ]; then
  UEFI=true
fi

## Normalize PACKAGES
mapfile -t _pkgs < <( tr ', ' '\n' <<< "${PACKAGES}" | LC_ALL=C sort -u | awk 'NF' )
printf -v PACKAGES '%s, ' "${_pkgs[@]}"
PACKAGES="${PACKAGES%, }"
unset _pkgs

## Prepare build artifact names
##   Allowing ${VERSION,,} to be uppercase for weekly image builds
if [ "${VARIANT}" = "rootfs" ]; then
  ROOTFS="rootfs-${VERSION}-${ARCH,,}"
elif [ -n "${ROOTFS}" ]; then
  ROOTFS="${ROOTFS%.tar.*}"
fi

## Filename structure for final file
##   Allowing ${VERSION,,} to be uppercase for weekly image builds
if [ "${VARIANT}" = "rootfs" ]; then
  OUT_FILENAME="${ROOTFS}.tar.gz"
else
  OUT_FILENAME="kali-linux-${VERSION}-${VARIANT,,}-${ARCH,,}"
fi

## Validate options against the supported lists (both rootfs & image)
## Method #1
#echo "${SUPPORTED_ARCHITECTURES}" | grep -qw "${ARCH}"    \
#  || fail "Unsupported architecture: ${ARCH} (must be one of: ${SUPPORTED_ARCHITECTURES})"
## Method #2
#echo "${SUPPORTED_ARCHITECTURES}" | grep -qw "${ARCH}" \
#  || fail_invalid -a "${ARCH}" "must be one of: ${SUPPORTED_ARCHITECTURES}"
## Method #3
in_list "${ARCH}" "${SUPPORTED_ARCHITECTURES}" \
  || fail_invalid -a "${ARCH}"

in_list "${SWAP}" "${SUPPORTED_SWAP}" \
  || fail_invalid -S "${SWAP}"

in_list "${VARIANT}" "${SUPPORTED_VARIANTS}" \
  || fail_invalid -v "${VARIANT}"

## Validate size and add the "GB" suffix
SIZE="$( parse_size "${SIZE}" GB )" \
  || fail_invalid -s "${SIZE}" "must be a number, optionally followed by K/M/G/T (+ optional B)"

## Host OS checks
check_os

## Attempt to detect well-known http caching proxies on localhost
##   ...only if user didn't override --mirror or if http_proxy environment variable is set
##   - [ -v http_proxy ]                  - isn't always supported (bash >= 4.2, ~2011?)
##   - [ -z ${http_proxy:-} ]             - doesn't behave if "$ http_proxy= ./build.sh" (will try detect, rather than empty the value)
##   - [ $( env | grep '^http_proxy=' ) ] - looks messy
if [ "${BUILD_MIRROR%/}" = "${DEFAULT_BUILD_MIRROR%/}" ] && [ ! -v http_proxy ]; then
  ## Use a proxy to speed up, if available
  DETECTED_CACHING_PROXY="$( detect_apt_caching_proxy )"
  if [ -n "${DETECTED_CACHING_PROXY}" ]; then
    read -r _port _proxy <<< "${DETECTED_CACHING_PROXY}"
    debug "Detected apt caching proxy: $( b "${_proxy}" ) on port $( b "${_port}" )"
    ## Inside QEMU VM
    export http_proxy="http://10.0.2.2:${_port}"
    unset _port _proxy
  fi
fi

## No need to be root, but the message doesn't make much sense in containers
if [ "$( id -u )" -eq 0 ] && \
   [ -z "$( detect_container )" ]; then
  PROMPT="#"
  warn "This script does not require root privileges"
  warn "Please consider running it as a non-root user"
  echo ""
fi

# - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -

#
## Overview
#

_cross_build=""
is_cross_build && _cross_build=", so $( b "cross-building ${ARCH} ${PLATFORM}" )"

_env=$( detect_container )
if [ -n "${_env}" ]; then
  _env="container ($( b "${_env}" ))"
elif command -v systemd-detect-virt >/dev/null 2>&1; then
  _virt=$( systemd-detect-virt 2>/dev/null || true )   # prints "none" and exits 1 when not virtualised
  [ "${_virt}" = "none" ] && _virt="bare metal"
  _env="host ($( b "${_virt}" ))"
else
  _env="host"
fi

{
if [ "${VARIANT}" = "rootfs" ]; then
  ## ${ROOTFS} is the output name here, not an input, so it cannot gate this
  point "Building a Kali Linux $( b "${PROJECT} rootfs" ) for $( b "${ARCH}" ) architecture"
elif [ -n "${ROOTFS}" ]; then
  point "Building a Kali Linux $( b "${VARIANT} ${PROJECT} ${PLATFORM}" ) based on $( b "${ROOTFS}" )"
else
  point "Building a Kali Linux $( b "${VARIANT} ${PROJECT} ${PLATFORM}" ) for $( b "${ARCH}" ) architecture"
fi
echo "# System:"
point "Build environment is $( b "${_env}" )"
point "Host architecture is $( b "${HOST_ARCH}" )${_cross_build}"

echo "# Build:"
point "Branch              : $( b "${BRANCH}" )"
point "Build mirror        : $( b "${BUILD_MIRROR}" )"
point "Format              : $( b "${FORMAT}" )"
point "Keep temporary files: $( b "${KEEP}" )"
point "Output              : $( b "${OUT_DIR}/${OUT_FILENAME}*" )"   # ZIP may alter the file extension
point "Variant             : $( b "${VARIANT}" )"
point "Version             : $( b "${VERSION}" )"
point "Zip artifacts       : $( b "${ZIP}" )"

echo "# ${PROJECT}:"
point "Additional packages :${PACKAGES:+ $( b "${PACKAGES}" )}"
point "Desktop environment : $( b "${DESKTOP}" )"
point "Disk size           : $( b "${SIZE}" )"
point "Hostname            : $( b "${KALI_HOSTNAME}" )"
point "Keyboard            : $( b "${KEYBOARD}" )"
point "Locale              : $( b "${LOCALE}" )"
point "Swap                : $( b "${SWAP}" )"
point "Timezone            : $( b "${TIMEZONE}" )"
point "Toolset             : $( b "${TOOLSET}" )"
point "UEFI                : $( b "${UEFI:-false}" )"
point "Username & password : $( b "${USERNAME}:${PASSWORD}" )"

echo "# VM build resources:"
point "Memory              : $( b "${MEMORY}" )"
point "Scratch size        : $( b "${SCRATCHSIZE}" )"

echo "# Proxy configuration:"
if [ -n "${DETECTED_CACHING_PROXY}" ]; then
  read -r _port _proxy <<< "${DETECTED_CACHING_PROXY}"
  point "Detected caching proxy $( b "${_proxy}" ) on port $( b "${_port}" )"
elif [ -n "${http_proxy:-}" ]; then
  point "Using proxy via environment variable: $( b "http_proxy=${http_proxy}" )"
elif [ "${DEFAULT_BUILD_MIRROR%/}" != "${BUILD_MIRROR%/}" ]; then
  point "$( b "Skipping detecting" ) apt caching proxy (custom build-mirror)"
else
  point "$( b "No apt caching proxy" ) detected"
fi
} | kali_message "Kali ${PROJECT} ${PLATFORM}"
unset _cross_build _env _virt _port _proxy

# - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -

#
## Build
#

## Prepare output directory
vrun mkdir -pv "${OUT_DIR}/"
vrun rm -fv "${OUT_DIR}/.artifacts"

## Capture all output, stdout & stderror, from here on out into a file
exec &> >( tee -a "${OUT_DIR}/${OUT_FILENAME}.log" )

## Do magic
create_image "${@}"

## Compress
##   ...N/A - happens inside the build-script

## ${KEEP} ...skipping

## Checksum
( cd "${OUT_DIR}" \
  && find . -maxdepth 1 -type f -name "${OUT_FILENAME}*" ! -name '*.log' ! -name '*.sha512sum' -print0 \
    | while IFS= read -r -d '' _f; do
        _f="${_f#./}"
        vrun sha512sum "${_f}" | tee "${_f}.sha512sum"
      done )
  #&& vrun sha512sum "${OUT_FILENAME}" | tee "${OUT_FILENAME}.sha512sum" )

# - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -

#
## Finish
#

cat << EOF
..............
            ..,;:ccc,.
          ......''';lxO.
.....''''..........,:ld;
           .';;;:::;,,.x,
      ..'''.            0Xxoc:,.  ...
  ....                ,ONkc;,;cokOdc',.
 .                   OMo           ':$( b dd )o.
                    dMc               :OO;
                    0M.                 .:o.
                    ;Wd
                     ;XO,
                       ,d0Odlc;,..
                           ..',;:cdOOd::,.
                                    .:d;.':;.
                                       'd,  .'
                                         ;l   ..
                                          .o
                                            c
                                            .'
                                             .
Successful build! The following build artifacts were produced:
EOF
## Alt: stat  "${OUT_DIR}/${OUT_FILENAME}*"
##      ls -h "${OUT_DIR}/${OUT_FILENAME}"* | sed "s_^${PWD}/__; s_^_* _"
find "${OUT_DIR}/" -maxdepth 1 -type f -name "${OUT_FILENAME}*" \
  | while IFS= read -r _f; do echo "* ${_f#"${PWD}/"}"; done \
  | sort
