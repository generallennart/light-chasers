extends Node3D
## Dev aid (art): a ship's room windows from outside, powered and dark, at
## the distances vision asks for. Frames: OUT_<design>_<dist>m_<on|off>.png
## xvfb-run godot --rendering-driver opengl3 --path . res://scripts/dev/window_look.tscn -- --out=/tmp/win [--design=Vanguard] [--dists=30,300]
const CombatShip := preload("res://scripts/combat/combat_ship.gd")
var out := "/tmp/win"
var design := "Vanguard"
var dists := [30.0, 300.0]
var ship: Node3D
var cam: Camera3D
var plan := []   # [time, dist, power, file]
var t := 0.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--design="):
			design = a.trim_prefix("--design=")
		elif a.begins_with("--dists="):
			dists = Array(a.trim_prefix("--dists=").split(",")).map(func(x): return float(x))
	WorldArt.build(self, {"mood": "deep", "seed": 3, "sun_dir": Vector3(0.4, 0.7, -0.6)})
	ship = CombatShip.new()
	ship.setup({"id": 1, "team": 0, "design": design, "pos": Vector3.ZERO})
	add_child(ship)
	ship.set_view_team(0)
	ship.set_process(false)
	ship.set_physics_process(false)
	var bubble = ship.get("_shield_mesh")
	if bubble:
		bubble.visible = false
	cam = Camera3D.new()
	cam.fov = 55.0
	cam.far = 100000.0
	add_child(cam)
	cam.make_current()
	var k := 0.5
	for d in dists:
		for p in [1, 0]:
			plan.append([k, d, p, "%s_%s_%dm_%s.png" % [out, design, int(d), "on" if p else "off"]])
			k += 0.8
	var wf: Array = ShipInterior.window_faces(ship)
	print("WINDOW LOOK ", design, " windows: ", wf.size())


func _process(delta: float) -> void:
	t += delta
	if plan.is_empty():
		get_tree().quit()
		return
	var p: Array = plan[0]
	var wf: Array = ShipInterior.window_faces(ship)
	var win: WindowSlots = ship.get("_win")
	if wf.is_empty() or win == null:
		get_tree().quit()
		return
	if win.force_power != p[2]:
		win.force_power = p[2]
		win.rebuild()
	var c: Vector3i = wf[0][0]
	var n := Vector3(HullSkin.DIRS[int(wf[0][1])])
	var at: Vector3 = ship.to_global(Vector3(c) * ShipInterior.TILE)
	var side := n.cross(Vector3.UP).normalized()
	cam.position = at + (n * 0.85 + side * 0.35 + Vector3.UP * 0.3).normalized() * float(p[1])
	cam.look_at(at if p[1] < 100.0 else ship.global_position, Vector3.UP)
	if t >= p[0]:
		get_viewport().get_texture().get_image().save_png(p[3])
		plan.pop_front()
