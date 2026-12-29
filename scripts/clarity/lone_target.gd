class_name LoneTarget
extends RefCounted
## A target window shows its ship alone (vision, 28 Dec: a second ship peeked out
## under the title, cut in half). Every other ship near it goes to the layer only
## the main view draws, your own too: vision wants it whole there or not at all,
## and even a small ship that touches a frigate does not fit beside it. Cloaking
## ships are left alone, they change their layers themselves.

const NEAR := 400.0    # m: the window draws no farther behind its ship
const AGAIN := 0.5     # s: parts built since then follow

## Never the nodes themselves as keys: once one was freed and a new one got its
## memory, a loop over them never ended and the host stood still at a jump (QA,
## 29 Dec; tools/nodekey_check.py looks for more of that kind).
var moved := {}        # ship id -> {instance id of a node: its layers before}; guard
var _next := 0.0


## shown: the ships in windows now, [] = no window is open.
func step(arena: Node, shown: Array, t: float) -> void:
	var want := {}
	if not shown.is_empty():
		for id in arena.ships:
			var o = arena.ships[id]
			if o in shown or not (o.alive or o.wreck >= 0.0) or int(o.cloak) != 0:
				continue
			if shown.any(func(s: Node) -> bool: return Clarity.here(o) and o.global_position.distance_to(s.global_position) < NEAR + o.radius + s.radius * 6.0):
				want[id] = o
	for id in moved.keys():
		if not want.has(id):
			_back(id)
	var again := t >= _next
	if again:
		_next = t + AGAIN
	for id in want:
		if again or not moved.has(id):
			_away(want[id], moved.get_or_add(id, {}))


func _away(n: Node, was: Dictionary) -> void:
	if n is VisualInstance3D and not n is Light3D and not n is VisibleOnScreenNotifier3D and n.layers & 1:   # (that one draws nothing)
		was[n.get_instance_id()] = n.layers
		n.layers = n.layers & ~1 | Clarity.LAYER_FAR
	for c in n.get_children():
		_away(c, was)


func _back(id: int) -> void:
	var was: Dictionary = moved[id]
	for k: int in was:
		var n := instance_from_id(k) as VisualInstance3D
		if n != null and n.layers == (was[k] & ~1 | Clarity.LAYER_FAR):   # else somebody else has set it since
			n.layers = was[k]
	moved.erase(id)
