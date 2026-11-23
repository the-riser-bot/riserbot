# AGENTS.md

RiserBot: a Raspberry Pi CM4 monitor-riser desktop assistant. Pi side is Qt 6 QML (MVVM) + a C/Mongoose backend; desktop side is C++ / Qt 6 (same toolchain as the Pi UI); protocol is WebSocket + JSON.
These rules apply to every contributor, human or AI.

## Read first

- Overview: [README.md](README.md)
- Architecture and specs: [docs/plan.md](docs/plan.md) §2–6
- Pi UI plan: [docs/ui-plan.md](docs/ui-plan.md)
- Decisions and current status: [docs/history.md](docs/history.md)

## Workflow

1. **Understand before implementing.** Read the relevant parts of plan.md; after analysis, give the options for *how* to implement it plus a recommendation.
2. **State the impact.** Check history.md and say which existing parts will change and which features may be affected.
3. **Small changes** (layout tweaks, text, buttons): reuse existing components; don't add a parallel implementation.
4. **Large changes** (new features, protocol, hardware interfaces): update plan.md or the schema first, then implement; UI follows MVVM.
5. **Self-review after implementing:** anything redundant? Does it follow the rules below? Can it be simpler?
6. **Stop on problems.** Report what happened and offer two choices: continue (list the ways and let the contributor pick) or stop for now (commit progress and record the problem).

## Where to change things

- Protocol: only edit schemas in `02_Software_Riserbot/shared/contracts/`; UI, backend and desktop implement from them.
- State is sent as codes; text is translated in QML with `qsTr()`. Update `i18n/riserbot_zh_TW.ts` (and English) with every new string.
- Verify the Pi UI on PC with the mock backend: `device/ui/scripts/dev.ps1`, screenshots via `shot.ps1`.
- Settings and secrets live in `/etc/riserbot/config.json` on the Pi; never put them in code or commits.

## Ground rules

- Current contracts are [plan.md](docs/plan.md) and `shared/contracts/`; history.md is a record, not requirements.
- List settings that are "stored but not yet effective" and anything not verified on real hardware; don't call them done.
- A commit title is not proof of verification; record results in history.md with the environment (PC mock / Pi hardware).
- Check licences before adding libraries, fonts or assets.
- When behaviour changes, update the matching doc in the same change.
- One commit per finished item when a request has several items.
- Docs go in `docs/`; the repo root keeps only README, AGENTS and the numbered folders.
