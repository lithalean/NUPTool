# NUPTool — Overview

NUPTool is a macOS app that turns game dumps into `.nup` containers (NX Package: one file holding a game's base, update and DLC).

It was split out of NXNative's "Step 1 · Create NUP" on 2026-12-23, so each app does one job:

| App | Job |
| --- | --- |
| **NUPTool** | Game files → `.nup` |
| **NXNative** | `.nup` → a playable Mac / iPad / iPhone / Apple TV app |

## Functions

| Function | Status | Details |
| --- | --- | --- |
| **Switch NSP / XCI → NUP**: base + newest update + DLC, joined into one file | Primary | [SWITCH_TO_NUP.md](SWITCH_TO_NUP.md) |
| **Xbox 360 disc → NUP** | Experimental. Approved, tested titles only; any other disc is refused | |
| Setup: requirements, Install buttons, locations | | [SETUP.md](SETUP.md) |

## Documents

| File | What |
| --- | --- |
| [NUPTOOL.md](NUPTOOL.md) | This overview: purpose, layout, rules |
| [SWITCH_TO_NUP.md](SWITCH_TO_NUP.md) | The primary pipeline, stage by stage: file selection, extraction, packing, errors |
| [NUP_FORMAT.md](NUP_FORMAT.md) | The container: dump layout, packages, meta records (NACP), the `nup` CLI |
| [SETUP.md](SETUP.md) | Requirements, how each is found and installed, troubleshooting |
| [PITFALLS.md](PITFALLS.md) | Mistakes already made once, and how to avoid them |
| [SESSION_LOG.md](SESSION_LOG.md) | Dated log of changes |

## Project layout

```
NUPTool/
├── NUPTool.xcodeproj         one macOS app target (com.sledgerang.NUPTool); package: MetalUI (local, ../MetalUI)
├── App/                      NUPToolApp (AppKit entry, window, menus), AppScreen (sidebar + pages), Assets
├── Model/                    NupJob, Preferences, Toolchain, Shell, LogLine
├── Views/                    NupScreen, X360Screen, SetupScreen (MetalUI pages), FilePicker
│   └── MetalUI/              NXNWidgets (from NXNative), NUPList, LogPanel, NUPHostView
├── keys/                     the player's prod.keys (git-ignored; title.keys isn't used)
├── Tools/
│   ├── nup/                  the nup packer (Python, MIT), put on PYTHONPATH
│   └── nx_extract_bin/       nx_extract (nxnative's NSP/XCI extractor, universal binary)
├── Docs/                     these documents
└── MasterIndex.md            every file, one line each
```

Architecture:
- The three models are `@Observable` classes made once in `NUPToolApp` and passed down through the environment.
- The default actor isolation is MainActor. Child processes run through `Shell.run` (to completion) or `Shell.stream` (line by line, so progress counters can be followed).
- No Combine, and no sandbox: the app starts `nx_extract` and Python, and reads and writes beside the game files.
- UI: **MetalUI only, no SwiftUI** (the user's own Metal-rendered UI package, shared with NXNative). An AppKit app: `NUPToolApp` is the `@main` app delegate; it builds the menu bar and one window whose whole content is a `NUPHostView` (NXNative's `NXNMacHostView`) drawing `AppScreen`.
  - `AppScreen` draws the sidebar and the selected page, and owns the one text-editing state (`NXNInteraction`) and modal layer (`NXNModalPresenter`) all pages share. Each page is an `NUPPage`: the widgets for the area beside the sidebar, and what a drop does.
  - Menus: File › Open Game Folder… (⌘O), View › the pages (⌘1–3), the usual App / Edit / Window items. The window is dark (`darkAqua`) and remembers its frame.
  - MUIHostView builds the scene inside `withObservationTracking`, so a change to `NupJob` / `Preferences` / `Toolchain` redraws the page by itself.
  - The look and controls are NXNative's: `NXNWidgets.swift` is copied unchanged (keep it in step); `NUPList` is NXNative's `NXNSettingsList` without the launcher settings, plus path, file and notice rows.

## Rules

- **prod.keys is required for NSP / XCI, and never bundled, copied or committed.** The player's own goes in the project's `keys/` folder (found automatically; `~/.switch/prod.keys` next, or one chosen in Setup), and the app only reads it where it is. `.gitignore` blocks `*.keys` and `keys/`.
- **Tools come with the project.** `Tools/nup` and `Tools/nx_extract_bin` are found relative to the checkout (`Preferences.projectURL`, from `#filePath`). So the app runs from a build of this checkout; the tools aren't copied into the `.app` yet.
- **No Docker, and no Horizon SDK** in or with the app.
- **Personal use.** NUPs made from the player's own dumps are for the player's own devices.

## Splitting from NXNative

NUPTool has its own copies of everything Step 1 used. NXNative's files were not changed by the split.

| NUPTool | From NXNative | Changes |
| --- | --- | --- |
| `Model/NupJob.swift` | `Model/NupJob.swift` | `BuildJob.LogLine` → `LogLine`; Application Support folder `NXNative/` → `NUPTool/`; nx_extract error text |
| `Views/NupScreen.swift` | `Views/NupView.swift` | "Next: Build App / IPA" removed (the `.nup` is the hand-off); title "Switch → NUP"; redrawn with MetalUI, drops accepted, Copy Log |
| `Model/Preferences.swift` | `Model/Preferences.swift` | Only Python, prod.keys and nx_extract; no core checkout, signing or output settings |
| `Model/Toolchain.swift` | `Model/Toolchain.swift` | Only nx_extract, prod.keys, Python 3.10+, nup + zstandard (no Xcode, Metal or Homebrew tools) |
| `Views/SetupScreen.swift` | `Views/SetupView.swift` | No Developer Account or provisioning sections; redrawn with MetalUI |
| `Model/Shell.swift`, `Views/FilePicker.swift` | same | Unchanged |
| `Model/LogLine.swift` | `BuildJob.LogLine`, `BuildJob.duration` | Moved into its own file (`LogView` was replaced by the MetalUI `LogPanel`) |
| `Views/MetalUI/NXNWidgets.swift` | `GameUI/Shared/NXNWidgets.swift` | Unchanged |
| `Views/MetalUI/NUPList.swift` | `GameUI/Shared/NXNSettingsList.swift` | Launcher settings and Apple TV left out; path, file and notice rows added |
| `Views/MetalUI/NUPHostView.swift` | `NXNMacHostView` in `GameUI/mac/NXNMacLauncher.swift` | Same input handling; `attach` connects it to `AppScreen` |
| `Tools/nup` | `Tools/nup` | Without `__pycache__` |
| `Tools/nx_extract_bin/nx_extract` | `NXNativeCore/nxnative/dm/tools/nx_extract_bin/nx_extract` | Byte-for-byte copy |

Once NUPTool's NUPs test OK in NXNative, the user removes Step 1 from NXNative via git:
- `NupJob`, `NupView` and the `.nup` sidebar case;
- the nup check in its `Toolchain`;
- `Tools/nup`, and `zstandard` from its pip list.

NXNative's Step 2 keeps reading `.nup` files as before.
