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
# If the scripts were copied elsewhere (e.g. ~/start-pi.sh), the parent of REPO_DIR may be "/" or "/home": then look in $HOME.
if [ -z "${RISERBOT_WORKSPACE:-}" ]; then
  RISERBOT_WORKSPACE="$(dirname "$REPO_DIR")"
  if [ ! -d "$RISERBOT_WORKSPACE/riserbot-backend" ] && [ ! -d "$RISERBOT_WORKSPACE/riserbot-frontend" ] \
     && { [ -d "$HOME/riserbot-backend" ] || [ -d "$HOME/riserbot-frontend" ]; }; then
    RISERBOT_WORKSPACE="$HOME"
  fi
fi
RISERBOT_WORKSPACE="${RISERBOT_WORKSPACE%/}"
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
# <repo dir> <name>: looks in build/dev (setup-dev.sh) first, then build/linux (frontend deploy.sh), build/aarch64,
# and the repo dir itself (riserbot-backend's deploy.sh copies riserbotd to ~/riserbot/). A <name> in ~/riserbot is also accepted.
find_binary() {
  local d
  for d in "$1/$BUILD_SUBDIR" "$1/build/linux" "$1/build/aarch64" "$1" "$HOME/riserbot"; do
    { find "$d" -maxdepth 4 -type f -name "$2" -perm -u+x 2>/dev/null || true; } | head -n 1 | grep . && return 0
  done
  return 0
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

# Stop every running <name> process, whoever started it (e.g. a leftover from deploy.sh --run, which has no pid file and
# still holds the agent port 8000). SIGTERM, wait up to 5 s, SIGKILL only if still alive. Dies if one cannot be killed.
kill_strays() { # <name>
  local name="$1" pids pid
  pids="$(pgrep -x -- "$name" 2>/dev/null || true)"
  [ -n "$pids" ] || return 0
  for pid in $pids; do
    say "found a leftover $name (pid $pid), stopping it"
    kill -TERM "$pid" 2>/dev/null || die "cannot stop $name (pid $pid); owned by another user? try: sudo kill $pid"
  done
  for _ in $(seq 1 10); do pgrep -x -- "$name" >/dev/null 2>&1 || break; sleep 0.5; done
  for pid in $(pgrep -x -- "$name" 2>/dev/null || true); do
    warn "$name (pid $pid) did not exit in 5 s, sending SIGKILL"
    kill -KILL "$pid" 2>/dev/null || die "cannot kill $name (pid $pid); try: sudo kill -9 $pid"
  done
}
