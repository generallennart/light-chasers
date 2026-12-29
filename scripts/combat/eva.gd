class_name Eva
const Interior := preload("res://scripts/interior/interior.gd")
## Going outside (G: hatches are mandatory; crew fly out "to gather scrap
## from what they broke" and carry things between ships; on a destroyed cell
## "they fly out or die"). Slow, very risky: any shot that passes close kills,
## the suit's air runs out. Host-authoritative like boarding pods: the
## client sends where it wants to go, the host moves the body and syncs it.
##
## arena.evas: peer -> {pos, vel, want, air, team, sys, from = the ship left}
## crew[peer].eva = true while outside (walk 0, ship 0, seat "").
## All numbers are PROVISIONAL knobs (not G's).

const SPEED := 5.0          # m/s relative to the nearest ship (or still space)
const ACCEL := 2.5          # m/s^2: suit thrusters are weak
const CARRY_RANGE := 600.0  # m from the hull: a ship that jumps takes you along
const AIR_SECS := 90.0      # suit air
const CHOKE_DAMAGE := 20.0  # per second once the air is gone
const ENTER_DIST := 3.5     # m from a hatch / hole to get in
const HIT_RADIUS := 1.6     # a shot passing this close kills (G: one hit)
const SCRAP_RANGE := 5.0    # m from a wreck's surface to gather scrap
const SCRAP_TIME := 1.0     # hold E: one load per second
const FRAME_RANGE := 250.0
## PROVISIONAL (with G via vision): may you fly into an ENEMY ship through a
## hole blown in it?
const ENEMY_HOLE_ENTRY := true   # G 2026-12-10: yes ("a horrible idea, although funny")
## PROVISIONAL, asked of G: may you enter an ENEMY ship by its hatch?
## "never" / "open_or_broken" / "any".
const ENEMY_HATCH_ENTRY := "any"   # G 2026-12-10 card: "Yes, any hatch"
## Forcing an ENEMY hatch (G: "quite the animation and time ... a bad idea";
## one race later does it faster: FORCE_RACE_MULT by race name).
const FORCE_TIME := 10.0
const FORCE_RACE_MULT := {}
## Point defence shooting suits by itself is auto shooting (G: none): off.
const PD_HITS_SUITS := false
const BLOWN_OUT_SPEED := 4.0  # m/s outward when a cell under you is destroyed  # ships within this carry you along (speed is relative to them)


## World point just outside hatch k of ship s.
static func hatch_outside(s: Node, k: Vector4i) -> Vector3:
	var local: Vector3 = Interior.door_mid(k) + Vector3(Interior.hatch_dir(k)) * (Interior.TILE * 0.9) + Vector3(0, Interior.BODY_Y, 0)
	return s.global_transform * (s.interior.transform * local) if s.interior else s.global_transform * local


## The hatch of the tile you stand on (key) or null.
static func hatch_here(s: Node, local: Vector3) -> Variant:
	var t := Interior.tile_of(local)
	for k in s.doors:
		if Interior.is_hatch(k) and Vector3i(k.x, k.y, k.z) == t:
			return k
	return null


## Holes a person can use: {hole tile: the tile you stand on after climbing in}.
## That is the side with the most rooms to walk to. A hole that only opens into
## a closed gun bay (with the corridor and thruster behind it) is left out: from in there you could go nowhere.
## Kept until the ship loses (or regains) a part.
static func hole_ways(s: Node, holes: Array) -> Dictionary:
	var sig := holes.hash()
	var kept: Array = s.get_meta("hole_ways", [])
	if not kept.is_empty() and kept[0] == sig:
		return kept[1]
	var out := {}
	for h: Vector3i in holes:
		var most := 0
		for d in Interior.FLAT:
			if not Interior.walkable(s, h + d):
				continue
			var rooms: Dictionary = Interior.reachable(s, h + d)
			if rooms.size() > most and rooms.keys().any(func(t): return not _nothing_there(s, t)):
				most = rooms.size()
				out[h] = h + d
	s.set_meta("hole_ways", [sig, out])
	return out


## Aboard a ship that is not yours: the hole you stand in front of and can climb
## out by, the same ones you can climb in by. [tile, hole] or [].
static func climb_out(s: Node, local: Vector3, reach := Hazards.STEP_OUT) -> Array:
	var t := Interior.tile_of(local)
	var ways := hole_ways(s, Interior.severed_tiles(s))
	for h: Vector3i in ways:
		var mid := (Interior.tile_center(h) + Interior.tile_center(ways[h])) * 0.5
		if ways[h] == t and Vector2(mid.x - local.x, mid.z - local.z).length() <= reach:
			return [t, h]
	return []


## A gun bay, a thruster or bare corridor: a pocket of only these is a trap, not a way in.
static func _nothing_there(s: Node, t: Vector3i) -> bool:
	var parts: Array = Interior.tiles(s).get(t, [])
	return not parts.is_empty() and (Defs.family(s.types[parts[0]]) in ["hull", "thruster"] or Defs.MODULES[s.types[parts[0]]].has("weapon"))


## Ways in for someone of `team`: [{ship, tile, pos, hatch}]. Hatches are
## always open to the ship's own team; to enemies per ENEMY_HATCH_ENTRY.
## Holes in an enemy ship: yes (G), a horrible idea. Own ship: any hatch or hole.
## `sys` (space-local): only ships in that system; -1 = any.
static func entries(arena: Node, team: int, near: Vector3, max_d: float, sys: int = -1) -> Array:
	var out := []
	for id in arena.ships:
		var s = arena.ships[id]
		if not _in_sys(arena, s, sys):
			continue
		if not (s.alive or s.wreck >= 0.0) or s.interior == null or s.global_position.distance_to(near) > s.radius + max_d + 4.0:
			continue
		for k in s.doors:
			if not Interior.is_hatch(k):
				continue
			if not Hulk.ours(s, team) and (ENEMY_HATCH_ENTRY == "never" or (ENEMY_HATCH_ENTRY == "open_or_broken" and s.doors[k] == Interior.DOOR_CLOSED)):
				continue
			# A hatch blown away is a hole now (QA r5: entering there threw you
			# straight back out); the hole list below covers it.
			if not Interior.walkable(s, Vector3i(k.x, k.y, k.z)):
				continue
			var p := hatch_outside(s, k)
			if p.distance_to(near) <= max_d:
				out.append({"ship": s, "tile": Vector3i(k.x, k.y, k.z), "pos": p, "hatch": true, "key": k})
		if not Hulk.ours(s, team) and not ENEMY_HOLE_ENTRY:
			continue
		var ways := hole_ways(s, Interior.severed_tiles(s))
		for h: Vector3i in ways:
			var p2: Vector3 = s.global_transform * (s.interior.transform * Interior.tile_center(h))
			if p2.distance_to(near) > max_d:
				continue
			out.append({"ship": s, "tile": ways[h], "pos": p2, "hatch": false})
	out.sort_custom(func(a, b): return a.pos.distance_to(near) < b.pos.distance_to(near))
	if max_d <= ENTER_DIST and out.size() > 1:   # both in reach: into the ship, not back into a room that is cut off
		var back: Array = out.filter(func(w: Dictionary) -> bool: return w.ship.team == team and not WayRound.leads_home(w.ship, w.tile))
		if not back.is_empty():
			out = out.filter(func(w: Dictionary) -> bool: return not w in back) + back
	return out


## The ship whose motion you share (speed is relative to it).
static func frame_ship(arena: Node, pos: Vector3, sys: int = -1) -> Node:
	var best: Node = null
	var best_d := FRAME_RANGE
	for id in arena.ships:
		var s = arena.ships[id]
		if not (s.alive or s.wreck >= 0.0) or not _in_sys(arena, s, sys):
			continue
		var d: float = s.global_position.distance_to(pos) - s.radius
		if d < best_d:
			best_d = d
			best = s
	return best


## Space-local: ship `s` is in system `sys` (always true for sys < 0 or
## outside galaxy matches).
static func _in_sys(arena: Node, s: Node, sys: int) -> bool:
	return sys < 0 or arena.galaxy == null or int(s.system) < 0 or int(s.system) == sys


## Wreck in reach for gathering: {id, pool} or {}. Wrecks that carry a "sys"
## count only in that system.
static func wreck_near(pos: Vector3, sys: int = -1) -> Dictionary:
	var econ: Economy = Economy.current
	if econ == null:
		return {}
	for id in econ.wrecks:
		var w: Dictionary = econ.wrecks[id]
		if sys >= 0 and int(w.get("sys", -1)) >= 0 and int(w.get("sys", -1)) != sys:
			continue
		if pos.distance_to(w.pos) - float(w.radius) <= SCRAP_RANGE and EconDefs.value_of(w.pool) > 0.5:
			return {"id": id, "pool": w.pool}
	return {}


## Does a jump of ship s take this suit along? `xf` = the ship's place before it.
## Whoever is at a hull goes or stays with that ship, whoever's it is; anybody
## else belongs to the ship they came out of (`from`), within CARRY_RANGE
## (vision, 23 Dec: nobody is ever pulled off the hull they work on). When that
## ship is gone, any ship of their own team in range takes them.
static func comes_along(arena: Node, s: Node, xf: Transform3D, pos: Vector3, team: int, from: int, sys := -1) -> bool:
	var at := at_hull(arena, pos, sys, s, xf)
	if at != null:
		return at == s
	if team != s.team or pos.distance_to(xf.origin) - s.radius > CARRY_RANGE:
		return false
	var home = arena.ships.get(from)
	return home == s or not is_instance_valid(home) or not home.alive


## The ship whose hull is in a suit's reach, the nearest one; null in open space.
static func at_hull(arena: Node, pos: Vector3, sys: int, moved: Node = null, moved_xf := Transform3D()) -> Node:
	var best: Node = null
	var best_d: float = EvaMend.REACH
	for o in arena.ships.values():
		if not is_instance_valid(o) or not (o.alive or Hulk.is_wreck(o)):
			continue
		# The jumping ship has its new system already; its suits were checked.
		if o != moved and not _in_sys(arena, o, sys):
			continue
		var xf: Transform3D = moved_xf if o == moved else o.global_transform
		if pos.distance_to(xf.origin) > o.radius + EvaMend.REACH + Unit.CELL:
			continue
		var local := xf.affine_inverse() * pos
		for i in o.types.size():
			if o.ghost[i]:
				continue
			var d: float = EvaMend._off(o, i, local)
			if d <= best_d and (best == null or d < best_d):
				best = o
				best_d = d
	return best


## Host, every physics tick.
static func step(arena: Node, delta: float) -> void:
	for peer in arena.evas.keys():
		var e: Dictionary = arena.evas[peer]
		var c = arena.crew.get(peer)
		if c == null or not c.get("eva", false) or c.get("dead", 0.0) > 0.0:
			arena.evas.erase(peer)
			continue
		if Skill.race(c).has("airless"):
			e.air = AIR_SECS   # needs none
		Grinder.harpoon(arena, peer, e, delta)
		var hung: bool = Grinder.pull(arena, peer, e, delta)
		# Forcing a hatch: stuck to it, helpless, until it gives.
		if e.has("forcing"):
			var fsh = arena.ships.get(e.forcing.ship)
			if fsh == null or not fsh.alive or not fsh.doors.has(e.forcing.key):
				e.erase("forcing")
			else:
				e.pos = hatch_outside(fsh, e.forcing.key)
				e.vel = fsh.velocity
				e.forcing.t = float(e.forcing.t) + delta
				e.air = maxf(0.0, float(e.air) - delta)
				Skill.earn(arena, peer, "fight", delta * Skill.PER_SEC)
				if float(e.forcing.t) >= float(e.forcing.need):
					arena.eva_enter_as(peer)
					continue
				if _shot_near(arena, e.pos, delta, int(e.get("sys", -1))):
					arena.log_event("crew_killed", {"by": "shot_outside", "target": peer})
					arena.eva_dies(peer, "outside_hit")
				continue
		if not hung and EvaMend.step(arena, e, delta, peer):
			e.air = maxf(0.0, float(e.air) - delta)
			if e.air > 0.0:   # (choking lets go: the usual end below)
				if _shot_near(arena, e.pos, delta, int(e.get("sys", -1))):
					arena.log_event("crew_killed", {"by": "shot_outside", "target": peer})
					arena.eva_dies(peer, "outside_hit")
				continue
		# Near a ship you move in ITS frame (QA r5: a ship turning or under
		# autopilot left you behind at once): you keep your place beside the
		# hull as it flies and turns, and the suit moves you relative to it.
		var fs: Node = null if hung else frame_ship(arena, e.pos, int(e.get("sys", -1)))
		if hung:
			pass   # the line moves them (Grinder.pull)
		elif fs != null:
			var xf: Transform3D = fs.global_transform
			if int(e.get("frame", -1)) != int(fs.ship_id):
				e["frame"] = fs.ship_id
				e["local"] = xf.affine_inverse() * (e.pos as Vector3)
				e["rel"] = xf.basis.inverse() * ((e.vel as Vector3) - fs.velocity)
			var want_l: Vector3 = xf.basis.inverse() * (e.want as Vector3).limit_length(1.0)
			e.rel = (e.rel as Vector3).move_toward(want_l * SPEED, ACCEL * delta)
			var from_l: Vector3 = e.local
			var to_l: Vector3 = from_l + (e.rel as Vector3) * delta
			# Hulls are solid: you float against them, you never pass through.
			if fs.has_method("raycast_module") and fs.raycast_module(xf * from_l, xf * to_l) >= 0:
				to_l = from_l
				e.rel = Vector3.ZERO
			e.local = to_l
			e.pos = xf * to_l
			e.vel = fs.velocity + xf.basis * (e.rel as Vector3)
		else:
			e["frame"] = -1
			e.vel = (e.vel as Vector3).move_toward((e.vel as Vector3) + (e.want as Vector3).limit_length(1.0) * SPEED, ACCEL * delta)
			e.pos = (e.pos as Vector3) + (e.vel as Vector3) * delta
		if not arena.scraps.is_empty():
			var held := Scrap.hold_off(arena, e.pos, int(e.get("sys", -1)))
			if held != e.pos:
				e.pos = held
				if fs != null:
					e.local = fs.global_transform.affine_inverse() * held
		e.air = maxf(0.0, float(e.air) - delta)
		if e.air <= 0.0 and not c.get("covered", false):
			c.hp -= CHOKE_DAMAGE * delta
			if c.hp <= 0.0:
				arena.log_event("crew_killed", {"by": "suit_air", "target": peer})
				arena.eva_dies(peer, "suit_air")
				continue
		# Any shot passing close kills (G: outside, one hit is death).
		if _shot_near(arena, e.pos, delta, int(e.get("sys", -1))):
			arena.log_event("crew_killed", {"by": "shot_outside", "target": peer})
			arena.eva_dies(peer, "outside_hit")


static func _shot_near(arena: Node, at: Vector3, delta: float, sys: int = -1) -> bool:
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if p.weapon == "hook":
			continue   # a harpoon takes hold of you instead (Grinder.harpoon)
		if sys >= 0 and int(p.get("sys", -1)) >= 0 and int(p.get("sys", -1)) != sys:
			continue   # space-local: shots of another system pass through
		var prev: Vector3 = (p.pos as Vector3) - (p.vel as Vector3) * delta
		if Geometry3D.get_closest_point_to_segment(at, prev, p.pos).distance_to(at) <= HIT_RADIUS:
			return true
	return false
