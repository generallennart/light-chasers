extends Node
## Guard (vision 2026-12-19, QA r13): a duel opens fair. The fleets face each
## other beyond every reach aboard (longest + Defs.DUEL_GAP_EXTRA, >= DUEL_MIN_GAP),
## and in the first 3 s with the player idle nobody takes damage or a tractor/
## hook hold. Run: --offline --my-ship=A --enemy-ship=B --duel-open-test
## (no --spectate: the host sits idle in its ship, the enemy bot is live).

var arena: Node
var _fails := 0

const TWIN_MOVES := 8.0   # m/s a ram's twin must have flown on average (vision 24 Dec)


func _check(ok: bool, what: String) -> void:
	print("  %s   %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _hp(s: Node) -> float:
	var t := 0.0
	for v in s.hp:
		t += float(v)
	return t


## Harm or a first effect landing (ion, hack, fire, breach): weapons that
## disable instead of damage count when their effect lands (vision 12-19).
func _harm(s: Node) -> float:
	var e := _hp(s) + float(s.shield_hp)
	var fx := 0
	for v in s.ion_t:
		if v > 0.0:
			fx += 1
	fx += s.hacks.size() + s.fires.size() + s.breaches.size()
	return e - 1000.0 * fx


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
	_check(gap >= reach + Defs.SPAWN_CLEAR_MARGIN - 1.0 and gap >= want - 1.0, "fleets start beyond every reach aboard (reach + 60, >= 400 m, capped to stay in sight)")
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
	# --duel-lock-fire (vision 19 Dec, builder cold run 2): a first-timer locks
	# a still target inside reach and holds fire; the first volley must hit.
	if "--duel-lock-pick" in OS.get_cmdline_user_args():
		await _lock_pick(a, b)
		return
	if "--duel-lock-fire" in OS.get_cmdline_user_args():
		await _lock_fire(a, b)
		return
	# Passive opponent (vision 19 Dec, QA r14): the player locks on and holds,
	# touching nothing. A bot that chose the fight must still reach them:
	# first contact within Defs.FIRST_CONTACT_SECS of the start.
	var ctl0 = arena.controller
	if ctl0 != null and ctl0.has_method("_pilot_toggle_lock") and not "--duel-open-no-lock" in OS.get_cmdline_user_args():
		ctl0.dev_pilot = true   # headless: fly the real lock input, not dev_input
		await get_tree().physics_frame
		await get_tree().physics_frame   # the first pilot tick resets the lock
		if not ctl0.pilot_locked():
			ctl0._pilot_toggle_lock()
		var contact := -1.0
		var hp_a: float = _harm(a)
		var hp_b: float = _harm(b)
		while Defs.game_time() - t0 < Defs.FIRST_CONTACT_SECS + 15.0 and is_instance_valid(a) and is_instance_valid(b):
			await get_tree().physics_frame
			if _harm(a) < hp_a - 0.5 or _harm(b) < hp_b - 0.5:
				contact = Defs.game_time() - t0
				break
		var locked: bool = ctl0.pilot_locked()
		print("[duel-open] passive player (locked %s): first contact %s, gap then %d m" % [str(locked), ("%.1f s" % contact) if contact >= 0.0 else "none", int(a.global_position.distance_to(b.global_position)) if is_instance_valid(a) and is_instance_valid(b) else -1])
		_check(locked, "the player's lock held through the wait")
		# The narrowed hold rule (vision 19 Dec): yields beyond own reach or
		# with no distance set; a distance set by hand inside reach is kept.
		if is_instance_valid(a):
			var rch: float = a.weapon_reach()
			var keep: bool = a.hold_set
			a.hold_set = false
			var y1: bool = a.hold_yields(rch * 0.5)
			a.hold_set = true
			var y2: bool = a.hold_yields(rch * 0.5)
			var y3: bool = a.hold_yields(rch + 50.0)
			a.hold_set = keep
			_check(y1 and not y2 and y3, "lock hold: no distance set yields (%s), a set distance inside reach holds (%s), beyond reach yields (%s)" % [str(y1), str(not y2), str(y3)])
		_check(contact >= 0.0 and contact <= Defs.FIRST_CONTACT_SECS, "first contact on a locked, holding player within %d s" % int(Defs.FIRST_CONTACT_SECS))
	# --duel-open-watch=SECS: then report the gap each second (do they close?).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--duel-open-watch="):
			var until: float = Defs.game_time() + float(arg.trim_prefix("--duel-open-watch="))
			var next := 0.0
			var warned := false
			var arrowed := false
			while Defs.game_time() < until and is_instance_valid(a) and is_instance_valid(b) and a.alive and b.alive:
				await get_tree().physics_frame
				# Vision 12-19 r3: INCOMING and the hit arrow fire for a long shot
				# exactly as for a close one (player's view, not --spectate).
				var ctl = arena.controller
				if ctl != null and ctl.get("_fx") != null:
					var txt: String = ctl._fx.incoming_text()
					if txt != "" and not warned:
						warned = true
						print("[duel-open] t %.1f INCOMING shown at %d m: %s" % [Defs.game_time() - t0, int(a.global_position.distance_to(b.global_position)), txt])
				if Clarity.got_hit > 0.0 and not arrowed:
					arrowed = true
					print("[duel-open] t %.1f hit arrow shown at %d m (dir %s)" % [Defs.game_time() - t0, int(a.global_position.distance_to(b.global_position)), str(Clarity.got_hit_dir.snapped(Vector3.ONE * 0.01))])
				if Defs.game_time() >= next:
					next = Defs.game_time() + 2.0
					print("[duel-open] t %.0f gap %d m  speed A %.1f B %.1f  B helm %s" % [Defs.game_time() - t0, int(a.global_position.distance_to(b.global_position)), a.velocity.length(), b.velocity.length(), str(b.inputs.get("helm", {}).get("move", "-"))] + "  vol A %s B %s  B guns %s" % [a.get_meta("bot_volley_helm", -1), b.get_meta("bot_volley_helm", -1), str([b.get_meta("bot_volley_gun1", -1), b.get_meta("bot_volley_gun2", -1), b.get_meta("bot_volley_gun3", -1)])])
	print("DUEL OPEN TEST %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)


## --first-shot-matrix[=A,B,C..|all][ --fsm-batch=K --fsm-secs=S --fsm-from=N]
## (vision 12-19 r2, run with --spectate): every pair of armed, moving
## presets starts as a duel would (gap = arena rule), bots on both, pairs
## 20 km apart. Prints the game time from the start to the first harm
## either way; target 10-20 s. FSM line per pair, FSM SLOWEST at the end.
func _matrix(spec: String) -> void:
	var names: Array = []
	var offered_only := spec == "" or spec == "offered"
	if spec == "" or spec == "all" or spec == "offered":
		var pool: Array = Designs.ORDER
		if offered_only:
			# What players can pick: presets without hidden "later" parts.
			pool = DesignLib.names().filter(func(n): return DesignLib.is_preset(n))
		for n in pool:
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
	var mirrors: bool = "--fsm-mirrors" in OS.get_cmdline_user_args()
	# --fsm-passive: side B locks on and holds like an idle player (vision 19 Dec);
	# the limit is then Defs.FIRST_CONTACT_SECS unless --fsm-secs is given.
	var passive: bool = "--fsm-passive" in OS.get_cmdline_user_args()
	for i in names.size():
		for j in range(i, names.size()):
			if not mirrors or i == j:
				pairs.append([names[i], names[j]])
	var batch := 24
	var secs := 40.0
	var from := 0
	# Seeded so a CI result repeats (vision 19 Dec); --fsm-seed=N for other draws.
	var rng_seed := 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fsm-seed="):
			rng_seed = int(arg.trim_prefix("--fsm-seed="))
	seed(rng_seed)
	print("FSM seed %d" % rng_seed)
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
	var again := {}   # mirrors that got their second fight
	var rounds := 0
	var k := from
	while k < pairs.size():
		rounds += 1
		var upto := mini(k + batch, pairs.size())
		var run: Array = []
		for p in pairs.slice(k, upto):
			# A fresh patch of space per batch: shots of the last batch are still flying.
			var c := Vector3(20000.0 * (run.size() + 1), 0, 30000.0 * rounds)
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
			if passive and r.sb != null:
				r.sb.set_meta("dev_hold_lock", true)   # B: a player who locks on and holds
			# A ram has one blow, and a twin that looks breaks away from half of
			# them: whether it can land one is asked of a twin that does not look.
			if mirrors:
				for s in [r.sa, r.sb]:
					if s != null and "ram" in s.types:
						s.set_meta("dev_no_look", true)
						r.way = [0.0, 0.0]   # m each of them flew: the blow must land on a moving one
			r.hp = [_harm(r.sa), _harm(r.sb)]
			r.pref = BotBrain.preferred_range(r.sa, r.sb)
		var t0: float = Defs.game_time()
		var dist_mode: bool = "--fsm-dist" in OS.get_cmdline_user_args()
		var next_d := 0.0
		while Defs.game_time() - t0 < secs:
			await get_tree().physics_frame
			if dist_mode and Defs.game_time() - t0 >= next_d:
				next_d += 0.5
				var now_t: float = Defs.game_time() - t0
				for r in run:
					# 30-60 s into the fight (from the first harm).
					if r.t < 0.0 or now_t < r.t + 30.0 or now_t > r.t + 60.0:
						continue
					if is_instance_valid(r.sa) and is_instance_valid(r.sb) and r.sa.alive and r.sb.alive:
						# A runner opening the range is the flee rule, not a settled duel.
						if BotBrain.is_fleeing(r.sa, arena) or BotBrain.is_fleeing(r.sb, arena):
							r.fled = true
							continue
						if not r.has("ds"):
							r.ds = []
						r.ds.append(r.sa.global_position.distance_to(r.sb.global_position))
			var left := 0
			for r in run:
				if r.t >= 0.0:
					continue
				if not r.has("fire") and is_instance_valid(r.sa) and is_instance_valid(r.sb) and (r.sa.last_fired > t0 or r.sb.last_fired > t0):
					r.fire = [Defs.game_time() - t0, r.sa.global_position.distance_to(r.sb.global_position)]
				left += 1
				if r.has("way") and is_instance_valid(r.sa) and is_instance_valid(r.sb):
					r.way[0] += r.sa.velocity.length() / Engine.physics_ticks_per_second
					r.way[1] += r.sb.velocity.length() / Engine.physics_ticks_per_second
				if not is_instance_valid(r.sa) or not is_instance_valid(r.sb):
					r.t = Defs.game_time() - t0
					continue
				if _harm(r.sa) < r.hp[0] - 0.5 or _harm(r.sb) < r.hp[1] - 0.5:
					r.t = Defs.game_time() - t0
			if left == 0 and not dist_mode:
				break
		for r in run:
			if r.has("way") and r.t > 0.0:
				var slow: float = minf(r.way[0], r.way[1]) / r.t
				print("FSM %s: its twin flew %d m, %d m/s on average, until the blow" % [r.pair[0], int(r.way[1]), int(r.way[1] / r.t)])
				if slow < TWIN_MOVES and not passive:
					r.t = -1.0   # a blow on a ship that stands still proves nothing
			var tt: float = r.t if r.t >= 0.0 else 999.0
			print("FSM %-14s vs %-14s gap %4d m  first harm %s%s" % [r.pair[0], r.pair[1], int(r.gap), ("%.1f s" % tt) if tt < 999.0 else ("> %d s" % int(secs)), ("  EARLY (<3 s)" if tt < 3.0 else "") + (("  (first shot %.1f s at %d m)" % [r.fire[0], int(r.fire[1])]) if r.has("fire") else "")])
			# Two equal ships can miss each other for 20 s by chance (1 mirror in
			# about 170): one second fight. A ship that cannot hurt itself fails both.
			if mirrors and tt > secs and not again.has(r.pair[0]):
				again[r.pair[0]] = true
				pairs.append(r.pair)
				print("FSM SECOND FIGHT for " + r.pair[0])
			else:
				slowest.append([tt, "%s vs %s" % r.pair])
			if dist_mode:
				var ds: Array = r.get("ds", [])
				ds.sort()
				var pref: float = r.pref
				var med: float = ds[ds.size() / 2] if not ds.is_empty() else -1.0
				var okd: bool = med >= 0.0 and med <= pref * 1.5
				if med < 0.0:
					okd = true   # one died before 30 s: the fight closed
				if not okd:
					_fails += 1
				print("FSD %-14s vs %-14s median gap 30-60 s into the fight %s, preferred %d m: %s" % [r.pair[0], r.pair[1], ("%d m" % int(med)) if med >= 0.0 else "(over)", int(pref), ("ok" if okd else "FAIL") + ("  (a runner fled)" if r.get("fled", false) else "")])
			for sid in [r.a, r.b]:
				var sh = arena.ships.get(sid)
				if sh != null and is_instance_valid(sh):
					sh.global_position += Vector3(0, -100000.0 - 5000.0 * k, 0)
					sh.alive = false
					sh.visible = false
		k = upto
	slowest.sort_custom(func(x, y): return x[0] > y[0])
	print("FSM SLOWEST " + str(slowest.slice(0, 8)))
	if mirrors:
		# Preset duel audit (vision 12-19): every offered preset lands harm
		# (or its effect) on its own mirror inside --fsm-secs (20 s).
		var bad: Array = slowest.filter(func(e): return e[0] > secs)
		print("PRESET DUEL AUDIT%s %s" % [" (passive mirror)" if passive else "", ("PASS (%d presets, second fight: %s)" % [slowest.size(), ", ".join(again.keys()) if not again.is_empty() else "none"]) if bad.is_empty() else "FAIL: " + str(bad)])
		get_tree().quit(0 if bad.is_empty() else 1)
		return
	if "--fsm-dist" in OS.get_cmdline_user_args():
		print("FIGHT DISTANCE GUARD %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
		get_tree().quit(0 if _fails == 0 else 1)
		return
	get_tree().quit(0)


func _lock_fire(a: Node, b: Node) -> void:
	var ctl = arena.controller
	# Bring the target inside reach and hold it still (a test dummy).
	var reach: float = a.weapon_reach()
	var d0: float = minf(reach * 0.4, 200.0)
	b.global_position = a.global_position + (b.global_position - a.global_position).normalized() * d0
	for k in 3:
		await get_tree().physics_frame
	ctl.dev_pilot = true
	await get_tree().physics_frame
	await get_tree().physics_frame   # the first pilot tick resets the lock
	if not ctl.pilot_locked():
		ctl._pilot_toggle_lock()
	var t1: float = Defs.game_time()
	var harm0: float = _harm(b)
	ctl._autofire["helm"] = true   # the fire button held down
	var first := -1.0
	var nose := 0.0
	while Defs.game_time() - t1 < 12.0 and is_instance_valid(b):
		await get_tree().physics_frame
		var to_b: Vector3 = (b.global_position - a.global_position).normalized()
		nose = rad_to_deg(acos(clampf((-a.global_basis.z).dot(to_b), -1.0, 1.0)))
		if _harm(b) < harm0 - 0.5:
			first = Defs.game_time() - t1
			break
	ctl._autofire["helm"] = false
	print("[lock-fire] %s on a still %s at %d m: lock line %s, nose %.1f deg off, first hit %s" % [a.display_name(), b.display_name(), int(d0), ctl.stance_face_name(), nose, ("%.1f s" % first) if first >= 0.0 else "none"])
	_check(first >= 0.0 and first <= 8.0, "lock on a still target inside reach, hold fire: the first volley hits (within 8 s)")
	print("DUEL OPEN TEST %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)


## --duel-lock-pick (vision 19 Dec, Flight School lock fault): RMB locks what
## the nose points at, never a target a bot chose at the helm or one let go.
func _lock_pick(a: Node, b: Node) -> void:
	var ctl = arena.controller
	# A second enemy off to the side; the "bot at the helm" picked it.
	var side: Vector3 = a.global_basis.x * 350.0
	var cid: int = arena.spawn_design(b.team, "Ranger", a.global_position + side, 0.0, 0)
	for k in 3:
		await get_tree().physics_frame
	var c = arena.ships.get(cid)
	ctl.dev_pilot = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	a.target_id = cid   # remembered from the bot's turn at the helm
	ctl._pilot_toggle_lock()
	await get_tree().physics_frame
	_check(ctl.pilot_locked() and a.target_id == b.ship_id, "sitting down, nose on A: RMB locks A, not the bot's target B (got %s)" % _name_of(a.target_id))
	ctl._pilot_toggle_lock()   # let go
	await get_tree().physics_frame
	ctl._pilot_toggle_lock()   # and again
	await get_tree().physics_frame
	_check(ctl.pilot_locked() and a.target_id == b.ship_id, "RMB, RMB: locks what the nose points at again (got %s)" % _name_of(a.target_id))
	# A crew-chosen target behind the nose does not beat the enemy in front.
	ctl._pilot_toggle_lock()
	await get_tree().physics_frame
	a.target_id = cid
	ctl.set("_forget_target", false)
	ctl._pilot_toggle_lock()
	await get_tree().physics_frame
	_check(a.target_id == b.ship_id, "a remembered target never beats the enemy under the nose (got %s)" % _name_of(a.target_id))
	# The nose decides, not nearness: a near enemy 30 deg off loses to a far
	# one 8 deg off (Flight School: buoy vs pirate).
	ctl._pilot_toggle_lock()
	await get_tree().physics_frame
	var fwd: Vector3 = -a.global_basis.z
	var far_pos: Vector3 = a.global_position + fwd.rotated(Vector3.UP, deg_to_rad(8.0)) * 600.0
	var near_pos: Vector3 = a.global_position + fwd.rotated(Vector3.UP, deg_to_rad(-30.0)) * 150.0
	b.global_position = far_pos
	c.global_position = near_pos
	await get_tree().physics_frame
	ctl._pilot_toggle_lock()
	await get_tree().physics_frame
	_check(a.target_id == b.ship_id, "the enemy nearest the nose wins over a nearer one further off it (got %s)" % _name_of(a.target_id))
	# T still cycles.
	ctl._pilot_next_target()
	await get_tree().physics_frame
	_check(a.target_id == cid, "T cycles to the other enemy (got %s)" % _name_of(a.target_id))
	# Back from the dead (QA 24 Dec): your own wreck lies under the nose, the
	# enemy is behind you or off to the side. The living enemy takes the lock,
	# also when the wreck was the ship's last target.
	var wid: int = arena.spawn_design(a.team, "Ranger", a.global_position + fwd * 300.0, 0.0, 0)
	for k in 3:
		await get_tree().physics_frame
	var w = arena.ships.get(wid)
	w.alive = false
	w.wreck = 0.0
	c.alive = false
	for deg: float in [70.0, 180.0]:
		b.global_position = a.global_position + fwd.rotated(Vector3.UP, deg_to_rad(deg)) * 600.0
		for last: int in [0, wid]:
			ctl.set("_lock_on", false)
			ctl.set("_forget_target", false)
			a.target_id = last
			ctl._pilot_toggle_lock()
			await get_tree().physics_frame
			_check(a.target_id == b.ship_id, "own wreck under the nose, living enemy %d deg off, last target %d: RMB locks the enemy (got %s)" % [int(deg), last, _name_of(a.target_id)])
	# With no enemy about, you can lock your wreck and fly to it.
	b.global_position = a.global_position - fwd * (Defs.FIGHT_SIGHT + 500.0)
	ctl.set("_lock_on", false)
	ctl.set("_forget_target", false)
	a.target_id = 0
	ctl._pilot_toggle_lock()
	await get_tree().physics_frame
	_check(a.target_id == wid, "the enemy is far away: RMB locks your own wreck (got %s)" % _name_of(a.target_id))
	print("DUEL OPEN TEST %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)


func _name_of(id: int) -> String:
	var s = arena.ships.get(id)
	return "%s #%d" % [s.display_name(), id] if s else "none"
