class_name HullSign
extends MeshInstance3D
## The team's shape (TeamSign: moon, star, bell, tower) on the hull itself, one
## on each side of a ship, so an eye that sees no hue tells a friend's
## ship by the ship (vision 28 Dec 2026, specs/team-signs-on-hulls-plan.md).
##
## THE RULE for where, the same for our ships, players' own designs and the
## builder's preview (places): a cell from CARRIES whose side looks straight out,
## the largest free face, then the one nearest the middle of that side. No such cell: no sign there.
## It goes with its cell: broken, cut off or lost, the sign is gone too.
## One mesh and one draw call for a ship.

const SIDES := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
## What may carry one: plating and machines in a closed box. The smallest ships have no plating at all.
## Never guns or engines. Among these the place goes by SHAPE ALONE (vision 28 Dec): a sign must not
## tell where the reactor stands.
const CARRIES := ["hull", "armor", "cargo", "core_s", "reactor", "jump", "hatch"]
const INSET := 90.0     # a cell further in is hidden from ahead
const LARGE := 0.72      # half the plate, cells: a quarter of a cell over the deck and under it, so the
                         # shape is 13 px high from the seat at 120 m (1080 lines); one cell gave 9
const TIGHT := 0.47      # how far it reaches from the cell's middle towards a gun, an engine or an open machine,
const EDGE := 0.72       # towards a closed box, over the deck and under it,
const ENDS := 0.6        # a hand over the ship's end: further out the sign would hang in the air,
const OVER := 0.97       # and over plating and what else may carry a sign
const BOXES := ["hull", "armor", "cargo", "core_s", "core_m", "core_l", "reactor", "reactor_m", "jump", "corridor", "quarters",
	"battery", "magazine", "cabin", "medbay", "sensor", "shield"]
const SHAPE := 0.915     # the shape, share of the plate
const PROUD := 0.52      # its face, from the cell's middle: just outside the armour
const DEEP := 0.34       # its back, inside the sloped edges, so no gap stands open
const CLEAR := 3         # cells before it that must be empty
const FAR := 450.0       # m: past that no screen shows it
const UNLIT := 0.25      # its light on a ship without power: who hides in the dark is not given away
const MINE := 0.105      # on the ship you are in, at most this share of the side you see (vision, 29 Dec: a sixth):
                         # you look at it all match long and know whose it is. Everybody else sees it whole:
                         # they must tell the shape at 120 m
const SLANT := 0.07      # of a ship's top, so much shows from the helm: measured on Gleaner, Ranger and Vanguard
const LEAST := 0.3       # but never smaller than this
const TILE := 64         # px a shape on the shared picture

var ship: Node
var _at: Array = []      # [cell, side, part, half its plate, how far it is moved, half its plate for who is aboard]
var _age := 0            # frames since it was made: until it is seen it may change
var _mine := false       # the player here is aboard, or watches it
static var _paint_all: ShaderMaterial


## [[cell, side, half its plate, how far it is moved], ...] in cells: `owner` = cell -> whose it is, `type_of` = that owner's
## part type (as HullSkin.mask_at).
static func places(owner: Dictionary, type_of: Callable) -> Array:
	var out := []
	if owner.is_empty():
		return out
	var mid := Vector3.ZERO
	for c: Vector3i in owner:
		mid += Vector3(c)
	mid /= owner.size()
	for d: Vector3i in SIDES:
		var best := Vector3i.ZERO
		var least := INF
		var along := Vector3i(absi(d.z), 0, absi(d.x))
		var rim := -INF
		var half := TIGHT
		var move := Vector3.ZERO
		for c: Vector3i in owner:
			rim = maxf(rim, Vector3(c).dot(Vector3(d)))
		for c: Vector3i in owner:
			var type: String = type_of.call(owner[c])
			if not type in CARRIES:
				continue
			var from := Vector3(c) - mid
			var score: float = absf(from.dot(Vector3(along))) + absf(from.y) * 0.7 + (rim - Vector3(c).dot(Vector3(d))) * INSET
			for k in range(1, CLEAR + 1):
				if owner.has(c + d * k):
					score = INF
				for s in [along, -along]:   # a neighbour that stands out hides it from there
					if owner.has(c + d * k + s):
						score += 0.8 / k
			if owner.has(c + d + along) and owner.has(c + d - along):
				score = INF   # at the bottom of a slot, half hidden
			var r := _reach(owner, type_of, c, d, along)
			var l := _reach(owner, type_of, c, d, -along)
			if minf(r, l) == TIGHT and maxf(r, l) == ENDS:   # a gun on one side, the end on the other: too small
				r = EDGE if r == ENDS else r                 # to read, so a little further out (blind test 28 Dec)
				l = EDGE if l == ENDS else l
			var u := _reach(owner, type_of, c, d, Vector3i.UP)
			var b := _reach(owner, type_of, c, d, Vector3i.DOWN)
			var wide := minf(LARGE, minf(r + l, u + b) * 0.5)
			score += (LARGE - wide) * 280.0
			# Ties go the same way on every machine.
			if score < least - 0.001 or (absf(score - least) <= 0.001 and c < best):
				least = score
				best = c
				half = wide
				move = Vector3(along) * _shift(wide, r, l) + Vector3.UP * _shift(wide, u, b)
		if least < INF:
			out.append([best, d, half, move])
	return out


## How far a plate on side d of cell c may reach towards s, cells from the middle of c.
static func _reach(owner: Dictionary, type_of: Callable, c: Vector3i, d: Vector3i, s: Vector3i) -> float:
	if owner.has(c + s + d):
		return TIGHT
	if not owner.has(c + s):
		return EDGE if s.y != 0 else ENDS
	var type: String = type_of.call(owner[c + s])
	return OVER if type in CARRIES and s.y == 0 else EDGE if type in BOXES or type in CARRIES else TIGHT


## As little as it takes to keep a plate of that size within a on one side and b on the other.
static func _shift(half: float, a: float, b: float) -> float:
	return clampf(0.0, half - b, a - half)


## Every ship, never a base.
static func wears(design: Dictionary) -> bool:
	return not design.get("base", false) and DesignLib.class_of(design.cells) != "Base"


## null for a ship that wears none.
static func make(s: Node) -> HullSign:
	if "--no-hull-signs" in OS.get_cmdline_user_args() or not wears(s.design):   # the flag: to compare
		return null
	var at := places(s.cell_owner, func(i: int) -> String: return s.types[i])
	if at.is_empty():
		return null
	var h := HullSign.new()
	h.name = "HullSign"
	h.ship = s
	for p in at:
		h._at.append([p[0], p[1], s.cell_owner[p[0]], p[2], p[3], minf(p[2], _half_mine(s.cell_owner, p[1]))])
	h._ready_look()
	h.scale = Vector3.ONE * s.CELL
	h.redraw()
	return h


## The same signs on a design in the builder, in cells.
static func preview(at: Array, team: int) -> HullSign:
	var h := HullSign.new()
	h._ready_look()
	h.mesh = _mesh_of(at.map(func(p): return [p[0], p[1], team, p[2], p[3]]))
	return h


## Half the plate, cells, that covers MINE of what a pilot sees of side d.
static func _half_mine(owner: Dictionary, d: Vector3i) -> float:
	var side := {}
	var top := {}
	for c: Vector3i in owner:
		side[Vector2i(c.z if d.x != 0 else c.x, c.y)] = true
		top[Vector2i(c.x, c.z)] = true
	return maxf(LEAST, sqrt((side.size() + SLANT * top.size()) * MINE) * 0.5)


## The ship whose people you see with: yours, or the one you watch while you are dead or a
## spectator. With none (in a suit, a pod, the hold after death) the last one stands: a sign
## never changes its size while you look at it, only with the cut to another ship.
static var _of := [-1, 0]   # [frame, ship id]

static func _aboard(ctl: Node) -> int:
	if _of[0] != Engine.get_process_frames():
		_of[0] = Engine.get_process_frames()
		var me: Dictionary = ctl.my()
		var id := maxi(int(me.get("ship", 0)), int(me.get("walk", 0)))
		var seen = ctl.dead_watch
		if id == 0 and seen != null and is_instance_valid(seen):
			id = seen.ship_id
		elif id != 0 and id != _of[1]:
			_cut = _of[0]   # another ship under you: the picture jumps, however near it lies
		if id != 0:
			_of[1] = id
	return _of[1]


func _process(_d: float) -> void:
	var ctl = ship.arena_node.get("controller") if ship and ship.arena_node else null
	if ctl == null:
		return
	var now: bool = _aboard(ctl) == ship.ship_id
	_look()
	if now != _mine and (_age < 3 or not _in_sight()):
		_mine = now
		redraw()
	_age += 1


## Where the picture is drawn from, once a frame, and when it last jumped.
static var _eye: Camera3D
static var _stood := Vector3.ZERO
static var _looked := -1
static var _cut := -9
const CUT := 15.0   # m in one frame

func _look() -> void:
	var f := Engine.get_process_frames()
	if _looked == f:
		return
	_looked = f
	var cam: Camera3D = PhenomenaArt.main_view(self).get("cam")
	if cam == null:
		cam = get_viewport().get_camera_3d()
	if cam != _eye or cam != null and cam.global_position.distance_to(_stood) > CUT:
		_cut = f
	_eye = cam
	_stood = cam.global_position if cam else Vector3.ZERO


## Does anybody see it change? Not under a cut, not from inside, not out of the picture.
func _in_sight() -> bool:
	if _eye == null or Engine.get_process_frames() - _cut <= 2 or _eye.cull_mask & layers == 0:
		return false
	return _eye.get_frustum().all(func(p: Plane) -> bool: return p.distance_to(ship.global_position) < ship.radius)


func _ready_look() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_range_end = FAR
	material_override = _material()


## Is there a sign on this face (also once it is broken)?
static func stands(s: Node, c: Vector3i, side: Vector3i) -> bool:
	var h: HullSign = s.get("_sign")
	return h != null and h._at.any(func(p): return p[0] == c and p[1] == side)


## Part i changed (CombatShip._paint).
func mark(i: int) -> void:
	for p in _at:
		if p[2] == i:
			redraw()
			return


func redraw() -> void:
	var now := []
	for p in _at:
		var i: int = p[2]
		if ship.hp[i] > 0.0 and not ship.ghost[i] and ship.wreck < 0.0 and ship.is_online(i):
			var half: float = p[5] if _mine else p[3]
			var m: Vector3 = p[4]   # a smaller plate needs less room
			now.append([p[0], p[1], ship._worn[i], half, m.sign() * (m.abs() - Vector3.ONE * (p[3] - half)).max(Vector3.ZERO)])
	mesh = _mesh_of(now, 1.0 if ship.has_power() else UNLIT)


## Inside a dark cloud (0..1) the signs glow less, so that no ship is found by its sign before its lamps.
static func in_the_dark(k: float) -> void:
	_material().set_shader_parameter("dark", k)


static func _material() -> ShaderMaterial:
	if _paint_all == null:
		_paint_all = ShaderMaterial.new()
		_paint_all.shader = preload("res://assets/shaders/hull_sign.gdshader")
		var img := Image.create(TILE * 4, TILE, false, Image.FORMAT_RGBA8)
		for team in 4:
			var pts := TeamSign.points(team)
			for y in TILE:
				for x in TILE:
					var hit := 0
					for k in 16:
						var q := (Vector2(x + (k % 4 + 0.5) / 4.0, y + (k / 4 + 0.5) / 4.0) / TILE * 2.0 - Vector2.ONE) / SHAPE
						hit += int(Geometry2D.is_point_in_polygon(q, pts))
					img.set_pixel(team * TILE + x, y, _plate(team).lerp(TeamSign.PALE, hit / 16.0))
		img.generate_mipmaps()
		_paint_all.set_shader_parameter("shapes", ImageTexture.create_from_image(img))
	return _paint_all


## The plate: the team's paint, so deep that the pale shape stands clear in grey.
static func _plate(team: int) -> Color:
	return Clarity.hull(team).lerp(TeamSign.DARK, 0.72)


static func _mesh_of(signs: Array, light := 1.0) -> ArrayMesh:
	signs = signs.filter(func(p): return p[2] >= 0 and p[2] < 4)   # pirates and a ship without colours have none
	if signs.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in signs:
		var n := Vector3(p[1])
		var right := Vector3.UP.cross(n)
		var c: Vector3 = Vector3(p[0]) + p[4]
		st.set_color(Color(_plate(p[2]), light))
		var half: float = p[3]
		st.set_uv2(Vector2(half * 2.0 * SHAPE, 0.0))
		_quad(st, c + n * PROUD, right * half, Vector3.UP * half, Rect2(p[2] / 4.0, 0.0, 0.25, 1.0))
		var edge := Rect2((p[2] + 0.01) / 4.0, 0.01, 0.0, 0.0)   # the plate's own colour
		var back := n * (PROUD - DEEP) * 0.5
		var m := c + n * (PROUD + DEEP) * 0.5
		_quad(st, m + right * half, -back, Vector3.UP * half, edge)
		_quad(st, m - right * half, back, Vector3.UP * half, edge)
		_quad(st, m + Vector3.UP * half, right * half, -back, edge)
		_quad(st, m - Vector3.UP * half, right * half, back, edge)
		_quad(st, c + n * DEEP, -right * half, Vector3.UP * half, edge)   # its back, over the deck
	st.index()
	return st.commit()


## Seen from the side where `u` points right and `v` up.
static func _quad(st: SurfaceTool, c: Vector3, u: Vector3, v: Vector3, uv: Rect2) -> void:
	for k in [[-1, 1], [1, 1], [1, -1], [-1, 1], [1, -1], [-1, -1]]:
		st.set_uv(uv.position + uv.size * Vector2(k[0] + 1, 1 - k[1]) * 0.5)
		st.add_vertex(c + u * k[0] + v * k[1])
