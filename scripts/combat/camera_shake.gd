class_name CameraShake
extends Node
## THE one gate for camera shake (G v0.15: the shake at the tutorial's start
## "cannot be allowed ever in the game"). Every shake in the game goes
## through request(); nothing else may move a camera that the player did not
## move.
##
## Rules (knobs, provisional):
## - Single events only: a heavy volley landing on your ship, one of your
##   parts breaking, a ship blowing up near you, a blast wave, a starquake.
##   Ongoing damage (fire, low air, heat, meteors grinding) never shakes:
##   those go through set_module_hp, which has no route here.
## - Low ceiling (CEILING), a pause between shakes (GAP), at most MAX_IN_WINDOW
##   shakes per WINDOW seconds.
## - It carries information: the view is pushed once AWAY from where the hit
##   came from and settles (a thump with a direction), never random jitter.
## - CameraShake.enabled is the player's setting (Settings page). Default on.
##
## The node half: two of these sit in the arena. A late node adds the offset
## after every camera has moved, an early node takes it off again next frame,
## so camera code never sees it.

static var enabled := true
const CEILING := 0.45      # strongest allowed (0..1 of the old trauma scale)
const GAP := 1.6           # s between two shakes
const WINDOW := 10.0       # s
const MAX_IN_WINDOW := 3
const LIFE := 0.45         # s one thump lasts
const METRES := 0.5        # offset at full strength, metres-ish at the camera

static var _times: PackedFloat64Array = []
static var _amount := 0.0
static var _dir := Vector3.ZERO
static var _src := Vector3.ZERO
static var _reach := 50.0
static var _age := 99.0
## Every accepted shake, for the guard test: [time, why, amount].
static var log: Array = []
## Requests turned away, by reason (test/debug).
static var refused := {}


## Test clock (seconds); real time when < 0.
static var test_clock := -1.0

static func now_s() -> float:
	return test_clock if test_clock >= 0.0 else Time.get_ticks_msec() / 1000.0


## Forget all history (test).
static func reset() -> void:
	_times = []
	log = []
	refused = {}
	_age = 99.0


## Ask for one shake at world pos. `why` names the event ("hit", "broke",
## "death", "blast", "quake"). Returns true when it goes through.
static func request(pos: Vector3, amount: float, radius := 10.0, why := "event") -> bool:
	if not enabled or amount <= 0.0:
		refused[why] = int(refused.get(why, 0)) + 1
		return false
	var t := now_s()
	if not _times.is_empty() and t - _times[_times.size() - 1] < GAP:
		refused[why] = int(refused.get(why, 0)) + 1
		return false
	var recent := 0
	for x in _times:
		if t - x < WINDOW:
			recent += 1
	if recent >= MAX_IN_WINDOW:
		refused[why] = int(refused.get(why, 0)) + 1
		return false
	_times.append(t)
	if _times.size() > 16:
		_times = _times.slice(_times.size() - 16)
	_amount = minf(amount, CEILING)
	_src = pos
	_reach = maxf(radius * 4.0, 20.0)
	_dir = Vector3.ZERO   # set from the camera on the first frame
	_age = 0.0
	log.append([t, why, _amount])
	if log.size() > 64:
		log.pop_front()
	return true


## Offset for a camera at cam_pos this frame (world space).
static func offset(cam_pos: Vector3, delta: float) -> Vector3:
	if not enabled or _age >= LIFE:
		return Vector3.ZERO
	_age += delta
	if _dir == Vector3.ZERO:
		var d := cam_pos - _src
		_dir = d.normalized() if d.length() > 0.01 else Vector3.UP
	var fall := clampf(1.0 - cam_pos.distance_to(_src) / (_reach * 3.0), 0.0, 1.0)
	var x := clampf(_age / LIFE, 0.0, 1.0)
	# One push away from the source and a softer swing back, then still.
	var wave := sin(x * TAU) * (1.0 - x) * (1.0 - x)
	return _dir * wave * _amount * fall * METRES


## Shaking right now (test).
static func active() -> bool:
	return enabled and _age < LIFE


var late := true
var partner: Node
var _cam: Camera3D
var _off := Vector3.ZERO


func _process(delta: float) -> void:
	if late:
		_cam = get_viewport().get_camera_3d()
		if _cam == null:
			_off = Vector3.ZERO
			return
		_off = offset(_cam.global_position, delta)
		_cam.global_position += _off
	elif partner and partner._cam and is_instance_valid(partner._cam):
		partner._cam.global_position -= partner._off
		partner._off = Vector3.ZERO
