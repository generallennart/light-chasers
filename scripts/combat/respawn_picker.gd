extends Control
## Death view: where and when you wake (vision, plan of 23 Dec).
## One plate stands where the gun bar is while you live: big seconds, the
## station, the line as name chips, a bar for the person forming now. R opens
## the places to its left, so the ship you watch stays in view. When nothing
## counts down there is a cross instead of a number, never a frozen number.
## Rules, offers and row words: Respawn. This file only places and draws.

const W := 540.0
const H := 78.0
const KEY_H := 32.0
const BIG_W := 104.0          # the seconds' column
const PICK_W := 344.0
const ROW_H := 42.0
const EDGE_Y := 16.0          # plate + key row end this far above the edge
const PLATE := Color(0.03, 0.04, 0.07, 0.94)
const EDGE := Color("8ccbff")
const STOP := Color("e08a2c")
const INK := Color("f2f4f8")
const DIM := Color(0.68, 0.71, 0.78)
const PALE := Color("fffbe8")
const CHOSEN := Color(0.12, 0.24, 0.34)

var arena: Node
var controller: Node
var open := false
var _waited := 0   # the ship your respawn was headed for
var rows: Array = []          # [offer, [name, words, can pick]]
var state: Dictionary = {}    # plate_state of this frame
var _font: Font


func _ready() -> void:
	_font = ThemeDB.fallback_font
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func dead(me: Dictionary) -> bool:
	return float(me.get("dead", 0.0)) > 0.0 and me.has("rs")


## The plate is on screen (else the death lines at the top say it in words).
static func plate_on(me: Dictionary) -> bool:
	return dead(me) and Clarity.modal_rect.size.x <= 0.0 and not Clarity.map_open


func _process(_delta: float) -> void:
	var me: Dictionary = controller.my()
	if not dead(me):
		open = false
		_waited = 0
	else:
		# The ship you waited for was taken: straight to the list (rule 12).
		var lost = arena.ships.get(_waited)
		if lost != null and lost.team != me.get("team", -1):
			open = true
		_waited = int(me.rs.get("to", 0))
	visible = plate_on(me)
	if not visible:
		return
	var id := multiplayer.get_unique_id()
	state = plate_state(arena, id)
	if open:
		rows = Respawn.offers(arena, id).map(func(o): return [o, Respawn.row(arena, id, o)])
		rows = rows.slice(0, 9)
	var vs := get_viewport_rect().size
	Clarity.add_block(plate_rect(vs).merge(key_rect(vs)))
	if open:
		Clarity.add_block(pick_rect(vs, rows.size()))
	queue_redraw()


## True when the key was for the picker.
func key(event: InputEventKey) -> bool:
	if not event.pressed or event.echo or not dead(controller.my()):
		return false
	if event.keycode == KEY_R:
		open = not open
		return true
	if not open:
		return false
	var k := event.keycode - KEY_1
	if k >= 0 and k < rows.size():
		if rows[k][1][2]:
			controller._call("pick_respawn", [rows[k][0].id])
			open = false
		return true
	return false


# --- Places ------------------------------------------------------------------

static func plate_rect(vs: Vector2) -> Rect2:
	# Centred, but never under the picker's place on a narrow screen.
	return Rect2(maxf((vs.x - W) * 0.5, 16.0 + PICK_W + 8.0), vs.y - EDGE_Y - KEY_H - 4.0 - H, W, H)


static func key_rect(vs: Vector2) -> Rect2:
	var p := plate_rect(vs)
	return Rect2(p.position.x, p.end.y + 4.0, W, KEY_H)


static func pick_rect(vs: Vector2, n: int) -> Rect2:
	var h := 38.0 + maxi(1, n) * ROW_H + 4.0
	return Rect2(plate_rect(vs).position.x - 8.0 - PICK_W, vs.y - EDGE_Y - h, PICK_W, h)


# --- What the plate says -------------------------------------------------------

## {secs (-1 = nothing counts: a cross), about, title, line, frac (-1 = no
## bar), chips [[name, you]], other (the quickest open place, or ""), other_why
## (what you get there), places, lines (line, then shorter ones for long names)}.
static func plate_state(a: Node, peer: int) -> Dictionary:
	var c: Dictionary = a.crew.get(peer, {})
	var r: Dictionary = c.get("rs", {})
	var st := str(r.get("st", ""))
	var to := int(r.get("to", 0))
	var n := int(r.get("n", 0))
	var eta := float(r.get("eta", 0.0))
	var s = a.ships.get(to)
	var out := {"secs": -1, "about": false, "title": "", "line": "", "frac": -1.0, "chips": [], "lines": [], "other": "", "other_why": "", "places": Respawn.places(a, peer).size()}
	if st == "rebuild":
		out.secs = Respawn._secs(eta)
		out.title = "YOUR SHIP IS BEING REBUILT"
		return out
	if s == null:
		out.title = "NO RESPAWN YET"
		out.line = "every ship of your team is in a fight"
	else:
		var at := "%s %s" % [Respawn._name(a, to), Respawn.station_word(s)]
		var place := "" if n < 2 else "you keep your place: %s" % Respawn.nth(n)
		match st:
			"broken", "unpowered":
				var mend := Respawn._mend(a, to) if st == "broken" else -1.0
				var lost := st == "broken" and station_lost(s)
				out.title = "NO RESPAWN  %s %s" % [at, "is lost" if lost else ("is broken" if st == "broken" else "has no energy")]
				if mend >= 0.0:
					out.title = "NO RESPAWN  %s back in %d s" % [at, Respawn._secs(mend)]
				elif not lost and Respawn._friend_aboard(a, s):
					out.line = "your crew can repair it" if st == "broken" else "your crew can bring it a battery"
				else:
					# Nobody can mend it now: say what comes instead.
					out.line = "after the fight you wake at the %s" % Clarity.brain_word(s)
				if place != "":
					out.line = place if out.line == "" or n > 2 else out.line
			"queue":
				out.secs = Respawn._secs(eta)
				out.about = n > 1
				out.title = "RESPAWN  " + at
				var get_ := Respawn.why(a, peer, s)
				out.lines = get_.lines if n == 1 else [Respawn.nth(n) + " in line"]
				if n > 1 and get_.half != "":
					out.lines.push_front("%s in line, %s" % [Respawn.nth(n), get_.half])
				out.line = out.lines[0]
				out.frac = float(Respawn.station_state(a, s).progress)
			_:
				out.secs = Respawn._secs(eta)
				out.title = "RESPAWN  " + at
				if Respawn.station(s).why != "":
					# Out of a fight with no station left: the slow way in.
					out.title = "RESPAWN  %s %s" % [Respawn._name(a, to), Clarity.brain_word(s)]
					out.line = "no medbay works, so this takes longer" if not Respawn.clone_cockpit(s) else "the clone cockpit is out, so this takes longer"
					return out
				out.lines = Respawn.why(a, peer, s).lines
				out.line = out.lines[0]
				out.frac = clampf(1.0 - eta / maxf(Respawn.enter_time(s), 0.1), 0.0, 1.0) if not r.get("slow", false) else -1.0
		if n > 0:
			var line := []
			for p in a.crew:
				var pr: Dictionary = a.crew[p].get("rs", {})
				if int(pr.get("to", 0)) == to and int(pr.get("n", 0)) > 0:
					line.append([int(pr.n), str(Net.players.get(p, "Crew")), p == peer])
			line.sort_custom(func(x, y): return x[0] < y[0])
			out.chips = line.map(func(e): return [e[1], e[2]])
	# Another place is offered only when it takes you now, and only when it is
	# quicker or yours has stopped (vision).
	var best := {}
	for o in Respawn.offers(a, peer):
		if o.id != to and Respawn._open(o.st) and (best.is_empty() or o.eta < best.eta):
			best = o
	if not best.is_empty() and st != "cool" and (out.secs < 0 or float(best.eta) + Respawn.SOONER < eta):
		out.other = "%s %s" % [Respawn._name(a, best.id), "now" if float(best.eta) <= 0.0 else "%d s" % Respawn._secs(best.eta)]
		out.other_why = Respawn.why(a, peer, a.ships[best.id]).half.trim_prefix("at home, ")
	return out


## Every station part of s broke off: no hand can repair it now.
static func station_lost(s: Node) -> bool:
	var any := false
	for i in s.types.size():
		if (s.types[i] in Defs.BRAINS) if Respawn.clone_cockpit(s) else (Defs.family(s.types[i]) in Respawn.STATIONS):
			any = true
			if not (s.ghost[i] and s.part_gone(i)):
				return false
	return any


## The longest wording of the line that leaves the chips their room: you, and
## "+8" for the others.
static func fit_line(st: Dictionary, room: float, font: Font) -> String:
	var keep := 0.0 if st.chips.is_empty() else 58.0 if st.chips.size() == 1 else 96.0
	for t: String in st.lines:
		if font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x <= room - keep:
			return t
	return st.line if st.lines.is_empty() else st.lines[-1]


## The chips that fit w, right to left from the plate's edge: the first in
## line and you always show, "+2" stands for the people left out between.
static func fit_chips(chips: Array, w: float, font: Font) -> Array:
	var size := func(l: Array) -> float:
		var sum := 0.0
		for c in l:
			sum += font.get_string_size(c[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 12.0 + 5.0
		return sum
	var all := []
	for c in chips:
		all.append(["YOU" if c[1] else str(c[0]).left(10).strip_edges().to_upper(), c[1]])
	if size.call(all) <= w:
		return all
	var me := 0
	for i in all.size():
		if all[i][1]:
			me = i
	# Out go the ones behind you, last first, then those between.
	var out := all.slice(0, me + 1)
	var hidden := all.size() - me - 1
	while true:
		var shown := out.duplicate()
		if hidden > 0:
			shown.insert(maxi(0, shown.size() - 1) if out.size() < me + 1 else shown.size(), ["+%d" % hidden, false])
		if size.call(shown) <= w or out.size() <= 1:
			return shown
		out.remove_at(out.size() - 2)
		hidden += 1
	return out


# --- Drawing -------------------------------------------------------------------

func _w(t: String, sz: int) -> float:
	return _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x


func _t(p: Vector2, t: String, sz: int, col: Color) -> void:
	draw_string(_font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)


## The largest size at which t fits w.
func _size_for(t: String, sz: int, w: float) -> int:
	while sz > 11 and _w(t, sz) > w:
		sz -= 1
	return sz


func _cap(p: Vector2, t: String) -> float:
	var w := maxf(22.0, _w(t, 14) + 12.0)
	var r := Rect2(p, Vector2(w, 22))
	draw_rect(r, Color(1, 1, 1, 0.1))
	draw_rect(r, INK, false, 1.5)
	_t(p + Vector2((w - _w(t, 14)) * 0.5, 16), t, 14, INK)
	return p.x + w + 7.0


func _draw() -> void:
	if state.is_empty():
		return
	var vs := get_viewport_rect().size
	_draw_plate(plate_rect(vs))
	_draw_keys(key_rect(vs))
	if open:
		_draw_picker(pick_rect(vs, rows.size()))


func _draw_plate(r: Rect2) -> void:
	var stop: bool = state.secs < 0
	draw_rect(r, PLATE)
	draw_rect(r, STOP if stop else EDGE, false, 2.0)
	var mid := r.position + Vector2(BIG_W * 0.5, 0)
	if stop:
		var c := mid + Vector2(0, r.size.y * 0.5)
		for k in [Vector2(15, 15), Vector2(15, -15)]:
			draw_line(c - k, c + k, INK, 6.0)
	else:
		var big := "%d s" % state.secs
		_t(mid + Vector2(-_w(big, 34) * 0.5, 43 if state.about else 49), big, 34, INK)
		if state.about:
			_t(mid + Vector2(-_w("about", 13) * 0.5, 62), "about", 13, DIM)
	var x := r.position.x + BIG_W + 8.0
	var room := r.end.x - 14.0 - x
	_t(Vector2(x, r.position.y + 29), state.title, _size_for(state.title, 18, room), INK)
	var line := fit_line(state, room, _font)
	var lw := _w(line, 14)
	_t(Vector2(x, r.position.y + 54), line, 14, INK if stop else DIM)
	var cx := r.end.x - 12.0
	var chips := fit_chips(state.chips, room - lw - (14.0 if lw > 0.0 else 0.0), _font)
	var team := Clarity.glow(int(controller.my().get("team", 0))).darkened(0.45)
	for k in range(chips.size() - 1, -1, -1):
		var cw := _w(chips[k][0], 12) + 12.0
		cx -= cw
		var cr := Rect2(cx, r.position.y + 39, cw, 20)
		draw_rect(cr, PALE if chips[k][1] else team)
		draw_rect(cr, Color(1, 1, 1, 0.8 if chips[k][1] else 0.4), false, 1.0)
		_t(cr.position + Vector2(6, 15), chips[k][0], 12, Color.BLACK if chips[k][1] else INK)
		cx -= 5.0
	if state.frac >= 0.0:
		var br := Rect2(r.position.x + 2.0, r.end.y - 8.0, r.size.x - 4.0, 6.0)
		draw_rect(br, Color(0.13, 0.16, 0.23))
		draw_rect(Rect2(br.position, Vector2(br.size.x * state.frac, br.size.y)), EDGE)


func _draw_keys(r: Rect2) -> void:
	# R only when your team has another place at all, taking you or not.
	var pick: bool = open or state.places > 1
	if not pick and controller.watch_count <= 1:
		return
	draw_rect(r, Color(PLATE, 0.8))
	var y := r.position.y + 5.0
	var x := r.position.x + 10.0
	if pick:
		x = _cap(Vector2(x, y), "R")
		var t := "close" if open else pick_words(state, r.end.x - x - (150.0 if controller.watch_count > 1 else 10.0), _font)
		_t(Vector2(x, y + 16), t, 14, INK)
		x += _w(t, 14) + 20.0
	if controller.watch_count > 1:
		x = _cap(Vector2(x, y), "Q")
		x = _cap(Vector2(x - 3.0, y), "E")
		_t(Vector2(x, y + 16), "other ally", 14, INK)


## The other place in brackets. With too little room its seconds go first: the
## reason was missing, not the number (vision, 25 Dec).
static func pick_words(st: Dictionary, room: float, font: Font) -> String:
	if st.other == "":
		return "pick another place"
	var name_: String = st.other.trim_suffix(" now") if st.other.ends_with(" now") else st.other.rsplit(" ", true, 2)[0]
	var tries := [st.other]
	if st.other_why != "":
		tries = ["%s, %s" % [st.other, st.other_why], "%s, %s" % [name_, st.other_why], st.other_why]
	for t in tries:
		var words := "pick another place (%s)" % t
		if font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x <= room:
			return words
	return "pick another place"


func _draw_picker(r: Rect2) -> void:
	draw_rect(r, PLATE)
	draw_rect(r, EDGE, false, 2.0)
	_t(r.position + Vector2(14, 25), "PICK WHERE TO RESPAWN", 16, INK)
	var to := int(controller.my().get("rs", {}).get("to", 0))
	var y := r.position.y + 36.0
	if rows.is_empty():
		_t(Vector2(r.position.x + 14, y + 24), "No ship or base of your team is left.", 14, DIM)
	for i in rows.size():
		var o: Dictionary = rows[i][0]
		var ok: bool = rows[i][1][2]
		var here: bool = o.id == to
		if here:
			draw_rect(Rect2(r.position.x + 3, y, r.size.x - 6, ROW_H - 2), CHOSEN)
			draw_rect(Rect2(r.position.x + 3, y, 5, ROW_H - 2), PALE)
		if ok:
			_cap(Vector2(r.position.x + 16, y + 9), str(i + 1))
		var words := row_words(rows[i][1][1])
		var x := r.position.x + 50.0
		var secs: String = words[1]
		var sw := _w(secs, 18) + 26.0 if secs != "" else 14.0
		var nm: String = rows[i][1][0]
		_t(Vector2(x, y + (17 if words[0] != "" else 26)), nm, _size_for(nm, 15, r.end.x - sw - x), INK if ok else DIM)
		if words[0] != "":
			_t(Vector2(x, y + 33), words[0], _size_for(words[0], 13, r.end.x - sw - x), DIM)
		if secs != "":
			_t(Vector2(r.end.x - 14.0 - _w(secs, 18), y + 27), secs, 18, INK if ok else DIM)
		y += ROW_H


## Respawn's row words, parted: ["in a fight, 2nd in line", "55 s"].
static func row_words(words: String) -> Array:
	var bits: Array = Array(words.split("  ·  "))
	var secs := ""
	var last: String = str(bits.back()).trim_prefix("about ")
	if last.ends_with(" s") and last.trim_suffix(" s").is_valid_int():
		secs = last
		bits.pop_back()
	elif last == "ready now":
		secs = "now"
		bits.pop_back()
	return [", ".join(bits), secs]
