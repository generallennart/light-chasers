extends Node
## Dev (--clutter-audit=DIR): the busiest honest screen, for the clutter audit
## (clarity, 24 Dec). A pilot in a radiation zone, three enemy ships that really
## shoot, a boarder aboard, a gunner and a fire. The first four stills are the
## fight alone. The bridge and the reactor are kept from dying. Needs a display:
##   --offline --galaxy --seed=5 --system-types=,blue_giant,blue_giant,blue_giant --pirates=0 --no-bot-teams
##   --shot-rad-zone=in --quality=0 --galaxy-shot=/tmp/z --clutter-audit=DIR

const Interior := preload("res://scripts/interior/interior.gd")
const FOES := [["Ranger", Vector3(-60, 20, -330)], ["Bomber", Vector3(190, -30, -420)], ["Lancer", Vector3(-420, 40, 60)]]

signal done
var arena: Node
var dir := ""
var _keep: Node   # stays alive for the length of the film: its bridge and reactor mend


func _physics_process(_d: float) -> void:
	if is_instance_valid(_keep):
		for i in _keep.types.size():
			if Defs.family(_keep.types[i]) in ["helm", "reactor"] and _keep.hp[i] < _keep.max_hp[i] * 0.6:
				_keep.set_module_hp(i, _keep.max_hp[i] * 0.6)


func _ready() -> void:
	var first: Node = arena.ships[arena.crew[1].ship]
	var at: Vector3 = first.global_position + Vector3(0, 60, 0)
	var s: Node = arena.ships[arena.lab_spawn("Vanguard", "mine", "idle", at, first.global_rotation.y)]
	arena.request_stand()
	await get_tree().create_timer(0.3).timeout
	arena.request_seat(s.ship_id, "helm")
	first.global_position += Vector3(0, -3000, 0)
	await get_tree().create_timer(0.7).timeout
	print("[clutter] aboard ", arena.crew[1])
	_keep = s
	var foes := []
	for f in FOES:
		var id: int = arena.lab_spawn(f[0], "enemy", "hostile", s.global_transform * (f[1] as Vector3), s.global_rotation.y + PI)
		foes.append(id)
	await get_tree().create_timer(2.0).timeout
	s.target_id = foes[0]
	arena.controller._lock_on = true
	for k in 16:
		if k == 4:
			Net.players[9001] = "Mara"
			arena.crew[9001] = {"team": s.team, "ship": s.ship_id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			Net.players[9100] = "Raider"
			arena.crew[9100] = {"team": 1 - int(s.team), "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP * 0.7, "dead": 0.0, "carry": 0, "item": {}}
			arena.avatar_pos[9100] = [s.ship_id, Interior.tile_center(Interior.nearest_walkable(s, Interior.seat_tile(s, "helm") + Vector3i(1, 0, 2))), 0.0]
			arena._warn_team(s.team, "ALARM", "BOARDERS in the BRIDGE!")   # as Arena says it when a pod lands
			for i in s.types.size():
				if Defs.family(s.types[i]) == "medbay":
					var f: Dictionary = s.fires.duplicate()
					f[Interior.nearest_walkable(s, s.cells[i])] = 1.0
					s.fires = f
		if k == 12:
			arena._warn_team(s.team, "ALARM", "BOARDERS in the BRIDGE!")
		await get_tree().create_timer(0.8).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%02d.png" % [dir, k])
		print("[clutter] %02d hull %.2f alive %s foes %s" % [k, Clarity.strength(s), s.alive, foes.map(func(i): return arena.ships.has(i) and arena.ships[i].alive)])
	done.emit()
