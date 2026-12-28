class_name Grinder
extends RefCounted
## Grinder (vision 24 Dec, specs/weapons-wave3-plan.md): two toothed rollers in
## an open mouth at the front of the part, lit red. An enemy in a suit who
## touches it is dead. A wreck held against it is ground up, and loose pieces
## near it go straight into the hold. It never reaches inside a hull.
##
## With a Grapple hook aboard: a harpoon that passes close to an enemy outside
## takes hold of them (ship.hook_on = "man:PEER") and pulls them to the mouth,
## or only up to the launcher on a ship without one. The pull lasts 3 s at
## least; holding R for 1 s cuts the line (the suit's mend key, arena.eva_mend).
## Host decides; every peer draws from hook_on and arena._eva_view.

const TOUCH := 2.0         # m round the mouth
const HOOK_NEAR := 2.5     # m: so close the harpoon must pass
const PULL := 30.0         # m/s at most
const PULL_LEAST := 3.0    # s the pull lasts at least (vision)
const CUT := 1.0           # s of R (vision)
const AGAIN := 12.0        # s in which the same ship cannot hook whoever just cut free (vision)
const BESIDE := 5.0        # m from the launcher: here a ship without a grinder lets go
const PIECES := 15.0       # m round the mouth: loose pieces go into the hold
const WRECK_REACH := 4.0   # m from the mouth to a wreck's surface
const NAMED := 120.0       # m: from here somebody in a suit reads what it is
const RATE := 14.0         # times a mining laser: a Ranger's wreck in 75 s (vision 24 Dec: 60 to 90)
const MEAL_REST := 3.0     # s off the wreck after which a new meal is counted
const HOT_NEAR := 30.0     # m: a wreck too hot to grind is named from here


static func mouths(s: Node) -> Array:
	return range(s.types.size()).filter(func(i): return s.types[i] == "grinder" and s.hp[i] > 0.0 and not s.ghost[i])


## The mouth's middle in the ship's own space (m).
static func mouth(s: Node, i: int) -> Vector3:
	return Vector3(s.cells[i]) * s.CELL + Vector3(0, 0, -0.6) * s.CELL


static func runs(s: Node, i: int) -> bool:
	return s.alive and s.hp[i] > 0.0 and s.is_online(i)


## Who hangs on this ship's hook, 0 = nobody.
static func hooked(s: Node) -> int:
	return int(s.hook_on.substr(4)) if s.hook_on.begins_with("man:") else 0


## Where they are (every peer), or null.
static func man_at(s: Node, arena: Node) -> Variant:
	var peer := hooked(s)
	if arena.evas.has(peer):
		return arena.evas[peer].pos
	return arena._eva_view[peer][0] if arena._eva_view.has(peer) else null


# --- Host ------------------------------------------------------------------------------

## Once per tick and ship.
static func step(s: Node, delta: float, arena: Node) -> void:
	if not "grinder" in s.types or s.stowed:
		return
	for i in mouths(s):
		if not runs(s, i):
			continue
		var at: Vector3 = s.global_transform * mouth(s, i)
		for peer in arena.evas.keys():
			var e: Dictionary = arena.evas[peer]
			if e.team == s.team or (e.pos as Vector3).distance_to(at) > TOUCH or not Eva._in_sys(arena, s, int(e.get("sys", -1))):
				continue
			if e.has("hook") and float(e.hook.t) < PULL_LEAST:
				continue   # the time to cut the line is theirs
			arena.log_event("crew_killed", {"by": "grinder", "target": peer, "ship": s.display_name()})
			arena.sys_fx.rpc(ShipSystems.Fx.GROUND, [s.ship_id, i])
			arena.eva_dies(peer, "grinder")
		if arena.economy:
			_eat(s, at, delta, arena.economy)


## Wrecks and what floats round them.
static func _eat(s: Node, at: Vector3, delta: float, econ: Node) -> void:
	var sys: int = econ.sys_of(s)
	for id in econ.wrecks.keys():
		var w: Dictionary = econ.wrecks[id]
		if Economy.same_sys(sys, int(w.get("sys", -1))) and _off_wreck(econ.arena, int(id), w, at) < WRECK_REACH:
			var meal: Dictionary = s.get_meta("meal", {})
			if meal.get("id", -1) != id or econ.time - float(meal.t) > MEAL_REST:
				meal = {"id": id, "got": {}}
			meal["t"] = econ.time
			s.set_meta("meal", meal)
			econ.on_mined(s, "wreck", id, EconDefs.MINING_VALUE_PER_S * econ.gather_mult() * RATE * delta)
	for id in econ.drift.items.keys():
		var it: Dictionary = econ.drift.items[id]
		if Economy.same_sys(sys, int(it.get("sys", -1))) and (it.pos as Vector3).distance_to(at) < PIECES:
			econ.drift._try_store(s, id)


## Host, for the snapshot: what each ship grinds now: [wreck, value left in it,
## its value when whole, what reached the hold from this meal: material -> units].
static func meals(econ: Node) -> Dictionary:
	var out := {}
	for id in econ.arena.ships:
		var s = econ.arena.ships[id]
		var m: Dictionary = s.get_meta("meal", {})
		if not m.is_empty() and econ.time - float(m.t) < 0.5 and econ.wrecks.has(m.id):
			var w: Dictionary = econ.wrecks[m.id]
			out[id] = [m.id, EconDefs.value_of(w.pool), float(w.get("value0", 0.0)), m.got.duplicate()]
	return out


## Host: what came into the hold while it grinds.
static func stored(s: Node, material: String, units: float, now: float) -> void:
	var m: Dictionary = s.get_meta("meal", {})
	if not m.is_empty() and now - float(m.t) < MEAL_REST:
		m.got[material] = float(m.got.get(material, 0.0)) + units


## Every peer, for the screen of the ship that carries one. {} = nothing to say;
## {"left": 0..1, "secs": until it is eaten, "hold": material -> units in the hold from it,
## "full": the hold takes no more}, or {"hot": s until the wreck at its mouth
## has blown and can be ground}.
static func meal(s: Node, arena: Node) -> Dictionary:
	if arena.economy == null or not grinds(s):
		return {}
	var econ: Node = arena.economy
	var all: Dictionary = meals(econ) if arena.multiplayer.is_server() else (econ.view.snap.get("meals", {}) if econ.view else {})
	if all.has(s.ship_id):
		var m: Array = all[s.ship_id]
		return {"left": clampf(m[1] / maxf(m[2], 0.01), 0.0, 1.0), "secs": m[1] / (EconDefs.MINING_VALUE_PER_S * econ.gather_mult() * RATE), "hold": m[3], "full": econ.hold_full(s)}
	for i in mouths(s):
		var at: Vector3 = s.global_transform * mouth(s, i)
		for id in arena.ships:
			var o = arena.ships[id]
			if o != s and o.wreck > 0.0 and arena.same_space(o, s) and o.global_position.distance_to(at) < o.radius + HOT_NEAR:
				return {"hot": o.wreck}
	return {}


## Metres from a point to a wreck's surface: its bodies when it lies in two pieces.
static func _off_wreck(arena: Node, id: int, w: Dictionary, at: Vector3) -> float:
	for p in arena.scraps:
		if p.wid == id:
			var near := INF
			for b in p.world:
				near = minf(near, at.distance_to(b[0]) - b[1])
			return near
	return at.distance_to(w.pos) - float(w.radius)


## A harpoon of the other side that passes close takes hold of a suit.
static func harpoon(arena: Node, peer: int, e: Dictionary, delta: float) -> void:
	if e.has("hook"):
		return
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if p.weapon != "hook" or p.team == e.team or p.life <= 0.0:
			continue
		var s = arena.ships.get(p.owner)
		if s == null or not Eva._in_sys(arena, s, int(e.get("sys", -1))):
			continue
		var prev: Vector3 = (p.pos as Vector3) - (p.vel as Vector3) * delta
		if Geometry3D.get_closest_point_to_segment(e.pos, prev, p.pos).distance_to(e.pos) <= HOOK_NEAR and latch(s, str(p.seat), peer, arena):
			p.life = 0.0
			return


static func latch(s: Node, seat: String, peer: int, arena: Node) -> bool:
	if s.hook_on != "" or not s.alive or arena._time < float(arena.evas[peer].get("free_until", {}).get(s.ship_id, -1.0)):
		return false
	for i in s.types.size():
		if s.types[i] == "hook" and s.hp[i] > 0.0 and (seat == "" or s.seat_of[i] == seat):
			var e: Dictionary = arena.evas[peer]
			s.hook_on = "man:%d" % peer
			s.hook_mod = i
			s.hook_len = maxf((s.global_transform * s.cell_pos(i)).distance_to(e.pos), Defs.HOOK_MIN_LEN)
			e.erase("forcing")
			e.erase("mend")
			e["hook"] = {"ship": s.ship_id, "t": 0.0, "cut": 0.0, "far": maxf(1.0, goal(s, e.pos).distance_to(e.pos)), "bot_cuts": randf() < 0.5}
			arena.log_event("hook_man", {"ship": s.display_name(), "peer": peer, "len": int(s.hook_len)})
			return true
	return false


## Where the line pulls somebody at `from`: the nearest running mouth, or the launcher.
static func goal(s: Node, from: Vector3) -> Vector3:
	var best: Vector3 = s.global_transform * (s.cell_pos(s.hook_mod) + Vector3(0, 0, -BESIDE * 0.6))
	var near := INF
	for i in mouths(s):
		var at: Vector3 = s.global_transform * mouth(s, i)
		if runs(s, i) and at.distance_to(from) < near:
			near = at.distance_to(from)
			best = at
	return best


static func grinds(s: Node) -> bool:
	return mouths(s).any(func(i): return runs(s, i))


## Moves somebody on a hook. True = their own suit does nothing this tick.
static func pull(arena: Node, peer: int, e: Dictionary, delta: float) -> bool:
	if not e.has("hook"):
		return false
	var h: Dictionary = e.hook
	var s = arena.ships.get(h.ship)
	if s == null or not s.alive or hooked(s) != peer:
		_loose(e, s)
		return false
	h.t = float(h.t) + delta
	var cutting: bool = arena._time - float(e.get("mend_t", -9.0)) < EvaMend.LET_GO or (peer >= 900 and h.bot_cuts and float(h.t) > 1.0)
	h.cut = float(h.cut) + delta if cutting else 0.0
	if h.cut >= CUT:
		ShipSystems.hook_release(s, arena, "they cut the line")
		e["free_until"] = {s.ship_id: arena._time + AGAIN}
		_loose(e, s)
		return false
	var to: Vector3 = goal(s, e.pos) - (e.pos as Vector3)
	var d := to.length()
	if not grinds(s) and d < BESIDE:
		ShipSystems.hook_release(s, arena, "let go")
		_loose(e, s)
		return false
	# Never sooner than PULL_LEAST, however near they were or the ship comes.
	var speed := minf(PULL, float(h.far) / PULL_LEAST)
	var left := PULL_LEAST - float(h.t)
	if left > 0.0:
		speed = minf(speed, d / left)
	var by: Vector3 = to.normalized() * minf(speed, d / delta) if d > 0.01 else Vector3.ZERO
	var from: Vector3 = e.pos
	var next: Vector3 = from + (s.velocity + by) * delta
	e.vel = s.velocity + by
	# A hull in between holds them: they hang on its skin until the line is free.
	for id in arena.ships:
		var o = arena.ships[id]
		if (o.alive or o.wreck >= 0.0) and o.global_position.distance_to(from) < o.radius + 6.0 and Eva._in_sys(arena, o, int(e.get("sys", -1))):
			var rel: Vector3 = (s.velocity - o.velocity + by) * delta
			if o.raycast_module(from, from + rel) >= 0:
				next = from + o.velocity * delta
				e.vel = o.velocity
				break
	e.pos = next
	return true


## The line is gone, and with it its speed: they do not fly on into the mouth.
static func _loose(e: Dictionary, s: Variant) -> void:
	e.erase("hook")
	e["frame"] = -1   # their own suit takes over from where they are
	if s != null:
		e.vel = s.velocity


## The line itself (ShipSystems._step_hook).
static func step_line(s: Node, arena: Node) -> void:
	var peer := hooked(s)
	var e: Dictionary = arena.evas.get(peer, {})
	if e.is_empty() or not Eva._in_sys(arena, s, int(e.get("sys", -1))) or int(e.get("hook", {}).get("ship", 0)) != s.ship_id:
		ShipSystems.hook_release(s, arena, "nobody on it")
	elif s.hook_mod < 0 or s.hp[s.hook_mod] <= 0.0:
		ShipSystems.hook_release(s, arena, "the hook launcher broke")
	else:
		var d: float = (s.global_transform * s.cell_pos(s.hook_mod)).distance_to(e.pos)
		if d > Defs.WEAPONS.hook.range * Defs.HOOK_SNAP:
			ShipSystems.hook_release(s, arena, "the line snapped")
		else:
			s.hook_len = maxf(d, 1.0)   # always taut


# --- Words ------------------------------------------------------------------------------

static func is_meal(line: String) -> bool:
	return line.begins_with("GRINDING") or line.begins_with("WRECK TOO HOT")


## What the mouth does now, for the ship that carries it; "" = nothing.
static func meal_words(s: Node, arena: Node) -> String:
	var m := meal(s, arena)
	if m.has("hot"):
		return "WRECK TOO HOT TO GRIND: %d s" % ceili(m.hot)
	if m.is_empty():
		return ""
	if m.full:
		return "GRINDING, BUT THE HOLD IS FULL: nothing more goes in"
	# As the store plate names them; the bar draws their signs into the gaps.
	var got := ""
	for k: String in EconDefs.MATERIALS:
		if float(m.hold.get(k, 0.0)) >= 1.0:
			got += SIGN_GAP + Items.num(m.hold[k]) + " " + EconDefs.MATERIALS[k].name
	return "GRINDING A WRECK: %d %% left, %d s%s" % [ceili(m.left * 100.0), ceili(m.secs), "" if got == "" else ", in the hold" + got]

const SIGN_GAP := "      "   # room for a material's sign before its number


## The big plate of somebody on a hook: [words, [key, what it does]], [] = not hooked.
static func plate(arena: Node, view: Array) -> Array:
	if view.size() < 7:
		return []
	var s = arena.ships.get(int(view[6][0]))
	if s == null:
		return []
	var cut: float = view[6][1]
	return ["HOOKED   %s" % ("they pull you into a grinder" if grinds(s) else "%s pulls you in" % Sides.named(s, s.display_name())),
		["Hold " + Keybinds.label("fix"), "cut the line" if cut <= 0.0 else "cutting the line %d %%" % roundi(minf(cut / CUT, 1.0) * 100.0)]]
