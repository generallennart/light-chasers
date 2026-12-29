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
const JUMP_ARRIVE_IN := 850.0       # arrive this far inside the target's jump point: beyond JUMP_RANGE, so Space there cruises instead of jumping back (QA r8)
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
## Space-big: on long open legs (gate to gate) the pulse keeps climbing to
## LONG_MULT after LONG_DELAY s more of open space, over LONG_RAMP s. Any
## mass shadow drops it back like the pulse, so arrivals stay readable.
const LONG_MULT := 110.0
const LONG_REF := 130000.0          # m: systems bigger than this climb past LONG_MULT in proportion
const LONG_DELAY := 4.0
const LONG_RAMP := 6.0
## Cruise floor (QA R18 item 4, vision 2026-12-23, provisional): big ships
## are slow to turn and slow in a fight, not slow to travel. While cruising,
## a ship whose own top speed is under CRUISE_REF_TOP cruises as if it had
## that top. The floor eases in over CRUISE_FLOOR_RAMP s, so mass is still
## felt at the start of a cruise. Bots cruise through the same call.
## Guard: --travel-bench (worst offered preset <= 1.5x the Dart's time).
const CRUISE_REF_TOP := 20.0        # m/s; the Dart's own top is ~25.7
const CRUISE_FLOOR_RAMP := 6.0      # s of cruise before the full floor
const CRUISE_FLOOR_MAX := 8.0       # never more than this times the own cruise
static var cruise_floor_on := not "--no-cruise-floor" in OS.get_cmdline_user_args()   # dev: the old speeds, for comparison
const WORMHOLE_REACH := 220.0       # fly this close to an open mouth to pass
const WORM_TRANSIT := 6.5            # s: the transit (G v0.15, vision 5-8 s); the ship is moved halfway
const PULSAR_PERIOD := 40.0         # seconds per sweep
const PULSAR_WARN := 5.0            # seconds of glow before the beam passes

var arena: Node
var data: Dictionary = {}
var recipe: Dictionary = {}   # this map as it started, to keep it after the match (GalaxyLib)
var built := false
## Host and clients (synced): team -> PackedByteArray, 1 = type known.
var known: Dictionary = {}
## team -> {system: {"ore": ore_now(), "nests": nests_now(), "finds": .., "shop": ..}}: what the team's
## last ship there saw. The map never tells more (vision, 25 Dec: a live number
## would betray who mines or raids far away).
var last_seen: Dictionary = {}
## team -> {system: true}: another team's home site one of its ships came near.
## It lies as far from every Outpost, so its place would give the Outpost away.
var sites_seen: Dictionary = {}
var _was_at: Dictionary = {}   # host: team -> {system: true}, the step before
## Host: team -> PackedFloat32Array survey seconds per system.
var surveyed: Dictionary = {}
## Synced: team -> Survey Data (the research counter).
var survey_data: Dictionary = {}
var _data_told := {}   # team -> its first survey line said what the number is for
## Synced: team -> Array of enemy ship ids that team's sensors see now.
var contacts: Dictionary = {}
var wrecks_seen: Dictionary = {}   # team -> ids of the wrecks its sensors see now (every peer; no memory, like ships)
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
var belts: BeltField
var _moving_nodes: Array = []        # [node, system, feature]
var _gate_nodes: Array = []          # [gate, label, local pos, system, eaten since (-1)]
var _planet_nodes: Array = []        # [node, system, planet]: worlds a black hole is eating
var _centre_nodes: Dictionary = {}   # system -> Centre node (binary stars move)
var _worm_nodes: Array = []          # [mouth node a, mouth node b] per wormhole
var _worm_cd: Dictionary = {}        # ship_id -> time it may pass again
var _worm_news: Dictionary = {}
var _tangle_cd: Dictionary = {}      # ship_id -> time it may pass a throat again
var _tangle_told: Dictionary = {}    # "ship:what" -> told already
var _tangle_fog := -2                # hollow the camera's fog is tinted for (-1 none)
var _tangle_route_cache: Dictionary = {}      # "<index>_<step>" -> told already


func setup_host(seed_value: int, settings: Dictionary, players: int) -> void:
	settings = settings.duplicate()
	var keep: bool = _keeps_last_cool() and not settings.has("recipe")   # a saved galaxy stays as it is
	if keep and not settings.has("avoid_cool"):
		settings["avoid_cool"] = FileAccess.get_file_as_string(LAST_COOL_FILE).strip_edges() if FileAccess.file_exists(LAST_COOL_FILE) else ""
	data = Gen.generate(seed_value, settings, players)
	if keep:
		_remember_cool()
	if arena and arena.get("tutorial"):
		arena.tutorial.shape_galaxy(data)   # Flight School: an Exchange next to home
	data["settings"] = settings.duplicate()
	data["players"] = players
	_init_team_state()
	_build()


## Vision (features-big): never the same standout twice in a row. The host
## remembers this match's standout and the next galaxy avoids it (settings
## "avoid_cool", which travels to clients in data.settings so they build the
## same map). Fixed-seed runs (--seed=, tutorial) stay reproducible.
const LAST_COOL_FILE := "user://last_cool.txt"


func _keeps_last_cool() -> bool:
	if FirstStart.running or (arena and arena.get("tutorial")):
		return false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			return false
	return true


## Was someone of your team near the cool thing of this label's system? Until
## then its name is one of the three in view, however far off it is (vision 24
## Dec: on one galaxy in three nobody would have noticed it).
const COOL_MET := 5000.0     # m
var _cool_seen := {}         # system id -> true: a picture of every peer's own
func _cool_met(l: Label3D) -> bool:
	var sid: int = l.get_meta("cool")[0]
	if not _cool_seen.has(sid) and arena and arena.crew.has(multiplayer.get_unique_id()):
		var team: int = arena.crew[multiplayer.get_unique_id()].team
		var f: Dictionary = l.get_meta("cool")[1]
		var root := l.get_parent().get_parent() as Node3D
		for sh in arena.ships.values():
			if sh.team != team or not sh.alive or sh.stowed or ship_system(sh) != sid:
				continue
			var at: Vector3 = sh.global_position
			var spot := l.global_position
			if f.has("a") and root:
				spot = Geometry3D.get_closest_point_to_segment(at, root.to_global(f.a), root.to_global(f.b))
			if at.distance_to(spot) < COOL_MET + (0.0 if f.has("a") or f.kind == "dyson_plates" else float(f.get("radius", 0.0))):
				_cool_seen[sid] = true
				break
	return _cool_seen.has(sid)


func _remember_cool() -> void:
	var name := ""
	for sid in data.get("cool", []):
		name = str(data.systems[int(sid)].get("cool", ""))
		if name != "":
			break
	var f := FileAccess.open(LAST_COOL_FILE, FileAccess.WRITE)
	if f:
		f.store_string(name)


func _ready() -> void:
	if not multiplayer.is_server():
		_request_data.rpc_id(1)
	var late := LabelPass.new()
	late.galaxy = self
	late.process_priority = 60   # after the HUD, the target window and the lesson card (tutor_hud 50)
	add_child(late)


## The world labels are placed last in the frame, by where the camera and the
## HUD are NOW. Placed with the rest of the galaxy they knew last frame's HUD,
## and a target window that had just opened had a label across it (24 Dec).
class LabelPass extends Node:
	var galaxy: Node

	func _process(_delta: float) -> void:
		if galaxy.built:
			galaxy._declutter_labels()


@rpc("any_peer", "reliable")
func _request_data() -> void:
	if multiplayer.is_server() and built:
		_receive_data.rpc_id(multiplayer.get_remote_sender_id(), data.seed, data.settings, data.players)
		_sync_state.rpc_id(multiplayer.get_remote_sender_id(), known, survey_data, last_seen, sites_seen)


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
						# Rough home help: the neighbours come scouted (2 = known
						# from the gift, not visited: whose home it is stays
						# unknown until someone goes there, vision 19 Dec).
						if k[n] == 0:
							k[n] = 2
		known[t] = k
		surveyed[t] = sv
		survey_data[t] = 0
		contacts[t] = []


func system_count() -> int:
	return data.get("systems", []).size()


## Before the galaxy data arrives (a LAN client's first frames) there is no
## system: callers get an empty stand-in, so HUDs and checks just find
## nothing instead of erroring.
const NO_SYSTEM := {"id": -1, "name": "", "type": "", "offset": Vector3.ZERO, "links": [], "jumps": {},
		"homes": [], "pockets": [], "features": [], "planets": [], "storms": [], "finds": [], "ly": Vector2.ZERO}

func system(i: int) -> Dictionary:
	var all: Array = data.get("systems", [])
	if all.is_empty():
		return NO_SYSTEM
	return all[clampi(i, 0, all.size() - 1)]


## Which system a world position is in (by X band). Interiors (far below)
## count as nothing: ask with the ship's position instead.
func system_of(pos: Vector3) -> int:
	if data.is_empty():
		return 0
	if Space.STACKED:
		# Stacked systems share coordinates: a bare position names no
		# system. Count the caller (galaxy test fails on any) and guess
		# the viewed system so nothing crashes.
		var st := get_stack()
		var k: String = ("%s:%d" % [str(st[1].source).get_file(), st[1].line]) if st.size() > 1 else "?"
		if not stack_guesses.has(k):
			print("[space-local] system_of(position) in stacked space from ", k)
		stack_guesses[k] = int(stack_guesses.get(k, 0)) + 1
		return maxi(view_system, 0)
	# Systems sit on a grid and differ in size: the one whose edge is
	# nearest owns the point (inside a disc that is always its own system).
	var best := 0
	var best_d := INF
	var i := 0
	for s in data.systems:
		var d: float = Vector2(pos.x - s.offset.x, pos.z - s.offset.z).length() - Gen.radius_of(s)
		if d < best_d:
			best_d = d
			best = i
		i += 1
	return best


## The system a Core (match_rules.cores[t]) is in: its synced "sys", or
## (an old save without one) a guess from its position.
static func core_system(galaxy: Node, c: Dictionary) -> int:
	var sy := int(c.get("sys", -1))
	return sy if sy >= 0 else galaxy.system_of(c.get("pos", Vector3.ZERO))


func to_world(sys: int, local: Vector3) -> Vector3:
	return system(sys).offset + local


## SPACE-LOCAL (specs/system-local-coords.md): the system a ship (or any
## node carrying "system") is in. The ship's own id is the truth; reading it
## off the position is the stage-A fallback for nodes without one.
func ship_system(n: Node) -> int:
	if n == null:
		return -1
	var v = n.get("system")
	if v != null and int(v) >= 0:
		return int(v)
	return system_of(n.global_position)


## The ONE way to move a ship into a system (spawn, jump, wormhole,
## emergency jump, hangar launch, respawn). pos is in that system's frame
## (what to_world/jump_point/outpost_pos return), so it stays right once
## every system is stacked at the origin (stage B).
func place(ship: Node, sys: int, pos: Vector3) -> void:
	ship.system = sys
	ship.global_position = pos


## Stage-A audit (host): a ship whose system id disagrees with where it
## stands was moved past place(). Counted per reason; --galaxy-test fails
## on any. Interiors/stowed ships far below are skipped.
var stack_guesses: Dictionary = {}   # "file:line" -> count (stacked: callers still asking by position)
var system_mismatches: Dictionary = {}   # "name: had X at Y" -> count
var _audit_t := 0.0

func _audit_systems(delta: float) -> void:
	_audit_t -= delta
	if _audit_t > 0.0 or arena == null or Space.STACKED:
		return
	_audit_t = 1.0
	for sh in arena.ships.values():
		if not is_instance_valid(sh) or not sh.alive or sh.get("stowed") or sh.global_position.y < -20000.0:
			continue
		var at := system_of(sh.global_position)
		if sh.system != at:
			var k := "%s: had %d at %d" % [sh.display_name(), sh.system, at]
			if not system_mismatches.has(k):
				print("[space-local] system mismatch ", k)
			system_mismatches[k] = int(system_mismatches.get(k, 0)) + 1
			sh.system = at   # heal, so one slip is reported once


func local_of(pos: Vector3) -> Vector3:
	if Space.STACKED:
		return pos   # every system sits at the origin
	return pos - system(system_of(pos)).offset


func home_system(team: int) -> int:
	for s in data.systems:
		if team in s.homes:
			return s.id
	return 0


func outpost_pos(team: int) -> Vector3:
	var s := system(home_system(team))
	return s.offset + s.outposts.get(team, Vector3.ZERO)


## The scouting line: names the standout (s.cool) the map hinted at as
## SOMETHING UNUSUAL (vision 2026-12-18; voice in docs/hud-voice.md).
static func discovery_line(s: Dictionary) -> String:
	var tname := str(Gen.TYPES[s.type].name)
	var line := "Discovered %s: %s" % [s.name, tname]
	var cool := str(s.get("cool", ""))
	if cool == "":
		return line
	if cool.to_lower() == tname.to_lower():
		return line   # the type itself is the standout: its name says it
	return line + " · unusual: " + cool


func is_known(team: int, sys: int) -> bool:
	var k = known.get(team)
	return k != null and sys < k.size() and k[sys] >= 1


## Your team has been there (or it is your home): only then do homes,
## traders and pirates show on its card and map (vision 19 Dec: no enemy
## home is named or marked before you go).
func visited(team: int, sys: int) -> bool:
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
## systems; [] when b can't be reached that way. For a ship: round systems that
## would rot it, where there is a way round.
func route(a: int, b: int, ship: Node = null) -> Array:
	if ship:
		var way := _route(a, b, ship)
		if not way.is_empty() or a == b:
			return way
	return _route(a, b, null)


## A bot sends no ship without shields into strange matter (vision, 24 Dec).
func rots(ship: Node, sys: int) -> bool:
	return phenomena != null and phenomena.rots(ship, system(sys))


func _route(a: int, b: int, ship: Node) -> Array:
	var prev := {a: -1}
	var queue := [a]
	while not queue.is_empty():
		var c: int = queue.pop_front()
		if c == b:
			break
		for n in system(c).links:
			if not prev.has(n) and not no_entry(n) and not (ship and rots(ship, n)):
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
func nearest_jump(pos: Vector3, in_sys := -1) -> Array:
	var sys := system_of(pos) if in_sys < 0 else in_sys
	var best := -1
	var best_d := INF
	for to in system(sys).links:
		var d := pos.distance_to(jump_point(sys, to))
		if d < best_d:
			best_d = d
			best = to
	return [best, best_d]


# --- Building the world (host and clients, same seed = same world) --------------

## Testing pick (lobby "System types (test): Pick"): one notice on each peer
## saying what was generated, and which ticked types were not (swapped off
## the only route between homes, or no room), so a tester never hunts for
## a system that isn't there.
func pick_summary() -> String:
	var picked: Array = Gen.picked_types(Net.settings)
	if picked.is_empty():
		return ""
	var made := {}
	for sy in data.systems:
		made[str(sy.type)] = true
	var names := func(keys: Array) -> String: return ", ".join(keys.map(func(k): return str(Gen.TYPES[k].name)))
	var got: Array = picked.filter(func(k): return made.has(k))
	var missing: Array = picked.filter(func(k): return not made.has(k))
	var txt := "This galaxy has %s." % (names.call(got) if not got.is_empty() else "none of the ticked types")
	var swapped: Array = []
	for sw in data.get("pick_swaps", []):
		if str(sw[0]) in missing and not str(sw[0]) in swapped:
			swapped.append(str(sw[0]))
	if not swapped.is_empty():
		txt += " %s swapped for a safer system (it sat on the only route between homes)." % names.call(swapped)
	var rest: Array = missing.filter(func(k): return not k in swapped)
	if not rest.is_empty():
		txt += " Not generated: %s (too few systems, or a type that only appears when forced)." % names.call(rest)
	return txt


func _pick_notice() -> void:
	var txt := pick_summary()
	if txt == "":
		return
	print("[galaxy] test pick: ", txt)
	await get_tree().create_timer(4.0).timeout
	if is_instance_valid(arena) and arena.has_method("_tile_notice"):
		arena._tile_notice("TEST GALAXY", txt)

func _build() -> void:
	built = true
	# Before anything in the match changes it.
	recipe = Gen.to_recipe(data, str(data.get("settings", {}).get("recipe", {}).get("title", "")))
	if "--map-hash" in OS.get_cmdline_user_args():   # LAN check: every machine built the same map
		print("[galaxy] map %d" % hash(var_to_str([data.systems, data.lanes, data.wormholes])))
	print("[galaxy] built %d systems, seed %d, %d teams: %s" % [data.systems.size(), data.seed, data.teams, ", ".join(data.systems.map(func(x): return str(x.type)))])
	_pick_notice.call_deferred()
	# Sky, ambient and fill lights come from the art (WorldArt.set_mood per
	# system type, see _apply_mood); the star light stays here because it
	# follows the real star body.
	_sun = DirectionalLight3D.new()
	_sun.light_energy = 1.1
	add_child(_sun)
	var headless := DisplayServer.get_name() == "headless"
	phenomena = Phenomena.new(self)
	belts = BeltField.new(self)   # solid belt boulders, from the seed (before scenery: art draws from it)
	StarActivity.clock_fn = phenomena.clock   # art: sun loops drawn on the synced clock (they burn)
	HoleWatch.growth_fn = phenomena.hole_growth   # art: devourer holes drawn at their grown size
	add_child(phenomena)
	if DisplayServer.get_name() != "headless" and data.systems.any(func(s): return VoidSight.here(s)):
		var streaks := VoidSight.new()
		streaks.galaxy = self
		add_child(streaks)
	if not headless:
		add_child(SpaceSound.new(self))   # sound of the phenomena (client)
		add_child(DangerSound.new(self))   # ... and of what they are about to do to you
		add_child(RockSound.new(self))   # ... and of the rock on your way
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
		NestRock.add(s)
		CacheRack.add(s)
		_build_rocks(s, rocks_root, headless)
		if not headless:
			for q in s.nest_rocks:
				rocks_root.add_child(NestMoor.make(arena, s.offset + q[0], s.offset + q[1], NestRock.R, NestRock.turn_of(q[0]), s.id, _rock_at(s.offset + q[1])))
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


func _rock_at(world: Vector3) -> Node3D:
	for i in range(arena.rocks.size() - 1, -1, -1):
		if (arena.rocks[i][0] as Vector3).is_equal_approx(world):
			return arena.rock_nodes[i]
	return null


func _build_rocks(s: Dictionary, root: Node3D, headless: bool) -> void:
	for gi in s.rocks.size():
		var r: Array = s.rocks[gi]
		var world: Vector3 = s.offset + r[0]
		var kind: String = r[6] if r.size() > 6 else "plain"
		var moving: bool = r.size() > 7 and not (r[7] as Dictionary).is_empty()
		arena.rocks.append([world, r[1]])
		arena.rock_info.append({"system": s.id, "material": r[2], "amount": r[3], "max_amount": r[3],
			"size": r[4], "pocket": r[5], "kind": "rock", "rock_kind": kind, "motion": moving, "gen_index": gi,
			"skin": rock_skin(r, kind) * Basis.from_scale(rock_body(r, kind))})
		var node: Node3D = null
		if not headless:
			node = CacheRack.make(arena, world) if kind == "rack" else _rock_node(r, kind)
			node.position = world
			root.add_child(node)
		arena.rock_nodes.append(node)
	# Planets and stars are bodies (Phenomena.bodies_near), not rocks.
	for g in s.gas:
		arena.gas_clouds.append({"pos": s.offset + g[0], "radius": g[1], "material": g[2], "amount": g[3], "system": s.id})


## Proportions by shape. The longest side stays near the collision sphere: what
## looks solid is solid, and nothing solid is much bigger than it looks.
const ROCK_SHAPES := {"slab": Vector3(1.2, 0.5, 1.05), "shard": Vector3(0.6, 0.65, 1.25),
	"spire": Vector3(0.6, 1.25, 0.6), "round": Vector3(1.0, 0.95, 1.0)}

## Turn, proportions and size of a rock: the drawn model and the lump of chunks
## it becomes when cut (Asteroids) both follow it, on the server too.
static func rock_skin(r: Array, kind: String) -> Basis:
	var rk: Dictionary = SystemTypes.ROCK_KINDS.get(kind, SystemTypes.ROCK_KINDS.plain)
	var rs := _rock_seed(r)
	var spin := Vector3(fposmod(rs * 0.37, TAU), fposmod(rs * 0.11, TAU), fposmod(rs * 0.53, TAU))
	return Basis.from_euler(spin) * Basis.from_scale(ROCK_SHAPES.get(rk.shape, Vector3.ONE) * float(r[1]))


## Half the width, height and depth of the eight sculpted rocks, measured on the
## models (assets rock_0 to rock_7, unit size), and which one this rock wears.
const ROCK_BODIES := [Vector3(0.92, 0.77, 0.98), Vector3(0.84, 0.79, 1.0), Vector3(0.96, 0.74, 0.98), Vector3(1.0, 0.73, 0.98),
	Vector3(0.84, 0.8, 1.0), Vector3(0.88, 0.83, 0.97), Vector3(1.0, 0.76, 0.9), Vector3(0.96, 0.65, 0.9)]
static func rock_body(r: Array, kind: String) -> Vector3:
	var v := posmod(_rock_seed(r), WorldArt.ROCK_VARIANTS)
	if v >= 4 and not SystemTypes.ROCK_KINDS.get(kind, SystemTypes.ROCK_KINDS.plain).crystals:
		v -= 4   # as WorldArt.rock picks
	return ROCK_BODIES[v]


static func _rock_seed(r: Array) -> int:
	return int(absf(r[0].x) * 13.0 + absf(r[0].z) * 7.0 + absf(r[0].y) * 3.0)


const SPECK := 2800.0   # so many times its radius away a rock is half a pixel wide, and each is a draw of its own

## A rock's look by kind (system_types ROCK_KINDS): shape first (round,
## slab, shard, spire, lumpy), then brightness, then a muted tint (G is
## colourblind: colour is never the only cue). Sculpted models from the art.
func _rock_node(r: Array, kind: String) -> Node3D:
	var rk: Dictionary = SystemTypes.ROCK_KINDS.get(kind, SystemTypes.ROCK_KINDS.plain)
	var rs := _rock_seed(r)
	var tint: Color = Color("6f6860").lerp(rk.tint, 0.55)
	tint = tint.lightened(rk.bright) if rk.bright > 0.0 else tint.darkened(-rk.bright)
	var holder := Node3D.new()
	var model := WorldArt.rock(r[1], rs, tint, rk.crystals)
	model.basis = rock_skin(r, kind)
	holder.add_child(model)
	for m: GeometryInstance3D in model.get_children():
		m.visibility_range_end = maxf(float(r[1]) * SPECK, 4000.0)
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
	if s.has("tangle"):
		_build_tangle(s, root)
	# The middle: star, binary, gas ball, black or white hole (Phenomena art).
	var centre := PhenomenaArt.centre(s)
	root.add_child(centre)
	_centre_nodes[s.id] = centre
	var R: float = Gen.radius_of(s)
	if s.type == "pulsar":
		var beam := PhenomenaArt.pulsar_beams(R, TAU * PULSAR_WARN / PULSAR_PERIOD)
		root.add_child(beam)
		_pulsar_nodes[s.id] = beam
	# Beams that sweep name themselves (vision 23 Dec: what kills has a name).
	if DisplayServer.get_name() != "headless":
		if s.type == "pulsar":
			_sweep_label(root, s, SweepWarn.PULSAR_LINE, 0, Color(0.85, 0.92, 1.0))
		elif "jets" in SystemTypes.T[s.type].effects:
			for k in 2:
				_sweep_label(root, s, SweepWarn.JET_LINE, k, Color(1.0, 0.72, 0.5))
	if s.has("rock_site"):
		if DisplayServer.get_name() != "headless":
			var lamps := GiantAsteroid.site_marks(int(s.rock_site.giant))
			root.add_child(lamps)
			lamps.transform = GiantAsteroid.at(GiantAsteroid.of(s))
		_name_site(root, s.rock_site, GiantAsteroid.of(s).pos, GiantAsteroid.ROUND)
	# Worlds: real surfaces (art), the gameplay kind picks the look.
	for p in s.planets:
		var to_star: Vector3 = -(p[0] as Vector3).normalized() if (p[0] as Vector3).length() > 1.0 else Vector3.UP
		var pl := WorldArt.planet(p[1], p[2], to_star, SystemTypes.PLANETS[p[3]].art)
		pl.position = p[0]
		root.add_child(pl)
		for si in s.get("sites", []):
			if si.world == s.planets.find(p):
				_mark_site(root, pl, si, float(p[1]))
		if p.size() >= 5:
			_planet_nodes.append([pl, s.id, s.planets.find(p)])
		if p[3] == "gas":
			var gl := PhenomenaArt.label("GAS GIANT · crushing deep inside", p[0] + Vector3(0, float(p[1]) * 1.3, 0), Color(0.85, 0.8, 0.7))
			gl.set_meta("body_local", p[0])   # the leader dot sits on the world
			root.add_child(gl)
	# A blue giant's radiation zone names itself on its edge (vision disc
	# group point 3), placed like a ring label: on the edge where you look.
	var strange := Gen.strange_wind(s)
	if (Gen.GIANT_RAD.has(str(s.type)) or strange > 0.0) and DisplayServer.get_name() != "headless":
		var rz := maxf(Gen.giant_zone(s), strange)
		var zl := PhenomenaArt.label(PhenomenaArt.STRANGE_WIND_LINE if strange > 0.0 else PhenomenaArt.RAD_ZONE_LINE, Vector3(rz, rz * 0.01, 0), Color(1.0, 0.72, 0.86) if strange > 0.0 else Color(0.7, 0.85, 1.0))
		if strange > 0.0:
			zl.set_meta("namesake", true)
		zl.set_meta("ring_f", {"kind": "rad_zone", "mid": rz, "width": rz * 0.06, "inner": rz * 0.97, "radius": rz})
		root.add_child(zl)
	# Features: nebulae, storms, comets, strings, plates...
	for fi in s.features.size():
		var f: Dictionary = s.features[fi]
		if f.kind == "rings" and DisplayServer.get_name() != "headless" and int(f.get("planet", -1)) >= 0 and int(f.planet) < s.planets.size():
			# The ring band itself (art); its ice rocks are pockets.
			var pp: Array = s.planets[int(f.planet)]
			var ts: Vector3 = -(pp[0] as Vector3).normalized() if (pp[0] as Vector3).length() > 1.0 else Vector3.UP
			var band := PhenomenaArt.planet_rings(f, float(pp[1]), ts, int(pp[2]))
			band.position = pp[0]
			root.add_child(band)
			continue
		if f.kind in ["rings", "gas_flash"]:
			continue
		if f.kind == "belt":
			# The asteroid belt band round the star (art's look; its far specks
			# are visual only, the real rocks are its mining pockets).
			if DisplayServer.get_name() != "headless":
				var belt := PhenomenaArt.belt(f, int(s.id) * 31 + fi, s)
				root.add_child(belt)
				if belts:
					belt.add_child(BeltBoulders.make(belts, int(s.id)))   # art: the real boulders, on their bodies
				# A shattered belt (broken arcs, shards) says so: name plus what
				# it does to you, from the system's own tl;dr (vision, art r1).
				# A disc's ring is ROCK RING (PhenomenaArt.belt_line, one source).
				var btxt := PhenomenaArt.belt_line(f)
				var bl := PhenomenaArt.label(btxt, Vector3(float(f.mid), float(f.width) * 0.15, 0), Color(0.8, 0.75, 0.65))
				# The declutter moves it each frame to the band where you look,
				# on an arc (never a gap), with a leader down to the rocks.
				bl.set_meta("ring_f", f)
				bl.set_meta("region_f", f)
				if NAMESAKE.get(str(s.type), "") == "belt" and not f.has("trio"):
					bl.set_meta("namesake", true)
				root.add_child(bl)
				for at: Vector3 in (BeltField.trio_spots(f) if f.has("trio") else []):
					var ol := PhenomenaArt.label(PhenomenaArt.ORE_LINE, at + Vector3(0, float(f.trio.r) * 0.3, 0), Color(0.86, 0.84, 0.78))
					ol.set_meta("body_local", at)
					ol.set_meta("namesake", true)   # what this system is about
					root.add_child(ol)
			continue
		if f.kind == "burn_ring" and DisplayServer.get_name() != "headless":
			# A feeding hole's burning disc names itself like a belt does
			# (vision: every hazard has its world line), hung over the band
			# where you look, on an arc, never over an infall stream.
			var rl := PhenomenaArt.label(PhenomenaArt.belt_line(f), Vector3(float(f.get("mid", f.radius)), float(f.get("width", 0.0)) * 0.15, 0), Color(1.0, 0.72, 0.5))
			rl.set_meta("ring_f", f)
			rl.set_meta("region_f", f)
			root.add_child(rl)
		var fnode := PhenomenaArt.feature(f, s.id)
		if _in_region(f, Vector3.INF) != null:
			for ch in fnode.get_children():
				if ch is Label3D:
					ch.set_meta("region_f", f)
		if f.kind in ["wandering_bh", "primordial_bh"] and s.features.any(func(q): return q.has("arm") or PhenomenaArt.REGION_NAME.has(str(q.kind))):
			PhenomenaArt.lens_among_gas(fnode)
		if str(f.kind) == "dust" and str(s.type) == "wolf_rayet" and f.get("shell", false):
			# The Wolf-Rayet's dust shell blows you outward (Phenomena.SHELL_WIND):
			# its own name on label, plate and map.
			for ch in fnode.get_children():
				if ch is Label3D:
					ch.text = PhenomenaArt.WIND_LINE
		# The cool thing this galaxy promised keeps its name in view.
		if int(s.id) in data.get("cool", []) and (str(f.kind) == Gen.cool_kind(s) or (Gen.cool_kind(s) == "" and str(f.kind) == "companion")):
			for ch in fnode.get_children():
				if ch is Label3D:
					ch.set_meta("cool", [int(s.id), f])
		root.add_child(fnode)
		if f.has("motion") or f.has("orbit") or str(f.kind) == "antimatter":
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
		_gate_labels.append([lbl, to, lbl.text])
		lbl.fixed_size = true
		lbl.pixel_size = 0.0012
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.modulate = Color("9fd8ff")
		lbl.position = jp + Vector3(0, 110, 0)
		lbl.set_meta("body_local", jp)
		root.add_child(lbl)
		if s.has("devour_at"):
			_gate_nodes.append([gate, lbl, jp, s.id, -1.0])
	# Pirate nests and merchant stations get a marker label (the ships and
	# buildings themselves are spawned by the match).
	if s.get("merchant", false) and s.has("station"):
		var st := Label3D.new()
		st.text = "%s EXCHANGE" % str(s.name).to_upper()
		st.fixed_size = true
		st.pixel_size = 0.0010
		st.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		st.modulate = Color("d8d4c8")
		st.position = s.station + Vector3(0, 60, 0)   # just over its mast: at 120 m it stood alone at the screen's top once you docked
		# A place you can dock at gives way like a hazard's name and never
		# vanishes (vision, 24 Dec: ASTEROID BELT had its place).
		st.set_meta("steps_aside", true)
		st.set_meta("body_local", s.station)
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
		c.set_meta("compass", true)   # yields to bodies and their labels (vision 19 Dec)
		c.set_meta("label_last", true)
		root.add_child(c)


func _storm_node(f: Dictionary, sys_id: int) -> Node3D:
	var n := Node3D.new()
	n.position = f.pos
	n.set_meta("storm", f)
	n.add_to_group("meteor_fields")
	var r: float = f.radius
	# Art's sculpted rocks and dust haze (WorldArt), filling the lobes.
	n.add_child(WorldArt.meteor_field(r, hash([sys_id, int(r)]), 320, CloudShape.lobes(StormShape.shape(f))))
	var lbl := Label3D.new()
	lbl.text = "METEOR FIELD · light ships die here"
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


## WorldArt.set_mood arguments for a system: [galaxy type, seed, system type]
## (perf: SkyBaker bakes the next system's sky ahead with the same look).
func sky_mood_args(sys: int) -> Array:
	var s := system(sys)
	var t: Dictionary = Gen.TYPES[s.type]
	return [str(t.get("mood", s.type)), data.seed * 31 + sys, s.type]


## The system a ship is about to reach: the far side of the nearest jump point
## or open wormhole mouth within `reach` metres, else -1 (SkyBaker).
func ahead_system(ship: Node, reach: float) -> int:
	if data.is_empty():
		return -1
	var nj := nearest_jump(ship.global_position, ship_system(ship))
	if int(nj[0]) >= 0 and float(nj[1]) < reach:
		return int(nj[0])
	var sys := ship_system(ship)
	var local: Vector3 = ship.global_position - system(sys).offset
	var now: float = arena.match_rules.clock if arena and arena.match_rules else 0.0
	for w in data.get("wormholes", []):
		if now >= float(w.close):
			continue
		if w.a == sys and local.distance_to(w.pos_a) < reach:
			return int(w.b)
		if w.b == sys and local.distance_to(w.pos_b) < reach:
			return int(w.a)
	return -1


## Light mood of the system the local player is in (bible "How the world looks").
func _apply_mood(sys: int) -> void:
	view_system = sys
	var s := system(sys)
	if DisplayServer.get_name() != "headless":
		var ma := sky_mood_args(sys)
		WorldArt.set_mood(arena if arena else get_parent(), ma[0], ma[1], Vector3.ZERO, ma[2])
	var t: Dictionary = Gen.TYPES[s.type]
	WorldArt.paint_light(_sun, t.star, float(t.get("light", 1.1)))
	WorldArt.paint_day(1.0 if s.type == "strange" else 0.0)
	for r in _roots.size():
		_roots[r].visible = r == sys
		_rock_roots[r].visible = r == sys
	if DisplayServer.get_name() != "headless":
		SkyBeacons.for_scene(arena if arena else get_parent()).set_beacons(sky_beacons(sys))


## Other systems seen from `viewed` (vision must 2: jumping keeps its sense of
## direction once only one system is drawn): [{sys, name, dir, brightness}].
## Linked systems sit exactly where their gate points; the rest by the galaxy
## map's light-year layout. Brightness by the star's light, dimmer with
## distance (0.25..1).
func sky_beacons(viewed: int) -> Array:
	var out: Array = []
	if data.is_empty():
		return out
	var here := system(viewed)
	for s in data.systems:
		if int(s.id) == viewed:
			continue
		var dir: Vector3
		if here.jumps.has(s.id):
			dir = (here.jumps[s.id] as Vector3).normalized()
		else:
			var d: Vector2 = (s.ly as Vector2) - (here.ly as Vector2)
			if d.length() < 0.001:
				continue
			d = d.normalized()
			dir = Vector3(d.x, 0.04 * sin(float(s.id) * 2.3), -d.y).normalized()
		var dist: float = ((s.ly as Vector2) - (here.ly as Vector2)).length()
		var light := float(Gen.TYPES[s.type].get("light", 1.0))
		var b := clampf(light * 0.8 / maxf(sqrt(maxf(dist, 0.1)), 0.6), 0.25, 1.0)
		out.append({"sys": int(s.id), "name": str(s.name), "dir": dir, "brightness": b})
	return out


# --- Client view -----------------------------------------------------------------

## Devourer: once the horizon passes the jump points the gates are pulled
## in and stretched toward the hole over a few seconds, then gone (art 20:07).
func _swallow_gates() -> void:
	if phenomena == null:
		return
	var t := Time.get_ticks_msec() / 1000.0
	for g in _gate_nodes:
		var gate: Node3D = g[0]
		if not is_instance_valid(gate) or not gate.visible:
			continue
		if float(g[4]) < 0.0:
			if not phenomena.jumps_eaten(system(int(g[3]))):
				continue
			g[4] = t
			(g[1] as Node3D).visible = false
		var k := clampf((t - float(g[4])) / 4.0, 0.0, 1.0)
		var e := k * k
		gate.position = (g[2] as Vector3) * (1.0 - 0.7 * e)
		gate.scale = Vector3(1.0 - 0.9 * e, 1.0 + 5.0 * e, 1.0 - 0.9 * e)
		if k >= 1.0:
			gate.visible = false


## Gate labels say it plainly once a lane leads into a lone black hole (a
## devourer finished): G wants several warnings before certain death.
var _gate_labels: Array = []   # [Label3D, to, normal text]
var _gate_label_t := 0.0

## The gate's name carries how far the gate is, not how long the lane behind it:
## a newcomer read "(6.9 ly)" as the way there and cruised 80 km past the gate
## (29 Dec). The light-years stand on the galaxy map.
func gate_label(to: int, normal: String, far := -1.0) -> String:
	if no_entry(to):
		return "JUMP > %s · LONE BLACK HOLE, NO WAY OUT" % system(to).name
	return normal if far < 0.0 else "JUMP > %s  (%s)" % [system(to).name, gate_far(far)]


## Whole kilometres from 10 km on: tenths only flicker at cruise speed.
static func gate_far(m: float) -> String:
	return "%d km" % roundi(m / 1000.0) if m >= 9950.0 else "%.1f km" % (m / 1000.0) if m >= 1000.0 else "%d m" % (roundi(m / 10.0) * 10)


## Where a cruise of this ship can end: [place, its word, how near is there].
func goals_of(ship: Node) -> Array:
	var sys := ship_system(ship)
	var goals: Array = system(sys).links.map(func(to): return [jump_point(sys, to), "gate", JUMP_RANGE])
	if system(sys).get("merchant", false) and system(sys).has("station"):
		goals.append([to_world(sys, system(sys).station), "Exchange", STATION_NEAR])
	var home: Node = arena.match_rules.home_base(ship.team) if arena.match_rules else null
	if home != null and home.alive and ship_system(home) == sys:
		goals.append([home.global_position, "Outpost", STATION_NEAR])
	return goals


## What this ship flies toward: [name, metres, how near counts as there], or
## ["", 0.0, 0.0] when neither a gate, an Exchange nor its own Outpost lies on
## its way. Speed counts, not the nose; standing still there is no way.
const ON_THE_WAY := 0.985   # cosine, about 10 degrees
func goal_ahead(ship: Node) -> Array:
	var out := ["", 0.0, 0.0]
	var v: Vector3 = ship.velocity
	if v.length() < 5.0:
		return out
	var goals := goals_of(ship)
	var best := ON_THE_WAY
	for g in goals:
		var d: Vector3 = g[0] - ship.global_position
		var c := v.normalized().dot(d.normalized())
		if c > best:
			best = c
			out = [g[1], d.length(), g[2]]
	return out


const STATION_NEAR := 900.0


## The number that stands on a gate's mark just now, for a gate about `m` away: the
## cruise words say the same one (at 3.6 km/s they read 6.5 beside 7.0 km).
var _marked_far: PackedFloat64Array = []
func far_on_mark(m: float) -> float:
	var best := m
	var off := 2000.0
	for f in _marked_far:
		if absf(f - m) < off:
			off = absf(f - m)
			best = f
	return best


func _refresh_gate_labels(delta: float) -> void:
	_gate_label_t -= delta
	if _gate_label_t > 0.0:
		return
	_gate_label_t = 0.25
	var mine: Node = null
	if arena != null and arena.controller != null:
		var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
		mine = arena.ships.get(int(me.get("ship", 0)) if int(me.get("ship", 0)) != 0 else int(me.get("walk", 0)))
	_marked_far.clear()
	for g in _gate_labels:
		var lbl = g[0]
		if not is_instance_valid(lbl):
			continue
		var far := -1.0
		if mine != null and lbl.is_visible_in_tree() or mine != null and lbl.has_meta("declutter_hidden"):
			far = mine.global_position.distance_to((lbl.get_parent() as Node3D).to_global(lbl.get_meta("body_local")))
			_marked_far.append(far)
		var txt := gate_label(int(g[1]), str(g[2]), far)
		if lbl.text != txt:
			lbl.text = txt
			lbl.modulate = Color("ff6a4a") if no_entry(int(g[1])) else Color("9fd8ff")


## The camera that draws the picture. At the helm it is the split view's: the
## window's own camera then stands still wherever it was last (or at 0, 0, 0).
func eye() -> Camera3D:
	var cam: Camera3D = PhenomenaArt.main_view(self).get("cam")
	return cam if cam != null else get_viewport().get_camera_3d()


func _process(delta: float) -> void:
	_refresh_gate_labels(delta)
	if not built:
		return
	MagField.update(self, arena)
	var sys := _local_system()
	if sys != view_system:
		_apply_mood(sys)
	Clarity.view_sys = view_system   # HUD shows only this system's ships
	Clarity.view_far = minf(Space.FAR, Gen.radius_of(system(view_system)) * 2.3 + 8000.0)
	var vcam := get_viewport().get_camera_3d()
	if vcam and vcam.far > 6000.0:   # close-up cameras (cards, crew) keep their own
		vcam.far = Clarity.view_far
	_tangle_view()
	_swallow_gates()
	# The star lights the scene from where it really is.
	var cam: Camera3D = eye()
	if cam and cam.global_position.y > -20000.0:
		var star: Vector3 = system(view_system).offset
		var dir: Vector3 = cam.global_position - star
		if dir.length() > 1.0:
			_sun.look_at_from_position(Vector3.ZERO, dir.normalized() + Vector3(0, 0.0001, 0), Vector3.UP)
			WorldArt.turn_fills(arena if arena else get_parent(), -dir.normalized())
	var now: float = arena.match_rules.clock if arena.match_rules else 0.0
	for n in get_tree().get_nodes_in_group("meteor_fields"):
		n.rotation.y = fmod(StormShape.spin(n.get_meta("storm")) * now, TAU)
	for k in _pulsar_nodes:
		_pulsar_nodes[k].rotation.y = -TAU * fmod(now / PULSAR_PERIOD, 1.0)
	# Moving things follow the synced clock: comets, storms, strangelets, the
	# two stars of a binary, wormholes opening and closing.
	for m in _moving_nodes:
		var f: Dictionary = system(m[1]).features[m[2]]
		var fp := Gen.feature_pos(f, now)
		m[0].position = fp
		if f.kind == "antimatter" and phenomena and phenomena.traps:
			phenomena.traps.dress(m[0], Traps.key(m[1], m[2]))
		if f.kind == "companion":
			var gone: bool = f.get("doomed", false) and now >= float(f.t_end)
			m[0].visible = not gone
			if m[0].visible:
				var cst := Gen.star_of(system(m[1]))
				PhenomenaArt.update_companion(m[0], f, fp, now, float(cst.heat), _centre_nodes.get(m[1]))
	for m in _planet_nodes:
		var p: Array = system(m[1]).planets[m[2]]
		m[0].position = Gen.planet_pos(p, now)
		m[0].visible = not Gen.planet_consumed(p, now)
	for sid in _centre_nodes:
		var cs := system(sid)
		var cn: Node3D = _centre_nodes[sid]
		if phenomena and "pulsating" in SystemTypes.T[cs.type].effects:
			cn.scale = Vector3.ONE * phenomena.pulse_scale(cs)
		if phenomena and phenomena.seeds.has(sid) and _roots[sid].visible:
			var shut := clampf(phenomena.seed_progress(cs) / Phenomena.STAR_TURNS, 0.0, 1.0)
			StarTurn.show_on(cn, shut)
			if sid == view_system:   # its light turns with it, into a strange star's
				var was: Dictionary = SystemTypes.T[cs.type]
				var to: Dictionary = SystemTypes.T["strange"]
				WorldArt.paint_light(_sun, (was.star as Color).lerp(to.star, shut), lerpf(float(was.get("light", 1.1)), float(to.get("light", 1.1)), shut))
				WorldArt.paint_day(shut)
		if phenomena and "jets" in SystemTypes.T[cs.type].effects:
			PhenomenaArt.set_jets(cn, cs, phenomena.clock(), Gen.radius_of(cs))
	var vs := system(view_system)
	if LightEcho.here(vs) and phenomena:
		LightEcho.shade(_roots[view_system], vs, phenomena.clock())
	if vs.has("ash") and phenomena and DisplayServer.get_name() != "headless":
		var af := _roots[view_system].get_node_or_null("AshFront") as AshFront
		if af == null:
			af = AshFront.make(vs)
			_roots[view_system].add_child(af)
		af.update(self, phenomena.clock())
	if vs.has("wake") and phenomena and DisplayServer.get_name() != "headless":
		var wa := _roots[view_system].get_node_or_null("WakeArt") as WakeArt
		if wa == null:
			wa = WakeArt.make(vs)
			_roots[view_system].add_child(wa)
		wa.update(vs, phenomena.clock())
	if RockRing.here(vs) and phenomena and DisplayServer.get_name() != "headless":
		RockRingArt.show_in(_roots[view_system], vs, phenomena.clock())
	if vs.get("turns", false) and _centre_nodes.has(view_system):
		var wp := _centre_nodes[view_system].get_node_or_null("WindPair") as WindPair
		if wp:
			wp.update(now)
	if Gen.star_of(vs).binary > 0.0 and _centre_nodes.has(view_system):
		var bp: Array = Gen.binary_pos(vs, now)
		for k in 2:
			var star = _centre_nodes[view_system].get_node_or_null("Star%d" % k)
			if star:
				star.position = bp[k]
				if k == 1 and vs.has("merge_at") and phenomena:   # one hole is left: two in one place took turns, and the disc blinked
					star.visible = not phenomena.merged(vs)
					star.process_mode = Node.PROCESS_MODE_INHERIT if star.visible else Node.PROCESS_MODE_DISABLED
				var hole := star.get_child(0) as MeshInstance3D if star.get_node_or_null("HoleWatch") else null
				if hole:
					(hole.material_override as ShaderMaterial).set_shader_parameter("partner", bp[1 - k] - bp[k])
		var hl := _centre_nodes[view_system].get_node_or_null("HoleLabel") as Label3D
		if hl and phenomena and phenomena.merged(vs):   # one hole from now on, and it wanders
			hl.text = "MERGED BLACK HOLE · pulls you in, no way back"
			hl.position = Vector3(bp[0].x, hl.position.y, bp[0].z)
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
	if has_meta("view_sys"):
		return int(get_meta("view_sys"))   # dev shot tools: watch this system
	var me = arena.crew.get(multiplayer.get_unique_id())
	# On EVA or in a boarding pod: the system the suit or pod is in.
	if arena.has_method("my_outside_system") and arena.my_outside_system() >= 0:
		return arena.my_outside_system()
	if me != null:
		var id: int = me.ship if me.ship != 0 else me.walk
		var s = arena.ships.get(id)
		if s != null and is_instance_valid(s):
			return ship_system(s)
	# Dead or spectating: the system of the ship the camera shows (killcam,
	# ally views), vision's must 3.
	var ctl = arena.get("controller")
	if ctl != null and is_instance_valid(ctl.dead_watch):
		return ship_system(ctl.dead_watch)
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.y > -20000.0 and not Space.STACKED:
		return system_of(cam.global_position)
	return view_system


# --- Host: scouting, contacts, jumps, hazards --------------------------------------

func step(delta: float) -> void:
	if not built:
		return
	_audit_systems(delta)
	var changed := false
	var present := {}   # team -> {system: true}
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or not known.has(s.team):
			continue
		var sys := ship_system(s)
		if not present.has(s.team):
			present[s.team] = {}
		present[s.team][sys] = true
	for team in present:
		for sys in present[team]:
			if known[team][sys] == 2:
				known[team][sys] = 1   # gift-scouted, now visited
				changed = true
			if known[team][sys] == 0:
				known[team][sys] = 1
				survey_data[team] += SURVEY_VISIT
				changed = true
				arena.log_event("system_discovered", {"team": team, "system": system(sys).name, "type": system(sys).type})
				_announce_team(team, discovery_line(system(sys)))
			var before: float = surveyed[team][sys]
			if before < SURVEY_TIME:
				surveyed[team][sys] = before + delta
				if surveyed[team][sys] >= SURVEY_TIME:
					survey_data[team] += SURVEY_FULL
					changed = true
					if sys != home_system(team):   # your own home is no news (vision, 29 Dec)
						_announce_team(team, "Survey of %s complete (+%d Survey Data%s)" % [system(sys).name, SURVEY_FULL, "" if _data_told.has(team) else ": helps pay a deep survey"])
						_data_told[team] = true
	for team in _was_at:   # the last ship leaves or is lost: this is what the team saw
		for sys in _was_at[team]:
			if not present.get(team, {}).has(sys):
				last_seen.get_or_add(team, {})[sys] = {"ore": ore_now(sys), "nests": nests_now(sys), "finds": finds_now(sys), "shop": shop_now(sys)}
				changed = true
	_was_at = present
	if changed:
		_sync_state.rpc(known, survey_data, last_seen, sites_seen)
	_contact_clock -= delta
	if _contact_clock <= 0.0:
		_contact_clock = 0.5
		_update_contacts()
		if _see_sites():
			_sync_state.rpc(known, survey_data, last_seen, sites_seen)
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
func _sync_state(k: Dictionary, sd: Dictionary, seen: Dictionary, sites: Dictionary) -> void:
	known = k
	survey_data = sd
	last_seen = seen
	sites_seen = sites


## Ore in each field of a system this moment: pocket -> [left, total].
func ore_now(sys: int) -> Dictionary:
	var out := {}
	for info in arena.rock_info:
		if info.system != sys or info.kind != "rock" or info.pocket < 0:
			continue
		var e: Array = out.get(info.pocket, [0.0, 0.0])
		e[0] += float(info.amount)
		e[1] += float(info.max_amount)
		out[info.pocket] = e
	return out


## The pirate nests that stand in a system this moment: rows of the snapshot
## (pirates.gd, nests()), or [system, place] from the map's plan before it is here.
func nests_now(sys: int) -> Array:
	if arena.has_node("Pirates") and multiplayer.is_server():
		return arena.get_node("Pirates").nests().filter(func(n): return int(n[0]) == sys)
	var view = arena.economy.get("view") if arena.get("economy") != null else null
	if view != null and view.snap.has("nests"):
		return view.snap.nests.filter(func(n): return int(n[0]) == sys)
	return _nests_planned(sys)


func _nests_planned(sys: int) -> Array:
	return system(sys).get("nests", []).map(func(n): return [sys, to_world(sys, n)])


## The finds still there this moment: [kind, world position, system].
func finds_now(sys: int) -> Array:
	var econ = arena.get("economy")
	if econ == null:
		return []
	var list: Array = []
	if multiplayer.is_server():
		list = econ.finds.snapshot() if econ.finds else []
	elif econ.view != null:
		list = econ.view.snap.get("finds", [])
	return list.filter(func(f): return int(f[2]) == sys)


## The merchant's board this moment: [name, pays well for, sells cheap, contracts],
## [] = no merchant here.
func shop_now(sys: int) -> Array:
	var econ = arena.get("economy")
	if econ == null:
		return []
	if multiplayer.is_server():
		for st: Dictionary in (econ.merchants.stations if econ.merchants else []):
			if int(st.sys) == sys:
				return [st.name, st.want, st.cheap, st.quests.size()]
	elif econ.view != null:
		for st: Array in econ.view.snap.get("merchants", {}).get("stations", []):
			if int(st[6]) == sys:
				return [st[0], st[2], st[3], st[5].size()]
	return []


## A ship of `team` is in the system: what the map tells of it is live.
func watched(team: int, sys: int) -> bool:
	return arena.ships.values().any(func(s): return s.alive and s.team == team and ship_system(s) == sys)


## Host: whoever comes within its sensors of an enemy's home site has seen it.
func _see_sites() -> bool:
	var news := false
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or s.stowed or not known.has(s.team):
			continue
		var k := ship_system(s)
		var sy := system(k)
		for si in LandingSites.all(sy):
			if int(si.team) >= 0 and int(si.team) != s.team and not sites_seen.get(s.team, {}).has(k) \
					and to_world(k, si.pos).distance_to(s.global_position) < sensor_range(s):
				sites_seen.get_or_add(s.team, {})[k] = true
				news = true
	return news


## Does `team` know this landing site? Its own from the start, one that is
## nobody's home once a ship of theirs was in the system, an enemy's home site
## only after coming near it, like the Outpost beside it (vision, 28 Dec).
## Whoever has no team (the editor, a map without a match) sees all.
func site_known(team: int, sys: int, si: Dictionary) -> bool:
	if team < 0 or int(si.team) == team:
		return true
	if int(si.team) >= 0:
		return sites_seen.get(team, {}).has(sys)
	return last_seen.get(team, {}).has(sys) or watched(team, sys)


## The ore as `team` knows it: live while watched, else as last seen;
## [-1, total] for a field nobody of theirs has seen.
func ore_known(team: int, sys: int) -> Dictionary:
	var out := ore_now(sys)
	if watched(team, sys):
		return out
	var turned: Dictionary = phenomena.strange_field if phenomena != null else {}
	var seen: Dictionary = last_seen.get(team, {}).get(sys, {}).get("ore", {})
	for pocket in out:
		if turned.get("sys", -1) == sys and int(turned.field) == pocket and seen.get(pocket, [0.0, -1.0])[1] != out[pocket][1]:   # told to all; how much is left only who goes there knows
			out[pocket] = [-1.0, out[pocket][1]]
			continue
		out[pocket] = seen.get(pocket, [-1.0, out[pocket][1]])
	return out


## The nests as `team` knows them, by the same rule; before the first visit the
## places your home's scouts told of, with nothing about hold or guards.
func nests_known(team: int, sys: int) -> Array:
	if watched(team, sys):
		return nests_now(sys)
	var seen: Dictionary = last_seen.get(team, {}).get(sys, {})
	return seen.nests if seen.has("nests") else _nests_planned(sys)


## Finds and the merchant's board as `team` last saw them (vision, 25 Dec): what
## somebody else emptied stays on the map until a ship of yours is there. The
## caller asks known == 1 first: a team that was never there has seen nothing.
func finds_known(team: int, sys: int) -> Array:
	if watched(team, sys):
		return finds_now(sys)
	var seen: Dictionary = last_seen.get(team, {}).get(sys, {})
	return seen.finds if seen.has("finds") else []


func shop_known(team: int, sys: int) -> Array:
	return shop_now(sys) if watched(team, sys) else last_seen.get(team, {}).get(sys, {}).get("shop", [])


func _announce_team(team: int, text: String) -> void:
	if Net.settings.has("fly_here"):
		return   # the editor's test flight: no match news
	for peer in arena.crew:
		if arena.crew[peer].team == team:
			arena._tile_notice_to(peer, "SCOUTING", text)


## The same moment and place gives the same answer: worked out once per ship and
## step, however many bots and maps ask.
func sensor_range(s: Node) -> float:
	var key := [arena._time, phenomena.clock() if phenomena else 0.0, WindArm.clock, s.global_position, ship_system(s)]
	var had: Array = s.get_meta("sensor_memo", [])
	if had.size() == 2 and had[0] == key:
		return had[1]
	var r := _sensor_range(s)
	s.set_meta("sensor_memo", [key, r])
	return r


func _sensor_range(s: Node) -> float:
	var r := BASE_SENSOR_RANGE if s.design.get("base", false) else SENSOR_RANGE
	# Scanner parts see further (scan_tier 1 scanner, 2 deep scanner; weapons,
	# vision 2026-12-17: bots and players notice by the same sensors).
	var tier: int = s.get_meta("scan_tier", 0)
	var now: float = arena._time
	if now - float(s.get_meta("scan_tier_t", -9.0)) > 1.0:
		tier = 0
		for i in s.types.size():
			if s.hp[i] > 0.0:
				tier = maxi(tier, int(Defs.MODULES[s.types[i]].get("scan_tier", 0)))
		s.set_meta("scan_tier", tier)
		s.set_meta("scan_tier_t", now)
	r *= Defs.SCAN_SENSOR_MULT[mini(tier, Defs.SCAN_SENSOR_MULT.size() - 1)]
	if phenomena:
		r *= phenomena.sensor_mult(s.global_position, ship_system(s))
		if phenomena.nebula_at(s.global_position, ship_system(s)) == "nebula_emission":
			r = minf(r, Phenomena.EMISSION_SIGHT)
		elif phenomena.soot_at(s.global_position, ship_system(s)):
			r = minf(r, Phenomena.SOOT_SIGHT)
		elif phenomena.wind_at(s.global_position, ship_system(s)):
			r = minf(r, Phenomena.WIND_SIGHT)
	return maxf(r, NEBULA_SENSOR)


func _update_contacts() -> void:
	var out := {}
	var hulks := {}
	for t in data.teams:
		out[t] = []
		hulks[t] = []
	var list: Array = arena.ships.values()
	var echo_lit: Array = list.filter(func(e): return e.alive and LightEcho.lit(self, e)).map(func(e): return e.ship_id)
	var starlit: Array = list.filter(func(e): return e.alive and WakeStar.lit_ship(self, e)).map(func(e): return e.ship_id) if phenomena else []
	for s in list:
		if not s.alive or not out.has(s.team):
			continue
		var r := INF if phenomena and phenomena.lens_open(s) else sensor_range(s)
		for e in list:
			# Wrecks apart from contacts: nobody is fought, blocked or chased by one.
			if Hulk.is_wreck(e) and not e.ship_id in hulks[s.team] and ship_system(e) == ship_system(s):
				var dw: float = s.global_position.distance_to(e.global_position)
				if dw <= r and (phenomena == null or dw <= phenomena.sight_limit(e.global_position, ship_system(e))):
					hulks[s.team].append(e.ship_id)
				continue
			if e.team == s.team or not e.alive or e.stowed or e.ship_id in out[s.team] or ship_system(e) != ship_system(s):
				continue
			if Cloak.hides(e, s.team):
				continue
			var de: float = s.global_position.distance_to(e.global_position)
			if system(ship_system(s)).has("tangle") and ship_system(e) == ship_system(s):
				out[s.team].append(e.ship_id)   # tangled space: scans reach every hollow (as echoes)
				continue
			if phenomena and phenomena.in_lens(e):
				out[s.team].append(e.ship_id)   # who sits in the lens shows to all
				continue
			if e.ship_id in starlit and s.global_position.distance_to(e.global_position) <= WakeStar.shown:
				out[s.team].append(e.ship_id)   # it stands in a woken star's light
				continue
			if e.ship_id in echo_lit:
				out[s.team].append(e.ship_id)   # the cepheid's ring of light passes over it
				continue
			# Dark nebulae hide what is inside them beyond a few hundred metres.
			if de <= r and de <= VoidSight.reach(self, e):
				out[s.team].append(e.ship_id)
	contacts = out
	wrecks_seen = hulks
	# A lock never reaches what your team can't sense: other systems are
	# 40 km away, and a target that left sensor range is lost.
	for s in list:
		if s.target_id != 0 and out.has(s.team) and not s.target_id in out[s.team]:
			var t = arena.ships.get(s.target_id)
			if t == null or ship_system(t) != ship_system(s) or t.global_position.distance_to(s.global_position) > sensor_range(s) * 1.2:
				s.target_id = 0
				s.target_module = -1
	jump_left = {}
	for id in jumping:
		jump_left[id] = jumping[id].t
	_sync_contacts.rpc(out, jump_left, hulks)
	_update_void()


## The starless void (VoidSight): who is loud leaves a mark for everyone,
## renewed every VoidSight.MARK s; a shot at once.
var void_marks := {}   # ship id -> [place, way it flies, seen at (game time), team, system]
var void_shots := {}   # clients: ship id -> game time its shot is forgotten
var _void_next := 0.0

func _update_void() -> void:
	var loud: Array = []
	var shots := {}
	var renew: bool = Defs.game_time() >= _void_next
	for s in arena.ships.values():
		if not s.alive or s.stowed or s.design.get("base", false) or not (VoidSight.here(system(ship_system(s))) or VoidSight.in_cover(self, s)):
			continue
		var left := VoidSight.shot_left(self, s)
		if left > 0.0:
			shots[s.ship_id] = -left if VoidSight.by_laser(self, s) else left
		if VoidSight.loud(self, s) != "" and (renew or not void_marks.has(s.ship_id)):
			loud.append([s.ship_id, s.global_position, s.velocity.normalized() if s.velocity.length() > VoidSight.SLOW and VoidSight.here(system(ship_system(s))) else Vector3.ZERO, s.team, ship_system(s)])
	if renew:
		_void_next = Defs.game_time() + VoidSight.MARK
	if not loud.is_empty() or not shots.is_empty() or not void_marks.is_empty():
		_sync_void.rpc(loud, shots)


@rpc("authority", "call_local", "unreliable_ordered")
func _sync_void(loud: Array, shots: Dictionary) -> void:
	var now := Defs.game_time()
	for id in void_marks.keys():
		if now - float(void_marks[id][2]) > VoidSight.MARK + 1.0:
			void_marks.erase(id)
	for l in loud:
		void_marks[int(l[0])] = [l[1], l[2], now, int(l[3]), int(l[4])]
	void_shots = {}
	for id in shots:
		void_shots[int(id)] = (now + absf(float(shots[id]))) * signf(float(shots[id]))


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_contacts(c: Dictionary, j: Dictionary, w: Dictionary) -> void:
	contacts = c
	wrecks_seen = w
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
		arena._tile_notice_to(peer, "JUMP", "cancelled")
		return
	var why := begin_jump(s)
	arena._tile_notice_to(peer, "JUMP", why if why != "" else "Charging jump: %d s (hold the jump point)" % int(jumping[ship_id].t))


## Cruise (bible: hold Space, about 8x): only with no detected enemy within
## 1.5 km, and it drops when hit.
## In a fight (v0.15 flight-keys): hit by a foe in the last 3 s or a detected enemy
## within CRUISE_BLOCK_RANGE (ShipSystems.cruise_room: less when it is busy with
## somebody else); only a foe's hit counts (foe_hit_t), never a rock,
## a fire aboard or a hazard. Cruise gives nothing then, so Shift boosts.
func in_fight(ship: Node) -> bool:
	if Defs.game_time() - float(ship.get_meta("foe_hit_t", -100.0)) < 3.0:
		return true
	for id in contacts.get(ship.team, []):
		var e = arena.ships.get(id)
		if e and fight_foe(ship, e) and e.global_position.distance_to(ship.global_position) < ShipSystems.cruise_room(ship, e) and not ShipSystems.spent_base(e):
			return true
	return false


## Someone you can be in a fight with: another real team or pirates. Never
## NPC traders/miners (team 9), nobody's ships (Finds.TEAM 10), a cloaked ship
## you cannot see (Shift would give it away) or team-less
## wrecks (tutorial: a neutral farmer 1 km off made Shift boost, not cruise).
static func fight_foe(ship: Node, e: Node) -> bool:
	return e != ship and e.alive and ShipSystems.fight_foe(ship, e) and not Cloak.hides(e, ship.team)   # one list (weapons)


## Inside a static cloud region (nebula, dust, lane) of the ship's system?
func _in_cloud_region(ship: Node) -> bool:
	var sy: Dictionary = system(ship_system(ship))
	return _cloud_at(sy, ship.global_position - sy.offset)


static func _cloud_at(sy: Dictionary, local: Vector3) -> bool:
	return Gen.cloud_at(sy, local)


## Cruising outward through a Wolf-Rayet shell (vision 19 Dec: hard to push
## in, easy to be blown out): the wind carries you, the pulse keeps climbing.
func _blown_out(ship: Node) -> bool:
	var sy: Dictionary = system(ship_system(ship))
	var local: Vector3 = ship.global_position - sy.offset
	return Phenomena.in_shell_wind(sy, local) and (ship.velocity as Vector3).dot(Vector3(local.x, 0.0, local.z)) > 0.0


## The cruise multiplier a calm ship would have at a world position after
## `pulse` s of cruise: [mult, pulse s kept there]. An estimate for travel
## times (SHADE), with cruise_mult's own numbers; keep the two in step.
func cruise_speed_at(sys: int, sd: Dictionary, pos: Vector3, pulse: float) -> Array:
	var local: Vector3 = pos - sd.offset
	var shadow: String = phenomena.shadow_why(pos, sys)
	if Phenomena.grit_at(sd, local, phenomena.clock()):
		return [1.0, 0.0]   # dust stops it
	var crawl: float = belts.crawl_at(sys, local) if belts else 1.0
	var burn: bool = not Phenomena.burn_ring_at(sd, local).is_empty()
	if shadow != "" or crawl != 1.0 or burn or _cloud_at(sd, local) or (belts and belts.in_band(sys, local, 1500.0)):
		pulse = minf(pulse, PULSE_SPOOL)
	var k := clampf((pulse - PULSE_SPOOL) / PULSE_RAMP, 0.0, 1.0)
	var m := lerpf(CRUISE_MULT, PULSE_MULT, k * k)
	var k2 := clampf((pulse - PULSE_SPOOL - PULSE_RAMP - LONG_DELAY) / LONG_RAMP, 0.0, 1.0)
	if k2 > 0.0:
		m = lerpf(m, LONG_MULT * maxf(1.0, Gen.radius_of(sd) / LONG_REF), k2 * k2)
	m *= Space.of(str(sd.type))
	if shadow == "star":
		m *= sqrt(maxf(Phenomena.body_k(sd), 1.0))
	elif shadow == "world":
		m *= sqrt(maxf(Space.planet(str(sd.type)), 1.0))
	elif shadow == "dyson_plates":
		m *= Phenomena.PLATES_PACE
	if crawl != 1.0:
		m *= crawl * maxf(1.0, Gen.radius_of(sd) / BeltField.RING_CRAWL_REF)
	elif burn:
		m *= Phenomena.BURN_CRUISE
	if Phenomena.soot_in(sd, local, phenomena.clock()):
		m *= float(sd.get("soot_pace", 1.0))
	elif sd.has("lobe_pace") and _cloud_at(sd, local):
		m *= Gen.lobe_pace(sd, local)
	if Phenomena.in_shell_wind(sd, local):
		m *= Phenomena.SHELL_PACE
	elif Phenomena.in_jet_lobe(sd, local):
		m *= Phenomena.JET_LOBE_PACE
	elif MagField.at(sd, local):
		m *= MagField.PACE
	if sd.get("turns", false):
		m *= lerpf(1.0, WindArm.pace(sd), WindArm.arm_at(sd, local, WindArm.clock))
	return [m, pulse]


const BEAM_COAST := 300.0    # m/s: a ship the beam has caught slows down to this ...
const BEAM_BRAKE := 1.6      # ... in about 1 / this many s
const BEAM_NOTE := "PULSAR BEAM took your cruise: "
## Host: seconds until the cruise runs again after a pulsar's beam.
static func beam_left(ship: Node) -> float:
	return maxf(0.0, float(ship.get_meta("beam_hit_t", -100.0)) + Phenomena.PULSAR_HOLD - Defs.game_time())


func cruise_mult(ship: Node) -> float:
	var env := phenomena.thrust_mult(ship) if phenomena else 1.0
	if not ship.get("cruise"):
		ship.set_meta("pulse_t", 0.0)
		ship.set_meta("floor_t", 0.0)
		return env
	if Defs.game_time() - float(ship.get_meta("foe_hit_t", -100.0)) < 3.0 or beam_left(ship) > 0.0:
		ship.set_meta("pulse_t", 0.0)
		ship.set_meta("floor_t", 0.0)
		return env
	for id in contacts.get(ship.team, []):
		var e = arena.ships.get(id)
		if e and fight_foe(ship, e) and e.global_position.distance_to(ship.global_position) < ShipSystems.cruise_room(ship, e) and not ShipSystems.spent_base(e):
			ship.set_meta("pulse_t", 0.0)
			ship.set_meta("floor_t", 0.0)
			return env
	# Pulse: climbs in open space, held back in a mass shadow.
	var pt: float = ship.get_meta("pulse_t", 0.0)
	var now: float = arena._time
	var last: float = ship.get_meta("pulse_seen", now)
	ship.set_meta("pulse_seen", now)
	var ride: bool = phenomena != null and not phenomena.riding(ship).is_empty()   # a cosmic string carries it
	var free: bool = ride or (phenomena != null and phenomena.carried(ship))       # or a sling: clouds do not hold it
	var shadow: String = phenomena.shadow_why(ship.global_position, ship_system(ship)) if phenomena and not free else ""
	if phenomena and phenomena.chain_run(ship) > 0:
		pt = maxf(pt, PULSE_SPOOL + PULSE_RAMP + LONG_DELAY + LONG_RAMP)   # the chain has thrown it: nothing to wind up, not after a sharp turn either
	if free:
		pass
	elif shadow != "":
		pt = minf(pt, PULSE_SPOOL)
		if OS.has_environment("SHADOW_DEBUG") and Engine.get_physics_frames() % 100 == 0:
			print("[shadow] %s at %s" % [shadow, local_of(ship.global_position).round()])
	elif (_in_cloud_region(ship) and not _blown_out(ship)) or not Phenomena.burn_ring_at(system(ship_system(ship)), ship.global_position - system(ship_system(ship)).offset).is_empty():
		# G 2026-12-18 + vision: regions make up the map and cost travel; in a
		# cloud the pulse drops to plain cruise (go round, or cut through slowly).
		pt = minf(pt, PULSE_SPOOL)
	elif belts and belts.in_band(ship_system(ship), ship.global_position - system(ship_system(ship)).offset, 1500.0):
		# Vision (provisional): in a belt the pulse drops to plain cruise
		# ("crowded flying"); cruise avoidance steers round the boulders.
		pt = minf(pt, PULSE_SPOOL)
	if str(ship.get("tractor_on")).begins_with("trap:"):
		pt = minf(pt, PULSE_SPOOL)   # towing an antimatter trap: plain cruise
	pt += clampf(now - last, 0.0, 0.1)
	ship.set_meta("pulse_t", pt)
	var k := clampf((pt - PULSE_SPOOL) / PULSE_RAMP, 0.0, 1.0)
	var m := lerpf(CRUISE_MULT, PULSE_MULT, k * k)
	var sd: Dictionary = system(ship_system(ship))
	var k2 := clampf((pt - PULSE_SPOOL - PULSE_RAMP - LONG_DELAY) / LONG_RAMP, 0.0, 1.0)
	if k2 > 0.0:
		# Giant systems (up to Space.MAX_SYSTEM) climb higher, so a gate-to-gate
		# leg still takes about the same minute and a half.
		var big := maxf(1.0, Gen.radius_of(sd) / LONG_REF)
		m = lerpf(m, LONG_MULT * big, k2 * k2)
	if ride:
		m *= Phenomena.STRING_RIDE
	if phenomena:
		m *= phenomena.sling_now(ship)
	# Space is SCALE times bigger than ships (Space): cruising crosses it in
	# the same time as before.
	m *= Space.of(str(sd.type))
	# A star's shadow is ~10x wider since the space rescale: cruise inside it
	# runs faster with the star's size, so passing a sun still takes seconds.
	if shadow == "star":
		m *= sqrt(maxf(Phenomena.body_k(sd), 1.0))
	elif shadow == "world":
		m *= sqrt(maxf(Space.planet(str(sd.type)), 1.0))
	elif shadow == "dyson_plates":
		m *= Phenomena.PLATES_PACE
	if _blown_out(ship):
		m *= Phenomena.SHELL_BLOWN
	elif not free and Phenomena.in_shell_wind(sd, ship.global_position - sd.offset):
		m *= Phenomena.SHELL_PACE
	elif Phenomena.in_jet_lobe(sd, ship.global_position - sd.offset):
		m *= Phenomena.JET_LOBE_PACE
	elif MagField.at(sd, ship.global_position - sd.offset):
		m *= MagField.PACE
	var crawl: float = belts.crawl_at(ship_system(ship), ship.global_position - sd.offset) if belts else 1.0
	if free:
		pass   # no cloud, belt or disc holds it
	elif crawl != 1.0:
		# Vision 20 Dec (TZO crossed straight at 13x the opening): the crawl is
		# a share of plain cruise, but a big system's pulse climbs with its
		# size, so the crawl grows with the system past the protoplanetary
		# size (BeltField.RING_CRAWL_REF): straight costs about the same ratio.
		m *= crawl * maxf(1.0, Gen.radius_of(sd) / BeltField.RING_CRAWL_REF)
	elif not Phenomena.burn_ring_at(sd, ship.global_position - sd.offset).is_empty():
		m *= Phenomena.BURN_CRUISE
	if not free and phenomena and Phenomena.soot_in(sd, ship.global_position - sd.offset, phenomena.clock()):
		m *= float(sd.get("soot_pace", 1.0))
	elif not free and sd.has("lobe_pace") and _cloud_at(sd, ship.global_position - sd.offset):
		m *= Gen.lobe_pace(sd, ship.global_position - sd.offset)
	if sd.get("turns", false):
		m *= lerpf(1.0, WindArm.pace(sd), WindArm.arm_at(sd, ship.global_position - sd.offset, WindArm.clock))
	return m * cruise_floor(ship, now - last) * env


## The cruise floor's factor for this ship (1 for ships with an own top of
## at least CRUISE_REF_TOP), eased in over CRUISE_FLOOR_RAMP s of cruise.
func cruise_floor(ship: Node, dt := 0.0) -> float:
	var own := float(ship.get("own_top")) if ship.get("own_top") != null else 0.0
	if own <= 0.01 or not cruise_floor_on:
		return 1.0
	var full := clampf(CRUISE_REF_TOP / own, 1.0, CRUISE_FLOOR_MAX)
	if full <= 1.0:
		return 1.0
	var ft: float = float(ship.get_meta("floor_t", 0.0)) + clampf(dt, 0.0, 0.1)
	ship.set_meta("floor_t", ft)
	var k := clampf(ft / CRUISE_FLOOR_RAMP, 0.0, 1.0)
	return lerpf(1.0, full, k * k)


## System edge (vision 2026-12-17, provisional): space stays open, but past
## EDGE_WARN system radii the pilot is told, and past EDGE_STOP cruise will
## not engage outward. Returns [k = distance / system radius, outward unit].
## A world point pulled in to `share` of its system's radius (NPC goals stay
## inside 1.0 R, vision; the edge is at EDGE_WARN / EDGE_STOP radii).
func inside(sys: int, pos: Vector3, share := 0.95) -> Vector3:
	var c := to_world(sys, Vector3.ZERO)
	var r := Gen.radius_of(system(sys)) * share
	var rel := pos - c
	if not system(sys).has("tangle"):
		var hy := Gen.radius_of(system(sys)) * PLANE_H * 0.8
		rel.y = clampf(rel.y, -hy, hy)   # and inside the play disc's height
	return c + rel.limit_length(r)


const EDGE_WARN := 1.3
const EDGE_STOP := 1.6
## The play space is a thick disc (vision 19 Dec, provisional, one knob): past
## PLANE_H system radii above or below the plane the pilot gets the same
## treatment as the rim (told first, then no outward cruise). Region clouds
## stand taller than this, so nobody hops over a region.
const PLANE_H := 0.10
## [k, outward unit, plane?]: k in EDGE units (warn at EDGE_WARN, stop at
## EDGE_STOP) for whichever limit is nearer: the rim or the plane's height.
func edge_state(ship: Node) -> Array:
	var sys := ship_system(ship)
	var sd := system(sys)
	if sd.is_empty() or sd.has("tangle"):
		return [0.0, Vector3.ZERO, false]
	return edge_at(sys, ship.global_position)


func edge_at(sys: int, pos: Vector3) -> Array:
	var sd := system(sys)
	var R := maxf(Gen.radius_of(sd), 1.0)
	var local: Vector3 = pos - sd.offset
	var d := local.length()
	var k := d / R
	var kp := absf(local.y) / (R * PLANE_H) * EDGE_WARN   # EDGE_WARN at PLANE_H
	if kp > k:
		return [kp, Vector3(0, signf(local.y), 0), true]
	return [k, local / d if d > 1.0 else Vector3.ZERO, false]


## Pulse share 0..1 (HUD: "PULSE" when it climbs).
func pulse_frac(ship: Node) -> float:
	return clampf((float(ship.get_meta("pulse_t", 0.0)) - PULSE_SPOOL) / PULSE_RAMP, 0.0, 1.0)


## "" if the ship may start a jump here, otherwise why not.
## Why `ship` can't start a jump here, or "". need_drive: players and the
## HUD need a working jump drive (QA r8); the drive-less fallback charge in
## begin_jump (NPC haulers) passes false.
func jump_allowed(ship: Node, need_drive := true) -> String:
	if not built:
		return "The galaxy is still loading"
	if ship.design.get("base", false):
		return "Bases cannot jump"
	if ship.has_meta("infall"):
		return "Past the event horizon: no jump opens, nothing comes back out"
	if need_drive and "jump_charge" in ship:
		var no_drive: String = ShipSystems.can_jump_size(ship)
		if no_drive != "":
			return no_drive
	if is_lone_hole(ship_system(ship)):
		return "This black hole lets nothing out"
	var nj := nearest_jump(ship.global_position, ship_system(ship))
	if nj[0] < 0:
		return "No jump lanes here"
	if phenomena != null and phenomena.jumps_eaten(system(nj[0])):
		return "The jump point to %s is gone: its black hole swallowed it" % system(nj[0]).name
	if nj[1] > JUMP_RANGE and system(ship_system(ship)).has("tangle"):
		var bs := tangle_beacons(ship.global_position, ship_system(ship))
		if not bs.is_empty():
			return "Follow the gold BEACON (%s) through the throats to a jump gate" % " / ".join(bs.map(func(b): return system(b[1]).name))
	if nj[1] > JUMP_RANGE:
		return "Fly to a jump point (%s, %.1f km)" % [system(nj[0]).name, nj[1] / 1000.0]
	return ""


## A lone black hole (rolled only by forcing it, or a devourer that has
## eaten everything): no way out once inside (G).
func is_lone_hole(sys: int) -> bool:
	var s := system(sys)
	if int(s.id) < 0:
		return false   # no galaxy data yet
	return s.type == "lone_bh" or (phenomena != null and phenomena.devoured(s))


## Jump fuel (bible): Volatiles = tiles / 10 from cargo. The economy pays it
## when it exists; without fuel a jump still works, it just charges for 60 s.
static func jump_volatiles(ship: Node) -> int:
	return jump_volatiles_of(ship.types.size())


static func jump_volatiles_of(parts: int) -> int:
	return ceili(parts / 10.0)


func jump_fuel_ok(ship: Node) -> bool:
	var eco = arena.get_node_or_null("Economy")
	if eco == null or not eco.has_method("has_fuel"):
		return true
	if not multiplayer.is_server():
		# Tanks and stores live on the host: a friend read "60 s" with fuel aboard.
		var e: Array = eco.view.snap.get("ships", {}).get(ship.ship_id, [])
		return e.size() < 10 or int(e[9]) > 0 or float(e[3]) >= jump_volatiles(ship)
	return eco.has_fuel(ship, jump_volatiles(ship))


## Fallback jump charge, used when the hyperdrive part (weapons branch) is
## not there to charge the jump itself. Bots use it too.
func begin_jump(ship: Node, to := -1) -> String:
	var why := jump_allowed(ship, false)
	if why != "":
		return why
	# Every ship has the drive fields now; only one with a working drive part
	# charges through it. Without one, this slower fallback charge applies.
	if "jump_charge" in ship and ShipSystems.can_jump_size(ship) == "":
		return "use the hyperdrive"
	var t := JUMP_CHARGE if jump_fuel_ok(ship) else 60.0
	var target: int = to if to >= 0 else nearest_jump(ship.global_position, ship_system(ship))[0]
	if target >= 0 and is_lone_hole(target) and not _has_humans(ship):
		return "Bots never jump into a lone black hole"
	jumping[ship.ship_id] = {"t": t, "to": to, "total": t, "warned": 0}
	return ""


func _has_humans(ship: Node) -> bool:
	for peer in arena.crew:
		var c = arena.crew[peer]
		if BotBoard.person(c) and (c.get("ship", 0) == ship.ship_id or c.get("walk", 0) == ship.ship_id):
			return true
	return false


## G: jumping into a lone black hole is certain death; say so, several times.
func _lone_hole_warnings(ship: Node, j: Dictionary) -> void:
	var target: int = int(j.to) if int(j.to) >= 0 else nearest_jump(ship.global_position, ship_system(ship))[0]
	if target < 0 or not is_lone_hole(target):
		return
	var left: float = j.t
	var steps := [[0.99, "This jump leads into a LONE BLACK HOLE. Nothing that goes in comes out. Press {jump} to cancel"],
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
					if k != 1:   # the first and the last (vision, 29 Dec)
						arena.press_heard(peer, arena.LOST)
			break


func cancel_jump(ship: Node) -> void:
	jumping.erase(ship.ship_id)


func _step_jumps(delta: float) -> void:
	for id in jumping.keys():
		var s = arena.ships.get(id)
		if s == null or not s.alive:
			jumping.erase(id)
			continue
		if jump_allowed(s, false) != "":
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
	# Nothing jumps out of a horizon, a lone hole or a swallowed system, even a
	# jump that was already charging (art 20:05).
	if ship.has_meta("infall"):
		return
	var from := ship_system(ship)
	if is_lone_hole(from) or (phenomena != null and phenomena.jumps_eaten(system(from))):
		return
	var nj := nearest_jump(ship.global_position, ship_system(ship))
	if to < 0 or not to in system(from).links:
		to = nj[0]
	if to < 0:
		return
	var eco = arena.get_node_or_null("Economy")
	if eco and eco.has_method("take_fuel"):
		var mult: int = Defs.EMERGENCY_FUEL_MULT if ship.has_meta("jump_emergency") else 1
		eco.take_fuel(ship, jump_volatiles(ship) * mult)
	ship.remove_meta("jump_emergency")
	var gate := jump_point(to, from)
	var centre: Vector3 = system(to).offset
	var inward := (centre - gate).normalized()
	var side := inward.cross(Vector3.UP).normalized()
	var spread := side * randf_range(-120.0, 120.0) + Vector3(0, randf_range(-40.0, 40.0), 0)
	var arrive := _clear_arrival(gate + inward * JUMP_ARRIVE_IN + spread, inward, side, ship.radius, to)
	var old_xf: Transform3D = ship.global_transform
	place(ship, to, arrive)
	# Face inward from where place() really put the ship (system-local
	# coordinates); a gate at the centre or a straight-up lane has no usable
	# inward/up pair (QA r16: look_at errors on hauler jumps).
	var face: Vector3 = inward if inward.length() > 0.5 else -ship.global_basis.z
	if face.length() > 0.5:
		var up: Vector3 = Vector3.UP if absf(face.normalized().y) < 0.98 else Vector3.FORWARD
		# A basis, not look_at: far-off system positions are too big for
		# look_at's "same position" check at a 1 m step.
		ship.global_basis = Basis.looking_at(face.normalized(), up)
	ship.velocity = inward * 10.0
	ship.ang_velocity = Vector3.ZERO
	_carry_along(ship, old_xf, from)   # crew on a spacewalk at the hull, as through a wormhole
	arena.log_event("jump", {"ship": ship.display_name(), "team": ship.team, "from": system(from).name, "to": system(to).name})
	if arena.get("match_rules"):
		arena.match_rules.on_jump(ship, from, to)


## A spot near want with no asteroid touching the arriving hull (QA 2026-12-10:
## every arrival used to land against a rock and crash). Tries rings around
## the wanted point, nearest first, and keeps the open lane ahead clear too.
const ARRIVE_CLEAR := 40.0
func _clear_arrival(want: Vector3, inward: Vector3, side: Vector3, r: float, sys := -1) -> Vector3:
	for ring in 12:
		var tries := 1 if ring == 0 else 8
		for k in tries:
			var a := TAU * k / tries + ring * 0.7
			var p: Vector3 = want + (side * cos(a) + Vector3.UP * sin(a) * 0.4) * ring * 60.0
			if _arrival_free(p, inward, r, sys):
				return p
	return want


func _arrival_free(p: Vector3, inward: Vector3, r: float, sys := -1) -> bool:
	# The spot itself and 60 m ahead (ships arrive drifting inward).
	for q in [p, p + inward * 60.0]:
		for rk in arena.rocks_near(q, sys):
			if (q - rk[0]).length() < rk[1] + r + ARRIVE_CLEAR:
				return false
	for id in arena.ships:
		var o = arena.ships[id]
		if is_instance_valid(o) and o.alive and (sys < 0 or int(o.system) == sys) and o.global_position.distance_to(p) < o.radius + r + ARRIVE_CLEAR:
			return false
	return true


# --- Meteor fields ----------------------------------------------------------------
# G 2026-12-10: fields like FTL, "constantly bombarded, lightly shielded ships
# massively endangered", clearly different from single asteroids. Every ship
# inside a field draws rocks at random moments (mean rate per minute from the
# field; bigger hulls a bit more), flying in along the field's drift. They are
# real shots of nobody's team: shields take them, point defence pops them.
const METEOR_LEAD := 330.0         # metres out they appear
var _meteor_t: Dictionary = {}     # ship_id -> seconds to the next rock


## The meteor field at a world position, or {}.
func storm_at(pos: Vector3, in_sys := -1) -> Dictionary:
	var st := system(system_of(pos) if in_sys < 0 else in_sys)
	var local: Vector3 = pos - st.offset
	var now: float = arena.match_rules.clock if arena and arena.match_rules else 0.0
	for f in st.get("storms", []):
		if StormShape.inside(f, local, now):
			return f
	return {}


## Lobes left half the old sphere calm (gaps to thread through); the
## danger inside a drawn lobe stays G's "constant bombardment, light ships
## endangered" (vision: a parked Mosquito dies in ~90 s). Provisional knob.
const METEOR_LOBE_MULT := 2.0

func _step_storm(s: Node, st: Dictionary, local: Vector3, delta: float) -> void:
	var field := {}
	var now: float = arena.match_rules.clock if arena.match_rules else 0.0
	for f in st.get("storms", []):
		if StormShape.inside(f, local, now):
			field = f
			break
	if field.is_empty():
		_meteor_t.erase(s.ship_id)
		return
	# Every ship takes the same stream inside a lobe: armour, not luck,
	# is what lets a heavy ship sit in it (light ships die, vision).
	var gap: float = 60.0 / (float(field.rate) * METEOR_LOBE_MULT)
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
	arena.fire_hazard("meteor", from, (aim - from).normalized() * spd, s.ship_id, s.system)


## Pulsar: the sweeping beam empties shields (ion) of ships it crosses.
## Everything else space does to ships: Phenomena.step. Wormholes: here.
func _step_hazards(delta: float) -> void:
	if phenomena:
		phenomena.step(delta)
	var now: float = arena.match_rules.clock if arena.match_rules else arena._time
	_wormhole_news(now)
	_wrap_evas()
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or s.design.get("base", false):
			continue
		var sys := ship_system(s)
		var st := system(sys)
		var local: Vector3 = s.global_position - st.offset
		_step_storm(s, st, local, delta)
		_step_wormhole(s, sys, local, now)
		if st.has("tangle"):
			_step_tangle(s, sys, st, local, now)
		if st.type == "pulsar":
			# Shields, power and cruise, never hull (vision 24 Dec).
			if Phenomena.in_pulsar_beam(local, now):
				if s.shield_hp > 0.0:
					for a in s.shield_arc_hp.size():
						if s.shield_arc_hp[a] > 0.0:
							s.damage_shield(9999.0, a)
				Supply.drain_energy(s, 1.0, "shield")
				s.set_meta("beam_hit_t", Defs.game_time())
			var wait := beam_left(s)
			if wait > 0.0 and s.velocity.length() > BEAM_COAST:
				# It stops, it does not coast on at 2 km/s into the next rocks (24 Dec: a Dart died so).
				s.velocity = s.velocity.lerp(s.velocity.limit_length(BEAM_COAST), 1.0 - exp(-BEAM_BRAKE * delta))
			if wait > 0.0 and (s.jump_note == "" or s.jump_note.begins_with(BEAM_NOTE)):
				s.jump_note = BEAM_NOTE + "back in %d s" % ceili(wait)
			elif wait <= 0.0 and s.jump_note.begins_with(BEAM_NOTE):
				s.jump_note = ""


## An open wormhole takes any ship that flies into its mouth to the other
## end (the Core too: a carried Core always shows anyway).
func _step_wormhole(s: Node, sys: int, local: Vector3, now: float) -> void:
	if s.has_meta("worm"):
		_step_transit(s, now)
		return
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
		_worm_cd[s.ship_id] = now + WORM_TRANSIT + 8.0
		# The transit (G v0.15): the mouth swallows the ship, the crew ride
		# the throat (WormTransitFx), and halfway it comes out of the far mouth.
		var out_dir: Vector3 = s.velocity.normalized() if s.velocity.length() > 1.0 else Vector3.FORWARD
		var mouth: Vector3 = to_world(sys, w.pos_a if w.a == sys else w.pos_b)
		s.set_meta("worm", {"from": sys, "to": to, "exit": exit, "dir": out_dir, "speed": s.velocity.length(),
			"mouth": mouth, "swap": now + WORM_TRANSIT * 0.5})
		_worm_fx.rpc(s.ship_id, WORM_TRANSIT)
		_step_transit(s, now)
		return


## A ship in the throat: drawn into the mouth's middle until the swap, then
## out of the far mouth along its old heading at its old speed.
func _step_transit(s: Node, now: float) -> void:
	var m: Dictionary = s.get_meta("worm")
	if now < float(m.swap):
		var to_c: Vector3 = (m.mouth as Vector3) - s.global_position
		s.velocity = to_c / maxf(float(m.swap) - now, 0.25)
		return
	s.remove_meta("worm")
	var sys: int = m.from
	var to: int = m.to
	var out_dir: Vector3 = m.dir
	var arrive: Vector3 = to_world(to, m.exit) + out_dir * (WORMHOLE_REACH + s.radius + 60.0)
	var old_xf: Transform3D = s.global_transform
	place(s, to, arrive)
	s.velocity = out_dir * maxf(float(m.speed), 40.0)
	_carry_along(s, old_xf, sys)
	arena.log_event("wormhole", {"ship": s.display_name(), "team": s.team, "from": system(sys).name, "to": system(to).name})
	if arena.get("match_rules") and to != sys:
		arena.match_rules.on_jump(s, sys, to)
	for peer in arena.crew:
		var c = arena.crew[peer]
		if c.get("ship", 0) == s.ship_id or c.get("walk", 0) == s.ship_id:
			arena._tile_notice_to(peer, "WORMHOLE", "Through the wormhole to %s" % ("the far side of " + system(to).name if to == sys else system(to).name))


## Scenery near a point for the transit's echoes (art WormholeTunnel.
## echo_scenery): the system's own nodes within ECHO_REACH, biggest first.
const ECHO_REACH := 20000.0
func worm_scenery(pos: Vector3, in_sys := -1) -> Array:
	var sys := system_of(pos) if in_sys < 0 else in_sys
	var out: Array = []
	if sys < 0 or sys >= _roots.size():
		return out
	for c in _roots[sys].get_children():
		if c is Node3D and (c as Node3D).visible and (c as Node3D).global_position.distance_to(pos) < ECHO_REACH:
			out.append(c)
	return out.slice(0, 16)


## The mouth nodes (hidden while the throat covers the view).
func worm_mouths() -> Array:
	var out: Array = []
	for pair in _worm_nodes:
		out.append_array(pair)
	return out


## Everyone aboard the ship rides the throat on their own screen.
@rpc("authority", "call_local", "reliable")
func _worm_fx(ship_id: int, secs: float) -> void:
	if DisplayServer.get_name() == "headless" or arena.controller == null:
		return
	var spin: JumpSpinup = arena.ships[ship_id].get_node_or_null("JumpSpinup") if arena.ships.has(ship_id) else null
	if spin:
		spin.expect(secs + 1.0)   # everyone who sees it leave or come out sees the ring
	var me: Dictionary = arena.controller.my()
	if me.get("ship", 0) == ship_id or me.get("walk", 0) == ship_id:
		WormTransitFx.play(arena, secs, arena.ships.get(ship_id))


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

# --- Tangled space (system type "tangle") ------------------------------------------

## The hollow a local point is in (-1: the void between hollows).
func hollow_at(sys: int, local: Vector3) -> int:
	var s := system(sys)
	if not s.has("tangle"):
		return -1
	var hs: Array = s.tangle.hollows
	for i in hs.size():
		if local.distance_to(hs[i].pos) < float(hs[i].r) + 20.0:
			return i
	return -1


var throats_open := "--throats-open" in OS.get_cmdline_user_args()   # dev: the rule off, so that its test must fail

## Two world points of one system in the same hollow (always true outside
## tangled space). The void just outside a hollow counts to the nearest one.
func same_hollow(sys: int, a: Vector3, b: Vector3) -> bool:
	if throats_open:
		return true
	if sys < 0 or sys >= system_count() or not system(sys).has("tangle"):
		return true
	return _hollow_near(sys, a) == _hollow_near(sys, b)


func _hollow_near(sys: int, at: Vector3) -> int:
	var local: Vector3 = at - system(sys).offset
	var h := hollow_at(sys, local)
	return h if h >= 0 else nearest_hollow(sys, local)


## Nearest hollow (by its edge) to a local point.
func nearest_hollow(sys: int, local: Vector3) -> int:
	var hs: Array = system(sys).tangle.hollows
	var best := 0
	var best_d := INF
	for i in hs.size():
		var d: float = local.distance_to(hs[i].pos) - float(hs[i].r)
		if d < best_d:
			best_d = d
			best = i
	return best


## The first throat on the shortest way from hollow a to hollow b (-1: none).
func tangle_route(sys: int, a: int, b: int) -> int:
	var key := "%d:%d:%d" % [sys, a, b]
	if _tangle_route_cache.has(key):
		return _tangle_route_cache[key]
	var next: Array = Gen._tangle_next(system(sys).tangle.hollows, system(sys).tangle.throats, b)
	var out: int = next[a] if a >= 0 and a < next.size() else -1
	_tangle_route_cache[key] = out
	return out


## Where to steer for a destination (bots, pirates, haulers): in tangled
## space the straight line means nothing, so a destination in another
## hollow becomes the throat that starts the shortest way there.
func nav_local(pos: Vector3, dest: Vector3, in_sys := -1) -> Vector3:
	if data.is_empty():
		return dest
	var sys := system_of(pos) if in_sys < 0 else in_sys
	var s := system(sys)
	if not s.has("tangle") or (not Space.STACKED and system_of(dest) != sys):
		return dest
	var a := hollow_at(sys, pos - s.offset)
	if a < 0:
		return dest
	var b := hollow_at(sys, dest - s.offset)
	if b < 0:
		b = nearest_hollow(sys, dest - s.offset)
	if a == b:
		return dest
	var ti := tangle_route(sys, a, b)
	if ti < 0:
		return dest
	return to_world(sys, s.tangle.throats[ti].pos)


## Beacon targets for the HUD: [[world pos, system it leads toward, is gate]].
func tangle_beacons(pos: Vector3, in_sys := -1) -> Array:
	var sys := system_of(pos) if in_sys < 0 else in_sys
	var s := system(sys)
	var out: Array = []
	if not s.has("tangle"):
		return out
	var h := hollow_at(sys, pos - s.offset)
	if h < 0:
		return out
	for to in s.tangle.next:
		var ti: int = s.tangle.next[to][h]
		if ti < 0:
			out.append([jump_point(sys, int(to)), int(to), true])
		else:
			out.append([to_world(sys, s.tangle.throats[ti].pos), int(to), false])
	return out


## Host, every frame: the two rules of tangled space.
## 1. A hollow wraps: fly out of its edge, come back in at the opposite edge.
## 2. A throat takes you to its partner throat, out into that hollow, turned
##    so you keep flying the way you were (relative to the throat).
func _step_tangle(s: Node, sys: int, st: Dictionary, local: Vector3, now: float) -> void:
	var hs: Array = st.tangle.hollows
	var h := hollow_at(sys, local)
	var key := "tangle_h%d" % sys
	if h < 0:
		var last: int = int(s.get_meta(key, nearest_hollow(sys, local)))
		var hl: Dictionary = hs[last]
		var rel: Vector3 = local - hl.pos
		if rel.length() > float(hl.r):
			var back: Vector3 = hl.pos - rel.normalized() * (float(hl.r) - s.radius - 40.0)
			var old: Vector3 = s.global_position
			var old_xf: Transform3D = s.global_transform
			place(s, sys, to_world(sys, back))
			_carry_along(s, old_xf, sys)
			_tangle_flash.rpc(old, s.global_position, false)
			_tangle_tell(s, "wrap", "FOLDED SPACE", "Space folds here: you left the hollow on one side and came back in on the other. Follow the gold-lit throats to get out.")
		h = last
	s.set_meta(key, h)
	# Curved rooms: the same burn covers less (hyperbolic) or more
	# (spherical) of the room the farther out you are.
	var cf := tangle_scale(hs[h], local)
	if cf != 1.0:
		s.global_position += s.velocity * get_physics_process_delta_time() * (cf - 1.0)
	if now < float(_tangle_cd.get(s.ship_id, -1.0)):
		return
	var ths: Array = st.tangle.throats
	for ti in ths.size():
		var th: Dictionary = ths[ti]
		if int(th.h) != h or int(th.to) < 0:
			continue
		if local.distance_to(th.pos) > float(th.r) + s.radius * 0.5:
			continue
		var ex: Dictionary = ths[int(th.to)]
		var eh: Dictionary = hs[int(ex.h)]
		var out_dir: Vector3 = (eh.pos - ex.pos).normalized()
		var fly: Vector3 = s.velocity.normalized() if s.velocity.length() > 1.0 else (th.pos - local).normalized()
		if fly.length() < 0.5:
			fly = -s.global_basis.z
		var turn := Quaternion(fly, out_dir) if fly.dot(out_dir) > -0.999 else Quaternion(Vector3.UP, PI)
		var old: Vector3 = s.global_position
		var old_xf: Transform3D = s.global_transform
		_throat_lets_go(s)
		_throat_passed.rpc(s.ship_id, old)
		place(s, sys, to_world(sys, ex.pos + out_dir * (float(ex.r) + s.radius + 60.0)))
		s.global_basis = Basis(turn) * s.global_basis
		s.velocity = turn * s.velocity
		_carry_along(s, old_xf, sys)
		s.set_meta(key, int(ex.h))
		_tangle_cd[s.ship_id] = now + 3.0
		_drop_far_locks()
		_tangle_flash.rpc(old, s.global_position, true)
		arena.board_heard.rpc("sp_throat", s.ship_id, Vector3.ZERO, 0, 0.0)
		arena.log_event("throat", {"ship": s.display_name(), "team": s.team, "from": int(th.h), "to": int(ex.h)})
		if th.get("exit_only", false):
			_tangle_tell(s, "stairs", "NO WAY BACK", "This mouth only lets you in: fly into it and you come straight back out of it. Find another throat.")
		elif eh.get("heart", false):
			_tangle_tell(s, "heart", "HIDDEN HOLLOW", "A tiny throat opened into a huge hidden hollow: rich rock here.")
		else:
			_tangle_tell(s, "throat", "THROAT", "Through a throat: it always leads here. Gold-lit throats are the shortest way to a jump gate.")
		return


## Host, just before a ship goes through a throat: hooks from it and on it let
## go. A person's lock ends with the rest once it is through (_drop_far_locks).
func _throat_lets_go(s: Node) -> void:
	for o in arena.ships.values():
		if o.hook_on == "" or Grinder.hooked(o) != 0:
			continue   # a line to a person outside has its own rule
		if o == s or ShipSystems.hook_target(o, arena) == s:
			ShipSystems.hook_release(o, arena, "a throat came between you")
			ShipSystems._label_to_crew(arena, o, "YOUR HOOK IS OFF: a throat came between you")   # the lock's line says nothing of it (QA)


## Host: nobody keeps a target that another hollow holds.
func _drop_far_locks() -> void:
	for o in arena.ships.values():
		var t = arena.ships.get(o.target_id)
		if t != null and o.system == t.system and not arena.same_space(o, t):
			o.target_id = 0
			o.target_module = -1


## Every peer: who went through a throat last, where its mouth was and when, so
## that the pilot's words can say why the lock is gone.
var throat_last := {}   # ship id -> [world place of the mouth, Defs.game_time()]

@rpc("authority", "call_local", "reliable")
func _throat_passed(ship_id: int, mouth: Vector3) -> void:
	throat_last[ship_id] = [mouth, Defs.game_time()]


## Why `ship` lost its lock on `t` in tangled space, or "" when no throat came
## between them. Only what you could see is told (vision 24 Dec): a throat
## behind the fog is not given away.
func lock_lost_words(ship: Node, t: Node) -> String:
	if t == null or not t.alive or t.system != ship.system or arena.same_space(ship, t):
		return ""
	var now := Defs.game_time()
	var mine: Array = throat_last.get(ship.ship_id, [])
	var its: Array = throat_last.get(t.ship_id, [])
	if not mine.is_empty() and now - float(mine[1]) < THROAT_TOLD and (its.is_empty() or float(mine[1]) >= float(its[1])):
		return "LOCK LOST: you went through a throat"
	if not its.is_empty() and now - float(its[1]) < THROAT_TOLD:
		var far: float = (its[0] as Vector3).distance_to(ship.global_position)
		if far <= Clarity.SIGHT_RADIUS and far <= phenomena.sight_limit(its[0], int(ship.system)):
			return "LOCK LOST: %s went through a throat" % Sides.named(t)
	return "LOCK LOST: %s is out of sight" % Sides.named(t)


const THROAT_TOLD := 3.0   # s


func _tangle_tell(s: Node, what: String, title: String, text: String) -> void:
	for peer in arena.crew:
		var c = arena.crew[peer]
		if c.get("ship", 0) != s.ship_id and c.get("walk", 0) != s.ship_id:
			continue
		var k := "%d:%s" % [peer, what]
		if _tangle_told.has(k):
			continue
		_tangle_told[k] = true
		arena._tile_notice_to(peer, title, text)


@rpc("authority", "call_local", "unreliable")
func _tangle_flash(a: Vector3, b: Vector3, throat: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var art: GDScript = load("res://scripts/galaxy/phenomena_art.gd")
	if art.has_method("anomaly_wrap_flash"):
		art.call("anomaly_wrap_flash", self, a, b, throat)


## Client: thick fog tinted for the hollow the camera is in.
func _tangle_view() -> void:
	var s := system(view_system)
	var want := -1
	# In a match the world is drawn by the split view's camera (art 19:21).
	var cam: Camera3D = get_viewport().get_camera_3d()
	var pa: Script = load("res://scripts/galaxy/phenomena_art.gd")
	if pa.has_method("main_view"):
		var mv: Dictionary = pa.call("main_view", self)
		if mv.get("cam") != null:
			cam = mv.cam
	if s.has("tangle") and cam:
		want = hollow_at(view_system, cam.global_position - s.offset)
		if want < 0:
			want = nearest_hollow(view_system, cam.global_position - s.offset)
	# Art: the curved-hollow look (hyperbolic barrel / spherical ghost).
	var lens_host: Node = arena if arena else get_parent()
	if want >= 0 and cam:
		var lh: Dictionary = s.tangle.hollows[want]
		var lr: float = (cam.global_position - s.offset).distance_to(lh.pos) / maxf(float(lh.r), 1.0)
		PhenomenaArt.tangle_lens(lens_host, str(lh.get("curve", "flat")), lr, tangle_tint(lh))
	elif lens_host:
		PhenomenaArt.tangle_lens(lens_host, "flat", 0.0)
	if want == _tangle_fog or (want < 0 and _tangle_fog < 0):
		return
	var was := _tangle_fog
	_tangle_fog = want
	var parent: Node = arena if arena else get_parent()
	if want < 0:
		PhenomenaArt.anomaly_fog(parent, Color.BLACK, 0.0)
		if was >= 0:
			_apply_mood(view_system)   # the next system's own mood (and fog)
	else:
		PhenomenaArt.anomaly_fog(parent, tangle_tint(s.tangle.hollows[want]))


static func tangle_tint(h: Dictionary) -> Color:
	return Color.from_hsv(fmod(float(h.get("tint_seed", 0)) * 0.13, 1.0), 0.35, 0.45)


func _build_tangle(s: Dictionary, root: Node3D) -> void:
	var beacon_throats := {}
	for to in s.tangle.next:
		for ti in s.tangle.next[to]:
			if ti >= 0:
				beacon_throats[ti] = true
	for hi in s.tangle.hollows.size():
		var h: Dictionary = s.tangle.hollows[hi]
		var pocket: Node3D = PhenomenaArt.anomaly_pocket(float(h.r), data.seed * 7 + s.id * 31 + hi, tangle_tint(h), h.vines)
		pocket.position = h.pos
		root.add_child(pocket)
		if int(h.gate) >= 0:
			var bc: Node3D = PhenomenaArt.anomaly_beacon(float(h.r) * 0.8)
			bc.position = h.pos
			root.add_child(bc)
	for ti in s.tangle.throats.size():
		var th: Dictionary = s.tangle.throats[ti]
		var h: Dictionary = s.tangle.hollows[int(th.h)]
		var mouth: Node3D = PhenomenaArt.anomaly_portal(float(th.r), ti, beacon_throats.has(ti), "stairs" if th.get("exit_only", false) else ("funnel" if th.get("funnel", false) else ""))
		root.add_child(mouth)
		mouth.position = th.pos
		var to_c: Vector3 = (h.pos - th.pos).normalized()
		# Local +Z at the hollow centre.
		# (look_at_from_position takes GLOBAL positions: with th.pos local it
		# threw every mouth a system offset away, so no throat ever showed.)
		mouth.basis = Basis.looking_at(-to_c, Vector3.UP if absf(to_c.y) < 0.95 else Vector3.RIGHT)

## QA r6: world labels (heat band, nebulae, Exchange...) stacked on each
## other and on HUD text. Each frame: nearer labels win; a label whose
## screen box hits a kept one or a HUD block (Clarity) hides until clear.
var _label_cache: Dictionary = {}   # system -> [Label3D]
var _label_scan_t := -10.0
## World labels are drawn flat on the screen, not as Label3D (arrival
## stills: fog and nebula glow washed them out, bodies cut them): the
## declutter's kept list, [text, centre px, colour, font px].
var _flat_labels: Array = []
var _flat_ctl: Control = null
var _flat_by := {}       # Label3D -> its entry in _flat_labels
var _going: Array = []   # [entry, since]: names the fog has just closed over
var _flat_t := 0.0
var _flat_sys := -1


func _flat_layer() -> void:
	if _flat_ctl != null:
		return
	var layer := CanvasLayer.new()
	layer.layer = 1   # under the HUD panels, over the world
	add_child(layer)
	_flat_ctl = Control.new()
	_flat_ctl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flat_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_flat_ctl)
	_flat_ctl.draw.connect(_draw_flat_labels)
	PaneMask.put_on(_flat_ctl)


var _tied: Array = []   # guard: the labels with a line or a tick to their thing
func _draw_flat_labels() -> void:
	_tied.clear()
	var f: Font = ThemeDB.fallback_font
	# Two passes: every leader and dot first, then every label on top, so a
	# leader never runs through another label's words (vision, s8 720).
	var placed: Array = []
	for bd: Array in _bare_dots:
		var spot := Rect2(bd[0] - Vector2(6, 6), Vector2(12, 12))
		if not _label_blocked(spot) and not Clarity.under_marks(spot):
			_flat_ctl.draw_circle(bd[0], 4.5, Color(0, 0, 0, 0.8))
			_flat_ctl.draw_circle(bd[0], 2.8, bd[1])
	var note := Clarity.notice_now()
	for g: Array in _going:   # the plate alone, no line, and under those that stand
		var gone: Array = (g[0] as Array).duplicate()
		gone[7] = float(gone[7]) * (1.0 - (_flat_t - float(g[1])) / FogNames.EACH)
		var gw := f.get_string_size(gone[0], HORIZONTAL_ALIGNMENT_LEFT, -1, gone[3]).x
		var gat: Vector2 = gone[1] + Vector2(-gw * 0.5, gone[3] * 0.35)
		var gbox := Rect2(gat + Vector2(-6.0, -gone[3] * 0.95), Vector2(gw + 12.0, gone[3] * 1.3))
		if gone[7] > 0.0 and not _label_blocked(gbox):
			placed.append([gone, gat, gbox])
	for it in _flat_labels:
		var fs: int = it[3]
		var ink: float = it[7]
		var w := f.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var at: Vector2 = it[1] + Vector2(-w * 0.5, fs * 0.35)
		var box := Rect2(at + Vector2(-6.0, -fs * 0.95), Vector2(w + 12.0, fs * 1.3))
		if note.size.x > 0.0 and note.intersects(box):
			continue   # the frame a notice appears: no leader without its label
		# (No lift here any more: a label is lifted off its own dot BEFORE
		# the overlap test, and a step that lands on the dot is refused, so
		# a draw-time lift can never push it onto another label: QA r11,
		# HEAT BAND drawn over STAR.)
		# Tie to the thing it names (vision): a dot on it, a thin leader to
		# the label when they sit apart. Far things get the dot as their mark.
		var bp = it[4] if it[4] != null else it[6] if it.size() > 6 else null
		if bp != null:
			var b2: Vector2 = bp
			var tip := Vector2(clampf(b2.x, box.position.x, box.end.x), box.end.y if b2.y > box.end.y else box.position.y)
			# Leaders and dots keep off HUD text like labels do (vision
			# sun-shield r3: a dot sat on the travel row's words). A dot under
			# the HUD is dropped with its leader; a leader that would cross
			# the HUD is dropped, the dot stays.
			# Ship marks count like HUD here (vision r13: a leader ran through
			# brackets and name plates).
			# Nor on your own ship: what lies behind it gets the tick (vision, 28 Dec).
			var dot_ok: bool = it[4] != null and not Clarity.own_ship_now().grow(4.0).has_point(b2) and not _label_blocked(Rect2(b2 - Vector2(6, 6), Vector2(12, 12))) and not Clarity.under_marks(Rect2(b2 - Vector2(6, 6), Vector2(12, 12))) \
				and Rect2(Vector2.ZERO, _flat_ctl.size).grow(-6.0).has_point(b2)   # a dot off screen: the edge tick points instead
			if dot_ok and b2.distance_to(tip) > 10.0 and not box.has_point(b2) and not _line_under_hud(tip, b2):
				_flat_ctl.draw_line(tip, b2, Color(0, 0, 0, 0.7 * ink), 3.0)
				_flat_ctl.draw_line(tip, b2, Color(it[2], 0.6 * ink), 1.2)
				_tied.append(it[0])
			if dot_ok and it.size() > 5 and it[5]:
				LandingSites.draw_sign(_flat_ctl, b2)
			elif dot_ok:
				_flat_ctl.draw_circle(b2, 4.5, Color(0, 0, 0, 0.8 * ink))
				_flat_ctl.draw_circle(b2, 2.8, Color(it[2], it[2].a * ink))
			elif b2.distance_to(tip) > 10.0:
				# Dot and leader both lost under the HUD: a small tick on the
				# label's own edge still says which way its thing lies (vision).
				var d := (b2 - tip).normalized()
				var side := d.orthogonal() * 5.0
				var tri := PackedVector2Array([tip + d * 11.0, tip + d * 2.0 + side, tip + d * 2.0 - side])
				_tied.append(it[0])
				_flat_ctl.draw_colored_polygon(tri, Color(0, 0, 0, 0.85 * ink))
				_flat_ctl.draw_colored_polygon(PackedVector2Array([tip + d * 9.0, tip + d * 3.0 + side * 0.6, tip + d * 3.0 - side * 0.6]), Color(it[2], it[2].a * ink))
		placed.append([it, at, box])
	for pl in placed:
		var it: Array = pl[0]
		var at: Vector2 = pl[1]
		var box: Rect2 = pl[2]
		var fs: int = it[3]
		var ink: float = it[7]
		# Never over the big notice line, even on the frame it appears
		# (HUD thread, QA r14: the compass "S" printed over SCOUTING).
		if Clarity.notice_now().size.x > 0.0 and Clarity.notice_now().intersects(box):
			continue
		# RULE (vision, QA r15, the second time): a compass letter never sits
		# over HUD words. It is tested again here, at draw time and with a
		# margin, against every block known this frame; a letter that would
		# touch one is not drawn (it is never stepped aside: a moved "W"
		# would point the wrong way).
		if is_compass_letter(str(it[0])) and Clarity.under_hud(box.grow(COMPASS_MARGIN)):
			continue
		# Dark backing: readable on a white-hot star disc (HEAT BAND); opaque
		# enough to hide a leader passing behind.
		_flat_ctl.draw_rect(box, Color(0.0, 0.0, 0.0, 0.7 * ink))
		# A thin edge in the label's colour: on black sky the backing alone does
		# not show (vision 23 Dec). A compass letter is no plate.
		if not is_compass_letter(str(it[0])):
			_flat_ctl.draw_rect(box, Color(it[2], 0.4 * ink), false, 1.0)
		_flat_ctl.draw_string_outline(f, at, it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(4, fs / 3), Color(0, 0, 0, 0.9 * ink))
		_flat_ctl.draw_string(f, at, it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(it[2], it[2].a * ink))


const COMPASS_MARGIN := 8.0
static func is_compass_letter(t: String) -> bool:
	return t in ["N", "E", "S", "W"]


## True when the screen segment a-b passes under a HUD block (sampled).
## World labels, their leaders and dots keep off HUD blocks, combat marks
## and the target/card windows (vision 19 Dec: one rule for all panels).
func _label_blocked(r: Rect2, gy: float = 4.0) -> bool:
	var g := r.grow_individual(4.0, gy, 4.0, gy)   # a clear gap, never touching a panel (QA r16: ship-bar edge)
	if Clarity.under_hud(g):
		return true
	for c: Rect2 in Clarity.card_windows:
		if c.intersects(g):
			return true
	# The big notice of this moment too: a label was left out under it at draw
	# time and its leader hung there alone (24 Dec).
	return Clarity.notice_now().size.x > 0.0 and Clarity.notice_now().intersects(g)


## The small news: a leader may pass behind it (it is drawn over names).
static func _is_news(b: Rect2) -> bool:
	return b in Clarity.side_notices or Clarity.notice_now().size.x > 0.0 and Clarity.notice_now().encloses(b.grow(-2.0))


func _line_under_hud(a: Vector2, b: Vector2) -> bool:
	var huds: Array = Clarity.all_blocks().filter(func(r: Rect2) -> bool: return not _is_news(r)) + Clarity.card_windows
	var n := maxi(1, int(a.distance_to(b) / 6.0))
	for i in n + 1:
		var q := a.lerp(b, float(i) / n)
		if huds.any(func(r: Rect2) -> bool: return r.intersects(Rect2(q, Vector2.ZERO).grow(6.0))) or Clarity.under_marks(Rect2(q - Vector2(2, 2), Vector2(4, 4))):
			return true
	return false



## What a dot on a star's or hole's disc may name: the disc itself.
const DISC_NAMES := ["STAR", "SECOND SUN", "COMPANION STAR", "HEAT BAND", "RADIATION BELT", "RADIATION", "BURNING DISC", "BLACK HOLE", "TWO BLACK HOLES", "MERGED BLACK HOLE", "WHITE HOLE"]
## Hazard world labels ("NAME · effect") shown at once, nearest first.
const HAZARD_LINES_MAX := 3
## The feature a system type is named after keeps one of those slots
## (vision: a shattered belt system showed STAR, HEAT BAND, METEOR FIELD
## and no belt).
const NAMESAKE := {"shattered": "belt"}


## A ring label (belt) hangs over the band where the view looks: the
## band point nearest a spot ahead of the camera, on an arc not a gap.
func _sweep_label(root: Node3D, s: Dictionary, text: String, k: int, col: Color) -> void:
	var l := PhenomenaArt.label(text, Vector3(0, 100, 0), col)
	l.set_meta("sweep_k", k)
	l.set_meta("sweep_s", s)
	l.set_meta("label_first", true)   # a killer outranks every other hazard line
	root.add_child(l)


## A sweeping beam's label rides the beam, over its piece nearest the middle
## of your view.
func _place_sweep_label(l: Label3D, cam: Camera3D) -> void:
	var s: Dictionary = l.get_meta("sweep_s")
	var par: Node3D = l.get_parent() as Node3D
	if par == null or phenomena == null:
		return
	var R: float = Gen.radius_of(s)
	var fwd: Vector3 = -cam.global_basis.z
	var best := INF
	var on := Vector3.INF
	for i: int in (range(1, 46) if s.type != "pulsar" else range(-45, 46)):   # its two beams: one line through the star
		var fr := i / 50.0
		var p: Vector3
		if s.type == "pulsar":
			var a := TAU * fmod(phenomena.clock() / PULSAR_PERIOD, 1.0)
			p = Vector3(cos(a), 0, sin(a)) * R * fr
		else:
			p = PhenomenaArt.jet_dir_at(s, phenomena.clock(), fr, int(l.get_meta("sweep_k"))) * R * fr
		var to: Vector3 = par.to_global(p) - cam.global_position
		var cosv := to.normalized().dot(fwd)
		var score := to.length() * (1.0 if cosv > 0.82 else 6.0)
		if cosv > 0.6 and score < best:
			best = score
			on = p
	if on == Vector3.INF:
		# Not in view: behind the camera, where the pass below drops it.
		l.position = par.to_local(cam.global_position + cam.global_basis.z * 100.0)
		return
	l.position = on + Vector3(0, best * 0.02, 0)
	l.set_meta("body_local", on)


func _place_ring_label(l: Label3D, cam: Camera3D) -> void:
	var f: Dictionary = l.get_meta("ring_f")
	var par: Node3D = l.get_parent() as Node3D
	if par == null:
		return
	var mid: float = float(f.mid)
	var w: float = float(f.width)
	var fwd: Vector3 = -cam.global_basis.z
	# The nearest band point inside the middle of the view (within ~28
	# degrees of where you look), on an arc; none: the nearest in view.
	var best := INF
	var best_on := Vector3.INF
	for k in 360:
		var a := TAU * float(k) / 360.0
		var on := Vector3(cos(a) * mid, 0.0, sin(a) * mid)
		if f.has("split"):   # a bank from rim to rim: along its middle line
			var t := (float(k) / 180.0 - 1.0) * float(f.radius)
			on = (f.split.side as Vector3) * t + (f.split.dir as Vector3) * (float(f.split.off) - float(f.split.bow) * t * t)
		elif f.has("trio"):   # over its bands: the clusters have names of their own
			on = on / mid * BeltField.trio_line(f, a).x
			if BeltField.trio_in(f, on) >= 0:
				continue
		var g: Vector3 = par.to_global(on + Vector3(0, w * 0.15, 0))
		var to: Vector3 = g - cam.global_position
		var dist := to.length()
		var cosv := to.dot(fwd) / maxf(dist, 1.0)
		if cosv < 0.6:
			continue
		var score := dist * (1.0 if cosv > 0.88 else 3.0) * (1.0 if BeltField.arc_k(f, on) >= 0.5 else 10.0)
		if f.has("split") and on.distance_to(f.split.at) < float(f.radius) / 180.0:
			score = dist * 0.1   # over the two halves whenever they are in view
		if score < best:
			best = score
			best_on = on
	if best_on == Vector3.INF:
		return
	l.position = best_on + Vector3(0, w * 0.15, 0)
	l.set_meta("body_local", best_on)


## Star discs on screen: hazard plates keep off them (vision: METEOR FIELD's
## plate lay on the star). Only stars nearer than the far plane count.
## A compass letter shows only clear of star discs and 18 px from every
## kept label (vision 19 Dec).
static func compass_clear(r: Rect2, kept: Array[Rect2], discs: Array[Rect2]) -> bool:
	var rg := r.grow(18.0)
	for o in kept:
		if o.intersects(rg):
			return false
	for dr in discs:
		if disc_hits(dr, rg):
			return false
	return true


## A star disc (its bounding box from _star_discs) against a label box,
## tested as the round shape it is: a giant filling the view no longer blocks
## the dark corners round it, and is never skipped as "too big".
static func disc_hits(dr: Rect2, r: Rect2) -> bool:
	# The disc is the ellipse inside its box (a sphere off the view's
	# centre draws as one); test in the ellipse's unit space.
	var c := dr.get_center()
	var h := dr.size * 0.5
	if h.x <= 0.0 or h.y <= 0.0:
		return false
	var lo := (r.position - c) / h
	var hi := (r.end - c) / h
	var q := Vector2(clampf(0.0, lo.x, hi.x), clampf(0.0, lo.y, hi.y))
	return q.length() < 1.0


## What stands in the middle of a system, for the way back: a starless void
## has no star to turn back to (label sweep, 23 Dec).
func middle_word(sid: int) -> String:
	if str(system(sid).get("type", "")) == "":
		return "middle"   # a guest's map has not arrived yet
	return {"star": "star", "gas": "brown dwarf", "hole": "black hole", "white_hole": "white hole"}.get(str(Gen.star_of(system(sid)).kind), "middle")


const HOLE_DARK := 2.6   # the dark disc a hole shows, in horizon radii (5.2 M)
const HOLES := ["hole", "white_hole"]

## Is a point hidden behind a black hole's dark disc? A label there reads as
## the hole's own name (vision 23 Dec: "GAS GIANT" on a black hole).
func _behind_hole(from: Vector3, p: Vector3) -> bool:
	if phenomena == null or view_system >= data.systems.size():
		return false
	for st in phenomena.stars(data.systems[view_system]):
		if not str(st[1].kind) in HOLES:
			continue
		var c: Vector3 = st[0]
		if from.distance_to(p) > from.distance_to(c) and Geometry3D.get_closest_point_to_segment(c, from, p).distance_to(c) < float(st[1].kill) * HOLE_DARK:
			return true
	return false


## Stars and worlds here, [centre, radius]: what hides the things behind it.
func _solids() -> Array:
	var out: Array = []
	if phenomena == null or view_system >= data.systems.size():
		return out
	var sy: Dictionary = data.systems[view_system]
	for st in phenomena.stars(sy):
		if not str(st[1].kind) in HOLES:
			out.append([st[0], float(st[1].r)])
	for pl in sy.planets:
		out.append([GalaxyGen.planet_pos(pl, phenomena.clock()) + sy.offset, float(pl[1])])
	var ga := GiantAsteroid.of(sy)
	if not ga.is_empty():
		for b in GiantAsteroid.hulls(GiantAsteroid.at(ga)):
			out.append([b[0] + sy.offset, float(b[1]) * 0.85, true])   # (its own name is not behind them)
	return out


## Is point p hidden behind one of `solids`? (Not by the one it lies in.)
static func hidden_behind(from: Vector3, p: Vector3, solids: Array) -> bool:
	for so in solids:
		var c: Vector3 = so[0]
		var r: float = so[1]
		if p.distance_to(c) > r * 1.02 and from.distance_to(c) > r \
				and Geometry3D.get_closest_point_to_segment(c, from, p).distance_to(c) < r * 0.97:
			return true
	return false


## Names of small things: with the thing hidden the name goes too, like every
## plain name (a station's name stood on the star before it). A region
## (cloud, belt, field) keeps its name and only loses the dot.
const SMALL_NAMES := ["COMET", "SECOND SUN", "BLACK HOLE", "WHITE HOLE", "POINT OF NO RETURN", "COMPANION STAR", "DERELICTS"]


func _star_discs(cam: Camera3D, split) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if phenomena == null or view_system >= data.systems.size():
		return out
	var cp: Vector3 = cam.global_position
	for st in phenomena.stars(data.systems[view_system]):
		var c: Vector3 = st[0]
		var r: float = float(st[1].r) * 1.08   # disc plus its rim glow
		if str(st[1].kind) in HOLES:
			r = float(st[1].kill) * HOLE_DARK
		var disc := _disc(c, r, cam, split)
		if disc.has_area():
			out.append(disc)
	return out


## Worlds and whatever else says how big it is (meta "disc_r" on its name): [disc, middle, r].
## Another thing's name keeps off them while it has room elsewhere (vision, 29 Dec: SLEEPING
## STAR across the star that is awake, so one star read as both).
func _named_discs(cam: Camera3D, split, items: Array) -> Array:
	var out := []
	var all := _solids()
	for it: Array in items:
		if it[1].has_meta("disc_r"):
			all.append([_named_at(it[1]), float(it[1].get_meta("disc_r"))])
	for so: Array in all:
		var disc := _disc(so[0], so[1], cam, split)
		if disc.size.x > 24.0:
			out.append([disc, so[0], float(so[1])])
	return out


func _disc(c: Vector3, r: float, cam: Camera3D, split) -> Rect2:
	var cp: Vector3 = cam.global_position
	var d: float = cp.distance_to(c)
	if d <= r or cam.is_position_behind(c):
		return Rect2()
	# The sphere's true outline as the lens draws it: its silhouette
	# circle projected (a close giant off the view's centre is drawn
	# far wider than r/d says; vision disc group: a W on the giant).
	var dir: Vector3 = (c - cp) / d
	var sc: Vector3 = cp + dir * (d * d - r * r) / d
	var sr: float = r * sqrt(d * d - r * r) / d
	var u: Vector3 = dir.cross(Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT).normalized()
	var v: Vector3 = dir.cross(u)
	var box = null
	for k in 24:
		var a := TAU * k / 24.0
		var q: Vector3 = sc + (u * cos(a) + v * sin(a)) * sr
		if cam.is_position_behind(q):
			continue
		var p = split._project(0, q) if split else cam.unproject_position(q)
		if p == null:
			continue
		box = Rect2(p, Vector2.ZERO) if box == null else (box as Rect2).expand(p)
	if box != null and (box as Rect2).size.x > 12.0:
		return box
	return Rect2()


## Hides every space label of the view system and the sky beacons (3D form).
func _hide_space_labels() -> void:
	if view_system >= _roots.size():
		return
	var beacons: Node = SkyBeacons.for_scene(arena if arena else get_parent())
	var stack: Array = [_roots[view_system], beacons]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null:
			continue
		if n is Label3D and n.visible and not n.has_meta("painted"):
			n.visible = false
			n.set_meta("declutter_hidden", true)
		stack.append_array(n.get_children())
	for wl in get_tree().get_nodes_in_group("world_labels"):
		if wl is Label3D and wl.visible:
			wl.visible = false
			wl.set_meta("declutter_hidden", true)


## Sideways gap a hazard line keeps from labels on its row (px).
const SAME_ROW_GAP := 56.0
## Vertical gap a world label keeps from HUD rows (px).
const LABEL_HUD_GAP_Y := 18.0
const OWN_AIR := 8.0   # px between a name and your own ship (vision, 29 Dec: none ever touches it)


## In a fight a star's name waits unless your ship could be in it within 10 s
## with full boost (vision, 24 Dec).
const STAR_SOON := 10.0
func _star_soon(l: Label3D) -> bool:
	var ship = Clarity.me_ship
	if ship == null:
		return true
	var par: Node3D = l.get_parent()
	return ship.global_position.distance_to(par.global_position) - float(l.get_meta("star_reach")) < ship.boost_speed() * STAR_SOON


## In a fight the name of a world or a place waits for TAB unless it can hurt you
## soon (vision, 29 Dec: GAS GIANT over your own ship while a Dart shot at it). Jump
## points are the way out and keep theirs; wrecks and armed zones are no places.
func _waits_in_fight(l: Label3D) -> bool:
	var ship = Clarity.me_ship
	if not is_instance_valid(ship) or l.text.begins_with("JUMP") or l.text.begins_with("WORMHOLE") or l.has_meta("compass") or l.has_meta("label_zone") or l.has_meta("region_f") or l.has_meta("star_reach") or l.is_in_group("world_labels"):
		return false
	if l.text != "POINT OF NO RETURN" and not HURTS.any(func(w: String) -> bool: return w in l.text.get_slice(" · ", 1)):
		return true
	# Its name stands just over it: the thing is about as big as that is high.
	var body := _named_at(l)
	var far: float = minf(ship.global_position.distance_to(body) - l.global_position.distance_to(body), ship.global_position.distance_to(l.global_position))
	return far > ship.boost_speed() * STAR_SOON


## Is a place (from the region's own middle) inside this cloud, belt or field?
## null = the thing is no region. The same tests the game itself uses.
static func _in_region(f: Dictionary, rel: Vector3) -> Variant:
	var kind := str(f.kind)
	if f.has("arm") or kind == "ion_storm" or CloudShape.is_cloud(f) and kind != "radiation_belt":
		return rel != Vector3.INF and CloudShape.inside(f, rel)
	if kind in ["belt", "burn_ring"]:
		return rel != Vector3.INF and BeltField.at(f, rel) and absf(rel.y) < BeltField.half_h(f)
	if kind in ["radiation_belt", "charged_belt"]:
		return rel != Vector3.INF and CloudShape.belt_inside(f, rel)
	if kind in ["mag_field", "strangelet", "radiation"]:
		return rel != Vector3.INF and rel.length() < float(f.radius)
	return null


## In a fight a region's name waits like a star's: it shows only in it, or where
## full boost brings your ship into it within 10 s (vision, 25 Dec).
func _region_soon(l: Label3D) -> bool:
	var ship = Clarity.me_ship
	if not is_instance_valid(ship):
		return true
	# Any piece of that kind counts: a bank is many clouds under one name, and the
	# piece in your way need not be the one whose name is in the picture.
	var kind: String = str(l.get_meta("region_f").kind)
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_soon.get(kind, [-9.0])[0]) > 0.4:
		_soon[kind] = [now, region_ahead(system(view_system), kind, ship, phenomena.clock() if phenomena else 0.0)]
	return _soon[kind][1]


var _soon := {}   # region kind -> [when asked, answer]
static func region_ahead(s: Dictionary, kind: String, ship: Node3D, t: float) -> bool:
	var reach: float = ship.boost_speed() * STAR_SOON
	for f: Dictionary in s.features + ([WindArm.of(s)] if not WindArm.of(s).is_empty() else []):
		if str(f.kind) != kind or _in_region(f, Vector3.INF) == null:
			continue
		var mid: Vector3 = Vector3.ZERO if kind in ["belt", "burn_ring"] or f.has("arm") else Gen.feature_pos(f, t)
		var rel: Vector3 = ship.global_position - (s.offset as Vector3) - mid
		if rel.length() < float(f.radius) * 2.0 + reach and region_within(f, rel, ship.velocity, reach):
			return true
	return false


## Looked at from `rel`: is any of it within `reach` metres?
static func region_within(f: Dictionary, rel: Vector3, vel: Vector3, reach: float) -> bool:
	if _in_region(f, rel):
		return true
	var ways: Array[Vector3] = [-rel.normalized()]
	if vel.length() > 1.0:
		ways.append(vel.normalized())
	for k in 8:
		ways.append(Vector3(cos(TAU * k / 8.0), 0.0, sin(TAU * k / 8.0)))
	for w in ways:
		for step in range(1, 7):
			if _in_region(f, rel + w * (reach * step / 6.0)):
				return true
	return false


## The first seconds in a system: one danger has its name, the one your ship reaches
## first as it flies, else the nearest that kills, else the nearest; of the others only
## the dot stands (vision and HUD, 24 Dec, specs/arrival-plan.md C: it was seven lines).
## What you point your nose at is named as well: two names at most.
const ARRIVE_ONE := 5.0
const REACHED_IN := 90.0   # s: a danger farther off is not what comes first
const HURTS := ["burn", "kill", "die", "destroy", "pull", "crush", "hurt", "drain", "strip", "switches", "hit you"]
const DEADLY := ["burn", "kill", "die", "destroy", "pull", "crush"]
var _first := ""           # the name chosen on arrival
var _bare_dots: Array = [] # [place, colour] of what has no name yet

## The danger (or a tail that slings you on) under the aim: things as in first_danger; the nearest to where the nose
## points, within AIM_AT of it. "" = none.
const AIM_AT := deg_to_rad(12.0)
static func aimed_danger(things: Array, at: Vector3, nose: Vector3, off := AIM_AT) -> String:
	var best := ""
	for t: Array in things:
		var does: String = str(t[0]).get_slice(" · ", 1)
		var a := nose.angle_to(t[1] - at)
		if a < off and (HURTS.any(func(w: String) -> bool: return w in does) or "slings you" in does):
			best = t[0]
			off = a
	return best


## things: [name, where (world)]; "" = nothing there is a danger.
static func first_danger(things: Array, at: Vector3, vel: Vector3) -> String:
	var best := ""
	var best_t := REACHED_IN
	var near := ["", INF]
	var near_deadly := ["", INF]
	for t: Array in things:
		var does: String = str(t[0]).get_slice(" · ", 1)
		if not HURTS.any(func(w: String) -> bool: return w in does):
			continue
		var way: Vector3 = t[1] - at
		var d := way.length()
		if d < near[1]:
			near = [t[0], d]
		if d < near_deadly[1] and DEADLY.any(func(w: String) -> bool: return w in does):
			near_deadly = [t[0], d]
		if vel.length() > 20.0 and vel.angle_to(way) < deg_to_rad(35.0) and d / vel.length() < best_t:
			best = t[0]
			best_t = d / vel.length()
	# Three ore clusters are what an orange dwarf is about: their name comes first,
	# until a danger is the nearer thing on your course (vision, 29 Dec).
	var ore := INF
	for t: Array in things:
		if t[0] == PhenomenaArt.ORE_LINE:
			ore = minf(ore, at.distance_to(t[1]))
	if ore < INF and (best == "" or best_t * vel.length() > ore):
		return PhenomenaArt.ORE_LINE
	return best if best != "" else near_deadly[0] if near_deadly[0] != "" else near[0]


const STAND_PX := 120.0

func _declutter_labels() -> void:
	if view_system >= _roots.size():
		return
	var split = arena.controller._split if arena and arena.controller and arena.controller._split_on() else null
	var cam: Camera3D = split._cams[0] if split else get_viewport().get_camera_3d()
	if cam == null or Clarity.map_open or Clarity.modal_rect.size.x > 0.0 or Clarity.walking or Clarity.replay_on:   # on foot the view is the rooms, not space
		if not _flat_labels.is_empty() or not _bare_dots.is_empty():
			_flat_labels = []
			_flat_by = {}
			_going = []
			_bare_dots = []
			if _flat_ctl:
				_flat_ctl.queue_redraw()
		# No space words over the rooms (QA r15): every 3D label stays hidden
		# too, also ones made or left visible since the last pass.
		_hide_space_labels()
		return
	if DisplayServer.get_name() == "headless":
		return
	# Labels made later (phenomena, finds, dust clouds) join on a rescan
	# every 2 s (v0.15: DUST CLOUD and COSMIC STRING sat on each other).
	_flat_t += get_process_delta_time()
	var now_f := _flat_t
	_going = _going.filter(func(g: Array) -> bool: return now_f - float(g[1]) < FogNames.EACH)
	if view_system != _flat_sys:
		_flat_sys = view_system
		_flat_by = {}
		_going = []
		FogNames.clear()
	var now_l := Time.get_ticks_msec() / 1000.0
	if now_l - _label_scan_t > 2.0:
		_label_scan_t = now_l
		_label_cache.erase(view_system)
	if not _label_cache.has(view_system):
		var found: Array = []
		# Sky beacons (other systems' names in the sky) join too: they sat on
		# your own ship and ran through marks (vision r5, CORCORTIR).
		var beacons: Node = SkyBeacons.for_scene(arena if arena else get_parent())
		var stack: Array = [_roots[view_system], beacons]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is Label3D and not n.has_meta("painted"):   # letters on a hull stay there
				found.append(n)
				if beacons.is_ancestor_of(n):
					n.set_meta("label_last", true)   # far systems yield to what is here
					n.set_meta("label_tab", true)
				Clarity.style_world_label(n)   # readable on bright star discs
			stack.append_array(n.get_children())
		# World labels made elsewhere (wreck tags): same rules, so a WRECK
		# never stands over another ship's plate (vision, QA r16 EVA drill).
		for wl in get_tree().get_nodes_in_group("world_labels"):
			if wl is Label3D:
				found.append(wl)
				Clarity.style_world_label(wl)
		_label_cache[view_system] = found
	var vs := get_viewport().get_visible_rect().size
	var k := vs.y / 900.0
	var items: Array = []
	var solids := _solids()
	var home_fx := ""
	var twin: Array = []   # the two suns of a star pair (not a companion: that has its own name)
	if phenomena and view_system < data.systems.size():
		var mid := Gen.star_of(data.systems[view_system])
		if str(mid.kind) == "star" and float(mid.binary) > 0.0:
			twin = phenomena.stars(data.systems[view_system]).slice(0, 2)
	var my_seat: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {}) if arena else {}
	var in_raid: bool = Clarity.fight_now and BaseRaid.on(arena, arena.ships.get(int(my_seat.get("ship", 0))), int(my_seat.get("team", -1))) if arena else false
	var flown: Node = arena.ships.get(int(my_seat.get("ship", 0))) if arena else null
	var in_light: bool = phenomena != null and flown != null and flown.alive and WakeStar.lit_ship(self, flown)
	for l in _label_cache[view_system]:
		if not is_instance_valid(l):
			continue
		if l.has_meta("declutter_hidden"):
			l.visible = true
			l.remove_meta("declutter_hidden")
		if l.has_meta("ring_f"):
			_place_ring_label(l, cam)
		elif l.has_meta("sweep_k"):
			_place_sweep_label(l, cam)
		elif l.has_meta("site"):
			_place_site_label(l, cam, solids)
			if cam.global_position.distance_to((l.get_parent() as Node3D).to_global(l.get_meta("site")[0])) < SITE_NEAR:
				l.visible = false
				l.set_meta("declutter_hidden", true)
				continue
		if arena != null and arena.controller != null:
			arena.controller._body_warn.tell_place(l, arena.controller.watching.on())
		# A strange warhead's zone: silent before its dust, named from 2 km.
		if l.has_meta("label_zone") and (l.text == "" or cam.global_position.distance_to(l.global_position) > float(l.get_meta("label_zone"))):
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		if l.has_meta("label_within") and cam.global_position.distance_to(l.global_position) > float(l.get_meta("label_within")):
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		# A far star's name only with Tab: beside "JUMP > Vasni" at the gate it
		# sent newcomers flying to the star (vision, 24 Dec).
		# Nor what kills on touch, for a gunner in a base under fire: it cannot
		# fly there (vision, 29 Dec).
		if (l.has_meta("label_tab") or in_raid and l.text.ends_with("kills on touch")) and not Clarity.informed:
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		# Nor a gate's name in a fight for who does not fly: it lay on the control
		# room's cross (vision, 29 Dec). The pilot may want to leave through it.
		if Clarity.fight_seen and not Clarity.informed and l.text.begins_with("JUMP > ") and str(my_seat.get("seat", "")) != "helm":
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		if not l.is_visible_in_tree() or cam.is_position_behind(l.global_position):
			# Behind you: hidden like the rest (it used to stay visible and
			# showed up in the room view once you stood up, QA r15).
			if l.visible:
				l.visible = false
				l.set_meta("declutter_hidden", true)
			continue
		# The gate your way leads through: its way mark names it ("NO WAY OUT" stays).
		if l.text.begins_with("JUMP > %s  (" % Clarity.way_gate) and Engine.get_process_frames() - Clarity.way_gate_frame <= 2:
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		# The region you are in: the where-you-are plate says it, so its
		# world labels hide (vision r13; other regions keep theirs).
		if l.text == Clarity.plate_body or l.text in Clarity.plate_names:
			l.visible = false   # its distance plate has the name
			l.set_meta("declutter_hidden", true)
			continue
		# (Not a sleeping star: the plate tells the bet, the name says WHICH dark lump it is.)
		if not Clarity.plate_names.is_empty() and not l.has_meta("reads_from") and " · " in l.text and l.text.get_slice(" · ", 0) in Clarity.plate_names:
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		# Inside nebula cover, names of things past the sight limit stay hidden
		# with the things themselves (art fogs them; vision r3).
		# A gate keeps its name: it stands on the chart, and without it a pilot
		# cruised half a minute through a cloud with nothing to steer by (29 Dec).
		if Clarity.fog_limit < INF and not l.text.begins_with("JUMP > "):
			var bpar: Node3D = l.get_parent() as Node3D
			var bpos: Vector3 = bpar.to_global(l.get_meta("body_local")) if l.has_meta("body_local") and bpar else l.global_position
			if cam.global_position.distance_to(bpos) > maxf(Clarity.fog_limit, float(l.get_meta("reads_from", 0.0))):   # a sleeping star: as far as your guns
				if _flat_by.has(l):   # it stood here a moment ago: softly gone
					_going.append([_flat_by[l], now_f])
				FogNames.hide(l)
				l.remove_meta("stood")
				l.visible = false
				l.set_meta("declutter_hidden", true)
				continue
		# In a woken star's light the fog is gone: "nobody sees past 600 m" beside
		# "everybody sees you" was no help (QA round 72).
		if in_light and l.text.begins_with(PhenomenaArt.REGION_NAME["nebula_emission"]):
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		# A landing site your team has not seen has no name yet.
		if l.has_meta("site") and arena and not site_known(int(arena.crew.get(multiplayer.get_unique_id(), {}).get("team", -1)), view_system, l.get_meta("site")[3]):
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		if twin.size() > 1 and l.has_meta("label_first") and l.text.begins_with("STAR"):
			# Twin stars: the one name stood between them and pointed at nothing.
			var near: Array = twin[0] if cam.global_position.distance_to(twin[0][0]) < cam.global_position.distance_to(twin[1][0]) else twin[1]
			l.global_position = near[0] + Vector3.UP * float(near[1].r) * 1.05
		var p0 = split._project(0, l.global_position) if split else cam.unproject_position(l.global_position)
		if p0 == null:
			continue
		var p: Vector2 = p0
		# The mark back to the middle names it already: one plate says both
		# (vision 23 Dec: two STAR labels at the carbon star).
		if l.has_meta("label_first") and Clarity.way_home != "" and l.text.begins_with(Clarity.way_home + " · ") and Rect2(Vector2.ZERO, vs).has_point(p):
			home_fx = l.text.substr(Clarity.way_home.length())
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		# Real on-screen size: a fixed_size Label3D is font_size * pixel_size
		# world units at 1 m, so it grows as the lens narrows (lock framing).
		var px_per := vs.y / (2.0 * tan(deg_to_rad(cam.fov) * 0.5))
		if split and split._cams.size() > 0:
			px_per = split._rects[0].size.y / (2.0 * tan(deg_to_rad(split._cams[0].fov) * 0.5))
		var sc: float = (l.pixel_size * px_per) if l.fixed_size else k
		var fnt: Font = l.font if l.font else ThemeDB.fallback_font
		p += Vector2(l.offset.x, -l.offset.y) * sc   # a label set under its point (sky beacons)
		# Measured at the size it is DRAWN (flat labels clamp to 11-22 px):
		# a far label's scaled box was smaller than its text and two hazard
		# labels overlapped (vision sun-shield r2: dust over meteor field).
		var dfs: int = clampi(int(round(l.font_size * sc)), 11, 22)
		var w: float = fnt.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, dfs).x + 14.0
		var h: float = fnt.get_height(dfs) + 6.0
		# What it names: the parent node (feature, star) or an explicit spot.
		var par: Node3D = l.get_parent() as Node3D
		var body: Vector3 = par.to_global(l.get_meta("body_local")) if l.has_meta("body_local") and par else (par.global_position if par and par != _roots[view_system] else l.global_position)
		if not l.has_meta("label_first") and _behind_hole(cam.global_position, body):
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		# Behind a star or a world (label sweep, 23 Dec: a comet's name on the
		# planet before it, a far system's name on a sun).
		var thing := body   # a far system's beacon hangs near you: its system is far behind
		if l.has_meta("label_last"):
			thing = cam.global_position + (body - cam.global_position).normalized() * 1.0e6
		if l.has_meta("site"):
			thing = l.global_position   # its own far side is no hiding place, another world is
		var seen := not hidden_behind(cam.global_position, thing, solids if not l.has_meta("own_hulls") else solids.filter(func(so): return so.size() < 3)) and not (thing != body and _behind_hole(cam.global_position, thing))
		if not seen and (l.has_meta("label_last") or not " · " in l.text or l.text.get_slice(" · ", 0) in SMALL_NAMES):
			l.visible = false
			l.set_meta("declutter_hidden", true)
			continue
		var bp = null
		if seen and body != l.global_position and not l.has_meta("no_leader") and not cam.is_position_behind(body):
			bp = split._project(0, body) if split else cam.unproject_position(body)
		# The thing sits right under its label: lift it clear HERE, before the
		# overlap test (the draw used to lift it later, onto another label).
		var rr := Rect2(p - Vector2(w * 0.5, h * 0.5), Vector2(w, h))
		if bp != null and rr.grow(4.0).has_point(bp):
			var lift: float = rr.end.y + 10.0 - (bp as Vector2).y
			p.y -= lift
		items.append([cam.global_position.distance_to(l.global_position) - (1.0e9 if l.has_meta("label_first") else 0.0) - (1.0e8 if " · " in l.text else 0.0) - (7.0e8 if l.has_meta("label_zone") else 0.0) - (5.0e8 if l.has_meta("namesake") else 0.0) - (6.0e8 if l.has_meta("cool") and not _cool_met(l) else 0.0) + (1.0e12 if l.has_meta("label_last") else 0.0), l, Rect2(p - Vector2(w * 0.5, h * 0.5), Vector2(w, h)), p, int(round(l.font_size * sc)), bp])
	Clarity.way_home_fx = home_fx
	items.sort_custom(func(a, b): return a[0] < b[0])
	var kept: Array[Rect2] = []
	var kept_lines: Array = []   # [tip, dot] of every kept leader
	var flat: Array = []
	var flat_by := {}
	var kinds := {}   # hazard kind -> shown already (the nearest one)
	var hazards_shown := 0   # at most HAZARD_LINES_MAX hazard lines at once
	var discs := _star_discs(cam, split)
	# Leaders may pass behind small news, or a name would jump when a line comes.
	var huds: Array[Rect2] = Clarity.all_blocks().filter(func(b: Rect2) -> bool: return not _is_news(b))
	var own_now := Clarity.own_ship_now()
	_flat_layer()
	var arriving := Clarity.since_arrival < ARRIVE_ONE
	_bare_dots = []
	var aimed := ""
	if not arriving:
		_first = ""
	else:
		var flies: Node3D = Clarity.me_ship if is_instance_valid(Clarity.me_ship) else null
		var things: Array = items.filter(func(i: Array) -> bool: return " · " in i[1].text).map(func(i: Array) -> Array: return [i[1].text, _named_at(i[1])])
		if _first == PhenomenaArt.ORE_LINE or not items.any(func(i: Array) -> bool: return i[1].text == _first):
			_first = first_danger(things, cam.global_position, flies.velocity if flies else Vector3.ZERO)
		if flies:
			var nose: Vector3 = -flies.global_basis.z
			# On a sun's or hole's disc it is that one, however far off its middle.
			var ahead: Vector3 = cam.global_position + nose * 1.0e5
			var aim = null if cam.is_position_behind(ahead) else split._project(0, ahead) if split else cam.unproject_position(ahead)
			if aim != null and _star_discs(cam, split).any(func(dr: Rect2) -> bool: return dr.size.x > 24.0 and disc_hits(dr, Rect2(aim, Vector2.ONE))):
				aimed = aimed_danger(things.filter(func(t: Array) -> bool: return str(t[0]).get_slice(" · ", 0) in DISC_NAMES), cam.global_position, nose, deg_to_rad(60.0))
			if aimed == "":
				aimed = aimed_danger(things, cam.global_position, nose)
	# What no name may lie on, gathered once: every name asks for up to a hundred places.
	var walls := _lone_rects(Clarity.under_hud_blocks() + Clarity.card_windows + ([Clarity.news_now()] as Array[Rect2]) \
		+ ([Clarity.notice_now()] as Array[Rect2] if Clarity.notice_now().size.x > 0.0 else [] as Array[Rect2]))
	var marks := _lone_rects(Clarity.marks_now())
	var whole := Rect2(Vector2.ZERO, vs).grow(-4.0)
	var worlds := _named_discs(cam, split, items)
	# Out of the fog: what hurts comes first, then the nearest (vision, 29 Dec).
	var inks := {}
	var queue: Array = items.filter(func(i: Array) -> bool: return FogNames.waits(i[1]))
	var said := {}
	for hurts: bool in [true, false]:
		for i: Array in queue:
			var words := str(i[1].text)
			var name_of := words.get_slice(" · ", 0)
			var effect := words.get_slice(" · ", 1) if " · " in words else ""
			if HURTS.any(func(w: String) -> bool: return w in effect) != hurts or effect != "" and said.has(name_of):
				continue
			said[name_of] = true
			inks[i[1]] = FogNames.ink(i[1], now_f, Clarity.informed or name_of in ["STAR", "SECOND SUN", "COMPANION STAR", "JET"] or "kill" in words or i[1].has_meta("first_out"))   # (a sleeping star a gun can reach: its label sets it)
	for it in items:
		if arriving and " · " in it[1].text and it[1].text != _first and it[1].text != aimed and not it[1].has_meta("first_out"):
			it[1].visible = false
			it[1].set_meta("declutter_hidden", true)
			if it[5] != null:
				_bare_dots.append([it[5], it[1].modulate])
			continue
		var r0: Rect2 = it[2]
		# In peace only dangers wait ("NAME · effect"): a place keeps its name.
		var waiting: bool = Clarity.fight_seen and not Clarity.fight_now   # dead: you can steer clear of nothing and go nowhere
		if waiting or (Clarity.fight_seen or Clarity.names_wait and " · " in str(it[1].text)) and not Clarity.informed and _waits_in_fight(it[1]):
			it[1].visible = false
			it[1].set_meta("declutter_hidden", true)
			continue
		# A crowded arrival: one label per kind of hazard in view, the
		# nearest (vision on QA r10: six stacked world labels). The others
		# keep their look in space and get their label as you come closer.
		if (Clarity.fight_seen or Clarity.names_wait and not Clarity.informed) and it[1].has_meta("region_f") and not _region_soon(it[1]):
			it[1].visible = false
			it[1].set_meta("declutter_hidden", true)
			continue
		var kind := str(it[1].text).get_slice(" · ", 0) if " · " in str(it[1].text) else ""
		# At most three hazard lines at once (vision, QA r11: five piled on
		# the star at arrival). The nearest three show; the rest join as you
		# come closer and they become the nearest.
		if kind != "" and (kinds.has(kind) or hazards_shown >= HAZARD_LINES_MAX or ((Clarity.fight_seen or Clarity.names_wait and not Clarity.informed) and it[1].has_meta("star_reach") and not _star_soon(it[1]))):
			it[1].visible = false
			it[1].set_meta("declutter_hidden", true)
			continue
		# Hazard labels ("NAME · effect") may never vanish because a mark or
		# a small window crowds them (vision, 1280x720): they step up or down
		# with a leader line back to their spot. Plain names just yield.
		var hazard: bool = " · " in str(it[1].text)
		# Something in front of a star or hole: a dot on the disc would say
		# the STAR is the dust cloud (label sweep, 23 Dec). No dot there.
		if (hazard or it[1].text == "POINT OF NO RETURN") and it[5] != null and not str(it[1].text).get_slice(" · ", 0) in DISC_NAMES:
			for dr: Rect2 in discs:
				if dr.size.x > 24.0 and disc_hits(dr, Rect2(it[5] - Vector2(3, 3), Vector2(6, 6))):
					it[5] = null
					break
		var on_disc := func(q: Rect2) -> bool: return discs.any(func(dr: Rect2) -> bool: return dr.size.x > 24.0 and disc_hits(dr, q))
		var no_dot: bool = it[5] == null and hazard and not str(it[1].text).get_slice(" · ", 0) in DISC_NAMES and on_disc.call(Rect2(it[3] - Vector2(3, 3), Vector2(6, 6)))
		# A plain name on a star's disc reads as that star's name: it hides
		# until the disc is clear. A jump point steps aside instead, and a find
		# (DERELICT, CACHE): it is told only from near, and you fly right at it.
		if not hazard and not it[1].has_meta("compass") and not str(it[1].text).begins_with("JUMP") and it[1].text != "POINT OF NO RETURN" and not it[1].has_meta("label_within") and on_disc.call(r0):
			it[1].visible = false
			it[1].set_meta("declutter_hidden", true)
			continue
		# Out of the fog a moment ago: it waits its turn, and takes no place before.
		var ink: float = inks.get(it[1], 0.0 if FogNames.waits(it[1]) else 1.0)
		if ink <= 0.0:
			it[1].visible = false
			it[1].set_meta("declutter_hidden", true)
			continue
		var steps: Array = [Vector2.ZERO]
		var over := func(dv: Vector2) -> bool: return worlds.any(func(w: Array) -> bool: return disc_hits(w[0], Rect2(r0.position + dv, r0.size)) and _named_at(it[1]).distance_to(w[1]) > float(w[2]) * 1.3)
		var plain_disc: bool = str(it[1].text).begins_with("JUMP") \
			or it[1].has_meta("label_within") \
			or it[1].has_meta("site")   # you often fly right at it: it steps off the aim ring; a gate never loses its name to another place in its direction (28 Dec)
		if hazard or plain_disc or it[1].has_meta("steps_aside") or it[1].has_meta("label_tab"):   # (a landmark keeps its name when you aim at it, a far star when you ask with TAB)
			# Nearest first: sideways, then up/down, then both (a crowded
			# 1280x720 sun view lost the meteor label: vision sun-shield r2).
			for kk in range(0, 7):
				for fx in [0.0, 0.25, -0.25, 0.5, -0.5, 1.0, -1.0]:
					if kk == 0 and fx == 0.0:
						continue
					steps.append(Vector2(r0.size.x * fx, -r0.size.y * 1.1 * kk))
					if kk > 0:
						steps.append(Vector2(r0.size.x * fx, r0.size.y * 1.1 * kk))
			# Shortest move first (vision, WR stills: the belt line slid a
			# quarter width sideways and its leader hung off one end, where
			# a row up would have kept it over its spot). Stable: up before down.
			steps.sort_custom(func(a: Vector2, b: Vector2): return a.length() < b.length() - 0.5 or (absf(a.length() - b.length()) <= 0.5 and a.y < b.y))
			if not worlds.is_empty():
				for w: Array in worlds:   # right beside it, on the row where the name wants to be or near it
					if whole.intersects(w[0]):
						for kk in [0, -1, 1, -2, 2]:
							steps.append(Vector2(w[0].end.x + 8.0 - r0.position.x, r0.size.y * 1.1 * kk))
							steps.append(Vector2(w[0].position.x - 8.0 - r0.end.x, r0.size.y * 1.1 * kk))
				if r0.end.x > whole.end.x or r0.position.x < whole.position.x:   # or just whole at the edge of the screen
					for kk in range(-6, 7):
						steps.append(Vector2((whole.end.x - 1.0 - r0.end.x) if r0.end.x > whole.end.x else (whole.position.x + 1.0 - r0.position.x), r0.size.y * 1.1 * kk))
				var free := steps.filter(func(dv: Vector2) -> bool: return not over.call(dv))
				free.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length() < b.length() - 0.5 or absf(a.length() - b.length()) <= 0.5 and a.y < b.y)
				steps = free + steps.filter(over)
		# A gate's name stays where it stood until the view has turned on: on a full
		# screen it jumped between two places as other names came and went (29 Dec).
		# So does a danger's: AWAKE stood in three places in five frames as the fog lifted.
		var stays: bool = str(it[1].text).begins_with("JUMP") or hazard
		if stays and it[1].has_meta("stood") and (it[1].get_meta("stood")[0] as Vector2).distance_to(it[3]) < STAND_PX and not over.call(it[1].get_meta("stood")[1]):
			steps.push_front(it[1].get_meta("stood")[1])
		var from: Vector2 = it[3]
		var r: Rect2 = r0
		var clash := true
		var plain_dv = null   # first spot whose only fault is its leader
		var kills: bool = kind in ["STAR", "SECOND SUN", "COMPANION STAR", "JET"] or "kill" in str(it[1].text) or str(it[1].text).begins_with("JUMP") or it[1].has_meta("first_out")   # nor a gate its own: it blinked away for single frames (29 Dec); nor a star your guns can wake
		var near_steps := steps.size()
		if kills:   # what can kill you never loses its name (vision, 24 Dec): any free place will do
			steps.append_array(_far_steps())
		var gaps := false
		var si := -1
		while si + 1 < steps.size() or kills and not gaps and plain_dv == null:
			si += 1
			if si >= steps.size():   # a very full screen: the places above are a net with holes, so ask for the gaps themselves
				gaps = true
				steps.append_array(_gap_steps(r0, vs, kept, discs, own_now))
				if si >= steps.size():
					break
			if si >= near_steps and plain_dv != null:
				break
			var dv: Vector2 = steps[si]
			r = Rect2(r0.position + dv, r0.size)
			# A full row clear above/below HUD rows (vision, WR stills: the
			# belt line sat 12 px over the key row and read as part of it).
			# Cut by the screen edge it reads as nonsense ("GLOWING NEBULA · you"):
			# show it whole or not at all.
			clash = not whole.encloses(r)
			if not clash:
				var g := r.grow_individual(4.0, LABEL_HUD_GAP_Y, 4.0, LABEL_HUD_GAP_Y)   # as in _label_blocked
				for b in walls:
					if b.intersects(g):
						clash = true
						break
			if not clash:
				var g6 := r.grow(6.0)   # combat marks win, and the plate is drawn 6 px wider
				for b in marks:
					if b.intersects(g6):
						clash = true
						break
			if not clash and Clarity.incoming_keep.size.x > 0.0 and Clarity.incoming_keep.grow_individual(4.0, LABEL_HUD_GAP_Y, 4.0, LABEL_HUD_GAP_Y).intersects(r):
				clash = true
			# Never on the aim ring (vision, WR gap still: the belt line's
			# first word sat on the stick ring round the reticle).
			if not clash and Engine.get_process_frames() - Clarity.stick_ring_frame <= 2 and Clarity.stick_ring.grow(6.0).intersects(r):
				clash = true
			# A step that lands on its own dot hides what it names.
			if it[5] != null and r.grow(4.0).has_point(it[5]):
				clash = true
			# Nor on the ring of a way mark (SHADE, CLEAR WAY, the way back).
			if Engine.get_process_frames() - Clarity.way_ring_frame <= 2 and Clarity.way_ring.intersects(r):
				clash = true
			# Never on your own ship (vision r5).
			# ... locked on too (QA r34: ASTEROID BELT lay across a burning ship).
			# Whatever it names (vision, 25 Dec: COMET lay across it): no exception.
			if not clash and own_now.size.x > 0.0 and own_now.intersects(r.grow_individual(6.0 + OWN_AIR, OWN_AIR, 6.0 + OWN_AIR, OWN_AIR)):
				clash = true
			# Hazard plates never on a star's disc (the STAR line names it
			# from above; it is lifted off its own dot already).
			if (hazard or plain_disc) and not clash and not str(it[1].text).begins_with("STAR"):
				for dr: Rect2 in discs:
					if disc_hits(dr, r):
						clash = true
						break
			if not clash:
				# Two lines side by side on one row read as one sentence
				# (vision, shell arrival: "HEAT BAND ... STAR ..."): a hazard
				# line keeps a wide gap sideways from every kept label.
				var rk: Rect2 = r.grow_individual(SAME_ROW_GAP, 0.0, SAME_ROW_GAP, 0.0) if hazard else r
				for o in kept:
					if o.intersects(rk):
						clash = true
						break
			# A compass letter is the least of all: it gives way to any star
			# disc and keeps a clear gap from every kept label (vision: three
			# marks on one sun read as clutter).
			if not clash and it[1].has_meta("compass"):
				clash = not compass_clear(r, kept, discs)
			# Leaders keep clear of other labels both ways (vision, shell
			# arrival: HEAT BAND's leader ran along STAR's plate onto a dot
			# beside it and the two read as one line).
			if not clash and _touches_leaders(r, kept_lines):
				clash = true
			if not clash:
				var lead = it[5] if it[5] != null else (it[3] if dv != Vector2.ZERO and not no_dot else null)
				# Nor through a HUD row: its line was dropped there and left a
				# dot alone, far from its label (label sweep, 23 Dec). A dot
				# that lies under the HUD itself keeps its edge tick.
				if lead != null and (_leader_crosses(r, lead, kept) or (own_now.size.x > 0.0 and _leader_crosses(r, lead, [own_now])) or (_leader_crosses(r, lead, huds) and not huds.any(func(b: Rect2) -> bool: return b.grow(10.0).has_point(lead)))):
					if plain_dv == null:
						plain_dv = dv
					clash = true
			if not clash:
				if dv != Vector2.ZERO:
					if it[5] == null and not no_dot:
						it[5] = it[3]   # leader back to where it belongs
					it[3] = it[3] + dv
				break
		# Only its leader would touch another label: show it at that spot
		# WITHOUT leader and dot (a hazard line never vanishes; a plain
		# label beside the thing still reads).
		var toward = null
		if clash and plain_dv != null:
			r = Rect2(r0.position + plain_dv, r0.size)
			# Pushed right off a cloud it named nothing (vision's radiation
			# stills, 23 Dec): any spot of the cloud will do for its dot.
			it[5] = null
			if plain_dv.length() > 40.0 and (kind == "RADIATION" or not kind in DISC_NAMES):
				for q: Vector2 in _cloud_spots(it[1], it[3], r, cam, split):
					if not on_disc.call(Rect2(q - Vector2(3, 3), Vector2(6, 6))) and not _leader_crosses(r, q, kept) and not _leader_crosses(r, q, huds):
						it[5] = q
						break
			if it[5] == null and plain_dv.length() > 40.0:
				toward = it[3]   # no line can reach it (your own ship is in between): a tick shows the way
			it[3] = it[3] + plain_dv
			clash = false
		# Drawn flat either way (see _flat_labels): the 3D one always hides.
		it[1].visible = false
		it[1].set_meta("declutter_hidden", true)
		if stays and not clash and it[5] != null and not (it[1].has_meta("stood") and it[1].get_meta("stood")[1] == r.position - r0.position and (it[1].get_meta("stood")[0] as Vector2).distance_to(from) < STAND_PX):
			it[1].set_meta("stood", [from, r.position - r0.position])
		if not clash:
			kept.append(r)
			if it[5] != null:
				kept_lines.append([_leader_tip(r, it[5]), it[5]])
			if kind != "":
				kinds[kind] = true
				hazards_shown += 1
			var lc: Color = it[1].modulate
			flat.append([it[1].text, it[3], Color(lc.r, lc.g, lc.b, maxf(lc.a, 0.8)), clampi(it[4], 11, 22), it[5], it[1].text == LandingSites.WORD, toward, ink])
			flat_by[it[1]] = flat.back()
	_flat_labels = flat
	_flat_by = flat_by
	if _flat_ctl:
		_flat_ctl.queue_redraw()

## The same area with fewer boxes: one that lies inside another says nothing more.
static func _lone_rects(all: Array) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for i in all.size():
		var inside := false
		for j in all.size():
			if i != j and all[j].encloses(all[i]) and (j < i or not all[i].encloses(all[j])):
				inside = true
				break
		if not inside:
			out.append(all[i])
	return out


## Where a line of this size fits between everything that is on the screen: in
## every row the free place nearest to where it wants to be, the nearest first.
## (28 Dec: a comet lost its name on a full screen though a gap was there.)
func _gap_steps(r0: Rect2, vs: Vector2, kept: Array[Rect2], discs: Array[Rect2], own: Rect2) -> Array:
	var taken: Array[Rect2] = []
	for b: Rect2 in Clarity.all_blocks() + [Clarity.notice_now(), Clarity.incoming_keep]:
		if b.size.x > 0.0:
			taken.append(b.grow_individual(4.0, LABEL_HUD_GAP_Y, 4.0, LABEL_HUD_GAP_Y))
	for b: Rect2 in Clarity.marks_now() + [own.grow(OWN_AIR) if own.size.x > 0.0 else own]:
		if b.size.x > 0.0:
			taken.append(b.grow(6.0))
	for b in kept:
		taken.append(b.grow_individual(SAME_ROW_GAP, 0.0, SAME_ROW_GAP, 0.0))
	var f := Engine.get_process_frames()
	if f - Clarity.stick_ring_frame <= 2:
		taken.append(Clarity.stick_ring.grow(6.0))
	if f - Clarity.way_ring_frame <= 2:
		taken.append(Clarity.way_ring)
	var out: Array = []
	var y := 6.0
	while y + r0.size.y < vs.y - 6.0:
		var shut: Array[Vector2] = []   # left edges that touch something, [from, to]
		for b in taken:
			if b.position.y < y + r0.size.y and b.end.y > y:
				shut.append(Vector2(b.position.x - r0.size.x - 1.0, b.end.x + 1.0))
		for d in discs:   # as wide as the disc is in this row
			var h := d.size * 0.5
			var off := maxf(absf(y + r0.size.y * 0.5 - d.get_center().y) - r0.size.y * 0.5, 0.0) / maxf(h.y, 1.0)
			if off < 1.0:
				var x := h.x * sqrt(1.0 - off * off)
				shut.append(Vector2(d.get_center().x - x - r0.size.x - 1.0, d.get_center().x + x + 1.0))
		shut.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		var best := INF
		var from := 6.0
		var last := vs.x - 6.0 - r0.size.x
		for q: Vector2 in shut + [Vector2(last, INF)]:
			var to := minf(q.x, last)
			if to >= from:
				var x := clampf(r0.position.x, from, to)
				if absf(x - r0.position.x) < absf(best - r0.position.x):
					best = x
			from = maxf(from, q.y)
		if best < INF:
			out.append(Vector2(best, y) - r0.position)
		y += 10.0
	out.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length() < b.length())
	return out


## Places up to a screen away, the nearest first.
static var _far: Array = []
static func _far_steps() -> Array:
	if _far.is_empty():
		for x in range(-700, 701, 70):
			for y in range(-600, 601, 30):
				_far.append(Vector2(x, y))
		_far.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length() < b.length())
	return _far


## Where the thing a label names is (world).
func _named_at(l: Label3D) -> Vector3:
	var par := l.get_parent() as Node3D
	if l.has_meta("body_local") and par:
		return par.to_global(l.get_meta("body_local"))
	return par.global_position if par and par != _roots[view_system] else l.global_position


## Points of a cloud a leader from its label's plate r may end on (screen),
## the one toward the plate first. The label's own spot `top` stands 0.6
## radii over the middle, so 0.8 of that way is still well inside the cloud.
func _cloud_spots(l: Label3D, top: Vector2, r: Rect2, cam: Camera3D, split: Node) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var par := l.get_parent() as Node3D
	if par == null or par == _roots[view_system] or cam.is_position_behind(par.global_position):
		return out
	var mid = split._project(0, par.global_position) if split else cam.unproject_position(par.global_position)
	if mid == null:
		return out
	var to: Vector2 = r.get_center() - mid
	for turn in [0.0, 0.4, -0.4, 0.8, -0.8]:
		var dot: Vector2 = mid + to.normalized().rotated(turn) * minf(to.length(), 0.8 * top.distance_to(mid))
		if not r.grow(4.0).has_point(dot):
			out.append(dot)
	return out


func label_texts() -> Array:
	return _flat_labels.map(func(it): return str(it[0]))


## Dev (--shot-labels): labels drawn now that touch each other, the HUD or
## the screen edge, and leaders that touch another label.
func label_faults() -> Array:
	var f: Font = ThemeDB.fallback_font
	var bad: Array = leader_faults()
	var boxes: Array = []
	for it in _flat_labels:
		var w := f.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, it[3]).x
		var r := Rect2(it[1] + Vector2(-w * 0.5 - 4.0, -it[3] * 0.6), Vector2(w + 8.0, it[3] * 1.2))
		var n := str(it[0]).get_slice(" · ", 0)
		if Clarity.under_hud(r):
			bad.append(n + " under the HUD")
		if not Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).encloses(r):
			bad.append(n + " cut by the edge")
		for o in boxes:
			if r.intersects(o[0]):
				bad.append("%s on %s" % [n, o[1]])
		boxes.append([r, n])
	return bad


## Guard: labels drawn this frame across a target window that is there, also
## one still fading in or out.
func window_faults() -> Array:
	var f: Font = ThemeDB.fallback_font
	var bad: Array = []
	for w: Rect2 in arena.controller._split.windows():
		for it in _flat_labels:
			var tw := f.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, it[3]).x
			if Rect2(it[1] + Vector2(-tw * 0.5 - 6.0, -it[3] * 0.6), Vector2(tw + 12.0, it[3] * 1.3)).intersects(w):
				bad.append("%s across the target window %s" % [str(it[0]).get_slice(" · ", 0), w])
	return bad


## Guard: labels drawn over a ship's name or LAST SEEN this frame, or over the
## places given.
func name_faults(places := []) -> Array:
	var f: Font = ThemeDB.fallback_font
	var bad: Array = []
	for w: Rect2 in arena.controller._split.names_now() if places.is_empty() else places:
		for it in _flat_labels:
			var tw := f.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, it[3]).x
			if Rect2(it[1] + Vector2(-tw * 0.5 - 6.0, -it[3] * 0.6), Vector2(tw + 12.0, it[3] * 1.3)).intersects(w):
				bad.append("%s at %s across a ship's name %s" % [str(it[0]).get_slice(" · ", 0), it[1], w])
	return bad


## Guard: labels drawn this frame whose leader or dot touches ANOTHER
## label's box (same box math as _draw_flat_labels). Texts of the faults.
func leader_faults() -> Array:
	var f: Font = ThemeDB.fallback_font
	var boxes: Array = []
	for it in _flat_labels:
		var fs: int = it[3]
		var w := f.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var at: Vector2 = it[1] + Vector2(-w * 0.5, fs * 0.35)
		boxes.append(Rect2(at + Vector2(-6.0, -fs * 0.95), Vector2(w + 12.0, fs * 1.3)))
	var bad: Array = []
	for i in _flat_labels.size():
		var dot = _flat_labels[i][4]
		if dot == null:
			continue
		var tip := _leader_tip(boxes[i], dot)
		for j in boxes.size():
			if j == i:
				continue
			var o: Rect2 = boxes[j]
			if o.grow(2.0).has_point(dot) or (tip.distance_to(dot) > 10.0 and _seg_hits_rect(tip, dot, o.grow(2.0))):
				bad.append("%s -> %s" % [str(_flat_labels[i][0]).get_slice(" · ", 0), str(_flat_labels[j][0]).get_slice(" · ", 0)])
	return bad


## Where a label's leader leaves its plate (same rule as _draw_flat_labels).
static func _leader_tip(r: Rect2, dot: Vector2) -> Vector2:
	return Vector2(clampf(dot.x, r.position.x, r.end.x), r.end.y if dot.y > r.end.y else r.position.y)


## Does a segment come within the rect (edges or inside)?
static func _seg_hits_rect(a: Vector2, b: Vector2, r: Rect2) -> bool:
	if r.has_point(a) or r.has_point(b):
		return true
	var c := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		if Geometry2D.segment_intersects_segment(a, b, c[i], c[(i + 1) % 4]) != null:
			return true
	return false


## A label at `r` whose leader runs to `dot`: does the leader or its dot
## touch a kept label (6 px clear; a leader shorter than the draw's 10 px
## is not drawn)?
static func _leader_crosses(r: Rect2, dot: Vector2, kept: Array[Rect2]) -> bool:
	var tip := _leader_tip(r, dot)
	var drawn := tip.distance_to(dot) > 10.0 and not r.has_point(dot)
	for o in kept:
		if o.grow(8.0).has_point(dot):
			return true
		if drawn and _seg_hits_rect(tip, dot, o.grow(6.0)):
			return true
	return false


## A new label at `r` sits on a kept label's leader or dot.
static func _touches_leaders(r: Rect2, lines: Array) -> bool:
	var g := r.grow(6.0)
	for ln in lines:
		if g.grow(2.0).has_point(ln[1]):
			return true
		if (ln[0] as Vector2).distance_to(ln[1]) > 10.0 and _seg_hits_rect(ln[0], ln[1], g):
			return true
	return false


## QA r7: a ship that passes a throat, wraps at a hollow's edge or takes a
## wormhole brings its crew on EVA along (same place and drift relative to
## the hull), or they were left 20+ km behind with no way back.
## `from_sys`: the system the ship left (space-local: only suits there come
## along, and they take the ship's new system). -1 = any.
func _carry_along(s: Node, old_xf: Transform3D, from_sys: int = -1) -> void:
	var evas = arena.get("evas")
	if evas == null:
		return
	var new_xf: Transform3D = s.global_transform
	var rel_xf: Transform3D = new_xf * old_xf.affine_inverse()
	for peer in evas:
		var ev: Dictionary = evas[peer]
		var p: Vector3 = ev.get("pos", Vector3.ZERO)
		if from_sys >= 0 and int(ev.get("sys", -1)) >= 0 and int(ev.sys) != from_sys:
			continue
		if not Eva.comes_along(arena, s, old_xf, p, int(ev.get("team", -1)), int(ev.get("from", 0)), from_sys):
			continue
		ev.pos = rel_xf * p
		if ev.has("sys"):
			ev.sys = ship_system(s)
		ev.erase("frame")   # re-anchor to the hull where it came out
		if ev.has("vel"):
			ev.vel = rel_xf.basis * (ev.vel as Vector3)

## Suits obey the hollows too: a drifting crewman leaves one edge and comes
## back in at the opposite one (never lost in the void between hollows).
func _wrap_evas() -> void:
	var evas = arena.get("evas")
	if evas == null:
		return
	for peer in evas:
		var ev: Dictionary = evas[peer]
		var p: Vector3 = ev.get("pos", Vector3.ZERO)
		var sys: int = int(ev.get("sys", -1))
		if sys < 0:
			sys = system_of(p)
		var st := system(sys)
		if not st.has("tangle"):
			continue
		var local: Vector3 = p - st.offset
		if hollow_at(sys, local) >= 0:
			continue
		var h: Dictionary = st.tangle.hollows[nearest_hollow(sys, local)]
		var rel: Vector3 = local - h.pos
		ev.pos = to_world(sys, h.pos - rel.normalized() * (float(h.r) - 20.0))

# --- Hazard query (QA r8: cruise flew straight into stars and gas giants) -----------

## Volumes that kill or crush in system `sys` right now: [[world centre,
## radius, what]]. Stars (corona or heat band, whichever is wider), gas
## balls, solid worlds and their air, gas giants' crushing depth, black
## holes' horizons (with margin for their pull), rogue planets, antimatter.
func hazard_volumes(sys: int) -> Array:
	var s := system(sys)
	var out: Array = []
	if phenomena:
		for sp in phenomena.stars(s):
			var st: Dictionary = sp[1]
			var r: float = maxf(float(st.kill), float(st.heat))
			if st.kind == "star":
				# Space-big: heat reaches 1.8 radii and gravity pulls at its edge,
				# so cruise and bots keep a margin (and a Cepheid's heat breathes).
				if "pulsating" in SystemTypes.T[s.type].effects:
					r *= 1.0 + float(phenomena.PULSE_SWING)
				r = r * 1.06 + 600.0
			if st.kind == "gas":
				r = float(st.r) * 1.25
			elif st.kind == "hole":
				r = maxf(r, float(st.kill) * 1.5)
			if r > 0.0:
				out.append([sp[0], r, "the %s" % ("black hole" if st.kind == "hole" else "star")])
	var now: float = arena.match_rules.clock if arena and arena.match_rules else 0.0
	for p in s.planets:
		if p.size() >= 5 and Gen.planet_consumed(p, now):
			continue
		var gas: bool = p[3] in ["gas", "ice_giant"]
		out.append([s.offset + Gen.planet_pos(p, now), float(p[1]) * (1.25 if gas else 1.1), "a gas giant" if gas else "a world"])
	for f in s.features:
		match str(f.kind):
			"wandering_bh", "primordial_bh":
				out.append([s.offset + Gen.feature_pos(f, now), float(f.kill) * 2.0, "a black hole"])
			GiantAsteroid.KIND:
				# (One ball: between two that overlap a bot found no way round.)
				out.append([s.offset + f.pos, GiantAsteroid.ROUND, "the giant asteroid"])
			"rogue_planet":
				out.append([s.offset + Gen.feature_pos(f, now), float(f.radius) * 1.1, "a rogue planet"])
			"antimatter":
				out.append([s.offset + f.pos, float(f.radius) + 100.0, "antimatter"])
	return out


## G 2026-12-16 (Core rule, G's decision): space never destroys a Core; it
## only ends through capture. A loose Core inside anything that would kill
## a ship coming for it (a star's heat, past a horizon, a world, a gas
## giant, antimatter, a relativistic jet, a hole's disc) is pushed out to
## the nearest safe point. [safe world pos, what it was thrown clear of]
## or [] when pos is already safe. "what" = "" with a pos means there was
## no safe room left in this system (a devourer): use core_refuge.
const CORE_CLEAR_MARGIN := 150.0
const CORE_DISC_HALF := 260.0      # the accretion disc's half thickness (phenomena _tick)

func core_clear_of(sys: int, pos: Vector3) -> Array:
	var zones := hazard_volumes(sys)
	var s := system(sys)
	var limit: float = Gen.radius_of(s) * 1.1
	var p := pos
	var what := ""
	for k in 800:
		var d := cruise_danger_at(p, zones, CORE_CLEAR_MARGIN, sys)
		var disc := _core_disc(s, p)
		if d.is_empty() and disc.is_empty():
			return [] if what == "" else [p, what]
		if not d.is_empty():
			what = str(d[0])
			p += (d[1] as Vector3) * 200.0
		else:
			what = str(disc[0])
			p = disc[1]
		if (p - s.offset).length() > limit:
			return [p, ""]   # the whole system is deadly: no room left here
	return [p, ""]


func _core_disc(s: Dictionary, p: Vector3) -> Array:
	if phenomena == null:
		return []
	var list: Array = phenomena.stars(s)
	for si in list.size():
		var st: Dictionary = list[si][1]
		if st.kind != "hole":
			continue
		var c: Vector3 = list[si][0]
		var ly: float = p.y - s.offset.y
		if absf(ly) > CORE_DISC_HALF + CORE_CLEAR_MARGIN:
			continue
		if p.distance_to(c) < PhenomenaArt.disc_radius_of(s, st, si):
			var up := 1.0 if ly >= 0.0 else -1.0
			return ["a black hole's accretion disc", Vector3(p.x, s.offset.y + up * (CORE_DISC_HALF + CORE_CLEAR_MARGIN + 50.0), p.z)]
	return []


## Where a Core goes when its system can no longer hold it (a devourer has
## sealed or eaten it): the nearest system by light-years that can still be
## entered, at its gate toward the lost system if they are linked, then
## pushed clear of anything deadly. [sys, world pos] or [] if none.
func core_refuge(from_sys: int) -> Array:
	var here := system(from_sys)
	var best := -1
	var best_d := INF
	for sy in data.get("systems", []):
		if sy.id == from_sys or no_entry(sy.id):
			continue
		if phenomena and phenomena.jumps_eaten(sy):
			continue
		var d: float = (sy.ly as Vector2).distance_to(here.ly)
		if d < best_d:
			best_d = d
			best = sy.id
	if best < 0:
		return []
	var to := system(best)
	var pos: Vector3
	if to.jumps.has(from_sys):
		pos = jump_point(best, from_sys) - (to.jumps[from_sys] as Vector3).normalized() * 400.0
	else:
		pos = to_world(best, Vector3(Gen.star_reach(to) + 2500.0, 0, 0))
	var clear := core_clear_of(best, pos)
	return [best, clear[0] if not clear.is_empty() else pos]


## The first hazard volume (plus margin) the straight segment a -> b
## crosses: {} when clear, else {"centre", "radius", "what", "t" (0..1 along
## the segment where it gets closest)}. Points already inside a volume
## report it too.
func segment_hazard(a: Vector3, b: Vector3, margin := 300.0, in_sys := -1) -> Dictionary:
	var best := {}
	var best_t := INF
	var ab := b - a
	var len2 := maxf(ab.length_squared(), 0.001)
	for h in hazard_volumes(system_of(a) if in_sys < 0 else in_sys):
		var c: Vector3 = h[0]
		var r: float = float(h[1]) + margin
		var t := clampf((c - a).dot(ab) / len2, 0.0, 1.0)
		if (a + ab * t).distance_to(c) < r and t < best_t:
			best_t = t
			best = {"centre": c, "radius": r, "what": h[2], "t": t}
	return best


## Where to steer on the way from a to b so the leg stays outside every
## hazard: b itself when the line is clear, else a waypoint beside the first
## hazard on the side the line already passes (margin metres clear).
## Tangled space: nav_local already handles routing there.
## The next point of the clear way round this system's regions (dust, clouds,
## rock rings, belts) for a ship bound for `dest` (world), or `dest` itself
## when the line is open. One source for the bots and the CLEAR WAY arrow
## (GalaxyGen.clear_way). The way is kept on the ship and refreshed when the
## goal moves or after WAY_KEEP seconds.
const WAY_KEEP := 15.0
const CLOSE_WAY := 15000.0   # m to the goal within which the fine search leads
var _way_free := {}   # sys id -> route grid
var _way_free_t := {}


func way_round(ship: Node, dest: Vector3) -> Vector3:
	var sd := system(ship_system(ship))
	if sd.is_empty() or sd.has("tangle"):
		return dest
	var R := Gen.radius_of(sd)
	var a: Vector3 = ship.global_position - sd.offset
	var b: Vector3 = dest - sd.offset
	if b.length() > R * 1.1:
		return dest
	# The last kilometres first: the coarse grid below leads through dust there.
	if a.distance_to(b) < maxf(CLOSE_WAY, R * 0.08):
		var next := _way_close(ship, sd, a, b)
		if next != b or a.distance_to(b) < R * 0.08:
			return sd.offset + next
	if not _way_free.has(sd.id) or (sd.get("turns", false) and arena._time - float(_way_free_t.get(sd.id, -99.0)) > 15.0):
		_way_free[sd.id] = Gen.fly_free(sd)   # (a dust arm turns: look again)
		_way_free_t[sd.id] = arena._time
	var w: Dictionary = ship.get_meta("way_round", {})
	var now: float = arena._time
	if w.is_empty() or int(w.sys) != int(sd.id) or (w.to as Vector3).distance_to(b) > 3000.0 or now - float(w.t) > WAY_KEEP:
		var pts: Array = [] if Gen.line_clear(sd, a, b, _way_free[sd.id]) else Gen.clear_way(sd, a, b, _way_free[sd.id])
		w = {"sys": int(sd.id), "to": b, "t": now, "pts": pts}
		ship.set_meta("way_round", w)
	var near := clampf(ship.velocity.length() * 2.0, 2500.0, 5000.0)
	if w.pts.size() > 1 and sd.features.any(func(f): return f.has("split") and Gen.on_gorge_line(f, w.pts[0]) and Gen.on_gorge_line(f, w.pts[1])):
		# A cruising ship goes on for 3 s the way it went: the turn into the
		# opening starts that much sooner, or it swings into the rock beside it.
		near = maxf(near, ship.velocity.length() * 2.8)
	elif w.pts.size() > 1 and sd.features.any(func(f): return f.has("split") and Gen.on_gorge_line(f, w.pts[0])):
		near = maxf(near, minf(ship.velocity.length() * 0.8, 8000.0))   # and the turn out of it
	while w.pts.size() > 1 and Vector2(w.pts[0].x - a.x, w.pts[0].z - a.z).length() < near:
		w.pts.remove_at(0)
	for f in sd.features:
		if f.has("split") and w.pts.size() > 0:
			# Between the halves of a broken planet a ship is led along the middle
			# line, not at its far end: 12 km/s of drift carried it into the rock.
			var on: Vector3 = Gen.gorge_lead(f, a, w.pts[0], ship.velocity.length())
			if on != Vector3.INF:
				return sd.offset + Vector3(on.x, a.y, on.z)
	if w.pts.size() <= 1:
		return dest
	return sd.offset + Vector3(w.pts[0].x, a.y, w.pts[0].z)


## The last kilometres (DustWay): the kept corners, or `dest` with no dust between.
const CLOSE_TURN := 500.0    # m to a corner that counts as passed
const CLOSE_BODY := 900.0    # m kept from a star or giant: more than safe_detour's 400, so that one keeps still
const CLOSE_AGAIN := 2.0     # s
const CLOSE_LOOK := 1.0      # s between two looks along the straight way
func _way_close(ship: Node, sd: Dictionary, a: Vector3, b: Vector3) -> Vector3:
	var now: float = arena._time
	var w: Dictionary = ship.get_meta("way_close", {})
	var t: float = phenomena.clock() if phenomena else 0.0
	# A goal that moves (a carrier to escort) is searched for anew every other second.
	if w.is_empty() or int(w.sys) != int(sd.id) or now - float(w.t) > (CLOSE_AGAIN if (w.to as Vector3).distance_to(b) > CLOSE_TURN else WAY_KEEP):
		w = {"sys": int(sd.id), "to": b, "t": now, "look": -99.0, "pts": []}
		if DustWay.has_dust(sd):
			var beside: Vector3 = safe_detour(sd.offset + a, sd.offset + b, 400.0, int(sd.id)) - sd.offset
			if DustWay.on_line(sd, a, b, t) or (beside.distance_to(b) > 1.0 and DustWay.on_line(sd, a, beside, t)):
				w.pts = DustWay.corners(sd, a, b, t, hazard_volumes(int(sd.id)).map(func(h): return [h[0] - sd.offset, float(h[1]) + CLOSE_BODY]))
		ship.set_meta("way_close", w)
	if w.pts.size() > 1 and now - float(w.look) > CLOSE_LOOK:
		w.look = now
		while w.pts.size() > 1 and (Vector2(w.pts[0].x - a.x, w.pts[0].z - a.z).length() < CLOSE_TURN or (not DustWay.on_line(sd, a, w.pts[1], t) and segment_hazard(sd.offset + a, sd.offset + w.pts[1], 400.0, int(sd.id)).is_empty())):
			w.pts.remove_at(0)
	return b if w.pts.size() <= 1 else Vector3(w.pts[0])


func safe_detour(a: Vector3, b: Vector3, margin := 400.0, in_sys := -1) -> Vector3:
	var h := segment_hazard(a, b, margin, in_sys)
	if h.is_empty():
		return b
	var c: Vector3 = h.centre
	var r: float = h.radius
	var ab: Vector3 = b - a
	var closest: Vector3 = a + ab * float(h.t)
	var side: Vector3 = closest - c
	side -= ab.normalized() * side.dot(ab.normalized())
	if side.length() < 1.0:
		side = ab.cross(Vector3.UP)
		if side.length() < 1.0:
			side = ab.cross(Vector3.RIGHT)
	# Space-big: round a star wide enough to stay outside its mass shadow
	# (Phenomena.shadow_why), so pulse cruise keeps running on the way round
	# instead of crawling along the shadow's edge.
	var ring := 1.3 if str(h.what).contains("star") or str(h.what).contains("sun") else 1.15
	var way: Vector3 = c + side.normalized() * r * ring
	# Already inside it: head straight out first.
	if a.distance_to(c) < r:
		way = c + (a - c).normalized() * r * ring
	return way


## Cruise (systems.gd): is a world point inside a hazard volume (zones from
## hazard_volumes, passed in so callers sample cheaply) or a relativistic
## jet, with `margin` to spare? [what, way out (unit)] or [] when clear.
func cruise_danger_at(p: Vector3, zones: Array, margin := 0.0, in_sys := -1) -> Array:
	for z in zones:
		var rel: Vector3 = p - z[0]
		if rel.length() < float(z[1]) + margin:
			return [z[2], rel.normalized() if rel.length() > 0.1 else Vector3.UP]
	if phenomena == null:
		return []
	var s := system(system_of(p) if in_sys < 0 else in_sys)
	if "jets" in phenomena.effects(s):
		var local: Vector3 = p - s.offset
		var d := local.length()
		if d > 1.0:
			for jd in phenomena.jet_dirs(s, d / Gen.radius_of(s)):
				var along: float = local.dot(jd)
				var off: Vector3 = local - jd * along
				if along > 0.0 and off.length() < phenomena.JET_RADIUS * 3.0 + margin:
					return ["a relativistic jet", off.normalized() if off.length() > 0.1 else jd.cross(Vector3.UP).normalized()]
	return []

## Speed factor in a curved hollow at a local point (1 = flat).
static func tangle_scale(h: Dictionary, local: Vector3) -> float:
	var rho: float = clampf(local.distance_to(h.pos) / float(h.r), 0.0, 1.0)
	match str(h.get("curve", "flat")):
		"hyperbolic":
			return 1.0 - 0.6 * rho * rho
		"spherical":
			return 1.0 + 0.6 * rho * rho
	return 1.0


## Where a ship shows on sensors seen from `viewer` (world positions), or
## null for normal space. In tangled space every ship in the system is
## sensed, but each as its hollow's echo count of copies (0 = not at all),
## turned about the hollow's echo axis; one of them is the real one.
func contact_echoes(viewer: Vector3, target: Node, in_sys := -1):
	var sys := (system_of(viewer) if not Space.STACKED else ship_system(target)) if in_sys < 0 else in_sys
	var st := system(sys)
	if not st.has("tangle") or ship_system(target) != sys:
		return null
	var local: Vector3 = target.global_position - st.offset
	var hi := hollow_at(sys, local)
	if hi < 0:
		return null
	var h: Dictionary = st.tangle.hollows[hi]
	var n: int = int(h.get("echo", 1))
	var out: Array = []
	for j in n:
		out.append(st.offset + h.pos + (local - h.pos).rotated(h.echo_axis, TAU * j / maxf(n, 1)))
	return out


## NPC and bot departures (G 2026-12-10: "the other ship leaving looked
## scuffed as they turned strangely"): at the gate a ship sheds speed, turns
## smoothly to face out through the lane (away from the system's centre)
## and only then jumps. Returns [helm, ready]: drive the ship with helm each
## tick; ready = slow and lined up, so press the drive or hop now.
const DEPART_ALIGN_DEG := 8.0
const DEPART_SPEED := 12.0
const DEPART_GIVE_UP := 20.0      # seconds lining up before it goes anyway

func depart_helm(s: Node, to: int) -> Array:
	var here: int = ship_system(s)
	var gate: Vector3 = jump_point(here, to)
	var out: Vector3 = gate - system(here).offset
	out = out.normalized() if out.length() > 1.0 else -s.global_basis.z
	var inv: Basis = s.global_basis.inverse()
	var local: Vector3 = inv * out
	var off: float = rad_to_deg((-s.global_basis.z).angle_to(out))
	# Proportional turn, eased near the target so it settles, never a flip.
	var k := 0.6 + 0.6 * clampf(off / 45.0, 0.0, 1.0)
	var turn := Vector3(clampf(local.y * k, -0.7, 0.7), clampf(-local.x * k, -0.7, 0.7), 0.0)
	if local.z > 0.0 and absf(local.x) < 0.2:
		turn.y = -0.7 if local.x > 0.0 else 0.7   # straight behind: swing one way
	# Shed speed with the thrusters (against the motion), gently.
	var move := Vector3.ZERO
	var spd: float = s.velocity.length()
	if spd > DEPART_SPEED * 0.5:
		move = (inv * -s.velocity).normalized() * clampf(spd / 30.0, 0.2, 1.0)
	var ready: bool = off < DEPART_ALIGN_DEG and spd < DEPART_SPEED
	# A ship that can't turn or brake (lost thrusters) still leaves after a while.
	var now: float = arena._time
	var since: Array = s.get_meta("depart_since", [-1, now, now])
	if int(since[0]) != to or now - float(since[2]) > 2.0:
		since = [to, now, now]   # a fresh approach to this gate
	since[2] = now
	s.set_meta("depart_since", since)
	if now - float(since[1]) > DEPART_GIVE_UP:
		ready = true
	return [{"move": move, "turn": turn, "volley": s.inputs.get("helm", {}).get("volley", 0)}, ready]


# --- Emergency jump (disengage) -------------------------------------------------
# G 2026-12-10: "a note off FTL's book": ships with the systems can disengage
# by hyperjump, which makes the drive a point to focus, and it "should be
# easily stopped". Vision D1-D3 (provisional knobs): from anywhere toward the
# lane the pilot faces, slower and dearer than a gate jump, lost to a hit on
# the drive or a tether, paused by a stunned helm, not inside a gravity well.

## Why `ship` can't start an emergency jump here, or "".
func emergency_allowed(ship: Node) -> String:
	if not built:
		return "The galaxy is still loading"
	if not Net.settings.get("emergency_jump", true):
		return "Emergency jumps are off in this match"
	if ship.design.get("base", false):
		return "Bases cannot jump"
	var sys := ship_system(ship)
	if is_lone_hole(sys) or (phenomena != null and phenomena.has_method("jumps_eaten") and phenomena.jumps_eaten(system(sys))):
		return "This black hole lets nothing out"
	if system(sys).links.is_empty():
		return "No jump lanes here"
	if emergency_target(ship) < 0:
		return "Every lane here leads into a lone black hole: no emergency jump"
	var well := gravity_well(ship.global_position, ship_system(ship))
	if well != "":
		return "Too deep in %s's gravity for an emergency jump: get clear of it" % well
	var t := tethered(ship)
	if t != "":
		return "Can't jump: " + t
	return ""


## Gravity wells block emergency jumps: stars and planets only (not asteroid
## pockets, so fights near a farm can still end in a jump; vision caution).
func gravity_well(pos: Vector3, in_sys := -1) -> String:
	var sys := system_of(pos) if in_sys < 0 else in_sys
	var s := system(sys)
	if s.has("tangle"):
		return "folded space"
	var local: Vector3 = pos - s.offset
	if Gen.star_reach(s) > 0.0 and local.length() < Gen.star_reach(s) * 1.25 + 600.0:
		return "the star"
	var now: float = arena.match_rules.clock if arena and arena.match_rules else 0.0
	for p in s.planets:
		var pp: Vector3 = Gen.planet_pos(p, now) if p.size() >= 5 else p[0]
		if local.distance_to(pp) < float(p[1]) * 1.5 + 400.0:
			return "a planet"
	return ""


## A tractor beam on the ship or a docking spike in it, as text, or "".
func tethered(ship: Node) -> String:
	var key := "ship:%d" % ship.ship_id
	for id in arena.ships:
		var o = arena.ships[id]
		if o != ship and is_instance_valid(o) and o.alive and o.get("tractor_on") == key:
			return "a tractor beam holds the ship"
	for d in arena.get("docks") if arena.get("docks") != null else []:
		if int(d.get("a", -1)) == ship.ship_id or int(d.get("b", -1)) == ship.ship_id:
			return "a docking spike holds the ship"
	return ""


## Where an emergency jump from here goes: the linked system whose jump
## point lies most nearly where the nose points (the pilot picks by facing,
## as gates are picked by flying to them).
func emergency_target(ship: Node) -> int:
	var sys := ship_system(ship)
	var nose: Vector3 = -ship.global_basis.z
	var best := -1
	var best_dot := -INF
	for to in system(sys).links:
		if no_entry(to):
			continue   # never a lone black hole: certain death (vision)
		var d: float = nose.dot((jump_point(sys, to) - ship.global_position).normalized())
		if d > best_dot:
			best_dot = d
			best = to
	return best


func _exit_tree() -> void:
	Clarity.view_sys = -1   # back to a test fight / menu: no system filter
	Clarity.view_far = 0.0


## A landing site on its world: levelled ground and lamps. The world stops
## turning, or its ground would slide away under them.
func _mark_site(root: Node3D, world: Node3D, si: Dictionary, r: float) -> void:
	var mat: ShaderMaterial = world.get_child(0).material_override
	var d: Vector3 = world.basis.inverse() * (si.up as Vector3)
	mat.set_shader_parameter("site_dir", Vector4(d.x, d.y, d.z, LandingSites.WIDE / r))
	mat.set_shader_parameter("spin", 0.0)
	if DisplayServer.get_name() == "headless":
		return
	var marks := PostGround.site_marks(r, LandingSites.WIDE)
	root.add_child(marks)
	marks.transform = Transform3D(PostGround._turn(si.up), si.pos)
	_name_site(root, si, si.pos - si.up * r, r)


## Its name in the world, with the map's sign on the spot (vision, 24 Dec).
func _name_site(root: Node3D, si: Dictionary, middle: Vector3, r: float) -> void:
	var l := PhenomenaArt.label(LandingSites.WORD, si.pos, LandingSites.COL)
	l.set_meta("site", [si.pos, middle, r, si])
	root.add_child(l)


const SITE_NEAR := 2500.0   # m: from here its lights on the ground say it, and a base there has its own name
## Over the site while you see the ground there; round the back of its world
## it says so and points at the world itself.
func _place_site_label(l: Label3D, cam: Camera3D, solids: Array) -> void:
	var site: Array = l.get_meta("site")
	var root := l.get_parent() as Node3D
	var from := cam.global_position
	var spot := root.to_global(site[0])
	var mid := root.to_global(site[1])
	var up := cam.global_basis.y
	var seen := (from - spot).dot(spot - mid) > 0.0 and not hidden_behind(from, spot, solids)
	l.text = LandingSites.WORD if seen else LandingSites.WORD + ", far side"
	l.set_meta("body_local", site[0] if seen else site[1])
	l.global_position = spot + up * from.distance_to(spot) * 0.1 if seen \
		else mid + up * (float(site[2]) * 1.15 + from.distance_to(mid) * 0.04)
