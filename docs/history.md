# 決策與進度歷史

精選決策與目前成果，不是完整 Git log。「現行契約」以 [plan.md](plan.md) 為準。

## 目前成果（2026-11-23）

| 範圍 | 狀態 | 驗證／限制 |
|---|---|---|
| 規劃 [plan.md](plan.md) v0.7 | 完成：F1–F8 規格、架構、里程碑 M0–M8 | 待決：螢幕橫放 90°／270°、載板是否引出 5V/GND |
| Pi UI（`device/ui`） | 七頁、浮層、設定、主題、繁中／英文、MockBackend 完成 | 僅 PC 截圖驗證；Pi 實機（觸控、效能）未驗證 |
| 背景拼貼 | 版型完成 | 素材待補 |
| 設定項 | 部分只存值、尚無效果 | 待 riserbotd 實作 |
| 協定 `shared/contracts/` | 僅 `launcher.schema.json` | 其餘 schema 待補 |
| riserbotd、桌面端、模組韌體 | 目錄已建，尚無實作 | M1 起 |
| 硬體 `03_Hardware_Riserbot/`、機構 `01_...` | 目錄已建 | 以各自 README 為準 |

## 決策

| 日期 | 決策 | 理由／取代關係 |
|---|---|---|
| 2026-11 | 螢幕選 Waveshare 5-DSI-TOUCH-A，UI 以 854×480 等比例縮放（已被 2026-11-23 取代） | 原生 720×1280 橫放為 1280×720；GPIO 5V 供電 |
| 2026-11-23 | 改用較便宜的 800×480 螢幕，UI 設計尺寸改 800×480（1:1）；字型由 LINE Seed TW 改 Google Sans Flex（OFL，Android 系統字體 Google Sans 的開源版），中文 fallback 系統 Noto Sans TC | Google Sans 為專有字型不能入庫；Pi 需 `apt install fonts-noto-cjk`。僅 PC mock 截圖驗證（800×480 七頁版面無破版），Pi 實機與 800×480 螢幕型號、驅動、觸控未驗證 |
| 2026-11 | 電腦開機改用 WoL + 桌面端，`usb-gadget/` 不再使用 | 不需 USB HID；PC 關機也可喚醒 |
| 2026-11 | 日曆由 Pi 直接串 Google Calendar／Microsoft Graph | PC 關機仍可同步 |
| 2026-11 | TLS 用 mbedTLS、模組 MCU 用 STM32C071 | 見 plan.md §7 已決 |
| 2026-11-23 | 文件集中 `docs/`（plan、ui-plan、history），新增 AGENTS.md | 保持根目錄簡潔 |

## 下一步

M0 Pi 實機（螢幕、觸控、eglfs）→ M1 `RiserbotClient` 取代 MockBackend、番茄鐘、`/api/config`。
