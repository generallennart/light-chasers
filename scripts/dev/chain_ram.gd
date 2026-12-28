extends Node
## What a ship meets that flies straight at a world of a red dwarf's chain, slung on
## as fast as the chain ever makes it, with cruise held all the way:
##   --offline --galaxy --systems=3 --system-types=common,red_dwarf,common --chain-ram
## --chain-ram-let-go: SHIFT is let go when the world is a second away.
## --chain-ram-look=DIR: your own ship at the fifth world, a picture every tenth of a second.
## One ship at each world's middle, one at a third of its radius beside it, one at its rim.

var rules: Node


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var g: Node = rules.galaxy
	var s: Dictionary = g.data.systems.filter(func(x): return x.has("chain"))[0]
	var runs: Array = []
	var look := ""
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--chain-ram-look="):
			look = x.trim_prefix("--chain-ram-look=")
	for link in s.chain.size():
		for off in [0.0, 0.33, 0.95]:
			if look != "" and (link != 4 or off > 0.0):
				continue
			var world: Array = s.planets[s.chain[link]]
			var from: Vector3 = (world[0] as Vector3).normalized().rotated(Vector3.UP, 0.9 if link % 2 else -0.9) * -(46000.0 + 4000.0 * off * 3.0 + 1300.0 * link)   # (each at a time of its own, or they ram one another)
			var side: Vector3 = from.normalized().cross(Vector3.UP) * float(world[1]) * off
			var at: Vector3 = s.offset + world[0] + side + from
			var id: int = rules.arena.spawn_ship_at(0, "Dart", {}, at, 0.0, int(s.id)) if look == "" else int(rules.arena.crew[multiplayer.get_unique_id()].ship)
			var me: Node = rules.arena.ships[id]
			g.place(me, s.id, at)
			me.look_at(at - from, Vector3.UP)
			me.velocity = -from.normalized() * 25000.0
			g.phenomena._chain_rpc(id, [0, 1, 4, 5, 6, 3, 2] if link == 3 else [0, 1, 2, 4, 5, 6, 3], g.phenomena.clock() + 45.0)
			runs.append({"me": me, "link": link, "off": off, "side": side, "dir": -from.normalized(), "in": -from.normalized(), "hp": rules._hp_sum(me), "world": s.offset + world[0], "r": float(world[1]), "near": INF, "top": 0.0, "past": false})
	var let_go := "--chain-ram-let-go" in OS.get_cmdline_user_args()
	var t := 0.0
	while t < (12.0 if look == "" else 5.0):
		for r in runs:
			if not is_instance_valid(r.me) or not r.me.alive:
				continue
			# The pilot keeps the nose on it to the last (it goes where the course ends then).
			var on: Vector3 = r.world + r.side - r.me.global_position
			if on.dot(r.dir) > 0.0 and on.length() > r.r * 1.2:
				r["dir"] = on.normalized()
			r.me.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": r.dir, "move": Vector3(0, 0, -1), "volley": 0, "cruise": not r.get("off_shift", false)})
			if let_go and r.me.global_position.distance_to(r.world) - r.r < r.me.velocity.length():
				r["off_shift"] = true
			r.near = minf(r.near, r.me.global_position.distance_to(r.world) - r.r)
			r.near = minf(r.near, Geometry3D.get_closest_point_to_segment(r.world, r.get("was", r.me.global_position), r.me.global_position).distance_to(r.world) - r.r)   # between two frames too
			r["was"] = r.me.global_position
			if OS.has_environment("RAM_TRACE") and r.off == 0.0 and r.link in [1, 4] and r.me.global_position.distance_to(r.world) < 22000.0 and Engine.get_physics_frames() % 6 == 0:
				var to: Vector3 = r.world - r.me.global_position
				print("RAMT world %d: %.0f m over it, v %.0f, course %.0f degrees off its middle, nose %.0f, cruise %d, %s" % [r.link + 1, to.length() - r.r, r.me.velocity.length(), rad_to_deg(r.me.velocity.angle_to(to)), rad_to_deg((-r.me.global_basis.z).angle_to(to)), r.me.cruise_state, r.me.jump_note])
			r.top = maxf(r.top, r.me.velocity.length())
			r.past = r.past or (r.me.global_position - r.world).dot(r.in) > r.r
			r["left"] = rules._hp_sum(r.me)
			r["harm"] = str(r.me.get_meta("last_harm", "?"))
			r["at"] = (r.me.global_position - s.offset) / 1000.0
		if look != "" and Engine.get_physics_frames() % 6 == 0 and runs[0].me.global_position.distance_to(runs[0].world) < 26000.0:
			await RenderingServer.frame_post_draw
			get_tree().root.get_texture().get_image().save_jpg("%s/ram_%s%05.0f.jpg" % [look, "off_" if let_go else "", t * 1000.0], 0.9)
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	var bad := 0
	for r in runs:
		var dead: bool = not is_instance_valid(r.me) or not r.me.alive
		var lost: float = 1.0 if dead else 1.0 - float(r.left) / float(r.hp)
		var ok: bool = not dead and lost < 0.01 and (r.past or let_go)
		bad += int(not ok)
		print("CHAIN RAM %s world %d, %.2f of its radius beside the middle: %s, hull lost %.0f%%, nearest %.0f m over it, top %.0f m/s%s" % ["ok  " if ok else "BAD ", r.link + 1, r.off, "DEAD" if dead else ("past it" if r.past else "short of it"), lost * 100.0, r.near, r.top, "" if lost < 0.005 else ", by %s, %.0f km from the star" % [r.harm, r.at.length()]])
	print("CHAIN RAM %s: %d of %d" % ["PASSED" if bad == 0 else "FAILED", runs.size() - bad, runs.size()])
	get_tree().quit(int(bad > 0))
