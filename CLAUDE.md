# Frame WebXR playground

WebXR experiments that run in the Steam Frame's built-in Chromium. Stack: Vite + three.js, plain JS (no framework, no TypeScript unless asked).

## How the dev loop works
- Default: the user runs `npm run dev:https` (Vite with a self-signed cert, `--host`, port 5173) and opens `https://<pc-ip>:5173` on the headset. HTTPS makes it a secure context, so WebXR is available.
- Alternative: `npm run dev` plus `npm run tunnel` (reverse SSH tunnel), with the headset opening `http://localhost:5173`.
- Saving a file triggers a full reload in the headset. That ends any active XR session, and the user has to press "Enter VR" again. Keep changes self-contained so each reload is worth testing.

## Reading headset logs
- `src/debug.js` forwards console.log/info/warn/error and uncaught errors from the headset to the dev server.
- They go to **`logs/xr.log`**. When the user says something is broken, read that file first (start at the bottom). It includes FPS samples every 5s during XR sessions.
- Add `console.log` calls generously when debugging; they reach you through that file.

## Constraints / gotchas
- Target: Steam Frame Chromium (157+). It's an ARM64 Snapdragon device, so watch draw calls, shadow maps, post-processing and texture sizes. Aim for a steady frame rate (check the fps lines in the log).
- WebXR only works in a secure context (https or localhost). Never suggest opening the PC's LAN IP over plain http.
- Entering XR requires a user gesture (the VRButton). You can't auto-enter after reload.
- Request extra features through `optionalFeatures` (not `requiredFeatures`) so the session still starts if the Frame doesn't support one. Log what's actually granted.
- The Frame's built-in passthrough is monochrome. Don't assume `immersive-ar` or color passthrough is available; check `isSessionSupported`.
- Desktop iteration without the headset: the Immersive Web Emulator browser extension in desktop Chrome fakes an XR device.

## Eye tracking (the point of this project)
- These are eye-gaze mini games. **How the Frame's Chromium exposes eye tracking to WebXR is not documented.** `src/gaze.js` handles it defensively:
  - It looks for an XRInputSource with `targetRayMode === 'gaze'`. If that source's ray deviates more than 3° from the head's forward direction, it's treated as real eye tracking (`gaze.source === 'eyes'`).
  - Otherwise it falls back to head gaze (`'head'`). On desktop it uses the mouse (`'mouse'`).
  - It also records `transient-pointer` selectstart rays (Vision Pro style "look + pinch").
- On session start it logs `[gaze] ...` lines: enabledFeatures, every input source (mode/handedness/profiles), and `EYE TRACKING CONFIRMED` if eyes are detected. **Check logs/xr.log for these first** whenever eye tracking is in question, and update gaze.js to match whatever the Frame actually reports.
- Games must work with head gaze too, so never assume `'eyes'`. Use `gaze.isLookingAt(pos, radius, toleranceDeg)` (angle-based, forgiving) rather than raycasts. Eye trackers are only accurate to about 1-2°.
- Eye data is smoothed with a One Euro filter in gaze.js; tune `minCutoff`/`beta` there if the cursor is jittery or laggy.

## Layout
- `src/main.js`: scene, gaze-driven menu (dwell 1s or look+trigger), game manager, HUD, desktop controls. Dev-only `window.__eye` hook for tests.
- `src/gaze.js`: gaze provider (eyes / head / mouse), smoothing, `isLookingAt`, `angleTo`.
- `src/ui.js`: canvas text panels, dwell ring, gaze cursor, `placeAround(obj, center, yaw, pitch, dist)`, best scores (localStorage).
- `src/sfx.js`: synthesized WebAudio sound effects (no assets).
- `src/games/*.js`: one file per game. Each exports `{ id, title, blurb, create(ctx) }`. `create` returns `{ update(dt), dispose?() }`.
  `ctx = { root, gaze, sfx, hud(text), finish(score, detail) }`. Add objects to `root` (it's removed when the game ends). Register new games in the `GAMES` array in main.js.
  - `orbPop.js`: dwell to pop orbs. `firefly.js`: smooth pursuit. `laserEyes.js`: gaze burns incoming drones. `statues.js`: they move only when unseen (360°).
- `src/debug.js`: log forwarding (keep it imported first in main.js)
- `vite.config.js`: log bridge plugin + optional HTTPS (`npm run dev:https`)

## Controls
- Headset: look at things (dwell selects). Trigger = select the card you're looking at instantly. Grip/squeeze = back to menu.
- Desktop: mouse = gaze, click = select, A/D or arrows = turn, Esc = menu, C = toggle cursor.
