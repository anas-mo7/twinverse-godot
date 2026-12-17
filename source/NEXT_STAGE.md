# TWINVERSE — next stage (approved plan)

State at the end of the milestone-1 run: the Godot project builds, exports to web and
Android, and is live at https://anas-mo7.github.io/twinverse-godot/ with both characters.
Main approved the plan below verbatim ("Plan approved as written").

## Order in the next run
1. Touch controls (makes it playable on his phone at all).
2. Art pass (the look).
3. Export both: Android APK (the deliverable) and web preview (his fast feedback loop).
   Ship only what is verified; say what is left.

## Touch controls
- On-screen stick bottom-left, look by dragging the right half, jump + break/place as
  thumb buttons, dead zone so a button tap does not swing the camera.
- Break stays hold-to-break with the crack overlay: one code path shared with the mouse.
- `player.gd` already has `_input_active()` / `_pointer_lock_available()` so web and
  touch builds play without pointer lock. Touch needs real `InputEventScreenTouch` /
  `InputEventScreenDrag` handling on top of that.

## Art pass (all cheap on Adreno 610)
- Baked vertex AO in the chunk mesher (`scripts/voxel_chunk_mesher.gd`): darken each
  vertex by how many neighbouring blocks are solid. Compatibility has no SSAO.
- Sun lower + ambient lower so lit and shadowed faces separate (DirectionalLight3D
  shadows work in Compatibility; `scripts/day_night_cycle.gd` owns sun angle/energy).
- One muted palette instead of six unrelated pastels.
- Real head texture atlas (eyes, brows, fringe, mouth) replacing the coloured-box face;
  hood geometry that reads from behind. `scripts/avatar_skin.gd` currently recolours
  boxes and adds hood/long hair/shorts/bag.
- 3-4 texture variants per block + per-face UV offset so the 16px square does not stamp
  in a grid. One atlas, one draw call per chunk.
- Fog colour driven to the sky horizon colour every frame so the 3-chunk edge dissolves.

## Settings profile
Render distance 3-4 with fog, render scale down to 0.7, animals thinned, dust off, FPS
counter toggle in the gear menu (`scripts/settings_menu.gd`, `scripts/hud.gd`).

## Wardrobe (after that)
Outfits as data: shared body mesh, palette/material resource per outfit, wardrobe screen,
choice persisted per player id.

## Build and deploy facts (this box)
- Godot 4.7.2: `~/godot/Godot_v4.7.2-stable_linux.x86_64`; export templates installed in
  `~/.local/share/godot/export_templates/4.7.2.stable/`.
- Android: `~/android/jdk` (Temurin 17), `~/android/sdk` (build-tools 35.0.0,
  platforms;android-35), debug keystore at `~/.android/debug.keystore`, editor settings in
  `~/.config/godot/editor_settings-4.7.tres`. ETC2/ASTC import is on in project.godot.
- Export web: `godot --headless --path . --export-release "Web" build/web/index.html`
  (nothreads template, so no COOP/COEP needed on Pages).
- Export APK: `godot --headless --path . --export-debug "Android" build/android/TWINVERSE.apk`.
- Deploy: repo `anas-mo7/twinverse-godot` (Pages, root = build output, source under
  /source/). Push with a throwaway token made in the cloud browser
  (github.com/settings/tokens/new?scopes=public_repo) and delete it afterwards. `git remote`
  commands are blocked in this box; push with the URL inline instead.
- Local browser test: `~/pw/serve.py` (tools) + `~/pw/live.mjs` / `play.mjs` with
  puppeteer-core and /usr/bin/google-chrome (swiftshader flags).

## Open verification gap
End-to-end mouse-held break/place was never confirmed on screen: headless Chrome would not
grant pointer lock. Logic and overlay states were verified headlessly
(`tests/test_mining_manual.gd`). Confirm with a real interactive session, or with the
xvfb render (`xvfb-run` exists; a full-scene GL render timed out at 100 s once, so give it
more time or lower the render distance first).
