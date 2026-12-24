extends Node
## Dev: stills of the giant asteroid (GiantAsteroid) from fixed places, and its
## cost beside a grey moon that fills the same view.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading --calm --my-ship=Vanguard
##      --asteroid-shots=DIR:far,near,lit,dark,beside,neck,neck_above,neck_below,cost

const AT := Vector3(6000, 400, -9000)
const LIGHT := Vector3(0.55, 0.42, 0.72)
# name -> [eye, look at] in the asteroid's own space, m
const VIEWS := {
	"far": [Vector3(6000, 3000, 18800), Vector3.ZERO],
	"near": [Vector3(500, 700, 2900), Vector3.ZERO],
	"lit": [Vector3(700, 500, 1100), Vector3(-60, 0, 0)],
	"dark3km": [Vector3(-1500, 300, -2600), Vector3.ZERO],
	"dark": [Vector3(-900, 200, -1300), Vector3(-60, 0, 0)],
	"over": [Vector3.ZERO, Vector3.ZERO],     # my ship touching the solid where the drawn ground lies deepest under it
	"out": [Vector3.ZERO, Vector3.ZERO],      # ... and where the drawn ground stands highest over the solid
	"beside": [Vector3(-150, 150, 700), Vector3(-310, 40, 300)],
	"neck": [Vector3(300, 160, 900), Vector3(85, 0, 160)],
	"neck_above": [Vector3(85, 1100, 250), Vector3(85, 0, 160)],
	"neck_below": [Vector3(-500, -350, 900), Vector3(85, 0, 160)],
}

var arena: Node
var _dir := ""
var _what: Array = []
var _cam: Camera3D
var _me: Node
var _hold: Variant = null


func _ready() -> void:
	process_priority = 999
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--asteroid-shots="):
			var v := a.trim_prefix("--asteroid-shots=").split(":")
			_dir = v[0]
			_what = Array(v[1].split(",")) if v.size() > 1 else VIEWS.keys() + ["cost"]
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _process(_d: float) -> void:
	if _cam:
		_cam.make_current()
	if _hold != null and is_instance_valid(_me):
		_me.global_transform = _hold
		_me.velocity = Vector3.ZERO


func _go() -> void:
	while _me == null:
		await get_tree().process_frame
		_me = arena.ships.get(arena._aboard())
	await get_tree().create_timer(3.0).timeout
	get_tree().root.disable_3d = false   # the split view draws into its own windows
	for c in arena.find_children("*", "CanvasLayer", true, false) + get_tree().root.find_children("*", "CanvasLayer", true, false):
		c.visible = false
	var body := GiantAsteroid.make(LIGHT)
	arena.add_child(body)
	body.global_position = AT
	_cam = Camera3D.new()
	_cam.far = 60000.0
	_cam.near = 1.0
	_cam.fov = 60.0
	arena.add_child(_cam)
	for w: String in _what:
		if w == "cost":
			await _cost(body)
			continue
		var v: Array = VIEWS[w]
		_hold = Transform3D(Basis(Vector3.UP, 0.7), AT + Vector3(0, 0, 40000))
		if w == "beside":
			var spot := _over(Vector3(-430, 60, 900), _me.radius + 45.0)
			_hold = Transform3D(Basis(Vector3.UP, -1.2), AT + spot)
			v = [spot + Vector3(35, 25, 105), spot + Vector3(-12, -8, 0)]
		elif w in ["over", "out"]:
			var worst := _worst(body, w == "over")
			var up: Vector3 = worst[1]
			var side := up.cross(Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT).normalized()
			var spot: Vector3 = worst[0] + up * _me.radius
			while GiantAsteroid.height(spot) < _me.radius:   # in the neck the other lump holds it off too
				spot += Vector3(0, spot.y, spot.z).normalized()
			_hold = Transform3D(Basis(side, up, side.cross(up)), AT + spot)
			v = [spot + side * 95.0 + up * 26.0, spot - up * 6.0] if w == "over" else [spot + Vector3(30, spot.y, spot.z).normalized() * 130.0, spot]
			print("[asteroid] %s: solid %.1f m over the drawn ground, facing the light %.2f; ship of radius %.0f m at %s, %.0f m from the solid" % [w, worst[2], up.dot(LIGHT.normalized()), _me.radius, spot, GiantAsteroid.height(spot)])
		elif w.begins_with("neck"):   # as deep as its hull goes
			var p := _over(Vector3(85, 0, 700), _me.radius)
			_hold = Transform3D(Basis(Vector3.UP, 0.0), AT + p)
			print("[asteroid] ship of radius %.0f m stands at %s" % [_me.radius, p])
		_cam.global_position = AT + (v[0] as Vector3)
		_cam.look_at(AT + (v[1] as Vector3))
		for k in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [_dir, w])
		print("[asteroid] ", w)
	get_tree().quit()


## Straight down (-z) from p to so many metres over the ground.
func _over(p: Vector3, high: float) -> Vector3:
	while GiantAsteroid.height(p) > high:
		p.z -= 1.0
	return p


## Where the solid balls and the drawn ground differ most: [place on the solid,
## the way up, metres of the solid over the ground]. most = the farthest over it.
func _worst(body: Node3D, most: bool) -> Array:
	var ground: Mesh = body.find_children("*", "MeshInstance3D", true, false)[0].mesh
	var got := []
	for f: PackedVector3Array in [ground.get_faces()]:
		for k in range(0, f.size(), 3):
			var p := (f[k] + f[k + 1] + f[k + 2]) / 3.0 * (GiantAsteroid.UNIT if f[k].length() < 10.0 else 1.0)
			var h := -GiantAsteroid.height(p)        # m the ground lies inside the solid
			if not got.is_empty() and (h <= got[2]) == most:
				continue
			var up := Vector3.ZERO                    # the nearest ball's way out
			for b in GiantAsteroid.solids(Transform3D.IDENTITY):
				if absf(p.distance_to(b[0]) - float(b[1]) + h) < 0.01:
					up = (p - (b[0] as Vector3)).normalized()
			got = [p + up * h, up, h]
	return got


## Turn by turn: empty, a grey moon, the asteroid, each filling the view from
## the same height over its ground.
func _cost(body: Node3D) -> void:
	_hold = Transform3D(Basis(), AT + Vector3(0, 0, 40000))
	var moon: Node3D
	for seed in range(1, 40):   # the grey one, neither ice nor sulphur
		moon = WorldArt.planet(430.0, seed, LIGHT, 6)
		if int(((moon.get_child(0) as MeshInstance3D).material_override as ShaderMaterial).get_shader_parameter("sort")) == 0:
			break
		moon.free()
	arena.add_child(moon)
	var eye := _over(Vector3(-290, 0, 900), 100.0)
	moon.global_position = AT + eye - Vector3(0, 0, 530)
	_cam.global_position = AT + eye
	_cam.look_at(AT + eye + Vector3.FORWARD)
	var got := {"none": [], "moon": [], "asteroid": []}
	for turn in 6:
		for what: String in got:
			moon.visible = what == "moon"
			body.visible = what == "asteroid"
			for k in 3:
				await get_tree().process_frame
			for k in 5:
				var t := Time.get_ticks_usec()
				await get_tree().process_frame
				got[what].append((Time.get_ticks_usec() - t) / 1000.0)
			if turn == 0 and what != "none":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/cost_%s.png" % [_dir, what])
	for what: String in got:
		var a: Array = got[what].slice(0, 15)
		var b: Array = got[what].slice(15)
		a.sort()
		b.sort()
		print("[asteroid] cost, quality %d, %s: %.1f and %.1f ms" % [Quality.get_level(), what, a[7], b[7]])
	moon.queue_free()
	body.visible = true
