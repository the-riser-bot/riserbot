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
| 0 | 首頁 | 四窗：左上今日天氣（右上小按鈕重新整理）、右上 PC 狀態、左下番茄鐘、右下快速啟動前 3 個 App。左欄窄、右欄寬（| `--dialog 1|2|3|4` | 開範例浮層（選擇、確認、快捷選單、模組韌體更新） |:3）。點窗口進對應頁：天氣 → 天氣頁、PC → 電腦頁、番茄鐘 → 設定 > 番茄鐘、快速啟動 → 應用頁 |
| 1 | 天氣 | 左：今日天氣（置中）+ 重新整理；右：未來 5 天（狀況、最低 / 最高、溫差條） |
| | `--dialog 1|2|3|4` | 開範例浮層（選擇、確認、快捷選單、模組韌體更新） | | 電腦 | 狀態曲線；音量、亮度、巨集；睡眠 / 重新啟動 / 關機（依「確認電源操作」先確認） |
| 3 | 應用 | 快速啟動（只送 id，實際路徑在桌面端） |
| 4 | 日曆 | 7 天行程，依日期分組 |
| 5 | 模組 | 左、右兩個大按鈕對應兩個擴充模組槽，未插入則不可按；點入跳出變暗浮層（`ModuleDialog.qml`）進行韌體更新 |
| 6 | 設定 | Android 式：分類清單 → 子頁（天氣、日曆與通知、番茄鐘、電腦、外觀、系統、關於） |

- **頂列**：左 = 快捷選單（開機 / 關機 / 重新啟動 / 登出 / 鎖定）；中 = 時鐘 + 日期；右 = 同一個外框內的 Wi-Fi（或 LAN）與 PC 圖示（PC 在線時亮燈、開機中閃爍）。
- **底列**：只有圖示的七個頁籤。
- **日曆提醒**：行程在 `calendar.remind` 分鐘內開始時，蓋在目前頁面上的彈出視窗（略過 / 開啟日曆）。
- **背景拼貼**：`BackgroundCollage.qml` 在頁面後面散布貼紙，目前每張都是「框 + 叉叉」佔位；有圖後給該項設 `source`（例如放 `assets/collage/*.png`）即可替換。卡片底色略透明（0.9）讓拼貼透出來。
- 版面是 800×480（5:3）的 stage，依 `min(寬/800, 高/480)` 縮放置中；800×480 螢幕為 1:1。外框全是方形（`Box.qml`）。

## 4. 視覺與資源

- **主題**（`qml/theme/Theme.qml`）：外觀 > 模式 暗 / 亮 / 自動（跟系統設定的夜間時段）；主題色 9 色 = 紅橙黃綠藍靛紫 + 白 + 黑（白、黑會依模式變灰以免和背景同色）；預設亮色 + 藍。
- **字體**（`fonts/`，建置時複製到 exe 旁）：內文 Google Sans Flex（OFL 1.1，可變字型；中文 fallback 系統 Noto Sans TC，Pi 需 `apt install fonts-noto-cjk`）；全部文字（含數字）統一用此字型，已移除 Monobloco 像素字體；圖示 Font Awesome Free 6.5.| `--dialog 1|2|3|4` | 開範例浮層（選擇、確認、快捷選單、模組韌體更新） | solid（字型 OFL、圖示 CC BY 4.0）。授權檔在 `fonts/licenses/`。全部正體標準字重。
- **全螢幕排版與換頁**：頁面填滿 800×480（左側讓出導覽列），各頁自行以 `Theme.insetTop`／`insetBottom` 內縮（避開狀態列）。頂端為 Android 風格狀態列（`Theme.statusBarH` 3| `--dialog 1|2|3|4` | 開範例浮層（選擇、確認、快捷選單、模組韌體更新） |px，深色半透明黑 `rgba(0,0,0,0.78)` 底、白色字）：左 = 快捷功能按鈕、時鐘、日期，右 = Wi-Fi／LAN（點開設定 > 系統）、PC 狀態（亮 = 線上、閃爍 = 喚醒中、暗 = 關機；點開 PC 頁）。左側為垂直圖示導覽列 `NavRail.qml`（寬 `Theme.railW` 56px，位於狀態列下方，深色半透明底，七頁圖示等分高度，由上到下為 行事曆、天氣、Apps、主畫面（預設頁，index 3）、電腦資訊、模組、設定，目前頁以強調色亮起，點圖示以最短路徑跳頁）；頁面由 `LoopPages.qml` 承載於導覽列右側，上下滑動切頁並循環（最後一頁往下接回第一頁，放手後 260ms OutCubic 吸附，輕撥最多跨一頁），已取消底邊上滑的頁面選單與頁面點。左上快捷功能 `QuickMenu.qml` 維持原本的直式下拉清單。
- **圖示**：`Icon.qml` 內有「自訂名稱 → Font Awesome 字元碼」對照表，頁面只寫 `name: "home"`；`wifi-0..3` 以圓點加三道弧線自繪，亮到對應訊號層級、其餘弧線變暗（0 級全暗並加斜線），`lan` 為有線。要加圖示：在對照表加一行即可。
- **多語系**：QML 字串用英文 `qsTr()`；zh_TW 由 `i18n/riserbot_zh_TW.ts` → `.qm`（編進資源）。新增字串後 `lupdate qml -ts i18n/riserbot_zh_TW.ts`、補翻譯、重新建置。日期時間用 `QLocale`。

## 5. 目錄

```
device/ui/
├─ CMakeLists.txt
├─ src/        ViewModel、MockBackend、LocaleManager、main.cpp
├─ qml/        Main.qml、Clock.qml、theme/、components/、pages/、settings/
├─ fonts/      字型與授權
├─ i18n/       riserbot_zh_TW.ts（英文是原始字串）
└─ scripts/    dev.ps1（建置執行）、shot.ps1（截圖）
```

## 6. 狀態與待辦

| 項目 | 狀態 |
|---|---|
| 七頁、浮層、設定、主題、多語系、mock 後端 | 完成（PC 上以截圖驗證） |
| 背景拼貼 | 版型完成，素材待補（目前叉叉） |
| 設定項「只存值、尚無實際效果」 | `weather.interval`、`calendar.sound / sync / google / outlook`、`pomodoro.sound`、`system.brightness / nightDim`、`pc.wakeRetries / wakeTimeout` 等，等 riserbotd 實作後才有作用 |
| 登出 / 鎖定 | 只送指令（`pc.logout`、`pc.lock`），等桌面端實作 |
| Pi 實機（觸控、效能、5-DSI-TOUCH-A 橫放） | 未驗證，M0 |
| `RiserbotClient`（QWebSocket）取代 MockBackend | M1 |
| 交叉編譯 aarch64、systemd service | M0 / M1 |

## 7. 風險

- Pi 的 apt Qt 若低於 6.8：`CMakeLists.txt` 只要求 6.5，需實測。
- 4x MSAA、半透明卡片在 Pi 上吃 GPU，掉幀時先關 MSAA 或把卡片改不透明。
- 螢幕規格、供電（GPIO 5V）與橫放設定見 [plan.md](plan.md) §3.1。
