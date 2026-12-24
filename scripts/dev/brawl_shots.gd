extends "res://scripts/dev/playtest.gd"
## A crowded fight close in, through the real camera and HUD: every enemy starts
## 180 to 420 m off, on all sides, your own ships beside you. The bots fight; you
## sit at the helm, first in free flight, then locked on. Hulls are thick, so the
## fight lasts. Prints who fires at you beside each still.
## Run: -- --offline --no-loading --test-mode --lab-my-count=3 --lab-enemy-count=4
##   --bots=1 --my-ship=Vanguard --enemy-ship=Ranger --playtest=brawl
##   --brawl-out=/tmp/x [--brawl-n=12] [--brawl-thick=1]
## With --brawl-trace it prints every half second how near your ship is to its
## end: its best cockpit, its best reactor, and what is left of the whole.

## Where the enemies start, seen from your nose: degrees round, metres off.
const FOES := [[-12.0, 260.0], [9.0, 340.0], [58.0, 220.0], [155.0, 300.0]]
const EVERY := 2.5


func _arg(key: String, other: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.trim_prefix(key + "=")
	return other


func _run() -> void:
	while ship() == null:
		await get_tree().process_frame
	for k in 20:
		await get_tree().process_frame
	var me: Node = ship()
	var at: Vector3 = me.global_position
	var nose: Vector3 = -me.global_transform.basis.z
	var foe := 0
	var own := 0
	var thick := float(_arg("--brawl-thick", "8"))
	for id in arena.ships:
		var s: Node = arena.ships[id]
		for i in s.hp.size():
			s.hp[i] *= thick
			s.max_hp[i] *= thick
		if s == me:
			continue
		var to: Vector3
		if s.team == me.team:
			own += 1
			to = at + me.global_transform.basis.x * (90.0 if own % 2 else -90.0) - nose * 30.0
		else:
			var f: Array = FOES[foe % FOES.size()]
			foe += 1
			to = at + nose.rotated(Vector3.UP, deg_to_rad(-f[0])) * float(f[1]) + Vector3.UP * (18.0 * foe - 45.0)
		s.global_position = to
		if s.team != me.team:
			s.look_at(at, Vector3.UP)
		s.velocity = Vector3.ZERO
	if "--brawl-trace" in OS.get_cmdline_user_args():
		_trace(me)
	var n := int(_arg("--brawl-n", "12"))
	var out := _arg("--brawl-out", "/tmp/brawl")
	for k in n:
		if k == n / 2:
			await click(MOUSE_BUTTON_RIGHT)
		await get_tree().create_timer(EVERY).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%02d.png" % [out, k])
		var who := []
		for id in ctl()._fx.shooters:
			who.append(arena.ships[id].mark_name() if arena.ships.has(id) else str(id))
		print("BRAWL %02d fires at you: %s" % [k, ", ".join(who)])
	get_tree().quit()


func _trace(me: Node) -> void:
	var t0: float = Defs.game_time()
	while is_instance_valid(me) and me.alive:
		var best := {"brain": 0.0, "heart": 0.0}
		for i in me.types.size():
			var k: String = "brain" if me.types[i] in Defs.BRAINS else ("heart" if Defs.family(me.types[i]) == "reactor" else "")
			if k != "" and not me.ghost[i]:
				best[k] = maxf(best[k], me.hp[i] / me.max_hp[i])
		print("TRACE %.1f cockpit %d reactor %d whole %d" % [Defs.game_time() - t0, roundi(100 * best.brain), roundi(100 * best.heart), roundi(100 * me.rest_fraction())])
		await get_tree().create_timer(0.5).timeout
	print("TRACE %.1f lost: %s" % [Defs.game_time() - t0, str(me.get_meta("last_harm", ""))])
