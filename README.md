# ENSA Auditorium

A light, separate edition of the ENSA campus game (`../campus-game`). Nothing here
touches the full game.

## What is in it

- **Auditorium building** (reception, tiered seating, stage): sit in the seats,
  take the **remote** from the stage (`E`), `R` opens it, the big screen plays
  videos or shows the web (YouTube / any link). `C` lets the mouse click on the screen.
- **Kali Linux workstation** at the teaching desk on the stage (`E`): terminal,
  files, and a **web browser** (desktop icon, top bar, Applications menu, or type
  `firefox <url>` in the terminal).
- **Two server racks** in the front-left corner beside the stage (`E` to inspect).
- The supplied benches and bins around the plaza.
- **Classical fountain** on the forecourt in front of the auditorium.
- Not included: the main building (and its hall), the glazed D building, the
  detached glazed block, C/F placeholder boxes, the long plaza terrace stairs,
  the street fence, rooftop solar arrays, the launcher and the zombie mode.
- Full screen: F in the auditorium shows the big screen on the whole monitor
  (Esc back); F11 toggles window full screen.

`Tab` / pause menu: destinations. `Esc`: pause / leave the workstation.

## Run

Install Godot 4.3 to edit or run from source. `EDIT.cmd` and `PLAY.cmd` use `runtime/Godot.exe` if present, then the sibling `../campus-game/runtime/Godot.exe`, the `GODOT4` environment variable, or `godot.exe` on `PATH`. Set `GODOT4` to the installed Godot 4.3 executable if it is not on `PATH`. `PLAY.cmd` imports assets on first launch (~30 s).

The browser needs `cef_artifacts/` (gdcef 0.17, ~330 MB, git-ignored). Copy it from
`../campus-game/cef_artifacts` if it is missing; without it the browser falls back
to your normal web browser.

## Why it loads fast

- `assets/runtime_campus/` holds pre-baked, self-contained campus sections with
  only the kept objects (1 022 of 5 961) and pre-cooked collision. The
  41 MB campus GLB is never imported here.
- Sections load on worker threads; the build runs with 30 ms work slices and no
  vsync behind the loading screen.
- Only the Medium campus quality is shipped (no Low/High asset sets).

## Rebuilding the campus sections

Run from this folder, after changing `tools/lite_filter.py`:

```powershell
python tools/lite_filter.py ../campus-game/assets/asset-manifest.json assets/asset-manifest.json
Copy-Item tools/bake_lite_campus.gd ../campus-game/tmp/
../campus-game/runtime/Godot.exe --headless --path ../campus-game -s tmp/bake_lite_campus.gd -- "--keep=$PWD/tools/lite_keep.json" "--out=$PWD/assets/runtime_campus"
```

## Checks

- `runtime\Godot.exe --headless --path . -- --smoke-test` — every destination
  grounded, 3 stations, fountain placed.
- `runtime\Godot.exe --path . -s tools/capture.gd -- --out=<folder>` — screenshots.
