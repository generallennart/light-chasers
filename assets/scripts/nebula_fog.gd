class_name NebulaFog
extends Node
## Sight drop drawn (vision r3: drawn = real): while the game camera is inside
## a glowing (600 m) or dark (300 m) nebula, depth fog in the nebula's colour
## hides everything past the sight limit, the same limit the game uses
## (Phenomena.EMISSION_SIGHT / DARK_SIGHT): a ship at 400 m stays clear, one
## at 800 m is gone. Eases in and out over ~1.5 s (no flash on the way in).
## Child of the nebula's feature node (PhenomenaArt.feature).

const EASE := 1.5

var feature: Dictionary
var sight := 600.0
var tint := Color(0.3, 0.24, 0.18)
var k := 0.0
var _shells: Array = []
var _vols: Array = []   # this nebula's cloud volumes (inside_k)

# Shells round the camera, depth tested, each a world-anchored layer: near
# BANKS (glowing sheets with clear gaps, at different radii so they part and
# slide past each other as you move: depth, not a filter) and the WALL at the
# sight limit (lit, with darker lanes: a wall you sense; vision r4).
# [x sight, alpha, kind 0 bank / 1 wall]
const SHELLS := [[0.22, 0.26, 0.0], [0.42, 0.34, 0.0], [0.64, 0.42, 0.0], [0.86, 0.7, 1.0], [1.0, 1.0, 1.0]]
static var _shell_shader: Shader
const SHELL_CODE := """shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;
uniform vec3 tint = vec3(0.3);
// Planetary nebula shell: murk toward the core is pale teal, away rose
// (inside, the gas itself says where the star is).
uniform vec3 tint2 = vec3(0.3);
uniform vec3 star_dir = vec3(0.0, 0.0, 1.0);
uniform float two_tone = 0.0;
// Wolf-Rayet wind (vision): long dark streaks along the meridians from the
// star's direction, drifting slowly away from it: inside the gas you read
// which way the push goes. Darker only (marks keep their contrast).
uniform float wind_streak = 0.0;
uniform float alpha = 1.0;
uniform float kind = 0.0;      // 0 bank, 1 wall
uniform float glow = 1.0;
uniform float scale = 200.0;   // bank size, m
uniform float layer = 0.0;
uniform float cap = 0.34;      // region wisps: max luminance
uniform float murk_cap = 0.5;
// Live shots (head -> tail) and ships within sight, as directions from the
// camera: the murk goes dark in a narrow band round them, so a shot or a
// hit reads as strongly on bright rose as on dust (vision regions r3).
uniform int seg_n = 0;
uniform vec4 seg_a[24];   // xyz head (rel. camera), w angular radius
uniform vec4 seg_b[24];   // xyz tail (rel. camera), w how dark (0..1)  // sight-limit banks and wall: max luminance
float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float vn(vec3 p) { vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z); }
float fbm(vec3 p) { return vn(p) * 0.55 + vn(p * 2.03 + 7.1) * 0.3 + vn(p * 4.1 + 3.3) * 0.15; }
// The two nearest worlds, from the camera (xyz middle, w radius): a sheet thins
// out before it runs into one, or the world cuts it off with a hard edge.
uniform vec4 world_a = vec4(0.0);
uniform vec4 world_b = vec4(0.0);
varying vec3 wpos;
varying vec3 dir;
float clear_of(vec4 w, vec3 d, float at) {
	float b = dot(w.xyz, d);
	float h = b * b - dot(w.xyz, w.xyz) + w.w * w.w;
	if (w.w <= 0.0 || h <= 0.0 || b <= 0.0) return 1.0;
	return smoothstep(1.0, 1.7, (b - sqrt(h)) / at);
}
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; dir = normalize(VERTEX); }
void fragment() {
	// World-anchored: the layers slide at different rates as the camera
	// moves (parallax), each layer its own pattern.
	vec3 p = wpos / scale + vec3(layer * 17.3, layer * 5.1, layer * 11.7) + TIME * 0.004;
	float w = vn(p * 0.5 + 2.0);
	float n = fbm(p + (w - 0.5) * 1.5);
	float r = 1.0 - abs(2.0 * vn(p * 1.7 + 9.0) - 1.0);       // ridges
	float tw = two_tone * smoothstep(-0.35, 0.65, dot(dir, star_dir));
	vec3 T = mix(tint, tint2, tw);
	// The teal side sits darker than the rose (vision: own-team cyan marks must
	// stand apart from it by lightness too, not hue alone).
	float mcap = murk_cap * (1.0 - 0.32 * tw);
	if (kind > 1.5) {
		// Region wisps (no sight limit: ion / dust regions): slow large sheets a
		// little lighter and darker than the cast, held under cap so a shot or
		// a mark always stays brighter (vision regions r2).
		float band = smoothstep(0.42, 0.72, n + r * 0.12);
		float dark = smoothstep(0.42, 0.22, n);
		vec3 c = tint * mix(0.5, 1.45, band);
		float lum = dot(c, vec3(0.3, 0.59, 0.11));
		ALBEDO = c * min(1.0, cap / max(lum, 1e-3));
		float at = length(VERTEX);
		vec3 d = normalize(dir);
		ALPHA = alpha * max(band * 0.85, dark * 0.6) * clear_of(world_a, d, at) * clear_of(world_b, d, at);
	} else if (kind < 0.5) {
		// Banks: thin glowing sheets and strands with clear gaps; dense
		// cores glow brightest (brightness = density).
		float b = smoothstep(0.5, 0.7, n + r * 0.16);
		float strand = pow(r, 6.0) * smoothstep(0.35, 0.55, n);
		float core = smoothstep(0.64, 0.82, n + r * 0.1);
		ALBEDO = T * (1.1 + (1.9 * core + 1.0 * strand) * (0.4 + glow)) + vec3(0.25, 0.2, 0.18) * glow * core;
		// never brighter than a shot (vision regions r2: shots stay the top)
		ALBEDO *= min(1.0, mcap / max(dot(ALBEDO, vec3(0.3, 0.59, 0.11)), 1e-3));
		ALPHA = alpha * max(b * (0.5 + 0.5 * core), strand * 0.7);
	} else {
		// Wall: glowing banks and darker (not black) lanes, never one flat fill.
		float lane = smoothstep(0.28, 0.46, n);
		float lit = smoothstep(0.52, 0.8, n + r * 0.15);
		ALBEDO = T * mix(mix(0.55, 0.78, glow), 0.95 + 1.4 * glow * lit, lane);
		ALBEDO *= min(1.0, mcap / max(dot(ALBEDO, vec3(0.3, 0.59, 0.11)), 1e-3));
		ALPHA = alpha;
	}
	if (wind_streak > 0.0 && kind < 1.5) {
		vec3 sd = normalize(star_dir);
		float th = acos(clamp(dot(dir, sd), -1.0, 1.0));   // 0 toward the star
		vec3 ax = normalize(cross(sd, abs(sd.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
		vec3 ay = cross(sd, ax);
		float ph = atan(dot(dir, ay), dot(dir, ax));
		float flow = th * 1.6 - TIME * 0.1 - layer * 2.3;    // moves away from the star
		float sA = vn(vec3(cos(ph) * 7.0, sin(ph) * 7.0, flow + layer * 9.1));
		float sB = vn(vec3(cos(ph) * 17.0, sin(ph) * 17.0, flow * 1.4 + 4.0 + layer * 5.3));
		float streak = smoothstep(0.3, 0.6, sA * 0.6 + sB * 0.4);
		// Streaks fade toward the star and anti-star points, where meridians meet.
		float pole = smoothstep(0.15, 0.6, sin(th));
		ALBEDO *= mix(1.0, mix(0.4, 1.0, streak), wind_streak * pole);
	}
	float dk = 0.0;
	for (int i = 0; i < 24; i++) {
		if (i >= seg_n) break;
		vec3 a = normalize(seg_a[i].xyz);
		vec3 ab = normalize(seg_b[i].xyz) - a;
		float t = clamp(dot(dir - a, ab) / max(dot(ab, ab), 1e-9), 0.0, 1.0);
		float ang = length(dir - (a + ab * t));
		float rr = seg_a[i].w;
		dk = max(dk, (1.0 - smoothstep(rr, rr * 2.4, ang)) * seg_b[i].w);
	}
	// Teal side scaled down after the cap (keeps its banks and gaps): own-team
	// cyan marks hold >= 3:1 against its lightest murk (vision).
	ALBEDO *= (1.0 - dk) * (1.0 - 0.3 * tw);
}
"""
var glow := 1.0           # emission nebula glows; dark nebula 0.2

static var _owner: NebulaFog = null
static var _env_ref: WeakRef = null
# Inside a sight-limited nebula, once the wall is fully up (alpha 1 at the
# sight limit) every cloud volume is hidden behind it (their march starts past
# the 1.2 km clear pocket anyway): skip them all (Low perf, fill regions).
static var _walled_until := -1
static var _clouds_hidden := false
# While a wall is coming up or going, every cloud lies under it, not only the one
# you are in, and fades: the others lay over the wall, and all of them vanished in
# one frame when it was up (vision 25 Dec).
static var _walling_until := -1
static var _clouds_under := false
var _lit := false   # the eye stands in a woken star's light: the gas goes under the star
static var _clouds_fade := 1.0
static var _region_in: Dictionary = {}   # region key -> [frame, prev max inside, max inside]
static var _wall_k := [0, 0.0, 0.0]   # [frame, last frame's max sight-fog k, this frame's max]


static func make(f: Dictionary, sight_m: float, col: Color) -> NebulaFog:
	var n := NebulaFog.new()
	n.name = "NebulaFog"
	n.feature = f
	n.sight = sight_m
	n.tint = col
	n.glow = 1.0 if sight_m >= 500.0 else 0.2
	return n


## Light from elsewhere falls into it (LightEcho): `col`, 0..1.
func shine(col: Color, amount: float) -> void:
	if not has_meta("own_tint"):
		set_meta("own_tint", tint)
	tint = (get_meta("own_tint") as Color).lerp(col, amount)
	for sh in _shells:
		sh[1].set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))


## Region mode, for clouds you can see through (ion, dust regions): no sight
## limit. Inside, the cloud itself steps back (inside_k: its cap and cover) and
## the region shows by HUE and STRUCTURE instead of light: a cast of its own
## colour over everything past ~450 m (depth fog, never on a near ship) and slow
## wisp sheets from 700 m out, capped under shots and marks. Both follow how
## deep you are (CloudShape.depth), so the edge is felt from inside as the
## cast thins (vision regions r2).
static func make_cap(f: Dictionary, col: Color, cast_amount: float) -> NebulaFog:
	var n := NebulaFog.new()
	n.name = "CloudInside"
	n.feature = f
	n.sight = 0.0
	n.tint = col
	n.cast = cast_amount
	return n


# Region wisp sheets: [radius m, alpha]
const REGION_SHELLS := [[700.0, 0.2], [1300.0, 0.26], [2100.0, 0.3], [3300.0, 0.34]]
const FEW_SHELLS := [[1500.0, 0.5]]   # an ash front's: its wall draws the rest (a third of the price)
var cast := 0.0
var wind := false   # Wolf-Rayet wind shell: dark streaks blown outward
var murk := 0.5   # murk_cap: banks and wall never lighter (wind: 0.34, yellow marks keep 3:1)
var tint2 := Color(0, 0, 0, 0)   # a = 0: one tone; else the core-facing murk tint
var k_reg := 0.0
var _arena: WeakRef = null
var _prev_pos: Dictionary = {}


## The shell shader (shared; FxWarm draws it once behind the loading screen,
## so entering the first nebula does not compile it mid-flight: perf, a
## 4-10 s frame on the software renderer).
static func shell_shader() -> Shader:
	if _shell_shader == null:
		_shell_shader = Shader.new()
		_shell_shader.code = SHELL_CODE
	return _shell_shader


func _ready() -> void:
	process_priority = 1000   # after the cameras move
	shell_shader()
	if sight <= 0.0:
		for sh in REGION_SHELLS if not feature.get("few", false) else FEW_SHELLS:
			_add_shell(float(sh[0]), float(sh[1]), 2.0, 650.0)
		return
	for sh in SHELLS:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 32
		sm.rings = 16
		mi.mesh = sm
		var m := ShaderMaterial.new()
		m.shader = _shell_shader
		m.render_priority = 0
		m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
		m.set_shader_parameter("kind", float(sh[2]))
		m.set_shader_parameter("glow", glow)
		m.set_shader_parameter("murk_cap", murk)
		m.set_shader_parameter("scale", sight * 0.24)
		m.set_shader_parameter("layer", float(_shells.size()))
		mi.material_override = m
		mi.scale = Vector3.ONE * sight * float(sh[0])
		mi.layers = Clarity.LAYER_FAR
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		mi.top_level = true
		# Drawn FIRST: shots, trails and glows nearer than a bank draw over it (vision
		# regions r2). The widest before the others: with one and the same place they
		# changed turns when the clouds went, and the whole fog jumped (25 Dec).
		mi.sorting_offset = -1.0e7 - sight * float(sh[0])
		add_child(mi)
		_shells.append([mi, m, float(sh[1])])


func _lay_clouds_under() -> void:
	var under := Engine.get_process_frames() <= _walling_until
	var left := 1.0 - smoothstep(0.35, 0.95, maxf(float(_wall_k[1]), float(_wall_k[2]))) if under else 1.0
	if under == _clouds_under and left == _clouds_fade:
		return
	_clouds_under = under
	_clouds_fade = left
	for c in get_tree().get_nodes_in_group("cloud_volumes"):
		(c as MeshInstance3D).sorting_offset = -2.0e7 if under or c.has_meta("under") else 0.0
		((c as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("fade", left)


func _hide_walled_clouds() -> void:
	var hide := Engine.get_process_frames() <= _walled_until
	if hide == _clouds_hidden:
		return
	_clouds_hidden = hide
	for c in get_tree().get_nodes_in_group("cloud_volumes"):
		(c as Node3D).visible = not hide


func _add_shell(radius: float, a: float, kind: float, sc: float) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 32
	sm.rings = 16
	mi.mesh = sm
	var m := ShaderMaterial.new()
	m.shader = _shell_shader
	m.render_priority = 0
	m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("scale", sc)
	m.set_shader_parameter("layer", float(_shells.size()))
	mi.material_override = m
	mi.scale = Vector3.ONE * radius
	mi.layers = Clarity.LAYER_FAR
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	mi.top_level = true
	mi.sorting_offset = -1.0e7 - radius
	add_child(mi)
	_shells.append([mi, m, a])


## The two nearest worlds a region sheet can reach -> shell uniforms.
func _feed_worlds(cam: Camera3D) -> void:
	var near := []
	var reach: float = float(REGION_SHELLS[-1][0]) * 1.7
	for w: Node3D in get_tree().get_nodes_in_group("worlds"):
		var rel := w.global_position - cam.global_position
		var r: float = w.get_meta("radius")
		if w.is_visible_in_tree() and rel.length() - r < reach:
			near.append([rel.length() - r, Vector4(rel.x, rel.y, rel.z, r)])
	near.sort_custom(func(x, y): return x[0] < y[0])
	for sh in _shells:
		for k2 in 2:
			(sh[1] as ShaderMaterial).set_shader_parameter(["world_a", "world_b"][k2], near[k2][1] if near.size() > k2 else Vector4.ZERO)


## Live shots and ships within sight -> shell uniforms (dark band behind them).
func _feed_shots(cam: Camera3D, dt: float) -> void:
	if _arena == null or _arena.get_ref() == null:
		var ar := get_tree().root.find_child("CombatArena", true, false)
		if ar == null:
			return
		_arena = weakref(ar)
	var ar = _arena.get_ref()
	var cp: Vector3 = cam.global_position
	var segs: Array = []   # [dist, head rel, tail rel, radius]
	var seen := {}
	var nodes: Dictionary = ar.get("_proj_nodes") if ar.get("_proj_nodes") != null else {}
	for id in nodes:
		var m = nodes[id]
		if m == null or not is_instance_valid(m) or int(m.get_meta("team", 0)) < 0:
			continue
		var pos: Vector3 = (m as Node3D).global_position
		var prev: Vector3 = _prev_pos.get(id, pos)
		seen[id] = pos
		var d := pos.distance_to(cp)
		if d > sight or d < 1.0:
			continue
		var tail: Vector3 = pos - (pos - prev) * (0.32 / maxf(dt, 1e-3)) if prev != pos else pos
		segs.append([d, pos - cp, tail - cp, maxf(0.011, 1.6 / d), 1.0])
	_prev_pos = seen
	var ships: Dictionary = ar.get("ships") if ar.get("ships") != null else {}
	for sid in ships:
		var sh = ships[sid]
		if sh == null or not is_instance_valid(sh) or not sh.alive:
			continue
		var d2: float = (sh as Node3D).global_position.distance_to(cp)
		if d2 > sight or d2 < 1.0:
			continue
		var rel: Vector3 = (sh as Node3D).global_position - cp
		# Not behind the ship you sit in, little behind a near one: a dark hull needs the bright haze (29 Dec).
		var far: float = smoothstep(4.0, 16.0, d2 / float(sh.radius))
		if far > 0.0:
			segs.append([d2 * 0.5, rel, rel, float(sh.radius) * 0.8 / d2, 0.5 * far])
	segs.sort_custom(func(x, y): return x[0] < y[0])
	var a := PackedVector4Array()
	var b := PackedVector4Array()
	for i in mini(segs.size(), 12):
		var sg: Array = segs[i]
		a.append(Vector4(sg[1].x, sg[1].y, sg[1].z, sg[3]))
		b.append(Vector4(sg[2].x, sg[2].y, sg[2].z, sg[4]))
	while a.size() < 24:
		a.append(Vector4(0, 0, 1, 0))
		b.append(Vector4(0, 0, 1, 0))
	for sh2 in _shells:
		var mat: ShaderMaterial = sh2[1]
		mat.set_shader_parameter("seg_n", mini(segs.size(), 12))
		mat.set_shader_parameter("seg_a", a)
		mat.set_shader_parameter("seg_b", b)


## Seen through murk the stars keep their light (star_glow.gdshader, face).
func _star_faces(amount: float) -> void:
	for n in get_tree().get_nodes_in_group("star_faces"):
		((n as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("murk", amount)
	HullSign.in_the_dark(amount if glow < 1.0 else 0.0)


## A bright haze lights what flies in it, from all sides and a little: without that your
## own hull was a dark shape before it (vision, 29 Dec). As dim as a side away from the star:
## lighter, and a hull melts into the haze in grey (own_look_guard measures it). None in dark clouds: they hide.
const HAZE_LIGHT := 1.0

func _haze(env: Environment, amount: float) -> void:
	var was: Color = env.get_meta(CLEAR).ambient
	var g := tint.get_luminance()
	var lit := tint.lerp(Color(g, g, g), 0.6) * HAZE_LIGHT * smoothstep(0.05, 0.2, g) * (1.0 if sight > 0.0 else 0.7)   # dust is a dimmer haze
	env.ambient_light_energy = 1.0
	env.ambient_light_color = was.lerp(Color(maxf(was.r, lit.r), maxf(was.g, lit.g), maxf(was.b, lit.b)), amount)


## How a space looked before a cloud took it. Kept with that space: each system
## has its own, and one left inside a cloud must not give its fog to the next.
const CLEAR := "before_the_cloud"

static func _keep(env: Environment) -> void:
	if not env.has_meta(CLEAR):
		env.set_meta(CLEAR, {"on": env.fog_enabled, "mode": env.fog_mode, "density": env.fog_density, "col": env.fog_light_color,
			"energy": env.fog_light_energy, "sky": env.fog_sky_affect, "begin": env.fog_depth_begin, "end": env.fog_depth_end,
			"curve": env.fog_depth_curve, "ambient": env.ambient_light_color * env.ambient_light_energy, "light": env.ambient_light_energy, "lit": env.ambient_light_color})


static func _give_back(env: Environment) -> void:
	if not env.has_meta(CLEAR):
		return
	var was: Dictionary = env.get_meta(CLEAR)
	env.fog_enabled = was.on
	env.fog_mode = was.mode
	env.fog_density = was.density
	env.fog_light_color = was.col
	env.fog_light_energy = was.energy
	env.fog_sky_affect = was.sky
	env.fog_depth_begin = was.begin
	env.fog_depth_end = was.end
	env.fog_depth_curve = was.curve
	env.ambient_light_energy = was.light
	env.ambient_light_color = was.lit
	env.remove_meta(CLEAR)


func seen_from() -> Camera3D:
	var mv: Dictionary = PhenomenaArt.main_view(self)
	if mv.get("cam") != null:
		return mv.cam
	return get_viewport().get_camera_3d()


static func _env(from: Node) -> Environment:
	if _env_ref != null and _env_ref.get_ref() != null:
		return (_env_ref.get_ref() as WorldEnvironment).environment
	# The one of this space: the globe has one of its own, and after a jump it came first.
	var list := from.get_tree().root.find_children("*", "WorldEnvironment", true, false).filter(func(n: Node) -> bool:
		return n.get_viewport().find_world_3d() == from.get_viewport().find_world_3d())
	if list.is_empty():
		return null
	_env_ref = weakref(list[0])
	return (list[0] as WorldEnvironment).environment


var _still := false


func _process(dt: float) -> void:
	var cam := seen_from()
	var parent := get_parent() as Node3D
	if cam == null or parent == null:
		return
	# Stacked systems share coordinates: only the shown system's nebula may
	# fog the view (a hidden one would otherwise "contain" your camera too).
	var want := 0.0
	if parent.is_visible_in_tree():
		if sight <= 0.0:
			# Region mode: how deep you are, so the edge is felt from inside.
			# Inside at all = a clear cast at once (the rim is real: drag, grit,
			# drain start there), deepening further in.
			var at := cam.global_position - parent.global_position
			var dep: float = feature.arm_of.depth(at) if feature.has("arm_of") else CloudShape.depth(feature, at)
			want = 0.0 if dep <= 0.0 else 0.45 + 0.55 * smoothstep(0.0, 0.3, dep)
		else:
			want = 1.0 if CloudShape.inside(feature, cam.global_position - parent.global_position) else 0.0
	var own := want
	# A region (many clouds of one kind, region "lane") steps back as ONE: inside
	# any of its clouds, all of them are restrained (else the next cloud along
	# the lane fills the view at full glow).
	var rkey := ""
	if sight <= 0.0 and str(feature.get("region", "")) != "":
		rkey = "%d:%s" % [parent.get_parent().get_instance_id() if parent.get_parent() else 0, str(feature.get("kind", ""))]
		var fr := Engine.get_process_frames()
		var e: Array = _region_in.get(rkey, [0, 0.0, 0.0])
		if int(e[0]) != fr:
			e = [fr, float(e[2]), 0.0]   # [frame, last frame's max, this frame's max]
		e[2] = maxf(float(e[2]), want)
		_region_in[rkey] = e
		want = maxf(want, float(e[1]))
	if sight > 0.0 and k >= 0.999:
		_walled_until = Engine.get_process_frames() + 2
	if sight > 0.0 and maxf(k, want) > 0.0:
		_walling_until = Engine.get_process_frames() + 2
	_lay_clouds_under()
	_hide_walled_clouds()
	if feature.has("holes") and parent.is_visible_in_tree():
		_cut_holes()
		_lit = WakeStar.in_hole(feature.holes, cam.global_position - parent.global_position + (feature.pos as Vector3), WindArm.clock)
	# A cloud of a system you are not in, and nothing of it left in the view.
	var still := k <= 0.0 and k_reg <= 0.0 and want <= 0.0 and _owner != self and not parent.is_visible_in_tree()
	if still and _still:
		return
	_still = still
	if sight > 0.0:
		# Overlapping nebulas hand the wall over: crossing from one into the next
		# keeps the fog up (no thin-then-thick dip, and the clouds stay hidden).
		var fr2 := Engine.get_process_frames()
		if int(_wall_k[0]) != fr2:
			_wall_k = [fr2, float(_wall_k[2]), 0.0]
		_wall_k[2] = maxf(float(_wall_k[2]), k)
		if want >= 1.0:
			k = maxf(k, float(_wall_k[1]))
	if sight <= 0.0:
		k = move_toward(k, own, dt / EASE)
		k_reg = move_toward(k_reg, want, dt / EASE)
	else:
		k = move_toward(k, want, dt / EASE)
		k_reg = k
	if not parent.is_visible_in_tree():   # another system's: none of it comes along through a jump
		k = 0.0
		k_reg = 0.0
	# The cloud caps its brightest cores only while you are inside it.
	if _vols.is_empty():
		_find_vols()
	for v in _vols:
		if is_instance_valid(v):
			((v as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("inside_k", k_reg)
			# Inside: the cloud draws before the fog shells (they lie over it), and
			# both before shots, so a shot is never painted over (vision regions r3).
			(v as MeshInstance3D).sorting_offset = -2.0e7 if k_reg > 0.0 or feature.has("arm_of") or _clouds_under or _lit else 0.0
	# Shells round the camera: everything past the sight limit is murk,
	# also additive things (stars, glows) that ignore depth fog.
	for sh in _shells:
		var mi: MeshInstance3D = sh[0]
		mi.visible = k > 0.0 and (sight > 0.0 or _owner == self)
		if mi.visible:
			mi.global_position = cam.global_position
			(sh[1] as ShaderMaterial).set_shader_parameter("alpha", float(sh[2]) * smoothstep(0.0, 1.0, k))
			if wind and parent.get_parent() is Node3D:
				var sdw: Vector3 = (parent.get_parent() as Node3D).global_position - cam.global_position
				(sh[1] as ShaderMaterial).set_shader_parameter("wind_streak", 1.0)
				(sh[1] as ShaderMaterial).set_shader_parameter("star_dir", sdw.normalized() if sdw.length() > 1.0 else Vector3.FORWARD)
			if tint2.a > 0.0 and parent.get_parent() is Node3D:
				var sd: Vector3 = (parent.get_parent() as Node3D).global_position - cam.global_position
				var smat := sh[1] as ShaderMaterial
				smat.set_shader_parameter("two_tone", 1.0)
				smat.set_shader_parameter("tint2", Vector3(tint2.r, tint2.g, tint2.b))
				smat.set_shader_parameter("star_dir", sd.normalized() if sd.length() > 1.0 else Vector3.FORWARD)
	if sight <= 0.0 and k > 0.0 and _owner == self:
		_feed_worlds(cam)
	if sight > 0.0 and glow >= 1.0 and k > 0.0:
		_feed_shots(cam, dt)
	if k <= 0.0 and _owner != self:
		return
	var env := _env(self)
	if env == null:
		return
	if _owner != self:
		if _owner != null and is_instance_valid(_owner) and _owner.k > k:
			return
		_owner = self
	if k <= 0.0:
		_give_back(env)
		_owner = null
		_star_faces(0.0)
		return
	var e := smoothstep(0.0, 1.0, k)
	_keep(env)
	_haze(env, e)
	if sight <= 0.0:
		# Region cast: nothing within ~450 m is touched (ships in a fight stay
		# clear); past it everything, sky included, takes the region's hue.
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_light_color = tint
		env.fog_light_energy = 1.0
		env.fog_density = cast * e
		env.fog_sky_affect = 0.9 * e
		env.fog_depth_begin = 450.0
		env.fog_depth_end = lerpf(60000.0, 5000.0, e)
		env.fog_depth_curve = 1.4
		return
	_star_faces(e)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = tint * 1.1
	env.fog_light_energy = 1.0
	env.fog_density = 1.0
	env.fog_sky_affect = e
	# Clear to 0.68 x sight, gone by the sight limit itself (clarity hides
	# every mark there: picture and HUD agree; vision); eased in from far away.
	env.fog_depth_begin = lerpf(sight * 30.0, sight * 0.68, e)
	env.fog_depth_end = lerpf(sight * 45.0, sight * 0.98, e)
	env.fog_depth_curve = 1.0


## The light of the stars that woke in it, as the rules have it (WakeStar.reach).
func _cut_holes() -> void:
	if _vols.is_empty():
		_find_vols()
	for v in _vols:
		if not is_instance_valid(v):
			continue
		var size: float = (v as MeshInstance3D).scale.x
		var out := PackedVector4Array()
		for w in feature.holes:
			var r := WakeStar.reach(w, WindArm.clock)
			var at: Vector3 = (w.at as Vector3) - (feature.pos as Vector3)
			if r > 0.0 and at.length() < r * 1.8 + size:
				at /= size
				out.append(Vector4(at.x, at.y, at.z, r / size))
		var m := (v as MeshInstance3D).material_override as ShaderMaterial
		if out.is_empty() and not m.has_meta("holes"):
			continue
		m.set_meta("holes", true)
		m.set_shader_parameter("hole_n", out.size())
		while out.size() < WakeStar.N:
			out.append(Vector4.ZERO)
		m.set_shader_parameter("hole", out)


func _find_vols() -> void:
	for c in get_tree().get_nodes_in_group("cloud_volumes"):
		if get_parent().is_ancestor_of(c):
			_vols.append(c)


func _exit_tree() -> void:
	if _owner == self:
		k = 0.0
		var env := _env(self)
		if env:
			_give_back(env)
		_owner = null
		_star_faces(0.0)
