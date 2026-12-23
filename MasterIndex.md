# NUPTool — Master Index

NUPTool makes `.nup` containers. Its primary function is Switch NSP / XCI → NUP (base + newest update + DLC). Xbox 360 → NUP is experimental, for approved titles only. NXNative turns the `.nup` into a playable Apple app.

Start with [Docs/NUPTOOL.md](Docs/NUPTOOL.md).

## Project files

| File | What |
| --- | --- |
| `README.md` | Public introduction: what NUPTool does, requirements, building (clone beside MetalUI), usage |
| `LICENSE` | BSD 3-Clause |
| `THIRD_PARTY_NOTICES.md` | Bundled components and their licenses (nup: MIT, `Tools/nup/LICENSE`; nx_extract; MetalUI) |
| `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md` | How to contribute, conduct (Contributor Covenant 2.1), private security reports |
| `.github/` | Issue forms (bug, feature; blank issues off) and the pull request template |
| `.gitignore` | Keys (`keys/`, `*.keys`), `Developer/`, Xcode user state, Python caches, game files |
| `Developer/` (git-ignored) | The Experimental Development (Xbox 360) documents; see below |

## Experimental Development (Xbox 360)

Xbox 360 → NUP is experimental: each approved title is its own recompiled port, built outside this repository. Its real developer documents (the port recipe, the approval checklist, each port's bring-up notes and pitfalls) are **not in the public repository**. They live in the git-ignored **`Developer/`** folder of a local checkout:

| File | What |
| --- | --- |
| `Developer/X360.md` | Why only approved titles, the forwarder + NSO recipe, titles, approval checklist, planned app flow |
| `Developer/PITFALLS_X360.md` | Mistakes made once in the Xbox 360 ports, and how to avoid them |

Keep every Xbox 360 development document in `Developer/`, never in `Docs/`. A fresh clone has no `Developer/` folder; the public app code for this path is `Views/X360Screen.swift`.

## Docs

| File | What |
| --- | --- |
| `Docs/NUPTOOL.md` | Overview: the two apps' jobs, functions, layout, rules, what came from NXNative |
| `Docs/SWITCH_TO_NUP.md` | The primary pipeline stage by stage; file roles; output names; errors; checking a result |
| `Docs/NUP_FORMAT.md` | The container, the dump layout, meta records and the NACP wrapper, the `nup` CLI, updating the packer |
| `Docs/SETUP.md` | Requirements, locations, the child environment, a new Mac from nothing, troubleshooting, where files go |
| `Docs/PITFALLS.md` | Mistakes made once and how to avoid them |
| `Docs/SESSION_LOG.md` | Dated log, newest first |

## Source

| Path | What |
| --- | --- |
| `App/NUPToolApp.swift` | The `@main` AppKit app delegate: creates Preferences, Toolchain and NupJob, the menu bar and the window (a `NUPHostView` drawing `AppScreen`); first Toolchain check |
| `App/AppScreen.swift` | `NUPPage`, `SidebarItem`, and `AppScreen`: the sidebar (Switch → NUP, Xbox 360 → NUP (Experimental), Setup; busy spinner, missing count) and the selected page; drops |
| `App/Assets.xcassets` | App icon, accent colour |
| `Model/NupJob.swift` | Folder scan, `nx_extract --contents` parsing, roles (base / newest update / DLC), extraction stages, pack, cancel; the embedded `nup_pack_nacp.py` |
| `Model/Preferences.swift` | Python, prod.keys, nx_extract settings; `projectURL`, tool locations, Python candidates; child-process environment |
| `Model/Toolchain.swift` | Setup checks (nx_extract, prod.keys, Python 3.10+, nup + zstandard) and their Install commands |
| `Model/Shell.swift` | `Shell.run` (to completion), `Shell.stream` / `RunningProcess` (line by line), `Shell.quote` |
| `Model/LogLine.swift` | Log line kinds; `LogLine.duration` |
| `Views/NupScreen.swift` | The Switch → NUP page: folder, prod.keys (required), file rows and roles, name, save folder, keep files, progress, log, Create / Cancel / Show in Finder; drop a folder, game file or prod.keys on it |
| `Views/X360Screen.swift` | `X360Title` (known titles and their status) and the experimental page |
| `Views/SetupScreen.swift` | Requirements with Install buttons, install log (Copy, Hide), Locations; a dropped prod.keys is used |
| `Views/MetalUI/NUPHostView.swift` | `MetalUIPage` (what the host's root page supplies), `NUPHostView` (NXNative's Mac host input; `attach`) |
| `Views/MetalUI/LogPanel.swift` | A job's output: coloured, wrapped, follows the newest line, draws only what is in view; `copy` |
| `Views/MetalUI/NUPList.swift` | Cards of rows (header, footer, notice, button, value, toggle, field, path, file, status, progress) and `NXNSwitch`, from NXNative's settings list |
| `Views/MetalUI/NXNWidgets.swift` | NXNative's look and controls, copied unchanged: `NXNStyle`, `NXNMetrics`, `NXNButton`, `NXNSlider`, `NXNTextField`, `NXNModal` |
| `Views/FilePicker.swift` | Open panels: file, folder, executable |

## Tools

| Path | What |
| --- | --- |
| `Tools/nup/` | The nup reference packer 0.1.0 (MIT, github.com/a55uka/nup); on `PYTHONPATH`, never installed |
| `Tools/nx_extract_bin/nx_extract` | nxnative's NSP / XCI extractor (universal arm64 + x86_64) |

## Packages

| Package | What |
| --- | --- |
| `MetalUI` (local, `../MetalUI`) | The user's Metal-rendered UI library, shared with NXNative; the app's only UI framework (no SwiftUI). Linked into the `NUPTool` target |

## Not in the project

| Path | What |
| --- | --- |
| `~/Library/Application Support/NUPTool/` | `nup_pack_nacp.py` (written every run), `venv/` |
| `keys/prod.keys` | The player's own; required for NSP / XCI; in the project folder but git-ignored (`*.keys`, `keys/`), found automatically, never copied. `title.keys` isn't used |
