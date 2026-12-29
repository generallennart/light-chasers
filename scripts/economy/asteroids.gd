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
## smooth look until it is first cut; then it switches to its chunks, in the
## same shape, size and colour. With the last ore gone the rest falls apart:
## no rock is left standing that has nothing in it.
## Chunk offsets are in world axes from the rock's centre.

var econ: Node
var arena: Node
var models: Dictionary = {}          # rock index -> model (see _model)
var _targets: Dictionary = {}        # Vector2i(ship id, module) -> [rock, chunk]
var _views: Dictionary = {}          # rock index -> [MultiMeshInstance3D rock, MultiMeshInstance3D ore]
var _headless := false
static var _pieces: Dictionary = {}   # material and paint -> a piece with ore in it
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
## Chunk edge for a rock of radius r holding `amount` ore: sized so one ore
## chunk holds about EconDefs.ORE_PER_CHUNK (one storage square), so cutting
## shows progress every few seconds and every pickup fits a hold. Capped at
## about MAX_CHUNKS per rock; barren rock keeps the plain 6 m lattice.
const MAX_CHUNKS := 900.0
static func chunk_size(r: float, amount: float = 0.0, per_piece := EconDefs.ORE_PER_CHUNK) -> float:
	var vol := 4.19 * r * r * r
	if amount <= 0.0:
		return maxf(EconDefs.CHUNK, r / 6.0)
	var total := maxf(1.0, amount / per_piece / ore_share(r))
	var c := pow(vol / total, 1.0 / 3.0)
	c = maxf(c, pow(vol / MAX_CHUNKS, 1.0 / 3.0))
	return clampf(c, 1.5, maxf(1.5, r))


func minable(i: int) -> bool:
	if i < 0 or i >= econ.rock_info.size() or i >= arena.rocks.size():
		return false
	var info: Dictionary = econ.rock_info[i]
	return info.get("kind", "rock") == "rock" and (EconDefs.MATERIALS.has(info.material) or Items.is_rare(info.material)) and float(info.get("start", 0.0)) > 0.0


## The lump of rock i, built on first use:
## {pts: [Vector3 offsets], at: {Vector3i: idx}, lat: [Vector3i], ore: PackedByteArray,
##  hp: PackedFloat32Array, alive: PackedByteArray, left, ore_left, per_ore, c (chunk edge), r0}
func model(i: int) -> Dictionary:
	if models.has(i):
		return models[i]
	var info: Dictionary = econ.rock_info[i]
	var r0: float = arena.rocks[i][1]
	var rare := Items.is_rare(info.material)
	# Rare matter: chunks and cutting time of the Ferrite rock it replaces.
	var worth: float = float(EconDefs.ore_info(info.material).value) / (EconDefs.RARE_ROCK_WORTH if rare else 1.0)
	var c := chunk_size(r0, float(info.get("start", info.get("amount", 0.0))) * (worth if rare else 1.0) if minable(i) else 0.0, EconDefs.RARE_PER_CHUNK if rare else EconDefs.ORE_PER_CHUNK)
	var rng := RandomNumberGenerator.new()
	var centre: Vector3 = arena.rocks[i][0]
	rng.seed = hash(Vector3i(roundi(centre.x), roundi(centre.y), roundi(centre.z))) + i * 7919
	var m := {"pts": [], "at": {}, "lat": [], "c": c, "r0": r0}
	# A galaxy rock is a stretched ball (slab, shard, spire): the lump fills it.
	var skin = info.get("skin")
	var unskin := Basis.IDENTITY
	if skin is Basis:
		c = clampf(c * pow(absf((skin as Basis).determinant()) / (r0 * r0 * r0), 1.0 / 3.0), 1.5, maxf(1.5, r0))
		m.c = c
		unskin = (skin as Basis).inverse()
	var n := ceili(r0 * (1.25 if skin is Basis else 1.0) / c)
	# Lumpy: the surface radius wobbles with direction.
	var bumps: Array = []
	for k in 5:
		bumps.append([Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.1, 0.22)])
	for x in range(-n, n + 1):
		for y in range(-n, n + 1):
			for z in range(-n, n + 1):
				var p := Vector3(x, y, z) * c
				var limit := r0 * 0.92
				if skin is Basis:
					# Half a chunk sticks out past the outermost centres.
					var e := (unskin * p).length()
					limit = p.length() / maxf(e, 0.001) - c * 0.3
				elif p.length() > 0.01:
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
		if rare:
			k_ore = floori(amount / ceilf(amount / k_ore))   # whole pieces only
		# Ore all over, a little more towards the core: from wherever a ship stands it
		# sees some to cut (30 Dec; big rocks kept it in the core, and the hand had
		# nothing to do once two or three pieces were gone). Rare matter stays inside.
		var order := []
		for j in total:
			var depth: float = m.pts[j].length() / maxf(r0, 0.01)
			order.append([depth * (float(EconDefs.knob("vein_depth", 0.15)) if r0 > 18.0 else 0.15) + rng.randf() * 0.6, j])
		order.sort()
		for q in k_ore:
			ore[order[q][1]] = 1
	m.per_ore = amount / maxf(k_ore, 1)
	if rare:
		m.per_ore = floorf(m.per_ore)
	for j in total:
		# Toughness: rock is quick to cut; ore takes a laser about one second
		# per point of value it holds, so every material pays the same.
		hp[j] = EconDefs.ORE_TOUGH_PER_VALUE * m.per_ore * worth if ore[j] == 1 else EconDefs.ROCK_TOUGH * (c / EconDefs.CHUNK)
	m.ore = ore
	m.hp = hp
	m.alive = alive
	m.left = total
	m.ore_left = k_ore
	# Ore already mined from this rock before (old saves, the snapshot) is gone.
	models[i] = m
	return m


## What this rock holds has changed (StrangeField): a new lump, uncut, that shows it.
func renew(i: int) -> void:
	models.erase(i)
	for mmi in _views.get(i, []):
		mmi.queue_free()
	_views.erase(i)
	for t in _targets.keys():
		if _targets[t][0] == i:
			_targets.erase(t)
	if minable(i):
		_ensure_view(i)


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
## `skip` = the piece somebody cuts by hand (HandCut): leave it to them.
func pick_chunk(i: int, from: Vector3, skip := -1) -> int:
	var m := model(i)
	if m.ore_left <= 0:
		return -1
	var centre: Vector3 = arena.rocks[i][0]
	var local := from - centre
	var ore_j := -1
	var best := INF
	for j in m.pts.size():
		if m.alive[j] == 1 and m.ore[j] == 1 and j != skip:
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
		if m.alive[j] == 1 and j != skip and _exposed(m, j):
			var sc: float = m.pts[j].distance_to(goal) + 0.5 * m.pts[j].distance_to(local)
			if sc < best:
				best = sc
				pick = j
	return pick


## Host: a laser on `ship` (module) cuts rock i for `amount` toughness.
## Returns the world point it cuts (for the beam) or null when it can't.
func cut(ship: Node, module: int, i: int, from: Vector3, amount: float, skip := -1):
	var key := Vector2i(ship.ship_id, module)
	var m := model(i)
	var t: Array = _targets.get(key, [])
	var j := -1
	if t.size() == 2 and t[0] == i and m.alive[t[1]] == 1 and t[1] != skip:
		j = t[1]
	else:
		j = pick_chunk(i, from, skip)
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


## The piece a person's laser starts with at `at` on a rock nobody has cut yet,
## -1 = it has been cut. A whole rock is drawn as one stone with studs that say
## nothing of where its pieces lie (HUD, 29 Dec): the open bright piece nearest
## to that point, so nobody aims at a stud and cuts grey.
func first_cut(i: int, at: Vector3) -> int:
	var m := model(i)
	if m.left < m.pts.size():
		return -1
	var local: Vector3 = at - arena.rocks[i][0]
	var pick := -1
	var least := INF
	for j in m.pts.size():
		if m.ore[j] == 1 and _exposed(m, j) and m.pts[j].distance_squared_to(local) < least:
			least = m.pts[j].distance_squared_to(local)
			pick = j
	return pick


## Whether piece j of rock i is still there and open to a laser.
func open(i: int, j: int) -> bool:
	var m := model(i)
	return j >= 0 and j < m.pts.size() and m.alive[j] == 1 and _exposed(m, j)


## Host: a laser at `from` cuts piece j of rock i, the one a person looks at
## (HandCut). Where the beam ends, null = out of its reach.
func cut_piece(ship: Node, i: int, j: int, from: Vector3, amount: float):
	if not open(i, j):
		return null   # the laser beside it just broke it
	var at := world_of(i, j)
	if from.distance_to(at) > EconDefs.MINING_RANGE:
		return null
	var m := model(i)
	m.hp[j] -= amount
	if m.hp[j] <= 0.0:
		_break(i, j, ship)
		_broken.rpc(i, j)
	return at


## The first piece of rock i that a bolt flying along dir through `at` meets,
## else the outer one nearest to `at`. -1 = nothing is left.
## `strict`: only one the line itself meets.
func struck(i: int, at: Vector3, dir: Vector3, strict := false) -> int:
	var m := model(i)
	var local: Vector3 = at - arena.rocks[i][0]
	var pick := -1
	var first := INF
	var near := -1
	var least := INF
	for j in m.pts.size():
		if m.alive[j] == 0 or not _exposed(m, j):
			continue
		var to: Vector3 = m.pts[j] - local
		var along := to.dot(dir)
		if (to - dir * along).length() <= m.c * 0.6 and along < first:
			first = along
			pick = j
		if to.length_squared() < least:
			least = to.length_squared()
			near = j
	return pick if pick >= 0 or strict else near


## Host: a gunner's bolt that met rock i takes `amount` off the piece it hit
## (GunCut): the bright ones are ore, the grey ones only lie in the way.
func chip(ship: Node, i: int, at: Vector3, dir: Vector3, amount: float) -> void:
	var m := model(i)
	var j := struck(i, at, dir)
	if j < 0:
		return
	m.hp[j] -= amount * (1.0 if m.ore[j] == 1 else GunCut.GREY)
	if m.hp[j] <= 0.0:
		_break(i, j, ship)
		_broken.rpc(i, j)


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
				# It breaks into pickups of at most two squares each, all alike.
				var share := n / ceilf(n / EconDefs.PIECE_PICKUP)
				if Items.is_rare(info.material):
					share = EconDefs.PIECE_PICKUP   # whole units
				var left := n
				var k := 0
				while left > 0.01:
					var part := minf(left, share)
					var jitter := Vector3(sin(k * 2.4), cos(k * 1.7), sin(k * 3.1)) * 0.8 * minf(k, 1)
					econ.drift.spawn(EconDefs.rock_goods(info), part, at + jitter * m.c * 0.4, push + jitter, int(info.get("system", -1)))
					left -= part
					k += 1
				econ.on_rock_mined(by, info.material, n)
	if m.ore_left <= 0:
		# Empty: what is left falls apart, for ships and shots too.
		m.alive.fill(0)
		m.left = 0
	_shrink(i)
	_show_break(i, j)
	WorkSound.piece(arena, world_of(i, j))
	if m.left <= 0:
		arena.rock_gone(i)
		_crumble(i)


## The collision sphere follows what is left of the lump.
func _shrink(i: int) -> void:
	var m := model(i)
	var r := 0.0
	for j in m.pts.size():
		if m.alive[j] == 1:
			r = maxf(r, m.pts[j].length() + m.c * 0.6)
	arena.rocks[i][1] = clampf(r, 0.01, m.r0) if m.left > 0 else 0.01   # never bigger than before the cut


@rpc("authority", "call_remote", "reliable")
func _broken(i: int, j: int) -> void:
	if i >= 0 and i < econ.rock_info.size() and minable(i):
		_break(i, j)


## The worked-out rest shrinks away in a cloud of dust.
func _crumble(i: int) -> void:
	if _headless or not _views.has(i):
		return
	var m := model(i)
	for mmi in _views[i]:
		var tw := create_tween()
		tw.tween_property(mmi, "scale", Vector3.ONE * 0.01, 1.2).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.tween_callback(mmi.hide)
	_dust(arena.rocks[i][0], m.r0 * 0.15, 60, float(m.r0) * 0.5, Color(0.45, 0.43, 0.4))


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
	_chunk_mesh = _lump(1, 0.7)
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
	st.set_smooth_group(-1)   # flat faces, as on the uncut rock
	if faces.size() < 3:
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE * radius * 1.6
		st.create_from(bm, 0)
	else:
		# Hull faces in any order: wind each triangle clockwise seen from outside,
		# or one looks at the lump's inside, lit from the wrong side.
		for f in range(0, faces.size() - 2, 3):
			var a: Vector3 = faces[f]
			var b: Vector3 = faces[f + 1]
			var c: Vector3 = faces[f + 2]
			var nrm := (b - a).cross(c - a)
			if nrm.dot((a + b + c) / 3.0) > 0.0:
				var tmp := b
				b = c
				c = tmp
			for v in [a, b, c]:
				st.set_color(Color(0.82, 0.82, 0.82))
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


## An ore chunk: the lump plus studs in the material's shape (square
## Ferrite studs, Volatiles droplets). Rare matter of any kind is a darker lump
## with long bright spikes standing straight out, as on the uncut rock.
## lump: the shade of the stone between the studs. split: two
## surfaces, stone and ore; else one, for loose chunks (one piece to draw).
static func ore_mesh(material: String, lump := Color(0.42, 0.42, 0.42), split := false) -> Mesh:
	var key := material + lump.to_html() + str(split)
	if _ore_meshes.has(key):
		return _ore_meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	# Vertex colour = shade: the lump stays rock-dark, the studs take the
	# material's full colour and glow (see _mat).
	var rare := Items.is_rare(material)
	# The stone of an ore piece is darker than any rock and its studs are pale:
	# one or the other stands out, on a bright rock and on a dark one.
	_append_shaded(st, chunk_mesh(), Transform3D.IDENTITY, lump.darkened(0.65 if split else 0.45 if rare else 0.0))
	var mesh := ArrayMesh.new()
	if split:
		st.generate_normals()
		st.commit(mesh)
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	if rare:
		var form: Mesh = OreForms.of(material, true)   # the outline it has on the uncut rock
		var faces: int = form.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() / 3
		var many := clampi(150 / faces, 5, 9)   # a cut rock has hundreds of pieces: Low counts the faces
		for k in many:
			var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
			_append_shaded(st, form, Transform3D(Basis(Quaternion(Vector3.UP, d)) * Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3.ONE * rng.randf_range(0.65, 0.9) * (1.0 + 0.04 * (9 - many))), d * 0.76), Color.WHITE)
	else:
		for k in STUDS:   # evenly round the piece
			var y := 1.0 - (2.0 * k + 1.0) / STUDS
			var d := Vector3(sqrt(1.0 - y * y) * cos(k * 2.4), y, sqrt(1.0 - y * y) * sin(k * 2.4))
			_stud(st, Transform3D(Basis(Quaternion(Vector3.UP, d)) * Basis(Vector3.UP, rng.randf() * TAU), d * 1.1), 8 if material == "volatiles" else 4)
	st.generate_normals()
	st.commit(mesh)
	_ore_meshes[key] = mesh
	return mesh


const STUDS := 7

## What can be cut by hand carries these: studs with a pale top and dark sides, standing
## out of the stone. Square for Ferrite, round for Volatiles, as their signs are.
static func _stud(st: SurfaceTool, at: Transform3D, corners: int) -> void:
	var low: Array = []
	var top: Array = []
	for k in corners:
		var out := Vector3(cos(k * TAU / corners), 0.0, -sin(k * TAU / corners)) * (0.5 if corners == 4 else 0.42)
		low.append(at * (out * 1.18 + Vector3.DOWN * 0.45))
		top.append(at * out)
	for k in corners:
		var n := (k + 1) % corners
		for v: Vector3 in [low[k], top[n], low[n], low[k], top[k], top[n]]:
			st.set_color(Color(0.2, 0.2, 0.2))
			st.add_vertex(v)
		if k > 0 and n > 0:
			for v: Vector3 in [top[0], top[n], top[k]]:
				st.set_color(Color.WHITE)
				st.add_vertex(v)


static func _append_shaded(st: SurfaceTool, mesh: Mesh, tr: Transform3D, shade: Color) -> void:
	var arr: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx = arr[Mesh.ARRAY_INDEX]
	var order: Array = []
	if idx != null and (idx as PackedInt32Array).size() > 0:
		order = Array(idx)
	else:
		order = range(verts.size())
	for v in order:
		st.set_color(shade)
		st.add_vertex(tr * verts[v])


## The rock's own paint (World art tint), so chunks match the lump they
## replace. Falls back to a neutral grey.
func _rock_tint(i: int) -> Color:
	var node = arena.rock_nodes[i] if i < arena.rock_nodes.size() else null
	if node != null and is_instance_valid(node):
		# Galaxy rocks hold the model one level down; studs are not the stone.
		var todo: Array = node.get_children()
		while not todo.is_empty():
			var c: Node = todo.pop_front()
			if c.has_meta("stud"):
				continue
			if c is MeshInstance3D and c.material_override is StandardMaterial3D:
				return (c.material_override as StandardMaterial3D).albedo_color
			if c is MeshInstance3D and c.material_override is ShaderMaterial and c.material_override.get_shader_parameter("tint") != null:
				# WorldArt.rock_material: the paint is the tint times what the mesh carries.
				var t: Color = (c.material_override.get_shader_parameter("tint") as Color).srgb_to_linear()
				var own := _mesh_shade(c.mesh)
				return Color(t.r * own.r, t.g * own.g, t.b * own.b).linear_to_srgb()
			todo.append_array(c.get_children())
	return Color(0.43, 0.41, 0.38)


static var _shades := {}
## The mean of a mesh's own (linear) vertex colours.
static func _mesh_shade(mesh: Mesh) -> Color:
	if mesh == null:
		return Color.WHITE
	if not _shades.has(mesh):
		var sum := Color(0, 0, 0)
		var cols = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		for c: Color in (cols if cols != null else []):
			sum += c
		_shades[mesh] = sum / cols.size() if cols != null and cols.size() > 0 else Color.WHITE
	return _shades[mesh]


## A piece with ore in it: the stone in the rock's own paint, the ore as bright
## as it stood on the uncut rock, so it still stands out.
func _ore_piece(material: String, tint: Color) -> Mesh:
	var key := "%s_%s" % [material, tint.to_html()]
	if not _pieces.has(key):
		var mesh: ArrayMesh = ore_mesh(material, Color(0.82, 0.82, 0.82), true).duplicate()
		mesh.surface_set_material(0, WorldArt.rock_material(tint))
		mesh.surface_set_material(1, preload("res://scripts/economy/econ_view.gd").stud_look(material, true))
		_pieces[key] = mesh
	return _pieces[key]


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
		mm.mesh = _ore_piece(info.material, _rock_tint(i)) if ore else chunk_mesh()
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
		if not ore:
			mmi.material_override = WorldArt.rock_material(_rock_tint(i))   # the uncut rock's own
		mmi.position = arena.rocks[i][0]
		mmi.set_meta("idx", idx)
		add_child(mmi)
		parts.append(mmi)
	_views[i] = parts
	var node = arena.rock_nodes[i] if i < arena.rock_nodes.size() else null
	if node != null and is_instance_valid(node):
		node.visible = false
		node.set_meta("chunked", true)


## The outline of piece j on the screen of cam, closed; empty while the rock is
## in one piece still, or the piece is gone or behind the eye.
func outline(i: int, j: int, cam: Camera3D) -> PackedVector2Array:
	var m := model(i)
	if not _views.has(i) or j < 0 or j >= m.pts.size() or m.alive[j] == 0:
		return PackedVector2Array()
	var mmi: MultiMeshInstance3D = _views[i][1 if m.ore[j] == 1 else 0]
	var q: int = mmi.get_meta("idx").find(j)
	if q < 0:
		return PackedVector2Array()
	var tr: Transform3D = mmi.global_transform * mmi.multimesh.get_instance_transform(q)
	var flat := PackedVector2Array()
	for v in _corners():
		var at := tr * v
		if cam.is_position_behind(at):
			return PackedVector2Array()
		flat.append(cam.unproject_position(at))
	return Geometry2D.convex_hull(flat)


static var _corner := PackedVector3Array()

static func _corners() -> PackedVector3Array:
	if _corner.is_empty():
		var seen := {}
		for v in chunk_mesh().get_faces():
			seen[v] = true
		_corner = PackedVector3Array(seen.keys())
	return _corner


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
	_dust(world_of(i, j), m.c * 0.08, 14, 4.0, Color(0.45, 0.43, 0.4) if m.ore[j] == 0 else EconDefs.ore_info(econ.rock_info[i].material).color)


func _dust(at: Vector3, grain: float, amount: int, speed: float, col: Color) -> void:
	var fx := CPUParticles3D.new()
	fx.one_shot = true
	fx.emitting = true
	fx.amount = amount
	fx.lifetime = 1.4
	fx.explosiveness = 0.9
	fx.spread = 180.0
	fx.initial_velocity_min = speed * 0.4
	fx.initial_velocity_max = speed
	fx.gravity = Vector3.ZERO
	fx.damping_min = 1.0
	fx.damping_max = 2.0
	var pm := PrismMesh.new()   # chips, not pebbles
	pm.size = Vector3(2.2, 2.0, 1.6) * grain
	fx.mesh = pm
	fx.color = col
	fx.position = at
	add_child(fx)
	get_tree().create_timer(2.0).timeout.connect(fx.queue_free)


func _process(_delta: float) -> void:
	# Tractored rocks move: their chunks follow.
	for i in _views:
		var p: Vector3 = arena.rocks[i][0]
		for mmi in _views[i]:
			if mmi.position != p:
				mmi.position = p
