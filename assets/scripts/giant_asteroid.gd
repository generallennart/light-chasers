class_name GiantAsteroid
extends Node3D
## The giant asteroid of a belt (specs/landmark-asteroid-plan.md, vision 24
## Dec): two lumps grown together, 1.4 km long, all one piece of ground. It
## neither turns nor travels, nothing breaks it and nothing can be mined from
## it. BALLS is what ships and shots meet; the picture is grown from the same
## balls (assets/src/blender/make_giant_asteroid.py: run it after a change).

const MODEL := "res://assets/models/rocks/giant_asteroid.glb"
const PLANET := preload("res://assets/shaders/planet.gdshader")
const KIND := "giant_asteroid"   # of a system's feature: {kind, pos, turn, radius, seed}
const UNIT := 430.0        # m that count as one radius for the ground's drawing
const ROUND := 700.0      # m from its middle: outside this nothing of it is in the way
const REACH := 800.0       # nothing of it lies farther from its middle
const LOOSE := 170         # boulders lying about
## [middle, radius] in metres: the big lump, the small one, the neck.
const BALLS := [
	[Vector3(-290, 0, 0), 325.0],   # its bare round carries both FLATS
	[Vector3(-420, -2, -160), 188.0],
	[Vector3(-148, -24, 90), 221.0],
	[Vector3(-482, 30, 164), 157.0],
	[Vector3(-225, 214, -30), 159.0],
	[Vector3(-229, -169, -87), 154.0],
	[Vector3(-151, 17, -172), 182.0],
	[Vector3(-329, -177, 159), 163.0],
	[Vector3(-447, -82, -17), 233.0],
	[Vector3(285, 25, 20), 205.0],
	[Vector3(267, -80, 128), 98.0],
	[Vector3(299, 143, -39), 129.0],
	[Vector3(215, -7, -52), 144.0],
	[Vector3(400, -5, -31), 143.0],
	[Vector3(387, 72, 97), 129.0],
	[Vector3(191, 75, 65), 142.0],
	[Vector3(70, 8, 5), 150.0],
	[Vector3(20, -20, -30), 160.0],
]
## The drawn ground lies up to 13 m over those balls. What is solid is each of
## them PAD thicker, and these under the highest places: there no more than 8 m
## of ground covers the solid (the smallest ship's middle keeps 9 m from it, so
## none sinks out of sight), and no solid stands more than 6 m out of the ground.
const PAD := 3.0
const FILL := [
	[Vector3(-55, -12, 8), 182.0],
	[Vector3(198, 11, 9), 161.0],
	[Vector3(13, -2, 49), 132.0],
	[Vector3(147, -7, -42), 132.0],
	[Vector3(-425, -76, 66), 183.0],
	[Vector3(239, 48, 45), 176.0],
	[Vector3(-63, -14, -26), 180.0],
	[Vector3(-348, -155, 90), 167.0],
]
## Two places where the ground happens to lie level, as fine dust settles in real
## ones: on opposite sides of the big lump, equally open, as far from its ends as
## each other. [the ground's middle, up]. Level LEVEL metres round, then easing
## back into the round of the body. A FIELD POST's slab (24 m) fits on each.
const FLATS := [
	[Vector3(-306.69, 153.02, 288.85), Vector3(-0.05100, 0.46751, 0.88252)],
	[Vector3(-273.31, -153.02, -288.85), Vector3(0.05100, -0.46751, -0.88252)],
]
const LEVEL := 34.0


## The body, turned as wanted by whoever places it. light = towards the star.
static func make(light: Vector3, seed := 1) -> GiantAsteroid:
	var a := GiantAsteroid.new()
	a.name = "GiantAsteroid"
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = _body_mesh()
	var mat := ShaderMaterial.new()
	mat.shader = PLANET
	mat.set_shader_parameter("kind", 7)
	mat.set_shader_parameter("sort", 0)
	mat.set_shader_parameter("unit", UNIT)
	mat.set_shader_parameter("lumps", [_lump(BALLS[0]), _lump(BALLS[9])])
	mat.set_shader_parameter("plain_relief", Quality.get_level() < Quality.HIGH)
	mat.set_shader_parameter("col_a", Color("75685a"))
	mat.set_shader_parameter("col_b", Color("463c34"))
	mat.set_shader_parameter("col_c", Color("94897b"))
	mat.set_shader_parameter("seed", 3.0 + seed % 40)
	mat.set_shader_parameter("spin", 0.0)
	mat.set_shader_parameter("light_dir", light.normalized())
	body.material_override = mat
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	a.add_child(body)
	if Quality.get_level() >= Quality.HIGH:   # below it may cost no more than a grey moon
		a.add_child(_boulders(body.mesh, mat, seed))
	return a


## Boulders half sunk in the rubble, none where the dust lies: they give a ship
## beside them its size. One draw; no more than 6 m of one stands out.
static func _boulders(ground: Mesh, like: ShaderMaterial, seed: int) -> MultiMeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var arr := ground.surface_get_arrays(0)
	var at: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var up: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var lie: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	WorldArt._load_rocks()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = WorldArt._rock_meshes[0][0]
	mm.instance_count = LOOSE
	var k := 0
	while k < LOOSE:
		var i := rng.randi() % at.size()
		if FLATS.any(func(f): return at[i].distance_to(f[0]) < LEVEL * 2.0) or lie[i].r > 0.35 or rng.randf() > absf(at[i].x) / 420.0:   # most of them at the ends
			continue
		var r := lerpf(2.5, 8.0, pow(rng.randf(), 2.5))
		var size := Vector3(rng.randf_range(0.8, 1.3), rng.randf_range(0.7, 1.1), rng.randf_range(0.8, 1.3)) * r
		mm.set_instance_transform(k, Transform3D(Basis.from_scale(size), at[i] - up[i] * r * 0.35))   # not turned: the drawing knows no turned copies
		k += 1
	var stone: ShaderMaterial = like.duplicate()
	stone.set_shader_parameter("unit", 1.0)
	stone.set_shader_parameter("lumps", [Vector4(0, 0, 0, 0.001), Vector4(0, 0, 0, 0.001)])
	stone.set_shader_parameter("col_c", Color("6a5e52"))
	var mi := MultiMeshInstance3D.new()
	mi.name = "Boulders"
	mi.multimesh = mm
	mi.material_override = stone
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 3500.0
	StoneRanks.beside(mi)
	return mi


static func _lump(b: Array) -> Vector4:
	var p: Vector3 = b[0] / UNIT
	return Vector4(p.x, p.y, p.z, float(b[1]) / UNIT)


## Where the asteroid of a system's feature f stands, in the system's space.
static func at(f: Dictionary) -> Transform3D:
	return Transform3D(Basis.from_euler(f.get("turn", Vector3.ZERO)), f.pos)


## The balls where it stands: [[middle, radius], ...].
static func solids(where: Transform3D) -> Array:
	return BALLS.map(func(b): return [where * (b[0] as Vector3), float(b[1]) + PAD]) + FILL.map(func(b): return [where * (b[0] as Vector3), b[1]])


## Its two lumps as whole balls round everything of theirs: what hides a name
## behind it.
static func hulls(where: Transform3D) -> Array:
	return [[where * Vector3(-300, 10, 5), 395.0], [where * Vector3(285, 25, 20), 265.0]]


## The one in system s, or {}.
static func of(s: Dictionary) -> Dictionary:
	for f in s.get("features", []):
		if str(f.kind) == KIND:
			return f
	return {}


## Its level places in the system's space: [{pos, up}, ...].
static func flats(f: Dictionary) -> Array:
	var where := at(f)
	return FLATS.map(func(p): return {"pos": where * (p[0] as Vector3), "up": (where.basis * (p[1] as Vector3)).normalized()})


## Metres from a point in the system's space to its ground, INF without one.
static func gap(s: Dictionary, local: Vector3) -> float:
	var f := of(s)
	return height(at(f).affine_inverse() * local) if not f.is_empty() else INF


## How far a look from a point along dir goes before it meets its ground, INF
## when it meets none within reach metres.
static func ahead(s: Dictionary, local: Vector3, dir: Vector3, reach: float) -> float:
	var f := of(s)
	if f.is_empty() or local.distance_to(f.pos) > REACH + reach:
		return INF
	var back := at(f).affine_inverse()
	var p := back * local
	var gone := 0.0
	while gone < reach:
		var h := height(p)
		if h < 1.0:
			return gone
		p += back.basis * dir * h
		gone += h
	return INF


## Its place in a galaxy: one, never in a home system, as many jumps from
## every home as the lanes allow, just off the rim of a rock belt. It stands
## clear of every way people fly and of the belt's openings, so it shuts none,
## but as near to a way as that leaves room, so it is met.
const OFF_WAY := 5000.0     # m between its middle and a clear or a straight way
const OFF_GATE := 9000.0
const OFF_RIM := 500.0      # m its middle keeps from the rocks' rim
static func place(g: Dictionary) -> void:
	var hops: Array = GalaxyGen._hops(g.systems.size(), g.lanes)
	var homes: Array = g.systems.filter(func(s): return not s.homes.is_empty())
	var put := {}
	var least := INF
	for s in g.systems:
		if not s.homes.is_empty() or s.jumps.size() < 2 or s.has("tangle") or s.type == RockRing.TYPE:
			continue
		var far: Array = homes.map(func(h): return int(hops[int(h.id)][int(s.id)]))
		var apart: int = far.max() - far.min() if not far.is_empty() else 0
		if apart * 1.0e6 >= least:
			continue
		var spot := _spot(s)
		if not spot.is_empty() and apart * 1.0e6 + float(spot[1]) < least:
			least = apart * 1.0e6 + float(spot[1])
			put = {"s": s, "pos": spot[0], "fair": apart == 0}
	if put.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(put.s.seed), "giant asteroid"])
	put.s.features.append({"kind": KIND, "pos": put.pos, "radius": REACH, "seed": rng.randi_range(1, 9999), "fair": put.fair,   # fair: as many jumps from every home
		"turn": Vector3(rng.randf_range(-0.35, 0.35), rng.randf_range(0.0, TAU), rng.randf_range(-0.35, 0.35))})
	put.s.keep.append([put.pos, REACH])


## [the best spot at a rim of this system's belts, m to the nearest way], or [].
static func _spot(s: Dictionary) -> Array:
	var belts: Array = s.features.filter(func(f): return BeltField.is_wall(f) or (str(f.kind) == "belt" and (f.get("stand", false) or f.get("field", false))))
	if belts.is_empty():
		return []
	var ways: Array = GalaxyGen.trips(s)
	var gates: Array = s.jumps.values()
	for i in gates.size():   # the straight ways too: it must not be what stops them
		for k in range(i + 1, gates.size()):
			ways.append([GalaxyGen._flat(gates[i]), GalaxyGen._flat(gates[k])])
	var best := []
	for f in belts:
		for n in 72:
			var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * n / 72.0)
			for rim in [float(f.radius) + OFF_RIM, float(f.inner) - OFF_RIM]:
				var p: Vector3 = out * rim
				p += out * BeltField.arc_shift(f, p)
				if BeltField.arc_k(f, p, 2.0 * OFF_RIM) <= 0.0 or p.length() > GalaxyGen.radius_of(s) * 0.93:
					continue   # beside an opening there is no belt to stand at
				var near: float = GalaxyGen.off_trip(ways, p)
				if near < OFF_WAY or (not best.is_empty() and near >= float(best[1])):
					continue
				if gates.any(func(j): return GalaxyGen._flat(j).distance_to(p) < OFF_GATE) or not GalaxyGen.is_free(s, p, REACH + 400.0):
					continue
				if s.pockets.any(func(o): return p.distance_to(o.pos) < 2500.0) or LandingSites.in_cloud(s, p):
					continue
				if s.has("station") and s.station is Vector3 and p.distance_to(s.station) < 6000.0:
					continue
				best = [p, near]
	return best


## Dev: beside the straight way between two gates of every system outside
## the homes.
static func place_test(g: Dictionary) -> void:
	for s in g.systems:
		if not s.homes.is_empty() or s.jumps.size() < 2 or s.has("tangle"):
			continue
		var ways: Array = s.jumps.values()
		s.features.append({"kind": KIND, "pos": (ways[0] as Vector3).lerp(ways[1], 0.35), "radius": REACH, "turn": Vector3(0.2, 0.7, 0.35), "seed": 1})


## How far a point (in the asteroid's own space) lies over its solid ground.
static func height(p: Vector3) -> float:
	var h := INF
	for b in BALLS:
		h = minf(h, p.distance_to(b[0]) - float(b[1]) - PAD)
	for b in FILL:
		h = minf(h, p.distance_to(b[0]) - float(b[1]))
	return h


## The lamps round level place k, as a moon's landing site has them (PostGround.
## site_marks), in the asteroid's own space: put them under a node that stands at
## at(f). They ring the level ground itself and lie on the drawn ground, which
## is no ball here. Fewer and closer in than on a moon: only this much is level.
const MARKS := 50.0   # m from its middle
static func site_marks(k: int) -> Node3D:
	var mid: Vector3 = FLATS[k][0]
	var up: Vector3 = (FLATS[k][1] as Vector3).normalized()
	var turn := PostGround._turn(up)
	var body := _body_mesh()
	var arr := body.surface_get_arrays(0)
	var at: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var near: Array = []
	for i in range(0, idx.size(), 3):
		if at[idx[i]].distance_squared_to(mid) < 90.0 * 90.0:
			near.append([at[idx[i]], at[idx[i + 1]], at[idx[i + 2]]])
	var spots: Array = []
	for n in 16:
		if n % 4 == 0:
			continue
		var from := mid + turn * Vector3(sin(TAU * n / 16.0), 0.0, cos(TAU * n / 16.0)) * MARKS + up * 40.0
		for t in near:
			var hit: Variant = Geometry3D.ray_intersects_triangle(from, -up, t[0], t[1], t[2])
			if hit == null:
				continue
			var y: Vector3 = (t[1] - t[0]).cross(t[2] - t[0]).normalized()
			y *= signf(y.dot(up))
			var x: Vector3 = y.cross(turn.z).normalized()
			spots.append(Transform3D(Basis(x, y, x.cross(y)), hit))
			break
	return PostGround.marks_at(spots, PostGround._pool(PostGround.FLAT_R, 9.0, 0.6, 3, 12))


static func _body_mesh() -> Mesh:
	var scene := (load(MODEL) as PackedScene).instantiate()
	var mesh: Mesh = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
	scene.free()
	return mesh


const STAND := 1.0   # m the drawn ground and the solid may differ where something stands
static var _ground: PackedVector3Array

## Whether something r metres round may stand at p (in the asteroid's own space):
## only where the drawn ground and the solid agree, or it would hang over the
## ground or sink into it. Every site or landing place offered here must pass.
static func stands(p: Vector3, r: float) -> bool:
	if _ground.is_empty():
		_ground = _body_mesh().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var seen := 0
	for q in _ground:
		if q.distance_squared_to(p) < r * r:
			seen += 1
			if absf(height(q)) > STAND:
				return false
	return seen > 0
