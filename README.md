<p align="center">
  <img src="00_Image/logo/riserbot-logo.svg" alt="RiserBot logo" width="320">
</p>

# RiserBot

[English](README.md) | [繁體中文](README.zh-TW.md)

A monitor-riser desktop assistant built around a Raspberry Pi CM4.
Directory layout follows [binbot](https://github.com/deng-weihong/binbot); see [plan.md](docs/plan.md) for the full plan.

## Features (v1)
- **Weather**: OpenWeather, current conditions and 5-day forecast
- **PC control**: Wake-on-LAN power-on; shutdown, volume, brightness and hotkeys run through the desktop agent
- **Calendar alerts**: the Pi talks directly to Google Calendar API (OAuth 2.0 web app) and Microsoft Graph (device code flow)
- **Pomodoro**: focus/break cycles and statistics
- **PC status**: CPU/GPU/RAM/disk/network
- **Language**: Traditional Chinese / English, switched live on both Pi and desktop
- **Expansion modules**: USB 2.0 hot-plug, identification, DFU update (STM32C071)

### Deferred
- AI voice assistant (like Fairy from Zenless Zone Zero)
- Bluetooth speaker
- Expansion module hardware itself

## Architecture
```mermaid
flowchart LR
    subgraph PI["RiserBot (Raspberry Pi OS Lite)"]
        UI["riserbot-frontend<br/>Qt 6 QML (MVVM)"] <-->|"WebSocket"| BE["riserbotd<br/>C + Mongoose"]
    end
    DESK["RiserBot.Desktop<br/>C++ / Qt 6 (Win/Linux/macOS)"] <-->|"WebSocket /ws/agent"| BE
    BE -->|"WoL"| DESK
    BE --> CLOUD["OpenWeather<br/>Google / MS Graph"]
    BE <-->|"USB 2.0"| MOD["STM32 expansion module"]
```

## Tech stack
| Part | Technology |
|---|---|
| Pi frontend | Qt 6 Quick: QML views + C++ ViewModels (MVVM), eglfs |
| Display | An 800×480 panel; the UI is designed at 800×480 and scales proportionally to other sizes |
| Pi backend | C + [Mongoose](https://github.com/cesanta/mongoose) + mbedTLS (HTTP, WebSocket, HTTPS client, UDP) |
| Desktop agent | C++ / Qt 6 Quick (same toolchain as the Pi UI), CMake, cross-platform tray app |
| Module firmware | C/C++, STM32C071 |
| Protocol | WebSocket + JSON (`02_Software_Riserbot/shared/contracts/`) |

## Directories
| Directory | Contents |
|---|---|
| `00_Image/` | Renders, photos, diagrams |
| `01_3D_MD_ME_Riserbot/` | Mechanical design (MD: 3D models / ME: drawings, materials) |
| `02_Software_Riserbot/` | `device/` (backend, ui, system), `desktop/`, `shared/`, `modules/` |
| `03_Hardware_Riserbot/` | Carrier board, hub, power, pogo interface, BOM |
| `docs/` | Plan, UI plan, history |

## Runtime
- Official Raspberry Pi OS Lite 64-bit (trixie, no desktop environment); set up the development environment with [`setup-pi.sh`](02_Software_Riserbot/README.md#pi-development-environment). The production image and OTA will be integrated through [rpiota](https://github.com/minexo79/rpiota)
- Packages: Qt 6 (qtbase, qtdeclarative), `avahi-daemon`; no Wayland compositor needed
- Desktop agent: Qt 6 (C++), Windows 10/11 first

## Progress
See milestones M0–M8 in [plan.md](docs/plan.md) §6 and current status in [history.md](docs/history.md).
