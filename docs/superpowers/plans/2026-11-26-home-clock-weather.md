# 首頁時間＋日期＋天氣合併卡 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 首頁左上改成顯示時間、日期、今日天氣的合併卡；時鐘有 5 種字體、3 種排版，可在「設定 > 外觀」調整。

**Architecture:** 新增 `ClockWeatherCard`（卡片）、`ClockView`（依字體與排版畫時間）、`ClockDial`（類比表盤）；角度計算放在純 JS `ClockMath.js`，可獨立測試。字體表放在 `Theme.clockFonts`，設定值是 `appearance.clockFont` / `appearance.clockLayout`。天氣頁仍用 `WeatherCard`（只留 detailed）。

**Tech Stack:** Qt 6 QML（QtQuick、Layouts）、C++ `QCommandLineParser`（開發開關）、`qmltestrunner`（只測 `ClockMath.js`）、`scripts/dev.sh` / `shot.sh` / `check.sh`。

**Spec:** [docs/superpowers/specs/2026-11-26-home-clock-weather-design.md](../specs/2026-11-26-home-clock-weather-design.md)

路徑縮寫：`FE` = `02_Software_Riserbot/device/frontend`。

## Global Constraints

- 字體 key：`system | lcd | pixel | bentham | bungee`；排版 key：`horizontal | vertical | analog`；預設 `system`、`horizontal`。
- 時間格式維持 `HH:mm`（`LocaleManager.timeText`）；日期用 `LocaleManager.dateText`；無秒針、無秒數、無 12/24 小時切換。
- 不用 `Canvas`、`MultiEffect`、即時陰影；顏色只用 Theme 角色（`check.sh -l` 抓寫死色碼）；不使用 `Font.Medium` 等非標準字重。
- 狀態列時鐘（`Main.qml`）樣式不動，只在「首頁且沒有開啟 App 畫面」時隱藏（時間與日期一起）；天氣頁與天氣資料流程不動；不改 IPC schema。
- 字體必須是 OFL 並附授權檔於 `FE/fonts/licenses/`：Pixelify Sans、Press Start 2P、Bentham、Bungee。
- 中文註解、識別字用英文；新 QML 檔開頭一段說明用途；改到 `main.cpp` 時一併更新其檔頭說明。
- 新字串用英文 `qsTr()`；zh_TW 在 Task 7 補。
- 驗證環境只有 PC mock；Pi 實機未驗證，history.md 如實註明。
- 一個項目一個 commit，commit 結尾加 `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`。

## Review Focus

1. 午夜與正午邊界（`00:05`、`12:00`、`00:00`）：直排顯示 `00` / `05`；類比時針 0:00 與 12:00 都指向正上方。
2. `appearance.clockFont` / `clockLayout` 缺值或不認得（尚未有預設值、舊設定檔）：退回 `system` / `horizontal`，不出現 QML 警告。
3. 最長日期在最窄情況：英文 `Wed, Sep 30`、中文 `12月30日 週三`，在 310px 寬卡片內不溢出（含 1280×720 縮放）。
4. 天氣離線或無預報（`Weather.forecast` 為空、`Weather.stale`）：高低溫顯示 `–`，無 TypeError。
5. 數字寬度穩定：`11:11` 與 `08:08` 在每種字體下 `ClockView.implicitWidth` 相同（橫排）。

## File Structure

| 檔案 | 責任 |
|---|---|
| `FE/qml/ClockMath.js`（新） | 純函式：`minuteAngle`、`hourAngle`、`pad2` |
| `FE/tests/tst_clockmath.qml`（新） | `ClockMath.js` 的 Qt Quick Test |
| `FE/qml/components/ClockDial.qml`（新） | 類比表盤：刻度、時針、分針 |
| `FE/qml/components/ClockView.qml`（新） | 依 `family`、`layout`、`now` 畫時間 |
| `FE/qml/components/ClockWeatherCard.qml`（新） | 首頁合併卡：時鐘＋日期＋天氣一行 |
| `FE/qml/theme/Theme.qml` | `clockFonts`、`clockFont(key)` |
| `FE/qml/Main.qml` | 狀態列時鐘在首頁隱藏 |
| `FE/qml/pages/HomePage.qml`、`qml/components/WeatherCard.qml`、`qml/pages/WeatherPage.qml` | 首頁換卡；`WeatherCard` 刪 compact |
| `FE/src/main.cpp`、`FE/qml/Clock.qml` | 開發開關 `--clock-font`、`--clock-layout`、`--time` |
| `FE/scripts/check.sh`、`FE/CMakeLists.txt`、`FE/fonts/` | 截圖矩陣、檔案註冊、字體 |

---

### Task 1: 開發開關與截圖矩陣

沒有這些開關就無法在不改設定頁的情況下截圖驗證後續任務。

**Files:**
- Modify: `FE/src/main.cpp`（`DevOptions` 新增三個選項、`addTo`、`applyMock`）
- Modify: `FE/qml/Clock.qml`
- Modify: `FE/scripts/check.sh`

**Interfaces:**
- Produces: 命令列 `--clock-font <key>`、`--clock-layout <key>`（本次執行覆寫 `appearance.clockFont` / `appearance.clockLayout`，與 `--theme` 同一機制）；`--time HH:mm`（把 `Clock.now` 固定為今天該時刻並停止計時）。

- [ ] **Step 1: 確認尚不存在（紅燈）**

Run: `FE/build/.../riserbot-frontend --clock-layout vertical --screenshot /tmp/x.png`（用 `scripts/_qt.sh` 的 `$exe`）
Expected: 失敗，輸出 `Unknown option 'clock-layout'`。

- [ ] **Step 2: 實作三個選項**

`applyMock` 以 `settings->apply({{"appearance.clockFont", ...}})` 套用前兩個；`--time` 在 `Clock.qml` 讀取（以 `Qt.application.arguments` 找 `--time`，或由 C++ 設 context property，擇一），固定後 `ticker.running = false`。同步更新 `main.cpp` 檔頭說明列出新開關。

- [ ] **Step 3: 加入 `check.sh` 矩陣**

非 `-q` 模式新增迴圈：`for layout in horizontal vertical analog; for font in system lcd pixel bentham bungee; for lang in zh_TW en`，截圖名 `clock-$layout-$font-$lang`，參數 `--page 0 --clock-layout $layout --clock-font $font --lang $lang --time 12:34`；另加邊界 `--time 00:05`、`--time 23:59` 各一張（`horizontal/vertical/analog` × `system`）與 `--size 1280x720` 一張。`-q` 模式只加 `--clock-layout vertical` 與 `analog` 兩張。

- [ ] **Step 4: 驗證**

Run: `scripts/dev.sh -n && FE/build/.../riserbot-frontend --clock-layout vertical --time 00:05 --screenshot build/shots/t1.png`
Expected: exit 0，`build/shots/t1.png` 產生（此時畫面還沒有時鐘卡，只驗開關被接受）。

- [ ] **Step 5: Commit** — `git commit -m "frontend: dev switches --clock-font/--clock-layout/--time, check.sh clock matrix"`

---

### Task 2: 四個字體與 `Theme.clockFonts`

**Files:**
- Create: `FE/fonts/` 內 Pixelify Sans、Press Start 2P、Bentham、Bungee 的 `.ttf`；`FE/fonts/licenses/` 內各自 OFL 全文
- Modify: `FE/qml/theme/Theme.qml`

**Interfaces:**
- Produces: `Theme.clockFonts: var`，陣列元素 `{ key: string, family: string, scale: real, label: string }`，順序 `system, lcd, pixel, bentham, bungee`，`scale` 暫定 `1.0`；`Theme.clockFont(key: string) -> var`（找不到 key 時回傳 `system` 那筆）。`label` 用 `qsTr`：`System font`、`LCD dot matrix`、`Retro console`、`Bentham`、`Bungee`。

- [ ] **Step 1: 下載字體與授權**

來源為 github.com/google/fonts 的 `ofl/pixelifysans`、`ofl/pressstart2p`、`ofl/bentham`、`ofl/bungee`，放在 `build/_dl/`（不進版控）後只複製需要的 `.ttf` 與 `OFL.txt`（授權檔命名 `<Font>_OFL.txt`，與現有 `GoogleSansFlex_OFL.txt` 一致）。Pixelify Sans 是可變字型：若以標準字重渲染時輪廓重疊（frontend-plan.md §3 對 Google Sans Flex 的警告），改用 fonttools `instancer` 固定出一個靜態實例。

- [ ] **Step 2: 查家族名**

Run: `fc-scan --format '%{family}\n' FE/fonts/*.ttf`
Expected: 列出四個家族名，填入 `Theme.clockFonts` 的 `family`；`system` 那筆用 `"Google Sans Flex"`。

- [ ] **Step 3: 實作 `Theme.clockFonts` 與 `clockFont(key)`**

- [ ] **Step 4: 驗證字體載入**

Run: `FE/build/.../riserbot-frontend --screenshot build/shots/t2.png 2>&1 | grep -E '^fonts:|font failed'`
Expected: `fonts:` 列出四個新家族名，無 `font failed`。

- [ ] **Step 5: Commit** — `git commit -m "frontend: add clock fonts (Pixelify Sans, Press Start 2P, Bentham, Bungee) and Theme.clockFonts"`

---

### Task 3: `ClockMath.js` 與 `ClockDial.qml`

**Files:**
- Create: `FE/qml/ClockMath.js`、`FE/tests/tst_clockmath.qml`、`FE/qml/components/ClockDial.qml`
- Modify: `FE/CMakeLists.txt`（註冊新 qml / js；加 `qmltestrunner` 測試目標，或在 `scripts/check.sh` 呼叫 `qmltestrunner -input tests`，擇一並寫在 check.sh 說明裡）

**Interfaces:**
- Produces（`ClockMath.js`，`.pragma library`）：
  `minuteAngle(minute: int) -> real` = `minute * 6`；
  `hourAngle(hour: int, minute: int) -> real` = `(hour % 12) * 30 + minute * 0.5`；
  `pad2(n: int) -> string`（`5` → `"05"`）。
- Produces（`ClockDial.qml`）：`Item`，屬性 `hour: int`、`minute: int`、正方形（`implicitWidth == implicitHeight`），內容隨 `Math.min(width, height)` 縮放。

- [ ] **Step 1: 寫失敗測試 `tst_clockmath.qml`**

斷言：`minuteAngle(0)==0`、`minuteAngle(30)==180`、`hourAngle(3,0)==90`、`hourAngle(0,0)==0`、`hourAngle(12,0)==0`、`hourAngle(6,30)==195`、`hourAngle(23,59)==(11*30+29.5)`、`pad2(5)=="05"`、`pad2(12)=="12"`、`pad2(0)=="00"`。

- [ ] **Step 2: 跑測試確認失敗**

Run: `qmltestrunner -input FE/tests`（`qmltestrunner` 位置見 `scripts/_qt.sh` 的 Qt 路徑）
Expected: FAIL，`ClockMath.js` 找不到或函式未定義。

- [ ] **Step 3: 實作 `ClockMath.js`**

- [ ] **Step 4: 跑測試確認通過**

Expected: 全部 PASS。

- [ ] **Step 5: 實作 `ClockDial.qml`**

12 個刻度（`Repeater` ＋ `Rotation`，整點 3/6/9/12 較長）；時針、分針為 `Rectangle`，`transformOrigin` 在底端，角度取自 `ClockMath`；顏色：刻度 `Theme.outline`、時針 `Theme.inkSurface`、分針 `Theme.primary`；中心小圓點；外圈用 `Theme.outlineVariant` 的細線。需要的 Theme 角色名稱以 `Theme.qml` 現有的為準（先 `grep` 確認）。

- [ ] **Step 6: 視覺驗證**

Task 4 之前 dial 尚未接線；暫時用 `--time 03:00` / `09:30` 在 `ClockView` 完成後（Task 4 Step 4）統一檢查，這裡只確認 `scripts/dev.sh -n` 建置通過、無 QML 警告。

- [ ] **Step 7: Commit** — `git commit -m "frontend: ClockMath.js with tests and ClockDial"`

---

### Task 4: `ClockView.qml`

**Files:**
- Create: `FE/qml/components/ClockView.qml`
- Modify: `FE/CMakeLists.txt`

**Interfaces:**
- Consumes: `Theme.clockFont(key)`、`ClockMath.pad2`、`ClockDial`、`LocaleManager.timeText(ms)`。
- Produces: `ClockView`（`Item`）屬性 `family: string`（key，非家族名）、`layout: string`、`now: real`（毫秒）、`color: color`（預設 `Theme.inkSurface`）。`implicitWidth` / `implicitHeight` 供外層佈局使用。
  - `horizontal`：`HH:mm` 一行；`vertical`：`HH` 上、`mm` 下；`analog`：`ClockDial`。
  - 字級 = `height * 比例 * Theme.clockFont(family).scale`；不認得的 `family` / `layout` 退回 `system` / `horizontal`。
  - 數字用固定寬度格子逐字排列，格寬取該字體 `0`–`9` 中最寬的一個（用 `TextMetrics` 量），冒號另設固定寬度，使 `11:11` 與 `08:08` 的 `implicitWidth` 相同。

- [ ] **Step 1: 寫失敗檢查**

在 `check.sh` 之外加一個臨時 QML 檔不實際；改以截圖檢查代替：Task 1 的矩陣已定義截圖。先跑 `scripts/check.sh -q`，預期仍只有舊畫面（沒有時鐘）。

- [ ] **Step 2: 實作 `ClockView.qml`**

- [ ] **Step 3: 暫時掛上 `ClockView` 驗證**

在 `HomePage.qml` 暫時於 `WeatherCard` 位置放 `ClockView { width: 280; height: 160; family: Settings.values["appearance.clockFont"] || "system"; layout: Settings.values["appearance.clockLayout"] || "horizontal"; now: Clock.now }`（本任務結束前移除，Task 5 會正式替換）。

- [ ] **Step 4: 驗證**

Run: `scripts/check.sh`（只看 `clock-*` 截圖與警告）
Expected: exit 0；人工看圖：`clock-horizontal-*` 一行置中、`clock-vertical-*` 兩行、`clock-analog-*` 表盤；`--time 00:05` 直排為 `00` / `05`；`--time 03:00` 時針指右、`--time 09:30` 分針指下且時針在 9 與 10 之間。

- [ ] **Step 5: 驗證數字寬度穩定（Review Focus 5）**

用臨時 `Component.onCompleted` 在 dev 下 `console.log(implicitWidth)`，以 `--time 11:11` 與 `--time 08:08` 各跑一次（五種字體），數值必須相同；確認後移除 log 與 Step 3 的暫時節點。

- [ ] **Step 6: Commit** — `git commit -m "frontend: ClockView (horizontal, vertical, analog)"`

---

### Task 5: `ClockWeatherCard` 與首頁換卡

**Files:**
- Create: `FE/qml/components/ClockWeatherCard.qml`
- Modify: `FE/qml/pages/HomePage.qml:27-31`、`FE/qml/components/WeatherCard.qml`、`FE/qml/pages/WeatherPage.qml:33`、`FE/CMakeLists.txt`

**Interfaces:**
- Consumes: `ClockView`、`LocaleManager.dateText(ms)`（需 `LocaleManager.locale` 依賴）、`Weather.*`、`Settings.tempText`、`WeatherIcon`、`Card`。
- Produces: `ClockWeatherCard`（`Card`），`signal clicked()`；標題 `qsTr("Now")`。內容由上至下：`ClockView`（佔大部分高度，`now: Clock.now`）、日期一行（`Theme.bodyM`，`inkSurfaceVariant`）、天氣一行（`WeatherIcon` 24px ＋ 溫度 ＋ 描述 ＋ `qsTr("High %1 · Low %2")`）。類比排版時日期放表盤右側，其餘排版放時鐘下方（以 `layout` 切換 `RowLayout` / `ColumnLayout`，不複製兩份子元件）。

- [ ] **Step 1: 實作 `ClockWeatherCard.qml`**

`appearance.clockFont` / `clockLayout` 缺值時退回 `system` / `horizontal`。無預報時高低溫顯示 `–`。

- [ ] **Step 2: 首頁換卡**

`HomePage.qml` 的 `WeatherCard { ... }` 換成 `ClockWeatherCard { ...同樣的 Layout 屬性; onClicked: root.openScreen("weather") }`。

- [ ] **Step 3: 清理 `WeatherCard`**

刪除 compact 分支與 `detailed` 屬性，保留原 detailed 外觀；`WeatherPage.qml` 同步拿掉 `detailed: true`。

- [ ] **Step 4: 驗證首頁（Review Focus 3、4）**

Run: `scripts/check.sh -l`
Expected: exit 0（無 QML 警告、無寫死色碼）。人工看：`clock-*`（含 `en`、`1280x720`）日期不溢出、天氣行不被截斷；`--offline` 啟動的截圖無 TypeError、高低溫為 `–`。

- [ ] **Step 5: 回歸天氣頁**

Run: `git stash` 取得改動前的 `screen-weather-dark-zh_TW.png` 作基準（或用 `git worktree`），與改動後的同一張截圖逐一比對。
Expected: 視覺上相同。

- [ ] **Step 6: Commit** — `git commit -m "frontend: home clock+weather card, drop WeatherCard compact mode"`

---

### Task 6: 狀態列時鐘在首頁隱藏

**Files:**
- Modify: `FE/qml/Main.qml:95-125`（status bar 左側 `Row`）

**Interfaces:**
- Consumes: `pages.currentIndex`（`LoopPages`，首頁為 0）、`screens.active`（`ScreenStack`）。
- Produces: 狀態列左側 `Row`（時間與日期）的 `visible` 為 `!(pages.currentIndex === 0 && !screens.active)`；不以數字寫死頁面索引（`check.sh -l` 會抓 `goTo(0)` 之類寫法，此處是比較不是呼叫，但仍沿用 Main.qml 既有的首頁索引常數或屬性；若無則在 Main.qml 加 `readonly property int homePage: 0`）。

- [ ] **Step 1: 確認現況（紅燈）**

Run: `FE/build/.../riserbot-frontend --page 0 --screenshot build/shots/t6-before.png`
Expected: 狀態列左側有時間與日期（與首頁大時鐘重複）。

- [ ] **Step 2: 實作 `visible` 綁定**

左側 `Row` 加上述 `visible`；沒有其他佈局依賴該 `Row` 的寬度（先 `grep clockText` 確認，`clockText` 若被別處引用則一併處理）。

- [ ] **Step 3: 驗證**

Run: `scripts/check.sh -l`
Expected: exit 0。人工看：`--page 0` 狀態列左側空白；`--page 1`、`--page 4` 有時間與日期；`--screen weather`（疊在首頁上）有時間與日期。

- [ ] **Step 4: Commit** — `git commit -m "frontend: hide status-bar clock on the home page"`

---

## 交棒點 A（你，不是代理人）

Task 6 完成後，代理人停下，交給你下列三項；每項做完告訴我審查。

1. **設定項**：`FE/qml/settings/SettingsAppearance.qml` 在「主題色」之後加 `SettingHeader`「Clock」，下面兩個 `SettingItem`（仿「主題模式」：`modeOpts` → `choose()`），`layoutOpts` 是 `horizontal / vertical / analog`，`fontOpts` 由 `Theme.clockFonts` 轉成 `{ label, value: key }`；`FE/src/SettingsViewModel.cpp` 的預設值表加 `{"appearance.clockLayout", "horizontal"}`、`{"appearance.clockFont", "system"}`。預覽區沿用 `ClockView`（`now: Clock.now`，高約 90）。驗證：`scripts/dev.sh`，設定 > 外觀切換，首頁立即更新，重開後保留。
2. **字級係數調校**：`Theme.clockFonts` 各筆的 `scale`，用 `shot.sh` 看 `clock-*` 截圖，避免截斷與貼邊（像素字型通常要縮小）。
3. **文件**：`docs/frontend-plan.md` §3 首頁卡片描述、§4 字體清單與授權、§6 狀態表新增一列；`docs/history.md` 記決策與驗證環境（PC mock）。

---

### Task 7: zh_TW 翻譯與全面檢查（交棒點 A 之後）

**Files:**
- Modify: `FE/i18n/riserbot_zh_TW.ts`

**Interfaces:**
- Consumes: 交棒點 A 完成後的所有 `qsTr` 字串。

- [ ] **Step 1: 更新字串表**

Run: `cd FE && lupdate qml -ts i18n/riserbot_zh_TW.ts`
Expected: 新字串出現且標為 unfinished。

- [ ] **Step 2: 補翻譯**

`Clock` → 時鐘、`Clock layout` → 時鐘排版、`Clock font` → 時鐘字體、`Horizontal` → 橫排、`Vertical` → 直排、`Analog` → 時鐘樣式、`System font` → 系統字體、`LCD dot matrix` → LCD 點矩陣、`Retro console` → 懷舊遊戲機、`Bentham`、`Bungee` 保持原名、`Now` → 現在，其餘依實際出現的字串。清除全部 `type="unfinished"`。

- [ ] **Step 3: 檢查無殘留英文**

Run: `grep -c 'type="unfinished"' FE/i18n/riserbot_zh_TW.ts`
Expected: `0`。

- [ ] **Step 4: 全面檢查**

Run: `scripts/dev.sh -n && scripts/check.sh -l && qmltestrunner -input FE/tests`
Expected: 全部 exit 0；人工看 `--lang zh_TW` 的設定頁與首頁無英文殘留。

- [ ] **Step 5: Commit** — `git commit -m "frontend: zh_TW strings for clock settings"`

---

## 交棒點 B（你）

Pi 實機：在 CM4 上看三種排版、五種字體的渲染與流暢度，結果記到 `docs/history.md`（環境欄寫 Pi hardware）。完成前，frontend-plan.md §6 該列標註「Pi 實機未驗證」。

## Self-Review 紀錄

- **Spec 覆蓋**：狀態列時鐘首頁隱藏（Task 6）、合併卡（Task 5）、日期（Task 5）、5 字體（Task 2）、3 排版（Task 3–4）、設定項（交棒 A-1）、預設值（交棒 A-1）、Bungee（Task 2）、翻譯（Task 7）、截圖矩陣（Task 1）、`WeatherCard` 清理與回歸（Task 5）、文件（交棒 A-3）、實機（交棒 B）。
- **型別一致**：`family` 一律指字體 key；`Theme.clockFont(key)` 回傳元素含 `family`（家族名）；`layout` key 與設定值相同；`ClockMath` 函式名在 Task 3、4 一致。
- **已知取捨**：`ClockView` 的字級比例與 `scale` 的實際值要看截圖調，故計畫只定義機制；`--time` 的實作方式留給實作者在兩種做法中擇一。
