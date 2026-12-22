<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="logo/riserbot-logo-dark.svg">
    <img src="logo/riserbot-logo.svg" alt="RiserBot logo" width="320">
  </picture>
</p>

# RiserBot

[English](README.md) | [繁體中文](README.zh-TW.md)

A monitor-riser desktop assistant built around a Raspberry Pi CM4.
This repository is the entry point of the project: images and entry links; docs live in [riserbot-doc](https://the-riser-bot.github.io/riserbot-doc/). The code, hardware and mechanical design live in [their own repositories](#repositories). See the [documentation site](https://the-riser-bot.github.io/riserbot-doc/) for the full plan.

## Features (v1)
- **Weather**: Open-Meteo, current conditions and 6-day forecast
- **PC control**: power-on through a PCIe card (planned); shutdown, volume, brightness and hotkeys run through CatToolbox
- **Calendar alerts**: CatToolbox on the PC fetches Google Calendar and Outlook events and pushes them to the Pi
- **Pomodoro**: focus/break cycles
- **PC status**: CPU/GPU/RAM/disk/network
- **Language**: Traditional Chinese / English, switched live on the Pi
- **Expansion modules**: USB 2.0 hot-plug, identification, DFU update (STM32C071)
- **Quick launch**: tap on the Pi to open an app on the PC
- **Wi-Fi setup**: scan and connect from the Pi touch screen

### Deferred
- AI voice assistant (like Fairy from Zenless Zone Zero)
- Bluetooth speaker
- Expansion module hardware itself

## Architecture
```mermaid
flowchart LR
    subgraph PI["RiserBot (Raspberry Pi OS Lite)"]
        UI["riserbot-frontend<br/>C++17 + Slint (MVVM)"] <-->|"Unix socket + NDJSON"| BE["riserbotd<br/>C + Mongoose"]
    end
    DESK["CatToolbox<br/>(Windows)"] <-->|"WebSocket /ws/agent"| BE
    BE -.->|"PCIe power-on (planned)"| DESK
    BE --> CLOUD["Open-Meteo"]
    BE <-->|"USB 2.0"| MOD["STM32 expansion module"]
```

## Tech stack
| Part | Technology |
|---|---|
| Pi frontend | C++17 + [Slint](https://slint.dev) 1.18 (MVVM): `.slint` views + C++ ViewModels, linuxkms |
| Display | An 800×480 panel; the UI is designed at 800×480 and scales proportionally to other sizes |
| Pi backend | C + [Mongoose](https://github.com/cesanta/mongoose) + mbedTLS (HTTP, WebSocket, HTTPS client, UDP) |
| PC client | [CatToolbox](https://github.com/minexo79/CatToolbox) (Windows, separate project; it is not part of these repositories) |
| Module firmware | C/C++, STM32C071 |
| Protocol | UI ↔ riserbotd: Unix socket + NDJSON; CatToolbox ↔ riserbotd: WebSocket + JSON ([riserbot-contracts](https://github.com/the-riser-bot/riserbot-contracts)) |

## Repositories
| Repository | Contents |
|---|---|
| [riserbot](https://github.com/the-riser-bot/riserbot) | This repository: logo and images |
| [riserbot-frontend](https://github.com/the-riser-bot/riserbot-frontend) | Pi UI: Slint views + C++ ViewModels |
| [riserbot-backend](https://github.com/the-riser-bot/riserbot-backend) | riserbotd, udev and polkit rules |
| [riserbot-contracts](https://github.com/the-riser-bot/riserbot-contracts) | JSON schemas of the protocol, used by the two code repositories |
| [riserbot-ui-common](https://github.com/the-riser-bot/riserbot-ui-common) | Colours, icons and fonts used by the Pi UI |
| [riserbot-hardware](https://github.com/the-riser-bot/riserbot-hardware) | Carrier board, hub, power, pogo interface, BOM |
| [riserbot-mechanical](https://github.com/the-riser-bot/riserbot-mechanical) | Mechanical design (MD: 3D models / ME: drawings, materials) |

The code repositories (frontend, backend) use git submodules, so clone them with `--recursive`:
```bash
git clone --recursive https://github.com/the-riser-bot/riserbot-frontend.git
```
Already cloned without it? Run `git submodule update --init`.

## Images
- [`logo/`](logo/): the RiserBot logo
- [`renders/`](renders/): product renders
- [`photos/`](photos/): photos of the real device
- [`diagrams/`](diagrams/): system architecture diagrams, wiring diagrams
- [`scripts/`](scripts/): development environment setup, start and stop scripts

## Development environment
Run these on the Pi (Raspberry Pi OS Lite 64-bit, trixie) that you develop on; they work directly on that machine, not over ssh.

```bash
./scripts/setup-dev.sh   # install packages, create groups and directories, clone and build frontend and backend
./scripts/start-pi.sh    # start riserbotd, then riserbot-frontend (both in the background)
./scripts/stop-pi.sh     # stop them
```
By default `riserbot-frontend` and `riserbot-backend` are cloned next to this repository (change it with `RISERBOT_WORKSPACE`). Logs and pid files are in `~/.local/state/riserbot`. The PC client is [CatToolbox](https://github.com/minexo79/CatToolbox); its own setup is in its repository.

## Runtime
- Official Raspberry Pi OS Lite 64-bit (trixie, no desktop environment); set up the development environment with [`scripts/setup-dev.sh`](scripts/setup-dev.sh). The production image and OTA will be integrated through [rpiota](https://github.com/minexo79/rpiota)
- Packages: Slint C++ SDK 1.18 (linuxkms + libinput), `fonts-noto-cjk`, `avahi-daemon`; no Wayland compositor needed
- PC client: [CatToolbox](https://github.com/minexo79/CatToolbox), Windows 10/11

## Progress
| Feature | Status |
|---|---|
| Pomodoro, Wi-Fi setup, language switching | Working |
| PC control, PC status, quick launch | Implemented (CatToolbox on Windows); end-to-end testing on real hardware is not finished |
| Weather, calendar | Implemented in riserbotd, verified on PC; not verified on the Pi |
| Expansion modules | UI only (mock data), no backend yet |
| PCIe power-on | Not started |

See milestones M0–M9 in [plan](https://the-riser-bot.github.io/riserbot-doc/dev/architecture/) §6 and verification details in [changelog](https://the-riser-bot.github.io/riserbot-doc/changelog/).
