# 桌面端快速啟動設定頁 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 桌面端新增「快速啟動」設定頁，可管理 `launcher.json` 清單，並讓 `.exe`、`.lnk`、URI 都能啟動。

**Architecture:** 可測試的邏輯全放在只依賴 QtCore 的 `agentcore`：`LauncherStore` 加上寫檔與驗證、新的 `LauncherModel`（QAbstractListModel）負責新增／編輯／刪除／移動／測試／範本、`IAppLauncher` 介面隔離平台啟動。Windows 專屬的 `WinAppLauncher` 只是 `ShellExecuteW` 與登錄檔查詢的小封裝。QML 頁只呼叫 `Launcher`（`LauncherModel` 以 `qmlRegisterSingletonInstance` 註冊）。

**Tech Stack:** Qt 6.8.3、C++17、QtTest、Qt Quick Controls 2（Material）、Windows API（ShellExecuteW、登錄檔）。

**Spec:** [docs/superpowers/specs/2026-12-10-launcher-settings-design.md](../specs/2026-12-10-launcher-settings-design.md)

## Global Constraints

- 清單上限 24 個；`id` 符合 `^[a-z0-9][a-z0-9_-]{0,31}$`；名稱 1–24 個 Unicode 碼點、無控制字元；`icon` 符合 `^[a-z0-9_-]{1,32}$`。
- URI 的 scheme 符合 `^[a-z][a-z0-9+.-]{1,31}$`，格式 `scheme://…`；單字母 scheme（`C:\`）不是 URI。
- 協定不變：Pi 只收到 `{id, name, icon}`，只能回傳 `id`；`app.launch.result` 的錯誤碼維持 `unknown_id`、`not_found`、`spawn_failed`。
- 檔案格式相容舊 `launcher.json`；寫檔用「暫存檔＋rename」。
- 新字串用 `qsTr()`；zh_TW 翻譯交給貢獻者，`.ts` 只放未翻譯條目。
- 風格依 [docs/coding-style.md](../../coding-style.md)：`Name.h`／`Name.cpp`、守衛 `RISERBOT_<DIR>_<FILE>_H_`、每個新原始檔開頭有流程圖註解。
- 桌面 GUI 與 `platformwin` 只在 Windows 建置；`agentcore` 與測試在 WSL 可建可跑。

## Review Focus

1. 名稱含中文、emoji 或重複名稱時，`id` 產生器要給出合法且不重複的 id（`add` 兩個「計算機」→ 兩個不同 id）。
2. 清單已滿 24 個時 `add` 必須失敗並回報原因，清單檔不變。
3. 對最上／最下一項再往上／下移，不得改變順序也不得寫檔、不得發 `changed()`。
4. `launcher.json` 損壞或被外部編輯時，Model 不得崩潰；外部編輯後 `AgentController` 的輪詢仍會重送 catalog。
5. 寫檔失敗（目錄唯讀）時 `add`／`update` 回報失敗，且記憶體中的清單不得和檔案不一致。

---

## File Structure

| 檔案 | 動作 | 職責 |
|---|---|---|
| `agent-core/LauncherStore.{h,cpp}` | 修改 | 驗證公開、`isUri`、`save`、`setApps`、URI 路徑可通過驗證 |
| `platform/IAppLauncher.h` | 新增 | 平台啟動介面 |
| `agent-core/AgentController.{h,cpp}` | 修改 | 改用 `IAppLauncher`；`republishCatalog()` 公開 |
| `agent-core/LauncherModel.{h,cpp}` | 新增 | QML 用的清單模型與編輯操作、範本 |
| `platform-win/WinAppLauncher.{h,cpp}` | 新增 | `ShellExecuteW`、登錄檔偵測 |
| `app/qml/LauncherPage.qml`、`LauncherEditDialog.qml` | 新增 | 設定頁與編輯對話框 |
| `app/qml/Main.qml`、`NavRail.qml`、`app/main.cpp`、`CMakeLists.txt` | 修改 | 第四頁、導覽、註冊、建置 |
| `tests/tst_launcher.cpp` | 新增 | Store 與 Model 測試 |
| `tests/tst_agentcontroller.cpp` | 修改 | 假 `IAppLauncher`、`.lnk`／URI 啟動結果 |
| `docs/plan.md`、`docs/history.md` | 修改 | F8 更新、結果記錄 |

---

### Task 1: LauncherStore 寫檔與 URI 驗證

**Files:**
- Modify: `agent-core/LauncherStore.h`, `agent-core/LauncherStore.cpp`
- Create: `tests/tst_launcher.cpp`
- Modify: `CMakeLists.txt`（新增 `tst_launcher`，連結 `agentcore Qt6::Test`，`add_test`）

**Interfaces:**
- Produces（`LauncherStore`）：
  - `static bool isUri(const QString &path)`
  - `static bool validApp(const LauncherApp &a)`：id、name、icon 合法，`path` 非空；`path` 若為 URI，scheme 必須合法。
  - `bool setApps(const QList<LauncherApp> &apps)`：逐項 `validApp`、無重複 id、不超過 24 個才接受，成功後 `save()`；任一項失敗回 false 且不改記憶體。
  - `bool save() const`：寫 `<file>.tmp` 再 rename，成功 true；寫完後更新 `m_mtime`、`m_size`，避免自己的寫入被 `reloadIfChanged` 當成外部修改。
  - `static constexpr int kMaxApps = 24`（公開）。

- [ ] **Step 1: 寫失敗的測試**（`tst_launcher.cpp`，QTemporaryDir 內的檔案）
  - `isUriRules`：`steam://open/main`、`discord://x` 為 true；`C:\Games\a.exe`、`calc.exe`、`://x`、`a://x` 為 false。
  - `setAppsSavesAndReloads`：`setApps` 兩項 → 回 true；新的 `LauncherStore` 對同檔 `reload()` 得到相同兩項（含 `args`）；`QFile::exists(file + ".tmp")` 為 false。
  - `setAppsRejectsBadInput`：重複 id、非法 id、25 個項目、空 path 各自回 false，檔案內容與先前相同。
  - `uriPathSurvivesReload`：path 為 `steam://open/main` 的項目存檔後 `reload()` 仍在。
  - `ownWriteIsNotAnExternalChange`：`setApps` 之後 `reloadIfChanged()` 回 false。
- [ ] **Step 2: 跑測試確認失敗**
  Run: `cmake -S . -B build/wsl -DRISERBOT_BUILD_TESTS=ON -DCMAKE_PREFIX_PATH=$HOME/Qt/6.8.3/gcc_64 && cmake --build build/wsl --target tst_launcher`
  Expected: 編譯失敗（符號未定義）。
- [ ] **Step 3: 實作** `isUri`、`validApp`、`setApps`、`save`。把 `reload()` 內聯的驗證改呼叫 `validApp`，行為（略過不合法項目並記 log）不變。檔頭註解的格式說明加上「path 可為 `.lnk` 或 URI」。
- [ ] **Step 4: 跑測試**
  Run: `ctest --test-dir build/wsl -R "tst_launcher|tst_agentcontroller" --output-on-failure`
  Expected: 全部 PASS（既有 `launcherStoreValidatesAndReloads` 仍過）。
- [ ] **Step 5: Commit** `desktop: LauncherStore can save and accepts URI paths`

---

### Task 2: IAppLauncher 與 AgentController

**Files:**
- Create: `platform/IAppLauncher.h`
- Modify: `agent-core/AgentController.{h,cpp}`, `CMakeLists.txt`（agentcore 的檔案清單加入 `platform/IAppLauncher.h`）, `tests/tst_agentcontroller.cpp`

**Interfaces:**
- Produces（`IAppLauncher`，皆在主執行緒呼叫）：
  - `virtual bool open(const QString &path, const QStringList &args) = 0;`：啟動，成功送出為 true。
  - `virtual bool exists(const QString &path) = 0;`：檔案或 PATH 內的程式存在；若是 URI，則該 scheme 已註冊處理程式。
- Produces（`AgentController`）：建構子 `AgentController(AgentClient*, IControl*, LauncherStore*, IAppLauncher*, QObject *parent = nullptr, int pollMs = 1000)`；`void republishCatalog()` 改為 public，直接送 `launcher.catalog`（不論有沒有變）。
- `launch(id)` 流程：找不到 id → `unknown_id`；`!exists(path)` → `not_found`；`!open(path, args)` → `spawn_failed`；其餘 ok。移除 `executableExists` 與 `QProcess` 的使用（搬進 `WinAppLauncher` 之外的平台實作，agent-core 不再碰程序啟動）。

- [ ] **Step 1: 寫失敗的測試**：在 `tst_agentcontroller.cpp` 加 `FakeAppLauncher`（記錄 `opened` 清單；`existing` 集合決定 `exists`；`failOpen` 旗標）。把既有 `reportsAndExecutes` 改用它，並新增：
  - `launchesUriAndLnk`：清單含 `steam://open/main` 與 `C:\x\a.lnk`，兩者在 `existing` 內 → 結果 ok，`opened` 依序記到完整 path 與 args。
  - `unregisteredUriIsNotFound`：URI 不在 `existing` → `error == "not_found"`，`opened` 為空。
  - `openFailureIsSpawnFailed`：`failOpen = true` → `spawn_failed`。
  - `republishSendsCatalogAgain`：呼叫 `republishCatalog()` 後 server 多收一筆 `launcher.catalog`。
- [ ] **Step 2: 跑測試確認失敗**（編譯失敗：建構子簽名）。
- [ ] **Step 3: 實作**上述介面與改寫 `launch`，更新檔頭流程圖註解。
- [ ] **Step 4: 跑測試**
  Run: `cmake --build build/wsl && ctest --test-dir build/wsl --output-on-failure`
  Expected: 全部 PASS。
- [ ] **Step 5: Commit** `desktop: AgentController launches through IAppLauncher`

---

### Task 3: LauncherModel

**Files:**
- Create: `agent-core/LauncherModel.h`, `agent-core/LauncherModel.cpp`
- Modify: `CMakeLists.txt`（agentcore 加入兩檔；`target_link_libraries` 不需新模組）, `tests/tst_launcher.cpp`

**Interfaces:**
- Consumes: `LauncherStore`（`apps()`、`setApps()`、`kMaxApps`、`isUri`）、`IAppLauncher::exists/open`。
- Produces（`class LauncherModel : public QAbstractListModel`，建構子 `LauncherModel(LauncherStore *store, IAppLauncher *launcher, QObject *parent = nullptr)`，兩者不歸它所有）：
  - Roles：`id`、`name`、`icon`、`path`、`args`（QStringList），`roleNames()` 提供同名。
  - `Q_INVOKABLE QString add(const QString &name, const QString &icon, const QString &path, const QStringList &args)`：成功回新 id；失敗回空字串並設 `lastError()`。
  - `Q_INVOKABLE bool update(const QString &id, const QString &name, const QString &icon, const QString &path, const QStringList &args)`
  - `Q_INVOKABLE bool remove(const QString &id)`
  - `Q_INVOKABLE bool move(const QString &id, int delta)`：delta 為 -1 或 +1；超出範圍回 false，不寫檔。
  - `Q_INVOKABLE void test(const QString &id)`：發 `testResult(id, ok, error)`，`error` 同 `app.launch.result` 的錯誤碼（`unknown_id`／`not_found`／`spawn_failed`）。
  - `Q_INVOKABLE QVariantList templates() const`：尚未加入、且 `exists(path)` 為 true 的範本，每項 `{key, name, icon, path}`；範本表為計算機（`calc`、`calc.exe`）、記事本（`edit`、`notepad.exe`）、Steam（`steam`、`steam://open/main`）、Discord（`chat`、`discord://`）、Spotify（`music`、`spotify:`）。圖示名稱須存在於 `device/frontend/qml/components/IconGlyphs.js`，否則改用該表內相近的名稱；URI 判斷用 `isUri`（注意 `spotify:` 沒有 `//`，範本 path 改為 `spotify://`）。
  - `Q_INVOKABLE QVariantMap addTemplate(const QString &key)` 不需要；範本由 QML 把 `{name, icon, path}` 傳給 `add`。
  - `QString lastError() const`（Q_PROPERTY，NOTIFY `lastErrorChanged`）、`int count()`（NOTIFY `countChanged`）、`int maxApps()` 常數屬性。
  - Signals：`changed()`（清單成功寫檔後發出，供 `main.cpp` 連到 `AgentController::republishCatalog`）、`testResult(QString id, bool ok, QString error)`。
  - `lastError` 的值：`limit`、`invalid`、`save_failed`、`not_found`（id 不存在）。
  - id 產生：名稱轉小寫，非 `[a-z0-9_-]` 字元換成 `-`，合併連續 `-`，去頭尾 `-`，空字串用 `app`，截到 28 字元；與現有 id 重複時加 `-2`、`-3`…。

- [ ] **Step 1: 寫失敗的測試**（`tst_launcher.cpp`，假 `IAppLauncher`、`QSignalSpy`）：
  - `addGeneratesUniqueIds`：加 `計算機` 兩次 → 兩個不同且合法的 id；加 `Steam!!` → `steam`。
  - `addEmitsChangedAndPersists`：`changed` 發一次，新 Store 讀得到。
  - `limitReached`：加滿 24 個後第 25 個回空字串、`lastError == "limit"`、檔案仍是 24 項、無 `changed`。
  - `moveBoundaries`：首項 `move(id, -1)`、末項 `move(id, +1)` 回 false、無 `changed`、檔案內容不變；中間項移動後順序與檔案一致。
  - `updateAndRemove`：`update` 改名與路徑後 Model 的 `data()` 反映；`remove` 後 `rowCount` 減一；不存在的 id 回 false 且 `lastError == "not_found"`。
  - `saveFailureKeepsMemory`：把檔案所在目錄設為唯讀（或指向不可寫路徑）→ `add` 回空字串、`lastError == "save_failed"`、`rowCount` 不變。
  - `testResults`：不存在 id → `unknown_id`；`exists` false → `not_found`；`failOpen` → `spawn_failed`；成功 → ok。
  - `templatesFilterInstalledAndAdded`：只回 `exists` 為 true 且尚未加入（以 path 比對）的範本。
  - `externalEditIsPickedUp`：外部改寫檔案後呼叫 `reloadFromStore()`（見 Step 3）讓 Model 反映新內容。
- [ ] **Step 2: 跑測試確認失敗**（編譯失敗）。
- [ ] **Step 3: 實作** `LauncherModel`。所有變更走同一個私有 `commit(QList<LauncherApp>)`：呼叫 `store->setApps`，成功才 `beginResetModel/endResetModel`（用 reset，簡單且清單最多 24 項）、發 `changed()`；失敗設 `lastError`。另提供 `void reloadFromStore()`，供 `main.cpp` 在 `AgentController` 偵測到外部變更時刷新（實作時在 `AgentController` 加 `signal catalogReloaded()`，於 `poll()` 的 `reloadIfChanged()` 為 true 時發出，並在 Task 2 的測試補一條斷言）。
- [ ] **Step 4: 跑測試**
  Run: `cmake --build build/wsl && ctest --test-dir build/wsl --output-on-failure`
  Expected: 全部 PASS。
- [ ] **Step 5: Commit** `desktop: LauncherModel edits the quick-launch list`

---

### Task 4: WinAppLauncher（Windows）

**Files:**
- Create: `platform-win/WinAppLauncher.h`, `platform-win/WinAppLauncher.cpp`
- Modify: `CMakeLists.txt`（`platformwin` 加檔，連結 `shell32 advapi32`）

**Interfaces:**
- Consumes: `IAppLauncher`、`LauncherStore::isUri`。
- Produces: `class WinAppLauncher : public IAppLauncher`。
  - `open`：`ShellExecuteExW`（`lpVerb = L"open"`、`SW_SHOWNORMAL`），`.exe` 的 `args` 以 Windows 命令列規則逐項加引號後組成 `lpParameters`；URI 與 `.lnk` 不帶引數。回傳值以 `ShellExecuteExW` 成功與否為準。
  - `exists`：URI → 讀 `HKEY_CLASSES_ROOT\<scheme>` 是否有 `URL Protocol` 值；含 `/` 或 `\` 的路徑 → `QFileInfo::exists`；單純名稱 → `QStandardPaths::findExecutable`（`calc.exe` 這類在 System32，需要時另用 `SearchPathW`）。

- [ ] **Step 1: 實作**，檔頭加流程圖註解。
- [ ] **Step 2: 盡可能驗證**：WSL 沒有 Windows 工具鏈，**無法編譯**。確認 `x86_64-w64-mingw32-g++` 是否存在；存在才做語法檢查（`-fsyntax-only`），不存在就在 history.md 記為未編譯。
- [ ] **Step 3: Commit** `desktop: WinAppLauncher (ShellExecute, registry lookup), not compiled on WSL`

---

### Task 5: 接線、設定頁與文件

**Files:**
- Modify: `app/main.cpp`, `app/qml/Main.qml`, `app/qml/NavRail.qml`, `CMakeLists.txt`（`RB_APP_QML` 加兩檔）, `app/i18n/riserbot_desktop_zh_TW.ts`, `docs/plan.md`（F8）, `docs/history.md`
- Create: `app/qml/LauncherPage.qml`, `app/qml/LauncherEditDialog.qml`

**Interfaces:**
- Consumes: `LauncherModel` 的全部 Q_INVOKABLE、屬性與訊號；`Icon`、`SettingRow`、`FieldBox`、`FilledComboBox`（既有元件，不另做平行實作）。
- Produces: `main.cpp` 建立 `WinAppLauncher`、`LauncherModel model(&launcher, &appLauncher)`，連 `model.changed → controller.republishCatalog`、`controller.catalogReloaded → model.reloadFromStore`，並在 `loadFromModule` 之前 `qmlRegisterSingletonInstance("RiserBotDesktop", 1, 0, "Launcher", &model)`。`AgentController` 的建構多帶 `&appLauncher`。

- [ ] **Step 1: 接線**上述 `main.cpp` 變更。物件宣告順序維持「`launcher`、`appLauncher`、`model`、`controller` 先於 engine」。
- [ ] **Step 2: `LauncherPage.qml`**（頁面標題字串「Quick launch」，加進 `Main.qml` 的 `pageTitles` 與 `NavRail.qml` 的 items，第四項，圖示用 IconGlyphs 內現有的 `apps` 或相近名稱；`--page 3` 可直接開啟）：
  - 清單：每列用 `SettingRow`，圖示、名稱、路徑摘要；右側四顆圖示鈕（上移、下移、測試、編輯）與刪除，鈕需 `Accessible.name`；首列上移與末列下移停用。
  - 頂部兩個入口：「從範本加入」（彈出 `Launcher.templates()` 清單，點選即 `Launcher.add`；沒有可加的範本時顯示提示）、「自訂」（開空白的編輯對話框）。
  - `Launcher.count >= Launcher.maxApps` 時兩個入口停用並顯示「已達上限」。
  - `Launcher.lastError` 非空時在頁面顯示對應的訊息；`testResult` 以頁內提示顯示成功或錯誤碼對應的文字。
- [ ] **Step 3: `LauncherEditDialog.qml`**：名稱（`FieldBox`）、路徑（`FieldBox`＋「瀏覽…」開 `FileDialog`，篩選 `*.exe *.lnk`，也可手動輸入 URI）、引數（單行文字，以空白分隔；路徑為 URI 或 `.lnk` 時停用）、圖示（`FilledComboBox`，選項為 IconGlyphs 中適合的名稱子集）。儲存呼叫 `Launcher.add` 或 `Launcher.update`；失敗時留在對話框並顯示 `lastError`。
- [ ] **Step 4: 驗證 QML**：
  Run: `qmllint -I $HOME/Qt/6.8.3/gcc_64/qml app/qml/LauncherPage.qml app/qml/LauncherEditDialog.qml app/qml/Main.qml app/qml/NavRail.qml`
  Expected: 無新增錯誤（`Launcher`、`Icon` 等單例／元件未解析的警告需以 stub 排除，不可忽略真正的錯誤）。另寫一個丟棄用的 stub 資料夾（放在 scratchpad，不進 repo），含假的 `Launcher` 單例與必要元件，以 `QT_QPA_PLATFORM=offscreen qml` 載入頁面並截圖，確認版面；做不到就在 history.md 記為「GUI 只能在 Windows 驗證」。
- [ ] **Step 5: 文件**：plan.md F8 把「目前只能手動編輯 JSON…尚未做」改成現況（設定頁、`.lnk`／URI 已做；系統匣選單尚未做；拖曳改為上下移動按鈕），history.md 新增一列並**如實**列出未驗證項目：`WinAppLauncher` 未編譯、GUI 未在 Windows 執行、`FileDialog`、`ShellExecute` 的 `.exe`／`.lnk`／URI、登錄檔偵測。
- [ ] **Step 6: zh_TW 字串**：以 `lupdate` 更新 `.ts`（`lupdate` 路徑在 `$HOME/Qt/6.8.3/gcc_64/bin`），翻譯**留給貢獻者**，不自行填寫。
- [ ] **Step 7: Commit** `desktop: quick-launch settings page`

---

## Self-Review

- Spec 涵蓋：新增／編輯／刪除／移動／測試（Task 3、5）、範本偵測（Task 3、4）、`.lnk`／URI 啟動（Task 2、4）、立即重送 catalog（Task 3、5）、24 個上限（Task 1、3）、文件與未驗證標示（Task 5）。系統匣選單與拖曳依 spec 列為非目標。
- 與 spec 的差異（實作時一併修正 spec）：① `IAppLauncher` 只有 `open` 與 `exists`，URI 的存在判斷改為「scheme 已註冊」（spec 原寫「URI 視為存在」並另有 `installed`）；② `LauncherModel` 放在 `agentcore`（只依賴 QtCore）而不是 `app/`，因為 GUI 在 WSL 不能建置，放在這裡才測得到；③ GUI 頁無法在 WSL 以真的 app 截圖，改用 qmllint 與 stub，spec「WSL 可驗證 `--page 3` 截圖」需更正。
- 型別一致：`IAppLauncher::open/exists`、`LauncherStore::setApps/save/isUri/validApp/kMaxApps`、`LauncherModel::add/update/remove/move/test/templates/reloadFromStore`、`AgentController::republishCatalog/catalogReloaded` 在各任務中名稱一致。
