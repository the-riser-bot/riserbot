# RiserbotClient Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Pi UI 能經本機 socket + NDJSON 連 riserbotd（`RiserbotClient`），`MockBackend` 保留為預設，附 fake riserbotd 供 PC 驗證。

**Architecture:** `RiserbotClient` 與 `MockBackend` 接同一組 ViewModel 的 `commandRequested` 訊號與 setter，由 `main.cpp` 的 `--backend` 擇一建立。fake riserbotd 是獨立的 Qt `QLocalServer` 執行檔。

**Tech Stack:** Qt 6.5+（Core、Network、Quick）、CMake、`QLocalSocket`/`QLocalServer`。

**Spec:** `docs/superpowers/specs/2026-11-24-riserbot-client-design.md`

**狀態（2026-11-24）：** Task 1–3 完成（commits `7f740e6`、`f726261`、`f8ee0b4`，分支 `feature/riserbot-client`，WSL 上測試通過）。Task 4–8 由貢獻者進行（Task 4 已動工）。實作與計畫的差異見文末「實作紀錄」。

## 分工（使用者要求「留給我的多一點」）

| 誰 | 做什麼 |
|---|---|
| 代理 | Task 1 `RiserbotClient`、Task 2 `--backend` 與 CMake、Task 3 fake-riserbotd 的骨架（交握、分行、指令回應） |
| **你** | Task 4 fake 的示範快照資料；Task 5 設定頁的「後端連線」顯示與中英字串；Task 6 文件（plan.md、history.md）；Task 7 在 Linux 驗證並新增 `scripts/dev.sh`；Task 8 `system.backend` 預設值與 `module.update` 的 `row`→`slot` |

每項「你」的任務都附：檔案與位置、前後對照、驗證方式、要更新的文件行。

## Global Constraints

- 協定只依 `shared/contracts/*.schema.json`，不改 schema。
- 單行上限 64 KiB，超過關閉連線。
- 重連退避 0.5 → 1 → 2 → 5 秒（封頂）；斷線期間指令直接丟棄、不排隊。
- 訊息一律有 `type`；未知 `type` 只 `qWarning`，不斷線。
- 新字串用 `qsTr()`，同步 `i18n/riserbot_zh_TW.ts`。
- 預設後端維持 `mock`，`dev.ps1`／`shot.ps1` 行為不變。
- 設定與密鑰不進程式碼或 commit。

## Review Focus

- 一個 TCP-style 封包含多行或半行：client 必須按行切，半行留待下次。
- 收到壞 JSON／非物件：丟棄該行並記錄，連線保持。
- 快照未完成（`sync.done` 前）斷線：重連後從頭收，ViewModel 不留半份狀態以外的錯亂。
- `pomodoro.state` 的 `state` 字串未知：忽略，不當成 idle。
- 重連期間 UI 送指令：丟棄，不在重連成功後補送。

---

### Task 1: RiserbotClient（代理）

**Files:**
- Create: `src/RiserbotClient.h`、`src/RiserbotClient.cpp`
- Test: `tests/tst_riserbotclient.cpp`（`QTest`，用 `QLocalServer` 當對端；CMake 目標 `tst_riserbotclient`，選項 `RISERBOT_BUILD_TESTS`）
- 實作時另加：`snapshotUpdatesViewModels`、`handlesTwoLinesInOneRead`、`sendsCommandsWhenReady`、`wrapsConfigSetInValues`、`doesNotEchoBackendConfig`

**Interfaces:**
- Produces:
  - `class RiserbotClient : public QObject`，`RB_SINGLETON` 不用（由 main 以 `new` 建立）。
  - `explicit RiserbotClient(const QString &serverName, QObject *parent = nullptr)`、`~RiserbotClient() override`
  - `void start()`（開始連線）、`bool connected() const`（已收 `hello.ack`）、`bool synced() const`（已收 `sync.done`）
  - `signals: void connectionChanged(bool connected)`
  - `static constexpr int kProto = 1`、`kMaxLine = 64 * 1024`；`static int backoffMs(int attempt)`
  - `void sendCommand(const QString &type, const QVariantMap &args)`（公開；未就緒或套用後端狀態中即丟棄）
  - 私有 `handleLine`／`dispatch`／`write`
- Consumes: 各 ViewModel 的 `commandRequested(const QString&, const QVariantMap&)` 與 setter（見下表）。

訊息 → setter 對應：

| `type` | 呼叫 |
|---|---|
| `config.snapshot`／`config.changed` | `SettingsViewModel::apply(values)`；`locale` 鍵另呼叫 `LocaleManager::setLocale` |
| `network.status` | `NetworkViewModel::setStatus(connected, wired, ssid, signal)` |
| `pc.connection`／`pc.stats`／`pc.history`／`pc.levels`／`pc.macros` | `PcViewModel::setConnection`／`setStats`（`cpuTemp`／`gpuTemp` 為 null 時傳 -1，先確認 UI 對 -1 的顯示）／`setHistory`／`setLevels(volume, brightness, muted)`／`setMacros` |
| `pomodoro.state` | `PomodoroViewModel::setSnapshot(State, remaining, total, round, today)`；`short_break`→`ShortBreak`、`long_break`→`LongBreak` |
| `weather.current`／`weather.forecast`／`weather.updated` | `WeatherViewModel::setCurrent`／`setForecast`（`days` 轉 `QVariantList`）／`setUpdated(updatedMs, stale)` |
| `calendar.events` | `CalendarViewModel::setEvents(QList<Event>)` |
| `launcher.catalog` | `LauncherViewModel::setApps(apps)` |
| `module.attached`／`module.detached` | `ModuleListModel::attach(slot, moduleType, fwVer)`／`detach(slot)` |
| `module.update.progress`／`module.update.result` | `setUpdating(slot, progress)`／`finishUpdate(slot, fwVer)` |
| `hello.ack`／`sync.done`／`error` | 內部狀態；`error` 只記錄 |

指令序列化：`config.set` 與 `config.reset` 外，`commandRequested(type, args)` 直接送 `{type, ...args}`；`config.set` 的 `args` 包成 `{"type":"config.set","values":args}`；`pc.volume`／`pc.brightness` 的值欄位依 `pc.schema.json`（`value`）；`app.launch` 帶 `id`。

- [x] **Step 1: 寫失敗的測試**（`tst_riserbotclient.cpp`，對端為測試內的 `QLocalServer`）
  - `sendsHelloOnConnect`：連上後第一行等於 `{"type":"hello","proto":1,"client":"riserbot-frontend"}`（欄位 `version` 可有）。
  - `splitsLinesAcrossReads`：把 `pomodoro.state` 一行拆成兩次 `write`，`PomodoroViewModel::instance()->state()` 在第二段後才變。
  - `ignoresBadJsonAndUnknownType`：送 `not json\n{"type":"nope"}\n` 後再送有效 `network.status`，連線仍在且 `NetworkViewModel::connected()` 更新。
  - `dropsOversizedLineAndReconnects`：送 70000 位元組一行，client 關閉連線並重連（單執行緒測試要用 `QTRY_*` 輪詢，不能用 `waitForNewConnection`，否則 client 的計時器不會跑）。
  - `dropsCommandsWhileDisconnected`：未連線時 `PomodoroViewModel::start()`，對端連上後讀不到任何 `pomodoro.start`。
  - `backoffSequence`：連續連線失敗，`nextDelayMs` 依序 500、1000、2000、5000、5000（把退避計算抽成 `static int RiserbotClient::backoffMs(int attempt)` 並直接測）。
  - `unknownPomodoroStateIsIgnored`：`state:"bogus"` 不改變 `PomodoroViewModel::state()`。
- [x] **Step 2:** 在 CMake 加 `RISERBOT_BUILD_TESTS` 與 `tst_riserbotclient`，建置，確認測試因找不到 `RiserbotClient` 而失敗。
- [x] **Step 3: 實作** `RiserbotClient`（簽名見 Interfaces）。分行用 `readAll()` 累積到 `m_buf`，以 `'\n'` 切；`m_buf` 超過 64 KiB 無換行即 `disconnectFromServer()`。連線成功送 `hello`；`connectionChanged` 在 `hello.ack` 後發出 true，斷線發出 false。
- [x] **Step 4:** 跑 `ctest --output-on-failure`，預期全部 PASS。
- [x] **Step 5:** `git commit -m "ui: add RiserbotClient (QLocalSocket + NDJSON, reconnect)"`

### Task 2: `--backend` 與 CMake（代理）

**Files:**
- Modify: `src/main.cpp`（`DevOptions` 加 `backend`；約第 164–165 行改為擇一建立）、`CMakeLists.txt`（加 `src/RiserbotClient.*`、`find_package(Qt6 ... Network)`、連結 `Qt6::Network`）

**Interfaces:**
- Consumes: Task 1 的 `RiserbotClient(const QString &serverName, QObject*)`、`start()`。
- Produces: 命令列 `--backend mock|socket[=名稱]`。預設 `mock`；`socket` 無名稱時用 `/run/riserbot/frontend.sock`。socket 模式不呼叫 `applyMock`（`--lan`、`--offline`、`--focus` 僅限 mock）。

- [x] **Step 1:** 驗證：`riserbot-frontend --backend bogus` 結束碼為 2 並印說明（在 `main.cpp` 驗證值；以手動指令驗證，沒有自動化測試）。
- [x] **Step 2:** 實作選項解析。`Main.qml` 新增 `mockBackend` 屬性（由 `main.cpp` 設定），socket 模式下五個 `Dev.*` 快速鍵 `enabled: false`，避免 QML 建立 `MockBackend` 單例蓋掉後端資料。
- [x] **Step 3:** 兩種模式各跑一次 `--screenshot`，mock 與既有截圖一致；socket 模式無對端時不崩潰、畫面為預設空狀態。
- [x] **Step 4:** `git commit -m "ui: --backend mock|socket selects the backend"`

### Task 3: fake-riserbotd 骨架（代理）

**Files:**
- Create: `tools/fake-riserbotd/main.cpp`、`tools/fake-riserbotd/FakeServer.{h,cpp}`、`tools/fake-riserbotd/snapshot.h`（**空的示範資料表，Task 4 由你填**）
- Modify: `CMakeLists.txt`（選項 `RISERBOT_BUILD_FAKE`）

**Interfaces:**
- Produces:
  - 執行檔 `fake-riserbotd --name <socket名稱> [--drop-after <秒>]`。
  - `snapshot.h`：`inline QList<QByteArray> fakeSnapshotLines()`，回傳依 ipc.schema 順序的 NDJSON 行（不含 `hello.ack`、`sync.done`）。
  - 行為：收到 `hello` 回 `hello.ack`，再送 `fakeSnapshotLines()`，再送 `sync.done`；只接受一個連線，新連線取代舊的；對 `pomodoro.start/pause/resume/stop`、`pc.wake`、`pc.shutdown`、`config.set` 回對應狀態訊息（先做這幾個）；`--drop-after` 到時主動斷線以測重連。

- [x] **Step 1:** 測試 `tests/tst_fakeserver.cpp`（對裸 `QLocalSocket`）：`handshakeOrder`（`hello.ack` → `fakeSnapshotLines()` 每行 → `sync.done`，不依賴快照內容）、`rejectsWrongProto`、`pomodoroStartAnswersWithState`、`configSetIsEchoedAsChanged`、`pcShutdownAndWake`、`badJsonGetsBadJsonError`、`commandBeforeHelloIsNotReady`。
- [x] **Step 2:** 建置確認失敗，然後實作。
- [x] **Step 3:** 手動煙霧測試：終端 A `fake-riserbotd --name <名稱>`，終端 B `riserbot-frontend --backend socket=<名稱> --screenshot x.png`，無警告、正常結束（當時快照為空）。**未做**：點擊番茄鐘看計時（offscreen 無法操作），留給 Task 7。
- [x] **Step 4:** `git commit -m "tools: fake-riserbotd for testing RiserbotClient on a PC"`

---

## 給你的任務（代理不動這些檔案，除非你說「just do it」）

> Task 5–8 以教學方式寫：每項有目標、為什麼、逐步的前後對照、驗證與常見錯誤。建議順序 4 → 8 → 5 → 7 → 6（Task 6 的 history 要填 Task 7 的實測結果，所以放最後）。

### Task 4: fake 的示範快照資料（你）

**檔案：** `tools/fake-riserbotd/snapshot.h`
**做什麼：**（交付時 `fakeSnapshotLines()` 回傳空清單並有 `TODO(contributor)` 標記）在其中填入每種訊息各一行（`network.status`、`pc.*`、`pomodoro.state`、`weather.*`、`calendar.events`、`launcher.catalog`、`module.attached`）。格式看對應 schema，例如：

```cpp
// before
inline QList<QByteArray> fakeSnapshotLines() { return {}; }
// after（片段）
inline QList<QByteArray> fakeSnapshotLines()
{
    return {
        R"({"type":"network.status","connected":true,"wired":false,"ssid":"Home-5G","signal":72})",
        R"({"type":"pomodoro.state","state":"idle","remaining":0,"total":1500,"round":1,"today":3})",
        // … 其餘照 shared/contracts/*.schema.json
    };
}
```

**驗證：** 跑 Task 3 的 `handshakeOrder` 測試，並在 UI 看到各頁有資料。`calendar.events` 的 `title` ≤ 120 字、`pc.macros` 的 `id` 符合 `^[a-z0-9][a-z0-9_-]{0,31}$`。
**文件：** history.md 記「PC fake」。

### Task 5: 設定頁顯示後端連線狀態（你）

**目標：** 設定 →「系統」→「連線」區的「後端」那一列，原本顯示一串網址（`ws://localhost:8000/ws/ui`），改成顯示目前的連線狀態：mock 模式顯示「Mock」，socket 模式顯示「已連線」或「離線」，原本的路徑縮成那一列的小字。

**先理解資料怎麼流（一分鐘）：**

```
RiserbotClient::connectionChanged(bool)      ← 已存在，收到 hello.ack 時 true、斷線時 false
        │  main.cpp 接線（你加）
        ▼
SettingsViewModel::setBackendState("online"/"offline")   ← 你加：屬性 backendState
        │  NOTIFY
        ▼
SettingsSystem.qml：Settings.backendState → 用 qsTr() 轉成文字   ← 你改
```

規則（AGENTS.md）：C++ 只傳**代碼**（`"mock"`／`"online"`／`"offline"`），文字在 QML 用 `qsTr()` 翻。所以 C++ 裡不要出現「已連線」。

**步驟 1：ViewModel 加屬性**（`src/SettingsViewModel.h`、`src/SettingsViewModel.cpp`）

`.h`，三處：

```cpp
// (A) 約第 20 行，跟其他 Q_PROPERTY 放一起
Q_PROPERTY(QString backendState READ backendState NOTIFY backendStateChanged FINAL)

// (B) public: 區，apply() 附近
QString backendState() const { return m_backendState; }
void setBackendState(const QString &state);   // "mock" | "online" | "offline"

// (C) signals: 加一個；private: 加一個成員
signals:
    void backendStateChanged();
private:
    QString m_backendState = QStringLiteral("mock");
```

`.cpp`，加在 `apply()` 下面：

```cpp
void SettingsViewModel::setBackendState(const QString &state)
{
    if (m_backendState == state)
        return;                       // 沒變就不發訊號，避免 QML 白重算
    m_backendState = state;
    emit backendStateChanged();
}
```

為什麼不用既有的 `about()`：它是 `CONSTANT`，啟動後不會變，無法反映斷線。`about()` 裡 `{"backend","Mock"}` 先不動（關於頁用，之後再決定）。

**步驟 2：`main.cpp` 接線**（約第 189–195 行，`if (backend.mock) … else …` 那段）

```cpp
// before
} else {
    (new RiserbotClient(backend.socketName, &app))->start();
}

// after
} else {
    auto *client = new RiserbotClient(backend.socketName, &app);
    auto *settings = SettingsViewModel::instance();
    settings->setBackendState(QStringLiteral("offline"));   // 還沒 hello.ack 之前就是離線
    QObject::connect(client, &RiserbotClient::connectionChanged, settings,
                     [settings](bool connected) {
                         settings->setBackendState(connected ? QStringLiteral("online")
                                                             : QStringLiteral("offline"));
                     });
    client->start();   // 先接線再 start，才不會漏掉第一次 connectionChanged
}
```

mock 模式不用動：預設值就是 `"mock"`。

**步驟 3：QML**（`qml/settings/SettingsSystem.qml` 第 69–75 行）

```qml
// before
SettingItem {
    width: parent.width
    icon: "server"
    title: qsTr("Backend")
    valueText: root.s["system.backend"]
    info: true
}

// after
SettingItem {
    width: parent.width
    icon: "server"
    title: qsTr("Backend")
    valueText: Settings.backendState === "online"  ? qsTr("Connected")
             : Settings.backendState === "offline" ? qsTr("Offline")
             : qsTr("Mock")
    summary: root.s["system.backend"]     // 原本的路徑縮成小字（Task 8 之後是 socket 路徑）
    info: true
}
```

若 `SettingItem` 同時用 `summary` 與 `valueText` 版面太擠，先截圖看；擠的話就拿掉 `summary` 行，不要硬調版面。

**步驟 4：翻譯**（`i18n/riserbot_zh_TW.ts`）

「Connected」「Offline」在別的 context 已有翻譯，但 `SettingsSystem` 這個 context 沒有，要在 `<context><name>SettingsSystem</name>`（約第 955 行起）裡新增三則，照旁邊的格式：

```xml
<message>
    <location filename="../qml/settings/SettingsSystem.qml" line="74"/>
    <source>Connected</source>
    <translation>已連線</translation>
</message>
<message>
    <location filename="../qml/settings/SettingsSystem.qml" line="75"/>
    <source>Offline</source>
    <translation>離線</translation>
</message>
<message>
    <location filename="../qml/settings/SettingsSystem.qml" line="76"/>
    <source>Mock</source>
    <translation>模擬</translation>
</message>
```

`line` 只是參考，不影響執行。英文是 source 本身，不用另外加。

**步驟 5：驗證（Linux）**

先照 Task 7 步驟 1–2 取得 `scripts/dev.sh` 與 fake 的路徑；還沒做 Task 7 的話，用 `cmake -S . -B build/linux -G Ninja -DRISERBOT_BUILD_FAKE=ON && cmake --build build/linux` 也行。以下在 `device/frontend/` 執行。

1. mock 模式看「Mock」：`scripts/dev.sh -- --lang en --screen settings --section 0`，`--section` 逐一試 0–6 找到系統頁（`--help` 看說明）。「後端」那一列應顯示「Mock」。
2. 連線／離線／重連：終端 A `fake-riserbotd --name /tmp/riserbot-test.sock --drop-after 10`；終端 B `scripts/dev.sh -- --backend socket=/tmp/riserbot-test.sock --screen settings --section <系統頁>`。先「Connected」，約 10 秒後「Offline」，約 0.5 秒後又「Connected」。
3. 截圖看有沒有被截斷（中英各一張，不需要顯示器）：

   ```bash
   for l in zh_TW en; do
     QT_QPA_PLATFORM=offscreen build/linux/riserbot-frontend --lang $l --screen settings --section <系統頁> \
        --screenshot /tmp/sys_$l.png
   done
   ```

   用 VS Code 開 `/tmp/sys_zh_TW.png`、`/tmp/sys_en.png`，確認「已連線」「離線」「Connected」「Offline」完整。socket 模式的截圖加 `--backend socket=/tmp/riserbot-test.sock` 並先開著 fake，才會是「Connected」。
4. 沒反應時的檢查順序：QML 裡臨時 `console.log(Settings.backendState)`。有變化 → 翻譯或版面問題；沒變化 → 步驟 2 的接線（`RiserbotClient::connectionChanged` 有沒有發出，看 `RiserbotClient.cpp`）。
5. 翻譯有沒有生效：`--lang zh_TW` 仍顯示英文 → `.ts` 的 `source` 與 QML 字串不一致（大小寫、空格），也要重新建置讓 `.qm` 更新。

**文件：** `docs/frontend-plan.md` 設定「系統」頁那一行補一句「後端列顯示 Mock／已連線／離線」。
**Commit：** `ui: show backend connection state in Settings > System`

---

### Task 6: 文件（你）

**目標：** 讓文件反映「`RiserbotClient` 已實作、只在 PC 以 fake 驗證」。這個任務不寫程式，重點是**誠實**：AGENTS.md 要求標明驗證環境、列出沒驗證的東西。

**要改的地方（行號是目前版本，改前先 `grep -n RiserbotClient docs/*.md` 確認）：**

| 檔案 | 位置 | 怎麼改 |
|---|---|---|
| `docs/plan.md` | 第 86 行（Model 那列） | 保留原描述，句尾加「（M1 已實作；PC 以 fake-riserbotd 驗證，Pi 實機未驗證）」 |
| `docs/plan.md` | 第 212 行 | Task 8 一併處理：刪掉「UI 目前的 `module.update` 還送 `row`，實作 `RiserbotClient` 時改為 `slot`」 |
| `docs/plan.md` | 第 328 行 | Task 8 一併處理：刪掉「`system.backend` 目前存的是 `ws://…`，實作 `RiserbotClient` 時要改…」 |
| `docs/frontend-plan.md` | 第 42 行、第 105 行（M1 表格） | `RiserbotClient` 標為「已實作（PC）」 |
| `docs/history.md` | 表格最後一列之後新增一列 | 見下 |

**history.md 新增一列的內容**（表格格式：日期 | 決策 | 驗證）：

```
| 2026-11-24 | UI 端 `RiserbotClient`：`QLocalSocket` + NDJSON，斷線自動重連（0.5→1→2→5 秒），斷線期間指令丟棄不排隊；`--backend mock\|socket[=名稱]` 擇一（預設 mock）；fake-riserbotd 用 Qt（`QLocalServer`），Linux 上 `QLocalSocket` 是 Unix socket（Windows 為具名管道，名稱不含路徑） | WSL（Qt 6.8.3、offscreen）：`ctest` 全過；Linux fake（WSL2 + WSLg）：（Task 7 後填實際結果）。**Pi 實機未驗證**，fake 未對 riserbotd M1 驗證。待辦：schema 仍是草稿、`agent.schema.json` 未建、`pc.stats` 溫度 null 顯示為「-1°C」、`module.update.result` 失敗只記警告 |
```

「PC fake」那格等 Task 7 做完再填，**沒跑過就不要寫成通過**。Task 4 做完也在這一列補一句「PC fake 已有示範快照」。

**驗證：** 把四個檔案 `git diff` 看一遍：有沒有哪句寫成「已完成」卻沒有驗證環境？
**Commit：** `docs: record RiserbotClient status and verification`

---

### Task 7: 在 Linux 上驗證 socket 模式（你）

**目標：** 在你的 Linux 上建置、啟動 fake 與 UI，跑一次端到端。`scripts/` 目前只有 PowerShell 版（給 Windows 用，保留不動），所以這一項順便新增一個 `scripts/dev.sh`。

**先知道的三件事：**

1. 預設 cmake 不會編 fake 與測試，要開 `RISERBOT_BUILD_FAKE`、`RISERBOT_BUILD_TESTS`。
2. Linux 上 `QLocalSocket`／`QLocalServer` 是 Unix domain socket，名稱用**絕對路徑**最不會搞混，例如 `/tmp/riserbot-test.sock`（不要用 `/run/riserbot/frontend.sock`，那要 root，也會跟真的 riserbotd 撞）。fake 異常結束後若留下舊檔導致 listen 失敗，`rm /tmp/riserbot-test.sock` 再啟動。
3. 你在 WSL2：有 `WAYLAND_DISPLAY`，可以直接開視窗互動。若視窗開不起來，加 `QT_QPA_PLATFORM=xcb`；只截圖不互動則用 `QT_QPA_PLATFORM=offscreen`。

**步驟 1：新增 `scripts/dev.sh`**（新檔案，存完 `chmod +x scripts/dev.sh`）

```bash
#!/usr/bin/env bash
# Build and run riserbot-frontend on Linux (Qt 6 + CMake + Ninja).
# Usage: scripts/dev.sh [-n|--no-run] [-c|--clean] [-- app args, e.g. --lang en --page 1]
# Socket backend: run  build/linux/<path>/fake-riserbotd --name /tmp/riserbot-test.sock  in another
# terminal, then  scripts/dev.sh -- --backend socket=/tmp/riserbot-test.sock
set -euo pipefail
src="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build="$src/build/linux"
run=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--no-run) run=0; shift ;;
    -c|--clean)  rm -rf "$build"; shift ;;
    --)          shift; break ;;
    *)           break ;;        # 其餘一律交給 app
  esac
done
# Qt 不在系統路徑時，先 export CMAKE_PREFIX_PATH=/path/to/Qt/6.8.3/gcc_64
cmake -S "$src" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Debug \
      -DRISERBOT_BUILD_FAKE=ON -DRISERBOT_BUILD_TESTS=ON
cmake --build "$build"
if (( run )); then exec "$build/riserbot-frontend" "$@"; fi
```

PowerShell 版的 `--` 傳遞問題在這裡不存在：`case` 明確吃掉 `--`，其餘參數原樣給 app。

**步驟 2：建置並找出 fake 的路徑**

```bash
cd 02_Software_Riserbot/device/frontend
scripts/dev.sh --no-run
find build/linux -name fake-riserbotd -type f -o -name riserbot-frontend -type f
ctest --test-dir build/linux --output-on-failure      # 預期全過
```

若 `riserbot-frontend` 不在 `build/linux/` 直下，把 `dev.sh` 最後一行改成找到的路徑，並把檔頭註解裡的 `<path>` 換成實際路徑。

**步驟 3：確認參數有傳進去**

```bash
scripts/dev.sh -- --backend socket=/tmp/riserbot-test.sock     # 此時還沒開 fake
```

預期：終端機出現連線失敗／重連的警告，畫面是空的預設狀態（設定系統頁顯示「離線」，要 Task 5 做完）。若畫面有 mock 資料，代表 `--backend` 沒傳到。另外 `scripts/dev.sh -- --backend bogus; echo $?` 應印說明並回 2。

**步驟 4：端到端（用兩個終端機，或 `tmux`）**

終端 A（保持開著）：

```bash
build/linux/<path>/fake-riserbotd --name /tmp/riserbot-test.sock
```

終端 B：

```bash
scripts/dev.sh -- --backend socket=/tmp/riserbot-test.sock
```

逐項確認：

1. 各頁有 Task 4 的示範資料；設定系統頁「已連線」。
2. **點番茄鐘開始**：計時在跑，暫停／繼續／停止有反應（offscreen 做不到，這是這步的重點）。
3. **斷線重連**：終端 A 按 Ctrl+C → UI 顯示離線、不崩潰；重新啟動 fake → 數秒內回「已連線」並重收快照。也可用 `--drop-after 10` 讓 fake 自己斷線。
4. **丟棄測試**：fake 關著時按番茄鐘開始，再重開 fake，番茄鐘**不該**自己開始（斷線期間指令不補送）。
5. **中文字**：若中文變方塊，`fc-list :lang=zh-tw` 要有結果，沒有就 `sudo apt install fonts-noto-cjk`（見 history.md 2026-11-24 字型那列）。

**記錄：** 把每項通過／不通過、Qt 版本、環境（WSL2 + WSLg）填回 Task 6 的 history.md。任何一項不通過，先停下來記錄，不要硬修（AGENTS.md 第 7 條）。
**Commit：** `scripts: add dev.sh for building and running the UI on Linux`

---

### Task 8: 預設值與 `slot`（你）

**目標：** 兩個小清理，讓 UI 送出的東西符合協定：

- (a) `module.update` 的參數鍵 `row` → `slot`。**不是風格問題**：`module.schema.json` 的 `module.update` 是 `additionalProperties: false` 且只有 `slot`，UI 送 `row` 會被 riserbotd 當成壞訊息拒絕。
- (b) `system.backend` 預設值從舊的 WebSocket 網址換成 socket 路徑。

**(a) 一定要三處一起改**，只改一半的話，mock 會讀不到 `slot`，`toInt()` 得 0，**按右側（slot 1）模組的更新卻會更新左側**，而且不報錯。

| # | 檔案與行 | before | after |
|---|---|---|---|
| 1 | `src/ModuleListModel.cpp:87`（`updateFirmware` 的 emit） | `{{QStringLiteral("row"), row}}` | `{{QStringLiteral("slot"), row}}` |
| 2 | `src/MockBackend.cpp:151` | `args.value("row").toInt()` | `args.value("slot").toInt()` |
| 3 | `docs/plan.md:212` | …UI 目前的 `module.update` 還送 `row`，實作 `RiserbotClient` 時改為 `slot` | 刪掉這句，保留前面對 slot 的描述 |

只改鍵名；函式參數名 `row`、成員 `m_fwRow` 是內部命名，**先不重新命名**（改了只是多一堆差異）。想順手改，另開一個 commit。

**(b)**

| 檔案與行 | before | after |
|---|---|---|
| `src/SettingsViewModel.cpp:57` | `{"system.backend", "ws://localhost:8000/ws/ui"}` | `{"system.backend", "/run/riserbot/frontend.sock"}` |
| `docs/plan.md:328` | 提到 `system.backend` 目前存 `ws://…` 的那句 | 刪掉，或改成「`system.backend` 預設 `/run/riserbot/frontend.sock`；PC 的 mock 不使用」 |

這個值是唯讀顯示（`resetDefaults()` 會跳過它，見 `SettingsViewModel.cpp:96`），不影響連線；實際連線的 socket 名稱由 `--backend` 決定。

**驗證：**

1. mock 模式：`Ctrl+M` 插入左模組，開模組對話框按「更新」，進度條會跑到 100% 並更新韌體版本。
2. 再做一次 `Ctrl+Shift+M`（右模組）：按**右邊**的更新，只有右邊動，左邊不動。這是抓「只改一半」的測試。
3. 設定系統頁後端列的小字變成 `/run/riserbot/frontend.sock`（要 Task 5 完成才看得到；沒做就跳過）。
4. socket 模式用 fake：按更新，fake 會回 `error{bad_type}`（fake 還沒實作 `module.update`，預期行為，不是你改壞了）；終端機應看到 UI 送出的訊息含 `slot`。

**文件：** 上表的 plan.md 兩行；history.md 不用另開一列，併入 Task 6 那列的決策欄寫「`module.update` 改用 `slot`」。
**Commit：** `ui: module.update sends slot; system.backend defaults to the socket path`（兩個清理可拆成兩個 commit，AGENTS.md 偏好一項一個）。

---

## Self-Review

- 規格涵蓋：client、`--backend`、fake、離線顯示（Task 5）、文件（Task 6）、`slot`／`system.backend`（Task 8）皆有對應。
- 型別一致：`RiserbotClient(const QString&, QObject*)`、`start()`、`connectionChanged(bool)`、`backoffMs(int)` 在各任務一致。
- 待確認（實作時回報，不自行決定）：`cpuTemp` 為 null 時傳 -1 的顯示；socket 模式下 `QSettings` 本機存值是否停用；`Main.qml` 的 `Dev.*` 快速鍵在 socket 模式的處理。


---

## 實作紀錄（2026-11-24）

Task 1–3：commits `7f740e6`（client＋測試）、`f726261`（`--backend`）、`f8ee0b4`（fake＋退避修正）。WSL、Qt 6.8.3、offscreen：`ctest` 全過（`tst_riserbotclient` 12 個測試函式、`tst_fakeserver` 7 個）。Pi 實機、PowerShell 腳本、Windows 具名管道未驗證。

**偏離計畫的決定（Ruling）**
- **新增 `~RiserbotClient`**：不加會在銷毀時重啟已死的重連計時器，使後續測試崩潰。成本：無。
- **退避歸零改在 `hello.ack`**：原計畫未指定。成本：無。
- **`Main.qml` 加 `mockBackend`、五個快速鍵在 socket 模式停用**：計畫寫「先維持原樣」，但維持原樣會讓 Ctrl+O 之類在 socket 模式啟動 `MockBackend` 並蓋掉資料。成本：多改一個 QML 檔。
- **套用後端狀態時不回送指令**（`m_applying`）：否則 `LocaleManager::setLocale` 會把後端剛推的 locale 以 `config.set` 送回去。
- **fake 對未實作的指令回 `error{bad_type}`**，而非靜默忽略，方便看出 UI 送了什麼。
- `pc.stats` 溫度為 null → -1（UI 會顯示「-1°C」）、`module.update.result` 失敗只記警告：都需要 UI 側設計，**待貢獻者決定**。

**計畫之後出現的事**：`4fd6542`（riserbotd M1）已在歷史中，fake 尚未對它驗證。

**更正**：先前回報「`tst_fakeserver` 6 個測試」有誤，實際為 7 個函式（9 項 PASS，含 init/cleanup）。
