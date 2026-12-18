#!/usr/bin/env bash
# Stop riserbot-frontend and riserbotd started by start-pi.sh (only processes recorded in the pid files).
#
#   ./scripts/stop-pi.sh [all|backend|frontend]
#     │
#     ├─ [1/2] stop the frontend: SIGTERM, wait up to 5 s, SIGKILL only if still alive
#     └─ [2/2] stop the backend: same, then remove a leftover frontend.sock
#
# The frontend goes first so it does not keep reconnecting after the backend is gone.

source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

WHAT="${1:-all}"
case "$WHAT" in all|backend|frontend) ;; -h|--help) sed -n '2,9p' "${BASH_SOURCE[0]}"; exit 0 ;;
  *) die "usage: stop-pi.sh [all|backend|frontend]" ;; esac

stop_one() { # <name>
  local name="$1" pid
  if ! pid="$(running_pid "$name")"; then say "$name is not running"; return 0; fi
  say "stopping $name (pid $pid)"
  kill -TERM "$pid" 2>/dev/null || true
  for _ in $(seq 1 10); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
  if kill -0 "$pid" 2>/dev/null; then
    warn "$name did not exit in 5 s, sending SIGKILL"
    kill -KILL "$pid" 2>/dev/null || true
  fi
  rm -f "$(pid_file "$name")"
  say "$name stopped"
}

step_begin 2

step "Stopping riserbot-frontend"
if [ "$WHAT" != backend ]; then stop_one riserbot-frontend; else say "skipped"; fi

step "Stopping riserbotd"
if [ "$WHAT" != frontend ]; then
  stop_one riserbotd
  [ ! -S "$SOCK_PATH" ] || { say "removing stale $SOCK_PATH"; rm -f "$SOCK_PATH"; }
else
  say "skipped"
fi

echo
echo "Stopped."
