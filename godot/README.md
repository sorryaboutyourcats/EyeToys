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
4. First, run the Frame's own eye-tracking calibration (see "Calibration" below). Then optionally play **Calibrate** once (about 25 s: look at 9 dots with your head still). It fixes gaze that reads too high, too low or off to one side, and is saved for next time. Then run **Gaze Test** to check: it reports the average error in degrees. Good is around 1–2°. The **Calibration** card in the menu turns the correction on and off for comparison.

Controls: look at a card for 1 s, or look and pull the trigger. To leave a game, look at its Exit card where it has one, or **press both thumbsticks in and hold them** for about half a second (a ring fills up). Grip does nothing. Speeds and distances are shown in **mph and miles** by default; **Options → Units** switches to km.

## Calibration
The headset's own eye-tracking calibration matters most, because the game receives gaze *after* SteamVR has processed it. Community reports (not Valve docs) say:
- The Frame keeps calibrating itself as you click SteamVR menus with the laser, by looking at what you click. Clicking around the SteamVR dashboard carefully, looking right at each button, helps.
- There may be an explicit calibration under the headset's **Settings → Display → Eye Tracking Calibration**. That menu path is unconfirmed.
- **VR Settings → General → Track Dominant Eye Only** (with "show advanced settings" on) can help if one eye tracks worse.
- If you wear glasses or prescription inserts, recalibrate with them in.

The in-game **Calibrate** adds a correction on top. If it makes things worse, turn it off with the **Calibration** card in the menu.

## What's in it
The main menu ("EyeToys") shows the two games as cards with just a name and a screenshot, plus **Calibrate** (teal: setup, not a game), **Tests** (the older experiments, the same kind of cards) and **Options** (Cursor, Gaze, Calibration on/off and Units: MPH / KM). The gaze source in use is shown in a small line under the buttons. If you start a game without a saved calibration, it asks once per session: "You haven't calibrated yet. Calibrate now?" (Calibrate / Play anyway). All text is in Comic Sans where the system has it; otherwise the bundled look-alike **Comic Neue** is used (`assets/fonts/ComicNeue-Bold.ttf`, SIL Open Font License, licence text next to it; from github.com/google/fonts, `ofl/comicneue`). Card screenshots are in `assets/thumbs/<game id>.png`.

| Main | |
|---|---|
| **Lane Racer** | Eyes-only street race through night traffic. **Eyes open = gas** (squint to ease off), **both eyes closed = hard brake**, **look at a lane** to slide into it, lane by lane. Only the **lane-picking zone** on the road just ahead of the car (about 18 m) changes lanes: look down into it and short lane pads appear (cyan = your lane, white = the lane you're looking at). Looking further down the road or up at signs **locks** your lane and the pads disappear, so you can look ahead without swerving. The traffic is **the same every run** (fair for the leaderboard), and a car you cut off brakes and honks instead of crashing into you. **Horn** (always on): **wink your left eye** to honk; cars with a **green roof light** (the same cars every run) pull over to the next lane. **Leaderboard**: ranked by time + 10 s per crash, stored on this PC (`user://laneracer_board.cfg`); a top-10 run asks for your initials on a gaze keyboard (look at a letter, or look + trigger). **Pick up a controller and the keyboard switches to it**: moving a controller a few centimetres or pressing any of its buttons shows a laser from that hand, its trigger types, and the eyes stop selecting; after 6 s without controller movement the eyes take over again. **The result screen** is two panels: your run (one big number, your rank, one line of facts, the record) and the board as a small table (top 8, medals for 1-3, your row in gold; a small M marks manual gears). The car leaves a short light trail. Near misses give a speed kick. In the air (the jump, the koi's leap, the cat's hop) the engine sound falls silent and comes back on landing. Traffic keeps its distance from other traffic (nothing drives through anything), waits with its blinker on until there is room before it changes lanes, never moves over into you, and eases off to let you in when you head for its lane; the spawn layout is still the same every run. Past the finish line nobody crashes: you brake behind whatever is ahead in your lane, and traffic behind you stops short. Option: **manual gears**, where you **wink your right eye** to shift up; shift in the green zone for a Perfect Shift. On manual, don't sit on the rev limiter: after about 2.7 s there the engine starts to **smoke** ("ENGINE HOT - SHIFT!", the rev bar flashes), and 3 s later it **blows up** (a crash, +10 s; you restart in first gear). Shifting up or easing off cools it within a second or two. Top gear never overheats, and on automatic the engine simply holds a steady note at top speed. The 3.3 km (2 mile) course (about a minute) has gentle curves, a **fork** (the road splits into two 2-lane branches around a median: the two left lanes go left, the two right lanes go right, no crossing until they merge), and a **train crossing**: the gates are down on the three left lanes and the **right lane has a ramp** that jumps the train (the ramp lane has traffic like any other lane until about 220 m before the rails, where traffic moves out of it; most cars in the right lanes turn off at the two cross streets before it, so the ramp can be reached from any lane after the 400 m sign) (signs, flashing lights and a bell start 400 m before). The city has **cross streets** (nine of them, with traffic lights, zebra crossings and side roads): some cars signal, slow down and **turn off** into them, the same cars every run, and there are fewer cars overall before the train crossing. You sit raised behind the car so you can see the road over it. **Three looks**: CEL (toon + ink outlines), PS1 (low-poly, pixel textures, fog) and RAIN (wet neon reflections). You get the saved one (RAIN unless it was changed earlier). Without eyelid data (see below), gas is automatic and closing your eyes brakes. Desktop: mouse = gaze, Space = brake, S = squint, G = right wink. **Three levels** (the Level card on the start screen; each has its own course, fixed traffic and leaderboard): **Level 1, City** is the night street race described here. **Level 2, Koi River** is an ink-wash painting: you are a red-and-white koi, the traffic is grey carp, turtles, lily pads and a long catfish, and the koi **paints a brush stroke on the water** wherever it swims. There is no ramp here: **wink your left eye to LEAP**. A leap is about 2.9 m high and 1.05 s long (some 60 m at full speed), it needs **2.8 s to recharge** (the ring on the water around the koi fills up in indigo and turns red when it is ready; winking too early says "NOT YET"), and it also carries you over a slow fish. The HUD counts your **successful leaps** (a leap that carried you over an obstacle or a fish) instead of crashes; the result shows both. Obstacles, each marked by two tall red pennants, must be leapt; swimming into one is a crash (+10 s) and you carry on. The river **parts 3 + 1** around a rocky island: the three left lanes (with traffic) have one fallen log, the single right lane (no traffic) has two rock bars; later a **weir** closes the whole river (banners warn 400, 200 and 70 m before). The other fish leap the obstacles too, always at the same spots. Level 2 has no gears, no horn and one look. A little less traffic than before (rows 1.25 times as far apart). Its leaderboard was restarted with these rules (key `level2c`; older times stay in the file but are not shown). **Level 3, Catnip Meadow**: you are a ginger cat pushing a red mower through four beds of catnip on a late afternoon; the traffic is other cats with mowers (their names float over them when they are close), and it **thins out** from the middle of the course to the finish. **Most catnip wins.** Behind every mower (yours and every other cat's) the earth is bare for a second, then **baby catnip** grows back: shorter, lime with pink tips, and **worth double**. So a lime stripe ahead of you means a slower cat in that lane and double catnip, and a lane stays mowable however often it is cut; right behind a cat, on the bare earth, there is nothing to mow. Some cats are slow sleep-walkers, slumped over their mower with Zs over their head. While the mower is cutting, clippings spray off it (in the baby colour, with a few sparkles, when it is baby catnip), a soft cutting sound joins the buzz and the mower rattles. The race HUD is **just the catnip count, big**, at the top (a small "+100" and a soft note every hundred). **The leaderboard is ranked by catnip** (fresh metres + 2 x baby metres, minus 100 m per crash; ties go to the faster time); the rows show the catnip first, then the time. **Wink your left eye for a BOOST**: +12 m/s that eases out over 1.5 s, then 4 s to recharge (the ring around the cat fills up and turns gold when it is ready; winking too early says "NOT YET"). There is no bell or horn in this level any more. A cat you cut off stops short with a meow. Mowing a short patch of pale blossoming nip gives you the **zoomies** (a speed kick, "¢50"). The path splits around an island with a pond and a mushroom house; then a **river**: a white picket fence closes three lanes and a **wooden dock in the third lane from the left** is the ramp (that lane is only cleared of traffic for the last 220 m) (wooden gates warn 400, 200 and 70 m before). The finish is a chequered banner between two giant mushrooms. Its leaderboard was restarted with these rules (key `level3d`; level 1's is `level1c` since it got cross streets, turning traffic and fewer cars before the ramp). 3.95 km, about a minute; no gears, one look. The view is closer than in the other levels (the cat is 6 m ahead, your eyes about 4.8 m up), so the cat sits about 29° below the horizon (more than this project's ±15° comfort rule; still to be judged in the headset). The lane-pick zone is now set by angle, the same band of the view as in levels 1 and 2 (lanes are picked 7.7°-28.5° below the horizon, pads drawn 7.7°-15.7° down), and the gaze is dropped onto the floating pads rather than the ground under them, which was what made lanes hard to pick (the numbers are the level's `camera` entry in `racer_level.gd`). |
| **Funny Face** | Gus copies your head and eyes; grab and stretch him with the triggers. An **Exit** card sits off to the right. |
| **Calibrate** | 9 dots (3 × 3); fits and saves a per-user gaze correction. |

| Tests | |
|---|---|
| **Gaze Test** | 9 dots; measures tracking error and which way it leans. |
| **Orb Pop** | Look at orbs to pop them. |
| **Fire & Ice Panda** | Eyes only: look at a ball and **wink your left eye = fire, right eye = ice** (needs the eyelid data; a normal blink does nothing). "FIRE!" / "ICE!" flashes over the panda and the beam comes from the side that winked. |
| **Stare Bloom** | Passthrough with blooms that grow where you stare, plus an eye trail. No text on screen; an **Exit** card at the bottom. |

| Hidden (not on the menu; start with `-- --start=beattunnel` or `--start=eyereader`) | |
|---|---|
| **Beat Tunnel** | Fly through an ever-changing neon tunnel to an original EDM track. **Look at each gate** as it crosses the white ring (on the beat). **Stare at an instrument orb** (bass, percussion, lead, chords) to fade it in or out. **Tilt your head** for a filter sweep, **nod on the beat** for a groove multiplier, **close your eyes** for a reverb wash, **double blink** for a crash cymbal. A fuller mix and good hits fill the energy bar; when it's full, the **DROP** hits (8 bars, double points, new tunnel look). 64 bars per set. Desktop: mouse = gaze, Space = close eyes, N = nod. |
| **Eye Reader** | Says what it thinks your eyes did; shows live eyelid data. |

The music in Beat Tunnel (hidden) is synthesized by the game itself (`scripts/edm_synth.gd`) in about a second when the game starts. There are no audio files.

### What the eyes can register
From the gaze direction alone, which always works:
- **Blink**, **double blink**, **eyes closed / opened.** These are inferred from short and long gaps in eye tracking, because the gaze data has no eyelids.
- **Stare** (holding steady about 1.5 s).
- **Quick glance** (saccade), with direction and size.
- **Smooth following** (pursuit). This only happens when your eyes follow something that's actually moving. People can't move their eyes smoothly across empty space.
- **Eye roll**, with direction.
- **Looking far** up, down, left or right.
- **Head moved, eyes stayed locked** on a point.

With eyelid data from SteamVR (confirmed working on SteamVR 2.19.5 with the Frame): **blinks and closed eyes per eye**, **wink** (which eye), and **squint**. SteamVR sends eye data to other apps on the PC over OSC while streaming:
- With the default OSC port (9000) you get eyelid *closed* amounts per eye (`EyesClosedL/R`; `LeftEyeLid` carries the same numbers, where 0 = open), plus some VRChat-style values. Squinting then shows up as both eyes held partly closed.
- With **SteamVR Settings → SteamLink → OSC Port = Custom**, Steam Link sends the full face-tracking set on port 9015. That set includes `LidTightenerL/R` (a direct squint signal) and `UpperLidRaiserL/R` (wide eyes), if the Frame fills them in. Eye Reader shows every live eyelid-related value in a panel on the right, so you can squint and see what moves.

Not available: separate gaze for each eye (so no "cross-eyed" or focus depth), pupil size, and anything emotional.

### Stare Bloom passthrough
This uses the headset camera feed when the runtime offers it (OpenXR "alpha blend" mode). Over PC streaming that may not be available. In that case the game says so and the blooms appear over the virtual room instead, and the log shows `[passthrough] supported blend modes: ...`. Note the Frame's passthrough is monochrome, so the colour comes from the blooms.

Without a headset, the game runs in a desktop window: mouse = gaze, click = select, A/D = turn, B = next background, C = cursor on/off, Esc = menu.

## Logs (send these to Claude when something's off)
Godot's **Output** panel (bottom of the editor) shows lines starting with `[xr]`, `[gaze]`, `[gazetest]`, `[splat]` and `[perf]`. They're also saved to a log file whose path is printed at startup. The important ones:
- `[xr] session begun. eye gaze supported by runtime+device: true/false`
- `[gaze] eye tracker present: ...`
- `[gaze] last 5s: eye data N/M frames, eye-vs-head angle ...`
- `[gazetest] ... gaze reads yaw +x pitch +y` (which way the error leans) and `[calib] ...` lines
- `[passthrough] ...`, `[eyes] ...` (Eye Reader events) and `[osc] ...` (eyelid data)

## Gaussian splat backgrounds
Drop `.ply` / `.compressed.ply` / `.sog` / `.splat` files into `godot/splats/` (see `splats/README.md`), then press **B** on desktop to cycle through them (the menu's Background card is hidden for now). Files from https://superspl.at/ work when their creator allows downloads. Keep VR scenes under about 1–1.5M splats.

Splats are rendered by the MIT-licensed [gdgs](https://github.com/ReconWorldLab/godot-gaussian-splatting) addon (vendored in `addons/gdgs`), using its Raster backend, which supports VR.

## Layout
- `scripts/main.gd`: XR setup and desktop fallback, menu, game manager, HUD, passthrough switching, `--autotest` self-test, `--start=<game id>` shortcut.
- `scripts/gaze.gd`: gaze provider (eyes / head / mouse), calibration, smoothing, `is_looking_at`.
- `scripts/calib_fit.gd`: calibration fitting (affine map in head-local degrees).
- `scripts/eye_signals.gd`: turns eye samples into events (blink, stare, glance, roll, wink, squint, ...).
- `scripts/osc_receiver.gd`: receives SteamVR's OSC messages (eyelid openness).
- `scripts/games/lane_racer.gd`: the main game (rules, HUD, traffic, jump). Its world lives in `scripts/racer/`: `racer_track.gd` (centreline with curves, the fork, the train crossing; everything is placed by distance + lateral offset), `racer_city.gd` (road, buildings, props and landmarks, built in 120 m chunks ahead of the car), `racer_cars.gd` (player car and traffic), `racer_geo.gd` (mesh helpers; merges parts into one mesh per chunk), `racer_style.gd` + `racer_shaders.gd` (the three looks: every material comes from the style, so switching look = rebuild with another style). `scripts/engine_sound.gd` is the engine. Dev: `-- --start=laneracer --racer-auto` starts the race and picks lanes itself (logs `RAMP LANE BLOCKED` if traffic ever sits in the ramp lane during the run-up). Levels are defined in `racer_level.gd` (course, seeds, world and vehicle builders, sounds, words); level 2 adds `racer_river.gd` (the river world), `racer_fish.gd` (koi and traffic) and `scripts/water_sound.gd`. Level 3 adds `racer_meadow.gd` (the meadow; it also keeps the list of mowed stretches that the bed and catnip shaders read), `racer_cats.gd` + `mow_cat.gd` (the procedural upright cat with its mower; traffic cats are animated every frame) and `scripts/mower_sound.gd`; its colours (`palette`), camera and pick zone (`camera`) and jump (`jump`) are plain data in its entry in `racer_level.gd`. Catnip cost: each lane gets one MultiMesh of 448 clumps (5 blades, 50 triangles each) per 20 m, only up to 66 m ahead (the blades sink into the bed between 40 and 60 m): 24 MultiMeshes, about 10,750 clumps (54,000 blades, 0.54 M triangles) at any time, built from 3 shared layouts (no per-frame building). A nearby cat is about 45 small meshes; beyond 95 m it is 3. Dev: add `--racer-level=2` (or 3) to start in a level without changing the saved one. Level 1 test flags: `--racer-hold=N` (the autopilot gets into lane N before the ramp's 400 m sign), `--racer-revs` (it plays manual and never shifts: smoke, then the engine blows) and `--racer-revs-shift` (it shifts a second after the smoke starts). `--racer-nojump` makes the autopilot never leap in level 2 (it then crashes into every obstacle on its way).
- `scripts/games/beat_tunnel.gd` (hidden) with `scripts/edm_synth.gd`, which renders its music stems.
- `scripts/games/funny_face.gd`: Gus. The head is a soft mesh with a spring per vertex; features ride on their nearest vertex.
- `shaders/stare_bloom.gdshader`: the bloom effect.
- `scripts/games/`: one script per game, each with `ID`, `TITLE`, `BLURB`, `start(ctx)` and `tick(delta)`; optional `stop()`, `on_button(name, hand)`, `on_button_release(name, hand)`, and constants `PASSTHROUGH`, `ENDLESS`, `HIDE_CURSOR`.
- `tools/self_tests.gd`: unit tests for calibration, eye-event detection and OSC parsing (`godot --headless --xr-mode off --path . --script res://tools/self_tests.gd`).
- `scripts/splat_backgrounds.gd`: runtime splat loading, caching and placement.
- `openxr_action_map.tres`: Godot's default controller bindings **plus** an `eye_gaze_pose` binding. Regenerate it with `tools/make_action_map.gd`.

## Not done yet
- Standalone builds that run on the Frame itself (Android or Linux arm64 export). Splats would need a much smaller budget there.
- Firefly, Laser Eyes and a front-facing redesign of Statues.
