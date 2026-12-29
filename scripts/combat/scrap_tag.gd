extends Label3D
## "SCRAP  Frigate Citadel" in a duel, where no galaxy declutter places names:
## under or over its wreck, wherever it stands clear of the target's bracket and
## name, INCOMING and the panels; with no such place it waits (QA, 24 Dec: it
## was drawn through the bracket). It stays where it is as long as that is free,
## and goes to another place by fading, never in a jump and never onto the hull
## it names (integration, 24 Dec). Wrecks in one heap have one name with a count,
## and no name lies on another (QA, 28 Dec: five on each other in a big Skirmish).

const GAP := 10.0      # px between the hull and the name
const OUT := 0.15      # s to fade away, and
const IN := 0.25       # s to come back elsewhere

const HEAP := 90.0     # px between two wrecks that share a name
const WIDE := 220.0     # px from the wreck that has the name
const APART := 130.0   # ... until they are so far apart

static var _tags: Array = []   # every tag there is
static var _frame := -1

var arena: Node
var piece := {}        # of arena.scraps
var own := ""          # its own words, without a count
var at := Vector2.INF  # its wreck on the screen last frame, INF = not in the picture
var near := INF        # m to the eye
var heap := 1          # wrecks it speaks for, 0 = another one speaks for it
var _head: Node        # the tag that speaks for it
var hull := AABB()     # of the wreck, in its parent's space
var drawn := Rect2()   # guard: where it stands on the screen, empty = hidden or on its way out

var body := Rect2()    # guard: the wreck on the screen

var _spot := -1        # which of _spots it stands in
var _a := 0.0
@onready var _full := [modulate.a, outline_modulate.a]


func _ready() -> void:
	own = text
	_tags.append(self)


func _exit_tree() -> void:
	_tags.erase(self)


## Once a frame, nearest first: who speaks for whom.
static func _sort() -> void:
	if _frame == Engine.get_process_frames():
		return
	_frame = Engine.get_process_frames()
	_tags.sort_custom(func(a, b): return a.near < b.near)
	var was := {}
	for t in _tags:
		was[t] = t._head
	for t in _tags:
		t.heap = 1
		var to: Node = null
		for o in _tags:   # the nearer ones: beside one of a heap is in it, as long as the heap is not wide
			if o == t:
				break
			var h: Node = o if o._head == null else o._head
			if t.at.is_finite() and o.at.is_finite() and t.at.distance_to(o.at) < (APART if was.get(t) == h else HEAP) and t.at.distance_to(h.at) < WIDE:
				to = h
				break
		t._head = to
		if to != null:
			t.heap = 0
			to.heap += 1


func _process(delta: float) -> void:
	_sort()
	drawn = Rect2()
	at = Vector2.INF
	near = INF
	var ctl: Node = arena.controller if is_instance_valid(arena) else null
	if ctl == null:
		return
	var split: Control = ctl._split if ctl._split_on() else null
	var cam: Camera3D = split._cams[0] if split else get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(global_position):
		return
	var p: Vector2 = split._project(0, global_position) if split else cam.unproject_position(global_position)
	at = p
	near = cam.global_position.distance_to(global_position)
	text = own if heap < 2 else "SCRAP · %d wrecks" % heap
	var high: float = split.half_rect(0).size.y if split else get_viewport().get_visible_rect().size.y
	var k := pixel_size * high / (2.0 * tan(deg_to_rad(cam.fov) * 0.5))   # screen px for one of its own
	var f := font if font else ThemeDB.fallback_font
	var words := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size) * k
	body = _body(cam, split, p)
	var mid := body.get_center().x
	# Under the hull, over it, and a line farther off on either side.
	var ys := [body.end.y + GAP + words.y * 0.5, body.position.y - GAP - words.y * 0.5]
	ys += [ys[0] + words.y, ys[1] - words.y]
	var rects := ys.map(func(y: float) -> Rect2: return Rect2(Vector2(mid, y) - words * 0.5, words).grow(4.0))
	var late: bool = float(piece.get("t", INF)) < Scrap.IN_FIRE
	var free := heap > 0 and not late and _spot >= 0 and not _held(rects[_spot])
	if not free and not late and _a <= 0.0 and heap > 0:
		_spot = -1
		for i in rects.size():
			if not _held(rects[i]):
				_spot = i
				free = true
				break
	_a = clampf(_a + (delta / IN if free else -delta / OUT), 0.0, 1.0)
	visible = _a > 0.0 and _spot >= 0
	if not visible:
		return
	offset = Vector2(mid - p.x, p.y - ys[_spot]) / k
	modulate.a = _full[0] * _a
	outline_modulate.a = _full[1] * _a
	if free:
		drawn = rects[_spot]


## Taken by the HUD, or by the name of a nearer wreck.
func _held(r: Rect2) -> bool:
	return _taken(r) or _tags.any(func(t: Node) -> bool: return t != self and t.near < near and t._spot >= 0 and t._a > 0.0 and t.drawn.intersects(r))


## The wreck on the screen.
func _body(cam: Camera3D, split: Control, p: Vector2) -> Rect2:
	var out := Rect2(p, Vector2.ZERO)
	if not hull.has_volume():
		return out
	var first := true
	for i in 8:
		var at: Vector3 = get_parent().global_transform * hull.get_endpoint(i)
		if cam.is_position_behind(at):
			continue
		var q: Vector2 = split._project(0, at) if split else cam.unproject_position(at)
		out = Rect2(q, Vector2.ZERO) if first else out.expand(q)
		first = false
	return out


static func _taken(r: Rect2) -> bool:
	var now := Engine.get_process_frames()
	if now - Clarity.target_bracket_frame <= 3 and Clarity.target_bracket.intersects(r):
		return true
	if now - Clarity.target_frame <= 3 and Clarity.target_label_rect.intersects(r):
		return true
	return Clarity.under_hud(r) or Clarity.incoming_now.intersects(r) or Clarity.incoming_keep.intersects(r) \
		or Clarity.card_windows.any(func(c: Rect2) -> bool: return c.intersects(r))
