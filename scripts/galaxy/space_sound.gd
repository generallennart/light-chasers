class_name SpaceSound
extends Node
## Sound for the space phenomena (G 2026-12-10: "have some sound accompany
## those all even if unrealistic that there is sound"). Client only.
##
## Beds: one looping recording per kind of phenomenon (assets/sfx/sp_*_loop,
## built from real recordings by build_sfx.py). Each tick the listener (the
## camera) measures how near it is to every phenomenon of its system and
## sets that bed's level: silent beyond `reach`, full at the danger's edge.
## Reach is 2-3x the distance where the thing starts to hurt, so a danger is
## heard before it is felt (vision: hearing it coming is clarity too).
## A bed's player sits a few metres from the listener towards its source, so
## it comes from the right side without 3D falloff over kilometres.
##
## Events: Phenomena._fx calls SpaceSound.event (lightning, flares, quakes,
## eruptions, gas flashes, a ship at a horizon); art calls SpaceSound.cue
## for what only the looks know (prominences, white-hole bursts). Warnings
## (Phenomena.alert) get a rising rumble in their last seconds; pulsar beams
## whoosh as they sweep past. Falling past a horizon: InfallView drives
## SpaceSound.infall (pressure rising, a stretching whine, then silence).

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")

const TICK := 0.1
const NEAR := 18.0            # m from the listener where a bed's player sits
const FADE := 0.35            # share of the way to the new level per tick
## Bed -> base volume (dB) at full level.
const BEDS := {
	"sp_star_loop": -14.0, "sp_hole_loop": -11.0, "sp_white_loop": -15.0, "sp_jet_loop": -13.0,
	"sp_nebula_loop": -20.0, "sp_storm_loop": -8.0, "sp_strange_loop": -7.0, "sp_tangle_loop": -8.0,
	"sp_pulsar_loop": -11.0, "sp_field_loop": -11.0, "sp_dust_loop": -12.0, "sp_broken_loop": -19.0, "sp_ash_loop": -22.0,
}
const GRIT_LOUD := 700.0      # m/s through dust at which the grit on the hull is at its loudest
## Space never masks the fight (vision): beds dip under combat sounds and alerts.
const DUCK_COMBAT := -7.0     # dB while shots, hits or blasts sound (held 2 s)
const DUCK_ALERT := -10.0     # dB under a ship alert (held 2.5 s)
const RING_LEAD := 3.0         # s before thrown rock reaches you that you hear it
const HURT := 0.6              # an event that hurts your ship is heard at least at this level, however far off it is
const HALF_KNOWN := 8.0       # s beside a half of the broken planet, then its grinding sinks ...
const HALF_LOW := 0.3         # ... to this: whoever waits there must hear a cloak or a warhead's doors (vision)
const ASH_COMES := 15.0       # s before a flare star's ash is over you that you hear it ...
const ASH_GOES := 20.0        # ... and s it thins out before it has rolled past: AshFront.plate counts the same ones
const BEGINS_DB := -2.0       # dB, a system begins to turn
const TURNS_DB := -4.0        # dB, a star turning to strange matter
const WAKES_DB := -10.0       # dB, a sleeping star's flare
const COUNT_DB := -20.0       # dB, the seconds before it, only near it (WakeStar.COUNT_NEAR)
const AWAKE := 0.9           # of a burning star's bed: one that woke is a small sun, heard within WakeStar.BET_NEAR
const WARN_RISE := 4.0        # s before a warned event: the rising rumble

static var beds_off: Array = []   # dev (news clip): the same moment without this bed
static var _inst: SpaceSound = null

var galaxy: Node
var _players: Dictionary = {}     # bed -> AudioStreamPlayer3D
var _level: Dictionary = {}       # bed -> current 0..1
var _half_t := 0.0
var _duck := 0.0                  # dB, smoothed
var _dirs: Dictionary = {}        # bed -> unit direction from the listener
var _next_pulse := 0.0
var _riders: Array = []           # [one-shot player, direction]
var _t := 0.0
var _warn_done: Dictionary = {}   # "sys:until" -> true
var _sweep_done := -1
var _turning: Dictionary = {}     # sys -> how far a seeded system had turned a tick ago
var _woken: Dictionary = {}       # "sys:i" -> the flare (t0) that rang here
var _count: AudioStreamPlayer3D = null
static var star_counts := false      # a woken star's hum sounds: OwnShipSound makes room
var _count_of := ""               # "sys:i:t0" of the count that sounds
var _infall := [0.0, -9.0]        # [u, ticks s] while our ship falls past a horizon


func _init(g: Node = null) -> void:
	galaxy = g
	name = "SpaceSound"


func _enter_tree() -> void:
	_inst = self
	process_priority = 95   # after Ear has moved: the beds ride with it


func _exit_tree() -> void:
	if _inst == self:
		_inst = null


func _ph() -> Node:
	return galaxy.get("phenomena") if galaxy else null


func _listener() -> Variant:
	return Ear.at(self)


## 0 beyond reach, 1 at `inner` and closer; eased so the last stretch rises fast.
static func near(d: float, inner: float, reach: float) -> float:
	if d >= reach:
		return 0.0
	var k := clampf((reach - d) / maxf(reach - inner, 1.0), 0.0, 1.0)
	return k * k


func _process(delta: float) -> void:
	if galaxy == null or not galaxy.get("built") or DisplayServer.get_name() == "headless" or not Sfx.enabled:
		return
	# Every frame: the beds ride along with the listener. Moving them only on
	# the 0.1 s tick let them fall behind a fast camera and pulse (G's video).
	var lf = _listener()
	if lf != null:
		for bed in _players:
			var bp: AudioStreamPlayer3D = _players[bed]
			if bp.playing:
				bp.global_position = (lf as Vector3) + _dirs.get(bed, Vector3.UP) * NEAR
		_riders = _riders.filter(func(r): return is_instance_valid(r[0]))
		for r in _riders:
			r[0].global_position = (lf as Vector3) + r[1] * NEAR
	_t -= delta
	if _t > 0.0:
		return
	_t = TICK
	star_counts = false
	var lp = _listener()
	if lp == null:
		return
	var L: Vector3 = lp
	var want := _measure(L)   # bed -> [level, source pos, pitch]
	# Falling in: the outside fades under the fall's own sound, then all goes quiet.
	var mute := 1.0
	if Time.get_ticks_msec() / 1000.0 - float(_infall[1]) < 0.5:
		var u: float = _infall[0]
		mute = (1.0 - 0.9 * smoothstep(0.0, 0.3, u)) * (1.0 - smoothstep(0.88, 0.92, u))
	var now_ms := Time.get_ticks_msec()
	var duck_to := 0.0
	if now_ms - Sfx.combat_ms < 2000:
		duck_to = DUCK_COMBAT
	if now_ms - Sfx.alert_last_ms < 2500:
		duck_to = DUCK_ALERT
	_duck = lerpf(_duck, duck_to, 0.7 if duck_to < _duck else 0.1)   # fast down, ~2 s back up
	for bed in BEDS:
		var w: Array = want.get(bed, [0.0, L, 1.0])
		w = [float(w[0]) * mute, w[1], w[2]]
		var cur: float = _level.get(bed, 0.0)
		cur = lerpf(cur, w[0], FADE) if absf(w[0] - cur) > 0.002 else w[0]
		_level[bed] = cur
		_drive(bed, cur, L, w[1], w[2])
	_warnings(L)
	_star_turns(L)
	_wakes(L)
	_pulsar(L)


## How near every phenomenon of the listener's system is.
func _measure(L: Vector3) -> Dictionary:
	var out := {}
	var ph := _ph()
	if ph == null:
		return out
	var sys: int = _sys_at(L)
	var s: Dictionary = galaxy.system(sys)
	if s.is_empty():
		return out
	var R: float = float(ST.META.get(s.type, [0, "", 20])[2]) * 1000.0
	var fx: Array = ph.effects(s)
	var take := func(bed: String, lvl: float, src: Vector3, pitch: float):
		if lvl > float(out.get(bed, [0.0])[0]):
			out[bed] = [lvl, src, pitch]
	# Stars: the burning surface, louder from the heat band in; big stars lower.
	for sp in ph.stars(s):
		var st: Dictionary = sp[1]
		if st.kind == "star" or st.kind == "gas":
			var hurt := maxf(float(st.heat), float(st.kill))
			var d: float = L.distance_to(sp[0])
			take.call("sp_star_loop", near(d, float(st.r) * 1.05, hurt * 1.4), sp[0], clampf(pow(600.0 / maxf(float(st.r), 50.0), 0.15), 0.75, 1.25))
	for w in s.get("wake", []):   # a sleeping star that woke burns like any other, small and only near
		var src: Vector3 = s.offset + (w.at as Vector3)
		if WakeStar.reach(w, ph.clock()) > 0.0:
			take.call("sp_star_loop", AWAKE * WakeStar.heat(w, ph.clock()) * near(L.distance_to(src), WakeStar.R * 1.5, WakeStar.BET_NEAR), src, 1.1)
	# Holes (black, white, primordial; neutron stars are solid: no bed).
	for h in ph.holes_cached(sys):
		if h.get("solid", false):
			continue
		var d: float = L.distance_to(h.pos)
		var reach: float = float(h.M) * Phenomena.LENS_REACH * 1.0
		# close in, the hole thins out: the quiet is the menace (vision r3)
		var thin := 1.0 if h.white else lerpf(1.0, 0.3, smoothstep(float(h.horizon) * 5.0, float(h.horizon) * 1.6, d))
		take.call("sp_white_loop" if h.white else "sp_hole_loop", near(d, float(h.horizon) * 1.5, reach) * thin, h.pos, clampf(pow(300.0 / maxf(float(h.M), 20.0), 0.12), 0.8, 1.15))
	# Jets: the roaring cocoon round each beam.
	if "jets" in fx:
		var holes: Array = ph.holes_cached(sys)
		var c: Vector3 = holes[0].pos if not holes.is_empty() else s.offset
		var sheath := Phenomena.JET_RADIUS * Phenomena.JET_SHEATH
		for dir in ph.jet_dirs(s):
			var p := Geometry3D.get_closest_point_to_segment(L, c, c + (dir as Vector3) * R)
			take.call("sp_jet_loop", near(L.distance_to(p), sheath, sheath * 1.8), p, 1.0)
	# Features: ion storms, nebulae, strangelets.
	var local: Vector3 = L - s.offset
	var now: float = ph.clock()
	var gas := 0.0 if WakeStar.lit(s, local, now) else 1.0   # no gas where a woken star shines
	for f in s.features:
		var fp: Vector3 = Gen.feature_pos(f, now)
		var r := float(f.get("radius", 0.0))
		var d := local.distance_to(fp)
		match str(f.kind):
			"ion_storm":
				take.call("sp_storm_loop", near(d, r, r + 500.0), s.offset + fp, 1.0)
			"nebula_ion":
				take.call("sp_storm_loop", 0.6 * near(d, r, r + 400.0), s.offset + fp, 1.0)
			"strangelet":
				take.call("sp_strange_loop", near(d, r, r + 500.0), s.offset + fp, 1.0)
			"boson_cloud":
				take.call("sp_nebula_loop", near(d, r * 0.6, r + 400.0) * CloudShape.halo_k(f, now), s.offset + fp, 1.0)
			_:
				if f.has("arm"):   # a ring or streams through the whole system: heard in the gas, not beside it
					if str(f.kind).begins_with("nebula_"):
						take.call("sp_nebula_loop", gas * WindArm.at(f.arm, local, WindArm.clock), L + Vector3.UP, 1.0)
				elif str(f.kind).begins_with("nebula_"):
					take.call("sp_nebula_loop", gas * near(d, r * 0.6, r + 400.0), s.offset + fp, 1.0)
	# Grit along your own hull while you fly through dust: the pilot's own (vision 24 Dec).
	var me: Dictionary = galaxy.arena.crew.get(multiplayer.get_unique_id(), {})
	var mine = galaxy.arena.ships.get(int(me.get("ship", 0))) if me.get("seat", "") == "helm" and int(me.get("walk", 0)) == 0 else null
	if mine != null and mine.alive and mine.velocity.length() > Phenomena.GRIT_SPEED:
		var spot: Vector3 = mine.global_position - s.offset
		if s.features.any(func(f): return str(f.kind) in ["dust", "soot"] and f.has("radius") and CloudShape.inside(f, spot - Gen.feature_pos(f, now))):
			take.call("sp_dust_loop", clampf(sqrt(mine.velocity.length() / GRIT_LOUD), 0.25, 1.0), L + mine.velocity, 1.0)
	# A strange star (or a seeded system turning): the whole system sings.
	if s.type == "strange" or "strangelets" in fx:
		take.call("sp_strange_loop", 0.7 * near(local.length(), R * 0.05, R * 0.35), s.offset, 1.0)
	# Tangled space: the vines creak all round.
	if s.has("tangle"):
		take.call("sp_tangle_loop", 0.35, L + Vector3.UP, 1.0)
	# Pulsar: its beat carries through the system, louder near the star.
	if s.type == "pulsar":
		# ...and it swells as the beam comes round to you (vision r3: count the sweep coming)
		var bu := _beam_until(L, s)
		var swell := 1.0 - minf(bu, Phenomena.PULSAR_BEAT - bu) / (Phenomena.PULSAR_BEAT * 0.5)
		take.call("sp_pulsar_loop", near(local.length(), 300.0, R * 0.3) * (0.45 + 0.55 * swell * swell), s.offset, 1.0)
	# A white hole's ring of thrown rock: it rushes up, and round you while it carries you.
	if RockRing.here(s):
		for fr in RockRing.fronts(s, now):
			if not RockRing.misses(s, fr[0], local, now):
				var gap := absf(Vector2(local.x, local.z).length() - float(fr[1]))
				take.call("sp_field_loop", near(gap, RockRing.THICK, RockRing.THICK + RockRing.speed(s) * RING_LEAD), s.offset, 1.0)
	# A flare star's ash: flowing sand, no harm in it.
	if s.has("ash"):
		var ash := ash_over(s, local, now)
		take.call("sp_ash_loop", ash[0], L + ash[1], 1.0)
	# Meteor fields.
	for f in s.get("storms", []):
		var d := local.distance_to(f.pos)
		take.call("sp_field_loop", near(d, float(f.radius) * 0.7, float(f.radius) + 300.0), s.offset + f.pos, 1.0)
	# The broken planet: rock grinds in the nearer half.
	var half := RockSound.half_at(s, local)
	_half_t = _half_t + TICK if float(half[1]) > 0.3 else maxf(0.0, _half_t - TICK)
	take.call("sp_broken_loop", float(half[1]) * lerpf(1.0, HALF_LOW, smoothstep(HALF_KNOWN, HALF_KNOWN + 3.0, _half_t)), s.offset + half[0], 1.0)
	for bed in beds_off:
		out.erase(bed)
	return out


## [0..1, from where] of the ash front at a place in its system: from the star's side
## as it comes, all round inside, off to the rim as it leaves (specs/sound-ash-front-plan.md).
static func ash_over(s: Dictionary, local: Vector3, t: float) -> Array:
	var f := AshFront.at_time(s, t)
	if f.is_empty():
		return [0.0, Vector3.UP]
	var w := 0.9 * AshFront.half_at(f, absf(angle_difference(float(f.ang), atan2(local.z, local.x))))   # as AshFront.passes_in
	var gap := Vector2(local.x, local.z).length() - float(f.r)
	var comes := (gap - w) / float(f.speed)
	var goes := (gap + w) / float(f.speed)
	if w < 1.0 or goes <= 0.0 or comes >= ASH_COMES:
		return [0.0, Vector3.UP]
	var out := Vector3(local.x, 0.0, local.z).normalized()
	var early := clampf(comes / ASH_COMES, 0.0, 1.0)
	var late := 1.0 - clampf(goes / ASH_GOES, 0.0, 1.0)
	var lvl := (1.0 - early) * (1.0 - late) * float(f.k) * near(absf(local.y), float(f.half_h), float(f.half_h) + 1500.0)
	return [lvl, (Vector3.UP * (1.0 - maxf(minf(early * 3.0, 1.0), late)) - out * minf(early * 3.0, 1.0) + out * late).normalized() * 100.0]


func _drive(bed: String, lvl: float, L: Vector3, src: Vector3, pitch: float) -> void:
	var p: AudioStreamPlayer3D = _players.get(bed)
	if lvl < 0.003:
		if p and p.playing:
			p.stop()
		return
	if p == null:
		p = AudioStreamPlayer3D.new()
		p.stream = Sfx.stream(bed)
		if p.stream == null:
			return
		p.unit_size = 30.0
		p.max_db = 3.0
		p.bus = Sfx.cat_bus("space", Sfx.BUS_OUT)
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		p.attenuation_filter_db = 0.0   # no distance low-pass: the level already says how near
		add_child(p)
		_players[bed] = p
	var dir := src - L
	_dirs[bed] = dir.normalized() if dir.length() > 1.0 else Vector3.UP
	p.global_position = L + (dir.normalized() * NEAR if dir.length() > 1.0 else Vector3(0, NEAR, 0))
	p.volume_db = float(BEDS[bed]) + linear_to_db(lvl) + _duck
	if absf(p.pitch_scale - pitch) > 0.005:
		p.pitch_scale = pitch
	if not p.playing:
		p.play(randf() * maxf(p.stream.get_length() - 0.5, 0.0))


## A seeded system: fine cracks run through the ice as it begins to turn, the ice
## breaks when its star has turned and its wind eats ships. Each once, for everybody
## in that system and equally loud anywhere in it (vision, 29 Dec). Who comes later
## hears the bed.
func _star_turns(L: Vector3) -> void:
	var ph := _ph()
	for sys: int in _turning.keys():
		if not ph.seeds.has(sys):
			_turning.erase(sys)   # healed or a new match: the next seed is heard again
	for sys: int in ph.seeds:
		var s: Dictionary = galaxy.system(sys)
		var p: float = ph.seed_progress(s)
		if p >= Phenomena.STAR_TURNS and float(_turning.get(sys, 1.0)) < Phenomena.STAR_TURNS and _sys_at(L) == sys:
			_at("sp_star_turns", L, s.offset, TURNS_DB)
		elif not _turning.has(sys) and p < 0.01 and _sys_at(L) == sys:
			_at("sp_star_begins", L, s.offset, BEGINS_DB)
		_turning[sys] = p


## A sleeping star wakes (specs/sleeping-star-look-plan.md): near it a hum climbs with
## the count on the plate and runs into the swell of the flare, which everybody in the
## system hears once. Who comes later, or it falls asleep: nothing (vision, 29 Dec).
func _wakes(L: Vector3) -> void:
	var sys := _sys_at(L)
	var s: Dictionary = galaxy.system(sys)
	var t: float = _ph().clock()
	var counts := ""
	for i in s.get("wake", []).size():
		var w: Dictionary = s.wake[i]
		var src: Vector3 = s.offset + (w.at as Vector3)
		var left := WakeStar.counting(w, t)
		var key := "%d:%d" % [sys, i]
		if left > 0.0 and left <= WakeStar.COUNT and L.distance_to(src) < WakeStar.COUNT_NEAR:
			counts = "%s:%.1f" % [key, float(w.t0)]
			if _count_of != counts and left > 0.5:
				_hush_count()
				_count_of = counts
				_count = _at("sp_wake_count", L, src, COUNT_DB, 1.0, WakeStar.COUNT - left)
		elif float(w.t0) > WakeStar.ASLEEP and t >= float(w.t0) and t < float(w.t0) + 1.0 and _woken.get(key, WakeStar.ASLEEP) != w.t0:
			_woken[key] = w.t0
			_at("sp_wake_swell", L, src, WAKES_DB)
			counts = _count_of   # the hum runs out by itself
	if counts == "" and _count_of != "":
		_hush_count()
	star_counts = _count_of != ""


## Out of its reach or out of its system: the hum goes, within the time a step takes.
func _hush_count() -> void:
	_count_of = ""
	if is_instance_valid(_count) and _count.playing and _count.get_playback_position() < WakeStar.COUNT:
		_count.create_tween().tween_property(_count, "volume_db", -60.0, 0.6)
	_count = null


## Warned events (flares, quakes, eruptions, novae, mergers...): a rumble
## that rises into the moment it hits, for the listener's system.
func _warnings(L: Vector3) -> void:
	var ph := _ph()
	var sys: int = _sys_at(L)
	var a: Dictionary = ph.alert(sys)
	if a.is_empty():
		return
	var left: float = float(a.until) - Defs.game_time()
	var key := "%d:%d" % [sys, int(float(a.until) * 10.0)]
	if left <= WARN_RISE and left > 0.5 and not _warn_done.has(key):
		# One cloud of the system flashes, nobody knows which: a danger only to who is in one.
		if str(a.get("kind", "")) == "gasflash" and not Phenomena.in_gas(galaxy.system(sys), L):
			return
		_warn_done[key] = true
		if ph.flare_due(sys) >= 0.0 and ShadeWay.active and not ShadeWay.safe:   # it burns your hull: a danger (vision 24 Dec)
			var b := Sfx.danger("blast_rise")
			if b:
				b.pitch_scale = 4.0 / maxf(left, 1.0)
			return
		var p := Sfx.play("sp_warn_rise", L + Vector3(0, NEAR, 0), -7.0, 0.02, self)
		if p:
			p.unit_size = 30.0
			p.pitch_scale = 4.0 / maxf(left, 1.0) * p.pitch_scale   # its peak lands on the event
			_ride(p, Vector3.UP)


## Pulsar beam: a whoosh that peaks as the beam sweeps over the listener.
func _pulsar(L: Vector3) -> void:
	var sys: int = _sys_at(L)
	var s: Dictionary = galaxy.system(sys)
	if s.is_empty() or s.type != "pulsar":
		return
	var local: Vector3 = L - s.offset
	var flat := Vector2(local.x, local.z)
	var high: float = maxf(900.0, Phenomena.pulsar_half(flat.length()).y + 300.0)
	if flat.length() < 150.0 or absf(local.y) > high or DangerSound.beam_on:
		return   # on its way to you: DangerSound counts it in, louder
	var period: float = Phenomena.PULSAR_BEAT
	var now: float = _ph().clock()
	var until := _beam_until(L, s)
	var turn := int(floor((now + until) / period))
	# The count-in: pulses that quicken as the beam nears (2 s apart 10 s out, 0.3 s at the end).
	if until < 10.0 and until > 0.4 and now >= _next_pulse:
		_next_pulse = now + clampf(until / 5.0, 0.3, 2.0)
		_at("sp_pulsar_tick", L, s.offset, lerpf(-8.0, 0.0, 1.0 - until / 10.0))
	if until < 0.55 and turn != _sweep_done:
		_sweep_done = turn
		var vol := linear_to_db(clampf(1.2 - absf(local.y) / high, 0.15, 1.0))
		_at("sp_pulsar_sweep", L, s.offset, vol)


## Seconds until the pulsar beam next crosses the listener (0..PULSAR_BEAT).
func _beam_until(L: Vector3, s: Dictionary) -> float:
	var local: Vector3 = L - s.offset
	var period: float = Phenomena.PULSAR_PERIOD
	var ang := TAU * fmod(_ph().clock() / period, 1.0)
	return fposmod(atan2(local.z, local.x) - ang, PI) / TAU * period


## Plays a one-shot from the direction of `src`, at `volume_db`.
func _at(sound: String, L: Vector3, src: Vector3, volume_db: float, pitch := 1.0, from := 0.0) -> AudioStreamPlayer3D:
	var dir := src - L
	var p := Sfx.play(sound, L + (dir.normalized() * NEAR if dir.length() > 1.0 else Vector3(0, NEAR, 0)), volume_db - 6.0 + _duck * 0.5, 0.04 if not sound.begins_with("sp_wake") else 0.0, self)   # (a chord keeps its pitch) events sit under combat (vision: ~-22 LUFS ambience)
	if p:
		p.unit_size = 30.0
		p.pitch_scale *= pitch
		if from > 0.1:
			p.stop()   # without it the first start tells its end, and Sfx frees the player
			p.play(from)
		_ride(p, dir.normalized() if dir.length() > 1.0 else Vector3.UP)
	return p


## A one-shot keeps its direction from the listener while it plays.
func _ride(p: AudioStreamPlayer3D, dir: Vector3) -> void:
	p.attenuation_filter_db = 0.0
	_riders.append([p, dir])


## A one-shot at your ears from that side, with the place's step back under a fight.
static func near_you(sound: String, from: Vector3, volume_db: float, pitch := 1.0) -> void:
	var L = ear()
	if L != null:
		_inst._at(sound, L, (L as Vector3) + from.normalized() * 100.0, volume_db + _inst._duck * 0.5, pitch)


static func ear() -> Variant:
	return null if _inst == null or DisplayServer.get_name() == "headless" else _inst._listener()


## A one-shot from far away: full within `reach` / 3, fading to silence at reach.
static func cue(sound: String, pos: Vector3, reach: float, volume_db := 0.0, pitch := 1.0, least := 0.0) -> void:
	if _inst == null or DisplayServer.get_name() == "headless":
		return
	var lp = _inst._listener()
	if lp == null:
		return
	var lvl := maxf(near((lp as Vector3).distance_to(pos), reach / 3.0, reach), least)
	if OS.has_environment("SFX_LOG") and lvl >= 0.01:
		print("CUE %s dist %d reach %d lvl %.2f" % [sound, int((lp as Vector3).distance_to(pos)), int(reach), lvl])
	if lvl < 0.01:
		return
	_inst._at(sound, lp, pos, volume_db + linear_to_db(lvl), pitch)


## Phenomena._fx (kind, a, b), the same events the looks get.
static func event(kind: int, a: Vector3, b: Vector3) -> void:
	if _inst == null:
		return
	var g: Node = _inst.galaxy
	var lp = _inst._listener()
	if lp == null:
		return
	var here: int = _inst._sys_at(lp)
	match kind:
		1:  # ion-storm lightning
			cue("sp_thunder", a, 1500.0)
		2:  # a ship hits a world
			Sfx.boom(a, 30.0)
		3:  # antimatter blast / bosenova
			cue("sp_eruption", a, maxf(b.x * 3.0, 1500.0), 0.0, 0.8)
			Sfx.boom(a, b.x)
		4:  # flare (b.z 1 = strangelet burst): system-wide
			var s: Dictionary = g.system(here)
			if int(b.x) == here and not s.has("merge_at"):   # (a merger is felt in the hull: hull_wave)
				var ship = g.arena.ships.get(g.arena._aboard())
				var bare: bool = b.z < 0.5 and ship != null and ship.alive and not _inst._ph().in_shadow(s, ship)
				cue("sp_flare", a, _inst._reach_at(a), 0.0, 1.25 if b.z > 0.5 else 1.0, HURT if bare else 0.0)
		5:  # starquake
			if int(b.x) == here:
				cue("sp_quake", a, _inst._reach_at(a), 0.0, 1.0, HURT if g.arena.ships.has(g.arena._aboard()) else 0.0)
		6:  # eruption (white hole, LBV)
			if int(b.x) == here:
				cue("sp_eruption", a, _inst._reach_at(a))
		7:  # gas flash
			cue("sp_gasflash", a, maxf(b.x * 2.0, 1200.0))
		8:  # a ship crossing a horizon, seen from outside
			cue("sp_horizon", a, _inst._reach_at(a))


## How far an event at `a` carries: the same edge as the nearest body's bed
## (a star's heat x1.4, a hole's lens reach), so "near" scales with the body.
## The system a sound point belongs to. Sounds only ever play for the
## viewed system on this peer, so once systems are stacked that is the answer.
func _sys_at(p: Vector3) -> int:
	if galaxy == null:
		return 0
	return int(galaxy.view_system) if Space.STACKED else galaxy.system_of(p)


## How far an event at a is heard: the nearest body's danger edge (star heat
## x 1.4, a hole's lens). For callers outside (art's StarActivity).
static func reach_at(a: Vector3) -> float:
	return _inst._reach_at(a) if _inst else 1500.0


func _reach_at(a: Vector3) -> float:
	var ph := _ph()
	if ph == null:
		return 1500.0
	var s: Dictionary = galaxy.system(_sys_at(a))
	var best := INF
	var reach := 1500.0
	for sp in ph.stars(s):
		var d: float = a.distance_to(sp[0])
		if d < best:
			best = d
			var st: Dictionary = sp[1]
			reach = maxf(float(st.heat), float(st.kill)) * 1.4
	for h in ph.holes_cached(_sys_at(a)):
		var d: float = a.distance_to(h.pos)
		if d < best:
			best = d
			reach = float(h.M) * Phenomena.LENS_REACH
	return maxf(reach, 300.0)


## Falling past a horizon (InfallView): u 0..1 from the horizon to the end.
## Pressure builds, a whine stretches upward, and the last moments are silent.
static func infall(view: Node, u: float) -> void:
	if DisplayServer.get_name() == "headless" or view == null:
		return
	if _inst:
		_inst._infall = [u, Time.get_ticks_msec() / 1000.0]
	var ps: Array = view.get_meta("sp_players", [])
	if ps.is_empty():
		for n in ["sp_infall_pressure", "sp_infall_whine"]:
			var p := AudioStreamPlayer.new()
			p.stream = Sfx.stream(n)
			p.bus = Sfx.cat_bus("space", Sfx.BUS_IN)   # felt through the hull, never muffled
			p.volume_db = -60.0
			view.add_child(p)
			if p.stream:
				p.play()
			ps.append(p)
		view.set_meta("sp_players", ps)
	var end := 1.0 - smoothstep(0.88, 0.92, u)   # a cut to silence at the end
	var pr: AudioStreamPlayer = ps[0]
	var wh: AudioStreamPlayer = ps[1]
	pr.volume_db = linear_to_db(maxf(lerpf(0.06, 1.0, pow(u, 1.4)) * end, 0.001)) - 2.0   # approach quiet, pressure builds
	wh.volume_db = linear_to_db(maxf(smoothstep(0.25, 0.86, u) * end, 0.001)) - 4.0   # the stretch peaks right before the cut
	wh.pitch_scale = lerpf(0.8, 1.9, u)
	pr.pitch_scale = lerpf(1.0, 0.75, u)
