extends "res://scripts/dev/qa_session.gd"
## Two people in two linked games stay in a system's strange wind (vision, 29 Dec):
## the host flies, the friend carries batteries with the real keys (this script,
## started by strange_lan.gd in the friend's game). What does the shield ask of them?
## tools/strange_lan.sh GODOT carry [SHIP]

const LOW := 2.0      # segments: a trip brings 4 and all of it must fit
var secs := 180.0


func _ready() -> void:
	Engine.max_physics_steps_per_frame = 20


## Headless: the controller's own test hands stand in for the keyboard.
func key(k: Key, down: bool) -> void:
	super.key(k, down)
	ctl().bot_drive = true
	if k == KEY_W:
		ctl().bot_move = Vector2(0, -1) if down else Vector2.ZERO
	else:
		ctl().bot_keys[k] = down


## (The ladder keys come as events, which a headless game does not hand on.)
func tap(k: Key) -> void:
	if k in [Keybinds.key("ladder_up"), Keybinds.key("ladder_down")] and walk_ship() != null:
		ctl()._walk_pos = Interior.climb(walk_ship(), ctl()._walk_pos, 1 if k == Keybinds.key("ladder_up") else -1)
	else:
		await super.tap(k)


## One round: what is dry first, the shield before all else. Returns the part, -1 for none.
func _wants(s: Node) -> int:
	for i in s.shield_mods:
		if s.store_max[i] > 0.0 and s.store_max[i] - s.store[i] >= Defs.CARRY_LOADS and s.cell_sink_wants(i):
			return i
	var best := -1
	for i in s.types.size():
		if not i in s.shield_mods and s.store_max[i] > 0.0 and s.store[i] < s.store_max[i] * 0.35 and s.cell_sink_wants(i) and (best < 0 or s.store[i] < s.store[best]):
			best = i
	return best


func carry() -> void:
	var t0 := now_s()
	while now_s() - t0 < 30.0 and walk_ship() == null:
		await wait(0.2)
	await wait(2.0)
	t0 = now_s()
	var busy := 0.0
	var by := {}
	var least := INF
	var home := my_tile()
	var arc := INF
	var said := {}
	var rests := []
	var rest := now_s()
	var bit := -1.0
	while now_s() - t0 < secs and walk_ship() != null:
		var s: Node = walk_ship()
		for i in s.shield_mods:
			least = minf(least, s.store[i])
		arc = minf(arc, Array(s.shield_arc_hp).max())
		var line: String = get_parent().wind_words(arena)
		said[line] = float(said.get(line, 0.0)) + 0.1
		if arena.galaxy.phenomena.eaten.has(s.ship_id):
			bit = now_s() - t0
			break
		var to := _wants(s)
		if to < 0:
			await wait(0.1)
			continue
		var from := nearest_module(s, func(i): return s.cell_source_ready(i))
		if from < 0:
			await wait(0.1)
			continue
		rests.append(roundi(now_s() - rest))
		var t1 := now_s()
		var a := await walk_to(tile_of_module(s, from), 15.0, "to")
		key(Keybinds.key("use"), true)
		var t2 := now_s()
		while now_s() - t2 < 6.0 and me().get("carry", 0) == 0:
			await get_tree().physics_frame
		key(Keybinds.key("use"), false)
		var got: bool = me().get("carry", 0) > 0
		var b := await walk_to(tile_of_module(s, to), 15.0, "carry")
		await plug()
		await walk_to(home, 15.0, "back")
		var took := now_s() - t1
		busy += took
		by[s.types[to]] = int(by.get(s.types[to], 0)) + 1
		print("CARRY trip to %s: %.1f s, shield battery now %s, there %s %s %s" % [s.types[to], took, Array(s.shield_mods).map(func(i): return snappedf(s.store[i], 0.1)), a, got, b])
		rest = now_s()
	var all := now_s() - t0
	print("CARRY friend: %.0f s in the wind, %s; busy %.0f %%, trips %s, free between trips %s s; shield battery never under %.1f, best shield never under %.0f; read %s" % [all, "whole" if bit < 0.0 else "BITTEN after %.0f s" % bit, 100.0 * busy / maxf(all, 1.0), by, rests, least, arc, said])
