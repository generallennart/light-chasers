extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: a bot of the enemy's boards the second player's ship (BotBoard);
## they see it fly, land and shoot, and kill it. tools/board_lan.sh runs both:
##   host:   --host --scenario=0 --bots=0 --board-lan=host
##   client: --play --board-lan=client


func _ready() -> void:
	name = "BoardLan"
	host = "--board-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _end(why: String) -> void:
	print("BOARDLAN %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	await _wait(6.0 if host else 0.5)   # the client leaves first
	get_tree().quit(0 if why == "" else 1)


func _spawn(team: int, design: String, pos: Vector3) -> Node:
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": team, "design": design, "design_data": DesignLib.get_design(design), "slot": -1, "pos": pos, "yaw": 0.0})
	return arena.ships[id]


func _boarder() -> int:
	for p in arena.crew:
		if arena.crew[p].has("bot") and float(arena.crew[p].dead) <= 0.0:
			return p
	return 0


func _host() -> void:
	if not await _until(func(): return _other() != 0, 80.0):
		await _end("nobody joined")
		return
	await _wait(2.0)
	var pal := _other()
	var team: int = arena.crew[pal].team
	var b := _spawn(team, "Ranger", Vector3(0, 900, 0))
	var a := _spawn(1 - team, "Wasp", Vector3(0, 900, -120))
	for i in b.types.size():
		if Defs.family(b.types[i]) == "shield":
			b.damage_module(i, b.hp[i], 0.0, arena)
	arena._put_in_seat(pal, b.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)   # the client looks at the gunner still at its gun
	BotBoard.HITS = 1.0   # no dice: a boarder who missed twice failed the guard now and then
	var bay: int = a.types.find("pod")
	var id := BotBoard.make(arena, a, "gun1")
	arena.bot_minds[id]["on"] = b.ship_id
	arena._launch(id, arena.crew[id], a, bay, (b.global_position - a.global_position).normalized())
	if not await _until(func(): return arena.avatar_pos.has(id), 10.0):
		await _end("the pod does not land: %s" % arena.crew.get(id))
		return
	await _wait(1.0)
	arena._put_on_foot(pal, b.ship_id, arena.avatar_pos[id][1])
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return not arena.crew.has(id), 15.0):
		await _end("the client does not kill it: %s" % arena.crew.get(id))
		return
	if not "gun1" in a.drones_down or float(arena.crew[pal].hp) >= Defs.CREW_HP:
		await _end("dead, but its station is not empty (%s) or it never hit (%s)" % [a.drones_down, arena.crew[pal].hp])
		return
	await _end("")


func _client() -> void:
	var me := multiplayer.get_unique_id()
	if not await _until(func(): return _boarder() != 0, 90.0):
		await _end("I never hear of a boarder")
		return
	var id := _boarder()
	var c: Dictionary = arena.crew[id]
	var a = arena.ships.get(c.bot[0])
	if a == null or not BotBoard.away(arena, a, "gun1") or arena.bot_at(a, "gun1"):
		await _end("its gun still looks manned to me")
		return
	if not await _until(func(): return arena.crew.get(id, {}).get("walk", 0) == arena.crew[me].ship and arena.avatar_pos.has(id), 15.0):
		await _end("I do not see it aboard my ship")
		return
	print("BOARDLAN the client sees it aboard")
	var from: Vector3 = arena.avatar_pos[id][1]
	if not await _until(func(): return arena.crew[me].walk != 0, 10.0):
		await _end("I am not on my feet")
		return
	await _wait(1.6)
	var fire: Dictionary = arena.under_fire()
	if fire.get("id", 0) != id or not fire.bot or fire.seated:
		await _end("it shoots at me and nobody tells: %s" % fire)
		return
	var went: bool = not arena.avatar_pos.has(id) or (arena.avatar_pos[id][1] as Vector3).distance_to(from) > 0.0 or float(arena.crew[me].hp) < Defs.CREW_HP
	for k in 20:
		if not arena.crew.has(id) or float(arena.crew[id].dead) > 0.0:
			break
		arena.shoot_crew.rpc_id(1, id)
		await _wait(0.4)
	if not await _until(func(): return not arena.crew.has(id), 3.0) or arena.avatar_pos.has(id) and not await _until(func(): return not arena.avatar_pos.has(id), 2.0):
		await _end("I shot it and still see it")
		return
	if not went:
		await _end("it stood there and did nothing")
		return
	await _end("")
