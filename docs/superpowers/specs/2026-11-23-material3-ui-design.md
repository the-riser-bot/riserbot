# Pi UI 改用 Material 3 — 設計文件

狀態：待確認（2026-11-23）｜範圍：`02_Software_Riserbot/device/frontend`（Qt 6 QML）

## 目的

把 riserbot-frontend 整個改成 Android Material 3 的外觀與互動，讓它看起來像 Android 平板的系統介面。
不引入第三方 UI 套件，使用 Qt 內建的 Material 樣式，不足的部分用自製元件補上。

## 為什麼不用第三方套件

GitHub 上找到的候選都不適合：

- hypengw/QmlMaterial：要 Qt 6.8 以上、Qt 私有模組、C++20、DBus，約 400 個 C++ 檔，沒有發佈版本，README 未提 eglfs / ARM。
- Qaterial、qml-material、fluid：非 M3 或已停止維護。
- qt-material-ui：Widgets + Python，不是 QML。

Pi 的 Qt 版本尚未在實機確認（Debian Bookworm 是 6.4.2，Trixie 是 6.8.2）。專案目前要求 6.5 以上，不再往上提高。

## 目標

- 七個頁面（日曆、天氣、應用、首頁、PC、模組、設定）與所有彈窗都是 M3 外觀，深色與淺色都要正確。
- 沿用既有 9 色 accent 設定，`appearance.mode`、`appearance.accent` 的 key 與值不變。
- 不新增協定欄位、不動後端、不動 ViewModel。
- Pi（CM4）上維持流暢：不使用即時陰影與 `MultiEffect`。

## 非目標

- 不做桌布取色（Material You 動態配色）、不做 M3 Expressive。
- 不改版面資訊架構（七頁的順序、循環捲動、手勢維持現狀）。
- 不在這次宣稱 Pi 實機已驗證；只在 PC mock 驗證，history.md 如實記錄。

## 反目標（做出來也算失敗）

- 為了貼近 M3 而讓 CM4 掉幀、或要求 Pi 升級 Qt。
- 新舊兩套元件並存（舊的 `Rb*` 與新的各寫一份）。
- 彈窗在非 800×480 的面板上位置或大小跑掉。

## 做法比較

| | 說明 | 取捨 |
|---|---|---|
| **A. Qt 內建 Material 樣式（已選）** | `QQuickStyle` 改 `Material`，標準控制項（Button、Switch、Slider、RadioDelegate…）直接帶 M3 外觀；缺的元件自製 | 無新依賴、Pi 上不用多裝東西；但 Qt 沒有 NavigationRail、Card，且部分控制項的 M3 變體要實測 |
| B. QmlMaterial | 元件最齊 | 依賴重、Qt 6.8+、Pi 可行性未知 |
| C. 全自製 | 完全掌控 | 工作量最大，且要重寫標準控制項的行為 |

選 A 的理由：依賴最少，而且專案本來就大量自製元件，頁面只看 `Rb*` 與 `Theme`，替換面小。

## 設計

### 1. 樣式與色彩（`main.cpp`、`Main.qml`、`Theme.qml`）

- `main.cpp`：`QQuickStyle::setStyle("Basic")` 改為 `"Material"`。
- `Main.qml`：`import QtQuick.Controls.Material`；在根 `Window` 上設 `Material.theme`（由 `Theme.dark` 決定）、`Material.accent` / `Material.primary`（由 `Theme.accent` 決定）。移除沒有使用的 `import QtQuick.Effects`。
- `Theme.qml` 保留現有名稱（`Theme.accent`、`Theme.text`…，頁面不用改），內容改為 M3 色彩角色：surface 與 5 級 surfaceContainer、onSurface、onSurfaceVariant、outline / outlineVariant、primary / onPrimary、primaryContainer / onPrimaryContainer、secondaryContainer、error。
- 9 個 accent 各自產生深色與淺色的整組角色色。「白」「黑」沒有 M3 對應概念，維持中性灰系。
- 另加形狀（圓角 4 / 8 / 12 / 16 / 28 / full）、字級（M3 的 Display…Label，按 800×480 縮放）、state layer（按壓 10%）、動畫時長與曲線。
- 立體感一律用 tonal 疊色，不用陰影（Qt Material 的 elevation 是即時模糊陰影，CM4 吃不消）；所有 Material 控制項明確設 `Material.elevation: 0`。

### 2. 元件

保留 `Rb*` 的對外屬性與訊號，呼叫端不用改；內部改包 Qt Material 控制項：

| 現有 | 改為 |
|---|---|
| `RbButton`（primary / secondary / warn / danger） | 包 `Button`：Filled / Tonal / Outlined / Error。Qt 6.8 實際提供哪些變體由實作時確認，缺的用 background 補 |
| `RbSwitch`、`RbSlider` | 包 Material `Switch`、`Slider` |
| `Card` | 自製：Filled / Outlined 容器（`Rectangle` 加 tonal 色），移除左上角彩色標籤，標題改成卡片內 Title 字級 |
| `NavRail` | 自製 Navigation Rail（Qt 沒有）：surface 底色、選中項有 pill 指示器與小標籤 |
| 狀態列 | surface 底色（原為半透明黑） |
| `ConfirmDialog`、`PickerDialog`、`ModuleDialog`、`ReminderPopup`、`QuickMenu` | 維持「stage 內的覆蓋 Item」寫法（不改用 `Popup`），因為 `Popup` 在 window 的 overlay 層，不吃 stage 的縮放；外觀改 M3（28 圓角、scrim、tonal 表面），內部按鈕與選項用 Material 控制項 |
| `RingTimer` | M3 圓形進度條樣式 |
| `SettingItem` 等設定清單 | M3 List Item：前置圖示 + 主文字 + 輔助文字 |
| `Icon` | Font Awesome 換成 Material Symbols Rounded（Apache 2.0）。只收錄用到的圖示，裁成靜態子集放 `fonts/`。Wi-Fi 圖示改用字型內的 `network_wifi_*_bar`，移除 `Shape` 手繪 |

### 3. 背景

移除 `BackgroundCollage.qml`、`CollageItem.qml`（含 CMakeLists 的條目與 `Main.qml` 的使用）。頁面背景為純 surface 色。`Card` 目前的 0.9 透明度一併拿掉。

### 4. 文件與授權

- `docs/frontend-plan.md`：新增「設計系統（M3）」章節，移除背景拼貼的描述。
- `docs/history.md`：記錄決策與驗證結果，標明環境「PC mock」，Pi 實機未驗證。
- `fonts/licenses/`：加入 Material Symbols 的 Apache 2.0 授權檔；移除 Font Awesome 後刪除其檔案與授權。
- 新增字串一律 `qsTr()`，並更新 `riserbot_zh_TW.ts`（預期幾乎沒有新字串）。

## 限制

- 專案維持 Qt 6.5 以上；`Material.roundedScale` 等屬性是否在 Pi 實際安裝的 Qt 版本中可用，要在 Pi 上確認（尚未確認）。
- 開發用 Qt 6.8.3（MinGW），以 `dev.ps1` 啟動 mock backend，`shot.ps1` 截圖。
- 依 AGENTS.md：一項完成一個 commit；行為改變時同一次改動更新對應文件。

## 驗證

- PC mock：七個頁面 × 深 / 淺色 × 至少 3 種 accent（含白、黑）× 中 / 英語言，以 `shot.ps1` 截圖檢查；各彈窗（picker、confirm、quick menu、module dialog、提醒）各截一次。
- 視窗縮放：用非 800×480 的視窗大小檢查彈窗位置。
- 效能與 Qt 版本相容性：Pi 實機未驗證，列入 history.md 的未驗證清單。

## 留給實作者決定

- accent 角色色的產生方式：用 material-color-utilities 離線算出色表寫進 Theme（建議），或在 Theme 內用 HSL 近似推導。
- 圖示子集的裁切工具（例如 fonttools `pyftsubset`）與實際收錄清單。
- 各元件在 800×480 下的尺寸細節（觸控最小高度維持 `Theme.touchMin` 46）。
- 各頁面卡片重排時的間距微調。

## 實作順序（每項一個 commit）

1. 先把工作區目前未提交的 PC 頁面改動收尾提交。
2. 切換到 Material 樣式 + `Theme` 色彩 / 形狀 / 字級。
3. 移除背景拼貼，狀態列與導覽列改 surface 色。
4. `Icon` 換成 Material Symbols。
5. `RbButton`、`RbSwitch`、`RbSlider`。
6. `Card` 與 `NavRail`。
7. 各彈窗。
8. 設定清單與各頁面逐頁調整。
9. 文件與授權檔。
