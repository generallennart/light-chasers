class_name PartBevel
## Slopes the outer edges of a machine's block, as HullSkin slopes the
## plating's: whatever of its models reaches past a 45 degree cut along an edge
## of its box is laid down onto that cut. Nothing is added and nothing grows, so
## a part stays inside the cells it fills. Works on any part model, so ships
## that players drew get it too.

const WIDE := HullSkin.BEVEL
const LAYER := 0.05      # how much of its height over the cut a piece keeps: panels stay above what lies under them
const THIN := 0.2        # cells: a piece narrower than this both ways is a post or a rail and stays whole
const RIM := 0.12        # cells from the side: what stands there tells how high the box is


const WHOLE := ["hull", "armor", "wedge", "nose", "strange_round"]   # skinned by HullSkin, sloped already, or no block
const BAKED := "res://assets/models/parts_sloped/"   # made by tools/bake_slopes.gd


## The models of a part `type` (`model` = its file's name) with their edges cut.
## Baked beforehand: the cut takes some 10 ms a part, a pause in a fight.
static func slope(type: String, model: String, ms: Dictionary) -> void:
	if model in WHOLE:
		return
	var file := BAKED + type + ".res"
	var cutm: Array
	if ResourceLoader.exists(file):
		cutm = (load(file) as Resource).get_meta("ms")
	else:
		cutm = made(type, model, ms)
	ms.body = cutm[0]
	ms.metal = cutm[1]
	ms.glow = cutm[2]


static func made(type: String, model: String, ms: Dictionary) -> Array:
	var nat := Art.native(model)
	var size: Vector3i = Defs.MODULES.get(type.trim_suffix("_r"), {}).get("size", nat)
	return cut([ms.body, ms.metal, ms.glow], nat, Vector3(size) / Vector3(nat))


## The meshes [m, ...] of one part, cut together. `cells` = its model's size,
## `stretch` = how much the ship pulls it out to its own: the cut is as much
## narrower in the model, so that every edge on a ship is equally wide.
static func cut(ms: Array, cells: Vector3i, stretch := Vector3.ONE) -> Array:
	var half := Vector3(cells) * 0.5
	var lo := Vector3.INF
	var hi := -Vector3.INF
	var all: Array = []
	for m: Mesh in ms:
		var tris: Array = []
		if m:
			for s in m.get_surface_count():
				tris.append(_read(m, s))
				for p: Vector3 in tris[-1][0]:
					lo = lo.min(p)
					hi = hi.max(p)
		all.append(tris)
	lo = lo.max(-half)
	hi = hi.min(half)
	# The box's own roof, not the mast on it.
	var roof := lo.y
	for tris: Array in all:
		for t: Array in tris:
			for p: Vector3 in t[0]:
				if minf(minf(hi.x - p.x, p.x - lo.x), minf(hi.z - p.z, p.z - lo.z)) < RIM:
					roof = maxf(roof, p.y)
	hi.y = minf(roof, hi.y)
	# Only a closed roof gets sloped edges: a gun's tray or an open frame would
	# lose its lip.
	var flat := 0.0
	for tris: Array in all:
		for t: Array in tris:
			for k in range(0, t[0].size(), 3):
				if t[1][k].y > 0.9 and t[0][k].y > hi.y - 0.09 and t[0][k].y < hi.y + 0.01:
					flat += (t[0][k + 1] - t[0][k]).cross(t[0][k + 2] - t[0][k]).length() * 0.5
	var closed := flat > 0.75 * (hi.x - lo.x) * (hi.z - lo.z)
	var planes: Array = []
	for e in HullSkin.EDGES:
		if e.has(2) and not closed:
			continue
		var a := Vector3(HullSkin.DIRS[e[0]])
		var b := Vector3(HullSkin.DIRS[e[1]])
		var at := func(d: Vector3) -> float: return hi.dot(d) if d.x + d.y + d.z > 0.0 else lo.dot(d)
		var wa := WIDE / absf(a.dot(stretch))
		var wb := WIDE / absf(b.dot(stretch))
		var n := (a / wa + b / wb).normalized()
		# through the point wa inside side a on side b
		planes.append(Plane(n, a * (at.call(a) - wa) + b * at.call(b)))
	var out: Array = []
	for k in ms.size():
		if ms[k] == null:
			out.append(null)
			continue
		var am := ArrayMesh.new()
		for t: Array in all[k]:
			_write(am, _cut(t, planes, hi.y))
		out.append(am)
	return out


static func _read(m: Mesh, s: int) -> Array:
	var arr := m.surface_get_arrays(s)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var c = arr[Mesh.ARRAY_COLOR]
	var ix = arr[Mesh.ARRAY_INDEX]
	var count: int = ix.size() if ix != null and ix.size() > 0 else v.size()
	var pv := PackedVector3Array()
	var pn := PackedVector3Array()
	var pc := PackedColorArray()
	pv.resize(count)
	pn.resize(count)
	pc.resize(count)
	for k in count:
		var i: int = ix[k] if ix != null and ix.size() > 0 else k
		pv[k] = v[i]
		pn[k] = n[i]
		pc[k] = c[i] if c != null and c.size() > 0 else Color.WHITE
	return [pv, pn, pc, _posts(pv)]


## 1 for every triangle of a thin piece. A piece = triangles that share corners.
static func _posts(v: PackedVector3Array) -> PackedByteArray:
	var id := {}
	var up: Array[int] = []
	var box: Array[AABB] = []
	var root := func(k: int) -> int:
		while up[k] != k:
			up[k] = up[up[k]]
			k = up[k]
		return k
	var own := PackedInt32Array()
	for k in range(0, v.size(), 3):
		var first := -1
		for j in 3:
			var key := Vector3i((v[k + j] * 500.0).round())
			if not id.has(key):
				id[key] = up.size()
				up.append(up.size())
				box.append(AABB(v[k + j], Vector3.ZERO))
			var g: int = root.call(id[key])
			if first < 0:
				first = g
			elif g != first:
				up[g] = first
				box[first] = box[first].merge(box[g])
		own.append(first)
	var out := PackedByteArray()
	for g in own:
		var size := box[root.call(g)].size
		out.append(1 if size.x < THIN and size.z < THIN else 0)
	return out


static func _write(am: ArrayMesh, t: Array) -> void:
	if t[0].is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = t[0]
	arr[Mesh.ARRAY_NORMAL] = t[1]
	arr[Mesh.ARRAY_COLOR] = t[2]
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.index()      # shared corners: a good deal fewer to turn and light
	st.commit(am)


static func _cut(t: Array, planes: Array, roof: float) -> Array:
	for pl: Plane in planes:
		var v: PackedVector3Array = t[0]
		var n: PackedVector3Array = t[1]
		var c: PackedColorArray = t[2]
		var ov := PackedVector3Array()
		var on := PackedVector3Array()
		var oc := PackedColorArray()
		var op := PackedByteArray()
		for k in range(0, v.size(), 3):
			var d := [pl.distance_to(v[k]), pl.distance_to(v[k + 1]), pl.distance_to(v[k + 2])]
			var top := maxf(d[0], maxf(d[1], d[2]))
			# Clear of the cut, or on the roof (a mast, a gun): as it was.
			if top <= 1e-5 or t[3][k / 3] or (pl.normal.y > 0.1 and minf(v[k].y, minf(v[k + 1].y, v[k + 2].y)) > roof + 1e-4):
				for j in 3:
					ov.append(v[k + j]); on.append(n[k + j]); oc.append(c[k + j])
				op.append(t[3][k / 3])
				continue
			var inn: Array = []
			var beyond: Array = []
			for j in 3:
				var i := k + j
				var i2 := k + (j + 1) % 3
				var e: float = d[j]
				var f: float = d[(j + 1) % 3]
				(inn if e <= 0.0 else beyond).append([v[i], n[i], c[i], e])
				if (e <= 0.0) != (f <= 0.0):
					var w := e / (e - f)
					var mid := [v[i].lerp(v[i2], w), n[i].lerp(n[i2], w), c[i].lerp(c[i2], w), 0.0]
					inn.append(mid)
					beyond.append(mid)
			for j in range(1, inn.size() - 1):
				for q in [inn[0], inn[j], inn[j + 1]]:
					ov.append(q[0]); on.append(q[1]); oc.append(q[2])
				op.append(0)
			if n[k].dot(pl.normal) < 0.05:
				continue   # looks away from the cut: nothing to lay down
			for j in range(1, beyond.size() - 1):
				for q in [beyond[0], beyond[j], beyond[j + 1]]:
					ov.append(q[0] - pl.normal * q[3] * (1.0 - LAYER)); on.append(pl.normal); oc.append(q[2])
				op.append(0)
		t = [ov, on, oc, op]
	return t
