# NetSpeed Bars Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Pc 頁的網速改成佔滿寬度的單列版面，Rx、Tx 各有一條依近期峰值縮放的進度條。

**Architecture:** `PcViewModel` 保存最近 60 筆樣本的 `max(down, up)`，對 QML 提供 `netScaleMBs`。`NetSpeed.qml` 用 `bars` 屬性切換進度條版面，只有 `PcPage` 開啟。

**Tech Stack:** Qt 6.8 / C++17 / QML、CMake + Ninja、Qt Test。

**Spec:** `docs/superpowers/specs/2026-11-26-netspeed-bars-design.md`

> 實作中變更：首頁也改用進度條版面，`bars` 屬性移除；以 spec 為準。

下列路徑除 `docs/` 外，都相對於 `02_Software_Riserbot/device/frontend/`。

## Global Constraints

- `netScaleMBs`：最近 60 筆樣本中 Rx、Tx 的最大值，下限 1.0；離線時清空。
- `bars` 預設 `false`；`false` 時外觀與現在相同（首頁 `PcCard.qml` 不修改）。
- 版面：`↓ [進度條] 4.1 MB/s  ↑ [進度條] 0.5 MB/s`，兩組各佔一半寬度。
- Rx 用 `Theme.primary`，Tx 用 `Theme.tertiary`；QML 不寫死色碼。
- 不改協定與後端，不新增字串、設定項或相依套件。
- 遵守 `docs/coding-style.md`。

## Review Focus

- 一次大流量後恢復小流量：刻度要在 60 筆樣本後降回來（Task 1 測試）。
- PC 離線再上線：不能沿用離線前的峰值（Task 1 測試）。
- 閒置（0 或遠小於 1 MB/s）：進度條接近空白，不能除以零或放大雜訊（Task 1 測試）。
- 高速網路（例如 `1180.0 MB/s`）：數字完整顯示，不蓋到進度條或超出卡片（Task 2 數字欄寬度與截圖）。
- 英文與繁中、深色與淺色：單列在 800x480 不溢出（Task 2 截圖）。

---

### Task 1: PcViewModel 的網速刻度

**Files:**
- Modify: `src/PcViewModel.h`
- Test: `tests/tst_riserbotclient.cpp`

**Interfaces:**
- Produces: `Q_PROPERTY(double netScaleMBs READ netScaleMBs NOTIFY changed FINAL)`；QML 讀 `Pc.netScaleMBs`，值永遠 >= 1.0。

- [ ] **Step 1: 寫失敗的測試**

在 `private slots:` 加入，並 `#include "PcViewModel.h"`：

```cpp
    void netScaleTracksRecentPeak()
    {
        auto *pc = PcViewModel::instance();
        const auto sample = [pc](double down, double up) {
            pc->setStats(0, 0, 0, 0, 0, 0, 0, 0, down, up);
        };
        pc->setConnection(false, false);
        pc->setConnection(true, false);
        QCOMPARE(pc->netScaleMBs(), 1.0);
        sample(0.2, 0.1);
        QCOMPARE(pc->netScaleMBs(), 1.0);          // floor
        sample(2.0, 8.0);
        QCOMPARE(pc->netScaleMBs(), 8.0);          // shared by down and up
        for (int i = 0; i < 59; ++i)
            sample(3.0, 0.0);
        QCOMPARE(pc->netScaleMBs(), 8.0);          // still inside the 60 samples
        sample(3.0, 0.0);
        QCOMPARE(pc->netScaleMBs(), 3.0);          // peak dropped out
        pc->setConnection(false, false);
        QCOMPARE(pc->netScaleMBs(), 1.0);          // cleared when offline
        pc->setConnection(true, false);
        QCOMPARE(pc->netScaleMBs(), 1.0);
    }
```

- [ ] **Step 2: 確認測試失敗**

在 VS 2022 x64 開發環境中（Qt 在 `C:/Compiler/qt/6.8.3/msvc2022_64`）：

```
cmake -S . -B build/test -G Ninja -DCMAKE_BUILD_TYPE=Debug -DCMAKE_PREFIX_PATH=C:/Compiler/qt/6.8.3/msvc2022_64 -DRISERBOT_BUILD_TESTS=ON
cmake --build build/test --target tst_riserbotclient
```

Expected: 編譯失敗，`netScaleMBs` 不是 `PcViewModel` 的成員。

- [ ] **Step 3: 在 `src/PcViewModel.h` 實作 `double netScaleMBs() const`**

用 `QList<double>` 保存最近 60 筆樣本（常數命名 `kNetSamples`）。`setStats` 加入 `max(down, up)` 並丟掉超出的舊樣本；`setConnection` 在 `online == false` 時清空。兩者都在 `emit changed()` 之前完成。getter 回傳樣本最大值與 1.0 兩者較大者。

- [ ] **Step 4: 確認測試通過**

```
cmake --build build/test --target tst_riserbotclient
ctest --test-dir build/test -R tst_riserbotclient --output-on-failure
```

Expected: `100% tests passed`。

### Task 2: NetSpeed 進度條版面

**Files:**
- Modify: `qml/components/NetSpeed.qml`
- Modify: `qml/pages/PcPage.qml:82`
- Modify: `i18n/riserbot_zh_TW.ts`（只有行號）

**Interfaces:**
- Consumes: `Pc.netDownMBs`、`Pc.netUpMBs`、`Pc.netScaleMBs`
- Produces: `NetSpeed { property bool bars: false }`

- [ ] **Step 1: 改寫 `NetSpeed.qml`**

根元件改為 `RowLayout`；Rx、Tx 兩組用同一個檔內 inline component，避免重複。`bars: true` 時兩組各 `Layout.fillWidth` 且 `preferredWidth` 相同，進度條填滿剩餘寬度，填滿比例 `Math.min(1, speed / Pc.netScaleMBs)`；軌道用 `Theme.surfaceContainerHigh`（與 `SpeedGauge` 一致）。數字欄在 `bars: true` 時固定寬度（用 `TextMetrics` 量 `%1 MB/s` 代入 `8888.8`）並靠右。`bars: false` 時不顯示進度條，間距與現在相同（組內 6、兩組間 22）。檔頭依 coding-style 放流程圖註解。

- [ ] **Step 2: 修改 `PcPage.qml`**

```qml
                NetSpeed {
                    Layout.fillWidth: true
                    bars: true
                }
```

- [ ] **Step 3: 更新翻譯行號並建置**

```
cmake --build build/test --target update_translations
cmake --build build/test
```

Expected: 建置成功；`git diff i18n/` 中 `NetSpeed` 只有 `location` 行號變動。`lupdate` 若改到其他 context，還原那些部分。

- [ ] **Step 4: 截圖驗證（mock backend）**

對 `--page 1`（Pc 頁）與 `--page 0`（首頁），各以 `--lang zh_TW`、`--lang en`、`--theme dark`、`--theme light` 組合執行：

```
build/test/riserbot-frontend.exe --page 1 --lang en --theme dark --screenshot <scratchpad>/pc-en-dark.png
```

Expected: 輸出沒有 `TypeError|ReferenceError|Binding loop|Cannot assign`；Pc 頁單列不溢出、兩條進度條可辨識；首頁外觀與修改前相同。再暫時把 mock 的下載值改成 `1180.0` 截一張確認數字欄，之後還原。

- [ ] **Step 5: 回報與 commit**

回報截圖結果與未驗證項目。貢獻者同意後才 commit（含 spec、plan、程式碼），訊息：`frontend: network speed bars on the PC page`。

## 留給貢獻者

- `docs/history.md`：記錄此項決定（近期峰值縮放、僅 Pc 頁）與驗證環境（PC mock / Pi hardware）。
- CM4 實機：`scripts/deploy.sh` 後確認 Pc 頁進度條長度可辨識、更新時不卡頓。
