extends Control
## Screen overlay: brackets on every ship (red enemy, blue friend), the
## locked target, damaged parts of your own ship, team pings and hit markers.
## Off-screen ships and pings get an arrow at the screen edge.

const ENEMY := Color("ff5a4f")
const FRIEND := Color("4fc3f7")
const TARGET := Clarity.TARGET
const PING := Color("ffffff")

var arena: Node
var controller: Node
var _hit_until := 0.0
var _hit_kind := 0
var _edge_used: Array[Rect2] = []
var edge_said: Array[String] = []   # guard: and their words
var edge_arrows: Array[Rect2] = []   # guard: this frame's arrows at the edge
var edge_words: Array = []           # guard: [words, box]
var _hatch_arrow_frame := -1   # the suit's YOUR HATCH arrow drew this frame
var _seen := {}   # ship id -> last time its mark showed (lost in murk fades, vision)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_hit(kind: int) -> void:
	_hit_until = Time.get_ticks_msec() / 1000.0 + 0.25
	_hit_kind = kind


func _process(_delta: float) -> void:
	queue_redraw()


## Ship names placed this frame: plates never pile up.
var _names_placed: Array[Rect2] = []
## Every ship bracket on screen this frame (names keep off other brackets).
var _brackets: Array[Rect2] = []
var _foe_brackets: Array[Rect2] = []   # the enemies' alone: a friend's arcs give way
var part_rect := Rect2()   # the words TARGET PART this frame
var _pulls := []   # beams and cables on the screen this frame (pull_lines)
var edge_pack := ShipPack.new()   # far enemies off the screen in one direction: one arrow
var own_hurt := OwnMarks.new()   # the hurt parts of your own ship
var mates_said := []    # guard: [name, its plate, the bracket it steps aside for] of this frame
var mate_corners := []  # guard: a friend's round corners
var pod_marks := []   # guard: the parts marked to shoot off for a boarder
var off_drawn := []   # guard: the off signs on the target this frame

func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or arena == null or size.x < 100.0 or size.y < 100.0:
		return
	var font := ThemeDB.fallback_font
	_edge_used.clear()
	edge_arrows.clear()
	edge_said.clear()
	edge_words.clear()
	mates_said.clear()
	mate_corners.clear()
	_names_placed.clear()
	mouth_said = Rect2()
	_pulls = pull_lines(cam)
	var me: Dictionary = controller.my()
	if controller.watching != null and controller.watching.on() and controller.watched() == null:
		return   # your last picture, bare: only why your team is out
	if me.get("walk", 0) != 0:
		return  # Inside a ship: the camera is in the interior, not in space.
	if Engine.get_process_frames() - controller.eva_frame <= 2:
		_draw_eva(cam, font)
		_draw_mouths(cam, font, me.get("team", 0))
	var my_team: int = me.get("team", 0)
	var my_ship = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	var waits: Node = controller.waits_at() if my_ship == null else null   # dead: you see what your ship sees
	var from: Node = my_ship if my_ship else waits
	fire_said = []
	var fires_most: int = controller._fx.fires_most if controller._fx and from != null else 0
	_own = _own_box(cam, from) if waits or my_ship and controller.overlooks(my_ship, str(me.get("seat", ""))) else Rect2()
	_own_rings = _rings_of(cam, from) if _own.has_area() else []
	if _own.has_area():
		Clarity.own_ship_rect = _own   # a world's name keeps off it too
		Clarity.own_ship_frame = Engine.get_process_frames()
	names_said.clear()
	var locked: int = my_ship.target_id if my_ship else 0
	var t_now := Time.get_ticks_msec() / 1000.0
	var tgt_seen := false

	# Nearest names place first and win (vision r13): the rest step to a free
	# spot or drop to the bracket alone. Every bracket on screen is taken
	# ground for the other ships' names.
	var order: Array = []
	var sides := []   # enemy teams in sight: from the second on each name has its team's sign
	_brackets.clear()
	_foe_brackets.clear()
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or s == my_ship or not s.visible and not Closing.shown.has(id) or s == controller.dead_watch:
			continue
		var dd: float = cam.global_position.distance_to(s.global_position)
		order.append([-1.0 if id == locked else -0.5 if id == fires_most else dd, id])   # who fires has its words first
		if s.team != my_team and not s.team in sides and (Closing.shown.has(id) or Clarity.fog_sees(from.global_position if from else cam.global_position, s)) \
				and (s.team in [0, 1, 2, 3] or TeamSign.OTHERS.has(s.team)):
			sides.append(s.team)
		if not cam.is_position_behind(s.global_position):
			var rr: float = _half(cam, s, dd)
			if s.team != my_team and not Sides.harmless(s):
				_foe_brackets.append(Rect2(cam.unproject_position(s.global_position) - Vector2(rr, rr), Vector2(rr, rr) * 2.0))
			_brackets.append(Rect2(cam.unproject_position(s.global_position) - Vector2(rr, rr), Vector2(rr, rr) * 2.0))
	order.sort_custom(func(a, b): return a[0] < b[0])
	TeamSign.see(sides)   # at a gun, in the control room and outside too, not only at the helm (29 Dec)
	if from:
		_find_edge_packs(cam, from, order)
	else:
		edge_pack.packs.clear()
	var aimed := Sides.aimed_trader(cam.global_position, -cam.global_basis.z, order.map(func(q: Array) -> Node: return arena.ships[q[1]]))
	for o in order:
		var id: int = o[1]
		var s = arena.ships[id]
		# Sight radius (G): ships beyond it are not there for you, also
		# when you float outside (QA r5: 35-75 km markers piled up).
		var eye: Vector3 = from.global_position if from else cam.global_position
		var lost := 0.0
		if not Clarity.fog_sees(eye, s) and not Closing.shown.has(id):   # sight radius and nebula cover
			# Seen a moment ago and swallowed by the murk: fade out with a note,
			# never blink out (vision).
			lost = t_now - float(_seen.get(id, -99.0))
			if Clarity.fog_kind == "" or lost > Clarity.lost_fade:
				_seen.erase(id)
				continue
		else:
			_seen[id] = t_now
			if id == locked:
				tgt_seen = true
		var col := Clarity.ship_glow(s)
		if id == locked:
			col = TARGET
		var dist := cam.global_position.distance_to(s.global_position)   # sizes marks
		var shown := Clarity.range_to(s.global_position, cam)   # the number (one source)
		if lost > 0.0:
			col.a = 1.0 - lost / Clarity.lost_fade
			var where := Clarity.lost_where()
			_mark(cam, s.global_position, col, "LOST IN %s" % where, _half(cam, s, dist), false, font, false, s.team == my_team)
			continue
		# Short labels for everyone, full numbers for the locked target.
		# On a spacewalk, the ship your hatch is on is already pointed at by
		# YOUR HATCH when off screen: no second arrow with its name (QA r16).
		if controller.eva_home != null and id != locked and hatch_covers(_hatch_arrow_frame == Engine.get_process_frames(), s.global_position.distance_to(controller.eva_home), s.radius, _off_screen(cam, s.global_position)):
			continue
		# A friend off the screen gets no arrow at a gun either, as at the helm
		# (vision, 25 Dec), unless nearly lost; Tab shows them all.
		if (waits or controller.my().get("seat", "") != "") and s.team == my_team and id != locked and not Clarity.informed and not NearEnd.weak(s) \
				and _off_screen(cam, s.global_position):
			continue
		var off_pack := edge_pack.of(id)
		if off_pack and off_pack.ids[0] != id:
			continue   # the nearest of them holds the arrow
		if Sides.steps_back(s, locked, aimed):
			continue
		if id != locked and s.design.get("base", false) and Clarity.named_by_core(s):
			continue   # the mark of the Core in its vault names the place
		var label := "%s · %s%s" % [Sides.mark(s), Clarity.metres(shown), CloakWords.plate(s)]
		if off_pack:
			label = ShipPack.plate(off_pack, arena.ships)
		if Engine.get_process_frames() - controller.eva_frame <= 2 and s == Clarity.my_ship(arena, controller.my()):
			label = "YOUR SHIP " + Clarity.metres(shown)   # on a spacewalk there is one ship to go back to
			Clarity.name_said("YOUR SHIP", s.global_position)
		if id == locked:
			label = "%s  %s  %s%s" % [Clarity.target_word(s), Sides.titled(s), Clarity.metres(shown), CloakWords.plate(s)]
			if Clarity.informed:   # health numbers only on Tab (G)
				label += "  hull %d %%" % roundi(s.health_fraction() * 100)
		var words := true
		if s.team == my_team and id != locked and from != null and not label.begins_with("YOUR SHIP") and not s.design.get("base", false):
			label = FriendMark.words(s, Clarity.metres(shown))
		if s.team == my_team and id != locked and Clarity.fight_seen and from != null and not label.begins_with("YOUR SHIP"):
			if not FriendMark.shows(s, from.global_position) and not NearEnd.weak(s):
				continue
			words = FriendMark.named(s, from.global_position, -cam.global_basis.z)
		var out_at = controller._eva_pos()   # null for the one frame in which the ship was lost
		if id == Clarity.target_cut and Engine.get_process_frames() - Clarity.target_cut_frame <= 2 and _off_screen(cam, s.global_position):
			if id != fires_most:
				continue   # no gun of this seat gets there: no arrow says "that way" (critic, 30 Dec)
			col = Clarity.ship_glow(s)
		if id == fires_most:   # as the pilot reads it (vision, 29 Dec: INCOMING never said whose)
			label = (FIRES if my_ship else FIRES_SHIP) + ("%s · %s" % [s.mark_name(), Clarity.metres(shown)] if _off_screen(cam, s.global_position) else label) + controller._fx.fire_more()
		if label.begins_with("YOUR SHIP") and out_at != null and controller.near_hull(out_at, s):
			continue   # you touch it: nothing to fly to
		if not off_pack and id != locked and not _off_screen(cam, s.global_position):
			Clarity.name_said(s.mark_name(), s.global_position)
		_mark(cam, s.global_position, col, label, _half(cam, s, dist), id == locked, font, false, s.team == my_team, -1.0 if Sides.is_free(s) else Clarity.strength(s), Finds.TEAM if Sides.is_free(s) else s.team, s if NearEnd.weak(s) else null, words)

	# Where your team saw a cloaked ship last (the split view draws its own).
	if my_team >= 0:
		for l in CloakWords.lost(arena, my_team):
			var out_there := _off_screen(cam, l[1])
			var at: Vector3 = l[1]
			if not out_there:
				var tip := cam.unproject_position(at + (l[2] as Vector3).normalized() * 40.0) - cam.unproject_position(at)
				CloakWords.ring(self, cam.unproject_position(at), tip)
				var words := CloakWords.last(l[0], l[3])
				var lp := cam.unproject_position(at) + Vector2(-CloakWords.RING_PX, -CloakWords.RING_PX - 8.0)
				draw_string_outline(font, lp, words, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.8))
				draw_string(font, lp, words, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, CloakWords.INK)
			else:
				_mark(cam, at, CloakWords.INK, CloakWords.last(l[0], l[3]), 14.0, false, font, false, true)

	# Crew of yours on this hull: seen through it, so the pilot knows where.
	if my_ship and me.get("seat", "") != "":
		Outside.signs(self, func(w): return null if cam.is_position_behind(w) else cam.unproject_position(w), Rect2(Vector2.ZERO, size), arena, my_ship)

	# Hurt parts of your own ship: the helm's marks (OwnMarks), no rings.
	if my_ship and my_ship.alive:
		var middle := cam.unproject_position(my_ship.global_position)
		var tile := middle.distance_to(cam.unproject_position(my_ship.global_position + cam.global_basis.x * my_ship.CELL))
		own_hurt.draw(self, my_ship, func(m: int):
			var w: Vector3 = my_ship.global_transform * my_ship.cell_pos(m)
			return null if cam.is_position_behind(w) else cam.unproject_position(w), tile, controller.part_trouble)

	# Declared target tile: pulsing gold square on screen, and a lead circle
	# showing where to point so a shot meets it.
	var tgt = arena.ships.get(locked) if my_ship else null
	off_drawn = []
	pod_marks = []
	part_rect = Rect2()
	if tgt and tgt.alive and tgt_seen and Clarity.bracket_now().has_area():
		var at := func(m: int):
			var w: Vector3 = tgt.global_transform * tgt.cell_pos(m)
			return null if cam.is_position_behind(w) else cam.unproject_position(w)
		var mid := cam.unproject_position(tgt.global_position)
		var tile_px := mid.distance_to(cam.unproject_position(tgt.global_position + cam.global_basis.x * tgt.CELL))
		off_drawn = OffMarks.on_target(self, font, tgt, at, Clarity.bracket_now(), tile_px, Rect2(Vector2.ZERO, size).grow(-24.0), Clarity.hud_blocks, my_ship.target_module)
		if tile_px * 0.42 >= 6.0:   # far away its window has them
			var on := BoarderNeeds.marked(arena, my_ship, str(controller.my().get("seat", "")), multiplayer.get_unique_id(), tgt)
			pod_marks = BoarderNeeds.draw(self, on, at, Rect2(Vector2.ZERO, size).grow(-24.0), clampf(tile_px * 0.42, 6.0, 12.0), my_ship.target_module)
	pod_marks += SawOrder.draw(self, arena, my_ship, str(me.get("seat", "")), cam, Rect2(Vector2.ZERO, size).grow(-24.0))
	if tgt and tgt.alive and tgt_seen:
		var aim_point: Vector3 = tgt.global_position
		var has_tile: bool = my_ship.target_module >= 0 and my_ship.target_module < tgt.cells.size()
		if has_tile:
			aim_point = tgt.global_transform * tgt.cell_pos(my_ship.target_module)
		# Lead circle: where to point so a shot meets the tile.
		var seat: String = me.get("seat", "")
		var speed := _seat_speed(my_ship, seat)
		var lead_p := Vector2(-1.0e6, -1.0e6)
		if speed > 0.0:
			var dist: float = my_ship.global_position.distance_to(aim_point)
			var lead: Vector3 = aim_point + (tgt.velocity - my_ship.velocity) * (dist / speed)
			if not cam.is_position_behind(lead):
				lead_p = cam.unproject_position(lead)
				LeadRing.draw(self, lead_p, Clarity.bracket_now(), TARGET)
		if has_tile and not cam.is_position_behind(aim_point):
			var tp := cam.unproject_position(aim_point)
			var pr := 9.0 + 3.0 * sin(Time.get_ticks_msec() / 1000.0 * 7.0)
			# Dark edge first: the white square must read on pale hulls too.
			draw_rect(Rect2(tp - Vector2(pr, pr), Vector2(pr, pr) * 2.0), Color(0, 0, 0, 0.85), false, 6.0)
			draw_rect(Rect2(tp - Vector2(pr, pr), Vector2(pr, pr) * 2.0), TARGET, false, 3.0)
			# The name goes beside the marker, never across it (the 3D tile
			# box grows on screen as the target comes close) and never under
			# the lead circle: right of the marker, else left, else below.
			var tn: String = Clarity.target_part_words(tgt, my_ship.target_module, controller.arena)
			var tw: float = font.get_string_size(tn, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			var box_px: float = Unit.CELL * 0.6 * size.y / (2.0 * tan(deg_to_rad(cam.fov) * 0.5)) / maxf(cam.global_position.distance_to(aim_point), 1.0)
			var off: float = maxf(pr, box_px) + 10.0
			var at := tp + Vector2(off, 4)
			var placed := false
			var bk := Clarity.bracket_now()   # its top 20 px are the name's
			for cand: Vector2 in [tp + Vector2(off, 4), tp + Vector2(-off - tw, 4), tp + Vector2(-tw * 0.5, off + 14.0), tp + Vector2(-tw * 0.5, -off - 4.0), tp + Vector2(-tw * 0.5, off + 34.0), tp + Vector2(-tw * 0.5, -off - 24.0), tp + Vector2(-tw * 0.5, off + 54.0), tp + Vector2(off + 44.0, 4), tp + Vector2(-off - tw - 44.0, 4),
					Vector2(bk.get_center().x - tw * 0.5, bk.end.y + 18.0), Vector2(bk.end.x + 10.0, tp.y + 4.0), Vector2(bk.position.x - tw - 10.0, tp.y + 4.0),
					Vector2(bk.get_center().x - tw * 0.5, bk.end.y + 44.0), Vector2(bk.get_center().x - tw * 0.5, bk.position.y - 8.0)]:
				var cr := Rect2(cand + Vector2(-2, -13), Vector2(tw + 4.0, 17.0))
				if on_corner(cr, bk) or _on_other(cr, cam.unproject_position(tgt.global_position)):
					continue   # never across the bracket's corners (vision 25 Dec), nor a mark of the ship beside it (29 Dec)
				# Gun view: the sight sits at screen centre; keep the name off it.
				var sight := Clarity.gun_pov and Clarity.at_gun and cr.grow(6.0 if _own.has_area() else 28.0).has_point(Clarity.gun_sight_at)
				if not sight and not _on_window(cr) and not _names_placed.any(func(n: Rect2) -> bool: return n.intersects(cr)) and not on_edge_words(cr) and not cr.grow(9.0).has_point(lead_p) and not Clarity.under_hud(cr) and Rect2(Vector2.ZERO, size).encloses(cr):
					at = cand
					placed = true
					break
			Clarity.add_mark(Rect2(tp - Vector2(14, 14), Vector2(28, 28)))
			var there := Rect2(at + Vector2(-2, -13), Vector2(tw + 4.0, 17.0))
			# At the edge its arrow has the name and FIRING AT YOU: the part stands in the target window (film, 29 Dec).
			# While the target window is up it has these words: only the square here (vision, 29 Dec).
			if not window_says(tn) and (placed or not on_edge_words(there) and Rect2(Vector2.ZERO, size).encloses(there)):
				part_rect = there
				Clarity.add_mark(part_rect)
				draw_string_outline(font, at, tn, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.8))
				draw_string(font, at, tn, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, TARGET)

	if my_ship and controller.overlooks(my_ship, str(me.get("seat", ""))):
		_draw_would_mark(font, my_ship)

	# Team pings.
	var now := Time.get_ticks_msec() / 1000.0
	for pg in arena.pings.duplicate():
		if now > pg.until:
			arena.pings.erase(pg)
			continue
		var w = arena.ping_world_pos(pg)
		if w == null:
			continue
		var pulse := 10.0 + 4.0 * sin(now * 8.0)
		_mark(cam, w, PING, "%s: %s" % ["You" if pg.get("mine", false) else pg.who, pg.label], pulse, false, font, true)

	# Hit marker around the crosshair.
	if now < _hit_until:
		var c: Color = [Color(1, 0.6, 0.2), Color(0.6, 0.55, 1.0)][_hit_kind]
		var m := size / 2.0
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(m + d * 8.0, m + d * 16.0, c, 3.0)


## Half the width of a ship's corners at this distance from the eye. In the control
## room the lens changes with the fight, and they with it.
func _half(cam: Camera3D, s: Node, dist: float) -> float:
	var far: float = size.y * 0.5 / tan(deg_to_rad(cam.fov) * 0.5) * controller.room.CORNERS if controller.room.on() else 900.0
	return maxf(10.0, far * Saws.frame(s) / maxf(dist, 1.0))


## Does `r` lie on another ship's bracket than the one round `p`, or on my own ship
## seen from outside?
func _on_other(r: Rect2, p: Vector2) -> bool:
	return r.intersects(_own) or _brackets.any(func(b: Rect2) -> bool: return b.get_center().distance_to(p) > 1.0 and b.grow(3.0).intersects(r))


## In a control room without a gun: the part a click would mark, right of the cross,
## and whether it lies DEEP (weapons, 29 Dec: a marked bridge behind everything
## wasted all of a base's guns).
var would_mark := ""   # guard
var would_box := Rect2()   # guard
var _would: Array = []
var _would_t := -1.0
var _would_deep := DeepWords.new()

func _draw_would_mark(font: Font, my_ship: Node) -> void:
	would_mark = ""
	var now := Time.get_ticks_msec() / 1000.0
	if now - _would_t > 0.15:
		_would_t = now
		_would = controller.under_sight(my_ship)
	if _would.is_empty() or not is_instance_valid(_would[0]) or not _would[0].alive:
		return
	var t: Node = _would[0]
	var i: int = _would[1]
	if i < 0 or i >= t.types.size() or t.ship_id == my_ship.target_id and i == my_ship.target_module:
		return   # the ship's own name, or TARGET PART, says it
	would_mark = Clarity.part_name(t.types[i]).to_upper()
	var deep := _would_deep.of(t, i, my_ship.global_position)
	if deep != "":
		would_mark += " · " + deep
	var w := font.get_string_size(would_mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var mid: Vector2 = size * 0.5 + controller.cross_at()
	var box := Rect2(mid + Vector2(16, 9), Vector2(w + 12.0, 21.0))   # over the cross stand the plates
	var on: Vector2 = get_viewport().get_camera_3d().unproject_position(t.global_position)
	# Outside his corners, never over the parts you click (vision, 29 Dec).
	var half := _half(get_viewport().get_camera_3d(), t, get_viewport().get_camera_3d().global_position.distance_to(t.global_position)) + 7.0
	var his := Rect2(on - Vector2(half, half), Vector2(half, half) * 2.0)
	var row := clampf(mid.y + 9.0, his.position.y, his.end.y - 21.0)
	for at: Vector2 in [Vector2(his.end.x, row), Vector2(his.position.x, his.end.y), Vector2(his.end.x, his.end.y - 21.0), Vector2(his.position.x, his.end.y + 24.0), Vector2(his.position.x - box.size.x, row), Vector2(his.position.x, his.position.y - 21.0), Vector2(his.position.x, his.position.y - 45.0)]:
		var free := Rect2(at, box.size)
		if not Rect2(Vector2.ZERO, size).grow(-4.0).encloses(free):
			continue
		if not Clarity.all_blocks().any(func(b: Rect2) -> bool: return b != would_box and b.intersects(free)) and not _on_other(free, on) and not _names_placed.any(func(q: Rect2) -> bool: return q.intersects(free)):
			box = free
			break
	would_box = box
	draw_rect(box, Color(0.02, 0.03, 0.06, 0.82))
	draw_string(font, box.position + Vector2(6, 15), would_mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
	Clarity.add_mark(box)


## Do words at `r` cross a corner of the target's bracket (its rect as Clarity
## keeps it, 20 px of name on top)?
static func on_corner(r: Rect2, bracket: Rect2) -> bool:
	if not bracket.has_area():
		return false
	var b := Rect2(bracket.position + Vector2(0, 20), bracket.size - Vector2(0, 20))
	var k := b.size.x * 0.2
	for c: Vector2 in [b.position, Vector2(b.end.x, b.position.y), b.end, Vector2(b.position.x, b.end.y)]:
		if Rect2(c, Vector2.ZERO).expand(c + (b.get_center() - c).sign() * k).grow(3.0).intersects(r):
			return true
	return false


## Who fires at the ship I am in: the one that hurts us most, never a list (vision,
## 29 Dec), told at its own mark or at its arrow. clarity_fx.gd _see_fire knows who.
const FIRES := "FIRING AT YOU: "
const FIRES_SHIP := "FIRING AT YOUR SHIP: "   # you are dead and wait for it
const FIRES_SIZE := 15    # in white with a white edge: the stronger line in grey too
var fire_said := []      # guard: the words of this frame and their place


## A ship's words, with the warning before its name in white.
func _name_words(font: Font, at: Vector2, words: String, col: Color, fs: int) -> void:
	if words.begins_with("FIRING AT YOU"):
		var head := FIRES if words.begins_with(FIRES) else FIRES_SHIP
		draw_string_outline(font, at, head, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.8))
		draw_string(font, at, head, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
		at.x += font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		words = words.trim_prefix(head)
	Clarity.name_dist(self, font, at, words, col, fs, 4, 0.8)


## Is this ground at the edge taken: by a panel, another arrow or its words,
## for words also by a beam or a cable?
const EDGE_APART := 14.0   # px between two arrows with their names, or nobody knows whose is whose (vision, 28 Dec)

func on_edge_words(r: Rect2) -> bool:
	return _edge_used.any(func(u: Rect2) -> bool: return u.intersects(r))


func _edge_taken(r: Rect2, words: bool) -> bool:
	return Clarity.under_hud(r) or words and (on_line(_pulls, r) or on_incoming(r) or _on_window(r)) or _edge_used.any(func(u: Rect2) -> bool: return u.grow(EDGE_APART).intersects(r))


## My own ship as the control room without a gun sees it: whole, no name lies on it
## (vision, 29 Dec). Empty at every other seat.
var _own := Rect2()
var names_said: Array[Rect2] = []   # guard: the ships' names of this frame

## The shields round my own ship there, as [middle, radius] on the screen.
var _own_rings: Array = []

func _rings_of(cam: Camera3D, ship: Node) -> Array:
	var out := []
	for a: int in ship.shield_mods.size():
		var at: Vector3 = ship.global_transform * ship.cell_pos(ship.shield_mods[a])
		if a < ship.shield_arc_hp.size() and ship.shield_arc_hp[a] > 0.0 and not cam.is_position_behind(at):
			var mid := cam.unproject_position(at)
			out.append([mid, mid.distance_to(cam.unproject_position(at + cam.global_basis.x * ship.shield_reach(a)))])
	return out


## Pixels from a plate to the nearest of those circles, 0 on one.
static func near_rings(r: Rect2, rings: Array) -> float:
	var least := INF
	for c: Array in rings:
		least = minf(least, maxf(0.0, (c[0] as Vector2).distance_to((c[0] as Vector2).clamp(r.position, r.end)) - c[1]))
	return least


func _own_box(cam: Camera3D, ship: Node) -> Rect2:
	var out := Rect2()
	for i in ship.types.size():
		if ship.part_gone(i):
			continue
		var half := Vector3(ship.sizes[i]) * Unit.CELL * 0.5
		for k in 8:
			var at: Vector3 = ship.global_transform * (ship.cell_pos(i) + half * Vector3(1 if k & 1 else -1, 1 if k & 2 else -1, 1 if k & 4 else -1))
			if cam.is_position_behind(at):
				continue
			var q := cam.unproject_position(at)
			out = Rect2(q, Vector2.ONE) if not out.has_area() else out.expand(q)
	return out


## Which far enemies share an arrow at the edge (ShipPack.find_edge).
func _find_edge_packs(cam: Camera3D, me: Node, order: Array) -> void:
	var dirs := {}
	var metres := {}
	var teams := {}
	var locked = arena.ships.get(me.target_id)
	for o: Array in order:
		var s: Node = arena.ships[o[1]]
		if not ShipPack.may(s, me, locked) or not Clarity.fog_sees(me.global_position, s) or not _off_screen(cam, s.global_position):
			continue
		var at: Vector3 = cam.global_transform.affine_inverse() * s.global_position
		dirs[o[1]] = Vector2(at.x, -at.y)
		metres[o[1]] = Clarity.range_to(s.global_position, cam)
		teams[o[1]] = s.team
	edge_pack.find_edge(dirs, metres, teams, {controller._fx.fires_most: true} if controller._fx and controller._fx.fires_most != 0 else {}, Defs.game_time())


## Tractor beams and hook cables on the screen, each as [from, to]: a beam
## leaves the picture just where the name of the ship that holds it stands, and
## its arrowheads ran through the letters (vision, 25 Dec).
func pull_lines(cam: Camera3D) -> Array:
	var out := []
	for s: Node in arena.ships.values():
		if not s.alive or not s.visible:
			continue
		var ends := []
		if str(s.tractor_on) != "" and s.tractor_mod >= 0:
			ends.append([s.global_transform * s.cell_pos(s.tractor_mod), ShipSystems.tractor_end_pos(s, arena)])
		if str(s.hook_on) != "":
			ends.append(ShipSystems.hook_ends(s, arena))
		for e: Array in ends:
			if e.size() < 2 or e[1] == null:
				continue
			var a: Vector3 = cam.global_transform.affine_inverse() * (e[0] as Vector3)
			var b: Vector3 = cam.global_transform.affine_inverse() * (e[1] as Vector3)
			if a.z > -1.0 and b.z > -1.0:
				continue   # all of it behind the camera
			if a.z > -1.0:
				a = a.lerp(b, (a.z + 1.0) / (a.z - b.z))
			elif b.z > -1.0:
				b = b.lerp(a, (b.z + 1.0) / (b.z - a.z))
			out.append([cam.unproject_position(cam.global_transform * a), cam.unproject_position(cam.global_transform * b)])
	return out


## Whether one of the lines runs through the box or closer than 5 pixels.
static func on_line(lines: Array, box: Rect2) -> bool:
	var g := box.grow(5.0)
	var c := PackedVector2Array([g.position, Vector2(g.end.x, g.position.y), g.end, Vector2(g.position.x, g.end.y)])
	return lines.any(func(l: Array) -> bool: return not Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([l[0], l[1]]), c).is_empty())


## friendly: rounded corners + hollow edge arrow; hostile: square corners +
## solid arrow. Shape, not only colour, tells them apart (pirate teal and
## friendly blue both read pale grey with deutan/protan vision).
## The YOUR HATCH arrow stands for the ship the hatch is on while both
## point off screen (one arrow per thing).
static func hatch_covers(arrow_on: bool, hatch_dist: float, radius: float, off_screen: bool) -> bool:
	return arrow_on and off_screen and hatch_dist < radius * 1.6 + 6.0


func _off_screen(cam: Camera3D, world: Vector3) -> bool:
	return cam.is_position_behind(world) or not Rect2(Vector2.ZERO, size).grow(-24).has_point(cam.unproject_position(world))


func _mark(cam: Camera3D, world: Vector3, col: Color, label: String, r: float, locked: bool, font: Font, diamond := false, friendly := false, health := -1.0, team := -1, weak: Node = null, words := true) -> void:
	var rect := Rect2(Vector2.ZERO, size).grow(-24)
	var behind := cam.is_position_behind(world)
	var sign_w := TeamSign.ROOM if TeamSign.named(team) else 0.0   # the team's shape before the name, on Tab
	var ring_w := NearEnd.SIGN_ROOM if weak else 0.0   # nearly lost: a broken ring before it
	var p := cam.unproject_position(world)
	# On screen but behind a HUD panel (the ship bar, a card): an arrow at the
	# panel's edge points to it, like a thing off screen.
	var covered: bool = not behind and rect.has_point(p) and Clarity.under_hud(Rect2(p - Vector2(4, 4), Vector2(8, 8)))
	if behind or covered or not rect.has_point(p):
		# Edge arrow pointing toward it.
		var center := size / 2.0
		var dir := (p - center).normalized()
		if behind:
			dir = -dir
		if dir == Vector2.ZERO:
			dir = Vector2.DOWN
		var t := minf(absf((rect.size.x / 2.0) / dir.x) if dir.x != 0.0 else INF, absf((rect.size.y / 2.0) / dir.y) if dir.y != 0.0 else INF)
		var e := center + dir * t
		if covered:
			e = p
		# An edge arrow hidden under a HUD panel points at nothing (vision
		# r4: the locked target sat behind the ship bar): it slides along its
		# edge, or beside the panel that covers its ship, until it is clear.
		var txt := label.get_slice("  ", 0)
		var fires := label.begins_with("FIRING AT YOU")
		var fs := FIRES_SIZE if fires else 12
		var w := sign_w + ring_w + font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var down := 17.0 if sign_w > 0.0 else 12.0   # box top to the words' baseline
		var high := TeamSign.SIDE if sign_w > 0.0 else 18.0 if fires else 15.0
		if fires:
			down = maxf(down, 14.0)
		var slots := [e] if covered else Clarity.edge_slots(rect, e)
		var box := Rect2()   # the words; none = no room for them near any place of the arrow
		var spot := Vector2.INF
		for inset: float in range(0, 480 if covered or fires else 72, 12):
			for slot: Vector2 in slots:
				if spot != Vector2.INF and slot.distance_to(e) > 420.0:
					break   # far from where it points: rather the arrow alone, near
				var at := slot - (slot - center).normalized() * inset
				var eb := Rect2(at - Vector2(12, 12), Vector2(24, 24))
				if _edge_taken(eb, false):
					continue
				if spot == Vector2.INF:
					spot = at
				# Arrow and words find a place together: a name three rows from
				# its arrow belonged to nobody (raid from a gun, 25 Dec).
				# First behind its arrow, toward the middle: there it can be no other's.
				var places := [at + Vector2(16, -high * 0.5), at + Vector2(-16.0 - w, -high * 0.5), at + Vector2(-w * 0.5, -16.0 - high), at + Vector2(-w * 0.5, 16)]
				var first: int = (1 if dir.x > 0.0 else 0) if absf(dir.x) > absf(dir.y) else (2 if dir.y > 0.0 else 3)
				places.push_front(places.pop_at(first))
				for lp: Vector2 in places:
					var room := Rect2(lp, Vector2(w, high))
					if Rect2(Vector2.ZERO, size).grow(-6.0).encloses(room) and not _edge_taken(room, true):
						box = room
						spot = at
						break
				if box.has_area():
					break
			if box.has_area():
				break
		if spot != Vector2.INF:
			e = spot
		elif label.begins_with("FIRING AT YOU") and controller._range_hud:   # this one is never drawn under a panel
			e = controller._range_hud.hit_spot(center, dir, t, Rect2(Vector2.ZERO, size))
		var side := dir.orthogonal() * 7.0
		var tri := PackedVector2Array([e + dir * 10.0, e + side, e - side])
		if friendly:
			tri.append(tri[0])
			draw_polyline(tri, col, 2.0)
		else:
			draw_colored_polygon(tri, col)
		# The arrow's own box is taken: no words lie over it, its own neither.
		var arrow := Rect2(tri[0], Vector2.ZERO).expand(tri[1]).expand(tri[2]).grow(2.0)
		_edge_used.append(arrow)
		edge_arrows.append(arrow)
		edge_said.append(label)
		if not box.has_area():
			return   # no room left on that edge: the arrow alone, never a pile of text
		_edge_used.append(box)
		edge_words.append([txt, box])
		if label.begins_with("FIRING AT YOU"):
			fire_said.append([txt, box])
		Clarity.add_mark(box.merge(arrow))   # a cloud's name lay across one (raid, 25 Dec)
		# On a plate, as the pilot's are: shots fly through every edge.
		draw_rect(box.grow_individual(4.0, 1.0, 1.0, 1.0), Color(0.02, 0.03, 0.06, 0.75 * col.a))
		if sign_w > 0.0:
			TeamSign.before(self, box.position + Vector2(0, down), 12, team)
		if weak:
			NearEnd.before(self, box.position + Vector2(sign_w, down), 12, weak, friendly)
		sign_w += ring_w
		if fires:
			draw_rect(box.grow_individual(4.0, 1.0, 4.0, 1.0), Color.WHITE, false, 1.5)
		_name_words(font, box.position + Vector2(sign_w, down), txt, col, fs)
		return
	# Every mark is drawn twice: a dark under-stroke, then the colour, so it
	# reads on a white or orange star disc as well as on black space.
	var dark := Color(0, 0, 0, 0.75 * col.a)
	if not diamond:
		# A bracket is four corners round the target or it is not a bracket
		# (vision r4): it closes in until all four are on screen. A corner
		# that lies under a HUD panel or text line is drawn faint, so the
		# words over it stay readable.
		r = minf(r, minf(minf(p.x, size.x - p.x), minf(p.y, size.y - p.y)) - 6.0)
		r = maxf(r, 14.0)
	if diamond:
		var dia := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0), p + Vector2(0, -r)])
		draw_polyline(dia, dark, 4.5)
		draw_polyline(dia, col, 2.0)
	elif team in [Sides.TRADER, Finds.TEAM] and not locked:
		pass   # no threat, no corners
	elif friendly and not locked:
		pass   # round corners (FriendMark), in peace once its name has a place
	else:
		var box := Clarity.off_plate(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0))
		var k := minf(r, minf(box.size.x, box.size.y) * 0.5) * 0.4
		for cx in [-1, 1] if box.has_area() else []:
			for cy in [-1, 1]:
				var corner := Vector2(box.end.x if cx > 0 else box.position.x, box.end.y if cy > 0 else box.position.y)
				var arm := Rect2(corner, Vector2.ZERO).grow(3.0).expand(corner - Vector2(cx * k, 0)).expand(corner - Vector2(0, cy * k))
				if Clarity.corner_covered(corner, corner - Vector2(cx * k, cy * k)):
					continue
				var faint: bool = Clarity.under_hud(arm) or Clarity.incoming_now.intersects(arm) or _names_placed.any(func(n: Rect2) -> bool: return n.intersects(arm))
				var cdark := Color(dark, dark.a * 0.3) if faint else dark
				var ccol := Color(col, col.a * 0.3) if faint else col
				draw_line(corner, corner - Vector2(cx * k, 0), cdark, 4.5 if not locked else 6.0)
				draw_line(corner, corner - Vector2(0, cy * k), cdark, 4.5 if not locked else 6.0)
				draw_line(corner, corner - Vector2(cx * k, 0), ccol, 2.0 if not locked else 3.5)
				draw_line(corner, corner - Vector2(0, cy * k), ccol, 2.0 if not locked else 3.5)
	var fires := label.begins_with("FIRING AT YOU")
	var fs := FIRES_SIZE if fires else 13
	var lw := sign_w + ring_w + font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if locked:
		# The target window reads this to keep a clear gap to the bracket.
		Clarity.target_bracket = Rect2(p - Vector2(r, r + 20.0), Vector2(r * 2.0, r * 2.0 + 20.0))
		Clarity.target_bracket_frame = Engine.get_process_frames()
	Clarity.add_mark(Rect2(p - Vector2(r, r + 20.0), Vector2(maxf(r * 2.0, lw), r * 2.0 + 20.0)))
	# The name sits above the bracket; where a HUD panel or text line is in
	# the way it goes under the bracket, then inside its top edge. It is
	# never drawn across other text.
	# (Under the bracket it steps below the Tab health bar, never across it.)
	# In the gun view it also steps clear of the sight's arms (vision 23 Dec).
	var reach := name_reach(p, r, Clarity.gun_sight_at if Clarity.gun_pov and Clarity.at_gun else Vector2.INF)
	# A friend before your target: the target's bracket never gives way, so the
	# friend's corners go and its name stands beside that bracket (vision, 29 Dec).
	var mate := friendly and not locked and not diamond
	var before := Clarity.bracket_now() if mate else Rect2()
	if before.has_area() and not before.intersects(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0)):
		before = Rect2()
	var spots := name_spots(p, r, reach, lw, health >= 0.0)
	if _own.has_area():   # first over your own ship, else under it, with a line to its bracket
		for k in 4:
			for x: float in [-r, -lw * 0.5, r - lw]:
				spots.append(Vector2(p.x + x, _own.position.y - 16.0 - 26.0 * k))
	if before.has_area():
		var y := clampf(p.y + 5.0, before.position.y + 16.0, before.end.y)
		spots.clear()
		for dy: float in [0.0, 22.0, -22.0, 44.0]:
			spots.append(Vector2(before.end.x + 14.0, y + dy))
			spots.append(Vector2(before.position.x - 14.0 - lw, y + dy))
	var hidden := mate and not words and _foe_brackets.any(func(f: Rect2) -> bool: return f.encloses(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0).grow(-r * 0.4)))   # its arcs all give way: the name stands
	var named := false
	if fires:   # over the corners, higher if need be, before it goes under them (vision, 29 Dec)
		var over := []
		for k in 6:
			for x: float in [-r, r - lw, -lw * 0.5, r - lw - 40.0, -r + 40.0]:
				over.append(p + Vector2(x, -reach.x - 6.0 - 20.0 * k))
		spots = over + spots
	if not words and not before.has_area() and not hidden:   # a friend out of the way: its corners alone
		spots.clear()
	for lp: Vector2 in spots:
		var lr := Rect2(lp + Vector2(0, -13), Vector2(lw, 16))
		if sign_w > 0.0:   # as high as the sign, and as much farther from the bracket
			lp.y += -5.0 if lp.y < p.y else 5.0
			lr = Rect2(lp + Vector2(0, -18), Vector2(lw, TeamSign.SIDE))
		var plate := lr.grow_individual(5.0, 2.0, 5.0, 1.0)   # the dark plate, not the letters, keeps clear of the lines
		if lr.grow(10.0).intersects(_own) or fires and near_rings(lr.grow_individual(5.0, 2.0, 5.0, 1.0), _own_rings) < 9.0 or Clarity.under_hud(plate) or on_incoming(lr) or _on_window(lr) or lr.position.x < 4.0 or lr.end.x > size.x - 4.0 or lr.position.y < 4.0 or lr.end.y > size.y - 4.0:
			continue
		# Names never pile up: each takes a free place this frame (vision r11).
		var taken := false
		for q in _names_placed:
			if q.intersects(plate):
				taken = true
				break
		var own := Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0)
		for b: Rect2 in _brackets:
			if not taken and b.intersects(plate) and not (b.position.distance_to(own.position) < 1.0 and absf(b.size.x - own.size.x) < 1.0):
				taken = true
		if taken:
			continue
		_names_placed.append(plate)
		names_said.append(plate)
		if label.begins_with("FIRING AT YOU"):
			fire_said.append([label, plate])
		Clarity.add_mark(plate)   # world labels and their leaders keep off it
		# Every name stands on a plate (an edge alone is weak over a star or a
		# bright cloud), near-black so it melts into dark sky; the target stands
		# out by white, bracket and the word TARGET (vision r11b).
		var tie: Array = preload("res://scripts/clarity/split_view.gd").tie_line(own, plate)   # farther off: a line says whose it is
		if not tie.is_empty():
			draw_line(tie[0], tie[1], dark, 4.0)
			draw_line(tie[0], tie[1], Color(col, 0.8 * col.a), 1.5)
		draw_rect(plate, Color(0.02, 0.03, 0.06, 0.86 * col.a))
		if sign_w > 0.0:
			TeamSign.before(self, lp, 13, team)
			lp.x += sign_w
		if weak:
			NearEnd.before(self, lp, 13, weak, friendly)
			lp.x += ring_w
		if fires:
			draw_rect(plate, Color.WHITE, false, 1.5)
		_name_words(font, lp, label, col, fs)
		named = true
		if mate:
			mates_said.append([label, plate, before])
		break
	if mate and (named or Clarity.fight_seen) and not before.has_area():
		FriendMark.corners(self, p, r, col, _foe_brackets)   # rounded, same footprint as the square brackets
		mate_corners.append(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0))
	if health >= 0.0 and not before.has_area():
		Clarity.health_bar(self, p + Vector2(0, r + 7.0), maxf(36.0, r * 2.0), health)


## A target window lies there: the cards, or the big view (Tab, gun seat).
func _on_window(r: Rect2) -> bool:
	var tv: Control = controller._target_view
	return Clarity.card_windows.any(func(c: Rect2) -> bool: return c.intersects(r)) \
		or (is_instance_valid(tv) and tv.is_visible_in_tree() and tv.modulate.a > 0.05 and tv.get_global_rect().intersects(r))


func window_says(words: String) -> bool:
	var tv: Control = controller._target_view
	return is_instance_valid(tv) and tv.is_visible_in_tree() and tv.modulate.a > 0.05 and words in tv._stats.text


## Where a name may stand at its bracket, best place first (its baseline).
static func name_spots(p: Vector2, r: float, reach: Vector2, lw: float, bar: bool) -> Array:
	var out := [p + Vector2(-r, -reach.x - 6), p + Vector2(-r, reach.y + (30 if bar else 16)), p + Vector2(-r + 6, -r + 18), p + Vector2(r - lw, -reach.x - 6), p + Vector2(r - lw - 6, -r + 18), p + Vector2(-r + 6, r - 8)]
	# Last, lines higher and slid sideways: low in the picture, between the ship
	# bar and the key row, the nearest foe had no name at a gun (28 Dec).
	var high := []
	for k in 4:
		for x: float in [-r, -lw * 0.5, r - lw]:
			high.append(p + Vector2(x, -reach.x - 6.0 - 22.0 * k))
	if r >= 40.0 and lw + 12.0 <= r * 2.0:
		return out + high
	# Too small to hold its name: beside it, never across it (25 Dec: a far
	# target's name lay on its own bracket and on the sign in the middle).
	return [out[0], out[1], out[3], p + Vector2(r + 30.0, 5.0), p + Vector2(-r - 30.0 - lw, 5.0)] + high


## INCOMING has one place all fight long: a name steps off it before the first
## volley, so it does not hop with every shot (QA r24, r25).
static func on_incoming(lr: Rect2) -> bool:
	return Clarity.incoming_keep.grow(3.0).intersects(lr) or Clarity.incoming_now.grow(3.0).intersects(lr)


## How far over (x) and under (y) p a name must stay for a bracket of half
## size r, with the gun sight at `sight` (its arms are 22 px long).
static func name_reach(p: Vector2, r: float, sight: Vector2) -> Vector2:
	if sight == Vector2.INF or absf(sight.x - p.x) > r + 200.0 or absf(sight.y - p.y) > r + 26.0:
		return Vector2(r, r)
	return Vector2(maxf(r, p.y - sight.y + 26.0), maxf(r, sight.y - p.y + 26.0))


## Shot speed of the first gun in a seat (0 if the seat has none).
func _seat_speed(ship: Node, seat: String) -> float:
	if seat == "":
		return 0.0
	for i in ship.types.size():
		if ship.seat_of[i] == seat and Defs.MODULES[ship.types[i]].has("weapon"):
			return Clarity.speed(Defs.WEAPONS[Defs.MODULES[ship.types[i]].weapon])
	return 0.0


## The plate in reach that R would mend, outlined; while you work, its health
## as a bar over your head, as inside.
func _draw_eva_job(cam: Camera3D, font: Font) -> void:
	var job: Dictionary = controller.eva_job
	if job.is_empty() or not is_instance_valid(job.ship) or job.why == "inside":
		return
	var s: Node = job.ship
	var i: int = job.part
	var half := Vector3(s.sizes[i]) * Unit.CELL * 0.51
	var col := Color("fffbe8") if job.why == "" else Color("ffa63d")
	var pts := []
	for k in 8:
		var w: Vector3 = s.global_transform * (s.cell_pos(i) + half * Vector3(1 if k & 1 else -1, 1 if k & 2 else -1, 1 if k & 4 else -1))
		if cam.is_position_behind(w):
			return
		pts.append(cam.unproject_position(w))
	for pass_ in 2:
		for k in 8:
			for b in [1, 2, 4]:
				if not k & b:
					var c := Color(0, 0, 0, 0.7) if pass_ == 0 else col
					var wide := 5.0 if pass_ == 0 else 2.0
					if job.why == "":
						draw_line(pts[k], pts[k | b], c, wide)
					else:   # refused: broken lines, so the shape says it too
						draw_dashed_line(pts[k], pts[k | b], c, wide + 1.0, 9.0)
	if not controller.eva_working:
		return
	var a: Node3D = arena.eva_node(multiplayer.get_unique_id())
	if a == null or cam.is_position_behind(a.global_position):
		return
	var f: float = 0.0 if s.ghost[i] else clampf(s.hp[i] / maxf(s.max_hp[i], 1.0), 0.0, 1.0)
	var p := cam.unproject_position(a.global_position + cam.global_basis.y * 1.5)
	var r := Rect2(p.x - 75.0, p.y - 26.0, 150.0, 12.0)
	draw_rect(r.grow(3.0), Color(0.02, 0.03, 0.06, 0.85))
	draw_rect(Rect2(r.position, Vector2(r.size.x * f, r.size.y)), Color("fffbe8"))
	draw_rect(r, Color(1, 1, 1, 0.8), false, 1.0)
	var t := "%d %%" % roundi(f * 100.0)
	draw_string_outline(font, Vector2(r.end.x + 8.0, r.end.y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.9))
	draw_string(font, Vector2(r.end.x + 8.0, r.end.y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)


var mouth_said := Rect2()   # guard: where the grinder's words stand this frame

## In a suit, an enemy grinder in sight says what it is, under its mouth.
func _draw_mouths(cam: Camera3D, font: Font, team: int) -> void:
	var words := "GRINDER · touching it kills"
	var w := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	for s in arena.ships.values():
		if s.team == team or not s.alive or not s.visible:
			continue
		for i in Grinder.mouths(s):
			var at: Vector3 = s.global_transform * Grinder.mouth(s, i)
			var d := cam.global_position.distance_to(at)
			if not Grinder.runs(s, i) or d > Grinder.NAMED or cam.is_position_behind(at):
				continue
			var p := cam.unproject_position(at)
			var r := 4.0 * size.y / (2.0 * tan(deg_to_rad(cam.fov) * 0.5)) / maxf(d, 1.0) * 0.5 + 6.0
			for lp: Vector2 in [p + Vector2(-w * 0.5, -r - 6.0), p + Vector2(-w * 0.5, r + 16.0), p + Vector2(r + 8.0, 5.0), p + Vector2(-r - 8.0 - w, 5.0)]:
				var box := Rect2(lp + Vector2(-5, -15), Vector2(w + 10.0, 20.0))
				if Clarity.under_hud(box) or on_incoming(box) or not Rect2(Vector2.ZERO, size).encloses(box) or _names_placed.any(func(n: Rect2) -> bool: return n.intersects(box)):
					continue
				_names_placed.append(box)
				Clarity.add_mark(box)
				mouth_said = box
				draw_rect(box, Color(0.02, 0.03, 0.06, 0.86))
				draw_string_outline(font, lp, words, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.8))
				draw_string(font, lp, words, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Clarity.AMBER)
				break


## Spacewalk (vision: people are most lost there): your own nearest hatch marked in the world, with an
## edge arrow when it is off screen. Pale blue = yours, like the health ramp.
func _draw_eva(cam: Camera3D, font: Font) -> void:
	var own := Color("8ccbff")
	var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 1000.0 * 7.0)
	_draw_eva_job(cam, font)
	if controller.eva_home == null:
		return
	var w: Vector3 = controller.eva_home
	Clarity.name_said(str(controller.eva_home_word), w)
	var label := "%s  %s" % [controller.eva_home_word, Clarity.metres(controller.eva_home_d)]
	var lw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var inner := Rect2(Vector2(60, 60), size - Vector2(120, 120))
	var behind := cam.is_position_behind(w)
	var p := cam.unproject_position(w)
	if behind:
		label += "  ·  behind you"
		lw = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	if not behind and inner.has_point(p) and not Clarity.under_hud(Rect2(p - Vector2(18, 18), Vector2(36, 36))):
		# A ring with four ticks: "come in here".
		var r := 15.0 + 2.0 * pulse
		draw_arc(p, r, 0.0, TAU, 32, Color(0, 0, 0, 0.8), 5.0)
		draw_arc(p, r, 0.0, TAU, 32, own, 2.5)
		for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(p + d * (r - 7.0), p + d * (r - 2.0), own, 2.5)
		var lp := p + Vector2(r + 8.0, 5.0)
		if lp.x + lw > size.x - 8.0 or Clarity.under_hud(Rect2(lp + Vector2(0, -13), Vector2(lw, 17))):
			lp = p + Vector2(-r - 8.0 - lw, 5.0)
		draw_rect(Rect2(lp + Vector2(-5, -15), Vector2(lw + 10.0, 20.0)), Color(0.02, 0.03, 0.06, 0.8))
		Clarity.name_dist(self, font, lp, label, own, 14)
		Clarity.add_mark(Rect2(p - Vector2(r, r), Vector2(r * 2.0, r * 2.0)))
		Clarity.add_mark(Rect2(lp + Vector2(-5, -15), Vector2(lw + 10.0, 20.0)))   # a place's name keeps off the words too
		_names_placed.append(Rect2(lp + Vector2(-5, -15), Vector2(lw + 10.0, 20.0)))
		Clarity.add_pointer(w, Rect2(p - Vector2(r, r), Vector2(r * 2.0, r * 2.0)).merge(Rect2(lp + Vector2(0, -13), Vector2(lw, 17))))
		return
	# Off screen (or under a panel): an arrow on a ring round the centre,
	# stepping inward until arrow and words stand free.
	var c := size * 0.5
	var sp := p
	if behind:
		sp = size - sp
	var d := (sp - c).normalized() if sp.distance_to(c) > 1.0 else Vector2.DOWN
	var at := c + d * minf(size.x, size.y) * 0.4
	for rad: float in [0.42, 0.34, 0.26, 0.18]:
		var a2 := c + d * minf(size.x, size.y) * rad
		var lx := a2.x - lw * 0.5
		if absf(d.x) > absf(d.y):
			lx = a2.x - 22.0 - lw if d.x > 0.0 else a2.x + 22.0
		var lr := Rect2(lx - 4.0, a2.y - (signf(d.y) * 34.0 if absf(d.x) <= absf(d.y) else 0.0) - 10.0, lw + 8.0, 20.0).merge(Rect2(a2 - Vector2(30, 30), Vector2(60, 60)))
		if not Clarity.under_hud(lr) and Rect2(Vector2.ZERO, size).encloses(lr):
			at = a2
			break
	var o := d.orthogonal()
	var tri := PackedVector2Array([at + d * 28.0, at + o * 15.0, at - o * 15.0])
	var rim := tri.duplicate()
	rim.append(tri[0])
	draw_polyline(rim, Color(0, 0, 0, 0.9), 5.0)
	draw_colored_polygon(tri, own)
	# Words beside the arrow, on the side it does not point to.
	var tp := Vector2(at.x - lw * 0.5, at.y - signf(d.y) * 34.0 + 5.0)
	if absf(d.x) > absf(d.y):
		tp = Vector2(at.x - 22.0 - lw if d.x > 0.0 else at.x + 22.0, at.y + 5.0)
	draw_rect(Rect2(tp + Vector2(-5, -15), Vector2(lw + 10.0, 20.0)), Color(0.02, 0.03, 0.06, 0.8))
	Clarity.name_dist(self, font, tp, label, own, 14)
	# Taken ground: other edge arrows and their names keep off it, and the
	# ship it points into gets no second arrow (QA r16 EVA pile-up).
	var taken := Rect2(tri[0], Vector2.ZERO).expand(tri[1]).expand(tri[2]).merge(Rect2(tp + Vector2(-4, -15), Vector2(lw + 8.0, 20.0))).grow(4.0)
	_edge_used.append(taken)
	_names_placed.append(taken)   # no ship's name across YOUR HATCH
	Clarity.add_mark(taken)
	Clarity.add_pointer(w, taken)   # the tutor's marker for the hatch uses this arrow
	_hatch_arrow_frame = Engine.get_process_frames()

