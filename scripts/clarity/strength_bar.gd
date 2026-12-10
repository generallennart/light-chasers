class_name StrengthBar
extends Control
## WHO IS WINNING (G, duel clip 03: "unclear as to who was winning").
## A tug-of-war bar at the top centre during fights: your side's remaining
## fighting strength against the enemy's, live. Systems (guns, reactor,
## helm, shields, thrusters) weigh three times hull and armour, so knocking
## out what fights counts most. Big ships count for more than small ones.
## Every ship seen in this fight stays counted after it dies (as 0), so a
## kill moves the bar instead of vanishing from it.
## Colour-blind safe: your side is solid with rounded ends, the enemy side is
## hatched with square ends, and the verdict is written out in words.

const H := 14.0
const W_MAX := 440.0
var W := 440.0
const TREND_S := 6.0        # "winning" compares now with this long ago
const FRIEND := Color("4fc3f7")
const SYSTEM_W := 3.0

var arena: Node
var controller: Node
var _seen: Dictionary = {}   # ship id -> true, ships in this fight
var _hist: Array = []        # [time, share]
var _share := 0.5
var _mine_frac := 1.0
var _them_frac := 1.0
var _enemy_team := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func _weight(t: String) -> float:
	return 1.0 if Defs.family(t) in ["hull", "armor"] else SYSTEM_W


## [current, max] weighted strength of one ship (0 current when dead).
static func ship_strength(s: Node) -> Vector2:
	var cur := 0.0
	var mx := 0.0
	for i in s.hp.size():
		if s.ghost[i]:
			continue
		var w := _weight(s.types[i])
		mx += w * s.max_hp[i]
		if s.alive:
			cur += w * clampf(s.hp[i], 0.0, s.max_hp[i])
	return Vector2(cur, mx)


func _process(_delta: float) -> void:
	var me: Dictionary = controller.my()
	var mine = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	var on: bool = Clarity.knob_strength_bar and Clarity.fighting and mine != null
	if not on:
		_seen.clear()
		_hist.clear()
		visible = false
		Clarity.strength_h = 0.0
		return
	var now := Time.get_ticks_msec() / 1000.0
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and not s.design.get("base", false) and Clarity.in_sight(mine, s):
			_seen[id] = true
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	_enemy_team = -1
	for id in _seen.keys():
		var s = arena.ships.get(id)
		var st: Vector2 = ship_strength(s) if s != null and is_instance_valid(s) else Vector2.ZERO
		if s != null and is_instance_valid(s) and s.team == mine.team:
			a += st
		elif s != null and is_instance_valid(s):
			b += st
			_enemy_team = s.team
	visible = b.y > 0.0
	Clarity.strength_h = (H + 34.0) * Clarity.panel_scale() if visible else 0.0
	if not visible:
		return
	_mine_frac = a.x / a.y if a.y > 0.0 else 0.0
	_them_frac = b.x / b.y
	_share = a.x / (a.x + b.x) if a.x + b.x > 0.0 else 0.5
	_hist.append([now, _share])
	while _hist.size() > 2 and now - _hist[1][0] > TREND_S:
		_hist.pop_front()
	var sc := Clarity.panel_scale()
	var vs := get_viewport_rect().size
	# Between the globe (top left) and the target window (top right).
	var lo := 270.0
	var hi := vs.x - 20.0
	var sv = controller.get("_split")
	if sv != null and controller._split_on() and sv._rects.size() > 1 and sv._rects[1].size.x > 0.0:
		hi = minf(hi, sv._rects[1].position.x - 14.0)
	var tp = controller.get("_tgt_panel")
	if tp != null and tp.visible:
		hi = minf(hi, tp.global_position.x - 14.0)
	W = clampf((hi - lo) / sc, 240.0, W_MAX)
	var cx := clampf(vs.x / 2.0, lo + W * sc / 2.0, maxf(lo + W * sc / 2.0, hi - W * sc / 2.0))
	scale = Vector2.ONE * sc
	size = Vector2(W, H + 34.0)
	var top := 8.0 + Clarity.top_reserved
	if sv != null and controller._split_on() and not Clarity.simple() and sv._rects.size() > 1 and sv._rects[1].size.x > 0.0:
		# FTL gunner layout: the top band is full (headers, globe, supply);
		# the bottom of the target card is free, and it is about the enemy.
		var tr: Rect2 = sv._rects[1]
		W = clampf((tr.size.x - 40.0) / sc, 240.0, W_MAX)
		cx = tr.get_center().x
		top = tr.end.y - (H + 34.0) * sc - 14.0
	position = Vector2(cx - W * sc / 2.0, top)
	queue_redraw()


## "WINNING" / "LOSING" / "EVEN": where the bar stands and where it is going.
func verdict() -> String:
	var trend: float = _share - (_hist[0][1] if not _hist.is_empty() else _share)
	if _them_frac <= 0.0:
		return "ENEMY DESTROYED"
	if _mine_frac <= 0.0:
		return "YOUR SIDE IS DOWN"
	if _share > 0.6 or (_share > 0.52 and trend > 0.02):
		return "WINNING"
	if _share < 0.4 or (_share < 0.48 and trend < -0.02):
		return "LOSING"
	if trend > 0.03:
		return "EVEN, GAINING"
	if trend < -0.03:
		return "EVEN, SLIPPING"
	return "EVEN"


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var enemy: Color = Clarity.hull(_enemy_team) if _enemy_team >= 0 else Color("d55e00")
	enemy = enemy.lightened(0.15)
	var y0 := 18.0
	var split := W * _share
	# Backing with a black edge so it reads on any sky.
	draw_rect(Rect2(-3, y0 - 3, W + 6, H + 6), Color(0, 0, 0, 0.75))
	# Your side: solid, rounded left end.
	if split > 1.0:
		draw_rect(Rect2(H * 0.5, y0, maxf(0.0, split - H * 0.5), H), FRIEND)
		draw_circle(Vector2(H * 0.5, y0 + H * 0.5), H * 0.5, FRIEND)
	# Enemy side: hatched, square right end.
	if W - split > 1.0:
		var r := Rect2(split, y0, W - split, H)
		draw_rect(r, enemy.darkened(0.45))
		var x := r.position.x - H
		while x < r.end.x:
			var p0 := Vector2(maxf(x, r.position.x), y0 + H - (maxf(x, r.position.x) - x))
			var p1 := Vector2(minf(x + H, r.end.x), y0 + H - (minf(x + H, r.end.x) - x))
			draw_line(p0, p1, enemy, 2.0)
			x += 6.0
		draw_rect(r, enemy, false, 1.5)
	# The front line, and the even mark.
	draw_line(Vector2(split, y0 - 5), Vector2(split, y0 + H + 5), Color.WHITE, 3.0)
	draw_line(Vector2(W * 0.5, y0 + H + 2), Vector2(W * 0.5, y0 + H + 7), Color(1, 1, 1, 0.6), 1.5)
	# Labels: each side's remaining strength, and the verdict in the middle.
	draw_string(font, Vector2(0, y0 - 5), "YOUR SIDE %d%%" % roundi(_mine_frac * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, FRIEND)
	draw_string(font, Vector2(W - 160, y0 - 5), "ENEMY %d%%" % roundi(_them_frac * 100.0), HORIZONTAL_ALIGNMENT_RIGHT, 160, 13, enemy)
	var v := verdict()
	var vc := Color("f0e442") if v.begins_with("LOSING") or v.ends_with("SLIPPING") or v.ends_with("DOWN") else Color.WHITE
	draw_string_outline(font, Vector2(0, y0 + H + 18), v, HORIZONTAL_ALIGNMENT_CENTER, W, 14, 5, Color.BLACK)
	draw_string(font, Vector2(0, y0 + H + 18), v, HORIZONTAL_ALIGNMENT_CENTER, W, 14, vc)
