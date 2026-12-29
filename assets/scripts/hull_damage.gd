class_name HullDamage
extends Node
## Per-ship hull damage looks (G 2026-12-10): every hit leaves ragged soot
## that darkens the plates around it, ember-red while fresh, and damaged parts
## crack (Art.set_damage sets the per-part instance uniforms). One overlay
## material per ship (hull_damage.gdshader); only parts near a hit or with
## cracks carry the overlay, so undamaged hulls cost nothing extra.

const SHADER := preload("res://assets/shaders/hull_damage.gdshader")
const SLOTS := 12
const HOLES := 16          # lost cells whose soot is drawn (the ones furthest apart)
const HEAT_UP := 0.2       # seconds the plate takes to turn white: the flash comes first, then the glow
const COOL := 2.5          # seconds for a hit's ember to cool

var ship: Node3D
var mat: ShaderMaterial
var _local: Array = []     # Vector3 ship-local
var _radius: Array = []
var _heat: Array = []
var _glow: Array = []      # what is shown of it: climbs over HEAT_UP, falls with it
var _next := 0
var _covered := {}        # holder -> material key
var _mats := {}           # Vector2(amount, heat) -> ShaderMaterial


static func of(s: Node3D) -> HullDamage:
	if s == null:
		return null
	var hd = s.get_node_or_null("HullDamage")
	if hd == null:
		hd = HullDamage.new()
		hd.name = "HullDamage"
		hd.ship = s
		s.add_child(hd)
	return hd


func _init() -> void:
	mat = material(0.0, 0.0)
	for k in SLOTS:
		_local.append(Vector3.ZERO)
		_radius.append(0.0)
		_heat.append(0.0)
		_glow.append(0.0)


## The shared overlay material for one damage step (amount, heat).
func material(amount: float, heat: float) -> ShaderMaterial:
	var key := Vector2(amount, heat)
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.render_priority = 1
	m.set_shader_parameter("amount", amount)
	m.set_shader_parameter("heat", heat)
	m.set_shader_parameter("coarse", 1.0 if Quality.level == 0 else 0.0)
	_mats[key] = m
	return m


## Put the overlay on one part's meshes (idempotent): soot from hits only.
func cover(holder: Node3D) -> void:
	if holder == null or _covered.has(holder):
		return
	set_level(holder, 0.0, 0.0)


## Give one part the overlay of a damage step.
func set_level(holder: Node3D, amount: float, heat: float) -> void:
	if holder == null:
		return
	var key := Vector2(amount, heat)
	if _covered.get(holder, null) == key:
		return
	_covered[holder] = key
	var m := material(amount, heat)
	for n in holder.find_children("*", "MeshInstance3D", true, false):
		var g := n as MeshInstance3D
		if g.material_override is ShaderMaterial:
			continue   # glow / plume / special shaders stay clean
		g.material_overlay = m


## A hit at a world position: soot of `radius` metres around it.
func add_hit(world_pos: Vector3, radius: float) -> void:
	if ship == null:
		return
	_cover_far()
	var lp: Vector3 = ship.global_transform.affine_inverse() * world_pos
	# Merge into a nearby old hit instead of using a slot: soot builds up.
	for k in SLOTS:
		if _radius[k] > 0.0 and _local[k].distance_to(lp) < _radius[k] * 0.5:
			_radius[k] = minf(maxf(_radius[k], radius) * 1.08, radius * 2.2)
			_heat[k] = 1.0
			_cover_near(lp, _radius[k])
			return
	_local[_next] = lp
	_radius[_next] = radius
	_heat[_next] = 1.0
	_next = (_next + 1) % SLOTS
	_cover_near(lp, radius)


## The lost cells of the ship (Vector4: ship space middle, reach): the plates
## round them stay sooted until the part is rebuilt.
var _holes: Array = []

func set_holes(all: Array) -> void:
	_holes = all.slice(0, 1)
	var rest: Array = all.slice(1)
	while _holes.size() < HOLES and not rest.is_empty():
		var best := 0
		var far := -1.0
		for k in rest.size():
			var gap := INF
			for h: Vector4 in _holes:
				gap = minf(gap, h.distance_squared_to(rest[k]))
			if gap > far:
				far = gap
				best = k
		_holes.append(rest.pop_at(best))
	for h: Vector4 in _holes:
		_cover_near(Vector3(h.x, h.y, h.z), h.w * 1.5)   # the ring widens far off (shader)
	_cover_far()


## The plain plating at range too: a hit there showed only on the parts it hides.
func _cover_far() -> void:
	var far = ship.get("_far_hull")
	if far != null:
		far.material_overlay = material(0.0, 0.0)


## A part at world_pos was repaired: hits centred on it are washed off.
func heal(world_pos: Vector3, reach: float) -> void:
	if ship == null:
		return
	var lp: Vector3 = ship.global_transform.affine_inverse() * world_pos
	for k in SLOTS:
		if _radius[k] > 0.0 and _local[k].distance_to(lp) <= reach:
			_radius[k] = 0.0
			_heat[k] = 0.0


func _cover_near(lp: Vector3, radius: float) -> void:
	var meshes = ship.get("_meshes")
	if not (meshes is Array) or not ship.has_method("cell_pos"):
		return
	var unit: float = float(ship.get("CELL") if ship.get("CELL") != null else 2.0)
	var reach: float = radius + unit
	for i in meshes.size():
		if not is_instance_valid(meshes[i]):
			continue
		# By its nearest cell: the middle of a big room can be far from the
		# hit on its corner, and it stayed clean.
		if ship.cell_pos(i).distance_to(lp) <= reach or ship.cells_of(i).any(func(c: Vector3i) -> bool: return (Vector3(c) * unit).distance_to(lp) <= reach):
			cover(meshes[i])


func _process(delta: float) -> void:
	if ship == null or not is_instance_valid(ship):
		return
	var xf := ship.global_transform
	var hits := PackedVector4Array()
	var heat := PackedFloat32Array()
	for k in SLOTS:
		_heat[k] = maxf(0.0, _heat[k] - delta / COOL)
		var w: Vector3 = xf * _local[k]
		hits.append(Vector4(w.x, w.y, w.z, _radius[k]))
		_glow[k] = minf(_heat[k] * _heat[k], _glow[k] + delta / HEAT_UP)
		heat.append(_glow[k])
	var holes := PackedVector4Array()
	for h: Vector4 in _holes:
		var w: Vector3 = xf * Vector3(h.x, h.y, h.z)
		holes.append(Vector4(w.x, w.y, w.z, h.w))
	var hole_n := holes.size()
	holes.resize(HOLES)
	for m in _mats.values():
		m.set_shader_parameter("holes", holes)
		m.set_shader_parameter("hole_n", hole_n)
		m.set_shader_parameter("hits", hits)
		m.set_shader_parameter("hit_heat", heat)
