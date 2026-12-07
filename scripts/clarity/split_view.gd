extends Control
## DUEL SPLIT view, FTL style but in real 3D: the left half of the screen
## shows your ship, the right half shows your target. Both cameras look from
## the same side at the same scale, with the line between the ships running
## left to right, so your shots leave the left half and land in the right
## half, and enemy shots fly the other way. Both halves are live cameras on
## the real world: what you see is what you play.
##
## Gunners get a free cursor: point at a tile of the enemy ship and click to
## fire the volley at it (with lead), right click to declare it for the whole
## crew. Pilots keep mouse steering (Tab frees the cursor).

const TILT := 0.42          # radians the cameras look down onto the plane
const FOV := 32.0
const FIT := 1.35           # ship radius * FIT fills half the half-width
const LANE_W := 420.0

var arena: Node
var controller: Node

var mine: Node = null
var target: Node = null
var hover_ship: Node = null
var hover_tile := -1
## World point under the cursor that gunners aim at (with lead), or null.
var aim_point = null

var _halves: Array[SubViewportContainer] = []
var _subs: Array[SubViewport] = []
var _cams: Array[Camera3D] = []
var _basis := Basis.IDENTITY
var _fly_xform := Transform3D.IDENTITY


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 2:
		var holder := SubViewportContainer.new()
		holder.stretch = true
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.show_behind_parent = true  # the overlay (_draw) goes on top
		add_child(holder)
		var sub := SubViewport.new()
		sub.world_3d = get_viewport().world_3d
		sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		sub.msaa_3d = Viewport.MSAA_2X
		holder.add_child(sub)
		var cam := Camera3D.new()
		cam.fov = FOV
		cam.far = 6000
		sub.add_child(cam)
		cam.current = true
		_halves.append(holder)
		_subs.append(sub)
		_cams.append(cam)
	_layout()
	get_viewport().size_changed.connect(_layout)


func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	var half := floorf(vs.x / 2.0) - 2.0
	_halves[0].position = Vector2.ZERO
	_halves[0].size = Vector2(half, vs.y)
	_halves[1].position = Vector2(vs.x - half, 0)
	_halves[1].size = Vector2(half, vs.y)


func half_rect(i: int) -> Rect2:
	return Rect2(_halves[i].position, _halves[i].size)


func _process(delta: float) -> void:
	# Only while seated: walking inside, the main camera is in the interior.
	visible = Clarity.split() and controller.my().get("seat", "") != ""
	for s in _subs:
		s.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	if not visible:
		return
	var me: Dictionary = controller.my()
	mine = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	target = shown_target()
	_place_cameras(delta, me.get("seat", ""))
	_update_hover(me)
	queue_redraw()


## The locked ship, or else the nearest enemy (so the right half is never empty).
func shown_target() -> Node:
	if mine == null:
		return null
	var t = arena.ships.get(mine.target_id)
	if t and t.alive:
		return t
	var best: Node = null
	var best_d := INF
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team != mine.team:
			var d: float = s.global_position.distance_squared_to(mine.global_position)
			if d < best_d:
				best_d = d
				best = s
	return best


func _place_cameras(delta: float, seat: String) -> void:
	if mine == null:
		# Dead: both halves watch the middle of the arena.
		var t := Time.get_ticks_msec() / 6000.0
		for c in _cams:
			c.global_position = Vector3(cos(t) * 260, 90, sin(t) * 260)
			c.look_at(Vector3.ZERO, Vector3.UP)
		return
	var line: Vector3 = -mine.global_basis.z
	if target:
		line = (target.global_position - mine.global_position).normalized()
	# Screen X runs along the line of fire; the cameras look down onto the
	# system plane from the side.
	var up := Vector3.UP
	if absf(line.dot(up)) > 0.95:
		up = mine.global_basis.y
	var y := (up - line * line.dot(up)).normalized()
	var want := Basis(line, y, line.cross(y)).rotated(line, -TILT).orthonormalized()
	var k := clampf(1.0 - exp(-delta * 5.0), 0.0, 1.0)
	_basis = Basis(_basis.get_rotation_quaternion().slerp(want.get_rotation_quaternion(), k)).orthonormalized()
	var r: float = mine.radius
	if target:
		r = maxf(r, target.radius)
	var aspect := _halves[0].size.x / maxf(_halves[0].size.y, 1.0)
	var dist := r * FIT / (tan(deg_to_rad(FOV) / 2.0) * aspect)
	dist *= controller._zoom
	_cams[0].global_transform = Transform3D(_basis, mine.global_position + _basis.z * dist)
	if Clarity.view == Clarity.View.SPLIT and seat == "helm":
		# Behind and above, tipped down a little, so the ship sits just
		# below the middle of the half and clear of the panels.
		var chase: Transform3D = mine.global_transform.translated_local(Vector3(0, mine.radius * 0.6, mine.radius * 2.8) * controller._zoom)
		chase.basis = chase.basis * Basis(Vector3.RIGHT, -0.14)
		_fly_xform = _fly_xform.interpolate_with(chase, clampf(delta * 12.0, 0.0, 1.0))
		_cams[0].global_transform = _fly_xform
		_cams[0].fov = 70.0
	else:
		_cams[0].fov = FOV
	var tpos: Vector3 = target.global_position if target else mine.global_position + line * 150.0
	_cams[1].global_transform = Transform3D(_basis, tpos + _basis.z * dist)


# --- Cursor aiming --------------------------------------------------------------

func cursor_aims(seat: String) -> bool:
	return visible and seat != "" and seat != "helm" and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED


func _update_hover(me: Dictionary) -> void:
	hover_ship = null
	hover_tile = -1
	aim_point = null
	var seat: String = me.get("seat", "")
	if not cursor_aims(seat) or mine == null:
		return
	var mp := get_viewport().get_mouse_position()
	for i in 2:
		var hr := half_rect(i)
		if not hr.has_point(mp):
			continue
		var cam := _cams[i]
		var local := (mp - hr.position) * (Vector2(_subs[i].size) / hr.size)
		var o := cam.project_ray_origin(local)
		var d := cam.project_ray_normal(local)
		var ship: Node = target if i == 1 else null
		if ship == null:
			# Left half: any enemy ship near your own (they can come close).
			for id in arena.ships:
				var s = arena.ships[id]
				if s.alive and s.team != mine.team and s.global_position.distance_to(mine.global_position) < 80.0:
					ship = s
		var hit := []
		if ship:
			hit = ray_tile(ship, o, d)
		var point: Vector3
		if not hit.is_empty():
			hover_ship = ship
			hover_tile = hit[0]
			point = ship.global_transform * Vector3(ship.cells[hit[0]])
		else:
			# Aim at the plane through the shown ship, facing the camera.
			var center: Vector3 = (target.global_position if (i == 1 and target) else mine.global_position)
			var p = Plane(cam.global_basis.z, center).intersects_ray(o, d)
			point = p if p != null else o + d * 200.0
		var speed: float = controller._markers._seat_speed(mine, seat)
		var lead := Vector3.ZERO
		if hover_ship and speed > 0.0:
			lead = (hover_ship.velocity - mine.velocity) * (mine.global_position.distance_to(point) / speed)
		aim_point = point + lead
		return


## [module index, distance] of the first alive tile a ray meets, or [].
static func ray_tile(ship: Node, origin: Vector3, dir: Vector3) -> Array:
	var inv: Transform3D = ship.global_transform.affine_inverse()
	var o := inv * origin
	var d := (inv.basis * dir).normalized()
	var best := -1
	var best_t := INF
	for i in ship.cells.size():
		if ship.hp[i] <= 0.0:
			continue
		var c := Vector3(ship.cells[i])
		var t := _ray_box(o, d, c - Vector3.ONE * 0.5, c + Vector3.ONE * 0.5)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = i
	return [] if best < 0 else [best, best_t]


static func _ray_box(o: Vector3, d: Vector3, lo: Vector3, hi: Vector3) -> float:
	var tmin := -INF
	var tmax := INF
	for a in 3:
		if absf(d[a]) < 1e-6:
			if o[a] < lo[a] or o[a] > hi[a]:
				return -1.0
			continue
		var t1 := (lo[a] - o[a]) / d[a]
		var t2 := (hi[a] - o[a]) / d[a]
		tmin = maxf(tmin, minf(t1, t2))
		tmax = minf(tmax, maxf(t1, t2))
	if tmax < maxf(tmin, 0.0):
		return -1.0
	return maxf(tmin, 0.0)


# --- Overlay ----------------------------------------------------------------------

func _project(i: int, world: Vector3) -> Variant:
	var cam := _cams[i]
	if cam.is_position_behind(world):
		return null
	var hr := half_rect(i)
	return hr.position + cam.unproject_position(world) * (hr.size / Vector2(_subs[i].size))


func _draw() -> void:
	if not visible:
		return
	var font := ThemeDB.fallback_font
	var vs := size
	# Divider.
	draw_rect(Rect2(vs.x / 2.0 - 2.0, 0, 4.0, vs.y), Color(0.0, 0.0, 0.0))
	draw_line(Vector2(vs.x / 2.0, 0), Vector2(vs.x / 2.0, vs.y), Color(1, 1, 1, 0.15), 1.0)
	if mine == null:
		return
	_ship_parts(0, mine, font)
	_facing(0, mine)
	if target:
		_ship_parts(1, target, font)
		_facing(1, target)
	_shooters(font)
	_headers(font)
	_lane(font)
	_radar(font)
	# Hovered tile and the declared tile, drawn on the right half.
	if hover_ship and hover_tile >= 0:
		var hi := 1 if hover_ship == target else 0
		var p = _project(hi, hover_ship.global_transform * Vector3(hover_ship.cells[hover_tile]))
		if p != null:
			var r := _tile_px(hi, hover_ship) * 0.6 + 4.0
			draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), Color(1, 1, 1), false, 2.0)
			var frac: float = hover_ship.hp[hover_tile] / hover_ship.max_hp[hover_tile]
			_label(font, p + Vector2(r + 6, -r), "%s  %d%%" % [hover_ship.types[hover_tile].to_upper(), roundi(frac * 100)], Color.WHITE, 18)
			_label(font, p + Vector2(r + 6, -r + 20), "click: fire   right click: declare for crew", Color(1, 1, 1, 0.7), 13)
	# Pilot: where the nose guns point, at the target's distance, in both halves.
	if controller.my().get("seat", "") == "helm":
		var reach: float = mine.global_position.distance_to(target.global_position) if target else 150.0
		var nose: Vector3 = mine.global_position - mine.global_basis.z * reach
		for i in 2:
			var np = _project(i, nose)
			if np != null and half_rect(i).has_point(np):
				draw_arc(np, 10.0, 0, TAU, 20, Color(0.4, 1.0, 0.5, 0.9), 2.0)
				draw_line(np + Vector2(-16, 0), np + Vector2(-6, 0), Color(0.4, 1.0, 0.5, 0.9), 2.0)
				draw_line(np + Vector2(16, 0), np + Vector2(6, 0), Color(0.4, 1.0, 0.5, 0.9), 2.0)
	if aim_point != null:
		var ai := 0 if half_rect(0).has_point(get_viewport().get_mouse_position()) else 1
		var ap = _project(ai, aim_point)
		if ap != null:
			draw_arc(ap, 7.0, 0, TAU, 16, Color(1.0, 0.85, 0.1), 2.0)


func _tile_px(i: int, ship: Node) -> float:
	var a = _project(i, ship.global_position)
	var b = _project(i, ship.global_position + _cams[i].global_basis.x)
	if a == null or b == null:
		return 10.0
	return (b - a).length()


## Broken parts get a red X and damaged parts a ring, seen through the hull,
## so every lost thruster or gun is obvious on the real ship.
func _ship_parts(i: int, ship: Node, font: Font) -> void:
	var px := _tile_px(i, ship)
	var k := clampf(px * 0.32, 4.0, 14.0)
	for m in ship.cells.size():
		var frac: float = ship.hp[m] / ship.max_hp[m]
		var critical: bool = ship.types[m] == "reactor" or ship.types[m] == "helm"
		if frac >= 0.6 and not critical:
			continue
		var p = _project(i, ship.global_transform * Vector3(ship.cells[m]))
		if p != null and critical and frac > 0.0:
			# Heart and brain: lose either and the ship is finished.
			var cc := Color(1.0, 0.85, 0.2) if ship.types[m] == "reactor" else Color(0.5, 0.95, 1.0)
			var d := k + 3.0
			draw_polyline(PackedVector2Array([p + Vector2(0, -d), p + Vector2(d, 0), p + Vector2(0, d), p + Vector2(-d, 0), p + Vector2(0, -d)]), cc, 2.0)
			_label(font, p + Vector2(-d, -d - 4), "%s %d%%" % [ship.types[m].to_upper(), roundi(frac * 100)], cc, 12)
			if frac >= 0.6:
				continue
		if p == null:
			continue
		if frac <= 0.0:
			var c := Color(1.0, 0.15, 0.1)
			draw_line(p + Vector2(-k, -k), p + Vector2(k, k), Color.BLACK, 6.0)
			draw_line(p + Vector2(-k, k), p + Vector2(k, -k), Color.BLACK, 6.0)
			draw_line(p + Vector2(-k, -k), p + Vector2(k, k), c, 3.0)
			draw_line(p + Vector2(-k, k), p + Vector2(k, -k), c, 3.0)
			if ship.types[m] != "hull" and ship.types[m] != "armor":
				_label(font, p + Vector2(k + 3, 5), ship.types[m].to_upper(), c, 13)
		else:
			draw_arc(p, k * 0.8, 0, TAU, 14, Color(1.0, 0.75, 0.1) if frac >= 0.3 else Color(1.0, 0.35, 0.1), 2.5)


## Which way each ship points: an arrow from its middle past its nose, so
## you can see which face it shows (shields and armour will be directional).
func _facing(i: int, ship: Node) -> void:
	var c = _project(i, ship.global_position)
	var n = _project(i, ship.global_position - ship.global_basis.z * (ship.radius + 2.5))
	if c == null or n == null:
		return
	var col := Color("38d0ff") if ship.team == mine.team else Color("ff4a1c")
	var d: Vector2 = n - c
	if d.length() < 4.0:
		# Pointing straight at or away from the camera: a ring instead.
		draw_arc(c, 10.0, 0, TAU, 16, Color(col, 0.8), 2.0)
		return
	var tip: Vector2 = n
	var dir := d.normalized()
	draw_line(c + dir * d.length() * 0.55, tip, Color(col, 0.9), 3.0)
	draw_colored_polygon(PackedVector2Array([tip + dir * 10.0, tip + dir.orthogonal() * 7.0, tip - dir.orthogonal() * 7.0]), col)


## Enemy ships (other than the target) with shots on the way to you: named in
## red under the target header, and ringed on the radar.
func _shooters(font: Font) -> void:
	var names := []
	for id in controller._fx.shooters:
		var s = arena.ships.get(id)
		if s and s != target:
			names.append(s.display_name())
	if names.is_empty():
		return
	var hr := half_rect(1)
	_label(font, Vector2(hr.position.x + 18.0, 196.0), "ALSO FIRING AT YOU: " + ", ".join(names), Color(1.0, 0.3, 0.2), 18)


func _headers(font: Font) -> void:
	var friend := Color("38d0ff")
	var enemy := Color("ff4a1c")
	for i in 2:
		var ship: Node = mine if i == 0 else target
		var hr := half_rect(i)
		var x := hr.position.x + 18.0
		if ship == null:
			_label(font, Vector2(x, hr.size.y * 0.5), "No enemy in sight", Color(1, 1, 1, 0.6), 22)
			continue
		var col := friend if ship.team == mine.team else enemy
		var title: String = ("YOUR SHIP  " if i == 0 else ("TARGET  " if mine.target_id == ship.ship_id else "NEAREST ENEMY (T to lock)  ")) + ship.display_name()
		var y := 34.0 if i == 1 else hr.size.y - 96.0
		if i == 0:
			y = 34.0
			x = hr.position.x + hr.size.x - 18.0 - font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		_label(font, Vector2(x, y), title, col, 24)
		var line2 := "Hull %d%%   %s" % [roundi(ship.health_fraction() * 100), ship.parts_summary()]
		if i == 1:
			line2 = "%d m   " % roundi(mine.global_position.distance_to(ship.global_position)) + line2
		var lx := x if i == 1 else hr.position.x + hr.size.x - 18.0 - font.get_string_size(line2, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		_label(font, Vector2(lx, y + 24), line2, Color(0.9, 0.9, 0.95), 15)
		# Shield bar.
		if ship.shield_max > 0.0:
			var w := 260.0
			var bx := x if i == 1 else hr.position.x + hr.size.x - 18.0 - w
			draw_rect(Rect2(bx, y + 34, w, 8), Color(0.15, 0.15, 0.25))
			draw_rect(Rect2(bx, y + 34, w * clampf(ship.shield_hp / ship.shield_max, 0.0, 1.0), 8), Color(0.6, 0.5, 1.0))
			_label(font, Vector2(bx + w + 8, y + 43), "SHIELD" if ship.shield_hp > 1.0 else "SHIELD DOWN", Color(0.7, 0.6, 1.0), 13)


## Top centre: a strip from your ship to the target with every shot in flight
## between them, so you see volleys travel and know when they arrive.
func _lane(font: Font) -> void:
	if target == null:
		return
	var vs := size
	var a := Vector2(vs.x / 2.0 - LANE_W / 2.0, 122.0)
	var b := Vector2(vs.x / 2.0 + LANE_W / 2.0, 122.0)
	draw_rect(Rect2(a - Vector2(14, 16), Vector2(LANE_W + 28, 32)), Color(0, 0, 0, 0.7))
	draw_line(a, b, Color(1, 1, 1, 0.25), 2.0)
	draw_circle(a, 6.0, Color("38d0ff"))
	draw_circle(b, 6.0, Color("ff4a1c"))
	var from: Vector3 = mine.global_position
	var to: Vector3 = target.global_position
	var dist := from.distance_to(to)
	var line := (to - from) / maxf(dist, 0.01)
	_label(font, Vector2(vs.x / 2.0 - 22.0, a.y - 20.0), "%d m" % roundi(dist), Color(1, 1, 1, 0.8), 14)
	for id in arena._proj_nodes:
		var m: MeshInstance3D = arena._proj_nodes[id]
		var rel: Vector3 = m.position - from
		var t := rel.dot(line) / maxf(dist, 0.01)
		if t < -0.05 or t > 1.05 or (rel - line * rel.dot(line)).length() > 60.0:
			continue
		var col: Color = m.material_override.albedo_color
		var vel: Vector3 = m.get_meta("vel")
		var dy := -6.0 if vel.dot(line) > 0.0 else 6.0
		draw_circle(a.lerp(b, clampf(t, 0.0, 1.0)) + Vector2(0, dy), 3.5, col)


## Top-left: a small top-down radar of everything within 400 m, seen from
## above the system plane, so you know who else is around while the halves
## show the duel. Stems show height above or below you.
func _radar(font: Font) -> void:
	const R := 88.0
	const RANGE := 400.0
	var c := Vector2(24 + R, 96 + R)
	draw_circle(c, R + 4.0, Color(0, 0, 0, 0.65))
	draw_arc(c, R, 0, TAU, 48, Color(1, 1, 1, 0.25), 1.5)
	draw_arc(c, R * 0.5, 0, TAU, 48, Color(1, 1, 1, 0.12), 1.0)
	_label(font, c + Vector2(-R, R + 18), "RADAR 400 m", Color(1, 1, 1, 0.5), 12)
	# Up on the radar = the way your ship points, flattened onto the plane.
	var fwd: Vector3 = -mine.global_basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive:
			continue
		var rel: Vector3 = s.global_position - mine.global_position
		var p := Vector2(rel.dot(right), -rel.dot(fwd)) / RANGE * R
		if p.length() > R:
			p = p.normalized() * R
		var col := Color("38d0ff") if s.team == mine.team else Color("ff4a1c")
		var h := clampf(rel.y / RANGE * R, -R * 0.4, R * 0.4)
		var at := c + p
		if absf(h) > 2.0:
			draw_line(at, at - Vector2(0, h), Color(col, 0.6), 1.5)
		var top := at - Vector2(0, h)
		var sz: float = 4.0 + s.radius * 0.6
		if s == mine:
			draw_colored_polygon(PackedVector2Array([top + Vector2(0, -sz), top + Vector2(sz * 0.7, sz * 0.7), top + Vector2(-sz * 0.7, sz * 0.7)]), Color.WHITE)
		elif s.team == mine.team:
			draw_circle(top, sz * 0.7, col)
		else:
			draw_colored_polygon(PackedVector2Array([top + Vector2(0, -sz), top + Vector2(sz, 0), top + Vector2(0, sz), top + Vector2(-sz, 0)]), col)
		if s == target:
			draw_arc(top, sz + 4.0, 0, TAU, 16, Color(1.0, 0.85, 0.1), 2.0)
		if controller._fx.shooters.has(s.ship_id):
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 90.0)
			draw_arc(top, sz + 8.0, 0, TAU, 16, Color(1.0, 0.2, 0.1, 0.4 + 0.6 * pulse), 2.5)


func _label(font: Font, pos: Vector2, text: String, col: Color, fs: int) -> void:
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0, 0, 0, 0.85))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
