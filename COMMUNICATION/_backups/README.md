# What these backups are

Every file here is a copy of `BOARD.md` or `coms.ps1` taken by an agent before it edited the live
file. Nothing here is read by any tool. The live files are one level up: `../BOARD.md` and
`../coms.ps1`.

They were moved out of `COMMUNICATION/` on 2026-12-12 so the working folder shows only live files.
The files are unchanged, not re-compressed, and safe to delete once you are happy with the live
copies.

## `BOARD.md.bak-YYYYMMDDTHHMMSS[-tag].md`

Time-stamped, human-readable. The time is when the copy was taken, in local time. The optional tag
says what the editor was doing, for example `modelsadmin` or `reconverify`.

Read the newest one to see the board just before the most recent edit. `../BOARD.md` is append-only,
so any backup is a prefix of what is live now, plus edits the live file has since had.

## `BOARD.md.bak.<epoch>[-tag]`

The older naming style: a Unix epoch second instead of a readable stamp. Convert one with:

```
python -c "import datetime;print(datetime.datetime.fromtimestamp(1796924607))"
```

These are the oldest copies here (2026-11-29 onward). Nothing depends on them.

## `coms.ps1.bak-*`

- `coms.ps1.bak-20261210-1958` - before the 2026-12-10 edit.
- `coms.ps1.bak-20261212-note-verb` - taken at 12:04 on 2026-12-12, **before** the `note` verb was
  repaired. This is the copy the repair was restored from, so it holds the working multiline strings.
- `coms.ps1.bak-20261212-encoding` - taken at 18:20 on 2026-12-12, before the file was rewritten as
  UTF-8 with a BOM. It is the byte-for-byte original, garbled em dashes included.

## Why a BOM was added

Windows PowerShell 5.1 reads a BOM-less script file as ANSI. The moment a comment or string holds a
character outside ASCII - an em dash, a check mark - 5.1 shows it mangled. A UTF-8 BOM makes 5.1 and
PowerShell 7 read the same bytes the same way. `coms.ps1` had no BOM until 2026-12-12 and two em
dashes came back mangled after an edit.

## House rule

Take one backup per edit, name it with a readable stamp, and move it here. Do not leave `.bak` files
next to the live files: they are untracked, they make `git status` unreadable, and nobody can tell
which one matters.
