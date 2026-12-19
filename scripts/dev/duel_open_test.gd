extends Node
## Guard (vision 2026-12-19, QA r13): a duel opens fair. The fleets face each
## other beyond every reach aboard (longest + Defs.DUEL_GAP_EXTRA, >= DUEL_MIN_GAP),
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
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--first-shot-matrix"):
			await _matrix(arg.trim_prefix("--first-shot-matrix").trim_prefix("="))
			return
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
	var want := minf(maxf(Defs.DUEL_MIN_GAP, reach + Defs.DUEL_GAP_EXTRA), Clarity.SIGHT_RADIUS - Defs.DUEL_SIGHT_MARGIN)
	print("[duel-open] %s vs %s: %d m apart, longest reach %d m (want %d m, sight %d m)" % [a.display_name(), b.display_name(), int(gap), int(reach), int(want), int(Clarity.SIGHT_RADIUS)])
	_check(gap >= reach + Defs.SPAWN_CLEAR_MARGIN - 1.0 and gap >= want - 1.0, "fleets start beyond every reach aboard (reach + 100, >= 400 m, capped to stay in sight)")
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
					print("[duel-open] t %.0f gap %d m  speed A %.1f B %.1f  B helm %s" % [Defs.game_time() - t0, int(a.global_position.distance_to(b.global_position)), a.velocity.length(), b.velocity.length(), str(b.inputs.get("helm", {}).get("move", "-"))])
	print("DUEL OPEN TEST %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)


## --first-shot-matrix[=A,B,C..|all][ --fsm-batch=K --fsm-secs=S --fsm-from=N]
## (vision 12-19 r2, run with --spectate): every pair of armed, moving
## presets starts as a duel would (gap = arena rule), bots on both, pairs
## 20 km apart. Prints the game time from the start to the first harm
## either way; target 10-20 s. FSM line per pair, FSM SLOWEST at the end.
func _matrix(spec: String) -> void:
	var names: Array = []
	if spec == "" or spec == "all":
		for n in Designs.ORDER:
			var d: Dictionary = DesignLib.get_design(n)
			var guns := 0
			var thr := 0
			for c in d.cells:
				var w: String = str(Defs.MODULES[c[0]].get("weapon", ""))
				if w != "" and w != "tractor" and Defs.WEAPONS.has(w) and float(Defs.WEAPONS[w].get("damage", 0.0)) > 0.0:
					guns += 1
				if Defs.family(c[0]) == "thruster":
					thr += 1
			if guns > 0 and thr > 0 and not d.get("base", false):
				names.append(n)
	else:
		names = Array(spec.split(","))
	var pairs: Array = []
	for i in names.size():
		for j in range(i, names.size()):
			pairs.append([names[i], names[j]])
	var batch := 24
	var secs := 40.0
	var from := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fsm-batch="):
			batch = int(arg.trim_prefix("--fsm-batch="))
		elif arg.begins_with("--fsm-secs="):
			secs = float(arg.trim_prefix("--fsm-secs="))
		elif arg.begins_with("--fsm-from="):
			from = int(arg.trim_prefix("--fsm-from="))
		elif arg.begins_with("--fsm-to="):
			pairs = pairs.slice(0, int(arg.trim_prefix("--fsm-to=")))
	print("FSM %d designs, %d pairs: %s" % [names.size(), pairs.size(), ", ".join(names)])
	# Park the scenario's own fleets far away.
	for id in arena.ships:
		arena.ships[id].global_position += Vector3(0, 0, -200000.0)
	var slowest := []
	var k := from
	while k < pairs.size():
		var run: Array = []
		for p in pairs.slice(k, mini(k + batch, pairs.size())):
			# A fresh patch of space per batch: shots of the last batch are still flying.
			var c := Vector3(20000.0 * (run.size() + 1), 0, 30000.0 * (1 + k / maxi(batch, 1)))
			var da: Dictionary = DesignLib.get_design(p[0])
			var db: Dictionary = DesignLib.get_design(p[1])
			var reach := maxf(Defs.design_reach(da), Defs.design_reach(db))
			var gap := maxf(minf(maxf(Defs.DUEL_MIN_GAP, reach + Defs.DUEL_GAP_EXTRA), Clarity.SIGHT_RADIUS - Defs.DUEL_SIGHT_MARGIN), reach + Defs.SPAWN_CLEAR_MARGIN)
			var ia: int = arena.spawn_design(0, p[0], c + Vector3(0, 0, gap * 0.5), arena.TEAM_YAW[0], 0, da)
			var ib: int = arena.spawn_design(1, p[1], c - Vector3(0, 0, gap * 0.5), arena.TEAM_YAW[1], 0, db)
			run.append({"pair": p, "a": ia, "b": ib, "gap": gap, "t": -1.0, "early": false})
		await get_tree().physics_frame
		await get_tree().physics_frame
		for r in run:
			r.sa = arena.ships.get(r.a)
			r.sb = arena.ships.get(r.b)
			r.hp = [_hp(r.sa) + float(r.sa.shield_hp), _hp(r.sb) + float(r.sb.shield_hp)]
		var t0: float = Defs.game_time()
		while Defs.game_time() - t0 < secs:
			await get_tree().physics_frame
			var left := 0
			for r in run:
				if r.t >= 0.0:
					continue
				left += 1
				if not is_instance_valid(r.sa) or not is_instance_valid(r.sb):
					r.t = Defs.game_time() - t0
					continue
				if _hp(r.sa) + float(r.sa.shield_hp) < r.hp[0] - 0.5 or _hp(r.sb) + float(r.sb.shield_hp) < r.hp[1] - 0.5:
					r.t = Defs.game_time() - t0
			if left == 0:
				break
		for r in run:
			var tt: float = r.t if r.t >= 0.0 else 999.0
			print("FSM %-14s vs %-14s gap %4d m  first harm %s%s" % [r.pair[0], r.pair[1], int(r.gap), ("%.1f s" % tt) if tt < 999.0 else ("> %d s" % int(secs)), "  EARLY (<3 s)" if tt < 3.0 else ""])
			slowest.append([tt, "%s vs %s" % r.pair])
			for sid in [r.a, r.b]:
				var sh = arena.ships.get(sid)
				if sh != null and is_instance_valid(sh):
					sh.global_position += Vector3(0, -100000.0 - 5000.0 * k, 0)
					sh.alive = false
					sh.visible = false
		k += batch
	slowest.sort_custom(func(x, y): return x[0] > y[0])
	print("FSM SLOWEST " + str(slowest.slice(0, 8)))
	get_tree().quit(0)
