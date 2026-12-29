class_name RealPlan
extends SubViewport
## The ground of the building plan: the ship's own rooms from straight above
## (vision's list of 29 Dec: the plan looked like a spreadsheet). A small world
## of its own beside the 3D picture's, so that picture may show the closed hull.
## Drawn anew only when the plan is, never by itself.

const OVER := 20.0               # how high the eye stands, in cells
const BELOW := Color(0.02, 0.03, 0.055, 0.62)   # over the decks below the one you edit

const ROOM_SHADE := Color(0.03, 0.04, 0.07, 0.5)
const HALL_SHADE := Color(0.10, 0.13, 0.19, 0.62)
const PLATE_SHADE := Color(0.03, 0.04, 0.07, 0.42)

var _cam: Camera3D
var _root: Node3D
var _aimed := []
var _nodes := {}                 # cell -> [what it shows, node]


func _init() -> void:
	own_world_3d = true
	transparent_bg = true   # the drawing board shows beside the ship
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.rotation_degrees = Vector3(-90, 0, 0)
	_cam.far = OVER * 3.0
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.84, 0.95)
	env.ambient_light_energy = 0.75
	_cam.environment = env
	add_child(_cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-62, 28, 0)
	sun.light_energy = 0.9
	add_child(sun)
	_root = Node3D.new()
	add_child(_root)


## `rooms`: cell -> {what, type, sz, at, facing, mat}: `what` changes when
## the room has to be made anew. No flames: stripes say what must stay free.
func show_rooms(rooms: Dictionary, layer: int) -> void:
	for p in _nodes.keys():
		if not rooms.has(p) or rooms[p].what != _nodes[p][0]:
			_nodes[p][1].queue_free()
			_nodes.erase(p)
	for p in rooms:
		if _nodes.has(p):
			continue
		var r: Dictionary = rooms[p]
		var node := Node3D.new()
		node.position = r.at
		var slope: bool = r.type in ["wedge", "nose"]   # these show their shape, not a square block
		var cut: Node3D = Art.make_part(r.type, r.team, r.mat, r.facing, Vector3i.ONE, false).root if slope else BuilderArt.cutaway(r.type, r.team, r.facing, r.sz)
		if r.mat != null and not slope:   # plates in the paint you chose
			(cut.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).material_override = r.mat
		node.add_child(cut)
		var sign := cut.find_child("FloorSign", true, false)
		if sign != null:   # the plan draws its own signs, on dark plates
			sign.get_parent().remove_child(sign)
			sign.free()
		if not slope:
			node.add_child(_quiet(r))
		var veil := _lid(r.sz, BELOW)
		veil.name = "Veil"
		veil.position.y = r.sz.y * 0.5 + 0.02
		node.add_child(veil)
		_root.add_child(node)
		_nodes[p] = [r.what, node]
	for p in _nodes:
		var top: int = p.y + rooms[p].sz.y - 1
		_nodes[p][1].visible = p.y <= layer
		_nodes[p][1].get_node("Veil").visible = top < layer
	render_target_update_mode = SubViewport.UPDATE_ONCE


## Floors, corridors and plates a step darker than aboard, so that machines,
## doors and marks are the brightest things (vision, 29 Dec).
func _quiet(r: Dictionary) -> MeshInstance3D:
	var block: bool = Defs.family(r.type) in ["hull", "armor"]
	var q := _lid(r.sz, PLATE_SHADE if Defs.family(r.type) == "armor" else (HALL_SHADE if block else ROOM_SHADE))
	q.position.y = -0.5 + ((BuilderArt.LOW_WALL + 0.3) / BuilderArt.T + 0.03 if block else 0.035)
	return q


func _lid(sz: Vector3i, c: Color) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(sz.x, sz.z)
	q.mesh = pm
	q.material_override = _shade(c)
	return q


static var _shades := {}
static func _shade(c: Color) -> StandardMaterial3D:
	if not _shades.has(c):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = c
		_shades[c] = m
	return _shades[c]


## `middle`: the grid point (cells) at the middle of the plan; `cell`: px of one.
func aim(px: Vector2, cell: float, middle: Vector2, layer: int) -> void:
	var now := [px, cell, middle, layer]
	if now == _aimed:
		return   # nothing moved: the last picture stands
	_aimed = now
	size = Vector2i(px).max(Vector2i(8, 8))
	_cam.size = maxf(px.y / maxf(cell, 0.001), 0.01)   # no window, no plan
	_cam.position = Vector3(middle.x, layer + OVER, middle.y)
	render_target_update_mode = SubViewport.UPDATE_ONCE
