extends Node
## Combat cue timers (hit confirm, got hit) and the main view's camera.
## Bolt and flash minimum on-screen sizes live in the art (bolt_glow min_px,
## ArtFx.impact_flash); this node only runs the clarity beats around them.

var arena: Node
var controller: Node


func main_cam() -> Camera3D:
	if controller and controller._split_on() and controller._split and not controller._split._cams.is_empty():
		return controller._split._cams[0]
	return get_viewport().get_camera_3d()


func _process(delta: float) -> void:
	Clarity.hit_confirm = maxf(0.0, Clarity.hit_confirm - delta)
	Clarity.got_hit = maxf(0.0, Clarity.got_hit - delta)
	for m in Clarity.misses:
		m[2] = float(m[2]) - delta
	Clarity.misses = Clarity.misses.filter(func(m): return float(m[2]) > 0.0)
	_cut_rocks(delta)


## Rocks between the main camera and your ship or your target are cut away
## (vision r3: a rock hid the kill, and our markers drew on rocks). Checked
## ten times a second; a rock comes back once it no longer covers them.
var _cut := {}          # rock index -> true while hidden
var _cut_t := 0.0


func _cut_rocks(delta: float) -> void:
	_cut_t -= delta
	if _cut_t > 0.0 or arena == null or controller == null:
		return
	_cut_t = 0.1
	var cam := main_cam()
	var mine = arena.ships.get(controller.my().get("ship", 0))
	var keep := {}
	if cam and mine and mine.alive and controller.my().get("walk", 0) == 0:
		var eye: Vector3 = cam.global_position
		var shown := [[mine.global_position, float(mine.radius)]]
		var t = arena.ships.get(mine.target_id)
		if t and t.alive:
			shown.append([t.global_position, float(t.radius)])
		var reach := 0.0
		for e in shown:
			reach = maxf(reach, eye.distance_to(e[0]) + e[1])
		var nodes: Array = arena.rock_nodes
		for i in nodes.size():
			var n = nodes[i]
			if not is_instance_valid(n) or n.has_meta("chunked"):
				continue   # (mining hides a rock it broke into chunks: leave it)
			var p: Vector3 = n.global_position
			var rr: float = float(arena.rocks[i][1]) if i < arena.rocks.size() else 10.0
			if eye.distance_to(p) - rr > reach:
				continue
			for e in shown:
				var seg: Vector3 = (e[0] as Vector3) - eye
				var ln := seg.length()
				if ln < 1.0:
					continue
				var along := (p - eye).dot(seg / ln)
				if along < -rr or along > ln - float(e[1]) * 0.5:
					continue
				var off := ((p - eye) - seg / ln * along).length()
				if off < rr + float(e[1]) * 0.7:
					keep[i] = true
					break
	for i in _cut.keys():
		if not keep.has(i) and i < arena.rock_nodes.size() and is_instance_valid(arena.rock_nodes[i]) \
				and not arena.rock_nodes[i].has_meta("chunked"):
			arena.rock_nodes[i].visible = true
	for i in keep:
		arena.rock_nodes[i].visible = false
	_cut = keep
