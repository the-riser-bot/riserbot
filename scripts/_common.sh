#!/usr/bin/env bash
# Shared helpers: sourced by setup-dev.sh, start-pi.sh and stop-pi.sh; not run on its own.
#
#   source _common.sh
#     │
#     ├─ resolve paths: workspace, frontend/backend repos, state dir (all overridable by env vars)
#     ├─ say / step / warn / die: progress output (==> [n/N] ...)
#     └─ pid file helpers: read, and check the process is still the one we started

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"

# By default the frontend and backend repos sit next to this one: <workspace>/riserbot, riserbot-frontend, riserbot-backend
RISERBOT_WORKSPACE="${RISERBOT_WORKSPACE:-$(dirname "$REPO_DIR")}"
FRONTEND_DIR="${RISERBOT_FRONTEND_DIR:-$RISERBOT_WORKSPACE/riserbot-frontend}"
BACKEND_DIR="${RISERBOT_BACKEND_DIR:-$RISERBOT_WORKSPACE/riserbot-backend}"
FRONTEND_URL="${RISERBOT_FRONTEND_URL:-https://github.com/the-riser-bot/riserbot-frontend.git}"
BACKEND_URL="${RISERBOT_BACKEND_URL:-https://github.com/the-riser-bot/riserbot-backend.git}"

# Build output goes to build/dev inside each repo
BUILD_SUBDIR="${RISERBOT_BUILD_SUBDIR:-build/dev}"

# Runtime state: pid files and logs
STATE_DIR="${RISERBOT_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/riserbot}"
SOCK_PATH="${RISERBOT_SOCK:-/run/riserbot/frontend.sock}"

STEP_TOTAL=0
STEP_NOW=0

say()  { printf '    %s\n' "$*"; }
warn() { printf '    WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# step_begin <total>: each later step prints ==> [n/N]
step_begin() { STEP_TOTAL="$1"; STEP_NOW=0; }
step()       { STEP_NOW=$((STEP_NOW + 1)); printf '==> [%d/%d] %s\n' "$STEP_NOW" "$STEP_TOTAL" "$*"; }

need_cmd() { command -v "$1" >/dev/null 2>&1 || die "'$1' not found. Run scripts/setup-dev.sh first."; }

# Find an executable in a build dir (CMake output paths differ per project, so search)
find_binary() { # <build dir> <name>
  { find "$1" -type f -name "$2" -perm -u+x 2>/dev/null || true; } | head -n 1
}

pid_file() { echo "$STATE_DIR/$1.pid"; }
log_file() { echo "$STATE_DIR/$1.log"; }

# The pid exists and its command line contains <name> (avoids killing an unrelated process that reused the pid)
pid_is_ours() { # <pid> <name>
  [ -r "/proc/$1/cmdline" ] && tr '\0' ' ' < "/proc/$1/cmdline" | grep -q -- "$2"
}

# Print the pid if <name> is still running; otherwise return 1 and remove the stale pid file
running_pid() { # <name>
  local f pid
  f="$(pid_file "$1")"
  [ -f "$f" ] || return 1
  pid="$(cat "$f")"
  if [ -n "$pid" ] && pid_is_ours "$pid" "$1"; then echo "$pid"; return 0; fi
  rm -f "$f"
  return 1
}
