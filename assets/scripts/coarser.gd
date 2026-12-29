class_name Coarser
## Coarser models of a mesh for far away. The renderer takes one only where its
## shape is off by less than a pixel (mesh LOD, it minds zoom and picture size),
## so a stone a pixel wide no longer costs its 310 triangles. The mesh itself
## stays as it is, corner for corner.
## The importer cannot do it for the rocks: every corner of theirs is a vertex of
## its own, for the shading by face, so no edge ever joins two faces.
## Not for a mesh whose shader moves its corners.

static var _done := {}   # mesh -> mesh with coarser ones
static var _ranks := {}  # mesh with coarser ones -> [[how far off, in its own metres, mesh], ...]


static func of(mesh: Mesh) -> Mesh:
	if DisplayServer.get_name() == "headless" or mesh == null or "--no-coarser" in OS.get_cmdline_user_args():
		return mesh
	if not _done.has(mesh):
		_done[mesh] = _build(mesh)
	return _done[mesh]


## The coarser ones as meshes of their own, finest first (StoneRanks).
static func ranks(mesh: Mesh) -> Array:
	return _ranks.get(mesh, [])


static func _build(mesh: Mesh) -> Mesh:
	var out := ArrayMesh.new()
	var apart: Array = []
	for q in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(q)
		if a[Mesh.ARRAY_INDEX] == null or a[Mesh.ARRAY_BONES] != null:
			return mesh
		var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var first := at.size()
		# One corner for each place, with the middle normal of the faces there.
		var known := {}
		var from := PackedInt32Array()
		var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL] if a[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var sum := PackedVector3Array()
		var one := PackedInt32Array()
		for i in first:
			var key := at[i].snapped(Vector3.ONE * 0.00001)
			if not known.has(key):
				known[key] = from.size()
				from.append(i)
				sum.append(Vector3.ZERO)
			one.append(known[key])
			if not normals.is_empty():
				sum[known[key]] += normals[i]
		var w := []
		w.resize(Mesh.ARRAY_MAX)
		var places := PackedVector3Array()
		var ups := PackedVector3Array()
		for k in from.size():
			places.append(at[from[k]])
			ups.append(sum[k].normalized() if sum[k].length() > 0.001 else (normals[from[k]] if not normals.is_empty() else Vector3.UP))
		var faces := PackedInt32Array()
		for i: int in a[Mesh.ARRAY_INDEX]:
			faces.append(one[i])
		w[Mesh.ARRAY_VERTEX] = places
		w[Mesh.ARRAY_NORMAL] = ups
		w[Mesh.ARRAY_INDEX] = faces
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, w)
		im.generate_lods(180.0, 180.0, [])
		var lods := {}
		for l in im.get_surface_lod_count(0):
			var idx := im.get_surface_lod_indices(0, l)
			for i in idx.size():
				idx[i] += first
			lods[im.get_surface_lod_size(0, l)] = idx
		if lods.is_empty():
			return mesh
		for kind in Mesh.ARRAY_MAX:
			if a[kind] == null or kind == Mesh.ARRAY_INDEX:
				continue
			var n: int = a[kind].size() / first
			for k in from.size():
				if kind == Mesh.ARRAY_VERTEX:
					a[kind].append(places[k])
				elif kind == Mesh.ARRAY_NORMAL:
					a[kind].append(ups[k])
				elif kind == Mesh.ARRAY_COLOR:
					a[kind].append(_middle(a[kind], one, k, first))
				else:
					for x in n:
						a[kind].append(a[kind][from[k] * n + x])
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], lods)
		out.surface_set_material(q, mesh.surface_get_material(q))
		if mesh.get_surface_count() == 1:
			for size in lods:
				var one_rank := a.duplicate()
				one_rank[Mesh.ARRAY_INDEX] = lods[size]
				for kind in Mesh.ARRAY_INDEX:   # only the joined corners
					if a[kind] != null:
						one_rank[kind] = a[kind].slice(a[kind].size() / (first + from.size()) * first)
				for i in one_rank[Mesh.ARRAY_INDEX].size():
					one_rank[Mesh.ARRAY_INDEX][i] -= first
				var m := ArrayMesh.new()
				m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, one_rank)
				apart.append([size, m])
	_ranks[out] = apart
	return out


static func _middle(colours: PackedColorArray, one: PackedInt32Array, k: int, first: int) -> Color:
	var c := Color(0, 0, 0, 0)
	var n := 0
	for i in first:
		if one[i] == k:
			c += colours[i]
			n += 1
	return c / float(n)
