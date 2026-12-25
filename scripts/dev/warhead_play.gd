extends Node
## Dev: a fight in which every large launcher holds an antimatter warhead, for a
## person at the gun or at the other end (--warhead-play).
##   fire it:      --offline --scenario=1 --my-ship=Watchtower --enemy-ship=Redoubt --warhead-play --warhead-gunner
##   be its target: --offline --scenario=1 --my-ship=Redoubt --enemy-ship=Watchtower --warhead-play
## J switches to it, holding fire opens the doors; bots of the own ship fly.
## A new one lies in the launcher AGAIN s after the last has gone.

const AGAIN := 25.0

var arena: Node
var _wait := {}   # ship -> s until its next one


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive:
			continue
		if s.doors_part >= 0 and not s.has_meta("play_said"):
			var by: Array = arena.crew.keys().filter(func(p): return arena.crew[p].ship == id and arena.crew[p].seat == s.seat_of[s.doors_part])
			print("WARHEAD PLAY: %s opens its doors, %s at the gun" % [s.display_name(), "a person" if not by.is_empty() else "a bot"])
			s.set_meta("play_said", true)
		elif s.doors_part < 0:
			s.remove_meta("play_said")
		for i in s.types.size():
			if s.types[i] != Warhead.LAUNCHER or not Warhead.fits(s, i):
				continue
			_wait[id] = _wait.get(id, 3.0) - delta
			if _wait[id] <= 0.0 and Warhead.load_one(s, i):
				_wait[id] = AGAIN
				print("WARHEAD PLAY: one loaded in ", s.display_name(), ", seat ", s.seat_of[i])
				if "--warhead-gunner" in OS.get_cmdline_user_args() and arena.crew.get(1, {}).get("ship", 0) == id:
					arena.request_seat(id, s.seat_of[i])
			break
