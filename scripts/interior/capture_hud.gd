extends Control
## Capture route B on screen (vision review r1: "the biggest moment a boarder
## can have"). Two plates, both under the top card, where the eye is:
##  - taker: TAKING THE SHIP, a big bar with seconds left and what stops it;
##  - owners (seated elsewhere, walking, or dead): ENEMY TAKING YOUR <ship>,
##    the same bar, what to do, and a pulsing mark over that ship in the world
##    (an arrow on the screen edge when it is off screen) with its distance.
## The host decides everything; this only shows crew[peer].capture.

var controller: Node
var arena: Node
var _font: Font
var _seen: Dictionary = {}   # taker peer -> local time their take was first seen
var _t := 0.0

var _hot: Node = null   # the wreck you are aboard, while its reactor runs away

const PLATE_W := 560.0
const PLATE_H := 96.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _process(delta: float) -> void:
	_t += delta
	for p in _seen.keys():
		var c = arena.crew.get(p)
		if c == null or not c.has("capture"):
			_seen.erase(p)
	for p in arena.crew:
		if arena.crew[p].has("capture") and not _seen.has(p):
			_seen[p] = _t
		elif _seen.has(p) and arena.person_stun(p) > 0.0:
			_seen[p] += delta   # a stun pauses the take (arena._step_captures)
	# Everyone sees the ship itself lose its colours (TakeLook).
	for p in _seen:
		var cap: Dictionary = arena.crew[p].capture
		var s = arena.ships.get(int(cap.get("ship", 0)))
		if s != null and int(arena.crew[p].team) != s.team:
			TakeLook.hold(s, 1.0 - _left(p) / maxf(float(cap.get("need", Defs.CAPTURE_HOLD)), 0.1))
	var here = arena.ships.get(int(controller.my().get("walk", 0)))
	_hot = here if here != null and here.wreck > 0.0 else null
	visible = not (_seen.is_empty() and _hot == null) and not Clarity.map_open
	if visible:
		queue_redraw()
	else:
		plates = Rect2()
	_place_small()


## The small plate's place, known before anything is drawn: the notices and the
## YOU plate make room in the same frame.
func _place_small() -> void:
	small_rect = Rect2()
	if not Clarity.fight_now or not visible or Clarity.sheet_no_clock:
		return
	var me_id := multiplayer.get_unique_id()
	var my_team := int(arena.crew.get(me_id, {}).get("team", -1))
	if not _seen.keys().any(func(p): return p != me_id and int(arena.crew[p].team) != my_team \
			and arena.ships.has(int(arena.crew[p].capture.get("ship", 0))) and arena.ships[int(arena.crew[p].capture.ship)].team == my_team):
		return
	var vs := get_viewport_rect().size
	var span: Vector2 = controller.stands_span(vs, controller._stands_blocks())
	var w := minf(SMALL.x, span.y - span.x)
	if w < 260.0:
		return
	small_rect = Rect2(clampf((vs.x - w) * 0.5, span.x, span.y - w), TopPlates.STANDS_Y, w, SMALL.y)
	stands_frame = Engine.get_process_frames()
	controller._step_notice(0.0)   # what stands there goes back into the line now
	Clarity.stands_rect = small_rect
	Clarity.stands_frame = stands_frame


func _left(p: int) -> float:
	var cap: Dictionary = arena.crew[p].capture
	return maxf(0.0, float(cap.get("need", Defs.CAPTURE_HOLD)) - (_t - float(_seen.get(p, _t))))


func _draw() -> void:
	plates = Rect2()
	if Clarity.sheet_no_clock:
		return
	var me_id := multiplayer.get_unique_id()
	var me: Dictionary = arena.crew.get(me_id, {})
	var my_team: int = int(me.get("team", -1))
	var size_v := get_viewport_rect().size
	# Below a card only where they would touch: a card at the side must not
	# push the plate down onto your own body (boarding drill, 23 Dec).
	var top: float = size_v.y * 0.16
	var card: Rect2 = Clarity.card_rect()
	if card.size.y > 0.0 and card.grow(12.0).intersects(Rect2((size_v.x - PLATE_W) / 2.0, top, PLATE_W, PLATE_H)):
		top = card.end.y + 24.0
	var cx := size_v.x / 2.0
	if top + PLATE_H > size_v.y * 0.42:   # a tall card: stand left of the body instead
		cx = 16.0 + PLATE_W / 2.0
		top = size_v.y * 0.3
	var dead: bool = float(me.get("dead", 0.0)) > 0.0
	if dead and cx == size_v.x / 2.0:   # the death lines stand top left and can reach this far in
		var lines: Rect2 = controller._hud.get_global_rect()
		if lines.end.x > (size_v.x - PLATE_W) / 2.0 - 12.0:
			top = maxf(top, lines.end.y + 14.0)
	var row := 0
	if _hot != null:
		# Aboard a wreck: the clock, and the two ways out of it.
		var end: bool = _hot.wreck <= Hulk.WARN
		_plate(Vector2(cx, top), Hulk.source(_hot) + (" BLOWS: GET OUT" if end else " RUNNING HOT"),
			Keybinds.fmt("or hold {use} at the %s for %d s to shut it down" % [Hulk.source(_hot).to_lower(), roundi(Hulk.SHUT)]) if end else Keybinds.fmt("Hold {use} at the %s for %d s, or it blows with everyone aboard" % [Hulk.source(_hot).to_lower(), roundi(Hulk.SHUT)]),
			_hot.wreck / Hulk.MELT, _hot.wreck, Color("d55e00"), end, 6)
		row += 1
	for p in _seen:
		var cap: Dictionary = arena.crew[p].capture
		var s = arena.ships.get(int(cap.get("ship", 0)))
		if s == null:
			continue
		var need: float = float(cap.get("need", Defs.CAPTURE_HOLD))
		var left := _left(p)
		var frac := 1.0 - left / maxf(need, 0.1)
		var held: bool = arena.person_stun(p) > 0.0
		if p == me_id:
			_plate(Vector2(cx, top + row * (PLATE_H + 10.0)), ("TAKING: %s" if s.design.get("base", false) else "TAKING THE SHIP: %s") % s.display_name(),
				"PAUSED: STUNNED. It goes on by itself, nothing is lost" if held else ("Stay at the %s. Another team coming aboard stops it" if Hulk.is_wreck(s) else "Stay at the %s. An owner coming back aboard stops it") % Clarity.brain_word(s), frac, left, Color("fffbe8"), false)
			row += 1
		elif s.team == my_team and int(arena.crew[p].team) != my_team:
			var dist := ""
			var mine = arena.ships.get(int(me.get("ship", 0)), arena.ships.get(int(me.get("walk", 0))))
			if mine != null and mine != s:
				dist = ". %s away" % _metres(mine.global_position.distance_to(s.global_position))
			var where := "Get aboard and kill them, or it is theirs" if mine != s else (("They are in the %s with you: shoot them" if controller.in_part(s, Hulk.brain(s)) else "They are in the %s. Get there and shoot them") % (controller.boarder_room(s, p) if controller.boarder_room(s, p) != "" else Clarity.brain_word(s)))
			if dead:
				where = Respawn.take_race(arena, s, left)
				dist = ""
			# At your seat in a fight: at STANDS, low enough to end over INCOMING.
			if small_rect.has_area() and row == 0:
				_small_plate(small_rect, owner_title(s.display_name(), int(arena.crew[p].team)), ("PAUSED: STUNNED. " if held else "") + where + dist, frac, left, Clarity.hull(int(arena.crew[p].team)))
				row += 1
				if mine != s:
					_world_mark(s, left, held)
				continue
			_plate(Vector2(cx, top + row * (PLATE_H + 10.0)), owner_title(s.display_name(), int(arena.crew[p].team)),
				("PAUSED: STUNNED. " if held else "") + where + dist, frac, left, Clarity.hull(int(arena.crew[p].team)), true)
			row += 1
			if mine != s:
				_world_mark(s, left, held)


var plates := Rect2()   # all big plates this frame

const SMALL := Vector2(460.0, 72.0)
var small_rect := Rect2()
var stands_frame := -10   # the small plate stood in this frame: the notices wait

func _small_plate(r: Rect2, title: String, sub: String, frac: float, left: float, col: Color) -> void:
	var w := r.size.x
	Clarity.add_block(r)
	draw_rect(r, Color(0.02, 0.03, 0.06, 0.92))
	draw_rect(r, col.lerp(Color.WHITE, 0.35 + 0.35 * sin(_t * 7.0)), false, 3.0)
	var fit := func(words: String, fs: int) -> int:
		while fs > 11 and _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w - 24.0:
			fs -= 1
		return fs
	_text(r.position + Vector2(12, 23), title, fit.call(title, 18), Color("fffbe8"))
	var bar := Rect2(r.position + Vector2(12, 31), Vector2(w - 24.0 - 56.0, 14))
	draw_rect(bar, Color(0.12, 0.13, 0.17))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(frac, 0.0, 1.0), bar.size.y)), col.lightened(0.25))
	draw_rect(bar, Color(0.7, 0.72, 0.78), false, 1.5)
	_text(Vector2(bar.end.x + 10.0, bar.end.y + 2.0), "%d s" % ceili(left), 20, Color("fffbe8"))
	_text(r.position + Vector2(12, 63), sub, fit.call(sub, 13), Color(0.86, 0.87, 0.92))


func _metres(d: float) -> String:
	return "%.1f km" % (d / 1000.0) if d >= 1000.0 else "%d m" % roundi(d)


## Long ship names: smaller type, the same margin right as left.
static func title_size(title: String) -> int:
	var sz := 21
	while sz > 13 and ThemeDB.fallback_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > PLATE_W - 32.0:
		sz -= 1
	return sz


## The owners' title, one place for the plate and its guard.
static func owner_title(ship_name: String, team: int) -> String:
	return "ENEMY TAKING YOUR %s: %s team" % [ship_name.to_upper(), Clarity.TEAM_NAMES[team % 4]]


## A plate: dark, outlined, title, a bar that fills with the seconds left in
## big type at its end, and the line saying what stops it / what to do.
func _plate(c: Vector2, title: String, sub: String, frac: float, left: float, col: Color, alarm: bool, ticks := ceili(Defs.CAPTURE_HOLD)) -> void:
	var r := Rect2(c - Vector2(PLATE_W / 2.0, 0.0), Vector2(PLATE_W, PLATE_H))
	Clarity.add_block(r)
	plates = plates.merge(r) if plates.has_area() else r
	draw_rect(r, Color(0.02, 0.03, 0.06, 0.88))
	var edge := col
	if alarm:
		# Owners: the frame pulses (shape + motion, not colour alone).
		edge = col.lerp(Color.WHITE, 0.35 + 0.35 * sin(_t * 7.0))
	draw_rect(r, edge, false, 3.0 if alarm else 2.0)
	if alarm:
		for k in int(PLATE_W / 16.0):
			draw_line(r.position + Vector2(k * 16.0, 6), r.position + Vector2(k * 16.0 + 6.0, 0), Color(0, 0, 0, 0.9), 2.5)
		draw_rect(Rect2(r.position, Vector2(PLATE_W, 6)), Color(col, 0.9))
		for k in int(PLATE_W / 16.0):
			draw_line(r.position + Vector2(k * 16.0, 6), r.position + Vector2(k * 16.0 + 6.0, 0), Color(0, 0, 0, 0.9), 2.5)
	_text(r.position + Vector2(16, 32), title, title_size(title), Color("fffbe8"))
	var bar := Rect2(r.position + Vector2(16, 44), Vector2(PLATE_W - 32.0 - 70.0, 18))
	draw_rect(bar, Color(0.12, 0.13, 0.17))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(frac, 0.0, 1.0), bar.size.y)), Color("fffbe8") if not alarm else col.lightened(0.25))
	draw_rect(bar, Color(0.7, 0.72, 0.78), false, 1.5)
	# Ticks: one per second, so the count reads without the number too.
	var n := ticks
	for k in range(1, n):
		var x: float = bar.position.x + bar.size.x * float(k) / float(n)
		draw_line(Vector2(x, bar.position.y), Vector2(x, bar.end.y), Color(0, 0, 0, 0.7), 1.5)
	_text(Vector2(bar.end.x + 12.0, bar.end.y + 1.0), "%d s" % ceili(left), 22, Color("fffbe8"))
	_text(r.position + Vector2(16, 84), sub, 14, Color(0.86, 0.87, 0.92))


## Over the ship being taken: a pulsing bracket and "BEING TAKEN 7 s"; an
## arrow on the screen edge when it is off screen.
func _world_mark(s: Node, left: float, held := false) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var vs := get_viewport_rect().size
	var wp: Vector3 = s.global_position
	var behind := cam.is_position_behind(wp)
	var p := cam.unproject_position(wp)
	var on := not behind and Rect2(Vector2(40, 40), vs - Vector2(80, 80)).has_point(p)
	var words := "BEING TAKEN · %s" % ("PAUSED: STUNNED" if held else "%d s" % ceili(left))
	var pulse := 0.5 + 0.5 * sin(_t * 7.0)
	if on:
		var rr := 34.0 + 6.0 * pulse
		for k in 4:
			var a := PI / 4.0 + k * PI / 2.0
			var d := Vector2(cos(a), sin(a))
			var q := p + d * rr
			draw_line(q, q - d.rotated(PI / 4.0) * 14.0, Color(0, 0, 0, 0.9), 6.0)
			draw_line(q, q - d.rotated(-PI / 4.0) * 14.0, Color(0, 0, 0, 0.9), 6.0)
			draw_line(q, q - d.rotated(PI / 4.0) * 14.0, Color("fffbe8"), 3.0)
			draw_line(q, q - d.rotated(-PI / 4.0) * 14.0, Color("fffbe8"), 3.0)
		_text(p + Vector2(-_font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x / 2.0, -rr - 12.0), words, 16, Color("fffbe8"))
		return
	var cen := vs / 2.0
	var dir := (p - cen) * (-1.0 if behind else 1.0)
	if dir.length() < 1.0:
		dir = Vector2.UP
	dir = dir.normalized()
	var t := minf((vs.x / 2.0 - 60.0) / maxf(absf(dir.x), 0.001), (vs.y / 2.0 - 60.0) / maxf(absf(dir.y), 0.001))
	var at := cen + dir * t
	var tip := at + dir * 22.0
	var pts := PackedVector2Array([tip, at + dir.rotated(2.5) * 18.0, at + dir.rotated(-2.5) * 18.0])
	draw_colored_polygon(pts, Color(0, 0, 0, 0.9))
	var inner := PackedVector2Array([tip - dir * 4.0, at + dir.rotated(2.5) * 13.0, at + dir.rotated(-2.5) * 13.0])
	draw_colored_polygon(inner, Color("fffbe8").lerp(Color.WHITE, pulse * 0.3))
	var wsz := _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
	var lp := at - dir * 30.0 - Vector2(wsz.x / 2.0, -5.0)
	lp.x = clampf(lp.x, 10.0, vs.x - wsz.x - 10.0)
	_text(lp, words, 15, Color("fffbe8"))


func _text(p: Vector2, s: String, sz: int, col: Color) -> void:
	draw_string_outline(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 4, Color(0, 0, 0, 0.95))
	draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
