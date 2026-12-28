class_name AsDesigned
## Tips one of our ships had from the start (vision, 25 Dec): its card owns up
## to them, so they are a choice. Unchanged it shows none; once changed they
## stand in one plain line, "As designed: slow, no reverse", and only what the
## change made new is a tip. "from" in a design = the ship of ours it began as.

const WORDS := {"thrust_back": "no reverse", "thrust_side": "no sidestep", "slow": "slow", "no_medbay": "no medbay",
	"no_pilot_gun": "no gun for the pilot", "exposed": "a bare power core", "open_line": "no armour before the cockpit",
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
