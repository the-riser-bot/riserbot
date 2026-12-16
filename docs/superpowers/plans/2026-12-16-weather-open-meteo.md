# Weather via Open-Meteo Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 天氣資料來源由 OpenWeather 換成 Open-Meteo，移除 API key。

**Architecture:** 只換 riserbotd 的抓取與解析：兩階段請求改為單一請求，解析輸出的 `weather.current` / `weather.forecast` IPC 訊息格式不變。前端只刪 key 相關項目並加署名。

**Tech Stack:** C11 + Mongoose + mbedTLS、CMake/CTest、Python 3 整合測試、Qt 6 QML。

**Spec:** `riserbot/docs/superpowers/specs/2026-12-16-weather-open-meteo-design.md`

## Global Constraints

- 路徑相對於 `/home/minexo79/qtws`；三個 repo（riserbot、riserbot-backend、riserbot-frontend）都在 `2026-12-16-weather` 分支，有未 commit 的 OpenWeather 實作，直接在其上覆蓋。
- 不做 commit（這台沒有 git identity，由使用者自己 commit）。
- IPC 格式不變；`description` 最長 48 字元。
- 不新增依賴、不做多來源切換或地理編碼。
- TLS 驗證維持 fail closed（沒有 CA 或憑證不符就不送請求）。
- 署名字串：`Weather data by Open-Meteo.com`。
- 沿用既有風格：繁中註解、檔頭流程圖（要跟著改）。

## Review Focus

1. daily 陣列含 `null` 或長度不一致 → 整筆拒絕、保留舊資料，不可顯示 0°（Task 1）。
2. Open-Meteo 的錯誤 JSON `{"error":true,"reason":"..."}` → 視為失敗（Task 1）。
3. 既有 config.json 還留著 `weather.apiKey` → riserbotd 正常啟動、其他設定不遺失、snapshot 不含該值（Task 2）。
4. 請求進行中改座標 → 舊回應丟棄（Task 2，保留既有測試）。
5. 切換語言 → 重抓，描述換語言（Task 2）。

---

### Task 1: WMO 對照與回應解析

**Files:**
- Modify: `riserbot-backend/src/weather_code.{h,c}`、`riserbot-backend/src/weather_parse.{h,c}`
- Test: `riserbot-backend/tests/test_weather_code.c`、`riserbot-backend/tests/test_weather_parse.c`

**Interfaces — Produces:**
- `const char *weather_code_from_wmo(int code);` 回傳七個 UI 代碼之一
- `const char *weather_description(int code, bool en);` 回傳非空靜態字串
- `bool weather_parse(struct mg_str body, bool en, char *current, size_t current_len, char *forecast, size_t forecast_len);` 兩則都成功才回 true

- [ ] **Step 1: 改寫 code 測試。** case 表：
  `{0,clear} {1,partly} {2,partly} {3,cloudy} {45,fog} {48,fog} {51,rain} {67,rain} {71,snow} {77,snow} {80,rain} {82,rain} {85,snow} {86,snow} {95,storm} {99,storm} {4,cloudy} {-1,cloudy}`。
  另斷言 `weather_description(3,false)` == `"陰"`、`weather_description(3,true)` == `"Overcast"`、`weather_description(999,false)` == `"多雲"`、`weather_description(999,true)` == `"Cloudy"`。
- [ ] **Step 2: 改寫 parse 測試。** 不再需要 TZ 與 code 替身；CMake 的 `test_weather_parse` 加入 `src/weather_code.c`。樣本：

```json
{"current":{"temperature_2m":27.4,"apparent_temperature":30.1,"relative_humidity_2m":72,"weather_code":3},
 "daily":{"time":[1797350400,1797436800],"weather_code":[0,61],
          "temperature_2m_max":[22,19],"temperature_2m_min":[15,14]}}
```

  斷言（`dayMs` = `(time + 43200) * 1000`，即當地中午）：
  - current == `{"type":"weather.current","temp":27.4,"feels":30.1,"humidity":72,"condition":"cloudy","description":"陰"}`；`en=true` 時 description 為 `Overcast`
  - forecast == `{"type":"weather.forecast","days":[{"dayMs":1797393600000,"code":"clear","hi":22,"lo":15},{"dayMs":1797480000000,"code":"rain","hi":19,"lo":14}]}`
  - 以下各回 false：HTML；`{"error":true,"reason":"x"}`；缺 `temperature_2m`；humidity 101；`daily.time` 為 `[]`；`temperature_2m_max` 為 `[22,null]`；`temperature_2m_min` 只有 1 個元素
- [ ] **Step 3: 確認失敗。** `cd riserbot-backend && cmake -S . -B build && cmake --build build --target test_weather_code test_weather_parse`，預期編譯失敗（新函式未定義）。
- [ ] **Step 4: 實作三個函式**，刪除 `weather_code_from_id`、`weather_parse_current`、`weather_parse_forecast`、依日期彙整與 UTF-8 截斷邏輯（描述改為自己的短字串，不需截斷）。描述表涵蓋 WMO 0,1,2,3,45,48,51,53,55,56,57,61,63,65,66,67,71,73,75,77,80,81,82,85,86,95,96,99；daily 最多取 8 天。
- [ ] **Step 5: 確認通過。** `cmake --build build --target test_weather_code test_weather_parse && ctest --test-dir build -R 'weather_(code|parse)' --output-on-failure`，預期 2/2 passed。（riserbotd 本身在 Task 2 前不會編過。）

### Task 2: 抓取流程與移除 API key

**Files:**
- Modify: `riserbot-backend/src/weather.{h,c}`、`src/main.c`、`src/config.c`、`src/config.h`、`README.md`、`README.zh-TW.md`
- Modify: `external/contracts/weather.schema.json`（backend 與 frontend 各一份 submodule，改成相同內容）、`external/contracts/ipc.schema.json`（同上）
- Test: `riserbot-backend/tests/test_weather.py`、`test_weather_tls.py`、`test_config.c`、`test_ipc.py`

**Interfaces — Consumes:** Task 1 的 `weather_parse`。

- [ ] **Step 1: 改寫 `test_weather.py`。** 假伺服器只服務 `/v1/forecast`，回 Task 1 樣本形狀（`latitude` 以 `24.` 開頭時 temp 11.5）。斷言：
  - 未設定任何東西就收到 current / forecast / updated，每次抓取恰好 1 個請求
  - query == `{"latitude":"25.0330","longitude":"121.5650","current":"temperature_2m,apparent_temperature,relative_humidity_2m,weather_code","daily":"weather_code,temperature_2m_max,temperature_2m_min","timezone":"auto","timeformat":"unixtime","forecast_days":"8"}`
  - `config.set locale=en` 後重抓，description == `Overcast`
  - 500、HTML、daily 含 null 各自得到 `stale:true`，且舊溫度 27.4 仍在
  - 保留既有「請求中改座標」與「無伺服器重啟讀快取」兩段
  - 刪除 401 與「key 不在 log／cache」斷言；`mode` 移除 `forecast_status`
- [ ] **Step 2: 改 `test_weather_tls.py`。** 回應改新形狀、config 寫 `{}`；斷言 `(1, True)`、`(0, False)`、`(0, False)`。
- [ ] **Step 3: 改 `test_config.c` 與 `test_ipc.py`。** 原本拿 `weather.apiKey` 測機密行為的地方改用 `agent.token`（值 `dev-token-1234`、旗標 `agent.tokenSet`）。`test_config.c` 新增：含 `{"weather.apiKey":"old","pomodoro.focus":40}` 的既有檔案載入後 focus == 40，snapshot 不含 `weather.apiKey` 也不含 `old`。
- [ ] **Step 4: 確認失敗。** `ctest --test-dir build --output-on-failure -R 'weather|config|ipc'`。
- [ ] **Step 5: 實作。**
  - `config.c` 刪 `weather.apiKey` 項目，`config.h` 註解改用 `agent.tokenSet` 舉例
  - `weather.c`：stage 縮為 `IDLE` / `FETCHING`；`weather_tick` 去掉 key 檢查，`g_settings` 改為 `lat|lon|locale`；`send_get` 組 `/v1/forecast?...`；回 200 且 `weather_parse` 成功才 `finish(true)`
  - `main.c` 預設 base URL 改 `https://api.open-meteo.com`
  - 兩份 README 的環境變數表、兩份 schema 的 description 文字（含 `ipc.schema.json:49` 的機密範例改 `agent.token`）改掉 OpenWeather / apiKey
- [ ] **Step 6: 全部通過。** `cmake --build build && ctest --test-dir build --output-on-failure`，預期 100% passed。
- [ ] **Step 7: 對真的 Open-Meteo 驗一次。** 用空 config、scratchpad 內的 socket 與 cache 路徑跑 `./build/riserbotd` 約 15 秒後停掉；預期 cache 檔出現，第一行是台北的 `weather.current`。

### Task 3: 前端設定頁、mock、翻譯

**Files:**
- Modify: `riserbot-frontend/qml/settings/SettingsWeather.qml`、`i18n/riserbot_zh_TW.ts`、`src/SettingsViewModel.cpp`、`src/RiserbotClient.cpp`、`src/WeatherViewModel.h`、`src/MockBackend.cpp`、`tools/fake-riserbotd/snapshot.h`
- Test: `riserbot-frontend/tests/tst_riserbotclient.cpp`、`scripts/check.sh`

- [ ] **Step 1:** `tst_riserbotclient.cpp:152` 附近若是測機密遮蔽，改用另一個仍存在的機密 key（`password`），斷言維持「值不出現在 log」。
- [ ] **Step 2:** `SettingsWeather.qml` 刪 API key 那個 `SettingItem`，在 Data 區末尾加 `info: true` 的 `SettingItem`：`icon: "cloud"`、`title: qsTr("Weather data by Open-Meteo.com")`。
- [ ] **Step 3:** `.ts` 刪 `OpenWeather API key` 條目，加 `Weather data by Open-Meteo.com` → `天氣資料由 Open-Meteo.com 提供`；`Configured` / `Not set` 只在其他地方沒用到時才刪。
- [ ] **Step 4:** 移除 `weather.apiKeySet`（`SettingsViewModel.cpp:33,149`、`snapshot.h:16`）與 `RiserbotClient.cpp:44` 的 `weather.apiKey` 判斷（保留其他機密判斷）；更新兩處提到 OpenWeather 的註解。
- [ ] **Step 5: 驗證。** `cd riserbot-frontend && scripts/dev.sh -n`，跑既有 C++ 測試，再跑 `scripts/check.sh`，預期 `ok:`；看 `build/shots/` 的 weather 設定頁截圖確認署名有顯示且未截斷。
- [ ] **Step 6:** `grep -rniI 'openweather\|weather.apiKey' riserbot-backend riserbot-frontend --exclude-dir=build --exclude-dir=.git --exclude-dir=third_party`，預期只剩 Task 2 Step 3 的舊設定相容測試。
