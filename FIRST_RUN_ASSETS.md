# First-run asset loading

Status as of 2026-12-29. Branch `feat/first-run-assets`.

## What it does

The original edition (Linux and Windows) builds its game data on first run from
the player's copy of the DOS game. The player picks the game folder, a zip of it
or a CD image (`.img`, `.iso`, `.cue`), or puts the program inside the game folder and gets no prompt.

苍龙逐日 is a separate mod that the DOS game does not contain, so it unpacks its
own zip, `build/assets/canglong-zhuri-assets.zip`.

## Build and try

```sh
make -C linux appimage   # build/appimage/
make -C windows          # build/windows/
```

Run `build/appimage/jinyong-legend-v1.1.0-x86_64.AppImage` and choose
`~/Games/jyqxz1`.

- Installed data: `~/.local/share/jinyong-legend/data` on Linux,
  `%APPDATA%\jinyong-legend\data` on Windows. Delete it to see first run again.
- Download option: off by default. Build with `ASSET_BASE_URL=...` to offer
  `jinyong-legend-dos.zip` (or `canglong-zhuri-assets.zip`) from that address.
- Linux dialogs need `zenity` or `kdialog`. Without either, put the zip or the
  program where no prompt is needed.

## The two asset files

`assets/jinyong-legend-dos.zip` and `assets/canglong-zhuri-assets.zip`, ignored
by git. **These are now the master copies: back them up.** They are what you give
players, and 3DS builds are made from them.

The first holds the DOS files that setup reads, `game25.wav`, `simsun.ttf`, four
pictures the DOS game lacks and the 3DS banner. The second is the complete mod
plus its 3DS banner and icon. Nothing rebuilds either from the repository any
more.

A plain DOS copy gets a similar DOS picture for three of the four, and a blank for
one.

## Checked (Linux AppImage, dialogs replaced by a stand-in)

- Installing from the folder, from a zip, and from inside the game folder.
- Maps, graphics, sound effects and game tables match the repo byte for byte.
- All 2,977 dialogue lines match.
- The title screen, a scene, a portrait and a line of dialogue render correctly.
- A folder that is not the game is rejected.

## Differences from before

- Music is rendered from the DOS XMI files with the TimGM6mb soundfont, so it
  sounds different and somewhat quieter. Not yet listened to.
- The DOS game lacks the 25th track (ending). The asset zip below adds it; from a
  plain DOS folder the title theme plays instead.
- Text: the asset zip brings SimSun. From a plain DOS folder the game uses its
  own 16-pixel font, whose lowercase letters are drawn as capitals; `bkai00mp`
  covers anything that font lacks.
- Title, game-over and ending screens come from the DOS art.

## What the builds still carry

- Story event scripts and the other game scripts, which include game text
  (original edition).
- The logo, the feedback QR images, a free font and a soundfont.

## To do

- [ ] Run the Windows version (it only builds so far).
- [ ] See the real dialogs on screen and play the game further.
- [ ] Listen to the music.
- [ ] Update `linux/README.md`, `windows/README.md` and `BUILDING.md`.
- [ ] Add the licence notice for the `bkai00mp` font. The soundfont (GPL-2)
      already has its copyright file included.

The 3DS build is unchanged and was not rebuilt.

## The CD and the padded MMAP.IDX

The CD in `~/Games/jin-yong-qun-xia-chuan/cd` has a 358 MB `MMAP.IDX`; the real
35 KB index is at its end, and only that is read. Its other files match
`~/Games/jyqxz1`. Tested: the `.img`, the `.cue`, a plain `.iso` made from it,
the `game/` folder copied from it and a zip of that folder.

## Git and releases

The assets are no longer tracked, but remain in git history. When checked on
2026-12-28, the 1.0.0 and 1.0.1 releases and the 1.1.0 draft on GitHub contained
the full assets; nothing was changed there.

`tests/editor.lua`, `tests/walk_host.lua`, `tests/clzr_events.lua` and
`tools/make_dos_recipe.py` still read `data/` and `mods/`, so they only work
where those files are still on disk.

## Files

| File | Purpose |
|---|---|
| `src/linux/assets.c` | first-run flow, shared by Linux and Windows |
| `src/linux/dos.c` | builds the data from the DOS game |
| `src/linux/xmi.c` | renders the music |
| `src/linux/dialogs.c`, `src/windows/dialogs.c` | setup dialogs |
| `linux/stage.py` | stages what the Linux and Windows builds ship |
| `tools/import_assets.c`, `tools/stage_romfs.py` | 3DS assets from the DOS zip |
| `tools/make_dos_recipe.py` | regenerates the recipe when `data/` or `sound/` changes |
| `linux/dos-recipe.txt` | where each output file comes from in the DOS game |
| `third_party/tsf.h` | TinySoundFont (MIT) |
