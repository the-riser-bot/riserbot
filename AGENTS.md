# AGENTS.md

RiserBot: a Raspberry Pi CM4 monitor-riser desktop assistant. Pi side is C++17 + Slint (MVVM) + a C/Mongoose backend; the PC client is [CatToolbox](https://github.com/minexo79/CatToolbox) (Windows, separate project, not part of these repositories); protocol is WebSocket + JSON.
These rules apply to every contributor, human or AI, in every `riserbot-*` repository.

This repository (`riserbot`) holds the plan and the rules; the code lives in the other repositories listed in [README.md](README.md#repositories).

## Read first

- Overview: [README.md](README.md)
- Architecture and specs: [Architecture](https://the-riser-bot.github.io/riserbot-doc/dev/architecture/) §2–6
- Pi UI plan: [Frontend](https://the-riser-bot.github.io/riserbot-doc/dev/frontend/)
- Coding style: [coding style](https://the-riser-bot.github.io/riserbot-doc/contribute/coding-style/)
- Decisions and current status: [Changelog](https://the-riser-bot.github.io/riserbot-doc/changelog/)

## Workflow

1. **Understand before implementing.** Read the relevant parts of the [architecture docs](https://the-riser-bot.github.io/riserbot-doc/dev/architecture/); after analysis, give the options for *how* to implement it plus a recommendation.
2. **State the impact.** Check the [changelog](https://the-riser-bot.github.io/riserbot-doc/changelog/) and say which existing parts will change and which features may be affected.
3. **Triage who does it.** The project is also for the contributor to learn, so for every item decide the owner and say so before touching files:
   - **Simple** (about one file and a few lines: reorder a list, swap a constant, change a gesture direction or a string; no new behaviour, protocol or hardware): do **not** edit. Give the contributor the file and location, a before/after snippet, how to check it (`scripts/dev.sh`, `scripts/shot.sh`) and which doc line to update. Review it when they ask.
   - **Hard** (several files, new behaviour, platform-specific causes, protocol, hardware): the agent assesses impact, gives options and a recommendation, then implements most of it.
   - **Hand back the remainder.** Of a hard item, leave one small, self-contained piece (a new string and its translation, a doc entry, a small component, a check on real hardware) to the contributor, with the same how-to as a simple item.
   - If the contributor says "just do it" for an item, the agent does it.
4. **Small changes** (layout tweaks, text, buttons): reuse existing components; don't add a parallel implementation.
5. **Large changes** (new features, protocol, hardware interfaces): update the docs (riserbot-doc) or the schema first, then implement; UI follows MVVM.
6. **Self-review after implementing:** anything redundant? Does it follow the rules below? Can it be simpler?
7. **Stop on problems.** Report what happened and offer two choices: continue (list the ways and let the contributor pick) or stop for now (commit progress and record the problem).

## Where to change things

- Protocol: only edit schemas in [riserbot-contracts](https://github.com/the-riser-bot/riserbot-contracts); UI and backend implement from them, each through its `external/contracts` submodule (update the submodule after changing a schema).
- Colours, icons and fonts used by the Pi UI: [riserbot-ui-common](https://github.com/the-riser-bot/riserbot-ui-common) (`external/ui-common` submodule).
- State is sent as codes; text is translated in Slint with `@tr()`. Update `i18n/riserbot_zh_TW.ts` (and run `scripts/gen-i18n.js`) in `riserbot-frontend` with every new string.
- Development environment: `scripts/setup-dev.sh` installs and builds frontend and backend on the Pi; `scripts/start-pi.sh` and `scripts/stop-pi.sh` start and stop them. They live in this repository's `scripts/`; keep their file-header flowchart and English `==> [n/N]` progress output when you change them.
- Verify the Pi UI on PC with the mock backend: `scripts/dev.sh` in `riserbot-frontend`, screenshots via `scripts/shot.sh`.
- Settings and secrets live in `/etc/riserbot/config.json` on the Pi; never put them in code or commits.

## Coding style

Follow [coding style](https://the-riser-bot.github.io/riserbot-doc/contribute/coding-style/): file layout (`.h`/`.cpp`), naming, formatting, and comments (every source file starts with a flowchart). Update that file, not this one, when a rule changes.

## Ground rules

- Current contracts are [plan](https://the-riser-bot.github.io/riserbot-doc/dev/architecture/) and [riserbot-contracts](https://github.com/the-riser-bot/riserbot-contracts); the changelog is a record, not requirements.
- List settings that are "stored but not yet effective" and anything not verified on real hardware; don't call them done.
- A commit title is not proof of verification; record results in the commit or PR with the environment (PC mock / Pi hardware).
- Check licences before adding libraries, fonts or assets.
- When behaviour changes, update the matching doc in the same change.
- One commit per finished item when a request has several items.
- Project-wide docs go in [riserbot-doc](https://github.com/the-riser-bot/riserbot-doc); this repo root keeps only README, AGENTS, `scripts/` and the image folders (`logo/`, `renders/`, `photos/`, `diagrams/`).
