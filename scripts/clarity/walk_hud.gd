extends Control
## Walking inside a ship (compact views): the room view owns the middle, so
## the HUD sits at the edges (G 2026-12-09: release quality, interiors).
##  - top left: where you are, your health and the room's air as bars, then
##    one chip per kind of trouble aboard, FTL-style icons with words
##    (fire, breach, broken systems, low air), never colour alone;
##  - bottom centre: what you can do right here as key caps (F man, G use,
##    hold R repair, Q door ...). The crew thread writes those action texts
##    (player_controller._walk_hud); this only lays them out.

var room_drawn := ""   # guard: the room the header names
var controller: Node
var arena: Node
var _font: Font
var _t := 0.0

const ICONS := {
	"fire": "res://assets/icons/rooms/icon_flame.png",
	"breach": "res://assets/icons/rooms/icon_crack.png",
	"broken": "res://assets/icons/rooms/icon_wrench.png",
	"air": "res://assets/icons/rooms/icon_o2.png",
}
const COL := {
	"fire": Color("ff9a1f"),
	"breach": Color("7fd0ff"),
	"broken": Color(1, 1, 1),
	"air": Color("7fd0ff"),
	"held": Color.WHITE,
	"holding": Color("8ccbff"),
	"scan": Color.WHITE,
}
var _tex := {}
var _seated := false
## Air in the room you stand in (walking only; 100 when seated).
var _room_air := 100.0
## The reason for low air is said once per episode (vision r1).
var _air_said_until := 0.0
var _air_armed := true
var _air_reason := ""
var _air_layer: CanvasLayer
var _air_rect: ColorRect


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	for k in ICONS:
		if ResourceLoader.exists(ICONS[k]):
			_tex[k] = load(ICONS[k])
	# Low-air dimmer: a layer under the HUD that greys/darkens the world.
	_air_layer = CanvasLayer.new()
	_air_layer.layer = -5
	_air_rect = ColorRect.new()
	_air_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_air_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = load("res://assets/shaders/low_air.gdshader")
	_air_rect.material = sm
	_air_layer.add_child(_air_rect)
	_air_layer.visible = false
	add_child(_air_layer)
	# Deck card (vision r3): the full plan of the deck you peek at, over the
	# ship card corner while a peek key is held.
	var dl := CanvasLayer.new()
	dl.layer = 10
	var dc: Control = preload("res://scripts/interior/deck_card.gd").new()
	dc.controller = controller
	dc.arena = arena
	dl.add_child(dc)
	add_child(dl)


func _process(delta: float) -> void:
	_t += delta
	_look_woke()
	var info: Dictionary = controller.walk_info
	var me: Dictionary = controller.my()
	_seated = me.get("seat", "") != "" and me.get("walk", 0) == 0 and Clarity.compact()
	_outside = me.get("eva", false) and Engine.get_process_frames() - controller.eva_frame <= 2
	visible = (_seated or _outside or (me.get("walk", 0) != 0 and not info.is_empty() and Clarity.compact())) and not Clarity.map_open
	if visible:
		queue_redraw()
	var walking := visible and not _seated
	if not walking:
		_room_air = 100.0
	var dk := ShipInterior.air_dark(_room_air)
	_air_layer.visible = dk > 0.0
	if dk > 0.0:
		var sm := _air_rect.material as ShaderMaterial
		sm.set_shader_parameter("dark", dk)
		sm.set_shader_parameter("breathe", (0.85 + 0.15 * sin(_t * 2.2)) if _room_air < ShipInterior.AIR_PULSE else 1.0)


## One chip, however many tractors hold: three in a row lay over the fight.
## With who holds us and how far that is (vision, 29 Dec: one pulled a ship from 490 m
## to 83 m unseen); of several, the nearest.
static func held_words(n: int, who := "", m := 0.0) -> String:
	return ("TRACTOR HOLDS US" if n == 1 else "%d TRACTORS HOLD US" % n) + ("" if who == "" else " · %s, %s" % [who, Clarity.metres(m)])


static func plural(n: int, one: String, many: String) -> String:
	return "%d %s" % [n, one if n == 1 else many]


var _outside := false
var rows_drawn := []   # guard, drills: [words, rect] of every key row on screen
var chips_at: Array[Rect2] = []   # guard: and where
var chips_drawn := []  # guard: the words of every trouble chip


## The AIR bar beside your health is what you breathe: the air of the room you
## stand in, never the whole ship's (QA round 20: it stood almost full over
## "THIS ROOM: NO AIR"; the ship's own is on the ship bar).
static func air_here(ship: Node, tile: Vector3i) -> float:
	return clampf(minf(ship.oxygen, float(ship.air.get(tile, 100.0))), 0.0, 100.0)


var down_until := 0.0        # arena time: BOARDER DOWN stands until then
var down_drawn := Rect2()    # guard
const DOWN := "BOARDER DOWN"


## Small, beside the middle where you aim, on no plate and no key row.
func _boarder_down() -> void:
	down_drawn = Rect2()
	if arena._time >= down_until or Clarity.dialog_open():
		return
	var w := _font.get_string_size(DOWN, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var mid := get_viewport_rect().size / 2.0
	for dy: float in [34.0, 62.0, 90.0, -40.0]:
		var r := Rect2(mid + Vector2(30.0, dy - 17.0), Vector2(w + 14.0, 24.0))
		if Clarity.all_blocks().any(func(b): return b.intersects(r)) or not air_drawn.is_empty() and (air_drawn[2] as Rect2).intersects(r):
			continue
		draw_rect(r, Color(0.02, 0.03, 0.06, 0.85))
		_text(r.position + Vector2(7.0, 17.0), DOWN, 16, Color.WHITE)
		Clarity.add_mark(r)
		down_drawn = r
		return


func _draw() -> void:
	_draw_all()
	_boarder_down()


func _draw_all() -> void:
	rows_drawn.clear()
	chips_drawn.clear()
	chips_at.clear()
	if _outside:
		_draw_outside()
		return
	if _seated:
		_draw_seated()
		return
	var info: Dictionary = controller.walk_info
	var ship = arena.ships.get(info.get("ship", 0))
	if ship == null:
		return
	var vs := get_viewport_rect().size
	# --- Status, top left -------------------------------------------------------
	var x := 18.0
	var y := 14.0 + Clarity.top_reserved
	var title: String = (("ABOARD THE SILENT  " if FieldPost.is_post(ship) else "ABOARD THE WRECK  ") if ship.wreck >= 0.0 else ("INSIDE  your " if info.friendly else "BOARDING  %s " % (Sides.word(ship.team) if int(ship.team) >= 4 else "enemy"))) + ship.display_name()
	# Where exactly (G: the player always knows where they are).
	var room := ShipInterior.room_here(ship, controller._walk_pos)
	room_drawn = room
	if room != "":
		title += "  -  " + room
	# A top-centred card (tutorial, notices) may reach into this corner: keep
	# every line left of it, stacking the two bars when they would run under.
	var limit := vs.x
	var card := Clarity.card_rect()
	if card.size.x > 0.0 and card.position.y < y + 90.0 and card.end.y > y and card.position.x > x + 200.0:
		limit = card.position.x - 12.0
	var fs := 18
	var tw := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if x + tw > limit:
		fs = 15
		tw = _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if x + tw > limit and room != "":
		# Still under the card: the room goes (your chip on the ship bar
		# names it); a title is never cut by a panel.
		title = title.substr(0, title.length() - room.length() - 5)
		tw = _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var hw := _font.get_string_size("F1 help", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var help_here := x + tw + 16.0 + hw <= limit
	# The ship bar's top line carries the F1 cap: said once.
	var bar_up: bool = Clarity.bar_h > 0.0
	# One dark plate behind the title and the two bars, cut to them (vision:
	# over a lit room the bare letters were hard to read; same plate as the
	# ship bar).
	var stack0 := x + 190.0 + 168.0 > limit
	var pw := maxf(tw + ((16.0 + hw) if help_here and not bar_up else 0.0), 168.0 if stack0 else 358.0)
	if not help_here and not bar_up:
		var hx0 := x + 182.0 if stack0 else x + 190.0 + 176.0
		if hx0 + hw <= limit:
			pw = maxf(pw, hx0 + hw - x)
	helm_drawn = HelmLines.lines(arena, ship, air_drawn.size() > 1 and str(air_drawn[1][1]) != "") if info.friendly and ship.wreck < 0.0 else []
	for l: Array in helm_drawn:
		pw = maxf(pw, _font.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, HELM_FS).x + (20.0 if l[1] else 0.0))
	var plate := Rect2(x - 8.0, y - 4.0, pw + 16.0, 26.0 + (40.0 if stack0 else 20.0) + 8.0 + helm_drawn.size() * HELM_H)
	draw_style_box(_plate_box(), plate)
	_plate_end = plate.end.y
	title_plate = plate
	Clarity.add_block(plate)
	Clarity.top_plate = plate
	Clarity.top_plate_frame = Engine.get_process_frames()
	_text(Vector2(x, y + 16.0), title, fs, Color(0.85, 0.93, 1.0) if info.friendly else Color(1, 1, 1))
	if help_here and not bar_up:
		_text(Vector2(x + tw + 16.0, y + 16.0), "F1 help", 13, Color(1, 1, 1, 0.55))
	y += 26.0
	var stack := x + 190.0 + 168.0 > limit
	var hp: float = info.get("hp", 100.0)
	_bar(Vector2(x, y), "HEALTH", hp / Skill.top_hp(controller.my()), Color("8ccbff"), hp < Skill.top_hp(controller.my()) * 0.35)
	# Not beside the title: after the last bar on its row, never on the AIR
	# label (tutorial review: "FAIRelp").
	if not help_here and not bar_up:
		var hx := x + 182.0 if stack else x + 190.0 + 176.0
		if hx + hw <= limit:
			_text(Vector2(hx, y + 13.0), "F1 help", 13, Color(1, 1, 1, 0.55))
	var hulk: bool = ship.wreck >= 0.0   # you breathe your suit there
	var air: float = Hulk.suit(controller.my()) / Eva.AIR_SECS if hulk else air_here(ship, ShipInterior.tile_of(controller._walk_pos)) / 100.0
	if stack:
		y += 20.0
	_bar(Vector2(x if stack else x + 190.0, y), "SUIT AIR" if hulk else "AIR", air, Color("7fd0ff"), air < 0.25 if hulk else air < 0.3 and not _breath.get("back", false))
	y += 26.0
	for l: Array in helm_drawn:
		if l.size() > 2:   # there is something to do: the triangle, once
			if l == helm_drawn[0]:
				DangerSign.triangle(self, Vector2(x + 8.0, y + 2.0), 6.0)
		elif l[1]:   # little or no energy: the battery's sign, never the colour alone
			var b := Rect2(x + 1.0, y - 3.0, 14.0, 9.0)
			draw_rect(b, Clarity.AMBER, false, 1.5)
			draw_rect(Rect2(b.end.x, b.position.y + 2.5, 2.0, 4.0), Clarity.AMBER)
			draw_rect(Rect2(b.position + Vector2(2.5, 2.5), Vector2(2.5, 4.0)), Clarity.AMBER)
		_text(Vector2(x + (20.0 if l[1] else 0.0), y + 6.0), l[0], HELM_FS, Clarity.AMBER if l[1] else Color(1, 1, 1, 0.95))
		y += HELM_H
	var here_t := ShipInterior.tile_of(controller._walk_pos)
	_room_air = float(ship.air.get(here_t, 100.0)) if info.friendly else 100.0
	_breath = Hazards.breath(ship, here_t, controller.my()) if not hulk else {}
	var cx := x
	# With the ship bar up, fire / breach / broken are its rows and the
	# arrows in the world: only what they do not say stays a chip here (your
	# room's air, hooks). No chips, no empty row.
	var chips := _chips(ship)
	var bar0: Control = controller.get("ship_bar")
	if Clarity.supply_in_bar and bar0 != null and bar0.visible:
		chips = chips.filter(func(c): return c[0] in ["air", "held", "holding", "scan"])
	scan_said = ""
	for c in chips:
		if c[0] == "scan":
			continue
		cx += _chip(Vector2(cx, y), c[0], c[1]) + 8.0
	for c in chips:
		if c[0] == "scan":   # its own row: beside TRACTOR HOLDS US it ran into your ship's picture
			y += 0.0 if chips.size() == 1 else 32.0
			scan_said = c[1]
			scan_box = Rect2(global_position + Vector2(x, y), Vector2(_chip(Vector2(x, y), c[0], c[1]), 26.0))
	if chips.is_empty():
		y -= 30.0
	# Why the air goes, once per episode: armed again once the room recovers.
	if _room_air >= 60.0:
		_air_armed = true
	elif _room_air < 50.0 and _air_armed:
		_air_armed = false
		_air_reason = Hazards.air_reason(ship, here_t)
		_air_said_until = _t + 9.0
	if _breath.get("why", "") != _air_reason:
		_air_said_until = 0.0   # over, or another cause: the plate and the chips say it
	if _t < _air_said_until and _air_reason != "":
		var ry := y + 26.0 + 22.0
		var a := clampf(_air_said_until - _t, 0.0, 1.0)
		var rw := _font.get_string_size(_air_reason, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_rect(Rect2(x - 4.0, ry - 17.0, rw + 12.0, 24.0), Color(0.02, 0.03, 0.06, 0.8 * a))
		_text(Vector2(x + 2.0, ry), _air_reason, 15, Color(1, 1, 1, a))
		cx = maxf(cx, x + rw + 12.0)
		y += 26.0
	# Room prompts and labels keep out of this corner.
	y = _deck_stack(ship, Vector2(x, y + 32.0)) - 32.0
	Clarity.add_block(Rect2(0, 0, minf(maxf(cx, 400.0), limit), y + 28.0))
	# --- Actions, bottom centre -------------------------------------------------
	var acts: Array = acts_now(info.get("acts", []), arena.person_stun(multiplayer.get_unique_id()))
	run_drawn = Rect2()
	run_said = []
	var enemy: bool = ship.team != controller.my().get("team", ship.team)
	seed_drawn = seed_words(ship, controller._walk_pos, here_t, not enemy, controller.my(), controller._on_boarding_spot() if not enemy else ShipInterior.fix_job(ship, controller._walk_pos, controller._face_yaw, false).get("part", -1) == ship.seed_part, controller.key_down(Keybinds.key("fix"))) if not Clarity.dialog_open() else []
	if ship.charge_hold > 0.0 and enemy or charge_alarm(ship, controller._walk_pos):
		air_drawn = []
		leaving = false
		going_round = false
		nobody = false   # RUN has the plate, not the empty helm
		_run_plate(vs, charge_words(ship, enemy), charge_act(ship, controller._walk_pos) if enemy else [])
	else:
		# Not while you are at it, the row's progress is the thing to read; but
		# nearly dead it comes back, whatever you hold (QA r27: burned with R held).
		_burns = room_burns(ship, here_t) and not Skill.race(controller.my()).has("fireproof") \
			and (_health() <= DYING or str(arena.avatar_job(multiplayer.get_unique_id()).get("kind", "")) != "fire")
		_air_plate(vs, false)
	seed_row = Rect2()
	if not seed_drawn.is_empty():
		if run_drawn.has_area() or not air_drawn.is_empty() or _shooter() != "":
			_seed_row(vs, seed_drawn[0])   # the worse thing has the plate: only what it is and its seconds
		else:
			_run_plate(vs, seed_drawn[0], seed_drawn[1])
			var key: String = str(seed_drawn[1][0]).trim_prefix("HOLD ")   # on the plate, no second time below
			acts = acts.filter(func(a): return key == "" or str(a[0]).to_upper().trim_prefix("HOLD ") != key)
	if _seat_harms(ship):
		acts = acts.filter(func(a): return not str(a[1]).begins_with("fly the ship") and not str(a[1]).begins_with("MAN "))
	if nobody and air_drawn[1][0] != "":
		acts = acts.filter(func(a): return not str(a[1]).begins_with("fly the ship"))   # the plate has the key
	if _shooter() != "" and arena.person_stun(multiplayer.get_unique_id()) <= 0.0:
		acts = [["CLICK", _shooter() + ": shoot back"]]   # nothing else to do now
	elif dying_now():
		acts = acts.filter(func(a): return not is_danger_row(str(a[1])) and not is_fix_row(str(a[0])) and not str(a[1]).ends_with("(step to it first)"))   # nothing here asks you to stay
	var danger := acts.find_custom(func(a): return is_danger_row(str(a[1])))
	_danger_top = danger_on_top(_danger_top, danger >= 0, _had_fix)
	_had_fix = acts.any(func(a): return is_fix_row(str(a[0])) or is_danger_row(str(a[1])))   # out of reach the fire row has no key, and stays where it is
	if not air_drawn.is_empty() and is_fix_row(str(air_drawn[1][0])):
		_plate_fix = air_drawn[1][1]
	elif not air_drawn.is_empty() or str(arena.avatar_job(multiplayer.get_unique_id()).get("kind", "")) != "fire":
		_plate_fix = ""
	acts = deadly_last(warnings_first(place_danger(acts.map(under_plate.bind(_plate_fix)), _danger_top)))
	var plain0 := acts.find_custom(func(a): return not is_danger_row(str(a[1])) and not is_warning_row(str(a[1])))
	var by := vs.y - 22.0
	# Rows sit in the free span between the HUD panels at the bottom corners
	# (own ship map left, supply strip right), never under them.
	var band := Rect2(0.0, by - 20.0 - 32.0 * maxf(acts.size() - 1, 0), vs.x, 32.0 * acts.size() + 22.0)
	var lo := 8.0
	var hi := vs.x - 8.0
	for b: Rect2 in Clarity.hud_blocks:
		if not b.intersects(band):
			continue
		if b.get_center().x < vs.x * 0.5:
			lo = maxf(lo, b.end.x + 10.0)
		else:
			hi = minf(hi, b.position.x - 10.0)
	for k in range(acts.size() - 1, -1, -1):
		var a: Array = acts[k]
		_action(vs.x * 0.5, by, a[0], a[1], k == plain0, lo, hi)
		by -= 32.0


## On a spacewalk: air top left, keys bottom centre, the same places and forms
## as inside (vision, 23 Dec: R means the same thing in and out).
func _draw_outside() -> void:
	_room_air = 100.0
	var vs := get_viewport_rect().size
	var air: float = controller.eva_air
	var low := air <= Outside.LOW
	var at := Vector2(18.0, 14.0 + Clarity.top_reserved)
	var title := "OUTSIDE   any shot close by kills"
	var tw := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var warn := 28.0 if Clarity.suit_fight else 0.0   # room for the triangle: the plate grows to the right, the air stays where it is
	var plate := Rect2(at - Vector2(8.0, 4.0), Vector2(tw + 16.0 + warn, 54.0))
	if Clarity.suit_fight:   # a warning while there is somebody to fire that shot
		draw_rect(plate, DANGER_PLATE)
		draw_rect(plate, COL.fire, false, 3.0)
		var m := at + Vector2(11.0, 10.0)
		draw_colored_polygon(PackedVector2Array([m + Vector2(0, -11), m + Vector2(11, 8), m + Vector2(-11, 8)]), COL.fire)
		draw_line(m + Vector2(0, -4.5), m + Vector2(0, 2.5), Color.BLACK, 2.5)
		draw_circle(m + Vector2(0, 5.5), 1.5, Color.BLACK)
	else:
		draw_style_box(_plate_box(), plate)
	Clarity.add_block(plate)
	Clarity.top_plate = plate
	Clarity.top_plate_frame = Engine.get_process_frames()
	_text(at + Vector2(warn, 16.0), title, 18, Color(0.85, 0.93, 1.0))
	_bar(at + Vector2(0, 26.0), "SUIT AIR", air / Eva.AIR_SECS, Color("8ccbff"), low)
	_text(at + Vector2(176.0, 40.0), "%d s" % ceili(air), 15, Outside.AMBER if low else Color.WHITE)
	# What saves your life stands where the eye is, large, at INCOMING's height
	# (vision, 23 Dec, on RUN), not among the keys.
	if not controller.eva_hooked.is_empty():
		var h: Array = controller.eva_hooked
		rows_drawn.append([h[0], _big_plate(vs, h[0], controller.INCOMING_Y, h[1])])
	elif low:
		var r := _big_plate(vs, controller.GET_BACK, controller.INCOMING_Y)
		rows_drawn.append([controller.GET_BACK, r])
	var acts: Array = controller.eva_acts
	var by := vs.y - 22.0
	for k in range(acts.size() - 1, -1, -1):
		_action(vs.x * 0.5, by, acts[k][0], acts[k][1], k == 0, 8.0, vs.x - 8.0)
		by -= 32.0
	var up := SkillSigns.line(controller.my())
	if up != "":
		_text(Vector2((vs.x - _font.get_string_size(up, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x) / 2.0, by - 6.0), up, 18, Color.WHITE)


## Seated (compact views): only the trouble chips, stacked above the supply
## strip on the left, with what to do about it.
var held_said := ""    # guard: the chip about who holds us, and where it stands
var held_box := Rect2()
var scan_said := ""    # guard: the chip about a deep scanner that sees inside
var scan_box := Rect2()

func _draw_seated() -> void:
	held_said = ""
	scan_said = ""
	_room_air = 100.0
	var ship = arena.ships.get(controller.my().get("ship", 0))
	if ship == null:
		return
	var seat: Vector3i = ShipInterior.seat_tile(ship, controller.my().seat)
	_breath = Hazards.breath(ship, seat, controller.my())
	_burns = room_burns(ship, seat) and not Skill.race(controller.my()).has("fireproof")
	_air_plate(get_viewport_rect().size, true)
	_asked_row(get_viewport_rect().size)
	if _breath.back:
		_room_air = _breath.air
	var chips := _chips(ship)
	_room_air = 100.0
	# The ship bar's rows already say FIRE / BREACH / BROKEN and where, and
	# its foot line says what to do: only what the bar does not show stays
	# a chip here (hooks, tractor).
	var bar: Control = controller.get("ship_bar")
	var barred: bool = Clarity.supply_in_bar and bar != null and bar.visible
	if barred:
		chips = chips.filter(func(c): return c[0] in ["held", "holding", "scan"])
	if chips.is_empty():
		return
	var sb: Control = controller.supply_bars
	var y: float = bar.position.y - 34.0 if barred else (sb.position.y if sb and sb.visible else controller.own_panel.position.y - 60.0) - 32.0
	var x := 16.0
	# Above the globe too when it sits in this corner (vision v15: the HOOKED
	# chip lay on the globe).
	var g: Control = controller.get("_globe")
	if g and g.visible and g.get_global_rect().intersects(Rect2(x, y, 420.0, 26.0)):
		y = minf(y, g.get_global_rect().position.y - 32.0)
		if y < 4.0:   # no room above it either (a long ship bar): beside its foot
			x = g.get_global_rect().end.x + 8.0
			y = g.get_global_rect().end.y - 28.0
	var fixable := false
	var first := x
	for c in chips:
		if c[0] == "held":
			var at := held_place(c[1], Vector2(x, y))
			held_said = c[1]
			held_box = Rect2(global_position + at.position, at.size)
			_chip(at.position, c[0], c[1], at.size.y > 30.0)
			Clarity.add_block(held_box)   # names and arrows keep off it
			x = at.end.x + 6.0
		elif c[0] == "scan":
			var over := held_place(c[1], Vector2(first, y - (32.0 if chips.size() > 1 else 0.0)))
			if held_said != "" and held_box.intersects(over):
				over.position.y = held_box.position.y - 32.0
			if PageWarn.page_now().intersects(over):
				continue
			scan_said = c[1]
			scan_box = Rect2(global_position + over.position, over.size)
			_chip(over.position, c[0], c[1])
			Clarity.add_block(scan_box)
		elif PageWarn.page_now().intersects(Rect2(x, y, 40.0 + _font.get_string_size(c[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x, 26.0)):
			continue   # whole beside a page or not at all: the page's line has what hurts you
		else:
			x += _chip(Vector2(x, y), c[0], c[1]) + 6.0
		fixable = fixable or not (c[0] in ["held", "holding", "scan"] or c[1].begins_with("AIR RETURNING"))
	# Standing up fixes fires and broken parts, not a hook.
	var my: Dictionary = controller.my()
	if fixable and air_drawn.is_empty() and not PageWarn.up() and MendNow.why(controller.arena, controller.arena.ships.get(int(my.get("ship", 0))), str(my.get("seat", ""))) != "":
		var key := Keybinds.fmt("{man}").to_upper()
		var kw := ThemeDB.fallback_font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 12.0
		draw_rect(Rect2(x + 4.0, y + 3.0, kw, 20.0), Color(0.05, 0.07, 0.12, 0.95))
		draw_rect(Rect2(x + 4.0, y + 3.0, kw, 20.0), Color(1, 1, 1, 0.85), false, 1.5)
		_text(Vector2(x + 10.0, y + 18.0), key, 13, Color.WHITE)
		_text(Vector2(x + 10.0 + kw, y + 18.0), "stand up and fix", 13, Color(1, 1, 1, 0.8))
		x += 160.0 + kw
	Clarity.add_block(Rect2(global_position + Vector2(12.0, y - 2.0), Vector2(x - 8.0, 30.0)))


func _chips(ship: Node) -> Array:
	# Trouble chips: icon + words, one per kind.
	var chips := []
	if not ship.fires.is_empty():
		chips.append(["fire", plural(ship.fires.size(), "FIRE", "FIRES")])
	if not ship.breaches.is_empty():
		chips.append(["breach", plural(ship.breaches.size(), "BREACH", "BREACHES")])
	var broken := 0
	for i in ship.types.size():
		if ship.hp[i] <= 0.0 and not ship.ghost[i] and not ship.types[i] in ["hull", "armor"] and Defs.family(ship.types[i]) != "armor":
			broken += 1
	if broken > 0:
		chips.append(["broken", plural(broken, "SYSTEM BROKEN", "SYSTEMS BROKEN")])
	if _breath.get("back", false) and _room_air < ShipInterior.AIR_PULSE:
		chips.append(["air", "AIR RETURNING  %d %%" % roundi(_room_air)])
	elif _breath.get("left", -1.0) >= 0.0:
		pass   # the plate at the centre says it
	elif _room_air < ShipInterior.AIR_PULSE:
		chips.append(["air", air_words(_room_air)])
	elif ship.oxygen < Hazards.O2_DANGER:
		chips.append(["air", "SHIP AIR LOW"])
	# Hooks and tractor beams (weapons, branch hooks): who holds whom.
	var key := "ship:%d" % ship.ship_id
	var tractors := 0
	var puller: Node = null
	for id in arena.ships:
		var o = arena.ships[id]
		if not Clarity.here(o):
			continue
		if o == ship or not o.alive:
			continue
		if str(o.get("hook_on")).begins_with(key + ":"):
			if not controller._incoming.text.begins_with("SAW ") and Engine.get_process_frames() - Clarity.hook_said > 2:   # one event, one plate (vision, 24 Dec)
				chips.append(["held", "HOOKED BY " + Sides.named(o, o.display_name()).to_upper()])
		elif str(o.get("tractor_on")) == key:
			tractors += 1
			if puller == null or ship.global_position.distance_to(o.global_position) < ship.global_position.distance_to(puller.global_position):
				puller = o
	if tractors > 0 and not (controller.jump_plate != null and controller.jump_plate.stands()):   # said there; one chip however many hold (a row of three lay over the fight)
		chips.append(["held", held_words(tractors, "" if Cloak.on(puller) else Sides.named(puller, puller.mark_name()), ship.global_position.distance_to(puller.global_position))])
	var eyes := scan_words(arena, ship)
	if eyes != "":
		chips.append(["scan", eyes])
	var hk := str(ship.get("hook_on"))
	if hk.begins_with("ship:"):
		var o = arena.ships.get(int(hk.get_slice(":", 1)))
		if o and o.alive:
			chips.append(["holding", "OUR HOOK HOLDS " + Sides.named(o, o.display_name()).to_upper()])
	return chips


## "DEEP SCAN: RED sees inside your ship" for as long as it lasts, "" = nobody
## does. The deep scanner is the one part that shows people, so they are told
## (vision, 29 Dec); not that nobody looks: that would say who is aboard there.
static func scan_words(a: Node, ship: Node) -> String:
	var who := []
	for id in a.ships:
		var o = a.ships[id]
		if o.team != ship.team and o.target_id == ship.ship_id and o.looks_inside(ship) >= 2 and not Sides.word(int(o.team)) in who:
			who.append(Sides.word(int(o.team)))
	who.sort()
	return "" if who.is_empty() else "DEEP SCAN: %s %s inside your ship" % [" and ".join(who), "sees" if who.size() == 1 else "see"]


func _bar(p: Vector2, label: String, f: float, col: Color, low: bool) -> void:
	_text(p + Vector2(0, 13), label, 12, Color(1, 1, 1, 0.75))
	var r := Rect2(p + Vector2(58, 3), Vector2(110, 12))
	draw_rect(r, Color(0.05, 0.06, 0.09, 0.85))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(f, 0.0, 1.0), r.size.y)), Outside.AMBER if low else col)
	var pulse := 0.5 + 0.5 * sin(_t * 7.0)
	draw_rect(r, Color(1, 1, 1, (0.4 + 0.6 * pulse) if low else 0.5), false, 1.5 if low else 1.0)


## Deck stack (vision r2; clarity may move it beside the ship card): one bar
## per deck, top deck on top, yours lit, the one you peek at outlined, fire
## and breach marks per deck. While a peek key is held and there is no deck
## that way, says so. Returns the y below it.
func _deck_stack(ship: Node, p: Vector2) -> float:
	## The ship's decks as stacked plates, top deck on top, standing beside the
	## ship card (which shows the deck you peek at): yours lit with YOU, the
	## peeked one outlined with SEEING, fire/breach icons per deck. The words
	## "DECK +1" sit in the card's title.
	var r := ShipInterior.deck_range(ship)
	var n := r.y - r.x + 1
	if n <= 1:
		return p.y
	var mine := ShipInterior.tile_of(controller._walk_pos).y
	var peek: int = ship.interior.peek_target() if ship.interior and ship.interior.has_method("peek_target") else -999
	if peek != -999:
		return p.y   # peeking: the big deck card (deck_card.gd) carries the stack
	var trouble := {}
	for t: Vector3i in ship.fires:
		trouble[t.y] = "fire"
	for t: Vector3i in ship.breaches:
		if not trouble.has(t.y):
			trouble[t.y] = "breach"
	var card: Control = controller.own_panel
	var at := p
	var beside := card != null and is_instance_valid(card) and card.is_visible_in_tree() and card.modulate.a > 0.5
	if beside:
		var cr := card.get_global_rect()
		at = Vector2(cr.end.x + 8.0, cr.position.y + 6.0)
	var w := 118.0
	var h := 22.0
	var box := Rect2(at - Vector2(4, 4), Vector2(w + 34.0, n * (h + 4.0) + 26.0))
	if not beside and _plate_end > 0.0 and _plate_end <= box.position.y + 1.0 and box.position.y - _plate_end < 12.0:   # a chip row between the two stays clear
		# One plate with the title and bars above (vision): same left edge,
		# same colour, no gap of bright room between the two.
		box = Rect2(Vector2(at.x - 8.0, _plate_end - 4.0), Vector2(w + 42.0, box.end.y - _plate_end + 4.0))
		draw_style_box(_plate_box(), box)
	else:
		draw_rect(box, Color(0.02, 0.03, 0.06, 0.82))
	_text(at + Vector2(0, 12), "DECKS", 12, Color(1, 1, 1, 0.7))
	var y := at.y + 18.0
	for d in range(r.y, r.x - 1, -1):
		var b := Rect2(Vector2(at.x, y), Vector2(w, h))
		var lit := d == mine
		draw_rect(b, Color(0.85, 0.93, 1.0, 0.95) if lit else Color(0.2, 0.24, 0.3, 0.9))
		var words := DesignLib.deck_name(d)
		if lit:
			words += "  YOU"
		elif d == peek:
			words += "  SHOWN"
		if lit:
			# Dark type on the lit plate: no outline (it smeared, vision v15).
			draw_string(_font, b.position + Vector2(6, 16), words, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.05, 0.07, 0.1))
		else:
			_text(b.position + Vector2(6, 16), words, 12, Color(1, 1, 1, 0.9))
		if d == peek:
			draw_rect(b.grow(2.0), Clarity.ACT, false, 2.0)
		if trouble.has(d) and _tex.has(trouble[d]):
			draw_texture_rect(_tex[trouble[d]], Rect2(Vector2(at.x + w + 6.0, y + 2.0), Vector2(18, 18)), false, COL[trouble[d]])
		y += h + 4.0
	Clarity.add_block(box)
	if beside:
		return p.y   # nothing added under the chips
	return y + 4.0


## Where the chip about who holds us stands: one line at p; beside the big danger
## plate two short ones, the ship under the words; over the plate when even they
## have no room beside it (QA, 29 Dec: it lay on NOBODY FLIES).
func held_place(words: String, p: Vector2) -> Rect2:
	var wide := func(w: String) -> float: return _font.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + (30.0 if _tex.has("held") else 10.0) + 10.0
	var r := Rect2(p, Vector2(wide.call(words), 26.0))
	if Engine.get_process_frames() - Clarity.danger_plate_frame > 2:
		return r
	var plate := Clarity.danger_plate.grow(8.0)
	if not plate.intersects(r):
		return r
	var rows := words.split(" · ")
	if rows.size() == 2:
		r.size = Vector2(maxf(wide.call(rows[0]), wide.call(rows[1])), 46.0)
		r.position.y -= 20.0   # its foot stays: the ship bar is under it
	if plate.intersects(r):
		r.position.y = plate.position.y - r.size.y
	return r


## A dark chip with the trouble's icon and words; returns its width.
func _chip(p: Vector2, kind: String, words: String, two := false) -> float:
	chips_drawn.append(words)
	chips_at.append(Rect2(global_position + p, Vector2(40.0 + _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x, 26.0)))
	var fs := 14
	var tx := 30.0 if _tex.has(kind) else 10.0   # no sign: no hole where one would stand
	var rows := words.split(" · ") if two else PackedStringArray([words])
	var w := 0.0
	for row in rows:
		w = maxf(w, tx + _font.get_string_size(row, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 10.0)
	var r := Rect2(p, Vector2(w, 6.0 + 20.0 * rows.size()))
	var col: Color = COL[kind]
	var pulse := 0.55 + 0.45 * sin(_t * 6.0)
	draw_rect(r, Color(0.03, 0.04, 0.07, 0.88))
	draw_rect(r, Color(col, pulse), false, 1.5)
	if _tex.has(kind):
		draw_texture_rect(_tex[kind], Rect2(p + Vector2(5, 3), Vector2(20, 20)), false, col)
	for k in rows.size():
		_text(p + Vector2(tx, 18.0 + 20.0 * k), rows[k], fs, Color(1, 1, 1, 0.95))
	return w


## The fire row stands out (vision 23 Dec: amber plate, fire symbol) and its
## arrival never moves another prompt. The stack grows upward from the bottom:
## a fire takes over the fix row's place when there was one, else it stands on
## top of the stack, where nothing has to make room.
var _danger_top := false
var _had_fix := false
const DANGER_ICON := 26.0

## What the plate says: a boarder can stop it, the ship's own crew cannot.
static func charge_words(s: Node, enemy: bool) -> String:
	if ShipSystems.armed(s):
		return "CHARGES ARMED: off any moment\nevery inner door is open" if enemy else "CHARGE ARMED: off any moment"
	var left := maxi(1, ceili(Defs.DETONATE_HOLD - s.charge_hold - 0.05))
	return ("CHARGES GO OFF IN %d s\nevery inner door is open" if enemy else "CHARGE GOING OFF  %d s") % left


## [KEY, what it does] for a boarder: the key only at a charge (vision, 24 Dec).
static func charge_act(s: Node, at: Vector3) -> Array:
	var i: int = ShipInterior.work_target(s, at, false)
	if i >= 0 and s.types[i] == "charge" and s.hp[i] > 0.0:
		return [("HOLD " + Keybinds.label("fix")), "defuse it: calls the blast off"]
	return ["", "go to a CHARGE"]


## An armed strange seed in the room you stand in: [words, [KEY, what it does]],
## [] = none. Its crew calls it off, a boarder breaks it; the key only at the
## part, and no order that can no longer be met (vision, 24 Dec).
const SEED_SPARE := 1.5   # s to see it and act, on top of the way and the breaking

var seed_drawn := []   # guard and notice: its two lines last frame, [] = none
var seed_row := Rect2()   # guard: the small row under a worse plate

static func seed_words(s: Node, at: Vector3, tile: Vector3i, own: bool, me: Dictionary, works: bool, held := false) -> Array:
	var i: int = s.seed_part
	var secs := Boarding.seed_left(s, i)
	if secs < 0.0 or not i in ShipInterior.tiles(s).get(tile, []) and not ShipInterior.in_reach(s, at, i):
		return []
	var act := []
	var close: bool = Boarding.part_at(s, tile) == i if own else ShipInterior.work_target(s, at, false) == i
	var there := close and works
	var need := 0.0 if there else ShipInterior._reach_dist(s, at, i) / Defs.WALK_SPEED + SEED_SPARE
	if not own:
		need += s.hp[i] / (Defs.SABOTAGE_RATE * Skill.rate(me, "fight"))
		if there and not held:
			need += SEED_SPARE
	if secs < need:
		act = ["", "too late: leave this system"]
	elif own:
		act = [Keybinds.label("use"), "call it off"] if there else ["", "put down what you carry to call it off" if close else "step to it to call it off"]
	else:
		act = ["HOLD " + Keybinds.label("fix"), "break it"] if there else ["", "turn to it to break it" if close else "step to it to break it"]
	return ["STRANGE SEED ARMED   %d s" % maxi(1, ceili(secs)), act]


var run_drawn := Rect2()   # guard: the plate
var run_said := []   # guard: its key line
const CHARGE_NEAR := 8.0   # m: twice the reach of the blast


## The pilot of this ship is holding K and a charge is near you.
static func charge_alarm(s: Node, at: Vector3) -> bool:
	return s != null and s.charge_hold > 0.0 and ShipSystems.charge_near(s, at - Vector3(0, ShipInterior.BODY_Y - s.CELL / 2.0, 0)) <= CHARGE_NEAR
const DANGER_PLATE := Color(0.42, 0.23, 0.0, 0.94)
const NO_HELP_PLATE := Color(0.05, 0.03, 0.04, 0.94)   # under the octagon: no amber, nothing to put right


## The seat beside you is in a room that hurts whoever sits down: first the way
## out or the cure (vision, 24 Dec). With no air anywhere and nothing to mend, the
## seat is all that is left and stays offered.
func _seat_harms(s: Node) -> bool:
	if s.fires.is_empty() and s.air_low.is_empty() or s.team != int(controller.my().get("team", -1)):
		return false
	var seat: String = arena.nearest_free_seat(s, controller._walk_pos)
	if seat == "":
		return false
	var at := ShipInterior.seat_tile(s, seat)
	var over: Control = controller._crew_overlay
	if room_burns(s, at):
		return not Skill.race(controller.my()).has("fireproof")
	return over._no_air(s, at) and (not over.cure(s, at).is_empty() or Hazards.refuge(s, controller._walk_pos) != null)


## The big plate has the key and the order: the row under it only counts
## (vision, 24 Dec: two HOLD R for one fire). While you put it out the plate is
## gone, but the key is down already.
var _plate_fix := ""   # the order on the plate that HOLD R carries out

static func under_plate(a: Array, order: String) -> Array:
	var what := str(a[1])
	if order == "" or not is_fix_row(str(a[0])) or not what.to_lower().begins_with(order) or not " % done)" in what:
		return a
	var share := what.get_slice("(", 1).get_slice(" done)", 0)
	if what.begins_with("PUT OUT THE FIRE"):
		return ["", "FIRE: %s out%s" % [share, what.get_slice("done)", 1)]]
	return ["", "HULL BREACH: %s sealed" % share] if what.begins_with("SEAL THE HULL BREACH") else a


static func is_danger_row(what: String) -> bool:
	return what.begins_with("PUT OUT THE FIRE") or what.begins_with("FIRE: ") or what.begins_with("TOO HOT OUT HERE")


## A warning without a key: the same amber plate, a triangle instead of the
## flame, and always above everything else.
static func is_warning_row(what: String) -> bool:
	return what.begins_with("NO SHIELD UP") or what.contains(SHOOTS) or what.contains(SeatFirst.WAY_OUT)


static func warnings_first(acts: Array) -> Array:
	var top := func(a): return is_warning_row(str(a[1])) and not SeatFirst.WAY_OUT in str(a[1])   # that one harms nobody
	return acts.filter(top) + acts.filter(func(a): return not top.call(a))


## What kills you when you do it is never the first row, so never the white one: it
## stands below the order to shoot (vision, 29 Dec).
const DEADLY := "and you with it"

static func deadly_last(acts: Array) -> Array:
	return acts.filter(func(a): return not str(a[1]).ends_with(DEADLY)) + acts.filter(func(a): return str(a[1]).ends_with(DEADLY))


static func is_fix_row(key: String) -> bool:
	return key.to_lower().begins_with("hold ")


## Decided once, as the fire row appears; kept until it is gone.
static func danger_on_top(was: bool, now: bool, had_fix: bool) -> bool:
	return now and (was or not had_fix)


## Stunned: no key does anything, so none is offered; one line says why.
static func acts_now(acts: Array, stun: float) -> Array:
	return acts if stun <= 0.0 else [["", preload("res://scripts/clarity/volley_bar.gd").stun_words(stun) + ": you can't move or act"]]


static func place_danger(acts: Array, top: bool) -> Array:
	if not top:
		return acts
	return acts.filter(func(a): return is_danger_row(str(a[1]))) + acts.filter(func(a): return not is_danger_row(str(a[1])))


## The one line here that saves a life in two seconds: large and where the eye
## is, at INCOMING's height (vision, 23 Dec), never among the key rows.
func _run_plate(vs: Vector2, words: String, act := []) -> void:
	run_said = act
	run_drawn = _big_plate(vs, words, _big_top(), act)


func _seed_row(vs: Vector2, words: String) -> void:
	var top: float = maxf(_big_top(), maxf(run_drawn.end.y, air_drawn[2].end.y if air_drawn.size() > 2 else 0.0) + 8.0)
	var w := _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 24.0
	seed_row = Rect2(vs.x / 2.0 - w / 2.0, top, w, 30.0)
	Clarity.add_block(seed_row)
	draw_rect(seed_row, DANGER_PLATE)
	_text(seed_row.position + Vector2(12.0, 21.0), words, 18, Color.WHITE)


## In a fight the plate keeps one height, with INCOMING's room always free above
## it: it hopped with every volley (vision, 25 Dec).
func _big_top() -> float:
	var top: float = controller.INCOMING_Y
	if controller._incoming.text != "" or Clarity.fighting:
		top += controller.INCOMING_FOOT_H + 12.0 if Clarity.walking else 68.0
	# Taking a ship: both are read, how long it takes and what the air does (QA, 28 Dec).
	var cap: Rect2 = controller._cap_hud.plates if controller._cap_hud != null else Rect2()
	if cap.has_area() and absf(cap.get_center().x - size.x * 0.5) < 60.0 and cap.position.y < top + 100.0:
		top = maxf(top, cap.end.y + 8.0)
	return top


## Large words on the danger plate, at `top` unless a window is there; `act` =
## [KEY, what it does] on a second line; `health` 0..1 = your own bar under it.
func _big_plate(vs: Vector2, words: String, top: float, act := [], health := -1.0, red := false, fact := false) -> Rect2:
	var rows := words.split("\n")
	var fs := 34 if rows.size() == 1 and words.length() < 30 else 26
	var left := 20.0 if fact else 68.0   # no sign, no room kept for one
	var w := 0.0
	for row in rows:
		w = maxf(w, _font.get_string_size(row, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + left + 16.0)
	var kw := 0.0
	if not act.is_empty():
		kw = _font.get_string_size(act[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 16.0 if act[0] != "" else -10.0
		w = maxf(w, left + kw + 10.0 + _font.get_string_size(act[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 16.0)
	var size_ := Vector2(w, (56.0 if rows.size() == 1 else 84.0) + (0.0 if act.is_empty() else 36.0) + (24.0 if health >= 0.0 else 0.0))
	var win: Control = controller._window   # OUTSIDE: it lies over this plate (QA r21)
	var r := Rect2(controller.incoming_place(size_.x, size_.y, vs.x, top, [Net.quiet_rect(), Clarity.card_rect(),
		Rect2(win.position, win.size) if win != null and win.visible else Rect2(),
		controller._incoming_rect] + Clarity.card_windows), size_)   # INCOMING may stand on two lines (QA r30)
	Clarity.add_block(r)
	Clarity.danger_plate = r
	Clarity.danger_plate_frame = Engine.get_process_frames()
	draw_rect(r, NO_HELP_PLATE if red or fact else DANGER_PLATE)
	draw_rect(r, DangerSign.RED if red else Color.WHITE if fact else COL.fire, false, 3.0)
	var m := Vector2(r.position.x + 36.0, r.get_center().y + 2.0)
	if red:   # nothing can be done about it: the other form (vision, 29 Dec)
		DangerSign.octagon(self, _font, m, 20.0)
	elif not fact:
		draw_colored_polygon(PackedVector2Array([m + Vector2(0, -20), m + Vector2(20, 15), m + Vector2(-20, 15)]), COL.fire)
		draw_line(m + Vector2(0, -8), m + Vector2(0, 5), Color.BLACK, 4.5)
		draw_circle(m + Vector2(0, 10.5), 2.6, Color.BLACK)
	for k in rows.size():
		var q := r.position + Vector2(left, (40.0 if rows.size() == 1 else 35.0) + 34.0 * k)
		draw_string_outline(_font, q, rows[k], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, Color.BLACK)
		draw_string(_font, q, rows[k], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	if health >= 0.0:
		# The bar over your head on foot, the same colours: at a seat nothing
		# else tells how long you have (QA r24).
		var hy := r.end.y - 26.0
		_text(Vector2(r.position.x + 68.0, hy + 11.0), "HEALTH", 13, Color.WHITE)
		var hb := Rect2(r.position.x + 126.0, hy, size_.x - 142.0, 13.0)
		draw_rect(hb.grow(1.0), Color(0, 0, 0, 0.95))
		draw_rect(Rect2(hb.position, Vector2(hb.size.x * health, hb.size.y)), preload("res://scripts/interior/crew_overlay.gd").health_col(health))
		for k in range(1, 4):
			draw_line(Vector2(hb.position.x + hb.size.x * k / 4.0, hb.position.y), Vector2(hb.position.x + hb.size.x * k / 4.0, hb.end.y), Color(0, 0, 0, 0.8), 1.5)
		draw_rect(hb, Color.WHITE, false, 1.0)
	if not act.is_empty():
		var kr := Rect2(r.position + Vector2(left, size_.y - 37.0 - (24.0 if health >= 0.0 else 0.0)), Vector2(kw, 25.0))
		if act[0] != "":
			draw_rect(kr, Color(0.05, 0.07, 0.12, 0.95))
			draw_rect(kr, Clarity.ACT, false, 1.5)
			Clarity.key_string(self, _font, kr.position + Vector2(8.0, 18.0), act[0], 16, Clarity.ACT)
		_text(Vector2(kr.position.x + kw + 10.0, kr.position.y + 19.0), act[1], 18, Color.WHITE if red or fact else Clarity.ACT)
	return r


## The same without its order: one line, right under what stands above it.
func _small_plate(vs: Vector2, words: String, red := false, fact := false) -> Rect2:
	var left := 12.0 if fact else 36.0
	var w := _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + left + 10.0
	var r := Rect2(controller.incoming_place(w, 28.0, vs.x, _big_top(), [Net.quiet_rect(), Clarity.card_rect(), controller._incoming_rect] + Clarity.card_windows), Vector2(w, 28.0))
	Clarity.add_block(r)
	draw_rect(r, NO_HELP_PLATE if red or fact else DANGER_PLATE)
	draw_rect(r, DangerSign.RED if red else Color.WHITE if fact else COL.fire, false, 2.0)
	var m := r.position + Vector2(19.0, 15.0)
	if red:
		DangerSign.octagon(self, _font, r.position + Vector2(18.0, 14.0), 10.0)
	elif not fact:
		draw_colored_polygon(PackedVector2Array([m + Vector2(0, -10), m + Vector2(11, 8), m + Vector2(-11, 8)]), COL.fire)
		draw_line(m + Vector2(0, -4), m + Vector2(0, 3), Color.BLACK, 2.5)
		draw_circle(m + Vector2(0, 5.6), 1.5, Color.BLACK)
	_text(r.position + Vector2(left, 20.0), words, 16, Color.WHITE)
	return r


## The air where you are, seated or on foot (Hazards.breath), and the plate it
## puts at the centre while it costs you health.
var _breath := {}
var _burns := false       # your room is on fire, and fire hurts you
var air_drawn := []   # guard: [words, act, rect, health shown] of the plate last frame, [] = none

const SHOOTS := " SHOOTS YOU"
const DYING := 0.25   # of your health: no more fixing, out (vision, 23 Dec)

func _health() -> float:
	var me: Dictionary = controller.my()
	return clampf(float(me.get("hp", Skill.top_hp(me))) / Skill.top_hp(me), 0.0, 1.0)


## The plate says you are dying: the words of the work at hand wait.
func dying_now() -> bool:
	return visible and not air_drawn.is_empty() and (air_drawn[1][1] == DYING_OUT or str(air_drawn[1][1]).begins_with("stand up: "))


## Who shoots at you on your own side's ship, "" = nobody.
func _shooter() -> String:
	var foe: String = arena.boarder_on_you()
	return "" if foe == "" else foe + SHOOTS


## At your seat: no air soon, or dying. INCOMING gives its place to that.
func get_out_now() -> bool:
	return visible and not air_small and not air_drawn.is_empty() and (str(air_drawn[0]).begins_with("NO AIR") or shot_now() or dying_now())


## The plate says that a boarder shoots at you.
func shot_now() -> bool:
	return visible and not air_drawn.is_empty() and str(air_drawn[0]).ends_with(SHOOTS)


## On foot: is a fire or a hole near enough for the repair key?
func _in_reach(kind: String) -> bool:
	return Hazards.at_hand(controller.arena.ships.get(controller.my().get("walk", 0)), controller._walk_pos).get("kind", "") == kind \
		if controller.my().get("walk", 0) != 0 and controller.arena.ships.has(controller.my().walk) else false


## A hole at an open door to a lost room: one tap shuts it, sealing takes 9 s
## (vision, 24 Dec; QA, 25 Dec: the plate still ordered the seal beside it).
const SHUT_IT := "shut the door: it holds the air"
func _door_order() -> String:
	var s: Node = arena.ships[controller.my().walk]
	var at: Vector3 = controller._walk_pos
	var hole: Vector3i = Hazards.leak_now(s, ShipInterior.tile_of(at))[1]
	var door: Array = Hazards.hole_door(s, hole)
	if door.is_empty() or ShipInterior.use_door(s, at, controller._face_yaw) != door:
		return ""
	return SHUT_IT


const MEND_HOLE := "seal the hull breach: follow the arrow"
const MEND_FIRE := "put out the fire: follow the arrow"
const LEAVE := "leave: follow the arrow"
const DYING_OUT := "you are dying: follow the arrow"
var leaving := false   # the plate sends you out: the one arrow leads to a room with air
var nobody := false    # the plate says that nobody flies

var nearer := 0        # the friend on foot who is led to the empty helm instead of you, 0 = you are

const NOBODY := "NOBODY FLIES"
const HELM_FS := 13
const HELM_H := 18.0
var helm_drawn: Array = []   # guard: what stands there while nobody flies (HelmLines)
const NOBODY_AFTER := 1.5   # s: a bot that takes over at once is no news
var _empty_for := 0.0
var _i_flew := 0       # the ship whose helm I left myself: I know
const LEFT_FOR := 12.0  # s: as long as the seat is held for me (Autopilot); then only a job the fight needs keeps the plate away


## Why nobody can fly: the cockpit was never built. "" = it stands, or it was shot,
## which has its own words (QA, 29 Dec: "go to the cockpit", and there was none).
static func no_cockpit(s: Node) -> String:
	var i := ShipInterior.seat_part(s, "helm")
	if i < 0 or s.hp[i] > 0.0 and s.ghost[i] == 0 or not RefitYard.unmade(s, i):
		return ""
	var place: String = SeatSwap.place(s, "helm").to_lower()
	return "the yard builds the %s when the shooting stops" % place if RefitYard.in_yard(s) else "no %s yet · a dock builds it" % place


var _fact_said := ""    # the words that stand, since when, and when last
var _fact_from := -9.0
var _fact_at := -9.0

## A fact, nothing to put right: white, no sign, no order (vision, 29 Dec). Big for
## AIR_BIG s, then one line as long as it is true.
func _no_cockpit_plate(vs: Vector2, why: String) -> void:
	nobody = true
	var act := ["", why]
	if why != _fact_said or _t - _fact_at > 2.0:
		_fact_said = why
		_fact_from = _t
	_fact_at = _t
	var small := _t - _fact_from > AIR_BIG   # it lay where a gunner aims
	air_drawn = [NOBODY, act, _small_plate(vs, "%s: %s" % [NOBODY, why], false, true) if small else _big_plate(vs, NOBODY, _big_top(), act, -1.0, false, true), -1.0]


## I stood up from this ship's helm to do something.
func left_helm(s: Node) -> bool:
	return _i_flew == s.ship_id


## Nobody at the helm while somebody shoots (the bot fled the cockpit): below
## fire and air, on foot only.
func _nobody_plate(vs: Vector2) -> void:
	var s = arena.ships.get(controller.my().get("walk", 0))
	var over: Control = controller._crew_overlay
	if s == null or over == null or s.team != controller.my().get("team", -1) or not over._cockpit_empty(s):
		_empty_for = 0.0
		if s != null and "helm" in arena.drone_seats(s):
			_i_flew = 0   # a bot had it since
		return
	_empty_for += get_process_delta_time()
	if over._hushed("job_seat"):   # a lesson that keeps you on foot: its own order stands alone
		return
	var unbuilt := no_cockpit(s)
	if unbuilt != "":
		if _empty_for >= NOBODY_AFTER and over.action.is_empty():
			_no_cockpit_plate(vs, unbuilt)
		return
	if _empty_for < NOBODY_AFTER or left_helm(s) and (_empty_for < LEFT_FOR or over.mends_first(s)) or not over.action.is_empty():   # at work: the bar over your head has the place
		return
	_i_flew = 0   # told once, it stands until somebody sits
	var place: String = SeatSwap.place(s, "helm").to_lower()
	var act := ["", "go to the " + place]
	var at := ShipInterior.seat_tile(s, "helm")
	# Somebody else is led there, or to the boarder at its door, or to what makes
	# its air bad: their name, and the arrow has another job for you. Known before
	# any order is chosen: the arrow reads it, and turned every frame otherwise.
	var helm: int = ShipInterior.seat_part(s, "helm")
	var airless: bool = over._no_air(s, at)
	var c: Array = over.cure(s, at) if airless else []
	var mine: int = multiplayer.get_unique_id()
	if arena.nearest_free_seat(s, controller._walk_pos) != "helm" and over.share.has_job(mine) and not over.share.job_of(mine) in ([helm] if c.is_empty() else [helm, c[1]]):
		for job: int in [helm, over.DOOR_JOB - helm] + ([] if c.is_empty() else [c[1]]):
			if nearer == 0:
				nearer = over.share.whose(job)
	if over.door_job != 0 and over.job_part == over.door_job and not over.troubles_said.is_empty():
		# The arrow leads to the boarder at that door: the plate says the same.
		act = ["", "a boarder is at the %s: stop them first" % over.door_word.to_lower()]
		nobody = true
		air_drawn = [NOBODY, act, _big_plate(vs, NOBODY, _big_top(), act), -1.0]
		return
	if not over.troubles_said.is_empty() and over.troubles_said[0] == "FIRE" and Hazards.same_room(s, over.job_at, at):
		# "Go to the cockpit" into its fire, while the arrow led to the extinguisher.
		act = ["", "fire in the %s: put it out first" % place]
		nobody = true
		air_drawn = [NOBODY, act, _big_plate(vs, NOBODY, _big_top(), act), -1.0]
		return
	# A fire that goes before flying, and it is mine.
	if over.before_fly and over.share.urgent.has(over.job_part) and not over.troubles_said.is_empty() and over.troubles_said[0] == "FIRE":
		nobody = true
		act = ["", "fire %s: put it out first" % over.share.urgent[over.job_part]]
		air_drawn = [NOBODY, act, _big_plate(vs, NOBODY, _big_top(), act), -1.0]
		return
	if nearer != 0:
		nobody = true
		act = ["", "%s is nearer to the %s" % [SeatSwap.who(nearer), place]]
		air_drawn = [NOBODY, act, _big_plate(vs, NOBODY, _big_top(), act), -1.0]
		return
	# Another hole lies on the way there: the arrow leads to that one first.
	var first_way: bool = not c.is_empty() and over.job_part != c[1] and over.way_shut(s, helm)
	if airless and not first_way:
		# No order that the plate inside takes back (QA r54: in and out nine
		# times until the ship was dead): first what ends it, else said plainly.
		if _health() <= over.FIT:
			return
		# Where no hand can end it nobody is sent in (vision, 24 Dec).
		act = ["", "no air in the " + place if c.is_empty() else "no air in the %s: %s first" % [place, {"HULL BREACH": "seal the hull breach",
			"FIRE": "put out the fire", "BROKEN": "repair the " + ShipInterior.part_name(s.types[c[1]])}[c[0]]]]
		nobody = true
		air_drawn = [NOBODY, act, _big_plate(vs, NOBODY, _big_top(), act), -1.0]
		return
	nobody = true
	if over.way_shut(s, ShipInterior.seat_part(s, "helm")):
		act = ["", ("no air" if not s.air_low.is_empty() else "fire") + " on the way to the " + place]
	if arena.nearest_free_seat(s, controller._walk_pos) == "helm":
		act = [Keybinds.fmt("{man}").to_upper(), "fly the ship"]
	air_drawn = [NOBODY, act, _big_plate(vs, NOBODY, _big_top(), act), -1.0]


var air_small := false   # the plate is only its words and seconds: the cockpit's plate has the order

## The same at a gun (vision, 28 Dec): with two people aboard the gunner shot on
## while the ship drifted, and read nothing. Who left the helm for a job and is
## alive has the seconds the seat is held for them. A lesson holds the ship still
## for you, and its card says so.
var _pilot := 0        # who flew last
func _nobody_flies(vs: Vector2) -> void:
	var s: Node = arena.ships.get(controller.my().ship)
	var over: Control = controller._crew_overlay
	if s == null or over == null:
		return
	for p: int in arena.crew:
		if arena.crew[p].get("ship", 0) == s.ship_id and arena.crew[p].get("seat", "") == "helm":
			_pilot = p
	if not over._cockpit_empty(s):
		_empty_for = 0.0
		return
	_empty_for += get_process_delta_time()
	var unbuilt := no_cockpit(s)
	if unbuilt != "":
		if _empty_for >= NOBODY_AFTER:
			_no_cockpit_plate(vs, unbuilt)
		return
	var was: Dictionary = arena.crew.get(_pilot, {})
	var at_work: bool = was.get("walk", 0) == s.ship_id and float(was.get("dead", 0.0)) <= 0.0
	if over._hushed("job_seat") or controller.in_lesson() and arena.tutorial.safe() or _empty_for < (LEFT_FOR if at_work else NOBODY_AFTER):
		return
	nobody = true
	var place: String = SeatSwap.place(s, "helm").to_lower()
	var act := []
	var who := JobShare.who_flies(arena, s, over)   # one goes, not every gunner
	if over._no_air(s, ShipInterior.seat_tile(s, "helm")):
		act = ["", "no air in the " + place]
	elif who == multiplayer.get_unique_id():
		act = [Keybinds.fmt("{man}").to_upper(), "stand up, go to the " + place]
	elif arena.crew.get(who, {}).get("walk", 0) == s.ship_id and not (who == _pilot and over.mends_first(s)):   # the arrow leads them there
		act = ["", "%s goes to the %s" % [SeatSwap.who(who), place]]
	air_drawn = [NOBODY, act if not act.is_empty() else ["", ""], _big_plate(vs, NOBODY, _big_top(), act), -1.0]


func _air_plate(vs: Vector2, seated: bool) -> void:
	air_drawn = []
	air_small = false
	leaving = false
	takes_ship = false
	no_way = false
	going_round = false
	nobody = false
	nearer = 0
	if controller.my().get("dead", 0.0) > 0.0:
		_i_flew = 0   # shot out of the seat is not standing up
	if seated:
		_i_flew = int(controller.my().ship) if controller.my().seat == "helm" else 0
		if _i_flew != 0:
			_empty_for = 0.0   # the next time I stand up counts from there
	if Clarity.dialog_open():
		return
	# Somebody shoots at you: before fire and air, which kill slower (vision, 24 Dec).
	# On foot a row at the bottom says it: a plate here would hide the shooter.
	var shot := _shooter()
	if shot != "":
		if seated:
			var up := [Keybinds.fmt("{man}").to_upper(), "stand up and shoot back"]
			air_drawn = [shot, up, _big_plate(vs, shot, _big_top(), up, _health()), _health()]
		return
	if _breath.is_empty():
		return
	if not seated and _t - _safe_at < SAFE_SAYS and _breath.back and not _burns:
		air_small = true
		air_drawn = [_safe_words(), ["", ""], _small_plate(vs, _safe_words(), false, true), -1.0]
		return
	var words := ""
	var act := []
	var ends := -1.0
	var why_here := ""
	if seated:
		var ship: Node = arena.ships[controller.my().ship]
		ends = Hazards.air_ends(ship, ShipInterior.seat_tile(ship, controller.my().seat), controller.my())
	if _burns:
		words = "THIS ROOM: FIRE"
		act = air_act("FIRE in this room", seated, false, _in_reach("fire"))
	elif seated and ends > 0.0:
		# From the first hole on: the clock the pilot is on (vision, 24 Dec).
		words = "NO AIR HERE IN %d s" % ceili(ends)
		why_here = Hazards._why_cached(arena.ships[controller.my().ship], ShipInterior.seat_tile(arena.ships[controller.my().ship], controller.my().seat))
		act = air_act(Hazards._why_cached(arena.ships[controller.my().ship], ShipInterior.seat_tile(arena.ships[controller.my().ship], controller.my().seat)), true, false, true, _source())
	elif _breath.left >= 0.0:
		words = air_words(_breath.air)
		var why: String = _breath.why
		why_here = why
		var mend := ""
		if not seated:
			var ship: Node = arena.ships[controller.my().walk]
			var here := ShipInterior.tile_of(controller._walk_pos)
			var over: Control = controller._crew_overlay
			# Fit, and a hole or a fire takes the air: end it.
			var c: Array = over.mend_here(ship)
			if not c.is_empty() and c[0] in ["HULL BREACH", "FIRE"]:
				why = c[0] + " in this room"
				if not Hazards.same_room(ship, here, c[2]):
					mend = MEND_FIRE if c[0] == "FIRE" else MEND_HOLE
		if mend == "" and not seated and why.begins_with("HULL BREACH in this room"):
			mend = _door_order()
		act = [Keybinds.fmt("{use}").to_upper(), mend] if mend == SHUT_IT else ["", mend] if mend != "" else air_act(why, seated, not seated and _at_o2(), _in_reach("fire" if why.begins_with("FIRE") else "breach"), _source())
	else:
		if not seated:
			if seed_drawn.is_empty():
				_nobody_plate(vs)
		elif controller.my().seat != "helm":
			_nobody_flies(vs)
		return
	# A boarder can mend nothing here: {fix} breaks things on an enemy ship.
	var foe: bool = not seated and arena.ships.has(controller.my().walk) and not Hulk.ours(arena.ships[controller.my().walk], int(controller.my().team))
	if foe:
		act = ["", LEAVE]
	# Cut off from the ship: nothing to mend from here, staying kills (vision, 29 Dec).
	# A hole in this very room: with a way home that is the order, one alone (QA, 29 Dec);
	# without one the hole is still worth closing.
	var hole_here := why_here.contains("this room")
	if not foe and not seated and woke and _breath.left >= 0.0:
		_woke_plate(vs)
		return
	if not foe and not (hole_here and why_here.begins_with("FIRE")) and not _burns:
		var on_ship: Node = arena.ships[controller.my().ship if seated else controller.my().walk]
		var off := WayRound.cut(on_ship, ShipInterior.seat_tile(on_ship, controller.my().seat) if seated else ShipInterior.tile_of(controller._walk_pos))
		if not off.is_empty() and not (hole_here and off.way.is_empty()) and (seated or Hazards.refuge(on_ship, controller._walk_pos) == null):
			var price: String = WayRound.PRICE if ShipSystems.in_fight(on_ship, arena) else ""
			var left := _health() if seated else -1.0
			if off.way.is_empty():
				# She can still fire until the air is gone: told once, then one line.
				if _t - _cut_at > 2.0:
					_cut_from = _t
				_cut_at = _t
				no_way = true
				air_small = _t - _cut_from > AIR_BIG
				act = ["", "" if air_small else NO_WAY]
				if air_small and seated and ends <= 0.0 and controller.life_left < INF:   # the big plate had your health: the line says how long (vision, 29 Dec)
					words = LAST % maxi(1, floori(controller.life_left))
				air_drawn = [words, act, _small_plate(vs, words, true) if air_small else _big_plate(vs, words, _big_top(), act, left, true), -1.0 if air_small else left]
				return
			going_round = not seated
			act = [Keybinds.fmt("{man}").to_upper(), "stand up, %s round outside%s" % [WayRound.metres(off.way), price]] if seated \
				else ["", "go %s round outside%s" % [WayRound.metres(off.way), price]]
			air_drawn = [words, act, _big_plate(vs, words, _big_top(), act, left), left]
			return
	var hp := _health()
	# In your seat the seconds you last say it, where they can be counted (vision, 24 Dec).
	if (hp <= DYING if not seated or controller.life_left == INF else controller.way_out_first):
		act = [Keybinds.fmt("{man}").to_upper(), "stand up: you are dying here"] if seated else ["", DYING_OUT]
	if not seated and act[1] in [LEAVE, DYING_OUT]:
		var on = arena.ships.get(controller.my().get("walk", 0))
		if on != null and Hazards.refuge(on, controller._walk_pos) != null:
			leaving = true
		elif foe:
			act = ["", "%s: get off this ship" % ("you are dying" if hp <= DYING else "no safe room" if _burns else "no room has air")]
		elif _burns and act[1] == DYING_OUT:
			act = ["", "you are dying: put out the fire"]   # nowhere to go: no arrow is promised
		else:   # no room has air: only the hole is left to mend
			if hp <= DYING and not on.breaches.is_empty():
				act = ["", "you are dying: seal the hull breach"]
			else:
				act = ["", "no room has air: seal the hull breach" if not on.breaches.is_empty() else "no room has air"]
	# What ends the ship sooner has the plate and the order: the air says only how
	# long you last (vision, 24 Dec). Under GET_OUT s the way out has it.
	if seated and controller.ship_first:
		air_small = true
		words = ("FIRE HERE: you last %d s" if _burns else LAST) % maxi(1, floori(controller.life_left))
		air_drawn = [words, ["", ""], _small_plate(vs, words), -1.0]
		return
	if seated and NearEnd.ordering and not controller.way_out_first:
		air_small = true
		air_drawn = [words, ["", ""], _small_plate(vs, words), -1.0]
		return
	if seated and ends > 0.0 and not _burns and not controller.way_out_first and _air_line(ends):
		air_drawn = [words, ["", ""], _small_plate(vs, words), -1.0]
		return
	# On foot the bar over your head stands right under the plate.
	# The arrow sends you for the extinguisher first: the plate has the fact, no second order (QA, 29 Dec).
	if not seated and act == ["", TO_FIRE] and str(controller._crew_overlay.job_said).begins_with("EXTINGUISHER"):
		act = ["", ""]
	air_drawn = [words, act, _big_plate(vs, words, _big_top(), act if act != ["", ""] else [], hp if seated else -1.0), hp if seated else -1.0]


## You woke in a room without air (vision, 29 Dec: nobody wakes where they die before
## they can read): the way to air comes before any work, with the seconds you last. No
## room has any: the plate says so, and what brings it back; the arrow leads there.
var woke := false   # since you woke you have not stood in good air
var _was_dead := false

func _look_woke() -> void:
	var me: Dictionary = controller.my()
	if float(me.get("dead", 0.0)) > 0.0:
		_was_dead = true
		woke = false
		return
	var on = arena.ships.get(int(me.get("walk", 0)))
	if on == null:
		woke = false
		if int(me.get("ship", 0)) != 0:   # woke at a station: its own plate speaks
			_was_dead = false
		return
	var here := ShipInterior.tile_of(controller._walk_pos)
	if _was_dead:
		_was_dead = false
		woke = true
		_woke_why = ""
	if not woke:
		return
	var air := Hazards.breath(on, here, me)
	if air.why != "":
		_woke_why = air.why
	if Hazards.good_air(on, here) or air.left < 0.0:
		woke = false
		if air.back and _woke_why != "":   # mended: from this second the room hurts nobody
			_safe_at = _t


## What brought the air back, once and white, where the plate stood (vision, 29 Dec).
const SAFE_SAYS := 4.0   # s
var _woke_why := ""
var _safe_at := -100.0

func _safe_words() -> String:
	var what := "AIR BACK"
	if _woke_why.ends_with("has no power"):
		what = "POWER BACK"
	elif _woke_why.begins_with("HULL BREACH"):
		what = "BREACH SEALED"
	elif _woke_why.begins_with("FIRE"):
		what = "FIRE OUT"
	return what + " · air returns, this room is safe"


var takes_ship := false   # the plate sends you to a ship: no arrow leads elsewhere
const CURE_SPARE := 3.0   # s to spare on the way to the repair that brings the air back

func _woke_plate(vs: Vector2) -> void:
	var on: Node = arena.ships[controller.my().walk]
	var last := Hazards.lasts(on, controller._walk_pos, controller.my())
	var words: String = ("FIRE HERE: you last %d s" if _burns else LAST) % maxi(1, floori(last)) if last < INF else air_words(_breath.air)
	var act := ["", LEAVE if _health() > DYING else DYING_OUT]
	leaving = Hazards.refuge(on, controller._walk_pos) != null
	var why: String = _breath.why
	if leaving and act[1] == LEAVE and not _burns and why.begins_with("HULL BREACH in this room") and _in_reach("breach"):
		act = ["", "leave by the arrow, or seal the breach here"]   # the key row offers that (vision)
	if not leaving:
		var mend: Array = controller._crew_overlay.cure(on, ShipInterior.tile_of(controller._walk_pos))
		# Only a repair that fits into the seconds left is an order (vision, 29 Dec).
		# Too hurt for it the arrow leads nobody there: then it is none either.
		var fits: bool = not mend.is_empty() and controller._crew_overlay._fit_for(on, mend[2]) and controller._crew_overlay.cure_secs(on, controller._walk_pos, mend) < last - CURE_SPARE
		var ship_out: String = arena.economy.rejoin_hint(int(controller.my().team)) if not fits and Outpost.is_base(on) and arena.economy else ""
		if ship_out.begins_with("take") or ship_out.begins_with("join"):   # a ship has air
			takes_ship = true
			var cause := "the reactor is " + ("gone" if mend.is_empty() else "broken") if why.ends_with("has no power") else "no room has air"
			act = ["Y", cause + ": " + ship_out.get_slice(" (", 0).get_slice(" or ", 0)]
		elif why.begins_with(NO_AIR_MADE) or mend.is_empty():
			act = air_act(why, false, _at_o2(), true, _source())
			if act[1] == LEAVE:
				act = ["", "no room has air"]
			elif act[0] == "":
				act = ["", "no room has air. " + act[1]]
		else:
			act = ["", "no room has air: " + ("put out the fire" if mend[0] == "FIRE" else "seal the hull breach")]
	air_drawn = [words, act, _big_plate(vs, words, _big_top(), act), -1.0]


const NO_WAY := "cut off, no way out: you will respawn"
var going_round := false   # on foot: the plate sends you round outside, the arrow leads there
const LAST := "NO AIR HERE: you last %d s"
const AIR_BIG := 3.0    # s the plate stands big, then it is one line: it lay on the target for half a minute (vision, 29 Dec)
const AIR_LAST := 10.0  # s before the end it is big again
var no_way := false   # no air, no way out: the weapon bar speaks of no staying
var _cut_from := -1.0   # the same for the plate without a way out
var _cut_at := -9.0
var _air_from := -1.0   # when this count began, and when it last stood
var _air_at := -9.0

## True while NO AIR HERE IN 27 s is only its line.
func _air_line(ends: float) -> bool:
	if _t - _air_at > 2.0:
		_air_from = _t
	_air_at = _t
	return _t - _air_from > AIR_BIG and ends > AIR_LAST


## A friend wants my station (SeatSwap): once and small, over the weapon bar.
## What saves you goes before it, and it covers nothing that is there.
var _knocked := {}       # the question that was heard
var asked_drawn := []   # guard: [words, rect] of the row last frame, [] = none

func _asked_row(vs: Vector2) -> void:
	var was: Rect2 = asked_drawn[1] if not asked_drawn.is_empty() else Rect2()
	asked_drawn = []
	var a: Dictionary = controller.my().get("asked", {})
	if a.is_empty():
		_knocked = {}
	if a.is_empty() or not air_drawn.is_empty() or controller._incoming.text != "" or Clarity.dialog_open() or arena.person_stun(multiplayer.get_unique_id()) > 0.0:
		return
	var who := SeatSwap.who(a.by)
	var words := "%s wants your station" % (who if who.length() <= 16 else who.left(15) + "…")
	var cap := Keybinds.label("man")
	var act := "give it to them"
	var w1 := _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var kw := _font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 16.0
	var w := 12.0 + w1 + 16.0 + kw + 8.0 + _font.get_string_size(act, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 12.0
	var vb: Control = controller._volley_bar
	var bar := vb.get_global_rect() if vb != null and vb.visible and vb.shows else Rect2(vs.x / 2.0, vs.y - 110.0, 0.0, 0.0)
	var r := Rect2(clampf(bar.get_center().x - w / 2.0, 8.0, vs.x - w - 8.0), bar.position.y - 58.0, w, 34.0)
	var there := Clarity.all_blocks().filter(func(b): return b != was)
	for k in 12:
		var hit := there.filter(func(b): return b.intersects(r))
		if hit.is_empty():
			break
		r.position.y = minf(r.position.y - 4.0, (hit[0] as Rect2).position.y - r.size.y - 4.0)
	Clarity.add_block(r)
	draw_rect(r, Color(0.02, 0.03, 0.06, 0.9))
	draw_rect(r, Color(1, 1, 1, 0.75), false, 1.5)
	_text(r.position + Vector2(12.0, 23.0), words, 16, Color.WHITE)
	var kr := Rect2(r.position + Vector2(12.0 + w1 + 16.0, 5.0), Vector2(kw, 24.0))
	draw_rect(kr, Color(0.05, 0.07, 0.12, 0.95))
	draw_rect(kr, Clarity.ACT, false, 1.5)
	Clarity.key_string(self, _font, kr.position + Vector2(8.0, 17.5), cap, 15, Clarity.ACT)
	_text(Vector2(kr.end.x + 8.0, r.position.y + 23.0), act, 16, Clarity.ACT)
	asked_drawn = ["%s: %s %s" % [words, cap, act], r]
	if _knocked != a:   # with the row, once for each time they ask
		_knocked = a.duplicate()
		Sfx.ui("seat_knock", Sfx.level("seat_knock") + 4.0)   # ui() takes 4 off


## A fire anywhere in the room of tile t: it is at you in seconds.
static func room_burns(s: Node, t: Vector3i) -> bool:
	return Hazards.room_burns(s, t)


## In reach of a broken O2 generator: only there HOLD R mends it.
func _at_o2() -> bool:
	var s = arena.ships.get(controller.my().get("walk", 0))
	return s != null and range(s.types.size()).any(func(i): return s.types[i] == "o2" and not s.ghost[i] and s.hp[i] <= 0.0 and ShipInterior.in_reach(s, controller._walk_pos, i))


static func air_words(a: float) -> String:
	return "THIS ROOM: NO AIR" if a < 5.0 else "THIS ROOM: LOW AIR %d %%" % roundi(a)


const NO_AIR_MADE := "NO AIR IS COMING: "

## What feeds the ship I am aboard: its reactor, or a shuttle's power core.
func _source() -> String:
	var me: Dictionary = controller.my()
	var s = arena.ships.get(int(me.get("walk", 0)), arena.ships.get(int(me.get("ship", 0))))
	return "reactor" if s == null else preload("res://scripts/clarity/supply_bars.gd").source_name(s).to_lower()


const TO_FIRE := "step to the fire"

## [KEY, words]: what saves you, from why the air goes. When the ship makes no
## air the line names the true cause; a key stands there only if it cures it.
static func air_act(why: String, seated: bool, at_o2 := false, in_reach := true, source := "reactor") -> Array:
	var job := "get out of this room" if seated else LEAVE
	var cap := ""
	if why.contains("this room") and why.begins_with("HULL BREACH"):
		job = "seal the hull breach"
		cap = "{fix}"
	elif why.contains("this room") and why.begins_with("FIRE"):
		job = "put out the fire"
		cap = "{fix}"
	elif why.begins_with(NO_AIR_MADE):
		var what := why.trim_prefix(NO_AIR_MADE)
		what = what[0].to_upper() + what.substr(1)
		if why.ends_with("has no power"):
			what += ": repair the " + source
		elif why.ends_with("is broken"):
			if at_o2:
				return [Keybinds.fmt("HOLD {fix}").to_upper(), "repair the O2 generator"]
			what += Keybinds.fmt(": go there, hold {fix}")
		return [Keybinds.fmt("{man}").to_upper(), "stand up. " + what] if seated else ["", what]
	if seated:
		return [Keybinds.fmt("{man}").to_upper(), "stand up and " + job]
	# Out of reach the key does another job (QA r35: it mended the gun).
	if cap != "" and not in_reach:
		return ["", TO_FIRE if why.begins_with("FIRE") else "step to the hull breach"]
	return [cap if cap == "" else Keybinds.fmt("HOLD " + cap).to_upper(), job]


## One action: [key] what it does, centred; the first one is brightest.
func _action(cx: float, y: float, key: String, what: String, first: bool, lo := 0.0, hi := 1.0e9) -> void:
	if Clarity.dialog_open():
		return
	if is_danger_row(what) or is_warning_row(what):
		lo += DANGER_ICON   # the sign stands before the key, on the plate (vision: half behind the ship bar)
	# One row may hold several keys: "text\tKEY2\ttext2" (the ladder row:
	# "[SPACE] up to DECK +1   [C] down to DECK -1").
	var bits := what.split("\t")
	var segs := [[key, bits[0]]]
	var k := 1
	while k + 1 < bits.size():
		segs.append([bits[k], bits[k + 1]])
		k += 2
	for sg in segs:
		sg[0] = sg[0].to_upper()   # one voice: SPACE, HOLD R, like the travel row
	var fs := 15
	var w := 0.0
	var sizes := []
	while true:   # shrink a long line until it fits the free span (min 12 pt)
		w = 0.0
		sizes.clear()
		for sg in segs:
			var kw := 0.0
			if sg[0] != "":
				kw = maxf(26.0, _font.get_string_size(sg[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x + 14.0)
			var lw: float = _font.get_string_size(sg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			sizes.append([kw, lw])
			w += (kw + 8.0 if kw > 0.0 else 0.0) + lw
		w += 24.0 * (segs.size() - 1)
		if fs <= 12 or w + 24.0 <= hi - lo:
			break
		fs -= 1
	var x := clampf(cx - w / 2.0, lo + 8.0, maxf(lo + 8.0, hi - 8.0 - w))
	# A solid plate, rows closed up (QA r11: big floor icons showed through
	# the prompts and between them).
	var bg := Rect2(x - 8.0, y - 21.0, w + 16.0, 31.0)
	if is_warning_row(what):
		first = true   # as bright as the first key row
	if is_danger_row(what) or is_warning_row(what):
		bg = bg.grow_side(SIDE_LEFT, DANGER_ICON)
		draw_rect(bg, DANGER_PLATE)
		draw_rect(bg, COL.fire, false, 2.0)
		if is_warning_row(what):
			_triangle(bg.position + Vector2(17, 15.5))
		elif _tex.has("fire"):
			draw_texture_rect(_tex.fire, Rect2(bg.position + Vector2(6, 5), Vector2(21, 21)), false, Color.WHITE)
	else:
		draw_rect(bg, Color(0.02, 0.03, 0.06, 0.88))
	rows_drawn.append([what, bg])
	Clarity.add_block(bg)   # station key caps (crew_overlay) keep out of prompts
	var col := Color("fffbe8") if first else Color(1, 1, 1, 0.8)
	for i in segs.size():
		var kk: String = segs[i][0]
		var kw: float = sizes[i][0]
		if kk != "":
			var r := Rect2(x, y - 17.0, kw, 22.0)
			draw_rect(r, Color(0.05, 0.07, 0.12, 0.95))
			draw_rect(r, col, false, 1.5)
			Clarity.key_string(self, _font, Vector2(x + (kw - _font.get_string_size(kk, HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x) / 2.0, y - 1.0), kk, fs - 1, col)
			x += kw + 8.0
		_text(Vector2(x, y), segs[i][1], fs, col)
		x += sizes[i][1] + 24.0


## The warning sign of the amber plate: a triangle with a "!".
func _triangle(c: Vector2) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -10), c + Vector2(11, 9), c + Vector2(-11, 9)]), Color.WHITE)
	draw_line(c + Vector2(0, -4), c + Vector2(0, 3), Color.BLACK, 2.4)
	draw_line(c + Vector2(0, 5), c + Vector2(0, 7.4), Color.BLACK, 2.4)


func _text(p: Vector2, s: String, sz: int, col: Color) -> void:
	draw_string_outline(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 5, Color(0, 0, 0, 0.9))
	draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)


var _plate_sb: StyleBoxFlat
var _plate_end := 0.0
var title_plate := Rect2()   # where you are, with health and air: the F1 help stays off it
func _plate_box() -> StyleBoxFlat:
	if _plate_sb == null:
		_plate_sb = StyleBoxFlat.new()
		_plate_sb.bg_color = Color(0.02, 0.03, 0.06, 0.82)
		_plate_sb.set_corner_radius_all(4)
	return _plate_sb
