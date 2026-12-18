#!/usr/bin/env bash
# 停止 start-pi.sh 啟動的 riserbot-frontend 與 riserbotd（只動 pid 檔記錄的行程）。
#
#   ./scripts/stop-pi.sh [all|backend|frontend]
#     │
#     ├─ [1/2] 先停前端：SIGTERM，最多等 5 秒，還活著才 SIGKILL
#     └─ [2/2] 再停後端：同上，並清掉殘留的 frontend.sock
#
# 順序是前端先、後端後，避免前端在後端消失後不斷重連。

source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

WHAT="${1:-all}"
case "$WHAT" in all|backend|frontend) ;; -h|--help) sed -n '2,9p' "${BASH_SOURCE[0]}"; exit 0 ;;
  *) die "usage: stop-pi.sh [all|backend|frontend]" ;; esac

stop_one() { # <名稱>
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
