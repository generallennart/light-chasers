extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: the ship the second player is aboard is changed (Refit.swap). They
## stay where they are, every value of it is the same for them, and at no frame
## they have no ship. tools/refit_lan.sh runs both:
##   host:   --host --scenario=0 --bots=0 --refit-lan=host
##   client: --play --refit-lan=client

const LIVE := ["net_p", "net_q", "_prev_pos", "_carry", "velocity", "net_dirty", "_bearing_t", "air_dt",
	"cooldown", "store", "charges", "online", "oxygen", "air", "helm_empty_for", "fuel", "reactor_store", "seat_part", "battle_left",
	"manned_seats", "helm_manned"]   # move on by themselves between two looks

var _gone := 0
var _frames := 0
var _worst := 0.0


func _ready() -> void:
	name = "RefitLan"
	host = "--refit-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _end(why: String) -> void:
	print("REFITLAN %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	await _wait(6.0 if host else 0.5)   # the client leaves first
	get_tree().quit(0 if why == "" else 1)


@rpc("authority", "reliable")
func _look(id: int) -> void:
	_watch = id


@rpc("any_peer", "reliable")
func _seen() -> void:
	_ready_there = true


var _watch := 0
var _seen_last := 0
var _ready_there := false


func _host() -> void:
	if not await _until(func(): return _other() != 0, 80.0):
		await _end("nobody joined")
		return
	await _wait(2.0)
	var pal := _other()
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": arena.crew[pal].team, "design": "Vanguard", "design_data": DesignLib.get_design("Vanguard"), "slot": -1, "pos": Vector3(0, 2500, 0), "yaw": 0.6})
	var s: Node = arena.ships[id]
	arena._put_in_seat(pal, id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	for i in s.types.size():
		if i % 4 == 1:
			s.damage_module(i, s.max_hp[i] * 0.4, 0.0, arena)
	var gun: int = s.seat_of.find("gun2")
	s.damage_module(gun, 9999.0, 0.0, arena)
	await _wait(2.0)
	for round in 3:
		if round == 1 and arena.crew.has(pal):   # on foot
			arena._put_on_foot(pal, id, ShipInterior.tile_center(ShipInterior.tiles(s).keys().filter(func(q): return ShipInterior.walkable(s, q))[4]))
			arena._sync_crew.rpc(arena.crew)
			await _wait(1.0)
		_ready_there = false
		_look.rpc(id)
		if not await _until(func(): return _ready_there, 10.0):
			await _end("the client did not look at it")
			return
		await _wait(0.5)
		s = Refit.swap(arena, id, s.design.duplicate(true))
		await _wait(1.0)
		if arena.crew.get(pal, {}).get("walk" if round > 0 else "ship", 0) != id:
			await _end("the friend is no longer aboard: %s" % [arena.crew.get(pal)])
			return
		await _wait(3.0)
	Refit.swap(arena, id, DesignLib.get_design("Citadel").duplicate(true))   # another drawing: its doors, on both sides
	var wrong := _doors_wrong(arena.ships[id])
	await _wait(5.0)
	await _end(wrong)


## The doors of the drawing, each with a state, and a way to every room.
func _doors_wrong(s: Node) -> String:
	var plan := Doorways.of_design(s.design)
	var want: Dictionary = ShipInterior.default_doors(s)
	if s.door_set.size() != plan.size() or not s.door_set.has_all(plan) or s.doors.size() != want.size() or not s.doors.has_all(want.keys()):
		return "doors: %d of %d in the drawing, %d of %d with a state" % [s.door_set.size(), plan.size(), s.doors.size(), want.size()]
	var floor: Array = ShipInterior.tiles(s).keys().filter(func(t): return ShipInterior.walkable(s, t))
	var go: int = ShipInterior.reachable(s, floor[0]).size()
	print("REFITLAN changed into a Citadel: %d doors, %d of %d tiles to walk" % [plan.size(), go, floor.size()])
	return "" if go == floor.size() else "%d of %d tiles can be walked to" % [go, floor.size()]


func _process(delta: float) -> void:
	if host or _watch == 0:
		return
	_frames += 1
	_worst = maxf(_worst, delta)
	if not arena.ships.has(_watch):
		_gone += 1


func _vals(s: Node) -> Dictionary:
	var out := {}
	for list: Array in [Refit.DRAWN, Refit.EACH_PART, Refit.PART_KEYS, Refit.ONE_PART, Refit.EACH_SHIELD, Refit.TILES, Refit.SAME]:
		for v: String in list:
			if not v in LIVE:
				out[v] = var_to_str(s.get(v))
	return out


func _client() -> void:
	var me := multiplayer.get_unique_id()
	for round in 3:
		if not await _until(func(): return _watch != 0 and arena.ships.has(_watch), 90.0):
			await _end("round %d: no ship to look at" % round)
			return
		await _wait(0.3)
		var old: Node = arena.ships[_watch]
		var old_id := old.get_instance_id()
		var before := _vals(old)
		var at: Vector3 = old.position
		var c: Dictionary = arena.crew[me].duplicate()
		_seen.rpc_id(1)
		_worst = 0.0
		if not await _until(func(): return arena.ships.has(_watch) and arena.ships[_watch].get_instance_id() != old_id, 10.0):
			await _end("round %d: my ship never came back changed" % round)
			return
		var now := _vals(arena.ships[_watch])
		var bad := []
		for v: String in before:
			if before[v] != now[v]:
				if v == "design":
					var o: Dictionary = str_to_var(before[v])
					var w: Dictionary = str_to_var(now[v])
					for k in o.merged(w):
						if k != "cells" and var_to_str(o.get(k)) != var_to_str(w.get(k)):
							bad.append("design %s: %s / %s" % [k, o.get(k), w.get(k)])
					for i in o.cells.size():
						if o.cells[i] != w.cells[i]:
							bad.append("design part %d: %s / %s" % [i, o.cells[i], w.cells[i]])
					continue
				bad.append("%s was %s, is %s" % [v, before[v].left(140), now[v].left(140)])
		await _wait(2.0)
		now = _vals(arena.ships[_watch])
		for v: String in before:
			if before[v] != now[v]:
				bad.append("2 s later %s was %s, is %s" % [v, before[v].left(140), now[v].left(140)])
		var d: Dictionary = arena.crew[me]
		if [c.ship, c.seat, c.walk] != [d.ship, d.seat, d.walk]:
			bad.append("I was at %s, now %s" % [[c.ship, c.seat, c.walk], [d.ship, d.seat, d.walk]])
		if arena.ships[_watch].position.distance_to(at) > 5.0:
			bad.append("it stands %.0f m away" % arena.ships[_watch].position.distance_to(at))
		print("REFITLAN round %d: %d frames without a ship, longest frame %.0f ms" % [round, _gone, _worst * 1000.0])
		_seen_last = _watch
		_watch = 0
		if _gone > 0:
			bad.append("%d frames without a ship" % _gone)
		if not bad.is_empty():
			await _end("round %d:\n  " % round + "\n  ".join(bad))
			return
	var was: int = arena.ships[_seen_last].cells.size() if arena.ships.has(_seen_last) else 0
	if not await _until(func(): return arena.ships.has(_seen_last) and arena.ships[_seen_last].cells.size() != was, 15.0):
		await _end("the other drawing never came")
		return
	await _wait(1.5)
	await _end(_doors_wrong(arena.ships[_seen_last]))
