# Cheeky Chase

A cartoon party game for up to 5 players: run around the Old Campus Rec Club and tag the
other players with a cheeky one-finger poke from behind. Most tags when the clock runs out wins.
Adults-only, non-sexual slapstick humour.

Made with **Godot 4.7** (GDScript) and **Blender 5.1** (Python build scripts).

## What's in this repository

| Folder | Contents |
|---|---|
| `game/` | The Godot project: scenes, scripts, shaders, and the assets the game uses |
| `blender/scripts/` | Python scripts that generate the characters, arena and items in Blender |
| `blender/source/` | Blender source files for the current cast, arena and animations |
| `server/` | `gateway.js` (static web host + WebSocket proxy), Dockerfile and Fly.io config |
| `tools/` | PowerShell/Python helpers for building and fetching assets |
| `render.yaml` | Render.com blueprint for hosting the web build and game server together |

Built programs (Windows, web, Linux server) are not stored here. Build them as shown below.

## Building

1. Install Godot 4.7.2 and its export templates.
2. Open `game/project.godot` in Godot once so it imports the assets.
3. Export with the presets in `game/export_presets.cfg`:
   - **Windows Desktop**: the desktop game
   - **Web**: the browser version (WebGL 2, no threads, so no special server headers needed)
   - **LinuxServer**: the headless room server

   On Windows, `tools/build_all.ps1` does all three (it expects Godot under `_tools/godot/`).

## Playing online

Online rooms need the room server running somewhere that keeps a program alive.
`server/gateway.js` serves the web build and forwards `/ws` to the Godot server, so one host
gives friends a single link. The Dockerfile, `server/fly.toml` and `render.yaml` set this up.
Static-only hosts (such as Vercel or GitHub Pages) can serve the web build for offline practice
against bots, but not online rooms on their own.

## Credits and licences

- Character rig, animations and kit models: Quaternius (CC0)
- Textures: Poly Haven and ambientCG (CC0)
- Sound effects: Kenney (CC0), plus effects synthesized for this project
- Fonts: Google Fonts (SIL Open Font License 1.1; Permanent Marker under Apache 2.0)
- Music: Kevin MacLeod (incompetech.com), licensed under Creative Commons: By Attribution 4.0
- Engine: Godot Engine (MIT)

The full list, with the exact music attributions, is in [`game/CREDITS.txt`](game/CREDITS.txt)
and on the in-game Credits screen.

The project's own code and original assets have no licence file yet, so all rights are reserved
by default until one is added.
