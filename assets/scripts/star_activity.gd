class_name StarActivity
extends Node3D
## A star's weather (art thread; G 2026-12-10: loops "have to form, fall,
## erupt", and the surface must really hurt). The loops are gameplay now:
## Phenomena.prominences(system, clock, index) lists them (seeded from the
## system and the synced match clock) and burns ships inside their tubes.
## This node draws exactly that list with prominence.gdshader, whose tube
## shape is the same maths as Phenomena.prominence_point/width. Add as a
## child of a node scaled by the star's radius (unit sphere = the surface).

const SH := preload("res://assets/shaders/prominence.gdshader")
const SEG := 64
const RING := 16

static var _mesh: ArrayMesh
## The synced match clock (galaxy sets it to Phenomena.clock); tools fall
## back to engine time.
static var clock_fn: Callable

var sys: Dictionary = {}
var index := 0
var tint := Color(1.0, 0.35, 0.12)
static var rung := 0         # eruptions called out (guard)
var _loops: Array = []    # [core mat, halo mat]
var _seen: Dictionary = {}   # [born, seed] of a loop -> how far through its life it was a frame ago


static func make_for(s: Dictionary, star_index: int, col: Color) -> StarActivity:
	var a := StarActivity.new()
	a.name = "Activity"
	a.sys = s
	a.index = star_index
	a.tint = col
	return a


static func tube_mesh() -> ArrayMesh:
	if _mesh:
		return _mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in SEG + 1:
		for i in RING + 1:
			st.set_uv(Vector2(float(i) / RING, float(j) / SEG))
			st.add_vertex(Vector3(float(i), float(j), 0))
	for j in SEG:
		for i in RING:
			var a := j * (RING + 1) + i
			var b := a + RING + 1
			st.add_index(a); st.add_index(b); st.add_index(a + 1)
			st.add_index(a + 1); st.add_index(b); st.add_index(b + 1)
	_mesh = st.commit()
	_mesh.custom_aabb = AABB(Vector3(-24, -24, -24), Vector3(48, 48, 48))   # flung arms reach ~15 radii: never culled mid-flight
	return _mesh


static func now() -> float:
	return float(clock_fn.call()) if clock_fn.is_valid() else Time.get_ticks_msec() / 1000.0


func _slot(k: int) -> Array:
	while _loops.size() <= k:
		var mats := []
		# A bright filamentary core and a wide faint halo round it.
		for halo in [false, true]:
			var mi := MeshInstance3D.new()
			mi.mesh = tube_mesh()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var m := ShaderMaterial.new()
			m.shader = SH
			m.set_shader_parameter("halo", halo)
			mi.material_override = m
			add_child(mi)
			mats.append(m)
		_loops.append(mats)
	return _loops[k]


func _process(_delta: float) -> void:
	if sys.is_empty():
		return
	HeatEdge.tick(self)   # the in-a-prominence edge shimmer (Clarity.prominence_in)
	var t := now()
	var list := Phenomena.prominences(sys, t, index)
	var seen := {}
	for k in list.size():
		var lp: Dictionary = list[k]
		var ps := Phenomena.prominence_state(lp)
		var c := tint.lerp(Color(1.0, 0.6, 0.3), float(lp.tint_mix))
		for m in _slot(k):
			m.set_shader_parameter("a_pt", lp.a)
			m.set_shader_parameter("b_pt", lp.b)
			m.set_shader_parameter("height", lp.height)
			m.set_shader_parameter("width", lp.width)
			m.set_shader_parameter("writhe", lp.writhe)
			m.set_shader_parameter("seed", lp.seed)
			m.set_shader_parameter("flow", lp.flow)
			m.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))
			m.set_shader_parameter("mode", maxi(int(lp.fate), 1))
			m.set_shader_parameter("form", ps.form)
			m.set_shader_parameter("sink", ps.sink)
			m.set_shader_parameter("erupt", ps.erupt)
			m.set_shader_parameter("rain", ps.rain)
			m.set_shader_parameter("life", ps.life)
			m.set_shader_parameter("now_t", t * float(lp.pace))
			m.set_shader_parameter("pace", float(lp.pace))
			m.set_shader_parameter("knee", Phenomena.PROM_KNEE)
			m.set_shader_parameter("max_reach", Phenomena.PROM_MAX_REACH)
			m.set_shader_parameter("kink_h", Phenomena.PROM_KINK_H)
		# Sound: one cue as an erupting loop lets go, never for one that had let go
		# before you came (every match began with it, heard from beside the star).
		var who := [lp.t0, lp.seed]
		seen[who] = float(lp.p)
		if int(lp.fate) != 0 and float(lp.p) >= 0.45 and float(_seen.get(who, 1.0)) < 0.45:
			var top := Phenomena.prominence_point(lp, ps, 0.5, t)
			var at: Vector3 = global_transform * top
			rung += 1
			SpaceSound.cue("sp_prominence", at, SpaceSound.reach_at(at))   # near only: the star's heat edge (scale x 6 grew to ~56 km with the 10x stars)
	_seen = seen
	for k in range(list.size(), _loops.size()):
		for m in _loops[k]:
			m.set_shader_parameter("life", 0.0)
