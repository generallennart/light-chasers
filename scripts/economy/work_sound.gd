class_name WorkSound
extends RefCounted
## The sound of work (vision 24 Dec, specs/sound-work-plan.md): a machine doing
## it, heard where it is done, and silent once it stops, so the silence is the
## news. Quiet, never a warning, and it steps back while a fight sounds.
## Step A, mining. Every screen, from what it already knows:
##   - the laser on a rock hammers, on a wreck it hisses like a torch
##   - a rock gives up a piece: one crack, not more than one every PIECE_GAP
##   - something comes aboard: a thud in the bin; many run into one rattle
##   - the hold is full: a hatch falls shut, once
## Aboard they are heard through the hull, outside within HEAR.

const HEAR := 100.0        # m, from outside
const HOLD := 0.6          # s a laser may change its aim without going silent (news comes 4 times a second)
const PIECE_GAP := 2.0
const PIECE_ROW := 10.0    # s: pieces closer than this come in a row, and from the third on
const PIECE_SOFT := -6.0   # dB they are softer
## In a long match somebody mines most of the time, minutes on end (mix check, 24
## Dec): a laser is news for FRESH s, then it sinks and stays there. Its stop is
## heard all the same. A new aim within REST s is the same work going on.
const FRESH := 5.0
const SINK := -10.0        # dB
const SINK_SECS := 4.0
## Whole minutes on one rock: after LONG s it sinks once more (vision 29 Dec). The next rock
## is news again, but not a nose that sways between two: only when the last had its LONG s.
const LONG := 20.0
const SINK_MORE := -4.0    # dB
const MORE_SECS := 10.0
const REST := 6.0
static var OLD := "--mine-old" in OS.get_cmdline_user_args()   # dev, for QA's ear: as it was
const BIN_GAP := 0.14      # s: closer than this is one thud
const BIN_RUN := 0.6       # s: closer than this is a rattle, each a little softer
const BIN_ROW := 15.0      # s: drops of the same kind closer than this come in a row,
const BIN_SOFT := -6.0     # dB: and from the third on they are softer (QA, 24 Dec)
const FULL_AGAIN := 30.0   # s, as the words on screen (PilotHud.FULL_AGAIN)

static var _lasers := {}      # "ship/module" -> {"p": player, "name", "seen": s}
static var _worked := {}      # the same key and name -> [s it has been at work, when last]
static var _piece_t := -100.0
static var _pieces := 0       # in this row
static var _bin_t := -100.0
static var _run := 0
static var _drops := 0        # in this row; a rattle is one
static var _drop_ore := false
static var _full := false
static var _full_t := -100.0
static var _duck := 0.0
static var _clock := 0.0      # s of the match: a slow frame is no pause in the work


## Once per physics tick, not headless.
static func step(arena: Node, delta: float) -> void:
	var econ = arena.get("economy")
	if econ == null or econ.view == null:
		return
	var fight := Time.get_ticks_msec() - Sfx.fight_ms < OwnShipSound.FIGHT_MS
	_duck = move_toward(_duck, OwnShipSound.FIGHT_DUCK if fight else 0.0, delta * (120.0 if fight else 6.0))
	_clock += delta
	var now := _clock
	for b: Array in econ.view.snap.get("beams", []):
		_laser(arena, b, now)
	for key: String in _lasers.keys():
		var l: Dictionary = _lasers[key]
		if not is_instance_valid(l.p):
			_lasers.erase(key)
		elif now - float(l.seen) > HOLD:
			_lasers.erase(key)
			Sfx._fade_out(l.p, 0.15)   # it stops, it does not fade
	_hold_full(arena, econ, now)
	DockSound.step(arena, econ, now, _duck)
	PostSound.step(arena, econ, now, _duck)
	FabSound.step(arena, _duck)


static func _laser(arena: Node, b: Array, now: float) -> void:
	var s = arena.ships.get(int(b[0]))
	if s == null or not is_instance_valid(s) or int(b[1]) >= s.types.size():
		return
	var at: Vector3 = s.cell_pos(int(b[1]))
	var aboard: bool = arena._aboard() == s.ship_id
	if not aboard and not _near(arena, s, s.to_global(at)):
		return
	if aboard and _full:   # the news of the lasers is older than that of the hold
		return
	var name := "mine_rock_loop" if b[2] == "rock" else "mine_metal_loop"
	var key := "%d/%d" % [b[0], b[1]]
	var l: Dictionary = _lasers.get(key, {})
	if not l.is_empty() and is_instance_valid(l.p) and (l.name != name or l.aboard != aboard):
		Sfx._fade_out(l.p, 0.15)
		l = {}
	if l.is_empty() or not is_instance_valid(l.p):
		var p := Sfx.loop(name, s)
		if p == null:
			return
		p.position = at
		if aboard:
			p.bus = Sfx.cat_bus("crew", Sfx.BUS_IN)
		l = {"p": p, "name": name, "aboard": aboard}
		_lasers[key] = l
	l.seen = now
	var w: Array = _worked.get(key + name, [0.0, -INF, b[3]])
	if now - float(w[1]) > REST or b[3] != w[2] and float(w[0]) >= LONG:
		w = [0.0, now, b[3]]
	_worked[key + name] = [float(w[0]) + minf(now - float(w[1]), HOLD), now, b[3] if float(w[0]) < LONG else w[2]]
	var sunk := 0.0 if OLD else sinks(float(w[0]))
	# Two lasers side by side are not twice the noise.
	var level: float = Sfx.level(name) + sunk + _duck - 4.5 * log(maxf(_lasers.size(), 1.0)) / log(2.0)
	if aboard:
		Sfx.set_hull(l.p, level, arena._ear_in(s).distance_to(at))
	else:
		l.p.volume_db = level


## dB a laser has sunk after `secs` at the same work.
static func sinks(secs: float) -> float:
	return SINK * smoothstep(0.0, 1.0, (secs - FRESH) / SINK_SECS) + SINK_MORE * smoothstep(0.0, 1.0, (secs - LONG) / MORE_SECS)


## Outside, and only from a ship you can see: a sound gives nobody away.
static func _near(arena: Node, s: Node, at: Vector3) -> bool:
	var ear = Ear.at(arena)
	return ear != null and (ear as Vector3).distance_to(at) < HEAR and arena.in_view_system(int(s.system)) and Clarity.fog_sees(ear, s)


## Asteroids: a piece of the rock broke off at `at`.
static func piece(arena: Node, at: Vector3) -> void:
	var now := _clock
	if DisplayServer.get_name() == "headless" or now - _piece_t < PIECE_GAP:
		return
	var s = _mining_ship(arena)
	if s != null:
		# Every rock of the galaxy calls here: only what our own lasers reach is ours.
		if s.global_position.distance_to(at) > EconDefs.MINING_RANGE + s.radius:
			return
		Sfx.through_hull("mine_piece", at, 0.0, null, _duck + _piece_soft(now))
		return
	var ear = Ear.at(arena)
	if ear != null and (ear as Vector3).distance_to(at) < HEAR and not _lasers.is_empty():
		Sfx.play("mine_piece", at, _duck + _piece_soft(now))


static func _piece_soft(now: float) -> float:
	_pieces = _pieces + 1 if now - _piece_t < PIECE_ROW else 1
	_piece_t = now
	return PIECE_SOFT if _pieces > 2 and not OLD else 0.0


## The ship we are aboard, if one of its lasers is at work.
static func _mining_ship(arena: Node) -> Node:
	var mine: int = arena._aboard()
	return arena.ships.get(mine) if _lasers.keys().any(func(k): return k.begins_with("%d/" % mine)) else null


## Drift: something afloat is gone or got less, pulled by ship `by` (0 = nobody's
## beam). It came aboard if our ship had it, or if it lay against our hull.
static func stored(arena: Node, kind: String, at: Vector3, by: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var s = arena.ships.get(arena._aboard())
	if s == null or not s.alive or by != 0 and by != s.ship_id or s.global_position.distance_to(at) > s.radius + 12.0:
		return
	var now := _clock
	if now - _bin_t < BIN_GAP:
		return
	var ore := Items.is_ore(kind)
	if ore != _drop_ore or now - _bin_t > BIN_ROW:   # another kind of thing is news again
		_drops = 0
	_drop_ore = ore
	_run = mini(_run + 1, 4) if now - _bin_t < BIN_RUN else 0
	if _run == 0:
		_drops += 1
	_bin_t = now
	var soft := BIN_SOFT if _drops > 2 and not OLD else 0.0
	var bin := _bin(s)
	Sfx.through_hull("bin_stone" if ore else "bin_metal", s.to_global(bin), arena._ear_in(s).distance_to(bin), s, _duck + soft - 1.5 * _run)


## Where it lands: the storage room, else the middle of the ship.
static func _bin(s: Node) -> Vector3:
	for i in s.types.size():
		if s.hp[i] > 0.0 and Defs.family(s.types[i]) == "cargo":
			return s.cell_pos(i)
	return Vector3.ZERO


## The one sound a miner must not miss: the same all over the ship, and it never
## steps back for the laser. Only aboard a miner, as the words are.
static func _hold_full(arena: Node, econ: Node, now: float) -> void:
	var s = arena.ships.get(arena._aboard())
	var e: Array = econ.view.snap.get("ships", {}).get(s.ship_id, []) if s != null else []
	var full: bool = e.size() > 14 and bool(e[14]) and "mining" in s.types
	if full and not _full:   # the lasers rest: gone at once, so that nothing lies over it
		for key: String in _lasers.keys().filter(func(k): return k.begins_with("%d/" % s.ship_id)):
			if is_instance_valid(_lasers[key].p):
				Sfx._fade_out(_lasers[key].p, 0.1)
			_lasers.erase(key)
	if full and not _full and now - _full_t > FULL_AGAIN:
		_full_t = now
		Sfx.through_hull("hold_full", s.to_global(_bin(s)), 0.0, s)
	_full = full
