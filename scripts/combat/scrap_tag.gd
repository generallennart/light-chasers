extends Label3D
## "SCRAP  Frigate Citadel" in a duel, where no galaxy declutter places names:
## over or under its wreck, wherever it stands clear of the target's bracket and
## name, INCOMING and the panels; with no such place it waits (QA, 24 Dec: it
## was drawn through the bracket).

const SPOTS := [70.0, -70.0, 130.0, -130.0]   # px of its own type under the wreck

var arena: Node
var drawn := Rect2()   # guard: where it stands on the screen, empty = hidden


func _process(_d: float) -> void:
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
	var size := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size) * k
	for y: float in SPOTS:
		var r := Rect2(p - Vector2(0.0, y * k) - size * 0.5, size).grow(4.0)
		if not _taken(r):
			offset = Vector2(0, y)
			drawn = r
			break
	visible = drawn.has_area()


static func _taken(r: Rect2) -> bool:
	var now := Engine.get_process_frames()
	if now - Clarity.target_bracket_frame <= 3 and Clarity.target_bracket.intersects(r):
		return true
	if now - Clarity.target_frame <= 3 and Clarity.target_label_rect.intersects(r):
		return true
	return Clarity.under_hud(r) or Clarity.incoming_now.intersects(r) or Clarity.incoming_keep.intersects(r) \
		or Clarity.card_windows.any(func(c: Rect2) -> bool: return c.intersects(r))
