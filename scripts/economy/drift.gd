class_name Drift
extends Node3D
## Things floating in space that a ship can take aboard: ore from broken
## asteroid chunks (and later crates from wrecks and spilled storage).
## Cosmoteer's resource drops, in 3D (design doc:
## https://claude.ai/artifact/DTz48HamP6TQDZtjCFaf9t).
##
## How they come aboard (crew never go outside, G's rule):
## - a COLLECTOR part's four tractor beams pull pickups within
##   EconDefs.COLLECT_RANGE into any storage square with room;
## - with no collector, a pickup the hull touches slowly (below
##   EconDefs.SCOOP_SPEED) is scooped into storage: a slow fallback;
## - with no room left, pulled pickups hang on the tether beside the ship.
## Anyone's collector can take any pickup: raiding a farmer works.
##
## Host-authoritative. Clients get spawn/pull/remove events and move the
## pickups the same way between them.

var econ: Node
var arena: Node
## id -> {kind, n, pos, vel, born, by (ship id pulling it, 0 none)}
var items: Dictionary = {}
var _next := 1
## The crew's armful of rare matter (0.36 m) as it drifts: about 2.5 m.
const RARE_SCALE := 7.0

var _nodes: Dictionary = {}          # id -> Node3D (clients)
var _beams: MeshInstance3D
var _tractors := {}   # pickup id -> ArtFx.tractor_beam
var _beam_mat: StandardMaterial3D
var _headless := false
var _mats: Dictionary = {}


func _init(the_econ: Node = null) -> void:
	econ = the_econ
	name = "Drift"


func _ready() -> void:
	arena = econ.arena
	_headless = DisplayServer.get_name() == "headless"
	if not _headless:
		_beams = MeshInstance3D.new()
		_beams.mesh = ImmediateMesh.new()
		_beam_mat = StandardMaterial3D.new()
		_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_beam_mat.vertex_color_use_as_albedo = true
		_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_beams.material_override = _beam_mat
		add_child(_beams)


# --- Host -----------------------------------------------------------------------------

## sys = the system it floats in (space-local); -1 = read off the position
## (stage-A fallback for old callers).
func spawn(kind: String, n: float, pos: Vector3, vel: Vector3, sys := -1) -> int:
	if not multiplayer.is_server() or n <= 0.001:
		return 0
	if sys < 0:
		sys = econ.sys_at(pos)
	var id := _next
	_next += 1
	_add(id, kind, n, pos, vel, sys)
	_spawned.rpc(id, kind, n, pos, vel, sys)
	return id


func _add(id: int, kind: String, n: float, pos: Vector3, vel: Vector3, sys := -1) -> void:
	items[id] = {"kind": kind, "n": n, "pos": pos, "vel": vel, "born": econ.time, "by": 0, "sys": sys}
	if not _headless:
		_make_node(id)


func remove(id: int) -> void:
	_remove_local(id)
	_removed.rpc(id)


func _remove_local(id: int) -> void:
	var it: Dictionary = items.get(id, {})
	if not it.is_empty() and (it.by != 0 or econ.time - it.born < EconDefs.PICKUP_LIFE - 1.0):
		WorkSound.stored(arena, it.kind, it.pos, it.by)
	items.erase(id)
	if _nodes.has(id):
		_nodes[id].queue_free()
		_nodes.erase(id)


## Collector beams per ship: 4 per working collector (Cosmoteer).
func _beams_of(s: Node) -> int:
	if not s.alive or not s.has_power():
		return 0
	var n := 0
	for i in s.types.size():
		if s.types[i] == "collector" and s.hp[i] > 0.0 and s.is_online(i):
			n += 4
	return n


## Host, every physics tick.
func step(delta: float) -> void:
	if items.is_empty():
		return
	var pulling := {}      # ship id -> pickups it pulls now
	var changed := []
	# Who pulls what: the nearest ship with a free beam in range.
	var ships := []   # [ship, its system, place, radius]: none of it changes in here, and every piece asks every ship
	var beams := {}   # ship -> its beams, counted once a step: nothing in here breaks or switches off a collector
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive:
			ships.append([s, econ.sys_of(s), s.global_position, s.radius])
			beams[s] = _beams_of(s)
	for id in items.keys():
		var it: Dictionary = items[id]
		if econ.time - it.born > EconDefs.PICKUP_LIFE and it.by == 0:
			remove(id)
			continue
		var best = null
		var best_d := INF
		var isys: int = int(it.get("sys", -1))
		for e: Array in ships:
			if isys >= 0 and e[1] >= 0 and e[1] != isys:   # Economy.same_sys
				continue
			var d: float = e[2].distance_to(it.pos) - e[3]
			if d < EconDefs.COLLECT_RANGE and d < best_d and pulling.get(e[0].ship_id, 0) < beams[e[0]]:
				best_d = d
				best = e[0]
		var by: int = best.ship_id if best != null else 0
		if best != null:
			pulling[by] = pulling.get(by, 0) + 1
		if by != it.by:
			it.by = by
			changed.append(id)
		if best != null:
			var to: Vector3 = best.global_position - it.pos
			var dist := to.length()
			var hold: float = best.radius + 4.0
			if dist <= hold + 1.0 and _try_store(best, id):
				continue
			# Pull in, or hang on the tether beside a full ship.
			var full: bool = econ.store().room_for(best, it.kind) <= 0.0
			var goal: Vector3 = best.global_position - to.normalized() * (hold if full else 0.0)
			var want: Vector3 = (goal - it.pos).limit_length(EconDefs.PULL_SPEED) + best.velocity
			it.vel = it.vel.lerp(want, clampf(delta * 3.0, 0.0, 1.0))
		else:
			it.vel *= pow(0.9, delta)
			# Hull scoop: a ship with no collector touching a pickup slowly.
			for e: Array in ships:
				if e[2].distance_to(it.pos) >= e[3] * 0.85:
					continue
				var s = e[0]
				if beams[s] == 0 and Economy.same_sys(isys, e[1]) \
						and (s.velocity - it.vel).length() < EconDefs.SCOOP_SPEED:
					if _try_store(s, id):
						break
			if not items.has(id):
				continue
		it.pos += it.vel * delta
	if not changed.is_empty():
		var by := PackedInt32Array()
		var ids := PackedInt32Array()
		for id in changed:
			if items.has(id):
				ids.append(id)
				by.append(items[id].by)
		_pull.rpc(ids, by)


## Put as much of pickup id into ship s's storage as fits. True if it is
## all aboard (and gone).
func _try_store(s: Node, id: int) -> bool:
	var it: Dictionary = items.get(id, {})
	if it.is_empty():
		return true
	var got: float = econ.store().put(s, it.kind, it.n)
	if got <= 0.0:
		s.set_meta("hold_full", true)
		return false
	it.n -= got
	econ.on_collected(s, it.kind, got)
	if it.n <= 0.001:
		remove(id)
		return true
	_amount.rpc(id, it.n)
	return false


## A joining player gets everything afloat.
func send_state(peer: int) -> void:
	for id in items:
		var it: Dictionary = items[id]
		_spawned.rpc_id(peer, id, it.kind, it.n, it.pos, it.vel, int(it.get("sys", -1)))


# --- Network (clients) -----------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func _spawned(id: int, kind: String, n: float, pos: Vector3, vel: Vector3, sys := -1) -> void:
	_add(id, kind, n, pos, vel, sys)


@rpc("authority", "call_remote", "reliable")
func _removed(id: int) -> void:
	_remove_local(id)


@rpc("authority", "call_remote", "reliable")
func _amount(id: int, n: float) -> void:
	if items.has(id):
		items[id].n = n


@rpc("authority", "call_remote", "reliable")
func _pull(ids: PackedInt32Array, by: PackedInt32Array) -> void:
	for k in ids.size():
		if items.has(ids[k]):
			items[ids[k]].by = by[k]


## Clients move pickups the same way the host does (pull toward the ship,
## or drift), so only events travel.
func _client_step(delta: float) -> void:
	for id in items:
		var it: Dictionary = items[id]
		var s = arena.ships.get(it.by) if it.by != 0 else null
		if s != null and s.alive:
			var to: Vector3 = s.global_position - it.pos
			var goal: Vector3 = s.global_position - to.normalized() * (s.radius + 4.0)
			var want: Vector3 = (goal - it.pos).limit_length(EconDefs.PULL_SPEED) + s.velocity
			it.vel = it.vel.lerp(want, clampf(delta * 3.0, 0.0, 1.0))
		else:
			it.vel *= pow(0.9, delta)
		it.pos += it.vel * delta


# --- Looks -------------------------------------------------------------------------------

func _make_node(id: int) -> void:
	var it: Dictionary = items[id]
	var m := Items.material(it.kind)
	if Items.is_rare(it.kind):
		# Rare matter (caches, strange finds): the very thing the crew carry,
		# big. Told apart by its shape first: a violet cross in a cage, a
		# white shard, a ring; never mistaken for scrap or ore.
		var thing: Node3D = GoodsArt.item(it.kind) if it.kind in GoodsArt.ITEMS else FabArt.item(it.kind)
		thing.scale = Vector3.ONE * RARE_SCALE
		thing.position = it.pos
		thing.rotation = Vector3(randf_range(-0.5, 0.5), randf() * TAU, 0)
		thing.set_meta("spin", Vector3(0, randf_range(0.3, 0.6), 0))
		add_child(thing)
		_nodes[id] = thing
		return
	var mi := MeshInstance3D.new()
	var scrap := not Items.is_ore(it.kind)
	mi.mesh = _scrap_mesh() if scrap else (Asteroids.ore_mesh(m) if m != "" else Asteroids.chunk_mesh())
	if scrap and not _mats.has("scrap_" + m):
		# Salvage: torn hull plate and frame, bare metal with a faint
		# glint of what it melts down to, so it reads apart from ore.
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		sm.albedo_color = Color(0.68, 0.67, 0.64)
		sm.metallic = 0.6
		sm.roughness = 0.55
		sm.emission_enabled = true
		sm.emission = EconDefs.MATERIALS.get(m, EconDefs.MATERIALS.ferrite).color
		sm.emission_energy_multiplier = 0.2
		_mats["scrap_" + m] = sm
	if scrap:
		mi.material_override = _mats["scrap_" + m]
	elif not _mats.has(m):
		var mat := StandardMaterial3D.new()
		var col: Color = EconDefs.MATERIALS.get(m, EconDefs.MATERIALS.ferrite).color
		mat.albedo_color = Color(0.4, 0.39, 0.37).lerp(col, 0.4) * Color(0.45, 0.45, 0.45)   # duller than ore still in the rock: that is what a gunner shoots at
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 0.15
		mat.roughness = 0.8
		_mats[m] = mat
	if not scrap:
		mi.material_override = _mats[m]
	# Size grows with what it holds (a full ore chunk is about 3 m).
	mi.scale = Vector3.ONE * clampf(1.2 + sqrt(it.n) * 0.25, 1.2, 4.0)
	mi.position = it.pos
	mi.rotation = Vector3(randf() * TAU, randf() * TAU, 0)
	mi.set_meta("spin", Vector3(randf_range(-0.6, 0.6), randf_range(-0.6, 0.6), randf_range(-0.6, 0.6)))
	add_child(mi)
	_nodes[id] = mi


static var _scrap: Mesh


## A piece of wreck: a bent plate, a frame beam and a box of guts.
static func _scrap_mesh() -> Mesh:
	if _scrap:
		return _scrap
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var parts := [[Vector3(0.9, 0.08, 0.7), Transform3D(Basis.from_euler(Vector3(0.15, 0.3, 0.1)), Vector3(0, 0, 0)), Color(0.85, 0.85, 0.85)],
		[Vector3(0.9, 0.08, 0.45), Transform3D(Basis.from_euler(Vector3(0.7, 0.3, 0.1)), Vector3(0.05, 0.22, 0.5)), Color(0.7, 0.7, 0.7)],
		[Vector3(0.14, 0.14, 1.2), Transform3D(Basis.from_euler(Vector3(0.0, 0.5, 0.2)), Vector3(-0.2, 0.12, 0.1)), Color(0.5, 0.5, 0.5)],
		[Vector3(0.35, 0.3, 0.3), Transform3D(Basis.from_euler(Vector3(0.3, 0.8, 0.0)), Vector3(0.25, 0.15, -0.15)), Color(0.4, 0.4, 0.42)]]
	for p in parts:
		var bm := BoxMesh.new()
		bm.size = p[0]
		Asteroids._append_shaded(st, bm, p[1], p[2])
	st.generate_normals()
	_scrap = st.commit()
	return _scrap


func _process(delta: float) -> void:
	if not multiplayer.is_server():
		_client_step(delta)
	if _headless:
		return
	var live := {}
	for id in _nodes:
		var it: Dictionary = items.get(id, {})
		if it.is_empty():
			continue
		var mi: Node3D = _nodes[id]
		mi.position = mi.position.lerp(it.pos, clampf(delta * 10.0, 0.0, 1.0))
		mi.rotation += mi.get_meta("spin") * delta
		var s = arena.ships.get(it.by) if it.by != 0 else null
		if s != null and s.alive:
			# Tractor beam (art): a pale ribbon with bands drifting toward the ship.
			var b: Node3D = _tractors.get(id)
			if b == null:
				b = ArtFx.tractor_beam()
				add_child(b)
				_tractors[id] = b
			ArtFx.tractor_set(b, _collector_point(s, mi.position), mi.position)
			live[id] = true
	for id in _tractors.keys():
		if not live.has(id):
			(_tractors[id] as Node).queue_free()
			_tractors.erase(id)


func _collector_point(s: Node, toward: Vector3) -> Vector3:
	var best: Vector3 = s.global_position
	var best_d := INF
	for i in s.types.size():
		if s.types[i] == "collector" and s.hp[i] > 0.0:
			var p: Vector3 = s.global_transform * s.cell_pos(i)
			var d := p.distance_squared_to(toward)
			if d < best_d:
				best_d = d
				best = p
	return best
