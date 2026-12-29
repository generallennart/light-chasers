extends Control
## The shipyard (Y at your base): pick a ship by category, see it from above
## with its parts, what it is for and what it costs, and print it. Also takes
## a parked spare or a free crew seat, and shows the print queue.
##
## Drawn by hand (one Control, hit rects), so it reads like a game screen,
## not a settings list. Colourblind rule: state is always text + shape, never
## colour alone. Materials show their shapes (square Ferrite, droplet Volatiles).

var hud: Control                      # econ_hud.gd (fonts, icons, econ access)
var category := "Farming"
var selected := ""
var _user_picked := false             # set once the player clicks a card or category
var _hits: Array = []                 # [Rect2, Callable]
var _scroll := 0
var _font: Font

const W := 1040.0
const MINE_W := 162.0   # CHANGE MY SHIP with its gap
const H := 640.0
const CARD := Vector2(278, 150)
# The look of the start page (menu_look.gd): one ground, thin edges, round corners. A frame means
# it can be pressed; the one pale plate is the thing to press next.
const BG := Color(MenuLook.PLATE, 1.0)
const LINE := MenuLook.EDGE
const TEXT := MenuLook.WORD
const DIM := MenuLook.SOFT
const ACCENT := MenuLook.SKY
const PANE := Color(0.085, 0.105, 0.155, 1.0)   # a field on the page that is not a button
const WARN := Color("ffb000")
const PURPOSE := "Print a new ship, or take one that is here."   # one line, what this page is for (specs/dock-pages-plan.md)
const SURVEY := "Deep survey"         # not ships: find a beaten or hidden team (deep_survey.gd)
var at_glance := Rect2()                # the kit page's button to its sheet
const BASE_KIT := "Field post"         # no ship either: a base to unfold in space (field_post.gd)
const MARKET := "Market"              # the base's own (home_market.gd). Its Sell buttons were the page's first bright ones: start goods went at half price
const YOUR_BASE := "Your base"         # what a team adds to its Outpost (roof.gd)
const CATEGORY_ORDER := ["Farming", "Allrounder", "Offensive", "Defensive", "Scouting", "Boarding", "Frame", "Your designs", "Team designs", BASE_KIT, YOUR_BASE, MARKET, SURVEY]   # ships first
const ROLE := {
	"Farming": "Mines asteroids and hauls ore home. Pays for everything else.",
	"Allrounder": "A bit of everything: guns, shields, some cargo.",
	"Offensive": "Hits hard, breaks parts. Thin armour.",
	"Defensive": "Shields and armour. Holds a line, guards farmers.",
	"Scouting": "Fast, long sensors. Finds Cores and enemy farmers.",
	"Boarding": "Delivers crew into enemy ships.",
	"Frame": "Bare frames to fill in later at a dock.",
	"Your designs": "Ships you saved in the builder.",
	"Team designs": "Ships your teammates designed and printed this match.",
	"Market": "Your base buys and sells here. An Exchange always pays more and charges less.",
	"Your base": "What your team builds onto the roof of its Outpost.",
	"Deep survey": "Find a team that is beaten or hiding. They are told at once.",
}


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_STOP
	size = Vector2(W, H)


func open() -> void:
	visible = true
	econ().ask_team_designs.rpc_id(1)
	size = Vector2(W, H)
	position = ((get_viewport_rect().size - size) * 0.5).floor()
	if FirstOre.stands(econ().arena):
		_miner_pick()
	elif FirstOre.pays_for(econ().arena) != "" and not _user_picked:
		_named_pick(FirstOre.pays_for(econ().arena))
	elif not _user_picked:
		_default_pick()
	if selected == "":
		var l := _designs(category)
		selected = l[0] if not l.is_empty() else ""


## "First: ore. The shipyard prints a miner." is the line: the yard opens on the miners
## (vision, 29 Dec), on the cheapest the team can pay, else the cheapest.
func _miner_pick() -> void:
	var me := _me()
	var best_key := Vector2(INF, INF)
	for n in _designs("Farming") if not me.is_empty() else []:
		var q: Dictionary = econ().quote(int(me.team), n)
		var key := Vector2(0.0 if q.full else (1.0 if q.ok else 2.0), float(q.value))
		if DesignLib.get_design(n).cells.any(func(c): return c[0] == "mining") and (key.x < best_key.x or key.x == best_key.x and key.y < best_key.y):
			best_key = key
			category = "Farming"
			selected = n


## "Your team's store pays for a Ranger.": it opens on that ship.
func _named_pick(ship: String) -> void:
	for cat: String in CATEGORY_ORDER:
		if not cat in [BASE_KIT, YOUR_BASE, MARKET, SURVEY] and ship in _designs(cat):
			category = cat
			selected = ship
			return
	_default_pick()


## QA r8: with no spare left, the yard opened on the Gleaner (no guns, no jump
## drive) and printing it stranded the player at home. Open on the cheapest
## ship that can fight AND leave the system, preferring one the team can pay.
## Never on a boarding ship: the Needle is a capsule for one trip (vision, 24 Dec).
func _default_pick() -> void:
	var me := _me()
	if me.is_empty():
		return
	# Your own ships first (vision, cold run 4): the last one you saved.
	var own := _designs("Your designs")
	if not own.is_empty():
		var cfg := ConfigFile.new()
		var last := str(cfg.get_value("builder", "last_saved", "")) if cfg.load("user://builder.cfg") == OK else ""
		category = "Your designs"
		selected = last if last in own else own[0]
		return
	var team: int = me.team
	var best := ""
	var best_key := Vector2(INF, INF)
	for cat in CATEGORY_ORDER:
		if cat in [BASE_KIT, YOUR_BASE, MARKET, SURVEY, "Boarding", "Frame", "Your designs", "Team designs"]:
			continue
		for n in _designs(cat):
			var d := DesignLib.get_design(n)
			if not has_guns(d) or jump_note(d, _galaxy()) != "":
				continue
			var q: Dictionary = econ().quote(team, n)
			var key := Vector2(0.0 if q.full else (1.0 if q.ok else 2.0), float(q.value))
			if key.x < best_key.x or (key.x == best_key.x and key.y < best_key.y):
				best_key = key
				best = n
				category = cat
	if best != "":
		selected = best


func _galaxy() -> bool:
	var a: Node = econ().arena
	return "galaxy" in a and a.galaxy != null


static func has_guns(d: Dictionary) -> bool:
	for c in d.cells:
		if DesignLib.is_weapon(c[0]):
			return true
	return false


## "" when the ship can jump between systems as printed. In galaxy matches
## the yard fits a jump drive S to designs without one (see economy print),
## so this checks the fitted design.
static func jump_note(d: Dictionary, galaxy := true) -> String:
	if not galaxy:
		return ""   # one-system matches: nowhere to jump to
	d = MatchRules.with_jump_drive(d)
	var reach := 0
	for c in d.cells:
		reach = maxi(reach, int(Defs.MODULES[c[0]].get("jump", 0)))
	if reach == 0:
		return "NO JUMP DRIVE: can't leave this system"
	if d.cells.size() > reach:   # one entry per part, as ShipSystems.can_jump_size counts
		return "JUMP DRIVE TOO SMALL: can't leave this system"
	return ""


## The jump drive the yard adds to this design in a galaxy match ("" = none).
static func jump_fit(d: Dictionary) -> String:
	var fitted := MatchRules.with_jump_drive(d)
	if fitted.cells.size() == d.cells.size():
		return ""
	var kind: String = fitted.cells[fitted.cells.size() - 1][0]
	return "Jump drive L" if kind == "jump_l" else "Jump drive S"


const NO_SHIP := "A BASE, NOT A SHIP: no thrusters"

## Warning lines for a card/detail: what this ship cannot do.
static func lacks(d: Dictionary, galaxy := true) -> Array:
	if Economy.base_design(d):
		return [NO_SHIP]
	var out := []
	var j := jump_note(d, galaxy)
	if j != "":
		out.append(j)
	# A frame that can't fly says so first; "READY TO PRINT" alone sold one.
	var fams: Array = d.cells.filter(func(c): return not (c.size() > 7 and c[7])).map(func(c): return Defs.family(c[0]))
	if not "thruster" in fams:
		out.push_front("NO THRUSTERS: can't move")
	if not "reactor" in fams:
		out.push_front("NO REACTOR: has no power")
	if not fams.any(func(f): return f in Defs.BRAINS):
		out.push_front("NO COCKPIT: nobody can fly it")
	if not has_guns(d):
		out.append("NO GUNS: can't fight")
	var loose := DesignLib.loose_count(d)
	if loose > 0:
		out.append("%d PART%s NOT ATTACHED: not printed" % [loose, "" if loose == 1 else "S"])
	return out


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP] and _take_area.has_point(event.position):
			_take_scroll += 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1   # kept in bounds when drawn
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll += 1
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scroll = maxi(0, _scroll - 1)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			for h in _hits:
				if h[0].has_point(event.position):
					h[1].call()
					break
		accept_event()


func econ() -> Node:
	return hud.econ()


func _me() -> Dictionary:
	return econ().arena.crew.get(multiplayer.get_unique_id(), {})


func _designs(cat: String) -> Array:
	if cat == "Your designs":
		return DesignLib.names().filter(func(n): return not DesignLib.is_preset(n) and n != "Outpost")
	if cat == "Team designs":
		return econ().team_designs.keys()
	return DesignLib.group(cat)


# --- Drawing ----------------------------------------------------------------------

func _draw() -> void:
	_hits.clear()
	short_said.clear()
	var me := _me()
	if me.is_empty():
		return
	_plate(Rect2(Vector2.ZERO, size), BG, Color(LINE, 0.45), 1, 6)
	# Header: title + team store.
	_title(Vector2(18, 32), "SHIPYARD", 24)
	# A team with no ship and no power reads its clock here too: this is where
	# it launches the ship that stops it (the HUD's plate is behind the yard).
	var rules = econ().arena.get("match_rules")
	var dark: Array = rules.dark_lines(int(me.team)) if rules else []
	var mine := RefitBar.my_ship(econ().arena)   # docked, and you are its pilot
	var away := _own_away() if mine == null else false
	var head_end := W - 282.0 - (MINE_W if mine != null or away else 0.0)
	PageWarn.page(get_global_rect(), Rect2(global_position + Vector2(150, 13), Vector2(head_end - 160.0, 26)))
	var along: Array = DrawLine.of(econ().arena).to_join() if DrawAlong.on() and MatchBuilder.of(econ().arena).refusal() == "" else []
	if not PageWarn.on() and dark.is_empty() and not along.is_empty():
		_draw_along(along, head_end)
	elif not PageWarn.on() and dark.is_empty():
		_t(Vector2(150, 30), PURPOSE, DIM, 13)
	elif not PageWarn.on():
		_t(Vector2(150, 30), str(dark[0]), Color(1, 0.8, 0.6), 18)
	_t(Vector2(W - 84, 30), "Y closes", DIM, 13)
	# Design over the match (MatchBuilder): why not is said before the click.
	var wait := MatchBuilder.of(econ().arena).refusal()
	_design_button(Rect2(W - 282, 10, 186, 28), "DESIGN A SHIP", wait == "", "")
	if mine != null:
		_design_button(Rect2(W - 282 - MINE_W, 10, MINE_W - 8, 28), "CHANGE MY SHIP", wait == "", "", mine)
	elif away:   # not simply missing (cold run, 29 Dec)
		_design_button(Rect2(W - 282 - MINE_W, 10, MINE_W - 8, 28), "CHANGE MY SHIP", false, "")
		_t(Vector2(W - 282 - MINE_W, 52), "dock to change your ship", DIM, 12)
	if wait != "":
		_wrap(Vector2(W - 282, 58), wait, 270.0, TEXT, 12)   # amber is for what you can mend here
	var have: Dictionary = econ().team_refined(me.team)
	var hx := 18.0
	_icon(Vector2(hx + 7, 52), "ferrite", 13)
	hx += 18 + _t(Vector2(hx + 18, 57), "%d Ferrite" % int(have.get("ferrite", 0.0)), TEXT, 15) + 16
	_icon(Vector2(hx + 7, 52), "volatiles", 13)
	hx += 18 + _t(Vector2(hx + 18, 57), "%d Volatiles" % int(have.get("volatiles", 0.0)), TEXT, 15) + 16
	var owed := int(hud.view.snap.get("owed", {}).get(me.team, 0.0))
	if owed > 0:   # said where it can be spent (vision, 29 Dec)
		hx += _t(Vector2(hx, 57), "+%d waits: store full" % owed, TEXT, 13) + 16
	var home := _home(me.team)
	if _survey() != null or not home.is_empty():   # the market and the survey cost Scrip: same coin as on the store plate, with its name
		draw_arc(Vector2(hx + 7, 52), 6.0, 0.0, TAU, 20, Color("d8d4c8"), 2.0)
		draw_circle(Vector2(hx + 7, 52), 2.2, Color("d8d4c8"))
		hx += 18 + _t(Vector2(hx + 18, 57), "%s Scrip" % Items.num(_scrip(me.team)), TEXT, 15) + 8
		if not home.is_empty():
			_t(Vector2(hx, 57), "+%d a minute" % int(_rate(home)), DIM, 12)
	var door := _outpost_to_enter(me)
	if door != null:
		_button(Rect2(W - 282, 45, 270, 21), "WALK INTO THE OUTPOST", _walk_in.bind(door.ship_id))
	draw_line(Vector2(12, 70), Vector2(W - 12, 70), Color(LINE, 0.6), 1.0)
	var dy := _draw_dock(Rect2(12, 74, W - 24, DOCK_HIGH), me)   # in a fight the ships at your dock come first
	_draw_categories(Rect2(12, 80 + dy, 160, 380))
	if category == BASE_KIT:
		_draw_kit(Rect2(182, 80 + dy, W - 194, 380), me.team)
	elif category == YOUR_BASE:
		_draw_base(Rect2(182, 80 + dy, W - 194, 380), me)
	elif category == MARKET:
		_draw_market(Rect2(182, 80 + dy, W - 194, 380), me.team)
	elif category == SURVEY and _survey() != null:
		_draw_survey(Rect2(182, 80 + dy, W - 194, 380), me.team)
	else:
		_draw_cards(Rect2(182, 80 + dy, 2 * (CARD.x + 8), 380), me.team)
		_draw_detail(Rect2(W - 282, 80 + dy, 270, 380), me.team)
		_draw_board(Rect2(182, 80 + dy + 344, 2 * CARD.x + 8, 40), me)
	draw_line(Vector2(12, 470 + dy), Vector2(W - 12, 470 + dy), Color(LINE, 0.6), 1.0)
	_draw_take(Rect2(12, 478 + dy, 400, 150 - dy), me)
	if Defs.game_time() < _no_till and _no_words(_no_sid) == _no_line:   # gone once it is no longer true
		var w := _font.get_string_size(_no_line, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 20.0
		var no := Rect2(clampf(_no_at.position.x, 8.0, maxf(8.0, W - 8.0 - w)), _no_at.end.y + 1.0 if _no_at.position.y < 140.0 else _no_at.position.y - 25.0, w, 24.0)
		_plate(no, Color(0.04, 0.05, 0.08, 1.0), LINE)
		_t(no.position + Vector2(10, 17), _no_line, TEXT, 13)
	_draw_queue(Rect2(424, 478 + dy, W - 436, 150 - dy), me.team)


## What the nearest Exchange pays for just now (vision 28 Dec): a notice board,
## not an order. Its own short words, no mark on any map, and only here.
## On since v0.23 with a delivery at 3 times its goods: at 2.8 whole trips by hand brought
## 28, 28 and 38 Scrip a minute, the mark is 30 to 40. Net.settings.contract_board = false or
## --off=contract_board takes it away; the Exchange's own page has the contracts either way.
func _draw_board(r: Rect2, me: Dictionary) -> void:
	load_said.clear()
	if not bool(Net.settings.get("contract_board", true)):
		return
	var near := nearest_exchange(hud.view.snap.get("merchants", {}).get("stations", []), econ().team_bases(int(me.team)), econ())
	if near.is_empty():
		return
	var st: Array = near[0]
	var x := r.position.x + _t(r.position + Vector2(0, 13), "CONTRACTS", DIM, 13) + 10.0
	_t(Vector2(x, r.position.y + 13), "%s, %s" % [st[0], "in your system" if near[1] == 0 else "%d jump%s away" % [near[1], "" if near[1] == 1 else "s"]], TEXT, 13)
	if st[5].is_empty():
		_t(r.position + Vector2(0, 33), "None open just now.", DIM, 13)
		return
	var mine: Array = hud.view.snap.get("ships", {}).get(int(me.get("ship", 0)), [])
	var wide := r.size.x / Merchants.MAX_QUESTS
	for i in mini(st[5].size(), Merchants.MAX_QUESTS):
		var q: Array = st[5][i]
		var at := Vector2(r.position.x + i * wide, r.position.y + 33)
		var pays := "%s Scrip" % Items.num(q[3])
		at.x += _t(at, Merchants.short_words(q[2]), TEXT, 13) + 8.0
		at.x += _t(at, pays, ACCENT, 13) + 8.0
		if q[1] != "deliver":
			continue
		if mine.size() > 18 and int(q[0]) in mine[18]:
			_t(at, "ABOARD", TEXT, 13)
			load_said.append("ABOARD")
			continue
		var why := load_word(econ(), econ().arena.ships.get(int(me.get("ship", 0))), q[6], float(q[7]))
		load_said.append(why)
		if why != "LOAD":   # a button that is not there says why (vision asked it, 29 Dec)
			_t(at, why, DIM, 13)
			continue
		var qid := int(q[0])
		_button(Rect2(at.x, at.y - 15, 52, 21), "LOAD", func(): econ().request_contract_load.rpc_id(1, qid))


var load_said := []   # guard: what each delivery on the board says, this frame


## LOAD, or in two or three words why not.
static func load_word(e: Node, s: Node, item: String, n: float) -> String:
	if s == null or e.is_base(s) or e.docked_base(s) == null:
		return "dock to load"
	if e.load_why(s, item, n) == "":
		return "LOAD"
	var have: float = e.store().count(e.docked_base(s), item)
	return "base has %s" % Items.num(floorf(have)) if have + 0.001 < n else "no room aboard"


## [station row, jumps] of the Exchange nearest to a team's first base, or [].
static func nearest_exchange(stations: Array, bases: Array, e: Node) -> Array:
	var g = e.arena.get("galaxy")
	if g == null or bases.is_empty():
		return []
	var home: int = e.sys_of(bases[0])
	var best := []
	for st in stations:
		var way: Array = [] if int(st[6]) == home else g.route(home, int(st[6]))
		if (int(st[6]) == home or not way.is_empty()) and (best.is_empty() or way.size() < best[1]):
			best = [st, way.size()]
	return best


## Your Outpost, when you are docked at it and not inside it yet.
func _outpost_to_enter(me: Dictionary) -> Node:
	var arena: Node = econ().arena
	if arena.match_rules == null:
		return null
	var here = arena.ships.get(me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0))
	for id in arena.ships:
		if arena.match_rules.can_walk_in(here, arena.ships[id]):
			return arena.ships[id]
	return null


# --- The base's own market (home_market.gd; only when passive Scrip is on) ---------

## [Scrip a minute from the base, peers home, value it can sell, value it can take]
func _home(team: int) -> Array:
	return hud.view.snap.get("home", {}).get(team, [])


## Scrip a minute from home.
func _rate(home: Array) -> float:
	return float(home[0]) + (HomeMarket.HOME_PER_MIN * home[1].size() if float(home[0]) > 0.0 else 0.0)


func _scrip(team: int) -> float:
	return float(hud.view.snap.get("merchants", {}).get("scrip", {}).get(team, 0.0))


func _draw_market(r: Rect2, team: int) -> void:
	var home := _home(team)
	if home.is_empty():
		return
	var purse := _scrip(team)
	var works: bool = float(home[0]) > 0.0
	_t(r.position + Vector2(0, 14), ROLE[MARKET], DIM, 13)
	var have: Dictionary = econ().team_refined(team)
	var y := r.position.y + 26.0
	for m: String in HomeMarket.GOODS:
		var row := Rect2(r.position.x, y, r.size.x, 58)
		_plate(row, PANE)
		_icon(row.position + Vector2(24, 28), m, 16)
		_t(row.position + Vector2(44, 34), Items.label(m), TEXT, 16)
		_t(row.position + Vector2(160, 34), "%s in store" % Items.num(have.get(m, 0.0)), DIM, 13)
		_offer(Rect2(row.end.x - 390, y + 14, 186, 30), m, true, works, purse, float(home[2]), have.get(m, 0.0))
		_offer(Rect2(row.end.x - 196, y + 14, 186, 30), m, false, works, purse, float(home[3]), have.get(m, 0.0))
		y += 66.0
	if not works:
		_t(Vector2(r.position.x, y + 14), "CLOSED: your base has no working dock", WARN, 13)
		return
	_t(Vector2(r.position.x, y + 14), "It still sells goods worth %d and buys %d, +%d a minute. You pay 150 %%, you get 50 %%." % [int(home[2]), int(home[3]), int(HomeMarket.FLOW_PER_MIN)], DIM, 13)


## One market button: up to STEP units, fewer when purse, market or store hold
## fewer, and the reason instead of a price when there is nothing to trade.
func _offer(b: Rect2, kind: String, buy: bool, works: bool, purse: float, market: float, have: float) -> void:
	var per := HomeMarket.price(kind, buy)
	var by_market := floorf(market / float(EconDefs.MATERIALS[kind].value))
	var by_us := floorf(purse / per) if buy else floorf(have)
	var n := minf(HomeMarket.STEP, minf(by_market, by_us))
	if not works or n < 5.0:
		var why := "Closed" if not works else (("Market sold out" if buy else "Market is full") if by_market < 5.0 else ("Needs more Scrip" if buy else "None in store"))
		_choice(b, why, false, Callable())
		return
	_choice(b, "%s %s: %s Scrip" % ["BUY" if buy else "SELL", Items.num(n), Items.num(roundf(n * per))], true,
		func(): econ().request_home_trade.rpc_id(1, kind, n, buy))


## A button that is dim and dead while `on` is false.
func _choice(b: Rect2, label: String, on: bool, f: Callable) -> void:
	if on:
		_button(b, label, f)
		return
	_off(b, label)


const REST_TOP := 118.0   # from the bottom edge up: PRINT 48, EDIT THIS DESIGN 32, BUY THE REST 32 and the gaps

## BUY THE REST: what the store still lacks for this ship, in one click, with
## the reason and the wait when not all of it can be had. Returns the block's height.
func _draw_rest(r: Rect2, team: int, design: String, cost: Dictionary, top: float) -> float:
	var home := _home(team)
	if home.is_empty() or float(home[0]) <= 0.0:
		return 0.0
	var rest := HomeMarket.rest_of(econ().team_refined(team), cost)
	if rest.units.is_empty():
		return 0.0
	var purse := _scrip(team)
	var by_market: float = float(home[2])
	var by_scrip: float = purse / HomeMarket.BUY_AT
	var got: float = minf(rest.value, minf(by_market, by_scrip))
	var whole: bool = got >= rest.value - 0.5
	var why := ""
	var short := ""
	if not whole:
		var rate: float = float(home[0]) + HomeMarket.HOME_PER_MIN * home[1].size()
		if by_market < by_scrip:
			var wait := _wait((rest.value - by_market) / HomeMarket.FLOW_PER_MIN * 60.0)
			why = "The market has %d of the %d value you need. It restocks the rest in %s." % [int(by_market), int(rest.value), wait]
			short = "The market has the rest in %s." % wait
		else:
			var wait := _wait((rest.scrip - purse) / maxf(rate, 1.0) * 60.0)
			why = "The rest costs %d Scrip, you have %d. You earn that in %s." % [int(rest.scrip), int(purse), wait]
			short = "You earn the rest in %s." % wait
	# Above EDIT THIS DESIGN and PRINT.
	var b := Rect2(r.position.x + 12, r.end.y - REST_TOP, r.size.x - 24, 32)
	var label := "BUY THE REST: %d SCRIP" % int(rest.scrip) if whole else (("BUY WHAT %s: %d SCRIP" % ["IT HAS" if by_market < by_scrip else "YOU CAN", int(got * HomeMarket.BUY_AT)]) if got >= 10.0 else "BUY THE REST: %d SCRIP" % int(rest.scrip))
	_choice(b, label, got >= 10.0, func(): econ().request_home_trade.rpc_id(1, "", 0.0, true, design))
	if why == "":
		return REST_TOP + 6.0
	if b.position.y - 6.0 - _lines(why, r.size.x - 24, 12) * 16.0 < top:
		why = short
	var lines := _lines(why, r.size.x - 24, 12)
	if b.position.y - 6.0 - lines * 16.0 < top - 4.0:   # no room left under the warnings: they go first
		return REST_TOP + 6.0
	_wrap(Vector2(b.position.x, b.position.y - 6 - (lines - 1) * 16), why, b.size.x, DIM, 12)
	return REST_TOP + 6.0 + lines * 16.0


static func _wait(secs: float) -> String:
	return "%d s" % ceili(secs) if secs < 90.0 else "%d min" % ceili(secs / 60.0)


func _lines(s: String, width: float, sz: int) -> int:
	var n := 1
	var line := ""
	for w in s.split(" "):
		var tryl := (line + " " + w).strip_edges()
		if _font.get_string_size(tryl, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > width and line != "":
			n += 1
			line = w
		else:
			line = tryl
	return n


func _draw_categories(r: Rect2) -> void:
	var y := r.position.y
	var cats := CATEGORY_ORDER.filter(func(cat: String) -> bool: return not _designs(cat).is_empty() or (cat == BASE_KIT and FieldPost.switched_on()) \
		or (cat == YOUR_BASE and Roof.here(econ().arena)) or (cat == MARKET and not _home(int(_me().team)).is_empty()) \
		or (cat == SURVEY and _survey_open(int(_me().team))))
	var later: bool = _survey() != null and not SURVEY in cats
	var step := minf(38.0, (r.size.y - (SURVEY_ROOM if later else 0.0)) / cats.size())
	cats_said = cats
	for cat: String in cats:
		var row := Rect2(r.position.x, y, r.size.x, step - 4.0)
		var on: bool = cat == category
		var over := row.has_point(get_local_mouse_position())
		_plate(row, MenuLook.KEY_OVER if on else Color(MenuLook.KEY_OVER, 0.6) if over else MenuLook.KEY)
		if on:
			_plate(Rect2(row.position, Vector2(4, row.size.y)), ACCENT, Color.TRANSPARENT, 0, 2)
		_t(row.position + Vector2(14, row.size.y * 0.5 + 5.0), cat, TEXT if on or over else DIM, 15)
		var c: String = cat
		_hits.append([row, func():
			category = c
			_scroll = 0
			_user_picked = true
			var l := _designs(c)
			selected = l[0] if not l.is_empty() else ""])
		y += step
	if later:   # no button: nothing to press yet. A line of its own, and what opens it
		draw_line(Vector2(r.position.x, y + 4), Vector2(r.end.x, y + 4), Color(LINE, 0.4), 1.0)
		_t(Vector2(r.position.x + 14, y + 24), SURVEY, DIM, 15)
		_wrap(Vector2(r.position.x + 14, y + 42), SURVEY_LATER, r.size.x - 14, DIM, 12)


const SURVEY_LATER := "Opens once a team is nearly beaten or hides."
const SURVEY_ROOM := 72.0
var cats_said := []   # guard: the left column

## Can a survey be bought, is one running, or was there one? Then it has its page.
func _survey_open(team: int) -> bool:
	var sv := _survey()
	if sv == null:
		return false
	return category == SURVEY or range(sv.rules.teams).any(func(on: int) -> bool: return on != team and not sv.shut_why(team, on) in ["shut", "out"])


## The field post kit: its picture, what it is for, its price, what is left to do.
func _draw_kit(r: Rect2, team: int) -> void:
	_plate(r, PANE)
	var d := FieldPost.design()
	silhouette(self, Rect2(r.position + Vector2(20, 20), Vector2(200, 340)), d, [], team)
	var x := r.position.x + 250.0
	var y := r.position.y + 34.0
	_title(Vector2(x, y), "FIELD POST KIT", 21)
	y = _wrap(Vector2(x, y + 28), "A small base for open space: a dock that mends and rearms, a refinery, four storages, two lasers and two point defence guns. Your forward base near a fight, or beside ore too far from home. Add to it later.", r.size.x - 270.0, TEXT, 14) + 6
	var key := Keybinds.label("kit")
	for l: Array in [["1.  Print it here (%d s)." % int(EconDefs.print_time(FieldPost.KIT_VALUE))],
			["2.  Dock here with one empty storage room and load it at the helm:", key],
			["3.  Fly to the place, slow down and hold", key, ". It takes %d s: stay close." % int(FieldPost.UNFOLD_TIME)]]:
		var lx := x
		for i in l.size():
			lx += _cap(Vector2(lx + 8.0, y + 21.0), l[i], 13) + 12.0 if i == 1 else _t(Vector2(lx, y + 21.0), l[i], DIM, 14)
		y += 25.0
	y += 24.0
	var posts: int = econ().team_bases(team).filter(func(b): return FieldPost.is_post(b)).size()
	var waiting := 0
	var kits: Dictionary = hud.view.snap.get("kits", {})
	for id in kits:
		var b = econ().arena.ships.get(id)
		if b != null and b.team == team:
			waiting += int(kits[id])
	_t(Vector2(x, y), "Your team has %d of %d posts.%s" % [posts, FieldPost.MAX_POSTS, "  Kits waiting at the yard: %d" % waiting if waiting > 0 else ""], TEXT, 14)
	y += 28.0
	var have: Dictionary = econ().team_refined(team)
	var cost := FieldPost.cost_of(FieldPost.KIT_VALUE)
	var cx := x
	var ok := true
	for m in cost:
		var short: bool = float(have.get(m, 0.0)) + 0.5 < cost[m]
		ok = ok and not short
		_icon(Vector2(cx + 7, y - 5), m, 13)
		cx += 18 + _need(Vector2(cx + 18, y), "%d" % int(cost[m]), short, 15) + 16
	# The bar and the word every ship's card has.
	var q: Dictionary = {"cost": cost, "have": have, "value": FieldPost.KIT_VALUE, "full": ok}
	var bar := Rect2(x, y + 14.0, 300.0, 8.0)
	draw_rect(bar, Color(1, 1, 1, 0.08))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * EconDefs.paid_share(q), bar.size.y)), ACCENT if ok else Color(ACCENT, 0.55))
	_t(Vector2(x, y + 40.0), "READY TO PRINT" if ok else "It prints as far as your store reaches, then waits.", TEXT if ok else DIM, 13)
	var b2 := Rect2(x, r.end.y - 54, 300, 38)
	at_glance = Rect2(x + 312, b2.position.y, 200, 38)
	_button(at_glance, "AT A GLANCE: pictures", func(): GlanceSheet.open_in_match(self, "post"))
	if posts + waiting >= FieldPost.MAX_POSTS:
		_off(b2, "Your team has all it may have")
	else:
		_button(b2, "PRINT THE KIT", func(): econ().post_action.rpc_id(1, "print"), ok, 16)


## The Outpost you are docked at or in, from above, and one row per addition.
func _draw_base(r: Rect2, me: Dictionary) -> void:
	var arena: Node = econ().arena
	var here = arena.ships.get(me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0))
	var b: Node = null
	if here != null:
		b = here if econ().is_base(here) else econ().docked_base(here)
	if b == null or not Roof.has(b):
		_t(r.position + Vector2(0, 14), "Dock at your Outpost to add to it.", DIM, 14)
		return
	var info: Dictionary = hud.view.snap.get("roofs", {}).get(b.ship_id, {})
	var mine: Array = info.get("own", [])
	var todo: Dictionary = info.get("todo", {})
	_t(r.position + Vector2(0, 14), ROLE[YOUR_BASE], DIM, 13)
	var plan := Rect2(r.position.x, r.position.y + 30, 300, 330)
	var x := plan.end.x + 24.0
	var y := r.position.y + 44.0
	if Roof.ADDITIONS.size() > Roof.PLACES:   # else there is no choice to make
		_t(Vector2(x, y), "%d places, %d used" % [Roof.PLACES, mine.size()], TEXT, 15)
		y += 14.0
	else:
		y -= 16.0
	var over := ""
	var have: Dictionary = econ().team_refined(b.team)
	for what: String in Roof.ADDITIONS:
		var a: Dictionary = Roof.ADDITIONS[what]
		var says: PackedStringArray = str(a.line).split("\n")
		var row := Rect2(x, y, r.end.x - x, 41 + 17 * says.size())
		if row.has_point(get_local_mouse_position()):
			over = what
		_plate(row, MenuLook.KEY_OVER if over == what else PANE)
		if what in mine:
			_plate(Rect2(row.position, Vector2(4, row.size.y)), ACCENT, Color.TRANSPARENT, 0, 2)
		_t(row.position + Vector2(14, 24), a.name, TEXT, 16)
		var full: bool = what == "storage" and Storage.current.room_for(b, "ferrite") < 1.0
		for k in says.size():
			_t(row.position + Vector2(14, 45 + 17 * k), says[k] + (". Your store is full." if full and k == says.size() - 1 else ""), TEXT if full else DIM, 13)   # why now, as a fact
		var cost := FieldPost.cost_of(float(a.price))
		var cx := row.end.x - 236.0
		for m in cost:
			_icon(Vector2(cx, row.position.y + 28), m, 12)
			cx += 16 + _need(Vector2(cx + 11, row.position.y + 33), "%d" % int(cost[m]), not what in mine and float(have.get(m, 0.0)) + 0.5 < cost[m], 14) + 12
		if not what in mine:
			_t(Vector2(row.end.x - 243.0, row.position.y + 51.0), "%d s" % ceili(EconDefs.print_time(float(a.price))), DIM, 12)
		var button := Rect2(row.end.x - 118, row.position.y + 12, 108, 34)
		var word := ""
		if todo.has(what):
			word = "Building, %d s" % int(todo[what])
		elif what in mine:
			word = "Built"
		elif mine.size() >= Roof.PLACES:
			word = "No place left"
		if word == "":
			var id: int = b.ship_id
			_button(button, "ADD", func(): econ().add_to_base.rpc_id(1, id, what))
		else:
			_off(button, word)
		y += row.size.y + 6.0
	var waits: bool = not todo.is_empty() and EconDefs.value_of(have) < 20.0
	_t(Vector2(x, y + 16), "It waits for materials." if waits else "Paid from your base's storage as it grows.", WARN if waits else DIM, 13)
	_draw_roof(plan, b, mine, over)


## The Outpost from above as it looks, what is added in its colour, a free place as an
## outline; the row under the mouse lights its place.
func _draw_roof(r: Rect2, b: Node, mine: Array, over: String) -> void:
	var mn := Vector2(1e9, 1e9)
	var mx := -mn
	for c: Vector3i in b.cell_owner:
		mn = mn.min(Vector2(c.x, c.z))
		mx = mx.max(Vector2(c.x, c.z))
	var n := mx - mn + Vector2.ONE
	var px := floorf(minf(r.size.x / n.x, r.size.y / n.y))
	var o := r.position + Vector2((r.size.x - n.x * px) * 0.5, 0.0)
	var pic := ShipPortrait.of(b.design, b.team, true)
	if pic != null:
		var side := maxf(n.x, n.y) * px
		draw_texture_rect(pic, Rect2(o + (n * px - Vector2.ONE * side) * 0.5, Vector2.ONE * side), false)
	elif DisplayServer.get_name() != "headless" and not ShipPortrait.me().taken.is_connected(queue_redraw):
		ShipPortrait.me().taken.connect(queue_redraw)
	for c: Vector3i in b.cell_owner:
		if pic == null and c.y == 0 and not b.ghost[b.cell_owner[c]]:
			draw_rect(Rect2(o + (Vector2(c.x, c.z) - mn) * px, Vector2(px - 1, px - 1)), Color(0.24, 0.29, 0.34))
	for what in Roof.ADDITIONS:
		for i in Roof.parts_of(b, what):
			var cells: Array = b.cells_of(i)
			var box := Rect2()
			for c: Vector3i in cells:
				var cell := Rect2(o + (Vector2(c.x, c.z) - mn) * px, Vector2(px, px))
				box = cell if box.size == Vector2.ZERO else box.merge(cell)
			if not b.ghost[i]:
				draw_rect(box.grow(-1.0), Color(Defs.MODULES[b.types[i]].color))
			else:
				draw_rect(box.grow(-1.0), Color(0.05, 0.07, 0.1, 0.55 if pic != null else 1.0))
				draw_rect(box.grow(-1.0), Color(TEXT, 0.9) if what in mine else Color(ACCENT, 0.7), false, 1.0)
			if what == over:
				draw_rect(box, Color("fffbe8"), false, 2.0)
		# Its name under it (a place at the back edge has room below the base).
		var spots := {}
		for i in Roof.parts_of(b, what):
			var c: Vector3i = b.cells[i]
			var key: String = b.zone_of[i]
			var at := o + (Vector2(c.x, c.z) - mn) * px
			spots[key] = at if not spots.has(key) else Vector2(minf(at.x, spots[key].x), maxf(at.y, spots[key].y))
		for key in spots:
			var sz := DesignLib.footprint(b.types[Roof.parts_of(b, what)[0]], 0)
			var at: Vector2 = spots[key] + Vector2(0, px * sz.z + 14.0)
			var word: String = Roof.ADDITIONS[what].name
			draw_rect(Rect2(at + Vector2(-2, -12), Vector2(_font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 6, 16)), Color(0.05, 0.07, 0.1, 0.85))
			_t(at, word, TEXT, 12)


func _survey() -> DeepSurvey:
	var rules = econ().arena.get("match_rules")
	return rules.survey if rules != null else null


## One row per enemy team: what the next survey shows, its price, and either
## the button or in plain words why it is shut.
func _draw_survey(r: Rect2, team: int) -> void:
	var sv := _survey()
	_t(r.position + Vector2(0, 14), ROLE[SURVEY], DIM, 13)
	var y := r.position.y + 26.0
	for on in sv.rules.teams:
		if on == team:
			continue
		var row := Rect2(r.position.x, y, r.size.x, 108)
		var ok := sv.can_buy(team, on)
		_plate(row, PANE)
		draw_rect(Rect2(row.position, Vector2(5, row.size.y)), Color(Clarity.glow(on), 1.0 if ok else 0.45))
		_t(row.position + Vector2(18, 24), "Survey %s" % Clarity.TEAM_NAMES[on % 4], TEXT if ok else DIM, 17)
		_t(row.position + Vector2(18, 45), "%s %s.  Price: %s" % ["Next:" if sv.shut_why(team, on) in ["charging", "wait"] else "Shows", sv.stage_words(sv.stage_next(team, on)),
			sv.price_words(team, on)], TEXT if ok else DIM, 14)
		_wrap(row.position + Vector2(18, 68), sv.card_line(team, on), row.size.x - 210.0, TEXT if ok else DIM, 13)
		var b := Rect2(row.end.x - 164, row.position.y + 36, 148, 34)
		if ok:
			var target: int = on
			_button(b, "SEND SURVEY", func(): sv.request.rpc_id(1, target))
		else:
			_off(b, sv.shut_word(team, on))
		y += 116.0


func _draw_cards(r: Rect2, team: int) -> void:
	var list := _designs(category)
	_t(r.position + Vector2(0, 14), ROLE.get(category, ""), DIM, 13)
	var per_row := 2
	var start := mini(_scroll * per_row, maxi(0, list.size() - 1))
	for k in range(start, list.size()):
		var idx := k - start
		var col := idx % per_row
		var row := idx / per_row
		var at := r.position + Vector2(col * (CARD.x + 8), 26 + row * (CARD.y + 8))
		if at.y + CARD.y > r.end.y + 4:
			break
		_card(Rect2(at, CARD), list[k], team)


var _facts := {}    # design name -> [mark of the design, facts]
var _quotes := {}   # design name -> [ms, team, quote, mark]
const QUOTE_MS := 250

## What stays the same while you look: worked out once per design, not for
## every card and frame (QA 28 Dec: an open yard cost three times a frame's work).
const CHEAPEST := ["CHEAPEST THAT", "FIGHTS AND JUMPS"]
var _cheapest := ["", -1]   # [design, how many designs it was picked from]

## The design of least value with guns that can leave the system, "" when none
## does both. A fact on its card, no order (vision, 29 Dec). A capsule for one
## trip is no answer: Boarding stands out, as when the page opens.
func cheapest() -> String:
	var all := []
	for cat: String in CATEGORY_ORDER:
		if not cat in [BASE_KIT, YOUR_BASE, MARKET, SURVEY, "Boarding", "Frame"]:
			all.append_array(_designs(cat))
	var mark := hash(all)
	if _cheapest[1] != mark:
		var best := ""
		var least := INF
		for n: String in all:
			var d := DesignLib.get_design(n)
			var v := EconDefs.design_value(MatchRules.with_jump_drive(d)) if _fights_and_jumps(d) else INF
			if v < least:
				least = v
				best = n
		_cheapest = [best, mark]
	return _cheapest[0]


func _fights_and_jumps(d: Dictionary) -> bool:
	return has_guns(d) and lacks(d, true).is_empty()


func _facts_of(n: String) -> Dictionary:
	var mark := hash([DesignLib._saved.get(n), DesignLib._remote.get(n), econ().team_designs.get(n), _galaxy()])
	if not _facts.has(n) or _facts[n][0] != mark:
		var d := DesignLib.get_design(n)
		_facts[n] = [mark, {"d": d, "stats": DesignLib.stats(d), "class": DesignLib.class_of(d.cells), "lacks": lacks(d, _galaxy()),
			"fit": jump_fit(d) if _galaxy() else "", "base": Economy.base_design(d), "top": seen_from_top(d), "bill": econ().bill_of(d)}]
	return _facts[n][1]


## What the store pays of it, asked four times a second.
func _quote_of(team: int, n: String) -> Dictionary:
	var q: Array = _quotes.get(n, [])
	if q.is_empty() or q[1] != team or q[3] != _facts[n][0] or Time.get_ticks_msec() - q[0] >= QUOTE_MS + hash(n) % 100:   # not all in one frame
		q = [Time.get_ticks_msec(), team, econ().quote_bill(team, _facts[n][1].bill), _facts[n][0]]
		_quotes[n] = q
	return q[2]


func _card(r: Rect2, n: String, team: int) -> void:
	var on: bool = n == selected
	var over := r.has_point(get_local_mouse_position())
	_plate(r, MenuLook.KEY_OVER if on or over else MenuLook.KEY, LINE)
	if on:   # chosen, as in the left column; a thick pale frame is kept for YOU
		_plate(Rect2(r.position, Vector2(4, r.size.y)), ACCENT, Color.TRANSPARENT, 0, 2)
	var f := _facts_of(n)
	var d: Dictionary = f.d
	silhouette(self, Rect2(r.position + Vector2(8, 8), Vector2(96, 96)), d, f.top, team)
	var q := _quote_of(team, n)
	var cls: String = f["class"]
	if category == "Team designs":
		cls += "  by " + str(econ().team_designs.get(n, "?"))
	_t(r.position + Vector2(112, 24), n, TEXT, 16)
	_t(r.position + Vector2(112, 44), cls.to_upper(), ACCENT, 12)
	var st: Dictionary = f.stats
	_need(r.position + Vector2(112, 62), CrewNeed.head(st.crew), CrewNeed.too_many(st.crew, CrewNeed.people(econ().arena, team)) != "", 12, DIM)
	# In the goods the team holds, never in a value nobody has (vision, 29 Dec);
	# amber only for what is short now.
	var x := r.position.x + 112.0
	var py := r.position.y + 80.0
	var said := {}
	var have: Dictionary = econ().team_refined(team)
	for m in ["ferrite", "volatiles"]:
		var need: float = q.cost.get(m, 0.0)
		if need <= 0.0:
			continue
		var short: bool = float(have.get(m, 0.0)) + 0.5 < need
		said[m] = [Items.num(need), short]
		_icon(Vector2(x + 5, py - 4), m, 10)
		x += 13 + _need(Vector2(x + 13, py), Items.num(need), short, 12) + 8
	_t(Vector2(x, py), "%d s" % int(q.time), DIM, 12)
	price_said[n] = [said, x + 34.0 <= r.end.x]
	if n == cheapest() and not _eaten(n) and not _thin(n) and f.lacks.is_empty():   # a warning takes its place
		_t(r.position + Vector2(112, 96), CHEAPEST[0], TEXT, 11)
		_t(r.position + Vector2(112, 108), CHEAPEST[1], TEXT, 11)
	# Affordability: a bar of how much of the ship storage pays now.
	var frac := EconDefs.paid_share(q)
	var bar := Rect2(r.position + Vector2(8, 114), Vector2(r.size.x - 16, 8))
	draw_rect(bar, Color(1, 1, 1, 0.08))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), ACCENT if q.full else Color(ACCENT, 0.55))
	var state := "READY TO PRINT" if q.full else ("FLIES NOW, %s" % EconDefs.later(q) if q.ok else "NEED MORE MATERIALS")
	_t(r.position + Vector2(8, 140), state, TEXT if q.full else (DIM if q.ok else WARN), 12)
	var miss: Array = (["NO SHIELD"] if _eaten(n) else ["ONE SHIELD"] if _thin(n) else []) + f.lacks
	if not miss.is_empty():
		var short := []
		for m in miss:
			short.append(m.get_slice(":", 0))
		_t(r.position + Vector2(112, 98), "! " + " · ".join(short), WARN, 11)
	elif q.ok and not q.full and EconDefs.later_what(q) != "" and n != cheapest():   # the line under the bar says it too
		_t(r.position + Vector2(112, 98), "later: " + EconDefs.later_what(q, 1), WARN, 11)
	var nn := n
	_hits.append([r, func():
		_user_picked = true
		selected = nn])


var _sure := ["", ""]   # the ship with a STOP you were asked about once, and its fault


## A ship of your own with a must-fix fault asks once more, as the builder does.
func _press_print(n: String) -> void:
	if _sure[0] != n and not DesignLib.is_preset(n):
		for it in DesignLib.check(DesignLib.get_design(n)).issues:
			if it.sev == DesignLib.STOP:
				_sure = [n, str(it.tag)]
				return
	if _sure[0] != n and _eaten(n):
		_sure = [n, "NO SHIELD"]
		return
	_sure = ["", ""]
	econ().ask_print(n)


## Your yard's system has turned to strange matter, or has when this one is done.
func _eaten(n: String) -> bool:
	var team: int = econ().arena.crew.get(multiplayer.get_unique_id(), {}).get("team", -1)
	var f := _facts_of(n)
	return StrangeWarn.eats_print(econ().arena, econ().yard_of(team), f.d, float(_quote_of(team, n).time))


func _thin(n: String) -> bool:
	var team: int = econ().arena.crew.get(multiplayer.get_unique_id(), {}).get("team", -1)
	var f := _facts_of(n)
	return StrangeWarn.one_print(econ().arena, econ().yard_of(team), f.d, float(_quote_of(team, n).time))


func _draw_detail(r: Rect2, team: int) -> void:
	if _sure[0] != selected:
		_sure = ["", ""]
	_plate(r, PANE)
	if selected == "" or not DesignLib.has(selected):
		_t(r.position + Vector2(12, 24), "Pick a ship", DIM, 14)
		return
	var f := _facts_of(selected)
	var d: Dictionary = f.d
	var st: Dictionary = f.stats
	var q := _quote_of(team, selected)
	var many := CrewNeed.too_many(st.crew, CrewNeed.people(econ().arena, team))
	_title(r.position + Vector2(12, 28), selected, 22)
	_t(r.position + Vector2(12, 46), str(f["class"]) + ("" if st.crew.n == 0 or many != "" else " · " + CrewNeed.head(st.crew)), ACCENT, 13)
	silhouette(self, Rect2(r.position + Vector2(75, 52), Vector2(120, 74)), d, f.top, team)
	var y := r.position.y + 138
	var lines := [
		"Value %s  ·  prints in %d s" % [Items.num(q.value), int(q.time)],
		"Top speed %d m/s  ·  turn %d°/s" % [int(st.top_speed), int(st.turn_deg)],
	]
	if st.cp_cost > st.cp_supply:   # explains itself to nobody: only when they are short
		lines.append("Command Points %d / %d" % [int(st.cp_cost), int(st.cp_supply)])
	for l in lines:
		_t(Vector2(r.position.x + 12, y), l, DIM, 13)
		y += 18
	var cost: Dictionary = q.cost
	var have: Dictionary = econ().team_refined(team)
	var cx := r.position.x + 12
	for m in ["ferrite", "volatiles"]:
		_icon(Vector2(cx + 7, y + 2), m, 12)
		var short: bool = have.get(m, 0.0) + 0.5 < cost.get(m, 0.0)
		cx += 18 + _need(Vector2(cx + 18, y + 7), Items.num(cost.get(m, 0.0)), short, 14) + 14
	y += 22
	# Two full jumps are in the price; what is short of them is said, never a reason to wait.
	if q.fuel > 0.0:
		tank_said = tank_words(q.cost, q.fuel, have, _scrip(team), _on_sale(team))
		_t(Vector2(r.position.x + 12, y + 8), tank_said[0], {"full": DIM, "buy": WARN, "wait": TEXT}[tank_said[1]], 12)
		y += 18
	# The yard fits a jump drive to a design without one (galaxy matches):
	# say so before the click, and that it is free (cold run 4).
	if f.fit != "":
		y = _wrap(Vector2(r.position.x + 12, y + 8), "+ %s fitted by the yard, free: it can leave the system." % f.fit, r.size.x - 24, ACCENT, 12) + 4
	if many != "":
		_t(Vector2(r.position.x + 12, y + 8), "! " + many, WARN, 13)
		y += 18
	if _eaten(selected):
		y = _wrap(Vector2(r.position.x + 12, y + 8), "! " + StrangeWarn.EATEN, r.size.x - 24, WARN, 13) + 2
	elif _thin(selected):
		y = _wrap(Vector2(r.position.x + 12, y + 8), "! strange wind outside, " + StrangeWarn.ONE, r.size.x - 24, WARN, 13) + 2
	for m in f.lacks:
		_t(Vector2(r.position.x + 12, y + 8), "! " + m, WARN, 13)
		y += 18
	# Buying what is missing goes before the ship's description when both don't fit.
	var no_ship: bool = f.base
	var rest_h := _draw_rest(r, team, selected, {} if no_ship else cost, y)
	var note: String = AsDesigned.note_of(d)
	var room := r.end.y - maxf(rest_h, 106.0 if not q.ok else 86.0) - y
	y = _wrap(Vector2(r.position.x + 12, y + 8), brief(note, _font, r.size.x - 24, room), r.size.x - 24, DIM, 12)
	# Print button.
	var b := Rect2(r.position.x + 12, r.end.y - 48, r.size.x - 24, 38)
	var can: bool = q.ok and not no_ship
	var label := "PRINT" if q.full else ("PRINT (flies now, rest as paid)" if q.ok else "NEED MORE MATERIALS")
	if can and _sure[0] == selected:
		label = "%s: PRINT ANYWAY" % _sure[1]
	if no_ship:
		label = "A YARD PRINTS ONLY SHIPS"
	if not can and not no_ship and rest_h <= 0.0:
		# What "launch" needs, above the button (vision 2026-12-18: never "core"
		# for this; CORE is the team's prize).
		_wrap(Vector2(b.position.x, b.position.y - 46), "Needs at least cockpit, power, thruster", b.size.x, WARN, 12)
	if can:   # the pale one, unless a ship that stands there is the way back into the match
		_button(b, label, _press_print.bind(selected), not _way_back, 17)
	else:
		_off(b, label, 15)
	_design_button(Rect2(b.position.x, b.position.y - 32, b.size.x, 25), "EDIT THIS DESIGN", MatchBuilder.of(econ().arena).refusal() == "", selected)


## A teammate is drawing: one line left of DESIGN A SHIP, where the page's own
## sentence stands else. A second drawing takes the line below.
func _draw_along(list: Array, end := W - 282.0) -> void:
	for k in mini(list.size(), 2):
		var o: Array = list[k]
		var b := Rect2(end - 122, 14 + k * 26, 112, 24)
		var who: String = DrawAlong.names(o[2])
		var says := "%s %s drawing " % [who, "is" if o[2].size() == 1 else "are"]
		var from := 150.0 if k == 0 else 330.0
		var x := b.position.x - 10.0
		x -= _font.get_string_size(says + o[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		_t(Vector2(maxf(from, x), 30 + k * 26), _cut(says + o[1], b.position.x - 10.0 - from), TEXT, 13)
		_button(b, "DRAW ALONG", func():
			var mb := MatchBuilder.of(econ().arena)
			if mb.open("") == "":
				visible = false
				mb.builder.match_join(o[0]))


## Opens the builder over the match: `change` = the ship to start from. Grey
## while your ship is in trouble.
func _design_button(b: Rect2, label: String, can: bool, change: String, mine: Node = null) -> void:
	if not can:
		_off(b, label, 14)
	else:
		_button(b, label, func():
			if MatchBuilder.of(econ().arena).open(change, mine) == "":
				visible = false, false, 14)


const DOCK_HIGH := 60.0
const DOCK_CELLS := 3
const DOCK_HEAD := "YOU ARE IN A FIGHT: TAKE A SHIP AT YOUR DOCK"
var dock_head := ""   # guard: the heading, as written
var _dock_ids := []   # the ships named on top of the page this frame

## In a fight, first of all on the page: the ships at the dock you lie at, the only
## ones you can have now (vision, 29 Dec). Says how far the rest moves down.
func _draw_dock(r: Rect2, me: Dictionary) -> float:
	_dock_ids = []
	var arena: Node = econ().arena
	var here := Respawn.aboard(arena, multiplayer.get_unique_id())
	var fights: Array = me.get("fights", [])
	if here == null or fights.is_empty():
		return 0.0
	var rows := take_rows(arena, int(me.team), int(me.get("ship", 0)), hud.view.snap.get("parked", []),
		hud.view.snap.get("ships", {}) if arena.get("galaxy") != null else {})
	for row: Dictionary in rows:
		row.ids = row.ids.filter(func(id: int) -> bool: return Respawn.at_my_dock(arena, here, arena.ships.get(id)))
	rows = rows.filter(func(row: Dictionary) -> bool: return not row.ids.is_empty())
	if rows.is_empty() or not (here.ship_id in fights or rows.any(func(row: Dictionary) -> bool: return row.ids.any(func(id: int) -> bool: return id in fights))):
		return 0.0
	for row: Dictionary in rows:
		_dock_ids.append_array(row.ids)
	# A boarder aboard your own ship shuts every way: said once, not in each cell (QA, 29 Dec).
	var shut: bool = not Respawn.is_base(here) and Respawn.boarded(arena, here)
	dock_head = "%s: shoot them, then change" % Respawn.change_word({"st": "boarder_here"}) if shut else DOCK_HEAD
	_t(r.position + Vector2(0, 14), dock_head, TEXT, 14)
	_take_scroll = clampi(_take_scroll, 0, maxi(0, rows.size() - DOCK_CELLS))
	_take_area = r
	if rows.size() > DOCK_CELLS:
		var said := "%d more: mouse wheel" % (rows.size() - DOCK_CELLS)
		_t(Vector2(r.end.x - _font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x, r.position.y + 14), said, TEXT, 13)
	var wide := (r.size.x - 10.0 * (DOCK_CELLS - 1)) / DOCK_CELLS
	var x := r.position.x
	for row: Dictionary in rows.slice(_take_scroll, _take_scroll + DOCK_CELLS):
		var free: Array = row.ids.filter(func(id: int) -> bool: return not_yet(id) == "")
		var sid: int = row.ids[0] if free.is_empty() else free[0]
		var no := not_yet(sid)
		var end := no if no != "" else cost_word(sid)
		if end == "":
			end = "FLY IT"
		fly_said[sid] = end
		if shut:
			end = ""
		var b := Rect2(x, r.position.y + 21, wide, 34)
		_plate(b, PANE if no != "" else MenuLook.KEY_OVER if b.has_point(get_local_mouse_position()) else MenuLook.KEY, TEXT if no == "" else Color.TRANSPARENT)
		var end_x := b.end.x - 10.0 - _font.get_string_size(end, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		_t(Vector2(end_x, b.position.y + 23), end, TEXT, 14)
		var txt: String = row.text
		if _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x > end_x - b.position.x - 24.0:
			txt = row.short
		txt = _cut(txt, end_x - b.position.x - 24.0, 15)
		take_said[sid] = txt
		_t(b.position + Vector2(10, 23), txt, TEXT, 15)
		_hits.append([b, _fly.bind(sid, str(row.seat)) if no == "" else _press_no.bind(b, sid)])
		x += wide + 10.0
	return DOCK_HIGH + 4.0


func _draw_take(r: Rect2, me: Dictionary) -> void:
	var arena: Node = econ().arena
	var y := r.position.y + 24
	# Its own block, with the ship it goes to by name (vision, r1).
	var here = arena.ships.get(me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0))
	if here != null and CrewDrones.on(here) and here.team == me.team and CrewDrones.room(here) > 0:
		_t(r.position + Vector2(0, 14), "CREWMATES", DIM, 13)
		y -= 4
		_draw_crewmates(Rect2(r.position.x, y, r.size.x, 26), here)
		# Short lines in this column, so that TAKE A SHIP keeps its place.
		var card := CrewDrones.CARD.rsplit(". ", true, 1)
		var words := [] if not _dock_ids.is_empty() else [[card[0] + ".", DIM], [card[1] + " Lost with the ship, no money back.", DIM]]
		for line: String in CrewDrones.alone(arena, here):
			if _dock_ids.is_empty():   # in a fight at the dock the list above needs the room
				words.append([line, TEXT])
		for w: Array in words:
			_t(Vector2(r.position.x + 10, y + 39), w[0], w[1], 12)
			y += 13
		y += 55
	if not _dock_ids.is_empty():
		var far := take_rows(arena, int(me.team), int(me.get("ship", 0)), []).filter(func(row: Dictionary) -> bool: return not row.ids.any(func(id: int) -> bool: return id in _dock_ids)).size()
		if far > 0:
			_t(Vector2(r.position.x, y - 8), "Ships away from your dock: after the fight.", DIM, 13)
		_take_area = Rect2()
		return
	_t(Vector2(r.position.x, y - (8 if y > r.position.y + 24 else 10)), TAKE_HEAD, DIM, 13)
	var rows := take_rows(arena, int(me.team), int(me.get("ship", 0)), hud.view.snap.get("parked", []),
		hud.view.snap.get("ships", {}) if arena.get("galaxy") != null else {})
	if rows.is_empty():
		_t(Vector2(r.position.x, y + 16), "No free ships or seats right now.", DIM, 13)
		return
	# What does not fit is counted, and the wheel brings it (QA 28 Dec: the ship
	# they had just paid for was the seventh of four rows).
	var fit := maxi(1, int((r.end.y - y) / TAKE_STEP))
	_take_area = Rect2(r.position.x, y, r.size.x, r.end.y - y)
	_take_scroll = clampi(_take_scroll, 0, maxi(0, rows.size() - fit))
	var note := []   # of the row pointed at: [its place, words]
	# Who has just lost their ship looks for this one: the first free row is the pale one.
	var lost: bool = int(me.get("ship", 0)) == 0
	_way_back = false
	for row: Dictionary in rows.slice(_take_scroll, _take_scroll + fit):
		var b := Rect2(r.position.x, y, r.size.x, 26)
		var sid: int = row.ids[0]
		var free: Array = row.ids.filter(func(id: int) -> bool: return not_yet(id) == "")   # of several alike one that may be had
		if not free.is_empty():
			sid = free[0]
		var can := not_yet(sid) == ""
		var why := not_yet(sid) if not can else cost_word(sid)
		var lit: bool = can and lost and row.seat == "helm"
		if lit:
			lost = false
			_way_back = true
		_plate(b, MenuLook.LIT if lit else PANE if not can else MenuLook.KEY_OVER if b.has_point(get_local_mouse_position()) else MenuLook.KEY, LINE if can and not lit else Color.TRANSPARENT)
		var ink: Color = MenuLook.INK if lit else TEXT
		var soft: Color = Color(MenuLook.INK, 0.75) if lit else DIM
		fly_said[sid] = why
		var end := b.end.x - 10.0
		if why != "":
			end -= _font.get_string_size(why, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			_t(Vector2(end, b.position.y + 18), why, ink, 13)
			end -= 14.0
		if row.ids.size() > 1:
			var docked: bool = row.ids.all(func(id: int) -> bool: return econ().docked_base(arena.ships[id]) != null)
			var many := ("%d at the dock" if docked else "%d of these") % row.ids.size()
			end -= _font.get_string_size(many, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			_t(Vector2(end, b.position.y + 18), many, soft, 12)
			end -= 14.0
		if row.jumps >= 0:
			var fuel := row_fuel(row.jumps)
			end -= _font.get_string_size(fuel, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			_t(Vector2(end, b.position.y + 18), fuel, soft if row.jumps > 0 or lit else WARN if _can_fill(sid, int(me.team)) else TEXT, 12)
			if row.jumps == 0 and b.has_point(get_local_mouse_position()):
				note = [b, fill_words(econ()._jump_cost(arena.ships[sid]), econ().docked_base(arena.ships[sid]) != null)]
		var txt: String = row.text
		if why != "" and _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > end - b.position.x - 20.0:
			txt = row.short   # why you cannot have it says more than which seat it would be
		while txt.length() > 4 and _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > end - b.position.x - 20.0:
			txt = txt.trim_suffix("…").left(-1) + "…"
		_t(b.position + Vector2(10, 18), txt, ink, 13)
		take_said[sid] = txt
		_hits.append([b, _fly.bind(sid, str(row.seat)) if can else _press_no.bind(b, sid)])
		y += TAKE_STEP
	if not note.is_empty():
		var at: Rect2 = note[0]
		var box := Rect2(at.position - Vector2(0, 23), Vector2(at.size.x, 22))
		_plate(box, Color(0.04, 0.05, 0.08, 1.0), LINE)
		_t(box.position + Vector2(10, 16), note[1], TEXT, 13)
	var above := _take_scroll
	var below := rows.size() - fit - _take_scroll
	if above + below > 0:
		var parts := PackedStringArray()
		if below > 0:
			parts.append("%d below" % below)
		if above > 0:
			parts.append("%d above" % above)
		var said := ", ".join(parts) + (": mouse wheel" if above == 0 else "")   # the head stands left of it
		_t(Vector2(r.end.x - _font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x, r.position.y + 14), said, TEXT, 12)


## Into a ship from the page, and the page goes: you see your new ship.
## Not out of a fight, not into one, 10 s between two changes: then the page stays
## and says why where the button stood (Respawn.change, vision 28 Dec).
func _fly(sid: int, seat: String) -> void:
	if not_yet(sid) != "":
		return
	hud.close_panels()
	econ().arena.request_seat.rpc_id(1, sid, seat)


## Why you cannot change to that ship now, "" = you can. Asked every frame: it counts.
func not_yet(sid: int) -> String:
	var arena: Node = econ().arena
	var s = arena.ships.get(sid)
	var o := Respawn.change(arena, multiplayer.get_unique_id(), s) if s != null else {"st": "ready"}
	return "" if o.st == "walk" else Respawn.change_word(o)


## What the change costs you now, "" = nothing: in a fight at your dock the way on foot.
func cost_word(sid: int) -> String:
	var arena: Node = econ().arena
	var s = arena.ships.get(sid)
	var o := Respawn.change(arena, multiplayer.get_unique_id(), s) if s != null else {"st": "ready"}
	return Respawn.change_word(o) if o.st == "walk" else ""


var _no_line := ""    # why the row just pressed gives you no ship, and what works instead
var _no_sid := 0
var _no_at := Rect2()
var _no_till := -1.0

func _press_no(b: Rect2, sid: int) -> void:
	_no_line = _no_words(sid)
	_no_sid = sid
	_no_at = b
	_no_till = Defs.game_time() + 5.0 if _no_line != "" else -1.0


func _no_words(sid: int) -> String:
	var arena: Node = econ().arena
	var s = arena.ships.get(sid)
	return "" if s == null else Respawn.change_line(Respawn.change(arena, multiplayer.get_unique_id(), s), s)


var price_said := {}   # guard: design -> [{good: [number, short]}, it fits the card]
var take_said := {}   # guard: ship id -> its name in TAKE A SHIP, as written
var fly_said := {}   # guard: ship id -> what stands where one flies it

static var _worth := {}   # ship id -> value of its design: counted once, the page is drawn every frame

static func _worth_of(s: Node) -> float:
	if not _worth.has(s.get_instance_id()):
		_worth[s.get_instance_id()] = EconDefs.design_value(s.design)
	return _worth[s.get_instance_id()]


## What to do about a free ship's empty tank: the dock fills it, for one jump at
## least, as soon as the ship lies there and the store can pay.
static func fill_words(cost: float, docked: bool) -> String:
	return ("The dock fills it as soon as your store has %d Volatiles" if docked else "Fill it at the dock: %d Volatiles for a jump") % ceili(cost)


## Can the store pay a jump for that ship, or purse and market what it lacks?
func _can_fill(sid: int, team: int) -> bool:
	var lack: float = econ()._jump_cost(econ().arena.ships[sid]) - float(econ().team_refined(team).get("volatiles", 0.0))
	return lack <= 0.01 or buyable(ceilf(lack - 0.001), _scrip(team), _on_sale(team))


static func row_fuel(jumps: int) -> String:
	return "JUMP TANK EMPTY" if jumps <= 0 else "1 jump" if jumps == 1 else "%d jumps" % jumps


const TAKE_HEAD := "TAKE A SHIP: here already, costs nothing"   # (vision, 29 Dec: the free choice did not say it is free)
const TAKE_STEP := 30.0
var _take_scroll := 0
var _take_area := Rect2()

## One form for every row, a spare or a friend's ship (vision, 29 Dec):
## "Mosquito · take the helm". The lessons spell it the same.
static func take_words(design: String, seat: String) -> String:
	return "%s · %s" % [design, "take the helm" if seat == "helm" else "you sit in the control room" if seat == "control" \
		else "you are %s" % DesignLib.SEAT_NAMES.get(seat, seat)]


## The ships of a team you can board, best first: a seat beside somebody of your
## team, then ships nobody flies (the newest and dearest first), parked spares
## last. Ships of one kind that offer the same stand in one row.
## [{"ids": [int], "seat", "parked", "with", "value", "text"}]
static func take_rows(arena: Node, team: int, mine: int, parked: Array, tanks := {}) -> Array:
	var rows := {}
	var ids: Array = arena.ships.keys()
	ids.sort()
	ids.reverse()   # the newest first
	for id in ids:
		var s = arena.ships[id]
		if not s.alive or s.team != team or mine == id or Outpost.is_base(s):
			continue
		var seat := ""
		for k in s.seats():
			if not arena.seat_taken(id, k):
				seat = k
				break
		if seat == "":
			continue
		var with := ""
		for p in arena.crew:
			if arena.crew[p].ship == id and with == "" and Net.players.has(p):
				with = SeatSwap.who(p)
		var spare: bool = id in parked
		var jumps := -1   # what it leaves with; -1 = no galaxy, nothing to say
		if tanks.has(id) and tanks[id].size() > 9 and with == "":
			jumps = int(tanks[id][9])
		var key := [s.design.name, seat, with if with == "" else str(id), jumps]
		if rows.has(key):
			rows[key].ids.append(id)
			rows[key].parked = rows[key].parked and spare
			continue
		var words := take_words(s.design.name, seat)
		rows[key] = {"ids": [id], "seat": seat, "parked": spare, "with": with, "value": _worth_of(s), "jumps": jumps,
			"text": words + (", with %s" % with if with != "" else ""), "short": str(s.design.name) + (", with %s" % with if with != "" else "")}
	var out: Array = rows.values()
	out.sort_custom(func(a, b):
		var ra := 0 if a.with != "" else 2 if a.parked else 1
		var rb := 0 if b.with != "" else 2 if b.parked else 1
		return ra < rb if ra != rb else a.value > b.value if a.value != b.value else a.ids[0] > b.ids[0])
	return out


## NPC crewmates you hire for the ship you are aboard (CrewDrones).
func _draw_crewmates(b: Rect2, s: Node) -> void:
	_plate(b, PANE)
	_t(b.position + Vector2(10, 18), "%s: %d of %d aboard" % [s.design.name, s.crew_drones, CrewDrones.room(s)], TEXT, 13)
	var why := CrewDrones.refusal(s)
	var cost := CrewDrones.cost()
	var refined: Dictionary = econ().team_refined(s.team)
	var missing := ""   # "120 short": of the amber number
	for m: String in cost:
		var gap := float(cost[m]) - float(refined.get(m, 0.0))
		if gap > 0.0 and missing == "":
			missing = "%d short" % ceili(gap)
	if why == "" and econ().docked_base(s) == null:
		why = "dock at your base to hire one"
	if why != "":
		_t(b.position + Vector2(208, 18), why, DIM, 12)
		return
	var x := b.position.x + 208
	for m: String in cost:
		_icon(Vector2(x + 6, b.position.y + 13), m, 11)
		x += 16 + _t(Vector2(x + 16, b.position.y + 18), str(roundi(cost[m])), WARN if float(refined.get(m, 0.0)) < float(cost[m]) else TEXT, 13) + 10
	if missing != "":
		_t(Vector2(x, b.position.y + 18), missing, WARN, 12)
	else:
		_button(Rect2(b.end.x - 74, b.position.y + 2, 70, 22), "HIRE ONE", func(): econ().request_crew_drone.rpc_id(1))


## " for Anna", " for you": two friends who lost their ship stand in the yard
## together and could order the same one twice (crew, 28 Dec). Nothing while you
## are the only person of your team.
static func ordered_by(crew: Dictionary, peer: int, team: int, me: int) -> String:
	var people: Array = Net.players.keys().filter(func(p): return crew.get(p, {}).get("team", -1) == team)
	if people.size() < 2 or not peer in people:
		return ""
	return " for you" if peer == me else " for %s" % Net.players[peer]


func my_change(j: Array) -> bool:
	return j.size() > 13 and not j[13].is_empty() and j[2] == multiplayer.get_unique_id()


## I fly a ship that no yard holds: a change needs the dock.
func _own_away() -> bool:
	var me: Dictionary = econ().arena.crew.get(multiplayer.get_unique_id(), {})
	var s = econ().arena.ships.get(int(me.get("ship", 0)))
	return s != null and s.alive and me.get("seat", "") == "helm" and s.team == me.get("team", -1) and not s.design.get("base", false)


func _draw_queue(r: Rect2, team: int) -> void:
	var queue_w := _t(r.position + Vector2(0, 14), "PRINT QUEUE", DIM, 13)
	var jobs: Array = hud.view.snap.get("jobs", [])
	var y := r.position.y + 24
	var shown := 0
	var hidden := 0
	var before := ""   # the first frame that lacks something: what is bought goes there
	# What I ordered and nobody flies yet, first of all (HUD 28 Dec: the page said
	# "Nothing printing" the moment the ship was done).
	for id in ready_ships(econ().arena, hud.view.snap.get("ready", {}), multiplayer.get_unique_id()):
		if id in _dock_ids:
			continue   # it stands on top of the page
		if y + 30.0 > r.end.y + 2.0:
			hidden += 1
			continue
		shown += 1
		var row := Rect2(r.position.x, y, r.size.x, 30)
		_plate(row, PANE)
		var fly := Rect2(row.end.x - QUEUE_BUTTON - 4, y + 3, QUEUE_BUTTON, 24)
		_t(row.position + Vector2(10, 20), _cut(ready_words(econ().arena.ships[id].design.name), fly.position.x - row.position.x - 18.0), TEXT, 13)
		var why := not_yet(id)
		var cost := cost_word(id)
		fly_said[id] = why if why != "" else "FLY IT" if cost == "" else "FLY IT: " + cost
		if why == "":
			_button(fly, "FLY IT" if cost == "" else cost, _fly.bind(id, "helm"))
		else:   # what cannot be pressed is bare words, never a dim frame
			_t(Vector2(fly.end.x - 8.0 - _font.get_string_size(why, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x, row.position.y + 20), why, TEXT, 13)
			_hits.append([row, _press_no.bind(row, id)])
		y += 34.0
	# My own change stands first: its row, with CALL IT OFF, was "1 more" (cold run, 29 Dec).
	var rows := range(jobs.size())
	var own := rows.filter(func(k): return my_change(jobs[k]))
	for k: int in own + rows.filter(func(k): return not k in own):
		var j: Array = jobs[k]
		if j[0] != team or j[3]:
			continue
		# A frame the store cannot finish gets a second line: what it lacks, and
		# there the button that buys it (QA 28 Dec: a Ranger stood still for 20
		# minutes with 3,000 Scrip in the purse).
		var lack: Dictionary = j[12] if j.size() > 12 and not j[8] and econ().yard_of(team) != null else {}
		var high := 30.0 if lack.is_empty() else 54.0
		if hidden > 0 or y + high > r.end.y + 2.0:
			hidden += 1
			continue
		shown += 1
		var done := 1.0 - float(j[4]) / maxf(float(j[5]), 0.01)
		var row := Rect2(r.position.x, y, r.size.x, high)
		_plate(row, PANE)
		draw_rect(Rect2(row.position, Vector2(row.size.x * clampf(done, 0, 1), row.size.y)), Color(ACCENT, 0.18))
		var txt: String
		var ship := str(j[1]) + ordered_by(econ().arena.crew, int(j[2]), team, multiplayer.get_unique_id())
		var change: Array = j[13] if j.size() > 13 else []   # a change to a ship at the dock (RefitYard)
		if not change.is_empty():
			ship = "Change: " + ship
		if econ().yard_of(team) == null:
			txt = "%s  ·  waits for a working yard" % ship
		elif not change.is_empty() and str(change[1]) != "":
			txt = "%s  ·  %s" % [ship, change[1]]
		elif not j[6]:
			# Whose turn it is, or that the frame starts; what it lacks stands below.
			txt = ship if not lack.is_empty() else "%s  ·  %s" % [ship, "next" if shown > 1 else "starting"]
		elif not change.is_empty():
			txt = "%s  ·  %d %%" % [ship, int(done * 100.0)]
			if str(j[10]) == "":   # the clock stands while it waits for goods
				txt += "  ·  %d s left" % ceili(float(j[4]))
		else:
			txt = "%s  ·  %d %%  ·  %d parts to go%s" % [ship, int(done * 100.0), int(j[7]), "  ·  launching" if j[8] else ""]
		if not j[6] or (j[9] and not j[8]):   # a button stands at the end of the row
			var room := row.size.x - QUEUE_BUTTON - 24.0
			if econ().yard_of(team) != null and j[6]:
				txt = "%s  ·  %d %%" % [ship, int(done * 100.0)]
			# The ship's name gives way, never what the row says about it.
			var says := txt.substr(ship.length())
			room -= _font.get_string_size(says, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			if _cut(ship, room) != ship:   # who ordered it goes first, then the end of its name
				ship = ("" if change.is_empty() else "Change: ") + str(j[1])
			txt = _cut(ship, room) + says
		_t(row.position + Vector2(10, 20), txt, TEXT, 13)
		var idx := k
		var b := Rect2(row.end.x - QUEUE_BUTTON - 4, row.position.y + 3, QUEUE_BUTTON, 24)
		if not j[6]:
			_button(b, "CALL IT OFF" if not change.is_empty() else "CANCEL", func(): econ().cancel_print.rpc_id(1, idx))
		elif j[9] and not j[8]:
			_button(b, "LAUNCH NOW", func(): econ().launch_print.rpc_id(1, idx))
		if not lack.is_empty():
			_draw_lack(Rect2(row.position.x, row.position.y + 27, row.size.x, 27), team, idx, str(j[1]), lack, str(j[10]), before)
			before = before if before != "" else str(j[1])
		y += high + 4.0
	if shown == 0:
		_t(Vector2(r.position.x, y + 16), "Nothing printing. Pick a ship and press PRINT.", DIM, 13)
	elif hidden == 0 and jobs.any(func(j: Array) -> bool: return j[0] == team and not j[3]):
		_t(r.position + Vector2(queue_w + 10.0, 14), "paid from your store as each grows", DIM, 12)   # said where a frame grows, not over the whole page
	if hidden > 0:
		var more := "%d more" % hidden
		_t(Vector2(r.end.x - _font.get_string_size(more, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x, r.position.y + 14), more, TEXT, 12)


const QUEUE_BUTTON := 150.0
var tank_said := ["", "full"]   # guard


## The bill's line for the jump tank: [words, "full", "buy" = short, and purse and
## market can cover it now, "wait" = short and they cannot]. Amber is only for what
## somebody can do something about now (vision, 29 Dec).
static func tank_words(cost: Dictionary, fuel: float, have: Dictionary, purse := 0.0, market := 0.0) -> Array:
	var t: Array = Economy.tank_of(cost, fuel, have)
	if t[1] <= 0.01:
		return ["With fuel for %d jumps: %d Volatiles" % [EconDefs.START_JUMPS, int(fuel)], "full"]
	var n := ceilf(t[1] - 0.001)
	return [Economy.unfilled_words(t[0], t[1]), "buy" if buyable(n, purse, market) else "wait"]


static func buyable(volatiles: float, purse: float, market: float) -> bool:
	return purse >= volatiles * HomeMarket.price("volatiles", true) and market >= volatiles * float(EconDefs.MATERIALS.volatiles.value)


## What the base's market can still sell a team, in value; 0 while it is closed.
func _on_sale(team: int) -> float:
	var home := _home(team)
	return float(home[2]) if not home.is_empty() and float(home[0]) > 0.0 else 0.0


## My finished orders that wait for their pilot, the newest first.
static func ready_ships(arena: Node, ready: Dictionary, me: int) -> Array:
	var out := ready.keys().filter(func(id): return int(ready[id]) == me and arena.ships.has(id) and arena.ships[id].alive)
	out.sort()
	out.reverse()
	return out


static func ready_words(design: String) -> String:
	return "%s IS READY" % design.to_upper()


func _cut(s: String, width: float, fs := 13) -> String:
	while s.length() > 4 and _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
		s = s.trim_suffix("…").left(-1) + "…"
	return s


## "waits for 180 Volatiles" (it stands still) or "lacks" (it will), with the
## button for as much of it as purse, market and store allow, else why not.
func _draw_lack(r: Rect2, team: int, idx: int, design: String, lack: Dictionary, short: String, before: String) -> void:
	var home := _home(team)
	var bases: Array = econ().team_bases(team)
	var market: bool = not home.is_empty() and float(home[0]) > 0.0 and not bases.is_empty()
	# What stands at the end of the line: the button, or why there is none.
	var can := {}
	var label := ""
	var wide := 0.0
	if before != "":
		can = {"units": {}, "why": "%s comes first" % before}
	elif market:
		var st := Storage.current
		can = HomeMarket.to_be_had(lack, short, _scrip(team), float(home[2]), func(m): return st.room_for(bases[0], m))
		if not can.units.is_empty():
			var first: String = can.units.keys()[0]
			var what: String = "%s %s" % [Items.num(can.units[first]), Items.label(first)] if can.units.size() == 1 else "BOTH" if can.units.keys().all(func(m): return can.units[m] >= lack[m]) else "SOME"
			label = "BUY %s: %s Scrip" % [what, Items.num(ceilf(can.scrip))]
			wide = maxf(QUEUE_BUTTON, _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 16.0)
	var why: String = can.get("why", "")
	if why != "":
		wide = _font.get_string_size(why, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 4.0
	# Amber only while something can be done about it right here (vision 28 Dec).
	var col := WARN if short != "" and market else TEXT
	var x := r.position.x + 10 + _t(r.position + Vector2(10, 17), "waits for" if short != "" else "lacks", col, 13) + 8
	for m: String in lack:
		_icon(Vector2(x + 6, r.position.y + 12), m, 11)
		var words := Items.num(lack[m])
		var named := words + " " + Items.label(m)
		# The name beside the icon where the line has room for it: the button says it too.
		if lack.size() == 1 and x + 26.0 + _font.get_string_size(named, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x < r.end.x - wide:
			words = named
		x += 16 + _t(Vector2(x + 16, r.position.y + 17), words, col, 13) + 10
	if label != "":
		_button(Rect2(r.end.x - wide - 4, r.position.y + 1, wide, 23), label, func(): econ().request_frame_rest.rpc_id(1, idx, design))
	elif why != "":
		_t(Vector2(r.end.x - wide - 4, r.position.y + 17), why, DIM, 12)


## In you go, and the page is gone: nobody walks behind a shipyard (QA, 29 Dec).
func _walk_in(base: int) -> void:
	hud.close_panels()
	econ().arena.request_seat.rpc_id(1, base, "crew")


## `lit`: the one to press next, a pale plate with dark words.
func _button(b: Rect2, label: String, f: Callable, lit := false, px := 13) -> void:
	var over := b.has_point(get_local_mouse_position())
	_plate(b, MenuLook.LIT if lit else MenuLook.KEY_OVER if over else MenuLook.KEY, ACCENT if lit and over else TEXT if over else LINE, 2 if over else 0 if lit else 1)
	_middle(b, label, MenuLook.INK if lit else TEXT, px)
	_hits.push_front([b, f])


## What cannot be pressed now: its words on a quiet field, no frame.
func _off(b: Rect2, label: String, px := 13) -> void:
	_plate(b, Color(1, 1, 1, 0.05))
	_middle(b, label, DIM, px)


## Words in the middle of a button in the menus' face; smaller where they do not fit, never cut.
func _middle(b: Rect2, label: String, col: Color, px: int) -> void:
	var f := MenuLook.face(600)
	while px > 9 and f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > b.size.x - 10.0:
		px -= 1
	draw_string(f, Vector2(b.position.x, b.get_center().y + (f.get_ascent(px) - f.get_descent(px)) * 0.5), label, HORIZONTAL_ALIGNMENT_CENTER, b.size.x, px, col)


func _title(at: Vector2, s: String, px: int) -> void:
	draw_string(MenuLook.face(650, 1), at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, TEXT)


static var _plates := {}
var _way_back := false   # a free ship is shown pale: it is what you press next, not PRINT

func _plate(r: Rect2, fill: Color, edge := Color.TRANSPARENT, wide := 1, round := 4) -> void:
	var k := [fill, edge, wide, round]
	if not _plates.has(k):
		_plates[k] = MenuLook.box(fill, edge, 0 if edge.a == 0.0 else wide, Vector2.ZERO, round)
	draw_style_box(_plates[k], r)


## A key as a key cap, `at` = the words' baseline; its width.
func _cap(at: Vector2, k: String, sz: int) -> float:
	var w := _font.get_string_size(k, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	var b := Rect2(at + Vector2(0.0, -sz - 2.0), Vector2(w + 12.0, sz + 7.0))
	draw_rect(b, Color(0.1, 0.13, 0.2))
	draw_rect(b, TEXT, false, 1.5)
	Clarity.key_string(self, _font, at + Vector2(6.0, 0.0), k, sz, TEXT)
	return b.size.x


## Material icon (same shapes as the storage HUD: square Ferrite, droplet Volatiles).
func _icon(at: Vector2, m: String, sz: float) -> void:
	EconDefs.draw_sign(self, at, m, sz)


# --- Helpers ------------------------------------------------------------------------

## Top-down view of a design: every cell coloured by its part (topmost deck
## wins), weapons marked with a dot, the nose at the top.
static func silhouette(on: CanvasItem, r: Rect2, d: Dictionary, from_top := [], team := 0) -> void:
	var pic := ShipPortrait.of(d, team)
	if pic != null:
		var side := minf(r.size.x, r.size.y)
		on.draw_texture_rect(pic, Rect2(r.get_center() - Vector2.ONE * side * 0.5, Vector2.ONE * side), false)
		return
	if DisplayServer.get_name() != "headless" and not ShipPortrait.me().taken.is_connected(on.queue_redraw):
		ShipPortrait.me().taken.connect(on.queue_redraw)
	if from_top.is_empty():
		from_top = seen_from_top(d)
	var top: Dictionary = from_top[0]
	var mn: Vector2i = from_top[1]
	var mx: Vector2i = from_top[2]
	if top.is_empty():
		return
	var cells := Vector2(mx - mn + Vector2i.ONE)
	var fit := minf(r.size.x / cells.x, r.size.y / cells.y)
	var px := clampf(floorf(fit), 3.0, 16.0) if fit >= 3.0 else fit   # a giant keeps inside its frame too
	var origin := r.position + (r.size - cells * px) * 0.5
	for key in top:
		var t: String = top[key][0]
		var at := origin + Vector2(key - mn) * px
		var cell := Rect2(at + Vector2(0.5, 0.5), Vector2(px - 1, px - 1)) if px >= 3.0 else Rect2(at, Vector2(px, px))
		if ShipPortrait.drawn():   # its picture comes in a moment: until then its outline, no mosaic
			on.draw_rect(cell.grow(0.5), Color(0.17, 0.21, 0.27))
			continue
		var col: Color = Defs.MODULES.get(t, {}).get("color", Color.GRAY)
		if top[key][2]:
			on.draw_rect(cell, Color(col, 0.6), false, 1.0)   # ghost: outline only
			continue
		on.draw_rect(cell, col.darkened(0.15))
		if Defs.MODULES.get(t, {}).has("weapon"):
			on.draw_circle(cell.get_center(), px * 0.22, Color(1, 1, 1, 0.85))


## The topmost part of every column: [{column: [type, height, planned]}, least, most].
static func seen_from_top(d: Dictionary) -> Array:
	var top := {}
	var mn := Vector2i(1 << 20, 1 << 20)
	var mx := Vector2i(-(1 << 20), -(1 << 20))
	for e in d.cells:
		for p in DesignLib.covered(e):
			var key := Vector2i(p.x, p.z)
			if not top.has(key) or p.y >= top[key][1]:
				top[key] = [e[0], p.y, e.size() > 7 and e[7]]
			mn = Vector2i(mini(mn.x, key.x), mini(mn.y, key.y))
			mx = Vector2i(maxi(mx.x, key.x), maxi(mx.y, key.y))
	return [top, mn, mx]


func _t(at: Vector2, s: String, col: Color, sz: int) -> float:
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
	return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x


## A number that must be there. What is short stands dark on an amber plate, what
## is there bare: told apart without colour too (vision, 29 Dec: in grey the
## Mallet's Ferrite, short, and its Volatiles looked the same).
var short_said := {}   # guard: words -> their plate, of the last frame
func _need(at: Vector2, s: String, short: bool, sz: int, col := TEXT) -> float:
	if not short:
		return _t(at, s, col, sz)
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	var plate := Rect2(at + Vector2(0.0, -sz), Vector2(w + 6.0, sz + 4.0))
	draw_rect(plate, WARN)
	short_said[s] = plate
	return _t(at + Vector2(3.0, 0.0), s, BG, sz) + 6.0   # the plate begins where a bare number does, off its sign


## The sentences of a ship's description that fit above the buttons: its
## weakness first, then its job, then how to meet a certain enemy ("Against a
## Lancer ..."), then the others from the start, in the order they were written.
static func brief(note: String, font: Font, width: float, room: float) -> String:
	var all := Array(note.trim_suffix(".").split(". ", false))
	var first := func(s: String) -> int: return 0 if s.begins_with("Weakness:") else 1 if s.begins_with("Job:") else 2 if s.begins_with("Against ") else 3
	var order := range(all.size())
	order.sort_custom(func(a, b): return first.call(all[a]) * 100 + a < first.call(all[b]) * 100 + b)
	var kept := []
	var text := ""
	for i in order:
		var more := kept + [i]
		more.sort()
		var longer := ". ".join(more.map(func(k): return all[k])) + "."
		if note_lines(longer, font, width) * 16.0 - 4.0 <= room:   # _wrap's step at size 12
			kept = more
			text = longer
		elif first.call(all[i]) == 3:
			break   # a later sentence alone would hang in the air
	return text


## Lines _wrap makes of a text at size 12.
static func note_lines(s: String, font: Font, width: float) -> int:
	var n := 1
	var line := ""
	for w in s.split(" "):
		var tryl := (line + " " + w).strip_edges()
		if font.get_string_size(tryl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > width and line != "":
			n += 1
			line = w
		else:
			line = tryl
	return n


func _wrap(at: Vector2, s: String, width: float, col: Color, sz: int) -> float:
	var words := s.split(" ")
	var line := ""
	var y := at.y
	for w in words:
		var tryl := (line + " " + w).strip_edges()
		if _font.get_string_size(tryl, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > width and line != "":
			_t(Vector2(at.x, y), line, col, sz)
			y += sz + 4
			line = w
		else:
			line = tryl
	if line != "":
		_t(Vector2(at.x, y), line, col, sz)
		y += sz + 4
	return y
