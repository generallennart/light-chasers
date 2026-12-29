extends "res://scripts/economy/shipyard_panel.gd"
## The POST plate (Y at a field post, docked or on foot): the post from above
## and one row per addition. No shipyard here. Rules: field_posts.gd.

const PW := 860.0
const PH := 520.0
const PLAN := Rect2(18, 92, 300, 400)
const ROW := 60.0

var _over := ""                    # addition under the mouse: its place lights up in the plan


func open() -> void:
	visible = true
	size = Vector2(PW, PH)
	position = ((get_viewport_rect().size - size) * 0.5).floor()
	_keep_under_card()


## Under a lesson's card, as far as the screen allows; the card's words change
## while the plate is open.
func _keep_under_card() -> void:
	var card := Clarity.card_rect()
	if card.has_area():
		var mid := floorf((get_viewport_rect().size.y - size.y) * 0.5)
		position.y = clampf(card.end.y + 8.0, mid, maxf(mid, get_viewport_rect().size.y - size.y - 8.0))


## The post you stand in or are docked at (null = none).
func post() -> Node:
	var arena: Node = econ().arena
	var me := _me()
	var s = arena.ships.get(me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0))
	if s == null:
		return null
	var b = s if econ().is_base(s) else econ().docked_base(s)
	return b if b != null and FieldPost.is_post(b) else null


func _draw() -> void:
	_hits.clear()
	_keep_under_card()
	var p := post()
	if p == null:
		visible = false   # it was lost, or you left
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	var info: Dictionary = hud.view.snap.get("posts", {}).get(p.ship_id, {})
	var own: Array = info.get("own", [])
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	draw_rect(Rect2(Vector2.ZERO, size), LINE, false, 2.0)
	_t(Vector2(18, 30), p.mark_name().to_upper(), TEXT, 22)
	_t(Vector2(PW - 84, 30), "Y closes", DIM, 13)
	var have: Dictionary = econ().team_refined(p.team)
	var hx := 18.0
	_icon(Vector2(hx + 7, 52), "ferrite", 13)
	hx += 18 + _t(Vector2(hx + 18, 57), "%d Ferrite" % int(have.get("ferrite", 0.0)), TEXT, 15) + 16
	_icon(Vector2(hx + 7, 52), "volatiles", 13)
	hx += 18 + _t(Vector2(hx + 18, 57), "%d Volatiles" % int(have.get("volatiles", 0.0)), TEXT, 15) + 16
	_t(Vector2(hx, 57), "in all your team's bases", DIM, 13)
	var arena: Node = econ().arena
	var here = arena.ships.get(_me().get("ship", 0))
	if here != null and arena.match_rules != null and arena.match_rules.can_walk_in(here, p):
		_button(Rect2(PW - 292, 40, 280, 24), "Walk into the post", func(): arena.request_seat.rpc_id(1, p.ship_id, "crew"))
	draw_line(Vector2(12, 72), Vector2(PW - 12, 72), Color(LINE, 0.6), 1.0)
	_draw_plan(p, own)
	var x := PLAN.end.x + 20.0
	var y := 92.0
	_t(Vector2(x, y + 6), "Add to it:  %d places, %d used" % [FieldPost.max_places(p), own.size()], TEXT, 15)
	y += 20.0
	_over = ""
	for what in FieldPost.ADDITIONS:
		var r := Rect2(x, y, PW - x - 18, ROW - 6)
		if r.has_point(get_local_mouse_position()):
			_over = what
		_draw_row(r, p, what, own, info.get("kit", false))
		y += ROW
	_t(Vector2(x, y + 18), _work_line(p, info), DIM, 13)


func _draw_row(r: Rect2, p: Node, what: String, own: Array, kit: bool) -> void:
	var a: Dictionary = FieldPost.ADDITIONS[what]
	var at := FieldPost.places(p, what)
	var mine: Array = at.filter(func(pl): return pl in own)
	var busy: bool = mine.any(func(pl): return _missing(p, pl) > 0)
	draw_rect(r, Color(1, 1, 1, 0.09 if _over == what else 0.04))
	if not mine.is_empty():
		draw_rect(Rect2(r.position, Vector2(4, r.size.y)), ACCENT)
	var title: String = a.name
	if at.size() > 1 and not mine.is_empty():
		title += "  %d of %d" % [mine.size(), at.size()]
	_t(r.position + Vector2(14, 22), title, TEXT, 16)
	_t(r.position + Vector2(14, 42), a.line, DIM, 13)
	var cost := FieldPost.cost_of(FieldPost.price(what))
	var cx := r.position.x + 262.0
	for m in cost:
		_icon(Vector2(cx, r.position.y + 27), m, 12)
		cx += 16 + _t(Vector2(cx + 11, r.position.y + 32), "%d" % int(cost[m]), TEXT, 14) + 14
	var b := Rect2(r.end.x - 118, r.position.y + 11, 108, 32)
	var word := ""
	if busy:
		word = "Building"
	elif mine.size() == at.size():
		word = "Built"
	elif kit:
		word = "Unfolding"
	elif own.size() >= FieldPost.max_places(p):
		word = "No place left"
	if word == "":
		_button(b, "ADD", func(): econ().post_action.rpc_id(1, "buy", p.ship_id, what))
	else:
		draw_rect(b, Color(LINE, 0.4), false, 1.0)
		var ww := _font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		_t(b.position + Vector2((b.size.x - ww) * 0.5, 21), word, DIM, 13)


func _work_line(p: Node, info: Dictionary) -> String:
	if info.get("kit", false):
		return "The post is still unfolding, %d %% done." % int(100.0 * float(info.get("done", 0.0)))
	if int(info.get("parts", 0)) <= 0:
		return "Parts are paid from your bases as they grow."
	var n := int(info.parts)
	var words := "Building: %d part%s to go." % [n, "" if n == 1 else "s"]
	if EconDefs.value_of(econ().team_refined(p.team)) < 20.0:
		words += " It waits for materials."
	return words


## Parts of a place still to build.
func _missing(p: Node, place: String) -> int:
	return FieldPost.parts_of(p.design, place).filter(func(i): return FieldPosts.planned(p, i)).size()


## From above: what stands is filled, what is being built is an outline, a
## free place is a faint outline; the row under the mouse lights its place.
func _draw_plan(p: Node, own: Array) -> void:
	var cells: Array = p.design.cells
	var mn := Vector2(1e9, 1e9)
	var mx := -mn
	var top := {}
	for i in cells.size():
		for c in DesignLib.covered(cells[i]):
			var k := Vector2i(c.x, c.z)
			mn = mn.min(Vector2(k))
			mx = mx.max(Vector2(k))
			# A free place never hides what stands under or over it.
			var rank: float = c.y + (0.0 if not p.ghost[i] else -20.0 if p.design.places[i] in own + [""] else -40.0)
			if not top.has(k) or rank > top[k][1]:
				top[k] = [i, rank]
	var n := mx - mn + Vector2.ONE
	var px := floorf(minf(PLAN.size.x / n.x, PLAN.size.y / n.y))
	var o := PLAN.position + (PLAN.size - n * px) * 0.5
	for k: Vector2i in top:
		var i: int = top[k][0]
		var cell := Rect2(o + (Vector2(k) - mn) * px + Vector2(0.5, 0.5), Vector2(px - 1, px - 1))
		var place: String = p.design.places[i]
		var col: Color = Defs.MODULES.get(p.types[i], {}).get("color", Color.GRAY)
		if not p.ghost[i]:
			draw_rect(cell, col.darkened(0.15))
			if Defs.MODULES.get(p.types[i], {}).has("weapon"):
				draw_circle(cell.get_center(), px * 0.22, Color(1, 1, 1, 0.85))
		elif place in own or place == "":
			draw_rect(cell, Color(TEXT, 0.8), false, 1.5)
		else:
			draw_rect(cell, Color(LINE, 0.45), false, 1.0)
	if _over == "":
		return
	for place in FieldPost.ADDITIONS[_over].at:
		var box := Rect2()
		for i in FieldPost.parts_of(p.design, place):
			for c in DesignLib.covered(cells[i]):
				var cell := Rect2(o + (Vector2(c.x, c.z) - mn) * px, Vector2(px, px))
				box = cell if box.size == Vector2.ZERO else box.merge(cell)
		draw_rect(box.grow(2.0), Color("fffbe8"), false, 2.0)
