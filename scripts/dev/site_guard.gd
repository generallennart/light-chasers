extends Node
## Guard: the way down to a landing site (vision 24 Dec). TURN AWAY is silent
## over a site at a fair speed, too fast it says SLOW DOWN, and away from the
## site it still says TURN AWAY. Needs a screen (the words are drawn):
## xvfb-run godot --path . -- --offline --galaxy --seed=5 --systems=3 \
##   --pirates=0 --no-bot-teams --site-guard [--site-shots=PREFIX]

var rules: Node


func _ready() -> void:
	while get_tree().paused or LoadingScreen.active != null:   # held under the cover nothing is told
		await get_tree().process_frame
	await get_tree().create_timer(6.0).timeout
	var g: Node = rules.galaxy
	var arena: Node = rules.arena
	var warn: Node = null
	for n in arena.find_children("*", "Control", true, false):
		if n.get_script() == preload("res://scripts/clarity/body_warn.gd"):
			warn = n
	var shots := ""
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--site-shots="):
			shots = x.trim_prefix("--site-shots=")
	var sy: Dictionary = g.system(g.home_system(0))
	var si: Dictionary = sy.sites.filter(func(q): return q.team == 0)[0]
	var here: Dictionary = {}
	if "--site-rock" in OS.get_cmdline_user_args():   # the one on the giant asteroid, from either of its places
		sy = g.data.systems.filter(func(q): return q.has("rock_site"))[0]
		si = sy.rock_site
		here = GiantAsteroid.of(sy)
	var world: Array = sy.planets[si.world] if here.is_empty() else []
	var up: Vector3 = si.up
	var s: Node = arena.ships.get(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var bad := 0
	if here.is_empty():   # an enemy's home site: known only to who came near it
		var far: int = g.home_system(1)
		var theirs: Dictionary = g.system(far).sites.filter(func(q): return q.team == 1)[0]
		var steps := [g.site_known(0, far, theirs), g.site_known(0, int(sy.id), si)]
		g.place(s, far, g.to_world(far, -(theirs.pos as Vector3).normalized() * 40000.0))
		await get_tree().create_timer(1.5).timeout
		steps.append(g.site_known(0, far, theirs))   # in the system, but not near
		g.place(s, far, g.to_world(far, theirs.pos + theirs.up * 900.0))
		await get_tree().create_timer(1.5).timeout
		steps.append(g.site_known(0, far, theirs))
		steps.append(g.site_known(1, int(sy.id), si))   # and they know nothing of ours
		var fine: bool = steps == [false, true, false, true, false]
		print("SITE GUARD an enemy's home site: far, own, in its system, near, theirs of ours: %s %s" % [steps, "ok" if fine else "WRONG"])
		bad += 0 if fine else 1
	# [name, which way out from the world, height, speed down, seconds, word wanted]
	for c in [["way down", up, 700.0, 25.0, 4.0, ""], ["last metres", up, 90.0, 5.0, 4.0, ""], ["standing", up, 60.0, 0.0, 2.0, ""],
			["too fast", up, 500.0, 80.0, 2.0, "SLOW DOWN"], ["beside the site", -up, 250.0, 5.0, 3.0, "TURN AWAY"]]:
		var out: Vector3 = c[1]
		var ground: Vector3 = sy.offset + ((world[0] as Vector3) + out * float(world[1]) if here.is_empty() else (si.pos if out == up else _far_side(here, si)))
		var said := {}
		var t0 := Defs.game_time()
		while Defs.game_time() - t0 < float(c[4]):
			var h := float(c[2]) - float(c[3]) * (Defs.game_time() - t0)
			g.place(s, int(sy.id), ground + out * h)
			s.velocity = -out * float(c[3])
			s.look_at(ground + out.cross(Vector3.UP).normalized() * 200.0, out)
			await get_tree().process_frame
			if Defs.game_time() - t0 > 1.0 and not warn._w.is_empty():
				var word := "" if int(warn._w.level) < 2 else ("SLOW DOWN" if warn._w.get("land", false) else "TURN AWAY")
				said[word] = int(said.get(word, 0)) + 1
		if shots != "":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("%s_%s.jpg" % [shots, str(c[0]).replace(" ", "_")], 0.92)
		var ok: bool = said.keys() == [c[5]]
		bad += int(not ok)
		print("SITE GUARD %s: %s, %d m up at %d m/s, says %s, wanted '%s'" % ["ok" if ok else "FAIL", c[0], c[2], c[3], said, c[5]])
	print("SITE GUARD %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
	get_tree().quit(0 if bad == 0 else 1)


## The asteroid's other level place: no site, so there it warns.
func _far_side(f: Dictionary, si: Dictionary) -> Vector3:
	return GiantAsteroid.flats(f).filter(func(q): return (q.pos as Vector3).distance_to(si.pos) > 10.0)[0].pos
