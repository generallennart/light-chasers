# Light Chasers

A 3D team space game for LAN parties: 6 to 10 friends crew modular ships,
fight, board, mine and race to capture the enemy Core.

- Development plan: https://claude.ai/artifact/LMxJpDWv8FrtXcRqS3ct4o
- Engine: Godot 4.7.1, GDScript, Jolt physics

## Playing

Unzip the folder you were given, run `LightChasers`, type a name and press
**Play**. The program is the official, code-signed Godot runtime; the game
itself is `LightChasers.pck` next to it. Builds come from the **Actions** tab
(Build workflow, artifacts). If someone on
your network already has a game running you join it; otherwise you host one.

## Controls (phase 0 test arena)

| Key | Action |
| --- | --- |
| Mouse | Pitch and yaw |
| W / S | Forward / back |
| A / D | Strafe |
| Space / Ctrl | Up / down |
| Q / E | Roll |
| Esc | Free the mouse |

## Developing

```
godot --path .                          # open in the editor
tools/smoke_lan.sh /path/to/godot       # headless host + client connection test
godot --path . -- --host --name=Me      # start straight into hosting
godot --path . -- --join=192.168.1.20   # join a specific address
```

Layout: `scripts/net` networking and LAN discovery (autoload `Net`),
`scripts/game` arena and ships, `scripts/ui` menus, `tools` scripts and tests.
