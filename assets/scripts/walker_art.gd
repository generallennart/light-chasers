class_name WalkerArt
extends RefCounted
## The drones that roll out of a bay (specs/crewmate-look-plan.md, vision 29 Dec):
## plainly machines, no head, arm or leg, nothing upright on two feet; people
## alone have those. Told apart by shape and in grey.
##   mend   a tool box on two belts, a tank, a nozzle
##   watch  a dark wedge on four rollers, a barrel on top
## Models: make_drones.py. Same origin as a crew figure (body centre 0.9 m
## over the floor, -Z ahead).
##   var f := WalkerArt.figure(team, "mend")
##   WalkerArt.pose(f, "walk" | "stand" | "mend" | "breach" | "fire" | "aim"
##                     | "shoot" | "off", seconds, metres walked, delta)

const FLOOR := -0.9
const PATH := "res://assets/models/crew/drone_%s.glb"
const HULL := {"mend": -0.62, "watch": -0.66}      # the middle of its body, from the origin
const WHEEL := {"mend": 0.1, "watch": 0.11}        # radius: how fast they turn
const SIDES := {"mend": [Vector3(-0.3, -0.18, 0), Vector3(0.3, -0.18, 0)],
	"watch": [Vector3(-0.2, -0.13, -0.28), Vector3(0.2, -0.13, -0.28), Vector3(-0.2, -0.13, 0.28), Vector3(0.2, -0.13, 0.28)]}
const BLEND := 0.18                             # s from one posture to the next

static var _meshes := {}


static func _load(kind: String) -> Dictionary:
	if not _meshes.has(kind):
		_meshes[kind] = {}
		var sc: Node = (load(PATH % kind) as PackedScene).instantiate()
		for n in sc.find_children("*", "MeshInstance3D", true, false):
			_meshes[kind][str(n.name)] = n.mesh
		sc.free()
	return _meshes[kind]


static func figure(team: int, kind: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Drone"
	var suit := StandardMaterial3D.new()
	suit.vertex_color_use_as_albedo = true
	suit.albedo_color = Color(0.6, 0.6, 0.6).lerp(Clarity.hull(team), 0.12)
	suit.roughness = 0.6
	suit.metallic = 0.25
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.03, 0.04, 0.05)
	glass.roughness = 0.12
	glass.metallic = 0.5
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.05, 0.055, 0.06)
	dark.roughness = 0.5
	var mats := {"": suit, "__p": Art.body_material(Clarity.hull(team)), "__g": Art.glow_material(team), "__v": glass}
	var ink := CrewArt._ink(team)
	var meshes := _load(kind)
	var lights: Array[MeshInstance3D] = []
	var put := func(part: String, label: String, under: Node3D) -> Node3D:
		var node := Node3D.new()
		node.name = label
		under.add_child(node)
		for suf in ["", "__p", "__g", "__v"]:
			if not meshes.has(part + suf):
				continue
			var mi := MeshInstance3D.new()
			mi.name = "m" + suf
			mi.mesh = meshes[part + suf]
			mi.material_override = mats[suf]
			node.add_child(mi)
			if suf in ["", "__p"]:
				CrewArt._outline(mi, ink, 0.014)
			if suf == "__g":
				lights.append(mi)
		return node
	var body: Node3D = put.call("body", "Body", root)
	var e: Node3D = put.call("eye", "Eye", body)
	var under: Array = SIDES[kind]
	for k in under.size():
		put.call("belt" if kind == "mend" else "wheel", "Wheel%d" % k, root)
	if kind == "mend":
		e.position = Vector3(-0.09, -0.02, -0.33)
		var tool: Node3D = put.call("tool", "Tool", body)
		(put.call("tip", "Tip", tool) as Node3D).position.z = -0.43
	else:
		e.position = Vector3(0, -0.07, -0.43)
		var gun: Node3D = put.call("gun", "Gun", body)
		gun.position = Vector3(0, 0.43, 0.06)
		var barrel: Node3D = put.call("barrel", "Barrel", gun)
		(put.call("tip", "Tip", barrel) as Node3D).position.z = -0.38
		var beam := SpotLight3D.new()   # its lamp: goes sharp on whoever it has seen
		beam.name = "Beam"
		beam.light_color = Clarity.glow(team).lerp(Color.WHITE, 0.4)
		beam.spot_range = 9.0
		beam.visible = false
		e.add_child(beam)
	root.set_meta("kind", kind)
	root.set_meta("lights", lights)
	root.set_meta("glow", mats["__g"])
	root.set_meta("dark", dark)
	root.set_meta("lit", true)
	root.set_meta("now", {})
	pose(root, "stand", 0.0, 0.0, 1.0)
	RoomLook.in_shade_too(root)
	return root


## Slides a number of this figure towards its new value, so postures blend.
static func _to(now: Dictionary, k: String, v: float, delta: float) -> float:
	now[k] = move_toward(float(now.get(k, v)), v, delta / BLEND)
	return smoothstep(0.0, 1.0, float(now[k]))


## `gone` = metres walked so far: the wheels turn by the way made, not by time.
## going: it rolls although the state says something else (a watch drone
## that drives and aims).
static func pose(fig: Node3D, state: String, t: float, gone: float, delta: float, going := false) -> void:
	var now: Dictionary = fig.get_meta("now")
	var kind: String = fig.get_meta("kind")
	if state == "fold":      # in its nest: asleep, limbs drawn in (BayRack bakes this once)
		_fold(fig, kind)
		return
	var off := _to(now, "off", 1.0 if state == "off" else 0.0, delta * 0.45)
	var walk := _to(now, "walk", 1.0 if state == "walk" or (going and state != "off") else 0.0, delta)
	var lit := state != "off"
	if lit != fig.get_meta("lit"):
		fig.set_meta("lit", lit)
		for mi: MeshInstance3D in fig.get_meta("lights"):
			mi.material_override = fig.get_meta("glow" if lit else "dark")
	var body: Node3D = fig.get_node("Body")
	# It leans back a little when it sets off, forward when it stops; without
	# power it sinks onto its belly, a corner first.
	var pull := walk - float(now.get("was", walk))
	now["was"] = walk
	now["lean"] = lerpf(float(now.get("lean", 0.0)), clampf(pull / maxf(delta, 0.001) * 0.014, -0.08, 0.08), minf(1.0, delta * 9.0))
	body.position = Vector3(0, float(HULL[kind]) + 0.008 * sin(gone * 9.0) * walk - 0.06 * off, 0)
	body.rotation = Vector3(float(now.lean) + 0.05 * off, 0, 0.09 * off)
	_wheels(fig, kind, gone)
	if kind == "mend":
		_mend(fig, now, state, t, off, delta)
	else:
		_watch(fig, now, state, t, walk, off, delta)


static func _wheels(fig: Node3D, kind: String, gone: float) -> void:
	var under: Array = SIDES[kind]
	for k in under.size():
		var w: Node3D = fig.get_node("Wheel%d" % k)
		w.position = Vector3(0, HULL[kind], 0) + under[k]
		if kind == "watch":
			w.rotation.x = -fposmod(gone / float(WHEEL[kind]), TAU)


static func _fold(fig: Node3D, kind: String) -> void:
	for mi: MeshInstance3D in fig.get_meta("lights"):
		mi.material_override = fig.get_meta("dark")
	fig.get_node("Body").transform = Transform3D.IDENTITY
	var under: Array = SIDES[kind]
	for k in under.size():
		(fig.get_node("Wheel%d" % k) as Node3D).transform = Transform3D(Basis.IDENTITY, under[k])
	if kind == "watch":   # its gun down on its back, the barrel drawn in
		(fig.get_node("Body/Gun") as Node3D).position.y = 0.3
		(fig.get_node("Body/Gun/Barrel") as Node3D).position.z = -0.02
		(fig.get_node("Body/Gun/Barrel/Tip") as Node3D).visible = false
		return
	(fig.get_node("Body/Tool") as Node3D).transform = Transform3D(Basis.IDENTITY, Vector3(0.1, 0.2, -0.02))
	(fig.get_node("Body/Tool/Tip") as Node3D).scale = Vector3.ONE * 0.45


static func _mend(fig: Node3D, now: Dictionary, state: String, t: float, off: float, delta: float) -> void:
	var work := _to(now, "work", 1.0 if state in ["mend", "breach", "fire"] else 0.0, delta)
	var tool: Node3D = fig.get_node("Body/Tool")   # at work it comes forward, rises and sweeps
	tool.position = Vector3(0.1, lerpf(0.21, 0.27, work), lerpf(-0.02, -0.2, work))
	tool.rotation = Vector3(0.5 * work + 0.1 * sin(t * 3.1) * work - 0.3 * off, 0.22 * sin(t * 2.3) * work, 0)
	(tool.get_node("Tip") as Node3D).scale = Vector3.ONE * lerpf(0.45, 1.25, work)
	_stream(fig, "Sparks", state in ["mend", "breach"])
	_stream(fig, "Cloud", state == "fire")


## What comes out of its nozzle: sparks as when crew repair, or a cloud.
static func _stream(fig: Node3D, which: String, on: bool) -> void:
	var tip: Node3D = fig.get_node("Body/Tool/Tip")
	var p := tip.get_node_or_null(which) as CPUParticles3D
	if p == null:
		if not on or not fig.is_inside_tree():
			return
		p = RoomArt.work_sparks() if which == "Sparks" else _cloud()
		p.name = which
		tip.add_child(p)
	p.emitting = on


static func _cloud() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.09
	ball.height = 0.18
	ball.radial_segments = 8
	ball.rings = 4
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.9, 0.95, 1.0)
	ball.material = m
	p.mesh = ball
	p.amount = 26
	p.lifetime = 0.7
	p.direction = Vector3(0, 0, -1)      # out of the nozzle
	p.spread = 14.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 1.2
	p.initial_velocity_max = 1.9
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.4))
	grow.add_point(Vector2(1, 2.4))
	grow.max_value = 3.0
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.55))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = fade
	return p


## Shot to pieces: its gun, wheels and body drop where it stood, lie there for three
## seconds and sink away. No fire and no scorch: that would read as damage to
## the ship.
static func fall_apart(fig: Node3D) -> void:
	for mi: MeshInstance3D in fig.get_meta("lights"):
		mi.material_override = fig.get_meta("dark")
	for q in fig.find_children("*", "CPUParticles3D", true, false):
		(q as CPUParticles3D).emitting = false
	for loose in ["Gun", "Tool"]:
		var part := fig.get_node_or_null("Body/" + loose) as Node3D
		if part != null:
			var at: Transform3D = (fig.get_node("Body") as Node3D).transform * part.transform
			part.get_parent().remove_child(part)
			fig.add_child(part)
			part.transform = at
	var n := 0
	for part: Node3D in fig.get_children():
		n += 1
		var rnd := fmod(n * 0.618, 1.0)
		var a := rnd * TAU
		var from := part.transform
		var rest := Vector3(from.origin.x + cos(a) * (0.15 + 0.35 * rnd), FLOOR + (0.18 if part.name == "Body" else 0.05), from.origin.z + sin(a) * (0.15 + 0.35 * rnd))
		var lie := Basis.from_euler(Vector3(0.25, rnd * 2.0, 0.3) if part.name == "Body" else Vector3(PI / 2.0, a, 0)).orthonormalized()
		var hop := 0.25 + 0.35 * rnd
		var tw := fig.create_tween()
		tw.tween_method(func(u: float):
			part.transform = Transform3D(Basis(from.basis.get_rotation_quaternion().slerp(lie.get_rotation_quaternion(), minf(1.0, u * 1.2))),
				Vector3(lerpf(from.origin.x, rest.x, u), lerpf(from.origin.y, rest.y, u * u) + hop * 4.0 * u * (1.0 - u) * 0.5, lerpf(from.origin.z, rest.z, u)))
			, 0.0, 1.0, 0.45 + 0.15 * rnd)
	var end := fig.create_tween()
	end.tween_interval(3.0)
	end.tween_property(fig, "position:y", fig.position.y - 0.45, 0.7)
	end.tween_callback(fig.queue_free)


static func _watch(fig: Node3D, now: Dictionary, state: String, t: float, walk: float, off: float, delta: float) -> void:
	var aim := _to(now, "aim", 1.0 if state in ["aim", "shoot"] else 0.0, delta * 0.5)
	var body: Node3D = fig.get_node("Body")
	# The lamp: wide and calm, then a second long sharper and sharper on you.
	var eye: Node3D = body.get_node("Eye")
	var sharp := _to(now, "sharp", 1.0 if state in ["aim", "shoot"] else 0.0, delta * 0.35)
	eye.scale = Vector3.ONE * lerpf(1.0, 1.45, sharp)
	var lamp := eye.get_node_or_null("m__g") as MeshInstance3D
	if lamp != null and state != "off":
		lamp.material_override = _hot() if sharp > 0.05 else fig.get_meta("glow")
	var beam: SpotLight3D = eye.get_node("Beam")
	beam.visible = sharp > 0.05 and state != "off"
	beam.spot_angle = lerpf(48.0, 9.0, sharp)
	beam.light_energy = lerpf(1.0, 14.0, sharp)
	var gun: Node3D = body.get_node("Gun")
	gun.rotation = Vector3(-0.35 * off, 0.45 * sin(t * 0.8) * (1.0 - aim) * (1.0 - walk) * (1.0 - off), 0)   # looks about while it waits
	var kick := 0.0
	if now.has("fired"):
		kick = maxf(0.0, 1.0 - (t - float(now.fired)) / 0.18)
	(gun.get_node("Barrel") as Node3D).position.z = lerpf(-0.12, -0.36, aim) + 0.14 * kick
	(gun.get_node("Barrel/Tip") as Node3D).visible = aim > 0.02 and state != "off"


static var _hot_mat: StandardMaterial3D


static func _hot() -> StandardMaterial3D:
	if _hot_mat == null:
		_hot_mat = StandardMaterial3D.new()
		_hot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_hot_mat.albedo_color = Color(1.0, 0.97, 0.9)
	return _hot_mat


## Its shot, for the kick of the barrel.
static func fired(fig: Node3D, t: float) -> void:
	(fig.get_meta("now") as Dictionary)["fired"] = t
