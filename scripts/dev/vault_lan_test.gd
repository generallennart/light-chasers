extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: the shutters over an Outpost's vault (VaultLid). An enemy frigate comes
## to 500 m and leaves again; a guest near the base sees the frames lie down with the
## bars across, and stand up again 20 s later. tools/vault_lan.sh:
##   host:   --host --galaxy --seed=3 --bots=0 --vault-lan=host
##   client: --play --vault-lan=client   (told nothing about it)


func _ready() -> void:
	host = "--vault-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _end(why: String) -> void:
	print("VAULT %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	await _wait(6.0 if host else 0.5)   # the client leaves first
	get_tree().quit(0 if why == "" else 1)


func _base() -> Node:
	var c: Dictionary = arena.crew.get(multiplayer.get_unique_id() if not host else _other(), {})
	for s in arena.ships.values():
		if s.alive and BattleStations.has(s) and s.team == c.get("team", -1):
			return s
	return null


func _lid(b: Node) -> VaultLid:
	return b.find_child("VaultLid", true, false)


func _host() -> void:
	if not await _until(func(): return _other() != 0 and _base() != null, 80.0):
		await _end("nobody joined, or there is no Outpost")
		return
	var b := _base()
	await _wait(14.0)   # a slow machine is still loading: it must see the vault open first
	var foe: Node = arena.ships[arena.spawn_design(1 - b.team, "Vanguard", b.global_position + Vector3(0, 500, 0), 0.0, 0, {}, arena.galaxy.ship_system(b))]
	if not await _until(func(): return _lid(b).shut == 2.0, 8.0):
		await _end("the host's own lid stays open")
		return
	await _wait(3.0)
	foe.global_position = b.global_position + Vector3(0, 5000, 0)
	foe.velocity = Vector3.ZERO
	if await _until(func(): return _lid(b).shut < 2.0, 15.0):
		await _end("open again before 20 s are over")
		return
	if not await _until(func(): return _lid(b).shut == 0.0, 14.0):
		await _end("never opens again")
		return
	await _wait(4.0)
	await _end("")


func _client() -> void:
	if not await _until(func(): return _base() != null and _lid(_base()) != null, 80.0):
		await _end("no Outpost with a lid here")
		return
	var b := _base()
	if _lid(b).shut != 0.0:
		await _end("shut from the start")
		return
	if not await _until(func(): return _lid(b).shut == 2.0, 60.0):
		await _end("the vault never shuts here (told: %s)" % BattleStations.told(b))
		return
	var v: Vector3 = b.global_transform * b.cell_pos(Array(b.types).find("vault"))
	var part: int = b.raycast_module(v + b.global_basis.y * 60.0, v)   # a sight from above meets the lid
	if part < 0 or b.types[part] != "vault" or b.last_ray_lid == Vector3.INF:
		await _end("a sight from above meets part %d, lid %s" % [part, b.last_ray_lid])
		return
	if not await _until(func(): return _lid(b).shut == 0.0, 45.0):
		await _end("the vault never opens here")
		return
	await _end("")
