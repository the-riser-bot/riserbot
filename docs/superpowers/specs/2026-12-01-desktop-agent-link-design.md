# 桌面端連線打通：設計

日期：2026-12-01｜狀態：PC 端完成，後端待實作｜對應 [plan.md](../../plan.md) §2、§3.2、§4、F5

**核准後的變更（2026-12-01，取代下文相衝突處）：**
- 本次只實作 PC 端；§5 與後端部分改寫成交接文件 [backend-agent-channel.md](../../backend-agent-channel.md)，在 WSL 另行實作。
- 加入系統匣與單一實例：關閉視窗縮到系統匣繼續回報，匣選單可開啟視窗或結束；第二次啟動只把既有視窗叫到前面。
  取代 §2「不做系統匣」與 §6「關閉視窗即結束程式」。
- 介面改成前端設定畫面的版型：標題列、左側圖示導覽（連線／這台電腦／一般）、內容卡與列表列；預設 800×480、最小 640×420，
  藍色配色跟隨系統深淺。字型引用 frontend 的 Google Sans Flex 與 Material Symbols，中文用系統 Noto Sans TC（缺時退回正黑體）。
  取代 §6 的視窗描述與「字型用系統預設」。

## 1. 目的

在 Windows 上跑一個桌面端，連到 riserbotd，讓 Pi UI 看到電腦是否在線與即時狀態。
Pi 尚未開機，本次全部在一台 Windows PC 上驗證（riserbotd 與 Pi UI 跑在 WSL）。

```
Windows: riserbot-desktop ──ws://<host>:8000/ws/agent──> WSL: riserbotd ──Unix socket──> WSL: riserbot-frontend
```

## 2. 範圍

**做：** `agent.schema.json`；riserbotd 的 agent 通道與 `pc.*` 推送；Windows 桌面端（一個視窗、狀態採集、繁中／英文）。

**不做：** 控制指令（音量、亮度、電源、巨集、快速開啟）、`pc.levels`／`pc.macros`／`pc.history`、6 位數配對與 REST、系統匣、
自動探索、TLS、溫度讀取、Linux／macOS、WoL。

**失敗的樣子：** 只對假伺服器能通；或沒有 token 的人能讓 Pi 顯示假資料。

## 3. 做法比較

| 做法 | 取捨 | 結果 |
|---|---|---|
| A：桌面端 → 真的 riserbotd（`/ws/agent`）→ Pi UI | 要改 C 後端；C 端協定一次驗證到，Pi 開機後只要部署 | **採用** |
| B：桌面端先接 Qt 假伺服器 | 快；C 端未驗證，之後再接一次 | 不採用 |
| 驗證：預先共用 token | 實作小；token 手動填，明文走 ws | **採用** |
| 驗證：plan.md 的配對碼 | 需 REST 與 Pi 畫面 | 之後做，屆時 token 改由配對產生 |

## 4. 協定（`shared/contracts/agent.schema.json`）

WebSocket 文字框，一框一個 JSON 物件，單框上限 4 KiB。

| 訊息 | 方向 | 欄位 |
|---|---|---|
| `hello` | 桌面端 → Pi | `proto`=1、`client`="riserbot-desktop"、`token`（8–63 個可列印 ASCII 字元）、`version?` |
| `hello.ack` | Pi → 桌面端 | `proto`=1、`version?` |
| `status` | 桌面端 → Pi，每秒 | `cpu`、`gpu`（0–100）、`ramUsedGB`、`ramTotalGB`、`diskUsedGB`、`diskTotalGB`、`down`、`up`（≥0，MB/s = 1048576 bytes/s）、`cpuTemp`、`gpuTemp`（整數或 null） |
| `error` | Pi → 桌面端 | `code`：`bad_json`、`bad_type`、`bad_args`、`not_ready`、`proto_mismatch`、`auth_failed`、`too_large` |

規則：

- 連上後 5 秒內沒有合法 `hello` 就斷線。
- `auth_failed`、`proto_mismatch`、`too_large`、`hello` 的 `bad_args` 回完錯誤即斷線。其他錯誤只回錯誤、連線保留，該筆資料丟棄。
- 同時只有一個桌面端。**通過驗證**的新連線才取代舊連線。
- Pi 超過 5 秒沒收到合法 `status` 就斷線並視為離線。
- 桌面端每 5 秒送 WebSocket ping，10 秒沒有 pong 就重連；重連退避 0.5 → 1 → 2 → 5 秒封頂。
- `auth_failed`、`proto_mismatch` 時桌面端停止重試，等使用者改設定後按連線。

## 5. riserbotd

- 監聽 `http://0.0.0.0:8000`（環境變數 `RISERBOT_AGENT_URL` 可改），只接受路徑 `/ws/agent`，其他回 404。
  綁定失敗時記錯誤 log，UI 通道照常運作。
- 設定新增機密鍵 `agent.token`（字串，空字串或 8–63 字元）。空字串 = 一律 `auth_failed`。
  快照只輸出 `agent.tokenSet`；現有寫死 `weather.apiKeySet` 的程式改成對所有機密鍵產生 `<鍵>Set`。
  Pi 上設定方式：停服務、改 `config.json`、啟動。log 不得印出 token。
- 新模組 `ws_agent.{h,c}`（連線、驗證、逾時）與 `pc.{h,c}`（狀態檢查、轉成 `pc.*`，可單獨做單元測試）。
- 推給 UI：
  - 第一筆合法 `status`：`pc.connection{online:true, waking:false}`，接著每筆轉成 `pc.stats`（重新組字串，不原樣轉發）。
  - 離線：先送一筆全 0、溫度 null 的 `pc.stats`，再送 `pc.connection{online:false}`。
  - UI 連線快照：`pc.connection`，在線時再加最後一筆 `pc.stats`。

## 6. 桌面端

目錄依 plan.md §4，只建本次用得到的：

```
desktop/
├─ CMakeLists.txt
├─ app/           main、ViewModel、LocaleManager、qml/、i18n/
├─ agent-core/    AgentClient（QWebSocket、重連、協定）
├─ platform/      ISystemInfo
├─ platform-win/  Windows 實作
├─ tests/         AgentClient 對程式內 QWebSocketServer；採樣冒煙測試
└─ scripts/dev.ps1
```

- Qt 6.5+（Quick、Quick Controls、WebSockets、LinguistTools），以 6.8.3 MinGW 驗證。
- 視窗：主機、埠、token（遮蔽）、連線／中斷鈕、連線狀態與錯誤原因、即時數值、語言切換。關閉視窗即結束程式。
- 樣式：`QQuickStyle::setStyle("Material")`，直接引用 frontend 的 `Palette.js`（不複製），用藍色 accent，深淺跟隨系統。字型用系統預設。
- 主機、埠、token、語言存 `QSettings`；啟動時若已有 token 就自動連線。**限制：** token 在 Windows 登錄檔是明文。
- 預設主機 `riserbot.local`、埠 8000；本機測試填 `localhost`。
- 採樣（每秒）：CPU `GetSystemTimes`；RAM `GlobalMemoryStatusEx`；磁碟為所有固定磁碟加總 `GetDiskFreeSpaceExW`；
  網路 `GetIfTable2` 只加總啟用中的實體介面；GPU 用 PDH `GPU Engine` 計數器，每個實體引擎各程序相加後取最大值，讀不到送 0；溫度送 null。
- 狀態以代碼傳給 QML，文字用 `qsTr()`；翻譯檔 `i18n/riserbot_desktop_zh_TW.ts`（英文是原始字串）。

## 7. 分工

主體由 AI 實作。留給貢獻者：Pi UI 在溫度為 null（目前顯示「-1°C」）時顯示「--」
（`PcCard.qml`、`PcPage.qml`、`riserbot_zh_TW.ts`）。AI 提供修改前後片段並覆核。

## 8. 驗證與文件

- WSL：後端單元測試（`pc`、config 機密鍵）、`/ws/agent` 整合測試（只用 Python 標準庫）：錯 token、逾時、取代舊連線、轉發、離線。
- Windows：桌面端建置與測試；視窗截圖（中、英）。
- 端到端：Windows 桌面端 → WSL riserbotd → WSL Pi UI（`--backend socket`）截圖；停掉桌面端後 UI 顯示離線。
- 文件：plan.md（§3.2、§4 註明目前用 token、配對未做；§7 移除 schema 待補）、`pc.schema.json`（網速單位定案、移除 TODO）、
  `02_Software_Riserbot/README*.md`（執行方式）、history.md（記錄環境與未驗證項）。
- 未驗證項：Pi 實機、跨機器區網與 mDNS、非本機的 Windows 硬體組合。

## 9. 留給實作者

類別與函式命名、QML 版面細節、測試案例寫法；依 [coding-style.md](../../coding-style.md)。
