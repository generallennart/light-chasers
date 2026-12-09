extends Control
## Storage HUD (top centre) and the shipyard panel (Y). Materials always show
## their shape: square = Ferrite, droplet = Volatiles. Colours are muted.

var view: Node
var _font: Font
var _notices: Array = []           # [text, until]
var _panel: PanelContainer
var _list: VBoxContainer
var _panel_clock := 0.0

const TEXT := Color("e8e4da")
const DIM := Color("a09c92")
const WARN := Color("ffb000")      # amber: never relies on red vs green


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	_build_panel()
	if "--econ-panel" in OS.get_cmdline_user_args():
		get_tree().create_timer(4.0).timeout.connect(func():
			_panel.visible = true
			_refresh_panel())


func econ() -> Node:
	return view.econ


func _me() -> Dictionary:
	return econ().arena.crew.get(multiplayer.get_unique_id(), {})


func notice(text: String) -> void:
	_notices.append([text, Time.get_ticks_msec() / 1000.0 + 4.0])


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Y:
			_panel.visible = not _panel.visible
			if _panel.visible:
				_refresh_panel()
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_N and _me().get("seat", "") == "helm":
			econ().toggle_mining.rpc_id(1, _me().ship)
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	queue_redraw()
	if _panel.visible:
		_panel_clock += delta
		if _panel_clock > 0.5:
			_panel_clock = 0.0
			_refresh_panel()


# --- Drawing ----------------------------------------------------------------------

func _icon(at: Vector2, m: String, size: float, raw := false) -> void:
	var col: Color = EconDefs.MATERIALS[m].color.lightened(0.25)
	match EconDefs.MATERIALS[m].icon:
		"square":
			draw_rect(Rect2(at - Vector2(size, size) * 0.5, Vector2(size, size)), col)
		"droplet":
			var r := size * 0.42
			var c := at + Vector2(0, size * 0.15)
			draw_circle(c, r, col)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.92, -r * 0.35), c + Vector2(r * 0.92, -r * 0.35), at + Vector2(0, -size * 0.6)]), col)
	if raw:
		# Raw crates have a jagged edge: a dark notch marks them.
		draw_line(at + Vector2(-size * 0.5, size * 0.5), at + Vector2(size * 0.5, -size * 0.5), Color(0, 0, 0, 0.7), 2.0)


## Any item's icon: shape first, colour second (colourblind rule).
func _kind_icon(at: Vector2, kind: String, size: float) -> void:
	var m := Items.material(kind)
	if m != "":
		_icon(at, m, size, Items.is_ore(kind))
		return
	var col: Color = Items.KINDS.get(kind, {}).get("color", Color.WHITE)
	var h := size * 0.5
	match Items.KINDS.get(kind, {}).get("shape", ""):
		"bullet":
			draw_rect(Rect2(at + Vector2(-h * 0.45, -h * 0.4), Vector2(h * 0.9, h * 1.4)), col)
			draw_circle(at + Vector2(0, -h * 0.4), h * 0.45, col)
		"rocket":
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -h), at + Vector2(h * 0.5, h), at + Vector2(-h * 0.5, h)]), col)
		"battery":
			draw_rect(Rect2(at + Vector2(-h * 0.5, -h * 0.7), Vector2(h, h * 1.6)), col, false, 1.5)
			draw_rect(Rect2(at + Vector2(-h * 0.5, 0), Vector2(h, h * 0.9)), col)
		_:
			draw_circle(at, h * 0.7, col)


## My ship's storage squares, one box each: what kind sits in it, how full.
func _squares(at: Vector2, sid: int) -> void:
	var s = econ().arena.ships.get(sid)
	var st: Storage = Storage.current
	if s == null or st == null:
		return
	var sq: Array = st.squares(s, st.view(sid))
	var size := 11.0
	var per_row := 8
	for k in mini(sq.size(), 16):
		var p := at + Vector2((k % per_row) * (size + 2), (k / per_row) * (size + 2))
		draw_rect(Rect2(p, Vector2(size, size)), Color(1, 1, 1, 0.25), false, 1.0)
		if sq[k].kind != "":
			_kind_icon(p + Vector2(size, size) * 0.5, sq[k].kind, size - 3)
	if sq.size() > 16:
		_text(at + Vector2(per_row * (size + 2) + 2, size), "+%d" % (sq.size() - 16), DIM, 11)


func _text(at: Vector2, s: String, col := TEXT, size := 16) -> float:
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## One row of material counts; returns the x after it.
func _row(x: float, y: float, label: String, ref: Dictionary, raw: Dictionary) -> float:
	x += _text(Vector2(x, y), label, DIM, 14) + 10
	for m in EconDefs.SLICE:
		_icon(Vector2(x + 7, y - 5), m, 13)
		x += 18 + _text(Vector2(x + 18, y), "%d" % int(ref.get(m, 0.0)))
		x += 14
	var any_raw := false
	for m in EconDefs.SLICE:
		if raw.get(m, 0.0) >= 1.0:
			any_raw = true
	if any_raw:
		x += _text(Vector2(x, y), "raw", DIM, 13) + 6
		for m in EconDefs.SLICE:
			if raw.get(m, 0.0) >= 1.0:
				_icon(Vector2(x + 6, y - 5), m, 11, true)
				x += 16 + _text(Vector2(x + 16, y), "%d" % int(raw[m]), DIM, 14) + 10
	return x


func _draw() -> void:
	var snap: Dictionary = view.snap
	if snap.is_empty():
		return
	var me := _me()
	if me.is_empty():
		return
	var team: int = me.team
	var ships: Dictionary = snap.ships
	# Team storage = cargo of the team's bases.
	var ref := {}
	var raw := {}
	var cap := 0.0
	var sq_used := 0
	for id in ships:
		var s = econ().arena.ships.get(id)
		if s and s.team == team and econ().is_base(s):
			var e: Array = ships[id]
			EconDefs.add_to(ref, {"ferrite": e[2], "volatiles": e[3]})
			EconDefs.add_to(raw, {"ferrite": e[0], "volatiles": e[1]})
			cap += e[4]
			sq_used += e[10] if e.size() > 10 else 0
	# Top left, above the sensor globe, at most 430 px wide so it never
	# reaches your ship's title on the right (clarity layout pass).
	var y := 20.0
	var x := 22.0
	var rows := 2
	var sid: int = me.get("ship", 0)
	if sid == 0:
		sid = me.get("walk", 0)
	var mine_e: Array = ships.get(sid, [])
	if not mine_e.is_empty():
		rows = 3
	var docked = econ().arena.ships.get(sid)
	var is_docked: bool = docked != null and econ().docked_base(docked) != null
	if is_docked:
		rows = 4
	# Calm flight: one compact line (G's "focus on play"). The full block
	# shows at a yard, with cargo aboard, with the shipyard panel or map
	# open, or while Alt is held (clarity HUD pass, v1).
	var cargo := 0.0
	if not mine_e.is_empty():
		cargo = float(mine_e[0]) + float(mine_e[1]) + float(mine_e[2]) + float(mine_e[3])
	var mr = econ().arena.get("match_rules")
	var gh = mr.get("_hud") if mr != null else null
	var map_open: bool = gh != null and gh.get("map_mode") != null and int(gh.map_mode) != 0
	var full: bool = is_docked or _panel.visible or cargo >= 1.0 or map_open or Input.is_key_pressed(KEY_ALT) or not Clarity.knob_compact_store
	if not full:
		draw_rect(Rect2(x - 12, 4, 250, 26), Color(0.03, 0.04, 0.07, 0.6))
		Clarity.top_reserved = 30.0
		var xe := _row(x, y, "TEAM", ref, raw)
		_text(Vector2(xe + 8, y), "Alt: details", DIM, 12)
		_draw_jobs_and_notices(snap, team)
		return
	draw_rect(Rect2(x - 12, 4, 430, 8 + rows * 19), Color(0.03, 0.04, 0.07, 0.7))
	Clarity.top_reserved = 12.0 + rows * 19.0
	_row(x, y, "TEAM STORE", ref, raw)
	_text(Vector2(x + 250, y), "%d/%d sq" % [sq_used, int(cap)], WARN if sq_used >= cap and cap > 0 else DIM, 13)
	_text(Vector2(x + 335, y), "Y shipyard", DIM, 13)
	# My ship's cargo, magazines and miners.
	if not mine_e.is_empty():
		var e: Array = mine_e
		y += 19
		_row(x, y, "SHIP CARGO", {"ferrite": e[2], "volatiles": e[3]}, {"ferrite": e[0], "volatiles": e[1]})
		if e[4] > 0:
			var su: int = e[10] if e.size() > 10 else 0
			_text(Vector2(x + 250, y), "%d/%d sq" % [su, int(e[4])], WARN if su >= e[4] else DIM, 13)
			_squares(Vector2(x + 335, y - 11), sid)
		y += 19
		var xs := x
		if e[6] > 0:
			xs += _text(Vector2(xs, y), "AMMO %d/%d" % [e[5], e[6]], WARN if e[5] == 0 else DIM, 13) + 14
		if e.size() > 12 and (e[11] > 0.0 or e[12] > 0.0):
			xs += _text(Vector2(xs, y), "STORED %d shells %d rockets" % [int(e[11]), int(e[12])], DIM, 13) + 14
		var s = econ().arena.ships.get(sid)
		if econ().arena.get("galaxy") != null and e.size() > 9:
			# Jump fuel: free jumps left in the tanks, then refined Volatiles.
			xs += _text(Vector2(xs, y), "FUEL %d free jump%s" % [e[9], "" if e[9] == 1 else "s"] if e[9] > 0 else "FUEL from Volatiles", DIM, 13) + 14
		if s and "mining" in s.types:
			_text(Vector2(xs, y), "MINING %s (N)" % ("OFF" if e[7] else "ON"), DIM, 13)
		if is_docked:
			_text(Vector2(x, y + 19), "DOCKED: unloading, rearming, repairing", DIM, 13)
	_draw_jobs_and_notices(snap, team)


func _draw_jobs_and_notices(snap: Dictionary, team: int) -> void:
	# Prints in progress for my team.
	var py := Clarity.under_globe_next  # under the globe and galaxy status
	for j in snap.jobs:
		if j[0] != team:
			continue
		var label: String
		if j[3]:
			continue
		elif j[6]:
			label = "Printing %s  %d%%  about %ds of work left, %d parts to go%s" % [j[1], int(100.0 * (1.0 - j[4] / maxf(j[5], 0.01))), ceili(j[4]), j[7], "  (launching)" if j[8] else ""]
		else:
			label = "Queued %s: waiting for materials" % j[1]
		_text(Vector2(Clarity.under_globe_x, py), label, DIM, 13)
		py += 17
	# Notices.
	var now := Time.get_ticks_msec() / 1000.0
	_notices = _notices.filter(func(n): return n[1] > now)
	var ny := get_viewport_rect().size.y * 0.3
	for n in _notices:
		var tw := _font.get_string_size(n[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		_text(Vector2(get_viewport_rect().size.x * 0.5 - tw * 0.5, ny), n[0], WARN, 18)
		ny += 24


# --- Shipyard panel ------------------------------------------------------------------

func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.visible = false
	_panel.custom_minimum_size = Vector2(620, 520)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.08, 0.92)
	sb.border_color = Color("5e7b8c")
	sb.set_border_width_all(2)
	sb.set_content_margin_all(12)
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(600, 500)
	_panel.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)


func _refresh_panel() -> void:
	_panel.position = ((get_viewport_rect().size - _panel.size) * 0.5).floor()
	for c in _list.get_children():
		c.queue_free()
	var me := _me()
	if me.is_empty():
		return
	var head := Label.new()
	head.text = "SHIPYARD  (Y closes)\nParts are paid from team storage as the frame grows. Lost ships are not refunded."
	_list.add_child(head)
	var spare := 0
	for id in view.snap.get("parked", []):
		var ps = econ().arena.ships.get(id)
		if ps and ps.team == me.team:
			spare += 1
	var sp := Label.new()
	sp.text = "\nTAKE A SHIP  (spares parked at base: %d, or join a teammate's crew)" % spare
	sp.add_theme_color_override("font_color", DIM)
	_list.add_child(sp)
	var arena: Node = econ().arena
	var ids: Array = arena.ships.keys()
	ids.sort()
	for id in ids:
		var s = arena.ships[id]
		if not s.alive or s.team != me.team or econ().is_base(s):
			continue
		var free_seat := ""
		for seat in s.seats():
			if not arena.seat_taken(id, seat):
				free_seat = seat
				break
		if free_seat == "" or (me.get("ship", 0) == id):
			continue
		var b := Button.new()
		var parked: bool = id in view.snap.get("parked", [])
		b.text = ("Take spare %s (pilot)" if parked else "Join %s as %s") % ([s.design.name] if parked else [s.design.name, DesignLib.SEAT_NAMES.get(free_seat, free_seat)])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var seat_to := free_seat
		b.pressed.connect(func(): arena.request_seat.rpc_id(1, id, seat_to))
		_list.add_child(b)
	var paid_title := Label.new()
	paid_title.text = "\nPRINT  (value · time · cost · storage now)  Parts are paid as the frame grows."
	paid_title.add_theme_color_override("font_color", DIM)
	_list.add_child(paid_title)
	for n in DesignLib.names():
		if n == "Outpost":
			continue
		var q: Dictionary = econ().quote(me.team, n)
		var b := Button.new()
		var cost: Dictionary = q.cost
		var state := "ready" if q.full else ("%d ghost parts" % q.ghosts if q.ok else "not enough")
		b.text = "%s  ·  %d  ·  %ds  ·  Ferrite %d  Volatiles %d  ·  %s" % [n, int(q.value), int(q.time), int(cost.get("ferrite", 0)), int(cost.get("volatiles", 0)), state]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = DesignLib.get_design(n).get("note", "")
		if not q.ok:
			b.modulate = Color(0.75, 0.75, 0.75)
		b.pressed.connect(func(): econ().request_print.rpc_id(1, n))
		_list.add_child(b)
	var jobs: Array = view.snap.get("jobs", [])
	for k in jobs.size():
		var j: Array = jobs[k]
		if j[0] != me.team or j[3]:
			continue
		var idx := k
		if not j[6]:
			var c := Button.new()
			c.text = "Cancel queued %s (nothing built yet)" % j[1]
			c.pressed.connect(func(): econ().cancel_print.rpc_id(1, idx))
			_list.add_child(c)
		elif j[9] and not j[8]:
			var l := Button.new()
			l.text = "Launch %s now: %d unbuilt parts fly as ghosts, filled in at a dock" % [j[1], j[7]]
			l.pressed.connect(func(): econ().launch_print.rpc_id(1, idx))
			_list.add_child(l)
