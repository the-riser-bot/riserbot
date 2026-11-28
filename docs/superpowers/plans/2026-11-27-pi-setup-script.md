# Pi 環境設定腳本 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 用一支透過 ssh 執行的腳本設定 Pi 開發環境，取代自建開發映像。

**Architecture:** `setup-pi.sh` 在 PC 執行，依序用 ssh 檢查系統、apt 安裝套件、設定群組／目錄／Qt 環境變數。`console/image/` 刪除，文件同步更新。

**Tech Stack:** Bash、ssh、apt（Raspberry Pi OS Lite 64-bit trixie）。

**Spec:** [2026-11-27-pi-setup-script-design.md](../specs/2026-11-27-pi-setup-script-design.md)

## Global Constraints

- 路徑以 repo 根目錄為準；`SW` = `02_Software_Riserbot`。
- 腳本位置 `SW/device/scripts/setup-pi.sh`；環境變數 `PI_HOST`（預設 `riserbot.local`）、`PI_USER`（預設 `pi`）與原本的 `ask` 互動詢問。
- 只接受 arm64 的 trixie；任一步失敗就停止（`set -euo pipefail`）；可重複執行。
- sudo 密碼由 `ssh -t` 在終端機詢問，不經過腳本。
- 腳本依 `docs/coding-style.md`：檔頭含流程圖、中文註解。
- 腳本輸出一律英文；六個步驟開始前各印一行 `==> [n/6] <description>`：`Checking ssh connection`、`Checking target OS`、`Installing packages`、`Configuring user groups`、`Creating directories`、`Configuring Qt environment`；步驟 4–6 的行在遠端指令內印出。
- 不做：映像、OTA、部署、自動啟動、PC 端工具安裝、為 rpiota 預留介面、Wi-Fi 套件（屬 Wi-Fi 計畫 Task 8）。

## Review Focus

- Windows checkout（`core.autocrlf=true`、目前沒有 `.gitattributes`）讓 `.sh` 變 CRLF：腳本與傳到 Pi 的指令都要能執行 → `*.sh` 固定 LF。
- 重複執行：群組已存在、`/etc/riserbot/config.json` 已存在時不失敗、不覆蓋。
- 燒錯系統（32-bit 或 bookworm）：安裝任何東西之前就停止，訊息說明偵測到什麼。
- Pi 端中途某個指令失敗：整支腳本回傳非 0，不印出完成訊息。
- `PI_USER` 不是 `pi`：群組與目錄擁有者用實際登入者。

---

### Task 1: 環境設定腳本（代理）

**Files:**
- Move + rewrite: `SW/device/frontend/scripts/setup-pi.sh` → `SW/device/scripts/setup-pi.sh`（`git mv`，保持 100755）
- Create: `.gitattributes`（`*.sh text eol=lf`）
- Modify: `SW/device/frontend/scripts/deploy.sh:8,50`
- Test（暫存，不提交）: scratchpad 內的 `test-setup-pi.sh` 與假 `ssh`

**Interfaces:**
- Produces: 指令 `[PI_HOST=…] [PI_USER=…] SW/device/scripts/setup-pi.sh`，成功回傳 0。

- [ ] **Step 1: 寫失敗測試。** 假 `ssh` 放在 `PATH` 最前面：把所有引數附加到 log；指令含 `os-release` 時印 `$FAKE_OS`；指令含 `$FAKE_FAIL`（非空）時回傳 1；其餘回傳 0。以 `PI_HOST=h PI_USER=dev`、stdin 接 `/dev/null` 執行腳本，斷言：

| 案例 | 假環境 | 斷言 |
|---|---|---|
| 正常 | `FAKE_OS="trixie arm64"` | 結束碼 0；log 含 `dev@h`、`apt-get install -y`、下表每個套件、`groupadd`、`usermod -aG video,render,input,riserbot`、`/etc/tmpfiles.d/riserbot.conf`、`systemd-tmpfiles --create`、`/etc/profile.d/riserbot-qt.sh`、`QT_QPA_PLATFORM=eglfs` |
| 錯誤系統 | `"bookworm arm64"`、`"trixie armhf"` | 結束碼非 0；log 不含 `apt-get`；stderr 含偵測到的字串 |
| apt 失敗 | `FAKE_FAIL=apt-get` | 結束碼非 0；log 不含 `usermod`；輸出不含 `next:` |
| 設定失敗 | `FAKE_FAIL=usermod` | 結束碼非 0；輸出不含 `next:` |
| 可重複 | 靜態檢查 | 遠端指令用 `groupadd -r -f`、`mkdir -p`、`install -d`；不含寫入 `config.json` |
| 進度輸出 | `FAKE_OS="trixie arm64"` | stdout 依序有 `==> [1/6]`～`==> [3/6]` 與各自描述；log 內遠端指令依序含 `==> [4/6]`～`[6/6]`；錯誤系統案例不印 `[3/6]` |
| 換行 | `git ls-files --eol` | 腳本為 `w/lf` |

- [ ] **Step 2: 執行測試。** 預期失敗：找不到 `SW/device/scripts/setup-pi.sh`。
- [ ] **Step 3: 搬移並改寫腳本。**

流程（依 spec 步驟表）：
1. `ssh "$target" true`，失敗印訊息並停止。
2. `ssh "$target" '. /etc/os-release; echo "$VERSION_CODENAME $(dpkg --print-architecture)"'`，必須等於 `trixie arm64`。
3. `ssh -t` 執行 `sudo apt-get update && sudo apt-get install -y <套件>`。
4. 一次 `ssh -t`，遠端指令以 `set -eu` 開頭、作為引數傳入（不用 stdin，否則 sudo 無法詢問）；使用者名稱在遠端用 `id -un` 取得：
   - `sudo groupadd -r -f riserbot`、`sudo usermod -aG video,render,input,riserbot "$u"`
   - `mkdir -p "$HOME/riserbot"`
   - `sudo install -d -m 0750 -o "$u" -g riserbot /etc/riserbot`
   - `/etc/tmpfiles.d/riserbot.conf` 內容 `d /run/riserbot 0770 <u> riserbot -`，再 `sudo systemd-tmpfiles --create /etc/tmpfiles.d/riserbot.conf`
   - `/etc/profile.d/riserbot-qt.sh` 內容 `export QT_QPA_PLATFORM=eglfs`
5. 印出 cmake／Qt 版本、「重新登入 ssh 讓群組生效」、`next:` 兩行（`device/backend/scripts/deploy.sh --run`、`device/frontend/scripts/deploy.sh --run`，帶 `PI_HOST`、`PI_USER`）。

套件（腳本內分組並保留原 layer 的註解）：

```
libqt6quick6 libqt6quickcontrols2-6 libqt6network6 libqt6opengl6 qt6-qpa-plugins
qml6-module-qtqml qml6-module-qtqml-workerscript qml6-module-qtquick
qml6-module-qtquick-controls qml6-module-qtquick-layouts qml6-module-qtquick-shapes
qml6-module-qtquick-templates qml6-module-qtquick-window
libgl1-mesa-dri libegl1 libgles2 libgbm1 libinput10 libxkbcommon0 fontconfig fonts-noto-cjk
rsync gdbserver socat jq evtest libinput-tools avahi-daemon
build-essential cmake ninja-build qt6-base-dev qt6-base-dev-tools qt6-declarative-dev
qt6-declarative-dev-tools qt6-tools-dev qt6-tools-dev-tools qt6-l10n-tools
```

- [ ] **Step 4:** `deploy.sh` 第 8 行與第 50 行的提示改為 `device/scripts/setup-pi.sh`。
- [ ] **Step 5: 驗證。** 重跑測試全部通過；`bash -n` 檢查 `setup-pi.sh` 與 `deploy.sh` 無輸出；加入 `.gitattributes` 後用 `git ls-files --eol '*.sh'` 確認全部 `w/lf`（仍是 CRLF 的檔案重新 checkout，只限沒有未提交修改者）。
- [ ] **Step 6: Commit**（含 spec 與本計畫）`device: set up the Pi over ssh with scripts/setup-pi.sh`

---

### Task 2: 移除映像建置並更新文件（代理）

**Files:**
- Delete: `SW/console/image/`（`build.sh`、`config/`、`layer/`）、`docs/superpowers/plans/2026-11-26-ota-ab-update.md`（未追蹤）
- Modify: `.gitignore`（刪 `# rpi-image-gen`、`work/`）、`README.md`、`README.zh-TW.md`、`SW/README.md`、`SW/README.zh-TW.md`、`docs/plan.md:45`、`docs/history.md`、`docs/superpowers/specs/2026-11-27-wifi-settings-design.md`（§8、§9）、`docs/superpowers/plans/2026-11-27-wifi-settings.md`（Task 8）

**Interfaces:**
- Consumes: Task 1 的腳本路徑與環境變數。

- [ ] **Step 1: 刪除。** 刪前確認 `SW/console/` 除 `image/` 外沒有其他檔案；有的話停下回報。
- [ ] **Step 2: README。**
  - 根目錄「執行環境」第一點改為：官方 Raspberry Pi OS Lite 64-bit（trixie），開發環境用 `setup-pi.sh` 設定；正式映像與 OTA 由 [rpiota](https://github.com/minexo79/rpiota) 整合。中英同步。
  - `SW/README*`：刪 `console/` 列；新增「Pi 開發環境」小節：Raspberry Pi Imager 設定使用者、主機名稱 `riserbot`、ssh 公鑰 → 在 Git Bash 或 WSL 執行腳本（含 `PI_HOST` 範例）→ 重新登入。
- [ ] **Step 3: plan.md** 第 45 行改寫為腳本流程與 rpiota，保留「在哪裡編譯」的說明，並依 `deploy.sh` 現況寫正確：riserbotd 在 PC 交叉編譯，riserbot-frontend 原始碼同步到 Pi 上建置。
- [ ] **Step 4: history.md。** 未提交的 OTA 列改為「OTA 與正式映像改由 rpiota 整合；本專案不再自建」；新增本次一列：腳本取代開發映像、驗證只有假 ssh 測試與 `bash -n`、未驗證項目照 spec。舊列不改。
- [ ] **Step 5: Wi-Fi 文件。** spec §8 標題改「系統設定與權限」，套件、地區碼、polkit 只由 `device/scripts/setup-pi.sh` 安裝；§9 的「目前映像」改「目前系統」。plan Task 8：移除映像 Step 1，併入 `setup-pi.sh` 步驟（套件、modprobe、polkit、停用衝突服務），更新 Files、`bash -n` 路徑、刪 `ig metadata --lint`、commit 訊息改 `device: add NetworkManager and Wi-Fi permissions to setup-pi.sh`。
- [ ] **Step 6: 驗證。** `git grep -nE "console/image|rpi-image-gen|frontend/scripts/setup-pi"`：只允許出現在 `docs/history.md` 舊列與本 spec／計畫。`git status` 沒有範圍外的變更。
- [ ] **Step 7: Commit** `console: remove the dev image build in favour of the setup script`

---

### Task 3: 實機驗收（貢獻者）

- [ ] **Step 1:** Imager 燒 Raspberry Pi OS Lite 64-bit（trixie），在 PC 執行：

```bash
PI_HOST=riserbot.local PI_USER=pi 02_Software_Riserbot/device/scripts/setup-pi.sh
```
Expected: 全部套件裝得起來，最後印出 `next:`。

- [ ] **Step 2:** 再執行一次。Expected: 同樣成功。
- [ ] **Step 3:** 重新登入後 `id -nG` 含 `video render input riserbot`；`ls -ld /run/riserbot /etc/riserbot` 群組為 `riserbot`；重開機後 `/run/riserbot` 仍存在。
- [ ] **Step 4:** 前端 `deploy.sh --run`，畫面以 eglfs 出現。
- [ ] **Step 5:** 結果（環境：Pi 實機）記入 `docs/history.md` 並 commit。
