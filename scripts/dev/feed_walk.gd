extends "res://scripts/dev/crew_playtest.gd"
## How many loads a minute one person can carry aboard a ship, walked through
## the real controls: batteries from the reactor, shells and missiles from the
## hold, four at a time, always to the nearest part that wants one. Every part
## wants something all the time and nothing shoots, so this is the most a
## person manages. It sets DesignLib.LOADS_BY_HAND (CREW NEEDED).
##   godot ... -- --offline --bots=0 --my-ship=Ranger --shot-inside --feed-walk=SECS

var _loads := {"battery": 0, "shell": 0, "rocket": 0}
var _carried := {"battery": 0.0, "shell": 0.0, "rocket": 0.0}
var _served := {}
var _hold := {}   # what the hold started with: it never runs out here
var _began := -1.0
var _take_t := 0.0
var _fed := false   # false: a round begins, so everything is emptied first


func _physics_process(delta: float) -> void:
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	if me.get("walk", 0) != 0 and arena.ships.has(me.walk):
		var s: Node = arena.ships[me.walk]
		if _began < 0.0:
			_began = _t
			_hold = Storage.current.store(s.ship_id).duplicate()
		s.reactor_store = Supply.reactor_hold(s)   # what people can carry, not what reactors make
		for k in ["shell", "rocket"]:
			if _hold.has(k):
				Storage.current.store(s.ship_id)[k] = _hold[k]
		for i in s.types.size():
			if s.store_max[i] > 0.0 and s.store[i] > 0.0 and _fed:
				_served[i] = true   # whichever part in reach took it
			if s.store_max[i] > 0.0 and not _served.has(i):
				s.store[i] = 0.0
			elif s.store_max[i] > 0.0:
				s.store[i] = s.store_max[i]
		_fed = true
		for o in arena.ships.values():
			if o != s:
				o.store.fill(0.0)   # nobody shoots
		for k in ["shell", "rocket"]:
			_count(k, float(me.get("item", {}).get("n", 0.0)) / Items.per_hand(k) if me.get("item", {}).get("kind", "") == k else 0.0)
		_count("battery", float(me.get("carry", 0)))
		# Held on, USE puts the first load back into the hold instead of taking
		# more (24 Dec, told crew). This is what G's "carries lots" would give;
		# --one-load walks it as it is.
		_take_t = _take_t + delta if _job.get("do", "") == "econ_take" and Interior.in_reach(s, arena.controller._walk_pos, _job.module) else 0.0
		if _take_t >= Defs.ITEM_TAKE_TIME and _carried.shell + _carried.rocket > 0.0:
			_take_t = 0.0
			Storage.current.pick_up(multiplayer.get_unique_id(), s, _job.module)
	super(delta)



## A load counts when it leaves the hands.
func _count(k: String, now: float) -> void:
	if now < _carried[k] and _t > _began + 1.0:
		print("FEED SO FAR %s: %.1f loads a minute after %.0f s" % [Net.settings.get("my_ship", ""), (_loads.battery + _loads.shell + _loads.rocket + _carried[k] - now) / (_t - _began) * 60.0, _t - _began])
	_loads[k] += maxf(0.0, _carried[k] - now)
	_carried[k] = now


func _next_job(s: Node, me: Dictionary) -> Dictionary:
	var item: String = me.get("item", {}).get("kind", "")
	var want := _wanting(s)
	if want.is_empty():
		_served.clear()   # once round the whole ship: everything is empty again
		_fed = false
		return {}
	if int(me.get("carry", 0)) > 0:
		return _bring(s, want.filter(func(i): return Supply.kind(s.types[i]) == "energy"), "plug")
	if item != "":
		return _bring(s, want.filter(func(i): return Supply.ammo_kind(s.types[i]) == item), "econ_put")
	var first := _nearest(s, want)
	if Supply.kind(s.types[first]) == "energy":
		var racks := range(s.types.size()).filter(func(i): return Supply.battery_ready(s, i))
		var need := mini(Defs.CARRY_LOADS, want.filter(func(i): return Supply.kind(s.types[i]) == "energy").size())
		return _go(s, racks, "take_cell", func(): return int(_me().get("carry", 0)) >= need)
	var k := Supply.ammo_kind(s.types[first])
	var holds := range(s.types.size()).filter(func(i): return Storage.current.can_pick_up(s, i) == k)
	var room := 0
	for i in want:
		room += Supply.ammo_room(s, i) if Supply.ammo_kind(s.types[i]) == k else 0
	var full := minf(minf(room, Storage.current.count(s, k)), Items.per_hand(k) * (1 if "--one-load" in OS.get_cmdline_user_args() else Defs.CARRY_LOADS))
	return _go(s, holds, "econ_take", func(): return float(_me().get("item", {}).get("n", 0.0)) >= full - 0.01)


func _me() -> Dictionary:
	return arena.crew.get(multiplayer.get_unique_id(), {})


## Parts to feed this round: not served yet, and only what the ship can give.
func _wanting(s: Node) -> Array:
	return range(s.types.size()).filter(func(i):
		if s.store_max[i] <= 0.0 or s.hp[i] <= 0.0 or _served.has(i):
			return false
		var k := Supply.ammo_kind(s.types[i])
		return Supply.kind(s.types[i]) == "energy" or k != "" and (Storage.current.count(s, k) > 0 or _me().get("item", {}).get("kind", "") == k))


func _nearest(s: Node, list: Array) -> int:
	var here: Vector3i = Interior.tile_of(arena.controller._walk_pos)
	var best := -1
	var best_n := 9999
	for i in list:
		var to := _stand_tile(s, i)
		var n := _route(s, here, to).size()
		if n < best_n and (n > 0 or to == here):
			best_n = n
			best = i
	return best


func _bring(s: Node, list: Array, what: String) -> Dictionary:
	var i := _nearest(s, list)
	if i < 0:
		_served.clear()
		_fed = false
		return {}
	var had := _in_hand()
	return _go(s, [i], what, func(): return _in_hand() < had)


func _in_hand() -> float:
	return float(_me().get("carry", 0)) + float(_me().get("item", {}).get("n", 0.0))


func _go(s: Node, list: Array, what: String, done: Callable) -> Dictionary:
	var i := _nearest(s, list)
	return {} if i < 0 else {"kind": "feed", "do": what, "tile": _stand_tile(s, i), "module": i, "done": done}


func _finish() -> void:
	var mins := (_t - _began) / 60.0
	print("FEED WALK %s: %.1f loads a minute (%s), %d stuck, %d failed" % [Net.settings.get("my_ship", ""), (_loads.battery + _loads.shell + _loads.rocket) / mins, _loads, _stats.stuck, _stats.failed])
	super()


func _shot(_tag: String) -> void:
	pass   # numbers only
