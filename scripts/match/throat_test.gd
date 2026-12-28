extends Node
## --throat-test (needs --system-pick=tangle): what follows a target in tangled
## space lets go when a throat comes between the two (vision 24 Dec: another
## hollow counts like another system). Lock, hook, bot's gun, fighting drone and
## homing missile, and the pilot's words for it. With --throats-open the rule is
## off and the test must fail.

const Bot := preload("res://scripts/combat/bot.gd")

var rules: Node
var arena: Node
var galaxy: Node
var sys := -1
var me: Node
var foe: Node
var fails: Array[String] = []


func _check(ok: bool, what: String) -> void:
	print("throat: %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		fails.append(what)


func run(r: Node) -> void:
	rules = r
	arena = r.arena
	galaxy = r.galaxy
	await get_tree().create_timer(1.0).timeout
	for sy in galaxy.data.systems:
		if sy.has("tangle"):
			sys = int(sy.id)
	if sys < 0:
		return _end("no tangled space in this galaxy")
	# A throat whose way out is another hollow (never the one-way mouth).
	var ths: Array = galaxy.system(sys).tangle.throats
	var via := -1
	for i in ths.size():
		if int(ths[i].to) >= 0 and not ths[i].get("exit_only", false) and int(ths[int(ths[i].to)].h) != int(ths[i].h) and via < 0:
			via = i
	if via < 0:
		return _end("no throat between two hollows")
	var mouth: Vector3 = galaxy.to_world(sys, ths[via].pos)
	var hollow: Dictionary = galaxy.system(sys).tangle.hollows[int(ths[via].h)]
	var inward: Vector3 = (hollow.pos - ths[via].pos).normalized()
	var near: Vector3 = mouth + inward * (float(ths[via].r) + 180.0)
	me = arena.ships[arena.spawn_design(0, "Hive", near, 0.0, 0, {}, sys)]
	foe = arena.ships[arena.spawn_design(1, "Dart", near + inward.cross(Vector3.UP).normalized() * 90.0, 0.0, 0, {}, sys)]
	for s in [me, foe]:
		s.set_meta("no_bots", true)
	await _frames(3)

	# 1. Side by side: everything holds.
	_hold(near)
	_check(arena.same_space(me, foe), "two ships in one hollow reach each other")
	_check(me.lock_ok(arena), "the lock holds in one hollow")
	_check(galaxy.lock_lost_words(me, foe) == "", "no words about a throat while the lock holds")
	_check(OutDrones._in_reach(arena, me, foe), "a fighting drone may go for it")
	_check(int(_missile(near).target) == foe.ship_id, "a homing missile keeps its target")

	# 2. The Dart goes through the throat before your eyes.
	_hook()
	await _through(foe, mouth)
	_check(galaxy._hollow_near(sys, foe.global_position) != galaxy._hollow_near(sys, me.global_position), "the Dart came out in another hollow")
	_check(me.target_id != foe.ship_id and not _lock_on(foe), "the lock ends at the throat")
	_check(me.hook_on == "", "the hook lets go")
	_check(not OutDrones._in_reach(arena, me, foe), "the fighting drone gives it up")
	_check(int(_missile(near).target) == 0, "the homing missile flies on straight")
	_check(not Bot.sees(me, foe, arena), "a bot's guns let go")
	_check(galaxy.lock_lost_words(me, foe) == "LOCK LOST: %s went through a throat" % Sides.named(foe), "seen: '%s'" % galaxy.lock_lost_words(me, foe))
	# What anybody orders from here on is refused as well.
	me.target_id = foe.ship_id
	galaxy._drop_far_locks()
	_check(me.target_id == 0, "a target set by hand does not stay")

	# 3. The same, too far off in the fog to see the mouth.
	me.global_position = mouth + inward * (float(ths[via].r) + Phenomena.EMISSION_SIGHT + 300.0)
	_check(galaxy.lock_lost_words(me, foe) == "LOCK LOST: %s is out of sight" % Sides.named(foe), "unseen: '%s'" % galaxy.lock_lost_words(me, foe))

	# 4. You go through it yourself.
	galaxy.throat_last.clear()
	galaxy._tangle_cd.clear()
	_hold(near)
	_hook()
	await _through(me, mouth)
	_check(me.target_id == 0 and me.hook_on == "", "going through it yourself ends the lock and the hook too")
	_check(galaxy.lock_lost_words(me, foe) == "LOCK LOST: you went through a throat", "own: '%s'" % galaxy.lock_lost_words(me, foe))

	# 5. A free drone does not stay behind in the old hollow.
	_check(OutDrones._left_behind(me, foe.global_position), "a drone left behind comes along with its ship")
	# 6. Through the same throat after it: together again, and it can be locked.
	galaxy._tangle_cd.clear()
	await _through(foe, mouth)
	_check(arena.same_space(me, foe) and _lock_on(foe), "once both are through, the lock works again")
	_end("")


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Both ships stand still in front of the mouth, me locked on.
func _hold(near: Vector3) -> void:
	var side: Vector3 = Vector3.UP * 90.0
	me.global_position = near
	foe.global_position = near + side
	me.velocity = Vector3.ZERO
	foe.velocity = Vector3.ZERO
	me.target_id = foe.ship_id
	me.target_module = -1


func _hook() -> void:
	me.hook_mod = 0
	me.hook_len = 600.0
	me.hook_on = "ship:%d:0" % foe.ship_id


## Host rules, one step: into the mouth and out on the other side.
func _through(s: Node, mouth: Vector3) -> void:
	s.global_position = mouth
	galaxy._step_tangle(s, sys, galaxy.system(sys), mouth - galaxy.system(sys).offset, Defs.game_time())
	await get_tree().process_frame


func _lock_on(t: Node) -> bool:
	var was: int = me.target_id
	me.target_id = t.ship_id
	var ok: bool = me.lock_ok(arena)
	me.target_id = was
	return ok


## A homing missile of mine beside me, flown for one step.
func _missile(at: Vector3) -> Dictionary:
	var weapon := ""
	for k in Defs.WEAPONS:
		if Defs.WEAPONS[k].has("homing") and weapon == "" and k != Warhead.WEAPON:
			weapon = k
	var p := {"pos": at, "vel": Vector3.UP * 60.0, "weapon": weapon, "team": me.team, "owner": me.ship_id, "seat": "", "target": foe.ship_id, "module": -1, "sys": sys, "age": 2.0}
	arena._home(p, Defs.WEAPONS[weapon], 0.05)
	return p


func _end(why: String) -> void:
	if why != "":
		fails.append(why)
	print("THROAT TEST PASSED" if fails.is_empty() else "THROAT TEST FAILED: %s" % "; ".join(fails))
	get_tree().quit(0 if fails.is_empty() else 1)
