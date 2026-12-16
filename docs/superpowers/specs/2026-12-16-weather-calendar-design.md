# 天氣與日曆（Pi 端）設計

> 2026-12-16｜對應 plan.md M4、M5｜桌面端部分見 [交接文件](2026-12-16-cattoolbox-calendar-handoff.md)

## 目的
天氣與日曆目前只有 UI 與假資料，要在 Pi 上顯示真實資料並在行程前提醒。

## 範圍
- **做**：riserbotd 抓 OpenWeather；riserbotd 接收 CatToolbox 推來的行程；contracts、設定頁與文件配合修改。
- **不做**：CatToolbox 的程式（另一份交接文件，含天氣設定頁）、Pi 上輸入 API key／座標的畫面、提示音、桌面端系統通知。
- **不可發生**：斷網或 PC 關機就把已有的天氣／行程清空；日曆 token 出現在 Pi 上。

## 做法選擇
| | 優點 | 代價 |
|---|---|---|
| **A. CatToolbox 抓、推給 Pi（採用）** | 套件做完登入與兩家 API；token 不離開 PC | PC 關機期間沒有新行程 |
| B. CatToolbox 登入、token 交給 Pi 抓 | PC 關機仍同步 | 兩家 API 用 C 重寫；MSAL 不交出 refresh token；token 明文過區網 |
| C. .ics 訂閱網址 | 不用 OAuth | 更新延遲由服務商決定；公司帳號常禁止 |

貢獻者選 A（2026-12-16），理由是桌面端能直接用第三方套件整合。這取代 plan.md F3「Pi 直接串接」與 history.md 2026-11 的決定。桌面端由 riserbot-desktop 改為 CatToolbox。

## 第 1 段：天氣
- API key、城市、經緯度由 CatToolbox 經現有的 `/api/config` 寫入（交接文件 §10），不需要新 API。設定頁的「Edit in the desktop app」文字改為指向 CatToolbox；單位與更新間隔在 Pi 上仍可改。
- Mongoose 改用 `MG_TLS_MBED`，CA 用系統憑證。**先驗證 aarch64 靜態交叉編譯連得上 mbedTLS 再做其他事**，這是最大的未知數。
- 新模組 `weather.{h,c}`：依 `weather.lat/lon/apiKey/interval` 與 `locale` 抓 Current Weather 與 5 Day / 3 Hour Forecast；3 小時資料依 Pi 本地日期彙整成每日高低溫與代碼。
- 觸發：啟動、每 `weather.interval` 分鐘、`weather.refresh`、相關設定或 `locale` 改變。
- 成功後寫快取檔（原子寫入）；失敗或重開機時送快取並標 `stale`。沒有 API key 時不發請求。
- `weather.schema.json` 的 `condition` 補上 `snow`、`fog`（ViewModel 已列這兩碼），並確認 UI 有對應圖示。

## 第 2 段：日曆
- `agent.schema.json` 新增 `calendar.events`，格式與限制以交接文件 §3 為準。
- 新模組 `calendar.{h,c}`，由 `ws_agent` 轉交：累積 frame，`seq` 不連續就丟棄整批，`last:true` 才取代清單、原子寫檔、推 `calendar.events` 給 UI；UI 連上時放進快照。
- `sources` 寫回 `calendar.google` / `calendar.outlook`（預設改為 false，修掉沒登入也顯示「已連結」）。
- 設定頁：兩個「連結」按鈕改成唯讀狀態並提示到 CatToolbox 連結；「同步間隔」移到 CatToolbox。
- 提醒沿用現有 `ReminderPopup`，不改。
- 可在 CatToolbox 完成前用測試腳本推假行程驗收。

## 第 3 段：文件
plan.md（§2、§4、F3、M5）、history.md、各 README 的日曆與桌面端敘述。

## 驗收
- 每個新模組有 ctest；`test_agent.py` 加上分批、斷線半批、不合法 frame、中文與 emoji 標題。
- PC 上以真 API key 看到天氣；斷網後仍顯示並標示離線。
- 推假行程後首頁與日曆頁更新，重啟 riserbotd 後還在，時間到跳提醒。
- Pi 實機未測的項目明列為未驗證。

## 留給實作者決定
快取檔路徑與格式、模組內部函式切分、HTTP 逾時值。

## 留給貢獻者的一塊（AGENTS.md）
OpenWeather 天氣 id → `clear`／`partly`／`cloudy`／`rain`／`storm`／`snow`／`fog` 的對應函式。
