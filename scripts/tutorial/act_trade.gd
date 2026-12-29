extends "res://scripts/tutorial/lesson.gd"
## Act 3, THE EXCHANGE. Fly the ore to the merchant station: docking there
## hands in the contract (Scrip for the team). Then trade (Y): the planned
## laser on your hull needs Volatiles, which this Exchange sells cheap.

const NEED := "volatiles"
const ORE := "ferrite_ore"

var _scrip0 := 0.0


func _init() -> void:
	news = ["CONTRACT DONE"]   # you hand one in here


func _merchants() -> Variant:
	return arena.economy.merchants if arena.economy else null


func _station_pos() -> Variant:
	var mine = tut.lessons[1]
	var st: Dictionary = mine.station()
	return st.get("pos") if not st.is_empty() else null


func _docked() -> bool:
	var s := my_ship()
	var m = _merchants()
	return s != null and m != null and m.docked(s) >= 0


func _contract_done() -> bool:
	var mine = tut.lessons[1]
	var st: Dictionary = mine.station()
	for q in st.get("quests", []):
		if int(q.id) == int(tut.ids.get("quest", -1)):
			return false
	return true


## What the planned laser still needs of a material, beyond what the hold has.
func laser() -> int:
	var s := my_ship()
	if s == null:
		return -1
	for i in s.types.size():
		if s.ghost[i] and Defs.MODULES[s.types[i]].has("weapon"):
			return i
	for i in s.types.size():
		if s.types[i] == "laser_lite":
			return i
	return -1


func needed(m: String) -> float:
	var i := laser()
	return float(EconDefs.part_cost(my_ship().types[i]).get(m, 0)) if i >= 0 else 0.0


func have(m: String) -> float:
	var s := my_ship()
	return Storage.current.count(s, m) if s and Storage.current else 0.0


func econ_hud() -> Control:
	for n in get_tree().root.find_children("*", "Control", true, false):
		var sc = n.get_script()
		if sc and str(sc.resource_path).ends_with("econ_hud.gd"):
			return n
	return null


func _panel_open() -> bool:
	var h := econ_hud()
	return h != null and h._panel.visible


func skip_to_here() -> void:
	var s := my_ship()
	var p = _station_pos()
	if s and p != null:
		place(s, (p as Vector3) + ((s.global_position - (p as Vector3)).normalized()) * 150.0)
		s.velocity = Vector3.ZERO
	await get_tree().create_timer(0.5).timeout
	var m = _merchants()
	if m and s:
		m.auto_turn_in()
		Storage.current.take(s, ORE, 1e6)   # as if you sold the rest
		Storage.current.put(s, NEED, maxf(0.0, needed(NEED) - have(NEED)))


func steps() -> Array:
	return [
		{"id": "cruise", "text": "The **Exchange** is far. Point your nose at it, then hold {CRUISE} to **cruise**: fast travel inside a system.",
			"check": func(): var s := my_ship(); return s != null and (s.cruise or _near_station(700.0)),
			"progress": func(): var s := my_ship(); return 0.0 if s == null else (1.0 if s.cruise else (0.5 if s.cruise_state == 1 else 0.0)),
			"marker": _station_pos, "label": "EXCHANGE",
			"hint": "Hold {CRUISE} for a moment while flying: the ship winds up, then races ahead. Cruise doesn't work in a fight.",
			"solve": _solve_cruise, "limit": 30.0},
		{"id": "fly", "text": "Let go of {CRUISE} near the Exchange to slow down, then fly in. Docking hands in the contract.",
			"enter": func(): _scrip0 = _merchants().team_scrip(0) if _merchants() else 0.0,
			"check": func(): return _docked() and _contract_done(),
			"progress": func(): var s := my_ship(); var p = _station_pos(); return 0.0 if s == null or p == null else clampf(1.0 - (s.global_position.distance_to(p) - 200.0) / 900.0, 0.0, 1.0),
			"marker": _station_pos, "label": "EXCHANGE",
			"hint": "Get within 250 m of the Exchange. It buys and sells; contracts pay extra.",
			"solve": _solve_fly, "limit": 90.0},
		{"id": "open", "sheet_out": [{"to": "mining/dock", "box": [520, 226, 1075, 545]}], "sheet": 0.1, "sheet_keep": ["notice"], "sheet_pre": beat_pre, "sheet_post": beat_post, "enter": beat_arm, "text": "Contract paid: %d Scrip for your team! Press {Y} to trade." % int(tut.lessons[1].REWARD),
			"check": _panel_open, "dodge": _panel_rect,
			"solve": func(): await beat(); await tap(KEY_Y)},
		{"id": "sell", "text": "Each storage room holds one kind of goods. Make room: **Sell** all your leftover Ferrite ore.",
			"check": func(): return have(ORE) < 0.5,
			"dodge": _panel_rect,
			"hint": "Press Sell on the Ferrite ore row.",
			"solve": func(): _press(Items.label(ORE), "Sell"); await wait(1.0)},
		{"id": "trade", "sheet_out": func(): return [_trade_box()], "sheet": 0.8, "sheet_scale": 1.4, "sheet_focus": func(): return [Rect2(20.0, 250.0, 580.0, 215.0)], "text": ("Rebuilding your **laser** needs %d Volatiles. **Buy** them on the Volatiles row." if tut.course.is_empty() else "Volatiles are cheap here: **buy** %d on the Volatiles row.") % int(needed(NEED)),
			"dodge": _panel_rect,
			"check": func(): return have(NEED) >= needed(NEED),
			"progress": func(): return have(NEED) / maxf(needed(NEED), 1.0),
			"hint": "In the trade panel, press Buy on the Volatiles row. Scrip belongs to your whole team.",
			"solve": _solve_buy},
		{"id": "close", "text": "Press {Y} again to close the panel.",
			"dodge": _panel_rect,
			"check": func(): return not _panel_open(),
			"min_time": 0.0,
			"solve": func(): await tap(KEY_Y)},
	]


func _near_station(d: float) -> bool:
	var s := my_ship()
	var p = _station_pos()
	return s != null and p != null and s.global_position.distance_to(p) < d


func _nose_off() -> float:
	var s := my_ship()
	var p = _station_pos()
	return PI if s == null or p == null else (-s.global_basis.z).angle_to((p as Vector3) - s.global_position)


func _solve_cruise() -> void:
	# Nose on the station first: at cruise speed the ship turns wide.
	await until(func(): aim_step(_station_pos()); return _nose_off() < 0.08, 12.0)
	key(KEY_W, true)
	key(Keybinds.key("cruise"), true)
	await until(func(): aim_step(_station_pos()); return my_ship().cruise or _near_station(700.0), 10.0)


func _solve_fly() -> void:
	key(KEY_W, true)
	# Cruise until the station is close, then let go and fly in.
	# Let go early enough: cruise is fast, and the ship needs a few seconds
	# to bleed the extra speed off (as a player learns to).
	await until(func():
		aim_step(_station_pos())
		# Off course: let go, turn, go again (cruise turns wide).
		key(Keybinds.key("cruise"), _nose_off() < 0.25)
		return _near_station(maxf(650.0, my_ship().velocity.length() * 4.0)), 90.0)
	key(Keybinds.key("cruise"), false)
	# Fly in until docked (260 m): letting go at 290 m and coasting in stalls
	# when the ship has already bled its speed off.
	await until(func(): aim_step(_station_pos()); return _docked() or _near_station(200.0), 90.0)
	key(KEY_W, false)
	await until(_docked, 15.0)


func _solve_buy() -> void:
	for attempt in 6:
		if have(NEED) >= needed(NEED):
			return
		if not _docked():
			await _solve_fly()
		if not _panel_open():
			await tap(KEY_Y)
		await wait(1.0)
		_press(Items.label(NEED), "Buy")
		await wait(1.5)


## The lesson's market holds still: haulers and bot traders keep moving the
## home Exchange's prices, so while you trade here its demand stays neutral,
## your ship stays moored while the panel is open, and the contract's Scrip
## always covers the Volatiles the laser needs.
func before_simulate(s: Node) -> void:
	if tut.free_play or tut.act != 2 or s != my_ship():
		return
	var st: Dictionary = tut.lessons[1].station()
	if not st.is_empty():
		for g in st.demand:
			st.demand[g] = 1.0
	if _panel_open() and _docked():
		s.velocity *= 0.8
	var m = _merchants()
	if m and tut.step().get("id", "") == "trade" and _docked():
		var k: int = m.docked(s)
		var cost: float = maxf(0.0, needed(NEED) - have(NEED)) * m.buy_price(k, NEED)
		if m.team_scrip(0) < cost:
			m.add_scrip(0, cost - m.team_scrip(0) + 1.0)


## The trade panel's button on the row of `row_label` whose text begins with `what`.
func _press(row_label: String, what: String) -> void:
	var h := econ_hud()
	if h == null:
		return
	for n in h.find_children("*", "Button", true, false):
		var b := n as Button
		if b.text.begins_with(what) and _row_name(b).to_lower() == row_label.to_lower():
			b.pressed.emit()
			return


## The goods name on a button's row: the panel is a grid (name first in each
## row of `columns` cells); older panels used one HBox per row.
func _row_name(b: Button) -> String:
	var row := b.get_parent()
	if row is GridContainer:
		var cols: int = (row as GridContainer).columns
		var first: Node = row.get_child(b.get_index() - b.get_index() % cols)
		if first is HBoxContainer:   # the good's sign, then its name
			first = first.get_child(first.get_child_count() - 1)
		return (first as Label).text.strip_edges() if first is Label else ""
	if row and row.get_child_count() > 0 and row.get_child(0) is Label:
		return (row.get_child(0) as Label).text.strip_edges().get_slice("  ", 0)
	return ""


## While trading, the panel moves to the left so the card fits beside it.
func _panel_rect() -> Variant:
	var h := econ_hud()
	if h == null or not h._panel.visible:
		return null
	var vp := get_viewport().get_visible_rect().size
	if vp.x - h._panel.size.x - 36.0 < 360.0:
		# A small screen has no room beside it (critic, 29 Dec: at 1280 the page lay on the
		# card and nobody could read what to sell): the page goes under the card, lower than usual.
		var card: Rect2 = tut.hud._card.get_global_rect()
		var top := maxf(card.end.y, 120.0) + 10.0
		h._panel.custom_minimum_size.y = minf(h.PANEL_H, vp.y - top - 10.0)
		for roll in h._panel.find_children("*", "ScrollContainer", true, false):
			(roll as Control).custom_minimum_size.y = h._panel.custom_minimum_size.y - 36.0
		h._panel.size.y = h._panel.custom_minimum_size.y
		h._panel.position = Vector2(12.0, top)
		return null
	h._panel.position = Vector2(12.0, clampf((vp.y - h._panel.size.y) * 0.5, 12.0, 120.0))
	return Rect2(h._panel.position, h._panel.size)


## The trade picture (QA r17: one row was mostly an empty frame): the
## panel's name and "Y or Esc closes" line stacked above the goods table
## down to the ore rows (sell ore, buy what's cheap), the Volatiles Buy ringed.
func _trade_box() -> Dictionary:
	var h := econ_hud()
	if h == null:
		return {"to": "mining/trade", "box": [20, 222, 600, 354]}
	var labels := {}
	for n in h.find_children("*", "Label", true, false):
		var l := n as Label
		if l.is_visible_in_tree():
			for key in ["Goods", "Volatiles", "Ferrite ore", "Volatiles ice"]:
				if l.text == key:
					labels[key] = l.get_global_rect()
			if l.text.contains("closes"):
				labels["closes"] = l.get_global_rect()
	if not labels.has("Goods"):
		return {"to": "mining/trade", "box": [20, 222, 600, 354]}
	var g: Rect2 = labels.Goods
	var x0 := int(g.position.x - 12.0)
	var x1 := int(g.position.x + 690.0)
	var last: Rect2 = labels.get("Volatiles ice", labels.get("Ferrite ore", labels.get("Volatiles", g)))
	var out := {"to": "mining/trade", "box": [x0, int(g.position.y - 6.0), x1, int(last.end.y + 10.0)]}
	if labels.has("closes"):
		var c: Rect2 = labels.closes
		out["above"] = [x0, int(c.position.y - 36.0), x1, int(c.end.y + 6.0)]
	if labels.has("Volatiles"):
		var r: Rect2 = labels.Volatiles
		for bn in h.find_children("*", "Button", true, false):
			var br: Rect2 = (bn as Button).get_global_rect()
			if (bn as Button).text.begins_with("Buy") and absf(br.get_center().y - r.get_center().y) < 12.0:
				out["mark"] = [int(br.position.x - 6.0), int(br.position.y - 5.0), int(br.end.x + 6.0), int(br.end.y + 5.0)]
	return out
