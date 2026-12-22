<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="logo/riserbot-logo-dark.svg">
    <img src="logo/riserbot-logo.svg" alt="RiserBot logo" width="320">
  </picture>
</p>

# RiserBot

[English](README.md) | 繁體中文

以 Raspberry Pi CM4 為核心的螢幕增高架型桌面助手。
這個 repo 是專案入口：放圖片與入口連結，文件在 [riserbot-doc](https://the-riser-bot.github.io/riserbot-doc/zh_TW/)。程式、硬體和機構設計放在[各自的 repo](#repo-清單)。詳細規劃見[文件網站](https://the-riser-bot.github.io/riserbot-doc/zh_TW/)。

## 功能（v1）
- **天氣顯示**：Open-Meteo，提供目前天氣與 6 天預報
- **電腦控制**：PCIe 轉接卡開機（規劃中）；關機、音量、亮度、快捷鍵透過 CatToolbox 執行
- **日曆通知**：PC 上的 CatToolbox 抓取 Google Calendar 與 Outlook 行程後推給 Pi
- **番茄鐘**：專注、休息循環
- **電腦狀態資訊**：CPU/GPU/RAM/磁碟/網路
- **語言設定**：繁體中文 / English，在 Pi 上即時切換
- **擴充模組管理**：USB 2.0 熱插拔、識別、DFU 更新（STM32C071）
- **快速啟動**：在 Pi 上點一下，開啟 PC 上的應用程式
- **Wi-Fi 設定**：直接在 Pi 的觸控螢幕上掃描與連接

### 暫緩
- AI 語音助理（類似絕區零的 Fairy）
- 藍牙喇叭
- 擴充模組硬體本體

## 系統架構
```mermaid
flowchart LR
    subgraph PI["RiserBot（Raspberry Pi OS Lite）"]
        UI["riserbot-frontend<br/>C++17 + Slint（MVVM）"] <-->|"Unix socket + NDJSON"| BE["riserbotd<br/>C + Mongoose"]
    end
    DESK["CatToolbox<br/>（Windows）"] <-->|"WebSocket /ws/agent"| BE
    BE -.->|"PCIe 開機（規劃中）"| DESK
    BE --> CLOUD["Open-Meteo"]
    BE <-->|"USB 2.0"| MOD["STM32 擴充模組"]
```

## 技術選型
| 部分 | 技術 |
|---|---|
| Pi 前端 | C++17 + [Slint](https://slint.dev) 1.18（MVVM）：`.slint` View + C++ ViewModel，linuxkms |
| 螢幕 | 800×480 螢幕，UI 以 800×480 設計，其他尺寸等比例縮放 |
| Pi 後端 | C + [Mongoose](https://github.com/cesanta/mongoose) + mbedTLS（HTTP、WebSocket、HTTPS client、UDP） |
| PC 端 | [CatToolbox](https://github.com/minexo79/CatToolbox)（Windows，獨立專案，不在這些 repo 內） |
| 模組韌體 | C/C++，STM32C071 |
| 協定 | UI ↔ riserbotd：Unix socket + NDJSON；CatToolbox ↔ riserbotd：WebSocket + JSON（[riserbot-contracts](https://github.com/the-riser-bot/riserbot-contracts)） |

## Repo 清單
| Repo | 內容 |
|---|---|
| [riserbot](https://github.com/the-riser-bot/riserbot) | 本 repo：規劃、UI 規劃、coding style、開發歷程、logo 與圖片 |
| [riserbot-frontend](https://github.com/the-riser-bot/riserbot-frontend) | Pi UI：Slint View + C++ ViewModel |
| [riserbot-backend](https://github.com/the-riser-bot/riserbot-backend) | riserbotd、udev 與 polkit 規則 |
| [riserbot-contracts](https://github.com/the-riser-bot/riserbot-contracts) | 協定的 JSON schema，三個程式 repo 共用 |
| [riserbot-ui-common](https://github.com/the-riser-bot/riserbot-ui-common) | Pi UI 使用的配色、圖示和字型 |
| [riserbot-hardware](https://github.com/the-riser-bot/riserbot-hardware) | 載板、Hub、電源、pogo 介面、BOM |
| [riserbot-mechanical](https://github.com/the-riser-bot/riserbot-mechanical) | 機構設計（MD：3D 模型／ME：工程圖、材料） |

程式 repo（frontend、backend）用到 git submodule，clone 時要加 `--recursive`：
```bash
git clone --recursive https://github.com/the-riser-bot/riserbot-frontend.git
```
已經 clone 但沒加的話，執行 `git submodule update --init`。

## 圖片
- [`logo/`](logo/)：RiserBot logo
- [`renders/`](renders/)：產品渲染圖
- [`photos/`](photos/)：實機照片
- [`diagrams/`](diagrams/)：系統架構圖、接線圖
- [`scripts/`](scripts/)：開發環境安裝、啟動與停止腳本

## 開發環境
以下腳本在你開發用的 Pi（Raspberry Pi OS Lite 64-bit，trixie）上直接執行，不透過 ssh。

```bash
./scripts/setup-dev.sh   # 安裝套件、建立群組與目錄、clone 並建置前後端
./scripts/start-pi.sh    # 先啟動 riserbotd，再啟動 riserbot-frontend（都在背景）
./scripts/stop-pi.sh     # 停止兩者
```
`riserbot-frontend` 與 `riserbot-backend` 預設 clone 在本 repo 旁邊（用 `RISERBOT_WORKSPACE` 改）。log 與 pid 檔在 `~/.local/state/riserbot`。PC 端是 [CatToolbox](https://github.com/minexo79/CatToolbox)，它的安裝見自己的 repo。

## 執行環境
- 官方 Raspberry Pi OS Lite 64-bit（trixie，不需要桌面環境）；開發環境用 [`scripts/setup-dev.sh`](scripts/setup-dev.sh) 設定。正式映像與 OTA 之後由 [rpiota](https://github.com/minexo79/rpiota) 整合
- 套件：Slint C++ SDK 1.18（linuxkms + libinput）、`fonts-noto-cjk`、`avahi-daemon`；不需要 Wayland compositor
- PC 端：[CatToolbox](https://github.com/minexo79/CatToolbox)，Windows 10/11

## 開發進度
| 功能 | 狀態 |
|---|---|
| 番茄鐘、Wi-Fi 設定、語言切換 | 可用 |
| 電腦控制、電腦狀態、快速啟動 | 已實作（Windows 上的 CatToolbox），完整的實機聯調還沒做完 |
| 天氣、日曆 | riserbotd 已實作，PC 上驗證過；Pi 實機未驗證 |
| 擴充模組 | 只有畫面（假資料），後端未做 |
| PCIe 開機 | 未做 |

里程碑與目前狀況見[文件網站](https://the-riser-bot.github.io/riserbot-doc/zh_TW/)。
