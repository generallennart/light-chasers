class_name HullLeaks
extends Node3D
## Fire and hull breaches seen from outside, whatever caused them: flames
## licking out of the plating, air blowing out of a torn hole.
## They sit on the outer wall nearest to the room, never at the room itself,
## so an attacker sees THAT the ship burns or leaks, not which room (vision).

const MOST := 6            # of each kind drawn per ship
const LOOK_EVERY := 0.2    # seconds
## At your own gun a fire this near the sight stood across a third of the view:
## metres, not drawn there. "THIS ROOM: FIRE" and the ship bar tell it.
const GUN_CLEAR := 12.0
const AIR_GONE := 5.0      # % of air below which nothing blows out any more

static var _jet: Mesh
static var _quad: QuadMesh

var ship: Node
var _spots := {}           # "f" or "b" + outer cell and way -> Node3D
var _next := 0.0
var _full := {}            # cells still there, for this look
var _layer := 1


## Call every frame; costs nothing until the ship burns or leaks.
static func tend(s: Node) -> void:
	if (s.fires.is_empty() and s.breaches.is_empty()) or s.has_meta("hull_leaks"):
		return
	var h := HullLeaks.new()
	h.name = "HullLeaks"
	h.ship = s
	s.set_meta("hull_leaks", h)
	s.add_child(h)


## Every cell of the ship that is still there.
static func _standing(s: Node) -> Dictionary:
	var full := {}
	for i in s.types.size():
		if not s.part_gone(i) and not s.ghost[i]:
			for c in s.cells_of(i):
				full[c] = true
	return full


## The outer wall nearest to tile t: [outer cell, way out].
static func _outer_wall(full: Dictionary, t: Vector3i) -> Array:
	var best := [t, Vector3i.RIGHT]
	var least := INF
	var ways := [Vector3i.RIGHT, Vector3i.LEFT, Vector3i.BACK, Vector3i.FORWARD]
	for k in 4:
		var way: Vector3i = ways[(k + absi(hash(t))) % 4]   # ties: not always the same side
		var last := t
		var steps := 0
		for n in range(1, 40):
			if full.has(t + way * n):
				last = t + way * n
				steps = n
		if steps < least:
			least = steps
			best = [last, way]
	return best


func _process(dt: float) -> void:
	_next -= dt
	if _next > 0.0:
		return
	_next = LOOK_EVERY
	var want := {}
	if ship.alive and Clarity.damage_fx and not (ship.fires.is_empty() and ship.breaches.is_empty()):
		_full = _standing(ship)
		for t: Vector3i in ship.fires:
			_want(want, "f", t, 1.0)
		for t: Vector3i in ship.breaches:
			_want(want, "b", t, clampf((float(ship.air.get(t, 100.0)) - AIR_GONE) / 40.0, 0.0, 1.0))
	for key: String in _spots.keys():
		if not want.has(key):
			_spots[key].queue_free()
			_spots.erase(key)
	for key: String in want:
		if not _spots.has(key):
			_spots[key] = _burn(want[key]) if key.begins_with("f") else _leak(want[key])
			_show_on(_spots[key], _layer)
		var jet: Node = _spots[key].get_node_or_null("Jet")
		if jet:
			jet.visible = want[key][2] > 0.0
			(jet.material_override as ShaderMaterial).set_shader_parameter("amount", 0.35 + 0.65 * want[key][2])
	var eye: Camera3D = get_viewport().get_camera_3d() if Clarity.gun_pov and Clarity.at_gun else null
	for key: String in _spots:
		_spots[key].visible = eye == null or eye.global_position.distance_to(_spots[key].global_position) > GUN_CLEAR
	# Seen from inside (cutaway), they belong to the OUTSIDE window only.
	var lay: int = Clarity.LAYER_OUTSIDE if ship.get("_cutaway") != null and ship._cutaway != -999 else 1
	if lay != _layer:
		_layer = lay
		for key: String in _spots:
			_show_on(_spots[key], lay)


func _want(want: Dictionary, kind: String, t: Vector3i, amount: float) -> void:
	var wall := _outer_wall(_full, t)
	var key := "%s%s%s" % [kind, wall[0], wall[1]]
	if want.has(key):
		want[key][2] = maxf(want[key][2], amount)
	elif want.keys().filter(func(k: String): return k.begins_with(kind)).size() < MOST:
		want[key] = [wall[0], wall[1], amount]


static func _show_on(n: Node, layer: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = layer
	for c in n.get_children():
		_show_on(c, layer)


func _spot(wall: Array) -> Node3D:
	var n := Node3D.new()
	var way := Vector3(wall[1])
	n.position = (Vector3(wall[0]) + way * 0.5) * ship.CELL
	n.basis = Basis(Vector3.UP.cross(way), Vector3.UP, way)   # +Z = out of the hull
	add_child(n)
	return n


func _burn(wall: Array) -> Node3D:
	var n := _spot(wall)
	var c: float = ship.CELL
	var fire := ArtFx.room_fire(c * 2.0, 1.0)
	fire.position = Vector3(0, c * 0.65, c * 0.15)
	fire.scale = Vector3(1.0, 1.0, 0.25)
	for f in fire.get_children():
		(f.material_override as ShaderMaterial).set_shader_parameter("soot", 0.15)   # no black balls on the plating
	n.add_child(fire)
	var smoke := CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE * c * 0.8
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = preload("res://scripts/clarity/clarity_fx.gd")._soft_dot()
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 2.0
	m.distance_fade_max_distance = 10.0
	q.material = m
	smoke.mesh = q
	smoke.local_coords = false      # left behind as a trail when the ship moves
	smoke.amount = 14
	smoke.lifetime = 2.4
	smoke.preprocess = 2.4          # unborn puffs draw as black balls otherwise
	smoke.direction = Vector3(0, 0.8, 1.0)
	smoke.spread = 18.0
	smoke.gravity = Vector3.ZERO
	smoke.initial_velocity_min = c * 0.6
	smoke.initial_velocity_max = c * 1.2
	smoke.scale_amount_min = 0.8
	smoke.scale_amount_max = 2.0
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.7, 0.32, 0.12, 0.6))
	ramp.add_point(0.25, Color(0.42, 0.40, 0.39, 0.5))
	ramp.set_color(ramp.get_point_count() - 1, Color(0.22, 0.22, 0.23, 0.0))
	smoke.color_ramp = ramp
	smoke.position = Vector3(0, c * 0.7, c * 0.2)
	n.add_child(smoke)
	return n


func _leak(wall: Array) -> Node3D:
	var n := _spot(wall)
	var c: float = ship.CELL
	var hole := MeshInstance3D.new()
	if _quad == null:
		_quad = QuadMesh.new()
	hole.mesh = _quad
	hole.scale = Vector3.ONE * c * 0.8
	hole.position.z = c * 0.09
	var hm := ShaderMaterial.new()
	hm.shader = preload("res://assets/shaders/hull_hole.gdshader")
	hm.set_shader_parameter("seed", randf() * 40.0)
	hole.material_override = hm
	n.add_child(hole)
	var jet := MeshInstance3D.new()
	jet.name = "Jet"
	if _jet == null:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.16      # at the hole (UV.y = 0)
		cone.bottom_radius = 0.75
		cone.height = 3.6
		cone.radial_segments = 14
		cone.rings = 1
		cone.cap_top = false
		cone.cap_bottom = false
		_jet = cone
	jet.mesh = _jet
	jet.scale = Vector3.ONE * c
	jet.rotation.x = -PI / 2.0      # the cone's top at the hull, its mouth outwards
	jet.position.z = c * 1.9
	var jm := ShaderMaterial.new()
	jm.shader = preload("res://assets/shaders/air_jet.gdshader")
	jm.set_shader_parameter("seed", randf() * 40.0)
	jet.material_override = jm
	jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(jet)
	return n
