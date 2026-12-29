class_name MatchBuilder
extends Node
## Designing over a running match (specs/match-builder-plan.md, vision
## 2026-12-23): the builder as a layer on this player's screen only. You keep
## your seat, the match runs on, and a strip along the top always says where
## your ship is. When YOUR ship is in trouble the builder closes by itself
## after CLOSE_AFTER seconds: doing nothing brings you home.

const LAYER := 70                 # over every match HUD, under the Esc menu (90)
const STRIP_H := 40.0
const CLOSE_AFTER := 5.0
const CALM_FOR := 8.0             # quiet this long: "Keep designing" is spent
const NEWS_FOR := 9.0
const SCENE := "res://scenes/ship_builder.tscn"

var arena: Node
var builder: Node                 # made on the first open, then only hidden
var is_open := false
var left := -1.0                  # seconds until it closes by itself, -1 = calm
var _word := ""                   # what this count is about; one word from its start to its end
var _keep := false                # "Keep designing" was clicked for this trouble
var _calm := 0.0
var _hp := -1.0
var _hurt_t := -100.0
var _hp_of := 0
var _clock := 0.0
var _duck_t := 0.0
var _last_ms := 0
var closed_ms := 0                # when it last closed (the guard measures it)
var _told_edit := false
var dev_hold := false             # dev stills: the count stands
const EDIT_FOR := 30.0            # "really editing": a change in the last 30 s
var _save_t := 0.0
var _strip: Control
var _news: Array[String] = []
var _news_t := 0.0
static var _shown: MatchBuilder   # the open one, for whoever reads keys


## The one of this match, made on first use.
static func of(a: Node) -> MatchBuilder:
	var m: MatchBuilder = a.get_node_or_null("MatchBuilder")
	if m == null:
		m = MatchBuilder.new()
		m.name = "MatchBuilder"
		m.arena = a
		a.add_child(m)
	return m


## True while someone at this PC designs over a match: the match's own keys
## (map, jump, Esc menu) wait.
static func showing() -> bool:
	return is_instance_valid(_shown) and _shown.is_open


func me() -> Dictionary:
	return arena.crew.get(multiplayer.get_unique_id(), {})


## The ship you are in: your seat's, or the one you stand in.
func ship() -> Node:
	var m := me()
	var id: int = m.get("ship", 0) if m.get("ship", 0) != 0 else m.get("walk", 0)
	var s = arena.ships.get(id)
	return s if s != null and is_instance_valid(s) and s.alive else null


## Why you can't design right now, "" when you can.
func refusal() -> String:
	var m := me()
	if m.is_empty():
		return "Not yet: you are not in the match."
	if arena.get("tutorial") != null:
		return "Not in a lesson: build from the main menu."
	if float(m.get("dead", 0.0)) > 0.0:
		return ""   # waiting to wake: the best time to design
	if m.get("eva", false):
		return "Not outside: get back into a ship first."
	var s := ship()
	if s == null:
		return ""
	if s.team != m.get("team", -1):
		return "Not aboard an enemy ship."
	var t := trouble(s)
	return "" if t == "" else "Not now: %s %s." % [s.display_name(), t]


## What is wrong with your ship, in words that follow its name; "" = calm.
func trouble(s: Node) -> String:
	if Respawn.boarded(arena, s):
		return "is boarded"
	var hurt: bool = _clock - _hurt_t < 3.0
	if ShipSystems.in_fight(s, arena):
		# A client only sees its hull fall; the host also keeps who hit it.
		return "is under attack" if hurt or Defs.game_time() - float(s.get_meta("foe_hit_t", -100.0)) < Defs.FIGHT_MEMORY or _shot_at(s) else "is in a fight"
	if not s.fires.is_empty():
		return "is on fire"
	if hurt:
		return "is taking damage"
	return ""


## Shots are meant for this ship, before the first one lands: on their way to
## it, or from a foe that has it as its target.
func _shot_at(s: Node) -> bool:
	if s == ship() and not arena.controller._fx.incoming.is_empty():
		return true
	for id in arena.ships:
		var o = arena.ships[id]
		if o.alive and int(o.target_id) == int(s.ship_id) and ShipSystems.fight_foe(s, o) \
				and Defs.game_time() - float(o.get_meta("last_fire", -100.0)) < Defs.FIGHT_MEMORY and arena.same_system(s, o):
			return true
	return false


## DESIGN A SHIP ("" = your draft), EDIT THIS DESIGN (a copy of `change`) or
## CHANGE MY SHIP (`mine`: the ship you sit in, as it flies).
## Returns the reason when it does not open.
func open(change := "", mine: Node = null) -> String:
	var why := refusal()
	if why != "":
		return why
	if builder == null:
		builder = load(SCENE).instantiate()
		builder.in_match = self
		add_child(builder)
		_build_strip()
	builder.set_shown(true)
	builder.process_mode = Node.PROCESS_MODE_INHERIT
	_strip.get_parent().visible = true
	is_open = true
	_shown = self
	left = -1.0
	_keep = false
	_news.clear()
	_hp = -1.0
	arena.controller.designing = true
	if not arena.controller.said.is_connected(_on_said):
		arena.controller.said.connect(_on_said)
	arena.controller._call("set_designing", [true, false])
	_told_edit = false
	builder.to_print = mine == null
	if mine != null:
		builder.match_mine(mine)
	elif change != "":
		builder.match_change(change)
	if DrawAlong.on():
		var line := DrawLine.of(arena)
		line.opened(builder)
		if not line.told.is_connected(_line_told):
			line.told.connect(_line_told)
			line.changed.connect(_line_changed)
		_line_changed()
	_cover(true)
	return ""


func _line_told(text: String) -> void:
	if builder:
		builder._say(text)


func _line_changed() -> void:
	if builder:
		builder.draw_along.refresh(builder._shared_line())
		builder._ed_dirty = true


## Back to the match. `why` = the trouble that closed it, "" when you did.
func close(why := "") -> void:
	if not is_open:
		return
	is_open = false
	closed_ms = Time.get_ticks_msec()
	builder.keep_draft()
	if DrawAlong.on():
		DrawLine.of(arena).closed()
	builder.set_shown(false)
	builder.process_mode = Node.PROCESS_MODE_DISABLED
	_strip.get_parent().visible = false
	_cover(false)
	var c = arena.controller
	c.designing = false
	c._call("set_designing", [false, false])
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var back := "Y, " + ("DESIGN A SHIP" if builder.to_print else "CHANGE MY SHIP")   # the button they came by
	c._show_notice(("%s   (your draft is saved: %s)" % [why, back]) if why != "" else "Your draft is saved: " + back)


## The match's own 3D picture is off while the builder covers it.
func _cover(on: bool) -> void:
	var split = arena.controller.get("_split")
	get_viewport().disable_3d = on or (split != null and bool(split.get("_main_off")))


func _on_said(text: String) -> void:
	var t := Keybinds.fmt(text).strip_edges().replace("\n", "  ")
	if is_open and t != "" and (_news.is_empty() or _news[-1] != t):
		_news.append(t)
		if _news.size() == 1:
			_news_t = 0.0


func _exit_tree() -> void:
	if builder and is_open:
		# The match ended under you (connection lost): the menu's builder
		# opens this draft.
		builder.keep_draft()
		get_viewport().disable_3d = false


func _process(_delta: float) -> void:
	# Real seconds: on a slow frame the engine's delta is capped, and "5 s"
	# must stay 5 s (this is a screen's countdown, not a rule of the game).
	var now := Time.get_ticks_msec()
	var delta := minf((now - _last_ms) / 1000.0, 2.0)
	_last_ms = now
	if Engine.get_write_movie_path() != "":
		delta = get_process_delta_time()   # a clip runs on its own clock
	_clock += delta
	if not is_open:
		return
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_cover(true)
	_duck_t -= delta
	if _duck_t <= 0.0 and left < 0.0:
		_duck_t = 0.5
		Sfx.dip_gunfire(-9.0, 0.7, 0.5)   # the fight outside steps back; hits, alarms and crew aboard stay as loud as at a seat
	# The host pays only for real work (economy): told when it changes.
	var editing: bool = Time.get_ticks_msec() - builder.edited_ms < EDIT_FOR * 1000.0
	if editing != _told_edit:
		_told_edit = editing
		arena.controller._call("set_designing", [true, editing])
	_save_t += delta
	if _save_t > 10.0 and not builder.part_move.held():   # the draft would put the dragged part back
		_save_t = 0.0
		builder.keep_draft()
	if not _news.is_empty():
		_news_t += delta
		# Two waiting: the older one gives way sooner, none is skipped.
		if _news_t > (NEWS_FOR if _news.size() == 1 else 4.0):
			_news.pop_front()
			_news_t = 0.0
	if arena.match_rules != null and arena.match_rules.winner != -2:
		close("The match is over")
		return
	_watch(delta)
	_watch_prints()
	_strip.queue_redraw()


func _watch(delta: float) -> void:
	var m := me()
	var s := ship()
	var bad := ""
	if s != null and float(m.get("dead", 0.0)) <= 0.0:
		var now := 0.0
		for h in s.hp:
			now += maxf(h, 0.0)
		if _hp >= 0.0 and now < _hp - 0.5 and _hp_of == s.get_instance_id():   # the yard put another in its place: no damage (QA, 29 Dec)
			_hurt_t = _clock   # sun, nova, rocks: any damage counts, not only a foe's
		_hp = now
		_hp_of = s.get_instance_id()
		bad = trouble(s)
	else:
		_hp = -1.0
		if m.get("eva", false):
			bad = "you are out in space"
	if bad == "":
		_calm += delta
		if _calm > CALM_FOR:
			_keep = false
		left = -1.0
	else:
		_calm = 0.0
		if not _keep:
			if left < 0.0:
				left = CLOSE_AFTER
				_word = bad
				_call_back()
			if not dev_hold:
				left -= delta
			if left <= 0.0:
				close(("%s %s" % [s.display_name(), _word] if s != null else bad).to_upper())
				return


# --- Your prints --------------------------------------------------------------------

var _mine: Array = []             # your jobs in the team's queue, as last seen
var _done := ""                   # the last ship of yours that came out of the yard
var _changed := false             # it was a change to a ship at the dock, not a new one
var _was_in := 0                  # the ship you were in while it was printed


## The queue as every PC gets it: a job of yours that had begun and is gone
## has been printed (only one not begun can be cancelled).
func _watch_prints() -> void:
	if arena.economy == null or arena.economy.view == null:
		return
	var team: int = me().get("team", -1)
	var ahead := 0.0
	var before := ""
	var now := []
	for j in arena.economy.view.snap.get("jobs", []):
		if j[0] != team or j[3]:
			continue
		ahead += maxf(float(j[4]) - float(j[11]), 0.0)
		if j[2] == multiplayer.get_unique_id():
			now.append({"name": str(j[1]), "left": ahead, "begun": bool(j[6]), "short": str(j[10]), "after": before,
				"wait": str(j[13][1]) if j.size() > 13 and not j[13].is_empty() else "", "change": j.size() > 13 and not j[13].is_empty()})
		before = str(j[1])
	if now.size() < _mine.size():
		if _mine[0].begun:
			_done = _mine[0].name
			_changed = _mine[0].change
			if _changed and builder and builder._status.text == builder.ORDERED:
				builder._say("")
	elif now.size() > _mine.size():
		_done = ""
	_mine = now
	if not now.is_empty():
		_was_in = ship().ship_id if ship() != null else 0


## "is changed" is old news with the next click.
func _input(event: InputEvent) -> void:
	if is_open and _changed and _done != "" and event is InputEventMouseButton and event.pressed:
		_done = ""


## One line about your print, "" when there is none.
func print_line() -> String:
	if not _mine.is_empty():
		var j: Dictionary = _mine[0]
		for o in _mine:   # the ship you sit in comes before the one you wait for
			if o.change:
				j = o
				break
		if j.wait != "":
			return "Your change %s" % RefitBar.plain(j.wait)
		if j.short != "":
			return "%s: the yard waits for %s" % [j.name, Items.label(j.short)]
		return "%s in %d s%s%s" % [(j.name + ": changed") if j.change else (j.name + ": ready"), ceili(j.left), ("" if j.change else " at your base") + ((", after %s" % j.after) if j.after != "" else ""),
			("   +%d more" % (_mine.size() - 1)) if _mine.size() > 1 else ""]
	if _done == "":
		return ""
	if _changed:
		return "%s is changed: ready to fly" % _done
	var s := ship()
	if s != null and s.ship_id != _was_in and str(s.design.get("name", "")) == _done:
		return "%s READY: you are aboard" % _done
	return "%s READY: F10, then take it in the shipyard (Y)" % _done


## Your ship needs you: the blow that says "we are attacked", once. Never the thud
## of a hit, which means damage and nothing else. A fire has its own alarm, and
## where the base is attacked too its news has rung already.
func _call_back() -> void:
	if _word != "is on fire" and not (Sfx.news_last == "base_blow" and Time.get_ticks_msec() - Sfx.news_last_ms < 5000):
		Sfx.news_beat("base_blow", 5.0)


func keep_designing() -> void:
	_keep = true
	left = -1.0


func _home() -> Node:
	if arena.economy == null or me().is_empty():
		return null
	var l: Array = arena.economy.team_bases(me().team)
	return l[0] if not l.is_empty() else null


# --- The strip ----------------------------------------------------------------------

## What the strip says: {text, bad, count}. bad = red plate with a mark.
func status() -> Dictionary:
	var m := me()
	if float(m.get("dead", 0.0)) > 0.0:
		var c = arena.controller
		var lines: Array = c.respawn_lines(m, float(m.dead))
		var cause := str(m.get("cause", ""))
		var head: String = "RESPAWN ELSEWHERE" if cause == "left" else c.death_head(c.crew_death(cause), c._death_cause(m))
		return {"text": "%s   %s" % [head, str(lines[0]) if not lines.is_empty() else ""], "bad": false, "count": false}
	var s := ship()
	if s == null and m.get("eva", false):
		return {"text": "YOU ARE OUT IN SPACE" + (": back in %d s" % ceili(left) if left > 0.0 else ""), "bad": true, "count": left > 0.0}
	if s == null:
		return {"text": "You are between ships: you wake at your base.", "bad": false, "count": false}
	var nm := _short_name(s)
	var bad := trouble(s)
	if bad != "":
		if left > 0.0:
			return {"text": "%s %s: back in %d s" % [nm, _word.to_upper(), ceili(left)], "bad": true, "count": true}
		return {"text": "%s %s" % [nm, bad.to_upper()], "bad": true, "count": false}
	var b := _home()
	if b != null and b != s and Respawn.fighting(arena, b):
		return {"text": "YOUR BASE IS UNDER ATTACK", "bad": true, "count": false}
	return {"text": where_line(s, m), "bad": false, "count": false}


func where_line(s: Node, m: Dictionary) -> String:
	if Respawn.is_base(s):
		return "You are in your base"
	var nm := _short_name(s)
	if arena.economy and arena.economy.docked_base(s) != null:
		return "%s is %s" % [nm, "in the yard" if RefitYard.in_yard(s) else "docked at your base"]
	var pilot := ""
	for p in arena.crew:
		if p != multiplayer.get_unique_id() and arena.crew[p].get("ship", 0) == s.ship_id and arena.crew[p].get("seat", "") == "helm":
			pilot = str(Net.players.get(p, "your pilot"))
	var b := _home()
	var far := ""
	if b != null:
		far = "%s from base" % _dist(s.global_position.distance_to(b.global_position)) if arena.same_system(s, b) else "in another system than your base"
	if pilot != "":
		return "%s: %s flies it, %s" % [nm, pilot, far] if far != "" else "%s: %s flies it" % [nm, pilot]
	return "%s holds still%s while you design" % [nm, (" " + far) if far != "" else ""]


static func _dist(d: float) -> String:
	return "%d m" % (roundi(d / 10.0) * 10) if d < 1000.0 else "%.1f km" % (d / 1000.0)


var _btns: Array = []   # [Rect2, Callable] this frame


func _build_strip() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 91   # over LEARN's sheet too: the ship is never out of sight
	add_child(cl)
	_strip = Control.new()
	_strip.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_strip.offset_bottom = STRIP_H
	_strip.mouse_filter = Control.MOUSE_FILTER_STOP
	_strip.draw.connect(_draw_strip)
	_strip.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			for b in _btns:
				if b[0].has_point(e.position):
					b[1].call()
					return)
	cl.add_child(_strip)


func _button(right: float, text: String, col: Color, f: Callable) -> float:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 24.0
	var r := Rect2(right - w, 5.0, w, STRIP_H - 10.0)
	_strip.draw_rect(r, Color(0.04, 0.07, 0.12, 0.95))
	_strip.draw_rect(r, col, false, 2.0)
	_strip.draw_string(font, Vector2(r.position.x + 12.0, 25.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col)
	_btns.append([r, f])
	return r.position.x - 8.0


var burns := false   # guard: the strip shows the triangle

func _draw_strip() -> void:
	burns = false
	_btns.clear()
	var st := status()
	var font := ThemeDB.fallback_font
	var w := _strip.size.x
	_strip.draw_rect(Rect2(0, 0, w, STRIP_H), Color(0.42, 0.06, 0.05) if st.bad else Color(0.05, 0.1, 0.16))
	_strip.draw_line(Vector2(0, STRIP_H - 1), Vector2(w, STRIP_H - 1), Color("ff8a65") if st.bad else Color("56b4e9"), 2.0)
	var s := ship()
	var right := _button(w - 10.0, "BACK TO %s  (F10)" % _short_name(s) if s != null and float(me().get("dead", 0.0)) <= 0.0 and not Respawn.is_base(s) else "BACK TO THE MATCH  (F10)", Color.WHITE, close)
	if st.count:
		right = _button(right, "Keep designing", Color(1, 1, 1, 0.85), keep_designing)
	var x := 14.0
	if st.bad:
		var c := Vector2(24, STRIP_H * 0.5)
		burns = "IS ON FIRE" in st.text   # you can put it out: the triangle (DangerSign)
		if burns:
			DangerSign.triangle(_strip, c, 11.0, Color.WHITE)
		else:
			var pts := PackedVector2Array()
			for i in 8:
				pts.append(c + Vector2.from_angle(PI / 8.0 + i * PI / 4.0) * 12.0)
			_strip.draw_colored_polygon(pts, Color.WHITE)
			_strip.draw_string(font, c + Vector2(-3.5, 7), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color(0.42, 0.06, 0.05))
		x = 46.0
	var fs := 17 if st.bad else 15
	var room := right - x - 10.0
	while fs > 10 and font.get_string_size(st.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
		fs -= 1
	var tw := font.get_string_size(st.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if st.bad or not PageWarn.on():
		_strip.draw_string(font, Vector2(x, 25), st.text, HORIZONTAL_ALIGNMENT_LEFT, room, fs, Color.WHITE)
	# Match news (Core, TEAM OUT) beside it, in what is left; else your print.
	# What is about to hurt you first (PageWarn): in place of where the ship is,
	# beside the seconds until you are called back.
	var warn_x := x + tw + 22.0 if st.bad else x
	PageWarn.page(_strip.get_viewport_rect(), Rect2(warn_x, 7.0, right - warn_x - 8.0, 26.0))
	if PageWarn.on():
		return
	var beside: String = _news[0] if not _news.is_empty() else ("" if st.bad else print_line())
	if beside != "":
		var nx := x + tw + 22.0
		var nroom := right - nx - 6.0
		if nroom > 120.0:
			var nf := 14
			while nf > 10 and font.get_string_size(beside, HORIZONTAL_ALIGNMENT_LEFT, -1, nf).x > nroom:
				nf -= 1
			_strip.draw_line(Vector2(nx - 11, 9), Vector2(nx - 11, STRIP_H - 9), Color(1, 1, 1, 0.35), 1.0)
			_strip.draw_string(font, Vector2(nx, 25), beside, HORIZONTAL_ALIGNMENT_LEFT, nroom, nf, Color("f0e442"))


## In the yard its own name is enough: the line beside it says where it is.
static func _short_name(s: Node) -> String:
	return str(s.design.name if RefitYard.in_yard(s) else s.display_name()).to_upper()
