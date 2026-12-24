class_name WarheadWarn
## The antimatter warhead that is meant for your ship: where it is and how long it
## still needs (vision 24 Dec, specs/warhead-arrow-plan.md). One source for the
## plate at NOW, the ring on it and the edge arrow. While the launcher's doors stand
## open the arrow points at the launcher, since the shield must face there; from the
## launch on only at the warhead itself. Nothing says that one was stopped.
## Its way, doors and blast are drawn by WarheadArt.

const EVERY := 0.1    # s between two looks at its way (it bows and is worked out ahead)
const COL := Color(1.0, 0.36, 0.25)   # an enemy's shot, as INCOMING

static var active := false
static var doors := false             # not away yet: point = the launcher
static var secs := INF               # s until it reaches your ship
static var point := Vector3.ZERO     # world
static var from := Vector3.ZERO      # unit, world: where it comes from as it strikes (it flies a bow)
static var takes := -1               # the shield that stands there as the ship lies now, -1 = none
static var arc := -1                 # the shield you are told to turn to it, kept while it works
static var _next := 0.0
static var _gun_until := -INF        # s: a gun that waits for its battery is still a gun
static var _frame := -1
static var _found: Array = []        # [node, s left when looked, clock then, Warhead.arrival]


static func clear() -> void:
	active = false
	doors = false
	secs = INF
	from = Vector3.ZERO
	takes = -1
	arc = -1
	_found = []


## Once a frame, for the ship you are on: who asks first (plate or arrow) looks, so
## both say the same second.
static func update(arena: Node, ship: Node) -> void:
	if _frame == Engine.get_process_frames():
		return
	_frame = Engine.get_process_frames()
	if ship == null or not ship.alive or arena == null:
		clear()
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now >= _next or not _flies(_found):
		_next = now + EVERY
		_found = _nearest(arena, ship, now)
	if not _found.is_empty():
		active = true
		doors = false
		point = (_found[0] as Node3D).global_position
		secs = maxf(0.0, float(_found[1]) - (now - float(_found[2])))
		from = _found[3].get("from", (point - ship.global_position).normalized())
		takes = _found[3].get("arc", -1)
		return
	active = false
	secs = INF
	var best := INF
	for id in arena.ships:
		var o = arena.ships[id]
		if not is_instance_valid(o) or not o.alive or o.doors_part < 0 or o.team == ship.team or o.target_id != ship.ship_id or not Clarity.in_sight(ship, o):
			continue
		var at: Vector3 = o.global_transform * o.cell_pos(o.doors_part)
		var d := at.distance_to(ship.global_position)
		if d < best:
			best = d
			active = true
			point = at
			var hit := Warhead.arrival(arena, at, Warhead.up_of(o) * Clarity.speed(Defs.WEAPONS[Warhead.WEAPON]) * float(Defs.WEAPONS[Warhead.WEAPON].launch), 0.0, ship, o.target_module, Vector3.UP if Warhead.held(o) else o.doors_bow)
			from = hit.get("from", (at - ship.global_position).normalized())
			takes = hit.get("arc", -1)
	doors = active
	if not active:
		arc = -1


static func _flies(f: Array) -> bool:
	return not f.is_empty() and is_instance_valid(f[0]) and not (f[0] as Node3D).is_queued_for_deletion() \
		and not f[0].get_meta("ended", false) and not f[0].get_meta("stopped", false)


## Of two the one that is here first.
static func _nearest(arena: Node, ship: Node, now: float) -> Array:
	var best := []
	for m: Node3D in arena._proj_nodes.values():
		if m.get_meta("weapon", "") != Warhead.WEAPON or int(m.get_meta("target", 0)) != ship.ship_id or not m.visible or not _flies([m]):
			continue
		var hit := Warhead.arrival(arena, m.position, m.get_meta("vel"), float(m.get_meta("age", 0.0)), ship, int(m.get_meta("module", -1)), m.get_meta("bow", Vector3.UP))
		var left: float = hit.get("secs", m.position.distance_to(ship.global_position) / maxf((m.get_meta("vel") as Vector3).length(), 1.0))
		if best.is_empty() or left < best[1]:
			best = [m, left, now, hit]
	return best


const SIDES := [[Vector3.FORWARD, "FRONT"], [Vector3.BACK, "REAR"], [Vector3.LEFT, "LEFT"], [Vector3.RIGHT, "RIGHT"], [Vector3.UP, "TOP"], [Vector3.DOWN, "BOTTOM"]]

## The working shield with the shortest way round to where it will strike:
## [side, "left" or "right" = the way to turn ("" = neither)], [] = no shield left.
static func turn_to(ship: Node) -> Array:
	var b: Basis = ship.global_basis.orthonormalized()
	var works := func(a: int) -> bool: return a >= 0 and a < ship.shield_arc_hp.size() and ship.shield_arc_hp[a] > Defs.SHIELD_LAYER and ship.hp[ship.shield_mods[a]] > 0.0
	if not works.call(arc):
		arc = -1
		var best := INF
		for a in ship.shield_arc_hp.size():
			var off: float = (b * ship.arc_dir(a)).angle_to(from)
			if works.call(a) and off < best:
				best = off
				arc = a
	if arc < 0:
		return []
	var out: Vector3 = ship.arc_dir(arc)
	var side := ""
	for s in SIDES:
		if out.dot(s[0]) > 0.7:
			side = s[1]
	var up: float = (b * out).cross(from).normalized().dot(b.y)
	return [side, "" if absf(up) < 0.7 else ("left" if up > 0.0 else "right")]


## What this ship has against one in flight, its shield aside: "gun" = a gun that works
## and whose shots meet it (bullets and laser bolts do, missiles and beams do not),
## "pd" = only point defence, which fires by itself, "" = nothing.
static func stopper(s: Node) -> String:
	var now := Time.get_ticks_msec() / 1000.0
	var pd := false
	for i in s.types.size():
		if s.hp[i] <= 0.0 or not s.is_online(i) or not Supply.can_fire(s, i):
			continue
		if Defs.family(s.types[i]) == "pd":
			pd = true
			continue
		var gun: String = Defs.MODULES[s.types[i]].get("weapon", "")
		if gun != "" and not Defs.WEAPONS[gun].has("kind") and s.arena_node.shot_class(gun) in ["bullet", "laser"]:
			_gun_until = now + 2.0
	if now < _gun_until:
		return "gun"
	return "pd" if pd else ""


## "8 s", "doors open": the same words on plate, ring and arrow.
static func clock() -> String:
	return "doors open" if doors else "%d s" % maxi(1, ceili(secs))


static func plate() -> String:
	return "WARHEAD · " + clock()
