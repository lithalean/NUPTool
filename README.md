# NUPTool

A macOS app that turns your own Nintendo Switch game dumps into `.nup` containers: one file holding a game's base, its newest update and all its DLC.

NUPTool reads an `.nsp` / `.xci` set, works out which file is the base, which is the newest update and which are DLC, extracts each with `nx_extract`, and packs the result with the [`nup`](https://github.com/a55uka/nup) reference packer. Its sister app, NXNative, turns a `.nup` into a playable Apple app.

## Important

- **NUPTool includes no keys and no game data, and never will.** You need your own `prod.keys`, dumped from your own console, and your own game dumps.
- **Never commit or share `prod.keys` or `title.keys`.** `keys/` and `*.keys` are git-ignored. Don't attach them to issues either.
- NUPs are for your own use on your own devices.
- This project isn't affiliated with or endorsed by Nintendo or Microsoft. All trademarks belong to their owners.

## Features

| Function | Status |
| --- | --- |
| **Switch NSP / XCI → NUP**: base + newest update + DLC, joined into one file | Primary |
| **Xbox 360 → NUP**: approved, tested titles only; any other disc is refused | Experimental |
| **Setup**: checks every requirement, with Install buttons for the missing ones | |

The UI is drawn entirely with [MetalUI](https://github.com/lithalean/MetalUI), a Metal-rendered UI library. There's no SwiftUI.

## Requirements

- macOS 27.2 or later, on Apple silicon or Intel
- Xcode 27 or later, to build it
- Python 3.10 or later with `zstandard` (Setup can make a venv and install it for you)
- Your own `prod.keys`

## Building

NUPTool uses MetalUI as a local package at `../MetalUI`, so clone both repositories into the same folder:

```sh
git clone https://github.com/lithalean/MetalUI.git
git clone https://github.com/lithalean/NUPTool.git
open NUPTool/NUPTool.xcodeproj
```

Then build and run the `NUPTool` scheme.

The app finds its bundled tools (`Tools/nup`, `Tools/nx_extract_bin`) relative to the checkout, so run it from a build of your clone. Bundling the tools into the `.app` is planned.

## Usage

1. Put your `prod.keys` in the project's `keys/` folder. NUPTool also looks in `~/.switch/prod.keys`, or you can choose a file on the **Setup** page.
2. Open **Setup** and fix anything marked missing. Most items have an **Install** button.
3. On **Switch → NUP**, choose (or drop) a folder holding a game's `.nsp` / `.xci` files.
4. Check the roles NUPTool assigned (base, newest update, DLC), set the name and save folder, and choose **Create**.

[Docs/SWITCH_TO_NUP.md](Docs/SWITCH_TO_NUP.md) describes each stage, the output names, the errors and how to check a result.

## Documentation

| Document | What |
| --- | --- |
| [Docs/NUPTOOL.md](Docs/NUPTOOL.md) | Overview: purpose, project layout, architecture, rules |
| [Docs/SWITCH_TO_NUP.md](Docs/SWITCH_TO_NUP.md) | The Switch pipeline, stage by stage |
| [Docs/NUP_FORMAT.md](Docs/NUP_FORMAT.md) | The container: dump layout, packages, meta records, the `nup` CLI |
| [Docs/SETUP.md](Docs/SETUP.md) | Requirements, how each is found and installed, troubleshooting |
| [Docs/PITFALLS.md](Docs/PITFALLS.md) | Mistakes already made once, and how to avoid them |
| [MasterIndex.md](MasterIndex.md) | Every source file, one line each |

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). Please follow the [Code of Conduct](CODE_OF_CONDUCT.md), and report security problems as described in [SECURITY.md](SECURITY.md).

## License

NUPTool is released under the [BSD 3-Clause License](LICENSE). It bundles third-party components under their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
