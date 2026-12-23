extends Control
## Dev aid (clarity): the clone-cockpit mark in every state, at the sizes the
## HUD uses, on dark, coloured and bright grounds.
## xvfb-run godot --rendering-driver opengl3 --path . --resolution 1280x720 res://scripts/dev/station_mark_sheet.tscn -- --out=/tmp/marks.png
const STATES := ["", "idle", "forming", "broken"]


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--out="))
	get_tree().quit()


func _draw() -> void:
	var f := ThemeDB.fallback_font
	var words := ["medbay ship (no mark)", "idle", "someone forming", "broken or no energy"]
	for i in words.size():
		draw_string(f, Vector2(30 + i * 248, 30), words[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
	var grounds := [Color("05070c"), Color("7a4a58"), Color("e8dcc0")]
	var rows := [[13, Clarity.glow(1), "DART 412 m"], [14, Clarity.glow(0), "RANGER 355 m"], [14, Clarity.glow(2), "DART 290 m"], [14, Clarity.glow(3), "DART 290 m"], [20, Clarity.TARGET, "TARGET  DART  300 m"]]
	for g in grounds.size():
		var y0 := 46.0 + g * 224.0
		draw_rect(Rect2(0, y0, 1280, 220), grounds[g])
		for r in rows.size():
			var fs: int = rows[r][0]
			var y := y0 + 34.0 + r * 41.0
			for i in STATES.size():
				var x := 30.0 + i * 248.0
				var mw := StationMark.width(fs) if STATES[i] != "" else 0.0
				var w: float = f.get_string_size(rows[r][2], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + mw
				draw_rect(Rect2(x - 4, y - fs - 1, w + 8, fs + 7), Color(0.02, 0.03, 0.06, 0.86))
				draw_string(f, Vector2(x + mw, y), rows[r][2], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, rows[r][1])
				if mw > 0.0:
					StationMark.draw(self, Vector2(x, y), fs, rows[r][1], STATES[i])
