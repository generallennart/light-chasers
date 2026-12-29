class_name Gunnery
## Near-final gunnery (Cosmoteer translated, G 2026-12-08): firing arcs that
## your own parts block, piercing shots with flat armour soak, full friendly
## fire and the aim prediction the views draw. Host and clients run the same
## maths, so a gunner's HUD shows exactly what the host will do.
##
## Public (also reachable as ShipSystems.gun_dir / can_bear / predict_hit):
##   gun_dir(ship, i) -> Vector3        ship-local facing of gun i
##   arc_deg(type) -> float             half-angle of its cone
##   can_bear(ship, i, dir) -> String   "" fires, "slow" can't follow a target
##                                      this small, "arc" out of arc, "blocked"
##   predict_hit(ship, i, dir) -> Dictionary  {point, ship_id, module, ally,
##       own_block, rock, shield, in_arc, enemy}
##   bearing(ship, seat, aim) -> Vector2i  guns that can fire / guns of the seat

const CELL := Unit.CELL
## Facings a builder can give a weapon (shields use the four sides).
const DIRS := {"front": Vector3(0, 0, -1), "back": Vector3(0, 0, 1), "left": Vector3(-1, 0, 0),
	"right": Vector3(1, 0, 0), "up": Vector3(0, 1, 0), "down": Vector3(0, -1, 0)}

## The arena, set by CombatArena._ready (views call predict_hit without one).
static var arena: Node = null


static func friendly_fire() -> bool:
	return bool(Net.settings.get("friendly_fire", true))


static func weapon_of(s: Node, i: int) -> Dictionary:
	var def: Dictionary = Defs.MODULES.get(s.types[i], {})
	return Defs.WEAPONS.get(def.get("weapon", ""), {})


static func arc_deg(type: String) -> float:
	var def: Dictionary = Defs.MODULES.get(type, {})
	return float(Defs.WEAPONS.get(def.get("weapon", ""), {}).get("arc", 180.0))


## Ship-local facing of gun i: the builder's facing, else forward for pilot
## guns and outward from the centre (snapped to a side) for gunner seats.
static func gun_dir(s: Node, i: int) -> Vector3:
	# Guns the pilot fires point only forward along the cockpit (G, vision
	# 2026-12-09): most weapons need a gunner. "pilot_aims" parts are the
	# exception for later.
	if i < s.seat_of.size() and s.seat_of[i] == "helm" and not Defs.MODULES[s.types[i]].get("pilot_aims", false):
		return DIRS.front
	var f: String = s.facing_of[i] if i < s.facing_of.size() else ""
	if DIRS.has(f):
		return DIRS[f]
	if i < s.seat_of.size() and s.seat_of[i] == "helm":
		return DIRS.front
	var c: Vector3 = s.cell_pos(i) / CELL
	c.y = 0.0
	if c.length() < 0.1:
		return DIRS.front
	return Vector3(signf(c.x), 0, 0) if absf(c.x) > absf(c.z) else Vector3(0, 0, signf(c.z))


## True if a world direction lies inside gun i's cone (generous up and down).
static func in_arc(s: Node, i: int, dir: Vector3) -> bool:
	var arc := arc_deg(s.types[i])
	if arc >= 180.0:
		return true
	var f := gun_dir(s, i)
	if f.y < -0.5:   # hung under the belly
		arc = float(Defs.WEAPONS.get(Defs.MODULES[s.types[i]].get("weapon", ""), {}).get("arc_down", arc))
	var local: Vector3 = s.global_basis.inverse() * dir
	if absf(f.y) < 0.5:
		local.y *= Defs.ARC_VERTICAL
	if local.length() < 0.0001:
		return false
	return f.angle_to(local.normalized()) <= deg_to_rad(arc) + 0.0001


## First own part (alive, not a ghost, not the gun itself) a shot from gun i
## along a world direction would run into, or -1.
static func blocker(s: Node, i: int, dir: Vector3) -> int:
	var own := {}
	for c in s.cells_of(i):
		own[c] = true
	var from: Vector3 = s.cell_pos(i) / CELL
	var d: Vector3 = (s.global_basis.inverse() * dir).normalized()
	var reach: float = s.radius / CELL + 2.0
	var t := 0.4
	var last := Vector3i(9999, 9999, 9999)
	while t < reach:
		var p := from + d * t
		t += 0.4
		var c := Vector3i(roundi(p.x), roundi(p.y), roundi(p.z))
		if c == last or own.has(c):
			continue
		last = c
		var idx: int = s.cell_owner.get(c, -1)
		if idx >= 0 and idx != i and s.hp[idx] > 0.0:
			return idx
	return -1


## How far gun i reaches THIS target, m: a roof gun's hard shells fly further than a
## person can hit a small ship with them (BattleStations.HAND_REACH),
## also while nobody sits there yet: who is sent to it must reach something. 0 = no reach of its own.
static func reach_on(s: Node, i: int, target: Node) -> float:
	var reach := Defs.part_reach(s.types[i])
	return minf(reach, BattleStations.HAND_FAR) if target != null and BattleStations.is_roof(s, i) \
		and not target.design.get("base", false) and not str(target.design.get("class", "")) in Defs.WEAPONS.laser_heavy.tracks else reach


## A gun with "tracks" turns too slowly for ships of any other class, unless a
## person sits at it (the Outpost's roof guns, BattleStations.by_hand). Never
## true without a target: a gunner may still shoot into the open.
## `shown`: as raiders can know it, from what the gun has done (BattleStations.saw_shot).
static func too_slow_for(s: Node, i: int, target: Node, shown := false) -> bool:
	var tracks: Array = Defs.WEAPONS.get(Defs.MODULES[s.types[i]].get("weapon", ""), {}).get("tracks", [])
	return target != null and not tracks.is_empty() and not target.design.get("base", false) \
		and not str(target.design.get("class", "")) in tracks and not (BattleStations.hand_seen(s, i) if shown \
		else BattleStations.by_hand(s, i) and s.global_position.distance_to(target.global_position) <= BattleStations.HAND_FAR)


## A base's slow roof lasers: do they shoot at us? Players must see why a
## corvette is spared (vision 23 Dec). "" without such guns alive.
static func roof_gun_words(target: Node, mine: Node) -> String:
	if target == null or mine == null or not target.alive:   # a silent post shoots at nobody
		return ""
	var up := range(target.types.size()).filter(func(i: int) -> bool: return target.types[i] == "laser_heavy" and target.hp[i] > 0.0)
	if up.is_empty():
		return ""
	return "ROOF LASERS: too slow to hit a ship this small" if up.all(func(i: int) -> bool: return too_slow_for(target, i, mine, true)) else "ROOF LASERS: can hit a ship your size to %d m" \
		% int(BattleStations.reach() if str(mine.design.get("class", "")) in Defs.WEAPONS.laser_heavy.tracks else BattleStations.HAND_REACH)


## The same line once a roof gun has fired at a ship of my size: then it comes before
## what the base is a match for (vision, 29 Dec). "" = nothing seen yet. A frigate reads
## how far they reach before it is there: they outreach all it has.
const WARN_REACH := 1.7   # from this many times their reach on
static func roof_seen_words(target: Node, mine: Node) -> String:
	if target == null or mine == null or target.team == mine.team or not target.alive:
		return ""
	if str(mine.design.get("class", "")) in Defs.WEAPONS.laser_heavy.tracks:
		var up := range(target.types.size()).any(func(i: int) -> bool: return target.types[i] == "laser_heavy" and target.hp[i] > 0.0)
		var near: bool = mine.system == target.system and mine.global_position.distance_to(target.global_position) < WARN_REACH * BattleStations.reach()
		return "ROOF LASERS reach you to %d m" % int(BattleStations.reach()) if up and near else ""
	if not range(target.types.size()).any(func(i: int) -> bool: return target.hp[i] > 0.0 and BattleStations.hand_seen(target, i)):
		return ""
	return roof_gun_words(target, mine)


const HEAVY_CELLS := 6   # a gun this big is a heavy one: Laser M, Cannon M, Rocket M and up

## The guns of a base that can fire at this ship from where it stands: alive, switched on,
## inside their arc, not behind their own hull, not too slow for a ship this
## size. A base does not turn, so its weak side can be flown to.
static func guns_facing(b: Node, mine: Node) -> Array[int]:
	var found: Array[int] = []
	for i in b.types.size():
		var t: String = b.types[i]
		if b.hp[i] <= 0.0 or b.ghost[i] or not b.switched_on(i) or not Defs.family(t) in ["laser", "cannon", "rocket"] or too_slow_for(b, i, mine, b.team != mine.team):
			continue
		var dir: Vector3 = mine.global_position - b.to_global(b.cell_pos(i))
		# Its middle or an edge of it: past its own roof a gun hit a shuttle's
		# wing while its middle was hidden.
		var side: Vector3 = dir.cross(b.global_basis.y).normalized() * mine.radius
		var up: Vector3 = side.cross(dir).normalized() * mine.radius
		if [Vector3.ZERO, side, -side, up, -up].any(func(off: Vector3) -> bool: return in_arc(b, i, dir + off) and blocker(b, i, dir + off) < 0):
			found.append(i)
	return found


## The same in the target window's words (vision 28 Dec): the heavy guns when
## there are any, else the small ones. One fact, one line.
static func facing_words(b: Node, mine: Node) -> String:
	var guns := guns_facing(b, mine)
	if guns.is_empty():
		return "No gun reaches you here"
	var heavy := guns.filter(func(i: int) -> bool: return b.cells_of(i).size() >= HEAVY_CELLS).size()
	var n := heavy if heavy > 0 else guns.size()
	return "%d %s gun%s you" % [n, "heavy" if heavy > 0 else "small", " faces" if n == 1 else "s face"]


## "" = gun i can fire along dir; "slow" = can't follow a target this small; "arc" = outside its cone; "blocked" = one of
## our own parts is in the way (Cosmoteer: guns never shoot through you).
## hand: asked for a person who would sit down at it.
static func can_bear(s: Node, i: int, dir: Vector3, hand := false) -> String:
	if dir.length() < 0.0001:
		return "arc"
	if not hand and too_slow_for(s, i, s.enemy_target()):
		return "slow"
	if not in_arc(s, i, dir):
		return "arc"
	# A warhead leaves through the launcher's roof, so that is the way that counts.
	if Warhead.covered(s, i) if Warhead.armed(s, i) else blocker(s, i, dir) >= 0:
		return "blocked"
	return ""


## Direction a seat's guns are pointed this instant (world).
static func seat_aim(s: Node, seat: String) -> Vector3:
	return s._aim_for(seat)


## Guns of a seat that could fire at its aim now, and the seat's guns in all.
static func bearing(s: Node, seat: String, aim := Vector3.ZERO) -> Vector2i:
	if aim == Vector3.ZERO:
		aim = seat_aim(s, seat)
	var n := 0
	var ok := 0
	for i in s.types.size():
		if s.hp[i] <= 0.0 or not Defs.MODULES[s.types[i]].has("weapon"):
			continue
		if ControlLinks.gun_seat(s, i, s.get("control_guns") == true) != seat:
			continue
		n += 1
		if aim != Vector3.ZERO and can_bear(s, i, fire_dir(s, i, aim)) == "":
			ok += 1
	return Vector2i(ok, n)


## The direction gun i actually fires for a seat's aim: pilot guns fire
## straight ahead; a "pilot_aims" gun facing elsewhere shoots at the locked
## target (Cosmoteer's "fire at target").
static func fire_dir(s: Node, i: int, aim: Vector3) -> Vector3:
	if s.seat_of[i] != "helm":
		return aim
	if gun_dir(s, i) == DIRS.front:
		return -s.global_basis.z
	var a := arena
	var t = a.ships.get(s.target_id) if a else null
	if t != null and t.alive and a.same_space(s, t):
		var muzzle: Vector3 = s.global_transform * s.cell_pos(i)
		return (t.global_position - muzzle).normalized()
	return s.global_basis * gun_dir(s, i)


static var NOSE := true   # false = as up to v0.24, for the duel bench (--duel-nose=old)

## Is gun i the pilot's and aimed with the ship's nose?
static func by_nose(s: Node, i: int) -> bool:
	return NOSE and s.seat_of[i] == "helm" and gun_dir(s, i) == DIRS.front


static var _on := {}     # this frame's answers
static var _on_frame := -1


## THE answer to "would a click hit it": does gun i, fired along dir now, come to
## ship t, where it is or where it will be when the shot arrives? The weapon bar,
## the aim lines and the ring in the target window all ask here, so they never say
## opposite things (vision, 28 Dec). Reach, arc and own hull are part_reach and
## can_bear; click_hits has it all. keep: rad taken off, for whoever has said no.
static func on_target(s: Node, i: int, t: Node, dir: Vector3, keep := 0.0) -> bool:
	var w := weapon_of(s, i)
	if w.has("homing"):
		return true
	var now := Engine.get_process_frames()
	if now != _on_frame:
		_on_frame = now
		_on.clear()
	var key := [s.ship_id, i, t.ship_id, dir, keep]
	if not _on.has(key):
		_on[key] = _comes_to(s, i, t, dir.normalized(), w, keep)
	return _on[key]


static func _comes_to(s: Node, i: int, t: Node, dir: Vector3, w: Dictionary, keep: float) -> bool:
	var m: Vector3 = s.global_transform * s.cell_pos(i)
	var to: Vector3 = t.global_position - m
	if t.ship_id == s.target_id and dir.angle_to(shot_dir(s, i, dir, keep)) > 0.0001:
		return true   # bent onto it
	var speed: float = Clarity.speed(w) if w.has("speed") else 0.0
	var lead: Vector3 = (t.velocity - s.velocity) * (to.length() / speed) if speed > 0.0 else Vector3.ZERO
	var c := to + lead
	var wide := tan((s.pilot_scatter() if s.seat_of[i] == "helm" else 0.0) - keep)
	if c.dot(dir) < -t.radius or c.cross(dir).length() > maxf(t.radius, t.shield_radius()) + CELL + maxf(c.dot(dir), 0.0) * maxf(wide, 0.0):
		return false
	for k in t.types.size():
		if t.ghost[k]:
			continue
		var at: Vector3 = t.global_transform * t.cell_pos(k) + lead - m
		var ahead := at.dot(dir)
		if ahead > 0.0 and at.cross(dir).length() < Vector3(t.sizes[k]).length() * CELL * 0.5 + ahead * wide:
			return true
	return t.shield_max > 0.0 and not t.shield_blocks(m - lead, m - lead + dir * (c.length() + t.shield_radius()), ShipSystems.shield_min_frac(w)).is_empty()


## Where gun i's shot really goes when its seat aims along dir: near the locked
## target it is bent onto the place the target will be at (combat_ship._assist).
static func shot_dir(s: Node, i: int, dir: Vector3, keep := 0.0) -> Vector3:
	var w := weapon_of(s, i)
	if w.is_empty() or not w.has("speed") or arena == null:
		return dir
	return s._assist(dir, s.global_transform * s.cell_pos(i), w, (Defs.HELM_AIM_ASSIST if s.seat_of[i] == "helm" else Defs.AIM_ASSIST) - keep, arena, "", s.person_aims(s.seat_of[i], arena), by_nose(s, i))


## All of it for one gun at its seat's aim: it stands, reaches t, bears and is on it.
## (Loaded or not is the caller's question.)
static func click_hits(s: Node, i: int, t: Node, aim: Vector3) -> bool:
	if t == null or not t.alive or s.hp[i] <= 0.0 or not arena.same_space(s, t):
		return false
	var m: Vector3 = s.global_transform * s.cell_pos(i)
	var reach := reach_on(s, i, t)
	var dir := fire_dir(s, i, aim)
	return (reach <= 0.0 or m.distance_to(t.global_position) <= reach + t.radius) and can_bear(s, i, shot_dir(s, i, dir)) == "" and on_target(s, i, t, dir)


## Where a shot from gun i along dir would land if nothing moved: the aim
## line and the ally warning. Straight line, the gun's full range.
static func predict_hit(s: Node, i: int, dir: Vector3) -> Dictionary:
	var w := weapon_of(s, i)
	var muzzle: Vector3 = s.global_transform * s.cell_pos(i)
	var rng: float = w.get("range", 600.0)
	dir = dir.normalized()
	var out := {"point": muzzle + dir * rng, "ship_id": 0, "module": -1, "ally": false, "enemy": false,
		"own_block": false, "rock": false, "shield": false, "in_arc": in_arc(s, i, dir)}
	var b := blocker(s, i, dir)
	if b >= 0:
		out.own_block = true
		out.point = s.global_transform * s.cell_pos(b)
		out.ship_id = s.ship_id
		out.module = b
		return out
	var best := rng
	var a := arena
	if a == null:
		return out
	for rki in a.rocks.size():
		if not ShipSystems.rock_in_system(a, rki, s):
			continue
		var rk: Array = a.rocks[rki]
		var hit := _ray_sphere(muzzle, dir, rk[0], rk[1])
		if hit >= 0.0 and hit < best:
			best = hit
			out.rock = true
			out.point = muzzle + dir * hit
	# Bodies outside the rock list (belt boulders, worlds): sample along the line.
	if a.get("galaxy") != null and a.has_method("rocks_near"):
		var k := 0.0
		while k < rng:
			for rk in a.rocks_near(muzzle + dir * k, int(s.system)):
				var hit2 := _ray_sphere(muzzle, dir, rk[0], rk[1])
				if hit2 >= 0.0 and hit2 < best:
					best = hit2
					out.rock = true
					out.point = muzzle + dir * hit2
			k += Defs.AIM_ROCK_STEP
		for g in a.ground_works:   # legs and halls under a post: too small to sample
			if g.sys != int(s.system):
				continue
			for so in g.solids:
				var hit3 := _ray_sphere(muzzle, dir, so[0], so[1])
				if hit3 >= 0.0 and hit3 < best:
					best = hit3
					out.rock = true
					out.point = muzzle + dir * hit3
	for sid in a.ships:
		var t = a.ships[sid]
		if t == s or not t.alive or not a.same_space(s, t):
			continue
		var enter := _ray_sphere(muzzle, dir, t.global_position, t.shield_radius())
		if enter < 0.0 or enter >= best:
			continue
		var p := muzzle + dir * enter
		var far: float = enter + 2.0 * t.shield_radius()
		var m: int = t.raycast_module(p, muzzle + dir * minf(far, rng))
		var at := INF
		if m >= 0:
			at = muzzle.distance_to(t.global_transform * t.cell_pos(m))
		# Physical shields: only a surface the line really crosses stops it.
		var arc := -1
		var sb: Array = t.shield_blocks(muzzle, muzzle + dir * minf(far, rng), ShipSystems.shield_min_frac(w))
		if not sb.is_empty() and muzzle.distance_to(sb[0].point) < at:
			arc = sb[0].arc
			p = sb[0].point
			at = muzzle.distance_to(p)
			m = -1
		if m < 0 and arc < 0:
			continue
		if at >= best:
			continue
		best = at
		out.rock = false
		out.ship_id = sid
		out.module = m
		out.shield = arc >= 0
		out.ally = t.team == s.team
		out.enemy = t.team != s.team
		out.point = p if arc >= 0 else t.global_transform * t.cell_pos(m)
	return out


## Would this shot hit a friend? The same answer as predict_hit(...).ally, but
## where no friend stands along the line (nearly always) nothing else is looked
## at: neither the rocks nor the enemy. Bots ask it for every gun, 30 times a second.
static func ally_hit(s: Node, i: int, dir: Vector3) -> bool:
	if arena == null:
		return false
	var muzzle: Vector3 = s.global_transform * s.cell_pos(i)
	var d := dir.normalized()
	var rng: float = weapon_of(s, i).get("range", 600.0)
	for sid in arena.ships:
		var t = arena.ships[sid]
		if t == s or t.team != s.team or not t.alive or not arena.same_space(s, t):
			continue
		var enter := _ray_sphere(muzzle, d, t.global_position, t.shield_radius())
		if enter >= 0.0 and enter < rng:
			return predict_hit(s, i, dir).ally
	return false


## Distance along a ray to a sphere (or 0 if inside), -1 on a miss.
static func _ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := o - c
	var b := oc.dot(d)
	var cc := oc.length_squared() - r * r
	if cc <= 0.0:
		return 0.0
	var disc := b * b - cc
	if disc < 0.0 or b > 0.0:
		return -1.0
	return -b - sqrt(disc)


## A shot reaches a ship's hull: hit the first part, then pierce on through
## the line, each part taking the hit less its armour soak. Returns
## [[module, damage dealt, destroyed, reached through armour by a dense shell], ...] in order.
static func pierce_hit(s: Node, first: int, from: Vector3, vel_dir: Vector3, w: Dictionary, a: Node, dense := false) -> Array:
	var hits := []
	var budget: int = int(w.get("pierce", 0))
	var dmg: float = w.damage
	var passed := false   # a dense shell has gone through armour
	var m := first
	var seen := {}
	var local_dir: Vector3 = (s.global_basis.inverse() * vel_dir).normalized()
	var p: Vector3 = s.cell_pos(first) / CELL
	# A silent post counts the shot as fired, not what its plates let through:
	# behind armour the same guns took 32 or 138 s (24 Dec).
	FieldPost.count_shot(s, float(w.damage))
	while m >= 0:
		seen[m] = true
		var soak: float = Defs.MODULES[s.types[m]].get("soak", 0.0)
		var deal := maxf(dmg - soak, dmg * Defs.MIN_DAMAGE_SHARE)
		# A dense shell goes through bare armour: a hole there, all of its
		# remaining force on what is behind (FabGear). A neutronium plate stops it.
		var through: bool = dense and soak > 0.0 and not FabGear.plated(s, m)
		if through:
			deal = dmg * FabGear.DENSE_HOLE
		elif passed:
			deal = minf(deal, s.max_hp[m] * FabGear.DENSE_ROOM)   # never a whole room at once
		var before: float = s.hp[m]
		var was_ghost: int = s.ghost[m]
		s._hurt(m, deal, a)
		# Dealt: HP lost, or for a broken part the wear toward destroying it.
		var dealt: float = before - s.hp[m] if before > 0.0 else deal
		hits.append([m, dealt, s.hp[m] <= 0.0 and (before > 0.0 or s.ghost[m] != was_ghost), passed])
		if m == first and s.last_ray_lid != Vector3.INF:
			break   # it burst on the shut vault's lid, nothing goes on from there
		if through:
			dmg *= 1.0 - FabGear.DENSE_HOLE   # what the hole took is missing behind it
			passed = true
		else:
			budget -= Defs.ARMOR_PIERCE_COST if soak > 0.0 else 1
			if budget < 0:
				break
			dmg *= Defs.PIERCE_FALLOFF
		# Next part along the line.
		var nxt := -1
		var t := 0.4
		while t < s.radius / CELL + 2.0:
			var q := p + local_dir * t
			t += 0.4
			var c := Vector3i(roundi(q.x), roundi(q.y), roundi(q.z))
			var idx: int = s.cell_owner.get(c, -1)
			if idx >= 0 and not seen.has(idx) and not s.ghost[idx]:
				nxt = idx
				p = q
				break
		m = nxt
	# Splash where the shot stops (soaked by armour too).
	var last: int = hits[-1][0] if hits else first
	var splash: float = w.get("splash", 0.0)
	if splash > 0.0:
		var center: Vector3 = s.cell_pos(last) / CELL
		for j in s.cells.size():
			if seen.has(j) or s.ghost[j]:
				continue
			var d: float = (s.cell_pos(j) / CELL).distance_to(center)
			if d <= splash:
				var raw: float = w.damage * 0.5 * (1.0 - d / (splash + 0.01))
				var soak2: float = Defs.MODULES[s.types[j]].get("soak", 0.0)
				s._hurt(j, maxf(raw - soak2, raw * Defs.MIN_DAMAGE_SHARE), a)
	FieldPost.count_done()
	s._check_destroyed(a)
	return hits
