class_name GunSum
extends RefCounted
## How hard a ship's guns hit, how far, and how long one load lasts: the one
## source of the builder's Guns bar, the card at the mouse and a gun's own card
## (vision 2026-12-24). Only plain guns have a number; the rest is named.

## What a part that is no plain gun is called behind "plus".
const ALSO := {"halberd": "Halberd", "emitter": "beam array", "prism": "beam array", "aperture": "beam array", "tractor": "tractor beam", "ion": "ion", "emp": "EMP", "stunner": "EMP",
	"firebomb": "bombs", "breachbomb": "bombs", "strange_launcher": "warhead",
	"probe": "probes", "probe2": "probes", "hook": "hook", "mines": "mines", "charge": "charges", "ram": "ram",
	"saw": "saw", "grinder": "grinder", "drones_fight": "drones"}


## Shots of one volley.
static func shots(w: Dictionary) -> int:
	return int(w.get("burst", 1)) * int(w.get("barrels", 1))


## True for a gun whose damage a second says what it does.
static func plain(t: String) -> bool:
	var w: Dictionary = Defs.WEAPONS.get(Defs.MODULES.get(t, {}).get("weapon", ""), {})
	return not w.is_empty() and not w.has("kind") and str(w.get("effect", "")) == "" and float(w.damage) > 0.0


## Damage a second of one gun that fires whenever it is charged.
static func dps(t: String) -> float:
	if not plain(t):
		return 0.0
	var w: Dictionary = Defs.WEAPONS[Defs.MODULES[t].weapon]
	return float(w.damage) * shots(w) / maxf(float(w.charge), 0.1)


## {dps, shield, near, far, short, long, plus}: damage a second on hull and on
## shields, metres, seconds one load lasts, words for what has no number.
static func of(cells: Array) -> Dictionary:
	var out := {"dps": 0.0, "shield": 0.0, "near": 0.0, "far": 0.0, "short": 0.0, "long": 0.0, "plus": []}
	var pilots := []   # charge times of the guns that share the cockpit's battery
	var cockpit := 0.0
	for c in cells:
		if DesignLib.is_ghost(c):
			continue
		var t := str(c[0])
		if int(Defs.MODULES[t].get("cp_supply", 0)) > 0:
			cockpit = maxf(cockpit, float(Defs.MODULES[t].get("battery", 0.0)))
		if not plain(t):
			if ALSO.has(t) and not ALSO[t] in out.plus:
				out.plus.append(ALSO[t])
			continue
		var w: Dictionary = Defs.WEAPONS[Defs.MODULES[t].weapon]
		out.dps += dps(t)
		out.shield += dps(t) * float(w.get("dmg_vs_shield", 1.0))
		out.near = float(w.range) if out.far == 0.0 else minf(out.near, float(w.range))
		out.far = maxf(out.far, float(w.range))
		if c[4] == "helm" and Supply.kind(t) == "energy":
			pilots.append(float(w.charge))
		else:
			_load(out, Supply.capacity(t) * float(w.charge))
	if not pilots.is_empty():
		# Every volley of one of n pilot guns costs an n-th of a segment (Supply.cost).
		var drain := 0.0
		for s in pilots:
			drain += Supply.PILOT_VOLLEY_COST / pilots.size() / s
		_load(out, cockpit / drain)
	return out


static func _load(out: Dictionary, secs: float) -> void:
	if secs <= 0.0:
		return
	out.short = secs if out.long == 0.0 else minf(out.short, secs)
	out.long = maxf(out.long, secs)


## "480", or "480 to 900" when the guns differ.
static func span(a: float, b: float) -> String:
	return Items.num(roundi(b)) if roundi(a) == roundi(b) else "%s to %s" % [Items.num(roundi(a)), Items.num(roundi(b))]


## The bar's own words.
static func head(g: Dictionary) -> String:
	if g.dps <= 0.0:
		return ", ".join(PackedStringArray(g.plus)) if not g.plus.is_empty() else "none"
	return "%s damage/s, on shields %s" % [Items.num(roundi(g.dps)), Items.num(roundi(g.shield))]


## The small line under it.
static func more(g: Dictionary) -> String:
	var say := []
	if g.dps > 0.0:
		say.append("reach %s\u00a0m" % span(g.near, g.far))
		if g.long > 0.0:
			say.append("one load lasts %s\u00a0s" % span(g.short, g.long))
	if g.dps > 0.0 and not g.plus.is_empty():
		say.append("plus " + ", ".join(PackedStringArray(g.plus)))
	return ", ".join(PackedStringArray(say))


## What a change does, for the card at the mouse: [guns line or "", other line
## or ""]. a, b = {guns: of(), st: DesignLib.stats()} before and after. Only
## what really moves is said, losses first; reach and load always go with guns.
static func change(a: Dictionary, b: Dictionary) -> Array:
	var guns := ""
	var rest := []
	var ga: Dictionary = a.guns
	var gb: Dictionary = b.guns
	if roundi(ga.dps) != roundi(gb.dps) or roundi(ga.shield) != roundi(gb.shield):
		guns = "Guns %s damage/s, on shields %s" % [_to(ga.dps, gb.dps), _to(ga.shield, gb.shield)]
	if ga.dps > 0.0 and gb.dps > 0.0:
		for k in [["reach", "near", "far", "m", "shortest reach", "longest reach"], ["one load lasts", "short", "long", "s", "first gun empty after", "last gun empty after"]]:
			var lo: bool = roundi(ga[k[1]]) != roundi(gb[k[1]])
			var hi: bool = roundi(ga[k[2]]) != roundi(gb[k[2]])
			var one: bool = roundi(ga[k[1]]) == roundi(ga[k[2]]) and roundi(gb[k[1]]) == roundi(gb[k[2]])
			if one and lo:
				rest.append("%s %s\u00a0%s" % [k[0], _to(ga[k[1]], gb[k[1]]), k[3]])
			elif lo:   # guns that differ: the end that moved, the nearer one first
				rest.append("%s %s\u00a0%s" % [k[4], _to(ga[k[1]], gb[k[1]]), k[3]])
			elif hi:
				rest.append("%s %s\u00a0%s" % [k[5], _to(ga[k[2]], gb[k[2]]), k[3]])
	elif gb.dps > 0.0:
		rest.append("reach %s\u00a0m" % span(gb.near, gb.far))
		rest.append("one load lasts %s\u00a0s" % span(gb.short, gb.long))
	var other := []
	for k in [["speed", "top_speed", "m/s", 1.0], ["turn", "turn_deg", "deg/s", 1.0], ["shields", "shield", "HP", 1.0], ["hull", "hp", "HP", 1.0], ["power", "power_used", "per min", -1.0]]:
		var was := float(a.st[k[1]])
		var now := float(b.st[k[1]])
		# Under 3 % is noise: every cell weighs a little.
		if roundi(was) == roundi(now) or absf(now - was) < 0.03 * maxf(was, now):
			continue
		other.append([k[3] * (now - was) / maxf(was, now), "%s %s\u00a0%s" % [k[0], _to(was, now), k[2]]])
	other.sort_custom(func(x, y): return x[0] < y[0])
	for o in other:
		if rest.size() < (2 if guns != "" else 3):   # one line, also in the docked card
			rest.append(o[1])
	if a.st.crew.n != b.st.crew.n and a.st.crew.n > 0 and b.st.crew.n > 0:
		rest.push_front("crew needed %d → %d" % [a.st.crew.n, b.st.crew.n])
	var line := ", ".join(PackedStringArray(rest))
	return [guns, line[0].to_upper() + line.substr(1) if line != "" else ""]


static func _to(a: float, b: float) -> String:
	return Items.num(roundi(b)) if roundi(a) == roundi(b) else "%s → %s" % [Items.num(roundi(a)), Items.num(roundi(b))]
