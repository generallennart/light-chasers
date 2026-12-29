class_name OverView
extends RefCounted
## The control room's view of a fight from outside (vision, 29 Dec: a control room
## that looked along the nose had the enemy it should mark behind its own burning
## ship). As in the pilot's lock view both are in the picture: the enemy at the
## cross, your own ship right of it and below. The view goes along with the target,
## or with the nearest enemy while nobody is marked; the mouse turns it on from
## there, and past LET_GO it is yours until the target changes.
## In peace your own ship stands under the cross and the view turns with it.

const BACK := 4.7         # radii of the ship the eye stands off
const UNDER := 0.23       # rad the ship stands below the cross (atan 1.1 / 4.7)
const SIDE := 0.36        # rad right of it in a fight: clear of the ship bar at the left
const LET_GO := deg_to_rad(38.0)
const BY_HAND := 0.2       # rad
const FAR := 3000.0       # m
const NEARER := 0.6       # another enemy must be this much nearer to be looked at instead
const TURN := 3.0         # 1/s the view closes up to where it should look

var foe_id := 0
var free := false         # turned away by hand
var side := 0.0           # 0 in peace, 1 in a fight
var _marked := 0
var _off := Vector2.ZERO  # yaw and pitch by hand, from the enemy
var _look := Basis.IDENTITY
var _frame := -9


## Where the ship stands from the eye, in the picture's own axes.
static func place(k: float) -> Vector3:
	return Basis.from_euler(Vector3(-UNDER, -SIDE * k, 0.0)) * Vector3.FORWARD


## The way to look so that `foe` (from the ship) is at the cross while the ship keeps
## its place `d` metres from the eye. Close by, the eye comes in as far as it must.
static func aim_at(foe: Vector3, v: Vector3, d: float, up: Vector3, guess: Basis) -> Array:
	var off := v.angle_to(Vector3.FORWARD)
	d = minf(d, 0.8 * foe.length() / maxf(sin(off), 0.01))
	var b := guess
	for _k in 12:
		var to: Vector3 = foe + b * v * d
		if to.length() < 1.0 or absf(to.normalized().dot(up)) > 0.995:
			break
		b = Basis.looking_at(to, up)
	return [b, d]


static func pick(arena: Node, ship: Node, now_id: int) -> int:
	var t: Node = arena.ships.get(ship.target_id)
	if t != null and _seen(ship, t):
		return t.ship_id
	var best := 0
	var least := FAR
	for s: Node in arena.ships.values():
		if s.team == ship.team or not _seen(ship, s) or Hulk.is_wreck(s):
			continue
		var m: float = s.global_position.distance_to(ship.global_position) * (NEARER if s.ship_id == now_id else 1.0)
		if m < least:
			least = m
			best = s.ship_id
	return best


static func _seen(ship: Node, s: Node) -> bool:
	return s.alive and s.visible and Clarity.here(s) and Clarity.in_sight(ship, s)


## This frame's eye. `turned`: yaw and pitch the mouse has asked for since the last one;
## `dir`: where the seat looks now.
func step(arena: Node, ship: Node, own: Transform3D, dir: Vector3, turned: Vector2, zoom: float, fight: bool, delta: float) -> Transform3D:
	var fresh := Engine.get_process_frames() - _frame > 2
	_frame = Engine.get_process_frames()
	var up: Vector3 = own.basis.y
	if fresh:
		foe_id = 0
		free = false
		side = 0.0
		_off = Vector2.ZERO
		turned = Vector2.ZERO
	var was := foe_id
	foe_id = pick(arena, ship, foe_id) if fight else 0
	var anew: bool = ship.target_id != _marked or foe_id != was   # a new mark, or another enemy: to it
	var by_hand: bool = ship.target_id != _marked and ship.target_id == foe_id and was != 0
	if anew:
		_marked = ship.target_id
		free = false
		_off = Vector2.ZERO
	side = 1.0 if fresh and foe_id != 0 else move_toward(side, 1.0 if foe_id != 0 else 0.0, delta)
	var v := place(smoothstep(0.0, 1.0, side))
	var d: float = ship.radius * sqrt(BACK * BACK + 1.21) * maxf(zoom, 1.0)
	if foe_id == 0 or free:
		if absf(dir.dot(up)) < 0.99:
			_look = Basis.looking_at(dir, up)
		return Transform3D(_look, own.origin - _look * v * d)
	_off += turned
	if _off.length() > LET_GO:
		free = true
	var got := aim_at(Smooth.pos(arena.ships[foe_id]) - own.origin, v, d, up, _look if not fresh else Basis.looking_at(dir, up) if absf(dir.dot(up)) < 0.99 else own.basis)
	if by_hand and not fresh:   # who marks under the cross keeps the cross there
		var e: Vector3 = ((got[0] as Basis).inverse() * _look).get_euler()
		if Vector2(e.y, e.x).length() < BY_HAND:
			_off = Vector2(e.y, e.x)
	var want: Basis = got[0] * Basis.from_euler(Vector3(_off.y, _off.x, 0.0))
	_look = want if fresh else Basis(_look.get_rotation_quaternion().slerp(want.get_rotation_quaternion(), 1.0 - exp(-TURN * delta)) if turned == Vector2.ZERO else _look.get_rotation_quaternion().slerp(want.get_rotation_quaternion(), 1.0 - exp(-14.0 * delta)))
	return Transform3D(_look, own.origin - _look * v * maxf(float(got[1]), ship.radius * 2.2))
