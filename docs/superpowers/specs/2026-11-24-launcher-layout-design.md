# Pi UI 版面重整：五頁 + 「其他功能」 + App 畫面 — 設計文件

狀態：待確認（2026-11-24）｜範圍：`02_Software_Riserbot/device/frontend`（Qt 6 QML）｜前置：Material 3 改版（分支 `feature/m3-ui`）

## 目的

把 UI 的結構改成像 Android 啟動器：少量頂層頁面 + 指示點，次要功能收進「其他功能」，點進去是 Android App 式的全螢幕畫面，可返回。左側導覽列取消，頁面用滿 800 px 寬。

## 目標

- 頂層頁面由 7 頁縮成 5 頁，順序（上下滑、循環）：
  0 主畫面（預設）→ 1 電腦狀態 → 2 應用程式 → 3 擴充模組 → 4 其他功能 → 回 0。
- 「其他功能」頁排版與應用程式頁相同（圖示格），四格：天氣、日曆、設定、番茄鐘（番茄鐘設定獨立成一格，從設定分類中移出）。
- 點格子開啟 App 畫面：從右側滑入的全螢幕畫面，狀態列保持，下方有標題列（左上返回箭頭 + 圖示 + 標題）。返回箭頭或往左滑退出一層，回到進來的那一頁。
- 左側導覽列移除；改為右緣垂直的指示點（Android 啟動器風格），目前頁亮起，點圓點可跳頁。
- 其他入口也開對應的 App 畫面，退出回原頁：首頁天氣卡 → 天氣；首頁番茄鐘卡 → 番茄鐘設定；狀態列 Wi-Fi 圖示 → 設定 > 系統；日曆提醒「開啟日曆」→ 日曆。首頁 PC 卡 → 電腦狀態頁；首頁快速啟動卡 → 應用程式頁；狀態列 PC 圖示 → 電腦狀態頁。

## 非目標

- 不改首頁各卡片的內容、設定各分類的內容、Material 3 外觀、協定、後端、ViewModel。
- 不改成左右滑換頁（維持上下滑循環，已與使用者確認）。
- 不保存「上次開到哪個畫面」（重啟回主畫面）。
- Pi 實機不在這次驗證。

## 反目標（做出來也算失敗）

- 在設定頁拖滑桿時被當成「往左滑退出」。
- 頁面編號 magic number 散落各處（改完頁數更不易維護）。
- 殘留導覽列的程式碼或版面預留（`NavRail.qml`、`Theme.railW`、`leftMargin: Theme.railW`）。
- 開著 App 畫面時，確認 / 選擇彈窗被畫面蓋住。

## 做法

選擇 **A：畫面堆疊**——App 畫面是蓋在頁面輪播上方的堆疊容器（`ScreenStack`），頁面輪播（`LoopPages`）保持原樣、只剩 5 頁。

不採 B（把 App 畫面塞進輪播當隱藏頁）：輪播要區分「有指示點的頁」與「隱藏頁」，換頁、循環、返回邏輯複雜；且天氣、日曆、設定本來就不是同層級頁面。

## 設計

### 1. 頁面與編號

- `Main.qml` 定義具名常數：`pageHome 0`、`pagePc 1`、`pageApps 2`、`pageModules 3`、`pageOthers 4`；所有 `goTo` / `navigate` 改用常數，不再出現數字。
- `--page 0-4`（原 0-6）。`startPage` 預設 `pageHome`。
- `LoopPages` 不變；`Main.qml` 中它的 `leftMargin: Theme.railW` 改為右側讓出指示點寬度 `Theme.dotsW`（20）。

### 2. 指示點 `PageDots.qml`（新）

- 參數：`count`、`currentIndex`、`signal activated(int)`。右緣垂直置中；圓點 8 px，目前頁為 8×20 的 `primary` 圓角條，其餘 `outlineVariant`；每個圓點的觸控區 32 px 寬 × 28 px 高。
- 放在頁面之上、App 畫面之下；有 App 畫面開著時被蓋住，不另外隱藏。
- 刪除 `NavRail.qml`、`Theme.railW`，狀態列與頁面不再為左側預留空間。

### 3. App 畫面堆疊 `ScreenStack.qml`（新）與 `AppScreen.qml`（新）

- `ScreenStack`（填滿 stage，位於頁面之上、彈窗之下）：
  - `function open(name: string, params: var)`：`name ∈ weather | calendar | settings | pomodoro`；`params` 目前只有 settings 用（`{ section: int }`，直接進某分類）。
  - `function back()`：退一層；`readonly property bool active`（是否有畫面開著）。
  - 開啟 / 關閉動畫：由右側滑入 / 滑出，`Theme.durMedium`、`Theme.easeStandard`；同一時間只存在一個 App 畫面（再次 `open` 取代目前畫面）。
- `AppScreen`（每個畫面的外框）：頂端讓出狀態列高度，下方 52 px 標題列（返回 `IconButton`、`icon`、`title`），再下方為內容區；`property string title`、`property string icon`、`property var backHandler`（可選：回傳 `true` 表示已消化返回，用於設定的兩層）。
- 四個畫面內容：天氣 = 現有 `WeatherPage` 內容；日曆 = `CalendarPage` 內容；設定 = `SettingsPage`（分類清單 → 子頁）；番茄鐘 = 現有 `SettingsPomodoro` 內容。
- 設定的兩層：`AppScreen` 的標題列負責顯示目前層級（清單層「設定」、子頁層為分類名稱）；`SettingsDetail` 現有的返回 + 標題列移除，改由 `AppScreen` 提供；子頁返回先退到清單（`backHandler`），清單層返回才關閉畫面。
- 返回手勢：整個畫面區域水平往左滑（位移 ≥ 80 px 且水平位移 > 2 × 垂直位移，放手時觸發）退一層；**滑桿與其他會拖曳的控制項優先**（它們已持有手勢時不觸發返回）；實作者驗證 `DragHandler`（返回）與 `Slider`（拖曳）的手勢競爭，不可誤退。
- 層級：頁面（0）＜指示點＜`ScreenStack`（50）＜既有浮層（提醒 90、選單 95、選擇 100、模組 105、確認 110），因此確認 / 選擇彈窗開在 App 畫面之上。

### 4. 其他功能頁 `OthersPage.qml`（新）

- 版面與 `AppsPage` 相同：外框為 `Card`（標題「其他」），內為 5 欄格狀的圓角磚，每格圖示 + 名稱；磚的樣式沿用 `AppsPage`（`Box`、`Theme.shapeLg`、按壓色）。
- 四格依序：天氣（`partly`）、日曆（`calendar`）、設定（`gear`）、番茄鐘（`timer`）；點擊發 `signal openScreen(string name)`。
- 為避免兩頁各複製一份磚的外觀，把 `AppsPage` 內的磚抽成共用元件（例如 `TileButton.qml`），兩頁共用（實作者決定名稱與抽法）。

### 5. 入口與資料流

- `Main.qml`：`goTo(page)` 只切頁；新增 `openScreen(name, params)` 轉給 `ScreenStack.open`。
- 首頁：`HomePage.navigate(page)` 保留給切頁；新增 `signal openScreen(string name)`（天氣卡 → `weather`，番茄鐘卡 → `pomodoro`）。
- 狀態列 Wi-Fi 圖示 → `openScreen("settings", { section: <系統的分類編號> })`；PC 圖示 → `goTo(pagePc)`。
- `ReminderPopup.openCalendar` → `openScreen("calendar")`。
- 設定分類由 7 項變 6 項（天氣、日曆與通知、電腦、外觀、系統、關於）；`--section` 的編號依新順序，`Main.qml` 內改用具名對照，不再寫死 `5`。

### 6. 開發與驗證工具

- `--page 0-4`；新增 `--screen weather|calendar|settings|pomodoro`（啟動即開該畫面，`settings` 可搭配 `--section`）。
- `check.ps1` 矩陣：頁面 0–4 × 深 / 淺 × zh_TW / en；四個 App 畫面 × 深 / 淺 × zh_TW / en；設定各分類（`--screen settings --section n`）× 深 / 淺；在 App 畫面開著時開確認 / 選擇彈窗（`--screen settings` + `--dialog 1|2`）；既有 accent、彈窗、1280×720 項目保留，首頁與 App 畫面加 1280×720。

### 7. 文件與翻譯

- 更新 `docs/frontend-plan.md`（頁面表、導覽列段落改為指示點 + 畫面堆疊、目錄）、`docs/history.md`（決策與驗證；Pi 未驗證）。
- 新字串（「其他」等）一律 `qsTr()`，更新 `riserbot_zh_TW.ts`。
- 既有已定案的規則不變：頁面標題沿用已翻譯的「天氣」「日曆」「設定」「番茄鐘」字串。

## 限制

- 沿用 M3 改版的所有限制（Qt 6.5 以上、不增加依賴、不用即時陰影、彈窗不用 `Popup`、不使用 `Font.Medium`）。
- 一項完成一個 commit；行為改變時同一次改動更新對應文件。
- 驗證環境為 PC mock（Qt 6.8.3 MinGW）；Pi 實機不驗證，如實記錄。

## 留給實作者決定

- `ScreenStack` 內部用 `StackView` 還是自己的 `Item` + 動畫。
- 返回手勢的實作（`DragHandler` 與 `Slider` 的優先順序驗證方式）。
- 指示點的觸控區域與動畫細節。
- 磚元件的命名與抽法。
- 設定「清單層」的標題字樣與子頁標題的綁定方式。
- 其他功能頁在分類磚之外，是否顯示簡短狀態文字（預設不顯示）。

## 實作順序（每項一個 commit，每項完成時 App 都能正常運作）

1. `ScreenStack` / `AppScreen` + 天氣、日曆畫面（含返回與左滑）；此時頁面輪播仍是舊的 7 頁，兩種入口並存。
2. 設定畫面（兩層返回、滑桿手勢優先）與番茄鐘畫面（番茄鐘設定自設定分類移出）。
3. `OthersPage` 與磚元件抽出（`AppsPage` 共用）。
4. 頁面輪播改為 5 頁（具名頁面常數、`--page 0-4`）、`PageDots`、刪除 `NavRail` / `railW`，所有入口（首頁卡片、Wi-Fi 圖示、提醒）改接新結構，舊的天氣 / 日曆 / 設定頁自輪播移除。
5. `--screen` 開發選項、`check.ps1` 矩陣、文件與翻譯、最終驗證。
