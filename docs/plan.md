# RiserBot 開發規劃

> v0.11（2026-12-11）｜Raspberry Pi CM4 + Raspberry Pi OS Lite 64-bit｜DSI 觸控螢幕 800×480｜增高架外型
>
> 本文是規格，包含還沒實作的部分；目前做到哪裡見 [history.md](history.md) 的「目前成果」。

## 1. 範圍

v1 要做 F1 天氣顯示、F2 電腦控制、F3 日曆通知、F4 番茄鐘、F5 電腦狀態資訊、F6 擴充模組管理、F7 語言設定（繁體中文 / English）、F8 快速開啟應用程式、F9 裝置端 Wi-Fi 設定，規格見 §5。

暫緩：AI 語音助理（類似絕區零的 Fairy）、藍牙喇叭、擴充模組硬體本體。

## 2. 架構

```mermaid
flowchart LR
    subgraph PI["RiserBot（CM4）"]
        UI["riserbot-frontend<br/>Qt 6 QML"] <-->|"Unix socket<br/>NDJSON"| BE["riserbotd<br/>C + Mongoose"]
    end
    DESK["桌面端<br/>C++ / Qt 6"] <-->|"ws /ws/agent<br/>REST /api/*"| BE
    BE -->|"WoL"| DESK
    BE --> CLOUD["OpenWeather<br/>Google Calendar<br/>MS Graph"]
    BE <-->|"USB 2.0 CDC"| MOD["STM32 模組"]
```

| 元件 | 技術 |
|---|---|
| riserbot-frontend | Qt 6 Quick，QML View + C++ ViewModel（MVVM），eglfs |
| riserbotd | C + Mongoose |
| 桌面端 | C++ / Qt 6 Quick（與 Pi UI 同一套工具鏈與 MVVM 做法），CMake，Windows → Linux → macOS |
| 模組韌體 | C/C++，STM32C071 |
| 協定 | UI ↔ riserbotd：本機 Unix domain socket + NDJSON；桌面端 ↔ riserbotd：WebSocket + JSON；schema 放在 [riserbot-contracts](https://github.com/the-riser-bot/riserbot-contracts) |

設計原則：
1. **riserbotd 是中樞**：UI 和桌面端都連到它，但走不同通道：UI 在同一台 Pi 上，用本機 Unix socket（不經網路，不開 TCP 埠）；桌面端走 Mongoose 的 WebSocket / REST，是 Pi 唯一對區網開放的入口。桌面端透過 mDNS（`riserbot.local`）主動連線，Pi 不需要固定 IP
2. **PC 關機也能用**：天氣、日曆、番茄鐘、模組管理都在 Pi 上獨立運作
3. **設定集中**：設定與密鑰存在 Pi 的 `/etc/riserbot/config.json`（權限 600），桌面端透過 `/api/config` 讀寫，UI 透過 IPC 的 `config.snapshot` / `config.set`（兩者都由 config 模組處理）

## 3. Pi 端

### 3.1 執行環境
- 螢幕：DSI 觸控螢幕，800×480 橫式；官方 7 吋螢幕預設由 `display_auto_detect` 偵測；CM4 接 DSI0 時才需在 `/boot/firmware/config.txt` 加一行 `dtoverlay=vc4-kms-dsi-7inch,dsi0`（`setup-pi.sh` 設 `PI_DSI_PORT=dsi0` 時會加）；不改 `cmdline.txt`，也不設觸控旋轉。M0 顯示與觸控已由貢獻者在實機確認（2026-12-09）
- 背光：`/sys/class/backlight/*/brightness`（實機節點 `0-0045`，`max_brightness` 255）。riserbotd 啟動時掃描第一個節點，每秒把 `system.brightness`（0–100）換算後寫入，結果不低於 30% 的原始值（實機低於 30% 面板會變得更暗；夜間減半後也套用，所以設定頁滑桿 0–30 都等於 30%）；`system.nightDim` 開啟時，`nightFrom`–`nightTo`（含頭不含尾，可跨午夜）內亮度減半，用 Pi 的本地時間。`riserbot` 群組的寫入權限由 udev 規則（`riserbot-backend` 的 `system/udev/`）提供
- Qt 以 `QT_QPA_PLATFORM=eglfs` 直接全螢幕輸出，觸控用 libinput，不需要桌面環境或 compositor
- 套件：apt 安裝 Qt 6（qtbase 含 QtNetwork 的 `QLocalSocket`、qtdeclarative、Quick Controls、Qt Linguist 工具；UI 不再需要 qtwebsockets）、`fonts-noto-cjk`、`avahi-daemon`
- `riserbot-frontend.service`、`riserbotd.service` 由 systemd 管理，當掉自動重啟（**尚未實作**，目前用 `riserbot-device` 的 `start-pi.sh`／`stop-pi.sh` 手動啟停）
- 開發環境：燒官方 Raspberry Pi OS Lite 64-bit（trixie）後，在 PC 執行 `riserbot-device` 的 `setup-pi.sh`，透過 ssh 安裝上述套件、編譯工具與 rsync/gdbserver/socat。riserbotd 在 PC 交叉編譯後以 rsync / ssh 部署；riserbot-frontend 將原始碼同步到 Pi 上建置
- 正式映像與 OTA：之後由 [rpiota](https://github.com/minexo79/rpiota) 整合，本專案不自建映像

### 3.2 riserbotd
| 模組 | 職責 |
|---|---|
| http | REST（給桌面端）：`/api/config`（已實作）、`/api/status`、`/api/pair`（未做） |
| ipc_frontend | 本機 Unix socket 伺服器：推送狀態給 UI、接收 UI 的操作（見下方 IPC） |
| ws_agent | 桌面端 token 驗證、狀態轉成 `pc.*`、heartbeat、控制指令轉送與 `levels`／`launcher.catalog` 回報（已實作）；配對未做 |
| weather | 定時呼叫 OpenWeather、快取結果（未做） |
| calendar | 刷新 token、同步行程、排程提醒（未做） |
| pomodoro | 狀態機、計時（已實作）；SQLite 統計未做 |
| wol | 送 magic packet（UDP 廣播，port 9）（未做） |
| config | 讀寫設定、驗證欄位、遮蔽密鑰 |
| module_mgr | libudev 熱插拔、termios 序列通訊（未做） |
| net | 以 `nmcli` 回報網路狀態、掃描、連接、忘記 Wi-Fi（F9） |

- 單執行緒 event loop（`mg_mgr_poll`），計時器用 `mg_timer_add`
- **Mongoose 的角色**：只對外服務桌面端（`/ws/agent`、REST）；另外作為 HTTPS client 呼叫 OpenWeather、Google、Microsoft。UI 不經過 Mongoose 的監聽側
- **UI IPC**（`ipc_frontend`）：
  - 位址 `/run/riserbot/frontend.sock`（`SOCK_STREAM`），目錄由 systemd `RuntimeDirectory=riserbot` 建立，socket 權限 0660，群組 `riserbot`，`riserbot-frontend` 的使用者加入該群組；同一時間只接受一個 UI 連線，新連線取代舊連線
  - 框架：UTF-8、每行一個 JSON 物件（NDJSON，以 `
` 結尾）；單行上限 64 KiB，超過就關閉連線；訊息一律有 `type`，其餘欄位依各 schema（沒有通用的請求 id，結果以狀態訊息回推）
  - 連線流程：UI 送 `hello`（帶 `proto` 版本）→ riserbotd 回 `hello.ack`，接著**依固定順序推送一次完整狀態快照**（`config.snapshot`、`network.status`、`pc.*`、`pomodoro.state`、`weather.*`、`calendar.events`、`launcher.catalog`、`module.*`）→ `sync.done`；之後只推變化。UI 重連時流程相同，所以後端重啟不會讓 UI 停在舊資料
  - 斷線：UI 以退避重連（0.5 → 1 → 2 → 5 秒封頂）；斷線期間 UI 顯示「後端離線」狀態，指令不排隊、直接丟棄
  - 實作：socket fd 交給 Mongoose 的 event loop 以維持單執行緒（已用 Mongoose 7.24 的 `mg_wrapfd` 驗證可行，見 history.md 2026-11-24）
  - 訊息定義見 `riserbot-contracts` 的 `ipc.schema.json` 與各功能的 `*.schema.json`
- TLS：mbedTLS（編譯時 `-DMG_TLS=MG_TLS_MBED`，連結 `libmbedtls`），CA 憑證用系統的 `/etc/ssl/certs/ca-certificates.crt`
- JSON：先用 Mongoose 內建的 `mg_json_*`
- Mongoose 是 GPLv2 / 商用雙授權，對外散布時要注意

### 3.3 riserbot-frontend（MVVM）
| 層 | 內容 |
|---|---|
| View | 頂層頁 `HomePage`、`PcPage`、`AppsPage`、`ModulesPage`、`OthersPage`（左右滑動循環換頁 `LoopPages`，底部指示點）；App 畫面：天氣、日曆、設定、番茄鐘設定、除錯記錄；頂邊下拉的快速面板（`QuickPanel`） |
| ViewModel | `WeatherViewModel`、`CalendarViewModel`、`PcViewModel`、`PomodoroViewModel`、`ModuleListModel`；`Q_PROPERTY` + `NOTIFY` 公開狀態，`Q_INVOKABLE` 提供指令，`QML_ELEMENT` / `QML_SINGLETON` 註冊 |
| Model | `RiserbotClient`：`QLocalSocket` 連線、`readLine()` 逐行解析 NDJSON、自動重連，依訊息 `type` 分派給 ViewModel；ViewModel 的 `commandRequested(type, args)` 經它序列化後送出 （M1 已實作；PC 以 fake-riserbotd 驗證，Pi 實機未驗證）|

- 等比例顯示：以 800×480（5:3）為設計尺寸，根 Item 依 `min(寬/800, 高/480)` 縮放並置中；實機螢幕即 800×480，為 1:1；其他尺寸（PC 視窗、`--size 1280x720` 截圖）依比例縮放
- 開發：PC 上用 Qt Creator 跑桌面版、連 mock 後端；部署到 Pi 時原生編譯或交叉編譯 aarch64

## 4. 桌面端（C++ / Qt 6）

```
riserbot-desktop/
├─ app/                系統匣（QSystemTrayIcon）、Qt Quick 設定視窗、配對、OAuth 授權；View + ViewModel
├─ agent-core/         靜態庫：QWebSocket 連線與自動重連、協定、指令分派（Model）
├─ platform/           純虛擬介面：IVolume、IBrightness、IInput、IPower、ISystemInfo、IAppLauncher
├─ platform-win/       Windows 實作（Win32 / COM）
├─ platform-linux/
└─ platform-macos/
```

- 一個 CMake 專案，各平台目錄只在對應 OS 上編譯；`agent-core` 與 `app` 不含平台 API，只依賴 `platform/` 介面
- 與 Pi 端統一：同樣 Qt 6、CMake、MVVM（`Q_PROPERTY` + `Q_INVOKABLE`）、`qsTr()` + `.ts`，ViewModel 與 WebSocket 客戶端寫法可互相參考
- 開發：PC 上用 Qt Creator 建置，對 mock riserbotd 連線；Qt 以 LGPL 動態連結，散布前確認授權義務

| 功能 | Windows | Linux | macOS |
|---|---|---|---|
| 音量、麥克風 | Core Audio | `wpctl` / `pactl` | CoreAudio |
| 亮度 | DDC/CI（dxva2）、筆電 WMI | `ddcutil`、`/sys/class/backlight` | 內建螢幕；外接 DDC 有限 |
| 快捷鍵 | SendInput | X11 XTest；Wayland 用 uinput | CGEvent（需「輔助使用」權限） |
| 關機、睡眠 | `shutdown`、SetSuspendState | `systemctl` | `pmset` |
| 硬體狀態 | PDH（CPU、RAM、磁碟、網路）、NVML（NVIDIA GPU）；CPU 溫度與 AMD／Intel GPU **待決**（見下） | `/proc`、`/sys/class/hwmon` | 基本資訊 |

> **待決：Windows 的溫度讀取。** 原規劃的 LibreHardwareMonitorLib 是 .NET 函式庫，C++ 不能直接用。候選：① 溫度以內建 WMI／ACPI thermal zone 取得（精度差，部分主機板讀不到）；② 隨附 LibreHardwareMonitor 當獨立程式並以其本機 JSON 介面取值（要管理員權限、多一個執行檔）；③ 自行整合 PawnIO／WinRing0 類驅動（工作量大、驅動簽章與授權風險）。M2 先用 ①，並在 status 中允許溫度欄位為 null；最終方案待實測後記入 history.md。

```mermaid
sequenceDiagram
    participant D as 桌面端
    participant P as riserbotd
    participant S as Pi 螢幕
    D->>P: POST /api/pair/request {device_name}
    P->>S: 顯示 6 位數配對碼
    D->>P: POST /api/pair/confirm {code}
    P-->>D: {agent_token}
    D->>P: WS /ws/agent（帶 agent_token）
    loop 每秒
        D->>P: status {cpu, gpu, ram, disk, net}
    end
    P->>D: command {type: volume.set, value: 40}
    D-->>P: result {ok}
```

## 5. 功能規格

### F1 天氣顯示（OpenWeather）
- 使用免費方案的 Current Weather + 5 Day / 3 Hour Forecast；需要逐時或 8 天預報時再改 One Call API 3.0（每天 1,000 次免費，需綁卡）
- 每 15 分鐘更新；斷網時顯示快取資料與更新時間
- 設定：API key、經緯度、`units=metric`、`lang=zh_tw`

### F2 電腦控制
- 開機：Pi 發送 WoL（需要 PC 的 MAC 與廣播位址）
- 關機／睡眠／重開機、音量、麥克風音量與靜音、亮度、快捷鍵：桌面端執行；關機類動作要在 Pi 上二次確認；快捷鍵巨集目前是 riserbotd 內建的表（`mute`＝音量靜音鍵、`screenshot`＝Win+PrintScreen、`lock`＝鎖定），改成可在 Pi 設定中自訂尚未做。實作：UI 的 `pc.*` 經 riserbotd 檢查參數後轉成 `agent.schema.json` 的 `power`／`volume`／`brightness`／`mic`／`micMute`／`keys`／`app.launch` 送給桌面端；桌面端每秒回報 `levels`（有變才送），指令執行後立刻回報。亮度走 DDC/CI（外接螢幕），筆電內建螢幕尚未支援（會回報 0）
- 開機狀態：以桌面端連線與 heartbeat 判斷，離線時輔以 ICMP ping
- WoL 前置條件：BIOS 與網卡開啟 WoL、Windows 關閉「快速啟動」、建議有線網路

```mermaid
flowchart TD
    A["按下開機"] --> B{"桌面端在線?"}
    B -->|是| Z["已開機"]
    B -->|否| C["送出 WoL"]
    C --> D{"90 秒內連上?"}
    D -->|是| Z
    D -->|否| E{"重試未滿 3 次?"}
    E -->|是| C
    E -->|否| F["開機失敗<br/>檢查 BIOS WoL / 有線網路"]
```

### F3 日曆通知（Google Calendar API + Microsoft Graph）
riserbotd 直接呼叫 API；token 與 client secret 只存在 Pi。同步今天起 7 天，每 5 分鐘一次，合併所有行事曆。提醒在事件前 N 分鐘跳 toast 加提示音，桌面端在線時也發系統通知。

**Google**（OAuth 2.0 網頁應用程式，參考格安架網站教學）
1. Cloud Console 建立專案 → 啟用 Google Calendar API
2. OAuth 同意畫面：使用者類型「外部」→ 發布為「正式版」（測試中的 refresh token 很快過期）
3. 建立 OAuth 用戶端 ID（網頁應用程式），重新導向 URI 填 `http://localhost:53682/oauth/google/callback`
4. Client ID、Client Secret 填進 RiserBot 設定
5. scope：`calendar.events.readonly`；API：`GET /calendar/v3/calendars/{id}/events?timeMin&timeMax&singleEvents=true&orderBy=startTime`

Google 不接受 `.local` 或非 HTTPS 的重新導向 URI，所以授權由桌面端在 localhost 接收 code，再交給 Pi 換 token。只有第一次連結需要桌面端。

```mermaid
sequenceDiagram
    participant D as 桌面端
    participant G as Google OAuth
    participant P as riserbotd
    P->>D: oauth.google.start {client_id, scope, state}
    D->>G: 瀏覽器授權（redirect=localhost:53682）
    G-->>D: code
    D->>P: oauth.google.code {code, state}
    P->>G: code + client_secret
    G-->>P: access + refresh token
```

**Outlook**（Microsoft Graph，device code flow）
1. Entra 系統管理中心 → 應用程式註冊，帳戶類型含個人 Microsoft 帳戶
2. 啟用「允許公用用戶端流程」；權限 `Calendars.Read`、`offline_access`
3. Pi 螢幕顯示驗證碼，使用者到 microsoft.com/devicelogin 輸入，不需要桌面端
4. API：`GET /me/calendarView?startDateTime&endDateTime`

### F4 番茄鐘
- 狀態機在 riserbotd；預設 25 / 5 / 15 分鐘，每 4 輪長休，時間可設定

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Focus: 開始
    Focus --> Paused: 暫停
    Paused --> Focus: 繼續
    Focus --> ShortBreak: 結束 (第 1-3 輪)
    Focus --> LongBreak: 結束 (第 4 輪)
    ShortBreak --> Focus: 結束
    LongBreak --> Idle: 結束
    Focus --> Idle: 停止
```

### F5 電腦狀態資訊
- 桌面端每秒回報 CPU/GPU 負載與溫度、RAM 與磁碟（各回報已用與總量 GB；磁碟為所有磁碟加總）、網路速率
- RAM、磁碟以「已用 / 總量」顯示，單位 GB；總量超過 128 GB 時兩者改用 TB（1 TB = 1024 GB）。UI 端欄位已在 `pc.schema.json` 草稿定義（`ramUsedGB`/`ramTotalGB`/`diskUsedGB`/`diskTotalGB`）；桌面端回報用的是 `agent.schema.json` 的 `status`
- UI 保留最近 60 秒畫 sparkline；離線時顯示開機按鈕

### F6 擴充模組管理（USB 2.0）
- 模組數量不限（USB 可接多個）；每個模組由 module_mgr 給一個字串 `id`（例如 USB 埠路徑或序號），插著期間保持不變。UI 的 `ModuleListModel` 只列已連接的模組，協定在 `module.schema.json` 草稿以 `id` 定位
- 模組 MCU：STM32C071（Cortex-M0+ 48 MHz、128 KB flash、24 KB RAM、免晶振 USB FS、內建 USB DFU bootloader）；開發期用 Nucleo-C071RB
- udev 規則依 VID/PID 建立 `/dev/riserbot/module-N`
- 協定：CDC-ACM，COBS + CRC16；訊息 `HELLO`、`GET`、`SET`、`EVENT`、`PING`
- 韌體更新：DFU 模式 + `dfu-util`

```mermaid
sequenceDiagram
    participant M as STM32 模組
    participant MM as module_mgr
    participant UI as riserbot-frontend
    M->>MM: 插入（udev add）
    MM->>M: HELLO request
    M-->>MM: HELLO{type, fw_ver, caps}
    MM->>UI: module.attached
    loop 每 2 秒
        MM->>M: PING
        M-->>MM: PONG
    end
    M->>MM: 拔除（udev remove）
    MM->>UI: module.detached
```

#### 模組開發板 RiserBot-g0mod-dev（STM32G0B1RE，自製）
已抽出成獨立專案 `RiserBot-g0mod-dev`（與各 `riserbot-*` repo 同層的目錄，自有 git），規格見該專案 `docs/spec.md`。模組 MCU 的決定（STM32C071）不因此改變。

### F7 語言設定（繁體中文 / English）
- 設定值 `locale`：`zh_TW`（預設）或 `en`，存在 Pi 的 `config.json`；Pi 設定頁和桌面端都能切換，切換後立即生效、不需重開
- riserbotd 改變 `locale` 時，UI 以一般的 `config.changed`（含 `locale`）得知；桌面端的 `config.locale_changed` 待 `agent.schema.json` 定義
- 後端不產生顯示文字：只送狀態碼與數值，翻譯一律在 UI 端做；唯一例外是 OpenWeather 的天氣描述，呼叫時帶 `lang=zh_tw` 或 `lang=en`，切換後立即重新抓取
- 日曆事件標題照原文顯示，不翻譯

**riserbot-frontend（Qt）**
- 字串一律用 `qsTr()`；翻譯檔 `i18n/riserbot_zh_TW.ts`、`riserbot_en.ts`，用 `lupdate` / `lrelease` 產生 `.qm`
- `LocaleManager`（C++ singleton）載入對應 `QTranslator` 後呼叫 `QQmlEngine::retranslate()`，畫面即時更新
- 日期、時間、數字用 `QLocale` 格式化（例如 `11月22日 週日` / `Sun, Nov 22`）
- 字型：Pi OS Lite 沒有中文字型，需安裝 `fonts-noto-cjk`，QML 統一指定 Noto Sans CJK TC
- 版面：英文字串通常較長，按鈕與標籤要預留寬度或用 `elide`，兩種語言都要在 800×480 上檢查

**桌面端（Qt）**
- 與 Pi UI 相同：字串用 `qsTr()`，翻譯檔 `i18n/riserbot_desktop_zh_TW.ts`、`riserbot_desktop_en.ts`；`LocaleManager` 載入 `QTranslator` 後呼叫 `QQmlEngine::retranslate()`，系統匣選單文字（C++ 端 `tr()`）同步重建
- 預設跟隨 Pi 的 `locale`，也可以在桌面端單獨覆寫

```mermaid
sequenceDiagram
    participant U as 使用者
    participant UI as riserbot-frontend
    participant P as riserbotd
    participant D as 桌面端
    U->>UI: 設定頁選 English
    UI->>P: config.set {locale: en}（IPC）
    P->>P: 寫入 config.json、重新抓天氣（lang=en）
    P-->>UI: config.changed {locale: en}
    P-->>D: config.locale_changed {en}
    UI->>UI: 載入 riserbot_en.qm → retranslate()
    D->>D: CurrentUICulture = en
```

### F8 快速開啟應用程式（計算機、Steam、Discord…）
- Pi「Apps」頁一格一個應用程式，點一下就在 PC 上開啟；PC 關機時整頁停用並提示
- **清單與真實路徑只存在桌面端**（`%APPDATA%/RiserBot/riserbot-desktop/launcher.json`，第一次執行會寫入範例；可在桌面端「快速啟動」頁編輯，也仍可手動改檔，外部修改會被偵測並重新發布。`.lnk`／URI 啟動與設定頁已實作，**實際啟動結果尚無 Windows 實機紀錄**；系統匣選單尚未做）：桌面端只把 `{id, name, icon}` 發布給 Pi，Pi 只回傳 `id`。Pi 被入侵也無法叫 PC 執行任意指令
- 桌面端「快速開啟」設定頁（Qt Quick）：
  - 預設範本：計算機、記事本、Steam、Discord、Spotify（瀏覽器尚未做），依系統偵測（檔案、PATH 或 URI scheme 登錄）是否已安裝，一鍵加入
  - 自訂：選檔案（`.exe` / `.lnk` / macOS `.app` / Linux `.desktop`）或輸入 URI（`steam://open/main`），可設引數、顯示名稱、圖示（從 `icons/` 挑，同 Pi 用的 SVG 名稱）
  - 上移／下移按鈕排序（不做拖曳）、刪除；上限 24 個；變更後立即寫檔並送出 `launcher.catalog`
  - 「立即測試」按鈕，讓使用者確認路徑正確
- 桌面端系統匣選單也列出同一份清單，PC 前也能一鍵開啟（與 Pi 共用）
- 啟動方式：Windows `ShellExecuteW`（支援 URI 與 `.lnk`）；Linux `gtk-launch` / `xdg-open`；macOS `open -a`。已在執行的程式由系統決定是否帶到前景
- 只啟動清單內的項目；未知 `id` 回 `unknown_id`；桌面端離線時 Pi 不顯示這頁的可點狀態
- 訊息見 `riserbot-contracts` 的 `launcher.schema.json`

```mermaid
sequenceDiagram
    participant D as 桌面端
    participant P as riserbotd
    participant UI as riserbot-frontend
    D->>P: launcher.catalog {apps:[{id,name,icon}]}
    P->>UI: launcher.catalog
    UI->>P: app.launch {id: "steam"}
    P->>D: app.launch {id: "steam"}
    D->>D: 依 id 查本機路徑並啟動
    D-->>P: app.launch.result {id, ok}
    P-->>UI: app.launch.result
```

### F9 裝置端 Wi-Fi 設定
詳細設計：[2026-11-27-wifi-settings-design.md](superpowers/specs/2026-11-27-wifi-settings-design.md)。已實作；CM4 實機確認可用（貢獻者回報，2026-12-10）。

- 在「設定 > 網路」（設定清單第一項）掃描、連接、忘記 Wi-Fi；支援開放網路與 WPA2／WPA3 個人網路，不支援隱藏網路、企業 802.1X、WEP、固定 IP、Wi-Fi 開關
- 密碼用 UI 自製的螢幕鍵盤輸入
- riserbotd 呼叫 `nmcli`（NetworkManager），不經 shell；密碼走子行程標準輸入，不寫 log、不存進 `config.json`
- IPC 訊息：`network.status`、`network.scan`、`network.connect`、`network.forget`、`network.list`、`network.result`（`ipc.schema.json`）

```mermaid
sequenceDiagram
    participant UI as riserbot-frontend
    participant P as riserbotd
    participant N as NetworkManager
    UI->>P: network.scan
    P->>N: nmcli device wifi list
    P-->>UI: network.list
    UI->>P: network.connect {ssid, password}
    P->>N: nmcli device wifi connect（密碼走 stdin）
    P-->>UI: network.result / network.list / network.status
```

## 6. 里程碑

```mermaid
flowchart LR
    M0["M0 環境"] --> M1["M1 骨架 + 番茄鐘 + 多語系"]
    M1 --> M2["M2 桌面端 Windows"]
    M2 --> M3["M3 WoL"]
    M1 --> M4["M4 天氣"]
    M2 --> M5["M5 日曆"]
    M1 --> M6["M6 模組框架"]
    M2 --> M7["M7 桌面端 Linux / macOS"]
    M3 --> M8["M8 硬體整合"]
    M4 --> M8
    M5 --> M8
    M6 --> M8
    M1 --> M9["M9 裝置端 Wi-Fi"]
    M9 --> M8
```

| 階段 | 驗收條件 |
|---|---|
| M0 | DSI 螢幕與觸控正常，開機自動以 eglfs 啟動 QML 測試畫面 |
| M1 | UI 與 riserbotd 經 Unix socket 雙向溝通（含重連與快照），UI 的 `config.snapshot/set` 與桌面端的 `/api/config` 都可讀寫，番茄鐘可用，中英文可即時切換 |
| M2 | Windows 桌面端完成配對，狀態即時更新，音量、亮度、快捷鍵、關機、快速開啟應用程式可用 |
| M3 | PC 關機狀態下可從 RiserBot 開機 |
| M4 | 顯示目前天氣與預報，斷網時顯示快取 |
| M5 | Google 與 Outlook 行程顯示並提醒，PC 關機時仍同步 |
| M6 | Nucleo-C071 插拔可識別、可下指令、可 DFU 更新 |
| M7 | Linux 桌面端完整，macOS 基本可用 |
| M8 | 裝進增高架後全部功能正常 |
| M9 | Pi 上可掃描、連接開放與加密網路、顯示密碼錯誤、忘記網路，重開機自動重連 |

## 7. 待決事項
- [ ] 800×480 DSI 螢幕：顯示與觸控已在實機確認（CM4 接 DSI0 需 `dtoverlay=vc4-kms-dsi-7inch,dsi0`）；CM4 的背光節點 `0-0045` 已確認（max 255），3A+（DSI1）的背光節點是 `10-0045`

已決：TLS 用 mbedTLS、模組 MCU 用 STM32C071、UI 與 riserbotd 用本機 Unix socket + NDJSON（2026-11-23）；螢幕 800×480 DSI（2026-11-26）。

桌面端通道（`/ws/agent`）協定見 `riserbot-contracts` 的 `agent.schema.json`。目前以預先共用的 token（`agent.token`）驗證、監聽 8000 埠，§4 的配對碼尚未實作；riserbotd 端已實作（2026-12-10，預設 `http://0.0.0.0:8000`，`RISERBOT_AGENT_URL` 可改；細節與驗證見 [backend-agent-channel.md](backend-agent-channel.md)）。REST 目前只有 `GET／POST /api/config`，以 `Authorization: Bearer <agent.token>` 驗證，且不允許經 REST 改 `agent.token`（要改就在 Pi 的「設定 > 電腦」或停掉 riserbotd 後改 `config.json`）；`/api/status`、`/api/pair` 未做。通道未加密，只適合可信區網。

## 參考
- Qt for Embedded Linux：https://doc.qt.io/qt-6/embedded-linux.html
- 如何將 Google 行事曆 API 串接整合（格安架網站）：https://blog.geandesignstudio.com/how-google-calendar-api-integration/
- Google OAuth 用戶端與重新導向 URI 規則：https://support.google.com/cloud/answer/15549257
- Google Calendar API scopes：https://developers.google.com/calendar/api/auth
- OpenWeather API：https://openweathermap.org/api
- Mongoose：https://github.com/cesanta/mongoose
- Qt 國際化（qsTr、lupdate、lrelease）：https://doc.qt.io/qt-6/internationalization.html
- STM32C071 datasheet：https://st.com/resource/en/datasheet/stm32c071g8.pdf
