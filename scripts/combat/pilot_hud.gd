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


var _volley_seen := -1

func _process(_delta: float) -> void:
	visible = controller.my().get("seat", "") == "helm" and not Clarity.map_open
	if visible:
		# The key rows fade once used: the clock runs only while you fly
		# (vision r11: focused HUD).
		for k in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E]:
			if Input.is_physical_key_pressed(k):
				Clarity.hint_t += _delta
				break
		if Clarity.hint_t > Clarity.HINT_SHOW:
			Clarity.mark_done("fly")
		if int(controller._volley) != _volley_seen:
			if _volley_seen >= 0:
				Clarity.mark_done("fire")
			_volley_seen = int(controller._volley)
		queue_redraw()
	else:
		_volley_seen = -1


## Camera and screen rectangle of the pilot's view.
func _view() -> Array:
	if controller._split_on():
		var sv = controller._split
		return [sv._cams[0], sv._rects[0], Vector2(sv._subs[0].size)]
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


func _draw() -> void:
	var me: Dictionary = controller.my()
	var ship = arena.ships.get(me.get("ship", 0))
	if ship == null:
		return
	var v := _view()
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
	var yellow := Color("f0e442")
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
				draw_line(corner, corner - Vector2(c.x * 10, 0), yellow, 3.0)
				draw_line(corner, corner - Vector2(0, c.y * 10), yellow, 3.0)
		var dist: float = ship.global_position.distance_to(t.global_position)
		var face: Vector3 = controller.pilot_face()
		_text(Vector2(tx, rect.position.y + 120), "LOCKED ON  %s" % t.display_name(), 22, yellow)
		_text(Vector2(tx, rect.position.y + 148), "Showing it your %s    range %d m (holding %d)" % [controller.face_name(face), roundi(dist), roundi(ship.hold_range if ship.hold_range > 0.0 else dist)], 18, white)
		var pose_at := Vector2(rect.position.x + rect.size.x - 70, rect.position.y + 300)
		if not controller._split_on():
			pose_at = Vector2(mid.x + 330, mid.y + 60)
		_draw_pose(pose_at, face)
		if Defs.PREFERRED_SPOT:
			_draw_spot(ship, v)
		_text(Vector2(tx, rect.position.y + 172), "Holding this distance. A/D Q/E fly around it, W/S closer / farther", 15, Color(1, 1, 1, 0.8))
		_text(Vector2(tx, rect.position.y + 192), "mouse turns your ship   %s roll   R nose to it   right click: let go" % controller._strafe_keys(), 15, Color(1, 1, 1, 0.8))
	else:
		# Where you steer: a dot (the split view's nose ring is the one reticle).
		draw_circle(mid, 3.0, Color(white, 0.8))
		# Centre the hint in the free space right of the sensor globe.
		var hx: float = mid.x
		if controller._split_on() and controller._globe.visible:
			hx = maxf(mid.x, (controller._globe.position.x + controller._globe.size.x + rect.end.x) / 2.0)
		if not controller._split_on():
			return  # chase view: the HUD lines already list these keys
		_text(Vector2(hx, rect.position.y + 120), "FREE FLIGHT   right click: LOCK ON to the enemy nearest your aim", 18, Color(1, 1, 1, 0.85))
		_text(Vector2(hx, rect.position.y + 144), "mouse steers   A/D turn   W/S speed   Q/E up / down   %s sideways" % controller._strafe_keys(), 15, Color(1, 1, 1, 0.75))


## A little top-down and side picture of your ship's pose toward the target
## (target above), so the crew can see which side faces it.
func _draw_pose(c: Vector2, face: Vector3) -> void:
	var b := Basis.from_euler(face)
	draw_circle(c, 46.0, Color(0, 0, 0, 0.45))
	draw_line(c, c + Vector2(0, -44), Color("f0e442"), 2.0)
	_text(c + Vector2(0, -50), "target", 12, Color("f0e442"))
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


## SIMPLE view (and chase): the camera sits behind your nose, so draw where
## you steer (a small cross where the mouse aim points) and where the nose
## points now (a ring); one line of keys at the bottom, nothing else. The
## target itself is marked by the split view (bracket, line, edge arrow).
func _draw_simple(ship: Node, v: Array, rect: Rect2, white: Color) -> void:
	var cx := rect.position.x + rect.size.x * 0.5
	var y := rect.end.y - 30.0
	if controller.pilot_locked():
		if Defs.PREFERRED_SPOT:
			_draw_spot(ship, v)
		# Locked on: the ship holds the current distance until you fly.
		var hr: float = ship.hold_range if ship.hold_range > 0.0 else 0.0
		_keycaps(cx, y - 34.0, [["H", "SIDE  " + controller.stance_face_name()], ["", "HOLDING %d m" % roundi(hr)]], Color("f0e442"))
		_keycaps(cx, y, [["A D  Q E", "fly around it"], ["W S", "closer / farther"], ["R", "nose"], ["RMB", "let go"]], Color(1, 1, 1, 0.8 * Clarity.hint_alpha("fly")))
	else:
		# ONE reticle (G 2026-12-09): the nose ring, drawn by the split view, is
		# where the guns fire. Where the mouse steers is only a dot with a thin
		# line pulling the ring toward it.
		var ap = _project(v, ship.global_position + controller.pilot_heading() * 400.0)
		var np0 = _project(v, ship.global_position - ship.global_basis.z * 400.0)
		if ap != null:
			draw_circle(ap, 3.0, Color(white, 0.8))
			if np0 != null and ap.distance_to(np0) > 24.0:
				var d: Vector2 = (ap - np0).normalized()
				draw_line(np0 + d * 18.0, ap - d * 5.0, Color(white, 0.35), 1.5)
		if controller.acro:
			_keycaps(cx, y - 34.0, [["U", "FREE ROLL on: back to level flight"], [controller._strafe_keys(), "roll"]], Color("f0e442"))
		_keycaps(cx, y, [["MOUSE", "steer"], ["W S", "speed"], ["A D", "turn"], ["Q E", "up / down"], ["RMB", "lock on"]], Color(1, 1, 1, 0.8 * Clarity.hint_alpha("fly")))


## Preferred spot around the target: a small pin where you will hold, and
## while N is held the ring and arc of the spot sphere, the enemy's nose and
## the spot in words.
func _draw_spot(ship: Node, v: Array) -> void:
	var t = arena.ships.get(ship.target_id)
	var sp: Vector3 = controller.spot
	if t == null or sp.z <= 0.0:
		return
	var yel := Color("f0e442")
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
					_poly(ring, Color(yel, 0.45))
				ring = PackedVector2Array()
			else:
				ring.append(p)
			var q = _project(v, CombatShip.spot_point(t, Vector3(sp.x, -1.4 + 2.8 * k / 48.0, sp.z)))
			if q != null:
				arc.append(q)
		_poly(ring, Color(yel, 0.45))
		_poly(arc, Color(yel, 0.25))
		# Its nose: where "ahead of it" is.
		var tp = _project(v, t.global_position)
		var fp = _project(v, CombatShip.spot_point(t, Vector3(0.0, 0.0, sp.z)))
		if tp != null and fp != null:
			draw_line(tp, fp, Color(1, 1, 1, 0.35), 1.5)
			_text(fp + Vector2(0, -8), "ITS NOSE", 12, Color(1, 1, 1, 0.7))
		if tp != null and pin != null:
			draw_line(tp, pin, Color(yel, 0.8), 2.0)
	if pin != null:
		# A pin, not a ring: the pilot has exactly one circle (the nose).
		var s := 9.0 if edit else 6.0
		var tri := PackedVector2Array([pin + Vector2(-s, -s * 1.6), pin + Vector2(s, -s * 1.6), pin])
		draw_colored_polygon(tri, Color.BLACK)
		tri = PackedVector2Array([pin + Vector2(-s + 2.0, -s * 1.6 + 1.5), pin + Vector2(s - 2.0, -s * 1.6 + 1.5), pin + Vector2(0, -2.0)])
		draw_colored_polygon(tri, Color(yel, 1.0 if edit else 0.75))
		if edit:
			_text(pin + Vector2(0, -s * 1.6 - 8.0), controller.spot_name(), 16, yel)


func _poly(pts: PackedVector2Array, col: Color) -> void:
	if pts.size() > 1:
		draw_polyline(pts, Color(0, 0, 0, col.a * 0.8), 4.0)
		draw_polyline(pts, col, 2.0)


## A row of key caps with labels, centred on cx: [key, label] pairs.
func _keycaps(cx: float, y: float, items: Array, col: Color) -> void:
	var fa := clampf(col.a / 0.8, 0.0, 1.0) if col.a < 0.8 else 1.0
	if fa <= 0.01:
		return   # learned: the hint row has faded out (F1 brings it back)
	var fs := 14
	var parts := []
	var total := 0.0
	for it in items:
		var kw: float = 0.0 if it[0] == "" else maxf(26.0, _font.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x + 14.0)
		var lw: float = _font.get_string_size(it[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		parts.append([kw, lw])
		total += kw + 6.0 + lw + 22.0
	var x := cx - total / 2.0
	for k in items.size():
		var kw: float = parts[k][0]
		var r := Rect2(x, y - 17.0, kw, 24.0)
		if kw > 0.0:   # an empty key = a plain status word, no cap
			draw_rect(r, Color(0.05, 0.07, 0.12, 0.85 * fa))
			draw_rect(r, Color(col, 0.9 * fa), false, 1.5)
			draw_line(r.position + Vector2(2, r.size.y + 1), r.end + Vector2(-2, 1), Color(col, 0.5 * fa), 2.0)
		draw_string(_font, Vector2(x + (kw - _font.get_string_size(items[k][0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x) / 2.0, y), items[k][0],
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1, col)
		if fa >= 0.99:
			_text(Vector2(x + kw + 6.0, y), items[k][1], fs, Color(1, 1, 1, 0.85), false)
		else:
			draw_string(_font, Vector2(x + kw + 6.0, y), items[k][1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.85 * fa))
		x += kw + 6.0 + parts[k][1] + 22.0
