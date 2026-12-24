extends "res://scripts/dev/cloak_bench.gd"
## Does a whole scout get away? It is seen, turns its stern to the hunter and
## runs; a second later it presses the cloak (if it has one, and again whenever
## it may) and charges the emergency jump. Hunter and runner are bots, the two
## keys are pressed like a person's. (cloak_bench asks the same of a wreck.)
##   -- --offline --spectate --pirates=0 --hide-bench=Shade,Thresher
##      [--hide-by=Vanguard,Ranger] [--hide-n=12] [--hide-trace]
##      [--hide-stay]: no jump, it lays its mines on the run and has to last 120 s
## Says who got away, who died, and which rooms the first volleys took.

const GAPS := [450.0, 550.0, 650.0, 750.0]


func _ready() -> void:
	var names: PackedStringArray = []
	var by: PackedStringArray = ["Vanguard", "Ranger"]
	var n := 12
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hide-bench="):
			names = a.trim_prefix("--hide-bench=").split(",")
		elif a.begins_with("--hide-by="):
			by = a.trim_prefix("--hide-by=").split(",")
		elif a.begins_with("--hide-n="):
			n = int(a.trim_prefix("--hide-n="))
	Net.settings.bots = 1
	for i in 3:
		await get_tree().physics_frame
	for who in names:
		for h in by:
			var got := {"away": 0, "dead": 0, "caught": 0}
			var whole := 0
			var hid := 0
			var first := {}
			for k in n:
				var r: Dictionary = await _run(who, h, k)
				got[r.end] += 1
				hid += int(r.hid)
				whole += int(r.end == "dead" and r.hull > 0.6)
				if r.lost.size() > 0:
					first[r.lost[0]] = first.get(r.lost[0], 0) + 1
				if "--hide-trace" in OS.get_cmdline_user_args():
					print("HIDE %s by %s %d: %s after %.1f s, hull %d%%, hid %s, lost %s" % [who, h, k, r.end, r.t, r.hull * 100.0, r.hid, ", ".join(r.lost.slice(0, 9))])
			print("HIDE BENCH %s hunted by %s: of %d away %d, dead %d (%d of them with over 60%% hull), caught without a drive or still there %d, went hidden %d; lost first %s" % [who, h, n, got.away, got.dead, whole, got.caught, hid, first])
	get_tree().quit()


func _run(who: String, by: String, k: int) -> Dictionary:
	await _clear()
	arena._projectiles.clear()
	seed(9000 + k)
	var side := TAU * float(k) / 8.0
	var at := Vector3(0, 400, 0)
	var a: Node = _spawn(0, who, at, side + [0.0, 0.5, -0.5][k % 3])
	var b: Node = _spawn(1, by, at + Vector3(sin(side), 0.1 * float(k % 3 - 1), cos(side)) * GAPS[k % 4], side)
	for i in 3:
		await get_tree().physics_frame
	a.set_meta("bot_flee", true)
	a.velocity = -a.global_basis.z * 10.0
	b.velocity = a.velocity
	var up := []
	for i in a.types.size():
		up.append(a.hp[i] > 0.0)
	var out := {"end": "caught", "t": 0.0, "hull": 1.0, "hid": false, "lost": []}
	var drive: float = ShipSystems._drive_hp(a)
	var charged := 0.0
	var tried := -9.0
	var was: int = a.cloak
	var stay := "--hide-stay" in OS.get_cmdline_user_args()
	while out.t < (120.0 if stay else 100.0):
		a.online.fill(1)
		await get_tree().physics_frame
		out.t += 1.0 / 60.0
		if not is_instance_valid(a) or not a.alive:
			out.end = "dead"
			return out
		out.hull = a.health_fraction()
		for i in a.types.size():
			if up[i] and a.hp[i] <= 0.0:
				up[i] = false
				out.lost.append("%s %.0fs" % [a.types[i], out.t] if "--hide-trace" in OS.get_cmdline_user_args() else a.types[i])
		if not is_instance_valid(b) or not b.alive:
			return out
		if out.t > 1.0 and a.cloak == Cloak.OFF and out.t - tried > 4.0 and Cloak.bot_could(a, arena):
			tried = out.t
			a.set_meta("bot_cloaks", int(a.get_meta("cloak_taps", 0)) + 1)   # the bot lets go of the boost with it
		if "--hide-trace" in OS.get_cmdline_user_args() and a.cloak != was:
			print("  %.1f s cloak %d -> %d, boosting %s, last hit %.1f s ago" % [out.t, was, a.cloak, a.boosting, Defs.game_time() - a.last_hit])
			was = a.cloak
		out.hid = out.hid or a.cloak == Cloak.HIDDEN
		var now: float = ShipSystems._drive_hp(a)
		if now <= 0.0:
			charged = 0.0
		elif out.t > 1.0:
			# A hit on the drive starts the charge again, as in the game.
			charged = 0.0 if now < drive - 0.01 else charged + 1.0 / 60.0
		drive = now
		if charged >= Defs.EMERGENCY_CHARGE and not stay:
			out.end = "away"
			return out
	return out
