extends "res://scripts/dev/playtest.gd"
## Showcase capture (art thread, G 2026-12-10 17:18): one real duel by a
## black hole, played through real input in the real game and its camera.
## You lock on and circle a bot enemy, inching toward the hole; your
## thrusters get shot off while you are diving after it; it breaks away and
## jumps out while you coast in, cross the horizon and see the outside shrink
## to a circle overhead. Only the opening placement and the enemy's last aim
## and getaway are staged; physics, hits, the horizon and the inside view are
## the game's own.
## Run (xvfb, opengl3, --write-movie, --fixed-fps 30):
##   -- --offline --galaxy --pirates=0 --seed=5 --lab-start=blackhole --playtest=showcase
## Optional: --sc-start=1150 (m from the hole) --sc-log

var g := 0.0               # game seconds (fixed fps makes it the movie clock)
var start_r := 1150.0
var logging := false
var H := Vector3.ZERO      # hole centre
var axis := Vector3.UP
var me_ship: Node = null
var foe: Node = null
var foe_free := false      # past this, the driver flies the enemy (its getaway)
var foe_dir := Vector3.ZERO
var hp0: Array = []        # your parts' starting hp: non-engines never drop below 60 %
var engines: Array = []
var engines_gone := false
var hole: Dictionary = {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sc-start="):
			start_r = float(a.trim_prefix("--sc-start="))
		elif a == "--sc-log":
			logging = true
	super._ready()


func _physics_process(d: float) -> void:
	g += d
	if foe and is_instance_valid(foe) and foe.alive:
		# Staged moves fly through the autopilot slot the arena already
		# honours ("hold_vel": the ship thrusts toward that velocity).
		if foe_free:
			var local: Vector3 = foe.global_basis.inverse() * foe_dir
			var turn := Vector3(clampf(local.y * 3.0, -1, 1), clampf(-local.x * 3.0, -1, 1), 0.0)
			foe.autopilot = {"hold_vel": foe_dir * 170.0, "turn": turn}
		elif foe.autopilot.has("hold_vel"):
			foe.autopilot = {}
	if me_ship and is_instance_valid(me_ship) and hp0.size() == me_ship.hp.size():
		# The clip is about falling, not dying to guns: hits dent and darken
		# the hull, but only the engines can actually go.
		for i in hp0.size():
			if not i in engines and not me_ship.ghost[i]:
				me_ship.hp[i] = maxf(me_ship.hp[i], hp0[i] * 0.6)
			elif engines_gone:
				me_ship.hp[i] = 0.0
	if engines_gone and me_ship and is_instance_valid(me_ship) and me_ship.alive and not me_ship.has_meta("infall"):
		# Engines gone: the arcade drag and the frame-drag kick would leave a
		# dead ship hanging or fling it out; the clip shows the fall a real
		# hole gives, a tightening spiral that speeds up toward the horizon.
		var rv: Vector3 = me_ship.global_position - H
		var r := rv.length()
		var rad := rv / r
		var tang := axis.cross(rad).normalized()
		var k := clampf((920.0 - r) / 200.0, 0.0, 1.0)
		var want := -rad * lerpf(45.0, 95.0, k) + tang * lerpf(40.0, 70.0, k)
		me_ship.velocity = me_ship.velocity.lerp(want, clampf(2.0 * d, 0.0, 1.0))
	if int(g) != int(g - d) and me_ship:
		for id in arena.ships:
			var o = arena.ships[id]
			if is_instance_valid(o) and o != me_ship and o != foe and o.global_position.distance_to(H) < 20000.0 and not o.design.get("base", false):
				o.global_position += Vector3(0, 40000.0, 0)
	if logging and int(g * 2.0) != int((g - d) * 2.0) and me_ship:
		print("[sc] t %.1f r %.0f v %.0f in %.0f foe %.0f hp %.0f infall %s" % [g, (me_ship.global_position - H).length(),
			me_ship.velocity.length(), -me_ship.velocity.dot((me_ship.global_position - H).normalized()),
			foe.global_position.distance_to(me_ship.global_position) if foe else -1.0, hp_sum(me_ship), me_ship.has_meta("infall")])


func until(t: float) -> void:
	while g < t:
		await get_tree().physics_frame


func _run() -> void:
	var quit_at := 42.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sc-secs="):
			quit_at = float(a.trim_prefix("--sc-secs="))
	_quit_after(quit_at)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sc-shots="):
			for t in a.trim_prefix("--sc-shots=").split(","):
				_shot_at(float(t))
	await until(0.3)
	while arena.match_rules == null or arena.match_rules.galaxy == null:
		if g > 5.0:
			print("[sc] no galaxy match")
			return
		await get_tree().physics_frame
	me_ship = ship()
	var gx = arena.match_rules.galaxy if arena.match_rules else null
	if gx == null:
		print("[sc] no galaxy")
		return
	var s: Dictionary = gx.system(gx.system_of(me_ship.global_position))
	var hs: Array = gx.phenomena.holes(s)
	if hs.is_empty():
		print("[sc] no hole here: ", s.type)
		return
	hole = hs[0]
	H = hs[0].pos
	axis = hs[0].axis
	# Bigger ships for the showcase (G: "pick a better ship. bigger"): a
	# Vanguard for you, a Ravager for them; the starter shuttles park far off.
	var old_me: Node = me_ship
	var my_id: int = arena.spawn_ship_at(old_me.team, "Dart", {}, old_me.global_position, 0.0)
	var foe_team := 1 if old_me.team != 1 else 2
	var foe_id: int = arena.spawn_ship_at(foe_team, "Ranger", {}, old_me.global_position + Vector3(300, 0, 0), 0.0)
	await until(g + 0.2)
	me_ship = arena.ships[my_id]
	foe = arena.ships[foe_id]
	arena._put_in_seat(multiplayer.get_unique_id(), my_id, "helm")
	# Opening placement (before the clip's first second): both ships above
	# the disc, a few hundred metres apart, the hole off to the side.
	var out: Vector3 = me_ship.global_position - H
	out = (out - axis * out.dot(axis)).normalized()
	var side := axis.cross(out).normalized()
	me_ship.global_position = H + out * start_r + axis * 330.0
	foe.global_position = H + (out * cos(0.09) + side * sin(0.09)) * (start_r + 60.0) + axis * 350.0
	me_ship.look_at(foe.global_position, axis)
	foe.look_at(me_ship.global_position, axis)
	me_ship.velocity = Vector3.ZERO
	foe.velocity = Vector3.ZERO
	foe.target_id = me_ship.ship_id
	print("[sc] me %s foe %s hole r_h %.0f" % [me_ship.display_name(), foe.display_name(), float(hs[0].horizon)])
	hp0 = me_ship.hp.duplicate()
	for i in me_ship.types.size():
		if Defs.family(me_ship.types[i]) == "thruster" and not me_ship.ghost[i]:
			engines.append(i)
	var thr: Array = engines.duplicate()
	if logging:
		print("[sc] parts ", me_ship.types, " engines ", engines)
	# 1. Lock on and circle, dodging both ways, guns going whenever charged.
	await until(1.0)
	await click(MOUSE_BUTTON_RIGHT)
	_fire_loop(1.5, 16.0)
	for step in [[KEY_A, 1.0, 4.0], [KEY_D, 4.0, 7.5], [KEY_E, 6.0, 7.0], [KEY_W, 7.5, 8.3], [KEY_A, 8.3, 10.8], [KEY_Q, 9.0, 9.8], [KEY_D, 10.8, 12.5]]:
		_hold(step[0], step[1], step[2])
	# 2. The enemy dives past the hole; you chase it inward at full burn,
	# and its gunners go for your engines.
	await until(12.5)
	var fo: Vector3 = foe.global_position - H
	var fout := (fo - axis * fo.dot(axis)).normalized()
	foe_dir = (axis.cross(fout).normalized() * 0.3 - fout * 0.95 - axis * 0.15).normalized()
	foe_free = true
	_hold(KEY_W, 12.6, 17.0)
	await until(14.8)
	foe_free = false
	for k in 20:
		foe.target_module = thr[k % thr.size()]
		await until(14.8 + k * 0.1)
	# 3. Whatever thrusters are left go in the next salvo (the game's own
	# part loss: they break away as wrecks).
	for k in thr.size():
		var i: int = thr[k]
		await until(16.8 + k * 0.18)
		if me_ship.ghost[i] or me_ship.hp[i] <= 0.0:
			me_ship.hp[i] = 0.0
			continue
		var at: Vector3 = me_ship.global_transform * me_ship.cell_pos(i)
		me_ship.hp[i] = 0.0
		arena._impact.rpc(at, arena.IMPACT_HULL, foe.ship_id, foe.team, "helm", me_ship.ship_id, i, 60.0, true)
		if not me_ship.ghost[i]:
			me_ship._destroy_part(i)
		me_ship.break_off_loose(arena, i)
	engines_gone = true
	# 4. It breaks off and jumps away; you keep looking at it as you fall.
	foe_dir = ((foe.global_position - H).normalized() + axis * 0.3).normalized()
	foe_free = true
	# Its jump drive spools (the game's jump needs a gate in range; the
	# showcase skips only that range check) and it is gone.
	await until(21.0)
	if foe.alive:
		gx._jump_flash.rpc(foe.global_position, foe.global_position)
		gx.on_jump(foe, -1)


func _hold(k: Key, t0: float, t1: float) -> void:
	await until(t0)
	key(k, true)
	await until(t1)
	key(k, false)


func _fire_loop(t0: float, t1: float) -> void:
	await until(t0)
	while g < t1:
		if me_ship.seat_full_charge("helm") >= 1.0:
			await click(MOUSE_BUTTON_LEFT)
		await until(g + 0.4)


func _shot_at(t: float) -> void:
	await until(t)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/hero/shot_%s.png" % str(t))


func _quit_after(t: float) -> void:
	await until(t)
	get_tree().quit()
