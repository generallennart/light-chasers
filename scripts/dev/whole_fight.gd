extends RefCounted
## A whole fight flown by script through real keys and clicks, as a person who
## knows the keys would: lock on, get into reach, circle, fire when the bar says
## so, boost now and then, use the ship's special part. It measures how the
## controls answer, in game time, and writes down every line the pilot is told.
## Run: FPS=30 RES=1280x720 EXTRA="--my-ship=Ranger --enemy-ship=Ranger --whole-secs=60"
##      tools/playtest.sh godot whole 3 [PREFIX]
## --playtest=whole_gun is the same from the first gun, the bot flies.
## Drawing is off between stills (--whole-draw leaves it on): twice as fast.

const Interior := preload("res://scripts/interior/interior.gd")
const ANSWER := 1.0   # s in which a press must show something

var pt: Node          # the playtest node: keys, mouse, stills
var secs := 60.0
var flip_every := 8.0   # s before the pilot circles the other way
var _said: Array = []
var _last := {}


func now() -> float:
	return pt.ms() / 1000.0


func still(tag: String) -> void:
	if pt.shots == "":
		return
	RenderingServer.render_loop_enabled = true
	await pt.frames(3)
	await pt.shot(tag)
	RenderingServer.render_loop_enabled = _drawn()


func _drawn() -> bool:
	return "--whole-draw" in OS.get_cmdline_user_args()


## What the pilot is told, once per change: [seconds, place, words].
func _listen(t0: float) -> void:
	var c: Node = pt.ctl()
	var plates = c.get("plates")
	var line := {"top": str(plates.now.get("text", "")) if plates else "", "aside": str(plates.aside.get("text", "")) if plates else ""}
	var bar = c.get("_volley_bar")
	if bar:
		line["bar"] = bar.head_now
		line["note"] = bar.note_now
	for k in line:
		var words: String = RegEx.create_from_string("[0-9]+").sub(line[k], "#", true)
		if words != "" and _last.get(k, "") != words:
			_said.append([snappedf(now() - t0, 0.1), k, line[k]])
		_last[k] = words


## How each key answers: speed that way after 1, 2, 4 and 6 s, locked on to a
## ship that does nothing, with the cockpit kept full. [SHIFT] = boosting.
func answers() -> void:
	RenderingServer.render_loop_enabled = false
	var s = pt.ship()
	await pt.click(MOUSE_BUTTON_RIGHT)
	await pt.frames(3)
	var t = pt.target()
	var out := {}
	for row in [["D", KEY_D, Vector3.RIGHT], ["A", KEY_A, Vector3.LEFT], ["Q", KEY_Q, Vector3.UP], ["E", KEY_E, Vector3.DOWN], ["S", KEY_S, Vector3.BACK], ["W", KEY_W, Vector3.FORWARD]]:
		for boost in [false, true]:
			await pt.wait(0.1)
			s.velocity = t.velocity
			if boost:
				pt.key(Keybinds.key("cruise"), true)
			pt.key(row[1], true)
			var t0 := now()
			var v: Array = []
			for mark in [1.0, 2.0, 4.0, 6.0]:
				while now() - t0 < mark:
					s.store = s.store_max.duplicate()
					if "--dry-helm" in OS.get_cmdline_user_args():
						for i in s.types.size():
							if s.types[i] in Defs.BRAINS:
								s.store[i] = 0.0
					await pt.get_tree().physics_frame
				var f: Basis = s.los_basis(s.global_position, t.global_position, s.global_basis.y)
				v.append(snappedf((s.velocity - t.velocity).dot(f * row[2]), 0.1))
			pt.key(row[1], false)
			pt.key(Keybinds.key("cruise"), false)
			var t1 := now()
			while (s.velocity - t.velocity).length() > 2.0 and now() - t1 < 8.0:
				await pt.get_tree().physics_frame
			out[row[0] + (" SHIFT" if boost else "")] = v + ["stop %.1f s" % (now() - t1)]
	pt.report("answers", {"ship": s.display_name(), "gap": roundi(pt.dist()), "keys": out})
	RenderingServer.render_loop_enabled = true


func run(gun: bool) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--whole-secs="):
			secs = float(a.trim_prefix("--whole-secs="))
	if "--alone" in OS.get_cmdline_user_args():
		pt.ship().set_meta("bots_gone", true)   # nobody else aboard; the enemy keeps its crew
	if "--lose-bridge" in OS.get_cmdline_user_args():   # as when a hit takes it; needs a second cockpit aboard
		var me = pt.ship()
		var best: int = me.types.find("command") if "command" in me.types else me.types.find("bridge")
		me.damage_module(best, me.hp[best] + 1.0, 0.0, pt.arena)
		await pt.wait(2.0)
		await still("bridge")
	RenderingServer.render_loop_enabled = _drawn()
	if gun:
		if not "--warhead-gunner" in OS.get_cmdline_user_args():   # that one seats you at the launcher
			pt.arena.request_seat(pt.ship().ship_id, "gun1")
		await pt.wait(1.5 if not "--warhead-gunner" in OS.get_cmdline_user_args() else 5.0)
		await _gunner()
	else:
		await _pilot()
	for l in _said:
		print("[playtest] told %5.1f %-5s %s" % l)
	RenderingServer.render_loop_enabled = true


## For scenarios that fly this fight with something of their own (armour_face.gd,
## pair_fight.gd): every physics frame of it, and what goes into the report.
func _each(_at: float, _t: Node) -> void:
	pass


func _extra() -> Dictionary:
	return {}


## While this says true the pilot backs off with S and SHIFT.
func _away(_at: float, _t: Node) -> bool:
	return false


func _pilot() -> void:
	var s = pt.ship()
	var a: Node = pt.arena
	var t0 := now()
	await pt.click(MOUSE_BUTTON_RIGHT)
	await pt.frames(3)
	var t = pt.target()
	var out := {"ship": s.display_name(), "locked": pt.ctl().pilot_locked()}
	if t == null:
		pt.report("whole", out)
		return
	out["vs"] = t.display_name()
	out["reach"] = roundi(s.weapon_reach())
	out["gap0"] = roundi(pt.dist())
	var has := {"cloak": Cloak.part(s) >= 0, "mine": Mines.rack(s) >= 0}
	var special_at := 3.0
	var strafe: Key = KEY_D
	var in_reach := -1.0
	var clicks: Array = []       # [time, answered after s or -1, bar line]
	var open := {}               # the click that waits for its answer
	var full_since := -1.0
	var flips: Array = []        # s from a new side key to moving that way
	var flip_at := -1.0
	var next_flip := flip_every
	var boosts: Array = []
	var next_boost := 12.0
	var seen := 0
	var n := 0
	var lost_lock: Array = []
	var was_locked := true
	var hp0: float = pt.hp_sum(t)
	var my0: float = pt.hp_sum(s)
	var dists: Array = []
	var specials: Array = []
	var stills := 0
	var held := false      # the still of a volley that a shield took whole
	# --careful: stays at the edge of the own reach and boosts away for 3 s
	# when the last shield is down, then comes back once one is up.
	var careful: bool = "--careful" in OS.get_cmdline_user_args()
	var stand: float = 0.95 if careful else 0.8
	var had_shield: bool = s.has_family("shield")
	var backing := -1.0
	var backs := 0
	var off := false
	pt.key(KEY_W, true)
	var closing := true
	while now() - t0 < secs:
		await pt.get_tree().physics_frame
		var at := now() - t0
		if not is_instance_valid(t) or not t.alive or not s.alive or pt.me().get("seat", "") != "helm":
			break
		_listen(t0)
		_each(at, t)
		n += 1
		seen += 1 if pt.on_screen(t.global_position) else 0
		var d: float = pt.dist()
		if n % 60 == 0:
			dists.append(roundi(d))
		var locked: bool = pt.ctl().pilot_locked()
		if was_locked and not locked:
			lost_lock.append(snappedf(at, 0.1))
			await pt.click(MOUSE_BUTTON_RIGHT)
		was_locked = locked
		if careful and had_shield:
			var up: bool = s.shield_up()
			if backing < 0.0 and not up and s.shield_mods.any(func(i): return s.hp[i] > 0.0):
				backing = at
				backs += 1
				pt.key(KEY_W, false)
				pt.key(KEY_S, true)
				pt.key(Keybinds.key("cruise"), true)
			elif backing >= 0.0 and at > backing + 3.0:
				pt.key(KEY_S, false)
				pt.key(Keybinds.key("cruise"), false)
				if up or at > backing + 12.0:
					backing = -1.0
					closing = false   # W again only when out of reach
		if _away(at, t) != off:
			off = not off
			pt.key(KEY_W, false)
			pt.key(strafe, false)
			pt.key(KEY_S, off)
			pt.key(Keybinds.key("cruise"), off)
			closing = false
			flip_at = -1.0
		if off:
			next_boost = at + 5.0
			next_flip = at
			full_since = -1.0
		# Into reach, then around it.
		if careful and not closing and backing < 0.0:
			pt.key(KEY_S, d < s.weapon_reach() * 0.85)
		if closing and d < s.weapon_reach() * stand:
			closing = false
			in_reach = at
			pt.key(KEY_W, false)
			pt.key(strafe, true)
			flip_at = at
			next_flip = at + flip_every
		elif not closing and not off and d > s.weapon_reach():
			pt.key(KEY_W, true)
			closing = true
			pt.key(strafe, false)
			flip_at = -1.0
		if not closing and not off:
			var f: Basis = s.los_basis(s.global_position, t.global_position, s.global_basis.y)
			var side: float = (s.velocity - t.velocity).dot(f.x) * (1.0 if strafe == KEY_D else -1.0)
			if flip_at >= 0.0 and side > 4.0:
				flips.append(snappedf(at - flip_at, 0.1))
				flip_at = -1.0
			if at > next_flip:
				pt.key(strafe, false)
				strafe = KEY_A if strafe == KEY_D else KEY_D
				pt.key(strafe, true)
				flip_at = at
				next_flip = at + flip_every
		# Fire as soon as every pilot gun is ready.
		var full: bool = s.seat_full_charge("helm") >= 1.0
		if not open.is_empty():
			if s.seat_full_charge("helm") < 0.9:
				clicks.append([snappedf(open.t, 0.1), snappedf(at - open.t, 0.02), ""])
				open = {}
			elif at - open.t > ANSWER:
				var bar = pt.ctl().get("_volley_bar")
				clicks.append([snappedf(open.t, 0.1), -1, "%s | %s | %s" % [bar.head_now, bar.note_now, _last.get("top", "")]])
				open = {}
		elif full and d < s.weapon_reach() * 1.1:
			if full_since < 0.0:
				full_since = at
			if at - full_since > 0.25:   # a hand
				open = {"t": at}
				pt.click(MOUSE_BUTTON_LEFT)
				full_since = -1.0
		# SHIFT for 2 s now and then.
		if at > next_boost and not careful:
			next_boost = at + 14.0
			var v0: float = s.velocity.length()
			var top := v0
			var b0 := at
			var on := -1.0
			pt.key(Keybinds.key("cruise"), true)
			while now() - t0 - b0 < 2.0:
				await pt.get_tree().physics_frame
				_listen(t0)
				top = maxf(top, s.velocity.length())
				if on < 0.0 and s.boosting:
					on = snappedf(now() - t0 - b0, 0.02)
			pt.key(Keybinds.key("cruise"), false)
			boosts.append({"on_s": on, "v": roundi(v0), "top": roundi(top), "why": "" if on >= 0.0 else str(ShipSystems.no_boost_why(s))})
		# The ship's own trick.
		if at > special_at:
			special_at = at + 21.0
			if has.mine:
				var m0: int = Mines.out_of(a, s).size()
				await pt.tap(Keybinds.key("mine"))
				await pt.wait(0.3)
				specials.append({"mine_at": snappedf(at, 0.1), "laid": Mines.out_of(a, s).size() - m0, "gap": roundi(d), "why": Mines.why_not(a, s)})
			if has.cloak:
				await pt.tap(Keybinds.key("cloak"))
				await pt.wait(0.3)
				specials.append({"cloak_at": snappedf(at, 0.1), "state": s.cloak, "why": Cloak.why_not(a, s), "gap": roundi(d)})
				if stills < 4:
					await still("cloak")
		if at > 20.0 * (stills + 1) and stills < 3:
			stills += 1
			await still("fight%d" % stills)
		if not held and pt.ctl()._fx.volley_text().ends_with("THEIR SHIELD HELD"):
			held = true
			await still("held")
	for k in [KEY_W, KEY_A, KEY_S, KEY_D, Keybinds.key("cruise")]:
		pt.key(k, false)
	if careful:
		out["backed_off"] = backs
	var good := clicks.filter(func(c): return c[1] >= 0.0)
	out.merge({"secs": snappedf(now() - t0, 0.1), "in_reach_s": snappedf(in_reach, 0.1), "metres": dists,
		"on_screen": snappedf(float(seen) / maxi(n, 1), 0.01), "lost_lock": lost_lock,
		"side_key_s": flips, "boosts": boosts, "volleys": good.size(), "volley_answer_s": good.map(func(c): return c[1]).max() if not good.is_empty() else -1,
		"dead_clicks": clicks.filter(func(c): return c[1] < 0.0), "special": specials,
		"dealt": roundi(hp0 - (pt.hp_sum(t) if is_instance_valid(t) else 0.0)), "took": roundi(my0 - pt.hp_sum(s)),
		"won": not is_instance_valid(t) or not t.alive, "died": not s.alive})
	out.merge(_extra())
	pt.report("whole", out)


## A ram by hand: lock on, W all the way, SHIFT for the run-in, K held from
## afar so that the charges are armed and go off at the touch. --whole-miss: the
## target steps aside at the last moment, K stays down past it and is let go behind it. What the pilot is told on the way, and how
## the ship can still be steered in it.
func ram() -> void:
	RenderingServer.render_loop_enabled = _drawn()
	var s = pt.ship()
	var t0 := now()
	await pt.click(MOUSE_BUTTON_RIGHT)
	await pt.frames(3)
	var t = pt.target()
	var hp0: float = pt.hp_sum(t)
	var my0: float = pt.hp_sum(s)
	var trace: Array = []
	var run := -1.0
	var k := -1.0
	var touch := -1.0
	var least := INF
	var n := 0
	var miss: bool = "--whole-miss" in OS.get_cmdline_user_args()
	var had: int = s.count_alive("charge")
	var armed := -1.0
	var blew := -1.0
	var let := -1.0
	var hit := -1.0
	pt.key(KEY_W, true)
	while now() - t0 < 60.0:
		await pt.get_tree().physics_frame
		var at := now() - t0
		_listen(t0)
		if not s.alive or not is_instance_valid(t) or not t.alive:
			break
		var gap: float = pt.dist() - s.radius - t.radius
		var closing: float = (s.velocity - t.velocity).dot((t.global_position - s.global_position).normalized())
		n += 1
		if n % 60 == 0:
			trace.append([roundi(gap), roundi(closing), roundi(pt.nose_error())])
		least = minf(least, gap)
		if run < 0.0 and gap < 160.0:
			run = at
			pt.key(Keybinds.key("cruise"), true)
			await still("run")
		if k < 0.0 and closing > 3.0 and gap / closing < Defs.DETONATE_HOLD + 6.0 and had > 0:
			k = at
			pt.key(KEY_K, true)
			await still("arm")
		if k >= 0.0 and armed < 0.0 and at > k + 4.0 and at < k + 4.1:
			await still("half")
		if armed < 0.0 and ShipSystems.armed(s):
			armed = at
			await pt.frames(4)
			await still("armed")
		if miss and gap < 45.0:   # it breaks sideways
			t.velocity = s.global_basis.x * 22.0
		if miss and armed >= 0.0 and let < 0.0 and least < 45.0 and gap > least + 25.0:
			let = at
			await still("past")
			pt.key(KEY_K, false)
		if blew < 0.0 and had > 0 and s.count_alive("charge") == 0:
			blew = at
			await pt.wait(0.3)
			await still("bang")
		if let >= 0.0 and at > let + 4.0:
			break
		if had == 0 and hit < 0.0 and s.has_meta("ram_struck"):   # a ram without charges
			hit = at
			await pt.frames(8)
			await still("hit")
			await pt.wait(1.5)
			await still("after")
		if touch < 0.0 and s.hp.has(0.0) and pt.hp_sum(t) < hp0 - 100.0 and gap < 8.0:
			touch = at
			await still("touch")
		if touch >= 0.0 and at > touch + 5.0 or hit >= 0.0 and at > hit + 6.0:
			break
	for key in [KEY_W, Keybinds.key("cruise"), KEY_K]:
		pt.key(key, false)
	pt.report("whole_ram", {"ship": s.display_name(), "vs": t.display_name() if is_instance_valid(t) else "dead", "run_s": snappedf(run, 0.1), "k_s": snappedf(k, 0.1), "touch_s": snappedf(touch, 0.1),
		"armed_s": snappedf(armed, 0.1), "let_go_s": snappedf(let, 0.1), "charges_s": snappedf(blew, 0.1),
		"least_gap": roundi(least), "gap_closing_nose": trace, "dealt": roundi(hp0 - (pt.hp_sum(t) if is_instance_valid(t) else 0.0)), "took": roundi(my0 - pt.hp_sum(s)), "died": not s.alive})
	for l in _said:
		print("[playtest] told %5.1f %-5s %s" % l)
	RenderingServer.render_loop_enabled = true


## From the gun: the hand of playtest.gunner_pov, and what each click did.
func _gunner() -> void:
	var s = pt.ship()
	var seat: String = pt.me().get("seat", "")
	var t0 := now()
	var clicks: Array = []
	var open := {}
	var on_aim := 0.0
	var n := 0
	var t = null
	var hp0 := 0.0
	var first := -1.0
	var stills := 0
	var why := {}
	var sens: float = pt.ctl().AIM_SENS
	if "--warhead-gunner" in OS.get_cmdline_user_args():   # the launcher starts on its missiles
		await pt.tap(Keybinds.key("shells"))
	while now() - t0 < secs:
		await pt.get_tree().physics_frame
		var at := now() - t0
		if not s.alive or pt.me().get("seat", "") != seat:
			break
		_listen(t0)
		if t == null or not is_instance_valid(t) or not t.alive:
			if t != null:
				break
			for id in pt.arena.ships:
				var x = pt.arena.ships[id]
				if x.team != s.team and x.alive and (t == null or x.global_position.distance_to(s.global_position) < t.global_position.distance_to(s.global_position)):
					t = x
			if t == null:
				continue
			hp0 = pt.hp_sum(t)
		n += 1
		var turret: Vector3 = pt.ctl()._turret_pos(s, seat)
		var speed := 0.0
		for i in s.types.size():
			if s.seat_of[i] == seat and Defs.MODULES[s.types[i]].has("weapon"):
				speed = Clarity.speed(Defs.WEAPONS[Defs.MODULES[s.types[i]].weapon])
				break
		var r: int = t.types.find("reactor")
		var m: int = r if r >= 0 and t.hp[r] > 0.0 else t.hp.find(t.hp.max())
		var p: Vector3 = t.global_transform * t.cell_pos(m)
		if speed > 0.0:
			p += (t.velocity - s.velocity) * (turret.distance_to(p) / speed)
		var ld: Vector3 = (s.global_basis.inverse() * (p - turret)).normalized()
		var dy := wrapf(atan2(-ld.x, -ld.z) - pt.ctl()._aim_yaw, -PI, PI)
		var dp: float = asin(clampf(ld.y, -1.0, 1.0)) - pt.ctl()._aim_pitch
		var e := InputEventMouseMotion.new()
		e.relative = Vector2(-dy / sens, -dp / sens).limit_length(8.0)
		Input.parse_input_event(e)
		var close: bool = absf(dy) + absf(dp) < 0.03
		on_aim += 1.0 if close else 0.0
		if not open.is_empty():
			if s.seat_full_charge(seat) < 0.9:
				clicks.append([snappedf(open.t, 0.1), snappedf(at - open.t, 0.02), ""])
				open = {}
				if first < 0.0:
					first = at
			elif at - open.t > ANSWER:
				var bar = pt.ctl().get("_volley_bar")
				var told := "%s | %s | %s" % [bar.head_now, bar.note_now, _last.get("top", "")]
				clicks.append([snappedf(open.t, 0.1), -1, told])
				why[told] = int(why.get(told, 0)) + 1
				open = {}
		elif s.seat_full_charge(seat) >= 1.0 and close:
			open = {"t": at}
			pt.click(MOUSE_BUTTON_LEFT)
		if at > 15.0 * (stills + 1) and stills < 3:
			stills += 1
			await still("gun%d" % stills)
	var good := clicks.filter(func(c): return c[1] >= 0.0)
	pt.report("whole_gun", {"ship": s.display_name(), "seat": seat, "vs": t.display_name() if is_instance_valid(t) else "dead", "secs": snappedf(now() - t0, 0.1),
		"first_shot_s": snappedf(first, 0.1), "on_aim": snappedf(on_aim / maxi(n, 1), 0.01), "volleys": good.size(), "dead_clicks": why,
		"dealt": roundi(hp0 - (pt.hp_sum(t) if is_instance_valid(t) else 0.0)), "won": t != null and (not is_instance_valid(t) or not t.alive), "died": not s.alive})


## Every place where the screen names a key, one still each, and the keys that
## matter pressed for real. With --moved-keys no old key may stand anywhere and
## every job must still work. Fly it with --galaxy and without.
func tour() -> void:
	var s = pt.ship()
	var ok := {}
	var t0 := now()
	_listen(t0)
	await pt.wait(1.0)
	await still("helm")
	await pt.tap(KEY_F1)
	await pt.wait(0.4)
	await still("helm_help")
	await pt.tap(KEY_F1)
	pt.key(KEY_TAB, true)
	await pt.wait(0.6)
	await still("helm_tab")
	pt.key(KEY_TAB, false)
	pt.key(Keybinds.key("cruise"), true)
	await pt.wait(3.0)
	ok["shift"] = s.boosting or s.cruise or s.cruise_state > 0
	await still("shift")
	pt.key(Keybinds.key("cruise"), false)
	await pt.wait(1.0)
	await pt.tap(Keybinds.key("jump"))
	await pt.wait(0.8)
	ok["jump"] = s.jump_note if s.jump_note != "" else s.jump_charge
	await still("jump")
	await pt.wait(1.0)
	if s.jump_charge > 0.0:
		await pt.tap(Keybinds.key("jump"))
	await pt.wait(0.5)
	await pt.tap(Keybinds.key("man"))
	await pt.wait(1.5)
	ok["stand"] = pt.me().get("walk", 0) == s.ship_id
	await still("stood")
	await pt.tap(KEY_F1)
	await pt.wait(0.4)
	await still("foot_help")
	await pt.tap(KEY_F1)
	var seen := {}
	for i in s.types.size():
		var fam: String = Defs.family(s.types[i])
		if seen.has(fam) or s.ghost[i] or s.hp[i] <= 0.0 or fam in ["hull", "armor", "corridor"]:
			continue
		seen[fam] = true
		_stand(s, i)
		await pt.wait(0.7)
		await still("at_" + fam)
	var r: int = s.types.find("reactor")
	if r >= 0:
		_stand(s, r)
		s.set_module_hp.rpc(r, s.max_hp[r] * 0.4)
		await pt.wait(0.7)
		await still("broken")
		var h: float = s.hp[r]
		pt.key(Keybinds.key("fix"), true)
		await pt.wait(2.0)
		await still("fixing")
		pt.key(Keybinds.key("fix"), false)
		ok["fix"] = s.hp[r] > h
	pt.key(Keybinds.key("peek_deck"), true)
	await pt.wait(0.5)
	await still("peek")
	pt.key(Keybinds.key("peek_deck"), false)
	_stand(s, _helm(s))
	await pt.wait(0.7)
	await pt.tap(Keybinds.key("man"))
	await pt.wait(1.0)
	ok["sit"] = pt.me().get("seat", "")
	await still("sat")
	pt.report("tour", ok)


func _helm(s: Node) -> int:
	for i in s.types.size():
		if Defs.family(s.types[i]) in ["helm", "bridge"]:
			return i
	return 0


func _stand(s: Node, i: int) -> void:
	pt.arena._put_on_foot(pt.multiplayer.get_unique_id(), s.ship_id, Interior.tile_center(Interior.nearest_walkable(s, s.cells[i])))
	pt.arena._sync_crew.rpc(pt.arena.crew)
