#!/usr/bin/env bash
# Dev environment setup: run directly on Raspberry Pi OS Lite 64-bit (trixie) or a Debian/Ubuntu x64 PC, not over ssh.
#
#   ./scripts/setup-dev.sh [--skip-build] [--skip-sdk] [--sdk-arch host|x86_64|arm64|all] [--slint-version X.Y.Z]
#     │
#     ├─ [1/7] check the environment: Debian family, not root, sudo available
#     ├─ [2/7] apt install: toolchain, libraries for the frontend (Slint linuxkms) and the backend
#     ├─ [3/7] Slint C++ SDK: download the prebuilt x86_64 and/or arm64 SDK and unpack it
#     ├─ [4/7] groups and directories: riserbot group, /etc/riserbot, /run/riserbot
#     ├─ [5/7] get the source: riserbot-frontend, riserbot-backend (with submodules)
#     ├─ [6/7] build the backend riserbotd
#     └─ [7/7] build riserbot-frontend against the host SDK, print the next steps
#
# Options:
#   --sdk-arch   which SDK to download (default: host). "all" fetches both x86_64 and arm64,
#                e.g. an x64 PC that also needs the arm64 SDK for cross-compiling to the Pi.
#   --skip-sdk   do not download an SDK (CMake then builds Slint from source, which needs Rust).
#   --skip-build do not build riserbotd and riserbot-frontend.
#
# Safe to re-run: installed packages, SDKs, repos and directories are skipped.
# Environment variables (all optional): RISERBOT_WORKSPACE, RISERBOT_FRONTEND_DIR, RISERBOT_BACKEND_DIR,
#   RISERBOT_FRONTEND_URL, RISERBOT_BACKEND_URL, RISERBOT_BUILD_SUBDIR,
#   RISERBOT_SDK_DIR (default ~/.local/share/riserbot/slint-sdk), RISERBOT_SLINT_VERSION (default 1.18.1).
# Not included: the display overlay (/boot/firmware/config.txt; it depends on the board, see the architecture docs on the riserbot-doc site).

source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

SKIP_BUILD=0
SKIP_SDK=0
SDK_ARCH=host
SLINT_VERSION="${RISERBOT_SLINT_VERSION:-1.18.1}"
SDK_ROOT="${RISERBOT_SDK_DIR:-$HOME/.local/share/riserbot/slint-sdk}"

while [ $# -gt 0 ]; do
  case "$1" in
    --skip-build) SKIP_BUILD=1 ;;
    --skip-sdk) SKIP_SDK=1 ;;
    --sdk-arch) shift; [ $# -gt 0 ] || die "--sdk-arch needs a value"; SDK_ARCH="$1" ;;
    --slint-version) shift; [ $# -gt 0 ] || die "--slint-version needs a value"; SLINT_VERSION="$1" ;;
    -h|--help) sed -n '2,25p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
  shift
done

# Normalize a machine name to the suffix used by the Slint release assets.
norm_arch() { # <uname -m or user value>
  case "$1" in
    x86_64|amd64|x64) echo x86_64 ;;
    aarch64|arm64) echo arm64 ;;
    *) return 1 ;;
  esac
}

HOST_ARCH="$(norm_arch "$(uname -m)")" || HOST_ARCH=""
case "$SDK_ARCH" in
  host) SDK_ARCHS=("${HOST_ARCH:-}") ;;
  all) SDK_ARCHS=(x86_64 arm64) ;;
  *) a="$(norm_arch "$SDK_ARCH")" || die "unknown --sdk-arch '$SDK_ARCH' (use host, x86_64, arm64 or all)"; SDK_ARCHS=("$a") ;;
esac

# Where the SDK of an architecture is unpacked: <root>/<version>/<arch>
sdk_dir() { echo "$SDK_ROOT/$SLINT_VERSION/$1"; }

# Download and unpack the prebuilt Slint C++ SDK for one architecture.
install_sdk() { # <x86_64|arm64>
  local arch="$1" dir tmp url top
  dir="$(sdk_dir "$arch")"
  if [ -f "$dir/.installed" ]; then say "Slint $SLINT_VERSION $arch SDK already installed: $dir"; return 0; fi
  url="https://github.com/slint-ui/slint/releases/download/v$SLINT_VERSION/Slint-cpp-$SLINT_VERSION-Linux-$arch.tar.gz"
  tmp="$(mktemp -d)"
  say "downloading $url"
  curl -fL --retry 3 --progress-bar -o "$tmp/sdk.tar.gz" "$url" || { rm -rf "$tmp"; die "download failed: $url"; }
  rm -rf "$dir"; mkdir -p "$dir"
  # The archive may or may not have one wrapper directory; strip it only if it is not lib/include/bin/share.
  top="$(tar -tzf "$tmp/sdk.tar.gz" | sed 's#^\./##' | cut -d/ -f1 | grep -v '^$' | sort -u)"
  if [ "$(echo "$top" | wc -l)" -eq 1 ] && ! echo "$top" | grep -qxE 'lib|lib64|include|bin|share'; then
    tar -xzf "$tmp/sdk.tar.gz" -C "$dir" --strip-components=1
  else
    tar -xzf "$tmp/sdk.tar.gz" -C "$dir"
  fi
  rm -rf "$tmp"
  find "$dir" -name 'SlintConfig.cmake' | grep -q . || die "unpacked SDK in $dir has no SlintConfig.cmake; the archive layout changed?"
  touch "$dir/.installed"
  say "installed Slint $SLINT_VERSION $arch SDK: $dir"
}

# Packages are the same for both architectures; Slint itself comes from the SDK (or is built from source).
PACKAGES=(
  build-essential cmake ninja-build pkg-config git curl ca-certificates
  rsync gdbserver socat avahi-daemon network-manager fonts-noto-cjk
  libinput-dev libudev-dev libxkbcommon-dev libdrm-dev libgbm-dev
  libegl1-mesa-dev libgles2-mesa-dev libfontconfig1-dev libseat-dev
)

build_one() { # <name> <repo dir> [extra cmake args...]
  local name="$1" dir="$2" bdir="$2/$BUILD_SUBDIR"; shift 2
  say "configuring $name -> $bdir"
  cmake -S "$dir" -B "$bdir" -G Ninja -DCMAKE_BUILD_TYPE=Debug "$@"
  say "building $name (this can take several minutes on a Pi)"
  cmake --build "$bdir"
}

step_begin 7

step "Checking the environment"
[ "$(id -u)" -ne 0 ] || die "do not run as root; the script calls sudo when needed."
command -v apt-get >/dev/null || die "apt-get not found; a Debian-family system (Raspberry Pi OS, Debian, Ubuntu) is required."
command -v sudo >/dev/null || die "sudo not found."
say "user: $USER, arch: $(uname -m)"
[ "$(uname -m)" = "aarch64" ] || warn "not aarch64; the Pi-specific parts (linuxkms, /sys/class/backlight) will not work here."
[ -r /etc/os-release ] && . /etc/os-release && say "os: ${PRETTY_NAME:-unknown}"
[ "${VERSION_CODENAME:-}" = "trixie" ] || warn "expected Debian trixie, found '${VERSION_CODENAME:-unknown}'."
if [ "$SKIP_SDK" -eq 0 ] && [ "${SDK_ARCHS[0]}" = "" ]; then
  die "host architecture '$(uname -m)' has no prebuilt Slint SDK; use --skip-sdk (builds Slint from source) or --sdk-arch."
fi

step "Installing packages with apt (sudo password may be asked)"
sudo apt-get update
sudo apt-get install -y "${PACKAGES[@]}"

step "Installing the Slint C++ SDK $SLINT_VERSION into $SDK_ROOT"
if [ "$SKIP_SDK" -eq 1 ]; then
  say "skipped by --skip-sdk (CMake will build Slint from source; this needs Rust)"
else
  for a in "${SDK_ARCHS[@]}"; do install_sdk "$a"; done
fi

step "Creating the riserbot group and directories"
getent group riserbot >/dev/null || { say "creating group riserbot"; sudo groupadd --system riserbot; }
for g in riserbot video render input; do
  if getent group "$g" >/dev/null && ! id -nG "$USER" | tr ' ' '\n' | grep -qx "$g"; then
    say "adding $USER to group $g"
    sudo usermod -aG "$g" "$USER"
    GROUPS_CHANGED=1
  fi
done
sudo install -d -o "$USER" -g riserbot -m 0750 /etc/riserbot
echo 'd /run/riserbot 0770 '"$USER"' riserbot -' | sudo tee /etc/tmpfiles.d/riserbot.conf >/dev/null
sudo systemd-tmpfiles --create /etc/tmpfiles.d/riserbot.conf
say "/etc/riserbot and /run/riserbot are ready"

step "Getting the source code into $RISERBOT_WORKSPACE"
get_repo() { # <name> <dir> <url>
  if [ -d "$2/.git" ] || [ -f "$2/.git" ]; then
    say "$1 already exists, updating submodules"
    git -C "$2" submodule update --init --recursive
  else
    say "cloning $1"
    git clone --recursive "$3" "$2"
  fi
}
get_repo riserbot-backend  "$BACKEND_DIR"  "$BACKEND_URL"
get_repo riserbot-frontend "$FRONTEND_DIR" "$FRONTEND_URL"

# The frontend is built against the SDK of the host architecture.
FRONTEND_CMAKE_ARGS=()
if [ "$SKIP_SDK" -eq 0 ] && [ -n "$HOST_ARCH" ] && [ -f "$(sdk_dir "$HOST_ARCH")/.installed" ]; then
  FRONTEND_CMAKE_ARGS=("-DCMAKE_PREFIX_PATH=$(sdk_dir "$HOST_ARCH")")
fi

if [ "$SKIP_BUILD" -eq 1 ]; then
  step "Building riserbotd (skipped by --skip-build)"
  step "Building riserbot-frontend (skipped by --skip-build)"
else
  step "Building riserbotd"
  build_one riserbotd "$BACKEND_DIR"
  step "Building riserbot-frontend"
  build_one riserbot-frontend "$FRONTEND_DIR" "${FRONTEND_CMAKE_ARGS[@]}"
fi

echo
echo "Done."
if [ "$SKIP_SDK" -eq 0 ]; then
  for a in "${SDK_ARCHS[@]}"; do echo "Slint SDK ($a): -DCMAKE_PREFIX_PATH=$(sdk_dir "$a")"; done
fi
[ -z "${GROUPS_CHANGED:-}" ] || echo "Group membership changed: log out and back in (or reboot) before starting the UI."
echo "Next:  ./scripts/start-pi.sh      # start riserbotd and riserbot-frontend"
echo "       ./scripts/stop-pi.sh       # stop them"
