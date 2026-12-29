extends "res://scripts/dev/playtest.gd"
## Guard and stills: how near a ship is to its end (NearEnd). Your last cockpit at
## 53 % and 28 %, a second one beside it, too little of the ship left, the target's
## ring, the same on foot, and what the death line and the replay say.
## Run: -- --offline --no-loading --test-mode --lab-enemy-count=2 --bots=4
##   --my-ship=Ranger --enemy-ship=Vanguard --playtest=near-end --near-out=/tmp/x
## Prints "NEAR END GUARD OK", or the fails.

var _fails := []
var _out := "/tmp/near"


var _thin = null   # the seat's tile while its room holds little air (a big ship's room takes long to empty)


func _physics_process(_d: float) -> void:
	if ship() != null:   # the dummies never shoot: the fight goes on all the same
		ship().set_meta("foe_hit_t", arena._time)
	if _thin != null and ship() != null:
		ship().air[_thin] = 12.0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)


func _still(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s_%s.png" % [_out, name])


func _part(s: Node, kind: String) -> int:
	return NearEnd.last_of(s, kind)


func _hurt(s: Node, i: int, f: float) -> void:
	s.hp[i] = s.max_hp[i] * f


## A way from the ship to a shooter from whom turning away helps part i, ZERO for none.
func _open_side(s: Node, i: int) -> Vector3:
	for d: Vector3 in [Vector3(-0.3, 0, -1), Vector3(0.3, 0, -1), Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.BACK, Vector3(0, 1, -1), Vector3(0, -1, -1), Vector3(1, 1, 0), Vector3(-1, 1, 0)]:
		if NearEnd.turning_helps(s, i, s.global_position + s.global_transform.basis * d.normalized() * 190.0):
			return d.normalized()
	return Vector3.ZERO


func _run() -> void:
	while ship() == null:
		await get_tree().process_frame
	await frames(20)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--near-out="):
			_out = a.trim_prefix("--near-out=")
	var s: Node = ship()
	var c: Node = ctl()
	var foes := []
	for id in arena.ships:
		if arena.ships[id].team != s.team:
			foes.append(arena.ships[id])
	for k in foes.size():
		foes[k].global_position = s.global_position + s.global_transform.basis * Vector3(-50.0 + 110.0 * k, 10.0 + 8.0 * k, -190.0 - 60.0 * k)
	var brain := _part(s, "brain")
	var heart := _part(s, "heart")
	_check(brain >= 0, "no single cockpit on %s" % s.display_name())
	_check(NearEnd.look(s).is_empty(), "a whole ship is told to be near its end")
	c._fx.last_shooter = foes[0].ship_id
	await click(MOUSE_BUTTON_RIGHT)
	await wait(1.0)
	c._show_notice("GUN 1 BROKEN")
	c._show_notice("YOUR Corvette Ranger IS A WRECK: go aboard and shut its reactor down, or lose it")
	await wait(0.3)
	_hurt(s, brain, 0.53)   # over whatever stands there
	await wait(0.6)
	_check(str(c.plates.now.get("text", "")).begins_with("%s 53 %%: lose it" % Clarity.brain_word(s)), "at 53 %% the plate reads '%s'" % c.plates.now.get("text", ""))
	_check(c._split.rings_drawn.any(func(r): return r[1] == s.ship_id and r[2] == brain), "no ring on your cockpit at 53 %")
	await _still("own53")
	_hurt(s, brain, 0.47)
	await wait(0.3)
	_check(str(c.plates.now.get("text", "")).contains(" 47 %: lose it"), "the share does not run along: '%s'" % c.plates.now.get("text", ""))
	await wait(5.0)
	_check(not NearEnd.is_line(str(c.plates.now.get("text", ""))), "the plate still stands after 5 s")   # the wreck's line that waited ends in "or lose it" too
	await _still("own53_later")
	_hurt(s, brain, 0.28)
	await wait(0.6)
	_check(str(c.plates.now.get("text", "")).contains(" 28 %: lose it"), "at 28 %% the plate reads '%s'" % c.plates.now.get("text", ""))
	await _still("own28")
	# No air in the cockpit too: one order on the screen, the air only its seconds.
	# Shot from a side where turning helps: today's Ranger has its cockpit behind armour,
	# from ahead turning is no use, its line gives no order and the air rightly keeps its own.
	var ahead: Vector3 = foes[0].global_position
	_check(not NearEnd.turning_helps(s, brain, ahead) or NearEnd.ordering, "turning helps and the line does not say so")
	var open_side := _open_side(s, brain)
	_check(open_side != Vector3.ZERO, "from no side does turning help this ship: nothing tested")
	foes[0].global_position = s.global_position + s.global_transform.basis * open_side * 190.0
	var tile: Vector3i = ShipInterior.seat_tile(s, "helm")
	_hurt(s, brain, 1.0)
	await wait(0.5)
	s.breaches = {tile: 0.0}
	_thin = tile
	await wait(1.0)
	_check(not c.walk_hud.air_drawn.is_empty() and not c.walk_hud.air_small, "no air alone: its plate is not the large one: %s" % [c.walk_hud.air_drawn])
	_hurt(s, brain, 0.28)
	await wait(0.6)
	_check(NearEnd.ordering and c.walk_hud.air_small, "two large plates with an order each: %s, %s, fight %s worse %s shooter %s turn %s in %s" % [c.walk_hud.air_drawn, c.plates.now, Clarity.fight_now, c._worse_order(), c._fx.last_shooter, NearEnd.turning_helps(s, brain, foes[0].global_position), c._incoming.text])
	await _still("no_air")
	# The air has the order when you last less than 6 s, not at a share of your health.
	await time_until(func(): return Hazards.breath(s, tile, arena.crew[1]).hurts, 8.0)
	_hurt(s, brain, 1.0)
	await wait(0.3)
	arena.crew[1]["hp"] = Skill.top_hp(arena.crew[1]) * 0.24   # lasts 7 s
	_hurt(s, brain, 0.28)
	c.near_end = NearEnd.new()
	await wait(0.3)
	_check(c.life_left >= Hazards.GET_OUT and NearEnd.ordering and c.walk_hud.air_small, "you last %.1f s and the air has the order: %s, %s" % [c.life_left, c.walk_hud.air_drawn, c.plates.now.get("text", "")])
	arena.crew[1]["hp"] = Skill.top_hp(arena.crew[1]) * 0.17
	await wait(0.5)
	_check(c.life_left < Hazards.GET_OUT, "at 17 %% of your health you last %.1f s" % c.life_left)
	_check(c.walk_hud.dying_now() and not c.walk_hud.air_small and not NearEnd.ordering, "dying of it: the air's plate is not back alone: %s, %s" % [c.walk_hud.air_drawn, c.plates.now.get("text", "")])
	await _still("dying")
	arena.crew[1]["hp"] = Skill.top_hp(arena.crew[1])
	await wait(0.4)
	_check(c.way_out_first and not NearEnd.ordering, "the order flips back within 3 s")
	arena.crew[1]["hp"] = Skill.top_hp(arena.crew[1])
	s.breaches = {}
	_thin = null
	for k in s.air:
		s.air[k] = 100.0
	# The reactor is nearer now.
	_hurt(s, brain, 1.0)
	_hurt(s, heart, 0.25)
	await wait(0.6)
	_check(NearEnd.look(s).get("part", -1) == heart, "the weaker of the two is not the one told")
	_check(str(c.plates.now.get("text", "")).begins_with("REACTOR") or str(c.plates.now.get("text", "")).begins_with("POWER CORE"), "the reactor is nearer and the plate reads '%s'" % c.plates.now.get("text", ""))
	await _still("reactor25")
	_hurt(s, heart, 1.0)
	# Two cockpits: the first one lost ends nothing.
	var was: String = s.types[heart]
	s.types[heart] = s.types[brain]
	_hurt(s, brain, 0.2)
	_check(NearEnd.look(s).get("kind", "") != "brain", "a ship with two cockpits is told about the first")
	s.types[heart] = was
	_hurt(s, brain, 1.0)
	# The target's ring, no number.
	var t: Node = target()
	if t == null:
		t = foes[0]
	_hurt(t, _part(t, "brain"), 0.45)
	await wait(5.0)
	_check(c._split.rings_drawn.any(func(r): return r[1] == t.ship_id), "no ring on the target's cockpit at 45 %")
	await _still("target45")
	_hurt(t, _part(t, "brain"), 0.2)
	await wait(0.4)
	await _still("target20")
	# On foot: the row leads in the bar.
	_hurt(s, brain, 0.28)
	await tap(KEY_F)
	await wait(2.0)
	_check(c.window_ringed == brain, "no ring on the picture of your ship on foot")
	await _still("foot28")
	# Its end, from a real shot on record.
	s.set_meta("last_harm", "Cannon M from " + foes[0].display_name())
	_hurt(s, brain, 0.0)
	s._check_destroyed(arena)
	await wait(1.0)
	var head: String = c._hud.text.get_slice("\n", 0)
	_check(head.ends_with(": your %s was lost" % Clarity.brain_word(s)), "the death line reads '%s'" % head)
	await _still("lost")
	print("NEAR END " + head)
	print("NEAR END GUARD OK" if _fails.is_empty() else "NEAR END GUARD FAILS:\n  " + "\n  ".join(_fails))
	get_tree().quit(0 if _fails.is_empty() else 1)
