class_name ShellSound
extends RefCounted
## An Outpost's roof guns have a hard shell again (specs/sound-v024-plan.md, 3): whoever
## sits at them rests the guns for 20 s and looks elsewhere. Once, with the first shell
## after none, for that seat alone; what the guns fire is heard with every shot (Sfx.weapon).

static var _at := []      # [base, seat] watched
static var _left := 0
static var home := 0      # guard: how often it rang


static func step(arena: Node) -> void:
	var c: Dictionary = arena.crew.get(arena.multiplayer.get_unique_id(), {})
	var b = arena.ships.get(int(c.get("ship", 0)))
	var seat := str(c.get("seat", ""))
	if b == null or not is_instance_valid(b) or not b.alive or seat == "" or not BattleStations.has(b) \
			or not range(b.types.size()).any(func(i): return BattleStations.is_roof(b, i) and b.hp[i] > 0.0 and b.seat_of[i] == seat):
		_at = []
		return
	var left := BattleStations.shells_left(b)
	if _at == [b.ship_id, seat] and _left == 0 and left > 0:
		home += 1
		Sfx.ui("shell_home", Sfx.level("shell_home") + 4.0)   # ui() takes 4 off
	_at = [b.ship_id, seat]
	_left = left
