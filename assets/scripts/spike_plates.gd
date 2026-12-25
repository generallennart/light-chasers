class_name SpikePlates
## The steel points on spike plates: nine on every side with no neighbour,
## in a unit cell. One mesh per set of open sides (HullSkin.mask_of).

const LONG := 0.34     # cells they stand out
const WIDE := 0.085    # half a point's foot
const AT := [-0.3, 0.0, 0.3]

static var _cache := {}
static var _steel: StandardMaterial3D


static func points(mask: int) -> ArrayMesh:
	mask &= 63   # only which sides are open
	if _cache.has(mask):
		return _cache[mask]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 6:
		if mask & (1 << k):
			continue
		var n := Vector3(HullSkin.DIRS[k])
		var u := Vector3.UP if absf(n.y) < 0.5 else Vector3.RIGHT
		var v := n.cross(u)
		for x in AT:
			for y in AT:
				var foot: Vector3 = n * 0.44 + u * x + v * y
				# The middle point is the longest: a boss, not a brush.
				var tip: Vector3 = foot + n * (LONG if x == 0.0 and y == 0.0 else LONG * 0.72)
				var ring := [foot + (u + v) * WIDE, foot + (v - u) * WIDE, foot - (u + v) * WIDE, foot + (u - v) * WIDE]
				for i in 4:
					for p: Vector3 in [ring[i], tip, ring[(i + 1) % 4]]:
						st.set_color(Color.WHITE if p == tip else Color(0.45, 0.45, 0.45))
						st.add_vertex(p)
	st.generate_normals()
	var out := st.commit()
	_cache[mask] = out
	return out


static func steel() -> StandardMaterial3D:
	if _steel == null:
		_steel = StandardMaterial3D.new()
		_steel.albedo_color = Color(0.8, 0.83, 0.88)
		_steel.vertex_color_use_as_albedo = true
		_steel.metallic = 0.55
		_steel.roughness = 0.38
		_steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _steel
