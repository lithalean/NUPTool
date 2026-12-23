# Contributing to NUPTool

Thanks for helping. Bug reports, fixes and documentation improvements are all welcome.

## Before you start

- **Never include keys, game files or dumps** in an issue, a pull request or a commit. That means `prod.keys`, `title.keys`, `.nsp`, `.xci`, `.nup` and extracted game data. Logs are fine, but check them for key values first.
- For a larger change, open an issue first so we can agree on the approach.

## Building

Clone NUPTool and [MetalUI](https://github.com/lithalean/MetalUI) side by side and open `NUPTool.xcodeproj` (see the [README](README.md#building)). Requirements: macOS 27.2+, Xcode 27+.

## Code style

- Swift, 4-space indentation, PascalCase types and camelCase members.
- **UI is MetalUI only; don't add SwiftUI.** Reuse the widgets in `Views/MetalUI/`.
- Models are `@Observable` classes; use async/await rather than Combine.
- Run child processes through `Shell` (`Model/Shell.swift`).
- Keep the docs in step: a new source file gets a line in [MasterIndex.md](MasterIndex.md), and a behaviour change updates the matching page in `Docs/`.

## Pull requests

1. Branch from `main`.
2. Keep each pull request to one change, with a short description of what and why.
3. Make sure the app builds and, if you touched it, that **Switch → NUP** still produces a NUP that `nup verify` accepts.

By contributing you agree that your work is released under the project's [BSD 3-Clause License](LICENSE).
