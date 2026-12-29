class_name Phenomena
extends Node3D
## What the space around a ship does to it (thread "Fill the galaxy with
## varied systems", G's feedback 06-08). Every star, planet and feature in
## system_types.gd changes play here; the looks are in phenomena_art.gd.
##
## Host: hazards, harvesting, events (flares, quakes, eruptions, gas flashes,
## antimatter blasts). Clients: warnings and flashes sent by the host, moving
## things (comets, storms, runners) placed from the synced match clock.
##
## Everything hurts through the normal damage model (parts break and break
## off, shields soak first, rooms catch fire, crew take damage), so repair,
## fire crews and shields matter against the environment as they do in a
## fight. Numbers are knobs at the top.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")
const Interior := preload("res://scripts/interior/interior.gd")

const TICK := 0.25                 # seconds between heavy checks per ship
# Stars
const HEAT_FIRE_CHANCE := 0.05     # per tick per hit part at the inner edge
const HEAT_PARTS := 4              # star-facing parts that share the heat
# Harvest (collectors in a heat band or skimming gas): pickups per second
# per collector at the best spot; collectors pull them in as usual.
const HARVEST_GAP := 1.0
const HARVEST_MULT := 10.0         # units per second per collector = rate x this x depth
# Planets
const CRASH_SAFE := 3.0            # m/s into a solid world that only scrapes
const CRASH_DAMAGE := 10.0         # HP per m/s per part on the contact side
const VINE_DAMAGE := 0.3           # thorn vines (tangled space) are wood, not worlds
const GAS_DRAG := 0.8              # per second at full depth
const GAS_CRUSH := 120.0           # HP/s per outer part at full depth
const ATMO := 1.06                 # atmosphere shell (x radius): drag, no pulse
# Features
const DUST_THRUST := 0.6
const GRIT_SPEED := 40.0
## Grit (QA R17 + vision): flying fast in dust hurts, but it builds over
## seconds (GRIT_BUILD to full) and never kills a ship in a moment; cruise
## drops out at a dust edge (ShipSystems._step_dust), so Shift alone never kills.
const GRIT_BUILD := 6.0            # s inside above GRIT_SPEED to full grit
const GRIT_DPS := 24.0             # HP/s at full grit per 100 m/s over GRIT_SPEED
const GRIT_RESET := 1.5            # s out of grit and the build starts over
const ION_STORM_GAP := 3.0         # seconds between strikes on a 12 m ship
const RADIATION_CREW := 3.0        # crew HP/s in rooms with no shield up
const STRANGE_ROT := 6.0           # HP/s on a strange part, at least...
const STRANGE_ROT_FRAC := 0.3      # ...this share of its max HP per second (~3 s a part)
const STRANGE_SPREAD := 3.0        # seconds between the rot creeping one part further (faster as it grows)
static var WHOLE_SHIP: bool = not "--shield-side" in OS.get_cmdline_user_args()   # see _strangelets; the switch flies the rule of before 29 Dec
const STRANGE_TOUCH := 0.25        # new rotting parts per second, unshielded, at flux 1
# Strangelets are charged nuggets: a ship's shield field deflects them, at a
# cost, before they can touch ordinary matter. No shield facing the flux = contact.
const STRANGE_FLUX_SHIELD := 10.0  # shield HP/s a cloud (flux 1) costs the facing arc
const STRANGE_WIND := 0.5          # system-wide flux around a strange quark star
## Shield HP/s a system's full wind costs a ship, whatever its size (knob): a battery
## segment holds 100, so 10 is six segments a minute, a trip of four every 40 s:
## somebody aboard carries for it (vision, 29 Dec; at 5 it was a chore).
const STRANGE_WIND_DRAIN := 10.0
const STRANGE_BURST_GAP := [140.0, 320.0]
const STRANGE_BURST_WARN := 20.0
const STRANGE_BURST := 420.0       # shield HP a crust burst throws at the star-facing arc
const STRANGE_BURST_PART := 140.0  # unblocked burst HP per converted part
const STRANGE_HOLD := 0.12         # shield HP/s per unit of strange matter carried
const STRANGE_HOLD_MAX := 9.0
const STRING_CUT := 400.0          # HP to each part on the cut line
const ANTIMATTER_RESPAWN := 180.0
const DARK_SIGHT := 300.0          # dark nebula: unseen beyond this
const EMISSION_SIGHT := 600.0
const WIND_SIGHT := 600.0            # Wolf-Rayet shell gas (vision 19 Dec): unseen beyond this; art draws the fog wall here too
const SOOT_SPEED := 490.0         # m/s: a Dart's plain cruise in soot; times the system's soot_pace (GalaxyGen._dust_to_soot)
const SOOT_SIGHT := 450.0          # carbon star soot clouds: unseen beyond this (its own felt difference from plain dust)
# System effects
const WIND_ACCEL := 3.0
const SHELL_WIND_SHARE := 0.3     # Wolf-Rayet shell: outward push = this share of the ship's own thrust (vision 19 Dec: hard to push in, easy to be blown out; 23 Dec: straight in 2-3.5x the gap, was 0.65 when the gap took 123 s, now about 45 s)
const SHELL_BLOWN := 2.5           # cruising outward in a WR shell: the wind carries you (times 1 + the share above: 3.3, as with 2.0 and 0.65)
const SHELL_PACE := 1.45          # cruise against the wind, times plain cruise: straight from gate to gate costs about 3 clear ways (vision 24 Dec; was 4)
const CLOUD_SPEED := 820.0        # m/s: a Dart's plain cruise in a cloud (GalaxyGen._pace_cloud)
const SHELL_WIND_DRIFT := 1.5      # m/s^2 floor: wrecks and dead hulls drift out to the shell's outer edge
const PUSH_ACCEL := 4.0
const DILATION := 0.7
const DILATION_RANGE := 2800.0   # metres beyond the kill radius (space scale keeps the depth)
const RADIATION_RANGE := 10000.0
const RADIATION_SHIELD := 8.0      # shield HP/s drained near a blue giant
const CHARGE_FILL := 20.0          # s in a charged belt that fill empty batteries (a crew at rest does it in 45)
const LENS_R := 6000.0             # m, the dark matter that bends the light
const LENS_SPOT := 1500.0          # its middle, where a ship can look through it
const LENS_STILL := 30.0           # m/s, "holds still"
const LENS_OPEN := 4.0             # s of that before the view opens
const CHARGE_HOLD := 10.0          # s without a shot fired or taken before it fills
const BELT_SHIELD := 10.0          # shield HP/s per arc in a radiation cloud or belt
const COLD_THRUST := 0.8
const BLACKHOLE_PULL := 6.0        # m/s^2 at 1 km, falls off with distance
const PULSAR_PERIOD := 40.0   # one turn; it has two beams, one from each magnetic pole ...
const PULSAR_BEAT := 20.0     # ... so one comes by every 20 s
const PULSAR_WARN := 5.0
## Each beam is a fan (vision 24 Dec, the lighthouse): half its width and
## height as shares of the way from the star, 3 km wide at a pulsar system's rim,
## never less than the old strip. Out there it goes round about as fast as a
## Dart cruises. It is as high as the straight way between two gates needs
## (that rises to 9 % of the way out), but never so high that a gate stands in it.
const PULSAR_WIDE := 0.0205
const PULSAR_HIGH := 0.1
const PULSAR_TOP := 3500.0    # m: half its height at most (gates stand 3.8 km and more off the plane)
const PULSAR_LEAST := Vector2(40.0, 200.0)
const PULSAR_HOLD := 8.0      # s without cruise after it has passed over you
static func pulsar_half(from_star: float) -> Vector2:
	return Vector2(maxf(PULSAR_LEAST.x, from_star * PULSAR_WIDE), clampf(from_star * PULSAR_HIGH, PULSAR_LEAST.y, PULSAR_TOP))


## Is a system-local point in the beam at time t?
static func in_pulsar_beam(local: Vector3, t: float) -> bool:
	var ang := TAU * fmod(t / PULSAR_PERIOD, 1.0)
	var beam := Vector2(cos(ang), sin(ang))   # (x, z), as it is drawn (rotation.y = -ang)
	var flat := Vector2(local.x, local.z)
	var half := pulsar_half(flat.length())
	return flat.length() > 150.0 and absf(local.y) < half.y and absf(beam.cross(flat)) < half.x   # both ways: two beams


const FLARE_GAP := [240.0, 420.0]
const FLARE_WARN := 60.0       # vision 23 Dec: time to reach shade (--flare-shelter), rare enough to be read
const FLARE_FLOOR := 0.25      # a star's flare never takes a part below this share: no full-hull ship dies of one
const BLAST_FLOOR := 0.45      # ...and a nova or eruption, which can reach every part of a small ship (a ship is lost under 35% in all)
const QUAKE_GAP := [80.0, 220.0]
const QUAKE_WARN := 10.0
const ERUPT_GAP := [80.0, 220.0]
const ERUPT_WARN := 8.0
const GASFLASH_GAP := [60.0, 180.0]
const SHELL_SPEED := 14.0          # m/s, supernova shock front
const SHELL_THICK := 200.0
const PULSE_PERIOD := 190.0        # Cepheid beat (s)
const PULSE_SWING := 0.25          # +-25% corona and heat band
const NOVA_GAP := [240.0, 480.0]   # novae and giant eruptions: the flare rule (60 s, rare); 25 s left 2 of 8 Darts no way to shade
const NOVA_WARN := 60.0
const LBV_GAP := [240.0, 480.0]
const LBV_WARN := 60.0
const JET_PERIOD := 150.0          # microquasar jet precession (s)
const JET_CONE := 0.6              # radians: half-angle of the precession cone
const JET_RADIUS := 90.0           # metres: a jet's thickness
const LAVA_HEAT := 1.15            # a lava world burns out to this share of its radius
const HOT_RADIATION := 15.0        # shield HP/s drained everywhere (colliding-wind binary)
const PBH_PULL := 25.0             # primordial black hole: m/s^2 at 150 m
const DEEP_PULL := 15.0            # lone black hole: m/s^2 at 1 km (falls as d^-1.5)
const DEEP_PULL_FLOOR := 1.0       # ...and at least this anywhere in the system
const DEVOUR_SWALLOW := 600.0      # s after the last meal until the horizon reaches the jump points (G 19:03)
const LONE_PULL := 40.0            # a lone black hole: m/s^2 everywhere, more than any engine (G: no way out)
const GW_WARN := 30.0              # merging holes: the chirp warning
const GW_PARTS := 14               # parts hit at the merger, at the centre (fewer far out)
const GW_DAMAGE := 160.0
const BOSENOVA_GAP := [220.0, 480.0]
const BOSENOVA_WARN := 20.0
const STAR_TURNS := 0.6           # of it: the star itself turns, heard and told once
const SEED_MINUTES := 7.0          # strange seed: minutes to convert a 20 km system (scales with size)
const BOSON_POWER := 20.0          # shield HP/s per arc refilled inside a boson star
const HALO_POWER := 10.0           # ... and in a lump of its halo
const HALO_FILL := 25.0            # s in a lump that fill empty batteries
const HALO_GONE := 60.0            # s the halo stays empty after a collapse
const BOSON_R := 3000.0            # boson star: radius of its (invisible) mass
const BOSON_G := 3.0               # m/s^2 at that radius, linear inside

# --- Relativity near holes (G 2026-12-10 13:15: "really get into the papers") ---
# Spin chi (a/M) per hole kind. The horizon r+ = st.kill, so M = r+ / (1 +
# sqrt(1 - chi^2)). Merged remnants spin ~0.69 (GW150914 measured 0.67).
# Jets need a fast spinner (Blandford-Znajek).
const HOLE_SPIN := {"blackhole": 0.7, "microquasar": 0.95, "devourer": 0.6, "lone_bh": 0.9,
	"binary_bh": 0.3, "merging_bh": 0.3, "white_hole": 0.5}
const MERGED_SPIN := 0.69
const PBH_SPIN := 0.2
const PROM_DPS := 70.0             # HP/s touching a prominence tube (shields first)
const PROM_ERUPT_DPS := 160.0      # inside an erupting rope
const PROM_PUSH := 60.0            # m/s^2 an eruption throws you outward along the rope's rise
const PROM_MIN_LIFE := 50.0       # s: shortest loop life (form 0.2 = 10 s, fade 0.22 = 11 s)
const PROM_KNEE := 0.5           # star radii: loops lower than this are drawn as they are
const PROM_KINK_H := 0.35         # star radii: the erupting helix's sideways swing is sized by at most this height
const PROM_MAX_REACH := Space.PROM_REACH       # star radii above the surface: no loop, erupting or flung, reaches past this (inside Space.HEAT_REACH, so the heat warning covers it)
const PROM_PACE_R := 1500.0       # star radius (m) whose loops move at full pace; bigger stars' loops move slower (G v0.15: "wobble too fast")
const PROM_SAMPLES := 32           # harm samples along a tube (the drawn tube has 64 rings)
const PROM_WIDEST := 0.5           # star radii: more than any tube's harm reaches from its middle (0.36)
const PROM_HARM_W := 1.3           # harm reaches a bit past the bright core (the drawn glow)
const PROM_KILL_SMALL := 1.5       # share of a shuttle's total HP lost per second in a tube (dies almost at once)
const PROM_MIN_EXPOSE := 0.8      # s: even a fast pass through a tube burns this long
const PROM_KILL_BIG := 0.25        # ... of a big ship's (hurts fast)
const PROM_GIANTS := ["red_giant", "carbon_star", "lbv", "cepheid", "blue_giant", "wolf_rayet"]
const LENS_REACH := 14.0           # bend shots within this many M of a hole
const INFALL_TIME := 24.0          # s of proper time horizon -> singularity, falling freely (game-scaled pi*M)
const INFALL_THRUST_COST := 2.5    # burning at full thrust uses proper time this much faster (Lewis & Kwan 2007)
const INFALL_SPEED_REF := 80.0     # m/s: diving in this fast leaves half the time
const ERGO_CORO := 70.0            # m/s: frame dragging pulls a ship toward this co-rotation speed at the horizon (x chi/0.7)
const FREE_FALL_R := 3.0           # horizons: inside this, unpiloted ships fall freely (no arcade damping)
const TIDE_R := 1.3                # horizons: inside this, tides swing the nose radially outward
const TIDE_RATE := 0.5             # per second
const ERGO_DRAG := 30.0            # m/s^2 frame dragging at the ergosphere (falls as (2M/r)^3)
const WHITE_BLAST := 140.0         # m/s: a white hole throws back what reaches its horizon
const WHITE_BURN := 60.0          # HP to the facing parts (blueshifted light piled at the horizon)
const JET_SHEATH := 4.0            # x JET_RADIUS: the hot cocoon around a jet
const JET_SHEATH_SHIELD := 80.0    # shield HP/s drained in the sheath
const JET_PUSH := 25.0             # m/s^2 along the jet inside the sheath (ram pressure)
const JET_LOBE_R := 1400.0         # radio lobe at each jet's end (the terminal shock)
const JET_LOBE_SHIELD := 12.0
const JET_LOBE_PACE := 1.8         # cruise in the great lobes, times plain cruise: straight costs about 3 clear ways
const JET_LOBE_DRAG := 0.4

var galaxy: Node
var arena: Node
var _t: Dictionary = {}            # ship_id -> tick timer
var _harvest_t: Dictionary = {}
var _vines_by_sys: Dictionary = {}   # tangled space: system -> per hollow [vine spheres]
var _storm_t: Dictionary = {}
var bench_no_wind := false        # variety bench: test clouds without the system wind
var bare: Dictionary = {}         # ship_id -> [s without a shield in the wind, clock() then, 1 it runs | -1 it runs back, s it has]
var unheld: Dictionary = {}       # the same for strange matter in its hold that no shield holds
var strange_field: Dictionary = {}  # {sys, field, rocks {rock -> pieces}}, {} = none yet
var eaten: Dictionary = {}        # ship_id -> true, every peer: strange matter is in it
var _strange: Dictionary = {}      # ship_id -> {module: last hp}
var _strange_t: Dictionary = {}
var _string_cd: Dictionary = {}
var _shell_cd: Dictionary = {}
var _events: Dictionary = {}       # "sys:kind" -> {next, warned}
var traps: Traps                        # antimatter traps: towed, emptied, shot
var bodies_world: Array = []       # [pos, r, "body", kind, sys, extra] for arena.rocks_near
var _body_by_sys: Dictionary = {}
var _movers: Array = []            # arena.rocks indices that move
var _alerts: Dictionary = {}       # client: sys -> {text, until, kind}


func _init(g: Node = null) -> void:
	galaxy = g
	name = "Phenomena"


func setup() -> void:
	arena = galaxy.arena
	if traps == null:
		traps = Traps.new(self)
		add_child(traps)
	traps.setup()
	for s in galaxy.data.systems:
		WakeStar.setup(s)
	if galaxy.data.systems.any(func(s): return s.has("wake")) and is_inside_tree() and not multiplayer.is_server():
		ask_wake.rpc_id(1)   # joined late: some may be awake
	# Solid bodies (stars, worlds, moons, Dyson plates, antimatter knots): they
	# block flight and shots through arena.rocks_near, like huge rocks.
	for s in galaxy.data.systems:
		var list: Array = []
		var st := Gen.star_of(s)
		if st.kind == "star":   # white holes: the horizon throws you back (_step_holes), no surface
			if st.binary > 0.0:
				for k in 2:
					list.append([s.offset, float(Gen.pair_star(s, k).r), "body", "star", s.id, {"binary": k}])
			elif st.r > 0.0:
				list.append([s.offset, st.r, "body", "star", s.id, {}])
		for i in s.planets.size():
			var p: Array = s.planets[i]
			if ST.PLANETS[p[3]].solid:
				list.append([s.offset + p[0], p[1], "body", "planet", s.id, {"planet": i}])
		for fi in s.features.size():
			var f: Dictionary = s.features[fi]
			if f.kind == "dyson_plates":
				for pl in f.plates:
					list.append([s.offset + pl.pos, float(pl.size) * 0.42, "body", "plate", s.id, {}])
			elif f.kind == "antimatter":
				list.append([s.offset + f.pos, f.radius, "body", "antimatter", s.id, {"feature": fi}])
			elif f.kind == "comet":
				list.append([s.offset + f.pos, f.radius, "body", "comet", s.id, {"feature": fi}])
			elif f.kind == GiantAsteroid.KIND:
				for b in GiantAsteroid.solids(GiantAsteroid.at(f)):
					list.append([s.offset + b[0], b[1], "body", "giant", s.id, {"feature": fi}])
			elif f.kind == "rogue_planet":
				list.append([s.offset + f.pos, f.radius, "body", "rogue", s.id, {"feature": fi}])
			elif f.kind == "companion":
				list.append([s.offset + f.pos, f.radius, "body", "star", s.id, {"feature": fi, "companion": true}])
		for wi in s.get("wake", []).size():
			list.append([s.offset + s.wake[wi].at, WakeStar.R, "body", "sleeper", s.id, {"wake": wi}])
		if s.has("tangle"):
			# Thorn vines: chains of spheres along each capsule, per hollow
			# (bodies_near only looks at the hollow a point is in).
			var per: Array = []
			for h in s.tangle.hollows:
				var vb: Array = []
				for vn in h.vines:
					var a: Vector3 = vn[0]
					var b: Vector3 = vn[1]
					var vr: float = vn[2]
					var n := maxi(2, ceili(a.distance_to(b) / (vr * 1.3)))
					for k in n + 1:
						vb.append([s.offset + h.pos + a.lerp(b, float(k) / n), vr, "body", "vine", s.id, {}])
				per.append(vb)
			_vines_by_sys[s.id] = per
		_body_by_sys[s.id] = list
		bodies_world.append_array(list)
	for i in arena.rock_info.size():
		if arena.rock_info[i].get("motion", false):
			_movers.append(i)


func clock() -> float:
	return arena.match_rules.clock if arena.match_rules else arena._time


## Bodies near a world point (for arena.rocks_near: shots, collisions, bots).
func bodies_near(pos: Vector3, in_sys := -1) -> Array:
	var out: Array = []
	var sys: int = galaxy.system_of(pos) if in_sys < 0 else in_sys
	if _vines_by_sys.has(sys):
		var sd: Dictionary = galaxy.system(sys)
		var h: int = galaxy.hollow_at(sys, pos - sd.offset)
		if h >= 0:
			for b in _vines_by_sys[sys][h]:
				if pos.distance_to(b[0]) < b[1] + 700.0:
					out.append(b)
	for b in _body_by_sys.get(sys, []):
		if b[3] == "antimatter" and not traps.there(Traps.key(sys, b[5].feature)):
			continue
		if pos.distance_to(b[0]) < b[1] + 700.0:
			out.append(b)
	if galaxy.belts:
		out.append_array(galaxy.belts.rocks_near(pos, sys))
	return out


## A trap was towed: its body goes along.
func move_body(k: String, pos: Vector3) -> void:
	var p := k.split(":")
	for b in _body_by_sys.get(int(p[0]), []):
		if b[3] == "antimatter" and int(b[5].feature) == int(p[1]):
			b[0] = galaxy.system(int(p[0])).offset + pos


## Moving rocks: arena indices whose position changes every frame.
func movers() -> Array:
	return _movers


var _movers_in := {}   # system -> its movers, in the order of _movers
var _movers_key := Vector2i(-1, -1)

## Those of one system (and those that name none), sorted out once a step.
func movers_in(sys: int) -> Array:
	var info: Array = arena.rock_info
	var key := Vector2i(_movers.size(), info.size())   # no rock ever changes its system
	if key != _movers_key:
		_movers_key = key
		_movers_in.clear()
	if not _movers_in.has(sys):
		_movers_in[sys] = _movers.filter(func(i: int) -> bool: return i >= info.size() or int(info[i].get("system", sys)) == sys)
	return _movers_in[sys]


# --- Moving things (host and clients, from the clock) -----------------------------

func _process(_delta: float) -> void:
	if galaxy == null or not galaxy.built or arena == null:
		return
	WindArm.clock = clock()
	_move(clock())


func _physics_process(_delta: float) -> void:
	if galaxy == null or not galaxy.built or arena == null:
		return
	WindArm.clock = clock()
	_move(clock())


func _move(t: float) -> void:
	for s in galaxy.data.systems:
		for i in s.planets.size():
			var p: Array = s.planets[i]
			if p.size() >= 5:
				p[0] = Gen.planet_pos(p, t)
	for i in _movers:
		var info: Dictionary = arena.rock_info[i]
		var s: Dictionary = galaxy.system(info.system)
		var rk: Array = s.rocks[info.gen_index]
		var p: Vector3 = s.offset + Gen.rock_pos(rk, t)
		arena.rocks[i][0] = p
		if i < arena.rock_nodes.size() and arena.rock_nodes[i] != null and is_instance_valid(arena.rock_nodes[i]):
			arena.rock_nodes[i].position = p
	for s in galaxy.data.systems:
		var st := Gen.star_of(s)
		var bl: Array = _body_by_sys.get(s.id, [])
		for b in bl:
			if b[3] == "star" and b[5].has("companion"):
				var cf: Dictionary = s.features[b[5].feature]
				b[0] = s.offset + Gen.feature_pos(cf, t)
				if cf.get("doomed", false) and t >= float(cf.t_end):
					b[1] = 0.0
			elif b[3] == "star" and b[5].has("binary"):
				b[0] = s.offset + Gen.binary_pos(s, t)[b[5].binary]
			elif b[3] == "comet" or b[3] == "rogue":
				b[0] = s.offset + Gen.feature_pos(s.features[b[5].feature], t)
			elif b[3] == "planet":
				var p: Array = s.planets[b[5].planet]
				b[0] = s.offset + p[0]
				if p.size() >= 5 and Gen.planet_consumed(p, t):
					b[1] = 0.0


# --- Queries ------------------------------------------------------------------------

## Stars of a system at time t: [[world pos, star dict]].
func stars(s: Dictionary) -> Array:
	var st := Gen.star_of(s)
	var out: Array = []
	var now := clock()
	if "pulsating" in ST.T[s.type].effects:
		var k := 1.0 + PULSE_SWING * sin(TAU * now / PULSE_PERIOD)
		st = st.duplicate()
		st.kill *= k
		st.heat *= k
	if st.kind == "hole" and s.has("devour_at"):
		var g := hole_growth(s)
		if g != 1.0:
			st = st.duplicate()
			for k in ["r", "kill", "heat"]:
				st[k] = float(st[k]) * g
	if st.kind != "none":
		if st.binary > 0.0 and merged(s):
			var big := st.duplicate()
			for k in ["r", "kill", "heat"]:
				big[k] = float(st[k]) * hole_growth(s)
			out = [[s.offset + Gen.binary_pos(s, now)[0], big]]
		elif st.binary > 0.0:
			var bp: Array = Gen.binary_pos(s, now)
			out = [[s.offset + bp[0], st], [s.offset + bp[1], Gen.pair_star(s, 1)]]
		else:
			out = [[s.offset, st]]
	# Companion stars (being eaten by a compact star).
	for f in s.features:
		if f.kind == "companion" and not (f.get("doomed", false) and now >= float(f.t_end)):
			var c := {"r": f.radius, "kill": f.kill, "heat": f.heat, "dps": f.dps, "kind": "star", "binary": 0.0,
				"harvest": {"volatiles_ore": 0.8}, "g": 6.0}
			out.append([s.offset + Gen.feature_pos(f, now), c])
	return out


## A devouring black hole that has eaten everything (G): from then on the
## system is a lone black hole.
func devoured(s: Dictionary) -> bool:
	return s.has("devour_at") and clock() >= float(s.devour_at)


## How much bigger this system's star or hole is than its type's base size
## (Space.body): pulls and time dilation reach that much further.
static func dilation_reach(s: Dictionary) -> float:
	return float(Gen.star_of(s).kill) + DILATION_RANGE


static func body_k(s: Dictionary) -> float:
	var r0 := float(ST.T[s.type].body.get("r", 0.0))
	return float(Gen.star_of(s).r) / r0 if r0 > 0.0 else 1.0


## Devourer (G 19:03): the hole grows with every meal (x2 once everything
## is eaten), then keeps growing until its horizon swallows the jump points.
## Size factor on the type's base radii.
func hole_growth(s: Dictionary) -> float:
	if s.has("merge_at"):
		return lerpf(1.0, GalaxyGen.MERGED_K, clampf((clock() - float(s.merge_at)) / 3.0, 0.0, 1.0))
	if not s.has("devour_at"):
		return 1.0
	var now := clock()
	var base: float = float(Gen.star_of(s).kill)
	var eaten := 1.0 + (1.0 - meal_left(s))   # 2 once the last meal has gone down
	if now < float(s.devour_at):
		return eaten
	var reach := jump_reach(s) * 1.05 / maxf(base, 1.0)
	return lerpf(eaten, maxf(reach, 2.0), clampf((now - float(s.devour_at)) / DEVOUR_SWALLOW, 0.0, 1.0))


## Distance from the centre to the nearest jump point of a system.
func jump_reach(s: Dictionary) -> float:
	var best := INF
	for to in s.jumps:
		best = minf(best, (s.jumps[to] as Vector3).length())
	return best if best < INF else Gen.radius_of(s) * 0.9


## The devourer's horizon has passed its jump points: no way in or out.
func jumps_eaten(s: Dictionary) -> bool:
	return s.has("devour_at") and clock() > float(s.devour_at) and float(Gen.star_of(s).kill) * hole_growth(s) >= jump_reach(s)


## Merging black holes: true once the two became one.
func merged(s: Dictionary) -> bool:
	return s.has("merge_at") and clock() >= float(s.merge_at)


## Devourer: share of its meal still left (1 at the start, 0 = lone hole).
func meal_left(s: Dictionary) -> float:
	if not s.has("devour_at"):
		return 1.0
	var now := clock()
	var total := 0.0
	var left := 0.0
	for f in s.features:
		if f.kind == "companion":
			var m := pow(float(f.radius), 3.0)
			total += m
			left += m * _meal_part(now, float(f.t_end))
	for p in s.planets:
		if p.size() >= 5:
			var m := pow(float(p[1]), 3.0)
			total += m
			left += m * _meal_part(now, float(p[4].t_end))
	return left / maxf(total, 1.0) if total > 0.0 else 0.0


## Share of one world still uneaten: half goes down as it spirals in, the
## other half when it is torn apart, eased over MEAL_SWALLOW s so the hole
## (its look, lens and horizon) never jumps in size in one frame.
const MEAL_SWALLOW := 8.0
static func _meal_part(now: float, t_end: float) -> float:
	if now < t_end:
		return 1.0 - 0.5 * clampf(now / maxf(t_end, 1.0), 0.0, 1.0)
	return 0.5 * (1.0 - clampf((now - t_end) / MEAL_SWALLOW, 0.0, 1.0))


## Strange seed (rare tech, G): converts a whole system into strange matter
## in about 7 minutes (bigger systems take longer). 0..1, or -1 if none.
func seed_progress(s: Dictionary) -> float:
	var sd: Dictionary = seeds.get(s.id, {})
	if sd.is_empty():
		return -1.0
	return clampf((clock() - float(sd.at)) / float(sd.dur), 0.0, 1.0)


## Has a seed turned this star, so that its wind eats ships all over the system?
func star_turned(s: Dictionary) -> bool:
	return seed_progress(s) >= STAR_TURNS


## Host: a strange seed went off in a system (the item's weapon calls this).
func seed_system(sys: int, team := -1) -> void:
	if not multiplayer.is_server() or seeds.has(sys):
		return
	var s: Dictionary = galaxy.system(sys)
	var dur := SEED_MINUTES * 60.0 * clampf(Gen.radius_of(s) / 20000.0, 0.7, 1.5)
	_sync_seed.rpc(sys, clock(), dur, team)
	arena.log_event("strange_seed", {"system": s.name, "team": team, "minutes": dur / 60.0})


@rpc("authority", "call_local", "reliable")
func _sync_seed(sys: int, at: float, dur: float, team: int) -> void:
	seeds[sys] = {"at": at, "dur": dur, "team": team}
	if team >= 0:
		seed_seen["%d:%d" % [team, sys]] = true


@rpc("authority", "call_local", "reliable")
func _sync_seed_seen(key: String) -> void:
	seed_seen[key] = true


## Host: who has noticed a converting system: a team once one of its ships is
## there, and everyone once its star has turned (STAR_TURNS), also who knew before:
## from then on its wind eats ships.
func _step_seeds() -> void:
	for sys in seeds:
		var s: Dictionary = galaxy.system(sys)
		var p := seed_progress(s)
		var teams: Array = []
		if p >= STAR_TURNS:
			teams = range(int(galaxy.data.teams)) if not _star_told.has(sys) else []
			if not _star_told.has(sys) and strange_field.is_empty() and StrangeField.on():
				var f := StrangeField.pick(self, sys)
				if not f.is_empty():
					_sync_field.rpc(f)
			_star_told[sys] = true
		else:
			for ship in _ships_in(s):
				if ship.team >= 0 and not ship.team in teams:
					teams.append(ship.team)
		for t in teams:
			var key := "%d:%d" % [t, sys]
			if not seed_seen.has(key):
				_sync_seed_seen.rpc(key)
			elif p < STAR_TURNS:
				continue
			var text := ("The star of %s has turned to strange matter: its wind eats every ship without a shield" % s.name) if p >= STAR_TURNS else "Our ships see %s turning into strange matter (%d %%)" % [s.name, int(p * 100.0)]
			for peer in arena.crew:
				if arena.crew[peer].team == t and (p >= STAR_TURNS or away_from(peer, sys)):   # who is there reads the count
					arena._tile_notice_to(peer, "STRANGE MATTER", text + ("; " + StrangeField.NEWS if int(strange_field.get("sys", -1)) == sys and away_from(peer, sys) else ""))


## The ore field that turned with a star, everybody knows it (StrangeField).
@rpc("authority", "call_local", "reliable")
func _sync_field(f: Dictionary) -> void:
	var fresh := strange_field.is_empty()
	strange_field = f
	StrangeField.turn(self, f)
	if fresh and arena.controller != null and not away_from(multiplayer.get_unique_id(), int(f.sys)):
		arena.controller._show_notice(StrangeField.HEAD + "\n" + StrangeField.WHAT)


## Host: this player is not in that system (a base there counts as being there).
func away_from(peer: int, sys: int) -> bool:
	var s := StrangeWarn.mine(arena, arena.crew.get(peer, {}))
	return s == null or galaxy.ship_system(s) != sys


## Host: a player who joins later learns of the seeds that went off before.
func tell_seeds(peer: int) -> void:
	for sys in seeds:
		_sync_seed.rpc_id(peer, sys, seeds[sys].at, seeds[sys].dur, seeds[sys].team)
	for id in eaten:
		_sync_eaten.rpc_id(peer, id, true)
	for id in bare:
		_sync_bare.rpc_id(peer, id, bare[id])
	for id in unheld:
		_sync_bare.rpc_id(peer, id, unheld[id], true)
	for key in seed_seen:
		_sync_seed_seen.rpc_id(peer, key)
	if not strange_field.is_empty():
		_sync_field.rpc_id(peer, strange_field)
		arena.economy.asteroids.send_state(peer)   # what was cut before: the field has just been made anew there


## The type's effects now (a devoured system gains the deep pull; a seeded
## one gains the strangelet wind once its star has turned, bursts at the end).
func effects(s: Dictionary) -> Array:
	var e: Array = ST.T[s.type].effects
	if devoured(s):
		e = e + ["deep_pull", "lone"]
	elif s.type == "lone_bh":
		e = e + ["lone"]
	var sp := seed_progress(s)
	if sp >= STAR_TURNS and not "strangelets" in e:
		e = e + ["strangelets"]
	if sp >= 1.0 and not "strange_bursts" in e:
		e = e + ["strange_bursts"]
	return e


## Cepheid beat 0..1 scale (for the looks).
func pulse_scale(s: Dictionary) -> float:
	if "pulsating" in ST.T[s.type].effects:
		return 1.0 + PULSE_SWING * sin(TAU * clock() / PULSE_PERIOD)
	return 1.0


## Microquasar jets: unit directions of the two jets at a share `frac` of
## the system radius out. The matter lags the precession (art: corkscrew,
## PhenomenaArt.JET_LAG), so the deadly core bends the same way.
func jet_dirs(s: Dictionary, frac := 0.0) -> Array:
	return [PhenomenaArt.jet_dir_at(s, clock(), frac, 0), PhenomenaArt.jet_dir_at(s, clock(), frac, 1)]


## Pulse cruise may not climb here (mass shadow: near a star, planet,
## pocket, dust or a nebula's heart), as in No Man's Sky.
func mass_shadow(pos: Vector3, in_sys := -1) -> bool:
	return shadow_why(pos, in_sys) != ""


## What holds pulse cruise back at `pos` ("" = open space): "folded space",
## "star", "world", "asteroid pocket" or a feature kind.
func shadow_why(pos: Vector3, in_sys := -1) -> String:
	var s: Dictionary = galaxy.system(galaxy.system_of(pos) if in_sys < 0 else in_sys)
	if s.has("tangle"):
		return "folded space"   # no pulse cruise (hollows are a few km)
	var local: Vector3 = pos - s.offset
	if MagField.at(s, local):
		return "magnetic field"
	# Space scale: the shadow reaches as far past the (bigger) body as it
	# did before, so open space between bodies still pulses.
	# Space-big: per star (a binary's pair no longer shadows the whole gap
	# between and around them, which made gate-to-gate runs crawl).
	for sp in stars(s):
		var st0: Dictionary = sp[1]
		var reach: float = maxf(float(st0.heat), float(st0.kill))
		if st0.kind == "gas":
			reach = float(st0.r) * 1.25
		if pos.distance_to(sp[0]) < reach + reach * 0.25 / maxf(body_k(s), 1.0) + 600.0:
			return "star"
	var plk := maxf(Space.planet(str(s.type)), 1.0)
	for p in s.planets:
		if local.distance_to(p[0]) < float(p[1]) * (1.0 + 0.5 / plk) + 400.0:
			return "world"
	for pk in s.pockets:
		if local.distance_to(pk.pos) < 260.0 + int(pk.count) * 12.0:
			return "asteroid pocket"
	for f in s.features:
		if f.kind in ["dust", "soot", "dyson_plates", "antimatter", "derelict", "strangelet", "ion_storm"]:
			var fp := Gen.feature_pos(f, clock())
			var rr: float = f.radius
			if f.kind == "dyson_plates":
				if absf(local.length() - rr) < 900.0:
					return str(f.kind)
				continue
			if local.distance_to(fp) < rr + 400.0:
				# A cloud holds the pulse only where it is drawn: its bounding
				# sphere reaches up to 5 km past the way round (CLEAR WAY), and
				# ships crawled there for 40 s in open space.
				if (CloudShape.is_cloud(f) or f.has("arm")) and not CloudShape.inside(f, local - fp):
					continue
				return str(f.kind)
	return ""


## Riding a cosmic string (vision 23 Dec): cruise along one, near it, and it
## carries you: STRING_RIDE times as fast, kept beside it, and no cloud holds
## you back (its wake has swept them thin). Turn away or let go of cruise and
## it lets go. {} = not riding, else {dir, line (nearest point, local), left (m to its end)}.
const STRING_RIDE := 1.5
const STRING_REACH := 1500.0     # m from the string: it takes hold
const STRING_SIDE := 250.0       # m beside it: where it holds you
const STRING_ALONG := 0.9        # how well you must fly along it (cosine)
static func ride_at(s: Dictionary, local: Vector3, vel: Vector3) -> Dictionary:
	var n := string_near(s, local)
	if n.is_empty() or vel.length() < 5.0:
		return {}
	var k: float = vel.normalized().dot(n.along)
	if absf(k) < STRING_ALONG:
		return {}
	var dir: Vector3 = n.along * signf(k)
	var left: float = (n.b if k > 0.0 else n.a).distance_to(n.line)
	return {"dir": dir, "line": n.line, "left": left} if left > 50.0 else {}


## The string within reach of a local point: {a, b, along, line} or {}.
static func string_near(s: Dictionary, local: Vector3, reach := STRING_REACH) -> Dictionary:
	for f in s.get("features", []):
		if f.kind == "cosmic_string":
			var c := Geometry3D.get_closest_point_to_segment(local, f.a, f.b)
			if c.distance_to(local) < reach:
				return {"a": f.a, "b": f.b, "along": (f.b - f.a).normalized(), "line": c}
	return {}


## Slinging round a wandering black hole (vision 23 Dec): cruise past it inside
## its band, SLING_IN to SLING_OUT horizons from the middle, and once you leave
## it you go SLING_MIN to SLING_MAX times as fast for SLING_SECS s: the closer
## you passed, the faster, and like a thrown stone no cloud slows you. The horizon itself is the pale ring: past it a ship
## is lost, and a ship that does not cruise is pulled at all the way there.
const SLING_IN := 2.0            # cruise keeps ships outside this by itself (Galaxy.hazard_volumes)
const SLING_OUT := 4.0
const SLING_MIN := 1.6
const SLING_MAX := 3.0
const SLING_SECS := 30.0
const SLING_SWEEP := 0.5         # rad round it that count as a pass
const SLING_SPEED := 300.0       # m/s on leaving: a cruise, not a drift
static func hole_near(s: Dictionary, local: Vector3, t: float) -> Dictionary:
	for f in s.get("features", []):
		if f.kind == "wandering_bh":
			var rel: Vector3 = local - Gen.feature_pos(f, t)
			if rel.length() < float(f.kill) * SLING_OUT:
				return {"f": f, "rel": rel, "k": rel.length() / float(f.kill)}
	return {}


## What a pass at k horizons gives.
static func sling_gain(k: float) -> float:
	return lerpf(SLING_MAX, SLING_MIN, clampf((k - SLING_IN) / (SLING_OUT - SLING_IN), 0.0, 1.0))


## [factor, seconds left] of the sling a ship has now, or [1, 0].
func sling(ship: Node) -> Array:
	var m: Array = ship.get_meta("sling", [1.0, -1.0])
	var left: float = float(m[1]) - clock()
	return [float(m[0]), left] if left > 0.0 else [1.0, 0.0]


## Host, every frame: follows a pass round the hole.
func _step_sling(ship: Node, s: Dictionary, local: Vector3) -> void:
	if s.has("chain"):
		_step_chain(ship, s, local)
	var n := hole_near(s, local, clock())
	var run: Dictionary = ship.get_meta("sling_run", {})
	if not n.is_empty():
		if run.is_empty():
			run = {"k": n.k, "from": n.rel}
		run.k = minf(run.k, n.k)
		run["at"] = n.rel
		ship.set_meta("sling_run", run)
	elif not run.is_empty():
		ship.remove_meta("sling_run")
		if (run.from as Vector3).angle_to(run.at) > SLING_SWEEP and ship.velocity.length() > SLING_SPEED:
			_set_sling(ship, sling_gain(run.k), clock() + SLING_SECS)
			arena.log_event("sling", {"ship": ship.display_name(), "gain": snappedf(sling_gain(run.k), 0.01)})


## A red dwarf's chain of worlds (Gen._make_chain): whoever cruises through a
## world's tail is slung on at once, with the drive wound up, and through the
## next world's tail within CHAIN_SECS s faster still. A world counts once in a run.
const CHAIN_GAIN := [1.2, 1.3, 1.4, 1.5, 1.6, 1.7, 1.7]
const CHAIN_SECS := 15.0
const CHAIN_THROW := 45.0        # after the fifth tail and on: long enough to go on through the gate
const CHAIN_KICK := [12000.0, 15000.0, 18000.0, 20000.0, 20000.0, 20000.0, 20000.0]   # m/s a sling leaves with at least, and holds to the next tail
const CHAIN_PITCH := 1.04         # the sling rings this much higher with each world of a run (vision, 29 Dec)
const CHAIN_LEAD := 1.6          # rad/s it bends a cruise towards the next tail before the ship's nose: every turn cost the speed just won
const CHAIN_LOOK := 0.86         # you look at a tail: cosine of its place to your nose (30 degrees). It never chains by itself (vision, 28 Dec)
const CHAIN_LOOK_GATE := 0.5     # at a gate after the last tail (60 degrees): you still look at that tail when it throws you
const CHAIN_GATE := [3000.0, 18000.0]   # m from a gate: no faster than without it .. all of it
const CHAIN_STOP := 5000.0       # m/s it has left at a gate: at 20 km/s everybody shot past it
const TAIL_SIGHT := 1500.0       # in the tail or close to its world others see a ship this near
static func tail_near(s: Dictionary, local: Vector3, t: float) -> Dictionary:
	if not s.has("chain"):
		return {}
	for f in s.features:
		if f.kind != "world_tail":
			continue
		var fp := Gen.feature_pos(f, t)
		var rel: Vector3 = local - fp
		if rel.length() < float(f.radius) * ROGUE_NEAR:
			return {"f": f, "world": true}
		var back: Vector3 = Gen.comet_back(f, fp)
		var along := rel.dot(back)
		if along > 0.0 and along < float(f.tail) and (rel - back * along).length() < Gen.comet_tail_r(f, along / float(f.tail)):
			return {"f": f, "world": false}
	return {}


## How many worlds of the chain have slung this ship on in one run, while it lasts.
func chain_run(ship: Node) -> int:
	return int((ship.get_meta("chain_run", {}) as Dictionary).get("n", 0)) if float(sling(ship)[1]) > 0.0 else 0


## How much faster the sling makes a cruise right here: what a chain of worlds
## gave eases off near a gate, or nobody could stop at one at 30 km/s.
func sling_now(ship: Node) -> float:
	var gain: float = sling(ship)[0]
	if gain <= 1.0 or chain_run(ship) == 0:
		return gain
	var s: Dictionary = galaxy.system(galaxy.ship_system(ship))
	var local: Vector3 = ship.global_position - s.offset
	return lerpf(1.0, gain, chain_ease(s, local))


## 0 at a gate .. 1 well away from all of them.
static func chain_ease(s: Dictionary, local: Vector3) -> float:
	var near := INF
	for to in s.jumps:
		near = minf(near, local.distance_to(s.jumps[to]))
	return clampf((near - CHAIN_GATE[0]) / (CHAIN_GATE[1] - CHAIN_GATE[0]), 0.0, 1.0)


## Which way a world slings a ship on: to the neighbour's tail that lies before
## its nose, from the last world to the gate, else just where the nose points.
## Whoever misses one tail may go on to the one after it. (been = worlds of this run)
static func chain_next(s: Dictionary, been: Array, local: Vector3, nose: Vector3, t: float) -> Vector3:
	var link := int(been[-1])
	for step in [1, 2]:
		var aims: Array = []
		for f in s.features:
			if f.kind == "world_tail" and absi(int(f.link) - link) == step and not int(f.link) in been:
				aims.append(tail_mark(f, t))
		var best := nose
		var most := CHAIN_LOOK
		if link - step < 0 or link + step >= s.chain.size():
			aims.append_array(s.jumps.values())
			most = CHAIN_LOOK_GATE
		for a: Vector3 in aims:
			var to := (a - local).normalized()
			if to.dot(nose) > most:
				most = to.dot(nose)
				best = to
		if best != nose:
			return best
	return nose


## A way that just misses the world that slings you: thrown close past it, the
## cruise braked for it from 20 km/s to a crawl (28 Dec).
const CHAIN_ROOM := 120.0        # m
static func clear_of_world(s: Dictionary, link: int, local: Vector3, dir: Vector3, size: float, t: float) -> Vector3:
	for f in s.features:
		if f.kind != "world_tail" or int(f.link) != link:
			continue
		var rel: Vector3 = Gen.feature_pos(f, t) - local
		var d := rel.length()
		var room := float(f.radius) + size + CHAIN_ROOM
		var off := dir.angle_to(rel)
		var least := asin(room / d) if d > room else PI * 0.5
		if off >= least or d < 1.0:
			return dir
		var axis := rel.cross(dir)
		if axis.length() < 0.001 * d:
			axis = rel.cross(Vector3.UP)
		return rel.normalized().rotated(axis.normalized(), least)
	return dir


## The middle of the part of a tail to steer for.
static func tail_mark(f: Dictionary, t: float) -> Vector3:
	var fp := Gen.feature_pos(f, t)
	return fp + Gen.comet_back(f, fp) * float(f.tail) * Gen.CHAIN_MARK


## Between two tails: the speed the last one gave holds, and bends towards the next
## tail (after the last world the gate) that lies before the nose of a ship that
## goes on cruising. Look elsewhere or let go of SHIFT and it lets go of you.
func _lead_chain(ship: Node, s: Dictionary, local: Vector3) -> void:
	var n := chain_run(ship)
	var v: Vector3 = ship.velocity
	if n == 0 or not ship.get("cruise") or v.length() < SLING_SPEED:
		return
	var kick := float(CHAIN_KICK[mini(n, CHAIN_KICK.size()) - 1])
	var ease := chain_ease(s, local)
	var most := maxf(v.length(), kick) if ease >= 1.0 else minf(v.length(), lerpf(CHAIN_STOP, kick, ease))
	ship.velocity = v.limit_length(most)   # near a gate it slows whoever it threw, wherever they look
	var nose: Vector3 = -ship.global_basis.z
	var to := chain_next(s, ship.get_meta("chain_run").been, local, nose, clock())
	if v.normalized().dot(to) < -0.9:
		return
	var link := int(ship.get_meta("chain_run").been[-1])
	if to == nose:
		ship.velocity = clear_of_world(s, link, local, ship.velocity.normalized(), float(ship.radius), clock()) * ship.velocity.length()
		return
	var dir := v.normalized().slerp(to, minf(1.0, CHAIN_LEAD * get_physics_process_delta_time() / maxf(v.angle_to(to), 0.001)))
	dir = clear_of_world(s, link, local, dir, float(ship.radius), clock())
	ship.velocity = dir * most


func _step_chain(ship: Node, s: Dictionary, local: Vector3) -> void:
	_lead_chain(ship, s, local)
	var n := tail_near(s, local, clock())
	if n.is_empty() or not ship.get("cruise") or ship.velocity.length() < SLING_SPEED:
		return
	var run: Dictionary = ship.get_meta("chain_run", {})
	if run.is_empty() or float(run.until) < clock():
		run = {"n": 0, "been": []}
	if int(n.f.link) in run.been:
		return
	_chain_rpc.rpc(int(ship.ship_id), (run.been as Array) + [int(n.f.link)], clock() + (CHAIN_THROW if int(run.n) >= 4 else CHAIN_SECS))
	# It takes the ship along at once, towards the next tail before its nose.
	var way := chain_next(s, (run.been as Array) + [int(n.f.link)], local, -ship.global_basis.z, clock())
	ship.velocity = clear_of_world(s, int(n.f.link), local, way, float(ship.radius), clock()) * maxf(ship.velocity.length(), CHAIN_KICK[int(run.n)] * chain_ease(s, local))
	arena.log_event("sling", {"ship": ship.display_name(), "gain": CHAIN_GAIN[int(run.n)], "chain": int(run.n) + 1})


@rpc("authority", "call_local", "reliable")
func _chain_rpc(id: int, been: Array, until: float) -> void:
	var ship = arena.ships.get(id)
	if ship == null:
		return
	ship.set_meta("chain_run", {"n": been.size(), "been": been, "until": until})
	_sling_rpc(id, CHAIN_GAIN[mini(been.size(), CHAIN_GAIN.size()) - 1], until)


## The one Dyson plate that still works: {"on": close enough, "d": m to its
## edge, "f": its feature}, or {}. Within PLATE_REACH m it fills batteries, an
## empty ship in PLATE_FILL s.
const PLATES_PACE := 2.0      # cruise within the swarm, times plain cruise: it stands where cruise rounds the star, and held a ship 45 s (24 Dec)
const PLATE_REACH := 1500.0
const PLATE_FILL := 15.0   # quicker than a charged belt: it has to be found (economy 24 Dec)
static func plate_near(s: Dictionary, local: Vector3) -> Dictionary:
	for f in s.get("features", []):
		if f.kind != "dyson_plates":
			continue
		for pl in f.plates:
			if pl.get("live", false):
				var d: float = local.distance_to(pl.pos) - float(pl.size) * 0.5
				if d < PLATE_REACH * 4.0:
					return {"on": d < PLATE_REACH, "d": d, "f": f}
	return {}


## Inside a comet's tail others see a ship only this close (vision 23 Dec).
const COMET_SIGHT := 400.0
static func in_comet_tail(s: Dictionary, local: Vector3, t: float) -> bool:
	for f in s.get("features", []):
		if f.kind != "comet":
			continue
		var fp := Gen.feature_pos(f, t)
		var back: Vector3 = Gen.comet_back(f, fp)
		var along := (local - fp).dot(back)
		if along > 0.0 and along < float(f.tail) and (local - fp - back * along).length() < Gen.comet_tail_r(f, along / float(f.tail)):
			return true
	return false


## Hiding by a rogue planet (vision 23 Dec): within ROGUE_NEAR of its radii it
## carries a ship along, and others see that ship only within ROGUE_SIGHT m.
const ROGUE_NEAR := 1.8
const ROGUE_SIGHT := 1500.0
static func rogue_near(s: Dictionary, local: Vector3, t: float) -> Dictionary:
	for f in s.get("features", []):
		if f.kind == "rogue_planet":
			var at := Gen.feature_pos(f, t)
			# Past the rim it lets go: nobody is carried out of the system.
			if local.distance_to(at) < float(f.radius) * ROGUE_NEAR and Vector2(at.x, at.z).length() < Gen.radius_of(s) * 1.1:
				return f
	return {}


## [gate id, s until the planet passes it] for the next gate on its way, or [].
static func rogue_next(s: Dictionary, f: Dictionary, t: float) -> Array:
	var at := Gen.feature_pos(f, t)
	var best: Array = []
	for g in f.get("gates", []):
		var ahead: float = ((s.jumps[g] as Vector3) - at).dot(f.motion.dir)
		if ahead > 0.0 and (best.is_empty() or ahead / float(f.motion.speed) < float(best[1])):
			best = [g, ahead / float(f.motion.speed)]
	return best


## On a cosmic string, slung or on thrown rock: clouds, belts and dust do not
## hold the ship.
func carried(ship: Node) -> bool:
	return float(sling(ship)[1]) > 0.0 or not riding(ship).is_empty() or on_rock(ship)


func on_rock(ship: Node) -> bool:
	var s: Dictionary = galaxy.system(galaxy.ship_system(ship))
	return RockRing.here(s) and RockRing.on(s, ship.global_position - s.offset, clock()) >= 0.0


## A white hole's ring of rock has reached this ship (host): it is swept
## along, and hit once unless it already flies outward.
func _step_rock(ship: Node, s: Dictionary, local: Vector3, delta: float) -> void:
	if _anchored(ship):
		return
	var t0 := RockRing.on(s, local, clock())
	if t0 < 0.0:
		return
	var out := (local * Vector3(1, 0, 1)).normalized()
	var v := RockRing.speed(s)
	var own: float = (ship.velocity as Vector3).dot(out)
	if float(ship.get_meta("rock_hit", -1.0)) != t0:
		ship.set_meta("rock_hit", t0)
		if own < v * RockRing.RIDE:
			ship.set_meta("last_harm", "was hit by rock from a white hole")
			arena.board_heard.rpc("rock_crash", ship.ship_id, ship.to_local(s.offset).normalized() * ship.radius * 0.7, 0, 0.0, 6.0)   # over -19 dB: a danger (vision)
			_hit_facing(ship, s.offset, RockRing.HIT_PARTS, RockRing.HIT * clampf(1.0 - own / v, 1.0, RockRing.HIT_AGAINST), BLAST_FLOOR)
			if not ship.alive:
				return
	if own < 0.0:   # nothing flies in through it
		ship.velocity -= out * own * (1.0 - exp(-4.0 * delta))
	if own < v:
		ship.global_position += out * (v - maxf(own, 0.0)) * delta


@rpc("authority", "call_local", "reliable")
func _throw(sys: int, at: float) -> void:
	var s: Dictionary = galaxy.system(sys)
	s["thrown"] = (s.get("thrown", []) as Array).filter(func(t): return at - float(t) < RockRing.CROSS) + [at]


func _set_sling(ship: Node, gain: float, until: float) -> void:
	_sling_rpc.rpc(int(ship.ship_id), gain, until)


@rpc("authority", "call_local", "reliable")
func _sling_rpc(id: int, gain: float, until: float) -> void:
	var ship = arena.ships.get(id)
	if ship == null:
		return
	ship.set_meta("sling", [gain, until])
	if gain > 1.0 and arena._aboard() == id:
		var p := Sfx.through_hull("sling_go", ship.global_position, 0.0, ship)
		if p:
			p.pitch_scale = pow(CHAIN_PITCH, maxi(chain_run(ship) - 1, 0))


func riding(ship: Node) -> Dictionary:
	if not ship.get("cruise"):
		return {}
	var s: Dictionary = galaxy.system(galaxy.ship_system(ship))
	return ride_at(s, ship.global_position - s.offset, ship.velocity)


## Host, while cruising: keeps the ship STRING_SIDE m from the string, on the
## side it is on, and its motion along it.
func ride_string(ship: Node, delta: float) -> void:
	var r := riding(ship)
	if r.is_empty():
		return
	var s: Dictionary = galaxy.system(galaxy.ship_system(ship))
	var off: Vector3 = ship.global_position - s.offset - r.line
	var side: Vector3 = off - r.dir * off.dot(r.dir)
	side = side.normalized() if side.length() > 1.0 else Vector3.DOWN
	var want: Vector3 = (side * (STRING_SIDE + ship.radius) - off) * 0.8
	var v: Vector3 = ship.velocity
	var run: float = v.dot(r.dir)
	var across: Vector3 = v - r.dir * run
	ship.velocity = r.dir * run + across.lerp(want.limit_length(400.0), minf(1.0, delta * 4.0))


## Inside a Wolf-Rayet dust shell, where the stellar wind shoves outward
## (system-local position)? Host physics and the HUD's drift cue (clarity) share it.
## Blue giant radiation zone (variety disc group): -1 outside, else how deep
## you are, 0 at the zone's edge (Gen.giant_zone) to 1 at the star's kill
## radius. One source for the drain, the plate line and the drawn edge.
static func giant_rad_at(s: Dictionary, local: Vector3) -> float:
	if not Gen.GIANT_RAD.has(str(s.type)):
		return -1.0
	var rz := Gen.giant_zone(s)
	var dd0 := Vector2(local.x, local.z).length()
	if dd0 >= rz:
		return -1.0
	var kz: float = float(Gen.star_of(s).kill)
	return clampf(1.0 - (dd0 - kz) / maxf(rz - kz, 1.0), 0.0, 1.0)


## Inside one of the great lobes a microquasar's jets have blown?
static func in_jet_lobe(s: Dictionary, local: Vector3) -> bool:
	return s.get("features", []).any(func(f): return str(f.kind) == "jet_lobe" and CloudShape.inside(f, local - (f.pos as Vector3)))


static func in_shell_wind(s: Dictionary, local: Vector3) -> bool:
	if s.get("lane", {}).get("shape", "") != "shell" or not ("wind" in ST.T.get(str(s.type), {}).get("effects", [])):
		return false
	for f in s.features:
		if f.get("shell", false) and CloudShape.inside(f, local - (f.pos as Vector3)):
			return true
	return false


## Does this dust cloud grind hulls (grit)? A stellar wind's shell does not.
static func grit_cloud(s: Dictionary, f: Dictionary) -> bool:
	return str(f.kind) == "dust" and not f.has("arm") and not (f.get("shell", false) and "wind" in ST.T.get(str(s.type), {}).get("effects", []))


## Inside grit dust at a system-local point? Host cruise and the HUD share it.
static func grit_at(s: Dictionary, local: Vector3, t: float) -> bool:
	for f in s.get("features", []):
		if not f.has("radius") or not grit_cloud(s, f):
			continue
		var rel: Vector3 = local - Gen.feature_pos(f, t)
		if rel.length() > float(f.radius) * 2.5:
			continue
		if CloudShape.inside(f, rel):
			return true
	return false


## Inside a feeding hole's burning ring (variety disc group: the outer
## accretion disc as the region, openings = infall streams)? Returns the
## ring feature or {}. Host burn, cruise crawl and the HUD share it.
static func burn_ring_at(s: Dictionary, local: Vector3) -> Dictionary:
	for f in s.get("features", []):
		if f.get("burn", false):
			var rho := Vector2(local.x, local.z).length()
			if rho > float(f.inner) and rho < float(f.radius) and absf(local.y) < BeltField.half_h(f) and BeltField.arc_k(f, local) > 0.0:
				return f
	return {}


## Burning ring heat (hull damage per second before shields; shields drain
## first and hold while recharge beats it): crossing off the streams costs,
## lingering kills (hostile type stays hostile).
const BURN_RING_DPS := 1.5
const BURN_CRUISE := 1.25   # times plain cruise inside the burning disc: straight costs about 3 clear ways (at 0.35 it took 7, flown 24 Dec)


## Thrust multiplier from the environment (cold, dust, slow time).
## Asked twice a step for a ship in one place: worked out once.
func thrust_mult(ship: Node) -> float:
	var key := [clock(), WindArm.clock, ship.global_position, galaxy.ship_system(ship)]
	var had: Array = ship.get_meta("thrust_memo", [])
	if had.size() == 2 and had[0] == key:
		return had[1]
	var m := _thrust_mult(ship)
	ship.set_meta("thrust_memo", [key, m])
	return m


func _thrust_mult(ship: Node) -> float:
	var s: Dictionary = galaxy.system(galaxy.ship_system(ship))
	var local: Vector3 = ship.global_position - s.offset
	var m := 1.0
	var t: Dictionary = ST.T[s.type]
	if "cold" in t.effects:
		m *= COLD_THRUST
	if "dilation" in t.effects and local.length() < dilation_reach(s):
		m *= DILATION
	for f in s.features:
		if f.kind in ["dust", "soot"] and CloudShape.inside(f, local - Gen.feature_pos(f, clock())):
			m *= DUST_THRUST
			break
	return m


## Time runs slow near a black hole (vision: slow the SHIP, never the
## player's walking, camera or input).
func time_scale(ship: Node) -> float:
	var s: Dictionary = galaxy.system(galaxy.ship_system(ship))
	if "dilation" in ST.T[s.type].effects and (ship.global_position - s.offset).length() < dilation_reach(s):
		return DILATION
	return 1.0


## Sensor range at a ship (type rule, then nebulae it sits in).
func sensor_mult(pos: Vector3, in_sys := -1) -> float:
	var s: Dictionary = galaxy.system(galaxy.system_of(pos) if in_sys < 0 else in_sys)
	if WakeStar.lit(s, pos - s.offset, clock()):
		return 1.0
	return float(ST.T[s.type].get("sensor", 1.0))


func nebula_at(pos: Vector3, in_sys := -1) -> String:
	var s: Dictionary = galaxy.system(galaxy.system_of(pos) if in_sys < 0 else in_sys)
	var local: Vector3 = pos - s.offset
	for f in s.features:
		if f.kind.begins_with("nebula_") and CloudShape.inside(f, local - Gen.feature_pos(f, clock())):
			return f.kind
	return ""


## Can a ship at `from` see one at `to`? (dark/emission nebula cover).
func sight_limit(to: Vector3, in_sys := -1) -> float:
	var sys: int = galaxy.system_of(to) if in_sys < 0 else in_sys
	if galaxy.system(sys).has("tangle"):
		return EMISSION_SIGHT   # the hollows' fog
	if not rogue_near(galaxy.system(sys), to - galaxy.system(sys).offset, clock()).is_empty():
		return minf(ROGUE_SIGHT, DARK_SIGHT if nebula_at(to, sys) == "nebula_dark" else INF)
	match nebula_at(to, sys):
		"nebula_dark":
			return DARK_SIGHT
		"nebula_emission":
			return EMISSION_SIGHT
	if not tail_near(galaxy.system(sys), to - galaxy.system(sys).offset, clock()).is_empty():
		return TAIL_SIGHT
	if in_comet_tail(galaxy.system(sys), to - galaxy.system(sys).offset, clock()):
		return COMET_SIGHT
	if soot_at(to, sys):
		return SOOT_SIGHT
	if wind_at(to, sys):
		return WIND_SIGHT
	return INF


## Inside a Wolf-Rayet shell's wind gas (sight limit, sensor cap)?
func wind_at(pos: Vector3, in_sys := -1) -> bool:
	var s: Dictionary = galaxy.system(galaxy.system_of(pos) if in_sys < 0 else in_sys)
	return in_shell_wind(s, pos - s.offset)


## Inside a carbon star's soot? Soot is as fine as smoke (vision 24 Dec): it
## grinds nothing and stops no cruise, it slows and hides: the slow way across
## is the unseen one.
func soot_at(pos: Vector3, in_sys := -1) -> bool:
	var s: Dictionary = galaxy.system(galaxy.system_of(pos) if in_sys < 0 else in_sys)
	return soot_in(s, pos - s.offset, clock())


static func soot_in(s: Dictionary, local: Vector3, t: float) -> bool:
	for f in s.get("features", []):
		if f.kind == "soot" and CloudShape.inside(f, local - Gen.feature_pos(f, t)):
			return true
	return false


# --- Host step ----------------------------------------------------------------------

func step(delta: float) -> void:
	var now := clock()
	_step_seeds()
	for s in galaxy.data.systems:
		_step_events(s, now)
	for id in arena.ships:
		var ship = arena.ships[id]
		if not ship.alive or ship.design.get("base", false) or ship.stowed:
			continue   # stowed = a spare in its Outpost's hangar (galaxy)
		var sys: int = galaxy.ship_system(ship)
		var s: Dictionary = galaxy.system(sys)
		var local: Vector3 = ship.global_position - s.offset
		_step_forces(ship, s, local, delta)
		if s.has("thrown") and ship.alive:
			_step_rock(ship, s, local, delta)
		_step_sling(ship, s, local)
		if not ship.alive or ship.has_meta("infall"):
			continue   # inside a horizon only the fall itself counts
		var t: float = _t.get(id, randf() * TICK) - delta
		if t <= 0.0:
			t += TICK
			ship.wearing = true   # mending this trains nobody (Skill.earn_mend)
			_tick(ship, s, local, TICK)
			if is_instance_valid(ship):
				ship.wearing = false
		_t[id] = t
	traps.step(delta, now)


## Every frame: pulls, pushes, drag, instant deaths.
func _step_forces(ship: Node, s: Dictionary, local: Vector3, delta: float) -> void:
	var t: Dictionary = ST.T[s.type]
	var fx: Array = effects(s)
	var d := local.length()
	if _step_holes(ship, s, delta):
		return
	for sp in stars(s):
		var st: Dictionary = sp[1]
		var dd: float = ship.global_position.distance_to(sp[0])
		if st.kind in ["hole", "white_hole"]:
			continue   # horizons: _step_holes
		if st.kind != "gas" and dd < st.kill + ship.radius * 0.5:
			if st.kind == "hole":
				_fx.rpc(8, ship.global_position, Vector3(ship.ship_id, st.kill, 0))
			_destroy(ship, {"star": "burned up in the corona", "hole": "fell past the event horizon",
				"white_hole": "was torn apart by the white hole"}.get(st.kind, "was destroyed"), "lost_in_star")
			return
	if "pull" in fx and d > 1.0:
		var sk := body_k(s)
		var pull := BLACKHOLE_PULL * (1000.0 * sk / maxf(d, 400.0 * sk)) ** 2
		if Gen.star_of(s).binary > 0.0 and not merged(s):
			# Two holes: each pulls from where it is now (safe paths move).
			for sp in stars(s):
				var to: Vector3 = sp[0] - ship.global_position
				var dh := maxf(to.length(), 400.0 * sk)
				ship.velocity += to.normalized() * BLACKHOLE_PULL * 0.6 * (1000.0 * sk / dh) ** 2 * delta
		else:
			var hp0: Vector3 = stars(s)[0][0] - s.offset if not stars(s).is_empty() else Vector3.ZERO
			var to_h: Vector3 = hp0 - local
			ship.velocity += to_h.normalized() * BLACKHOLE_PULL * (1000.0 * sk / maxf(to_h.length(), 400.0 * sk)) ** 2 * delta
	if "lone" in fx and d > 1.0:
		# G: whoever ends up here is caught: the pull beats any engine.
		ship.velocity -= local.normalized() * LONE_PULL * delta
	if "deep_pull" in fx and d > 1.0:
		# Nothing left to orbit: the pull reaches every corner of the system.
		var dsk := body_k(s)
		var deep := DEEP_PULL_FLOOR + DEEP_PULL * (1000.0 * dsk / maxf(d, 500.0 * dsk)) ** 1.5
		ship.velocity -= local.normalized() * deep * delta
	if "boson" in fx and not _anchored(ship):
		# A boson star has no surface: fly through it; inside, the pull
		# weakens toward the middle (only the mass inside you pulls).
		_pull(ship, s.offset, BOSON_R, BOSON_G, delta)
	if "push" in t.effects and d > 1.0:
		ship.velocity += local.normalized() * PUSH_ACCEL * clampf(6000.0 * Space.of(str(s.type)) / d, 0.2, 2.0) * delta
	if "wind" in t.effects and d > 1.0:
		ship.velocity += local.normalized() * WIND_ACCEL * clampf((14000.0 - d) / 10000.0, 0.15, 1.0) * delta
		# Wolf-Rayet shell (vision: its own felt effect): inside the wind-blown
		# dust shell the wind is caught in the dust and shoves you outward.
		if in_shell_wind(s, local):
			# A share of the ship's own thrust (vision: never a locked door):
			# every hull still flies in at about half speed; a hull with no
			# thrust (wreck, Core carrier adrift) drifts slowly out to the
			# shell's outer edge and stops there.
			var acc_w: float = float(ship.get("fwd_accel")) * SHELL_WIND_SHARE if ship.get("fwd_accel") != null else 0.0
			ship.velocity += Vector3(local.x, 0.0, local.z).normalized() * maxf(acc_w, SHELL_WIND_DRIFT) * delta
	# Gravity (G: every star, world and moon pulls). Parked spares at a base
	# are anchored and do not drift.
	if not _anchored(ship):
		# Space scale: bodies grew (stars ~10x, worlds 3x) but their surface
		# pull shrinks by the same factor, so the pull at a given distance
		# grows only linearly with size (reach grows, ships still fly).
		var bk := maxf(body_k(s), 1.0)
		for sp in stars(s):
			var stp: Dictionary = sp[1]
			if float(stp.get("g", 0.0)) > 0.0:
				_pull(ship, sp[0], stp.r, float(stp.g) / bk, delta)
		var pk := maxf(Space.planet(str(s.type)), 1.0)
		for p in s.planets:
			if p.size() >= 5 and Gen.planet_consumed(p, clock()):
				continue
			if FieldPosts.held(arena, ship):
				break   # its dock holds a ship that waits there
			_pull(ship, s.offset + p[0], p[1], Gen.PLANET_G.get(p[3], 2.0) / pk, delta)
	if "jets" in fx and d > 1.0:
		var R := Gen.radius_of(s)
		for jd in jet_dirs(s, d / R):
			var along: float = local.dot(jd)
			if along <= 0.0:
				continue
			var off: float = (local - jd * along).length()
			# The beam itself: relativistic plasma, nothing survives it.
			if off < JET_RADIUS + ship.radius:
				_destroy(ship, "was vaporised by a relativistic jet", "jet_hit")
				return
			# Its cocoon (hot shocked plasma around the beam): shields burn
			# off and the flow shoves you outward along it.
			if off < JET_RADIUS * JET_SHEATH:
				var k := 1.0 - (off - JET_RADIUS) / (JET_RADIUS * (JET_SHEATH - 1.0))
				ship.velocity += jd * JET_PUSH * k * delta
				_drain_shields(ship, JET_SHEATH_SHIELD * k * delta)
		# Where each jet rams the gas at the edge: a glowing lobe behind the
		# terminal shock (radio lobes, hotspots): drag and radiation.
		for k in 2:
			var tip: Vector3 = PhenomenaArt.jet_dir_at(s, clock(), 0.92, k) * R * 0.92
			if local.distance_to(tip) < JET_LOBE_R:
				ship.velocity *= 1.0 - JET_LOBE_DRAG * delta
				_drain_shields(ship, JET_LOBE_SHIELD * delta)
	# Gas: the brown dwarf's body and gas giants.
	var st0 := Gen.star_of(s)
	if st0.kind == "gas":
		_gas(ship, d, st0.r, delta)
	for p in s.planets:
		if p[3] in ["gas", "ice_giant"]:
			_gas(ship, local.distance_to(p[0]), p[1], delta)
		elif ST.PLANETS[p[3]].solid:
			var pd: float = local.distance_to(p[0])
			if pd < float(p[1]) * ATMO and pd > float(p[1]):
				ship.velocity *= 1.0 - 0.25 * delta
	# So does soot, or a fast ship is through a bank before it is slow (flown 24 Dec).
	if s.has("soot_pace") and ship.velocity.length() > SOOT_SPEED * float(s.soot_pace) and not carried(ship) and soot_in(s, local, clock()):
		ship.velocity = ship.velocity.lerp(ship.velocity.limit_length(SOOT_SPEED * float(s.soot_pace)), 1.0 - exp(-BeltField.ROCK_DRAG * delta))
	# And a shell whose pace is set by the map: a run-up of 27 km/s carried a
	# ship through both walls of a blue giant in ten seconds (24 Dec).
	var held: float = CLOUD_SPEED * Gen.lobe_pace(s, local) * (WindArm.pace(s) if s.get("turns", false) else 1.0) if s.get("cloud_stop", false) else INF
	if ship.velocity.length() > held and not carried(ship) and Gen.cloud_at(s, local):
		ship.velocity = ship.velocity.lerp(ship.velocity.limit_length(held), 1.0 - exp(-BeltField.ROCK_DRAG * delta))
	# Standing rock stops a run-up too: a fast ship coasted through a thin belt
	# in 5 s, before the crawl could hold it (24 Dec).
	if galaxy.belts and ship.velocity.length() > BeltField.ROCK_SPEED and not carried(ship):
		var rock: Dictionary = galaxy.belts.stand_at(int(s.id), local)
		if not rock.is_empty() and not rock.get("torn", false):
			var most: float = maxf(BeltField.split_speed(rock, local), BeltField.ROCK_SPEED) if rock.has("split") else maxf(BeltField.trio_speed(rock, local), BeltField.ROCK_SPEED) if rock.has("trio") else BeltField.ROCK_SPEED
			ship.velocity = ship.velocity.lerp(ship.velocity.limit_length(most), 1.0 - exp(-BeltField.ROCK_DRAG * delta))
	for f in s.features:
		if f.kind == "primordial_bh" or f.kind == "wandering_bh":
			var to2: Vector3 = Gen.feature_pos(f, clock()) - local
			var d2 := to2.length()
			if d2 < float(f.kill) + ship.radius * 0.5:
				return   # past its horizon: _step_holes runs the fall
			if d2 < f.radius:
				ship.velocity += to2 / d2 * minf(PBH_PULL * (float(f.kill) / d2) ** 2, 60.0) * delta
		if f.has("arm") and held == INF and ship.velocity.length() > WindArm.SPEED:   # (held: this map's own pace, above)
			# A bank stops a run-up: a cruise does not coast through a turn.
			var into := WindArm.at(f.arm, local, clock())
			ship.velocity = ship.velocity.lerp(ship.velocity.limit_length(WindArm.SPEED), 1.0 - exp(-WindArm.DRAG * into * delta))
		if f.kind == "rogue_planet" and not _anchored(ship):
			if rogue_near(s, local, clock()) == f:
				# Close to it a ship is held and carried along (never smashed by it).
				ship.global_position += (f.motion.dir as Vector3) * float(f.motion.speed) * delta
			else:
				_pull(ship, s.offset + Gen.feature_pos(f, clock()), float(f.radius), 2.0, delta)
		if f.kind == "dark_knot":
			var to: Vector3 = f.pos - local
			var dk := to.length()
			if dk < f.radius and dk > 1.0:   # strongest half way in, nothing in the middle: there you rest
				var x := dk / float(f.radius)
				ship.velocity += to / dk * float(f.pull) * 4.0 * x * (1.0 - x) * delta
			lens_held(ship, s, local, clock())


func _anchored(ship: Node) -> bool:
	var mr = arena.get("match_rules")
	return mr != null and mr.get("spares") != null and mr.spares.has(ship.ship_id)


## a = g (r/d)^2 outside, linear inside (gas bodies).
func _pull(ship: Node, centre: Vector3, r: float, g: float, delta: float) -> void:
	var to: Vector3 = centre - ship.global_position
	var d := to.length()
	if d < 1.0 or r <= 0.0:
		return
	var a := g * (r / d) ** 2 if d > r else g * d / r
	if a < 0.01:
		return
	ship.velocity += to / d * a * delta


func _gas(ship: Node, d: float, r: float, delta: float) -> void:
	if d > r * ATMO:
		return
	var depth := clampf((r - d) / (r * 0.25), 0.0, 1.0)
	ship.velocity *= 1.0 - clampf((0.15 + GAS_DRAG * depth) * delta, 0.0, 0.5)
	if depth >= 1.0:
		_destroy(ship, "was crushed deep in a gas giant", "crushed_in_gas")


## Does something at this spot burn like a star does (the same places _tick
## burns a ship)? [] or [where it comes from, can a shield hold it].
func heat_on(pos: Vector3, sys: int) -> Array:
	if sys < 0:
		return []
	var s: Dictionary = galaxy.system(sys)
	var local: Vector3 = pos - s.offset
	for sp in stars(s):
		var st: Dictionary = sp[1]
		if st.kind == "gas" or st.dps <= 0.0 or pos.distance_to(sp[0]) >= st.heat:
			continue
		if st.kind != "hole":
			return [sp[0], true]
		if absf(local.y) <= 260.0:
			return [sp[0], false]
	if not burn_ring_at(s, local).is_empty():
		return [s.offset, true]
	for p in s.planets:
		if p[3] == "lava" and local.distance_to(p[0]) < float(p[1]) * 1.15:
			return [s.offset + p[0], true]
	return []


## Every TICK: heat, crush, harvest, features, radiation.
func _tick(ship: Node, s: Dictionary, local: Vector3, dt: float) -> void:
	var t: Dictionary = ST.T[s.type]
	var harvest_frac := 0.0
	var harvest: Dictionary = {}
	var star_list := stars(s)
	for si in star_list.size():
		var sp: Array = star_list[si]
		var st: Dictionary = sp[1]
		if st.kind == "gas" or st.dps <= 0.0:
			continue
		var dd: float = ship.global_position.distance_to(sp[0])
		if st.kind == "hole" and dd >= st.heat and absf(local.y) <= 260.0 and not merged(s):
			# The outer disc as drawn (art made discs wide, G 16:31): cooler
			# gas, a light burn that grows toward the hot inner band.
			var d_out: float = PhenomenaArt.disc_radius_of(s, st, si)
			if dd < d_out:
				var f2 := clampf(1.0 - (dd - st.heat) / maxf(d_out - st.heat, 1.0), 0.0, 1.0)
				_tell_ship_once(ship, "disc", "ACCRETION DISC", "Hot gas: it gets hotter toward the hole. Climb out of the disc plane or turn back.")
				_heat(ship, sp[0], st.dps * 0.05 * f2 * dt, 0.0, "was torn apart in a black hole's accretion disc")
			continue
		if dd >= st.heat:
			continue
		if st.kind == "hole" and absf(local.y) > 260.0:
			continue   # the accretion disc lies in the plane
		var frac := clampf(1.0 - (dd - st.kill) / maxf(st.heat - st.kill, 1.0), 0.0, 1.0)
		var dps: float = st.dps * (0.05 + 1.6 * frac * frac)
		if st.kind == "hole":
			# QA r9x: the disc has its own warning and its own death.
			_tell_ship_once(ship, "disc", "ACCRETION DISC", "Superheated plasma: it gets hotter toward the hole. Climb out of the disc plane or turn back.")
			# Tidal, not heat: no shield holds the inner disc (variety 12-18).
			_heat(ship, sp[0], dps * dt, frac, "was torn apart in a black hole's accretion disc", false, HEAT_PARTS, false)
		else:
			_heat(ship, sp[0], dps * dt, frac)
		if frac > harvest_frac:
			harvest_frac = frac
			harvest = st.harvest
	var br := burn_ring_at(s, local)
	if not br.is_empty():
		var rho := Vector2(local.x, local.z).length()
		var inward := clampf(1.0 - (rho - float(br.inner)) / maxf(float(br.radius) - float(br.inner), 1.0), 0.0, 1.0)
		_tell_ship_once(ship, "burn_ring", "BURNING DISC", "Hot gas burns you while you stay in it. Fly out through an infall stream, where the disc is clear.")
		_burn_even(ship, s.offset, BURN_RING_DPS * (0.6 + 0.8 * inward) * dt, "burned up in a black hole's disc")
	if s.get("turns", false) and not WindArm.of(s).arm.has("gas") and WindArm.arm_at(s, local, clock()) > 0.5 and ship.velocity.length() > GRIT_SPEED:
		# Its grit wears every part alike; cruise crawls (galaxy.gd).
		_burn_even(ship, ship.global_position + ship.velocity, WindArm.GRIT * _hull_max(ship) * dt, "was worn away by a dust arm")
	_touch_prominences(ship, s, dt)
	# Gas: crush and skim.
	var st0 := Gen.star_of(s)
	var gas_list: Array = []
	if st0.kind == "gas":
		gas_list.append([Vector3.ZERO, st0.r, st0.harvest])
	for p in s.planets:
		if p[3] in ["gas", "ice_giant"]:
			gas_list.append([p[0], p[1], {"volatiles_ore": 0.7}])
		elif p[3] == "lava":
			var pd: float = local.distance_to(p[0])
			if pd < float(p[1]) * LAVA_HEAT:
				_heat(ship, s.offset + p[0], 12.0 * dt, 0.2, "burned up over a lava world")
	for gl in gas_list:
		var d: float = local.distance_to(gl[0])
		var r: float = gl[1]
		if d < r * ATMO:
			var depth := clampf((r - d) / (r * 0.25), 0.0, 1.0)
			if depth > 0.15:
				_crush(ship, GAS_CRUSH * depth * depth * dt)
			# Skimming band: just under the cloud tops.
			var skim := clampf(1.0 - absf(d - r * 0.99) / (r * 0.05), 0.0, 1.0)
			if skim > harvest_frac:
				harvest_frac = skim
				harvest = gl[2]
	for f in s.features:
		_feature_tick(ship, s, local, f, dt)
	if "boson" in t.effects and local.length() < BOSON_R and ship.shield_hp > 0.0:
		# Inside the boson star a raised shield turns the field into power.
		for a in ship.shield_arc_hp.size():
			if ship.shield_arc_hp[a] > 0.0:
				ship.shield_arc_hp[a] = minf(ship.arc_max(a), ship.shield_arc_hp[a] + BOSON_POWER * dt)
		ship.set_meta("boson_power", float(ship.get_meta("boson_power", 0.0)) + dt)
	if "radiation" in t.effects and Gen.GIANT_RAD.has(str(s.type)):
		# Blue giant (vision 19 Dec, option B): the radiation zone is the
		# system's region, graded: shields drain faster toward the star,
		# and with shields down the crew takes it.
		var fz := giant_rad_at(s, local)
		if fz >= 0.0:
			_drain_shields(ship, RADIATION_SHIELD * (0.5 + 3.5 * fz * fz) * dt)
			if ship.shield_hp <= 0.0:
				_hurt_crew(ship, RADIATION_CREW * (0.3 + fz) * dt, "radiation")
	elif "radiation" in t.effects and local.length() < RADIATION_RANGE * Space.of(str(s.type)):
		_drain_shields(ship, RADIATION_SHIELD * dt)
	if "hot_radiation" in t.effects:
		_drain_shields(ship, HOT_RADIATION * dt)
		if ship.shield_hp <= 0.0:
			_hurt_crew(ship, RADIATION_CREW * dt, "radiation")
	if "shell" in t.effects:
		var front := fposmod(3000.0 + clock() * SHELL_SPEED, 17000.0) + 1500.0
		if absf(local.length() - front) < SHELL_THICK and clock() > float(_shell_cd.get(ship.ship_id, -99.0)):
			_shell_cd[ship.ship_id] = clock() + 20.0
			ship.set_meta("last_harm", "was torn by the shock shell")
			arena.board_heard.rpc("hull_wave", ship.ship_id, Vector3.ZERO, 0, 0.0)
			_hit_random(ship, 3, 70.0)
			_notice(ship, "SHOCK SHELL", "The supernova's shock front tore through the hull")
	var windy: bool = "strangelets" in effects(s) and not bench_no_wind and in_strange_wind(s, local)
	if wind_clock() > 0.0 and _step_clock(ship, false, windy, StrangeWarn.bare(ship) == false, clock_in(s)):
		_infect(ship, s.offset)
	if windy:
		var sp := seed_progress(s)
		_strangelets(ship, s.offset, STRANGE_WIND * (1.0 if sp < 0.0 else clampf((sp - 0.5) * 2.0, 0.2, 1.0)), dt, WHOLE_SHIP)
	if harvest_frac > 0.1 and not harvest.is_empty():
		_harvest(ship, harvest, harvest_frac)
	_contain(ship, dt)
	_step_strange(ship, dt)


func _feature_tick(ship: Node, s: Dictionary, local: Vector3, f: Dictionary, dt: float) -> void:
	var fp := Gen.feature_pos(f, clock())
	match f.kind:
		"nebula_ion":
			if CloudShape.inside(f, local - fp):
				_drain_shields(ship, 20.0 * dt)
		"dust":
			var v: float = ship.velocity.length()
			if v > GRIT_SPEED and not carried(ship) and grit_cloud(s, f) and CloudShape.inside(f, local - fp):
				var now := clock()
				if float(ship.get_meta("grit_now", -1.0)) == now:
					return   # one grit step per tick, however many clouds overlap
				var gt: float = float(ship.get_meta("grit_t", 0.0))
				if now - float(ship.get_meta("grit_now", -100.0)) > GRIT_RESET:
					gt = 0.0
				gt = minf(gt + dt, GRIT_BUILD)
				ship.set_meta("grit_t", gt)
				ship.set_meta("grit_now", now)
				var k := gt / GRIT_BUILD
				var dmg := GRIT_DPS * (v - GRIT_SPEED) / 100.0 * k * k * dt
				ship.set_meta("last_harm", "was sandblasted by dust at %d m/s" % roundi(v))
				_hit_facing(ship, ship.global_position + ship.velocity, 3, dmg / 3.0)
		"radiation", "radiation_belt":
			var inside: bool = CloudShape.belt_inside(f, local - fp) if f.kind == "radiation_belt" else CloudShape.inside(f, local - fp)
			if inside:
				_hold_recharge(ship)
				_drain_shields(ship, BELT_SHIELD * dt)
				if ship.shield_hp <= 0.0:
					_hurt_crew(ship, RADIATION_CREW * dt, "radiation")
		"jet_lobe":
			if CloudShape.inside(f, local - fp):
				_hold_recharge(ship)
				_drain_shields(ship, JET_LOBE_SHIELD * dt)
		"boson_cloud":
			# A lump of the boson star's field: what fills a ship at its heart
			# fills it here too, slower, and not while it fights.
			if CloudShape.inside(f, local - fp) and charge_wait(ship) <= 0.0:
				Supply.charge(ship, dt / HALO_FILL)
				for a in ship.shield_arc_hp.size():
					if ship.shield_arc_hp[a] > 0.0:
						ship.shield_arc_hp[a] = minf(ship.arc_max(a), ship.shield_arc_hp[a] + HALO_POWER * dt)
		"mag_field":
			if MagField.inside(f, local):
				_hold_recharge(ship)
				_drain_shields(ship, MagField.DRAIN * dt)
		"charged_belt":
			if CloudShape.belt_inside(f, local):
				_hold_recharge(ship)
				_drain_shields(ship, BELT_SHIELD * dt)
				if charge_wait(ship) <= 0.0:
					Supply.charge(ship, dt / CHARGE_FILL)
		"ion_storm":
			if CloudShape.inside(f, local - fp):
				var gap: float = ION_STORM_GAP / clampf(ship.radius / 12.0, 1.0, 3.0)
				var tt: float = _storm_t.get(ship.ship_id, gap * randf()) - dt
				if tt <= 0.0:
					tt = gap * randf_range(0.5, 1.5)
					_lightning(ship, s)
				_storm_t[ship.ship_id] = tt
		"comet", "world_tail":
			# Tail: a stream behind the nucleus that collectors skim.
			var back: Vector3 = Gen.comet_back(f, fp)
			var rel: Vector3 = local - fp
			var along := rel.dot(back)
			if along > 0.0 and along < f.tail and (rel - back * along).length() < Gen.comet_tail_r(f, along / f.tail):
				_harvest(ship, {"volatiles_ore": 1.4}, 1.0 - along / f.tail)
		"dyson_plates":
			if plate_near(s, local).get("on", false):
				Supply.charge(ship, dt / PLATE_FILL)
		"strangelet":
			if CloudShape.inside(f, local - fp):
				var v: Vector3 = ship.velocity
				var from: Vector3 = ship.global_position + (v.normalized() if v.length() > 5.0 else Vector3(randf_range(-1, 1), randf_range(-0.3, 0.3), randf_range(-1, 1)).normalized()) * 300.0
				_strangelets(ship, from, 1.0, dt)
		"cosmic_string":
			var c := Geometry3D.get_closest_point_to_segment(local, f.a, f.b)
			if c.distance_to(local) < ship.radius and clock() > float(_string_cd.get(ship.ship_id, -99.0)):
				_string_cd[ship.ship_id] = clock() + 4.0
				_cut(ship, s.offset + f.a, s.offset + f.b)
		"derelict":
			if f.get("drones", false) and not f.get("woke", false) and local.distance_to(fp) < f.radius + 150.0 and ship.team < 8:
				f["woke"] = true
				var pir = arena.get("pirates")
				if pir != null and pir.has_method("_spawn_group"):
					pir._spawn_group(s.id, "roam", s.offset + fp + Vector3(0, 80, 0))
				_notice(ship, "DERELICT", "Dormant drones are waking up")


# --- Effects ---------------------------------------------------------------------------

func _destroy(ship: Node, why: String, event: String) -> void:
	arena.log_event(event, {"ship": ship.display_name(), "team": ship.team})
	ship.set_meta("last_harm", why)
	for i in ship.hp.size():
		ship.hp[i] = 0.0
	ship._check_destroyed(arena)


## Heat from a point: shields facing it soak first, then the parts that face
## it burn, and their rooms may catch fire.
func _heat(ship: Node, from: Vector3, amount: float, frac: float, why := "burned up near a star", overflow := false, parts := HEAT_PARTS, shieldable := true) -> void:
	var to_ship: Vector3 = ship.global_position - from
	# G 2026-12-18: shields protect the hull and the people behind them. Look
	# from a point well outside every bubble toward the ship: the first arc
	# that faces the heat takes it.
	var src: Vector3 = ship.global_position - to_ship.normalized() * (ship.radius * 2.0 + 30.0)
	var arc: int = ship.shield_arc_for(src, 0.0) if shieldable and ship.has_method("shield_arc_for") else -1
	if arc >= 0 and arc < ship.shield_arc_hp.size() and ship.shield_arc_hp[arc] > 0.0:
		if overflow:
			var held: float = ship.shield_arc_hp[arc]
			ship.damage_shield(amount, arc)
			if amount <= held:
				return
			amount -= held   # plasma: what the shield cannot hold goes through
		else:
			# Steady heat drains the arc while it keeps regrowing on its
			# batteries: it holds where recharge beats the heat. A collapse
			# reboots it (8 s) and the rest of the tick burns the hull.
			amount = ship.drain_shield(amount, arc)
			if amount <= 0.0:
				return
	ship.set_meta("last_harm", why)
	ship.set_meta("heat_t", arena._time)   # economy: died burning = no wreck (sun denial)
	var hit := _hit_facing(ship, from, parts, amount / parts)
	for i in hit:
		if randf() < HEAT_FIRE_CHANCE * frac and not Interior.is_structure(ship.types[i]):
			Hazards._set_fire(ship, _room_tile(ship, i), 1.0)


func _hull_max(ship: Node) -> float:
	var tot := 0.0
	for i in ship.types.size():
		tot += float(ship.max_hp[i])
	return tot


## Hot gas all round (burning disc): shields facing the hole drain first,
## then every part loses the same SHARE of its health, so a ship wears
## down evenly instead of losing its reactor first. amount = total HP.
func _burn_even(ship: Node, from: Vector3, amount: float, why: String) -> void:
	var to_ship: Vector3 = ship.global_position - from
	var src: Vector3 = ship.global_position - to_ship.normalized() * (ship.radius * 2.0 + 30.0)
	var arc: int = ship.shield_arc_for(src, 0.0) if ship.has_method("shield_arc_for") else -1
	if arc >= 0 and arc < ship.shield_arc_hp.size() and ship.shield_arc_hp[arc] > 0.0:
		amount = ship.drain_shield(amount, arc)
		if amount <= 0.0:
			return
	ship.set_meta("last_harm", why)
	ship.set_meta("heat_t", arena._time)
	var tot := 0.0
	for i in ship.types.size():
		if ship.hp[i] > 0.0 and not ship.ghost[i]:
			tot += float(ship.max_hp[i])
	if tot <= 0.0:
		return
	for i in ship.types.size():
		if ship.hp[i] > 0.0 and not ship.ghost[i]:
			ship.damage_module(i, amount * float(ship.max_hp[i]) / tot, 0.0, arena)
			if not ship.alive:
				return


func _crush(ship: Node, amount: float) -> void:
	ship.set_meta("last_harm", "was crushed in a gas giant")
	_hit_random(ship, 3, amount, true)


## Damage the parts that face a world point most. Returns their indices.
## floor_k: no part is taken below this share of its full health by this hit.
func _hit_facing(ship: Node, from: Vector3, count: int, amount: float, floor_k := 0.0) -> Array:
	var dir: Vector3 = ship.global_transform.basis.inverse() * (from - ship.global_position).normalized()
	var scored: Array = []
	for i in ship.types.size():
		if ship.hp[i] > 0.0 and not ship.ghost[i]:
			scored.append([(ship.cell_pos(i) as Vector3).dot(dir), i])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	var out: Array = []
	for k in mini(count, scored.size()):
		var i: int = scored[k][1]
		out.append(i)
		var dmg := amount
		if floor_k > 0.0:
			dmg = minf(amount, float(ship.hp[i]) - float(ship.max_hp[i]) * floor_k)
		if dmg > 0.0:
			ship.damage_module(i, dmg, 0.0, arena)
		if not ship.alive:
			break
	return out


func _hit_random(ship: Node, count: int, amount: float, outer := false) -> void:
	var alive: Array = []
	for i in ship.types.size():
		if ship.hp[i] > 0.0 and not ship.ghost[i]:
			alive.append(i)
	if outer:
		alive.sort_custom(func(a, b): return (ship.cell_pos(a) as Vector3).length() > (ship.cell_pos(b) as Vector3).length())
		alive = alive.slice(0, maxi(count * 3, 1))
	alive.shuffle()
	for k in mini(count, alive.size()):
		ship.damage_module(alive[k], amount, 0.0, arena)
		if not ship.alive:
			return


## Inside a world's radiation belt (the drawn torus).
func in_radiation_belt(s: Dictionary, local: Vector3) -> bool:
	for f in s.get("features", []):
		if str(f.kind) == "radiation_belt" and CloudShape.belt_inside(f, local - Gen.feature_pos(f, clock())):
			return true
	return false


## The dark matter lens (vision 24 Dec): a ship that holds still in its middle
## sees every ship of the system no cloud hides; whoever sits there is seen by
## every team in the system. {} away from one.
static func lens_at(s: Dictionary, local: Vector3) -> Dictionary:
	for f in s.get("features", []):
		if str(f.kind) == "dark_knot" and local.distance_to(f.pos) < LENS_SPOT:
			return f
	return {}


## How long this ship has held still in the middle, s (-1: not there).
static func lens_held(ship: Node, s: Dictionary, local: Vector3, now: float) -> float:
	if lens_at(s, local).is_empty():
		ship.remove_meta("lens_from")
		return -1.0
	if not ship.has_meta("lens_from") or ship.velocity.length() > LENS_STILL:
		ship.set_meta("lens_from", now)
	return maxf(0.0, now - float(ship.get_meta("lens_from")))


## Is a ship in the lens, and does it look through it already?
func in_lens(ship: Node) -> bool:
	var s: Dictionary = galaxy.system(galaxy.ship_system(ship))
	return not lens_at(s, ship.global_position - s.offset).is_empty()


func lens_open(ship: Node) -> bool:
	return in_lens(ship) and ship.has_meta("lens_from") and clock() - float(ship.get_meta("lens_from")) > LENS_OPEN


## Inside a brown dwarf's charged belt.
static func in_charged_belt(s: Dictionary, local: Vector3) -> bool:
	return s.get("features", []).any(func(f): return str(f.kind) == "charged_belt" and CloudShape.belt_inside(f, local))


## Seconds until the charged belt fills this ship again after a fight.
static func charge_wait(ship: Node) -> float:
	return maxf(0.0, CHARGE_HOLD - (Defs.game_time() - ShipSystems.last_action(ship)))


## The generators can't recharge while you are in it, as after a hit (vision
## 23 Dec): a corvette's recharge made good all of BELT_SHIELD, so a bar under
## "drains shields" never moved until the battery was empty.
func _hold_recharge(ship: Node) -> void:
	for a in ship._arc_delay.size():
		ship._arc_delay[a] = maxf(ship._arc_delay[a], TICK * 2.0)


func _drain_shields(ship: Node, amount: float) -> void:
	if ship.shield_hp <= 0.0:
		return
	var total := 0.0
	for a in ship.shield_arc_hp.size():
		ship.shield_arc_hp[a] = maxf(0.0, ship.shield_arc_hp[a] - amount)
		total += ship.shield_arc_hp[a]
	ship.shield_hp = total


## One blast of amount HP from a point: every arc between it and the ship
## takes its turn. Returns the share (0..1) that gets through.
func _shield_blast(ship: Node, from: Vector3, amount: float) -> float:
	var dir: Vector3 = (ship.global_position - from).normalized()
	var src: Vector3 = ship.global_position - dir * (ship.radius * 2.0 + 30.0)
	var left := amount
	for b in ship.shield_blocks(src, ship.global_position):
		var held: float = ship.shield_arc_hp[b.arc]
		ship.damage_shield(left, b.arc)
		left = maxf(0.0, left - held)
		if left <= 0.0:
			break
	return left / maxf(amount, 0.001)


func _strip_shields(ship: Node) -> void:
	for a in ship.shield_arc_hp.size():
		if ship.shield_arc_hp[a] > 0.0:
			ship.damage_shield(99999.0, a)


func _hurt_crew(ship: Node, amount: float, why: String) -> void:
	var changed := false
	for peer in arena.crew.keys():
		var c = arena.crew[peer]
		if c.get("walk", 0) != ship.ship_id or c.get("dead", 0.0) > 0.0 or c.get("covered", false):
			continue
		c.hp -= amount
		changed = true
		if c.hp <= 0.0:
			arena.log_event("crew_killed", {"by": why, "target": peer})
			arena._kill(peer, why)
	if changed and randf() < 0.25:
		arena._sync_crew.rpc(arena.crew)


func _room_tile(ship: Node, i: int) -> Vector3i:
	var t: Vector3i = ship.cells[i]
	if not Interior.walkable(ship, t):
		t = Interior.nearest_walkable(ship, t)
	return t


## Ion storm lightning: one part switched off, shields hit, a flash.
func _lightning(ship: Node, s: Dictionary) -> void:
	var alive: Array = []
	for i in ship.types.size():
		if ship.hp[i] > 0.0 and not Interior.is_structure(ship.types[i]):
			alive.append(i)
	if alive.is_empty():
		return
	var i: int = alive[randi() % alive.size()]
	ShipSystems.ion(ship, i, randf_range(3.0, 6.0))
	_drain_shields(ship, 60.0)
	ship.damage_module(i, 15.0, 0.0, arena)
	var at: Vector3 = ship.global_transform * ship.cell_pos(i)
	_fx.rpc(1, at, ship.global_position + Vector3(randf_range(-300, 300), randf_range(150, 400), randf_range(-300, 300)))


## Cosmic string: every part on the crossing line is cut.
func _cut(ship: Node, a: Vector3, b: Vector3) -> void:
	var la: Vector3 = ship.global_transform.affine_inverse() * a
	var lb: Vector3 = ship.global_transform.affine_inverse() * b
	var n := 0
	for i in ship.types.size():
		if ship.hp[i] <= 0.0:
			continue
		var c: Vector3 = ship.cell_pos(i)
		var q := Geometry3D.get_closest_point_to_segment_uncapped(c, la, lb)
		if q.distance_to(c) < Unit.CELL * 1.2:
			ship.damage_module(i, STRING_CUT, 0.0, arena)
			n += 1
			if not ship.alive:
				break
	ship.set_meta("last_harm", "was sliced by a cosmic string")
	arena.log_event("string_cut", {"ship": ship.display_name(), "parts": n})
	_notice(ship, "COSMIC STRING", "The string cut through %d parts" % n)


## Strange matter (Witten's hypothesis, stretched): strangelets that touch
## ordinary matter convert it. They are charged, so a ship's shield field
## deflects them at a shield cost. Only where no shield faces the flux do they
## touch the hull; touched parts convert and the conversion creeps to their
## neighbours, faster and faster. Repair does not cure it (G: doom).
func _strangelets(ship: Node, from: Vector3, flux: float, dt: float, whole := false) -> void:
	if whole:   # a system's wind comes from everywhere: one raised shield keeps the whole ship, the fullest pays
		var best := -1
		for a in ship.shield_arc_hp.size():
			if ship.shield_arc_hp[a] > 0.0 and (best < 0 or ship.shield_arc_hp[a] > ship.shield_arc_hp[best]):
				best = a
		if best >= 0:
			_wind_on(ship, best, wind_drain() * flux / STRANGE_WIND * dt)
			return
		if wind_clock() > 0.0:
			return   # _step_bare counts
	var arc: int = ship.shield_arc_for(from, 0.0) if ship.has_method("shield_arc_for") else -1
	if arc >= 0 and arc < ship.shield_arc_hp.size() and ship.shield_arc_hp[arc] > 0.0:
		ship.damage_shield(STRANGE_FLUX_SHIELD * flux * dt, arc)
		return
	if randf() < STRANGE_TOUCH * flux * dt:
		_infect(ship, from)


## The wind on a shield is no hit: it goes on charging (and pays with batteries), and
## the ship does not count as under fire, which would slow its jump and its repairs.
func _wind_on(ship: Node, arc: int, amount: float) -> void:
	var left: float = ship.shield_arc_hp[arc] - amount
	var gen: int = ship.shield_mods[arc] if arc < ship.shield_mods.size() else -1
	if left <= 0.0 and gen >= 0 and ship.store[gen] > 0.0:
		# What it lacks comes straight from its battery (wind_secs counts so). A shield
		# just rebooted has 1 of its charge: the wind's next step took that, it fell again
		# with a full battery, and so for good (QA, 29 Dec).
		var seg: float = Defs.MODULES[ship.types[gen]].get("seg_hp", 100.0)
		ship.store[gen] = maxf(0.0, ship.store[gen] - (WIND_LEAST - left) / seg)
		left = WIND_LEAST
	ship.shield_arc_hp[arc] = maxf(0.0, left)
	if ship.shield_arc_hp[arc] <= 0.0:
		ship._arc_delay[arc] = maxf(ship._arc_delay[arc], Defs.SHIELD_REBOOT_TIME)
	ship.shield_hp = 0.0
	for v in ship.shield_arc_hp:
		ship.shield_hp += v
	if clock() > float(ship.get_meta("wind_glow", -1.0)) + 0.35:
		ship.set_meta("wind_glow", clock())
		ship._shield_hit.rpc()   # the bubble glows


## A clock instead of luck (vision, 29 Dec): so long without a raised shield in the wind,
## then it bites. A shield that comes up sets it back; outside the wind it runs back
## only as fast as it ran. Knob; 0 = by luck, as before.
const WIND_LEAST := 0.1    # what a shield in the wind keeps while its battery has charge
const WIND_CLOCK := 30.0   # an emergency jump charges 25

static func wind_clock() -> float:
	return float(EconDefs.knob("strange_wind_clock", WIND_CLOCK))


## A star that is strange from the start: a straight cruise through its wind takes 9 to
## 15 s and must not be free (vision, 29 Dec; systems.gd stops a cruise before it).
const STAR_CLOCK := 8.0
## Strange matter in the hold with no shield to hold it, anywhere. Was by luck, about 3 s.
const HOLD_CLOCK := 8.0


static func clock_in(s: Dictionary) -> float:
	return minf(wind_clock(), STAR_CLOCK) if Gen.strange_wind(s) > 0.0 else wind_clock()


## Seconds this clock has run, every peer reckons it from the last change.
func _ran(b: Array) -> float:
	return clampf(float(b[0]) + float(b[2]) * (clock() - float(b[1])), 0.0, float(b[3])) if b else 0.0


func bare_secs(id: int) -> float:
	return _ran(bare.get(id, []))


## Seconds until it is bitten, by the wind or by its own hold, -1 = nothing counts down now.
func bite_in(id: int) -> float:
	var out := INF
	for b: Array in [bare.get(id, []), unheld.get(id, [])]:
		if b and b[2] > 0:
			out = minf(out, float(b[3]) - _ran(b))
	return out if out < INF else -1.0


## The shorter count is the hold's.
func hold_first(id: int) -> bool:
	var b: Array = unheld.get(id, [])
	return b and b[2] > 0 and float(b[3]) - _ran(b) <= bite_in(id) + 0.001


## Host, for every ship: a clock starts, turns, ends. True = it has run out.
func _step_clock(ship: Node, in_hold: bool, runs: bool, saved: bool, most: float) -> bool:
	var id: int = ship.ship_id
	var all: Dictionary = unheld if in_hold else bare
	if not runs and not all.has(id):
		return false
	var b: Array = all.get(id, [])
	var way := 1 if runs else -1
	if saved or eaten.has(id) or way < 0 and _ran(b) <= 0.0:
		if b:
			_sync_bare.rpc(id, [], in_hold)
	elif b.is_empty() or b[2] != way:
		_sync_bare.rpc(id, [_ran(b), clock(), way, most], in_hold)
	elif way > 0 and _ran(b) >= float(b[3]):
		_sync_bare.rpc(id, [], in_hold)
		return true
	return false


@rpc("authority", "call_local", "reliable")
func _sync_bare(id: int, b: Array, in_hold := false) -> void:
	var all: Dictionary = unheld if in_hold else bare
	if b.is_empty():
		all.erase(id)
	else:
		all[id] = b


static func wind_drain() -> float:
	return float(EconDefs.knob("strange_wind_drain", STRANGE_WIND_DRAIN))


## Seconds the shields that are up last in a full wind, their batteries counted in.
static func wind_secs(ship: Node) -> float:
	var have := 0.0
	for a in ship.shield_arc_hp.size():
		if ship.shield_arc_hp[a] > 0.0:
			var i: int = ship.shield_mods[a]
			have += ship.shield_arc_hp[a] + (ship.store[i] * float(Defs.MODULES[ship.types[i]].get("seg_hp", 100.0)) if i < ship.store.size() else 0.0)
	return have / maxf(wind_drain(), 0.01)


## Inside a strange star's wind; around a star that a seed turned it is everywhere.
static func in_strange_wind(s: Dictionary, local: Vector3) -> bool:
	var r := Gen.strange_wind(s)
	return r <= 0.0 or local.length() < r


## Would this system rot this ship? Every part of it that no shield covers.
func rots(ship: Node, s: Dictionary) -> bool:
	if not "strangelets" in effects(s):
		return false
	for hp in ship.shield_arc_hp:
		if hp > 0.0:
			return false
	return true


## Strange matter in the hold stays contained only while a shield is up. Each
## unit costs shield HP; with every shield down the cargo eats its storage.
func _contain(ship: Node, dt: float) -> void:
	var store = Storage.current
	if store == null:
		return
	var n: float = store.count(ship, "strange_matter") + Fabricator.strange_in(ship)
	if n <= 0.0:
		_step_clock(ship, true, false, true, HOLD_CLOCK)
		return
	var need := minf(STRANGE_HOLD * n, STRANGE_HOLD_MAX) * dt
	var best := -1
	for a in ship.shield_arc_hp.size():
		if ship.hp[ship.shield_mods[a]] > 0.0 and ship.shield_arc_hp[a] > need and (best < 0 or ship.shield_arc_hp[a] > ship.shield_arc_hp[best]):
			best = a
	if best >= 0:
		ship.shield_arc_hp[best] -= need
		ship.set_meta("contain_paid", float(ship.get_meta("contain_paid", 0.0)) + need)
		_step_clock(ship, true, false, true, HOLD_CLOCK)
		return
	if _step_clock(ship, true, true, false, HOLD_CLOCK):
		var bays: Array = []
		for i in ship.types.size():
			if ship.hp[i] > 0.0 and (Defs.family(ship.types[i]) == "cargo" or Fabricator.holds_strange(Fabricator.state(ship, i))):
				bays.append(i)
		if not bays.is_empty():
			ship.set_meta("contain_hits", int(ship.get_meta("contain_hits", 0)) + 1)
			_rot(ship, bays[randi() % bays.size()], "CONTAINMENT LOST", "No shield held the strange matter in your hold")


func _infect(ship: Node, from: Vector3) -> void:
	var st: Dictionary = _strange.get(ship.ship_id, {})
	var dir: Vector3 = ship.global_transform.basis.inverse() * (from - ship.global_position).normalized()
	var scored: Array = []
	for i in ship.types.size():
		if ship.hp[i] > 0.0 and not st.has(i) and not ship.ghost[i]:
			scored.append([(ship.cell_pos(i) as Vector3).dot(dir), i])
	if scored.is_empty():
		return
	scored.sort_custom(func(x, y): return x[0] > y[0])
	_rot(ship, scored[randi() % mini(scored.size(), 4)][1], "STRANGE MATTER", "")


func _rot(ship: Node, i: int, title: String, text: String) -> void:
	var st: Dictionary = _strange.get(ship.ship_id, {})
	if st.has(i):
		return
	st[i] = ship.hp[i]
	_strange[ship.ship_id] = st
	ship.set_meta("strange_hits", int(ship.get_meta("strange_hits", 0)) + 1)
	if Defs.family(ship.types[i]) == "cargo":
		ship.set_meta("strange_hold_hits", int(ship.get_meta("strange_hold_hits", 0)) + 1)
	if st.size() == 1:
		_sync_eaten.rpc(ship.ship_id, true)   # its crew's plate: StrangeWarn.bitten
		if text != "":
			_notice(ship, title, text)


@rpc("authority", "call_local", "reliable")
func _sync_eaten(id: int, on: bool) -> void:
	if on:
		eaten[id] = true
	else:
		eaten.erase(id)


## Crust burst: a strangelet front sweeps out from the star. Shadow saves you;
## the star-facing shield soaks it; what gets through converts parts.
func _strange_burst(s: Dictionary) -> void:
	_fx.rpc(4, s.offset, Vector3(s.id, 1.5, 1))
	for ship in _ships_in(s):
		if not in_strange_wind(s, ship.global_position - s.offset):
			continue   # it thins out with the wind
		if in_shadow(s, ship):
			_notice(ship, "STRANGELET BURST", "Safe in the shadow")
			continue
		var left := STRANGE_BURST
		var arc: int = ship.shield_arc_for(s.offset, 0.0)
		if arc >= 0 and arc < ship.shield_arc_hp.size():
			var take := minf(left, ship.shield_arc_hp[arc])
			ship.damage_shield(take, arc)
			left -= take
		for k in int(left / STRANGE_BURST_PART):
			_infect(ship, s.offset)
		arena.log_event("strange_burst", {"ship": ship.display_name(), "team": ship.team, "through": left})


func _step_strange(ship: Node, dt: float) -> void:
	var st: Dictionary = _strange.get(ship.ship_id, {})
	if st.is_empty():
		return
	for i in st.keys():
		if ship.hp[i] <= 0.0:
			st.erase(i)
			if st.is_empty():   # the only eaten part broke off before it spread
				_sync_eaten.rpc(ship.ship_id, false)
			continue
		# Repair does not cure it (G: an infected part spells doom): strange
		# matter converts what touches it, so only losing the part stops it.
		ship.set_meta("last_harm", "rotted into strange matter")
		ship.damage_module(i, maxf(STRANGE_ROT, float(ship.max_hp[i]) * STRANGE_ROT_FRAC) * dt, 0.0, arena)
		st[i] = ship.hp[i]
		if not ship.alive:
			_strange.erase(ship.ship_id)
			return
	# The rot creeps: one neighbouring part every STRANGE_SPREAD seconds.
	var tt: float = _strange_t.get(ship.ship_id, STRANGE_SPREAD) - dt
	if tt <= 0.0:
		# Each converted part converts its neighbours: the front speeds up.
		tt = maxf(0.6, STRANGE_SPREAD / (1.0 + 0.25 * st.size())) * randf_range(0.7, 1.3)
		var keys: Array = st.keys()
		keys.shuffle()
		for i in keys:
			var done := false
			for j in ship.types.size():
				if j != i and ship.hp[j] > 0.0 and not st.has(j) and ship.cell_gap(i, j) <= 1.01:
					st[j] = ship.hp[j]
					done = true
					break
			if done:
				break
	_strange_t[ship.ship_id] = tt
	_strange[ship.ship_id] = st
	ship.set_meta("strange", st.keys())


## Harvest: pickups appear on the hot side; the ship's collectors pull them.
func _harvest(ship: Node, what: Dictionary, frac: float) -> void:
	var econ = arena.get("economy")
	if econ == null or econ.get("drift") == null:
		return
	var collectors := 0
	for i in ship.types.size():
		if ship.types[i] == "collector" and ship.hp[i] > 0.0 and ship.is_online(i):
			collectors += 1
	if collectors == 0:
		return
	var tt: float = _harvest_t.get(ship.ship_id, 0.0) - TICK
	if tt > 0.0:
		_harvest_t[ship.ship_id] = tt
		return
	_harvest_t[ship.ship_id] = HARVEST_GAP
	for kind in what:
		if not Items.KINDS.has(kind):
			continue
		var n: float = float(what[kind]) * frac * collectors * HARVEST_GAP * HARVEST_MULT
		if n < 0.2:
			continue
		var off: Vector3 = Vector3(randf_range(-1, 1), randf_range(-0.3, 0.3), randf_range(-1, 1)).normalized() * (float(ship.radius) + randf_range(20.0, 60.0))
		econ.drift.spawn(kind, n, ship.global_position + off, ship.velocity, int(ship.system))
	if randf() < 0.05:
		arena.log_event("harvest", {"ship": ship.display_name(), "frac": snappedf(frac, 0.01)})


## Body impacts (solid worlds, plates, comets): called by the arena's rock
## collision with the closing speed. Crashing into a world is a disaster (G).
func body_impact(ship: Node, b: Array, into: float) -> void:
	if b[3] == "comet":
		_destroy(ship, "was smashed by a comet", "comet_hit")
		return
	if b[3] == "star" or WakeStar.deadly_body(self, b):
		_destroy(ship, "burned up in the star", "lost_in_star")
		return
	if into <= CRASH_SAFE:
		return
	var n: Vector3 = (ship.global_position - b[0]).normalized()
	var contact: Vector3 = ship.global_position - n * ship.radius
	# Share of the hull that takes it grows with speed: a 10 m/s bump breaks
	# the nose, 35 m/s wrecks the ship.
	var per := (into - CRASH_SAFE) * CRASH_DAMAGE * (VINE_DAMAGE if b[3] == "vine" else 1.0)
	var count := clampi(int(ship.types.size() * clampf(into / 60.0, 0.08, 0.65)), 2, 120)
	ship.set_meta("last_harm", "crashed into a %s at %d m/s" % [{"planet": "world", "sleeper": "sleeping star", "plate": "shell plate", "rogue": "rogue planet", "giant": "giant asteroid", "vine": "thorn vine"}.get(b[3], b[3]), roundi(into)])
	arena.log_event("world_crash", {"ship": ship.display_name(), "team": ship.team, "speed": snappedf(into, 0.1), "parts": count})
	_hit_facing(ship, contact, count, per)
	_fx.rpc(2, contact, n)


## A shot hit a body. Antimatter knots go off.
func body_shot(b: Array, at: Vector3, damage := 0.0, by := 0) -> void:
	if b[3] == "sleeper" and WakeStar.may(arena, arena.ships.get(by)):
		WakeStar.hit(self, b[4], b[5].wake, damage)
	if b[3] != "antimatter":
		return
	var key := Traps.key(b[4], b[5].feature)
	if traps.left(key) <= 0:
		return   # gone already, or emptied by hand
	traps.gone(key, clock() + ANTIMATTER_RESPAWN)
	var f: Dictionary = galaxy.system(b[4]).features[b[5].feature]
	var blast: float = f.blast
	arena.log_event("antimatter_blast", {"system": galaxy.system(b[4]).name})
	_fx.rpc(3, b[0], Vector3(blast, 0, 0))
	for id in arena.ships:
		var ship = arena.ships[id]
		if not ship.alive or int(ship.system) != int(b[4]):
			continue
		var d: float = ship.global_position.distance_to(b[0])
		if d < blast + ship.radius:
			var k := 1.0 - clampf(d / blast, 0.0, 1.0)
			ship.set_meta("last_harm", "was caught in an antimatter blast")
			_strip_shields(ship)
			_hit_facing(ship, b[0], clampi(int(ship.types.size() * (0.2 + 0.6 * k)), 1, 120), 80.0 + 420.0 * k)
			ship.velocity += (ship.global_position - b[0]).normalized() * 40.0 * k


# --- Timed events (random gaps, always warned) ----------------------------------------

func _step_events(s: Dictionary, now: float) -> void:
	var t: Dictionary = ST.T[s.type]
	if "flares" in t.effects:
		_event(s, "flare", now, FLARE_GAP, FLARE_WARN, "FLARE", "Flare in %d s: get behind a planet or a big rock" + (". Its ash rolls to the gate to %s" % galaxy.system(AshFront.next_gate(s)).name if AshFront.here(s) else ""))
		if s.has("ash") and now >= _ash_told + AshFront.TELL_S:
			_ash_told = now
			_ash_rpc.rpc(s.id, float(s.ash.t0), int(s.ash.n))
	if "quakes" in t.effects:
		_event(s, "quake", now, QUAKE_GAP, QUAKE_WARN, "STARQUAKE", "Starquake in %d s: systems will drop out")
	if _drops.has(int(s.id)):
		_step_drops(s, now)
	if "ejecta" in t.effects:
		_event(s, "erupt", now, ERUPT_GAP, ERUPT_WARN, "ERUPTION", "The white hole erupts in %d s: rocks incoming, free material after")
	if "novae" in t.effects:
		_event(s, "nova", now, NOVA_GAP, NOVA_WARN, "NOVA", "Nova in %d s: get behind a planet or a big rock")
	if "strange_bursts" in effects(s):
		_event(s, "sburst", now, STRANGE_BURST_GAP, STRANGE_BURST_WARN, "STRANGELET BURST", "Strangelet burst in %d s: get out of the wind or hide behind a planet")
	if "lbv" in t.effects:
		_event(s, "lbv", now, LBV_GAP, LBV_WARN, "GIANT ERUPTION", "The hypergiant erupts in %d s: get behind a planet or leave")
	if "bosenova" in t.effects:
		_event(s, "bosenova", now, BOSENOVA_GAP, BOSENOVA_WARN, "BOSENOVA", "The boson star collapses in %d s: get out of it")
	if s.has("merge_at"):
		var key := "%d:merge" % s.id
		if not _events.has(key) and now >= float(s.merge_at) - GW_WARN:
			_events[key] = {"warned": true}
			for peer in arena.crew:
				arena._tile_notice_to(peer, s.name.to_upper(), "The black holes in %s merge in %d s: a gravitational-wave burst will wreck hulls there" % [s.name, int(GW_WARN)])
			_alert.rpc(s.id, "merge", GW_WARN)
		if _events.has(key) and not _events[key].has("done") and now >= float(s.merge_at):
			_events[key]["done"] = true
			_merger(s)
	_step_consumption(s, now)
	WakeStar.step(self, s, now)
	for f in s.features if not s.has("wake") else []:   # its flare took the place of the random flashes
		if f.kind == "gas_flash":
			_event(s, "gasflash", now, GASFLASH_GAP, 4.0, "GAS FLASH", "A gas cloud is about to flash (%d s): leave the clouds")
			break


func _event(s: Dictionary, kind: String, now: float, gap: Array, warn: float, title: String, text: String) -> void:
	var key := "%d:%s" % [s.id, kind]
	var e: Dictionary = _events.get(key, {})
	if e.is_empty():
		e = {"next": now + maxf(randf_range(gap[0], gap[1]) * 0.6, warn), "warned": false}
		_events[key] = e
	if not e.warned and now >= e.next - warn:
		e.warned = true
		if kind == "gasflash":   # it burns only who is in a cloud: nobody else is told (vision, 29 Dec)
			for ship in _ships_in(s):
				if in_gas(s, ship.global_position):
					_notice(ship, title, text % int(warn))
		else:
			_announce(s, title, text % int(warn))
		_alert.rpc(s.id, kind, warn)
	if now >= e.next:
		e.next = now + randf_range(gap[0], gap[1])
		e.warned = false
		match kind:
			"flare":
				_flare(s)
				if AshFront.here(s):
					blow_ash(s)
			"quake":
				_quake(s)
			"erupt":
				_erupt(s)
			"bosenova":
				_bosenova(s)
			"gasflash":
				_gas_flash(s)
			"nova":
				_flare(s, 2.2)
			"sburst":
				_strange_burst(s)
			"lbv":
				_flare(s, 3.0)
				_erupt(s)


## A sleeping star wakes (WakeStar): the time of its flare, the same on every machine.
@rpc("authority", "call_local", "reliable")
func wake_rpc(sys: int, i: int, t0: float) -> void:
	var w: Array = galaxy.system(sys).get("wake", [])
	if i < w.size():
		w[i]["t0"] = t0


## How far the shots have come, for the line of whoever fires.
@rpc("authority", "call_remote", "unreliable_ordered")
func warm_rpc(sys: int, i: int, hurt: float) -> void:
	var w: Array = galaxy.system(sys).get("wake", [])
	if i < w.size():
		w[i]["hurt"] = hurt
		w[i]["hit_t"] = clock()


@rpc("any_peer", "reliable")
func ask_wake() -> void:
	if not multiplayer.is_server():
		return
	for s in galaxy.data.systems:
		for i in s.get("wake", []).size():
			if float(s.wake[i].t0) > WakeStar.ASLEEP:
				wake_rpc.rpc_id(multiplayer.get_remote_sender_id(), int(s.id), i, float(s.wake[i].t0))


var _ash_told := 0.0

## A flare star's ash front leaves the belt (AshFront).
func blow_ash(s: Dictionary) -> void:
	_ash_rpc.rpc(s.id, clock(), int(s.get("ash", {}).get("n", -1)) + 1)


@rpc("authority", "call_local", "reliable")
func _ash_rpc(sys: int, t0: float, n: int) -> void:
	galaxy.system(sys)["ash"] = {"t0": t0, "n": n}


func _ships_in(s: Dictionary) -> Array:
	var out: Array = []
	for id in arena.ships:
		var ship = arena.ships[id]
		if ship.alive and not ship.design.get("base", false) and galaxy.ship_system(ship) == s.id:
			out.append(ship)
	return out


## Smallest rock that shelters a ship, and how far behind it the shade reaches
## (m). The warning says "a planet or a big rock": ring and belt boulders count.
const SHADE_ROCK := 30.0
const SHADE_REACH := 1500.0


## [local centre, radius, reach behind it] of everything near `local` that can
## shade a ship: worlds (their shadow has no end), rocks and boulders.
func _shades(s: Dictionary, local: Vector3, range_m: float) -> Array:
	var out: Array = []
	for p in s.planets:
		if not Gen.planet_consumed(p, clock()):
			# Last: how far off its surface a ship can wait (lava heat, gas air).
			var off: float = {"lava": LAVA_HEAT - 1.0, "gas": ATMO - 1.0, "ice_giant": ATMO - 1.0}.get(p[3], 0.0)
			out.append([Gen.planet_pos(p, clock()), float(p[1]), INF, float(p[1]) * maxf(off, 0.0)])
	for i in arena.rocks.size():
		var rk: Array = arena.rocks[i]
		if float(rk[1]) < SHADE_ROCK or rk.size() > 2:
			continue
		if i < arena.rock_info.size() and int(arena.rock_info[i].get("system", s.id)) != int(s.id):
			continue   # systems are stacked: another system's rock is not here
		var c: Vector3 = rk[0] - s.offset
		if c.distance_to(local) < range_m:
			out.append([c, float(rk[1]), SHADE_REACH])
	if galaxy.belts:
		for b in galaxy.belts.near(int(s.id), local, range_m):
			if float(b[1]) >= SHADE_ROCK:
				out.append([b[0], float(b[1]), SHADE_REACH])
	return out


## Is the ship in the shadow of a planet or a big rock (seen from the star)?
func in_shadow(s: Dictionary, ship: Node) -> bool:
	var local: Vector3 = ship.global_position - s.offset
	for sh in _shades(s, local, SHADE_REACH):
		var c: Vector3 = sh[0]
		if c.length() >= local.length() or c.distance_to(local) > float(sh[2]):
			continue
		var wide: float = float(sh[1]) - (0.0 if is_inf(sh[2]) else ship.radius * 0.3)
		if Geometry3D.get_closest_point_to_segment(c, Vector3.ZERO, local).distance_to(c) < wide:
			return true
	return false


## Nearest place in the shade for this ship: [local pos, distance, kind
## "world"/"rock", shading body's centre, its radius], or [] when there is
## none. Looks at every world, the rocks within range_m, and the boulders at
## the nearest edge of a belt or rock ring. `worlds`: worlds only (a wide
## shadow, easy to hit; a boulder's is as narrow as the boulder).
func shelter_for(s: Dictionary, ship: Node, range_m := 3000.0, worlds := false) -> Array:
	var local: Vector3 = ship.global_position - s.offset
	var all := _shades(s, local, 0.0 if worlds else range_m)
	if worlds:
		all = all.filter(func(sh): return is_inf(sh[2]))
	for f in s.features:
		if worlds or f.kind != "belt" or galaxy.belts == null:
			continue
		var at := _belt_spot(f, local)
		if at.distance_to(local) > range_m * 0.5:
			for b in galaxy.belts.near(int(s.id), at, 1500.0):
				if float(b[1]) >= SHADE_ROCK:
					all.append([b[0], float(b[1]), SHADE_REACH])
	var best: Array = []
	for sh in all:
		var c: Vector3 = sh[0]
		var away := c.normalized()
		var near_m: float = c.length() + float(sh[1]) + ship.radius + (400.0 + float(sh[3]) if is_inf(sh[2]) else 40.0)
		var far_m: float = INF if is_inf(sh[2]) else c.length() + float(sh[2]) * 0.8
		var q: Vector3 = away * clampf(local.dot(away), near_m, far_m)
		var d := q.distance_to(local)
		if best.is_empty() or d < float(best[1]):
			best = [q, d, "world" if is_inf(sh[2]) else "rock", c, float(sh[1])]
	return best


## The place in a belt's rock nearest to `local` (1 km in from its edges).
static func _belt_spot(f: Dictionary, local: Vector3) -> Vector3:
	if f.has("split"):
		var half := float(f.width) * 0.5 - 1000.0
		var x := BeltField.split_across(f, local)
		var on := local + (f.split.dir as Vector3) * (clampf(x, -half, half) - x)
		var short := maxf(0.0, 1500.0 - BeltField.split_past(f, on))
		return on + (f.split.side as Vector3) * short * (1.0 if on.dot(f.split.side) > float(f.split.along) else -1.0)
	if f.has("trio"):   # the nearest cluster, its edge or where you are in it
		var at: Vector3 = BeltField.trio_spots(f).reduce(func(x, y): return x if local.distance_to(x) < local.distance_to(y) else y)
		return Vector3(at.x, local.y, at.z) + (Vector3(local.x - at.x, 0.0, local.z - at.z)).limit_length(float(f.trio.r) - 1000.0)
	var rho := clampf(Vector2(local.x, local.z).length(), float(f.inner) + 1000.0, float(f.radius) - 1000.0)
	var ang := atan2(local.z, local.x)
	var best := INF
	var out := ang
	for k in range(-60, 61):
		var a2 := ang + k * TAU / 120.0
		if absf(k) < best and BeltField.arc_k(f, Vector3(cos(a2), 0, sin(a2)) * rho) > 0.9:
			best = absf(k)
			out = a2
	return Vector3(cos(out) * rho, local.y, sin(out) * rho)


func _flare(s: Dictionary, power := 1.0) -> void:
	_fx.rpc(4, s.offset, Vector3(s.id, power, 0))
	for ship in _ships_in(s):
		if in_shadow(s, ship):
			_notice(ship, "FLARE", "Safe in the shadow")
			continue
		# G: shields protect the hull. The arcs facing the star take the blast;
		# only the share they cannot hold reaches the ship.
		var through := _shield_blast(ship, s.offset, roundi(5 * power) * 45.0 * power)
		if through <= 0.0:
			_notice(ship, "FLARE", "Your shield took it")
			continue
		ship.set_meta("last_harm", "was caught in a stellar flare")
		var alive: Array = []
		for i in ship.types.size():
			if ship.hp[i] > 0.0 and not Interior.is_structure(ship.types[i]):
				alive.append(i)
		alive.shuffle()
		for k in mini(ceili(3 * power * through), alive.size()):
			ShipSystems.ion(ship, alive[k], randf_range(4.0, 8.0) * power, 3)
		var hit := _hit_facing(ship, s.offset, ceili(5 * power * through), 45.0 * power, FLARE_FLOOR if power <= 1.0 else BLAST_FLOOR)
		for i in hit.slice(0, mini(roundi(2 * power * through), 2 + ship.types.size() / 15)):
			if not Interior.is_structure(ship.types[i]):
				Hazards._set_fire(ship, _room_tile(ship, i), 1.0)
		arena.log_event("flare_hit", {"ship": ship.display_name(), "team": ship.team})


func _quake(s: Dictionary) -> void:
	_fx.rpc(5, s.offset, Vector3(s.id, 0, 0))
	for ship in _ships_in(s):
		var pick: Array = []
		for i in ship.types.size():
			if ship.hp[i] <= 0.0 or Interior.is_structure(ship.types[i]):
				continue
			var fam := Defs.family(ship.types[i])
			var w := 3 if fam in ["laser", "cannon", "rocket", "shield", "pd", "beam", "halberd"] else 1
			for k in w:
				pick.append(i)
		pick.shuffle()
		var done := {}
		for i in pick:
			if done.size() >= clampi(3 + ship.types.size() / 15, 3, 8):
				break
			if not done.has(i):
				done[i] = true
				ShipSystems.ion(ship, i, randf_range(4.0, 8.0), 2)
		arena.log_event("quake_hit", {"ship": ship.display_name(), "parts": done.size()})


func _erupt(s: Dictionary) -> void:
	_fx.rpc(6, s.offset, Vector3(s.id, 0, 0))
	var w: Dictionary = Defs.WEAPONS.get("meteor", {})
	if not w.is_empty():
		for k in 60:
			var a := randf() * TAU
			var dir := Vector3(cos(a), randf_range(-0.15, 0.15), sin(a)).normalized()
			arena.fire_hazard("meteor", s.offset + dir * 700.0, dir * Clarity.speed(w) * randf_range(0.8, 1.3), 0, s.id)
	if RockRing.here(s):
		_throw.rpc(int(s.id), clock())
		_drops[int(s.id)] = [clock(), 0]
		return
	_drop_free(s, 24, 3000.0, 12000.0)


## What a ring of thrown rock leaves behind it, as it goes (host).
var _drops := {}   # system id -> [when it was thrown, how many heaps lie already]
const DROPS := 6
func _step_drops(s: Dictionary, now: float) -> void:
	var d: Array = _drops.get(int(s.id), [])
	if d.is_empty() or now - float(d[0]) < RockRing.CROSS * (0.15 + 0.12 * int(d[1])):
		return
	var r := (now - float(d[0])) * RockRing.speed(s)
	_drop_free(s, 5, r - 4000.0, r - RockRing.THICK * 1.5)
	d[1] += 1
	if d[1] >= DROPS:
		_drops.erase(int(s.id))


func _drop_free(s: Dictionary, n: int, near: float, far: float) -> void:
	var econ = arena.get("economy")
	if econ != null and econ.get("drift") != null:
		for k in n:
			var a := k * TAU / n * 2.67 + randf()
			var p: Vector3 = s.offset + Vector3(cos(a), randf_range(-0.05, 0.05), sin(a)) * randf_range(near, far)
			var kind: String = ["ferrite_ore", "volatiles_ore", "ferrite", "volatiles"][randi() % 4]
			if Items.KINDS.has(kind):
				econ.drift.spawn(kind, randf_range(6.0, 20.0), p, (p - s.offset).normalized() * 6.0, int(s.id))


## Black holes eating worlds and stars: when one is torn apart, a flash, a
## debris storm and free matter for whoever is close (host).
var _eaten: Dictionary = {}
var _star_told: Dictionary = {}    # host: sys -> true, its star has turned and everyone was told
var seeds: Dictionary = {}         # sys -> {at, dur, team}: strange seeds converting a system (synced)
var seed_seen: Dictionary = {}     # "team:sys" -> true: that team knows (an ally saw it, or the star turned)

func _step_consumption(s: Dictionary, now: float) -> void:
	for i in s.planets.size():
		var p: Array = s.planets[i]
		if p.size() >= 5 and Gen.planet_consumed(p, now) and not _eaten.has("%d:p%d" % [s.id, i]):
			_eaten["%d:p%d" % [s.id, i]] = true
			_torn_apart(s, s.offset + Gen.planet_pos(p, now - 0.1), float(p[1]), "World torn apart by the black hole")
	for fi in s.features.size():
		var f: Dictionary = s.features[fi]
		if f.kind == "companion" and f.get("doomed", false) and now >= float(f.t_end) and not _eaten.has("%d:f%d" % [s.id, fi]):
			_eaten["%d:f%d" % [s.id, fi]] = true
			_torn_apart(s, s.offset + Gen.feature_pos(f, now - 0.1), float(f.radius), "Star torn apart by the black hole (tidal disruption)")
			_flare(s, 1.5)
	if jumps_eaten(s) and not _eaten.has("%d:jumps" % s.id):
		_eaten["%d:jumps" % s.id] = true
		arena.log_event("jumps_eaten", {"system": s.name})
		for peer in arena.crew:
			arena._tile_notice_to(peer, s.name.to_upper(), "The black hole grew past %s's jump points and swallowed them: nothing jumps in or out any more" % s.name)
	if devoured(s) and not _eaten.has("%d:all" % s.id):
		_eaten["%d:all" % s.id] = true
		arena.log_event("devoured", {"system": s.name})
		for peer in arena.crew:
			arena._tile_notice_to(peer, s.name.to_upper(), "The black hole has eaten every world and star. Nobody can enter or leave.")


## Bosenova: the boson star collapses and blasts outward; inside = torn apart.
func _bosenova(s: Dictionary) -> void:
	_fx.rpc(3, s.offset, Vector3(BOSON_R, 0, 0))
	_empty_halo.rpc(int(s.id), clock())
	for ship in _ships_in(s):
		var to: Vector3 = ship.global_position - s.offset
		var d := to.length()
		if d < BOSON_R * 1.1:
			ship.set_meta("last_harm", "was torn apart by a bosenova")
			var k := clampf(1.0 - d / (BOSON_R * 1.1), 0.25, 1.0)
			_hit_random(ship, int(4 + 10 * k), 220.0 * k)
			ship.velocity += to.normalized() * 50.0 * k
			arena.log_event("bosenova_hit", {"ship": ship.display_name(), "team": ship.team})


## The collapse sweeps the halo's lumps away for HALO_GONE s, on every peer.
@rpc("authority", "call_local", "reliable")
func _empty_halo(sys: int, at: float) -> void:
	for f in galaxy.system(sys).features:
		if str(f.kind) == "boson_cloud":
			f["gone_from"] = at
			f["gone_until"] = at + HALO_GONE


## Merging black holes: the gravitational-wave burst stretches and squeezes
## every hull in the system (shields do not stop it; distance does).
func _merger(s: Dictionary) -> void:
	arena.log_event("bh_merger", {"system": s.name})
	_fx.rpc(4, s.offset, Vector3(s.id, 2.0, 0))
	for peer in arena.crew:
		arena._tile_notice_to(peer, s.name.to_upper(), "The black holes merged: one heavier hole now drifts across %s" % s.name)
	var R := Gen.radius_of(s)
	for ship in _ships_in(s):
		var d: float = (ship.global_position - s.offset).length()
		var k := clampf(1.0 - d / R, 0.1, 1.0)
		ship.set_meta("last_harm", "was torn by gravitational waves")
		arena.board_heard.rpc("hull_wave", ship.ship_id, Vector3.ZERO, 0, 0.0, lerpf(-6.0, 0.0, k))
		_hit_random(ship, maxi(1, int(GW_PARTS * k)), GW_DAMAGE * k)
		arena.log_event("gw_hit", {"ship": ship.display_name(), "team": ship.team, "k": k})


func _torn_apart(s: Dictionary, at: Vector3, r: float, text: String) -> void:
	arena.log_event("torn_apart", {"system": s.name, "what": text})
	_fx.rpc(6, at, Vector3(s.id, 0, 0))
	for peer in arena.crew:
		arena._tile_notice_to(peer, "%s" % s.name.to_upper(), text)
	var w: Dictionary = Defs.WEAPONS.get("meteor", {})
	for k in 40:
		var dir := Vector3(randf_range(-1, 1), randf_range(-0.2, 0.2), randf_range(-1, 1)).normalized()
		if not w.is_empty():
			arena.fire_hazard("meteor", at + dir * r, dir * Clarity.speed(w) * randf_range(0.6, 1.2), 0, s.id)
	var econ = arena.get("economy")
	if econ != null and econ.get("drift") != null:
		for k in 30:
			var dir := Vector3(randf_range(-1, 1), randf_range(-0.1, 0.1), randf_range(-1, 1)).normalized()
			var kind: String = ["ferrite_ore", "volatiles_ore", "ferrite", "volatiles"][randi() % 4]
			if Items.KINDS.has(kind):
				econ.drift.spawn(kind, randf_range(10.0, 30.0), at + dir * (r + randf_range(200.0, 1500.0)), dir * 8.0, int(s.id))


const GAS_EDGE := 150.0   # m round a cloud that count as in it

## The one question of the words and of the rumble: could a gas flash reach me here?
static func in_gas(s: Dictionary, at: Vector3) -> bool:
	return s.get("gas", []).any(func(g): return at.distance_to(s.offset + g[0]) < float(g[1]) + GAS_EDGE)


func _gas_flash(s: Dictionary) -> void:
	if s.gas.is_empty():
		return
	var g: Array = s.gas[randi() % s.gas.size()]
	var c: Vector3 = s.offset + g[0]
	_fx.rpc(7, c, Vector3(g[1], 0, 0))
	for ship in _ships_in(s):
		if ship.global_position.distance_to(c) < float(g[1]) + ship.radius:
			ship.set_meta("last_harm", "was caught in a gas flash")
			var hit := _hit_facing(ship, c, 4, 40.0)
			for i in hit:
				if not Interior.is_structure(ship.types[i]):
					Hazards._set_fire(ship, _room_tile(ship, i), 1.0)


func _announce(s: Dictionary, title: String, text: String) -> void:
	var on: Dictionary = {}
	for ship in _ships_in(s):
		on[ship.ship_id] = true
	for peer in arena.crew:
		var c = arena.crew[peer]
		if on.has(c.get("ship", 0)) or on.has(c.get("walk", 0)):
			arena._tile_notice_to(peer, title, text)


func _notice(ship: Node, title: String, text: String) -> void:
	for peer in arena.crew:
		var c = arena.crew[peer]
		if c.get("ship", 0) == ship.ship_id or c.get("walk", 0) == ship.ship_id:
			arena._tile_notice_to(peer, title, text)


# --- Client fx ------------------------------------------------------------------------

## kind: 1 lightning (a -> b), 2 world crash (a, normal b), 3 antimatter
## blast (a, radius b.x), 4 flare, 5 quake, 6 eruption, 7 gas flash.
@rpc("authority", "call_local", "unreliable")
func _fx(kind: int, a: Vector3, b: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	PhenomenaArt.event(self, kind, a, b)
	SpaceSound.event(kind, a, b)


@rpc("authority", "call_local", "reliable")
func _alert(sys: int, kind: String, secs: float) -> void:
	_alerts[sys] = {"kind": kind, "until": Defs.game_time() + secs}


## Client: a running warning for the system, or {} (HUD reads it).
func alert(sys: int) -> Dictionary:
	var a: Dictionary = _alerts.get(sys, {})
	if a.is_empty() or Defs.game_time() > float(a.until):
		return {}
	return a


## Blasts a pilot hides from: event kind -> its name on screen.
const BLASTS := {"flare": "FLARE", "nova": "NOVA", "lbv": "GIANT ERUPTION"}


## Seconds until a blast (BLASTS) hits a system, or -1. Every peer has it.
func flare_due(sys: int) -> float:
	var a := alert(sys)
	return float(a.until) - Defs.game_time() if BLASTS.has(a.get("kind", "")) else -1.0


## Its name ("FLARE", "NOVA", "GIANT ERUPTION"), or "".
func flare_name(sys: int) -> String:
	return str(BLASTS.get(alert(sys).get("kind", ""), ""))

# --- Relativity near holes -----------------------------------------------------------

## Holes in a system now: [{pos (world), M, chi, axis, horizon, white, ph_pro,
## ph_retro}]. Spin axis = the accretion disc's normal (jets fire along it).
func holes(s: Dictionary) -> Array:
	var out: Array = []
	for sp in stars(s):
		var st: Dictionary = sp[1]
		if st.kind != "hole" and st.kind != "white_hole":
			continue
		var chi: float = HOLE_SPIN.get(s.type, 0.6)
		if st.binary > 0.0 and merged(s):
			chi = MERGED_SPIN
		out.append(_hole(sp[0], float(st.kill), chi, hole_axis(s), st.kind == "white_hole"))
	for f in s.features:
		if f.kind == "primordial_bh" or f.kind == "wandering_bh":
			out.append(_hole(s.offset + Gen.feature_pos(f, clock()), float(f.kill), PBH_SPIN, Vector3.UP, false))
	# Neutron stars are nearly as compact (R ~ 2.5-3 Schwarzschild radii):
	# they bend light and shots too, without a horizon (the star is solid).
	if ST.family_of(s.type) == "neutron_star":
		var st := Gen.star_of(s)
		var ns := _hole(s.offset, float(st.r), 0.1, Vector3.UP, false)
		ns.M = float(st.r) / 1.2
		ns.ph_pro = 3.0 * ns.M * 0.95
		ns.ph_retro = 3.0 * ns.M * 1.05
		ns["solid"] = true
		out.append(ns)
	return out


var _holes_cache: Dictionary = {}   # sys -> [frame, holes]
func holes_cached(sys: int) -> Array:
	var f := Engine.get_process_frames()
	var c: Array = _holes_cache.get(sys, [-1, []])
	if c[0] != f:
		c = [f, holes(galaxy.system(sys))]
		_holes_cache[sys] = c
	return c[1]


func _hole(pos: Vector3, horizon: float, chi: float, axis: Vector3, white: bool) -> Dictionary:
	var m := horizon / (1.0 + sqrt(1.0 - chi * chi))
	# Equatorial photon orbits (Bardeen 1972): r = 2M (1 + cos(2/3 acos(-+chi))).
	var pro := 2.0 * m * (1.0 + cos(2.0 / 3.0 * acos(-chi)))
	var retro := 2.0 * m * (1.0 + cos(2.0 / 3.0 * acos(chi)))
	return {"pos": pos, "M": m, "chi": chi, "axis": axis, "horizon": horizon, "white": white, "ph_pro": pro, "ph_retro": retro}


## The spin axis: the disc's normal. Microquasar jets precess, and the
## disc with them (SS 433); every other hole spins about +Y.
func hole_axis(s: Dictionary) -> Vector3:
	if "jets" in ST.T[s.type].effects:
		return PhenomenaArt.jet_dir_at(s, clock(), 0.0, 0)
	return Vector3.UP


## Moves a shot one step past any holes: shots follow the path light takes
## (null geodesics; the shape does not depend on the shot's speed), bend
## more on the side that turns against the spin (retrograde) and less on the
## prograde side, are pulled sideways by frame dragging, and are swallowed
## at a black hole's horizon. A white hole throws them back out.
## Returns [pos, vel, swallowed].
func advance_shot(pos: Vector3, vel: Vector3, delta: float, in_sys := -1) -> Array:
	var sys: int = galaxy.system_of(pos) if in_sys < 0 else in_sys
	var hs := holes_cached(sys)
	var speed := vel.length()
	var near := false
	for h in hs:
		if pos.distance_to(h.pos) < float(h.M) * LENS_REACH:
			near = true
	if not near or speed < 0.01:
		return [pos + vel * delta, vel, false]
	var steps := 1
	for h in hs:
		var r: float = pos.distance_to(h.pos)
		steps = maxi(steps, ceili(speed * delta / maxf(r * 0.05, 5.0)))
	steps = mini(steps, 40)
	var dt := delta / steps
	var p := pos
	var v := vel
	var inside := false
	for k in steps:
		var a := Vector3.ZERO
		for h in hs:
			var rv: Vector3 = p - h.pos
			var r := rv.length()
			if r < float(h.horizon) and not h.get("solid", false):
				if h.white:
					v = rv.normalized() * speed   # re-emitted outward
					continue
				# Inside (G 15:17: the beam must look right in there): a shot
				# flies on, but every direction now points to the centre, so
				# whatever the aim it curves inward; it ends at the singularity.
				if r < float(h.horizon) * 0.1:
					return [p, v, true, true]
				inside = true
				var outward: Vector3 = rv / r
				var vr := minf(v.dot(outward), 0.0)   # no way outward, ever
				vr = lerpf(vr, -speed, minf(1.0, dt * 1.5 * float(h.horizon) / maxf(r, 1.0)))
				var tang := v - outward * v.dot(outward)
				var tl := sqrt(maxf(speed * speed - vr * vr, 0.0))
				v = outward * vr + (tang.normalized() * tl if tang.length() > 0.001 else Vector3.ZERO)
				if v.length() < 0.001:
					v = -outward * speed
				continue
			if r > float(h.M) * LENS_REACH:
				continue
			var hv: Vector3 = rv.cross(v)
			var h2 := hv.length_squared() / (speed * speed)   # per unit speed: shape only
			var c: float = (hv.normalized()).dot(h.axis) if hv.length() > 0.001 else 0.0
			# Effective mass: the photon sphere sits at 3 M_eff, which is
			# r_pro on the prograde side and r_retro on the retrograde side.
			var m_eff: float = lerpf(float(h.ph_retro), float(h.ph_pro), (c + 1.0) * 0.5) / 3.0
			a += -3.0 * m_eff * h2 * rv / pow(r, 5.0) * speed * speed
			# Frame dragging (gravitomagnetic): a sideways push along the spin.
			var j: float = float(h.chi) * float(h.M) * float(h.M)
			a += (h.axis as Vector3).cross(rv / r) * 2.0 * j / (r * r * r) * speed * speed * 0.5
		v = (v + a * dt).normalized() * speed
		p += v * dt
	return [p, v, false, inside]


## Can the local camera see a shot at `pos`? Not if it is past a black
## hole's horizon and the camera is outside that horizon (nothing gets out).
func shot_visible(pos: Vector3, in_sys := -1) -> bool:
	var cam: Camera3D = galaxy.eye() if is_inside_tree() else null
	for h in holes_cached(galaxy.system_of(pos) if in_sys < 0 else in_sys):
		if h.white or h.get("solid", false):
			continue
		if pos.distance_to(h.pos) < float(h.horizon):
			return cam != null and cam.global_position.distance_to(h.pos) < float(h.horizon) * 1.05
	return true


## Host, every frame, for a ship near a hole: frame dragging in the
## ergosphere; past a black hole's horizon, the fall (see _infall); at a
## white hole's horizon, thrown back out burning. Returns true if handled.
func _step_holes(ship: Node, s: Dictionary, delta: float) -> bool:
	if ship.has_meta("infall"):
		_infall(ship, delta)
		return true
	var falling := false
	for h in holes(s):
		if h.get("solid", false):
			continue   # neutron stars: lensing only; the corona handles the rest
		var rv: Vector3 = ship.global_position - h.pos
		var r := rv.length()
		if r < 1.0:
			continue
		var m: float = h.M
		var hr: float = float(h.horizon)
		if not h.white and r < hr * FREE_FALL_R:
			falling = true
		if r < 4.0 * m and not h.white:
			# Frame dragging (art 19:21): space itself turns, so a ship is
			# pulled toward co-rotation, not flung ever faster.
			var t: Vector3 = (h.axis as Vector3).cross(rv / r)
			if t.length() > 0.01:
				t = t.normalized()
				var want: float = ERGO_CORO * float(h.chi) / 0.7 * minf(1.0, pow(hr / r, 2.0))
				var vt: float = ship.velocity.dot(t)
				ship.velocity += t * (want - vt) * minf(1.0, delta * 0.8)
		if not h.white and r < hr * TIDE_R:
			_tide(ship, rv / r, delta)
		if r < float(h.horizon) + ship.radius * 0.5:
			if h.white:
				# Violent and irregular (vision): a lopsided kick, a tumble,
				# never a clean bounce; matter streams out unevenly.
				var out_dir: Vector3 = (rv / r + Vector3(randf_range(-0.5, 0.5), randf_range(-0.5, 0.5), randf_range(-0.5, 0.5))).normalized()
				if out_dir.dot(rv / r) < 0.3:
					out_dir = (rv / r).lerp(out_dir, 0.5).normalized()
				ship.velocity = out_dir * WHITE_BLAST * randf_range(0.7, 1.6)
				ship.ang_velocity += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 1.2
				ship.global_position = h.pos + rv / r * (float(h.horizon) + ship.radius + 20.0)
				ship.set_meta("last_harm", "was thrown back by the white hole's horizon")
				_hit_facing(ship, h.pos, 3, WHITE_BURN)
				ship._check_destroyed(arena)
				_fx.rpc(3, ship.global_position, Vector3(150.0, 0, 0))
				return true
			_start_infall(ship, h)
			return true
	if falling:
		ship.set_meta("free_fall", true)
	elif ship.has_meta("free_fall"):
		ship.remove_meta("free_fall")
	return false


## Tides stretch a body along the radial line: the nose swings slowly to
## point away from the hole (art 19:21; the shrinking sky stays ahead).
func _tide(ship: Node, out: Vector3, delta: float) -> void:
	var b: Basis = ship.global_basis.orthonormalized()
	var fwd: Vector3 = -b.z
	if fwd.dot(out) > 0.999:
		return
	var axis := fwd.cross(out)
	if axis.length() < 0.001:
		axis = b.y
	var ang: float = minf(fwd.angle_to(out), TIDE_RATE * delta)
	ship.global_basis = Basis(axis.normalized(), ang) * b


## Past the horizon (G: "you enter it like some portal and keep going"):
## nothing ends at once. The ship keeps falling for INFALL_TIME of its own
## time, minus what a fast dive costs; every burn, in ANY direction, only
## shortens it (the longest life inside is a free fall; Lewis & Kwan 2007,
## "No way back"). r shrinks every frame; shots cannot climb out.
func _start_infall(ship: Node, h: Dictionary) -> void:
	var into: float = maxf(0.0, -ship.velocity.dot((ship.global_position - h.pos).normalized()))
	var total: float = INFALL_TIME / (1.0 + into / INFALL_SPEED_REF)
	if "jump_charge" in ship:
		ship.jump_charge = 0.0   # nothing opens in here
	ship.set_meta("infall", {"c": h.pos, "left": total, "total": total, "horizon": h.horizon, "axis": h.axis, "chi": h.chi, "told": 0})
	_fx.rpc(8, ship.global_position, Vector3(ship.ship_id, h.horizon, 0))   # outside: the frozen image
	_fx.rpc(9, h.pos, Vector3(ship.ship_id, total, h.horizon))             # inside: the fall
	arena.log_event("horizon", {"ship": ship.display_name(), "team": ship.team, "seconds": snappedf(total, 0.1)})
	_tell_ship(ship, "EVENT HORIZON", "Past the horizon: every way now leads inward. %d s left. Any burn, in any direction, only shortens it." % int(total))


func _infall(ship: Node, delta: float) -> void:
	var f: Dictionary = ship.get_meta("infall")
	var helm: Dictionary = ship.inputs.get("helm", {})
	var burn: float = clampf((helm.get("move", Vector3.ZERO) as Vector3).length(), 0.0, 1.0)
	f.left -= delta * (1.0 + INFALL_THRUST_COST * burn)
	var rv: Vector3 = ship.global_position - f.c
	var dir: Vector3 = rv.normalized() if rv.length() > 0.01 else Vector3.UP
	# Dragged around with the spin while r shrinks: space itself falls in.
	dir = dir.rotated(f.axis, float(f.chi) * delta * 0.6)
	var r: float = float(f.horizon) * clampf(float(f.left) / float(f.total), 0.0, 1.0)
	ship.global_position = f.c + dir * r
	ship.velocity = -dir * float(f.horizon) / float(f.total)
	_tide(ship, dir, delta)
	if "jump_note" in ship:
		# QA r9x: the HUD line under the ship shows the fall, not the old jump hint.
		ship.jump_note = "PAST THE HORIZON: %d s to the singularity. No way out; burning only shortens it." % maxi(0, ceili(f.left))
	var mark := int(f.left / 5.0)
	if mark != int(f.told) and f.left > 0.0:
		f.told = mark
		_tell_ship(ship, "EVENT HORIZON", "%d s to the singularity%s" % [int(f.left), " (burning shortens it)" if burn > 0.1 else ""])
	ship.set_meta("infall", f)
	if f.left <= 0.0:
		ship.remove_meta("infall")
		_destroy(ship, "was stretched apart at the singularity", "singularity")


func _tell_ship(ship: Node, title: String, text: String) -> void:
	for peer in arena.crew:
		var c = arena.crew[peer]
		if c.get("ship", 0) == ship.ship_id or c.get("walk", 0) == ship.ship_id:
			arena._tile_notice_to(peer, title, text)



# --- Prominences (G 2026-12-10 15:17: sun surfaces must really hurt) -------
# Shared, deterministic data: art's StarActivity draws exactly this list, so
# what burns is what you see. Everything is in star radii around the star
# centre; footpoints are unit vectors in world axes. Same seed + synced clock
# on every peer gives the same loops.

## The loops on star `index` of stars(s) right now:
## [{a, b, height, width, writhe, flow, seed, fate (0 sink, 1 erupt, 2 torn
## spiral), t0, dur, p (0..1 progress), tint_mix (0..0.3 toward pale)}].
static func prominences(s: Dictionary, now: float, index := 0) -> Array:
	var st := Gen.star_of(s)
	if st.kind != "star":
		return []
	var giant: bool = s.type in PROM_GIANTS
	var big := 1.5 if giant else 1.0
	var count := 14 if giant else 9
	var pace := prominence_pace(float(st.r))
	var base: int = hash([int(s.id), str(s.type), index, int(s.offset.x)])
	var out: Array = []
	var rng := RandomNumberGenerator.new()
	for k in count:
		rng.seed = hash([base, k])
		# Vision (far clip): nothing rises, erupts or fades within seconds:
		# a loop's life is at least PROM_MIN_LIFE s (rise >= 10 s, fade >= 9 s).
		var dur := maxf(rng.randf_range(8.0, 22.0) * sqrt(big) / pace, PROM_MIN_LIFE * rng.randf_range(1.0, 1.4))
		var off := rng.randf() * dur
		var n := floori((now + off) / dur)
		rng.seed = hash([base, k, n])
		var a := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1)).normalized()
		var axis := a.cross(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))).normalized()
		var b := a.rotated(axis, rng.randf_range(0.12, 0.38) * big)
		var lp := {"a": a, "b": b, "height": rng.randf_range(0.1, 0.32) * big,
			"width": rng.randf_range(0.025, 0.05) * sqrt(big), "writhe": rng.randf_range(0.5, 2.0),
			"seed": rng.randf() * 40.0, "flow": rng.randf_range(0.6, 1.6) * (1.0 if rng.randf() < 0.5 else -1.0),
			"tint_mix": rng.randf() * 0.3, "fate": 0, "dur": dur, "t0": n * dur - off, "pace": pace}
		if rng.randf() < 0.45:
			lp.fate = 1 if rng.randf() < 0.6 else 2
		lp["p"] = clampf((now - float(lp.t0)) / dur, 0.0, 1.0)
		out.append(lp)
	return out


## How fast a star's loops move: 1 for a small star, slower as it grows
## (a loop kilometres long moves slowly and heavily).
static func prominence_pace(r: float) -> float:
	return clampf(sqrt(PROM_PACE_R / maxf(r, 1.0)), 0.15, 1.0)


## Shader inputs for a loop at its progress: {form, sink, erupt, rain, life}.
static func prominence_state(lp: Dictionary) -> Dictionary:
	var p: float = lp.p
	var form := smoothstep(0.0, 0.25, p)
	var e := 0.0
	var sink := 0.0
	var rain := 0.3 + 1.2 * smoothstep(0.35, 0.85, p)
	var life := smoothstep(0.0, 0.06, p) * (1.0 - smoothstep(0.88, 1.0, p))
	if int(lp.fate) == 0:
		sink = smoothstep(0.7, 1.0, p)
	else:
		form = smoothstep(0.0, 0.2, p)
		e = smoothstep(0.3, 1.0, p)   # erupts over most of the life (>= 35 s), never a snap
		rain = 0.3 + 1.6 * smoothstep(0.5, 0.75, p) * (1.0 - smoothstep(0.85, 1.0, p))
		life = smoothstep(0.0, 0.06, p) * (1.0 - smoothstep(0.78, 1.0, p))
	return {"form": form, "sink": sink, "erupt": e, "rain": rain, "life": life}


## Extra helix turn (rad) a fully kinked rope has made (same 2.5 in prominence.gdshader).
const PROM_KINK_TURN := 2.5


## Centre line of the tube at s (0..1), star radii (prominence.gdshader curve()).
static func prominence_point(lp: Dictionary, ps: Dictionary, sv: float, time: float) -> Vector3:
	time *= float(lp.get("pace", 1.0))   # StarActivity passes now_t = clock * pace
	var a: Vector3 = lp.a
	var b: Vector3 = lp.b
	var mid := (a + b).normalized()
	var fo: float = ps.form
	var A := mid.lerp(a, 0.3 + 0.7 * fo).normalized()
	var B := mid.lerp(b, 0.3 + 0.7 * fo).normalized()
	var base := A.lerp(B, sv).normalized()
	var arch := sin(PI * sv)
	var e: float = ps.erupt
	var chord := (B - A + Vector3(1e-4, 1e-4, 1e-4)).normalized()
	var up := mid
	var side := chord.cross(up).normalized()
	var mode := maxi(int(lp.fate), 1)
	var h: float = float(lp.height) * fo * (1.0 - 0.9 * float(ps.sink))
	var hk := minf(h, PROM_KINK_H)   # the helix stays loop-sized however high the rope swells
	if mode == 1:
		h = lerpf(h, PROM_MAX_REACH * 1.3, e * e)   # swells up to the ceiling, not 11x
	var pt := base * (1.0 + h * pow(maxf(arch, 0.0), 0.75))
	var kink := e if mode == 1 else 0.0
	var ph := sv * TAU * (float(lp.writhe) + 0.75 * kink) + time * 0.4 + PROM_KINK_TURN * kink * kink + float(lp.seed)   # extra turn by eruption stage, never x clock
	pt += (side * cos(ph) + chord * sin(ph) * 0.5) * arch * hk * (0.08 + 0.22 * kink)
	if mode == 2:
		var tail := smoothstep(0.35, 1.0, sv) * e
		var fling := tail * tail   # 0..1; the leg swings out at most ~0.5 rad (vision: no whips)
		var sw := fling * 0.5 + time * 0.02
		var r := up * (1.0 + fling * 0.9) + (side * sin(sw) + chord * (cos(sw) - 1.0)) * fling * 0.6
		pt = pt.lerp(r * pt.length(), clampf(tail * 1.3, 0.0, 1.0))
	return prom_cap(pt)


## Soft ceiling on a loop point's height (shader cap()): calm loops below
## PROM_KNEE are untouched, anything higher eases toward PROM_MAX_REACH and
## never passes it, so an eruption swells and flings but stays inside the
## heat band and its warning (vision 2026-12-16: no whips across the view).
static func prom_cap(pt: Vector3) -> Vector3:
	var x := pt.length() - 1.0
	if x <= PROM_KNEE:
		return pt
	var room := PROM_MAX_REACH - PROM_KNEE
	return pt.normalized() * (1.0 + PROM_KNEE + room * (1.0 - exp(-(x - PROM_KNEE) / room)))


## Core tube radius at s, star radii (shader vertex(), halo off).
static func prominence_width(lp: Dictionary, ps: Dictionary, sv: float) -> float:
	var arch := sin(PI * sv)
	var e: float = ps.erupt
	var swell := 3.5 * e * e * arch if maxi(int(lp.fate), 1) == 1 else 2.5 * e * smoothstep(0.4, 1.0, sv)
	return float(lp.width) * (0.55 + 0.45 * arch + swell) * (0.4 + 0.6 * float(ps.form))


## Host, per ship tick: a ship inside a loop's tube burns (more inside an
## erupting rope, which also throws it outward along the rope's rise).
## v0.15 (G: a Mosquito flew through one and lived): every drawn loop harms,
## however far out it is flung; the test is SWEPT from the ship's last tick
## position so a fast pass cannot slip between ticks; harm reaches the drawn
## glow round the core; the burn is a share of the ship's own HP, so a
## shuttle dies almost at once and a big ship is hurt fast.
func _touch_prominences(ship: Node, s: Dictionary, dt: float) -> void:
	var now := clock()
	var list := stars(s)
	var cur: Vector3 = ship.global_position
	var prev_pos: Vector3 = ship.get_meta("prom_prev", cur)
	if prev_pos.distance_to(cur) > 20000.0:
		prev_pos = cur   # a jump, not a flight
	ship.set_meta("prom_prev", cur)
	for si in list.size():
		var st: Dictionary = list[si][1]
		if st.kind != "star":
			continue
		var c: Vector3 = list[si][0]
		var rr: float = float(st.r)
		var p1: Vector3 = (prev_pos - c) / rr
		var p2: Vector3 = (cur - c) / rr
		var pad: float = ship.radius / rr * 0.5
		# Out of every loop's reach (prom_cap's ceiling and the widest tube): most
		# ships, and the loops need not be worked out for them.
		if _seg_point_dist(p1, p2, Vector3.ZERO) > 1.0 + PROM_MAX_REACH + PROM_WIDEST + pad:
			continue
		for tube in prominence_tubes(s, si, now):
			# Bounding sphere first (centre, radius in star radii).
			if _seg_point_dist(p1, p2, tube.centre) > float(tube.reach) + pad:
				continue
			var pts: Array = tube.pts
			var ws: Array = tube.ws
			var touch := false
			for k in range(1, pts.size()):
				if _seg_seg_dist(p1, p2, pts[k - 1], pts[k]) < float(ws[k]) + pad:
					touch = true
					break
			if not touch:
				continue
			var e: float = tube.erupt
			var total := 0.0
			for m in ship.max_hp:
				total += m
			var small := clampf((ship.types.size() - 10.0) / 150.0, 0.0, 1.0)
			var share: float = lerpf(PROM_KILL_SMALL, PROM_KILL_BIG, small) * (1.0 + e)
			var dps: float = maxf(lerpf(PROM_DPS, PROM_ERUPT_DPS, e), total * share) * float(tube.life)
			# A pass through counts as a moment inside, however fast.
			_heat(ship, c, dps * maxf(dt, PROM_MIN_EXPOSE), 1.0, "was caught in a solar prominence", true, maxi(HEAT_PARTS, ship.types.size()))   # the tube engulfs the whole ship
			ship.set_meta("last_harm", "was caught in a solar prominence")
			if e > 0.05:
				ship.velocity += (tube.mid as Vector3) * PROM_PUSH * e * dt * 4.0
			_tell_ship_once(ship, "prom", "SOLAR PROMINENCE", "You are inside a plasma loop: get out of the tube.")
			break


## The harm shape of every loop of star si right now (cached per clock
## step, shared by all ships): [{pts, ws, centre, reach, erupt, life, mid}]
## in star radii, sampled from the same maths the shader draws.
var _tube_cache := {}
func prominence_tubes(s: Dictionary, si: int, now: float) -> Array:
	var key := "%d:%d" % [int(s.id), si]
	var hit: Array = _tube_cache.get(key, [])
	if not hit.is_empty() and float(hit[0]) == now:
		return hit[1]
	var out: Array = []
	for lp in prominences(s, now, si):
		var ps := prominence_state(lp)
		if float(ps.life) < 0.05:
			continue   # not drawn (faded out)
		var pts: Array = []
		var ws: Array = []
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var wmax := 0.0
		for k in PROM_SAMPLES + 1:
			var sv := float(k) / PROM_SAMPLES
			var q := prominence_point(lp, ps, sv, now)
			var w := prominence_width(lp, ps, sv) * PROM_HARM_W
			pts.append(q)
			ws.append(w)
			lo = lo.min(q)
			hi = hi.max(q)
			wmax = maxf(wmax, w)
		var centre := (lo + hi) * 0.5
		out.append({"pts": pts, "ws": ws, "centre": centre, "reach": (hi - lo).length() * 0.5 + wmax,
			"erupt": float(ps.erupt), "life": clampf(float(ps.life) * 1.5, 0.0, 1.0), "mid": ((lp.a as Vector3) + (lp.b as Vector3)).normalized()})
	_tube_cache[key] = [now, out]
	return out


static func _seg_point_dist(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-12), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Closest distance between segments p1-q1 and p2-q2 (Ericson, RTCD 5.1.9).
static func _seg_seg_dist(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.length_squared()
	var e := d2.length_squared()
	var f := d2.dot(r)
	var sv := 0.0
	var tv := 0.0
	if a <= 1e-12 and e <= 1e-12:
		return p1.distance_to(p2)
	if a <= 1e-12:
		tv = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 1e-12:
			sv = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var den := a * e - b * b
			sv = clampf((b * f - c * e) / den, 0.0, 1.0) if den > 1e-12 else 0.0
			tv = (b * sv + f) / e
			if tv < 0.0:
				tv = 0.0
				sv = clampf(-c / a, 0.0, 1.0)
			elif tv > 1.0:
				tv = 1.0
				sv = clampf((b - c) / a, 0.0, 1.0)
	return (p1 + d1 * sv).distance_to(p2 + d2 * tv)


func _tell_ship_once(ship: Node, key: String, title: String, text: String) -> void:
	var k := "told_" + key
	var now := clock()
	if now - float(ship.get_meta(k, -100.0)) < 20.0:
		return
	ship.set_meta(k, now)
	_tell_ship(ship, title, text)
