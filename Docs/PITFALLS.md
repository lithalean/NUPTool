# Pitfalls

Things that went wrong once (in NXNative's Step 1, or in NUPTool) and must not again. Newest at the top of each section.

## Python and the packer

- **Never run anything that imports `nup` with `python -I`.** `-I` ignores `PYTHONPATH`, and `nup` is found only through `PYTHONPATH=Tools/nup`. The check would report "not installed" while `zstandard` is there.
- **An empty Python path fails as "Permission denied"**: a `Process` with no executable gives EACCES. That used to happen only at the pack step, after minutes of extraction. `NupJob.start` now checks Python and `import nup.cli` first.
- **Homebrew's Python refuses `pip install`** (PEP 668, "externally-managed-environment"). Always install into a venv. Toolchain's Install does this for Homebrew Pythons.

## nx_extract

- **Quarantined binaries are killed at launch** (exit 137, or "Apple could not verify…"). This happens to any copy that came through a browser, AirDrop or a zip. `Preferences.clearQuarantine()` runs before every scan and job.
- **Exit code 4 is not always a failure.** It means a sparse base that can be read only through its update. With an update present, NUPTool packs the update as the whole game. Without one, add the update.
- **It writes `ExeFS/` and `RomFS/`** (mixed case), and `control.nacp` / `icon.jpg` beside them. nup's discovery wants lower-case `exefs/` / `romfs/` and nothing else there.
  - Rename in two moves through a temporary name: APFS is case-insensitive, so a direct rename is a no-op.
  - Move the control files to `meta/` before packing.

## The container

- **The packer numbers meta records one lower than the SPEC** (NACP 1, not 0x0002). NXNative reads both numberings. Write the NACP only through `nup_pack_nacp.py`, which uses the packer's own `meta_block`, so a NUP's records are always numbered consistently.
- **A NUP holds the newest update only.** Older updates are listed as skipped. To ship an older version, remove the newer update with ✕.
- **Never overwrite an existing `.nup`.** The name can change after extraction (from the NACP), so the check runs twice.
- **Never reuse a half-written dump.** `dump/` is deleted at the start of every job.

## Keys

- **prod.keys never goes into the app, git or any request.** It is console-specific. It lives in the project's git-ignored `keys/` folder (`.gitignore` blocks `*.keys` and `keys/`) and is only read there, never copied or bundled.
- **Only prod.keys is needed.** nx_extract reads title keys from the tickets inside each NSP; the `title.keys` beside it is not used.
- **prod.keys is required.** The Toolchain check, the scan and Create NUP all refuse to run without a readable one.

## MetalUI

- **No SwiftUI.** The app is AppKit + MetalUI only. A new page is an `NUPPage` drawn by `AppScreen`; a new control goes into `NUPList` (or NXNative's widgets first).
- **One `NXNInteraction` per frame.** `AppScreen.scene` calls `beginFrame()` once; pages must not call it again, or the sliders and fields registered before them are lost.
- **`NXNButton` insets its title 10 pt a side.** A button narrower than about 30 pt shows no title: draw a small glyph (the file rows' ✕) as its own `MUIText` over a title-less button.
- **Keep `Views/MetalUI/NXNWidgets.swift` identical to NXNative's.** Changes go into NXNative first, then are copied here.
- **The app window can't be screenshotted from the assistant** (no Screen Recording permission). Render a page offscreen instead: `MUIRenderer.renderImage(size:)` with the page's `scene` as `sceneProvider`, run as a code snippet.

## Project

- **The tools are found from `#filePath`** (`Preferences.projectURL`, looking for `NUPTool.xcodeproj`). A built app moved off this Mac or away from the checkout won't find `Tools/`. Bundling the tools into the `.app` is a to-do.
- **Heavy jobs (builds, packing, codegen) are run by the user in Terminal or Xcode, one at a time.** Long polling from the assistant crashed Xcode before.
