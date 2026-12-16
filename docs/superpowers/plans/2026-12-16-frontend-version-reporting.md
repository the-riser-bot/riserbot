# 把前端版本回報給桌面端（CatToolBox）

交給 WSL 上的 session 實作。日期 2026-12-16。

## 目標

CatToolBox 的首頁與 RiserBot 總覽要顯示 Pi 上 **前端** 與 **後端** 的版本號。

## 現況

| 環節 | 狀態 |
|---|---|
| 後端版本 → 桌面端 | 已有。`/ws/agent` 的 `hello.ack` 帶 `"version":"0.1.0"`，不用改 |
| 前端版本 → 後端 | **半套**。`src/RiserbotClient.cpp:123` 的 hello 已經送 `QCoreApplication::applicationVersion()`，但 `src/main.cpp` 沒有呼叫 `setApplicationVersion()`，所以目前送的是 `""` |
| 後端 → 桌面端轉送前端版本 | **沒有**。`riserbot-backend/src/ipc_frontend.c` 的 `on_hello` 沒讀 `version` |
| CatToolBox 接收與顯示 | **已完成**。等 `ui.info` 訊息（見下），沒收到就顯示「未回報」 |

```
riserbot-frontend                riserbotd                         CatToolBox
      |  hello{version:"0.4.0"}      |                                  |
      |----------------------------->|  記住 UI 版本                     |
      |     (Unix socket)            |  ui.info{version:"0.4.0"}        |
      |                              |--------------------------------->|  顯示「前端 0.4.0」
                                              (ws /ws/agent)
```

## 協定：新增一則訊息

`/ws/agent`，方向 riserbotd → agent：

```json
{ "type": "ui.info", "version": "0.4.0" }
```

- `version`：字串，最長 32 字元。`""` 表示目前沒有 UI 連著，或 UI 沒報版本。
- 送出時機：
  1. agent 驗證成功、`hello.ack` **之後**（不可在之前），送目前的值
  2. UI 完成 hello 時，若 agent 在線就再送一次
  3. UI 斷線時，若 agent 在線就送 `""`
- 加法式變更，`proto` 維持 1。舊版桌面端會忽略不認得的 type。

## 要改的地方

### 1. riserbot-contracts（submodule，先做）

`agent.schema.json` 的 `oneOf` 加一項：

```json
{
  "title": "ui.info  (riserbotd -> agent; after hello.ack, and whenever the UI connects or disconnects)",
  "description": "Version of the UI attached to riserbotd. An empty string means no UI is connected or it reported none.",
  "type": "object",
  "required": ["type", "version"],
  "additionalProperties": false,
  "properties": {
    "type": { "const": "ui.info" },
    "version": { "type": "string", "maxLength": 32 }
  }
}
```

README.md / README.zh-TW.md 若有列訊息清單一併補上。之後在 frontend、backend 各自更新 `external/contracts` 的 submodule 指標。

### 2. riserbot-frontend

`src/main.cpp`，`app.setApplicationName(...)`（約 182 行）旁邊加：

```cpp
app.setApplicationVersion(QStringLiteral(RISERBOT_VERSION));
```

`RISERBOT_VERSION` 已由 `CMakeLists.txt:3` 從 `project(... VERSION 0.4.0)` 定義好，不用另外設。

測試：`tests/tst_riserbotclient.cpp` 的 `sendsHelloOnConnect` 補一個斷言，先 `QCoreApplication::setApplicationVersion("9.9.9")`，再驗證 hello 的 `version` 是 `"9.9.9"`。注意這只測到 client 有帶出去；`main.cpp` 那一行要靠下面的實機驗收確認。

### 3. riserbot-backend

- `src/ipc_frontend.c`
  - `on_hello`：用 `mg_json_get_str(line, "$.version")` 讀版本（可能不存在 → 當 `""`，記得 `free`）。超過 32 字元或含控制字元就當 `""`。
  - hello 成功後通知 ws_agent；`MG_EV_CLOSE` 且 `c == g_client` 時通知 `""`。
  - 注意「新 UI 連線取代舊連線」：舊連線的 close 不可以把新連線剛報的版本清掉（現有的 `c == g_client` 判斷要保留），而新連線 accept 後、hello 前應視為 `""`。
- `src/ws_agent.h` / `src/ws_agent.c`
  - 新增例如 `void ws_agent_set_ui_version(const char *version);`：存起來，有已驗證的 agent 就立刻送 `ui.info`。
  - `on_hello` 送完 `hello.ack` 之後送一次目前的值。
  - 組 JSON 用 `mg_snprintf` 的 `%m` + `MG_ESC`，不要直接串字串。
- 接線方式二選一：`ipc_hooks` 加一個 callback 由 `main.c` 接到 ws_agent（符合現有「ipc_frontend 只懂 hello 與 config.*」的分工，建議這個），或直接呼叫。

### 4. 後端版本號（選做，建議）

`"0.1.0"` 目前在 `ipc_frontend.c:36` 與 `ws_agent.c:33` 各寫死一次，而且不會跟著版本變動。既然現在會顯示給使用者看，建議改成 `CMakeLists.txt` 的 `project(... VERSION x.y.z)` 單一來源，用 compile definition 帶入。`tests/test_agent.py:201` 有斷言 `0.1.0`，要一起調整。

## 測試（backend）

`tests/test_agent.py` / `tests/test_ipc.py` 至少涵蓋：

1. UI 先連（version `0.4.0`），agent 後連 → agent 在 `hello.ack` 之後收到 `ui.info` `0.4.0`
2. agent 先連，UI 後連 → agent 先收到 `""`，UI hello 後收到 `0.4.0`
3. UI 斷線 → agent 收到 `""`
4. UI hello 沒帶 `version` → agent 收到 `""`，UI 照常完成同步
5. UI 重連取代舊連線 → 最後 agent 看到的是新 UI 的版本
6. agent 未驗證（token 錯）→ 不會收到 `ui.info`

現有測試如果假設 `hello.ack` 之後的下一則訊息是某個特定 type，會被新增的 `ui.info` 影響，需要跳過它。

## 實機驗收

1. 兩邊部署到 Pi、重啟服務
2. CatToolBox → RiserBot → 狀態分頁「版本」卡：前端 `0.4.0`、後端為 riserbotd 的版本
3. CatToolBox 首頁的 RiserBot 綠色卡片也看得到同樣兩個號碼
4. 停掉 riserbot-frontend 服務 → 前端變成「未回報」，後端不變
5. 再啟動 → 前端回到 `0.4.0`，不需要重開 CatToolBox
