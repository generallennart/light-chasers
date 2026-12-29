class_name EndPage
extends Control
## The last page of a match: who won and why, the teams with their people, and what each
## person did (Deeds). The moment the whole table looks at one screen: the losing teams
## stand as large as the winner, only the top line differs.

const DIM := Color(0.02, 0.025, 0.045, 0.62)
const LINE_LETTERS := 64   # a person's line, two side by side at 1280
const HEADS := ["Cores home", "Cores taken", "Ships beaten", "Survey Data", "Ships lost", "Value lost"]


func build(hud: Node, said: Array, winner: int, mine: int, keep: Control, leave: Button) -> PanelContainer:
	var rules: Node = hud.rules
	theme = MenuLook.theme()
	var back := TextureRect.new()
	back.texture = load(LoadingScreen.VIEW_PATH % (int(rules.clock) % LoadingScreen.VIEWS + 1))
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var dim := ColorRect.new()
	dim.color = DIM
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(middle)
	var board := PanelContainer.new()
	board.add_to_group("mouse_page")
	board.mouse_filter = Control.MOUSE_FILTER_STOP
	board.add_theme_stylebox_override("panel", MenuLook.box(MenuLook.PLATE, MenuLook.WORD if winner < 0 else Clarity.glow(winner), 2, Vector2(28, 16), 6))
	board.custom_minimum_size = Vector2(980, 0)
	middle.add_child(board)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	board.add_child(box)

	# Who won, with the winner's sign on both sides; white: it is about you.
	var top := HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 22)
	box.add_child(top)
	if winner >= 0 and not rules.out.has(mine):
		top.add_child(_sign(winner, 40))
	top.add_child(MenuLook.title(said[0], 44, MenuLook.WORD, 3))
	if winner >= 0 and not rules.out.has(mine):
		top.add_child(_sign(winner, 40))
	for k in range(1, said.size()):
		var who_won: bool = rules.out.has(mine) and k == 1 + 1
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 10)
		if who_won:
			row.add_child(_sign(winner, 26))
		row.add_child(MenuLook.title(said[k], 24 if who_won else 18, MenuLook.WORD, 1))
		box.add_child(row)
	var time := MenuLook.title("Match time %d:%02d" % [int(rules.clock) / 60, int(rules.clock) % 60], 15, MenuLook.SOFT)
	time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(time)

	box.add_child(_teams(hud, winner))
	var deeds: Dictionary = hud.arena.deeds.duplicate()
	var here := WhoPlays.by_team(hud.arena.crew, Net.players, rules.teams)
	for t in here.size():   # whoever is here has a line
		for p in here[t]:
			if not deeds.has(p[1]):
				deeds[p[1]] = {"team": t}
	if not deeds.is_empty():
		box.add_child(HSeparator.new())
		box.add_child(_people(deeds, rules.clock))
	var fun := Deeds.table_line(hud.arena.deeds_prints)
	if fun != "":
		var l := MenuLook.title(fun, 16, MenuLook.LIT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 24)
	if keep:
		foot.add_child(keep)
	foot.add_child(leave)
	box.add_child(foot)
	return board


static func _sign(team: int, px: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(px, px)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.draw.connect(func(): TeamSign.draw(c, Vector2(px, px) * 0.5, px * 0.35, team))
	return c


## A row per team, the winner first, then as they went out last.
func _teams(hud: Node, winner: int) -> Control:
	var rules: Node = hud.rules
	var grid := GridContainer.new()
	grid.columns = 3 + HEADS.size()
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 5)
	for h: String in ["", "", ""] + HEADS:
		var l := MenuLook.title(h, 13, MenuLook.SOFT, 0)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(l)
	var order := range(rules.teams)
	order.sort_custom(func(a, b): return [int(a != winner), int(rules.out.has(a)), a] < [int(b != winner), int(rules.out.has(b)), b])
	var here := WhoPlays.by_team(hud.arena.crew, Net.players, rules.teams)
	for t: int in order:
		grid.add_child(_sign(t, 26))
		var name := MenuLook.title(Clarity.TEAM_NAMES[t % 4] + (" (out)" if rules.out.has(t) else ""), 18, Clarity.ink(Clarity.glow(t)))
		name.custom_minimum_size.x = 118
		grid.add_child(name)
		var who: Array = here[t].map(func(p): return p[1])
		for n: String in hud.arena.deeds:   # also who has left
			if int(hud.arena.deeds[n].get("team", -1)) == t and not n in who:
				who.append(n)
		var people := MenuLook.text(", ".join(who) if who else "bots", 16, MenuLook.WORD if who else MenuLook.SOFT, 250)
		people.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		grid.add_child(people)
		var st: Dictionary = rules.stats.get(t, {})
		for v in [st.get("cores_delivered", 0), st.get("cores_taken", 0), st.get("kills", 0), hud.galaxy.survey_data.get(t, 0), st.get("ships_lost", 0), st.get("value_lost", 0)]:
			var l := MenuLook.title(Deeds.count("", float(v)), 17, MenuLook.WORD, 0)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			grid.add_child(l)
	return grid


## What everybody did: sign, name, what they were, and up to three things, the most first.
func _people(deeds: Dictionary, clock: float) -> Control:
	var grid := GridContainer.new()
	grid.columns = 1 if deeds.size() <= 3 else 2 if deeds.size() <= 10 else 3
	var three := grid.columns == 3
	grid.add_theme_constant_override("h_separation", 30)
	grid.add_theme_constant_override("v_separation", 7)
	var names := deeds.keys()
	names.sort_custom(func(a, b): return [int(deeds[a].team), a] < [int(deeds[b].team), b])
	for who: String in names:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 10)
		row.add_child(_sign(int(deeds[who].team), 24))
		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.add_theme_constant_override("separation", -1)
		row.add_child(words)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 10)
		var nm := MenuLook.title(who, 17, MenuLook.WORD, 0)
		head.add_child(nm)
		head.add_child(MenuLook.title(Deeds.called(deeds[who]) if not Deeds.line(who, deeds).is_empty() else Deeds.spent(deeds[who], clock)[0], 15, MenuLook.SKY, 1))
		words.add_child(head)
		var line := Deeds.line(who, deeds)
		var said := ""
		for e in line.slice(0, 3):   # as many as the line holds whole
			var more: String = str(e[0]) if said == "" else said + "  ·  " + str(e[0])
			if more.length() <= (42 if three else LINE_LETTERS):
				said = more
		var l := MenuLook.text(said if said != "" else Deeds.spent(deeds[who], clock)[1], 14, MenuLook.SOFT, 300 if three else 430)
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.add_child(l)
		grid.add_child(row)
	return grid
