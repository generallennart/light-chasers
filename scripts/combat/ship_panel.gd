extends Control
## FTL-style ship panel: a top-down map of a ship's modules, coloured by
## health. One panel shows your own ship, one the target the pilot locked.
## With the mouse freed (Tab), click a module on the target panel to declare
## it as the crew's target tile (FTL / Cosmoteer style).

const Interior := preload("res://scripts/interior/interior.gd")
const RoomArt := preload("res://scripts/interior/room_art.gd")
const CELL_PX := 22.0
## Actual tile size: CELL_PX, smaller for big ships so the map always fits.
var _cell := CELL_PX

var arena: Node
var controller: Node
var show_target := false
var _ship: Node
var _origin := Vector2.ZERO
## Drawn at this base size, then scaled by the panel-size option (F6).
var _base := Vector2(300, 290)
## Focused view (vision r4, G's belief 9: two ships and one prompt): seated,
## your ship's plan stays away until something on it changes (a part breaks,
## a fire, a breach, a cut-off room), pulses in for PULSE_S and fades back.
## Tab and walking always show it.
const PULSE_S := 6.0
var _sig := ""
var _pulse_until := 0.0
var _alpha := 1.0
var _hatch_seen := -1.0   # when a cut-off room first showed (legend then)
var _scale := 1.0
var _grow := 1.0   # > 1 while a deck peek is held
## 1 = the card stands on the ship bar; 0 = folded away (its top edge sits on
## the bar, so the seat line and supply bars stack straight onto the bar).
var fold := 1.0
var _beside := false
var _dk_line2 := false


func _ready() -> void:
	custom_minimum_size = _base
	size = _base
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true   # shield rims can reach past the panel


func _process(_delta: float) -> void:
	var me: Dictionary = controller.my()
	var mine = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	_ship = null
	if show_target:
		# Walking inside: the room view needs the space; the target panel
		# comes back when you sit down.
		if mine and arena.ships.has(mine.target_id) and me.get("walk", 0) == 0:
			_ship = arena.ships[mine.target_id]
	else:
		_ship = mine
	visible = _ship != null
	if _ship != null and not show_target:
		var now := Time.get_ticks_msec() / 1000.0
		var broken := 0
		for i in _ship.types.size():
			if _ship.hp[i] <= 0.0 and not _ship.ghost[i]:
				broken += 1
		var sig := "%d/%d/%d/%d" % [broken, _ship.fires.size(), _ship.breaches.size(), _ship.ghost.count(1)]
		if sig != _sig:
			if _sig != "":
				_pulse_until = now + PULSE_S
			_sig = sig
		var seated: bool = me.get("seat", "") != "" and me.get("walk", 0) == 0
		# Seated, the ship bar under this card says what changed (its chip
		# breathes), so the card only comes when asked for: Tab, or pointing
		# at the bar. Folded away it gives its height to the column above.
		# On foot the same (vision batch 3 C): the in-world arrows name every
		# trouble with its deck, the bar says what and where.
		var want := 1.0 if (Clarity.informed or Clarity.pointed(_ship.ship_id)) else 0.0
		fold = move_toward(fold, want, _delta * 9.0)
		_alpha = move_toward(_alpha, want, _delta * (14.0 if want > _alpha else 3.0))
		modulate.a = _alpha * fold
		mouse_filter = Control.MOUSE_FILTER_STOP if _alpha > 0.5 else Control.MOUSE_FILTER_IGNORE
	# SIMPLE view: the panel is only as tall as the ship map needs.
	var want := Vector2(300, 290)
	if _ship != null and (Clarity.simple() or (Clarity.walking and not show_target)):
		var z0: int = _ship.cells[0].z
		var z1: int = z0
		for c in _ship.cell_owner:
			z0 = mini(z0, c.z)
			z1 = maxi(z1, c.z)
		want.y = clampf(72.0 + 44.0 + (z1 - z0 + 1) * CELL_PX, 170.0, 290.0)
	# Never taller than the room between the top lines and the ship bar.
	if not show_target and Clarity.bar_h > 0.0:
		# Seated the globe stands above it; on foot only the two top lines.
		var above := 70.0 if Clarity.walking else 190.0
		if Clarity.walking and Engine.get_process_frames() - Clarity.top_plate_frame <= 2:   # where those lines really end (the store bar pushes them down)
			above = Clarity.top_plate.end.y + 6.0
		if not Clarity.walking and controller and controller.get("_globe") != null and controller._globe.visible:
			# Under the globe AND its caption line (the caption showed
			# through behind the card: one thing in one place).
			above = controller._globe.get_global_rect().end.y + 6.0
		var room := (get_viewport().get_visible_rect().size.y - Clarity.bar_h - 16.0 - above) / maxf(Clarity.panel_scale(), 0.1)
		# Seated on a big ship the bar leaves no room under the globe. The
		# card never stands out in the view over the fight (vision r12:
		# "dock it in the left column with the ship bar"): it takes the
		# globe's place at the top of the column while you ask for it (Tab
		# or pointing), and the globe is back the moment you let go.
		_beside = not Clarity.walking and room < minf(want.y, 200.0)
		if _beside:
			room = (get_viewport().get_visible_rect().size.y - Clarity.bar_h - 16.0 - 12.0 - Clarity.top_reserved) / maxf(Clarity.panel_scale(), 0.1)
		want.y = clampf(want.y, 150.0, maxf(150.0, room))
		if _beside and Clarity.informed and not Clarity.tab_split:
			want.x = 240.0   # beside it on TAB's one plate stand the clock, the goal and the Cores
	# Vision v15: while a deck peek is held the card grows to about a third of
	# the screen (same corner) so the other deck's rooms read; back on release.
	var vs := get_viewport().get_visible_rect().size
	var grow_to := 1.0
	# (crew's deck_card is the big peek view now; the card keeps its size)
	if false and _peek() != -999:
		grow_to = maxf(1.0, (vs.y * 0.6) / maxf(want.y * Clarity.panel_scale(), 1.0))
	_grow = move_toward(_grow, grow_to, _delta * 6.0)
	var sc := Clarity.panel_scale() * _grow
	if absf(_scale - sc) > 0.001 or want != _base:
		_base = want
		_scale = sc
		custom_minimum_size = _base * _scale
		size = custom_minimum_size
		if not show_target:
			position.y = vs.y - size.y * fold - 16.0 - Clarity.bar_h
	if not show_target:
		# Bottom-left corner, standing on the ship bar.
		position.y = vs.y - size.y * fold - (16.0 if Clarity.bar_h <= 0.0 else 12.0) - Clarity.bar_h
		position.x = 16.0
		if _beside and Clarity.bar_h > 0.0:
			position = Vector2(16.0, 12.0 + Clarity.top_reserved)
	# Folded away it is drawn now and then only, for what the drawing itself notes (_hatch_seen).
	if modulate.a > 0.0 or Engine.get_process_frames() % 30 == 0:
		queue_redraw()


## Walking aboard this ship: the deck you stand on; -999 otherwise.
## 0..1: how much of the globe's place the card holds right now (the
## controller fades the globe by it).
func over_globe() -> float:
	return _alpha * fold if (_beside and visible and not show_target and Clarity.bar_h > 0.0) else 0.0


func _my_deck() -> int:
	if show_target or controller == null or _ship == null or controller.my().get("walk", 0) != _ship.ship_id:
		return -999
	return ShipInterior.tile_of(controller._walk_pos).y


func _peek() -> int:
	if _my_deck() == -999 or _ship.interior == null or not _ship.interior.has_method("peek_target"):
		return -999
	return _ship.interior.peek_target()


## Deck the plan shows full size: the peeked one, else yours, else the main deck.
func view_deck() -> int:
	var pk := _peek()
	if pk != -999:
		return pk
	if not show_target and _ship != null and Clarity.pointed(_ship.ship_id) and not Clarity.point_tiles.is_empty():
		return (Clarity.point_tiles[0] as Vector3i).y   # the deck of what the ship bar points at
	var m := _my_deck()
	return m if m != -999 else 0


## Numbers are three spaces apart: whole ones go from the end until it fits; a
## source that is DOWN goes last.
var line2_w := 0.0    # guard: how wide its second line and its title are
var title_w := 0.0
static func fit_line2(font: Font, line: String, room: float) -> String:
	var bits := Array(line.split("   ", false))
	while not bits.is_empty() and font.get_string_size("   ".join(bits), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > room:
		if bits.size() > 1 and str(bits[-1]).ends_with("DOWN"):
			bits.remove_at(0)
		else:
			bits.pop_back()
	return "   ".join(bits)


## "DECK +1", or "SHOWING CREW DECK (below)" while peeking; "" on one deck.
func deck_words() -> String:
	var m := _my_deck()
	if m == -999:
		return ""
	var r := ShipInterior.deck_range(_ship)
	if r.y <= r.x:
		return ""
	var pk := _peek()
	if pk != -999:
		return "SHOWING %s (%s)" % [DesignLib.deck_name(pk), "above" if pk > m else "below"]
	return DesignLib.deck_name(m)


func _draw() -> void:
	if _ship == null:
		return
	var font := ThemeDB.fallback_font
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * _scale)
	if show_target or not Clarity.sheet_now().has_area():   # with TAB it stands on the one plate (player_controller _sheet)
		MenuLook.ground(self, Rect2(Vector2.ZERO, _base), 0.78)
	var title_col := Clarity.TARGET if show_target else (Clarity.ink(Clarity.ship_glow(_ship)) if _ship != null else Color("4fc3f7"))
	var title: String = (Clarity.target_word(_ship) + "  " + Sides.titled(_ship)) if show_target else "YOUR SHIP  " + _ship.display_name()
	# Boarding (capture review r1): the ship you walk is someone else's until
	# it is taken. Say whose (clarity's words), in their colour, with a
	# striped band across the top (shape + word, never colour alone).
	var foe: bool = not show_target and controller != null and _ship.team != int(controller.my().get("team", _ship.team))
	if foe:
		var find: bool = _ship.team == Finds.TEAM
		var tc: Color = Color(0.7, 0.72, 0.76) if find else Clarity.hull(_ship.team)
		if tc.get_luminance() < 0.35:
			# A dark hull colour (pirates 1f2b27) would vanish on the dark card:
			# use that team's glow instead, which every team has bright.
			tc = Clarity.glow(_ship.team)
		draw_rect(Rect2(Vector2.ZERO, Vector2(_base.x, 5)), tc)
		var tw: float = font.get_string_size(("ABANDONED SHIP  " if find else "ENEMY " if _ship.design.get("base", false) else ("ENEMY" if _ship.team < 4 else Sides.word(_ship.team).to_upper()) + " SHIP  ") + _ship.display_name(), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_rect(Rect2(4, 7, tw + 12.0, 19), Color(0, 0, 0, 0.75))
		for k in int(_base.x / 14.0):
			draw_line(Vector2(k * 14.0, 5), Vector2(k * 14.0 + 5.0, 0), Color(0, 0, 0, 0.8), 2.0)
		title = ("ABANDONED SHIP  " if find else "ENEMY " if _ship.design.get("base", false) else ("ENEMY" if _ship.team < 4 else Sides.word(_ship.team).to_upper()) + " SHIP  ") + _ship.display_name()
		title_col = tc.lightened(0.35)
		if title_col.get_luminance() < 0.55:
			title_col = title_col.lightened(0.5)
		draw_string_outline(font, Vector2(10, 21), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color(0, 0, 0, 0.95))
	# A long name on the narrower plan: "YOUR SHIP" goes first, then size, never the name.
	var tfs := 15
	if font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > _base.x - 16.0:
		title = title.trim_prefix("YOUR SHIP  ")
	while tfs > 11 and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > _base.x - 16.0:
		tfs -= 1
	title_w = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x
	draw_string(font, Vector2(10, 20 + (1 if foe else 0)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, title_col)
	var dk := deck_words()
	if dk != "":
		# Second line, right edge: which deck the plan below shows.
		var tx := _base.x - 10.0 - font.get_string_size(dk, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		# On the title line when it fits there (line 2 belongs to the numbers).
		var dk_top: bool = 10.0 + font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 14.0 < tx
		_dk_line2 = not dk_top
		draw_string(font, Vector2(tx, 20 if dk_top else 38), dk, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Clarity.ACT if _peek() != -999 else Color(1, 1, 1, 0.8))
	var src: String = preload("res://scripts/clarity/supply_bars.gd").source_name(_ship).capitalize()
	var o2_on: bool = not show_target and _ship.oxygen < 100.0
	# Hull % only on Tab (G: no winning bar; read damage from the tiles).
	var line2: String = "" if not Clarity.informed else ("%s%s %d %%   %s %s" % [("Hull %d %%   " % roundi(_ship.health_fraction() * 100)) if Clarity.informed else "", "Guns" if o2_on else "Gun power", roundi(_ship.fuel), src, "OK" if _ship.has_power() else "DOWN"])
	if not Clarity.informed and not _ship.has_power():
		line2 = "%s DOWN" % src.to_upper()   # the one thing worth saying unasked
	if _dk_line2 and dk != "":
		# The deck stands on this line too: say less, never one over the other
		# ("Reactor OK" lay on the deck, builder's find 23 Dec).
		line2 = fit_line2(font, line2, _base.x - 20.0 - 14.0 - font.get_string_size(dk, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)
	# Beside the words of TAB's one plate it is narrower: say less, never half a word.
	if font.get_string_size(line2, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > _base.x - 16.0:
		line2 = fit_line2(font, line2.replace("Gun power", "Guns"), _base.x - 16.0)
	line2_w = font.get_string_size(line2, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(font, Vector2(10, 38), line2, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.85, 0.9))
	# The ship bar says SHIP AIR already; the card says it only without a bar
	# and never under the deck words.
	if o2_on and Clarity.bar_h <= 0.0 and not _dk_line2 and (Clarity.informed or _ship.oxygen < 50.0):
		# O2 follows the line it belongs to, so it can never sit on top of it.
		var oc := Clarity.AMBER if _ship.oxygen < 20.0 else Color(0.6, 0.85, 1.0)
		var ox := 10.0 + font.get_string_size(line2, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 12.0
		draw_string(font, Vector2(ox, 38), "O2 %d %%" % roundi(_ship.oxygen), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, oc)
	var now := Time.get_ticks_msec() / 1000.0
	if _ship.shield_max > 0.0:
		# One pip per shield layer, FTL style.
		var layers := ceili(_ship.shield_max / Defs.SHIELD_LAYER)
		var pw := minf(46.0, (_base.x - 20.0) / layers - 4.0)
		var flash := clampf(1.0 - (now - _ship.shield_hit_time) / 0.4, 0.0, 1.0)
		for k in layers:
			var fill := clampf((_ship.shield_hp - k * Defs.SHIELD_LAYER) / Defs.SHIELD_LAYER, 0.0, 1.0)
			var r := Rect2(10 + k * (pw + 4.0), 45, pw, 10)
			draw_rect(r, Color(0.15, 0.15, 0.25))
			draw_rect(Rect2(r.position, Vector2(r.size.x * fill, r.size.y)), Color(0.55, 0.45, 1.0).lerp(Color.WHITE, flash) if fill >= 1.0 else Color(0.35, 0.3, 0.6))
			draw_rect(r, Color(0.7, 0.6, 1.0), false, 1.0)

	# Grid, nose up.
	var b: Rect2 = Rect2(Vector2(_ship.cells[0].x, _ship.cells[0].z), Vector2.ZERO)
	for c in _ship.cell_owner:
		b = b.expand(Vector2(c.x, c.z))
	_cell = minf(CELL_PX, minf((_base.x - 44.0) / (b.size.x + 1.0), (_base.y - 72.0 - 44.0) / (b.size.y + 1.0)))
	var grid_size := (b.size + Vector2.ONE) * _cell
	_origin = Vector2((_base.x - grid_size.x) / 2.0, 62.0 + (_base.y - 72.0 - grid_size.y) / 2.0) - b.position * _cell
	# The deck you stand on (or peek at, G/H) first, full size; other decks'
	# parts as smaller tiles on top (vision v15: the card shows the peeked deck).
	var vd := view_deck()
	for pass_layer in [0, 1]:
		for i in _ship.cells.size():
			var c: Vector3i = _ship.cells[i]
			if (c.y == vd) != (pass_layer == 0):
				continue
			var r := _part_rect(i)
			if _ship.ghost[i]:
				if _ship.has_method("part_gone") and _ship.part_gone(i):
					# DESTROYED: broken off, a hole. Dark void with a dashed
					# outline, unlike a broken part (still there, white X).
					draw_rect(r, Color(0.0, 0.0, 0.0, 0.85))
					_dashed_rect(r.grow(-1.5), Color(1.0, 0.69, 0.44, 0.9))
					continue
				# Planned part, not built: dashed-looking faint outline only.
				draw_rect(r.grow(-3), Color(0.7, 0.75, 0.85, 0.35), false, 1.0)
				continue
			if pass_layer == 1:
				r = r.grow(-5)
			var frac: float = _ship.hp[i] / _ship.max_hp[i]
			# Colour-blind safe ramp: light blue (healthy) -> pale -> dark
			# vermillion (nearly gone) -> black with a white X (destroyed).
			var col := Clarity.wear(frac)
			if frac <= 0.0:
				col = Color(0.15, 0.12, 0.12)
			var off: bool = frac > 0.0 and not ShipSystems.seen_online(_ship, i, int(controller.my().get("team", _ship.team)) if controller != null else _ship.team)
			if off:
				# OFFLINE (no control): dark tile, diagonal hatching.
				draw_rect(r, Color(0.13, 0.14, 0.17))
				var sz := r.size.x
				for o in [-sz * 0.5, 0.0, sz * 0.5]:
					var x0 := maxf(o, 0.0)
					var x1 := minf(sz, sz + o)
					draw_line(r.position + Vector2(x0, sz - (x0 - o)), r.position + Vector2(x1, sz - (x1 - o)), Color(0.6, 0.62, 0.68, 0.75), 1.0)
				draw_rect(r, Color(0.6, 0.62, 0.68), false, 1.0)
			else:
				draw_rect(r, col.darkened(0.35))
				draw_rect(r, col, false, 1.5)
			# The same symbol as the room's row on the ship bar (no letter codes).
			if not Interior.is_structure(_ship.types[i]) and not Defs.family(_ship.types[i]) in ["hull", "armor", "hatch", "extinguisher"]:
				var isz := minf(minf(r.size.x, r.size.y) * 0.86, 26.0)
				if isz >= 9.0:
					var tx: Texture2D = RoomArt.bar_icon(_ship.types[i])
					if tx != null:
						draw_texture_rect(tx, Rect2(r.get_center() - Vector2.ONE * isz * 0.5, Vector2.ONE * isz), false, Color(1, 1, 1, 0.95) if not off else Color(1, 1, 1, 0.5))
			# Fresh hit: the tile flashes (white on armour/hull, red on systems).
			var age: float = now - (_ship.hit_time[i] if i < _ship.hit_time.size() else -10.0)
			if age < 0.6:
				var sys: bool = not _ship.types[i] in ["hull", "armor", "spikes"]
				var fc := Color(1.0, 0.15, 0.1) if sys else Color(1, 1, 1)
				fc.a = 0.85 * (1.0 - age / 0.6)
				draw_rect(r.grow(2), fc)
			if frac > 0.0 and frac < 0.3:
				Clarity.cracks(self, r.get_center(), minf(r.size.x, r.size.y) * 0.45, _ship.ship_id * 1000 + i, 1 if frac >= 0.2 else (2 if frac >= 0.1 else 3))
			if frac <= 0.0:
				draw_line(r.position, r.end, Color.WHITE, 2.0)
				draw_line(Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y), Color.WHITE, 2.0)
	_draw_shields(now)
	if not show_target:
		_draw_cut_off(font)
	# Hazards inside: fire (orange, flickering) and hull breaches (blue ring).
	for t in _ship.fires:
		if t is Vector3i and t.y != vd:
			continue   # another deck's fire: the deck stack and ship bar say so
		var fr := _cell_rect(t if t is Vector3i else Vector3i(t.x, 0, t.y)).grow(-3)
		draw_rect(fr, Color(1.0, 0.5, 0.05, 0.55 + 0.3 * sin(now * 12.0 + t.x)))
		draw_string(font, fr.position + Vector2(2, fr.size.y - 4), "F", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
	for t in _ship.breaches:
		if t is Vector3i and t.y != vd:
			continue
		var br := _cell_rect(t if t is Vector3i else Vector3i(t.x, 0, t.y))
		draw_arc(br.get_center(), _cell * 0.35, 0, TAU, 12, Color(0.4, 0.8, 1.0), 2.5)

	if not show_target:
		_draw_crew(font)
	# The declared tile: thick pulsing gold frame, plus a label.
	var me: Dictionary = controller.my()
	var mine = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	if show_target and mine and mine.target_id == _ship.ship_id and mine.target_module >= 0 and mine.target_module < _ship.cells.size():
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 7.0)
		var r := _part_rect(mine.target_module).grow(3.0 + 2.0 * pulse)
		draw_rect(r, Color(Clarity.TARGET, 0.3 + 0.25 * pulse))
		draw_rect(r.grow(1.5), Color(0, 0, 0, 0.9), false, 5.0)
		draw_rect(r, Clarity.TARGET, false, 3.0)
		draw_string(font, Vector2(10, _base.y - 22), (Clarity.target_part_words(_ship, mine.target_module, _ship.arena_node) + "  (all guns aim here)") if _ship.hp[mine.target_module] > 0.0 else ("TARGET PART %s: click another" % ("LOST" if _ship.part_gone(mine.target_module) else "BROKEN")), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Clarity.TARGET)
	if show_target:
		var roof := Gunnery.roof_seen_words(_ship, mine)
		if roof == "" and mine and _ship.team != mine.team:
			roof = FieldPost.base_words(_ship)
		if roof == "":
			roof = Gunnery.roof_gun_words(_ship, mine)
		if roof != "":
			draw_string(font, Vector2(10, _base.y - 36), roof, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.85, 0.9))
		# The part under the pointer, before the click: does it lie deep?
		var small := BattleStations.no_part(mine, _ship)
		var part := _part_at(get_local_mouse_position() / _scale) if mine and _ship.team != mine.team and not small else -1
		var deep := deep_words.of(_ship, part, mine.global_position) if part >= 0 else ""
		if deep == "" and part >= 0:
			deep = VaultWords.line(_ship, part, _ship.arena_node, mine.team)
		if deep != "":
			draw_string(font, Vector2(10, _base.y - 8), "%s · %s" % [Clarity.part_name(_ship.types[part]).to_upper(), deep], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
		elif small:
			draw_string(font, Vector2(10, _base.y - 8), BattleStations.SMALL_WORDS, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
		else:
			draw_string(font, Vector2(10, _base.y - 8), "Alt frees the mouse: click a part: it is the TARGET PART", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.7, 0.7, 0.8))
	elif _door_control():
		_draw_doors(font)
	else:
		_draw_doors(font, false)
	if not show_target:
		_draw_deck_marks()
		_draw_pointed()


## What the ship bar points at: a pale breathing frame round the parts, or a
## ring where that crew member is. Always on top, so it is found at once.
func _draw_pointed() -> void:
	if not Clarity.pointed(_ship.ship_id):
		return
	var k := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 7.0)
	var col := Color("fffbe8")
	if Clarity.point_crew:
		for t: Vector3i in Clarity.point_tiles:
			var c := _cell_rect(t).get_center()
			# A thin ring round the whole tile: a trouble mark in that room
			# (white X, fire) stays readable inside it (vision r3 note).
			var rr := maxf(_cell * 0.72, 8.0) + 3.0 * k
			draw_arc(c, rr, 0, TAU, 28, Color(0, 0, 0, 0.85), 3.5)
			draw_arc(c, rr, 0, TAU, 28, col, 1.5)
		return
	for i: int in Clarity.point_parts:
		if i < 0 or i >= _ship.cells.size():
			continue
		var r := _part_rect(i).grow(2.0 + 2.0 * k)
		draw_rect(r, Color(0, 0, 0, 0.9), false, 5.0)
		draw_rect(r, col, false, 2.5)
	if Clarity.point_parts.is_empty():
		for t: Vector3i in Clarity.point_tiles:
			var r := _cell_rect(t).grow(2.0 + 2.0 * k)
			draw_rect(r, Color(0, 0, 0, 0.9), false, 5.0)
			draw_rect(r, col, false, 2.5)


## Who mans what: a name badge on each station (initials; hollow when
## nobody sits there; bright when it is you) and a roster line at the
## bottom. A broken station's badge turns black with a white X.
func _draw_crew(font: Font) -> void:
	var me_seat: String = controller.my().get("seat", "") if controller.my().get("ship", 0) == _ship.ship_id else ""
	var roster := []
	var placed: Array[Rect2] = []
	var keep_out := Rect2()
	if _my_deck() != -999:
		var wp: Vector3 = controller._walk_pos
		var c := _origin + (Vector2(wp.x, wp.z) / Interior.TILE + Vector2(0.5, 0.5)) * _cell
		var rr := maxf(_cell * 0.5 + 5.0, 9.0)
		keep_out = Rect2(c - Vector2(rr, rr), Vector2(rr * 2.0 + 48.0, rr * 2.0))   # the ring and "YOU" to its right
	for seat in _ship.seats():
		var parts: Array = Clarity.station_parts(_ship, seat)
		var who: String = Clarity.seat_player(arena, _ship.ship_id, seat)
		var broken: bool = Clarity.station_broken(_ship, seat)
		var label: String = DesignLib.SEAT_NAMES.get(seat, seat).replace("GUNNER", "GUN")
		roster.append([label, who, broken, seat == me_seat])
		if parts.is_empty():
			continue
		var r := _part_rect(parts[0])
		var tag: String = "YOU" if seat == me_seat else (Clarity.initials(who) if who != "" else "")
		var tw := maxf(16.0, font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 6.0)
		# Beside the room, never on it: plates of one room stack, and all keep
		# clear of your own position ring and its YOU word (vision r3).
		var br := Rect2(Vector2(r.end.x + 2.0, r.position.y), Vector2(tw, 13.0))
		var tries := 0
		while tries < 12 and _plate_taken(br, placed, keep_out):
			tries += 1
			br.position.y += 14.0
			if tries == 5:
				br.position = Vector2(r.position.x - tw - 2.0, r.position.y)   # other side of the room
		placed.append(br)
		if broken:
			draw_rect(br, Color.BLACK)
			draw_line(br.position, br.end, Color.WHITE, 1.5)
			draw_line(Vector2(br.position.x, br.end.y), Vector2(br.end.x, br.position.y), Color.WHITE, 1.5)
			draw_rect(br, Color.WHITE, false, 1.0)
		elif tag == "":
			draw_rect(br, Color(0, 0, 0, 0.6))
			draw_rect(br, Color(1, 1, 1, 0.5), false, 1.0)   # empty seat: hollow
		else:
			var mine: bool = seat == me_seat
			draw_rect(br, Color("fffbe8") if mine else Color(0.05, 0.06, 0.09))
			draw_rect(br, Color.WHITE, false, 1.0)
			draw_string(font, br.position + Vector2(3, 10.5), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.BLACK if mine else Color.WHITE)
	# (The roster line moved to the ship bar under this card: clarity/ship_bar.gd.)


func _plate_taken(br: Rect2, placed: Array[Rect2], keep_out: Rect2) -> bool:
	if keep_out.size.x > 0.0 and keep_out.intersects(br):
		return true
	for o in placed:
		if o.grow(1.0).intersects(br):
			return true
	return false


## A part's footprint on the map (big parts are one big tile).
## Deck view marks (vision v15): ladders on the shown deck brightest, with
## up/down arrows, and YOU at your spot projected onto the shown deck.
func _draw_deck_marks() -> void:
	var m := _my_deck()
	if m == -999:
		return
	var vd := view_deck()
	var lad := Clarity.ACT
	for t: Vector3i in Interior.tiles(_ship):
		if t.y != vd:
			continue
		var up := Interior.has_ladder(_ship, t, 1)
		var dn := Interior.has_ladder(_ship, t, -1)
		if not up and not dn:
			continue
		var r := _cell_rect(t)
		draw_rect(r.grow(1.0), Color(0, 0, 0, 0.9), false, 3.5)
		draw_rect(r.grow(1.0), lad, false, 2.0)
		var c := r.get_center()
		var a := maxf(r.size.x * 0.28, 3.0)
		if up:
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -a * 1.4), c + Vector2(a, -a * 0.2), c + Vector2(-a, -a * 0.2)]), lad)
		if dn:
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, a * 1.4), c + Vector2(a, a * 0.2), c + Vector2(-a, a * 0.2)]), lad)
	var wp: Vector3 = controller._walk_pos
	var p := _origin + (Vector2(wp.x, wp.z) / Interior.TILE + Vector2(0.5, 0.5)) * _cell
	# A small dot, not a disc the size of the tile: the room's own marks
	# (broken X, fire, ladder) show around it.
	var rr := maxf(_cell * 0.24, 3.5)
	var here := vd == m
	draw_circle(p, rr + 1.5, Color(0, 0, 0, 0.9))
	if here:
		draw_circle(p, rr, Color.WHITE)
	else:
		# Not on this deck: a ring where you stand, "YOU" above/below.
		draw_arc(p, rr, 0, TAU, 20, Color.WHITE, 2.0)
	var f := ThemeDB.fallback_font
	var w := "YOU" if here else ("YOU (above)" if m > vd else "YOU (below)")
	var tp := p + Vector2(maxf(rr, _cell * 0.5 + 5.0) + 9.0, 4.0)   # clear of the position ring and the pointing ring
	draw_rect(Rect2(tp + Vector2(-2, -10), Vector2(f.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 4.0, 13.0)), Color(0, 0, 0, 0.85))
	draw_string_outline(f, tp, w, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, Color(0, 0, 0, 0.95))
	draw_string(f, tp, w, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)


func _part_rect(i: int) -> Rect2:
	var c: Vector3i = _ship.cells[i]
	var sz: Vector3i = _ship.sizes[i]
	return Rect2(_origin + Vector2(c.x, c.z) * _cell + Vector2.ONE, Vector2(sz.x, sz.z) * _cell - Vector2.ONE * 2.0)


func _cell_rect(c: Vector3i) -> Rect2:
	return Rect2(_origin + Vector2(c.x, c.z) * _cell + Vector2.ONE, Vector2.ONE * (_cell - 2.0))


func _abbr(t: String) -> String:
	t = Defs.family(t)
	return {"hull": "", "armor": "A", "helm": "H", "reactor": "R", "thruster": "T", "shield": "S",
		"laser": "L", "cannon": "C", "rocket": "M", "pd": "PD", "medbay": "M+", "pod": "B"}.get(t, t.left(1))


func _gui_input(event: InputEvent) -> void:
	if not show_target and _ship != null and _door_control():
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var k = _door_at(event.position / _scale)
			if k != null:
				controller._call("toggle_door", [_ship.ship_id, k])
				accept_event()
		return
	if not show_target or _ship == null:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var pos: Vector2 = event.position / _scale
		var best := _part_at(pos)
		var me: Dictionary = controller.my()
		var mine = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
		if best >= 0 and not BattleStations.no_part(mine, _ship):
			# Clicking the declared tile again clears it.
			controller.declare_tile(_ship.ship_id, -1 if mine and mine.target_module == best else best)
			accept_event()


var deep_words := DeepWords.new()


## The part under this place of the plan, -1 = none; of two the upper one.
func _part_at(pos: Vector2) -> int:
	var best := -1
	for i in _ship.cells.size():
		if _ship.hp[i] > 0.0 and _part_rect(i).grow(2).has_point(pos):
			if best < 0 or _ship.cells[i].y > _ship.cells[best].y:
				best = i
	return best


## Control room (G answer 28): seated there with the room's door control
## online, every door and hatch on this map is clickable. Everywhere else
## doors stay hands-on. The host checks the rule again (arena.toggle_door).
func _door_control() -> bool:
	var me: Dictionary = controller.my()
	if "--shot-doors" in OS.get_cmdline_user_args() and me.get("ship", 0) == _ship.ship_id:
		return true   # screenshot check of the door map from any seat
	if me.get("seat", "") != "control" or me.get("ship", 0) != _ship.ship_id:
		return false
	return _ship.has_method("control_manned") and _ship.control_manned("doors")


## A door's point on the map (Interior keys are in tiles, centred on ints).
func _door_px(k: Vector4i) -> Vector2:
	var m: Vector3 = Interior.door_mid(k) / Interior.TILE
	return _origin + Vector2(m.x + 0.5, m.z + 0.5) * _cell


func _door_at(pos: Vector2):
	var best = null
	var bd := _cell * 0.45
	for k: Vector4i in Interior.door_edges(_ship):
		var d := _door_px(k).distance_to(pos)
		if d < bd:
			bd = d
			best = k
	return best


## Shapes, not colour alone (deutan/protan): closed = solid bar or filled
## ring, open = gap between two stubs or hollow ring, broken = X.
## From the control room: every door, to click. Else only the doors that say
## something on the deck shown: LOCKED, broken, or being broken by boarders.
func _draw_doors(font: Font, all := true) -> void:
	var hover = _door_at(get_local_mouse_position() / _scale) if all else null
	var on := DoorMark.LIGHT
	var dim := DoorMark.DARK
	for k: Vector4i in Interior.door_edges(_ship):
		var p := _door_px(k)
		var st: int = _ship.doors.get(k, Interior.DOOR_OPEN)
		if not all and (k.y != view_deck() or Interior.is_hatch(k) or not (st == Interior.DOOR_BROKEN or _ship.door_locked(k) or _ship.door_work.has(k))):
			continue
		var h: float = _cell * (0.3 if k.y == 0 or not all else 0.22)
		if k == hover:
			draw_circle(p, h + 4.0, Color(Clarity.ACT, 0.45))
		if Interior.is_hatch(k):
			draw_circle(p, h * 0.75, dim)
			if st == Interior.DOOR_CLOSED:
				draw_circle(p, h * 0.6, on)
			else:
				draw_arc(p, h * 0.6, 0, TAU, 14, on, 2.0)
			if st == Interior.DOOR_BROKEN:
				DoorMark.cross(self, p, maxf(h * 0.75, DoorMark.MIN_CROSS))
		else:
			var t: Array = Interior.door_tiles(k)
			var along := Vector2(t[1].x - t[0].x, t[1].z - t[0].z)
			var wall := Vector2(-along.y, along.x).normalized() * h
			DoorMark.draw(self, p, wall, st, _ship.door_locked(k), _ship.door_work.get(k, []), RoomAlarm.swell(arena, k) if _ship.door_work.has(k) else 1.0)
	var who: Node = _ship.arena_node
	if who != null and who.controller != null:
		for part: int in Skill.breathless(who, _ship, int(who.controller.my().get("team", -1))):
			if all or _ship.cells[part].y == view_deck():
				var c0: Vector3i = _ship.cells[part]
				var sz: Vector3i = _ship.sizes[part]
				DoorMark.no_air(self, _origin + Vector2(c0.x + sz.x * 0.5, c0.z + sz.z) * _cell - Vector2(0, 8.0))
	for part: int in _ship.seal_left:
		for w: Array in RoomSeal.ways(_ship, part):
			if all or w[0].y == view_deck():
				var off := Vector2(w[1].x - w[0].x, w[1].z - w[0].z)
				DoorMark.spikes(self, _origin + (Vector2(w[0].x + 0.5, w[0].z + 0.5) + off * 0.5) * _cell, off.orthogonal() * _cell * 0.3)
	if all:
		draw_string(font, Vector2(10, _base.y - 24), "Alt frees the mouse: click a door or hatch", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.7, 0.7, 0.8))


## Physical shields seen from above: each generator's cap as an arc of its
## real reach around the generator, across its real half-angle. Thick and
## bright when full, thin when weak, a faint dashed rim while down.
func _draw_shields(now: float) -> void:
	var flash := clampf(1.0 - (now - _ship.shield_hit_time) / 0.4, 0.0, 1.0)
	for a in _ship.shield_mods.size():
		var lp: Vector3 = _ship.cell_pos(_ship.shield_mods[a]) / Unit.CELL
		var c := _origin + Vector2(lp.x + 0.5, lp.z + 0.5) * _cell
		var d: Vector3 = _ship.arc_dir(a)
		var flat := Vector2(d.x, d.z)
		var ang := flat.angle() if flat.length() > 0.2 else -PI / 2.0
		var half := deg_to_rad(_ship.shield_half(a)) if flat.length() > 0.2 else PI
		var rad: float = _ship.shield_reach(a) / Unit.CELL * _cell
		var frac: float = _ship.shield_arc_hp[a] / _ship.arc_max(a) if a < _ship.shield_arc_hp.size() else 0.0
		if frac > 0.01:
			draw_arc(c, rad, ang - half, ang + half, 32, Color(0.05, 0.04, 0.12, 0.8), 4.0 + 5.0 * frac)
			draw_arc(c, rad, ang - half, ang + half, 32, Color(0.6, 0.5, 1.0).lerp(Color.WHITE, flash), 1.5 + 4.0 * frac)
		else:
			var n := 16
			for k in n:
				if k % 2 == 0:
					var a0 := ang - half + 2.0 * half * k / n
					draw_arc(c, rad, a0, a0 + 2.0 * half / n, 3, Color(0.6, 0.5, 1.0, 0.45), 1.5)
			var left: int = ceili(_ship.shield_reboot_left(a)) if _ship.has_method("shield_reboot_left") else 0
			if left > 0:
				# Reboot countdown at the middle of the rim, kept inside the map.
				var mid := c + Vector2.from_angle(ang) * rad
				mid = mid.clamp(Vector2(14, 56), _base - Vector2(14, 30))
				var txt := "%d s" % left
				draw_circle(mid, 10.0, Color(0.05, 0.04, 0.12, 0.9))
				draw_arc(mid, 10.0, 0, TAU, 16, Color(0.6, 0.5, 1.0, 0.8), 1.0)
				draw_string(ThemeDB.fallback_font, mid + Vector2(-9, 4), txt, HORIZONTAL_ALIGNMENT_CENTER, 18, 11, Color.WHITE)


# --- Rooms you can no longer walk to (G: pathways are targets) -------------------
var _reach_at := -10.0
var _reach: Dictionary = {}
var _reach_ship := 0


## Once a corridor dies, parts you cannot walk to get dark hatching, so you
## see at once which stations you can still reach. Only computed when the
## ship has severed tiles; refreshed twice a second.
func _draw_cut_off(font: Font) -> void:
	var severed: Array = Interior.severed_tiles(_ship)
	if severed.is_empty():
		return
	var me: Dictionary = controller.my()
	var aboard: bool = me.get("walk", 0) == _ship.ship_id or me.get("ship", 0) == _ship.ship_id
	if not aboard:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _reach_at > 0.5 or _reach_ship != _ship.ship_id:
		_reach_at = now
		_reach_ship = _ship.ship_id
		var from = null
		if me.get("walk", 0) == _ship.ship_id:
			from = Interior.tile_of(controller._walk_pos)
		else:
			var seat: String = me.get("seat", "")
			if seat != "":
				from = Interior.seat_tile(_ship, seat)   # the walkable tile at your station
		_reach = Interior.reachable(_ship, from) if from != null else {}
	if _reach.size() <= 1:
		return   # no walkable start found: draw nothing rather than all cut off
	var cut := 0
	for i in _ship.cells.size():
		if _ship.ghost[i] or _ship.hp[i] <= 0.0:
			continue
		var ok := false
		for c in _ship.cells_of(i):
			if _reach.has(c):
				ok = true
				break
		if ok:
			continue
		cut += 1
		var r := _part_rect(i)
		draw_rect(r, Color(0.0, 0.0, 0.0, 0.55))
		var x := r.position.x - r.size.y
		while x < r.end.x:
			var x0 := maxf(x, r.position.x)
			var x1 := minf(x + r.size.y, r.end.x)
			draw_line(Vector2(x0, r.end.y - (x0 - x)), Vector2(x1, r.end.y - (x1 - x)), Color(1, 1, 1, 0.35), 1.0)
			x += 4.0
	if cut > 0 and _hatch_seen < 0.0:
		_hatch_seen = Time.get_ticks_msec() / 1000.0
	# The legend once, for 10 s when it first happens; after that on Tab.
	if cut > 0 and (Clarity.informed or Time.get_ticks_msec() / 1000.0 - _hatch_seen < 10.0):
		# On the third line, right of the shield pips; never across the plan.
		var txt := "HATCHED = cut off, you can't walk there"
		var hx := 10.0
		if _ship.shield_max > 0.0:
			var hl := ceili(_ship.shield_max / Defs.SHIELD_LAYER)
			hx = 10.0 + hl * (minf(46.0, (_base.x - 20.0) / hl - 4.0) + 4.0) + 8.0
			txt = "HATCHED = cut off"
		if hx + font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x <= _base.x - 6.0:
			draw_string(font, Vector2(hx, 54.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.8))


func _dashed_rect(r: Rect2, col: Color) -> void:
	var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]
	for e in 4:
		var a: Vector2 = pts[e]
		var b: Vector2 = pts[e + 1]
		var n := maxi(2, int(a.distance_to(b) / 4.0))
		for k in n:
			if k % 2 == 0:
				draw_line(a.lerp(b, float(k) / n), a.lerp(b, float(k + 1) / n), col, 1.5)
