# Pi UI 版面重整（五頁 + 其他功能 + App 畫面）Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 頂層頁面縮成 5 頁（上下滑循環 + 右緣指示點），天氣 / 日曆 / 設定 / 番茄鐘設定改成從「其他功能」頁開啟的 App 畫面（返回箭頭或往左滑退出），移除左側導覽列。

**Architecture:** 頁面輪播 `LoopPages` 不變，只剩 5 頁；新增蓋在輪播上方的 `ScreenStack`（單一 App 畫面，右側滑入）與 `AppScreen`（標題列外框）。天氣 / 日曆 / 設定 / 番茄鐘的既有內容元件原樣當畫面內容，靠一個小「內容約定」（`screenTitle`、`screenIcon`、`back()`、`topInset`）接上外框。

**Tech Stack:** Qt 6.8.3 QML、Qt Quick Controls Material（已用）、PowerShell 驗證腳本。

**Spec:** `docs/superpowers/specs/2026-11-24-launcher-layout-design.md`（前置：分支 `feature/m3-ui` 的 Material 3 改版，本計畫接在它之後）

## Global Constraints

- 沿用 M3 改版的限制：Qt 6.5 以上、不增加依賴、不用即時陰影 / `MultiEffect`、彈窗與選單不用 `Popup`（stage 內 Item）、不使用 `Font.Medium`、顏色一律走 `Theme` 角色（`check.ps1 -Lint` 必須通過）。
- 設定 key 與值不變；不改協定、後端、ViewModel。
- 設計空間 800×480，stage 縮放；彈窗層級：提醒 90、選單 95、選擇 100、模組 105、確認 110（不變）；新增 `ScreenStack` z = 50，狀態列 z = 60。
- 頁面編號用具名常數，程式碼不得再出現 `goTo(<數字>` / `navigate(<數字>`。
- 新字串 `qsTr()` 並更新 `i18n/riserbot_zh_TW.ts`；一項完成一個 commit，commit 訊息結尾加執行環境提供的 attribution 行。
- 指令預設在 `02_Software_Riserbot/device/frontend`（下稱 `UI`），PowerShell；每個 PowerShell 呼叫先 `Set-Location` 到 `UI`（工作目錄不保證保留）。
- 驗證指令：`.\scripts\dev.ps1 -NoRun` 後 `.\scripts\check.ps1`（結束碼 0 = 通過）。這個專案沒有 QML 單元測試框架；本計畫的「測試」= `check.ps1` 截圖矩陣 + QML 警告掃描 + lint，加上明確標示的手動檢查。

## 與 spec 的差異（已決定）

- `--screen` 開發選項與 `check.ps1` 的 App 畫面矩陣提前到 Task 1（每個 task 都需要它驗證），Task 5 只做收尾。
- `SettingsDetail` 自帶標題列的移除延到 Task 4（舊的「設定」分頁在 Task 4 前仍存在，需要它）；Task 2 先加 `showHeader` 屬性，由 `ScreenStack` 設為 `false`。

## Review Focus

1. **往左滑退出 vs 滑桿拖曳**：在設定的滑桿上水平拖曳不得退出畫面。→ Task 2：`RbSlider.blocksSwipeBack` + `ScreenStack` 以按下位置檢查；**無自動化輸入，列為手動檢查**（`dev.ps1` 實際拖滑桿與空白處）。
2. **彈窗在 App 畫面上方**：設定裡開選擇 / 確認彈窗不得被畫面蓋住。→ Task 1、5：`--screen settings --dialog 1|2` 截圖。
3. **設定兩層返回**：子頁返回先回清單，清單層才關閉畫面。→ Task 2：`back()` 邏輯 + dev 快捷鍵 `Alt+Left` 手動走一遍。
4. **頁面編號與導覽列殘留**：`goTo(3` 這類數字、`railW`、`NavRail` 不得殘留。→ Task 4：`check.ps1 -Lint` 新增這兩類掃描。
5. **非 800×480 視窗**：App 畫面、指示點在 1280×720 下位置與比例正確。→ Task 1、4、5：`--size 1280x720` 截圖。

---

### Task 0: 分支與文件

**Files:**
- Commit: `docs/superpowers/specs/2026-11-24-launcher-layout-design.md`、`docs/superpowers/plans/2026-11-24-launcher-layout.md`

- [ ] **Step 1:** 確認目前在 `feature/m3-ui` 且已乾淨建置（`.\scripts\dev.ps1 -NoRun`，結束碼 0）。`git switch -c feature/launcher-layout`（接在 M3 分支之上）。
- [ ] **Step 2:** 只提交上列兩份文件；其他未提交的檔案（`AGENTS.md`、`README*.md`、`docs/plan.md`、`docs/history.md`、`docs/frontend-plan.md` 內的使用者既有改動、`shared/contracts/*.json`）一律不碰、不提交。

---

### Task 1: `ScreenStack` / `AppScreen` + 天氣、日曆畫面 + `--screen`

**Files:**
- Create: `UI/qml/components/ScreenStack.qml`、`UI/qml/components/AppScreen.qml`
- Modify: `UI/qml/pages/WeatherPage.qml`、`UI/qml/pages/CalendarPage.qml`、`UI/qml/Main.qml`、`UI/src/main.cpp`、`UI/CMakeLists.txt`、`UI/scripts/check.ps1`
- Modify: `UI/qml/components/IconButton.qml`（無需改動則不動）

**Interfaces:**
- Produces（內容約定，所有畫面內容元件遵守）：頂層 `Item`，可選屬性 `property int topInset`（內容頂端留白，`ScreenStack` 設為 `Theme.gap`）、`readonly property string screenTitle`、`readonly property string screenIcon`、可選函式 `function back(): bool`（回傳 `true` = 已消化返回，畫面不關閉）。
- Produces `ScreenStack`（`Item`，填滿 stage 狀態列以下）：`required property var picker`、`required property var dialog`；`readonly property bool active`；`function open(name: string, params: var)`，`name ∈ "weather" | "calendar" | "settings" | "pomodoro"`，`params.section`（int，僅 settings，-1 / 缺省 = 清單）；`function back()`。
- Produces `AppScreen`（外框）：`property string title`、`property string icon`、`signal backRequested()`、`default property alias content`；結構 = 不透明 `Theme.surface` 背景 + 52 px 標題列（`IconButton { icon: "chevron-left" }` + `Icon` + `Text`，`Theme.titleL`）+ 內容區。
- Produces 命令列：`--screen weather|calendar|settings|pomodoro`（`startScreen`，`Main.qml` 完成載入後 `open(startScreen, { section: startSection })`）。
- 動畫：開啟由右側滑入、關閉滑出，`Theme.durMedium`、`easing.type: Easing.BezierSpline`、`easing.bezierCurve: Theme.easeStandard`；同一時間只有一個畫面，`open` 再次呼叫取代目前畫面。
- 手勢：`ScreenStack` 內 `DragHandler`（`yAxis.enabled: false`），放手時位移 ≤ -80 px 且 `|dx| > 2|dy|` 呼叫 `back()`；是否被內容控制項攔截的判斷在 Task 2 補（此 task 只有天氣 / 日曆，沒有滑桿）。

- [ ] **Step 1（RED）:** 在 `check.ps1` 加入矩陣：`foreach ($s in 'weather','calendar') × dark/light × zh_TW/en` → `Invoke-Shot "screen-$s-$mode-$lang" @('--screen',$s,'--theme',$mode,'--lang',$lang)`，並加 `home` 與 `--screen weather` 的 1280×720 各一組（深色）。執行 `.\scripts\check.ps1`，預期：失敗（`--screen` 未知選項，exit code 非 0 / 無截圖）。
- [ ] **Step 2:** `main.cpp` 的 `DevOptions` 加 `screen` 選項（值字串，預設空）並以初始屬性 `startScreen` 傳入；`Main.qml` 新增 `property string startScreen: ""`。
- [ ] **Step 3:** 寫 `AppScreen.qml`、`ScreenStack.qml`（內含 weather / calendar 兩個 `Component`，以 `Loader` 載入到 `AppScreen` 內容區；載入後 `item.topInset = Theme.gap`；標題 / 圖示取 `item.screenTitle` / `item.screenIcon`，缺省用畫面名稱對照的預設值；`item.back` 存在時先呼叫，回傳 `true` 就不關閉）。`Main.qml` 把 `ScreenStack` 放在頁面與狀態列之間（`anchors.top: topBar.bottom`、其餘貼齊，`z: 50`），狀態列加 `z: 60`，並把 `picker`、`confirm` 傳入；`startScreen !== ""` 時 `Component.onCompleted` 開啟。
- [ ] **Step 4:** `WeatherPage.qml`、`CalendarPage.qml`：加 `property int topInset: Theme.insetTop`（原先寫死 `Theme.insetTop` 的 `anchors.topMargin` 改用它）、`readonly property string screenTitle: qsTr("Weather")` / `qsTr("Calendar")`、`screenIcon: "partly"` / `"calendar"`；原本在輪播中的行為不變（預設值維持 `Theme.insetTop`）。
- [ ] **Step 5:** `CMakeLists.txt` 加兩個新檔。`.\scripts\dev.ps1 -NoRun; .\scripts\check.ps1 -Lint`，預期：通過；目視 `screen-weather-*`、`screen-calendar-*`（標題列、返回箭頭、內容不與標題列重疊、狀態列仍在上方）與 1280×720 截圖。
- [ ] **Step 6:** 提交。

---

### Task 2: 設定畫面與番茄鐘畫面、滑桿手勢優先

**Files:**
- Modify: `UI/qml/components/ScreenStack.qml`、`UI/qml/components/RbSlider.qml`、`UI/qml/settings/SettingsDetail.qml`、`UI/qml/settings/SettingsList.qml`、`UI/qml/pages/SettingsPage.qml`、`UI/qml/pages/HomePage.qml`、`UI/qml/Main.qml`、`UI/scripts/check.ps1`
- Modify: `UI/i18n/riserbot_zh_TW.ts`（若有新字串）

**Interfaces:**
- Consumes: Task 1 的內容約定與 `ScreenStack.open`。
- Produces（設定新分類順序）：`0 天氣、1 日曆與通知、2 電腦、3 外觀、4 系統、5 關於`；`SettingsPage.openSection(i: int)` 的 `i` 依此順序。番茄鐘不再是設定分類。
- Produces `SettingsPage`：`property int topInset`、`property bool hosted`（為 true 時推入的 `SettingsDetail` 設 `showHeader: false`）、`readonly property string screenTitle`（清單層 `qsTr("Settings")`，子頁層為該子頁 `title`）、`screenIcon`（清單層 `"gear"`）、`function back(): bool`（子頁層 `pop()` 並回傳 `true`，清單層回傳 `false`）。
- Produces `SettingsDetail`：`property bool showHeader: true`（`false` 時不顯示返回 + 標題列，內容區頂端貼齊）、`readonly property string screenTitle: title`、`screenIcon: icon`。
- Produces `RbSlider`：`readonly property bool blocksSwipeBack: true`。
- Produces `ScreenStack` 手勢檢查：按下位置所在的最深層項目及其祖先中，任何一個 `blocksSwipeBack === true` 則本次手勢不觸發返回。
- Produces `HomePage`：`signal openScreen(string name)`；番茄鐘卡點擊 → `openScreen("pomodoro")`（原 `navigate(6, 2)` 移除）。`Main.qml` 把它接到 `screens.open(name)`；狀態列 Wi-Fi 圖示的 `goTo(settingsIndex, 5)` 暫改為開設定畫面並進「系統」：`screens.open("settings", { section: 4 })`。
- 畫面名稱 `pomodoro`：內容為 `SettingsPomodoro {}`（`showHeader: false`，`picker` / `dialog` 由 `ScreenStack` 載入後指定），`screenTitle` 為 `qsTr("Pomodoro")`。
- 開發快捷鍵：`Alt+Left` → `screens.back()`（與其他 mock 快捷鍵並列）。

- [ ] **Step 1（RED）:** `check.ps1` 矩陣加 `settings`、`pomodoro` 畫面（同 Task 1 的 dark/light × zh/en），加 `--screen settings --section 0..5`（深 / 淺各一輪），加 `--screen settings --dialog 1` 與 `--dialog 2`（深色）。執行，預期：`pomodoro` 因 ScreenStack 不認得而失敗。
- [ ] **Step 2:** `SettingsDetail` 加 `showHeader`、`screenTitle`、`screenIcon`（標題列區塊以 `visible: root.showHeader` 控制，隱藏時內容區 `anchors.top` 改貼 `parent.top`）。`SettingsList`、`SettingsPage` 移除番茄鐘分類（`SettingsPage.details` 與 `SettingsList.sections` 刪一項、順序如上），`SettingsPage` 加上上述介面（`openSection` 推入時依 `hosted` 傳 `showHeader`；`topInset` 取代寫死的 `Theme.insetTop`）。
- [ ] **Step 3:** `ScreenStack` 加 `settings` 與 `pomodoro` 兩個 `Component`；`settings` 載入後 `hosted = true`、`picker` / `dialog` 指定、`params.section >= 0` 時 `openSection`；`pomodoro` 載入後同樣指定 `picker` / `dialog`、`showHeader = false`；實作滑桿優先的手勢檢查；`RbSlider` 加 `blocksSwipeBack`。
- [ ] **Step 4:** `HomePage` / `Main.qml` 接線與 `Alt+Left` 快捷鍵（見 Interfaces）；舊的「設定」分頁仍留在輪播（其子頁標題列仍顯示，因 `hosted` 預設 `false`）。
- [ ] **Step 5:** `.\scripts\dev.ps1 -NoRun; .\scripts\check.ps1 -Lint`，預期通過；目視：設定畫面各分類標題 / 內容、番茄鐘畫面、`--screen settings --dialog 1|2` 的彈窗在畫面上方（Review Focus 2）。
- [ ] **Step 6（手動）:** `.\scripts\dev.ps1 -- --screen settings --section 4`：按 `Alt+Left` 先回到清單、再按一次關閉；在背光滑桿上水平拖曳不會退出、在空白處往左拖 ≥ 80 px 會退出（Review Focus 1、3）。無法自動化，結果如實記錄（做了 / 沒做）。
- [ ] **Step 7:** 提交。

---

### Task 3: `OthersPage` 與磚元件

**Files:**
- Create: `UI/qml/components/TileButton.qml`、`UI/qml/pages/OthersPage.qml`
- Modify: `UI/qml/pages/AppsPage.qml`、`UI/qml/Main.qml`、`UI/CMakeLists.txt`、`UI/i18n/riserbot_zh_TW.ts`、`UI/scripts/check.ps1`

**Interfaces:**
- Produces `TileButton`（`Item`）：`property string icon`、`property string label`、`property bool highlighted`（目前 `AppsPage` 的 `flash` 狀態）、`signal clicked()`；外觀 = 現有 `AppsPage` 磚（四周留白 5、`Box` 圓角 `Theme.shapeLg`、按壓 `surfaceContainerHighest`、`highlighted` 時 `primary` 底與 `inkPrimary` 圖示 / 文字、圖示 36 + 名稱 `Theme.bodyM`）。
- Produces `OthersPage`（`Item`）：`signal openScreen(string name)`；`Card`（標題 `qsTr("Others")`，內縮與 `AppsPage` 相同）內 5 欄 `GridView`，`cellHeight: 104`，四格依序（圖示 / 名稱 / 畫面名）：`partly` / `qsTr("Weather")` / `"weather"`、`calendar` / `qsTr("Calendar")` / `"calendar"`、`gear` / `qsTr("Settings")` / `"settings"`、`timer` / `qsTr("Pomodoro")` / `"pomodoro"`。
- 暫時接線：`OthersPage` 先作為輪播的第 8 頁（位於設定之後，導覽列不加項目，只能上下滑到達），`onOpenScreen: screens.open(name)`；Task 4 才移到正式位置。

- [ ] **Step 1（RED）:** `check.ps1` 頁面矩陣由 `0..6` 改為 `0..7`，執行，預期：頁面 7 失敗（輪播無第 8 頁，`--page 7` 回到頁面 0 但截圖內容與期望不符屬目視項；此項 RED 由「Step 4 前 `OthersPage` 檔案不存在」證明：`Test-Path qml\pages\OthersPage.qml` 為 `False`）。
- [ ] **Step 2:** 從 `AppsPage` 的 `delegate` 抽出 `TileButton`（`AppsPage` 改用它，`flash` 邏輯留在 `AppsPage`，傳 `highlighted: cell.flash`）；寫 `OthersPage`；`CMakeLists.txt` 加兩個新檔；`Main.qml` 加第 8 頁與接線。
- [ ] **Step 3:** `.\scripts\dev.ps1 -NoRun`，`.\scripts\check.ps1 -Lint`，預期通過；目視 `p7-*`（其他功能頁）與 `p2-*`（應用程式頁外觀與抽出前一致）。
- [ ] **Step 4:** 補 `.ts`（「Others」→「其他」），`update_translations` target 後確認無 `unfinished`。
- [ ] **Step 5:** 提交。

---

### Task 4: 五頁輪播、指示點、移除導覽列、入口改接

**Files:**
- Create: `UI/qml/components/PageDots.qml`
- Modify: `UI/qml/Main.qml`、`UI/qml/pages/HomePage.qml`、`UI/qml/theme/Theme.qml`、`UI/qml/settings/SettingsDetail.qml`、`UI/qml/pages/SettingsPage.qml`、`UI/src/main.cpp`、`UI/CMakeLists.txt`、`UI/scripts/check.ps1`
- Delete: `UI/qml/components/NavRail.qml`

**Interfaces:**
- Produces `Main.qml` 具名常數（`readonly property int`）：`pageHome 0`、`pagePc 1`、`pageApps 2`、`pageModules 3`、`pageOthers 4`；`startPage` 預設 `pageHome`；`function goTo(page: int)`（只切頁）；`function openScreen(name: string, params: var)`（轉給 `ScreenStack.open`）。
- Produces `PageDots`：`property int count`、`property int currentIndex`、`signal activated(int index)`；右緣垂直置中；圓點 8 px，目前頁 8×20 `Theme.primary` 圓角條，其餘 `Theme.outlineVariant`；每點觸控區 32 寬 × 28 高；放在輪播之上、`ScreenStack` 之下。
- Produces `Theme.dotsW: 20`；移除 `Theme.railW`。輪播 `anchors.rightMargin: Theme.dotsW`、不再有左側 margin。
- 輪播頁序：`HomePage`、`PcPage`、`AppsPage`、`ModulesPage`、`OthersPage`（共 5 頁，移除天氣、日曆、設定三頁）。
- `HomePage`：`navigate(int page)`（PC 卡 → `pagePc`，快速啟動卡 → `pageApps`）與 `openScreen(string name)`（天氣卡 → `weather`，番茄鐘卡 → `pomodoro`）；`Main.qml` 以具名常數 / 呼叫接上，不得出現數字頁碼。
- 其他入口：狀態列 Wi-Fi → `openScreen("settings", { section: 4 })`（「系統」，建議以具名常數 `settingsSectionSystem` 表示）；狀態列 PC 圖示 → `goTo(pagePc)`；`ReminderPopup.openCalendar` → `openScreen("calendar")`。
- `SettingsDetail` 自帶標題列與 `showHeader`、`goBack` 移除（標題列由 `AppScreen` 提供）；`SettingsPage.hosted` 移除（一律視為 hosted）；`ScreenStack` 對應調整。
- `main.cpp`：`--page` 說明改為 `0-4`（0 主畫面、1 電腦、2 應用、3 模組、4 其他）。

- [ ] **Step 1（RED）:** `check.ps1`：頁面矩陣改 `0..4`；首頁加 1280×720（深 / 淺，已有則保留）；`-Lint` 新增兩條掃描（`qml/**/*.qml` 全檔）：`goTo\(\s*\d`、`navigate\(\s*\d` 與 `railW|NavRail` 任何出現即失敗（`// allow-lint` 註解可放行）。執行 `.\scripts\check.ps1 -Lint`，預期：失敗，列出 `Main.qml` / `HomePage.qml` 的數字頁碼與 `NavRail` / `railW`。
- [ ] **Step 2:** 實作上列所有介面：`Main.qml` 輪播改 5 頁、加 `PageDots`、刪 `NavRail` 區塊、改常數與接線；`Theme.qml` 刪 `railW` 加 `dotsW`；刪 `NavRail.qml` 與 CMake 條目；`SettingsDetail` / `SettingsPage` 移除舊標題列相關程式；`ScreenStack` 不再設 `showHeader` / `hosted`。
- [ ] **Step 3:** `.\scripts\dev.ps1 -NoRun; .\scripts\check.ps1 -Lint`，預期通過；目視：五頁（深 / 淺 × 中 / 英）右緣指示點位置、頁面右側不被指示點遮擋、1280×720 下指示點仍貼 stage 右緣。
- [ ] **Step 4（手動）:** `.\scripts\dev.ps1`：點指示點會跳頁；上下滑循環；其他功能 → 各畫面 → 返回回到其他功能頁；從首頁天氣卡進天氣畫面再返回回首頁；Wi-Fi 圖示進設定 > 系統再返回（Review Focus 3）。如實記錄做了哪些。
- [ ] **Step 5:** 提交。

---

### Task 5: 收尾（矩陣、文件、翻譯、最終驗證）

**Files:**
- Modify: `UI/scripts/check.ps1`、`UI/i18n/riserbot_zh_TW.ts`、`docs/frontend-plan.md`、`docs/history.md`

- [ ] **Step 1:** `check.ps1` 矩陣補齊：四個 App 畫面 × 深 / 淺 × zh_TW / en（Task 1、2 已加則確認齊全）、`--screen settings --section 0..5`、`--screen settings --dialog 1|2`、`--screen weather` / `settings` 的 1280×720（深 / 淺）。`.\scripts\check.ps1 -Lint`，預期結束碼 0。
- [ ] **Step 2:** `update_translations`，確認 0 個 `unfinished`、移除 `vanished`（導覽列相關標籤字串若不再使用則清掉）。
- [ ] **Step 3:** `docs/frontend-plan.md` 以「HEAD 內容 + 我的修改」方式提交（使用者在該檔有未提交的其他改動，不得一併提交）：頁面表改為 5 頁 + 其他功能 + App 畫面；導覽列段落改為指示點與畫面堆疊（含內容約定、手勢優先規則、彈窗層級）；開發選項 `--page 0-4`、`--screen`、`--section` 新編號、`Alt+Left`；目錄與 `check.ps1` 說明。`docs/history.md` 同樣方式加一列決策與驗證（PC mock；Pi 未驗證；手動檢查的實際結果）。
- [ ] **Step 4:** 乾淨重建 `.\scripts\dev.ps1 -Clean -NoRun`，再跑 `.\scripts\check.ps1 -Lint`，預期兩者皆 0。
- [ ] **Step 5:** 提交文件與翻譯；`git status` 只剩使用者原有的未提交檔案。
