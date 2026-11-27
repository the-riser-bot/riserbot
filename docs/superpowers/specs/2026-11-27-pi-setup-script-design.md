# 開發映像改為環境設定腳本（短版設計）

## 目的

其他開發者燒好官方 Raspberry Pi OS Lite 64-bit（trixie）後，在 PC 執行一支腳本就能設定好開發環境，不必逐行輸入指令。正式映像與 OTA 之後由 [rpiota](https://github.com/minexo79/rpiota) 整合。

## 目標與非目標

- 目標：一支腳本、透過 ssh、可重複執行。
- 不做：產生映像、OTA、分割區配置、部署或自動啟動程式、為 rpiota 預留介面、PC 端工具安裝（交叉編譯器、Qt）。

## 作法比較

| 做法 | 取捨 | 結果 |
|---|---|---|
| A. 原地擴充 `device/frontend/scripts/setup-pi.sh` | 改動最少；腳本也設定後端，位置不符 | 未選 |
| **B. 搬到 `device/scripts/setup-pi.sh`** | 前後端共用的位置；要改引用路徑 | **採用** |
| C. 在 Pi 上下載執行 | PC 不需 bash；步驟較多，和 deploy 腳本用法不同 | 未選 |

## 腳本

位置：`02_Software_Riserbot/device/scripts/setup-pi.sh`（由原檔 `git mv`）。沿用 `PI_HOST`（預設 `riserbot.local`）、`PI_USER`（預設 `pi`）與互動詢問。Windows 用 Git Bash 或 WSL 執行。

前置（寫在 README）：用 Raspberry Pi Imager 燒錄，設定使用者、主機名稱、啟用 ssh 與公鑰。

| 步驟 | 內容 |
|---|---|
| 1. 連線 | 測試 ssh；確認是 arm64 的 trixie，不是就停止 |
| 2. 套件 | `apt-get update`、`install -y`：原 layer 的全部套件加原 `setup-pi.sh` 的套件，清單只寫在腳本裡 |
| 3. 群組 | 建立系統群組 `riserbot`；把使用者加入 `riserbot`、`video`、`render`、`input` |
| 4. 目錄 | `~/riserbot`；`/etc/riserbot`（`<user>:riserbot`、0750）；`/etc/tmpfiles.d/riserbot.conf` 建立 `/run/riserbot`（0770）並立即套用 |
| 5. Qt | `/etc/profile.d/riserbot-qt.sh` 設 `QT_QPA_PLATFORM=eglfs` |
| 6. 結尾 | 印出 Qt 版本、提醒重新登入讓群組生效、下一步指令 |

執行時以英文印出目前流程：每一步開始前印 `==> [n/6] …`，步驟 3–5 在 Pi 上逐項印出；腳本的輸出訊息一律英文。

任一步失敗就停止（`set -euo pipefail`）。sudo 需要密碼時由 `ssh -t` 在終端機詢問，密碼不經過腳本；步驟 3–5 合併成一次 ssh，減少詢問次數。

## 其他變更

- 刪除 `02_Software_Riserbot/console/image/`（`console/` 因此變空，目錄移除）與 `.gitignore` 的 `# rpi-image-gen`、`work/`。
- 刪除未提交的 `docs/superpowers/plans/2026-11-26-ota-ab-update.md`；`history.md` 未提交的 OTA 列改寫為「OTA 與正式映像改由 rpiota 整合」，另加本次變更一列。舊紀錄列不改。
- 更新：根目錄 README（中、英）、`02_Software_Riserbot/README`（中、英）、`plan.md` 映像段落、`frontend/scripts/deploy.sh` 的提示與註解。
- Wi-Fi 設計與計畫（Task 8 及其他提到映像處）：套件與 polkit 規則只加到新腳本。

## 分工

代理完成腳本、刪除與文件；貢獻者在實機跑一次並把結果記到 `history.md`。

## 驗證

- PC：`bash -n`；搜尋確認沒有殘留的舊路徑引用。
- 未驗證（需實機）：套件名稱在 Raspberry Pi OS trixie 是否齊全、重複執行、eglfs 啟動。
