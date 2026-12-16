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
## --no-smooth turns it off.

static var on := false
static var _inst: Smooth

var arena: Node
var _snap := {}     # ship id -> [prev xf, cur xf]
var _shown := {}    # ship id -> [ship, tick xf, shown xf]
var _late: Node


static func enable(arena_node: Node, yes: bool) -> void:
	on = yes
	if yes and _inst == null:
		_inst = Smooth.new()
		_inst.name = "Smooth"
		_inst.arena = arena_node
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
		if is_instance_valid(s) and s.global_transform.is_equal_approx(e[2]):
			s.global_transform = e[1]
	_shown.clear()


## Early in each drawn frame: ships to their in-between place.
func _process(_d: float) -> void:
	_restore()   # a frame with no tick since the last one: start from the tick values
	if arena == null:
		return
	var f := Engine.get_physics_interpolation_fraction()
	for id in _snap:
		var s = arena.ships.get(id)
		if s == null or not is_instance_valid(s) or not s.alive:
			continue
		var pc: Array = _snap[id]
		var prev: Transform3D = pc[0]
		var cur: Transform3D = pc[1]
		if prev == cur or not s.global_transform.is_equal_approx(cur):
			continue   # still, or moved outside the tick: draw as it is
		var x := prev.interpolate_with(cur, f)
		s.global_transform = x
		_shown[id] = [s, cur, s.global_transform]


## Late in a physics tick: remember where every ship ended up.
func _snapshot() -> void:
	var seen := {}
	for id in arena.ships:
		var s = arena.ships[id]
		if not is_instance_valid(s):
			continue
		seen[id] = true
		var cur: Transform3D = s.global_transform
		var old: Array = _snap.get(id, [])
		var prev: Transform3D = cur if old.is_empty() else old[1]
		if prev.origin.distance_squared_to(cur.origin) > 90000.0:
			prev = cur   # a teleport (jump, respawn): no in-between across it
		_snap[id] = [prev, cur]
	for id in _snap.keys():
		if not seen.has(id):
			_snap.erase(id)


class _Late extends Node:
	var owner_smooth: Smooth

	func _physics_process(_d: float) -> void:
		owner_smooth._snapshot()
