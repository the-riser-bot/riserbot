#!/usr/bin/env bash
# Start riserbotd and riserbot-frontend in the background on the dev machine (the Pi itself).
#
#   ./scripts/start-pi.sh [all|backend|frontend]
#     │
#     ├─ [1/3] check: binaries exist (otherwise run setup-dev.sh first), nothing already running
#     ├─ [2/3] start riserbotd, wait for /run/riserbot/frontend.sock (up to 10 s)
#     └─ [3/3] start riserbot-frontend (linuxkms, full screen)
#
# pid and log files live in $RISERBOT_STATE_DIR (default ~/.local/state/riserbot):
#   riserbotd.pid / riserbotd.log, riserbot-frontend.pid / riserbot-frontend.log
# Environment variables (all optional): RISERBOT_FRONTEND_ARGS (default "--backend socket"),
#   RISERBOT_BACKEND_ARGS, RISERBOT_SOCK, RISERBOT_STATE_DIR; path variables as in setup-dev.sh.
# To stop them use ./scripts/stop-pi.sh.

source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

WHAT="${1:-all}"
case "$WHAT" in all|backend|frontend) ;; -h|--help) sed -n '2,12p' "${BASH_SOURCE[0]}"; exit 0 ;;
  *) die "usage: start-pi.sh [all|backend|frontend]" ;; esac

start_one() { # <name> <binary> <args...>
  local name="$1" bin="$2" pid; shift 2
  say "starting $name"
  # setsid: detach from this terminal so closing the ssh session does not kill it
  local detach=(nohup); command -v setsid >/dev/null && detach=(setsid nohup)
  "${detach[@]}" "$bin" "$@" >"$(log_file "$name")" 2>&1 < /dev/null &
  pid=$!
  echo "$pid" > "$(pid_file "$name")"
  sleep 0.5
  kill -0 "$pid" 2>/dev/null || { tail -n 20 "$(log_file "$name")" >&2 || true; die "$name exited right after start; see $(log_file "$name")"; }
  say "$name running (pid $pid), log: $(log_file "$name")"
}

step_begin 3
mkdir -p "$STATE_DIR"

step "Checking binaries and running processes"
BACKEND_BIN=""; FRONTEND_BIN=""
if [ "$WHAT" != frontend ]; then
  BACKEND_BIN="$(find_binary "$BACKEND_DIR/$BUILD_SUBDIR" riserbotd)"
  [ -n "$BACKEND_BIN" ] || die "riserbotd not built in $BACKEND_DIR/$BUILD_SUBDIR. Run scripts/setup-dev.sh first."
  ! running_pid riserbotd >/dev/null || die "riserbotd is already running (pid $(running_pid riserbotd)). Run scripts/stop-pi.sh first."
fi
if [ "$WHAT" != backend ]; then
  FRONTEND_BIN="$(find_binary "$FRONTEND_DIR/$BUILD_SUBDIR" riserbot-frontend)"
  [ -n "$FRONTEND_BIN" ] || die "riserbot-frontend not built in $FRONTEND_DIR/$BUILD_SUBDIR. Run scripts/setup-dev.sh first."
  ! running_pid riserbot-frontend >/dev/null || die "riserbot-frontend is already running (pid $(running_pid riserbot-frontend)). Run scripts/stop-pi.sh first."
fi
say "ok"

step "Starting riserbotd"
if [ -n "$BACKEND_BIN" ]; then
  [ ! -S "$SOCK_PATH" ] || rm -f "$SOCK_PATH"   # socket left by an unclean exit
  # shellcheck disable=SC2086
  start_one riserbotd "$BACKEND_BIN" ${RISERBOT_BACKEND_ARGS:-}
  for _ in $(seq 1 20); do [ -S "$SOCK_PATH" ] && break; sleep 0.5; done
  [ -S "$SOCK_PATH" ] || warn "$SOCK_PATH did not appear within 10 s; check $(log_file riserbotd)"
else
  say "skipped"
fi

step "Starting riserbot-frontend"
if [ -n "$FRONTEND_BIN" ]; then
  [ -S "$SOCK_PATH" ] || warn "riserbotd socket not found; the UI will keep retrying to connect."
  export SLINT_BACKEND="${SLINT_BACKEND:-linuxkms}"
  # shellcheck disable=SC2086
  start_one riserbot-frontend "$FRONTEND_BIN" ${RISERBOT_FRONTEND_ARGS:---backend socket}
else
  say "skipped"
fi

echo
echo "Started. Logs:  tail -f $STATE_DIR/*.log      Stop:  ./scripts/stop-pi.sh"
