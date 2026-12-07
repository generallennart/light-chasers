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

## Controls

See `tools/HOW_TO_PLAY.txt` (shipped inside the zip).

## Developing

```
godot --path .                          # open in the editor
tools/smoke_lan.sh /path/to/godot       # headless host + client test
tools/balance_sim.sh /path/to/godot 1200 # bot battle, median time-to-kill per class
godot --path . -- --host --name=Me      # start straight into hosting
xvfb-run godot --rendering-driver opengl3 --path . -- --offline --shot=/tmp/s   # screenshots without a screen
godot --path . -- --join=192.168.1.20   # join a specific address
```

Layout: `scripts/net` networking and LAN discovery (autoload `Net`),
`scripts/game` arena and ships, `scripts/ui` menus, `tools` scripts and tests.
