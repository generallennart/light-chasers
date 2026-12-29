extends RefCounted
## What you see in a control room that runs no gun (vision, 29 Dec: along the nose
## the enemy to mark stood behind your own burning ship for 40 s). Your own ship and
## the enemy side by side, by the rule of the pilot's lock view: the locked one, with
## nobody locked the nearest. Farther off than that view goes, your ship stands low in
## the picture and the enemy free above it. With no enemy in sight the mouse turns the
## view, as before. The mouse moves the cross; pushed against the edge it turns the
## view on, and that goes back by itself.

const PilotHud := preload("res://scripts/combat/pilot_hud.gd")
const NEARER := 0.8       # with nobody locked another enemy must be this much nearer to be taken
const DWELL := 4.0        # s, and no sooner than this
const GONE := 3.0         # s the view stays where an enemy died or was last seen
const TURN := 45.0        # deg/s on the way to a new view
const CARRY := 120.0      # deg/s the view goes round with an enemy who flies round you, without lagging
const EDGE := 26.0        # px from the edge the cross stops
const BACK_AFTER := 2.5   # s after the last move of the mouse a turned view goes back
const LENS := 50.0        # deg, far view and with nobody there
const LENS_IN := 28.0     # right button held
const FLOOR := 0.62       # share of the half picture under the middle your ship may reach down to
## Where the plates come (INCOMING, NOBODY FLIES), covered ground like your own ship
## (vision, 29 Dec: he stood under one when this seat mattered most). In half
## pictures from the middle, up and to the left.
const PLATES_LOW := 0.11     # their lower edge, with a gap: he stands below it ...
const PLATES_LEFT := 0.51     # ... or, side by side, left of them
const PLATES_WIDE := 0.36    # ... but no higher than under INCOMING, which can grow as wide
const BAR_RIGHT := 0.955     # and right of the ship bar
const CORNERS := 1.03        # his corners stand so much wider than he is
const GAP := 0.05         # tan of the air between your ship and the enemy over it

var ctl: Node
var foe_id := 0           # who is in the picture, 0 = nobody
var first := 0            # who comes first when nobody is locked (the dead: the one that hurts us)
var pair := false         # side by side (else he stands over your ship)
var cross := Vector2.ZERO # px from the middle of the picture
var off := Vector2.ZERO   # ... from the enemy: it goes along with him until your hand moves it
var turned := Vector2.ZERO   # rad the view is turned on by the edge: yaw, pitch

var _ship_id := 0
var _frame := -10
var _foe_at := Vector3.ZERO
var _foe_r := 10.0
var _on := Vector3.ZERO   # what the cross goes along with: the marked part, else his middle
var _part := -1
var _new_part := false
var _foe_t := 0.0         # s with this enemy
var _pair_t := 0.0
var _gone := 0.0
var _still := 0.0
var _rot := Quaternion.IDENTITY
var _want_rot := Quaternion.IDENTITY
var _at := Vector3.ZERO   # your ship in the picture (controller._on_screen)
var _fov := LENS
var _in := 0.0            # 0..1 right button
var _free := false        # nobody there, and the view has arrived: it follows the hand at once


func _init(controller: Node) -> void:
	ctl = controller


## Running now (this frame or the last)?
func on() -> bool:
	return Engine.get_process_frames() - _frame <= 2


## The mouse. False: nobody is there, it turns the view.
func push(rel: Vector2) -> bool:
	if not on() or foe_id == 0:
		return false
	_still = 0.0
	var most: Vector2 = ctl.get_viewport().get_visible_rect().size * 0.5 - Vector2(EDGE, EDGE)
	var was := cross
	var to := cross + rel
	cross = to.clamp(-most, most)
	off += cross - was
	turned -= (to - cross) * ctl.AIM_SENS
	turned = Vector2(clampf(turned.x, -PI, PI), clampf(turned.y, -1.2, 1.2))
	return true


## Whom the view holds: the locked one, or the nearest, or null.
func _choose(ship: Node) -> Node:
	var t = ctl.arena.ships.get(ship.target_id)
	if t != null and _seen(ship, t):
		return t
	var hurts = ctl.arena.ships.get(first)
	if hurts != null and _seen(ship, hurts):
		return hurts
	var best: Node = null
	var least := INF
	for s: Node in ctl.arena.ships.values():
		if Sides.is_trader(s) or not _seen(ship, s):
			continue
		var d: float = s.global_position.distance_to(ship.global_position)
		if d < least:
			least = d
			best = s
	var now = ctl.arena.ships.get(foe_id)
	if best != null and best != now and now != null and _seen(ship, now) and not Sides.is_trader(now) \
			and (_foe_t < DWELL or least > now.global_position.distance_to(ship.global_position) * NEARER):
		return now
	return best


## Is there anybody for this view, or did it lose them only just now?
func has_foe(ship: Node) -> bool:
	return _choose(ship) != null or on() and foe_id != 0


func _seen(ship: Node, s: Node) -> bool:
	return s.alive and s.team != ship.team and s.visible and Clarity.here(s) and Clarity.in_sight(ship, s)


## Moves the camera; every drawn frame.
func place(cam: Camera3D, ship: Node, delta: float) -> void:
	var fresh: bool = not on() or _ship_id != ship.ship_id
	_frame = Engine.get_process_frames()
	_ship_id = ship.ship_id
	if fresh:
		foe_id = 0
		cross = Vector2.ZERO
		turned = Vector2.ZERO
		_in = 0.0
	var foe := _choose(ship)
	var new_foe := false
	var was_pair := pair
	_foe_t += delta
	_pair_t = maxf(0.0, _pair_t - delta)
	_still += delta
	if foe != null:
		new_foe = foe.ship_id != foe_id
		foe_id = foe.ship_id
		_foe_at = Smooth.pos(foe)
		_foe_r = Saws.frame(foe)
		var part: int = ship.target_module if ship.target_id == foe_id and ship.target_module >= 0 and ship.target_module < foe.types.size() and not foe.part_gone(ship.target_module) else -1
		_new_part = part != _part
		_part = part
		_on = _foe_at if part < 0 else Smooth.xf(foe) * foe.cell_pos(part)
		_gone = 0.0
		if new_foe:
			_foe_t = 0.0
			_pair_t = 0.0
	elif foe_id != 0:
		_gone += delta
		if _gone > GONE:
			_let_go(ship)
	var own := Smooth.pos(ship)
	var want: Transform3D
	var lens := LENS
	if foe_id == 0:
		want = _over(ship, ctl._aim_dir(ship), Smooth.xf(ship).basis.y)
	else:
		var v: Dictionary = ctl._pair_view(ship, _foe_at, _foe_r, null)
		if _pair_t <= 0.0 and foe != null:
			var fits: bool = ctl._pair_fits(ship, foe, v.own, pair and not new_foe)
			if fits != pair or new_foe:
				pair = fits
				_pair_t = DWELL
		if pair:
			var c := _beside_plates(v.xf, v.fov)
			want = c[0]
			lens = c[1]
		else:
			want = _under(ship)
	var rot := want.basis.get_rotation_quaternion()
	var at: Vector3 = ctl._on_screen(want, lens, own)
	if fresh:
		_rot = rot
		_at = at
		_fov = lens
		_free = foe_id == 0
	elif _free and foe_id == 0:
		_rot = rot
		_at = at
	else:
		_free = false
		var round_me := _want_rot.angle_to(rot)
		if not new_foe and pair == was_pair and foe_id != 0 and round_me > 0.00001:
			_rot = (Quaternion.IDENTITY.slerp(rot * _want_rot.inverse(), minf(1.0, deg_to_rad(CARRY) * delta / round_me)) * _rot).normalized()
		var left := _rot.angle_to(rot)
		var k := 1.0 - exp(-5.0 * delta)
		var most := deg_to_rad(TURN) * delta
		if left > 0.0001:
			_rot = _rot.slerp(rot, minf(left * k, most) / left).normalized()
		_at = _at.lerp(at, k)
		_fov = lerpf(_fov, lens, k)
		if foe_id == 0 and left < 0.02 and _at.distance_to(at) < 0.02:
			_free = true
	_want_rot = rot
	var xf: Transform3D = ctl._place_cam(Basis(_rot), _at, _fov, own)
	if foe_id == 0:
		cross = cross.lerp(Vector2.ZERO, 1.0 - exp(-6.0 * delta))
		off = Vector2.ZERO
		turned = Vector2.ZERO
	else:
		if new_foe:
			turned = Vector2.ZERO
			off = Vector2.ZERO
		elif _new_part:   # marked: from now on along with that part
			off = Vector2.ZERO
		elif _still > BACK_AFTER:
			turned = turned.lerp(Vector2.ZERO, 1.0 - exp(-3.0 * delta))
			if turned.length() < 0.002:
				turned = Vector2.ZERO
			var his: float = _foe_r / maxf(-(xf.affine_inverse() * _foe_at).z, 1.0) / tan(deg_to_rad(_fov) * 0.5) * ctl.get_viewport().get_visible_rect().size.y * 0.5
			if off.length() > his * 1.2:   # it was meant for something else: back to him
				off = off.lerp(Vector2.ZERO, 1.0 - exp(-3.0 * delta))
		if turned == Vector2.ZERO:
			cross = _px(xf, _fov, _on, off)
		else:
			off = cross - _px(xf, _fov, _on, Vector2.ZERO)
	xf.basis = Basis(Vector3.UP, turned.x) * xf.basis * Basis(Vector3.RIGHT, turned.y)
	# The right button comes in on what the cross is on.
	_in = move_toward(_in, 1.0 if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) else 0.0, delta * 5.0)
	var fov := lerpf(_fov, minf(_fov, LENS_IN) * (0.6 if pair and foe_id != 0 else 1.0), smoothstep(0.0, 1.0, _in))
	if _in > 0.0 and cross != Vector2.ZERO:
		xf.basis = xf.basis * Basis(Quaternion(_ray(fov), _ray(_fov)))
	cam.global_transform = xf.orthonormalized()
	cam.fov = fov
	ctl._fov = fov


## Nobody there any more: the mouse turns the view again, from where it stands.
func _let_go(ship: Node) -> void:
	foe_id = 0
	pair = false
	var d: Vector3 = (ship.global_basis.inverse() * (Basis(_rot) * Vector3.FORWARD)).normalized()
	ctl._aim_yaw = atan2(-d.x, -d.z)
	ctl._aim_pitch = clampf(asin(clampf(d.y, -1.0, 1.0)), -1.3, 1.3)


## Your whole ship from outside, the way `dir` looks.
func _over(ship: Node, dir: Vector3, up: Vector3) -> Transform3D:
	var look := Basis.looking_at(dir, up if absf(dir.dot(up)) < 0.99 else Smooth.xf(ship).basis.z)
	var r: float = ship.radius * maxf(ctl._zoom, 1.0)
	return Transform3D(look, Smooth.xf(ship).origin - dir * r * ctl.OVER_BACK + look.y * r * ctl.OVER_UP)


## The pair view with him between the ship bar and the plates, from a wider lens
## when he is too large for that gap.
func _beside_plates(xf: Transform3D, fov: float) -> Array:
	var q := xf.basis.inverse() * (_foe_at - xf.origin)
	var z := maxf(-q.z, 1.0)
	var tn := tan(deg_to_rad(fov) * 0.5)
	var room := BAR_RIGHT - PLATES_LEFT
	var wide := _foe_r * CORNERS
	tn *= clampf(wide * 2.0 / z / tn / room, 1.0, 1.7)
	var x := q.x / z / tn
	var half := wide / z / tn
	var to := minf(x, -PLATES_LEFT - half)
	to = maxf(to, minf(x, -BAR_RIGHT + half))
	xf.basis = xf.basis * Basis(Vector3.UP, atan(to * tn) - atan(x * tn))
	var top := q.y / z / tn + half
	if top > PLATES_WIDE:
		xf.basis = xf.basis * Basis(Vector3.RIGHT, atan(top * tn) - atan(PLATES_WIDE * tn))
	return [xf, rad_to_deg(atan(tn)) * 2.0]


## The same toward the enemy, and high enough that he stands free over your ship
## however it is turned, under the place of the plates. Where both do not fit, from
## farther back.
func _under(ship: Node) -> Transform3D:
	var own := Smooth.pos(ship)
	var to := _foe_at - own
	var d := maxf(to.length(), 1.0)
	var xf := _over(ship, to / d, Vector3.UP)
	var near := (own - xf.origin).dot(to / d)
	var up0 := (xf.origin - own).dot(xf.basis.y)
	var box := PilotHud.ship_box(ship)
	var sxf := Smooth.xf(ship)
	var corners := []
	for k in 8:
		var c: Vector3 = xf.basis.inverse() * (sxf * box.get_endpoint(k) - own)
		corners.append(Vector2(c.y, -c.z))   # over the middle, away from the eye
	var tn := tan(deg_to_rad(LENS) * 0.5)
	var back := near
	var high := up0
	var tilt := 0.0
	for step in 12:
		back = near * pow(1.07, step)
		high = up0 * back / near
		var far := back + d
		for c: Vector2 in corners:
			var by := 1.0 / maxf(back + c.y, 1.0) - 1.0 / far
			if by > 0.0:
				high = maxf(high, (c.x / maxf(back + c.y, 1.0) + _foe_r / far + GAP) / by)
		high = minf(high, back * 1.2)
		var low := 0.0
		for c: Vector2 in corners:
			low = maxf(low, atan((high - c.x) / maxf(back + c.y, 1.0)))
		var top := atan((_foe_r - high) / far)
		# Down no farther than the plates allow, nor up than the rows do.
		var down := low - atan(FLOOR * tn)
		var most := atan(PLATES_LOW * tn) - top
		tilt = maxf(0.0, down)
		if down <= most:
			tilt = clampf(0.0, down, most)
			break
	xf.origin = own - to / d * back + xf.basis.y * high
	xf.basis = xf.basis * Basis(Vector3.RIGHT, -tilt)
	return xf


func _ray(fov: float) -> Vector3:
	var h: float = ctl.get_viewport().get_visible_rect().size.y * 0.5
	var tn := tan(deg_to_rad(fov) * 0.5) / h
	return Vector3(cross.x * tn, -cross.y * tn, -1.0).normalized()


## Where a point stands in that view, px from the middle, never past the edge.
func _px(xf: Transform3D, fov: float, p: Vector3, by: Vector2) -> Vector2:
	var q: Vector3 = ctl._on_screen(xf, fov, p)
	var half: Vector2 = ctl.get_viewport().get_visible_rect().size * 0.5
	return (Vector2(q.x, -q.y) * half.y + by).clamp(-half + Vector2(EDGE, EDGE), half - Vector2(EDGE, EDGE))
