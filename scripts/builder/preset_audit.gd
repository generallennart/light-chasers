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
const OWES := {"pilot_scatter": ["scatter far out"], "thrust_back": ["brake"], "thrust_side": ["sidestep"], "no_medbay": ["CLONE COCKPIT"], "exposed": ["bare"],
	"no_pilot_gun": ["gunner"], "blast_beside": ["its own cockpit"], "base": ["base"], "slow": ["slow"]}
## "ram_reach" and "open_line" owe nothing: a small ship has no room to hide behind.


## The class goes by power and Command Points: Prism and Bomber count as
## shuttles, but carry a corvette's hull. Under this much hull it dies fast.
const SHUTTLE_HULL := 7000.0


## A frigate by its power, but few big rooms (44 parts). It carries the large
## drive all the same.
const FEW_PARTS := ["Redoubt", "Anvil"]

## Parts a description may promise, in its words, and the families that keep it.
const NAMES := {"point defence": ["pd"], "medbay": ["medbay"], "shield": ["shield"], "bomb ward": ["ward"], "cargo": ["cargo"],
	"harpoon": ["hook"], "tractor": ["tractor"], "booster": ["booster"], "scanner": ["scanner"], "collector": ["collector"], "pd drone": ["drones_guard"], "fighting bay": ["drones_fight"]}


## Parts the ship is said to carry. What stands after "Weakness:" is about its
## enemies or what it lacks, and so is a part after "no", "without", "past" or "whose".
static func named(note: String) -> Array:
	var own := note.get_slice("Weakness:", 0).to_lower().replace("point defence drone", "pd drone")   # its bay, not the gun
	var lacks := RegEx.create_from_string("(no|without|through|past|enemy|their|whose) [a-z ]*$")
	return NAMES.keys().filter(func(part): return range(own.get_slice_count(part) - 1).any(func(k): return lacks.search(own.get_slice(part, k).right(24)) == null))


## Words for a side in a description.
const SIDE_WORDS := {"nose": "nose|bow|front", "flanks": "flank|side", "stern": "stern"}


## Sides without a shield on a ship that has some elsewhere (vision 24 Dec: a
## warhead struck the Watchtower's stern between two full shields).
static func unshielded(cells: Array) -> Array:
	var dirs: Array = cells.filter(func(c): return Defs.family(c[0]) == "shield").map(func(c): return DesignLib.arc_dir_of(c))
	if dirs.is_empty():
		return []
	var out := []
	if not Vector3.FORWARD in dirs:
		out.append("nose")
	if not Vector3.LEFT in dirs or not Vector3.RIGHT in dirs:
		out.append("flanks")
	if not Vector3.BACK in dirs:
		out.append("stern")
	return out


## Does one clause after "Weakness:" name this side as bare?
static func _owns_up(note: String, side: String) -> bool:
	var weak := note.get_slice("Weakness:", 1).to_lower()
	if side != "nose" and RegEx.create_from_string("only its (nose|bow|front) is shielded").search(weak) != null:
		return true
	var bare := RegEx.create_from_string("no shield|bare|open|nothing (guards|shields)")
	var named_side := RegEx.create_from_string(SIDE_WORDS[side])
	return Array(weak.replace(".", ",").replace(":", ",").split(",")).any(func(part): return bare.search(part) != null and named_side.search(part) != null)


const Yard = preload("res://scripts/economy/shipyard_panel.gd")
const YARD_TEXT := Vector2(246, 60)   # px for a description, with the least room a ship was seen to have


## Everything wrong with our own ships, in plain lines ([] = all fine).
const RAM_WORD := "a ram breaks its bow, "


## Lines the shipyard needs for the sentences of a card that always show.
static func shop_lines(note: String) -> int:
	return Yard.note_lines(". ".join(Array(note.split(". ")).filter(func(s): return s.begins_with("Job:") or s.begins_with("Weakness:") or s.begins_with("Against "))), ThemeDB.fallback_font, YARD_TEXT.x)


static func faults() -> Array:
	var out := []
	for n: String in Designs.ORDER:
		var r := read(n)
		if not r.weakness:
			out.append("%s: its description names no weakness" % n)
		if not r.category in ["Test", "Base"]:
			var shown: String = Yard.brief(r.note, ThemeDB.fallback_font, YARD_TEXT.x, YARD_TEXT.y)
			if not "Job:" in r.note:
				out.append("%s: its description names no job" % n)
			elif not "Job:" in shown or not "Weakness:" in shown or "Against " in r.note and not "Against " in shown:
				out.append("%s: job and weakness together are too long for the shipyard (%d lines, room for 4)" % [n, shop_lines(r.note)])
		if r.stats.get("class", "") == "Shuttle" and float(r.stats.hp) < SHUTTLE_HULL and not "dies fast" in r.note and r.category != "Test":
			out.append("%s: a shuttle's description says that it dies fast" % n)
		if not r.category in ["Test", "Base", "Behemoth"] and DesignLib.prototype_ok(DesignLib.get_design(n)) and not n in DesignLib.group(r.category):
			out.append("%s: in no group of the yard, nobody finds it (Designs.CATEGORIES)" % n)
		var bare := bare_front(DesignLib.get_design(n).cells)
		if r.category != "Base" and bare != "":
			if r.stats.get("class", "") != "Shuttle":
				out.append("%s: a shot from the front meets no block of armour before its %s" % [n, bare])
			elif not "ne hit on the cockpit ends it" in r.note and not n in ["Prism", "Bomber"]:   # behind the array, behind a shield and two rooms
				out.append("%s: nothing solid before its cockpit, and its weakness does not say that one hit there ends it" % n)
		if r.category == "Defensive" and r.stats.get("class", "") != "Shuttle":
			for side in _open_sides(n):
				if not side.trim_prefix("the ") in r.note.get_slice("Weakness:", 1):
					out.append("%s: a Defensive ship, but from %s no armour or shield covers its cockpit or bridge, and its weakness does not say so" % [n, side])
		var cells: Array = DesignLib.get_design(n).cells
		for part: String in named(r.note):
			if not cells.any(func(c): return Defs.family(c[0]) in NAMES[part]):
				out.append("%s: its description promises a %s that it does not have" % [n, part])
		if r.category != "Test":
			for side: String in unshielded(cells):
				if not _owns_up(r.note, side):
					out.append("%s: it has shields, but none at its %s, and its weakness does not say so" % [n, side])
		if r.stats.get("class", "") != "Base":
			if not cells.any(func(c): return int(Defs.MODULES[c[0]].get("jump", 0)) > 0):
				out.append("%s: no jump drive: a galaxy match would hang one on its stern" % n)
			# A small drive moves anything up to a corvette (vision 24 Dec).
			if r.stats.get("class", "") == "Frigate" and cells.size() <= int(Defs.MODULES.jump.jump) and not n in FEW_PARTS:
				out.append("%s: a frigate that a Jump drive S could move (%d parts)" % [n, cells.size()])
		# What a check flags, the card owns up to: nobody buys a bare core unawares.
		var weak: String = r.note.get_slice("Weakness:", 1)
		for it in r.issues:
			if it.tag == "EXPOSED" and not "bare" in weak or it.tag == "OPEN LINE" and not ("cockpit" in weak or "bridge" in weak):
				out.append("%s: the check says %s (%s) and its weakness does not" % [n, it.tag, it.text])
		# A bow a ram breaks through: said where four lines have room for it (vision, 25 Dec).
		if r.issues.any(func(it): return it.kind == "ram_reach") and not " ram" in weak and shop_lines(r.note.replace("Weakness: ", "Weakness: " + RAM_WORD)) <= 4:
			out.append("%s: a ram breaks through its bow, its card has room for '%s' and does not say it" % [n, RAM_WORD])
		var cp := DesignLib.cp_of(cells)
		var crew: int = CrewNeed.of(cells).n
		var given := cp.y - (DesignLib.seats_of(cells).size() - crew) * Defs.CP_PER_PLAYER
		if crew > 0 and given < cp.x:
			out.append("%s: CREW NEEDED %d, but so many run only %d of its %d Command Points" % [n, crew, given, cp.x])
		if r.hatches == 0:
			out.append("%s: no outer hatch" % n)
		for it in r.issues:
			if it.sev == DesignLib.STOP:
				out.append("%s: red fault %s: %s" % [n, it.tag, it.text])
			elif not it.kind in ["ram_reach", "open_line"] and not OWES.get(it.kind, []).any(func(w): return str(w) in r.note):
				out.append("%s: tip %s that its description does not explain" % [n, it.tag])
	return out


## The brain of a ship that a shot from the front reaches without breaking a
## whole block of armour or going through four parts, "" = none. From corvette
## up ours hold armour there that breaks first (vision, 25 Dec: a Ranger
## fell to two shells with 90 % of its hull left).
static func bare_front(cells: Array) -> String:
	var occ := DesignLib.owners(cells)
	var first := 0
	for p: Vector3i in occ:
		first = mini(first, p.z)
	for c in cells:
		if not c[0] in Defs.BRAINS or c[7]:
			continue
		for p: Vector3i in DesignLib.covered(c):
			var met := {}
			var solid := false
			for z in range(first, p.z):
				var i: int = occ.get(Vector3i(p.x, p.y, z), -1)
				if i >= 0 and cells[i] != c:
					met[i] = true
					solid = solid or cells[i][0] in ["armor", "spikes", "grinder"]   # the drum is as thick
			if not solid and met.size() < 4:
				return DesignLib._plain(c[0]).to_lower()
	return ""


static func _open_sides(n: String) -> Array:
	var cells: Array = DesignLib.get_design(n).cells
	var occ := {}
	for i in cells.size():
		for q in DesignLib.covered(cells[i]):
			occ[q] = i
	var out := []
	for c in cells:
		if c[0] in Defs.BRAINS:
			for side in DesignLib.open_lines(cells, occ, c):
				if not side in out:
					out.append(side)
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
