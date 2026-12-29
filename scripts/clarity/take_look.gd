class_name TakeLook
extends Node
## A flying ship being taken, told by the ship itself (plan
## specs/capture-outside-plan.md, vision 23 Dec): its team colours go out
## part by part from the cockpit outward, in step with the hold, so half bare
## means half taken. Bare = pale steel plates, lamps out: lighter than any painted
## part, so it never looks like one that is off, broken or scrap (all dark). Stopped: the colours run back. Taken: the new team's run out from
## the cockpit. Wrecks have their own look (HulkLook) and are left alone.
## capture_hud calls hold() every frame of a take; the rest runs by itself.

const BACK := 1.0      # s, the old colours come back after a stopped take
const RUN := 1.5       # s, the new team's colours run over the hull

var ship: Node
var bare := 0.0        # share of the parts without colours, 0..1
var _order: Array = [] # part indices, nearest to the cockpit first
var _held := -1        # process frame of the last hold()
var _team := 0         # whose it was when the take began
var _new := 0.0        # share of the parts already in the new colours
var _step := 1.0 / 60.0


## The take of ship s stands at frac (0..1). Every frame while it lasts.
static func hold(s: Node, frac: float) -> void:
	if s.wreck >= 0.0:
		return
	if s._take == null:
		var t := TakeLook.new()
		t.name = "TakeLook"
		t.ship = s
		t._team = s.team
		t._line_up()
		s._take = t
		s.add_child(t)
	s._take._held = Engine.get_process_frames()
	if s.team == s._take._team:
		s._take.bare = clampf(frac, 0.0, 1.0)


## An abandoned find that somebody has just sat down in: it was bare already.
static func claimed(s: Node) -> void:
	if s.wreck >= 0.0:
		return
	var t := TakeLook.new()
	t.name = "TakeLook"
	t.ship = s
	t._team = Finds.TEAM
	t.bare = 1.0
	t._line_up()
	s._take = t
	s.add_child(t)


func _line_up() -> void:
	var from := Vector3.ZERO
	for i in ship.types.size():
		if Defs.family(ship.types[i]) in Defs.BRAINS:
			from = ship.cell_pos(i)
			break
	_order = range(ship.types.size())
	_order.sort_custom(func(a, b): return ship.cell_pos(a).distance_squared_to(from) < ship.cell_pos(b).distance_squared_to(from))


func _process(dt: float) -> void:
	step(dt)


func step(dt: float) -> void:
	var done := false
	if ship.team != _team:
		bare = 1.0
		_new = minf(1.0, _new + dt / RUN)
		done = _new >= 1.0
	elif Engine.get_process_frames() - _held > 2:
		bare = maxf(0.0, bare - dt / BACK)
		done = bare <= 0.0
	var n := _order.size()
	for k in n:
		var want := Art.BARE if k < roundi(bare * n) else _team
		if ship.team != _team and k < roundi(_new * n):
			want = ship.team
		ship.dress(_order[k], want)
	if done:
		ship._take = null
		queue_free()
