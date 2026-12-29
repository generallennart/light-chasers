class_name DeepSurvey
extends Node
## Deep survey (later list stage 2, vision PASS 23 Dec: specs/deep-survey.md).
## G 7 Dec: "games must end ... ways to scan for and eliminate stragglers".
##
## A team buys it from its yard (Y, card "Deep survey") against ONE enemy
## team, but only once that team is beaten or gone to ground:
##   A  it has no Outpost left;
##   B  it is down to its last ships (<= 2 out, armed value < 25% of its best);
##   C  game time >= 40 min, and for 12 min no fight between the two teams
##      AND no sensor contact of the buyer with any of its ships.
## The clock alone never opens it, so scouting stays the way to find people.
## The target is told at once; after a 20 s charge the buyer sees rough
## areas (0.5 R, then 0.2 R, then exact markers), each use dearer; from the
## second exact one on they get cheaper again (vision 24 Dec: a team that runs
## at every warning held out for half an hour while the hunters saved). The found
## team sees the same areas. Everything runs on game time.
## Host owns the state; clients get it through MatchRules' sync.

# Scrip, 1st / 2nd / 3rd use against a team. Vision 24 Dec: who hides is found
# exactly within about 20 minutes of the survey opening, out within about 30
# (a team earns some 75 Scrip a minute; 400/800/1600 took 36).
const PRICES := [400.0, 600.0, 1000.0]
const DATA_SHARE := 0.5                  # Survey Data pays, one for one, at most this share of a survey (knob "survey_data_share", 0 = none; vision 29 Dec)
const REPEAT := 0.5                      # each further exact one costs this share of the last, never below the 1st price (knob "survey_repeat")
const AREA := [0.5, 0.2, 0.0]            # area radius as a share of the system radius (0 = exact)
const CHARGE := 20.0                     # s between buying and the result
const SHOW := 90.0                       # s the areas stay on the map
const SHOW_EXACT := 60.0                 # s the exact markers stay
const FADE := 15.0                       # s the map circles fade out at the end
const COOLDOWN := 180.0                  # s between two surveys by one team
const HIDE_AFTER_MIN := 40.0             # rule C: not before this game minute
const HIDE_MIN := 12.0                   # rule C: minutes with no fight and no contact
const LAST_SHIPS := 2                    # rule B: ships out at most
const LAST_SHARE := 0.25                 # rule B: armed value below this share of its best
const GROUP := 1500.0                    # m: ships this close count as one group
const BOT_LEAD := 600.0                  # s a bot team keeps a survey area as a goal
const SWEEP_STEP := 4500.0               # m between the points hunters look from (sensors reach 3 km)
const SWEEP_MOST := 40                   # points per area at most, from the middle outwards
const BOT_REACHED := 1500.0              # m: a hunter this near a point has looked there (nearer where sight is short)
const CLOSE_SHARE := 0.6              # hunters set out to wait near once the team has this share of the price
const CLOSE_WAIT := 300.0              # s a bot team that can pay waits for its hunters to be there
const WAIT_RING := 0.3                 # hunters wait this share of the system radius round the last spot
const LOST_AREA := 0.1                 # round the last exact spot: search this share of the system radius
const RUN_TIME := 900.0                # s a bot team in hiding has to reach its next place
const TICK := 0.5

var rules: Node
var arena: Node
var galaxy: Node

# Synced to clients (MatchRules._state).
var charges: Array = []        # {"by", "on", "ends", "stage"}
var results: Array = []        # {"by", "on", "stage", "until", "show", "areas": [{"sys", "c", "r", "core", "n"}], "exact": [[id, pos, sys, hazard it sits in or ""]]}
var uses: Dictionary = {}      # "by>on" -> surveys bought
var spent: Dictionary = {}     # team -> Survey Data it paid with; Galaxy.survey_data stays what it found (the end table)
var ready_at: Dictionary = {}  # team -> clock when it may buy again
var open: Dictionary = {}      # "by>on" -> "A" | "B" | "C" | ""

# Host only.
var peak: Dictionary = {}       # team -> best armed value so far
var last_fight: Dictionary = {} # "a|b" (a < b) -> Defs.game_time() of the last foe hit between them
var last_seen: Dictionary = {}  # "by>on" -> clock of the buyer's last contact with any ship of on
var open_secs: Dictionary = {"A": 0.0, "B": 0.0, "C": 0.0}   # soak: seconds a pair was open, by rule
var bought: Array = []          # soak: [minute, by, on, rule, stage]
var leads: Dictionary = {}      # bot team -> {"on": whom it looks for, "areas": [...], "until"}
var near: Dictionary = {}       # bot team -> {"on", "sys", "c"}: where its last survey of on found them
var _rich_at: Dictionary = {}   # bot team -> clock since when it can pay for the exact survey
var evade: Dictionary = {}      # ship id -> {"dest", "sys", "until"}
var _runs: Dictionary = {}      # bot team -> how often it has left a hiding place
var _tick := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7741
	if "--map-hash" in OS.get_cmdline_user_args() and not multiplayer.is_server():   # tools/galaxy_lan.sh: what a friend's shipyard shows
		while arena.economy == null or not arena.economy.view.snap.has_all(["ships", "merchants"]):
			await get_tree().process_frame
		for id in arena.ships:   # ... and how long a full ship's jump takes there
			if arena.economy.view.snap["ships"].get(id, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0])[9] > 0:
				print("[survey] jump %d s" % roundi(ShipSystems.emergency_secs(arena.ships[id], arena)))
				break
		print("[survey] purse %s" % Items.num(scrip(0)))


static func key(by: int, on: int) -> String:
	return "%d>%d" % [by, on]


static func knob(n: String, d: float) -> float:
	return float(Net.settings.get(n, d))


func price(by: int, on: int) -> float:
	var used := int(uses.get(key(by, on), 0))
	var p: float = PRICES[mini(used, PRICES.size() - 1)]
	if used >= PRICES.size():
		p = maxf(PRICES[0], p * pow(knob("survey_repeat", REPEAT), used - PRICES.size() + 1))
	return p * knob("survey_price", PRICES[0]) / PRICES[0]


## Survey Data a team has found and not yet paid with.
func data_left(t: int) -> int:
	return maxi(0, int(galaxy.survey_data.get(t, 0)) - int(spent.get(t, 0)))


## What Survey Data pays of the next survey; it goes first, by itself.
func data_part(by: int, on: int) -> int:
	return 0 if no_cost() else mini(data_left(by), int(price(by, on) * clampf(knob("survey_data_share", DATA_SHARE), 0.0, 1.0)))


## The rest, in Scrip.
func scrip_part(by: int, on: int) -> float:
	return price(by, on) - data_part(by, on)


## "600 · 240 from Survey Data, 360 Scrip": both parts, before the press.
func price_words(by: int, on: int) -> String:
	if no_cost():
		return "free"
	var part := data_part(by, on)
	if part == 0:
		return "%s Scrip" % Items.num(price(by, on))
	return "%s · %d from Survey Data, %s Scrip" % [Items.num(price(by, on)), part, Items.num(scrip_part(by, on))]


func stage_next(by: int, on: int) -> int:
	return mini(int(uses.get(key(by, on), 0)) + 1, 3)


## The merchants live on the host; a friend's PC has them from the snapshot.
func _traders() -> Dictionary:
	return arena.economy.view.snap.get("merchants", {}) if arena.economy != null and arena.economy.view != null else {}


func no_cost() -> bool:
	return arena.economy == null or (arena.economy.merchants == null and _traders().is_empty())


func scrip(t: int) -> float:
	if no_cost():
		return INF
	return arena.economy.merchants.team_scrip(t) if arena.economy.merchants != null else float(_traders().get("scrip", {}).get(t, 0.0))


## Which rule opens by's survey of on right now ("" = shut). Host.
func rule(by: int, on: int) -> String:
	if by == on or on >= rules.teams or rules.out.has(on) or rules.out.has(by):
		return ""
	var home: Node = rules.home_base(on)
	if home == null or not home.types.has("vault"):   # a field post is no Outpost
		return "A"
	var n := 0
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team == on and not MatchRules.is_base(s) and not s.stowed:
			n += 1
	var best: float = float(peak.get(on, 0.0))
	if n <= LAST_SHIPS and best > 0.0 and rules._armed_value(on) < best * LAST_SHARE:
		return "B"
	var quiet := knob("survey_hide_minutes", HIDE_MIN) * 60.0
	if rules.clock >= knob("survey_hide_after", HIDE_AFTER_MIN) * 60.0 \
			and Defs.game_time() - float(last_fight.get(_pair(by, on), 0.0)) >= quiet \
			and rules.clock - float(last_seen.get(key(by, on), 0.0)) >= quiet:
		return "C"
	return ""


static func _pair(a: int, b: int) -> String:
	return "%d|%d" % [mini(a, b), maxi(a, b)]


## Why the card is shut or what it waits for, for the yard (client side).
## "" = it can be bought now; else why not: out, charging, shut, wait, base, scrip.
func shut_why(by: int, on: int) -> String:
	if rules.out.has(on):
		return "out"
	for c in charges:
		if c.by == by and c.on == on:
			return "charging"
	if str(open.get(key(by, on), "")) == "":
		return "shut"
	if rules.clock < float(ready_at.get(by, 0.0)):
		return "wait"
	if arena.economy and arena.economy.yard_of(by) == null:
		return "base"
	return "scrip" if scrip(by) < scrip_part(by, on) else ""


func card_line(by: int, on: int) -> String:
	var tn: String = Clarity.TEAM_NAMES[on % 4]
	match shut_why(by, on):
		"out":
			return "%s is out of the match." % tn
		"charging":
			for c in charges:
				if c.by == by and c.on == on:
					return "Charging: result in %d s." % ceili(float(c.ends) - rules.clock)
		"shut":
			return "Ready once %s has no Outpost, is down to its last ships, or has hidden for %d min (from minute %d)." % [
				tn, int(knob("survey_hide_minutes", HIDE_MIN)), int(knob("survey_hide_after", HIDE_AFTER_MIN))]
		"wait":
			return "Next survey in %d s." % _wait_left(by)
		"base":
			return "Your team needs its Outpost to send a survey."
		"scrip":
			return "You have %d Scrip." % int(scrip(by))
	return "Ready: " + {"A": "%s has no Outpost." % tn, "B": "%s is down to its last ships." % tn,
		"C": "%s is hiding." % tn}.get(str(open[key(by, on)]), "")


func _wait_left(by: int) -> int:
	return ceili(float(ready_at.get(by, 0.0)) - rules.clock)


## The words on the shut button.
func shut_word(by: int, on: int) -> String:
	match shut_why(by, on):
		"charging":
			return "CHARGING"
		"wait":
			return "WAIT %d s" % _wait_left(by)
		"scrip":
			return "NEEDS %d SCRIP" % ceili(scrip_part(by, on))
	return "NOT YET"


func can_buy(by: int, on: int) -> bool:
	return shut_why(by, on) == ""


func stage_words(st: int) -> String:
	return ["", "wide areas", "small areas", "exact positions (%d s)" % int(knob("survey_show_exact", SHOW_EXACT))][st]


# --- Host -------------------------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func request(on: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	var c = arena.crew.get(peer)
	if c == null or arena.team_out(int(c.team)):
		return
	var why := buy(int(c.team), on)
	if why != "":
		arena.refuse_peer(peer, "DEEP SURVEY", why)


## Buy a survey of on for team by. Returns "" or why not.
func buy(by: int, on: int) -> String:
	if not multiplayer.is_server():
		return "host only"
	var line := card_line(by, on)
	if not can_buy(by, on):
		return line
	var p := scrip_part(by, on)
	var data := data_part(by, on)
	if not no_cost():
		arena.economy.merchants.add_scrip(by, -p)
		spent[by] = int(spent.get(by, 0)) + data
	var st := stage_next(by, on)
	uses[key(by, on)] = int(uses.get(key(by, on), 0)) + 1
	ready_at[by] = rules.clock + knob("survey_cooldown", COOLDOWN)
	var charge := knob("survey_charge", CHARGE)
	charges.append({"by": by, "on": on, "ends": rules.clock + charge, "stage": st})
	var r := str(open.get(key(by, on), ""))
	bought.append([rules.clock / 60.0, by, on, r, st])
	print("[survey] SURVEY T%d->T%d at min %.1f (rule %s, stage %d, %d Scrip, %d Survey Data)" % [by, on, rules.clock / 60.0, r, st, int(p) if not no_cost() else 0, data])
	arena.log_event("survey", {"by": by, "on": on, "rule": r, "stage": st})
	var bn: String = Clarity.TEAM_NAMES[by % 4]
	var onn: String = Clarity.TEAM_NAMES[on % 4]
	_tell_team(on, "%s IS SEARCHING FOR YOU" % bn, "in %d s they see %s" % [int(charge), ["", "wide areas you are in", "small areas you are in", "exactly where you are"][st]])
	arena.news_to(on, "sonar_ping")
	if TeamBot._is_bot_team(arena, on) and rules.home_base(on) == null:
		_run_away(on)
	return ""


## A bot team without an Outpost leaves at the warning, its Core with it: to a
## far place, every other time in another system. Nobody would stand still with
## the Core (vision 24 Dec; a pair that did was found by its first exact survey).
func _run_away(t: int) -> void:
	_runs[t] = int(_runs.get(t, 0)) + 1
	var n: int = _runs[t]
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team != t or not s.alive or s.stowed or MatchRules.is_base(s):
			continue
		var sys: int = galaxy.ship_system(s)
		if n % 2 == 0:
			for to in galaxy.system(sys).links:
				if galaxy.system(to).homes.is_empty() and not galaxy.no_entry(to):
					sys = to
					break
		var spot: Vector3 = Vector3.RIGHT.rotated(Vector3.UP, 1.3 + 2.1 * n) * GalaxyGen.radius_of(galaxy.system(sys)) * 0.75
		evade[id] = {"dest": galaxy.inside(sys, galaxy.to_world(sys, spot)), "sys": sys, "until": rules.clock + RUN_TIME, "core": true}
	print("[survey] T%d leaves its hiding place at min %.1f (%d)" % [t, rules.clock / 60.0, n])


func step(delta: float) -> void:
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	var now: float = rules.clock
	var gt := Defs.game_time()
	for t in rules.teams:
		peak[t] = maxf(float(peak.get(t, 0.0)), rules._armed_value(t))
	# Fights between two teams: a foe hit either way (soak's fight rule).
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.has_meta("foe_hit_t"):
			continue
		var ft := float(s.get_meta("foe_hit_t"))
		var ot := int(s.get_meta("foe_hit_team", -1))
		if ot < 0 or ot >= rules.teams or s.team >= rules.teams or gt - ft > 2.0:
			continue
		var pk := _pair(s.team, ot)
		last_fight[pk] = maxf(float(last_fight.get(pk, 0.0)), ft)
	for by in rules.teams:
		for id in galaxy.contacts.get(by, []):
			var e = arena.ships.get(id)
			if e and e.alive and e.team < rules.teams and e.team != by:
				last_seen[key(by, e.team)] = now
	for by in rules.teams:
		for on in rules.teams:
			if by == on:
				continue
			var r := rule(by, on)
			open[key(by, on)] = r
			if r != "":
				open_secs[r] = float(open_secs[r]) + TICK
	for c in charges.duplicate():
		if now >= float(c.ends):
			charges.erase(c)
			_land(c)
	for res in results.duplicate():
		if now >= float(res.until):
			results.erase(res)
			if int(res.stage) >= 3:
				_lost_them(res)
			continue
		if int(res.stage) >= 3:
			var ex := []
			for id in res.get("ids", []):
				var e = arena.ships.get(id)
				if e and e.alive:
					var es: int = galaxy.ship_system(e)
					var danger: Array = galaxy.cruise_danger_at(e.global_position, galaxy.hazard_volumes(es), 0.0, es)
					ex.append([id, e.global_position, es, str(danger[0]) if not danger.is_empty() else ""])
			res.exact = ex
			_follow(res)
	for id in evade.keys():
		if now >= float(evade[id].until):
			evade.erase(id)
	for t in leads.keys():
		if now >= float(leads[t].until) or leads[t].areas.is_empty() or rules.out.has(int(leads[t].on)):
			leads.erase(t)
	_bots_buy()


func _land(c: Dictionary) -> void:
	var by := int(c.by)
	var on := int(c.on)
	var st := int(c.stage)
	if rules.out.has(on):
		return
	var share: float = AREA[st - 1] * knob("survey_area", 1.0)
	var areas := []
	var ids := []
	var biggest := 0.0
	# The Core, wherever its team has it: in a vault (the Outpost, a place of
	# its own) or aboard one of the ships (G 23 Dec: hidden until stolen or
	# the lategame scanner sees it). A stolen or loose one shows to all anyway.
	var vault_at: Node = rules.home_base(on) if str(rules.cores.get(on, {}).get("state", "")) == "home" else null
	var cr: Dictionary = rules.cores.get(on, {})
	var carrier := int(cr.get("carrier", 0)) if str(cr.get("state", "")) == "carried" else 0
	for g in groups(on):
		var sys: int = g.sys
		var R: float = GalaxyGen.radius_of(galaxy.system(sys))
		var r: float = share * R
		var centre: Vector3 = g.c
		if st < 3:
			# The circle is shifted at random: the team is somewhere inside,
			# never at the middle.
			var room: float = maxf(r - float(g.spread) - 100.0, 0.0)
			var d: float = minf(_rng.randf_range(0.3, 0.7) * r, room)
			var a := _rng.randf() * TAU
			centre += Vector3(cos(a), 0.0, sin(a)) * d
			biggest = maxf(biggest, r)
		# A group at its Outpost and the vaulted Core are ONE area: two shifted
		# circles round one spot would give the spot away where they cross.
		var with_core: bool = vault_at != null and galaxy.ship_system(vault_at) == sys \
				and galaxy.local_of(vault_at.global_position).distance_to(centre) <= maxf(r, 2.0 * GROUP)
		if with_core:
			vault_at = null
		areas.append({"sys": sys, "c": centre, "r": r, "core": with_core or carrier in g.ids, "n": g.ids.size()})
		ids.append_array(g.ids)
	if vault_at:
		var vs: int = galaxy.ship_system(vault_at)
		var r2: float = share * GalaxyGen.radius_of(galaxy.system(vs))
		var cc: Vector3 = galaxy.local_of(vault_at.global_position)
		if st < 3:
			var a2 := _rng.randf() * TAU
			cc += Vector3(cos(a2), 0.0, sin(a2)) * _rng.randf_range(0.3, 0.7) * r2
			biggest = maxf(biggest, r2)
		areas.append({"sys": vs, "c": cc, "r": r2, "core": true, "n": 0})
	var show := knob("survey_show_exact", SHOW_EXACT) if st >= 3 else knob("survey_show", SHOW)
	var res := {"by": by, "on": on, "stage": st, "until": rules.clock + show, "show": show, "areas": areas, "ids": ids, "exact": []}
	results.append(res)
	var bn: String = Clarity.TEAM_NAMES[by % 4]
	var onn: String = Clarity.TEAM_NAMES[on % 4]
	if st >= 3:
		_tell_team(on, "%s SEES WHERE YOU ARE" % bn, "for %d s" % int(show))
		arena.news_to(on, "sonar_ping", 2)
	else:
		_tell_team(on, "%s KNOWS YOUR AREA" % bn, "it does not follow you, so move away")
		arena.news_to(on, "sonar_ping")
	_tell_team(by, "%s FOUND" % onn, "%d %s on your maps" % [areas.size(), ("place" if st >= 3 else "area") + ("" if areas.size() == 1 else "s")])
	print("[survey] LANDED T%d->T%d stage %d: %d areas, r %.0f m" % [by, on, st, areas.size(), biggest])
	if TeamBot._is_bot_team(arena, by):
		leads[by] = {"on": on, "areas": _sweep(areas), "until": rules.clock + knob("survey_bot_lead", BOT_LEAD)}
		_rich_at.erase(by)
		if not areas.is_empty():
			var a0: Dictionary = areas[0]
			for a in areas:
				if a.core:
					a0 = a
			near[by] = {"on": on, "sys": a0.sys, "c": a0.c}
	if TeamBot._is_bot_team(arena, on) and st < 3:
		if rules.home_base(on) != null:
			_plan_evade(on, res)
		else:
			_run_clear(on, areas)   # it left at the warning


## Its next place lies in a circle the survey just drew: another one.
func _run_clear(t: int, areas: Array) -> void:
	for id in evade:
		var s = arena.ships.get(id)
		if s == null or s.team != t:
			continue
		var e: Dictionary = evade[id]
		var c0: Vector3 = galaxy.to_world(int(e.sys), Vector3.ZERO)
		var out_from: Vector3 = e.dest - c0
		for k in 12:
			var spot: Vector3 = galaxy.inside(int(e.sys), c0 + out_from.rotated(Vector3.UP, TAU * k / 12.0))
			if not areas.any(func(a): return int(a.sys) == int(e.sys) and (a.c as Vector3).distance_to(spot - c0) <= float(a.r)):
				e.dest = spot
				break


## The areas as points to look from, a spiral from each middle outwards: from
## the middle alone a ship sees 3 km of an area 13 to 34 km wide (soak 23 Dec:
## two surveys bought, nobody found).
static func _sweep(areas: Array) -> Array:
	var out := []
	for a in areas:
		var turn := 0.0
		for k in SWEEP_MOST:
			var d := SWEEP_STEP * turn / TAU
			if k > 0 and d > maxf(float(a.r) - SWEEP_STEP * 0.4, 0.0):
				break
			var p: Dictionary = a.duplicate()
			p.c = (a.c as Vector3) + Vector3(cos(turn), 0.0, sin(turn)) * d
			out.append(p)
			# Even steps along the spiral.
			turn = TAU if k == 0 else turn + SWEEP_STEP / maxf(d, SWEEP_STEP)
	return out


## The team's ships outside its hangar as groups: [{"sys", "c", "spread", "ids"}].
func groups(t: int) -> Array:
	var out := []
	var left := []
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team == t and not s.stowed and not MatchRules.is_base(s):
			left.append(s)
	while not left.is_empty():
		var seed_s = left.pop_back()
		var sys: int = galaxy.ship_system(seed_s)
		var g := [seed_s]
		var grew := true
		while grew:
			grew = false
			for o in left.duplicate():
				if galaxy.ship_system(o) != sys:
					continue
				for m in g:
					if o.global_position.distance_to(m.global_position) <= GROUP:
						g.append(o)
						left.erase(o)
						grew = true
						break
		var c := Vector3.ZERO
		for m in g:
			c += galaxy.local_of(m.global_position)
		c /= float(g.size())
		var spread := 0.0
		var gids := []
		for m in g:
			spread = maxf(spread, galaxy.local_of(m.global_position).distance_to(c))
			gids.append(m.ship_id)
		out.append({"sys": sys, "c": c, "spread": spread, "ids": gids})
	return out


## A found bot team (vision): it stays to defend its Core or its last base;
## a group with neither in its area moves to another place in the same
## system, outside the area. On an exact fix nobody runs.
func _plan_evade(t: int, res: Dictionary) -> void:
	var base: Node = rules.home_base(t)
	var core: Dictionary = rules.cores.get(t, {})
	var carrier := int(core.get("carrier", 0)) if str(core.get("state", "")) == "carried" else 0
	for a in res.areas:
		if a.core:
			continue
		var sys: int = a.sys
		var c: Vector3 = a.c
		var r: float = a.r
		if base and galaxy.ship_system(base) == sys and galaxy.local_of(base.global_position).distance_to(c) <= r:
			continue   # defends its base
		var members := []
		var keep := false
		for id in arena.ships:
			var s = arena.ships[id]
			if s.alive and s.team == t and not s.stowed and not MatchRules.is_base(s) and galaxy.ship_system(s) == sys \
					and galaxy.local_of(s.global_position).distance_to(c) <= r:
				members.append(s)
				if s.ship_id == carrier:
					keep = true
		if keep:
			continue   # defends its Core
		var dest := Vector3.INF
		var best := INF
		var here: Vector3 = c if members.is_empty() else galaxy.local_of(members[0].global_position)
		for p in rules.bot_places(sys):
			var lp: Vector3 = galaxy.local_of(p)
			if lp.distance_to(c) > r * 1.1 and lp.distance_to(here) < best:
				best = lp.distance_to(here)
				dest = lp
		if dest == Vector3.INF:
			var out_dir := (here - c)
			out_dir.y = 0.0
			dest = c + (out_dir.normalized() if out_dir.length() > 1.0 else Vector3.RIGHT) * r * 1.3
		dest = galaxy.inside(sys, galaxy.to_world(sys, dest))
		for s in members:
			evade[s.ship_id] = {"dest": dest, "sys": sys, "until": res.until}


## While an exact survey shows them, a bot team's hunters fly to where the
## enemy is now, as a player does by the map.
func _follow(res: Dictionary) -> void:
	var by := int(res.by)
	if not TeamBot._is_bot_team(arena, by) or res.exact.is_empty():
		return
	var spots := []
	for e in res.exact:
		spots.append({"sys": int(e[2]), "c": galaxy.local_of(e[1]), "r": 0.0, "core": false, "n": 1})
	leads[by] = {"on": int(res.on), "areas": spots, "until": float(res.until) + knob("survey_bot_lead", BOT_LEAD)}
	near[by] = {"on": int(res.on), "sys": spots[0].sys, "c": spots[0].c}


## The exact spots have gone out: look round the last ones, middle first.
func _lost_them(res: Dictionary) -> void:
	var by := int(res.by)
	if not TeamBot._is_bot_team(arena, by) or res.exact.is_empty() or not leads.has(by):
		return
	var areas := []
	for e in res.exact:
		var c: Vector3 = galaxy.local_of(e[1])
		if areas.any(func(a): return a.sys == int(e[2]) and c.distance_to(a.c) < SWEEP_STEP):
			continue
		areas.append({"sys": int(e[2]), "c": c, "r": LOST_AREA * GalaxyGen.radius_of(galaxy.system(int(e[2]))), "core": false, "n": 1})
	leads[by].areas = _sweep(areas)


func _hunts(s: Node) -> bool:
	return s.alive and MatchRules._armed(s) and not rules.spares.has(s.ship_id) and not MatchRules.is_base(s) \
			and not (arena.economy and FarmBot.wants(s, arena.economy))


## The exact survey shows them for a minute only, so a bot team buys it when
## at least half of its hunters wait in the system it last found them in
## (hidden match 23 Dec: bought from home, the hunters came 6 minutes later).
func _close_enough(by: int, on: int) -> bool:
	if stage_next(by, on) < 3 or int(near.get(by, {}).get("on", -1)) != on:
		return true
	if not _rich_at.has(by):
		_rich_at[by] = rules.clock
	if rules.clock - float(_rich_at[by]) > CLOSE_WAIT:
		return true
	var all := 0
	var there := 0
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team == by and _hunts(s):
			all += 1
			if galaxy.ship_system(s) == int(near[by].sys):
				there += 1
	return there * 2 >= all


## Where hunters wait while their team saves the last of the price, or {}.
func _wait_goal(s: Node) -> Dictionary:
	var n: Dictionary = near.get(s.team, {})
	if n.is_empty() or no_cost() or not _hunts(s):
		return {}
	var on := int(n.on)
	# Paid and on its way: they stay, or they are half way home when it lands.
	var running := charges.any(func(c): return int(c.by) == s.team and int(c.stage) >= 3)
	if rules.out.has(on) or not _bot_wants(on) or not running \
			and (stage_next(s.team, on) < 3 or scrip(s.team) < scrip_part(s.team, on) * CLOSE_SHARE):
		return {}
	# Spread out: one in the middle, the others round it, so one is near
	# wherever the exact spot turns up.
	var all: Array = arena.ships.keys().filter(func(id): return arena.ships[id].team == s.team and _hunts(arena.ships[id]))
	all.sort()
	var k: int = all.find(s.ship_id)
	var at: Vector3 = n.c
	if k > 0:
		at += Vector3.RIGHT.rotated(Vector3.UP, TAU * k / (all.size() - 1)) * WAIT_RING * GalaxyGen.radius_of(galaxy.system(int(n.sys)))
	return {"goal": "survey_wait", "dest": galaxy.inside(int(n.sys), galaxy.to_world(int(n.sys), at)), "sys": int(n.sys)}


## A bot team raids an Outpost that still stands (its place is known); it pays
## for a survey only against a team that has none left.
func _bot_wants(on: int) -> bool:
	return rules.home_base(on) == null


func _bots_buy() -> void:
	for by in rules.teams:
		if not TeamBot._is_bot_team(arena, by):
			continue
		for on in rules.teams:
			if on == by or not _bot_wants(on) or not can_buy(by, on):
				continue
			if not no_cost() and (scrip(by) < scrip_part(by, on) or not _close_enough(by, on)):
				continue
			buy(by, on)
			break


## Scrip a bot team still needs for the survey it could buy now (0 = none to
## buy, or paid for): TeamBot sells cargo for it. It saves for the next one
## while its ships still look through the last areas, as people would: saving
## only after the ten minutes of looking put half an hour between the first
## survey and the exact one, whatever they cost (soak 24 Dec).
func bot_short(by: int) -> float:
	return maxf(0.0, bot_price(by) - scrip(by))


## What the survey costs that this team of bots wants now (0 = it wants none).
func bot_price(by: int) -> float:
	if no_cost():
		return 0.0
	for on in rules.teams:
		if on != by and _bot_wants(on) and str(open.get(key(by, on), "")) != "" and not charges.any(func(c): return c.by == by):
			return scrip_part(by, on)
	return 0.0


## How near a hunter must come before "nothing here" is true. In a glowing
## nebula ships see 600 m: ticking a place off from 1,500 m, five hunters flew
## to the exact spot and went home without a sight of the enemy (soak 23 Dec).
static func reach_for(sight: float) -> float:
	return clampf(sight * 0.5, 120.0, BOT_REACHED)


func _sight_at(sys: int, w: Vector3) -> float:
	if galaxy.phenomena == null:
		return Galaxy.SENSOR_RANGE
	return minf(Galaxy.SENSOR_RANGE * galaxy.phenomena.sensor_mult(w, sys), galaxy.phenomena.sight_limit(w, sys))


## A goal for MatchRules._bot_decide, or {}.
func bot_goal(s: Node) -> Dictionary:
	if evade.has(s.ship_id):
		var e: Dictionary = evade[s.ship_id]
		return {"goal": "evade", "dest": e.dest, "sys": int(e.sys)}
	var lead: Dictionary = leads.get(s.team, {})
	if lead.is_empty():
		return _wait_goal(s)
	if not _hunts(s):
		return {}
	var here: int = galaxy.ship_system(s)
	var best = null
	var best_k := INF
	# Hunters share the points: one another ship of the team flies to comes last.
	var taken := []
	for id in rules._bot_state:
		var o = arena.ships.get(id)
		if id != s.ship_id and o != null and o.alive and o.team == s.team and str(rules._bot_state[id].get("goal", "")) == "survey_hunt":
			taken.append(rules._bot_state[id].dest)
	for a in lead.areas:
		var hops: int = galaxy.route(here, int(a.sys)).size()
		var w: Vector3 = galaxy.to_world(int(a.sys), a.c)
		if int(a.sys) == here and s.global_position.distance_to(w) < reach_for(_sight_at(int(a.sys), w)):
			lead.areas.erase(a)   # looked: nothing in sight here (a fight would have taken over)
			return bot_goal(s)
		var k: float = hops * 1.0e7 + (s.global_position.distance_to(w) if int(a.sys) == here else 0.0)
		var at: Vector3 = galaxy.inside(int(a.sys), w)
		if taken.any(func(d): return at.distance_to(d) < 10.0):
			k += 1.0e6
		if k < best_k:
			best_k = k
			best = a
	if best == null:
		return {}
	return {"goal": "survey_hunt", "dest": galaxy.inside(int(best.sys), galaxy.to_world(int(best.sys), best.c)), "sys": int(best.sys)}


func _tell_team(t: int, title: String, text: String) -> void:
	var any := false
	for peer in arena.crew:
		if int(arena.crew[peer].team) == t:
			arena._tile_notice_to(peer, title, text)
			any = true
	if not any:
		print("[survey] to T%d: %s: %s" % [t, title, text])


# --- Sync and what each team sees ---------------------------------------------------

## Only what `team` may know: other teams' surveys never leave the host.
func snapshot(team: int) -> Dictionary:
	var rs := []
	for r in seen_by(team):
		var c: Dictionary = r.duplicate()
		c.erase("ids")
		if int(r.by) != team:
			c.erase("exact")
		rs.append(c)
	return {"charges": charges.filter(func(c): return int(c.by) == team or int(c.on) == team), "results": rs, "uses": uses, "spent": {team: int(spent.get(team, 0))}, "ready_at": ready_at, "open": open}


func apply(st: Dictionary) -> void:
	charges = st.get("charges", [])
	results = st.get("results", [])
	uses = st.get("uses", {})
	spent = st.get("spent", {})
	ready_at = st.get("ready_at", {})
	open = st.get("open", {})


## Results a team sees: its own surveys, and surveys of it.
func seen_by(team: int) -> Array:
	return results.filter(func(r): return int(r.by) == team or int(r.on) == team)


## Ship ids the team sees exactly through a stage-3 survey of its own.
func exact_for(team: int) -> Dictionary:
	var out := {}
	for r in results:
		if int(r.by) == team:
			for e in r.get("exact", []):
				out[int(e[0])] = true
	return out


## A third survey by `team` of `on` is up: it sees on's Core exactly.
func sees_core(team: int, on: int) -> bool:
	return results.any(func(r): return int(r.by) == team and int(r.on) == on and int(r.stage) >= 3)


## Status lines for the HUD: [[text, team colour index, how the big notice of
## the same news starts]]. Short on an open map: the map itself shows the
## place, and the narrow column beside it holds one row.
func lines_for(team: int, on_map := false) -> Array:
	var out := []
	for c in charges:
		var left := ceili(float(c.ends) - rules.clock)
		if int(c.on) == team:
			out.append(["%s IS SEARCHING FOR YOU · %s%d s" % [Clarity.TEAM_NAMES[int(c.by) % 4], "" if on_map else "result in ", left], int(c.by), "%s IS SEARCHING" % Clarity.TEAM_NAMES[int(c.by) % 4]])
		elif int(c.by) == team:
			out.append(["DEEP SURVEY of %s · %s%d s" % [Clarity.TEAM_NAMES[int(c.on) % 4], "" if on_map else "result in ", left], int(c.on), ""])
	for r in results:
		var left := ceili(float(r.until) - rules.clock)
		var km := 0
		for a in r.areas:
			km = maxi(km, roundi(float(a.r) / 1000.0))
		if int(r.on) == team:
			if int(r.stage) >= 3:
				out.append(["%s SEES WHERE YOU ARE · %d s left" % [Clarity.TEAM_NAMES[int(r.by) % 4], left], int(r.by), "%s SEES WHERE" % Clarity.TEAM_NAMES[int(r.by) % 4]])
			else:
				out.append(["%s KNOWS YOUR AREA · %s%d s left" % [Clarity.TEAM_NAMES[int(r.by) % 4], "" if on_map else "to %d km, " % km, left], int(r.by), "%s KNOWS YOUR" % Clarity.TEAM_NAMES[int(r.by) % 4]])
		elif int(r.by) == team:
			out.append(["%s is on your maps · %d s left%s" % [Clarity.TEAM_NAMES[int(r.on) % 4], left, "" if on_map else " · M: maps"], int(r.on), "%s FOUND" % Clarity.TEAM_NAMES[int(r.on) % 4]])
	return out
