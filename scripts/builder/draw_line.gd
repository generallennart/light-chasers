class_name DrawLine
extends Node
## Two to four of one team draw one ship, live (specs/draw-together-plan.md,
## step 3). A child of the arena on every peer, under the same name.
## The one whose drawing it is (the owner) keeps the table: steps go in there one
## after the other and the answer goes to everybody, so all end with the same
## ship. The host only passes on who draws what in which team, and lays no skin.
## Nothing is laid out while nobody has joined: drawing alone costs nothing.
## What it looks like: DrawAlong, which also holds the switch.
##   of(arena).offer(builder)     my drawing can be joined
##   of(arena).join(owner, builder)
##   of(arena).leave()            I go on alone with what is on my grid
##   of(arena).go_alone()         the button: the same, and nobody joins again
##   opened(builder), closed()    the builder over the match comes and goes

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
var hands := {}                     # peer -> [ms, cell or null, deck, part or "", turn]
var flashes: Array = []             # [until ms, peer, anchor, size, stands (false = taken out)]
var _mine := {}                     # anchors of what I set at this table
var _hand_sent: Array = []
var _hand_t := 0.0
var _shut := false                  # "Alone" was pressed: not offered until the builder opens anew
var _said_name := ""
var _look := []                     # the owner's name and paint as last told to the others
var _spread_t := 0.0

const HAND_EVERY := 0.1             # s
const HAND_GONE := 4000             # ms without word: the hand is off the grid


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
	_tell_host()


## The builder over the match opens: my drawing can be joined from now on.
func opened(b: Node) -> void:
	builder = b
	_shut = false
	if owner_id == 0:
		offer(b)


## It closes, by me or by an attack. My own table stays while others are at it;
## at another's I have gone, with my copy.
func closed() -> void:
	if owner_id == me() and members.size() > 1:
		return
	leave()


func go_alone() -> void:
	_shut = true
	leave()
	told.emit("You draw alone now. The ship on your grid is yours.")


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
	_wipe()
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
	_wipe()
	owner_id = 0
	members = []
	_desk = null
	_table = null
	_wait_whole = false
	changed.emit()


func _wipe() -> void:
	_waits.clear()
	hands.clear()
	flashes.clear()
	_mine.clear()
	_hand_sent = []


## Is my builder on the screen?
func _shown() -> bool:
	return is_instance_valid(builder) and builder.in_match != null and builder.in_match.is_open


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
	if not _all.is_empty():   # whoever came into the match since
		_spread_t += delta
		if _spread_t > SUM_EVERY:
			_spread_t = 0.0
			_spread()
	if owner_id == 0 or not is_instance_valid(builder):
		return
	if owner_id == me() and builder.design_name != _said_name:
		_tell_host()
	if _desk == null:
		return
	while not _waits.is_empty() and _desk != null and not builder.part_move.on():
		_hear(_waits.pop_front())
	_flush()
	if owner_id == 0 or _desk == null:   # another ship on my grid: I have left
		return
	_show_hand(delta)
	if _table != null and _look != [builder.design_name, builder.paint]:
		_look = [builder.design_name, builder.paint.duplicate()]
		for p in members:
			if p != me():
				_say.rpc_id(p, "look", _look)
	for p in members:
		_name(p)
	_sum_t += delta
	if _table != null and _sum_t > SUM_EVERY:
		_sum_t = 0.0
		var s := DrawSteps.sum(_table.d)
		for p in members:
			if p != me():
				_say.rpc_id(p, "sum", [_table.seq, s])


var _waits := []   # steps heard while a part hung on my mouse


## What I did since the last look goes to the table. Whatever tool made it:
## the grid before and after are compared.
func _flush() -> void:
	if builder._rev == _rev or builder.part_move.on():   # a part hangs on the mouse: told once it stands
		return
	_rev = builder._rev
	if builder._ship_no != _ship_no:   # New, Load, Paste: another ship altogether
		_ship_no = builder._ship_no
		if owner_id == me():
			_table = DrawSteps.Table.new(_five(), _settle)
			_desk = DrawSteps.Desk.new(me(), _table.d, 0, _settle)
			for p in members:
				if p != me():
					_whole(p, true)
			_mine.clear()
		else:
			leave()
			told.emit("You draw alone now. The ship on your grid is yours.")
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
		var o := members.filter(func(p): return p != me())
		told.emit("%s has built there since, that stays. %s" % [_name(o[0]) if o.size() == 1 else "Somebody",
			"Nothing else of yours to take back." if step.is_empty() else "Your step before it is taken back."])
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


## anew = another ship than before: it comes with its paint and its origin.
func _whole(to: int, anew := false) -> void:
	_say.rpc_id(to, "whole", [DrawSteps.copy(_table.d), _table.seq, builder.design_name, members, DesignLib.to_code(builder._design()) if anew else ""])


func _hear(r: Dictionary) -> void:
	if _desk == null:
		return
	if builder.part_move.on():   # waits, as on a slow line, until mine is let go
		_waits.append(r)
		return
	_flush()   # what I did in this very frame counts as done before
	if _desk == null:
		return
	_mark(r)
	var no := _desk.hear(r)
	if _desk.lost:
		if not _wait_whole:
			_wait_whole = true
			_ask.rpc_id(owner_id, "whole", [])
		return
	if not no.is_empty():
		var part = no.get("part")
		var first := members.filter(func(p): return p != me())
		told.emit("%s was first here%s." % [_name(first[0]) if first.size() == 1 else "Somebody", ": " + builder._pname(part[0]) if part != null else ""])
	_show()


## What a step of another did, for one second on the grid; and a word when they
## took out a part of mine.
func _mark(r: Dictionary) -> void:
	if not r.ok:
		return
	var out := []
	for p: Vector3i in r.done[DrawSteps.CELLS]:
		var was = r.done[DrawSteps.CELLS][p][0]
		var now = r.done[DrawSteps.CELLS][p][1]
		if r.by == me():
			if now != null:
				_mine[p] = true
			else:
				_mine.erase(p)
			continue
		var e: Array = was if now == null else now
		if was != null and _mine.erase(p) and (now == null or now[0] != was[0]):
			out.append("corridor" if was[0] == "hull" else builder._pname(was[0]))
		flashes.append([Time.get_ticks_msec() + int(DrawAlong.FLASH * 1000.0), r.by, p, DesignLib.footprint(e[0], e[3]), now != null])
	if not out.is_empty():
		told.emit("%s took out your %s%s." % [_name(r.by), out[0], "" if out.size() == 1 else " and %d more" % (out.size() - 1)])


# --- The hands --------------------------------------------------------------------

func _show_hand(delta: float) -> void:
	_hand_t += delta
	if _hand_t < HAND_EVERY:
		return
	_hand_t = 0.0
	var now := Time.get_ticks_msec()
	flashes = flashes.filter(func(f): return f[0] > now)
	for p in hands.keys():
		if now - hands[p][0] > HAND_GONE or not p in members:
			hands.erase(p)
			builder._ed_dirty = true
	if not flashes.is_empty():
		builder._ed_dirty = true
	var h := [null, builder.layer, "", 0]
	if _shown() and builder._hover_ok and builder.view_axis == 0:
		h = [builder._hover, builder.layer, "" if builder._hand_empty or builder.door_mode else builder.tool, builder.rot]
	if h == _hand_sent and Engine.get_process_frames() % 20 != 0:
		return
	_hand_sent = h
	for p in members:
		if p != me() and p in multiplayer.get_peers():
			_hand.rpc_id(p, h)


@rpc("any_peer", "unreliable_ordered")
func _hand(h: Array) -> void:
	var from := multiplayer.get_remote_sender_id()
	if not from in members or not is_instance_valid(builder) or h.size() != 4 or not (h[0] == null or h[0] is Vector3i) \
			or not (h[2] is String) or h[2] != "" and not Defs.MODULES.has(h[2]):
		return
	hands[from] = [Time.get_ticks_msec(), h[0], int(h[1]), h[2], int(h[3])]
	builder._ed_dirty = true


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
	if owner_id != me() or _team(from) != _team(me()) or (_table == null and what != "join"):
		if what in ["join", "step", "whole"]:
			_say.rpc_id(from, "end", [])
		return
	match what:
		"join":
			if not from in members:
				if members.size() >= MOST:
					_say.rpc_id(from, "end", [])
					return
				if _table == null:   # the first to join: only now is a table laid
					_begin(DrawSteps.copy(_five()), 0)
					_table = DrawSteps.Table.new(_desk.truth, _settle)
				_flush()
				members.append(from)
				told.emit("%s draws along on your ship." % _name(from))
			_whole(from, true)
			_say_who()
		"whole":
			if from in members:
				_whole(from)
		"step":
			if from in members and a.size() == 2:
				_flush()
				_answer(_table.take(from, int(a[0]), a[1]))
		"ordered":
			if from in members:
				_tell_ordered(from)
		"leave":
			_drop(from)


func _drop(peer: int) -> void:
	if peer in members and owner_id == me() and peer != me():
		members.erase(peer)
		hands.erase(peer)
		_say_who()
		if members.size() == 1:
			told.emit("%s has gone. You draw alone now." % _name(peer))
			_desk = null
			_table = null
			_wipe()
			if not _shown() and builder.in_match != null and DrawAlong.on():
				leave()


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
			if a[4] != "":
				var got := DesignLib.read_code(a[4])
				if got[1] == "":
					builder.take_ship(got[0])
					told.emit("You draw along on %s's %s." % [_name(from), a[2]])
				hands.clear()
				_mine.clear()
			_dress(a[2], {})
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
		"look":
			_dress(a[0], a[1])
		"ordered":
			if a[0] != me():
				told.emit("%s has ordered this ship. Your team's store paid." % _name(a[0]))
		"end":
			told.emit("%s draws alone now. The ship on your grid is your own copy." % _name(from))
			_alone()


## The owner's name for the ship, and its paint.
func _dress(ship: String, paint: Dictionary) -> void:
	if builder.design_name != ship:
		builder.design_name = ship
		if builder._name_edit:
			builder._name_edit.text = ship
	for k in ["shade", "pattern"]:
		if paint.has(k) and builder.paint[k] != int(paint[k]):
			builder._set_paint(k, int(paint[k]))
			_rev = builder._rev   # no step of mine
	builder._ed_dirty = true


## My order of this ship is taken: the others hear it, or they order it again.
func ordered() -> void:
	if owner_id == me():
		_tell_ordered(me())
	else:
		_ask.rpc_id(owner_id, "ordered", [])


func _tell_ordered(who: int) -> void:
	for p in members:
		if p != me():
			_say.rpc_id(p, "ordered", [who])
	if who != me():
		told.emit("%s has ordered this ship. Your team's store paid." % _name(who))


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
	_said_name = builder.design_name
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


## [owner, name of the ship, names of all who draw it] for the yard's page: what
## I could join, never my own nor one that is full.
func to_join() -> Array:
	var out := []
	for o in drawings:
		var who: Array = drawings[o][1]
		if o != me() and not me() in who and who.size() < MOST and o in multiplayer.get_peers():
			out.append([o, drawings[o][0], who.map(func(p): return _name(p))])
	return out


@rpc("authority", "call_local", "reliable")
func _list(mine: Dictionary) -> void:
	if mine == drawings:
		return
	drawings = mine
	changed.emit()
