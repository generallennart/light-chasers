extends Control
## The pilot's ram gauge under the RAM words of the status line: closing speed
## on a short bar with a notch where a ram starts to hurt (vision, 23 Dec).

const SIZE := Vector2(180.0, 7.0)
const TOP := 20.0   # m/s at the full bar
const COL := Color("fffbe8")

var controller: Node
var drawn := Rect2()   # guard


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


static func words(ram: Dictionary) -> String:
	if ram.is_empty():
		return ""
	# Rounded down: a bar short of the notch never reads "8 m/s".
	var v := "RAM  %d m/s   " % floori(maxf(ram.speed, 0.0))
	if ram.speed < Defs.RAM_MIN_SPEED:
		return v + "TOO SLOW, %d m/s hurts" % int(Defs.RAM_MIN_SPEED)
	if ram.hits and ram.get("plates", false):
		return v + "HITS SPIKE PLATES"
	return v + ("HITS" if ram.hits else "MISSES")


func _draw() -> void:
	drawn = Rect2()
	var ram: Dictionary = controller.ram_now
	var b: Rect2 = Clarity.status_block
	if ram.is_empty() or b.size.x <= 0.0 or Clarity.sheet_no_aim:   # without its words it says nothing on a sheet
		return
	var r := Rect2(Vector2(b.get_center().x - SIZE.x / 2.0, b.position.y - SIZE.y - 5.0), SIZE)
	drawn = r.grow(3.0)
	Clarity.add_block(drawn)
	draw_rect(drawn, Color(0.02, 0.03, 0.06, 0.86))
	var f := clampf(ram.speed / TOP, 0.0, 1.0)
	draw_rect(Rect2(r.position, Vector2(SIZE.x * f, SIZE.y)), COL if ram.speed >= Defs.RAM_MIN_SPEED else Color("8a94a8"))
	draw_rect(r, Color(COL, 0.6), false, 1.0)
	var x := r.position.x + SIZE.x * Defs.RAM_MIN_SPEED / TOP
	draw_line(Vector2(x, r.position.y - 4.0), Vector2(x, r.end.y + 3.0), Color.BLACK, 4.0)
	draw_line(Vector2(x, r.position.y - 4.0), Vector2(x, r.end.y + 3.0), COL, 2.0)
