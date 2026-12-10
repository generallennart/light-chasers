class_name WreckChunk
extends Node3D
## A piece that broke off a ship (Cosmoteer): it keeps the parts' own look,
## drifts away from the ship it left, slows to a stop and tumbles. Every peer
## runs the same maths from the same start, so nothing needs syncing. A
## chunk cut off a ship is salvage (an economy wreck) until it is mined out;
## a single destroyed part's shard is a short-lived flying piece.

var vel := Vector3.ZERO
var spin := Vector3.ZERO      # axis * rad/s
var drag := 0.35              # 1/s: how fast it settles
var life := -1.0              # seconds; < 0 = stays until removed
var fade_time := 1.5
var _t := 0.0
var _p0 := Vector3.ZERO
var _b0 := Basis.IDENTITY


## Where a chunk starting at p0 with velocity v comes to rest.
static func rest_point(p0: Vector3, v: Vector3, k := 0.35) -> Vector3:
	return p0 + v / k


## Where a chunk that started at p0 with velocity v is after t seconds.
static func drift_pos(p0: Vector3, v: Vector3, t: float, k := 0.35) -> Vector3:
	return p0 + v * (1.0 - exp(-k * t)) / k


func start() -> void:
	_p0 = global_position
	_b0 = global_basis


func _process(delta: float) -> void:
	_t += delta
	var e := exp(-drag * _t)
	global_position = drift_pos(_p0, vel, _t, drag)
	var ang := spin.length() * (1.0 - e) / drag
	if spin.length_squared() > 0.0:
		global_basis = Basis(spin.normalized(), ang) * _b0
	if life >= 0.0:
		var left := life - _t
		if left <= 0.0:
			queue_free()
		elif left < fade_time:
			scale = Vector3.ONE * maxf(0.05, left / fade_time)
