class_name DrawAlong
extends RefCounted
## What you see of a teammate who draws on your ship (specs/draw-together-plan.md,
## section 3): the part in their hand as four corners with their name, a dot at
## their deck, what they placed for one second, and the row "Ben draws along".
## The line between the games is DrawLine; here is only the picture.

const LIVE := false          # until vision has seen it; --draw-along switches it on
# Two seat colours that stay apart for colour-blind people, then two more. The
# name always stands beside: never colour alone.
const COLORS := [Color("e39bc4"), Color("f0e442"), Color("ffffff"), Color("8fe3b0")]
const FLASH := 1.0           # s

var b: Node                  # the builder
var row: HBoxContainer
var _who: RichTextLabel
var _ask: AskBox
var _then := Callable()


static func on() -> bool:
	return LIVE or OS.get_cmdline_user_args().has("--draw-along")


func _init(builder: Node) -> void:
	b = builder


static func color_of(line: DrawLine, peer: int) -> Color:
	return COLORS[maxi(0, line.members.find(peer)) % COLORS.size()]


## "Ben", "Ben and Cem", "Ben, Cem and Dana".
static func names(list: Array) -> String:
	return list[0] if list.size() == 1 else "%s and %s" % [", ".join(list.slice(0, -1)), list[-1]]


## "Ben draws along" on the owner's side, "Anna's ship, you draw along" on the other.
static func words(line: DrawLine) -> String:
	var others := line.members.filter(func(p): return p != line.me() and p != line.owner_id).map(func(p): return line._name(p))
	if line.owner_id == line.me():
		return "%s draw%s along" % [names(others), "s" if others.size() == 1 else ""]
	var whose := line._name(line.owner_id)
	return "%s%s ship, %s draw along" % [whose, "'" if whose.ends_with("s") else "'s", "you" if others.is_empty() else names(["you"] + others)]


# --- The row under the ship's name -------------------------------------------------

func build_row(box: Control) -> void:
	row = HBoxContainer.new()
	row.visible = false
	_who = RichTextLabel.new()
	_who.bbcode_enabled = true
	_who.fit_content = true
	_who.scroll_active = false
	_who.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_who.add_theme_font_size_override("normal_font_size", 14)
	row.add_child(_who)
	var alone := Button.new()
	alone.text = "Alone"
	alone.tooltip_text = "Each goes on with a copy of their own."
	alone.focus_mode = Control.FOCUS_NONE
	alone.pressed.connect(func():
		var l: DrawLine = b._shared_line()
		if l:
			l.go_alone())
	row.add_child(alone)
	box.add_child(row)


## I draw on a teammate's ship.
func guest() -> bool:
	var line: DrawLine = b._shared_line()
	return line != null and line.owner_id != line.me()


func _owner() -> String:
	var line: DrawLine = b._shared_line()
	return line._name(line.owner_id) if line else ""


func not_mine(what: String) -> String:
	return "This is %s's ship: only %s can %s." % [_owner(), _owner(), what]


var _copy := ["", 0, -1]   # my copy of their ship: its name, whose, which


## A guest's Save: a copy among my own ships, the drawing goes on as it is. A
## second one writes over the first. "" = it did not work.
func save_copy() -> String:
	var line: DrawLine = b._shared_line()
	var d: Dictionary = b._design()
	if d.name == "" or d.name == "Unnamed":
		b._no("The ship has no name yet: %s gives it one." % _owner())
		return ""
	if _copy[0] != "" and _copy[1] == line.owner_id and _copy[2] == b._ship_no and DesignLib.has(_copy[0]):
		d.name = _copy[0]
	elif DesignLib.is_preset(d.name):
		d.name = DesignLib.free_name(d.name + " mk2")
	elif DesignLib.has(d.name):
		d.name = DesignLib.free_name(d.name)
	var err := DesignLib.save(d)
	if err != "":
		b._no(err)
		return ""
	_copy = [d.name, line.owner_id, b._ship_no]
	b._refresh_lists()
	b.pick_back()
	b._say("Your own copy is saved as %s. You still draw on %s's ship." % [d.name, _owner()])
	return d.name


var _was_guest := false


## What the buttons do for a guest: the ship's name, paint and end are its owner's.
func _buttons() -> void:
	var g := guest()
	if g or _was_guest:
		_was_guest = g
		b.pick_back()   # the list names their ship, or mine again
	b._save_btn.text = "Save copy" if g else "Save"
	b._save_btn.tooltip_text = "A copy among your own ships. %s's ship stays as it is." % _owner() if g else ""
	b._delete_btn.modulate.a = 0.4 if g else 1.0
	b._delete_btn.tooltip_text = not_mine("delete it") if g else ""
	b._name_edit.editable = not g
	b._name_edit.tooltip_text = not_mine("name it") if g else ""
	b._paint_row.modulate.a = 0.4 if g else 1.0
	b._paint_row.tooltip_text = not_mine("paint it") if g else ""
	b._test_btn.tooltip_text = "Your team's store pays, whoever of you presses it." if b._shared_line() else ""
	for c in b._shade_buttons + b._pattern_buttons:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE if g else Control.MOUSE_FILTER_STOP   # disabled would take the colours away


func refresh(line: DrawLine) -> void:
	_buttons()
	if row == null:   # switched off
		return
	row.visible = line != null
	if line:
		var said := words(line)
		for p in line.members:
			if p != line.me():
				var n := line._name(p)
				said = said.replace(n, "[color=#%s]%s[/color]" % [color_of(line, p).to_html(false), n.replace("[", "(")])
		if _who.text != said:
			_who.text = said


## New, Load and Paste change the ship for everybody: the owner is asked once. A
## guest leaves the ship by them.
func ask(line: DrawLine, what: String, then: Callable) -> void:
	_then = then
	if _ask == null:
		_ask = AskBox.new()
		b._ui.add_child(_ask)
		_ask.answered.connect(func(a):
			var go := _then
			_then = Callable()
			if a == "go" and go.is_valid():
				go.call()
			else:
				b.pick_back())
	if guest():
		_ask.ask("You draw on %s's ship" % _owner(),
			"%s: you go on alone, on another ship.\n%s's ship stays, with all you built on it.\n\nFor a copy of your own press Save copy first." % [what, _owner()],
			[["stay", "Stay"], ["go", what]], "stay")
		return
	var others := names(line.members.filter(func(p): return p != line.me()).map(func(p): return line._name(p)))
	_ask.ask("%s drawing along too" % (others + (" is" if line.members.size() == 2 else " are")),
		"%s: the ship on both grids changes.\n\nTo keep this one with %s, go on building." % [what, others] if line.members.size() == 2 else "%s: the ship on every grid changes.\n\nTo keep this one, go on building." % what,
		[["stay", "Go on building"], ["go", what]], "stay")


# --- On the grid and in the side view ------------------------------------------------

func draw(ed: Control, line: DrawLine) -> void:
	var font := ThemeDB.fallback_font
	var mine := Rect2()
	if b._hover_ok:
		mine = b._cell_rect(b._hover, Vector3i.ONE if b._hand_empty else DesignLib.footprint(b.tool, b.rot)).grow(2.0)
	var now := Time.get_ticks_msec()
	var tags: Array[Rect2] = []
	var named := {}   # one name for a click with mirror copies, none where the hand still names it
	for p in line.hands:
		if line.hands[p][1] != null and line.hands[p][2] == b.layer:
			named[p] = true
	for f: Array in line.flashes:
		var left: float = (f[0] - now) / (FLASH * 1000.0)
		if left <= 0.0 or not _on_deck(f[2], f[3]):
			continue
		var col := color_of(line, f[1])
		var r: Rect2 = b._cell_rect(Vector3i(f[2].x, b.layer, f[2].z), f[3])
		if f[4]:
			ed.draw_rect(r, Color(col, 0.45 * left))
		ed.draw_rect(r.grow(2.0), Color(col, minf(1.0, left * 2.0)), false, 2.5)
		if not named.has(f[1]):
			named[f[1]] = true
			_tag(ed, font, r, line._name(f[1]), col, mine, tags)
	for p in line.hands:
		var h: Array = line.hands[p]
		if not p in line.members or h[1] == null or h[2] != b.layer:
			continue
		var sz := Vector3i.ONE if h[3] == "" else DesignLib.footprint(h[3], h[4])
		var r: Rect2 = b._cell_rect(h[1], sz).grow(3.0)
		var col := color_of(line, p)
		_corners(ed, r, col)
		var n := line._name(p)
		_tag(ed, font, r, n if h[3] == "" else "%s: %s" % [n, b._pname(h[3])], col, mine, tags)


func _on_deck(at: Vector3i, sz: Vector3i) -> bool:
	return b.layer >= at.y and b.layer < at.y + sz.y


## Four corners, never a full frame: nobody takes it for a part or a mark.
func _corners(ed: Control, r: Rect2, col: Color) -> void:
	var arm := clampf(r.size.x * 0.3, 5.0, 14.0)
	for c in [[r.position, 1, 1], [Vector2(r.end.x, r.position.y), -1, 1], [r.end, -1, -1], [Vector2(r.position.x, r.end.y), 1, -1]]:
		for w in [[4.5, Color(0, 0, 0, 0.7)], [2.5, col]]:
			ed.draw_line(c[0], c[0] + Vector2(arm * c[1], 0), w[1], w[0])
			ed.draw_line(c[0], c[0] + Vector2(0, arm * c[2]), w[1], w[0])


## The name beside the frame, never over the cell I am at, nor over another name.
func _tag(ed: Control, font: Font, r: Rect2, text: String, col: Color, mine: Rect2, tags: Array[Rect2]) -> void:
	var sz := Vector2(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 8.0, 16.0)
	for at: Vector2 in [Vector2(r.position.x, r.position.y - 18.0), Vector2(r.position.x, r.end.y + 2.0), Vector2(r.end.x + 3.0, r.position.y), Vector2(r.position.x - sz.x - 3.0, r.position.y)]:
		var t := Rect2(at, sz)
		if t.intersects(mine) or not Rect2(Vector2.ZERO, ed.size).encloses(t) or tags.any(func(o): return o.intersects(t)):
			continue
		tags.append(t)
		ed.draw_rect(t, Color(0.02, 0.03, 0.05, 0.9))
		ed.draw_string(font, at + Vector2(4, 12.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
		return


## A teammate at another deck: a dot over the column they are at, with the name.
func draw_side(sd: Control, line: DrawLine, g: Dictionary, high: float) -> void:
	var font := ThemeDB.fallback_font
	var used := {}
	for p in line.hands:
		var h: Array = line.hands[p]
		if not p in line.members or h[1] == null or h[2] == b.layer or h[2] < g.lo or h[2] > g.hi:
			continue
		var col := color_of(line, p)
		var y: float = g.top + (g.hi - h[2]) * high
		var x := clampf(g.left + (h[1].z - g.z0 + 0.5) * g.cw, g.left, sd.size.x - 48.0)
		sd.draw_circle(Vector2(x, y + high * 0.5 - 1.0), 5.5, Color.BLACK)
		sd.draw_circle(Vector2(x, y + high * 0.5 - 1.0), 4.0, col)
		var n := line._name(p)
		var w := font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 8.0
		var tx: float = sd.size.x - 42.0 - w - float(used.get(h[2], 0.0))
		if tx < x + 8.0 and tx + w > x - 8.0:
			tx = x - 12.0 - w
		used[h[2]] = float(used.get(h[2], 0.0)) + w + 4.0
		sd.draw_rect(Rect2(tx, y, w, high - 2.0), Color(0.02, 0.03, 0.05, 0.9))
		sd.draw_string(font, Vector2(tx + 4.0, y + (high - 2.0) * 0.5 + 4.5), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
