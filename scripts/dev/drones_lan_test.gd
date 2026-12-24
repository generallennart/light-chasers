extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: a guard and a fighting drone out of the host's bays, as the
## second player sees them, and shot at with that player's gun (vision 24 Dec).
## tools/drones_lan.sh runs both sides; each prints DRONES PASS or FAIL.
##   host:   --host --scenario=0 --bots=0 --drones-lan=host
##   client: --play --drones-lan=client

var _a: Node             # the host's ship with the bays
var _b: Node             # the client's
var _gap := {}           # kind -> every distance between host and here, m
var _bolts := {}         # my reading of the client's bolts: id -> closest m to a drone


func _ready() -> void:
	name = "DronesLan"
	host = "--drones-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _end(why: String) -> void:
	print("DRONES %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	# The client goes first: when the host leaves, the match and this test go
	# with it, and nobody would be there to quit.
	await _wait(6.0 if host else 0.5)
	get_tree().quit(0 if why == "" else 1)


## Where the host has its drones right now; compared with what is here.
@rpc("authority", "unreliable")
func here_now(id: int, at: Dictionary) -> void:
	var s = arena.ships.get(id)
	if s == null:
		return
	for i in at:
		if s.house_drones.has(i):
			var kind: String = s.house_drones[i].kind
			var d: float = OutDrones.world(s, s.house_drones[i]).distance_to(at[i])
			if not _gap.has(kind):
				_gap[kind] = []
			_gap[kind].append(d)


func _spawn(team: int, design: String, pos: Vector3, yaw: float) -> Node:
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": team, "design": design, "design_data": DesignLib.get_design(design), "slot": -1, "pos": pos, "yaw": yaw})
	return arena.ships[id]


const HOLD_AFTER := 25.0
var _bolts_for := ""   # the kind of drone whose turn it is
var _since := 0.0
var _held := {}        # bay -> where it stands still


func _physics_process(_d: float) -> void:
	if not host or _a == null or _b == null or not is_instance_valid(_a) or not is_instance_valid(_b):
		return
	_a.fuel = 100.0
	_b.fuel = 100.0
	_b.reactor_store = maxf(_b.reactor_store, 3.0)
	for i in mini(_b.store.size(), _b.store_max.size()):   # nor may the gun run dry: three misses and the test hung
		_b.store[i] = _b.store_max[i]
	for i in _b.hp.size():   # the drone must not shoot the gun away meanwhile
		_b.hp[i] = Defs.MODULES[_b.types[i]].hp
	# Nor may luck decide: it dodges, and one run in three the few shots of that
	# time all missed (24 Dec). So after HOLD_AFTER s of flight it stands still, at
	# the next place the gun can turn to:
	# what counts is that a shot aimed at where the other player sees it does harm.
	for i in _a.house_drones:
		var d: Dictionary = _a.house_drones[i]
		if _bolts_for == d.kind and Defs.game_time() - _since > HOLD_AFTER:
			var to: Vector3 = OutDrones.world(_a, d) - _b.global_transform * _b.cell_pos(_gun(_b))
			if not _held.has(i) and to.length() > 20.0 and Gunnery.can_bear(_b, _gun(_b), to.normalized()) == "":
				_held[i] = d.at
			d.at = _held.get(i, d.at)
	var at := {}
	for i in _a.house_drones:
		at[i] = OutDrones.world(_a, _a.house_drones[i])
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if p.owner == _b.ship_id:
			for i in at:
				_bolts[id] = minf(_bolts.get(id, INF), Geometry3D.get_closest_point_to_segment(at[i], p.pos, p.pos + p.vel / 60.0).distance_to(at[i]))
	here_now.rpc(_a.ship_id, at)


func _gun(s: Node) -> int:
	var gun: int = Array(s.seat_of).find("gun1")
	while not Defs.MODULES[s.types[gun]].has("weapon"):
		gun = Array(s.seat_of).find("gun1", gun + 1)
	return gun


func _host() -> void:
	if not await _until(func(): return _other() != 0 and arena.crew[1].ship != 0 and arena.crew[_other()].ship != 0, 60.0):
		await _end("nobody joined")
		return
	await _wait(3.0)
	load("res://scripts/dev/drone_shots.gd").swap_bays("Vanguard", ["drones_guard", "drones_fight"])
	var pal := _other()
	arena.crew[pal].team = 1 - int(arena.crew[1].team)
	_a = _spawn(arena.crew[1].team, "Vanguard", Vector3(0, 6000, 0), 0.0)
	_b = _spawn(arena.crew[pal].team, "Ranger", Vector3(0, 6000, 170), 0.0)
	for i in _a.types.size():   # the bays need its Command Points
		if Defs.MODULES[_a.types[i]].has("weapon"):
			_a.hp[i] = 0.0
	arena._put_in_seat(1, _a.ship_id, "helm")
	arena._put_in_seat(pal, _b.ship_id, "gun1")
	arena.crew[pal].race = "human"
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	_a.target_id = _b.ship_id
	for t in ["drones_guard", "drones_fight"]:
		var bay: int = _a.types.find(t)
		if not BayDrones.start(arena, _a, bay):
			await _end("%s does not start" % t)
			return
	for kind in ["fight", "guard"]:
		_bolts.clear()
		_bolts_for = kind
		_since = Defs.game_time()
		var out: bool = await _until(func(): return not _a.house_drones.values().any(func(d): return d.kind == kind), 75.0)
		var near := _bolts.values()
		near.sort()
		print("DRONES %s: %d bolts of the client, closest %s m" % [kind, near.size(), near.slice(0, 6).map(func(x): return snappedf(x, 0.1))])
		if not out:
			await _end("the client did not shoot the %s drone down (%s)" % [kind, _a.house_drones])
			return
		print("DRONES the client shot down my %s drone" % kind)
	await _end("" if _a.drone_rack.values() == [2, 2] else "racks %s" % [_a.drone_rack])


func _client() -> void:
	var me := multiplayer.get_unique_id()
	var find := func():
		for id in arena.ships:
			if arena.ships[id].house_drones.size() == 2:
				return arena.ships[id]
		return null
	if not await _until(func(): return find.call() != null, 90.0):
		await _end("I never see two drones")
		return
	_a = find.call()
	_b = arena.ships[arena.crew[me].ship]
	OutDrones.look(_a)
	if _a.get_meta("out_figs", {}).size() != 2:
		await _end("no bodies are drawn here for them (%s)" % _a.get_meta("out_figs", {}))
		return
	await _wait(1.0)
	var w: Dictionary = Defs.WEAPONS[load("res://scripts/combat/bot.gd")._weapon_for(_b, "gun1")]
	var gun := _gun(_b)
	var volley := 0
	for kind in ["fight", "guard"]:
		var bay := -1
		for i in _a.house_drones:
			if _a.house_drones[i].kind == kind:
				bay = i
		if bay < 0:
			await _end("the %s drone is gone before I shot at it" % kind)
			return
		var full: float = _a.house_drones[bay].hp
		var low := full
		var free := false
		var bears := 0.0
		var t := 0.0
		var from: Vector3 = OutDrones.world(_a, _a.house_drones[bay])
		var far := 0.0
		while _a.house_drones.has(bay) and t < 70.0:
			var d: Dictionary = _a.house_drones[bay]
			OutDrones.look(_a)
			low = minf(low, d.hp)
			free = free or d.get("free", false)
			far = maxf(far, OutDrones.world(_a, d).distance_to(from))
			# From the gun, as a player's sight does.
			var muzzle: Vector3 = _b.global_transform * _b.cell_pos(gun)
			var to: Vector3 = OutDrones.meet(_a, bay, _b, muzzle, Clarity.speed(w)) - muzzle
			if Gunnery.can_bear(_b, gun, to.normalized()) == "":
				bears += 0.05
			if fmod(t, 0.5) < 0.05:
				volley += 1
			arena.submit_input.rpc_id(1, _b.ship_id, "gun1", {"aim": to.normalized(), "volley": volley, "tractor": 0.0, "reel": 0.0})
			await _wait(0.05)
			t += 0.05
		var g: Array = _gap.get(kind, [])
		if g.size() < 20:
			await _end("the host told me too rarely where the %s drone is" % kind)
			return
		g.sort()
		var most: float = g[int(g.size() * 0.95)]
		print("DRONES %s: it moved %.0f m here, left its ship %s, health %.0f to %.0f as I saw it, down after %.0f s (my gun bore on it for %.0f s); host and here %.1f m apart in the middle, under %.1f m for 95 %% of the time, %.1f m at most" % [kind, far, free, full, low, t, bears, g[g.size() / 2], most, g[-1]])
		if _a.house_drones.has(bay):
			await _end("I could not hit the %s drone" % kind)
			return
		OutDrones.look(_a)
		if _a.get_meta("out_figs", {}).has(bay):
			await _end("its body stays here after it is gone")
			return
		if kind == "fight" and not free:
			await _end("the fighting drone never left its ship here")
			return
		if most > 8.0:
			await _end("the %s drone is elsewhere than on the host (%.1f m)" % [kind, most])
			return
	await _end("")
