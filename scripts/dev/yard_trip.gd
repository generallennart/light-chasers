extends "res://scripts/dev/contract_trip.gd"
## Bench: what does a yard at a field post save? (specs/forward-yard-plan.md, step 0)
## The minutes a new Ranger needs until it stands before the enemy's Outpost: from
## its own Outpost, then from a post in the last system before the enemy's home,
## 5 km from the gate that leads there. A steady pilot flies, nobody else is out.
##   ... --offline --galaxy --economy --spectate --pirates=0 --no-bot-teams --seed=9 --yard-trip

const RAIDER := "Ranger"
const POST_OFF := 5000.0
const NEAR := 700.0   # a Ranger's guns reach the Outpost

var legs: Array = []
var foe: Node
var gate_s := 0.0


func _start() -> void:
	arena = rules.arena
	econ = arena.economy
	g = rules.galaxy
	home_sys = econ.sys_of(_base())
	foe = econ.team_bases(1)[0]
	var way: Array = g.route(home_sys, econ.sys_of(foe))
	for id in arena.ships.keys():
		if not econ.is_base(arena.ships[id]):
			arena.ships[id].set_meta("test_helm", {})
	print("YARD TRIP seed %d: %d jumps between the homes" % [int(g.data.seed), way.size()])
	if way.size() < 2:
		print("YARD TRIP END seed %d: homes lie side by side, no room for a post between them" % int(g.data.seed))
		get_tree().quit()
		return
	_launch(home_sys, _base().global_position + Vector3(0, _base().radius + 60.0, 0))


func _launch(sys: int, at: Vector3) -> void:
	s = arena.ships[arena.spawn_design(team, RAIDER, at, 0.0, 0, rules.with_jump_drive(DesignLib.get_design(RAIDER)), sys)]
	econ.jumps_left[s.ship_id] = EconDefs.START_JUMPS
	t = 0.0
	pressed = -99.0


func _physics_process(delta: float) -> void:
	if rules == null or rules.galaxy == null or rules.arena.economy == null:
		return
	if s == null:
		if rules.arena.economy.team_bases(team).is_empty() or rules.arena.economy.team_bases(1).is_empty() or econ_time() < 3.0:
			return
		_start()
		return
	t += delta
	if s.alive and g.ship_system(s) == econ.sys_of(foe) and s.global_position.distance_to(foe.global_position) < foe.radius + NEAR or not s.alive or t > 1500.0:
		print("YARD TRIP seed %d from %s: %s after %.1f min" % [int(g.data.seed), "home" if legs.is_empty() else "the post", "there" if s.alive and t <= 1500.0 else "LOST or late", t / 60.0])
		legs.append(t / 60.0 if s.alive and t <= 1500.0 else INF)
		if s.alive:
			s.alive = false
			arena.ships.erase(s.ship_id)
			s.queue_free()
		if legs.size() == 2:
			print("YARD TRIP END seed %d: %.1f min from home, %.1f from the post, %.1f saved" % [int(g.data.seed), legs[0], legs[1], legs[0] - legs[1]])
			set_physics_process(false)
			get_tree().quit()
			return
		var way: Array = g.route(home_sys, econ.sys_of(foe))
		var last: int = way[-2]
		var gate: Vector3 = g.jump_point(last, way[-1])
		_launch(last, gate + (Vector3(g.system(last).offset) - gate).normalized() * POST_OFF)
		return
	s.set_meta("test_helm", _to(econ.sys_of(foe), foe.global_position, foe.radius + NEAR - 100.0))
