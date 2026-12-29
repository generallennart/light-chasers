class_name Hazards
## Jobs under fire, FTL style: fires, hull breaches and oxygen.
##
## Heavy hits can start a FIRE in the room they land in. Fire slowly wrecks
## the parts in that room, burns crew standing in it and spreads to
## neighbouring rooms. Hits on bare hull can tear a BREACH, which vents the
## ship's OXYGEN; with too little air everybody inside chokes. Crew fix all of
## it by holding R in the room: fire first, then the breach, then repairs.
## FTL's three states stay apart: a BROKEN part (sparks, wrench) does nothing
## to air or crew; a FIRE burns parts, crew and air and spreads; a BREACH
## vents the room's air. Air is made by the O2 generator (o2_refill) and
## lost through breaches and open outer hatches (open_hatches).
##
## State lives on the ship (host-simulated, synced to clients):
##   fires:    {Vector3i tile: strength 0..1}
##   breaches: {Vector3i tile: patch progress 0..1 (1 = sealed)}
##   air:      {Vector3i tile: oxygen 0..100} (per room, flows through open doors)
##   oxygen:   0..100 (ship average, for HUDs)

const Interior := preload("res://scripts/interior/interior.gd")

const FIRE_CHANCE := {"cannon": 0.35, "rocket": 0.45, "laser": 0.08, "halberd": 0.25}
const BREACH_CHANCE := {"cannon": 0.2, "rocket": 0.35, "laser": 0.0}
const FIRE_DAMAGE := 3.0           # module HP per second per burning room
const FIRE_CREW_DAMAGE := 8.0      # crew HP per second standing in fire
const FIRE_SPREAD_TIME := 8.0      # seconds between spread attempts
const FIRE_SPREAD_CHANCE := 0.4
const EXTINGUISH_TIME := 7.5       # seconds of bare-handed R to put a full fire out (2.5 s with an extinguisher)
const EXTINGUISH_TIME_TOOL := 2.5  # with a tool (extinguisher in hand, repair drones)
const PATCH_TIME := 4.0            # seconds of R to seal a breach
const O2_BREACH_DRAIN := 18.0     # percent per second in the breached room
const O2_FIRE_USE := 3.0           # fire burns the room's air
const O2_FLOW := 1.2               # how fast air evens out through open doorways
const O2_VENT_DRAIN := 25.0       # percent per second in a room with an open outer hatch
const O2_DANGER := 20.0
# Vision 23 Dec, one rule for everyone, seated or standing (Lanius excepted).
# PROVISIONAL knobs.
const SUFFOCATE_AFTER := 5.0       # seconds a room is below the danger line before it hurts
const SUFFOCATE_TIME := 30.0       # seconds from full health to death, whoever you are


## A weapon hit module i: maybe start a fire or tear a breach in its room.
static func on_hit(s: Node, module: int, weapon: String, cell := Vector3i(1 << 20, 0, 0)) -> void:
	var c: Vector3i = cell if s.cell_owner.get(cell, -1) == module else s.cells[module]
	var t: Vector3i = c
	if not Interior.walkable(s, t):
		t = Interior.nearest_walkable(s, t)
	# G 2026-12-10: crew in a room that is hit take damage even when the part
	# holds (FTL).
	var an = s.get("arena_node")
	if an != null and an.has_method("crew_impact"):
		an.crew_impact(s, module)
	var is_hull: bool = Interior.is_structure(s.types[module])
	if not is_hull and randf() < FIRE_CHANCE.get(weapon, 0.0):
		_set_fire(s, t, 1.0)
	if is_hull and randf() < BREACH_CHANCE.get(weapon, 0.0) and not s.breaches.has(t):
		var b: Dictionary = s.breaches.duplicate()
		b[t] = 0.0
		s.breaches = b


static func _set_fire(s: Node, t: Vector3i, v: float) -> void:
	var f: Dictionary = s.fires.duplicate()
	if v <= 0.0:
		f.erase(t)
	else:
		f[t] = v
	s.fires = f


## Host, every physics tick.
static func step(s: Node, delta: float, arena: Node, air_every := 0.05) -> void:
	if not s.alive and s.wreck < 0.0:
		return
	# No floor, no fire: a hole to space (destroyed pathway) ends fires and
	# breaches on it.
	for dict in [s.fires, s.breaches]:
		if not dict.is_empty():
			for t in dict.keys():
				if Interior.severed(s, t):
					dict.erase(t)
	# Fire burns what is in the room and creeps into neighbouring rooms.
	if not s.fires.is_empty():
		var layout: Dictionary = Interior.tiles(s)
		for t in s.fires.keys():
			for i in layout.get(t, []):
				if s.hp[i] > 0.0:
					s.damage_module(i, FIRE_DAMAGE * delta, 0.0, arena)
		s.fire_clock += delta
		if s.fire_clock >= FIRE_SPREAD_TIME:
			s.fire_clock = 0.0
			for t in s.fires.keys():
				if randf() < FIRE_SPREAD_CHANCE:
					var n: Vector3i = t + (Interior.FLAT + Interior.UPDOWN).pick_random()
					# Walls and closed doors hold fire back (FTL); open doorways let it creep.
					if not s.fires.has(n) and Interior.edge_open(s, t, n):
						_set_fire(s, n, 0.6)
		# Fire eats the room's air and dies without it.
		var f: Dictionary = s.fires
		for t in f.keys():
			if s.air.get(t, 100.0) < 8.0:
				_set_fire(s, t, 0.0)
	# Perf: air runs at 20 Hz per ship with the time it missed.
	s.air_dt += delta
	if s.air_dt >= air_every:
		_step_air(s, s.air_dt)
		s.air_dt = 0.0


## Ways from a room to a destroyed one (vision, 24 Dec): {Doorways key: [tile on
## this side, a whole door is shut]}. Any peer.
static func lost_ways(s: Node) -> Dictionary:
	var out := {}
	for h: Vector3i in Interior.severed_tiles(s):
		for d: Vector3i in Interior.NEIGHBOURS:
			var t := h + d
			if Interior.walkable(s, t) and Interior.links(s).has(Doorways.key(h, t)):
				out[Doorways.key(h, t)] = [t, Interior.door_blocks(s, h, t)]
	return out


## Room at `local`: the ways on this deck that end in open space, [[key, hole
## tile, a door holds it shut], ...]. A sealed one is none. Any peer.
static func space_ways(s: Node, t: Vector3i) -> Array:
	var out := []
	for h: Vector3i in Interior.severed_tiles(s):
		if h.y != t.y:
			continue
		for d: Vector3i in Interior.FLAT:
			var a := h + d
			if Interior.walkable(s, a) and Interior.links(s).has(Doorways.key(h, a)) and same_room(s, t, a):
				var shut: bool = Interior.door_blocks(s, h, a)
				if shut or s.breaches.has(a):
					out.append([Interior.door_key(h, a), h, shut])
	return out


## The open way to space you stand in front of, [key, hole tile] or [] (vision
## 25 Dec: a hole is a way, a bad one).
const STEP_OUT := 1.4   # m from the doorway
static func way_out(s: Node, local: Vector3, reach := STEP_OUT) -> Array:
	for w: Array in space_ways(s, Interior.tile_of(local)):
		var mid := Interior.door_mid(w[0])
		if not w[2] and Vector2(mid.x - local.x, mid.z - local.z).length() <= reach:
			return [w[0], w[1]]
	return []


## The open door beside a hole that would hold the air if shut, [] = none.
static func hole_door(s: Node, t: Vector3i) -> Array:
	var ways := lost_ways(s)
	for k: Vector4i in ways:
		if ways[k][0] == t and not ways[k][1] and s.doors.get(k, Interior.DOOR_BROKEN) == Interior.DOOR_OPEN:
			return [k]
	return []


## Host: a shut door holds the air. A way that is open, broken or has no door is
## a hull breach of the room this side of it, until it is shut or sealed by hand.
static func _lost_rooms(s: Node) -> void:
	var was: Dictionary = s.get_meta("lost_ways", {})   # key -> [tile, "hole" / "shut" / "sealed"]
	var ways := lost_ways(s) if s.alive or s.wreck >= 0.0 else {}
	if was.is_empty() and ways.is_empty():
		return
	var b: Dictionary = s.breaches.duplicate()
	var now := {}
	for k: Vector4i in ways:
		var t: Vector3i = ways[k][0]
		var had: String = was[k][1] if was.has(k) else ""
		if had == "hole" and not b.has(t):
			had = "sealed"
		if had != "sealed":
			var state := "shut" if ways[k][1] else "hole"
			if state == "hole" and had != "hole" and not b.has(t):
				b[t] = 0.0
			had = state
		now[k] = [t, had]
	var open := now.values().filter(func(w): return w[1] == "hole").map(func(w): return w[0])
	for k: Vector4i in was:
		if was[k][1] == "hole" and (not now.has(k) or now[k][1] == "shut") and not was[k][0] in open:
			b.erase(was[k][0])   # the door is shut, or the room stands again
	s.set_meta("lost_ways", now)
	if b != s.breaches:
		s.breaches = b


## Oxygen per room: life support (needs the reactor) refills every room,
## breaches vent theirs, and air flows between rooms through open doorways.
static func _step_air(s: Node, delta: float) -> void:
	var refill := o2_refill(s)
	var vents := open_hatches(s)
	# Calm ship (air made, no fires, breaches or open hatches, air full):
	# nothing to do. Saves a lot on big ships and bases.
	_lost_rooms(s)
	if refill > 0.0 and s.fires.is_empty() and s.breaches.is_empty() and vents.is_empty() and s.air_eaters.is_empty() and s.oxygen >= 99.99:
		return
	var air: Dictionary = s.air.duplicate()
	var layout: Dictionary = Interior.tiles(s)
	for t in layout:
		if not Interior.walkable(s, t):
			continue
		var v: float = air.get(t, 100.0)
		v += refill * delta
		if s.breaches.has(t) and s.breaches[t] < 1.0:
			v -= O2_BREACH_DRAIN * delta
		if vents.has(t):
			v -= O2_VENT_DRAIN * delta
		v -= float(s.air_eaters.get(t, 0.0)) * delta
		if s.fires.has(t):
			v -= O2_FIRE_USE * delta
		air[t] = clampf(v, 0.0, 100.0)
	for t in layout:
		if not Interior.walkable(s, t):
			continue
		for d in [Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 1, 0)]:
			var n: Vector3i = t + d
			if air.has(n) and Interior.edge_open(s, t, n):
				var flow: float = (air[t] - air[n]) * clampf(O2_FLOW * delta, 0.0, 0.5)
				air[t] -= flow
				air[n] += flow
	s.air = air
	note_air(s)
	var total := 0.0
	for t in air:
		total += air[t]
	s.oxygen = total / maxf(1.0, air.size())


## Air made per second in every room (FTL O2 system): each working O2
## generator adds its rate times its health while the reactor runs. Without
## one, a working helm keeps a sealed cockpit's worth of air going (G's
## 5-tile shuttle has no O2 room).
static func o2_refill(s: Node) -> float:
	if s.wreck >= 0.0 or not s.has_power():
		return 0.0
	var rate := 0.0
	var has_gen := false
	for i in s.types.size():
		if s.types[i] == "o2":
			has_gen = true
			if s.hp[i] > 0.0 and (not s.has_method("is_online") or s.is_online(i)):
				rate += float(Defs.MODULES.o2.o2_refill) * (0.35 + 0.65 * s.hp[i] / s.max_hp[i])
	if not has_gen:
		for i in s.types.size():
			if s.types[i] in Defs.BRAINS and s.hp[i] > 0.0:
				return Defs.HELM_O2_REFILL
	return rate


## Tiles whose outer hatch stands open (or was broken open): they vent.
static func open_hatches(s: Node) -> Dictionary:
	var out := {}
	for k in s.doors:
		if Interior.is_hatch(k) and s.doors[k] != Interior.DOOR_CLOSED:
			out[Vector3i(k.x, k.y, k.z)] = true
	return out


## Crew working in a room (host). Returns true if the R press went to a
## hazard (so it should not also repair this tick).
static func work(s: Node, local: Vector3, delta: float, extinguisher := false, yaw := NAN) -> bool:
	var j := at_hand(s, local, yaw)
	if j.is_empty():
		return false
	var n: Vector3i = j.tile
	if j.kind == "fire":
		_set_fire(s, n, s.fires[n] - delta / (EXTINGUISH_TIME_TOOL if extinguisher else EXTINGUISH_TIME))
		return true
	var b: Dictionary = s.breaches.duplicate()
	b[n] = b[n] + delta / PATCH_TIME
	if b[n] >= 1.0:
		b.erase(n)
	s.breaches = b
	return true


## The fire, else the hole, that R works on from here: {kind, tile} or {}. Among
## several in reach the one you face; without a facing the one you stand in.
static func at_hand(s: Node, local: Vector3, yaw := NAN) -> Dictionary:
	var t := Interior.tile_of(local)
	for kind in ["fire", "breach"]:
		var all: Dictionary = s.fires if kind == "fire" else s.breaches
		var best := INF
		var out := {}
		for d in [Vector3i.ZERO] + Interior.FLAT:
			var c := Interior.tile_center(t + d)
			if not all.has(t + d) or (kind == "breach" and float(all[t + d]) >= 1.0) \
					or (d != Vector3i.ZERO and Vector2(c.x - local.x, c.z - local.z).length() > Interior.REACH):
				continue
			var turn := Interior.turned(local, yaw, c)
			if d == Vector3i.ZERO:
				turn = minf(turn, PI / 4.0)   # you stand in it: only one you clearly face goes before it
			if turn < best - 0.001:
				best = turn
				out = {"kind": kind, "tile": t + d}
		if not out.is_empty():
			return out
	return {}


## What R would do here, for the HUD ("" if no hazard in reach).
static func work_label(s: Node, local: Vector3, extinguisher := false, yaw := NAN) -> String:
	var j := at_hand(s, local, yaw)
	if j.is_empty():
		return ""
	if j.kind == "fire":
		return Keybinds.fmt("Hold {fix}: PUT OUT THE FIRE (%d %% done)%s") % [roundi((1.0 - float(s.fires[j.tile])) * 100), "" if extinguisher else "   an extinguisher is %dx faster" % roundi(Defs.EXTINGUISHER_MULT)]
	return Keybinds.fmt("Hold {fix}: SEAL THE HULL BREACH (%d %% done)") % roundi(s.breaches[j.tile] * 100)


## A fire or breach on your deck but not yet in reach (QA r15/r16; vision:
## "while there is a breach on your deck the R row names the breach"). The
## urgent job outranks a part repair in the R row: "SEAL THE HULL BREACH (step
## to it first)", without a key: a cap means "press this now and it works"
## (vision, 24 Dec). It gives way only when you are nearer to the
## other job (other_d, metres) than to the hole AND facing it. "" when none
## on your deck, or one is in reach (work_label speaks then).
## Only in the room that burns or leaks (vision, 24 Dec): from farther off the
## one arrow names it.
const FACING_DOT := 0.7   # about 45 degrees either side of your nose

static func near_label(s: Node, local: Vector3, other_d := INF, facing_other := false) -> String:
	if work_label(s, local) != "":
		return ""
	var here := Interior.tile_of(local)
	var best := ""
	var best_d := INF
	for kind in ["fires", "breaches"]:
		var d: Dictionary = s.fires if kind == "fires" else s.breaches
		for t in d:
			if not (t is Vector3i) or t.y != here.y or not same_room(s, here, t):
				continue
			if kind == "breaches" and float(d[t]) >= 1.0:
				continue
			var c := Interior.tile_center(t)
			var dist := Vector2(c.x - local.x, c.z - local.z).length()
			# Fire first at equal distance (same order as the arrows).
			if dist < best_d - (0.01 if kind == "breaches" else 0.0):
				best_d = dist
				best = "PUT OUT THE FIRE (step to it first)" if kind == "fires" else "SEAL THE HULL BREACH (step to it first)"
	if best == "" or (other_d < best_d and facing_other):
		return ""
	return best


static func same_room(s: Node, a: Vector3i, b: Vector3i) -> bool:
	var on: Array = Interior.tiles(s).get(a, [])
	return a == b or not on.is_empty() and on[0] in Interior.tiles(s).get(b, [])


## The nearest tile, on foot, with good air and no fire: where to run from a
## room without air. null = nowhere. Remembered for a moment (it searches the ship).
const REFUGE_AIR := 60.0

static func good_air(s: Node, t: Vector3i) -> bool:
	# Not in a room that burns, wherever in it: "you are dying: follow the
	# arrow", and it ended where one stood (QA r76).
	return float(s.air.get(t, 100.0)) >= REFUGE_AIR and not room_burns(s, t)


## The tile or another of its room burns: two steps from the flames is no way out.
static func room_burns(s: Node, t: Vector3i) -> bool:
	if s.fires.has(t):
		return true
	var on: Array = Interior.tiles(s).get(t, [])
	return not on.is_empty() and s.fires.keys().any(func(o): return on[0] in Interior.tiles(s).get(o, []))


## Can you still walk to tile t from here? Looked up a few times a second.
static func way_to(s: Node, local: Vector3, t: Vector3i) -> bool:
	var now := Defs.game_time()
	var memo: Array = s.get_meta("way_to", [])
	if not memo.is_empty() and memo[0] == t and now - float(memo[1]) < 0.4 and now >= float(memo[1]):
		return memo[2]
	var yes: bool = BayDrones.way(s, local, func(_p, u): return u == t) != null
	s.set_meta("way_to", [t, now, yes])
	return yes


static func refuge(s: Node, local: Vector3) -> Variant:
	var now := Defs.game_time()
	var memo: Array = s.get_meta("refuge", [])
	var t := Interior.tile_of(local)
	if not memo.is_empty() and memo[0] == t and now - float(memo[1]) < 0.4 and now >= float(memo[1]):
		return memo[2]
	var way = BayDrones.way(s, local, func(_p, u): return good_air(s, u))
	var to = null if way == null else t if way.is_empty() else Interior.tile_of(BayDrones._pos(way[-1]))
	s.set_meta("refuge", [t, now, to])
	return to


## Damage per second to a crew member standing at local on ship s.
## Fire hurts by how big it still is, and half as much while you fight it
## (QA r4: one bare-handed fire killed the crew member about half the time;
## FTL crews get singed, not killed, putting a fire out). Knob values.
## Fighting a fire must beat it (QA r8: a crew member at 59% health died
## holding R on a burning tile, bare hands, smoke-filled room). While R is held
## on a fire: fire burns at a quarter and smoke (low air) at half. Worst case,
## a full fire bare-handed (7.5 s) at no air: 7.5 x (2 + 3.2) = 39 HP.
## PROVISIONAL knobs.
const FIRE_FIGHT_DAMAGE_MULT := 0.25
const FIRE_FIGHT_SMOKE_MULT := 0.5

static func crew_damage(s: Node, local: Vector3, fighting := false, suited := false, c := {}) -> float:
	var dmg := 0.0
	var t := Interior.tile_of(local)
	if s.fires.has(t) and not Skill.race(c).has("fireproof"):
		dmg += FIRE_CREW_DAMAGE * clampf(float(s.fires[t]), 0.25, 1.0) * (FIRE_FIGHT_DAMAGE_MULT if fighting else 1.0)
	if not suited and breath(s, t, c).hurts:
		dmg += Skill.top_hp(c) / SUFFOCATE_TIME * (FIRE_FIGHT_SMOKE_MULT if fighting else 1.0)
	return dmg


const AIR_BACK := 30.0   # under this a sealed room says AIR RETURNING

## Every peer, whenever the rooms' air changed: since when each room is below
## the danger line (ship.air_low {tile: Defs.game_time()}, never sent).
static func note_air(s: Node) -> void:
	var now := Defs.game_time()
	for t in s.air:
		if s.air[t] >= O2_DANGER:
			s.air_low.erase(t)
		elif not s.air_low.has(t):
			s.air_low[t] = now


## The one answer about the air at tile t, for the harm and for the screen, so
## the two never disagree. Any peer.
##   air    percent in this room
##   hurts  c loses health from it now
##   why    what drains it, "" = nothing does (then it hurts nobody either)
##   back   low, and coming back
##   left   seconds until it starts to hurt, -1 = that is not coming
static func breath(s: Node, t: Vector3i, c := {}) -> Dictionary:
	var out := {"air": float(s.air.get(t, 100.0)), "hurts": false, "why": "", "back": false, "left": -1.0}
	if out.air >= AIR_LOW:
		return out
	out.why = _why_cached(s, t)
	out.back = out.why == ""
	if out.air >= O2_DANGER or out.why == "" or Skill.race(c).has("airless"):
		return out
	var now := Defs.game_time()
	out.left = maxf(0.0, SUFFOCATE_AFTER - now + float(s.air_low.get_or_add(t, now)))
	out.hurts = out.left <= 0.0
	return out


## Seconds you last at `local` as the fire and the air there stand, INF = nothing
## costs you health. One number for every plate that weighs your life against
## your ship's (vision, 24 Dec): under GET_OUT s the way out has the word.
const GET_OUT := 6.0   # a tear of 2 to 3 s and as much again. Knob
static func lasts(s: Node, local: Vector3, c: Dictionary) -> float:
	var hp := float(c.get("hp", Skill.top_hp(c)))
	var now := crew_damage(s, local, false, false, c)
	var ends := air_ends(s, Interior.tile_of(local), c)
	if ends < 0.0 or breath(s, Interior.tile_of(local), c).hurts:
		return hp / now if now > 0.0 else INF
	if now * ends >= hp:
		return hp / now
	return ends + (hp - now * ends) / (now + Skill.top_hp(c) / SUFFOCATE_TIME)


## Seconds until the air at tile t starts to hurt, from the moment something
## drains it, -1 = that is not coming within LOOK s. The rooms open to it are run
## ahead by the rules of _step_air, so the count is the real one. Any peer.
const LOOK := 30.0
const ENDS_EVERY := 0.5

static func air_ends(s: Node, t: Vector3i, c := {}) -> float:
	if Skill.race(c).has("airless") or s.wreck >= 0.0:
		return -1.0
	var now := Defs.game_time()
	var air: float = s.air.get(t, 100.0)
	if air < O2_DANGER:
		return breath(s, t, c).left
	var memo: Dictionary = s.get_meta("air_ends", {})
	s.set_meta("air_ends", memo)
	var e: Array = memo.get(t, [-1.0, -1.0, 0])
	var stamp: int = hash(s.breaches.keys()) ^ hash(s.fires.keys()) ^ hash(s.doors)
	if now - e[0] >= ENDS_EVERY or now < e[0] or e[2] != stamp:
		var left := _look_ahead(s, t) if _why_cached(s, t) != "" else -1.0
		e = [now, now + left if left >= 0.0 else -1.0, stamp]
		memo[t] = e
	return maxf(0.0, e[1] - now) if e[1] >= 0.0 else -1.0


static func _look_ahead(s: Node, t: Vector3i) -> float:
	var vents := open_hatches(s)
	var at := {t: 0}
	var todo: Array[Vector3i] = [t]
	var flows := []
	var k := 0
	while k < todo.size():
		var q: Vector3i = todo[k]
		k += 1
		for d: Vector3i in Interior.NEIGHBOURS:
			var n := q + d
			if not s.air.has(n) or not Interior.walkable(s, n) or not Interior.edge_open(s, q, n):
				continue
			if not at.has(n):
				at[n] = todo.size()
				todo.append(n)
			if at[n] > at[q]:
				flows.append(Vector2i(at[q], at[n]))
	var refill := o2_refill(s)
	var v := PackedFloat32Array()
	var rate := PackedFloat32Array()
	for q: Vector3i in todo:
		v.append(s.air.get(q, 100.0))
		rate.append(refill - (O2_BREACH_DRAIN if float(s.breaches.get(q, 1.0)) < 1.0 else 0.0) - (O2_VENT_DRAIN if vents.has(q) else 0.0)
			- float(s.air_eaters.get(q, 0.0)) - (O2_FIRE_USE if s.fires.has(q) else 0.0))
	var dt := 0.1 if todo.size() <= 12 else 0.25
	var secs := 0.0
	while secs < LOOK:
		secs += dt
		for i in v.size():
			v[i] = clampf(v[i] + rate[i] * dt, 0.0, 100.0)
		for f: Vector2i in flows:
			var x := (v[f.x] - v[f.y]) * minf(O2_FLOW * dt, 0.5)
			v[f.x] -= x
			v[f.y] += x
		if v[0] < O2_DANGER:
			return secs + SUFFOCATE_AFTER
	return -1.0


const AIR_LOW := 50.0      # below it the room is worth a word
const WHY_EVERY := 0.2     # the search through the rooms, per ship and tile

static func _why_cached(s: Node, t: Vector3i) -> String:
	return leak_now(s, t)[0]


## air_leak, looked up a few times a second.
static func leak_now(s: Node, t: Vector3i) -> Array:
	var memo: Dictionary = s.get_meta("air_why", {})
	s.set_meta("air_why", memo)
	var now := Defs.game_time()
	var e: Array = memo.get(t, [-1.0, ["", t], 0])
	var stamp: int = hash(s.breaches.keys()) ^ hash(s.fires.keys())
	if now - e[0] >= WHY_EVERY or now < e[0] or e[2] != stamp:
		e = [now, air_leak(s, t), stamp]
		memo[t] = e
	return e[1]


## Which of crew_damage's two harms killed someone standing at `local`:
## "fire" when the tile burns (fire hurts more per second), else "air" when
## the air is thin, else "" (unknown: the death head never guesses).
static func crew_death_cause(s: Node, local: Vector3) -> String:
	var t := Interior.tile_of(local)
	if s.fires.has(t):
		return "fire"
	if s.air.get(t, 100.0) < O2_DANGER:
		return "air"
	return ""


## Ships with no human aboard have a weak drone crew that slowly fights
## fires and seals breaches (players do it much faster).
static func bot_crew(s: Node, delta: float) -> void:
	if not s.fires.is_empty() and randf() < delta * 2.0:
		var t: Vector3i = s.fires.keys().pick_random()
		_set_fire(s, t, s.fires[t] - 0.5 * delta / EXTINGUISH_TIME_TOOL * 3.0)
	if not s.breaches.is_empty() and randf() < delta * 2.0:
		var b: Dictionary = s.breaches.duplicate()
		var t: Vector3i = b.keys().pick_random()
		b[t] += 0.5 * delta / PATCH_TIME * 3.0
		if b[t] >= 1.0:
			b.erase(t)
		s.breaches = b


## Why a room is losing air, in player words (vision r1: put the reason on
## screen once). Searches the rooms whose air mixes with tile t, nearest
## first. "" when nothing drains it.
static func air_reason(s: Node, t: Vector3i) -> String:
	return air_leak(s, t)[0]


## [air_reason's words, the tile it happens at (t itself when no air is made)].
static func air_leak(s: Node, t: Vector3i) -> Array:
	var vents := open_hatches(s)
	var eaters := {}
	if s.arena_node != null:
		for p in s.arena_node.crew:
			if Skill.race(s.arena_node.crew[p]).has("airless"):
				var w: Array = Skill.at(s.arena_node, p)
				if not w.is_empty() and w[0] == s.ship_id:
					eaters[w[1]] = true
	var seen := {t: true}
	var todo: Array[Vector3i] = [t]
	var head := 0
	while head < todo.size() and head < 400:
		var c: Vector3i = todo[head]
		head += 1
		var where := Interior.room_here(s, Interior.tile_center(c))
		var here := "this room" if c == t else ("the " + where if where != "" else "a room nearby")
		if s.breaches.has(c) and s.breaches[c] < 1.0:
			return ["HULL BREACH in %s is draining the air" % here, c]
		if vents.has(c):
			return ["OPEN HATCH in %s is venting the air" % here, c]
		if s.fires.has(c):
			return ["FIRE in %s is burning the air" % here, c]
		if eaters.has(c):
			return ["A LANIUS in %s is breathing the air" % here, c]
		for d: Vector3i in Interior.NEIGHBOURS:
			var n := c + d
			if not seen.has(n) and s.air.has(n) and Interior.edge_open(s, c, n):
				seen[n] = true
				todo.append(n)
	if o2_refill(s) <= 0.0:
		return ["NO AIR IS COMING: " + no_air_made(s), t]
	return ["", t]


## Nothing drains the room, the ship makes no air: the true cause, because the
## cure differs (vision, 24 Dec).
static func no_air_made(s: Node) -> String:
	var gens := range(s.types.size()).filter(func(i): return s.types[i] == "o2")
	if not s.has_power():
		return "%s has no power" % (("the Outpost" if Outpost.is_base(s) else "the ship") if gens.is_empty() else "O2 generator")
	if gens.is_empty():
		return "the %s makes the air and is broken" % ("command deck" if Outpost.is_base(s) else "cockpit")
	if gens.all(func(i): return s.ghost[i]):
		return "O2 generator is lost"
	return "O2 generator is broken" if gens.all(func(i): return s.hp[i] <= 0.0) else "O2 generator is switched off"
