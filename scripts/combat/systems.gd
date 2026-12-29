class_name ShipSystems
## Weapons and ship systems beyond plain projectiles (workstream D).
##
##   ION / EMP   parts switched OFF for a few seconds (ship.ion_t, synced as
##               ion_bytes). Ion on a shield strips one layer and stalls that
##               arc; EMP on a shield reaches the generator and switches it off.
##   STUN        stunner EMP: crew at stations in the blast lose control.
##   HALBERD     instant beam that sweeps a line of rooms (FTL).
##   BEAM ARRAY  emitters + prisms + aperture in a touching chain (Cosmoteer):
##               click on, burns while powered, heats up, chain explodes.
##   TRACTOR     grab a ship or a small rock; Q pushes, E pulls, click lets go.
##   BOMBS       fire / breach bombs (shield piercing is a knob).
##   HACK        probe sticks to a tile and switches that system off until crew
##               hold R on it (ship.hacks, synced).
##   CHARGES     explosive part: blows up when destroyed or when the pilot holds K.
##   RAMMING     ship-to-ship contact pushes apart and hurts the touching parts;
##               ram spikes deal 3x and take 0.2x.
##   JUMP DRIVE  Space (jump key) at a jump point charges a jump; Shift held = cruise.
##               The galaxy layer answers arena.jump_allowed / jump_fuel_ok /
##               on_jump / cruise_mult when it has them.
##
## Host simulates everything; clients draw from synced ship state and sys_fx.

const Interior := preload("res://scripts/interior/interior.gd")
const Hazards := preload("res://scripts/interior/hazards.gd")

enum Fx { BEAM, EMP_BURST, ION_HIT, HACK_ON, JUMP_OUT, JUMP_IN, BLAST, ROCK_MOVE, LABEL, NOTICE, HOOK_FREE, WARD_POP, CHARGE, RAM, DEFUSED, GROUND, ANTIMATTER }
## Why a hook let go (Fx.HOOK_FREE data[3], arena signal hook_freed).
enum HookFree { LET_GO, SNAPPED, PART_BROKE, LAUNCHER_BROKE, GONE, TORN }


# --- Gunnery (scripts/combat/gunnery.gd), under the names the views use -------

static func gun_dir(s: Node, i: int) -> Vector3:
	return Gunnery.gun_dir(s, i)


static func can_bear(s: Node, i: int, dir: Vector3) -> String:
	return Gunnery.can_bear(s, i, dir)


static func predict_hit(s: Node, i: int, dir: Vector3) -> Dictionary:
	return Gunnery.predict_hit(s, i, dir)


## Energy segments or rounds left in part i, and its capacity (any peer).
static func shots_left(s: Node, i: int) -> Vector2i:
	return Supply.shots_left(s, i)


## "energy", "ammo" or "" for part i (for the bar's icon).
static func supply_kind(s: Node, i: int) -> String:
	return Supply.kind(s.types[i])


# --- State helpers (ship side) ---------------------------------------------------

## Centre of part i in cell units (multi-cell parts count from their middle).
static func _c(s: Node, i: int) -> Vector3:
	return s.cell_pos(i) / s.CELL


## Host: switch part i off for secs (stacks up to Defs.ION_MAX). Shots go through ion_shot.
const OFF_BY := ["ION", "EMP", "QUAKE", "FLARE"]   # what switched a part off (a star's own doing by name: nobody is shooting)
static func ion(s: Node, i: int, secs: float, by := 0) -> void:
	if i < 0 or i >= s.ion_t.size() or s.hp[i] <= 0.0:
		return
	s.ion_t[i] = minf(Defs.ION_MAX, s.ion_t[i] + secs)
	s.ion_emp[i] = by


## Host: a pulser or an EMP hit part i. Nothing while it is off or holds out after
## the last time (Defs.ION_REST).
static func ion_shot(s: Node, i: int, secs: float, by := 0) -> void:
	if i < 0 or i >= s.ion_t.size() or s.hp[i] <= 0.0 or Defs.game_time() < s.ion_free[i]:
		return
	ion(s, i, secs, by)
	s.ion_free[i] = Defs.game_time() + s.ion_t[i] + Defs.ION_REST


## Host: whole seconds part i still holds out, 0 = a shot switches it off.
static func holds_out(s: Node, i: int) -> int:
	return maxi(0, ceili(s.ion_free[i] - Defs.game_time())) if off_secs(s, i) == 0 else 0


## Whole seconds until part i comes back by itself; 0 = not switched off by a
## hit. Every peer. The one source for every OFF on the HUD.
static func off_secs(s: Node, i: int) -> int:
	if s.hp[i] <= 0.0:
		return 0
	return maxi(_ion_secs(s, i), _hack_secs(s, i))


static func _ion_secs(s: Node, i: int) -> int:
	return maxi(0, ceili(s.ion_t[i] - 0.05)) if i < s.ion_t.size() else 0


static func _hack_secs(s: Node, i: int) -> int:
	var most := 0.0
	for k in s.hacks:
		if i in s.hacks[k][5]:
			most = maxf(most, s.hacks[k][6])
	return maxi(0, ceili(most - 0.05))


## A probe sits on it: off now or not, it can be switched off again until
## somebody tears the probe off.
static func probed(s: Node, i: int) -> bool:
	return s.hacks.keys().any(func(k): return i in s.hacks[k][5])


## Where ship s has a probe on an enemy: [enemy, part, seconds it is off, parts it reaches] or [].
static func probe_out(s: Node, arena: Node) -> Array:
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team == s.team or not o.alive:
			continue
		for k in o.hacks:
			if o.hacks[k][4] == s.ship_id:
				return [o, o.hacks[k][3], _hack_secs(o, o.hacks[k][3]), o.hacks[k][5].size()]
	return []


## The state's word: HACKED needs hands (tear the probe off), OFF ends by itself.
static func off_word(s: Node, i: int) -> String:
	return "HACKED" if off_cause(s, i) == "HACK" else "OFF"


## What switched it off, for its own crew: OFF_BY or "HACK", whichever lasts longer.
static func off_cause(s: Node, i: int) -> String:
	if _hack_secs(s, i) > _ion_secs(s, i):
		return "HACK"
	return OFF_BY[s.ion_emp[i]] if i < s.ion_emp.size() else OFF_BY[0]


## A part a hit can switch off (plating has nothing to switch off).
static func can_be_off(s: Node, i: int) -> bool:
	return s.hp[i] > 0.0 and not s.ghost[i] and not Interior.is_structure(s.types[i])


## Seconds until the first shield generator is back, when a hit switched all
## of them off; 0 = at least one runs (or there is none left to switch off).
static func shield_off_secs(s: Node) -> int:
	var first := 0
	for i in s.shield_mods:
		if s.hp[i] <= 0.0:
			continue
		var n := off_secs(s, i)
		if n == 0:
			return 0
		first = n if first == 0 else mini(first, n)
	return first


## Does part i run, as somebody of team `mine` may know it? On an enemy's ship what
## stands still only for want of crew looks as if it ran: else its rooms, its lamps
## and its bar would tell when a player comes aboard or dies (vision, 29 Dec).
static func seen_online(s: Node, i: int, mine: int) -> bool:
	if s.is_online(i):
		return true
	return s.team != mine and s.team >= 0 and s.team != Finds.TEAM and s.wreck < 0.0 and s.alive and not disabled(s, i) and brains_working(s) > 0


static func disabled(s: Node, i: int) -> bool:
	if i < s.ion_t.size() and s.ion_t[i] > 0.0:
		return true
	return mag_dead(s, i) or hacked(s, i)


## Dead in a magnetar's field: no hit did it, and it lasts as long as the ship
## stays in there.
static func mag_dead(s: Node, i: int) -> bool:
	return s.mag_dead and s.hp[i] > 0.0 and MagField.kills(s.types[i])


## Every shield generator that still stands is dead in a field.
static func shield_mag_dead(s: Node) -> bool:
	return s.mag_dead and Array(s.shield_mods).any(func(i): return s.hp[i] > 0.0)


static func hacked(s: Node, i: int) -> bool:
	for k in s.hacks:
		var h: Array = s.hacks[k]
		if h[6] > 0.0 and i in h[5]:
			return true
	return false


## Command parts that can steer right now (alive and not switched off).
static func brains_working(s: Node) -> int:
	var n := 0
	for i in s.types.size():
		if s.types[i] in Defs.BRAINS and s.hp[i] > 0.0 and not disabled(s, i):
			n += 1
	return n


## Seconds until the last stunned person aboard can act again; 0 = nobody is.
static func stun_secs(s: Node) -> int:
	var t := 0.0
	for seat in s.stun:
		t = maxf(t, s.stun[seat])
	return ceili(t - 0.05)


static func stunned(s: Node, seat: String) -> bool:
	return s.stun.get(seat, 0.0) > 0.0


## Cruise multiplies acceleration (and so top speed); the galaxy layer decides
## when cruise is allowed.
static func speed_mult(s: Node, arena: Node) -> float:
	if s.cruise and s.jump_charge <= 0.0 and arena.has_method("cruise_mult"):
		return float(arena.cruise_mult(s))
	# Space itself (galaxy phenomena): cold, dust, slow time near a black hole.
	if arena.has_method("env_thrust_mult"):
		return float(arena.env_thrust_mult(s))
	return 1.0


# --- Host step ---------------------------------------------------------------------

static func step(s: Node, delta: float, arena: Node) -> void:
	if not s.alive:
		if s.tractor_on != "":
			s.tractor_on = ""
		if s.hook_on != "":
			s.hook_on = ""
		return
	var changed := false
	for i in s.ion_t.size():
		if s.ion_t[i] > 0.0:
			s.ion_t[i] = maxf(0.0, s.ion_t[i] - delta)
			if s.ion_t[i] == 0.0:
				changed = true
	for seat in s.stun.keys():
		s.stun[seat] -= delta
		if s.stun[seat] <= 0.0:
			s.stun.erase(seat)
	_step_hacks(s, delta, arena)
	BayDrones.step(arena, s, delta)
	_step_jump(s, delta, arena)
	_step_wind(s, delta, arena)
	Warhead.step(s, delta, arena)
	_step_detonate(s, arena)
	Mines.step_rack(s, arena)
	Cloak.step(s, delta, arena)
	Saws.step(s, delta, arena)
	Grinder.step(s, delta, arena)
	_step_tractor(s, delta, arena)
	_step_held(s)
	_step_hook(s, delta, arena)
	_step_array(s, delta, arena)
	pack_ion(s)
	pack_stun(s)


## Seconds without control per seat, for every peer's screen.
static func pack_stun(s: Node) -> void:
	var b := PackedByteArray()
	if not s.stun.is_empty():
		for seat in s.seats():
			b.append(clampi(ceili(float(s.stun.get(seat, 0.0)) * 10.0), 0, 255))
	if b != s.stun_bytes:
		s.stun_bytes = b


static func unpack_stun(s: Node) -> void:
	var out := {}
	var names: Array = s.seats()
	for k in mini(s.stun_bytes.size(), names.size()):
		if s.stun_bytes[k] > 0:
			out[names[k]] = s.stun_bytes[k] / 10.0
	s.stun = out


## The ship's bomb wards for the ship bar: [ready, working, seconds until the
## next one is back, how far that one is (0..1)]. Every peer.
static func ward_state(s: Node) -> Array:
	var ready := 0
	var n := 0
	var left := INF
	for i in s.types.size():
		if Defs.MODULES[s.types[i]].get("ward", false) and s.hp[i] > 0.0 and s.is_online(i):
			n += 1
			var l := ward_left(s, i)
			ready += int(l <= 0.0)
			if l > 0.0:
				left = minf(left, l)
	if n == 0:
		return [0, 0, 0, 0.0]
	return [ready, n, 0 if left == INF else ceili(left), 1.0 if left == INF else 1.0 - left / Defs.WARD_RECHARGE]


## Seconds until bomb ward i stops a bomb again; 0 = ready. Every peer.
static func ward_left(s: Node, i: int) -> float:
	return clampf(1.0 - s.charges[i], 0.0, 1.0) * Defs.WARD_RECHARGE if i < s.charges.size() else 0.0


static func pack_ion(s: Node) -> void:
	var b := PackedByteArray()
	if s.ion_t.count(0.0) == s.ion_t.size():   # nothing is off: the usual case
		if not s.ion_bytes.is_empty():
			s.ion_bytes = b
		return
	b.resize(s.ion_t.size())
	var any := false
	for i in s.ion_t.size():
		b[i] = clampi(ceili(s.ion_t[i] * 10.0), 0, 255)
		any = any or b[i] > 0
	if not any:
		b = PackedByteArray()
	else:
		# Behind the seconds: two bits a part, its cause (OFF_BY).
		var n: int = b.size()
		b.resize(n + (n + 3) / 4)
		for i in n:
			if b[i] > 0:
				b[n + i / 4] |= s.ion_emp[i] << (i % 4 * 2)
	if b != s.ion_bytes:
		s.ion_bytes = b


# --- Projectile effects ---------------------------------------------------------------

## Teleporting bombs (fire, breach) are stopped by a charged bomb ward (G:
## behemoths can spec against bombs, at a cost in power and budget).
static func ward_blocks(arena: Node, p: Dictionary, s: Node, m: int) -> bool:
	var e: String = Defs.WEAPONS[p.weapon].get("effect", "")
	if not e in ["fire", "breach", "antimatter"]:
		return false
	for i in s.types.size():
		if Defs.MODULES[s.types[i]].get("ward", false) and s.hp[i] > 0.0 and s.is_online(i) and s.cooldown[i] <= 0.0 and s.has_power():
			s.cooldown[i] = Defs.WARD_RECHARGE
			var at: Vector3 = s.global_transform * s.cell_pos(m)
			arena.sys_fx.rpc(Fx.WARD_POP, [at, s.ship_id])
			# Word and sound leave together, for both sides (vision, 23 Dec).
			_label(arena, at, "BOMB STOPPED", p)
			_heard(arena, "ward_clap", s, m, p)
			arena.log_event("bomb_warded", {"ship": s.display_name()})
			return true
	return false


## Should this projectile meet shield arcs at all, and how strong must they be?
static func shield_min_frac(w: Dictionary) -> float:
	var e: String = w.get("effect", "")
	if Defs.BOMBS_PIERCE_SHIELDS and (e == "fire" or e == "breach"):
		return 2.0   # no arc is ever this strong: bombs pass through
	if w.get("pod_like", false):
		return Defs.POD_SHIELD_PASS
	return 0.0


## A projectile hit shield arc `arc` of ship s (after the normal shield damage).
static func on_shield_hit(arena: Node, p: Dictionary, s: Node, arc: int) -> void:
	mark_foe_hit(s, int(p.get("team", -1)))
	var w: Dictionary = Defs.WEAPONS[p.weapon]
	var gen: int = s.shield_mods[arc]
	match w.get("effect", ""):
		"antimatter":
			# Just outside the bubble it met: this step's end lies inside, where no shield is in the way.
			Warhead.arrive(arena, p, (p.get("met", p.pos) as Vector3) - (p.vel as Vector3).normalized() * 0.5)
		"ion":
			# One layer is already stripped by the hit; the arc stalls.
			s._arc_delay[arc] = maxf(s._arc_delay[arc], 0.0) + Defs.ION_TIME
			s._arc_delay[arc] = minf(s._arc_delay[arc], Defs.ION_MAX)
			_label(arena, s.global_transform * s.cell_pos(gen), "ION · SHIELD NOT CHARGING", p)
			_heard(arena, "ion_hit", s, gen, p)
		"emp":
			# Reaches the generator behind the arc (G): it goes dark.
			s.shield_arc_hp[arc] = 0.0
			ion_shot(s, gen, Defs.EMP_TIME, 1)
			_emp_drain(s)
			if w.get("stun", false):
				_stun_near(s, _c(s, gen))
			arena.sys_fx.rpc(Fx.EMP_BURST, [s.ship_id, s.cell_pos(gen), 1.2 * s.CELL, w.get("stun", false)])
			_label(arena, s.global_transform * s.cell_pos(gen), "EMP · SHIELD OFF", p)
			_heard(arena, "stun_hit" if w.get("stun", false) else "emp_hit", s, gen, p)
			arena.log_event("emp", {"ship": s.display_name(), "on": "shield"})


## A projectile hit part m of ship s (after the normal damage and hazards).
## A strange warhead reached the hull: the whole ship turns to strange matter
## and is gone (no wreck to salvage); a strangelet cloud stays where it was.
static func strange_erase(arena: Node, s: Node, at: Vector3, by := 0) -> void:
	if not s.alive:
		return
	s.set_meta("erased", true)
	s.set_meta("last_harm", "a strange warhead")
	arena.log_event("strange_erased", {"ship": s.display_name(), "team": s.team})
	arena.add_strange_cloud(at, int(s.system))
	s._strange_erase.rpc(at, by)
	s._check_destroyed(arena)


static func on_hull_hit(arena: Node, p: Dictionary, s: Node, m: int) -> void:
	Cloak.hull_hit(s, arena)
	mark_foe_hit(s, int(p.get("team", -1)))
	var w: Dictionary = Defs.WEAPONS[p.weapon]
	var at: Vector3 = s.global_transform * s.cell_pos(m)
	match w.get("effect", ""):
		"strange":
			strange_erase(arena, s, at, int(p.get("owner", 0)))
		"antimatter":
			Warhead.arrive(arena, p, at, s.ship_id)
		"ion":
			ion_shot(s, m, Defs.ION_TIME)
			arena.sys_fx.rpc(Fx.ION_HIT, [s.ship_id, s.to_local(at)])
			_label(arena, at, "ION · " + off_words(s, [m]), p)
			_heard(arena, "ion_hit", s, m, p)
		"emp":
			var c := _c(s, m)
			var hit := []
			for j in s.cells.size():
				if s.cell_gap(m, j) <= Defs.EMP_RADIUS:
					ion_shot(s, j, Defs.EMP_TIME, 1)
					hit.append(j)
			_emp_drain(s)
			var dazed: Array = _stun_near(s, c) if w.get("stun", false) else []
			arena.sys_fx.rpc(Fx.EMP_BURST, [s.ship_id, s.to_local(at), Defs.EMP_RADIUS * s.CELL, w.get("stun", false)])
			_label(arena, at, "EMP · " + off_words(s, hit) + ("" if dazed.is_empty() else "\n" + stun_who(dazed)), p)
			_heard(arena, "stun_hit" if w.get("stun", false) else "emp_hit", s, m, p)
			arena.log_event("emp", {"ship": s.display_name(), "on": "hull"})
		"fire":
			var t := _room_of(s, m)
			Hazards._set_fire(s, t, 1.0)
			_label(arena, at, "FIRE", p)
			_heard(arena, "fire_hit", s, m, p)
		"breach":
			var t := _room_of(s, m)
			if not s.breaches.has(t):
				var b: Dictionary = s.breaches.duplicate()
				b[t] = 0.0
				s.breaches = b
			_label(arena, at, "HULL BREACH", p)
			_heard(arena, "breach_hit", s, m, p)
		"hack":
			hack(arena, s, m, p)


## What a special hit sounds like, to the crew it happens to and to the shooter.
static func _heard(arena: Node, snd: String, s: Node, m: int, p: Dictionary) -> void:
	arena.effect_heard.rpc(snd, s.ship_id, s.cell_pos(m), int(p.get("owner", 0)))


static func _room_of(s: Node, m: int) -> Vector3i:
	var t: Vector3i = s.cells[m]
	if not Interior.walkable(s, t):
		t = Interior.nearest_walkable(s, t)
	return t


static func _emp_drain(s: Node) -> void:
	Supply.drain_energy(s, Defs.EMP_DRAIN / 100.0)


## Stunner: everyone in the blast is stunned, at a station or on foot, friend
## or boarder (vision 23 Dec: it hits the person, not the seat, so standing up
## does not free them). s.stun says it per station, for the bot who mans it as
## for a person. Returns whether there was a station in the blast.
static func _stun_near(s: Node, center: Vector3) -> Array:
	_stun_people(s, center)
	var hit := []
	for i in s.cells.size():
		if s.seat_of[i] != "" and _c(s, i).distance_to(center) <= Defs.EMP_RADIUS and not Skill.steady(s, s.seat_of[i]):
			s.stun[s.seat_of[i]] = Defs.STUN_TIME
			if not s.seat_of[i] in hit:
				hit.append(s.seat_of[i])
		if s.types[i] in Defs.BRAINS and _c(s, i).distance_to(center) <= Defs.EMP_RADIUS + 1.0 and not Skill.steady(s, "helm"):
			s.stun["helm"] = Defs.STUN_TIME
			if not "helm" in hit:
				hit.append("helm")
	return hit


## Who is stunned, by name: "CREW STUNNED" stood at seats nobody had stunned
## (QA round 62). PILOT STUNNED, GUNNER 2 STUNNED, 2 STUNNED.
static func stun_who(seats: Array) -> String:
	if seats.size() != 1:
		return "%d STUNNED" % seats.size()
	return "PILOT STUNNED" if seats[0] == "helm" else str(DesignLib.SEAT_NAMES.get(seats[0], "CREW")) + " STUNNED"


static func _stun_people(s: Node, center: Vector3) -> void:
	var arena = s.arena_node if "arena_node" in s else null
	if arena == null or not arena.has_method("stun_person"):
		return
	for peer in arena.crew:
		var c: Dictionary = arena.crew[peer]
		var hit := false
		if c.get("ship", 0) == s.ship_id and str(c.get("seat", "")) != "":
			hit = _seat_in_blast(s, c.seat, center)
		elif c.get("walk", 0) == s.ship_id and arena.avatar_pos.has(peer):
			hit = Vector3(Interior.tile_of(arena.avatar_pos[peer][1])).distance_to(center) <= Defs.EMP_RADIUS
		if hit and not c.get("covered", false):
			arena.stun_person(peer, Defs.STUN_TIME)


static func _seat_in_blast(s: Node, seat: String, center: Vector3) -> bool:
	for i in s.cells.size():
		var d := _c(s, i).distance_to(center)
		if s.seat_of[i] == seat and d <= Defs.EMP_RADIUS or seat == "helm" and s.types[i] in Defs.BRAINS and d <= Defs.EMP_RADIUS + 1.0:
			return true
	return false


## What a hit switched off, for the plate beside the ship: "CANNON M OFF",
## "SYSTEMS OFF", or that only plating was there. How many and how long stands
## in the target window (OffMarks.status).
static func off_words(s: Node, parts: Array) -> String:
	var on := parts.filter(func(i): return can_be_off(s, i) and off_secs(s, i) > 0)
	if on.is_empty():
		var held := parts.filter(func(i): return can_be_off(s, i) and holds_out(s, i) > 0)
		if held.is_empty():
			return "NOTHING THERE TO SWITCH OFF"
		held.sort_custom(func(x, y): return holds_out(s, x) < holds_out(s, y))
		return "%s HOLDS OUT %d s" % [Clarity.part_name(s.types[held[0]]).to_upper(), holds_out(s, held[0])]
	return "SYSTEMS OFF" if on.size() > 1 else Clarity.part_name(s.types[on[0]]).to_upper() + " OFF"


# --- Hacking -------------------------------------------------------------------------
# G (via vision, 15:29): a probe sabotages ONE part by default; better probes
# also reach the parts closest to it, never more than 5. Like FTL it only
# sabotages while switched on: each later click of the launcher pulses it for
# Defs.HACK_ON_TIME, then the launcher recharges. Crew tear it off with R.
# ship.hacks: {attach part: [tile, tear-off progress, age, part, owner ship id, [cluster parts], seconds on]}

## Probe landed on part m. It takes the firing ship's declared tile if that is
## on this ship, else the part it struck. Bare hull points it at the nearest system.
static func hack(arena: Node, s: Node, m: int, p: Dictionary) -> void:
	# The part it was thrown at counts, whatever the thrower aims at by now.
	var owner = arena.ships.get(p.owner)
	var told: int = int(p.get("module", -1)) if p.has("aim_ship") else -1
	var for_us: bool = int(p.get("aim_ship", 0)) == s.ship_id
	if told < 0 and owner and owner.target_id == s.ship_id:
		told = owner.target_module
		for_us = true
	if for_us and told >= 0 and told < s.types.size() and s.hp[told] > 0.0:
		m = told
	if Interior.is_structure(s.types[m]):   # a nose or wedge too: hacking armour does nothing (QA round 37)
		var near := _nearest_systems(s, m, 1)
		if near.is_empty():
			return
		m = near[0]
	var level: int = clampi(int(Defs.WEAPONS[p.weapon].get("hack_parts", 1)), 1, Defs.HACK_MAX_PARTS)
	var cluster := [m]
	if level > 1:
		for j in _nearest_systems(s, m, level):
			if j != m and cluster.size() < level:
				cluster.append(j)
	var h: Dictionary = s.hacks.duplicate()
	var at: Vector3 = s.global_transform * s.cell_pos(m)
	# A second probe on the same part adds nothing (vision 24 Dec): two would
	# hold a cockpit or reactor off for good.
	if probed(s, m):
		_label(arena, at, "ALREADY HACKED", p)
		return
	cluster = cluster.filter(func(j): return not probed(s, j))
	var bites := _hack_bites(s, cluster)
	h[m] = [_room_of(s, m), 0.0, 0.0, m, p.owner, cluster, Defs.HACK_ON_TIME if bites else 0.0, int(bites)]
	s.hacks = h
	arena.sys_fx.rpc(Fx.HACK_ON, [at])
	arena.effect_heard.rpc("probe_land", s.ship_id, s.cell_pos(m), p.owner)
	arena.get_tree().create_timer(1.1).timeout.connect(func():   # it bites as soon as it is through
		if is_instance_valid(s) and s.alive and s.hacks.has(m):
			arena.effect_heard.rpc("probe_pulse", s.ship_id, s.cell_pos(m), p.owner))
	_label(arena, at, "HACKED · %s%s" % [Clarity.part_name(s.types[m]).to_upper(), (" +%d" % (cluster.size() - 1)) if cluster.size() > 1 else ""], p)
	arena.log_event("hack", {"ship": s.display_name(), "system": s.types[m], "parts": cluster.size()})


## Working system parts nearest to part m (m itself first), up to n.
static func _nearest_systems(s: Node, m: int, n: int) -> Array:
	var c := _c(s, m)
	var list := []
	for j in s.types.size():
		if s.hp[j] > 0.0 and not Interior.is_structure(s.types[j]):
			list.append([_c(s, j).distance_squared_to(c), j])
	list.sort_custom(func(a, b): return a[0] < b[0])
	var out := []
	for e in list.slice(0, n):
		out.append(e[1])
	return out


## May these parts go dark now? Notes the time if so: HACK_EVERY from one start
## to the next, also after a probe was torn off and another one landed.
static func _hack_bites(s: Node, parts: Array) -> bool:
	var now := Defs.game_time()
	var rest: Dictionary = s.get_meta("hack_rest", {})
	for i in parts:
		if now < float(rest.get(i, 0.0)):
			return false
	for i in parts:
		rest[i] = now + Defs.HACK_EVERY - 0.1
	s.set_meta("hack_rest", rest)
	return true


enum {NO_PROBE, PULSED, RESTS}

## Launcher click while one of our probes sits on an enemy: switch it on.
## PULSED = the launcher recharges, RESTS = its parts were dark a moment ago:
## the launcher stays loaded.
static func hack_pulse(owner: Node, arena: Node) -> int:
	var said := NO_PROBE
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team == owner.team or not s.alive or s.hacks.is_empty() or not arena.same_space(s, owner):
			continue
		var h: Dictionary = s.hacks.duplicate()
		var any := false
		for k in h:
			if h[k][4] == owner.ship_id:
				if probe_spent(h[k]):
					continue
				if not _hack_bites(s, h[k][5]):
					said = RESTS if said == NO_PROBE else said
					continue
				h[k][6] = Defs.HACK_ON_TIME
				h[k][7] += 1
				any = true
				said = PULSED
				arena.sys_fx.rpc(Fx.HACK_ON, [s.global_transform * s.cell_pos(h[k][3])])
				arena.effect_heard.rpc("probe_pulse", s.ship_id, s.cell_pos(h[k][3]), owner.ship_id)
		if any:
			s.hacks = h
	return said


static func _step_hacks(s: Node, delta: float, arena: Node) -> void:
	if s.hacks.is_empty():
		return
	var h: Dictionary = s.hacks.duplicate()
	var human: bool = arena._has_human(s.ship_id)
	var was_on := {}
	for k in h.keys():
		was_on[k] = h[k][6] > 0.0
		h[k][2] += delta
		h[k][6] = maxf(0.0, h[k][6] - delta)
		var m: int = h[k][3]
		var owner = arena.ships.get(h[k][4])
		if s.hp[m] <= 0.0 or owner == null or not owner.alive or not arena.same_space(s, owner) or (not human and h[k][2] >= Defs.HACK_BOT_CLEAR):
			h.erase(k)
		elif h[k][6] <= 0.0 and probe_spent(h[k]):
			arena.board_heard.rpc("probe_off", s.ship_id, s.cell_pos(m), 0, 0.0)
			_label(arena, s.global_transform * s.cell_pos(m), WORN_OUT, {"owner": owner.ship_id, "team": owner.team, "seat": "helm"})
			arena.log_event("probe_worn_out", {"ship": s.display_name(), "rounds": h[k][7]})
			h.erase(k)
	s.hacks = h


const WORN_OUT := "PROBE WORE OUT"

## A probe does its rounds and drops off, torn off or not (vision 24 Dec).
static func probe_spent(h: Array) -> bool:
	return int(h[7]) >= Defs.HACK_ROUNDS or float(h[2]) >= Defs.HACK_LIFE


## How often the probe on part k can still switch it off. Every peer can ask.
static func probe_rounds_left(s: Node, k: int) -> int:
	return maxi(0, Defs.HACK_ROUNDS - int(s.hacks[k][7])) if s.hacks.has(k) else 0


## Crew holding R inside their own ship: tear off hack probes, vent the beam
## array. Returns true if it did something.
## The probe or hot beam array R works on from here: [kind, key] or [].
static func crew_job(s: Node, local: Vector3) -> Array:
	for k in s.hacks.keys():
		if _near_tile(local, s.hacks[k][0]):
			return ["probe", k]
	if s.array_heat > 0.0 and (s.array_locked or s.array_heat > 30.0):
		for i in s.types.size():
			if Defs.MODULES[s.types[i]].has("array") and s.hp[i] > 0.0 and Interior.in_reach(s, local, i):
				return ["array", i]
	return []


static func crew_work(s: Node, local: Vector3, delta: float) -> bool:
	var j := crew_job(s, local)
	if j.is_empty():
		return false
	if j[0] == "array":
		s.array_heat = maxf(0.0, s.array_heat - Defs.ARRAY_VENT_RATE * delta)
		if s.array_heat <= 0.0:
			s.array_locked = false
		return true
	var k = j[1]
	var h: Dictionary = s.hacks.duplicate()
	h[k][1] += delta / Defs.HACK_TIME
	if h[k][1] >= 1.0:
		if s.arena_node:
			s.arena_node.board_heard.rpc("probe_off", s.ship_id, s.cell_pos(h[k][3]), 0, 0.0)
		var by = Gunnery.arena.ships.get(h[k][4]) if Gunnery.arena else null
		if by != null:
			_label(Gunnery.arena, s.global_transform * s.cell_pos(h[k][3]), "PROBE TORN OFF", {"owner": by.ship_id, "team": by.team, "seat": "helm"})
		h.erase(k)
	s.hacks = h
	return true


## A crew member at `local` (interior metres) can reach tile t on the same deck.
static func _near_tile(local: Vector3, t: Vector3i) -> bool:
	if Interior.tile_of(local).y != t.y:
		return false
	var c := Interior.tile_center(t)
	return Vector2(c.x - local.x, c.z - local.z).length() <= Interior.REACH + Interior.TILE * 0.5


## What R does here, for the HUD.
static func work_label(s: Node, local: Vector3) -> String:
	for k in s.hacks.keys():
		if _near_tile(local, s.hacks[k][0]):
			return Keybinds.fmt("Hold {fix}: TEAR OFF THE HACKING PROBE on the %s %d %%") % [Clarity.part_name(s.types[s.hacks[k][3]]).to_upper(), roundi(s.hacks[k][1] * 100)]
	if s.array_heat > 30.0 or s.array_locked:
		for i in s.types.size():
			if Defs.MODULES[s.types[i]].has("array") and s.hp[i] > 0.0 and Interior.in_reach(s, local, i):
				return Keybinds.fmt("Hold {fix}: COOL THE BEAM ARRAY (heat %d %%)") % roundi(s.array_heat)
	return ""


## The same job while R is held: [words, 0..1 done], [] = none here.
static func work_now(s: Node, local: Vector3) -> Array:
	var what := work_label(s, local)
	if what.contains("PROBE"):
		for k in s.hacks.keys():
			if _near_tile(local, s.hacks[k][0]):
				return ["TEARING OFF THE PROBE", float(s.hacks[k][1])]
	if what.contains("BEAM ARRAY"):
		return ["COOLING THE BEAM ARRAY", 1.0 - clampf(s.array_heat / 100.0, 0.0, 1.0)]
	return []


# --- Special weapons (fired from combat_ship.simulate) ------------------------------

## Beam, array and tractor fire here instead of spawning a projectile.
## Returns true if the shot happened (charge is spent).
static func fire_special(s: Node, i: int, dir: Vector3, arena: Node) -> bool:
	var w: Dictionary = Defs.WEAPONS[Defs.MODULES[s.types[i]].weapon]
	match w.get("kind", ""):
		"beam":
			_fire_halberd(s, i, dir, w, arena)
			return true
		"array":
			if s.array_locked:
				_label_to_crew(arena, s, "BEAM ARRAY OVERHEATED: hold {fix} at the array to cool it")   # each screen puts in its own key
				return false
			s.array_on = not s.array_on
			s.array_mod = i
			return true
		"tractor":
			if s.tractor_on != "":
				if not arena._has_human(s.ship_id):
					return false   # bots keep their grip
				s.tractor_on = ""
				return true
			return _tractor_grab(s, i, dir, w, arena)
	return false


## Ray from `from` along dir: the first enemy-or-any ship (not s) it meets
## within range, with the entry point. [ship, point] or [].
static func _first_ship_on_ray(s: Node, from: Vector3, dir: Vector3, length: float, arena: Node) -> Array:
	var best = null
	var best_t := INF
	var best_p := Vector3.ZERO
	for id in arena.ships:
		var o = arena.ships[id]
		if o == s or not o.alive or not arena.same_space(s, o):
			continue
		var to: Vector3 = o.global_position - from
		var t: float = to.dot(dir)
		if t < 0.0 or t > length + o.radius:
			continue
		var closest: Vector3 = from + dir * t
		if closest.distance_to(o.global_position) <= o.shield_radius() and t < best_t:
			best = o
			best_t = t
			best_p = closest
	return [best, best_p] if best else []


## Host: Halberds on their way from the trigger to the cut. It goes where the
## gun points at the end; a gun that is hit, off, stunned or can no longer bear
## stops and keeps its charge.
static func _step_wind(s: Node, delta: float, arena: Node) -> void:
	var now := []
	for i: int in s._wind_t.keys():
		var seat := ControlLinks.gun_seat(s, i, s.control_guns)
		var w: Dictionary = Defs.WEAPONS.halberd
		var dir: Vector3 = Gunnery.fire_dir(s, i, s._aim_for(seat).normalized())
		dir = s._assist(dir, s.global_transform * s.cell_pos(i), w, Defs.HELM_AIM_ASSIST if seat == "helm" else Defs.AIM_ASSIST, arena, "", s.person_aims(seat, arena), Gunnery.by_nose(s, i))
		if not s.alive or s.hp[i] <= 0.0 or not s.is_online(i) or not s.has_power() or disabled(s, i) or stunned(s, seat) or Gunnery.can_bear(s, i, dir) != "":
			s._wind_t.erase(i)
			continue
		s._wind_t[i] -= delta
		if s._wind_t[i] <= 0.0:
			s._wind_t.erase(i)
			if Supply.can_fire(s, i) and fire_special(s, i, dir, arena):
				s.cooldown[i] = w.charge
				Supply.use(s, i)
			continue
		if now.is_empty() or s._wind_t[i] < now[0]:
			var plan := halberd_plan(s, i, dir, arena)
			var t = plan.ship
			now = [snappedf(s._wind_t[i], 0.05), plan.muzzle, plan.a, plan.b, t.ship_id if t else 0, i]
	if now != s.wind:
		s.wind = now


const HALBERD_STEPS := 14     # rays across the sweep


## The blade over ship t, step by step: where it meets the hull (null = nowhere),
## the part there, the shield in the way of this very step and its layers. The
## cut, the mark shown before it (WindLine) and the HUD's promise all ask here,
## so nothing is cut where no mark lay, and each part of the stroke meets the
## shield by itself (vision 23 Dec).
static func halberd_steps(t: Node, muzzle: Vector3, a: Vector3, b: Vector3) -> Array:
	var out := []
	var dir := ((a + b) * 0.5 - muzzle).normalized()
	for k in HALBERD_STEPS + 1:
		var p := a.lerp(b, float(k) / HALBERD_STEPS)
		var from: Vector3 = p - dir * (t.radius + 2.0)
		var to: Vector3 = p + dir * (t.radius + 2.0)
		var met = t.hull_entry(from, to)
		var e := {"hull": met, "part": t.raycast_module(from, to) if met != null else -1, "arc": -1, "skin": null, "layers": 0}
		var sb: Array = t.shield_blocks(muzzle, met if met != null else p + (p - muzzle).normalized() * t.radius)
		if not sb.is_empty():
			e.arc = sb[0].arc
			e.skin = sb[0].point
			e.layers = ceili(t.shield_arc_hp[e.arc] / Defs.SHIELD_LAYER - 0.001)
		out.append(e)
	return out


## Where a Halberd shot from gun i along dir would cut, and how many shield
## layers stand in the way. The shot and the HUD's promise before it are the
## same numbers. ship = null: it meets nobody.
static func halberd_plan(s: Node, i: int, dir: Vector3, arena: Node) -> Dictionary:
	var w: Dictionary = Defs.WEAPONS.halberd
	var muzzle: Vector3 = s.global_transform * s.cell_pos(i) + dir * 1.2 * s.CELL
	var hit := _first_ship_on_ray(s, muzzle, dir, w.range, arena)
	var aim_point: Vector3 = muzzle + dir * w.range
	var t = null
	if not hit.is_empty():
		t = hit[0]
		aim_point = t.global_position + dir * 0.0
		# Aim at the point on the target nearest the shot line.
		aim_point = muzzle + dir * dir.dot(t.global_position - muzzle)
	var side: Vector3 = dir.cross(Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT).normalized()
	var a: Vector3 = aim_point - side * Defs.HALBERD_SWEEP * 0.5
	var b: Vector3 = aim_point + side * Defs.HALBERD_SWEEP * 0.5
	var steps := halberd_steps(t, muzzle, a, b) if t and (t.team != s.team or Gunnery.friendly_fire()) else []
	return {"ship": t, "muzzle": muzzle, "a": a, "b": b, "steps": steps, "layers": halberd_layers(steps)}


## The whole stroke over the steps that meet hull: 0 no shield in the way,
## 1 halved, 2 stopped, 3 a part of it stopped, 4 a part of it halved.
static func halberd_layers(steps: Array) -> int:
	var kinds := {}
	for e: Dictionary in steps:
		if e.part >= 0:
			kinds[mini(e.layers, 2)] = true
	return 0 if kinds.is_empty() else (kinds.keys()[0] if kinds.size() == 1 else (3 if kinds.has(2) else 4))


## What the shield in the way does to a Halberd, "" = nothing.
static func halberd_word(layers: int) -> String:
	return ["", "SHIELD HALVES IT", "SHIELD STOPS IT", "SHIELD STOPS A PART", "SHIELD HALVES A PART"][clampi(layers, 0, 4)]


## Returns what every screen is told to draw (tests compare it with the damage).
static func _fire_halberd(s: Node, i: int, dir: Vector3, w: Dictionary, arena: Node) -> Array:
	var plan := halberd_plan(s, i, dir, arena)
	var t = plan.ship
	var muzzle: Vector3 = plan.muzzle
	var a: Vector3 = plan.a
	var b: Vector3 = plan.b
	var blocked := false
	# What the screens draw (CutBeams.halberd): where the blade met the shield
	# and the plating, step by step in the target's space, and the part there.
	var hull := PackedVector3Array()
	var skin := PackedVector3Array()
	var parts := PackedInt32Array()
	if t and (t.team != s.team or Gunnery.friendly_fire()):
		var steps: Array = plan.steps
		var arcs := {}   # arc -> where the blade first met it
		for e: Dictionary in steps:
			if e.arc >= 0 and not arcs.has(e.arc):
				arcs[e.arc] = e.skin
		if not arcs.is_empty():
			for e: Dictionary in steps:
				skin.append(t.to_local(e.skin) if e.skin != null else Vector3.INF)
			var said: String = ["", "HALVED", "STOPPED", "PARTLY STOPPED", "PARTLY HALVED"][plan.layers]
			if said != "":
				_label(arena, arcs.values()[arcs.size() / 2], "HALBERD · %s BY THE SHIELD" % said, {"owner": s.ship_id, "team": s.team, "seat": s.seat_of[i]})
			for arc: int in arcs:
				var had: float = t.shield_arc_hp[arc]
				t.damage_shield(Defs.SHIELD_LAYER, arc)
				arena._impact.rpc(arcs[arc], arena.IMPACT_SHIELD, s.ship_id, s.team, s.seat_of[i], t.ship_id, -1,
					minf(Defs.SHIELD_LAYER, had), t.shield_arc_hp[arc] <= 0.0, "halberd")
			mark_foe_hit(t, s.team)
		blocked = plan.layers == 2
		if not blocked:
			var done := {}
			var share := {}   # part -> what the shield leaves of the blow there
			for k in steps.size():
				var e: Dictionary = steps[k]
				var through: bool = e.part >= 0 and e.layers < 2
				hull.append(t.to_local(e.hull) if through else Vector3.INF)
				parts.append(e.part if through else -1)
				if through:
					if not done.has(e.part):
						done[e.part] = float(k) / HALBERD_STEPS
					share[e.part] = maxf(share.get(e.part, 0.0), Defs.HALBERD_ONE_LAYER_MULT if e.layers == 1 else 1.0)
			for m in done:
				var before: float = t.hp[m]
				t.damage_module(m, minf(w.damage, t.max_hp[m] * Defs.HALBERD_CUT) * share[m], 0.0, arena)
				Cloak.hull_hit(t, arena)
				mark_foe_hit(t, s.team)
				Hazards.on_hit(t, m, "halberd")
				# The damage is done at once; the burst shows when the blade gets there.
				_halberd_burst(arena, t, m, done[m] * Defs.HALBERD_SWEEP_TIME, [s.ship_id, s.team, s.seat_of[i],
					t.ship_id, m, before - t.hp[m], t.hp[m] <= 0.0])
			arena._tell_shooters(s.ship_id, t.ship_id, 0)
			if t.alive and t.team != s.team:
				Skill.hit(arena, s.ship_id, s.seat_of[i])
			arena.log_event("hit", {"weapon": "halberd", "on": "%d parts" % done.size(), "ship": t.display_name()})
	if t == null or (t.team == s.team and not Gunnery.friendly_fire()):
		arena.log_event("halberd_miss", {"ship": s.display_name()})
	elif blocked:
		arena.log_event("halberd_blocked", {"ship": s.display_name(), "on": t.display_name()})
	var fx := [s.ship_id, i, a, b, Defs.HALBERD_SWEEP_TIME, t.ship_id if t else -1, hull, skin, parts, blocked]
	arena.sys_fx.rpc(Fx.BEAM, fx)
	return fx


static func _halberd_burst(arena: Node, t: Node, m: int, wait: float, d: Array) -> void:
	if wait > 0.02:
		await arena.get_tree().create_timer(wait).timeout
	if is_instance_valid(arena) and is_instance_valid(t):
		arena._impact.rpc(t.global_transform * t.cell_pos(m), arena.IMPACT_HULL, d[0], d[1], d[2], d[3], d[4], d[5], d[6], "halberd")


# --- Beam array ------------------------------------------------------------------------

## The emitters, prisms and apertures touching aperture i (6-neighbour chain).
static func array_chain(s: Node, i: int) -> Array:
	var out := [i]
	var seen := {i: true}
	var q := [i]
	while not q.is_empty():
		var k: int = q.pop_back()
		for c in s.cells_of(k):
			for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
				var j: int = s.cell_owner.get(c + d, -1)
				if j < 0 or seen.has(j):
					continue
				if Defs.MODULES[s.types[j]].has("array") and s.types[j] != "aperture":
					seen[j] = true
					out.append(j)
					q.append(j)
	return out


## [emitters, prisms] working in the chain of aperture i.
static func array_power(s: Node, i: int) -> Vector2i:
	var e := 0
	var p := 0
	for j in array_chain(s, i):
		if s.hp[j] <= 0.0 or disabled(s, j) or not s.is_online(j):
			continue
		if s.types[j] == "emitter":
			e += 1
		elif s.types[j] == "prism":
			p += 1
	return Vector2i(e, mini(p, e))


## Seconds of burning left in array i before it shuts itself down.
static func array_secs(s: Node, i: int) -> float:
	var ep := array_power(s, i)
	return BeamArray.secs(ep.x, ep.y, s.array_heat)


static func array_dps(s: Node, i: int) -> float:
	var ep := array_power(s, i)
	return BeamArray.dps(ep.x, ep.y)


static func _step_array(s: Node, delta: float, arena: Node) -> void:
	var i: int = s.array_mod
	if not s.array_on or i < 0 or i >= s.types.size():
		if s.array_locked and s.count_alive("aperture") > 0 and not arena._has_human(s.ship_id):
			# Nobody aboard can hold R: the bot crew vents it, slowly.
			s.array_heat = maxf(0.0, s.array_heat - Defs.ARRAY_BOT_VENT * delta)
			s.array_locked = s.array_heat > 0.0
		elif s.array_heat > 0.0 and not s.array_locked:
			s.array_heat = maxf(0.0, s.array_heat - Defs.ARRAY_COOL * delta)
		if s.array_on:
			s.array_on = false
		return
	var ep := array_power(s, i)
	if s.hp[i] <= 0.0 or not s.is_online(i) or ep.x == 0 or s.fuel <= 0.0 or not s.has_power():
		s.array_on = false
		return
	# While it burns the trigger shows "busy", so autofire and bots never
	# click it off; a player's own click does (combat_ship.simulate).
	s.cooldown[i] = maxf(s.cooldown[i], Defs.WEAPONS.array.charge)
	var seat: String = s.seat_of[i]
	if stunned(s, seat):
		return
	var dir: Vector3 = -s.global_basis.z if seat == "helm" else s._aim_for(seat).normalized()
	var w: Dictionary = Defs.WEAPONS.array
	var muzzle: Vector3 = s.global_transform * s.cell_pos(i) + dir * 1.2 * s.CELL
	dir = s._assist(dir, muzzle, {"speed": w.speed}, Defs.AIM_ASSIST, arena, "", s.person_aims(seat, arena))
	var dps := BeamArray.dps(ep.x, ep.y)
	s.fuel = maxf(0.0, s.fuel - Defs.ARRAY_FUEL_PER_EMITTER * ep.x * delta)
	s.array_heat = minf(100.0, s.array_heat + BeamArray.heat(ep.x, ep.y) * delta)
	if s.array_heat >= 100.0:
		s.array_locked = true
		s.array_on = false
		_label_to_crew(arena, s, "BEAM ARRAY OVERHEATED: hold {fix} at the array to cool it")   # each screen puts in its own key
	var end: Vector3 = muzzle + dir * w.range
	var hit := _first_ship_on_ray(s, muzzle, dir, w.range, arena)
	for rki in arena.rocks.size():
		if not rock_in_system(arena, rki, s):
			continue
		var rk: Array = arena.rocks[rki]
		var c := Geometry3D.get_closest_point_to_segment(rk[0], muzzle, end)
		if c.distance_to(rk[0]) <= rk[1] and (hit.is_empty() or muzzle.distance_to(c) < muzzle.distance_to(hit[1])):
			hit = []
			end = c
	if not hit.is_empty():
		var t = hit[0]
		end = hit[1]
		if t.team != s.team or Gunnery.friendly_fire():
			mark_foe_hit(t, s.team)
			# From the side it comes from: hit[1] lies in the ship's middle.
			var near: Vector3 = hit[1] - dir * minf(t.radius + 2.0, muzzle.distance_to(hit[1]))
			var bsb: Array = t.shield_blocks(muzzle, hit[1] + dir * (t.radius * 2.0 + 2.0))
			var arc: int = bsb[0].arc if not bsb.is_empty() else -1
			if arc >= 0 and t.raycast_module(near, bsb[0].point) < 0:
				end = bsb[0].point
				t.damage_shield(dps * w.dmg_vs_shield * delta, arc)
			else:
				var m: int = t.raycast_module(near, hit[1] + dir * (t.radius * 2.0 + 2.0))
				if m >= 0:
					end = t.hull_entry(near, hit[1] + dir * (t.radius * 2.0 + 2.0))   # on the plating, not in the part's middle
					t.damage_module(m, dps * delta, 0.0, arena)
					if randf() < 0.05 * delta:
						Hazards.on_hit(t, m, "laser")
				else:
					end = muzzle + dir * w.range   # past the ship, through a gap: nothing stops it
	s.array_end = end


## A piece of the array is gone. A dead aperture, or any piece while it is hot,
## blows the whole chain; otherwise the beam only gets weaker (vision 23 Dec:
## heat is the risk, and both sides can see it).
static func array_piece_lost(s: Node, i: int, arena: Node) -> void:
	if s.types[i] == "aperture" or s.array_heat > Defs.ARRAY_HOT:
		array_explode(s, i, arena)


## The aperture died, or the array was hit while hot: the whole
## array blows (Cosmoteer).
static func array_explode(s: Node, i: int, arena: Node) -> void:
	var chain: Array = []
	if s.types[i] == "aperture":
		chain = array_chain(s, i)
	else:
		for j in s.types.size():
			if s.types[j] == "aperture" and i in array_chain(s, j):
				chain = array_chain(s, j)
				break
	if chain.is_empty():
		return
	if s.array_mod in chain:
		s.array_on = false
	_label_to_crew(arena, s, ARRAY_BLEW + ("it was hit while hot" if s.array_heat > Defs.ARRAY_HOT else "its Beam muzzle was shot"))
	arena.sys_fx.rpc(Fx.BLAST, [s.global_transform * s.cell_pos(i), 2.0 * s.CELL])
	arena.board_heard.rpc("array_burst", s.ship_id, s.cell_pos(i), 0, 0.0)
	arena.log_event("array_exploded", {"ship": s.display_name(), "parts": chain.size()})
	for j in chain:
		if s.hp[j] > 0.0:
			s.set_module_hp.rpc(j, 0.0)
	for j in chain:
		var c := _c(s, j)
		for k in s.cells.size():
			if s.hp[k] > 0.0 and not k in chain and _c(s, k).distance_to(c) <= 1.5:
				s._hurt(k, Defs.ARRAY_BLAST_DAMAGE, arena)


## Whether rock k is in ship s's system (system-local coordinates: every
## system sits at the origin, so a rock of another system shares positions).
static func rock_in_system(arena: Node, k: int, s: Node) -> bool:
	if arena.get("galaxy") == null or k >= arena.rock_info.size():
		return true
	return int(arena.rock_info[k].get("system", -1)) in [-1, int(s.system)]


# --- Tractor beam -----------------------------------------------------------------------

static func _traps(arena: Node) -> Traps:
	var g = arena.get("galaxy")
	return g.phenomena.traps if g and g.phenomena else null


static func _tractor_grab(s: Node, i: int, dir: Vector3, w: Dictionary, arena: Node) -> bool:
	if s.has_meta("let_go") and not arena._has_human(s.ship_id):
		return false   # bots on the way with a Core, or to one (match_rules)
	var muzzle: Vector3 = s.global_transform * s.cell_pos(i)
	var hit := _first_ship_on_ray(s, muzzle, dir, w.range, arena)
	var best := ""
	var best_d := INF
	s.tractor_time = Defs.TRACTOR_HOLD
	if not hit.is_empty():
		best = "ship:%d" % hit[0].ship_id
		best_d = muzzle.distance_to(hit[1])
	# A small rock in the beam's way (forgiving 8 m beam).
	for k in arena.rocks.size():
		var rk: Array = arena.rocks[k]
		if rk[1] > Defs.TRACTOR_ROCK_MAX or rk[1] <= arena.ROCK_GONE or not rock_in_system(arena, k, s):
			continue
		var t: float = (rk[0] - muzzle).dot(dir)
		if t < 0.0 or t > w.range:
			continue
		var off: float = (muzzle + dir * t).distance_to(rk[0])
		if off <= rk[1] + 8.0 and t < best_d:
			best_d = t
			best = "rock:%d" % k
	# An antimatter trap (vision 23 Dec): towed like a rock, but never tires the beam.
	var traps := _traps(arena)
	if traps:
		var t := traps.on_ray(muzzle, dir, w.range, int(s.system))
		if not t.is_empty() and float(t[1]) < best_d:
			best = "trap:" + str(t[0])
	if best == "":
		# Fall back to the declared target if it is in range.
		var tgt = arena.ships.get(s.target_id)
		if tgt and tgt.alive and arena.same_space(s, tgt) and tgt.global_position.distance_to(muzzle) <= w.range:
			best = "ship:%d" % tgt.ship_id
	if best.begins_with("ship:"):
		var o: Node = arena.ships[int(best.get_slice(":", 1))]
		var wait := beam_refused(s, o)
		if wait > 0.0:
			_label_to_seat(arena, s, ControlLinks.gun_seat(s, i, s.control_guns), "TRACTOR: just held, cannot catch it for %d s" % ceili(wait))
			return false
		if _hold_counts(s, o, arena):
			if Defs.game_time() - o.beam_last > Defs.TRACTOR_REST:
				o.beam_held = 0.0   # long left alone: a new hold is a whole one
			s.tractor_time = Defs.TRACTOR_CATCH - o.beam_held
	if best == "":
		# Only to the person who pressed: a bot's failed try, over and over,
		# kept this line on the pilot's screen (QA r18b, 40 s).
		_press_empty(arena, _label_to_seat(arena, s, ControlLinks.gun_seat(s, i, s.control_guns), "TRACTOR: nothing in reach (%d m)" % int(w.range)))
		return false
	s.tractor_on = best
	s.tractor_mod = i
	arena.log_event("tractor", {"ship": s.display_name(), "grab": best})
	return true


## World position and mass of what the tractor holds, or [] if it is gone.
static func _tractor_end(s: Node, arena: Node) -> Array:
	if s.tractor_on.begins_with("trap:"):
		var traps := _traps(arena)
		var key: String = s.tractor_on.trim_prefix("trap:")
		return [traps.world(key), Traps.TOW_MASS, null] if traps and traps.there(key) and int(key.split(":")[0]) == int(s.system) else []
	var parts: PackedStringArray = s.tractor_on.split(":")
	if parts.size() != 2:
		return []
	var k := int(parts[1])
	if parts[0] == "ship":
		var o = arena.ships.get(k)
		if o == null or not o.alive or not arena.same_space(s, o):
			return []
		return [o.global_position, float(o.types.size()), o]
	if parts[0] == "rock" and k < arena.rocks.size():
		var r: float = arena.rocks[k][1]
		return [arena.rocks[k][0], r * r * 0.5, null]
	return []


static func tractor_end_pos(s: Node, arena: Node) -> Variant:
	var e := _tractor_end(s, arena)
	return e[0] if not e.is_empty() else null


static func _step_tractor(s: Node, delta: float, arena: Node) -> void:
	if s.tractor_on == "":
		return
	var i: int = s.tractor_mod
	var end := _tractor_end(s, arena)
	var trap: String = s.tractor_on.trim_prefix("trap:") if s.tractor_on.begins_with("trap:") else ""
	if trap == "":
		s.tractor_time -= delta
	# A boosting target strains the beam: it lets go sooner (never refused).
	if not end.is_empty() and end[2] != null:
		s.tractor_time -= delta * maxf(0.0, boost_pull(end[2]) / hold_force(s) - 1.0) * Defs.TRACTOR_STRAIN
	var held: Node = end[2] if not end.is_empty() else null
	if held and _hold_counts(s, held, arena):
		# One clock for all beams on it, kept by the held ship: neither letting go
		# and catching it again nor a second frigate makes the hold longer.
		if held.beam_rest > 0.0:
			s.tractor_on = ""
			return
		s.tractor_time = minf(s.tractor_time, Defs.TRACTOR_CATCH - held.beam_held)   # somebody came aboard a ship in tow
		held.beam_held = maxf(held.beam_held, Defs.TRACTOR_CATCH - s.tractor_time)
		held.beam_last = Defs.game_time()
		held.hold_left = snappedf(maxf(0.1, Defs.TRACTOR_CATCH - held.beam_held), 0.1)
		if s.tractor_time <= 0.0:
			held.beam_held = 0.0
			held.beam_rest = Defs.TRACTOR_REST
			held.beam_free = Defs.game_time() + Defs.TRACTOR_REST
			arena.log_event("tractor_rest", {"ship": held.display_name()})
	var w: Dictionary = Defs.WEAPONS.tractor
	if end.is_empty() or i < 0 or s.hp[i] <= 0.0 or not s.is_online(i) or s.tractor_time <= 0.0 \
			or s.global_position.distance_to(end[0]) > w.range * 1.25 + (60.0 if trap != "" else 0.0) or not s.has_power():
		s.tractor_on = ""
		return
	var seat: String = s.seat_of[i]
	var mode := -1.0   # pull by default
	var inp: Dictionary = s.inputs.get(seat, {})
	if seat != "helm" and not stunned(s, seat):
		mode = float(inp.get("tractor", -1.0))
	s.tractor_push = mode > 0.0
	var to: Vector3 = end[0] - s.global_position
	var dist := to.length()
	if dist < 0.01:
		return
	var n := to / dist
	var other = end[2]
	var m_self := float(s.types.size())
	var m_other: float = end[1]
	var total := m_self + m_other
	# Hold: match velocities so the target cannot slip away.
	if other:
		var rel: Vector3 = other.velocity - s.velocity
		var k := clampf(1.5 * delta, 0.0, 1.0)
		other.velocity -= rel * k * (m_self / total)
		s.velocity += rel * k * (m_other / total)
	var min_gap: float = s.radius + (other.radius if other else 0.0) + 4.0
	if trap != "":
		min_gap = s.radius + float(_traps(arena).feature(trap).radius) + 25.0
	if mode < 0.0 and dist <= min_gap:
		mode = 0.0
	var a := Defs.TRACTOR_ACCEL * mode * delta   # mode -1 pull, +1 push
	if other:
		other.velocity += n * a * (m_self / total) * 2.0
		s.velocity -= n * a * (m_other / total) * 2.0
	elif trap != "":
		# It rides along; only the pull or push changes the gap.
		var gap: float = clampf((dist - min_gap) * 0.5, -40.0, maxf(40.0, s.velocity.length() * 0.25)) if mode <= 0.0 else -40.0
		_traps(arena).tow(trap, s.velocity - n * gap)
	else:
		# Rocks: the ship is far heavier than a pebble; it moves the rock.
		var k2: int = int(s.tractor_on.split(":")[1])
		var rv: Vector3 = s.get_meta("rock_vel", Vector3.ZERO)
		rv = rv.lerp(s.velocity, clampf(1.5 * delta, 0.0, 1.0)) + n * Defs.TRACTOR_ACCEL * mode * delta * 2.0
		s.set_meta("rock_vel", rv)
		arena.rocks[k2][0] += rv * delta
		var clock: float = s.get_meta("rock_sync", 0.0) - delta
		if clock <= 0.0:
			clock = 0.1
			arena.sys_fx.rpc(Fx.ROCK_MOVE, [k2, arena.rocks[k2][0]])
		s.set_meta("rock_sync", clock)


## Whether this hold runs on the held ship's clock: an enemy's beam on a ship with
## somebody aboard. A friend's tow and an empty ship to be taken home do not count.
static func _hold_counts(s: Node, o: Node, arena: Node) -> bool:
	return o.team != s.team and (arena.crew_aboard_of(o) > 0 or not arena.drone_seats(o).is_empty())


## Host: the held ship's two clocks for every screen (hold_left, beam_rest).
static func _step_held(s: Node) -> void:
	if s.hold_left > 0.0 and Defs.game_time() - s.beam_last > 0.1:
		s.hold_left = 0.0
	if s.beam_rest > 0.0:
		s.beam_rest = maxf(0.0, ceilf((s.beam_free - Defs.game_time()) * 10.0) / 10.0)


## Seconds in which ship s's tractor cannot catch o, because o sat out a whole hold; 0: it can.
static func beam_refused(s: Node, o: Node) -> float:
	return o.beam_rest if o != null and o.team != s.team else 0.0


# --- Grapple hook ------------------------------------------------------------------------
# G 2026-12-10: hooks and tractor beams are the answer to a fleeing ship.
# A harpoon flies like a shell; where it bites a tile, a line holds the two
# ships at most hook_len apart. Readable rules: you see the line; it lets go
# when the bitten tile or the launcher breaks, when the shooter lets go, or
# when it is stretched past HOOK_SNAP (a much stronger ship tears free).

static func hook_latch(s: Node, seat: String, o: Node, k: int, arena: Node) -> void:
	if s.hook_on != "" or not s.alive or not o.alive or o == s or o.hp[k] <= 0.0 or (s.has_meta("let_go") and not arena._has_human(s.ship_id)):
		return   # a broken tile gives the harpoon nothing to bite
	var best := -1
	for i in s.types.size():
		if s.types[i] == "hook" and s.hp[i] > 0.0 and (seat == "" or s.seat_of[i] == seat):
			best = i
			break
	if best < 0:
		return
	s.hook_on = "ship:%d:%d" % [o.ship_id, k]
	s.hook_mod = best
	var a: Vector3 = s.global_transform * s.cell_pos(best)
	var b: Vector3 = hook_bite_point(o, k, a)
	s.hook_len = maxf(a.distance_to(b), Defs.HOOK_MIN_LEN)
	arena.log_event("hook", {"ship": s.display_name(), "on": o.display_name(), "part": o.types[k], "len": int(s.hook_len)})
	# The held ship's crew reads it at the bite or on the chip, not here as well.
	_label_to_crew(arena, s, "HOOK BIT: %s holds on a %d m line. Reel in or let go" % [Sides.named(o, o.display_name()), int(s.hook_len)])


static func hook_release(s: Node, arena: Node, why: String) -> void:
	if s.hook_on == "":
		return
	arena.log_event("hook_free", {"ship": s.display_name(), "why": why})
	var ends := hook_ends(s, arena)
	if not ends.is_empty():
		var code: int = {"let go": HookFree.LET_GO, "the line snapped": HookFree.SNAPPED, "torn free": HookFree.TORN, "the hooked part broke": HookFree.PART_BROKE,
			"the hook launcher broke": HookFree.LAUNCHER_BROKE}.get(why, HookFree.GONE)
		arena.sys_fx.rpc(Fx.HOOK_FREE, [s.ship_id, ends[0], ends[1], code])
	var o = hook_target(s, arena)
	if Grinder.hooked(s) != 0 and why in ["they cut the line", "the line snapped"]:
		_label_to_crew(arena, s, "YOUR HOOK IS OFF: " + why)
	s.hook_on = ""
	s.hook_mod = -1
	s.hook_strain = 0.0
	if why == "torn free" and o:
		Saws.thrown_off(s, o, arena)
	if o and why != "let go":
		_label_to_crew(arena, o, "THEIR HOOK IS OFF: " + why)


## The ship our hook holds, or null.
static func hook_target(s: Node, arena: Node):
	var parts: PackedStringArray = s.hook_on.split(":")
	if parts.size() != 3:
		return null
	var o = arena.ships.get(int(parts[1]))
	return o if o and o.alive and arena.same_space(s, o) else null


static func hook_part(s: Node) -> int:
	var parts: PackedStringArray = s.hook_on.split(":")
	return int(parts[2]) if parts.size() == 3 else -1


## World ends of our hook line [launcher, bite] or [] (every peer).
static func hook_ends(s: Node, arena: Node) -> Array:
	if s.hook_on == "" or s.hook_mod < 0 or s.hook_mod >= s.cells.size():
		return []
	var a: Vector3 = s.global_transform * s.cell_pos(s.hook_mod)
	if Grinder.hooked(s) != 0:
		var man = Grinder.man_at(s, arena)
		return [] if man == null else [a, man]
	var o = hook_target(s, arena)
	var k := hook_part(s)
	if o == null or k < 0 or k >= o.cells.size():
		return []
	return [a, hook_bite_point(o, k, a)]


## Where a line from world point a bites part k of ship o: the face of the
## part's box that looks toward a (not its centre, which sits inside the hull).
static func hook_bite_point(o: Node, k: int, a: Vector3) -> Vector3:
	var c: Vector3 = o.cell_pos(k)
	var h: Vector3 = Vector3(o.sizes[k]) * Unit.CELL * 0.5
	var la: Vector3 = o.global_transform.affine_inverse() * a
	var dir := c - la
	var t_in := 0.0
	for ax in 3:
		if absf(dir[ax]) < 0.0001:
			continue
		var t0: float = (c[ax] - h[ax] - la[ax]) / dir[ax]
		var t1: float = (c[ax] + h[ax] - la[ax]) / dir[ax]
		t_in = maxf(t_in, minf(t0, t1))
	return o.global_transform * (la + dir * clampf(t_in, 0.0, 1.0))


## Why this ship can't boost right now, or "". A hook or tractor does NOT
## stop a boost (vision 2026-12-16): the ship strains against it and may
## tear free. Docked, cruising and a charging gate jump do. An emergency jump does not
## (vision, 29 Dec): a Ranger made 9.6 m/s while it charged and the Vanguard behind it
## 9.3 with its boost, so speed, a small ship's one gift, was gone just then.
static func boost_blocked(s: Node, arena: Node) -> String:
	if s.cruise:
		return "not while cruising"
	if s.jump_charge > 0.0 and s.jump_kind != 2:
		return "not while a jump charges"
	if s.boost_empty > 0.0:
		return "back in %d s" % ceili(s.boost_empty)
	for d in arena.get("docks") if arena.get("docks") != null else []:
		if int(d.get("a", -1)) == s.ship_id or int(d.get("b", -1)) == s.ship_id:
			return "not while docked"
	return ""


## One rule for Shift (v0.15, vision): in a fight Shift boosts, outside one
## it cruises. The respawn stations, the HUD and the room lights ask it too.
## A fight = a foe (not a hauler) within FIGHT_RANGE, or this ship hit by one or
## firing at the one it has locked in the last FIGHT_MEMORY s, or a foe in sight while either of us was
## shooting or hit in the last FIGHT_HOLD s: a long-range opening is a fight
## for the ship shot at before the first hit lands, and a lull with the enemy
## still in sight does not end one (vision 23 Dec). A shot into empty space is
## none (QA r94: one click at your own dock took cruise away), and neither is a
## cloaked ship we cannot see: Shift turning to boost would give it away (vision
## 25 Dec). Seen, or once it hits us, it counts at once. Every peer can ask.
## travel = asked for SHIFT alone: a base with no gun left does not keep you from the cruise.
static func in_fight(s: Node, arena: Node, travel := false) -> bool:
	var now := Defs.game_time()
	var mine := now - last_action(s)
	if mine < Defs.FIGHT_MEMORY and (now - float(s.get_meta("foe_hit_t", -100.0)) < Defs.FIGHT_MEMORY or _aims_at_foe(s, arena)):
		return true
	for id in arena.ships:
		var o = arena.ships[id]
		if not o.alive or o.team == s.team:
			continue
		var d: float = o.global_position.distance_to(s.global_position)
		if d >= maxf(Defs.FIGHT_RANGE, Defs.FIGHT_SIGHT) or not fight_foe(s, o) or Cloak.hides(o, s.team) or travel and spent_base(o):
			continue   # the cheap question first: most ships are far off
		if travel and d >= cruise_room(s, o):
			continue   # it fights somebody else, and we are only on our way there
		if (d < Defs.FIGHT_RANGE or (d < Defs.FIGHT_SIGHT and minf(mine, now - last_action(o)) < Defs.FIGHT_HOLD)) and arena.same_space(s, o):
			return true
	return false


## How far enemy o keeps ship s from cruising, m. Near is never slower than far (vision,
## 29 Dec): a friend 1.5 km from a fight crawled there for up to 50 s, one 12 km off
## needed 14. An enemy busy with somebody else keeps only the middle of its fight free,
## for friend and raider alike. Whoever is in the fight itself never gets out by it: hit
## or shooting in the last FIGHT_HOLD s, or locked by o. A base has guns for everybody.
static func cruise_room(s: Node, o: Node) -> float:
	var now := Defs.game_time()
	if "--near-slow" in OS.get_cmdline_user_args() or now - last_action(s) < Defs.FIGHT_HOLD or now - last_action(o) >= Defs.FIGHT_HOLD \
			or o.target_id == s.ship_id or Outpost.is_base(o):
		return Galaxy.CRUISE_BLOCK_RANGE
	return Defs.FIGHT_RANGE


## A base without one working gun does not keep a ship near it from the cruise (QA,
## 29 Dec: whoever had emptied an Outpost crawled its first 1500 m home). For the cruise
## alone (vision): for all else beside it, and for those inside, the fight goes on.
static func spent_base(o: Node) -> bool:
	if not Outpost.is_base(o):
		return false
	for i in o.types.size():
		if o.hp[i] > 0.0 and not o.ghost[i] and DesignLib.is_weapon(o.types[i]):
			return false
	return true


static func _aims_at_foe(s: Node, arena: Node) -> bool:
	var t = arena.ships.get(s.target_id)
	return t != null and t.alive and fight_foe(s, t) and not Cloak.hides(t, s.team)


## When this ship last fired or was hit by a real foe. Only that counts: a
## rock bump, a fire aboard, a meteor field or a sun is no fight (tutorial: a
## scraped asteroid latched Shift to boost for the whole trip to the Exchange).
static func last_action(s: Node) -> float:
	return maxf(float(s.get_meta("foe_hit_t", -100.0)), float(s.get_meta("last_fire", -100.0)))


## Whether ship o counts as a foe for the fight test: another real team or
## pirates (8); never traders/farm haulers (9), nobody's ships (10: finds,
## lab "nobody" ships) or team-less wrecks.
## A shot, beam, ram or boarder from a team we can fight lands on s.
static func mark_foe_hit(s: Node, team: int) -> void:
	if is_instance_valid(s) and team != s.team and team >= 0 and team != Haulers.TRADER_TEAM and team != Finds.TEAM:
		s.set_meta("foe_hit_t", Defs.game_time())
		s.set_meta("foe_hit_team", team)
		s.set_meta("foe_hit_n", int(s.get_meta("foe_hit_n", 0)) + 1)


static func fight_foe(s: Node, o: Node) -> bool:
	return fight_foe_team(s.team, o)


static func fight_foe_team(team: int, o: Node) -> bool:
	return o.team != team and o.team >= 0 and o.team != Haulers.TRADER_TEAM and o.team != Finds.TEAM and not _nobodys(o)


## A ship whose team is out is no fight: cruise and the normal jump work beside
## it (vision, 28 Dec 2026). While the crews of two teams fight over it, it is.
static func _nobodys(o: Node) -> bool:
	if not o.has_method("left_behind") or not o.left_behind():
		return false
	var crews := {}
	for p in o.arena_node.crew:
		var c: Dictionary = o.arena_node.crew[p]
		if c.team != o.team and c.get("dead", 0.0) <= 0.0 and (c.ship == o.ship_id or c.walk == o.ship_id) and not o.arena_node.team_out(int(c.team)):
			crews[c.team] = true
	return crews.size() < 2


## Why a ship cannot boost right now (vision: say what is wrong, never
## "no boosters" on a ship whose boost thrusters are only wrecked).
static func no_boost_why(s: Node) -> String:
	var thr_any := false
	var thr_alive := false
	var bst_any := false
	var bst_alive := false
	for i in s.types.size():
		var fam: String = Defs.family(s.types[i])
		var up: bool = s.hp[i] > 0.0 and not disabled(s, i)
		if fam == "thruster" and float(Defs.MODULES[s.types[i]].get("boost", 0.0)) > 1.0:
			thr_any = true
			thr_alive = thr_alive or up
		elif fam == "booster":
			bst_any = true
			bst_alive = bst_alive or up
	if not thr_any and not bst_any:
		return "this ship has no boosters"
	if not thr_alive and not bst_alive:
		return "boosters broken" if bst_any and not thr_any else "thrusters broken"
	if bst_alive and not thr_alive:
		return "boosters resting"
	return "no power for the thrusters"


## The always-on Shift line for the helm (clarity/controls draw it).
static func shift_line(s: Node, arena: Node) -> String:
	var k := Keybinds.label("cruise").to_upper()
	if not in_fight(s, arena):
		return k + " hold: cruise"
	if s.cruise:
		return "%s: cruising - let go to stop; then it is BOOST (enemy near)" % k
	if not s.can_boost():
		return k + ": no boost, " + no_boost_why(s)
	var why := boost_blocked(s, arena)
	if why != "":
		return k + ": no boost, " + why
	var held := held_by(s, arena)
	return k + " hold: BOOST (no cruise in a fight)" + ("  - strains against " + held.trim_prefix("a ").trim_suffix(" holds the ship") if held != "" else "")


## Forward push of a boosting ship (0 when it isn't boosting).
static func boost_pull(o: Node) -> float:
	if not o.boosting:
		return 0.0
	return float(o.thrust_by_dir().get(Vector3i(0, 0, -1), 0.0))


## What a hook or tractor holder resists with: a base grip plus its own
## forward thrust (a big holder is harder to tear away from).
static func hold_force(s: Node) -> float:
	return Defs.HOOK_HOLD_BASE + float(s.thrust_by_dir().get(Vector3i(0, 0, -1), 0.0))


## Text for what holds a ship (tractor beam or hook), or "".
static func held_by(ship: Node, arena: Node) -> String:
	var key := "ship:%d" % ship.ship_id
	for id in arena.ships:
		var o = arena.ships[id]
		if o == ship or not o.alive or not arena.same_space(o, ship):
			continue
		if o.tractor_on == key:
			return "a tractor beam holds the ship"
		if o.hook_on.begins_with(key + ":"):
			return "a hook holds the ship"
	return ""


const SAW_TEAR := 2.5  # s of boosting that tear a pilot's line to his saw out
const SAW_LEN := 4.0   # m, a line that brings the hooked part to a saw arm beside the launcher

static func _step_hook(s: Node, delta: float, arena: Node) -> void:
	var pulls: bool = Saws.reels(s) and Saws.holds(s)
	if s.reeling != pulls:
		s.reeling = pulls
	if s.hook_on == "":
		return
	if Grinder.hooked(s) != 0:
		Grinder.step_line(s, arena)
		return
	var o = hook_target(s, arena)
	var k := hook_part(s)
	var i: int = s.hook_mod
	if o == null:
		hook_release(s, arena, "target gone")
		return
	if k < 0 or k >= o.types.size() or o.hp[k] <= 0.0 or o.part_gone(k):
		hook_release(s, arena, "the hooked part broke")
		return
	if i < 0 or s.hp[i] <= 0.0:
		hook_release(s, arena, "the hook launcher broke")
		return
	var ends := hook_ends(s, arena)
	var to: Vector3 = ends[1] - ends[0]
	var d := to.length()
	if d < 0.01:
		return
	var n := to / d
	# Reel: the hook's seat pulls in (E) or pays out (Q); bots reel in on a runner.
	var inp: Dictionary = s.inputs.get(s.seat_of[i], {})
	var reel := 0.0
	if not stunned(s, s.seat_of[i]):
		reel = float(inp.get("reel", 0.0))
	var min_len: float = maxf(Defs.HOOK_MIN_LEN, s.radius + o.radius + 4.0)
	var by := reel * Defs.HOOK_REEL
	if Saws.reels(s):
		min_len = SAW_LEN   # until the arm touches; let go and the line only holds
		by = 0.0
		if pulls:
			by = -Defs.HOOK_REEL_SAW
			s.hook_len = minf(s.hook_len, d)   # the slack comes in at once: from the first moment it pulls
	s.hook_len = clampf(s.hook_len + by * delta, min_len, Defs.WEAPONS.hook.range * 1.2)
	if d > s.hook_len * Defs.HOOK_SNAP:
		hook_release(s, arena, "the line snapped")
		return
	# A held ship may boost against the line (vision 2026-12-16: never forbid,
	# consequences follow through): it strains; a strong enough boost tears
	# the harpoon out, hurting the bitten part and the launcher.
	var strain: float = s.hook_strain
	var ratio := boost_pull(o) / hold_force(s)
	# Strains while the line is near taut or the runner pulls away from it (a
	# chaser that follows the runner keeps the line slack but still feels it).
	var opening: float = (o.velocity - s.velocity).dot(n)
	if ratio > 1.0 and (d >= s.hook_len * 0.85 or opening > 0.5):
		strain += delta * (ratio - 1.0) * Defs.HOOK_TEAR_RATE
	elif Saws.reels(s) and o.boosting:
		strain += delta / SAW_TEAR   # a line to a saw always gives way to a boost, whatever the ship weighs (vision)
	else:
		strain = maxf(0.0, strain - delta * 0.5)
	s.hook_strain = strain
	if strain >= 1.0:
		s.hook_strain = 0.0
		# A saw's line costs a ship that boosts in time nothing: the bitten part stays (its plate says so).
		o._hurt(k, minf(Defs.HOOK_TEAR_DAMAGE, o.hp[k] * 0.5) if "saw" in s.types else Defs.HOOK_TEAR_DAMAGE, arena)
		s._hurt(i, Defs.HOOK_TEAR_LAUNCHER_DAMAGE, arena)
		hook_release(s, arena, "torn free")
		o._check_destroyed(arena)
		return
	if d <= s.hook_len:
		return
	# Taut: cancel the separating speed and pull the stretch back in, shared
	# by mass (a heavy runner drags a light chaser along).
	var m_s := float(s.types.size())
	var m_o := float(o.types.size())
	var total := m_s + m_o
	var rv: float = (o.velocity - s.velocity).dot(n)
	var j: float = maxf(rv, 0.0) + (d - s.hook_len) * Defs.HOOK_STIFF
	if o.has_family("thruster"):
		o.velocity -= n * j * (m_s / total)
	if s.has_family("thruster"):
		s.velocity += n * j * (m_o / total)


# --- Explosive charges ---------------------------------------------------------------------

## The price of K (vision 23 Dec): every door aboard opens, locked or not, and
## stays open afterwards until somebody shuts it by hand. Outer hatches keep shut.
static func _open_doors(s: Node) -> void:
	var d: Dictionary = {}
	for k in s.doors:
		if s.doors[k] == Interior.DOOR_CLOSED and not Interior.is_hatch(k):
			d[k] = Interior.DOOR_OPEN
	if d.is_empty():
		return
	s.doors = s.doors.merged(d, true)
	s.locked_doors = {}


## K held for DETONATE_HOLD arms the charges. Armed, they go off at the touch of
## another team's ship, or when the hand comes off K, whatever took it off; let
## go before that calls it off (vision 24 Dec).
static func armed(s: Node) -> bool:
	return s.charge_hold >= Defs.DETONATE_HOLD - 0.001


static func _step_detonate(s: Node, arena: Node) -> void:
	var inp: Dictionary = s.inputs.get("helm", {})
	var d: int = inp.get("detonate", 0)
	var who := 0
	for p in arena.crew:
		if arena.crew[p].ship == s.ship_id and arena.crew[p].seat == "helm":
			who = p
	var other: bool = s.get_meta("det_pilot", -1) != who
	# Everyone aboard sees the hold (HUD): it is synced from here.
	var off: bool = s.get_meta("det_off", false)   # a boarder defused one: K must come up before it counts again
	if off and float(inp.get("arming", 0.0)) <= 0.0:
		s.remove_meta("det_off")
	var was: float = s.charge_hold
	var was_armed := armed(s)
	var dazed := stunned(s, "helm")
	s.charge_hold = 0.0 if off or dazed or s.count_alive("charge") == 0 else clampf(float(inp.get("arming", 0.0)), 0.0, Defs.DETONATE_HOLD)
	if s.charge_hold > 0.0:
		_open_doors(s)
	var touched: bool = s.has_meta("det_touch")
	s.remove_meta("det_touch")
	if was > 0.0 and not off and not s.loading_in and s.count_alive("charge") > 0:
		var why := ""
		if other:
			why = "YOU LEFT THE HELM. "
		elif dazed:
			why = "STUNNED, YOU LET GO OF K. "
		elif not inp.has("arming"):
			why = "THE YARD PAGE TOOK K. "
		if was_armed and (touched or other or not armed(s)):
			_set_off(s, arena, why if why != "" or not touched else "TOUCHED. ")
			s._det_seen = d if inp.has("detonate") else s._det_seen
			return
		if why != "" and (other or s.charge_hold <= 0.0):
			s.charge_hold = 0.0
			_tell_pilot(s, arena, why + "The charges are called off")
	if not inp.has("detonate"):
		return   # nobody at the controls is no press
	# Every pilot brings the count of their own presses: whoever takes the helm
	# starts from it. Without this a pilot who had once blown a ship blew the
	# next one by sitting down in it.
	s.set_meta("det_pilot", who)
	if d == s._det_seen:
		return
	s._det_seen = d
	if other or off or dazed:
		return
	_set_off(s, arena, "")


static func _set_off(s: Node, arena: Node, why: String) -> void:
	s.charge_hold = 0.0
	s.set_meta("det_why", why)
	s.set_meta("det_by_hand", Engine.get_physics_frames())
	for i in s.types.size():
		if s.types[i] == "charge" and s.hp[i] > 0.0:
			s._hurt(i, s.hp[i] + 1.0, arena)   # dying charges blow (on_part_destroyed)
	s._check_destroyed(arena)


## To whoever held K, still at the helm or not.
static func _tell_pilot(s: Node, arena: Node, text: String) -> void:
	var p: int = s.get_meta("det_pilot", 0)
	if not arena.crew.has(p) or p >= 900 or float(arena.crew[p].get("dead", 0.0)) > 0.0:
		return
	if p == arena.multiplayer.get_unique_id():
		client_fx(arena, Fx.NOTICE, [text])
	else:
		arena.sys_fx.rpc_id(p, Fx.NOTICE, [text])


## Host, while a boarder holds R at charge i. After DEFUSE_TIME it is dead
## without a bang, and a blast that was coming is off (vision 23 Dec).
static func defuse(s: Node, i: int, delta: float, arena: Node) -> void:
	var was: Array = s.get_meta("defusing", [-1, 0.0, 0.0])
	var done: float = float(was[1]) if was[0] == i and Defs.game_time() - float(was[2]) < 0.5 else 0.0
	done += delta
	s.set_meta("defusing", [i, done, Defs.game_time()])
	if done < Defs.DEFUSE_TIME:
		return
	s.remove_meta("defusing")
	s.set_module_hp.rpc(i, 0.0)
	arena.log_event("charge_defused", {"ship": s.display_name(), "during_hold": s.charge_hold > 0.0})
	arena.sys_fx.rpc(Fx.DEFUSED, [s.ship_id, i, s.charge_hold > 0.0])
	if s.charge_hold > 0.0:
		s.set_meta("det_off", true)
		s.charge_hold = 0.0
		s.charges_off += 1
		_label_to_crew(arena, s, "BLAST CALLED OFF: a charge was defused")


const WORDS_AFTER := 0.4   # s, once the ball has grown (TouchFx.BALL_GROW)

## Explosion of charge part i: hurts every part of every ship within the radius,
## shields or not (the blast is already inside them).
static func charge_blast(s: Node, i: int, arena: Node) -> void:
	var center: Vector3 = s.global_transform * s.cell_pos(i)
	arena.sys_fx.rpc(Fx.CHARGE, [center, Defs.CHARGE_RADIUS * s.CELL])
	# Charges that go off together are one bang, a little bigger the more there are (three = full).
	var bangs: int = s.get_meta("bangs", 0) + 1
	s.set_meta("bangs", bangs)
	if bangs == 1:
		var id: int = s.ship_id
		var at: Vector3 = s.cell_pos(i)
		(func():
			var n := 1
			if is_instance_valid(s):
				n = s.get_meta("bangs", 1)
				s.remove_meta("bangs")
				# The words follow the blast: both in one frame are a flash.
				var words := bang_words(s, arena)
				arena.get_tree().create_timer(WORDS_AFTER).timeout.connect(func():
					if is_instance_valid(s) and is_instance_valid(arena):
						_tell_pilot(s, arena, words))
			arena.board_heard.rpc("charge_bang", id, at, 0, 0.0, minf(0.0, 2.5 * log(n / 3.0) / log(3.0)))).call_deferred()
	arena.log_event("charge_blast", {"ship": s.display_name()})
	s.set_meta("last_harm", CHARGE_HARM)
	for id in arena.ships:
		var o = arena.ships[id]
		if not o.alive or not arena.same_space(s, o) or o.global_position.distance_to(center) > o.radius + Defs.CHARGE_RADIUS * o.CELL:
			continue
		var local: Vector3 = (o.global_transform.affine_inverse() * center) / o.CELL
		# Nearest first; charges that go off together are one bang, and one bang
		# breaks no more than CHARGE_ROOMS rooms of another ship. What it reaches
		# beyond them is left hanging by a thread.
		var near := []
		for k in o.cells.size():
			if (o == s and k == i) or o.hp[k] <= 0.0:
				continue
			var d := part_gap(o, k, local)
			if d <= Defs.CHARGE_RADIUS:
				near.append([d, k])
		near.sort()
		for n in near:
			var k: int = n[1]
			if o.hp[k] <= 0.0:
				continue
			var hit: float = Defs.CHARGE_DAMAGE * charge_share(n[0])
			if o != s and hit >= o.hp[k]:
				if not o.has_meta("bang_rooms"):
					o.set_meta("bang_rooms", 0)
					(func():
						if is_instance_valid(o):
							o.remove_meta("bang_rooms")).call_deferred()
				var broken: int = o.get_meta("bang_rooms")
				if broken >= Defs.CHARGE_ROOMS:
					hit = o.hp[k] - 1.0
				else:
					o.set_meta("bang_rooms", broken + 1)
			o._hurt(k, hit, arena)
		blast_people(o, local, arena)
		if o != s:
			o._check_destroyed(arena)


## What one bang of our charges broke, for the pilot who set it off (QA round 41),
## or that one went off by itself: a hit on it does that, and nobody chose it.
static func bang_words(s: Node, arena: Node) -> String:
	var took := []
	for id in arena.ships:
		var o = arena.ships[id]
		var n: int = o.get_meta("bang_rooms", 0) if is_instance_valid(o) and o != s else 0
		if n > 0:
			took.append("%d %s of %s" % [n, "room" if n == 1 else "rooms", o.display_name()])
	var rooms: String = ", ".join(took) + " broken" if not took.is_empty() else ""
	if s.get_meta("det_by_hand", -1) != Engine.get_physics_frames():
		return "YOUR CHARGE WAS HIT and blew up" + (": " + rooms if rooms != "" else "")
	return str(s.get_meta("det_why", "")) + "CHARGES WENT OFF: " + (rooms if rooms != "" else "no ship close enough")


const ARRAY_BLEW := "BEAM ARRAY BLEW UP: "
const CHARGE_HARM := "blown up by its own charges"


## Metres (ship frame) from a spot to the nearest live charge aboard, INF without one.
static func charge_near(s: Node, at: Vector3) -> float:
	var best := INF
	for i in s.types.size():
		if s.types[i] == "charge" and s.hp[i] > 0.0:
			best = minf(best, at.distance_to(s.cell_pos(i)))
	return best


## How many of the ship's own crew stand or sit within reach of its charges.
static func crew_in_blast(s: Node, arena: Node) -> int:
	var n := 0
	for peer in arena.crew:
		if arena.crew[peer].get("team", -1) != s.team or arena.crew[peer].get("covered", false):
			continue
		var tile = person_tile(s, peer, arena)
		if tile != null and charge_near(s, Vector3(tile) * s.CELL) <= Defs.CHARGE_RADIUS * s.CELL:
			n += 1
	return n


## The tile a person stands or sits on aboard s, or null (not aboard, dead).
static func person_tile(s: Node, peer: int, arena: Node) -> Variant:
	var c: Dictionary = arena.crew[peer]
	if c.get("dead", 0.0) > 0.0:
		return null
	if c.get("walk", 0) == s.ship_id and arena.avatar_pos.has(peer):
		return ShipInterior.tile_of(arena.avatar_pos[peer][1])
	if c.get("ship", 0) == s.ship_id and c.get("walk", 0) == 0 and str(c.get("seat", "")) != "":
		return ShipInterior.seat_tile(s, c.seat)
	return null


## Cells from a point (in cells) to the nearest cell of part k. By its middle, a
## long gun or launcher on the bow was out of a blast that touched it.
static func part_gap(s: Node, k: int, at: Vector3) -> float:
	var d := INF
	for q in s.cells_of(k):
		d = minf(d, Vector3(q).distance_to(at))
	return d


## Share of its full force a charge has d cells away (rooms and people alike):
## 1 in its own cell, 0.6 one cell off, 0.2 at the edge, 0 beyond.
static func charge_share(d: float) -> float:
	return 0.0 if d > Defs.CHARGE_RADIUS else 1.0 - d / (Defs.CHARGE_RADIUS + 0.5)


## A charge hurts the people in its blast by the share it takes from the
## rooms, friend and foe, seated or not (vision 23 Dec).
static func blast_people(s: Node, center: Vector3, arena: Node) -> void:
	for peer in arena.crew.keys():
		var tile = person_tile(s, peer, arena)
		if tile == null or arena.crew[peer].get("covered", false):
			continue
		var share := charge_share(Vector3(tile).distance_to(center))
		if share > 0.0:
			arena.hurt_person(peer, Defs.CREW_HP * share, "charge")


## Called by combat_ship._hurt when part i drops to 0 HP (host).
static func on_part_destroyed(s: Node, i: int, arena: Node) -> void:
	Warhead.on_part_destroyed(s, i, arena)
	var def: Dictionary = Defs.MODULES[s.types[i]]
	if def.get("explosive", false):
		charge_blast(s, i, arena)
		s._ruin(i, s.max_hp[i], arena)   # a charge that went off is gone, nobody mends it on the way
	if def.get("array", false):
		array_piece_lost(s, i, arena)


## Called by combat_ship._hurt for every hit (host), before HP changes.
static func on_part_hit(s: Node, i: int, amount: float, arena: Node) -> void:
	if s.types[i] == "aperture" and amount > s.max_hp[i] * 0.5 and s.hp[i] > 0.0 and s.array_heat > Defs.ARRAY_HOT:
		array_explode(s, i, arena)


# --- Ramming ------------------------------------------------------------------------------

## Host, once per tick: ships that touch push apart; the touching parts take
## damage by closing speed. Ram spikes deal more and take less.
static func collide_ships(arena: Node) -> void:
	var list: Array = []
	for id in arena.ships:
		if arena.ships[id].alive or arena.ships[id].wreck >= 0.0:
			list.append(arena.ships[id])
	for a_i in list.size():
		for b_i in range(a_i + 1, list.size()):
			_collide_pair(list[a_i], list[b_i], arena)


## The enemy a ram spike of s is flying at: {ship, speed, hits, secs}, or {}.
## speed = closing speed (m/s), hits = the spike's own path meets that hull,
## secs = until it does. Ahead and within RAM_SEEN only.
const RAM_SEEN := 200.0

static func ram_ahead(s: Node, arena: Node) -> Dictionary:
	if s == null or not s.alive or not "ram" in s.types:
		return {}
	var spikes := []
	for i in s.types.size():
		if s.types[i] == "ram" and s.hp[i] > 0.0:
			spikes.append(s.global_transform * s.cell_pos(i))
	if spikes.is_empty():
		return {}
	var fwd: Vector3 = -s.global_basis.z
	var best := {}
	var near := INF
	for id in arena.ships:
		var o = arena.ships[id]
		if o == s or not o.alive or o.team == s.team or not arena.same_space(s, o):
			continue
		var to: Vector3 = o.global_position - s.global_position
		var ahead: float = to.dot(fwd)
		var gap: float = to.length() - s.radius - o.radius
		if ahead <= 0.0 or gap > RAM_SEEN or gap >= near or (to - fwd * ahead).length() > s.radius + o.radius:
			continue
		near = gap
		var rv: Vector3 = s.velocity - o.velocity
		var speed := rv.length()
		best = {"ship": o, "speed": rv.dot(to.normalized()), "hits": false, "secs": INF, "plates": false}
		if speed < 0.1 or best.speed <= 0.0:
			continue
		var dir := rv / speed
		for p: Vector3 in spikes:
			# Only the stretch beside the target can meet it.
			var mid: float = (o.global_position - p).dot(dir)
			var from: Vector3 = p + dir * maxf(0.0, mid - o.radius)
			var at = o.hull_entry(from, p + dir * maxf(0.0, mid + o.radius))
			if at != null:
				var secs: float = maxf(0.0, p.distance_to(at) - s.CELL * 0.5) / speed
				if secs < best.secs:
					best.secs = secs
					var part: int = o.raycast_module(from, at + dir * o.CELL)
					best.plates = part >= 0 and Defs.MODULES[o.types[part]].get("spiked", false)
					best.hits = true
					best.speed = speed
	return best


## A ship with a working spike that boosts, or did a moment ago, flies its
## run-in: it hardly turns, so a target that breaks sideways in time is missed.
static func ram_committed(s: Node) -> bool:
	return Defs.game_time() < float(s.get_meta("ram_run_until", 0.0)) and s.count_alive("ram") > 0


## The spike's blow goes in along dir through the rooms behind part i, at most
## RAM_ROOMS of them. What the last one does not take is spent: no splash, and
## never from the nose to the cockpit at the other end.
static func ram_blow(s: Node, i: int, amount: float, dir: Vector3, arena: Node) -> void:
	var rooms := [i]
	var from: Vector3 = s.cell_pos(i)
	var way: Vector3 = (s.global_basis.inverse() * dir).normalized()
	while rooms.size() < Defs.RAM_ROOMS:
		var best := INF
		var next := -1
		for j in s.cells.size():
			if s.ghost[j] or j in rooms:
				continue
			for c in s.cells_of(j):
				var to: Vector3 = Vector3(c) * s.CELL - from
				var deep: float = to.dot(way)
				var off: float = (to - way * deep).length()
				if deep > 0.1 and off < s.CELL * 0.75 and deep + off < best:
					best = deep + off
					next = j
		if next < 0:
			break
		rooms.append(next)
	for j in rooms:
		if amount <= 0.0:
			break
		var takes: float = s.hp[j] + s.max_hp[j] * Defs.RUIN_SHARE
		s.damage_module(j, minf(amount, takes), 0.0, arena)
		amount -= takes


## The ram about to hit s: [seconds, ship], or []. It counts from the moment
## the rammer is committed and its way leads through the ship or close by:
## asking for a sure hit showed the line 0.3 s before the blow.
const RAM_WARN := 5.0
const RAM_NEAR := 1.3     # how far beside the hull its way may still pass, in ship radii

static func ram_coming(s: Node, arena: Node) -> Array:
	var out := []
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team == s.team or not o.alive or not "ram" in o.types or o.count_alive("ram") == 0 or not arena.same_space(s, o):
			continue
		var secs := ram_from(s, o, arena)
		if secs <= RAM_WARN and (out.is_empty() or secs < out[0]):
			out = [secs, o]
	return out


## Seconds until ship o rams s, INF = not on its way.
static func ram_from(s: Node, o: Node, arena: Node) -> float:
	if not arena.same_space(s, o) or o.count_alive("ram") == 0:
		return INF
	var to: Vector3 = s.global_position - o.global_position
	var rv: Vector3 = o.velocity - s.velocity
	var speed := rv.length()
	if speed < Defs.RAM_MIN_SPEED or rv.dot(to) <= 0.0 or (-o.global_basis.z).dot(to.normalized()) < 0.7:
		return INF
	var along: float = to.dot(rv) / speed
	if (to - rv / speed * along).length() > s.radius * RAM_NEAR + o.radius * 0.5:
		return INF
	var sure := ram_ahead(o, arena)
	return sure.secs if not sure.is_empty() and sure.ship == s and sure.hits else maxf(0.0, along - (s.radius + o.radius) * 0.7) / speed


## What spike plates can do against the ram of ship o that strikes in `secs`:
## "keep" = its way already ends in a plate, "turn" = a plated side comes round
## to it at least a second before the blow ("left" or "right" if that is the
## shorter way round), "" = neither (vision, 24 Dec).
const PLATES_SPARE := 1.0

static func plates_meet(s: Node, o: Node, secs: float) -> String:
	if not range(s.types.size()).any(func(i): return s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].get("spiked", false)):
		return ""
	var spike: int = range(o.types.size()).filter(func(i): return o.types[i] == "ram" and o.hp[i] > 0.0)[0]
	var way: Vector3 = (o.velocity - s.velocity).normalized()
	var from: Vector3 = o.global_transform * o.cell_pos(spike)
	var own: Vector3 = s.global_position
	from += way * maxf(0.0, (own - from).dot(way) - s.radius * 1.2)
	if (own - from).slide(way).length() > s.radius * 0.5:   # still correcting: he aims at the middle
		from = own - way * s.radius * 1.2
	if _on_plate(s, from, from + way * s.radius * 2.4):
		return "keep"
	var rate: float = maxf(s.turn_limits(s.turn_thrusters(), float(s.types.size())).x, 0.05)
	for side: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
		var out: Vector3 = s.global_basis.orthonormalized() * side
		var angle: float = out.angle_to(-way)
		if angle / rate * BotDodge.COME_ROUND > secs - PLATES_SPARE:
			continue
		# The way he comes, seen from the ship once it has turned.
		var axis: Vector3 = out.cross(-way)
		var back := Basis(axis.normalized() if axis.length() > 0.001 else s.global_basis.y.normalized(), -angle)
		var a: Vector3 = own + back * (from - own)
		if _on_plate(s, a, a + back * way * s.radius * 2.4):
			var up: float = axis.normalized().dot(s.global_basis.y.normalized())
			return "turn" if absf(up) < 0.7 else ("left" if up > 0.0 else "right")
	return ""


static func _on_plate(s: Node, from: Vector3, to: Vector3) -> bool:
	var part: int = s.raycast_module(from, to)
	return part >= 0 and Defs.MODULES[s.types[part]].get("spiked", false)


const CRASH := 40.0   # m/s: such a crash with a cruising ship is counted in the log

## A ship that touches its own team's Outpost or field post: that never hurts either of
## them (whoever held W all the way home in the first ship was killed by the crash,
## 29 Dec). Only a crash at cruise speed still does, so it is no way to brake.
static func at_home(a: Node, b: Node, closing: float) -> bool:
	return a.team == b.team and a.alive and b.alive and a.design.get("base", false) != b.design.get("base", false) \
			and not (closing > CRASH and (a.cruise_state >= 2 or b.cruise_state >= 2))


static func _collide_pair(a: Node, b: Node, arena: Node) -> void:
	if not arena.same_space(a, b):
		return
	var d: float = a.global_position.distance_to(b.global_position)
	if d > a.radius + b.radius:
		return
	# Closest pair of parts (B's parts in A's frame).
	var inv: Transform3D = a.global_transform.affine_inverse()
	# A spike that touches comes first: what stands beside it in the same row
	# (the Bomber's charges) does not take its blow.
	var best := INF
	var first := INF
	var ia := -1
	var ib := -1
	for j in b.cells.size():
		if b.hp[j] <= 0.0:
			continue
		var b_spike: bool = Defs.MODULES[b.types[j]].get("ram", false)
		var pb: Vector3 = inv * (b.global_transform * b.cell_pos(j))
		if pb.length() > a.radius + a.CELL:
			continue
		for k in a.cells.size():
			if a.hp[k] <= 0.0:
				continue
			var dd: float = pb.distance_squared_to(a.cell_pos(k))
			var rank := dd
			if dd <= a.CELL * a.CELL and (b_spike or Defs.MODULES[a.types[k]].get("ram", false)):
				rank -= a.CELL * a.CELL
			if rank < first:
				first = rank
				best = dd
				ia = k
				ib = j
	if ia < 0 or best > a.CELL * a.CELL:   # parts closer than one cell = touching
		return
	Cloak.end(a, arena, "it touched a ship")
	Cloak.end(b, arena, "a ship touched it")
	if a.team != b.team and a.alive and b.alive:
		for two in [[a, b], [b, a]]:   # only where the charges reach: a brush of the stern is no hit
			if armed(two[0]) and BotRam.in_reach(two[0], two[1]):
				two[0].set_meta("det_touch", true)
	var pa: Vector3 = a.global_transform * a.cell_pos(ia)
	var pb2: Vector3 = b.global_transform * b.cell_pos(ib)
	var n: Vector3 = pb2 - pa
	if n.length() < 0.15:
		n = b.global_position - a.global_position
	n = n.normalized() if n.length() > 0.001 else Vector3.UP
	var ma := float(a.types.size())
	var mb := float(b.types.size())
	var closing: float = (a.velocity - b.velocity).dot(n)
	# Push apart so they stop overlapping.
	var overlap: float = a.CELL - sqrt(best)
	# A base cannot fly, so nobody pushes it: the other ship gives way (vision).
	var give_a := mb / (ma + mb)
	if a.design.get("base", false) or b.design.get("base", false):
		give_a = 0.0 if a.design.get("base", false) else 1.0
		if a.design.get("base", false) and b.design.get("base", false):
			return
	a.global_position -= n * overlap * give_a
	b.global_position += n * overlap * (1.0 - give_a)
	if closing <= 0.0:
		return
	if at_home(a, b, closing):
		var guest: Node = b if a.design.get("base", false) else a
		guest.velocity -= n * n.dot(guest.velocity)   # it stops against it, no blow and no bounce
		return
	var a_came: bool = a.velocity.dot(n) >= -b.velocity.dot(n)   # who flew into whom
	var j_imp := closing * 1.3   # a little bounce
	a.velocity -= n * j_imp * mb / (ma + mb)
	b.velocity += n * j_imp * ma / (ma + mb)
	if closing < Defs.RAM_MIN_SPEED:
		return
	if closing > CRASH and (a.cruise_state >= 2 or b.cruise_state >= 2):
		arena.log_event("cruise_crash", {"ships": [a.display_name(), b.display_name()], "teams": [a.team, b.team], "speed": roundi(closing),
			"cruising": [a.cruise_state, b.cruise_state]})
	var base := (closing - Defs.RAM_MIN_SPEED) * Defs.RAM_DAMAGE_PER_SPEED
	var a_ram: bool = Defs.MODULES[a.types[ia]].get("ram", false)
	var b_ram: bool = Defs.MODULES[b.types[ib]].get("ram", false)
	# One run, one blow: the hulls touch again a moment later, and a second
	# and third blow would reach deeper than RAM_ROOMS.
	# So does what stands beside the spike.
	var struck: Dictionary = a.get_meta("ram_struck", {})
	if Defs.game_time() - float(struck.get(b.ship_id, -INF)) < Defs.RAM_AGAIN:
		return
	if not a_ram and not b_ram and Saws.joined(a, b):
		return
	if a_ram or b_ram:
		struck[b.ship_id] = Defs.game_time()
		a.set_meta("ram_struck", struck)
	# Heavier ship hits harder.
	var to_b: float = base * 2.0 * ma / (ma + mb) * (Defs.RAM_SPIKE_DEALS if a_ram else 1.0) * (Defs.RAM_SPIKE_TAKES if b_ram else 1.0)
	var to_a: float = base * 2.0 * mb / (ma + mb) * (Defs.RAM_SPIKE_DEALS if b_ram else 1.0) * (Defs.RAM_SPIKE_TAKES if a_ram else 1.0)
	# Spike plates take half of the blow and deal the other half, as heavy as
	# their ship is, to the part that hit them. A ram spike has no edge there.
	var a_plate: bool = Defs.MODULES[a.types[ia]].get("spiked", false)
	var b_plate: bool = Defs.MODULES[b.types[ib]].get("spiked", false)
	if b_plate and not a_plate:
		to_a += base * 2.0 * mb / (ma + mb) * (Defs.RAM_SPIKE_DEALS if a_ram else 1.0) * Defs.RAM_BACK
		to_b *= 1.0 - Defs.RAM_BACK
	elif a_plate and not b_plate:
		to_b += base * 2.0 * ma / (ma + mb) * (Defs.RAM_SPIKE_DEALS if b_ram else 1.0) * Defs.RAM_BACK
		to_a *= 1.0 - Defs.RAM_BACK
	var at := (pa + pb2) * 0.5
	# Who rammed whom does not depend on who comes first in the list.
	var a_did: bool = a_ram if a_ram != b_ram else a_came
	b.set_meta("last_harm", ("rammed by " if a_did else "rammed ") + Sides.named(a, a.display_name()))
	a.set_meta("last_harm", ("rammed " if a_did else "rammed by ") + Sides.named(b, b.display_name()))
	if a_ram and not b_ram:
		ram_blow(b, ib, to_b, n, arena)
	else:
		b.damage_module(ib, to_b, 0.0 if b_ram else 1.5, arena)   # a spike is made for it: nothing beside it shakes
	if b_ram and not a_ram:
		ram_blow(a, ia, to_a, -n, arena)
	else:
		a.damage_module(ia, to_a, 0.0 if a_ram else 1.5, arena)
	mark_foe_hit(b, a.team)
	mark_foe_hit(a, b.team)
	if a_ram and b_plate:
		_spike_breaks(a, ia, b, ib, arena)
	if b_ram and a_plate:
		_spike_breaks(b, ib, a, ia, arena)
	if a_ram:
		arena.sys_fx.rpc(Fx.RAM, [at, n, b.ship_id, ib, closing])
	if b_ram:
		arena.sys_fx.rpc(Fx.RAM, [at, -n, a.ship_id, ia, closing])
	if not a_ram and not b_ram:
		arena.sys_fx.rpc(Fx.BLAST, [at, a.CELL * (0.6 + closing * 0.02)])
	arena._impact.rpc(at, arena.IMPACT_HULL, a.ship_id, a.team, "helm", b.ship_id, ib, to_b, b.hp[ib] <= 0.0, "ram" if a_ram or b_ram else "crash")
	arena.ships_crashed.rpc(at, a.ship_id, b.ship_id, closing, b.ship_id if a_ram else (a.ship_id if b_ram else 0))
	arena.log_event("ram", {"a": a.display_name(), "b": b.display_name(), "speed": snappedf(closing, 0.1),
		"to_a": roundi(to_a), "to_b": roundi(to_b), "part_a": a.types[ia], "part_b": b.types[ib]})


## A ram that ran onto spike plates has spent its spike (vision 24 Dec, after
## QA round 44: it came again eight seconds later). The plate goes with it.
static func _spike_breaks(rammer: Node, spike: int, o: Node, plate: int, arena: Node) -> void:
	for pair in [[rammer, spike], [o, plate]]:
		if pair[0].hp[pair[1]] > 0.0:
			pair[0].damage_module(pair[1], pair[0].hp[pair[1]] + 1.0, 0.0, arena)
	_label_to_crew(arena, rammer, "YOUR RAM SPIKE BROKE on their spike plates")
	_label_to_crew(arena, o, "THEIR RAM SPIKE BROKE on your spike plates")
	arena.spike_snapped.rpc(rammer.to_global(rammer.cell_pos(spike)), rammer.ship_id, o.ship_id)
	arena.log_event("spike_broke", {"ship": rammer.display_name(), "on": o.display_name()})


# --- Jump drive -----------------------------------------------------------------------------

## Cruising steers round asteroids on its own (QA 2026-12-09: a cruise into
## a rock killed a shuttle from full hull with no warning). It looks
## CRUISE_LOOKAHEAD seconds ahead along the velocity and pushes sideways.
const CRUISE_LOOKAHEAD := 3.0
const CRUISE_DODGE_ACCEL := 40.0
const CRUISE_DODGE_BRAKE := 400.0   # m/s2 at most, when there is no time to swing round
const CRUISE_ROCK_BRAKE := 2.5      # m/s at most per metre left to the rock in the way
const CRUISE_DODGE_FAR := 160.0     # m sideways looked at for a free way
const SHIP_ROOM := 20.0             # m a cruise keeps from another ship
const ROCK_HOLDS := 40.0            # m/s: a rock that brakes a cruise under this holds the ship
const ROCK_NOTE := "ROCK AHEAD: steer round it"   # as long as it does (vision, 24 Dec: the row said CRUISING at 4 m/s)


## A cruise that goes for a gate, an Exchange or the own Outpost is no faster than
## the way left allows, as before a rock: at 3 km/s the moment to let go was 0.4 s
## long, and a second late ended 4 km behind the gate (29 Dec). Whoever flies past
## farther off than its reach is not slowed.
const GOAL_BRAKE := 0.9    # m/s at most per metre left
const GOAL_COAST := 0.95   # m a cruise let go runs on per m/s
static var GOAL_LEAST := 60.0   # m/s
const GOAL_LEFT := 1.4     # a cruise begun within this many reaches of a goal leaves it and is not braked by it

static func _goal_brake(s: Node, arena: Node, dir: Vector3, spd: float) -> float:
	var g = arena.get("galaxy")
	if g == null or not g.built or "--no-goal-brake" in OS.get_cmdline_user_args():
		return spd
	for q: Array in g.goals_of(s):
		var rel: Vector3 = q[0] - s.global_position
		var ahead := rel.dot(dir)
		if ahead <= 0.0 or (rel - dir * ahead).length() > q[2]:
			continue
		if goal_free(s, g, q, dir) != "":
			continue
		var most := maxf(ahead * GOAL_BRAKE, GOAL_LEAST)
		if spd > most:
			s.velocity = dir * most
			spd = most
	return spd


## Why a goal ahead (a row of Galaxy.goals_of) doesn't slow this cruise: "left" = it
## set off from there, "foe" = an enemy we see waits there; "" = it does. The key's
## words ask it too.
static func goal_free(s: Node, g: Node, q: Array, dir: Vector3) -> String:
	if s.get_meta("cruise_from", Vector3.INF).distance_to(q[0]) < q[2] * GOAL_LEFT:
		return "left"
	return "foe" if not "--goal-brake-blind" in OS.get_cmdline_user_args() and _foe_waits(s, g, q[0], dir) else ""


## Does an enemy we see stand at the goal, ahead of us? Then the cruise carries us
## through at full speed as ever, and nobody is set down before its guns (a Ranger that
## stopped before a waiting Vanguard was lost in 3 of 6 flights, 29 Dec).
static func _foe_waits(s: Node, g: Node, goal: Vector3, dir: Vector3) -> bool:
	for id in g.contacts.get(s.team, []):
		var e = g.arena.ships.get(id)
		if e != null and fight_foe(s, e) and e.alive and e.global_position.distance_to(goal) < g.CRUISE_BLOCK_RANGE and (e.global_position - s.global_position).dot(dir) > 0.0:
			return true
	return false


## Is a rock so close before the nose that a cruise may not go faster than ROCK_HOLDS?
static func _rock_before(s: Node, arena: Node) -> bool:
	var nose: Vector3 = -s.global_basis.z
	return arena.rocks_near(s.global_position, int(s.system)).any(func(rk: Array) -> bool:
		var rel: Vector3 = rk[0] - s.global_position
		var ahead: float = rel.dot(nose)
		return ahead > 0.0 and ahead - rk[1] - s.radius < ROCK_HOLDS / CRUISE_ROCK_BRAKE and (rel - nose * ahead).length() < rk[1] + s.radius + 6.0)


## Ships before a cruise that no person flies: a trader's cargo ship ran into a
## player who did nothing, at 250 m/s (24 Dec). By how the two move against each
## other, so ships that cruise side by side stay as they are. A ram goes on at
## its target; bases have their own way round (MatchRules.round_base).
## [[sideways offset, room it needs, m left, its speed along our line], ...]
static func _ships_ahead(s: Node, arena: Node) -> Array:
	var out := []
	for id in arena.ships:
		var o = arena.ships[id]
		if o == s or not o.alive or o.stowed or o.design.get("base", false) or not arena.same_space(s, o):
			continue
		if id == s.target_id and s.count_alive("ram") > 0:
			continue
		var against: Vector3 = s.velocity - o.velocity
		var pace: float = against.length()
		if pace < Defs.RAM_MIN_SPEED:
			continue
		var dir: Vector3 = against / pace
		var rel: Vector3 = o.global_position - s.global_position
		var ahead: float = rel.dot(dir)
		if ahead <= 0.0 or ahead > pace * CRUISE_LOOKAHEAD + o.radius:
			continue
		var side: Vector3 = rel - dir * ahead
		var clear: float = o.radius + s.radius + SHIP_ROOM
		if side.length() < clear + CRUISE_DODGE_FAR:
			out.append([side, clear, maxf(ahead - o.radius - s.radius, 1.0), maxf(0.0, o.velocity.dot(s.velocity.normalized()))])
	return out


## Whoever cruises never dies in a rock (QA round 43): what it cannot swing
## round, it brakes for, down to a touch. The rock grid is sure to show only
## the last 400 m. `coasting`: the key is let go and the speed fades; it only
## brakes then, so a miner can still fly up to its rock.
static func _cruise_avoid(s: Node, arena: Node, coasting := false) -> void:
	var spd: float = s.velocity.length()
	if not arena.has_method("rocks_near"):
		return
	if not coasting and spd < ROCK_HOLDS:
		# At a crawl the way it drifts says nothing: what lies before the nose holds it.
		if _rock_before(s, arena):
			s.set_meta("rock_holds", Defs.game_time())
		if Defs.game_time() - float(s.get_meta("rock_holds", -10.0)) < 0.6:
			s.jump_note = ROCK_NOTE
	if spd < 5.0:
		return
	var dir: Vector3 = s.velocity / spd
	var reach: float = spd * CRUISE_LOOKAHEAD
	var dt: float = s.get_physics_process_delta_time()
	spd = _goal_brake(s, arena, dir, spd)
	var near := []          # [sideways offset, room it needs] of every rock ahead
	var first := INF        # m to the nearest one in the way
	var what := "an asteroid"
	for rk in arena.rocks_near(s.global_position, int(s.system)):
		var rel: Vector3 = rk[0] - s.global_position
		var ahead: float = rel.dot(dir)
		if ahead <= 0.0 or ahead > reach + rk[1]:
			continue
		var side: Vector3 = rel - dir * ahead
		var clear: float = rk[1] + s.radius + 6.0
		if side.length() < clear + CRUISE_DODGE_FAR:
			near.append([side, clear])
		if side.length() < clear and maxf(ahead - rk[1] - s.radius, 1.0) < first:
			first = maxf(ahead - rk[1] - s.radius, 1.0)
			what = FindBody.word(arena, rk)
	var pace := 0.0   # what a ship in the way makes along our line
	if not arena.seat_taken(s.ship_id, "helm") and not "--old-ships-ahead" in OS.get_cmdline_user_args():
		for q in _ships_ahead(s, arena):
			near.append([q[0], q[1]])
			if (q[0] as Vector3).length() < q[1] and q[2] < first:
				first = q[2]
				pace = q[3]
				what = "a ship"
	if first == INF:
		return
	var most := maxf(first * CRUISE_ROCK_BRAKE + pace, Defs.ROCK_DAMAGE_SPEED * 0.8)
	if spd > most:
		s.velocity = dir * most
		spd = most
	if coasting:
		return
	# The shortest way out that is free of ALL rocks ahead: away from the
	# first one alone led into its neighbour (galaxy 57, a Dart at 166 m/s).
	var up: Vector3 = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.UP).normalized()
	var way := up
	var need := CRUISE_DODGE_FAR
	for k in 12:
		var u: Vector3 = up.rotated(dir, TAU * k / 12.0)
		var d := 0.0
		while d < need and near.any(func(r): return (r[0] - u * d).length() < r[1]):
			d += 4.0
		if d < need:
			need = d
			way = u
	s.velocity += way * CRUISE_DODGE_ACCEL * dt
	# Too close to swing round: shed speed too, harder the less time is left.
	var t := first / spd
	if t < 1.0 or CRUISE_DODGE_ACCEL * t * t * 0.5 < need:
		s.velocity -= dir * minf(CRUISE_DODGE_BRAKE, spd / maxf(t, 0.5)) * dt
	if most < ROCK_HOLDS:
		s.set_meta("rock_holds", Defs.game_time())
	s.jump_note = "Steering round " + what if most >= ROCK_HOLDS else ROCK_NOTE


## Cruising also never carries a ship into a star's heat, a gas giant, a
## lava world, a black hole or a jet (QA r8: four deaths on two seeds,
## cruising straight at the next jump point). It looks ahead along the
## velocity; when the line is blocked it bends toward the nearest clear
## heading, brakes if none is close, and pushes out if already inside.
const CRUISE_DANGER_LOOK := 4.0     # seconds ahead
const LAND_SPEED := 15.0            # m/s, cruise never comes down to a landing site slower than this
const CRUISE_DANGER_MIN := 600.0    # metres ahead at least
const BELT_LOOK_MAX := 6000.0       # metres of belt looked at ahead (perf)
const BELT_LOOK_STEP := 500.0       # spacing of the spheres strung along the path
const CRUISE_TURN := 1.6            # rad/s the velocity bends round a hazard


const CLIMB_MOST := 0.3   # share of the plane's height past which a way round goes sideways only
static func _cruise_hazards(s: Node, arena: Node) -> void:
	var ph = arena.get("galaxy")
	if ph == null:
		return
	if _cruise_lands(s, ph):
		return
	# The ship's own system (space-local: positions alone no longer say which).
	var zones: Array = ph.hazard_volumes(ph.ship_system(s))
	if str(s.tractor_on).begins_with("trap:"):   # not from the trap it tows itself
		var own: Vector3 = ph.phenomena.traps.world(s.tractor_on.trim_prefix("trap:"))
		zones = zones.filter(func(z): return z[2] != "antimatter" or (z[0] as Vector3).distance_to(own) > 1.0)
	var dt: float = s.get_physics_process_delta_time()
	var spd: float = s.velocity.length()
	if ph.belts and ph.belts.has_belt(ph.ship_system(s)):
		# Belt boulders ahead join the zones (cruise only; hand flight pays).
		var sys: int = ph.ship_system(s)
		var off: Vector3 = ph.system(sys).offset
		# Perf (space-big): one sphere round the whole look-ahead reached 25 km
		# at 12 km/s and made thousands of 1 km cells every tick (1-7 s
		# frames). Only boulders along the path matter: small spheres strung
		# along it, at most BELT_LOOK_MAX ahead (the path is checked again
		# each tick as the ship moves).
		var look: float = minf(maxf(spd * CRUISE_DANGER_LOOK, CRUISE_DANGER_MIN), BELT_LOOK_MAX)
		var near: Array = []
		if spd > 1.0:
			var fwd: Vector3 = s.velocity / spd
			var step: float = BELT_LOOK_STEP
			var seen := {}
			var d := 0.0
			while d <= look:
				for b in ph.belts.near(sys, s.global_position - off + fwd * d, step * 0.75 + s.radius):
					if not seen.has(b[3]):
						seen[b[3]] = true
						near.append(b)
				d += step
		if not near.is_empty():
			zones = zones.duplicate()
			for b in near:
				zones.append([off + b[0], float(b[1]) + s.radius * 0.5, "an asteroid"])
	var here: Array = ph.cruise_danger_at(s.global_position, zones, s.radius, ph.ship_system(s))
	if here.is_empty() and spd >= 5.0 and _cruise_sweep(s, ph, zones, spd, dt):
		return
	if not here.is_empty():
		# Inside: kill the inward motion and shove out.
		var out_dir: Vector3 = here[1]
		var inward: float = s.velocity.dot(out_dir)
		if inward < 0.0:
			s.velocity -= out_dir * inward
		s.velocity += out_dir * maxf(60.0, spd) * dt
		var sy: Dictionary = ph.system(ph.ship_system(s))
		var site: bool = LandingSites.all(sy).any(func(si): return LandingSites.over(sy, s.global_position - sy.offset, LandingSites.centre(sy, si)))
		s.jump_note = "Climbing from the landing site" if site else "DANGER: %s. Pulling out" % here[0]
		return
	if spd < 5.0:
		return
	var dir: Vector3 = s.velocity / spd
	var reach: float = maxf(spd * CRUISE_DANGER_LOOK, CRUISE_DANGER_MIN)
	var hit := _path_hit(ph, zones, s.global_position, dir, reach, s.radius, ph.ship_system(s))
	if hit < 0.0:
		return
	var what: Array = ph.cruise_danger_at(s.global_position + dir * hit, zones, s.radius + 60.0, ph.ship_system(s))
	var label: String = what[0] if not what.is_empty() else "danger"
	# Nearest clear heading: rings of 15..90 degrees round the current one.
	var side: Vector3 = dir.cross(Vector3.UP)
	if side.length() < 0.1:
		side = dir.cross(Vector3.RIGHT)
	side = side.normalized()
	var up: Vector3 = side.cross(dir).normalized()
	var best := Vector3.ZERO
	# Round a big star, not over it: a Dart was led up and up until the plane's
	# edge let go of its cruise, and stood there for good (blue variable, 24 Dec).
	var high: float = (s.global_position - ph.system(ph.ship_system(s)).offset).y
	var climb := signf(high) if absf(high) > ph.PLANE_H * GalaxyGen.radius_of(ph.system(ph.ship_system(s))) * CLIMB_MOST else 0.0
	var nose: Vector3 = -s.global_basis.z
	var rocky := label == "an asteroid"
	for deg in [15.0, 30.0, 45.0, 60.0, 90.0]:
		for k in 8:
			var a := TAU * k / 8.0
			var off: Vector3 = (side * cos(a) + up * sin(a) * 0.6).normalized()
			var cand: Vector3 = (dir * cos(deg_to_rad(deg)) + off * sin(deg_to_rad(deg))).normalized()
			if cand.y * climb > 0.05:
				continue
			# Among boulders: the clear heading nearest to where the nose points. The
			# first one found was always the same side, so boulder after boulder
			# turned a Dart along the rock ring, 25 km off its way (24 Dec).
			if best != Vector3.ZERO and cand.dot(nose) <= best.dot(nose):
				continue
			if _path_hit(ph, zones, s.global_position, cand, reach, s.radius, ph.ship_system(s)) < 0.0:
				best = cand
				if not rocky:
					break
		if best != Vector3.ZERO:
			break
	if best != Vector3.ZERO:
		var turn := minf(1.0, CRUISE_TURN * dt / maxf(dir.angle_to(best), 0.01))
		var v: Vector3 = dir.slerp(best, turn).normalized() * spd
		# Close: slide along the hazard at full speed instead of braking
		# (QA r9: a gas giant detour crawled at 49 m/s while the pilot kept
		# thrusting at the gate through it). Drop only the motion into it.
		if hit < spd * 1.5 and not what.is_empty():
			var n: Vector3 = what[1]
			var into: float = v.dot(n)
			if into < 0.0:
				v = (v - n * into).normalized() * spd
				# Flying nearly straight at it, what is left points anywhere:
				# one boulder threw a Dart straight down out of the system at
				# 9 km/s. Never turn further than the clear heading found.
				if dir.angle_to(v) > dir.angle_to(best):
					v = best * spd
		if v.y * climb > 0.0 and absf(v.y) < spd * 0.9:
			v = Vector3(v.x, 0.0, v.z).normalized() * spd
		s.velocity = v
		s.set_meta("cruise_detour", [best, Engine.get_physics_frames()])
	else:
		# Boxed in: brake.
		s.velocity *= maxf(0.0, 1.0 - 1.5 * dt)
	s.jump_note = "Steering round %s" % label


## On the way down to a landing site the ground is where the pilot wants to go:
## cruise does not steer round it, it slows down with the height left (art 24
## Dec: on a big world it threw a Vanguard 9 km away from the site).
static func _cruise_lands(s: Node, ph) -> bool:
	var sy: Dictionary = ph.system(ph.ship_system(s))
	var spd: float = s.velocity.length()
	for si in LandingSites.all(sy):
		var local: Vector3 = s.global_position - sy.offset
		var down: float = s.velocity.dot(-(si.up as Vector3))
		if down < spd * 0.5 or not LandingSites.over(sy, local, LandingSites.centre(sy, si)):
			continue
		var height: float = (local - (si.pos as Vector3)).dot(si.up) - s.radius
		var most: float = maxf(LAND_SPEED, height * 0.2)
		if spd > most:
			s.velocity = s.velocity * (maxf(most, spd * (1.0 - 3.0 * s.get_physics_process_delta_time())) / spd)
		s.jump_note = "Slowing down for the landing site"
		return true
	return false


## Cruise also keeps out of where a jet WILL be (vision 23 Dec): the check
## above sees the jet where it stands now, but it sweeps sideways faster than
## many ships fly. When this course meets it within CRUISE_SWEEP_LOOK s, the
## velocity bends to the nearest heading that does not. True = steering.
const CRUISE_SWEEP_LOOK := 12.0
static func _cruise_sweep(s: Node, ph, zones: Array, spd: float, dt: float) -> bool:
	var sy: Dictionary = ph.system(ph.ship_system(s))
	if ph.phenomena == null or not "jets" in ph.phenomena.effects(sy) or "--sweep-no-steer" in OS.get_cmdline_user_args():
		return false
	var local: Vector3 = s.global_position - sy.offset
	var now: float = ph.phenomena.clock()
	var extra: float = Phenomena.JET_RADIUS * 3.0   # clear of the hot sheath too
	if SweepWarn.next_hit(sy, local, s.velocity, s.radius, now, CRUISE_SWEEP_LOOK, extra).is_empty():
		return false
	var dir: Vector3 = s.velocity / spd
	var side: Vector3 = dir.cross(Vector3.UP)
	if side.length() < 0.1:
		side = dir.cross(Vector3.RIGHT)
	side = side.normalized()
	var up: Vector3 = side.cross(dir).normalized()
	var reach: float = maxf(spd * CRUISE_DANGER_LOOK, CRUISE_DANGER_MIN)
	for deg in [6.0, 12.0, 25.0, 45.0, 75.0, 110.0]:
		for k in 8:
			var a := TAU * k / 8.0
			var cand: Vector3 = (dir * cos(deg_to_rad(deg)) + (side * cos(a) + up * sin(a)) * sin(deg_to_rad(deg))).normalized()
			if SweepWarn.next_hit(sy, local, cand * spd, s.radius, now, CRUISE_SWEEP_LOOK, extra).is_empty() \
					and _path_hit(ph, zones, s.global_position, cand, reach, s.radius, ph.ship_system(s)) < 0.0:
				s.velocity = dir.slerp(cand, minf(1.0, CRUISE_TURN * dt / maxf(dir.angle_to(cand), 0.01))).normalized() * spd
				s.set_meta("cruise_detour", [cand, Engine.get_physics_frames()])
				s.jump_note = "Steering clear of a jet's path"
				return true
	return false


## Distance along dir to the first dangerous point (sampled), or -1.
static func _path_hit(ph, zones: Array, from: Vector3, dir: Vector3, reach: float, r: float, sys := -1) -> float:
	# Bodies exactly: eight looks along 12 km step over a pulsar 700 m wide, and
	# a ship that only held Shift flew into it (24 Dec). Boulders and jets by looks.
	var first := INF
	for z in zones:
		if z[2] == "an asteroid":
			continue
		var rel: Vector3 = z[0] - from
		var along := rel.dot(dir)
		var wide := float(z[1]) + r + 60.0
		var off := (rel - dir * along).length()
		if along > 0.0 and off < wide:
			var d := maxf(along - sqrt(wide * wide - off * off), 0.0) + 5.0
			if d <= reach:
				first = minf(first, d)
	var n := 8
	for i in range(1, n + 1):
		var d := reach * i / n
		if d >= first:
			break
		if not ph.cruise_danger_at(from + dir * d, zones, r + 60.0, sys).is_empty():
			return d
	return first if first < INF else -1.0


## The one at the helm pressed for a jump that cannot be: it sounds refused to them alone.
static func _jump_refused(s: Node, arena: Node) -> void:
	for p in arena.crew:
		if int(arena.crew[p].get("ship", 0)) == s.ship_id and arena.crew[p].get("seat", "") == "helm":
			arena.press_heard(p)


## Emergency jump (disengage): the helm's emergency key starts a slow charge
## anywhere toward the lane the nose faces; pressing it again (or Space)
## cancels. The galaxy decides where it is allowed and where it goes.
static func _step_emergency_press(s: Node, inp: Dictionary, arena: Node) -> void:
	if not inp.has("ejump"):
		return
	var ej: int = inp.ejump
	if not s.has_meta("ejump_seen"):
		s.set_meta("ejump_seen", ej)
		return
	if ej == int(s.get_meta("ejump_seen")):
		return
	s.set_meta("ejump_seen", ej)
	if s.jump_charge > 0.0:
		s.jump_charge = 0.0
		s.jump_note = "JUMP CANCELLED"
		s.set_meta("note_cancel_t", arena._time)
		s.remove_meta("jump_emergency")
		s.remove_meta("lone_warn")
		return
	var g = arena.get("galaxy")
	if g == null or not g.has_method("emergency_allowed"):
		s.jump_note = "Emergency jumps need a galaxy to jump in"
		return
	var why: String = g.emergency_allowed(s)
	if why == "":
		why = can_jump_size(s)
	if why != "":
		s.jump_note = why
		_jump_refused(s, arena)
		return
	s.jump_target = g.emergency_target(s)
	s.set_meta("jump_emergency", true)
	s.set_meta("ej_drive_hp", _drive_hp(s))
	s.set_meta("jump_need", emergency_secs(s, arena))
	s.jump_charge = 0.001
	s.jump_kind = 2
	s.jump_note = ""
	arena.log_event("emergency_jump_charge", {"ship": s.display_name(), "team": s.team, "to": s.jump_target})
	if arena.has_method("_warn_team"):
		arena._warn_team(s.team, "EMERGENCY JUMP", "charging %d s. A hit on the jump drive or a tractor stops it" % int(emergency_secs(s, arena)))


## Host, each tick while an emergency charge runs: false = it did not
## progress this tick (paused or lost). "Easily stopped" (G): a hit on the
## drive loses it, a tether (tractor, docking spike) loses it, a stunned helm
## pauses it.
static func _step_emergency_charge(s: Node, arena: Node) -> bool:
	var lost := ""
	if _drive_hp(s) < float(s.get_meta("ej_drive_hp", 0.0)) - 0.01:
		lost = "the jump drive was hit"
	var g = arena.get("galaxy")
	if lost == "" and g != null and g.has_method("tethered") and g.tethered(s) != "":
		lost = g.tethered(s)
	if lost == "":
		lost = held_by(s, arena)
	if lost != "":
		s.jump_charge = 0.0
		s.remove_meta("jump_emergency")
		s.remove_meta("ej_drive_hp")
		s.jump_note = JumpPlate.LOST + lost
		s.set_meta("jump_stopped", [Defs.game_time(), lost])   # the crew's line tells the others (CrewLine)
		arena.log_event("emergency_jump_lost", {"ship": s.display_name(), "why": lost})
		return false
	if stunned(s, "helm"):
		s.jump_note = "Emergency jump paused: helm stunned"
		return false
	return true


static func _drive_hp(s: Node) -> float:
	var t := 0.0
	for i in s.types.size():
		if int(Defs.MODULES[s.types[i]].get("jump", 0)) > 0:
			t += maxf(s.hp[i], 0.0)
	return t


## "Fly to a jump point (X, N km)" is set when Space is pressed far from a
## gate: keep its gate and distance live until it no longer applies (QA r14:
## it still said 201.5 km with the gate 4.4 km ahead; one value, one source).
static func refresh_jump_note(s: Node, arena: Node) -> void:
	if not str(s.jump_note).begins_with("Fly to a jump point") or not arena.has_method("jump_allowed"):
		return
	var why: String = arena.jump_allowed(s)
	s.jump_note = why if why.begins_with("Fly to a jump point") else ""


## How long an emergency jump charges for this ship now: longer without fuel.
## One source for the rule and every line that names the time.
static func emergency_secs(s: Node, arena: Node) -> float:
	var fuel_ok: bool = not arena.has_method("jump_fuel_ok") or arena.jump_fuel_ok(s)
	return Defs.EMERGENCY_CHARGE if fuel_ok else maxf(Defs.EMERGENCY_CHARGE, Defs.JUMP_CHARGE_NO_FUEL)


## The gate's own jump, begun now: longer under fire, longest with a dry tank.
static func gate_secs(s: Node, arena: Node) -> float:
	var secs: float = Defs.JUMP_CHARGE if not arena.has_method("jump_fuel_ok") or arena.jump_fuel_ok(s) else Defs.JUMP_CHARGE_NO_FUEL
	return maxf(secs, Defs.JUMP_CHARGE_UNDER_FIRE) if s.last_hit > Defs.game_time() - 5.0 else secs


## The same for the key rows, with the reason when it is the long one (vision, 29 Dec:
## 60 s stood there beside a lesson that says 25).
static func emergency_words(s: Node, arena: Node, stopped := true) -> String:
	var secs := emergency_secs(s, arena)
	return "(%d s%s%s)" % [int(secs), ": jump tank empty" if secs > Defs.EMERGENCY_CHARGE else "", ", can be stopped" if stopped else ""]


static func can_jump_size(s: Node) -> String:
	var reach := 0
	for i in s.types.size():
		if s.hp[i] > 0.0 and not disabled(s, i):
			reach = maxi(reach, int(Defs.MODULES[s.types[i]].get("jump", 0)))
	if reach == 0:
		return "No working jump drive"
	if s.types.size() > reach:
		return "Jump drive S moves %d parts at most (ship has %d): fit a Jump drive L" % [reach, s.types.size()]
	return ""


## One cruise state (v0.15): off -> charging (held CRUISE_CHARGE s, no boost)
## -> on (boost; galaxy.cruise_mult ramps the pulse) -> cooling on release
## (CombatShip._cruise_bleed brings speed back to normal). Each new cruise
## starts from charging with the pulse at zero, so taps bank nothing.
## Does Shift boost (fight) rather than cruise? ONE rule for the key, the
## cruise lock and the HUD: always in arenas without a galaxy (Skirmish,
## Test Lab: cruise needs a galaxy); in a galaxy when weapons' in_fight
## (enemy within FIGHT_RANGE, our hits/shots in FIGHT_MEMORY) or
## galaxy.in_fight (a real foe detected within CRUISE_BLOCK_RANGE, hit in
## 3 s) says so, plus FIGHT_LINGER s so the line does not flicker.
const FIGHT_LINGER := 2.0
static func _fight_why(s: Node, arena: Node) -> String:
	var now := Defs.game_time()
	var out := ""
	if now - float(s.get_meta("foe_hit_t", -100.0)) < Defs.FIGHT_MEMORY: out += "foe_hit "
	if now - float(s.get_meta("last_fire", -100.0)) < Defs.FIGHT_MEMORY and _aims_at_foe(s, arena): out += "last_fire "
	for id in arena.ships:
		var o = arena.ships[id]
		if o.alive and fight_foe(s, o) and not Cloak.hides(o, s.team) and o.global_position.distance_to(s.global_position) < Defs.FIGHT_RANGE and not spent_base(o):
			out += "near:%s/t%d " % [o.display_name(), o.team]
	var g = arena.get("galaxy")
	if g and g.in_fight(s): out += "galaxy "
	if out == "" and now < float(s.get_meta("fight_until", -1.0)):
		out = "linger %.1f s " % (float(s.get_meta("fight_until", -1.0)) - now)   # FIGHT_LINGER after a cause
	return out


static func shift_fight(s: Node, arena: Node) -> bool:
	var g = arena.get("galaxy")
	if g == null:
		return true
	var now := Defs.game_time()
	if in_fight(s, arena, true) or (g.has_method("in_fight") and g.in_fight(s)):
		s.set_meta("fight_until", now + FIGHT_LINGER)
	return now < float(s.get_meta("fight_until", -1.0))


## Shift's job is chosen when it goes down and kept until it is let go: a
## fight that starts under a held Shift never silently turns a running
## cruise into a boost (vision), nor a boost into a cruise when it ends.
## That choice is also the CRUISE_FIGHT_LOCK: a cruise only starts from a
## press made outside a fight.
static func shift_boosts(s: Node, arena: Node, held: bool) -> bool:
	if held and s.get_meta("shift_was_held", false):
		# A held boost ends with the fight (QA r14: a Shift held from a fight
		# into calm space boosted for 150 s and cruise never came; bots hold
		# their cruise input the same way). A held cruise stays a cruise.
		if s.shift_boost and not shift_fight(s, arena):
			return false
		return s.shift_boost
	s.set_meta("shift_was_held", held)
	return shift_fight(s, arena) if (Defs.CRUISE_FIGHT_LOCK or arena.get("galaxy") == null) else false


static func _step_cruise(s: Node, want: bool, delta: float, arena: Node) -> void:
	var st: int = s.cruise_state
	# Cruise can't START inside a fight: shift_boosts latches Shift to boost
	# then, so want stays false (one rule, Defs.CRUISE_FIGHT_LOCK).
	if want:
		if st == 0 or st == 3:
			st = 1
			s.set_meta("cruise_t", 0.0)
		if st == 1:
			var t: float = float(s.get_meta("cruise_t", 0.0)) + delta
			s.set_meta("cruise_t", t)
			if t >= Defs.CRUISE_CHARGE:
				st = 2
	elif st == 1 or st == 2:
		st = 3
		s.cruise_cap = -1.0
	if st != 2:
		s.set_meta("pulse_t", 0.0)   # galaxy.cruise_mult only runs while cruising
	if st == 2 and s.cruise_state != 2:
		s.set_meta("cruise_from", s.global_position)
	s.cruise_state = st
	s.cruise = st == 2


## Dust (QA R17, vision provisional): cruise never carries a ship into grit.
## Dust ahead within the brake distance drops the cruise and brakes to just
## under grit speed; inside dust a cruise will not start. Hand flight above
## Phenomena.GRIT_SPEED stays possible and hurts (grit builds over seconds).
## Returns true when the cruise key must count as let go.
const DUST_NOTE := "CRUISE STOPPED: dust ahead. Clear way: follow the arrow"   # notice voice (clarity)
const DUST_SAFE := 36.0           # brake target, m/s (under Phenomena.GRIT_SPEED)
const DUST_BRAKE := 2.5           # per second (exponential): 900 m/s to 36 in ~1.3 s
const DUST_LOOK := 0.9            # s of flight checked ahead (at least DUST_LOOK_MIN)
const DUST_HOLD := 1.5           # s clear of dust before the drop-out lets go
const DUST_LOOK_MIN := 2500.0  # a cruise from rest gets fast within this
## The same before a strange star's wind for a ship without a raised shield (vision,
## 29 Dec): who only holds the cruise key is never carried into it.
const WIND_NOTE := "CRUISE STOPPED: strange wind ahead, no shield up. Clear way: follow the arrow"
const WIND_IN := "NO CRUISE IN THE STRANGE WIND: raise a shield"
static func dust_note() -> String:
	return DUST_NOTE
static func is_dust_note(n: String) -> bool:
	return n == DUST_NOTE or is_wind_note(n)
static func is_wind_note(n: String) -> bool:
	return n == WIND_NOTE or n == WIND_IN
static func wind_ahead(g, s: Node) -> int:
	# As dust_ahead. 2 only for a cruise that would start in it: one that runs goes on, stopping there would kill.
	var sys: Dictionary = g.system(g.ship_system(s))
	var r: float = GalaxyGen.strange_wind(sys)
	if r <= 0.0 or not StrangeWarn.bare(s):
		return 0
	var local: Vector3 = s.global_position - sys.offset
	if local.length() < r:
		return 2 if s.cruise_state != 2 and not s.has_meta("dust_brake") else 0
	var spd: float = s.velocity.length()
	var dir: Vector3 = s.velocity / spd if spd > DUST_SAFE + 4.0 else -s.global_basis.z
	var look: float = maxf(spd * DUST_LOOK, DUST_LOOK_MIN) + spd / DUST_BRAKE
	return 1 if Geometry3D.get_closest_point_to_segment(Vector3.ZERO, local, local + dir * look).length() < r else 0
static func dust_ahead(g, s: Node, t: float) -> int:
	# 0 clear, 1 dust within the brake distance ahead, 2 inside dust.
	var sys: Dictionary = g.system(g.ship_system(s))
	var local: Vector3 = s.global_position - sys.offset
	if Phenomena.grit_at(sys, local, t):
		return 2
	var spd: float = s.velocity.length()
	# Slow (under the brake target, about to start a cruise): look along the nose, not the drift (a stopped ship drifts on toward the dust it just avoided), since a cruise
	# from rest reaches hundreds of m/s within DUST_LOOK_MIN.
	var dir: Vector3 = s.velocity / spd if spd > DUST_SAFE + 4.0 else -s.global_basis.z
	var look: float = maxf(spd * DUST_LOOK, DUST_LOOK_MIN) + spd / DUST_BRAKE
	var n := clampi(int(look / 400.0), 4, 24)
	for i in range(1, n + 1):
		if Phenomena.grit_at(sys, local + dir * look * i / n, t):
			return 1
	return 0
static func _step_dust(s: Node, arena: Node, held: bool, delta: float) -> bool:
	var g = arena.get("galaxy")
	if g == null or not g.has_method("ship_system"):
		return false
	var t: float = g.phenomena.clock() if g.get("phenomena") else 0.0
	var moving: bool = s.cruise_state in [1, 2] or s.has_meta("dust_brake")
	if not held and not moving:
		if is_dust_note(s.jump_note):
			s.jump_note = ""
		return false
	var d := dust_ahead(g, s, t) if g.get("phenomena") == null or not g.phenomena.carried(s) else 0   # on a cosmic string or slung, dust does not stop it
	var note := dust_note()
	if d == 0 and g.get("phenomena") != null:
		d = wind_ahead(g, s)
		if d != 0 or is_wind_note(s.jump_note):
			note = WIND_IN if d == 2 else WIND_NOTE
	var now: float = arena._time
	if d != 0:
		s.set_meta("dust_seen", now)
	elif now - float(s.get_meta("dust_seen", -100.0)) > DUST_HOLD:
		# Clear for DUST_HOLD s (turned away, or past it): cruise may go again.
		s.remove_meta("dust_brake")
		if is_dust_note(s.jump_note) and not held:
			s.jump_note = ""
		return false
	if s.cruise_state == 2:
		s.cruise_state = 3
		s.cruise = false
		s.cruise_cap = -1.0
		s.set_meta("pulse_t", 0.0)
		s.set_meta("dust_brake", true)
		if arena.has_method("log_event"):
			arena.log_event("dust_stop", {"ship": s.display_name()})
	elif s.cruise_state == 1:
		s.cruise_state = 0   # a charge toward dust never completes
	if s.has_meta("dust_brake"):
		var spd: float = s.velocity.length()
		if spd > DUST_SAFE:
			s.velocity *= maxf(DUST_SAFE / spd, exp(-DUST_BRAKE * delta))
		elif d == 0:
			s.remove_meta("dust_brake")
	if s.jump_note == "" or is_dust_note(s.jump_note) or s.jump_note.begins_with("Steering") or s.jump_note.begins_with("DANGER"):
		s.jump_note = note
	return true


## System edge (vision, provisional): open space, but told past
## Galaxy.EDGE_WARN radii and no outward cruise past EDGE_STOP (inward works).
const EDGE_NOTE := "LEAVING %s: nothing out here. Turn back toward the star"   # notice voice (clarity)
const PLANE_NOTE := "LEAVING THE PLANE: nothing %s here. Turn back %s"   # notice voice (clarity), [up/down, down/up]
static func plane_note(up: bool) -> String:
	return PLANE_NOTE % (["up", "down"] if up else ["down", "up"])
static func _step_edge(s: Node, arena: Node) -> void:
	var g = arena.get("galaxy")
	if g == null or not g.has_method("edge_state"):
		return
	var e: Array = g.edge_state(s)
	var k: float = e[0]
	var out: Vector3 = e[1]
	var name: String = str(g.system(g.ship_system(s)).get("name", "the system")).to_upper()
	var plane: bool = e.size() > 2 and e[2]
	var note := plane_note(out.y > 0.0) if plane else EDGE_NOTE % name
	# Any other edge note (rim, plane, other side) gives way to this one.
	for other in [EDGE_NOTE % name, plane_note(true), plane_note(false)]:
		if other != note and s.jump_note == other:
			s.jump_note = ""
	if k > g.EDGE_WARN:
		if s.jump_note == "" or s.jump_note == note:
			s.jump_note = note
	elif s.jump_note == note and k < g.EDGE_WARN - 0.05:
		s.jump_note = ""
	var nose: Vector3 = -s.global_basis.z
	var outward: bool = nose.dot(out) > 0.0 or s.velocity.dot(out) > 0.0 and nose.dot(out) > -0.2
	if k > g.EDGE_STOP and outward:
		s.set_meta("edge_block", true)
	elif s.has_meta("edge_block"):
		s.remove_meta("edge_block")


static func _step_jump(s: Node, delta: float, arena: Node) -> void:
	var inp: Dictionary = s.inputs.get("helm", {})
	if stunned(s, "helm"):
		inp = {}
	var press: int = inp.get("jump", s._jump_seen)
	var held: bool = inp.get("cruise", false)
	# One key, two jobs by situation (v0.15): Shift boosts in a fight and
	# cruises outside one. combat_ship._step_boost reads shift_boost.
	s.shift_boost = shift_boosts(s, arena, held)
	if OS.get_environment("SHIFT_DEBUG") != "" and held and Engine.get_physics_frames() % 20 == 0:
		print("[shift] ", s.display_name(), " boost=", s.shift_boost, " st=", s.cruise_state, " jc=", s.jump_charge, " why=", _fight_why(s, arena))
	if s.shift_boost:
		held = false
	_step_emergency_press(s, inp, arena)
	if press != s._jump_seen:
		s._jump_seen = press
		if s.jump_charge > 0.0:
			s.jump_charge = 0.0
			s.jump_note = "JUMP CANCELLED"
			s.set_meta("note_cancel_t", arena._time)
			s.remove_meta("lone_warn")
			s.remove_meta("jump_emergency")
		else:
			var why := ""
			if arena.has_method("jump_allowed"):
				why = arena.jump_allowed(s)
			if why == "":
				why = can_jump_size(s)
			if why == "":
				s.jump_charge = 0.001
				s.jump_kind = 1
				s.set_meta("jump_need", Defs.JUMP_CHARGE if (not arena.has_method("jump_fuel_ok") or arena.jump_fuel_ok(s)) else Defs.JUMP_CHARGE_NO_FUEL)
				s.jump_note = ""
				arena.log_event("jump_charge", {"ship": s.display_name()})
			else:
				s.jump_note = why
				_jump_refused(s, arena)
	refresh_jump_note(s, arena)
	_step_edge(s, arena)
	if held and s.has_meta("edge_block"):
		held = false   # past the edge: cruise will not carry you further out
	if _step_dust(s, arena, held, delta):
		held = false   # dust ahead or around: cruise drops out / will not start
	_step_cruise(s, held and s.jump_charge <= 0.0, delta, arena)
	if s.jump_charge <= 0.0 and s.jump_kind != 0:
		s.jump_kind = 0   # cancelled, lost or jumped (sound)
	# "JUMP CANCELLED" is news for 3 s, and never once a cruise starts.
	if s.jump_note == "JUMP CANCELLED" and (s.cruise_state in [1, 2] or arena._time - float(s.get_meta("note_cancel_t", -100.0)) > 3.0):
		s.jump_note = ""
	if s.cruise:
		if s.jump_note.begins_with("Steering") or s.jump_note.begins_with("DANGER") or s.jump_note == ROCK_NOTE:
			s.jump_note = ""
		_cruise_avoid(s, arena)
		_cruise_hazards(s, arena)
		if arena.get("galaxy") and arena.galaxy.phenomena:
			arena.galaxy.phenomena.ride_string(s, delta)
	elif s.cruise_state == 3:
		_cruise_avoid(s, arena, true)
	if s.jump_charge <= 0.0:
		return
	var size_ok := can_jump_size(s)
	if size_ok != "":
		s.jump_charge = 0.0
		s.jump_note = "Jump lost: " + size_ok
		return
	if s.has_meta("jump_emergency") and not _step_emergency_charge(s, arena):
		return
	var need: float = s.get_meta("jump_need", Defs.JUMP_CHARGE)
	# While charging, jump_note says why it is slow (QA r4: a 60 s no-fuel
	# charge looked like a stall at 49%).
	var why_slow := ""
	if s.has_meta("jump_emergency"):
		why_slow = "EMERGENCY JUMP to %s" % arena.galaxy.system(s.jump_target).name if arena.get("galaxy") else "EMERGENCY JUMP"
		if need >= Defs.JUMP_CHARGE_NO_FUEL:
			why_slow += " (jump tank empty: slow)"
	elif need > Defs.JUMP_CHARGE:
		why_slow = "jump tank empty: this jump takes %d s" % roundi(need)   # in the store's words, whose line rests (vision, 24 Dec)
	if s.last_hit > Defs.game_time() - 5.0 and Defs.JUMP_CHARGE_UNDER_FIRE > need:
		need = Defs.JUMP_CHARGE_UNDER_FIRE
		why_slow = "UNDER FIRE: slow charge"
	s.jump_charge += delta / need
	# Galaxy: a jump into a lone black hole warns the crew three times
	# (galaxy-variety). Same hook the galaxy's own fallback jump uses.
	var g = arena.get("galaxy")
	if g != null and g.has_method("_lone_hole_warnings"):
		var lw: Dictionary = s.get_meta("lone_warn", {"warned": 0})
		lw["t"] = (1.0 - s.jump_charge) * need
		lw["total"] = need
		lw["to"] = s.jump_target
		g._lone_hole_warnings(s, lw)
		s.set_meta("lone_warn", lw)
	var note := "" if why_slow == "" else "%s, %d s left" % [why_slow, ceili((1.0 - s.jump_charge) * need)]
	if s.jump_note != note:
		s.jump_note = note
	if s.jump_charge >= 1.0:
		s.jump_charge = 0.0
		s.jump_note = ""   # QA r6: "0 s left" stayed after the jump
		s.remove_meta("lone_warn")
		var from: Vector3 = s.global_position
		s.remove_meta("ej_drive_hp")
		Cloak.end(s, arena, "the ship jumped")
		arena.sys_fx.rpc(Fx.JUMP_OUT, [from, s.radius])
		if arena.has_method("on_jump"):
			arena.on_jump(s, s.jump_target)
		else:
			s.global_position += -s.global_basis.z * Defs.JUMP_FAKE_DISTANCE
		if s.tractor_on != "":
			s.tractor_on = ""
		arena.sys_fx.rpc(Fx.JUMP_IN, [s.global_position, s.radius])
		arena.log_event("jump", {"ship": s.display_name()})


# --- Messages -------------------------------------------------------------------------------

## both = the crew it happens to reads it too. OFF words are for the shooter's
## side: the hit crew has them on its ship bar, gun bar and STUNNED line.
static func _label(arena: Node, at: Vector3, text: String, p: Dictionary) -> void:
	arena.sys_fx.rpc(Fx.LABEL, [at, text, p.owner, p.team, p.seat])


static func _label_to_crew(arena: Node, s: Node, text: String, but: Array = []) -> void:
	for peer in arena.crew:
		var c: Dictionary = arena.crew[peer]
		if not peer in but and (c.ship == s.ship_id or c.walk == s.ship_id) and peer < 900:
			if peer == arena.multiplayer.get_unique_id():
				client_fx(arena, Fx.NOTICE, [text])
			else:
				arena.sys_fx.rpc_id(peer, Fx.NOTICE, [text])


## The people at one seat of the ship. Bots have no screen: with a bot there,
## nobody is told. Returns who was told (guard).
static func _label_to_seat(arena: Node, s: Node, seat: String, text: String) -> Array:
	var told := []
	for peer in arena.crew:
		var c: Dictionary = arena.crew[peer]
		if c.get("ship", 0) == s.ship_id and c.get("seat", "") == seat and peer < 900:
			told.append(peer)
			if peer == arena.multiplayer.get_unique_id():
				client_fx(arena, Fx.NOTICE, [text])
			else:
				arena.sys_fx.rpc_id(peer, Fx.NOTICE, [text])
	return told


## A tractor pressed at nothing, or at a ship it cannot catch: the dry click of a refused
## shot, for those who pressed (vision, 29 Dec).
static func _press_empty(arena: Node, told: Array) -> void:
	for peer: int in told:
		arena.press_heard(peer, arena.EMPTY)


# --- Client visuals -------------------------------------------------------------------------

static func client_fx(arena: Node, kind: int, data: Array) -> void:
	if kind == Fx.HOOK_FREE:
		# Every peer (art listens): ship id, launcher point, bite point, HookFree.
		arena.hook_freed.emit(int(data[0]), data[1], data[2], int(data[3]))
		return
	if kind == Fx.ROCK_MOVE:
		var k: int = data[0]
		if k < arena.rocks.size():
			arena.rocks[k][0] = data[1]
			if k < arena.rock_nodes.size() and is_instance_valid(arena.rock_nodes[k]):
				arena.rock_nodes[k].position = data[1]
		return
	if DisplayServer.get_name() == "headless":
		return
	match kind:
		Fx.GROUND:
			var grinds = arena.ships.get(data[0])
			if grinds != null:
				GrinderArt.bite(grinds, data[1], arena._fx_root)
		Fx.NOTICE:
			if arena.controller:
				arena.controller._show_notice(data[0])
		Fx.BEAM:
			_draw_halberd(arena, data)
		Fx.EMP_BURST:
			var hit_ship = arena.ships.get(data[0])
			if hit_ship != null:   # the ring rides along with the ship it switches off
				ArtFx.ring_wave(hit_ship, data[1], data[2], 1.0)
				if data[3]:   # stun EMP: a second ring says there is more to it
					ArtFx.ring_wave(hit_ship, data[1], data[2], 1.0, false, 0.4)
		Fx.WARD_POP:
			var home = arena.ships.get(data[1])
			if home != null:
				ArtFx.ward_dome(arena._fx_root, home, data[0], Clarity.glow(home.team))
		Fx.ION_HIT:
			var ion_ship = arena.ships.get(data[0])
			if ion_ship != null:
				ArtFx.ring_wave(ion_ship, data[1], 1.1 * Unit.CELL, 0.45, true)
		Fx.HACK_ON:
			pass   # HackFx lights the cables up; the part itself may lie deep inside
		Fx.JUMP_OUT, Fx.JUMP_IN:
			arena._flash(data[0], Color(0.85, 0.8, 1.0, 0.7), data[1] * 1.6, 0.8)
			arena._flash(data[0], Color(1, 1, 1, 0.9), data[1] * 0.6, 0.3)
			if arena.has_method("_jump_fx_sound"):
				arena._jump_fx_sound(kind == Fx.JUMP_OUT, data[0])
		Fx.CHARGE:
			TouchFx.blast(arena, data[0], data[1])
		Fx.ANTIMATTER:
			WarheadArt.blast(arena, data[0], data[1], data[2], data[3])
			WarheadSound.blast(arena, data[0], data[1], data[2], data[3], data[4])
		Fx.RAM:
			TouchFx.gouge(arena, data[0], data[1], arena.ships.get(int(data[2])), int(data[3]), data[4])
		Fx.DEFUSED:
			if arena.ships.get(int(data[0])) != null and arena.has_method("charge_defused_heard"):
				arena.charge_defused_heard(arena.ships[int(data[0])], int(data[1]), data[2])
		Fx.BLAST:
			arena._flash(data[0], Color(1.0, 0.65, 0.25, 0.85), data[1], 0.7)
			arena._flash(data[0], Color(1.0, 0.95, 0.8, 0.95), data[1] * 0.45, 0.3)
		Fx.LABEL:
			var rel: int = arena.relation(data[2], data[3], data[4])
			var me_team: int = arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("team", -1)
			# Shown to the shooter's side and to the ship it happened to.
			var target_side: bool = me_team >= 0 and me_team != data[3]
			if rel in [arena.REL_ME, arena.REL_CREW, arena.REL_ALLY] or target_side or me_team < 0:
				# A stopped bomb, a torn off probe: good news for one side, no shooter's colour.
				var col: Color = Color.WHITE if data[1] in ["BOMB STOPPED", "PROBE TORN OFF", WORN_OUT, Clarity.THROWN_OFF] else arena.shot_color(rel, data[3])
				var hw = arena.controller.hit_words if arena.controller else null
				if hw and not Clarity.walking:
					hw.add(data[0], data[1], col)   # beside the ship, never on it
				else:
					arena._float_text(data[0], str(data[1]).replace("\n", " · "), col, 0.7)


static func _draw_halberd(arena: Node, data: Array) -> void:
	var s = arena.ships.get(data[0])
	if s == null:
		return
	var i: int = data[1]
	var a: Vector3 = data[2]
	var b: Vector3 = data[3]
	var time: float = data[4]
	arena.halberd_heard(s, i, data[5], a, b, time, data[9])
	var rel: int = arena.relation(s.ship_id, s.team, s.seat_of[i])
	var col: Color = arena.shot_color(rel, s.team)
	CutBeams.halberd(arena, s, i, a, b, time, arena.ships.get(int(data[5])), data[6], data[7], data[8], col)


## A glowing cylinder (unit length along its local Y).
static func _beam_mesh(col: Color, radius: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 1.0
	cm.radial_segments = 8
	cm.rings = 1
	m.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 4.0
	m.material_override = mat
	return m


static func place_beam(m: Node3D, from: Vector3, to: Vector3) -> void:
	var d := to - from
	var l := d.length()
	if l < 0.01:
		m.visible = false
		return
	m.visible = true
	var y := d / l
	var x := y.cross(Vector3.UP if absf(y.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	m.global_transform = Transform3D(Basis(x, y * l, z), (from + to) * 0.5)
