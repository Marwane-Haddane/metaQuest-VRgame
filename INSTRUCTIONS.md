# ENSA Auditorium (VR Edition) — Setup, Context & Continuation Guide

This file documents what is in `metaQuest-VRgame` (`auditorium-game`), where related assets live on GitHub, and how to restore and continue work on any new PC.

---

## 1. Repositories & Releases Overview

| Component | Repository / Location | Branch | What It Contains |
| :--- | :--- | :--- | :--- |
| **Auditorium VR Edition (this repo)** | `https://github.com/Marwane-Haddane/metaQuest-VRgame` | `main` | Lightweight standalone ENSA Auditorium edition with fast threaded loading, interactive cinema screen + remote, Kali workstation + browser, server racks, plaza benches/bins, classical fountain, and Quest 3S / PC VR support. |
| **Full Campus Game & Shared Tools** | `https://github.com/Marwane-Haddane/ensaf-campus-game` | `main` | Full campus game, `runtime/Godot.exe` (via Git LFS), `Build-Quest3S.ps1` (supports `-Auditorium`), and `campus-game` source assets. |
| **Standalone Builds & APK** | `metaQuest-VRgame` Release `v0.3.0` | — | `ENSA-Auditorium-Quest3S.apk` (Meta Quest 3S ARM64 APK) and `ENSA-Auditorium-Windows-v0.3.0.zip` (standalone Windows build). |
| **Editable Blender Sources (`.blend`)** | `ensaf-campus-game` Release `v0.3.0` → `ENSA-Blender-Sources-v0.3.0.zip` | — | Editable `.blend` source files (`3D-modeling/`, `ENSA_Auditorium_High.blend`, `ensa-teaching-interior-form.blend`, `chaise.blend`, `poubelle.blend`). |

---

## 2. Features & Controls

- **Auditorium Cinema:** Pick up the **remote** from the stage (`E`), press `R` to open the remote, play video/web links on the big screen, press `C` to click directly on the screen, `F` for full-screen cinema view (`Esc` to exit), `F11` for window fullscreen.
- **Kali Linux Workstation (Stage Desk):** Press `E` to use terminal, files, and web browser (`firefox <url>`).
- **Server Racks (Front-Left Stage Corner):** Press `E` to inspect.
- **Navigation:** `Tab` / `Esc` for destinations and pause menu.
- **Fast Loading:** `assets/runtime_campus/` contains pre-baked, self-contained campus sections (1,022 kept objects + pre-cooked collision) so the 41 MB full campus GLB is not imported here.

---

## 3. Fresh PC Setup Instructions (From GitHub Only)

### Step 1 — Clone the Repository
```powershell
git clone https://github.com/Marwane-Haddane/metaQuest-VRgame.git
cd metaQuest-VRgame
```

### Step 2 — Provide Godot 4.3 Runtime
`runtime/Godot.exe` is gitignored in this repo. Either:
- Install **Godot 4.3** on your PC (`EDIT.cmd` and `PLAY.cmd` automatically look for an installed Godot executable), **or**
- Copy `runtime/Godot.exe` from a clone of `ensaf-campus-game` (where it is stored in Git LFS) into `runtime/Godot.exe`.

### Step 3 — First Launch / Import (`.godot/`)
Run `EDIT.cmd` or `PLAY.cmd` once to build `.godot/imported/`:
```powershell
.\PLAY.cmd
```

### Step 4 — Optional: In-Game Browser (`cef_artifacts/`)
`cef_artifacts/` (~327 MB, `gdcef v0.17.0-godot4`) is gitignored. Without it, the browser falls back to your system web browser.
- Copy `cef_artifacts/` from `../ensaf-campus-game/cef_artifacts`, **or** download `gdcef v0.17.0-godot4` from `https://github.com/Lecrapouille/gdcef/releases`.

### Step 5 — Optional: Build & Install Meta Quest 3S APK
`Build-Quest3S.ps1` lives in the sibling `ensaf-campus-game` repo and supports `-Auditorium`.
1. Clone `ensaf-campus-game` beside this folder (named `campus-game`, or adjust paths) and install **Android SDK** (API 34, Build-Tools, Platform-Tools).
2. From `campus-game`, run:
   ```powershell
   .\Build-Quest3S.ps1 -Auditorium -DownloadDependencies -Install
   ```
   This downloads Godot 4.3 export templates, portable JDK 17, and `addons/godotopenxrvendors/` (`3.1.2-stable`), exports `output/ENSA-Auditorium-Quest3S.apk`, and installs it on a connected Quest 3S.

---

## 4. Rebuilding Pre-Baked Sections & Verification

If you modify `tools/lite_filter.py` and need to re-bake `assets/runtime_campus/` from `../campus-game`:

```powershell
python tools/lite_filter.py ../campus-game/assets/asset-manifest.json assets/asset-manifest.json
Copy-Item tools/bake_lite_campus.gd ../campus-game/tmp/
../campus-game/runtime/Godot.exe --headless --path ../campus-game -s tmp/bake_lite_campus.gd -- "--keep=$PWD/tools/lite_keep.json" "--out=$PWD/assets/runtime_campus"
```

Verification commands:
```powershell
# Headless smoke test (destinations grounded, 3 stations, fountain)
.\runtime\Godot.exe --headless --path . -- --smoke-test

# Capture screenshots
.\runtime\Godot.exe --path . -s tools/capture.gd -- --out=tmp/captures
```
