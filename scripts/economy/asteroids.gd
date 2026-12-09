class_name Asteroids
extends Node3D
## Asteroids made of chunks, as Cosmoteer asteroids are grids of tiles
## (G 2026-12-09: "translate Cosmoteer to 3D"; design doc
## https://claude.ai/artifact/DTz48HamP6TQDZtjCFaf9t).
##
## Every minable rock (arena.rocks + economy rock_info) becomes a lump of
## chunks on a lattice (EconDefs.CHUNK, 6 m; bigger rocks use bigger chunks
## so none has more than about 900). A chunk is plain rock or ore. A mining
## laser cuts the exposed chunk on the way to the nearest ore; a broken ore
## chunk floats free as a pickup (Drift) holding its share of the rock's
## ore; a broken rock chunk crumbles. The rock's collision sphere shrinks
## to what is left.
##
## Every machine builds the same lumps from the rock index and position
## (deterministic), so only breaks travel over the network. A rock keeps its
## smooth look until it is first cut; then it switches to its chunks.
## Chunk offsets are in world axes from the rock's centre.

var econ: Node
var arena: Node
var models: Dictionary = {}          # rock index -> model (see _model)
var _targets: Dictionary = {}        # Vector2i(ship id, module) -> [rock, chunk]
var _views: Dictionary = {}          # rock index -> [MultiMeshInstance3D rock, MultiMeshInstance3D ore]
var _headless := false
var _mats: Dictionary = {}
static var _chunk_mesh: Mesh
static var _ore_meshes: Dictionary = {}

const NEIGHBOURS := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]


func _init(the_econ: Node = null) -> void:
	econ = the_econ
	name = "Asteroids"


func _ready() -> void:
	arena = econ.arena
	_headless = DisplayServer.get_name() == "headless"


# --- The lumps (host and clients) ----------------------------------------------------

static func ore_share(r: float) -> float:
	if r <= 9.0:
		return 0.6
	if r <= 18.0:
		return 0.35
	return 0.25


## Chunk edge for a rock of radius r.
static func chunk_size(r: float) -> float:
	return EconDefs.CHUNK if r <= EconDefs.CHUNK * 6.0 else r / 6.0


func minable(i: int) -> bool:
	if i < 0 or i >= econ.rock_info.size() or i >= arena.rocks.size():
		return false
	var info: Dictionary = econ.rock_info[i]
	return info.get("kind", "rock") == "rock" and EconDefs.MATERIALS.has(info.material) and float(info.get("start", 0.0)) > 0.0


## The lump of rock i, built on first use:
## {pts: [Vector3 offsets], at: {Vector3i: idx}, lat: [Vector3i], ore: PackedByteArray,
##  hp: PackedFloat32Array, alive: PackedByteArray, left, ore_left, per_ore, c (chunk edge), r0}
func model(i: int) -> Dictionary:
	if models.has(i):
		return models[i]
	var info: Dictionary = econ.rock_info[i]
	var r0: float = arena.rocks[i][1]
	var c := chunk_size(r0)
	var rng := RandomNumberGenerator.new()
	var centre: Vector3 = arena.rocks[i][0]
	rng.seed = hash(Vector3i(roundi(centre.x), roundi(centre.y), roundi(centre.z))) + i * 7919
	var m := {"pts": [], "at": {}, "lat": [], "c": c, "r0": r0}
	var n := ceili(r0 / c)
	# Lumpy: the surface radius wobbles with direction.
	var bumps: Array = []
	for k in 5:
		bumps.append([Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.1, 0.22)])
	for x in range(-n, n + 1):
		for y in range(-n, n + 1):
			for z in range(-n, n + 1):
				var p := Vector3(x, y, z) * c
				var limit := r0 * 0.92
				if p.length() > 0.01:
					var d := p.normalized()
					for b in bumps:
						limit += r0 * b[1] * maxf(0.0, d.dot(b[0])) - r0 * 0.06
				if p.length() <= maxf(limit, c * 0.5):
					m.at[Vector3i(x, y, z)] = m.pts.size()
					m.pts.append(p)
					m.lat.append(Vector3i(x, y, z))
	if m.pts.is_empty():
		m.at[Vector3i.ZERO] = 0
		m.pts.append(Vector3.ZERO)
		m.lat.append(Vector3i.ZERO)
	var total: int = m.pts.size()
	var ore := PackedByteArray()
	ore.resize(total)
	var hp := PackedFloat32Array()
	hp.resize(total)
	var alive := PackedByteArray()
	alive.resize(total)
	alive.fill(1)
	var amount: float = float(info.get("start", info.get("amount", 0.0)))
	var k_ore := 0
	if minable(i) and amount > 0.0:
		k_ore = clampi(roundi(total * ore_share(r0)), 1, total)
		# Big rocks keep their vein in the core; small ones are ore all over.
		var order := []
		for j in total:
			var depth: float = m.pts[j].length() / maxf(r0, 0.01)
			order.append([depth * (1.0 if r0 > 18.0 else 0.15) + rng.randf() * 0.6, j])
		order.sort()
		for q in k_ore:
			ore[order[q][1]] = 1
	m.per_ore = amount / maxf(k_ore, 1)
	var value: float = EconDefs.MATERIALS.get(info.material, {"value": 1}).value
	for j in total:
		# Toughness: rock is quick to cut; ore takes a laser about one second
		# per point of value it holds, so every material pays the same.
		hp[j] = EconDefs.ORE_TOUGH_PER_VALUE * m.per_ore * value if ore[j] == 1 else EconDefs.ROCK_TOUGH * (c / EconDefs.CHUNK)
	m.ore = ore
	m.hp = hp
	m.alive = alive
	m.left = total
	m.ore_left = k_ore
	# Ore already mined from this rock before (old saves, the snapshot) is gone.
	models[i] = m
	return m


func world_of(i: int, j: int) -> Vector3:
	return arena.rocks[i][0] + model(i).pts[j]


func _exposed(m: Dictionary, j: int) -> bool:
	var l: Vector3i = m.lat[j]
	for d in NEIGHBOURS:
		var o: int = m.at.get(l + d, -1)
		if o < 0 or m.alive[o] == 0:
			return true
	return false


## The chunk a laser at `from` should cut next on rock i: the exposed chunk
## that digs toward the nearest ore. -1 when no ore is left.
func pick_chunk(i: int, from: Vector3) -> int:
	var m := model(i)
	if m.ore_left <= 0:
		return -1
	var centre: Vector3 = arena.rocks[i][0]
	var local := from - centre
	var ore_j := -1
	var best := INF
	for j in m.pts.size():
		if m.alive[j] == 1 and m.ore[j] == 1:
			var d: float = m.pts[j].distance_squared_to(local)
			if d < best:
				best = d
				ore_j = j
	if ore_j < 0:
		return -1
	if _exposed(m, ore_j):
		return ore_j
	var goal: Vector3 = m.pts[ore_j]
	var pick := -1
	best = INF
	for j in m.pts.size():
		if m.alive[j] == 1 and _exposed(m, j):
			var sc: float = m.pts[j].distance_to(goal) + 0.5 * m.pts[j].distance_to(local)
			if sc < best:
				best = sc
				pick = j
	return pick


## Host: a laser on `ship` (module) cuts rock i for `amount` toughness.
## Returns the world point it cuts (for the beam) or null when it can't.
func cut(ship: Node, module: int, i: int, from: Vector3, amount: float):
	var key := Vector2i(ship.ship_id, module)
	var m := model(i)
	var t: Array = _targets.get(key, [])
	var j := -1
	if t.size() == 2 and t[0] == i and m.alive[t[1]] == 1:
		j = t[1]
	else:
		j = pick_chunk(i, from)
		if j < 0:
			_targets.erase(key)
			return null
		_targets[key] = [i, j]
	var at := world_of(i, j)
	if from.distance_to(at) - m.c * 0.5 > EconDefs.MINING_RANGE:
		return null
	m.hp[j] -= amount
	if m.hp[j] <= 0.0:
		_targets.erase(key)
		_break(i, j, ship)
		_broken.rpc(i, j)
	return at


func _break(i: int, j: int, by: Node = null) -> void:
	var m := model(i)
	if m.alive[j] == 0:
		return
	m.alive[j] = 0
	m.left -= 1
	var info: Dictionary = econ.rock_info[i]
	if m.ore[j] == 1:
		m.ore_left -= 1
		if multiplayer.is_server():
			var n: float = minf(m.per_ore, float(info.amount))
			info.amount = maxf(0.0, float(info.amount) - n)
			if m.ore_left <= 0:
				info.amount = 0.0
			if n > 0.0:
				var at := world_of(i, j)
				var out: Vector3 = m.pts[j].normalized() if m.pts[j].length() > 0.1 else Vector3.UP
				var push: Vector3 = out * 2.5
				if by != null:
					push += (by.global_position - at).normalized() * 1.5
				econ.drift.spawn(Items.ore(info.material), n, at, push)
				econ.on_rock_mined(by, info.material, n)
	_shrink(i)
	_show_break(i, j)


## The collision sphere follows what is left of the lump.
func _shrink(i: int) -> void:
	var m := model(i)
	var r := 0.0
	for j in m.pts.size():
		if m.alive[j] == 1:
			r = maxf(r, m.pts[j].length() + m.c * 0.6)
	arena.rocks[i][1] = maxf(r, 0.01) if m.left > 0 else 0.01


@rpc("authority", "call_remote", "reliable")
func _broken(i: int, j: int) -> void:
	if i >= 0 and i < econ.rock_info.size() and minable(i):
		_break(i, j)


## A joining player gets every chunk broken so far.
func send_state(peer: int) -> void:
	var cut_list := {}
	for i in models:
		var m: Dictionary = models[i]
		var dead := PackedInt32Array()
		for j in m.pts.size():
			if m.alive[j] == 0:
				dead.append(j)
		if not dead.is_empty():
			cut_list[i] = dead
	if not cut_list.is_empty():
		_state.rpc_id(peer, cut_list)


@rpc("authority", "call_remote", "reliable")
func _state(cut_list: Dictionary) -> void:
	for i in cut_list:
		if minable(i):
			for j in cut_list[i]:
				_break(i, j)


# --- Looks (clients) -------------------------------------------------------------------

## A rock chunk: a low-poly lump, flat shaded, so a cut asteroid reads as
## broken rock and not as a pile of boxes.
static func chunk_mesh() -> Mesh:
	if _chunk_mesh:
		return _chunk_mesh
	_chunk_mesh = _lump(1, 0.62)
	return _chunk_mesh


static func _lump(seed: int, radius: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var base := [Vector3(1, 1, 1), Vector3(-1, 1, 1), Vector3(1, -1, 1), Vector3(-1, -1, 1), Vector3(1, 1, -1),
		Vector3(-1, 1, -1), Vector3(1, -1, -1), Vector3(-1, -1, -1), Vector3(1.5, 0, 0), Vector3(-1.5, 0, 0),
		Vector3(0, 1.5, 0), Vector3(0, -1.5, 0), Vector3(0, 0, 1.5), Vector3(0, 0, -1.5)]
	var pts := PackedVector3Array()
	for p in base:
		pts.append((p as Vector3).normalized() * radius * rng.randf_range(0.85, 1.12))
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	var faces: PackedVector3Array = hull.get_debug_mesh().get_faces()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if faces.size() < 3:
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE * radius * 1.6
		st.create_from(bm, 0)
	else:
		# Hull faces in any order: wind each triangle outward.
		for f in range(0, faces.size() - 2, 3):
			var a: Vector3 = faces[f]
			var b: Vector3 = faces[f + 1]
			var c: Vector3 = faces[f + 2]
			var nrm := (b - a).cross(c - a)
			if nrm.dot((a + b + c) / 3.0) < 0.0:
				var tmp := b
				b = c
				c = tmp
			for v in [a, b, c]:
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


## An ore chunk: the lump plus studs in the material's shape (square
## Ferrite studs, Volatiles droplets, Lumen diamonds), the cue players learn.
static func ore_mesh(material: String) -> Mesh:
	if _ore_meshes.has(material):
		return _ore_meshes[material]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(chunk_mesh(), 0, Transform3D.IDENTITY)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var stud: Mesh
	match material:
		"volatiles":
			var sm := SphereMesh.new()
			sm.radius = 0.12
			sm.height = 0.3
			sm.radial_segments = 6
			sm.rings = 3
			stud = sm
		"lumen":
			var pm := PrismMesh.new()
			pm.size = Vector3(0.22, 0.3, 0.22)
			stud = pm
		_:
			var bm := BoxMesh.new()
			bm.size = Vector3.ONE * 0.22
			stud = bm
	for k in 7:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var tr := Transform3D(Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, 0)), d * 0.6)
		st.append_from(stud, 0, tr)
	st.generate_normals()
	var mesh := st.commit()
	_ore_meshes[material] = mesh
	return mesh


func _mat(material: String, ore: bool) -> Material:
	var key := material + ("_ore" if ore else "")
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.9
	if ore:
		var col: Color = EconDefs.MATERIALS.get(material, EconDefs.MATERIALS.ferrite).color
		m.albedo_color = Color(0.36, 0.35, 0.34).lerp(col, 0.55)
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 0.25
	else:
		m.albedo_color = Color(0.33, 0.32, 0.31)
	_mats[key] = m
	return m


## First cut: the smooth rock gives way to its chunks.
func _ensure_view(i: int) -> void:
	if _headless or _views.has(i):
		return
	var m := model(i)
	var info: Dictionary = econ.rock_info[i]
	var parts := []
	for ore in [false, true]:
		var mmi := MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = ore_mesh(info.material) if ore else chunk_mesh()
		var idx := []
		for j in m.pts.size():
			if (m.ore[j] == 1) == ore:
				idx.append(j)
		mm.instance_count = idx.size()
		var rng := RandomNumberGenerator.new()
		rng.seed = i * 131 + (7 if ore else 3)
		for q in idx.size():
			var j: int = idx[q]
			var b := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)).scaled(Vector3.ONE * m.c * rng.randf_range(1.05, 1.25))
			mm.set_instance_transform(q, Transform3D(b if m.alive[j] == 1 else b.scaled(Vector3.ZERO), m.pts[j]))
		mmi.multimesh = mm
		mmi.material_override = _mat(info.material, ore)
		mmi.position = arena.rocks[i][0]
		mmi.set_meta("idx", idx)
		add_child(mmi)
		parts.append(mmi)
	_views[i] = parts
	var node = arena.rock_nodes[i] if i < arena.rock_nodes.size() else null
	if node != null and is_instance_valid(node):
		node.visible = false
		node.set_meta("chunked", true)


func _show_break(i: int, j: int) -> void:
	if _headless:
		return
	_ensure_view(i)
	var m := model(i)
	var mmi: MultiMeshInstance3D = _views[i][1 if m.ore[j] == 1 else 0]
	var idx: Array = mmi.get_meta("idx")
	var q := idx.find(j)
	if q >= 0:
		var tr := mmi.multimesh.get_instance_transform(q)
		mmi.multimesh.set_instance_transform(q, Transform3D(tr.basis.scaled(Vector3.ZERO), tr.origin))
	# Dust puff where the chunk was (rock crumbles; ore pops free).
	var fx := CPUParticles3D.new()
	fx.one_shot = true
	fx.emitting = true
	fx.amount = 14
	fx.lifetime = 1.4
	fx.explosiveness = 0.9
	fx.spread = 180.0
	fx.initial_velocity_min = 1.5
	fx.initial_velocity_max = 4.0
	fx.gravity = Vector3.ZERO
	fx.damping_min = 1.0
	fx.damping_max = 2.0
	var pm := SphereMesh.new()
	pm.radius = m.c * 0.08
	pm.height = m.c * 0.16
	pm.radial_segments = 4
	pm.rings = 2
	fx.mesh = pm
	fx.color = Color(0.45, 0.43, 0.4) if m.ore[j] == 0 else EconDefs.MATERIALS.get(econ.rock_info[i].material, EconDefs.MATERIALS.ferrite).color
	fx.position = world_of(i, j)
	add_child(fx)
	get_tree().create_timer(2.0).timeout.connect(fx.queue_free)


func _process(_delta: float) -> void:
	# Tractored rocks move: their chunks follow.
	for i in _views:
		var p: Vector3 = arena.rocks[i][0]
		for mmi in _views[i]:
			if mmi.position != p:
				mmi.position = p
