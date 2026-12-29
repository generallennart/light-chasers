class_name FirstOre
extends Control
## The one quiet line of the first ten minutes (vision, 29 Dec; order and words:
## specs/next-line-plan.md, kept by the lessons): one sentence about what is of use NOW,
## true for the ship and the seat I am in. No list, no count, no mark in the world (G: no
## goal list, no waypoints). It is no notice: whatever else has something to say goes
## first, and nothing ever waits for it. The same sentence stands 40 s, then rests until
## another one is true. Over for good once I brought a load home and my team printed a ship.

static var FILE := "user://seen.cfg"   # kept over versions: nothing of the version stands in it
const SECTION := "match"
const LOAD := "load"        # I brought ore home
const PRINT := "print"      # my team printed a ship
const PLAYED := "matches"   # matches I was in for the first ten minutes
const FREE := "First: ore. [Y] take the %s, it mines."   # one stands at this dock with nobody at its helm: it costs nothing
const YARD := "First: ore. [Y] shipyard: it prints a miner."
const PAYS := "Your team's store pays for a %s: [Y] shipyard."
# The same while [Y] shipyard stands on the screen anyway: a key is said once (vision, 30 Dec).
const FREE_BARE := "First: ore. Take the %s at this dock: it mines."
const YARD_BARE := "First: ore. The shipyard prints a miner."
const PAYS_BARE := "Your team's store pays for a %s."
const MAP := "First: ore. [M] the map shows where."
const CLOSER := "Fly up to the rock: your laser reaches %d m."
const STOP := "[S] stops you: your laser reaches from here."   # who holds W on hits the rock (flown, 30 Dec)
const LASER := "[N] switch mining on."
const NOSE := "Nose on the rock: your laser cuts by itself."
const SHORT_1 := "Your store is about 1 load short of a %s."
const SHORT_N := "Your store is about %d loads short of a %s."
const SHORT_OF := "Your store is short of %s for a %s."
const UNTIL := 600.0   # s of the match, then it is over for this one
const LATE := 900.0    # s, for who carried ore by then: a first load takes about nine minutes
const MATCHES := 3     # who never brings a load: over for good after these
const STAYS := 40.0    # s one sentence stands
const NEAR := 1000.0   # m, a rock worth flying up to
const SLOW := 5.0      # m/s, at the rock, not flying past
const IDLE := 3.0      # s nothing is cut
const AFTER := 1.0     # s the row must have been free: it does not flicker between two news
const FIRST := 3.0     # s the same before the very first one: how a match is won comes in that moment
const LOOK := 0.2      # s between two looks at what is true
const FADE := 0.2
const FS := 20

var controller: Node
var arena: Node
var said := ""         # what stands now, "" = nothing (guard)
var rect := Rect2()    # where (guard)
var teller := Callable()   # the guard answers for the store
var row := ""          # which row of the plan is true, shown or resting ("free", "yard" ...)
var ship := ""         # the ship it names, "" = none
var done := false      # over for good
var has := {}          # LOAD, PRINT: happened, now or in an earlier match
var schooled := false  # the school taught me to mine
var map_seen := false  # this match
var _free := 0.0
var _a := 0.0
var _hold := []        # [ship, raw ore in its hold] as last seen
var _stood := 0.0      # s the sentence has stood
var _told := ""        # the sentence that counts for
var _true := ""        # what is true now
var _look := 0.0
var _idle := 0.0       # s at a rock and nothing cut
var _carried := false  # ore was in my hold in the first ten minutes
var _spoke := false    # it has stood once in this match
var _early := false    # I was here in the first ten minutes
var _fleet := {}       # my team's ships before the print that runs


static func known(key: String) -> int:
	var cf := ConfigFile.new()
	return int(cf.get_value(SECTION, key, 0)) if cf.load(FILE) == OK else 0


static func remember(key: String, n := 1) -> void:
	var cf := ConfigFile.new()
	cf.load(FILE)
	cf.set_value(SECTION, key, n)
	cf.save(FILE)


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_FULL_RECT)
	for key: String in [LOAD, PRINT]:
		if known(key) > 0:
			has[key] = true
	done = has.size() == 2 or known(PLAYED) >= MATCHES
	var learned: Array = (load("res://scripts/tutorial/tutorial.gd") as GDScript).call("done_chapters")
	schooled = "mining" in learned or "school" in learned


## The ship I am aboard, at a seat or on foot.
func _aboard() -> Node:
	var me: Dictionary = controller.my()
	return null if me.is_empty() else arena.ships.get(int(me.get("ship", 0)) if int(me.get("ship", 0)) != 0 else int(me.get("walk", 0)))


static func _line(arena: Node) -> FirstOre:
	return arena.controller.get("first_ore") if arena != null and arena.get("controller") != null else null


## Whether a miner is what the yard is for now: it opens on them.
static func stands(arena: Node) -> bool:
	var line := _line(arena)
	return line != null and line.row == "yard"


## The miner at the dock the line speaks of: first in TAKE A SHIP. "" = none.
static func takes(arena: Node) -> String:
	var line := _line(arena)
	return line.ship if line != null and line.row == "free" else ""


## The ship the line says the store pays for: the yard opens on it. "" = none.
static func pays_for(arena: Node) -> String:
	var line := _line(arena)
	return line.ship if line != null and line.row == "pays" else ""


## Every peer: did ore leave the hold at my own dock?
func _unloads(s: Node) -> bool:
	var e: Array = arena.economy.view.snap.get("ships", {}).get(s.ship_id, [])
	if e.size() < 2:
		return false
	var ore := float(e[0]) + float(e[1])
	var less: bool = _hold.size() == 2 and _hold[0] == s.ship_id and ore < _hold[1] - 0.01 and arena.economy.docked_base(s) != null
	_hold = [s.ship_id, ore]
	return less


## A ship of my team in the yard: no base kit, no ship being changed, no free spare.
func _prints(team: int) -> bool:
	return arena.economy.view.snap.get("jobs", []).any(func(j: Array) -> bool:
		return int(j[0]) == team and not bool(j[3]) and str(j[1]) != Items.label(FieldPost.KIT) and (j.size() < 14 or (j[13] as Array).is_empty()))


func _my_ships(team: int) -> Dictionary:
	var out := {}
	for o: Node in arena.ships.values():
		if o.team == team and not arena.economy.is_base(o):
			out[o.ship_id] = true
	return out


## What happened once: it is kept over matches.
func _watch(s: Node, team: int, t: float) -> void:
	if not has.has(LOAD) and s != null and s.alive and not arena.economy.is_base(s) and _unloads(s):
		has[LOAD] = true
		remember(LOAD)
	if not has.has(PRINT):
		if _prints(team):
			if _fleet.is_empty():
				_fleet = _my_ships(team)
				_fleet[0] = true
		elif not _fleet.is_empty():
			if _my_ships(team).keys().any(func(id: int) -> bool: return not _fleet.has(id)):   # it came out, nobody called it off
				has[PRINT] = true
				remember(PRINT)
			_fleet = {}
	var maps = arena.match_rules._hud if arena.match_rules != null else null
	if maps != null and maps.map_mode != 0:
		map_seen = true
	if t < UNTIL:
		_early = true
		_carried = _carried or _hold.size() == 2 and _hold[1] > 0.01 and not has.has(LOAD)
	elif _early:
		_early = false
		remember(PLAYED, known(PLAYED) + 1)
	done = has.size() == 2


## Whether [Y] shipyard stands in the pilot's row or on the store's plate now.
func key_shown() -> bool:
	return arena.controller._pilot_hud.says_docked() or arena.economy.view.hud.calm_said.has("[Y] shipyard")


## The row that is true for this ship and my seat: [row, sentence, ship it names].
func _find(s: Node, seat: String) -> Array:
	var none := ["", "", ""]
	if s == null or not s.alive or arena.economy.is_base(s):
		return none
	var helm := seat == "helm"
	var b = arena.economy.docked_base(s)
	if b == null and not helm:
		return none   # [Y] is of use at the dock, the rest is the pilot's
	var ore: bool = not has.has(LOAD)
	var yard: bool = b != null and b.count_alive("yard") > 0
	var printing := _prints(s.team)
	if ore and b != null and not _mines(s):
		var miners: Array = arena.ships.values().filter(func(o: Node) -> bool: return o != s and o.alive and o.team == s.team and not arena.economy.is_base(o) and "helm" in o.seats() and _mines(o))
		if miners.any(func(o: Node) -> bool: return arena.seat_taken(o.ship_id, "helm")):
			return none   # a friend mines: the team needs one, not everybody in one
		for o: Node in miners:
			if arena.economy.docked_base(o) == b:
				return ["free", (FREE_BARE if key_shown() else FREE) % o.design.name, str(o.design.name)]
		return ["yard", YARD_BARE if key_shown() else YARD, ""] if yard and not printing else none
	if not has.has(PRINT) and not printing and (not ore or b != null) and (teller.is_valid() or arena.economy.view.has_method("next_ship")):
		var n: Dictionary = teller.call(int(s.team)) if teller.is_valid() else arena.economy.view.call("next_ship", int(s.team))
		if not n.is_empty() and bool(n.pays) and (helm or yard):
			return ["pays", (PAYS_BARE if key_shown() else PAYS) % n.ship, str(n.ship)]
		if not n.is_empty() and not bool(n.pays) and not ore:
			var loads := int(n.get("loads", 0))
			return ["short", SHORT_1 % n.ship if loads == 1 else SHORT_N % [loads, n.ship] if loads > 1 else SHORT_OF % [n.short, n.ship], ""]
	if not ore or not helm or schooled or not _mines(s):
		return none
	var e: Array = arena.economy.view.snap.get("ships", {}).get(s.ship_id, [])
	if e.size() > 14 and bool(e[14]):
		return none   # HOLD FULL says it
	var rock := _next_rock(s)
	if rock.is_empty() or rock[0] > NEAR:
		return ["map", MAP, ""] if not map_seen and _on_map(arena, s) else none
	if rock[0] >= EconDefs.MINING_RANGE:
		var comes: bool = (s.cruise or s.boosting) and s.velocity.dot((rock[1] - s.global_position).normalized()) > 2.0
		return none if comes else ["closer", CLOSER % int(EconDefs.MINING_RANGE), ""]
	if s.velocity.dot((rock[1] - s.global_position).normalized()) > SLOW:
		return ["stop", STOP, ""]
	if e.size() > 7 and bool(e[7]):
		return ["laser", LASER, ""]
	return ["nose", NOSE, ""] if _idle >= IDLE else none


## The next rock with ore left in it: [m from my nearest mining laser to its face, where].
func _next_rock(s: Node) -> Array:
	var econ: Node = arena.economy
	var sys: int = econ.sys_of(s)
	var best := []
	for i in s.types.size():
		if s.types[i] != "mining" or s.hp[i] <= 0.0 or s.ghost[i]:
			continue
		var from: Vector3 = s.global_transform * s.cell_pos(i)
		for k in econ.rock_info.size():
			var r: Dictionary = econ.rock_info[k]
			if float(r.amount) <= 0.01 or not econ.same_sys(sys, int(r.get("system", -1))) or not econ.asteroids.minable(k):
				continue
			var d: float = from.distance_to(arena.rocks[k][0]) - arena.rocks[k][1]
			if best.is_empty() or d < best[0]:
				best = [d, arena.rocks[k][0]]
	return best


## At a rock, slow, the laser could, and nothing is cut: how long.
func _count_idle(s: Node, dt: float) -> void:
	var cuts: bool = arena.economy.view.snap.get("beams", []).any(func(b: Array) -> bool: return s != null and int(b[0]) == s.ship_id)
	var can: bool = s != null and s.alive and s.has_power() and s.velocity.length() < SLOW and range(s.types.size()).any(func(i: int) -> bool:
		return s.types[i] == "mining" and s.hp[i] > 0.0 and s.is_online(i) and ControlLinks.mining_manned(s, i, arena))
	_idle = _idle + dt if can and not cuts else 0.0


static func _mines(s: Node) -> bool:
	return range(s.types.size()).any(func(i: int) -> bool: return s.types[i] == "mining" and s.hp[i] > 0.0 and not s.ghost[i])


## The system map has fields with ore in them: at home from the start, elsewhere once
## the team has been there.
static func _on_map(arena: Node, s: Node) -> bool:
	var sys: int = arena.galaxy.ship_system(s)
	return arena.galaxy.is_known(s.team, sys) and arena.galaxy.ore_known(s.team, sys).values().any(func(e: Array) -> bool: return float(e[0]) != 0.0)


## Nothing else has a word to say, and nobody needs his eyes elsewhere.
func _row_free() -> bool:
	var c := controller
	var p: TopPlates = c.plates
	var rules = arena.match_rules
	if LoadingScreen.active != null or c.in_lesson() or rules == null or rules.winner != -2:
		return false
	if c.goal_read < c.GOAL_STAY - 1.0 and Objectives.told(rules, int(c.my().get("team", -1))):
		return false   # how the match is won comes first
	if not Clarity.side_notices.is_empty():
		return false   # the base's own news (HOME, the yard, the store)
	return not (Clarity.fight_now or Clarity.walk_fight or Clarity.suit_fight or Clarity.map_open or Clarity.informed or Clarity.dialog_open() or c.tips_shut() \
			or p.hush or p.busy or p.alarm or not p.now.is_empty() or not p.waiting.is_empty() or not c.notice_idle() or float(c.my().get("dead", 0.0)) > 0.0)


func _process(delta: float) -> void:
	var t := 0.0
	if not done and arena.get("galaxy") != null and arena.get("economy") != null and arena.economy.view != null:
		t = float(arena.economy.view.snap.get("t", 0.0))
	if done or t <= 0.0 or bool(Net.settings.get("tutorial", false)):
		row = ""
		ship = ""
		if said != "":
			said = ""
			queue_redraw()
		return
	var me: Dictionary = controller.my()
	_look -= delta
	if _look <= 0.0:
		_look = LOOK
		var s := _aboard()
		_watch(s, int(me.get("team", -1)), t)
		_count_idle(s, LOOK)
		var now := _find(s, str(me.get("seat", ""))) if t < (LATE if _carried else UNTIL) and not done else ["", "", ""]
		row = now[0]
		_true = now[1]
		ship = now[2]
	if _true != "" and _true != _told:   # another one is true: it has its own time
		_told = _true
		_stood = 0.0
	_free = _free + delta if _row_free() else 0.0
	var line := _true if _free >= (AFTER if _spoke else FIRST) and _stood < STAYS else ""
	if line != said:
		_a = 0.0
		said = line
		queue_redraw()
	if said != "":
		_spoke = true
		_stood += delta
		_a = minf(1.0, _a + delta / FADE)
		queue_redraw()


func _draw() -> void:
	rect = Rect2()
	if said == "":
		return
	var f := ThemeDB.fallback_font
	var vs := get_viewport_rect().size
	var w: float = controller.cap_line_w(f, said, FS)
	var r := Rect2((vs.x - w) * 0.5 - 12.0, controller.news_row(vs.y) - 2.0, w + 24.0, FS + 14.0)
	var blocks: Array[Rect2] = []
	blocks.append_array(Clarity.hud_blocks)
	blocks.append_array(Clarity.card_windows)
	blocks.append(Clarity.card_rect())
	for _i in 3:   # under what stands in its way, never as low as the crosshair
		for b: Rect2 in blocks:
			if b.size.x > 0.0 and b.intersects(r):
				r.position.y = b.end.y + 8.0
	if r.end.y > vs.y * 0.36:
		return
	rect = r
	draw_set_transform(Vector2.ZERO)
	modulate.a = _a
	draw_rect(r, Color(0.02, 0.03, 0.05, 0.6))
	controller.draw_caps(self, f, r.position + Vector2(12.0, FS + 4.0), said, FS, Color.WHITE)
