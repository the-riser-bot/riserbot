# 首頁時鐘：你要做的部分（程式碼指導）

分支 `feat/home-clock-weather`。代理人已完成 Task 1–6（開發開關、字體、`ClockMath`／`ClockDial`、`ClockView`、合併卡、狀態列時鐘在首頁隱藏，並在「外觀」放好預覽）。下面 4 項是你的，順序建議 1 → 2 → 3，4 在實機上做。完成第 1 項後告訴代理人，它會補 zh_TW 翻譯（Task 7）。

路徑縮寫：`FE` = `02_Software_Riserbot/device/frontend`。環境：

```bash
export CMAKE_PREFIX_PATH=$HOME/Qt/6.8.3/gcc_64 LD_LIBRARY_PATH=$HOME/Qt/6.8.3/gcc_64/lib
cd FE && scripts/dev.sh -n          # 只建置，不執行
```

---

## 1. 設定項：時鐘排版、時鐘字體

### 1a. 預設值：`FE/src/SettingsViewModel.cpp`

找到 `appearance.accent` 那一行（約第 51 行），在它後面加兩行。

Before：
```cpp
        {"appearance.mode", "light"},         // dark | light | auto (auto follows the night hours)
        {"appearance.accent", "blue"},        // red orange yellow green blue indigo violet white black
```
After：
```cpp
        {"appearance.mode", "light"},         // dark | light | auto (auto follows the night hours)
        {"appearance.accent", "blue"},        // red orange yellow green blue indigo violet white black
        {"appearance.clockFont", "system"},   // system | lcd | pixel | bentham | bungee (Theme.clockFonts)
        {"appearance.clockLayout", "horizontal"},   // horizontal | vertical | analog
```

為什麼需要：現在 `ClockWeatherCard` 讀不到值時用 `|| "system"` 退回預設，加上預設值後設定畫面才讀得到目前值。

### 1b. 設定項：`FE/qml/settings/SettingsAppearance.qml`

代理人已放好「Clock」標題和預覽，檔尾有一行 `// TODO(contributor): ...`。做兩件事：

**(1)** 在檔案上方 `modeOpts` 後面加選項清單：
```qml
    readonly property var layoutOpts: [
        { label: qsTr("Horizontal"), value: "horizontal" },
        { label: qsTr("Vertical"), value: "vertical" },
        { label: qsTr("Analog"), value: "analog" }
    ]
    // Labels come from Theme.clockFonts so the font table stays the single source.
    readonly property var fontOpts: Theme.clockFonts.map(f => ({ label: f.label, value: f.key }))
```

**(2)** 用下面兩個 `SettingItem` 取代 `// TODO(contributor)` 那一行（寫法與上面的「Theme mode」相同）：
```qml
    SettingItem {
        width: parent.width
        icon: "clock"
        title: qsTr("Clock layout")
        valueText: root.labelFor(root.layoutOpts, root.s["appearance.clockLayout"])
        onClicked: root.choose(qsTr("Clock layout"), root.layoutOpts, "appearance.clockLayout")
    }
    SettingItem {
        width: parent.width
        icon: "note"
        title: qsTr("Clock font")
        summary: root.s["appearance.clockLayout"] === "analog" ? qsTr("Digital layouts only") : ""
        valueText: root.labelFor(root.fontOpts, root.s["appearance.clockFont"])
        onClicked: root.choose(qsTr("Clock font"), root.fontOpts, "appearance.clockFont")
    }
```
`icon` 只能用 `scripts/icons.json` 裡有的名稱（`clock`、`note` 都有；想換圖示請看那個檔）。

### 驗證

```bash
scripts/dev.sh -- --screen settings --section 3 --lang en
```
點「Clock layout」選「Analog」，上方預覽變成表盤，且字體項下方出現「Digital layouts only」；選「Vertical」＋「LCD dot matrix」，回首頁（`Alt+Left`）看時鐘卡是否同步。關掉重開後設定要保留（mock 會存，實機看 `/etc/riserbot/config.json`）。

### 文件

`docs/frontend-plan.md` 第 66 行（設定分類順序那行）後面補一句：「外觀分類另有時鐘排版與字體（`appearance.clockLayout`、`appearance.clockFont`），含即時預覽。」

---

## 2. 字級係數調校：`FE/qml/theme/Theme.qml`

`clockFonts` 每一筆有 `scale`（目前全是 `1.0`）。它乘在「剛好塞進卡片的字級」上，沒有上限保護，所以大於 1 時要自己確認不溢出。

Before（節錄）：
```qml
        { key: "lcd",    family: "NEI LED V2", scale: 1.0, weight: Font.Normal, label: qsTr("LCD dot matrix") },
        { key: "bentham", family: "Bentham", scale: 1.0, weight: Font.Normal, label: qsTr("Bentham") },
```
我看截圖的初步觀察（請你用眼睛確認，不要照抄）：
- `lcd` 的字形在字框裡偏小（直排尤其明顯），可以從 `1.3` 試起，往 `1.6` 加。
- `bentham` 是襯線字體，數字是舊式數字（`0` 像小寫 o、`4` 的下半部會往下掉），這是字體本身的設計；`1.0` 看起來大小合適，只需確認直排兩行不互相壓住。
- `pixel`（Press Start 2P）每個字接近正方形，橫排剛好，直排兩行貼得很近，可試 `0.9`。
- `system`、`bungee` 先維持 `1.0`。

### 驗證

```bash
for f in system lcd pixel bentham bungee; do for l in horizontal vertical; do
  build/linux/riserbot-frontend --page 0 --clock-layout $l --clock-font $f --time 12:34 --lang en \
     --screenshot build/shots/tune-$l-$f.png
done; done
```
（先 `export QT_QPA_PLATFORM=offscreen`，改完 Theme 要重新 `scripts/dev.sh -n`。）打開 `build/shots/tune-*.png` 檢查三件事：數字沒有被卡片邊緣截斷、直排兩行沒有互相壓住、字沒有小到看不清。再跑一次 `scripts/check.sh`（會產生完整的 `clock-*` 矩陣，含 `--time 00:05`、`23:59` 與 1280×720）並看沒有 FAIL。

### 文件

不用另外記，調出來的數字已在 `Theme.qml`。

---

## 3. 文件

### 3a. `docs/frontend-plan.md`

**第 54 行（主畫面）**，把「左上今日天氣（點進天氣畫面）」換成：

Before：
```
左上今日天氣（點進天氣畫面）
```
After：
```
左上時間＋日期＋今日天氣的合併卡（`ClockWeatherCard`，時鐘字體與排版見設定 > 外觀；點進天氣畫面）
```

**第 79 行（字體）**，句尾「全部使用標準字重」之前加：

```
首頁時鐘另有 5 種字體（`Theme.clockFonts`）：Google Sans Flex、NEI LED V2（LCD 點矩陣，7×13 點矩陣，等寬，檔案 `NeiLedV2-Regular.ttf`）、Press Start 2P、Bentham、Bungee，皆 OFL 1.1（NEI LED V2 見其授權檔備註），授權檔在 `fonts/licenses/`。
```

**第 80 行（狀態列）**，在「左 = 時鐘、日期」後面補：

```
（首頁時隱藏，因為首頁的時鐘卡已有；從首頁開 App 畫面時會重新出現）
```

**第 101 行附近（§6 狀態表）**，新增一列：

```
| 首頁時鐘（5 字體 × 橫排／直排／類比，`ClockWeatherCard`）、設定 > 外觀 > 時鐘 | 完成（PC mock 以 `scripts/check.sh` 截圖矩陣驗證；Pi 實機未驗證） |
```

並把第 106 行的 `scripts/check.ps1` 之類舊檔名若有出現就順手改成 `check.sh`（只在你看到時；與這次功能無關，不改也可）。

### 3b. `docs/history.md`

在「決策」表（第 22 行後面，依日期新增在表尾）新增一列，欄位：日期｜決策｜理由／取代關係：

```
| 2026-11-26 | 首頁左上改為時間＋日期＋天氣合併卡（`ClockWeatherCard`）；時鐘 5 種字體（Google Sans Flex、NEI LED V2、Press Start 2P、Bentham、Bungee）× 3 種排版（橫排、直排、類比），設定 > 外觀新增 `appearance.clockFont`／`appearance.clockLayout`；狀態列時鐘在首頁隱藏；`WeatherCard` 只留天氣畫面用的版本。僅 PC mock 截圖驗證（`scripts/check.sh` 125+ 張、`tst_clockmath` 5 項通過），Pi 實機字體渲染與 CM4 效能未驗證 | 原本想用 Petitinho，授權不明改用 Bungee（OFL）；LCD 點矩陣欄位先後試過 Doto、Pixelify Sans，最後用 NEI LED V2（V1 的字體檔內嵌非商業授權，改用附完整 OFL 的 V2）；類比表盤不使用字體設定 |
```

「目前成果」表（第 10 行）的 Pi UI 那列，備註欄後面補「；首頁時鐘卡與字體僅 PC 截圖驗證」。

---

## 4. Pi 實機檢查

沒有檔案要改。部署：`FE/scripts/deploy.sh`（見檔頭說明）。在 CM4 上逐項看：

1. 三種排版 × 五種字體：有無截斷、重疊、字體缺字（NEI LED V2、Press Start 2P 只有數字與冒號要正常）。
2. 切換設定時卡片更新是否順暢，類比表盤每分鐘走針是否流暢（沒有掉格）。
3. 首頁與其他頁切換時，狀態列的時鐘出現／消失有沒有閃一下。
4. CPU 使用率有沒有比改之前明顯升高（`top`）。

把結果寫進 `docs/history.md` 的同一列（把「Pi 實機…未驗證」改成實測結果與日期，環境寫 Pi hardware）；若有問題先記錄再跟代理人討論。

---

## 完成後

1. 每一項各自 commit（一個項目一個 commit）。
2. 告訴代理人第 1 項完成，它會做 Task 7（zh_TW 翻譯、`lupdate`、`scripts/check.sh -l` 全跑）並做最後的整分支審查。
