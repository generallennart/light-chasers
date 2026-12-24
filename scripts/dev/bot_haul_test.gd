extends "res://scripts/dev/systems_test.gd"
## Guard (no automation, vision 24 Dec): aboard a ship with people nobody
## fetches a battery or a shell but they themselves; a ship of NPCs hauls on.
## A Vanguard with one human at the helm, and one of NPCs, fight an Outpost.
##   -- --offline --spectate --bots=1 --bot-haul-test   (with --fixed-fps 20)
## All ships are kept whole: this looks at supply, not at the fight.

const SECS := 60.0
const Bot := preload("res://scripts/combat/bot.gd")


func _ready() -> void:
	await _frames(3)
	Net.settings.bots = 1
	await _clear()
	var mine := _spawn(0, "Vanguard", Vector3(0, 400, 0), 0.0)
	var npc := _spawn(1, "Vanguard", Vector3(0, 400, -320), PI)
	await _frames(3)
	arena.crew[1] = {"team": 0, "ship": mine.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var brought := {mine: 0, npc: 0}
	var used := {mine: 0.0, npc: 0.0}
	var last := {mine: mine.store.duplicate(), npc: npc.store.duplicate()}
	for n in int(SECS * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		for s: Node in [mine, npc]:
			for i in s.hp.size():
				s.hp[i] = s.max_hp[i]
			for i in s.types.size():
				if s.store[i] > last[s][i] + 0.2:
					brought[s] += 1
				used[s] += maxf(0.0, last[s][i] - s.store[i])
				last[s][i] = s.store[i]
		mine.global_position = Vector3(0, 400, 0)
		mine.velocity = Vector3.ZERO
		mine.inputs["helm"] = Bot.think(npc, "helm", arena)
	print("  loads brought: with a person %d, NPCs %d; used up %.0f and %.0f" % [brought[mine], brought[npc], used[mine], used[npc]])
	_check(CrewDrones.on(mine) and not CrewDrones.on(npc), "the rule holds for the ship with a person, not for the NPCs")
	_check(mine.seats().all(func(q): return q == "helm" or not arena.bot_at(mine, q)), "every other seat of the person's ship is empty")
	_check(used[mine] > 1.0 and brought[mine] == 0, "nobody carries for the person")
	_check(brought[npc] > 0, "the NPCs carry for themselves")
	print("BOT HAUL TEST ", "PASS" if fails.is_empty() else "FAIL %s" % [fails])
	get_tree().quit(0 if fails.is_empty() else 1)
