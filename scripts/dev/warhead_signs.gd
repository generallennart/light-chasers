extends Node2D
## The two warhead signs large and at the size of a store tile, in
## colour and in grey: are they told apart at a glance?
##   godot --path . --resolution 1280x720 res://scripts/dev/warhead_signs.tscn -- --row-out=FILE.png
const KINDS := ["antimatter_warhead", "strange_warhead"]
var out := "/tmp/warhead_signs.png"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--row-out="):
			out = a.trim_prefix("--row-out=")
	for i in 4:
		await get_tree().process_frame
	var pic := get_viewport().get_texture().get_image()
	pic.convert(Image.FORMAT_RGB8)
	var grey := pic.get_region(Rect2i(0, 0, 640, 720))
	grey.convert(Image.FORMAT_L8)
	grey.convert(Image.FORMAT_RGB8)
	pic.blit_rect(grey, Rect2i(0, 0, 640, 720), Vector2i(640, 0))
	pic.save_png(out)
	get_tree().quit()


func _draw() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color(0.03, 0.04, 0.07))
	var f := ThemeDB.fallback_font
	for k in 2:
		var x := 160.0 + 300.0 * k
		draw_string(f, Vector2(x - 140, 40), Items.KINDS[KINDS[k]].name, HORIZONTAL_ALIGNMENT_CENTER, 280, 22)
		EconDefs.draw_warhead(self, Vector2(x, 190), KINDS[k], 150.0)
		var cell := Vector2(x, 380)   # its square in the ship's store, eight times, twice (a 4K screen) and as it is
		for s: float in [8.0, 2.0, 1.0]:
			draw_rect(Rect2(cell - Vector2(5.5, 5.5) * s, Vector2(11, 11) * s), Color(1, 1, 1, 0.5), false, 1.0)
			EconDefs.draw_warhead(self, cell, KINDS[k], 8.0 * s)
			cell.y += 100.0
