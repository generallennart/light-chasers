class_name TractorSound
extends RefCounted
## A tractor lets go (specs/sound-v024-plan.md, 4): heard aboard the ship it held, for whom
## it is the moment to jump, and softer aboard the ship that held it. Nobody else hears it.
## A beam that slips and takes the same ship again is no news, nor is one of two that lets
## go. But a ship that sat out a whole hold cannot be caught anew (beam_rest): told at once.

const WAIT := 1.0         # s in which a beam may take the same ship again
const HOLDER_DB := -4.0   # aboard the ship that held

static var _held := {"ship": 0, "on": false, "since": INF, "system": 0}
static var _hold := {"ship": 0, "on": 0, "since": INF, "system": 0}   # on = the ship we hold or held
static var let_go := []   # guard: what rang, "held" or "holder"


static func step(arena: Node) -> void:
	var me = arena.ships.get(arena._aboard())
	if me == null or not is_instance_valid(me) or not me.alive:
		_held.ship = 0
		_hold.ship = 0
		return
	var now := Defs.game_time()
	_step_held(arena, me, now)
	_step_holder(arena, me, now)


static func _step_held(arena: Node, me: Node, now: float) -> void:
	var key := "ship:%d" % me.ship_id
	var on: bool = arena.ships.values().any(func(o) -> bool: return o != null and is_instance_valid(o) and o.alive and o.tractor_on == key)
	if _held.ship != me.ship_id or _held.system != int(me.system):   # we came aboard, or got away: whatever held it began or ended without us
		_held = {"ship": me.ship_id, "on": on, "since": INF, "system": int(me.system)}
		return
	if on:
		_held.since = INF
	elif _held.on:
		_held.since = now
	_held.on = on
	var rest = me.get("beam_rest")
	if now - float(_held.since) >= (0.0 if rest != null and rest > 0.0 else WAIT):
		_held.since = INF
		_say("held", 0.0)


static func _step_holder(arena: Node, me: Node, now: float) -> void:
	var on := int(me.tractor_on.trim_prefix("ship:")) if me.tractor_on.begins_with("ship:") else 0
	if _hold.ship != me.ship_id or _hold.system != int(me.system):
		_hold = {"ship": me.ship_id, "on": on, "since": INF, "system": int(me.system)}
		return
	if on != 0:
		_hold.on = on
		_hold.since = INF
		return
	if _hold.on == 0:
		return
	var o = arena.ships.get(_hold.on)
	if o == null or not is_instance_valid(o) or not o.alive or int(o.system) != _hold.system:   # lost, or gone: its own sound told
		_hold.on = 0
		return
	if _hold.since == INF:
		_hold.since = now
	var rest = o.get("beam_rest")
	if now - float(_hold.since) >= (0.0 if rest != null and rest > 0.0 else WAIT):
		_hold.on = 0
		_say("holder", HOLDER_DB)


static func _say(who: String, db: float) -> void:
	let_go.append(who)
	Sfx.ui("tractor_free", Sfx.level("tractor_free") + 4.0 + db)   # ui() takes 4 off
