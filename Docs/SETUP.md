# Setup

The **Setup** page (`Views/SetupScreen.swift`) runs the checks in `Model/Toolchain.swift` at launch and on **Check Again**. A missing item puts a count on the sidebar. Items with a command get an **Install** button, which runs the command in a login shell (`zsh -l -c`) and shows its output.

## Requirements

| Check | OK when | Install / fix |
| --- | --- | --- |
| **nx_extract** | The built-in `Tools/nx_extract_bin/nx_extract` (or the chosen one) is executable and not quarantined | Quarantine: `xattr -d com.apple.quarantine <path>` (Install). Missing: choose one under Locations |
| **prod.keys** | Set and readable. Required: every NSP / XCI is read through it | Put it in the project's `keys/` folder (found automatically), or choose it under Locations |
| **Python 3.10+** | The chosen Python runs and is 3.10 or newer | Makes a venv from Homebrew's Python 3.12–3.14, or `brew install python@3.13` first |
| **nup packer** | `python -c "import nup.cli"` works with `PYTHONPATH=Tools/nup` | `pip install 'zstandard>=0.22'`, into a venv if the Python is Homebrew's |

The nup check runs only once Python is OK.

## Locations

| Setting | Default | Stored as (user defaults) |
| --- | --- | --- |
| prod.keys | `<project>/keys/prod.keys`, else `~/.switch/prod.keys`. A saved path that is gone is looked for again (at launch, in the check, before a scan or a job) | `prodKeysPath` |
| Python | First executable of the candidates below | `pythonPath` |
| nx_extract | Built in (`Tools/nx_extract_bin/nx_extract`); **Use the Built-In nx_extract** resets it | `nxExtractPath` (empty = built in) |

### Python candidates, in order

1. `~/Library/Application Support/NUPTool/venv/bin/python3`, NUPTool's own venv
2. `~/Library/Application Support/NXNative/venv/bin/python3`, NXNative's venv, which already has `zstandard`
3. `/opt/homebrew/bin/python3.14`, `3.13`, `3.12`, `python3`
4. `/usr/local/bin/python3`

Two more behaviours:
- A saved Python that no longer exists is looked for again at launch.
- When the saved Python is Homebrew's and NUPTool's venv exists, the venv is used instead.

## Child process environment

`Preferences.processEnvironment()` gives every process the app starts:
- `PATH`: the Python's folder, Homebrew, then the system folders. A GUI app starts with a minimal PATH.
- `PYTHONPATH=<project>/Tools/nup`
- `PYTHONUNBUFFERED=1`, so progress lines arrive as they're printed.
- Without `DYLD_*` / `__XPC_DYLD_*`, which Xcode sets when it runs the app (previews insert a library) and which the tools must not load.

## A new Mac, from nothing

1. Install Homebrew (https://brew.sh).
2. Open NUPTool › Setup. **Python 3.10+ › Install** runs `brew install python@3.13`, makes the venv and installs `zstandard`.
3. Choose prod.keys.
4. If nx_extract shows as quarantined (the checkout came through a browser, AirDrop or a zip), click **Install**.

By hand, the same thing:

```sh
brew install python@3.13
/opt/homebrew/bin/python3.13 -m venv "$HOME/Library/Application Support/NUPTool/venv"
"$HOME/Library/Application Support/NUPTool/venv/bin/python3" -m pip install 'zstandard>=0.22'
xattr -d com.apple.quarantine /Volumes/Develop/Xcode/NUPTool/Tools/nx_extract_bin/nx_extract
```

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| "Apple could not verify nx_extract…", or nx_extract exit 137 | Quarantine flag | Setup clears it automatically; otherwise the `xattr` command above |
| `error: externally-managed-environment` from pip | Homebrew's Python refuses global installs (PEP 668) | Use a venv. The nup row's Install does this for Homebrew Pythons |
| "Permission denied" at the pack step | An empty Python path (Process with no executable → EACCES) | Set Python in Setup. Create NUP now checks this before extracting |
| nup check fails although `zstandard` is installed | The check was run with `python -I`, which ignores `PYTHONPATH` | Never use `-I` for anything that imports `nup` |
| Every package shows a key error | prod.keys missing or too old for the game's key generation | Newer keys from the player's own console |
| The app can't find Tools/ | The app was copied away from the checkout | Run it from a build of the checkout (the tools aren't in the `.app` yet) |

## Where things are written

| Path | What |
| --- | --- |
| `~/Library/Application Support/NUPTool/nup_pack_nacp.py` | The pack wrapper, rewritten every run |
| `~/Library/Application Support/NUPTool/venv/` | The suggested venv |
| `<output folder>/<TITLEID>_nup_work/` | The dump and meta while a job runs (kept with **Keep the extracted files**) |
| `<output folder>/<Name>.nup` | The result |
| User defaults (`com.sledgerang.NUPTool`) | `pythonPath`, `prodKeysPath`, `nxExtractPath` |
