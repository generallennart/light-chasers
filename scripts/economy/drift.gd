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
var _nodes: Dictionary = {}          # id -> Node3D (clients)
var _beams: MeshInstance3D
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

func spawn(kind: String, n: float, pos: Vector3, vel: Vector3) -> int:
	if not multiplayer.is_server() or n <= 0.001:
		return 0
	var id := _next
	_next += 1
	_add(id, kind, n, pos, vel)
	_spawned.rpc(id, kind, n, pos, vel)
	return id


func _add(id: int, kind: String, n: float, pos: Vector3, vel: Vector3) -> void:
	items[id] = {"kind": kind, "n": n, "pos": pos, "vel": vel, "born": econ.time, "by": 0}
	if not _headless:
		_make_node(id)


func remove(id: int) -> void:
	_remove_local(id)
	_removed.rpc(id)


func _remove_local(id: int) -> void:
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
	var ships := []
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive:
			ships.append(s)
	for id in items.keys():
		var it: Dictionary = items[id]
		if econ.time - it.born > EconDefs.PICKUP_LIFE and it.by == 0:
			remove(id)
			continue
		var best = null
		var best_d := INF
		for s in ships:
			var d: float = s.global_position.distance_to(it.pos) - s.radius
			if d < EconDefs.COLLECT_RANGE and d < best_d and pulling.get(s.ship_id, 0) < _beams_of(s):
				best_d = d
				best = s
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
			for s in ships:
				if _beams_of(s) == 0 and s.global_position.distance_to(it.pos) < s.radius * 0.85 \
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
		_spawned.rpc_id(peer, id, it.kind, it.n, it.pos, it.vel)


# --- Network (clients) -----------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func _spawned(id: int, kind: String, n: float, pos: Vector3, vel: Vector3) -> void:
	_add(id, kind, n, pos, vel)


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
	var mi := MeshInstance3D.new()
	mi.mesh = Asteroids.ore_mesh(m) if m != "" else Asteroids.chunk_mesh()
	if not _mats.has(m):
		var mat := StandardMaterial3D.new()
		var col: Color = EconDefs.MATERIALS.get(m, EconDefs.MATERIALS.ferrite).color
		mat.albedo_color = Color(0.4, 0.39, 0.37).lerp(col, 0.6)
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 0.45
		mat.roughness = 0.8
		_mats[m] = mat
	mi.material_override = _mats[m]
	# Size grows with what it holds (a full ore chunk is about 3 m).
	mi.scale = Vector3.ONE * clampf(1.2 + sqrt(it.n) * 0.25, 1.2, 4.0)
	mi.position = it.pos
	mi.rotation = Vector3(randf() * TAU, randf() * TAU, 0)
	mi.set_meta("spin", Vector3(randf_range(-0.6, 0.6), randf_range(-0.6, 0.6), randf_range(-0.6, 0.6)))
	add_child(mi)
	_nodes[id] = mi


func _process(delta: float) -> void:
	if not multiplayer.is_server():
		_client_step(delta)
	if _headless:
		return
	var im: ImmediateMesh = _beams.mesh
	im.clear_surfaces()
	var any := false
	for id in _nodes:
		var it: Dictionary = items.get(id, {})
		if it.is_empty():
			continue
		var mi: Node3D = _nodes[id]
		mi.position = mi.position.lerp(it.pos, clampf(delta * 10.0, 0.0, 1.0))
		mi.rotation += mi.get_meta("spin") * delta
		var s = arena.ships.get(it.by) if it.by != 0 else null
		if s != null and s.alive:
			if not any:
				im.surface_begin(Mesh.PRIMITIVE_LINES)
				any = true
			# Tractor beam: pale, calm (never a combat colour), fading out.
			var from: Vector3 = _collector_point(s, mi.position)
			im.surface_set_color(Color(0.75, 0.9, 1.0, 0.55))
			im.surface_add_vertex(from)
			im.surface_set_color(Color(0.75, 0.9, 1.0, 0.12))
			im.surface_add_vertex(mi.position)
	if any:
		im.surface_end()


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
