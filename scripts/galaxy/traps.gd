class_name Traps
extends Node
## Antimatter traps (vision 23 Dec): a knot of antimatter held by old magnets.
## Shot at, it blasts everything round it. A tractor beam tows it: whoever
## shoots it then decides who dies. Someone in a suit can empty it by hand,
## PIECES pieces, PIECE_TIME s each; an empty one no longer explodes.
## The host owns the state; f.pos of the feature IS its place, on every
## machine, so map, hazards and labels follow by themselves.

const PIECES := 4
const PIECE_TIME := 5.0
const REACH := 5.0          # m from its surface, in a suit
const COAST := 10.0         # s until a trap that was let go stands still
const TOW_CRUISE := true    # a ship may cruise with one (plain cruise, no pulse)
const TOW_MASS := 40.0      # against a ship's cells, for the pull on the ship
const EMPTY_LABEL := "EMPTY TRAP · harmless"
const TRAP_LABEL := "ANTIMATTER TRAP · do not shoot, tow it or empty it by hand"

var ph: Node                 # Phenomena
var state: Dictionary = {}   # "sys:i" -> {left, dead (time it comes back, 0 = there), home, vel, tow}
var _since: Dictionary = {}  # peer -> [key, s held]
var _sync_t := 0.0


func _init(p: Node = null) -> void:
	ph = p
	name = "Traps"


static func key(sys: int, i: int) -> String:
	return "%d:%d" % [sys, i]


func feature(k: String) -> Dictionary:
	var p := k.split(":")
	return ph.galaxy.system(int(p[0])).features[int(p[1])]


func world(k: String) -> Vector3:
	return ph.galaxy.system(int(k.split(":")[0])).offset + feature(k).pos


func setup() -> void:
	state.clear()
	for s in ph.galaxy.data.systems:
		for i in s.features.size():
			if str(s.features[i].kind) == "antimatter":
				state[key(s.id, i)] = {"left": PIECES, "dead": 0.0, "home": s.features[i].pos, "vel": Vector3.ZERO, "tow": 0}


	if not state.is_empty() and is_inside_tree() and not multiplayer.is_server():
		_ask.rpc_id(1)   # joined late: some may have been moved or emptied
	if "--trap-lan" in OS.get_cmdline_user_args():
		_lan_test()


## Dev (tools/trap_lan.sh): the host moves and empties one before and after a
## friend joins; both print what they have.
func _lan_test() -> void:
	var k: String = state.keys()[0] if not state.is_empty() else ""
	if k == "":
		print("[trap] none")
		return
	for n in 40:
		await get_tree().create_timer(1.0).timeout
		if multiplayer.is_server():
			var friends := multiplayer.get_peers().size()
			if n == 1 or (friends > 0 and not has_meta("again")):
				if friends > 0:
					set_meta("again", true)
					await get_tree().create_timer(12.0).timeout   # the friend has built the map
				state[k].left = left(k) - 1
				tow(k, Vector3(40, 0, 0))
				_send(k)
		print("[trap] %s left %d at %s" % [k, left(k), (feature(k).pos as Vector3).snapped(Vector3.ONE)])


func there(k: String) -> bool:
	return state.has(k) and float(state[k].dead) <= 0.0


func left(k: String) -> int:
	return int(state[k].left) if there(k) else 0


## Nearest trap to a world point: [key, m to its surface] or [].
func near(pos: Vector3, sys: int, reach: float) -> Array:
	var best: Array = []
	for k in state:
		if int((k as String).split(":")[0]) != sys or not there(k):
			continue
		var d: float = pos.distance_to(world(k)) - float(feature(k).radius)
		if d <= reach and (best.is_empty() or d < float(best[1])):
			best = [k, d]
	return best


## The nearest one a beam from `from` along dir touches: [key, m along] or [].
func on_ray(from: Vector3, dir: Vector3, length: float, sys: int) -> Array:
	var best: Array = []
	for k in state:
		if int((k as String).split(":")[0]) != sys or not there(k):
			continue
		var to: Vector3 = world(k) - from
		var t := to.dot(dir)
		var r: float = feature(k).radius
		if t < 0.0 or t - r > length or (from + dir * t).distance_to(world(k)) > r + 8.0:
			continue
		if best.is_empty() or t - r < float(best[1]):
			best = [k, t - r]
	return best


# --- Host ------------------------------------------------------------------------

func step(delta: float, now: float) -> void:
	var moved: Array = []
	for k in state:
		var t: Dictionary = state[k]
		if float(t.dead) > 0.0:
			if now >= float(t.dead):
				t.dead = 0.0
				t.left = PIECES
				t.vel = Vector3.ZERO
				_put(k, t.home)
				_send(k)
			continue
		var held: bool = int(t.tow) > 0
		t.tow = maxi(0, int(t.tow) - 1)   # the tractor renews it every frame
		if (t.vel as Vector3).length() < 0.05:
			continue
		if not held:
			t.vel = (t.vel as Vector3).move_toward(Vector3.ZERO, maxf(2.0, (t.vel as Vector3).length() / COAST * 6.0) * delta)
		_put(k, (feature(k).pos as Vector3) + (t.vel as Vector3) * delta)
		moved.append(k)
	_sync_t -= delta
	if _sync_t <= 0.0 and not moved.is_empty():
		_sync_t = 0.1
		for k in moved:
			_place.rpc(k, feature(k).pos)


## The tractor holds it: this is its speed now.
func tow(k: String, vel: Vector3) -> void:
	state[k].vel = vel
	state[k].tow = 3


## It went off (or was used up).
func gone(k: String, until: float) -> void:
	state[k].dead = until
	state[k].tow = 0
	_send(k)


## Someone in a suit holds USE beside it. Called about once a second; true
## when a piece came out.
func take(peer: int, k: String, c: Dictionary, dt: float) -> bool:
	var item: Dictionary = c.get("item", {})
	if left(k) <= 0 or (not item.is_empty() and item.get("kind", "") != "antimatter") \
			or float(item.get("n", 0.0)) >= Items.per_hand("antimatter") * Defs.CARRY_LOADS:
		return false
	var h: Array = _since.get(peer, ["", 0.0])
	h = [k, (float(h[1]) if h[0] == k else 0.0) + dt]
	_since[peer] = h
	if float(h[1]) < PIECE_TIME - 0.01:
		return false
	_since.erase(peer)
	state[k].left = left(k) - 1
	c["item"] = {"kind": "antimatter", "n": float(item.get("n", 0.0)) + 1.0, "ship": 0, "from": -1}
	_send(k)
	return true


func let_go(peer: int) -> void:
	_since.erase(peer)


@rpc("any_peer", "reliable")
func _ask() -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	for k in state:
		_state.rpc_id(peer, k, int(state[k].left), float(state[k].dead), feature(k).pos)


func _send(k: String) -> void:
	_state.rpc(k, int(state[k].left), float(state[k].dead), feature(k).pos)


@rpc("authority", "call_remote", "reliable")
func _state(k: String, n: int, dead: float, pos: Vector3) -> void:
	if state.has(k):
		state[k].left = n
		state[k].dead = dead
		_put(k, pos)


@rpc("authority", "call_remote", "unreliable_ordered")
func _place(k: String, pos: Vector3) -> void:
	if state.has(k):
		_put(k, pos)


func _put(k: String, pos: Vector3) -> void:
	feature(k)["pos"] = pos
	ph.move_body(k, pos)


## Every machine: its picture (galaxy.gd's moving nodes call this).
func dress(node: Node3D, k: String) -> void:
	if not state.has(k):
		return
	node.visible = there(k)
	var empty := left(k) <= 0
	if node.get_meta("empty", false) == empty:
		return
	node.set_meta("empty", empty)
	for ch in node.get_children():
		if ch is Label3D:
			ch.text = EMPTY_LABEL if empty else TRAP_LABEL
		elif ch is GeometryInstance3D:
			ch.visible = not empty or ch.has_meta("frame")
