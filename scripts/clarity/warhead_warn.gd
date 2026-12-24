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
static var _next := 0.0
static var _gun_until := -INF        # s: a gun that waits for its battery is still a gun
static var _frame := -1
static var _found: Array = []        # [node, s left when looked, clock then]


static func clear() -> void:
	active = false
	doors = false
	secs = INF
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
	doors = active


static func _flies(f: Array) -> bool:
	return not f.is_empty() and is_instance_valid(f[0]) and not (f[0] as Node3D).is_queued_for_deletion() \
		and not f[0].get_meta("ended", false) and not f[0].get_meta("stopped", false)


## Of two the one that is here first.
static func _nearest(arena: Node, ship: Node, now: float) -> Array:
	var best := []
	for m: Node3D in arena._proj_nodes.values():
		if m.get_meta("weapon", "") != Warhead.WEAPON or int(m.get_meta("target", 0)) != ship.ship_id or not m.visible or not _flies([m]):
			continue
		var way := Warhead.way(arena, m.position, m.get_meta("vel"), float(m.get_meta("age", 0.0)), ship, int(m.get_meta("module", -1)), m.get_meta("bow", Vector3.UP))
		var left := (way.size() - 1) * Warhead.STEP
		if best.is_empty() or left < best[1]:
			best = [m, left, now]
	return best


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
