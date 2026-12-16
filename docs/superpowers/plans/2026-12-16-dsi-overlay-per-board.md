# DSI Overlay Per Board Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** `setup-pi.sh` 不再把 `dtoverlay=vc4-kms-dsi-7inch,dsi0` 寫死；3A+（螢幕接 DSI1）與 CM4（接 DSI0）都能得到正確的背光節點，開機不再有 `systemd-backlight` 的連續失敗。

**Architecture:** 預設不加 overlay，交給 Pi OS 的 `display_auto_detect` 偵測官方 7 吋螢幕；板子偵測不到（CM4 的 DSI0）時，用 `PI_DSI_PORT=dsi0` 讓腳本加上明確的 overlay。`riserbotd` 與前端不改。

**Tech Stack:** Bash（`setup-pi.sh`）、Raspberry Pi OS Lite trixie arm64、`/boot/firmware/config.txt`。

## 問題與根因（2026-12-16，Pi 3A+ 全新環境）

| 現象 | 證據 |
|---|---|
| `riserbotd` 印 `backlight: cannot write /sys/class/backlight/0-0045/brightness (udev rule / riserbot group?)` | 該檔權限為 `root:riserbot rw-rw-r--`，帳號在 `riserbot` 群組；錯誤是 EIO，不是 EACCES，所以不是權限問題 |
| 開機 `systemd-backlight@backlight:0-0045` 連續失敗（`Failed to write 'brightness': Input/output error`，最後 `Start request repeated too quickly`） | `journalctl -b -p warning` |
| dmesg `panel-simple 0.panel_disp: failed to enable backlight: -5` | 兩組 `panel_disp@0`／`@1` 同時存在 |
| 有兩個背光節點 `0-0045` 與 `10-0045` | `ls -l /sys/class/backlight/*/brightness` |

根因：`setup-pi.sh` 第 8 步為 CM4 寫了 `dsi0` overlay；3A+ 的螢幕在 DSI1，真正的背光是 `10-0045`。`dsi0` overlay 在沒有螢幕的 DSI0 上註冊了假的 `0-0045`，對它寫入就是 I2C EIO；`bl_init` 用 `readdir` 取第一個節點，剛好選到假的。

## Global Constraints

- 只改 `riserbot-backend` 的 `scripts/setup-pi.sh` 與文件；不改 `backlight.c`、不改協定、不改前端。
- 腳本要可重複執行，且不自動刪除使用者已經寫進 `config.txt` 的行。
- CM4 的行為要保持可用（`PI_DSI_PORT=dsi0`），不能讓已驗證的板子退化。
- 實機沒驗證的項目一律寫「未驗證」，不寫完成。

## Review Focus

- 預設（不給 `PI_DSI_PORT`）時 `config.txt` 完全不被這一步改動。
- `PI_DSI_PORT` 只接受 `dsi0`／`dsi1`，其他值要報錯結束，不能把任意字串寫進 `config.txt`。
- 步驟數字（`[8/9]`）、檔頭流程圖與 README 的說明一致。
- plan.md 與 frontend-plan.md 不再把 `dsi0` 當成所有板子的必要設定。

---

### Task 1: 貢獻者先在 3A+ 手動驗證（貢獻者做，一行）

**檔案：** Pi 上的 `/boot/firmware/config.txt`

- [ ] **Step 1: 確認 `10-0045` 才是真的**

```bash
cat /sys/class/backlight/10-0045/brightness
echo 200 | tee /sys/class/backlight/10-0045/brightness   # 預期螢幕亮度改變
echo 200 | tee /sys/class/backlight/0-0045/brightness    # 預期 Input/output error
```

- [ ] **Step 2: 註解掉 `dsi0` 那一行**

Before：
```
dtoverlay=vc4-kms-dsi-7inch,dsi0
```
After：
```
#dtoverlay=vc4-kms-dsi-7inch,dsi0
```

- [ ] **Step 3: 重開機後檢查**

```bash
sudo reboot
# 重開後
ls /sys/class/backlight/                       # 預期只剩 10-0045
journalctl -b -p warning | grep -i backlight   # 預期沒有輸出
```

預期：螢幕顯示與觸控正常。若螢幕沒亮或節點不對，**停止**，不進 Task 2，把結果貼回來。

### Task 2: `setup-pi.sh` 第 8 步改為可選的 `PI_DSI_PORT`

**檔案：** `riserbot-backend/scripts/setup-pi.sh`（檔頭說明、`ask` 區、第 8 步）

- [ ] **Step 1: 檔頭流程圖**

Before：
```
#   │ 8. DSI 螢幕 overlay      │（config.txt 加 dtoverlay，重開機後生效）
```
After：
```
#   │ 8. DSI 螢幕 overlay      │（預設交給 display_auto_detect；PI_DSI_PORT 才加 dtoverlay）
```

- [ ] **Step 2: 讀取並驗證 `PI_DSI_PORT`**

在 `ask PI_HOST ...; ask PI_USER ...` 之後加：
```bash
# 空 = 不加 overlay（官方 7 吋螢幕由 display_auto_detect 偵測，3A+ 接 DSI1 屬此類）；CM4 接 DSI0 要設 dsi0
PI_DSI_PORT="${PI_DSI_PORT:-}"
case "$PI_DSI_PORT" in ""|dsi0|dsi1) ;; *) echo "PI_DSI_PORT must be empty, dsi0 or dsi1 (got '$PI_DSI_PORT')" >&2; exit 1;; esac
```

- [ ] **Step 3: 第 8 步改寫**

`remote` 是 `<<'EOF'`（不展開變數）的 heredoc，所以把值當引數傳進去。把 `ssh -t "$target" "$remote"` 改為 `ssh -t "$target" "dsi_port='$PI_DSI_PORT'; $remote"`（值已驗證只會是空、`dsi0`、`dsi1`）。

Before：
```bash
echo "==> [8/9] Enabling the DSI display overlay"
# 7 吋 800×480 DSI 螢幕接在 DSI0 時需要這行（M0 實機確認）；已有就不重複加
cfg=/boot/firmware/config.txt
grep -qxF "dtoverlay=vc4-kms-dsi-7inch,dsi0" "$cfg" || echo "dtoverlay=vc4-kms-dsi-7inch,dsi0" | sudo tee -a "$cfg" >/dev/null
```
After：
```bash
echo "==> [8/9] DSI display overlay"
# 預設不動 config.txt：官方 7 吋螢幕由 display_auto_detect 偵測（3A+ 接 DSI1：背光節點 10-0045）。
# CM4 的 DSI0 偵測不到，要以 PI_DSI_PORT=dsi0 明確加上；已有就不重複加。
cfg=/boot/firmware/config.txt
if [ -n "$dsi_port" ]; then
  line="dtoverlay=vc4-kms-dsi-7inch,$dsi_port"
  grep -qxF "$line" "$cfg" || echo "$line" | sudo tee -a "$cfg" >/dev/null
else
  echo "    PI_DSI_PORT not set: leaving $cfg alone (display_auto_detect)"
  grep -n "vc4-kms-dsi-7inch" "$cfg" || true   # 舊版腳本寫過的行會讓假的背光節點出現，請自行檢查
fi
```

- [ ] **Step 4: 驗證語法**

Run: `bash -n riserbot-backend/scripts/setup-pi.sh`
Expected: 沒有輸出。

再用 `PI_DSI_PORT=bad scripts/setup-pi.sh` 確認會在 ssh 之前就報錯結束（不需要 Pi）。

### Task 3: 文件同步（同一個變更）

- [ ] **Step 1: `plan.md`**：第 40 行（螢幕：接在 DSI0…加 `dsi0`）改為：官方 7 吋螢幕預設由 `display_auto_detect` 偵測；CM4 接 DSI0 時才需 `dtoverlay=vc4-kms-dsi-7inch,dsi0`（`setup-pi.sh` 的 `PI_DSI_PORT=dsi0`）。第 346 行的「需 `dsi0`」同樣改為 CM4 限定，並註明 3A+ 的背光節點是 `10-0045`。
- [ ] **Step 2: `frontend-plan.md` 第 108 行**：同上，把「需 `dsi0`」限定為 CM4。
- [ ] **Step 3: `riserbot-backend/README.md`／`README.zh-TW.md`**：在 Pi 設定段落補一行 `PI_DSI_PORT`（預設空；CM4 設 `dsi0`）。
- [ ] **Step 4: `history.md` 加一列**（日期 2026-12-16）。內容：
  - 現象與根因（見上表）；
  - 修改：`PI_DSI_PORT`；
  - 驗證欄：Task 1 的 3A+ 手動結果（Pi 3A+ 實機）。
  - **未驗證**：重新跑 `setup-pi.sh` 全流程於全新 3A+；CM4 設 `PI_DSI_PORT=dsi0` 後仍正常；`display_auto_detect` 在 CM4 DSI0 上確實偵測不到（目前只是文件推斷）；第 9 步 udev 規則（群組與 `g+w` 已在 3A+ 上看到正確，但這是規則生效的證據，不是 `riserbotd` 寫入成功的證據）。

### Task 4: 實機驗證（貢獻者做）

- [ ] **Step 1:** 在 3A+ 上跑 `PI_HOST=... PI_USER=... scripts/deploy.sh --run`，確認 `riserbotd` log 為 `backlight: /sys/class/backlight/10-0045 (max ...)`，沒有 `cannot write`。
- [ ] **Step 2:** 在設定頁拖動亮度滑桿，確認螢幕亮度真的改變（下限 30% 的行為與 CM4 相同）。
- [ ] **Step 3:** 結果填回 history.md 該列的驗證欄，標明「Pi 3A+ 實機」。

### Commit

- 後端 repo：`setup: leave the DSI overlay to auto-detect unless PI_DSI_PORT is set`
- docs repo（plan.md、frontend-plan.md、history.md、本檔）：`docs: DSI overlay is per board; record the 3A+ backlight finding`

兩個 repo 各一個 commit；`frontend-plan.md` 目前在 `riserbot` repo 有未提交的其他修改，提交時只加入本次的行。
