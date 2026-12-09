# 桌面端「快速啟動」設定頁設計

日期：2026-12-10　狀態：已核可，已實作　對應 plan.md F8

## 目的

桌面端目前只能手動編輯 `launcher.json` 來管理快速啟動的 App，而且只能啟動 `.exe`。要加入 Steam、Discord 這類靠 URI 或 `.lnk` 啟動的程式就做不到。這次加上設定頁，讓使用者在桌面端自己管理清單，並讓 `.lnk`／URI 可以啟動。

## 目標與非目標

目標：
- 設定頁可新增（預設範本、自訂檔案、自訂 URI）、編輯、刪除、上下移動、立即測試。
- `.exe`、`.lnk`、URI 都能啟動。
- 每次修改立即寫檔並重送 `launcher.catalog` 給 Pi。

非目標：
- 系統匣選單列出清單（plan.md F8 另一項，下一輪）。
- 拖曳排序（改用上下移動按鈕）。
- macOS／Linux 的啟動實作與範本（介面預留，只做 Windows）。
- 協定變更：`launcher.catalog`、`app.launch` 不動。

反目標：Pi 不能因此取得任何新的執行能力。真實路徑仍只存在桌面端，Pi 只能送 `id`。

## 方案（已選）

1. 啟動：新增 `IAppLauncher` 介面（`platform/`），`WinAppLauncher` 用 `ShellExecuteW` 實作。`AgentController` 改依賴它。落選：直接用 `QDesktopServices`（不能傳引數、WSL 無法測）、`cmd /c start`（跳脫風險）。
2. 編輯：新增 `LauncherModel`（QML 單例 `Launcher`）包住 `LauncherStore`，每次修改原子寫入 `launcher.json`，再發 `changed()` 讓 `AgentController` 重送 catalog。落選：QML 直接寫 JSON（驗證會有兩份）。
3. 排序：上下移動按鈕。落選：拖曳（成本高，收益小）。

## 設計

**檔案格式**：沿用現有 JSON。`path` 除了可執行檔路徑，也可以是 `.lnk` 路徑或 URI（`scheme://…`，scheme 為 `^[a-z][a-z0-9+.-]{1,31}$`）。`args` 只對可執行檔有效，URI 與 `.lnk` 忽略。

**LauncherStore**：新增 `save()`（寫暫存檔再 rename）、`setApps()`、移動與刪除所需的小方法；驗證規則集中在這裡，ViewModel 與讀檔共用。新增 `isUri(path)`。

**IAppLauncher**：`bool open(const QString &path, const QStringList &args)`，並提供 `exists(path)` 讓 `AgentController` 回報 `not_found`；URI 的 `exists` 表示該 scheme 已註冊處理程式（實作時修正，原寫「URI 視為存在」）。`AgentController` 建構子多收一個 `IAppLauncher*`；`app.launch` 的錯誤碼不變（`unknown_id`、`not_found`、`spawn_failed`）。

**LauncherModel**（實作時改名並放在 `agentcore`，只依賴 QtCore，因為 GUI 在 WSL 無法建置、放這裡才測得到）：提供 `apps`（QAbstractListModel，欄位 id、name、icon、path、args）、`templates`（尚未加入且偵測到已安裝的範本）、`add(...)`、`update(id, ...)`、`remove(id)`、`move(id, delta)`、`test(id)`（結果以 `testResult(id, ok, error)` 回報）。`id` 由名稱產生（小寫、非法字元改 `-`，重複加數字）。達 24 個時 `add` 失敗並回報原因。

**範本**（Windows）：計算機（`calc.exe`）、記事本（`notepad.exe`）、Steam（`steam://open/main`）、Discord、Spotify。偵測：經 `IAppLauncher::exists(path)`；URI 類查 `HKCR\<scheme>` 的 `URL Protocol`，其餘查檔案或 PATH。

**UI**：導覽列新增第四項「快速啟動」（圖示沿用 device/frontend 同一份圖示表）。頁面：清單（圖示、名稱、路徑摘要、上移／下移／測試／編輯／刪除）；「從範本加入」與「自訂」兩個入口；編輯對話框含名稱、路徑（`FileDialog` 選檔，或直接輸入 URI）、引數、圖示選擇。離線不影響編輯。

**文字**：新字串用 `qsTr()`，更新 `riserbot_desktop_zh_TW.ts`。

## 影響

- 改動：`LauncherStore`、`AgentController`（建構子與 `launch`）、`main.cpp`、`Main.qml`、`NavRail.qml`、`CMakeLists.txt`、`tst_agentcontroller.cpp`。
- 新增：`IAppLauncher.h`、`WinAppLauncher`、`LauncherModel`、`LauncherPage.qml` 與編輯對話框、新的測試。
- 文件：plan.md F8（拖曳改按鈕、已做／未做標示）、history.md。
- 受影響功能：Pi 的快速啟動行為不變；既有 `launcher.json` 相容。

## 風險與驗證

- `WinControl` 從未在 Windows 編譯過，`WinAppLauncher` 同樣只能在 Windows 驗證。Windows 專屬程式碼壓到最小，其餘用假的 `IAppLauncher` 在 WSL 測。
- WSL 可驗證：`LauncherStore` 儲存與驗證、`LauncherModel` 的新增／刪除／移動／上限、`AgentController` 用假啟動器的四種結果；設定頁只能用 qmllint 與 stub 單例截圖（桌面 GUI 只在 Windows 建置，`--page 3` 截圖需在 Windows 做）。
- **未驗證，需 Windows 實機**：`ShellExecuteW` 啟動 `.exe`／`.lnk`／URI、登錄檔偵測、`FileDialog` 選檔、測試按鈕。

## 交給貢獻者

zh_TW 翻譯字串，以及在 Windows 實機走一次「加入 Steam 範本、立即測試、從 Pi 點擊」，結果記入 history.md。
