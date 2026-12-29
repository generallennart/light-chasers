extends Node
## Guard: your own ship from the helm (vision, 29 Dec). In every bright cloud its middle grey stays
## GAP steps from the haze round it; its team's sign covers at most SHARE of what you see of it,
## is whole again for others, and never changes its size in the picture. Needs a display:
## xvfb-run -a godot --rendering-driver opengl3 --path . --resolution 1280x720 --fixed-fps 10 -- \
##   --offline --galaxy --seed=2 --no-bot-teams --no-loading --quality=0 --own-look-guard   (and --quality=2)

const GAP := 20.0
const GAP_FOE := 15.0   # an enemy Ranger 120 m off; its sign and lamps tell it as well
const SHARE := 1.0 / 6.0
const SHIPS := ["Gleaner", "Ranger", "Vanguard"]
const FOE := Rect2(0.32, 0.2, 0.16, 0.2)   # where the enemy stands in the picture
const HAZES := ["nebula_emission", "dust", "nebula_ion"]

var arena: Node
var _bad := 0


func _ready() -> void:
	await _wait(5.0)
	var g: Node = arena.galaxy
	for kind: String in HAZES:
		var where: Array = []
		for i in g.data.systems.size():
			for f: Dictionary in g.system(i).features:
				if f.kind == kind and f.has("pos") and f.has("radius"):
					where.append([float(f.radius), i, f])
		where.sort_custom(func(p, q): return p[0] > q[0])
		if where.is_empty():
			print("  (no %s on this map)" % kind)
			continue
		var sy: Dictionary = g.system(where[0][1])
		var f: Dictionary = where[0][2]
		var way: Vector3 = (sy.offset - f.pos).normalized()
		for design: String in SHIPS:
			var s := _fly(design)
			g.place(s, sy.id, f.pos + way * float(f.radius) * 0.5)
			s.global_basis = Basis.looking_at(way.rotated(Vector3.UP, 0.5), Vector3.UP)
			await _wait(4.0)
			var m: Array = await _measure(s)
			_check(absf(m[0] - m[1]) >= GAP, "%s in %s: hull %d, haze %d steps of grey" % [design, kind, m[0], m[1]])
			_check(m[2] <= SHARE, "its sign covers %d %% of it" % roundi(m[2] * 100.0))
			if design == "Ranger":
				var e: Array = await _foe(120.0)
				_check(absf(e[0] - e[1]) >= GAP_FOE, "an enemy Ranger 120 m off: hull %d, haze %d" % [e[0], e[1]])
	await _sizes()
	print("OWN LOOK GUARD %s" % ("PASS" if _bad == 0 else "FAIL (%d)" % _bad))
	get_tree().quit(int(_bad > 0))


## The sign keeps its size while it is looked at.
func _sizes() -> void:
	var s := _fly("Gleaner")
	await _wait(1.0)
	_check(s._sign._mine, "a sign is small for who sits in the ship")
	var other := _spawn("Gleaner", s.global_position - s.global_basis.z * 60.0, s.system)
	await _wait(1.0)
	_check(not other._sign._mine, "and whole on another ship of the team")
	arena.crew[1].ship = 0
	arena.crew[1].walk = 0
	await _wait(0.3)
	_check(s._sign._mine, "with nobody's ship under you (suit, pod) nothing changes")
	arena._put_in_seat(1, other.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	_check(other._sign._mine, "after the cut to the other ship its sign is the small one")


func _spawn(design: String, at: Vector3, sys: int) -> Node:
	return arena.ships[arena.spawn_ship_at(0, design, DesignLib.get_design(design), at, 0.0, sys)]


## An enemy Ranger METRES off, up and to the left, its side to you.
func _foe(metres: float) -> Array:
	var cam: Camera3D = arena.controller._split._cams[0]
	var at := func() -> Vector3: return cam.project_position(cam.get_viewport().get_visible_rect().size * FOE.get_center(), metres)
	var me: Node = arena.ships[int(arena.crew[1].ship)]
	var q: Node = arena.ships[arena.spawn_ship_at(1, "Ranger", DesignLib.get_design("Ranger"), at.call(), 0.0, me.system)]
	q.global_basis = cam.global_basis * Basis(Vector3.UP, 1.3) * Basis(Vector3.RIGHT, 0.3)
	for _k in 15:
		q.global_position = at.call()
		q.velocity = Vector3.ZERO
		await get_tree().process_frame
	var m: Array = await _measure(q, FOE, 1)
	q.global_position.y += 5000.0
	return m


func _fly(design: String) -> Node:
	var me: Dictionary = arena.crew[1]
	var was: Node = arena.ships.get(maxi(int(me.ship), int(me.walk)))
	var s := _spawn(design, was.global_position, was.system)
	s.global_transform = was.global_transform
	arena._put_in_seat(1, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	was.global_position.y += 3000.0
	return s


## [the hull's middle grey, the haze's round it, the sign's share]: the picture with the sign,
## without it, and without the ship.
func _measure(s: Node, box := Rect2(0.25, 0.45, 0.5, 0.5), step := 2) -> Array:
	var view: Viewport = arena.controller._split._cams[0].get_viewport()
	var all: Array = s.find_children("*", "VisualInstance3D", true, false)
	var were: Array = all.map(func(q: VisualInstance3D) -> int: return q.layers)
	var pics: Array = []
	for k in 3:
		if k > 0 and s._sign:
			s._sign.visible = false
		if k == 2:
			for q: VisualInstance3D in all:
				q.layers = 0
		for _k in 2:
			await RenderingServer.frame_post_draw
		pics.append(view.get_texture().get_image())
	for i in all.size():
		all[i].layers = were[i]
	s._sign.visible = true
	var hull: Array = []
	var free: Array = []
	var sign := 0
	var most := Rect2i()
	var size: Vector2i = pics[0].get_size()
	var part := Rect2i(Vector2(size) * box.position, Vector2(size) * box.size)
	for y in range(part.position.y, part.end.y, step):
		for x in range(part.position.x, part.end.x, step):
			var c: Array = pics.map(func(p: Image) -> Color: return p.get_pixel(x, y))
			var on_sign: bool = _far(c[0], c[1]) > 12
			sign += int(on_sign)
			if _far(c[1], c[2]) > 5 or on_sign:
				hull.append(_grey(c[1]))
				most = most.expand(Vector2i(x, y)) if most.size else Rect2i(x, y, 1, 1)
			else:
				free.append([Vector2i(x, y), _grey(c[2])])
	var haze: Array = free.filter(func(q: Array) -> bool: return most.grow(most.size.y / 3).has_point(q[0])).map(func(q: Array) -> float: return q[1])
	hull.sort()
	haze.sort()
	return [hull[hull.size() / 2], haze[haze.size() / 2], float(sign) / hull.size()]


func _far(a: Color, b: Color) -> int:
	return maxi(absi(a.r8 - b.r8), maxi(absi(a.g8 - b.g8), absi(a.b8 - b.b8)))


func _grey(c: Color) -> float:
	return 0.299 * c.r8 + 0.587 * c.g8 + 0.114 * c.b8


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	_bad += int(not ok)


func _wait(secs: float) -> void:
	await get_tree().create_timer(secs).timeout
