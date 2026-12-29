extends "res://scripts/dev/ram_bench.gd"
## Who tears free of a saw: a bot has its disc in a ship's side, stern or bow,
## and REACT seconds after SAW ON YOU the pilot boosts away, or does nothing.
## --saw-hook: a Sawfish has hooked it from 150 m and its pilot holds the saw
## key; the other pilot answers REACT seconds after the reeling started.
## --saw-late: the hooked pilot waits until the blade is in (QA round 46).
## Run: -- --offline --spectate --pirates=0 --saw-bench=Ranger,Vanguard

static var sawyer := "Ranger@laser>saw"   # --saw-by=Sawfish
static var REACT := 1.0   # --saw-react=
static var way := "plate"  # --saw-way=plate (what the words say), ahead (SHIFT), back (S and SHIFT), turn (nose away, SHIFT)
const NO_ROOM := ["armor", "spikes", "wedge", "nose", "hull"]
const TRIES := 6
const LONG := 12.0     # s of watching


func _ready() -> void:
	Net.settings.bots = Net.BOTS_DUMMIES
	var ships: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--saw-bench="):
			ships = a.trim_prefix("--saw-bench=").split(",")
		elif a.begins_with("--saw-by="):
			sawyer = a.trim_prefix("--saw-by=")
		elif a.begins_with("--saw-react="):
			REACT = float(a.trim_prefix("--saw-react="))
		elif a.begins_with("--saw-way="):
			way = a.trim_prefix("--saw-way=")
	for i in 3:
		await get_tree().physics_frame
	for s in ships:
		var chase := Array(OS.get_cmdline_user_args()).filter(func(v): return v.begins_with("--saw-chase="))
		if not chase.is_empty():
			await _chase(s, float(chase[0].trim_prefix("--saw-chase=")))
			continue
		var said := []
		for flees in ([true, false] if way == "plate" else [true]):
			var free := 0
			var dead := 0
			var bitten := 0.0
			var rooms := 0.0
			var sides := []   # s sawn on from astern, then round by the bow (the fourth)
			for k in TRIES:
				var r: Array = await _cut(s, flees, k)
				free += int(r[0])
				dead += int(r[3])
				bitten += float(r[1]) / TRIES
				rooms += float(r[2]) / TRIES
				sides.append(snappedf(r[1], 0.1))
			said.append("%s: free in %d of %d, dead %d, sawn on for %.1f s, %.1f rooms lost, each %s" % ["boosts away" if flees else "does nothing", free, TRIES, dead, bitten, rooms, sides])
		print("SAW BENCH %s, %s after %.0f s | %s" % [s, way, REACT, " | ".join(said)])
	get_tree().quit()


## --saw-chase=70: a hooked ship tears free and flees on, the Sawfish (a bot, its hook
## too) hunts it. How often it is caught again, how far it gets. --saw-rest=HOOK:DISC:BOOST:TEETH:THROW.
func _chase(s: String, secs: float) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--saw-rest="):
			var r := a.trim_prefix("--saw-rest=").split_floats(":")
			Saws.LINE_REST = r[0]
			Saws.FREE = r[1]
			Saws.TORN = maxf(Saws.TORN, r[1])
			Saws.BOOST_REST = r[2]
			Saws.TEETH = r[3]
			Saws.OFF = r[4]
			Saws.BARE = r[5] if r.size() > 5 else Saws.BARE
	var fights: bool = "--saw-fight" in OS.get_cmdline_user_args()   # once free it backs off, nose on the arm, and shoots
	for k in TRIES:
		await _clear()
		var b: Node = _spawn(1, s, Vector3(0, 400, 0), 0.0)
		var yaw := TAU * k / TRIES
		var a: Node = _spawn(0, "Sawfish", b.global_position + Vector3(sin(yaw), 0, cos(yaw)) * (b.radius + 150.0), yaw)
		_occupy(a)
		_occupy(b)
		for i in 3:
			await get_tree().physics_frame
		var from: Vector3 = a.global_transform * Vector3(0, 0, -a.radius)
		ShipSystems.hook_latch(a, "helm", b, b.raycast_module(from, b.global_position), arena)
		var began := -1.0
		var line := 0       # times hooked again
		var disc := 0       # times torn off the disc
		var held: bool = a.hook_on != ""
		var freed := 0.0
		var first := -1.0
		var gaps := []
		var a_hull := 100.0
		var react := REACT + 0.8 * k   # a quick pilot to a slow one
		var gone := -1.0   # when its arm was gone
		var astern := false
		var t := 0.0
		while t < secs + 90.0:
			t += 1.0 / 60.0
			a.inputs = {"helm": Saws.bot_think(a, b, arena) if not Saws.arms(a).is_empty() else {}}
			if a.reeling and began < 0.0:
				began = t
			if held and a.hook_on == "" and first < 0.0:
				first = t
			if not held and a.hook_on != "":
				line += 1
			held = a.hook_on != ""
			var until: float = b.get_meta("saw_free", {}).get(a.ship_id, 0.0)
			if until > freed:
				freed = until
				disc += 1
				first = t if first < 0.0 else first
			var give := {"pilot": 1, "move": Vector3.ZERO, "heading": -b.global_basis.z, "boost": false}
			if began >= 0.0 and t > began + react:
				var away: Vector3 = (b.global_position - a.global_position).normalized()
				if first < 0.0:   # the plate's way out; it stays with it
					astern = Saws.back_off(b, a)
				give.move = Vector3(0, 0, 1 if astern else -1)
				give.heading = -away if astern else away
				give.boost = true
			if fights and first >= 0.0 and a.hook_on == "":
				b.set_meta("dev_back", true)
				b.target_id = a.ship_id
				b.target_module = Saws.arms(a)[0] if not Saws.arms(a).is_empty() else -1
				give = BotBrain.think(b, "helm", arena)
			if gone >= 0.0:   # it lost its arm: nose away and SHIFT; the other hunts it, or goes its way
				a.inputs = {"helm": {"pilot": 1, "move": Vector3(0, 0, -1), "heading": (a.global_position - b.global_position).normalized(), "boost": true}}
				if fights:
					b.remove_meta("dev_back")
					give = BotBrain.think(b, "helm", arena)
			b.inputs = {"helm": give}
			await get_tree().physics_frame
			if is_instance_valid(a) and a.alive:
				a_hull = 100.0 * Array(a.hp).reduce(func(x, y): return x + y, 0.0) / Array(a.max_hp).reduce(func(x, y): return x + y, 0.0)
			if gone >= 0.0 and is_instance_valid(a) and a.alive and is_instance_valid(b) and t > gone + 60.0:
				break
			if not is_instance_valid(b) or not b.alive or not is_instance_valid(a) or not a.alive:
				break
			if gone < 0.0 and Saws.arms(a).is_empty():
				gone = t
			if first >= 0.0 and gaps.size() < int((t - first) / 10.0):
				gaps.append("%d m (%d/%d)" % [b.global_position.distance_to(a.global_position) - a.radius - b.radius, b.velocity.length(), a.velocity.length()])
			if first >= 0.0 and gone < 0.0 and t > first + secs:
				break
		var up: bool = is_instance_valid(b) and b.alive
		print("SAW CHASE %s rest %.0f:%.0f:%.0f:%.2f:%.0f side %d | free after %.1f s, hooked again %d, torn off the disc %d, lost %d parts (%d rooms), %s, arm %s after %.0f s, Sawfish %s | gap every 10 s (speed: it/Sawfish) %s" % [s, Saws.LINE_REST, Saws.FREE, Saws.BOOST_REST, Saws.TEETH, Saws.OFF, k, first,
			line, disc, range(b.types.size()).filter(func(i): return b.hp[i] <= 0.0).size() if up else -1,
			range(b.types.size()).filter(func(i): return b.hp[i] <= 0.0 and not b.types[i] in NO_ROOM).size() if up else -1, "alive" if up else "DEAD at %.0f s" % t, "gone" if not is_instance_valid(a) or Saws.arms(a).is_empty() else "%d HP" % a.hp[Saws.arms(a)[0]], gone, "home, hull %d %%, %d m away" % [a_hull, a.global_position.distance_to(b.global_position)] if gone >= 0.0 and is_instance_valid(a) and a.alive and is_instance_valid(b) else ("LOST %.0f s after its arm" % (t - gone) if gone >= 0.0 and not (is_instance_valid(a) and a.alive) else ("LOST with its arm" if not (is_instance_valid(a) and a.alive) else "hunts on")), gaps])


func _cut(design: String, flees: bool, k: int) -> Array:
	await _clear()
	var b: Node = _spawn(1, design, Vector3(0, 400, 0), 0.0)
	var yaw := TAU * k / TRIES
	var out := Vector3(sin(yaw), 0, cos(yaw))
	var hooks: bool = "--saw-hook" in OS.get_cmdline_user_args()
	var a: Node = _spawn(0, "Sawfish" if hooks else sawyer, b.global_position + out * (b.radius + (150.0 if hooks else 30.0)), yaw)
	_occupy(a)
	_occupy(b)
	for i in 3:
		await get_tree().physics_frame
	var first := -1.0
	var torn := -1.0
	if hooks:
		var from: Vector3 = a.global_transform * Vector3(0, 0, -a.radius)
		var m: int = b.raycast_module(from, b.global_position - out * b.radius)
		ShipSystems.hook_latch(a, "helm", b, m, arena)
		if a.hook_on == "":
			print("SAW BENCH: the hook did not bite")
	var bitten := 0.0
	var last := 0.0
	var dt := 1.0 / 60.0
	for f in int(60 * (LONG + 15.0)):
		var t := f * dt
		var think := Saws.bot_think(a, b, arena)
		think["volley"] = 0
		a.inputs = {"helm": think}
		# A scrape of the outer teeth holds nobody: only a deep bite counts.
		var on := false
		if not Saws.on_us(b, arena).is_empty():
			for arm: int in Saws.arms(a):
				var hit := Saws.touched(a, arm, arena)
				on = on or (not hit.is_empty() and hit[2] < Saws.BITE)
		if hooks and a.reeling and first < 0.0 and not "--saw-late" in OS.get_cmdline_user_args():
			first = t
		if hooks and a.hook_on == "" and torn < 0.0:
			torn = t
			print("SAW BENCH   side %d: line gone after %.1f s, %.0f m apart, sawn %.1f s" % [k, t, a.global_position.distance_to(b.global_position), bitten])
		if hooks and k == 0 and f % 90 == 0:
			var ends := ShipSystems.hook_ends(a, arena)
			print("SAW BENCH    t %.1f reeling %s len %.0f line %.0f disc to hull %.1f on %s" % [t, a.reeling, a.hook_len, (ends[1] - ends[0]).length() if not ends.is_empty() else -1.0, Mines.gap(b, a.global_transform * Saws.disc(a, Saws.arms(a)[0])) if not Saws.arms(a).is_empty() else -1.0, on])
		if on:
			first = t if first < 0.0 else first
			bitten += dt
			last = t
		var give := {"pilot": 1, "move": Vector3(0, 0, -1) if "--saw-flies" in OS.get_cmdline_user_args() else Vector3.ZERO, "heading": -b.global_basis.z, "boost": false}
		if flees and first >= 0.0 and t > first + REACT:
			# Away from him: nose along the way out it already points to most.
			var away: Vector3 = (b.global_position - a.global_position).normalized()
			var nose: Vector3 = -b.global_basis.z
			give.heading = nose if nose.dot(away) > -0.2 else (nose - away * nose.dot(away)).normalized()
			give.move = Vector3(0, 0, -1)
			if way == "back" or way == "plate" and Saws.back_off(b, a):   # S and SHIFT with the saw ahead
				give.heading = nose
				give.move = Vector3(0, 0, 1)
			elif way == "ahead":
				give.heading = nose
			elif way == "turn":
				give.heading = away
			give.boost = true
		b.inputs = {"helm": give}
		await get_tree().physics_frame
		if not is_instance_valid(b) or not b.alive or not is_instance_valid(a) or not a.alive:
			break
		if first >= 0.0 and t > first + LONG:
			break
	if not is_instance_valid(b):
		return [false, bitten, 0, true]
	var lost := range(b.types.size()).filter(func(i): return b.hp[i] <= 0.0).size()
	return [first >= 0.0 and b.alive and bitten < 5.0, bitten, lost, not b.alive]
