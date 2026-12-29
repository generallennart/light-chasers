class_name FitSpots
extends RefCounted
## Where the part in the hand fits and works: thin pale outlines on the grid
## (vision 2026-12-24). Only for parts with a rule about their place; hull or
## a room fits nearly everywhere. A place is good when the click would be fine:
## the same tests as the card at the mouse, a little of them every frame, so a
## giant never stutters.

const NEAR := 12             # outlines at once, the nearest to the mouse
const BUDGET_US := 3000      # work a frame
const REST_MS := 120
const PALE := Color(0.88, 0.94, 1.0)

var b   # the ship builder
var good: Array[Vector3i] = []   # places on this deck that do not overlap
var other = null                 # deck number with a place when this one has none
var done := false                # every place has been looked at
var _key := ""
var _taken := {}
var _aim := Vector3i.ZERO        # the cell under the mouse
var _twin = null                 # the mirror place of the last good one
var _mouse := Vector2.INF
var _moved := 0
var _todo: Array[Vector3i] = []
var _decks: Array = []           # decks still to look at


func _init(builder) -> void:
	b = builder


## Parts whose place decides whether they work.
static func ruled(t: String) -> bool:
	return DesignLib.has_nozzle(t) or DesignLib.works_ahead(t) or DroneGate.needs(t) or t == "pod"


func on() -> bool:
	return ruled(b.tool) and not b._hand_empty and not b.part_move.on() and not b.door_mode and not b.array_view.kit and not b.ghost_brush \
		and b.view_axis == 0 and not (b._guide != null and b._guide.active()) and not b._owner.is_empty()


## Call every frame. True when there is something new to draw.
func step(budget := BUDGET_US) -> bool:
	if not on():
		var had := _key != ""
		_key = ""
		good = []
		return had
	var k := "%s|%s|%d|%s|%s|%d|%d" % [b.tool, b.facing, b.rot, b.mirror, b.mirror_fb, b._rev, b.layer]
	var fresh := k != _key
	if fresh:
		_key = k
		good = []
		other = null
		done = false
		_taken = {}
		_todo = _around(b.layer)
		_decks = b._owner.keys().map(func(q): return q.y)
		_decks = range(_decks.min() - 1, _decks.max() + 2).filter(func(y): return y != b.layer)
		_decks.sort_custom(func(x, y): return absi(x - b.layer) < absi(y - b.layer))
	if done or b._ed_drag != 0:
		return fresh
	# A look at a giant can cost a frame or more: only while the mouse rests.
	var now := Time.get_ticks_msec()
	var at: Vector2 = b._ed.get_local_mouse_position() if b._ed else Vector2.ZERO
	if at != _mouse:
		_mouse = at
		_moved = now
	if now - _moved < REST_MS:
		return fresh
	var n := good.size()
	var until := Time.get_ticks_usec() + budget
	_aim = b._view_cell((at - b._ed_origin()) / b._ed_cs) if b._ed and b._hover_ok else Vector3i(0, b.layer, 0)
	while not done and not _enough() and Time.get_ticks_usec() < until:
		_look()
	return fresh or done or good.size() != n


## Twelve good places nearer than any place not looked at yet: the rest can wait.
func _enough() -> bool:
	if good.size() < NEAR or _todo.is_empty():
		return false
	var next := _far(_todo[_nearest()])
	return good.filter(func(p): return _far(p) <= next).size() >= NEAR


func _far(p: Vector3i) -> int:
	return (p.x - _aim.x) * (p.x - _aim.x) + (p.z - _aim.z) * (p.z - _aim.z)


func _nearest() -> int:
	var best := 0
	for i in _todo.size():
		if _far(_todo[i]) < _far(_todo[best]):
			best = i
	return best


func _look() -> void:
	if not _todo.is_empty():
		var i := _nearest()
		if _twin != null and _todo.has(_twin):   # the same on the other side, so both halves look alike
			i = _todo.find(_twin)
		var p: Vector3i = _todo.pop_at(i)
		_twin = null
		if _fine(p):
			if p.y != b.layer:
				other = p.y
				done = true
				return
			good.append(p)
			if b.mirror:
				_twin = b._mirror_of(p, DesignLib.footprint(b.tool, b.rot))
			for q in _cells(p):
				_taken[q] = true
	elif good.is_empty() and not _decks.is_empty():
		_todo = _around(_decks.pop_front())
	else:
		done = true


func _cells(p: Vector3i) -> Array:
	return DesignLib.covered([b.tool, p.x, p.y, p.z, "", "", b.rot])


## Places on deck y that touch the ship, from the middle line outward, so both
## halves of a ship get the same outlines.
func _around(y: int) -> Array[Vector3i]:
	var sz := DesignLib.footprint(b.tool, b.rot)
	var at := {}
	for q: Vector3i in b._owner:
		if absi(q.y - y) > 1:
			continue
		for dx in range(-sz.x, 2):
			for dz in range(-sz.z, 2):
				at[Vector3i(q.x + dx, y, q.z + dz)] = true
	var out: Array[Vector3i] = []
	out.assign(at.keys())
	var off := func(p: Vector3i) -> float: return absf(p.x + (sz.x - 1) * 0.5)
	out.sort_custom(func(m, n):
		if off.call(m) != off.call(n):
			return off.call(m) < off.call(n)
		return m.z < n.z if m.z != n.z else m.x < n.x)
	return out


## Would a click here be fine? Cheap questions first.
func _fine(p: Vector3i) -> bool:
	var sz := DesignLib.footprint(b.tool, b.rot)
	var f: String = b.facing if b._faces(b.tool) else ""
	var mine := _cells(p)
	if mine.any(func(q): return _taken.has(q)):
		return false
	var hit = b._blockers(p, sz)
	if hit == null or not hit.is_empty() or not b._touches_ship(p, sz) or b._why_not(p, sz, f) != "":
		return false
	if b._in_line(p, sz):   # a gun would shoot into it
		return false
	if not b._useless_after(p, sz, f).is_empty():
		return false
	if b.tool == "pod" and DesignLib.pod_way(mine, func(q): return b._owner.has(q) and not b._auto.has(b._owner[q]))[0] == "none":
		return false
	var keep := [b._bx_key, b._bx_val, b._bx_bay, b._bx_gate, b._bx_twins]   # the card's own answer
	b._dig_depth = 1   # a long new corridor is no plain good place, and dear to look for
	b._bx_key = ""
	b._af_key = ""
	var ok: bool = b._boxed_after(p, sz, f) == "" and not (DroneGate.needs(b.tool) and b._bx_gate != null and b._bx_gate.is_empty())
	b._dig_depth = 3
	b._bx_key = keep[0]
	b._bx_val = keep[1]
	b._bx_bay = keep[2]
	b._bx_gate = keep[3]
	b._bx_twins = keep[4]
	if not ok:
		return false
	# Last, where grey armour makes way for it or its lane: the whole ship as it would be. No check
	# may name the new part (the way to the cockpit laid open).
	if not mine.any(func(q): return b._owner.has(q)) and not DroneGate.needs(b.tool) and not DesignLib.works_ahead(b.tool):
		return true
	if b._af_key == "":   # a part nobody walks to: not tried yet
		b._put_back(b._try_place(p, sz, f))
	var issues: Array = DesignLib.check({"cells": b._af_list}).issues
	return not issues.any(func(it): return it.cells.any(func(q): return q in mine))


## The outlines to draw: the nearest to the mouse.
func near(mouse: Vector2) -> Array:
	var sz := DesignLib.footprint(b.tool, b.rot)
	var out := good.map(func(p): return b._cell_rect(p, sz))
	out.sort_custom(func(x, y): return x.get_center().distance_squared_to(mouse) < y.get_center().distance_squared_to(mouse))
	return out.slice(0, NEAR)


func draw(ed: Control) -> void:
	for r: Rect2 in near(ed.get_local_mouse_position()):
		ed.draw_rect(r.grow(-2.0), Color(PALE, 0.1))
		ed.draw_rect(r.grow(-1.0), Color(0, 0, 0, 0.7), false, 4.0)
		ed.draw_rect(r.grow(-1.0), Color(PALE, 0.9), false, 1.5)


## The one line when this deck has no good place, "" while there is one.
func say() -> String:
	if _key == "" or not done or not good.is_empty():
		return ""
	var nm: String = b._pname(b.tool)
	if other == null:
		return "No deck has a good place for %s: make room first." % nm
	return "No good place for %s on this deck, but on %s (%s)." % [nm, DesignLib.deck_name(other), "E" if other > b.layer else "Q"]
