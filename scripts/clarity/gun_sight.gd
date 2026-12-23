extends Control
## Gun view sight (G 2026-12-10: "an aiming mode where you see from the pov of
## the gun and can just aim freely and then shoot"). Drawn only in the view
## over the gun: the mouse turns the gun, a click fires.
##  - a crosshair where the shots will fly (projected from the gun, not the
##    screen centre, so the eye above the barrel does not lie),
##  - the edge of the gun's cone as a faint dashed ring: inside it the gun
##    can turn, outside it cannot,
##  - when the aim leaves the cone, the crosshair becomes an X with
##    OUT OF ARC and an arrow back toward the cone; when our own hull is in
##    the way, BLOCKED (shape + word, never colour alone).

const SIGHT := Color("fffbe8")   # your own shots' colour (clarity rule)
const BAD := Color("f0e442")
const FAR := 600.0               # crosshair distance with no target

var arena: Node
var controller: Node
## Seconds in this seat with the view on: the "mouse aims, click fires" line
## shows for the first few (G's ninth point: the one obvious next action).
var _seat_t := 0.0
var _seat := ""
var _shots_seen := 0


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
	var guns: Array[int] = []
	for i in ship.types.size():
		if ship.seat_of[i] == seat and not ship.ghost[i] and Defs.MODULES.get(ship.types[i], {}).has("weapon"):
			guns.append(i)
	if guns.is_empty():
		return
	var dir: Vector3 = controller._aim_dir(ship)
	var from: Vector3 = controller._turret_pos(ship, seat)
	var font := ThemeDB.fallback_font
	var reach := FAR
	var tgt = arena.ships.get(ship.target_id)
	if tgt and tgt.alive:
		reach = clampf(from.distance_to(tgt.global_position), 40.0, 2000.0)
	elif _seat_t < 12.0 or Clarity.informed:
		# No lock: nothing stops you shooting, but a lock gives the lead ring.
		# Said for the first seconds in the seat, then only on Tab.
		var hint := "T: lock the nearest enemy (shows where to lead)"
		var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var hp: Vector2 = Vector2(size.x / 2.0 - hw / 2.0, size.y * 0.16)
		if not Clarity.under_hud(Rect2(hp + Vector2(-6, -14), Vector2(hw + 12, 20))):
			draw_rect(Rect2(hp + Vector2(-6, -14), Vector2(hw + 12, 20)), Color(0, 0, 0, 0.5))
			draw_string(font, hp, hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(SIGHT, 0.85))

	# Cone edge of the first working gun (a seat's guns share a facing).
	var g: int = guns[0]
	for i in guns:
		if ship.hp[i] > 0.0:
			g = i
			break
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
		var b := Gunnery.can_bear(ship, i, dir)
		if b == "":
			ok += 1
		elif b in ["blocked", "slow"]:
			why = b
	Clarity.gun_bears = ok > 0
	Clarity.gun_bears_frame = Engine.get_process_frames()
	_drone(cam, font, ship, from, dir, Clarity.speed(Defs.WEAPONS[Defs.MODULES[ship.types[g]].weapon]))
	var aim_w := from + dir * reach
	if cam.is_position_behind(aim_w):
		return
	var p := cam.unproject_position(aim_w)
	Clarity.gun_sight_at = p
	if alive == 0:
		_x(p, BAD)
		_label(font, p, "GUNS BROKEN", BAD)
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
		var turn := _turn_word(ship, g, dir).to_lower().replace("turn ", "turns ").replace("nose ", "noses ")
		if why == "slow":
			_label(font, p, "TOO SLOW TO FOLLOW A SHIP THIS SMALL", BAD)
			return
		_label(font, p, ("OUT OF ARC" if why == "arc" else "BLOCKED BY OUR HULL") + ((": " + aim_word) if aim_word != "" else "") + "   or the pilot " + turn, BAD)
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
		if ok < alive:
			_label(font, p, "%d OF %d GUNS BEAR" % [ok, alive], SIGHT)
		elif _seat_t < 20.0 or int(controller._volley) == _shots_seen or Clarity.informed:
			# Until you have fired once (or 10 s): what to do here.
			# Never on the target, its bracket or the declared tile (QA r10):
			# the row takes the first free place under or over the sight.
			var at := p + Vector2(0, 110.0)
			for off: Vector2 in [Vector2(0, 110), Vector2(0, -96), Vector2(0, 170), Vector2(0, -156), Vector2(-260, 40), Vector2(260, 40), Vector2(350, 40), Vector2(-350, 40), Vector2(430, 40), Vector2(-430, 40), Vector2(0, -230), Vector2(0, 230), Vector2(350, 150), Vector2(-350, -130), Vector2(350, -130)]:
				var rr := Rect2(p + off + Vector2(-170.0, -24.0), Vector2(340.0, 36.0))
				if not Clarity.under_marks(rr) and not Clarity.under_hud(rr) and get_viewport_rect().grow(-8.0).encloses(rr):
					at = p + off
					break
			_caps(font, at, [["MOUSE", "aim"], ["CLICK", "fire"], ["HOLD RMB", "zoom"]], SIGHT)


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
		var l := cam.unproject_position(e[2])
		if l.distance_to(p) > 7.0:
			draw_line(p, l + (p - l).normalized() * 6.0, w[0], w[1] - 1.0)
			draw_arc(l, 6.0, 0.0, TAU, 20, w[0], w[1])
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
	draw_rect(back, Color(0, 0, 0, 0.55))
	# A HUD block like every key row: world labels keep off it (QA r15: the
	# compass "W" was printed over "zoom").
	Clarity.add_block(to_global_rect(back))
	for k in items.size():
		var r := Rect2(x, p.y - fs - 3.0, parts[k][0], fs + 8.0)
		draw_rect(r, Color(0.05, 0.07, 0.12, 0.85))
		draw_rect(r, c, false, 1.5)
		draw_string(font, Vector2(x + (parts[k][0] - font.get_string_size(items[k][0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x) / 2.0, p.y), items[k][0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1, c)
		draw_string(font, Vector2(x + parts[k][0] + 6.0, p.y), items[k][1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.9))
		x += parts[k][0] + 6.0 + parts[k][1] + 18.0


func _label(font: Font, p: Vector2, text: String, c: Color, below := 40.0) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var at := p + Vector2(-w / 2.0, below)
	var lback := Rect2(at + Vector2(-6, -15), Vector2(w + 12, 21))
	draw_rect(lback, Color(0, 0, 0, 0.55))
	Clarity.add_block(to_global_rect(lback))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, c)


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
