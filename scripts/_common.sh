#!/usr/bin/env bash
# 共用函式：被 setup-dev.sh、start-pi.sh、stop-pi.sh 以 source 載入，不單獨執行。
#
#   source _common.sh
#     │
#     ├─ 決定路徑：工作區、前後端 repo、狀態目錄（皆可用環境變數覆蓋）
#     ├─ say / step / warn / die：英文進度輸出（==> [n/N] ...）
#     └─ pid 檔工具：讀、判斷是否仍是自己啟動的行程

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"

# 前後端 repo 預設與本 repo 並排：<工作區>/riserbot、riserbot-frontend、riserbot-backend
RISERBOT_WORKSPACE="${RISERBOT_WORKSPACE:-$(dirname "$REPO_DIR")}"
FRONTEND_DIR="${RISERBOT_FRONTEND_DIR:-$RISERBOT_WORKSPACE/riserbot-frontend}"
BACKEND_DIR="${RISERBOT_BACKEND_DIR:-$RISERBOT_WORKSPACE/riserbot-backend}"
FRONTEND_URL="${RISERBOT_FRONTEND_URL:-https://github.com/the-riser-bot/riserbot-frontend.git}"
BACKEND_URL="${RISERBOT_BACKEND_URL:-https://github.com/the-riser-bot/riserbot-backend.git}"

# 建置輸出放在各 repo 的 build/dev
BUILD_SUBDIR="${RISERBOT_BUILD_SUBDIR:-build/dev}"

# 執行狀態：pid 與 log
STATE_DIR="${RISERBOT_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/riserbot}"
SOCK_PATH="${RISERBOT_SOCK:-/run/riserbot/frontend.sock}"

STEP_TOTAL=0
STEP_NOW=0

say()  { printf '    %s\n' "$*"; }
warn() { printf '    WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# step_begin <總步數>：之後每次 step 會印 ==> [n/N]
step_begin() { STEP_TOTAL="$1"; STEP_NOW=0; }
step()       { STEP_NOW=$((STEP_NOW + 1)); printf '==> [%d/%d] %s\n' "$STEP_NOW" "$STEP_TOTAL" "$*"; }

need_cmd() { command -v "$1" >/dev/null 2>&1 || die "'$1' not found. Run scripts/setup-dev.sh first."; }

# 在建置目錄找可執行檔（不同專案的 CMake 輸出位置不同，所以用搜尋）
find_binary() { # <建置目錄> <名稱>
  { find "$1" -type f -name "$2" -perm -u+x 2>/dev/null || true; } | head -n 1
}

pid_file() { echo "$STATE_DIR/$1.pid"; }
log_file() { echo "$STATE_DIR/$1.log"; }

# 該 pid 存在，且命令列含 <名稱>（避免 pid 被別的行程重用時誤殺）
pid_is_ours() { # <pid> <名稱>
  [ -r "/proc/$1/cmdline" ] && tr '\0' ' ' < "/proc/$1/cmdline" | grep -q -- "$2"
}

# 印出 <名稱> 仍在執行的 pid；沒有則回傳 1，並清掉過期的 pid 檔
running_pid() { # <名稱>
  local f pid
  f="$(pid_file "$1")"
  [ -f "$f" ] || return 1
  pid="$(cat "$f")"
  if [ -n "$pid" ] && pid_is_ours "$pid" "$1"; then echo "$pid"; return 0; fi
  rm -f "$f"
  return 1
}
