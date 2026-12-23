extends "res://scripts/dev/systems_test.gd"
## Guard (vision 23 Dec, QA r18 addendum 2): a Vanguard with one human at the
## helm and bots in the other seats still has its energy guns after 5 minutes
## at an Outpost, and has loaded every round its hold held, not one more.
##   -- --offline --spectate --bots=1 --bot-haul-test   (with --fixed-fps 20)
## Both ships are kept whole: this times supply, not the fight.

const SECS := 300.0
const LATE := 60.0
const Bot := preload("res://scripts/combat/bot.gd")


func _ready() -> void:
	await _frames(3)
	Net.settings.bots = 1
	await _clear()
	var a := _spawn(0, "Vanguard", Vector3(0, 400, 0), 0.0)
	var b := _spawn(1, "Outpost", Vector3(0, 400, -320), PI)
	await _frames(3)
	arena.crew[1] = {"team": 0, "ship": a.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	_check(arena._has_human(a.ship_id) and Supply.bot_hands(a, arena) == a.seats().size() - 1, "one human at the helm, a bot in each other seat (%d)" % Supply.bot_hands(a, arena))
	var st := Supply.storage()
	print("  storage at the start: ", st.store(a.ship_id) if st else "none")
	var shots := {}
	var dry := {}        # gun -> s without ammo or battery in the last LATE s
	var last := {}
	var fired := {}      # gun -> rounds spent
	var full := {}
	var hold: Dictionary = st.store(a.ship_id).duplicate() if st else {}
	for i in a.types.size():
		if Defs.MODULES[a.types[i]].has("weapon") and a.store_max[i] > 0.0:
			last[i] = a.store[i]
			shots[i] = []
			fired[i] = 0.0
			full[i] = a.store[i]
			dry[i] = 0.0
	var steps := int(SECS * Engine.physics_ticks_per_second)
	for n in steps:
		await get_tree().physics_frame
		var t := n / float(Engine.physics_ticks_per_second)
		for s in [a, b]:
			for i in s.hp.size():
				s.hp[i] = s.max_hp[i]
		a.global_position = Vector3(0, 400, 0)
		a.velocity = Vector3.ZERO
		a.inputs["helm"] = Bot.think(a, "helm", arena)
		for i in shots:
			if a.store[i] < last[i] - 0.001:
				shots[i].append(t)
				fired[i] += last[i] - a.store[i]
			last[i] = a.store[i]
			if t > SECS - LATE and not Supply.can_fire(a, i):
				dry[i] += 1.0 / Engine.physics_ticks_per_second
	print("  storage at the end: ", st.store(a.ship_id) if st else "none", "  reactor batteries %.1f" % a.reactor_store)
	for i in dry:
		var what := "%s %s" % [a.seat_of[i], a.types[i]]
		var share: float = dry[i] / LATE
		print("  %s: %d rounds fired, dry %d %% of the last minute" % [what, shots[i].size(), roundi(100.0 * share)])
		if Supply.kind(a.types[i]) == "energy":
			_check(share < 0.7, "%s is not dry after 5 minutes" % what)
		else:
			# Magazine + hold is all there is, for bots as for players.
			var k: String = Supply.ammo_kind(a.types[i])
			var had: float = full[i] + float(hold.get(k, 0.0))
			_check(st.count(a, k) == 0, "the hold's %ss were all brought up" % k)
			_check(fired[i] <= had + 0.01, "%s fired %.0f of the %.0f %ss aboard, none from nowhere" % [what, fired[i], had, k])
	print("BOT HAUL TEST ", "PASS" if fails.is_empty() else "FAIL %s" % [fails])
	get_tree().quit(0 if fails.is_empty() else 1)
