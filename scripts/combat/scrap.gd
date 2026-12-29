class_name Scrap
extends RefCounted
## A ship whose reactor is gone falls into two dark pieces that drift apart
## (specs/capture-a-step3.md, passed by vision 23 Dec). They are bodies: what
## looks apart is apart, for shots, ships, pods and people outside. Each piece
## is an economy wreck holding the material of its own parts.
## The host tells everyone the start; every peer runs the same maths from
## there (arena.scraps), so nothing else is synced. Late joiners ask for it.

const APART := 1.25        # m/s, each piece away from the middle (2.5 between them)
const SETTLE := 0.12       # 1/s, how slowly that dies down
const SPIN := 0.09         # rad/s at the start
const TURN := 0.012        # rad/s it keeps
const LEAST := 6           # parts; a smaller ship leaves one wreck as before
const MAX_PAIRS := 6       # one more: the oldest pair goes (no economy: nobody mines them)
const LIFE := 90.0         # s without an economy
const FADE := 5.0
const IN_FIRE := 1.8       # s after the blast without its pale edge and its name: the fire is the picture
const SHOVE := 8.0         # m/s, how hard a piece pushes what it overlaps


## Does this ship, blowing up now, leave two pieces?
static func falls_apart(arena: Node, s: Node) -> bool:
	if s.design.get("base", false) or s.has_meta("lab_crew") or s.has_meta("tutorial_ship") or s.get_meta("erased", false):
		return false
	if arena.tutorial and not arena.tutorial.free_play and not s.has_meta("lesson_scrap"):   # THRESHER is about the pieces
		return false
	if s.has_meta("heat_t") and arena._time - float(s.get_meta("heat_t")) < Economy.BURN_WINDOW:
		return false   # burned up in a star
	var gs := HulkLook.groups(s)
	return gs.size() == 2 and gs[0].size() + gs[1].size() >= LEAST


## Host. wid = the economy's wreck of the whole ship, -1 without an economy.
static func start(arena: Node, s: Node, wid: int) -> void:
	var gs := HulkLook.groups(s)
	var mids := []
	for g: PackedInt32Array in gs:
		var m := Vector3.ZERO
		for i in g:
			m += s.cell_pos(i)
		mids.append(m / g.size())
	var apart: Vector3 = (s.global_basis * (mids[1] - mids[0])).normalized()
	var wids := [-1, -1]
	if wid >= 0:
		wids = [wid, arena.economy.split_wreck(wid, s, gs)]
	var design: Dictionary = s.design.duplicate()
	design.cells = []
	for i in s.types.size():
		var c: Array = s.design.cells[i].duplicate() if i < s.design.cells.size() else [s.types[i], s.cells[i].x, s.cells[i].y, s.cells[i].z, "", s.facing_of[i]]
		while c.size() < 8:
			c.append("" if c.size() < 6 else (0 if c.size() == 6 else false))
		c[7] = s.ghost[i] == 1
		design.cells.append(c)
	var dead := PackedInt32Array()
	for i in s.types.size():
		if s.hp[i] <= 0.0:
			dead.append(i)
	var spin := []
	for k in 2:
		# Mostly round the line between them: a long piece never swings back
		# into the gap.
		var off := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * 0.35
		spin.append((apart * (1.0 if k == 0 else -1.0) + off).normalized() * SPIN * randf_range(0.7, 1.2))
	arena._scrap_apart.rpc({"ship": s.ship_id, "design_name": s.design_name, "design": design, "team": s.team, "dead": dead,
		"xf": s.global_transform, "vel": s.velocity, "apart": apart, "groups": gs, "mids": mids, "spin": spin,
		"wids": wids, "lead": ArtFx.chain_time(s.types.size()), "t": -ArtFx.chain_time(s.types.size()), "sys": s.system})


## Every peer: the two pieces, from the message of start().
static func add(arena: Node, d: Dictionary) -> void:
	var ship: Node = arena.ships.get(d.ship)
	var stand_in: Node = null
	if ship == null or not is_instance_valid(ship):
		stand_in = load("res://scripts/combat/combat_ship.gd").new()
		stand_in.setup({"id": -int(d.ship), "team": d.team, "design": d.design_name, "design_data": d.design, "pos": Vector3.ZERO})
		for i in d.dead:
			stand_in.hp[i] = 0.0
		if DisplayServer.get_name() != "headless":
			stand_in.process_mode = Node.PROCESS_MODE_DISABLED
			arena._fx_root.add_child(stand_in)
			for i in d.dead:
				stand_in._paint(i)
		ship = stand_in
	for k in 2:
		var g: PackedInt32Array = d.groups[k]
		var p := {"wid": int(d.wids[k]), "ship": int(d.ship), "p0": d.xf * d.mids[k] + d.vel * d.lead, "b0": (d.xf as Transform3D).basis, "vel": d.vel,
			"sep": d.apart * (APART if k == 1 else -APART), "spin": d.spin[k], "t": float(d.t), "sys": int(d.sys), "balls": _balls(ship, g, d.mids[k]),
			"r": 0.0, "world": [], "node": null, "data": d}
		for b in p.balls:
			p.r = maxf(p.r, b[0].length() + b[1])
			p.world.append([Vector3.ZERO, b[1]])
		if DisplayServer.get_name() != "headless":
			p.node = _picture(arena, ship, g, d.mids[k], p, k == 0)
		arena.scraps.append(p)
		_place(arena, p)
	if stand_in:
		if stand_in.is_inside_tree():
			stand_in.queue_free()
		else:
			stand_in.free()
	while arena.scraps.size() > MAX_PAIRS * 2:
		if arena.scraps[0].wid >= 0:
			break   # the economy ends those
		drop(arena, arena.scraps[0])


## Where a piece is t seconds after the final blast (t < 0: before it).
static func pose(p: Dictionary) -> Transform3D:
	var t: float = maxf(0.0, p.t)
	if p.t < 0.0:
		return Transform3D(p.b0, p.p0 + p.vel * p.t)   # still one ship, cooking off
	var at := WreckChunk.drift_pos(p.p0, p.vel, t) + WreckChunk.drift_pos(Vector3.ZERO, p.sep, t, SETTLE)
	var turn: float = p.spin.length() * (1.0 - exp(-SETTLE * t)) / SETTLE + TURN * t
	return Transform3D(Basis(p.spin.normalized(), turn) * p.b0, at)


## Every peer, every physics tick.
static func step(arena: Node, delta: float) -> void:
	for p in arena.scraps.duplicate():
		p.t += delta
		if p.wid < 0 and p.t > LIFE:
			drop(arena, p)
			continue
		_place(arena, p)


static func _place(arena: Node, p: Dictionary) -> void:
	var xf := pose(p)
	p["at"] = xf.origin
	for i in p.balls.size():
		p.world[i][0] = xf * p.balls[i][0]
	if p.wid >= 0 and arena.economy and arena.economy.wrecks.has(p.wid):
		arena.economy.wrecks[p.wid].pos = xf.origin
	if p.node and is_instance_valid(p.node):
		p.node.global_transform = xf
		if p.wid < 0 and p.t > LIFE - FADE:
			p.node.scale = Vector3.ONE * maxf(0.05, (LIFE - p.t) / FADE)
		p.node.visible = p.t >= 0.0 and arena.in_view_system(p.sys)
		var edge := p.node.get_node_or_null("StarEdge") as Node3D
		if edge:
			edge.visible = p.t >= IN_FIRE
		_cool(p)


## The bodies near a point, as arena.rocks_near lists rocks: [centre, radius].
static func near(arena: Node, pos: Vector3, sys: int, reach := 1000.0) -> Array:
	var out := []
	for p in arena.scraps:
		if p.t >= 0.0 and (sys < 0 or p.sys < 0 or p.sys == sys) and pos.distance_to(p.at) < reach + p.r:
			out.append_array(p.world)
	return out


## Is this entry of rocks_near one of ours?
static func owns(arena: Node, rock: Array) -> bool:
	for p in arena.scraps:
		for w in p.world:
			if is_same(w, rock):
				return true
	return false


## Someone in a suit floats against a piece, never through it.
static func hold_off(arena: Node, at: Vector3, sys: int) -> Vector3:
	for b in near(arena, at, sys, 5.0):
		var off: Vector3 = at - b[0]
		var need: float = b[1] + 0.4
		if off.length() < need:
			at = b[0] + (off.normalized() if off.length() > 0.01 else Vector3.UP) * need
	return at


## Mined out, or its time is over.
static func drop(arena: Node, p: Dictionary) -> void:
	arena.scraps.erase(p)
	if p.node and is_instance_valid(p.node):
		p.node.queue_free()


static func drop_wreck(arena: Node, wid: int) -> void:
	for p in arena.scraps.duplicate():
		if p.wid == wid:
			drop(arena, p)


## Host: what is still about, for somebody who joined later.
static func about(arena: Node) -> Array:
	var out := []
	var seen := {}
	for p in arena.scraps:
		if not seen.has(p.ship):
			seen[p.ship] = true
			var d: Dictionary = p.data.duplicate()
			d.t = p.t
			d["left"] = arena.scraps.filter(func(o): return o.ship == p.ship).map(func(o): return o.wid)
			out.append(d)
	return out


## Spheres that fill the piece, from blocks of two or three squares.
static func _balls(s: Node, g: PackedInt32Array, mid: Vector3) -> Array:
	var step := 2.0 if g.size() <= 40 else 3.0
	var blocks := {}
	for i in g:
		for c: Vector3i in s.cells_of(i):
			var k := Vector3i((Vector3(c) / step).floor())
			if not blocks.has(k):
				blocks[k] = []
			blocks[k].append(Vector3(c) * Unit.CELL)
	var out := []
	for k in blocks:
		var m := Vector3.ZERO
		for c in blocks[k]:
			m += c
		m /= blocks[k].size()
		var r := 0.0
		for c in blocks[k]:
			r = maxf(r, m.distance_to(c))
		out.append([m - mid, r + Unit.CELL * 0.7])   # to the corner: no seams between blocks
	return out


## Out of the blast the pieces come as dark and hot as the hull burned, and pale
## as they cool: turning pale at once was a flash and looked like a new ship.
static func _cool(p: Dictionary) -> void:
	if not p.has("hot"):
		return
	var k := smoothstep(0.0, IN_FIRE, p.t)
	for h in p.hot:
		var m: StandardMaterial3D = h[1]
		m.albedo_color = Color(BURNT.lerp(h[2].albedo_color, k), h[2].albedo_color.a)
		m.emission = EMBER.lerp(h[2].emission, k)
		if k >= 1.0 and is_instance_valid(h[0]):
			h[0].material_override = h[2]
	if k >= 1.0:
		p.erase("hot")


const BURNT := Color(0.07, 0.06, 0.055)
const EMBER := Color(0.1, 0.035, 0.01)


static func _picture(arena: Node, s: Node, g: PackedInt32Array, mid: Vector3, p: Dictionary, named: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Scrap"
	arena._fx_root.add_child(root)
	for i in g:
		var c: Node3D = s._meshes[i].duplicate()
		c.position = s.cell_pos(i) - mid
		c.visible = true
		root.add_child(c)
		HulkLook.char_all(c)
	_melt(root)
	if p.t < IN_FIRE:
		p["hot"] = []
		for c in root.get_children():
			if c is MeshInstance3D and c.material_override is StandardMaterial3D:
				var own: StandardMaterial3D = c.material_override.duplicate()
				p.hot.append([c, own, c.material_override])
				c.material_override = own
	root.add_child(FarHull.piece(s, g, mid, p.r))
	root.add_child(FarHull.edge(s, g, mid, true))
	if named:
		var tag: Label3D = load("res://scripts/economy/econ_view.gd").wreck_tag(p.r)
		tag.text = "SCRAP  " + s.display_name()
		if arena.galaxy == null:   # there the declutter sizes and places it
			tag.fixed_size = true
			tag.pixel_size = 0.0006
			tag.no_depth_test = true
			tag.outline_size = 14
			tag.render_priority = 22
			tag.outline_render_priority = 21
			tag.position = Vector3.ZERO
			tag.set_script(preload("res://scripts/combat/scrap_tag.gd"))   # clear of the target's bracket and the panels
			tag.arena = arena
			tag.piece = p
			for c in root.get_children():
				if c is MeshInstance3D and c.mesh:
					var box: AABB = c.transform * c.mesh.get_aabb()
					tag.hull = tag.hull.merge(box) if tag.hull.has_volume() else box
		root.add_child(tag)
	if p.wid >= 0 and arena.economy and arena.economy.view:
		arena.economy.view.adopt_wreck(p.wid, root)
	return root


## A dead piece never changes: its hundreds of part models become one mesh per
## material (a pair would cost more to draw than the living ship did).
static func _melt(root: Node3D) -> void:
	var by := {}      # [material, vertex format, detail range] -> SurfaceTool
	var models := root.get_children()
	for c in models:
		_gather(c, Transform3D.IDENTITY, by)
	for k in by:
		var mi := MeshInstance3D.new()
		mi.mesh = by[k].commit()
		mi.material_override = _ashen(k[0])
		if k[2] > 0.0:
			mi.visibility_range_end = k[2]
		root.add_child(mi)
	for c in models:
		root.remove_child(c)
		c.free()


## The same soot, lighter: a dark ship says "wreck", a dark rock in your way
## says nothing (vision: what is solid must be seen).
static func _ashen(m: Material) -> Material:
	if not m is StandardMaterial3D:
		return m
	if not _ash.has(m):
		var a: StandardMaterial3D = m.duplicate()
		a.albedo_color = m.albedo_color.lerp(FarHull.ASH, 0.75)
		a.emission_enabled = true
		a.emission = FarHull.ASH_LIGHT
		a.emission_energy_multiplier = 1.0
		_ash[m] = a
	return _ash[m]


static var _ash := {}


static func _gather(n: Node, xf: Transform3D, by: Dictionary) -> void:
	if n is Node3D:
		if not n.visible:
			return
		xf = xf * n.transform
	if n is MeshInstance3D and n.mesh:
		for i in n.mesh.get_surface_count():
			var mat: Material = n.material_override if n.material_override else n.get_active_material(i)
			var k := [mat, n.mesh.surface_get_format(i) if n.mesh is ArrayMesh else 0, n.visibility_range_end]
			if not by.has(k):
				by[k] = SurfaceTool.new()
			by[k].append_from(n.mesh, i, xf)
	for c in n.get_children():
		_gather(c, xf, by)
