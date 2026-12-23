extends Node
## Respawning in a fight the bots really fight (vision, 23 Dec): nothing here
## marks a ship as fighting, hurts anyone or moves the line on.
##   --offline --bots=1 --scenario=1 --my-ship=Vanguard --enemy-ship=Vanguard --respawn-film=fight:DIR
## You run (are put) to the part that was hit last, as a repairer would, until
## a hit kills you; stills of the death, the wait, the wake.
## On a LAN: the host adds --respawn-film=host, the client --respawn-film=client:DIR.
## The host takes the client aboard its own ship; once the ships fight, both
## die (that is staged) and the client shoots its own screen.

const Interior := preload("res://scripts/interior/interior.gd")

var arena: Node
var _mode := ""
var _dir := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--respawn-film="):
			var v := a.trim_prefix("--respawn-film=").split(":", true, 1)
			_mode = v[0]
			_dir = v[1] if v.size() > 1 else ""
	if arena.controller.respawn_picker != null:
		RenderingServer.set_deferred("render_loop_enabled", false)
	match _mode:
		"fight": _fight()
		"lost": _lost()
		"host": _host()
		"client": _client()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	# Drawn only for the stills: a software-drawn game runs far below real time.
	RenderingServer.render_loop_enabled = true
	for k in 4:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	RenderingServer.render_loop_enabled = false


func _me() -> Dictionary:
	return arena.crew.get(multiplayer.get_unique_id(), {})


func _say(t: String) -> void:
	print("[film] %.1f s  %s" % [Defs.game_time(), t])


func _plate() -> String:
	if arena.controller.respawn_picker == null:
		return "(headless)"
	var p: Dictionary = arena.controller.respawn_picker.plate_state(arena, multiplayer.get_unique_id())
	return "%s | %s | %d s | %s | %s" % [p.title, p.line, p.secs, p.chips, p.other]


func _own() -> Node:
	var c := _me()
	return arena.ships.get(int(c.get("walk", 0)) if int(c.get("walk", 0)) != 0 else int(c.get("ship", 0)))


## On foot to the working or broken part hit last.
func _to_the_damage(peer: int, s: Node) -> void:
	var best := -1
	for i in s.types.size():
		if not s.ghost[i] and Interior.tiles(s).has(s.cells[i]) and (best < 0 or s.hit_time[i] > s.hit_time[best]):
			best = i
	if best >= 0 and int(arena.crew[peer].get("dead", 0.0)) == 0:
		arena._put_on_foot(peer, s.ship_id, Interior.tile_center(s.cells[best]))
		arena._sync_crew.rpc(arena.crew)


func _fight() -> void:
	await _wait(3.0)
	var s := _own()
	var t := 0.0
	while float(_me().get("dead", 0.0)) <= 0.0 and t < 150.0 and is_instance_valid(s) and s.alive:
		_to_the_damage(1, s)
		await _wait(1.0)
		t += 1.0
	if float(_me().get("dead", 0.0)) <= 0.0 or not is_instance_valid(s) or not s.alive:
		_say("no death to film: hp %s, ship %s" % [_me().get("hp"), "lost" if not is_instance_valid(s) or not s.alive else "flies on"])
		get_tree().quit(1)
		return
	_say("died: %s, in a fight: %s" % [_me().get("cause", ""), Respawn.fighting(arena, s)])
	await _wait(1.0)
	await _still("1_death")
	_say(_plate())
	await _wait(8.0)
	await _still("2_waiting")
	_say(_plate())
	var shot := false
	while float(_me().get("dead", 0.0)) > 0.0 and t < 260.0:
		await _wait(0.5)
		t += 0.5
		var eta: float = float(_me().get("rs", {}).get("eta", 99.0))
		if not shot and eta < 4.0:
			shot = true
			await _still("3_nearly")
			_say(_plate())
	await _wait(1.6)
	await _still("4_awake")
	_say("awake on foot in the %s of ship %d, in a fight: %s" % [Interior.room_here(_own(), arena.avatar_pos[1][1]) if _own() else "?", int(_me().get("walk", 0)), _own() != null and Respawn.fighting(arena, _own())])
	get_tree().quit(0)


## The words for a ship whose medbay broke off (staged; the waits are the
## game's): --offline --test-mode --no-enemies --scenario=1 --my-ship=Vanguard --respawn-film=lost:DIR
func _lost() -> void:
	await _wait(3.0)
	var s := _own()
	for i in s.types.size():
		if Defs.family(s.types[i]) in Respawn.STATIONS:
			s._destroy_part.rpc(i)
	arena._kill(1, "fire")
	arena._sync_crew.rpc(arena.crew)
	for k in 30:   # a fight, by the last hit from a foe
		s.set_meta("foe_hit_t", Defs.game_time())
		await _wait(0.2)
	await _still("1_medbay_lost")
	_say(_plate())
	s.set_meta("foe_hit_t", -100.0)
	s.set_meta("last_fire", -100.0)
	await _wait(3.0)
	await _still("2_bridge_plate")
	_say(_plate())
	while float(_me().get("dead", 0.0)) > 0.0:
		await _wait(0.5)
	await _wait(1.6)
	await _still("3_woke_at_the_bridge")
	_say("awake in %s" % Interior.room_here(_own(), arena.avatar_pos[1][1]))
	get_tree().quit(0)


func _host() -> void:
	var peer := 0
	while peer == 0:
		await _wait(0.5)
		for p in arena.crew:
			if p != 1 and p > 0 and not arena.crew[p].get("covered", false):
				peer = p
	await _wait(3.0)
	var s := _own()
	arena.crew[peer].team = s.team
	arena._put_on_foot(peer, s.ship_id, Interior.open_spot(s, Interior.seat_tile(s, "helm"), Interior.tile_center(Interior.seat_tile(s, "helm"))))
	arena._sync_crew.rpc(arena.crew)
	var t := 0.0
	while not Respawn.fighting(arena, s) and t < 60.0:
		await _wait(0.5)
		t += 0.5
	_say("host: in a fight after %.0f s: %s" % [t, Respawn.fighting(arena, s)])
	arena._kill(1, "room_hit")
	await _wait(1.0)
	arena._kill(peer, "fire")
	arena._sync_crew.rpc(arena.crew)
	await _wait(120.0)
	get_tree().quit(0)


func _client() -> void:
	while float(_me().get("dead", 0.0)) <= 0.0 or not _me().has("rs"):
		await _wait(0.2)
	var me := multiplayer.get_unique_id()
	await _wait(5.0)
	for k in 3:
		await _still("client_%d" % k)
		_say("client %d: %s" % [me, _plate()])
		if k == 0:
			arena.controller.respawn_picker.open = true
			await _wait(0.5)
			await _still("client_places")
			arena.controller.respawn_picker.open = false
		await _wait(6.0)
	while float(_me().get("dead", 0.0)) > 0.0:
		await _wait(0.5)
	await _wait(1.6)
	await _still("client_awake")
	_say("client awake, walk %d" % int(_me().get("walk", 0)))
	get_tree().quit(0)
