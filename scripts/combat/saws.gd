class_name Saws
extends RefCounted
## Saw arm (vision 24 Dec, specs/weapons-wave3-plan.md): a disc on a 6 m arm in
## front of the part. While the pilot holds G it turns, and it eats the enemy
## part it touches, armour and all, straight through a raised shield: the disc
## is inside it by then. The disc is 8 m across (SawArt.R): its outer teeth scrape,
## its middle eats. It bites, so two slow ships stay together; a boost
## tears free. No shots, no ammunition, useless beyond its arm.
##   - Beaten by: shooting the arm, boosting away, staying off its bow.
## Host decides (step); ship.saws is synced: [part, ship id or 0, its part, ...]
## for every arm that turns.

const BOT := preload("res://scripts/combat/bot.gd")
const REACH := 3           # cells from the part's front to the disc's middle (6 m)
const TOUCH := 1.9         # cells round the disc's middle that count as touched: just inside the teeth (SawArt.R)
const BITE := 1.0          # cells: this deep it eats in full and holds the other hull; farther out the teeth only scrape
const SCRAPE := 0.2        # share of the damage a scrape does
const EAT := 120.0         # damage per second
const BEAT := 0.25         # s between two bites
const PULL := 0.6          # s of boosting away from the arm that pull the disc out, at the price of the part it is in (vision 24 Dec)
const PLAIN := 0.25        # so much slower without a boost to give
static var OFF := 14.0           # m/s that throws each of the two hulls back then
static var FREE := 4.0          # s in which that saw cannot bite the same ship again
const GRIP := 4.0          # m/s2 it holds two hulls together with
const LEAP := 45.0         # m from which a bot boosts in when the gap does not close
const BACKS := 3.0         # m/s: it backs off this fast
static var TORN := 6.0          # s after it last touched a hull in which a bot does not leap again: a boost tears free
const HOOK_AT := 150.0      # m from which a bot fires its hook on the way in
const HOOK_REST := 20.0     # s after a line came off in which a bot does not fire the next
static var LINE_REST := 20.0   # s the hook rests once a ship has torn free of it (vision, 29 Dec: else they cling for a minute and nobody wins)
static var BOOST_REST := 20.0  # s until the one who was torn off can boost again
static var TEETH := 0.2        # share of the arm that breaks off each time
static var BARE := 20.0        # s its bow shield stays down (0 = it stands): the hunted pilot can shoot the arm
const SLOW := 4.0          # s after which the slowest bot pilot answers a saw
const SHOOT_IT := 250.0    # m from which bots aim at an enemy's saw arm
const TOLD := 20.0         # m: bots start their saw this close


static func arms(s: Node) -> Array:
	return range(s.types.size()).filter(func(i): return s.types[i] == "saw" and s.hp[i] > 0.0 and not s.ghost[i])


## Every peer: this ship had a saw arm and has none left (one the yard still builds never was there).
static func lost(s: Node) -> bool:
	return arms(s).is_empty() and range(s.types.size()).any(func(i): return s.types[i] == "saw" and not RefitYard.unmade(s, i))


## Every peer: a pass took the last of the arm, not a shot. (Weapons fills it in.)
static func used_up(_s: Node) -> bool:
	return false


## The disc's middle in the ship's own space (m).
static func disc(s: Node, i: int) -> Vector3:
	return Vector3(s.cells[i]) * s.CELL + Vector3(0, 0, -REACH) * s.CELL


## The radius a bracket is drawn for (at 0.8 of it): the ship's own, or as far as
## a disc that still stands out of it reaches. One size from every side, so it does
## not swell as the ship turns.
static func frame(s: Node) -> float:
	var out: float = s.radius
	if "saw" in s.types:
		for i in arms(s):
			out = maxf(out, (disc(s, i).length() + SawArt.R) / 0.8)
	return out


## The enemy part the disc of arm i is in: [ship, part, cells from its middle] or [].
static func touched(s: Node, i: int, arena: Node) -> Array:
	var at: Vector3 = s.global_transform * disc(s, i)
	var best := []
	var near := TOUCH
	for id in arena.ships:
		var o = arena.ships[id]
		if o == s or o.team == s.team or not o.alive or o.stowed or Defs.game_time() < float(o.get_meta("saw_free", {}).get(s.ship_id, -INF)) or not arena.same_space(o, s) or o.has_meta("covered") \
				or o.global_position.distance_to(at) > o.radius + o.CELL * 2.0:
			continue
		var local: Vector3 = (o.global_transform.affine_inverse() * at) / o.CELL
		# The arm is in the way too: a hull closer than the disc meets it first.
		var back: Vector3 = (o.global_transform.basis.inverse() * s.global_basis.z).normalized()
		for step_back in [0.0, 1.0, 2.0]:
			var beside := -1   # nearest part the ship can live without
			var beside_d := TOUCH
			for k in o.types.size():
				if o.hp[k] <= 0.0 or o.ghost[k]:
					continue
				var d: float = ShipSystems.part_gap(o, k, local + back * step_back)
				if d < near:
					near = d
					best = [o, k, d + step_back]
				if d < beside_d and not vital(o, k):
					beside_d = d
					beside = k
			if not best.is_empty():
				# What the ship cannot live without goes last: while anything else
				# is within the teeth, that is what it eats and what tearing free
				# costs. Else a blade in the nose ends a ship before its pilot can
				# answer.
				if beside >= 0 and vital(o, best[1]):
					best[1] = beside
				return best
	return best


## The ship's last cockpit or last reactor: without it the ship is out.
static func vital(s: Node, k: int) -> bool:
	var kind: String = Defs.family(s.types[k])
	if kind == "reactor":
		return s.count_alive("reactor") <= 1
	return kind in Defs.BRAINS and s.count_brains() <= 1


## Is one of the two sawing the other right now? Their hulls lean on each other
## then, that is no crash.
static func joined(a: Node, b: Node) -> bool:
	for pair in [[a, b], [b, a]]:
		for n in range(0, pair[0].saws.size(), 3):
			if pair[0].saws[n + 1] == pair[1].ship_id:
				return true
	return false


static func holds(s: Node) -> bool:
	return bool(s.inputs.get("helm", {}).get("saw", false)) and not ShipSystems.stunned(s, "helm")


## A pilot who fires the hook himself has no free hand for E and Q: on a ship
## with a saw his line reels in while the saw key is held (vision 24 Dec).
static func reels(s: Node) -> bool:
	return s.hook_mod >= 0 and s.hook_on.begins_with("ship:") and s.seat_of[s.hook_mod] == "helm" and s.alive \
		and arms(s).any(func(i): return s.is_online(i))


## Every peer: which way ship s gets free of that saw: true = back off, away
## from where his nose pushes (a boost ahead only drives the hull into the disc,
## QA round 44; counted from every side, standing and flying).
static func back_off(s: Node, by: Node) -> bool:
	return by.global_basis.z.dot(_keys(s).z) < 0.0


## The frame W, S, A and D push in: the ship's own, or the line to the target of
## a pilot who is locked on.
static func _keys(s: Node) -> Basis:
	if s.helm_mode == "lock" and s.arena_node != null:
		var t = s.arena_node.ships.get(s.target_id)
		if t != null and t.global_position.distance_to(s.global_position) > 1.0:
			return s.los_basis(s.global_position, t.global_position, s.global_basis.y)
	return s.global_basis


## Every peer: the enemy whose pilot is reeling ship s in to his saw, null = nobody.
static func reeled_by(s: Node, arena: Node) -> Node:
	for id in arena.ships:
		var o = arena.ships[id]
		if o != s and o.reeling and o.alive and o.hook_on.begins_with("ship:%d:" % s.ship_id):
			return o
	return null


## Host, once per tick and ship.
static func step(s: Node, delta: float, arena: Node) -> void:
	if not "saw" in s.types:
		return
	if not s.has_meta("tutorial_safe"):
		# At zero the arm breaks off: nobody mends it in the same fight, nobody marks it.
		for i in s.types.size():
			if s.types[i] == "saw" and s.hp[i] <= 0.0 and not s.ghost[i]:
				s._destroy_part.rpc(i)
				s.break_off_loose(arena, i)
	if s.saw_used and not arms(s).is_empty():
		s.saw_worn.rpc(false)   # built anew
	var out := PackedInt32Array()
	if s.alive and holds(s) and not s.cruise:
		for i in arms(s):
			if not s.is_online(i):
				continue
			var hit := touched(s, i, arena)
			if hit.is_empty():
				out.append_array([i, 0, -1])
				continue
			s.set_meta("saw_bit", Defs.game_time())
			var o: Node = hit[0]
			var k: int = hit[1]
			out.append_array([i, o.ship_id, k])
			if hit[2] < BITE:
				if _pulls_out(s, o, delta):
					_tear_out(s, o, k, arena)
					out.resize(out.size() - 3)
					out.append_array([i, 0, -1])
					continue
				_grip(s, o, delta)
			var due: float = float(s.get_meta("saw_due_%d" % i, 0.0)) + delta
			if due >= BEAT:
				due -= BEAT
				o.set_meta("last_harm", "sawn open by " + Sides.named(s, s.display_name()))
				var whole: float = o.hp[k]
				var eats := EAT * BEAT * (1.0 if hit[2] < BITE else SCRAPE)
				if Defs.MODULES[o.types[k]].get("spiked", false):   # spike plates wear the disc down
					s._hurt(i, eats * Defs.RAM_BACK, arena)
					eats *= 1.0 - Defs.RAM_BACK
				o._hurt(k, eats, arena)
				ShipSystems.mark_foe_hit(o, s.team)
				Cloak.hull_hit(o, arena)
				if whole > 0.0 and o.hp[k] <= 0.0:
					arena.sawn_off.rpc(s.ship_id, o.ship_id, k)
					arena.log_event("saw_cut", {"by": s.display_name(), "ship": o.display_name(), "module": o.types[k]})
				o._check_destroyed(arena)
			s.set_meta("saw_due_%d" % i, due)
	if out != s.saws:
		s.saws = out


## The victim's pilot pushes away from the arm: held long enough it comes free.
static func _pulls_out(s: Node, o: Node, delta: float) -> bool:
	var wish: Vector3 = _keys(o) * (o.inputs.get("helm", {}).get("move", Vector3.ZERO) as Vector3)
	var t: float = o.get_meta("saw_pull", 0.0)
	if wish.length() > 0.5 and wish.normalized().dot(-s.global_basis.z) > -0.1:   # the way back_off() names, never into the disc
		t += delta * (1.0 if o.boosting else PLAIN)
	else:
		t = maxf(0.0, t - delta)
	o.set_meta("saw_pull", t)
	return t >= PULL


## The part behind part k, seen along the arm of s: it comes off with it. -1 =
## there is none the ship can live without.
static func behind(o: Node, k: int, s: Node) -> int:
	var on: Vector3 = (o.global_basis.inverse() * -s.global_basis.z).normalized()
	var from: Vector3 = o.cell_pos(k) / o.CELL
	for wide in [0.8, 1.8]:   # straight behind it, else beside that
		for deep in [1.0, 1.5, 2.0, 2.5, 3.0]:
			var best := -1
			var near: float = wide
			for n in o.types.size():
				if n == k or o.hp[n] <= 0.0 or o.ghost[n] or vital(o, n):
					continue
				var d: float = ShipSystems.part_gap(o, n, from + on * deep)
				if d < near:
					near = d
					best = n
			if best >= 0:
				return best
	return -1


## Free: the part the disc is in tears off and is lost with the one behind it
## (vision 24 Dec), the line goes too.
static func _tear_out(s: Node, o: Node, k: int, arena: Node) -> void:
	o.remove_meta("saw_pull")
	var free: Dictionary = o.get_meta("saw_free", {}).duplicate()
	free[s.ship_id] = Defs.game_time() + FREE
	o.set_meta("saw_free", free)
	s.set_meta("saw_bit", Defs.game_time())
	if s.hook_on.begins_with("ship:%d:" % o.ship_id):
		ShipSystems.hook_release(s, arena, "let go")
	thrown_off(s, o, arena)
	var gone := [k]
	if not vital(o, k) and behind(o, k, s) >= 0:
		gone.append(behind(o, k, s))
	var names := " and ".join(gone.map(func(n): return Clarity.part_name(o.types[n])))
	arena.log_event("saw_torn", {"by": s.display_name(), "ship": o.display_name(), "module": o.types[k], "behind": o.types[gone[1]] if gone.size() > 1 else ""})
	o.set_meta("last_harm", "sawn open by " + Sides.named(s, s.display_name()))
	ShipSystems._label_to_crew(arena, o, "TORN FREE: %s lost" % names)
	# The pilot has that on the plate at NOW, large (PlayerController.TORE): here only what it cost them.
	var told := ShipSystems._label_to_seat(arena, s, "helm", "THEY LOST %s" % names)
	ShipSystems._label_to_crew(arena, s, "THEY TORE FREE and lost %s" % names, told)
	gone.sort_custom(func(a, b): return o.max_hp[a] > o.max_hp[b])
	arena.sawn_off.rpc(s.ship_id, o.ship_id, gone[0])   # one break for the whole lump
	for n in gone:
		if o.hp[n] > 0.0:
			o._hurt(n, o.hp[n], arena)
		if not o.ghost[n] and o.hp[n] <= 0.0:
			o._ruin(n, o.max_hp[n] * Defs.RUIN_SHARE, arena)
	if o.alive:
		o._check_destroyed(arena)


## A ship has torn free of s (vision, 29 Dec): the blow throws both apart, the boost of
## s is empty and fills again, its hooks rest, and the disc loses teeth: five passes
## that fail end the hunt. The controls stay. Without all this the Sawfish, faster
## than all it hunts, hung on them for a minute (QA).
static func thrown_off(s: Node, o: Node, arena: Node) -> void:
	if not "saw" in s.types:
		return
	var off: Vector3 = s.global_position.direction_to(o.global_position) * OFF
	var both: Vector3 = (s.velocity + o.velocity) * 0.5
	o.velocity = both + off
	s.velocity = both - off
	s.boost_empty = BOOST_REST
	for i in s.types.size():
		if s.types[i] == "hook":
			s.cooldown[i] = maxf(s.cooldown[i], LINE_REST)
	for i in arms(s):
		if BARE > 0.0:
			bare(s, i, o, arena)
		if s.hp[i] <= s.max_hp[i] * TEETH and arms(s).size() == 1:
			s.saw_worn.rpc(true)   # told before the arm falls, so no screen calls it shot
		s._hurt(i, s.max_hp[i] * TEETH, arena)


## The shields over a saw arm go down until the boost is back (QA by hand, 29 Dec: "shoot
## the saw arm" could not be done alone, the bow shield took every volley and refilled).
static func bare(s: Node, arm: int, by: Node, arena: Node) -> void:
	var way: Vector3 = s.cell_pos(arm).normalized()
	for a in s.shield_mods.size():
		if s.arc_dir(a).dot(way) > 0.5:
			if s.shield_arc_hp[a] > 1.0:   # it breaks before everybody's eyes and ears, as if shot down by the one who tore free
				var at: Vector3 = s.global_transform * (s.cell_pos(s.shield_mods[a]) + s.arc_dir(a) * s.shield_reach(a))
				arena._impact.rpc(at, arena.IMPACT_SHIELD, by.ship_id, by.team, "", s.ship_id, -1, 0.0, true)
			s.shield_arc_hp[a] = 0.0
			s._arc_delay[a] = maxf(s._arc_delay[a], BARE)


## Every peer: s until the shield over its saw arm may come back, 0 = it is not down.
static func bare_for(s: Node) -> int:
	var left := 0
	for i in range(s.types.size()).filter(func(k): return s.types[k] == "saw"):   # the arm may be gone, its shield is down all the same
		var way: Vector3 = s.cell_pos(i).normalized()
		for a in mini(s.shield_mods.size(), s.reboot_bytes.size()):
			if s.arc_dir(a).dot(way) > 0.5:
				left = maxi(left, s.reboot_bytes[a])
	return left


## Every peer: how many more ships may tear free before the arm is gone, 0 = no arm.
static func passes(s: Node) -> int:
	var most := 0
	for i in arms(s):
		most = maxi(most, ceili(s.hp[i] / (s.max_hp[i] * TEETH) - 0.01))
	return most


## Every peer: is the arm gone because a pass took the last of it (false: shot off)?
static func used_up(s: Node) -> bool:
	return s.saw_used and arms(s).is_empty()


## Every peer, for the plate: the part this ship loses if it tears free now, -1 = none.
static func price(s: Node, arena: Node) -> int:
	var on := on_us(s, arena)
	return -1 if on.is_empty() else int(on[0])


## Every peer: the teeth of that saw only scrape part k of ship s. They do not
## hold it, so backing off frees the ship and costs nothing (QA round 96).
static func scrapes(s: Node, k: int, by: Node) -> bool:
	for i in arms(by):
		if ShipSystems.part_gap(s, k, _at(s, by, i)) < BITE:
			return false
	return true


## Every peer: no part of ship s is deep enough in the teeth of that saw to be held,
## so getting clear costs none, whichever they scrape (vision, 29 Dec).
static func holds_none(s: Node, by: Node) -> bool:
	return range(s.types.size()).all(func(k: int) -> bool: return s.hp[k] <= 0.0 or s.ghost[k] or scrapes(s, k, by))


## Every peer: with part k gone, that saw is in this part, which ship s cannot
## live without; -1 = something else is in its way.
static func ends_next(s: Node, k: int, by: Node) -> int:
	if vital(s, k):
		return -1
	var on: Vector3 = (s.global_basis.inverse() * -by.global_basis.z).normalized()
	for i in arms(by):
		var last := -1
		for deep in [0.0, 1.0, 2.0]:
			for n in s.types.size():
				if n == k or s.hp[n] <= 0.0 or s.ghost[n] or ShipSystems.part_gap(s, n, _at(s, by, i) + on * deep) >= TOUCH:
					continue
				if not vital(s, n):
					return -1   # that one goes first
				last = n
			if last >= 0:
				return last
	return -1


## The disc's middle in the cells of ship s.
static func _at(s: Node, by: Node, arm: int) -> Vector3:
	return (s.global_transform.affine_inverse() * (by.global_transform * disc(by, arm))) / s.CELL


## Every peer: the second part it loses then, -1 = none.
static func price_behind(s: Node, arena: Node) -> int:
	var on := on_us(s, arena)
	return -1 if on.is_empty() or vital(s, on[0]) else behind(s, on[0], on[1])


static func _grip(s: Node, o: Node, delta: float) -> void:
	var apart: Vector3 = o.velocity - s.velocity
	var dv := apart.limit_length(GRIP * delta)
	var a := float(s.types.size())
	var b := float(o.types.size())
	if o.design.get("base", false):
		s.velocity += dv
		return
	s.velocity += dv * b / (a + b)
	o.velocity -= dv * a / (a + b)


## What is sawn on ship s right now: [part, whose saw] or [].
static func on_us(s: Node, arena: Node) -> Array:
	for id in arena.ships:
		var o = arena.ships[id]
		for n in range(0, o.saws.size(), 3):
			if o.saws[n + 1] == s.ship_id and o.alive:
				return [o.saws[n + 2], o]
	return []


## The pilot's words for his own saw: [key works now, words].
static func words(s: Node, arena: Node) -> Array:
	var all := arms(s)
	if all.is_empty():
		return [false, "saw: arm gone"] if lost(s) else []
	if not all.any(func(i): return s.is_online(i)):
		return [false, "saw off: no Command Points"]
	for n in range(0, s.saws.size(), 3):
		var o = arena.ships.get(s.saws[n + 1])
		if o != null and s.saws[n + 2] >= 0 and s.saws[n + 2] < o.types.size():
			return [true, "sawing: %s" % Clarity.part_name(o.types[s.saws[n + 2]])]
	# A key only in a cap, and only where it works (vision): on a hull.
	if all.any(func(i): return s.is_online(i) and not touched(s, i, arena).is_empty()):
		return [true, "saw"]
	if reels(s):
		return [true, "reel in"]
	if s.boost_empty > 0.0:
		return [false, "saw: " + passes_words(s)]   # the plate at NOW has the news and its count (vision, 29 Dec)
	# "Them" only with somebody there (vision, 28 Dec).
	var foe = arena.ships.get(s.target_id)
	return [false, "saw: touch them with the arm · " + passes_words(s)] if foe != null and foe.alive else []


## What the arm still stands: each ship that tears free takes a fifth of it (vision, 29 Dec).
static func passes_words(s: Node) -> String:
	var n := passes(s)
	return "last pass" if n <= 1 else "%d passes left" % n


# --- Bots ------------------------------------------------------------------------------

## A bot goes in with its saw against a ship it can hold on to, never a base.
static func bot_wants(s: Node, target: Node) -> bool:
	return not target.design.get("base", false) and arms(s).any(func(i): return s.is_online(i)) and target.types.size() <= s.types.size() * 2.5


## Its saw is shot off: what it came for is gone, so it lets go of the hook and
## leaves, unless its guns are a match for theirs (vision 24 Dec).
static func spent(s: Node) -> bool:
	return "saw" in s.types and arms(s).is_empty()


## Brings the disc to the nearest part of the target and stays with it.
static func bot_think(s: Node, target: Node, arena: Node) -> Dictionary:
	var i: int = arms(s)[0]
	var at: Vector3 = s.global_transform * disc(s, i)
	var inv: Transform3D = target.global_transform.affine_inverse()
	var local_at: Vector3 = inv * at
	var best := INF
	var goal: Vector3 = target.global_position
	for k in target.types.size():
		if target.hp[k] > 0.0:
			var d := local_at.distance_squared_to(target.cell_pos(k))
			if d < best:
				best = d
				goal = target.global_transform * target.cell_pos(k)
	best = sqrt(best)
	# The nose goes on the part, the ship closes at a speed it can still take off.
	var line: Vector3 = goal - s.global_position
	if s.hook_on != "":
		s.set_meta("line_on", Defs.game_time())
	var hooks: bool = s.hook_on == "" and Defs.game_time() - float(s.get_meta("line_on", -INF)) > HOOK_REST and best < HOOK_AT and best > TOLD and range(s.types.size()).any(func(k): return s.types[k] == "hook" and s.seat_of[k] == "helm" and s.hp[k] > 0.0 and s.cooldown[k] <= 0.0)
	if hooks:   # the harpoon goes where they will be
		line += (target.velocity - s.velocity) * line.length() / Clarity.speed(Defs.WEAPONS.hook)
	var nose: Vector3 = (s.global_basis.inverse() * line).normalized()
	var want: Vector3 = target.velocity + (goal - at).normalized() * minf(best * 0.35, 25.0)
	var push: Vector3 = s.global_basis.inverse() * ((want - s.velocity) * 0.3 + target.velocity / maxf(s.fwd_accel / Defs.DAMPING, 1.0))   # what holds their speed, and the rest to close in
	var turn := Vector3(clampf(nose.y * 2.5, -1, 1), clampf(-nose.x * 2.5, -1, 1), 0.0)
	if nose.z > 0.0:
		turn.y = 1.0 if nose.x <= 0.0 else -1.0
	var cloak := Cloak.bot_sneaks(s, target, arena)
	# The last metres are boosted too, or a ship that backs off as fast as this
	# one closes is never touched (QA round 44). Not with the disc in a hull nor
	# just after: S and SHIFT must get a pilot free, as the plate says.
	var closing: float = (s.velocity - target.velocity).dot((goal - at).normalized())
	var leaps: bool = Defs.game_time() - float(s.get_meta("saw_bit", -INF)) > TORN and best < LEAP and best > 2.0 and closing < 1.0 and target.velocity.dot((goal - at).normalized()) > BACKS and nose.z < -0.9
	if leaps:
		push = Vector3(0, 0, -1)
	return {"move": push.limit_length(1.0), "turn": turn, "boost": leaps or (best > 120.0 and nose.z < -0.95 and not cloak[1]), "cloak": cloak[0],
		"volley": BOT._volley(s, "helm", hooks and nose.z < -0.995 and BOT._clear_shot(s, "helm", -s.global_basis.z)), "saw": best < TOLD or reels(s)}


## Somebody saws on this bot's ship: it boosts away from him, if it looks.
static func bot_tears_free(s: Node, arena: Node) -> Dictionary:
	var on := on_us(s, arena)
	if on.is_empty() and reeled_by(s, arena) != null:
		on = [-1, reeled_by(s, arena)]   # the line pulls it in: now, not when the blade arrives
	if on.is_empty():
		return {}
	# Half of the pilots answer after a second, everybody after SLOW: the plate
	# stands in front of them and the room beside them is going.
	var now := Defs.game_time()
	var known: Array = s.get_meta("sawn_at", [now, now, 0])   # [this time since, last seen, which time]
	if now - float(known[1]) > 3.0 or int(known[2]) == 0:
		known = [now, now, int(known[2]) + 1]
	known[1] = now
	s.set_meta("sawn_at", known)
	if now - float(known[0]) < (BotDodge.REACT if BotDodge.notices(s, 8000000 + int(on[1].ship_id), int(known[2])) else SLOW):
		return {}
	var away: Vector3 = (s.global_basis.inverse() * (s.global_position - on[1].global_position)).normalized()
	var turn := Vector3(clampf(away.y * 2.5, -1, 1), clampf(-away.x * 2.5, -1, 1), 0.0)
	if away.z > 0.0:
		turn.y = 1.0 if away.x <= 0.0 else -1.0
	return {"move": away if away.z > -0.5 else Vector3(0, 0, -1), "turn": turn, "boost": true, "volley": s.get_meta("bot_volley_helm", 0)}
