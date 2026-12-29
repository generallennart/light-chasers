class_name RefitBar
extends PanelContainer
## FIT IT TO MY SHIP (specs/refit-at-dock-plan.md, step 3): while you sit at the
## helm of a ship docked at your own yard, this stands under the drawing. The
## button orders the change; beside and below it the price, the time, how much of
## the ship stays and what goes for good, all of it before the press. What the
## yard asks and answers is RefitYard's; nothing here is a rule.

## Vision, 29 Dec: said once, where the change is ordered (CombatShip.WORK_HULL).
const WEAKER := "The ship is weaker until the yard is done."
const MOST := 3          # rooms named in "Goes: ..."; the rest is counted

var b                    # the ship builder
var btn: Button
var price: RichTextLabel
var words: Label
var q := {}              # the yard's quote for the drawing as it stands
var state := ""          # "" = may be ordered, "same", "waits" = ordered, nothing taken off yet, "works"
var _key := []

const BY_HAND := "Done sooner if you hold %s in a room not built yet."


func _init(builder) -> void:
	b = builder
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	add_child(box)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 2)
	box.add_child(row)
	btn = Button.new()
	btn.pressed.connect(func(): b.fit_to_ship() if state != "waits" else b.fit_off())
	row.add_child(btn)
	price = RichTextLabel.new()
	price.bbcode_enabled = true
	price.fit_content = true
	price.scroll_active = false
	price.autowrap_mode = TextServer.AUTOWRAP_OFF
	price.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	price.add_theme_font_size_override("normal_font_size", 13)
	price.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(price)
	words = Label.new()
	words.add_theme_font_size_override("font_size", 13)
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(words)
	visible = false
	minimum_size_changed.connect(func(): b._relayout.call_deferred())


## The ship this player could have changed now, else null.
static func my_ship(arena: Node) -> Node:
	var econ = arena.economy
	var me: Dictionary = arena.crew.get(arena.multiplayer.get_unique_id(), {})
	if econ == null or me.get("seat", "") != "helm" or float(me.get("dead", 0.0)) > 0.0:
		return null
	var s = arena.ships.get(int(me.get("ship", 0)))
	if s == null or not s.alive or s.team != me.get("team", -1):
		return null
	var dock: Node = econ.docked_base(s)
	return s if dock != null and not FieldPost.is_post(dock) and dock.count_alive("yard") > 0 else null


## The ship this bar speaks of: mine, or while a change I ordered waits or is
## built the ship it is for, wherever I stand (cold run, 29 Dec: the bar went
## with the old cockpit).
static func ordered_ship(arena: Node) -> Node:
	var s := my_ship(arena)
	if s != null or arena.economy == null:
		return s
	for j in arena.economy.view.snap.get("jobs", []):
		if j.size() > 13 and not j[13].is_empty() and j[2] == arena.multiplayer.get_unique_id():
			return arena.ships.get(int(j[13][0]))
	return null


## The print of my team that stands before this change: "" = none.
static func before(arena: Node, ship_id: int) -> String:
	var last := []
	var j := job(arena, ship_id)
	for o in arena.economy.view.snap.get("jobs", []):
		if o == j:
			break
		if o[0] == j[0] and not o[3]:
			last = o
	if last.is_empty():
		return "is next in the yard"
	var lack: Dictionary = last[12] if last.size() > 12 else {}
	for m in lack:
		if float(lack[m]) >= 0.5:
			return "waits behind %s, which lacks %s %s" % [last[1], Items.num(ceilf(lack[m])), Items.label(m)]
	return "comes after %s, in %d s" % [last[1], ceili(last[4])]


## This ship's change in the yard's queue, [] = none (every peer reads it there).
static func job(arena: Node, ship_id: int) -> Array:
	for j in arena.economy.view.snap.get("jobs", []):
		if j.size() > 13 and not j[13].is_empty() and int(j[13][0]) == ship_id:
			return j
	return []


static func in_queue(arena: Node, ship_id: int) -> bool:
	return not job(arena, ship_id).is_empty()


## Why a change waits, without what this page says in its own words.
static func plain(wait: String) -> String:
	return wait.get_slice(", stays as", 0) if not "set aside" in wait else wait.get_slice(", ", 0)


static func short(kind: String, has: float, needs: float) -> bool:
	return has + 0.5 < needs


## "Keeps 10, moves 24, loses 5 of 39 parts." (vision, 29 Dec)
static func share_words(q: Dictionary) -> String:
	if q.keeps == q.of:
		return "Keeps all %d parts." % q.of
	var all := []
	for w in [["keeps", q.keeps], ["moves", q.moved.size()], ["loses", q.gone.size()]]:
		if w[1] > 0:
			all.append("%s %d" % w)
	return ", ".join(all).capitalize().left(1) + ", ".join(all).substr(1) + " of %d parts." % q.of


func refresh() -> void:
	var arena: Node = b.in_match.arena
	var s := ordered_ship(arena)
	var was := visible
	# After New the drawing is another ship, not a change of the docked one (QA, 29 Dec).
	visible = s != null and not b.cells.is_empty() and (not b.from_new or in_queue(arena, s.ship_id))
	if visible:
		var d: Dictionary = b._design()
		var key := [DesignLib.to_code(d), s.get_instance_id()]
		if key != _key:
			_key = key
			q = RefitYard.quote(arena.economy, s, d)
		_say(arena, s, d)
	if was != visible:
		b._relayout.call_deferred()


func _say(arena: Node, s: Node, d: Dictionary) -> void:
	var j := job(arena, s.ship_id)
	state = ("works" if j[6] else "waits") if not j.is_empty() else ("same" if q.same else "")
	btn.disabled = state in ["same", "works"]
	btn.text = "  FIT IT TO MY SHIP%s  " % ("" if q.becomes == "" or q.same or state == "works" else " · becomes a %s, crew needed %d" % [str(q.becomes).to_upper(), q.crew])
	b.main_button(btn, state == "" and not q.same and not b.to_print)
	price.text = ""
	if state == "works":
		words.text = "The yard is at work on your ship. If you leave now, the dock builds the rest when you come back. " + BY_HAND % Keybinds.label("fix")
		var me: Dictionary = arena.crew.get(arena.multiplayer.get_unique_id(), {})
		if me.get("seat", "") == "" and s.count_brains() == 0:
			words.text = "The yard is at work on your ship. Your old cockpit is off: you stand, and sit again when the new one is there. " + BY_HAND % Keybinds.label("fix")
	elif state == "waits":
		btn.text = "  CALL IT OFF  "
		words.text = "Your change %s. Nothing has been taken off. Leave and it waits for you." % (plain(j[13][1]) if str(j[13][1]) != "" else before(arena, s.ship_id))
		# The store goes down meanwhile: said, or it reads as a fault (economy, 29 Dec).
		var kept := []
		for m in j[13][2]:
			if j[13][2][m] >= 1.0:
				kept.append("%s %s" % [Items.num(floorf(j[13][2][m])), Items.label(m)])
		if not kept.is_empty():
			words.text += "\nThe yard has set aside %s for it from your store. They come back if you leave or call it off." % " and ".join(kept)
	elif q.same:
		words.text = "This is your ship as it flies. Change it here, then the yard fits the change to it. Or pick a bigger ship from the list below: the yard grows yours into it."
	else:
		var have: Dictionary = arena.economy.team_refined(s.team)
		var all := []
		for m in q.cost:
			if roundi(q.cost[m]) > 0:
				if short(m, have.get(m, 0.0), q.cost[m]):
					all.append("[color=#%s]! %s of %s %s[/color]" % [b.ERR.to_html(false), Items.num(have.get(m, 0.0)), Items.num(roundf(q.cost[m])), Items.label(m)])
				else:
					all.append("%s %s" % [Items.num(roundf(q.cost[m])), Items.label(m)])
		if all.is_empty():
			all.append("costs nothing")
		all.append("%d s" % ceili(maxf(q.time, RefitYard.MIN_TIME)))
		price.text = " · ".join(all)
		var moved := RefitYard.moved_words(s, q.moved.keys(), MOST)
		if ", " in moved.trim_suffix(", yard's time only."):   # many: the count above has them
			moved = "What moves costs only the yard's time."
		var goes := " ".join([RefitYard.goes_words(s, q.gone, MOST), moved]).strip_edges()
		if goes != "" and not q.cost.is_empty() and q.moved.is_empty() and q.order.all(func(i): return i < 0 or q.design.cells[i][0] in RefitYard.PLAIN):
			goes += " The price is for the plates over the hole."
		if q.goes.any(func(i): return s.types[i] in Defs.BRAINS):
			goes += " You stand up until the new cockpit is there."
		if (q.keeps + q.moved.size()) * 4 < q.of:   # another ship altogether: said what the other button would do
			var p: Dictionary = arena.economy.quote_design(s.team, d)
			goes += " Printing it costs %s and you keep the %s." % [", ".join(p.cost.keys().filter(func(m): return p.cost[m] >= 0.5).map(func(m): return "%s %s" % [Items.num(roundf(p.cost[m])), Items.label(m)])), s.design.name]
		words.text = share_words(q) + ("" if goes == "" else " " + goes) + ("" if q.order.is_empty() else " " + WEAKER)
