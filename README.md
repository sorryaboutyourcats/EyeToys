# SteamFrameEyes

> **Eye tracking lives in the Godot version: see [`godot/README.md`](godot/README.md).** Testing showed the Frame's browser doesn't pass eye-gaze data to WebXR, so the browser version below only works with head gaze.

## Browser (WebXR) version

Eye-gaze mini games for the Steam Frame's Chromium, plus a quick dev loop for building them on your PC.

| Game | What your eyes do |
|---|---|
| **Orb Pop** | Look at an orb until its ring fills to pop it. 45 s, with combos. |
| **Firefly** | Keep your eyes on a firefly that drifts, speeds up and jumps (smooth pursuit). |
| **Laser Eyes** | Your gaze is a laser. Stare down drones before they reach you. |
| **Statues** | They only move when you aren't looking. They come from behind too. |

Everything is gaze-driven, menus included. Look at a card for 1 second, or look at it and pull the trigger. Squeeze grip to return to the menu.

**Eye tracking vs head gaze:** the menu shows which gaze source is active. If the Frame's browser exposes eye gaze to WebXR, it says **EYE TRACKING**. Otherwise the games fall back to head direction and still play. The first session writes `[gaze]` lines to `logs/xr.log` describing exactly what the headset reports.

## One-time setup
1. On the Frame, turn on Developer Mode, set a password, and use the SteamOS beta (WebXR needs 0.5.7+ / Chromium 157+).
2. On the PC: `npm install`
3. Optional, so you aren't asked for a password every time: `ssh-copy-id steamos@frame`

## Every session (simplest: HTTPS, one terminal)
WebXR only runs on secure pages (`https://` or `localhost`). Plain `http://<pc-ip>` loads, but Enter VR won't work. So serve over HTTPS:

```
npm run dev:https
```
Open the `Network:` address Vite prints (e.g. `https://192.168.1.50:5173`) in the headset's Chromium. Accept the self-signed certificate warning once (Advanced → Proceed), then press **Enter VR**.

Saving a file reloads the headset page (press Enter VR again). Headset console output shows up in the terminal and in `logs/xr.log`, which Claude Code knows to read.

## Alternative: SSH tunnel (no certificate warning)
Run `npm run dev` in one terminal and `npm run tunnel` in another (`npm run tunnel -- <headset-ip>` if the headset isn't reachable as `frame`; works in PowerShell too). Then open **http://localhost:5173** on the headset. Don't use the IP address here: the tunnel makes the headset's own `localhost` point at your PC.

## Desktop testing
Open http://localhost:5173 in a desktop browser. Mouse = gaze, click = select, A/D = turn, Esc = menu, C = toggle cursor.

## Last resort: Chrome flag
- **Chrome flag:** in the headset, open `chrome://flags`, enable "Insecure origins treated as secure" and add `http://<pc-ip>:5173`. Then run `npx vite --host`.
