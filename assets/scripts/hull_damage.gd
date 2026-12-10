class_name HullDamage
extends Node
## Per-ship hull damage looks (G 2026-12-10): every hit leaves ragged soot
## that darkens the plates around it, ember-red while fresh, and damaged parts
## crack (Art.set_damage sets the per-part instance uniforms). One overlay
## material per ship (hull_damage.gdshader); only parts near a hit or with
## cracks carry the overlay, so undamaged hulls cost nothing extra.

const SHADER := preload("res://assets/shaders/hull_damage.gdshader")
const SLOTS := 12
const COOL := 2.5          # seconds for a hit's ember to cool

var ship: Node3D
var mat: ShaderMaterial
var _local: Array = []     # Vector3 ship-local
var _radius: Array = []
var _heat: Array = []
var _next := 0
var _covered := {}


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
	mat = ShaderMaterial.new()
	mat.shader = SHADER
	mat.render_priority = 1
	for k in SLOTS:
		_local.append(Vector3.ZERO)
		_radius.append(0.0)
		_heat.append(0.0)


## Put the overlay on one part's meshes (idempotent).
func cover(holder: Node3D) -> void:
	if holder == null or _covered.has(holder):
		return
	_covered[holder] = true
	for n in holder.find_children("*", "MeshInstance3D", true, false):
		var g := n as MeshInstance3D
		if g.material_override is ShaderMaterial:
			continue   # glow / plume / special shaders stay clean
		g.material_overlay = mat


## A hit at a world position: soot of `radius` metres around it.
func add_hit(world_pos: Vector3, radius: float) -> void:
	if ship == null:
		return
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
	var reach: float = radius + float(ship.get("CELL") if ship.get("CELL") != null else 2.0)
	for i in meshes.size():
		if is_instance_valid(meshes[i]) and ship.cell_pos(i).distance_to(lp) <= reach:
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
		heat.append(_heat[k] * _heat[k])
	mat.set_shader_parameter("hits", hits)
	mat.set_shader_parameter("hit_heat", heat)
