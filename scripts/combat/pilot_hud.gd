extends Control
const CombatShip := preload("res://scripts/combat/combat_ship.gd")
## The pilot's cues, drawn over the pilot's view:
## free flight: the aim cross (where you steer) and a ring where the nose
## points now; locked: brackets on the target, the face you show it, the
## range you hold and the keys that move you around it.

var arena: Node
var controller: Node
var _font: Font


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _process(_delta: float) -> void:
	visible = controller.my().get("seat", "") == "helm" and not Clarity.map_open \
		and Clarity.modal_rect.size.x <= 0.0   # a panel never cuts its key rows in half
	if visible:
		# The key rows fade once used: the clock runs only while you fly
		# (vision r11: focused HUD).
		for k in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E]:
			if Input.is_physical_key_pressed(k):
				Clarity.hint_t += _delta
				break
		queue_redraw()


## Camera and screen rectangle of the pilot's view.
func _view() -> Array:
	if controller._split_on():
		var sv = controller._split
		return [sv._cams[0], sv._rects[0], sv._subs[0].get_visible_rect().size]
	var vs := get_viewport().get_visible_rect().size
	return [controller._camera, Rect2(Vector2.ZERO, vs), vs]


func _project(v: Array, p: Vector3):
	var cam: Camera3D = v[0]
	if cam.is_position_behind(p):
		return null
	var rect: Rect2 = v[1]
	var sp := cam.unproject_position(p)
	return rect.position + sp * (rect.size / v[2])


func _text(pos: Vector2, s: String, size: int, col: Color, center := true) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := pos - Vector2(w / 2.0 if center else 0.0, 0)
	draw_string_outline(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.85))
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


var small_rows: Array[Rect2] = []   # guard: the small key rows and state lines of this frame

func _draw() -> void:
	small_rows.clear()
	var me: Dictionary = controller.my()
	var ship = arena.ships.get(me.get("ship", 0))
	if ship == null:
		return
	var v := _view()
	# Where your ship is on screen, for everything that keeps off it (locked
	# on too, when the travel row that also writes it is not drawn).
	var own = _ship_rect(ship, v)
	Clarity.own_ship_rect = own if own != null else Rect2()
	Clarity.own_ship_frame = Engine.get_process_frames()
	var rect: Rect2 = v[1]
	var mid := rect.position + rect.size / 2.0
	# Text column clear of the sensor globe (top left) and the pose picture.
	var tx := rect.position.x + rect.size.x * 0.6
	var g: Control = controller._globe
	if g and g.visible and g.position.y < 200.0:
		tx = maxf(tx, g.position.x + g.size.x + 240.0)
	tx = minf(tx, rect.position.x + rect.size.x - 250.0)
	if not controller._split_on():
		tx = mid.x
	var white := Color(1, 1, 1, 0.9)
	var act := Clarity.ACT
	if Clarity.simple() or not controller._split_on():
		_draw_simple(ship, v, rect, white)
		return
	if controller.pilot_locked():
		var t = arena.ships.get(ship.target_id)
		var tp = _project(v, t.global_position)
		if tp != null:
			var s := 26.0
			for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var corner: Vector2 = tp + c * s
				draw_line(corner, corner - Vector2(c.x * 10, 0), act, 3.0)
				draw_line(corner, corner - Vector2(0, c.y * 10), act, 3.0)
		var dist: float = ship.global_position.distance_to(t.global_position)
		var face: Vector3 = controller.pilot_face()
		_text(Vector2(tx, rect.position.y + 120), "LOCKED ON  %s" % t.display_name(), 22, act)
		var push := Input.get_axis("move_forward", "move_back")
		var does := "holding %s" % Clarity.metres(ship.hold_range if ship.hold_range > 0.0 else dist) if absf(push) <= 0.1 else "closing" if push < 0.0 else "backing off"
		_text(Vector2(tx, rect.position.y + 148), "Showing it your %s    range %s (%s)" % [controller.face_name(face), Clarity.metres(dist), does], 18, white)
		var pose_at := Vector2(rect.position.x + rect.size.x - 70, rect.position.y + 300)
		if not controller._split_on():
			pose_at = Vector2(mid.x + 330, mid.y + 60)
		_draw_pose(pose_at, face)
		if Defs.PREFERRED_SPOT:
			_draw_spot(ship, v)
		_text(Vector2(tx, rect.position.y + 172), "A/D Q/E fly around it, W/S closer / farther, let go: it holds that distance", 15, Color(1, 1, 1, 0.8))
		_text(Vector2(tx, rect.position.y + 192), "mouse turns your ship   %s roll   R nose to it   right click: let go" % controller._strafe_keys(), 15, Color(1, 1, 1, 0.8))
	else:
		_draw_stick(mid)
		# Centre the hint in the free space right of the sensor globe.
		var hx: float = mid.x
		if controller._split_on() and controller._globe.visible:
			hx = maxf(mid.x, (controller._globe.position.x + controller._globe.size.x + rect.end.x) / 2.0)
		if not controller._split_on():
			return  # chase view: the HUD lines already list these keys
		_text(Vector2(hx, rect.position.y + 120), "FREE FLIGHT   right click: LOCK ON to the enemy nearest your aim", 18, Color(1, 1, 1, 0.85))
		_text(Vector2(hx, rect.position.y + 144), "move the mouse to turn (it eases off)   A/D turn   W/S speed   Q/E up / down   %s sideways" % controller._strafe_keys(), 15, Color(1, 1, 1, 0.75))


## A little top-down and side picture of your ship's pose toward the target
## (target above), so the crew can see which side faces it.
func _draw_pose(c: Vector2, face: Vector3) -> void:
	var b := Basis.from_euler(face)
	draw_circle(c, 46.0, Color(0, 0, 0, 0.45))
	draw_line(c, c + Vector2(0, -44), Clarity.ACT, 2.0)
	_text(c + Vector2(0, -50), "target", 12, Clarity.ACT)
	# Top-down: the ship's nose arrow projected on the plane.
	var nose := b * Vector3.FORWARD
	var right := b * Vector3.RIGHT
	var n2 := Vector2(nose.x, nose.z)
	var r2 := Vector2(right.x, right.z)
	var col := Color("8ccbff")
	if n2.length() > 0.2:
		n2 = n2.normalized()
		var tip := c + n2 * 30.0
		draw_line(c - n2 * 22.0, tip, col, 4.0)
		draw_line(tip, tip - n2 * 10.0 + n2.orthogonal() * 7.0, col, 4.0)
		draw_line(tip, tip - n2 * 10.0 - n2.orthogonal() * 7.0, col, 4.0)
	else:
		_text(c + Vector2(0, 6), "UP" if nose.y > 0.0 else "DOWN", 14, col)
	if r2.length() > 0.2:
		draw_line(c - r2.normalized() * 12.0, c + r2.normalized() * 12.0, col, 2.0)


## What the locked ship does right now: with W or S held it keeps no distance (vision,
## 28 Dec); let go, it comes to rest at hold_range and keeps that. push: the axis, W = -1.
static func lock_words(ship: Node, push: float, how: String) -> String:
	if absf(push) > 0.1:
		return "LOCKED ON · " + ("closing" if push < 0.0 else "backing off")
	return "LOCKED ON · keeping %s · %s" % [Clarity.metres(maxf(ship.hold_range, 0.0)), how]


## What the lock's hold does about the target's own moves. A station (or a
## ship with no thrust left) never closes in, so the line never says it might
## (QA r18b, at the Outpost).
static func hold_words(ship: Node, target: Node, dist: float) -> String:
	if target != null and target.is_stuck():
		return "it cannot move"
	return "lets it come closer" if ship.hold_yields(dist) else "backs off if it comes closer"


## SHIFT and SPACE after a lock: not in the frame that broke it (a kill already
## lights up the screen, vision 23 Dec), but ROW_WAIT later, over ROW_FADE. A
## press shows them at once. Returns how much of the row is there, 0..1.
const ROW_WAIT := 0.35
const ROW_FADE := 0.3
var _free_t := 99.0
var row_in := 1.0

func travel_row_in(locked: bool, delta: float) -> float:
	if locked:
		_free_t = 0.0
		return 0.0
	_free_t += delta
	if Input.is_physical_key_pressed(Keybinds.key("cruise")) or Input.is_physical_key_pressed(Keybinds.key("jump")):
		_free_t = 99.0
	return clampf((_free_t - ROW_WAIT) / ROW_FADE, 0.0, 1.0)


## A Core aboard holds the cruise back: said for as long as you cruise with it,
## in the place that says CRUISING (vision, 24 Dec).
const CORE_SLOW := "CORE ABOARD: "
const SHARES := {0.5: "half cruise", 0.25: "a quarter of cruise", 0.75: "three quarters of cruise", 0.333: "a third of cruise", 0.667: "two thirds of cruise"}


## The knob may change (MatchRules.carrier_cruise): the word follows it.
static func core_words(share: float) -> String:
	for s: float in SHARES:
		if absf(s - share) < 0.004:
			return CORE_SLOW + SHARES[s]
	return CORE_SLOW + "slower cruise"


func core_slows(ship: Node) -> bool:
	var r = arena.get("match_rules")
	return r != null and ship.cruise_state in [1, 2] and r.cruise_share(ship) < 1.0


## Which hold you are in stands for a moment after the lock and after each
## change, then only with Tab (clutter plan, 15).
const HOLD_SAID := 4.0   # s
var _hold_said := []
var _hold_at := -100.0
var hold_shown := false   # guard


## SIMPLE view (and chase): the camera sits behind your nose, so draw where
## you steer (a small cross where the mouse aim points) and where the nose
## points now (a ring); one line of keys at the bottom, nothing else. The
## target itself is marked by the split view (bracket, line, edge arrow).
func _draw_simple(ship: Node, v: Array, rect: Rect2, white: Color) -> void:
	var cx := rect.position.x + rect.size.x * 0.5
	var y := rect.end.y - 30.0
	var tcx := cx   # the travel row keeps the screen's centre (under your ship)
	_miner = _miner_of(ship)
	_miner_alone = not _miner.is_empty() and _miner[0] and not range(ship.types.size()).any(func(i): return Defs.family(ship.types[i]) == "mining" and ship.hp[i] > 0.0 and ControlLinks.mining_manned(ship, i, arena))
	var was_full := _full
	_full = _hold_full(ship)
	_say_full(was_full, rect)
	cx = _fly_cx(cx, y)
	if not _miner.is_empty():
		var nw: float = _row_parts([_miner_wide()], 14)[1]
		_draw_miner(cx + _fly_w() / 2.0 - nw / 2.0, y)
		cx -= nw / 2.0   # N is the row's last key
	bright_key = ""
	if controller.at_base_helm(ship):
		_draw_command(ship, tcx, y, v)
		return
	row_in = travel_row_in(controller.pilot_locked(), get_process_delta_time())
	if controller.pilot_locked():
		if Defs.PREFERRED_SPOT:
			_draw_spot(ship, v)
		# Locked on: the ship holds the current distance until you fly.
		var hr: float = ship.hold_range if ship.hold_range > 0.0 else 0.0
		# Which hold (vision 19 Dec): a ship that backs off by itself says so.
		var tt = arena.ships.get(ship.target_id) if arena else null
		var dd: float = ship.global_position.distance_to(tt.global_position) if tt else hr
		var how := hold_words(ship, tt, dd)
		# Vision 19 Dec (builder's cold run: the lock swapped the whole row for
		# a second key set mid-flight): the same keys stay in the same places,
		# only the words that changed are marked; the two extras (H side, R
		# nose) show on Tab and in F1 help. Above it: one state line.
		var act := Clarity.ACT
		var push := Input.get_axis("move_forward", "move_back")
		var state := [["", lock_words(ship, push, how)]]
		var now := Defs.game_time()
		# Your keys change it, or the target does; the metres alone run on by
		# themselves while it lets the target close in.
		var hold := [ship.target_id, how]
		if _hold_said != hold or push != 0.0:
			_hold_said = hold
			_hold_at = now
		if Clarity.informed:
			state = [["H", "SIDE  " + controller.stance_face_name()], ["R", "nose to it"]] + state
		hold_shown = Clarity.informed or now - _hold_at < HOLD_SAID
		if _way_out_stands(ship):   # in the state line's place, for its seconds
			_draw_way_out(ship, tcx, y - 34.0)
		elif hold_shown:
			_keycaps(cx, y - 34.0, state, act)
		var ha := 0.8 * Clarity.hint_alpha()
		var mark := Color(act, ha)
		_keycaps(cx, y, [LOCK_ROW[0], LOCK_ROW[1] + [mark], LOCK_ROW[2] + [mark], _updown(LOCK_ROW, ship, mark), LOCK_ROW[4] + [mark]], Color(1, 1, 1, ha), false, _wide(FLY_ROW, ship))
	else:
		_hold_said = []   # the next lock says it again
		# ONE reticle (G 2026-12-09): the nose ring, drawn by the split view, is
		# where the guns fire. Where the mouse steers is only a dot with a thin
		# line pulling the ring toward it.
		var np0 = _project(v, ship.global_position - ship.global_basis.z * 400.0)
		if not Clarity.sheet_no_aim:
			_draw_stick(np0 if np0 != null else rect.get_center())
		if controller.acro:
			_keycaps(cx, y - 34.0, [["U", "FREE ROLL on: back to level flight"], [controller._strafe_keys(), "roll"]], Clarity.ACT)
		sits_drawn = []
		if controller.sits.order.is_empty():
			_draw_travel_keys(ship, tcx, y - 42.0 - (34.0 if controller.acro else 0.0), v)   # air above the volley line
		else:
			_draw_sits(ship, tcx, y - 59.0, controller.sits.order)
		# A key held since the target died waits to be let go: say it at that key.
		var row := FLY_ROW.duplicate()
		row[1] = [row[1][0], speed_words(ship)]
		if drift_words(ship, row[3][1]) != row[3][1]:
			row[3] = _updown(FLY_ROW, ship, Color.WHITE)
		var like := _wide(LOCK_ROW, ship)
		var waits := false
		for slot in [[2, ["move_left", "move_right"]], [3, ["move_down", "move_up"]], [-1, ["Z", "X"]]]:
			var w: String = controller.waiting_keys(slot[1])
			if w == "":
				continue
			waits = true
			var it := [FLY_ROW[slot[0]][0] if slot[0] >= 0 else "Z X", "let go of %s to steer" % w, Clarity.TARGET, true]
			if slot[0] >= 0:
				row[slot[0]] = it
			else:
				row.append(it)
				like.append(it)
		# The row grows to the right only: nothing before that key moves, and its
		# left end stays clear of the ship bar.
		if waits:
			var usual: Array = _row_parts(FLY_ROW, 14)[0]
			var now: Array = _row_parts(row, 14)[0]
			var held_to: Array = _row_parts(like, 14)[0]
			for k in now.size():
				var old := 0.0
				if k < usual.size():
					old = usual[k][0] + maxf(usual[k][1], held_to[k][1]) + 28.0
				cx += (now[k][0] + maxf(now[k][1], held_to[k][1]) + 28.0 - old) / 2.0
		if not RefitYard.in_yard(ship):   # speed and turn do nothing there, and nobody said so (vision, 29 Dec)
			_keycaps(cx, y, row, Color(1, 1, 1, 0.8 if waits else 0.8 * Clarity.hint_alpha()), false, like)


## The command deck of a base: it flies nowhere and turns nowhere. What the seat does is
## choose whom all its guns fire at, and that is what its keys say.
var command_said := ""   # guard: the line over the keys

func _draw_command(ship: Node, cx: float, y: float, v: Array) -> void:
	Clarity.travel_row_at = Time.get_ticks_msec() / 1000.0
	Clarity.travel_row_frame = Engine.get_process_frames()
	var sr = _ship_rect(ship, v) if not v.is_empty() else null
	Clarity.own_ship_rect = sr if sr != null else Rect2()
	var locked: bool = controller.pilot_locked()
	command_said = ""
	if locked:
		var t = arena.ships.get(ship.target_id)
		var part: int = ship.target_module
		var near: float = Defs.WEAPONS.laser_base.range
		command_said = "ALL GUNS ON IT"
		if t != null and BotBrain.dist_to(ship, t) > near:   # its big roof guns reach further, at big ships only, and find no part there
			var big: bool = BattleStations.has(ship) and not BattleStations.no_part(ship, t) and t.global_position.distance_to(ship.global_position) <= BattleStations.reach()
			command_said = ("BIG GUNS ON IT, the others within %s" if big else "ALL GUNS ON IT once it is within %s") % Clarity.metres(near)
		elif t != null and part >= 0 and part < t.types.size() and not t.part_gone(part):
			command_said = "ALL GUNS ON ITS %s" % Clarity.part_name(t.types[part]).to_upper()
		_keycaps(cx, y - 38.0, [["", command_said]], Color.WHITE, true)
	var row: Array = KeyWords.COMMAND_LOCK if locked else KeyWords.COMMAND
	if locked and BattleStations.no_part(ship, arena.ships.get(ship.target_id)):
		row = [row[0]] + row.slice(2)
	cx = maxf(cx, _left_end() + 22.0 + float(_row_parts(row, 14)[1]) / 2.0)
	_keycaps(cx, y, row, Color(1, 1, 1, 0.8 * Clarity.hint_alpha()))


## Preferred spot around the target: a small pin where you will hold, and
## while N is held the ring and arc of the spot sphere, the enemy's nose and
## the spot in words.
func _draw_spot(ship: Node, v: Array) -> void:
	var t = arena.ships.get(ship.target_id)
	var sp: Vector3 = controller.spot
	if t == null or sp.z <= 0.0:
		return
	var act := Clarity.ACT
	var pin = _project(v, CombatShip.spot_point(t, sp))
	var edit: bool = controller.spot_edit
	if edit:
		var ring := PackedVector2Array()
		var arc := PackedVector2Array()
		for k in 49:
			var a := TAU * k / 48.0
			var p = _project(v, CombatShip.spot_point(t, Vector3(a, 0.0, sp.z)))
			if p == null:
				if ring.size() > 1:
					_poly(ring, Color(act, 0.45))
				ring = PackedVector2Array()
			else:
				ring.append(p)
			var q = _project(v, CombatShip.spot_point(t, Vector3(sp.x, -1.4 + 2.8 * k / 48.0, sp.z)))
			if q != null:
				arc.append(q)
		_poly(ring, Color(act, 0.45))
		_poly(arc, Color(act, 0.25))
		# Its nose: where "ahead of it" is.
		var tp = _project(v, t.global_position)
		var fp = _project(v, CombatShip.spot_point(t, Vector3(0.0, 0.0, sp.z)))
		if tp != null and fp != null:
			draw_line(tp, fp, Color(1, 1, 1, 0.35), 1.5)
			_text(fp + Vector2(0, -8), "ITS NOSE", 12, Color(1, 1, 1, 0.7))
		if tp != null and pin != null:
			draw_line(tp, pin, Color(act, 0.8), 2.0)
	if pin != null:
		# A pin, not a ring: the pilot has exactly one circle (the nose).
		var s := 9.0 if edit else 6.0
		var tri := PackedVector2Array([pin + Vector2(-s, -s * 1.6), pin + Vector2(s, -s * 1.6), pin])
		draw_colored_polygon(tri, Color.BLACK)
		tri = PackedVector2Array([pin + Vector2(-s + 2.0, -s * 1.6 + 1.5), pin + Vector2(s - 2.0, -s * 1.6 + 1.5), pin + Vector2(0, -2.0)])
		draw_colored_polygon(tri, Color(act, 1.0 if edit else 0.75))
		if edit:
			_text(pin + Vector2(0, -s * 1.6 - 8.0), controller.spot_name(), 16, act)


func _poly(pts: PackedVector2Array, col: Color) -> void:
	if pts.size() > 1:
		draw_polyline(pts, Color(0, 0, 0, col.a * 0.8), 4.0)
		draw_polyline(pts, col, 2.0)


## A row of key caps with labels, centred on cx: [key, label] pairs.
## The pilot's bottom key row: words shared with the F1 help.
const FLY_ROW := KeyWords.FLY
const LOCK_ROW := KeyWords.LOCK


## Q E where no thruster pushes that way: the ship only drifts there (0.6 m/s
## each second), so the key is grey and says so (vision, 24 Dec).
const DRIFTS := "drifts"
const IN_YARD := "leaves the yard: the rest is built when you come back"
const GREY := Color("8a94a8")

static func drift_words(ship: Node, words: String) -> String:
	var by: Dictionary = ship.thrust_by_dir()
	var up: bool = float(by.get(Vector3i(0, 1, 0), 0.0)) > 0.0
	var down: bool = float(by.get(Vector3i(0, -1, 0), 0.0)) > 0.0
	var two := words.split(" / ")
	if up == down:
		return words if up else DRIFTS
	return "%s / %s" % [two[0] if up else DRIFTS, two[1] if down else DRIFTS]


## W S at the key itself: in empty space nothing else shows whether the ship
## moves at all (a newcomer held W for five seconds and saw no change, 29 Dec).
static func speed_words(ship: Node) -> String:
	var along: float = ship.velocity.dot(-ship.global_basis.z)
	var all: float = ship.velocity.length()
	if all >= 1000.0:
		return "speed %d km/s" % roundi(all / 1000.0) if all >= 9950.0 else "speed %.1f km/s" % (all / 1000.0)
	return ("back %d m/s" if along < -0.5 and -along > all * 0.7 else "speed %d m/s") % roundi(all)


func _updown(row: Array, ship: Node, col: Color) -> Array:
	var w := drift_words(ship, row[3][1])
	return ["Q E", w, Color(GREY, col.a) if w == DRIFTS else col]


## The other wording of the row, as wide as Q E can get on this ship.
func _wide(row: Array, ship: Node) -> Array:
	var out := row.duplicate()
	out[3] = _updown(row, ship, Color.WHITE)
	return out


## A ship with a mining laser has one key more, the last (QA round 19): like
## every other key it says what a press does ("mining laser on" stood there while it
## was on, and read as an offer: critic, 29 Dec).
const MINER_ON := ["N", "switch mining on"]
const MINER_WIDE := ["N", "switch mining off"]
## On, and nobody reaches it: the pilot runs only lasers near the cockpit, the
## others need somebody in a control room. The screen said nothing (QA, 28 Dec). Short:
## with longer words the row ran off a screen 1280 wide (29 Dec).
const MINER_ALONE := ["N", "no one can mine"]
var _miner_alone := false


func _miner_wide() -> Array:
	return MINER_ALONE if _miner_alone else MINER_WIDE


var miner_said := []     # guard: the key and its words
var miner_end := 0.0     # guard: where its plate ends
var _miner := []          # [on, hold full], empty without a mining laser
var _full := false        # nothing more goes in, whatever collects (every ship: vision, 24 Dec)
const FULL_SAID := 3.0    # s it also stands at the centre when the hold fills (vision)
const FULL_AGAIN := 30.0  # not again sooner: a square may come free and fill at once
var _full_at := -100.0
var full_centre := Rect2()


func _miner_of(ship: Node) -> Array:
	var econ = arena.get("economy") if arena else null
	if econ == null or econ.view == null:
		return []
	var e: Array = econ.view.snap.get("ships", {}).get(ship.ship_id, [])
	if e.size() < 15 or not range(ship.types.size()).any(func(i): return Defs.family(ship.types[i]) == "mining" and ship.hp[i] > 0.0):
		return []
	return [not e[7], e.size() > 14 and bool(e[14])]


func _hold_full(ship: Node) -> bool:
	var econ = arena.get("economy") if arena else null
	var e: Array = econ.view.snap.get("ships", {}).get(ship.ship_id, []) if econ != null and econ.view != null else []
	return e.size() > 14 and bool(e[14])


func _draw_miner(cx: float, y: float) -> void:
	# The hints fade once learned; a laser switched off or a full hold is a
	# state, so it stays.
	var a := 0.8 if _miner[1] or not _miner[0] or _miner_alone else 0.8 * Clarity.hint_alpha()
	miner_said = MINER_ALONE if _miner_alone else MINER_WIDE if _miner[0] else MINER_ON
	miner_end = cx + float(_row_parts([_miner_wide()], 14)[1]) / 2.0 - 12.0
	_keycaps(cx, y, [miner_said], Color(1, 1, 1, a), false, [_miner_wide()])


## Once large as it fills, in the words of the cargo row; never in a fight.
const FULL_WORDS := CrewLine.HOLD_FULL

func _say_full(was: bool, view: Rect2) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if not was and _full and now - _full_at > FULL_AGAIN:
		_full_at = now
	full_centre = Rect2()
	if now - _full_at > FULL_SAID or not _full or Clarity.fight_now or Clarity.dialog_open():
		return
	var w := 52.0 + _font.get_string_size(FULL_WORDS, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x + 16.0
	var r := Rect2(view.get_center().x - w / 2.0, controller.INCOMING_Y, w, 42.0)
	if Clarity.notice_now().grow(4.0).intersects(r):   # both plates have a frame: a gap between them
		r.position.y = Clarity.notice_now().end.y + 5.0
	for i in 4:   # what attacks you keeps the place
		if not Clarity.under_hud(r):
			break
		r.position.y += 44.0
	# The amber plate with the triangle: something you can put right (vision, 29 Dec).
	draw_rect(r, Color(0.42, 0.23, 0.0, 0.94))
	draw_rect(r, Clarity.AMBER, false, 2.0)
	var m := r.position + Vector2(27.0, 22.0)
	draw_colored_polygon(PackedVector2Array([m + Vector2(0, -11), m + Vector2(12, 9), m + Vector2(-12, 9)]), Clarity.AMBER)
	draw_line(m + Vector2(0, -4), m + Vector2(0, 3), Color.BLACK, 3.0)
	draw_circle(m + Vector2(0, 6.2), 1.7, Color.BLACK)
	draw_string(_font, r.position + Vector2(52.0, 30.0), FULL_WORDS, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color.WHITE)
	Clarity.add_mark(r)
	full_centre = r


## Width of the fly row with every key it has now.
func _fly_w() -> float:
	var total := 0.0
	var a: Array = _row_parts(FLY_ROW, 14)[0]
	var b: Array = _row_parts(LOCK_ROW, 14)[0]
	for k in a.size():
		total += a[k][0] + 6.0 + maxf(a[k][1], b[k][1]) + 22.0
	return total if _miner.is_empty() else total + float(_row_parts([_miner_wide()], 14)[1])


## Centre for the bottom key row and its state line: the screen's centre,
## or right of it when the row would run under a left panel (vision 19 Dec:
## at 1280x720 the MOUSE cap was cut by the ship bar).
func _fly_cx(cx: float, y: float) -> float:
	var total := _fly_w()
	var left_end := 0.0
	for bk: Rect2 in Clarity.hud_blocks:
		if bk.position.x < 60.0 and bk.end.x < get_viewport_rect().size.x * 0.5 and bk.position.y < y + 8.0 and bk.end.y > y - 24.0:
			left_end = maxf(left_end, bk.end.x)
	return maxf(cx, left_end + 22.0 + total / 2.0)


var _tailed := false   # the row's last key hangs on at the right, the others stand as without it

## Half the width of that last key and its words.
func _tail(items: Array, fs: int, whole: int) -> float:
	return (float(_row_parts(items, fs)[1]) - float(_row_parts(items.slice(0, -1), fs)[1])) / 2.0 if _tailed and items.size() == whole else 0.0   # (the barest form has left it out)


func _keycaps(cx: float, y: float, items: Array, col: Color, big := false, like := []) -> void:
	if Clarity.dialog_open():
		return
	var ship = arena.ships.get(controller.my().get("ship", 0))
	if ship != null and ShipSystems.stunned(ship, str(controller.my().get("seat", ""))):
		col.a *= 0.3   # stunned: no key does anything for these seconds
	var fa := clampf(col.a / 0.8, 0.0, 1.0) if col.a < 0.8 else 1.0
	if fa <= 0.01:
		return   # learned: the hint row has faded out (F1 brings it back)
	var fs := 17 if big else 14
	var pt: Array = _row_parts(items, fs)
	var parts: Array = pt[0]
	var total: float = pt[1]
	if like.size() == items.size():
		# Slots shared with another wording of the same row: keys hold still.
		var lp2: Array = _row_parts(like, fs)[0]
		total = 0.0
		for k in parts.size():
			parts[k][1] = maxf(parts[k][1], lp2[k][1])
			total += parts[k][0] + 6.0 + parts[k][1] + 22.0
	var x := cx - total / 2.0
	# Every key row gets a dark backing, so it reads over a white-hot star
	# too (the travel row is also a size up: G found SHIFT/SPACE the most
	# confusing part of v0.15).
	# total ends with the 22 px gap after the last words: 10 px stay on both sides.
	var back := Rect2(x - 10.0, y - fs - 8.0, total - 2.0, fs + 18.0)
	if big and not _way_fixed:
		# Its real width now known: never over the seat line, another panel,
		# a target window or your own ship (vision r5; 1280x720 laptops).
		# Forms, in order: full words; a short form (no brackets); the short
		# form with long reasons wrapped onto two lines under their own key.
		# Keys never change order (SHIFT, then SPACE: vision edge r2).
		var short := []
		for it in items:
			var t: String = it[1]
			var b := t.find(" (")
			var n: Array = it.duplicate()
			n[1] = CLEAR_SHORT if t.ends_with(CLEAR_TAIL) else (t.left(b) if b > 0 else t)
			short.append(n)
		var wrapped := []
		for it in short:
			var n: Array = it.duplicate()
			n[1] = _wrap2(str(it[1]))
			wrapped.append(n)
		# Three keys at once (thrusters empty, a battery is ready, an enemy near) were too
		# wide for that: every reason on two lines (29 Dec, it stood over your ship and its bar).
		var tight := short.map(func(it: Array) -> Array:
			var n: Array = it.duplicate()
			n[1] = _wrap2(str(it[1]), ROW_TIGHT)
			return n)
		var forms := [items, short, wrapped, tight]
		# Last: only what a key does now, without the words on what does not work yet.
		var bare := wrapped.filter(func(it): return it[0] != "")
		if not bare.is_empty() and bare.size() < wrapped.size():
			forms.append(bare)
		var left_end := _left_end()
		var vw := get_viewport_rect().size.x
		var offs := [0.0, 30.0, 60.0, -30.0, -60.0]
		# One low place in every ship, under the weapon bar, never over what you fly
		# to: it stood across the rock, the Exchange and the gate (vision, 28 Dec).
		var guns: Control = controller._volley_bar
		_row_bar = Rect2()
		if ship != null and guns != null and guns.visible and not guns.strip:   # (a ship without guns, too)
			_row_bar = guns.get_global_rect()
			offs.push_front(_row_bar.position.y + guns.ROW_Y - back.position.y)
			if _row_last.size() == 3 and not is_equal_approx(float(_row_last[2]), _row_bar.position.y + guns.ROW_Y):
				_row_last = []
		var placed := false
		# Hold last frame's place (its centre and height) while any form
		# still fits there (vision: the row does not move when its words
		# change, nor hop above/below the ship as status lines come and go).
		var now_r := Time.get_ticks_msec() / 1000.0
		if now_r - _row_last_t > 1.0:
			_row_last = []   # not drawn lately (other seat, map): place afresh
		_row_last_t = now_r
		# A long row gives way to the side; once it is short again for a moment it
		# comes back to the middle (a lone HOLD SHIFT stood 140 px off, 29 Dec).
		if items.size() >= _row_keys:
			_row_keys = items.size()
			_row_short_t = now_r
		elif now_r - _row_short_t > ROW_BACK:
			_row_keys = items.size()
			_row_last = []
		if _row_last.size() == 3:
			var lcx: float = float(_row_last[1])
			for fi in 4:   # (never held in the barest form: the words come back as soon as they fit)
				var lp: Array = _row_parts(forms[fi], fs)
				var lsx: float = lcx + _tail(forms[fi], fs, forms[0].size()) - float(lp[1]) / 2.0
				var lr := Rect2(lsx - 10.0, float(_row_last[2]), float(lp[1]) - 2.0, back.size.y)
				if lsx >= 8.0 and lsx + float(lp[1]) <= vw - 8.0 and _row_free(lr):
					y += lr.position.y - back.position.y
					items = forms[fi]
					parts = lp[0]
					total = lp[1]
					x = lsx
					back = lr
					placed = true
					break
		# There every form is tried before the row goes anywhere else.
		var tries := []
		for fi in forms.size():
			if _row_bar.has_area():
				tries.insert(fi, [fi, [offs[0]]])
			tries.append([fi, offs])
		for tr: Array in tries:
			if placed:
				break
			var fi: int = tr[0]
			var fp: Array = _row_parts(forms[fi], fs)
			var ftotal: float = fp[1]
			var tail := _tail(forms[fi], fs, forms[0].size())
			var xs := [cx + tail - ftotal / 2.0, cx - ftotal / 2.0, maxf(left_end + 22.0, cx - ftotal / 2.0)]
			for c: Rect2 in Clarity.card_windows:
				xs.append(c.position.x - 10.0 - ftotal)
			for off: float in tr[1]:
				for sx in xs:
					if sx < 8.0 or sx + ftotal > vw - 8.0:
						continue
					var r := Rect2(sx - 10.0, back.position.y + off, ftotal - 2.0, back.size.y)
					if _row_free(r) and (off >= -60.0 or not Clarity.under_marks(r)):
						_row_last = [fi, sx + ftotal / 2.0 - tail, r.position.y]
						items = forms[fi]
						parts = fp[0]
						total = ftotal
						x = sx
						y += off
						back = r
						placed = true
						break
				if placed:
					break
		if not placed:
			# No free place at all: still never cut by the ship bar (QA r11:
			# "HOLD SHIFT" lost its left end). The narrowest form, pushed
			# clear of the left panels.
			var np: Array = _row_parts(tight, fs)
			var ntotal: float = np[1]
			var nsx: float = clampf(cx - ntotal / 2.0, minf(left_end + 22.0, vw - 8.0 - ntotal), maxf(left_end + 22.0, vw - 8.0 - ntotal))
			items = tight
			parts = np[0]
			total = ntotal
			x = nsx
			back = Rect2(nsx - 10.0, back.position.y, ntotal - 2.0, back.size.y)
		Clarity.travel_row_rect = back
	draw_rect(back, Color(0.0, 0.0, 0.0, (0.8 if big else 0.62) * fa))   # big: hides label leaders behind it
	# Every key row is a HUD block: the bar's pointing plate and world labels
	# keep off it (QA r13 stills: the plate lay on "MOUSE move to turn").
	# Every key row is HUD: world labels keep off it (vision 19 Dec: a nebula
	# label lay over the bottom key row).
	Clarity.add_block(back)
	if big:
		_row_back = back
	else:
		small_rows.append(back)
	for k in items.size():
		var kw: float = parts[k][0]
		var r := Rect2(x, y - fs - 3.0, kw, fs + 10.0)
		if kw > 0.0:   # an empty key = a plain status word, no cap
			draw_rect(r, Color(0.05, 0.07, 0.12, 0.85 * fa))
			var kc: Color = items[k][2] if items[k].size() > 2 else col
			draw_rect(r, Color(kc, 0.9 * fa), false, 3.5 if items[k].size() > 3 else 1.5)   # heavy frame: this key waits for you
			if big and items[k][0] == bright_key:   # the look of a gun that is ready
				draw_rect(r, READY_KEY)
			draw_line(r.position + Vector2(2, r.size.y + 1), r.end + Vector2(-2, 1), Color(kc, 0.5 * fa), 2.0)
		Clarity.key_string(self, _font, Vector2(x + (kw - _font.get_string_size(items[k][0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x) / 2.0, y), items[k][0], fs - 1, Color.BLACK if big and kw > 0.0 and items[k][0] == bright_key else items[k][2] if items[k].size() > 2 else col)
		if str(items[k][1]).find("\n") >= 0:   # wrapped: two smaller lines beside the key
			var ls: PackedStringArray = str(items[k][1]).split("\n")
			var wc: Color = Color(items[k][2], 0.85 * fa) if items[k].size() > 2 else Color(1, 1, 1, 0.85 * fa)
			_text(Vector2(x + kw + 6.0, y - 9.0), ls[0], fs - 3, wc, false)
			_text(Vector2(x + kw + 6.0, y + 7.0), ls[1], fs - 3, wc, false)
		elif items[k].size() > 2:   # a greyed key (does nothing now): its words grey too
			_text(Vector2(x + kw + 6.0, y), items[k][1], fs, Color(items[k][2], 0.85 * fa), false)
		elif fa >= 0.99:
			_text(Vector2(x + kw + 6.0, y), items[k][1], fs, Color(1, 1, 1, 0.85), false)
		else:
			draw_string(_font, Vector2(x + kw + 6.0, y), items[k][1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.85 * fa))
		# After the words, never in their if-chain: its else painted every
		# row's words a second time, wrapped and greyed ones too (QA r44).
		if big and _plates.has(items[k][0]):
			_draw_plate(items[k][0], x + kw + 6.0 + float(parts[k][1]) - _plate_w(items[k][0], fs), y, fs)
		x += kw + 6.0 + parts[k][1] + 22.0


## Widths of a key row: [[cap w, words w] per key, total w]. Wrapped words
## ("a\nb") are two smaller lines: the wider line counts.
func _row_parts(items: Array, fs: int) -> Array:
	var parts := []
	var total := 0.0
	for it in items:
		var kw: float = 0.0 if it[0] == "" else maxf(26.0, _font.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x + 14.0)
		var lw := 0.0
		for ln in str(it[1]).split("\n"):
			lw = maxf(lw, _font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 3 if str(it[1]).find("\n") >= 0 else fs).x)
		lw += _plate_w(it[0], fs)
		parts.append([kw, lw])
		total += kw + 6.0 + lw + 22.0
	return [parts, total]


const ROW_BACK := 2.0
var _row_keys := 0
var _row_short_t := 0.0


## What a key does to somebody outside stands on a filled plate joined to its
## words, never in the key's own voice (vision, 23 Dec): key -> [words, danger].
var _plates := {}
var plates_drawn := {}   # guard: words -> rect
const PLATE_AMBER := Color("ff9a1f")
const PLATE_PALE := Color("fffbe8")


func _plate_w(key: String, fs: int) -> float:
	return 0.0 if not _plates.has(key) else 10.0 + 26.0 + _font.get_string_size(_plates[key][0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 8.0


## Joined to the words by a bar, a triangle (danger) or a helmet before it.
func _draw_plate(key: String, x: float, y: float, fs: int) -> void:
	var danger: bool = _plates[key][1]
	var col := PLATE_AMBER if danger else PLATE_PALE
	var r := Rect2(x + 10.0, y - fs - 4.0, _plate_w(key, fs) - 10.0, fs + 12.0)
	draw_rect(Rect2(x + 3.0, r.get_center().y - 2.0, 8.0, 4.0), col)
	draw_rect(r, col)
	var m := Vector2(r.position.x + 14.0, r.get_center().y)
	if danger:
		draw_colored_polygon(PackedVector2Array([m + Vector2(0, -9), m + Vector2(9, 7), m + Vector2(-9, 7)]), Color.BLACK)
		draw_line(m + Vector2(0, -3.5), m + Vector2(0, 2.0), col, 2.2)
		draw_circle(m + Vector2(0, 4.6), 1.3, col)
	else:
		Outside.helmet(self, m - Vector2(0, 3.5), 4.5, Color.BLACK, false)
	draw_string(_font, Vector2(r.position.x + 26.0, y), _plates[key][0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.BLACK)
	plates_drawn[_plates[key][0]] = r


## The greyed SHIFT reason on the travel row, short enough to stay on one
## line (QA r18: "no boost: not while / a jump charges" wrapped):
## vision's words "no boost while jump charges" / "... while cruising" / "... while docked".
const ROW_ONE_LINE := 30   # words shorter than this are never wrapped
const ROW_TIGHT := 16      # and where nothing else fits
static func no_boost_words(why: String) -> String:
	if why.begins_with("not while "):
		return "no boost while " + why.substr(10).trim_prefix("a ")
	return "no boost: " + why


## Long words split onto two lines at the space nearest the middle,
## preferring a clause break (", " or ": ").
func _wrap2(t: String, one_line := ROW_ONE_LINE) -> String:
	if t.length() < one_line:
		return t
	var mid := t.length() / 2
	var best := -1
	for sep in [", ", ": "]:
		var i := t.find(sep)
		while i >= 0:
			if absi(i - mid) < t.length() / 4 and (best < 0 or absi(i - mid) < absi(best - mid)):
				best = i + sep.length() - 1
			i = t.find(sep, i + 1)
	if best < 0:
		var i := t.find(" ")
		while i >= 0:
			if best < 0 or absi(i - mid) < absi(best - mid):
				best = i
			i = t.find(" ", i + 1)
	if best < 0:
		return t
	return t.left(best).strip_edges() + "\n" + t.substr(best + 1).strip_edges()


## Screen box of shield arc a (a cap of radius reach round its generator,
## half-angle either side of its facing), or null when off screen.
func _arc_rect(ship: Node, a: int, v: Array):
	if a < 0 or a >= ship.shield_mods.size():
		return null
	var r: float = ship.shield_reach(a)
	var half := deg_to_rad(ship.shield_half(a))
	var c: Vector3 = ship.global_transform * ship.cell_pos(ship.shield_mods[a])
	var dir: Vector3 = (ship.global_basis * ship.arc_dir(a)).normalized()
	var u := dir.cross(Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT).normalized()
	var w := dir.cross(u)
	var pts := [c + dir * r]
	for k in 8:
		var ang := TAU * k / 8.0
		pts.append(c + (dir * cos(half) + (u * cos(ang) + w * sin(ang)) * sin(half)) * r)
	var out = null
	for q in pts:
		var p = _project(v, q)
		if p == null:
			continue
		out = Rect2(p, Vector2.ZERO) if out == null else (out as Rect2).expand(p)
	return out


static var shot_dust_stop := "--shot-dust-stop" in OS.get_cmdline_user_args()   # dev still: the row as at a dust stop
## The SHIFT row's dust words ("" when no dust matters): inside dust a
## cruise will not start (QA R17, vision); at a dust edge the cruise dropped
## out, and the reason sits on the SHIFT key's own row where the pilot looks
## (clarity, R17 fix: it read "cruise off, slowing down"). Guards call it.
## The dust stop while the CLEAR WAY arrow is up, and the row's short form
## (HUD: narrow rows; under ROW_ONE_LINE so it never wraps).
const CLEAR_LONG := "cruise stopped: dust ahead, follow CLEAR WAY"
const CLEAR_TAIL := ", follow CLEAR WAY"
const CLEAR_SHORT := "stopped: follow CLEAR WAY"
static func dust_words(ship: Node, inside: bool) -> String:
	if inside:
		return "no cruise in dust: grit hurts above %d m/s" % int(Phenomena.GRIT_SPEED)
	if (ShipSystems.is_dust_note(ship.jump_note) and ship.cruise_state != 2) or shot_dust_stop:
		if ClearWay.active:
			return CLEAR_LONG.replace("dust", ClearWay.kind)
		if ShipSystems.is_wind_note(ship.jump_note):
			return "no cruise in the strange wind: raise a shield" if ship.jump_note == ShipSystems.WIND_IN else "cruise stopped: strange wind ahead, no shield up"
		return "cruise stopped: dust ahead, grit hurts above %d m/s" % int(Phenomena.GRIT_SPEED)
	return ""


## Same test as systems._step_dust (inside), from synced positions.
func _in_dust(ship: Node) -> bool:
	var g = arena.get("galaxy")
	if g == null or not g.has_method("ship_system"):
		return false
	var sys: Dictionary = g.system(g.ship_system(ship))
	return Phenomena.grit_at(sys, ship.global_position - sys.offset, g.phenomena.clock() if g.get("phenomena") else 0.0)


## Same test as systems._step_edge, from synced positions (clients too).
func _edge_blocked(ship: Node) -> bool:
	var g = arena.get("galaxy")
	if g == null or not g.has_method("edge_state"):
		return false
	var e: Array = g.edge_state(ship)
	if float(e[0]) <= g.EDGE_STOP:
		return false
	var out: Vector3 = e[1]
	var nose: Vector3 = -ship.global_basis.z
	return nose.dot(out) > 0.0 or ship.velocity.dot(out) > 0.0 and nose.dot(out) > -0.2


var _row_last: Array = []   # [form 0 full / 1 short, x, top y] last placed
var _row_last_t := -10.0


var _row_bar := Rect2()   # the weapon bar of a ship with a saw


## Where the panels at the left edge end.
func _left_end() -> float:
	var out := 0.0
	for bk: Rect2 in Clarity.hud_blocks:
		if bk.position.x < 60.0:
			out = maxf(out, bk.end.x)
	return out


const WINDOW_GAP := 10.0   # px a key row keeps from the target's window (vision, 28 Dec: they touched)
func _row_free(r: Rect2) -> bool:
	if _row_bar.has_area() and is_equal_approx(r.position.y, _row_bar.position.y + controller._volley_bar.ROW_Y):
		return r.position.x > _left_end()   # its own free line in the weapon bar
	if Clarity.under_hud_row(r, _row_back):
		return false
	for c: Rect2 in Clarity.card_windows:
		if c.grow(WINDOW_GAP).intersects(r):
			return false
	var sr: Rect2 = Clarity.own_ship_rect
	if sr.size.x <= 0.0:
		return true
	# The projected box is the cells' bounds (corners are often empty, so
	# its sides are trimmed), with a few pixels' gap below (vision).
	return not sr.grow_individual(-sr.size.x * 0.1, -sr.size.y * 0.1, -sr.size.x * 0.1, 4.0).intersects(r)

## A refusal cut to its first clause, never mid-word (vision: the lone-hole
## line ran "...pull: no jump can").
func _no_jump_words(why: String) -> String:
	var w: String = why.strip_edges().trim_suffix(".")
	# Held, no jump point helps: that is the reason, before any other (vision, 29 Dec).
	var mine: Node = arena.ships.get(controller.my().get("ship", 0))
	var held := JumpPlate.holder(mine, arena) if mine != null else []
	if not held.is_empty():
		return "a %s holds you" % held[0]
	if w == "No working jump drive":
		# One line on the row (vision 23 Dec).
		var me: Node = arena.ships.get(controller.my().get("ship", 0))
		# It stands and is switched off: that passes by itself, "broken" sent a hand to it.
		for i in me.types.size() if me else 0:
			if me.hp[i] > 0.0 and Defs.MODULES[me.types[i]].has("jump"):
				var by: String = MagField.CAUSE if ShipSystems.mag_dead(me, i) else ShipSystems.off_cause(me, i)
				return "drive hacked" if by == "HACK" else "drive off by " + by
		var has: bool = me != null and Array(me.types).any(func(t): return Defs.MODULES[t].has("jump"))
		return "drive broken" if has else "no drive aboard"
	if w.begins_with("Jump drive S moves "):
		return "ship too big for jump drive S"   # the tiles are the builder's business; whole, the row crossed the screen
	# "...pull: no jump can open here" says "no jump" twice on the row.
	var c := w.find(": ")
	if c > 0 and w.substr(c + 2).to_lower().begins_with("no jump"):
		w = w.left(c)
	if w.length() > 64:
		var cut := -1
		for sep in [" (", ", ", ": ", " through ", " to "]:
			var at := w.rfind(sep, 64)
			if at > 20:
				cut = maxi(cut, at)
		if cut > 0:
			w = w.left(cut)
		else:
			w = w.left(64)
			w = w.left(w.rfind(" ")) + "..."
	return w.left(1).to_lower() + w.substr(1)


## The stick: a ring with a bright dot that shows how hard the mouse pulls
## the ship and which way (G is colourblind: brightness and shape, not hue).
## It shrinks back to the middle as the pull eases off.
func _draw_stick(c: Vector2) -> void:
	var st: Vector2 = controller.stick
	if "--shot-stick" in OS.get_cmdline_user_args():
		st = Vector2(0.25, -0.95)   # dev still: pulled hard up
		c.y = 330.0
	# Round the reticle, not on it; faint at rest, bright while pulling.
	var r := 54.0
	Clarity.stick_ring = Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0)
	Clarity.stick_ring_frame = Engine.get_process_frames()
	var a := stick_ink(st.length(), _has_target())
	if a <= 0.0 and not controller.show_stick_trace:
		return
	var cut := stick_cut(c, r, st, func(p: Vector2) -> bool: return Clarity.under_hud(Rect2(global_position + p, Vector2.ZERO).grow(STICK_AIR)))
	for ink in [[Color(0, 0, 0, 0.6 * a), 5.0], [Color(1, 1, 1, a), 2.5]]:
		for run: PackedVector2Array in cut[0]:
			draw_polyline(run, ink[0], ink[1])
	if st.length() > 0.02 and cut[1] != Vector2.INF:
		var tip: Vector2 = cut[1]
		draw_line(c, tip, Color(0, 0, 0, 0.7), 6.0)
		draw_line(c, tip, Color(1, 1, 1, 0.95), 3.0)
		draw_circle(tip, 8.0, Color(0, 0, 0, 0.8))
		draw_circle(tip, 6.0, Color(1, 1, 1, 1.0))
	if controller.show_stick_trace:
		_draw_mouse_trace(c)


func _has_target() -> bool:
	var ship = arena.ships.get(controller.my().get("ship", 0))
	var t = arena.ships.get(ship.target_id) if ship != null else null
	return t != null and t.alive


## How strong the stick's ring is: with a lock it is there only while the mouse
## pulls, so one ring stands on the target, the one your bolts fall in (vision).
static func stick_ink(pull: float, locked: bool) -> float:
	return (0.0 if locked else 0.25) + 0.7 * clampf(pull * 2.0, 0.0, 1.0)


const STICK_AIR := 9.0   # px between the dot and the words it must not cover

## What of the stick may be drawn: the ring's runs, and where the dot stands.
## Words win (tutorial's find: the dot lay on the YOU plate): the ring breaks at
## a plate and the dot waits at its edge, so the direction still shows.
static func stick_cut(c: Vector2, r: float, st: Vector2, taken: Callable) -> Array:
	var runs: Array[PackedVector2Array] = []
	var run := PackedVector2Array()
	for k in 57:
		var p := c + Vector2.from_angle(TAU * k / 56.0) * r
		if not taken.call(p):
			run.append(p)
		if (taken.call(p) or k == 56) and not run.is_empty():
			if run.size() > 1:
				runs.append(run)
			run = PackedVector2Array()
	var tip := Vector2.INF
	for k in range(12, -1, -1):
		var p := c + st * r * (k / 12.0)
		if not taken.call(p):
			tip = p
			break
	return [runs, tip]


## Clips only: a ghost mouse (where the virtual mouse is) with a fading trail.
func _draw_mouse_trace(c: Vector2) -> void:
	var now: float = controller.stick_clock
	var tr: Array = controller.stick_trace
	while not tr.is_empty() and now - float(tr[0][0]) > 1.5:
		tr.pop_front()
	var k := 0.6   # px on screen per virtual px
	var prev = null
	for e in tr:
		var p: Vector2 = c + (e[1] as Vector2) * k
		if prev != null:
			draw_line(prev, p, Color(1, 1, 1, 0.25 + 0.6 * (1.0 - (now - float(e[0])) / 1.5)), 3.0)
		prev = p
	var m: Vector2 = c + controller._stick_px * k
	var arrow := PackedVector2Array([m, m + Vector2(0, 22), m + Vector2(6, 16), m + Vector2(11, 25), m + Vector2(14, 23), m + Vector2(9, 14), m + Vector2(17, 14)])
	draw_colored_polygon(arrow, Color(1, 1, 1, 0.95))
	draw_polyline(arrow + PackedVector2Array([m]), Color(0, 0, 0, 0.9), 1.5)


## Always on (G 2026-12-16 "confusing when space does what exactly"): what
## SHIFT and SPACE do right now, greyed with the reason when they can't.
var _jump_why := ""
var _jump_at := -10.0

## The SHIFT entry's words this frame (guards read it).
static var row_words := ""   # guard: all words of the row
static var shift_words := ""
const READY_KEY: Color = preload("res://scripts/clarity/volley_bar.gd").READY
static var space_words := ""
var bright_key := ""   # the key drawn bright this frame (FirstBreak), "" = none
var _shift_flash := -10.0
var _space_flash := -10.0
var _force_charge := "--shot-jump-charge" in OS.get_cmdline_user_args()
var _force_space := "--shot-space" in OS.get_cmdline_user_args()   # dev still: SPACE just pressed
var _row_back := Rect2()   # the travel row's own block last frame
var _ejump_why := ""


static var way_out_frame := -10   # guard, and the text line waits while it stands

## Locked on in a fight the travel row is away: hit lately, or when the first
## system broke (bright), its SPACE entry alone comes back in the row's form
## (vision, 24 Dec: every key stands in a cap). Never over your own ship, not for
## these seconds either (vision, 28 Dec): between its stern and the weapon bar a
## corvette leaves no room, so it has one place, under the bar.
func _way_out_stands(ship: Node) -> bool:
	var g = arena.get("galaxy")
	_way_bright = controller.first_break.key_bright(ship, arena, controller._plate_t)   # it asks for all that refuses the jump
	if ship.jump_charge > 0.0 or controller.lesson_blocks_ejump():
		return false
	return _way_bright or g != null and Defs.game_time() - float(ship.last_hit) < 10.0 and g.emergency_allowed(ship) == "" and ShipSystems.can_jump_size(ship) == ""


var _way_bright := false
var _way_fixed := false  # the row keeps the place it was given
var way_out_rect := Rect2()   # guard

## Cruising toward a gate, an Exchange or home: how far it is, and when to let
## go. The cruise bleeds off over about 1.25 s of its speed; a hand needs most of
## a second before that.
const LET_GO := 2.0   # s of flight
func cruise_words(ship: Node) -> String:
	var g = arena.get("galaxy")
	if g == null or not g.built:
		return "CRUISING"
	var ahead: Array = g.goal_ahead(ship)
	if ahead[0] == "":
		return "CRUISING"
	# Let go now and it ends well inside; from here on it is never too late. A goal
	# that doesn't slow the cruise (an enemy waits there) leaves only a moment.
	var free := "off" if "--no-goal-brake" in OS.get_cmdline_user_args() else ""
	for q: Array in g.goals_of(ship):
		if free == "" and q[1] == ahead[0] and absf(ship.global_position.distance_to(q[0]) - float(ahead[1])) < 1.0:
			free = ShipSystems.goal_free(ship, g, q, ship.velocity.normalized())
	var near: bool = float(ahead[1]) < maxf(ship.velocity.length() * (LET_GO if free != "" else ShipSystems.GOAL_COAST) + ahead[2] * 0.8, ahead[2])
	return ("LET GO: %s %s" if near else "CRUISING · %s %s") % [ahead[0], g.gate_far(g.far_on_mark(ahead[1]) if ahead[0] == "gate" else ahead[1])] \
		+ (" · enemy at the %s, no slowing" % ahead[0] if free == "foe" else "")


## Beside a gate the held key is the gate's own jump (controller.gate_takes).
func _way_out_words(ship: Node) -> String:
	if not controller.gate_takes(ship):
		return "emergency jump " + ShipSystems.emergency_words(ship, arena)
	var g = arena.get("galaxy")
	return "jump to %s (%d s)" % [g.system(g.nearest_jump(ship.global_position, g.ship_system(ship))[0]).name, int(ShipSystems.gate_secs(ship, arena))]


## The last 300 m to a dock of yours, its catch, and what it does (controls' homing).
var home_now := ""      # "near", "catch", "docked": what the row says, "" = nothing of it
var home_frame := -10   # when
func home_row(ship: Node) -> Array:
	var at: Array = controller.homing(ship)
	if at[0] == "":
		return []
	home_now = at[0]
	home_frame = Engine.get_process_frames()
	var econ: Node = arena.economy
	var b: Node = econ.docked_base(ship)
	for o in econ.team_bases(ship.team) if b == null else []:
		if absf(o.global_position.distance_to(ship.global_position) - float(at[1])) < 0.5:
			b = o
	var post: bool = b != null and b != arena.match_rules.home_base(int(ship.team))
	match str(at[0]):
		"near":
			return [["", "%s %d m · docks at %d m" % ["YOUR FIELD POST" if post else "YOUR OUTPOST", roundi(at[1]), roundi(EconDefs.DOCK_RANGE + (b.radius if b != null else 0.0))]]]
		"catch":
			return [["", "the dock is catching you"]]
	var out := [["", "DOCKED"]]
	if econ.view.hud._post.post() != null:
		out.append(["Y", "add to this post"])
	elif b != null and b.count_alive("yard") > 0:
		out.append(["Y", "shipyard"])
	var said: Array = CrewLine.words(arena, ship)   # what the dock does: the words the others aboard read
	var does := str(said[0]).trim_prefix("DOCKED").trim_prefix(" · ") if str(said[0]).begins_with("DOCKED") else ""
	if does != "" and does != "ready":
		out.append(["", does, Clarity.AMBER] if said[1] else ["", does])
	return out


## Whether the pilot's row says DOCKED now: the ship bar and the store plate then don't.
func says_docked() -> bool:
	return home_now == "docked" and Engine.get_process_frames() - home_frame <= 3


## The same, or that the dock still catches the ship: no DOCKED beside it (vision, 30 Dec).
func says_home() -> bool:
	return says_docked() or home_now == "catch" and Engine.get_process_frames() - home_frame <= 3


## Under fire and doing nothing (SitsStill): one LARGE order stands where SHIFT and SPACE
## stand, on the amber plate of an order, the same size and place for "lock on" and "leave".
var sits_drawn := []   # guard: key, words, rect
var sits_help := ""
func _draw_sits(ship: Node, cx: float, top: float, order: Array) -> void:
	var fs := 22
	var guns: Control = controller._volley_bar
	if guns != null and guns.visible and not guns.strip:
		top = guns.get_global_rect().position.y + guns.ROW_Y + 4.0   # clear of the tiles
	var kw := _font.get_string_size(str(order[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 3).x + 18.0
	var ww := _font.get_string_size(str(order[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var w := 46.0 + kw + 10.0 + ww + 16.0
	var r := Rect2(maxf(cx - w * 0.5, _left_end() + 12.0), top, w, 36.0)
	draw_rect(r, Color(0.33, 0.19, 0.02, 0.95))
	draw_rect(r, DangerSign.AMBER, false, 2.5)
	DangerSign.triangle(self, r.position + Vector2(24.0, 18.0), 12.0)
	var cap := Rect2(r.position + Vector2(46.0, 4.0), Vector2(kw, 28.0))
	draw_rect(cap, READY_KEY)   # the look of a key that waits for you
	Clarity.key_string(self, _font, cap.position + Vector2(9.0, 21.0), str(order[0]), fs - 3, Color.BLACK)
	_text(Vector2(cap.end.x + 10.0, r.position.y + 26.0), str(order[1]), fs, Color.WHITE, false)
	Clarity.add_block(r)
	_row_back = r
	Clarity.travel_row_rect = r
	Clarity.travel_row_at = Time.get_ticks_msec() / 1000.0
	Clarity.travel_row_frame = Engine.get_process_frames()
	row_words = str(order[1])
	sits_drawn = [order[0], order[1], r]
	sits_help = ""
	if order[2] == "leave" and str(order[0]).ends_with(Keybinds.label("jump").to_upper()) and ShipSystems.boost_blocked(ship, arena) == "" and (ship.can_boost() or ship.boosting):
		# One order, one help (vision, 29 Dec): smaller, white, under it.
		sits_help = "boost while it charges"
		var keys := [["HOLD " + Keybinds.label("cruise").to_upper(), sits_help]]
		_keycaps(cx, r.end.y + 21.0, keys, Color.WHITE)


func _draw_way_out(ship: Node, cx: float, y: float) -> void:
	way_out_frame = Engine.get_process_frames()
	if _way_bright:
		bright_key = "HOLD " + Keybinds.label("jump").to_upper()
	_way_fixed = true
	_keycaps(cx, y, [["HOLD " + Keybinds.label("jump").to_upper(), _way_out_words(ship)]], Color(1, 1, 1, 0.9), true)
	_way_fixed = false
	way_out_rect = _row_back
	Clarity.travel_row_rect = _row_back


## A fight or not, never both on one screen (vision, 28 Dec): cruise is refused
## with a foe in sight, too, and for some seconds after a fight.
const IN_FIGHT := " (no cruise in a fight)"
const ENEMY_NEAR := " (no cruise: enemy near)"
func _why_no_cruise(ship: Node) -> String:
	var g = arena.get("galaxy")
	if g == null:
		return ""
	if ShipSystems.in_fight(ship, arena, true):
		return IN_FIGHT
	return ENEMY_NEAR if g.in_fight(ship) else " (cruise is back in a moment)"


func _draw_travel_keys(ship: Node, cx: float, y: float, v: Array = []) -> void:
	Clarity.travel_row_at = Time.get_ticks_msec() / 1000.0
	Clarity.travel_row_frame = Engine.get_process_frames()
	# ONE row (vision 2026-12-16: the stacked SHIFT/SPACE rows hid the lower
	# half of your own ship): working keys white, greyed keys grey with the
	# reason, placed just UNDER your ship on screen and above the status
	# line / volley bar. Without a ship rect it rises above the HUD blocks.
	for i in 6:   # lowest slot: clear of the status line / volley bar
		if not Clarity.under_hud_row(Rect2(cx - 300.0, y - 30.0, 600.0, 46.0), _row_back):
			break
		y -= 30.0
	var sr = _ship_rect(ship, v) if not v.is_empty() else null
	# Holding sun heat: the heated shield arc is what the pilot watches
	# (vision sun-shield r2), so the row keeps off it like off the hull.
	if sr != null and Clarity.sun_heat_state(ship) > 0:
		var ar = _arc_rect(ship, int(ship.get("shield_heat_arc")), v)
		if ar != null:
			sr = (sr as Rect2).merge(ar)
	Clarity.own_ship_rect = sr if sr != null else Rect2()
	if sr != null:
		y = minf(y, maxf(sr.end.y + 8.0 + 17.0 + 8.0, sr.get_center().y))
	var white := Color(1, 1, 1, 0.9 * row_in)
	var grey := Color(0.6, 0.6, 0.6, 0.75)
	var shift := "HOLD " + Keybinds.label("cruise").to_upper()
	var space := Keybinds.label("jump").to_upper()
	# Vision: a key never does nothing silently. A key that works now goes
	# on the white row; one that does not is greyed with the reason, and
	# the SHIFT line lights for a moment when pressed anyway.
	var whites := []
	var greys := []
	var now := Time.get_ticks_msec() / 1000.0
	# Wording from weapons' ShipSystems.shift_line (clarity owns the final
	# text); the job itself is the synced, latched ship.shift_boost.
	if ship.forward_dry():
		# It crawled at 2 m/s for minutes under the word CRUISING (QA, 25 Dec).
		var none: bool = ship.get("reactor_store") != null and float(ship.reactor_store) < 1.0
		whites.append([shift, ("NO BOOST" if ship.shift_boost else "NO CRUISE") + ": THRUSTERS EMPTY" + (", a battery is being made" if none else ""), Clarity.AMBER])
		if not none:
			whites.append([Keybinds.label("man"), "stand up, bring a battery" + (" (%d ready)" % int(ship.reactor_store) if ship.get("reactor_store") != null else "")])
	elif ship.shift_boost:
		# In a fight (always in Skirmish / Test Lab): Shift boosts.
		var bwhy: String = ShipSystems.boost_blocked(ship, arena)
		if _force_charge:
			bwhy = "not while a jump charges"   # dev still (QA r18 row)
		if bwhy == "" and not ship.can_boost():
			bwhy = "no boost: " + ShipSystems.no_boost_why(ship)
		elif bwhy != "":
			bwhy = no_boost_words(bwhy)
		if bwhy == "":
			var why := _why_no_cruise(ship)
			# Who holds it down reads too why it does not cruise (29 Dec); in a fight that is plain.
			whites.append([shift, "BOOSTING" + (why if why == ENEMY_NEAR else "") if ship.boosting else "boost" + why])
		else:
			greys.append([shift, bwhy.substr(0, 52)])
	elif ship.cruise_state in [1, 2] and _why_no_cruise(ship) in [IN_FIGHT, ENEMY_NEAR]:
		# The same question the speed asks (galaxy.in_fight, 1500 m): CRUISING stood
		# there at 16 m/s with an enemy 950 m off (flown, 29 Dec).
		whites.append([shift, "NO CRUISE, enemy near: let go, then %s boosts" % Keybinds.label("cruise").to_upper(), Clarity.AMBER])
	elif dust_words(ship, _in_dust(ship)) != "":
		greys.append([shift, dust_words(ship, _in_dust(ship))])
	elif _edge_blocked(ship):
		# Past the system's edge, nose outward: cruise will not carry you
		# farther (galaxy-variety's edge rule); say so, greyed (vision).
		var g = arena.get("galaxy")
		var e: Array = g.edge_state(ship)
		if e.size() > 2 and e[2]:
			greys.append([shift, "no cruise: leaving the plane, turn back %s" % ("down" if (e[1] as Vector3).y > 0.0 else "up")])
		else:
			greys.append([shift, "no cruise: leaving %s, turn back to its %s" % [str(g.system(g.ship_system(ship)).get("name", "the system")).to_upper(), g.middle_word(g.ship_system(ship))]])
	else:
		# The cruise state lives here, not in the status line on the ship
		# (vision edge r2: said once, off the hull).
		var cw := "cruise (fast travel)"
		if ship.cruise_state == 3:
			cw = "cruise off, slowing down"   # (first: cruise can still read on while it bleeds off)
		elif RefitYard.in_yard(ship):
			cw = IN_YARD
		elif ship.cruise and ship.jump_note == ShipSystems.ROCK_NOTE:
			cw = ShipSystems.ROCK_NOTE
		elif core_slows(ship):
			cw = core_words(arena.match_rules.cruise_share(ship))
		elif ship.cruise:
			cw = cruise_words(ship)
		elif ship.cruise_state == 1:
			cw = "cruise starting, keep holding"
		whites.append([shift, cw, Clarity.AMBER] if cw == ShipSystems.ROCK_NOTE or cw.begins_with(CORE_SLOW) else [shift, cw])
	# Somebody on the hull: said, never blocked (vision, 23 Dec).
	var out_there := Outside.out_words(arena, ship)
	_plates.clear()
	plates_drawn.clear()
	if out_there != "":
		for w in whites:
			if w[0] == shift:
				w[1] = str(w[1]).get_slice(" (", 0)
				_plates[shift] = [out_there, false]
	shift_words = ""
	for e in whites + greys:
		if e[0] == shift:
			shift_words = str(e[1])
	# Coming home (vision, 29 Dec): the dock has the place of "cruise", said once for the pilot.
	var home := home_row(ship) if shift_words in ["cruise (fast travel)", "cruise off, slowing down"] else []
	if not home.is_empty():
		whites = whites.filter(func(e: Array) -> bool: return e[0] != shift)
		shift_words = ""
	if shift_words.begins_with("LET GO"):   # the cap no longer says HOLD, and it lights up
		bright_key = Keybinds.label("cruise").to_upper()
		for w in whites:
			if w[0] == shift:
				w[0] = bright_key
				if _plates.has(shift):
					_plates[bright_key] = _plates[shift]
	if Input.is_physical_key_pressed(Keybinds.key("cruise")):
		_shift_flash = now
	if Input.is_physical_key_pressed(Keybinds.key("jump")) or _force_space:
		_space_flash = now
	var mine_key := Keybinds.label("mine").to_upper()
	if ship.count_alive("mines") > 0:
		var no_mine: String = Mines.why_not(arena, ship)
		var laid := "%d of %d mines out" % [Mines.out_of(arena, ship).size(), Mines.MAX_OUT]
		if no_mine == "":   # a key cap means: it works now
			whites.append([mine_key, "lay a mine, " + laid.replace(" mines", "")])
		else:
			greys.append(["", "%s, %s" % [no_mine.to_lower(), laid]])
	var cloak := CloakWords.pilot(ship, arena)
	if not cloak.is_empty():
		if cloak[0]:
			whites.append([Keybinds.label("cloak").to_upper(), cloak[1]] + ([Color("ff8a3d")] if cloak[2] else []))
		else:
			greys.append(["", cloak[1]])
	var saw := Saws.words(ship, arena)
	if not saw.is_empty():
		var saw_key := "HOLD " + Keybinds.label("saw").to_upper()
		if saw[0]:
			whites.append([saw_key, saw[1]])
		else:
			greys.append(["", saw[1]])
	if arena.get("galaxy") == null:
		# Skirmish / Test Lab: SPACE hops the ship out of the fight.
		var size_why: String = ShipSystems.can_jump_size(ship)
		if ship.jump_charge > 0.0:
			whites.append([space, "cancel the jump"])
		elif size_why == "":
			whites.append([space, "emergency jump (%d km)" % int(Defs.JUMP_FAKE_DISTANCE / 1000.0)])   # one wording for one key (vision, 28 Dec)
		elif now - _space_flash < 4.0:
			# This ship cannot jump at all (no drive, or too big for it): no
			# line about a thing the player does not have (vision 19 Dec, a
			# first test flight); the reason shows when the key is pressed.
			greys.append([space, "no jump: " + _no_jump_words(size_why)])
	else:
		var jump_in := CrewLine.jump_secs(arena, ship)   # counted where the pilot looks (HUD, 24 Dec)
		if now - _jump_at > 0.5:
			_jump_at = now
			_jump_why = arena.jump_allowed(ship) if arena.has_method("jump_allowed") else ""
			var g = arena.get("galaxy")
			_ejump_why = g.emergency_allowed(ship) if g.has_method("emergency_allowed") else "no emergency jumps here"
			if _ejump_why == "":
				_ejump_why = ShipSystems.can_jump_size(ship)
		if ship.jump_charge > 0.0:
			whites.append([space, "cancel the jump" + (" · %d s" % jump_in if jump_in >= 0 else "")])
		elif _jump_why == "":
			# At a gate the normal jump is the only SPACE line (vision: never
			# two equal-looking choices); it names where it goes.
			var nj: Array = arena.galaxy.nearest_jump(ship.global_position, arena.galaxy.ship_system(ship))
			var dest: String = arena.galaxy.system(nj[0]).name if nj[0] >= 0 else "the next system"
			if nj[0] >= 0 and arena.galaxy.no_entry(nj[0]):
				# Works, but kills you: the key's own words say so, in the danger
				# colour (orange d55e00, text carries it too; never colour alone).
				whites.append([space, "jump to %s: LONE BLACK HOLE, certain death" % dest, Color("ff8a3d")])
			else:
				whites.append([space, "jump to %s" % dest])
			# First jump gate in a real match: say it once, big (vision).
			if not controller.in_lesson() and not FirstTime.seen("jump"):
				FirstTime.mark("jump")
				controller._show_notice("JUMP GATE: tap %s to jump to %s. It charges a few seconds; tap again to cancel" % [space, dest])
		else:
			var fighting: bool = ShipSystems.in_fight(ship, arena, true) or ship.shift_boost   # one row, one fight: SHIFT's words still said so (vision, 28 Dec)
			# Away from a jump point SPACE held = emergency jump; say why not
			# when that is refused too.
			if controller.lesson_blocks_ejump():
				# Flight School: no emergency jumps; SPACE only says what it is for.
				greys.append([space, "jump at a gate"])   # one short line (vision: status lines are one line)
			elif not fighting and now - _space_flash >= 4.0 and arena.economy and (ship.forward_dry() or arena.economy.docked_base(ship) != null or arena.crew_line.size() > 1 and arena.crew_line[1][0] == "shop"):
				pass   # at your own dock nobody flees, nor at an Exchange (vision, 24 Dec), and with dry thrusters one order stands; the key itself still answers
			elif not fighting and not Closing.about and now - _space_flash >= 4.0 and not Clarity.informed and not controller.in_lesson() and not controller._body_warn.harmed():
				pass   # calm flight: with TAB, with the key, in a fight, from the word CLOSING on, or where something hurts you (vision, 25 Dec)
			elif _ejump_why == "":
				# Names where it goes: the system whose gate the nose points at.
				var et: int = arena.galaxy.emergency_target(ship)
				var where: String = (" to %s" % arena.galaxy.system(et).name) if et >= 0 else ""
				whites.append(["HOLD " + space, "emergency jump%s %s" % [where, ShipSystems.emergency_words(ship, arena, fighting or Closing.about)]])
				if controller.first_break.key_bright(ship, arena, controller._plate_t):
					bright_key = whites[-1][0]   # the first system broke: from now on leaving is worth a thought
			else:
				# The lone-hole refusal is the real reason when it applies.
				var why: String = "every lane leads into a lone black hole" if _ejump_why.find("lone black hole") >= 0 else _jump_why
				# Away from a gate the key is always the held one, allowed or
				# not (vision 23 Dec: SPACE here, HOLD SPACE everywhere else).
				greys.append(["HOLD " + space, "no jump: " + _no_jump_words(why)])
	if Cloak.on(ship):   # what gives it away says so
		for w in whites:
			if w[0] == shift or str(w[0]).ends_with(space) and ship.jump_charge <= 0.0:
				w[1] = str(w[1]).get_slice(" (", 0) + ", ends the cloak"
	var behind := Outside.left_words(arena, ship)
	if behind != "":
		for w in whites:
			if str(w[0]).ends_with(space):   # also beside "cancel the jump": there is still time
				w[1] = str(w[1]).get_slice(" (", 0)
				_plates[w[0]] = [behind, true]
	space_words = ""
	for e in whites + greys:
		if str(e[0]).ends_with(space):
			space_words = str(e[1])
	var lit: bool = now - _shift_flash < 1.5 and not greys.is_empty() and greys[0][0] == shift
	# Holding SPACE toward the emergency jump: a filling bar under the row.
	var hf: float = controller.space_hold_frac()
	if hf > 0.0:
		var br := Rect2(cx - 90.0, y + 12.0, 180.0, 6.0)
		draw_rect(br.grow(1.5), Color(0, 0, 0, 0.8))
		draw_rect(Rect2(br.position, Vector2(br.size.x * hf, br.size.y)), Color("fffbe8"))
	var gcol := Color("fffbe8") if lit else Color(0.78, 0.78, 0.78, 0.9)
	gcol.a *= row_in
	# Fixed key order whatever works (vision edge r2): SHIFT first, then SPACE,
	# a mine rack's K, and the saw's last: it comes and goes, and must not push
	# SHIFT and SPACE aside in the second of the bite.
	var row := home
	var place := func(e: Array) -> int: return 0 if e[0] == shift else 3 if not saw.is_empty() and e[1] == saw[1] else 2 if e[0] in [mine_key, ""] else 1
	for at in 4:
		for wi in whites:
			if place.call(wi) == at:
				row.append(wi)
		for gi in greys:
			if place.call(gi) == at:
				row.append([gi[0], gi[1], gcol])
	row_words = ", ".join(row.map(func(e): return str(e[1])))
	if not row.is_empty():
		_tailed = row.size() > 1 and place.call(row[-1]) == 3
		_keycaps(cx, y, row, white, true)
		_tailed = false
	_plates.clear()   # the travel row's alone



## Your ship's box on screen (its cells' bounds projected), or null when it
## is behind the camera. The local bounds are cached per ship and part count.
func _ship_rect(ship: Node, v: Array):
	var box := ship_box(ship)
	if box.size == Vector3.ZERO:
		return null
	var r := Rect2()
	var first := true
	for k in 8:
		var p = _project(v, ship.global_transform * box.get_endpoint(k))
		if p == null:
			return null
		if first:
			r = Rect2(p, Vector2.ZERO)
			first = false
		else:
			r = r.expand(p)
	# The clone tank stands on a cockpit like a mast (vision, 29 Dec: CRUISE SLOWED lay across it).
	var tank = ship.get("_tank")
	if tank != null and is_instance_valid(tank) and tank.is_inside_tree():
		var wide := CloneTank.R * 1.3
		for x: float in [-wide, wide]:
			for z: float in [-wide, wide]:
				var p = _project(v, tank.global_transform * Vector3(x, CloneTank.TALL, z))
				if p != null:
					r = r.expand(p)
	# A saw's disc stands out ahead of its hull and is what the pilot must see:
	# keys and names go round it as round the ship (vision, 24 Dec).
	for i in Saws.arms(ship) if "saw" in ship.types else []:
		var mid: Vector3 = ship.global_transform * Saws.disc(ship, i)
		var cam: Camera3D = v[0]
		for d: Vector3 in [cam.global_basis.x, -cam.global_basis.x, cam.global_basis.y, -cam.global_basis.y]:
			var p = _project(v, mid + d * SawArt.R)
			if p != null:
				r = r.expand(p)
	return r


## The bounds of a ship's cells in its own axes (cached per part count);
## empty when it has none.
static func ship_box(ship: Node) -> AABB:
	var key: int = ship.cells.size()
	if key == 0:
		return AABB()
	if not ship.has_meta("hud_box") or int(ship.get_meta("hud_box_n", -1)) != key:
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for i in key:
			var c: Vector3 = ship.cell_pos(i)
			var h: Vector3 = Vector3(ship.sizes[i]) * ship.CELL * 0.5
			lo = lo.min(c - h)
			hi = hi.max(c + h)
		ship.set_meta("hud_box", AABB(lo, hi - lo))
		ship.set_meta("hud_box_n", key)
	return ship.get_meta("hud_box")
