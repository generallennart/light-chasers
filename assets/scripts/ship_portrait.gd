class_name ShipPortrait
extends Node
## A picture of a ship as it really looks, for lists and cards (shipyard, builder).
## They drew every ship as a mosaic of coloured squares: nobody could tell from it
## what flies out of the yard. Taken once per design and team, one ship at a time,
## in the game's own light; until it is there, the caller draws the mosaic.
##   var t := ShipPortrait.of(design, team)     # null = not yet, ask again next draw
##   ShipPortrait.shot.connect(queue_redraw)    # through ShipPortrait.me()

signal taken

const PX := 320
const KEEP := 160          # pictures; the oldest goes first
const SUN := Vector3(-0.55, 0.75, 0.35)
const LOOK := Vector3(-0.62, 1.0, 0.72)   # the viewer: above, behind, to the left

static var _me: ShipPortrait
static var _done := {}      # key -> Texture2D
var _wait := []             # [[key, design, team], ...]
var _vp: SubViewport
var _cam: Camera3D
var _busy := false


static func me() -> ShipPortrait:
	if _me == null or not is_instance_valid(_me):
		_me = ShipPortrait.new()
		_me.name = "ShipPortrait"
		_me.process_mode = Node.PROCESS_MODE_ALWAYS
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_me)
	return _me


## Are there pictures at all here (none without a screen)?
static func drawn() -> bool:
	return DisplayServer.get_name() != "headless"


## plan: straight from above, nose up, the longer side of its cells fills the picture
## exactly (a plan can lay its marks over it).
static func of(design: Dictionary, team := 0, plan := false) -> Texture2D:
	if DisplayServer.get_name() == "headless" or design.get("cells", []).is_empty():
		return null
	var k := "%d|%d%s" % [hash(design.cells) ^ hash(design.get("paint", 0)), team, "|plan" if plan else ""]
	if _done.has(k):
		return _done[k]
	var m := me()
	if not m._wait.any(func(w): return w[0] == k):
		m._wait.append([k, design, team, plan])
	return null


func _process(_dt: float) -> void:
	if not _busy and not _wait.is_empty():
		_take(_wait[0])


func _take(w: Array) -> void:
	_busy = true
	if _vp == null:
		_vp = SubViewport.new()
		_vp.own_world_3d = true
		_vp.transparent_bg = true
		_vp.size = Vector2i(PX, PX)
		_vp.msaa_3d = Viewport.MSAA_4X
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(_vp)
		var e := Environment.new()
		e.background_mode = Environment.BG_COLOR
		e.background_color = Color(0, 0, 0, 0)
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color(0.55, 0.6, 0.7)
		e.ambient_light_energy = 0.75
		_cam = Camera3D.new()
		_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		_cam.far = 2000.0
		_cam.environment = e
		_vp.add_child(_cam)
		for l in [[SUN, Color("fffaf0"), 1.5], [Vector3(0.8, 0.1, -0.5), Color(0.55, 0.6, 0.7), 0.5]]:
			var d := DirectionalLight3D.new()
			d.light_color = l[1]
			d.light_energy = l[2]
			_vp.add_child(d)
			d.look_at_from_position(l[0], Vector3.ZERO)
	var t0 := Time.get_ticks_usec()
	var s: Node3D = load("res://scripts/combat/combat_ship.gd").new()
	s.setup({"id": -990, "team": int(w[2]), "design": str(w[1].get("name", "")), "design_data": w[1], "pos": Vector3.ZERO})
	_vp.add_child(s)
	s.set_view_team(int(w[2]))
	s.set_process(false)
	s.set_physics_process(false)
	for l in s.find_children("*", "Label3D", true, false):
		l.visible = false
	var sh = s.get("_shield_mesh")
	if sh is Node3D:
		sh.visible = false
	if OS.is_stdout_verbose():
		print("[portrait] %s built in %.1f ms" % [w[1].get("name", "?"), (Time.get_ticks_usec() - t0) / 1000.0])
	await get_tree().process_frame   # its parts dress themselves in their first frame,
	await get_tree().process_frame   # which comes after this signal
	_frame(w[1], s, w[3])   # now, with what they put on (a field post's mast)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	s.queue_free()
	if img and not img.is_empty():
		if _done.size() >= KEEP:
			_done.erase(_done.keys()[0])
		img.generate_mipmaps()
		_done[w[0]] = ImageTexture.create_from_image(img)
	_wait.erase(w)
	_busy = false
	taken.emit()


## The ship fills the picture, whatever its size.
func _frame(design: Dictionary, s: Node3D, plan := false) -> void:
	if plan:
		var mn := Vector3.INF
		var mx := -Vector3.INF
		for c in design.cells:
			for p: Vector3i in DesignLib.covered(c):
				mn = mn.min(Vector3(p))
				mx = mx.max(Vector3(p))
		var n := mx - mn + Vector3.ONE
		_cam.size = maxf(n.x, n.z) * CELL
		_cam.global_transform = Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), (mn + mx) * 0.5 * CELL + Vector3.UP * 60.0)
		return
	var b := Basis.looking_at(-LOOK.normalized(), Vector3.UP)
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for c in design.cells:
		for p: Vector3i in DesignLib.covered(c):
			for k in 8:
				var q := (Vector3(p) + Vector3(k & 1, k >> 1 & 1, k >> 2 & 1) - Vector3.ONE * 0.5) * CELL
				var v := q * b   # into the camera's axes
				lo = lo.min(v)
				hi = hi.max(v)
	# What stands out over the cells (a field post's mast), but no wide glow.
	var most := (hi - lo).length() * 0.6
	for m: MeshInstance3D in s.find_children("*", "MeshInstance3D", true, false):
		if not m.is_visible_in_tree() or m.mesh == null:
			continue
		var a := m.global_transform * m.get_aabb()
		if a.size.length() > most and not m.get_parent() is PostMast:
			continue
		for k in 8:
			var v := a.get_endpoint(k) * b
			lo = lo.min(v)
			hi = hi.max(v)
	var mid := (lo + hi) * 0.5
	_cam.size = maxf(hi.x - lo.x, hi.y - lo.y) * 1.04
	_cam.global_transform = Transform3D(b, b * Vector3(mid.x, mid.y, hi.z + 60.0))


const CELL := Unit.CELL
