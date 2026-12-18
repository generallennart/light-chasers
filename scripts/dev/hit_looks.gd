extends Node3D
## Dev aid (art): each weapon family's hull hit on a real ship, side by side
## in time, for judging at a distance. Saves one frame per family at its
## peak and one ~0.6 s later.
## xvfb-run godot --rendering-driver opengl3 --path . res://scripts/dev/hit_looks.tscn -- --dist=200 --out=/tmp/hits
const CombatShip := preload("res://scripts/combat/combat_ship.gd")
var out := "/tmp/hits"
var dist := 200.0
var ship: Node3D
var cam: Camera3D
var t := 0.0
var plan := [[0.6, "laser", 40.0], [2.6, "cannon", 120.0], [4.6, "missile", 200.0], [6.6, "laser_l", 180.0], [8.6, "cannon_l", 720.0]]
var shots := []
var ripple: ShaderMaterial = null   # --ripple: the shield-hit ripple
var jump := false   # --jump: ramp the jump charge instead of hits
var wave := false   # --wave: the breakup energy wave, seen from above
var arrive := false # --arrive: the jump-arrival flash on your own ship (QA r11 white-out); record with --write-movie


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dist="):
			dist = float(a.trim_prefix("--dist="))
		elif a == "--ripple":
			plan = []
			var sh := Shader.new()
			sh.code = load("res://scripts/clarity/clarity_fx.gd").RIPPLE_SHADER
			ripple = ShaderMaterial.new()
			ripple.shader = sh
			ripple.set_shader_parameter("seed", 7.0)
		elif a == "--wave":
			wave = true
			plan = []
		elif a == "--arrive":
			arrive = true
			plan = []
		elif a == "--jump":
			jump = true
			plan = []
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	WorldArt.build(self, {"mood": "deep", "seed": 3, "sun_dir": Vector3(0.4, 0.7, -0.6)})
	ship = CombatShip.new()
	ship.setup({"id": 1, "team": 1, "design": "Ranger", "pos": Vector3.ZERO})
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
	cam.position = Vector3(0.45, 0.35, 1.0).normalized() * dist
	cam.look_at(Vector3.ZERO, Vector3.UP)
	if wave:
		cam.position = Vector3(0.0, dist, dist * 0.25)
		cam.look_at(Vector3.ZERO, Vector3.FORWARD)
		ArtFx.energy_wave(self, Vector3.ZERO, Vector3.UP, 60.0, 1.6, 0.5, 1.0)
		for f in [0.1, 0.25, 0.45, 0.7]:
			shots.append([0.5 + f * 1.6, "%s_wave_%d.png" % [out, int(f * 100)]])
	cam.make_current()
	if ripple:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(18, 18)
		q.mesh = qm
		q.material_override = ripple
		add_child(q)
		q.position = cam.position.normalized() * 14.0
		q.look_at(cam.position, Vector3.UP)
		for f in [0.1, 0.3, 0.55, 0.8]:
			shots.append([1.0 + f * 2.0, "%s_ripple_%d.png" % [out, int(f * 100)]])
	if jump:
		for f in [0.3, 0.7, 0.9, 0.97]:
			shots.append([0.5 + f * 6.0, "%s_jump_%d.png" % [out, int(f * 100)]])
	for p in plan:
		shots.append([p[0] + 0.12, "%s_%s_a.png" % [out, p[1]]])
		shots.append([p[0] + 0.7, "%s_%s_b.png" % [out, p[1]]])


func _process(delta: float) -> void:
	t += delta
	if ripple:
		ripple.set_shader_parameter("t", clampf((t - 1.0) / 2.0, 0.0, 1.0))
		if t > 3.2:
			get_tree().quit()
	if wave and t > 2.3:
		get_tree().quit()
	if arrive:
		if t - delta < 1.0 and t >= 1.0:
			# galaxy._jump_flash at the arrival point = your ship's centre
			ArtFx.impact_flash(self, Vector3.ZERO, Color("9fd8ff"), 40.0 * 1.3, 0.8, 0.0)
		for f in [1.05, 1.2, 1.4, 1.7]:
			if t - delta < f and t >= f:
				get_viewport().get_texture().get_image().save_png("%s_arrive_%d.png" % [out, int(f * 100)])
		if t > 2.5:
			get_tree().quit()
	if jump:
		ship.set("jump_charge", clampf((t - 0.5) / 6.0, 0.0, 0.999))
		if t > 6.6:
			get_tree().quit()
	for p in plan:
		if t - delta < p[0] and t >= p[0]:
			var r: float = ship.get("radius") if ship.get("radius") else 10.0
			var at := Vector3(0.45, 0.35, 1.0).normalized() * r * 0.55
			ArtFx.hull_hit(self, at, at, p[1], p[2], Color("ff5a3c"), 1.0, p[2] > 300.0)
			HullDamage.of(ship).add_hit(at, 3.0)
	for s in shots:
		if t - delta < s[0] and t >= s[0]:
			get_viewport().get_texture().get_image().save_png(s[1])
	if t > 9.8:
		get_tree().quit()
