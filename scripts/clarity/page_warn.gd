class_name PageWarn
extends Control
## What is about to hurt you, over every page that covers the view: yard, post,
## Exchange, builder, map, F1 help, sheets (vision, 29 Dec). ONE function and one
## line for all of them; the deadliest first.
## A page says each frame that it stands (`page`) and where in its head the line
## may go; without that it stands right above the page. While `on()`, the page
## draws nothing of its own in that place, and the plates behind the page wait.

const H := 26.0
const YOU := Color("fffbe8")
const RED := Color(1.0, 0.45, 0.35)   # the two rules of the line, never its letters
const SIGN := 24.0   # what the sign takes before the words
## Over a page that leaves the top of the view free (both maps, F1): one place.
const TOP := 18.0

static var _page := Rect2()
static var _head := Rect2()
static var _page_frame := -10
static var _on_frame := -10
static var said := ""             # guard: the line on screen, "" = none
static var said_rect := Rect2()   # guard: where
static var said_sign := ""        # guard: "octagon", "triangle" or ""
static var said_at := 0.0         # guard: x where the words begin

var controller: Node
var arena: Node


## The place for a page that leaves the top of the view free.
static func top(vs: Vector2) -> Rect2:
	return Rect2(0.0, TOP, vs.x, H)


static func page(r: Rect2, head := Rect2()) -> void:
	_page = r
	_head = head
	_page_frame = Engine.get_process_frames()


## A page covers the view.
static func up() -> bool:
	return Engine.get_process_frames() - _page_frame <= 2


## The page that covers the view, empty without one.
static func page_now() -> Rect2:
	return _page if up() else Rect2()


## The line stands: its place in the page's head is taken.
static func on() -> bool:
	return Engine.get_process_frames() - _on_frame <= 2


## The open window together with the line above it: news keeps off both.
static func over(modal: Rect2) -> Rect2:
	return modal.merge(said_rect) if on() and modal.has_area() and said_rect.has_area() else modal


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_priority = 50   # after the pages and the warnings


func _process(_delta: float) -> void:
	queue_redraw()


## Everything that hurts you or is about to, [words, ink, it is about you (YOU
## chip), sign (DangerSign)], the deadliest first (vision, 29 Dec): fire and no air where you are,
## what kills the ship on touch, shots (at the ship or at you: one thing), then
## what only hurts.
func dangers() -> Array:
	var me: Dictionary = controller.my()
	var out: Array = []
	if me.is_empty() or float(me.get("dead", 0.0)) > 0.0:
		return out
	var walks: bool = int(me.get("walk", 0)) != 0
	var on: Node = arena.ships.get(int(me.walk) if walks else int(me.get("ship", 0)) if me.get("seat", "") != "" else 0)
	if on != null and on.alive and on.wreck < 0.0:
		var t: Vector3i = ShipInterior.tile_of(controller._walk_pos) if walks else ShipInterior.seat_tile(on, me.seat)
		if controller.walk_hud.room_burns(on, t) and not Skill.race(me).has("fireproof"):
			out.append(["THIS ROOM: FIRE", Color.WHITE, true, "triangle"])
		var br := Hazards.breath(on, t, me)
		if br.left >= 0.0:
			out.append([controller.walk_hud.air_words(br.air), Color.WHITE, true, "triangle"])
	var ship: Node = arena.ships.get(int(me.get("ship", 0)))
	var coming := ""
	if ship != null and ship.alive:
		var body: String = "" if controller.ship_first else controller._body_warn.deadly()
		if body != "":
			out.append([one_line(body), Color.WHITE, false, "octagon"])
		if controller._incoming.text != body and not controller._incoming.text.begins_with(controller.LOOSE):   # in a fight that line takes INCOMING's place
			coming = one_line(controller._incoming.text)
	var foe: String = arena.boarder_on_you()
	if coming != "":
		out.append([coming, Color.WHITE, false, "octagon"])
	elif foe != "":
		out.append([foe + " SHOOTS YOU", Color.WHITE, true, "octagon"])
	for h: String in controller._body_warn.harm:
		out.append([h, controller._body_warn.line_ink(h), true, ""])
	return out


## "TURN AWAY   300 m\nSTAR · kills on touch" on one line. Keys are left out:
## with a page open they do not steer.
static func one_line(words: String) -> String:
	var rows := words.split("\n")
	return rows[0] if rows.size() < 2 or "[" in rows[1] else rows[0] + "  ·  " + rows[1]


func _draw() -> void:
	said = ""
	said_rect = Rect2()
	said_sign = ""
	if not up() or controller == null:
		return
	var all := dangers()
	if all.is_empty():
		return
	var w: Array = all[0]
	var more := "" if all.size() < 2 else "  ·  %d MORE" % (all.size() - 1)
	var f := ThemeDB.fallback_font
	var room := _head if _head.has_area() else Rect2(20.0, maxf(2.0, _page.position.y - H - 6.0), size.x - 40.0, H)
	var chip: float = f.get_string_size("YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 8.0
	var lead := 8.0 if w[3] == "" else 8.0 + SIGN   # where the chip begins, or the words
	var pad := lead + chip + 10.0 if w[2] else lead + 4.0
	var t: String = w[0]
	var fs := 16
	while fs > 12 and f.get_string_size(t + more, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room.size.x - pad - 12.0:
		fs -= 1
	while " · " in t and f.get_string_size(t + more, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room.size.x - pad - 12.0:
		t = t.left(t.rfind(" · ")).strip_edges()   # whole parts from the front
	t += more
	var bw := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + pad + 12.0
	var x := room.position.x if _head.has_area() and _head.position.x > 0.0 else room.get_center().x - bw * 0.5
	var r := Rect2(roundf(x), roundf(room.get_center().y - H * 0.5), bw, H)
	draw_rect(r, Color(0.02, 0.02, 0.03, 0.96))
	var rule: Color = YOU if w[2] else RED
	draw_rect(Rect2(r.position, Vector2(bw, 2.0)), rule)
	draw_rect(Rect2(Vector2(r.position.x, r.end.y - 2.0), Vector2(bw, 2.0)), rule)
	var mid := r.position + Vector2(8.0 + SIGN * 0.5 - 2.0, H * 0.5)
	if w[3] == "octagon":
		DangerSign.octagon(self, f, mid, 9.0)
	elif w[3] == "triangle":
		DangerSign.triangle(self, mid, 9.0)
	if w[2]:
		draw_rect(Rect2(r.position + Vector2(lead, 4.5), Vector2(chip, 17.0)), YOU)
		draw_string(f, r.position + Vector2(lead + 4.0, 17.5), "YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.BLACK)
	draw_string(f, r.position + Vector2(pad, 18.5), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, w[1])
	_on_frame = Engine.get_process_frames()
	said = t
	said_rect = r
	Clarity.add_block(r)   # a ship's name at the edge stuck out from under it (29 Dec)
	said_sign = w[3]
	said_at = r.position.x + pad
