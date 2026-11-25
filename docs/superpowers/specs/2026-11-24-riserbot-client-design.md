# RiserbotClient（UI 端 IPC client）設計

狀態：Task 1–3 已實作（PC 上以 fake 驗證；Pi 實機未驗證）、Task 4–8 由貢獻者進行　日期：2026-11-24　範圍：`02_Software_Riserbot/device/frontend`

## 目的

Pi UI 原本只吃 `MockBackend`（寫這份文件時 riserbotd 尚未存在；之後 `4fd6542` 已加入 riserbotd M1 骨架，見「實作結果與偏離」）。實作 plan.md §3.3 的 `RiserbotClient`，讓 UI 能經本機 socket 連 riserbotd，同時保留 mock 供 PC 開發、截圖使用。

## 目標／非目標

- 目標：UI 依 `ipc.schema.json` 與各功能 schema 收發 NDJSON、自動重連、斷線顯示離線；`--backend` 選 mock 或 socket；附 fake riserbotd 以便在 PC 驗證整個流程。
- 非目標：riserbotd 本體（M1）、桌面端、`agent.schema.json`、改 schema 內容、Pi 實機驗證。
- 反目標：改動 ViewModel 的公開 API 或 QML 畫面；mock 預設行為改變（`dev.ps1`、`shot.ps1` 不能受影響）。

## 做法（已選）

三個驗證方案中選「fake riserbotd」。`RiserbotClient` 與 `MockBackend` 接同一組 ViewModel 訊號／setter，互不相干，由 `main.cpp` 擇一建立。

### 元件

| 檔案 | 內容 |
|---|---|
| `src/RiserbotClient.{h,cpp}` | `QLocalSocket`、依 `\n` 分行解析 NDJSON（單行 > 64 KiB 關閉連線）、`hello` → `hello.ack` → 快照 → `sync.done`、退避重連 0.5/1/2/5 秒（`hello.ack` 後歸零）、未就緒時丟棄指令。依 `type` 分派到 ViewModel setter；各 ViewModel 的 `commandRequested(type, args)` 序列化送出；套用後端狀態期間不回送指令（避免 `LocaleManager::setLocale` 把後端剛給的 locale 又送回去） |
| `src/main.cpp`、`qml/Main.qml` | `--backend mock\|socket[=名稱]`，預設 `mock`；只建立其中一個後端。socket 模式下 `Main.qml` 的 `mockBackend` 為 false，`Dev.*` 快速鍵（Ctrl+O/N/M/Shift+M/E）停用 |
| `tools/fake-riserbotd/`（獨立執行檔，CMake 選項 `RISERBOT_BUILD_FAKE`） | `QLocalServer`；回 `hello.ack`、`snapshot.h` 的示範快照、`sync.done`；回應 `pomodoro.*`（1 秒計時）、`pc.wake/shutdown/volume/brightness`、`config.set`，其餘回 `error{bad_type}`；`--drop-after <秒>` 模擬斷線 |
| `tests/tst_riserbotclient.cpp`、`tests/tst_fakeserver.cpp`（CMake 選項 `RISERBOT_BUILD_TESTS`） | client 對 `QLocalServer`、fake 對裸 `QLocalSocket` 各一組 QTest |
| `SettingsViewModel`、`SettingsSystem.qml`（**貢獻者 Task 5，尚未做**） | 「後端離線」狀態（協定無此訊息，由 `RiserbotClient::connectionChanged` 在 `main.cpp` 接到 ViewModel），畫面只在設定「系統」頁顯示 |
| 文件 | plan.md（`system.backend` 改 socket 名稱、`row` → `slot`）、history.md、`dev.ps1` 說明 |

### 我的決定（可更正；標「已定案」的是實作時的結果）

- **fake 用 Qt C++，不用 Python**：Qt 的 `QLocalSocket` 在 Windows 是具名管道，不是 AF_UNIX；Python asyncio 在 Windows 不能做 unix server，兩端對不上。同一工具鏈也符合 AGENTS.md。
- **socket 名稱**：Linux 預設 `/run/riserbot/frontend.sock`；PC 開發用 `--backend socket=<名稱>`，fake 與 client 用同一個名稱。
- **訊息對應**：`pomodoro.state` 的 `short_break`/`long_break` 轉成既有 enum；`weather.condition`、`pc.*` 等欄位照 schema 直接餵 setter。未知 `type` 只記 `qWarning`，不中斷連線。
- **設定同步**：`config.snapshot/changed` 呼叫 `SettingsViewModel::apply()`；`config.set` 的 `values` 由 client 包裝（schema 已定）。打算以後端為準，但實作時發現 `SettingsViewModel::set` 仍會寫 `QSettings`，這部分**未改、待決**（見「實作結果與偏離」）。
- **離線 UI**：先只在設定「系統」頁顯示連線狀態，不加新畫面（貢獻者 Task 5；client 已提供 `connectionChanged(bool)`）。
- **已定案：mock 專用快速鍵**在 socket 模式停用（`Main.qml` 的 `mockBackend`），否則按 Ctrl+O 會讓 `MockBackend` 被 QML 單例建立並蓋掉後端資料。

## 實作結果與偏離（2026-11-24）

- **riserbotd 已存在**：`4fd6542 backend: riserbotd M1`（Mongoose 骨架、UI IPC、config、pomodoro）在規劃後加入。fake 仍依 schema 實作，**尚未對這個真 riserbotd 測過**；那是下一個該做的驗證。
- `RiserbotClient` 多了解構函式：`m_retry` 先於 `m_socket` 被銷毀，關 socket 發出 `disconnected` 會重啟已死的計時器，造成之後測試崩潰。
- 退避歸零的時機由「socket 連上」改為「收到 `hello.ack`」，避免只 accept 就掛斷的後端把重連間隔鎖在 0.5 秒。
- `pc.stats` 的 `cpuTemp`/`gpuTemp` 為 null 時傳 **-1**，UI 會顯示「-1°C」（PC 頁尚無 n/a 狀態）。待決。
- `module.update.result` 的 `ok:false` 只記 `qWarning`（`ModuleListModel` 尚無錯誤狀態的 setter）。
- socket 模式仍會把設定寫入 `QSettings`（`SettingsViewModel::set`），後端覆寫本機值的規則尚未決定。待決。
- socket 模式忽略 `--theme/--accent/--remind`（它們在 `applyMock`）。
- `module.update` 仍送 `row`（貢獻者 Task 8 改 `slot`）。

## 驗證與限制

- 2026-11-24，WSL（Qt 6.8.3 gcc_64、offscreen）：`ctest` 兩組全過。`tst_riserbotclient` 12 個測試函式（含 init/cleanup 共 14 項 PASS），`tst_fakeserver` 7 個（共 9 項）。
- `--screenshot`：mock 預設畫面與改動前一致；`--backend socket=<不存在>` 不崩潰、顯示預設空狀態；fake（空快照）+ UI 連線無警告。
- **未做**：PowerShell 的 `dev.ps1`／`shot.ps1`、Windows 具名管道、手動點擊操作、Pi 實機、對真 riserbotd。
- PC 上以 fake riserbotd 驗證連線、快照、指令往返、斷線重連；結果以「PC mock / fake」記入 history.md（貢獻者 Task 6）。
- 未驗證：Pi 實機、Linux `/run/riserbot/frontend.sock` 權限、與真 riserbotd 的相容性（schema 仍是草稿）。
- 「儲存但未生效」的設定項不變，仍待 riserbotd。

## 留給貢獻者的一小塊

分工見計畫書：Task 4 fake 示範快照（`snapshot.h`）、Task 5 設定頁連線狀態與中英字串、Task 6 plan.md／history.md、Task 7 `dev.ps1` 驗證、Task 8 `system.backend` 預設值與 `row`→`slot`。每項都附檔案位置、前後對照與驗證方式。
