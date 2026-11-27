# 裝置端 Wi-Fi 設定 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在 RiserBot 觸控螢幕上掃描、連接、忘記 Wi-Fi。

**Architecture:** UI 經既有 Unix socket（NDJSON）送 `network.*` 指令；riserbotd 為每個操作 `fork` 一個工作子行程，子行程依序（阻塞式）呼叫 `nmcli`，把回應訊息一行一行寫進 pipe；父行程在 200ms 計時器讀 pipe 並轉送給 UI，事件迴圈不阻塞。UI 沿用 ViewModel → `RiserbotClient`／`MockBackend` 的做法。

**Tech Stack:** C11 + Mongoose 7.24、NetworkManager `nmcli`、Qt 6.5+ Quick／C++17、polkit。

**Spec:** [2026-11-27-wifi-settings-design.md](../specs/2026-11-27-wifi-settings-design.md)

## Global Constraints

- 路徑以 `02_Software_Riserbot/` 為根；程式風格依 `docs/coding-style.md`（`.c`/`.cpp` 檔頭含流程圖、中文註解）。
- 協定只改 `shared/contracts/ipc.schema.json`，先改 schema 再寫程式。
- 清單最多 40 筆；SSID 1–32 位元組、合法 UTF-8；密碼為 8–63 個可列印 ASCII（0x20–0x7E），或 64 個十六進位字元。
- 錯誤碼只有：`ok`、`auth_failed`、`not_found`、`dhcp_failed`、`timeout`、`busy`、`unavailable`、`failed`。
- `nmcli` 以 `execvp` 執行、不經 shell、`LC_ALL=C`；路徑可用 `RISERBOT_NMCLI` 覆寫。
- 密碼只走子行程 stdin；不出現在引數、log（含 debug 與 mock 的 `qInfo`）、`config.json`。
- 使用者操作同時最多一個（`busy`），45 秒逾時；狀態查詢獨立，每 5 秒一次。
- riserbotd 送出的 `network.list.scanning` 一律為 `false`；UI 在送出掃描時自行設為掃描中。
- UI 字串用英文 `qsTr()`，同步更新 `i18n/riserbot_zh_TW.ts`；不寫死色碼（`check.sh` lint）。
- 圖示用既有的 `lock`、`restart`、`wifi-0..3`、`lan`，不重做圖示字型。
- 後端與前端指令在 WSL 執行。commit 需貢獻者同意；每個 task 一個 commit。

## Review Focus

1. SSID 含 `:`、`\`、`"`、中文、開頭 `-`，或非 UTF-8：清單正確、JSON 不壞、可連線；非法者不列出。（Task 3、4）
2. 密碼含空白、引號、反斜線、開頭 `-`：原樣送到 nmcli stdin。（Task 4、5）
3. 操作進行中後端斷線或重啟：UI 不會永遠停在「掃描中／連線中」。（Task 6）
4. 沒有 `nmcli`、NetworkManager 未啟動、沒有無線介面：回 `unavailable`，riserbotd 不當掉。（Task 4、5）
5. 連線中又點掃描或另一個網路：回 `busy`，原操作照常完成並回報。（Task 5）

## File Structure

| 檔案 | 職責 |
|---|---|
| `device/backend/src/net_parse.{c,h}` | 純函式：解析 nmcli 輸出、驗證輸入、錯誤碼對應 |
| `device/backend/src/net_ops.{c,h}` | 阻塞式操作（在子行程執行）：跑 nmcli、寫出回應訊息 |
| `device/backend/src/net.{c,h}` | 非阻塞的工作管理：指令、fork、逾時、狀態輪詢 |
| `device/backend/tests/test_net.c`、`tests/fake_nmcli.sh` | 後端測試 |
| `device/frontend/src/NetworkViewModel.h` | 清單、掃描與連線中狀態、指令 |
| `device/frontend/qml/settings/SettingsNetwork.qml` | 網路頁 |
| `device/frontend/qml/components/WifiPasswordDialog.qml` | 密碼畫面 |
| `device/frontend/qml/components/OnScreenKeyboard.qml` | 可重用鍵盤 |
| `device/system/polkit/50-riserbot-network.rules` | 權限規則 |

---

### Task 1: Pi 實機查證（貢獻者）

Spec §9 的關卡。**任一項不成立就停下，回報結果並重新決定作法**；Task 2 之後不開始。需用有線網路 ssh，避免換網路時斷線。

**Files:**
- Create: `device/system/polkit/50-riserbot-network.rules`
- Modify: `docs/history.md`（記錄結果與環境）

**Interfaces:**
- Produces: 密碼錯誤、DHCP 失敗時的實際結束碼與訊息（Task 3 `net_error_code` 的測資）。

- [ ] **Step 1: 寫 polkit 規則**

```js
// RiserBot：讓 riserbot 群組（riserbotd）掃描與設定 Wi-Fi，不給其他 NetworkManager 權限。
polkit.addRule(function (action, subject) {
    var allowed = ["org.freedesktop.NetworkManager.network-control",
                   "org.freedesktop.NetworkManager.wifi.scan",
                   "org.freedesktop.NetworkManager.settings.modify.system"];
    if (subject.isInGroup("riserbot") && allowed.indexOf(action.id) >= 0)
        return polkit.Result.YES;
});
```

- [ ] **Step 2: 查硬體與目前的網路管理**（在 Pi 上）

```bash
ip link show wlan0; systemctl is-active NetworkManager systemd-networkd; dpkg -l network-manager firmware-brcm80211 wireless-regdb polkitd
```
Expected: `wlan0` 存在；記下哪個服務為 `active`、缺哪些套件。

- [ ] **Step 3: 安裝套件與規則後重開機**

```bash
sudo apt-get install -y network-manager polkitd firmware-brcm80211 wireless-regdb
echo 'options cfg80211 ieee80211_regdom=TW' | sudo tee /etc/modprobe.d/riserbot-wifi.conf
sudo install -m 0644 50-riserbot-network.rules /etc/polkit-1/rules.d/
sudo reboot
```
Expected: 重開後有線 ssh 仍可連、`nmcli device` 列出 `wlan0` 與乙太網路。若 `systemd-networkd` 也在管 `eth0`，記錄下來。

- [ ] **Step 4: 以非 root 帳號試四種情況**（WPA2、WPA3 各一次正確密碼；一次錯誤密碼；一次拿不到 IP，例如關掉熱點的 DHCP）

```bash
nmcli -t -f IN-USE,SIGNAL,SECURITY,SSID device wifi list --rescan yes
read -rs PW; printf '%s\n' "$PW" | LC_ALL=C nmcli --wait 30 --ask device wifi connect "SSID"; echo "exit=$?"
nmcli -t -f UUID,TYPE connection show; nmcli connection delete uuid <UUID>
```
Expected: 正確密碼 `exit=0` 且全程不要求 sudo／授權；錯誤密碼與 DHCP 失敗結束（不卡住），記下結束碼與完整訊息。

- [ ] **Step 5: 先連上 A 網路，再用錯誤密碼連 B**
Expected: 之後 `nmcli device` 顯示自動連回 A。

- [ ] **Step 6: 結果寫進 `docs/history.md` 並 commit**（`system: add Wi-Fi polkit rule, record Pi checks`；log 內不得含密碼）

---

### Task 2: 協定

**Files:**
- Modify: `shared/contracts/ipc.schema.json`（`network.status` 之後加五個 `oneOf` 項目；頂層 `description` 的前綴清單已含 `network.*`）

**Interfaces:**
- Produces（欄位名稱後續 task 照用）：
  - `network.scan {type}`
  - `network.connect {type, ssid, password?}`
  - `network.forget {type, ssid}`
  - `network.list {type, scanning: bool, networks: [{ssid, signal: 0..100, security: "open"|"psk"|"unsupported", saved: bool, active: bool}]}`（`maxItems` 40）
  - `network.result {type, op: "scan"|"connect"|"forget", ssid?, ok: bool, code}`

- [ ] **Step 1: 加入五個訊息定義**，格式比照既有項目（`additionalProperties: false`、`required`、方向寫在 `title`）；`ssid` `minLength` 1、`maxLength` 32；`password` `minLength` 8、`maxLength` 64。
- [ ] **Step 2: 驗證 JSON**

Run: `python3 -m json.tool shared/contracts/ipc.schema.json >/dev/null && echo ok`
Expected: `ok`

- [ ] **Step 3: Commit** `contracts: add Wi-Fi scan, connect and forget messages`

---

### Task 3: `net_parse`

**Files:**
- Create: `device/backend/src/net_parse.h`、`net_parse.c`、`tests/test_net.c`
- Modify: `device/backend/CMakeLists.txt`（`net_parse.c` 加進 `rbcore`；新增 `test_net` 與 `add_test(NAME net ...)`）

**Interfaces:**
- Produces:

```c
#define NET_SSID_MAX 32
#define NET_LIST_MAX 40
typedef enum { NET_SEC_OPEN, NET_SEC_PSK, NET_SEC_UNSUPPORTED } net_sec;
typedef struct { char ssid[NET_SSID_MAX + 1]; int signal; net_sec sec; bool saved, active; } net_entry;
typedef struct { bool connected, wired; char ssid[NET_SSID_MAX + 1]; int signal; } net_status;

int net_split_terse(char *line, char **fields, int max);              // 原地切 `nmcli -t` 一行並解跳脫，回欄位數
size_t net_parse_wifi_list(char *out, net_entry *list, size_t max);   // 欄位 IN-USE,SIGNAL,SECURITY,SSID；回筆數
void net_parse_status(char *device_out, char *wifi_out, net_status *st);  // device_out 欄位 TYPE,STATE
const char *net_error_code(int exit_status, const char *text);        // text = stdout+stderr
bool net_valid_ssid(const char *ssid);
bool net_valid_password(const char *password);
```

- [ ] **Step 1: 寫失敗的測試**（`tests/test_net.c`）

```c
static void test_parse(void) {
    char line[] = "a\\:b:c\\\\d:";
    char *f[4];
    assert(net_split_terse(line, f, 4) == 3 && !strcmp(f[0], "a:b") && !strcmp(f[1], "c\\d") && !f[2][0]);

    char out[] = " :40:WPA2:Home\n*:72:WPA2 WPA3:Home\n :90::Guest\n :55:WPA2 802.1X:Corp\n"
                 " :20:WEP:Old\n :80:WPA2:\n :60:WPA2:\xff\xfe\n :30:WPA3:\xe5\xae\xb6\\:2\n";
    net_entry l[NET_LIST_MAX];
    size_t n = net_parse_wifi_list(out, l, NET_LIST_MAX);
    assert(n == 5);                                   // 同名合併；空白與非 UTF-8 不列
    assert(!strcmp(l[0].ssid, "Home") && l[0].active && l[0].signal == 72 && l[0].sec == NET_SEC_PSK);
    assert(!strcmp(l[1].ssid, "Guest") && l[1].sec == NET_SEC_OPEN);   // 其餘依訊號排序
    assert(l[2].sec == NET_SEC_UNSUPPORTED && l[4].sec == NET_SEC_UNSUPPORTED);
    assert(!strcmp(l[3].ssid, "\xe5\xae\xb6:2"));

    net_status st;
    char d1[] = "ethernet:connected\nwifi:connected\n", w1[] = "*:72:WPA2:Home\n";
    net_parse_status(d1, w1, &st);
    assert(st.connected && st.wired && st.signal == 100 && !st.ssid[0]);
    char d2[] = "ethernet:unavailable\nwifi:connected\n", w2[] = "*:72:WPA2:Home\n";
    net_parse_status(d2, w2, &st);
    assert(st.connected && !st.wired && st.signal == 72 && !strcmp(st.ssid, "Home"));
    char d3[] = "wifi:disconnected\n", w3[] = "";
    net_parse_status(d3, w3, &st);
    assert(!st.connected && st.signal == 0);
}

static void test_validate(void) {
    assert(!strcmp(net_error_code(0, ""), "ok"));
    assert(!strcmp(net_error_code(3, ""), "timeout"));
    assert(!strcmp(net_error_code(8, ""), "unavailable"));
    assert(!strcmp(net_error_code(127, ""), "unavailable"));     // 找不到 nmcli
    assert(!strcmp(net_error_code(10, "No network with SSID 'x' found."), "not_found"));
    assert(!strcmp(net_error_code(4, "Secrets were required, but not provided."), "auth_failed"));
    assert(!strcmp(net_error_code(4, "IP configuration could not be reserved"), "dhcp_failed"));
    assert(!strcmp(net_error_code(1, "?"), "failed"));
    assert(net_valid_ssid("-x \"y\"") && !net_valid_ssid("") && !net_valid_ssid("123456789012345678901234567890123"));
    assert(net_valid_password("-p \\\"w\\ ord") && !net_valid_password("1234567") && !net_valid_password("abc\ndefgh"));
    char hex[66];
    memset(hex, 'a', 64); hex[64] = 0;
    assert(net_valid_password(hex));
    hex[0] = 'z';
    assert(!net_valid_password(hex));
}
```
Task 1 記到的實際訊息若與上面不同，改用實際訊息。

- [ ] **Step 2: 確認失敗**
Run: `cd device/backend && cmake -S . -B build && cmake --build build`
Expected: 編譯失敗（`net_parse.h` 不存在）

- [ ] **Step 3: 實作**。`SECURITY`：空字串或 `--` → open；含 `802.1X` → unsupported；含 `WPA` → psk；其他（WEP、OWE）→ unsupported。合併同名時保留最強訊號，`active` 取 OR。有線判定為 `ethernet` 且狀態以 `connected` 開頭。
- [ ] **Step 4: 確認通過**
Run: `cmake --build build && ctest --test-dir build --output-on-failure -R net`
Expected: PASS
- [ ] **Step 5: Commit** `backend: parse nmcli output and validate Wi-Fi input`

---

### Task 4: `net_ops`

**Files:**
- Create: `device/backend/src/net_ops.h`、`net_ops.c`、`tests/fake_nmcli.sh`（加執行權限）
- Modify: `device/backend/tests/test_net.c`、`CMakeLists.txt`

**Interfaces:**
- Consumes: Task 3 全部。
- Produces（阻塞式；每則訊息寫一行 JSON 到 `to` 並 `fflush`）：

```c
void net_op_status(FILE *to);                       // 一行 network.status
void net_op_scan(FILE *to);                         // 成功：network.result{scan,ok} + network.list；失敗：只有 result
void net_op_connect(FILE *to, const char *ssid, const char *password);  // password 可為 NULL；result + list
void net_op_forget(FILE *to, const char *ssid);     // result + list
```
- `network.list` 在 connect／forget 後用 `--rescan no`，scan 用 `--rescan yes`。字串一律用 Mongoose 的 `%m` + `MG_ESC` 輸出。

- [ ] **Step 1: 寫假 nmcli**：把每次的引數附加到 `$FAKE_NM_DIR/argv.log`，`--ask` 時把 stdin 附加到 `stdin.log`；依引數印 `$FAKE_NM_DIR` 內的 `device`、`wifi`、`profiles`（`uuid:802-11-wireless`）、`ssid_<uuid>` 檔；`connect`／`up` 以 `connect_exit`、`connect_msg` 檔決定結束碼與訊息；失敗的 `device wifi connect` 會在 `profiles` 追加一筆新設定檔；`delete uuid X` 從 `profiles` 移除。
- [ ] **Step 2: 寫失敗的測試**，每個案例重建 fixture，斷言如下：

| 測試 | 斷言 |
|---|---|
| `scan_marks_saved` | 輸出含 `"op":"scan","ok":true` 與 `"saved":true`（設定檔名稱與 SSID 不同也算） |
| `connect_new_psk` | `argv.log` 含 `--ask device wifi connect Cafe`、**不含密碼**；`stdin.log` 等於密碼加換行（密碼用 `-p "q\ w`） |
| `connect_open` | `argv.log` 不含 `--ask` |
| `connect_saved` | 無密碼時用 `connection up uuid U1` |
| `connect_saved_new_password` | 先 `delete uuid U1` 再 `--ask ... connect` |
| `connect_fail_cleans_new_profile` | `connect_exit=4`、訊息 `Secrets were required` → `"code":"auth_failed"`，新設定檔已刪除 |
| `connect_saved_fail_keeps_profile` | 無密碼 `up` 失敗後 `U1` 仍在 |
| `forget_deletes_all_matching` | 兩筆同 SSID 設定檔都刪除 |
| `ssid_is_json_escaped` | SSID `a"b\c` 在輸出中為 `a\"b\\c` |
| `no_nmcli` | `RISERBOT_NMCLI=/nonexistent` → `"code":"unavailable"`；status 輸出 `"connected":false` |
| `no_wifi_device` | `device` 只有 ethernet → scan 回 `unavailable` |

- [ ] **Step 3: 確認失敗**（連結錯誤），再實作。子行程中用 `fork` + `execvp` + pipe 收 stdout／stderr；`execvp` 失敗 `_exit(127)`；寫完 stdin 立即關閉；密碼緩衝區用完清零。連線指令：`--wait 30`。刪除失敗時新建的設定檔 = 失敗後有、連線前（含刪舊檔之後）沒有的同 SSID UUID。
- [ ] **Step 4: 確認通過**
Run: `cmake --build build && ctest --test-dir build --output-on-failure -R net`
Expected: PASS
- [ ] **Step 5: Commit** `backend: Wi-Fi operations through nmcli`

---

### Task 5: `net` 工作管理與 IPC

**Files:**
- Create: `device/backend/src/net.h`、`net.c`
- Modify: `device/backend/src/main.c`（含檔頭流程圖）、`CMakeLists.txt`、`tests/test_ipc.py`、`device/backend/scripts/launch.json.example`（僅在需要時）

**Interfaces:**
- Consumes: `net_op_*`、`net_valid_*`。
- Produces:

```c
typedef void (*net_send_fn)(const char *json);
void net_init(net_send_fn send);
bool net_command(const char *type, struct mg_str msg);  // 非 network.scan/connect/forget 回 false
void net_tick(uint64_t now_ms);                         // 讀 pipe、回收子行程、逾時、每 5000ms 啟動狀態查詢
void net_snapshot(void);                                // 送快取的 network.status（初始：未連線）
void net_close(void);                                   // 終止進行中的子行程
```

- [ ] **Step 1: 改 `test_ipc.py`（失敗）**：啟動環境加 `RISERBOT_NMCLI=tests/fake_nmcli.sh` 與暫存 `FAKE_NM_DIR`；握手順序改為 `["hello.ack","config.snapshot","network.status","pomodoro.state","sync.done"]`；新增斷言：
  - `network.scan` → 收到 `network.result{op:scan,ok:true}` 與 `network.list{scanning:false}`
  - `network.connect` 缺 `ssid`、密碼 7 字 → `error{bad_args}`
  - 密碼 `p"w\ 1234` 經 JSON 傳入後 `stdin.log` 原樣相符
  - `sleep` fixture 讓連線耗時 2 秒，期間再送 `network.scan` → `result{code:busy}`，之後原本的 connect 結果仍到達；期間 `pomodoro.start` 仍在 1 秒內有回應
  - 狀態 fixture 改變後 7 秒內收到新的 `network.status`；沒變化時不重送
  - riserbotd 的 stderr（`RISERBOT_DEBUG=1`）不含任何測試密碼
- [ ] **Step 2: 確認失敗**
Run: `cmake --build build && ctest --test-dir build --output-on-failure -R ipc`
Expected: FAIL（握手順序或 `bad_type`）
- [ ] **Step 3: 實作**。兩個工作槽（使用者、狀態），各一個子行程（`setpgid`，逾時用 `kill(-pid)`）與非阻塞 pipe。完整的行才轉送。子行程結束卻沒送出 `network.result` → 父行程補 `failed`；45 秒逾時補 `timeout`。使用者工作結束後立刻啟動一次狀態查詢。`bad_args` 由本模組送 `{"type":"error","code":"bad_args"}` 並回 `true`。`main.c` 的 snapshot hook 先送網路再送番茄鐘。`net_tick` 要在 `on_timer` 開頭、`secs <= 0` 提早返回**之前**呼叫（每 200ms）。
- [ ] **Step 4: 確認全部通過**
Run: `ctest --test-dir build --output-on-failure`
Expected: `100% tests passed`
- [ ] **Step 5: Commit** `backend: handle network commands without blocking the event loop`

---

### Task 6: ViewModel、client、mock、fake

**Files:**
- Modify: `device/frontend/src/NetworkViewModel.h`、`RiserbotClient.cpp`、`MockBackend.{h,cpp}`、`tools/fake-riserbotd/FakeServer.cpp`、`tests/tst_riserbotclient.cpp`

**Interfaces:**
- Produces（QML `Network`）：
  - 屬性：`networks`（QVariantList，鍵同 schema）、`scanning`、`busy`（有連線或忘記進行中）、`busySsid`、`errorSsid`、`errorCode`
  - `Q_INVOKABLE void scan()`、`connectTo(QString ssid, QString password = {})`、`forget(QString ssid)`、`bool validPassword(QString) const`
  - signals：`commandRequested(QString type, QVariantMap args)`、`authFailed(QString ssid)`、`changed()`
  - 後端寫入：`setList(bool scanning, QVariantList)`、`setResult(QString op, QString ssid, bool ok, QString code)`、`resetPending()`
- 規則：`scanning || busy` 時三個指令都忽略；空密碼不放進 `args`；`scanning: true` 的清單只設旗標、不取代清單；失敗設 `errorSsid`／`errorCode`，下一個指令清掉。

- [ ] **Step 1: 寫失敗的測試**（`tst_riserbotclient.cpp`）

| 測試 | 斷言 |
|---|---|
| `sendsNetworkCommands` | `connectTo("Cafe", "a\"b\\c 1234")` 送出的 JSON 欄位原樣；`connectTo("Guest")` 沒有 `password` 鍵 |
| `appliesNetworkListAndResult` | list 後 `networks().size()==1`；`result{connect,false,auth_failed}` 後 `busy()==false`、`errorCode()=="auth_failed"`、`authFailed` 發一次 |
| `ignoresCommandsWhileBusy` | 連線中呼叫 `scan()` 不送出任何一行 |
| `clearsPendingOnDisconnect` | 連線中斷開 server → `busy()==false && scanning()==false` |
| `validatesPassword` | 7 字 false、8 字 true、63 字 true、64 hex true、64 非 hex false、中文 false |

`init()` 每次先呼叫 `resetPending()`（ViewModel 是 singleton）。

- [ ] **Step 2: 確認失敗**
Run: `cd device/frontend && cmake -S . -B build/test -G Ninja -DRISERBOT_BUILD_TESTS=ON && cmake --build build/test && ctest --test-dir build/test --output-on-failure`
Expected: 編譯失敗
- [ ] **Step 3: 實作 ViewModel 與 client**：`wire(NetworkViewModel::instance())`；dispatch `network.list`、`network.result`；`onDisconnected()` 與收到 `hello.ack` 時呼叫 `resetPending()`。
- [ ] **Step 4: 實作 mock 與 fake**。Mock 清單：`Home-5G`(72, psk, saved, active)、`Office`(60, psk, saved)、`Cafe`(48, psk)、`Guest`(30, open)、`Corp`(25, unsupported)；回應延遲 1.5 秒；密碼 `00000000` 回 `auth_failed`；`tickWifi` 改用目前 SSID；忘記目前網路後變未連線。三個 `network.*` 指令必須在 `qInfo` fallback **之前**處理。Fake 回固定的 result + list。
- [ ] **Step 5: 確認通過**（Step 2 指令；Expected: `100% tests passed`）
- [ ] **Step 6: Commit** `frontend: Wi-Fi view model, client messages and mock`

---

### Task 7: 畫面

**Files:**
- Create: `qml/settings/SettingsNetwork.qml`、`qml/components/WifiPasswordDialog.qml`、`qml/components/OnScreenKeyboard.qml`、`tests/tst_keyboard.qml`
- Modify: `qml/Main.qml`、`qml/components/ScreenStack.qml`、`qml/pages/SettingsPage.qml`、`qml/settings/{SettingsList,SettingsDetail,SettingsSystem}.qml`、`CMakeLists.txt`、`src/main.cpp`（說明文字）、`scripts/check.sh`、`i18n/riserbot_zh_TW.ts`
（路徑相對 `device/frontend/`）

**Interfaces:**
- Consumes: Task 6 的 `Network`。
- Produces:
  - `OnScreenKeyboard`：`signal typed(string text)`、`signal backspace()`；`property int layer`（0 字母、1 符號一、2 符號二）、`property bool shifted`
  - `WifiPasswordDialog`：`function open(ssid, onConnect)`（`onConnect(password)`）、`function close()`
  - `ScreenStack.swipeLocked: bool`（true 時右滑不返回）
  - `SettingsDetail.wifiDialog`，由 `Main` → `ScreenStack` → `SettingsPage` 傳入

- [ ] **Step 1: 鍵盤測試（失敗）**：`tst_keyboard.qml` 走訪三個 layer 與 shift，收集所有按鍵字元，斷言涵蓋 0x20–0x7E；Shift 後輸入一個字母，`shifted` 變回 `false`。按鍵資料以 `readonly property var rows` 提供給測試。比照 `tests/tst_clockmath.qml` 的匯入方式（直接匯入檔案；元件若依賴 `Theme`，把按鍵資料放進獨立的 `qml/KeyboardLayout.js` 並測它）。
- [ ] **Step 2: 實作鍵盤**：按鍵高 ≥ 44px、整體約 260px、寬 800px 內排完；顏色與字級取自 `Theme`；按壓回饋用 `Theme.statePressed`。
- [ ] **Step 3: 密碼畫面**：蓋滿 stage、`z: 103`；SSID、`TextInput`（預設遮蔽）、顯示／隱藏、取消、連接（`Network.validPassword` 為 false 時停用）；關閉時清空文字。`screens.swipeLocked: wifiDialog.visible`。
- [ ] **Step 4: 網路頁**（版面見 spec §4）：`Component.onCompleted` 呼叫 `Network.scan()`；`Settings.backendState === "offline"` 時重掃與各列停用；`scanning || busy` 時各列停用；掃描中保留舊清單並顯示「掃描中…」，`busySsid` 那一列顯示「連線中…」；忘記走 `root.dialog.ask`，目前網路的訊息提示會立即斷線；`Connections { onAuthFailed }` 開密碼畫面。錯誤碼對文字在此頁以 `qsTr()` 轉換，八個碼都要有。
- [ ] **Step 5: 分類與索引**：網路放第 0 項；`details` 順序 0 網路、1 天氣、2 日曆、3 電腦、4 外觀、5 系統、6 關於、7 授權；`settingsSectionSystem` 改為 `settingsSectionNetwork: 0`；系統頁移除網路列、標題 `Connection` 保留給後端列；清單摘要顯示目前 SSID／有線／未連線。用 `grep -rn "section" qml src scripts` 找出所有索引。
- [ ] **Step 6: 開發參數與截圖**：`--dialog 5` 開密碼畫面（SSID `Cafe`）；`check.sh` 分類改 `0..7`、原 `--section 3` 改 `4`、加入 dialog 5（深／淺 × 中／英）與 `--screen settings --section 0 --offline`。
- [ ] **Step 7: 翻譯**：`lupdate qml -ts i18n/riserbot_zh_TW.ts`，補齊本次新增字串。
- [ ] **Step 8: 驗證**
Run: `scripts/check.sh`
Expected: `ok: ... run(s)`；抽看網路頁與密碼畫面截圖無破版。手動（mock）：鍵盤輸入、`00000000` 重新跳出密碼畫面、密碼畫面開著時右滑不返回、忘記流程。
- [ ] **Step 9: Commit** `frontend: Wi-Fi settings page with on-screen keyboard`

---

### Task 8: 映像、部署與文件

**Files:**
- Modify: `console/image/layer/riserbot-dev.yaml`、`device/frontend/scripts/setup-pi.sh`、`docs/frontend-plan.md`、`docs/history.md`、`docs/plan.md`（F9 狀態）

- [ ] **Step 1: 映像**：套件加 `network-manager`、`polkitd`、`firmware-brcm80211`、`wireless-regdb`；customize hook 寫入 modprobe 地區碼與 polkit 規則（內容同 `device/system/polkit/`，兩邊註明要同步）；依 Task 1 結果停用衝突的網路服務。
- [ ] **Step 2: `setup-pi.sh`**：加同樣套件，`scp` 規則檔並安裝。
- [ ] **Step 3: 檢查** Run: `bash -n device/frontend/scripts/setup-pi.sh`；`ig metadata --lint` 比照 history.md 2026-11-26 的做法。Expected: 通過（無 `ig` 環境就記為未驗證）。
- [ ] **Step 4: 文件**：frontend-plan（`--section 0-7`、`--dialog 5`、分類順序、新元件）；history.md 記錄成果、環境與未驗證項目。
- [ ] **Step 5: Commit** `console: add NetworkManager and Wi-Fi permissions to the image`
- [ ] **Step 6（貢獻者）: Pi 實機驗收** spec §10，結果記入 history.md；通過後才把 M9 視為完成。
