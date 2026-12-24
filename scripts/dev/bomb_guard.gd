extends Node
## Bombs and the bomb ward on screen (vision, 23 Dec): INCOMING names the bomb,
## the ward's icon says ready or how far back it is, a stopped bomb reads BOMB
## STOPPED on both sides, a second one gets through. Needs a display (xvfb):
##   --offline --scenario=1 --test-mode --no-loading --my-ship="Ward Ranger" --enemy-ship="Ward Ranger" --bomb-guard[=DIR]
## Real bombs fly at both ships.

var arena: Node
var dir := ""
var ctl: Node


func _ready() -> void:
	await get_tree().create_timer(3.0).timeout
	ctl = arena.controller
	var me: Node = arena.ships.get(int(arena.crew[multiplayer.get_unique_id()].ship))
	var foe: Node = arena.ships.get(arena._nearest_enemy(me.team, me.global_position))
	me.target_id = foe.ship_id
	for s in [me, foe]:
		s.set_meta("tutorial_safe", true)
	_place(me, foe)
	await _frames(20)
	var bar: Node = ctl.ship_bar
	var at := _row(bar)
	if at < 0:
		return _end("no BOMB WARD in the ship bar of the %s: %s" % [me.design_name, bar._sys.map(func(g): return g.name)])
	bar._fake = "sys:%d" % at
	for s in [me, foe]:   # both sides of the same event
		var mine: bool = s == me
		if _words(bar) != "READY: stops a fire or breach bomb" or ShipSystems.ward_state(me)[0] != 1:
			return _end("a charged ward says '%s'" % _words(bar))
		_place(me, foe)
		await _frames(2)
		_throw("firebomb", foe if mine else me, s)
		var said := ""
		var got := false
		for _i in 400:
			_place(me, foe)
			await _frames(1)
			if ctl._fx.incoming_text() != "":
				if said == "":
					await _frames(4)
					_shot("incoming")
				said = ctl._fx.incoming_text()
				# The keys that get you out of its way now (vision, 24 Dec).
				if mine and not ctl._incoming.text.ends_with("\n[A] or [D]  " + ("break sideways" if me.helm_mode == "lock" else "turn away")) and ctl._incoming.text.begins_with("INCOMING  1 Fire bomb"):
					return _end("a bomb comes, helm '%s', and the plate reads '%s'" % [me.helm_mode, ctl._incoming.text])
			if [me, foe].any(func(q): return q.seats().any(func(z): return q.seat_full_charge(z) < 0.0)):
				return _end("a gun's charge reads below 0 %")
			if _plate(s).has("BOMB STOPPED"):
				got = true
				break
		if not got:
			return _end("%s: no BOMB STOPPED, the plate says %s" % ["my ship" if mine else "the target", _plate(s)])
		if mine and not said.begins_with("INCOMING  1 Fire bomb "):
			return _end("the warning line reads '%s'" % said)
		if ShipSystems.ward_state(s)[0] != 0 or ShipSystems.ward_state(s)[2] < 10:
			return _end("the ward stopped one and is still ready: %s" % [ShipSystems.ward_state(s)])
		if not s.fires.is_empty():
			return _end("a fire from a stopped bomb: %s on %s" % [s.fires, s.design_name])
		await _frames(8)
		_shot("stopped_%s" % ("own" if mine else "target"))
		if mine:
			await get_tree().create_timer(5.0).timeout
			var w := _words(bar)
			var left: int = ShipSystems.ward_state(me)[2]
			if w != "BACK IN %d s" % left:
				return _end("coming back, and the plate says '%s'" % w)
			_shot("back")
			# While it is away a bomb gets through.
			_throw("breachbomb", foe, me)
			for _i in 400:
				_place(me, foe)
				await _frames(1)
				if not me.breaches.is_empty():
					break
			if me.breaches.is_empty() or not _plate(me).has("HULL BREACH"):
				return _end("the second bomb: breaches %s, plate %s" % [me.breaches, _plate(me)])
			me.breaches = {}
			for _i in 900:
				_place(me, foe)
				await _frames(1)
				if ShipSystems.ward_state(me)[0] == 1:
					break
	# Out of bombs, should they get a magazine: never SHELLS.
	for t in ["firebomb", "breachbomb"]:
		if Supply.kind(t) == "ammo" and Supply.store_word(t) != "bombs":
			return _end("%s runs out of %s" % [t, Supply.store_word(t)])
	print("BOMB GUARD PASS")
	get_tree().quit(0)


func _row(bar: Node) -> int:
	for i in bar._sys.size():
		if bar._sys[i].key == "ward" and bar._sys[i].name == "BOMB WARD":
			return i
	return -1


func _words(bar: Node) -> String:
	for l in bar._sys_lines(bar._sys[_row(bar)]):
		if str(l[0]).contains("READY") or str(l[0]).contains("BACK IN"):
			return l[0]
	return ""


func _plate(s: Node) -> Array:
	return ctl.hit_words._rows.get(s.ship_id, []).map(func(r): return r[0])


## Side by side and still, shields down so nothing else is in the way.
func _place(me: Node, foe: Node) -> void:
	foe.global_position = me.global_position - me.global_basis.z * 150.0
	for s in [me, foe]:
		s.velocity = Vector3.ZERO
		for i in s.types.size():   # only the thrown bombs fly: a cannon's own fire once read as the bomb's
			if DesignLib.is_weapon(s.types[i]):
				s.cooldown[i] = 9.0


func _throw(what: String, by: Node, on: Node) -> void:
	var d: Vector3 = (on.global_position - by.global_position).normalized()
	arena.fire(by, what, by.global_position + d * (by.radius + 4.0), d * Clarity.speed(Defs.WEAPONS[what]), "gun1")


func _shot(name_: String) -> void:
	if dir != "":
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, name_])


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().physics_frame
		await get_tree().process_frame


func _end(why: String) -> void:
	print("BOMB GUARD FAIL: ", why)
	get_tree().quit(1)
