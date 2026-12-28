extends Node
## Guard for bot teams and field posts (scripts/match/bot_posts.gd):
##   --offline --galaxy --economy --spectate --pirates=0 --seed=3 --field-posts --bot-posts-test
## Ends with "BOT POSTS TEST PASSED" or "... FAILED: why".

const Bot := preload("res://scripts/combat/bot.gd")

var arena: Node
var rules: Node
var g: Node
var sys := 0
var home: Node


func _ready() -> void:
	_run.call_deferred()


func _fail(why: String) -> void:
	print("BOT POSTS TEST FAILED: ", why)
	get_tree().quit(1)


func _wait(secs: float, until := func(): return false) -> bool:
	var t0: float = rules.clock
	while rules.clock - t0 < secs:
		await get_tree().physics_frame
		if until.call():
			return true
	return false


func _clear() -> void:
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not Outpost.is_base(o):
			o.queue_free()
			arena.ships.erase(id)
	arena.economy.prints.clear()


func _ship(team: int, design: String, at: Vector3) -> Node:
	return arena.ships[arena.spawn_ship_at(team, design, rules.with_jump_drive(DesignLib.get_design(design)), at, 0.0, sys)]


func _goals() -> Array:
	return arena.ships.values().filter(func(s): return s.team == 0 and not Outpost.is_base(s)).map(func(s): return rules.st_prev(s))


func _run() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	Net.settings["bot_raid_minute"] = 999.0
	Net.settings["bot_patrol_minute"] = 0.0
	await get_tree().create_timer(2.0).timeout
	rules = arena.match_rules
	g = arena.galaxy
	home = rules.home_base(0)
	sys = g.ship_system(home)
	arena.economy.team_bots_on = false
	_clear()
	await get_tree().physics_frame
	var bp: BotPosts = rules.bot_posts
	if bp == null:
		return _fail("no bot_posts in a match with --field-posts")
	var at: Vector3 = home.global_position + Vector3(14000, 600, 0)
	for k in 200:
		at = home.global_position + Vector3.RIGHT.rotated(Vector3.UP, k * 2.4) * (12000.0 + 100.0 * k)
		if arena.economy.posts.refusal(1, at, sys) == "" and arena.rocks_near(at, sys).is_empty() and (g.phenomena == null or g.phenomena.sight_limit(at, sys) > 4000.0):
			break
	var post: Node = arena.economy.posts.raise(1, at, 0.0, sys)
	arena.economy.posts.finish(post)
	arena.economy.posts.buy(post, "guns")
	arena.economy.posts.finish(post)

	if "--patrol-trip" in OS.get_cmdline_user_args():
		post.queue_free()
		arena.ships.erase(post.ship_id)
		await _trip()
		return
	# Nobody has seen it: nobody goes.
	_ship(0, "Ranger", home.global_position + Vector3(0, 300, 1200))   # the lowest id stays at home
	var big := _ship(0, "Vanguard", home.global_position + Vector3(0, 300, 1600))
	await _wait(20.0)
	if "strike" in _goals() or "strike_gather" in _goals() or bp.known[0].has(post.ship_id):
		return _fail("a post nobody saw is known or raided: %s" % str(_goals()))

	# A small ship sees it and is gone again; the frigate sets out, the guard stays.
	var eye := _ship(0, "Dart", at + Vector3(0, 0, 1300))
	if not await _wait(10.0, func(): return bp.known[0].has(post.ship_id)):
		return _fail("a Dart 1.3 km from the post and its team does not know it (%s, contacts %s, %s)" % [eye.alive, g.contacts.get(0, []), post.ship_id])
	# The small ship itself keeps out of its reach, whatever lies behind it.
	var via: Vector3 = bp.way(eye, at + Vector3(0, 0, -3000))
	if via.distance_to(at) < BotPosts.REACH or bp.way(eye, at + Vector3(0, 0, 200)).distance_to(at) < BotPosts.REACH or not bp.covered(eye, at + Vector3(300, 0, 0)):
		return _fail("a Dart flies under the guns (%.0f m)" % via.distance_to(at))
	if bp.may_shoot(eye, post):
		return _fail("a Dart passing by picks the post as its target")
	eye.queue_free()
	arena.ships.erase(eye.ship_id)
	if not await _wait(10.0, func(): return rules.st_prev(big) == "strike_gather"):
		return _fail("a frigate, a known post, and the goals are %s (weight %.0f, free %d, raids %s)" % [str(_goals()), BotPosts.weight(big), bp.free_ships(0).size(), str(arena.ships.values().map(func(s): return [s.display_name(), s.team, s.alive, s.get_meta("last_harm", ""), s.global_position, EconDefs.design_value(s.design), DesignLib.class_of(s.design.cells), rules._armed(s), rules._bot_flies(s)])) + str(bp.raids)])
	if "strike_gather" == _goals()[0]:
		return _fail("the home guard goes along")
	print("bot posts: unseen left alone, seen: the frigate gathers, the guard stays")

	# A corvette that waits at the meeting place does not give up on a frigate
	# that is still on its way (in four matches of five it did, 24 Dec).
	var early := _ship(0, "Ranger", rules.gather_at(0, at, sys))
	if not await _wait(20.0, func(): return rules.st_prev(early) == "strike_gather" and bp.raids[0].since >= 0.0):
		return _fail("a corvette at the meeting place does not wait there (%s, %s)" % [rules.st_prev(early), bp.raids])
	bp.raids[0].since -= 400.0
	await _wait(3.0)
	if not bp.raids.has(0) or bp.rest.get(0, {}).has(post.ship_id):
		return _fail("the first one gives up while the frigate is on its way")
	early.queue_free()
	arena.ships.erase(early.ship_id)

	# A lone corvette does not.
	big.queue_free()
	arena.ships.erase(big.ship_id)
	var small := _ship(0, "Ranger", home.global_position + Vector3(0, 300, 1600))
	await _wait(16.0)
	if rules.st_prev(small) in ["strike", "strike_gather"]:
		return _fail("one corvette goes for a post")

	# The frigate again, already where they gather: it goes in and stops at silent.
	small.queue_free()
	arena.ships.erase(small.ship_id)
	big = _ship(0, "Vanguard", rules.gather_at(0, at, sys))
	Storage.current.stock_default(big)
	if not await _wait(40.0, func(): return rules.st_prev(big) == "strike"):
		return _fail("at the gathering place and it does not go in: %s, %s" % [str(_goals()), bp.raids])
	post.shield_hp = 0.0
	g.place(big, sys, at + Vector3(1500, 100, 0))
	# It does not go on shooting at a part that something else stands in front of.
	await _wait(60.0, func(): return big.target_id == post.ship_id and big.target_module >= 0)
	var shut := range(post.types.size()).filter(func(i): return post.hp[i] > 0.0 and Defs.family(post.types[i]) in ["laser", "cannon", "reactor", "shield"] and not Bot._open_to(big, post, i))
	if not shut.is_empty():
		big.target_module = shut[0]
		await _wait(Bot.STAFF_LOOK + 1.0, func(): return Hulk.is_wreck(post) or not big.alive or big.target_module != shut[0])
		if big.alive and post.hp[shut[0]] > 0.0 and big.target_module == shut[0] and not Bot._open_to(big, post, shut[0]):
			return _fail("the frigate shoots at a part it can't reach (%s)" % post.types[shut[0]])
	print("bot posts: %d parts of the post are out of the frigate's reach" % shut.size())
	if not await _wait(400.0, func(): return Hulk.is_wreck(post) or not big.alive):
		return _fail("400 s and the post still shoots, goals %s, %.0f m away" % [str(_goals()), big.global_position.distance_to(at)])
	if not big.alive:
		return _fail("the frigate died (it wins 10 of 12: try another seed)")
	await _wait(6.0)
	if rules.st_prev(big) in ["strike", "strike_gather"] or big.target_id == post.ship_id:
		return _fail("the post is silent and the frigate is still at it (%s)" % rules.st_prev(big))
	print("bot posts: silenced, then left alone")
	# Its owner brings it back to life: it is a post they know again.
	post.wreck = -1.0
	post.alive = true
	post.hp[post.types.find("reactor")] = post.max_hp[post.types.find("reactor")]
	if bp._best(0, big) != post.ship_id:
		return _fail("a post that lives again is forgotten")
	# Before it gathers for an Outpost raid a frigate takes the post it knows; a
	# post that held, or that is silent, stops nobody.
	Net.settings["bot_raid_minute"] = 0.0
	g.place(big, sys, home.global_position + Vector3(0, 300, 1600))
	if not await _wait(20.0, func(): return rules.st_prev(big) == "strike_gather"):
		return _fail("a frigate sets out for an Outpost past a post it knows (%s, %s)" % [rules.st_prev(big), bp.raids])
	bp.raids.clear()
	bp.rest[0] = {post.ship_id: rules.clock + 600.0}
	if not await _wait(20.0, func(): return rules.st_prev(big) == "gather"):
		return _fail("a post that held keeps the frigate from the Outpost (%s, %s)" % [rules.st_prev(big), bp.raids])
	Net.settings["bot_raid_minute"] = 999.0
	bp.rest.clear()
	print("bot posts: a known post on the way comes before the Outpost, once")
	post.queue_free()
	arena.ships.erase(post.ship_id)

	if not await _round(bp):
		return

	# A post of ours is hit: it calls, two of three come, one stays.
	_clear()
	at = home.global_position + (at - home.global_position).normalized() * 6000.0
	post = arena.economy.posts.raise(0, at, 0.0, sys)
	arena.economy.posts.finish(post)
	for k in 3:
		_ship(0, "Ranger", home.global_position + Vector3(0, 300, 1200 + 300 * k))
	var foe := _ship(1, "Ranger", at + Vector3(900, 0, 0))
	ShipSystems.mark_foe_hit(post, 1)
	if not await _wait(5.0, func(): return bp.attacked(post.ship_id)):
		return _fail("our post is hit and it never calls")
	await _wait(3.0, func(): return _goals().count("help") == 2)
	if _goals().count("help") != 2:
		return _fail("the post calls and the goals are %s (attacker %s)" % [str(_goals()), "alive" if foe.alive else "dead"])
	if not arena.economy.posts.snapshot()[post.ship_id].hit:
		return _fail("the map does not hear of the attack")
	print("bot posts: a call brings two of three")
	# All a team has left is a silent post: it is out (vision 24 Dec).
	for o in arena.ships.values():
		if o.team == 0 and o != post:
			o.alive = false
	post.set_module_hp(post.types.find("reactor"), 0.0)
	post._check_destroyed(arena)
	if not Hulk.is_wreck(post) or not await _wait(5.0, func(): return rules.out.has(0)):
		return _fail("a silent post keeps its team in the match")
	print("bot posts: a silent post keeps nobody in the match")
	print("BOT POSTS TEST PASSED")
	get_tree().quit(0)


## A post stands as near an Exchange as the rules let it: farther than a ship
## there senses. The patrol flies round the Exchange and finds it.
func _round(bp: BotPosts) -> bool:
	_clear()
	var way: Array = g.route(sys, g.ship_system(rules.home_base(1)))
	var mid: int = way[(way.size() - 1) / 2] if way.size() > 1 else sys
	var shop: Vector3 = rules.bot_places(mid)[0]
	var hid := Vector3.INF
	for k in 200:
		hid = shop + Vector3.RIGHT.rotated(Vector3.UP, k * 2.4) * (3520.0 + 10.0 * k)
		if arena.economy.posts.refusal(1, hid, mid) == "" and arena.rocks_near(hid, mid).is_empty() and (g.phenomena == null or g.phenomena.sight_limit(hid, mid) > 3000.0):
			break
	var post: Node = arena.economy.posts.raise(1, hid, 0.0, mid)
	arena.economy.posts.finish(post)
	_ship(0, "Ranger", home.global_position + Vector3(0, 300, 1200))
	var scout := _ship(0, "Ranger", home.global_position + Vector3(0, 300, 1600))
	g.place(scout, mid, shop - (hid - shop).normalized() * 700.0 + Vector3(0, 300, 0))   # on the far side of it
	arena._time = rules.PATROL_LEG * (ceilf(arena._time / rules.PATROL_LEG / 8.0) * 8.0 + 5.0) + 1.0
	await get_tree().create_timer(0.2).timeout   # the match's clock follows
	var from: float = arena._time
	var turned := [0.0, scout.global_position - shop]
	if not await _wait(rules.PATROL_LEG - 5.0, func():
			var off: Vector3 = scout.global_position - shop
			turned[0] += Vector2(turned[1].x, turned[1].z).angle_to(Vector2(off.x, off.z))
			turned[1] = off
			return bp.known[0].has(post.ship_id)):
		_fail("a patrol at the Exchange never sees a post %.0f m from it (goal %s, %.0f m from the Exchange, %.0f degrees round)" % [hid.distance_to(shop), rules.st_prev(scout), scout.global_position.distance_to(shop), rad_to_deg(turned[0])])
		return false
	print("bot posts: a patrol flying round the Exchange finds a post %.0f m from it after %.0f s, %.0f degrees round, %.0f m out" % [hid.distance_to(shop), arena._time - from, absf(rad_to_deg(turned[0])), turned[1].length()])
	post.queue_free()
	arena.ships.erase(post.ship_id)
	bp.known[0].clear()
	return true


## --patrol-trip: a patrol that sets out from home gets to the Exchange of the
## front system and flies round it before its orders send it elsewhere.
func _trip() -> void:
	_clear()
	var from: Node = rules.home_base(1)
	var there: int = g.ship_system(from)
	var way: Array = g.route(there, sys)
	var mid: int = way[(way.size() - 1) / 2]
	var shop: Vector3 = rules.bot_places(mid)[0]
	var all := []
	for n in ["Dart", "Ranger", "Ranger", "Vanguard"]:
		all.append(arena.ships[arena.spawn_ship_at(1, n, rules.with_jump_drive(DesignLib.get_design(n)), from.global_position + Vector3(0, 300, 900 + 200 * all.size()), 0.0, there)])
	arena._time = rules.PATROL_LEG * 5.0 + 1.0
	await get_tree().create_timer(0.2).timeout
	var t0: float = rules.clock
	var near := func() -> bool: return all.any(func(o): return o.alive and g.ship_system(o) == mid and o.global_position.distance_to(shop) < rules.LOOK_ROUND * 1.2)
	if not await _wait(rules.PATROL_LEG * 2.0 - rules.LOOK_TIME * 0.7, near):
		return _fail("no patrol reached the Exchange before its orders changed: %s" % [all.map(func(o): return [rules.st_prev(o), g.ship_system(o)])])
	var took: float = rules.clock - t0
	await _wait(rules.LOOK_TIME * 0.6)
	if not near.call():
		return _fail("the patrol came to the Exchange and left at once")
	print("bot posts: a patrol from home is at the Exchange after %.0f s and flies round it" % took)
	print("BOT POSTS TEST PASSED")
	get_tree().quit(0)
