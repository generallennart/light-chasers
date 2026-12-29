class_name JumpPlate
extends Control
## An emergency jump against a tractor (vision, 29 Dec, specs/tractor-jump-plan.md):
## SPACE alone got 0 of 6 out from 340 m, backing away as well 8 of 10. While it charges
## and an enemy's beam can reach you, the order that works and the metres; when something
## stopped it, that and what. One place, over your own ship, at the helm only.

const NEAR := 600.0     # m: from here a frigate is at you before 25 s are over
const CLEAR := 10.0     # m beyond the beam's reach that count as clear
const BIG := 4.0        # s "JUMP STOPPED" stands big
const BIG_HELD := 1.0   # s of it while a beam holds: then its order stands in this place
const LEAST := 1.0      # s one wording stands at least
static var SHIFT_TOO: String:
	get: return " + " + Keybinds.label("cruise").to_upper()
const LOST := "Emergency jump lost: "

var controller: Node
var arena: Node
var drawn := []         # guard: [title, key, sub, rect, small, octagon], [] = none
var frame := -10
var _font: Font
var _said := {}
var _said_at := -100.0
var _stopped_at := -100.0
var _by: Node = null    # whose beam stopped it
var _gap := INF         # smoothed: how fast it closes, m/s
var _gap_was := INF
var _closing := 0.0
var _out := false       # this pilot is on the way out: orders stand, until neither beam nor its rest is left
var _big: Node = null   # the big enemy without a tractor the order is about


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_FULL_RECT)
	_font = ThemeDB.fallback_font


## Its line is said here: the label under the weapon bar leaves the jump out.
func stands() -> bool:
	return Engine.get_process_frames() - frame <= 1


## Its order stands: nothing else tells the pilot what to press (vision).
func orders() -> bool:
	return stands() and str(_said.get("key", "")) != ""


## What holds the ship, "" = nothing: "tractor", "hook" or "docking spike", and by whom.
static func holder(s: Node, arena: Node) -> Array:
	var key := "ship:%d" % s.ship_id
	for id in arena.ships:
		var o = arena.ships[id]
		if o == s or not is_instance_valid(o) or not o.alive or not arena.same_space(o, s):
			continue
		if o.tractor_on == key:
			return ["tractor", o]
		if str(o.hook_on).begins_with(key + ":"):
			return ["hook", o]
	for d in arena.get("docks") if arena.get("docks") != null else []:
		if int(d.get("a", -1)) == s.ship_id or int(d.get("b", -1)) == s.ship_id:
			return ["docking spike", arena.ships.get(int(d.b) if int(d.a) == s.ship_id else int(d.a))]
	return []


static func reach() -> float:
	return Defs.WEAPONS.tractor.range


## The nearest enemy in our sight with a tractor that works, null = none within NEAR.
## An empty seat or a stun counts as working: neither lasts 25 s, nor can you see it.
static func puller(s: Node, arena: Node) -> Node:
	var best: Node = null
	for id in arena.ships:
		var o = arena.ships[id]
		if not is_instance_valid(o) or not o.alive or not ShipSystems.fight_foe(s, o) or not arena.same_space(s, o) or not BotBrain.sees(s, o, arena):
			continue
		if o.global_position.distance_to(s.global_position) > NEAR or best != null and o.global_position.distance_to(s.global_position) >= best.global_position.distance_to(s.global_position):
			continue
		if range(o.types.size()).any(func(i: int) -> bool: return o.types[i] == "tractor" and o.hp[i] > 0.0):
			best = o
	return best


## No tractor about: the nearest enemy in sight that is bigger than we are and whose guns
## reach us, null = none. Told nothing, a pilot stood still for the 25 s and it came to
## 110 m (controls, 29 Dec). Null too for a ship that cannot back away.
static func gunner(s: Node, arena: Node, was: Node = null) -> Node:
	var best: Node = null
	var near := INF
	for id in arena.ships:
		var o = arena.ships[id]
		if not is_instance_valid(o) or not o.alive or o.total_cells <= s.total_cells or not ShipSystems.fight_foe(s, o) or not arena.same_space(s, o) or not BotBrain.sees(s, o, arena):
			continue
		var gap: float = o.global_position.distance_to(s.global_position)
		if gap < near and gap <= guns_to(o) + (30.0 if o == was else 0.0):   # it does not blink at the edge
			near = gap
			best = o
	return best if best != null and not s.thrust_by_dir().is_empty() and not ShipSystems.stunned(s, "helm") else null


## How far its guns that still work reach, 0 = it has none.
static func guns_to(o: Node) -> float:
	var r := 0.0
	for i in o.types.size():
		var m: Dictionary = Defs.MODULES.get(o.types[i], {})
		if o.hp[i] > 0.0 and not o.ghost[i] and Defs.WEAPONS.has(m.get("weapon", "")) and float(Defs.WEAPONS[m.weapon].get("damage", 0.0)) > 0.0:
			r = maxf(r, float(Defs.WEAPONS[m.weapon].range))
	return r


## The key that opens the gap to o: [key, order]. Flying on with it behind you loses the
## ship: shots into the stern hit the jump drive (controls, 29 Dec). Bow to it, and back.
static func way(s: Node, o: Node, locked: Node) -> Array:
	if locked == null:   # wherever the nose is: unlocked it backs off at 6 m/s, locked at 9 (controls)
		return ["RIGHT CLICK", "LOCK ON, THEN HOLD " + KeyWords._caps("S")]
	var ahead: float = (locked.global_position - s.global_position).normalized().dot((o.global_position - s.global_position).normalized())
	if ahead < -0.35:   # locked on another, and backing off from that one meets it
		return ["HOLD " + KeyWords._caps("W"), "GET AWAY"]
	return ["HOLD " + KeyWords._caps("S"), "BACK AWAY"]


## What our own beam holds, in words: "RED Ranger, 7 s", "a rock".
static func caught(s: Node, arena: Node) -> String:
	var kind: String = str(s.tractor_on).get_slice(":", 0)
	if kind != "ship":
		return "A TRAP" if kind == "trap" else "A ROCK"
	var o: Node = arena.ships.get(int(str(s.tractor_on).get_slice(":", 1)))
	if o == null:
		return "A SHIP"
	return Sides.named(o) + (" · %d s left" % ceili(o.hold_left) if o.hold_left > 0.0 else "")


static func whose(o: Node) -> String:
	if o == null or not is_instance_valid(o) or Cloak.on(o):
		return "a"
	var nm: String = o.mark_name()
	return ("" if nm.right(1).is_valid_int() else "the ") + nm + "'s"


static func name_of(o: Node) -> String:
	var nm: String = o.mark_name()
	return ("" if nm.right(1).is_valid_int() else "the ") + nm


## The beam holds: what the pilot does until it lets go. Told only that it holds, 0 of 9
## got away; locked on and backing off from the first second, 4 of 10 (controls, 29 Dec).
## {} = its ship is not to be seen, or a hook or spike holds, and backing off frees nobody.
func _held_order(s: Node, held: Array) -> Dictionary:
	if held[0] != "tractor" or s.hold_left <= 0.0 or not BotBrain.sees(s, held[1], arena) or Cloak.on(held[1]):
		return {}
	var w := ["RIGHT CLICK", "LOCK ON, THEN HOLD " + KeyWords._caps("S")]   # the beam turns the ship: the nose stays on it only when locked
	if controller.pilot_locked():
		w = way(s, held[1], arena.ships.get(s.target_id))
	return {"title": w[1], "key": w[0], "sub": "%s tractor · free in %d s" % [whose(held[1]), ceili(s.hold_left)], "small": false, "red": false}


## Locked and backing off, SHIFT too, as long as it works: 15 m/s instead of 9 (weapons,
## 29 Dec). Never before the lock, and not while a beam holds (vision).
func _faster(s: Node, a: Array) -> Array:
	if a[0] == "RIGHT CLICK" or not s.can_boost() and not s.boosting or ShipSystems.boost_blocked(s, arena) != "":
		return a
	return [a[0] + SHIFT_TOO, a[1]]


## No beam to fear, only its shots at our stern: bow to it and away. Done: small, and why.
func _shots_order(s: Node, o: Node, why: String) -> Dictionary:
	var a := _faster(s, way(s, o, arena.ships.get(s.target_id) if controller.pilot_locked() else null))
	# The key stays in it: "good" and JUMP NOW both let the pilot take his hand off S (controls, 29 Dec).
	if a[0] != "RIGHT CLICK" and (s.boosting or not SHIFT_TOO in a[0]) and s.velocity.dot((s.global_position - o.global_position).normalized()) > 2.0:
		return {"title": "keep holding %s: %s" % [str(a[0]).trim_prefix("HOLD "), why], "key": "", "sub": "", "small": true, "red": false}
	return {"title": a[1], "key": a[0], "sub": "nose to %s · a drive hit stops the jump" % name_of(o), "small": false, "red": false}


## "keep S + SHIFT held · ": the jump takes 25 s, and backing off is what wins them (QA, 29 Dec: SHIFT named here too).
func _still(s: Node) -> String:
	var a := _faster(s, way(s, puller(s, arena), arena.ships.get(s.target_id) if controller.pilot_locked() else null))
	return "keep %s held · " % str(a[0]).trim_prefix("HOLD ") if a[0] != "RIGHT CLICK" else "you are free · "


## Orders to get away only for who wants to, by an emergency jump, or is losing by the last
## warning's own measure: a newcomer in an even duel was told to flee before the first
## shot (critic, vision, 29 Dec).
func _leaves(s: Node, held: Array) -> bool:
	if s.jump_charge > 0.0 and s.jump_kind == 2 or str(s.jump_note).begins_with(LOST) or not NearEnd.shown(s).is_empty():
		_out = true
	elif held.is_empty() and s.beam_rest <= 0.0:
		_out = false
	return _out


## What is to be said now: {title, key, sub, small, red}, {} = nothing.
func _state(s: Node, delta: float) -> Dictionary:
	var now := Defs.game_time()
	var held := holder(s, arena)
	var leaves := _leaves(s, held)
	if s.jump_charge > 0.0:
		_stopped_at = -100.0
		var o := puller(s, arena) if s.jump_kind == 2 and arena.get("galaxy") != null else null
		if o == null:
			_gap_was = INF
			_big = gunner(s, arena, _big) if s.jump_kind == 2 and arena.get("galaxy") != null else null
			return {} if _big == null else _shots_order(s, _big, "a drive hit stops the jump")
		_big = null
		var gap: float = o.global_position.distance_to(s.global_position)
		if o != _by or _gap_was == INF:
			_closing = 0.0
		elif delta > 0.0:
			_closing = lerpf(_closing, (_gap_was - gap) / delta, minf(1.0, delta * 3.0))
		_by = o
		_gap_was = gap
		var over := gap - reach()
		var left: float = (1.0 - s.jump_charge) * float(s.get_meta("jump_need", ShipSystems.emergency_secs(s, arena)))
		if s.beam_rest > 0.0 and s.beam_rest >= left:
			# No beam takes it before the jump: what is left are the shots at its stern.
			return _shots_order(s, o, "no tractor takes you now")
		var mine: float = s.velocity.dot((s.global_position - o.global_position).normalized())
		var w := _faster(s, way(s, o, arena.ships.get(s.target_id) if controller.pilot_locked() else null))
		if over >= CLEAR and mine > 2.0 and _closing < 1.0 and (s.boosting or not SHIFT_TOO in w[0]):
			return {"title": "good: %d m clear of its tractor" % roundi(over), "key": "", "sub": "", "small": true, "red": false}
		var sub := "in %d m %s tractor stops your jump" % [roundi(over), whose(o)] if over >= 1.0 else "%d m too near %s tractor" % [ceili(1.0 - over), whose(o)]
		return {"title": w[1], "key": w[0], "sub": sub, "small": false, "red": false}
	_gap_was = INF
	if held.is_empty() and s.beam_rest > 0.0 and arena.get("galaxy") != null:
		_stopped_at = -100.0
		if puller(s, arena) == null:
			return {}
		# Free after a whole hold: the one moment to leave, as long as the jump still fits.
		if leaves and s.beam_rest >= ShipSystems.emergency_secs(s, arena) and FirstBreak.can_leave(s, arena):
			return {"title": "JUMP NOW", "key": "HOLD " + Keybinds.label("jump").to_upper(), "sub": "%sno tractor takes you for %d s" % [_still(s), ceili(s.beam_rest)], "small": false, "red": false}
		return {"title": "no tractor takes you for %d s" % ceili(s.beam_rest), "key": "", "sub": "", "small": true, "red": false}
	var note: String = s.jump_note
	if not note.begins_with(LOST):
		_stopped_at = -100.0
		if held.is_empty() or s.hold_left <= 0.0:
			return {}
		var do := _held_order(s, held) if leaves else {}
		if not do.is_empty():
			return do
		return {"title": "HELD by %s %s · free in %d s" % [whose(held[1]), held[0], ceili(s.hold_left)], "key": "", "sub": "", "small": true, "red": false}
	if _stopped_at < 0.0:
		_stopped_at = now
	var big := now - _stopped_at < BIG
	if held.is_empty() and not big:
		return {}
	var why := "your jump drive was hit"
	if not held.is_empty() and now - _stopped_at >= BIG_HELD:
		var do := _held_order(s, held)
		if not do.is_empty():
			return do
	if not held.is_empty():
		why = "%s %s holds you" % [whose(held[1]), held[0]]
		if s.hold_left > 0.0:   # it ends by itself: time to turn the nose and the shield to it
			why = "%s %s · free in %d s" % [whose(held[1]), held[0], ceili(s.hold_left)]
			if big and not controller.pilot_locked() and not _held_order(s, held).is_empty():
				why = "a tractor · free in %d s · {RIGHT CLICK} lock on" % ceili(s.hold_left)   # short: it keeps its place beside my ship
	elif "tractor" in note or "hook" in note or "spike" in note:
		return {}   # it has let go: the key row offers the jump again
	elif FirstBreak.can_leave(s, arena):
		return {"title": "JUMP STOPPED", "key": "", "sub": "your drive was hit · {HOLD %s} again" % Keybinds.label("jump").to_upper(), "small": false, "red": true}
	return {"title": "JUMP STOPPED" if big else "JUMP STOPPED · " + why, "key": "", "sub": why if big else "", "small": not big, "red": true}


func _process(delta: float) -> void:
	var was := not drawn.is_empty()
	var me: Dictionary = controller.my()
	var s = arena.ships.get(me.get("ship", 0)) if not me.is_empty() else null
	var say := {}
	if s != null and s.alive and me.get("seat", "") == "helm" and int(me.get("walk", 0)) == 0 and float(me.get("dead", 0.0)) <= 0.0:
		say = _state(s, delta)
	var now := Defs.game_time()
	# The words change at most once a second, the metres in them always.
	if not say.is_empty() and not _said.is_empty() and now - _said_at < LEAST and bool(say.red) == bool(_said.red) and say.title.get_slice(":", 0) != _said.title.get_slice(":", 0) and s.jump_charge > 0.0:
		say = _said
	elif say.get("title", "").get_slice(":", 0) != _said.get("title", "").get_slice(":", 0):
		_said_at = now
	_said = say
	if not say.is_empty():
		frame = Engine.get_process_frames()
	if was or not say.is_empty():
		queue_redraw()


func _w(t: String, fs: int) -> float:
	return _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


func _put(at: Vector2, t: String, fs: int) -> void:
	draw_string_outline(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color.BLACK)
	draw_string(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


func _cap(at: Vector2, t: String, fs: int) -> float:
	var kw := _w(t, fs) + 14.0
	var r := Rect2(at.x, at.y - fs - 1.0, kw, fs + 9.0)
	draw_rect(r, Color(0.05, 0.07, 0.12, 0.95))
	draw_rect(r, Clarity.ACT, false, 1.5)
	Clarity.key_string(self, _font, at + Vector2(7.0, 1.0), t, fs, Clarity.ACT)
	return kw + 9.0


func _draw() -> void:
	drawn = []
	if _said.is_empty():
		return
	var small: bool = _said.small
	var red: bool = _said.red
	var fs := 16 if small else 24
	var key: String = _said.key
	var sub: String = _said.sub
	var cap := ""   # a key inside the second line
	if "{" in sub:
		cap = sub.get_slice("{", 1).get_slice("}", 0)
	var calm := small and not red   # said, no order: no sign, no colour
	var left := 12.0 if calm else 36.0 if small else 52.0
	var top_w := _w(_said.title, fs) + (0.0 if key == "" else _w(key, 18) + 23.0)
	var sub_w := _w(sub.replace("{", "").replace("}", ""), 16) + (32.0 if cap != "" else 0.0)
	var box := Vector2(left + maxf(top_w, sub_w) + 14.0, 28.0 if small else 66.0)
	var r := Rect2(_place(box), box)
	Clarity.add_block(r)
	draw_rect(r, Color(0.0, 0.0, 0.0, 0.72) if calm else Color(0.17, 0.02, 0.02, 0.93) if red else Color(0.33, 0.19, 0.02, 0.93))
	if not calm:
		draw_rect(r, Color.WHITE if red else DangerSign.AMBER, false, 1.5 if small else 2.5)
		var m := r.position + Vector2(left * 0.5, box.y * 0.5)
		if red:
			DangerSign.octagon(self, _font, m, 9.0 if small else 15.0)
		else:
			DangerSign.triangle(self, m, 15.0)
	var at := r.position + Vector2(left, 20.0 if small else 30.0)
	if key != "":
		at.x += _cap(at - Vector2(0, 2), key, 18)
	_put(at, _said.title, fs)
	at = r.position + Vector2(left, 55.0)
	if cap != "":
		_put(at, sub.get_slice("{", 0), 16)
		at.x += _w(sub.get_slice("{", 0), 16)
		at.x += _cap(at, cap, 15)
		sub = sub.get_slice("}", 1).strip_edges()
	if sub != "":
		_put(at, sub, 16)
	drawn = [_said.title, key, _said.sub, r, small, red]


## Where the enemies near me are on the screen: the plate never lies on one.
func _foes() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var cam := get_viewport().get_camera_3d()
	var me: Node = arena.ships.get(controller.my().get("ship", 0))
	if cam == null or me == null:
		return out
	for o: Node in arena.ships.values():
		if o.team == me.team or not o.alive or not o.visible or cam.is_position_behind(o.global_position):
			continue
		var m := cam.global_position.distance_to(o.global_position)
		if m < 3000.0:
			var r: float = maxf(30.0, cam.unproject_position(o.global_position + cam.global_basis.x * o.radius).distance_to(cam.unproject_position(o.global_position)) + 12.0)
			out.append(Rect2(cam.unproject_position(o.global_position) - Vector2(r, r * 0.6), Vector2(2.0 * r, 1.2 * r)))
	return out


## Right beside my own ship: over it the plate lay on the enemy's corners, and locked on
## it sprang about (29 Dec). A ship too wide for that: over it, clear of every mark.
func _place(box: Vector2) -> Vector2:
	var vs := get_viewport_rect().size
	var own: Rect2 = Clarity.own_ship_now()
	if own.size.x > 0.0 and own.end.x + 8.0 + box.x <= vs.x - 8.0:   # a wide ship leaves it less room
		return Vector2(minf(own.end.x + 20.0, vs.x - 8.0 - box.x), clampf(own.get_center().y - box.y * 0.5, 60.0, vs.y - 82.0 - box.y))
	var x := (vs.x - box.x) * 0.5
	var from := own.position.y - 12.0 - box.y if own.size.x > 0.0 else vs.y * 0.5
	var fr := Engine.get_process_frames()
	var keep: Array[Rect2] = [controller._incoming_rect]
	if fr - Clarity.target_frame <= 2:
		keep.append(Clarity.target_label_rect.grow(3.0))
	if Clarity.bracket_now().size.x > 6.0:
		keep.append(Clarity.bracket_now().grow(3.0))
	keep.append_array(Clarity.card_windows)
	keep.append_array(_foes())
	if controller._volley_bar != null and controller._volley_bar.visible and controller._volley_bar.shows:
		keep.append(controller._volley_bar.get_global_rect().grow_individual(0.0, 26.0, 0.0, 0.0))
	if Clarity.travel_row_on():
		keep.append(Clarity.travel_row_rect)
	var tries := []
	for st in 16:
		tries.append(from - 12.0 * st)
	for st in 20:
		tries.append((own.end.y if own.size.x > 0.0 else from) + 12.0 * (st + 1))
	for y: float in tries:
		var c := Rect2(Vector2(x, y), box)
		if y > 60.0 and c.end.y < vs.y - 82.0 and not (own.size.x > 0.0 and own.intersects(c)) and not keep.any(func(k: Rect2) -> bool: return k.size.x > 0.0 and k.intersects(c)):
			return c.position
	return Vector2(x, maxf(60.0, from))
