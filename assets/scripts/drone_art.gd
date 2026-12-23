class_name DroneArt
extends RefCounted
## NPC crew drones (G: "NPC crew = weak drones"; crew capture-b asked art):
## clearly NOT a person. A squat servo frame clamped to the seat, about
## 1 m tall (a seated spacer stands taller), one round eye lens, two thin
## manipulator arms working the console, team colour only as a stripe.
## Same origin and facing as RoomArt.crew_figure (body centre, faces -Z,
## seat at y -0.58), so interior.gd can put it where the sitter goes.
## Reads in grey: dark frame, one bright eye. Broken: a slumped husk,
## head down, arms hanging, eye dark, frame scorched (stays at the seat).

const SEAT_Y := -0.58

static var _metal: StandardMaterial3D
static var _dark: StandardMaterial3D
static var _joint: StandardMaterial3D
static var _burnt: StandardMaterial3D
static var _eye_off: StandardMaterial3D
static var _stripes: Dictionary = {}


static func _mats() -> void:
	if _metal != null:
		return
	_metal = _flat(Color(0.66, 0.68, 0.7), 0.45, 0.35)
	_dark = _flat(Color(0.16, 0.17, 0.19), 0.6, 0.3)
	_joint = _flat(Color(0.3, 0.31, 0.33), 0.5, 0.6)
	_burnt = _flat(Color(0.1, 0.095, 0.09), 0.95, 0.1)
	_eye_off = _flat(Color(0.03, 0.03, 0.035), 0.3, 0.0)


static func _flat(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _stripe(team: int) -> StandardMaterial3D:
	if not _stripes.has(team):
		_stripes[team] = _flat(Clarity.hull(team), 0.5, 0.2)
	return _stripes[team]


static func _part(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	m.rotation = rot
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	return m


static func _bx(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _part(parent, b, pos, mat, rot)


static func _cy(parent: Node3D, pos: Vector3, r: float, h: float, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 10
	c.rings = 1
	return _part(parent, c, pos, mat, rot)


## A drone at a console. Returns its root; pose it with DroneArt.pose().
static func figure(team: int) -> Node3D:
	_mats()
	var root := Node3D.new()
	root.name = "Drone"
	var body := Node3D.new()
	body.name = "Body"
	body.position = Vector3(0, SEAT_Y + 0.18, 0)   # pivot at the seat clamp
	root.add_child(body)
	# Seat clamp and a short post: it is bolted on, not sitting.
	_cy(root, Vector3(0, SEAT_Y + 0.05, 0), 0.2, 0.1, _dark)
	_cy(body, Vector3(0, -0.06, 0), 0.07, 0.16, _joint)
	# Chassis: a squat box, lighter top plate, team stripe round it.
	var y0 := 0.2
	_bx(body, Vector3(0, y0, 0), Vector3(0.46, 0.4, 0.34), _metal)
	_bx(body, Vector3(0, y0 + 0.21, 0), Vector3(0.4, 0.03, 0.3), _joint)
	_bx(body, Vector3(0, y0 + 0.08, 0), Vector3(0.47, 0.07, 0.35), _stripe(team))
	# Vent slots on the back.
	for k in 3:
		_bx(body, Vector3(-0.1 + k * 0.1, y0 - 0.02, 0.172), Vector3(0.05, 0.22, 0.01), _dark)
	# Head on a neck: a flat dark housing with ONE round lens.
	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0, y0 + 0.3, -0.02)
	body.add_child(head)
	_cy(head, Vector3(0, -0.04, 0), 0.045, 0.1, _joint)
	_bx(head, Vector3(0, 0.07, 0), Vector3(0.32, 0.17, 0.24), _dark)
	_cy(head, Vector3(0, 0.07, -0.125), 0.095, 0.03, _joint, Vector3(PI / 2.0, 0, 0))
	var eye_m := StandardMaterial3D.new()
	eye_m.albedo_color = Color(0.85, 0.97, 1.0)
	eye_m.emission_enabled = true
	eye_m.emission = Color(0.7, 0.92, 1.0)
	eye_m.emission_energy_multiplier = 0.9
	var eye := _cy(head, Vector3(0, 0.07, -0.142), 0.068, 0.012, eye_m, Vector3(PI / 2.0, 0, 0))
	eye.name = "Eye"
	root.set_meta("eye_on", eye_m)
	# Antenna stub.
	_bx(head, Vector3(0.11, 0.21, 0.06), Vector3(0.018, 0.13, 0.018), _joint)
	# Two thin arms reaching forward to the console, two segments + claw.
	for side in [-1.0, 1.0]:
		var sh := Node3D.new()
		sh.name = "ArmL" if side < 0.0 else "ArmR"
		sh.position = Vector3(0.27 * side, y0 + 0.1, -0.04)
		body.add_child(sh)
		_cy(sh, Vector3.ZERO, 0.05, 0.08, _joint, Vector3(0, 0, PI / 2.0))
		# Upper arm points forward (-Z) and a little down.
		_bx(sh, Vector3(0, 0, -0.15), Vector3(0.045, 0.045, 0.3), _metal)
		var el := Node3D.new()
		el.name = "Elbow"
		el.position = Vector3(0, 0, -0.3)
		sh.add_child(el)
		_cy(el, Vector3.ZERO, 0.035, 0.06, _joint, Vector3(0, 0, PI / 2.0))
		_bx(el, Vector3(0, 0, -0.12), Vector3(0.035, 0.035, 0.24), _metal)
		for f in [-1.0, 1.0]:
			_bx(el, Vector3(0.022 * f, 0, -0.27), Vector3(0.012, 0.012, 0.07), _dark, Vector3(0, 0.3 * f, 0))
	pose(root, "work", 0.0)
	return root


## pose "work" (at the console, t in seconds) or "broken" (slumped husk).
static func pose(fig: Node3D, state: String, t: float) -> void:
	var body := fig.get_node_or_null("Body") as Node3D
	if body == null:
		return
	var head := body.get_node("Head") as Node3D
	var eye := head.get_node("Eye") as MeshInstance3D
	var broken := state == "broken"
	if broken != fig.get_meta("broken", false):
		fig.set_meta("broken", broken)
		eye.material_override = _eye_off if broken else fig.get_meta("eye_on")
		for n in body.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi == eye:
				continue
			if broken:
				mi.set_meta("mat", mi.material_override)
				mi.material_override = _burnt if mi.material_override == _metal or mi.material_override == _joint else mi.material_override
			elif mi.has_meta("mat"):
				mi.material_override = mi.get_meta("mat")
	if broken:
		# Slumped forward and to one side, head down, arms hanging.
		body.rotation = Vector3(0.38, 0.0, 0.16)
		head.rotation = Vector3(0.85, 0.25, 0.3)
		for a in ["ArmL", "ArmR"]:
			var sh := body.get_node(a) as Node3D
			sh.rotation = Vector3(-1.25 if a == "ArmL" else -1.05, 0, 0.25 if a == "ArmL" else -0.15)
			(sh.get_node("Elbow") as Node3D).rotation = Vector3(-0.3, 0, 0)
		return
	# Working: arms tap the console in turn, the head scans a little.
	body.rotation = Vector3(0.05, 0, 0)
	head.rotation = Vector3(0.12 + 0.04 * sin(t * 1.3), 0.18 * sin(t * 0.7), 0)
	for k in 2:
		var sh := body.get_node(["ArmL", "ArmR"][k]) as Node3D
		var tap := maxf(0.0, sin(t * 4.0 + k * PI)) * 0.18
		sh.rotation = Vector3(-0.35 + tap, 0.12 * (1 - 2 * k), 0)
		(sh.get_node("Elbow") as Node3D).rotation = Vector3(-0.35 - tap * 0.6, 0, 0)
	var em := fig.get_meta("eye_on") as StandardMaterial3D
	em.emission_energy_multiplier = 0.8 + 0.2 * sin(t * 2.0)
