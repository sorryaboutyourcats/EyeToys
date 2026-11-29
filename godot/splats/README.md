# Splat backgrounds

Drop Gaussian splat files here (`.ply`, `.compressed.ply`, `.sog`, `.splat`), then in the game look at the **Background** card (or press **B** on desktop) to cycle through them.

Where to get them: open a scene on https://superspl.at/, and if its creator allowed downloads, download it (or open it in the SuperSplat editor and use File → Export → PLY / SOG). Check the scene's license before sharing builds that include it. `.spz` isn't supported yet.

This folder has a `.gdignore`, so Godot's editor doesn't try to import big files. The game reads them directly at runtime. The first load of each file is slow (it's decoded and cached); later loads are quick.

Exported builds also look in a `splats/` folder next to the game executable, and in the user data folder, whose path is printed in the log at startup.

## Performance
Splat count drives frame rate. As a rough guide for VR, stay under about 1–1.5 million splats. In SuperSplat you can crop away distant junk and delete splats before exporting.

## Placement
By default the splat's centre is put 1.5 m above the floor, around you. If a scene ends up sideways, too big, or offset, add a JSON file with the same name, e.g. `garden.ply.json`:

```json
{ "position": [0, 1.5, 0], "rotation_deg": [0, 90, 0], "scale": 1.0 }
```
