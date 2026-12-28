class_name DangerSound
extends Node
## What a system is about to do to the ship you are aboard (vision 24 Dec,
## specs/sound-big-dangers-plan.md). Client only. SpaceSound plays the place, under
## every fight; these are dangers, heard through one, at the seat and on foot alike:
##   - a pulsar's beam that will hit you: ticks from COUNT s before, then the sweep
##   - into a magnetar's field: a breaker thrown, a fan running down; out of it: back in
##   - the cepheid's light, when the soot hides you: a flash charging, then its pop
##   - a wreck that will blow with your hull in its reach: ticks, until you are out
##   - your shield eaten by a place that hurts nobody: sparks, as long as there is some
## Each of them has its words on the plate; none is told by sound alone.

const EVERY := 0.1
const COUNT := 5.0         # s before the beam
const SWEEP_LEAD := 0.55   # s: the sweep's loudest moment lands on the beam
const ECHO_LEAD := 10.0    # s before the light
const AGAIN := 10.0        # s until the same edge sounds again: on it, a ship crosses back and forth
const DRAIN_ENTRY := 1.5   # s at full level, then it steps back ...
const DRAIN_LOW := [-14.0, -5.0]   # ... to this: shield nearly gone, shield full (dB)

static var beam_on := false   # the beam is on its way to you: SpaceSound's far ticks and sweep are silent

var galaxy: Node
var _t := 0.0
var _ship := -1
var _tick := 0.0
var _wreck_tick := 0.0
var _swept := -100.0
var _dead := false
var _edge := {}            # cue -> when it last sounded
var _light := INF          # s until the light, a look ago
var _drain: AudioStreamPlayer = null
var _drain_t := 0.0


func _init(g: Node = null) -> void:
	galaxy = g
	name = "DangerSound"


func _exit_tree() -> void:
	beam_on = false


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0 or galaxy == null or not galaxy.get("built") or not Sfx.enabled:
		return
	var dt := EVERY - _t
	_t = EVERY
	var arena: Node = galaxy.arena
	var ship = arena.ships.get(arena._aboard())
	if ship == null or not ship.alive or ship.stowed or galaxy.phenomena == null:
		_quiet()
		return
	var s: Dictionary = galaxy.system(galaxy.ship_system(ship))
	if s.is_empty():
		_quiet()
		return
	var fresh: bool = ship.ship_id != _ship   # just come aboard: what already is makes no sound
	_ship = ship.ship_id
	var local: Vector3 = ship.global_position - s.offset
	_beam(s, ship, local, dt)
	_field(ship, fresh)
	_echo(arena, s, ship, local, fresh)
	_shield(s, ship, local, dt)
	_wreck(ship, arena, dt)


## A wreck about to blow with your hull in its reach: ticks, faster and faster,
## until you are out of it.
func _wreck(ship: Node, arena: Node, dt: float) -> void:
	WreckWarn.update(arena, ship)
	if not WreckWarn.active:
		_wreck_tick = 0.0
		return
	_wreck_tick -= dt
	if _wreck_tick <= 0.0:
		var far := WreckWarn.secs / WreckWarn.AHEAD
		_wreck_tick = lerpf(0.2, 1.0, far)
		Sfx.danger("beam_tick", lerpf(0.0, -3.0, far))


func _quiet() -> void:
	_ship = -1
	beam_on = false
	_light = INF
	_shield_off()


func _beam(s: Dictionary, ship: Node, local: Vector3, dt: float) -> void:
	beam_on = false
	if str(s.type) != "pulsar" or (float(ship.shield_hp) <= 0.0 and int(ship.cruise_state) != 2):
		return   # nothing it could take
	var now: float = galaxy.phenomena.clock()
	beam_on = now >= _swept and now - _swept < 5.0   # it is passing over: one sweep, not two
	var h := SweepWarn.next_hit(s, local, ship.velocity, ship.radius, now, COUNT)
	if h.is_empty():
		return
	beam_on = true
	var eta: float = h.eta
	if eta < SWEEP_LEAD:
		if now - _swept > 5.0 or now < _swept:
			_swept = now
			Sfx.danger("sp_pulsar_sweep", -1.0)
		return
	_tick -= dt
	if _tick <= 0.0:
		_tick = lerpf(0.25, 0.8, eta / COUNT)
		Sfx.danger("beam_tick", lerpf(0.0, -4.0, eta / COUNT))


func _field(ship: Node, fresh: bool) -> void:
	var was := _dead
	_dead = ship.mag_dead
	if fresh or was == _dead:
		return
	if range(ship.types.size()).any(func(i): return ship.hp[i] > 0.0 and MagField.kills(ship.types[i])):
		_once("field_off" if _dead else "field_on", 0.0)


func _echo(arena: Node, s: Dictionary, ship: Node, local: Vector3, fresh: bool) -> void:
	var was := _light
	_light = INF
	if not LightEcho.here(s) or LightEcho.line(galaxy, arena.match_rules, ship) == "":
		return   # nobody hidden here
	var a := LightEcho.at(s, local, galaxy.phenomena.clock())
	_light = -1.0 if float(a[0]) > 0.0 else float(a[1])
	if fresh or was == INF:
		return   # flew into the soot this moment: the plate tells how it stands
	if _light < 0.0 and was >= 0.0:
		_once("echo_flash", 0.0)
	elif _light <= ECHO_LEAD and was > ECHO_LEAD:
		_once("echo_charge", 0.0)


func _once(cue: String, db: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_edge.get(cue, -100.0)) < AGAIN:
		return
	_edge[cue] = now
	Sfx.danger(cue, db)


## Does this place eat shields and leave the crew alone? Radiation has its own words
## and hurts people, an ion storm its own thunder, the magnetar's field its breaker.
static func eats_shield(g: Node, s: Dictionary, local: Vector3) -> bool:
	var fx: Array = SystemTypes.T.get(str(s.type), {}).get("effects", [])
	return Phenomena.in_jet_lobe(s, local) or Phenomena.in_charged_belt(s, local) or SweepWarn.in_sheath(g, s, local) \
		or (GalaxyGen.strange_wind(s) > 0.0 and Phenomena.in_strange_wind(s, local)) \
		or ("radiation" in fx and not GalaxyGen.GIANT_RAD.has(str(s.type)) and local.length() < Phenomena.RADIATION_RANGE * Space.of(str(s.type)))


func _shield(s: Dictionary, ship: Node, local: Vector3, dt: float) -> void:
	if float(ship.shield_hp) <= 0.0 or not eats_shield(galaxy, s, local):
		_shield_off()
		return
	var full := 0.0
	for a in ship.shield_arc_hp.size():
		full += ship.arc_max(a)
	var low := lerpf(DRAIN_LOW[0], DRAIN_LOW[1], clampf(float(ship.shield_hp) / maxf(full, 1.0), 0.0, 1.0))
	if _drain == null:
		_drain_t = 0.0
		_drain = Sfx.danger("shield_drain_loop", 0.0)
		if _drain == null:
			return
	_drain_t += dt
	_drain.volume_db = lerpf(Sfx.level("shield_drain_loop"), Sfx.level("shield_drain_loop") + low, smoothstep(DRAIN_ENTRY, DRAIN_ENTRY + 1.0, _drain_t))


func _shield_off() -> void:
	if _drain != null:
		Sfx._fade_out(_drain, 0.4)
		_drain = null
