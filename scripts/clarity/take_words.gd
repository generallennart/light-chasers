class_name TakeWords
extends Control
## Words beside another ship, seen from outside, when people are aboard it
## (plan specs/capture-outside-plan.md, vision 23 Dec):
##  - your own crew is aboard: a small white figure and a warning at your
##    target, because your shots can hurt them;
##  - somebody is taking it: who, and the seconds left (the one clock).
## The owners of that ship read the big plate and BEING TAKEN (capture_hud).
## Nobody is ever told that a ship has no crew left.

const FS := 15
const GAP := 10.0
const WARN := "your shots hurt them too"
const INK := Color("fffbe8")

var arena: Node
var controller: Node
var _last := {}   # ship id -> its plate last frame (Clarity.under_marks skips it)
var plates := {}  # ship id -> its plate this frame (guards)


## What a viewer of `team` reads beside ship s: {"lines": [...], "crew": n}.
## left < 0: nobody is taking it. target: it is the viewer's target.
static func say(owner_team: int, team: int, crew: int, taker: int, left: float, target: bool) -> Dictionary:
	var out := {"lines": [], "crew": crew}
	if owner_team == team:
		return out
	if left >= 0.0:
		if taker == team:
			out.lines.append("YOUR CREW IS TAKING IT · %d s" % ceili(left))
		else:
			out.lines.append("%s IS TAKING IT · %d s" % [Clarity.TEAM_NAMES[taker % 4], ceili(left)])
	elif crew > 0:
		out.lines.append("YOUR CREW ABOARD")
	if crew > 0 and target:
		out.lines.append(WARN)
	return out


## Living crew of `team` on foot or seated aboard s, you not counted.
static func friends(a: Node, s: Node, team: int) -> int:
	return a.crew_aboard_of(s, team)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	plates = {}
	var me: Dictionary = controller.my()
	var cam: Camera3D = controller._split._cams[0] if controller._split_on() else get_viewport().get_camera_3d()
	if cam == null or Clarity.map_open or Clarity.replay_on or int(me.get("walk", 0)) != 0:
		_last = {}
		return
	var team: int = me.get("team", 0)
	var mine = arena.ships.get(int(me.get("ship", 0)))
	var eye: Vector3 = mine.global_position if mine else cam.global_position
	for id in arena.ships:
		var s = arena.ships[id]
		if s == mine or s.team == team and s.wreck < 0.0 or not (s.alive or s.wreck >= 0.0) or not s.visible or not Clarity.fog_sees(eye, s):
			continue
		var taker := -1
		var left := -1.0
		var hud: Control = controller._cap_hud
		for p in hud._seen:
			if int(arena.crew.get(p, {}).get("capture", {}).get("ship", 0)) == id:
				taker = int(arena.crew[p].team)
				left = hud._left(p)
		var t := say(-1 if s.wreck >= 0.0 else s.team, team, friends(arena, s, team), taker, left, mine != null and mine.target_id == id)
		if t.lines.is_empty():
			continue
		var box := _ship_box(cam, s)
		if box.has_area():
			_plate(id, box, t)
	_last = plates


## The ship's bracket on the screen (the locked one as it is drawn).
func _ship_box(cam: Camera3D, s: Node) -> Rect2:
	var c: Vector3 = Smooth.pos(s)
	if cam.is_position_behind(c):
		return Rect2()
	var p := cam.unproject_position(c)
	if not Rect2(Vector2.ZERO, size).has_point(p):
		return Rect2()
	var r := clampf(p.distance_to(cam.unproject_position(c + cam.global_basis.x * s.radius)), 30.0, size.y * 0.3)
	return Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0)


func _plate(id: int, box: Rect2, t: Dictionary) -> void:
	var f := ThemeDB.fallback_font
	var lines: Array = t.lines
	var fig := (14.0 + (18.0 if t.crew > 1 else 0.0)) if t.crew > 0 else 0.0
	var w := fig + (6.0 if fig > 0.0 else 0.0) + f.get_string_size(lines[0], HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x
	for l: String in lines.slice(1):
		w = maxf(w, f.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x)
	var sz := Vector2(w + 16.0, lines.size() * (FS + 5.0) + 7.0)
	var c := box.get_center()
	var own: Rect2 = _last.get(id, Rect2())
	var others: Array = Clarity.card_windows + controller._split._names_placed + controller._markers._names_placed
	var at := Rect2()
	for p: Vector2 in [Vector2(c.x - sz.x * 0.5, box.end.y + GAP), Vector2(c.x - sz.x * 0.5, box.end.y + GAP + 24.0),
			# pushed aside by a window at the screen's edge: under the bracket's near corner
			Vector2(box.end.x - sz.x, box.end.y + GAP), Vector2(box.position.x, box.end.y + GAP),
			Vector2(box.end.x + GAP, c.y - sz.y * 0.5), Vector2(box.position.x - GAP - sz.x, c.y - sz.y * 0.5),
			Vector2(c.x - sz.x * 0.5, box.position.y - GAP - 24.0 - sz.y), Vector2(c.x - sz.x * 0.5, box.end.y - sz.y - 6.0)]:
		var r := Rect2(p, sz)
		if Rect2(Vector2.ZERO, size).grow(-6.0).encloses(r) and not Clarity.under_hud(r) and not r.intersects(Clarity.own_ship_rect) \
				and not others.any(func(o: Rect2) -> bool: return o.intersects(r)) and not plates.values().any(func(o: Rect2) -> bool: return o.intersects(r)):
			at = r
			break
	if not at.has_area():
		if t.crew == 0:
			return   # no room: the ship itself still shows it
		at = Rect2(Vector2(clampf(c.x - sz.x * 0.5, 6.0, size.x - sz.x - 6.0), clampf(box.end.y - sz.y - 6.0, 6.0, size.y * 0.6)), sz)
	draw_rect(at, Color(0.02, 0.03, 0.06, 0.9))
	# A pale edge, so the plate shows on black sky too; stronger when it is
	# about your own people.
	draw_rect(at, Color(INK, 0.9 if t.crew > 0 else 0.4), false, 1.5 if t.crew > 0 else 1.0)
	var x := at.position.x + 8.0
	if fig > 0.0:
		figure(self, Vector2(x + 7.0, at.position.y + 4.0), FS + 2.0)
		if t.crew > 1:
			draw_string(f, Vector2(x + 15.0, at.position.y + FS + 3.0), "×%d" % t.crew, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
		x += fig + 6.0
	draw_string(f, Vector2(x, at.position.y + FS + 3.0), lines[0], HORIZONTAL_ALIGNMENT_LEFT, -1, FS, INK)
	for i in range(1, lines.size()):
		draw_string(f, Vector2(at.position.x + 8.0, at.position.y + FS + 3.0 + i * (FS + 5.0)), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, FS, INK)
	plates[id] = at
	Clarity.add_mark(at)


## A small standing figure, h px high, its head at the top of `top`.
static func figure(c: CanvasItem, top: Vector2, h: float) -> void:
	c.draw_circle(top + Vector2(0, h * 0.17), h * 0.17, INK)
	c.draw_colored_polygon(PackedVector2Array([top + Vector2(-h * 0.26, h * 0.4), top + Vector2(h * 0.26, h * 0.4),
		top + Vector2(h * 0.2, h * 0.72), top + Vector2(h * 0.14, h), top + Vector2(-h * 0.14, h), top + Vector2(-h * 0.2, h * 0.72)]), INK)
