extends "res://scripts/dev/lock_shots.gd"
## Guard: a wreck's clock stands once, and a wreck about to blow beside you is
## told exactly while it can hurt you (specs/wreck-once-plan.md, vision 28 Dec).
## One wreck 10 m too near, one 40 m clear of its reach. Then the near one blows
## a metre past the order: the hull stays whole; and once more inside: it does not.
##   --offline --galaxy --teams=2 --seed=5 --pirates=0 --no-bot-teams --no-loading --wreck-guard[=DIR] [--wreck-part=hatch]

const ODD := Vector3(0.35, 0.06, -1.0)   # not straight ahead: the marks keep off the own ship

var ctl: Node
var _me: Node
var _at := {}      # ship -> where
var _bad: Array = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--wreck-guard="):
			_dir = a.trim_prefix("--wreck-guard=")
			DirAccess.make_dir_recursive_absolute(_dir)
	_run.call_deferred()


func _process(_d: float) -> void:   # every frame of the whole run
	if ctl != null and _told() and ctl._notice.modulate.a > 0.05 and ctl._notice.is_visible_in_tree() and str(ctl._notice.text).contains("go aboard") and _bad.size() < 5:
		_no("two orders at once: '%s' beside '%s'" % [ctl._notice.text, WreckWarn.line()])


func _physics_process(_d: float) -> void:
	for s in _at.keys():
		if is_instance_valid(s):
			s.global_position = _at[s]
			s.velocity = Vector3.ZERO


func _no(what: String) -> void:
	print("[wreck guard] ", what)
	_bad.append(what)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_no(what)


func _shot(n: String) -> void:
	if _dir != "":
		await _still(n)


## A foe's Dart, its cockpit shot out by my team, `clear` m clear of its blast's reach.
func _wreck(clear: float, dir: Vector3) -> Node:
	var s: Node = arena.ships[arena.spawn_ship_at(Sides.PIRATE, "Dart", DesignLib.get_design("Dart"), _at[_me] + dir * 900.0, 0.0, int(_me.system))]
	s.set_meta("foe_hit_team", _me.team)
	for i in s.types.size():
		if Defs.family(s.types[i]) in Defs.BRAINS:
			s._hurt(i, 99999.0, arena)
	s._check_destroyed(arena)
	_put(s, clear, dir)
	return s


func _put(s: Node, clear: float, dir: Vector3) -> void:
	# From where it is deep in, straight out until what is left is -clear.
	var d := 8.0
	s.global_position = _at[_me] + dir * d
	for k in 12:
		var over: float = s.blast_over(_me)
		if over <= 0.0:
			break
		d += maxf(over, 0.05)
		s.global_position = _at[_me] + dir * d
	_at[s] = _at[_me] + dir * (d + clear)
	s.global_position = _at[s]


func _said() -> Array:
	return ctl._body_warn.fog_said.duplicate() if ctl._body_warn.fog_frame >= Engine.get_process_frames() - 2 else []


func _told() -> bool:
	return _said().any(func(t: String) -> bool: return t.begins_with("WRECK BLOWS")) or str(ctl._incoming.text).begins_with("WRECK BLOWS")


func _hull() -> float:
	var sum := 0.0
	for h in _me.hp:
		sum += h
	return sum


func _run() -> void:
	await _wait(4.0)
	ctl = arena.controller
	_me = arena.ships.get(arena.crew[1].ship)
	_at[_me] = _me.global_position + Vector3(0, 700, 0)
	await _wait(0.5)
	var dir := ODD.normalized()
	if "--wreck-part=low" in OS.get_cmdline_user_args():
		await _low()
		_end()
		return
	if "--wreck-part=hatch" in OS.get_cmdline_user_args():
		await _hatch()
		_end()
		return
	var near := _wreck(-10.0, dir)
	var news := ""
	for k in 30:
		await _wait(0.1)
		if " IS A WRECK" in str(ctl.plates.now.get("text", "")):
			news = ctl.plates.now.text
			break
	print("[wreck guard] news: ", news)
	_check(news.contains("go aboard and shut its power core down to take it"), "the news says '%s'" % news)
	_check(RegEx.create_from_string("\\d+ s\\b").search(news) == null, "a clock in the news too: '%s'" % news)
	await _wait(1.0)
	_check(Hulk.is_wreck(near) and near.wreck > WreckWarn.AHEAD + 5.0, "no wreck to look at")
	_check(not _told() and not WreckWarn.active, "told %d s before: %s" % [ceili(near.wreck), _said()])
	await _shot("news")
	var far := _wreck(40.0, Vector3(-0.9, 0.1, -1.0).normalized())
	far.wreck = 13.0
	near.wreck = WreckWarn.AHEAD + 1.5
	await _wait(1.0)
	_check(not WreckWarn.active, "a wreck 40 m clear of you is told")
	await _wait(1.5)
	_check(_told() and WreckWarn.ship == near, "inside its reach at %d s and nothing says so: %s, %s" % [ceili(near.wreck), _said(), WreckWarn.active])
	_check(absf(WreckWarn.back - 10.0) < 1.5, "10 m to back off, it says %.1f" % WreckWarn.back)
	print("[wreck guard] line: ", _said(), " / ", ctl._incoming.text)
	await _shot("near")
	arena.lock_target(_me.ship_id, near.ship_id)
	near.wreck = 12.0
	await _wait(1.5)
	_check(str(Clarity.target_text).count("blows in") == 1, "the locked wreck's name reads '%s'" % Clarity.target_text)
	_check(_told(), "the locked wreck is not told: %s / %s" % [_said(), ctl._incoming.text])
	await _shot("locked")
	# Backing off: the metres count down with it, and one past the order it is over.
	var was: float = WreckWarn.back
	_at[near] += dir * 5.0
	await _wait(0.3)
	_check(absf(was - 5.0 - WreckWarn.back) < 0.7, "5 m backed off, %.1f became %.1f" % [was, WreckWarn.back])
	_at[near] += dir * float(ceili(WreckWarn.back))
	await _wait(0.3)
	_check(not WreckWarn.active and not _told(), "out of its reach and still told: %s" % [_said()])
	await _shot("clear")
	_me.shield_hp = 0.0
	var hull := _hull()
	near.wreck = 0.2
	await _wait(1.5)
	_check(_hull() >= hull - 0.01, "backed off as ordered, and the blast took %.0f" % (hull - _hull()))
	_at.erase(near)
	if is_instance_valid(far):
		Hulk.scrap(arena, far)
		_at.erase(far)
	await _wait(3.0)
	# In a fight, nobody shooting this moment: the plate at NOW has it, the YOU plate not.
	var foe: Node = arena.ships[arena.spawn_ship_at(Sides.PIRATE, "Dart", DesignLib.get_design("Dart"), _at[_me] + Vector3(-120, 30, -260), 0.0, int(_me.system))]
	foe.set_meta("lab_crew", "empty")
	_at[foe] = foe.global_position
	var last := _wreck(-10.0, dir)
	last.wreck = 7.0
	await _wait(2.0)
	_check(Clarity.fight_now, "no fight to look at")
	_check(str(ctl._incoming.text).begins_with("WRECK BLOWS") and not _said().any(func(t: String) -> bool: return t.begins_with("WRECK")), "in a fight NOW says '%s', the YOU plate %s" % [ctl._incoming.text, _said()])
	var ticks: Array = get_tree().root.find_children("DangerSound", "", true, false)
	_check(not ticks.is_empty() and (not Sfx.enabled or ticks[0]._wreck_tick > 0.0), "a wreck about to blow beside you, and no tick")
	print("[wreck guard] sound on: ", Sfx.enabled)
	await _shot("fight")
	last.wreck = minf(last.wreck, 3.0)
	await _wait(1.0)
	_check(_told(), "%d s left and nothing says so" % ceili(last.wreck))
	hull = _hull()
	await _wait(3.5)
	_check(_hull() < hull, "inside its reach the blast does nothing: the warning lies")
	_check(not WreckWarn.active, "gone, and still told")
	_at.erase(foe)
	foe.queue_free()
	await _silent()
	await _low()
	await _hatch()
	_end()


func _end() -> void:
	print("WRECK GUARD ", "PASS" if _bad.is_empty() else "FAIL: %s" % "; ".join(_bad))
	get_tree().quit(0 if _bad.is_empty() else 1)


## A post without a reactor is SILENT everywhere, never a WRECK.
func _silent() -> void:
	var at: Vector3 = _at[_me] + Vector3(60, 20, -250)
	var p: Node = arena.ships[arena.spawn_ship_at(Sides.PIRATE, "Field post", FieldPost.design(), at, 0.0, int(_me.system))]
	_at[p] = at
	await _wait(0.5)
	for i in p.types.size():
		if Defs.family(p.types[i]) == "reactor":
			p._hurt(i, 99999.0, arena)
	p._check_destroyed(arena)
	await _wait(0.5)
	_check(Hulk.is_wreck(p), "no silent post to look at")
	arena.lock_target(_me.ship_id, 0)
	await _wait(3.0)
	_check(Hulk.word(p) == "SILENT" and preload("res://scripts/galaxy/galaxy_hud.gd").wreck_words(p) == "SILENT", "a silent post is called %s" % preload("res://scripts/galaxy/galaxy_hud.gd").wreck_words(p))
	await _shot("silent")
	arena.lock_target(_me.ship_id, p.ship_id)
	await _wait(1.0)
	_check(not str(Clarity.target_text).contains("WRECK"), "the locked silent post reads '%s'" % Clarity.target_text)
	await _shot("silent-locked")


## Low in the picture, between the ship bar, your own ship and the key rows, a
## wreck keeps at least its clock (film, 28 Dec: a bracket and not a word).
func _low() -> void:
	arena.lock_target(_me.ship_id, 0)
	var w := _wreck(200.0, ODD.normalized())
	await _wait(1.0)
	var split: Control = ctl._split
	for at: Vector2 in [Vector2(440, 535), Vector2(430, 500), Vector2(480, 470), Vector2(840, 540), Vector2(800, 480)]:
		w.wreck = 50.0
		_at[w] = split._cams[0].project_position(at, 120.0)
		await _wait(0.5)
		var said: Array = split.names_said.get(w.ship_id, ["", Rect2(), 0])
		_check(str(said[0]).contains("blows in") and Engine.get_process_frames() - int(said[2]) <= 2, "a wreck low in the picture at %s reads '%s'" % [at, said[0]])
		await _shot("low_%d_%d" % [at.x, at.y])
	w.queue_free()


## Outside in a suit: a place's name just behind your hatch keeps off its words.
func _hatch() -> void:
	arena.eva_start(1, _at[_me] + Vector3(0, 0, 80), Vector3.ZERO, _me)
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	var d: Vector3 = ((ctl.eva_home if ctl.eva_home != null else _at[_me]) - arena.evas[1].pos).normalized()
	ctl._walk_yaw = atan2(-d.x, -d.z) + 0.45
	ctl._look_pitch = asin(d.y) - 0.1
	await _wait(1.0)
	var l := Label3D.new()
	l.text = "CORLO EXCHANGE"
	l.font_size = 48
	arena.galaxy._roots[arena.galaxy.view_system].add_child(l)
	var words := Rect2()
	for k in 40:   # the name ends up right on the words
		await _wait(0.1)
		if ctl.eva_home == null:
			continue
		var cam := get_viewport().get_camera_3d()
		words = Clarity.pointer_at(ctl.eva_home)
		l.global_position = cam.project_position(words.get_center(), 400.0)
	print("[wreck guard] names: ", arena.galaxy._flat_labels.map(func(f): return [f[0], f[1]]), " hatch ", words)
	_check(Rect2(200, 100, 880, 500).encloses(words), "outside, and YOUR HATCH is not marked")
	for f: Array in arena.galaxy._flat_labels:
		var w := ThemeDB.fallback_font.get_string_size(f[0], HORIZONTAL_ALIGNMENT_LEFT, -1, f[3]).x
		_check(not Rect2(f[1] - Vector2(w * 0.5 + 6.0, f[3] * 0.6), Vector2(w + 12.0, f[3] * 1.3)).intersects(words), "%s lies on YOUR HATCH" % f[0])
	await _shot("hatch")
