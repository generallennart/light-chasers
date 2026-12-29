class_name PartMove
## A part taken by the mouse with an empty hand and dragged to another place
## (cold run of 29 Dec: there was no way to move one). While it hangs on the
## mouse it is off the ship, so every line, colour and card is the one a new
## part has. It keeps its facing, its gunner and its doors; with Mirror on its
## copy goes along. It never counts more or fewer parts than before, and never
## takes another's place. One Undo takes it back.

var b: Node
var _from := Vector3i.ZERO   # the cell the mouse went down on
var _press := Vector2.ZERO
var _armed := false          # pressed on a part, not gone half a cell yet
var _items := []             # [[anchor, entry], ...], the one in hand first
var _doors := []             # [[door, item, on], ...] on the sides of what moves
var _was := []
var _undos := []
var _redos := []
var _keep := []
var before := []   # the ship's parts before, for the card: "speed 8 -> 7 m/s"


func _init(builder: Node) -> void:
	b = builder


func on() -> bool:
	return not _items.is_empty()


## A part is on the mouse, or the mouse is down on one.
func held() -> bool:
	return _armed or on()


## The mouse goes down on a part, the hand empty.
func press(cell: Vector3i, at: Vector2) -> bool:
	_armed = b._hand_empty and not b.door_mode and b._owner.has(cell) and not b._auto.has(b._owner[cell])
	_from = cell
	_press = at
	return _armed


## The mouse moved with the button down. Under half a cell nothing happens.
func drag(at: Vector2) -> void:
	if _armed and at.distance_to(_press) >= maxf(6.0, b._ed_cs * 0.5):
		_armed = false
		_lift()


## Where the held part stands when the mouse is over this cell.
func anchor(cell: Vector3i) -> Vector3i:
	return _items[0][0] + cell - _from


func _lift() -> void:
	if not b._owner.has(_from):
		return
	var a: Vector3i = b._owner[_from]
	var e: Array = b.cells[a]
	_was = b._state()
	before = b._entries()
	_undos = b._undo.duplicate()
	_redos = b._redo.duplicate()
	_keep = [b.tool, b.seat, b.facing, b.rot, b.ghost_brush, b.mirror, b.mirror_fb]
	b._snapshot()
	b.tool = e[0]
	b.seat = e[1] if DesignLib.is_weapon(e[0]) else b.seat
	b.facing = e[2]
	b.rot = e[3]
	b.ghost_brush = e[4]
	var all: Array = b._twins(a, DesignLib.footprint(e[0], e[3]), e[2])
	var two := all.filter(func(k): return b.cells.has(k[0]) and not b._auto.has(k[0]) and b.cells[k[0]][0] == e[0] and b.cells[k[0]][3] == e[3])
	if two.size() != all.size() or all.size() == 1:   # no copy there: it goes alone and gets none
		two = [[a, e[2]]]
		b.mirror = false
		b.mirror_fb = false
	_items = two.map(func(k): return [k[0], b.cells[k[0]].duplicate()])
	_doors = []
	for i in _items.size():
		var mine := {}
		for q in _cells(i, _items[i][0]):
			mine[q] = true
		for list in [b.doors, b._door_off]:
			for k: Vector4i in list:
				if Doorways.cells_of(k).filter(func(q): return mine.has(q)).size() == 1:
					_doors.append([k, i, list == b.doors])
	b._hand_empty = false
	b._way_key = ""
	for it in _items:
		b._do_op({"op": "remove", "at": it[0]})
	b._reskin()
	b._rebuild()
	b._say("Let go where %s shall stand. Esc puts it back." % _what())


func _cells(i: int, at: Vector3i) -> Array:
	var e: Array = _items[i][1]
	return DesignLib.covered([e[0], at.x, at.y, at.z, "", "", e[3]])


func _what() -> String:
	return "the " + b._pname(_items[0][1][0]) + (" and its mirror copy" if _items.size() == 2 else ("" if _items.size() == 1 else " and its copies"))


func _spots(p: Vector3i) -> Array:
	return b._twins(p, DesignLib.footprint(b.tool, b.rot), b.facing).map(func(k): return k[0])


## Why it cannot stand here as a whole ("" when it can): the card's words.
func why(p: Vector3i) -> String:
	if _spots(p).size() != _items.size():
		return "X  Its mirror copy has no room beside it"
	return ""


## The mouse lets go.
func drop() -> void:
	_armed = false
	if not on():
		return
	var p: Vector3i = b._hover
	if not b._hover_ok or p == _items[0][0]:
		back("Put back: nothing changed.")
		return
	var sz := DesignLib.footprint(b.tool, b.rot)
	var to := _spots(p)
	var no := ""
	if why(p) != "":
		no = why(p)
	else:
		for i in to.size():
			var f: String = b.facing if i == 0 else str(_items[i][1][2])
			if not b._fits(to[i], sz) or b._exhaust_conflict(to[i], b.tool, f, b.rot) != "":
				no = b._why_not(to[i], sz, f)
				break
	if no != "":
		back("Put back: %s." % no.trim_prefix("X  ").trim_suffix("."))
		b._sfx("build_invalid")
		return
	var said := "Moved %s. One Undo puts %s back." % [_what(), "it" if _items.size() == 1 else "them"]
	for i in to.size():
		b._do_op({"op": "place", "at": to[i], "e": _items[i][1]})
	for d in _doors:
		var by: Vector3i = to[d[1]] - _items[d[1]][0]
		var k: Vector4i = d[0] + Vector4i(by.x, by.y, by.z, 0)
		(b.doors if d[2] else b._door_off)[k] = true
	_rest()
	b._reskin()
	b._last_put = p
	b._rebuild()
	b._sfx("build_place")
	b._say(said)


## Everything as it was before the mouse took it.
func back(word := "") -> void:
	_armed = false
	if not on():
		return
	var was := _was
	_rest()
	b._restore(was)
	b._undo = _undos
	b._redo = _redos
	b._say(word)


## The hand is empty again, with the choices made before.
func _rest() -> void:
	_items = []
	b.tool = _keep[0]
	b.seat = _keep[1]
	b.facing = _keep[2]
	b.rot = _keep[3]
	b.ghost_brush = _keep[4]
	b.mirror = _keep[5]
	b.mirror_fb = _keep[6]
	b._way_key = ""
	b._hand_empty = true


## Another drawing came onto the grid under it.
func forget() -> void:
	_armed = false
	if on():
		_rest()


## Where it stood, dashed.
func draw() -> void:
	for i in _items.size():
		var e: Array = _items[i][1]
		if _items[i][0].y == b.layer:
			b._dashed_rect(b._cell_rect(_items[i][0], DesignLib.footprint(e[0], e[3])), Color(1, 1, 1, 0.6))
