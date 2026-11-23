# riserbot-ui（Qt 6 Quick，C++ ViewModel）

> 對應 [plan.md](plan.md) §3.3、F1–F7｜螢幕 Waveshare 5-DSI-TOUCH-A，改用 800×480｜PC 開發版（mock 後端）可執行

## 1. 執行（Windows PC）

需求：Qt 6.5+（已用 6.8.3 MinGW 64-bit 驗證）、Qt 附的 CMake 與 Ninja。預設路徑 `C:\Compiler\Qt`，不同請設 `RISERBOT_QT_ROOT` / `RISERBOT_QT_VER`。

```powershell
cd 0| `--dialog 1|2|3|4` | 開範例浮層（選擇、確認、快捷選單、模組韌體更新） |_Software_Riserbot\device\ui
.\scripts\dev.ps1                       # 建置並執行
.\scripts\dev.ps1 --lang en --page 1    # 參數直接接在後面
.\scripts\dev.ps1 -NoRun                # 只建置
.\scripts\shot.ps1 -Page 1 -Out build\x.png -Extra "--theme,dark"   # 截圖檢查
```

也可以用 Qt Creator 開 `CMakeLists.txt`（Desktop Qt 6.8.3 MinGW kit）。

| 參數 | 說明 |
|---|---|
| `--lang zh_TW\|en` | 語言（預設 zh_TW） |
| `--page 0-6` / `--section 0-6` | 起始頁 / 直接進設定分類 |
| `--dialog 1|2|3|4` | 開範例浮層（選擇、確認、快捷選單、模組韌體更新） |\|2\|3` | 開範例浮層（選擇、確認、快捷選單） |
| `--theme dark\|light\|auto`、`--accent <色名>`、`--remind <分>` | 只影響這次執行 |
| `--offline`、`--lan`、`--focus` | mock：PC 關機 + 斷網、插網路線、開始番茄鐘 |
| `--fullscreen`、`--screenshot <png>` | 全螢幕；存圖後離開 |

快捷鍵（mock）：`F11` 全螢幕、`Esc` 還原、`Ctrl+L` 語言、`Ctrl+O` PC 開 / 關機、`Ctrl+N` 斷網、`Ctrl+E` 插拔網路線、`Ctrl+M` 插拔左側模組、`Ctrl+Shift+M` 插拔右側模組。

## | `--dialog 1|2|3|4` | 開範例浮層（選擇、確認、快捷選單、模組韌體更新） |. 分層（MVVM）

```
qml/  View（Pi 與 PC 共用）            import RiserBot
  │  Q_PROPERTY / Q_INVOKABLE
  ▼
src/*ViewModel.h  ViewModel            QML_SINGLETON：Pomodoro、Weather、Calendar、Pc、Network、Launcher、Modules、Settings、LocaleManager
  │  setXxx()（後端寫入）  commandRequested(type, args)（UI 指令）
  ▼
資料來源
  ├─ 現在：MockBackend（QML 名稱 Dev）
  └─ M1：RiserbotClient（QWebSocket → ws://localhost:8000/ws/ui），呼叫同一組 setXxx()
```

- 換後端時 QML 與 ViewModel 不用改。`Dev` 只在 mock 用（`Main.qml` 的快捷鍵），Pi 版要給空實作或移除。
- `RB_SINGLETON`：QML 與 C++ 共用同一個實例。**建構子不可有預設引數**，否則 Qt 優先用建構子，QML 會拿到第二個實例。
- 狀態一律傳代碼，文字由 QML `qsTr()` 翻譯；唯一例外是天氣 `description`（OpenWeather 依語言回傳）。
- 設定：`Settings.values["分類.鍵"]` 讀、`Settings.set(key, value)` 寫，鍵名對應 riserbotd 的 `config.json`；PC 版另用 QSettings 保存。

## 3. 畫面

| 索引 | 頁面 | 重點 |
|---|---|---|
| 0 | 首頁 | 四窗：左上今日天氣、右上 PC 狀態、左下番茄鐘、右下快速啟動前 3 個 App（卡片右上角有 PC 電源選單按鈕）。左欄窄、右欄寬（| `--dialog 1|2|3|4` | 開範例浮層（選擇、確認、快捷選單、模組韌體更新） |:3）。點窗口進對應頁：天氣 → 天氣頁、PC → 電腦頁、番茄鐘 → 設定 > 番茄鐘、快速啟動 → 應用頁 |
| 1 | 天氣 | 左：今日天氣（置中）+ 重新整理；右：未來 5 天（狀況、最低 / 最高、溫差條） |
| | `--dialog 1|2|3|4` | 開範例浮層（選擇、確認、快捷選單、模組韌體更新） | | 電腦 | 狀態曲線；音量、亮度、巨集；睡眠 / 重新啟動 / 關機（依「確認電源操作」先確認） |
| 3 | 應用 | 快速啟動（只送 id，實際路徑在桌面端） |
| 4 | 日曆 | 7 天行程，依日期分組 |
| 5 | 模組 | 左、右兩個大按鈕對應兩個擴充模組槽，未插入則不可按；點入跳出變暗浮層（`ModuleDialog.qml`）進行韌體更新 |
| 6 | 設定 | Android 式：分類清單 → 子頁（天氣、日曆與通知、番茄鐘、電腦、外觀、系統、關於） |

- **頂列**：左 = 時鐘 + 日期（電源選單已移到「快速啟動」卡片的電源按鈕）；右 = 同一個外框內的 Wi-Fi（或 LAN）與 PC 圖示（PC 在線時亮燈、開機中閃爍）。
- **導覽列**：左側 M3 Navigation Rail，七個頁籤（圖示 + 小標籤，目前頁有 pill 指示器）。
- **日曆提醒**：行程在 `calendar.remind` 分鐘內開始時，蓋在目前頁面上的彈出視窗（略過 / 開啟日曆）。
- **設計系統（Material 3）**：`qml/theme/Theme.qml` 是唯一來源——色彩角色（`primary`、`secondaryContainer`、`surface`、`surfaceContainer*`、`outline*`、`error` 與對應文字色 `ink*`）、形狀（`shapeXs…shapeFull` = 4 / 8 / 12 / 16 / 28 / 全圓）、字級（`labelS…headlineS`）、state layer（`statePressed` 10%、`stateDisabled` 38%）、動畫（`durShort` / `durMedium`、`easeStandard`）。
  - 「on-X」色彩角色在 Theme 叫 `inkX`：QML 把 `onX` 形式的屬性名當 signal handler，`Theme.onSurface` 會變黑色。
  - 9 個 accent × 深 / 淺的整組角色色由 `scripts/gen_palette.py`（material-color-utilities 的 Python 移植 `materialyoucolor`）離線產生 `qml/theme/Palette.js`，並檢查文字對比 ≥ 4.5:1；白、黑為灰階（白：深色近白、淺色中灰；黑：相反）。換 seed 或調色後重新執行腳本並提交產物。
  - 元件：`Rb*` 與 `Card`、`NavRail`、`DialogSurface` 都由 Theme 角色繪製；Qt Quick Controls 的 Material 樣式（`QQuickStyle::setStyle("Material")`）只提供按鈕 / 開關 / 滑桿的互動行為，外觀不用它內建的陰影層（CM4 效能）。立體感一律用 tonal 疊色，不用即時陰影、`MultiEffect`。
  - 彈窗（`ConfirmDialog`、`PickerDialog`、`ModuleDialog`、`ReminderPopup`）與快捷選單維持「stage 內的覆蓋 Item」，不用 `Popup`：`Popup` 在視窗 overlay 層，不吃 stage 的縮放，非 800×480 面板會跑位。共用外觀在 `DialogSurface.qml`（scrim + 28 圓角表面 + 標題）。
  - 卡片標題為卡片內文字（`Card.titleColor`），不再有彩色標籤；不使用 `Font.Medium` 等非標準字重（可變字型 Google Sans Flex 在 Qt 內渲染會出現重疊輪廓）。
- 版面是 800×480（5:3）的 stage，依 `min(寬/800, 高/480)` 縮放置中；800×480 螢幕為 1:1。卡片與按鈕為 M3 圓角。

## 4. 視覺與資源

- **主題**（`qml/theme/Theme.qml`）：外觀 > 模式 暗 / 亮 / 自動（跟系統設定的夜間時段）；主題色 9 色 = 紅橙黃綠藍靛紫 + 白 + 黑，色票 `Theme.swatches`（name + preview），實際角色色來自 `Palette.js`（見上方設計系統）。
- **字體**（`fonts/`，建置時複製到 exe 旁）：內文 Google Sans Flex（OFL 1.1，可變字型；中文 fallback 系統 Noto Sans TC，Pi 需 `apt install fonts-noto-cjk`）；全部文字（含數字）統一用此字型；圖示 Material Symbols Rounded（Apache 2.0，靜態子集 `MaterialSymbolsRounded.ttf`）。授權檔在 `fonts/licenses/`。全部使用標準字重。
- **全螢幕排版與換頁**：頁面填滿 800×480（左側讓出導覽列），各頁自行以 `Theme.insetTop`／`insetBottom` 內縮（避開狀態列）。頂端為 Android 風格狀態列（`Theme.statusBarH` 32px，`surface` 底色，文字與圖示用 `inkSurface`）：左 = 時鐘、日期，右 = Wi-Fi／LAN（點開設定 > 系統）、PC 狀態（亮 = 線上、閃爍 = 喚醒中、暗 = 關機；點開 PC 頁）。左側為垂直導覽列 `NavRail.qml`（寬 `Theme.railW` 56px，位於狀態列下方，`surface` 底色，七頁等分高度，由上到下為 行事曆、天氣、Apps、主畫面（預設頁，index 3）、電腦資訊、模組、設定；圖示 + 小標籤，目前頁在圖示後方有 `secondaryContainer` pill；點圖示以最短路徑跳頁）；頁面由 `LoopPages.qml` 承載於導覽列右側，上下滑動切頁並循環（最後一頁往下接回第一頁，放手後 260ms OutCubic 吸附，輕撥最多跨一頁）。`QuickMenu.qml`（PC 電源選單：開機 / 關機 / 重新啟動 / 登出 / 鎖定）由首頁與應用頁「快速啟動」卡片右上角的電源按鈕（`IconButton.qml`）開啟，是置中的 M3 對話框，背景變暗（scrim 50%）。
- **圖示**：`Icon.qml` 只負責顯示，頁面寫 `name: "home"`；名稱對 Material Symbols 的對照在 `scripts/icons.json`，由 `scripts/gen_icons.py` 產生字型子集 `fonts/MaterialSymbolsRounded.ttf` 與字元表 `qml/components/IconGlyphs.js`。`wifi-0..3` 對應 `wifi_off` / `network_wifi_1_bar` / `network_wifi_2_bar` / `wifi`，`lan` 為有線。要加圖示：在 `icons.json` 加一行，重新下載來源字型（Apache 2.0，github.com/google/material-design-icons `variablefont/`，放 `build/_dl/`，不進版控）後執行腳本，提交產物。
- **多語系**：QML 字串用英文 `qsTr()`；zh_TW 由 `i18n/riserbot_zh_TW.ts` → `.qm`（編進資源）。新增字串後 `lupdate qml -ts i18n/riserbot_zh_TW.ts`、補翻譯、重新建置。日期時間用 `QLocale`。

## 5. 目錄

```
device/ui/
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
| 七頁、浮層、設定、主題、多語系、mock 後端 | 完成（PC 上以截圖驗證） |
| Material 3 外觀（色彩、元件、圖示、彈窗） | 完成（PC mock 以 `scripts/check.ps1` 截圖矩陣與 lint 驗證；Pi 實機未驗證） |
| 設定項「只存值、尚無實際效果」 | `weather.interval`、`calendar.sound / sync / google / outlook`、`pomodoro.sound`、`system.brightness / nightDim`、`pc.wakeRetries / wakeTimeout` 等，等 riserbotd 實作後才有作用 |
| 登出 / 鎖定 | 只送指令（`pc.logout`、`pc.lock`），等桌面端實作 |
| Pi 實機（觸控、效能、5-DSI-TOUCH-A 橫放） | 未驗證，M0 |
| `RiserbotClient`（QWebSocket）取代 MockBackend | M1 |
| 交叉編譯 aarch64、systemd service | M0 / M1 |

## 7. 風險

- Pi 的 apt Qt 若低於 6.8：`CMakeLists.txt` 只要求 6.5，需實測。
- 4x MSAA、半透明卡片在 Pi 上吃 GPU，掉幀時先關 MSAA 或把卡片改不透明。
- 螢幕規格、供電（GPIO 5V）與橫放設定見 [plan.md](plan.md) §3.1。
