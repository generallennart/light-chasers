class_name WalkerArt
extends RefCounted
## The drones that walk out of a bay (specs/drones-look-plan.md, passed by
## vision 23 Dec): an eye with a job, told apart by shape and in grey.
##   mend   low and wide, four bent legs, a tank, two tool arms
##   watch  tall and dark, two legs bent back like a bird's, a barrel on top
## Models: make_drones.py. Same origin as a crew figure (body centre 0.9 m
## over the floor, -Z ahead). Feet and hands are put where they belong and the
## joints follow (two bones), so nothing slides or stretches.
##   var f := WalkerArt.figure(team, "mend")
##   WalkerArt.pose(f, "walk" | "stand" | "mend" | "breach" | "fire" | "aim"
##                     | "shoot" | "off", seconds, metres walked, delta)

const FLOOR := -0.9
const PATH := "res://assets/models/crew/drone_%s.glb"
## [upper, lower] length of each limb, as make_drones.py builds them.
const LIMBS := {"mend_leg": [0.34, 0.54], "mend_arm": [0.3, 0.32], "watch_leg": [0.46, 0.6]}
const STRIDE := {"mend": 0.55, "watch": 0.9}    # m walked per full step cycle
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
	if kind == "mend":
		e.position = Vector3(0, 0.06, -0.37)
		for k in 4:
			put.call("thigh", "Thigh%d" % k, root)
			put.call("shin", "Shin%d" % k, root)
		put.call("upper", "ArmL", root)
		put.call("fore", "ForeL", root)
		put.call("upper", "ArmR", root)
		var tool: Node3D = put.call("tool", "ForeR", root)
		(put.call("tip", "Tip", tool) as Node3D).position.y = -0.36
	else:
		e.position = Vector3(0, -0.02, -0.27)
		var gun: Node3D = put.call("gun", "Gun", body)
		gun.position = Vector3(0, 0.29, 0.02)
		var barrel: Node3D = put.call("barrel", "Barrel", gun)
		(put.call("tip", "Tip", barrel) as Node3D).position.z = -0.38
		var beam := SpotLight3D.new()   # its lamp: goes sharp on whoever it has seen
		beam.name = "Beam"
		beam.light_color = Clarity.glow(team).lerp(Color.WHITE, 0.4)
		beam.spot_range = 9.0
		beam.visible = false
		e.add_child(beam)
		for k in 2:
			put.call("thigh", "Thigh%d" % k, root)
			put.call("shin", "Shin%d" % k, root)
			put.call("foot", "Foot%d" % k, root)
	root.set_meta("kind", kind)
	root.set_meta("lights", lights)
	root.set_meta("glow", mats["__g"])
	root.set_meta("dark", dark)
	root.set_meta("lit", true)
	root.set_meta("now", {})
	pose(root, "stand", 0.0, 0.0, 1.0)
	return root


## Two bones from a to b with the knee towards `pole`.
static func _limb(up: Node3D, low: Node3D, a: Vector3, b: Vector3, pole: Vector3, bones: Array) -> void:
	var l1: float = bones[0]
	var l2: float = bones[1]
	var way := b - a
	var d := clampf(way.length(), absf(l1 - l2) + 0.01, l1 + l2 - 0.002)
	way = way.normalized()
	var along := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var side := (pole - way * pole.dot(way)).normalized()
	var knee := a + way * along + side * sqrt(maxf(l1 * l1 - along * along, 0.0))
	up.transform = Transform3D(_down(knee - a, side), a)
	low.transform = Transform3D(_down(a + way * d - knee, side), knee)


## A basis whose -Y runs along `dir`.
static func _down(dir: Vector3, hint: Vector3) -> Basis:
	var y := -dir.normalized()
	var x := y.cross(hint)
	x = x.normalized() if x.length() > 0.01 else y.cross(Vector3(0.3, 0.2, 1)).normalized()
	return Basis(x, y, x.cross(y))


## Slides a number of this figure towards its new value, so postures blend.
static func _to(now: Dictionary, k: String, v: float, delta: float) -> float:
	now[k] = move_toward(float(now.get(k, v)), v, delta / BLEND)
	return smoothstep(0.0, 1.0, float(now[k]))


## `gone` = metres walked so far: the legs move by the way made, not by time.
## going: its feet move although the state says something else (a watch drone
## that walks and aims).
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
	var cyc := gone / float(STRIDE[kind]) * TAU
	if kind == "mend":
		_mend(fig, now, state, t, cyc, walk, off, delta)
	else:
		_watch(fig, now, state, t, cyc, walk, off, delta)


static func _fold(fig: Node3D, kind: String) -> void:
	for mi: MeshInstance3D in fig.get_meta("lights"):
		mi.material_override = fig.get_meta("dark")
	fig.get_node("Body").transform = Transform3D.IDENTITY
	for k in (4 if kind == "mend" else 2):
		var sx := -1.0 if k % 2 == 0 else 1.0
		var thigh: Node3D = fig.get_node("Thigh%d" % k)
		var shin: Node3D = fig.get_node("Shin%d" % k)
		if kind == "mend":
			var z := 0.17 if k >= 2 else -0.14
			_limb(thigh, shin, Vector3(sx * 0.24, 0, z), Vector3(sx * 0.34, -0.17, z * 0.4), Vector3(sx * 0.25, 1, z), LIMBS.mend_leg)
		else:
			var ankle := Vector3(sx * 0.3, -0.18, -0.1)
			_limb(thigh, shin, Vector3(sx * 0.17, -0.08, 0.08), ankle, Vector3(sx * 0.5, 0.25, 1), LIMBS.watch_leg)
			(fig.get_node("Foot%d" % k) as Node3D).transform = Transform3D(Basis.IDENTITY, ankle + Vector3(0, -0.03, -0.04))
	if kind == "watch":
		(fig.get_node("Body/Gun/Barrel") as Node3D).position.z = -0.02
		(fig.get_node("Body/Gun/Barrel/Tip") as Node3D).visible = false
		return
	for s in 2:
		var sx := -1.0 if s == 0 else 1.0
		_limb(fig.get_node("ArmL" if s == 0 else "ArmR"), fig.get_node("ForeL" if s == 0 else "ForeR"), Vector3(sx * 0.2, 0.03, -0.24), Vector3(sx * 0.1, -0.12, -0.36), Vector3(sx, 0, 0.4), LIMBS.mend_arm)
	(fig.get_node("ForeR/Tip") as Node3D).scale = Vector3.ONE * 0.45


## Where a foot is in its cycle: [forward -0.5..0.5, lift 0..1].
static func _step(c: float) -> Vector2:
	var u := fposmod(c / TAU, 1.0)
	if u < 0.55:                                     # on the floor, going back under the body
		return Vector2(0.5 - u / 0.55, 0.0)
	var v := (u - 0.55) / 0.45
	return Vector2(-0.5 + smoothstep(0.0, 1.0, v), sin(v * PI))


static func _mend(fig: Node3D, now: Dictionary, state: String, t: float, cyc: float, walk: float, off: float, delta: float) -> void:
	var work := _to(now, "work", 1.0 if state in ["mend", "breach", "fire"] else 0.0, delta)
	var y := lerpf(-0.44 + 0.015 * sin(cyc * 2.0) * walk, -0.74, off)
	var body: Node3D = fig.get_node("Body")
	body.position = Vector3(0, y, 0.02)
	body.rotation = Vector3(0.14 * work * (1.0 - off), 0, 0.03 * sin(cyc) * walk)
	for k in 4:
		var sx := -1.0 if k % 2 == 0 else 1.0
		var back := k >= 2
		var st := _step(cyc + (0.0 if k in [0, 3] else PI)) * walk
		var foot := Vector3(sx * lerpf(0.47, 0.56, off), FLOOR + 0.035 + st.y * 0.12, (0.42 if back else -0.36) - st.x * 0.28)
		var hip := body.transform * Vector3(sx * 0.24, 0.0, 0.2 if back else -0.17)
		_limb(fig.get_node("Thigh%d" % k), fig.get_node("Shin%d" % k), hip, foot, Vector3(sx * 0.9, lerpf(1.6, 0.35, off), 0.5 if back else -0.5), LIMBS.mend_leg)
	# Hands: tucked in front of the eye's sides; at work both reach ahead and up.
	var sway := Vector3(sin(t * 2.3) * 0.05, sin(t * 3.1) * 0.04, 0) * work
	for s in 2:
		var sx := -1.0 if s == 0 else 1.0
		var root := body.transform * Vector3(sx * 0.2, 0.03, -0.24)
		var rest := Vector3(sx * 0.15, y - 0.12, -0.6)
		var busy := Vector3(sx * 0.17 - (0.05 if s == 1 else 0.0), y + (0.42 if s == 1 else 0.24), -0.72) + (sway if s == 1 else -sway * 0.4)
		var hand := rest.lerp(busy, work)
		hand = hand.lerp(Vector3(sx * 0.3, FLOOR + 0.05, -0.62), off)
		_limb(fig.get_node("ArmL" if s == 0 else "ArmR"), fig.get_node("ForeL" if s == 0 else "ForeR"), root, hand, Vector3(sx, 0.35 + work, 0.1), LIMBS.mend_arm)
	(fig.get_node("ForeR/Tip") as Node3D).scale = Vector3.ONE * lerpf(0.45, 1.25, work)
	_stream(fig, "Sparks", state in ["mend", "breach"])
	_stream(fig, "Cloud", state == "fire")


## What comes out of the working hand: sparks as when crew repair, or a cloud.
static func _stream(fig: Node3D, which: String, on: bool) -> void:
	var tip: Node3D = fig.get_node("ForeR/Tip")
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
	p.direction = Vector3(0, -1, 0)      # out of the nozzle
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


## Shot to pieces: its limbs and body drop where it stood, lie there for three
## seconds and sink away. No fire and no scorch: that would read as damage to
## the ship.
static func fall_apart(fig: Node3D) -> void:
	for mi: MeshInstance3D in fig.get_meta("lights"):
		mi.material_override = fig.get_meta("dark")
	for q in fig.find_children("*", "CPUParticles3D", true, false):
		(q as CPUParticles3D).emitting = false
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


static func _watch(fig: Node3D, now: Dictionary, state: String, t: float, cyc: float, walk: float, off: float, delta: float) -> void:
	var aim := _to(now, "aim", 1.0 if state in ["aim", "shoot"] else 0.0, delta * 0.5)
	var body: Node3D = fig.get_node("Body")
	var y := lerpf(lerpf(0.2 + 0.03 * cos(cyc * 2.0) * walk, 0.06, aim), -0.62, off)
	body.position = Vector3(0, y, 0)
	body.rotation = Vector3(0.12 * off, 0.1 * sin(t * 0.8) * (1.0 - aim) * (1.0 - walk) * (1.0 - off), 0)
	for k in 2:
		var sx := -1.0 if k == 0 else 1.0
		var st := _step(cyc + PI * k) * walk
		var foot := Vector3(sx * lerpf(lerpf(0.2, 0.36, aim), 0.42, off), FLOOR + 0.035 + st.y * 0.2, -st.x * 0.5 + lerpf(0.02, 0.1, off) + (0.1 * -sx * aim))
		var hip := body.transform * Vector3(sx * 0.17, -0.08, 0.08)
		var ankle := foot + Vector3(0, 0.03, 0.04)
		_limb(fig.get_node("Thigh%d" % k), fig.get_node("Shin%d" % k), hip, ankle, Vector3(sx * lerpf(0.12, 1.4, off), lerpf(0.0, 0.3, off), 1.0), LIMBS.watch_leg)
		(fig.get_node("Foot%d" % k) as Node3D).position = foot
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
	gun.rotation.x = -0.35 * off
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
