# riserbotd M1 後端 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

> **狀態（2026-11-25）：** Task 0–7 已完成並 commit（`4fd6542`）；Task 8（在 PC 上完整跑一遍）已於 2026-11-25 重跑並通過；Task 9（Pi 實機）留給 contributor。本文件是事後整理，記錄範圍、決策、驗證結果與剩餘工作。

**Goal:** 實作 `device/backend/` 的 riserbotd 的 M1 部分：UI 經本機 Unix socket + NDJSON 與後端雙向溝通（含快照與重連），config 可讀寫並持久化，番茄鐘狀態機在後端運作。

**Architecture:** C11 單執行緒，Mongoose 7.24 的 event loop。UI 通道不經 Mongoose 的 HTTP 監聽，而是自建 AF_UNIX listening fd，用 `mg_wrapfd` 併入 event loop。邏輯分三層：純邏輯（`pomodoro`，無 I/O、無時鐘）、狀態存取（`config`，型別化、驗證、原子寫檔）、傳輸（`ipc_frontend`，框架、握手、分派）。`main.c` 只負責接線：環境變數、番茄鐘計時、訊號處理。

**Tech Stack:** C11、Mongoose 7.24（vendored，GPL-2.0-only 選項）、CMake + Ninja、Python 3（整合測試）。

**Spec:** 無獨立設計文件；規格即 `docs/plan.md` §2、§3.2、F4、F7、§6 M1 與 `02_Software_Riserbot/shared/contracts/ipc.schema.json`、`pomodoro.schema.json`（本計畫的範圍與取捨來自 contributor 確認的「建議範圍」，見 Task 0）。

**路徑簡寫：** `BE` = `02_Software_Riserbot/device/backend`。指令預設在 `BE`（bash）；建置目錄放 scratchpad 或 `BE/build/`（已在 `.gitignore`）。

## Global Constraints

- **只做後端。** UI 端的 `RiserbotClient`、`system.backend` 的值改成 socket 路徑，由另一位 agent 負責（見 `2026-11-24-riserbot-client.md`），本計畫不碰 `device/frontend/`。
- 協定只依 `shared/contracts/` 實作；要改協定先改 schema 或 plan.md。本計畫發現的落差（`config.locale_changed`）已先改 plan.md，見 Task 7。
- 狀態一律送碼與數值，後端不產生顯示文字。
- 設定與密鑰在 `config.json`（預設 `/etc/riserbot/config.json`，權限 0600），不進程式碼或 commit。
- 單執行緒：不得引入第二個執行緒或獨立 epoll（plan.md §3.2 的備案已確認不需要）。
- 新增函式庫要先確認授權：Mongoose 為 GPL-2.0-only 或商用，散布前要再確認。
- 只做 M1 範圍。天氣、日曆、WoL、模組、`/ws/agent`、REST、`network.status`、`pc.*` 不做。
- 一項完成一個 commit，commit 訊息結尾加執行環境提供的 attribution 行。
- 驗證環境要照實記：目前只有 PC（WSL，x86-64 Linux），Pi 實機未驗證。

## 與 plan.md / schema 的差異（已決定）

- plan.md 與 F7 序列圖寫「廣播 `config.locale_changed` 給 UI」，但 `ipc.schema.json` 沒有這個訊息。決定：UI 以 `config.changed`（含 `locale`）得知，桌面端的 `config.locale_changed` 等 `agent.schema.json`。plan.md 已改。
- 快照順序在 schema 列了 `network.status`、`pc.*`、`weather.*` 等；本計畫只送 `hello.ack`、`config.snapshot`、`pomodoro.state`、`sync.done`。**UI 的 `RiserbotClient` 不能等其他訊息才算同步完成。**
- `system.backend` 在後端是一般字串（預設改為 `/run/riserbot/frontend.sock`），UI 仍會送 `config.set` 帶這個 key，所以後端要接受它，否則整批被拒。
- 番茄鐘 `autoNext=false` 的行為 schema 沒定義。決定：下一階段以 `paused`（記住原階段）等待 `pomodoro.resume`；長休息結束一律回 `idle`、`round` 回 1。

## Review Focus

1. **`mg_wrapfd` 包 listening fd 是否可靠**：accept、讀寫、關閉都要走 Mongoose。→ Task 1 spike、Task 6 整合測試（含新連線取代舊連線）。
2. **config 驗證的原子性與密鑰**：一批 `config.set` 中有一項不合法，整批都不得生效；`weather.apiKey` 不得出現在 `config.snapshot` / `config.changed`。→ Task 3、`test_config.c`、`test_ipc.py`。
3. **64 KiB 行長限制**：超長行與「還沒收到換行但已超長」兩種情況都要處理，且回 `too_large` 後關閉。→ Task 4、`test_ipc.py`。
4. **番茄鐘計時漂移**：計時器遲到不得讓倒數變慢。→ Task 5：以 `mg_millis()` 累計整秒，不是每次 tick 固定減 1。
5. **記憶體與未定義行為**：C 程式、手動 JSON 處理。→ Task 6：ASan + UBSan 全跑。

---

### Task 0: 現況調查與範圍 ✅

**Files:** 無（只讀）

- [x] 讀 `AGENTS.md`、`docs/plan.md` §2–6、`docs/history.md`、`ipc.schema.json`、`pomodoro.schema.json`、UI 的 `SettingsViewModel::defaults()`。
- [x] 確認 `device/backend/` 只有 `.gitkeep`；工具鏈有 gcc 13、cmake 3.28、ninja。
- [x] 向 contributor 提出建議範圍並取得「照建議範圍做」：M1 後端 = 骨架 + IPC + config + 番茄鐘。
- [x] contributor 補充：前端接線由另一個 agent 負責，後端 agent 不碰前端。

### Task 1: 骨架與 Mongoose spike ✅

**Files:**
- Create: `BE/CMakeLists.txt`
- Create: `BE/third_party/mongoose/mongoose.{c,h}`、`README.md`
- Delete: `BE/.gitkeep`

- [x] 下載 Mongoose 7.24 到 `third_party/mongoose/`，README 記錄版本與授權。
- [x] 確認 `mg_wrapfd`、`mg_json_next`、`mg_timer_add`、`mg_pfn_iobuf` 存在。
- [x] CMake：`mongoose`（`MG_TLS=MG_TLS_NONE`，mbedTLS 等 HTTPS client 再加）→ `rbcore`（`pomodoro.c`、`config.c`）→ `riserbotd`（`main.c`、`ipc_frontend.c`）；三個 CTest。
- [x] 結論：`mg_wrapfd` + `is_listening=1` 可用，accept 與讀寫都走同一個 loop，不需備案。

### Task 2: 番茄鐘狀態機 ✅

**Files:**
- Create: `BE/src/pomodoro.{h,c}`
- Create: `BE/tests/test_pomodoro.c`

**Interfaces:**
- Produces：`pm_cfg {focus_min, short_min, long_min, rounds, auto_next}`、`pomodoro {state, paused_from, remaining, total, round, today}`；`bool pm_start(p, cfg)`、`pm_pause(p)`、`pm_resume(p)`、`pm_stop(p)`、`pm_tick(p, cfg, secs)`（回傳狀態是否改變）；`void pm_init / pm_reset_today`；`const char *pm_state_name(state)`（`idle|focus|paused|short_break|long_break`，與 schema 的 `state` enum 一致）。

- [x] 純邏輯：`pm_start / pause / resume / stop / tick(secs)`、`pm_reset_today`、`pm_state_name`；不呼叫時鐘、不做 I/O。
- [x] 無效指令（例如 idle 時 pause）忽略並回 `false`。
- [x] Focus 結束：未滿 `rounds` 進短休息，滿了進長休息，`today++`；短休息結束進下一輪 Focus；長休息結束回 `idle`。
- [x] `autoNext=false`：進下一階段時為 `paused`。
- [x] `test_pomodoro.c` 涵蓋：idle 時無效指令、暫停不走時間、完整一輪（含長休息）、`autoNext=false`、stop。

### Task 3: config 模組 ✅

**Files:**
- Create: `BE/src/config.{h,c}`
- Create: `BE/tests/test_config.c`

**Interfaces:**
- Produces：`void config_init(path)`、`config_reset()`；`bool config_set(struct mg_str values, char *out, size_t outlen)`（整批驗證，`out` = 被接受的非密鑰項 JSON）；`size_t config_snapshot(char *out, size_t outlen)`（0 = 緩衝不足）；`config_get_int / get_bool / get_str`。
- 欄位表是 UI `SettingsViewModel::defaults()` 的鏡像；新增設定項兩邊都要改。

- [x] 欄位表（key、型別、範圍、列舉、是否密鑰、預設值）與 UI 的 `defaults()` 同名；加 `locale`（`zh_TW|en`）與 `weather.apiKey`（write-only）。
- [x] `config_set`：先全部驗證（型別、範圍、列舉、整數不可有小數、未知 key），全過才套用；成功後回傳「被接受的非密鑰項」的 JSON，供 `config.changed` 使用。
- [x] `config_snapshot`：密鑰以 `weather.apiKeySet` 布林取代。
- [x] 持久化：寫 `config.json.tmp`（0600）→ `fsync` → `rename`；載入時忽略未知或不合法的項目並記 log。
- [x] `config_reset`：回預設但保留密鑰。
- [x] `test_config.c` 涵蓋：預設值、整批原子拒絕、未知 key、列舉外的值、型別錯、非整數、空物件、密鑰不外洩、重載後仍在、reset 保留密鑰。

### Task 4: UI IPC ✅

**Files:**
- Create: `BE/src/ipc_frontend.{h,c}`

**Interfaces:**
- Produces：`ipc_hooks {bool (*command)(const char *type, struct mg_str msg); void (*snapshot)(void);}`；`bool ipc_frontend_listen(mgr, path, hooks)`；`void ipc_frontend_send(const char *json)`；`void ipc_frontend_close(void)`。
- Consumes：`config_*`、Mongoose（`mg_wrapfd`、`mg_json_*`、`mg_send`）。連線狀態存在 `c->data[0]`（0 等 hello、1 快照中、2 已同步）。

- [x] 自建 AF_UNIX listening fd（非阻塞、`SOCK_CLOEXEC`），先 `unlink` 舊檔，權限 0660，存在 `riserbot` 群組就 `chown`（PC 上沒有此群組則略過）。
- [x] 框架：逐行解析；單行 > 64 KiB 或累積超過 64 KiB 仍無換行 → `too_large` 並關閉。
- [x] 握手：`hello` 驗 `proto == 1` 與 `client == "riserbot-frontend"` → `hello.ack` → `config.snapshot` → hook 送模組快照 → `sync.done`；`proto` 不符回 `proto_mismatch` 並關閉。
- [x] 未握手的非 `hello` 訊息 → `not_ready`；壞 JSON → `bad_json`；缺 `type` 或未知 `type` → `bad_type`；以上都不斷線（除 `too_large`、`proto_mismatch`）。
- [x] `config.set` → `config.changed`（或 `bad_args`）；`config.reset` → `config.snapshot`；其他交給 hook。
- [x] 新連線取代舊連線；舊連線在讀到資料時也會被關閉。
- [x] `ipc_frontend_send`：只送給已進入快照的 client；沒有 client 就丟棄（plan.md：指令不排隊）。

### Task 5: main 接線 ✅

**Files:**
- Create: `BE/src/main.c`

**Interfaces:**
- Consumes：`pm_*`、`config_get_*`、`ipc_frontend_listen / ipc_frontend_send`。對外只有環境變數 `RISERBOT_SOCK`、`RISERBOT_CONFIG`、`RISERBOT_DEBUG`，沒有命令列參數。

- [x] 環境變數：`RISERBOT_SOCK`（預設 `/run/riserbot/frontend.sock`）、`RISERBOT_CONFIG`（預設 `/etc/riserbot/config.json`）、`RISERBOT_DEBUG`。
- [x] `pomodoro.*` 命令 → 狀態機 → 一律回推 `pomodoro.state`（即使指令無效，讓 UI 取得目前狀態）。
- [x] 200 ms 計時器，以 `mg_millis()` 累計整秒餵給 `pm_tick`；執行中每秒推送，階段改變也推送。
- [x] 本地日期（`tm_yday`）改變時 `pm_reset_today`。
- [x] 每個階段開始時從 config 重讀分鐘數，設定改動對下一階段生效。
- [x] `SIGINT` / `SIGTERM` 結束時關閉 client 與 listener 並刪除 socket 檔；忽略 `SIGPIPE`。

### Task 6: 測試與驗證 ✅

**Files:**
- Create: `BE/tests/test_ipc.py`

**Interfaces:**
- `test_ipc.py <riserbotd 路徑>`：自行建立暫存 socket 與 config、起行程、結束時終止；CTest 以 `$<TARGET_FILE:riserbotd>` 傳入。

- [x] `test_ipc.py` 啟動真的 `riserbotd`（暫存 socket 與 config），涵蓋：握手順序、`not_ready`、`bad_json`、`bad_type`、`config.set` 成功與 `bad_args`、密鑰不回傳、config 檔權限 0600、番茄鐘 start / pause / stop、`config.reset`、`too_large` 並關閉、新連線取代舊連線、`proto_mismatch`、重啟後 config 仍在。
- [x] 一般建置：`cmake -S . -B build -G Ninja && cmake --build build && ctest --test-dir build` → 3/3 通過，編譯無警告。
- [x] ASan + UBSan 建置（`-fsanitize=address,undefined`）→ 3/3 通過。
- [x] 環境：**PC（WSL，x86-64 Linux）**。尚未在 Pi 實機、未與真的 UI 連線。

### Task 7: 文件 ✅

**Files:**
- Modify: `docs/plan.md`、`docs/history.md`

- [x] plan.md：§3.2 的 Mongoose fd 說明改為「已驗證」；F7 文字與序列圖的 `config.locale_changed`（UI 端）改為 `config.changed`。
- [x] history.md：目前成果表新增 riserbotd 一列；決策表新增 2026-11-24 一列；「下一步」列出尚未生效或未驗證的項目。
- [x] commit `4fd6542`，只含 `device/backend/` 與兩份文件；前端 agent 的檔案不納入。

### Task 8: 在 PC 上完整跑一遍 ✅

**Files:** 無（只執行；暫存檔放 scratchpad）

目的：補上整合測試沒涵蓋的「真實時間下走完一個階段」，並讓 contributor 看到實際輸出。

- [x] **Step 1:** `cmake -S . -B build -G Ninja && cmake --build build`，預期：無警告、產生 `build/riserbotd`。
- [x] **Step 2:** 背景起 `riserbotd`：`RISERBOT_SOCK=$T/frontend.sock RISERBOT_CONFIG=$T/config.json build/riserbotd`（`$T` 為 scratchpad 內的新目錄）。預期 log：`ui socket …/frontend.sock`、`riserbotd up`。
- [x] **Step 3:** 用手動 client（Python 或 `socat - UNIX-CONNECT:$T/frontend.sock`）送 `{"type":"hello","proto":1,"client":"riserbot-frontend"}`。預期依序收到 `hello.ack`、`config.snapshot`、`pomodoro.state`（`idle`）、`sync.done`。
- [x] **Step 4:** 送 `config.set`：`{"type":"config.set","values":{"pomodoro.focus":1,"pomodoro.short":1}}`（1 分鐘是欄位下限），預期 `config.changed`；再送 `{"type":"pomodoro.start"}`。
- [x] **Step 5:** 觀察約 60 秒：`pomodoro.state` 的 `remaining` 每秒遞減（60 → 0），歸零時自動變 `short_break`、`today` 為 1、`round` 仍為 1。
- [x] **Step 6:** 送 `pomodoro.stop`，預期 `idle`；`kill` 行程後 `frontend.sock` 已被刪除，`config.json` 存在且權限為 `-rw-------`。
- [x] **Step 7:** 把結果（環境：PC，WSL）記入 `docs/history.md`；提交。

> 第一次執行被使用者中斷；2026-11-25 重跑 Step 1–6 全部符合預期（PC，WSL，x86-64 Linux），結果見 history.md。

### Task 9: Pi 實機驗證（留給 contributor）⏳

依 AGENTS.md「留一小塊給 contributor」：

- [ ] 在 Pi 上交叉編譯或原生編譯 `riserbotd`，以 systemd `RuntimeDirectory=riserbot` 啟動（單元檔尚未寫，屬 `device/system/`）。
- [ ] `socat - UNIX-CONNECT:/run/riserbot/frontend.sock`，手動送 `{"type":"hello","proto":1,"client":"riserbot-frontend"}`，確認快照。
- [ ] 確認 `riserbot` 群組與 socket 權限 0660 對 `riserbot-frontend` 的使用者有效。
- [ ] 把結果以「Pi 硬體」環境記入 history.md。

---

## 尚未做（超出 M1 後端範圍，不得視為完成）

| 項目 | 現況 |
|---|---|
| `network.status`、`pc.*`、`weather.*`、`calendar.events`、`launcher.catalog`、`module.*` 快照 | 不送；UI 不可等待 |
| REST `/api/config`、`/api/status`、`/api/pair`、`/ws/agent` | 未做；M1 驗收中「桌面端 `/api/config` 可讀寫」尚未達成，需先補 `agent.schema.json` |
| 背光（`system.brightness`、`nightDim`、`nightFrom/To`） | 只存值，未寫 `/sys/class/backlight` |
| `locale` 切換 | 只存值並送 `config.changed`；不重抓天氣（天氣模組未做） |
| 番茄鐘統計 | `today` 只在記憶體，重啟歸零；SQLite 未做 |
| 密鑰保護 | `weather.apiKey` 以明文存於權限 600 的檔案 |
| systemd 單元、`riserbot` 群組建立、`RuntimeDirectory` | 屬 `device/system/`，未做 |
| mbedTLS | 目前 `MG_TLS_NONE`；做 HTTPS client 時再開 |

## Self-Review

- 重複？config 欄位表與 UI 的 `defaults()` 是兩份獨立的清單，新增設定項要兩邊同步；目前靠人工，若改動頻繁可考慮由 schema 產生。
- 規則？沒碰 UI；無密鑰進程式碼；協定落差先改文件；範圍限於 M1。
- 可更簡單？`ipc_frontend` 的 hook 介面只有兩個函式，夠用；config 的 `parse` 與 `print` 共用欄位表，沒有再拆。
