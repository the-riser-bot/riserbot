# 將 RiserBot 拆成多個 repo

日期：2026-12-10　狀態：已確認

## 目的

之後改用 GitHub org 管理專案，方便擴充；想貢獻的人可以只負責一個 repo，不必理解或改動整個專案。

## 目標

- 每個部分是一個獨立 repo，資料夾名稱以 `riserbot-` 開頭。
- 軟體分成 Pi 前端、Pi 後端、桌面端三個 repo。
- 每個程式 repo 只要 `git clone --recursive` 就能單獨編譯。
- 協定與共用 UI 資源各只有一份來源。
- 保留各部分的 git 歷史。

## 不做

- 不改任何功能、協定內容或 UI 外觀。只改路徑、建置設定和文件。
- 不把桌面端內部（`agent-core`、`app`、`platform-win`）再拆開。
- 不為空資料夾建 repo（`modules/`、`device/voice-agent/`）。
- 不修改或刪除原本的 `RiserBot` repo（本文件除外）。

算失敗的情況：某個 repo 必須靠旁邊的資料夾才能編譯，或同一份共用檔案出現在兩個 repo 裡各自維護。

## 做法比較（共用檔案怎麼放）

| 做法 | 優點 | 缺點 |
|---|---|---|
| **git submodule（已選）** | 一份來源；各端清楚記錄用哪一版，可分開升級 | clone 要加 `--recursive`；升級要多一個 commit |
| CMake FetchContent | 照常 clone 即可 | 第一次設定要連網；協定檔不參與編譯，不適合 |
| 各自複製 | 最簡單 | 協定和配色會各改各的 |

## Repo 清單

全部建在 `E:\SkyeOthers\` 底下，與原本的 `RiserBot` 並列。

| Repo | 內容（來自原本的路徑） | submodule |
|---|---|---|
| `riserbot-docs` | `README*.md`、`AGENTS.md`、`docs/`、`00_Image/` | — |
| `riserbot-frontend` | `02_Software_Riserbot/device/frontend/` | contracts、ui-common |
| `riserbot-backend` | `device/backend/` 放根目錄；`device/scripts/setup-pi.sh` → `scripts/`；`device/system/` → `system/` | contracts |
| `riserbot-desktop` | `02_Software_Riserbot/desktop/` | contracts、ui-common |
| `riserbot-contracts` | `shared/contracts/` | — |
| `riserbot-ui-common` | 從前端抽出：`Singleton.h`、`Palette.js`、`IconGlyphs.js`、Google Sans Flex 與 Material Symbols 字型及授權、`gen_palette.py`、`gen_icons.py`、`icons.json` | — |
| `riserbot-hardware` | `03_Hardware_Riserbot/` | — |
| `riserbot-mechanical` | `01_3D_MD_ME_Riserbot/` | — |

入口 repo 叫 `riserbot-docs` 而不是 `riserbot`：Windows 不分大小寫，`riserbot` 會和現有的 `RiserBot` 資料夾撞名。

## 需要跟著改的地方

- **submodule 路徑**：放在各 repo 的 `external/contracts`、`external/ui-common`。網址用相對路徑（`../riserbot-contracts`），本機並列資料夾和之後任何 org 名稱都能用。
- **桌面端 `CMakeLists.txt`**：原本指向 `../device/frontend/...` 的路徑改指向 `external/ui-common`。
- **前端 `CMakeLists.txt`**：共用的 QML/JS 用資源別名放回原本的模組路徑，QML 的 `import` 不用改；兩個共用字型在建置後一樣複製到執行檔旁的 `fonts/`；授權文字從 submodule 嵌入。
- **後端腳本**：`setup-debug.sh` 與 `launch.json.example` 裡寫死的 `02_Software_Riserbot/...` 路徑。
- **`setup-pi.sh` 的下一步提示**與前端腳本裡提到它的地方：改指向 `riserbot-backend`。
- **文件**：每個 repo 有自己的 `README.md`、`README.zh-TW.md`、`.gitignore`、`.gitattributes`；程式 repo 另有簡短的 `AGENTS.md`，整體規劃與 coding style 連到 `riserbot-docs`。
- **`.claude/skills`**：依用途分配。Qt 系列給前端和桌面端，KiCad／BOM 系列給 hardware，Humanizer 給 docs。

## 限制

- 歷史用 git 內建工具重寫，不安裝額外套件。各 repo 的 commit hash 會和原本不同。
- 只帶 `master`。其他分支都已合併；一筆 stash（`AGENTS.md` 改一行）不會帶過去。
- 專案目前沒有 `LICENSE` 檔。開放別人貢獻前應該補上，用哪一種由你決定，這次不加。

## 完成的判定

1. 每個程式 repo 重新 `git clone --recursive` 到空資料夾後：
   - 桌面端：`scripts\dev.ps1 -Test -NoRun` 編譯與測試通過。
   - 前端：PC 上以 mock 後端編譯、測試通過，截圖確認字型、圖示、配色正常。
   - 後端：在 Linux（WSL）編譯並通過 `ctest`。
2. 各 repo 的 `git log` 看得到原本的 commit。
3. 除了歷史文件，沒有任何檔案還指向 `02_Software_Riserbot` 或 `../device/`。

本機環境做不到的驗證會明確列為未驗證。實機部署到 Pi 一律未驗證。

## 推送

8 個 repo 推到 <https://github.com/the-riser-bot>（org 已建立）。原本的 repo 不是公開的，所以新 repo 也先設為私有；要不要公開由你決定。

## 由實作者決定

重寫歷史的指令、commit 的切法、各 README 的內容。
