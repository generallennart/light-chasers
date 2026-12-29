class_name SitsStill
extends RefCounted
## A pilot under fire who does nothing (critic, vision, 30 Dec: 50 s of it, and the one
## thing that helps stood small at the end of a row): after WAITS seconds ONE large order.
## Against one ship of your size or smaller: lock on, until the first lock of the match.
## Against more or a bigger one, or without a gun that fires: leave. This says which one stands, HUD draws it in the
## place of the boost line.

const WAITS := 4.0      # s under fire without a key
const BIGGER := 1.25    # so many times my cells is "bigger"
const HELD := 1.5       # s it stands at least, so that it can be read

var order: Array = []   # [key, words, "lock" | "leave"], [] = none
var locked := false     # this match: the first lock has been
var _match := 0
var _still := 0.0
var _since := 0.0


## Every frame at the helm. `acts`: a flight key, SHIFT, a shot or a lock now.
## `foes`: the enemies who fire at us. `free`: nothing graver has the place.
func step(arena: Node, s: Node, foes: Array, acts: bool, lock_now: bool, free: bool, delta: float) -> Array:
	if arena.get_instance_id() != _match:
		_match = arena.get_instance_id()
		locked = false
	locked = locked or lock_now
	_since += delta
	if not free or foes.is_empty() or lock_now:   # the last warning, a jump, a lock: at once
		_still = 0.0
		order = []
		return order
	_still = 0.0 if acts else _still + delta
	if acts and _since >= HELD:
		order = []
	elif _still >= WAITS or not order.is_empty():
		var now := which(arena, s, foes, locked)
		if order.is_empty() or now.is_empty() or now[2] != order[2]:
			_since = 0.0
		order = now
	return order


static func which(arena: Node, s: Node, foes: Array, had_lock: bool) -> Array:
	if JumpPlate.guns_to(s) <= 0.0 or foes.size() > 1 or foes.any(func(o: Node) -> bool: return o.total_cells > s.total_cells * BIGGER):
		if FirstBreak.can_leave(s, arena):
			return ["HOLD " + Keybinds.label("jump").to_upper(), "jump out of here, %d s" % ceili(ShipSystems.emergency_secs(s, arena)), "leave"]
		foes.sort_custom(func(a: Node, b: Node) -> bool: return a.global_position.distance_squared_to(s.global_position) < b.global_position.distance_squared_to(s.global_position))
		var w := JumpPlate.way(s, foes[0], null)
		var hold := KeyWords._caps("S")
		return [w[0], str(w[1]).to_lower().replace("hold " + hold.to_lower(), "hold " + hold), "leave"]   # a key keeps its capital
	return [] if had_lock else ["RIGHT CLICK", "lock on: your nose turns to them", "lock"]
