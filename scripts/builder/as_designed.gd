class_name AsDesigned
## Tips one of our ships had from the start (vision, 25 Dec): its card owns up
## to them, so they are a choice. Unchanged it shows none; once changed they
## stand in one plain line, "As designed: slow, no reverse", and only what the
## change made new is a tip. "from" in a design = the ship of ours it began as.

const WORDS := {"thrust_back": "no reverse", "thrust_side": "no sidestep", "slow": "slow", "no_medbay": "no medbay",
	"no_pilot_gun": "no gun for the pilot",  "pilot_scatter": "pilot guns that scatter far out", "exposed": "a bare power core", "open_line": "no armour before the cockpit",
	"ram_reach": "a ram breaks through the bow", "base": "it can't move"}

static var _had := {}   # ship -> [[kind, parts named], ...]


static func origin(d: Dictionary) -> String:
	if DesignLib.is_preset(str(d.get("name", ""))):
		return d.name
	var from := str(d.get("from", ""))
	return from if DesignLib.is_preset(from) else ""


## Which parts a tip names: a second bare part is a new tip, not the old one.
static func _names(it: Dictionary) -> Array:
	match it.kind:
		"ram_reach":
			return Array(str(it.text).get_slice(":", 0).to_lower().replace(" and ", ", ").split(", "))
		"exposed":
			return [str(it.text).get_slice(" is ", 0)]
	return []


static func _of(ship: String) -> Array:
	if not _had.has(ship):
		_had[ship] = DesignLib.check(DesignLib.normalize(Designs.ALL[ship])).issues.filter(func(it): return it.sev != DesignLib.STOP) \
				.map(func(it): return [it.kind, _names(it)])
	return _had[ship]


## [the issues that are left, those the ship began with].
static func split(issues: Array, ship: String) -> Array:
	if ship == "":
		return [issues, []]
	var fresh := []
	var old := []
	for it in issues:
		var mine: bool = it.sev != DesignLib.STOP and _of(ship).any(func(h): return h[0] == it.kind and _names(it).all(func(n): return n in h[1]))
		(old if mine else fresh).append(it)
	return [fresh, old]


static func line(old: Array) -> String:
	var said := []
	for it in old:
		var w: String = WORDS.get(it.kind, str(it.tag).to_lower())
		if not w in said:
			said.append(w)
	return "As designed: " + ", ".join(said) if not said.is_empty() else ""


## The Weakness of a ship's card, one sentence, without what holds for all.
static func weakness(note: String) -> String:
	if not "Weakness:" in note:
		return ""
	return "Weakness: " + note.get_slice("Weakness:", 1).get_slice(". Flown alone", 0).strip_edges().trim_suffix(".") + "."


static var _told := {}   # name and cells -> note_of

## What a card says of a ship. Ours: its own note. A changed copy of ours no longer:
## "one gun" stood on a Wayfarer with three (28 Dec). It says what it was made from
## and which of that ship's shortcomings it still has.
static func note_of(d: Dictionary) -> String:
	var note := str(d.get("note", "")).strip_edges()
	var name := str(d.get("name", ""))
	if DesignLib.is_preset(name) or (note != "" and not "Weakness:" in note):   # a teammate's comes without a note
		return note
	var key := [name, d.get("from", ""), d.get("cells", []).hash()]
	if not _told.has(key):
		var from := origin(d)
		var parts := func(q: Dictionary) -> Array:
			var out: Array = q.cells.map(func(c): return str(c))
			out.sort()
			return out
		if from == "":
			_told[key] = by_parts(d)
		elif parts.call(DesignLib.normalize(d)) == parts.call(DesignLib.get_design(from)):
			_told[key] = str(DesignLib.get_design(from).get("note", ""))
		else:
			var had := line(split(DesignLib.check(d).issues, from)[1])
			_told[key] = "Made from the %s.%s" % [from, " %s." % had if had != "" else ""]
	return _told[key]


const SMALL := ["Gleaner", "Shell", "Wayfarer", "Sparrow", "Pathfinder"]   # what a small hunter meets
static var _pace := {}


## Metres a second a ship keeps up: a short burst is no chase.
static func pace(st: Dictionary) -> float:
	return st.top_speed if st.boost_burst > 0.0 else maxf(st.top_speed, st.boost_speed)


## Does it get the better of most of these ships of ours, flat out? "Chase small ships"
## stood on a first ship that not one of them would wait for (vision, 29 Dec).
static func faster(st: Dictionary, than: Array) -> bool:
	var n := 0
	for s: String in than:
		if not _pace.has(s):
			_pace[s] = pace(DesignLib.stats(DesignLib.flying(DesignLib.get_design(s))))
		n += 1 if pace(st) > _pace[s] else 0
	return n * 2 > than.size()


## The card of a ship somebody built from nothing: what its parts are good for and
## what it lacks, in the words our own ships' cards use (vision, 29 Dec: a first
## ship is worth taking into a match). "" until it can fly.
static func by_parts(d: Dictionary) -> String:
	var cells: Array = d.get("cells", []).filter(func(c): return not DesignLib.is_ghost(c))
	var fams := cells.map(func(c): return Defs.family(c[0]))
	if not "thruster" in fams or not "reactor" in fams or not fams.any(func(f): return f in Defs.BRAINS):
		return ""
	var st := DesignLib.stats({"cells": cells})
	var gun := GunSum.of(cells)
	var small: bool = str(st["class"]).to_lower() in ["pod", "shuttle"]
	var crewed: int = st.crew.guns.size() + st.crew.room
	var job := "look around and carry people, never fight"
	if "mining" in fams:
		job = "mine ore and bring it home" + (", and shoot back on the way" if gun.dps > 0.0 else ", never fight")
	elif ("pod" in fams or "dock_spike" in fams) and crewed == 0:
		job = "bring people aboard an enemy"
	elif gun.dps > 0.0 and small and st.boost_burst > 0.0 and st.boost_speed > 30.0:
		job = "boost in, shoot, and get away"
	elif gun.dps > 0.0 and small:
		job = "chase small ships and miners" if faster(st, SMALL) else \
				"keep a miner company, and finish ships that are already hurt" if faster(st, ["Ranger", "Prospector"]) else "wait beside a miner or a base and shoot what comes near"
	elif gun.dps > 0.0 and crewed > 0:
		job = ("fly round an enemy while your gunner%s shoot%s" if faster(st, ["Vanguard", "Redoubt", "Citadel"]) else "hold a place while your gunner%s shoot%s") % (["", "s"] if crewed == 1 else ["s", ""])
	elif gun.dps > 0.0:
		job = "keep the nose on one enemy and shoot"
	elif not gun.plus.is_empty():
		job = "help the ships that carry the guns"
	var lacks := []
	if st.shield <= 0.0:
		lacks.append("no shield")
	if gun.dps > 0.0 and gun.shield < gun.dps * 0.7:
		lacks.append("its guns do little to shields")
	if st.top_speed < Defs.SLOW_TIP_SPEED:
		lacks.append("slow")
	if st.back_speed <= 0.0:
		lacks.append("it can't fly backwards")
	return "Job: %s.%s" % [job, " Weakness: %s." % ", ".join(lacks.slice(0, 3)) if not lacks.is_empty() else ""]
