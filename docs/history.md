# 決策與進度歷史

精選決策與目前成果，不是完整 Git log。「現行契約」以 [plan.md](plan.md) 為準。

## 目前成果（2026-11-23）

| 範圍 | 狀態 | 驗證／限制 |
|---|---|---|
| 規劃 [plan.md](plan.md) v0.7 | 完成：F1–F8 規格、架構、里程碑 M0–M8 | 待決：800×480 DSI 螢幕實機確認（v0.9） |
| Pi UI（`device/frontend`） | 七頁、浮層、設定、主題、繁中／英文、MockBackend 完成 | 僅 PC 截圖驗證；Pi 實機（觸控、效能）未驗證 |
| Material 3 外觀 | 色彩、元件、圖示、彈窗完成；背景拼貼已移除 | 僅 PC 截圖驗證；Pi 實機未驗證 |
| 設定項 | 部分只存值、尚無效果 | 待 riserbotd 實作 |
| 協定 `shared/contracts/` | `launcher` 已有；`ipc`、`pomodoro`、`pc`、`weather`、`calendar`、`module` 為草稿（UI ↔ riserbotd） | 草稿未經程式驗證；桌面端通道 `agent.schema.json` 待補 |
| riserbotd（`device/backend`） | M1 後端部分完成：Mongoose 骨架、UI IPC（Unix socket + NDJSON、hello→快照→sync.done、單一連線取代舊連線）、config 模組、番茄鐘狀態機。天氣、日曆、WoL、模組、`/ws/agent`、REST、`network.status`、`pc.*` 尚未做 | 僅 WSL（x86-64 Linux）建置，單元測試與 IPC 整合測試通過（含 ASan/UBSan）；未在 Pi 實機驗證，未與真的 UI 連線（`RiserbotClient` 由另一位 agent 負責） |
| 桌面端、模組韌體 | 目錄已建，尚無實作 | M2 起 |
| 硬體 `03_Hardware_Riserbot/`、機構 `01_...` | 目錄已建 | 以各自 README 為準 |

## 決策

| 日期 | 決策 | 理由／取代關係 |
|---|---|---|
| 2026-11-23 | UI 與 riserbotd 改用本機 Unix domain socket（`/run/riserbot/frontend.sock`）+ NDJSON，取代 `ws /ws/ui`；Mongoose 只服務桌面端（`/ws/agent`、REST）並當 HTTPS client。僅更新文件：plan.md（v0.8：§2、§3.1–3.3、F6、F7、M1、§7）與 `shared/contracts/` 草稿，尚無程式碼，MockBackend 與 UI 不變 | 區網不再暴露 UI 通道、UI 不需 qtwebsockets；代價：多一個行程間的重連與快照流程。待確認：鎖定的 Mongoose 版本能否把外部 fd 併入 event loop；UI 設定 `system.backend` 仍存 `ws://…`，實作 `RiserbotClient` 時改；全部未在 Pi 實機驗證 |
| 2026-11-23 | 桌面端由 C# Avalonia 改為 C++ / Qt 6 Quick（與 Pi UI 統一工具鏈、MVVM、`qsTr()`/`.ts`、CMake）；專案結構改為 `app`／`agent-core`／`platform`／`platform-{win,linux,macos}`。僅更新文件（plan.md §2、§4、F7、F8，README、AGENTS.md），尚無程式碼，`desktop/` 仍為空 | 統一開發；代價：LibreHardwareMonitorLib 是 .NET 函式庫無法使用，Windows 溫度讀取方案待決（plan.md §4）；Qt LGPL 散布義務待確認 |
| 2026-11-23 | 電腦頁「靜音」按鈕改為切換：顯示「靜音／取消靜音」與對應圖示（`PcViewModel.muted` = 靜音旗標或音量為 0；拖動音量滑桿自動取消靜音；音量為 0 時按「取消靜音」恢復上次音量，預設 30）；音量圖示同樣跟隨 `muted`。僅 PC 編譯通過並截圖確認未靜音狀態顯示「Mute」；點擊切換、Pi 實機未驗證 | 靜音狀態為樂觀更新；協定尚無 muted 欄位，桌面端回報後以 `setLevels(..., muted)` 覆蓋，schema 待補；mock 不回報 muted，故不會被覆蓋 |
| 2026-11-23 | 磁碟錶下方同樣顯示「已用 / 總量」（所有磁碟加總；`PcViewModel.diskText`，`setStats` 再加 `diskUsedGB`／`diskTotalGB`）；`SpeedGauge` 的 `subText` 改貼在錶盤正下方並與錶盤垂直置中（原釘在格子底部，格子較高時離錶盤太遠）。僅 PC mock 驗證電腦頁（RAM 36.1 / 64.0 GB、磁碟 1.29 / 1.82 TB，含 TB 格式）；Pi 實機未驗證，協定欄位待補 | 磁碟加總需桌面端實作，mock 以 `kMockDiskTotalGB` 模擬 |
| 2026-11-23 | 記憶體速度錶下方顯示「已用 / 總量」（`PcViewModel.ramText`，`setStats` 改傳 `ramUsedGB`／`ramTotalGB`，百分比由 UI 端算）；總量 > 128 GB 時兩者改用 TB（1 TB = 1024 GB）。僅在 PC mock 驗證主頁卡片（64 GB：37.0 / 64.0 GB）；TB 格式、電腦頁（未產出截圖）與 Pi 實機未驗證；協定尚無 RAM 容量欄位，schema 待補 | mock 以 `kMockRamTotalGB` 模擬容量 |
| 2026-11-23 | 模組頁改為左、右兩個滿版大按鈕（對應左／右擴充模組槽，未插入則灰掉不可按）；點入跳出變暗浮層 `ModuleDialog.qml`，原韌體更新移入（更新中不可關閉、拔除自動關閉）；`ModuleListModel` 改固定兩列（`present` 角色、`attach(slot)`／`detach(slot)`）；mock 新增 `Ctrl+Shift+M` 插拔右側、`--dialog 4`。僅在 PC mock 驗證（左插右空的頁面與浮層截圖），更新進度與拔除自動關閉、觸控未驗證；`module.attached/detached` 協定尚未帶 `slot`，schema 未改 | 實機前須先在 plan.md／schema 補槽位；原多模組清單（>2 個）不再支援 |
| 2026-11-23 | 改用較便宜的 800×480 螢幕，UI 設計尺寸改 800×480（1:1）；字型由 LINE Seed TW 改 Google Sans Flex（OFL，Android 系統字體 Google Sans 的開源版），中文 fallback 系統 Noto Sans TC | Google Sans 為專有字型不能入庫；Pi 需 `apt install fonts-noto-cjk`。僅 PC mock 截圖驗證（800×480 七頁版面無破版），Pi 實機與 800×480 螢幕型號、驅動、觸控未驗證 |
| 2026-11-23 | 換頁改為上下滑動並可循環（最後一頁接回第一頁），取消底邊上滑的頁面選單與頁面點；畫面左側加入垂直圖示導覽列（`NavRail.qml`，寬 56px，目前頁以強調色亮起，點圖示直接跳頁；順序由上到下為 行事曆、天氣、Apps、主畫面（預設）、電腦、模組、設定；`--page` 索引同此順序）；移除 `PageMenu.qml`／`PageDots.qml`、`--dialog 4`；`insetBottom` 22→10。僅在 PC mock 驗證靜態畫面（首頁、設定頁）；上下滑循環、導覽跳頁動畫與觸控手勢尚未在 PC 觸控／Pi 實機驗證 | 頁面右移 56px，內容區寬 744px；設定／行事曆／模組／Apps 的垂直捲動與換頁滑動同方向，可能互相搶手勢，需實機確認，必要時改為只在邊緣區域換頁 |
| 2026-11-23 | 換頁改為左右滑動 + 頁面點（取代底部 macOS Dock）；由底邊上滑叫出頁面選單（滑入轉場）；頁面選單為全螢幕 Card、一行五顆圖示方塊（版面同快速開啟頁，快速開啟也改一行五顆），左上快捷功能維持原樣；畫面改全螢幕排版，頂欄換成 32px Android 風格深色半透明狀態列（取代原 54px 頂欄與狀態晶片）。僅在 PC mock 驗證靜態畫面（`--dialog 3/4`、七頁）；滑動／上滑手勢、滑桿拖曳是否被滑動搶走，尚未在 PC 觸控／Pi 實機驗證 | 滑桿與滑動同方向，若實機被搶需對滑桿加 `preventStealing`；上滑只在底部 40px 區域生效，頁面內容區的捲動不受影響；狀態列觸控點擊面積縮小為 32px 高 |
| 2026-11-23 | CPU／GPU／記憶體（主頁 PC 卡片、PC 頁）改用速度錶 `SpeedGauge.qml`（270° 錶盤、指針、跳動動畫，≥86% 轉橘）；PC 頁加磁碟錶，取代折線圖與長條。所有字型統一 Google Sans Flex + Noto Sans TC，移除 Monobloco 與 `NumText`、`Sparkline`、`StatBar` | 僅 PC mock 截圖驗證，Pi 實機效能未驗證 |
| 2026-11 | 電腦開機改用 WoL + 桌面端，`usb-gadget/` 不再使用 | 不需 USB HID；PC 關機也可喚醒 |
| 2026-11 | 日曆由 Pi 直接串 Google Calendar／Microsoft Graph | PC 關機仍可同步 |
| 2026-11 | TLS 用 mbedTLS、模組 MCU 用 STM32C071 | 見 plan.md §7 已決 |
| 2026-11-23 | 文件集中 `docs/`（plan、frontend-plan、history），新增 AGENTS.md | 保持根目錄簡潔 |
| 2026-11-23 | Pi UI 改用 Material 3：Qt Quick Controls Material 樣式（只取互動行為）+ 自製 `Theme` 色彩角色（色表由 material-color-utilities 離線產生）；不採 QmlMaterial（Qt 6.8+、私有模組、C++20、DBus、無發佈版本、eglfs 未知）；彈窗維持 stage 內 Item 不用 `Popup`；圖示換 Material Symbols Rounded；移除背景拼貼；狀態列與導覽列改 surface 色 | PC mock（Qt 6.8.3 MinGW）：`check.ps1` 64 組截圖（七頁 × 深 / 淺 × 中 / 英、9 accent、彈窗、1280×720）無 QML 警告，`-Lint` 通過。**Pi 實機未驗證**：Material 樣式在 Pi 實際 Qt 版本的相容性、CM4 流暢度、Material Symbols 在 eglfs 的顯示、1280×720 面板縮放；`RbSwitch` 點擊後重新綁定未做互動驗證 |
| 2026-11-24 | 主畫面天氣卡移除重新整理鈕（天氣頁仍有）；PC 電源選單從狀態列左上角移到「快速啟動」卡片（首頁、應用頁）右上角的電源按鈕，改為置中對話框、背景變暗；scrim 加深到 50% | PC mock 截圖驗證；Pi 未驗證 |
| 2026-11-24 | Linux 看不到中文字：`loadFonts` 改為只採用系統實際存在的繁中字型（Noto Sans TC / CJK TC、WenQuanYi、Droid Sans Fallback…，都沒有時依書寫系統查），啟動時記錄 CJK 字型，找不到就警告；放進 `fonts/` 的 Noto Sans TC .ttf 也會被載入 | PC（MinGW）僅確認編譯通過。**未驗證**：Linux／Pi 實機是否顯示中文（需 `fc-list :lang=zh-tw` 有結果，或 `apt install fonts-noto-cjk`）；是否內建 Noto Sans TC 進版控待決定（授權 OFL、檔案大小） |
| 2026-11-24 | 版面重整：頂層頁面 5 頁（主畫面、電腦、應用、模組、其他功能），左側導覽列改為右緣指示點；天氣、日曆、設定、番茄鐘設定改成從「其他功能」（或首頁卡片、Wi-Fi 圖示、日曆提醒）開啟的 App 畫面（`ScreenStack`，右側滑入，返回箭頭 / 往左滑 / Alt+Left 退出）；番茄鐘設定自設定分類獨立 | PC mock（`check.ps1` 88 組截圖 + lint，含 `--screen` 各畫面、設定各分類、設定畫面上的彈窗、1280×720）通過。**未驗證**：往左滑退出與滑桿拖曳的手勢競爭、點指示點跳頁、返回流程的實際觸控操作（無自動化輸入）；Pi 實機 |
| 2026-11-24 | 實作 riserbotd M1 後端（C11 + Mongoose 7.24，vendored 於 `third_party/mongoose`，GPL-2.0-only 選項）。**Mongoose 外部 fd 已確認可行**：`mg_wrapfd` 包住自建的 AF_UNIX listening fd，設 `is_listening=1`，accept 與讀寫都走同一個 event loop，維持單執行緒，不需備案。設定檔 `RISERBOT_CONFIG`、socket 路徑 `RISERBOT_SOCK` 可用環境變數覆寫（PC 開發用）。番茄鐘 `autoNext=false` 時下一階段以 `paused` 狀態等待 resume；長休息結束回 idle | 見下方限制 |
| 2026-11-24 | UI 端 `RiserbotClient`：`QLocalSocket` + NDJSON，斷線自動重連（0.5→1→2→5 秒），斷線期間指令丟棄不排隊；`--backend mock\|socket[=名稱]` 擇一（預設 mock）；fake-riserbotd 用 Qt（`QLocalServer`），Linux 上 `QLocalSocket` 是 Unix socket（Windows 為具名管道，名稱不含路徑） | WSL（Qt 6.8.3、offscreen）：`ctest` 全過；Linux fake（WSL2 + WSLg）：（Task 7 後填實際結果）。**Pi 實機未驗證**，fake 未對 riserbotd M1 驗證。待辦：schema 仍是草稿、`agent.schema.json` 未建、`pc.stats` 溫度 null 顯示為「-1°C」、`module.update.result` 失敗只記警告 |
| 2026-11-24 | 修正 `RiserbotClient` 重連：連線被拒時 Qt 在 `ConnectingState` 就發 `errorOccurred`，原本只在 `UnconnectedState` 才排下一次重試，所以伺服器離線後只重試一次就停（啟動時 riserbotd 尚未就緒也會）。改成除 `PeerClosedError` 外、非已連線的錯誤都排重試；新增 `keepsRetryingWhileServerIsDown` 測試（修正前失敗、修正後通過） | WSL（Qt 6.8.3、offscreen）：`ctest` 全過；UI + fake-riserbotd 實測 Ctrl+C 再重啟 fake，UI 自動重連（socket ESTAB）。UI 畫面上「已連線／離線」文字未截圖確認；Pi 實機未驗證 |
| 2026-11-25 | riserbotd M1 在 PC 上真實時間跑完一輪（plan Task 8）：hello → `hello.ack`／`config.snapshot`／`pomodoro.state`(idle)／`sync.done`；`config.set`（focus=1、short=1）回 `config.changed`；`pomodoro.start` 後 `remaining` 60→59…，約 60 秒後自動轉 `short_break`（`today`=1、`round`=1）；`pomodoro.stop` 回 idle；結束行程後 `frontend.sock` 被刪除、`config.json` 權限 `-rw-------` | 環境：PC（WSL，x86-64 Linux），手動 Python client。**Pi 實機未驗證**，未與真的 UI 連線 |
| 2026-11-25 | 今日摘要（AI 實作）：`RiserbotClient` + `--backend` + fake-riserbotd + 離線狀態 + `module.update` slot；重連修正；riserbotd M1 骨架（Mongoose、UI IPC、設定檔、番茄鐘）；`scripts/` 新增 `_qt/check/dev/shot.sh`（取代 `.ps1`，改在 WSL／Linux 執行）；補 M1 後端計畫與 client 設計文件 | 皆為 PC（WSL）驗證；`.ps1` 已移除，Windows 不再有腳本；Pi 實機未驗證 |
| 2026-11-25 | 今日摘要（貢獻者自行修改）：App 畫面改為**右滑**離開（`ScreenStack.qml`）；「設定」排到「其他功能」最後（`OthersPage.qml`）；字型改為只採用系統已安裝的繁中字型並在缺字時警告（Linux 缺 CJK）。同日修訂 client 計畫文件（Task 7 的 fake 路徑與腳本說明） | 右滑退出的手勢競爭、Pi 實機未驗證；注意：上方 11-24 版面重整列的「往左滑退出」已過時（`frontend-plan.md` 已是右滑） |
| 2026-11-26 | 今日摘要（AI 實作）：後端加入Arm Soc 的 cmake config，remote debug 功能，並且真實跑一遍上傳，Debug，以及在pi上運作socat並傳送相關schema (如 `{"type":"hello","proto":1,"client":"riserbot-frontend"}`) | 先在部署到真實環境前，用Debug模式確認在pi電腦上初步功能可正常運作 |
| 2026-11-26 | 新增開發映像腳本 `console/image/`（`build.sh`、`config/riserbot-dev.yaml`、`layer/riserbot-dev.yaml`）：rpi-image-gen、Debian 13 trixie arm64 lite（CM4 Lite／SD）、Qt 6.8 執行環境（eglfs、Material、`fonts-noto-cjk`）、rsync／gdbserver／socat／avahi；不編譯，程式靠 deploy.sh 以 rsync/ssh 上傳；密碼與 ssh 公鑰由環境變數傳入不進版控 | PC（WSL Ubuntu）：`ig metadata --lint` 通過、`ig config` 能解析、`ig layer --describe` 依賴解析正常（用上游 rpi-image-gen v2.9.0（tag，已由 85a9345 改為固定 v2.9.0）的 `bin/ig`）。**未驗證**：實際 `build`（未安裝 mmdebstrap 等依賴、未跑）、燒錄與 CM4 開機、套件名稱在 trixie 實際可裝（僅查 packages.debian.org）、eglfs 能否啟動、Material 樣式是否含在 `qml6-module-qtquick-controls`、CM4 eMMC 版需另設（目前 SD／Lite）、DSI 螢幕 overlay 尚未加入 |
| 2026-11-26 | 今日摘要（AI 實作）：doc文件加入coding style指引 (參考 `https://github.com/SLMT/google-cpp-style-guide-zh-tw` 並簡單化)，並將後端的程式碼做一遍註解的補全與流程圖 | 後續要新增功能，或者要維護功能上都更好理解程式碼在幹嘛 |
| 2026-11-26 | Pi UI 加入部署／除錯腳本 `device/frontend/scripts/setup-pi.sh`（ssh 安裝編譯器與 Qt dev 套件、檢查 video/render/input 群組）與 `deploy.sh [--no-build] [--run \| --debug] [-- app args]`（rsync 原始碼 → **在 Pi 上建置**（選方案 B，非交叉編譯）→ eglfs 執行或 gdbserver，除錯時把帶符號執行檔取回 `build/pi/`）；開發映像 layer 同步加入 Qt dev 套件與編譯工具，與 setup-pi.sh 的清單保持一致 | 僅 `bash -n` 語法檢查。**未驗證**：實際在 Pi 上建置（套件名稱在 trixie 是否齊全、CM4 首次編譯時間）、eglfs 啟動與觸控、gdbserver 與 VS Code 連線、`launch.json.example` 尚缺 `Pi: riserbot-frontend` 設定（交由貢獻者新增）、映像重建後 Pi 磁碟空間是否足夠 |
| 2026-11-26 | `device/ui` 改名 `device/frontend`：CMake 專案與執行檔 `riserbot-ui` → `riserbot-frontend`、`ui.sock` → `frontend.sock`、hello 的 `client` 值 → `riserbot-frontend`（`ipc.schema.json`、後端、前端與測試同步）、後端 `ipc_ui.{c,h}` → `ipc_frontend.{c,h}`、`docs/ui-plan.md` → `frontend-plan.md`；腳本、映像 layer、README、plan、AGENTS.md（順手把過時的 `dev.ps1`/`shot.ps1` 改為 `.sh`）一併更新；歷史紀錄與 `docs/superpowers/` 內的舊路徑也已改成新名稱（內文當時叫 `riserbot-ui`／`ui.sock`）。**這是協定的相容性中斷**：舊版前端連不上新版 riserbotd | PC（WSL）：後端 `cmake` 重建通過、`tests/test_ipc.py` 輸出 `ipc ok`、`bash -n` 腳本通過。**未驗證**：前端（此環境無 Qt，沒重建也沒跑 `check.sh` 與單元測試）、Pi 實機；`setApplicationName` 改名使 PC 上舊的 QSettings 設定不會被沿用；Pi 上已部署的舊目錄 `~/riserbot-ui` 需手動刪除 |
| 2026-11-26 | 設定頁新增「授權」分類（第 7 項）：GPL 系列軟體（Mongoose GPL-2.0、Qt 與 Qt Quick Controls Material 樣式 LGPL-3.0＋GPL-3.0 全文）、6 套字型（OFL 5 套含系統套件 Noto Sans CJK TC、TRS Million CC0）、Material Symbols（Apache-2.0），點開顯示全文；資料在 `LicenseData.js`，全文打包進 qrc | PC mock（Linux）：清單與全文頁（Qt、Material Symbols）截圖確認。**未驗證**：Pi 實機；zh_TW 翻譯尚未填（`Licences`、`Software (GPL)`、`Fonts`、`Icons`、`Open-source software, fonts and icons`、`Licence text not found: %1`）；mbedTLS 尚未連結進程式，未列入 |
| 2026-11-26 | 首頁左上改為時間＋日期＋天氣合併卡（`ClockWeatherCard`）；時鐘 5 種字體（Google Sans Flex、TRS Million、Press Start 2P、Aldrich、Bungee）× 3 種排版（橫排、直排、類比），設定 > 外觀新增 `appearance.clockFont`／`appearance.clockLayout`；狀態列時鐘在首頁隱藏；`WeatherCard` 只留天氣畫面用的版本。僅 PC mock 截圖驗證（`scripts/check.sh` 125+ 張、`tst_clockmath` 5 項通過），Pi 實機字體渲染與 CM4 效能未驗證 | 原本想用 Petitinho，授權不明改用 Bungee（OFL）；LCD 點矩陣欄位先後試過 Doto、Pixelify Sans，最後用 TRS Million；Bentham 因舊式數字不好讀，改用 Aldrich（V1 的字體檔內嵌非商業授權，改用附完整 OFL 的 V2）；類比表盤不使用字體設定 |
| 2026-11-26 | 螢幕定為 800×480 DSI 觸控螢幕，插上 DSI 即可使用、不需額外設定；plan.md v0.9 刪除舊螢幕的 `config.txt` overlay、`cmdline.txt` 旋轉、觸控旋轉矩陣、GPIO 5V 供電說明，本表也刪除舊螢幕的選型紀錄。開發映像因此不需加 DSI overlay（取代 11-26 映像列的「DSI 螢幕 overlay 尚未加入」） | 僅改文件。**未驗證**：Pi 實機上插上即顯示、觸控方向、背光節點是否存在 |
| 2026-11-26 | 網速改為進度條（首頁與 Pc 頁），刻度取最近 60 筆峰值、下限 1 MB/s。| 驗證：PC mock；CM4 未驗證。|
| 2026-11-26 | 電源按鈕改為與 App 啟動相同的磚（`PowerTile.qml`）：首頁快速啟動為 3 個 App＋電源一列、應用頁放在格子最後、電腦頁的睡眠 / 重新啟動 / 關機與離線時的大「開機」鈕收進同一顆電源磚（與 3 個巨集排 2×2），電源選單補上「睡眠」。離線時只停用 App／巨集磚，停用樣式統一用 `Theme.stateDisabled`（`TileButton`）；應用頁 `GridView` 改為 `Flickable`＋`Grid` | PC mock（Windows、Qt 6.8.3 MSVC）：建置通過，首頁 / 電腦 / 應用頁 × 深淺 × 中英、離線、電源選單共 17 組截圖，log 無 QML 錯誤（抽看其中 7 張）。**未驗證**：實際點擊（開選單、開機、睡眠確認）、App 很多時電源磚需捲動、`check.sh` 完整矩陣、Pi 實機 |
| 2026-11-27 | 正式映像與 OTA 之後由 [rpiota](https://github.com/minexo79/rpiota) 整合，本專案不再自建映像 | 尚未整合；本專案沒有 OTA 程式碼 |
| 2026-11-27 | 刪除開發映像 `console/image/`，改用 `device/scripts/setup-pi.sh`（原 `device/frontend/scripts/setup-pi.sh`）：燒官方 Raspberry Pi OS Lite 64-bit 後透過 ssh 安裝套件、建立 `riserbot` 群組與目錄、設定 eglfs，執行時以英文印出進度；新增 `.gitattributes` 讓 `*.sh` 固定 LF。取代上方 11-26 的開發映像與 `setup-pi.sh` 紀錄 | PC（Windows Git Bash）：假 ssh 測試與 `bash -n` 通過。**未驗證**：實機執行、套件名稱在 Raspberry Pi OS trixie 是否齊全、重複執行、eglfs 啟動 |

## 下一步

M0 Pi 實機（螢幕、觸控、eglfs）→ M1 剩餘：UI 端 `RiserbotClient`（另一位 agent）、桌面端 `/api/config` REST（riserbotd 尚未提供）。

riserbotd 目前「只存值、尚無效果」或未驗證：`system.brightness`／`nightDim`（背光尚未寫入）、`weather.*`、`calendar.*`、`pc.*`、`locale`（只存與廣播 `config.changed`，不重抓天氣）；番茄鐘「今日完成數」只在記憶體，重啟歸零（SQLite 統計未做）；番茄鐘提示音由 UI 負責；`config.json` 的 `weather.apiKey` 以明文存於權限 600 的檔案。

版面重整（待設計文件確認）：主畫面（預設）／電腦狀態／應用程式／擴充模組／其他功能（天氣、日曆、設定、番茄鐘設定），點入為類 Android App 畫面（左上返回或左滑退出），左側導覽列改為點擊顯示。
