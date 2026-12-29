class_name Warhead
## Antimatter warhead (specs/antimatter-warhead-page.md, passed by vision 24
## Dec): one shot for a large rocket launcher. Every number is a knob.
##
## Loaded beside the normal rocket; the gunner switches to it (key "shells").
## A click opens the launcher's doors for DOORS s, seen by everybody, then it
## flies: slow, any gun shoots it down, and shot down it is a dud. It goes off
## on whatever it touches: everything within REACH m, friends too. A raised
## shield between a ship and the blast takes all of it for that ship and goes
## down. Too close to the ship that fired it, it is a dud as well.
##
## Host state on the ship: meta "warhead" {part: true} (loaded), "warhead_on"
## {part: true} (switched to). Synced: doors_part, doors_t. How one gets into
## the launcher (fabricator, dock) is economy's: load_one().

const SITS := "Normal rockets: "   # the line for whoever sits down at it begins so
const WEAPON := "antimatter_warhead"
const LAUNCHER := "rocket_l"
const ROOF_WAY := 40        # cells over its roof that must be free
const DOORS := 5.0          # s the launcher stands open before it flies
const REACH := 40.0         # m
const ABOARD_REACH := 25.0  # m, when its launcher, store or fabricator is destroyed
const DUD := 150.0          # m from the ship that fired it
const NEAR := 250.0         # m: nearer than this it cannot come round to the target's deck level any more, so it is not launched
## Damage to each part by its distance from the blast (m): straight lines between.
const TABLE := [[0.0, 600.0], [10.0, 600.0], [20.0, 300.0], [30.0, 120.0], [40.0, 30.0]]
const SHELTER := 2          # each two rooms in between halve it
const VAULT_SHARE := 1.0 / 3.0
const WHOLE := 0.7           # hull a larger ship needs for that mercy
const LEFT := 0.5           # and it takes no more of the hull than down to this
const SPLIT := 0.1          # no more than this breaks away as loose pieces
const SPARED := 0.2          # of its health is what the last brain or reactor keeps
static var last_kind := false   # for the bench: whether the last ship was spared
static var last_end := ""       # and how the last one ended: "blast", "dud"
## For its card and its list of answers (vision 24 Dec): nobody outruns it.
const CARD := "Point defence always stops it. First break their point defence or get their shield down, then fire."
const PERSON := 300.0       # damage that is a person's whole health


# --- In the launcher ----------------------------------------------------------------

static func fits(s: Node, i: int) -> bool:
	return s.types[i] == LAUNCHER and s.hp[i] > 0.0 and not loaded(s, i) and not covered(s, i)


## Our own cells that stand over a launcher that fills `mine`, nearest first,
## none when its roof is free up to space. The doors open upwards and the warhead rises
## first, so it needs that way whichever way the launcher points. has(cell) =
## something is built there. The builder's mark asks the same.
static func roof_cover(mine: Array, has: Callable) -> Array:
	var out := []
	for k in range(1, ROOF_WAY):
		for q: Vector3i in mine:
			var over := q + Vector3i.UP * k
			if not over in mine and has.call(over):
				out.append(over)
	return out


## Built over: this launcher takes no warhead. What is shot away still counts,
## so the ship keeps to what the builder said.
static func covered(s: Node, i: int) -> bool:
	var known: Dictionary = s.get_meta("roofed", {})   # asked every frame at a dock; a ship's cells never move
	if known.get("n", 0) != s.types.size():
		known = {"n": s.types.size()}
		s.set_meta("roofed", known)
	if not known.has(i):
		known[i] = _covered(s, i)
	return known[i]


## A large launcher here still works but stands under a roof: say so.
static func roofed(s: Node, i: int) -> bool:
	return s.types[i] == LAUNCHER and s.hp[i] > 0.0 and covered(s, i)


static func _covered(s: Node, i: int) -> bool:
	var at := {}
	var mine := []
	for j in s.types.size():
		for x in s.sizes[j].x:
			for y in s.sizes[j].y:
				for z in s.sizes[j].z:
					var q: Vector3i = s.cells[j] + Vector3i(x, y, z)
					at[q] = true
					if j == i:
						mine.append(q)
	return not roof_cover(mine, func(q): return at.has(q)).is_empty()


static func loaded(s: Node, i: int) -> bool:
	return s.has_meta("warhead") and s.get_meta("warhead").has(i)


## Host: a warhead goes into launcher i. Returns whether it took it.
static func load_one(s: Node, i: int) -> bool:
	if not fits(s, i):
		return false
	_mark(s, "warhead", i, true)
	return true


static func armed(s: Node, i: int) -> bool:
	return s.has_meta("warhead_on") and s.get_meta("warhead_on").has(i)


static func arm(s: Node, i: int, on: bool) -> void:
	if on and not loaded(s, i):
		return
	_mark(s, "warhead_on", i, on)
	if not on and s.doors_part == i:
		_shut(s)


static func _mark(s: Node, key: String, i: int, on: bool) -> void:
	var all: Dictionary = s.get_meta(key, {}).duplicate()
	if on:
		all[i] = true
	else:
		all.erase(i)
	if all.is_empty():
		s.remove_meta(key)
	else:
		s.set_meta(key, all)


static func _shut(s: Node) -> void:
	s.doors_part = -1
	s.doors_t = 0.0


## The gunner's key: the warhead or the normal rocket.
static func switch_seat(s: Node, seat: String) -> void:
	var mine := range(s.types.size()).filter(func(i): return s.seat_of[i] == seat and loaded(s, i))
	var on := not mine.any(func(i): return armed(s, i))
	for i in mine:
		arm(s, i, on)
		if not on and s.doors_part == i:
			_shut(s)   # back to the rocket: the doors close, the warhead stays


## A person sits down: the normal rocket, whatever the bot had chosen, and the
## line that says so.
static func person_sits(s: Node, seat: String, peer: int, arena: Node) -> void:
	for i in s.types.size():
		if s.seat_of[i] == seat and loaded(s, i):
			arm(s, i, false)
			arena.notify_peer(peer, SITS + "{shells} for the antimatter warhead")


static func tile_word(s: Node, i: int) -> String:
	if s.doors_part == i:
		if s.doors_bow == CLOSE:
			return "TOO CLOSE"
		if s.doors_t > 0.0:
			return "DOORS OPEN  %d s" % ceili(s.doors_t)
		return "NO CLEAR WAY" if s.doors_bow == NO_WAY else "AIM TO LAUNCH"
	if covered(s, i):
		return "ROOF COVERED"
	return "WARHEAD ON" if armed(s, i) else "WARHEAD"


## The line over the weapon bar while the doors stand open: what happens by
## itself, never "click to fire" (QA round 50).
static func bar_word(s: Node) -> String:
	if s.doors_bow == CLOSE:
		return "TOO CLOSE: it needs %d m" % roundi(NEAR)
	if s.doors_t > 0.0:
		return "WARHEAD LEAVES IN %d s" % ceili(s.doors_t)
	return "WARHEAD WAITS FOR A CLEAR WAY" if s.doors_bow == NO_WAY else "POINT AT IT: THE WARHEAD LEAVES BY ITSELF"


static func unpack(s: Node, all: Dictionary, on: Dictionary) -> void:
	for pair in [["warhead", all], ["warhead_on", on]]:
		if not pair[1].is_empty():
			s.set_meta(pair[0], pair[1])
		elif s.has_meta(pair[0]):
			s.remove_meta(pair[0])


# --- Bots ---------------------------------------------------------------------------

const BOT_NEAR := 290.0
const BOT_CLEAR := 340.0
const BOT_FAR := 600.0
const FRIEND := 60.0   # m a friend must be from the target

## Host: a bot gunner takes it only for a worthy target it can hope to hit.
static func bot_choice(s: Node, seat: String, foe: Node, arena: Node) -> void:
	if not s.has_meta("warhead"):
		return
	for i in s.types.size():
		if s.seat_of[i] == seat and loaded(s, i):
			var on := bot_wants(s, foe, arena, 50.0 if s.doors_part == i else 0.0)
			if on != armed(s, i):
				arm(s, i, on)


## A bot stays clear of its own warhead from the moment the doors open until it
## must have arrived, or it comes so close that it is a dud.
static func keep_off(s: Node) -> float:
	return BOT_CLEAR if s.doors_part >= 0 or Defs.game_time() - float(s.get_meta("war_away", -INF)) < 15.0 else 0.0


static func bot_wants(s: Node, foe: Node, arena: Node, slack := 0.0) -> bool:
	if foe == null or not foe.alive:
		return false
	var d: float = foe.global_position.distance_to(s.global_position)
	if d < BOT_NEAR - slack or d > BOT_FAR + slack:
		return false
	var base: bool = foe.design.get("base", false)
	if not base and not str(foe.design.get("class", "")) in ["Frigate", "Juggernaut", "Behemoth"]:
		return false
	if base and foe.shield_arc_for(s.global_position) >= 0:
		return false
	if not base and arena.get("galaxy") != null and not (can_answer(foe) and has_mates(foe, arena)):
		return false
	if foe.boosting and foe.velocity.dot(foe.global_position - s.global_position) > 0.0:
		return false
	for id in arena.ships:
		var o = arena.ships[id]
		if o != s and o.team == s.team and o.alive and arena.same_space(o, foe) and o.global_position.distance_to(foe.global_position) - o.radius < FRIEND:
			return false
	return true


## In a match a bot fires one only at a ship that can stop it, with a shield or
## with point defence, and never at the last one its team flies (vision 24 Dec:
## nobody is erased who had no answer).
static func can_answer(s: Node) -> bool:
	return s.shield_hp > 1.0 or range(s.types.size()).any(func(i): return Defs.family(s.types[i]) == "pd" and s.is_online(i) and s.hp[i] > 0.0)


static func has_mates(s: Node, arena: Node) -> bool:
	return arena.ships.values().any(func(o): return o != s and o.alive and o.team == s.team and not o.design.get("base", false))


# --- Out of it ----------------------------------------------------------------------

## The gunner clicked: the doors open (one launcher at a time).
static func open(s: Node, i: int, seat: String, arena: Node) -> void:
	if s.doors_part >= 0 or covered(s, i):
		return
	s.doors_part = i
	s.doors_t = DOORS
	s.set_meta("doors_seat", seat)
	s.doors_bow = up_of(s)
	s.set_meta("bow_next", 0.0)
	arena.log_event("warhead_doors", {"ship": s.display_name()})


## Host, every tick.
static func step(s: Node, delta: float, arena: Node) -> void:
	var i: int = s.doors_part
	if i < 0:
		return
	if not s.alive or s.hp[i] <= 0.0 or not loaded(s, i) or not s.is_online(i) or covered(s, i):
		_shut(s)
		return
	var seat: String = s.get_meta("doors_seat", "helm")
	var dir: Vector3 = Gunnery.fire_dir(s, i, s._aim_for(seat).normalized())
	var w: Dictionary = Defs.WEAPONS[WEAPON]
	var t = arena.ships.get(s.target_id)
	if t == null:
		t = arena.ships.get(arena._nearest_enemy(s.team, s.global_position, int(s.system)))
	if t != null and s.global_position.distance_to(t.global_position) - t.radius < NEAR:
		s.doors_bow = CLOSE   # a dud, asked every tick: the count stands still and goes on from there (vision)
		return
	s.doors_t = maxf(0.0, s.doors_t - delta)
	if s.doors_bow == CLOSE or Defs.game_time() >= float(s.get_meta("bow_next", 0.0)):
		s.set_meta("bow_next", Defs.game_time() + LOOK)
		s.doors_bow = up_of(s) if t == null else choose_bow(arena, s.global_transform * s.cell_pos(i), up_of(s) * Clarity.speed(w) * float(w.launch), 0.0, t, s.target_module if t.ship_id == s.target_id else -1, s, NO_WAY if held(s) else s.doors_bow)
	if s.doors_t > 0.0:
		return
	if held(s) or Gunnery.can_bear(s, i, dir) != "":
		return   # it stands open until the way is clear and the launcher points there
	_shut(s)
	_mark(s, "warhead_on", i, false)
	_mark(s, "warhead", i, false)
	s.cooldown[i] = Defs.WEAPONS[Defs.MODULES[LAUNCHER].weapon].charge
	s.last_fired = Defs.game_time()
	arena.fire(s, WEAPON, s.global_transform * s.cell_pos(i), up_of(s) * float(w.speed), seat)   # out of its roof (covered), then it turns
	var id: int = arena._next_proj_id - 1
	arena._projectiles[id]["bow"] = s.doors_bow
	arena._projectiles[id]["bow_id"] = id
	arena.warhead_bow.rpc(id, s.doors_bow)
	s.set_meta("war_away", Defs.game_time())
	var foe = arena.ships.get(s.target_id)
	arena.log_event("warhead_away", {"ship": s.display_name(), "team": s.team, "at": foe.display_name() if foe != null else ""})


# --- Its way ------------------------------------------------------------------------

const LOOK := 0.5       # s between two looks at the way ahead
const ROOM := 10.0      # m it keeps from rocks and ships it must not touch
const NO_WAY := Vector3.ZERO
const CLOSE := Vector3.ONE * 9.0   # in the place of the bow: the target is under NEAR m away
const FINE := 0.1       # s, for the moment it strikes
const STEP := 0.2       # s, for the way worked out ahead
const FLAT := 0.02      # share of the height that is as good as straight


## Does the launcher keep it, whatever the aim?
static func held(s: Node) -> bool:
	return s.doors_bow == NO_WAY or s.doors_bow == CLOSE


## The way out of the launcher: through its roof, so covered() asks for that way.
static func up_of(s: Node) -> Vector3:
	return s.global_basis.y.normalized()


## Where it will fly from here, a point every STEP s until it reaches the target.
static func way(arena: Node, from: Vector3, vel: Vector3, age: float, t: Node, module: int, bow: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array([from])
	var w: Dictionary = Defs.WEAPONS[WEAPON]
	var pos := from
	for k in 150:
		vel = arena.missile_step(t, module, pos, vel, w, STEP, age, bow)
		age += STEP
		pos += vel * STEP
		out.append(pos)
		if pos.distance_to(t.global_position) < t.radius:
			break
	return out


## How it gets to t, by the real bow and with t flying on as it does now: the one
## answer for the plate, the ring and the count. {"secs", "at" (world, where it
## strikes), "from" (unit, from t towards where it comes from at the end), "arc"
## (the shield that takes it, -1 = none stands there)}, {} = it does not arrive.
static func arrival(arena: Node, from: Vector3, vel: Vector3, age: float, t: Node, module: int, bow: Vector3) -> Dictionary:
	var w: Dictionary = Defs.WEAPONS[WEAPON]
	var near: float = t.radius + 30.0   # nothing of t reaches farther, shields included
	var pos := from   # seen from t: its own way is taken off each step
	var secs := 0.0
	for k in 600:
		vel = arena.missile_step(t, module, pos, vel, w, FINE, age, bow)
		age += FINE
		var next: Vector3 = pos + (vel - t.velocity) * FINE
		if next.distance_to(t.global_position) > near:
			secs += FINE
			pos = next
			continue
		var shields: Array = t.shield_blocks(pos, next)
		if not shields.is_empty():
			return {"secs": secs, "at": shields[0].point, "from": (pos - next).normalized(), "arc": shields[0].arc}
		var hull = t.hull_entry(pos, next)
		if hull != null:
			return {"secs": secs, "at": hull, "from": (pos - next).normalized(), "arc": -1}
		secs += FINE
		pos = next
	return {}


## The raised shield that needs the least turning to stand towards `dir` (world):
## [arc, degrees the ship must turn, + = to the right], [] = none is up.
static func shield_near(s: Node, dir: Vector3) -> Array:
	var on: Vector3 = s.global_basis.inverse() * dir
	var best := []
	for a in s.shield_mods.size():
		if s.shield_arc_hp[a] <= 1.0 or s.hp[s.shield_mods[a]] <= 0.0:
			continue
		var faces: Vector3 = s.arc_dir(a)
		var by := rad_to_deg(angle_difference(atan2(faces.x, -faces.z), atan2(on.x, -on.z)))
		if best.is_empty() or absf(by) < absf(best[1]):
			best = [a, by]
	return best


## What it must not touch on the way to t: [place, radius, velocity].
static func in_the_way(arena: Node, from: Vector3, t: Node, by: Node) -> Array:
	var out := []
	var sys := int(t.system)
	var seen := {}
	for at: Vector3 in [from, from.lerp(t.global_position, 0.5), t.global_position]:
		for rk: Array in arena.rocks_near(at, sys):
			if not seen.has(rk[0]):
				seen[rk[0]] = true
				if float(rk[1]) > 0.1:
					out.append([rk[0], float(rk[1]) + ROOM, Vector3.ZERO])
	for id in arena.ships:
		var o = arena.ships[id]
		if o != t and o != by and not o.stowed and (o.alive or o.wreck >= 0.0) and arena.same_space(o, t):
			out.append([o.global_position, o.radius + ROOM, o.velocity])
	return out


static func is_clear(points: PackedVector3Array, things: Array) -> bool:
	for th in things:
		var c: Vector3 = th[0]
		var r2: float = th[1] * th[1]
		for k in range(1, points.size()):
			var o: Vector3 = c + (th[2] as Vector3) * STEP * k
			if Geometry3D.get_closest_point_to_segment(o, points[k - 1], points[k]).distance_squared_to(o) < r2:
				return false
	return true


## The side it bows to, so that it meets no rock, no third ship and none of its
## own team (vision 24 Dec): the one it has while that is clear, then all round,
## high before low. NO_WAY = none is clear.
static func choose_bow(arena: Node, from: Vector3, vel: Vector3, age: float, t: Node, module: int, by: Node, now := Vector3.UP) -> Vector3:
	var things := in_the_way(arena, from, t, by)
	if now != NO_WAY and (things.is_empty() or is_clear(way(arena, from, vel, age, t, module, now), things)):
		return now
	var line: Vector3 = (t.global_position - from).normalized()
	var up: Vector3 = up_of(by) if by != null else Vector3.UP
	if absf(line.dot(up)) > 0.9:
		up = Vector3.UP if absf(line.y) < 0.9 else Vector3.RIGHT
	up = (up - line * up.dot(line)).normalized()
	for high in [1.0, 0.5]:
		for turn in [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]:
			var bow: Vector3 = up.rotated(line, deg_to_rad(turn)) * high
			if is_clear(way(arena, from, vel, age, t, module, bow), things):
				return bow
	return up * FLAT if is_clear(way(arena, from, vel, age, t, module, up * FLAT), things) else NO_WAY


## Host, every tick of its flight: something moved into the way, so it bows to
## another side, if there is one.
static func keep_clear(arena: Node, p: Dictionary, t: Node) -> void:
	if float(p.age) < float(p.get("look", 0.0)):
		return
	p["look"] = float(p.age) + LOOK
	var was: Vector3 = p.get("bow", Vector3.UP)
	var bow := choose_bow(arena, p.pos, p.vel, p.age, t, int(p.get("module", -1)), arena.ships.get(p.owner), was)
	if bow != was and bow != NO_WAY:
		p["bow"] = bow
		if p.has("bow_id"):
			arena.warhead_bow.rpc(int(p.bow_id), bow)


# --- For every screen ---------------------------------------------------------------

## The way it will take while the doors of s stand open, to draw: [] = none.
static func doors_way(arena: Node, s: Node) -> PackedVector3Array:
	var t = arena.ships.get(s.target_id)
	if s.doors_part < 0 or held(s) or t == null or not t.alive:
		return PackedVector3Array()
	var from: Vector3 = s.global_transform * s.cell_pos(s.doors_part)
	var w: Dictionary = Defs.WEAPONS[WEAPON]
	return way(arena, from, up_of(s) * Clarity.speed(w) * float(w.launch), 0.0, t, s.target_module, s.doors_bow)


## The warheads in flight on this screen: [{"at", "vel", "target", "owner", "way"}].
static func flying(arena: Node) -> Array:
	var out := []
	for m: Node3D in arena._proj_nodes.values():
		if m.get_meta("weapon", "") != WEAPON or m.get_meta("ended", false):
			continue
		var it := {"at": m.position, "vel": m.get_meta("vel"), "target": int(m.get_meta("target", 0)), "owner": int(m.get_meta("owner", 0)), "way": PackedVector3Array()}
		var t = arena.ships.get(it.target)
		if t != null and t.alive:
			it.way = way(arena, it.at, it.vel, float(m.get_meta("age", 0.0)), t, int(m.get_meta("module", -1)), m.get_meta("bow", Vector3.UP))
		out.append(it)
	return out


## The one thing the ship it flies at is told to do (vision 24 Dec).
static func order(s: Node) -> String:
	for hp in s.shield_arc_hp:
		if hp > 1.0:
			return "TURN YOUR SHIELD TO IT"
	return "SHOOT IT DOWN"


# --- Going off ----------------------------------------------------------------------

## A flying one touched something at `at`: a shield, a hull, a rock.
static func arrive(arena: Node, p: Dictionary, at: Vector3, struck := 0) -> void:
	if p.get("spent", false):
		return
	p["spent"] = true
	p["struck"] = struck   # the ship whose hull it hit
	last_end = "blast"
	var by = arena.ships.get(p.owner)
	if by != null and arena._shot_in(p, by) and by.global_position.distance_to(at) < DUD:
		last_end = "dud"
		ShipSystems._label(arena, at, "DUD · under %d m" % int(DUD), p)
		arena._impact.rpc(at, arena.IMPACT_SHOT, p.owner, p.team, p.seat, 0, -1, 0.0, false, WEAPON)
		arena.log_event("warhead_dud", {"why": "too close"})
		return
	blast(arena, at, int(p.get("sys", -1)), REACH, p)


## Damage of a blast of this reach to a part d metres away.
static func damage_at(d: float, reach := REACH) -> float:
	d *= REACH / reach
	if d > REACH:
		return 0.0
	for k in range(1, TABLE.size()):
		if d <= TABLE[k][0]:
			return remap(d, TABLE[k - 1][0], TABLE[k][0], TABLE[k - 1][1], TABLE[k][1])
	return 0.0


## The nearest cell of part k to a point (both in cells).
static func _near_cell(s: Node, k: int, at: Vector3) -> Vector3:
	var best := Vector3.INF
	for q in s.cells_of(k):
		if best == Vector3.INF or Vector3(q).distance_squared_to(at) < best.distance_squared_to(at):
			best = Vector3(q)
	return best


## Standing rooms between a point and part k (its nearest cell).
static func between(s: Node, k: int, at: Vector3, to: Vector3) -> int:
	var seen := {}
	var n := ceili(at.distance_to(to) / 0.4)
	for j in range(0, n):
		var q := at.lerp(to, float(j) / n)
		var o: int = s.cell_owner.get(Vector3i(roundi(q.x), roundi(q.y), roundi(q.z)), -1)
		if o >= 0 and o != k and s.hp[o] > 0.0 and not s.ghost[o]:
			seen[o] = true
	return seen.size()


## What a blast at `at` (world) would do to every part of s: {part: damage}.
static func plan(s: Node, at: Vector3, reach := REACH) -> Dictionary:
	var out := {}
	var local: Vector3 = (s.global_transform.affine_inverse() * at) / s.CELL
	for k in s.types.size():
		if s.ghost[k]:
			continue
		var c := _near_cell(s, k, local)
		var dmg := damage_at(c.distance_to(local) * s.CELL, reach)
		if dmg <= 0.0:
			continue
		dmg *= pow(0.5, floorf(between(s, k, local, c) / float(SHELTER)))
		if s.types[k] == "vault":
			dmg = minf(dmg, s.max_hp[k] * VAULT_SHARE)
		out[k] = dmg
	return out


## A frigate or larger that was nearly whole keeps a brain, a reactor and enough
## hull to live: one warhead cripples it, the second kills (vision 24 Dec).
static func mercy(s: Node) -> bool:
	return s.alive and s.health_fraction() >= WHOLE and str(s.design.get("class", "")) in ["Frigate", "Juggernaut", "Behemoth"]


## Parts that must keep SPARED of themselves: the brain and the reactor this
## blast hurts least.
static func hearts(s: Node, hits: Dictionary) -> Array:
	var out := []
	for heart in ["brain", "reactor"]:
		var best := -1
		var best_left := -INF
		for k in s.types.size():
			if s.hp[k] <= 0.0 or s.ghost[k] or not (s.types[k] in Defs.BRAINS if heart == "brain" else Defs.family(s.types[k]) == "reactor"):
				continue
			var left: float = s.hp[k] - float(hits.get(k, 0.0))
			if left > best_left:
				best = k
				best_left = left
		if best >= 0:
			out.append(best)
	return out


## Would more than SPLIT of the hull come loose without part i?
static func holds_much(s: Node, i: int) -> bool:
	var was: int = s.ghost[i]
	s.ghost[i] = 1
	var groups: Array = s.part_groups()
	s.ghost[i] = was
	var sizes := groups.map(func(g): return g.reduce(func(sum, j): return sum + s.max_hp[j], 0.0))
	var all := 0.0
	for v in sizes:
		all += v
	return groups.size() > 1 and all - float(sizes.max()) > all * SPLIT


static func blast(arena: Node, at: Vector3, sys: int, reach := REACH, p := {}) -> void:
	var held := []   # whose raised shield takes it: for the sound (WarheadSound)
	for id in arena.ships:
		var h = arena.ships[id]
		if h.alive and int(p.get("struck", 0)) != id and h.global_position.distance_to(at) <= h.radius + reach and h.shield_arc_for(at) >= 0:
			held.append(id)
	arena.sys_fx.rpc(ShipSystems.Fx.ANTIMATTER, [at, reach, sys, held, int(p.get("struck", 0)) != 0])
	var flew: Array = arena.ships.values().filter(func(o): return o.alive)
	for id in arena.ships.keys():
		var s = arena.ships.get(id)
		if s == null or s.stowed or not (s.alive or s.wreck >= 0.0) or sys >= 0 and int(s.system) >= 0 and int(s.system) != sys:
			continue
		if s.global_position.distance_to(at) > s.radius + reach:
			continue
		_on_ship(arena, s, at, reach, p, int(p.get("struck", 0)) == s.ship_id)
	arena.log_event("antimatter_blast", {"reach": reach, "shields": held.map(func(id): return arena.ships[id].display_name()),
		"killed": flew.filter(func(o): return not o.alive).map(func(o): return o.display_name())})
	for peer in arena.evas.keys():
		var e: Dictionary = arena.evas[peer]
		if sys >= 0 and int(e.get("sys", -1)) >= 0 and int(e.sys) != sys:
			continue
		_person(arena, peer, damage_at((e.pos as Vector3).distance_to(at), reach), true)
	for id in arena._projectiles:
		var o: Dictionary = arena._projectiles[id]
		if o != p and Defs.WEAPONS[o.weapon].has("hp") and int(o.get("sys", -1)) == sys and (o.pos as Vector3).distance_to(at) <= reach:
			o.hp = 0.0
	var now := Defs.game_time()
	for id in arena.mines.keys():
		var m: Dictionary = arena.mines[id]
		if (sys < 0 or int(m.sys) < 0 or sys == int(m.sys)) and Mines.at(m, now).distance_to(at) <= reach:
			Mines.wear(arena, id, 9999.0, WEAPON)


static func _on_ship(arena: Node, s: Node, at: Vector3, reach: float, p: Dictionary, bare: bool) -> void:
	for i in s.house_drones.keys():
		if OutDrones.is_out(s.house_drones[i].kind) and OutDrones.world(s, s.house_drones[i]).distance_to(at) <= reach:
			BayDrones.hurt(arena, s, i, 9999.0, 0)
	var arc: int = s.shield_arc_for(at) if s.alive and not bare else -1   # it struck the hull: no shield was in its way
	if arc >= 0:
		s.damage_shield(s.shield_arc_hp[arc] + 1.0, arc)
		if not p.is_empty():
			ShipSystems._label(arena, s.global_transform * s.cell_pos(s.shield_mods[arc]), "SHIELD TOOK THE BLAST", p)
		return
	if not p.is_empty():
		ShipSystems.mark_foe_hit(s, int(p.get("team", -1)))
	s.set_meta("last_harm", "an antimatter blast")
	var hits := plan(s, at, reach)
	for peer in arena.crew.keys():
		if arena.crew[peer].get("covered", false):
			continue
		var tile = ShipSystems.person_tile(s, peer, arena)
		if tile == null:
			continue
		var local: Vector3 = (s.global_transform.affine_inverse() * at) / s.CELL
		_person(arena, peer, damage_at(Vector3(tile).distance_to(local) * s.CELL, reach) * pow(0.5, floorf(between(s, -1, local, Vector3(tile)) / float(SHELTER))), false)
	var kind := mercy(s)
	last_kind = kind
	if kind:
		s.set_meta("mercy", hearts(s, hits))
	var order := hits.keys()
	order.sort_custom(func(a, b): return hits[a] > hits[b])
	for k in order:
		if kind and s.health_fraction() < LEFT:
			break
		s._hurt(k, hits[k], arena)
	s.remove_meta("mercy")
	if s.alive:
		s._check_destroyed(arena)


static func _person(arena: Node, peer: int, dmg: float, outside: bool) -> void:
	if dmg <= 0.0:
		return
	var hurt := Defs.CREW_HP * dmg / PERSON
	if outside and float(arena.crew[peer].hp) - hurt <= 0.5:
		arena.eva_dies(peer, "antimatter")
	else:
		arena.hurt_person(peer, hurt, "antimatter")


## Host: a part with one inside is destroyed: it goes off there.
static func on_part_destroyed(s: Node, i: int, arena: Node) -> void:
	if not loaded(s, i):
		return
	_mark(s, "warhead", i, false)
	_mark(s, "warhead_on", i, false)
	if s.doors_part == i:
		_shut(s)
	go_off_aboard(s, i, arena)


## One lying in part i (launcher, store, fabricator) goes off there: friend and foe.
static func go_off_aboard(s: Node, i: int, arena: Node) -> void:
	var at: Vector3 = s.global_transform * s.cell_pos(i)
	var sys := int(s.system)
	(func(): blast(arena, at, sys, ABOARD_REACH)).call_deferred()
