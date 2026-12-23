extends Control
## Deck card (vision r3): while a peek key is held, the YOUR SHIP corner grows
## into a full plan of the deck you look at: rooms with their system symbols,
## walls with door gaps, crew, fire/breach, the ladders that join it to your
## deck (brightest) and a YOU mark where you stand, projected onto it. A big
## deck stack sits on the card. Clarity may fold this into ship_panel.
## Sizes are PROVISIONAL (CARD_W/CARD_H as screen fractions).

const CARD_W := 0.34
const CARD_H := 0.56
const LADDER_COL := Color(1.0, 0.95, 0.55)
const WALL_COL := Color(0.86, 0.93, 1.0, 0.95)

var controller: Node
var arena: Node
var _font: Font
var _t := 0.0
var _ship: Node
var _deck := -999
var _mine := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _process(delta: float) -> void:
	_t += delta
	_ship = null
	_deck = -999
	var me: Dictionary = controller.my()
	if me.get("walk", 0) != 0:
		var s = arena.ships.get(me.walk)
		if s and s.interior and s.interior.has_method("peek_target"):
			_deck = s.interior.peek_target()
			if _deck != -999:
				_ship = s
				_mine = ShipInterior.tile_of(controller._walk_pos).y
	visible = _ship != null
	if visible:
		queue_redraw()


## The card's rectangle on screen (others keep out of it).
func card_rect() -> Rect2:
	var vs := get_viewport_rect().size
	var sz := Vector2(vs.x * CARD_W, vs.y * CARD_H)
	var r := Rect2(Vector2(16.0, vs.y - sz.y - 16.0), sz)
	# Cover the ship card under it, whatever size it has grown to.
	var pan: Control = controller.get("own_panel")
	if pan and is_instance_valid(pan) and pan.is_visible_in_tree():
		r = r.merge(pan.get_global_rect())
	return r


func _draw() -> void:
	if _ship == null:
		return
	var s: Node = _ship
	var card := card_rect()
	Clarity.add_block(card)
	draw_rect(card, Color(0.02, 0.03, 0.06, 1.0))
	draw_rect(card, Color(0.55, 0.75, 1.0, 0.8), false, 2.0)
	var r := ShipInterior.deck_range(s)
	var n := r.y - r.x + 1
	var way := "above" if _deck > _mine else "below"
	_text(card.position + Vector2(14, 28), "DECK %d of %d  (%s you)" % [_deck - r.x + 1, n, way], 20, Color(1, 1, 1))
	_text(card.position + Vector2(14, 48), s.display_name(), 13, Color(0.7, 0.85, 1.0, 0.8))
	# Big deck stack, top right of the card: top deck on top.
	var trouble := {}
	for t: Vector3i in s.fires:
		trouble[t.y] = "icon_flame"
	for t: Vector3i in s.breaches:
		if not trouble.has(t.y):
			trouble[t.y] = "icon_crack"
	var sx := card.end.x - 160.0
	var sy := card.position.y + 14.0
	for d in range(r.y, r.x - 1, -1):
		var b := Rect2(Vector2(sx, sy), Vector2(104, 18))
		var lit := d == _mine
		draw_rect(b, Color(0.85, 0.93, 1.0, 0.95) if lit else Color(0.2, 0.24, 0.3, 0.95))
		var words := ("DECK %d  YOU" % (d - r.x + 1)) if lit else ("DECK %d" % (d - r.x + 1))
		if lit:   # dark type on the lit plate, no outline (it smeared)
			draw_string(_font, b.position + Vector2(6, 14), words, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.05, 0.07, 0.1))
		else:
			_text(b.position + Vector2(6, 14), words, 14, Color(1, 1, 1, 0.9))
		if d == _deck:
			draw_rect(b.grow(2.5), LADDER_COL, false, 2.5)
		if trouble.has(d):
			var tx: Texture2D = RoomArt.tex(trouble[d])
			if tx:
				draw_texture_rect(tx, Rect2(Vector2(b.end.x + 6, sy - 2), Vector2(20, 20)), false, Color("ff9a1f") if trouble[d] == "icon_flame" else Color("7fd0ff"))
		sy += 22.0
	# Plan: whole ship footprint so positions match between decks.
	var layout: Dictionary = ShipInterior.tiles(s)
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for t: Vector3i in layout:
		lo = Vector2(minf(lo.x, t.x), minf(lo.y, t.z))
		hi = Vector2(maxf(hi.x, t.x), maxf(hi.y, t.z))
	var area := Rect2(card.position + Vector2(14, maxf(66.0, sy - card.position.y + 8.0)), Vector2.ZERO)
	var gap := PeopleSeen.gap(arena, s, int(controller.my().get("team", -1)))
	area.size = card.end - Vector2(14, 14 if gap == "" else 36) - area.position
	var span := hi - lo + Vector2.ONE
	var c := minf(area.size.x / span.x, area.size.y / span.y)
	var org := area.position + (area.size - span * c) / 2.0 - lo * c
	var cell := func(t: Vector3i) -> Rect2: return Rect2(org + Vector2(t.x, t.z) * c, Vector2(c, c))
	# The whole ship's footprint, faint, so the deck sits in its hull.
	var foot := {}
	for t: Vector3i in layout:
		foot[Vector2i(t.x, t.z)] = true
	for k: Vector2i in foot:
		draw_rect(Rect2(org + Vector2(k) * c, Vector2(c, c)), Color(0.5, 0.6, 0.75, 0.1))
	# Floors: rooms tinted by their system, corridors dark, hull darker.
	for t: Vector3i in layout:
		if t.y != _deck:
			continue
		var col: Array = layout[t]
		var ty: String = s.types[col[0]]
		var f: Color
		if ShipInterior.walkable(s, t):
			f = Color(0.3, 0.32, 0.36) if Defs.family(ty) == "hull" else RoomArt.accent(ty).darkened(0.55)
		else:
			f = Color(0.12, 0.13, 0.16)
		draw_rect(cell.call(t), f)
	# Walls (door gaps stay open).
	var w := maxf(1.5, c * 0.08)
	for t: Vector3i in layout:
		if t.y != _deck or not ShipInterior.walkable(s, t):
			continue
		var rc: Rect2 = cell.call(t)
		for d: Vector3i in ShipInterior.FLAT:
			if ShipInterior.walkable(s, t + d) and ShipInterior.connected(s, t, t + d):
				continue
			var a := rc.get_center() + Vector2(d.x, d.z) * c * 0.5
			var along := Vector2(absf(d.z), absf(d.x)) * c * 0.5
			draw_line(a - along, a + along, WALL_COL, w)
	# Doors: closed bar, LOCKED bar with a block, open gap, broken X.
	for k: Vector4i in ShipInterior.door_edges(s):
		if k.y != _deck or ShipInterior.is_hatch(k):
			continue
		var ab: Array = ShipInterior.door_tiles(k)
		var mid: Vector2 = ((cell.call(ab[0]) as Rect2).get_center() + (cell.call(ab[1]) as Rect2).get_center()) * 0.5
		var across := Vector2(ab[1].x - ab[0].x, ab[1].z - ab[0].z).normalized()
		DoorMark.draw(self, mid, across.orthogonal() * clampf(c * 0.3, 5.0, 14.0), s.doors.get(k, ShipInterior.DOOR_OPEN), s.door_locked(k), s.door_work.get(k, []), RoomAlarm.swell(arena, k) if s.door_work.has(k) else 1.0)
	for part: int in s.seal_left:
		for w2: Array in RoomSeal.ways(s, part):
			if w2[0].y == _deck:
				var a2: Vector2 = (cell.call(w2[0]) as Rect2).get_center()
				var b2: Vector2 = (cell.call(w2[1]) as Rect2).get_center()
				DoorMark.spikes(self, (a2 + b2) * 0.5, (b2 - a2).orthogonal().normalized() * clampf(c * 0.3, 5.0, 14.0))
	# System symbols, one per room.
	for i in s.types.size():
		var ci: Vector3i = s.cells[i]
		if ci.y != _deck or ShipInterior.is_structure(s.types[i]) or Defs.family(s.types[i]) == "hull" or s.ghost[i]:
			continue
		var tex: Texture2D = RoomArt.tex("icon_" + RoomArt.icon_name(s.types[i]))
		if tex == null:
			continue
		var sz: Vector3i = s.sizes[i]
		var pr := Rect2(org + Vector2(ci.x, ci.z) * c, Vector2(sz.x, sz.z) * c)
		var e := minf(pr.size.x, pr.size.y) * 0.72
		var tint := Color(1, 1, 1, 0.95) if s.hp[i] > 0.0 else Color(1, 1, 1, 0.45)
		draw_texture_rect(tex, Rect2(pr.get_center() - Vector2(e, e) / 2.0, Vector2(e, e)), false, tint)
		if Clarity.informed:   # names + health on Tab (G: numbers on Tab)
			var nm := "%s %d%%" % [ShipInterior.part_name(s.types[i]), roundi(100.0 * s.hp[i] / maxf(1.0, s.max_hp[i]))]
			var fw := _font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			_text(Vector2(pr.get_center().x - fw / 2.0, pr.end.y - 4.0), nm, 12, Color(1, 1, 1))
		if s.hp[i] <= 0.0:
			var wt: Texture2D = RoomArt.tex("icon_wrench")
			if wt:
				draw_texture_rect(wt, Rect2(pr.get_center() + Vector2(e * 0.15, -e * 0.55), Vector2(e, e) * 0.45), false, Color(1, 1, 1))
	for part: int in Skill.breathless(controller.arena, s, int(controller.my().get("team", -1))):
		var c0: Vector3i = s.cells[part]
		if c0.y == _deck:
			var sz0: Vector3i = s.sizes[part]
			DoorMark.no_air(self, org + Vector2(c0.x + sz0.x * 0.5, c0.z + sz0.z) * c - Vector2(0, 8.0))
	# Fire / breach on that deck.
	for pair in [[s.fires, "icon_flame", Color("ff9a1f")], [s.breaches, "icon_crack", Color("7fd0ff")]]:
		var tx: Texture2D = RoomArt.tex(pair[1])
		for t: Vector3i in pair[0]:
			if t.y == _deck and tx:
				var rc: Rect2 = cell.call(t)
				var e := c * (0.8 + 0.1 * sin(_t * 6.0))
				draw_texture_rect(tx, Rect2(rc.get_center() - Vector2(e, e) / 2.0, Vector2(e, e)), false, pair[2])
	# Ladders joining that deck to yours: brightest, with an arrow.
	var low := mini(_deck, _mine)
	var pulse := 0.8 + 0.2 * sin(_t * 5.0)
	var me := controller._walk_pos as Vector3
	var yp := org + Vector2(me.x, me.z) / ShipInterior.TILE * c + Vector2(c, c) * 0.5
	var near_m := Vector2(INF, INF)
	for t: Vector3i in layout:
		if t.y == low and ShipInterior.has_ladder(s, t, 1):
			var m0: Vector2 = (cell.call(Vector3i(t.x, _deck, t.z)) as Rect2).get_center()
			if m0.distance_to(yp) < near_m.distance_to(yp):
				near_m = m0
	for t: Vector3i in layout:
		if t.y != low or not ShipInterior.has_ladder(s, t, 1):
			continue
		var rc: Rect2 = cell.call(Vector3i(t.x, _deck, t.z))
		var m := rc.get_center()
		if m == near_m:
			# The next question is "how do I get there": the nearest ladder.
			var q := c * 0.62
			draw_rect(Rect2(m - Vector2(q, q), Vector2(q, q) * 2.0), Color(1, 1, 1), false, 3.0)
			_text(m + Vector2(-q, q + 15), "NEAREST", 13, Color(1, 1, 1))
		var e := c * 0.42 * pulse
		draw_rect(Rect2(m - Vector2(e, e), Vector2(e, e) * 2.0), LADDER_COL)
		var k := -1.0 if _deck > _mine else 1.0   # arrow up on screen = climb up
		draw_colored_polygon(PackedVector2Array([m + Vector2(0, k * e * 0.8), m + Vector2(-e * 0.6, -k * e * 0.3), m + Vector2(e * 0.6, -k * e * 0.3)]), Color(0.1, 0.08, 0.0))
	# Crew on that deck.
	var team := int(controller.my().get("team", -1))
	if gap != "":
		_text(Vector2(card.position.x + 14, card.end.y - 12), gap, 13, Color("fffbe8"))
	for part: int in arena.sensed.get(s.ship_id, {}):
		if s.cells[part].y == _deck:
			DoorMark.room(self, Rect2(org + Vector2(s.cells[part].x, s.cells[part].z) * c, Vector2(s.sizes[part].x, s.sizes[part].z) * c), arena.sensed[s.ship_id][part])
	if "avatar_pos" in arena:
		for peer in arena.avatar_pos:
			var ap: Array = arena.avatar_pos[peer]
			if int(ap[0]) != s.ship_id:
				continue
			var lp: Vector3 = ap[1]
			if ShipInterior.tile_of(lp).y != _deck or not arena.crew.has(peer):
				continue
			if arena.crew[peer].team != team:
				# An enemy is never a dot like your own: the same body as the Slug's mark.
				if PeopleSeen.level(arena, s, team, peer) == PeopleSeen.SPOT:
					DoorMark.person(self, org + Vector2(lp.x, lp.z) / ShipInterior.TILE * c + Vector2(c, c) * 0.5, clampf(c * 0.45, 8.0, 12.0))
				continue
			draw_circle(org + Vector2(lp.x, lp.z) / ShipInterior.TILE * c + Vector2(c, c) * 0.5, maxf(4.0, c * 0.2), Color(1, 1, 1))
	# You are here, projected onto that deck.
	var rr := maxf(7.0, c * 0.32) * (1.0 + 0.15 * sin(_t * 4.0))
	draw_arc(yp, rr, 0, TAU, 28, Color(0, 0, 0, 0.8), 5.0)
	draw_arc(yp, rr, 0, TAU, 28, Color(1, 1, 1), 2.5)
	_text(yp + Vector2(rr + 4, 5), "YOU", 14, Color(1, 1, 1))


func _text(p: Vector2, s: String, sz: int, col: Color) -> void:
	draw_string_outline(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 5, Color(0, 0, 0, 0.9))
	draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
