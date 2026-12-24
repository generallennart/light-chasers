extends Node
## Dev: how an antimatter warhead sounds and looks from a seat (WarheadSound).
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading
##      --my-ship=Vanguard --enemy-ship=Watchtower --warhead-clip [--shelled] [--blind]
## It hits our bare hull; our shield takes it; it is shot down half way; then one at
## them and their ship dying, both at 150 m. --shelled = cannon shells land on us too.

var arena: Node
var _hold: Callable
var _n := 0
var gap := 420.0


func _ready() -> void:
	process_physics_priority = 1000
	_go.call_deferred()


func _physics_process(_d: float) -> void:
	if _hold.is_valid():
		_hold.call()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _say(t: String) -> void:
	print("WARHEAD CLIP %.2f s  %s" % [Engine.get_frames_drawn() / float(maxi(1, Engine.max_fps if Engine.max_fps > 0 else 20)), t])


func _go() -> void:
	var me: Node = null
	while me == null:
		await get_tree().process_frame
		me = arena.ships.get(arena._aboard())
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id].team != me.team:
			foe = arena.ships[id]
	get_viewport().disable_3d = "--blind" in OS.get_cmdline_user_args()
	var shelled := "--shelled" in OS.get_cmdline_user_args()
	for s in [me, foe]:
		for i in s.types.size():
			s.max_hp[i] *= 50.0
			s.hp[i] = s.max_hp[i]
	var basis: Basis = me.global_basis
	var home: Vector3 = me.global_position
	var round := [""]
	_hold = func() -> void:
		_n += 1
		if not is_instance_valid(foe) or not foe.alive:
			return
		for s in [me, foe]:
			s.online.fill(1)
			s.velocity = Vector3.ZERO
			s.cooldown.fill(9.0)
			for k in s.shield_arc_hp.size():
				s.shield_arc_hp[k] = s.arc_max(k) if s == foe or round[0] == "shield" else 0.0
		if arena.crew.has(1):
			arena.crew[1].hp = Defs.CREW_HP * 50.0   # the blast would kill the listener
		me.global_position = home
		me.global_basis = basis
		foe.global_position = home - basis.z * gap + basis.x * 60.0
		foe.global_basis = Basis.looking_at(home - foe.global_position, Vector3.UP)
		if shelled and _n % 8 == 0:
			var at: Vector3 = me.to_global(me.cell_pos((_n / 8 * 7) % me.cells.size()))
			arena.fire(foe, "cannon", at + me.global_basis.y * 60.0, -me.global_basis.y * float(Defs.WEAPONS.cannon.speed), "")
	await _wait(3.0)
	var mine := "--ours" in OS.get_cmdline_user_args()   # the shooter's seat: my ship needs the large launcher
	for r in ["ours", "ours_stopped"] if mine else ["bare", "shield", "stopped"]:
		round[0] = r
		var by: Node = me if mine else foe
		var to: Node = foe if mine else me
		var i: int = by.types.find("rocket_l")
		if i < 0:
			_say("%s: no large launcher aboard" % r)
			continue
		by.target_id = to.ship_id
		var loaded: bool = Warhead.load_one(by, i)
		_say("%s: doors open (loaded %s)" % [r, loaded])
		Warhead.open(by, i, "helm", arena)
		var t := 0.0
		var flown := false
		while t < 22.0:
			await _wait(0.1)
			t += 0.1
			for id in arena._projectiles.keys():
				var p: Dictionary = arena._projectiles[id]
				if p.weapon != Warhead.WEAPON:
					continue
				if not flown:
					flown = true
					_say("%s: away" % r)
				if r.ends_with("stopped") and (p.pos as Vector3).distance_to(home) < gap * 0.5:
					arena._projectiles[id].life = 0.0
			if flown and not arena._projectiles.values().any(func(p): return p.weapon == Warhead.WEAPON):
				_say("%s: over (%s)" % [r, Warhead.last_end])
				break
		await _wait(3.5)
	# For the size of it: one at them, then their ship dying, both from 150 m.
	gap = 150.0
	await _wait(3.0)
	_say("theirs: blast at 150 m")
	Warhead.blast(arena, foe.global_position, -1)
	await _wait(5.0)
	_say("their ship dies at 150 m")
	foe.max_hp.fill(1.0)
	foe.hp.fill(1.0)
	Warhead.last_end = ""
	foe.set_meta("last_harm", "")
	foe._hurt(foe.types.find("bridge") if "bridge" in foe.types else 0, 1e9, arena)
	for i in foe.types.size():
		foe._hurt(i, 1e9, arena)
	foe._check_destroyed(arena)
	await _wait(9.0)
	get_tree().quit()
