# Pi UI 改用 Material 3 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** riserbot-frontend 全部頁面與彈窗改成 Android Material 3 外觀（深 / 淺色、9 色 accent），不加第三方 UI 套件。

**Architecture:** `QQuickStyle` 改 `Material`；`Theme.qml` 變成 M3 色彩 / 形狀 / 字級的唯一來源（舊 token 名稱保留為別名，頁面不必同時改）；`Rb*` 元件對外 API 不變，內部包 Qt Material 控制項；Qt 沒有的（NavigationRail、Card、Dialog 表面）自製。彈窗維持「stage 內覆蓋 Item」，不用 `Popup`。

**Tech Stack:** Qt 6.8.3（開發，MinGW）、Qt Quick Controls Material、Material Symbols Rounded（Apache 2.0）、Python（一次性產生色表與圖示子集）、PowerShell 腳本。

**Spec:** `docs/superpowers/specs/2026-11-23-material3-ui-design.md`

## Global Constraints

- 專案維持 `find_package(Qt6 6.5 ...)`，不提高版本下限；Pi 的 Qt 版本尚未確認，不得宣稱 Pi 已驗證。
- 不增加第三方 QML / C++ 依賴；不使用 `MultiEffect`、`DropShadow`、`Material.elevation` 非 0（CM4 效能）。
- 不改協定、後端、ViewModel；設定 key `appearance.mode`、`appearance.accent` 與值（red…black 九個名稱）不變。
- 設計空間 800×480；觸控最小高度 `Theme.touchMin = 46`；彈窗維持 stage 內 Item，不用 `Popup`。
- 新字串一律 `qsTr()` 並更新 `i18n/riserbot_zh_TW.ts`。
- 圓角 4 / 8 / 12 / 16 / 28 / full；立體感用 tonal 疊色。
- 新增字型 / 資產要有授權檔放 `fonts/licenses/`（Material Symbols = Apache 2.0）。
- 一項完成一個 commit；commit 訊息結尾加上執行環境提供的 attribution 行。
- 不 commit `build/` 內容與 `*.log` / `*.err`。

路徑縮寫：`UI` = `02_Software_Riserbot/device/frontend`。指令預設在 `UI` 目錄、PowerShell 執行。

## Review Focus

1. **淺色模式可讀性**：狀態列、導覽列、彈窗原本寫死白字 / 黑底；換成 surface 色後，淺色下任何殘留的 `#ffffff` / `#000000` 會看不見。→ Task 11 的 lint（硬編碼色碼）與淺色全頁截圖。
2. **中性 accent（白、黑）**：沒有色相的 seed，`onPrimary` / `onSecondaryContainer` 對比不足會讓按鈕文字消失。→ Task 2 產生器內建對比檢查（≥ 4.5:1）。
3. **面板不是 800×480**：彈窗若誤用 `Popup` 會不吃 stage 縮放。→ Task 1 加 `--size`，Task 8 以 1280×720 截圖驗證各彈窗置中且比例正確。
4. **長文字**：導覽列標籤（56 px 寬）、按鈕、清單項在 zh_TW 與 en 下被截斷或溢出。→ Task 7、9 以兩種語言截圖，標籤 `elide`。
5. **Switch 狀態同步**：Qt `Switch` 被點擊後自己翻轉 `checked`，會打斷對 Settings 的綁定；設定值未變時畫面與資料不同步。→ Task 5 的重新綁定寫法與手動檢查。

---

### Task 0: 收尾既有改動並提交文件

**Files:**
- Commit: `UI/i18n/riserbot_zh_TW.ts`、`UI/qml/components/PcCard.qml`、`UI/qml/components/SpeedGauge.qml`、`UI/qml/pages/PcPage.qml`、`UI/src/MockBackend.cpp`、`UI/src/MockBackend.h`、`UI/src/PcViewModel.h`、`docs/history.md`、`docs/plan.md`
- Commit: `docs/superpowers/specs/2026-11-23-material3-ui-design.md`、`docs/superpowers/plans/2026-11-23-material3-ui.md`

**Interfaces:** 無。

- [ ] **Step 1:** `git diff --stat` 確認上列 9 個檔案就是使用者進行中的 PC 頁面改動（內容是 PC 頁 / 速度表 / mock）；若有不屬於它的變更先停下回報。
- [ ] **Step 2:** 先 build 確認這批改動可編譯：`.\scripts\dev.ps1 -NoRun`，預期結束碼 0。
- [ ] **Step 3:** 提交兩個 commit：第一個只含 9 個既有檔案（標題描述 PC 頁面改動），第二個只含 spec 與 plan 兩份文件。`git status` 預期工作區乾淨。

---

### Task 1: 驗證工具 `check.ps1` 與 `--size`

**Files:**
- Create: `UI/scripts/check.ps1`
- Modify: `UI/src/main.cpp`（新增 `--size WxH` 開發選項）、`UI/qml/Main.qml`（`startWidth` / `startHeight` 初始屬性）
- Modify: `UI/.gitignore` 或根 `.gitignore`（確認 `build/` 已忽略；沒有就加）

**Interfaces:**
- Produces: `check.ps1 [-Lint] [-Quick]`：結束碼 0 = 通過。後續每個 task 的驗證都跑它。
  - 逐一用 `shot.ps1` 的方式啟動 exe 截圖，輸出到 `build\shots\<name>.png`。矩陣：頁面 0–6 × `--theme dark|light` × `--lang zh_TW|en`；首頁 × 9 個 `--accent`（深 / 淺各一輪）；`--dialog 1..4` × dark / light；`--size 1280x720` 下 `--dialog 1..4` 與首頁。`-Quick` 只跑首頁與設定頁 × dark / light × zh_TW。
  - 任何一次：結束碼非 0、截圖檔不存在、或 `.log` / `.err` 含 `TypeError|ReferenceError|is not a type|Binding loop|Cannot assign|unavailable|qrc:/.*(Warning|Error)` 即失敗，並印出檔名與該行。
  - `-Lint`：掃 `UI/qml/**/*.qml`（排除 `qml/theme/`），任何 `#[0-9A-Fa-f]{6,8}` 或 `Qt.rgba(` 常數色即失敗；行尾註解含 `// allow-color` 的行放行。
- Produces: `--size 1280x720`（寬 × 高）設定視窗初始大小。

- [ ] **Step 1:** 在 `main.cpp` 的 `DevOptions` 加 `size` 選項（值 `WxH`，無效格式時忽略並 warn），解析後以 `startWidth` / `startHeight` 加進 `engine.setInitialProperties`；`Main.qml` 新增 `property int startWidth: 800`、`property int startHeight: 480` 並用於 `width` / `height`。
- [ ] **Step 2:** 寫 `check.ps1`（沿用 `shot.ps1` 的 Qt 路徑與 PATH 設定寫法，不重複貼上一份；可把共用的 Qt 路徑設定抽成 dot-source 的 `scripts/_qt.ps1` 並讓 `shot.ps1` 也用它）。
- [ ] **Step 3:** `.\scripts\dev.ps1 -NoRun; .\scripts\check.ps1`，預期：全部通過、`build\shots\` 產生約 60 張 PNG（這是改動前的基準線）。若基準線就有警告，記錄在 `docs/history.md` 草稿並回報，不要靜默忽略。
- [ ] **Step 4:** `.\scripts\check.ps1 -Lint`，預期失敗（現有大量常數色），確認 lint 真的會抓到。
- [ ] **Step 5:** 提交（`check.ps1`、`_qt.ps1`、`shot.ps1`、`main.cpp`、`Main.qml`、`.gitignore`）。

---

### Task 2: M3 色表產生器

**Files:**
- Create: `UI/scripts/gen_palette.py`
- Create（產生物，要提交）: `UI/qml/theme/Palette.js`（`.pragma library`）
- Modify: `UI/CMakeLists.txt`（`qml/theme/Palette.js` 加入 `QML_FILES`）

**Interfaces:**
- Produces: `Palette.js` 匯出 `var palettes = { "<accentName>": { dark: Roles, light: Roles } }`，`accentName` 為 `red orange yellow green blue indigo violet white black`；`Roles` 為物件，鍵：`primary onPrimary primaryContainer onPrimaryContainer secondary onSecondary secondaryContainer onSecondaryContainer tertiary onTertiary error onError errorContainer onErrorContainer surface surfaceContainerLowest surfaceContainerLow surfaceContainer surfaceContainerHigh surfaceContainerHighest onSurface onSurfaceVariant outline outlineVariant`，值為 `"#RRGGBB"` 字串。

- [ ] **Step 1:** 先確認 Python 與套件：`python -m pip install materialyoucolor`（M3 色彩演算法的 Python 移植，MIT）；若不可得改用 `@material/material-color-utilities`（npm）並在腳本檔頭註明。安裝前先告知使用者套件名稱與來源。
- [ ] **Step 2:** 實作 `gen_palette.py`：seed 用 `Theme` 現有 swatches 的 `preview` 色（red `#FF4D4D`、orange `#FF8A1F`、yellow `#E4FF1A`、green `#3DDC84`、blue `#2F9BFF`、indigo `#7B6CFF`、violet `#C264FF`）；white 用中性 seed `#BDBDBD`、black 用 `#616161`（低彩度灰）。角色對 tone 的對應採 M3 標準（亮色：primary T40、onPrimary T100、primaryContainer T90、onPrimaryContainer T10、surface T98、surfaceContainerLowest T100 / Low T96 / 中 T94 / High T92 / Highest T90、onSurface T10、onSurfaceVariant NV T30、outline NV T50、outlineVariant NV T80；暗色：primary T80、onPrimary T20、primaryContainer T30、onPrimaryContainer T90、surface T6、surfaceContainerLowest T4 / Low T10 / 中 T12 / High T17 / Highest T22、onSurface T90、onSurfaceVariant NV T80、outline NV T60、outlineVariant NV T30）；secondary 用 secondary palette、tertiary 用 tertiary palette（同樣 T40/T80 與 on 色 T100/T20）；error 固定色（亮：`#B3261E` / `#FFFFFF` / `#F9DEDC` / `#410E0B`，暗：`#F2B8B5` / `#601410` / `#8C1D18` / `#F9DEDC`）。
- [ ] **Step 3:** 腳本內建檢查：對 18 組每組驗證 `onPrimary` vs `primary`、`onSecondaryContainer` vs `secondaryContainer`、`onSurface` vs `surface`、`onErrorContainer` vs `errorContainer` 的 WCAG 對比 ≥ 4.5，任何一組不足就以非 0 結束並印出組名與數值（Review Focus 2）。若中性 seed 不足，調整 seed 的明度而不是放寬門檻。
- [ ] **Step 4:** 執行 `python scripts\gen_palette.py`，預期印出 `ok: 18 palettes, min contrast <數值>` 並寫出 `Palette.js`；抽查 `blue.dark.primary` 為淡藍色（T80）、`yellow.light.primary` 為深黃綠。
- [ ] **Step 5:** 提交 `gen_palette.py`、`Palette.js`、`CMakeLists.txt`。

---

### Task 3: 切換 Material 樣式與 `Theme` 角色

**Files:**
- Modify: `UI/src/main.cpp:121`（`"Basic"` → `"Material"`）
- Modify: `UI/qml/theme/Theme.qml`
- Modify: `UI/qml/Main.qml`（import、Material 屬性、刪除 `QtQuick.Effects`）
- Modify: `UI/qml/components/RbSlider.qml`、`UI/qml/pages/SettingsPage.qml`（`QtQuick.Controls.Basic` → `QtQuick.Controls.Material` 或 `QtQuick.Controls`，二者之一，全專案一致）

**Interfaces:**
- Consumes: `Palette.palettes[accentName][dark ? "dark" : "light"]`（Task 2）。
- Produces（`Theme`，全部 `readonly property color` 除非註明）：
  - **命名修正（執行時發現）：** QML 把 `onX` 形式的屬性名當成 signal handler，`Theme.onSurface` 會是黑色。所有 M3「on-」角色在 `Theme` 改名為 `ink*`：`inkPrimary inkPrimaryContainer inkSecondaryContainer inkError inkErrorContainer inkSurface inkSurfaceVariant`（`onSecondary`、`onTertiary` 未在 `Theme` 暴露）。後續 task 文字中的 `onPrimary` 等一律讀作對應的 `ink*`。`Palette.js` 內的鍵維持 M3 原名。
  - M3 角色：`primary onPrimary primaryContainer onPrimaryContainer secondary secondaryContainer onSecondaryContainer tertiary error onError errorContainer onErrorContainer surface surfaceContainerLow surfaceContainer surfaceContainerHigh surfaceContainerHighest onSurface onSurfaceVariant outline outlineVariant`，加 `scrim`（`Qt.rgba(0,0,0,0.32)`，放在 `Theme.qml` 內，lint 豁免）。
  - 形狀 `readonly property int`：`shapeXs 4, shapeSm 8, shapeMd 12, shapeLg 16, shapeXl 28, shapeFull 999`。
  - 字級 `int`：`labelS 11, labelM 12, labelL 14, bodyM 14, bodyL 16, titleM 16, titleL 22, headlineS 24`。
  - 狀態 / 動畫：`real statePressed 0.10, stateDisabled 0.38`；`int durShort 100, durMedium 250`；`var easeStandard: [0.2, 0, 0, 1, 1, 1]`（用於 `easing.type: Easing.BezierSpline; easing.bezierCurve`）。
  - 舊名稱別名（保留，值改為 M3 角色）：`accent = primary`、`accentInk = onPrimary`、`bg = surface`、`panel = surfaceContainer`、`panelHi = surfaceContainerHigh`、`line = outlineVariant`、`text = onSurface`、`textDim = onSurfaceVariant`、`red = error`、`cyan = tertiary`；`orange` 保留為警告色（暗 `#FF7A1A` / 亮 `#D95A00`，不變）。`swatches` 的 `name` 與 `preview` 保留供 `ColorSwatches` 使用，移除 `dark` / `light` 欄位。
  - 保留不變：`dark`、`isNight`、`gap`、`pad`、`statusBarH`、`insetTop`、`insetBottom`、`railW`、`touchMin`、`accentName`、`accentLabel()`、`fontXs/Sm/Md/Lg`（值不變，仍被大量使用，Task 10 才收斂）。
- Produces（`Main.qml`）：stage `Item` 上設定 `Material.theme`、`Material.accent`、`Material.primary`（= `Theme.primary`）、`Material.background`（= `Theme.surface`）、`Material.foreground`（= `Theme.inkSurface`），子樹自動繼承。**設在 stage 而非根 `Window`**（Window 上的附加屬性傳遞未驗證）；`Window.color` 改 `Theme.surface`。

- [ ] **Step 1:** 改 `Theme.qml`：`import "Palette.js" as Palette`（相對路徑）；`readonly property var roles: Palette.palettes[accentName][dark ? "dark" : "light"]`；其餘角色逐一綁 `roles.<key>`。`accentName` 找不到時退回 `"yellow"`（沿用現行預設行為）。
- [ ] **Step 2:** `main.cpp` 改樣式；`Main.qml` 加 `import QtQuick.Controls.Material`，設定 stage 的 Material 屬性，刪除 `import QtQuick.Effects`。
- [ ] **Step 3:** `.\scripts\dev.ps1 -NoRun; .\scripts\check.ps1 -Quick`，預期通過（警告為 0）；開啟 `build\shots\` 目視：深 / 淺色整體換了配色，版面未壞（元件外觀此時還是舊的，這是預期的）。
- [ ] **Step 4:** 開啟設定頁截圖，確認 Slider 已是 Material 外觀、沒有 `Material` 附加屬性相關警告。
- [ ] **Step 5:** 提交。

---

### Task 4: 移除背景拼貼，狀態列改 surface 色

**Files:**
- Delete: `UI/qml/components/BackgroundCollage.qml`、`UI/qml/components/CollageItem.qml`
- Modify: `UI/CMakeLists.txt`（移除兩條）、`UI/qml/Main.qml`（移除 `BackgroundCollage {}` 與其背景 `Rectangle`；狀態列）

**Interfaces:**
- Consumes: Task 3 的 `Theme.surface`、`Theme.inkSurface`、`Theme.inkSurfaceVariant`、`Theme.primary`、`Theme.orange`（警告色）。

- [ ] **Step 1:** 刪檔與 CMake 條目；stage 背景改 `Theme.surface`。
- [ ] **Step 2:** `Main.qml` 狀態列：底色 `Theme.surface`（不透明）、時間 `Theme.inkSurface`、日期 `Theme.inkSurfaceVariant`、四個圖示（menu、Wi-Fi、LAN、PC）顏色 `Theme.inkSurface`，選單開啟時 `Theme.primary`，訊號弱 `Theme.orange`；移除所有 `"#ffffff"` 與 `Qt.rgba(0,0,0,0.78)`。
- [ ] **Step 3:** `Card.qml` 的 `Qt.alpha(Theme.panel, 0.9)` 改不透明（拼貼已移除，不需要透出）。
- [ ] **Step 4:** build 後 `.\scripts\check.ps1 -Quick`，預期通過；目視淺色首頁：狀態列文字與圖示清楚可見。
- [ ] **Step 5:** 提交。

---

### Task 5: 圖示換成 Material Symbols

**Files:**
- Create: `UI/scripts/icons.json`（`{ "<app icon name>": "<material symbol name>" }`）、`UI/scripts/gen_icons.py`
- Create（產生物，要提交）: `UI/fonts/MaterialSymbolsRounded.ttf`（靜態子集）、`UI/qml/components/IconGlyphs.js`（`.pragma library`，`var glyphs = { "<app name>": "\uXXXX" }`）
- Create: `UI/fonts/licenses/MaterialSymbols_Apache2_LICENSE.txt`
- Delete: `UI/fonts/fa-solid-900.ttf`、`UI/fonts/licenses/FontAwesome_Free_LICENSE.txt`
- Modify: `UI/qml/components/Icon.qml`、`UI/CMakeLists.txt`（`IconGlyphs.js` 入 `QML_FILES`）、`UI/src/main.cpp:21` 註解

**Interfaces:**
- Produces: `Icon { name: string; size: int; color: color }` 對外不變；`name` 仍是 App 現有的名稱（`apps arrow-down … wifi`，含 `wifi-0`…`wifi-3`、`lan`、`wake`、`module`、`partly` 等，全部 key 取自現有 `Icon.qml` 的 `glyphs`）。`wifi-N` 對應 `wifi_off`、`network_wifi_1_bar`、`network_wifi_2_bar`、`wifi`（名稱以字型 codepoints 檔實際存在者為準）。
- 字型 family 為 `Material Symbols Rounded`，`weight` 400，`pixelSize = size`。

- [ ] **Step 1:** 先向使用者說明並取得同意再下載：檔案 = Google `material-design-icons` repo（github.com/google/material-design-icons）`variablefont/` 下的 `MaterialSymbolsRounded[FILL,GRAD,opsz,wght].ttf` 與同名 `.codepoints`，標明大小，下載到 `UI/build/_dl/`（新的空目錄，不進版控）。
- [ ] **Step 2:** 寫 `gen_icons.py`：以 `fontTools.varLib.instancer` 釘住 `FILL=0 GRAD=0 opsz=24 wght=400`，用 `fontTools.subset` 只保留 `icons.json` 內用到的 codepoint，輸出 `fonts/MaterialSymbolsRounded.ttf` 與 `IconGlyphs.js`；`icons.json` 中任何名稱不在 codepoints 檔就以非 0 結束並列出（`python -m pip install fonttools` 前先告知）。
- [ ] **Step 3:** 填 `icons.json`（每個現有 App 圖示名挑最貼近的 Material Symbol，圓角 outline 風格），執行產生器，預期印出 `ok: <N> glyphs, <size> KB`，字型檔小於 100 KB。
- [ ] **Step 4:** 改寫 `Icon.qml`：移除 `QtQuick.Shapes`、手繪 Wi-Fi `Shape`、`slash` 疊字、Font Awesome 的字符表；`import "IconGlyphs.js" as G`，單一 `Text` 顯示 `G.glyphs[name]`；找不到名稱時顯示空字串並 `console.warn` 一次。
- [ ] **Step 5:** 加授權檔、刪 Font Awesome 檔案與授權；`main.cpp` 註解的 "icons: Font Awesome" 改為 Material Symbols。
- [ ] **Step 6:** build 後 `.\scripts\check.ps1 -Quick`，預期通過且 `.log` 內 `fonts:` 行列出 `Material Symbols Rounded`、不再有 `Font Awesome`；目視狀態列、導覽列、設定清單圖示都正常顯示（不是方框）。
- [ ] **Step 7:** 提交。

---

### Task 6: `RbButton`、`RbSwitch`、`RbSlider`

**Files:**
- Modify: `UI/qml/components/RbButton.qml`、`RbSwitch.qml`、`RbSlider.qml`
- Modify: 呼叫端只在新增 `kind: "text"` 時才會動到（本 task 不改呼叫端）

**Interfaces:**
- `RbButton`（根仍是 `Item`，不能直接用 `Button` 當根：`Button.icon` 是 grouped property，會和 `property string icon` 衝突）：`text: string`、`icon: string`（Icon 名稱）、`kind: string`、`signal clicked()`、`implicitWidth` / `implicitHeight`（高 `Theme.touchMin`）。`kind` 取值：`primary`（filled，`primary` / `onPrimary`）、`secondary`（預設，tonal，`secondaryContainer` / `onSecondaryContainer`）、`warn`（filled，`Theme.orange` / 白或深色依亮度）、`danger`（filled，`error` / `onError`）、**新增** `text`（無底色，文字與圖示 `primary`，給彈窗的取消鍵）。
- `RbSwitch`（根仍是 `Item`）：`checked: bool`、`signal toggled(bool checked)`，行為不變；內含 Material `Switch`。
- `RbSlider`：維持 `Slider` 為根，屬性 `from 0 / to 100 / stepSize 1 / implicitHeight Theme.touchMin` 不變，移除自訂 `background` / `handle`。

- [ ] **Step 1:** 先讀 `C:\Compiler\Qt\6.8.3\mingw_64\qml\QtQuick\Controls\Material\Button.qml`，確認在 6.8 中 `flat` / `highlighted` / `Material.background` / `Material.foreground` 各自的實際視覺，決定每個 `kind` 的屬性組合；`warn` / `danger` / `text` 用 `Material.background` 與 `Material.foreground` 指定。內容項（icon + text）用 `Button.contentItem` 放 `Icon` 與 `Text`。圓角用 `Material.roundedScale: Material.FullScale`（M3 按鈕是全圓角）；若 6.8 沒有此屬性，改覆寫 `background` 的 `radius`。
- [ ] **Step 2:** `Material.elevation: 0`。按壓效果用 Material 內建的 ripple / state layer，不再用自訂 `scale` 動畫。停用時 `opacity` 用 `Theme.stateDisabled` 對應的 0.38。
- [ ] **Step 3:** `RbSwitch` 的 `checked` 綁定必須在使用者點擊後復原：`Switch { checked: root.checked; onToggled: { root.toggled(checked); checked = Qt.binding(() => root.checked) } }`（Review Focus 5）。
- [ ] **Step 4:** `RbSlider` 改為純 Material `Slider`；把 `import QtQuick.Controls.Basic` 改成與 Task 3 一致的 import。
- [ ] **Step 5:** build + `.\scripts\check.ps1 -Quick`，預期通過；目視 PC 頁（四種 kind 的按鈕並排）、設定頁（Switch 開 / 關、Slider）截圖。
- [ ] **Step 6（手動）:** `.\scripts\dev.ps1`，進設定頁連點某個 Switch 與一個 Slider，確認畫面隨 `Settings.values` 變化；再用 mock 的 `Ctrl+O`（PC 上線 / 離線）確認 PC 頁按鈕的啟用 / 停用外觀。
- [ ] **Step 7:** 提交。

---

### Task 7: `Card` 與 `NavRail`

**Files:**
- Modify: `UI/qml/components/Card.qml`、`UI/qml/components/NavRail.qml`
- Modify（因 `tagColor` 改名）: `UI/qml/components/PcCard.qml`、`PomodoroCard.qml`、`ConfirmDialog.qml`（之後 Task 8 會整個重寫，這裡只改名）、`UI/qml/pages/PcPage.qml`

**Interfaces:**
- `Card`：保留 `title`、`headerContent`、`default` 內容 alias、`body`、`clickable`、`signal clicked()`；`tagColor` 改名 `titleColor: color`（預設 `Theme.inkSurfaceVariant`）；新增 `property color fillColor: Theme.surfaceContainer`、`property int radius: Theme.shapeMd`。外觀：填色圓角矩形，無邊框，標題為 `titleM` 級文字（`Font.Medium`）顯示在內容區上方（取代彩色標籤方塊）；`clickable` 時按壓疊 `Theme.inkSurface` 10% state layer（`Theme.statePressed`）。內容區位置規則（左右 `Theme.pad`、頂部在標題下方）保持不變，使現有頁面不需要調整座標。
- `NavRail`：`model: [{icon, label}]`、`currentIndex`、`signal activated(int)` 不變。外觀：`Theme.surface` 底；每格高 `height / model.length`；選中項在圖示後方畫 48×28 的 `Theme.secondaryContainer` 全圓角 pill，圖示 `onSecondaryContainer`，標籤 `onSurface`；未選中圖示與標籤 `onSurfaceVariant`；標籤 `labelS`、`elide: Text.ElideRight`、寬度不超過 `Theme.railW`（Review Focus 4）。

- [ ] **Step 1:** `Card.qml` 重寫上述外觀；`titleColor` 取代 `tagColor`，同時把四個呼叫端（`PcCard`、`PomodoroCard`、`PcPage`、`ConfirmDialog`）的 `tagColor:` 改為 `titleColor:`（PcCard / PcPage：上線 `Theme.accent`、離線 `Theme.textDim`；Pomodoro：沿用原 `mainColor` 邏輯；ConfirmDialog 先給 `Theme.error`）。
- [ ] **Step 2:** `NavRail.qml` 重寫；pill 位置與圖示垂直置中，標籤在 pill 下方；按壓回饋用 pill 的短暫放大或 state layer（二選一，實作者決定）。
- [ ] **Step 3:** build + `.\scripts\check.ps1`（完整矩陣，不含 `-Lint`），預期通過。
- [ ] **Step 4:** 目視 zh_TW 與 en 的七頁：卡片標題不重疊、導覽列 7 個標籤在 56 px 寬內不溢出（en 的 "Calendar"、"Settings" 最容易出問題）；淺色下導覽列可讀。
- [ ] **Step 5:** 提交。

---

### Task 8: 彈窗改 M3

**Files:**
- Create: `UI/qml/components/DialogSurface.qml`
- Modify: `UI/CMakeLists.txt`（加 `DialogSurface.qml`）
- Modify: `UI/qml/components/ConfirmDialog.qml`、`PickerDialog.qml`、`ModuleDialog.qml`、`ReminderPopup.qml`、`QuickMenu.qml`
- Modify: `UI/qml/settings/SettingsAbout.qml:23`（`Stripes` 用法）；若 `Stripes` 之後無人使用，刪除 `Stripes.qml` 與 CMake 條目

**Interfaces:**
- Produces `DialogSurface`（`Item`，填滿父層）：`property string title`、`property int surfaceWidth: 420`、`property bool dismissable: true`、`signal dismissed()`、`default property alias content`（放在 surface 內文區）。外觀：`Theme.scrim` 遮罩（點擊遮罩且 `dismissable` 時發 `dismissed()`；不可關閉時吞掉觸控）；置中的 `Theme.surfaceContainerHigh`、圓角 `Theme.shapeXl`（28）、內距 24 的表面；標題 `headlineS`、`onSurface`。**淡入淡出由各彈窗自己的根 `opacity` 負責（沿用現有 `Behavior`，時長改 `Theme.durShort`）。**
- 公開 API 全部不變：`ConfirmDialog.ask(title, message, confirmText, onYes)` / `close()`、`PickerDialog.pick(title, options, current, cb)` / `close()`、`QuickMenu.open()` / `close()` / `opened` / `dialog`、`ModuleDialog.open(slot)`、`ReminderPopup` 現有訊號與屬性。

- [ ] **Step 1:** 先讀 `ModuleDialog.qml`、`ReminderPopup.qml`、`SettingsAbout.qml` 全文，列出它們目前的公開屬性、函式、訊號（寫在 commit 訊息或 history 草稿），改完後逐一比對沒有少。
- [ ] **Step 2:** 寫 `DialogSurface.qml`；`ConfirmDialog`、`PickerDialog`、`ModuleDialog`、`ReminderPopup` 改用它。按鈕列右對齊，取消用 `RbButton { kind: "text" }`，確認用 `primary`（`ConfirmDialog` 的確認用 `danger`）。移除各彈窗自己的 `#000000` 遮罩與 `Stripes` 裝飾。
- [ ] **Step 3:** `PickerDialog`：選項列改 M3 單選清單（左側 Radio 指示 + 文字；選中項 `primary` 的實心圓點，列按壓疊 state layer），不再用左側 4 px 色條與勾勾圖示。高度規則維持（最多約 5 列後捲動）。
- [ ] **Step 4:** `QuickMenu`：外觀為 M3 menu —— `Theme.surfaceContainer`、圓角 `shapeMd`、無標題列（拿掉 "Quick actions" 標題，若該字串因此不再使用，同步從 `.ts` 清掉）、每列 48 高、前置圖示 `onSurfaceVariant`（危險項 `error`）、列按壓疊 state layer；列之間不畫分隔線。位置維持在選單按鈕下方（`x: 10`、`y: Theme.statusBarH + 4`）。
- [ ] **Step 5:** build + `.\scripts\check.ps1`，預期通過；目視 `--dialog 1..4` 的 dark / light 截圖。
- [ ] **Step 6:** 檢查 `build\shots\` 中 `--size 1280x720` 的彈窗截圖：遮罩蓋滿視窗、表面置中、各元素比例與 800×480 時一致（Review Focus 3）。
- [ ] **Step 7:** 提交。

---

### Task 9: 設定清單與其餘元件

**Files:**
- Modify: `UI/qml/settings/SettingItem.qml`、`SettingHeader.qml`、`SliderItem.qml`、`SettingsDetail.qml`、`SettingsList.qml`、`SettingsAbout.qml`、`SettingsAppearance.qml`（`ColorSwatches` 的呼叫）
- Modify: `UI/qml/components/RingTimer.qml`、`ColorSwatches.qml`、`WeatherIcon.qml`、`SpeedGauge.qml`、`NetSpeed.qml`

**Interfaces:**
- `SettingItem` 公開屬性 / 訊號不變（`icon title summary valueText isSwitch checked chevron info`、`trailing`、`clicked()`、`toggled(bool)`）。外觀：M3 List Item —— 高 56（有 `summary` 時 72）、前置圖示 `onSurfaceVariant`（不再用 accent 色）、標題 `bodyL` `onSurface`、輔助文字 `bodyM` `onSurfaceVariant`、右側數值 `primary`、列按壓疊 state layer；移除底部 1 px 分隔線，改成清單群組之間用 `outlineVariant` 的 `SettingHeader` 分隔。`SettingHeader`：`labelL`、`primary` 色的群組標題。
- `RingTimer`：保留屬性；外觀改 M3 circular progress（軌道 `secondaryContainer`、進度 `primary`、圓端點、線寬約 8）。
- `SpeedGauge` / `NetSpeed` / `WeatherIcon` / `ColorSwatches`：只做 token 對映與必要的色彩調整（`Theme.cyan` 保留為 tertiary 色，圖表第二色），不改邏輯與座標。

- [ ] **Step 1:** 先確認 `SettingItem` 的高度改動不會讓 `SettingsDetail` 等容器的總高溢出 480；需要時調整容器的 `spacing` 或可捲動性（不動資訊架構）。
- [ ] **Step 2:** 逐檔改外觀；所有顏色走 `Theme` 角色，不寫常數色。
- [ ] **Step 3:** build + `.\scripts\check.ps1`，預期通過；目視設定頁各分類（`--page 6 --section 0..6`，必要時用 `Extra` 傳 `--section,N`）dark / light、zh_TW / en。
- [ ] **Step 4:** 目視外觀設定頁：9 個 accent 色票在深 / 淺模式下都可辨識，白 / 黑兩色不會消失在背景。
- [ ] **Step 5:** 提交。

---

### Task 10: 頁面逐頁調整

**Files:**
- Modify: `UI/qml/pages/CalendarPage.qml`、`WeatherPage.qml`、`AppsPage.qml`、`HomePage.qml`、`PcPage.qml`、`ModulesPage.qml`、`SettingsPage.qml`
- Modify: `UI/qml/components/WeatherCard.qml`、`PomodoroCard.qml`、`LaunchCard.qml`、`PcCard.qml`

**Interfaces:** 無新介面；全部消費前面 task 的 `Theme` 角色。

- [ ] **Step 1:** 逐頁處理：把仍使用舊 token 的地方改為 M3 角色名稱（`Theme.panel` → `Theme.surfaceContainer`、`Theme.text` → `Theme.inkSurface`、`Theme.textDim` → `Theme.inkSurfaceVariant`、`Theme.line` → `Theme.outlineVariant` 等）；字級改用 `labelS … headlineS`；寫死的圓角 / 邊框（`strokeWidth: 2`）改 `Theme.shape*` 與無邊框；清單 / 卡片內的分隔線只保留必要的。改完後 `Theme.bg / panel / panelHi / line / text / textDim / accent / accentInk / fontXs…fontLg` 這些別名若已無人使用就從 `Theme.qml` 移除（`grep` 確認）。
- [ ] **Step 2:** 日曆頁：事件來源色點（Google vs 其他）改用 `primary` / `tertiary`；天氣頁：頁面標題與卡片標題的層次符合 `titleL` / `titleM`。
- [ ] **Step 3:** build + `.\scripts\check.ps1`，預期通過（含 `--size 1280x720` 首頁）。
- [ ] **Step 4:** 目視全部截圖（七頁 × dark / light × zh_TW / en，首頁 × 9 accent）；逐張找：文字被裁切、元素重疊、對比不足、殘留舊風格（硬邊矩形、彩色標籤）。發現的問題在本 task 內修掉。
- [ ] **Step 5:** 提交。

---

### Task 11: 文件、授權與最終驗證

**Files:**
- Modify: `docs/frontend-plan.md`、`docs/history.md`、`docs/plan.md`
- Modify: `UI/i18n/riserbot_zh_TW.ts`（以及英文 ts，若專案有）
- Modify: `UI/CMakeLists.txt`（確認沒有殘留已刪檔案）

**Interfaces:** 無。

- [ ] **Step 1:** `docs/frontend-plan.md`：新增「設計系統（M3）」章節（色彩角色與 accent 色表產生方式、形狀 / 字級 / 動畫 token、元件對照、彈窗為何不用 `Popup`、圖示來源與重新產生步驟、`check.ps1` 用法）；移除第 64 行附近的「背景拼貼」說明；`Card` 的 `tagColor` 說明改 `titleColor`。
- [ ] **Step 2:** `docs/plan.md`：`grep` 與 UI 外觀、圖示（Font Awesome）、背景相關的描述並更新；沒有就不改。
- [ ] **Step 3:** `.ts`：執行 CMake 的 `update_translations` target（或 `lupdate`），確認新 / 移除的 `qsTr` 字串正確，沒有殘留 `unfinished` 的新項目（中英都補）；`QuickMenu` 標題字串若已移除，確認 `.ts` 已清掉。
- [ ] **Step 4:** 最終驗證：`.\scripts\dev.ps1 -Clean -NoRun`（乾淨重建），`.\scripts\check.ps1 -Lint`，預期兩者結束碼皆 0；全矩陣截圖再看一遍首頁與設定頁兩種模式。
- [ ] **Step 5:** `docs/history.md` 記錄：決策（方案 A、不用 QmlMaterial 的原因、彈窗維持 stage 內 Item）、驗證結果與**環境「PC mock，Qt 6.8.3 MinGW」**、**未在 Pi 實機驗證的清單**：Material 樣式屬性（`roundedScale` 等）在 Pi 實際 Qt 版本的可用性、CM4 上的流暢度、Material Symbols 字型於 eglfs 的顯示、1280×720 實際面板的縮放。
- [ ] **Step 6:** 提交文件（一個 commit），`git status` 預期乾淨。
