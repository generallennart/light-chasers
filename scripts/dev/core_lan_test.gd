extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: a guest hears from the host which Cores stand in the ship they walk in, and
## in no other (MatchRules.lying_in). tools/core_lan.sh:
##   host:   --host --galaxy --seed=3 --bots=0 --core-lan=host   (moves the guest about)
##   client: --play --core-lan=client


func _ready() -> void:
	host = "--core-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _end(why: String) -> void:
	print("CORE %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	await _wait(6.0 if host else 0.5)
	get_tree().quit(0 if why == "" else 1)


func _put(s: Node) -> void:
	arena._put_on_foot(_other(), s.ship_id, ShipInterior.tile_center(CoreLook.room_of(s)))
	arena._sync_crew(arena.crew)


func _host() -> void:
	if not await _until(func(): return _other() != 0 and arena.match_rules.home_base(1) != null, 80.0):
		await _end("nobody joined")
		return
	await _wait(14.0)   # a slow machine is still loading
	var team := int(arena.crew[_other()].team)
	_put(arena.match_rules.home_base(team))
	await _wait(8.0)
	_put(arena.match_rules.home_base(1 - team))
	await _wait(8.0)
	await _end("")


func _client() -> void:
	if not await _until(func(): return arena.match_rules != null and arena.match_rules.home_base(1) != null and int(arena.crew.get(multiplayer.get_unique_id(), {}).get("team", -1)) >= 0, 80.0):
		await _end("no match here")
		return
	var r: Node = arena.match_rules
	var team := int(arena.crew[multiplayer.get_unique_id()].team)
	var mine: Node = r.home_base(team)
	var theirs: Node = r.home_base(1 - team)
	if not r.lying_in(theirs.ship_id).is_empty():
		await _end("told of the enemy's vault from afar")
		return
	if not await _until(func(): return r.lying_in(mine.ship_id) == [team], 40.0):
		await _end("in my vault, not told of my Core: %s" % [r.aboard])
		return
	if not r.lying_in(theirs.ship_id).is_empty():
		await _end("told of the enemy's vault while in mine")
		return
	if not await _until(func(): return r.lying_in(theirs.ship_id) == [1 - team], 20.0):
		await _end("in the enemy's vault, not told: %s" % [r.aboard])
		return
	if str(r.cores_for(team)[1 - team].state) != "vault":
		await _end("the map says more than before: %s" % r.cores_for(team)[1 - team].state)
		return
	await _end("")
