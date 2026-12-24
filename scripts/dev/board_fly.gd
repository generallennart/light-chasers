extends Node
## Dev guard: bots of a Wasp board a crippled enemy by themselves, for real:
## the gunner walks to the pod, flies, lands; told to leave, it comes home in
## its suit and sits down again.
##   --headless --fixed-fps 60 -- --offline --spectate --board-fly=take|home [--board-from=Wasp --board-on=Ranger] [--board-ear]

var arena: Node
var mode := "take"
var a: Node
var b: Node
var t := 0.0
var said := {}
var names := ["Wasp", "Ranger"]


func _ready() -> void:
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--board-fly="):
			mode = x.get_slice("=", 1)
		if x.begins_with("--board-from="):
			names[0] = x.get_slice("=", 1)
		if x.begins_with("--board-on="):
			names[1] = x.get_slice("=", 1)
	_go.call_deferred()


func _go() -> void:
	await get_tree().create_timer(0.5).timeout
	var spot: Vector3 = arena.ships.values()[0].global_position + Vector3(0, 150, 0)   # a ship starts here: nothing burns
	for s in arena.ships.values():
		arena.ships.erase(s.ship_id)
		s.queue_free()
	arena.crew.clear()
	BotBoard.ANY = true
	a = arena.ships[arena.spawn_design(0, names[0], spot, 0.0, 0)]
	b = arena.ships[arena.spawn_design(1, names[1], spot + Vector3(0, 0, -140), 0.0, 1)]
	for i in b.types.size():
		if Defs.family(b.types[i]) in ["thruster", "shield"] or Defs.MODULES[b.types[i]].has("weapon"):
			b.damage_module(i, b.hp[i], 0.0, arena)
	b.drones_down = PackedStringArray(b.seats())
	b.set_meta("bots_gone", true)
	if "--board-ear" in OS.get_cmdline_user_args():   # in a window, SFX_LOG=1: what the boarded crew hears
		arena.set_meta("snd_mine", b.ship_id)


func _say(what: String) -> void:
	if not said.has(what):
		said[what] = t
		print("FLY %5.1f s: %s" % [t, what])


func _physics_process(delta: float) -> void:
	if a == null or b == null:
		return
	t += delta
	if is_instance_valid(b) and b.alive:
		for i in b.types.size():   # shots must not end it: only the boarder's own hands
			if b.hp[i] > 0.0 and b.team == 1 and not said.has("boarder in the cockpit"):
				b.hp[i] = b.max_hp[i]
	for i in a.types.size():   # its own ship's shots would hit its boarder
		if Defs.MODULES[a.types[i]].has("weapon"):
			a.store[i] = 0.0
	for id in arena.crew:
		var c: Dictionary = arena.crew[id]
		if not c.has("bot") or float(c.dead) > 0.0:
			continue
		if c.has("pod"):
			_say("pod flies")
		if c.get("eva", false):
			_say("outside in its suit")
		if c.walk == b.ship_id and arena.avatar_pos.has(id):
			_say("aboard")
			if ShipInterior.tile_of(arena.avatar_pos[id][1]) == ShipInterior.seat_tile(b, "helm"):
				_say("boarder in the cockpit")
			if mode == "home" and arena.bot_minds[id].aboard > 3.0 and arena.bot_minds[id].leave == "":
				arena.bot_minds[id].leave = "test"
	if a.bot_out.has("gun1"):
		_say("gunner on its feet" if not said.has("outside in its suit") else "back aboard its own ship")
	var done := false
	var ok := false
	if mode == "take" and b.team == 0:
		_say("ship taken")
		done = true
		ok = b.alive and not b.drones_down.has("helm") and a.drones_down.has("gun1")
	elif mode == "home" and said.has("back aboard its own ship") and a.bot_out.is_empty():
		_say("at its gun again")
		done = true
		ok = arena.bot_at(a, "gun1")
	if done or t > 200.0 or not a.alive or not b.alive:
		print("FLY %s" % ("PASS" if ok else "FAIL after %.0f s: %s | crew %s minds %s" % [t, said, arena.crew, arena.bot_minds]))
		get_tree().quit(0 if ok else 1)
		set_physics_process(false)
