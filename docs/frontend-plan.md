# riserbot-frontend（Qt 6 Quick，C++ ViewModel）

> 對應 [plan.md](plan.md) §3.3、F1–F7｜螢幕 800×480 DSI｜PC 開發版（mock 後端）可執行

## 1. 執行（Windows PC）

需求：Qt 6.5+（已用 6.8.3 MinGW 64-bit 驗證）、Qt 附的 CMake 與 Ninja。預設路徑 `C:\Compiler\Qt`，不同請設 `RISERBOT_QT_ROOT` / `RISERBOT_QT_VER`。

```powershell
cd 02_Software_Riserbot\device\frontend
.\scripts\dev.ps1                       # 建置並執行
.\scripts\dev.ps1 --lang en --page 1    # 參數直接接在後面
.\scripts\dev.ps1 -NoRun                # 只建置
.\scripts\shot.ps1 -Page 1 -Out build\x.png -Extra "--theme,dark"   # 截圖檢查
```

也可以用 Qt Creator 開 `CMakeLists.txt`（Desktop Qt 6.8.3 MinGW kit）。

| 參數 | 說明 |
|---|---|
| `--lang zh_TW\|en` | 語言（預設 zh_TW） |
| `--page 0-4` | 起始頁（0 主畫面、1 電腦、2 應用、3 模組、4 其他功能） |
| `--screen weather\|calendar\|settings\|pomodoro` / `--section 0-7` | 啟動即開 App 畫面 / 搭配 settings 直接進分類 |
| `--dialog 1\|2\|3\|4` | 開範例浮層（選擇、確認、快捷選單、Wi-Fi 密碼） |
| `--theme dark\|light\|auto`、`--accent <色名>`、`--remind <分>` | 只影響這次執行 |
| `--offline`、`--lan`、`--focus` | mock：PC 關機 + 斷網、插網路線、開始番茄鐘 |
| `--fullscreen`、`--screenshot <png>` | 全螢幕；存圖後離開 |

快捷鍵（mock）：`F11` 全螢幕、`Esc` 還原、`Ctrl+L` 語言、`Ctrl+O` PC 開 / 關機、`Ctrl+N` 斷網、`Ctrl+E` 插拔網路線、`Ctrl+M` 新增一個模組、`Ctrl+Shift+M` 移除最後一個模組、`Alt+Left` 返回上一層 App 畫面、`Ctrl+R` 觸發日曆提醒。

## 2. 分層（MVVM）

```
qml/  View（Pi 與 PC 共用）            import RiserBot
  │  Q_PROPERTY / Q_INVOKABLE
  ▼
src/*ViewModel.h  ViewModel            QML_SINGLETON：Pomodoro、Weather、Calendar、Pc、Network、Launcher、Modules、Settings、LocaleManager
  │  setXxx()（後端寫入）  commandRequested(type, args)（UI 指令）
  ▼
資料來源
  ├─ 現在：MockBackend（QML 名稱 Dev）
  └─ M1：RiserbotClient（QLocalSocket → /run/riserbot/frontend.sock，NDJSON），呼叫同一組 setXxx()
```

- 換後端時 QML 與 ViewModel 不用改。`Dev` 只在 mock 用（`Main.qml` 的快捷鍵），Pi 版要給空實作或移除。
- `RB_SINGLETON`：QML 與 C++ 共用同一個實例。**建構子不可有預設引數**，否則 Qt 優先用建構子，QML 會拿到第二個實例。
- 狀態一律傳代碼，文字由 QML `qsTr()` 翻譯；唯一例外是天氣 `description`（OpenWeather 依語言回傳）。
- 設定：`Settings.values["分類.鍵"]` 讀、`Settings.set(key, value)` 寫，鍵名對應 riserbotd 的 `config.json`；PC 版另用 QSettings 保存。

## 3. 畫面

| 索引 | 頁面 | 重點 |
|---|---|---|
| 0 | 主畫面（預設） | 上下兩排（高度 2:3），欄寬三等分。上排：天氣卡（`ClockWeatherCard`，無卡片底，時間＋日期＋今日天氣，時鐘字體見設定 > 外觀，只有橫排；點進天氣畫面）、電腦狀態卡（`PcStatusCard`，四分格圓盤 `PcDial`：左上 CPU、右上 RAM、左下 GPU、右下 LAN 下行／上行速度，中央為 CPU 溫度，使用率 ≥86% 轉橘；點進電腦頁，離線時顯示開機鈕）、電腦控制卡（`PcControlCard`，喇叭／麥克風／亮度滑桿，離線時顯示開機鈕）。下排：左邊一張高的番茄鐘卡（圓環含時間與狀態在上，輪數與按鈕在下；點進番茄鐘設定畫面）；右邊上為日曆條（`CalendarCard`，只顯示下一筆未結束行程，點了開日曆畫面），下為快速啟動前 3 個 App 加一顆電源磚（一列 4 格，內容較小；點卡片空白處進應用頁，電源磚開 PC 電源選單） |
| 1 | 電腦 | 左欄上下兩張卡（3:2）：上為狀態（無卡片底，詳細版 `PcDial`：CPU 附時脈 MHz、RAM 附已用量、GPU 附溫度、LAN 下行／上行，中央為 CPU 溫度），下為電腦資訊卡（`PcInfoCard`：名稱、CPU、GPU、RAM、系統，資料來自 `pc.info`）；右欄為喇叭、麥克風（點圖示靜音）、亮度滑桿（`PcLevelSliders`，與首頁卡片共用），巨集與電源磚排成兩欄（3 個巨集時為 2×2），電源磚開 PC 電源選單 |
| 2 | 應用 | 快速啟動（只送 id，實際路徑在桌面端）；格子最後一格是電源磚 |
| 3 | 模組 | 左右分欄（寬度 2:3）：左邊列出已連接的模組，右邊顯示選中模組的詳情與韌體更新；沒有模組時右邊顯示提示 |
| 4 | 其他功能 | 圖示格（排版同應用頁）：天氣、日曆、設定、番茄鐘設定；點格子開 App 畫面 |

- **頂列**：左 = 時鐘 + 日期（電源選單由各頁的電源磚開啟）；右 = 同一個外框內的 Wi-Fi（或 LAN）與 PC 圖示（PC 在線時亮燈、開機中閃爍）。
- **指示點**：右緣垂直的頁面指示點（`PageDots.qml`，寬 `Theme.dotsW` 20px，目前頁為拉長的 pill），可點擊跳頁；上下滑換頁並循環（`LoopPages.qml`）。沒有導覽列。
- **App 畫面**（`ScreenStack.qml` + `AppScreen.qml`）：天氣、日曆、番茄鐘、系統設定是從右側滑入、蓋在頁面上的全螢幕畫面（狀態列保持），上方有 52px 標題列（返回箭頭、圖示、標題）。返回箭頭、往右滑（水平 >= 80px 且明顯大於垂直位移）或 `Alt+Left`（dev）退出一層，回到進來的那一頁。同一時間只有一個畫面。
  - 內容約定：畫面內容元件可提供 `topInset`、`screenTitle`、`screenIcon`、`back()`（回傳 `true` = 已自行消化返回，例如設定子頁先退回清單）；`ScreenStack` 把 `topInset` 設為 `Theme.gap`。
  - 手勢優先：會自己處理水平拖曳的控制項設 `blocksSwipeBack: true`（目前只有 `RbSlider`），`ScreenStack` 以按下位置所在的項目及祖先判斷，命中就不當成返回。
  - 入口：其他功能頁的磚（`OthersPage.qml`）、首頁天氣卡 / 番茄鐘卡、狀態列 Wi-Fi 圖示（設定 > 網路）、日曆提醒的「開啟日曆」。彈窗層級高於畫面（畫面 z=50、狀態列 z=60、彈窗 90–110），所以設定裡的選擇 / 確認彈窗不會被蓋住。
  - 系統設定畫面和模組頁一樣是左右分欄的卡片：左為 64px 寬的分類圖示列（八個一次全顯示，目前分類以底色標示），右為該分類內容；預設「網路」。授權全文在右卡片內推入，返回 / 右滑先退回清單；標題列顯示「設定 - 目前頁面名稱」。「關於」頁頂端是主題色的 SVG logo（`images/riserbot-logo.svg`，與 `00_Image/logo/` 同一份；程式把 `#111` 換成 `primary`，Pi 需 `qt6-svg-plugins`）。
  - 設定分類順序：網路、天氣、日曆與通知、電腦、外觀、系統、關於、授權（`--section 0-7`）；網路分類（`SettingsNetwork.qml`，狀態列 Wi-Fi／LAN 圖示直接開啟）掃描、連接、忘記 Wi-Fi，密碼用 `WifiPasswordDialog.qml`（蓋滿 stage，開著時右滑不返回）與可重用的 `OnScreenKeyboard.qml`（按鍵資料在 `qml/KeyboardLayout.js`，測試 `tests/tst_keyboard.qml`）；mock 密碼 `00000000` 回密碼錯誤；番茄鐘設定是獨立的畫面。外觀分類另有時鐘排版與字體（`appearance.clockLayout`、`appearance.clockFont`），含即時預覽。授權頁（`SettingsLicenses.qml`）依 `settings/LicenseData.js` 列出 GPL 系列軟體（Mongoose、Qt）、字型與圖示，點開顯示全文；全文打包進 qrc（`CMakeLists.txt` 的 `RB_LICENSE_FILES`，軟體授權在 `frontend/licenses/`，字型在 `fonts/licenses/`），由 `Settings.licenseText()` 讀取。新增套件或資源時在 `LicenseData.js` 加一筆並附授權全文。
- **日曆提醒**：行程在 `calendar.remind` 分鐘內開始時，蓋在目前頁面上的彈出視窗（略過 / 開啟日曆）。
- **設計系統（Material 3）**：`qml/theme/Theme.qml` 是唯一來源——色彩角色（`primary`、`secondaryContainer`、`surface`、`surfaceContainer*`、`outline*`、`error` 與對應文字色 `ink*`）、形狀（`shapeXs…shapeFull` = 4 / 8 / 12 / 16 / 28 / 全圓）、字級（`labelS…headlineS`）、state layer（`statePressed` 10%、`stateDisabled` 38%）、動畫（`durShort` / `durMedium`、`easeStandard`）。
  - 「on-X」色彩角色在 Theme 叫 `inkX`：QML 把 `onX` 形式的屬性名當 signal handler，`Theme.onSurface` 會變黑色。
  - 9 個 accent × 深 / 淺的整組角色色由 `scripts/gen_palette.py`（material-color-utilities 的 Python 移植 `materialyoucolor`）離線產生 `qml/theme/Palette.js`，並檢查文字對比 ≥ 4.5:1；白、黑為灰階（白：深色近白、淺色中灰；黑：相反）。換 seed 或調色後重新執行腳本並提交產物。
  - 元件：`Rb*` 與 `Card`、`PageDots`、`DialogSurface` 都由 Theme 角色繪製；Qt Quick Controls 的 Material 樣式（`QQuickStyle::setStyle("Material")`）只提供按鈕 / 開關 / 滑桿的互動行為，外觀不用它內建的陰影層（CM4 效能）。立體感一律用 tonal 疊色，不用即時陰影、`MultiEffect`。
  - 彈窗（`ConfirmDialog`、`PickerDialog`、`ReminderPopup`）與快捷選單維持「stage 內的覆蓋 Item」，不用 `Popup`：`Popup` 在視窗 overlay 層，不吃 stage 的縮放，非 800×480 面板會跑位。共用外觀在 `DialogSurface.qml`（scrim + 28 圓角表面 + 標題）。
  - 卡片標題為卡片內文字（`Card.titleColor`），不再有彩色標籤；不使用 `Font.Medium` 等非標準字重（可變字型 Google Sans Flex 在 Qt 內渲染會出現重疊輪廓）。
- 版面是 800×480（5:3）的 stage，依 `min(寬/800, 高/480)` 縮放置中；800×480 螢幕為 1:1。卡片與按鈕為 M3 圓角。

## 4. 視覺與資源

- **主題**（`qml/theme/Theme.qml`）：外觀 > 模式 暗 / 亮 / 自動（跟系統設定的夜間時段）；主題色 9 色 = 紅橙黃綠藍靛紫 + 白 + 黑，色票 `Theme.swatches`（name + preview），實際角色色來自 `Palette.js`（見上方設計系統）。
- **字體**（`fonts/`，建置時複製到 exe 旁）：內文 Google Sans Flex（OFL 1.1，可變字型；中文 fallback 系統 Noto Sans TC，Pi 需 `apt install fonts-noto-cjk`）；全部文字（含數字）統一用此字型；圖示 Material Symbols Rounded（Apache 2.0，靜態子集 `MaterialSymbolsRounded.ttf`）。授權檔在 `fonts/licenses/`。首頁時鐘另有 5 種字體（`Theme.clockFonts`）：Google Sans Flex、TRS Million（LCD 點矩陣，像素點陣風，CC0，檔案 `TRSMillion-Regular.otf`）、Press Start 2P、Aldrich、Bungee，皆 OFL 1.1（TRS Million 是 CC0），授權檔在 `fonts/licenses/`。全部使用標準字重。
- **全螢幕排版與換頁**：頁面填滿 800×480（右側讓出指示點 `Theme.dotsW`），各頁自行以 `Theme.insetTop`／`insetBottom` 內縮（避開狀態列）。頂端為 Android 風格狀態列（`Theme.statusBarH` 32px，比 `surface` 深的底色、底部 1px `outlineVariant` 分隔線，文字與圖示用 `inkSurface`）：左 = 時鐘、日期（首頁時隱藏，因為首頁的時鐘卡已有；從首頁開 App 畫面時會重新出現），右 = Wi-Fi／LAN（點開設定 > 網路）、PC 狀態（亮 = 線上、閃爍 = 喚醒中、暗 = 關機；點開電腦頁）。頁面由 `LoopPages.qml` 承載，上下滑動切頁並循環（最後一頁往下接回第一頁，放手後 260ms OutCubic 吸附，輕撥最多跨一頁）。`QuickMenu.qml`（PC 電源選單：開機 / 關機 / 重新啟動 / 睡眠 / 登出 / 鎖定；關機、重新啟動、睡眠、登出依「確認電源操作」先確認）由首頁、電腦頁與應用頁的電源磚（`PowerTile.qml`，即 `TileButton`；PC 離線時仍可按，用來開機）開啟，是置中的 M3 對話框，背景變暗（scrim 50%）。
- **圖示**：`Icon.qml` 只負責顯示，頁面寫 `name: "home"`；名稱對 Material Symbols 的對照在 `scripts/icons.json`，由 `scripts/gen_icons.py` 產生字型子集 `fonts/MaterialSymbolsRounded.ttf` 與字元表 `qml/components/IconGlyphs.js`。`wifi-0..3` 對應 `wifi_off` / `network_wifi_1_bar` / `network_wifi_2_bar` / `wifi`，`lan` 為有線。要加圖示：在 `icons.json` 加一行，重新下載來源字型（Apache 2.0，github.com/google/material-design-icons `variablefont/`，放 `build/_dl/`，不進版控）後執行腳本，提交產物。
- **多語系**：QML 字串用英文 `qsTr()`；zh_TW 由 `i18n/riserbot_zh_TW.ts` → `.qm`（編進資源）。新增字串後 `lupdate qml -ts i18n/riserbot_zh_TW.ts`、補翻譯、重新建置。日期時間用 `QLocale`。

## 5. 目錄

```
device/frontend/
├─ CMakeLists.txt
├─ src/        ViewModel、MockBackend、LocaleManager、main.cpp
├─ qml/        Main.qml、Clock.qml、theme/、components/、pages/、settings/
├─ fonts/      字型與授權
├─ i18n/       riserbot_zh_TW.ts（英文是原始字串）
└─ scripts/    dev.ps1（建置執行）、shot.ps1（截圖）、check.ps1（截圖矩陣 + QML 警告 + 色碼 lint）、gen_palette.py / gen_icons.py（產生 Palette.js、圖示子集）
```

## 6. 狀態與待辦

| 項目 | 狀態 |
|---|---|
| 五頁、其他功能、四個 App 畫面、浮層、設定、主題、多語系、mock 後端 | 完成（PC 上以截圖驗證） |
| Material 3 外觀（色彩、元件、圖示、彈窗） | 完成（PC mock 以 `scripts/check.sh` 截圖矩陣與 lint 驗證；Pi 實機未驗證） |
| 首頁時鐘（5 字體，只有橫排，`ClockWeatherCard`）、設定 > 外觀 > 時鐘 | 完成（PC mock 以 `scripts/check.sh` 截圖矩陣驗證；Pi 實機未驗證） |
| 設定項「只存值、尚無實際效果」 | `weather.interval`、`calendar.sound / sync / google / outlook`、`pomodoro.sound`、`system.brightness / nightDim`、`pc.wakeRetries / wakeTimeout` 等，等 riserbotd 實作後才有作用 |
| 登出 / 鎖定 | 只送指令（`pc.logout`、`pc.lock`），等桌面端實作 |
| Pi 實機（800×480 DSI 螢幕、觸控、效能） | 未驗證，M0 |
| `RiserbotClient`（QLocalSocket）取代 MockBackend | 已實作（PC） |
| 交叉編譯 aarch64、systemd service | M0 / M1 |

## 7. 風險

- Pi 的 apt Qt 若低於 6.8：`CMakeLists.txt` 只要求 6.5，需實測。
- 4x MSAA、半透明卡片在 Pi 上吃 GPU，掉幀時先關 MSAA 或把卡片改不透明。
- 螢幕規格、供電（GPIO 5V）與橫放設定見 [plan.md](plan.md) §3.1。
