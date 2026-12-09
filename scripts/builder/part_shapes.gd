class_name PartShapes
## Armour wedges and noses (G's 2026-12-09 shuttle sketch): triangular
## half-cells. Outlines are in cell units, x right, z back (front = -z),
## drawn for facing "front"; other facings turn clockwise (front, right,
## back, left), so one cached mesh per shape serves every facing.

## Wedge "front" cuts off the front-left corner; nose "front" points forward.
const OUTLINES := {
	"wedge": [Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)],
	"nose": [Vector2(0.0, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)],
}
const TURNS := {"front": 0, "right": 1, "back": 2, "left": 3}


static func shape_of(t: String) -> String:
	return Defs.MODULES.get(t, {}).get("shape", "")


## The outline turned to a facing (x, z per point).
static func outline(shape: String, facing: String) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n: int = TURNS.get(facing, 0)
	for p in OUTLINES.get(shape, []):
		var q: Vector2 = p
		for k in n:
			q = Vector2(-q.y, q.x)   # clockwise seen from above (front = -z)
		out.append(q)
	return out


## A prism mesh of the "front" outline, 0.94 cells tall, centred.
static func prism(shape: String) -> ArrayMesh:
	var pts: Array = OUTLINES[shape]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := 0.47
	var s := 0.97
	var top := []
	var bot := []
	for p in pts:
		top.append(Vector3(p.x * s, h, p.y * s))
		bot.append(Vector3(p.x * s, -h, p.y * s))
	# Caps (winding so normals face out).
	for tri in [[top[0], top[2], top[1]], [bot[0], bot[1], bot[2]]]:
		for v in tri:
			st.add_vertex(v)
	# Sides.
	for i in 3:
		var j := (i + 1) % 3
		for v in [top[i], top[j], bot[j], top[i], bot[j], bot[i]]:
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()
