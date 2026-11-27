# 裝置端 Wi-Fi 設定（設計）

> 2026-11-27｜狀態：**已核准**（2026-11-27）｜屬於 v1，見 [plan.md](../../plan.md) §5 F9

## 1. 目的

使用者直接在 RiserBot 的 800×480 觸控螢幕上掃描、連接、忘記 Wi-Fi，不需要電腦或 ssh。

## 2. 範圍

| 做 | 不做（v1） |
|---|---|
| 掃描清單（訊號、是否加密、是否已儲存、目前連線） | 隱藏網路 |
| 連接開放網路、WPA2／WPA3 個人網路 | 企業 802.1X、WEP（清單中顯示為不支援、不可點） |
| 螢幕鍵盤輸入密碼、顯示／隱藏密碼 | 固定 IP、DNS、Proxy |
| 顯示失敗原因、忘記已儲存的網路 | Wi-Fi 開關、熱點模式、桌面端遠端設定 |
| `network.status` 改由 riserbotd 實際回報（含有線） | |

## 3. 作法比較（已決定）

| 作法 | 取捨 | 結果 |
|---|---|---|
| riserbotd 呼叫 `nmcli` | NetworkManager 代管 DHCP、儲存、自動重連；需解析文字輸出 | **採用** |
| riserbotd 以 D-Bus 操作 NetworkManager | 事件即時；多一個函式庫，C 程式多很多 | 不採用 |
| wpa_supplicant + systemd-networkd | 映像較小；儲存、DHCP、錯誤原因要自己做 | 不採用 |
| 鍵盤：自製 QML | 無新授權；只需 ASCII | **採用** |
| 鍵盤：Qt Virtual Keyboard | 省工；開源版 GPL-3.0，外觀難配合 | 不採用 |

## 4. 畫面

- 入口：設定清單新增「網路」分類，放**第一項**。狀態列 Wi-Fi／LAN 圖示直接開這一頁。
- 分類順序變為：0 網路、1 天氣、2 日曆與通知、3 電腦、4 外觀、5 系統、6 關於、7 授權。`--section`、`Main.qml` 的分類索引常數、`check.sh` 一併更新。
- 「系統」頁移除「網路」列；「後端」列保留。

```
┌ ← 網路 ─────────────────────────────┐
│ 目前連線   Home-5G · 72%            │
│ 可用網路                       [↻]  │
│ ▂▄▆ Home-5G        已連線     [忘記]│
│ ▂▄▆ Office         已儲存     [忘記]│
│ ▂▄  Cafe                        🔒  │
│ ▂   Guest                           │
│ ▂   Corp           不支援           │
└─────────────────────────────────────┘
```

- 進入頁面時自動掃描一次；`↻` 手動重掃。掃描中保留舊清單並顯示「掃描中…」。
- 排序：目前連線在最上面，其餘依訊號強到弱；同名 SSID 合併取最強；空白或非 UTF-8 的 SSID 不列出；最多 40 筆。
- 目前連線列：有線時顯示「有線網路（LAN）」，Wi-Fi 清單照常可用。
- 點一列：
  - 目前連線：無動作。
  - 已儲存、開放網路：直接連線。
  - 加密且未儲存：開密碼畫面。
- 「忘記」：先跳確認框；忘記目前連線的網路時，提示會立即斷線。
- 連線中：該列顯示「連線中…」，其他列與重掃停用。
- 失敗：在該列下方顯示原因。`auth_failed` 時重新開密碼畫面（已儲存的網路也一樣）。

**密碼畫面**（`WifiPasswordDialog.qml`，蓋滿 stage，層級低於確認框）

- 上方：SSID、密碼欄、顯示／隱藏、取消、連接；下方約 260px 為鍵盤。
- 密碼長度 8–63 字元，或 64 個十六進位字元，不符合時「連接」停用。
- 按下連接後關閉畫面；取消、關閉時清掉輸入內容。
- 實體鍵盤（PC 開發）也能輸入。
- 開著時，底下頁面的上下滑換頁與右滑返回不得被觸發。

**鍵盤**（`OnScreenKeyboard.qml`，可重用，只送出字元／退格，不認得 Wi-Fi）

- 版面：小寫、大寫（Shift，點一次只作用一個字）、數字與符號（需要時分兩層）。
- 涵蓋全部可列印 ASCII（0x20–0x7E）。按鍵高度不小於 44px。

## 5. 協定（`shared/contracts/ipc.schema.json`）

| 訊息 | 方向 | 欄位 |
|---|---|---|
| `network.status`（既有） | d → UI | 不變；變化時推送，並在連線快照中 |
| `network.scan` | UI → d | 無 |
| `network.connect` | UI → d | `ssid`；`password`（選填） |
| `network.forget` | UI → d | `ssid` |
| `network.list` | d → UI | `scanning`、`networks[]`：`ssid`、`signal` 0–100、`security`（`open`／`psk`／`unsupported`）、`saved`、`active` |
| `network.result` | d → UI | `op`（`scan`／`connect`／`forget`）、`ssid`（scan 時省略）、`ok`、`code` |

`code`：`ok`、`auth_failed`、`not_found`、`dhcp_failed`、`timeout`、`busy`、`unavailable`（沒有 NetworkManager 或無線介面）、`failed`。

- `network.list` 不放進快照，只在 `network.scan` 後與 `forget`／`connect` 結束後推送。
- `psk` 網路沒帶 `password` 且未儲存：回 `auth_failed`。
- `ssid` 須為 1–32 位元組，`password` 須符合 §4 的長度且為可列印 ASCII，否則回 `error{bad_args}`。
- 收到 `auth_failed` 時，只有網路頁仍開著才彈出密碼畫面。
- UI 與後端斷線時，清除「掃描中／連線中」狀態。

## 6. riserbotd（新模組 `net.{c,h}`）

- 以 `fork` + `execvp` 執行 `nmcli`，**不經 shell**，環境設 `LC_ALL=C`。
- 不可阻塞事件迴圈：子行程輸出設為非阻塞，由現有 200ms 計時器讀取與 `waitpid`。（`mg_wrapfd` 是以 socket 方式讀寫，不直接拿來包 pipe。）
- 同一時間只跑一個使用者操作，進行中再收到指令回 `busy`。超過 45 秒終止並回 `timeout`。
- 狀態：每 5 秒查一次裝置狀態與目前 SSID／訊號（不觸發重掃），有變化才推 `network.status`。狀態查詢與使用者操作分開排程，互不回 `busy`。
- 解析 `nmcli -t` 輸出時處理 `\:` 與 `\\` 跳脫。
- 「已儲存」以設定檔內的 SSID 比對（設定檔名稱可能與 SSID 不同）；忘記時以 UUID 刪除所有符合的設定檔。
- 連線：
  - 新網路用 `nmcli --wait 30 --ask device wifi connect <ssid>`，密碼寫入子行程標準輸入，**不放在引數**。
  - 帶密碼連一個已儲存的網路：先刪舊設定檔再連。
  - 連線失敗且設定檔是這次建立的：刪掉。
- 密碼：不寫 log（含 debug 等級）、不存進 `config.json`、用完清掉緩衝區；由 NetworkManager 存在 root 才能讀的設定檔。
- 測試：環境變數 `RISERBOT_NMCLI` 可指向假的 nmcli 腳本；涵蓋清單解析（含跳脫字元）、錯誤碼對應、`busy`、逾時、密碼不出現在引數與 log。

## 7. UI 與開發工具

- `NetworkViewModel`：加 `networks`、`scanning`、`busySsid`、最後結果；`scan()`、`connectTo(ssid, password)`、`forget(ssid)` 發 `commandRequested`，由 `RiserbotClient` 送出。
- 新增 `SettingsNetwork.qml`、`WifiPasswordDialog.qml`、`OnScreenKeyboard.qml`。
- `MockBackend` 提供假清單（含四種列狀態）；密碼 `00000000` 回 `auth_failed`，其他成功。`fake-riserbotd` 回應三個新指令。
- 開發參數 `--dialog 5` 直接開密碼畫面，供 `check.sh` 截圖。
- 新字串補 `riserbot_zh_TW.ts`；缺的圖示（鎖、重新整理等）照 `frontend-plan.md` §4 加進圖示子集。

## 8. 系統設定與權限

以下都由 `device/scripts/setup-pi.sh` 安裝：

- 套件 `network-manager`、`polkitd`、`firmware-brcm80211`、`wireless-regdb`。
- polkit 規則：群組 `riserbot` 可掃描、控制網路、修改系統連線設定，不給其他 NetworkManager 權限。
- 無線地區碼固定 `TW`（modprobe 設定 `cfg80211 ieee80211_regdom=TW`）。

## 9. 尚未查證（實作第一步，在 Pi 上做）

任一項不成立就停下來回報，並重新決定作法。

1. 手上的 CM4 有無線模組。
2. 目前系統由什麼管理網路；改用 NetworkManager 後有線與 ssh 部署仍可用。
3. `nmcli --ask` 能從標準輸入讀密碼（WPA2 與 WPA3 各試一次）。
4. 密碼錯誤與 DHCP 失敗時 nmcli 的結束碼與訊息（用來區分 `auth_failed`、`dhcp_failed`）。
5. 換網路失敗後，NetworkManager 會連回原本的網路。
6. polkit 規則讓非 root 的 riserbotd 可以完成掃描、連線、忘記。

## 10. 驗收

| 環境 | 項目 |
|---|---|
| PC（WSL） | 後端單元測試與 IPC 測試通過；`check.sh` 無 QML 警告，網路頁、密碼畫面在深／淺、中／英下無破版 |
| Pi 實機 | 掃描、連開放與加密網路、密碼錯誤提示、忘記、重開機自動重連、觸控鍵盤可用 |

## 11. 分工

- Agent：schema、plan.md、riserbotd、UI、mock、系統設定、PC 測試。
- 貢獻者：新字串的繁中翻譯確認、§9 與 §10 的 Pi 實機驗證。
