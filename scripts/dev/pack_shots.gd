extends "res://scripts/dev/playtest.gd"
## Guard and stills: far enemies on one spot of the screen share one bracket and
## one plate (ShipPack), and the news of a teammate's wreck (Hulk.whose);
## specs/after-fight.md.
## Run: -- --offline --no-loading --test-mode --lab-my-count=4 --lab-enemy-count=4
##   --bots=4 --my-ship=Ranger --enemy-ship=Vanguard --playtest=pack --pack-out=/tmp/x
## Prints "PACK GUARD OK", or the fails.

var _fails := []
var _out := "/tmp/pack"
var _hold := {}   # ship -> its place seen from yours
var _fire := []   # ships that fire at you
var _dark: Node = null   # a ship held in its cloak


func _physics_process(_d: float) -> void:
	for s: Node in _hold.keys():
		if is_instance_valid(s):
			s.global_position = ship().global_position + _hold[s]
			s.velocity = Vector3.ZERO
	if _dark != null:   # it has no cloak of its own, which would end this at once
		_dark.cloak = Cloak.HIDDEN
		_dark.cloak_t = 30.0
	for s: Node in _fire:
		_split().pack._firing[s.ship_id] = Defs.game_time()


func _split() -> Control:
	return ctl()._split


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)


func _still(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s_%s.png" % [_out, name])


## Teams whose shape stands before a name in the main view now.
func _shapes() -> Array:
	if Engine.get_process_frames() - TeamSign._drawn_frame > 1:
		return []
	return TeamSign.drawn.filter(func(d: Array) -> bool: return d[2] == _split() and not _split()._rects[1].intersects(d[1])).map(func(d: Array) -> int: return d[0])


## Names on the screen now: ship id -> words.
func _named() -> Dictionary:
	await RenderingServer.frame_post_draw
	var out := {}
	for id: int in _split().names_said:
		if Engine.get_process_frames() - _split().names_said[id][2] <= 1:
			out[id] = _split().names_said[id][0]
	return out


func _ids(of: Array) -> Array:
	var out: Array = of.map(func(s: Node) -> int: return s.ship_id)
	out.sort()
	return out


## The ships of the one pack now, sorted, [] when there is none.
func _pack() -> Array:
	await RenderingServer.frame_post_draw
	var p: Array = _split().pack.packs
	var out: Array = p[0].ids.duplicate() if p.size() == 1 else []
	out.sort()
	return out


func _run() -> void:
	while ship() == null:
		await get_tree().process_frame
	await frames(20)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack-out="):
			_out = a.trim_prefix("--pack-out=")
	var me: Node = ship()
	var foes := []
	var own := []
	for id in arena.ships:
		var s: Node = arena.ships[id]
		if s != me:
			(own if s.team == me.team else foes).append(s)
	var b: Basis = me.global_basis
	var far := [Vector3(20, 25, -650), Vector3(45, 40, -790), Vector3(-15, 30, -720), Vector3(5, 45, -880)]
	for k in 4:
		_hold[foes[k]] = b * far[k]
	for k in own.size():
		_hold[own[k]] = b * Vector3(-250 - 40 * k, 0, 250)
	await wait(0.2)
	_check((await _pack()).is_empty(), "a pack before the ships have stood together")
	await wait(1.3)
	_check((await _pack()) == _ids(foes), "four ships on one spot are no pack: %s" % [_split().pack.packs])
	var said: Dictionary = await _named()
	_check(str(said.get(foes[0].ship_id, "")).begins_with("4 SHIPS · nearest 6") and said.size() == 1, "the pack is called %s" % [said])
	# Not all of one class: the largest is named, the word its own window uses.
	foes[2].design["class"] = "Juggernaut"
	await wait(0.3)
	said = await _named()
	_check(str(said.get(foes[0].ship_id, "")).begins_with("4 SHIPS, 1 juggernaut · nearest"), "a juggernaut in the pack is not named: %s" % [said])
	_check(foes[2].mark_title().begins_with("Juggernaut "), "its window calls it %s" % foes[2].mark_title())
	await _still("free")
	# Pirates: their leader by its name.
	for s: Node in foes:
		s.team = 8
	foes[2].design["name"] = "Mallet"
	await wait(1.2)
	said = await _named()
	_check(str(said.get(foes[0].ship_id, "")).begins_with("4 SHIPS, 1 Mallet · nearest"), "a pirate group's leader is not named: %s" % [said])
	await _still("pirates")
	# Never a leader you cannot see (vision, 25 Dec): cloaked, then in fog.
	_dark = foes[2]
	await wait(0.8)
	said = await _named()
	_check(not str(said).contains("Mallet") and str(said).contains("3 SHIPS"), "a cloaked Mallet is named: %s" % [said])
	_dark = null
	foes[2].cloak = 0
	foes[2].cloak_t = 0.0
	await wait(1.2)
	said = await _named()
	_check(str(said).contains("1 Mallet"), "out of its cloak the Mallet is not named: %s" % [said])
	_hold[foes[2]] = b * Vector3(-15, 30, -720) * 40.0   # beyond what you can see
	await wait(1.2)
	said = await _named()
	_check(not Clarity.in_sight(me, foes[2]), "28 km away and still in sight: the check is empty")
	_check(not str(said).contains("Mallet"), "a Mallet out of sight is named: %s" % [said])
	_hold[foes[2]] = b * far[2]
	await wait(1.2)
	for s: Node in foes:
		s.team = 1 - int(me.team)
	foes[2].design["name"] = "Vanguard"
	await wait(1.2)
	# T takes the nearest one out of it, and that one has its own name again.
	key(KEY_T, true)
	await wait(0.2)
	key(KEY_T, false)
	await wait(1.5)
	_check(target() == foes[0], "T does not take the nearest ship of a pack")
	_check((await _pack()) == _ids(foes.slice(1)), "your target is still in the pack")
	var plate: Rect2 = _split().names_said[foes[2].ship_id][1]
	_check(not range(21).any(func(k: int) -> bool: return plate.has_point(_split().lock_line[0].lerp(_split().lock_line[1], k / 20.0))), "the line to your target runs through the pack's words")
	await _still("locked")
	me.target_id = 0
	# Fire is counted, the ships are called the same.
	_fire = foes.slice(0, 3)
	await wait(1.5)
	said = await _named()
	_check(str(said.get(foes[0].ship_id, "")).begins_with("4 SHIPS, 1 juggernaut · nearest"), "a juggernaut in the pack is not named: %s" % [said])
	var spot: Dictionary = _split().pack.of(foes[0].ship_id)
	_check(not spot.is_empty() and ShipPack.head(spot) == "3 FIRING AT YOU:  ", "three fire: %s" % [spot])
	await _still("fire")
	key(KEY_TAB, true)
	await wait(0.8)
	said = await _named()
	_check((await _pack()).is_empty() and foes.all(func(s: Node) -> bool: return said.has(s.ship_id)), "with Tab not every ship has its name: %s" % [said])
	await _still("tab")
	key(KEY_TAB, false)
	_fire = []
	await wait(1.5)
	_check((await _pack()) == _ids(foes) and ShipPack.head(_split().pack.packs[0]) == "", "after Tab the pack does not come back quiet")
	# Two sides on one spot are never one pack.
	_check(not foes[0].team in _shapes(), "with one enemy team its shape stands before names without Tab")
	foes[3].team = 2
	await wait(0.9)
	await RenderingServer.frame_post_draw
	_check(foes[0].team in _shapes() and 2 in _shapes(), "two enemy teams in sight, their shapes before the names: %s" % [_shapes()])
	_check((await _pack()) == _ids(foes.slice(0, 3)), "a ship of another side stands in the pack")
	# Shape, broken ring, name: always in this order.
	var end := NearEnd.last_of(foes[3], "brain")
	foes[3].hp[end] = foes[3].max_hp[end] * 0.2
	await wait(0.6)
	await RenderingServer.frame_post_draw
	var plate_4: Rect2 = _split().names_said[foes[3].ship_id][1]
	var shape: Array = TeamSign.drawn.filter(func(d: Array) -> bool: return d[2] == _split() and d[0] == 2 and plate_4.grow(4.0).intersects(d[1]))
	var ring: Array = NearEnd.signs.filter(func(r: Array) -> bool: return r[0] == foes[3].ship_id and plate_4.has_point(r[4]))
	_check(shape.size() == 1 and ring.size() == 1 and shape[0][1].end.x <= ring[0][4].x - NearEnd.SIGN_R, "a name with shape and ring does not read shape, ring, name: %s %s" % [shape, ring])
	await _still("order")
	foes[3].hp[end] = foes[3].max_hp[end]
	var before: Dictionary = Net.settings.duplicate()
	own[0].name_no = 1
	own[0].design["name"] = "Lone"
	Net.settings.erase("teams")   # a quick start has no such key
	_check(own[0].mark_name() == "Lone", "two teams: the only one of its kind is %s" % own[0].mark_name())
	Net.settings["teams"] = 4
	_check(own[0].mark_name() == "Lone 1", "four teams: the only one of its kind is %s" % own[0].mark_name())
	Net.settings["teams"] = before.get("teams", 2)
	foes[3].team = foes[0].team
	await wait(1.5)
	await RenderingServer.frame_post_draw
	_check(foes[0].team in _shapes(), "the shapes go at once with the second team")
	await wait(2.5)
	await RenderingServer.frame_post_draw
	_check(not foes[0].team in _shapes(), "the shapes stay long after the second team is gone")
	# Never in it: a cloaked ship, one nearly lost, one near you, one that left.
	foes[3].cloak = Cloak.HIDDEN
	foes[3].cloak_t = 30.0
	await frames(3)
	_check(not foes[3].ship_id in (await _pack()), "a cloaked ship is counted")
	foes[3].cloak = 0
	foes[3].cloak_t = 0.0
	var i := NearEnd.last_of(foes[3], "brain")
	foes[3].hp[i] = foes[3].max_hp[i] * 0.2
	await wait(0.8)
	_check((await _pack()) == _ids(foes.slice(0, 3)), "a ship nearly lost has no name of its own")
	foes[3].hp[i] = foes[3].max_hp[i]
	await wait(0.8)
	_hold[foes[1]] = b * Vector3(260, 40, -790)
	await wait(0.2)
	_check(foes[1].ship_id in (await _pack()), "a ship leaves the pack at once")
	await wait(0.9)
	_check((await _pack()) == _ids([foes[0], foes[2], foes[3]]), "a ship that stands apart is still in the pack")
	_hold[foes[0]] = b * Vector3(12, 25, -350)
	await wait(1.0)
	_check((await _pack()).is_empty() and (await _named()).has(foes[0].ship_id), "a near ship, or two ships, share a name")
	# One closes in while three hang back: it has its name, they are a pack.
	_hold[foes[1]] = b * far[1]
	await wait(1.2)
	said = await _named()
	_check((await _pack()) == _ids(foes.slice(1)), "one ship near, three far: no pack of three")
	_check(str(said.get(foes[0].ship_id, "")).contains(" · 35"), "the near ship beside a pack has no name: %s" % [said])
	await _still("near")
	# A teammate's wreck beside you, told by who flew it; three wrecks on the globe.
	var words := []
	ctl().said.connect(func(t: String) -> void: words.append(t))
	Net.players[9401] = "Dana"
	own[0].set_meta("flew", 9401)
	for k in own.size():
		_hold[own[k]] = b * Vector3(-60 + 60 * k, 30, -300)
	await wait(0.6)
	for k in own.size():
		var s: Node = own[k]
		s.remove_meta("lab_crew")
		s.hp[NearEnd.last_of(s, "brain")] = 0.0
		s._check_destroyed(arena)
		await wait(2.5)
		var who: String = "Dana's " if k == 0 else "TEAM "
		_check(words.any(func(t: String) -> bool: return t.begins_with(who + s.mark_title() + " IS A WRECK: ")), "the wreck of %s is told as %s" % [s.mark_title(), words])
		if k == 0:
			await _still("dana")
	await RenderingServer.frame_post_draw
	var taken: Array = ctl()._globe._taken
	for x in taken.size():
		for y in x:
			_check(not taken[x].intersects(taken[y]), "words lie on each other on the globe")
	var globe: Control = ctl()._globe
	for h in globe._hits:
		var lab: Label3D = globe._contacts[h[2].ship_id].label
		if Hulk.is_wreck(h[2]) and lab.visible:
			var box: Rect2 = globe.text_box(globe._contacts[h[2].ship_id].node.global_position, lab.text, lab.font_size, lab.offset, false)
			_check(not globe._hits.any(func(q: Array) -> bool: return q[2] != h[2] and box.has_point(q[0])), "a wreck's words lie on another ship's sign on the globe")
	await _still("team")
	Net.players.erase(9401)
	# Your own ship is lost with you aboard: DESTROYED, and no wreck line.
	words.clear()
	me.set_meta("flew", multiplayer.get_unique_id())
	_hold.clear()
	me.remove_meta("lab_crew")
	me.set_meta("last_harm", "Laser S from " + foes[0].display_name())
	ctl()._fx.last_shooter = foes[0].ship_id
	me.hp[NearEnd.last_of(me, "brain")] = 0.0
	me._check_destroyed(arena)
	await wait(2.0)
	_check(not words.any(func(t: String) -> bool: return t.contains("IS A WRECK")), "who died aboard reads of a wreck: %s" % [words])
	_check(ctl()._notice.modulate.a < 0.05 or not ctl()._notice.text.contains("IS A WRECK"), "the dead read of a teammate's wreck: %s" % ctl()._notice.text)
	var head: String = ctl()._hud.text
	_check(head.contains("DESTROYED: killed by") and head.contains(foes[0].mark_title() + ": your COCKPIT was lost"), "the death line has no cause: %s" % head)
	await _still("lost")
	_check(Hulk.whose(me, multiplayer.get_unique_id()).begins_with("YOUR "), "your own wreck is not YOURS")
	print("PACK GUARD OK" if _fails.is_empty() else "PACK GUARD FAILS:\n  " + "\n  ".join(_fails))
	get_tree().quit(0 if _fails.is_empty() else 1)
