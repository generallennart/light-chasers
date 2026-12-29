class_name CrewLine
extends RefCounted
## One line for everybody aboard, seated or on foot: what this ship is doing and
## where it goes (vision 24 Dec, specs/crew-line-plan.md; a whole match as crew
## said neither). It stands on the ship bar over the ship's name, in a match with
## bases only. One state at a time, the first that is true:
##   jump, fight, dock, ready, docked, mine, goal (only while a bot flies), here.
## Under a person it says only what is certain, never what they may intend.
## The host looks twice a second and tells the people aboard their own side's
## ship; the words are made on each screen.

const HUD := preload("res://scripts/economy/econ_hud.gd")
const LOOK := 0.5          # s between two looks
const YOURS := "YOUR SHIP"   # the picture from outside, on foot
const DRY_AFTER := 2.0
const READY := 6.0         # s "ready" stands once the dock is done
const STOPPED := 5.0       # s "JUMP STOPPED" stands
const HIT := 5.0           # s a hit counts as being shot at
const WORKED := 1.5        # s the dock's work counts as running
const BOT_FIGHT := 1500.0  # m: farther off a bot is only on its way to it

## What a bot is about, on the way (after "TO TIRCOR · ") and once there.
const GOALS := {"raid": "raiding", "strike": "raiding", "gather": "meeting the raid", "strike_gather": "meeting the raid", "guard": "guarding home",
	"help": "helping a friend", "scout": "scouting", "look": "scouting", "patrol": "patrolling", "hunt": "hunting", "survey_hunt": "hunting",
	"carry": "bringing the Core home", "fetch": "after the Core", "evade": "getting away", "ore": "looking for ore", "unload": "bringing the ore home"}


# --- Host -----------------------------------------------------------------------------------

static func step(arena: Node, delta: float) -> void:
	if arena.economy == null:
		return
	var t: float = float(arena.get_meta("crew_line_t", 0.0)) - delta
	arena.set_meta("crew_line_t", t if t > 0.0 else LOOK)
	if t > 0.0:
		return
	var told: Dictionary = arena.get_meta("crew_line_told", {})
	arena.set_meta("crew_line_told", told)
	var now := {}
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		var id: int = int(c.get("ship", 0)) if int(c.get("ship", 0)) != 0 else int(c.get("walk", 0))
		var s = arena.ships.get(id)
		if not BotBoard.person(c) or s == null or not s.alive or s.team != c.team or s.design.get("base", false):
			told.erase(p)
			continue
		if not now.has(id):
			now[id] = [id, state(arena, s)]
		if told.get(p, []) == now[id]:
			continue
		told[p] = now[id]
		if p == arena.multiplayer.get_unique_id():
			arena.crew_line = now[id]
		elif arena.multiplayer.get_peers().has(p):
			arena._crew_line_news.rpc_id(p, now[id])


## [kind, ...] as it is now.
static func state(arena: Node, s: Node) -> Array:
	var g = arena.get("galaxy")
	var bot := bot_flies(arena, s)
	if s.jump_charge > 0.0:
		var need: float = s.get_meta("jump_need", Defs.JUMP_CHARGE)
		if s.last_hit > Defs.game_time() - 5.0:
			need = maxf(need, Defs.JUMP_CHARGE_UNDER_FIRE)
		var to: int = s.jump_target
		if g != null and (to < 0 or not to in g.system(g.ship_system(s)).links):
			to = g.nearest_jump(s.global_position, g.ship_system(s))[0]
		return ["jump", to, ceili((1.0 - s.jump_charge) * need)]
	var stop: Array = s.get_meta("jump_stopped", [])
	if not stop.is_empty() and Defs.game_time() - float(stop[0]) < STOPPED:
		return ["jump_off", "TRACTOR" if "tractor" in stop[1] else "HOOK" if "hook" in stop[1] else "DOCKING SPIKE" if "spike" in stop[1] else "DRIVE HIT"]
	# In the dock's reach a fight keeps its line: the ship is served, so staying has a
	# use, and once it leaves the line goes (vision, 29 Dec, specs/docked-under-fire-plan.md).
	if arena.economy != null and arena.economy.docked_base(s) != null and not boarded(arena, s) and ShipSystems.in_fight(s, arena):
		var runs := served(arena.economy, s)
		return ["dock_fight", "mending" if runs[0] else "arming" if runs[2] else ""]
	var on := foe(arena, s)
	if on != null and ShipSystems.fight_foe(s, on):   # a free ship or a trader aimed at is no fight (vision, 29 Dec)
		return ["fight", on.ship_id]
	if s.last_hit > Defs.game_time() - HIT or boarded(arena, s):
		return ["fight", 0]
	var econ: Node = arena.economy
	if econ.docked_base(s) != null:
		var did: Dictionary = s.get_meta("dock_did", {})
		var runs := served(econ, s)
		var share := mending(health(s))
		var short: String = str(did.get("short", "")) if econ.time - float(did.get("short_t", -100.0)) < WORKED else ""
		var full: bool = runs[1] == 0 and econ.time - float(did.get("full_t", -100.0)) < WORKED
		var yard := RefitYard.in_yard(s)   # also while no part goes in this second: it read "ready"
		if yard or runs.max() > 0 or short != "" or full:
			return ["dock", YARD if yard else share if runs[0] else -1, runs[1], runs[2], short, full]
		# The dock fills it in the first moments: told only when it stays empty (controls' flight, 30 Dec).
		if g != null and not econ.has_fuel(s):   # else the crew learns it at the gate, a minute a jump (hour for two, 29 Dec)
			return ["dry"] if econ.time - float(did.get("came", -100.0)) > DRY_AFTER else ["docked"]
		if econ.time - float(did.get("last", -100.0)) < READY or econ.time - float(did.get("came", -100.0)) < READY:
			return ["ready"]
		return ["docked"]   # as long as the dock holds it: home pay runs, the yard is open (it read "IN CORNIMOR")
	var shop: int = econ.merchants.docked(s) if econ.get("merchants") else -1
	if shop >= 0:
		return ["shop", shop]
	if econ.hold_full(s) and not bot:   # before the laser's last beam: the two never stand together (vision, 29 Dec)
		return ["full"]
	for b in econ.beams:
		if b[0] == s.ship_id:
			s.set_meta("mined_t", econ.time)
			break
	if econ.time - float(s.get_meta("mined_t", -100.0)) < 3.0:   # between two rocks it is still mining
		return ["hold"]
	if not bot and ore_aboard(econ, s):
		return ["hold"]
	var here: int = g.ship_system(s) if g != null else -1
	if bot:
		var goal := ""
		var to := here
		if FarmBot.wants(s, econ) and s.has_meta("farm_state"):
			goal = "unload" if s.get_meta("farm_state") == "home" else "ore"
		elif arena.match_rules != null:
			var st: Dictionary = arena.match_rules.bot_goal_of(s)
			goal = str(st.get("goal", ""))
			to = int(st.get("sys", here))
		if GOALS.has(goal):
			return ["goal", goal, to if to != here else -1, here]
	return ["here", here]


const TRADE := " · [Y] trade"   # said at an Exchange, and nowhere else
const YARD := -2   # in place of the share: a change at the dock, nothing was broken

## The hold is not emptied, and what to do about it.
const FULL := "store full, load stays: spend some"


## Nothing more goes in. It said so, and nobody learned that the dock empties it (critic, 29 Dec).
## The order is the pilot's, who can fly home; everybody else aboard reads the fact.
const HOLD_FULL := "HOLD FULL: fly home, it unloads by itself"
const HOLD_FULL_CREW := "HOLD FULL · it unloads at home"
const HOLD_FULL_NEXT := "Unload at your Outpost, or sell at an Exchange"   # for who points at the line


static func at_helm(arena: Node, s: Node) -> bool:
	var me: Dictionary = arena.crew.get(arena.multiplayer.get_unique_id(), {})
	return int(me.get("ship", 0)) == s.ship_id and str(me.get("seat", "")) == "helm" and int(me.get("walk", 0)) == 0


static func ore_aboard(econ: Node, s: Node) -> bool:
	var st: Dictionary = econ.store().store(s.ship_id)
	return st.keys().any(func(k: String) -> bool: return Items.is_ore(k) and float(st[k]) >= 1.0)


## "140 of 160": the ore aboard, of all that fits where no other goods lie. "" = no such room.
static func ore_count(squares: Array) -> String:
	var have := 0.0
	var fits := 0.0
	var others := {}   # storages where other goods lie: their empty squares take no ore ("240 of 280" stood over a full hold, 30 Dec)
	for q: Dictionary in squares:
		if q.kind != "" and not Items.is_ore(q.kind):
			others[q.get("zone", -1)] = true
	for q: Dictionary in squares:
		if (q.kind == "" and not others.has(q.get("zone", -2))) or Items.is_ore(q.kind):
			have += q.n
			fits += Items.per_square("ferrite_ore")
	return "" if fits <= 0.0 else "%d of %d" % [floori(have), roundi(fits)]


## What the dock did for s a moment ago: [mends, unloads, arms], 0 or 1.
static func served(econ: Node, s: Node) -> Array:
	var did: Dictionary = s.get_meta("dock_did", {})
	var runs := []
	for k in ["mend", "unload", "arm"]:
		runs.append(int(econ.time - float(did.get(k, -100.0)) < WORKED))
	if mending(health(s)) < 0:
		runs[0] = 0   # whole: ready, not "repairing"
	return runs


static func bot_flies(arena: Node, s: Node) -> bool:
	return not arena.seat_taken(s.ship_id, "helm") and "helm" in arena.drone_seats(s) and not s.bot_out.has("helm")


## Whom ship s is locked on, null = nobody. A bot far off is only on its way.
## Every peer.
static func foe(arena: Node, s: Node) -> Node:
	var on = arena.ships.get(s.target_id)
	if on == null or not on.alive or on.team == s.team or not arena.same_space(s, on) or Cloak.hides(on, s.team) \
			or bot_flies(arena, s) and on.global_position.distance_to(s.global_position) > BOT_FIGHT:
		return null
	return on


## An enemy lives aboard: no calm words, also when nobody shoots at the ship.
static func boarded(arena: Node, s: Node) -> bool:
	return arena.crew.values().any(func(c): return c.team != s.team and int(c.get("walk", 0)) == s.ship_id and float(c.get("dead", 0.0)) <= 0.0)


## The title of the picture from outside, on foot: [words before the metres,
## metres or ""]. It shows YOUR ship, so that comes first (vision, 24 Dec:
## "TARGET Ranger" stood over the own ship).
static func outside_title(arena: Node, s: Node) -> Array:
	var on := foe(arena, s)
	var yours: String = "YOUR " + s.mark_name().to_upper() if s.design.get("base", false) else YOURS   # an Outpost is no ship
	if on != null:
		return ["%s · target %s" % [yours, called(on)], ", " + Clarity.metres(gap(s, on))]
	return [yours + " · FIGHT" if s.battle_left > Defs.REBUILD_CALM_SECS - HIT or boarded(arena, s) else yours, ""]


static func called(on: Node) -> String:
	return on.display_name() if FieldPost.is_post(on) else on.mark_name()


## Metres to it, for all lines of one screen the same: read four times a second
## (vision, 25 Dec: 242 m in the line, 241 m in the picture beside it).
static func gap(s: Node, on: Node) -> float:
	var now := Time.get_ticks_msec()
	if _gap[0] != s.ship_id or _gap[1] != on.ship_id or now - _gap[2] >= GAP_MS or now < _gap[2]:
		_gap = [s.ship_id, on.ship_id, now, s.global_position.distance_to(on.global_position)]
	return _gap[3]

const GAP_MS := 250
static var _gap := [0, 0, 0, 0.0]


## Seconds until the jump, -1 = none charges: one number for every place.
static func jump_secs(arena: Node, s: Node) -> int:
	var news: Array = arena.crew_line
	return int(news[1][2]) if not news.is_empty() and news[0] == s.ship_id and news[1][0] == "jump" else -1


## Per cent for "repairing", in steps of five; -1 = whole. Never "repairing 100 %".
static func mending(whole: float) -> int:
	return -1 if whole >= 0.9999 else mini(95, snappedi(roundi(100.0 * whole), 5))


## The ship's health with what it lost, 0..1.
static func health(s: Node) -> float:
	var have := 0.0
	var top := 0.0
	for i in s.types.size():
		have += maxf(s.hp[i], 0.0)
		top += s.max_hp[i]
	return have / maxf(top, 1.0)


# --- Every screen ---------------------------------------------------------------------------

## [words, does something hold us up (amber)] for ship s, ["", false] = nothing known.
static func words(arena: Node, s: Node) -> Array:
	var news: Array = arena.crew_line
	if news.is_empty() or news[0] != s.ship_id:
		return ["", false]
	var l: Array = news[1]
	match str(l[0]):
		"jump":
			return ["JUMP TO %s IN %d s" % [_system(arena, l[1]), l[2]] if int(l[1]) >= 0 else "JUMP IN %d s" % l[2], false]
		"jump_off":
			return ["JUMP STOPPED: " + str(l[1]), true]
		"fight":
			return ["", false]   # who sits there sees it, the picture from outside says it on foot (clarity)
		"dock_fight":
			return ["FIGHT AT THE DOCK" + ("" if l[1] == "" else " · " + str(l[1])), true]
		"dock":
			var bits := ["DOCKED"]
			if int(l[1]) >= 0:
				bits.append("repairing %d %%" % l[1])
			elif int(l[1]) == YARD:
				bits.append("the yard builds")
			if l[2]:
				bits.append("unloading")
			if l[3]:
				bits.append("arming")
			if l[4] != "":
				bits.append("repair waits for " + Items.label(l[4]))
			if l[5]:
				bits.append(FULL)
			return [" · ".join(bits), l[4] != "" or l[5]]
		"shop":
			var at: Array = arena.economy.view.snap.get("merchants", {}).get("stations", [])
			# You trade by being near: nothing holds the ship there and nothing mends it, so
			# it is not docked (critic, 29 Dec: said of a ship in open space).
			# What being there is for, with its key while that opens trade (a team that is out watches).
			var opens := "" if arena.team_out(s.team) else TRADE
			return [("AT " + str(at[int(l[1])][0]).to_upper() if int(l[1]) < at.size() else "AT AN EXCHANGE") + opens, false]
		"dry":
			return ["DOCKED · JUMP TANK EMPTY", true]
		"ready":
			return ["DOCKED · ready", false]
		"docked":
			return ["DOCKED", false]
		"hold":
			# The count, not the free rooms: "no room free" stood over a hold with 20 to
			# go, and read as full while the laser cut on (critic, 29 Dec).
			var room := ore_count(Storage.current.squares(s, Storage.current.view(s.ship_id))) if Storage.current != null else ""
			return ["HOLD" if room == "" else "HOLD · " + room, false]
		"full":
			return [HOLD_FULL, true] if at_helm(arena, s) else [HOLD_FULL_CREW, false]
		"goal":
			var what: String = GOALS.get(l[1], "")
			return ["TO %s · %s" % [_system(arena, l[2]), what] if int(l[2]) >= 0 else what.to_upper(), false]
		"here":
			return ["IN " + _system(arena, l[1]) + SeenWords.rests(s) if int(l[1]) >= 0 else "", false]
	return ["", false]


## Where the ship is, for a pilot whose own row says the rest.
static func place(arena: Node, s: Node) -> String:
	return "IN " + _system(arena, arena.galaxy.ship_system(s)) if arena.get("galaxy") != null else ""


static func _system(arena: Node, sys: int) -> String:
	return str(arena.galaxy.system(sys).name).to_upper() if arena.get("galaxy") != null else ""
