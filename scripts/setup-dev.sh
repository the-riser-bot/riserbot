#!/usr/bin/env bash
# 開發環境安裝：在 Raspberry Pi OS Lite 64-bit（trixie）上直接執行，不透過 ssh。
#
#   ./scripts/setup-dev.sh [--skip-build]
#     │
#     ├─ [1/6] 檢查環境：Debian 系、非 root、有 sudo
#     ├─ [2/6] apt 安裝：編譯工具、前端（Slint linuxkms）與後端的函式庫
#     ├─ [3/6] 群組與目錄：riserbot 群組、/etc/riserbot、/run/riserbot
#     ├─ [4/6] 取得原始碼：riserbot-frontend、riserbot-backend（含 submodule）
#     ├─ [5/6] 建置後端 riserbotd
#     └─ [6/6] 建置前端 riserbot-frontend，印出下一步
#
# 可重複執行：已安裝的套件、已存在的 repo 與目錄都會略過。
# 環境變數（皆可選）：RISERBOT_WORKSPACE、RISERBOT_FRONTEND_DIR、RISERBOT_BACKEND_DIR、
#   RISERBOT_FRONTEND_URL、RISERBOT_BACKEND_URL、RISERBOT_BUILD_SUBDIR。
# 不含：顯示器 overlay（/boot/firmware/config.txt，依板子而異，見 docs/plan.md §3.1）。

source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

SKIP_BUILD=0
for arg in "$@"; do
  case "$arg" in
    --skip-build) SKIP_BUILD=1 ;;
    -h|--help) sed -n '2,16p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) die "unknown option: $arg" ;;
  esac
done

# 前端的 Slint 取得方式由 riserbot-frontend 的 CMake 決定；這裡只備齊系統函式庫。
PACKAGES=(
  build-essential cmake ninja-build pkg-config git curl ca-certificates
  rsync gdbserver socat avahi-daemon network-manager fonts-noto-cjk
  libinput-dev libudev-dev libxkbcommon-dev libdrm-dev libgbm-dev
  libegl1-mesa-dev libgles2-mesa-dev libfontconfig1-dev libseat-dev
)

build_one() { # <名稱> <repo 目錄>
  local name="$1" dir="$2" bdir="$2/$BUILD_SUBDIR"
  say "configuring $name -> $bdir"
  cmake -S "$dir" -B "$bdir" -G Ninja -DCMAKE_BUILD_TYPE=Debug
  say "building $name (this can take several minutes on a Pi)"
  cmake --build "$bdir"
}

step_begin 6

step "Checking the environment"
[ "$(id -u)" -ne 0 ] || die "do not run as root; the script calls sudo when needed."
command -v apt-get >/dev/null || die "apt-get not found; Raspberry Pi OS (Debian) is required."
command -v sudo >/dev/null || die "sudo not found."
say "user: $USER, arch: $(uname -m)"
[ "$(uname -m)" = "aarch64" ] || warn "not aarch64; the Pi-specific parts (linuxkms, /sys/class/backlight) will not work here."
[ -r /etc/os-release ] && . /etc/os-release && say "os: ${PRETTY_NAME:-unknown}"
[ "${VERSION_CODENAME:-}" = "trixie" ] || warn "expected Debian trixie, found '${VERSION_CODENAME:-unknown}'."

step "Installing packages with apt (sudo password may be asked)"
sudo apt-get update
sudo apt-get install -y "${PACKAGES[@]}"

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
get_repo() { # <名稱> <目錄> <網址>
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

if [ "$SKIP_BUILD" -eq 1 ]; then
  step "Building riserbotd (skipped by --skip-build)"
  step "Building riserbot-frontend (skipped by --skip-build)"
else
  step "Building riserbotd"
  build_one riserbotd "$BACKEND_DIR"
  step "Building riserbot-frontend"
  build_one riserbot-frontend "$FRONTEND_DIR"
fi

echo
echo "Done."
[ -z "${GROUPS_CHANGED:-}" ] || echo "Group membership changed: log out and back in (or reboot) before starting the UI."
echo "Next:  ./scripts/start-pi.sh      # start riserbotd and riserbot-frontend"
echo "       ./scripts/stop-pi.sh       # stop them"
