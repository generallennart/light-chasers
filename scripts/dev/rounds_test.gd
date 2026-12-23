extends "res://scripts/dev/systems_test.gd"
## Guard (vision 23 Dec): in a skirmish every preset carries enough rounds,
## magazines and hold together, for 3 minutes of steady fire from each of its
## shell and missile guns.
##   -- --offline --spectate --bots=1 --rounds-test

## Presets whose hold is too small, with the seconds they reach today (reported
## to vision 23 Dec). They may only get better; anything new here is a fault.
## 0 spare missiles = one single storage room, and a room holds one kind only.
const SHORT := {"Vanguard rocket": 144, "Watchtower rocket": 80, "Dart rocket": 33, "Lancer rocket": 120,
	"Ravager rocket": 24, "Beacon shell": 120, "Beacon rocket": 16, "Mallet rocket": 24}
## The same for a galaxy match (dock_targets: one room stays free, one kind per
## room). The builder adds storage rooms; take a ship out once it has them.
const SHORT_DOCK := {"Frame L shell": 120, "Vanguard shell": 32, "Vanguard rocket": 144, "Watchtower rocket": 16,
	"Redoubt shell": 48, "Citadel shell": 120, "Lancer rocket": 24, "Ravager shell": 32, "Ravager rocket": 24,
	"Siege Barge shell": 48, "Beacon shell": 40, "Beacon rocket": 16, "Lighthouse rocket": 80,
	"Mallet shell": 48, "Mallet rocket": 24}


func _ready() -> void:
	await _frames(3)
	var n := 0
	for name in DesignLib.names():
		var probe: Dictionary = DesignLib.get_design(name)
		if not probe.cells.any(func(c): return Supply.ammo_kind(c[0]) != ""):
			continue
		await _clear()
		var s := _spawn(0, name, Vector3(0, 400, 0), 0.0)
		await _frames(2)
		n += 1
		var st := Supply.storage()
		for kind in ["shell", "rocket"]:
			# Seconds each gun can fire if the hold is shared to make them last equally.
			var per_s := 0.0
			var aboard: float = st.count(s, kind)
			var guns := 0
			for i in s.types.size():
				if Supply.ammo_kind(s.types[i]) == kind:
					guns += 1
					aboard += s.store_max[i]
					per_s += 1.0 / float(Defs.WEAPONS[Defs.MODULES[s.types[i]].weapon].charge)
			if guns == 0:
				continue
			var secs := aboard / per_s
			var need: float = SHORT.get("%s %s" % [name, kind], Storage.STOCK_SECS) - 1.0
			# The same in a galaxy match, where a dock leaves a room free for cargo.
			var dock: float = st.dock_targets(s).get(kind, 0.0)
			var dsecs: float = (aboard - st.count(s, kind) + dock) / per_s
			var small := DesignLib.class_of(probe.cells) == "Shuttle"
			var dneed: float = 0.0 if small or "mining" in s.types else float(SHORT_DOCK.get("%s %s" % [name, kind], Storage.STOCK_SECS)) - 1.0
			_check(dsecs >= dneed, "%s%s: docked %d %s in %d rooms, last %d s" % ["" if dsecs >= Storage.STOCK_SECS - 1.0 else ("(shuttle) " if small else "SHORT "), name, int(dock), kind, st.zones(s).size(), int(dsecs)])
			_check(secs >= need, "%s%s: %d %s guns, %d rounds aboard (%d in a hold of %d squares) last %d s" % ["" if secs >= Storage.STOCK_SECS - 1.0 else "SHORT ", name, guns, kind, int(aboard), int(st.count(s, kind)), st.squares_total(s), int(secs)])
	print("ROUNDS TEST ", ("PASS, %d ships" % n) if fails.is_empty() else "FAIL %d of %d ships' guns" % [fails.size(), n])
	get_tree().quit(0 if fails.is_empty() else 1)
