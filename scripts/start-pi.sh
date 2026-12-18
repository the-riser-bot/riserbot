#!/usr/bin/env bash
# 在開發環境（Pi 本機）啟動 riserbotd 與 riserbot-frontend，兩者都放到背景。
#
#   ./scripts/start-pi.sh [all|backend|frontend]
#     │
#     ├─ [1/3] 檢查：二進位檔存在（沒有就提示先跑 setup-dev.sh）、沒有重複啟動
#     ├─ [2/3] 啟動 riserbotd → 等 /run/riserbot/frontend.sock 出現（最多 10 秒）
#     └─ [3/3] 啟動 riserbot-frontend（linuxkms 全螢幕）
#
# pid 與 log 放在 $RISERBOT_STATE_DIR（預設 ~/.local/state/riserbot）：
#   riserbotd.pid / riserbotd.log、riserbot-frontend.pid / riserbot-frontend.log
# 環境變數（皆可選）：RISERBOT_FRONTEND_ARGS（預設 "--backend socket"）、
#   RISERBOT_BACKEND_ARGS、RISERBOT_SOCK、RISERBOT_STATE_DIR，路徑變數同 setup-dev.sh。
# 停止請用 ./scripts/stop-pi.sh。

source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

WHAT="${1:-all}"
case "$WHAT" in all|backend|frontend) ;; -h|--help) sed -n '2,12p' "${BASH_SOURCE[0]}"; exit 0 ;;
  *) die "usage: start-pi.sh [all|backend|frontend]" ;; esac

start_one() { # <名稱> <二進位檔> <參數...>
  local name="$1" bin="$2" pid; shift 2
  say "starting $name"
  # setsid：和這個終端機脫鉤，關掉 ssh 視窗也不會被一起結束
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
  [ ! -S "$SOCK_PATH" ] || rm -f "$SOCK_PATH"   # 上次非正常結束留下的 socket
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
