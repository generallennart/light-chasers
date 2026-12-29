extends "res://scripts/dev/lock_shots.gd"
## The end of a match from three sides (specs/match-end.md): I steal the Core, a
## teammate has it, ours is stolen, held and broken. Each time the right order
## stands at the top, no old news comes after new, the clock stands in one place
## and the Core's mark has the Core's own colour.
## Needs a display (xvfb):
##   --offline --galaxy --seed=5 --pirates=0 --no-bot-teams --no-loading --core-guard

var ctl: Node
var hud: Control
var rules: Node
var _me: Node
var _mate: Node
var _foe: Node
var _at := {}      # ship -> [ship or base it stands beside, offset]
var _read: Array = []   # every line the big plate has shown, in order
var _bad: Array = []


func _ready() -> void:
	_run.call_deferred()


func _physics_process(_d: float) -> void:
	for s in _at.keys():
		var b: Node = _at[s][0]
		if is_instance_valid(s) and is_instance_valid(b):
			s.system = b.system
			s.global_position = b.global_position + _at[s][1]
			s.velocity = Vector3.ZERO


func _process(_d: float) -> void:
	if ctl != null and ctl._notice.modulate.a > 0.5 and (_read.is_empty() or _read[-1] != ctl._notice.text):
		_read.append(ctl._notice.text)


func _no(what: String) -> void:
	print("[core guard] ", what)
	_bad.append(what)


## The plate comes to say this (a waiting line may stand before it).
func _top(what: String, words: String, secs := 9.0) -> void:
	var till: float = arena._time + secs   # its own clock: a busy machine runs slow
	while arena._time < till:
		if ctl._notice.text.begins_with(words) and ctl._notice.modulate.a > 0.5:
			return
		await _wait(0.1)
	_no("%s: the plate says %s, not '%s'" % [what, _read.slice(-4), words])


func _mark(what: String, mark: String, who: String, t: int) -> void:
	var g: Dictionary = {} if hud._goals.is_empty() else hud._goals[0]
	if g.get("mark", "") != mark or g.get("who", "") != who or g.get("col") != Clarity.glow(t):
		_no("%s: the mark is %s" % [what, g])


## The number stands on the plate or under the globe, never on both or nowhere.
func _one_clock(what: String, t: int, on_plate: bool) -> void:
	var line := "\n".join(hud.core_drawn)
	if CoreWords.on_plate(t) != on_plate or ("breaks in" in line) == on_plate:
		_no("%s: plate %s, under the globe '%s'" % [what, CoreWords.on_plate(t), line])


func _spawn(team: int, design: String) -> Node:
	var s: Node = arena.ships[arena.spawn_ship_at(team, design, DesignLib.get_design(design), _me.global_position + Vector3(0, 900, 0), 0.0, int(_me.system))]
	s.set_meta("tutorial_safe", true)
	return s


func _steal(t: int, thief: Node) -> void:
	rules._drop_core(t, thief.global_position + Vector3(0, 20, 0), "its vault was breached")
	rules.cores[t].sys = int(thief.system)
	var n := 0
	while str(rules.cores[t].state) != "carried" and n < 40:
		await _wait(0.1)
		n += 1
	if int(rules.cores[t].carrier) != thief.ship_id:
		_no("the Core of %d is '%s', not aboard %s" % [t, rules.cores[t].state, thief.display_name()])


func _run() -> void:
	await _wait(4.0)
	ctl = arena.controller
	rules = arena.match_rules
	hud = rules._hud
	_me = arena.ships.get(arena.crew[1].ship)
	_me.set_meta("tutorial_safe", true)
	ctl.goal_read = 99.0
	var mine := int(_me.team)
	var foe := 1 - mine
	var red: String = Clarity.TEAM_NAMES[foe]
	var home: Node = rules.home_base(mine)
	var den: Node = rules.home_base(foe)
	_mate = _spawn(mine, "Vanguard")
	_foe = _spawn(foe, "Vanguard")
	var far := Vector3(0, 0, 9000)
	_at = {_me: [den, far], _mate: [den, far + Vector3(1500, 0, 0)], _foe: [home, far]}
	await _wait(1.0)

	# A mark passes behind a panel, never over it.
	Clarity.hud_blocks.append(Rect2(-5000, -5000, 100, 100))
	var half := Clarity.behind_panels(PackedVector2Array([Vector2(-4900, -4960), Vector2(-4890, -4950), Vector2(-4900, -4940), Vector2(-4910, -4950)]))
	if half.size() != 1 or Array(half[0]).any(func(q: Vector2) -> bool: return q.x < -4900.5):
		_no("half behind a panel, a mark shows %s" % [half])
	if not Clarity.behind_panels(PackedVector2Array([Vector2(-4960, -4950), Vector2(-4940, -4950)]), true).is_empty():
		_no("a line wholly behind a panel still shows")
	Clarity.hud_blocks.pop_back()

	# I have it.
	_read.clear()
	await _steal(foe, _me)
	await _top("the thief", "YOU HAVE THE %s CORE: bring it to your Outpost" % red, 1.5)
	await _wait(5.0)
	var at := _read.find("YOU HAVE THE %s CORE: bring it to your Outpost" % red)
	if _read.slice(at + 1).any(func(w): return "knocked loose" in w or w.begins_with("CARRY")):
		_no("after the news the thief reads %s" % [_read])
	if hud._goals.is_empty() or hud._goals[0].mark != "YOUR OUTPOST" or hud._goals[0].col != Clarity.glow(mine):
		_no("the way home is %s" % [hud._goals])

	# A teammate has it: the person aboard, or the ship.
	await _steal(foe, _mate)
	await _top("the teammate", "%s HAS THE %s CORE: keep that ship alive until your Outpost" % [_mate.mark_name().to_upper(), red])
	await _wait(0.6)
	_mark("a teammate's", "%s CORE" % red, _mate.mark_name(), foe)
	arena.crew[77] = {"team": mine, "ship": _mate.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	Net.names[77] = "Dana"
	if CoreWords.stolen(arena, foe, _mate, 1, true)[0] != "DANA HAS THE %s CORE" % red:
		_no("with Dana at the helm: %s" % [CoreWords.stolen(arena, foe, _mate, 1, true)])
	arena.crew.erase(77)
	Net.names.erase(77)

	# In our vault, and its last seconds.
	_at[_mate] = [home, Vector3(0, 60, 60)]
	_at[_me] = [home, Vector3(900, 60, 0)]
	await _top("delivered", "THE %s CORE IS IN YOUR VAULT" % red)
	await _wait(0.6)
	_mark("in our vault", "%s CORE" % red, "in your vault", foe)
	rules.cores[foe].countdown = 58.0
	await _wait(5.0)
	_one_clock("held, 53 s", foe, false)
	rules.cores[foe].countdown = 29.0
	await _top("held, the end", "%s IS OUT IN 2" % red)
	await _wait(0.4)
	_one_clock("held, the end", foe, true)
	ctl._show_notice("View: near")
	await _wait(0.4)
	_one_clock("an answer to a key", foe, true)
	var place: Rect2 = Clarity.notice_now()
	if absf(place.get_center().x - get_viewport().get_visible_rect().size.x * 0.5) > 1.0:
		_no("at the base the plate stands at %s" % place)
	ctl._show_notice("BOARDERS IN THE BRIDGE")
	await _wait(0.4)
	_one_clock("boarders", foe, false)
	ctl.plates.drop("BOARDERS IN THE BRIDGE")
	hud.map_mode = 1
	await _wait(0.6)
	_one_clock("the map is open", foe, false)
	hud.map_mode = 0
	await _top("after the map", "%s IS OUT IN" % red)

	# Ours is stolen, seen and not seen.
	rules._core_home(foe, den)
	for see: bool in [true, false]:
		var say := CoreWords.stolen(arena, mine, _foe, 1, see)
		if say != ["%s STOLE YOUR CORE" % red, "stop the %s" % _foe.mark_name() if see else "stop the thief"]:
			_no("robbed, thief seen %s: %s" % [see, say])
	await _steal(mine, _foe)
	await _top("robbed", "%s STOLE YOUR CORE: stop the " % red)
	await _wait(0.6)
	_mark("with the thief", "YOUR CORE", "with %s" % red, mine)
	if not Clarity.named_by_core(_foe):
		_no("the thief and our Core aboard it have two labels")
	_at[_foe] = [den, Vector3(0, 60, 60)]
	await _top("they hold it", "%s HAS YOUR CORE" % red)
	await _wait(0.6)
	_mark("in their vault", "YOUR CORE", "in %s's vault" % red, mine)
	if not Clarity.named_by_core(den) or Clarity.named_by_core(home):
		_no("their Outpost and our Core in it have two labels")
	rules.cores[mine].countdown = 59.0
	await _top("the last minute", "YOUR CORE BREAKS IN 5")
	await _wait(0.4)
	_one_clock("the last minute", mine, true)
	if absf(Clarity.notice_now().get_center().x - place.get_center().x) > 1.0 or absf(Clarity.notice_now().position.y - place.position.y) > 1.0:
		_no("the plate has two places, %s and %s" % [place, Clarity.notice_now()])
	ctl._show_notice("VANGUARD HAS THE %s CORE: keep that ship alive until your Outpost" % red)
	ctl._show_notice("YOUR FIELD POST 1 UNDER ATTACK: in Kera")
	await _wait(0.5)
	_one_clock("other news in the last minute", mine, true)
	rules.cores[mine].countdown = 2.0
	await _wait(5.0)
	var end: Array = hud.end_said
	if end != ["YOUR TEAM IS OUT", "YOUR CORE broke in %s's vault" % red, "%s WINS" % red]:
		_no("the end page says %s" % [end])
	if CoreWords.out_line(3, {mine: ""}) != "YOUR TEAM IS OUT: you watch from here, %s or YELLOW will win" % red and mine == 0:
		_no("out with three teams: '%s'" % CoreWords.out_line(3, {mine: ""}))
	if not "YOUR TEAM IS OUT: YOUR CORE broke in %s's vault" % red in _read:
		_no("nothing at the top says that we are out: %s" % [_read.slice(-4)])
	for e: Array in [[foe, foe, false, "YOUR TEAM WINS"], [foe, -1, false, "%s WINS" % red], [-1, foe, true, "DRAW"]]:
		if hud.end_title(e[0], e[1], e[2]) != e[3]:
			_no("%s: the end page's title is '%s'" % [e, hud.end_title(e[0], e[1], e[2])])
	if CoreWords.cause(foe, CoreWords.broke(mine), mine) != "%s CORE broke in your vault" % red:
		_no("the winners read '%s'" % CoreWords.cause(foe, CoreWords.broke(mine), mine))
	print("[core guard] read: ", _read)
	print("CORE GUARD %s" % ("PASS" if _bad.is_empty() else "FAIL: " + "; ".join(_bad)))
	get_tree().quit(0 if _bad.is_empty() else 1)
