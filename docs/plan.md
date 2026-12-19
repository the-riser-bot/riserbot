# RiserBot 開發規劃

> v0.12（2026-12-19）｜Raspberry Pi CM4 + [riserbot-os](https://github.com/the-riser-bot/riserbot-os)（Buildroot，64-bit）｜DSI 觸控螢幕 800×480｜增高架外型
>
> 本文是規格，包含還沒實作的部分；目前做到哪裡見 [history.md](history.md) 的「目前成果」。

## 1. 範圍

v1 要做 F1 天氣顯示、F2 電腦控制、F3 日曆通知、F4 番茄鐘、F5 電腦狀態資訊、F6 擴充模組管理、F7 語言設定（繁體中文 / 簡體中文 / English）、F8 快速開啟應用程式、F9 裝置端 Wi-Fi 設定、F10 鎖定畫面、F11 初始設定、F12 系統更新提示，規格見 §5。

暫緩：AI 語音助理（類似絕區零的 Fairy）、藍牙喇叭、擴充模組硬體本體。

## 2. 架構

```mermaid
flowchart LR
    subgraph PI["RiserBot（CM4）"]
        UI["riserbot-frontend<br/>C++17 + Slint"] <-->|"Unix socket<br/>NDJSON"| BE["riserbotd<br/>C + Mongoose"]
    end
    DESK["桌面端<br/>CatToolbox（Windows）"] <-->|"ws /ws/agent<br/>REST /api/*"| BE
    BE -.->|"PCIe 開機（規劃中）"| DESK
    BE --> CLOUD["Open-Meteo"]
    BE <-->|"USB 2.0 CDC"| MOD["STM32 模組"]
```

| 元件 | 技術 |
|---|---|
| riserbot-frontend | C++17 + Slint 1.18，`.slint` View + C++ ViewModel（MVVM），linuxkms |
| riserbotd | C + Mongoose |
| 桌面端 | [CatToolbox](https://github.com/minexo79/CatToolbox)（Windows，獨立專案） |
| 模組韌體 | C/C++，STM32C071 |
| 協定 | UI ↔ riserbotd：本機 Unix domain socket + NDJSON；桌面端 ↔ riserbotd：WebSocket + JSON；schema 放在 [riserbot-contracts](https://github.com/the-riser-bot/riserbot-contracts) |

設計原則：
1. **riserbotd 是中樞**：UI 和桌面端都連到它，但走不同通道：UI 在同一台 Pi 上，用本機 Unix socket（不經網路，不開 TCP 埠）；桌面端走 Mongoose 的 WebSocket / REST，是 Pi 唯一對區網開放的入口。桌面端透過 mDNS（`riserbot.local`）主動連線，Pi 不需要固定 IP
2. **PC 關機也能用**：天氣、日曆、番茄鐘、模組管理都在 Pi 上獨立運作
3. **設定集中**：設定與密鑰存在 Pi 的 `/etc/riserbot/config.json`（權限 600），桌面端透過 `/api/config` 讀寫，UI 透過 IPC 的 `config.snapshot` / `config.set`（兩者都由 config 模組處理）

## 3. Pi 端

### 3.1 執行環境
- 螢幕：DSI 觸控螢幕，800×480 橫式；官方 7 吋螢幕預設由 `display_auto_detect` 偵測；CM4 接 DSI0 時才需在 `/boot/firmware/config.txt` 加一行 `dtoverlay=vc4-kms-dsi-7inch,dsi0`（需手動加入；`scripts/setup-dev.sh` 目前不改開機設定）；不改 `cmdline.txt`，也不設觸控旋轉。M0 顯示與觸控已由貢獻者在實機確認（2026-12-09）
- 背光：`/sys/class/backlight/*/brightness`（實機節點 `0-0045`，`max_brightness` 255）。riserbotd 啟動時掃描第一個節點，每秒把 `system.brightness`（0–100）換算後寫入，結果不低於 30% 的原始值（實機低於 30% 面板會變得更暗；夜間減半後也套用，所以設定頁滑桿 0–30 都等於 30%）；`system.nightDim` 開啟時，`nightFrom`–`nightTo`（含頭不含尾，可跨午夜）內亮度減半，用 Pi 的本地時間。`riserbot` 群組的寫入權限由 udev 規則（`riserbot-backend` 的 `system/udev/`）提供
- Slint 以 linuxkms 後端直接全螢幕輸出，觸控用 libinput，不需要桌面環境或 compositor
- 套件：Slint C++ SDK 1.18（預編譯包含 KMS 與 libinput，或由原始碼建置需 Rust）、`fonts-noto-cjk`、`avahi-daemon`
- 開機自動啟動：riserbot-os 以 SysV init 啟動，`S95riserbotd` 先於 `S96riserbot-frontend`；實機確認可用（使用者回報，2026-12-19）。riserbot-os 沒有 systemd，所以不做 `.service`；**當掉自動重啟尚未實作**。Raspberry Pi OS 的開發環境仍用本 repo 的 `scripts/start-pi.sh`／`scripts/stop-pi.sh` 手動啟停
- 開發環境：燒官方 Raspberry Pi OS Lite 64-bit（trixie）後，在該 Pi 上直接執行本 repo 的 `scripts/setup-dev.sh`，安裝上述套件、編譯工具與 rsync/gdbserver/socat，並 clone、建置前後端；之後用 `scripts/start-pi.sh`／`scripts/stop-pi.sh` 啟停。PC 交叉編譯與 rsync 部署仍由各 repo 自己的 `deploy.sh` 處理
- 正式映像與 OTA：由 [riserbot-os](https://github.com/the-riser-bot/riserbot-os) 提供（Buildroot 映像 `.img.xz`，OTA 用 SWUpdate 的 `.swu`，在 `http://riserbot-os.local:8080` 的自製網頁上傳後重新開機，或由 CatToolbox 的 OTA 流程上傳）。**取代** 2026-11-27 的 rpiota 方案。映像與 OTA 在 Raspberry Pi 3A+ 實機確認可用，含自製網頁與 CatToolbox 兩種上傳流程、OTA 失敗回復與雙分割區行為（使用者回報，2026-12-19）

### 3.2 riserbotd
| 模組 | 職責 |
|---|---|
| http | REST（給桌面端）：`/api/config` |
| ipc_frontend | 本機 Unix socket 伺服器：推送狀態給 UI、接收 UI 的操作（見下方 IPC） |
| ws_agent | 桌面端 token 驗證、狀態轉成 `pc.*`、heartbeat、控制指令轉送與 `levels`／`launcher.catalog` 回報（已實作） |
| weather | 定時呼叫 Open-Meteo、快取結果 |
| calendar | 接收桌面端（CatToolbox）推來的行程、快取、推給 UI；提醒由 UI 判斷 |
| pomodoro | 狀態機、計時（已實作） |
| power_on | 觸發 PCIe 開機訊號、等待桌面端連上（F2）（未做） |
| config | 讀寫設定、驗證欄位、遮蔽密鑰 |
| module_mgr | libudev 熱插拔、termios 序列通訊（未做） |
| net | 以 `nmcli` 回報網路狀態、掃描、連接、忘記 Wi-Fi（F9） |

- 單執行緒 event loop（`mg_mgr_poll`），計時器用 `mg_timer_add`
- **Mongoose 的角色**：只對外服務桌面端（`/ws/agent`、REST）；另外作為 HTTPS client 呼叫 Open-Meteo。UI 不經過 Mongoose 的監聽側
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
| View | `src/view/**/*.slint`：頂層頁（Home、PC、Apps、Modules、Others，左右滑動切換）、App 全螢幕畫面（天氣、日曆、番茄鐘設定、系統設定、除錯記錄）、頂端下滑快速面板（`QuickPanel`）、對話框與離線橫幅 |
| ViewModel | `src/viewmodel/*ViewModel.{h,cpp}` 與 `viewmodels.slint`：Slint global `XxxVM` 暴露 `in` 屬性與 callback，C++ ViewModel 格式化資料並將 callback 轉為後端指令 |
| Model | `src/model/`（不依賴 Slint）：`IBackend` 介面、`MockBackend`（PC 開發）、`SocketBackend`（`UnixSocket` 連 `/run/riserbot/frontend.sock`，逐行解析 NDJSON 並分派給 listener）；**`SocketBackend` 在 riserbot-os 實機對接 `riserbotd`，天氣與日曆確認可用（使用者回報，2026-12-19）；電腦狀態、音量與快速啟動 12-18 的問題也已解決（使用者回報，2026-12-19）** |

- 設計尺寸：800×480（5:3），其他尺寸依比例縮放
- 開發：PC 上用 `scripts/dev.sh`（Linux）或 `scripts/build.ps1`（Windows MSVC）搭配 `MockBackend`；部署到 Pi 時以 `scripts/deploy.sh` 同步原始碼到 Pi 上建置（**尚未在實機驗證**）

## 4. 桌面端（CatToolbox）

桌面端是 [CatToolbox](https://github.com/minexo79/CatToolbox)（Windows），是 RiserBot 的 PC 端，不屬於本專案的 repo。它的 UI、分層、翻譯與平台實作由 CatToolbox 自己的文件管理；本節只列 RiserBot 需要它做的事，介面以 `riserbot-contracts` 的 `agent.schema.json` 為準。

| 功能 | 通道 | CatToolbox 要做的 |
|---|---|---|
| 電腦狀態（F5） | `/ws/agent` | 每秒送 `status`（兼作 heartbeat，5 秒沒送會被斷線）；讀不到的溫度可為 null |
| 電腦控制（F2） | `/ws/agent` | 執行 `power`／`volume`／`brightness`／`mic`／`micMute`／`keys`，並回報 `levels` |
| 快速啟動（F8） | `/ws/agent` | 維護清單、送 `launcher.catalog`、執行 `app.launch` 並回 `app.launch.result` |
| 日曆（F3） | `/ws/agent` | OAuth、抓行程、分批推 `calendar.events` |
| 天氣設定（F1） | REST `/api/config` | 只寫 `weather.*` 設定；天氣由 riserbotd 自己抓 |

送給 riserbotd 的 JSON 字串必須是原始 UTF-8，不可用 `\u` 跳脫非 ASCII 字元（Mongoose 不支援）。細節見 [CatToolbox 交接文件](superpowers/specs/2026-12-16-cattoolbox-calendar-handoff.md)。

```mermaid
sequenceDiagram
    participant D as CatToolbox
    participant P as riserbotd
    participant S as Pi 螢幕
    Note over D,S: agent.token 由使用者手動設定（Pi「設定 > 電腦」與 CatToolbox 填同一組）
    D->>P: WS /ws/agent（帶 agent_token）
    loop 每秒
        D->>P: status {cpu, gpu, ram, disk, net}
    end
    S->>P: 調整音量
    P->>D: volume
    D-->>P: levels
```

## 5. 功能規格

### F1 天氣顯示（Open-Meteo）
- 來源 Open-Meteo（2026-12-16 取代 OpenWeather）：單一請求 `/v1/forecast`，只抓 6 天；描述文字由 riserbotd 依 WMO code 與 `locale` 產生
- 每 15 分鐘更新；斷網時顯示快取資料與更新時間
- 設定：經緯度（不需 API key；免費 API 限非商業用途，資料 CC BY 4.0 需署名）
- 天氣頁（單頁、不捲動）：上方今日天氣＋接下來 6 小時（溫度、天氣圖示、降雨機率，riserbotd 最多送 12 小時，`weather.hourly`）；左下五天預報；右下空氣品質（US AQI 與等級、PM2.5／PM10，`weather.air`）與日出／日落（`weather.sun`）。空氣品質用另一個主機 `air-quality-api.open-meteo.com`，失敗時保留舊值；環境變數 `RISERBOT_AIR_URL` 可改或停用
- 快取檔 7 行（舊的 5 行快取仍可讀）；訊息見 `weather.schema.json`
- 已在 riserbot-os 實機確認（使用者回報，2026-12-19）；riserbot-os 內建 CA 憑證，HTTPS 才驗證得過。WMO code 對應表（`weather_code`）已確認可用

### F2 電腦控制
- 開機：Pi 經 PCIe 轉接卡喚醒 PC，見下方「PCIe 開機」（**尚未實作**，UI 目前沒有開機按鈕）
- 關機／睡眠／重開機、音量、麥克風音量與靜音、亮度、快捷鍵：桌面端執行；關機類動作要在 Pi 上二次確認；快捷鍵巨集目前是 riserbotd 內建的表（`mute`＝音量靜音鍵、`screenshot`＝Win+PrintScreen、`lock`＝鎖定），改成可在 Pi 設定中自訂尚未做。實作：UI 的 `pc.*` 經 riserbotd 檢查參數後轉成 `agent.schema.json` 的 `power`／`volume`／`brightness`／`mic`／`micMute`／`keys`／`app.launch` 送給桌面端；桌面端每秒回報 `levels`（有變才送），指令執行後立刻回報。亮度走 DDC/CI（外接螢幕），筆電內建螢幕尚未支援（會回報 0）
- 開機狀態：以桌面端連線與 heartbeat 判斷，離線時輔以 ICMP ping

#### PCIe 開機
不走 Wake-on-LAN（2026-12-17 決定）。在 PC 的 PCIe 插槽插一張轉接卡，由 Pi 控制它拉低插槽的 `WAKE#`，讓主機板當成 PCIe 裝置要求喚醒。

```mermaid
flowchart LR
    subgraph PI["RiserBot"]
        UI["開機按鈕"] -->|"pc.wake"| BE["riserbotd"]
        BE -->|"libgpiod"| IO["GPIO"]
    end
    subgraph PC["PC"]
        CARD["PCIe 轉接卡<br/>光耦 + open-drain"] -->|"WAKE#（B11）拉低"| MB["主機板 PME 邏輯"]
        MB --> ON["S3 / S4 / S5 → S0"]
    end
    IO -->|"兩芯線"| CARD
```

- **硬體**：GPIO 經光耦隔離（Pi 與 PC 不共地），輸出端以 open-drain 把 `WAKE#`（插槽 B11，低電位有效）拉到地，平時為高阻抗，不主動輸出高電位。卡上待機時可用的電源是 `3.3Vaux`（B10）
- **riserbotd**：收到 `pc.wake` 後送一個固定寬度的脈衝（用 libgpiod），推 `pc.connection` 的 `waking: true`；桌面端連上或逾時就回 `waking: false`。`pc.wake` 與 `waking` 沿用 `pc.schema.json` 現有定義
- **UI**：恢復電源選單的「開機」、喚醒中狀態與失敗提示
- **PC 端前置條件**：BIOS 開啟 PCIe／PME 喚醒、關閉 ErP（否則 S5 時沒有待機電源）；Windows 建議關閉「快速啟動」

```mermaid
flowchart TD
    A["按下開機"] --> B{"桌面端在線?"}
    B -->|是| Z["已開機"]
    B -->|否| C["GPIO 送出脈衝<br/>waking: true"]
    C --> D{"時限內桌面端連上?"}
    D -->|是| Z
    D -->|否| F["開機失敗<br/>檢查 BIOS PME / ErP / 接線"]
```

實作順序：
1. **先驗證可行性**：在目標主機板上，S5 狀態下手動把 `WAKE#` 短暫拉低，確認會開機。部分主機板在 S5 只接受已列舉且開啟 PME 的裝置所發的 `WAKE#`，這一步不過就要換方案（備案：同一張卡改接前面板 `PWR_SW` 針腳，等同按電源鍵）
2. 畫轉接卡、打樣
3. riserbotd `power_on` 模組（GPIO 可替換成假的，在 PC 上測）
4. UI 按鈕與狀態
5. 實機驗證 S3、S4、S5

待決：使用哪一支 GPIO、脈衝寬度、等待時限、是否失敗重試、Pi 與卡之間的接頭。

- 開機狀態：以桌面端連線與 heartbeat 判斷，離線時輔以 ICMP ping

### F3 日曆通知（由 CatToolbox 抓取）
CatToolbox（Windows）負責 OAuth 登入、抓 Google Calendar 與 Outlook、合併未來 7 天的行程，經 `/ws/agent` 以 `calendar.events` 分批推給 riserbotd（格式見 `agent.schema.json`）。riserbotd 驗證、快取並推給 UI；提醒在事件前 N 分鐘由 UI 跳出。token 與 client secret 不送到 Pi。PC 關機期間沒有新行程，Pi 繼續顯示最後一次收到的清單。

日曆顯示在 riserbot-os 實機確認（使用者回報，2026-12-19）；真的 CatToolbox 推送與 Google／Outlook 行程的端到端結果沒有紀錄，PC 關機時顯示快取則靠 `calendar-cache.json`。

決定與取捨見 [2026-12-16 設計](superpowers/specs/2026-12-16-weather-calendar-design.md)，桌面端實作見[交接文件](superpowers/specs/2026-12-16-cattoolbox-calendar-handoff.md)。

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
- UI 保留最近 60 秒畫 sparkline；離線時顯示「電腦已關機」（開機按鈕等 PCIe 開機做完再加回）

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
- 設定值 `locale`：`zh_TW`（預設）、`zh_CN`（簡體，2026-12-19 新增）或 `en`，存在 Pi 的 `config.json`；在 Pi 設定頁切換，切換後立即生效、不需重開
- riserbotd 改變 `locale` 時，UI 以一般的 `config.changed`（含 `locale`）得知；桌面端的 `config.locale_changed` 待 `agent.schema.json` 定義
- 後端不產生顯示文字：只送狀態碼與數值，翻譯一律在 UI 端做；唯一例外是天氣描述，riserbotd 依 WMO code 與 `locale` 查表產生，切換語言後立即重新抓取
- 日曆事件標題照原文顯示，不翻譯

**riserbot-frontend（Slint）**
- 簡體中文：`i18n/zh_CN.json`（英文 → 簡體；先用 OpenCC `tw2sp` 從繁體轉出，再人工改用語），由 `gen-i18n.js` 產生 `zh_CN.inc` 與 `.po`；星期顯示「周日」
- 字串一律用 `@tr("...")`；翻譯來源 `i18n/riserbot_zh_TW.ts`，透過 `scripts/gen-i18n.js` 產生 `.po` 並由 `SLINT_BUNDLE_TRANSLATIONS` 編進執行檔（`.po` 翻譯與中文字型已在 Raspberry Pi 3A+ 實機確認可用，使用者回報，2026-12-19）
- 語言切換由 C++ `I18n` 與 ViewModel 即時切換 Slint 語言綁定；日期、時間、數字由 C++ `TimeFormat` 等工具格式化
- 字型：Pi OS Lite 沒有中文字型，需安裝 `fonts-noto-cjk`；UI 與圖示字型由 `external/ui-common` 提供
- 版面：英文字串通常較長，按鈕與標籤要預留寬度或用文字截斷，兩種語言都要在 800×480 上檢查

**桌面端**
- 介面語言由 CatToolbox 自己管理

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
    UI->>UI: 切換 Slint 翻譯（I18n）
```

### F8 快速開啟應用程式（計算機、Steam、Discord…）
- Pi「Apps」頁一格一個應用程式，點一下就在 PC 上開啟；PC 關機時整頁停用並提示
- **清單與真實路徑只存在桌面端**：清單的編輯、路徑與啟動方式由 CatToolbox 負責。桌面端只把 `{id, name, icon}` 發布給 Pi（上限 24 個），Pi 只回傳 `id`。Pi 被入侵也無法叫 PC 執行任意指令。快速啟動在實機確認可用（使用者回報，2026-12-19）；`.exe`／`.lnk`／URI 各類項目的實際啟動結果沒有逐項紀錄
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
詳細設計：[2026-11-27-wifi-settings-design.md](superpowers/specs/2026-11-27-wifi-settings-design.md)。**已完成**；實機確認可用：CM4（貢獻者回報，2026-12-10）、Pi 3A+（貢獻者回報，2026-12-16）。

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

### F10 鎖定畫面
**2026-12-19 已實作（只在 PC 驗證，未上實機）。** 閒置後進入類似 Always-on display 的畫面：調暗，只顯示時鐘、天氣與通知。

- 設定：「設定 > 系統 > 自動鎖定」`system.lockAfter`：關閉、30 秒、1、2、3、5 分鐘，預設 1 分鐘
- 進入：超過設定時間沒有觸控就淡入；純黑底、灰白字，背光降到 10%（暫定，需在實機上調整）
- 內容：時鐘（沿用 `appearance.clockFont`）與日期、目前天氣、通知（今天的下一個行程、進行中的番茄鐘，都沒有就留空）。鎖定中日曆提醒只顯示在通知區，不跳彈窗
- 解鎖：長按畫面中間 2 秒（按住時顯示進度圓環，提早放手就取消）；其他觸控不穿透到底下的畫面。解鎖後恢復原亮度、關掉 App 畫面與彈窗，回到主畫面。不設密碼
- 閒置偵測：Slint 沒有「只觀察觸控、不攔截」的元件，所以前端讀 `/dev/input/event*`（`IdleWatcher`，唯讀、非阻塞），有任何輸入就算活動；需要有權限讀這些裝置
- 實作：閒置計時與畫面在 UI；背光由 riserbotd 寫入，UI 以新的 IPC 訊息 `ui.lock` 通知鎖定狀態。鎖定亮度不套用現有的 30% 下限，不改動 `system.brightness`；UI 斷線時 riserbotd 自動恢復原亮度

### F11 初始設定
**尚未實作。** 第一次開機時顯示的全螢幕設定精靈，依序四步：

1. **語言**：繁體中文 / English，選了立即切換，後面的步驟就用該語言顯示
2. **Wi-Fi**：掃描並連接（沿用 F9 的清單、密碼畫面與螢幕鍵盤）；已有網路（含網路線）時顯示目前連線，可直接下一步
3. **PC 連線 Token**：用螢幕鍵盤輸入 `agent.token`（8–63 個字元），同時顯示 Pi 的 IP，方便在 CatToolbox 填入
4. **主題**：主題色 9 色與模式（暗 / 亮 / 自動），選了立即預覽；按「完成」進主畫面

- 每一步都有「上一步」；Wi-Fi 與 Token 可以「略過」，之後在設定頁補
- 是否完成存在 `config.json` 的 `system.setupDone`（預設 `false`），按「完成」才寫入 `true`，中途斷電下次從第一步開始；「重設所有設定」後會再出現
- 精靈顯示期間不進入鎖定畫面（F10）、不跳日曆提醒，也不能換頁或拉下快速面板
- 四步都沿用設定頁現有的元件與設定鍵，不另做一套

```mermaid
flowchart LR
    A{"setupDone?"} -->|是| Z["主畫面"]
    A -->|否| B["1 語言"] --> C["2 Wi-Fi<br/>可略過"] --> D["3 PC Token<br/>可略過"] --> E["4 主題"] -->|完成| Z
```

### F12 系統更新提示
- OTA 進行時，畫面最下方的紅色狀態列顯示「系統更新中 N%」；完成顯示「更新已安裝 – 重新啟動後生效」（主色），失敗顯示「系統更新失敗」（10 秒後消失）。後端離線的提示優先
- riserbotd 連 SWUpdate 的 progress socket（預設 `/tmp/swupdateprog`，環境變數 `RISERBOT_OTA_SOCK` 可改、設空字串停用），只在狀態或百分比改變時推 `system.update`（`state`：`idle`／`updating`／`done`／`failed`，`percent` 0–100），快照裡也有一份
- 已知限制：socket 路徑與訊息格式依 SWUpdate 2024.12.1 原始碼與編譯驗證，尚未在 riserbot-os 實機跑完整更新

## 6. 里程碑

```mermaid
flowchart LR
    M0["M0 環境"] --> M1["M1 骨架 + 番茄鐘 + 多語系"]
    M1 --> M2["M2 桌面端 Windows"]
    M2 --> M3["M3 PCIe 開機"]
    M1 --> M4["M4 天氣"]
    M2 --> M5["M5 日曆"]
    M1 --> M6["M6 模組框架"]
    M3 --> M8["M8 硬體整合"]
    M4 --> M8
    M5 --> M8
    M6 --> M8
    M1 --> M9["M9 裝置端 Wi-Fi"]
    M9 --> M8
    M1 --> M10["M10 鎖定畫面"]
    M10 --> M8
    M9 --> M11["M11 初始設定"]
    M11 --> M8
```

| 階段 | 驗收條件 |
|---|---|
| M0 | DSI 螢幕與觸控正常，開機自動以 linuxkms 啟動 Slint 測試畫面 |
| M1 | UI 與 riserbotd 經 Unix socket 雙向溝通（含重連與快照），UI 的 `config.snapshot/set` 與桌面端的 `/api/config` 都可讀寫，番茄鐘可用，中英文可即時切換 |
| M2 | Windows 桌面端以手動設定的 token 連上，狀態即時更新，音量、亮度、快捷鍵、關機、快速開啟應用程式可用 |
| M3 | PC 關機狀態下可從 RiserBot 經 PCIe 轉接卡開機 |
| M4 | 顯示目前天氣與預報，斷網時顯示快取 |
| M5 | CatToolbox 推來的 Google 與 Outlook 行程顯示並提醒，PC 關機時仍顯示最後一次的清單 |
| M6 | Nucleo-C071 插拔可識別、可下指令、可 DFU 更新 |
| M8 | 裝進增高架後全部功能正常 |
| M9 | Pi 上可掃描、連接開放與加密網路、顯示密碼錯誤、忘記網路，重開機自動重連 |
| M10 | 閒置達設定時間後顯示鎖定畫面並調暗背光，長按中間 2 秒回到主畫面並恢復亮度；UI 斷線時亮度自動恢復 |
| M11 | 全新的 Pi 開機後依序完成語言、Wi-Fi、PC Token、主題並進入主畫面；重開機後不再出現 |

## 7. 待決事項
- [ ] 800×480 DSI 螢幕：顯示與觸控已在實機確認（CM4 接 DSI0 需 `dtoverlay=vc4-kms-dsi-7inch,dsi0`）；CM4 的背光節點 `0-0045` 已確認（max 255），3A+（DSI1）的背光節點是 `10-0045`

已決：TLS 用 mbedTLS、模組 MCU 用 STM32C071、UI 與 riserbotd 用本機 Unix socket + NDJSON（2026-11-23）；螢幕 800×480 DSI（2026-11-26）。

桌面端通道（`/ws/agent`）協定見 `riserbot-contracts` 的 `agent.schema.json`。目前以預先共用的 token（`agent.token`）驗證、監聽 8000 埠，不做配對碼；riserbotd 端已實作（2026-12-10，預設 `http://0.0.0.0:8000`，`RISERBOT_AGENT_URL` 可改；細節與驗證見 [backend-agent-channel.md](backend-agent-channel.md)）。REST 目前只有 `GET／POST /api/config`，以 `Authorization: Bearer <agent.token>` 驗證，且不允許經 REST 改 `agent.token`（要改就在 Pi 的「設定 > 電腦」或停掉 riserbotd 後改 `config.json`）。通道未加密，只適合可信區網。

## 參考
- Slint C++ 文件：https://docs.slint.dev/latest/docs/cpp/
- 如何將 Google 行事曆 API 串接整合（格安架網站）：https://blog.geandesignstudio.com/how-google-calendar-api-integration/
- Google OAuth 用戶端與重新導向 URI 規則：https://support.google.com/cloud/answer/15549257
- Google Calendar API scopes：https://developers.google.com/calendar/api/auth
- Open-Meteo API：https://open-meteo.com/en/docs
- Mongoose：https://github.com/cesanta/mongoose
- Slint 國際化（Translations）：https://docs.slint.dev/latest/docs/slint/guide/language/translations/
- STM32C071 datasheet：https://st.com/resource/en/datasheet/stm32c071g8.pdf
