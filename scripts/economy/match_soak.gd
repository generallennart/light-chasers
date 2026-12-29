extends Node
## Full-match soak for the macro loop (workstream 6): a bots-only galaxy
## match in simulated time, one summary line per simulated minute, until a
## team wins or the limit is reached.
##
##   godot --headless --fixed-fps 20 --path . -- --offline --galaxy --spectate
##         --bots=1 --seed=4 --match-soak=60
##
## --soak-hide=MIN: at that minute team 1 is beaten (no Outpost, two ships) and
## hides far from everything with its Core aboard; does the match still end?
##
## --soak-turned=MIN: at that minute team 0's home has turned to strange matter; what is
## printed and flown out there from then on, and what the wind eats, in "[turned]" lines.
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
## Bot-vs-bot fights (vision, space-big check): a fight between two teams
## starts with a foe hit after FIGHT_GAP s without one between them.
const FIGHT_GAP := 60.0
var _seen_hits := {}   # ship id -> hit count seen
var _pair_last := {}   # "a-b" -> last hit time
var _fights: Array = []   # [t, a, b, sys]
var _pirate_fights := 0
var _next_fc := 1.0
## Edge check (vision): no NPC ship ever past EDGE_WARN system radii.
var _edge_out := 0
var _edge_max := 0.0
var _edge_who := ""


## Playing against staying home: --soak-people=4 lets only that many ships per
## team fly, like four people would; --soak-stay=2 keeps two of them at home in
## team --soak-stay-team=0 (home_market.gd pays them). The rest stand parked.
## --soak-miners: the empty mining ships fly too, as until v0.19.
## --soak-lone=Gleaner: one person per team in that mining ship, nobody buys anything:
## how soon has a lone player earned a second ship?
var _people := 0
var _stay := 0
var _lone := ""
var _stay_team := 0
var _next_crew := 0.0
var _posts := 0
var _hide_at := -1.0
var _turn_at := -1.0
var _turned := {}   # ship id -> its name: at home when it turned, or out of the yard since


func _beat_and_hide(rules: Node, t: float) -> void:
	var g = arena.galaxy
	var home: Node = rules.home_base(1)
	var from: int = g.ship_system(home)
	# A system that is nobody's home, at the spot farthest from every place
	# ships come to.
	var sys := from
	for sy in g.data.systems:
		if sy.homes.is_empty() and not g.no_entry(sy.id):
			sys = sy.id
	var spot := Vector3.ZERO
	var best := -1.0
	for k in 48:
		var p: Vector3 = g.to_world(sys, Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 48.0) * GalaxyGen.radius_of(g.system(sys)) * (0.55 + 0.1 * (k % 4)))
		var near := INF
		for q in rules.bot_places(sys):
			near = minf(near, p.distance_to(q))
		if near > best:
			best = near
			spot = p
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if o.team == 1:
			o.queue_free()
			arena.ships.erase(id)
	econ.prints = econ.prints.filter(func(j): return j.team != 1)
	var a: int = arena.spawn_ship_at(1, "Needle", DesignLib.get_design("Needle"), spot, 0.0, sys)
	arena.spawn_ship_at(1, "Mosquito", DesignLib.get_design("Mosquito"), spot + Vector3(200, 0, 0), 0.0, sys)
	var c: Dictionary = rules.cores[1]
	c.state = "carried"
	c.carrier = a
	c.base = 0
	c.holder = -1
	print("[soak] HIDE min %.1f: team 1 has no Outpost, two ships in system %d, %.0f km from any place, Core aboard" % [t / 60.0, sys, best / 1000.0])


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--soak-posts="):
			_posts = int(a.get_slice("=", 1))
		elif a.begins_with("--soak-far="):
			_far = int(a.get_slice("=", 1))
		elif a.begins_with("--soak-people="):
			_people = int(a.get_slice("=", 1))
		elif a.begins_with("--soak-lone="):
			_lone = a.get_slice("=", 1)
			_people = 1
		elif a.begins_with("--soak-stay="):
			_stay = int(a.get_slice("=", 1))
		elif a.begins_with("--soak-stay-team="):
			_stay_team = int(a.get_slice("=", 1))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--soak-turned="):
			_turn_at = float(arg.trim_prefix("--soak-turned="))
		if arg.begins_with("--soak-hide="):
			_hide_at = float(arg.trim_prefix("--soak-hide="))
		if arg.begins_with("--survey-price="):   # price of the first survey (400), for a quick look
			Net.settings["survey_price"] = float(arg.trim_prefix("--survey-price="))
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	_start_ms = Time.get_ticks_msec()
	if _lone != "":
		econ.team_bots_on = false
	print("[soak] started, limit %d min" % int(limit_min))


## --soak-far=N: nothing but N Prospectors of team 0, all working the richest
## far field of the home system: what a post there is worth (--soak-posts=1)
## against flying home.
var _far := 0
var _next_far := 0.0
var _earned := -1.0   # what reached the bases as material (taken out at once: a full store stops the miners)
var _next_sweep := 0.0

func _send_miners(at: Vector3, sys: int) -> void:
	econ.team_bots_on = false
	econ.bank_owed.erase(0)
	econ.clear_materials(econ.team_bases(0)[0])
	_earned = 0.0
	for k in _far:
		var id: int = arena.spawn_design(0, "Prospector", at + Vector3(60 + 60 * k, 500, 0), 0.0, 0, {}, sys)
		arena.ships[id].set_meta("farm_at", at)


const POST_AT := 300.0
var _post_field := Vector3.INF

## --soak-posts=N: team 0 owns N field posts with a refinery, each beside the
## richest ore field of its home system that may hold one. With --soak-far from
## the start and free; else it pays for them at minute 5 and its miners work there.
func _give_posts(n: int) -> void:
	var g = arena.galaxy
	var sys: int = g.home_system(0)
	var worth := {}
	for k in econ.rock_info.size():
		var info: Dictionary = econ.rock_info[k]
		if int(info.get("system", -1)) == sys and EconDefs.MATERIALS.has(info.material):
			var at: Vector3 = (arena.rocks[k][0] / 1500.0).round() * 1500.0
			worth[at] = worth.get(at, 0.0) + info.amount * EconDefs.MATERIALS[info.material].value
	var spots := worth.keys()
	spots.sort_custom(func(a, b): return worth[a] > worth[b])
	if "--soak-post-front" in OS.get_cmdline_user_args():   # with guns, in the system half way to the enemy instead
		var way: Array = g.route(sys, g.home_system(1))
		sys = way[(way.size() - 1) / 2]
		for at: Vector3 in arena.match_rules.bot_places(sys):
			for k in 60:
				var by: Vector3 = at + Vector3(0, 200, 0) + Vector3.RIGHT.rotated(Vector3.UP, k * 2.4) * (600.0 + 60.0 * k)
				if econ.posts.refusal(0, by, sys) == "":
					var q: Node = econ.posts.raise(0, by, 0.0, sys)
					econ.posts.finish(q)
					econ.posts.buy(q, "guns")
					econ.posts.finish(q)
					econ.team_pay(0, FieldPost.cost_of(FieldPost.KIT_VALUE))
					print("[soak] POST in %s, %d systems from home" % [g.system(sys).name, (way.size() - 1) / 2 + 1])
					print("[soak] POST way %s, back %s, km from the patrol stops: %s" % [way, g.route(g.home_system(1), sys), arena.match_rules.bot_places(sys).map(func(o): return snappedf(o.distance_to(by) / 1000.0, 0.1))])
					return
	if _far > 0:
		for at: Vector3 in spots:
			if econ.posts.refusal(0, at + Vector3(0, 250, 0), sys) == "":
				_send_miners(at, sys)
				break
	for at: Vector3 in spots:
		if n > 0 and econ.posts.refusal(0, at + Vector3(0, 250, 0), sys) == "":
			n -= 1
			var p: Node = econ.posts.raise(0, at + Vector3(0, 250, 0), 0.0, sys)
			econ.posts.finish(p)
			if _far == 0:
				_post_field = at
				econ.team_pay(0, FieldPost.cost_of(FieldPost.KIT_VALUE))
			print("[soak] POST at a field worth %d, %d m from home" % [int(worth[at]), int(at.distance_to(econ.team_bases(0)[0].global_position))])


func _is_spare(id: int) -> bool:
	return arena.match_rules != null and arena.match_rules.spares.has(id)


## Each team's people take the best farmer, then the best warship, and so on.
func _seat_people() -> void:
	for team in econ.stats.size():
		var stay: int = _stay if team == _stay_team else 0
		if econ.home:
			econ.home.extra_home[team] = stay
		var farm := []
		var war := []
		for id in arena.ships:
			var s = arena.ships[id]
			if s.alive and s.team == team and not econ.is_base(s) and not _is_spare(id):
				if _lone != "" and s.design.get("name", "") != _lone:
					continue
				(farm if FarmBot.wants(s, econ) else war).append([EconDefs.design_value(s.design), id])
		farm.sort()
		war.sort()
		var fly := {}
		for k in _people - stay:
			var from: Array = farm if (k % 2 == 0 and not farm.is_empty()) or war.is_empty() else war
			if not from.is_empty():
				fly[from.pop_back()[1]] = true
		if "--soak-miners" in OS.get_cmdline_user_args():
			for f in farm:
				fly[f[1]] = true
		for id in arena.ships:
			var s = arena.ships[id]
			if s.alive and s.team == team and not econ.is_base(s) and not _is_spare(id):
				if fly.has(id):
					econ.parked.erase(id)
					s.remove_meta("test_helm")
				else:
					econ.parked[id] = true
					s.set_meta("test_helm", {})   # nor does the galaxy's bot


## Vision's guard (24 Dec): in no five minutes of a match does every ship of
## every team stand still. Also when a team lost its Outpost.
const STILL_LIMIT := 300.0
const STILL_M := 300.0      # m a ship goes to count as moving
var _still_at: Dictionary = {}                          # ship -> [place, system]
var _still_from := {"all": 0.0, "armed": 0.0}           # s when one last moved
var _still_max := {"all": 0.0, "armed": 0.0}
var _homeless: Dictionary = {}                          # team -> true

func _track_still(rules: Node, t: float) -> void:
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or econ.is_base(s) or s.team >= int(rules.teams) or _is_spare(id):
			continue
		var was: Array = _still_at.get(id, [])
		if was.is_empty():
			_still_at[id] = [s.global_position, s.system]
		elif was[1] != s.system or s.global_position.distance_to(was[0]) > STILL_M:
			_still_at[id] = [s.global_position, s.system]
			_still_over("all", t)
			if rules._armed(s) and not FarmBot.wants(s, econ):
				_still_over("armed", t)
	for team in int(rules.teams):
		if not _homeless.has(team) and rules.home_base(team) == null:
			_homeless[team] = true
			print("[soak] HOMELESS T%d has no Outpost from min %.1f" % [team, t / 60.0])


## Longest time in which neither bot team attacked, built or moved a Core
## (vision 24 Dec: never more than ten minutes).
const QUIET_LIMIT := 600.0
var _quiet_from := 0.0
var _quiet_max := 0.0
var _quiet_was := []

func _track_quiet(rules: Node, t: float) -> void:
	var now := [_fights.size()]
	for team in int(rules.teams):
		now.append(econ.stats[team].get("spent", 0.0))
		var c: Dictionary = rules.cores.get(team, {})
		var by = arena.ships.get(int(c.get("carrier", 0))) if c.get("state", "") == "carried" else null
		now.append([c.get("state", ""), by.system if by else -1, (by.global_position / 2000.0).round() if by else Vector3.ZERO])
	var raid: bool = _raids.values().any(func(r): return float(r.worth) > 0.0 and t - float(r.seen) < 2.0)
	if raid or now != _quiet_was:
		_quiet_over(t)
	_quiet_was = now


func _quiet_over(t: float) -> void:
	if t - _quiet_from >= QUIET_LIMIT * 0.5:
		print("[soak] QUIET min %.1f to %.1f: no attack, no build, no Core on the move" % [_quiet_from / 60.0, t / 60.0])
	_quiet_max = maxf(_quiet_max, t - _quiet_from)
	_quiet_from = t


func _still_over(who: String, t: float) -> void:
	var secs: float = t - _still_from[who]
	if secs >= 120.0:
		print("[soak] STILL min %.1f to %.1f: no %s moved" % [_still_from[who] / 60.0, t / 60.0, "ship" if who == "all" else "armed ship"])
	_still_max[who] = maxf(_still_max[who], secs)
	_still_from[who] = t


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server():
		return
	var rules = arena.get("match_rules")
	var t: float = econ.time
	if t >= _next_cb and rules != null and rules.has_method("_armed_value"):
		_next_cb = t + 1.0
		_track_comebacks(rules, t)
		_track_raids(rules, t)
		_track_thefts(rules, t)
		_stage_theft(rules, t)
		_stage_trip(rules, t)
		_track_still(rules, t)
		_track_quiet(rules, t)
	if _turn_at >= 0.0 and t >= _turn_at * 60.0 and rules != null:
		_step_turned(t, rules)
	if _hide_at >= 0.0 and t >= _hide_at * 60.0 and rules != null:
		_hide_at = -1.0
		_beat_and_hide(rules, t)
	if t >= _next_fc:
		_next_fc = t + 1.0
		_scan_fights(t)
	if _far == 0 and not _post_field.is_finite() and _posts > 0 and t < POST_AT:
		pass   # a real match: the team buys its post when it can spare the money
	elif (_posts > 0 or _far > 0) and t > 2.0:
		_give_posts(_posts)
		_posts = 0
		_far = 0
	if _earned >= 0.0 and t >= _next_sweep:
		_next_sweep = t + 5.0
		var got: Dictionary = econ.team_refined(0)
		for b in econ.team_bases(0):
			for m in got:
				_earned += econ.store().take(b, m, got[m]) * EconDefs.MATERIALS[m].value
		if int(t / 60.0) != int((t - 5.0) / 60.0):
			print("[soak] PAY min %d earned %d" % [int(t / 60.0), int(_earned)])
	if t >= _next_far and "--soak-debug" in OS.get_cmdline_user_args():
		_next_far = t + 10.0
		for id in arena.ships:
			var s = arena.ships[id]
			if s.has_meta("farm_at"):
				var home: Vector3 = econ.team_bases(0)[0].global_position
				print("[far] t%d #%d %s home %d field %d speed %d cruise %d hold %d hp %.2f top %.0f charge %s" % [int(t), id, s.get_meta("farm_state", "?"), int(s.global_position.distance_to(home)), int(s.global_position.distance_to(s.get_meta("farm_at"))), int(s.velocity.length()), int(s.cruise_state), int(econ.used(id)), s.health_fraction(), s.own_top, str(s._thruster_list().map(func(e): return snappedf(Supply.fill(s, e[0]), 0.01)))])
	if _post_field.is_finite():
		for id in arena.ships:
			var s = arena.ships[id]
			if s.alive and s.team == 0 and FarmBot.wants(s, econ) and not s.has_meta("farm_at"):
				s.set_meta("farm_at", _post_field)
	if _lone != "" and t > 2.0 and not has_meta("lone_miner"):   # the start bank buys a mining shuttle first
		set_meta("lone_miner", true)
		for team in 2:
			var b: Node = econ.team_bases(team)[0]
			arena.spawn_design(team, _lone, b.global_position + Vector3(0, b.radius + 60.0, 0), 0.0, 0, {}, econ.sys_of(b))
			econ.bank_owed.erase(team)   # the rest of the start bank is spent too: a full store would stop the miner
			econ.clear_materials(b)
	if _people > 0 and t >= _next_crew:
		_next_crew = t + 2.0
		_seat_people()
	if t >= _next:
		_next += 60.0
		if _lone != "":
			econ.team_bots_on = false
			for team in 2:
				var who: Array = arena.ships.values().filter(func(s): return s.alive and s.team == team and not econ.is_base(s) and not econ.parked.has(s.ship_id) and not _is_spare(s.ship_id))
				print("[soak] LONE min %d T%d flies %s, mined %d, refined %d, trickle %d, store %d" % [int(t / 60.0), team, who.map(func(s): return s.design.get("name", "?")),
					int(econ.stats[team].get("mined", 0.0)), int(econ.stats[team].get("refined", 0.0)), int(econ.stats[team].get("income", 0.0)), int(EconDefs.value_of(econ.team_refined(team)))])
		_report(t)
		_posts_look(rules)
	var won: bool = rules != null and int(rules.get("winner")) != -2
	if won or t >= limit_min * 60.0:
		_report(t)
		for team in _raids.keys():
			_raid_over(team)
		for team in _thefts.keys():
			_theft_over(team, t, "STILL OUT at the end")
		_still_over("all", t)
		_still_over("armed", t)
		_quiet_over(t)
		_say_rebuilt(rules, t)
		print("[soak] QUIET longest time without an attack, a build or a moving Core: %.1f min%s" % [_quiet_max / 60.0, "  TOO LONG" if _quiet_max > QUIET_LIMIT else ""])
		print("[soak] STILL longest time without a ship moving: %.1f min, without an armed ship moving: %.1f min%s" % [_still_max.all / 60.0, _still_max.armed / 60.0, "  STALL" if _still_max.all >= STILL_LIMIT else ""])
		for c in _comebacks:
			print("[soak] COMEBACK T%d down at min %.1f, back at min %.1f (%.1f min)" % [c[0], c[1], c[2], c[2] - c[1]])
		for team in _down_at:
			print("[soak] COMEBACK T%d down at min %.1f, not back by the end" % [team, _down_at[team]])
		var first: float = float(_fights[0][0]) / 60.0 if not _fights.is_empty() else -1.0
		print("[soak] FIGHTS bot-vs-bot %d (first at min %.1f, %.2f per 10 min); pirate fights %d" % [_fights.size(), first, _fights.size() * 600.0 / maxf(t, 1.0), _pirate_fights])
		print("[soak] EDGE NPC ship-seconds past %.1f radii: %d (furthest %.2f radii: %s)" % [Galaxy.EDGE_WARN, _edge_out, _edge_max, _edge_who])
		if rules != null and rules.get("survey"):
			var sv = rules.survey
			print("[soak] SURVEY open minutes (all team pairs) A %.1f, B %.1f, C %.1f; bought %d" % [sv.open_secs.A / 60.0, sv.open_secs.B / 60.0, sv.open_secs.C / 60.0, sv.bought.size()])
			for b in sv.bought:
				var nf := -1.0
				for f in _fights:
					if float(f[0]) / 60.0 >= float(b[0]):
						nf = float(f[0]) / 60.0 - float(b[0])
						break
				print("[soak] SURVEY T%d->T%d at min %.1f (rule %s, stage %d), next fight %s" % [b[1], b[2], b[0], b[3], b[4], "%.1f min later" % nf if nf >= 0.0 else "none"])
		for f in _fights:
			print("[soak] FIGHT min %.1f T%d vs T%d in sys %d, %s" % [float(f[0]) / 60.0, f[1], f[2], f[3], f[4]])
		for team in econ.stats.size():
			print("[soak] STATS T%d %s" % [team, JSON.stringify(econ.stats[team])])
		if "--posts-off-guard" in OS.get_cmdline_user_args():
			_posts_look(rules)
			print("POSTS OFF GUARD %s" % ("PASSED" if _posts_seen.is_empty() else "FAILED: " + ", ".join(_posts_seen.keys())))
		print("[soak] END at %.1f min: %s (wall %.0f s)" % [t / 60.0,
			("team %d won" % rules.winner) if won else "no winner yet", (Time.get_ticks_msec() - _start_ms) / 1000.0])
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--soak-save="):
				load("res://scripts/dev/end_shot.gd").save(rules, a.trim_prefix("--soak-save="))
		get_tree().quit(0)


## --off=field_posts --posts-off-guard: with field posts switched off a match holds nothing of
## them: no post, no kit in the yard, no key, no rule of the bots.
var _posts_seen := {}

func _posts_look(rules: Node) -> void:
	if econ.posts != null:
		_posts_seen["the economy keeps field posts"] = true
	if BotPosts.of(arena) != null or rules == null:
		_posts_seen["bot teams follow the rules for posts"] = true
	if FieldPost.switched_on() or Keybinds.shown("kit"):
		_posts_seen["the kit's key or its place in the yard is shown"] = true
	for s in arena.ships.values():
		if FieldPost.is_post(s) or s.has_meta("post"):
			_posts_seen["a field post stands in the match"] = true
		if s.get("_hulk") != null and s.has_meta("apart_dmg"):
			_posts_seen["a wreck counts hits like a silent post"] = true


## How far each raid got (vision 24 Dec): the largest value of armed ships at
## the enemy's Outpost at one time, and what it left of its hull and vault.
const RAID_NEAR := 2500.0   # m from the Outpost that count as there
const RAID_GAP := 90.0      # s with nobody there end a raid
var _raids := {}            # team -> the raid it has on
var _raid_t := 0.0          # when they were looked at last

func _track_raids(rules: Node, t: float) -> void:
	for team in econ.stats.size():
		for ot in econ.stats.size():
			var b: Node = rules.home_base(ot) if ot != team else null
			var on = _raids.get(team)
			if b == null:
				if on != null and on.ot == ot and on.gone < 0.0:
					on.gone = t
					on.hull = 0.0
				continue
			var worth := 0.0
			var ships := []
			var orders := {}
			for id in arena.ships:
				var s = arena.ships[id]
				if s.alive and s.team == team and rules._armed(s) and arena.same_system(s, b) \
						and s.global_position.distance_to(b.global_position) < RAID_NEAR + b.radius:
					worth += EconDefs.design_value(s.design)
					ships.append(str(s.design.get("name", "?")))
					orders[id] = str(rules._bot_state.get(id, {}).get("goal", "?"))
			if on == null and worth > 0.0:
				on = {"ot": ot, "from": t, "seen": t, "worth": 0.0, "ships": [], "hull0": _hull(b), "hull": 1.0, "vault": 1.0, "gone": -1.0, "came": [], "orders": {}, "there": {}, "lost": 0}
				_raids[team] = on
			if on == null or on.ot != ot:
				continue
			if worth > 0.0:
				on.seen = t
			# Which order brought each ship, how long each order kept one there,
			# and who did not leave alive.
			for id in orders:
				if not on.there.has(id):
					on.came.append(orders[id])
				on.orders[orders[id]] = on.orders.get(orders[id], 0.0) + t - _raid_t
			for id in on.there:
				if on.there[id] and not (arena.ships.has(id) and arena.ships[id].alive):
					on.lost += 1
				on.there[id] = orders.has(id)
			for id in orders:
				on.there[id] = true
			if worth > on.worth:
				on.worth = worth
				on.ships = ships
			on.hull = minf(on.hull, _hull(b))
			var v: int = rules.vault_index(b)
			on.vault = minf(on.vault, b.hp[v] / b.max_hp[v] if v >= 0 else 0.0)
	_raid_t = t
	for team in _raids.keys():
		if t - float(_raids[team].seen) > RAID_GAP:
			_raid_over(team)


func _raid_over(team: int) -> void:
	var on: Dictionary = _raids[team]
	_raids.erase(team)
	print("[soak] RAID T%d on T%d min %.1f to %.1f: at most %d worth there (%s), Outpost hull %d -> %d %%, vault %d %%%s" % [team, on.ot,
		on.from / 60.0, on.seen / 60.0, int(on.worth), ", ".join(on.ships), roundi(on.hull0 * 100.0), roundi(on.hull * 100.0), roundi(on.vault * 100.0),
		", Outpost gone at min %.1f" % (on.gone / 60.0) if on.gone >= 0.0 else ""])
	var kept: Array = on.orders.keys().map(func(o): return "%s %d s" % [o, int(on.orders[o])])
	print("[soak] VISIT T%d on T%d min %.1f: came by %s, there by %s, %d of them lost there" % [team, on.ot, on.from / 60.0, ", ".join(on.came), ", ".join(kept), on.lost])
	var b: Node = arena.match_rules.home_base(on.ot)
	if b != null and on.gone < 0.0:
		print("[soak] RUIN T%d's Outpost still works with (of): %s" % [on.ot, _parts_left(b)])
		if BaseStaff.due(b) and not _ruins.has(on.ot):
			_ruins[on.ot] = on.seen


## A ruin that stood for REBUILD_BY without one part rebuilt means the staff do
## not work (vision 24 Dec: four matches ran like that before anybody saw it).
const REBUILD_BY := 600.0
var _ruins := {}   # team -> when its Outpost was first left broken

func _say_rebuilt(rules: Node, t: float) -> void:
	for team in econ.stats.size():
		var n := int(econ.stats[team].get("rebuilt", 0.0))
		var idle: bool = n == 0 and _ruins.has(team) and t - float(_ruins[team]) > REBUILD_BY and rules.home_base(team) != null
		print("[soak] REBUILT T%d: %d parts of its Outpost%s" % [team, n, "  REBUILD FAILED: a ruin for %.0f min and nothing done" % ((t - float(_ruins[team])) / 60.0) if idle else ""])


## Living parts of each kind, of those it was built with: what a raid took.
func _parts_left(b: Node) -> String:
	var have := {}
	for i in b.types.size():
		var kind := Defs.family(b.types[i])
		if not have.has(kind):
			have[kind] = [0, 0]
		have[kind][1] += 1
		have[kind][0] += int(b.hp[i] > 0.0)
	return ", ".join(have.keys().map(func(k): return "%s %d (%d)" % [k, have[k][0], have[k][1]]))


## What became of every stolen Core (vision 24 Dec): home in the thief's vault
## or won back, after how long, and whether its carrier had company.
const ESCORT_NEAR := 3000.0   # m from the carrier another armed ship of its team keeps
const ESCORT_CRUISE := 10000.0   # the same while it cruises: a few seconds away
var _thefts := {}             # whose Core -> the theft that is on

func _track_thefts(rules: Node, t: float) -> void:
	for team in rules.cores:
		var c: Dictionary = rules.cores[team]
		var by = arena.ships.get(int(c.get("carrier", 0))) if c.state == "carried" else null
		var on = _thefts.get(team)
		if by != null and by.team != team:
			if on == null:
				on = {"from": t, "by": by.team, "ship": by.display_name(), "flown": 0.0, "with": 0.0, "lost": 0, "loose": false, "seen": t}
				_thefts[team] = on
				if _staged and _lame():   # its engines are shot off: does a friend take the Core?
					for i in by.types.size():
						if Defs.family(by.types[i]) == "thruster":
							by._destroy_part(i)
			on.loose = false
			var bb: Node = rules.home_base(team)
			if bb and _staged and int(t) != int(on.get("tick", -1)) and t - float(on.get("t0", t)) < 90.0:
				if not on.has("t0"):
					on["t0"] = t
				on["tick"] = int(t)
				var loc: Vector3 = bb.to_local(by.global_position)
				print("[soak] TTR %d m v %.0f guns %d engines %.2f az %d y %d %s" % [int(by.global_position.distance_to(bb.global_position)), by.velocity.length(), Gunnery.guns_facing(bb, by).size(), rules.engines_left(by), int(rad_to_deg(atan2(loc.x, loc.z))), int(loc.y), by.display_name()])
			if by.ship_id != int(on.get("id", by.ship_id)):
				var old = arena.ships.get(int(on.id))
				var over: bool = rules.handed_over > int(on.get("overs", 0))
				print("[soak] HANDOVER of T%d's Core min %.1f: from %s (%s) to %s, %s" % [team, t / 60.0, on.ship, "engines %d %%" % roundi(rules.engines_left(old) * 100.0) if old != null and old.alive else "gone",
					by.display_name(), "a crippled thief to a sound friend" if over else "picked up after it was lost"])
				on.ship = by.display_name()
			on["id"] = by.ship_id
			on["overs"] = rules.handed_over
			if t - float(on.get("told", -100.0)) >= 30.0:
				on["told"] = t
				_carrier_line(rules, team, by, t)
			var dt: float = t - float(on.seen)
			on.flown += dt
			for id in arena.ships:
				var s = arena.ships[id]
				if s != by and s.alive and s.team == by.team and rules._armed(s) and not rules.is_base(s) and not rules.spares.has(id) \
						and arena.same_system(s, by) and s.global_position.distance_to(by.global_position) < (ESCORT_CRUISE if int(by.cruise_state) == 2 else ESCORT_NEAR):
					on.with += dt
					break
		if on == null:
			continue
		on.seen = t
		if c.state == "dropped" and not on.loose:
			on.loose = true
			on.lost += 1
		if c.state == "captured":
			_theft_over(team, t, "HOME in the thief's vault")
		elif c.state == "home" or (by != null and by.team == team):
			_theft_over(team, t, "WON BACK")
		elif c.state == "broken" or rules.out.has(team):
			_theft_over(team, t, "its team was out first")


## Every 30 s: where a stolen Core is and what holds its carrier back.
func _carrier_line(rules: Node, team: int, by: Node, t: float) -> void:
	var g = arena.galaxy
	var here: int = g.ship_system(by)
	var home: Node = rules.home_base(by.team)
	var way: Array = g.route(here, g.ship_system(home)) if home else []
	var to: Vector3 = home.global_position if home and way.is_empty() else (g.jump_point(here, way[0]) if home else by.global_position)
	var near := INF
	var who := "nobody"
	for id in g.contacts.get(by.team, []):
		var e = arena.ships.get(id)
		if e and e.alive and ShipSystems.fight_foe(by, e) and arena.same_system(e, by) and e.global_position.distance_to(by.global_position) < near:
			near = e.global_position.distance_to(by.global_position)
			who = "%s of T%d (%s)" % [e.display_name(), e.team, rules._bot_state.get(id, {}).get("goal", "-")]
	print("[soak] CARRIER of T%d's Core min %.1f: %s in system %d, %s, %.0f km to %s, %.0f m/s, cruise state %d, jump %.1f, hull %d %%, nearest enemy %s%s" % [team, t / 60.0, by.display_name(), here,
		rules._bot_state.get(by.ship_id, {}).get("goal", "-"), by.global_position.distance_to(to) / 1000.0, "the vault" if way.is_empty() else "the gate", by.velocity.length(), by.cruise_state, by.jump_charge, roundi(_hull(by) * 100.0), who, " %.0f m off" % near if near < INF else ""])
	print("[soak]    its engines %d %%, power %s, brain %d, helm %s, handover %s, held by %s" % [roundi(rules.engines_left(by) * 100.0), by.has_power(), by.count_brains(), by.inputs.get("helm", {}).get("move", "-"), rules._handovers.get(team, "-"),
		arena.ships.values().filter(func(o): return o.alive and (o.tractor_on == "ship:%d" % by.ship_id or o.hook_on == "ship:%d" % by.ship_id)).map(func(o): return o.display_name())])
	for id in arena.ships:
		var o = arena.ships[id]
		var st: Dictionary = rules._bot_state.get(id, {})
		if o.alive and o.team == by.team and st.get("goal", "") == "escort":
			print("[soak]    escort %s in system %d, %.1f km from it, %.0f m/s, cruise state %d, jump %.1f, pace %s" % [o.display_name(), g.ship_system(o),
				o.global_position.distance_to(by.global_position) / 1000.0 if arena.same_system(o, by) else -1.0, o.velocity.length(), o.cruise_state, o.jump_charge, str(st.get("pace", false)) + _escort_why(o, by, to)])


## Ahead of its carrier or behind, bound for where, and what forbids it to cruise.
func _escort_why(o: Node, by: Node, to: Vector3) -> String:
	if not arena.same_system(o, by):
		return ", another system"
	var foe = arena.ships.get(o.target_id)
	return ", ahead %.1f km, goal %.1f km off, hull %d %%, target %s, no cruise: %s" % [(by.global_position.distance_to(to) - o.global_position.distance_to(to)) / 1000.0,
		o.global_position.distance_to(arena.match_rules._bot_state[o.ship_id].get("dest", o.global_position)) / 1000.0, roundi(_hull(o) * 100.0),
		"%s %.0f m" % [foe.display_name(), foe.global_position.distance_to(o.global_position)] if foe else "-", ShipSystems._fight_why(o, arena)]


## --soak-theft=MIN:SHIP[,SHIP...]: at that minute team 0 stands before team 1's
## open vault with these ships (":free" behind them: with no enemy ships or guns;
## ":free:lame": and the thief loses its engines at once). What becomes of the Core, without a raid first.
var _staged := false

static func _lame() -> bool:
	return Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--soak-theft=") and a.ends_with(":lame"))


func _stage_theft(rules: Node, t: float) -> void:
	if _staged:
		return
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--soak-theft="):
			continue
		var parts: PackedStringArray = a.trim_prefix("--soak-theft=").split(":")
		if t < float(parts[0]) * 60.0:
			return
		_staged = true
		var b: Node = rules.home_base(1)
		var n := 0
		for design in parts[1].split(","):
			arena.spawn_ship_at(0, design, rules.with_jump_drive(DesignLib.get_design(design)), b.global_position + Vector3(120.0 * n, 0, b.radius + 250.0), 0.0, arena.galaxy.ship_system(b))
			n += 1
		b.hp[rules.vault_index(b)] = 0.0
		# A raid has shot down who stood at the dock before the vault opens: else a Mosquito
		# beside it had the Core back after a second, on three maps of eight.
		for id in arena.ships.keys():
			var o = arena.ships[id]
			if o.team == 1 and not econ.is_base(o) and arena.same_system(o, b) and o.global_position.distance_to(b.global_position) < 200.0:
				arena.ships.erase(id)
				o.queue_free()
		if parts.size() > 2:   # ":free": nobody is there to stop them
			econ.team_bots_on = false
			for id in arena.ships.keys():
				var o = arena.ships[id]
				if o.team == 1 and not econ.is_base(o):
					arena.ships.erase(id)
					o.queue_free()
			for i in b.types.size():
				if Defs.family(b.types[i]) in ["laser", "cannon", "rocket"]:
					b.hp[i] = 0.0
		print("[soak] a theft is staged with ", parts[1])


## --board-trip=METRES: each team has a Prospector at home and a Wasp so far from
## the enemy's base from the start, and the boarding ships go out from the start (CombatArena): prints their way.
var _trip_t := -1.0

func _stage_trip(rules: Node, t: float) -> void:
	var home := "--board-home" in OS.get_cmdline_user_args()   # a Wasp at each team's own base instead, nothing else
	var out := 0.0
	for a in OS.get_cmdline_user_args():
		out = float(a.get_slice("=", 1)) if a.begins_with("--board-trip=") else out
	var stage := home or out > 0.0
	if t < maxf(_trip_t, 5.0) or not (stage or "--board-why" in OS.get_cmdline_user_args()):
		return
	if _trip_t < 0.0 and stage:
		for team in rules.teams:
			var b = rules.home_base(team)
			if home:
				arena.spawn_ship_at(team, "Wasp", rules.with_jump_drive(DesignLib.get_design("Wasp")), b.global_position + Vector3(0, 0, b.radius + 250.0), 0.0, arena.galaxy.ship_system(b))
			for ot in [] if home else rules.teams:
				arena.spawn_ship_at(ot, "Prospector" if ot == team else "Wasp", rules.with_jump_drive(DesignLib.get_design("Prospector" if ot == team else "Wasp")), b.global_position + Vector3(0, 0, b.radius + (250.0 if ot == team else out)), 0.0, arena.galaxy.ship_system(b))
	_trip_t = t + 20.0
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.has_meta("board_trip"):
			var st: Dictionary = rules._bot_state.get(id, {})
			var on = arena.ships.get(s.target_id)
			print("[trip] t%d %s of team %d for %d s, %d m/s, %d m to go, cruise %s, hit %d s ago, system %d goal %s in system %s, %s, hull %.2f" % [int(t), s.design_name, s.team, int(arena._time - float(s.get_meta("board_trip"))), int(s.velocity.length()), int(s.global_position.distance_to(st.get("dest", Vector3.ZERO))), s.cruise, int(Defs.game_time() - s.last_hit), arena.galaxy.ship_system(s), st.get("goal", "-"), st.get("sys", "-"),
				"on %s at %d m, stations %d" % [on.design_name, int(s.global_position.distance_to(on.global_position)), BotBoard.stations(arena, on)] if on != null else "no target", s.health_fraction()])
			# What there is to board here, and how far from the guns at home.
			var other = rules.home_base(1 - s.team)
			if other != null and arena.same_system(other, s):
				for e in arena.ships.values():
					if e.alive and e.team == 1 - s.team and BotBoard.big(e.design) and not rules.is_base(e):
						print("   there: %s, %s, seen %s, %d m from its base, %d m from us" % [e.design_name, "flies" if arena.same_system(e, s) else "elsewhere", e.ship_id in arena.galaxy.contacts.get(s.team, []), int(e.global_position.distance_to(other.global_position)), int(e.global_position.distance_to(s.global_position))])
			if "--soak-debug" in OS.get_cmdline_user_args():
				var b = rules.home_base(1 - s.team)
				print("   speed %d, on speed %d, cruise %s, move %s, base %d m, helm %s, dest %s" % [int(s.velocity.length()), int(on.velocity.length()) if on else -1, s.cruise_state, s.inputs.get("helm", {}).get("move"), int(b.global_position.distance_to(s.global_position)), s.inputs.get("helm", {}), int(s.global_position.distance_to(st.get("dest", Vector3.ZERO)))])


func _theft_over(team: int, t: float, what: String) -> void:
	var on: Dictionary = _thefts[team]
	_thefts.erase(team)
	print("[soak] THEFT T%d's Core by T%d (%s) min %.1f: %s after %.1f min, %.1f min of it aboard, %s (company %d %% of the time), knocked loose %d times" % [team, on.by, on.ship,
		on.from / 60.0, what, (t - on.from) / 60.0, on.flown / 60.0, "ESCORTED" if on.with > on.flown * 0.5 else "ALONE", roundi(100.0 * on.with / maxf(on.flown, 0.1)), on.lost])


func _hull(b: Node) -> float:
	var have := 0.0
	var full := 0.0
	for i in b.hp.size():
		have += maxf(b.hp[i], 0.0)
		full += b.max_hp[i]
	return have / maxf(full, 1.0)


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
				if OS.get_cmdline_user_args().has("--soak-debug") and rules != null and rules._bot_state.has(id) and rules._bot_state[id].goal in ["raid", "gather"]:
					var bs: Dictionary = rules._bot_state[id]
					var g = arena.galaxy
					var tg = arena.ships.get(s.target_id)
					print("  [raid] T%d %s sys %d -> %d dist %d v %d jump_note '%s' target %s thr %d" % [team, s.design.get("name", "?"),
						g.ship_system(s), int(bs.get("sys", -1)), int(s.global_position.distance_to(bs.dest)), int(s.velocity.length()),
						str(s.get("jump_note")), (tg.design.get("name", "?") + " " + str(int(tg.global_position.distance_to(s.global_position))) + "m") if tg else "-",
						s.count_alive("thruster")])
				if FarmBot.wants(s, econ):
					var fs: String = s.get_meta("farm_state", "?")
					farm[fs] = farm.get(fs, 0) + 1
					farm["cargo"] = farm.get("cargo", 0) + int(econ.used(s.ship_id))
					var rk: int = s.get_meta("farm_rock", -1)
					if OS.get_cmdline_user_args().has("--soak-debug") and t > 1800.0:
						var g2 = arena.galaxy
						var here: int = g2.ship_system(s) if g2 != null and g2.built else -1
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
	if BotBoard.TALLY and not BotBoard.tally.is_empty():
		print("[soak] why no bot goes boarding: %s" % [BotBoard.tally])


## Where in its system a fight begins: the nearest of the places ships go to.
func _place(s: Node, sys: int) -> String:
	var g = arena.get("galaxy")
	if g == null or sys < 0:
		return "somewhere"
	var at: Vector3 = s.global_position
	var near := {}
	for b in arena.ships.values():
		if b.alive and Outpost.is_base(b) and g.ship_system(b) == sys:
			near["a field post" if FieldPost.is_post(b) else "an Outpost"] = b.global_position.distance_to(at)
	var sy: Dictionary = g.system(sys)
	if sy.get("merchant", false) and sy.has("station"):
		near["the Exchange"] = g.to_world(sys, sy.station).distance_to(at)
	for to in sy.jumps:
		near["a gate"] = minf(near.get("a gate", INF), g.jump_point(sys, int(to)).distance_to(at))
	for pk in sy.get("pockets", []):
		near["ore"] = minf(near.get("ore", INF), g.to_world(sys, pk.pos).distance_to(at))
	var best := ""
	for k in near:
		if best == "" or near[k] < near[best]:
			best = k
	return "%.1f km from %s" % [near[best] / 1000.0, best] if best != "" else "somewhere"


func _scan_fights(t: float) -> void:
	var gx = arena.get("galaxy")
	for id in arena.ships:
		var sh = arena.ships[id]
		if not is_instance_valid(sh):
			continue
		if gx and sh.alive and not sh.get("stowed") and not arena._has_human(id):
			var sys: int = gx.ship_system(sh)
			var rr: float = (sh.global_position - gx.to_world(sys, Vector3.ZERO)).length() / GalaxyGen.radius_of(gx.system(sys))
			if rr > _edge_max:
				_edge_max = rr
				_edge_who = "%s T%d in %s" % [sh.display_name(), sh.team, gx.system(sys).name]
			if rr > Galaxy.EDGE_WARN:
				_edge_out += 1
		var n := int(sh.get_meta("foe_hit_n", 0))
		if n == int(_seen_hits.get(id, 0)):
			continue
		_seen_hits[id] = n
		var a := int(sh.team)
		var b := int(sh.get_meta("foe_hit_team", -1))
		if a < 0 or b < 0:
			continue
		var key := "%d-%d" % [mini(a, b), maxi(a, b)]
		var last: float = float(_pair_last.get(key, -1000.0))
		_pair_last[key] = t
		if t - last < FIGHT_GAP:
			continue
		if a < 4 and b < 4:
			var sy: int = int(sh.get("system")) if sh.get("system") != null else -1
			_fights.append([t, mini(a, b), maxi(a, b), sy, _place(sh, sy)])
		elif a == 8 or b == 8:
			_pirate_fights += 1


func _step_turned(t: float, rules: Node) -> void:
	var base: Node = rules.home_base(0)
	if base == null:
		return
	var ph: Node = arena.galaxy.phenomena
	var sys: int = arena.galaxy.ship_system(base)
	if not ph.seeds.has(sys):
		ph.seed_system(sys, 1)
		ph.seeds[sys].at = ph.clock() - float(ph.seeds[sys].dur) * Phenomena.STAR_TURNS
		_turned[-1] = "begun"
	for s: Node in arena.ships.values():
		if s.team != 0 or s.design.get("base", false):
			continue
		var what := "in the hangar" if s.stowed else "out"
		var had: Array = _turned.get(s.ship_id, ["", ""])
		if s.alive and had[1] != what:
			print("[turned] %.1f %s (%d) %s, %s%s" % [t / 60.0, s.design.name, s.ship_id, what, "no shield" if StrangeWarn.bare_design(s.design) else "shield", "" if had[0] != "" else ", first seen"])
			_turned[s.ship_id] = [str(s.design.name), what]
	for id in _turned.keys():
		if id > 0 and _turned[id][1] != "lost" and (not arena.ships.has(id) or not arena.ships[id].alive):
			print("[turned] %.1f %s (%d) lost" % [t / 60.0, _turned[id][0], id])
			_turned[id][1] = "lost"
