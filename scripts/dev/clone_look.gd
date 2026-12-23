extends Node3D
## Dev aid (art): the clone tank on a ship from outside, in every state, at the
## distances vision asks for. Frames: OUT_<design>_t<team>_<dist>m_<state>.png
## xvfb-run godot --rendering-driver opengl3 --path . res://scripts/dev/clone_look.tscn -- --out=/tmp/ct
##   [--designs=Dart,Ranger] [--teams=0,1] [--dists=20,150,400] [--states=idle,forming,broken] [--view=x,y,z] [--spots]
const Designs := preload("res://scripts/combat/designs.gd")
const CombatShip := preload("res://scripts/combat/combat_ship.gd")
var opt := {"out": "/tmp/ct", "designs": "Dart,Ranger", "teams": "0,1", "dists": "20,150,400",
	"states": "idle,forming,broken", "view": "0.75,0.45,0.85"}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		if kv.size() == 2 and opt.has(kv[0]):
			opt[kv[0]] = kv[1]
	if "--spots" in OS.get_cmdline_user_args():
		_spots()
		return
	WorldArt.build(self, {"mood": "deep", "seed": 3, "sun_dir": Vector3(0.4, 0.7, 0.6)})
	var cam := Camera3D.new()
	cam.fov = 55.0
	cam.far = 100000.0
	add_child(cam)
	cam.make_current()
	var v: PackedStringArray = opt.view.split(",")
	var dir := Vector3(float(v[0]), float(v[1]), float(v[2])).normalized()
	for d in opt.designs.split(","):
		for tm in opt.teams.split(","):
			var ship := _ship(d, int(tm))
			var tank: CloneTank = ship.get("_tank")
			for i in 10:
				await get_tree().process_frame
			for st in opt.states.split(","):
				if tank:
					tank.set_state(st != "broken", 0.6 if st in ["forming"] else -1.0, st != "noenergy")
					tank.visible = st != "none"
				for m in opt.dists.split(","):
					var at: Vector3 = tank.global_position if tank and float(m) < 60.0 else ship.global_position
					cam.position = at + dir * float(m)
					cam.look_at(at, Vector3.UP)
					for i in 3:
						await get_tree().process_frame
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png("%s_%s_t%s_%sm_%s.png" % [opt.out, d, tm, m, st])
			ship.queue_free()
			await get_tree().process_frame
	get_tree().quit()


func _ship(design: String, team: int) -> Node3D:
	var ship := CombatShip.new()
	ship.clone_cockpit = true
	ship.setup({"id": 1, "team": team, "design": design, "pos": Vector3.ZERO})
	add_child(ship)
	ship.set_view_team(0)
	ship.set_process(false)
	ship.set_physics_process(false)
	for k in ["_shield_mesh", "_tag"]:
		if ship.get(k):
			ship.get(k).visible = false
	return ship


## Where the tank lands on every preset.
func _spots() -> void:
	for d in Designs.ORDER:
		var ship := _ship(d, 0)
		var sp := CloneTank.spot(ship)
		print("SPOT ", d, " ", sp.get("dir", "NONE"), " cell ", sp.get("cell", ""), " x", sp.get("scale", 0))
		ship.free()
	get_tree().quit()
