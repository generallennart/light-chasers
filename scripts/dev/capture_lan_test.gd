extends Node
## LAN guard: a ship taken by boarders changes hands on host and client alike.
##   host:   --host --scenario=0 --bots=0 --capture-lan=host
##   client: --play --capture-lan=client      (tools/capture_lan.sh runs both)
## The client's player takes the host's ship: first a waking owner stops the
## take, then it runs through. Both sides print CAPTURE PASS or FAIL.

const Interior := preload("res://scripts/interior/interior.gd")

var arena: Node
var host := false


func _ready() -> void:
	host = "--capture-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _until(what: Callable, secs: float) -> bool:
	var t := 0.0
	while not what.call():
		if t > secs:
			return false
		await _wait(0.1)
		t += 0.1
	return true


func _end(why: String) -> void:
	print("CAPTURE %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	await _wait(3.0)   # the other side reads the last state first
	get_tree().quit(0 if why == "" else 1)


func _other() -> int:
	for p in arena.crew:
		if p != 1:
			return p
	return 0


func _host() -> void:
	if not await _until(func(): return _other() != 0 and arena.crew[1].ship != 0 and arena.crew[_other()].ship != 0, 60.0):
		await _end("nobody joined")
		return
	await _wait(3.0)
	var foe := _other()
	var s = arena.ships[arena.crew[1].ship]
	var id: int = s.ship_id
	if arena.crew[foe].team == s.team:
		await _end("the client is on the host's team")
		return
	# Only the take is tested: the host's own player is dead and waits.
	arena._kill(1, "shot:%d" % foe)
	arena._sync_crew.rpc(arena.crew)
	arena._put_on_foot(foe, id, Interior.tile_center(Interior.seat_tile(s, "helm")))
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return arena._captures.has(foe), 15.0):
		await _end("the client's take did not start")
		return
	await _wait(4.0)
	Respawn.wake(arena, 1, s)
	if not await _until(func(): return not arena._captures.has(foe), 2.0):
		await _end("a waking owner did not stop the take")
		return
	await _wait(1.0)
	arena._kill(1, "shot:%d" % foe)
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return s.team == arena.crew[foe].team, Defs.CAPTURE_HOLD + 12.0):
		await _end("the ship did not change hands")
		return
	await _wait(1.0)
	if arena.crew[1].get("rs", {}).get("to", 0) == id:
		await _end("the old crew still waits for the taken ship")
		return
	await _end("")


func _client() -> void:
	var me := multiplayer.get_unique_id()
	if not await _until(func(): return arena.crew.has(me) and arena.crew[me].get("walk", 0) != 0 and arena.ships.has(arena.crew[me].walk) and arena.ships[arena.crew[me].walk].team != arena.crew[me].team, 80.0):
		await _end("never came aboard the host's ship")
		return
	var id: int = arena.crew[me].walk
	var mine: int = arena.crew[me].team
	var stopped := [0]
	var was := [false]
	var pressed := [-1000]
	# Press F whenever no take runs, as a player would.
	var ok: bool = await _until(func():
		var on: bool = arena.crew[me].has("capture")
		if was[0] and not on:
			stopped[0] += 1
		was[0] = on
		if arena.ships[id].team != mine and not on and Time.get_ticks_msec() - pressed[0] > 500:
			pressed[0] = Time.get_ticks_msec()
			arena.request_sit.rpc_id(1)
		return arena.ships[id].team == mine, 70.0)
	if not ok:
		await _end("the ship is not mine here")
		return
	await _wait(1.0)
	if arena.crew[me].ship != id or arena.crew[me].seat != "helm":
		await _end("I am not in its cockpit")
		return
	if stopped[0] < 1:
		await _end("never saw the take stop when the owner woke")
		return
	await _end("")
