extends Node
## Dev: stills of mines (Mines, MineArt) from the pilot's seat.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading --my-ship=X
##      --enemy-ship=Y --mine-shots=DIR
## Enemy mines ahead at 380, 250, 110 and 45 m, then our own behind us.

var arena: Node
var _dir := ""
var _me: Node
var _fly := Vector3.ZERO


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mine-shots="):
			_dir = a.trim_prefix("--mine-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _physics_process(_d: float) -> void:
	if is_instance_valid(_me) and _me.alive:
		_me.velocity = _fly


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("[mines] %s: %s | %s" % [n, arena.controller._incoming.text.replace("\n", " / "), Mines.line(arena, _me)])


func _go() -> void:
	while _me == null:
		await get_tree().process_frame
		_me = arena.ships.get(arena._aboard())
	await _wait(4.0)
	var ahead: Vector3 = -_me.global_basis.z
	var side: Vector3 = _me.global_basis.x
	for id in arena.ships:
		if arena.ships[id] != _me:
			arena.ships[id].global_position = _me.global_position + side * 900.0 - ahead * 300.0
	for far in [380.0, 250.0, 110.0, 45.0]:
		arena.mines.keys().map(func(k): arena.mine_gone(k, Mines.GONE))
		var c: Vector3 = _me.global_position + ahead * (far + _me.radius) + _me.global_basis.y * 6.0
		for k in 3:
			arena.mine_add(500 + int(far) + k, c + side * (k - 1) * 28.0, Vector3.ZERO, int(_me.system), 1 - _me.team, -1, 10.0)
		_fly = ahead * 0.5
		for t in 40:
			await get_tree().process_frame
			if fposmod(10.0 + t * 0.0, 1.0) >= 0.0 and arena._fx_root.get_node("Mine%d" % (500 + int(far)))._lamp.visible and t > 12:
				break
		_me.velocity = ahead * 5.0
		_fly = ahead * 3.0
		await _wait(0.15)
		await _still("ahead_%d" % int(far))
	arena.mine_add(530, _me.global_position + ahead * (Mines.TICK - 4.0 + _me.radius), Vector3.ZERO, int(_me.system), 1 - _me.team, -1, 10.0)
	_me.velocity = ahead * 6.0   # its tick, quicker and quicker (sound)
	_fly = ahead * 6.0
	await _wait(3.0)
	await _still("ticking")
	arena.mine_gone(545, Mines.BLAST)
	await _wait(0.12)
	await _still("blast_45")
	arena.mines.keys().map(func(k): arena.mine_gone(k, Mines.GONE))
	_fly = Vector3.ZERO
	if Mines.rack(_me) >= 0:
		_me.cooldown[Mines.rack(_me)] = 0.0
		await _wait(0.5)
		await _still("own_ready")
		Mines.lay(_me, arena)
		await _wait(1.5)
		await _still("own_laid")
	get_tree().quit()
