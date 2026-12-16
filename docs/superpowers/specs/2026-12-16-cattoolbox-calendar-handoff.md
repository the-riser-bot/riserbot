# CatToolbox：RiserBot 日曆同步與天氣設定 — 實作交接

> 日期：2026-12-16｜實作位置：https://github.com/minexo79/CatToolbox （Windows）
>
> 這份文件是自足的：不需要 riserbot 的任何 repo 就能實作。開工前請先讀 CatToolbox 的 `agent.md` 與 `VERIFY.md`，並遵守其中規則（分層、TDD、雙語字串與文件、DPAPI、0 warning）。

## 1. 要做什麼

兩件事：**日曆同步**（§2–§9）與**天氣設定頁**（§10，彼此獨立，可先做）。

RiserBot 是一台接 800×480 螢幕的 Raspberry Pi，上面跑 `riserbotd`。CatToolbox 已經用 WebSocket 連著它（`CatToolBox.Riserbot`）。

要讓 RiserBot 螢幕顯示使用者未來 7 天的行程並在開始前提醒。分工：

```
Google Calendar ─┐
                 ├─ NuGet 套件 ─▶ CatToolbox ── ws /ws/agent ──▶ riserbotd ──▶ 螢幕
Outlook ─────────┘               登入、抓取、合併   calendar.events   快取、顯示、提醒
```

- CatToolbox 負責：OAuth 登入、保管 token、抓行程、展開重複行程、合併、推送。
- riserbotd 負責：收下、存檔、顯示、提醒。**Pi 端由另一條線實作，不在這份範圍。**
- token、client secret **絕不**送給 Pi（這條 WebSocket 沒有加密）。
- 唯讀，不新增或修改行程。
- PC 關機期間不同步，這是已接受的取捨。

## 2. 第一項：先修現有的 JSON 跳脫 bug

riserbotd 的 JSON 解析器（Mongoose）**不支援 `\u0080` 以上的 `\uXXXX` 跳脫**，而 `System.Text.Json` 的 `ToJsonString()` 預設會把所有非 ASCII 字元跳脫掉。2026-12-16 對 riserbotd 實測 `launcher.catalog`：

| 線上送出的 name | 結果 |
|---|---|
| `"計算機"`（原始 UTF-8） | 正常 |
| `"計算機"`（.NET 預設） | **整則被拒，回 `bad_args`** |
| `"Steam 🎮"`（原始 UTF-8） | 正常 |
| `"Steam 🎮"` | 不報錯，但無法正確解碼（字串在跳脫處被截斷） |

所以現在只要快速啟動清單裡有一個中文名稱，整份清單就送不到 Pi；`info` 裡有非 ASCII 字元也一樣。日曆標題幾乎都是中文，必須先修。

規則：**送給 riserbotd 的 JSON，字串只跳脫 `"` 與 `\`，其他字元一律原始 UTF-8；控制字元先換成空白。** 輸出中不可出現 `\u`。

不要只換成 `JavaScriptEncoder.UnsafeRelaxedJsonEscaping` 或 `JavaScriptEncoder.Create(UnicodeRanges.All)`：它們仍會跳脫 emoji 等字元。協定訊息很單純，建議自己寫一個序列化函式，例如：

```csharp
public static string ToWire(JsonNode? node)
{
    var sb = new StringBuilder();
    Write(sb, node);
    return sb.ToString();

    static void Write(StringBuilder sb, JsonNode? n)
    {
        switch (n)
        {
            case null: sb.Append("null"); break;
            case JsonObject o:
                sb.Append('{');
                var firstKey = true;
                foreach (var (k, v) in o)
                {
                    if (!firstKey) sb.Append(',');
                    firstKey = false;
                    Str(sb, k); sb.Append(':'); Write(sb, v);
                }
                sb.Append('}');
                break;
            case JsonArray a:
                sb.Append('[');
                for (var i = 0; i < a.Count; i++) { if (i > 0) sb.Append(','); Write(sb, a[i]); }
                sb.Append(']');
                break;
            case JsonValue v when v.GetValueKind() == JsonValueKind.String: Str(sb, v.GetValue<string>()); break;
            default: sb.Append(n.ToJsonString()); break; // numbers, booleans
        }
    }

    static void Str(StringBuilder sb, string s)
    {
        sb.Append('"');
        foreach (var c in s)
        {
            if (char.IsControl(c)) { sb.Append(' '); continue; }
            if (c is '"' or '\\') sb.Append('\\');
            sb.Append(c);
        }
        sb.Append('"');
    }
}
```

所有 `ToJsonString()` 的送出點與長度計算都要改用它，至少包含：
- `AgentClient.Send`（含 4096 bytes 檢查）
- `AgentClient.AttemptAsync` 裡送 `hello` 的那行
- `AgentController.SendCatalog`（兩處長度檢查）

測試：中文、emoji、`"`、`\`、全形空白各一個案例，斷言輸出不含 `\u` 且可被 `JsonNode.Parse` 還原。這一項可以獨立 commit。

## 3. 協定：`calendar.events`（agent → riserbotd）

走現有連線，`hello` 與其他訊息都不變，`proto` 維持 1。

一次同步 = **完整清單**，切成一或多個 text frame：

```json
{"type":"calendar.events","seq":0,"last":false,"sources":["google","outlook"],"events":[{"title":"週會","startMs":1797386400000,"endMs":1797390000000,"source":"google","allDay":false}]}
{"type":"calendar.events","seq":1,"last":true,"sources":["google","outlook"],"events":[{"title":"牙醫","startMs":1797472800000,"endMs":1797476400000,"source":"outlook","allDay":false}]}
```

訊息欄位（全部必填，不可有其他欄位）：

| 欄位 | 型別 | 規則 |
|---|---|---|
| `type` | string | `"calendar.events"` |
| `seq` | integer | 每次同步從 0 開始，每個 frame +1 |
| `last` | boolean | 只有這次同步的最後一個 frame 為 `true` |
| `sources` | string[] | **目前已連結**的帳號種類，`"google"`、`"outlook"` 的子集；同一次同步的每個 frame 相同 |
| `events` | object[] | 這個 frame 帶的行程，可為空 |

行程欄位（全部必填，不可有其他欄位）：

| 欄位 | 型別 | 規則 |
|---|---|---|
| `title` | string | 1–80 個 UTF-16 code unit，超過就截斷（不可切開 surrogate pair）；空標題由 CatToolbox 填入「（無標題）」／「(No title)」 |
| `startMs` | integer | Unix 毫秒 |
| `endMs` | integer | Unix 毫秒，`>= startMs`，不含頭尾的尾端 |
| `source` | string | `"google"` 或 `"outlook"`，且必須出現在 `sources` |
| `allDay` | boolean | 全天行程：`startMs` = PC 本地時區起始日 00:00，`endMs` = 結束日**次日** 00:00 |

傳輸規則：
- 每個 frame 序列化後 **≤ 4096 bytes（UTF-8）**，超過會被斷線。依實際 bytes 切，不要依筆數切。
- frame 之間**間隔 100 ms**：riserbotd 未處理的接收緩衝區上限 16 KiB，連續灌入可能被斷線。每秒的 `status` 心跳照常送，可以穿插在 frame 之間，不可被擋住（5 秒沒 `status` 會被斷線）。
- 一次同步最多 **100 筆**，依 `startMs` 遞增排序（跨 frame 也是），超過取最早的 100 筆。
- 同時只送一批。上一批還沒送完又有新資料：等它送完再送新的。
- riserbotd 收到 `last:true` 才整批取代舊清單；中途斷線的半批會被丟棄。重連後從 `seq` 0 重送。
- 沒有行程、或使用者中斷所有連結，也要送：`{"type":"calendar.events","seq":0,"last":true,"sources":[],"events":[]}`（`sources` 依實際連結狀態）。
- 沒有 ack。驗證失敗 riserbotd 回 `{"type":"error","code":"bad_args"}`。**Pi 端還沒更新時會回 `bad_type`**：連線會保持，記 log 即可，不要重試或斷線。

## 4. 何時同步、何時推送

| 時機 | 抓 API | 推給 Pi |
|---|---|---|
| App 啟動且有連結帳號 | 是 | 抓完推 |
| 每 N 分鐘（預設 5，可選 1／5／10／15） | 是 | 抓完推 |
| 使用者按「立即同步」、連結或中斷帳號 | 是 | 抓完推 |
| WebSocket 變成 Online（含重連、Pi 重開機） | 否 | 推目前快取；還沒有快取就等第一次抓完 |

- 範圍：PC 本地時間今天 00:00 起算 7 天。
- 快取最後一次成功結果到 `IAppPaths` 根目錄下 `calendar\events.json`，App 重開後可直接推。
- **某一家抓失敗時，沿用那一家上次成功的行程**，另一家照常更新；不可因為斷網就推一份空清單把 Pi 上的行程清掉。
- 中斷連結某一家：立刻從快取移除那一家的行程並推送。
- log 不可出現 token、client secret、行程標題。

## 5. 抓取

### Google
- NuGet：`Google.Apis.Calendar.v3`、`Google.Apis.Auth`
- 登入：`GoogleWebAuthorizationBroker.AuthorizeAsync`（開系統瀏覽器、localhost callback、PKCE）。OAuth 用戶端類型選「**電腦版應用程式 / Desktop app**」。
- scope：`calendar.events.readonly`、`calendar.calendarlist.readonly`
- token 儲存：自己實作 `IDataStore`，DPAPI 加密放 `secrets\`。**不要用預設的 `FileDataStore`（明文）。**
- 行事曆：`CalendarList.List` 中 `selected == true` 的全部。
- 事件：`Events.List`，`TimeMin`/`TimeMax` 設範圍、`SingleEvents = true`（由 Google 展開重複行程）、`OrderBy = StartTime`，記得處理分頁。
- 全天行程回的是 `start.date` / `end.date`（`end` 已經是次日），用 PC 本地時區轉成 00:00。

### Outlook
- NuGet：`Microsoft.Identity.Client`、`Microsoft.Identity.Client.Extensions.Msal`（DPAPI 快取，目錄放 `secrets\`）、`Microsoft.Graph`
- 登入：`PublicClientApplication`，redirect `http://localhost`，authority `common`（個人與公司帳號）。先 `AcquireTokenSilent`；**背景同步遇到 `MsalUiRequiredException` 不可自己跳登入視窗**，改成狀態「需要重新登入」，由使用者按按鈕。
- scope：`Calendars.Read`
- 事件：`Me.CalendarView.GetAsync`（`startDateTime`/`endDateTime`），Graph 會展開重複行程；處理 `@odata.nextLink`。第一版只讀預設行事曆。
- 注意回傳的 `dateTime` + `timeZone`（可加 `Prefer: outlook.timezone="UTC"`）；`isAllDay` 的行程依日期轉成 PC 本地 00:00，不要當 UTC 時刻換算。

### 兩家共同
- 排除已取消的行程，以及使用者本人已拒絕邀請的行程。
- Google 授權被撤銷（`invalid_grant`）同樣進入「需要重新登入」。

## 6. UI

RiserBot 頁新增「日曆」區塊，沿用現有 `SettingCard` / `SettingExpander`，字串兩種語言都要：

- Google：Client ID、Client Secret（DPAPI）、狀態（未連結／已連結 + 帳號／需要重新登入）、連結／中斷按鈕
- Outlook：Application (client) ID、同樣的狀態與按鈕
- 同步間隔、「立即同步」、上次成功同步時間與行程筆數

## 7. 建議的切法

| 位置 | 內容 |
|---|---|
| `Core` | 行程 record、來源介面、合併／排序／截斷／沿用舊資料的規則（純邏輯，先寫測試） |
| `Infrastructure` | Google、Outlook 兩個來源實作、token 儲存、快取檔 |
| `CatToolBox.Riserbot` | `ToWire`、frame 切割、推送（掛在現有 `AgentClient` / `RiserbotService` 生命週期上） |
| `App` | ViewModel、View、字串、DI 組裝 |

順序：① 跳脫 bug → ② Core 規則 + frame 切割（用現有 `FakeRiserbotd` 測）→ ③ Google → ④ Outlook → ⑤ UI 與雙語文件。

## 8. 驗收

自動測試：
- [ ] 中文與 emoji 的 frame 不含 `\u`
- [ ] 100 筆長中文標題：每個 frame ≤ 4096 bytes，`seq` 連續，只有最後一個 `last:true`
- [ ] 101 筆只送最早 100 筆
- [ ] 0 筆送出一個空的 `last:true` frame
- [ ] Google 失敗、Outlook 成功：Google 的舊行程還在
- [ ] 中斷 Google：推出的清單沒有 `google` 行程，`sources` 不含 `google`
- [ ] 重連後從 `seq` 0 重送快取
- [ ] 分批送出期間 `status` 沒有中斷

手動（真帳號）：
- [ ] Google 登入、看到今天的行程筆數正確（含一個重複行程、一個全天行程）
- [ ] Outlook 同上
- [ ] 關掉 App 再開，不用重新登入
- [ ] `settings.json` 與 `logs\` 裡找不到 token、secret、行程標題
- [ ] 快速啟動加一個中文名稱的項目，Pi 上看得到

## 9. 使用者要自己準備的

實作時請在文件中寫出步驟，並在需要時請使用者提供：
1. Google Cloud Console：建專案 → 啟用 Google Calendar API → OAuth 同意畫面（外部，**發布為正式版**，測試狀態的 refresh token 7 天就過期）→ 建「電腦版應用程式」用戶端 → 取得 Client ID / Secret。
2. Microsoft Entra：應用程式註冊 → 帳戶類型含個人 Microsoft 帳戶 → 平台「行動與桌面應用程式」redirect `http://localhost` → 委派權限 `Calendars.Read` → 取得 Application (client) ID。

## 10. 天氣設定

天氣資料由 riserbotd 自己向 Open-Meteo 抓（不需要 API key，PC 關機也會更新）。CatToolbox **只負責填設定**，不抓天氣、不把天氣資料推給 Pi。

### 10.1 API（riserbotd 已經有，不用等 Pi 端改版）

與 WebSocket 同一個 host、port（預設 8000），HTTP，認證用現有的 RiserBot token：

```http
GET /api/config
Authorization: Bearer <token>

200 {"values":{"weather.units":"metric","weather.interval":15,"weather.city":"Taipei","weather.lat":25.033,"weather.lon":121.565, ...}}
```

```http
POST /api/config
Authorization: Bearer <token>
Content-Type: application/json

{"values":{"weather.city":"臺中市","weather.lat":24.147,"weather.lon":120.673}}

200 {"values":{"weather.city":"臺中市","weather.lat":24.147,"weather.lon":120.673}}
```

沒有 `weather.apiKey`／`weather.apiKeySet`（改用 Open-Meteo 後已移除）；POST 含 `weather.apiKey` 會整批回 400。

GET 會回全部設定，只取 `weather.*`。POST 只放要改的鍵，Pi 螢幕會立刻收到變更。

| 鍵 | 型別 | 限制 |
|---|---|---|
| `weather.city` | string | 顯示用，**≤ 63 bytes（UTF-8）**，約 21 個中文字 |
| `weather.lat` | number | -90 – 90，實際查天氣用的是經緯度 |
| `weather.lon` | number | -180 – 180 |
| `weather.units` | string | `"metric"` 或 `"imperial"` |
| `weather.interval` | integer | 分鐘，1 – 1440；UI 提供 5／15／30／60 |

| 回應 | 意思 |
|---|---|
| 200 | 已存檔 |
| 400 `{"error":"bad_args"}` | 有任一值不合法（或含 `\u` 跳脫），**整批都沒有改** |
| 401 `{"error":"unauthorized"}` | token 錯，或 Pi 上還沒設 token |
| 413 `{"error":"too_large"}` | body 超過 4096 bytes |
| 連不上 | Pi 沒開或不在同一個區網 |

**body 也要用 §2 的 `ToWire` 序列化**，不要用 `JsonContent.Create` / `PostAsJsonAsync`。2026-12-16 實測：`"臺中市"` 原始 UTF-8 回 200，`"\u81fa\u4e2d\u5e02"` 回 400。

### 10.2 UI

RiserBot 頁新增「天氣」區塊，沿用現有卡片樣式，字串雙語：

- 城市：輸入名稱 → 用 Open-Meteo Geocoding API 搜尋（不需 key，`https://geocoding-api.open-meteo.com/v1/search?name=<名稱>&count=5&language=<zh|en>`，文件：https://open-meteo.com/en/docs/geocoding-api）→ 列出 `results` 候選（含 `country`、`admin1`）→ 選一個後 `city`、`lat`、`lon` 一次 POST
- 經緯度：可展開手動輸入
- 溫度單位、更新間隔
- 狀態：儲存中／已儲存／連不上 Pi／token 錯誤

行為：
- 使用現有 RiserBot 設定的 host、port、token，不另外再問一次。
- 進入這一區時 GET 一次，畫面以 Pi 上的值為準（單位與間隔在 Pi 螢幕上也能改）。連不上時欄位停用。
- 變更即送出（沿用「沒有儲存按鈕」的慣例）；文字欄位在失焦或按 Enter 時才送。
- Open-Meteo 免費 API 限非商業用途，資料為 CC BY 4.0：天氣區塊要標示「Weather data by Open-Meteo.com」。

### 10.3 驗收

- [ ] 測試：POST body 含中文城市且不含 `\u`
- [ ] 測試：401、400、連不上各自顯示對應狀態
- [ ] 測試：城市名超過 63 bytes 會先截斷（不切開字元）再送
- [ ] 手動：搜尋「臺中」選一筆，Pi 設定 > 天氣的城市與經緯度跟著變
- [ ] 手動：選一個城市後 Pi 的天氣換成該地點

### 10.4 使用者要自己準備的

天氣不用準備任何東西（Open-Meteo 不需要 API key）。
