extends Node2D
## The four team shapes beside the eight race signs and the room signs, at the
## size of a crew chip, on the chip's own plate: which could be taken for
## another?
##   godot --path . --resolution 1280x720 res://scripts/dev/sign_row.tscn -- --row-out=FILE.png
var out := "/tmp/sign_row.png"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--row-out="):
			out = a.trim_prefix("--row-out=")
	for i in 4:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out)
	get_tree().quit()


func _draw() -> void:
	draw_rect(Rect2(0, 0, 1920, 1080), Color(0.03, 0.04, 0.07))
	_rows(20.0, 1.0)
	draw_set_transform(Vector2(0, 170), 0.0, Vector2(3, 3))
	_rows(0.0, 3.0)


func _rows(y: float, k: float) -> void:
	var f := ThemeDB.fallback_font
	var signs: Array = DirAccess.get_files_at("res://assets/icons/rooms")
	var rooms: Array = signs.filter(func(n): return n.ends_with(".png.import") and n.begins_with("bare_")).map(func(n): return n.trim_suffix(".png.import"))
	var x := 16.0
	for t in 4:   # as on a chip: shape, race, name
		var r := Rect2(x, y, 96, 24)
		draw_rect(r, Color(0.05, 0.07, 0.11, 0.92))
		draw_rect(r, Color(1, 1, 1, 0.3), false, 1.0)
		TeamSign.draw(self, r.position + Vector2(16, 12), 7.0, t)
		RaceSigns.draw(self, Rect2(r.position + Vector2(33, 5), Vector2(14, 14)), Skill.RACES.keys()[t * 2] if Skill.RACES is Dictionary else Skill.RACES[t * 2], Color.WHITE, k)
		draw_string(f, r.position + Vector2(51, 16), ["Anna", "Ben", "Cleo", "Dana"][t], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
		x += 102.0
	x = 16.0
	y += 34.0
	for t in 4:
		TeamSign.draw(self, Vector2(x + 12, y + 7), 7.0, t)
		x += 30.0
	x += 6.0
	for race: String in Skill.RACES:
		RaceSigns.draw(self, Rect2(x, y, 14, 14), race, Color.WHITE, k)
		x += 20.0
	x = 16.0
	y += 32.0
	for i in rooms.size():
		draw_texture_rect(RoomArt.tex(rooms[i]), Rect2(x, y, 14, 14), false, Color("7db8ff"))
		x += 20.0
		if i % 20 == 19:
			x = 16.0
			y += 20.0
