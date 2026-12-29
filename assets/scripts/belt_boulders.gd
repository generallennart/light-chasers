class_name BeltBoulders
extends Node3D
## The belt's real boulders (vision 2026-12-17: what looks solid is solid),
## drawn from the galaxy's BeltField round the camera: each rock sits exactly
## on its body (BeltField sphere at local_pos, radius r) and never sticks out
## past it. Plain, dim stone: never confused with mining-cluster rocks (those
## keep their material colours). Child of the belt node at the system root,
## so BeltField's system-local positions are this node's local positions.
## Gravel under 3 m is BeltRocks (visual only).

const REACH := 3000.0      # m: drawn round the camera (bigger ones are far specks past it)
const REFRESH_MOVE := 150.0
const VARIANTS := 4        # plain rock meshes (no crystals)
const TINT := Color(0.44, 0.42, 0.4)

var field: BeltField
var sys := -1
var _mmis: Array = []      # one MultiMeshInstance3D per rock mesh
var _ranks: Array = []     # beside each: its far rocks as coarser ones (StoneRanks, or null)
var _fit: Array = []       # per variant: 1 / farthest vertex from the mesh centre
var _last := Vector3(INF, INF, INF)
var _t := 0.0


static func make(f: BeltField, sys_id: int) -> BeltBoulders:
	var n := BeltBoulders.new()
	n.name = "BeltBoulders"
	n.field = f
	n.sys = sys_id
	return n


func _ready() -> void:
	WorldArt._load_rocks()
	var mat := WorldArt.rock_material(TINT)
	for bf in field._belts.get(sys, []):
		if (bf as Dictionary).get("disc_ring", false):
			# Rock ring: the dust all round lights the dark sides a little
			# (same as the far field's rocks), so a backlit rock is a rock.
			mat = WorldArt.rock_material(TINT, Color(0.075, 0.068, 0.06))
			break
		elif bf.get("stand", false):
			# A standing belt: starlight fill, as on the far field's rocks.
			mat = WorldArt.rock_material(TINT.darkened(0.34), Color(0.055, 0.055, 0.056))
			break
	for v in VARIANTS:
		var mesh: Mesh = WorldArt._rock_meshes[v][0]
		# Fit inside the body: scale by the farthest vertex, not the box.
		var far := 0.0
		for s in mesh.get_surface_count():
			var verts: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for p in verts:
				far = maxf(far, p.length())
		_fit.append(1.0 / maxf(far, 1e-3))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = 0
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_mmis.append(mi)
		_ranks.append(StoneRanks.beside(mi))


func _process(dt: float) -> void:
	if field == null:
		return
	_t -= dt
	var mv := PhenomenaArt.main_view(self)
	var cam: Camera3D = mv.get("cam", get_viewport().get_camera_3d())
	if cam == null:
		return
	var local := to_local(cam.global_position)
	if not field.in_band(sys, local, REACH):
		if _last.x != INF:
			for mi in _mmis:
				(mi as MultiMeshInstance3D).multimesh.instance_count = 0
			for r in _ranks:
				if r != null:
					r.renew()
			_last = Vector3(INF, INF, INF)
		return
	if local.distance_to(_last) < REFRESH_MOVE and _t > 0.0:
		return
	_last = local
	_t = 1.0
	_fill(field.near(sys, local, REACH))


func _fill(list: Array) -> void:
	var per: Array = []
	for v in VARIANTS:
		per.append([])
	for b in list:
		if str(b[3]).begins_with("shard:"):
			continue   # drawn at every range by PhenomenaArt._belt_shards
		var sd: int = int(b[2])
		per[posmod(sd, VARIANTS)].append(b)
	for v in VARIANTS:
		var mm: MultiMesh = (_mmis[v] as MultiMeshInstance3D).multimesh
		var items: Array = per[v]
		mm.instance_count = items.size()
		for i in items.size():
			var b: Array = items[i]
			var rng := RandomNumberGenerator.new()
			rng.seed = int(b[2])
			var axis := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
			var basis := Basis(axis, rng.randf() * TAU)
			# Squash within the sphere only (every axis <= the radius).
			var k: float = float(b[1]) * float(_fit[v])
			basis = basis.scaled(Vector3(k, k * rng.randf_range(0.7, 1.0), k * rng.randf_range(0.75, 1.0)))
			mm.set_instance_transform(i, Transform3D(basis, b[0]))
		if _ranks[v] != null:
			_ranks[v].renew()
