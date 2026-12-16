# 天氣來源改用 Open-Meteo

## 目的
天氣資料改由 https://open-meteo.com/ 提供，不再需要 API key。

## 範圍
- 目標：後端抓取與解析改為 Open-Meteo；移除 `weather.apiKey`；UI 外觀與 IPC 格式不變。
- 非目標：多來源切換、城市搜尋／地理編碼、新增天氣欄位。
- 限制：Open-Meteo 免費 API 限非商業用途；資料為 CC BY 4.0，需署名。

## 做法
- 直接替換 OpenWeather（考慮過兩家並存可切換，但要多維護一套解析且沒有需求，不採用）。
- 未 commit 的 OpenWeather 實作直接覆蓋，不另外保留。

## 設計
1. 單一請求：`GET https://api.open-meteo.com/v1/forecast`，帶 lat/lon、current、daily（6 天，與 UI 顯示的天數相同）、`timezone=auto`。快取、逾時、重試、TLS 驗證照舊。
2. 不需 key，啟動後即以設定座標抓取；座標、語言改變或 refresh 時重抓。
3. WMO code 對照：0 clear；1,2 partly；3 與未知 cloudy；45,48 fog；51–67,80–82 rain；71–77,85–86 snow；95–99 storm。
4. `description` 由後端依 WMO code 與 `locale`（en／zh_TW）查表產生。
5. 移除後端 `weather.apiKey`、前端設定列、mock 與翻譯中的對應項目。
6. 設定的天氣頁顯示「Weather data by Open-Meteo.com」。
7. 測試（parse、code 對照、整合、TLS）先改再實作；更新 README、contracts 中提到 OpenWeather 之處。

## 留給實作者
描述文字用詞、解析函式的切分方式、測試資料。
