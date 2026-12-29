class_name CloakArt
extends Node3D
## How a cloaking ship looks (clarity's rules, specs/cloak-plan-clarity.md):
## a bright edge runs from bow to stern in 3 s and leaves glass behind it; when
## it is over the edge runs back in 1 s. Glass = a thin outline of at least two
## pixels round the whole ship; whoever does not see the ship gets nothing at
## all (split_view hides the node, because Clarity.in_sight asks Cloak.hides).
## Everything else that is drawn on the hull goes with it.

const RUN_BACK := 1.0       # s
const OWN_GLASS := 0.10     # its own side's ships and its own crew
const THEIR_GLASS := 0.035
const LAYERS := 1

var ship: Node
var front := -1000.0        # ship z (m): towards the bow of it the hull is glass
var _shell: MultiMeshInstance3D
var _rim: MultiMeshInstance3D
var _under: MultiMeshInstance3D   # a dark line outside the light one: for bright worlds and clouds behind
var _glass: ShaderMaterial
var _line: ShaderMaterial
var _dark: ShaderMaterial
var _gone := {}             # parts whose hull is not drawn
var _put_out := {}          # other things on the hull, by instance id (a freed node as a key: lone_target.gd) -> what they had before
var _bow := 0.0
var _stern := 0.0
var _swept := 0.0


static func add(s: Node) -> void:
	var a := CloakArt.new()
	a.name = "CloakArt"
	a.ship = s
	s.add_child(a)


## Is part i's own look put away?
static func hides(s: Node, i: int) -> bool:
	return s._cloak_look != null and s._cloak_look._gone.has(i)


func _ready() -> void:
	ship._cloak_look = self
	for i in ship.types.size():
		var ab := _box(i)
		_bow = minf(_bow, ab.position.z)
		_stern = maxf(_stern, ab.end.z)
	_glass = ShaderMaterial.new()
	_glass.shader = load("res://assets/shaders/cloak_shell.gdshader")
	_glass.render_priority = 3
	_line = ShaderMaterial.new()
	_line.shader = load("res://assets/shaders/cloak_rim.gdshader")
	_line.render_priority = 5
	_dark = _line.duplicate()
	_dark.render_priority = 4
	_dark.set_shader_parameter("tint", Color(0.02, 0.03, 0.05))
	_dark.set_shader_parameter("width_px", 3.6)
	_dark.set_shader_parameter("set_back", 1.0)
	_under = _boxes("CloakUnder", _dark)
	_shell = _boxes("CloakGlass", _glass)
	_rim = _boxes("CloakRim", _line)
	front = _bow - 5.0
	visible = false


func _box(i: int) -> AABB:
	var half: Vector3 = Vector3(ship.sizes[i]) * ship.CELL * 0.5
	return AABB(ship.cell_pos(i) - half, half * 2.0)


func _boxes(n: String, mat: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = FarHull._unit_box()
	mm.instance_count = ship.types.size()
	var mi := MultiMeshInstance3D.new()
	mi.name = n
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Where the edge should stand now.
func _goal() -> float:
	var whole := _stern - _bow + 4.0
	match ship.cloak:
		Cloak.FADING:
			return _bow - 2.0 + whole * (1.0 - ship.cloak_t / Cloak.FADE)
		Cloak.HIDDEN:
			return _stern + 5.0
	return _bow - 5.0


func _process(delta: float) -> void:
	_tend_lamps(delta)
	step(delta)


## The five lamps on the blades say what the generator can do, to everybody who
## looks (vision 24 Dec): all lit = ready; while the ship fades they go out from
## the bow; dark while it is hidden; then one more, from the stern, for every
## fifth of the rest. Without power, broken or hacked they are dark, and come up
## softly afterwards. Never a word about who is aboard.
const LAMPS := 5
const LAMP_SOFT := 2.5      # lamps a second they come up with
const LAMP_OUT := 6.0       # and go out with

var _lit := 0.0
var _lamp_mat: ShaderMaterial


## How many lamps should burn.
static func lamps_due(s: Variant) -> int:
	match s.cloak:
		Cloak.FADING:
			return ceili(LAMPS * clampf(s.cloak_t / Cloak.FADE, 0.0, 1.0) - 0.001)
		Cloak.HIDDEN:
			return 0
		Cloak.RESTING:
			return floori(LAMPS * clampf(1.0 - s.cloak_t / Cloak.REST, 0.0, 1.0) + 0.001)
	return LAMPS


func _tend_lamps(delta: float) -> void:
	var i := Cloak.part(ship)
	var g: MeshInstance3D = ship._parts[i].get("glow") if i >= 0 and i < ship._parts.size() else null
	if g == null or not g.visible:
		_lit = 0.0
		return
	var due := float(lamps_due(ship))
	_lit = move_toward(_lit, due, delta * (LAMP_SOFT if due > _lit else LAMP_OUT))
	if _lamp_mat == null:
		_lamp_mat = ShaderMaterial.new()
		_lamp_mat.shader = preload("res://assets/shaders/cloak_lamps.gdshader")
	var c := Clarity.glow(ship._worn[i] if i < ship._worn.size() and ship._worn[i] >= 0 else ship.team)
	_lamp_mat.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))
	_lamp_mat.set_shader_parameter("lit", _lit)
	if g.material_override != _lamp_mat:
		g.material_override = _lamp_mat


func step(delta: float) -> void:
	var to := _goal()
	if not ship.alive:
		front = _bow - 5.0
	elif to < front:
		front = maxf(to, front - (_stern - _bow + 7.0) / RUN_BACK * delta)
	else:
		front = to
	var on: bool = front > _bow - 3.0
	if not on and not visible:
		return
	visible = on
	_dress(on)
	if not on:
		return
	_place()
	var team := Cloak.viewer_team(ship.arena_node)
	var own: bool = team < 0 or team == ship.team
	var running: bool = front < _stern + 3.0
	_glass.set_shader_parameter("front", front)
	_glass.set_shader_parameter("glass", OWN_GLASS if own else THEIR_GLASS)
	_glass.set_shader_parameter("band_light", 0.8 if running else 0.0)
	_glass.set_shader_parameter("band", maxf(1.3, (_stern - _bow) * 0.05))
	_glass.set_shader_parameter("tint", Clarity.glow(ship.team).lerp(Color(0.7, 0.85, 0.95), 0.6) if own else Color(0.6, 0.78, 0.9))
	_line.set_shader_parameter("front", front)
	_dark.set_shader_parameter("front", front)
	_dark.set_shader_parameter("strength", 0.5 if own else 0.8)
	_line.set_shader_parameter("shimmer", 0.0 if own else 1.0)
	_line.set_shader_parameter("tint", Clarity.glow(ship.team).lerp(Color.WHITE, 0.45))
	_line.set_shader_parameter("strength", 0.5 if own else 0.8)


func _place() -> void:
	var mask: int = Clarity.LAYER_OUTSIDE if ship._cutaway != -999 else 1
	for mi: MultiMeshInstance3D in [_shell, _under, _rim]:
		mi.layers = mask
		for i in ship.types.size():
			var ab := _box(i)
			var there: bool = not ship.part_gone(i) and not ship.ghost[i] and ship.hp[i] > 0.0
			mi.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(ab.size if there else Vector3.ZERO), ab.get_center()))
			mi.multimesh.set_instance_custom_data(i, Color(ab.get_center().z, ab.size.z, 0, 0))


## The hull's own look goes part by part as the edge passes, the rest of what
## is drawn on it when half the ship is through.
func _dress(on: bool) -> void:
	for i in ship.types.size():
		var away: bool = on and ship.cell_pos(i).z < front
		if away == _gone.has(i):
			continue
		if away:
			_gone[i] = true
		else:
			_gone.erase(i)
		if i < ship._meshes.size():
			ship._meshes[i].visible = not ship._hides(i)
		if ship._far_hull:
			ship._far_hull.mark(i)
	var half: bool = on and front > (_bow + _stern) * 0.5
	if half:
		for c in ship.get_children():
			if c == self or c == ship.interior or (c is Node3D and ship._meshes.has(c)) or c == ship._far_hull:
				continue
			_dim(c)
	elif not _put_out.is_empty():
		for k: int in _put_out:
			var n := instance_from_id(k)
			if n is Light3D:
				n.light_cull_mask = _put_out[k]
			elif n is VisualInstance3D:
				n.layers = _put_out[k]
		_put_out.clear()


func _dim(n: Node) -> void:
	if n is Light3D:
		if n.light_cull_mask != 0:
			_put_out[n.get_instance_id()] = n.light_cull_mask
			n.light_cull_mask = 0
	elif n is VisualInstance3D:
		if n.layers != 0:
			_put_out[n.get_instance_id()] = n.layers
			n.layers = 0
	for c in n.get_children():
		_dim(c)
