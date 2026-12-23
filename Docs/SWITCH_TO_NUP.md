# Switch → NUP

NUPTool's primary function. It takes a game folder of `.nsp` / `.xci` packages (base game, updates, DLC) and makes one `.nup` holding the base, its newest update and every DLC.

Code: `Model/NupJob.swift` (all logic), `Views/NupScreen.swift` (the MetalUI page).

## 1. Choosing the game

**Choose Folder…** (no drag and drop). The expected layout:

```
<game>/              the base game's .nsp or .xci
<game>/Update/       its updates (optional)
<game>/DLC/          its add-on content (optional)
```

- `Update`, `Updates` and `DLC` are matched in any case (`update`, `UPDATES`, `dlc`…). Other subfolders are ignored.
- `.nsz` / `.xcz` files are listed with an error: decompress them first (`nsz -D`). One such file blocks **Create NUP** until it is removed with ✕.
- ✕ on a row leaves that file out, for example an unwanted DLC or a stray update.

## 2. Scan

All readable files go to one call:

```sh
nx_extract <prod.keys> --contents <file> <file> …
```

It reads only the meta NCAs, so it's quick. The output lines it parses:

| Line | Meaning |
| --- | --- |
| `package <i> <name>` | The following lines belong to input file `i` |
| `content <type> <titleID> <version>` | One content meta: `Application`, `Patch`, `AddOnContent`… |
| `[RED] <message>` | An error for the current file, or for every file if nothing was named yet (missing keys stop the listing early) |

If it fails without listing anything, the whole output becomes each file's error.

## 3. What gets packed

| Role | Chosen as |
| --- | --- |
| **Base game** | The first `Application` content |
| **Update** | The `Patch` with the highest version whose title ID is the base's `\| 0x800`. With no base, any `Patch` |
| **Skipped updates** | Every other `Patch`, listed but not packed. A NUP holds the newest update only |
| **DLC** | Every `AddOnContent`, de-duplicated by title ID and sorted |
| **Not used** | A file with no content in any of these roles (an orange warning on its row) |

**Create NUP** is enabled when nothing is busy, there is a base or an update, and no file has an error.

## 4. Output names

- **Name:** blank means the game's name from its control data (NACP), filled in after extraction. This name goes into the NUP and makes the file name.
- **File:** `<Name>.nup`, with `:` dropped, `/` and `\` turned into `-`, and spaces collapsed. "The Legend of Zelda: Breath of the Wild" becomes `The Legend of Zelda Breath of the Wild.nup`.
- **Folder:** beside the base game file, or **Save to** if one is chosen.
- **Work folder:** `<TITLEID>_nup_work/` beside the output.
- An existing `.nup` is never overwritten. The check runs before starting, and again once the real name is known.

## 5. Before extracting

1. Python must be an executable file. Otherwise the pack step would fail only at the end, as "Permission denied".
2. `python -c "import nup.cli"` must work with `PYTHONPATH=Tools/nup`. This is not run with `-I`, which ignores `PYTHONPATH`.
3. The quarantine flag is cleared from `nx_extract`.
4. A previous attempt's `dump/` is deleted. Half-written dumps are never reused.

## 6. Stages

The stage count is base (1) + update (1) + one per DLC + pack (1). Each stage's output goes to the log; `[RED]` lines show as errors.

### Base

```sh
nx_extract <keys> <base.nsp> - <work>/dump/base
```

- **Exit 0:**
  - `control.nacp` and `icon.jpg` move to `<work>/meta/base/`; `nup pack` wants only `exefs/` and `romfs/` in a package folder.
  - `ExeFS/` → `exefs/` and `RomFS/` → `romfs/`, via a temporary name because APFS is case-insensitive.
  - The `name` and `display version` lines it prints are kept.
- **Exit 4 with an update present:** a *sparse* base, whose program can be read only through its update. `dump/base` is deleted, and the update is packed as the whole game (a warning in the log). nup's discovery then treats it as a standalone update.
- **Any other exit:** the job fails.

### Update

```sh
nx_extract <keys> <base.nsp> <update.nsp> <work>/dump/updates/<version> [<work>/dump/base/romfs]
```

- With the base's romfs passed, files the update didn't change become **APFS clones** of the base's and take no new space.
- Its control data goes to `meta/update/`. Its name and display version are used only when there is no base.

### Each DLC

```sh
nx_extract <keys> --aoc <dlc.nsp> <work>/dump/dlc/<titleID>/0/romfs <titleID>
```

### Pack

```sh
PYTHONPATH=Tools/nup python ~/Library/Application\ Support/NUPTool/nup_pack_nacp.py \
    [--nacp base=<work>/meta/base/control.nacp] \
    [--nacp update:<version>=<work>/meta/update/control.nacp] \
    -- <work>/dump <output>.nup [--name <Name>] [--icon <icon.jpg>] [--display-version <v>]
```

- The app rewrites `nup_pack_nacp.py` from `NupJob.packHelper` on every run. See [NUP_FORMAT.md](NUP_FORMAT.md#the-nacp-record) for why it exists.
- The icon is the base's, or the update's when the base has none.
- The display version is passed only when there's a base.
- `pack: <done>/<total> files (…)` lines drive the progress bar instead of being logged.
- If the pack fails, the partial `.nup` is deleted.

### Finish

- `<work>/` is deleted unless **Keep the extracted files** is on. Keep it to inspect the dump or to repack by hand.
- On success: "Wrote …" and **Show in Finder**. The `.nup` then goes to NXNative's Build step.

## Cancel

**Cancel** sends SIGTERM to the running process and stops before the next stage. The partial files stay in the work folder, and the log says where. The next run deletes the old `dump/` first.

## Errors

| Message | Cause | Fix |
| --- | --- | --- |
| No .nsp or .xci in … | Wrong folder, or the files are elsewhere | Choose the folder holding the base game |
| NSZ / XCZ files are not supported here yet | Compressed packages | `nsz -D <file>`, then choose the folder again |
| `[RED]` key errors on every file | prod.keys missing, wrong, or too old for the game's key generation | Dump keys from a console on the game's firmware or newer |
| nx_extract was not found | `Tools/nx_extract_bin/nx_extract` missing, or a chosen path is gone | Setup › nx_extract, or **Use the Built-In nx_extract** |
| Python is not set up on this Mac | No Python configured | Setup › Python 3.10+ › Install |
| The nup packer cannot load | `zstandard` missing in that Python, or `Tools/nup` missing | Setup › nup packer › Install |
| nx_extract stopped on the base game (exit code 4) | A sparse base with no update chosen | Add the update to `Update/` |
| … already exists | The output file is there | Move or delete it |
| nup pack stopped | See the log; usually disk space | Free space: a NUP is about the size of the game, and the dump needs as much again while it is made |

## Disk space

While a job runs, the dump (base + update + DLC, with unchanged update files cloned) and the `.nup` both exist, so allow about twice the game's size. The dump is removed at the end unless kept.

## Checking a result

```sh
TOOLS=/Volumes/Develop/Xcode/NUPTool/Tools
PY="$HOME/Library/Application Support/NUPTool/venv/bin/python3"
PYTHONPATH=$TOOLS/nup "$PY" -m nup.cli info "<game>/<Name>.nup"           # packages, title IDs, versions, meta
PYTHONPATH=$TOOLS/nup "$PY" -m nup.cli verify "<game>/<Name>.nup"         # structure + every file's SHA-256
```

`info` should show one `base` (unless the base was sparse), at most one `update` with the expected version, and one `addon` per DLC.
