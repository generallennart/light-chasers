extends Node
## --eva-guard-test (vision 18 Dec): a lone human goes out on a spacewalk for
## 60 s of game time with an enemy about; the bots aboard must not fly the
## ship away. PASS = the ship stays within MAX_DRIFT m of where it was when
## the human left (it starts moving at 8 m/s (QA saw ~4) under the autopilot the pilot
## left on, QA r13; braking from that takes a few metres). Run: --offline --bots=1 --scenario=1 --eva-guard-test
## (add --eva-guard-off to see the drift without the guard). QA r14 case,
## a galaxy match where the galaxy bot navigates a ship nobody is aboard:
## --offline --galaxy --seed=21 --bots=1 --eva-guard-test

const SECS := 60.0
const MAX_DRIFT := 120.0   # braking from travel speed (galaxy run ~45 m)
const MAX_LATE := 5.0      # after that it holds: at most this in the last half
const WATCHDOG_MS := 150000

var arena: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for f in 90:
		await get_tree().physics_frame
	var me := multiplayer.get_unique_id()
	var own: Node = arena.ships.get(int(arena.crew[me].ship))
	if own == null:
		_done(["no own ship"])
		return
	# The test judges piloting, not survival: the ship can't be knocked out.
	own.set_meta("tutorial_safe", true)
	Engine.time_scale = 4.0
	var off := "--eva-guard-off" in OS.get_cmdline_user_args()
	# The suit floats well away on the far side from the enemy, so stray
	# shots don't end the walk (outside, one hit kills); still the crew of
	# this ship, still outside.
	var away: Vector3 = own.global_basis.x
	for id in arena.ships:
		if arena.ships[id].team != own.team:
			away = (own.global_position - arena.ships[id].global_position).normalized()
			break
	# QA r13: the pilot stood up mid-travel and left the autopilot holding
	# that movement; the walk starts with the ship still moving that way.
	own.autopilot = {"auto": 1, "hold_vel": -away * 8.0}
	own.velocity = -away * 8.0
	var out_at: Vector3 = own.global_position + away * 400.0
	arena.eva_start(me, out_at, Vector3.ZERO, own)
	if off:
		arena.evas[me]["from"] = 0
	var p0: Vector3 = own.global_position
	var t0: float = arena._time
	var far := 0.0
	var braked := false
	var p_half := Vector3.ZERO
	var late := 0.0
	var jumped := false
	var cruised := false
	var wall := Time.get_ticks_msec()
	while arena._time - t0 < SECS:
		await get_tree().process_frame
		# Any shot close by kills outside, by chance: the enemy flies, but fires none.
		for o in arena.ships.values():
			if o.team != own.team:
				o.online.fill(0)
				o.inputs["helm"] = o.inputs.get("helm", {}).merged({"volley": 0}, true)
				o.drones_down = PackedStringArray(o.seats().filter(func(q): return q != "helm"))
		if Time.get_ticks_msec() - wall > WATCHDOG_MS:
			_done(["no progress: game time %.0f of %.0f s after %d s real (match over or paused?)" % [arena._time - t0, SECS, WATCHDOG_MS / 1000]])
			return
		if not own.alive:
			_done(["own ship destroyed during the test (enemy fire), cannot judge"])
			return
		# The test judges piloting, not survival: keep the ship whole.
		for i in own.hp.size():
			if own.hp[i] > 0.0 and own.hp[i] < own.max_hp[i]:
				own.hp[i] = own.max_hp[i]
		if not arena.evas.has(me):
			_done(["the suit came back or died after %.0f s" % (arena._time - t0)])
			return
		arena.evas[me].air = 999.0   # the suit must outlast the test
		arena.evas[me].vel = Vector3.ZERO
		arena.crew[me].hp = 99999.0   # nor may a stray shell end it
		far = maxf(far, own.global_position.distance_to(p0))
		if arena._time - t0 < SECS * 0.5:
			p_half = own.global_position
		else:
			late = maxf(late, own.global_position.distance_to(p_half))
		braked = braked or own.inputs.get("helm", {}).has("hold_vel")
		if arena._time - t0 > 3.0:
			# (the first seconds may finish a cruise bleed; after that none)
			jumped = jumped or own.jump_charge > 0.0
			cruised = cruised or own.cruise
	Engine.time_scale = 1.0
	print("EVA GUARD: ship moved at most %.1f m in %.0f s, %.1f m in the last half (guard %s)" % [far, SECS, late, "OFF" if off else "on"])
	var fails := []
	if not off and far > MAX_DRIFT:
		fails.append("the bots flew the ship %.0f m away while its crew was outside" % far)
	if not off and late > MAX_LATE:
		fails.append("the ship kept moving (%.0f m in the last %.0f s) while its crew was outside" % [late, SECS * 0.5])
	if not off and not braked:
		fails.append("helm never held position while its crew was outside")
	if not off and (jumped or cruised):
		fails.append("the ship cruised or charged a jump while its crew was outside")
	_done(fails)


func _done(fails: Array) -> void:
	Engine.time_scale = 1.0
	if fails.is_empty():
		print("EVA GUARD TEST PASS")
		get_tree().quit(0)
	else:
		for f in fails:
			print("EVA GUARD FAIL: ", f)
		get_tree().quit(1)
