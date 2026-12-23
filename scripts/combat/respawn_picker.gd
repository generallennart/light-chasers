extends Control
## Death view: where to wake (R opens it). One numbered row per place that
## could take you, each with its state and, greyed, the reason when it cannot
## (rules and words: Respawn). Press the number; R closes.
## Layout is the HUD thread's to restyle; the rows come from Respawn.row.

const W := 620.0
const ROW_H := 34.0
const PLATE := Color(0.03, 0.04, 0.07, 0.94)
const EDGE := Color("8ccbff")
const INK := Color("f2f4f8")
const DIM := Color(0.62, 0.65, 0.72)
const MARK := Color("f0e442")

var arena: Node
var controller: Node
var open := false
var _waited := 0   # the ship your respawn was headed for
var rows: Array = []   # [offer, [name, words, can pick]]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func dead(me: Dictionary) -> bool:
	return float(me.get("dead", 0.0)) > 0.0 and me.has("rs")


func _process(_delta: float) -> void:
	var me: Dictionary = controller.my()
	if not dead(me):
		open = false
		_waited = 0
	else:
		# The ship you waited for was taken: straight to the list (rule 12).
		var lost = arena.ships.get(_waited)
		if lost != null and lost.team != me.get("team", -1):
			open = true
		_waited = int(me.rs.get("to", 0))
	visible = open
	if open:
		var id := multiplayer.get_unique_id()
		rows = Respawn.offers(arena, id).map(func(o): return [o, Respawn.row(arena, id, o)])
		rows = rows.slice(0, 9)
		queue_redraw()


## True when the key was for the picker.
func key(event: InputEventKey) -> bool:
	if not event.pressed or event.echo or not dead(controller.my()):
		return false
	if event.keycode == KEY_R:
		open = not open
		return true
	if not open:
		return false
	var k := event.keycode - KEY_1
	if k >= 0 and k < rows.size():
		if rows[k][1][2]:
			controller._call("pick_respawn", [rows[k][0].id])
			open = false
		return true
	return false


func _draw() -> void:
	var vs := get_viewport_rect().size
	var f := ThemeDB.fallback_font
	var n := maxi(1, rows.size())
	var r := Rect2((vs.x - W) * 0.5, maxf(120.0, (vs.y - n * ROW_H - 84.0) * 0.5), W, n * ROW_H + 84.0)
	Clarity.add_block(r)
	draw_rect(r, PLATE)
	draw_rect(r, EDGE, false, 2.0)
	draw_string(f, r.position + Vector2(18, 30), "RESPAWN ELSEWHERE", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, INK)
	var to := int(controller.my().get("rs", {}).get("to", 0))
	var y := r.position.y + 48.0
	if rows.is_empty():
		draw_string(f, Vector2(r.position.x + 18, y + 22), "No ship or base of your team is left to take you.", HORIZONTAL_ALIGNMENT_LEFT, W - 36, 16, DIM)
	for i in rows.size():
		var words: Array = rows[i][1]
		var ok: bool = words[2]
		var chosen: bool = rows[i][0].id == to
		var c := INK if ok else DIM
		if chosen:
			draw_rect(Rect2(r.position.x + 8, y, 5, ROW_H - 6), MARK)
		if ok:
			var cap := Rect2(r.position.x + 20, y + 2, 24, 24)
			draw_rect(cap, Color(1, 1, 1, 0.12))
			draw_rect(cap, INK, false, 1.5)
			draw_string(f, cap.position + Vector2(0, 18), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 24, 16, INK)
		draw_string(f, Vector2(r.position.x + 56, y + 20), words[0], HORIZONTAL_ALIGNMENT_LEFT, 200, 16, c)
		draw_string(f, Vector2(r.position.x + 262, y + 20), words[1], HORIZONTAL_ALIGNMENT_LEFT, W - 276, 16, c)
		y += ROW_H
	draw_string(f, Vector2(r.position.x + 18, r.end.y - 14), "Press a number to wake there      R  close", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, DIM)
