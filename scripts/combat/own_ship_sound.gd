class_name OwnShipSound
extends Node
## The ship you are aboard, in quiet flight (vision 2026-12-23): a drive that
## follows how hard the ship really pushes, darker and steady while cruising,
## and a faint hum while its reactor runs. Never for other ships. Everything
## steps back FIGHT_DUCK as soon as a fight sound plays.
##
## The push is read from the ship's own motion, like its engine flames: what it
## speeds up by plus what space drag takes (Defs.DAMPING), so holding top speed
## still pushes and letting go does not. It works the same on every client.

## Knobs (dB at your ear, before the file's own level).
## Rest about -40 LUFS at a seat, cruise and on foot about -36 (vision, 29 Dec): the volume
## that suits a fight must not leave quiet flight empty. No louder: it is no music.
const HUM_SEAT := -27.0      # at a seat; -80 turns the hum off
const ROOM := -7.0           # hum and cruise, while a sound that carries a count is heard (Sfx.COUNTS)
const HUM_FOOT := -22.0      # on foot: the same hum, fuller
const DRIVE := -20.0         # full push
const CRUISE := -20.0        # steady, only the dark burner
# Its pitch tells the pace: a cruise that dust or a cloud holds back sinks (vision, 29 Dec).
const PACE_FULL := 0.9       # as fast as this cruise has been
const PACE_SLOW := 0.76      # a third of that and less: three semitones, slower but not failing
const PACE_GLIDE := 0.1      # a second
const FOOT := -6.0           # the drive heard from the rooms
const FIGHT_DUCK := -12.0
const FIGHT_MS := 2000
const RISE := 5.0            # per second
const FALL := 2.6            # coasting: gone within 1.5 s
const STEP := 0.1            # s: how often the motion is read

var arena: Node
var push := 0.0              # 0 .. 1, smoothed (dev tools read it)
var _p := {}                 # sound -> player
var _ship_id := 0
var _pos := Vector3.ZERO
var _vel := Vector3.ZERO
var _fwd := Vector3.FORWARD
var _since := 0.0
var _seen := 0               # motion samples of this ship so far
var _want := 0.0
var _top := 1.0              # hardest push seen on this ship, m/s2
var _duck := 0.0
var _hum := -80.0
var _room := 0.0
var _cruise_top := 1.0       # m/s, the fastest of this cruise
var pace := PACE_FULL        # (dev tools read it)
var _t := 0.0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)


func _process(delta: float) -> void:
	var s = arena.ships.get(arena._aboard())
	if s == null or not is_instance_valid(s) or not s.alive:   # a wreck has its hot reactor's hum instead
		_ship_id = 0
		s = null
	elif s.ship_id != _ship_id:
		_ship_id = s.ship_id
		_seen = 0
		_want = 0.0
		_top = 1.0
	if s != null:
		_read_motion(s, delta)
	push = move_toward(push, _want if s != null else 0.0, delta * (RISE if _want > push and s != null else FALL) * maxf(absf(_want - push), 0.25))
	var fight := Time.get_ticks_msec() - Sfx.fight_ms < FIGHT_MS
	_duck = move_toward(_duck, FIGHT_DUCK if fight else 0.0, delta * (120.0 if fight else 6.0))
	var foot: bool = int(arena.crew.get(multiplayer.get_unique_id(), {}).get("walk", 0)) != 0 or arena.has_meta("snd_foot")   # the meta: dev clips
	var cruising: bool = s != null and s.cruise_state == 2
	var side := _duck + (FOOT if foot else 0.0)
	_room = move_toward(_room, ROOM if Sfx.counting() else 0.0, delta * (30.0 if Sfx.counting() else 6.0))
	var low := CRUISE + _room if cruising else DRIVE + linear_to_db(maxf(push, 0.0001))
	if not cruising:
		_cruise_top = 1.0
		pace = PACE_FULL
	else:
		var v := _vel.length()
		if v < 5.0 * _cruise_top + 2000.0:   # not a leap through a hole
			_cruise_top = maxf(_cruise_top, v)
		pace = move_toward(pace, lerpf(PACE_SLOW, PACE_FULL, clampf(inverse_lerp(1.0 / 3.0, 1.0, v / _cruise_top), 0.0, 1.0)), delta * PACE_GLIDE)
	_play("flight_low_loop", low + side if s != null else -80.0, pace if cruising else lerpf(0.85, 1.05, push), delta)
	_play("flight_high_loop", DRIVE + linear_to_db(maxf(push * push, 0.0001)) + side if s != null and not cruising else -80.0, lerpf(0.9, 1.1, push), delta)
	# The hum drifts a little, so it never sits as one flat tone; it dies with the reactor.
	_t += delta
	var on: bool = s != null and s.has_power()
	_hum = move_toward(_hum, (HUM_FOOT if foot else HUM_SEAT) if on else -80.0, delta * (30.0 if on else 45.0))
	_play("ship_hum_loop", _hum + _room + _duck + 1.5 * sin(_t * 0.9) + sin(_t * 0.37), 1.0 + 0.012 * sin(_t * 0.23), delta)


## How hard the ship pushes, 0 to 1 of the hardest it has pushed so far.
func _read_motion(s: Node, delta: float) -> void:
	_since += delta
	if _since < STEP:
		return
	var vel: Vector3 = (s.global_position - _pos) / _since
	var fwd: Vector3 = -s.global_basis.z
	var acc := (vel - _vel) / _since + vel * Defs.DAMPING
	var turn := fwd.angle_to(_fwd) / _since
	_pos = s.global_position
	_vel = vel
	_fwd = fwd
	_since = 0.0
	_seen += 1
	# The first samples, a jump or the end of a cruise are no push.
	if _seen < 4 or s.cruise_state != 0 or acc.length() > 200.0:
		_want = 0.0
		if acc.length() > 200.0:
			_seen = 1
		return
	if acc.length() > _top:
		_top = lerpf(_top, acc.length(), 0.15)   # only a lasting push counts, not one jolt
	_want = clampf(maxf(acc.length() / _top - 0.05, 0.35 * minf(turn / 0.4, 1.0)), 0.0, 1.0)


func _play(snd: String, db: float, pitch: float, _delta: float) -> void:
	var p = _p.get(snd)
	if db < -60.0:
		if p != null:
			p.queue_free()
			_p.erase(snd)
		return
	if p == null:
		p = AudioStreamPlayer.new()
		p.stream = Sfx.stream(snd)
		p.bus = Sfx.cat_bus("hum", Sfx.BUS_IN)   # a slider of its own
		p.volume_db = -60.0
		add_child(p)
		_p[snd] = p
		p.play(randf() * p.stream.get_length())
	p.volume_db = db
	p.pitch_scale = pitch
