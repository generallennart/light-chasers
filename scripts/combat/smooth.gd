class_name Smooth
extends Node
## Smooth ship motion between physics ticks (perf thread, v0.15 "lags all
## through cruising"). Ships move on the 60 Hz physics tick, the screen draws
## at its own rate, so at cruise speed (25 m a tick) the world stepped
## unevenly past a camera locked to the ship.
##
## Godot's own physics interpolation does not reach SubViewports (the game
## world draws in split_view's), so this does it by hand, on the host and
## offline (clients get positions from the network, off the tick):
## - late in each physics tick: remember every ship's transform (prev, cur);
## - first thing each drawn frame: put each moving ship at prev..cur by the
##   frame's interpolation fraction, so cameras, HUD markers and the picture
##   all see the same in-between place;
## - first thing in the next physics tick: put the tick transform back, so the
##   simulation never sees an in-between value. A transform someone else set
##   meanwhile (a teleport, a respawn) is kept.
## Things whose place arrives from outside the tick (a ship on a LAN
## client: the host sends it 30 times a second; a boarding pod: sent each
## tick) go through feed(): each arrival is stamped, and the node is drawn a
## little behind the newest arrival, between the two around that moment, so
## it moves evenly and never snaps back (no extrapolation past 50 ms).
## Space-local: a change of ship.system snaps too (host and client), even
## when the new place is near the old one in numbers.
## --no-smooth turns it off.

static var on := false
static var _inst: Smooth

var arena: Node
var _snap := {}     # ship id -> [prev xf, cur xf]
var _shown := {}    # ship id -> [ship, tick xf, shown xf]
var _late: Node
var client := false   # LAN client: ships come from the network (feed), not the tick
var _trails := {}     # node instance id -> Trail
var _clock := 0.0     # sum of drawn frame times: network arrivals are timed by it (right under --fixed-fps too)


static func enable(arena_node: Node, yes: bool) -> void:
	on = yes
	if yes and _inst == null:
		_inst = Smooth.new()
		_inst.name = "Smooth"
		_inst.arena = arena_node
		_inst.client = not arena_node.multiplayer.is_server()
		arena_node.add_child(_inst)
	elif not yes and _inst:
		if is_instance_valid(_inst):
			_inst._restore()
			_inst.queue_free()
		_inst = null


## Kept for callers: with the transforms swapped in place, a ship's
## global_transform already is the smoothed one during _process.
static func xf(n: Node3D) -> Transform3D:
	return n.global_transform


static func pos(n: Node3D) -> Vector3:
	return n.global_position


## A ship's transform as of the last tick (the host sends this, never the
## in-between one Smooth may have swapped in for the frame).
static func tick_xf(n: Node3D) -> Transform3D:
	if _inst and not _inst.client:
		var e = _inst._shown.get(n.get("ship_id"))
		if e != null and e[0] == n:
			return e[1]
	return n.global_transform


## A new place for a node that is moved from outside the tick. tick = true:
## sent from this machine's physics tick (host pods); false: it arrived from
## the network now. Returns false when Smooth is off (then set it yourself).
static func feed(n: Node3D, x: Transform3D, tick: bool, sys = null) -> bool:
	if _inst == null or not is_instance_valid(_inst) or not _inst.is_inside_tree():
		return false
	var id := n.get_instance_id()
	var tr: Trail = _inst._trails.get(id)
	if tr == null:
		tr = Trail.new()
		tr.node = n
		tr.tick = tick
		_inst._trails[id] = tr
		n.global_transform = x
	if tr.sys != sys:
		tr.samples.clear()   # space-local: another system shares coordinates; never slide across
		tr.sys = sys
	tr.add(Smooth._now(tick), x)
	return true


static func has_trail(n: Node) -> bool:
	return _inst != null and is_instance_valid(_inst) and _inst._trails.has(n.get_instance_id())


static func _now(tick: bool) -> float:
	if tick:
		return float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)
	return _inst._clock if _inst else 0.0


func _ready() -> void:
	process_priority = -100000
	process_physics_priority = -100000
	_late = _Late.new()
	_late.owner_smooth = self
	_late.process_physics_priority = 100000
	add_child(_late)


func _exit_tree() -> void:
	_restore()
	if _inst == self:
		_inst = null
		on = false


## Early in a physics tick: the tick transforms back.
func _physics_process(_d: float) -> void:
	_restore()


func _restore() -> void:
	for id in _shown:
		var e: Array = _shown[id]
		var s = e[0]
		if is_instance_valid(s) and s.is_inside_tree() and s.global_transform.is_equal_approx(e[2]):
			s.global_transform = e[1]
	_shown.clear()


## Early in each drawn frame: ships to their in-between place.
func _process(d: float) -> void:
	_restore()   # a frame with no tick since the last one: start from the tick values
	if arena == null:
		return
	if client:
		for id in arena.ships:
			var cs = arena.ships[id]
			if is_instance_valid(cs) and cs.get("net_dirty"):
				cs.net_dirty = false
				Smooth.feed(cs, Transform3D(Basis(cs.net_q), cs.net_p), false, cs.get("system"))
	_clock += d   # arrivals so far were stamped with the last frame's time
	_draw_trails()
	if client:
		return
	var f := Engine.get_physics_interpolation_fraction()
	for id in _snap:
		var s = arena.ships.get(id)
		if s == null or not is_instance_valid(s) or not (s.alive or s.wreck >= 0.0):
			continue
		var pc: Array = _snap[id]
		var prev: Transform3D = pc[0]
		var cur: Transform3D = pc[1]
		if prev == cur or not s.global_transform.is_equal_approx(cur):
			continue   # still, or moved outside the tick: draw as it is
		var x := prev.interpolate_with(cur, f)
		s.global_transform = x
		_shown[id] = [s, cur, s.global_transform]


func _draw_trails() -> void:
	var tps := float(Engine.physics_ticks_per_second)
	var tick_t := (float(Engine.get_physics_frames()) - 1.0 + Engine.get_physics_interpolation_fraction()) / tps
	var wall_t := _clock
	for id in _trails.keys():
		var tr: Trail = _trails[id]
		if not is_instance_valid(tr.node) or not tr.node.is_inside_tree():
			_trails.erase(id)
			continue
		tr.node.global_transform = tr.at(tick_t if tr.tick else wall_t - tr.delay())


## Late in a physics tick: remember where every ship ended up.
func _snapshot() -> void:
	if client:
		return
	var seen := {}
	for id in arena.ships:
		var s = arena.ships[id]
		if not is_instance_valid(s):
			continue
		seen[id] = true
		var cur: Transform3D = s.global_transform
		var old: Array = _snap.get(id, [])
		var prev: Transform3D = cur if old.is_empty() else old[1]
		var sys = s.get("system")
		if prev.origin.distance_squared_to(cur.origin) > 90000.0 or (old.size() > 2 and old[2] != sys):
			prev = cur   # a teleport (jump, respawn, another system): no in-between across it
		_snap[id] = [prev, cur, sys]
	for id in _snap.keys():
		if not seen.has(id):
			_snap.erase(id)


## Arrivals of one node: [time, transform], oldest first.
class Trail:
	var node: Node3D
	var tick := false
	var sys = null            # the node's system (space-local): a change snaps
	var samples: Array = []
	var gap := 1.0 / 30.0     # mean time between arrivals
	var jitter := 0.004       # mean spread of that time

	func add(t: float, x: Transform3D) -> void:
		if not samples.is_empty():
			var last: Array = samples[-1]
			if x.origin.distance_squared_to(last[1].origin) > 90000.0:
				samples.clear()   # a teleport: no in-between across it
			elif t - float(last[0]) > 0.0005:
				var g := clampf(t - float(last[0]), 0.001, 0.5)
				jitter = lerpf(jitter, absf(g - gap), 0.1)
				gap = lerpf(gap, g, 0.1)
			else:
				samples.pop_back()   # two in one frame: keep the newer
		samples.append([t, x])
		while samples.size() > 8:
			samples.pop_front()

	## How far behind the newest arrival to draw (network arrivals only).
	func delay() -> float:
		return clampf(gap + jitter * 2.5 + 0.004, 0.012, 0.25)

	func at(t: float) -> Transform3D:
		var n := samples.size()
		if n == 1 or t <= float(samples[0][0]):
			return samples[0][1]
		for i in range(n - 1, 0, -1):
			var a: Array = samples[i - 1]
			var b: Array = samples[i]
			if t >= float(a[0]):
				var span := maxf(float(b[0]) - float(a[0]), 0.0001)
				var k := (t - float(a[0])) / span
				# Past the newest: carry on its way for at most 50 ms, then wait.
				k = minf(k, 1.0 + 0.05 / span) if i == n - 1 else minf(k, 1.0)
				if k <= 1.0:
					return (a[1] as Transform3D).interpolate_with(b[1], k)
				var xa: Transform3D = a[1]
				var xb: Transform3D = b[1]
				return Transform3D(xb.basis, xb.origin + (xb.origin - xa.origin) * (k - 1.0))
		return samples[0][1]


class _Late extends Node:
	var owner_smooth: Smooth

	func _physics_process(_d: float) -> void:
		owner_smooth._snapshot()
