extends Node
## What a kind of system costs to draw: the same view with it and with nothing
## but sky and ship, turn by turn, so other work on the machine weighs on both.
## Spots: at a gate, near the centre, inside the biggest cloud or bank, in the
## belt. One line per system without a home (needs a screen):
## xvfb-run godot --path . --resolution 1280x720 --fixed-fps 20 -- --offline --galaxy \
##   --quality=low --pirates=0 --no-bot-teams --systems=5 --system-types=common,TYPE,TYPE,TYPE,common \
##   --system-cost=TYPE,TYPE,TYPE     (tools/system_cost.sh runs every kind)
## --system-cost-by names the dearest pieces at each spot.
## --system-cost-counts: no times, but draw calls and triangles of the system's
## own pieces, there and at every world and feature, and what holds the
## triangles in the fullest view (small picture, --resolution 320x180, will do).

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const TURNS := 3
const SETTLE := 46   # frames: the fog closes in 1.5 s, and must be closed

var rules: Node


func _ready() -> void:
	await get_tree().create_timer(4.0).timeout
	var g: Node = rules.galaxy
	var arena: Node = rules.arena
	var s: Node = arena.ships.get(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var want: Array = []   # these kinds, each once; without a list every system that is nobody's home
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--system-cost="):
			want = Array(x.trim_prefix("--system-cost=").split(","))
	process_mode = PROCESS_MODE_ALWAYS
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--system-cost-look="):
			_looks = x.trim_prefix("--system-cost-look=")
			DirAccess.make_dir_recursive_absolute(_looks)
	if "--system-cost-idle" in OS.get_cmdline_user_args():
		_idle(g)
	if "--system-cost-counts" in OS.get_cmdline_user_args():
		await _census(g, s, want)
		get_tree().quit(0)
		return
	var only := ""    # --system-cost-at=centre: this spot alone
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--system-cost-at="):
			only = x.trim_prefix("--system-cost-at=")
	var listed := not want.is_empty()
	for sy in g.data.systems:
		if (not str(sy.type) in want) if listed else not sy.homes.is_empty():
			continue
		want.erase(str(sy.type))
		var line := ""
		for spot in _spots(sy):
			if only != "" and spot[0] != only:
				continue
			var at: Vector3 = spot[1]
			var to: Vector3 = spot[2]
			g.place(s, int(sy.id), sy.offset + at)
			if str(spot[0]).begins_with("ash") and not "--no-ash" in OS.get_cmdline_user_args():
				g.phenomena._ash_rpc(int(sy.id), g.phenomena.clock() - 93.0, 0)
			for i in SETTLE:
				_hold(g, s, sy, at, to)
				await RenderingServer.frame_post_draw
			for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
				if c.find_children("*", "SubViewportContainer", true, false).is_empty():
					c.visible = false
			var art: Array = []
			for root in [g._roots[int(sy.id)], g._rock_roots[int(sy.id)]]:
				art.append_array(root.find_children("*", "GeometryInstance3D", true, false))
			var lay: Array = art.map(func(m): return m.layers)
			var took := {true: [], false: []}
			for turn in TURNS:
				for on: bool in took:
					for i in art.size():
						if is_instance_valid(art[i]):
							art[i].layers = lay[i] if on else 0
					_hold(g, s, sy, at, to)
					await RenderingServer.frame_post_draw
					var t := Time.get_ticks_usec()
					await RenderingServer.frame_post_draw
					took[on].append((Time.get_ticks_usec() - t) / 1000.0)
			for i in art.size():
				if is_instance_valid(art[i]):
					art[i].layers = lay[i]
			if "--system-cost-by" in OS.get_cmdline_user_args():
				await _by_shader(g, s, sy, spot, art, lay)
			for on: bool in took:
				took[on].sort()
			var a: float = took[true][TURNS / 2]
			var b: float = took[false][TURNS / 2]
			line += " %s=%d/%d" % [spot[0], roundi(a), roundi(b)]
			if not is_instance_valid(s) or not s.alive:
				line += "(ship lost)"
				break
		print("SYSTEM COST %s %s%s" % [["low", "medium", "high"][Quality.level], sy.type, line])
	get_tree().quit(0)


## Which piece is dear: the same view without one shader's pieces at a time.
func _by_shader(g: Node, s: Node, sy: Dictionary, spot: Array, art: Array, lay: Array) -> void:
	var sets := {}
	for i in art.size():
		if not is_instance_valid(art[i]) or not art[i].is_visible_in_tree():
			continue
		var m: Material = art[i].material_override
		if m == null and art[i] is MeshInstance3D and art[i].mesh and art[i].mesh.get_surface_count() > 0:
			m = art[i].get_active_material(0)
		var key := "plain"
		if m is ShaderMaterial and m.shader:
			key = m.shader.resource_path.get_file().get_basename() if m.shader.resource_path != "" else "built in code"
		if not sets.has(key):
			sets[key] = []
		sets[key].append(i)
	var saved: Array = []
	for key in sets:
		var took := {true: [], false: []}
		for turn in 3:
			for on: bool in took:
				for i in sets[key]:
					if is_instance_valid(art[i]):
						art[i].layers = lay[i] if on else 0
				_hold(g, s, sy, spot[1], spot[2])
				await RenderingServer.frame_post_draw
				var t := Time.get_ticks_usec()
				await RenderingServer.frame_post_draw
				took[on].append((Time.get_ticks_usec() - t) / 1000.0)
		for i in sets[key]:
			if is_instance_valid(art[i]):
				art[i].layers = lay[i]
		took[true].sort()
		took[false].sort()
		saved.append([took[true][1] - took[false][1], key, sets[key].size()])
	saved.sort_custom(func(x, y): return x[0] > y[0])
	print("SYSTEM COST BY %s %s: %s" % [sy.type, spot[0], ", ".join(saved.slice(0, 6).map(func(q): return "%s %d ms (%d)" % [q[1], q[0], q[2]]))])


func _hold(g: Node, s: Node, sy: Dictionary, at: Vector3, to: Vector3) -> void:
	if not is_instance_valid(s) or not s.alive:
		return
	s.global_position = sy.offset + at
	s.velocity = Vector3.ZERO
	s.look_at(sy.offset + to, Vector3.UP)
	if "--system-cost-counts" in OS.get_cmdline_user_args():
		s.set_meta("covered", true)   # as under the loading cover: cannot be hurt
	s.hp = s.max_hp.duplicate()   # what kills here must not end the measuring


## [[name, place, looking at], ...] in the system's space.
func _spots(sy: Dictionary) -> Array:
	var gate: Vector3 = sy.jumps.values()[0]
	var out: Array = [["gate", gate * 0.985 + Vector3.UP * 200.0, Vector3.ZERO]]
	var st: Dictionary = Gen.star_of(sy)
	var near := maxf(maxf(float(st.heat) * 1.3, float(st.kill) * 3.0), float(st.r) * 2.5)
	if near < gate.length() * 0.9:
		out.append(["centre", gate.normalized() * near, Vector3.ZERO])
	# Inside: of all points the game counts as cloud, the one deepest in it.
	var best := 0.0
	var where := Vector3.INF
	for f in sy.features:
		if not (f.has("arm") or PhenomenaArt.REGION_NAME.has(str(f.kind))) or not f.has("pos"):
			continue
		if f.has("arm"):
			for i in 400:
				var p := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4) * gate.length() * sqrt((i + 0.5) / 400.0)
				var k := WindArm.at(f.arm, p, WindArm.clock) * 1.0e6
				if k > best:
					best = k
					where = p
		elif float(f.radius) > best and CloudShape.inside(f, Vector3.ZERO):
			best = float(f.radius)
			where = f.pos
	if sy.has("tangle"):   # in the largest hollow, off its middle, looking through it
		var big: Dictionary = sy.tangle.hollows[0]
		for h: Dictionary in sy.tangle.hollows:
			if float(h.r) > float(big.r):
				big = h
		for th: Dictionary in sy.tangle.throats:
			if sy.tangle.hollows[int(th.h)] == big:   # a throat ahead
				out.append(["hollow", (big.pos as Vector3).lerp(th.pos, -0.3), th.pos])
				break
	if sy.has("chain"):   # in a world's tail, looking along it to the world
		for f in sy.features:
			if f.kind == "world_tail" and int(f.link) == 3:
				var fp := Gen.feature_pos(f, 0.0)
				out.append(["tail", fp + Gen.comet_back(f, fp) * float(f.tail) * 0.35, fp])
	if where != Vector3.INF:
		out.append(["inside", where, Vector3.ZERO if where.length() > 1000.0 else gate])
	for f in sy.features:
		if BeltField.is_wall(f) and f.has("radius"):
			var mid := float(f.get("mid", f.radius))
			var dir := gate.normalized().rotated(Vector3.UP, 0.6)
			out.append(["belt", dir * mid, dir.rotated(Vector3.UP, 0.4) * mid])
			break
	if AshFront.here(sy):   # its front, half way out: before it (looking in) and in it; --no-ash: the same places without
		var ash := sy.duplicate()
		ash["ash"] = {"t0": 0.0, "n": 0}
		var fr := AshFront.at_time(ash, 95.0)
		var dir := Vector3(cos(fr.ang), 0.0, sin(fr.ang))
		out.append(["ash_edge", dir * (float(fr.r) + float(fr.half) * 1.6), dir * float(fr.r)])
		out.append(["ash_in", dir * float(fr.r), dir * float(fr.r) * 2.0])
	return out


## --system-cost-look=DIR: the world stands still, and the same moment is drawn
## with coarser models, with none, and with them again; how far do they differ?
var _looks := ""

func _look(name_: String) -> void:
	var pics: Array = []
	var specks := []   # [mesh, its range]
	for root in rules.galaxy._rock_roots:
		for m: GeometryInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
			if m.visibility_range_end > 0.0:
				specks.append([m, m.visibility_range_end])
	Engine.time_scale = 0.0
	get_tree().paused = true
	if "--system-cost-worth" in OS.get_cmdline_user_args():
		await _worth(name_, specks)
	elif "--system-cost-unseen" in OS.get_cmdline_user_args():
		await _unseen(name_)
	if "--system-cost-worth" in OS.get_cmdline_user_args() or "--system-cost-unseen" in OS.get_cmdline_user_args():
		get_tree().paused = false
		Engine.time_scale = 1.0
		return
	for lod in [1.0, 0.0, 1.0]:
		_whole(lod == 0.0, specks)
		for i in 3:
			await RenderingServer.frame_post_draw
		pics.append([get_viewport().get_texture().get_image(), _draws().y])
	get_tree().paused = false
	Engine.time_scale = 1.0
	var told := []
	for other in [1, 2]:
		var a: PackedByteArray = pics[0][0].get_data()
		var b: PackedByteArray = pics[other][0].get_data()
		var wide: int = a.size() / (pics[0][0].get_width() * pics[0][0].get_height())
		var n := [0, 0, 0]
		var most := 0
		for i in range(0, a.size(), wide):
			var d := maxi(maxi(absi(a[i] - b[i]), absi(a[i + 1] - b[i + 1])), absi(a[i + 2] - b[i + 2]))
			most = maxi(most, d)
			n[0] += int(d > 0)
			n[1] += int(d > 8)
			n[2] += int(d > 32)
		told.append("%d px differ, %d by over 8, %d by over 32, most %d" % [n[0], n[1], n[2], most])
	pics[0][0].save_png("%s/%s_coarser.png" % [_looks, name_])
	pics[1][0].save_png("%s/%s_whole.png" % [_looks, name_])
	print("SYSTEM LOOK %s: %dk triangles, whole %dk | against whole: %s | against itself: %s" % [name_, pics[0][1] / 1000, pics[1][1] / 1000, told[0], told[1]])


var _made: Array = []

## With --system-cost-ring too: only the shaders that leave out what adds nothing (far rock ring, holes, dust arm).
func _whole(on: bool, specks: Array) -> void:
	RingField.whole = on
	for r: MeshInstance3D in get_tree().root.find_children("RingField*", "RingField", true, false):
		(r.material_override as ShaderMaterial).set_shader_parameter("free_r", 0.0 if on else r.get_meta("free", 0.0))
	for m: GeometryInstance3D in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		if m.material_override is ShaderMaterial and m.material_override.shader and m.material_override.shader.code.contains("uniform bool whole"):
			m.material_override.set_shader_parameter("whole", on)
	if "--system-cost-clouds" in OS.get_cmdline_user_args():   # whole clouds against half-size ones too
		CloudHalf.hold = on
	if "--system-cost-ring" in OS.get_cmdline_user_args():
		return
	if _made.is_empty():   # only what Coarser made: ships had coarser models before
		for m: Node in get_tree().root.find_children("*", "MeshInstance3D", true, false):
			if not Coarser.ranks(m.mesh).is_empty():
				_made.append([m, m.lod_bias])
	for m: Array in _made:
		if is_instance_valid(m[0]):
			m[0].lod_bias = 1.0e6 if on else m[1]
	StoneRanks.whole = on
	get_tree().call_group("stone_ranks", "deal")
	StarActivity.whole = on
	for a in get_tree().root.find_children("Activity", "Node3D", true, false):
		a._tubes()
	for m: Array in specks:
		m[0].visibility_range_end = 0.0 if on else m[1]


## --system-cost-worth with it: what the coarser models save, turn by turn.
func _worth(name_: String, specks: Array) -> void:
	_made.clear()
	var took: Array = [[], []]
	var counts := [Vector2i.ZERO, Vector2i.ZERO]
	for turn in 9:
		for on in 2:
			_whole(on == 1, specks)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var t := Time.get_ticks_usec()
			for i in 2:
				await RenderingServer.frame_post_draw
			took[on].append((Time.get_ticks_usec() - t) / 2000.0)
			counts[on] = _draws()
	_whole(false, specks)
	var gain: Array = []
	for i in 9:
		gain.append(took[1][i] - took[0][i])
	var pairs := gain.duplicate()
	for q: Array in took + [pairs]:
		q.sort()
	print("SYSTEM WORTH %s %s: whole %d ms %d calls %dk, coarser %d ms %d calls %dk, gain %.1f ms (middle half %.1f to %.1f)" % [["low", "medium", "high"][Quality.level], name_, took[1][4], counts[1].x, counts[1].y / 1000, took[0][4], counts[0].x, counts[0].y / 1000, pairs[4], pairs[2], pairs[6]])


## [draw calls, triangles]. The renderer counts a MultiMesh drawn in full, whose
## mesh has coarser models, as one single stone: the others are added here.
func _draws() -> Vector2i:
	var more := 0
	for r: StoneRanks in get_tree().get_nodes_in_group("stone_ranks"):
		var n: int = r._of.multimesh.instance_count
		if n > 1 and r.is_visible_in_tree() and _in_view(r._of) and r._of.layers != 0:
			more += (n - 1) * r._of.multimesh.mesh.surface_get_array_index_len(0) / 3
	return Vector2i(int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)), int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)) + more)


func _in_view(m: GeometryInstance3D) -> bool:
	var cam := _cam()
	var box: AABB = m.global_transform * m.get_aabb()
	if m.visibility_range_end > 0.0 and cam.global_position.distance_to(box.get_center()) > m.visibility_range_end:
		return false
	return not cam.get_frustum().any(func(p: Plane) -> bool: return p.distance_to(box.get_support(-p.normal)) > 0.0)


func _cam() -> Camera3D:
	var cam: Camera3D = PhenomenaArt.main_view(self).get("cam")
	return cam if cam != null else get_viewport().get_camera_3d()


func _census(g: Node, s: Node, want: Array) -> void:
	var at_only := ""
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--system-cost-at="):
			at_only = x.trim_prefix("--system-cost-at=")
	for sy in g.data.systems:
		if (not str(sy.type) in want) if not want.is_empty() else not sy.homes.is_empty():
			continue
		want.erase(str(sy.type))
		var spots := _spots(sy)
		for i in sy.planets.size():
			var p: Array = sy.planets[i]
			var to_star: Vector3 = -(p[0] as Vector3).normalized() if (p[0] as Vector3).length() > 1.0 else Vector3.RIGHT
			spots.append(["world%d(%s)" % [i, p[3]], p[0] + to_star.rotated(Vector3.UP, 0.7) * float(p[1]) * 2.6, p[0]])
		var gate: Vector3 = sy.jumps.values()[0]
		var had := {}
		for f in sy.features:
			if not f.has("pos") or int(had.get(f.kind, 0)) >= 2:
				continue
			had[f.kind] = int(had.get(f.kind, 0)) + 1
			var fp: Vector3 = Gen.feature_pos(f, 0.0)
			spots.append(["%s" % f.kind, fp + (gate - fp).normalized() * maxf(float(f.get("radius", 0.0)) * 1.2, 400.0), fp])
		spots.append_array(_by_stones(g, sy))
		var best := -1
		var top: Array = []
		var line := ""
		for spot in spots:
			if at_only != "" and not Array(at_only.split(",")).any(func(q): return str(spot[0]).begins_with(q)):
				continue
			g.place(s, int(sy.id), sy.offset + spot[1])
			for i in SETTLE:   # only the last few are drawn
				RenderingServer.render_loop_enabled = i >= SETTLE - 4
				_hold(g, s, sy, spot[1], spot[2])
				await get_tree().process_frame
			if _looks != "":
				await _look("%s_%s_%d" % [sy.type, spot[0], spots.find(spot)])
			var art: Array = _art(g, sy)
			var lay: Array = art.map(func(m): return m.layers)
			await RenderingServer.frame_post_draw
			var with := _draws()
			for m in art:
				m.layers = 0
			_hold(g, s, sy, spot[1], spot[2])
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var bare := _draws()
			for i in art.size():
				if is_instance_valid(art[i]):
					art[i].layers = lay[i]
			var d := with - bare
			line += " %s=%d/%dk" % [spot[0], d.x, d.y / 1000]
			if d.y > best:
				best = d.y
				top = [spot[0], _pieces(art)]
			if not is_instance_valid(s) or not s.alive:
				line += "(ship lost)"
				break
		print("SYSTEM COUNTS %s %s%s" % [["low", "medium", "high"][Quality.level], sy.type, line])
		if not top.is_empty():
			print("SYSTEM PIECES %s %s: %s" % [sy.type, top[0], "; ".join(top[1])])


func _art(g: Node, sy: Dictionary) -> Array:
	var art: Array = []
	for root in [g._roots[int(sy.id)], g._rock_roots[int(sy.id)]]:
		art.append_array(root.find_children("*", "GeometryInstance3D", true, false))
	return art


## What the main view draws of these, by look: triangles, pieces, and how many
## pixels across (on 1280x720) the smallest, middle and largest piece is.
func _pieces(art: Array) -> Array:
	var cam: Camera3D = PhenomenaArt.main_view(self).get("cam")
	if cam == null:
		cam = get_viewport().get_camera_3d()
	var planes := cam.get_frustum()
	var sets := {}
	for m in art:
		if not is_instance_valid(m) or not m.is_visible_in_tree():
			continue
		var box: AABB = m.global_transform * m.get_aabb()
		var mid := box.get_center()
		var far := cam.global_position.distance_to(mid)
		if m.visibility_range_end > 0.0 and far > m.visibility_range_end or far < m.visibility_range_begin:
			continue
		if planes.any(func(p: Plane) -> bool: return p.distance_to(box.get_support(-p.normal)) > 0.0):
			continue
		var mesh: Mesh = m.mesh if m is MeshInstance3D else null
		var n := 1
		if m is MultiMeshInstance3D and m.multimesh:
			mesh = m.multimesh.mesh
			n = m.multimesh.visible_instance_count if m.multimesh.visible_instance_count >= 0 else m.multimesh.instance_count
		elif m is CPUParticles3D or m is GPUParticles3D:
			mesh = m.mesh if m is CPUParticles3D else m.draw_pass_1
			n = m.amount
		if mesh == null:
			continue
		var tri := 0
		for q in mesh.get_surface_count():
			tri += RenderingServer.mesh_get_surface(mesh.get_rid(), q).get("index_count", mesh.surface_get_array_len(q) if mesh is ArrayMesh else 0) / 3
		var mat: Material = m.material_override if m.material_override else mesh.surface_get_material(0)
		var key: String = "%s %s" % [m.get_class().replace("Instance3D", ""), str(m.name).rstrip("0123456789@") if not str(m.name).begins_with("@") else mesh.get_class()]
		if mat is ShaderMaterial and mat.shader:
			key += " " + mat.shader.resource_path.get_file().get_basename()
		if not sets.has(key):
			sets[key] = [0, 0, [], 0]
		var e: Array = sets[key]
		e[0] += tri * n
		e[1] += 1
		e[3] += n
		e[2].append(720.0 * box.size.length() / maxf(2.0 * far * tan(deg_to_rad(cam.fov) * 0.5), 0.001))
	var keys := sets.keys()
	keys.sort_custom(func(x, y): return sets[x][0] > sets[y][0])
	return keys.slice(0, 9).map(func(k):
		var e: Array = sets[k]
		e[2].sort()
		return "%s %dk in %d (x%d) px %.1f/%.0f/%.0f" % [k, e[0] / 1000, e[1], e[3], e[2][0], e[2][e[2].size() / 2], e[2][-1]])


## Close beside a stone: of a belt, of a field, of the giant asteroid.
func _by_stones(g: Node, sy: Dictionary) -> Array:
	var out: Array = []
	for f in sy.features:
		if BeltField.is_wall(f):
			var mid: Vector3 = (sy.jumps.values()[0] as Vector3).normalized().rotated(Vector3.UP, 0.6) * float(f.get("mid", f.radius))
			for b in g.belts.near(int(sy.id), mid, 4000.0).slice(0, 2):
				out.append(["stone_belt", b[0] + Vector3(0.3, 0.2, 1.0).normalized() * (float(b[1]) * 1.6 + 45.0), b[0]])
			break
	for n: Node3D in g._roots[int(sy.id)].find_children("StoneRanks", "Node3D", true, false):
		if n._where.is_empty() or n._of.get_parent() is BeltBoulders:
			continue
		var i: int = n._where.size() / 3
		var at: Vector3 = g._roots[int(sy.id)].to_local(n.global_transform * n._where[i])
		out.append(["stone_%s" % n._of.name.replace("@", ""), at + Vector3(0.3, 0.2, 1.0).normalized() * (n._size[i] * 1.6 + 45.0), at])
		if out.size() > 6:
			break
	return out


## Whose _process runs in systems nobody looks at?
func _idle(g: Node) -> void:
	var by := {}
	for root in g._roots + g._rock_roots:
		if root.visible:
			continue
		for n in root.find_children("*", "", true, false):
			if n.is_processing() and n.get_script():
				var k: String = n.get_script().resource_path.get_file()
				by[k] = by.get(k, 0) + 1
	print("SYSTEM IDLE ", by)


## --system-cost-unseen with --system-cost-look: every kind of piece that is
## drawn here, what it takes, and how many pixels change without it.
func _unseen(name_: String) -> void:
	var sets := {}
	for m: GeometryInstance3D in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		if not m.is_visible_in_tree() or m.layers == 0:
			continue
		var mat: Material = m.material_override
		if mat == null and m is MeshInstance3D and m.mesh and m.mesh.get_surface_count() > 0:
			mat = m.get_active_material(0)
		var key := "plain"
		if mat is ShaderMaterial and mat.shader:
			key = mat.shader.resource_path.get_file().get_basename() if mat.shader.resource_path != "" else "code:" + str(m.get_parent().name).rstrip("0123456789")
		if not sets.has(key):
			sets[key] = []
		sets[key].append([m, m.layers])
	var told := []
	sets["(nothing)"] = []   # what the picture does by itself
	for key: String in sets:
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var pic := get_viewport().get_texture().get_image().get_data()
		var took: Array = [[], []]
		var n := [0, 0]
		for turn in 3:
			for on in 2:
				for e: Array in sets[key]:
					e[0].layers = e[1] if on == 1 else 0
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				var t := Time.get_ticks_usec()
				await RenderingServer.frame_post_draw
				took[on].append((Time.get_ticks_usec() - t) / 1000.0)
				if turn == 0 and on == 0:
					var b := get_viewport().get_texture().get_image().get_data()
					var wide := b.size() / (1280 * 720)
					for i in range(0, b.size(), wide):
						var d := maxi(maxi(absi(pic[i] - b[i]), absi(pic[i + 1] - b[i + 1])), absi(pic[i + 2] - b[i + 2]))
						n[0] += int(d > 0)
						n[1] += int(d > 3)
		took[0].sort()
		took[1].sort()
		told.append([took[1][1] - took[0][1], key, sets[key].size(), n[0], n[1]])
	told.sort_custom(func(x, y): return x[0] > y[0])
	for q: Array in told:
		if q[1] == "(nothing)":
			told.erase(q)
			told.push_front(q)
			break
	var fog: NebulaFog = NebulaFog._owner if is_instance_valid(NebulaFog._owner) else null
	print("SYSTEM FOG %s sight=%s k=%s closed=%s" % ([name_, fog.sight, fog.k, Engine.get_process_frames() <= NebulaFog._walled_until] if fog else [name_, "-", "-", "-"]))
	print("SYSTEM UNSEEN %s %s: %s" % [["low", "medium", "high"][Quality.level], name_, "; ".join(told.slice(0, 14).map(func(q): return "%s %d ms (%d) %d px, %d over 3" % [q[1], q[0], q[2], q[3], q[4]]))])
