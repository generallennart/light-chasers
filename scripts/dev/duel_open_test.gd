extends Node
## Guard (vision 2026-12-19, QA r13): a duel opens fair. The fleets face each
## other beyond every reach aboard (Defs.DUEL_GAP_MULT x longest, >= DUEL_MIN_GAP),
## and in the first 3 s with the player idle nobody takes damage or a tractor/
## hook hold. Run: --offline --my-ship=A --enemy-ship=B --duel-open-test
## (no --spectate: the host sits idle in its ship, the enemy bot is live).

var arena: Node
var _fails := 0


func _check(ok: bool, what: String) -> void:
	print("  %s   %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _hp(s: Node) -> float:
	var t := 0.0
	for v in s.hp:
		t += float(v)
	return t


func _ready() -> void:
	for k in 3:
		await get_tree().physics_frame
	var ids: Array = arena.ships.keys()
	var a = null
	var b = null
	for id in ids:
		var s = arena.ships[id]
		if s.team == 0 and a == null:
			a = s
		elif s.team == 1 and b == null:
			b = s
	if a == null or b == null:
		print("DUEL OPEN TEST FAIL (no two fleets)")
		get_tree().quit(1)
		return
	var gap: float = a.global_position.distance_to(b.global_position)
	var reach := maxf(arena.ship_reach(a), arena.ship_reach(b))
	var want := minf(maxf(Defs.DUEL_MIN_GAP, reach * Defs.DUEL_GAP_MULT), Clarity.SIGHT_RADIUS - Defs.DUEL_SIGHT_MARGIN)
	print("[duel-open] %s vs %s: %d m apart, longest reach %d m (want %d m, sight %d m)" % [a.display_name(), b.display_name(), int(gap), int(reach), int(want), int(Clarity.SIGHT_RADIUS)])
	_check(gap >= reach + Defs.SPAWN_CLEAR_MARGIN - 1.0 and gap >= want - 1.0, "fleets start beyond every reach aboard (1.5x, >= 400 m, capped to stay in sight)")
	_check(Clarity.fog_sees(a.global_position, b) and Clarity.fog_sees(b.global_position, a), "each can see the other from the start")
	var fa: Vector3 = -a.global_transform.basis.z
	var fb: Vector3 = -b.global_transform.basis.z
	var ab: Vector3 = (b.global_position - a.global_position).normalized()
	_check(fa.dot(ab) > 0.9 and fb.dot(-ab) > 0.9, "the ships face each other (%.2f, %.2f)" % [fa.dot(ab), fb.dot(-ab)])
	var hp0 := [_hp(a), _hp(b)]
	var sh0 := [float(a.shield_hp), float(b.shield_hp)]
	var t0: float = Defs.game_time()
	var held := ""
	var hurt := false
	while Defs.game_time() - t0 < 3.0:
		await get_tree().physics_frame
		for s in [a, b]:
			if not is_instance_valid(s):
				continue
			var h: String = ShipSystems.held_by(s, arena)
			if h != "" and held == "":
				held = "%s held by %s at %.2f s" % [s.display_name(), h, Defs.game_time() - t0]
		if is_instance_valid(a) and is_instance_valid(b) and (_hp(a) < hp0[0] - 0.01 or _hp(b) < hp0[1] - 0.01 or a.shield_hp < sh0[0] - 0.01 or b.shield_hp < sh0[1] - 0.01):
			if not hurt:
				print("[duel-open] first harm at %.2f s" % (Defs.game_time() - t0))
			hurt = true
	_check(not hurt, "no damage to either ship in the first 3 s")
	_check(held == "", "no tractor or hook hold in the first 3 s" + ("" if held == "" else " (" + held + ")"))
	# --duel-open-watch=SECS: then report the gap each second (do they close?).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--duel-open-watch="):
			var until: float = Defs.game_time() + float(arg.trim_prefix("--duel-open-watch="))
			var next := 0.0
			while Defs.game_time() < until and is_instance_valid(a) and is_instance_valid(b) and a.alive and b.alive:
				await get_tree().physics_frame
				if Defs.game_time() >= next:
					next = Defs.game_time() + 2.0
					print("[duel-open] t %.0f gap %d m" % [Defs.game_time() - t0, int(a.global_position.distance_to(b.global_position))])
	print("DUEL OPEN TEST %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)
