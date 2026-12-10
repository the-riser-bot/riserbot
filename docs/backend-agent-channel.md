# 後端交接：riserbotd 的桌面端通道（`/ws/agent`）

狀態：**已實作**（2026-12-10，`src/pc.{h,c}`、`ws_agent.{h,c}`、`rest_api.{h,c}`，測試 `test_pc.c`、`test_config.c`、`test_agent.py`）；以下為當初的交接內容，行為以程式與 schema 為準。與交接不同處：同一個埠另提供 `GET／POST /api/config`（M1）

本文可單獨交給後端實作者。桌面端（[riserbot-desktop](https://github.com/the-riser-bot/riserbot-desktop)）已照同一份協定實作，目前只對它自己的假伺服器驗證過。

## 目標

```
Windows: riserbot-desktop ──ws://<host>:8000/ws/agent──> riserbotd ──Unix socket──> riserbot-frontend
```

riserbotd 收下桌面端的狀態，轉成 UI 已經看得懂的 `pc.connection`、`pc.stats`。UI 的解析不用改（`RiserbotClient.cpp`）。

## 先讀

- 協定（唯一依據）：[`agent.schema.json`](https://github.com/the-riser-bot/riserbot-contracts/blob/master/agent.schema.json)
- 推給 UI 的訊息：[`pc.schema.json`](https://github.com/the-riser-bot/riserbot-contracts/blob/master/pc.schema.json)；快照順序見 [`ipc.schema.json`](https://github.com/the-riser-bot/riserbot-contracts/blob/master/ipc.schema.json)
- [plan.md](plan.md) §3.2、[coding-style.md](coding-style.md)、[AGENTS.md](../AGENTS.md)

## 要改的檔案（`riserbot-backend`）

| 檔案 | 內容 |
|---|---|
| `src/pc.{h,c}`（新增） | 檢查 `status`、保存最後一筆、產生 `pc.connection` / `pc.stats` JSON。不碰 socket，可單元測試 |
| `src/ws_agent.{h,c}`（新增） | Mongoose HTTP 監聽、WebSocket 升級、驗證、逾時、單一連線 |
| `src/config.{h,c}` | 新增機密鍵 `agent.token` |
| `src/main.c` | 啟動 ws_agent；UI 快照加入 `pc.*`；更新檔頭流程圖 |
| `CMakeLists.txt`、`tests/` | 加入新檔與測試 |

## 行為

### 監聽
- `http://0.0.0.0:8000`，環境變數 `RISERBOT_AGENT_URL` 可改。只接受 `/ws/agent`，其他路徑回 404。
- 綁定失敗：記錯誤 log，UI 通道照常運作。

### 驗證與連線（細節以 schema 的 `description` 為準）
- 連上後 5 秒內沒有合法 `hello` 就斷線。
- 驗證成功回 `hello.ack {"type":"hello.ack","proto":1,"version":"..."}`。
- `bad_json`（不是 JSON 物件）、`bad_type`（沒有或不認得 `type`）、已驗證後的 `bad_args`：回錯誤、連線保留。schema 是 `additionalProperties:false`，多出欄位視為 `bad_args`。
- 連線進入 `is_draining` / `is_closing` 後，之後的訊息一律忽略：Mongoose 的 `mg_ws_cb` 會把緩衝區內剩下的框繼續交給 handler，否則一個封包可以連猜多個 token，或被拒後的 status 仍被處理。
- 順序：JSON 與 `type` 檢查 → `proto` ≠ 1 回 `proto_mismatch` → `client` 不符或缺欄位回 `bad_args` → token 不符回 `auth_failed`。這三種回完即斷線。
- `agent.token` 是空字串時一律 `auth_failed`，並記一行提示 log。log 不得印出任何 token。
- 單一桌面端：**通過驗證**的新連線才踢掉舊連線；沒通過的連線不影響現有連線。兩台電腦用同一 token 會輪流互踢（配對完成前的已知限制）。
- `agent.token` 經 `config.set` 改變時，中斷目前的桌面端連線，讓它用新 token 重新驗證。
- 未通過 `hello` 就送其他訊息：`not_ready`。已通過後再送 `hello`：忽略。
- 單框超過 4096 bytes：`too_large` 後斷線。也要限制 `c->recv.len`，避免未驗證的對方灌大量資料。
- 超過 5 秒沒有合法 `status`：斷線並視為離線。
- WebSocket ping 由 Mongoose 自動回 pong，不用另外處理（請在整合測試確認）。
- 不合法的 `status`（缺欄位、型別錯、超出範圍、`NaN`）：回 `bad_args`，丟棄，不更新逾時時間。

### 推給 UI
- 驗證通過後**第一筆**合法 `status`：先送 `pc.connection {online:true, waking:false}`，再送 `pc.stats`。之後每筆只送 `pc.stats`。
- `pc.stats` 用解析出來的值重新組字串，**不要原樣轉發**。溫度 null 就輸出 null。
- 離線（斷線或逾時）：先送一筆全 0、溫度 null 的 `pc.stats`，再送 `pc.connection {online:false, waking:false}`。
- 新連線取代舊連線時不要讓 UI 閃一次離線。
- UI 連上時的快照：`pc.connection`，在線時接最後一筆 `pc.stats`。順序放在 `pomodoro.state` 之前（見 ipc schema）。
- 這次不送 `pc.levels`、`pc.macros`、`pc.history`（UI 目前沒有畫面使用 history）。
- UI 送來的 `pc.*` 指令：M2 已實作轉送（見 `pc_ctl.h`）；`pc.wake` 仍回 `bad_type`（M3）。

### 設定 `agent.token`
- 字串，空字串或 8–63 個可列印 ASCII 字元（`!`–`~`，不含空白）；其他值拒絕。預設空字串。機密：快照與 `config.changed` 都不輸出內容。
- `config.c` 的 `print_all` 目前把旗標名寫死成 `weather.apiKeySet`，要改成每個機密鍵輸出 `<鍵>Set`，否則會出現兩個 `weather.apiKeySet`。
- 現在的 `parse` 沒有長度下限，需要為這個鍵加上。
- `config_reset` 保留機密（現有行為）。
- Pi 上設定方式：停服務、編輯 `config.json`、啟動（執行中改檔會被存檔覆蓋）。

## 測試

先注意：
- 既有的 `tests/test_ipc.py` 斷言快照正好是 `hello.ack, config.snapshot, pomodoro.state, sync.done`，加入 `pc.connection` 後要一起改。
- `main.c` 目前把 `send_pomodoro` 直接當 `hooks.snapshot`，需要包一個同時送 pc 與番茄鐘的函式。
- 每個測試都用 `RISERBOT_AGENT_URL` 指到專用的 `127.0.0.1` 埠（`test_ipc.py` 也要），且測試啟動時綁定失敗要視為測試失敗，避免打到開發中正在跑的 riserbotd。

單元測試（`ctest`）：
- `pc`：合法 / 不合法的 status、null 溫度、離線訊息內容。
- `config`：`agent.token` 長度限制、快照只有 `agent.tokenSet` 與 `weather.apiKeySet`、存檔後重新讀回。

整合測試 `tests/test_agent.py`（只用 Python 標準庫，仿 `test_ipc.py`）：
1. 錯 token、空設定 token → `auth_failed` 且斷線
2. `proto` 錯、5 秒沒 hello、超大框
3. 正確流程：UI socket 收到 `pc.connection` 與 `pc.stats`
4. 停送 status 5 秒 → UI 收到全 0 與 offline
5. 第二個通過驗證的連線取代第一個；錯 token 的連線不影響現有連線
6. UI 重連時快照含 `pc.*`
7. 對連線送 ping 收到 pong

## 與 Windows 桌面端聯調

WSL（先寫入開發用設定檔）：

```bash
cd riserbot-backend
cmake -S . -B build && cmake --build build && ctest --test-dir build
echo '{"agent.token":"dev-token-1234"}' > /tmp/rb.json
RISERBOT_SOCK=/tmp/rb.sock RISERBOT_CONFIG=/tmp/rb.json ./build/riserbotd
```

另一個 WSL 終端啟動 UI：

```bash
cd riserbot-frontend
./scripts/dev.sh --backend socket=/tmp/rb.sock
```

Windows：

```powershell
.\riserbot-desktop\scripts\dev.ps1 --host localhost --token dev-token-1234
```

WSL2 預設會把 Windows 的 `localhost:8000` 轉進 WSL。連不到時改試 `127.0.0.1`，或確認 `.wslconfig` 沒有關掉 `localhostForwarding`。

桌面端是單一實例：測新參數前先從系統匣「結束」舊的那個。

驗收：UI 狀態列 PC 圖示亮起、電腦頁數值每秒更新；關掉桌面端後 UI 顯示離線；重啟 riserbotd 後桌面端自動重連。

## 完成後要更新的文件

- `plan.md`：§3.2 註明監聽埠；§4 註明目前用預先共用 token、配對碼未做；§7「待補 `agent.schema.json`」移除。
- `pc.schema.json`：`pc.stats` 描述中的網速單位定為 MB/s（1048576 bytes），移除 TODO；agent schema「尚未撰寫」的字樣一併移除。
- `history.md`：記錄成果、驗證環境、未驗證項（Pi 實機、跨機器區網、mDNS）。
- `README`（`riserbot-backend`）：`agent.token` 設定方式，「pairing required」改成目前做法。

## 順帶的前端小題（留給貢獻者，不屬於後端）

溫度為 null 時 `RiserbotClient` 會轉成 -1，畫面顯示「-1°C」。改成顯示「--」：

`riserbot-frontend` 的 `qml/components/PcCard.qml`（CPU、GPU 兩處）與 `qml/pages/PcPage.qml`（兩處）

```qml
// 改前
subText: qsTr("%1°C").arg(Pc.cpuTemp)
// 改後（GPU 同理用 Pc.gpuTemp）
subText: Pc.cpuTemp < 0 ? "--" : qsTr("%1°C").arg(Pc.cpuTemp)
```

「--」不需翻譯。檢查：`riserbot-frontend` 的 `scripts/shot.sh`，或聯調時看電腦頁。
