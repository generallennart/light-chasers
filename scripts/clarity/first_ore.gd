class_name FirstOre
extends Control
## The first line of a galaxy match (critic and vision, 29 Dec): docked at the start
## nothing said what to do. One white line in the row of the news, true for the ship I
## am aboard, until I have mined once in my life, then never again: no second line, no
## mark in the world (G: no goal list, no waypoints). It is no notice: whatever else has
## something to say goes first, and nothing ever waits for it.

static var FILE := "user://seen.cfg"   # kept over versions: nothing of the version stands in it
const SECTION := "match"
const KEY := "mined"
const YARD := "First: ore. [Y] prints a miner."
const FREE := "First: ore. [Y] take the miner at this dock."   # one stands at this dock with nobody at its helm: it costs nothing
const AFTER := 1.0     # s the row must have been free: it does not flicker between two news
const FADE := 0.2
const FS := 20

var controller: Node
var arena: Node
var said := ""         # what stands now, "" = nothing (guard)
var rect := Rect2()    # where (guard)
var done := false      # I have mined, now or years ago
var _free := 0.0
var _a := 0.0
var _hold := []        # [ship, ore in its hold] as last seen


static func known() -> bool:
	var cf := ConfigFile.new()
	return cf.load(FILE) == OK and bool(cf.get_value(SECTION, KEY, false))


static func remember() -> void:
	var cf := ConfigFile.new()
	cf.load(FILE)
	cf.set_value(SECTION, KEY, true)
	cf.save(FILE)


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_FULL_RECT)
	done = known()


## The ship I am aboard, at a seat or on foot.
func _aboard() -> Node:
	var me: Dictionary = controller.my()
	return null if me.is_empty() else arena.ships.get(int(me.get("ship", 0)) if int(me.get("ship", 0)) != 0 else int(me.get("walk", 0)))


## Whether the line that sends me to the yard stands now: the yard opens on its miners.
static func stands(arena: Node) -> bool:
	var line = arena.controller.get("first_ore") if arena != null and arena.get("controller") != null else null
	return line != null and line.said == YARD


## Every peer: has it cut rock or wreck, with a beam, a grinder or its guns?
func _mined(s: Node) -> bool:
	var snap: Dictionary = arena.economy.view.snap
	if snap.get("beams", []).any(func(b: Array) -> bool: return int(b[0]) == s.ship_id and str(b[2]) in ["rock", "wreck"]):
		return true
	var e: Array = snap.get("ships", {}).get(s.ship_id, [])
	var ore: float = float(e[0]) + float(e[1]) if e.size() > 1 else 0.0
	var more: bool = _hold.size() == 2 and _hold[0] == s.ship_id and ore > _hold[1] + 0.5 and arena.economy.docked_base(s) == null
	_hold = [s.ship_id, ore]
	return more


## What is true for this ship, "" = nothing.
static func words(arena: Node, s: Node) -> String:
	if s == null or not s.alive or arena.economy.is_base(s):
		return ""
	if _mines(s):
		var e: Array = arena.economy.view.snap.get("ships", {}).get(s.ship_id, [])
		var off: bool = e.size() > 7 and bool(e[7])
		# Its laser is on from the start, and N would switch it off: the key only when that helps.
		return "First: ore. %s mines rocks within %d m%s" % ["[N]" if off else "Your laser", int(EconDefs.MINING_RANGE), " · [M] the map shows ore" if _on_map(arena, s) else "."]
	var b = arena.economy.docked_base(s)
	if b == null:
		return ""
	if arena.ships.values().any(func(o: Node) -> bool: return o != s and o.alive and o.team == s.team and not arena.economy.is_base(o) \
			and "helm" in o.seats() and not arena.seat_taken(o.ship_id, "helm") and _mines(o) and arena.economy.docked_base(o) == b):
		return FREE
	return YARD if b.count_alive("yard") > 0 else ""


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
	return not (Clarity.fight_now or Clarity.walk_fight or Clarity.suit_fight or Clarity.map_open or Clarity.informed or Clarity.dialog_open() or c.tips_shut() \
			or p.hush or p.busy or p.alarm or not p.now.is_empty() or not p.waiting.is_empty() or not c.notice_idle() or float(c.my().get("dead", 0.0)) > 0.0)


func _process(delta: float) -> void:
	if done or arena.get("galaxy") == null or arena.get("economy") == null or arena.economy.view == null or bool(Net.settings.get("tutorial", false)):
		if said != "":
			said = ""
			queue_redraw()
		return
	var s := _aboard()
	if s != null and s.alive and not arena.economy.is_base(s) and _mined(s):
		done = true
		remember()
		return
	_free = _free + delta if _row_free() else 0.0
	var now := words(arena, s) if _free >= AFTER else ""
	if now != said:
		_a = 0.0
		said = now
		queue_redraw()
	if said != "":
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
