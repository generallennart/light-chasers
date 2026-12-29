class_name DrawLine
extends Node
## Two to four of one team draw one ship, live (specs/draw-together-plan.md,
## step 3). A child of the arena on every peer, under the same name.
## The one whose drawing it is (the owner) keeps the table: steps go in there one
## after the other and the answer goes to everybody, so all end with the same
## ship. The host only passes on who draws what in which team, and lays no skin.
## Not switched on: no button leads here yet.
##   of(arena).offer(builder)     my drawing can be joined
##   of(arena).join(owner, builder)
##   of(arena).leave()            I go on alone with what is on my grid

signal changed                      # who draws, who is in
signal told(text: String)

const MOST := 4
const SUM_EVERY := 3.0              # s, the owner's number of the whole ship
const FIVE := 5

var arena: Node
var drawings := {}                  # my team's: owner -> [name, [peers in it]]
var builder: Node
var owner_id := 0                   # whose table I am at, 0 = I draw alone
var members: Array = []             # everybody at this table, the owner first
var late := 0.0                     # dev: this much delay on every message I get
var _desk: DrawSteps.Desk
var _table: DrawSteps.Table
var _lay: Node                      # a builder without a screen: lays skin and doors
var _rev := -1
var _ship_no := -1
var _wait_whole := false
var _sum_t := 0.0
var _all := {}                      # host: owner -> [name, peers, team]
var _lag: Array = []                # dev: [when, call]


static func of(a: Node) -> DrawLine:
	return a.get_node("DrawLine")


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_gone)


func _exit_tree() -> void:
	if _lay:
		_lay.free()


func me() -> int:
	return multiplayer.get_unique_id()


func shared() -> bool:
	return owner_id != 0 and members.size() > 1


func _team(peer: int) -> int:
	return int(arena.crew.get(peer, {}).get("team", -1))


# --- Beginning and ending -----------------------------------------------------

func offer(b: Node) -> void:
	builder = b
	owner_id = me()
	members = [me()]
	_begin(DrawSteps.copy(_five()), 0)
	_table = DrawSteps.Table.new(_desk.truth, _settle)
	_tell_host()


func join(from: int, b: Node) -> void:
	builder = b
	owner_id = from
	members = [from, me()]
	_desk = null
	_wait_whole = true
	_ask.rpc_id(from, "join", [])


## I go on alone. The owner leaving ends the table; each keeps the ship as it is.
func leave() -> void:
	if owner_id == 0:
		return
	if owner_id == me():
		for p in members:
			if p != me():
				_say.rpc_id(p, "end", [])
		owner_id = 0
		_tell_host()
	else:
		if owner_id in multiplayer.get_peers():
			_ask.rpc_id(owner_id, "leave", [])
		owner_id = 0
	_alone()


func _alone() -> void:
	owner_id = 0
	members = []
	_desk = null
	_table = null
	_wait_whole = false
	changed.emit()


func _begin(d: Array, seq: int) -> void:
	_desk = DrawSteps.Desk.new(me(), d, seq, _settle)
	_wait_whole = false
	_rev = builder._rev
	_ship_no = builder._ship_no
	changed.emit()


# --- My own grid ----------------------------------------------------------------

func _five() -> Array:
	return builder._state().slice(0, FIVE)


## Skin and doors on a drawing, in place, without touching my grid.
func _settle(d: Array) -> void:
	if _lay == null:
		_lay = load("res://scripts/builder/ship_builder.gd").new()
	_lay.auto_skin = builder.auto_skin
	_lay.auto_doors = builder.auto_doors
	_lay.cells = d[0]
	_lay._auto = d[1]
	_lay._suppressed = d[2]
	_lay.doors = d[3]
	_lay._door_off = d[4]
	_lay._rebuild_owner()
	_lay._reskin()
	var got: Array = _lay._state()
	for i in FIVE:
		d[i] = got[i]


func _process(delta: float) -> void:
	while not _lag.is_empty() and Time.get_ticks_msec() >= _lag[0][0]:
		(_lag.pop_front()[1] as Callable).call()
	if owner_id == 0 or _desk == null or not is_instance_valid(builder):
		return
	_flush()
	for p in members:
		_name(p)
	_sum_t += delta
	if _table != null and _sum_t > SUM_EVERY:
		_sum_t = 0.0
		var s := DrawSteps.sum(_table.d)
		for p in members:
			if p != me():
				_say.rpc_id(p, "sum", [_table.seq, s])


## What I did since the last look goes to the table. Whatever tool made it:
## the grid before and after are compared.
func _flush() -> void:
	if builder._rev == _rev:
		return
	_rev = builder._rev
	if builder._ship_no != _ship_no:   # New, Load, Paste: another ship altogether
		_ship_no = builder._ship_no
		if owner_id == me():
			_table = DrawSteps.Table.new(_five(), _settle)
			_desk = DrawSteps.Desk.new(me(), _table.d, 0, _settle)
			for p in members:
				if p != me():
					_whole(p)
		else:
			leave()
		return
	_send(_desk.changed(_desk.view, _five(), "", builder._acts))


func _send(step: Array) -> void:
	if step.is_empty():
		return
	if _table != null:
		_answer(_table.take(me(), step[0], step[1]))
	else:
		_ask.rpc_id(owner_id, "step", step)


## Ctrl+Z and Ctrl+Y at a shared table: my own last step, never another's.
func undo(again := false) -> void:
	if _desk == null:
		return
	_flush()
	var blocked := []
	var step: Array = _desk.take_back(blocked, again)
	if not blocked.is_empty():
		told.emit("Somebody has built there since: your step stays as it is.")
	if not step.is_empty():
		_show()
		_send(step)


## The desk's view on my grid; nothing moves when it stands there already.
func _show() -> void:
	if DrawSteps.sum(_desk.view) != DrawSteps.sum(_five()):
		builder.take_shared(DrawSteps.copy(_desk.view))
	_rev = builder._rev


# --- The owner's table ------------------------------------------------------------

func _answer(r: Dictionary) -> void:
	for p in members:
		if p != me() and (r.ok or p == r.by):
			_say.rpc_id(p, "answer", [r])
	if r.ok or r.by == me():
		_hear(r)


func _whole(to: int) -> void:
	_say.rpc_id(to, "whole", [DrawSteps.copy(_table.d), _table.seq, builder.design_name, members])


func _hear(r: Dictionary) -> void:
	if _desk == null:
		return
	_flush()   # what I did in this very frame counts as done before
	var no := _desk.hear(r)
	if _desk.lost:
		if not _wait_whole:
			_wait_whole = true
			_ask.rpc_id(owner_id, "whole", [])
		return
	if not no.is_empty():
		var part = no.get("part")
		told.emit("%s was first here%s." % [_name(owner_id) if members.size() < 3 or r.by != me() else "Somebody", ": " + builder._pname(part[0]) if part != null else ""])
	_show()


var _names := {}   # as long as we draw: whoever is gone is no longer in the list


func _name(peer: int) -> String:
	if Net.players.has(peer):
		_names[peer] = str(Net.players[peer])
	return _names.get(peer, "Your teammate")


## To the owner.
@rpc("any_peer", "reliable")
func _ask(what: String, a: Array) -> void:
	var from := multiplayer.get_remote_sender_id()
	_later(func(): _asked(from, what, a))


func _asked(from: int, what: String, a: Array) -> void:
	if owner_id != me() or _table == null or _team(from) != _team(me()):
		if what in ["join", "step", "whole"]:
			_say.rpc_id(from, "end", [])
		return
	match what:
		"join":
			if not from in members:
				if members.size() >= MOST:
					_say.rpc_id(from, "end", [])
					return
				_flush()
				members.append(from)
			_whole(from)
			_say_who()
		"whole":
			if from in members:
				_whole(from)
		"step":
			if from in members and a.size() == 2:
				_flush()
				_answer(_table.take(from, int(a[0]), a[1]))
		"leave":
			_drop(from)


func _drop(peer: int) -> void:
	if peer in members and owner_id == me() and peer != me():
		members.erase(peer)
		_say_who()


func _say_who() -> void:
	for p in members:
		if p != me():
			_say.rpc_id(p, "who", [members])
	_tell_host()
	changed.emit()


## From the owner.
@rpc("any_peer", "reliable")
func _say(what: String, a: Array) -> void:
	var from := multiplayer.get_remote_sender_id()
	_later(func(): _said(from, what, a))


func _said(from: int, what: String, a: Array) -> void:
	if from != owner_id or owner_id == me():
		return
	match what:
		"whole":
			members = a[3]
			if builder.design_name != a[2] or _desk == null:
				builder.design_name = a[2]
				if builder._name_edit:
					builder._name_edit.text = a[2]
			_desk = DrawSteps.Desk.new(me(), a[0], a[1], _settle)
			_ship_no = builder._ship_no
			_wait_whole = false
			_show()
			changed.emit()
		"answer":
			_hear(a[0])
		"sum":
			if _desk != null and _desk.seq == a[0] and DrawSteps.sum(_desk.truth) != a[1] and not _wait_whole:
				_wait_whole = true
				_ask.rpc_id(owner_id, "whole", [])
		"who":
			members = a[0]
			changed.emit()
		"end":
			told.emit("%s draws alone now. The ship on your grid is your own copy." % _name(from))
			_alone()


func _later(f: Callable) -> void:
	if late > 0.0:
		_lag.append([Time.get_ticks_msec() + int(late * 1000.0), f])
	else:
		f.call()


func _gone(peer: int) -> void:
	if owner_id == me():
		_drop(peer)
	elif peer == owner_id:
		told.emit("%s is gone. The ship on your grid is your own copy." % _name(peer))
		_alone()
	if multiplayer.is_server() and _all.erase(peer):
		_spread()


# --- Who draws what: the host tells the team -----------------------------------

func _tell_host() -> void:
	_drawing.rpc_id(1, builder.design_name if owner_id == me() else "", members)


@rpc("any_peer", "call_local", "reliable")
func _drawing(ship: String, who: Array) -> void:
	if not multiplayer.is_server():
		return
	var from := multiplayer.get_remote_sender_id()
	from = 1 if from == 0 else from
	if ship == "":
		_all.erase(from)
	else:
		_all[from] = [ship.left(40), who.slice(0, MOST), _team(from)]
	_spread()


func _spread() -> void:
	for p in [1] + Array(multiplayer.get_peers()):
		var mine := {}
		for o in _all:
			if _all[o][2] == _team(p):
				mine[o] = [_all[o][0], _all[o][1]]
		_list.rpc_id(p, mine)


@rpc("authority", "call_local", "reliable")
func _list(mine: Dictionary) -> void:
	drawings = mine
	changed.emit()
