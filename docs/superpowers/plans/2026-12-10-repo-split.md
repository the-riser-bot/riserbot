# Repo Split Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** 把 RiserBot 拆成 8 個 `riserbot-*` repo 並推到 `the-riser-bot` org。

**Architecture:** 每個 repo 從原 repo 的本機 clone 用 `git filter-branch --index-filter` 篩出並搬移路徑，保留歷史。contracts 與 ui-common 以相對網址的 submodule 掛在 `external/`。

**Tech Stack:** Git、CMake、Qt 6.8.3 MinGW。

**Spec:** [../specs/2026-12-10-repo-split-design.md](../specs/2026-12-10-repo-split-design.md)

## Global Constraints

- 目的地 `E:\SkyeOthers\riserbot-*`；分支 `master`。
- 不改功能、協定內容、UI 外觀。
- 原 repo 不做任何 commit、改寫或刪除。
- GitHub repo 一律 private。

## Review Focus

- 全新 `git clone --recursive`（不是工作目錄）能編譯：漏 commit 的檔案在這裡才會現形。
- 忘了 `--recursive` 的貢獻者：CMake 要用一句話說明缺 submodule，而不是一串找不到檔案。
- QML 的 `import "Palette.js"`／`"IconGlyphs.js"` 在執行時解析得到（編譯過不代表畫面正常）。
- `*.sh` 在新 repo 仍是 LF 且保有可執行權限。
- 歷史裡沒有帶到其他部分的檔案。

---

### Task 1: 拆出 8 個 repo（保留歷史）

**Produces:** 8 個資料夾，各自 `git log` 非空，根目錄配置如 spec 的「Repo 清單」。

- [ ] 對每個 repo：`git clone --no-local --single-branch -b master`，filter-branch 篩路徑並 `--prune-empty`，移除 origin 與 `refs/original`。
- [ ] `.claude/skills` 依 spec 分配（用路徑篩選一併帶過）。
- [ ] 驗證：`git ls-files` 只含該部分；`git ls-files -s '*.sh'` 模式仍是 `100755`（原本是的話）。

### Task 2: submodule、路徑、文件

**Consumes:** Task 1 的 repo。
**Produces:** `external/contracts`、`external/ui-common`；ui-common 根目錄配置 `src/Singleton.h`、`qml/Palette.js`、`qml/IconGlyphs.js`、`fonts/`、`fonts/licenses/`、`scripts/`。

- [ ] ui-common：整理成上述配置；`gen_palette.py` 輸出 `qml/Palette.js`，`gen_icons.py` 輸出 `qml/IconGlyphs.js`。
- [ ] frontend：刪掉已移到 ui-common 的檔案，加 submodule；`CMakeLists.txt` 用 `QT_RESOURCE_ALIAS` 對到 `qml/theme/Palette.js`、`qml/components/IconGlyphs.js`；缺 submodule 時 `message(FATAL_ERROR "... git submodule update --init")`。檢查 `scripts/*.sh` 的 qmllint／qmltestrunner 是否直接讀這兩個檔。
- [ ] desktop：加 submodule，`../device/frontend` 全部改為 `external/ui-common`；同樣的 FATAL_ERROR。
- [ ] backend：加 contracts submodule；修 `setup-debug.sh` 的 root、`launch.json.example` 路徑、`setup-pi.sh` 提示。
- [ ] 每個 repo：`README.md`、`README.zh-TW.md`、`.gitignore`、`.gitattributes`（`*.sh text eol=lf`）；三個程式 repo 加 `AGENTS.md`。
- [ ] docs repo：更新 `README*.md`、`AGENTS.md` 的連結與路徑；放入本 spec 與 plan。
- [ ] 每個 repo commit。

### Task 3: 驗證

- [ ] 把 repo `git clone --recursive` 到 scratchpad。
- [ ] desktop：`.\scripts\dev.ps1 -Test -NoRun` → ctest 全過。
- [ ] frontend：CMake `-DRISERBOT_BUILD_TESTS=ON`、build、ctest；mock 後端截圖確認字型、圖示、配色。
- [ ] frontend、desktop：不帶 `--recursive` 的 clone 設定時出現 FATAL_ERROR 訊息。
- [ ] backend：本機沒有 WSL，列為未驗證；`bash -n` 檢查所有腳本。
- [ ] `git grep -nE '02_Software_Riserbot|\.\./device/'`：除 `docs/` 歷史文件外無結果。

### Task 4: 推送

- [ ] 在 `the-riser-bot` 建立 8 個 private、空的 repo。
- [ ] 各 repo `git remote add origin https://github.com/the-riser-bot/<name>.git`，先推 contracts、ui-common，再推其他。
- [ ] 驗證：`git ls-remote origin master` 等於本機 `HEAD`；從 GitHub `clone --recursive` desktop 成功。
