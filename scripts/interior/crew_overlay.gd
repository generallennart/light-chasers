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
const WANT := Clarity.ACT
const FIRE_SPREAD_LABELS := 2   # vision: at most two on screen, nearest first
const FIRE_SPREAD_UP := 0.9     # m above the doorway floor: reads as "this door", not the far wall
const BODY_BELOW_HEAD := 70.0   # px: own figure below the head box, kept clear by off_body labels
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


var _racks: Array[Rect2] = []   # the battery signs, among _placed
var arrow_words := []   # guard: words of the arrow in the picture, where they stand, its tip, your figure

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
	_racks.clear()
	arrow_words = []
	way_drawn = false
	way_metres = 0.0
	_way_end = Vector2.INF
	_edge_used.clear()   # aboard an enemy it was never emptied: no place was free any more
	_scene_arrows.clear()
	job_said = ""
	drone_said = ""
	arrows_drawn = 0
	pointed = null
	_door_top = INF
	if s.wreck >= 0.0:   # nobody's ship: no stores, no stations, one thing to do
		if not me.has("capture"):
			_wreck_arrow(s, cam)
	elif s.team != me.get("team", -1):
		if not me.has("capture"):
			_reach = {}
			if not _refuge_arrow(s, cam, 0.55 + 0.45 * sin(_t * 6.0)) and not _core_arrow(s, cam, 0.55 + 0.45 * sin(_t * 6.0)):   # the plate's order first
				_charge_arrow(s, cam)
			if job_said == "":
				_drone_arrow(s, cam)
			if job_said == "" and drone_said == "":
				_bridge_arrow(s, cam)
			if arena.person_stun(multiplayer.get_unique_id()) <= 0.0:
				_key_brackets(s, cam)
				_fix_light(s, cam)
	else:
		_systems(s, cam, me)
		_fire_spread(s, cam)
	# Your head on screen, every frame: a room's flame / crack badge never
	# sits on you (vision on rooms-scars r1); _danger widens it by its tag.
	var hw: Vector3 = s.interior.global_transform * (controller._walk_pos + Vector3(0, 1.25, 0))
	if not cam.is_position_behind(hw):
		var hp2 := cam.unproject_position(hw)
		Clarity.head_rect = Rect2(hp2 - Vector2(40, 60), Vector2(80, 110))
		Clarity.head_frame = Engine.get_process_frames()
	var up := SkillSigns.line(me)   # better at something: said once, where you work
	if up != "" and not cam.is_position_behind(hw):
		_label(cam.unproject_position(hw) - Vector2(0, 74.0 + 26.0 * SkillSigns.rise()), up, 18, Color.WHITE, 9)
	_action_bar(s, cam)
	_door_rings(s, cam)
	_space_doors(s, cam)
	_seal_rings(s, cam)
	_air_warnings(s, cam)
	_danger(s, cam, me)
	_others(s, cam, me)
	_named.clear()
	var off := _own_figure(s, cam)   # and your health bar over it, if there is one
	if own_bar.has_area():
		off = off.merge(own_bar)
	own_bar = Rect2()
	if s.team != me.get("team", -1):
		_drone_turns(s)
		_drones(s, cam)
	if s.wreck < 0.0:
		var mine := int(me.get("team", -1))   # enemies first: a friend's name gives way
		_placed.append_array(FoeWords.draw(self, s, cam, FoeWords.foes(arena, s, mine, _named) + FoeWords.ours(arena, s, mine), _font, off, Interior.tile_of(controller._walk_pos).y, mine))
	_hand_shots(s, cam, me)
	_stunned(s, cam)
	_blast_rings(s, cam)
	_flush()


## A watch drone has just turned on you (vision, 24 Dec): a ring closes on it
## while it takes aim and a line runs from its barrel to you. When the ring
## is shut it shoots.
const RING_BODY := 34.0   # px round the drone's own body
var turn_ring := 0.0      # guard: the ring's radius last drawn


func _turned_on_you(p: Vector2, left: float, cam: Camera3D, col: Color) -> void:
	var s = arena.ships.get(controller.my().get("walk", 0))
	# It never crosses you or the bar over your head: that close it draws in
	# to the drone's own body (vision, 24 Dec).
	var me := _own_figure(s, cam)
	var gap := p.distance_to(p.clamp(me.position, me.end)) - 8.0 if me.has_area() else INF
	turn_ring = lerpf(RING_BODY, clampf(gap, RING_BODY, 160.0), left)
	for w in [[9.0, Color(0, 0, 0, 0.8)], [5.0, col]]:
		draw_arc(p, turn_ring, 0.0, TAU, 48, w[1], w[0], true)
	var you: Vector3 = s.interior.global_transform * (controller._walk_pos + Vector3(0, 0.5, 0))
	if cam.is_position_behind(you):
		return
	var q := cam.unproject_position(you)
	var dir := (q - p).normalized()
	for w in [[6.0, Color(0, 0, 0, 0.7)], [3.0, col]]:
		draw_dashed_line(p + dir * 34.0, q - dir * 26.0, w[1], w[0], 14.0)


## A door to a lost room says it before you open it (vision, 25 Dec): space
## behind it, the air goes, and it is a way out. Open: how you go.
const SPACE_WORDS := {true: "SPACE BEHIND THIS DOOR: this room's air goes, you can get out here", false: "SPACE AHEAD: walk on and you are outside"}
var space_beside := false   # you stand beside a way out, whether its words stand or not
var space_drawn := []   # guard: the words that found a place
var space_said := []   # guard: [[key, words, place], ...]

## SPACE AHEAD stands for SPACE_SAID s as you come near and every time you walk
## towards it, however often; the frame on the floor stays (vision, 29 Dec: it stood
## for 25 s beside somebody who stood still).
const SPACE_NEAR := 4.5
const SPACE_SAID := 3.0
var _space_near := {}   # door -> [metres, said until, when seen]

func _comes_near(k: Vector4i, d: float) -> bool:
	var e: Array = _space_near.get(k, [])
	if d > SPACE_NEAR:
		_space_near.erase(k)
		return false
	if e.is_empty() or _t - float(e[2]) > 1.0:
		e = [d, _t + SPACE_SAID, _t]
	elif d < float(e[0]) - 0.02:   # a step towards it
		e = [d, _t + SPACE_SAID, _t]
	else:
		e = [maxf(d, float(e[0])), e[1], _t]
	_space_near[k] = e
	return _t < float(e[1])


func _space_doors(s: Node, cam: Camera3D) -> void:
	space_said.clear()
	space_drawn.clear()
	space_beside = false
	if s.interior == null:
		return
	var ours := Hulk.ours(s, int(controller.my().get("team", -1)))
	var here: Vector3 = controller._walk_pos
	# A boarder is told of the hole to climb out by (the same as the way in).
	var climb := [] if ours else Eva.climb_out(s, here, 4.5)
	var ways: Array = Hazards.space_ways(s, Interior.tile_of(here)) if ours else ([] if climb.is_empty() else [[Interior.door_key(climb[1], climb[0]), climb[1], false]])
	# The same words once, at the nearest: a room shot open on two sides said them twice (film, 29 Dec).
	ways.sort_custom(func(a: Array, b: Array) -> bool: return Interior.door_mid(a[0]).distance_to(here) < Interior.door_mid(b[0]).distance_to(here))
	space_beside = ways.any(func(q: Array) -> bool: return Interior.door_mid(q[0]).distance_to(here) <= SPACE_NEAR)
	var round_by = _round_by(s) if ours else null
	for w: Array in ways.filter(func(q: Array) -> bool: return round_by == q[1] or q[2] or _comes_near(q[0], Interior.door_mid(q[0]).distance_to(here))):
		if space_said.any(func(q: Array) -> bool: return q[1] == SPACE_WORDS[w[2]]):
			continue
		var words: String = SPACE_WORDS[w[2]] if round_by != w[1] else "FROM HERE %s round outside" % WayRound.metres(_round.way) + (WayRound.PRICE if ShipSystems.in_fight(s, arena) else "")
		var mid := Interior.door_mid(w[0])
		if mid.distance_to(here) > SPACE_NEAR:
			continue
		var at: Vector3 = s.interior.global_transform * (mid + Vector3(0, FIRE_SPREAD_UP, 0))
		if cam.is_position_behind(at):
			continue
		var p := cam.unproject_position(at)
		# It stands on the side of the hole, clear of you and what is in your room.
		var over: Vector3 = s.interior.global_transform * (Interior.tile_center(w[1]) + Vector3(0, FIRE_SPREAD_UP, 0))
		if not cam.is_position_behind(over):
			var to := cam.unproject_position(over) - p
			if absf(to.x) > absf(to.y):
				p.x += signf(to.x) * (_cap_width(words, 17) / 2.0 + 12.0)
		_label(p, words, 17, WANT, 4, false, Callable(), true, true)
		space_said.append([w[0], words, p])


## Fire can jump through this open door (crew lift 1; wording clarity's):
## one plate per door, over the doorway, through the label queue (priority 4:
## above room jobs, below the head tag and the action bar). Only doors on your
## deck, only while the real spread rule allows it (Interior.fire_jumps).
func _fire_spread(s: Node, cam: Camera3D) -> void:
	var here: Vector3 = controller._walk_pos
	var deck: int = Interior.tile_of(here).y
	var doors := {}   # door key -> [distance, fire tile, other tile]
	for pr in Interior.fire_jumps(s):
		var a: Vector3i = pr[0]
		if a.y != deck:
			continue
		var k: Vector4i = Interior.door_key(a, pr[1])
		var d: float = Interior.door_mid(k).distance_to(here)
		if not doors.has(k) or d < float(doors[k][0]):
			doors[k] = [d, a, pr[1]]
	# Nearest first, at most two on screen (vision roll-out); the floor
	# tongues always show, the words only for the doors you are near.
	var keys: Array = doors.keys()
	keys.sort_custom(func(x, y): return float(doors[x][0]) < float(doors[y][0]))
	var shown := 0
	for k: Vector4i in keys:
		if shown >= FIRE_SPREAD_LABELS:
			break
		# At the doorway it speaks of: just above the opening, a step toward
		# the room it would spread into, so two open doors in one room never
		# share a label spot.
		var into := Vector3(Vector3i(doors[k][2]) - Vector3i(doors[k][1])) * 0.25
		var w: Vector3 = s.interior.global_transform * (Interior.door_mid(k) + into + Vector3(0, FIRE_SPREAD_UP, 0))
		if cam.is_position_behind(w):
			continue
		_label(cam.unproject_position(w), "FIRE CAN SPREAD: close this door", 15, WANT, 4, false, Callable(), true)
		shown += 1


## Boarding (vision r6, "who is shooting me"): every live drone that can see
## you (line of sight, in pistol range) gets a pulsing bracket and DRONE in
## its team's colour; off screen an arrow on the screen edge. A drone that
## just fired flashes brighter.
func _drones(s: Node, cam: Camera3D) -> void:
	if not "_machines" in s.interior:
		return
	var here: Vector3 = controller._walk_pos
	var vs := get_viewport_rect().size
	var after := BayDrones.hunts(s, multiplayer.get_unique_id())
	var col: Color = team_mark_col(s.team)
	var pulse := 0.5 + 0.5 * sin(_t * 7.0)
	var seen := false
	_drone_seen = false
	# Those at a station, then those out of a bay that walk (BayDrones).
	var all: Array = s.interior._machines.filter(func(m): return m != null and m.get("drone_live", false) and m.get("drone") != null)
	var figs: Dictionary = s.interior.get_meta("bay_figs", {})
	for i in figs:
		if s.house_drones.has(i) and is_instance_valid(figs[i]):
			all.append({"seat": "bay%d" % i, "drone": figs[i], "at": s.house_drones[i].at, "bay": s.house_drones[i]})
	var tag := CrewDrones.tag(s, int(arena.crew.get(multiplayer.get_unique_id(), {}).get("team", -1)))
	for m in all:
		var at: Vector3 = m.at if m.has("at") else BotFix.spot(s, str(m.seat))
		if at.distance_to(here) > Defs.PISTOL_RANGE * 1.2 or not Interior.line_of_sight(s, here, at):
			continue
		seen = true
		_drone_seen = true
		m["marked_f"] = Engine.get_process_frames()   # the 3D BOT tag gives way to this mark
		var fired: bool = _t - float(_drone_fired.get(str(m.seat), -9.0)) < 0.6
		var wp: Vector3 = Interior.place_of(m.drone) + Vector3(0, 0.3, 0)
		var behind := cam.is_position_behind(wp)
		var p := cam.unproject_position(wp)
		if not behind and Rect2(Vector2(40, 40), vs - Vector2(80, 80)).has_point(p):
			var rr := 42.0 + 6.0 * pulse + (8.0 if fired else 0.0)
			# Right on top of you for a moment: no frame on your own figure,
			# its name stands beside you (vision, 24 Dec).
			frame_drawn = Rect2() if _own_figure(s, cam).has_point(p) else Rect2(p - Vector2(rr, rr), Vector2(rr, rr) * 2.0)
			for k in 4 if frame_drawn.has_area() else 0:
				var a := PI / 4.0 + k * PI / 2.0
				var d := Vector2(cos(a), sin(a))
				var q := p + d * rr
				for w in [[8.0, Color(0, 0, 0, 0.9)], [4.0, Color.WHITE if fired else col]]:
					draw_line(q, q - d.rotated(PI / 4.0) * 18.0, w[1], w[0])
					draw_line(q, q - d.rotated(-PI / 4.0) * 18.0, w[1], w[0])
			_placed.append(Rect2(p - Vector2(rr, rr), Vector2(rr, rr) * 2.0))
			if m.has("bay") and m.bay.job == "aim" and int(m.bay.get("foe", 0)) == multiplayer.get_unique_id():
				_turned_on_you(p, float(m.bay.get("aim", 0.0)), cam, col)
			if m.has("bay"):
				_name_plate(p, rr, _drone_name(m.bay, s.house_drones.find_key(m.bay) in after), clampf(float(m.bay.hp) / BayDrones.HP[m.bay.kind], 0.0, 1.0), col, _own_figure(s, cam))
				if not plate_missed:
					_named[int(str(m.seat).trim_prefix("bay"))] = true
			continue
		var cen := vs / 2.0
		var dir := (p - cen) * (-1.0 if behind else 1.0)
		dir = Vector2.UP if dir.length() < 1.0 else dir.normalized()
		var tt := minf((vs.x / 2.0 - 60.0) / maxf(absf(dir.x), 0.001), (vs.y / 2.0 - 60.0) / maxf(absf(dir.y), 0.001))
		# The word stands behind its arrow, and both step inward off the key
		# rows and panels (played round, 24 Dec: the arrow lay under a row).
		var name_ := _drone_name(m.bay, s.house_drones.find_key(m.bay) in after) if m.has("bay") else tag
		var nw := _font.get_string_size(name_, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var back := 24.0 + absf(dir.x) * (nw * 0.5 + 8.0) + absf(dir.y) * 12.0
		var e := cen + dir * tt
		for share: float in [1.0, 0.88, 0.76, 0.64, 0.52]:
			e = cen + dir * tt * share
			edge_mark = [Rect2(e - Vector2(20, 20), Vector2(40, 40)), Rect2(e - dir * back - Vector2(nw * 0.5 + 4.0, 11.0), Vector2(nw + 8.0, 22.0))]
			if not Clarity.under_hud(edge_mark[0]) and not Clarity.under_hud(edge_mark[1]) and Rect2(Vector2.ZERO, vs).encloses(edge_mark[1]):
				break
		_placed.append(edge_mark[0])
		var tip := e + dir * 20.0
		draw_colored_polygon(PackedVector2Array([tip, e + dir.rotated(2.5) * 17.0, e + dir.rotated(-2.5) * 17.0]), Color(0, 0, 0, 0.9))
		draw_colored_polygon(PackedVector2Array([tip - dir * 4.0, e + dir.rotated(2.5) * 12.0, e + dir.rotated(-2.5) * 12.0]), Color.WHITE if fired else col)
		_label(e - dir * back + Vector2(0, 5.0), name_, 15, col, 7)
	# The one-time "SHOOTS AT YOU" notice goes as soon as no drone
	# can see you (vision r6: it must not claim a shooter that is not there).
	if not seen and controller._notice and str(controller._notice.text).contains(" SHOOTS AT YOU:"):
		controller._notice.modulate.a = 0.0


## A watch drone that is after you says so over its body, from its turn until
## it loses you or one of you is down (vision, 24 Dec).
func _drone_name(bay: Dictionary, after_me: bool) -> String:
	var n: String = BayDrones.NAMES[bay.kind]
	return n + ": HUNTS YOU" if after_me else n


## Its turn on you is said once, a second before its first shot, wherever it
## stands: also one behind you that no mark shows.
var _hunted := []   # bays whose watch drone was after you last frame
var _hunted_on := 0   # the ship those bays are in


func _drone_turns(s: Node) -> void:
	if _hunted_on != s.ship_id:
		_hunted_on = s.ship_id
		_hunted.clear()
	var now := BayDrones.hunts(s, multiplayer.get_unique_id())
	if now.any(func(i): return not i in _hunted):
		controller._show_notice("%s has seen you" % BayDrones.NAMES.watch)
	_hunted = now


## You on the screen, head to boots, with your health bar over the head and
## the bar of the work at hand.
func _own_figure(s: Node, cam: Camera3D) -> Rect2:
	var w: Vector3 = s.interior.global_transform * (controller._walk_pos + Vector3(0, 1.25, 0))
	if cam.is_position_behind(w):
		return Rect2()
	var h := cam.unproject_position(w)
	var up := OVER_JOB if not action.is_empty() else 0.0
	return Rect2(h.x - 54.0, h.y - 10.0, 108.0, 160.0).merge(Rect2(h.x - 84.0, h.y - 34.0 - up, 168.0, 44.0 + up))


var edge_mark := []   # guard: [arrow, word] of the last drone out of view
var frame_drawn := Rect2()   # guard: the frame of the last drone in view
var own_bar := Rect2()      # your health over your head, this frame
var _named := {}             # bay -> true: its drone's name was drawn this frame
var plate_drawn := Rect2()   # guard: a drone's name and bar last drawn
var plate_said := ""
var plate_missed := false


## A drone's name with its health right under it, over its mark; under or
## beside the mark where that would lie on your own figure.
func _name_plate(p: Vector2, rr: float, txt: String, hp: float, col: Color, you: Rect2) -> void:
	var tw := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var size := Vector2(maxf(tw, 72.0) + 8.0, 34.0)
	var spots := [Vector2(-size.x / 2.0, -rr - 4.0 - size.y), Vector2(-size.x / 2.0, rr + 6.0), Vector2(rr + 8.0, -size.y / 2.0), Vector2(-rr - 8.0 - size.x, -size.y / 2.0)]
	# Over and under the mark it also slides sideways off your figure.
	var left := you.position.x - 4.0 - size.x - p.x
	var right := you.end.x + 4.0 - p.x
	for x: float in [left, right] if absf(left + size.x / 2.0) < absf(right + size.x / 2.0) else [right, left]:
		spots.append_array([Vector2(x, spots[0].y), Vector2(x, spots[1].y)])
	var box := Rect2()
	for q: Vector2 in spots:
		var b := Rect2(p + q, size)
		if not b.intersects(you) and get_viewport_rect().encloses(b) and not Clarity.under_hud(b):
			box = b
			break
	plate_missed = not box.has_area()
	if plate_missed:
		return   # the mark itself stays
	plate_drawn = box
	plate_said = txt
	draw_rect(box, Color(0, 0, 0, 0.7))
	_text_at(Vector2(box.get_center().x - tw / 2.0, box.position.y + 19.0), txt, 18, col)
	var bar := Rect2(box.get_center().x - 34.0, box.end.y - 10.0, 68.0, 6.0)
	draw_rect(bar.grow(2.0), Color(0, 0, 0, 0.9))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * hp, bar.size.y)), col)
	_placed.append(box)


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
			if m != null and m.get("drone") != null and Interior.tile_of(BotFix.spot(s, str(m.seat))) == ft:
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
	# Stunned: no key does anything, so nothing offers one (the row says why).
	var stunned: bool = arena.person_stun(multiplayer.get_unique_id()) > 0.0
	job_said = ""
	job_part = -1
	var carrying: bool = me.get("carry", 0) > 0
	var holding: String = me.get("item", {}).get("kind", "")
	var here: Vector3 = controller._walk_pos
	var pulse := 0.55 + 0.45 * sin(_t * 6.0)
	var low_any := false
	# The order to fetch a battery, once given, stands until the systems are
	# well filled (QA round 60: it came and went within a second).
	var low_line := FETCH_UNTIL if _t - _fetch_at < 1.0 and _fetch_at >= 0.0 else FETCH_FROM
	var best := -1
	var best_d := INF
	var wants := {}
	# Destroyed pathways (G: corridors are targets): what can I still walk to?
	var reach := {}
	if not Interior.severed_tiles(s).is_empty():
		reach = Interior.reachable(s, Interior.tile_of(here))
	_reach = reach
	_look_ways(s, Interior.tile_of(here), reach)
	for i in s.types.size():
		var k := Supply.kind(s.types[i])
		if k == "" or i >= s.store_max.size() or s.store_max[i] <= 0.0:
			continue
		var want := false
		if k == "energy" and carrying:
			want = s.cell_sink_wants(i) if s.has_method("cell_sink_wants") else Supply.wants_battery(s, i)
		elif k == "ammo" and holding != "" and holding == Supply.ammo_kind(s.types[i]):
			want = s.ammo_room(i) > 0 if s.has_method("ammo_room") else false
		if k == "energy" and s.hp[i] > 0.0 and s.store[i] < s.store_max[i] * low_line and _used(s, i):
			low_any = true
		if want and not _can_reach(s, i, reach):
			want = false
		if want:
			wants[i] = true
			var d: float = Interior.tile_center(s.cells[i]).distance_to(here) + (0.0 if _used(s, i) else 1000.0)
			if d < best_d and not way_shut(s, i):
				best_d = d
				best = i
	# Pod bays take a battery too (launch charge).
	if carrying:
		for i in s.types.size():
			if s.types[i] == "pod" and s.hp[i] > 0.0 and not s.pod_ready(i):
				wants[i] = true
		best = BatteryRun.goal(s, here, self)   # the pilot's plate names who comes by the same rule
	if s.array_locked:
		for i in s.types.size():
			var ap = _anchor(s, cam, i, 1.95) if s.types[i] == "aperture" and s.hp[i] > 0.0 else null
			if ap != null:
				_label(Vector2(ap.x, ap.y - 14.0), Keybinds.fmt("OVERHEATED: hold {fix}"), 16, WANT, 4)
	for k in s.hacks:
		var hp3 = _anchor(s, cam, s.hacks[k][3], 1.95)
		if hp3 != null:
			_label(Vector2(hp3.x, hp3.y - 14.0), Keybinds.fmt("ENEMY PROBE: hold {fix}"), 16, WANT, 4)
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
		# A gauge under a panel or a notice yields (it cut "BRIDGE BROKEN"
		# in two); wanted ones stay: you are carrying something for them.
		if not wants.has(i) and Clarity.under_hud(Rect2(p.x - 46.0, p.y - 12.0, 92.0, 56.0)):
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
	# ONE arrow, to the job most worth doing now, by name (vision, 24 Dec:
	# four equal ones, "BROKEN: go to it" twice, told nobody what to do). The
	# ship bar still shows all of it. With a load in your arms it leads where
	# that goes, unless your own room burns or a boarder is in it.
	troubles_said = []
	if not stunned and not (controller.walk_hud != null and controller.walk_hud.takes_ship) and not _refuge_arrow(s, cam, pulse) and not _round_arrow(s, cam, pulse):   # who can't move is sent nowhere
		var troubles := _trouble_arrows(s, cam, pulse, reach, best >= 0 or PodSight.on) if s.team == me.get("team", -1) else 0
		if troubles > 0:
			pass
		elif best >= 0:
			var bd: int = s.cells[best].y
			job_said = ("PLUG IN HERE" if carrying else "LOAD HERE") if bd == Interior.tile_of(here).y else "TO " + (SeatSwap.place(s, s.seat_of[best]) if s.seat_of[best] != "" else "THE " + Interior.place_name(s.types[best])) + _stairs(s, bd)
			_arrow_to(s, cam, best, job_said, pulse, _ladder_to(s, bd), true)
		elif not carrying and holding == "" and action.is_empty() and troubles_said.is_empty():
			_next_job(s, cam, low_any, pulse, _clear if not _clear.is_empty() else reach)
		elif carrying and troubles_said.is_empty() and s.team == me.get("team", -1) and not _hushed("job_battery") and Interior.spare_battery(s):
			_spare(s, cam, pulse, _clear if not _clear.is_empty() else reach)
	if not stunned:
		_key_brackets(s, cam)
		_fix_light(s, cam)
	_room_names(s, cam)


## A battery in your arms and every part is full (vision, 30 Dec): in a fight to the
## part that empties first, else back into the reactor.
func _spare(s: Node, cam: Camera3D, pulse: float, reach: Dictionary) -> void:
	var here: Vector3 = controller._walk_pos
	var fight: bool = s.battle_left > 0.0
	var pick := -1
	var best := INF
	for i in s.types.size():
		if s.hp[i] <= 0.0 or not _can_reach(s, i, reach) or _shut(s, s.cells[i]):
			continue
		var d := Interior.tile_center(s.cells[i]).distance_to(here)
		if fight and Supply.kind(s.types[i]) == "energy" and s.store_max[i] > 0.0:
			d += s.store_max[i] * 100.0 + (0.0 if s.seat_of[i] != "" else 5000.0) + (0.0 if _used(s, i) else 10000.0)   # the fewest shots
		elif fight or Defs.family(s.types[i]) != "reactor":
			continue
		if d < best:
			best = d
			pick = i
	if pick < 0:
		return
	var deck: int = s.cells[pick].y
	job_said = "TO THE %s: put it back" % Interior.source_word(s.types[pick])
	if fight:
		var place: String = SeatSwap.place(s, s.seat_of[pick]) if s.seat_of[pick] != "" else Interior.place_name(s.types[pick])
		if s.seat_of[pick] == "" or s.seat_of[pick] == "helm":
			place = "THE " + place
		job_said = "TO %s: it needs a battery next" % place
		if Interior.in_reach(s, here, pick):
			job_said = "WAIT HERE: %s needs a battery next" % place.replace("THE ", "the ")
	elif Interior.in_reach(s, here, pick):
		job_said = Keybinds.fmt("PUT IT BACK: press {use}")
	if deck != Interior.tile_of(here).y:
		job_said = job_said.get_slice(":", 0) + _stairs(s, deck)
	job_part = pick
	_arrow_to(s, cam, pick, job_said, pulse, _ladder_to(s, deck), deck != Interior.tile_of(here).y)


## Seconds until the reactor has a battery ready, every working part that needs one being
## empty; -1 = one is ready, some part still has energy, or nothing makes any.
func dry_secs(s: Node) -> int:
	if s.design.get("base", false) or float(s.reactor_store) >= 1.0 or not BatteryRun.all_dry(s, self):
		return -1
	var make := 0.0
	for i in s.types.size():
		if s.hp[i] > 0.0:
			make += float(Defs.MODULES[s.types[i]].get("power_out", 0.0))
	return ceili((1.0 - float(s.reactor_store)) / make) if make > 0.0 else -1


## G's ninth belief: a first-timer on foot sees one useful thing to do from
## the screen alone. Empty-handed and idle: one arrow to the most useful
## job on board: a fire, a broken system, a battery run, a free station.
var _edge_used: Array[Rect2] = []
var _scene_arrows: Array[Rect2] = []   # arrows over a thing in view, with their words: an edge arrow keeps off them


## Tab: the rooms near you by name and state, flat, one line each, at one
## size. They yield to panels, prompts and each other and are never cut.
func _room_names(s: Node, cam: Camera3D) -> void:
	if not Clarity.informed or s.interior == null:
		return
	var vs := get_viewport_rect().size
	for e in s.interior.near_flat:
		if cam.is_position_behind(e[0]):
			continue
		var p := cam.unproject_position(e[0])
		var lines: PackedStringArray = (e[1] as String).split("\n", false)
		if lines.is_empty():
			continue
		# Name, then what matters now: the state if it has one, else its job.
		var txt: String = lines[0]
		# Standing in the room, its prompt row says what to do: name only
		# (vision: the broken bridge was said three times side by side).
		if lines.size() > 1 and not (e[3] == "room" and e[4]):
			txt += "  ·  " + lines[lines.size() - 1]
		if e[3] == "ladder":
			txt = txt.to_upper()   # key names in capitals (docs/hud-voice.md)
		var w := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		if not Rect2(Vector2(8, 24), vs - Vector2(16, 32)).encloses(Rect2(p.x - w / 2.0 - 4.0, p.y - 16.0, w + 8.0, 20.0)):
			continue
		_label(p, txt, 14, Color(0.95, 0.97, 1.0) if e[3] == "room" else Color(0.75, 0.85, 1.0), 0)


## What a job is worth, in metres of way it is worth more than the next: a fire
## next door goes before a boarder three rooms off (vision, 24 Dec; knobs).
const WORTH := {"BOARDER HERE": -100.0, "BOARDER DOOR": -50.0, "BOARDER BREAKS": -12.0, "FIRE": 0.0, "BOARDER": 4.0, "HULL BREACH": 10.0, "COCKPIT": 14.0, "BROKEN": 30.0, "HEAL": -11.0}
const WORTH_PART := {"reactor": -8.0, "o2": -6.0, "helm": -6.0, "thruster": 4.0}   # among the broken: guns stand at 0
const AIR_FIRST := 200.0   # with no O2 generator left the other repairs wait, whatever the way (QA r76)
const WORTH_REST := 8.0     # cargo, jump drive, scanner ...
const DECK_WAY := 12.0      # a ladder trip, m
const JOB_STAYS := 2.0      # s the arrow keeps its job, so it does not jump between two holes
const SEAT_AT := 400.0      # your own gun that bears again: after fire and holes, before repairs
const STICK := 6.0          # m another job must be worth more: each step made the other one nearer (QA r54)
const FIT := 0.4            # of your health: below it no arrow leads into a room without air
var troubles_said: Array = []   # guard: every trouble's kind, the arrow's first
var _job_at := []           # [part, kind, since]
var jobs := {}              # guard: every job as the arrow prices it, before friends take theirs
var share := JobShare.new()   # which jobs the arrows of friends on foot stand for


## Nobody and no bot holds the stick while somebody shoots; a bot that has left
## its seat holds none.
func _cockpit_empty(s: Node) -> bool:
	return not s.design.get("base", false) and s.has_family("thruster") and not arena.seat_taken(s.ship_id, "helm") \
		and (not "helm" in arena.drone_seats(s) or s.bot_out.has("helm")) and ShipSystems.in_fight(s, arena)


## Something is broken that a pilot stands up for in a fight: a gun, a drive,
## the reactor, air, a shield. Cargo, scanner and jump drive wait.
func mends_first(s: Node) -> bool:
	return range(s.types.size()).any(func(i): return _for_the_fight(s, i) and s.hp[i] <= 0.0 and not s.ghost[i] \
		and not s.part_gone(i) and not _breaking(s, i) and _can_reach(s, i, _reach) and not _kills(s, s.cells[i]) and not _no_air(s, s.cells[i]))


func _for_the_fight(s: Node, i: int) -> bool:
	var f := Defs.family(s.types[i])
	return WORTH_PART.has(f) or f == "shield" or Defs.MODULES[s.types[i]].has("weapon")


## What ends the bad air at tile t, if a hand can: [kind, part, tile] or [].
func cure(s: Node, t: Vector3i) -> Array:
	var leak: Array = Hazards.leak_now(s, t)
	var why: String = leak[0]
	var on: Array = Interior.tiles(s).get(leak[1], [])
	var reach := _reach
	if not on.is_empty() and (reach.is_empty() or reach.has(leak[1])):
		if why.begins_with("HULL BREACH"):
			return ["HULL BREACH", on[0], leak[1]]
		if why.begins_with("FIRE"):
			return ["FIRE", on[0], leak[1]]
	if why.begins_with("NO AIR IS COMING"):
		for fam in ["reactor", "o2", "brain"]:
			if fam == "brain" and "o2" in s.types:   # only without a generator the command seat makes the air
				break
			for i in s.types.size():
				if (s.types[i] in Defs.BRAINS if fam == "brain" else Defs.family(s.types[i]) == fam) and s.hp[i] <= 0.0 and not s.ghost[i] and not s.part_gone(i) and _can_reach(s, i, reach):
					return ["BROKEN", i, s.cells[i]]
	return []


## Seconds until cure c has ended the bad air for who walks there from `local` now: the
## way, and the work. A machine works from the first touch, and a room into which air
## comes hurts nobody (Hazards.breath). INF = no way there.
var _secs: Array = []   # [ship, cure, when looked up, seconds]

func cure_secs(s: Node, local: Vector3, c: Array) -> float:
	var now := Defs.game_time()
	if not _secs.is_empty() and _secs[0] == s and _secs[1] == c and now >= _secs[2] and now - _secs[2] < 0.5:
		return _secs[3]
	var way = BayDrones.way(s, local, func(p: Vector3, u: Vector3i) -> bool: return u == c[2] if c[0] != "BROKEN" else Interior.in_reach(s, p, c[1]))
	var secs := INF
	if way != null:
		secs = Hazards.PATCH_TIME if c[0] == "HULL BREACH" else Hazards.EXTINGUISH_TIME if c[0] == "FIRE" else 0.5
		var was := local
		for q: Vector3i in way:
			secs += BayDrones._pos(q).distance_to(was) / Defs.WALK_SPEED
			was = BayDrones._pos(q)
	_secs = [s, c, now, secs]
	return secs


## In bad air, fit, and a hand can end it: plate and arrow both say that, not
## "leave" (QA r54: nothing named what would end it). [] = get out.
func mend_here(s: Node) -> Array:
	var t := Interior.tile_of(controller._walk_pos)
	if not _no_air(s, t):
		return []
	var c := cure(s, t)
	return c if not c.is_empty() and _fit_for(s, c[2]) else []


## Healthy enough for a job in bad air at tile t: in your own room until you
## are dying, elsewhere with the way back to spare.
func _fit_for(s: Node, t: Vector3i) -> bool:
	return controller.walk_hud == null or controller.walk_hud._health() > (controller.walk_hud.DYING if Hazards.same_room(s, Interior.tile_of(controller._walk_pos), t) else FIT)


var _reach := {}         # where I can walk, of the last frame ({} = everywhere)
var _out_to = null      # the way out once chosen: [tile, words]
var _cab_first := 0     # for this fire: 0 not decided, 1 the extinguisher first, -1 straight to it
var _cab_deck := 0


func _no_air(s: Node, t: Vector3i) -> bool:
	return float(Hazards.breath(s, t, controller.my()).left) >= 0.0   # as the plate judges it


func _burns(s: Node, t: Vector3i) -> bool:
	return s.fires.keys().any(func(f): return Hazards.same_room(s, f, t))


## An arrow never leads into a room that kills who follows it (vision, 24 Dec):
## one that burns or has no air, unless fit for the work there.
func _kills(s: Node, t: Vector3i) -> bool:
	return (_burns(s, t) or _no_air(s, t)) and not _fit_for(s, t)


var job_at := Vector3i.ZERO   # its tile, while troubles_said has any: the big plate reads it
var job_part := -1       # guard: the part the arrow is for (a boarder: -peer)
var _clear := {}         # where I can walk without passing a room that burns or has no air ({} = no such room in the way)
var _way_cures: Array = []   # [kind, part] that ends the bad air of a room I would have to pass

## The goal has good air, the way there has none: every step into it and the
## plate sent you back, every step out of it and the arrow sent you on (QA r76).
func _look_ways(s: Node, from: Vector3i, _reach_now: Dictionary) -> void:
	_way_cures = []
	_clear = clear_from(s, from)
	if _clear.is_empty():
		return
	for t: Vector3i in Interior.tiles(s):
		if _shut(s, t) and not Hazards.same_room(s, from, t) and _clear.has(t) and _no_air(s, t) and _fit_for(s, t):
			var c := cure(s, t)
			if not c.is_empty() and not c.slice(0, 2) in _way_cures:
				_way_cures.append(c.slice(0, 2))


## The tiles somebody at `from` gets to without walking on through a room that
## burns or has no air, {} = no such room stands in the way.
func clear_from(s: Node, from: Vector3i) -> Dictionary:
	if s.fires.is_empty() and s.air_low.is_empty():
		return {}
	var bad := bad_rooms(s, from)
	if bad.is_empty():
		return {}
	# You may look into a bad room, not walk on through it into the next.
	return Interior.reachable(s, from, func(a: Vector3i, b: Vector3i) -> bool: return not bad.has(a) or Hazards.same_room(s, a, b))


## The tiles of other rooms that burn or have no air.
func bad_rooms(s: Node, from: Vector3i) -> Dictionary:
	var bad := {}
	if not s.fires.is_empty() or not s.air_low.is_empty():
		for t: Vector3i in Interior.tiles(s):
			if _shut(s, t) and not Hazards.same_room(s, from, t):
				bad[t] = true
	return bad


## What the way on the floor never leads over: they, but for the room it leads to.
func _bars(s: Node, to: Vector3i) -> Dictionary:
	var bad := {} if _clear.is_empty() else bad_rooms(s, Interior.tile_of(controller._walk_pos))
	for t: Vector3i in bad.keys():
		if Hazards.same_room(s, to, t):
			bad.erase(t)
	return bad


var way_fire := -1       # the part whose fire blocks the only way to the empty cockpit, -1 = none
var _way_fire_at := -10.0
var _way_fire: Variant = null

## The first fire on the only way to part i that is put out from where nothing burns
## you (vision, 30 Dec), null = none.
func fire_in_way(s: Node, here: Vector3, i: int) -> Variant:
	if _t - _way_fire_at < 0.25 and _t >= _way_fire_at and (_way_fire == null or s.fires.has(_way_fire)):
		return _way_fire
	_way_fire_at = _t
	_way_fire = null
	var w = BayDrones.way(s, here, func(p: Vector3, _u: Vector3i) -> bool: return Interior.in_reach(s, p, i))
	if w == null:
		return null
	var was := Interior.tile_of(here)
	for q: Vector3i in w:
		var t := Interior.tile_of(BayDrones._pos(q))
		if s.fires.has(t):
			if not s.fires.has(was) and was.y == t.y and (not _no_air(s, was) or Hazards.same_room(s, was, Interior.tile_of(here))):
				_way_fire = t
			break
		was = t
	return _way_fire


## No way to part i but through a room that burns or has no air.
func way_shut(s: Node, i: int) -> bool:
	return not _clear.is_empty() and not _can_reach(s, i, _clear)


## No place for calm work: it burns or has no air.
func _shut(s: Node, t: Vector3i) -> bool:
	return _burns(s, t) or _no_air(s, t)


## A room that is about to be shot off, in a fight: nobody is sent there but for
## what keeps the ship alive.
func _breaking(s: Node, i: int) -> bool:
	return float(s.part_doom(i)) > 0.0 and ShipSystems.in_fight(s, arena) and not s.types[i] in Defs.BRAINS and not Defs.family(s.types[i]) in ["reactor", "o2"]


## The plate sends you out of a room without air: the one arrow leads to air.
func _refuge_arrow(s: Node, cam: Camera3D, pulse: float) -> bool:
	if controller.walk_hud == null or not controller.walk_hud.leaving:
		_out_to = null
		return controller.walk_hud != null and controller.walk_hud.going_round and _round_arrow(s, cam, pulse)
	_job_at = []
	if _out_to == null or not Hazards.good_air(s, _out_to[0]) or not Hazards.way_to(s, controller._walk_pos, _out_to[0]):
		var near = Hazards.refuge(s, controller._walk_pos)
		if near == null:
			return false
		var there: String = Interior.room_here(s, Interior.tile_center(near))
		_out_to = [near, "AIR" if there == Interior.room_here(s, controller._walk_pos) else "AIR · " + there]   # the next cargo hold is no new name
	var to: Vector3i = _out_to[0]
	job_said = _out_to[1]
	_arrow_to(s, cam, Interior.tiles(s)[to][0], job_said, pulse, _ladder_to(s, to.y), true, to)
	return true


var _round := {}   # WayRound.cut, while it sends me out

## The hole or hatch it sends me out by, null = it does not.
func _round_by(s: Node) -> Variant:
	_round = {}
	if s.team != controller.my().get("team", -1) or controller.walk_hud == null or arena.crew.get(multiplayer.get_unique_id(), {}).get("walk", 0) != s.ship_id:
		return null
	var from := Interior.tile_of(controller._walk_pos)
	if s.fires.keys().any(func(t: Vector3i) -> bool: return Hazards.same_room(s, from, t)):
		return null   # you would stand in it: the fire first (crew, 29 Dec)
	var e := WayRound.cut(s, from)
	if e.is_empty() or e.way.is_empty() or not controller.walk_hud.going_round and WayRound.gun_left(s, Interior.reachable(s, from)):
		return null
	_round = e
	return e.way.out[1]


## Cut off from the ship on foot, with no gun here that still fires (or no air): to the
## hole that leads round outside, with its price (vision, 29 Dec).
func _round_arrow(s: Node, cam: Camera3D, pulse: float) -> bool:
	if _round_by(s) == null:
		return false
	var e := _round
	var to: Vector3i = e.way.out[0]
	var fight: bool = ShipSystems.in_fight(s, arena)
	if to == Interior.tile_of(controller._walk_pos) and not s.cell_owner.has(e.way.out[1]):   # at the hatch: a hole has its words at its place (_space_doors)
		var at: Vector3 = s.interior.global_transform * (Interior.tile_center(to) + Vector3(0, FIRE_SPREAD_UP, 0))
		if not cam.is_position_behind(at):
			_label(cam.unproject_position(at), "FROM HERE %s round outside" % WayRound.metres(e.way) + (WayRound.PRICE if fight else ""), 17, WANT, 4, false, Callable(), true, true)
	job_said = "TO THE %s: %s round outside" % ["HOLE" if s.cell_owner.has(e.way.out[1]) else "HATCH", WayRound.metres(e.way)] + (WayRound.PRICE if fight else "")
	_arrow_to(s, cam, Interior.tiles(s)[to][0], job_said, pulse, _ladder_to(s, to.y), true, to)
	return true


## With a Core in your arms: the way to the nearest outer room, where your ship
## takes it (vision, 24 Dec). Never through a room that kills who follows it.
func _core_arrow(s: Node, cam: Camera3D, pulse: float) -> bool:
	if arena.get("match_rules") == null or arena.match_rules.core_on(multiplayer.get_unique_id()) < 0:
		_core_to = []
		return false
	if _core_to.is_empty() or _t - float(_core_to[0]) > 0.4:
		_core_to = [_t, _outer_way(s, Interior.tile_of(controller._walk_pos))]
	var to = _core_to[1][0]
	if to == null or to == Interior.tile_of(controller._walk_pos):
		return true   # nowhere to go, or there: the line at the top says what is missing
	var there: String = Interior.room_here(s, Interior.tile_center(to))
	job_said = "OUT" if there == Interior.room_here(s, controller._walk_pos) else "OUT · " + there
	_arrow_to(s, cam, Interior.tiles(s)[to][0], job_said, pulse, _core_to[1][1], true, to)
	return true


var _core_to: Array = []   # [when looked up, _outer_way]

## The tile at the hull reached soonest past no fire and no bad air, however
## fit you are (your own room's you are in already), null = none. A shut door holds a stranger up as
## long as its lock takes, so a longer way through open ones wins.
## Returns [tile, the first ladder on that way or null].
const DOOR_STEPS := [0.0, 4.0, 13.0]   # tiles walked meanwhile: open, shut, locked
func _outer_way(s: Node, from: Vector3i) -> Array:
	var by := {from: null}   # tile -> the first ladder on the way there
	var cost := {from: 0.0}
	var todo := {from: 0.0}
	while not todo.is_empty():
		var t: Vector3i = todo.keys()[0]
		for o: Vector3i in todo:
			if todo[o] < todo[t]:
				t = o
		var c: float = todo[t]
		todo.erase(t)
		if MatchRules._on_edge(s, Interior.tile_center(t)):
			return [t, by[t]]
		for d: Vector3i in Interior.NEIGHBOURS:
			var n := t + d
			if not Interior.walkable(s, n) or not Interior.connected(s, t, n) or ((_burns(s, n) or _no_air(s, n)) and not Hazards.same_room(s, from, n)):
				continue
			var shut: bool = Interior.door_blocks(s, t, n)
			var to: float = c + 1.0 + float(DOOR_STEPS[2 if shut and s.door_locked(Interior.door_key(t, n)) else 1 if shut else 0])
			if to < float(cost.get(n, INF)):
				cost[n] = to
				todo[n] = to
				by[n] = t if by[t] == null and d.y != 0 else by[t]
	return [null, null]


## An extinguisher you could take, nearer than the fire at `at` (any: however
## far): -1 = none.
func _cabinet(s: Node, at: Vector3, reach: Dictionary, any := false) -> int:
	var me: Dictionary = controller.my()
	if me.get("item", {}).get("kind", "") != "" or int(me.get("carry", 0)) > 0:
		return -1
	var here: Vector3 = controller._walk_pos
	var best := -1
	var best_d := INF if any else at.distance_to(here)
	for i in s.types.size():
		if s.types[i] != "extinguisher" or s.hp[i] <= 0.0 or Interior.cabinet_empty(arena.crew, s, i) or not _can_reach(s, i, reach):
			continue
		var c := Interior.tile_center(s.cells[i])
		if c.distance_to(here) < best_d and Interior.tile_of(c).y == Interior.tile_of(here).y:
			best_d = c.distance_to(here)
			best = i
	return best


func _trouble_arrows(s: Node, cam: Camera3D, pulse: float, reach: Dictionary, loaded := false) -> int:
	_edge_used.clear()
	_scene_arrows.clear()
	var here: Vector3 = controller._walk_pos
	var my_deck: int = Interior.tile_of(here).y
	var fix := Keybinds.label("fix")
	var layout: Dictionary = Interior.tiles(s)
	var quiet: Array = arena.tutorial.step().get("quiet", []) if arena.get("tutorial") != null else []
	var found := {}   # part index (a boarder: -peer) -> [cost, kind, deck, tile or exact place]
	var mend := mend_here(s) if controller.walk_hud != null else []
	var helm_cure: Array = cure(s, Interior.seat_tile(s, "helm")) if _cockpit_empty(s) and _no_air(s, Interior.seat_tile(s, "helm")) else []
	var o2 := range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "o2" and not s.ghost[i])
	var airless: bool = not o2.is_empty() and o2.all(func(i): return s.hp[i] <= 0.0) and o2.any(func(i): return not s.part_gone(i) and _can_reach(s, i, reach))
	var add := func(i: int, t: Vector3i, kind: String) -> void:
		# Never into a room the plate sends you out of again: only to what ends
		# the bad air, and only while you are fit for it.
		if kind != "BOARDER" and (_kills(s, t) or not _clear.is_empty() and not _clear.has(t) and way_shut(s, i) and not [kind, i] in _way_cures):
			return
		if kind != "BOARDER" and _no_air(s, t):
			if kind == "COCKPIT" \
					or kind == "BROKEN" and cure(s, t).slice(0, 2) != ["BROKEN", i]:
				return
		# Another deck costs a ladder trip.
		var d: float = Interior.tile_center(t).distance_to(here) + absf(t.y - my_deck) * DECK_WAY + WORTH[kind]
		if kind == "BROKEN":
			d += WORTH_PART.get(Defs.family(s.types[i]), 0.0 if Defs.MODULES[s.types[i]].has("weapon") or s.types[i] in Defs.BRAINS else WORTH_REST)
			if airless and not Defs.family(s.types[i]) in ["o2", "reactor"]:
				d += AIR_FIRST
		if not found.has(i) or d < found[i][0]:
			found[i] = [d, kind, t.y, t]
	if not "job_fire" in quiet:
		for t: Vector3i in s.fires:
			var col: Array = layout.get(t, [])
			if not col.is_empty() and (reach.is_empty() or reach.has(t)):
				add.call(col[0], t, "FIRE")
		for t: Vector3i in s.breaches:
			var col2: Array = layout.get(t, [])
			if not col2.is_empty() and (reach.is_empty() or reach.has(t)) and not found.has(col2[0]):
				add.call(col2[0], t, "HULL BREACH")
	_foe_near = false
	for p in arena.crew:
		# A boarder one of yours sees: where to run. One in your own view
		# needs no arrow, and of one nobody sees the place is not told.
		var c: Dictionary = arena.crew[p]
		if c.team == s.team or int(c.get("walk", 0)) != s.ship_id or c.get("dead", 0.0) > 0.0 or not arena.avatar_pos.has(p) \
				or PeopleSeen.level(arena, s, s.team, p) != PeopleSeen.SPOT and not controller._board_breaks.has(p):
			continue
		var at: Vector3 = arena.avatar_pos[p][1]
		var there := cam.unproject_position(s.interior.global_transform * at)
		if not cam.is_position_behind(s.interior.global_transform * at) and get_viewport_rect().grow(-40.0).has_point(there) and Interior.line_of_sight(s, here, at):
			_foe_near = true
			continue
		add.call(-int(p), Interior.tile_of(at), "BOARDER")
		if Hazards.same_room(s, Interior.tile_of(here), Interior.tile_of(at)):
			found[-int(p)][0] = WORTH["BOARDER HERE"]   # he kills faster than any fire
		elif controller._board_breaks.has(p):   # the plate names the room: the arrow leads there, not to a hole
			found[-int(p)][0] += WORTH["BOARDER BREAKS"] - WORTH["BOARDER"]
		found[-int(p)][3] = at
	# A door everybody sees and hears being broken is no secret, whoever stands
	# behind it: into the cockpit or the reactor it goes before all but what is in
	# your own room (vision, 28 Dec: one second left there, the arrow led to a hole).
	door_job = 0
	var own_fire := {}   # fire in my room -> its price without that
	var attacked := _vital_door(s)
	if not attacked.is_empty() and not _foe_near and controller._board_breaks.is_empty():
		var into: int = attacked[1]
		door_job = DOOR_JOB - into
		found[door_job] = [WORTH["BOARDER DOOR"], "BOARDER", attacked[0].y, Interior.door_mid(attacked[0])]
		door_word = "%s DOOR" % Interior.place_name(s.types[into])
		for i in found:
			if found[i][1] == "FIRE" and Hazards.same_room(s, Interior.tile_of(here), found[i][3]):
				own_fire[i] = found[i][0]
				found[i][0] = WORTH["BOARDER DOOR"] - 1.0
	way_fire = -1
	if not "job_seat" in quiet and not _foe_near and _cockpit_empty(s):
		for i in s.types.size():
			if s.types[i] in Defs.BRAINS and s.hp[i] > 0.0 and _can_reach(s, i, reach) and not found.has(i):
				add.call(i, s.cells[i], "COCKPIT")
				# No way there but through fire: the first one on it, put out from the next room.
				var f = null if found.has(i) or "job_fire" in quiet else fire_in_way(s, here, i)
				if f != null and not layout.get(f, []).is_empty():
					way_fire = layout[f][0]
					found[way_fire] = [Interior.tile_center(f).distance_to(here) + WORTH["FIRE"], "FIRE", f.y, f]
				break
	if not "job_broken" in quiet:
		for i in s.types.size():
			if s.hp[i] > 0.0 or s.ghost[i] or Interior.is_structure(s.types[i]) or Defs.family(s.types[i]) in ["hull", "armor"] or not _can_reach(s, i, reach):
				continue
			if s.part_gone(i) or _breaking(s, i):
				continue   # destroyed: nothing to fix by hand
			if not found.has(i):
				add.call(i, s.cells[i], "BROKEN")
		# Hurt, not broken, and the ship ends with it: whoever is on foot in the fight
		# is led there, before anything broken (vision, 29 Dec: the plate sends a gunner).
		var last_part: int = NearEnd.to_mend(s) if ShipSystems.in_fight(s, arena) else -1
		if last_part >= 0 and not found.has(last_part) and _can_reach(s, last_part, reach):
			add.call(last_part, s.cells[last_part], "BROKEN")
			if found.has(last_part):
				found[last_part][0] -= WORTH["BROKEN"]
				for i in found:   # a fire in its room eats what you mend
					if found[i][1] == "FIRE" and Hazards.same_room(s, found[last_part][3], found[i][3]):
						found[last_part][0] = maxf(found[last_part][0], found[i][0] + STICK + 1.0)
	var raid := BaseRaid.on(arena, s, controller.my().get("team", -1))
	if raid:
		BaseRaid.sort_jobs(arena, s, multiplayer.get_unique_id(), found, here, DECK_WAY, reach, mend)
	if controller.my().has("over"):
		found.clear()   # on the way to another ship: an arrow to a job would lead you out of it (QA, 29 Dec)
	# One goal until it is done, wherever you stand: a pilot who stood up mends
	# what the fight needs and then flies again; everybody else flies first (QA
	# r94: "BROKEN" at the helm, "fly the ship" at the door, 26 times).
	var fly := found.values().any(func(f): return f[1] == "COCKPIT")
	var me_id := multiplayer.get_unique_id()
	# With a friend on foot too, one flies and one mends: whoever is nearer.
	var alone := JobShare.hands(arena, s, me_id).is_empty()
	var last := "COCKPIT" if alone and controller.walk_hud != null and controller.walk_hud.left_helm(s) and mends_first(s) else "BROKEN"
	for i in found:
		if fly and found[i][1] == last or fly and last == "COCKPIT" and found[i][1] == "BROKEN" and not _for_the_fight(s, i):
			found[i][0] += 1000.0
	jobs = found.duplicate(true)
	var shared := found.duplicate(true)   # as every screen prices it: what is only mine is out
	if door_job != 0:
		for i in shared:
			if own_fire.has(i):
				shared[i][0] = own_fire[i]
	if not helm_cure.is_empty() and shared.has(helm_cure[1]) and not shared.has(DOOR_JOB - Interior.seat_part(s, "helm")):
		shared[helm_cure[1]][0] -= JobShare.ONE_FLIES
	share.look(arena, s, me_id, here, shared, _t, DECK_WAY, STICK)
	for i in found:   # an enemy in your own room is everybody's
		if share.whose(i) != 0 and found[i][0] > WORTH["BOARDER HERE"]:
			found[i][0] += JobShare.TAKEN
	# The order for one and for two (vision, 29 Dec): your own air, a boarder at the
	# reactor's or cockpit's door, a fire that threatens one of them, flying, the rest.
	var my_job: int = share.job_of(me_id)
	before_fly = false
	if not alone:
		if share.has_job(me_id) and found.has(my_job) and found[my_job][1] != "BROKEN":   # what the friend's screen counts on goes before all but an enemy in the room
			found[my_job][0] = minf(found[my_job][0], WORTH["BOARDER DOOR"] - 2.0)
			before_fly = my_job == door_job and door_job != 0 or share.urgent.has(my_job)
	else:
		for i in share.urgent:
			if found.has(i):
				found[i][0] = minf(found[i][0], WORTH["BOARDER DOOR"] + 1.0 + 0.001 * found[i][0])
				before_fly = true
		before_fly = before_fly or door_job != 0
	# Your gun bears again: back to it once the job in your hands is done or
	# left. Fire, holes, boarders and an empty helm go first (vision, 28 Dec).
	var gun: String = controller._volley_bar.idle.back if controller.get("_volley_bar") != null else ""
	var seat_at := Interior.seat_part(s, gun) if gun != "" else -1
	if not raid and not controller.my().has("over") and seat_at >= 0 and not found.has(seat_at) and not loaded and _can_reach(s, seat_at, reach) and not _kills(s, s.cells[seat_at]) and not _breaking(s, seat_at):
		for i in found:
			if found[i][1] == "BROKEN" and not Interior.in_reach(s, here, i):
				found[i][0] += 2.0 * SEAT_AT
		found[seat_at] = [SEAT_AT, "GUN", s.cells[seat_at].y, s.cells[seat_at]]
	# Weak: to the medbay until you are well. In a fight the empty helm and what ends the
	# ship go first, else nothing but an enemy in the room (vision, 30 Dec).
	var bed := heals_at(s, here, reach) if quiet.is_empty() else -1
	if bed >= 0:
		var cost := WORTH["HEAL"] as float
		if ShipSystems.in_fight(s, arena):
			var ends: int = NearEnd.to_mend(s)
			for i in found:
				if found[i][1] == "COCKPIT" or i == ends or i == way_fire:
					cost = maxf(cost, found[i][0] + 0.5)
		else:
			cost = WORTH["HEAL"] - 49.0
		found[bed] = [cost, "HEAL", s.cells[bed].y, s.cells[bed]]
	if weak and raid:   # what a crewmate holds is no order for who is weak
		for i in found.keys():
			if found[i][1] == "GUN" and s.seat_of[i] in arena.drone_seats(s):
				found.erase(i)
	var order: Array = found.keys()
	order.sort_custom(func(a, b): return found[a][0] < found[b][0])
	if loaded:   # only what is in your own room
		order = order.filter(func(q): return found[q][1] == "HEAL" and not ShipSystems.in_fight(s, arena) or found[q][1] in ["FIRE", "BOARDER"] and Hazards.same_room(s, Interior.tile_of(here), found[q][3] if found[q][3] is Vector3i else Interior.tile_of(found[q][3])))
	if s.fires.is_empty():
		_cab_first = 0
	if order.is_empty():
		_job_at = []
		return 0
	# The plate that nobody flies and the arrow say one thing.
	var pick: int = order[0]
	if before_fly and mend.is_empty():
		pass   # flying waits: one goal, no change at it
	elif controller.walk_hud != null and controller.walk_hud.nobody and controller.walk_hud.nearer == 0:
		for q in order:
			pick = q if (found[q][1] == "COCKPIT" if helm_cure.is_empty() else q == helm_cure[1]) else pick
	elif not mend.is_empty() and found.has(mend[1]) and mend[1] in order:
		pick = pick if found[pick][0] < WORTH["FIRE"] and pick != door_job and not share.urgent.has(pick) else mend[1]   # a boarder in the room first, one at a door only once you can breathe
	elif not _job_at.is_empty() and _job_at[0] != pick and found.has(_job_at[0]) and found[_job_at[0]][1] == _job_at[1] and _job_at[0] in order \
			and found[_job_at[0]][0] < JobShare.TAKEN and (_t - float(_job_at[2]) < JOB_STAYS and not found[pick][1] in ["FIRE", "BOARDER"] or found[_job_at[0]][0] - found[pick][0] < STICK):
		pick = _job_at[0]
	if _job_at.is_empty() or _job_at[0] != pick or _job_at[1] != found[pick][1]:
		_job_at = [pick, found[pick][1], _t]
	order.erase(pick)
	order.push_front(pick)
	for q in order:
		troubles_said.append(found[q][1])
	job_part = pick
	job_at = found[pick][3] if found[pick][3] is Vector3i else Interior.tile_of(found[pick][3])
	var kind: String = found[pick][1]
	if kind in ["COCKPIT", "GUN"] and int(keys.get("man", -1)) == pick:
		job_said = ""
		return 1   # you stand at it: the key says the rest
	if kind == "HEAL" and arena._medbay_heal_at(s, here) > 0.0:
		job_said = ""
		return 1   # it heals: stay, the tag over your head says so
	var deck: int = found[pick][2]
	var goal := pick
	var spot = found[pick][3] if not kind in ["BROKEN", "COCKPIT", "GUN", "HEAL"] else null
	# Fire and breach: the arrow points at the burning tile or the hole
	# itself, not the room's machine (vision: it pointed ~200 px off).
	var room_name: String = Interior.room_here(s, Interior.tile_center(spot if spot is Vector3i else Interior.tile_of(spot))) if spot != null else Interior.place_name(s.types[pick])
	if pick == door_job and door_job != 0:
		room_name = door_word
	var word := "%s · %s" % [kind, room_name]
	if kind == "COCKPIT":
		word = "TO THE %s: fly the ship" % SeatSwap.place(s, "helm")
	elif kind == "HEAL":
		word = "TO THE MEDBAY: heal"
	elif kind == "GUN":
		word = "TO %s: it %s" % [SeatSwap.place(s, s.seat_of[pick]), "reaches them" if raid else "bears again"]
	elif raid and kind == "BROKEN" and s.hp[pick] <= 0.0 and Defs.family(s.types[pick]) == "reactor" and deck == my_deck and not Interior.in_reach(s, here, pick):
		word = BaseRaid.REACTOR
	elif kind == "BOARDER":
		word = word if pick != 0 else kind
	elif deck == my_deck and hazard_word(s, here, kind, fix, pick).ends_with(" " + fix):
		word = hazard_word(s, here, kind, fix, pick)
	if kind == "FIRE" and pick == way_fire and not (deck == my_deck and word.ends_with(" " + fix)):
		word = "PUT OUT THE FIRE: it blocks the way to the %s" % Clarity.brain_word(s).to_lower()
	if kind == "BROKEN" and s.hp[pick] > 0.0:   # it still works: the last cockpit or reactor
		word = word.replace("BROKEN", "MEND")
	if kind == "FIRE" and not (deck == my_deck and spot == Interior.tile_of(here)):
		# Decided once for a fire, not again at every step.
		var cab := _cabinet(s, Interior.tile_center(spot), reach, _cab_first == 1 and _cab_deck == my_deck)
		if _cab_first == 0 or _cab_deck != my_deck:
			_cab_first = 1 if cab >= 0 and not s.fires.keys().any(func(t): return Hazards.same_room(s, Interior.tile_of(here), t)) else -1
			_cab_deck = my_deck
		if cab >= 0 and _cab_first == 1:
			goal = cab
			spot = null
			deck = my_deck
			word = Keybinds.fmt("EXTINGUISHER: press {use}") if Interior.in_reach(s, here, cab) else "EXTINGUISHER: take it first"
	if deck != my_deck:
		word = "%s: %s, %s" % ["TO THE " + SeatSwap.place(s, "helm") if kind == "COCKPIT" else "TO THE MEDBAY" if kind == "HEAL" else "TO " + SeatSwap.place(s, s.seat_of[pick]) + (", it reaches them" if raid else "") if kind == "GUN" else "%s · %s" % ["MEND" if kind == "BROKEN" and s.hp[pick] > 0.0 else kind, room_name], DesignLib.deck_name(deck), "up" if deck > my_deck else "down"]
	job_said = word
	if kind == "COCKPIT" and controller.walk_hud != null and controller.walk_hud.nobody and controller.walk_hud.nearer == 0 and deck == my_deck:
		word = ""   # the plate says it, the arrow only shows the way (vision, 24 Dec)
	_arrow_to(s, cam, goal, word, pulse, _ladder_to(s, deck), true, spot)
	return 1


const WELL := 0.9      # of your health: from here on you are no longer led to the medbay
var weak := false      # under LOW_HEALTH, until WELL

## The medbay who is weak goes to: working, to be reached past no fire and no bad air,
## the nearest; -1 = none, or you are well.
func heals_at(s: Node, here: Vector3, reach: Dictionary) -> int:
	var me: Dictionary = controller.my()
	var hp := float(me.get("hp", Skill.top_hp(me))) / Skill.top_hp(me)
	weak = hp < (WELL if weak else LOW_HEALTH)
	var best := -1
	if weak:
		var near := INF
		for i in s.types.size():
			if float(Defs.MODULES[s.types[i]].get("heal", 0.0)) <= 0.0 or s.hp[i] <= 0.0 or s.ghost[i] or not _can_reach(s, i, reach) or way_shut(s, i) or _kills(s, s.cells[i]):
				continue
			var d := Interior.tile_center(s.cells[i]).distance_to(here) + absf(s.cells[i].y - Interior.tile_of(here).y) * DECK_WAY
			if d < near:
				near = d
				best = i
	return best


## Aboard an enemy: what a ship is taken from, told to every boarder from the first step
## and always true, so it says nothing about who is left (vision, 30 Dec).
func _bridge_arrow(s: Node, cam: Camera3D) -> void:
	if s.design.get("base", false) or controller.in_lesson() or arena.person_stun(multiplayer.get_unique_id()) > 0.0 or controller.walk_hud != null and not controller.walk_hud.air_drawn.is_empty():
		return
	var i := Interior.seat_part(s, "helm")
	var here: Vector3 = controller._walk_pos
	if i < 0 or s.hp[i] <= 0.0 or Interior.in_reach(s, here, i):
		return
	var deck: int = s.cells[i].y
	var up: bool = deck != Interior.tile_of(here).y
	job_said = "TO THE %s: a ship is taken from there" % Clarity.brain_word(s)
	if up:
		job_said = "TO THE %s, a ship is taken from there%s" % [Clarity.brain_word(s), _stairs(s, deck)]
	_arrow_to(s, cam, i, job_said, 0.55 + 0.45 * sin(_t * 6.0), _ladder_to(s, deck), up)


const DOOR_JOB := JobShare.DOOR_JOB
var before_fly := false  # my job goes before the empty helm
var door_job := 0        # the cockpit's or reactor's door a boarder breaks now, 0 = none
var door_word := ""


const DOOR_HOLDS := 1.0   # s the arrow stays when he only pauses
var _door_seen := []     # [door, part behind it, when]: the last one being broken


## [door, part behind it] of the cockpit's (first) or the reactor's door a boarder
## breaks now, [] = none, or no way there but through fire or bad air.
func _vital_door(s: Node) -> Array:
	var now := []
	for k: Vector4i in s.door_work:
		var into := vital_behind(s, k) if s.door_work[k][1] else -1
		if into >= 0 and (now.is_empty() or s.types[into] in Defs.BRAINS):
			now = [k, into]
	if not now.is_empty():
		_door_seen = [now[0], now[1], _t, s.ship_id]
	elif not _door_seen.is_empty():
		var held: bool = _t - float(_door_seen[2]) < DOOR_HOLDS and _door_seen[3] == s.ship_id and s.doors.get(_door_seen[0], Interior.DOOR_OPEN) == Interior.DOOR_CLOSED \
				and arena.crew.values().any(func(c): return c.team != s.team and int(c.get("walk", 0)) == s.ship_id and float(c.get("dead", 0.0)) <= 0.0)
		if held:
			now = _door_seen.slice(0, 2)
		else:
			_door_seen = []
	if not now.is_empty() and not _clear.is_empty() and not Interior.door_tiles(now[0]).any(func(t): return _clear.has(t)):
		return []
	return now


## The cockpit or reactor on one side of door k, -1 = neither.
static func vital_behind(s: Node, k: Vector4i) -> int:
	if Interior.is_hatch(k):
		return -1
	var out := -1
	for t: Vector3i in Interior.door_tiles(k):
		for i: int in Interior.tiles(s).get(t, []):
			if s.types[i] in Defs.BRAINS:
				return i
			if Defs.family(s.types[i]) == "reactor":
				out = i
	return out


var _foe_near := false   # an enemy in your view: no word on where to sit (and none over their name)
var pointed = null   # guard: the tile the last arrow points at, on your deck
var pointed_part := -1   # guard: the part it points at, -1 for a tile
var arrows_drawn := 0   # guard: arrows on the screen, not only meant
var job_said := ""   # guard: the arrow's words, "" without one


## ": DECK +1, up"
func _stairs(s: Node, deck: int) -> String:
	return ": %s, %s" % [DesignLib.deck_name(deck), "up" if deck > Interior.tile_of(controller._walk_pos).y else "down"]


## The nearest ladder on your deck that leads toward `deck`, null on it.
func _ladder_to(s: Node, deck: int) -> Variant:
	var here: Vector3 = controller._walk_pos
	var my_deck: int = Interior.tile_of(here).y
	if deck == my_deck:
		return null
	var via = null
	var best_d := INF
	for t: Vector3i in Interior.tiles(s):
		var up := 1 if deck > my_deck else -1
		if t.y == my_deck and Interior.has_ladder(s, t, up) and (_reach.is_empty() or _reach.has(t) and _reach.has(t + Vector3i(0, up, 0))):
			var ld: float = Interior.tile_center(t).distance_to(here)
			if ld < best_d:
				best_d = ld
				via = t
	return via


## Aboard a wreck: one arrow to the one thing the TO TAKE IT line names (the
## hot reactor before it), none once it is in reach.
func _wreck_arrow(s: Node, cam: Camera3D) -> void:
	var j := wreck_job(s, controller._walk_pos)
	if not j.is_empty():
		_arrow_to(s, cam, j[0], Keybinds.fmt(j[1]), 1.0, _ladder_to(s, s.cells[j[0]].y), true)


## [part, words] or [].
static func wreck_job(s: Node, here: Vector3) -> Array:
	var i := -1
	var word := ""
	var n := Hulk.needs(s, here)
	if n.is_empty():
		i = Hulk.brain(s)
		word = "COCKPIT: press {man}".replace("COCKPIT", Clarity.brain_word(s))
	elif n[0] == "hot":
		for k in s.types.size():
			if Defs.family(s.types[k]) == "reactor" and s.hp[k] > 0.0:
				i = k
		word = Hulk.source(s) + ": hold {use}"
	elif n[1] >= 0:
		i = n[1]
		word = ("THRUSTER" if n[0] == "thruster" else Clarity.brain_word(s)) + ": hold {fix}"
	elif Interior.work_target(s, here, true) < 0:   # the hull: any part, the nearest
		var best_d := INF
		for k in s.types.size():
			var d: float = Interior.tile_center(s.cells[k]).distance_to(here)
			if not s.ghost[k] and s.hp[k] < s.max_hp[k] * Interior.REPAIRED_FRAC and d < best_d:
				best_d = d
				i = k
		word = "MEND: hold {fix}"
	if i < 0 or Interior.in_reach(s, here, i):
		return []
	var away := Hulk.where(s, i, here)
	return [i, word if away == "" else word.get_slice(":", 0) + ":" + away.replace(" (", " ").replace(")", "")]


## A boarder in a ship with charges: the way to the nearest one. At it, the
## {fix} row says the same, so the arrow goes.
func _charge_arrow(s: Node, cam: Camera3D) -> void:
	if arena.person_stun(multiplayer.get_unique_id()) > 0.0:
		return
	var here: Vector3 = controller._walk_pos
	var pick := -1
	var best := INF
	for i in s.types.size():
		var d := Interior.tile_center(s.cells[i]).distance_to(here)
		if s.types[i] == "charge" and s.hp[i] > 0.0 and d < best:
			best = d
			pick = i
	if pick >= 0 and Interior.work_target(s, here, false) != pick:
		job_said = "CHARGE: go to it"
		_arrow_to(s, cam, pick, job_said, 0.5 + 0.5 * sin(Time.get_ticks_msec() / 200.0), _ladder_to(s, s.cells[pick].y), true)


## R works from one step away: farther off the arrow asks for that step and
## names no key that does nothing yet (QA r27).
static func hazard_word(s: Node, here: Vector3, kind: String, fix: String, part := -1) -> String:
	if kind in ["BROKEN", "LOST"]:
		return "%s: go to it" % kind if part < 0 or not Interior.in_reach(s, here, part) else "%s: hold %s" % [kind, fix]
	if Hazards.at_hand(s, here).get("kind", "") != ("fire" if kind == "FIRE" else "breach"):
		return kind + ": step to it"
	return "%s: hold %s" % [kind, fix]


## The last of their crew is not in sight: the way there (DronesLeft). What saves
## your life goes before it.
var _drone_seen := false   # one was marked last frame
var drone_said := ""       # guard: the arrow's words, "" = no arrow

func _drone_arrow(s: Node, cam: Camera3D) -> void:
	drone_said = ""
	var hud: Control = controller.walk_hud
	if _drone_seen or s.charge_hold > 0.0 or arena.person_stun(multiplayer.get_unique_id()) > 0.0 or hud != null and not hud.air_drawn.is_empty():
		return
	var here: Vector3 = controller._walk_pos
	var way := DronesLeft.last(arena, s, here)
	if way == "":
		return
	var t := Interior.tile_of(DronesLeft.places(arena, s)[0][0])
	var on: Array = Interior.tiles(s).get(t, [])
	if on.is_empty():
		return
	drone_said = way
	_arrow_to(s, cam, on[0], drone_said, 0.5 + 0.5 * sin(_t * 5.0), _ladder_to(s, t.y), true, t)


const FETCH_FROM := 0.5     # share of a system's store under which a battery is fetched
const FETCH_UNTIL := 0.8    # ... and at which the order ends
const FETCH_WAITS := 5.0    # s the order stands while the reactor makes the next one
var _fetch_at := -1.0
var _ready_at := -1.0
var _rounds_at := -1.0


## Does anybody use part i? Not a gun nobody sits at; the pilot's own guns
## also while the pilot is up.
func _used(s: Node, i: int) -> bool:
	return s.seat_of[i] == "helm" or CrewDrones.worked(s, i)


## "SHELLS" or "MISSILES" when a gun somebody uses runs short of them and the
## hold has some, "" = none. Stands until it is well filled, like a battery's.
func _dry_gun(s: Node) -> String:
	var st := Supply.storage()
	if st == null:
		return ""
	var line := FETCH_UNTIL if _rounds_at >= 0.0 and _t - _rounds_at < 1.0 else FETCH_FROM
	var worst := line
	var kind := ""
	for i in s.types.size():
		if s.hp[i] <= 0.0 or i >= s.store_max.size() or s.store_max[i] <= 0.0 or Supply.kind(s.types[i]) != "ammo" or not _used(s, i):
			continue
		var k := Supply.ammo_kind(s.types[i])
		if s.store[i] / s.store_max[i] < worst and st.count(s, k) >= 1.0:
			worst = s.store[i] / s.store_max[i]
			kind = k
	return {"": "", "shell": "SHELLS", "rocket": "MISSILES"}.get(kind, "")


## Your own Outpost with nothing burning, open, broken or fought over.
func calm_base(s: Node) -> bool:
	return s.design.get("base", false) and arena.get("economy") != null and s.fires.is_empty() and s.breaches.is_empty() \
		and not BatteryRun.broken(s) and not BatteryRun.boarded(arena, s) and not ShipSystems.in_fight(s, arena)


func _next_job(s: Node, cam: Camera3D, low_any: bool, pulse: float, reach: Dictionary) -> void:
	if BaseRaid.on(arena, s, controller.my().get("team", -1)):
		return   # no gun reaches them: a row says so, no arrow to a hole
	var here: Vector3 = controller._walk_pos
	var fix := Keybinds.label("fix")
	var layout: Dictionary = Interior.tiles(s)
	# The tutorial hushes jobs its card is not on yet (one instruction at a
	# time): tokens job_fire, job_broken, job_battery, job_seat.
	var quiet: Array = arena.tutorial.step().get("quiet", []) if arena.get("tutorial") != null else []
	var pick := -1
	var pick_spot = null   # a fire's own tile (the arrow points at it)
	var word := ""
	var best_d := INF
	# 1. Fires. 2. Broken: here only what _trouble_arrows leaves out.
	for t: Vector3i in ({} if "job_fire" in quiet else s.fires):
		var col: Array = layout.get(t, [])
		var d := Interior.tile_center(t).distance_to(here)
		if not col.is_empty() and d < best_d and (reach.is_empty() or reach.has(t)) and not _kills(s, t):
			best_d = d
			pick = col[0]
			pick_spot = t
			word = hazard_word(s, here, "FIRE", fix)
	# 2. Broken systems you can fix now.
	if pick < 0 and not "job_broken" in quiet:
		for i in s.types.size():
			if s.hp[i] > 0.0 or Interior.is_structure(s.types[i]) or Defs.family(s.types[i]) == "hull" or not _can_reach(s, i, reach):
				continue
			if s.ghost[i] and not s.part_gone(i):
				continue   # only planned: the yard builds it, nothing broke
			if s.part_gone(i) and s.battle_left > 0.0 or _shut(s, s.cells[i]) or _breaking(s, i):
				continue
			var d := Interior.tile_center(s.cells[i]).distance_to(here)
			if d < best_d:
				best_d = d
				pick = i
				word = hazard_word(s, here, "LOST" if s.part_gone(i) else "BROKEN", fix, i)   # one word per state (vision rebuild ruling)
	# Your own Outpost with nothing wrong: its crew sits and carries. You woke
	# here to take a ship, the first row says how (vision, 28 Dec).
	if pick < 0 and calm_base(s):
		return
	# 3. Systems running low: fetch a battery at the reactor.
	if pick < 0 and low_any and not "job_battery" in quiet:
		for i in s.types.size():
			if Defs.MODULES.get(s.types[i], {}).has("power_out") and s.hp[i] > 0.0 and _can_reach(s, i, reach) and not _shut(s, s.cells[i]) \
					and (Supply.battery_ready(s, i) or _t - _ready_at < FETCH_WAITS and _ready_at >= 0.0):   # no order to fetch what is not there
				if Supply.battery_ready(s, i):
					_ready_at = _t
				_fetch_at = _t
				var d := Interior.tile_center(s.cells[i]).distance_to(here)
				if d < best_d:
					best_d = d
					pick = i
					# A key only where it works at once (QA's played round: the
					# cap stood there from two rooms away).
					word = Keybinds.fmt("TAKE A BATTERY: hold {use}") if Interior.in_reach(s, here, i) else "TO THE %s: take a battery" % Interior.source_word(s.types[i])
	# Everything is empty and the reactor makes the first: wait for it there, and know where it goes.
	var secs := dry_secs(s) if pick < 0 and low_any and not "job_battery" in quiet else -1
	if secs >= 0:
		for i in s.types.size():
			if Defs.MODULES.get(s.types[i], {}).has("power_out") and s.hp[i] > 0.0 and _can_reach(s, i, reach) and not _shut(s, s.cells[i]):
				var d := Interior.tile_center(s.cells[i]).distance_to(here)
				if d < best_d:
					best_d = d
					pick = i
		if pick >= 0:
			var to := BatteryRun.goal(s, Interior.tile_center(s.cells[pick]), self)
			word = "%s: a battery in %d s" % ["WAIT HERE" if Interior.in_reach(s, here, pick) else "TO THE " + Interior.source_word(s.types[pick]), maxi(1, secs)]
			if to >= 0:
				word += ", %s first" % (SeatSwap.place(s, s.seat_of[to]) if s.seat_of[to] != "" and s.seat_of[to] != "helm" else "the " + (SeatSwap.place(s, "helm") if s.seat_of[to] == "helm" else Interior.place_name(s.types[to])))
	# A gun somebody fires is short of rounds: from the hold. What the ship bar
	# marks is what the arrow wants (QA: it said "TO GUN 1" beside LOW MISSILES).
	var dry := _dry_gun(s) if CrewDrones.on(s) and not "job_battery" in quiet and not low_any else ""
	if dry != "" and pick < 0:
		_rounds_at = _t
		for i in s.types.size():
			if Defs.family(s.types[i]) == "cargo" and s.hp[i] > 0.0 and _can_reach(s, i, reach) and not _shut(s, s.cells[i]):
				var d := Interior.tile_center(s.cells[i]).distance_to(here)
				if d < best_d:
					best_d = d
					pick = i
					word = Keybinds.fmt("TAKE %s: hold {use}") % dry if Interior.in_reach(s, here, i) else "TO THE STORAGE: take %s" % dry
	# 4. A free station.
	if pick < 0 and not PodSight.on and not "job_seat" in quiet and not _foe_near and not Clarity.sheet_no_marks:
		for i in s.types.size():
			var st: String = "helm" if s.types[i] in Defs.BRAINS else s.seat_of[i]
			if st == "" or s.hp[i] <= 0.0 or i != Interior.seat_part(s, st) or not st in s.seats() or arena.seat_taken(s.ship_id, st) or not _can_reach(s, i, reach) or _shut(s, s.cells[i]):
				continue
			var bot: bool = st in arena.drone_seats(s) and not s.bot_out.has(st)
			if bot and st == "helm" and s.design.get("base", false):
				continue   # a crewmate sits there, and it fires nothing (vision, 29 Dec)
			if not bot and st != "helm" and (st in s.crew_jobs or CrewDrones.GONE + st in s.crew_jobs):
				bot = true   # a hired crewmate is on the way there, or comes back to it: it would turn round (QA, 29 Dec)
			if bot and s.store_max[i] > 0.0 and s.store[i] <= 0.05:
				continue   # nobody takes a seat without power from a crewmate (vision, 30 Dec)
			if bot and weak:
				continue   # what a crewmate holds is no order for who is weak (vision, 30 Dec)
			var d := Interior.tile_center(s.cells[i]).distance_to(here) + (1000.0 if bot else 0.0)   # an empty one first
			if st == "control" and ControlLinks.guns_at(s, st).is_empty():
				d += 500.0   # it locks doors and fires nothing: a gun nobody sits at goes before it
			if d < best_d:
				best_d = d
				pick = i
				# It names the place and no key: from here F does something else
				# (vision 24 Dec: "FLY THE SHIP: F" stood beside a gun).
				word = "TO THE COMMAND SEAT" if st == "helm" and s.design.get("base", false) else "TO THE %s: fly the ship" % SeatSwap.place(s, st) if st == "helm" else "TO %s: free station" % SeatSwap.place(s, st)
				if bot:
					word = "TO %s%s: take over from the %s" % ["THE " if st == "helm" else "", SeatSwap.place(s, st), CrewDrones.word(s)]
	# Standing at that station already: its bracket carries the key and the
	# prompt row says the words; an arrow on your own head only stacks on
	# your health tag (vision, no-air still: three things on one figure).
	if pick >= 0 and word.begins_with("TO ") and int(keys.get("man", -1)) == pick:
		pick = -1
	if pick >= 0:
		# On another deck the way there is the ladder, not a place behind the ceiling.
		var deck: int = pick_spot.y if pick_spot != null else s.cells[pick].y
		if deck != Interior.tile_of(here).y:
			word = word.get_slice(":", 0) + _stairs(s, deck)
		job_said = word
		job_part = pick
		_arrow_to(s, cam, pick, word, pulse, _ladder_to(s, deck), deck != Interior.tile_of(here).y, pick_spot)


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


## The door, fire, hole or probe R would act on lights up like the machines do
## (vision 24 Dec: before the hold; two doors in reach can have one name).
var _door_top := INF       # the upper edge of the frame round a door you stand at, INF = none
var _door_x := Vector2.ZERO


## Where the bar over your head goes: over the frame of the door you stand at,
## never inside it (vision, 24 Dec).
func _over_head(p: Vector2) -> Vector2:
	if _door_top == INF or p.x < _door_x.x - 75.0 or p.x > _door_x.y + 75.0 or p.y < _door_top - 12.0 or p.y - _door_top > 130.0:
		return p
	return Vector2(p.x, _door_top - 16.0)


func _fix_light(s: Node, cam: Camera3D) -> void:
	if not keys.has("fix_at"):
		return
	var j: Array = keys.fix_at
	var ring := []
	if j[0] == "door" and not Interior.is_hatch(j[1]):
		var mid := Interior.door_mid(j[1])
		var ts: Array = Interior.door_tiles(j[1])
		var side: Vector3 = Vector3(ts[1] - ts[0]).cross(Vector3.UP) * (Interior.TILE * 0.36)
		var up := Vector3(0, Interior.WALL_H, 0)
		ring = [mid - side, mid - side + up, mid + side + up, mid + side]
	else:
		var t: Vector3i = Vector3i(j[1].x, j[1].y, j[1].z) if j[0] == "door" else s.hacks[j[1]][0] if j[0] == "probe" else j[1]
		var c := Vector3(t.x * Interior.TILE, Interior.floor_y(t.y) + 0.04, t.z * Interior.TILE)
		var r := Interior.TILE * 0.42
		ring = [c + Vector3(-r, 0, -r), c + Vector3(r, 0, -r), c + Vector3(r, 0, r), c + Vector3(-r, 0, r)]
	var pts := PackedVector2Array()
	for q: Vector3 in ring:
		var w: Vector3 = s.interior.global_transform * q
		if cam.is_position_behind(w):
			return
		pts.append(cam.unproject_position(w))
	if j[0] == "door" and not Interior.is_hatch(j[1]):
		var box := Rect2(pts[0], Vector2.ZERO)
		for q in pts:
			box = box.expand(q)
		_door_top = box.position.y
		_door_x = Vector2(box.position.x, box.end.x)
	# It lies on the door, behind your own figure and the health tag over it:
	# a frame drawn over both read as framing you (vision, r1).
	var head: Vector3 = s.interior.global_transform * (controller._walk_pos + Vector3(0, 1.25, 0))
	var hp := cam.unproject_position(head)
	var you := PackedVector2Array()   # the figure, round
	for k in 24:
		you.append(hp + Vector2(0, 80.0) + Vector2(52.0, 74.0) * Vector2.from_angle(TAU * k / 24.0))
	var hide := [you]
	if _over_head(hp) == hp:
		hide.append(PackedVector2Array([hp + Vector2(-84, -46), hp + Vector2(84, -46), hp + Vector2(84, 0), hp + Vector2(-84, 0)]))
	var faces := [pts]
	pts = pts.duplicate()
	pts.append(pts[0])
	var lines := [pts]
	if not cam.is_position_behind(head):
		for box: PackedVector2Array in hide:
			var next := []
			for l in lines:
				next.append_array(Geometry2D.clip_polyline_with_polygon(l, box))
			lines = next
			next = []
			for f in faces:
				var got := Geometry2D.clip_polygons(f, box)
				if not got.any(func(q): return Geometry2D.is_polygon_clockwise(q)):   # a hole in it: no light, the frame is enough
					next.append_array(got)
			faces = next
	for f: PackedVector2Array in faces:
		if j[0] == "door" and f.size() >= 3 and not Geometry2D.triangulate_polygon(f).is_empty():
			draw_colored_polygon(f, Color(1, 1, 1, 0.3))
	for l: PackedVector2Array in lines:
		draw_polyline(l, Color(0, 0, 0, 0.85), 6.0, true)
	for l: PackedVector2Array in lines:
		draw_polyline(l, Color(1, 1, 1, 0.9), 3.0, true)


## Brackets on the machine a key would act on (FTL's "what happens if I press
## it"); which key does what stands in the rows below (vision, 24 Dec: bare
## caps on the floor said nothing).
func _key_brackets(s: Node, cam: Camera3D) -> void:
	var done := {}
	for k in ["man", "use", "fix"]:
		var i: int = keys.get(k, -1)
		if i < 0 or i >= s.types.size():
			continue
		# A part lost in battle cannot be rebuilt until it is calm: no
		# bracket and no key on a hole (QA r11: an empty [R] over nothing).
		if k == "fix" and s.part_gone(i) and s.battle_left > 0.0:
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
	_placed.append(box)   # no way there lies under it
	_racks.append(box)
	_scene_arrows.append(box)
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
	var col := Clarity.wear(f)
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
## How far a floor arrow over screen point p must rise so its whole bounce
## clears every HUD block (key rows, panels), or -1 when 48 px is not enough.
static func arrow_lift(p: Vector2) -> float:
	for up: float in [0.0, 8.0, 16.0, 24.0, 32.0, 40.0, 48.0]:
		if not Clarity.under_hud(Rect2(p + Vector2(-16, -12.0 - 37.0 - 6.0 - up), Vector2(32, 37.0 + 12.0 + 3.0)).grow(3.0)):
			return up
	return -1.0


## The lower edge of the notice at the top, 0 = none: an arrow and its words
## stand under it, never on it (QA r28: both unreadable, with 8 s to go).
static func _notice_end() -> float:
	return Clarity.notice_now().end.y if Clarity.notice_now().size.x > 0.0 else 0.0


const BESIDE := 3.0   # m: this near an arrow at the edge would point past it


## Close to you an arrow from above would stand on your own figure: it comes
## from the far side and touches the thing. False = no room for it there.
func _side_arrow(p: Vector2, figure: Rect2, word: String, wpos: Vector3) -> bool:
	var out := 1.0 if p.x >= figure.get_center().x else -1.0
	var tip := Vector2(maxf(p.x + 6.0, figure.end.x + 6.0) if out > 0.0 else minf(p.x - 6.0, figure.position.x - 6.0), p.y)
	if absf(tip.x - p.x) > 70.0:
		return false
	var lw := _cap_width(word, 16)
	var box := Rect2(minf(tip.x, tip.x + out * (lw + 62.0)), tip.y - 15.0, lw + 62.0, 30.0)
	if Clarity.under_hud(box) or Clarity.notice_now().intersects(box.grow(4.0)) or not get_viewport_rect().encloses(box) or (_edge_used + _scene_arrows).any(func(u: Rect2): return u.intersects(box)):
		return false
	var o := Vector2(out, 0)
	var u := Vector2(0, 1)
	var x := tip + o * (4.0 + 4.0 * sin(_t * 7.0))
	var pts := PackedVector2Array([x, x + o * 18.0 + u * 13.0, x + o * 18.0 + u * 5.0, x + o * 34.0 + u * 5.0, x + o * 34.0 - u * 5.0, x + o * 18.0 - u * 5.0, x + o * 18.0 - u * 13.0])
	var rim := pts.duplicate()
	rim.append(x)
	_placed.append(Rect2(minf(tip.x, tip.x + out * 44.0), tip.y - 14.0, 44.0, 28.0))
	_scene_arrows.append(box)
	Clarity.add_mark(box)
	Clarity.add_pointer(wpos, box)
	_label(Vector2(tip.x + out * (56.0 + lw / 2.0), tip.y + 6.0), word, 16, WANT, 3, false, func():
		draw_polyline(rim, Color(0, 0, 0, 0.95), 6.0, true)
		draw_colored_polygon(pts, WANT)
		draw_polyline(rim, Color.BLACK, 1.5, true)
		arrows_drawn += 1)
	return true


func _arrow_to(s: Node, cam: Camera3D, i: int, word: String, pulse: float, via = null, via_strict := false, spot = null) -> void:
	var p = _anchor(s, cam, maxi(i, 0), 2.6)
	var wpos: Vector3 = s.global_transform * s.cell_pos(maxi(i, 0))   # a boarder is no part: `spot` says where
	var way_deck: int = spot.y if spot is Vector3i else (Interior.tile_of(spot).y if spot is Vector3 else s.cells[maxi(i, 0)].y)
	# Never through a ceiling or a floor (vision, 25 Dec): no ladder, no arrow.
	if via == null and way_deck != Interior.tile_of(controller._walk_pos).y:
		return
	pointed = via if via != null else (spot if spot is Vector3i else (Interior.tile_of(spot) if spot is Vector3 else s.cells[maxi(i, 0)]))
	pointed_part = maxi(i, 0) if via == null and spot == null else -1
	if WayLine.on:
		_way_line(s, cam)
	if spot != null:
		# Standing on it: your HOLD R row and head tag say it already; an
		# arrow here would land on your own body (vision: one thing, once).
		if spot is Vector3i and Interior.tile_of(controller._walk_pos) == spot:
			return
		# A tile trouble (fire, hull breach): the tip sits just above the
		# tile's floor, on the flames or the hole.
		wpos = s.interior.global_transform * ((Interior.tile_center(spot) if spot is Vector3i else spot) + Vector3(0, 0.9 - Interior.BODY_Y, 0))
		p = null if cam.is_position_behind(wpos) else cam.unproject_position(wpos)
	if via != null:
		# Trouble on another deck: point at the ladder that leads there.
		# The ladder stands in a corner of its tile: the tip is over it, not
		# high in the middle of the room.
		var foot := RoomSeal.ladder_at(s, via, via + Vector3i(0, 1 if way_deck > via.y else -1, 0))
		wpos = s.interior.global_transform * (foot + Vector3(0, 0.9 - Interior.BODY_Y, 0))
		p = null if cam.is_position_behind(wpos) else cam.unproject_position(wpos)
	var vs := get_viewport_rect().size
	# The right column (OUTSIDE inset, status lines) covers the screen edge
	# there: arrows and their words stay left of it (QA r2).
	var free := Rect2(Vector2(40, 40), Vector2(vs.x - 40.0 - RIGHT_COLUMN, vs.y - 80.0))
	var inside := p != null and free.has_point(p)
	# Far beyond you and behind your own figure: an arrow on your head says
	# "you" (played round, 24 Dec). The one at the edge says "that way".
	var you: Vector3 = s.interior.global_transform * (controller._walk_pos + Vector3(0, 0.9 - Interior.BODY_Y, 0))
	var ahead := Vector2.ZERO   # then: the way from your feet to it, not from the middle of the screen
	var figure := _own_figure(s, cam)
	var half := _cap_width(word, 16) / 2.0 + 8.0
	var piece := Rect2(p + Vector2(-half, -86), Vector2(half * 2.0, 80)) if p != null else Rect2()
	if inside and figure.intersects(piece):
		var up := s.interior.global_basis.y.normalized() as Vector3
		var flat := (wpos - you) - up * up.dot(wpos - you)
		if flat.length() < 0.8 and via == null:
			return   # at your feet: the key row has it
		if flat.length() < BESIDE and _side_arrow(p, figure, word, wpos):
			return
		inside = false
	if not inside and ahead == Vector2.ZERO and p != null and figure.intersects(piece):
		ahead = (cam.unproject_position(wpos + s.interior.global_basis.y * s.interior.global_basis.y.normalized().dot(you - wpos)) - cam.unproject_position(you)).normalized()
	# On screen but under a panel is not on screen: it gets an edge arrow.
	if inside and via_strict and Clarity.under_hud(Rect2(p + Vector2(-16, -56), Vector2(32, 56))):
		inside = false
	# A floor arrow never touches a key row or a panel (crew's breach still,
	# QA r16): it rises (still pointing down at its spot) until its whole
	# bounce is clear; with no room in 48 px it becomes an edge arrow.
	var lift := 0.0
	if inside:
		lift = arrow_lift(p)
		inside = lift >= 0.0 and p.y - lift > maxf(88.0, _notice_end() + 68.0)   # else its words stand over the top edge, and the arrow goes with them
	if inside:
		var tip: Vector2 = p + Vector2(0, -18.0 - lift + 6.0 * sin(_t * 7.0))
		var pts := PackedVector2Array([tip, tip + Vector2(-13, -18), tip + Vector2(-5, -18), tip + Vector2(-5, -34), tip + Vector2(5, -34), tip + Vector2(5, -18), tip + Vector2(13, -18)])
		# Thick dark rim first: it must hold against flames (vision v15).
		var rim := pts.duplicate()
		rim.append(tip)
		_placed.append(Rect2(tip + Vector2(-16, -37), Vector2(32, 40)))   # words keep off arrows too
		# The arrow is drawn only with its words: a mark whose label was
		# dropped (no free spot) goes with it (vision, scars rollout).
		_scene_arrows.append(Rect2(tip + Vector2(-_cap_width(word, 16) / 2.0 - 8.0, -62.0), Vector2(_cap_width(word, 16) + 16.0, 66.0)))
		_label(tip + Vector2(0, -40.0), word, 16, WANT, 3, false, func():
			draw_polyline(rim, Color(0, 0, 0, 0.95), 6.0, true)
			draw_colored_polygon(pts, WANT)
			draw_polyline(rim, Color.BLACK, 1.5, true)
			arrows_drawn += 1, false, false, true)
		# Name tags over seated figures give way to this prompt (vision r3).
		var ww := _cap_width(word, 16) + 16.0
		Clarity.add_mark(Rect2(tip + Vector2(-ww / 2.0, -62.0), Vector2(ww, 66.0)))
		Clarity.add_pointer(wpos, Rect2(tip + Vector2(-ww / 2.0, -62.0), Vector2(ww, 66.0)))   # one arrow per thing
	elif _way_end != Vector2.INF and free.has_point(_way_end - Vector2(0, 30)):
		# The goal is out of the picture or behind walls: the way on the floor leads there, and
		# its words stand over its far end. No second arrow that points through the wall.
		_label(_way_end + Vector2(0, -26), word, 16, WANT, 3, false, func(): arrows_drawn += 1, false, true, true)
		Clarity.add_pointer(wpos, Rect2(_way_end + Vector2(-_cap_width(word, 16) / 2.0 - 8.0, -46), Vector2(_cap_width(word, 16) + 16.0, 28)))
	else:
		var w: Vector3 = wpos
		var sp := cam.unproject_position(w)
		if cam.is_position_behind(w):
			sp = vs - sp
		var c := vs / 2.0
		var d := (sp - c).normalized() if ahead == Vector2.ZERO else ahead
		var at := c + d * minf(vs.x, vs.y) * 0.42
		at.x = minf(at.x, free.end.x - 60.0)
		# An edge arrow whose word lies under a panel or a key row says
		# nothing: it steps inward and sideways until arrow and word stand
		# free, also of the other edge arrows. It keeps its true direction.
		var lw: float = _cap_width(word, 14)
		# The word sits behind the arrow, clear of it (it overlapped the
		# triangle once the arrow drew after its word).
		var back: float = 22.0 + absf(d.x) * (lw * 0.5 + 8.0) + absf(d.y) * 10.0
		var side := d.orthogonal()
		# The words stand behind the arrow; long ones that find no room there, over or
		# under it (QA, 29 Dec: they stood 230 px away from an arrow under a lesson's card).
		var words := -d * back
		var done := false
		for put: Vector2 in [words, Vector2(0, -38), Vector2(0, 38)]:
			for rad: float in [0.42, 0.34, 0.26, 0.18]:
				for slip: float in [0.0, 70.0, -70.0, 140.0, -140.0]:
					var a2 := c + d * minf(vs.x, vs.y) * rad + side * slip
					a2.x = minf(a2.x, free.end.x - 60.0)
					# Where arrow and word really stand (it was tested 22 px behind
					# the tip, and a slanting arrow's word touched the notice).
					var rr := Rect2(a2 + put + Vector2(-lw * 0.5 - 6.0, -12.0), Vector2(lw + 12.0, 24.0)).merge(Rect2(a2 - Vector2(24, 24), Vector2(48, 48)))
					var bad: bool = Clarity.card_rect().intersects(rr) or Clarity.under_hud(rr) or Clarity.notice_now().intersects(rr.grow(4.0)) or not Rect2(Vector2.ZERO, vs).encloses(rr)
					for u: Rect2 in _edge_used + _scene_arrows + [figure]:
						bad = bad or u.intersects(rr)
					if not bad:
						at = a2
						words = put
						_edge_used.append(rr)
						done = true
						break
				if done:
					break
			if done:
				break
		var o := d.orthogonal()
		# Long and narrow, base set back: a squat triangle read as pointing
		# down when it pointed up-left (stills, 18 Dec).
		var tri := PackedVector2Array([at + d * 24.0, at - d * 6.0 + o * 9.0, at - d * 6.0 - o * 9.0])
		var trim := tri.duplicate()
		trim.append(at + d * 24.0)
		# The arrow's own box is taken first: no word (its own included, when
		# it steps aside) is ever drawn under an arrow (vision, fire-spread r1).
		_placed.append(Rect2(tri[0], Vector2.ZERO).expand(tri[1]).expand(tri[2]).grow(3.0))
		Clarity.add_pointer(wpos, Rect2(tri[0], Vector2.ZERO).expand(tri[1]).expand(tri[2]).grow(3.0).merge(Rect2(at + words + Vector2(-lw * 0.5 - 4.0, -12.0), Vector2(lw + 8.0, 22.0))))
		_label(at + words + Vector2(0, 5), word, 14, WANT, 3, false, func():
			draw_polyline(trim, Color(0, 0, 0, 0.95), 6.0, true)
			draw_colored_polygon(tri, Color(WANT, 0.6 + 0.4 * pulse))
			draw_polyline(trim, Color.BLACK, 1.5, true)
			arrows_drawn += 1)


## The way there on the floor (WayLine): each mark lies flat, a dark rim round it.
func _way_line(s: Node, cam: Camera3D) -> void:
	var way := WayLine.look(s, controller._walk_pos, pointed, pointed_part, _t, _bars(s, pointed))
	way_metres = WayLine.metres(way)
	_way_end = Vector2.INF
	if way_metres < WayLine.LEAST:
		return
	way_drawn = true
	var xf: Transform3D = s.interior.global_transform
	var marks := WayLine.marks(way)
	for k in marks.size():
		var at: Vector3 = marks[k][0] + Vector3(0, 0.06 - Interior.BODY_Y, 0)
		var d: Vector3 = marks[k][1]
		var o := d.cross(Vector3.UP)
		var pts := PackedVector2Array()
		var behind := false
		for q: Vector3 in [d * 0.26, o * 0.27 - d * 0.10, o * 0.27 - d * 0.28, d * 0.08, -o * 0.27 - d * 0.28, -o * 0.27 - d * 0.10]:
			var w := xf * (at + q)
			behind = behind or cam.is_position_behind(w)
			pts.append(cam.unproject_position(w))
		if behind or absf(_area(pts)) < 4.0:
			continue
		var run := 0.8 + 0.2 * maxf(0.0, cos(TAU * (_t * 0.9 - k * 0.16)))   # the light runs along it, away from you
		var rim := pts.duplicate()
		rim.append(pts[0])
		draw_polyline(rim, Color(0, 0, 0, 0.95), 6.0, true)
		draw_colored_polygon(pts, Color(WANT, run))
		var mid := cam.unproject_position(xf * at)
		if get_viewport_rect().grow(-50.0).has_point(mid) and mid.y > 130.0 and not Clarity.under_hud(Rect2(mid - Vector2(60, 50), Vector2(120, 60))):
			_way_end = mid


static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += p[i].cross(p[(i + 1) % p.size()])
	return a * 0.5


var _way_end := Vector2.INF   # px: the farthest mark in the free part of the picture
var way_drawn := false   # this frame
var way_metres := 0.0   # guard: how long the way to the job is


## Over your head: the bar of what you are holding a key for.
## Rings at doors on your deck: a boarder breaking one (both sides see how
## long it holds), your own LOCKED door letting you through, the lock key held.
func _door_rings(s: Node, cam: Camera3D) -> void:
	var deck: int = Interior.tile_of(controller._walk_pos).y
	var mine: Array = controller.door_ring(s)
	if not mine.is_empty():
		_ring(s, cam, mine[0], mine[1], Color("fffbe8"), "")
	for k: Vector4i in s.door_work:
		var w: Array = s.door_work[k]
		if w[1] and k.y == deck:
			var f: float = float(w[0]) / 100.0
			# Whoever breaks it reads the time on their own bar, once.
			_ring(s, cam, k, f, Color("d55e00"), "" if action.has("secs") else "BREAKS IN %d s" % RoomAlarm.secs(s, k), RoomAlarm.swell(arena, k))


## A Lanius of yours is in a room: said over each way in, before you walk in
## (vision, 23 Dec). Not to a Lanius, and only near enough to matter.
func _air_warnings(s: Node, cam: Camera3D) -> void:
	var me: Dictionary = controller.my()
	if Skill.race(me).has("airless"):
		return
	var at: Vector3i = Interior.tile_of(controller._walk_pos)
	var bad := Skill.breathless(arena, s, int(me.get("team", -1)))
	for part: int in bad:
		if part in Interior.tiles(s).get(at, []):
			continue   # the head tag says it now
		for w: Array in RoomSeal.ways(s, part):
			var mid: Vector3 = Interior.door_mid(Interior.door_key(w[0], w[1]))
			if w[0].y != at.y or mid.distance_to(controller._walk_pos) > 9.0:
				continue
			var spot: Vector3 = s.interior.global_transform * (mid + Vector3(0, 1.3, 0))
			if not cam.is_position_behind(spot):
				_label(cam.unproject_position(spot), "NO AIR: %s (Lanius)" % str(bad[part]).to_upper(), 16, Color("ffc46b"), 5)


## A room a Crystal closed: the count over each way in on your deck.
func _seal_rings(s: Node, cam: Camera3D) -> void:
	var at: Vector3i = Interior.tile_of(controller._walk_pos)
	for part: int in s.seal_left:
		if s.sealed.get(at, -1) == part:
			continue   # inside: the line at the bottom says it
		var left: float = s.seal_left[part]
		for w: Array in RoomSeal.ways(s, part):
			if w[0].y == at.y:
				_ring(s, cam, Interior.door_key(w[0], w[1]), left / RoomSeal.SECS, DoorMark.CRYSTAL, "CRYSTAL WALL %d s" % ceili(left))
		for w: Array in RoomSeal.ladders(s, part):
			if w[1].y == at.y:
				_ring_at(s, cam, RoomSeal.ladder_at(s, w[1], w[0]), left / RoomSeal.SECS, DoorMark.CRYSTAL, "CRYSTAL WALL %d s" % ceili(left))


func _ring(s: Node, cam: Camera3D, k: Vector4i, f: float, col: Color, words: String, swell := -1.0) -> void:
	_ring_at(s, cam, Interior.door_mid(k), f, col, words, swell)


## `foot`: the spot on the floor it stands over, in the ship.
func _ring_at(s: Node, cam: Camera3D, foot: Vector3, f: float, col: Color, words: String, swell := -1.0) -> void:
	var w: Vector3 = s.interior.global_transform * (foot + Vector3(0, 1.3, 0))
	if cam.is_position_behind(w):
		return
	var p := cam.unproject_position(w)
	draw_circle(p, 19.0, DIM)
	draw_arc(p, 14.0, 0.0, TAU, 32, Color(1, 1, 1, 0.25), 5.0, true)
	draw_arc(p, 14.0, -PI / 2.0, -PI / 2.0 + TAU * clampf(f, 0.0, 1.0), 32, col, 5.0, true)
	if swell >= 0.0:
		draw_arc(p, 18.5, 0.0, TAU, 32, Color(col, swell), 2.5, true)   # the blows you hear
	_placed.append(Rect2(p - Vector2(20, 20), Vector2(40, 40)))
	if words != "":
		_label(p + Vector2(0, -24.0), words, 16, Color.WHITE, 5)


func _action_bar(s: Node, cam: Camera3D) -> void:
	if action.is_empty():
		return
	var inside: Node3D = s.interior
	var w: Vector3 = inside.global_transform * (controller._walk_pos + Vector3(0, 1.25, 0))
	if cam.is_position_behind(w):
		return
	if controller.walk_hud != null and controller.walk_hud.dying_now():
		return   # one bar, your life (QA r29), and one thing to read: get out
	var p := _over_head(cam.unproject_position(w))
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
	job_words = Vector2(p.x, r.position.y - 11.0)
	_label(job_words, ("%s  %d s" % [action.label, ceili(action.secs)]) if action.has("secs") else "%s  %d %%" % [action.label, roundi(f * 100.0)], 16, Color.WHITE, 6)


## Your health over your head (vision r4: impossible to miss). Shown when
## hurt, in danger, or aboard an enemy ship; bar in the health ramp
## (Clarity.wear), frame pulsing when low or in fire/thin air.
## Below LOW_HEALTH a one-time notice says what to do (per life).
const LOW_HEALTH := 0.35
var _low_told := false


static func health_col(f: float) -> Color:
	return Clarity.wear(f)


const OVER_JOB := 52.0   # px your health bar stands over a job's bar, whose words lie between
var job_moved := 0.0   # guard: px the words had to step aside
var job_words := Vector2.ZERO   # guard: where the words of the job's bar want to stand
const HIT_SHOWS := 2.0   # s your health stands big again after a hit
var _hp_last := 1.0
var _hit_at := -99.0
var health_thin := Rect2()   # guard: your health as a line under a job's bar, last frame
var bar_named := Rect2()   # guard: the bar and its word last frame, while they warn


## What to do at low health, as it is now.
func _low_words(s: Node, boarding: bool, bad_room: bool) -> String:
	if boarding:
		return "LOW HEALTH: get behind a wall or a closed door"
	if bad_room and Hazards.refuge(s, controller._walk_pos) == null:   # nowhere to go: the plate's own order, not another (film, 29 Dec)
		return "LOW HEALTH: put out the fire" if s.fires.has(Interior.tile_of(controller._walk_pos)) else "LOW HEALTH: seal the hull breach" if not s.breaches.is_empty() else "LOW HEALTH: no room has air"
	if bad_room:
		return "LOW HEALTH: get out of this room"   # no cause: the room changes under it; the plate names it
	if CrewLine.boarded(arena, s):
		return "LOW HEALTH: get away from the boarders"
	for i in s.types.size():
		if Defs.family(s.types[i]) == "medbay" and s.hp[i] > 0.0 and not s.ghost[i]:
			return "LOW HEALTH: the MEDBAY heals you, fly first" if job_said.ends_with("fly the ship") else "LOW HEALTH: the MEDBAY heals you, the fire first" if way_fire >= 0 and job_part == way_fire else "LOW HEALTH: stand in the MEDBAY to heal"
	return "LOW HEALTH: stay out of the fight"


func _danger(s: Node, cam: Camera3D, me: Dictionary) -> void:
	bar_named = Rect2()
	health_thin = Rect2()
	var here: Vector3 = controller._walk_pos
	var t := Interior.tile_of(here)
	var fire: bool = s.fires.has(t)
	var thin: bool = not Skill.race(me).has("airless") and s.air.get(t, 100.0) < Hazards.O2_DANGER and not (s.wreck >= 0.0 and Hulk.suit(me) > 0.0) \
		and not Hazards.breath(s, t, me).back   # air comes and nothing takes it: it hurts nobody, and the tag said NO AIR beside "this room is safe"
	var hp: float = clampf(float(me.get("hp", Skill.top_hp(me))) / Skill.top_hp(me), 0.0, 1.0)
	var boarding: bool = s.team != me.get("team", -1)
	var low: bool = hp < LOW_HEALTH
	if hp < _hp_last - 0.005:
		_hit_at = _t
	_hp_last = hp
	# No number in the words: they stand for seconds, the bar over the head has it.
	var said: String = controller.plates.now.get("text", "")
	if not low:
		_low_told = false
	else:
		var words := _low_words(s, boarding, fire or thin)
		if not _low_told:
			_low_told = true
			controller._show_notice(words)
		elif said.begins_with("LOW HEALTH") and said != words:   # the boarder is dead, the room burns: the cure has changed
			controller.plates.now.text = words
			controller._stand_notice()
	if not fire and not thin and hp >= 0.999:   # also aboard theirs: the bar at the top left says it is full (vision, 28 Dec)
		return
	var w: Vector3 = s.interior.global_transform * (here + Vector3(0, 1.25, 0))
	if cam.is_position_behind(w):
		return
	var p := _over_head(cam.unproject_position(w)) + Vector2(0, -OVER_JOB if not action.is_empty() else 0.0)
	# While you work the job's bar is the thing to read: your health is a line
	# under it, big again when you are hit or it is low (vision, 24 Dec).
	if not action.is_empty() and not fire and not thin and not low and _t - _hit_at > HIT_SHOWS:
		health_thin = Rect2(p.x - 75.0, p.y + OVER_JOB + 10.0, 150.0, 4.0)
		draw_rect(health_thin.grow(2.0), Color(0, 0, 0, 0.9))
		draw_rect(Rect2(health_thin.position, Vector2(150.0 * hp, 4.0)), health_col(hp))
		_placed.append(health_thin.grow(2.0))
		return
	var pulse := 0.55 + 0.45 * sin(_t * (10.0 if low else 8.0))
	var col: Color = Color("ff9a1f") if fire else (Color("7fd0ff") if thin else Color("fffbe8"))
	var bw := 150.0
	var r := Rect2(p.x - bw / 2.0, p.y - 6.0, bw, 12.0)
	# The big plate says the word already: only the bar stays, right under it
	# and named at its side, never cut by it (vision, 24 Dec).
	var hud: Control = controller.walk_hud
	var under := false
	if hud != null and hud.visible and not hud.air_drawn.is_empty():
		var big: Rect2 = get_global_transform_with_canvas().affine_inverse() * (hud.get_global_transform_with_canvas() * (hud.air_drawn[2] as Rect2).merge(hud.seed_row if hud.seed_row.has_area() else hud.air_drawn[2]))
		under = big.intersects(Rect2(r.position - Vector2(80.0, 32.0), Vector2(bw + 80.0, 52.0)))
		if under:
			r.position.y = maxf(r.position.y, big.end.y + 13.0)
	draw_rect(r.grow(3.0), DIM)
	draw_rect(Rect2(r.position, Vector2(bw * hp, r.size.y)), health_col(hp))
	# Quarter ticks: the amount reads without the number.
	for q in [0.25, 0.5, 0.75]:
		draw_line(Vector2(r.position.x + bw * q, r.position.y), Vector2(r.position.x + bw * q, r.end.y), Color(0, 0, 0, 0.5), 1.0)
	own_bar = r.grow(3.0)
	var foe_near := not FoeWords.said.is_empty() and FoeWords.said.any(func(f): return f[3])
	if foe_near and not under:
		# With an enemy's word in sight the bar says whose it is (critic, 30 Dec: under
		# RED CREW it read as that one's health).
		var yw := _font.get_string_size("YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var yp := Rect2(r.position.x - yw - 18.0, r.position.y - 4.0, yw + 12.0, 20.0)
		draw_rect(yp, Color(0.02, 0.025, 0.035, 0.86))
		_placed.append(yp)
		_label(yp.position + Vector2(yp.size.x / 2.0, 15.0), "YOU", 14, Color.WHITE, 6, true)
		own_bar = own_bar.merge(yp)
	var alarm: bool = fire or thin or low
	var edge: Color = col if (fire or thin) else (Color("d55e00") if low else EDGE)
	draw_rect(r.grow(3.0), Color(edge, 0.5 + 0.5 * pulse) if alarm else edge, false, 3.0 if alarm else 1.5)
	if low:
		draw_rect(r.grow(7.0), Color(0, 0, 0, 0.6 * pulse), false, 2.0)
	_placed.append(r.grow(alarm and 7.0 or 3.0))
	# Same word as the room chip: NO AIR only below 5 %, else LOW AIR. Numbers
	# only on Tab (clarity: none in the default view, as hull %).
	var word := "BURNING" if fire else (("NO AIR" if float(s.air.get(t, 100.0)) < 5.0 else "LOW AIR") if thin else ("HEALING" if hp < 0.999 and arena._medbay_heal_at(s, here) > 0.0 else "LOW HEALTH" if low else "HEALTH"))
	var txt: String = "%s  %d %%" % [word, roundi(hp * 100.0)] if Clarity.informed else word
	var base := Vector2(p.x, r.position.y - 9.0)
	if not alarm:
		_label(base, txt, 15, Color.WHITE, 6)
		return
	# On its own dark plate (vision QA r11: it lay on console screens).
	var tw := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var plate := Rect2(base.x - tw / 2.0 - 6.0, base.y - 17.0, tw + 12.0, 23.0)
	if under:
		var nw := _font.get_string_size("HEALTH", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var np := Rect2(r.position.x - nw - 22.0, r.position.y - 4.0, nw + 12.0, 20.0)
		draw_rect(np, Color(0.02, 0.025, 0.035, 0.86))
		_placed.append(np)
		_label(np.position + Vector2(np.size.x / 2.0, 15.0), "HEALTH", 14, Color.WHITE, 6, true)
		bar_named = np.merge(r.grow(3.0))
		return
	draw_rect(plate, Color(0.02, 0.025, 0.035, 0.86))
	if fire or thin:
		# The room's own flame / crack badge hides while it would sit on
		# your head and this tag says the same (vision on rooms-scars r1).
		Clarity.head_rect = Clarity.head_rect.merge(plate.merge(r.grow(2.0)).grow(30.0))
		Clarity.head_frame = Engine.get_process_frames()
	draw_rect(plate, Color(edge, 0.35 + 0.35 * pulse), false, 1.0)
	_placed.append(plate)
	bar_named = plate.merge(r.grow(3.0))
	_label(base, txt, 18, col if (fire or thin) else health_col(hp), 6, true)


## Teammates at work: a small bar over their heads (FTL shows who is doing
## what); enemies boarding you show theirs too, so sabotage is noticed.
## STUNNED and the seconds over everyone frozen on this deck, you included.
## A charge about to blow: its true 4 m reach on your deck's floor.
var ring_drawn := 0   # guard: points of the ring on the screen

func _blast_rings(s: Node, cam: Camera3D) -> void:
	ring_drawn = 0
	if s.charge_hold <= 0.0:
		return
	var deck := Interior.tile_of(controller._walk_pos).y
	var rings := []   # [centre, radius] on this deck; several charges make one outline
	for i in s.types.size():
		if s.types[i] != "charge" or s.hp[i] <= 0.0:
			continue
		var c: Vector3 = s.cell_pos(i)
		var dy: float = (deck - roundi(c.y / s.CELL)) * s.CELL
		var r: float = sqrt(maxf(0.0, pow(Defs.CHARGE_RADIUS * s.CELL, 2.0) - dy * dy))
		if r >= 0.5:
			rings.append([Vector2(c.x, c.z), r])
	for g in rings:
		var c: Vector2 = g[0]
		var r: float = g[1]
		var pts := PackedVector2Array()
		for k in 65:
			var a := TAU * k / 64.0
			var f := c + Vector2.from_angle(a) * r
			var w: Vector3 = s.interior.global_transform * Vector3(f.x, Interior.floor_y(deck) + 0.05, f.y)
			if cam.is_position_behind(w) or rings.any(func(o): return o != g and f.distance_to(o[0]) < o[1] - 0.05):
				_ring_line(pts)
				pts = PackedVector2Array()
				continue
			pts.append(cam.unproject_position(w))
		_ring_line(pts)


func _ring_line(pts: PackedVector2Array) -> void:
	if pts.size() < 2:
		return
	draw_polyline(pts, Color(0, 0, 0, 0.8), 7.0, true)
	draw_polyline(pts, Color("ff9a1f"), 3.5, true)
	ring_drawn += pts.size()


func _stunned(s: Node, cam: Camera3D) -> void:
	for peer in arena.avatar_pos:
		var e = arena.avatar_pos[peer]
		var left: float = arena.person_stun(peer)
		if e[0] != s.ship_id or left <= 0.0:
			continue
		var at: Vector3 = controller._walk_pos if peer == multiplayer.get_unique_id() else e[1]
		if Interior.tile_of(at).y != Interior.tile_of(controller._walk_pos).y:
			continue
		var w: Vector3 = s.interior.global_transform * (at + Vector3(0, 1.25, 0))
		if not cam.is_position_behind(w):
			# White, a state like OFF; pale is for things to do. Just over the helmet.
			_label(cam.unproject_position(w) - Vector2(0, 22), preload("res://scripts/clarity/volley_bar.gd").stun_words(left), 16, Color.WHITE, 5)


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
		var col: Color = Clarity.glow(int(arena.crew[peer].team)) if foe else {"energy": ENERGY, "ammo": AMMO, "fire": Color("ff9a1f"), "breach": Color("7fd0ff")}.get(job.kind, Color("fffbe8"))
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
	if not c.is_finite():
		return
	draw_rect(Rect2(c.x - 2.5, c.y - 2.0, 5.0, 7.0), col)
	draw_primitive(PackedVector2Array([c + Vector2(-2.5, -2.0), c + Vector2(0, -7.0), c + Vector2(2.5, -2.0)]), PackedColorArray([col, col, col]), PackedVector2Array())   # as in _bolt: no triangulation


func _cross(c: Vector2, r: float) -> void:
	draw_line(c + Vector2(-r, -r), c + Vector2(r, r), Color.BLACK, 5.0)
	draw_line(c + Vector2(-r, r), c + Vector2(r, -r), Color.BLACK, 5.0)
	draw_line(c + Vector2(-r, -r), c + Vector2(r, r), Color.WHITE, 2.0)
	draw_line(c + Vector2(-r, r), c + Vector2(r, -r), Color.WHITE, 2.0)


## `art`: the mark this label belongs to, drawn only if the label finds a
## place (never a mark without its words).
func _label(c: Vector2, txt: String, sz: int, col: Color, prio := 1, fixed := false, art := Callable(), off_body := false, framed := false, stay := false) -> void:
	if fixed:   # text inside a box drawn already (key caps): exactly here
		var w := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		_text_at(Vector2(c.x - w / 2.0, c.y), txt, sz, col)
		if art.is_valid():
			art.call()
		return
	_q.append([prio, _q.size(), c, txt, sz, col, art, off_body, framed, stay])


## "FIRE: hold R" is drawn as FIRE [HOLD R]: a key only ever stands in a cap
## (vision, r1). [before, key, after]; no key: [text].
static func cap_split(txt: String) -> Array:
	var at := txt.find(": hold ")
	if at < 0:
		return [txt]
	var rest := txt.substr(at + 7)
	var end := rest.find(" ")
	return [txt.left(at), "HOLD " + (rest if end < 0 else rest.left(end)), "" if end < 0 else rest.substr(end + 1).trim_prefix("to ")]


func _cap_width(txt: String, sz: int) -> float:
	var p := cap_split(txt)
	var w := 0.0
	for k in p.size():
		w += _font.get_string_size(p[k], HORIZONTAL_ALIGNMENT_LEFT, -1, sz if k != 1 else sz - 3).x
	return w if p.size() == 1 else w + 18.0 + (8.0 if p[2] != "" else 0.0)


func _cap_text(at: Vector2, txt: String, sz: int, col: Color) -> void:
	var p := cap_split(txt)
	_text_at(at, p[0], sz, col)
	if p.size() == 1:
		return
	var x := at.x + _font.get_string_size(p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x + 8.0
	var kw := _font.get_string_size(p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, sz - 3).x
	var cap := Rect2(x, at.y - sz + 1.0, kw + 10.0, sz + 3.0)
	draw_rect(cap, Color(0.06, 0.08, 0.13, 0.95))
	draw_rect(cap, Color(1, 1, 1, 0.9), false, 1.5)
	Clarity.key_string(self, _font, Vector2(x + 5.0, at.y - 1.0), p[1], sz - 3, Color.WHITE)
	if p[2] != "":
		_text_at(Vector2(cap.end.x + 8.0, at.y), p[2], sz, col)


func _flush() -> void:
	_q.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	for e in _q:
		if e[3] == "":   # an arrow without words
			(e[6] as Callable).call()
			continue
		var sz: int = e[4]
		var w := _cap_width(e[3], sz)
		# Up first, then a little to either side: never on another label
		# or its dark backing (vision on rooms-scars r1: FIRE: hold R lay
		# on the way to a free station). No free spot: the label is dropped, never
		# drawn over another one.
		# off_body labels (fire spread) also step off your own figure: head
		# box down to the boots (clarity on fire-spread r2).
		var body := Rect2()
		if e[7] and Clarity.head_frame == Engine.get_process_frames():
			body = Clarity.head_rect
			body.size.y += BODY_BELOW_HEAD
			if e[8]:
				var walk = arena.ships.get(controller.my().get("walk", 0))
				body = body.merge(_own_figure(walk, get_viewport().get_camera_3d()))
		var tries := label_steps(w, sz)
		if e[8]:   # it speaks of one door: up or down from its place, never on the other side
			tries = [0, 1, -1, 2, -2, 3, 4, 5, 6].map(func(k): return Vector2(0.0, k * (sz + 9.0)))
		elif body.has_area():
			# Just clear of your figure: door side, below, then the far side.
			var lx: float = e[2].x - w / 2.0
			tries.append(Vector2(body.end.x + 8.0 - lx, 0.0))
			for k in range(1, 4):
				tries.append(Vector2(0.0, k * (sz + 9.0)))
			tries.append(Vector2(body.position.x - 8.0 - (lx + w), 0.0))
		if e[9]:
			body = _own_figure(arena.ships.get(controller.my().get("walk", 0)), get_viewport().get_camera_3d())
			tries = arrow_steps(w, sz)
		var start := Vector2(e[2].x - w / 2.0, e[2].y)
		var covers_all := false
		var at := free_spot(start, w, sz, tries, body, _placed, get_viewport_rect())
		if e[8] and not at.is_finite():   # the step that counts is never silent (vision, 29 Dec): beside you, at last over a lesser word
			var lx: float = e[2].x - w / 2.0
			var far: Array = []
			for k in [0, 1, 2, 3, 4, -1, -2, -3, -4]:
				far.append(Vector2(body.end.x + 12.0 - lx, k * (sz + 9.0)))
				far.append(Vector2(body.position.x - 12.0 - (lx + w), k * (sz + 9.0)))
			far += arrow_steps(w, sz) + arrow_far_steps(w, sz)
			at = free_spot(start, w, sz, far, body, _placed, get_viewport_rect())
			if not at.is_finite():
				at = free_spot(start, w, sz, tries + far, body, [], get_viewport_rect())
				covers_all = at.is_finite()
		var covers := covers_all
		if e[9] and not at.is_finite():
			covers = true   # no room over it: rather on the battery sign, then on another label, than gone
			at = free_spot(start, w, sz, tries, body, _placed.filter(func(o: Rect2) -> bool: return not o in _racks), get_viewport_rect())
			if not at.is_finite():
				at = free_spot(start, w, sz, tries, body, [], get_viewport_rect())
			if not at.is_finite():   # a plate and your own figure on all of these: one step farther, still over or under it
				at = free_spot(start, w, sz, arrow_far_steps(w, sz), body, [], get_viewport_rect())
		if e[9]:
			arrow_words = [e[3], label_rect(at, w, sz) if at.is_finite() else Rect2(), e[2] + Vector2(0, 40.0), body]
		if e[0] == 6 and e[2] == job_words:
			job_moved = at.distance_to(Vector2(job_words.x - w / 2.0, job_words.y)) if at.is_finite() else INF
		if at.is_finite():
			var plate := label_rect(at, w, sz).grow(3.0)
			_placed.append(plate)
			# Dark backing: pale prompts over pale FTL floors (vision).
			# Framed: over a torn dark room the backing alone does not show.
			draw_rect(plate.grow(3.0) if e[8] else plate, Color(0, 0, 0, 1.0 if covers else 0.85 if e[8] else 0.55))
			if e[8]:
				draw_rect(plate.grow(3.0), Color(1, 1, 1, 0.8), false, 1.5)
			if e[9]:
				Clarity.add_mark(plate)   # name tags give way to it where it really stands
			if e[9] and e[2].y - plate.end.y > 12.0:   # words that had to go higher: a line down to their arrow
				for ink: Array in [[Color.BLACK, 5.0], [e[5], 2.0]]:
					draw_line(Vector2(e[2].x, plate.end.y), Vector2(e[2].x, e[2].y + 6.0), ink[0], ink[1])
			_cap_text(at, e[3], sz, e[5])
			if e[8]:
				space_drawn.append(e[3])
			if (e[6] as Callable).is_valid():
				(e[6] as Callable).call()
	_q.clear()


## Where the words of an arrow may stand: over it, higher and higher, then under its
## tip; never so far to a side that the arrow is not under them any more. Beside it
## they named the wrong room (vision, 28 Dec).
static func arrow_steps(w: float, sz: int) -> Array:
	var tries: Array = []
	for dy: float in [0.0, -1.0, -2.0, -3.0, -4.0]:
		for sx: float in [0.0, -0.2, 0.2, -0.4, 0.4]:
			tries.append(Vector2(sx * w, dy * (sz + 9.0)))
	for dy: float in [68.0, 93.0]:
		for sx: float in [0.0, -0.2, 0.2, -0.4, 0.4]:
			tries.append(Vector2(sx * w, dy))
	return tries


static func arrow_far_steps(w: float, sz: int) -> Array:
	var tries: Array = []
	for dy: float in [0.0, -1.0, -2.0, -3.0, -4.0, -5.0, -6.0]:
		for sx: float in [-0.48, 0.48, 0.0, -0.2, 0.2]:
			tries.append(Vector2(sx * w, dy * (sz + 9.0)))
	for dy: float in [68.0, 93.0, 118.0, 143.0]:
		for sx: float in [-0.48, 0.48, 0.0, -0.2, 0.2]:
			tries.append(Vector2(sx * w, dy))
	return tries


static func label_steps(w: float, sz: int) -> Array:
	var tries: Array = []
	for k in 3:
		for sx in [0.0, 1.0, -1.0]:
			tries.append(Vector2(sx * (w * 0.5 + 18.0), -k * (sz + 9.0)))
	# Under a panel's lower edge there is only room below.
	for k in range(1, 4):
		tries.append(Vector2(0.0, k * (sz + 9.0)))
	return tries


## Cap height to baseline + 3, clear of its own bar. "at" is the baseline.
static func label_rect(at: Vector2, w: float, sz: int) -> Rect2:
	return Rect2(at.x - 2.0, at.y - sz + 2.0, w + 4.0, sz + 1.0)


## The first of the tries that is clear of every panel (the OUTSIDE window
## too), the target cards, your own figure and the labels already placed.
## Vector2.INF when there is none: the label is not drawn.
static func free_spot(at: Vector2, w: float, sz: int, tries: Array, body: Rect2, placed: Array, view: Rect2) -> Vector2:
	for dv: Vector2 in tries:
		var rect := label_rect(at + dv, w, sz)
		if Clarity.under_hud(rect) or not view.encloses(rect):
			continue
		if body.has_area() and body.intersects(rect):
			continue
		if Clarity.card_windows.any(func(c: Rect2) -> bool: return c.intersects(rect)):
			continue
		# Backings (grow 3) never touch.
		if placed.any(func(o: Rect2) -> bool: return o.intersects(rect.grow(4.0))):
			continue
		return at + dv
	return Vector2.INF


func _text_at(at: Vector2, txt: String, sz: int, col: Color) -> void:
	draw_string_outline(_font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 5, Color.BLACK)
	draw_string(_font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
