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

const REACH := 3           # cells from the part's front to the disc's middle (6 m)
const TOUCH := 1.9         # cells round the disc's middle that count as touched: just inside the teeth (SawArt.R)
const BITE := 1.0          # cells: this deep it eats in full and holds the other hull; farther out the teeth only scrape
const SCRAPE := 0.2        # share of the damage a scrape does
const EAT := 120.0         # damage per second
const BEAT := 0.25         # s between two bites
const GRIP := 4.0          # m/s2 it holds two hulls together with
const TOLD := 20.0         # m: bots start their saw this close


static func arms(s: Node) -> Array:
	return range(s.types.size()).filter(func(i): return s.types[i] == "saw" and s.hp[i] > 0.0 and not s.ghost[i])


## The disc's middle in the ship's own space (m).
static func disc(s: Node, i: int) -> Vector3:
	return Vector3(s.cells[i]) * s.CELL + Vector3(0, 0, -REACH) * s.CELL


## The enemy part the disc of arm i is in: [ship, part, cells from its middle] or [].
static func touched(s: Node, i: int, arena: Node) -> Array:
	var at: Vector3 = s.global_transform * disc(s, i)
	var best := []
	var near := TOUCH
	for id in arena.ships:
		var o = arena.ships[id]
		if o == s or o.team == s.team or not o.alive or o.stowed or not arena.same_system(o, s) or o.has_meta("covered") \
				or o.global_position.distance_to(at) > o.radius + o.CELL * 2.0:
			continue
		var local: Vector3 = (o.global_transform.affine_inverse() * at) / o.CELL
		# The arm is in the way too: a hull closer than the disc meets it first.
		var back: Vector3 = (o.global_transform.basis.inverse() * s.global_basis.z).normalized()
		for step_back in [0.0, 1.0, 2.0]:
			for k in o.types.size():
				if o.hp[k] <= 0.0 or o.ghost[k]:
					continue
				var d: float = ShipSystems.part_gap(o, k, local + back * step_back)
				if d < near:
					near = d
					best = [o, k, d + step_back]
			if not best.is_empty():
				return best
	return best


static func holds(s: Node) -> bool:
	return bool(s.inputs.get("helm", {}).get("saw", false)) and not ShipSystems.stunned(s, "helm")


## Host, once per tick and ship.
static func step(s: Node, delta: float, arena: Node) -> void:
	if not "saw" in s.types:
		return
	var out := PackedInt32Array()
	if s.alive and holds(s) and not s.cruise:
		for i in arms(s):
			if not s.is_online(i):
				continue
			var hit := touched(s, i, arena)
			if hit.is_empty():
				out.append_array([i, 0, -1])
				continue
			var o: Node = hit[0]
			var k: int = hit[1]
			out.append_array([i, o.ship_id, k])
			if hit[2] < BITE:
				_grip(s, o, delta)
			var due: float = float(s.get_meta("saw_due_%d" % i, 0.0)) + delta
			if due >= BEAT:
				due -= BEAT
				o.set_meta("last_harm", "sawn open by " + s.display_name())
				var whole: float = o.hp[k]
				var eats := EAT * BEAT * (1.0 if hit[2] < BITE else SCRAPE)
				if Defs.MODULES[o.types[k]].get("spiked", false):   # spike plates wear the disc down
					s._hurt(i, eats * Defs.RAM_BACK, arena)
					eats *= 1.0 - Defs.RAM_BACK
				o._hurt(k, eats, arena)
				ShipSystems.mark_foe_hit(o, s.team)
				Cloak.hull_hit(o, arena)
				if whole > 0.0 and o.hp[k] <= 0.0:
					arena.log_event("saw_cut", {"by": s.display_name(), "ship": o.display_name(), "module": o.types[k]})
				o._check_destroyed(arena)
			s.set_meta("saw_due_%d" % i, due)
	if out != s.saws:
		s.saws = out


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


## Does the ship that saws on s lie ahead of it? Then only backwards leads away.
static func ahead(s: Node, by: Node) -> bool:
	return (by.global_position - s.global_position).normalized().dot(-s.global_basis.z) > 0.35


## The pilot's words for his own saw: [key works now, words].
static func words(s: Node, arena: Node) -> Array:
	var all := arms(s)
	if all.is_empty():
		return []
	if not all.any(func(i): return s.is_online(i)):
		return [false, "saw off: no Command Points"]
	for n in range(0, s.saws.size(), 3):
		var o = arena.ships.get(s.saws[n + 1])
		if o != null and s.saws[n + 2] >= 0 and s.saws[n + 2] < o.types.size():
			return [true, "sawing: %s" % Clarity.part_name(o.types[s.saws[n + 2]])]
	# A key only in a cap, and only where it works (vision): on a hull.
	if all.any(func(i): return s.is_online(i) and not touched(s, i, arena).is_empty()):
		return [true, "saw"]
	return [false, "saw: touch them with the arm"]


# --- Bots ------------------------------------------------------------------------------

## A bot goes in with its saw against a ship it can hold on to, never a base.
static func bot_wants(s: Node, target: Node) -> bool:
	return not target.design.get("base", false) and arms(s).any(func(i): return s.is_online(i)) and target.types.size() <= s.types.size() * 2.5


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
	var nose: Vector3 = (s.global_basis.inverse() * (goal - s.global_position)).normalized()
	var want: Vector3 = target.velocity + (goal - at).normalized() * minf(best * 0.35, 25.0)
	var push: Vector3 = (s.global_basis.inverse() * (want - s.velocity)) * 0.3
	var turn := Vector3(clampf(nose.y * 2.5, -1, 1), clampf(-nose.x * 2.5, -1, 1), 0.0)
	if nose.z > 0.0:
		turn.y = 1.0 if nose.x <= 0.0 else -1.0
	var cloak := Cloak.bot_sneaks(s, target, arena)
	return {"move": push.limit_length(1.0), "turn": turn, "boost": best > 120.0 and nose.z < -0.95 and not cloak[1], "cloak": cloak[0],
		"volley": s.get_meta("bot_volley_helm", 0), "saw": best < TOLD}


## Somebody saws on this bot's ship: it boosts away from him, if it looks.
static func bot_tears_free(s: Node, arena: Node) -> Dictionary:
	var on := on_us(s, arena)
	if on.is_empty() or not BotDodge.notices(s, 8000000 + int(on[1].ship_id)):
		return {}
	var away: Vector3 = (s.global_basis.inverse() * (s.global_position - on[1].global_position)).normalized()
	var turn := Vector3(clampf(away.y * 2.5, -1, 1), clampf(-away.x * 2.5, -1, 1), 0.0)
	if away.z > 0.0:
		turn.y = 1.0 if away.x <= 0.0 else -1.0
	return {"move": away if away.z > -0.5 else Vector3(0, 0, -1), "turn": turn, "boost": true, "volley": s.get_meta("bot_volley_helm", 0)}
