class_name Galaxy
extends Node3D
## The match map in the world: 3-5 solar systems side by side in one physics
## world (GalaxyGen.SPACING apart), each a 40 km disc around its star (or
## whatever sits in the middle: system_types.gd). What space does to ships
## lives in phenomena.gd (child node "Phenomena").
##
## Host: scouting (system types are hidden until a teammate visits; shared
## with the team), survey progress, sensor contacts for the maps, jumps along
## the lanes, cruise rules and system hazards (black hole pull, pulsar beam).
## Clients: build the same systems from the same seed, show only the system
## the local player is in, with that system's light mood.
##
## Units: metres in a system, light-years between systems.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")

const SENSOR_RANGE := 3000.0        # metres a ship sees enemies on the map
const BASE_SENSOR_RANGE := 4000.0
const NEBULA_SENSOR := 400.0
const JUMP_RANGE := 600.0           # how close to a jump point to start a jump
const JUMP_CHARGE := 10.0           # seconds (fallback when the hyperdrive part is not in)
const JUMP_ARRIVE_IN := 350.0       # arrive this far inside the target's jump point
const CRUISE_MULT := 8.0
const CRUISE_BLOCK_RANGE := 1500.0  # no cruise with a detected enemy this close
const SURVEY_TIME := 60.0           # seconds in a system for a full survey
const SURVEY_VISIT := 40            # Survey Data, first team visit
const SURVEY_FULL := 40             # Survey Data, full survey
const BLACKHOLE_EDGE := 700.0       # past this a ship is lost (system_types: 180 m x 3.9)
## Pulse cruise (in-system FTL, No Man's Sky-like; G 2026-12-10, vision:
## bound to Space with the jump): after PULSE_SPOOL s of cruise in open space
## the multiplier climbs from CRUISE_MULT to PULSE_MULT; near mass (stars,
## worlds, fields, dust) it stays at CRUISE_MULT.
const PULSE_MULT := 40.0
const PULSE_SPOOL := 3.0
const PULSE_RAMP := 4.0             # seconds from 8x to 40x after the spool
const WORMHOLE_REACH := 220.0       # fly this close to an open mouth to pass
const PULSAR_PERIOD := 40.0         # seconds per sweep
const PULSAR_WARN := 5.0            # seconds of glow before the beam passes

var arena: Node
var data: Dictionary = {}
var built := false
## Host and clients (synced): team -> PackedByteArray, 1 = type known.
var known: Dictionary = {}
## Host: team -> PackedFloat32Array survey seconds per system.
var surveyed: Dictionary = {}
## Synced: team -> Survey Data (the research counter).
var survey_data: Dictionary = {}
## Synced: team -> Array of enemy ship ids that team's sensors see now.
var contacts: Dictionary = {}
## Host: ship_id -> {"t": seconds left, "to": system}
var jumping: Dictionary = {}
## Synced: ship_id -> seconds left of a fallback jump charge.
var jump_left: Dictionary = {}
## Client: the system the local player is in.
var view_system := 0
var _roots: Array = []
var _rock_roots: Array = []
var _env: Environment
var _sun: DirectionalLight3D
var _contact_clock := 0.0
var _pulsar_nodes: Dictionary = {}   # system -> Node3D (rotates)
var _sync_clock := 0.0
var phenomena: Phenomena
var _moving_nodes: Array = []        # [node, system, feature]
var _planet_nodes: Array = []        # [node, system, planet]: worlds a black hole is eating
var _centre_nodes: Dictionary = {}   # system -> Centre node (binary stars move)
var _worm_nodes: Array = []          # [mouth node a, mouth node b] per wormhole
var _worm_cd: Dictionary = {}        # ship_id -> time it may pass again
var _worm_news: Dictionary = {}      # "<index>_<step>" -> told already


func setup_host(seed_value: int, settings: Dictionary, players: int) -> void:
	data = Gen.generate(seed_value, settings, players)
	if arena and arena.get("tutorial"):
		arena.tutorial.shape_galaxy(data)   # Flight School: an Exchange next to home
	data["settings"] = settings.duplicate()
	data["players"] = players
	_init_team_state()
	_build()


func _ready() -> void:
	if not multiplayer.is_server():
		_request_data.rpc_id(1)


@rpc("any_peer", "reliable")
func _request_data() -> void:
	if multiplayer.is_server() and built:
		_receive_data.rpc_id(multiplayer.get_remote_sender_id(), data.seed, data.settings, data.players)
		_sync_state.rpc_id(multiplayer.get_remote_sender_id(), known, survey_data)


@rpc("authority", "reliable")
func _receive_data(seed_value: int, settings: Dictionary, players: int) -> void:
	if built:
		return
	data = Gen.generate(seed_value, settings, players)
	data["settings"] = settings
	data["players"] = players
	_init_team_state()
	_build()


func _init_team_state() -> void:
	for t in data.teams:
		var k := PackedByteArray()
		k.resize(data.systems.size())
		var sv := PackedFloat32Array()
		sv.resize(data.systems.size())
		for s in data.systems:
			if t in s.homes:
				k[s.id] = 1   # you know your own home
				if s.get("home_scout", false):
					for n in s.links:
						k[n] = 1   # rough home help: the neighbours come scouted
		known[t] = k
		surveyed[t] = sv
		survey_data[t] = 0
		contacts[t] = []


func system_count() -> int:
	return data.get("systems", []).size()


func system(i: int) -> Dictionary:
	return data.systems[clampi(i, 0, data.systems.size() - 1)]


## Which system a world position is in (by X band). Interiors (far below)
## count as nothing: ask with the ship's position instead.
func system_of(pos: Vector3) -> int:
	if data.is_empty():
		return 0
	var n: int = data.systems.size()
	# Systems differ in size: each owns X up to halfway into the gap after it.
	for i in n - 1:
		var s: Dictionary = data.systems[i]
		if pos.x < s.offset.x + Gen.radius_of(s) + Gen.GAP * 0.5:
			return i
	return n - 1


func to_world(sys: int, local: Vector3) -> Vector3:
	return system(sys).offset + local


func local_of(pos: Vector3) -> Vector3:
	return pos - system(system_of(pos)).offset


func home_system(team: int) -> int:
	for s in data.systems:
		if team in s.homes:
			return s.id
	return 0


func outpost_pos(team: int) -> Vector3:
	var s := system(home_system(team))
	return s.offset + s.outposts.get(team, Vector3.ZERO)


func is_known(team: int, sys: int) -> bool:
	var k = known.get(team)
	return k != null and sys < k.size() and k[sys] == 1


## G 2026-12-10: every system's type and notes show from the start; scouting
## still reveals the exact pockets, nests and contacts (is_known).
func type_known(team: int, sys: int) -> bool:
	if bool(data.get("settings", {}).get("types_visible", true)):
		return true
	return is_known(team, sys)


func type_name(sys: int, for_team: int) -> String:
	# Everyone sees a devourer become a lone black hole (G).
	if phenomena and phenomena.devoured(system(sys)):
		return Gen.TYPES.lone_bh.name + " (was: %s)" % Gen.TYPES[system(sys).type].name
	var fam := SystemTypes.family_of(system(sys).type)
	if fam != "" and for_team >= 0 and not is_known(for_team, sys):
		return SystemTypes.FAMILIES[fam].name
	return Gen.TYPES[system(sys).type].name


## The system's notes (tooltip): GalaxyGen._info.
func info(sys: int) -> Dictionary:
	return system(sys).get("info", {})


## The notes as a team sees them: look-alike types (SystemTypes.FAMILIES)
## show their family's short note until the team has scouted the system.
func notes(sys: int, team: int) -> Dictionary:
	var inf: Dictionary = info(sys)
	var s := system(sys)
	var fam := SystemTypes.family_of(s.type)
	if inf.is_empty() or fam == "" or team < 0 or is_known(team, sys) or is_lone_hole(sys):
		return inf
	var f: Dictionary = SystemTypes.FAMILIES[fam]
	var out := inf.duplicate()
	out.type_name = f.name
	out.tldr = f.tldr.get(int(inf.level), "Scout it to learn more")
	out.desc = f.desc
	out.real = ""
	out.hazards = (inf.hazards as Array).slice(0, int(inf.get("base_hazards", 0))) + [["More", "Scout this system to learn what else happens here."]]
	out.features = []
	out.unexplored = true
	return out


## Lane-hop route from a to b (list of systems after a), [] if a == b.
## Systems that bot and pirate route planning never enters: lone black
## holes can't be left (galaxy-variety). Players may still jump there.
func no_entry(sys: int) -> bool:
	return has_method("is_lone_hole") and call("is_lone_hole", sys)


## Shortest jump path from a to b (systems after a), avoiding no_entry
## systems; [] when b can't be reached that way.
func route(a: int, b: int) -> Array:
	var prev := {a: -1}
	var queue := [a]
	while not queue.is_empty():
		var c: int = queue.pop_front()
		if c == b:
			break
		for n in system(c).links:
			if not prev.has(n) and not no_entry(n):
				prev[n] = c
				queue.append(n)
	if not prev.has(b):
		return []
	var out := []
	var c := b
	while c != a:
		out.push_front(c)
		c = prev[c]
	return out


## The jump point in sys that leads to `to`, world position.
func jump_point(sys: int, to: int) -> Vector3:
	return to_world(sys, system(sys).jumps.get(to, Vector3.ZERO))


## Nearest jump point to a world position: [to_system, distance].
func nearest_jump(pos: Vector3) -> Array:
	var sys := system_of(pos)
	var best := -1
	var best_d := INF
	for to in system(sys).links:
		var d := pos.distance_to(jump_point(sys, to))
		if d < best_d:
			best_d = d
			best = to
	return [best, best_d]


# --- Building the world (host and clients, same seed = same world) --------------

func _build() -> void:
	built = true
	print("[galaxy] built %d systems, seed %d, %d teams" % [data.systems.size(), data.seed, data.teams])
	# Sky, ambient and fill lights come from the art (WorldArt.set_mood per
	# system type, see _apply_mood); the star light stays here because it
	# follows the real star body.
	_sun = DirectionalLight3D.new()
	_sun.light_energy = 1.1
	add_child(_sun)
	var headless := DisplayServer.get_name() == "headless"
	phenomena = Phenomena.new(self)
	add_child(phenomena)
	for s in data.systems:
		var root := Node3D.new()
		root.name = "System%d" % s.id
		root.position = s.offset
		add_child(root)
		_roots.append(root)
		if not headless:
			_build_scenery(s, root)
		# Rock meshes sit in WORLD coordinates (tractors move them by world
		# position), in their own holder that shows and hides with the system.
		var rocks_root := Node3D.new()
		rocks_root.name = "Rocks%d" % s.id
		add_child(rocks_root)
		_rock_roots.append(rocks_root)
		_build_rocks(s, rocks_root, headless)
	phenomena.setup()
	# Wormhole mouths (shown only while open).
	for w in data.get("wormholes", []):
		var pair: Array = []
		for side in [["a", "pos_a", "b"], ["b", "pos_b", "a"]]:
			var sid: int = w[side[0]]
			var mouth: Node3D = PhenomenaArt.wormhole() if not headless else Node3D.new()
			mouth.position = w[side[1]]
			if not headless:
				var dest: String = "the far side" if w.a == w.b else system(w[side[2]]).name
				mouth.add_child(PhenomenaArt.label("WORMHOLE > %s" % dest, Vector3(0, 260, 0), Color(0.8, 0.9, 1.0)))
			mouth.visible = false
			_roots[sid].add_child(mouth)
			pair.append(mouth)
		_worm_nodes.append(pair)
	if not headless:
		# Sight radius: small rocks far away become a blurry haze (clarity).
		var haze := preload("res://scripts/clarity/sight_haze.gd").new()
		haze.galaxy = self
		haze.arena = arena
		add_child(haze)
	_apply_mood(0)


func _build_rocks(s: Dictionary, root: Node3D, headless: bool) -> void:
	for gi in s.rocks.size():
		var r: Array = s.rocks[gi]
		var world: Vector3 = s.offset + r[0]
		var kind: String = r[6] if r.size() > 6 else "plain"
		var moving: bool = r.size() > 7 and not (r[7] as Dictionary).is_empty()
		arena.rocks.append([world, r[1]])
		arena.rock_info.append({"system": s.id, "material": r[2], "amount": r[3], "max_amount": r[3],
			"size": r[4], "pocket": r[5], "kind": "rock", "rock_kind": kind, "motion": moving, "gen_index": gi})
		var node: Node3D = null
		if not headless:
			node = _rock_node(r, kind)
			node.position = world
			root.add_child(node)
		arena.rock_nodes.append(node)
	# Planets and stars are bodies (Phenomena.bodies_near), not rocks.
	for g in s.gas:
		arena.gas_clouds.append({"pos": s.offset + g[0], "radius": g[1], "material": g[2], "amount": g[3], "system": s.id})


## A rock's look by kind (system_types ROCK_KINDS): shape first (round,
## slab, shard, spire, lumpy), then brightness, then a muted tint (G is
## colourblind: colour is never the only cue). Sculpted models from the art.
func _rock_node(r: Array, kind: String) -> Node3D:
	var rk: Dictionary = SystemTypes.ROCK_KINDS.get(kind, SystemTypes.ROCK_KINDS.plain)
	var rs := int(absf(r[0].x) * 13.0 + absf(r[0].z) * 7.0 + absf(r[0].y) * 3.0)
	var tint: Color = Color("6f6860").lerp(rk.tint, 0.55)
	tint = tint.lightened(rk.bright) if rk.bright > 0.0 else tint.darkened(-rk.bright)
	var holder := Node3D.new()
	var model := WorldArt.rock(r[1], rs, tint, rk.crystals)
	match rk.shape:
		"slab":
			model.scale = Vector3(1.35, 0.45, 1.15)
		"shard":
			model.scale = Vector3(0.6, 0.7, 1.9)
		"spire":
			model.scale = Vector3(0.75, 1.7, 0.75)
		"round":
			model.scale = Vector3(1.0, 0.95, 1.0)
	var spin := Vector3(fposmod(rs * 0.37, TAU), fposmod(rs * 0.11, TAU), fposmod(rs * 0.53, TAU))
	model.rotation = spin
	holder.add_child(model)
	return holder


static var _rmesh: Mesh
static func _rock_mesh() -> Mesh:
	if _rmesh == null:
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 1.7
		sm.radial_segments = 7
		sm.rings = 4
		_rmesh = sm
	return _rmesh


## Muted resource tints from the bible (clarity-checked); rock stays matte.
const MAT_TINT := {"ferrite": Color("9aa0a6"), "lumen": Color("b8d4e0"), "volatiles": Color("7a5a30"),
	"biomass": Color("9c9a6a"), "exotics": Color("cc79a7")}

func _rock_material(mat: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var tint: Color = MAT_TINT.get(mat, Color("6d6258"))
	m.albedo_color = Color("5e5852").lerp(tint, 0.35)
	m.roughness = 1.0
	m.emission_enabled = true
	m.emission = tint
	m.emission_energy_multiplier = 0.12 if mat != "exotics" else 0.3
	return m


func _build_scenery(s: Dictionary, root: Node3D) -> void:
	# The middle: star, binary, gas ball, black or white hole (Phenomena art).
	var centre := PhenomenaArt.centre(s)
	root.add_child(centre)
	_centre_nodes[s.id] = centre
	var R: float = Gen.radius_of(s)
	if s.type == "pulsar":
		var beam := Node3D.new()
		var bm := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(R, 30, 30)
		bm.mesh = box
		bm.position.x = R * 0.5 + 100
		bm.material_override = _glow_mat(Color("e8f0ff"), 1.5, 0.35)
		beam.add_child(bm)
		var warn := MeshInstance3D.new()
		var wb := BoxMesh.new()
		wb.size = Vector3(R, 8, 8)
		warn.mesh = wb
		warn.position.x = R * 0.5 + 100
		warn.rotation.y = -TAU * PULSAR_WARN / PULSAR_PERIOD
		warn.material_override = _glow_mat(Color("e8f0ff"), 0.4, 0.15)
		beam.add_child(warn)
		root.add_child(beam)
		_pulsar_nodes[s.id] = beam
	# Worlds: real surfaces (art), the gameplay kind picks the look.
	for p in s.planets:
		var to_star: Vector3 = -(p[0] as Vector3).normalized() if (p[0] as Vector3).length() > 1.0 else Vector3.UP
		var pl := WorldArt.planet(p[1], p[2], to_star, SystemTypes.PLANETS[p[3]].art)
		pl.position = p[0]
		root.add_child(pl)
		if p.size() >= 5:
			_planet_nodes.append([pl, s.id, s.planets.find(p)])
		if p[3] == "gas":
			root.add_child(PhenomenaArt.label("GAS GIANT · crushing deep inside", p[0] + Vector3(0, float(p[1]) * 1.12, 0), Color(0.85, 0.8, 0.7)))
	# Features: nebulae, storms, comets, strings, plates...
	for fi in s.features.size():
		var f: Dictionary = s.features[fi]
		if f.kind in ["rings", "gas_flash"]:
			continue
		var fnode := PhenomenaArt.feature(f, s.id)
		root.add_child(fnode)
		if f.has("motion") or f.has("orbit"):
			_moving_nodes.append([fnode, s.id, fi])
	# Gas clouds: soft amber volumes (Volatiles).
	for g in s.gas:
		var cloud := _sphere(g[1], Color(0.48, 0.35, 0.19, 0.10), 0.2, true)
		cloud.position = g[0]
		root.add_child(cloud)
	# Meteor fields: a drifting swarm of small rocks in a faint dust haze,
	# named, so they read as a place to avoid (or to cross on purpose).
	for f in s.get("storms", []):
		root.add_child(_storm_node(f, s.id))
	# Jump points: a ring facing outward with the destination's name.
	for to in s.links:
		var jp: Vector3 = s.jumps[to]
		var gate := WorldArt.jump_gate(70.0)
		gate.position = jp
		gate.look_at_from_position(jp, jp * 2.0, Vector3.UP)
		gate.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		root.add_child(gate)
		var lbl := Label3D.new()
		var lane_ly := 0.0
		for l in data.lanes:
			if (l[0] == s.id and l[1] == to) or (l[1] == s.id and l[0] == to):
				lane_ly = l[2]
		lbl.text = "JUMP > %s  (%.1f ly)" % [system(to).name, lane_ly]
		lbl.fixed_size = true
		lbl.pixel_size = 0.0012
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.modulate = Color("9fd8ff")
		lbl.position = jp + Vector3(0, 110, 0)
		root.add_child(lbl)
	# Pirate nests and merchant stations get a marker label (the ships and
	# buildings themselves are spawned by the match).
	if s.get("merchant", false) and s.has("station"):
		var st := Label3D.new()
		st.text = "%s EXCHANGE" % str(s.name).to_upper()
		st.fixed_size = true
		st.pixel_size = 0.0010
		st.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		st.modulate = Color("d8d4c8")
		st.position = s.station + Vector3(0, 120, 0)
		root.add_child(st)
		# The art thread's Exchange model (branch art) when it is in the build;
		# the plain disc stands in until then.
		const STATION_ART := "res://assets/scripts/station_art.gd"
		var hub: Node3D = null
		if ResourceLoader.exists(STATION_ART):
			hub = load(STATION_ART).merchant("EXCHANGE")
		if hub == null:
			hub = _sphere(60.0, Color("8a8478"), 0.3)
		hub.position = s.station
		root.add_child(hub)
	# Orientation: a faint plane grid (rings every km, spokes N E S W) and
	# compass letters at the rim, so "up" and "north" always mean something.
	root.add_child(_plane_grid(R))
	for d in [["N", Vector3(0, 0, -1)], ["E", Vector3(1, 0, 0)], ["S", Vector3(0, 0, 1)], ["W", Vector3(-1, 0, 0)]]:
		var c := Label3D.new()
		c.text = d[0]
		c.fixed_size = true
		c.pixel_size = 0.002
		c.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		c.modulate = Color(0.6, 0.75, 1.0, 0.5)
		c.position = d[1] * (R + 300.0)
		root.add_child(c)


func _storm_node(f: Dictionary, sys_id: int) -> Node3D:
	var n := Node3D.new()
	n.position = f.pos
	n.set_meta("spin", 0.01 + 0.01 * fmod(f.radius, 3.0))
	n.add_to_group("meteor_fields")
	var r: float = f.radius
	# Art's sculpted rocks and dust haze (WorldArt, branch art-galaxy).
	n.add_child(WorldArt.meteor_field(r, hash([sys_id, int(r)])))
	var lbl := Label3D.new()
	lbl.text = "METEOR FIELD"
	lbl.fixed_size = true
	lbl.pixel_size = 0.0011
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.modulate = Color("e0b080")
	lbl.outline_size = 8
	lbl.position = Vector3(0, r * 0.4, 0)
	n.add_child(lbl)
	return n


func _plane_grid(R: float) -> MeshInstance3D:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for k in range(1, int(R / 5000.0) + 1):
		var r := k * 5000.0
		var seg := 160
		for i in seg:
			var a0 := TAU * i / seg
			var a1 := TAU * (i + 1) / seg
			im.surface_add_vertex(Vector3(cos(a0) * r, 0, sin(a0) * r))
			im.surface_add_vertex(Vector3(cos(a1) * r, 0, sin(a1) * r))
	for d in [Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1)]:
		im.surface_add_vertex(d * 3000.0)
		im.surface_add_vertex(d * R)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.45, 0.6, 1.0, 0.10)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	return mi


## The star as a sphere with a darker rim (limb darkening) and a capped
## brightness, so it reads as a ball in the sky and never as a blown-out
## white disc that hides ships or shot landings (clarity rule: fx and
## scenery stay dimmer than combat).
func _star(r: float, col: Color) -> MeshInstance3D:
	# Drawn at 55% of its map size: big enough to be a landmark, small
	# enough not to fill the view from the home Outpost (2.6 km out).
	var mi := _sphere(r * 0.55, col, 0.0)
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded;
uniform vec3 tint;
void fragment() {
	float mu = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float limb = 0.35 + 0.65 * pow(mu, 0.6);
	ALBEDO = tint * limb * 0.82;
}"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))
	mi.material_override = m
	return mi


func _sphere(r: float, col: Color, glow: float, alpha := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 32
	sm.rings = 16
	mi.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = Color(col.r, col.g, col.b)
		m.emission_energy_multiplier = glow
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	return mi


func _ring(r: float, thick: float, col: Color, glow: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = r - thick
	tm.outer_radius = r + thick
	tm.rings = 64
	tm.ring_segments = 8
	mi.mesh = tm
	mi.material_override = _glow_mat(col, glow, 1.0)
	return mi


func _glow_mat(col: Color, glow: float, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = glow
	return m


## Light mood of the system the local player is in (bible "How the world looks").
func _apply_mood(sys: int) -> void:
	view_system = sys
	var s := system(sys)
	var t: Dictionary = Gen.TYPES[s.type]
	if DisplayServer.get_name() != "headless":
		WorldArt.set_mood(arena if arena else get_parent(), str(t.get("mood", s.type)), data.seed * 31 + sys)
	_sun.light_color = t.star
	_sun.light_energy = float(t.get("light", 1.1))
	for r in _roots.size():
		_roots[r].visible = r == sys
		_rock_roots[r].visible = r == sys


# --- Client view -----------------------------------------------------------------

func _process(delta: float) -> void:
	if not built:
		return
	var sys := _local_system()
	if sys != view_system:
		_apply_mood(sys)
	# The star lights the scene from where it really is.
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.y > -20000.0:
		var star: Vector3 = system(view_system).offset
		var dir: Vector3 = cam.global_position - star
		if dir.length() > 1.0:
			_sun.look_at_from_position(Vector3.ZERO, dir.normalized() + Vector3(0, 0.0001, 0), Vector3.UP)
	for n in get_tree().get_nodes_in_group("meteor_fields"):
		n.rotation.y += float(n.get_meta("spin", 0.01)) * delta
	var now: float = arena.match_rules.clock if arena.match_rules else 0.0
	for k in _pulsar_nodes:
		_pulsar_nodes[k].rotation.y = -TAU * fmod(now / PULSAR_PERIOD, 1.0)
	# Moving things follow the synced clock: comets, storms, strangelets, the
	# two stars of a binary, wormholes opening and closing.
	for m in _moving_nodes:
		var f: Dictionary = system(m[1]).features[m[2]]
		var fp := Gen.feature_pos(f, now)
		m[0].position = fp
		if f.kind == "companion":
			var gone: bool = f.get("doomed", false) and now >= float(f.t_end)
			m[0].visible = not gone
			var stream = m[0].get_node_or_null("Stream")
			if stream and stream.visible and fp.length() > 1.0:
				# Gas stream from the companion's near side to the centre.
				var to_c: Vector3 = -fp
				var len: float = maxf(to_c.length() - float(f.radius), 10.0)
				var w: float = float(f.radius) * 0.35
				stream.basis = Basis(Quaternion(Vector3.UP, to_c.normalized())).scaled(Vector3(w, len, w))
				stream.position = to_c.normalized() * (float(f.radius) + len * 0.5)
	for m in _planet_nodes:
		var p: Array = system(m[1]).planets[m[2]]
		m[0].position = Gen.planet_pos(p, now)
		m[0].visible = not Gen.planet_consumed(p, now)
	for sid in _centre_nodes:
		var cs := system(sid)
		var cn: Node3D = _centre_nodes[sid]
		if phenomena and "pulsating" in SystemTypes.T[cs.type].effects:
			cn.scale = Vector3.ONE * phenomena.pulse_scale(cs)
		if phenomena and "jets" in SystemTypes.T[cs.type].effects:
			var jd: Array = phenomena.jet_dirs(cs)
			for k in 2:
				var jet = cn.get_node_or_null("Jet%d" % k)
				if jet:
					var w: float = phenomena.JET_RADIUS
					jet.basis = Basis(Quaternion(Vector3.UP, jd[k])).scaled(Vector3(w, Gen.radius_of(cs), w))
					jet.position = (jd[k] as Vector3) * Gen.radius_of(cs) * 0.5
	var vs := system(view_system)
	if Gen.star_of(vs).binary > 0.0 and _centre_nodes.has(view_system):
		var bp: Array = Gen.binary_pos(vs, now)
		for k in 2:
			var star = _centre_nodes[view_system].get_node_or_null("Star%d" % k)
			if star:
				star.position = bp[k]
	var ws: Array = data.get("wormholes", [])
	for i in mini(ws.size(), _worm_nodes.size()):
		var w: Dictionary = ws[i]
		var open: bool = now >= float(w.open) and now < float(w.close)
		# Announced ones show a growing throat during their warning.
		var forming: bool = not open and now >= float(w.get("warn", w.open)) and now < float(w.open)
		var closing: float = clampf((float(w.close) - now) / 20.0, 0.0, 1.0)
		for mouth in _worm_nodes[i]:
			mouth.visible = open or forming
			if forming:
				mouth.scale = Vector3.ONE * lerpf(0.05, 0.6, 1.0 - (float(w.open) - now) / Gen.WORM_WARN)
				mouth.rotation.y += delta * 0.2
			elif open:
				mouth.scale = Vector3.ONE * clampf(lerpf(0.6, 1.0, (now - float(w.open)) / 3.0), 0.0, 1.0) * maxf(closing, 0.05)
				mouth.rotation.y += delta * 0.4


func _local_system() -> int:
	var me = arena.crew.get(multiplayer.get_unique_id())
	if me != null:
		var id: int = me.ship if me.ship != 0 else me.walk
		var s = arena.ships.get(id)
		if s != null and is_instance_valid(s):
			return system_of(s.global_position)
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.y > -20000.0:
		return system_of(cam.global_position)
	return view_system


# --- Host: scouting, contacts, jumps, hazards --------------------------------------

func step(delta: float) -> void:
	if not built:
		return
	var changed := false
	var present := {}   # team -> {system: true}
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or not known.has(s.team):
			continue
		var sys := system_of(s.global_position)
		if not present.has(s.team):
			present[s.team] = {}
		present[s.team][sys] = true
	for team in present:
		for sys in present[team]:
			if known[team][sys] == 0:
				known[team][sys] = 1
				survey_data[team] += SURVEY_VISIT
				changed = true
				arena.log_event("system_discovered", {"team": team, "system": system(sys).name, "type": system(sys).type})
				_announce_team(team, "Discovered %s: %s" % [system(sys).name, Gen.TYPES[system(sys).type].name])
			var before: float = surveyed[team][sys]
			if before < SURVEY_TIME:
				surveyed[team][sys] = before + delta
				if surveyed[team][sys] >= SURVEY_TIME:
					survey_data[team] += SURVEY_FULL
					changed = true
					_announce_team(team, "Survey of %s complete (+%d Survey Data)" % [system(sys).name, SURVEY_FULL])
	if changed:
		_sync_state.rpc(known, survey_data)
	_contact_clock -= delta
	if _contact_clock <= 0.0:
		_contact_clock = 0.5
		_update_contacts()
	_step_jumps(delta)
	_step_hazards(delta)


func surveyed_count(team: int) -> int:
	var n := 0
	var sv = surveyed.get(team)
	if sv == null:
		return 0
	for v in sv:
		if v >= SURVEY_TIME:
			n += 1
	return n


@rpc("authority", "call_remote", "reliable")
func _sync_state(k: Dictionary, sd: Dictionary) -> void:
	known = k
	survey_data = sd


func _announce_team(team: int, text: String) -> void:
	for peer in arena.crew:
		if arena.crew[peer].team == team:
			arena._tile_notice_to(peer, "SCOUTING", text)


func sensor_range(s: Node) -> float:
	var r := BASE_SENSOR_RANGE if s.design.get("base", false) else SENSOR_RANGE
	if phenomena:
		r *= phenomena.sensor_mult(s.global_position)
		if phenomena.nebula_at(s.global_position) == "nebula_emission":
			r = minf(r, Phenomena.EMISSION_SIGHT)
	return maxf(r, NEBULA_SENSOR)


func _update_contacts() -> void:
	var out := {}
	for t in data.teams:
		out[t] = []
	var list: Array = arena.ships.values()
	for s in list:
		if not s.alive or not out.has(s.team):
			continue
		var r := sensor_range(s)
		for e in list:
			if e.team == s.team or not e.alive or e.ship_id in out[s.team]:
				continue
			var de: float = s.global_position.distance_to(e.global_position)
			# Dark nebulae hide what is inside them beyond a few hundred metres.
			if de <= r and (phenomena == null or de <= phenomena.sight_limit(e.global_position)):
				out[s.team].append(e.ship_id)
	contacts = out
	# A lock never reaches what your team can't sense: other systems are
	# 40 km away, and a target that left sensor range is lost.
	for s in list:
		if s.target_id != 0 and out.has(s.team) and not s.target_id in out[s.team]:
			var t = arena.ships.get(s.target_id)
			if t == null or system_of(t.global_position) != system_of(s.global_position) or t.global_position.distance_to(s.global_position) > sensor_range(s) * 1.2:
				s.target_id = 0
				s.target_module = -1
	jump_left = {}
	for id in jumping:
		jump_left[id] = jumping[id].t
	_sync_contacts.rpc(out, jump_left)


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_contacts(c: Dictionary, j: Dictionary) -> void:
	contacts = c
	jump_left = j


## Pilot pressed Space (fallback jump): start or cancel the charge.
@rpc("any_peer", "call_local", "reliable")
func request_jump(ship_id: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	var c = arena.crew.get(peer)
	if c == null or c.ship != ship_id or c.seat != "helm":
		return
	var s = arena.ships.get(ship_id)
	if s == null:
		return
	if jumping.has(ship_id):
		jumping.erase(ship_id)
		arena._tile_notice_to(peer, "JUMP", "Jump cancelled")
		return
	var why := begin_jump(s)
	arena._tile_notice_to(peer, "JUMP", why if why != "" else "Charging jump: %d s (hold the jump point)" % int(jumping[ship_id].t))


## Cruise (bible: hold Space, about 8x): only with no detected enemy within
## 1.5 km, and it drops when hit.
func cruise_mult(ship: Node) -> float:
	var env := phenomena.thrust_mult(ship) if phenomena else 1.0
	if not ship.get("cruise"):
		ship.set_meta("pulse_t", 0.0)
		return env
	if Time.get_ticks_msec() / 1000.0 - float(ship.get("last_hit") if ship.get("last_hit") != null else -100.0) < 3.0:
		ship.set_meta("pulse_t", 0.0)
		return env
	for id in contacts.get(ship.team, []):
		var e = arena.ships.get(id)
		if e and e.global_position.distance_to(ship.global_position) < CRUISE_BLOCK_RANGE:
			ship.set_meta("pulse_t", 0.0)
			return env
	# Pulse: climbs in open space, held back in a mass shadow.
	var pt: float = ship.get_meta("pulse_t", 0.0)
	var now: float = arena._time
	var last: float = ship.get_meta("pulse_seen", now)
	ship.set_meta("pulse_seen", now)
	if phenomena and phenomena.mass_shadow(ship.global_position):
		pt = minf(pt, PULSE_SPOOL)
	pt += clampf(now - last, 0.0, 0.1)
	ship.set_meta("pulse_t", pt)
	var k := clampf((pt - PULSE_SPOOL) / PULSE_RAMP, 0.0, 1.0)
	var m := lerpf(CRUISE_MULT, PULSE_MULT, k * k)
	if phenomena and k > 0.0:
		m *= phenomena.string_boost(ship)
	return m * env


## Pulse share 0..1 (HUD: "PULSE" when it climbs).
func pulse_frac(ship: Node) -> float:
	return clampf((float(ship.get_meta("pulse_t", 0.0)) - PULSE_SPOOL) / PULSE_RAMP, 0.0, 1.0)


## "" if the ship may start a jump here, otherwise why not.
func jump_allowed(ship: Node) -> String:
	if ship.design.get("base", false):
		return "Bases cannot jump"
	if is_lone_hole(system_of(ship.global_position)):
		return "Nothing escapes this black hole's pull: no jump can open here"
	var nj := nearest_jump(ship.global_position)
	if nj[0] < 0:
		return "No jump lanes here"
	if nj[1] > JUMP_RANGE:
		return "Fly to a jump point (%s, %.1f km)" % [system(nj[0]).name, nj[1] / 1000.0]
	return ""


## A lone black hole (rolled only by forcing it, or a devourer that has
## eaten everything): no way out once inside (G).
func is_lone_hole(sys: int) -> bool:
	var s := system(sys)
	return s.type == "lone_bh" or (phenomena != null and phenomena.devoured(s))


## Jump fuel (bible): Volatiles = tiles / 10 from cargo. The economy pays it
## when it exists; without fuel a jump still works, it just charges for 60 s.
func jump_fuel_ok(ship: Node) -> bool:
	var eco = arena.get_node_or_null("Economy")
	if eco and eco.has_method("has_fuel"):
		return eco.has_fuel(ship, ceili(ship.types.size() / 10.0))
	return true


## Fallback jump charge, used when the hyperdrive part (weapons branch) is
## not there to charge the jump itself. Bots use it too.
func begin_jump(ship: Node, to := -1) -> String:
	var why := jump_allowed(ship)
	if why != "":
		return why
	# Every ship has the drive fields now; only one with a working drive part
	# charges through it. Without one, this slower fallback charge applies.
	if "jump_charge" in ship and ShipSystems.can_jump_size(ship) == "":
		return "use the hyperdrive"
	var t := JUMP_CHARGE if jump_fuel_ok(ship) else 60.0
	var target: int = to if to >= 0 else nearest_jump(ship.global_position)[0]
	if target >= 0 and is_lone_hole(target) and not _has_humans(ship):
		return "Bots never jump into a lone black hole"
	jumping[ship.ship_id] = {"t": t, "to": to, "total": t, "warned": 0}
	return ""


func _has_humans(ship: Node) -> bool:
	for peer in arena.crew:
		var c = arena.crew[peer]
		if c.get("ship", 0) == ship.ship_id or c.get("walk", 0) == ship.ship_id:
			return true
	return false


## G: jumping into a lone black hole is certain death; say so, several times.
func _lone_hole_warnings(ship: Node, j: Dictionary) -> void:
	var target: int = int(j.to) if int(j.to) >= 0 else nearest_jump(ship.global_position)[0]
	if target < 0 or not is_lone_hole(target):
		return
	var left: float = j.t
	var steps := [[0.99, "This jump leads into a LONE BLACK HOLE. Nothing that goes in comes out. Press Space to cancel"],
		[0.5, "LONE BLACK HOLE ahead: its pull is stronger than any engine and no jump opens inside. Cancel now"],
		[0.0, "Last warning: %d s to a jump with no way back" % 3]]
	for k in steps.size():
		if int(j.warned) > k:
			continue
		if left <= float(j.get("total", left)) * steps[k][0] or (k == 2 and left <= 3.0):
			j.warned = k + 1
			for peer in arena.crew:
				var c = arena.crew[peer]
				if c.get("ship", 0) == ship.ship_id or c.get("walk", 0) == ship.ship_id:
					arena._tile_notice_to(peer, "NO RETURN", steps[k][1])
			break


func cancel_jump(ship: Node) -> void:
	jumping.erase(ship.ship_id)


func _step_jumps(delta: float) -> void:
	for id in jumping.keys():
		var s = arena.ships.get(id)
		if s == null or not s.alive:
			jumping.erase(id)
			continue
		if jump_allowed(s) != "":
			jumping.erase(id)
			continue
		jumping[id].t -= delta
		_lone_hole_warnings(s, jumping[id])
		if jumping[id].t <= 0.0:
			var to: int = jumping[id].to
			jumping.erase(id)
			on_jump(s, to)


## Arrival: at the jump point of the target system that leads back, a little
## inside, facing the system's centre. Takes the fuel.
func on_jump(ship: Node, to := -1) -> void:
	var from := system_of(ship.global_position)
	var nj := nearest_jump(ship.global_position)
	if to < 0 or not to in system(from).links:
		to = nj[0]
	if to < 0:
		return
	var eco = arena.get_node_or_null("Economy")
	if eco and eco.has_method("take_fuel"):
		eco.take_fuel(ship, ceili(ship.types.size() / 10.0))
	var gate := jump_point(to, from)
	var centre: Vector3 = system(to).offset
	var inward := (centre - gate).normalized()
	var side := inward.cross(Vector3.UP).normalized()
	var spread := side * randf_range(-120.0, 120.0) + Vector3(0, randf_range(-40.0, 40.0), 0)
	var arrive := _clear_arrival(gate + inward * JUMP_ARRIVE_IN + spread, inward, side, ship.radius)
	var old_pos: Vector3 = ship.global_position
	ship.global_position = arrive
	ship.look_at(arrive + inward, Vector3.UP)
	ship.velocity = inward * 10.0
	ship.ang_velocity = Vector3.ZERO
	arena.log_event("jump", {"ship": ship.display_name(), "team": ship.team, "from": system(from).name, "to": system(to).name})
	_jump_flash.rpc(old_pos, arrive)
	if arena.get("match_rules"):
		arena.match_rules.on_jump(ship, from, to)


## A spot near want with no asteroid touching the arriving hull (QA 2026-12-10:
## every arrival used to land against a rock and crash). Tries rings around
## the wanted point, nearest first, and keeps the open lane ahead clear too.
const ARRIVE_CLEAR := 40.0
func _clear_arrival(want: Vector3, inward: Vector3, side: Vector3, r: float) -> Vector3:
	for ring in 12:
		var tries := 1 if ring == 0 else 8
		for k in tries:
			var a := TAU * k / tries + ring * 0.7
			var p: Vector3 = want + (side * cos(a) + Vector3.UP * sin(a) * 0.4) * ring * 60.0
			if _arrival_free(p, inward, r):
				return p
	return want


func _arrival_free(p: Vector3, inward: Vector3, r: float) -> bool:
	# The spot itself and 60 m ahead (ships arrive drifting inward).
	for q in [p, p + inward * 60.0]:
		for rk in arena.rocks_near(q):
			if (q - rk[0]).length() < rk[1] + r + ARRIVE_CLEAR:
				return false
	for id in arena.ships:
		var o = arena.ships[id]
		if is_instance_valid(o) and o.alive and o.global_position.distance_to(p) < o.radius + r + ARRIVE_CLEAR:
			return false
	return true


@rpc("authority", "call_local", "unreliable")
func _jump_flash(a: Vector3, b: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if arena.has_method("_flash"):
		arena._flash(a, Color("9fd8ff"), 40.0, 0.8)
		arena._flash(b, Color("9fd8ff"), 40.0, 0.8)


# --- Meteor fields ----------------------------------------------------------------
# G 2026-12-10: fields like FTL, "constantly bombarded, lightly shielded ships
# massively endangered", clearly different from single asteroids. Every ship
# inside a field draws rocks at random moments (mean rate per minute from the
# field; bigger hulls a bit more), flying in along the field's drift. They are
# real shots of nobody's team: shields take them, point defence pops them.
const METEOR_LEAD := 330.0         # metres out they appear
var _meteor_t: Dictionary = {}     # ship_id -> seconds to the next rock


## The meteor field at a world position, or {}.
func storm_at(pos: Vector3) -> Dictionary:
	var st := system(system_of(pos))
	var local: Vector3 = pos - st.offset
	for f in st.get("storms", []):
		if local.distance_to(f.pos) < f.radius:
			return f
	return {}


func _step_storm(s: Node, st: Dictionary, local: Vector3, delta: float) -> void:
	var field := {}
	for f in st.get("storms", []):
		if local.distance_to(f.pos) < f.radius:
			field = f
			break
	if field.is_empty():
		_meteor_t.erase(s.ship_id)
		return
	var gap: float = 60.0 / (float(field.rate) * clampf(s.radius / 12.0, 1.0, 2.5))
	var t: float = _meteor_t.get(s.ship_id, randf() * gap) - delta
	if t > 0.0:
		_meteor_t[s.ship_id] = t
		return
	_meteor_t[s.ship_id] = -log(maxf(randf(), 0.02)) * gap
	var w: Dictionary = Defs.WEAPONS.meteor
	var spd: float = Clarity.speed(w)
	var flow := Vector3(cos(field.drift), randf_range(-0.25, 0.25), sin(field.drift)).normalized()
	var side := flow.cross(Vector3.UP).normalized()
	var from: Vector3 = s.global_position - flow * METEOR_LEAD + side * randf_range(-120.0, 120.0) + Vector3(0, randf_range(-60.0, 60.0), 0)
	var flight := METEOR_LEAD / spd
	var aim: Vector3 = s.global_position + s.velocity * flight + Vector3(randf_range(-1, 1), randf_range(-0.5, 0.5), randf_range(-1, 1)) * s.radius * 0.8
	arena.fire_hazard("meteor", from, (aim - from).normalized() * spd, s.ship_id)


## Pulsar: the sweeping beam empties shields (ion) of ships it crosses.
## Everything else space does to ships: Phenomena.step. Wormholes: here.
func _step_hazards(delta: float) -> void:
	if phenomena:
		phenomena.step(delta)
	var now: float = arena.match_rules.clock if arena.match_rules else arena._time
	_wormhole_news(now)
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or s.design.get("base", false):
			continue
		var sys := system_of(s.global_position)
		var st := system(sys)
		var local: Vector3 = s.global_position - st.offset
		_step_storm(s, st, local, delta)
		_step_wormhole(s, sys, local, now)
		if st.type == "pulsar":
			var ang := TAU * fmod(now / PULSAR_PERIOD, 1.0)
			var beam := Vector2(cos(ang), sin(ang))   # (x, z), matches the visual (rotation.y = -ang)
			var flat := Vector2(local.x, local.z)
			if flat.length() > 150.0 and absf(local.y) < 200.0:
				var cross := beam.x * flat.y - beam.y * flat.x
				if absf(cross) < 40.0 and beam.dot(flat) > 0.0:
					if s.shield_hp > 0.0:
						for a in s.shield_arc_hp.size():
							if s.shield_arc_hp[a] > 0.0:
								s.damage_shield(9999.0, a)
					Supply.drain_energy(s, 1.0, "shield")


## An open wormhole takes any ship that flies into its mouth to the other
## end (the Core too: a carried Core always shows anyway).
func _step_wormhole(s: Node, sys: int, local: Vector3, now: float) -> void:
	if now < float(_worm_cd.get(s.ship_id, -1.0)):
		return
	for w in data.get("wormholes", []):
		if now < float(w.open) or now >= float(w.close):
			continue
		var to := -1
		var exit := Vector3.ZERO
		if w.a == sys and local.distance_to(w.pos_a) < WORMHOLE_REACH + s.radius:
			to = w.b
			exit = w.pos_b
		elif w.b == sys and local.distance_to(w.pos_b) < WORMHOLE_REACH + s.radius:
			to = w.a
			exit = w.pos_a
		if to < 0:
			continue
		_worm_cd[s.ship_id] = now + 8.0
		var out_dir: Vector3 = s.velocity.normalized() if s.velocity.length() > 1.0 else Vector3.FORWARD
		var old: Vector3 = s.global_position
		var arrive: Vector3 = to_world(to, exit) + out_dir * (WORMHOLE_REACH + s.radius + 60.0)
		s.global_position = arrive
		arena.log_event("wormhole", {"ship": s.display_name(), "team": s.team, "from": system(sys).name, "to": system(to).name})
		_jump_flash.rpc(old, arrive)
		if arena.get("match_rules") and to != sys:
			arena.match_rules.on_jump(s, sys, to)
		for peer in arena.crew:
			var c = arena.crew[peer]
			if c.get("ship", 0) == s.ship_id or c.get("walk", 0) == s.ship_id:
				arena._tile_notice_to(peer, "WORMHOLE", "Through the wormhole to %s" % ("the far side of " + system(to).name if to == sys else system(to).name))
		return


## Everyone hears about wormholes: announced ones 60 s ahead, random ones
## when they open, every kind when it collapses.
func _wormhole_news(now: float) -> void:
	var ws: Array = data.get("wormholes", [])
	for i in ws.size():
		var w: Dictionary = ws[i]
		if w.get("kind", "") == "permanent":
			continue
		var where: String = system(w.a).name if w.a == w.b else "%s and %s" % [system(w.a).name, system(w.b).name]
		var steps := [["warn", float(w.get("warn", w.open)), "A wormhole is forming between %s: it opens in %d s." % [where if w.a != w.b else "two far points of " + where, int(Gen.WORM_WARN)]],
			["open", float(w.open), "A wormhole opened, linking %s." % (where if w.a != w.b else "two far points of " + where)],
			["close", float(w.close) - 20.0, "The wormhole linking %s is collapsing (20 s)." % where]]
		for st in steps:
			var key := "%d_%s" % [i, st[0]]
			if _worm_news.has(key) or now < float(st[1]):
				continue
			_worm_news[key] = true
			if st[0] == "warn" and w.kind != "announced":
				continue
			for peer in arena.crew:
				arena._tile_notice_to(peer, "WORMHOLE", st[2])
			if arena.crew.is_empty():
				print("[galaxy] WORMHOLE: %s" % st[2])


## Open wormholes now: [{a, b, pos_a, pos_b, close}] (HUD, bots).
func open_wormholes() -> Array:
	var now: float = arena.match_rules.clock if arena.match_rules else 0.0
	var out: Array = []
	for w in data.get("wormholes", []):
		if now >= float(w.open) and now < float(w.close):
			out.append(w)
	return out
