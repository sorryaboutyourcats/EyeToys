<p align="center">
  <img src="itch_assets/banner_960x250.png" alt="EyeToys — Steam Frame Eye-Tracking Experiments" width="840">
</p>

<h1 align="center">EyeToys</h1>

<p align="center">
  <strong>Hands-free VR mini-games controlled only with your eyes — built in Godot 4.7 for the Steam Frame.</strong><br>
  Uses OpenXR eye gaze (<code>XR_EXT_eye_gaze_interaction</code>) and Steam Link OSC eyelid tracking, plus full desktop mouse/keyboard support.
</p>

<p align="center">
  <a href="https://sorryaboutyourcats.itch.io/eyetoys"><strong>Play Prebuilt Windows &amp; Linux Builds on itch.io</strong></a> ·
  <a href="godot/README.md"><strong>Godot Dev Notes</strong></a> ·
  <a href="leaderboard/README.md"><strong>Leaderboard Backend</strong></a>
</p>

---

## Screenshots

| **Lane Racer — Night City** | **Lane Racer — Koi River** |
| :---: | :---: |
| <img src="itch_assets/screenshot_01_city_racer.png" alt="Lane Racer Night City" width="460"> | <img src="itch_assets/screenshot_02_koi_river.png" alt="Lane Racer Koi River" width="460"> |
| **Lane Racer — Catnip Meadow** | **Funny Face — Gus** |
| <img src="itch_assets/screenshot_03_catnip_meadow.png" alt="Lane Racer Catnip Meadow" width="460"> | <img src="itch_assets/screenshot_04_funny_face.png" alt="Funny Face Gus" width="460"> |

---

## What's Included

EyeToys launches into a **Windows XP Bliss** gaze-driven hub (with Dark/Light theme in Options, interactive gaze-parted grass when minimized, and a live gaze-source readout):

### Main Games
- **Lane Racer** — Eyes-only endless arcade racing across three distinct courses, with deterministic traffic per level, gaze initials keyboard, and **dual local + global leaderboards** (eye-tracked VR runs only on the World board):
  - **Level 1 — Night City:** Open eyes = gas, squint = ease off, close both eyes = brake, look at the road ahead to switch lanes (look far ahead to lock), **left wink** = honk cars with green roof bars out of your way, and optional **manual shifting** with **right wink** (shift in the green zone or risk overheating on the limiter). Supports **RAIN**, **CEL**, and **PS1** visual styles.
  - **Level 2 — Koi River:** Sumi-e ink-wash river where the koi paints a persistent brush stroke on the water, splits `3 + 1` around a rocky island, and uses **left wink** to leap over log/rock barriers and slower fish.
  - **Level 3 — Catnip Meadow:** Cats pushing mowers through catnip beds (which regrow into double-value baby catnip after 1 second), with **left wink** for a speed boost.
- **Funny Face** — Meet Gus, a stretchy spring-physics cartoon face that mirrors your head orientation, gaze direction, and blinks in real time (and can also be grabbed with triggers).

### Calibration & Eye-Tracking Experiments
- **Calibrate** — 9-point (`3 × 3`) affine head-local gaze calibration saved locally to `user://gaze_calibration.cfg` (toggleable in Options).
- **Tests submenu:**
  - **Gaze Test** — Measures average tracking error in degrees and directional lean.
  - **Orb Pop** — Dwell-to-pop target orbs.
  - **Fire & Ice Panda** — Eyes-only target + element selection: look at a target and **left wink = Fire**, **right wink = Ice** (blinks do nothing).
  - **Stare Bloom** — Gaze-driven blooms with an eye trail over OpenXR alpha-blend passthrough (when offered by the runtime).
- **Hidden prototypes** (launch via CLI flags): `-- --start=beattunnel` (gaze/head-nod procedural EDM rhythm tunnel) and `-- --start=eyereader` (live eyelid OSC & eye-event inspector).

---

## Controls

| Action | VR Headset (Eyes-Only) | Desktop Mode |
|---|---|---|
| **Menu / Buttons** | Dwell (`~1.3–1.6 s`) or look + trigger | Mouse hover + click (or dwell) |
| **Gas / Squint / Brake** | Eyes open = gas · Squint = ease off · Both closed = brake | Auto gas · `S` = squint · `Space` = brake |
| **Lane Steering** | Look into the lane-pick zone ahead (look far ahead to lock) | Mouse cursor in lane-pick zone |
| **Horn / Leap / Boost** | **Left wink** (Level 1 / 2 / 3) | `H` (dev key) or **Left wink** via OSC |
| **Shift Up (Manual)** | **Right wink** (Level 1 Manual) | `G` |
| **Turn / Extras** | Head tracking | `A` / `D` turn · `C` cursor · `B` cycle splats |
| **Return to Menu** | **Hold both thumbsticks clicked in (`0.6 s`)** or Exit card | `Esc` or Exit card |

---

## Quick Start

### Option 1: Play Prebuilt Builds
Download the latest **Windows** or **Linux (`x86_64`)** build from itch.io:
- **itch.io:** https://sorryaboutyourcats.itch.io/eyetoys

> **Note:** EyeToys runs on your PC (Vulkan GPU required) and streams to the Steam Frame via **SteamVR / Steam Link** — it is not a standalone headset binary. No headset? It automatically runs in desktop mouse/keyboard mode and can hot-switch to VR once SteamVR starts.

### Option 2: Run from Source (Godot 4.7)
1. Install **Godot 4.7** (Standard edition, not .NET) from [godotengine.org](https://godotengine.org/download).
2. Connect your Steam Frame to SteamVR / Steam Link:
   - Set **SteamVR as your active OpenXR runtime** (*SteamVR Settings → OpenXR*).
   - Enable sharing **eye-tracking data** with PC apps in SteamVR / Steam Link settings.
   - Enable **OSC** in SteamVR / Steam Link settings for eyelid tracking (port `9000` default, or `9015` when set to Custom).
3. Open Godot → **Import** → select `godot/project.godot`, then press **F5**.

### Headless Tests & Shortcuts
Run unit tests (calibration fit, eye-signal detection, OSC parsing, wink detector, leaderboards):
```powershell
godot --headless --xr-mode off --path godot --script res://tools/self_tests.gd
```
Run full automated smoke test or jump straight into a specific game/level:
```powershell
godot --headless --xr-mode off --path godot -- --autotest
godot --path godot -- --start=laneracer --racer-level=2
```

---

## How Eye & Eyelid Tracking Works
- **OpenXR Gaze:** Uses `XR_EXT_eye_gaze_interaction` bound to `/user/eyes_ext` (`eye_gaze_pose` in [`godot/openxr_action_map.tres`](godot/openxr_action_map.tres)), with automatic fallback to head gaze (VR) or mouse cursor (desktop).
- **Steam Link OSC Eyelids:** [`godot/scripts/osc_receiver.gd`](godot/scripts/osc_receiver.gd) listens on UDP ports `9000` and `9015` for SteamVR / Steam Link eyelid parameters (`/sl/xrfb/facew/EyesClosedL/R`, `/avatar/parameters/LeftEyeLid`/`RightEyeLid`, `LidTightenerL/R`, `UpperLidRaiserL/R`).
- **Blink-Safe Wink Detector:** [`LaneRacer.step_wink`](godot/scripts/games/lane_racer.gd) requires eye asymmetry + hold time and enforces a post-blink veto + reopen re-arm so normal blinks, squints, or droopy eyelids don't spam winks.
- **Passthrough & Splats:** Opt-in OpenXR alpha-blend passthrough (`Stare Bloom`) and runtime Gaussian splat background loading (`.ply` / `.compressed.ply` / `.sog` / `.splat` dropped in `godot/splats/`) via the Raster backend of `gdgs`.

---

## Repository Layout

- **`godot/`** — Main Godot 4.7 + OpenXR application ([technical README](godot/README.md)).
- **`leaderboard/`** — Cloudflare Workers + D1 backend powering the global Lane Racer dual leaderboards ([deployment & moderation guide](leaderboard/README.md)).
- **`itch_assets/`** — Store banner, cover art, and 1080p screenshots.
- **`src/` & `index.html`** — Early Steam Frame Chromium **WebXR prototype** kept for reference (testing showed Chromium on the Frame did not expose eye gaze to WebXR, so development moved to Godot + OpenXR).

---

## Credits & Third-Party Assets
- **Godot Gaussian Splatting (`gdgs`)** by ReconWorldLab (`godot/addons/gdgs`) — MIT License.
- **Comic Neue** (`godot/assets/fonts/ComicNeue-Bold.ttf`) — SIL Open Font License 1.1.
