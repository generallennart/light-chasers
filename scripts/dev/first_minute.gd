extends "res://scripts/dev/lock_shots.gd"
## Dev: the first minute of a real match as each seat sees it, nothing staged but who
## sits where (vision's list of what a newcomer does not need, 29 Dec). Needs a display:
##   --offline --galaxy --seed=5 --no-loading --first-minute=cockpit|gun|control|foot|tandem --first-dir=DIR
## A friend, Dana, flies wherever the seat is not the cockpit.

const DANA := 777
const SHOTS := [3.0, 10.0, 20.0, 40.0, 60.0]
var _view: Node = preload("res://scripts/dev/guard_view.gd").new()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--first-dir="):
			_dir = a.trim_prefix("--first-dir=")
	add_child(_view)
	_go.call_deferred()


func _go() -> void:
	var who := "cockpit"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--first-minute="):
			who = a.trim_prefix("--first-minute=")
	while not arena.crew.has(1) or not arena.ships.has(int(arena.crew[1].ship)):
		await _wait(0.1)
	var from := Defs.game_time()
	var mine: Node = arena.ships[int(arena.crew[1].ship)]
	var design: String = {"gun": "Ranger", "control": "Vanguard", "tandem": "Tandem"}.get(who, "")
	if design != "":
		var id: int = arena.spawn_ship_at(int(mine.team), design, DesignLib.get_design(design), mine.global_position + mine.global_basis * Vector3(0, 0, -160), 0.0, int(mine.system))
		await _wait(0.3)
		arena.crew[DANA] = {"team": int(mine.team), "ship": id, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		Net.players[DANA] = "Dana"
		arena._put_in_seat(DANA, id, "helm")
		arena._put_in_seat(1, id, "gun1" if who == "gun" else "control")
	elif who == "foot":
		arena._put_on_foot(1, mine.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(mine, "helm")))
	arena._sync_crew.rpc(arena.crew)
	for at: float in SHOTS:
		while Defs.game_time() - from < at:
			await get_tree().process_frame
		await _view.still("%s/%s_%02d.png" % [_dir, who, int(at)])
		print("[first] %s %d s: seat '%s' in %s, notice '%s'" % [who, int(at), arena.crew[1].seat, arena.ships[int(arena.crew[1].ship) if int(arena.crew[1].ship) != 0 else int(arena.crew[1].walk)].display_name(), arena.controller.plates.now.get("text", "")])
	get_tree().quit()
