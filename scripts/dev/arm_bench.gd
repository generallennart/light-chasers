extends Node
## Dev: gate to gate in a colliding-wind system, along the lanes between the
## turns of its dust arm (the way pilots are shown) or straight through them
## (--arm-straight). Vision 24 Dec: straight costs 2 to 3 times the lane, and
## grit. godot --headless --fixed-fps 60 --path . -- --offline --galaxy \
##   --spectate --pirates=0 --no-bot-teams --system-types=,colliding_wind,colliding_wind,colliding_wind \
##   --arm-bench [--arm-straight] [--arm-ship=Dart] [--arm-at=SECONDS]

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")

var rules: Node


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var ship := "Dart"
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--arm-ship="):
			ship = x.trim_prefix("--arm-ship=")
		if x.begins_with("--arm-at="):
			rules.arena._time = float(x.trim_prefix("--arm-at="))   # the rules read their clock from it
	await get_tree().physics_frame
	var straight := "--arm-straight" in OS.get_cmdline_user_args()
	var g: Node = rules.galaxy
	var list: Array = g.data.systems.filter(func(x): return x.get("turns", false) and x.jumps.size() >= 2)
	if list.is_empty():
		print("ARM no such system")
		get_tree().quit(1)
		return
	var s: Dictionary = list[0]
	var a: Vector3 = s.jumps.values()[0]
	var b: Vector3 = s.jumps.values()[1]
	var arena: Node = rules.arena
	var id: int = arena.spawn_ship_at(0, ship, {}, s.offset + a * 0.99, 0.0, int(s.id))
	for k in 3:
		await get_tree().physics_frame
	var me: Node = arena.ships[id]
	g.place(me, s.id, s.offset + a * 0.99)
	me.look_at(s.offset + b, Vector3.UP)
	var hp: float = rules._hp_sum(me)
	var t := 0.0
	var dust := 0.0
	var path := 0.0
	var log_at := 0.0
	var from := g.local_of(me.global_position) as Vector3
	while t < 900.0 and me.alive:
		var loc: Vector3 = me.global_position - s.offset
		var to: Vector3 = b - loc
		if not straight:
			to = g.way_round(me, s.offset + b) - me.global_position
		var bank := false   # by the lanes: lets go of cruise before a bank it can see ahead, as a pilot does
		if not straight:
			for k in range(1, 7):
				bank = bank or WindArm.arm_at(s, loc + me.velocity * 0.5 * k, rules.clock) > 0.3
		me.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": to.normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": (-me.global_basis.z).dot(to.normalized()) > 0.6 and not bank})
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		t += dt
		path += me.velocity.length() * dt
		dust += dt if WindArm.arm_at(s, loc, rules.clock) > 0.5 else 0.0
		if t >= log_at:
			log_at += 15.0
			print("ARM t %4.0f (clock %.0f)  %.0f km out  %.0f km to go  %.0f m/s  arm %.1f" % [t, WindArm.clock, loc.length() / 1000.0, loc.distance_to(b) / 1000.0, me.velocity.length(), WindArm.arm_at(s, loc, rules.clock)])
		if loc.distance_to(b) < 3000.0:
			break
	print("ARM DONE %s %s: %.0f km apart, %.0f s, flew %.0f km, %.0f s in dust, hull lost %.0f%%%s" % [ship, "straight" if straight else "by the lanes", a.distance_to(b) / 1000.0, t, path / 1000.0, dust, 100.0 * (1.0 - rules._hp_sum(me) / hp), "" if me.alive else ", DIED"])
	get_tree().quit()
