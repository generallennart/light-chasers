extends Node3D
## Sight radius, scenery side (G 2026-12-08: "you can see planets and larger
## asteroids and areas of small ones blurry. just no ships"). Small rocks
## beyond Clarity.SIGHT_RADIUS are hidden; their pocket shows as a soft,
## blurry haze in its resource tint instead. Medium and large rocks and
## planets are left alone. Client only; the host's rocks are unchanged.

const STEP := 0.25          # seconds between updates
const HAZE_ALPHA := 0.22

var galaxy: Node
var arena: Node
var _t := 0.0
## [system id, pocket index] -> Array of Sprite3D blobs
var _haze := {}
static var _tex: Texture2D


func _ready() -> void:
	if _tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.45, Color(1, 1, 1, 0.45))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 64
		gt.height = 64
		_tex = gt
	for s in galaxy.data.systems:
		for p in s.pockets.size():
			var pk: Dictionary = s.pockets[p]
			var tint: Color = galaxy.MAT_TINT.get(pk.material, Color("8a837a"))
			var spread: float = 40.0 + float(pk.count) * 12.0
			var blobs := []
			# A few overlapping soft blobs, so a field reads lumpy, not round.
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([s.id, p])
			for k in 3:
				var sp := Sprite3D.new()
				sp.texture = _tex
				sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				sp.shaded = false
				sp.transparent = true
				sp.no_depth_test = false
				sp.modulate = Color(tint.lerp(Color("8a837a"), 0.5), HAZE_ALPHA)
				var size := spread * rng.randf_range(1.6, 2.4)
				sp.pixel_size = size / 64.0
				sp.position = s.offset + pk.pos + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.3), rng.randf_range(-1, 1)) * spread * 0.5
				sp.visible = false
				add_child(sp)
				blobs.append(sp)
			_haze[[s.id, p]] = blobs


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = STEP
	var me = arena.crew.get(multiplayer.get_unique_id())
	var mine = null
	if me != null:
		mine = arena.ships.get(me.ship if me.ship != 0 else me.walk)
	var eye: Vector3
	if mine != null and is_instance_valid(mine):
		eye = mine.global_position
	else:
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return
		eye = cam.global_position
	var far := Clarity.SIGHT_RADIUS
	# Small rocks: shown inside the radius only.
	var nodes: Array = arena.rock_nodes
	for i in mini(nodes.size(), arena.rock_info.size()):
		var info: Dictionary = arena.rock_info[i]
		if info.get("size", "") != "small" or not is_instance_valid(nodes[i]) or nodes[i].has_meta("chunked"):   # cut: its chunks are drawn instead
			continue
		var on: bool = (arena.rocks[i][0] as Vector3).distance_to(eye) <= far
		if nodes[i].visible != on:
			nodes[i].visible = on
	# Pocket haze: only for fields beyond the radius, in the system you're in.
	for key in _haze:
		var s: Dictionary = galaxy.system(key[0])
		var c: Vector3 = s.offset + s.pockets[key[1]].pos
		var on: bool = key[0] == galaxy.view_system and c.distance_to(eye) > far
		for sp in _haze[key]:
			sp.visible = on
