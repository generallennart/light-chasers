extends Node
## Full-match soak for the macro loop (workstream 6): a bots-only galaxy
## match in simulated time, one summary line per simulated minute, until a
## team wins or the limit is reached.
##
##   godot --headless --fixed-fps 20 --path . -- --offline --galaxy --spectate
##         --bots=1 --seed=4 --match-soak=60
##
## Prints "[soak] min N ..." lines and a final "[soak] END ..." line.

var econ: Node
var arena: Node
var limit_min := 60.0
var _next := 60.0
var _start_ms := 0
## Comeback measure (vision 2026-12-10, G: a lost fight sends a team back to
## building up; a long enough match lets it return as a relevant force).
## A team is "down" when its armed value falls under DOWN_SHARE of its best so
## far, and "back" once it fields BACK_VALUE armed value again. Reported, not tuned.
const DOWN_SHARE := 0.2
const BACK_VALUE := 1000.0
var _peak := {}       # team -> best armed value
var _down_at := {}    # team -> minute it went down
var _comebacks: Array = []   # [team, down_min, back_min]
var _next_cb := 1.0


func _ready() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	_start_ms = Time.get_ticks_msec()
	print("[soak] started, limit %d min" % int(limit_min))


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server():
		return
	var rules = arena.get("match_rules")
	var t: float = econ.time
	if t >= _next_cb and rules != null and rules.has_method("_armed_value"):
		_next_cb = t + 1.0
		_track_comebacks(rules, t)
	if t >= _next:
		_next += 60.0
		_report(t)
	var won: bool = rules != null and int(rules.get("winner")) != -2
	if won or t >= limit_min * 60.0:
		_report(t)
		for c in _comebacks:
			print("[soak] COMEBACK T%d down at min %.1f, back at min %.1f (%.1f min)" % [c[0], c[1], c[2], c[2] - c[1]])
		for team in _down_at:
			print("[soak] COMEBACK T%d down at min %.1f, not back by the end" % [team, _down_at[team]])
		print("[soak] END at %.1f min: %s (wall %.0f s)" % [t / 60.0,
			("team %d won" % rules.winner) if won else "no winner yet", (Time.get_ticks_msec() - _start_ms) / 1000.0])
		get_tree().quit(0)


func _track_comebacks(rules: Node, t: float) -> void:
	var teams: int = arena.team_count() if arena.has_method("team_count") else 2
	for team in teams:
		var v: float = rules._armed_value(team)
		if _down_at.has(team):
			if v >= BACK_VALUE:
				_comebacks.append([team, _down_at[team], t / 60.0])
				print("[soak] COMEBACK T%d back to armed %d after %.1f min" % [team, int(v), t / 60.0 - _down_at[team]])
				_down_at.erase(team)
				_peak[team] = v
			continue
		_peak[team] = maxf(_peak.get(team, 0.0), v)
		if _peak[team] >= BACK_VALUE and v < _peak[team] * DOWN_SHARE:
			_down_at[team] = t / 60.0
			print("[soak] DOWN T%d armed %d (best %d) at min %.1f" % [team, int(v), int(_peak[team]), t / 60.0])


func _report(t: float) -> void:
	if t < 61.0 and OS.get_cmdline_user_args().has("--soak-debug"):
		var c := {}
		for r in econ.rock_info:
			var key := "%s/%s/%s" % [r.get("system", -1), r.material, r.get("kind", "rock")]
			c[key] = c.get(key, 0) + int(r.amount)
		print("  [rocks] ", c)
	var rules = arena.get("match_rules")
	var parts := []
	var teams: int = arena.team_count() if arena.has_method("team_count") else 2
	for team in teams:
		var ref: Dictionary = econ.team_refined(team)
		var store := EconDefs.value_of(ref) + EconDefs.value_of(econ.team_raw(team))
		var classes := {}
		var value := 0.0
		var farm := {}
		for id in arena.ships:
			var s = arena.ships[id]
			if s.alive and s.team == team and not econ.is_base(s):
				var c: String = DesignLib.class_of(s.design.cells)
				classes[c] = classes.get(c, 0) + 1
				value += EconDefs.design_value(s.design)
				if rules != null and rules._bot_state.has(id):
					var gk: String = "g_" + str(rules._bot_state[id].goal)
					classes[gk] = classes.get(gk, 0) + 1
				if OS.get_cmdline_user_args().has("--soak-debug") and rules != null and rules._bot_state.has(id) and rules._bot_state[id].goal == "raid":
					var bs: Dictionary = rules._bot_state[id]
					var g = arena.galaxy
					var tg = arena.ships.get(s.target_id)
					print("  [raid] T%d %s sys %d -> %d dist %d v %d jump_note '%s' target %s thr %d" % [team, s.design.get("name", "?"),
						g.system_of(s.global_position), g.system_of(bs.dest), int(s.global_position.distance_to(bs.dest)), int(s.velocity.length()),
						str(s.get("jump_note")), (tg.design.get("name", "?") + " " + str(int(tg.global_position.distance_to(s.global_position))) + "m") if tg else "-",
						s.count_alive("thruster")])
				if FarmBot.wants(s, econ):
					var fs: String = s.get_meta("farm_state", "?")
					farm[fs] = farm.get(fs, 0) + 1
					farm["cargo"] = farm.get("cargo", 0) + int(econ.used(s.ship_id))
					var rk: int = s.get_meta("farm_rock", -1)
					if OS.get_cmdline_user_args().has("--soak-debug") and t > 1800.0:
						var g2 = arena.galaxy
						var here: int = g2.system_of(s.global_position) if g2 != null and g2.built else -1
						var census := {}
						for k in econ.rock_info.size():
							var r2: Dictionary = econ.rock_info[k]
							if int(r2.get("system", -1)) == here:
								var key2: String = "%s%s" % [r2.material, "" if econ.asteroids.minable(k) else "(no)"]
								census[key2] = census.get(key2, 0.0) + float(r2.amount)
						print("  [farm2] T%d sys %d state %s rock %d used %d census %s" % [team, here, s.get_meta("farm_state", "?"), rk, int(econ.used(s.ship_id)), str(census)])
					if OS.get_cmdline_user_args().has("--soak-debug") and t < 61.0:
						var ri: Dictionary = econ.rock_info[rk] if rk >= 0 and rk < econ.rock_info.size() else {}
						print("  [farm] ", s.design_name if "design_name" in s else "?", " rock ", rk, " ", ri, " full=", s.has_meta("hold_full"),
							" cap=", econ.capacity(s), " used=", econ.used(s.ship_id), " power=", s.has_power(), " in=", s.inputs.get("helm", {}), " fwd=", -s.global_basis.z, " to=", (arena.rocks[rk][0]-s.global_position).normalized() if rk >= 0 else Vector3.ZERO, " vel=", s.velocity, " thr=", Array(s.types).filter(func(x): return Defs.family(x) == "thruster").size(), " mult=", ShipSystems.speed_mult(s, arena), " store=", econ.store().store(s.ship_id) if econ.store().has_method("store") else "")
					if rk >= 0 and rk < arena.rocks.size():
						farm["d"] = farm.get("d", []) + [int(s.global_position.distance_to(arena.rocks[rk][0]) - arena.rocks[rk][1])]
						farm["v"] = farm.get("v", []) + [int(s.velocity.length())]
		var st: Dictionary = econ.stats[team] if team < econ.stats.size() else {}
		var core := ""
		if rules and rules.cores.has(team):
			core = str(rules.cores[team].state)
		if rules != null and rules.has_method("_armed_value"):
			classes["armed"] = int(rules._armed_value(team))
			classes["spares"] = rules.spares.keys().filter(func(k): return arena.ships.has(k) and arena.ships[k].team == team).size()
		var note: String = econ.get_meta("team_bot_note", {}).get(team, "")
		if note != "":
			classes["bot"] = note
		parts.append("T%d store %d (F%d V%d) fleet %d %s farm %s mined %d printed %d lost %d core %s" % [team, int(store), int(ref.get("ferrite", 0.0)), int(ref.get("volatiles", 0.0)), int(value),
			JSON.stringify(classes), JSON.stringify(farm), int(st.get("mined", 0.0)), int(st.get("printed", 0.0)), int(st.get("lost", 0.0)), core])
	var npc := {}
	for id in arena.ships:
		var o = arena.ships[id]
		if o.alive and o.team >= 4:
			npc[str(o.team)] = npc.get(str(o.team), 0) + 1
	var trips: int = econ.haulers.trips.size() if econ.haulers else 0
	print("[soak] min %d | %s | npc %s trips %d" % [int(t / 60.0), " | ".join(parts), JSON.stringify(npc), trips])
