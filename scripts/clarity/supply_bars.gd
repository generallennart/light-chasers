extends Control
## Ship-wide SUPPLY bars (G 2026-12-09): every system that runs on carried
## energy or ammo shows one block per shot it has left. "If a laser can shoot
## 3x before needing new energy it has a bar with 2 lines and one block
## depletes each shot." Everyone aboard sees them, also while manning a
## station; nobody on another ship does.
##
## Rows: COCKPIT (its battery feeds the pilot guns), each gun seat, SHIELDS,
## THRUSTERS. A row that runs low says so and points at the reactor, where
## the batteries are (G: "unclear how to get power from the core or when
## you need it"). Energy rows have a lightning mark, ammo rows a shell mark,
## so the kind never depends on colour.
##
## Data: ShipSystems.shots_left(ship, i) -> Vector2i(left, max) and
## ShipSystems.supply_kind(ship, i) -> "energy" / "ammo" / "" (weapons
## thread). Before that API exists, the old shared gun and shield banks show
## as two 10-block rows.

var controller: Node
var arena: Node
var _font: Font
var _rows: Array = []
var _full: Array = []
var _t := 0.0

const W := 300.0
const ROW_H := 20.0
const ENERGY := Color("8ccbff")
const AMMO := Color("e8d9a8")
const LOW := Clarity.ACT

static var _api := -1
static var _systems: Script


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func has_api() -> bool:
	if _api < 0:
		_systems = load("res://scripts/combat/systems.gd")
		_api = 0
		for m in _systems.get_script_method_list():
			if m.name == "shots_left":
				_api = 1
	return _api == 1


## [label, kind, [[left, max], ...]] per row, for the ship you are aboard.
static func rows_for(ship: Node) -> Array:
	var out := []
	if not has_api():
		out.append(["GUN POWER", "energy", [[ceili(ship.fuel / 10.0), 10]]])
		if ship.has_family("shield"):
			out.append(["SHIELD POWER", "energy", [[ceili(ship.shield_power / 10.0), 10]]])
		return out
	var groups := {}
	var order := []
	for i in ship.types.size():
		if ship.ghost[i]:
			continue
		var kind: String = _systems.call("supply_kind", ship, i)
		if kind == "":
			continue
		var t: String = ship.types[i]
		var label := Defs.family(t).to_upper()
		if t in Defs.BRAINS:
			label = Clarity.brain_word(ship)
		elif Defs.MODULES[t].has("weapon"):
			if ship.seat_of[i] == "helm":
				continue   # pilot guns fire from the cockpit's battery
			# One row per seat AND weapon kind: "GUN 2 CANNON", "GUN 2 LASER".
			label = str(DesignLib.SEAT_NAMES.get(ship.seat_of[i], "GUNS")).replace("GUNNER", "GUN") + " " + Defs.family(t).to_upper()
		elif Defs.family(t) == "thruster":
			label = "THRUSTERS"
		elif Defs.family(t) == "shield":
			label = "SHIELDS"
		elif Defs.family(t) == "booster":
			label = "BOOSTERS"
		var key := label + "/" + kind
		if not groups.has(key):
			groups[key] = [label, kind, []]
			order.append(key)
		var v: Vector2i = _systems.call("shots_left", ship, i)
		if ship.hp[i] <= 0.0:
			v.x = -1   # destroyed: drawn crossed out
		groups[key][2].append([v.x, v.y])
	for k in order:
		out.append(groups[k])
	return out


static var _force_low := "--shot-low" in OS.get_cmdline_user_args()


static func _is_full(parts: Array) -> bool:
	for p in parts:
		if p[0] >= 0 and p[0] < p[1]:
			return false
	return true


static func row_low(parts: Array) -> int:
	## 2 = empty somewhere, 1 = a fifth or less (at least one block) left, 0 = fine.
	var worst := 0
	for p in parts:
		if p[0] < 0 or p[1] <= 0:
			continue
		if p[0] == 0:
			worst = 2
		elif p[0] <= maxi(1, p[1] / 5) and p[1] > 1:
			worst = maxi(worst, 1)
	if _force_low and worst == 0:
		worst = 1   # dev screenshots of the low state
	return worst


## Where batteries come from on this ship: "CORE" on shuttles (core_s),
## "REACTOR" otherwise.
## Dry thrusters are as loud as a broken station: a big notice, once (vision,
## 25 Dec); the same words not again within CRIT_AGAIN s.
const CRIT_AGAIN := 60.0
var _crit_was := ""
var _crit_told := ""
var _crit_up := false
var _crit_line := ""   # as it stands at the top now

## Flight School hush: before its first step, and in steps whose quiet list
## has "supply_alert" (notice and panel line both).
func hushed() -> bool:
	var tut = arena.get("tutorial")
	if tut == null:
		return false
	var st: Dictionary = tut.step()
	return st.is_empty() or "supply_alert" in st.get("quiet", [])
var _crit_t := 0.0

func _critical_alert(ship: Node, delta: float) -> void:
	var what := empty_line(ship, _rows)
	var key := RegEx.create_from_string("[0-9]+").sub(what, "", true)   # one more dry thruster is no news
	_crit_t -= delta
	# The line stands for seconds: its counts run on, like the row's at the ship
	# (vision, 25 Dec: "4 ready" over "a battery is being made").
	var fresh := what + ". " + where_from(ship) if what != "" else ""
	if _crit_line != "" and fresh != _crit_line:
		if controller.plates.turn(_crit_line, fresh):
			if fresh != "":
				controller._stand_notice()
			else:
				controller._notice.text = ""
				controller._notice.modulate.a = 0.0
		_crit_line = fresh
	# Flight School can hush it while a step teaches something else; before
	# its first step it is hushed too, and a notice already up is taken down.
	if hushed():
		_crit_was = ""   # told once the lesson is through with it
		if _crit_up and controller._notice and controller._notice.text.contains("Fetch a battery"):
			controller._notice.modulate.a = 0.0
		_crit_up = false
		return
	# Only when it matters now: you are seated on this ship and it is flown
	# by you or in a fight. On foot the panel line says it (tutorial start).
	var seat: String = controller.my().get("seat", "")
	var mine: bool = controller.my().get("ship", 0) == ship.ship_id
	var flying: bool = seat == "helm" and mine
	if key != "" and (flying or (Clarity.fighting and seat != "" and mine)) and key != _crit_was:
		if key != _crit_told or _crit_t <= 0.0:
			_crit_up = true
			_crit_line = fresh
			controller._show_notice(fresh)
			_crit_told = key
			_crit_t = CRIT_AGAIN
		_crit_was = key
	elif key == "":
		_crit_was = ""


## The order, or why there is none: nobody is sent for what is not there.
static func where_from(ship: Node) -> String:
	var ready = ship.get("reactor_store")
	if ready != null and float(ready) < 1.0:
		return "No battery ready yet: %s" % making(ship)
	return "Fetch a battery at the %s%s" % [source_name(ship), ("  (%d ready)" % int(ready)) if ready != null else ""]


## Thrusters without a battery, "" when all have some. Each has its own; only
## when all that push it ahead are dry the ship is left with Defs.DRIFT_ACCEL. That the guns are
## empty stands over the guns (VolleyBar.dry_head), nowhere else.
static func empty_line(ship: Node, rows: Array) -> String:
	var out := 0
	var all := 0
	for r in rows:
		if String(r[0]).to_upper() == "THRUSTERS":
			for p in r[2]:
				if p[0] >= 0 and p[1] > 0:   # a destroyed one is another line's matter
					all += 1
					out += 1 if p[0] == 0 else 0
	if ship.forward_dry():   # what the row at the ship asks too
		return "THRUSTERS EMPTY: the ship hardly moves"
	return "%d of %d THRUSTERS EMPTY: the ship is slower" % [out, all] if out > 0 else ""


## Why none is ready: nothing broken makes one (on foot, 29 Dec: "is making one" stood over BROKEN).
static func making(ship: Node) -> String:
	for i in ship.types.size():
		if Defs.MODULES.get(ship.types[i], {}).has("power_out") and ship.hp[i] > 0.0:
			return "the %s is making one" % source_name(ship)
	return "the %s is BROKEN, repair it first" % source_name(ship)


static func source_name(ship: Node) -> String:
	for t in ship.types:
		if Defs.family(t) == "reactor" and t.begins_with("core"):
			return ShipInterior.source_word(t)
	return "REACTOR"


func _ship() -> Node:
	var me: Dictionary = controller.my()
	return arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))


func _process(delta: float) -> void:
	_t += delta
	var ship := _ship()
	visible = ship != null and ship.alive and controller.own_panel != null and controller.own_panel.visible and not Clarity.map_open
	if not visible:
		return
	_rows = rows_for(ship)
	_critical_alert(ship, delta)
	if Clarity.supply_in_bar:
		visible = false   # the ship bar draws the blocks; the alert above still runs
		return
	# G 2026-12-09: energy bars always visible (no folding), kept small.
	_full = []
	var low := false
	for r in _rows:
		low = low or row_low(r[2]) > 0
	# G 2026-12-09: energy bars always visible, but not obstructive.
	# The sun-heat word takes the title line (no extra row): a taller panel
	# re-laid out and jumped across the screen (art's flash check, vision).
	var h := ROW_H * (_rows.size() + (1 if not _full.is_empty() else 0)) + 22.0 + (36.0 if low else 0.0)
	size = Vector2(W, h)
	var p: Control = controller.own_panel
	if controller.my().get("walk", 0) != 0:
		# Walking: the room view owns the middle; bottom-right corner.
		var vs := get_viewport_rect().size
		position = Vector2(vs.x - W - 16.0, vs.y - h - 16.0)
	else:
		if Clarity.supply_at.x >= 0.0:
			# Small screen: the controller moved it right of the globe.
			position = Clarity.supply_at
			queue_redraw()
			return
		# Above the seat line (seat line: "Ship  PILOT  {man} stand up") over the panel.
		var top: float = p.position.y - 34.0
		var hud: Control = controller._hud
		if hud and hud.visible and hud.text != "":
			top = minf(top, hud.position.y - 6.0)
		position = Vector2(p.position.x, top - h)
	queue_redraw()


func _draw() -> void:
	var ship := _ship()
	if ship == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.06, 0.78))
	var hs: int = Clarity.sun_heat_state(ship)
	var shield_last := false
	if hs > 0:
		for r in _rows:
			if r[0] == "SHIELDS" and row_low(r[2]) == 2:
				shield_last = true
	if hs > 0:
		# Star heat on a shield (vision 12-18): said on the title line, so
		# the panel never changes size. With the store empty the arc lives
		# on its last charge: one honest line, SHIELDS leaves EMPTY (r2).
		var hc := Color("f0c080") if hs == 1 and not shield_last else Color(Color("ff8a3d"), 0.8 + 0.2 * sin(_t * 6.0))
		# Name the arc's own strength (the gauge below is the battery store:
		# "failing" over a full gauge read as a contradiction, vision r3).
		var pct: int = roundi(Clarity.sun_heat_arc_frac(ship) * 100.0)
		var hw := ("SUN HEAT: arc at %d %%, last charge" % pct) if shield_last else (("SUN HEAT: arc at %d %%, holding" % pct) if hs == 1 else ("SUN HEAT: arc at %d %%, failing" % pct))
		_text(Vector2(8, 15), hw, 13, hc)
	else:
		_text(Vector2(8, 15), "SUPPLY  (one block = one shot)", 12, Color(1, 1, 1, 0.7))
	var y := 22.0
	var any_low := 0
	var low_names := []
	for r in _rows:
		var lv := row_low(r[2])
		any_low = maxi(any_low, lv)
		if lv > 0:
			low_names.append(r[0])
		_row(Rect2(8, y, W - 16, ROW_H - 4), r, lv)
		y += ROW_H
		if r[0] == "SHIELDS" and shield_last:
			low_names.erase(r[0])   # said on the title line instead
	if not _full.is_empty():
		var names := []
		for n in _full:
			var low_n := String(n).to_lower()
			names.append(low_n.left(1).to_upper() + low_n.substr(1))
		_text(Vector2(24, y + 12), "FULL: " + ", ".join(names), 12, Color(1, 1, 1, 0.55))
		y += ROW_H
	if any_low > 0:
		# Where to get more: the reactor (and how many batteries wait there).
		var ready = ship.get("reactor_store")
		# Two short lines that always fit the panel: what is low, then where.
		var shown := []
		for n in low_names:
			var ln := String(n).to_lower()
			shown.append(ln.left(1).to_upper() + ln.substr(1))
		var what := ", ".join(shown.slice(0, 2)) + ("  +%d more" % (shown.size() - 2) if shown.size() > 2 else "")
		var where := "Fetch a battery at the %s" % source_name(ship)
		if ready != null:
			where += "  (%d ready)" % int(ready)
		var pulse := (0.8 + 0.2 * sin(_t * 6.0)) if not hushed() else 0.35
		if shown.is_empty():
			# Only the shield on its last charge (said on its own line): where.
			_text(Vector2(8, y + 13), where, 13, Color(LOW, pulse))
		else:
			_text(Vector2(8, y + 13), ("EMPTY: " if any_low == 2 else "LOW: ") + what, 14, Color(LOW, pulse))
			_text(Vector2(8, y + 31), where, 13, Color(LOW, pulse))
		# The crew overlay (crew thread) marks the battery rack in the room
		# itself; this older screen bracket only stays as a fallback.
		if not ResourceLoader.exists("res://scripts/interior/crew_overlay.gd"):
			_reactor_marker(ship)


## Something is low and you are walking aboard: brackets on the reactor in
## the room view, with "BATTERIES HERE", or an edge arrow if it is off screen.
func _reactor_marker(ship: Node) -> void:
	if controller.my().get("walk", 0) != ship.ship_id:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for i in ship.types.size():
		if Defs.family(ship.types[i]) != "reactor" or ship.hp[i] <= 0.0:
			continue
		var wp: Vector3 = ship.global_transform * ship.cell_pos(i)
		var vs := get_viewport_rect().size
		var pulse := 0.6 + 0.4 * sin(_t * 6.0)
		if cam.is_position_behind(wp):
			continue
		var sp := cam.unproject_position(wp) - position
		# Bracket the whole machine: one cell's width on screen sets the size.
		var r := 34.0
		var side = cam.global_basis.x * float(ship.CELL)
		var sp2 := cam.unproject_position(wp + side) - position
		var sz: Vector3i = ship.sizes[i]
		r = clampf(sp.distance_to(sp2) * 0.6 * maxf(sz.x, sz.z), 26.0, 140.0)
		var col := Color(LOW, pulse)
		var on := Rect2(-position, vs).grow(-30.0).has_point(sp)
		if not on:
			var c := vs / 2.0 - position
			var d := (sp - c).normalized()
			sp = c + d * minf(vs.x, vs.y) * 0.42
			draw_colored_polygon(PackedVector2Array([sp + d * 18.0, sp + d.orthogonal() * 10.0, sp - d.orthogonal() * 10.0]), col)
		else:
			for cx in [-1, 1]:
				for cy in [-1, 1]:
					var k := sp + Vector2(cx * r, cy * r)
					draw_line(k, k - Vector2(cx * 12.0, 0), Color.BLACK, 6.0)
					draw_line(k, k - Vector2(0, cy * 12.0), Color.BLACK, 6.0)
					draw_line(k, k - Vector2(cx * 12.0, 0), col, 3.0)
					draw_line(k, k - Vector2(0, cy * 12.0), col, 3.0)
		var lbl := "BATTERIES HERE (%s)" % source_name(ship)
		var lw := _font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		_text(sp + Vector2(-lw / 2.0, r + 22.0), lbl, 16, col, true)
		return


func _row(r: Rect2, row: Array, lv: int) -> void:
	var kind: String = row[1]
	var col := ENERGY if kind == "energy" else AMMO
	# Kind mark: a lightning zigzag (energy) or a shell (ammo).
	var m := r.position + Vector2(6, r.size.y / 2.0)
	if kind == "energy":
		draw_polyline(PackedVector2Array([m + Vector2(2, -7), m + Vector2(-3, 0), m + Vector2(3, 0), m + Vector2(-2, 7)]), col, 2.0)
	else:
		draw_rect(Rect2(m + Vector2(-3, -3), Vector2(6, 9)), col)
		draw_colored_polygon(PackedVector2Array([m + Vector2(-3, -3), m + Vector2(3, -3), m + Vector2(0, -8)]), col)
	_text(r.position + Vector2(16, 12), row[0], 12, LOW if lv > 0 else Color(1, 1, 1, 0.85))
	# Blocks: each part's shots side by side, a gap between parts.
	var parts: Array = row[2]
	var total := 0
	for p in parts:
		total += maxi(p[1], 1)
	var x0 := r.position.x + maxf(96.0, 24.0 + _font.get_string_size(row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)
	var avail := r.end.x - x0 - 4.0 * (parts.size() - 1)
	var bw := clampf(avail / maxf(total, 1.0) - 2.0, 3.0, 16.0)
	var x := x0
	if avail / maxf(total, 1.0) - 2.0 < 4.0:
		# Too many blocks to draw one per shot (big ships): one small gauge
		# per part, filled by how many shots it has left.
		var gw := clampf((r.end.x - x0) / parts.size() - 2.0, 2.0, 16.0)
		for p in parts:
			var b := Rect2(x, r.position.y + 2, gw, r.size.y - 4)
			draw_rect(b, Color(0.12, 0.14, 0.2))
			if p[0] < 0:
				draw_line(b.position, b.end, Color(1, 1, 1, 0.8), 1.0)
			else:
				var f := clampf(float(p[0]) / maxf(p[1], 1), 0.0, 1.0)
				draw_rect(Rect2(b.position.x, b.end.y - b.size.y * f, b.size.x, b.size.y * f), col)
			x += gw + 2.0
		parts = []
	for p in parts:
		var left: int = p[0]
		var mx: int = maxi(p[1], 1)
		for k in mx:
			var b := Rect2(x, r.position.y + 2, bw, r.size.y - 4)
			if left < 0:
				draw_rect(b, Color(0.1, 0.1, 0.1))
				draw_line(b.position, b.end, Color(1, 1, 1, 0.8), 1.0)
			elif k < left:
				draw_rect(b, col)
			else:
				draw_rect(b, Color(0.12, 0.14, 0.2))
				draw_rect(b, Color(col, 0.35), false, 1.0)
			x += bw + 2.0
		x += 4.0
	if lv > 0:
		var pulse := 0.5 + 0.5 * sin(_t * 6.0)
		draw_rect(Rect2(x0 - 3, r.position.y, x - x0 + 2, r.size.y), Color(1, 1, 1, 0.4 + 0.6 * pulse), false, 1.5)


func _text(pos: Vector2, s: String, sz: int, col: Color, free := false) -> void:
	var w := W - pos.x - 4.0 if not free and pos.x >= 0.0 and pos.x < W - 40.0 and pos.y < size.y else -1.0
	draw_string_outline(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, w, sz, 4, Color(0, 0, 0, 0.9))
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, w, sz, col)
