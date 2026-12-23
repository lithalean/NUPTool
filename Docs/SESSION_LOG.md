# Session Log

Newest first.

## 2026-12-23 — MetalUI only, no SwiftUI

**Goal (user):** the whole app in MetalUI; no SwiftUI.

**Done:**
- `NUPToolApp` is now the `@main` AppKit app delegate. It builds the menu bar (App, File › Open Game Folder… ⌘O, Edit, View › pages ⌘1–3, Window) and one dark, resizable window (min 760 × 520, frame remembered) whose content is a `NUPHostView`.
- `App/AppScreen.swift` replaces `ContentView`: a MetalUI sidebar (sections, selection, a spinner while a job runs, the missing-requirements count on Setup) and the selected page (`NUPPage`). It owns the one `NXNInteraction` / `NXNModalPresenter`. A game folder dropped on another page switches to Switch → NUP.
- Pages: `NupScreen` (from `NupView`, now with Copy Log), `SetupScreen` (requirements as status rows with Install, Check Again, the install log with Copy / Hide, Locations; a dropped prod.keys is used), `X360Screen` (notice and titles).
- `LogPanel` (shared log box) and a `.status` row in `NUPList`. `MetalUIScreen` (the SwiftUI bridge) and every SwiftUI file are gone.
- Builds without warnings. Launched: the window opens (no console errors). All three pages rendered offscreen and checked.

**Next:** the user runs a real job to check progress and log, and an Install in Setup to check its log.

## 2026-12-23 — keys/ folder required; Switch → NUP on MetalUI

**Goal (user):** the project's `keys/` folder holds the prod.keys NSPs need; build the UI with NXNative's MetalUI views.

**Done:**
- Keys:
  - `Preferences.detectedKeys()` looks in `<project>/keys/prod.keys` first, then `~/.switch/prod.keys`. A saved path that is gone is looked for again at launch, in the Toolchain check, and before a scan or a job (`NupJob.ensureKeys`).
  - prod.keys is required: the check, the scan and Create NUP refuse without a readable one, with a message naming the keys folder.
  - `title.keys` isn't used: nx_extract takes title keys from the tickets inside each NSP.
- MetalUI:
  - `Views/MetalUI/`: `NXNWidgets.swift` copied unchanged from NXNative; `NUPList` from `NXNSettingsList` (launcher settings and Apple TV out; path, file and notice rows in); `NUPHostView` from `NXNMacHostView`, with `MetalUIPage` / `MetalUIScreen` to show a page in the SwiftUI window.
  - Switch → NUP (`NupView` → `NupScreen`) redrawn with them: the same rows, summary, progress, log (wrapped, only visible lines drawn, follows the newest) and Create / Cancel / Show in Finder. New: drop a game folder, a game file (opens its folder) or a prod.keys on the page; a red notice when prod.keys is missing.
  - The SwiftUI `LogView` was removed (unused).
- Checked by rendering the page offscreen (empty, and with three broken files): layout, errors, roles, ✕ buttons. A real job (progress + log) is not checked yet.

**Next:**
1. The user makes a NUP of a real game to check the progress and log while a job runs.
2. Setup and Xbox 360 pages on MetalUI, if wanted.

## 2026-12-23 — MetalUI added

**Goal (user):** NUPTool is a macOS-only app for now, using MetalUI for more control over the UI than SwiftUI allows.

**Done:**
- The existing `NUPTool` target is already macOS-only (`SDKROOT` / `SUPPORTED_PLATFORMS` = `macosx`), so no new target was made.
- `project.xcproj`: a local package `../MetalUI` (same as NXNative), with the `MetalUI` product in the `NUPTool` target's Frameworks phase.
- The project builds with MetalUI as a dependency. No source imports it yet.
- Docs: NUPTOOL (layout, architecture), MasterIndex (Packages).

**Next:** move screens or parts of them onto MetalUI where SwiftUI isn't enough.

## 2026-12-23 — NUPTool split out of NXNative

**Goal (user):** NXNative's "Step 1 · Create NUP" becomes its own app, NUPTool.
- Its primary function is Switch `.nsp` / `.xci` → `.nup`, joining the base, newest update and DLC as before.
- An experimental Xbox 360 → `.nup` function, for a set of approved, tested titles only.
- NXNative is then stripped back to `.nup` → playable Apple apps. The user does that via git after NUPTool is tested.

**Done:**
- The project (`NUPTool.xcodeproj/project.xcproj`):
  - one macOS app target `NUPTool`, `com.sledgerang.NUPTool`, team FP8G6F5Q64;
  - macOS 27.2, sandbox off, hardened runtime on, MainActor default isolation, Swift 5 mode;
  - no packages; project-level settings copied from NXNative.
- Step 1 code copied without behaviour changes: `NupJob`, `NupView`, `Shell`, `FilePicker`, `LogView`, plus `LogLine` (out of `BuildJob`).
- `Preferences` and `Toolchain` reduced to nx_extract, prod.keys, Python 3.10+, and nup + zstandard.
- `Tools/nup` copied (no `__pycache__`), and `Tools/nx_extract_bin/nx_extract` copied from NXNativeCore. It's a universal binary using only system frameworks, so NUPTool doesn't depend on NXNativeCore.
- NupView: "Next: Build App / IPA" removed; **Show in Finder** is the end of the flow.
- Experimental Xbox 360 page with USF4, FNV and DAI listed as testing / in progress.
- Docs: NUPTOOL, SWITCH_TO_NUP, NUP_FORMAT, SETUP, X360, PITFALLS, this log; `MasterIndex.md`; `.gitignore` blocking keys.
- Swift sources type-check cleanly (`swiftc -typecheck`, macOS 27.2 SDK).
- NXNative's files were not changed.

**Next:**
1. The user builds and runs NUPTool, makes a NUP of a known game (BOTW: base + update + DLC), and compares it (`nup info` / `verify`) with an NXNative-made one, then builds it in NXNative.
2. If it's OK, the user strips Step 1 from NXNative via git.
3. Later:
   - bundle `Tools/` into the `.app`;
   - the Xbox 360 flow for the first approved title.
