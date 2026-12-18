# riserbot-frontend（C++17 + Slint 1.18，MVVM）

> 對應 [plan.md](plan.md) §3.3、F1–F11｜螢幕 800×480 DSI｜PC 開發版（mock 後端）可執行｜開發細節與新增功能步驟見 `riserbot-frontend` 的 `docs/ui-guide.md`

## 1. 在 PC 執行

需求：CMake 3.21+、Ninja、Slint C++ SDK 1.18（預編譯包；沒有時 CMake 會從原始碼編譯 Slint，需要 Rust）。

Linux／WSL：

```bash
git clone --recursive https://github.com/the-riser-bot/riserbot-frontend.git
cd riserbot-frontend
export SLINT_DIR=/path/to/slint-sdk              # 選填：預編譯 SDK 解壓目錄
scripts/dev.sh                                   # 建置並執行
scripts/dev.sh -- --lang zh_TW                   # -- 之後的參數交給程式
scripts/dev.sh -n                                # 只建置
scripts/shot.sh build/a.png --screen weather     # 截圖檢查
scripts/check.sh                                 # ctest + 全部畫面雙語截圖
```

Windows（PowerShell + MSVC，SDK 預設路徑 `C:/Tools/slint-sdk`）：

```powershell
powershell -File scripts/build.ps1 -Sdk C:/Tools/slint-sdk
.\build\windows\riserbot-frontend.exe --lang en
```

常用參數：`--lang en|zh_TW`、`--section 0..7`、`--screen weather|calendar|settings|pomodoro|debuglog|pc|apps|modules|others`、`--quick`、`--dialog power|confirm|password`、`--backend socket[=path]`（預設 `mock`）、`--snapshot <png>`（離屏截圖）、`--settings <json>`。

## 2. 分層（MVVM）

```
src/view/**/*.slint  View（Pi 與 PC 共用）
  │  讀 viewmodels.slint 的 XxxVM in 屬性 / 觸發 callback
  ▼
src/viewmodel/*ViewModel.{h,cpp}  ViewModel
  │  呼叫 IBackend::command() / 接收 listener 快照
  ▼
src/model/  Model（不依賴 Slint）
  ├─ --backend mock（預設）：MockBackend
  └─ --backend socket：SocketBackend（UnixSocket → /run/riserbot/frontend.sock，NDJSON）
```

- 換後端時 `.slint` 與 ViewModel 不用改。Slint global 命名為 `XxxVM`，C++ 類別為 `XxxViewModel`（避免與 Slint 產生的標頭檔同名衝突）。
- 純 View 狀態（目前頁、開啟畫面、Quick panel、設定分類、對話框開關）留在 Slint（`nav.slint`、`picker.slint`、`dialogs.slint`），不經過 C++；需要編輯的字串（如 Wi-Fi 密碼）由 `TextEntryViewModel` 保管。
- 狀態一律傳代碼，文字由 `.slint` `@tr("...")` 翻譯；唯一例外是天氣 `description`（riserbotd 依 WMO code 與語言產生）。
- 設定鍵名對應 riserbotd 的 `config.json`（如 `pomodoro.focus`、`appearance.mode`）。

## 3. 畫面與設計系統

| 索引 | 頁面 | 重點 |
|---|---|---|
| 0 | 主畫面（預設） | 左右兩欄（1:2）。左欄：時鐘＋天氣卡在上（點進天氣畫面）、下一個行程卡在下（點進日曆畫面）；右欄：番茄鐘卡（倒數圓環＋狀態與按鈕，點進番茄鐘設定）在上，快速啟動（前 3 個 App 加電源磚）在下 |
| 1 | 電腦 | 左欄為詳細電腦狀態與電腦資訊卡（`pc.info`）；右欄為喇叭、麥克風（點圖示靜音）、亮度滑桿（放開手指才送值）與巨集／電源磚 |
| 2 | 應用 | 快速啟動格（只送 id，實際路徑在桌面端）；最後一格為電源磚 |
| 3 | 模組 | 左右分欄：左邊列出已連接模組，右邊顯示選中模組詳情與韌體更新 |
| 4 | 其他功能 | 圖示格：天氣、日曆、番茄鐘、設定、除錯記錄 |

- **下拉快速面板**（`QuickPanel`）：從頂端 48px 內往下滑開啟；包含與 riserbotd 的連線狀態、IP、日期時間、設定齒輪、Pi 背光滑桿、六顆快捷按鈕（網路、深色模式、夜間減光、PC 電源、首頁、靜音）及 PC 音量／麥克風／亮度滑桿。
- **離線橫幅**：後端斷線時底部顯示紅色橫幅。
- **換頁與 App 畫面**：底邊水平頁面指示點＋左右滑動換頁（`SwipeGestureHandler`）；天氣、日曆、番茄鐘設定、系統設定、除錯記錄為蓋在頁面上的全螢幕畫面。
- **設計系統（Material 3）**：色彩、形狀、字級由 `src/view/theme.slint` 與 `src/view/generated/palette.slint` 統一提供；不使用即時陰影，立體感以 tonal 疊色呈現。
- **版面**：設計尺寸 800×480（5:3），其他尺寸依比例縮放。

## 4. 視覺、共用資源與多語系

- **共用資源（`external/ui-common`）**：`riserbot-ui-common` 只放純資料與產生腳本（`data/palette.json`、`data/glyphs.json`、`fonts/`、`scripts/`），不含任何 Qt 或其他框架程式碼。更新 submodule 後在 `riserbot-frontend` 執行 `node scripts/gen-theme.js`，會產生 `src/view/generated/palette.slint`、`src/view/generated/icons.slint` 與 `src/viewmodel/generated/icons.h`。
- **主題與色票**：外觀 > 模式（暗 / 亮 / 自動）；9 個主題色（紅橙黃綠藍靛紫 + 白 + 黑）由 `riserbot-ui-common` 的 `scripts/gen_palette.py` 產生。
- **字體**：內文 `GoogleSansFlex.ttf`（OFL 1.1）與圖示 `MaterialSymbolsRounded.ttf`（Apache 2.0，子集）來自 `external/ui-common/fonts/`；Pi 需安裝 `fonts-noto-cjk` 作為中文 fallback。首頁時鐘另有 5 種字體放在 `fonts/`（授權在 `fonts/licenses/`）。
- **多語系**：`.slint` 字串使用 `@tr("...")`，翻譯來源為 `i18n/riserbot_zh_TW.ts`，由 `scripts/gen-i18n.js` 產生 `.po` 並透過 `SLINT_BUNDLE_TRANSLATIONS` 編進執行檔（**目前 `.po` 與中文字型尚未移植完成，`@tr()` 暫顯示英文**）。
- **授權**：Slint 以 GPL-3.0 授權使用，本專案亦以相同條款開源。第三方字型與圖示授權見 `licenses/`、`fonts/licenses/` 與 `external/ui-common/fonts/licenses/`。

## 5. 目錄

```
riserbot-frontend/
├─ CMakeLists.txt
├─ src/
│  ├─ view/        .slint 畫面（theme、components/、pages/、generated/）
│  ├─ viewmodel/   C++ ViewModel 與 viewmodels.slint
│  ├─ model/       IBackend、MockBackend、SocketBackend、UnixSocket、Json、DebugLog（無 Slint）
│  ├─ util/        TimeFormat、LocalIp、I18n
│  └─ main.cpp     組裝 Model、ViewModel、View
├─ external/       submodule：contracts（協定 schema）、ui-common（配色、圖示、共用字型）
├─ fonts/          時鐘字型與授權
├─ i18n/           riserbot_zh_TW.ts 與產生的 .po
├─ test/           tst_mockbackend、tst_json、tst_socketbackend、ui_check（Slint testing backend）
└─ scripts/        dev.sh、build.ps1、shot.sh、check.sh、deploy.sh、gen-theme.js、gen-i18n.js
```

## 6. 狀態與待辦

| 項目 | 狀態 |
|---|---|
| 五頁、App 畫面（含除錯記錄）、Quick panel、對話框、設定、主題與強調色、時鐘字型、mock 後端 | 完成（PC mock）；漸層倒數環只確認編譯，尚未看過實機畫面 |
| `SocketBackend`（Unix socket + NDJSON）、mock 設定持久化 | 完成，但僅對測試內假 riserbotd 驗證（Windows `AF_UNIX`），尚未接過真的 riserbotd |
| 翻譯（`.po`）、中文字型、`locale` 切換 | 保留待移植，目前 `@tr()` 顯示英文 |
| 設定項「只存值、尚無實際效果」 | `weather.interval`、`calendar.sound`、`pomodoro.sound`、`system.brightness`、`system.nightDim`／`nightFrom`／`nightTo`（僅 `appearance.mode = auto` 讀夜間時段）、`locale` |
| Pi 實機（800×480 DSI、`linuxkms`、`scripts/deploy.sh`） | **尚未在 CM4 實機驗證** |
| systemd service | 未做 |
