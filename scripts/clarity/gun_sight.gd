extends Control
## Gun view sight (G 2026-12-10: "an aiming mode where you see from the pov of
## the gun and can just aim freely and then shoot"). Drawn only in the view
## over the gun: the mouse turns the gun, a click fires.
##  - a crosshair where the shots will fly (projected from the gun, not the
##    screen centre, so the eye above the barrel does not lie),
##  - the edge of the gun's cone as a faint dashed ring: inside it the gun
##    can turn, outside it cannot,
##  - when the aim leaves the cone, the crosshair becomes an X with
##    NO ARC and an arrow back toward the cone; when our own hull is in
##    the way, BLOCKED (shape + word, never colour alone).

const Bar := preload("res://scripts/clarity/volley_bar.gd")
const SIGHT := Color("fffbe8")   # your own shots' colour (clarity rule)
const BAD := Clarity.ACT
const FAR := 600.0               # crosshair distance with no target

var arena: Node
var controller: Node
## Seconds in this seat with the view on: the "mouse aims, click fires" line
## shows for the first few (G's ninth point: the one obvious next action).
var _seat_t := 0.0
var _seat := ""
var _shots_seen := 0
var keys_now: Array = []   # the key row as last drawn, for the guard


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	visible = Clarity.gun_pov and Clarity.at_gun and not Clarity.map_open
	var seat: String = controller.my().get("seat", "") if controller else ""
	if seat != _seat:
		_seat = seat
		_seat_t = 0.0
		_shots_seen = int(controller._volley) if controller else 0
	if visible:
		_seat_t += delta
		queue_redraw()


func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or arena == null or controller == null:
		return
	var me: Dictionary = controller.my()
	var seat: String = me.get("seat", "")
	var ship = arena.ships.get(me.get("ship", 0))
	if ship == null or seat == "" or seat == "helm":
		return
	var guns := ControlLinks.guns_at(ship, seat)
	var eye: int = controller.eye_gun(ship, seat)   # the control room looks from this one
	if guns.is_empty() or controller.digs_now(ship, seat):
		_cut_seat(cam, ship, seat)
		return
	cut_now = {}
	arc_said = ""
	var dir: Vector3 = controller._aim_dir(ship)
	var from: Vector3 = controller._turret_pos(ship, seat)
	var font := ThemeDB.fallback_font
	var reach := FAR
	# At a rock the bar below says "[CLICK] cut ore": one key, one meaning.
	var ore: bool = controller.nothing_to_shoot(ship) and GunCut.offered(arena, ship, seat)
	var tgt = arena.ships.get(ship.target_id)
	_look_at_target(cam, ship, guns, from, tgt)
	if tgt and tgt.alive:
		reach = clampf(from.distance_to(tgt.global_position), 40.0, 2000.0)
	elif not ore and (_seat_t < 12.0 or Clarity.informed) and controller.nearest_lockable() != 0:
		# No lock: nothing stops you shooting, but a lock gives the lead ring.
		# Said for the first seconds in the seat, then only on Tab.
		var hp := Vector2(size.x / 2.0, size.y * 0.16)
		if not Clarity.under_hud(Rect2(hp + Vector2(-190, -22), Vector2(380, 32))):
			_caps(font, hp, [["T", "lock the nearest enemy (shows where to lead)", 1.0]], SIGHT)

	# Cone edge of the first working gun (a seat's guns share a facing).
	var g: int = guns[0]
	for i in guns:
		if ship.hp[i] > 0.0:
			g = i
			break
	if eye >= 0:
		g = eye
	var arc := Gunnery.arc_deg(ship.types[g])
	var face: Vector3 = (ship.global_basis * Gunnery.gun_dir(ship, g)).normalized()
	if arc < 180.0:
		_draw_cone(cam, from, face, ship, arc)

	# Can the seat fire where it points?
	var ok := 0
	var alive := 0
	var why := "arc"
	for i in guns:
		if ship.hp[i] <= 0.0:
			continue
		alive += 1
		var b := Gunnery.can_bear(ship, i, ControlLinks.dir_of(ship, i, eye, dir, reach))
		if b == "":
			ok += 1
		elif b in ["blocked", "slow"]:
			why = b
	Clarity.gun_bears = ok > 0
	Clarity.gun_why = why
	Clarity.gun_bears_frame = Engine.get_process_frames()
	if eye >= 0:
		_from_gun(font, ship, eye)
	_drone(cam, font, ship, from, dir, Clarity.speed(Defs.WEAPONS[Defs.MODULES[ship.types[g]].weapon]))
	keys_now = []
	keys_box = Rect2()
	if _seat_t < 20.0 or int(controller._volley) == _shots_seen or Clarity.informed:
		# Until you have fired once (or 20 s): what to do here. CLICK goes dim
		# while no gun of yours can fire where it points, or a warhead's doors
		# stand open: that click has been made (QA round 52).
		var bar: Control = controller.get("_volley_bar")
		var shown: bool = bar != null and bar.visible and bar.shows
		var row := keys_at(size, bar.global_position.y if shown else size.y - 90.0, bar.under_tiles() if shown else 0.0)
		keys_now = [KeyWords.GUN[0] + [1.0], KeyWords.GUN[1] + [1.0 if ok > 0 and not ship.doors_part in guns and not (shown and (bar.no_shot or bar.no_foe)) else 0.35], KeyWords.GUN[2] + [1.0]]
		if ore:
			keys_now.remove_at(1)
		if row.y + 9.0 <= size.y:
			_caps(font, row, keys_now, SIGHT)
			keys_box = _caps_box
		else:   # what the bar says of your guns comes first
			keys_now = []
	var aim_w := from + dir * reach
	if cam.is_position_behind(aim_w):
		return
	var p := cam.unproject_position(aim_w)
	Clarity.gun_sight_at = p
	# No region's name lies across what you aim at.
	Clarity.add_mark(to_global_rect(Rect2(p - Vector2(24, 24), Vector2(48, 48))))
	far_said = far_words(arena, ship, guns, tgt) if alive > 0 else ""
	if far_said != "":   # under the word at the cross, whether they bear or not
		_label(font, p + Vector2(0, 20 if ok == 0 else 0), far_said, Color(1, 1, 1, 0.9))
	shells_said = BattleStations.shell_words(ship, guns) if alive > 0 and BattleStations.has(ship) else ""
	if shells_said != "":
		_label(font, p + Vector2(0, (20 if ok == 0 else 0) + (20 if far_said != "" else 0)), shells_said, Color(1, 1, 1, 0.9))
	if alive == 0:
		_x(p, BAD)   # the big line and the tiles have the word (vision, 28 Dec: said seven times)
	elif ok == 0:
		_x(p, BAD)
		# Said from the gunner's seat first: which way to move the sight (the
		# arrow shows the same way), then what the pilot could do instead.
		# ("PILOT: TURN LEFT" beside an arrow pointing right read as a
		# contradiction, vision r4.)
		var aim_word := ""
		if why == "arc" and not cam.is_position_behind(from + face * reach):
			var av := cam.unproject_position(from + face * reach) - p
			if av.length() > 40.0:
				aim_word = ("AIM RIGHT" if av.x > 0.0 else "AIM LEFT") if absf(av.x) >= absf(av.y) else ("AIM DOWN" if av.y > 0.0 else "AIM UP")
		var still: bool = ship.design.get("base", false) or not flown(ship)   # a base turns for nobody, a ship only with a pilot
		var turn := _turn_word(ship, g, dir).to_lower().replace("turn ", "turns ").replace("nose ", "noses ")
		if why == "slow":
			var by_hand: bool = guns.any(func(i: int) -> bool: return BattleStations.by_hand(ship, i))
			_label(font, p, "SHIPS THIS SMALL: WITHIN %d m" % int(BattleStations.HAND_REACH) if by_hand else "TOO SLOW TO FOLLOW A SHIP THIS SMALL", BAD)
			return
		if why == "arc" and target_from != "":
			# To the target there is one way, and only one thing sends you there (critic, 30 Dec:
			# "aim elsewhere" beside the arrow TARGET). No arrow of the cone's beside it.
			arc_said = target_words(target_from, target_side, "" if still else _turn_word(ship, g, (tgt.global_position - from).normalized()).to_lower())
			_label(font, p, arc_said, BAD)
			return
		_label(font, p, blocked_words("" if still else clears(ship, g, ControlLinks.dir_of(ship, g, eye, dir, reach))) if why == "blocked" \
			else arc_words(aim_word, "" if still else turn), BAD)
		if why == "arc":
			arc_said = arc_words(aim_word, "" if still else turn)
		if why == "arc" and not cam.is_position_behind(from + face * reach):
			# Arrow from the X back toward the middle of the cone.
			var c := cam.unproject_position(from + face * reach)
			var v := c - p
			if v.length() > 40.0:
				var d := v.normalized()
				var tip := p + d * 34.0
				draw_line(p + d * 16.0, tip, BAD, 2.5)
				draw_line(tip, tip - d.rotated(0.5) * 9.0, BAD, 2.5)
				draw_line(tip, tip - d.rotated(-0.5) * 9.0, BAD, 2.5)
	else:
		_cross(p, SIGHT)
		if target_from == "ship" and target_off:   # no arrow leads to it: this is why
			arc_said = target_words(target_from, target_side, "" if ship.design.get("base", false) or not flown(ship) else _turn_word(ship, g, (tgt.global_position - from).normalized()).to_lower())
			_label(font, p, arc_said, SIGHT)
			return
		# Counted once: with a target, or many guns, the bar's head word has it.
		if ok < alive and eye < 0 and not (tgt and tgt.alive):
			_label(font, p, "%d OF %d GUNS BEAR" % [ok, alive], SIGHT)


var shells_said := ""   # guard: what the roof guns have left, as written
var far_said := ""   # guard: the line about far shots, as written

## At an Outpost's roof guns, a part chosen, and nobody near enough to hit one
## (BattleStations.scatter; vision, 29 Dec: the seat says the truth).
static func far_words(arena_: Node, ship: Node, guns: Array, t: Node) -> String:
	if t != null and t.alive and BattleStations.no_part(ship, t):
		# Farther out nothing hits it at all, and the lines above say so (QA, 29 Dec).
		return BattleStations.SMALL_WORDS if ship.global_position.distance_to(t.global_position) <= BattleStations.HAND_REACH else ""
	if t == null or not t.alive or ship.target_module < 0 or not guns.any(func(i: int) -> bool: return ship.hp[i] > 0.0 and BattleStations.scatter(ship, i, arena_) > 0.0 \
			and ship.global_position.distance_to(t.global_position) <= Gunnery.reach_on(ship, i, t)):
		return ""
	return "FAR SHOTS HIT THE SHIP, NOT THE MARKED PART"


const SIDE_HELD := 0.5   # s before what is said of the target changes: at the edge it would blink
var target_from := ""     # "gun": a gun of yours can turn to the target; "ship": only the ship can; "" = no target
var target_off := false   # it is off the screen
var target_side := ""     # where the arrow to it stands: "TO THE RIGHT", "TO THE LEFT", "ABOVE", "BELOW", "BEHIND YOU"; "" = in view
var _side_next := ""
var _side_since := 0.0

## Who can bring a gun of this seat to bear on the target: you or the pilot.
func _look_at_target(cam: Camera3D, ship: Node, guns: Array, from: Vector3, tgt: Node) -> void:
	var is_now := ""
	if tgt != null and tgt.alive and not guns.all(func(i: int) -> bool: return ship.hp[i] <= 0.0):
		var to: Vector3 = (tgt.global_position - from).normalized()
		is_now = "gun" if guns.any(func(i: int) -> bool: return ship.hp[i] > 0.0 and Gunnery.in_arc(ship, i, to)) else "ship"
		target_off = cam.is_position_behind(tgt.global_position) or not Rect2(Vector2.ZERO, size).grow(-24.0).has_point(cam.unproject_position(tgt.global_position))
		target_side = _side_of(cam, tgt.global_position) if target_off else ""
	if is_now != _side_next:
		_side_next = is_now
		_side_since = _seat_t
	if target_from == "" or is_now == "" or _seat_t - _side_since >= SIDE_HELD or _seat_t < _side_since:
		target_from = is_now
	Clarity.target_cut = tgt.ship_id if target_from == "ship" else 0
	Clarity.target_turn = target_from == "gun"
	Clarity.target_cut_frame = Engine.get_process_frames()


## The edge of the screen its arrow stands at (as markers.gd puts it there).
func _side_of(cam: Camera3D, world: Vector3) -> String:
	var v := cam.unproject_position(world) - size / 2.0
	if cam.is_position_behind(world):
		v = -v
	if absf(v.x) * size.y >= absf(v.y) * size.x:
		return "TO THE RIGHT" if v.x > 0.0 else "TO THE LEFT"
	if cam.is_position_behind(world):
		return "BEHIND YOU"
	return "BELOW" if v.y > 0.0 else "ABOVE"


## Somebody holds the stick: only then "the pilot must turn" is an order to anybody.
func flown(ship: Node) -> bool:
	return arena.seat_taken(ship.ship_id, "helm") or "helm" in arena.drone_seats(ship) and not ship.bot_out.has("helm")


## A gun that only has to be swung round is not out of its arc (vision, 30 Dec).
static func target_words(who: String, side: String, turn: String) -> String:
	if who == "gun":
		return "AIM AT YOUR TARGET" if side == "" else "YOUR TARGET IS %s: follow the arrow" % side
	return "NO GUN HERE REACHES YOUR TARGET" + ("" if turn == "" else ": the pilot must " + turn.replace("nose up", "bring the nose up").replace("nose down", "bring the nose down"))


var arc_said := ""   # guard: the line past the edge of the arc, "" = not said
var from_now := ""   # guard: the gun the view is from, as written

## The control room names the gun it looks from, over the bar's head word.
func _from_gun(font: Font, ship: Node, eye: int) -> void:
	from_now = "VIEW FROM %s" % ControlLinks.gun_name(ship, eye)
	var bar: Control = controller.get("_volley_bar")
	var y: float = bar.global_position.y - 26.0 if bar and bar.visible and bar.shows else size.y - 130.0
	_label(font, Vector2(size.x / 2.0, y), from_now, SIGHT, 0.0)


## What the mark says, for the guard test ("" = no enemy drone near the sight).
var drone_said := ""
const DRONE_CONE := 9.0      # degrees round the sight
const DRONE_REACH := 500.0

## An enemy drone near the sight: brackets in its team's colour, what it is and
## its health, and a ring where to shoot so the bolt meets it.
func _drone(cam: Camera3D, font: Font, ship: Node, from: Vector3, dir: Vector3, speed: float) -> void:
	drone_said = ""
	var e := OutDrones.in_sight(arena, ship, from, dir, DRONE_REACH, deg_to_rad(DRONE_CONE), speed)
	if e.is_empty():
		return
	var d: Dictionary = e[0].house_drones[e[1]]
	var fig = e[0].get_meta("out_figs", {}).get(e[1])
	var at: Vector3 = fig.global_position if is_instance_valid(fig) else OutDrones.world(e[0], d)
	if cam.is_position_behind(at) or cam.is_position_behind(e[2]):
		return
	var p := cam.unproject_position(at)
	var c := Clarity.glow(e[0].team)
	var edge := cam.unproject_position(at + cam.global_basis.x * 5.0)
	var h := maxf(12.0, p.distance_to(edge))
	for w in [[Color(0, 0, 0, 0.7), 5.0], [c, 2.5]]:
		for q in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var k: Vector2 = p + q * h
			draw_line(k, k - Vector2(q.x * h * 0.5, 0), w[0], w[1])
			draw_line(k, k - Vector2(0, q.y * h * 0.5), w[0], w[1])
	# Where to shoot: the ring that leads a ship, tied to the drone's brackets.
	LeadRing.draw(self, cam.unproject_position(e[2]), Rect2(p - Vector2(h, h), Vector2(h, h) * 2.0), Clarity.TARGET)
	var full: float = BayDrones.HP[d.kind]
	drone_said = "%s  %d %%" % ["GUARD DRONE" if d.kind == "guard" else "FIGHTING DRONE", ceili(100.0 * d.hp / full)]
	var wide := font.get_string_size(drone_said, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var box := Rect2(p + Vector2(-wide / 2.0 - 6.0, h + 8.0), Vector2(wide + 12.0, 24.0))
	for y in [h + 8.0, -h - 32.0, h + 40.0, -h - 64.0]:
		box.position.y = p.y + y
		if not Clarity.under_hud(box):
			break
	draw_rect(box, Color(0, 0, 0, 0.65))
	draw_string(font, box.position + Vector2(6, 14), drone_said, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SIGHT)
	draw_rect(Rect2(box.position + Vector2(6, 18), Vector2(wide, 3)), Color(1, 1, 1, 0.25))
	draw_rect(Rect2(box.position + Vector2(6, 18), Vector2(wide * clampf(d.hp / full, 0.0, 1.0), 3)), c)


## Which way the ship must turn so gun g faces dir (vision r3: the pilot is
## the one who can fix an out-of-arc or blocked shot, so say it as an order).
func _turn_word(ship: Node, g: int, dir: Vector3) -> String:
	var f: Vector3 = Gunnery.gun_dir(ship, g)
	var a: Vector3 = (ship.global_basis.inverse() * dir).normalized()
	var fh := Vector3(f.x, 0, f.z)
	var ah := Vector3(a.x, 0, a.z)
	if fh.length() > 0.2 and ah.length() > 0.2 and fh.angle_to(ah) > deg_to_rad(10.0):
		# +y cross = counter-clockwise from above = a left turn in Godot.
		return "TURN LEFT" if fh.cross(ah).y > 0.0 else "TURN RIGHT"
	return "NOSE UP" if a.y > f.y else "NOSE DOWN"


## Past the edge of the gun's reach: which way to aim, or what the pilot does. With
## no way to name (the cone lies behind you) still a whole sentence (vision, 29 Dec).
static func arc_words(aim: String, turn: String) -> String:
	if aim == "":
		return "NO ARC · aim elsewhere" + ("" if turn == "" else ", or the pilot " + turn)
	return "NO ARC: " + aim + ("" if turn == "" else "   or the pilot " + turn)


## The hull is in the way: one sentence, and only advice that helps (vision, 29 Dec).
static func blocked_words(order: String) -> String:
	return "BLOCKED BY OUR HULL" + ("" if order == "" else ": the pilot must " + order)


## What the pilot does so that gun g fires along dir past our own hull, the
## shortest way first: "nose down", "nose up", "turn left", "turn right", "" =
## none of them within MOST degrees.
const MOST := 60
static func clears(ship: Node, g: int, dir: Vector3) -> String:
	var b: Basis = ship.global_basis.orthonormalized()
	for deg in range(10, MOST + 1, 10):
		for way: Array in [["nose down", b.x, 1.0], ["nose up", b.x, -1.0], ["turn left", b.y, -1.0], ["turn right", b.y, 1.0]]:
			# The ship turns one way: seen from it the shot turns the other.
			if Gunnery.can_bear(ship, g, dir.rotated(way[1], deg_to_rad(deg) * way[2])) == "":
				return way[0]
	return ""


func _cross(p: Vector2, c: Color) -> void:
	var dark := Color(0, 0, 0, 0.6)
	for w in [[dark, 4.0], [c, 2.0]]:
		draw_arc(p, 9.0, 0.0, TAU, 24, w[0], w[1])
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			draw_line(p + d * 13.0, p + d * 22.0, w[0], w[1])
	draw_circle(p, 1.6, c)


func _x(p: Vector2, c: Color) -> void:
	for w in [[Color(0, 0, 0, 0.6), 4.5], [c, 2.5]]:
		draw_line(p + Vector2(-10, -10), p + Vector2(10, 10), w[0], w[1])
		draw_line(p + Vector2(-10, 10), p + Vector2(10, -10), w[0], w[1])


## The gunner's key row has one place (vision 23 Dec: it jumped around with the
## sight): under the weapon bar and all it says, as the pilot's. Over it, it lay
## on the first enemy (28 Dec).
static func keys_at(vs: Vector2, bar_y: float, under := 40.0) -> Vector2:
	return Vector2(vs.x / 2.0, bar_y + under + 27.0)


var keys_box := Rect2()   # guard: where the row stands
var _caps_box := Rect2()


## A key-cap row in the HUD's one voice ("[MOUSE] aim  [CLICK] fire"),
## centred on p's x with its baseline at p.y, on a dark backing.
func _caps(font: Font, p: Vector2, items: Array, c: Color) -> void:
	if Clarity.dialog_open():
		return
	var fs := 14
	var total := 0.0
	var parts := []
	for it in items:
		var kw: float = maxf(26.0, font.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x + 14.0)
		var lw: float = font.get_string_size(it[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		parts.append([kw, lw])
		total += kw + 6.0 + lw + 18.0
	total -= 18.0
	var x := p.x - total / 2.0
	var back := Rect2(x - 8.0, p.y - fs - 7.0, total + 16.0, fs + 16.0)
	_caps_box = to_global_rect(back)
	draw_rect(back, Color(0, 0, 0, 0.7))
	# A HUD block like every key row: world labels keep off it (QA r15: the
	# compass "W" was printed over "zoom").
	Clarity.add_block(to_global_rect(back))
	for k in items.size():
		var r := Rect2(x, p.y - fs - 3.0, parts[k][0], fs + 8.0)
		draw_rect(r, Color(0.05, 0.07, 0.12, 0.85))
		var on: float = items[k][2]
		draw_rect(r, Color(c, on), false, 1.5)
		Clarity.key_string(self, font, Vector2(x + (parts[k][0] - font.get_string_size(items[k][0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x) / 2.0, p.y), items[k][0], fs - 1, Color(c, on))
		draw_string(font, Vector2(x + parts[k][0] + 6.0, p.y), items[k][1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.9 * on))
		x += parts[k][0] + 6.0 + parts[k][1] + 18.0


func _label(font: Font, p: Vector2, text: String, c: Color, below := 40.0) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var at := p + Vector2(-w / 2.0, below)
	var lback := Rect2(at + Vector2(-6, -15), Vector2(w + 12, 21))
	draw_rect(lback, Color(0, 0, 0, 0.55))
	Clarity.add_block(to_global_rect(lback))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, c)


## The seat of a mining laser worked by hand (HandCut; vision, 28 Dec,
## specs/calm-seat-plan.md): what the piece you look at is, tiles that say TOO FAR
## as a gun's do, and HOLD FULL. No mark on any rock: only where you point.
const BY_HAND := "AIMED BY HAND: cuts faster"   # HandCut.STRENGTH (words: vision, 29 Dec)
var cuts := false        # the button is held on something to cut
const LOOK := 0.15       # s between two looks at the rock under the sight
var cut_now := {}        # guard: {"word": at the sight, "tile": on the tiles, "head": over them}
var _cut_at := -1.0
var _cut := []           # controller.click_cuts, or [] = nothing to cut there
var _cut_far := false    # an ore rock under the sight, out of reach

func _cut_seat(cam: Camera3D, ship: Node, seat: String) -> void:
	cut_now = {}
	keys_now = []
	keys_box = Rect2()
	if seat != "control":
		return
	var mine: Array = HandCut.lasers(ship)
	if mine.is_empty():
		return
	var econ: Node = arena.economy
	var dir: Vector3 = controller._aim_dir(ship)
	var now := Defs.game_time()
	if now - _cut_at >= LOOK or now < _cut_at:
		_cut_at = now
		_cut = controller.click_cuts(ship, seat)   # what the button does, never another answer
		_cut_far = controller.ore_too_far(ship, seat)
	var font := ThemeDB.fallback_font
	var full: bool = controller._pilot_hud._hold_full(ship)
	var on: bool = mine.any(func(i: int) -> bool: return ship.is_online(i))
	# The word at the sight.
	var p := cam.unproject_position(cam.global_position + dir * FAR)
	Clarity.gun_sight_at = p
	Clarity.add_mark(to_global_rect(Rect2(p - Vector2(24, 24), Vector2(48, 48))))
	_cross(p, SIGHT)
	var word := ""
	if not _cut.is_empty() and _cut[0] is String:   # ["wreck", id]
		word = "WRECK"
	elif _cut.size() == 2 and _cut[0] < econ.rock_info.size():
		var ore: PackedByteArray = econ.asteroids.model(_cut[0]).ore
		if _cut[1] < ore.size():
			# (A rock nobody has cut yet stands in one piece: there the word is the rock's.)
			word = str(EconDefs.ore_info(str(econ.rock_info[_cut[0]].material)).name).to_upper() if ore[_cut[1]] == 1 or not econ.asteroids._views.has(_cut[0]) else "no ore"
	if word != "":
		_label(font, p, word, SIGHT if word != "no ore" else Color(1, 1, 1, 0.75))
	# One tile a laser, where every other seat has its guns.
	var tile := "OFF" if not on else "" if full or not _cut.is_empty() or not _cut_far else "TOO FAR"
	var ready := on and not full and not _cut.is_empty() and word != "no ore"   # bare rock: nothing worth cutting (vision, 29 Dec)
	var w := minf(230.0, 460.0 / mine.size())
	# The name is smaller where the word beside it needs the room (three lasers: MINING LASERTOO FAR, 29 Dec).
	var tw := font.get_string_size(tile, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 10.0 if tile != "" else 0.0
	var fs := 13
	while fs > 9 and font.get_string_size("MINING LASER", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w - 18.0 - tw:
		fs -= 1
	var box := Rect2(size.x / 2.0 - w * mine.size() / 2.0, size.y - 118.0, w * mine.size(), 32.0)
	for k in mine.size():
		var r := Rect2(box.position.x + k * w, box.position.y, w - 2.0, box.size.y)
		draw_rect(r, Bar.READY if ready else Color(0.05, 0.07, 0.11, 0.92))
		draw_rect(r, Color(0, 0, 0, 0.8) if ready else Color(1, 1, 1, 0.45), false, 1.5)
		draw_string(font, r.position + Vector2(8, 21), "MINING LASER", HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 12.0, fs, Color(0.04, 0.05, 0.08) if ready else Color.WHITE)
		if tile != "":
			draw_string(font, Vector2(r.end.x - tw + 2.0, r.position.y + 20.0), tile, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
	Clarity.add_block(to_global_rect(box))
	# While it cuts: a hand is worth more than nobody's (crew's rule for every ship).
	cuts = on and not full and not _cut.is_empty() and controller.cut_held()
	var head := "HOLD FULL" if full else BY_HAND if cuts else ""
	if head != "":
		_label(font, Vector2(size.x / 2.0, box.position.y - 12.0), head, SIGHT, 0.0)
	# The key that cuts, only while there is something to cut.
	var row: Array = [KeyWords.GUN[0] + [1.0], KeyWords.GUN[2] + [1.0]]
	if on and not full and not _cut.is_empty():   # never offered where the click cuts nothing (vision, 29 Dec)
		row.insert(1, KeyWords.CUT + [1.0 if ready else 0.35])   # (dim over bare rock: the click still clears it away)
	keys_now = row
	_caps(font, Vector2(size.x / 2.0, box.end.y + 29.0), row, SIGHT)
	keys_box = _caps_box
	cut_now = {"word": word, "tile": tile, "head": head, "ready": ready, "crowded": font.get_string_size("MINING LASER", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w - 18.0 - tw}


## The gun's cone, drawn as a dashed ring of directions at the arc angle
## (squashed up and down like Gunnery.in_arc), far out so it sits on the sky.
func _draw_cone(cam: Camera3D, from: Vector3, face: Vector3, ship: Node, arc: float) -> void:
	var side: Vector3 = face.cross(ship.global_basis.y)
	if side.length() < 0.1:
		side = face.cross(ship.global_basis.x)
	side = side.normalized()
	var up := side.cross(face).normalized()
	var a := deg_to_rad(arc)
	var n := 72
	var prev = null
	var col := Color(SIGHT, 0.35)
	for k in n + 1:
		var t := TAU * float(k) / float(n)
		# Vertical reach is wider by 1/ARC_VERTICAL (in_arc squashes local y).
		var h := cos(t) * a
		var v := sin(t) * minf(a / Defs.ARC_VERTICAL, PI * 0.49) if absf(face.dot(ship.global_basis.y)) < 0.5 else sin(t) * a
		var d := (face * cos(h) * cos(v) + side * sin(h) * cos(v) + up * sin(v)).normalized()
		var w := from + d * 800.0
		if cam.is_position_behind(w):
			prev = null
			continue
		var q := cam.unproject_position(w)
		if prev != null and k % 2 == 0:
			draw_line(prev, q, col, 2.0)
		prev = q


func to_global_rect(r: Rect2) -> Rect2:
	return Rect2(get_global_transform() * r.position, r.size)
