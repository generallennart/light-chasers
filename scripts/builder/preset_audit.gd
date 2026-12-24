class_name PresetAudit
extends RefCounted
## Every ship we ship, read the way the builder reads a player's own design.
## `--builder --preset-audit` prints one block per ship.


## What the builder says about one of our ships, and what its words owe.
static func read(n: String) -> Dictionary:
	var d := DesignLib.get_design(n)
	var ck := DesignLib.check(d)
	var note := str(d.get("note", ""))
	var stops := []
	var tips := []
	for it in ck.issues:
		(stops if it.sev == DesignLib.STOP else tips).append(it.tag)
	var solid: Array = d.cells.filter(func(c): return not DesignLib.is_ghost(c))
	var rooms: int = DesignLib.storage_zones(solid).filter(func(g): return DesignLib.zone_ok(solid, g)).size()
	return {"name": n, "category": str(d.get("category", "")), "stops": stops, "tips": tips, "storage": rooms,
		"hatches": solid.filter(func(c): return c[0] == "hatch").size(), "respawn": DesignLib.respawn_kind(d),
		"weakness": "Weakness:" in note, "note": note, "stats": DesignLib.stats(d), "issues": ck.issues}


## Advice that one of our ships may carry when it is the ship's point: the
## words its description then owes (vision 23 Dec: no red fault on a ship we
## ship; a tip only if the text says so).
const OWES := {"thrust_back": ["brake"], "thrust_side": ["sidestep"], "no_medbay": ["CLONE COCKPIT"], "exposed": ["bare"],
	"no_pilot_gun": ["gunner"], "blast_beside": ["its own cockpit"], "base": ["base"], "slow": ["slow"]}
## "ram_reach" owes nothing: a small ship has no third room to hide behind.


## The class goes by power and Command Points: Prism and Bomber count as
## shuttles, but carry a corvette's hull. Under this much hull it dies fast.
const SHUTTLE_HULL := 7000.0


## Everything wrong with our own ships, in plain lines ([] = all fine).
static func faults() -> Array:
	var out := []
	for n: String in Designs.ORDER:
		var r := read(n)
		if not r.weakness:
			out.append("%s: its description names no weakness" % n)
		if r.stats.get("class", "") == "Shuttle" and float(r.stats.hp) < SHUTTLE_HULL and not "dies fast" in r.note and r.category != "Test":
			out.append("%s: a shuttle's description says that it dies fast" % n)
		if not r.category in ["Test", "Base", "Behemoth"] and DesignLib.prototype_ok(DesignLib.get_design(n)) and not n in DesignLib.group(r.category):
			out.append("%s: in no group of the yard, nobody finds it (Designs.CATEGORIES)" % n)
		if r.hatches == 0:
			out.append("%s: no outer hatch" % n)
		for it in r.issues:
			if it.sev == DesignLib.STOP:
				out.append("%s: red fault %s: %s" % [n, it.tag, it.text])
			elif it.kind != "ram_reach" and not OWES.get(it.kind, []).any(func(w): return str(w) in r.note):
				out.append("%s: tip %s that its description does not explain" % [n, it.tag])
	return out


## Parts a player can build that no ship outside the group Test carries: a
## part nobody meets on a ship of ours is a part nobody meets (vision 24 Dec).
## In the list for a long time and still on none of our ships. This list only
## gets shorter: a new part never joins it.
const OWED := ["strange_seeder", "strange_launcher"]


static func unmet(tabs: Array) -> Array:
	var met := {}
	for n in DesignLib.names():
		var d := DesignLib.get_design(n)
		if DesignLib.is_preset(n) and str(d.get("category", "")) != "Test":
			for c in d.cells:
				met[c[0]] = true
	var out := []
	for c in tabs:
		for t in c[1]:
			if t in OWED:
				if met.has(t):
					out.append("%s flies on one of our ships now: take it off PresetAudit.OWED" % DesignLib._plain(t))
			elif not met.has(t) and not DesignLib.is_later(t):
				out.append("%s is in the list, but on no ship outside the group Test" % DesignLib._plain(t))
	return out


static func report() -> void:
	for n: String in DesignLib.names():
		if not DesignLib.is_preset(n):
			continue
		var r := read(n)
		print("AUDIT|%s|%s|%s|RED %s|TIPS %s|hatch %d|respawn %s|storage %d|weakness %s|%.0f m/s %.0f deg/s %d HP value %d, shield %d, guns %s, CP %d of %d" % [
			n, r.category, r.stats.get("class", ""), ", ".join(PackedStringArray(r.stops)), ", ".join(PackedStringArray(r.tips)), r.hatches, r.respawn, r.storage, r.weakness,
			r.stats.top_speed, r.stats.turn_deg, r.stats.hp, r.stats.value, r.stats.shield, r.stats.guns, r.stats.cp_cost, r.stats.cp_supply])
		for it in r.issues:
			print("   ", "RED " if it.sev == DesignLib.STOP else "tip ", it.tag, ": ", it.text, "  ", it.cells.slice(0, 3))
	print("PRESET UNMET: ", unmet([["", Defs.MODULES.keys().filter(func(t): return not t in ["vault", "storage_l"])]]))   # not in the part list
	for f in faults():
		print("PRESET FAULT: ", f)
	print("PRESET AUDIT ", "PASS" if faults().is_empty() else "FAIL")
