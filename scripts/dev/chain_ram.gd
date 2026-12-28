extends Node
## What a ship meets that flies straight at a world of a red dwarf's chain, slung on
## as fast as the chain ever makes it, with cruise held all the way:
##   --offline --galaxy --systems=3 --system-types=common,red_dwarf,common --chain-ram
## --chain-ram-let-go: SHIFT is let go when the world is a second away.
## One ship at each world's middle, one at a third of its radius beside it, one at its rim.

var rules: Node


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var g: Node = rules.galaxy
	var s: Dictionary = g.data.systems.filter(func(x): return x.has("chain"))[0]
	var runs: Array = []
	for link in s.chain.size():
		for off in [0.0, 0.33, 0.95]:
			var world: Array = s.planets[s.chain[link]]
			var from: Vector3 = (world[0] as Vector3).normalized().rotated(Vector3.UP, 0.9 if link % 2 else -0.9) * -(46000.0 + 4000.0 * off * 3.0 + 1300.0 * link)   # (each at a time of its own, or they ram one another)
			var side: Vector3 = from.normalized().cross(Vector3.UP) * float(world[1]) * off
			var at: Vector3 = s.offset + world[0] + side + from
			var id: int = rules.arena.spawn_ship_at(0, "Dart", {}, at, 0.0, int(s.id))
			var me: Node = rules.arena.ships[id]
			g.place(me, s.id, at)
			me.look_at(at - from, Vector3.UP)
			me.velocity = -from.normalized() * 25000.0
			g.phenomena._chain_rpc(id, [0, 1, 2, 3, 4, 5, 6], g.phenomena.clock() + 45.0)
			runs.append({"me": me, "link": link, "off": off, "dir": -from.normalized(), "hp": rules._hp_sum(me), "world": s.offset + world[0], "r": float(world[1]), "near": INF, "top": 0.0, "past": false})
	var let_go := "--chain-ram-let-go" in OS.get_cmdline_user_args()
	var t := 0.0
	while t < 12.0:
		for r in runs:
			if not is_instance_valid(r.me) or not r.me.alive:
				continue
			r.me.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": r.dir, "move": Vector3(0, 0, -1), "volley": 0, "cruise": not r.get("off_shift", false)})
			if let_go and r.me.global_position.distance_to(r.world) - r.r < r.me.velocity.length():
				r["off_shift"] = true
			r.near = minf(r.near, r.me.global_position.distance_to(r.world) - r.r)
			r.top = maxf(r.top, r.me.velocity.length())
			r.past = r.past or (r.me.global_position - r.world).dot(r.dir) > r.r
			r["left"] = rules._hp_sum(r.me)
			r["harm"] = str(r.me.get_meta("last_harm", "?"))
			r["at"] = (r.me.global_position - s.offset) / 1000.0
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
