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


## `team`: whose Crystal closed it (its light tint), -1 = the ship's own.
static func start(s: Node, part: int, team := -1) -> void:
	var on: Dictionary = s.sealed.duplicate()
	for t in ShipInterior.tiles(s):
		if part in ShipInterior.tiles(s)[t]:
			on[t] = part
	s.sealed = on
	s.seal_left[part] = SECS
	_picture(s, part, s.team if team < 0 else team)
	RaceSound.room(s, part, "crystal_close")


static func step(s: Node, delta: float) -> void:
	for part in s.seal_left.keys():
		s.seal_left[part] -= delta
		for wall: CrystalWall in _walls(s, part).values():
			wall.left = s.seal_left[part]   # at 0 it drops and clears itself away
		if s.seal_left[part] > 0.0:
			continue
		s.seal_left.erase(part)
		RaceSound.room(s, part, "crystal_open")
		var on: Dictionary = s.sealed.duplicate()
		for t in on.keys():
			if on[t] == part:
				on.erase(t)
		s.sealed = on
		var all: Dictionary = s.get_meta("seal_walls", {})
		all.erase(part)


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
	for d in [1, -1]:
		var n: Vector3i = t + Vector3i(0, d, 0)
		if s.sealed.has(n) and ShipInterior.has_ladder(s, t, d):
			var at := ladder_at(s, t, n)
			if Vector2(local.x - at.x, local.z - at.z).length() < 1.4:
				return s.sealed[n]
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


## The same over ladders and deck hatches: [tile inside, tile outside].
static func ladders(s: Node, part: int) -> Array:
	var out := []
	for t in ShipInterior.tiles(s):
		if not part in ShipInterior.tiles(s)[t]:
			continue
		for d in [1, -1]:
			var n: Vector3i = t + Vector3i(0, d, 0)
			if ShipInterior.has_ladder(s, t, d) and not part in ShipInterior.tiles(s).get(n, []):
				out.append([t, n])
	return out


## Where the ladder between two stacked tiles stands, on the floor of `on`.
static func ladder_at(s: Node, on: Vector3i, other: Vector3i) -> Vector3:
	var c := ShipInterior.tile_center(on)
	c.y = ShipInterior.floor_y(on.y)
	return c + (ShipInterior.ladder_spot_of(s, on if on.y < other.y else other)[0] as Vector3)


## {door key, or [tile, tile] at a ladder: CrystalWall} of a closed room.
static func _walls(s: Node, part: int) -> Dictionary:
	var out: Dictionary = s.get_meta("seal_walls", {}).get(part, {})
	for k in out.keys():
		if not is_instance_valid(out[k]):   # the rooms were rebuilt around it
			out.erase(k)
	return out


static func _picture(s: Node, part: int, team: int) -> void:
	if DisplayServer.get_name() == "headless" or s.interior == null or not _walls(s, part).is_empty():
		return
	var made := {}
	for w in ways(s, part):
		var k := ShipInterior.door_key(w[0], w[1])
		var wall := CrystalWall.make(Clarity.hull(team))
		var out := Vector3(w[1] - w[0])
		wall.position = ShipInterior.door_mid(k)
		wall.rotation.y = atan2(out.x, out.z)
		s.interior._deck(k.y).add_child(wall)
		made[k] = wall
	for w in ladders(s, part):
		for q in [[w[0], w[1]], [w[1], w[0]]]:   # seen from both decks
			var plug := CrystalWall.make(Clarity.hull(team), true)
			plug.position = ladder_at(s, q[0], q[1])
			s.interior._deck(q[0].y).add_child(plug)
			made[q + [w[1]]] = plug
	var all: Dictionary = s.get_meta("seal_walls", {})
	all[part] = made
	s.set_meta("seal_walls", all)


## The wall sinks in front of whoever is on the way out and shuts behind them.
## Standing at it inside keeps it shut: an open look would call the enemy in.
static func part_ways(arena: Node, s: Node, delta: float) -> void:
	for part in s.seal_left:
		var walls := _walls(s, part)
		for k in walls:
			var wall: CrystalWall = walls[k]
			if k is Array:   # a ladder: whoever has just come out by it
				var been: Dictionary = wall.get_meta("near", {})
				for p in arena.avatar_pos:
					var t := ShipInterior.tile_of(arena.avatar_pos[p][1])
					if arena.avatar_pos[p][0] == s.ship_id and t == k[2] and been.get(p, t) in [k[0], k[1]] and been.get(p, t) != t:
						wall.set_meta("until", Defs.game_time() + 0.4)
					been[p] = t
				wall.set_meta("near", been)
				wall.open = Defs.game_time() < float(wall.get_meta("until", 0.0))
				continue
			var out := wall.basis.z
			var last: Dictionary = wall.get_meta("near", {})
			var near := {}
			wall.open = false
			for p in arena.avatar_pos:
				var a: Array = arena.avatar_pos[p]
				if a[0] != s.ship_id or ShipInterior.tile_of(a[1]).y != k.y:
					continue
				var d: Vector3 = a[1] - wall.position
				var z := d.dot(out)
				if absf(d.dot(wall.basis.x)) > 1.0 or z < -1.3 or z > 0.8:
					continue
				var was: Dictionary = last.get(p, {"z": z, "speed": 0.0, "from": z < 0.0})
				# Others' places come in steps over the net: a speed that fades.
				var speed := lerpf(was.speed, (z - was.z) / maxf(delta, 0.001), minf(1.0, delta * 12.0))
				near[p] = {"z": z, "speed": speed, "from": was.from}
				if was.from and speed > 0.5:
					wall.open = true
			wall.set_meta("near", near)
