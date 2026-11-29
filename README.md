# Frame WebXR: Eye Games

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

## Every session
Terminal 1:
```
npm run dev
```
Terminal 2:
```
npm run tunnel
```
(If the headset isn't reachable as `frame`, use `FRAME_HOST=192.168.x.x npm run tunnel`.)

In the headset's Chromium, open **http://localhost:5173** and press **Enter VR**.

Run `claude` in this folder and ask for changes. The headset reloads when you save, so press Enter VR again. Headset console output shows up in terminal 1 and in `logs/xr.log`, which Claude Code knows to read.

## Desktop testing
Open http://localhost:5173 in a desktop browser. Mouse = gaze, click = select, A/D = turn, Esc = menu, C = toggle cursor.

## If the tunnel doesn't work
- **HTTPS:** run `npm run dev:https`, open `https://<pc-ip>:5173` in the headset and accept the certificate warning once.
- **Chrome flag:** in the headset, open `chrome://flags`, enable "Insecure origins treated as secure" and add `http://<pc-ip>:5173`. Then run `npx vite --host`.
