extends Label3D
## "SCRAP  Frigate Citadel" in a duel, where no galaxy declutter places names:
## under or over its wreck, wherever it stands clear of the target's bracket and
## name, INCOMING and the panels; with no such place it waits (QA, 24 Dec: it
## was drawn through the bracket). It stays where it is as long as that is free,
## and goes to another place by fading, never in a jump and never onto the hull
## it names (integration, 24 Dec).

const GAP := 10.0      # px between the hull and the name
const OUT := 0.15      # s to fade away, and
const IN := 0.25       # s to come back elsewhere

var arena: Node
var piece := {}        # of arena.scraps
var hull := AABB()     # of the wreck, in its parent's space
var drawn := Rect2()   # guard: where it stands on the screen, empty = hidden or on its way out

var body := Rect2()    # guard: the wreck on the screen

var _spot := -1        # which of _spots it stands in
var _a := 0.0
@onready var _full := [modulate.a, outline_modulate.a]


func _process(delta: float) -> void:
	drawn = Rect2()
	var ctl: Node = arena.controller if is_instance_valid(arena) else null
	if ctl == null:
		return
	var split: Control = ctl._split if ctl._split_on() else null
	var cam: Camera3D = split._cams[0] if split else get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(global_position):
		return
	var p: Vector2 = split._project(0, global_position) if split else cam.unproject_position(global_position)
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
	var free := not late and _spot >= 0 and not _taken(rects[_spot])
	if not free and not late and _a <= 0.0:
		_spot = -1
		for i in rects.size():
			if not _taken(rects[i]):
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
