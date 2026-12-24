class_name MagField
## A magnetar's field (vision 24 Dec, specs/timed-systems-plan.md): the inner
## half of the system. The star's magnetism is real; that it kills shields and
## everything that fires light or charge, and holds a cruise back, while shells
## and rockets do not mind, is ours. Never a home, gates and Exchange outside.
##
## One shape for the rule, the map and the look: a dipole's field line,
## r = reach x cos²(latitude). A ring without a hole: widest in the plane,
## open over the poles.

const REACH := 0.5            # system radii, in the plane
const PACE := 1.4             # cruise inside, times plain cruise: straight costs about 3 clear ways
const OUT := 0.6              # the Exchange stands at least this far out
const WARN := 6.0             # s before you fly in, the plate says so
const WARN_LEAST := 1500.0    # m
const DRAIN := 400.0          # shield HP/s an arc loses inside: gone at once, not a fight
const WORD := "MAGNETIC FIELD"
const LINE := "MAGNETIC FIELD · shields, lasers and beams off"
const CAUSE := "magnetic field"
const COL := Color(0.86, 0.62, 1.0)
const LOOK := preload("res://assets/shaders/mag_field.gdshader")


static func make(s: Dictionary) -> Dictionary:
	return {"kind": "mag_field", "pos": Vector3.ZERO, "radius": GalaxyGen.radius_of(s) * REACH}


## The field of this system, {} without one.
static func of(s: Dictionary) -> Dictionary:
	for f in s.get("features", []):
		if str(f.kind) == "mag_field":
			return f
	return {}


static func inside(f: Dictionary, local: Vector3) -> bool:
	var rr := local.length_squared()
	if f.is_empty() or rr < 1.0:
		return not f.is_empty()
	return sqrt(rr) < float(f.radius) * (local.x * local.x + local.z * local.z) / rr


static func at(s: Dictionary, local: Vector3) -> bool:
	return inside(of(s), local)


## Seconds until a ship on this course is in it: 0 = inside, INF = not soon.
static func eta(s: Dictionary, local: Vector3, vel: Vector3) -> float:
	var f := of(s)
	if f.is_empty():
		return INF
	if inside(f, local):
		return 0.0
	var ahead := maxf(vel.length() * WARN, WARN_LEAST)
	var dir := vel.normalized() if vel.length() > 5.0 else -local.normalized()
	for k in 24:
		var d := ahead * (k + 1) / 24.0
		if inside(f, local + dir * d):
			return d / maxf(vel.length(), 1.0)
	return INF


## Does the field kill this part? Shields and what fires light or charge.
static var _kills := {}
static func kills(type: String) -> bool:
	if not _kills.has(type):
		var w: String = Defs.MODULES.get(type, {}).get("weapon", "")
		_kills[type] = Defs.family(type) == "shield" or type in ["ion", "emp"] or (w != "" and int(Defs.WEAPONS.get(w, {}).get("type", -1)) == Defs.Dmg.LASER)
	return _kills[type]


## Every peer, each frame: which ships stand in a field.
static func update(galaxy: Node, arena: Node) -> void:
	for ship in arena.ships.values():
		var s: Dictionary = galaxy.system(galaxy.ship_system(ship))
		ship.mag_dead = ship.alive and not s.is_empty() and at(s, ship.global_position - s.offset)


## The YOU plate's line, "" = none.
static func line(s: Dictionary, local: Vector3, vel: Vector3) -> String:
	var t := eta(s, local, vel)
	if t == INF:
		return ""
	return LINE if t == 0.0 else "MAGNETIC FIELD ahead · shields, lasers and beams go off"


## Nested sheets of field lines, the outer one the edge the rule tests.
static func node(f: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "MagField"
	root.add_to_group("mag_fields")
	for k in [1.0, 0.66, 0.4]:
		var mi := MeshInstance3D.new()
		mi.mesh = _sheet(float(f.radius) * k)
		var m := ShaderMaterial.new()
		m.shader = LOOK
		m.set_shader_parameter("tint", COL)
		m.set_shader_parameter("reach", float(f.radius))
		m.set_shader_parameter("lines", 36.0 if k == 1.0 else 24.0)
		m.set_shader_parameter("strength", 1.0 if k == 1.0 else 0.55)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = Clarity.LAYER_FAR
		root.add_child(mi)
	return root


## A starquake (every peer): the star's crust cracks and its whole field rings,
## a soft front of light runs along every line from the poles to the plane.
const RING_SECS := 5.0
static func ring(from: Node, star: Vector3) -> void:
	for n: Node3D in from.get_tree().get_nodes_in_group("mag_fields"):
		if not n.is_visible_in_tree() or n.global_position.distance_to(star) > 1000.0:
			continue
		var tw := n.create_tween()
		tw.tween_method(func(k: float):
			for mi in n.get_children():
				(mi.material_override as ShaderMaterial).set_shader_parameter("quake", k if k < 1.0 else -1.0), 0.0, 1.0, RING_SECS)


## A field line turned round the axis. UV.x = round, UV.y = pole to pole.
static func _sheet(r: float) -> ArrayMesh:
	const ROUND := 144   # four and six columns a line: each line lies on an edge, or it zigzags up close
	const LONG := 96
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var ix := PackedInt32Array()
	for i in LONG + 1:
		var la := lerpf(-1.45, 1.45, i / float(LONG))
		var c := cos(la)
		var p := Vector2(c * c * c, c * c * sin(la)) * r
		var along := Vector2(-3.0 * c * c * sin(la), c * c * c - 2.0 * c * sin(la) * sin(la))
		var out := Vector2(along.y, -along.x).normalized()
		for j in ROUND + 1:
			var a := TAU * j / ROUND
			v.append(Vector3(cos(a) * p.x, p.y, sin(a) * p.x))
			n.append(Vector3(cos(a) * out.x, out.y, sin(a) * out.x))
			uv.append(Vector2(j / float(ROUND), i / float(LONG)))
			if i < LONG and j < ROUND:
				var o := i * (ROUND + 1) + j
				ix.append_array([o, o + 1, o + ROUND + 1, o + 1, o + ROUND + 2, o + ROUND + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m
