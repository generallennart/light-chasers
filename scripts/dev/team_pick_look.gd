extends Node
## Guard of the choice of team (tools/team_pick_lan.sh): every second this screen says
## who plays for whom and whether they stand at that team's home.

var _t := 0.0
var _late := 0.0


func _process(delta: float) -> void:
	_t += delta
	var a := get_parent()
	if _t < 1.0 or a.match_rules == null:
		return
	_t = 0.0
	var said := []
	for p in a.crew:
		var c: Dictionary = a.crew[p]
		if not Net.players.has(p):
			continue
		var s = a.ships.get(int(c.ship) if int(c.ship) != 0 else int(c.walk))
		var home: Node = a.match_rules.home_base(int(c.team))
		var there: bool = s != null and home != null and s.team == c.team and a.galaxy.ship_system(s) == a.galaxy.ship_system(home) and s.global_position.distance_to(home.global_position) < 3000.0
		said.append("%s=%d%s%s" % [Net.players[p], c.team, "@home" if there else "@-", "?" if c.get("covered", false) else ""])
	said.sort()
	var count := [0, 0]
	for s in a.ships.values():
		if s.alive and s.team in [0, 1] and not s.design.get("base", false):
			count[s.team] += 1
	if "--pick-why" in OS.get_cmdline_user_args():
		print("WHY ", a.crew.values().map(func(c): return [c.team, c.get("covered"), c.get("back")]), a.covered_peers(), a._covers_off, a._joined_at, a._time)
	print("PICK %s | ships %s" % [" ".join(said), count])
	# Awake: a click that comes too late does nothing.
	if "--pick-late" in OS.get_cmdline_user_args() and a.crew.has(multiplayer.get_unique_id()):
		_late += 1.0
		if _late == 4.0:
			a.choose_team.rpc_id(1, 0)
