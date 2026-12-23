# The NUP container

NUP (NX Package) holds a Switch game's decrypted packages (base, updates, DLC) in one file, with zstd-compressed file data, a directory tree, per-file SHA-256 and per-package metadata.

NUPTool uses the reference packer as is: `Tools/nup`, github.com/a55uka/nup **0.1.0**, MIT, pure Python, needing only `zstandard>=0.22`. Its constants are in `Tools/nup/nup/format.py`, which implements the format's SPEC v1.

## File structure (summary)

| Part | Notes |
| --- | --- |
| Header | Magic `NUP\x01` (format major version 1), 0x80 bytes, little-endian |
| Package table | One 0x40-byte entry per package: kind, title ID, version, meta block |
| Directory / file tables | Directories 0x18 bytes, files 0x50 bytes (with SHA-256); extents aligned to 16 bytes |
| Data | Per-file extents, codec `RAW` or `ZSTD` (level 3 by default) |
| TOC | `TOC\x01` |

### Package kinds

| Kind | Value | From the dump |
| --- | --- | --- |
| `base` | 0 | `base/` |
| `update` | 1 | `updates/<decimal version>/` |
| `addon` | 2 | `dlc/<16-hex title ID>/<index>/` |
| `addon_update` | 3 | not made by NUPTool |
| `system` | 4 | not made by NUPTool |

## The dump layout `nup pack` reads

```
dump/
├── base/                 exefs/ (main, main.npdm, subsdk*, rtld…), romfs/
├── updates/
│   └── <version>/        exefs/, romfs/ (decimal version, e.g. 1048576)
└── dlc/
    └── <titleID>/
        └── 0/            romfs/
```

Discovery rules (`nup/discover.py`):
- Folder names must be exactly lower-case `exefs` / `romfs`. That's why NUPTool renames nx_extract's `ExeFS` / `RomFS`.
- An **empty or missing `base/`** with `updates/` present: the update is packed as a standalone program and boots alone. This is NUPTool's sparse-base case.
- Anything else in a package folder is packed as a file. That's why `control.nacp` / `icon.jpg` are moved out to `meta/` first.

## Meta records

Each package has a meta block of TLV records. The packer's own numbering (`format.TVL`):

| Packer value | Record | Set by NUPTool from |
| --- | --- | --- |
| 0 | NPDM | packer (the package's `main.npdm`) |
| 1 | NACP | `nup_pack_nacp.py` (`--nacp`) |
| 2 | Icon | `--icon` (the base's `icon.jpg`) |
| 3 | Display version | `--display-version` (the base's NACP display version) |
| 4 | Title name | `--name` |
| 5 | Publisher | not set |
| … | Build ID, source dump, localized titles / icons | packer / not set |

### The NACP record

`nup pack` has no option to store a package's NACP (its control data: names, display version, save sizes…). NXNative needs it: it takes the app's name, icon and display version from it, and names a game it has no profile for after it.

So NUPTool runs `nup_pack_nacp.py`, a wrapper it writes to `~/Library/Application Support/NUPTool/`:
- It reads `--nacp base=PATH` / `--nacp update:VERSION=PATH`. Each must be exactly 0x4000 bytes, or it stops.
- It replaces `nup.meta.meta_block` with a version that prepends a NACP TLV to the right package's block.
- It then calls `nup.cli.main(['pack', …])` with everything after `--`.

Because the record is written through the packer's own `meta_block` and `F.TLV_NACP`, it is numbered exactly as the packer numbers its other records.

**Numbering note.** The packer's values are **one lower than the SPEC's**: the SPEC gives NACP as 0x0002, and the CLI help still says "TLV 0x0005" for the name. NXNative's core (`pack_nup.py`) detects this ("shifted") and reads both numberings. Don't "fix" the numbers in NUPTool alone, or NUPs made before and after would differ.

## The `nup` CLI

Run with `PYTHONPATH=<NUPTool>/Tools/nup` and the venv's Python:

| Command | Use |
| --- | --- |
| `nup.cli pack <dump> <out.nup> [--name] [--icon] [--display-version] [--level N] [--split]` | What the pack stage runs (through the wrapper). `--split` writes one NUP per package group |
| `nup.cli info <file> [--tree --depth N]` | Packages, title IDs, versions, meta |
| `nup.cli list <file>` | Every file node |
| `nup.cli extract <file> <dest> [--package base\|update\|addon\|<index>] [--subtree romfs] [--flat]` | Unpack, e.g. to compare with a dump. `--flat` is rescue mode for a broken tree |
| `nup.cli verify <file> [--fast]` | Structure and every file's SHA-256 (`--fast` skips the hashes) |
| `nup.cli edit …` | Edit meta in place (`nup/edit.py`) |

## Updating the packer

`Tools/nup` is a vendored copy. To take a new upstream version:
1. Replace `Tools/nup/nup/` and `pyproject.toml`.
2. Check that `meta.meta_block(pkg, dump_label, app_extra)`, `format._tlv_s`, `format.TLV_NACP`, `format.KIND_BASE` / `KIND_UPDATE` and `cli.main(argv)` still exist; the wrapper depends on all of them.
3. Make a NUP of a known game and check it with `info`, `verify`, and NXNative's Build step.
