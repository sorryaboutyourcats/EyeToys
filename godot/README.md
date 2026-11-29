# SteamFrameEyes: Godot version (eye tracking)

The browser version can't get eye-tracking data from the Frame (WebXR doesn't expose it), so this Godot version uses OpenXR's eye-gaze extension (`XR_EXT_eye_gaze_interaction`), the route Valve documents.

It runs on your **PC** and streams to the Frame through SteamVR / Steam Link. That gives a quick dev loop (press Play, put on the headset), and the PC GPU handles Gaussian splat backgrounds.

## One-time setup (Windows PC)
1. Install **Godot 4.7** (standard version, not .NET) from https://godotengine.org/download.
2. Connect the Frame to SteamVR on your PC (Steam Link) as you would for PC VR games.
3. Allow eye tracking to reach PC apps. Look in the Steam Link / SteamVR settings for the option that shares eye-tracking data with apps, and turn it on. Valve's menus move around, so if you can't find it, the game's log will still tell us whether eye data arrives.
4. Make sure SteamVR is your OpenXR runtime: SteamVR Settings → OpenXR → "Set SteamVR as OpenXR runtime".
5. Open Godot → Project Manager → **Import** → select `godot/project.godot` in this repo. The first open takes a minute while it imports.

## Every session
1. Start SteamVR with the Frame connected.
2. In Godot, press **F5** (Run Project). The game opens in the headset.
3. The menu shows **Gaze source:** `EYE TRACKING` (good) or `HEAD GAZE (no eye data)`.
4. Play **Gaze Test** first. It measures tracking accuracy in degrees and draws dots where the tracker thought you looked.

Controls: look at a card for 1 s, or look and pull the trigger. Grip = back to menu.

Without a headset, the game runs in a desktop window: mouse = gaze, click = select, A/D = turn, B = next background, C = cursor on/off, Esc = menu.

## Logs (send these to Claude when something's off)
Godot's **Output** panel (bottom of the editor) shows lines starting with `[xr]`, `[gaze]`, `[gazetest]`, `[splat]` and `[perf]`. They're also saved to a log file whose path is printed at startup. The important ones:
- `[xr] session begun. eye gaze supported by runtime+device: true/false`
- `[gaze] eye tracker present: ...`
- `[gaze] last 5s: eye data N/M frames, eye-vs-head angle ...`

## Gaussian splat backgrounds
Drop `.ply` / `.compressed.ply` / `.sog` / `.splat` files into `godot/splats/` (see `splats/README.md`), then look at the **Background** card to cycle through them. Files from https://superspl.at/ work when their creator allows downloads. Keep VR scenes under about 1–1.5M splats.

Splats are rendered by the MIT-licensed [gdgs](https://github.com/ReconWorldLab/godot-gaussian-splatting) addon (vendored in `addons/gdgs`), using its Raster backend, which supports VR.

## Layout
- `scripts/main.gd`: XR setup and desktop fallback, menu, game manager, HUD, `--autotest` self-test.
- `scripts/gaze.gd`: gaze provider (eyes / head / mouse), smoothing, `is_looking_at`.
- `scripts/games/`: one script per game, each with `ID`, `TITLE`, `BLURB`, `start(ctx)` and `tick(delta)`.
- `scripts/splat_backgrounds.gd`: runtime splat loading, caching and placement.
- `openxr_action_map.tres`: Godot's default controller bindings **plus** an `eye_gaze_pose` binding. Regenerate it with `tools/make_action_map.gd`.

## Not done yet
- Standalone builds that run on the Frame itself (Android or Linux arm64 export). Splats would need a much smaller budget there.
- Firefly, Laser Eyes and a front-facing redesign of Statues.
