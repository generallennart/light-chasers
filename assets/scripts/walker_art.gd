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
static func pose(fig: Node3D, state: String, t: float, gone: float, delta: float) -> void:
	var now: Dictionary = fig.get_meta("now")
	var kind: String = fig.get_meta("kind")
	var off := _to(now, "off", 1.0 if state == "off" else 0.0, delta * 0.45)
	var walk := _to(now, "walk", 1.0 if state == "walk" else 0.0, delta)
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
	var gun: Node3D = body.get_node("Gun")
	gun.rotation.x = -0.35 * off
	var kick := 0.0
	if now.has("fired"):
		kick = maxf(0.0, 1.0 - (t - float(now.fired)) / 0.18)
	(gun.get_node("Barrel") as Node3D).position.z = lerpf(-0.12, -0.36, aim) + 0.14 * kick
	(gun.get_node("Barrel/Tip") as Node3D).visible = aim > 0.02 and state != "off"


## Its shot, for the kick of the barrel.
static func fired(fig: Node3D, t: float) -> void:
	(fig.get_meta("now") as Dictionary)["fired"] = t
