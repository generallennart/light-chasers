class_name CoreWords
## What each side reads while a Core is stolen, held and broken (specs/match-end.md,
## vision 25 Dec): the thief, their teammates and the robbed team read an order of
## their own, everybody else the plain news.

const SAVE_FROM := 60.0    # s on the clock at which the robbed team gets the plate
const LAST := 30.0         # the same for the team that holds the Core

## The Core whose seconds the big plate shows at this moment: its line under the
## globe leaves the number out, so it never stands twice.
static var shown := -1
static var shown_frame := -10


static func on_plate(t: int) -> bool:
	return t == shown and Engine.get_process_frames() - shown_frame <= 2


## [title, note] for this reader. `seen`: one of theirs sees the thief's ship.
static func stolen(arena: Node, t: int, thief: Node, peer: int, seen: bool) -> Array:
	var me: Dictionary = arena.crew.get(peer, {})
	var team := int(me.get("team", -1))
	var core: String = Clarity.TEAM_NAMES[t % 4]
	var by: String = Clarity.TEAM_NAMES[thief.team % 4]
	if arena.team_out(team):   # a watcher: what happened, no order
		if thief.team == arena.eyes(peer):
			return ["%s HAS THE %s CORE" % [who_flies(arena, thief).to_upper(), core], "it shows on every map"]
		return ["%s STOLE THE %s CORE" % [by, core], "it shows on every map"]
	if team == thief.team:
		if thief.ship_id in [int(me.get("ship", 0)), int(me.get("walk", 0))]:
			return ["YOU HAVE THE %s CORE" % core, "bring it to your Outpost"]
		return ["%s HAS THE %s CORE" % [who_flies(arena, thief).to_upper(), core], "keep that ship alive until your Outpost"]
	if team == t:   # who has it aboard is theirs to find out: only what one of us sees
		return ["%s STOLE YOUR CORE" % by, "stop the %s" % thief.mark_name().trim_prefix("The ") if seen else "stop the thief"]
	return ["CORE STOLEN", "%s took the %s CORE. It shows on every map." % [by, core]]


## Its owners picked their loose Core up: as this team reads it (-1: a watcher).
## `retook`: it had lain in an enemy's vault.
static func back(t: int, team: int, retook: bool) -> String:
	if team == t:
		return "Your team has its Core back. It is off enemy maps."
	return ("%s retook their Core." if retook else "%s has its Core back.") % Clarity.TEAM_NAMES[t % 4] + (" It is off your maps." if team >= 0 else "")


## The person at the helm, else any person aboard, else the ship.
static func who_flies(arena: Node, s: Node) -> String:
	var aboard := ""
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if not BotBoard.person(c) or c.get("dead", 0.0) > 0.0 or not s.ship_id in [int(c.get("ship", 0)), int(c.get("walk", 0))] or int(c.team) != s.team or str(Net.names.get(p, "")) == "":
			continue
		if int(c.get("ship", 0)) == s.ship_id and str(c.get("seat", "")) == "helm":
			return str(Net.names[p])
		aboard = str(Net.names[p])
	return aboard if aboard != "" else s.mark_name()


## Why a team is out once its Core broke; it stands on the end page too.
static func broke(holder: int) -> String:
	return "CORE broke" if holder < 0 else "CORE broke in %s's vault" % Clarity.TEAM_NAMES[holder % 4]


## The cause as this team reads it, a whole sentence.
static func cause(t: int, why: String, team: int) -> String:
	var said := why
	if team >= 0:
		said = said.replace("in %s's vault" % Clarity.TEAM_NAMES[team % 4], "in your vault")
	if why.begins_with("CORE broke"):
		return ("YOUR " if t == team else "%s " % Clarity.TEAM_NAMES[t % 4]) + said
	return ("Your team has " if t == team else "%s has " % Clarity.TEAM_NAMES[t % 4]) + said


## A team that is out while others play on: its line under the globe.
static func out_line(teams: int, out: Dictionary) -> String:
	var left := range(teams).filter(func(t): return not out.has(t)).map(func(t): return Clarity.TEAM_NAMES[t % 4])
	return "YOUR TEAM IS OUT: you watch from here, %s will win" % " or ".join(left)


## The Core whose last seconds this team must know: {"t", "text", "left", "of"}, or
## empty. Your own goes before one you hold. A watcher (`by_name`) reads whose it is.
static func last_seconds(cores: Dictionary, out: Dictionary, team: int, by_name := false) -> Dictionary:
	var best := {}
	for t in cores:
		var c: Dictionary = cores[t]
		var of := SAVE_FROM if int(t) == team else LAST
		var left := float(c.get("countdown", INF))
		if int(c.get("holder", -1)) < 0 or not str(c.state) in ["captured", "dropped", "carried", "on_foot"] or out.has(int(t)) or left > of or left <= 0.0 \
				or int(t) != team and int(c.holder) != team:
			continue
		if best.is_empty() or int(t) == team or int(best.t) != team and left < float(best.left):
			best = {"t": int(t), "left": left, "of": of,
				"text": (("YOUR CORE BREAKS IN %d" if not by_name else "%s CORE BREAKS IN %%d" % Clarity.TEAM_NAMES[team % 4]) if int(t) == team else "%s IS OUT IN %%d" % Clarity.TEAM_NAMES[int(t) % 4]) % ceili(left)}
	return best
