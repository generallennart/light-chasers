class_name RoomSeal
extends RefCounted
## The Crystal's closed room (G, races.md: "every 1.5 min can disable entry
## to a room for 8 s"). Nobody gets IN, friend or foe, on foot, by ladder,
## beam, pod or hatch; whoever is inside may leave (vision's yes to call 6).
## A room is one part; corridors cannot be closed. Kept on the ship:
## sealed {tile: part}, seal_left {part: seconds}; every peer counts down.

const SECS := 8.0
const COOL := 90.0


## The room's part at a tile, or -1 (corridor, no floor).
static func room_at(s: Node, t: Vector3i) -> int:
	for i in ShipInterior.tiles(s).get(t, []):
		if not Defs.family(s.types[i]) in ["hull", "hatch"] and s.hp[i] > 0.0:
			return i
	return -1


static func start(s: Node, part: int) -> void:
	var on: Dictionary = s.sealed.duplicate()
	for t in ShipInterior.tiles(s):
		if part in ShipInterior.tiles(s)[t]:
			on[t] = part
	s.sealed = on
	s.seal_left[part] = SECS
	_picture(s, part)


static func step(s: Node, delta: float) -> void:
	for part in s.seal_left.keys():
		s.seal_left[part] -= delta
		var ice: Node3D = s.interior.get_node_or_null("Seal%d" % part) if s.interior else null
		if ice:
			ice.scale.y = clampf(s.seal_left[part] / 0.5, 0.05, 1.0)
		if s.seal_left[part] > 0.0:
			continue
		s.seal_left.erase(part)
		var on: Dictionary = s.sealed.duplicate()
		for t in on.keys():
			if on[t] == part:
				on.erase(t)
		s.sealed = on
		if ice:
			ice.queue_free()


## Every peer: who just walked out of a closed room, and through which side.
static func note(arena: Node, s: Node) -> void:
	var last: Dictionary = s.get_meta("seal_last", {})
	for p in arena.avatar_pos:
		if arena.avatar_pos[p][0] != s.ship_id:
			last.erase(p)
			continue
		var t := ShipInterior.tile_of(arena.avatar_pos[p][1])
		var was: Vector3i = last.get(p, t)
		if was != t and s.sealed.has(was) and s.sealed.get(t, -1) != s.sealed[was]:
			s.seal_out[ShipInterior.door_key(was, t)] = Defs.game_time()
		last[p] = t
	s.set_meta("seal_last", last)


## Does a closed room stop a step from tile a to tile b?
static func stops(s: Node, a: Vector3i, b: Vector3i) -> bool:
	return not s.sealed.is_empty() and s.sealed.has(b) and s.sealed[b] != s.sealed.get(a, -1)


## The closed room you are in, or whose way in is within arm's reach; -1.
static func near(s: Node, local: Vector3) -> int:
	if s.sealed.is_empty():
		return -1
	var t := ShipInterior.tile_of(local)
	if s.sealed.has(t):
		return s.sealed[t]
	for d: Vector3i in ShipInterior.FLAT:
		if s.sealed.has(t + d) and ShipInterior.connected(s, t, t + d) and local.distance_to(ShipInterior.tile_center(t + d)) < ShipInterior.TILE * 1.4:
			return s.sealed[t + d]
	return -1


## Where somebody comes out who arrives from elsewhere: beside a closed room.
static func beside(s: Node, t: Vector3i) -> Vector3i:
	if not s.sealed.has(t):
		return t
	var best := t
	var best_d := INF
	for k in ShipInterior.tiles(s):
		if s.sealed.has(k) or not ShipInterior.walkable(s, k):
			continue
		var d := Vector3(k - t).length() + (4.0 if k.y != t.y else 0.0)
		if d < best_d:
			best_d = d
			best = k
	return best


## The ways into a room (closed or not): [tile inside, tile outside].
static func ways(s: Node, part: int) -> Array:
	var out := []
	for t in ShipInterior.tiles(s):
		if not part in ShipInterior.tiles(s)[t]:
			continue
		for d: Vector3i in ShipInterior.FLAT:
			var n: Vector3i = t + d
			if not part in ShipInterior.tiles(s).get(n, []) and ShipInterior.walkable(s, n) and ShipInterior.connected(s, t, n):
				out.append([t, n])
	return out


## Stand-in picture until art's: a row of pale spikes across each way in.
static func _picture(s: Node, part: int) -> void:
	if DisplayServer.get_name() == "headless" or s.interior == null:
		return
	var root := Node3D.new()
	root.name = "Seal%d" % part
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.8, 0.95, 1.0, 0.75)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = Color(0.5, 0.75, 0.9)
	m.emission_energy_multiplier = 0.35
	m.roughness = 0.15
	for w in ways(s, part):
		var a := ShipInterior.tile_center(w[0])
		var b := ShipInterior.tile_center(w[1])
		var side := (b - a).cross(Vector3.UP).normalized()
		for k in 5:
			var p := MeshInstance3D.new()
			var c := CylinderMesh.new()
			c.radial_segments = 5
			c.rings = 1
			c.top_radius = 0.02
			c.bottom_radius = 0.24
			c.height = 1.3 + 0.35 * float((k * 7) % 3)
			c.material = m
			p.mesh = c
			p.position = (a + b) * 0.5 + side * (k - 2) * 0.32 + Vector3(0, c.height * 0.5, 0)
			p.rotation = Vector3(0.12 * (k % 2), k, 0.16 * (k - 2))
			root.add_child(p)
	s.interior.add_child(root)
