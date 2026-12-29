class_name BrokenHull
## A derelict find (specs/finds-look-plan.md, passed by vision 29 Dec): the
## plating and machines of a real ship, broken in two across its length. A few
## metres apart, a little askew, burnt where it tore. From afar its outline
## says "half a ship", not gravel.
## Two draw calls a half, however large the ship was.

const CELL := 2.0
const TORN := 0.16      # of the length that is simply gone
const APART := 0.5      # cells the halves have drifted
const BENT := 0.42       # rad each half is turned up or down
const MODELS := 8       # parts drawn as themselves
const GONE := 0.12      # of the other parts, here and there


## Stands in for the ship Art and HullSkin ask about their parts.
class Plan extends Node:
	var types: Array = []
	var facing_of: Array = []
	var cells: Array = []
	var seat_of: Array = []

	func cell_pos(i: int) -> Vector3:   # a gun with no side of its own looks outward (Gunnery.gun_dir)
		return Vector3(cells[i]) * CELL


## Which parts are left, in which half, and how the halves lie. By the seed alone,
## so the bodies ships run into (FindBody) are where the picture is, on a host
## without a screen too.
static func layout(design: String, seed: int) -> Dictionary:
	var d: Dictionary = DesignLib.get_design(design)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for e: Array in d.cells:
		var at := Vector3(e[1], e[2], e[3])
		lo = lo.min(at)
		hi = hi.max(at)
	var ax := 2 if hi.z - lo.z >= hi.x - lo.x else 0
	var long: float = hi[ax] - lo[ax] + 1.0
	var tear: float = lerpf(lo[ax], hi[ax], rng.randf_range(0.42, 0.58))
	var middle := (lo + hi) * 0.5
	var plan := Plan.new()
	var owner := {}
	var side := []      # 0 / 1 = which half, by part
	var sizes := []
	var entries := []
	for e: Array in d.cells:
		var at := Vector3(e[1], e[2], e[3])
		var across: float = at.x if ax == 2 else at.z
		var off: float = at[ax] - tear + sin(across * 1.9 + at.y * 2.3) * 0.8   # ragged, no saw's cut
		if absf(off) < long * TORN * 0.5 or rng.randf() < GONE:
			continue
		var n := side.size()
		side.append(0 if off < 0.0 else 1)
		plan.types.append(e[0])
		entries.append(e)
		plan.cells.append(Vector3i(at))
		plan.facing_of.append(e[5] if e.size() > 5 else "")
		plan.seat_of.append(e[4] if e.size() > 4 else "")
		sizes.append(DesignLib.footprint(e[0], e[6] if e.size() > 6 else 0))
		for p: Vector3i in DesignLib.covered(e):
			owner[p] = n
	var poses := []
	for half in 2:
		var way := Vector3.ZERO
		way[ax] = -1.0 if half == 0 else 1.0
		var at := way * CELL * APART + Vector3(0, rng.randf_range(-0.8, 0.8), 0)
		# Its back is broken: the halves stand at an angle, seen from any side.
		var turn := Vector3.ZERO
		turn[2 - ax] = (BENT if half == 0 else -BENT) * (1.0 if ax == 2 else -1.0)
		turn.y = (BENT if half == 0 else -BENT) * 0.6
		turn[ax] = rng.randf_range(-0.35, 0.35)
		poses.append(Transform3D(Basis.from_euler(turn), at))
	return {"plan": plan, "owner": owner, "side": side, "sizes": sizes, "entries": entries, "ax": ax, "long": long, "tear": tear, "middle": middle, "poses": poses}


## [{at, parts, balls: [[centre, radius], ...]}, ...] of a layout, which it uses up:
## spheres round blocks of two squares, as Scrap has them.
static func halves(l: Dictionary) -> Array:
	var out := []
	for half in 2:
		var blocks := {}
		for p: Vector3i in l.owner:
			if l.side[l.owner[p]] == half:
				var k := Vector3i((Vector3(p) / 2.0).floor())
				if not blocks.has(k):
					blocks[k] = []
				blocks[k].append((Vector3(p) - l.middle) * CELL)
		var balls := []
		for k: Vector3i in blocks:
			var m := Vector3.ZERO
			for c: Vector3 in blocks[k]:
				m += c
			m /= blocks[k].size()
			var r := 0.0
			for c: Vector3 in blocks[k]:
				r = maxf(r, m.distance_to(c))
			balls.append([m, r + CELL * 0.5])
		if not balls.is_empty():
			out.append({"at": l.poses[half], "parts": l.side.count(half), "balls": balls})
	l.plan.free()
	return out


static func make(design: String, seed: int) -> Node3D:
	var root := Node3D.new()
	root.name = "BrokenHull"
	var l := layout(design, seed)
	var plan: Plan = l.plan
	var owner: Dictionary = l.owner
	var side: Array = l.side
	var sizes: Array = l.sizes
	var entries: Array = l.entries
	var ax: int = l.ax
	var long: float = l.long
	var tear: float = l.tear
	var middle: Vector3 = l.middle
	var models := 0
	for half in 2:
		var sound := SurfaceTool.new()
		var burnt := SurfaceTool.new()
		for st: SurfaceTool in [sound, burnt]:
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var had := [false, false]
		for i in side.size():
			if side[i] != half:
				continue
			var at := Vector3(plan.cells[i])
			var by_tear: bool = absf(at[ax] - tear) < long * TORN * 0.5 + 1.3
			# What sticks out keeps its own model (engines, guns, a few);
			# the rest is plating, which is all one sees of it: a tenth of the faces.
			var mask := HullSkin.mask_at(plan.cells[i], owner, func(o: int) -> String: return plan.types[o])
			var fam := Defs.family(plan.types[i])
			if not (fam == "thruster" or Defs.WEAPONS.has(plan.types[i])) or models >= MODELS:
				for p: Vector3i in DesignLib.covered(entries[i]):
					var bits := HullSkin.mask_at(p, owner, func(_o: int) -> String: return "hull")
					for mesh: Mesh in HullSkin.meshes("hull", bits, 0):
						if mesh != null and mesh.get_surface_count() > 0:
							(burnt if by_tear else sound).append_from(mesh, 0, Transform3D(Basis.from_scale(Vector3.ONE * CELL), (Vector3(p) - middle) * CELL))
				had[int(by_tear)] = true
				continue
			models += 1
			var part: Dictionary = Art.make_part(plan.types[i], Art.BARE, StandardMaterial3D.new(), Art.part_facing(plan, i), sizes[i], false, mask, 0)
			for k: String in ["wreck", "glow"]:
				if part.get(k):
					part[k].free()
			var place := Vector3.ZERO
			var covers: Array = owner.keys().filter(func(p: Vector3i) -> bool: return owner[p] == i)
			for p: Vector3i in covers:
				place += Vector3(p)
			place = (place / covers.size() if not covers.is_empty() else at) - middle
			_pour(burnt if by_tear else sound, part.root, Transform3D(Basis.from_scale(Vector3.ONE * CELL), place * CELL))
			had[int(by_tear)] = true
			part.root.free()
		var h := Node3D.new()
		h.transform = l.poses[half]
		root.add_child(h)
		for k in 2:
			if had[k]:
				var mi := MeshInstance3D.new()
				var st: SurfaceTool = burnt if k == 1 else sound
				st.index()   # corners shared: a third of the work
				mi.mesh = st.commit()
				mi.material_override = HulkLook._char_mat(1) if k == 1 else _metal()
				h.add_child(mi)
	plan.free()
	return root


## Old bare metal: paler than a fresh wreck, or it is lost before the dark sky.
static var _bare: StandardMaterial3D
static func _metal() -> StandardMaterial3D:
	if _bare == null:
		_bare = StandardMaterial3D.new()
		_bare.vertex_color_use_as_albedo = true
		_bare.albedo_color = Color(0.66, 0.67, 0.69)
		_bare.roughness = 0.6
		_bare.metallic = 0.2
		_bare.cull_mode = BaseMaterial3D.CULL_DISABLED   # one sees into it where it tore
		_bare.emission_enabled = true
		_bare.emission = Color("d8d4c8")
		_bare.emission_energy_multiplier = 0.05
		Art.weather(_bare)
	return _bare


static func _pour(st: SurfaceTool, n: Node, tr: Transform3D) -> void:
	if n is Node3D and not (n as Node3D).visible:
		return
	var here := tr * (n as Node3D).transform if n is Node3D else tr
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null and not n.is_in_group("round_aboard"):
		var m := (n as MeshInstance3D).mesh
		for s in m.get_surface_count():
			st.append_from(m, s, here)
	for c in n.get_children():
		_pour(st, c, here)
