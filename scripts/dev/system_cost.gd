extends Node
## What a kind of system costs to draw: the same view with it and with nothing
## but sky and ship, turn by turn, so other work on the machine weighs on both.
## Spots: at a gate, near the centre, inside the biggest cloud or bank, in the
## belt. One line per system without a home (needs a screen):
## xvfb-run godot --path . --resolution 1280x720 --fixed-fps 20 -- --offline --galaxy \
##   --quality=low --pirates=0 --no-bot-teams --systems=5 --system-types=common,TYPE,TYPE,TYPE,common \
##   --system-cost=TYPE,TYPE,TYPE     (tools/system_cost.sh runs every kind)
## --system-cost-by names the dearest pieces at each spot.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const TURNS := 3
const SETTLE := 36   # frames after a move (20 a second): rocks come in, and thick fog needs 1.5 s to close and hide the clouds behind it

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
