class_name ShipPortrait
extends Node
## A picture of a ship as it really looks, for lists and cards (shipyard, builder).
## They drew every ship as a mosaic of coloured squares: nobody could tell from it
## what flies out of the yard. Taken once per design and team, one ship at a time,
## in the game's own light; until it is there, the caller draws an outline.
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


## Our own ships in the four teams' colours come with the game (tools/part_pictures.sh):
## taken one by one, a first look at the yard showed blocks (critic and vision, 29 Dec).
## A ship drawn anew no longer has the key its picture was taken with and gets a live one.
const BAKED := "res://assets/builder/ships_%d.webp"
const BAKED_KEYS := "res://assets/builder/ships.json"
const ROW := 7
const SMALL := 256
static var _with_game := {}   # hull colour (0 to 3) -> {key of the design: Texture2D}


static func _key(design: Dictionary) -> int:
	return hash(design.cells) ^ hash(design.get("paint", 0))


static func _brought(hull: int) -> Dictionary:
	if not _with_game.has(hull):
		var out := {}
		if ResourceLoader.exists(BAKED % hull) and ResourceLoader.exists(BAKED_KEYS):
			var sheet: Texture2D = load(BAKED % hull)
			var keys: Array = (load(BAKED_KEYS) as JSON).data
			for i in keys.size():
				var a := AtlasTexture.new()
				a.atlas = sheet
				a.region = Rect2(Vector2(i % ROW, i / ROW) * SMALL, Vector2.ONE * SMALL)
				out[int(keys[i][1])] = a
		_with_game[hull] = out
	return _with_game[hull]


## Dev (--bake-ships): writes those files.
static func bake() -> void:
	_with_game = {0: {}, 1: {}, 2: {}, 3: {}}
	var names: Array = Designs.ALL.keys()
	var keys := names.map(func(n): return [n, _key(DesignLib.get_design(n))])
	for team in 4:
		var all := Image.create(ROW * SMALL, ceili(names.size() / float(ROW)) * SMALL, false, Image.FORMAT_RGBA8)
		for i in names.size():
			var d: Dictionary = DesignLib.get_design(names[i])
			while of(d, team) == null:
				await me().taken
			var img := of(d, team).get_image()
			img.clear_mipmaps()
			img.convert(Image.FORMAT_RGBA8)
			img.resize(SMALL, SMALL, Image.INTERPOLATE_LANCZOS)
			all.blit_rect(img, Rect2i(0, 0, SMALL, SMALL), Vector2i(i % ROW, i / ROW) * SMALL)
		all.save_webp(BAKED % team, true, 0.88)
	FileAccess.open(BAKED_KEYS, FileAccess.WRITE).store_string(JSON.stringify(keys))
	print("SHIP PICTURES written: %d in 4 colours" % names.size())


## How far apart two pictures are: the worst eighth by eighth of them, so that a team
## sign or an engine drawn anew counts and not only a new hull. 0 = the same.
static func apart(one: Texture2D, two: Texture2D) -> float:
	var pics := []
	for t: Texture2D in [one, two]:
		var im: Image = t.get_image().duplicate()
		if im.is_compressed():
			im.decompress()
		im.clear_mipmaps()
		im.convert(Image.FORMAT_RGBA8)
		im.premultiply_alpha()
		im.resize(64, 64, Image.INTERPOLATE_LANCZOS)
		pics.append(im.get_data())
	var sum := PackedInt32Array()
	sum.resize(64)
	for i in 64 * 64:
		var into := (i % 64) / 8 + i / 512 * 8
		for k in 4:
			sum[into] += absi(pics[0][i * 4 + k] - pics[1][i * 4 + k])
	return Array(sum).max() / (64.0 * 4.0 * 255.0)


const STALE := 0.05


## Dev (--ships-check): takes every ship of ours anew and says which look different now.
static func check() -> bool:
	var old := _brought(0)
	_with_game = {0: {}, 1: {}, 2: {}, 3: {}}
	var off := []
	var worst := 0.0
	for n: String in Designs.ALL:
		var d: Dictionary = DesignLib.get_design(n)
		if not old.has(_key(d)):
			off.append(n + " (its design changed)")
			continue
		while of(d) == null:
			await me().taken
		var far := apart(of(d), old[_key(d)])
		if far > STALE:
			off.append("%s %.3f" % [n, far])
		else:
			worst = maxf(worst, far)
	print("SHIP PICTURES %s %s (the others up to %.3f of %.2f)" % ["PASS" if off.is_empty() else "FAIL, run tools/part_pictures.sh:", ", ".join(off), worst, STALE])
	return off.is_empty()


static func of(design: Dictionary, team := 0) -> Texture2D:
	if DisplayServer.get_name() == "headless" or design.get("cells", []).is_empty():
		return null
	if team >= 0 and team < 4:
		var ready: Texture2D = _brought(posmod(team + Clarity._shift(), 4)).get(_key(design))
		if ready != null:
			return ready
	var k := "%d|%d" % [_key(design), team]
	if _done.has(k):
		return _done[k]
	var m := me()
	if not m._wait.any(func(w): return w[0] == k):
		m._wait.append([k, design, team])
	return null


func _process(_dt: float) -> void:
	if not _busy and not _wait.is_empty():
		_take(_wait.back())   # what was asked for last is what you look at now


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
	_frame(w[1], s)
	if OS.is_stdout_verbose():
		print("[portrait] %s built in %.1f ms" % [w[1].get("name", "?"), (Time.get_ticks_usec() - t0) / 1000.0])
	await get_tree().process_frame   # its parts dress themselves in their first frame
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	s.queue_free()
	if img and not img.is_empty() and _dark(img) and w.size() < 6:
		w.append(0)   # a slow machine had not dressed the ship yet: once more, the caller keeps its outline
		_busy = false
		return
	if img and not img.is_empty() and not _dark(img):
		if _done.size() >= KEEP:
			_done.erase(_done.keys()[0])
		img.generate_mipmaps()
		_done[w[0]] = ImageTexture.create_from_image(img)
	elif img:
		_done[w[0]] = null   # it stays an outline, not asked for again and again
	_wait.erase(w)
	_busy = false
	taken.emit()


## No ship in it, or one drawn before its colours were ready.
static func _dark(img: Image) -> bool:
	var small: Image = img.duplicate()
	small.clear_mipmaps()
	small.convert(Image.FORMAT_RGBA8)
	small.resize(32, 32, Image.INTERPOLATE_BILINEAR)
	var n := 0
	var lit := 0.0
	for x in 32:
		for y in 32:
			var c := small.get_pixel(x, y)
			if c.a > 0.5:
				n += 1
				lit += c.get_luminance()
	return n < 40 or lit / n < 0.07


## The ship fills the picture, whatever its size.
func _frame(design: Dictionary, s: Node3D) -> void:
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
		if a.size.length() > most:
			continue
		for k in 8:
			var v := a.get_endpoint(k) * b
			lo = lo.min(v)
			hi = hi.max(v)
	var mid := (lo + hi) * 0.5
	_cam.size = maxf(hi.x - lo.x, hi.y - lo.y) * 1.04
	_cam.global_transform = Transform3D(b, b * Vector3(mid.x, mid.y, hi.z + 60.0))


const CELL := Unit.CELL
