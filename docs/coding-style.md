# Coding Style

本文件是 RiserBot 的程式碼風格，由 [AGENTS.md](../AGENTS.md) 引用，規則以此檔為準。

Based on the Google C++ Style Guide ([zh-TW translation](https://github.com/SLMT/google-cpp-style-guide-zh-tw)), simplified. The translation has not yet covered the comments and formatting chapters, so those rules are this project's own. Applies to the C backend and the C++ (Slint) code; `.slint` files follow the existing files.

**File layout**

- C: `name.h` + `name.c`; C++: `Name.h` + `Name.cpp`. One module (C) or one class (C++) per pair; the `.cpp` includes its own `.h` first.
- File names: C files `snake_case`; C++ files `PascalCase` = the class name (matches the existing `src/` in `riserbot-frontend`).
- `.h` holds only what other files need: types, declarations, a comment on each public function. Everything else is `static` in the `.c`/`.cpp`. No function bodies or variable definitions in a `.h` (except trivial inline / templates).
- Every `.h` has a guard `RISERBOT_<DIR>_<FILE>_H_`, e.g. `RISERBOT_BACKEND_CONFIG_H_`, closed with `#endif  // RISERBOT_BACKEND_CONFIG_H_` (replaces `#pragma once`).
- Include order, a blank line between groups, alphabetical inside a group: own `.h` → C system (`<stdio.h>`) → C++ standard library (`<string>`) → third-party (`"mongoose.h"`, `<slint.h>`) → project `.h`. No `..` in paths.
- Do not forward-declare when including the header is enough.
- Existing files that still use `#pragma once` or other old habits in `riserbot-frontend` are converted when they are next touched, not in a bulk change.

**Naming**

| What | C | C++ |
|---|---|---|
| Functions | `module_verb_noun()`, prefix = module (`config_set`, `pm_tick`) | `camelCase()` |
| Types | `snake_case` (`pm_state`, `pomodoro`) | `PascalCase` |
| Variables | `snake_case` | `camelCase`; members `m_name` |
| Globals / file statics | `g_name` | avoid; if needed `g_name` |
| Constants, enum values, macros | `UPPER_CASE` (enum values with module prefix: `PM_IDLE`) | `kPascalCase` for constants, enum values `PascalCase` |

**Formatting**

- 4 spaces, no tabs; lines up to 120 columns (a long string literal may exceed it); braces on the same line (`if (x) {`); a one-statement `if` may omit braces only when it fits one line.
- Pointer `*` binds to the name: `char *p`.

**Comments** (written in Traditional Chinese; identifiers stay English)

- Every `.c`/`.cpp` starts with a **file header**: what the file does in one or two sentences, then a **flowchart** (ASCII, boxes and arrows, no more than about 25 lines) of its main flow, so a non-programmer can follow it. The `.h` header says what a caller can do with the module.
- Every function in a `.h` has a comment: what it does, when it returns false/0, who owns the memory. A `static` function gets one line unless the reason is not obvious.
- Comment the *why* (the rule, the trap), not the *what* the code already says. Mark open items `TODO(name): ...`.
- Changing behaviour means updating the file-header flowchart in the same change.
