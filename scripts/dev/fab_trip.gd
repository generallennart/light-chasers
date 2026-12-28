extends Node
## Bench: how long until the first plate or the first dense shells? One ship with
## a fabricator leaves home, flies to the nearest rare rocks, cuts them, makes
## what it can aboard and comes home. Prints when each step was done.
##   godot --headless --fixed-fps 20 --path . -- --offline --galaxy --economy --spectate --seed=9 --fab-trip
## The pilot is the miners' bot and nobody carries batteries by hand, so the
## flight is a good player's; carrying is counted as HAND s a load.

const HAND := 8.0      # s: out of the storage room, to the machine or the armour, and back
const LIMIT := 2400.0  # s
const USES := ["neutronium", "heavy_metals"]

var rules: Node
var arena: Node
var econ: Node
var s: Node
var team := 0
var t := 0.0
var made := 0
var busy := 0.0        # s until the person is done with the load in hand
var todo := ""         # what is in hand
var asked := false
var pressed := -99.0
var home_sys := 0
var plan: Array = []   # [system, kind, pieces]


func _ready() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1


func _say(what: String) -> void:
	print("TRIP %5.1f min  %s" % [t / 60.0, what])


func _start() -> void:
	arena = rules.arena
	econ = arena.economy
	var b: Node = econ.team_bases(team)[0]
	home_sys = econ.sys_of(b)
	s = arena.ships[arena.spawn_design(team, "Forge", b.global_position + Vector3(0, b.radius + 60.0, 0), 0.0, 0, DesignLib.get_design("Forge"), home_sys)]
	Storage.current.store(s.ship_id).clear()
	var best := INF
	for sys in rules.galaxy.data.systems:
		for kind in USES:
			var n := 0
			for k in econ.rock_info.size():
				if int(econ.rock_info[k].system) == int(sys.id) and econ.rock_info[k].material == kind:
					n += int(econ.rock_info[k].amount)
			var way: Array = rules.galaxy.route(home_sys, int(sys.id))
			if n > 0 and way.size() < best:
				best = way.size()
				plan = [int(sys.id), kind, n]
	t = EconDefs.print_time(EconDefs.design_value(s.design))
	_say("printed (%d value). Rare: %s" % [int(EconDefs.design_value(s.design)), plan])
	if plan.is_empty():
		_end("no rare rocks in this galaxy")


func _end(why: String) -> void:
	_say("END: %s, made %d, hull %d %%" % [why, made, roundi(s.health_fraction() * 100.0) if is_instance_valid(s) else 0])
	set_physics_process(false)
	get_tree().quit()


func _physics_process(delta: float) -> void:
	if rules == null or rules.galaxy == null or rules.arena.economy == null:
		return
	if s == null:
		if rules.arena.economy.team_bases(team).is_empty() or rules.arena.economy.rock_info.is_empty():
			return
		_start()
		return
	t += delta
	if int(t / 60.0) != int((t - delta) / 60.0):
		_say("   system %d, %.0f m/s, cruise %d, thrusters %d %%, aboard %s, %s" % [rules.galaxy.ship_system(s), s.velocity.length(), int(s.cruise_state), roundi(100.0 * _fill()), Storage.current.store(s.ship_id), Fabricator.line(s, s.types.find(Fabricator.PART))])
	if t > LIMIT:
		_end("time is up")
	elif not is_instance_valid(s) or not s.alive:
		_end("the ship is lost")
	else:
		_hands(delta)
		s.set_meta("test_helm", _helm())


func _fill() -> float:
	var all: Array = s._thruster_list().map(func(e): return Supply.fill(s, e[0]))
	return all.reduce(func(a, b): return a + b, 0.0) / maxf(1.0, all.size())


## To the rare rocks, and with a full hold home again.
func _helm() -> Dictionary:
	var g: Node = rules.galaxy
	var here: int = g.ship_system(s)
	var full: bool = econ.used(s.ship_id) >= econ.capacity(s) * 0.95 or _rocks(here, plan[1]).is_empty()
	var to: int = home_sys if s.has_meta("trip_home") else plan[0]
	if here == plan[0] and full and not s.has_meta("trip_home") and here != home_sys:
		if not asked:
			asked = true
			_say("the hold is full or the rocks are empty: %s" % [Storage.current.store(s.ship_id)])
		if made > 0:
			s.set_meta("trip_home", true)
			_say("on the way home")
		return {"move": s.global_basis.inverse() * (-s.velocity) * 0.3, "turn": Vector3.ZERO}
	if here != to:
		var next: int = g.route(here, to)[0]
		var gate: Vector3 = g.jump_point(here, next)
		if s.global_position.distance_to(gate) < g.JUMP_RANGE * 0.8:
			var dep: Array = g.depart_helm(s, next)
			if dep[1] and s.jump_charge <= 0.0 and t - pressed > 3.0:
				s.jump_target = next
				dep[0]["jump"] = s._jump_seen + 1
				pressed = t
			return dep[0]
		return FarmBot.steer(s, arena, gate, 200.0)
	if to == home_sys:
		var b: Node = econ.team_bases(team)[0]
		if s.global_position.distance_to(b.global_position) < b.radius + 150.0:
			_end("home")
		return FarmBot.steer(s, arena, b.global_position, b.radius + 60.0)
	if not s.has_meta("trip_there"):
		s.set_meta("trip_there", true)
		_say("arrived in %s" % g.system(here).name)
	# The first Ferrite comes from a rock on the spot, as ore.
	var st := Storage.current
	var short: bool = st.count(s, "ferrite_ore") < (60.0 if s.has_meta("trip_ore") else 10.0) and st.count(s, plan[1]) >= 2.0
	if short:
		s.set_meta("trip_ore", true)
	else:
		s.remove_meta("trip_ore")
	var k: int = _rocks(here, "ferrite" if short else str(plan[1]))[0]
	if s.get_meta("farm_rock", -1) != k:
		s.set_meta("farm_rock", k)
		_say("to a rock of %d %s, %.1f km away" % [int(econ.rock_info[k].amount), econ.rock_info[k].material, s.global_position.distance_to(arena.rocks[k][0]) / 1000.0])
	return FarmBot.steer(s, arena, arena.rocks[k][0], arena.rocks[k][1] + FarmBot.HOVER)


## Rocks of a kind with something left, the one being cut first, then the nearest.
func _rocks(sys: int, kind: String) -> Array:
	var out := []
	for k in econ.rock_info.size():
		var r: Dictionary = econ.rock_info[k]
		if int(r.system) == sys and r.material == kind and r.amount > 0.5:
			out.append(k)
	var cur: int = s.get_meta("farm_rock", -1)
	out.sort_custom(func(a, b): return a == cur if (a == cur) != (b == cur) else s.global_position.distance_to(arena.rocks[a][0]) < s.global_position.distance_to(arena.rocks[b][0]))
	return out


## One person: rare matter to the machine, what is ready to where it belongs.
func _hands(delta: float) -> void:
	var i: int = s.types.find(Fabricator.PART)
	busy -= delta
	if busy > 0.0:
		return
	if todo != "":
		var n := 1
		if todo in USES:
			Fabricator.bring(s, i, todo, int(Items.KINDS[todo].per_hand))
		elif todo == FabGear.PLATE:
			for k in s.types.size():
				if FabGear.takes(s, k, FabGear.PLATE):
					FabGear.fit(s, k)
					break
			_say("plate %d is on the armour" % made)
		else:
			_say("dense shells %d carried off" % made)
		todo = ""
	var out: String = Fabricator.ready(s, i)
	if out != "":
		var got := Fabricator.fetch(s, i, out, int(Items.KINDS[out].per_hand))
		made += got
		if made == got:
			_say("FIRST %s out of the machine (%d)" % [out, got])
		todo = out
		busy = HAND
	elif Storage.current.count(s, plan[1]) >= 1.0 and Fabricator.room(s, i, plan[1]) > 0:
		var n := mini(int(Items.KINDS[plan[1]].per_hand), int(Storage.current.count(s, plan[1])))
		Storage.current.take(s, plan[1], n)
		todo = plan[1]
		busy = HAND
