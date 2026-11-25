# 首頁「時間＋日期＋天氣」合併卡與時鐘樣式設計

狀態：已確認方向，等待最終核可（2026-11-26）
範圍：`02_Software_Riserbot/device/frontend`（Pi UI）

## 目的

首頁左上現在只放天氣，時間只在頂端狀態列。把時間、日期與天氣合成一張卡，時鐘的字體與排版可以在「設定 > 外觀」調整，讓首頁一眼看到時間和天氣，並可依個人喜好換風格。

## 目標

- 首頁左上顯示一張合併卡：時間、日期、今日天氣。
- 時鐘字體 5 種：
  - `system`：Google Sans Flex
  - `lcd`：LCD 點矩陣
  - `pixel`：Press Start 2P
  - `aldrich`：Aldrich
  - `bungee`：Bungee
- 時鐘排版 3 種：`horizontal`（時：分）、`vertical`（時在上、分在下）、`analog`（類比時鐘）。
- 「設定 > 外觀」新增「時鐘」區段，可選字體與排版，並有即時預覽。
- 設定值寫入 `appearance.clockFont`、`appearance.clockLayout`，重開機後保留。

## 非目標

- 不做秒針、秒數顯示、12/24 小時制切換、時區（維持現有 `HH:mm`）。
- 不改狀態列時鐘的樣式；只在首頁隱藏它（見「已確認的決定」）。
- 不改天氣頁與天氣資料流程，也不動 IPC schema（這兩個設定只在 Pi 本地）。
- 不用 `Canvas`、`MultiEffect`、即時陰影（CM4 效能，沿用 frontend-plan.md 的規則）。

## 反目標（做出來也算失敗）

- 換字體時數字寬度跳動，導致時間左右抖動。
- 窄卡（約 310×200）放不下，文字被截斷或和天氣重疊。
- 中文或英文語系下日期溢出卡片。

## 已確認的決定

1. **狀態列時鐘**：在第一個畫面（首頁）隱藏，其他頁面照常顯示。判斷方式是「目前頁是首頁，且沒有開啟任何 App 畫面」；從首頁點進天氣等 App 畫面時，首頁的大時鐘被蓋住，所以狀態列時鐘（時間與日期）要重新出現。（App 畫面這部分是我的解讀，若不對請指正。）
2. **日期**：沿用 `LocaleManager.dateText()`（中文 `11月26日 週四`，英文 `Thu, Nov 26`），三種排版都顯示。
3. **類比時鐘不使用字體設定**：表盤只畫刻度與指針，數字不顯示。字體選項在類比排版時照樣可選，並顯示摘要「僅數位排版使用」。
4. **Bungee 取代 Petitinho**：Petitinho 授權不明，改用 Google Fonts 的 Bungee（OFL，可隨專案散佈），由代理人下載並安裝，授權檔放 `fonts/licenses/`。
5. **LCD 點矩陣字型用 NEI LED V2**（FontSpace，SIL OFL 1.1）。V1 的字體檔內嵌「FontStruct Non-Commercial License」與頁面的 OFL 矛盾，所以改用 V2：套件附有完整 OFL 授權文字，README 明確寫可商用與嵌入硬體；字體檔 metadata 只寫「FontStruct License」，已在 `fonts/licenses/NeiLedV2_OFL.txt` 備註。

## 其他判斷（代理人的選擇）

- 無秒針、無秒數、無 12/24 小時制切換，維持 `HH:mm`。

## 做法比較

| 做法 | 說明 | 取捨 |
|---|---|---|
| A（採用） | 新增 `ClockWeatherCard`（卡片）＋ `ClockView`（依字體與排版畫時間）＋ `ClockDial`（類比表盤）。天氣區段只放精簡摘要，天氣頁維持 `WeatherCard` 不變 | 元件分工清楚，天氣頁零風險。代價是首頁天氣摘要與 `WeatherCard` 的 compact 模式有部分重複，所以首頁改用新卡後，`WeatherCard` 的 compact 分支可刪除，只留 detailed |
| B | 直接在 `WeatherCard` 加時鐘區段與模式 | 檔案少，但天氣頁也被牽動，卡片同時兩種職責 |
| C | 合併卡橫跨整個上排，PC 卡下移 | 空間寬裕，但要重排首頁，影響 PC 卡與其他卡的比例 |

選 A：影響範圍最小，也符合「小改動重用既有元件，不做平行實作」，所以 `WeatherCard` 的 compact 分支同一次變更中刪除。

## 設計

### 元件（`qml/components/`）

- `ClockWeatherCard.qml`：`Card` 外框，標題「現在」。上方放 `ClockView`，下方放日期，最下方放一行天氣（`WeatherIcon`＋溫度＋描述＋高/低溫）。點擊開啟天氣頁（`openScreen("weather")`，與現在一致）。
- `ClockView.qml`：屬性 `family`、`layout`、`now`。
  - `horizontal`：`HH:mm` 一行。
  - `vertical`：`HH` 在上、`mm` 在下，兩行置中。
  - `analog`：載入 `ClockDial`。
  - 字級由卡片可用高度與字體的比例係數決定（每種字體各一個係數，放在 `Theme`），避免像素字型過寬。
  - 數字寬度固定：先試 `font.features: { "tnum": 1 }`，不行就把每個數字放在固定寬度的格子內（Press Start 2P、NEI LED V2 本來就等寬；Aldrich、Bungee 與 Google Sans Flex 不等寬，必須用固定寬度格子）。
- `ClockDial.qml`：圓形表盤。12 個刻度、時針與分針用 `Rectangle` 加 `Rotation`（以 `Clock.now` 計算角度），顏色用 Theme 角色（刻度 `outline`、時針 `inkSurface`、分針 `primary`）。

### 字體（`fonts/`）

- 新增 NEI LED V2、Press Start 2P、Aldrich、Bungee 的 `.ttf` 與各自的 OFL 授權檔放進 `fonts/licenses/`。`main.cpp` 的 `loadFonts()` 已會載入整個 `fonts/` 資料夾，不必改。
- `Theme.qml` 新增 `clockFonts`（key → 家族名 ＋ 字級係數 ＋ 顯示名稱），由 `ClockView` 與設定頁共用。
- 中文 fallback：時鐘只有數字，不受影響；日期維持內文字體（Google Sans Flex ＋ CJK）。

### 設定（`SettingsViewModel.cpp` 預設值）

```
appearance.clockFont   = "system"      // system | lcd | pixel | aldrich | bungee
appearance.clockLayout = "horizontal"  // horizontal | vertical | analog
```

### 設定畫面（`SettingsAppearance.qml`）

在「主題」「主題色」之後新增區段「時鐘」：
1. 預覽：以 `ClockView` 顯示目前設定的時間，高約 90px，即時反映選擇。
2. 時鐘排版（`SettingItem` ＋ `choose()` 彈窗）。
3. 時鐘字體（同上；類比排版時摘要顯示「僅數位排版使用」）。

### 字串（`i18n/riserbot_zh_TW.ts`）

新增：Clock、Clock layout、Clock font、Horizontal、Vertical、Analog、System font（Google Sans Flex）、LCD dot matrix、Retro console、Aldrich、Bungee、Digital layouts only，以及卡片標題與預覽相關字串。

## 影響與風險

- 會改的檔案：`Main.qml`（狀態列時鐘在首頁隱藏）、`HomePage.qml`、`WeatherCard.qml`（刪 compact 分支）、`SettingsAppearance.qml`、`SettingsViewModel.cpp`、`Theme.qml`、i18n、`fonts/`、`scripts/check.sh` 的截圖矩陣、`frontend-plan.md`（§3 首頁、§4 字體、§6 狀態）、`history.md`。
- 可能受影響：首頁版面（卡片高度與天氣字級縮小）、天氣頁（改動 `WeatherCard` 時需回歸截圖）。
- 字體檔大小增加（四個 ttf，合計約數百 KB，建置時複製到 exe 旁）。
- 驗證環境：PC mock（`dev.sh`、`shot.sh`、`check.sh`）。**Pi 實機的字體渲染與 CM4 效能未驗證**，完成後在 history.md 如實註明。
- 「只存值、尚無實際效果」的設定：無。

## 驗證計畫

- 截圖矩陣：3 排版 × 5 字體× 中英文 × 深淺色，檢查無截斷、無重疊、數字不抖動。
- `check.sh` 的 QML 警告與色碼 lint 通過。
- 設定頁切換後首頁立即更新，重啟後保留。
- 天氣頁截圖與改動前相同。

## 分工

原則：核心流程（卡片、排版切換、字體載入、首頁接線）由代理人做；設定項、調校、文件與實機檢查交給你。每項都是獨立的小件，不會互相卡住，順序由代理人先搭好骨架（含預留位置與測試資料），你再接手。

### 代理人完成

- `ClockWeatherCard.qml`、`ClockView.qml`（橫排、直排、字體套用、字級與等寬處理）。
- 四個 OFL 字體檔與授權檔（NEI LED V2、Press Start 2P、Aldrich、Bungee），含 `fonts/licenses/`。
- `Theme.clockFonts` 表的骨架（key、家族名、顯示名稱；字級係數先填暫定值 1.0）。
- `HomePage.qml` 換成新卡、`WeatherCard.qml` 刪 compact 分支並回歸天氣頁截圖。
- `ClockDial.qml`（刻度、時針、分針）與 `ClockView` 對它的接線。
- `scripts/check.sh` 的截圖矩陣（3 排版 × 字體 × 語系 × 深淺色）。
- zh_TW 翻譯：你完成設定項後（或字串定稿後），執行 `lupdate` 並補齊 `riserbot_zh_TW.ts`（時鐘、橫排、直排、時鐘樣式、LCD 點矩陣、懷舊遊戲機等）。

### 留給你

| # | 項目 | 檔案與位置 | 怎麼做 | 怎麼驗證 | 文件 |
|---|---|---|---|---|---|
| 1 | 設定項：時鐘排版、時鐘字體 | `qml/settings/SettingsAppearance.qml`、`src/SettingsViewModel.cpp` 預設值 | 仿現有的「主題模式」：定義 `layoutOpts`、`fontOpts`，各一個 `SettingItem`＋`choose()`；預設值加兩行（`horizontal`、`system`）。預覽區我先放好，你只接選項 | 設定 > 外觀切換，首頁即時更新，重開後保留 | frontend-plan.md §3 設定分類一句 |
| 2 | 字級係數調校 | `Theme.qml` 的 `clockFonts` | 各字體在窄卡中的大小不同：每種字體試 0.6～1.2，讓橫排與直排都不截斷、不貼邊。像素字型通常要縮小 | `shot.sh` 看 3 排版 × 5 字體；對照「反目標」三項 | 無 |
| 3 | 文件 | `frontend-plan.md` §3、§4、§6；`history.md` | 首頁卡片描述、字體清單與授權、狀態表新增一列；history 記決策與驗證環境（PC mock） | 無 | 同左 |
| 4 | Pi 實機檢查 | 無檔案 | 在 CM4 上看三種排版、五種字體的渲染與流暢度，記下結果 | 目測與截圖 | history.md 的實機欄位 |

代理人的骨架完成後，會逐項交付：檔案、預留位置、before/after 範例。需要審查時你告訴我。若你想把其中某項交回給我做，說「這項直接做」即可。
