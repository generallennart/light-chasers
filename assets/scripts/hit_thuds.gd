class_name HitThuds
extends RefCounted
## The thuds of shots landing on your own ship, as one voice (vision 29 Dec,
## specs/sound-v025-plan.md, 1): however many land together, their sum stays under
## CEILING, and under whatever tells you that the ship itself breaks: an own part's
## break, or an alarm of the ship. One thud alone keeps its full level, and nine
## still sound like more than one: a later one is a little softer, and only what nobody
## could hear any more is left out (it would take the voice of the first, the loudest).
## The clang, sizzle or blast of the same hits, heard through the hull, ducks with their
## number as all sounds do, and makes the same way. Only the heavy missile stands for itself.

const CEILING := -15.4     # dB, loudest tenth of a second of all thuds together
const TOP := -10.7         # dB, the recordings' own loudest tenth
const HITS := {"hit_hull": -13.0, "hit_laser": -10.2, "hit_missile": -13.2}   # the same of the hits
const FALL := [0.0, -3.4, -5.6, -8.0, -12.5, -22.0, -40.0]   # dB under it, per tenth of a second
const SHARE := 0.77        # of the room that is left: the next one needs some too
const LOST := -18.0        # dB under its full level: such a thud is not played
const APART := 0.045       # s between thuds of the same instant: on top of each other they
const QUEUE := 2           # would be one bang, so two more follow and the rest are left out
const UNDER := 1.5         # dB below what must stay above them
const RINGS := {"alert_breach": -18.4, "alert_fire": -16.7, "alert_reactor": -16.7, "alert_end": -7.7, "low_energy": -20.8}   # dB, loudest tenth of each file
const BREAK_TOP := -19.0   # dB, of the softest break recording, heard from a ship's length off (that takes 5 dB of its top end)
const RING_HOLD := 0.4     # s an alarm stays above them
const BREAK_HOLD := 0.6    # s a break does: some peak late

static var _live: Array = []     # players of thuds still sounding
static var _waiting := 0
static var _hits: Array = []     # the same of hits heard through the hull
static var _above: Array = []    # [player, dB the thuds must stay under, s of it]


## A thud has only just begun: the next one of the same instant follows by itself.
static func crowded() -> bool:
	return _waiting > 0 or _live.any(func(q): return is_instance_valid(q) and q.playing and q.get_playback_position() < APART * 0.6)


## Calls `thud` a moment later, or not at all if two wait already.
static func later(tree: SceneTree, thud: Callable) -> void:
	if _waiting >= QUEUE:
		return
	_waiting += 1
	tree.create_timer(APART * _waiting).timeout.connect(func() -> void:
		_waiting -= 1
		thud.call())


## The next thud is about to play at `db`: how loud it may be.
static func room(db: float) -> float:
	return _fits(db, TOP, _sum(_live) + (_sum(_hits) if _ceiling() < CEILING else 0.0))


## A hit through our own hull, just started.
static func hit(p: Node, name: String) -> void:
	if not HITS.has(name):
		return
	_hits = _hits.filter(func(q): return is_instance_valid(q) and q.playing)
	p.volume_db -= 2.5 * log(1.0 + _hits.size()) / log(2.0)   # as Sfx.play does, which set_hull undoes
	if _ceiling() < CEILING:
		p.volume_db = _fits(p.volume_db, HITS[name], _sum(_live) + _sum(_hits))
	p.set_meta("top", HITS[name])
	_hits.append(p)


static func _fits(db: float, top: float, sum: float) -> float:
	var free := maxf(db_to_linear(_ceiling()) ** 2 - sum, 0.0) * SHARE
	return minf(db, linear_to_db(sqrt(maxf(free, 1e-7))) - top)


static func add(p: Node) -> void:
	_live = _live.filter(func(q): return is_instance_valid(q) and q.playing)
	_live.append(p)


## An alarm of the ship starts: what already sounds makes way too.
static func alarm(p: Node, name: String) -> void:
	_give_way(p, p.volume_db + float(RINGS.get(name, -18.4)) - UNDER, RING_HOLD)


## A part of your own ship breaks, heard at `db` (its level at the ear, without the recording's).
static func breaks(p: Node, db: float) -> void:
	_give_way(p, db + BREAK_TOP - UNDER, BREAK_HOLD)


static func _give_way(p: Node, db: float, secs: float) -> void:
	_above.append([p, db, secs])
	var over := (_sum(_live) + _sum(_hits)) / db_to_linear(_ceiling()) ** 2
	if over <= 1.0:
		return
	for q in _live + _hits:
		if is_instance_valid(q) and q.playing:
			q.volume_db -= 10.0 * log(over) / log(10.0)


static func _ceiling() -> float:
	_above = _above.filter(func(a): return is_instance_valid(a[0]) and a[0].playing and a[0].get_playback_position() < a[2])
	return _above.reduce(func(low, a): return minf(low, a[1]), CEILING)


## Power of all of these in this tenth of a second.
static func _sum(list: Array) -> float:
	var e := 0.0
	for q in list:
		if is_instance_valid(q) and q.playing:
			var k := int(q.get_playback_position() * 10.0)
			if k < FALL.size():
				e += db_to_linear(q.volume_db - q.get_meta("lean", 0.0) + q.get_meta("top", TOP) + FALL[k]) ** 2
	return e


## For guards: the thuds' sum now, in dB, and while something stands above them that of the hits too.
static func now_db() -> float:
	return linear_to_db(sqrt(maxf(_sum(_live) + (_sum(_hits) if _ceiling() < CEILING else 0.0), 1e-9)))
