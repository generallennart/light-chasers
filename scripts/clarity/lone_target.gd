class_name LoneTarget
extends RefCounted
## A target window shows its ship alone (vision, 28 Dec: a second ship peeked out
## under the title, cut in half). Every other ship near it goes to the layer only
## the main view draws, your own too: vision wants it whole there or not at all,
## and even a small ship that touches a frigate does not fit beside it. Cloaking
## ships are left alone, they change their layers themselves.

const NEAR := 400.0    # m: the window draws no farther behind its ship
const AGAIN := 0.5     # s: what was built deeper in a ship since then follows; what joins the ship itself (a hit's glow, sparks) follows in the same frame

## Never the nodes themselves as keys: once one was freed and a new one got its
## memory, a loop over them never ended and the host stood still at a jump (QA,
## 29 Dec; tools/nodekey_check.py looks for more of that kind).
var moved := {}        # ship id -> {instance id of a node: its layers before}; guard
var _heard := {}       # ship id -> its instance id
var _seen_at := {}     # ship id -> when it was last looked through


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
	# One ship in a picture is looked through again, the longest waiting first: all of
	# them in one was a stutter twice a second.
	var again := -1
	for id in want:
		if moved.has(id) and t >= float(_seen_at.get(id, 0.0)) + AGAIN and (again < 0 or _seen_at[id] < _seen_at[again]):
			again = id
	for id in want:
		if not moved.has(id):
			want[id].child_entered_tree.connect(_joined.bind(id), CONNECT_DEFERRED)
			_heard[id] = want[id].get_instance_id()
		if id == again or not moved.has(id):
			_seen_at[id] = t
			_away(want[id], moved.get_or_add(id, {}))


## A hit beside the target stood alone in its window for up to half a second.
## (Bound to the object: when the match is gone, so is the call.)
func _joined(n: Node, id: int) -> void:
	if moved.has(id) and is_instance_valid(n) and n.is_inside_tree():
		_away(n, moved[id])


func _away(n: Node, was: Dictionary) -> void:
	# The engine looks through the ship: node by node in script it was 12 ms, twice a second.
	var all: Array[Node] = n.find_children("*", "VisualInstance3D", true, false)
	if n is VisualInstance3D:
		all.append(n)
	for v: VisualInstance3D in all:
		if v.layers & 1 and not v is Light3D and not v is VisibleOnScreenNotifier3D:   # (that one draws nothing)
			was[v.get_instance_id()] = v.layers
			v.layers = v.layers & ~1 | Clarity.LAYER_FAR


func _back(id: int) -> void:
	var was: Dictionary = moved[id]
	for k: int in was:
		var n := instance_from_id(k) as VisualInstance3D
		if n != null and n.layers == (was[k] & ~1 | Clarity.LAYER_FAR):   # else somebody else has set it since
			n.layers = was[k]
	moved.erase(id)
	var ship: Object = instance_from_id(_heard.get(id, 0))
	if ship != null:
		ship.child_entered_tree.disconnect(_joined)
	_heard.erase(id)
	_seen_at.erase(id)
