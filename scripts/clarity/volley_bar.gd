extends Control
## The volley readout as a picture (G: "load and fire and keep up with
## rhythm"; visuals are the name of the game). Bottom centre:
##  - your seat: one segment per gun, each filling with its own charge,
##    a bright frame and "READY - CLICK" when the whole volley is loaded;
##  - the crew strip: a small bar per seat on your ship, so the crew can
##    fire together;
##  - one small line under it: last volley result / Command Points problem.
## Replaces the text label in SIMPLE and AUTO (Clarity.compact()).

var controller: Node
var arena: Node
var _font: Font
var _pulse_t := 0.0
var _was_ready := false

const SupplyBars := preload("res://scripts/clarity/supply_bars.gd")
const W_MAX := 460.0
## Width this frame: shrinks to fit your ship's pane on small screens.
var W := 460.0
const SEAT_NAMES := {"helm": "PILOT", "gun1": "GUN 1", "gun2": "GUN 2", "gun3": "GUN 3", "gun4": "GUN 4", "control": "CONTROL"}
const FILL := Color("8ccbff")
const READY := Color("fffbe8")
const READY_FADE := 0.2
var _white := {}   # gun -> 0..1, how far its tile has turned pale
var _fill := {}    # gun -> the charge its tile shows: it drains when it fires


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The charges' plate goes over into the weapon bar in 0.4 s: dark amber to a
## pale READY bar in one frame was a flash (tools/flash_check.py), and it came
## together with the blast.
const LEAVE := 0.4
var _left := ColorRect.new()

func _leave_plate(delta: float) -> void:
	if _left.get_parent() == null:
		_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_left.color = Color(HEAT, 0.0)
		add_child(_left)
	var held: float = controller._det_hold if controller.my().get("seat", "") == "helm" else 0.0
	if held > 0.0:
		_left.position = Vector2(-3.0, 8.0)
		_left.size = Vector2(W + 6.0, 32.0)
		_left.color = Color(Color.BLACK.lerp(HEAT, minf(held / Defs.DETONATE_HOLD, 1.0)), 1.0)
	elif _left.color.a > 0.0:
		_left.color.a = maxf(0.0, _left.color.a - delta / LEAVE)
	_left.visible = held <= 0.0 and _left.color.a > 0.0


func _ship() -> Node:
	return arena.ships.get(controller.my().get("ship", 0))


const SLIDE := 120.0   # px per second
const GUN_LIFT := 28.0   # at a gun: room for its key row below the crew's volleys
var _lift := 0.0
const DOWN_AFTER := 0.4   # s
var _down_t := 0.0
var _was_shown := false


func _process(delta: float) -> void:
	var me: Dictionary = controller.my()
	var aboard: int = int(me.get("ship", 0))
	idle.step(arena, controller, arena.ships.get(aboard if aboard != 0 else int(me.get("walk", 0))), delta)
	visible = Clarity.compact() and me.get("seat", "") != "" and _ship() != null and me.get("walk", 0) == 0 and not Clarity.map_open and Clarity.modal_rect.size.x <= 0.0
	if not visible:
		_was_shown = false
		return
	_pulse_t += delta
	_leave_plate(delta)
	var vs := get_viewport_rect().size
	var lift: float = 100.0 if (controller.pilot_locked() or controller.acro) else (64.0 if me.seat == "helm" else GUN_LIFT)
	W = W_MAX
	# Gun view: a narrower bar keeps the lower middle clear for the target.
	if Clarity.gun_pov and Clarity.at_gun:
		W = 320.0 if me.seat != "control" else 560.0   # a tile for every linked gun
	var cx := vs.x / 2.0
	var sv = controller._split
	if Clarity.eff() != Clarity.View.SIMPLE and sv and sv.visible:
		# BATTLE layout: centre in your ship's view, right of your ship map.
		var x0: float = 16.0 + 345.0 * Clarity.panel_scale() / 1.15 + 10.0
		cx = (x0 + sv._rects[0].end.x) / 2.0
		W = clampf(sv._rects[0].end.x - x0 - 24.0, 300.0, W_MAX)
	size = Vector2(W, 96.0)
	# Locking on slides the bar up to make room, never a jump (flash guard).
	if not _was_shown:
		_lift = lift
	_was_shown = true
	# Down again a moment later: in the frame your target dies its corners, its
	# plate and this title change already, and the bar's white edges jumped with
	# them (art measured 4 % of the picture in one frame, 28 Dec).
	_down_t = _down_t + delta if lift < _lift else 0.0
	if lift > _lift or _down_t >= DOWN_AFTER:
		_lift = move_toward(_lift, lift, SLIDE * delta)
	position = Vector2(cx - W / 2.0, vs.y - _lift - size.y)
	queue_redraw()


## False while the bar draws nothing (a seat without guns): the status line
## then takes the bar's place, so a gunless ship's action line ("HOLD K:
## detonate") sits where every other ship has its weapons (vision 19 Dec).
var shows := false
var strip := false   # the crew's volleys stand under the tiles
const GUN_NOTE_Y := -30.0   # over the head line
const ROW_LIFT := 6.0  # px a note stands lower for that row
const ROW_Y := 42.0  # where the pilot's key row stands, under the tiles
var idle := IdleGun.new()   # a gunner without a shot
var head_now := ""   # guard: the line over the bar
var head_rect := Rect2()   # guard: a title with a key, in the bar's own places
var signs_now := 0         # guard: tiles that show an empty battery
var tiles_now := {}   # guard: gun -> what its tile says
var note_rect := Rect2()   # guard: the plate of the line under it
var note_now := ""   # guard: what it says
var caps_now := {}   # guard: your own guns under a grey cap
var cut_now := {}   # guard: gun -> a name its tile has no room for
var capped := {}   # guard: the seats whose guns pass the target by
var my_seat := ""
const CAP := Color(0.62, 0.64, 0.7)   # on a gun that cannot bear
var seats_now := {}   # guard: seat -> its words in the crew strip


var places_now := {}   # guard: gun -> [place as written, its and its state's width, the tile's width]
var tool_now := ""   # guard: the hook's or tractor's line in that place


## With nothing to shoot the white bar was the loudest thing on the screen (vision,
## 28 Dec): it goes with its head line, and both are back at once with somebody in
## reach, a target or your click. No fourth reason beside TOO FAR, NO ARC and
## BLOCKED: no cap, no word but the gun's name, never with a target.
var _calm := false
var _calm_a := 0.0       # 0 = white as ever, 1 = calm
var calm_now := false    # guard
func _step_calm(ship: Node, t) -> void:
	var on: bool = _calm and (t == null or not t.alive) and controller.nothing_to_shoot(ship)
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not Clarity.informed and not Clarity.dialog_open():
		_quiet_since = Defs.game_time()   # the click that fires finds it white
		_calm_a = 0.0
	elif on:
		_calm_a = move_toward(_calm_a, 1.0, get_process_delta_time() / 0.6)
	else:
		_calm_a = move_toward(_calm_a, 0.0, get_process_delta_time() / READY_FADE)
	calm_now = _calm_a > 0.5


const QUIET_AFTER := 6.0   # s "GUNS READY" stands with nothing in reach
var _quiet_since := 0.0

## What a click does with the hook, the tractor or a laser at a rock, its keys
## in caps.
var mark_now := false   # guard: the control room's row "mark" stands

func _tool_row(line: String, y: float, ink := Color(0.86, 0.92, 1.0, 0.95)) -> void:
	var fs := 13
	while fs > 10 and controller.cap_line_w(_font, line, fs) > (W if W < W_MAX else W + 200.0):
		fs -= 1
	var w: float = controller.cap_line_w(_font, line, fs)
	var x := (W - w) / 2.0
	note_rect = Rect2(x - 7.0, y - _font.get_ascent(fs) - 4.0, w + 14.0, _font.get_height(fs) + 8.0)
	note_now = line
	draw_rect(note_rect, Color(0.02, 0.03, 0.06, 0.82))
	for r: Array in controller.cap_runs(line):
		var tw := _font.get_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if r[1]:
			draw_rect(Rect2(x + 1.0, note_rect.position.y + 2.0, tw + 10.0, note_rect.size.y - 4.0), Color(1, 1, 1, 0.8), false, 1.5)
			x += 6.0
		if r[1]:
			Clarity.key_string(self, _font, Vector2(x, y), r[0], fs, ink)
		else:
			draw_string(_font, Vector2(x, y), r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
			_signs(r[0], Vector2(x, y), fs)
		x += tw + (8.0 if r[1] else 0.0)
	Clarity.add_block(Rect2(global_position + note_rect.position, note_rect.size))


## One gun of the control room's row, always in the same two lines: its number
## and what holds it back, its weapon under them. A second gun of the same gunner
## (twin) is joined to the first and says only which one it is: "GUN 2 LOW", "TOP".
## The gun you look from has the eye.
func _linked_tile(r: Rect2, ship: Node, g: int, why: String, dry: String, off: int, field: bool, eye: bool, pale: bool, twin: bool) -> String:
	var num := ControlLinks.gun_num(ship, g)
	var said := num.trim_prefix(str(SEAT_NAMES.get(ship.seat_of[g], "GUN")) + " ") if twin else num
	var nm := Clarity.part_name(ship.types[g]).to_upper()
	var word := ""
	if ship.hp[g] <= 0.0:
		word = "LOST" if ship.part_gone(g) else "BROKEN"
	elif field:
		word = "OFF"
	elif off > 0:
		word = "OFF %d s" % off
	elif dry != "":
		word = dry
	elif not ship.is_online(g):
		word = "OFF"
	elif why != "":
		word = why_word(why)
	var ink := Color(0.04, 0.05, 0.08) if pale else Color(1, 1, 1, 0.95 if ship.hp[g] > 0.0 else 0.55)
	var fs := 12
	while fs > 9 and _font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > r.size.x - (32.0 if eye else 10.0):
		fs -= 1
	# The place and the state share a line. Where both do not fit, the place gives
	# way, never the state (vision, 28 Dec): smaller, then without the number.
	var ns := 11
	var state_w := _font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x if word != "" else 0.0
	for cand: String in [said, num.trim_prefix(str(SEAT_NAMES.get(ship.seat_of[g], "GUN"))).strip_edges(), ""]:
		said = cand
		ns = 11
		while ns > 9 and _font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, ns).x + state_w > r.size.x - 18.0:
			ns -= 1
		if _font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, ns).x + state_w <= r.size.x - 18.0:
			break
	places_now[g] = [said, _font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, ns).x + state_w, r.size.x]
	_tile_word(said, r.position + Vector2(5, 12), ns, ink, pale)
	_tile_word(nm, r.position + Vector2(5, 26), fs, ink, pale)
	if word != "":
		var ww := _font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		_tile_word(word, Vector2(r.end.x - ww - 5.0, r.position.y + 12.0), 10, ink, pale)
	if eye:
		var c := r.end - Vector2(13.0, 8.0)
		for up in [-1.0, 1.0]:
			draw_polyline(PackedVector2Array([c + Vector2(-8, 0), c + Vector2(-3, 4.5 * up), c + Vector2(3, 4.5 * up), c + Vector2(8, 0)]), ink, 1.5, true)
		draw_circle(c, 2.2, ink)
	return "%s %s%s%s" % [num, nm, "" if word == "" else " " + word, " <view>" if eye else ""]


const OFF_AFTER := 0.3    # s the nose is off before the bar says so
const OFF_KEEP := 0.02    # rad less once it is said, so that it never flickers
var _off_s := 0.0
var no_foe := false       # a control room's guns bear on no enemy in reach: NO ARC TO ANY ENEMY
var no_shot := false      # the line says NO SHOT: tiles and the click key say it too
var click_hits := false   # a click now sends a loaded gun's shot at something it hits (Gunnery.on_target); the ready tick asks it
var nose_off := false     # locked on, and every gun of the pilot fires past the target


var short := {}           # guns whose reach ends before your target
const EDGE := 0.98        # nearer than this share of its reach before a gun counts as reaching again


## Does no gun of that seat reach your target?
func _seat_short(ship: Node, st: String, t: Node) -> bool:
	if t == null or not t.alive:
		return false
	var far := 0.0
	for g in ship.types.size():
		if ship.hp[g] > 0.0 and Defs.MODULES[ship.types[g]].has("weapon") and ControlLinks.gun_seat(ship, g, ship.control_guns) == st:
			far = maxf(far, Gunnery.reach_on(ship, g, t))
	return far > 0.0 and Clarity.range_to(t.global_position) > far


## Does this fixed pilot gun, fired now, miss the target's whole width?
func _passes_by(ship: Node, g: int, t: Node, said: bool) -> bool:
	if t == null or not t.alive or t.system != ship.system or Gunnery.gun_dir(ship, g) != Gunnery.DIRS.front:
		return false
	return not Gunnery.on_target(ship, g, t, -ship.global_basis.z, OFF_KEEP if said else 0.0)


## Would one of these pilot guns hit another enemy in its reach?
func _on_another(ship: Node, guns: Array, t: Node) -> bool:
	for id in arena.ships:
		var o: Node = arena.ships[id]
		if o != t and o != ship and o.alive and o.team != ship.team and not Cloak.hides(o, ship.team) and guns.any(func(g: int) -> bool: return Gunnery.click_hits(ship, g, o, -ship.global_basis.z)):
			return true
	return false


## The word on a tile whose gun cannot hit your target now; "" = the head has it.
static func why_word(why: String) -> String:
	return {"": "", "far": "TOO FAR", "arc": "NO ARC", "slow": "TOO SLOW"}.get(why, "BLOCKED")


## Can no gun of that seat fire at your target from here? Yours as your tiles say.
## The lower edge of all this bar says (px in it): the gunner's keys go below.
func under_tiles() -> float:
	return maxf(maxf(40.0, 77.0 if strip else 0.0), note_rect.end.y)


## At a gun: the crosshair is far off the locked target, so a click hits nothing
## (vision, 28 Dec: the bar promised a volley at a ship behind the gunner). Wider
## than any lead a slow shot needs.
const OFF_AIM := 25.0   # degrees
func _off_aim(ship: Node, seat: String, t: Node) -> bool:
	if t == null or not t.alive or seat == "helm" or t.system != ship.system:
		return false
	var to: Vector3 = t.global_position - controller._turret_pos(ship, seat)
	return rad_to_deg(controller._aim_dir(ship).angle_to(to)) > OFF_AIM + rad_to_deg(atan2(t.radius, maxf(to.length(), 1.0)))


func _seat_passes(ship: Node, st: String, t: Node) -> bool:
	if t == null or not t.alive:
		return false
	if st == "helm":
		return nose_off if my_seat == "helm" else false
	var n: Vector2i = Gunnery.bearing(ship, st, (t.global_position - ship.global_position).normalized())
	return n.y > 0 and n.x == 0


## The key only where it does something: while the ship already turns its nose
## there, R would be an empty press.
static func nose_line(face: Vector3) -> String:
	return "YOUR NOSE IS OFF IT" + (" · [R] nose to it" if (Basis.from_euler(face) * Vector3.FORWARD).angle_to(Vector3.FORWARD) > 0.05 else "")   # keys: fixed


const ROOM_SAID := 6.0   # s the control room says once a match what it is for
var _room_since := -1.0
func _room_words(ship: Node, names: Array) -> String:
	if controller.in_lesson() or _room_since >= 0.0 and Defs.game_time() - _room_since > ROOM_SAID:
		return ""
	if _room_since < 0.0:
		_room_since = Defs.game_time()
	if names.is_empty():
		return "CONTROL ROOM: you see the whole fight and mark the target from here"
	return "CONTROL ROOM: you run %s from here" % (names[0] if names.size() == 1 else ", ".join(names.slice(0, -1)) + " and " + names[-1])


## The names the ship bar gives these guns: GUN 1, GUN 2.
func _run_names(ship: Node, guns: Array) -> Array:
	var out := []
	for g: int in guns:
		var st := str(ship.seat_of[g])
		var n := st.to_upper().replace("GUN", "GUN ") if st.begins_with("gun") else ""
		if n != "" and not n in out:
			out.append(n)
	out.sort()
	return out


## Words with no plate, over the bar.
func _bare_line(t: String, y: float) -> void:
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	draw_string_outline(_font, Vector2((W - w) / 2.0, y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 6, Color(0, 0, 0, 0.9))
	draw_string(_font, Vector2((W - w) / 2.0, y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
	Clarity.add_block(Rect2(global_position + Vector2((W - w) / 2.0 - 6.0, y - 18.0), Vector2(w + 12.0, 24.0)))


## A control room that runs no guns: what this seat does, whichever the key will
## do now (combat_arena.lockdown).
static func doors_line(ship: Node) -> String:
	var left: bool = ship.doors.keys().any(func(k): return ship.doors[k] != ShipInterior.DOOR_BROKEN and not ship.door_locked(k) and not ShipInterior.is_hatch(k))
	return "[%s] %s all doors" % [Keybinds.label("lockdown").to_upper(), "lock" if left else "open"]


## The first of these that lacks crew, else the control room itself.
static func _first_off(ship: Node, guns: Array) -> int:
	for g in guns:
		if ship.hp[g] > 0.0 and not ship.is_online(g):
			return g
	return range(ship.types.size()).filter(func(i): return Defs.family(ship.types[i]) == "control")[0]


func _tile_word(t: String, at: Vector2, fs: int, ink: Color, pale: bool) -> void:
	if not pale:
		draw_string_outline(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0.02, 0.03, 0.06, 0.95))
	draw_string(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)


## Nothing left for the guns of your seat: the one order, with its key. No order
## to fetch what is not there, and none while a lesson teaches something else.
## A friend who brings one, or is led to it, is named instead. empty: those guns.
var _run := BatteryRun.new()

func dry_head(ship: Node, empty: Array) -> String:
	var bars = controller.supply_bars
	if bars != null and bars.hushed():
		return "NO BATTERY"
	var friend := _run.line(controller.arena, ship, controller.multiplayer.get_unique_id(), empty.map(func(g): return Supply.source_of(ship, g)), controller._crew_overlay)
	if friend != "":
		return friend
	var src := SupplyBars.source_name(ship)
	if NearEnd.no_battery_way(ship, str(controller.my().get("seat", ""))):
		var cut := _cut_line(ship, str(controller.my().get("seat", "")), empty)
		if cut != "":
			return cut
		return "NO BATTERY: no way to the %s from this room" % src
	var ready = ship.get("reactor_store")
	if ready != null and float(ready) < 1.0:
		return "NO BATTERY: the %s is making one" % src
	return Keybinds.fmt("NO BATTERY: [{man}] stand up, fetch one at the %s" % src) + (" (%d ready)" % int(ready) if ready != null else "")


## A title with a key in it, whole on the bar's width.
## Your control room is gone and you sit on in it (vision, 29 Dec), "" = it stands.
func gone_line(ship: Node) -> String:
	var i := ShipInterior.seat_part(ship, "control")
	if i < 0 or ship.hp[i] > 0.0:
		return ""
	var cut := WayRound.line(ship, "control", Clarity.fight_now, not _air_orders())
	if cut != "":
		return cut
	return "CONTROL ROOM %s" % ("LOST" if ship.part_gone(i) else "BROKEN") + ("" if _air_orders() else Keybinds.fmt(": [{man}] stand up"))


## Shot off from the ship with nothing left to fire: the way round outside with its
## price, or that staying is right (vision, 29 Dec). "" = not so. `empty`: dry guns.
func _cut_line(ship: Node, seat: String, empty: Array) -> String:
	for i in ship.types.size():
		if ship.seat_of[i] == seat and Defs.MODULES[ship.types[i]].has("weapon") and ship.hp[i] > 0.0 and not ship.ghost[i] and not i in empty:
			return ""   # it still fires
	var line: String = WayRound.line(ship, seat, Clarity.fight_now, not _air_orders())
	return "CUT OFF: no way out" if line == WayRound.STAY and controller.walk_hud != null and controller.walk_hud.no_way else line


## A gunner's seat whose guns all broke off, "" = it has one, or never had any.
func guns_gone(ship: Node, seat: String) -> String:
	var mine: Array = range(ship.types.size()).filter(func(i: int) -> bool: return ship.seat_of[i] == seat and Defs.MODULES[ship.types[i]].has("weapon"))
	if mine.is_empty() or not mine.all(func(i: int) -> bool: return ship.part_gone(i)):
		return ""
	var cut := _cut_line(ship, seat, [])
	if cut != "":
		return cut
	return "ALL GUNS HERE LOST" + ("" if _air_orders() else Keybinds.fmt(": [{man}] stand up"))


## The air's or a boarder's plate has the same key already.
func _air_orders() -> bool:
	return controller.walk_hud != null and controller.walk_hud.visible and not controller.walk_hud.air_drawn.is_empty() and str(controller.walk_hud.air_drawn[1][0]) != ""


func _order_head(line: String, low := 0.0) -> void:
	var room := W + 60.0 if W >= W_MAX else W
	for text: String in [line, line.get_slice(" (", 0), line.get_slice(" (", 0).replace("stand up, ", "")]:
		line = text
		if controller.cap_line_w(_font, text, 13) <= room:
			break
	var fs := 16
	while fs > 11 and controller.cap_line_w(_font, line, fs) > room:
		fs -= 1
	var w: float = controller.cap_line_w(_font, line, fs)
	var x := (W - w) / 2.0
	var plate := Rect2(x - 8.0, low - 17.0, w + 16.0, 24.0)
	head_rect = plate
	draw_rect(plate, Color(0.02, 0.03, 0.06, 0.82))
	Clarity.add_block(Rect2(global_position + plate.position, plate.size))
	for r: Array in controller.cap_runs(line):
		var tw := _font.get_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if r[1]:
			draw_rect(Rect2(x + 1.0, plate.position.y + 2.0, tw + 10.0, plate.size.y - 4.0), Color(1, 1, 1, 0.8), false, 1.5)
			Clarity.key_string(self, _font, Vector2(x + 6.0, low), r[0], fs, Color.WHITE)
			x += tw + 14.0
		else:
			draw_string(_font, Vector2(x, low), r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
			x += tw


## Where the pilot's gun tiles stood: every gun is shot away (vision, 30 Dec). Amber with
## the sign only as an order, what to do about it; the bare fact is white.
func _lost_plate(words: String, order: bool) -> void:
	var fs := 17
	var sign_w := 30.0 if order else 0.0
	while fs > 12 and _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + sign_w + 24.0 > W + 60.0:
		fs -= 1
	var w := _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + sign_w + 24.0
	var r := Rect2((W - w) * 0.5, 2.0, w, 32.0)
	head_rect = r
	draw_rect(r, Color(0.33, 0.19, 0.02, 0.95) if order else Color(0.02, 0.03, 0.06, 0.82))
	if order:
		draw_rect(r, DangerSign.AMBER, false, 2.5)
		DangerSign.triangle(self, r.position + Vector2(22.0, 16.0), 10.0)
	draw_string(_font, Vector2(r.position.x + 12.0 + sign_w, r.get_center().y + fs * 0.36), words, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	Clarity.add_block(Rect2(global_position + r.position, r.size))


## An empty battery at the right end of a tile: its outline, a pole, a slash.
func _empty_sign(r: Rect2) -> float:
	var b := Rect2(r.end.x - 38.0, r.get_center().y - 7.0, 26.0, 14.0)
	draw_rect(b, Color(0.02, 0.02, 0.03))
	draw_rect(b, Color.WHITE, false, 2.0)
	draw_rect(Rect2(b.end.x + 1.0, b.position.y + 4.0, 3.0, 6.0), Color.WHITE)
	draw_line(b.position + Vector2(5.0, 18.0), b.position + Vector2(21.0, -4.0), Color(0.02, 0.02, 0.03), 5.0)
	draw_line(b.position + Vector2(5.0, 18.0), b.position + Vector2(21.0, -4.0), Color.WHITE, 2.0)
	signs_now += 1
	return 40.0


## The signs of the materials a line names, in the gaps it leaves for them.
func _signs(line: String, at: Vector2, fs: int) -> void:
	for part: String in line.split(Grinder.SIGN_GAP).slice(1):
		var x := _font.get_string_size(line.left(line.find(Grinder.SIGN_GAP + part) + Grinder.SIGN_GAP.length()), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		for k: String in EconDefs.MATERIALS:
			if part.contains(EconDefs.MATERIALS[k].name):
				EconDefs.draw_sign(self, at + Vector2(x - 8.0, -fs * 0.36), k, 10.0)


func _draw() -> void:
	var was_off := nose_off
	nose_off = false
	no_shot = false
	no_foe = false
	shows = false
	strip = false
	head_now = ""
	click_hits = false
	head_rect = Rect2()
	signs_now = 0
	tiles_now.clear()
	note_rect = Rect2()
	note_now = ""
	seats_now.clear()
	capped.clear()
	caps_now.clear()
	tool_now = ""
	mark_now = false
	var ship := _ship()
	if ship == null:
		return
	var seat: String = controller.my().get("seat", "")
	my_seat = seat
	# A planned (ghost) gun isn't a gun yet: the crew still has to build it.
	var guns: Array = ControlLinks.guns_at(ship, seat)
	if controller.digs_now(ship, seat):   # the tiles of its lasers stand there (GunSight)
		guns = []
	var linked := seat == "control"
	if linked:   # a gunner's guns side by side: they share one number
		var by := {}
		for g in guns:
			by.get_or_add(ship.seat_of[g], []).append(g)
		guns = []
		for st: String in by:
			guns.append_array(by[st])
	var gone := gone_line(ship) if linked else guns_gone(ship, seat) if guns.is_empty() and seat.begins_with("gun") else ""
	if gone != "" and str(controller.plates.now.get("text", "")).begins_with("YOUR STATION IS LOST") and not gone.begins_with("CUT OFF"):
		return   # said at the top just now: it stands here once that has gone
	if gone != "":
		shows = true
		head_now = gone
		_order_head(head_now, 47.0 if linked and controller.overlooks(ship, seat) else 0.0)   # under your own ship, never on it
		return
	var eye: int = controller.eye_gun(ship, seat)
	var dazed: float = ship.stun.get(seat, 0.0)
	if seat == "helm" and controller._det_hold > 0.0 and dazed <= 0.0:
		_detonate_plate(ship, controller._det_hold)
		return
	if guns.is_empty() and dazed > 0.0:
		_stunned_plate(dazed)
		return
	if guns.is_empty() and seat == "helm" and not controller.digs_now(ship, seat):
		var lost := GunsLost.pilot(arena, ship)
		if not lost.is_empty():
			shows = true
			head_now = lost[0]
			_lost_plate(lost[0], lost[1])
			return
	if guns.is_empty() and seat == "helm" and HelmLines.dry(ship) != "":
		shows = true
		head_now = HelmLines.dry(ship)
		_tool_row(head_now, 29.0, READY)
		return
	if guns.is_empty() and seat == "control" and ship.control_manned("doors") and HandCut.lasers(ship).is_empty():   # (at mining lasers the ship bar's key row has it: vision, 29 Dec)
		# In peace the middle stays empty: the ship bar's key row has the key. What the
		# seat is for stands there once (vision, 29 Dec).
		var low := 47.0 if controller.overlooks(ship, seat) and Clarity.gun_pov else 0.0   # under your own ship, never on it
		if not Clarity.fight_now and not controller._alarm_on() and not controller.in_lesson():
			if _room_words(ship, []) != "":
				shows = true
				head_now = _room_words(ship, [])
				_bare_line(head_now, 29.0 + low)
			return
		shows = true
		if low > 0.0 and controller.nearest_lockable() != 0:
			_tool_row("[CLICK] mark what the guns go for", 1.0 + low, READY)
			mark_now = true
		head_now = doors_line(ship)
		_tool_row(head_now, 29.0 + low, READY)
		return
	if guns.is_empty():
		return   # an unarmed seat (a miner's cockpit) needs no volley bar
	shows = true
	var full: float = controller.seat_charge(ship, seat)
	# Which guns can actually fire at the target right now (weapons thread:
	# firing arcs, own parts in the way).
	var t = arena.ships.get(ship.target_id)
	var why := {}
	if t != null and t.alive or linked:
		for g in guns:
			var m: Vector3 = ship.global_transform * ship.cell_pos(g)
			var d: Vector3 = (t.global_position - m).normalized() if t != null else Vector3.ZERO
			if seat == "helm":
				d = Gunnery.fire_dir(ship, g, d)
			elif Clarity.gun_pov and Clarity.at_gun:
				# Gun view aims by hand: the bar says what the sight says.
				d = controller._aim_dir(ship)
				if linked:
					d = ControlLinks.dir_of(ship, g, eye, d, controller.eye_reach(ship, controller._turret_pos(ship, seat)))
			var r: String = Gunnery.can_bear(ship, g, d)
			if r != "":
				why[g] = r
	# A control room's gun with nobody locked: where it bears on no enemy in its
	# reach it says so, it is not READY for the empty sky (vision, 29 Dec).
	no_foe = false
	if linked and (t == null or not t.alive) and not controller.nothing_to_shoot(ship):
		var foes: Array = controller.arena.ships.values().filter(func(o: Node) -> bool: return o.alive and o.team != ship.team and controller.arena.same_space(ship, o) and not Cloak.hides(o, ship.team))
		for g in guns:
			var near: Array = foes.filter(func(o: Node) -> bool: return ship.global_position.distance_to(o.global_position) <= Defs.part_reach(ship.types[g]))
			if not why.has(g) and not near.is_empty() and near.all(func(o: Node) -> bool: return IdleGun.why(ship, g, o) != ""):
				why[g] = IdleGun.why(ship, g, near[0])
				no_foe = true
		no_foe = no_foe and guns.all(func(g: int) -> bool: return why.has(g) or ship.hp[g] <= 0.0)
	# The pilot's fixed guns fire along the nose: with a side shown, or flying free,
	# they pass the target by, whatever their charge (vision, 25 and 28 Dec).
	var off_it := guns.filter(func(g): return ship.hp[g] > 0.0 and _passes_by(ship, g, t, was_off)) if seat == "helm" else []
	if not off_it.is_empty() and not controller.pilot_locked() and _on_another(ship, off_it, t):
		off_it = []   # flying free the nose is on somebody else: that click hits
	_off_s = _off_s + get_process_delta_time() if not off_it.is_empty() else 0.0
	nose_off = _off_s > OFF_AFTER
	if nose_off:
		for g in off_it:
			why[g] = "arc"
	# Where the target stands no gun of this seat reaches: NO ARC, wherever you look.
	var off_aim := _off_aim(ship, seat, t)
	var no_side := off_aim and not linked and _seat_passes(ship, seat, t)
	if no_side:
		for g in guns:
			why[g] = "arc"
	# A probe of yours sits on an enemy: the launcher's click now switches that
	# part off instead of throwing another one.
	var probe := ShipSystems.probe_out(ship, arena)
	# Halberds: what the shield in the line of fire will do to the cut.
	var cuts := {}
	for g in guns:
		if ship.types[g] == "halberd" and ship.hp[g] > 0.0:
			cuts[g] = controller._cut_line.layers(g)
	# A gun with nothing to fire is not ready, whatever its charge (QA r13:
	# "GUNS READY" over a bright rocket tile while the ship bar said NO
	# MISSILES). Its tile goes dark and says what is out, in the bar's words.
	var dry := {}
	for g in guns:
		var dw := "" if FabGear.armed(ship, g) or Warhead.armed(ship, g) else dry_word(ship, g)
		if dw != "":
			dry[g] = dw
	# Switched off by an ion or EMP hit: it says so and for how long, never
	# CHARGING 0 % (vision, 23 Dec).
	var offs := {}
	for g in guns:
		var os := ShipSystems.off_secs(ship, g)
		if os > 0:
			offs[g] = os
	var dead := {}   # dead in a magnetar's field, as long as the ship is in it
	for g in guns:
		if ShipSystems.mag_dead(ship, g):
			dead[g] = true
	var can_fire := guns.filter(func(gi): return ship.hp[gi] > 0.0 and not dry.has(gi) and not offs.has(gi) and not dead.has(gi) and not (ship.array_locked and ship.types[gi] == "aperture"))
	# A hook or a tractor beam shoots nothing: beside guns it makes no volley ready,
	# and is not counted among what can hit (vision, 28 Dec).
	var real := guns.filter(func(gi): return not ship.types[gi] in ["hook", "tractor"])
	var shoots := can_fire.filter(func(gi): return gi in real)
	if not real.is_empty():
		can_fire = shoots
	# The locked target beyond every gun's reach: nothing here is "ready to
	# fire" (QA r14: "VOLLEY READY - CLICK TO FIRE" at 996 m). Distance from
	# the one range source, reach = the longest gun that can fire.
	var reach := 0.0
	for gi in can_fire:
		reach = maxf(reach, Gunnery.reach_on(ship, gi, t))
	var t_dist: float = Clarity.range_to(t.global_position) if (t != null and t.alive) else 0.0
	# A gun that does not reach your target is not ready either (vision, 28 Dec):
	# its tile stays dark under the grey cap. All of them: the head says so.
	for g in guns:
		var own_reach := Gunnery.reach_on(ship, g, t)
		if t != null and t.alive and own_reach > 0.0 and t_dist > own_reach * (EDGE if short.has(g) else 1.0):
			short[g] = true
			if why.get(g, "") == "slow":   # by hand it is the way, not the turning (roof guns)
				why.erase(g)
		else:
			short.erase(g)
	var far: bool = reach > 0.0 and can_fire.all(func(gi): return short.has(gi) or Defs.part_reach(ship.types[gi]) <= 0.0)
	nose_off = nose_off and not far and not shoots.is_empty() and shoots.all(func(gi): return why.has(gi))
	no_shot = idle.line != "" and not far and dazed <= 0.0 and not controller.walk_hud.nobody   # one order at a time
	if no_shot:   # wherever the sight points: no gun here reaches an enemy
		for g in shoots:
			var w := IdleGun.why(ship, g, t) if t != null and t.alive else ""
			why[g] = w if w != "" else "arc"
	var ready := not no_shot and full >= 1.0 and not can_fire.is_empty() and not far and dazed <= 0.0 and not nose_off
	if ready and not _was_ready:
		_pulse_t = 0.0
	_was_ready = ready
	var arrays := guns.filter(func(gi): return ship.types[gi] == "aperture" and ship.hp[gi] > 0.0)
	var hot := {}   # aperture -> its tile shows heat, not charge
	for g in arrays:
		if ship.array_locked or (ship.array_heat > 0.5 and g == ship.array_mod):
			hot[g] = true
	# Main bar: one segment per gun.
	var bar := Rect2(0, 8, W, 30)
	# Its dark ground reaches past the pale frame, so the bar keeps an edge in
	# front of a bright star (vision, 23 Dec).
	draw_rect(bar.grow(6), Color(0.0, 0.0, 0.0, 0.85))
	# Every gun that still stands waits for a battery: the title says it once, each
	# tile only shows an empty battery (vision, 25 Dec).
	var out_of_battery: bool = shoots.is_empty() and dead.is_empty() and offs.is_empty() and not dry.is_empty() and dry.values().all(func(w): return w == "NO BATTERY")
	var n := maxi(guns.size(), 1)
	var gap := 4.0
	var sw := (W - gap * (n - 1)) / n
	for k in guns.size():
		var g: int = guns[k]
		var r := Rect2(k * (sw + gap), bar.position.y, sw, bar.size.y)
		var twin: bool = linked and k > 0 and ship.seat_of[guns[k - 1]] == ship.seat_of[g]
		if twin:   # no gap to the one before it
			r = r.grow_side(SIDE_LEFT, gap - 1.0)
		var alive: bool = ship.hp[g] > 0.0
		var on: bool = alive and ship.is_online(g) and dazed <= 0.0 and not (ship.array_locked and hot.has(g))
		var c: float = ship.charges[g] if g < ship.charges.size() else 0.0
		draw_rect(r, Color(0.1, 0.12, 0.17))
		if hot.has(g) and on:
			_heat(r, ship.array_heat / 100.0, ship.array_on and ShipSystems.array_secs(ship, g) <= HOT_LAST)
			on = false   # its name is written white, no charge fill
		elif dry.has(g):
			c = 0.0   # empty: a dark tile, its word beside the name
		# Turns pale, and dark again when it fires, over READY_FADE, not in
		# one frame (flash check: 3.1 % of the screen jumped).
		if k == 0:
			_step_calm(ship, t)
		var full_on: bool = on and c >= 1.0 and not ((linked or nose_off or no_side or no_shot) and why.has(g)) and not short.has(g)   # one of many that cannot bear stays dark
		_white[g] = move_toward(float(_white.get(g, float(full_on))), float(full_on), get_process_delta_time() / READY_FADE)
		if on:
			_fill[g] = maxf(c, move_toward(float(_fill.get(g, c)), c, get_process_delta_time() / READY_FADE))
			draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(_fill[g], 0, 1), r.size.y)), FILL.darkened(0.6 if (linked or nose_off or no_side or no_shot) and why.has(g) or short.has(g) else 0.25))
			draw_rect(r, Color(READY, _white[g]))
			if _calm_a > 0.0 and full_on:   # loaded, and nobody about: its name in a pale edge
				draw_rect(r, Color(0.05, 0.07, 0.11, _calm_a))
				draw_rect(r.grow(-1.0), Color(READY, 0.6 * _calm_a), false, 1.5)
		elif alive and (not hot.has(g) or ship.array_locked):
			# Off (no Command Points) or shut down: hatched.
			for x in range(0, int(r.size.x), 8):
				draw_line(r.position + Vector2(x, r.size.y), r.position + Vector2(minf(x + r.size.y, r.size.x), 0), Color(0.5, 0.52, 0.58, 0.7), 1.0)
		elif not alive:
			# Destroyed: black box, small X at the right end (beside the name).
			draw_rect(r, Color(0.02, 0.02, 0.03))
			var xc := r.end - Vector2(14, r.size.y * 0.5)
			draw_line(xc + Vector2(-6, -6), xc + Vector2(6, 6), Color.WHITE, 2.0)
			draw_line(xc + Vector2(6, -6), xc + Vector2(-6, 6), Color.WHITE, 2.0)
		if linked:
			tiles_now[g] = _linked_tile(r, ship, g, why.get(g, "far" if short.has(g) and not far else "") if on else "", str(dry.get(g, "")), offs.get(g, 0), dead.has(g), g == eye, on and _white[g] > 0.6 and _calm_a < 0.5, twin)
			continue
		if (why.has(g) or short.has(g)) and alive and on:
			# Can't bear on the target or reach it: a grey cap and the reason.
			draw_rect(Rect2(r.position, Vector2(r.size.x, 5.0)), CAP)
			caps_now[g] = true
			var rs: String = "" if dry.has(g) and out_of_battery else why_word(why.get(g, "" if far else "far"))   # the empty battery stands there, it comes first
			var rw := _font.get_string_size(rs, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			draw_string_outline(_font, r.end - Vector2(rw + 5.0, 6.0), rs, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 4, Color(0, 0, 0, 0.9))
			draw_string(_font, r.end - Vector2(rw + 5.0, 6.0), rs, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.9))
		# Name fitted to the room left by the X / NO ARC marks: long form,
		# then the plain name, then the family ("LASER"), never cut mid-word.
		var room := r.size.x - 12.0 - (28.0 if not alive else 0.0)
		var marked: bool = (why.has(g) or short.has(g) and not far) and alive and on and not (dry.has(g) and out_of_battery)
		if marked:
			room -= _font.get_string_size("TOO FAR" if not why.has(g) else "NO ARC", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 10.0
		# The whole array is one weapon to its gunner, not its aperture.
		var full_nm: String = "BEAM ARRAY" if ship.types[g] == "aperture" else Clarity.part_name(ship.types[g]).to_upper()
		var nm: String = full_nm
		var signs: bool = dry.has(g) and out_of_battery   # the title has the words
		if signs:
			room -= _empty_sign(r)
		var tail: String = "" if signs else ("  " + str(dry[g])) if dry.has(g) else ("" if alive else ("  LOST" if ship.part_gone(g) else "  BROKEN"))
		if dead.has(g):
			tail = "  OFF" if dead.size() == guns.size() else "  OFF · " + MagField.CAUSE
		elif offs.has(g):
			tail = "  %s %d s" % [ShipSystems.off_word(ship, g), offs[g]]
		elif hot.has(g):
			tail = "  OVERHEATED" if ship.array_locked else ("  HEAT" if guns.size() == 1 or not ship.array_on else "  HEAT, %d s left" % ceili(ShipSystems.array_secs(ship, g)))
		elif probe.size() > 0 and Defs.WEAPONS[Defs.MODULES[ship.types[g]].weapon].get("effect", "") == "hack" and alive:
			tail = "  " + probe_words(probe, on and c >= 1.0)
		var short := ""   # a narrow tile: the target window names the part
		if probe.size() > 0 and tail.contains(" HACK") or tail.contains("  PROBE ON"):
			short = "HACKING %d s" % probe[2] if probe[2] > 0 else ("CLICK: HACK" if on and c >= 1.0 else "PROBE IS ON")
		if alive and not dry.has(g) and not dead.has(g) and not offs.has(g):
			var arc := _font.get_string_size("NO ARC", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 10.0
			var plain := _font.get_string_size(Defs.family(ship.types[g]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			room -= _low_sign(r, ship, g, arc if why.has(g) and on else 0.0, room - plain - (0.0 if marked else arc))
		else:
			_low_at.erase(g)
			lows.erase(g)
		# The mark's room is kept free also while it does not stand: a gun wears one
		# name in both states (vision, 28 Dec: GRAPPLE HOOK, then HOOK).
		var kept := 0.0
		if tail == "" and alive and on and not why.has(g) and not marked:   # (taken off already: HOOK read HO, 28 Dec)
			kept = _font.get_string_size("NO ARC", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 10.0
			room -= kept
		var shells := 0.0
		if tail == "" and not signs and not why.has(g):
			shells = FabGear.draw_tile(self, _font, r, ship, g, Color(0.04, 0.05, 0.08) if on and c >= 1.0 and _calm_a < 0.5 else Color.WHITE)
			room -= shells
		for cand in [full_nm + tail, Defs.family(ship.types[g]).to_upper() + tail, tail.strip_edges() if short != "" else full_nm, short if short != "" else full_nm, full_nm, Defs.family(ship.types[g]).to_upper()]:
			nm = cand
			if _font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x <= room:
				break
		# Beside the special shells the short name may take the room kept for NO ARC;
		# where even that is too little the shells say enough, and no name lies on them.
		if shells > 0.0 and _font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > room:
			room += kept + 8.0   # (the tile's right margin is counted twice, here and in draw_tile)
			if _font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > room:
				nm = ""
		if nm != "" and _font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > room:
			cut_now[g] = nm
			nm = ""   # the whole name or none, never "CA" (vision, 29 Dec)
		else:
			cut_now.erase(g)
		tiles_now[g] = nm
		# The name reads at every charge level (vision r13: "CHEAP CANN" on
		# the fill, "ON" dark on dark): dark on the full pale tile, else
		# white with a dark edge that holds on the fill and on the empty part.
		if on and _white[g] > 0.6 and _calm_a < 0.5:
			draw_string(_font, r.position + Vector2(6, 20), nm, HORIZONTAL_ALIGNMENT_LEFT, room, 13, Color(0.04, 0.05, 0.08))
		else:
			draw_string_outline(_font, r.position + Vector2(6, 20), nm, HORIZONTAL_ALIGNMENT_LEFT, room, 13, 4, Color(0.02, 0.03, 0.06, 0.95 if alive else 0.5))
			draw_string(_font, r.position + Vector2(6, 20), nm, HORIZONTAL_ALIGNMENT_LEFT, room, 13, Color(1, 1, 1, 0.95 if alive else 0.5))
	var frame := Color(READY, 1.0 - 0.8 * _calm_a) if ready else Color(1, 1, 1, 0.25)
	var flash := clampf(1.0 - _pulse_t / 0.5, 0.0, 1.0) * clampf(_pulse_t / READY_FADE, 0.0, 1.0)
	draw_rect(bar.grow(3), frame, false, 2.0 + 2.0 * flash)
	# Nothing to shoot at (cruise, empty space): ready guns are just ready.
	var quiet: bool = ready and controller.nothing_to_shoot(ship)
	# Gun view, pointing where no gun of the seat can fire: no call to click.
	var no_arc: bool = ready and not quiet and Clarity.gun_blocked()
	# A pilot with no lock: a click does fire, straight ahead (pilot guns
	# are fixed forward), so the line says exactly that and makes no
	# promise of a hit (vision, QA r11: "CLICK TO FIRE" before the lock).
	var t_now = arena.ships.get(ship.target_id)
	var ahead: bool = ready and not quiet and seat == "helm" and (t_now == null or not t_now.alive)
	click_hits = ready and not quiet and not no_arc and not off_aim and (ahead or shoots.any(func(gi: int) -> bool: return not why.has(gi) and not short.has(gi)))
	var head: String = ("GUNS READY" if quiet else ("READY - " + {"arc": "OUT OF ARC"}.get(Clarity.gun_why, why_word(Clarity.gun_why)) if no_arc else ("GUNS READY - CLICK FIRES AHEAD" if ahead else "VOLLEY READY - CLICK TO FIRE"))) if ready else ("CHARGING  %d %%" % mini(99, roundi(full * 100.0)) if not guns.is_empty() else "NO GUNS AT THIS SEAT")
	var no_cp: bool = guns.all(func(gi): return ship.hp[gi] <= 0.0 or not ship.is_online(gi))
	if linked and (no_cp or not ship.control_guns):
		head = "%s OFF: %s" % ["GUNS" if ship.control_guns else "CONTROL ROOM", HelmLines.short_of(ship, _first_off(ship, guns))]   # the ship bar's words; the line below has the cure
	elif no_cp and offs.is_empty() and dead.is_empty() and guns.any(func(gi): return ship.hp[gi] > 0.0):
		# Any seat: switched off for want of crew is no charge to wait for (28 Dec:
		# a lone pilot read CHARGING 0 % for good).
		head = "%s OFF: %s" % ["GUN" if guns.size() == 1 else "GUNS", HelmLines.short_of(ship, _first_off(ship, guns))]
	# Every gun gone: no charge to wait for (a "CHARGING 0%" here reads as broken HUD).
	if not guns.is_empty() and guns.all(func(gi): return ship.hp[gi] <= 0.0):
		# BROKEN can be fixed by hand, LOST is rebuilt after the fight (vision's
		# one word per meaning, 18 Dec).
		head = (guns_gone(ship, seat) if seat != "helm" else "ALL GUNS HERE LOST") if guns.all(func(gi): return ship.part_gone(gi)) else ""   # broken: the tiles say it
	elif out_of_battery:
		head = dry_head(ship, dry.keys())
	elif can_fire.is_empty() and not dead.is_empty():
		head = "%s OFF · %s" % ["GUN" if guns.size() == 1 else "GUNS", MagField.CAUSE]
	elif can_fire.is_empty() and not dry.is_empty():
		# Nothing loaded anywhere at this seat: the head says what is out and
		# where it comes from, in the ship bar's words.
		var words := {}
		for gi in dry:
			words[dry[gi]] = true
		if words.size() == 1:
			var w0: String = words.keys()[0]
			head = w0 + ": " + _carry(w0.trim_prefix("NO ").to_lower())
		else:
			head = "NOTHING LOADED AT THIS SEAT"
		if NearEnd.no_battery_way(ship, seat):
			var cut := _cut_line(ship, seat, dry.keys())
			head = cut if cut != "" else head
	elif can_fire.is_empty() and not offs.is_empty():
		head = off_head(offs.size(), ShipSystems.off_cause(ship, offs.keys()[0]))
	elif far:
		head = "OUT OF RANGE: %s, reach %s" % ["%s %s" % [t.design.get("name", ""), Clarity.metres(t_dist)], Clarity.metres(reach * EDGE)]   # named: it may not be the ship you look at; the reach at which this line goes away, so it never reads "555 m, reach 560 m"
	elif nose_off:
		head = nose_line(controller.pilot_face() if controller.pilot_locked() else Vector3.ZERO)   # R turns only a locked ship
	# A seat whose only gun is a beam array or a Halberd says what the click does.
	if arrays.size() == guns.size() and dry.is_empty() and offs.is_empty():
		var ah := array_head(ship, guns[0], ready)
		if ah != "" and (ship.array_on or ship.array_locked or (not far and why.is_empty())):
			head = ah
	elif cuts.size() == guns.size() and why.is_empty() and not far and ShipSystems.halberd_word(cuts[guns[0]]) != "" and (ready or head.begins_with("CHARGING")):
		head = ("READY   " if ready else head + "   ") + ShipSystems.halberd_word(cuts[guns[0]])
	elif cuts.size() < guns.size() and not far and (ready or head.begins_with("CHARGING")):
		# Beside another gun its tile is too narrow for that: the line names it.
		for g: int in cuts:
			if ShipSystems.halberd_word(cuts[g]) != "" and not why.has(g) and g in can_fire and ship.is_online(g):
				head += "    HALBERD: " + ShipSystems.halberd_word(cuts[g])
				break
	if off_aim and ready and head == "VOLLEY READY - CLICK TO FIRE":
		head = "NO ARC TO THE TARGET" if no_side else "GUNS READY - AIM AT THE TARGET"
	if no_foe and head.begins_with("VOLLEY READY"):
		head = "NO ARC TO ANY ENEMY"
	if ship.wind.size() > 5 and int(ship.wind[5]) in guns:
		head = "WIND-UP %.1f s · stay on target" % ship.wind[0]
	if dazed > 0.0:
		head = stun_words(dazed)
	var hit: int = shoots.filter(func(gi): return not why.has(gi) and not short.has(gi)).size()   # broken, dry and switched-off guns hit nothing (QA)
	if hit < real.size() and (not why.is_empty() or shoots.any(func(gi): return short.has(gi)) or linked) and not far and dazed <= 0.0 and not shoots.is_empty() and not no_cp and not nose_off and not off_aim and not no_foe and not (no_arc and real.size() == 1):   # one gun, and its reason stands here already
		head += "    %d/%d GUNS CAN HIT IT" % [hit, real.size()]
	if controller._autofire.get(seat, false) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		# Vision 19 Dec: "HOLDING FIRE" read as "not firing" while the button
		# was held. The held button fires each volley the moment it is
		# charged, so the line says that; heads that say why nothing fires
		# (out of range, nothing loaded, lost) get no promise added.
		if head.begins_with("CHARGING"):
			head += "    FIRES WHEN CHARGED"
		elif ready and arrays.is_empty() and not Clarity.gun_blocked() and not head.contains("[") and not off_aim and not no_foe:
			head += "    FIRING"
	if ready and Cloak.on(ship):   # the first click only asks (Cloak.hold_fire)
		head = "CLOAK ON - CLICK TWICE TO END IT AND FIRE"
	if ship.doors_part in guns and dazed <= 0.0:
		head = Warhead.bar_word(ship)
	# "GUNS READY" is news for a moment: with nothing in reach it goes, and is
	# back the moment something is (vision, 24 Dec).
	if not quiet or head != "GUNS READY":
		_quiet_since = Defs.game_time()
	elif Defs.game_time() - _quiet_since > QUIET_AFTER:
		head = ""
	if quiet and head == "GUNS READY" and Clarity.docked_now and not controller.in_lesson():
		head = ""   # nothing to shoot at a dock: the tiles say it (vision, 29 Dec)
	if no_shot:
		head = idle.line
	var room_line := _room_words(ship, _run_names(ship, guns)) if quiet and seat == "control" else ""
	_calm = quiet and head == ""
	if room_line != "":
		_bare_line(room_line, 2.0)
		head = ""
	head_now = head if room_line == "" else room_line
	if head.contains("["):
		_order_head(head)
		head = ""
	var hw := _font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	if hw > W + 20.0:
		# Narrow pane: short words, same facts.
		head = head.replace("VOLLEY READY - CLICK TO FIRE", "READY - CLICK").replace("CLICK TWICE TO END IT AND FIRE", "CLICK TWICE").replace("GUNS READY - CLICK FIRES AHEAD", "READY - FIRES AHEAD").replace(" GUNS CAN HIT IT", " CAN HIT").replace("FIRES WHEN CHARGED", "WILL FIRE").replace("    ", "   ")
		hw = _font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	# Dark plate under the title (over a white-hot star the outline alone
	# was thin; first-timer audit).
	if head != "":
		draw_rect(Rect2((W - hw) / 2.0 - 8.0, -14.0, hw + 16.0, 21.0), Color(0.02, 0.03, 0.06, 0.82))
		# The title stands above the bar's own rect: marks keep off it too.
		Clarity.add_block(Rect2(global_position + Vector2((W - hw) / 2.0 - 6.0, -16.0), Vector2(hw + 12.0, 22.0)))
	draw_string_outline(_font, Vector2((W - hw) / 2.0, 2), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 6, Color(0, 0, 0, 0.9))
	draw_string(_font, Vector2((W - hw) / 2.0, 2), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, READY if ready else Color(1, 1, 1, 0.85))
	# Crew strip: the other gun seats' charge, so you can fire together.
	# Titled, only seats that have guns, and only while someone else (a bot
	# counts) mans one of them (vision batch 3 D: three bare bars said nothing).
	var seats: Array = []
	var others := false
	for st0 in ship.seats():
		var has_gun := false
		for i in ship.types.size():
			if Defs.MODULES[ship.types[i]].has("weapon") and ControlLinks.gun_seat(ship, i, ship.control_guns) == st0:
				has_gun = true
				break
		if not has_gun or st0 != seat and seat_out(ship, st0) == "NO ONE":
			continue   # a gun nobody can fire has no place in the row a pilot looks at (vision, 24 Dec)
		seats.append(st0)
		if st0 != seat and (Clarity.seat_player(arena, ship.ship_id, st0) != "" or (arena.bot_at(ship, st0) if CrewDrones.on(ship) else arena.has_method("_bots_allowed") and arena._bots_allowed(ship.team, ship))):
			others = true
	var note_dy := 0.0
	# Without a target nobody calls a volley, and the pilot's key row has that place
	# (with a gunner aboard it lay on the hull).
	strip = seats.size() > 1 and others and t != null and t.alive
	if not strip and seat == "helm":
		note_dy = ROW_LIFT   # the pilot's key row stands between tiles and note
	if strip:
		# No heading: the seats' names say what the bars are (clutter plan, 13).
		# The strip and its captions on one dark plate (vision: edge-only
		# captions were thin over a star or a bright cloud).
		var cw := (W - 6.0 * (seats.size() - 1)) / seats.size()
		for st1: String in seats:
			var o1 := "" if Clarity.station_broken(ship, st1) else seat_out(ship, st1)
			if o1 != "" and o1 != "NO ONE" and _font.get_string_size(str(SEAT_NAMES.get(st1, st1.to_upper())) + "  " + o1, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > cw:
				note_dy = 13.0   # a second caption line: the note below moves down
		draw_rect(Rect2(-6.0, 43.0, W + 12.0, 33.0 + note_dy), Color(0.02, 0.03, 0.06, 0.82))
		for k in seats.size():
			var st: String = seats[k]
			var out := seat_out(ship, st)
			var cc: float = ship.seat_full_charge(st) if out == "" else 0.0
			var r := Rect2(k * (cw + 6.0), 48, cw, 8)
			draw_rect(r, Color(0.1, 0.12, 0.17, 0.9))
			# Its guns pass the target by: never white, and the tiles' grey cap.
			var past: bool = out == "" and cc > 0.0 and (_seat_passes(ship, st, t) or _seat_short(ship, st, t))
			if past:
				capped[st] = true
			draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(cc, 0, 1), r.size.y)), READY if cc >= 1.0 and not past else FILL.darkened(0.6 if past else 0.4))
			if past:
				draw_rect(Rect2(r.position, Vector2(r.size.x, 3.0)), CAP)
			if st == seat:
				draw_rect(r.grow(1.5), Color(1, 1, 1, 0.6), false, 1.0)
			var broke: bool = Clarity.station_broken(ship, st)
			if st == seat and out.begins_with("OFF "):
				out = ""   # your own tiles say it
			# Seat names only, the same at every size (who sits where is on
			# the ship bar): "PILOT", "GUN 1"; a full bar and bright words = ready.
			var nm: String = str(SEAT_NAMES.get(st, st.to_upper()))
			var lab: String = nm
			var ls := 12
			if broke:
				# Broken station: black bar with a white X, says so in words.
				draw_rect(r, Color.BLACK)
				draw_line(r.position, r.end, Color.WHITE, 1.5)
				draw_line(Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y), Color.WHITE, 1.5)
				lab = nm if st == seat else nm + " BROKEN"   # your own tiles say it
			elif out == "NO ONE":   # always one line: the note below keeps its place
				lab = nm + " " + out
				while ls > 9 and _font.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, ls).x > cw + 2.0:
					ls -= 1
			elif out != "":
				# Empty bar and the reason; under the name when the column is
				# too narrow for both on one line.
				if _font.get_string_size(nm + "  " + out, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x <= cw:
					lab = nm + "  " + out
				else:
					var ofs := 11   # never into the next seat's word ("NO BATTEROFF 4 s")
					while ofs > 8 and _font.get_string_size(out, HORIZONTAL_ALIGNMENT_LEFT, -1, ofs).x > cw + 2.0:
						ofs -= 1
					draw_string_outline(_font, r.position + Vector2(0, 35), out, HORIZONTAL_ALIGNMENT_LEFT, -1, ofs, 4, Color(0, 0, 0, 0.9))
					draw_string(_font, r.position + Vector2(0, 35), out, HORIZONTAL_ALIGNMENT_LEFT, -1, ofs, READY)
			seats_now[st] = lab if out == "" or lab.contains(out) else lab + " " + out
			draw_string_outline(_font, r.position + Vector2(0, 22), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, ls, 4, Color(0, 0, 0, 0.9))
			draw_string(_font, r.position + Vector2(0, 22), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, ls, READY if cc >= 1.0 and not past else Color(1, 1, 1, 0.7))
	# One small line: last volley, or what's wrong.
	var ink := READY
	var note: String = controller._fx.volley_text()
	var ore: bool = controller.nothing_to_shoot(ship) and GunCut.offered(controller.arena, ship, seat)
	if ore and note.begins_with("LAST VOLLEY"):
		note = ""   # "0/3 HIT, ROCK x3" is no news to who cuts ore
	if "--shot-volley-wrap" in OS.get_cmdline_user_args():   # dev still: a line too long for the bar
		note = "LAST VOLLEY  2/2 HIT   COCKPIT LOST   POWER CORE LOST"
	if Clarity.station_broken(ship, seat):
		note = ""   # the big line has it, and the ship bar the key
	elif seat == "helm" and HelmLines.dry(ship) != "":
		note = HelmLines.dry(ship)
	elif note == "" and _new_foe(ship):
		note = CrewDrones.line(arena, ship)   # said when it changes, also over a lasting OFF line
		ink = Color(0.86, 0.92, 1.0, 0.9)
	elif note == "" and ship.offline_summary() != "" and not _others_off(ship, seat):
		note = ship.offline_note(seat)
		if (head.begins_with("OFF BY ") or head.begins_with("HACKED")) and (note.begins_with("OFF ") or note.begins_with("HACKED")) and not note.contains(" need"):
			note = meanwhile(ship, seat)   # the head has said the rest
			if note != "":
				ink = Color(0.86, 0.92, 1.0, 0.9)
	elif note == "" and HelmLines.goes_off(ship) != "":
		note = HelmLines.goes_off(ship)
	elif note == "":
		note = OutDrones.line(arena, ship)
		if note == "" and ship.hand_foe != 0:
			note = CrewDrones.line(arena, ship)
		if note != "":
			ink = Color(0.86, 0.92, 1.0, 0.9)   # it tells, it does not ask for anything
	# What the hook or the tractor holds, and how to let go, comes before an
	# OFF that lasts; how to fire them only when nothing else is told.
	var tool: String = controller.tool_words(ship, seat)
	if tool == "" and ore:
		tool = GunCut.cue(controller.arena, ship, controller._turret_pos(ship, seat), controller._aim_dir(ship))
	# Who mines reads how to cut. What goes off, or is off, is news to them for a
	# moment; the ship bar keeps it.
	if ore and tool != "" and (note.begins_with("OFF:") or note != "" and note == HelmLines.goes_off(ship)):
		var what_off := note.get_slice(" IN ", 0)
		if what_off != _ore_told:
			_ore_told = what_off
			_ore_at = Defs.game_time()
		if Defs.game_time() - _ore_at > ORE_NEWS:
			note = ""
	elif not ore:
		_ore_told = ""
	if note == "" or ((tool.contains(" HOLD") or Grinder.is_meal(tool)) and (note.begins_with("OFF") or ink != READY)):
		note = ""
		tool_now = tool
		if head.contains("CLICK"):   # one click, one meaning: it fires the guns and this with them (vision, 28 Dec)
			tool_now = tool.replace("[CLICK] fire the hook", "the same click fires the hook").replace("[CLICK] grab with", "the same click grabs with")
		if tool_now != "":
			_tool_row(tool_now, 91.0 + note_dy)
	if note.begins_with("OFF:") and (note.contains(" need") or note.contains(", the ")):
		# Clean two lines: what is off, then the cure and the key.
		if note != _off_told:
			_off_told = note
			_off_at = Defs.game_time()
		var cut := note.find(" need")
		if cut < 0:
			cut = note.find(", the ")   # a lost bridge, not a lack of crew
		var what := note.substr(0, cut)
		if _font.get_string_size(what, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > (W if W < W_MAX else W + 200.0):
			what = "OFF: %d systems" % (what.count(",") + 1)
		var by_loss := note[cut] == ","
		var cure := note.substr(cut + (2 if by_loss else 1))
		var line := "%s%s%s" % [what, ", " if by_loss else " ", cure.replace("   (P: what stays on)", "   %s   [P] change" % StaysOn.name_of(ship)).replace(" (Command Points)", "")]
		if Defs.game_time() - _off_at > OFF_WHOLE and not Clarity.informed:
			_tool_row(off_short(note, ship.offline_parts("control").size(), StaysOn.name_of(ship)), 91.0 + note_dy, ink)
			note = ""
		elif W < W_MAX:
			note = what + "\n" + cure.replace("   (P: what stays on)", "  ·  %s, P changes it" % StaysOn.name_of(ship))
		else:
			# One line, its key in a cap: two reached into the bottom keys
			# of a ship with a saw (vision's worst case, 24 Dec).
			_tool_row(line, 91.0 + note_dy, ink)
			note = ""
	elif not note.begins_with("OFF:"):
		_off_told = ""   # nothing off any more: the next one is news
	if note != "" and note == HelmLines.goes_off(ship):
		if HelmLines.no_command(ship):
			ink = Color(0.86, 0.92, 1.0, 0.9)   # nothing left to do about it: it tells
		# One row; at a gun over the bar: under it is your own hull (vision, 28 Dec).
		_tool_row(note, GUN_NOTE_Y if Clarity.gun_pov and Clarity.at_gun else 91.0 + note_dy, ink)
	elif note != "" and note_dy == ROW_LIFT:
		_tool_row(note, 91.0 + note_dy, ink)   # one line's room only
	elif note != "":
		note_now = note
		var room: float = W if W < W_MAX else W + 200.0
		note = wrap_items(_font, note, room, 13)
		var nw := 0.0
		for ln in note.split("\n"):
			nw = maxf(nw, _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
		nw = minf(nw, room)
		var nx := (W - nw) / 2.0
		# On a dark plate like every other line: your own white hull edge ran
		# through it at a gun (vision, 23 Dec).
		var nh := _font.get_multiline_string_size(note, HORIZONTAL_ALIGNMENT_CENTER, nw + 1.0, 13, 2).y
		note_rect = Rect2(nx - 7.0, 90.0 + note_dy - _font.get_ascent(13) - 2.0, nw + 14.0, nh + 4.0)
		draw_rect(note_rect, Color(0.02, 0.03, 0.06, 0.82))
		# Wraps to a second line instead of running into the next pane.
		draw_multiline_string_outline(_font, Vector2(nx, 90 + note_dy), note, HORIZONTAL_ALIGNMENT_CENTER, nw, 13, 2, 5, Color(0, 0, 0, 0.9))
		draw_multiline_string(_font, Vector2(nx, 90 + note_dy), note, HORIZONTAL_ALIGNMENT_CENTER, nw, 13, 2, ink)
		Clarity.add_block(Rect2(get_global_rect().position + Vector2(nx, 74 + note_dy), Vector2(nw, 40)))


## In a fight a gunner is not told what lacks crew elsewhere: the ship bar shows it
## (TOO FEW CREW), and nothing at this seat changes it. A gun of this seat is told.
static func _others_off(ship: Node, seat: String) -> bool:
	var off: Array = ship.offline_parts("control")
	return Clarity.fight_now and seat.begins_with("gun") and not off.is_empty() and not off.any(func(i: int) -> bool: return ship.seat_of[i] == seat)


## What is off for lack of crew stands whole for a moment when it changes and
## with Tab; after that how much, and the key (clutter plan, 14).
const OFF_WHOLE := 6.0   # s
var _off_told := ""
const ORE_NEWS := 3.0   # s
var _ore_told := ""
var _ore_at := -100.0
var _off_at := -100.0


static func off_short(note: String, n: int, choice: String) -> String:
	return "%d system%s OFF%s" % [n, "" if n == 1 else "s", "   %s   [P] change" % choice if note.contains("(P:") else ""]


const HEAT := Color("c06a14")
const HURT := 0.8          # below this share of its health a gun is worth mending while it is off
const HOT_LAST := 3.0   # s before the shutdown in which the tile's frame pulses

## Heat fills the tile like charge, but full means off: amber, with a scale of
## ten ticks and the word HEAT, so it never reads as "soon ready".
func _heat(r: Rect2, f: float, last: bool) -> void:
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(f, 0.0, 1.0), r.size.y)), HEAT)
	for k in range(1, 10):
		var x := r.position.x + r.size.x * k / 10.0
		draw_line(Vector2(x, r.end.y - 6.0), Vector2(x, r.end.y), Color(1, 1, 1, 0.85), 1.0)
	if last:
		draw_rect(r.grow(1.0), Color(READY, 0.35 + 0.65 * absf(sin(_pulse_t * PI * 1.5))), false, 3.0)


## The launcher's tile once its probe has landed.
static func probe_words(probe: Array, ready: bool) -> String:
	var part := Clarity.part_name(probe[0].types[probe[1]]).to_upper() + (" +%d" % (probe[3] - 1) if probe[3] > 1 else "")
	if probe[2] > 0:
		return "HACKING %s %d s" % [part, probe[2]]
	return ("CLICK: HACK %s" if ready else "PROBE ON %s") % part


## The line over a beam array's tile.
static func array_head(ship: Node, g: int, ready: bool) -> String:
	if ship.array_locked:
		return Keybinds.fmt("OVERHEATED: HOLD {fix} at the array")
	if ShipSystems.array_power(ship, g).x == 0:
		return "BEAM ARRAY: no emitter works"
	var left := ceili(ShipSystems.array_secs(ship, g))
	if ship.array_on and ship.array_mod == g:
		return "BEAM ON   SHUTS DOWN IN %d s" % left
	if not ready:
		return ""
	return "CLICK: BEAM ON" + (" (%d s left in it)" % left if ship.array_heat > 5.0 and ship.array_mod == g else "")


## The one line about it at a gun; the tiles say which gun and how long. The
## same hit stood here four times (vision, 23 Dec).
static func off_head(n: int, by: String) -> String:
	if by == "HACK":
		return Keybinds.fmt("HACKED: hold {fix} at the probe")
	return "OFF BY %s, back by %s" % [by, "itself" if n == 1 else "themselves"]


## What its gunner can do in those seconds: a hurt gun is mended while it is off
## (QA round 62: "back by itself" reads as wait).
static func meanwhile(ship: Node, seat: String) -> String:
	for i in ship.types.size():
		if ship.seat_of[i] == seat and seat != "helm" and Defs.MODULES[ship.types[i]].has("weapon") and ship.hp[i] > 0.0 \
				and ship.hp[i] < ship.max_hp[i] * HURT and ShipSystems.off_secs(ship, i) > 0 and ShipSystems.off_cause(ship, i) != "HACK":
			return Keybinds.fmt("your gun is hurt: stand up ({man}), hold {fix}: repair it meanwhile")
	return ""


static func stun_words(secs: float) -> String:
	return "STUNNED %d s" % ceili(secs - 0.05)


## A stunned seat without guns has no bar to say it on: the words alone, in
## the bar's place.
## K held over live charges: this is all the pilot does now, so it takes the
## whole bar. It fills up to the blast and says who stands in it.
func _detonate_plate(ship: Node, held: float) -> void:
	shows = true
	var n: int = ship.count_alive("charge")
	var in_it := ShipSystems.crew_in_blast(ship, arena)
	var is_armed := held >= Defs.DETONATE_HOLD
	head_now = "ARMED · let go: detonate" if is_armed else "HOLD %d s more: arm · let go: stop" % maxi(1, ceili(Defs.DETONATE_HOLD - held - 0.05))
	var bar := Rect2(0.0, 12.0, W, 34.0)
	draw_rect(bar.grow(6), Color(0.0, 0.0, 0.0, 0.85))
	_heat(bar, held / Defs.DETONATE_HOLD, false)
	draw_rect(bar.grow(3), READY, false, 2.0)
	var t := plural_charges(n) + ("   GO OFF AT THE TOUCH" if is_armed and n > 1 else "   GOES OFF AT THE TOUCH" if is_armed else "") + ("   %d CREW IN THE BLAST" % in_it if in_it > 0 else "")
	tiles_now[-1] = t
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var at := Vector2((W - w) / 2.0, bar.position.y + 23.0)
	draw_string_outline(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color.BLACK)
	draw_string(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, READY)
	# The key itself first: whoever took the helm over must know which one.
	var key := Keybinds.key_name(KEY_K).to_upper()
	var kw := _font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 14.0
	var hw := kw + 8.0 + _font.get_string_size(head_now, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var x := (W - hw) / 2.0
	draw_rect(Rect2(x - 8.0, -22.0, hw + 16.0, 27.0), Color(0.02, 0.03, 0.06, 0.86))
	draw_rect(Rect2(x, -18.0, kw, 21.0), READY, false, 2.0)
	Clarity.key_string(self, _font, Vector2(x + 7.0, -1.5), key, 16, READY)
	draw_string(_font, Vector2(x + kw + 8.0, -1.0), head_now, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, READY)
	head_now = "[%s] %s" % [key, head_now]
	Clarity.add_block(Rect2(global_position + Vector2(-6.0, -18.0), Vector2(W + 12.0, 70.0)))


static func plural_charges(n: int) -> String:
	return "%d CHARGES" % n if n != 1 else "1 CHARGE"


func _stunned_plate(secs: float) -> void:
	shows = true
	var t := stun_words(secs)
	head_now = t
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	var r := Rect2((W - w) / 2.0 - 12.0, 6.0, w + 24.0, 32.0)
	draw_rect(r, Color(0.02, 0.03, 0.06, 0.86))
	draw_rect(r, READY, false, 2.0)
	draw_string(_font, Vector2((W - w) / 2.0, 29.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, READY)
	Clarity.add_block(Rect2(global_position + r.position, r.size))


## What gun part g is out of, in the ship bar's words, or "" (loaded, dead, or
## a part that needs no store).
static func dry_word(ship: Node, g: int) -> String:
	if ship.hp[g] <= 0.0 or Supply.kind(ship.types[g]) == "":
		return ""
	var sl: Vector2i = Supply.shots_left(ship, g)
	if sl.y <= 0 or sl.x > 0:
		return ""
	if Supply.is_warhead(ship.types[g]):
		return "NO WARHEAD"
	return "NO " + Supply.store_word(ship.types[g]).to_upper()


const LOW := 2             # shots left at which a gun asks for more (vision, 24 Dec)
const LOW_PULSE := 0.6     # s: one pulse, then it stands still
var _low_at := {}          # gun -> when its sign came up
var lows := {}             # guard: gun -> the words of its sign


## Shots gun g still has, when they are nearly gone; 0 = plenty, none, or a gun
## that never holds more.
static func low_left(ship: Node, g: int) -> int:
	if Supply.kind(ship.types[g]) == "" or Supply.is_warhead(ship.types[g]) or FabGear.armed(ship, g):
		return 0
	var sl: Vector2i = Supply.shots_left(ship, g)
	return sl.x if sl.x > 0 and sl.x <= LOW and sl.y > LOW + 1 else 0


## Nearly empty, at the right end of its tile: the store's sign and how many
## shots are left; the number alone where the word would leave less than `free` px,
## so that the gun keeps its name. Returns the width it took.
func _low_sign(r: Rect2, ship: Node, g: int, right: float, free: float) -> float:
	lows.erase(g)
	var left := low_left(ship, g)
	if left == 0 or FabGear.tile_word(ship, g) != "":
		_low_at.erase(g)
		return 0.0
	if not _low_at.has(g):
		_low_at[g] = Defs.game_time()
	var words := "%d LEFT" % left
	var tw := _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	if r.size.x <= 130.0 or tw + 34.0 > free:
		words = str(left)
		tw = _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var w := tw + 26.0
	var t := clampf((Defs.game_time() - float(_low_at[g])) / LOW_PULSE, 0.0, 1.0)
	var box := Rect2(r.end.x - right - w - 4.0, r.position.y + 5.0, w, r.size.y - 10.0)
	draw_rect(box.grow(1.5 + 4.0 * sin(t * PI)), Color(0.02, 0.03, 0.06))
	draw_rect(box, Clarity.AMBER)
	var ink := Color(0.04, 0.05, 0.08)
	var c := Vector2(box.position.x + 11.0, box.get_center().y)
	if Supply.kind(ship.types[g]) == "energy":   # a bolt
		draw_colored_polygon(PackedVector2Array([c + Vector2(2, -8), c + Vector2(-5, 1.5), c + Vector2(-0.5, 1.5)]), ink)
		draw_colored_polygon(PackedVector2Array([c + Vector2(-2, 8), c + Vector2(5, -1.5), c + Vector2(0.5, -1.5)]), ink)
	else:   # a shell, point up
		draw_rect(Rect2(c + Vector2(-3.5, -2.0), Vector2(7.0, 9.0)), ink)
		draw_colored_polygon(PackedVector2Array([c + Vector2(-3.5, -2.0), c + Vector2(0, -8.0), c + Vector2(3.5, -2.0)]), ink)
	draw_string(_font, Vector2(box.position.x + 20.0, c.y + 4.5), words, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
	lows[g] = words
	return w + 2.0 if words == str(left) else w + 8.0


## Why a crew seat cannot volley at all, or "": every gun it has is lost,
## broken or empty. Its strip bar is then empty and says this word (QA r18b:
## four full white bars on a ship with nothing left to fire).
static func seat_out(ship: Node, st: String) -> String:
	# Bought crew or free bots: a gun nobody works stays silent. The free ones
	# leave too, with the last person of a boarded ship (CombatShip.bots_left).
	if st != "helm" and Gunnery.arena != null and not Gunnery.arena.seat_taken(ship.ship_id, st) and not Gunnery.arena.bot_at(ship, st):
		return "NO ONE"
	var words := {}
	var back := 0
	var off := ""
	var dead := 0
	var gone := 0
	var n := 0
	for g in ship.types.size():
		if ship.ghost[g] or not Defs.MODULES[ship.types[g]].has("weapon") or ControlLinks.gun_seat(ship, g, ship.control_guns) != st:
			continue
		n += 1
		if ship.hp[g] <= 0.0:
			dead += 1
			gone += int(ship.part_gone(g))
			continue
		var w := dry_word(ship, g)
		if w == "" and ShipSystems.off_secs(ship, g) > 0:
			back = maxi(back, ShipSystems.off_secs(ship, g))
			continue
		if w == "" and not ship.is_online(g):   # switched off, and no clock brings it back
			off = MagField.CAUSE if ShipSystems.mag_dead(ship, g) else HelmLines.short_of(ship, g)
			continue
		if w == "":
			return ""   # this one can fire
		words[w] = true
	if n == 0:
		return ""
	if dead == n:
		return "LOST" if gone == n else "BROKEN"
	if back > 0:
		return "OFF %d s" % back
	if off != "":
		return off
	for w: String in ["NO MISSILES", "NO BOMBS", "NO SHELLS"]:   # the ship bar's order
		if words.has(w):
			return w
	return "NO BATTERY"


## Wraps a line made of items joined by three spaces ("LAST VOLLEY  2/2 HIT
## COCKPIT LOST   POWER CORE LOST") between items only, so no name is cut in
## two (QA r16: "POWER" ended one line and "CORE LOST" began the next). Lines
## that already hold a line break are left as they are.
static func wrap_items(font: Font, text: String, room: float, size: int) -> String:
	if text.contains("\n") or font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= room:
		return text
	var lines: Array = []
	var cur := ""
	for it in text.split("   ", false):
		var tryl: String = it if cur == "" else cur + "   " + it
		if cur != "" and font.get_string_size(tryl, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > room:
			lines.append(cur)
			cur = it
		else:
			cur = tryl
	if cur != "":
		lines.append(cur)
	return "\n".join(lines)


## The crew drones shoot at somebody else than a moment ago.
var _foe := 0
var _foe_t := -99.0

func _new_foe(ship: Node) -> bool:
	if ship.hand_foe != _foe:
		_foe = ship.hand_foe
		_foe_t = Time.get_ticks_msec() / 1000.0
	return _foe != 0 and Time.get_ticks_msec() / 1000.0 - _foe_t < 6.0


## Where more rounds come from. With none in the stores "carry them from a
## storage room" sends you to an empty room: the ship bar's words then.
func _carry(what: String) -> String:
	var dock_only: bool = what == "warheads" and Supply.warhead_at_dock   # never a hand load
	if dock_only or Storage.current != null and Storage.current.count(_ship(), "shell" if what == "shells" else "rocket") < 1.0:
		return "none aboard" + (", dock at your base" if Economy.current != null else "")
	return "carry %s from a storage room" % what
