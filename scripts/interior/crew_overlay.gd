extends Control
## In-world crew layer (v1, G 2026-12-09: "you should visually see things like
## how many energy cells are ready and when you have one and what needs one").
## Drawn over the 3D view while you walk aboard a ship, FTL/Cosmoteer style:
##
##  - every reactor / core: its rack of ready BATTERIES (one pip per battery,
##    the one being made fills up);
##  - every energy system: its battery as segments (one per shot), every gun
##    with a magazine: its rounds; damaged parts add a health bar;
##  - carrying a battery (or rounds): every system that takes it pulses, the
##    nearest one gets a bouncing arrow (edge arrow when off screen);
##  - empty-handed while something runs low: the reactor pulses "TAKE BATTERY";
##  - the action you are holding a key for (take, plug in, load, repair, put
##    out a fire, seal a breach) as a bar over your head.
## Kind is never colour alone: energy has a bolt, rounds a shell, health a
## cross; "wants" is a pulsing frame + arrow (vision Q15).

const Interior := preload("res://scripts/interior/interior.gd")

var arena: Node
var controller: Node
## Set by the controller every frame: {} or {"frac", "label", "kind"}.
var action: Dictionary = {}
## Set by the controller: what each key would act on here, as
## {"use": module, "fix": module, "man": module} (Keybinds actions) (missing = nothing).
var keys: Dictionary = {}

## PROVISIONAL knob (G has not answered Q15): "always" = every system shows
## its segment bar; "relevant" = only when low, damaged, or it wants what
## you carry.
const SHOW_BARS := "always"
## G answer 24: bars always visible "but don't make it obstructive". A bar
## that needs nothing from you (full enough, not damaged, not wanting what
## you carry) is drawn small and faint; it grows back the moment it matters.
const QUIET_SCALE := 0.62
const QUIET_ALPHA := 0.5
var _a := 1.0   # alpha multiplier for the bar being drawn

const RIGHT_COLUMN := 350.0   # px kept clear on the right (OUTSIDE inset)
const ENERGY := Color("8ccbff")
const AMMO := Color("e8d9a8")
const WANT := Color("f0e442")
const DIM := Color(0.06, 0.07, 0.09, 0.85)
const EDGE := Color(0, 0, 0, 0.9)

var _font: Font
var _t := 0.0


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


## Labels are queued and placed at the end of _draw, most important first,
## each nudged up past bars and earlier labels or dropped (QA r8: stacked
## labels over the avatar during a fire).
var _q: Array = []
var _placed: Array[Rect2] = []


func _draw() -> void:
	if arena == null or controller == null:
		return
	var me: Dictionary = controller.my()
	if me.get("walk", 0) == 0 or me.get("seat", "") != "":
		return
	var s = arena.ships.get(me.walk)
	var cam := get_viewport().get_camera_3d()
	if s == null or cam == null or s.interior == null or not s.interior.is_inside_tree():
		return
	_q.clear()
	_placed.clear()
	if s.team == me.get("team", -1):
		_systems(s, cam, me)
	_action_bar(s, cam)
	_danger(s, cam, me)
	_others(s, cam, me)
	if s.team != me.get("team", -1):
		_drones(s, cam)
	_hand_shots(s, cam, me)
	_flush()


## Boarding (vision r6, "who is shooting me"): every live drone that can see
## you (line of sight, in pistol range) gets a pulsing bracket and DRONE in
## its team's colour; off screen an arrow on the screen edge. A drone that
## just fired flashes brighter.
func _drones(s: Node, cam: Camera3D) -> void:
	if not "_machines" in s.interior:
		return
	var here: Vector3 = controller._walk_pos
	var vs := get_viewport_rect().size
	var col: Color = team_mark_col(s.team)
	var pulse := 0.5 + 0.5 * sin(_t * 7.0)
	var seen := false
	for m in s.interior._machines:
		if m == null:
			continue
		if not m.get("drone_live", false) or m.get("drone") == null:
			continue
		var at := Interior.tile_center(Interior.seat_tile(s, str(m.seat)))
		if at.distance_to(here) > Defs.PISTOL_RANGE * 1.2 or not Interior.line_of_sight(s, here, at):
			continue
		seen = true
		m["marked_f"] = Engine.get_process_frames()   # the 3D DRONE tag gives way to this mark
		var fired: bool = _t - float(_drone_fired.get(str(m.seat), -9.0)) < 0.6
		var wp: Vector3 = (m.drone as Node3D).global_position + Vector3(0, 0.3, 0)
		var behind := cam.is_position_behind(wp)
		var p := cam.unproject_position(wp)
		if not behind and Rect2(Vector2(40, 40), vs - Vector2(80, 80)).has_point(p):
			var rr := 42.0 + 6.0 * pulse + (8.0 if fired else 0.0)
			for k in 4:
				var a := PI / 4.0 + k * PI / 2.0
				var d := Vector2(cos(a), sin(a))
				var q := p + d * rr
				for w in [[8.0, Color(0, 0, 0, 0.9)], [4.0, Color.WHITE if fired else col]]:
					draw_line(q, q - d.rotated(PI / 4.0) * 18.0, w[1], w[0])
					draw_line(q, q - d.rotated(-PI / 4.0) * 18.0, w[1], w[0])
			_placed.append(Rect2(p - Vector2(rr, rr), Vector2(rr, rr) * 2.0))
			_label(p + Vector2(0, -rr - 8.0), "DRONE", 18, col, 7)
			continue
		var cen := vs / 2.0
		var dir := (p - cen) * (-1.0 if behind else 1.0)
		dir = Vector2.UP if dir.length() < 1.0 else dir.normalized()
		var tt := minf((vs.x / 2.0 - 60.0) / maxf(absf(dir.x), 0.001), (vs.y / 2.0 - 60.0) / maxf(absf(dir.y), 0.001))
		var e := cen + dir * tt
		var tip := e + dir * 20.0
		draw_colored_polygon(PackedVector2Array([tip, e + dir.rotated(2.5) * 17.0, e + dir.rotated(-2.5) * 17.0]), Color(0, 0, 0, 0.9))
		draw_colored_polygon(PackedVector2Array([tip - dir * 4.0, e + dir.rotated(2.5) * 12.0, e + dir.rotated(-2.5) * 12.0]), Color.WHITE if fired else col)
		_label(e - dir * 28.0 + Vector2(0, 6.0), "DRONE", 15, col, 7)
	# The one-time "DRONES ARE SHOOTING YOU" notice goes as soon as no drone
	# can see you (vision r6: it must not claim a shooter that is not there).
	if not seen and controller._notice and str(controller._notice.text).begins_with("DRONES ARE SHOOTING YOU"):
		controller._notice.modulate.a = 0.0


## Enemy colour for marks on a ship: its hull colour, or the glow where the
## hull colour is too dark to read (pirates), as the ENEMY SHIP card does.
static func team_mark_col(team: int) -> Color:
	var h := Clarity.hull(team)
	return Clarity.glow(team) if h.get_luminance() < 0.3 else h


## Hand shots at you or your crew from enemies (pistol, drones): a dashed
## line in the shooter's team colour from shooter to target for 0.6 s (G's
## shot rule: enemy shots dashed), so the shooter is found at a glance.
var _drone_fired: Dictionary = {}   # seat -> _t of its last shot


func note_hand_shot(ship_id: int, from_l: Vector3, to_l: Vector3, team: int) -> void:
	_shots.append([ship_id, from_l, to_l, team, _t])
	var s = arena.ships.get(ship_id) if arena else null
	if s != null and s.team == team and "_machines" in s.interior:
		var ft := Interior.tile_of(from_l - Vector3(0, 0.9, 0))   # drone shots start 0.9 m above the seat body
		for m in s.interior._machines:
			if m != null and m.get("drone") != null and Interior.seat_tile(s, str(m.seat)) == ft:
				_drone_fired[str(m.seat)] = _t


var _shots: Array = []


func _hand_shots(s: Node, cam: Camera3D, me: Dictionary) -> void:
	var keep: Array = []
	for sh in _shots:
		var age: float = _t - float(sh[4])
		if age > 0.6:
			continue
		keep.append(sh)
		if int(sh[0]) != s.ship_id or int(sh[3]) == int(me.get("team", -1)):
			continue
		var xf: Transform3D = s.interior.global_transform
		var a: Vector3 = xf * (sh[1] as Vector3)
		var b: Vector3 = xf * (sh[2] as Vector3)
		if cam.is_position_behind(a) or cam.is_position_behind(b):
			continue
		var pa := cam.unproject_position(a)
		var pb := cam.unproject_position(b)
		var f := 1.0 - age / 0.6
		var col: Color = team_mark_col(int(sh[3]))
		draw_dashed_line(pa, pb, Color(0, 0, 0, 0.8 * f), 7.0, 12.0)
		draw_dashed_line(pa, pb, Color(col, f), 3.5, 12.0)
	_shots = keep


## Screen point of part i's machine, `up` metres above its floor; null if behind.
func _anchor(s: Node, cam: Camera3D, i: int, up: float):
	var inside: Node3D = s.interior
	var cp: Vector3 = inside.to_local(s.global_transform * s.cell_pos(i))
	var fl: float = Interior.tile_center(s.cells[i]).y - Interior.BODY_Y
	var w: Vector3 = inside.global_transform * Vector3(cp.x, fl + up, cp.z)
	if cam.is_position_behind(w):
		return null
	return cam.unproject_position(w)


func _systems(s: Node, cam: Camera3D, me: Dictionary) -> void:
	var carrying: bool = me.get("carry", 0) > 0
	var holding: String = me.get("item", {}).get("kind", "")
	var here: Vector3 = controller._walk_pos
	var pulse := 0.55 + 0.45 * sin(_t * 6.0)
	var low_any := false
	var best := -1
	var best_d := INF
	var wants := {}
	# Destroyed pathways (G: corridors are targets): what can I still walk to?
	var reach := {}
	if not Interior.severed_tiles(s).is_empty():
		reach = Interior.reachable(s, Interior.tile_of(here))
	for i in s.types.size():
		var k := Supply.kind(s.types[i])
		if k == "" or i >= s.store_max.size() or s.store_max[i] <= 0.0:
			continue
		var want := false
		if k == "energy" and carrying:
			want = s.cell_sink_wants(i) if s.has_method("cell_sink_wants") else Supply.wants_battery(s, i)
		elif k == "ammo" and holding != "" and holding == Supply.ammo_kind(s.types[i]):
			want = s.ammo_room(i) > 0 if s.has_method("ammo_room") else false
		if k == "energy" and s.hp[i] > 0.0 and s.store[i] < s.store_max[i] * 0.5:
			low_any = true
		if want and not _can_reach(s, i, reach):
			want = false
		if want:
			wants[i] = true
			var d: float = Interior.tile_center(s.cells[i]).distance_to(here)
			if d < best_d:
				best_d = d
				best = i
	# Pod bays take a battery too (launch charge).
	if carrying:
		for i in s.types.size():
			if s.types[i] == "pod" and s.hp[i] > 0.0 and not s.pod_loaded:
				wants[i] = true
				var d: float = Interior.tile_center(s.cells[i]).distance_to(here)
				if d < best_d:
					best_d = d
					best = i
	for i in s.types.size():
		var t: String = s.types[i]
		var fam := Defs.family(t)
		var dmg: float = s.hp[i] / maxf(s.max_hp[i], 1.0)
		var k := Supply.kind(t)
		var is_src: bool = Defs.MODULES.get(t, {}).has("power_out")
		var has_store: bool = k != "" and i < s.store_max.size() and s.store_max[i] > 0.0
		var cut: bool = not reach.is_empty() and not _can_reach(s, i, reach) and (is_src or has_store or Defs.MODULES.get(t, {}).has("weapon") or t in Defs.BRAINS or fam == "control")
		if not is_src and not has_store and dmg >= 1.0 and not wants.has(i) and not cut:
			continue
		if Interior.is_structure(t):
			continue
		var p = _anchor(s, cam, i, 1.95)
		if p == null:
			continue
		var y: float = p.y
		if cut:
			# Behind a destroyed corridor: no battery or ammo reaches it on foot.
			_label(Vector2(p.x, y - 14.0), "CUT OFF", 14, Color("8ccbff"))
		if is_src:
			_rack(Vector2(p.x, y), s, i, (not carrying and low_any and holding == "" and not _hushed("job_battery")), pulse)
			y += 30.0
		var relevant: bool = wants.has(i) or dmg < 1.0 or (has_store and s.store[i] < s.store_max[i] * 0.5)
		if has_store and (SHOW_BARS == "always" or relevant):
			if relevant:
				_segments(Vector2(p.x, y), s, i, k, wants.has(i), pulse)
				y += 18.0
			else:
				var c := Vector2(p.x, y)
				draw_set_transform(c * (1.0 - QUIET_SCALE), 0.0, Vector2(QUIET_SCALE, QUIET_SCALE))
				_a = QUIET_ALPHA
				_segments(c, s, i, k, false, pulse)
				_a = 1.0
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				y += 12.0
		elif wants.has(i):
			_want_frame(Rect2(p.x - 22.0, y - 8.0, 44.0, 16.0), pulse)
			_bolt(Vector2(p.x, y), 7.0, WANT)
			y += 18.0
		if dmg < 1.0:
			_health(Vector2(p.x, y), dmg)
	if best >= 0:
		_arrow_to(s, cam, best, "PLUG IN HERE" if carrying else "LOAD HERE", pulse)
	elif not carrying and holding == "" and action.is_empty():
		_next_job(s, cam, low_any, pulse, reach)
	_key_brackets(s, cam)


## G's ninth belief: a first-timer on foot sees one useful thing to do from
## the screen alone. Empty-handed and idle: one arrow to the most useful
## job on board: a fire, a broken system, a battery run, a free station.
func _next_job(s: Node, cam: Camera3D, low_any: bool, pulse: float, reach: Dictionary) -> void:
	var here: Vector3 = controller._walk_pos
	var fix := Keybinds.label("fix")
	var layout: Dictionary = Interior.tiles(s)
	# The tutorial hushes jobs its card is not on yet (one instruction at a
	# time): tokens job_fire, job_broken, job_battery, job_seat.
	var quiet: Array = arena.tutorial.step().get("quiet", []) if arena.get("tutorial") != null else []
	var pick := -1
	var word := ""
	var best_d := INF
	# 1. Fires.
	for t: Vector3i in ({} if "job_fire" in quiet else s.fires):
		var col: Array = layout.get(t, [])
		var d := Interior.tile_center(t).distance_to(here)
		if not col.is_empty() and d < best_d and (reach.is_empty() or reach.has(t)):
			best_d = d
			pick = col[0]
			word = "FIRE: hold %s" % fix
	# 2. Broken systems you can fix now.
	if pick < 0 and not "job_broken" in quiet:
		for i in s.types.size():
			if s.hp[i] > 0.0 or Interior.is_structure(s.types[i]) or Defs.family(s.types[i]) == "hull" or not _can_reach(s, i, reach):
				continue
			if s.part_gone(i) and s.battle_left > 0.0:
				continue
			var d := Interior.tile_center(s.cells[i]).distance_to(here)
			if d < best_d:
				best_d = d
				pick = i
				word = "BROKEN: hold %s" % fix
	# 3. Systems running low: fetch a battery at the reactor.
	if pick < 0 and low_any and not "job_battery" in quiet:
		for i in s.types.size():
			if Defs.MODULES.get(s.types[i], {}).has("power_out") and s.hp[i] > 0.0 and _can_reach(s, i, reach):
				var d := Interior.tile_center(s.cells[i]).distance_to(here)
				if d < best_d:
					best_d = d
					pick = i
					word = Keybinds.fmt("TAKE A BATTERY: hold {use}")
	# 4. A free station.
	if pick < 0 and not "job_seat" in quiet:
		for i in s.types.size():
			var st: String = "helm" if s.types[i] in Defs.BRAINS else s.seat_of[i]
			if st == "" or s.hp[i] <= 0.0 or not st in s.seats() or arena.seat_taken(s.ship_id, st) or not _can_reach(s, i, reach):
				continue
			var d := Interior.tile_center(s.cells[i]).distance_to(here)
			if d < best_d:
				best_d = d
				pick = i
				word = ("FLY THE SHIP: %s" if st == "helm" else "FREE STATION: %s") % Keybinds.label("man")
	if pick >= 0:
		_arrow_to(s, cam, pick, word, pulse)


## A job the tutorial's current step keeps quiet (one instruction at a time).
func _hushed(token: String) -> bool:
	return arena.get("tutorial") != null and token in arena.tutorial.step().get("quiet", [])


func _can_reach(s: Node, i: int, reach: Dictionary) -> bool:
	if reach.is_empty():
		return true
	for c: Vector3i in s.cells_of(i):
		if reach.has(c):
			return true
		# Machines you work from the next tile (a nozzle cell is all machine).
		for d: Vector3i in Interior.NEIGHBOURS:
			if reach.has(c + d) and d.y == 0 and Interior.in_reach(s, Interior.tile_center(c + d), i):
				return true
	return false


## Brackets on the machine each key would act on, with its key cap (FTL's
## "what happens if I press it", without reading the HUD).
func _key_brackets(s: Node, cam: Camera3D) -> void:
	var done := {}
	for k in ["man", "use", "fix"]:
		var i: int = keys.get(k, -1)
		if i < 0 or i >= s.types.size():
			continue
		var p = _anchor(s, cam, i, 0.8)
		if p == null:
			continue
		var r := 46.0
		var inside: Node3D = s.interior
		var cp: Vector3 = inside.to_local(s.global_transform * s.cell_pos(i))
		var fl: float = Interior.tile_center(s.cells[i]).y - Interior.BODY_Y
		var edge := cam.unproject_position(inside.global_transform * Vector3(cp.x + Interior.TILE * 0.5 * maxf(1.0, float((s.sizes[i] as Vector3i).x)), fl + 0.8, cp.z))
		r = clampf(absf(edge.x - (p as Vector2).x) * 0.9, 30.0, 220.0)
		var col := Color(1, 1, 1, 0.85)
		if not done.has(i):
			for cx in [-1, 1]:
				for cy in [-1, 1]:
					var c: Vector2 = p + Vector2(cx * r, cy * r * 0.7)
					draw_line(c, c - Vector2(cx * 14.0, 0), Color.BLACK, 5.0)
					draw_line(c, c - Vector2(0, cy * 14.0), Color.BLACK, 5.0)
					draw_line(c, c - Vector2(cx * 14.0, 0), col, 2.5)
					draw_line(c, c - Vector2(0, cy * 14.0), col, 2.5)
			done[i] = 0
		# Key cap at the bracket's lower-left corner, stacked if keys share it.
		var cap: Vector2 = p + Vector2(-r - 4.0 + done[i] * 26.0, r * 0.7 + 6.0)
		done[i] = done[i] + 1
		var box := Rect2(cap, Vector2(22, 22))
		# Under the prompt panel the cap only clutters: the prompt names the key.
		if Clarity.under_hud(box):
			continue
		draw_rect(box, Color(0.05, 0.06, 0.08, 0.9))
		draw_rect(box, col, false, 2.0)
		_placed.append(box)
		_label(cap + Vector2(11, 16), Keybinds.label(k), 15, Color.WHITE, 9, true)


## The reactor's rack: one battery pip per ready battery; the next one fills.
func _rack(c: Vector2, s: Node, i: int, call_out: bool, pulse: float) -> void:
	var n := int(Supply.REACTOR_STORE)
	var have: float = s.reactor_store if s.hp[i] > 0.0 else 0.0
	var pw := 14.0
	var ph := 22.0
	var gap := 5.0
	var w := n * pw + (n - 1) * gap
	var x0 := c.x - w / 2.0
	var box := Rect2(x0 - 7.0, c.y - ph / 2.0 - 6.0, w + 14.0, ph + 12.0)
	draw_rect(box, DIM)
	draw_rect(box, Color(WANT, pulse) if call_out else EDGE, false, 3.0 if call_out else 1.5)
	for k in n:
		var r := Rect2(x0 + k * (pw + gap), c.y - ph / 2.0, pw, ph)
		draw_rect(Rect2(r.position.x + pw * 0.3, r.position.y - 3.0, pw * 0.4, 3.0), ENERGY.darkened(0.3))  # nub
		draw_rect(r, Color(0.12, 0.14, 0.17))
		var f := clampf(have - k, 0.0, 1.0)
		if f > 0.0:
			var fill := Rect2(r.position.x, r.end.y - ph * f, pw, ph * f)
			draw_rect(fill, ENERGY if f >= 1.0 else ENERGY.darkened(0.35))
		draw_rect(r, EDGE, false, 1.5)
	if s.hp[i] <= 0.0:
		_cross(Vector2(c.x, c.y), 12.0)
	if call_out:
		_label(Vector2(c.x, box.position.y - 6.0), Keybinds.fmt("TAKE A BATTERY: hold {use}"), 15, Color(WANT, 0.7 + 0.3 * pulse), 2)


## A system's battery (bolt) or magazine (shell): one segment per shot.
func _segments(c: Vector2, s: Node, i: int, k: String, want: bool, pulse: float) -> void:
	var mx: int = maxi(1, roundi(s.store_max[i]))
	var have: float = s.store[i]
	var sw := clampf(60.0 / mx, 4.0, 9.0)
	var gap := 2.0 if mx <= 12 else 1.0
	var w := mx * sw + (mx - 1) * gap
	var x0 := c.x - w / 2.0 + 8.0
	var col := ENERGY if k == "energy" else AMMO
	var box := Rect2(x0 - 18.0, c.y - 8.0, w + 22.0, 16.0)
	draw_rect(box, Color(DIM, DIM.a * _a))
	if want:
		_want_frame(box, pulse)
	col.a *= _a
	if k == "energy":
		_bolt(Vector2(x0 - 9.0, c.y), 6.0, col)
	else:
		_shell(Vector2(x0 - 9.0, c.y), col)
	var broken: bool = s.hp[i] <= 0.0
	for j in mx:
		var r := Rect2(x0 + j * (sw + gap), c.y - 5.0, sw, 10.0)
		var f := clampf(have - j, 0.0, 1.0)
		draw_rect(r, Color(0.16, 0.18, 0.22, _a))
		if f > 0.0 and not broken:
			draw_rect(Rect2(r.position, Vector2(sw * f, 10.0)), col)
	if broken:
		_cross(Vector2(x0 + w / 2.0, c.y), 7.0)
	elif have < 1.0 and not want:
		# Empty: blink so a dry gun is noticed without reading.
		draw_rect(box, Color(WANT, 0.35 + 0.35 * pulse), false, 2.0)


func _health(c: Vector2, f: float) -> void:
	var w := 46.0
	var r := Rect2(c.x - w / 2.0 + 6.0, c.y - 3.0, w, 6.0)
	draw_rect(r.grow(2.0), DIM)
	var col := Color("8ccbff").lerp(Color("f0e442"), clampf((0.8 - f) / 0.4, 0.0, 1.0)).lerp(Color("d55e00"), clampf((0.4 - f) / 0.4, 0.0, 1.0))
	if f > 0.0:
		draw_rect(Rect2(r.position, Vector2(w * f, 6.0)), col)
	# Cross = health (shape, not colour).
	var p := Vector2(r.position.x - 9.0, c.y)
	draw_rect(Rect2(p.x - 4.0, p.y - 1.5, 8.0, 3.0), Color.WHITE)
	draw_rect(Rect2(p.x - 1.5, p.y - 4.0, 3.0, 8.0), Color.WHITE)


func _want_frame(r: Rect2, pulse: float) -> void:
	draw_rect(r.grow(3.0), Color(0, 0, 0, 0.6), false, 4.0)
	draw_rect(r.grow(2.0), Color(WANT, 0.5 + 0.5 * pulse), false, 2.5)


## Bouncing arrow over part i (or at the screen edge toward it).
func _arrow_to(s: Node, cam: Camera3D, i: int, word: String, pulse: float) -> void:
	var p = _anchor(s, cam, i, 2.6)
	var vs := get_viewport_rect().size
	# The right column (OUTSIDE inset, status lines) covers the screen edge
	# there: arrows and their words stay left of it (QA r2).
	var free := Rect2(Vector2(40, 40), Vector2(vs.x - 40.0 - RIGHT_COLUMN, vs.y - 80.0))
	var inside := p != null and free.has_point(p)
	if inside:
		var tip: Vector2 = p + Vector2(0, -18.0 + 6.0 * sin(_t * 7.0))
		var pts := PackedVector2Array([tip, tip + Vector2(-13, -18), tip + Vector2(-5, -18), tip + Vector2(-5, -34), tip + Vector2(5, -34), tip + Vector2(5, -18), tip + Vector2(13, -18)])
		# Thick dark rim first: it must hold against flames (vision v15).
		var rim := pts.duplicate()
		rim.append(tip)
		draw_polyline(rim, Color(0, 0, 0, 0.95), 6.0, true)
		draw_colored_polygon(pts, WANT)
		draw_polyline(rim, Color.BLACK, 1.5, true)
		_label(tip + Vector2(0, -40.0), word, 16, WANT, 3)
	else:
		var w: Vector3 = s.global_transform * s.cell_pos(i)
		var sp := cam.unproject_position(w)
		if cam.is_position_behind(w):
			sp = vs - sp
		var c := vs / 2.0
		var d := (sp - c).normalized()
		var at := c + d * minf(vs.x, vs.y) * 0.42
		at.x = minf(at.x, free.end.x - 60.0)
		var o := d.orthogonal()
		var tri := PackedVector2Array([at + d * 22.0, at + o * 12.0, at - o * 12.0])
		var trim := tri.duplicate()
		trim.append(at + d * 22.0)
		draw_polyline(trim, Color(0, 0, 0, 0.95), 6.0, true)
		draw_colored_polygon(tri, Color(WANT, 0.6 + 0.4 * pulse))
		draw_polyline(trim, Color.BLACK, 1.5, true)
		_label(at - d * 22.0 + Vector2(0, 5), word, 14, WANT, 3)


## Over your head: the bar of what you are holding a key for.
func _action_bar(s: Node, cam: Camera3D) -> void:
	if action.is_empty():
		return
	var inside: Node3D = s.interior
	var w: Vector3 = inside.global_transform * (controller._walk_pos + Vector3(0, 1.25, 0))
	if cam.is_position_behind(w):
		return
	var p := cam.unproject_position(w)
	var f := clampf(float(action.frac), 0.0, 1.0)
	var col: Color = {"energy": ENERGY, "ammo": AMMO, "fire": Color("ff9a1f"), "breach": Color("7fd0ff")}.get(action.get("kind", ""), Color("fffbe8"))
	var bw := 150.0
	var r := Rect2(p.x - bw / 2.0, p.y - 8.0, bw, 12.0)
	draw_rect(r.grow(3.0), DIM)
	draw_rect(Rect2(r.position, Vector2(bw * f, r.size.y)), col)
	# Quarter ticks: progress reads without the number.
	for q in [0.25, 0.5, 0.75]:
		draw_line(Vector2(r.position.x + bw * q, r.position.y), Vector2(r.position.x + bw * q, r.end.y), Color(0, 0, 0, 0.5), 1.0)
	draw_rect(r.grow(3.0), EDGE, false, 1.5)
	_placed.append(r.grow(3.0))
	_label(Vector2(p.x, r.position.y - 7.0), "%s  %d%%" % [action.label, roundi(f * 100.0)], 16, Color.WHITE, 6)


## Your health over your head (vision r4: impossible to miss). Shown when
## hurt, in danger, or aboard an enemy ship; bar in the health ramp
## 8ccbff -> f0e442 -> d55e00, frame pulsing when low or in fire/thin air.
## Below LOW_HEALTH a one-time notice says what to do (per life).
const LOW_HEALTH := 0.35
var _low_told := false


static func health_col(f: float) -> Color:
	f = clampf(f, 0.0, 1.0)
	if f > 0.5:
		return Color("f0e442").lerp(Color("8ccbff"), (f - 0.5) * 2.0)
	return Color("d55e00").lerp(Color("f0e442"), f * 2.0)


func _danger(s: Node, cam: Camera3D, me: Dictionary) -> void:
	var here: Vector3 = controller._walk_pos
	var t := Interior.tile_of(here)
	var fire: bool = s.fires.has(t)
	var thin: bool = s.air.get(t, 100.0) < Hazards.O2_DANGER
	var hp: float = clampf(float(me.get("hp", Defs.CREW_HP)) / Defs.CREW_HP, 0.0, 1.0)
	var boarding: bool = s.team != me.get("team", -1)
	var low: bool = hp < LOW_HEALTH
	if not low:
		_low_told = false
	elif not _low_told:
		_low_told = true
		controller._show_notice("LOW HEALTH %d%%: get behind a wall or a closed door" % roundi(hp * 100.0)
			if boarding else ("LOW HEALTH %d%%: get out of the fire" if fire
			else ("LOW HEALTH %d%%: get to a room with air" if thin
			else ("LOW HEALTH %d%%: stand in the MEDBAY to heal" if s.types.has("medbay")
			else "LOW HEALTH %d%%: get away from the danger"))) % roundi(hp * 100.0))
	if not fire and not thin and not boarding and hp >= 0.999:
		return
	var w: Vector3 = s.interior.global_transform * (here + Vector3(0, 1.25, 0))
	if cam.is_position_behind(w):
		return
	var p := cam.unproject_position(w) + Vector2(0, -46.0 if not action.is_empty() else 0.0)
	var pulse := 0.55 + 0.45 * sin(_t * (10.0 if low else 8.0))
	var col: Color = Color("ff9a1f") if fire else (Color("7fd0ff") if thin else Color("fffbe8"))
	var bw := 150.0
	var r := Rect2(p.x - bw / 2.0, p.y - 6.0, bw, 12.0)
	draw_rect(r.grow(3.0), DIM)
	draw_rect(Rect2(r.position, Vector2(bw * hp, r.size.y)), health_col(hp))
	# Quarter ticks: the amount reads without the number.
	for q in [0.25, 0.5, 0.75]:
		draw_line(Vector2(r.position.x + bw * q, r.position.y), Vector2(r.position.x + bw * q, r.end.y), Color(0, 0, 0, 0.5), 1.0)
	var alarm: bool = fire or thin or low
	var edge: Color = col if (fire or thin) else (Color("d55e00") if low else EDGE)
	draw_rect(r.grow(3.0), Color(edge, 0.5 + 0.5 * pulse) if alarm else edge, false, 3.0 if alarm else 1.5)
	if low:
		draw_rect(r.grow(7.0), Color(0, 0, 0, 0.6 * pulse), false, 2.0)
	_placed.append(r.grow(alarm and 7.0 or 3.0))
	var word := "BURNING  " if fire else ("NO AIR  " if thin else ("LOW HEALTH  " if low else "HEALTH  "))
	# Numbers only on Tab (clarity: no numbers in the default view, as hull %).
	var txt: String = "%s%d%%" % [word, roundi(hp * 100.0)] if Clarity.informed else word.strip_edges()
	_label(Vector2(p.x, r.position.y - 8.0), txt, 18 if alarm else 15,
		col if (fire or thin) else (health_col(hp) if low else Color.WHITE), 6)


## Teammates at work: a small bar over their heads (FTL shows who is doing
## what); enemies boarding you show theirs too, so sabotage is noticed.
func _others(s: Node, cam: Camera3D, me: Dictionary) -> void:
	var mine := multiplayer.get_unique_id()
	for peer in arena.avatar_pos:
		if peer == mine:
			continue
		var e = arena.avatar_pos[peer]
		if e[0] != s.ship_id:
			continue
		var job: Dictionary = arena.avatar_job(peer)
		if job.is_empty():
			continue
		var w: Vector3 = s.interior.global_transform * ((e[1] as Vector3) + Vector3(0, 1.25, 0))
		if cam.is_position_behind(w):
			continue
		var p := cam.unproject_position(w)
		var f := clampf(float(job.frac), 0.0, 1.0)
		var foe: bool = arena.crew.get(peer, {}).get("team", -1) != me.get("team", -1)
		var col: Color = WANT if foe else {"energy": ENERGY, "ammo": AMMO, "fire": Color("ff9a1f"), "breach": Color("7fd0ff")}.get(job.kind, Color("fffbe8"))
		var r := Rect2(p.x - 40.0, p.y - 4.0, 80.0, 7.0)
		draw_rect(r.grow(2.0), DIM)
		draw_rect(Rect2(r.position, Vector2(80.0 * f, 7.0)), col)
		draw_rect(r.grow(2.0), EDGE, false, 1.0)
		_placed.append(r.grow(2.0))
		if foe:
			_label(Vector2(p.x, r.position.y - 6.0), str(job.label), 13, WANT, 4)


func _bolt(c: Vector2, r: float, col: Color) -> void:
	# Two triangles drawn as primitives: no triangulation, so they never fail
	# ("Invalid polygon data" at tiny or NaN sizes, QA r3 and r5).
	if not (r > 0.5) or not c.is_finite():
		return
	var cols := PackedColorArray([col, col, col])
	draw_primitive(PackedVector2Array([c + Vector2(0.25, -1.0) * r, c + Vector2(-0.55, 0.2) * r, c + Vector2(0.1, 0.2) * r]), cols, PackedVector2Array())
	draw_primitive(PackedVector2Array([c + Vector2(-0.1, -0.2) * r, c + Vector2(0.55, -0.2) * r, c + Vector2(-0.25, 1.0) * r]), cols, PackedVector2Array())


func _shell(c: Vector2, col: Color) -> void:
	draw_rect(Rect2(c.x - 2.5, c.y - 2.0, 5.0, 7.0), col)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-2.5, -2.0), c + Vector2(0, -7.0), c + Vector2(2.5, -2.0)]), col)


func _cross(c: Vector2, r: float) -> void:
	draw_line(c + Vector2(-r, -r), c + Vector2(r, r), Color.BLACK, 5.0)
	draw_line(c + Vector2(-r, r), c + Vector2(r, -r), Color.BLACK, 5.0)
	draw_line(c + Vector2(-r, -r), c + Vector2(r, r), Color.WHITE, 2.0)
	draw_line(c + Vector2(-r, r), c + Vector2(r, -r), Color.WHITE, 2.0)


func _label(c: Vector2, txt: String, sz: int, col: Color, prio := 1, fixed := false) -> void:
	if fixed:   # text inside a box drawn already (key caps): exactly here
		var w := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		_text_at(Vector2(c.x - w / 2.0, c.y), txt, sz, col)
		return
	_q.append([prio, _q.size(), c, txt, sz, col])


func _flush() -> void:
	_q.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	for e in _q:
		var sz: int = e[4]
		var w := _font.get_string_size(e[3], HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		for k in 3:
			var at := Vector2(e[2].x - w / 2.0, e[2].y - k * (sz + 5.0))
			var rect := Rect2(at.x - 2.0, at.y - sz + 2.0, w + 4.0, sz + 1.0)   # cap height to baseline+3, clear of its own bar
			# Room prompts give way to HUD panels and the top card (hud-tut7).
			if Clarity.under_hud(rect):
				break
			var clash := false
			for o in _placed:
				if o.intersects(rect):
					clash = true
					break
			if not clash:
				_placed.append(rect)
				# Dark backing: yellow prompts over pale FTL floors (vision).
				draw_rect(rect.grow(3.0), Color(0, 0, 0, 0.55))
				_text_at(at, e[3], sz, e[5])
				break
	_q.clear()


func _text_at(at: Vector2, txt: String, sz: int, col: Color) -> void:
	draw_string_outline(_font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 5, Color.BLACK)
	draw_string(_font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
