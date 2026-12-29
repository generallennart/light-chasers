extends Control
## Nearest big body warning (vision 2026-12-11, space rescale: stars and
## holes now fill the sky, so "how close am I to the thing that kills me"
## must be readable at a glance). One line under the top of the screen:
## the body's kind and name and the distance to the line that matters
## (a star's corona, a hole's horizon, a world's surface). It only shows when
## that line is near or you are closing on it, and it grows more urgent as
## you get closer: CAUTION (yellow, dashed frame) then DANGER (orange, solid
## frame, pulsing, "TURN AWAY"). Shape and words carry it, not colour alone.
## A warning, not a goal: no waypoint, no arrow to follow.

const SHOW_M := 3000.0       # show inside this many metres of the line
const SHOW_S := 30.0         # ... or this many seconds at the closing speed
const CAUTION_M := 1200.0
const CAUTION_S := 15.0
const LAND_S := 10.0         # over a landing site: less than this to the ground is too fast
const LAND_SLOW := 6.0       # m/s that is never too fast there
const DANGER_M := 300.0
const DANGER_S := 6.0
const HOLE_CAUTION := 1.0   # x horizon radius above the horizon (inside 2 horizons)
const HOLE_DANGER := 0.5    # inside 1.5 horizons (photon sphere)
const ST := preload("res://scripts/galaxy/system_types.gd")

var arena: Node
var controller: Node
var _t := 0.0
var _scan := 0.0
var _w := {}          # the current warning (see _pick), or empty
var _prev_d := {}     # body key -> last distance (closing speed)
var _prev_t := 0.0
var _prev_ship := 0
var _prev_sys := -1
var _prev_pos := Vector3.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	_scan -= delta
	if _scan <= 0.0:
		_scan = 0.2
		_w = _pick()
		_ring()
		_fog()
	_clear_way()
	_sweep()
	_warhead()
	WreckWarn.update(arena, arena.ships.get(arena._aboard()) if float(controller.my().get("dead", 0.0)) <= 0.0 else null)
	_shade()
	queue_redraw()


var _rung := false    # the horn has rung for what is ahead, until nothing warns any more
var rings := 0        # guard

## TURN AWAY turns red: the stall horn, once ("do this now or the ship is lost"), for
## those aboard. Again only after it was clear (vision, 29 Dec).
func _ring() -> void:
	var lvl: int = _w.get("level", 0)
	if lvl == 0:
		_rung = false
	elif lvl == 2 and not _rung and float(_w.d) >= 0.0 and not _w.get("land", false) and controller.arena._aboard() != 0 \
			and float(controller.my().get("dead", 0.0)) <= 0.0:
		_rung = true
		rings += 1
		Sfx.alert("alert_end")


func _eye() -> Node:
	var me: Dictionary = controller.my()
	var s = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	if s == null:
		# Watching (dead or spectating): the ship nearest the camera.
		var cam := get_viewport().get_camera_3d()
		var bd := 400.0
		if cam:
			for id in arena.ships:
				var o = arena.ships[id]
				if not Clarity.here(o):
					continue
				var dd: float = cam.global_position.distance_to(o.global_position)
				if o.alive and dd < bd:
					bd = dd
					s = o
	return s


## The most urgent body near you: {kind, name, line, d, close, level, pos}.
func _pick() -> Dictionary:
	if arena == null or controller == null or arena.get("galaxy") == null or arena.galaxy.phenomena == null:
		Clarity.prominence_in = 0.0
		return {}
	var ship = _eye()
	if ship == null or not ship.alive:
		Clarity.prominence_in = 0.0
		return {}
	var g = arena.galaxy
	var pos: Vector3 = ship.global_position
	var si: int = g.system_of(pos)
	if si < 0:
		return {}
	var s: Dictionary = g.system(si)
	var dt := maxf(_t - _prev_t, 0.05)   # game time: closing speed stays right when the frame rate drops
	_prev_t = _t
	# A jump, or another ship: nothing closed in on you. Without this the new
	# system's first world seemed to rush at you, "71.0 km   TURN AWAY".
	if ship.ship_id != _prev_ship or si != _prev_sys or pos.distance_to(_prev_pos) > ship.velocity.length() * dt * 3.0 + 150.0:
		_prev_d = {}
	_prev_ship = ship.ship_id
	_prev_sys = si
	_prev_pos = pos
	var found: Array = []   # [key, kind, name, line word, distance, world pos, deadly]
	var k := 0
	for sp in g.phenomena.stars(s):
		var st: Dictionary = sp[1]
		var c: Vector3 = sp[0]
		var d := pos.distance_to(c)
		match str(st.kind):
			"hole":
				found.append(["h%d" % k, "BLACK HOLE", s.name, "horizon", d - float(st.kill), c, true, float(st.kill)])
			"white_hole":
				found.append(["w%d" % k, "WHITE HOLE", s.name, "edge", d - float(st.kill), c, true])
			"gas":
				found.append(["g%d" % k, "GAS GIANT", s.name, "clouds", d - float(st.r), c, false])
			_:
				# The corona kills; the heat band burns before it.
				found.append(["s%d" % k, "STAR", s.name, "corona", d - float(st.kill), c, true])
				# Plasma loops burn ships inside (G flew into one): warn when one
				# is near you or across your next few seconds of flight.
				if d < float(st.r) * 4.0:
					var pd := _prominence_gap(g, s, k, c, float(st.r), pos, ship.velocity)
					if pd < INF:
						found.append(["pr%d" % k, "SOLAR PROMINENCE · burns ships inside", s.name, "plasma loop", pd, c, true])
		k += 1
	for h in g.phenomena.holes_cached(si):
		var hp: Vector3 = h.pos
		var dup := false
		for e in found:
			if (e[5] as Vector3).distance_to(hp) < 1.0:
				dup = true
		if not dup:
			found.append(["b%d" % k, "BLACK HOLE", "small", "horizon", pos.distance_to(hp) - float(h.horizon), hp, true, float(h.horizon)])
			k += 1
	var letter := 0
	for p in s.planets:
		letter += 1
		var c: Vector3 = s.offset + (p[0] as Vector3)
		var info: Dictionary = ST.PLANETS.get(str(p[3]), {})
		var solid: bool = info.get("solid", true)
		var nm: String = "%s %s" % [s.name, char(96 + mini(letter, 26))]
		found.append(["p%d" % letter, str(info.get("name", "World")).to_upper(), nm, "surface" if solid else "clouds",
			pos.distance_to(c) - float(p[1]), c, solid])
	for w in s.get("wake", []):
		if WakeStar.deadly(w, g.phenomena.clock()):
			found.append(["wake%s" % w.at, "STAR", s.name, "surface", pos.distance_to(s.offset + w.at) - WakeStar.R, s.offset + w.at, true])
	var rock := GiantAsteroid.gap(s, pos - s.offset)
	if rock < INF:
		found.append(["giant", "GIANT ASTEROID", s.name, "surface", rock, s.offset + GiantAsteroid.of(s).pos, true])
	# Cruising (Space held): the cruise already steers round bodies and pulls
	# out of danger, so closing speed alone must not cry wolf (vision r4);
	# only real nearness counts then.
	var cruising: bool = ship.get("cruise") == true
	var best := {}
	var best_score := INF
	var seen := {}
	for e in found:
		var key: String = e[0]
		var d: float = e[4]
		seen[key] = d
		var close := 0.0
		if _prev_d.has(key):
			close = (float(_prev_d[key]) - d) / dt   # m/s toward the line
		var secs := d / close if close > 1.0 and not cruising else INF
		if s.has("chain") and key.begins_with("p") and not _hits(pos, ship.velocity, e[5], d):
			secs = INF   # slung past a world of the chain, not into it (QA: TURN AWAY 19 km off)
		var hole_rs: float = float(e[7]) if e.size() > 7 else 0.0
		if d > SHOW_M and secs > SHOW_S and d > hole_rs * HOLE_CAUTION * 1.5:
			continue
		if not e[6] and d > CAUTION_M:
			continue   # gas: only mention it close by (you can fly in)
		var score := minf(d / CAUTION_M, secs / CAUTION_S)
		if e.size() > 7 and float(e[7]) > 0.0:
			score = minf(score, d / (float(e[7]) * HOLE_CAUTION))
		if score < best_score:
			best_score = score
			var level := 0
			# Holes: the pull grows with the horizon's size, so the bands scale
			# with it too (inside 1.5 horizons, the photon sphere, is DANGER even
			# when parked; inside 2 horizons CAUTION).
			var rs: float = float(e[7]) if e.size() > 7 else 0.0
			if e[6] and (d < DANGER_M or secs < DANGER_S or d < rs * HOLE_DANGER):
				level = 2
			elif d < CAUTION_M or secs < CAUTION_S or d < rs * HOLE_CAUTION:
				level = 1 if e[6] else 0
			# On the way down to a landing site at a fair speed nothing is wrong:
			# name and height, no warning. Too fast it says so, and what to do.
			var land: bool = str(e[3]) == "surface" and LandingSites.over(s, pos - s.offset, e[5] - s.offset)
			if land and d >= 0.0:
				level = 2 if secs < LAND_S and close > LAND_SLOW else 0
			elif level > 0 and str(e[3]) == "surface" and close < LAND_SLOW and _docked():
				level = 0   # an Exchange may stand on a world: who lies at its dock is told nothing of the ground
			best = {"kind": e[1], "name": e[2], "line": e[3], "d": d, "secs": secs, "level": level, "pos": e[5], "deadly": e[6], "land": land}
	_prev_d = seen
	# Art's edge heat shimmer: the nearest prominence's gap right now.
	var pin := 0.0
	for e in found:
		if str(e[1]).begins_with("SOLAR PROMINENCE"):
			pin = maxf(pin, clampf(1.0 - float(e[4]) / Clarity.PROM_NEAR, 0.0, 1.0))
	Clarity.prominence_in = pin
	return best


## Does this course end in a body (its middle, metres to its surface), or close over it?
static func _hits(pos: Vector3, vel: Vector3, c: Vector3, d: float) -> bool:
	var rel := c - pos
	var dir := vel.normalized()
	return rel.dot(dir) > 0.0 and (rel - dir * rel.dot(dir)).length() < (rel.length() - d) * 1.3 + 100.0


## Metres from you (now or over the next 4 s of flight) to the nearest live
## prominence tube of star k; INF when none is near. Same tube as the
## burn check (Phenomena._touch_prominences).
func _prominence_gap(g, s: Dictionary, k: int, c: Vector3, rr: float, pos: Vector3, vel: Vector3) -> float:
	var now: float = g.phenomena.clock()
	var best := INF
	for lp in g.phenomena.prominences(s, now, k):
		var ps: Dictionary = g.phenomena.prominence_state(lp)
		if float(ps.life) < 0.2:
			continue
		var mid: Vector3 = ((lp.a as Vector3) + (lp.b as Vector3)).normalized()
		for ahead in [0.0, 2.0, 4.0]:
			var rel: Vector3 = (pos + vel * ahead - c) / rr
			if rel.normalized().dot(mid) < 0.5:
				continue
			var prev: Vector3 = g.phenomena.prominence_point(lp, ps, 0.0, now)
			for j in range(1, 17):
				var sv := j / 16.0
				var q: Vector3 = g.phenomena.prominence_point(lp, ps, sv, now)
				var w: float = g.phenomena.prominence_width(lp, ps, sv - 1.0 / 32.0)
				var seg := q - prev
				var t := clampf((rel - prev).dot(seg) / maxf(seg.length_squared(), 1e-9), 0.0, 1.0)
				var gap: float = (rel.distance_to(prev + seg * t) - w) * rr
				# A point ahead counts as that close only if you keep flying.
				best = minf(best, maxf(gap, 0.0) if ahead == 0.0 else maxf(gap, 0.0) + ahead * 50.0)
				prev = q
	return best if best < CAUTION_M else INF


static func _dist(m: float) -> String:
	if m < 0.0:
		return "INSIDE"
	return Clarity.metres(m)


## Inside nebula cover: how far you can see (vision: the HUD says why the
## ships and labels past the murk are gone).
var _in_storm := false
var _in_heat := false
## The cloud region your own ship sits in (fight effect line on the plate).
var _region := ""
var _whole_line := ""  # what the whole system does to you (colliding winds, white hole)
var zone_names := {}       # zone -> its plate in a duel (_draw_zone_names)
var _strange_line := "" # in the zone a strange warhead left (StrangeZone)
var _near_line := ""   # a radiation cloud close by while the plate says STAR GLARE
var _string_line := "" # beside a cosmic string: whether it carries you
var _seed_last := false   # its last minute, and your ship has no shield
var _seed_line := ""   # this system turns to strange matter: how long until its wind blows
var _burn_line := ""   # inside a feeding hole's burning disc: its line
## Inside a Wolf-Rayet shell's wind right now (Phenomena.in_shell_wind, the
## host's own check): chevrons beside your ship show which way it shoves you.
var wind_push := false
var _wind_dir := Vector3.ZERO   # world, flat, outward from the star
var _wind_ship: Node = null
var wind_rect := Rect2()        # last drawn cue (guard + shots)
var _region_wind := false   # a Wolf-Rayet's dust shell: its wind pushes you out
var _region_arm := false
var _region_dust_ring := false
var _edge_name := ""
var _edge_what := "star"   # what stands in the middle (Galaxy.middle_word)
var _edge_home := Vector3.ZERO
var _void_line := ""   # starless void: seen by all, or unseen (VoidSight)
var _edge_plane := 0   # past the plane's height: +1 above, -1 below (0 = the rim)
var _plane_near := ""   # plate line as the plane's limit nears (vision 19 Dec)


## One line per cloud region's fight effect: the cloud's world label words
## plus a number where it has one (voice: docs/hud-voice.md,
## numbers from phenomena.gd: ion 20 shield HP/s, dust thrust 0.6 and grit
## above GRIT_SPEED 40 m/s, radiation 10 shield HP/s then crew).
const REGION_LINES := {
	"jet_lobe": PhenomenaArt.JET_LOBE_LINE,
	"boson_cloud": PhenomenaArt.BOSON_CLOUD_LINE,
	"nebula_ion": "ION NEBULA · shields recharge slower",
	"dust": "DUST CLOUD · slows you, grit hurts above %d m/s",
	"ion_storm": "ION STORM · switches parts off",
	"radiation": "RADIATION · drains shields, then hurts crew",
	"strangelet": "STRANGELET CLOUD · drains shields fast, rots what they do not cover",
}


func _fog() -> void:
	Clarity.fog_limit = INF
	Clarity.fog_kind = ""
	var g = arena.get("galaxy") if arena else null
	Clarity.fog_phen = g.phenomena if g != null else null
	_in_storm = false
	_strange_line = ""
	var own = arena.ships.get(int(controller.my().get("ship", 0))) if arena and controller else null
	if own and own.alive and not own.get("stowed"):
		_strange_line = StrangeZone.line_at(own)   # also in a duel, where no galaxy is
	if g == null or g.phenomena == null:
		return
	var ms = arena.ships.get(int(controller.my().get("ship", 0))) if controller else null
	if ms and ms.alive and not g.storm_at(ms.global_position).is_empty():
		_in_storm = true
	# Inside a star's heat band (vision sun-shield r2): the hull burns there
	# and a sun-facing shield holds it; nothing else on screen says so.
	_in_heat = false
	if ms and ms.alive and not ms.get("stowed"):
		var hs: Dictionary = g.system(g.ship_system(ms)) if g.has_method("ship_system") else {}
		if not hs.is_empty():
			for sp in g.phenomena.stars(hs):
				var st: Dictionary = sp[1]
				if str(st.kind) in ["hole", "white_hole", "gas"]:
					continue
				if ms.global_position.distance_to(sp[0]) < float(st.get("heat", 0.0)):
					_in_heat = true
	# Inside a region cloud: its fight effect, from your own ship (the fog
	# line above is about sight, from the camera).
	_region = ""
	_string_line = ""
	_seed_line = ""
	_seed_last = false
	_burn_line = ""
	_whole_line = ""
	_near_line = ""
	if ms and ms.alive and not ms.get("stowed"):
		_region = _region_at(g, ms.global_position, g.ship_system(ms))
		# A feeding hole's burning disc (variety disc group): its world line
		# on the plate while you are in it (one source, belt_line).
		var bs: Dictionary = g.system(g.ship_system(ms))
		var bf: Dictionary = Phenomena.burn_ring_at(bs, ms.global_position - bs.get("offset", Vector3.ZERO))
		if not bf.is_empty():
			_burn_line = PhenomenaArt.belt_line(bf)
		elif Phenomena.giant_rad_at(bs, ms.global_position - bs.get("offset", Vector3.ZERO)) >= 0.0:
			_burn_line = PhenomenaArt.RAD_ZONE_LINE   # the blue giant's zone (same slot: one line per place)
		elif GalaxyGen.strange_wind(bs) > 0.0 and Phenomena.in_strange_wind(bs, ms.global_position - bs.get("offset", Vector3.ZERO)):
			_burn_line = StrangeWarn.wind_line(g.phenomena, ms)
		elif g.phenomena.star_turned(bs):   # by a seed: its wind is everywhere
			_burn_line = StrangeWarn.wind_line(g.phenomena, ms)
		elif g.phenomena.in_radiation_belt(bs, ms.global_position - bs.get("offset", Vector3.ZERO)):
			_burn_line = rad_belt_line(ms)
		elif Phenomena.in_charged_belt(bs, ms.global_position - bs.get("offset", Vector3.ZERO)):
			_burn_line = charged_line(ms)
		elif not MagField.of(bs).is_empty():
			_burn_line = MagField.line(bs, ms.global_position - bs.get("offset", Vector3.ZERO), ms.velocity)
		_seed_line = StrangeWarn.you(g.phenomena, int(bs.id), ms)
		_seed_last = StrangeWarn.last(g.phenomena, int(bs.id), ms)
		_string_line = tow_line(g, ms)
		if _string_line == "":
			_string_line = string_line(g, ms, bs)
		if _string_line == "" and VoidSight.in_ore(g, ms):
			_string_line = PhenomenaArt.ORE_LINE if not VoidSight.cruising(ms) else "%s · you cruise: others see you within %s" % [PhenomenaArt.ORE_NAME, Clarity.metres(VoidSight.CRUISE_SEEN)]
		if _string_line == "":
			_string_line = AshFront.plate(g, ms)
		_whole_line = whole_line(bs, ms.global_position - bs.get("offset", Vector3.ZERO))
		if _burn_line != "" or _region == "radiation":
			_whole_line = ""   # the zone's own line says it
		if _whole_line.begins_with("STAR GLARE"):
			_near_line = rad_near_line(bs, ms.global_position - bs.get("offset", Vector3.ZERO), g.phenomena.clock())
	_void_line = VoidSight.line(g, arena.get("match_rules"), ms) if ms and ms.alive and not ms.get("stowed") else ""
	if ms and ms.alive and not ms.get("stowed") and WakeStar.count_line(g, ms) != "":
		_void_line = WakeStar.count_line(g, ms)   # before who sees you: it will kill
	if _void_line == "" and ms and ms.alive and not ms.get("stowed"):
		_void_line = WakeStar.line(g, ms)
		if _void_line == "":
			_void_line = LightEcho.line(g, arena.get("match_rules"), ms)
		if _void_line == "":
			_void_line = RockRing.line(g, ms)
		if _void_line == "":
			_void_line = SeenWords.line(g, ms)
	wind_push = false
	_wind_ship = null
	if _region == "dust" and _region_wind and ms and ms.alive and not ms.get("stowed"):
		var ws: Dictionary = g.system(g.ship_system(ms))
		var wl: Vector3 = ms.global_position - ws.get("offset", Vector3.ZERO)
		if Phenomena.in_shell_wind(ws, wl) and Vector2(wl.x, wl.z).length() > 1.0:
			wind_push = true
			_wind_dir = Vector3(wl.x, 0.0, wl.z).normalized()
			_wind_ship = ms
	# System edge (galaxy-variety's rule): say so on the plate and point home.
	_edge_name = ""
	_edge_plane = 0
	_plane_near = ""
	if ms and ms.alive and g.has_method("edge_state") and not ms.get("stowed"):
		var e: Array = g.edge_state(ms)
		var sid: int = g.ship_system(ms)
		var plane: bool = e.size() > 2 and e[2]
		if float(e[0]) > g.EDGE_WARN:
			_edge_name = str(g.system(sid).get("name", "the system")).to_upper()
			_edge_home = g.to_world(sid, Vector3.ZERO)
			_edge_what = g.middle_word(sid)
			if plane:
				# The way back is straight down (or up) to the plane, not the star.
				_edge_plane = 1 if (e[1] as Vector3).y > 0.0 else -1
				# Aim at the plane one height ahead along the nose's level
				# heading: a 45 degree dive back, a ring you can fly to.
				var h := absf(_height(g, sid, ms))
				var fwd: Vector3 = -ms.global_basis.z
				fwd.y = 0.0
				fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.ZERO
				_edge_home = ms.global_position + fwd * h
				_edge_home.y = g.to_world(sid, Vector3.ZERO).y
		elif plane and float(e[0]) > g.EDGE_WARN * (NEAR_GATE_SHARE if g.nearest_jump(ms.global_position, sid)[1] < GATE_NEAR else NEAR_SHARE):
			# Nearing it: the height against the limit, before the turn-back line.
			var h := _height(g, sid, ms)
			var lim := plane_limit(g, sid)
			var hs := ("%.1f" % (absf(h) / 1000.0)) if lim >= 1000.0 else str(roundi(absf(h)))
			_plane_near = "PLANE LIMIT · %s of %s %s" % [hs, _dist(lim), "above" if h > 0.0 else "below"]
	# From the camera, like art's fog: what the view can see.
	var cam: Camera3D = Clarity.shot_cam
	if cam == null or not is_instance_valid(cam):
		cam = controller._split._cams[0] if controller._split_on() else get_viewport().get_camera_3d()
	if cam == null:
		return
	var at: Vector3 = cam.global_position
	var sys: int = Clarity.view_sys if Clarity.view_sys >= 0 else g.system_of(at)
	if g.system(sys).has("tangle"):
		Clarity.fog_kind = "TANGLED SPACE"
	else:
		match g.phenomena.nebula_at(at, sys):
			"nebula_dark":
				Clarity.fog_kind = PhenomenaArt.REGION_NAME["nebula_dark"]
			"nebula_emission":
				Clarity.fog_kind = PhenomenaArt.REGION_NAME["nebula_emission"]
		# Inside a Wolf-Rayet shell the dust walls sight too (variety, vision
		# call C: Phenomena.wind_at / WIND_SIGHT feed sight_limit).
		if Clarity.fog_kind == "" and g.phenomena.has_method("wind_at") and g.phenomena.wind_at(at, sys):
			Clarity.fog_kind = "STELLAR WIND"
		if Clarity.fog_kind == "" and g.phenomena.has_method("soot_at") and g.phenomena.soot_at(at, sys):
			Clarity.fog_kind = "SOOT"
		# A wide binary's gas is its two discs: the plate says what the labels say.
		if Clarity.fog_kind == PhenomenaArt.REGION_NAME["nebula_emission"] and g.system(sys).has("twin"):
			Clarity.fog_kind = PhenomenaArt.TWIN_WORD
	if Clarity.fog_kind != "":
		Clarity.fog_limit = g.phenomena.sight_limit(at, sys)
	# No ship of your own (dead, spectating): the region where the view is.
	if _region == "" and not (ms and ms.alive):
		_region = _region_at(g, at, sys)


## By the Dyson plate that still works, or in a comet's tail.
static func plate_line(g, ship: Node, s: Dictionary) -> String:
	var local: Vector3 = ship.global_position - s.get("offset", Vector3.ZERO)
	var n := Phenomena.plate_near(s, local)
	if not n.is_empty():
		if not n.on:
			return "DYSON PLATE · come within %s: it fills your batteries" % Clarity.metres(Phenomena.PLATE_REACH)
		var full: float = Supply.charged(ship)
		return "DYSON PLATE · batteries full" if full > 0.995 else "DYSON PLATE · fills your batteries, %d %%" % floori(full * 100.0)
	var held := Phenomena.lens_held(ship, s, local, g.phenomena.clock())
	if held > Phenomena.LENS_OPEN:
		return "DARK MATTER LENS · you see every ship here no cloud hides, and every team sees you"
	if held > 0.0:
		return "DARK MATTER LENS · hold still: the view opens in %d s" % ceili(Phenomena.LENS_OPEN - held)
	if held == 0.0:
		return "DARK MATTER LENS · hold still here (under %d m/s) to see across the system" % int(Phenomena.LENS_STILL)
	if Phenomena.in_comet_tail(s, local, g.phenomena.clock()):
		return "COMET TAIL · others see you only within %s" % Clarity.metres(Phenomena.COMET_SIGHT)
	return ""


## By a rogue planet: hidden, carried, and where to.
static func rogue_line(g, ship: Node, s: Dictionary) -> String:
	var f := Phenomena.rogue_near(s, ship.global_position - s.get("offset", Vector3.ZERO), g.phenomena.clock())
	if f.is_empty():
		return plate_line(g, ship, s)
	var line := "ROGUE PLANET · carries you, others see you only within %s" % Clarity.metres(g.phenomena.sight_limit(ship.global_position, g.ship_system(ship)))
	var nx := Phenomena.rogue_next(s, f, g.phenomena.clock())
	if nx.is_empty():
		return line + " · lets you go at the rim"
	var left := int(nx[1])
	return line + " · passes the gate to %s in %s" % [g.system(int(nx[0])).name, "%d min" % ceili(left / 60.0) if left >= 60 else "%d s" % left]


static func _keep_held() -> String:
	return "keep [%s] held through the tails" % Keybinds.label("cruise").to_upper()


## Round a wandering black hole: what a pass here gives, and how long it lasts.
static func sling_line(g, ship: Node, s: Dictionary) -> String:
	var sl: Array = g.phenomena.sling(ship)
	var worlds: int = g.phenomena.chain_run(ship)
	if worlds > 0:
		if worlds < GalaxyGen.CHAIN_WORLDS and s.has("chain"):
			# Once, at the first: who lets go at a tail loses all of it (QA + vision, 29 Dec).
			return "SLING · world %d, %.1fx faster for %d s, %s" % [worlds, sl[0], ceili(float(sl[1])), _keep_held() if worlds == 1 else "the next tail adds more"]
		return "SLING · world %d, %.1fx faster for %d s" % [worlds, sl[0], ceili(float(sl[1]))]
	if float(sl[1]) > 0.0:
		return "SLING · %.1fx faster for %d s" % [sl[0], ceili(float(sl[1]))]
	var n := Phenomena.hole_near(s, ship.global_position - s.get("offset", Vector3.ZERO), g.phenomena.clock())
	if n.is_empty():
		var tail := Phenomena.tail_near(s, ship.global_position - s.get("offset", Vector3.ZERO), g.phenomena.clock())
		if not tail.is_empty():
			return "%s · others see you only within %s, %s" % ["BY A WORLD" if tail.world else "WORLD'S TAIL", _dist(Phenomena.TAIL_SIGHT), _keep_held()]
		return rogue_line(g, ship, s)
	if not ship.get("cruise"):
		return "BLACK HOLE · pulls you in, cruise past it to be slung"
	return "BLACK HOLE · this close it slings you %.1fx faster" % Phenomena.sling_gain(n.k)


## An antimatter trap on your own tractor beam: what it is good for.
static func tow_line(g, ship: Node) -> String:
	var on := str(ship.get("tractor_on"))
	if not on.begins_with("trap:"):
		return ""
	var k := on.trim_prefix("trap:")
	var traps: Traps = g.phenomena.traps
	if traps.left(k) <= 0:
		return "EMPTY TRAP · on your tractor beam, harmless"
	return "ANTIMATTER TRAP · on your tractor beam, a shot at it blasts all within %s" % Clarity.metres(float(traps.feature(k).blast))


## Beside a cosmic string: does it carry you, and when does it stop.
static func string_line(g, ship: Node, s: Dictionary) -> String:
	var ride: Dictionary = g.phenomena.riding(ship)
	if not ride.is_empty():
		if float(ride.left) < ship.velocity.length() * 5.0:
			return "COSMIC STRING · ends in %d km" % maxi(1, roundi(float(ride.left) / 1000.0))
		return "COSMIC STRING · carries you, %.1fx faster" % Phenomena.STRING_RIDE
	if Phenomena.string_near(s, ship.global_position - s.get("offset", Vector3.ZERO)).is_empty():
		return sling_line(g, ship, s)
	return "COSMIC STRING · cruise along it: %.1fx faster" % Phenomena.STRING_RIDE


## The world label plus the number it is about: how much shield is left.
static func rad_belt_line(ship: Node) -> String:
	if ship.shield_max <= 0.0 or ship.shield_hp <= 0.0:
		return PhenomenaArt.RAD_BELT_LINE.replace("drains shields, then hurts crew", "no shields, it hurts your crew")
	return PhenomenaArt.RAD_BELT_LINE.replace("drains shields", "drains shields (%d %% left)" % ceili(100.0 * ship.shield_hp / ship.shield_max))


## The charged belt: what it gives first, what it takes after.
static func charged_line(ship: Node) -> String:
	var fill := "no batteries to fill"
	var full := Supply.charged(ship)
	if Supply.has_batteries(ship):
		fill = "fills batteries, %d %%" % floori(full * 100.0)
		if full > 0.995:
			fill = "batteries full"
		elif Phenomena.charge_wait(ship) > 0.0:
			fill = "fills no batteries in a fight (%d s)" % ceili(Phenomena.charge_wait(ship))
	return "CHARGED BELT · %s, drains shields" % fill


## From this share of the plane's limit the plate shows the height against it.
const NEAR_SHARE := 0.75
## Gates lie 3 to 5 degrees off the plane: who flies to one is where he should be,
## no word of the limit before this share of it (vision, 28 Dec).
const NEAR_GATE_SHARE := 0.9
const GATE_NEAR := 3000.0


## Height above (+) or below (-) the system's plane.
static func _height(g, sid: int, ship: Node) -> float:
	return (ship.global_position - g.system(sid).get("offset", Vector3.ZERO)).y


## How far above or below the plane the turn-back line starts (Galaxy.edge_at:
## the plane's k reaches EDGE_WARN at PLANE_H system radii). One source.
static func plane_limit(g, sid: int) -> float:
	return GalaxyGen.radius_of(g.system(sid)) * g.PLANE_H


func _region_at(g, pos: Vector3, sys: int) -> String:
	var rs: Dictionary = g.system(sys)
	var local: Vector3 = pos - rs.get("offset", Vector3.ZERO)
	for f in rs.get("features", []):
		if REGION_LINES.has(str(f.kind)) and CloudShape.inside(f, local - GalaxyGen.feature_pos(f, g.phenomena.clock())):
			_region_arm = f.has("arm")
			_region_dust_ring = _region_arm and f.arm.has("ring")
			_region_wind = PhenomenaArt.region_name(str(f.kind), str(rs.get("type", "")), f.get("shell", false)) == "STELLAR WIND"
			return str(f.kind)
	_region_wind = false
	return ""


## Past the edge warning: the way back. A ring on the star when it is in
## view, else an arrow on the screen edge toward it (vision: no turning blind).
func _draw_home() -> void:
	Clarity.way_home = ""
	if _edge_name == "" or Clarity.map_open or Clarity.walking or SweepWarn.active or shade_rect.has_area():
		return
	if _edge_plane != 0:
		_way_mark(_edge_home, "PLANE · the way back")
		return
	Clarity.way_home = _edge_what.to_upper()
	_way_mark(_edge_home, Clarity.way_home + " · the way back" + Clarity.way_home_fx)


## The pilot's own ship while CLEAR WAY may show: at the helm, alive, not in
## a fight.
func _clear_way() -> void:
	var me: Dictionary = controller.my()
	var s = arena.ships.get(me.get("ship", 0))
	if s == null or not s.alive or me.get("seat", "") != "helm" or float(me.get("dead", 0.0)) > 0.0 or ShipSystems.in_fight(s, arena):
		ClearWay.clear()
		return
	var mr = arena.get("match_rules")
	ClearWay.update(arena, s, mr.get("_hud") if mr else null)


## A beam that sweeps the system (sweep_warn.gd): warned at the helm, in a
## fight too (it does not wait).
func _sweep() -> void:
	var me: Dictionary = controller.my()
	var s = arena.ships.get(me.get("ship", 0))
	if s == null or not s.alive or me.get("seat", "") != "helm" or float(me.get("dead", 0.0)) > 0.0:
		SweepWarn.clear()
		return
	SweepWarn.update(arena.get("galaxy"), s)


## A blast from the star is coming (shade_way.gd): the plate line for all
## aboard, the arrow at the helm, in a fight too.
func _shade() -> void:
	var me: Dictionary = controller.my()
	var s = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	if s == null or float(me.get("dead", 0.0)) > 0.0:
		ShadeWay.clear()
		return
	ShadeWay.at_helm = controller.my().get("seat", "") == "helm"
	ShadeWay.update(arena.get("galaxy"), s)


var shade_rect := Rect2()   # last drawn piece (guards)
func _draw_shade() -> void:
	shade_rect = Rect2()
	if not ShadeWay.arrow or ShadeWay.safe or Clarity.map_open or Clarity.walking or SweepWarn.active or WarheadWarn.active or controller.my().get("seat", "") != "helm":
		return
	shade_rect = _way_mark(ShadeWay.point, ShadeWay.plate(), true, true)


## The antimatter warhead meant for your ship, for everybody in a seat aboard.
func _warhead() -> void:
	var s = arena.ships.get(controller.my().get("ship", 0), arena.ships.get(controller.my().get("walk", 0)))
	WarheadWarn.update(arena, s)


var warhead_rect := Rect2()   # last drawn piece (guards)
func _draw_warhead() -> void:
	warhead_rect = Rect2()
	if not WarheadWarn.active or SweepWarn.active or Clarity.map_open or Clarity.walking or controller.my().get("seat", "") == "":
		return
	# "[MOUSE]  turn your nose to the mark": then the one mark is where the nose must point;
	# the warhead has its own light and line.
	if WarheadWarn.plan.has("nose") and not WarheadWarn.keeps:   # judged until KEEP comes, then it stays
		var cam: Camera3D = controller._split._cams[0] if controller._split_on() else get_viewport().get_camera_3d()
		var to: Vector3 = cam.global_position + (WarheadWarn.plan.nose as Vector3) * 2000.0
		WarheadWarn.nose_seen = not cam.is_position_behind(to) and Rect2(Vector2.ZERO, size).grow(-40.0).has_point(cam.unproject_position(to))
	if WarheadWarn.plan.has("nose") and controller.my().get("seat", "") == "helm" and int(controller.my().get("walk", 0)) == 0:
		var s = arena.ships.get(controller.my().get("ship", 0))
		if s != null:
			warhead_rect = _way_mark(s.global_position + (WarheadWarn.plan.nose as Vector3) * 2000.0, WarheadWarn.nose_plate(), true, true, WarheadWarn.COL)
			return
	# Open doors in view need no ring: their light and the way are the sign.
	warhead_rect = _way_mark(WarheadWarn.point, WarheadWarn.plate(), true, true, WarheadWarn.COL, WarheadWarn.doors)


var sweep_rect := Rect2()   # last drawn piece (guards)
func _draw_sweep() -> void:
	sweep_rect = Rect2()
	if SweepWarn.active and not Clarity.map_open and not Clarity.walking:
		sweep_rect = _way_mark(SweepWarn.point, SweepWarn.plate(), true, Clarity.fight_now)


## CLEAR WAY: the way round what holds the cruise (see clear_way.gd).
var clear_rect := Rect2()   # last drawn piece (guards)
func _draw_clear() -> void:
	clear_rect = Rect2()
	if not ClearWay.active or Clarity.map_open or Clarity.walking or _edge_name != "" or SweepWarn.active or WarheadWarn.active or ShadeWay.active:
		return
	# Straight up or down is a turn nobody expects: its arrow stands by your ship (vision, 29 Dec).
	clear_rect = _way_mark(ClearWay.point, ClearWay.plate(), true, false, ClearWay.COL, false, not ClearWay._over.is_empty())


## A way mark: a ring on the spot in view, else an arrow on the screen edge
## toward it, its words on a plate. off_goal: keep 8 px off the main goal's
## piece (HUD's rule: the goal has priority), sliding to the centre side.
## off_marks: also off everything a fight draws (target name, bracket,
## INCOMING); a ring that would sit on one gives way to its words beside it.
const GOAL_GAP := 8.0
var _way_own := Rect2()     # the words' plate last frame
var _way_txt := ""          # guard: the words
var way_at := Vector2.ZERO
var way_dir := Vector2.ZERO    # guard: where the edge arrow points, ZERO = a ring or words
var _way_far := Vector2.ZERO   # the arrow's place off the edge, and when it stood there
var _way_far_frame := -10
func _way_mark(at: Vector3, txt: String, off_goal := false, off_marks := false, col := Color("f0c080"), edge_only := false, close := false) -> Rect2:
	var goal := Rect2()
	if off_goal and Engine.get_process_frames() - Clarity.goal_rect_frame <= 2:
		goal = Clarity.goal_rect.grow(GOAL_GAP)
	var cam: Camera3D = controller._split._cams[0] if controller._split_on() else get_viewport().get_camera_3d()
	if cam == null:
		return Rect2()
	var f := ThemeDB.fallback_font
	way_dir = Vector2.ZERO
	var area := Rect2(Vector2.ZERO, size).grow(-60.0)
	var behind := cam.is_position_behind(at)
	var p := cam.unproject_position(at)
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var tp: Vector2
	var mark := Rect2()
	# A spot behind a HUD block (the gun bar, a card) gets the arrow instead.
	var spot := Rect2(p - Vector2(20, 20), Vector2(40, 40))
	var own := Clarity.own_ship_rect
	var war := col == WarheadWarn.COL   # it comes to you: never "ahead"
	var ahead := txt if war else txt + " · ahead"
	var aw := f.get_string_size(ahead, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	if not behind and own.has_area() and own.intersects(spot) and _beside_ship(p, own, aw, off_marks):
		# Straight ahead, behind your own ship on the screen: only the words,
		# beside the hull (vision 23 Dec). No arrow: it would point at the ship
		# and read as "turn".
		txt = ahead
		tw = aw
		tp = _beside
	elif not behind and area.has_point(p) and not _covered(spot.grow(-14.0) if col == WarheadWarn.COL else spot):   # it moves: a ring half on a plate beats an arrow
		if edge_only:
			return Rect2()
		if not off_marks or not Clarity.under_marks(Rect2(p - Vector2(20, 20), Vector2(40, 40)), _way_own):
			draw_arc(p, 18.0, 0, TAU, 28, Color(0, 0, 0, 0.8), 5.0)
			draw_arc(p, 18.0, 0, TAU, 28, col, 2.0)
			Clarity.way_ring = spot
			Clarity.way_ring_frame = Engine.get_process_frames()
		tp = p + Vector2(-tw * 0.5, 40.0)
		mark = Rect2(p - Vector2(20, 20), Vector2(40, 40))
		if goal.has_area() and goal.intersects(Rect2(tp + Vector2(-6, -16), Vector2(tw + 12, 22))):
			# Words above the ring, or past the goal's piece on the centre side.
			tp.y = p.y - 28.0
			if goal.intersects(Rect2(tp + Vector2(-6, -16), Vector2(tw + 12, 22))):
				tp.y = p.y + 40.0
				tp.x = goal.end.x + 6.0 if p.x < size.x * 0.5 else goal.position.x - tw - 6.0
		# Off the pilot's stick ring, like every world label: beside it, or
		# under it when the spot itself is inside.
		var sr := Clarity.stick_ring.grow(8.0)
		if Engine.get_process_frames() - Clarity.stick_ring_frame <= 2 and sr.intersects(Rect2(tp + Vector2(-6, -16), Vector2(tw + 12, 22))):
			if sr.has_point(p):
				tp.y = sr.end.y + 18.0
			elif p.x < sr.get_center().x:
				tp.x = sr.position.x - tw - 8.0
			else:
				tp.x = sr.end.x + 8.0
		tp = _words_clear(tp, tw, p, off_marks)
	else:
		var local: Vector3 = cam.global_transform.affine_inverse() * at
		var dir := Vector2(local.x, -local.y)
		if dir.length() < 0.001:
			dir = Vector2(0, 1)
		dir = dir.normalized()
		way_dir = dir
		var c := area.get_center()
		var tx: float = (area.size.x * 0.5) / maxf(absf(dir.x), 0.001)
		var ty: float = (area.size.y * 0.5) / maxf(absf(dir.y), 0.001)
		var reach := minf(tx, ty)
		var e := c + dir * reach
		# Clear of the HUD (key rows, cards) and your own hull (vision rule:
		# no overlaps): slide along the screen edge first, keeping the
		# arrow's direction, then step in a little.
		var side0 := dir.orthogonal()
		var tries: Array = [0.0]
		var step := 55.0
		if goal.has_area():
			# Same edge as the goal: slide toward the middle of the screen.
			step = 24.0
			if (goal.get_center() - c).dot(side0) > 0.0:
				side0 = -side0
		for k in range(1, 12 if step > 30.0 else 26):
			tries.append(k * step)
			tries.append(-k * step)
		# In view but behind the plate at NOW: an arrow from below or above it, at
		# what flies behind it. "Up" from the middle would point past it.
		var hides := Clarity.incoming_now
		var over := Vector2.INF
		if war and not behind and hides.has_area() and hides.grow(14.0).has_point(p):
			for way: Vector2 in ([Vector2.UP, Vector2.DOWN] if p.y > hides.get_center().y else [Vector2.DOWN, Vector2.UP]):
				var cand := Vector2(p.x, hides.end.y + 18.0 if way == Vector2.UP else hides.position.y - 18.0)
				var two := _arrow_rects(cand, way, tw)
				if not two.any(func(q): return _covered(q) or q.intersects(own) or Clarity.under_marks(q, _way_own)):
					over = cand
					dir = way
					way_dir = way
					break
		var free := func(cand: Vector2) -> bool:
			if cand == over:
				return true
			var two := _arrow_rects(cand, dir, tw)
			var lr: Rect2 = two[0]
			var ar: Rect2 = two[1]
			if not Rect2(Vector2.ZERO, size).grow(-8.0).encloses(lr) or _covered(lr) or _covered(ar) or lr.intersects(Clarity.own_ship_rect) or ar.intersects(Clarity.own_ship_rect):
				return false
			if off_marks and (Clarity.under_marks(lr, _way_own) or Clarity.under_marks(ar, _way_own)):
				return false
			return not (goal.has_area() and (goal.intersects(lr) or goal.intersects(ar)))
		# A place found by looking everywhere (below) is kept while it is free.
		var kept: bool = over == Vector2.INF and Engine.get_process_frames() - _way_far_frame <= 2 and free.call(_way_far)
		var placed := kept or over != Vector2.INF
		if over != Vector2.INF:
			e = over
		if kept:
			e = _way_far
			_way_far_frame = Engine.get_process_frames()
		for inset in ([] if placed else ([reach - 230.0, reach - 180.0] if close else []) + [0.0, 40.0, 80.0]):
			for sl in tries:
				var cand: Vector2 = c + dir * (reach - inset) + side0 * float(sl)
				if not area.grow(1.0).has_point(cand):
					continue
				if not free.call(cand):
					continue
				e = cand
				placed = true
				break
			if placed:
				break
		if not placed:
			# Nothing along the edge (the globe fills that corner in a fight): the
			# nearest free place anywhere, never on top of the globe.
			var spots: Array[Vector2] = []
			for gx in range(int(area.position.x), int(area.end.x), 30):
				for gy in range(int(area.position.y), int(area.end.y), 30):
					spots.append(Vector2(gx, gy))
			spots.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(e) < b.distance_squared_to(e))
			for cand: Vector2 in spots:
				if free.call(cand):
					e = cand
					_way_far = cand
					_way_far_frame = Engine.get_process_frames()
					break
		way_at = e
		var side := dir.orthogonal()
		# A real arrow (shaft + narrow head) so its direction reads at a
		# glance; a squat triangle reads as "up" whatever way it points.
		var tail := e - dir * 30.0
		draw_line(tail, e - dir * 6.0, Color(0, 0, 0, 0.85), 8.0)
		draw_line(tail, e - dir * 6.0, col, 4.0)
		var tri := PackedVector2Array([e + dir * 14.0, e - dir * 10.0 + side * 10.0, e - dir * 10.0 - side * 10.0])
		draw_colored_polygon(tri, col)
		tri.append(tri[0])
		draw_polyline(tri, Color(0, 0, 0, 0.85), 2.0)
		e = tail
		# Label sits just inside the arrow, its near edge just behind the shaft.
		var half := absf(dir.x) * (tw * 0.5 + 6.0) + absf(dir.y) * 11.0
		var lc := e - dir * (8.0 + half)
		tp = lc + Vector2(-tw * 0.5, 5.0)
		mark = Rect2(e, Vector2.ZERO).expand(e + dir * 44.0).grow(10.0)
	tp.x = clampf(tp.x, 8.0, size.x - tw - 8.0)
	var r := Rect2(tp + Vector2(-6, -16), Vector2(tw + 12, 22))
	draw_rect(r, Color(0, 0, 0, 0.7))
	draw_rect(r, Color(col, 0.55), false, 1.0)
	draw_string(f, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE if war else col)
	Clarity.add_mark(r)
	_way_own = r
	_way_txt = txt
	return r.merge(mark) if mark.has_area() else r


## An edge arrow with its tip at `at`: [its words' plate, the arrow].
static func _arrow_rects(at: Vector2, dir: Vector2, tw: float) -> Array[Rect2]:
	var c := at - dir * (38.0 + absf(dir.x) * (tw * 0.5 + 6.0) + absf(dir.y) * 11.0)
	return [Rect2(c + Vector2(-tw * 0.5 - 6.0, -11.0), Vector2(tw + 12.0, 22.0)),
		Rect2(at - Vector2(16, 16), Vector2(32, 32)).merge(Rect2(at - dir * 30.0 - Vector2(6, 6), Vector2(12, 12)))]


var _beside := Vector2.ZERO   # where _beside_ship puts the words (baseline)

## A free place beside your ship for the words of a way mark whose spot lies
## behind it: the nearer side first, then the other, then above. False if none.
func _beside_ship(p: Vector2, own: Rect2, tw: float, off_marks: bool) -> bool:
	var keep := own
	if Engine.get_process_frames() - Clarity.stick_ring_frame <= 2 and Clarity.stick_ring.intersects(own.grow(8.0)):
		keep = own.merge(Clarity.stick_ring)
	var y := clampf(p.y, own.position.y + 12.0, own.end.y - 12.0)
	var left := Vector2(keep.position.x - tw - 20.0, y + 5.0)
	var right := Vector2(keep.end.x + 20.0, y + 5.0)
	var above := Vector2(own.get_center().x - tw * 0.5, keep.position.y - 14.0)
	for c: Vector2 in ([left, right, above] if p.x < own.get_center().x else [right, left, above]):
		var r := Rect2(c + Vector2(-6, -16), Vector2(tw + 12.0, 22.0))
		if Rect2(Vector2.ZERO, size).grow(-8.0).encloses(r) and not _covered(r) and not (off_marks and Clarity.under_marks(r, _way_own)):
			_beside = c
			return true
	return false


## The place for a way mark's words nearest to `tp` that is clear of the HUD
## blocks, of the ring itself and (off_marks) of the fight's marks (baseline point in and out).
func _words_clear(tp: Vector2, tw: float, p: Vector2, off_marks := false) -> Vector2:
	# The stick ring too: stepping off the travel row put the words back on it.
	var ring := Clarity.stick_ring.grow(4.0) if Engine.get_process_frames() - Clarity.stick_ring_frame <= 2 else Rect2()
	for step in 14:
		for d: Vector2 in ([Vector2.ZERO] if step == 0 else [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0), Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]):
			var q := tp + d * Vector2(28.0, 22.0) * step
			var r := Rect2(q + Vector2(-6, -16), Vector2(tw + 12, 22))
			if off_marks and Clarity.target_label_on() and Clarity.target_label_rect.grow_individual(48.0, 0.0, 48.0, 0.0).intersects(r):
				continue   # beside the target's name it reads as one line with it (vision, 24 Dec)
			if Rect2(Vector2.ZERO, size).grow(-8.0).encloses(r) and not r.grow(1.0).intersects(Rect2(p - Vector2(20, 20), Vector2(40, 40))) and not (off_marks and Clarity.under_marks(r, _way_own)) and not _covered(r) and not r.intersects(Clarity.own_ship_rect) \
					and not (ring.has_area() and ring.intersects(r)):
				return q
	return tp


## A way mark tells of a danger: neither a panel nor the target window may cut it.
static func _covered(r: Rect2) -> bool:
	return Clarity.under_hud(r) or Clarity.card_windows.any(func(w: Rect2) -> bool: return w.intersects(r))


## The stellar wind's push, on your ship (variety: inside a Wolf-Rayet shell
## the ship is shoved straight out from the star). Three chevrons step out
## from your hull the way it shoves you, with WIND on a plate at their tip;
## they creep outward slowly (no blinking). Seen end-on (the push points at
## or away from the camera) the plate alone says it, under the ship.
const WIND_COL := Color(0.86, 0.93, 1.0, 0.9)


## What acts on you anywhere (or in a wide reach) in this kind of system and
## has no region to name it: a colliding-wind binary, a hot star's radiation near
## it, a white hole's push (Phenomena; plan unnamed-hazards).
static func whole_line(s: Dictionary, local: Vector3) -> String:
	var t := str(s.get("type", ""))
	var fx: Array = SystemTypes.T.get(t, {}).get("effects", [])
	if "hot_radiation" in fx:
		return REGION_LINES.radiation
	if "radiation" in fx and not GalaxyGen.GIANT_RAD.has(t) and local.length() < Phenomena.RADIATION_RANGE * Space.of(t):
		return "STAR GLARE · drains shields, never hurts crew"
	if "push" in fx:
		return "WHITE HOLE · pushes you outward"
	return ""


## In a hot star's glare the plate says "never hurts crew", and a radiation
## cloud right beside you does (vision 23 Dec): from RAD_NEAR on, both lines.
const RAD_NEAR := 1000.0
static func rad_near_line(s: Dictionary, local: Vector3, now: float) -> String:
	var best := INF
	for f in s.get("features", []):
		if str(f.kind) == "radiation":
			best = minf(best, cloud_gap(f, local - GalaxyGen.feature_pos(f, now)))
	return "" if best > RAD_NEAR else "RADIATION NEAR · %d m away, hurts crew inside" % (ceili(best / 10.0) * 10)


## Metres from rel to cloud f on the straight way to its middle; INF past RAD_NEAR.
static func cloud_gap(f: Dictionary, rel: Vector3) -> float:
	if rel.length() > float(f.radius) + RAD_NEAR:
		return INF
	var d := maxf(rel.length() - float(f.radius), 0.0)
	while d <= RAD_NEAR:
		if CloudShape.inside(f, rel - rel.limit_length(d)):
			return d
		d += 20.0
	return INF


## A duel has no galaxy to place world labels: the name of a strange warhead's
## zone (StrangeZone) stands over it here, on the same plate as theirs.
func _draw_zone_names() -> void:
	var before := zone_names   # its own mark of the last frame does not push it away
	zone_names = {}
	if Clarity.view_sys >= 0 or Clarity.map_open or Clarity.walking or controller == null:
		return
	var own = arena.ships.get(int(controller.my().get("ship", 0)))
	var cam: Camera3D = controller._split._cams[0] if controller._split_on() else get_viewport().get_camera_3d()
	if own == null or cam == null:
		return
	for z: StrangeZone in StrangeZone.near(own, StrangeZone.NEAR):
		var top := z.label.global_position
		if z.global_position.distance_to(own.global_position) <= z.radius or cam.is_position_behind(top) or cam.is_position_behind(z.global_position):
			continue   # inside: the YOU plate says it
		var f := ThemeDB.fallback_font
		var txt := z.world_line()
		var sz := Vector2(f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 12.0, 22.0)
		var dot := cam.unproject_position(z.global_position)
		var p := cam.unproject_position(top)
		if not Rect2(Vector2.ZERO, size).has_point(p):
			continue
		var steps: Array = []
		for k in range(-3, 7):
			for fx in [0.0, 0.25, -0.25, 0.5, -0.5]:
				steps.append(Vector2(sz.x * fx, -26.0 * k))
		steps.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length() < b.length())
		for dv: Vector2 in steps:
			var r := Rect2(p - sz * 0.5 + dv, sz)
			r.position.x = clampf(r.position.x, 6.0, size.x - sz.x - 6.0)
			if not Rect2(Vector2.ZERO, size).grow(-4.0).encloses(r) or Clarity.under_hud(r.grow(4.0)) or r.grow(6.0).has_point(dot) \
					or (Clarity.under_marks(r) and (before.get(z, Rect2()) as Rect2).position.distance_to(r.position) > 12.0) \
					or Clarity.own_ship_rect.intersects(r) or (Engine.get_process_frames() - Clarity.stick_ring_frame <= 2 and Clarity.stick_ring.grow(6.0).intersects(r)):
				continue
			var tip := Vector2(clampf(dot.x, r.position.x, r.end.x), r.end.y if dot.y > r.end.y else r.position.y)
			if not Clarity.under_hud(Rect2(dot, Vector2.ZERO).expand(tip).grow(2.0)):
				draw_line(tip, dot, Color(0, 0, 0, 0.7), 3.0)
				draw_line(tip, dot, Color(z.label.modulate, 0.6), 1.2)
				draw_circle(dot, 4.5, Color(0, 0, 0, 0.8))
				draw_circle(dot, 2.8, z.label.modulate)
			draw_rect(r, Color(0, 0, 0, 0.82))   # the zone's bright net lies behind it
			draw_rect(r, Color(z.label.modulate, 0.4), false, 1.0)
			draw_string(f, r.position + Vector2(6.0, 16.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, z.label.modulate)
			Clarity.add_mark(r)
			zone_names[z] = r
			break


func _draw_wind() -> void:
	wind_rect = Rect2()
	if not wind_push or _wind_ship == null or not is_instance_valid(_wind_ship) or Clarity.map_open or Clarity.walking:
		return
	if float(controller.my().get("dead", 0.0)) > 0.0:
		return
	var cam: Camera3D = controller._split._cams[0] if controller._split_on() else get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(_wind_ship.global_position):
		return
	var p0 := cam.unproject_position(_wind_ship.global_position)
	var reach := 40.0
	var p1 := cam.unproject_position(_wind_ship.global_position + _wind_dir * reach) if not cam.is_position_behind(_wind_ship.global_position + _wind_dir * reach) else p0
	var d := p1 - p0
	var f := ThemeDB.fallback_font
	var txt := "WIND"
	var hull: Rect2 = Clarity.own_ship_rect
	if hull.size == Vector2.ZERO:
		hull = Rect2(p0 - Vector2(40, 40), Vector2(80, 80))
	if d.length() < 6.0:
		# End-on: no direction to draw on screen; say it under the hull.
		txt = "WIND · pushing you out"
		var tw0 := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var r0 := Rect2(Vector2(hull.get_center().x - tw0 * 0.5 - 6.0, hull.end.y + 10.0), Vector2(tw0 + 12.0, 22.0))
		if Clarity.under_hud(r0):
			return
		_wind_plate(r0, txt)
		wind_rect = r0
		return
	var dir := d.normalized()
	var side := dir.orthogonal()
	# Start just outside the hull along the push (ray to the hull's edge).
	var c := hull.get_center()
	var tx: float = (hull.size.x * 0.5) / maxf(absf(dir.x), 0.001)
	var ty: float = (hull.size.y * 0.5) / maxf(absf(dir.y), 0.001)
	var start := c + dir * (minf(tx, ty) + 14.0)
	var gap := 20.0
	var creep := fmod(_t * 0.5, 1.0) * gap   # slow outward creep, one gap per 2 s
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var tip := start + dir * (gap * 3.0 + 10.0)
	var half := absf(dir.x) * (tw * 0.5 + 6.0) + absf(dir.y) * 11.0
	var lc := tip + dir * (half + 4.0)
	var lr := Rect2(lc + Vector2(-tw * 0.5 - 6.0, -11.0), Vector2(tw + 12.0, 22.0))
	var area := Rect2(start, Vector2.ZERO).expand(tip).grow(10.0).merge(lr)
	if Clarity.under_hud(area) or not Rect2(Vector2.ZERO, size).encloses(area):
		return
	for i in 3:
		var k := float(i) * gap + creep
		var a := 0.9 * clampf(1.0 - absf(k - gap * 1.5) / (gap * 2.0), 0.25, 1.0)
		var m := start + dir * k
		var arm := PackedVector2Array([m - dir * 8.0 + side * 10.0, m + dir * 4.0, m - dir * 8.0 - side * 10.0])
		draw_polyline(arm, Color(0, 0, 0, 0.75 * a), 6.0)
		draw_polyline(arm, Color(WIND_COL, a), 3.0)
	_wind_plate(lr, txt)
	wind_rect = area
	Clarity.add_mark(area)


func _wind_plate(r: Rect2, txt: String) -> void:
	draw_rect(r, Color(0, 0, 0, 0.7))
	draw_rect(r, Color(WIND_COL, 0.5), false, 1.0)
	draw_string(ThemeDB.fallback_font, r.position + Vector2(6.0, 16.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, WIND_COL)
	Clarity.add_mark(r)


## The plate's one STELLAR WIND line inside the shell (push + sight wall).
static func wind_plate_line(sight: float) -> String:
	return "STELLAR WIND · pushes you outward, you see only %s" % Clarity.metres(sight)


## Plate line past the plane's height (up = +1 above, -1 below).
static func plane_line(up: int) -> String:
	return "LEAVING THE PLANE · nothing %s, turn back %s" % ["up here" if up > 0 else "down here", "down" if up > 0 else "up"]


var _plate := Rect2()        # the YOU plate as drawn last, its frame, and where it began to shrink
var _plate_frame := -10
var _plate_from := Rect2()

## The YOU plate with a line or words less draws in over 0.2 s; one that grows or comes
## has its whole room at once (vision, 29 Dec: nothing harmless flashes).
func _shrink(box: Rect2) -> Rect2:
	var on: bool = Engine.get_process_frames() - _plate_frame <= 2
	_plate_frame = Engine.get_process_frames()
	if not on or _plate == box or not _plate.grow(0.5).encloses(box):
		_plate = box
		_plate_from = box
		return box
	if not _plate_from.grow(0.5).encloses(_plate) or _plate_from == box:
		_plate_from = _plate
	var k: float = get_process_delta_time() / 0.2
	var a := _plate.position
	var b := _plate.end
	for i in 2:
		a[i] = move_toward(a[i], box.position[i], maxf(absf(box.position[i] - _plate_from.position[i]) * k, 0.5))
		b[i] = move_toward(b[i], box.end[i], maxf(absf(box.end[i] - _plate_from.end[i]) * k, 0.5))
	_plate = Rect2(a, b - a)
	if _plate.is_equal_approx(box):
		_plate = box
		_plate_from = box
	return _plate


var _fog_last := Rect2()   # guard and memory: where the plate stood

## The plate's place: top centre, else left of the target window, else lower;
## never on a panel, a target window or the target's name (QA round 19). It
## keeps last frame's place while that is still free and just as high.
static func fog_spot(sz: Vector2, vs: Vector2, keep: Array, last: Rect2, taken: Callable, top := -1.0) -> Rect2:
	var free := func(r: Rect2) -> bool:
		return r.position.x >= 8.0 and r.end.x <= vs.x - 8.0 and not keep.any(func(k): return (k as Rect2).grow(6.0).intersects(r)) and not taken.call(r)
	var first := Clarity.you_row(vs.y).x if top < 0.0 else top
	var out := Rect2(Vector2(vs.x / 2.0 - sz.x / 2.0, first), sz)
	for i in 12:
		# More lines grow upwards: its last one and the news under it stay where they are (vision, 29 Dec).
		var y := first + 30.0 * i if i > 0 or top >= 0.0 else maxf(8.0, Clarity.you_row(vs.y).y - sz.y)
		var mid := vs.x / 2.0 - sz.x / 2.0
		var xs := [mid]
		for k: Rect2 in keep:
			if k.position.x > vs.x * 0.4:
				xs.append(k.position.x - 10.0 - sz.x)
		# Back to the middle only with air around it, or it would hop.
		if last.size == sz and absf(last.position.y - y) < 1.0 and not free.call(Rect2(Vector2(mid, y), sz).grow(24.0)):
			xs.push_front(last.position.x)
		for x: float in xs:
			var r := Rect2(Vector2(x, y), sz)
			if free.call(r):
				return r
	return out


var harm: Array = []   # the YOU lines that cost you something, the worst first (PageWarn)

func _harm_now() -> Array:
	var out: Array = []
	if WreckWarn.active:
		out.append(WreckWarn.line())
	if SweepWarn.active:
		out.append(SweepWarn.line())
	if ShadeWay.line() != "" and not ShadeWay.safe:
		out.append(ShadeWay.line())
	if Clarity.walking:
		return out
	if _string_line != "":
		out.append(_string_line)
	if _in_heat:
		out.append("STAR HEAT · hull burns, facing shields hold it")
	if _strange_line != "":
		out.append(_strange_line)
	elif _region in ["ion_storm", "radiation", "strangelet", "jet_lobe"]:
		out.append(REGION_LINES[_region])
	if _burn_line != "":
		out.append(_burn_line)
	if _seed_last:
		out.append(_seed_line)
	if _in_storm:
		out.append("METEOR FIELD · rocks hit you, shields and point defence stop them")
	if _edge_plane != 0:
		out.append(plane_line(_edge_plane))
	elif _edge_name != "":
		out.append("LEAVING %s · nothing out here, turn back to its %s" % [_edge_name, _edge_what])
	return out


func _draw_fog() -> void:
	name_rect = Rect2()
	harm = _harm_now()
	if PageWarn.up():   # a page covers the view: its head has the worst of them
		Clarity.plate_names = []
		return
	if Clarity.map_open or (Clarity.walking and ShadeWay.line() == "" and not WreckWarn.active):
		Clarity.plate_names = []
		return
	# "Where you are" lines share one plate at the top (vision: never two
	# places speaking about the space around you).
	var lines: Array = []
	# One line per place (vision): the shell's wind and its sight wall share
	# the STELLAR WIND line when both are here.
	var wind_fog := Clarity.fog_kind == "STELLAR WIND"
	if Clarity.fog_kind != "" and not (wind_fog and _region == "dust" and _region_wind):
		if Clarity.fog_kind == "SOOT" and _void_line.begins_with("SEEN BY ALL"):
			lines.append("SOOT · slow, you see only %s" % Clarity.metres(Clarity.fog_limit))   # the ring of light is on you
		else:
			lines.append(("%s · slow, nobody sees past %s" if Clarity.fog_kind in ["SOOT", PhenomenaArt.TWIN_WORD] else "%s · nobody sees past %s" if Clarity.fog_kind.ends_with("NEBULA") else "%s · you see only %s") % [Clarity.fog_kind, Clarity.metres(Clarity.fog_limit)])
	if _in_heat:
		lines.append("STAR HEAT · hull burns, facing shields hold it")
	if _strange_line != "":
		lines.append(_strange_line)
	if _region != "" and not (_region == "strangelet" and _strange_line != ""):
		var rl := str(REGION_LINES[_region]).replace("%d", str(roundi(Phenomena.GRIT_SPEED)))
		if _region == "dust" and _region_wind:
			rl = PhenomenaArt.WIND_LINE   # one line, same as its world label
			if wind_fog:
				rl = wind_plate_line(Clarity.fog_limit)
		elif _region == "dust" and _region_arm:
			rl = PhenomenaArt.RING_LINE if _region_dust_ring else PhenomenaArt.ARM_LINE
		lines.append(rl)
	var seen := SeenWords.news(_void_line, _seen_ship(), _docked())
	if SeenWords.stands(seen, Clarity.fight_now) and not (Clarity.fight_now and seen.ends_with(WakeStar.ORDER)):
		lines.push_front(seen)   # the void's state: first, always there
	if ShadeWay.line() != "" and not (Clarity.fight_now and not ShadeWay.safe and ShadeWay.due < NOW_S):
		lines.push_front(ShadeWay.line())
	if SweepWarn.line() != "" and not (Clarity.fight_now and SweepWarn.active and SweepWarn.eta < NOW_S):
		lines.push_front(SweepWarn.line())   # it kills: first
	if _string_line != "":
		lines.push_front(_string_line)
	if WreckWarn.active and not WreckWarn.at_now:
		lines.push_front(WreckWarn.line())
	if _burn_line != "":
		lines.append(_burn_line)
	if _seed_line != "" and not StrangeWarn.large:   # the large plate says it
		lines.append(_seed_line)
	if _whole_line != "":
		lines.append(_whole_line)
	if _near_line != "":
		lines.append(_near_line)
	if _in_storm:
		lines.append("METEOR FIELD · rocks hit you, shields and point defence stop them")
	if _edge_plane != 0:
		lines.append(plane_line(_edge_plane))
	elif _edge_name != "":
		lines.append("LEAVING %s · nothing out here, turn back to its %s" % [_edge_name, _edge_what])
	elif _plane_near != "":
		lines.append(_plane_near)
	if Clarity.fight_now and not _w.is_empty() and int(_w.level) == 1 and float(_w.d) >= 0.0:
		lines.append("%s · %s · %s %s" % [str(_w.kind).get_slice(" · ", 0), _w.name, _w.line, _dist(_w.d)])
	if Clarity.walking:
		lines = [WreckWarn.line(), ShadeWay.line()].filter(func(t): return t != "")   # on foot only what is about to hit the ship
	var names: Array = []
	for t in lines:
		names.append(str(t).get_slice(" · ", 0))
	Clarity.plate_names = names
	if lines.is_empty():
		return
	var other := _watches()
	if other:
		lines = lines.map(func(t): return told(str(t)))
	if Clarity.stands_now().has_area():
		_fog_name(names)
		return
	if Clarity.fight_now:
		lines = lines.slice(0, 3)   # three end over INCOMING
	var f := ThemeDB.fallback_font
	var fs := 15
	if Clarity.fight_now:
		# As much of each as fits at STANDS, whole parts from the front: pushed off
		# it the long flare line lay across the target.
		var span: Vector2 = controller.stands_span(size, controller._stands_blocks())
		for i in lines.size():
			while " · " in str(lines[i]) and f.get_string_size(lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > span.y - span.x - 70.0:
				lines[i] = str(lines[i]).left(str(lines[i]).rfind(" · "))
	var w := 0.0
	for t in lines:
		w = maxf(w, f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + (SIGN if str(t).ends_with(WakeStar.ORDER) else 0.0))
	var lh := fs + (7.0 if Clarity.fight_now else 8.0)
	# Own form (vision r13: it is about YOU, not a place): the map's white
	# YOU chip on the left, solid warm-white rules, lines left-aligned, a
	# fixed spot top centre. World labels never carry the chip.
	var cw: float = f.get_string_size("YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 8.0
	var pad := 12.0 if other else cw + 18.0
	var bw := w + pad + 12.0
	var keep: Array = Clarity.card_windows.duplicate()
	if Clarity.target_label_on() and not Clarity.fight_now:   # in a fight the name steps off it
		keep.append(Clarity.target_label_rect)
	if Clarity.nose_now().has_area():
		keep.append(Clarity.nose_ring)
	var box := fog_spot(Vector2(bw, lh * lines.size() + 6.0), size, keep, _fog_last, func(r): return Clarity.under_hud_but(r, _fog_last) or Clarity.notice_now().intersects(r) or Clarity.incoming_keep.intersects(r), TopPlates.STANDS_Y if Clarity.fight_now else -1.0)
	_fog_last = box
	var plate := _shrink(box)
	Clarity.you_rect = box
	Clarity.you_frame = Engine.get_process_frames()
	Clarity.add_block(box)   # the body line steps below it
	draw_rect(plate, Color(0, 0, 0, 0.72))
	var you := Color("fffbe8")
	# The last seconds before a blast: thicker rules (no blinking).
	var rule := 4.0 if ShadeWay.active and ShadeWay.due < 10.0 or WreckWarn.active else 2.0
	draw_rect(Rect2(plate.position - Vector2(0, rule - 2.0), Vector2(plate.size.x, rule)), you)
	draw_rect(Rect2(Vector2(plate.position.x, plate.end.y - 2.0), Vector2(plate.size.x, rule)), you)
	var chip := Rect2(box.position + Vector2(8.0, (box.size.y - 17.0) * 0.5), Vector2(cw, 17.0))
	if not other:
		draw_rect(chip, you)
		draw_string(f, chip.position + Vector2(4, 13), "YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.BLACK)
	fog_said = lines
	fog_frame = Engine.get_process_frames()
	for i in lines.size():
		var t: String = lines[i]
		var col := line_ink(t)
		var at := Vector2(box.position.x + pad, box.position.y + 3.0 + lh * (i + 1) - 7.0)
		if t.ends_with(WakeStar.ORDER):
			DangerSign.triangle(self, at + Vector2(8.0, -5.5), 8.0)
			at.x += SIGN
		_line_with_key(f, at, t, fs, col)


## A line of the plate; a [KEY] in it stands in a frame, like the keys below.
func _line_with_key(f: Font, at: Vector2, t: String, fs: int, col: Color) -> void:
	var a := t.find("[")
	var b := t.find("]", a)
	if a < 0 or b < 0:
		draw_string(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		return
	var wide := func(x: String) -> float: return f.get_string_size(x, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(f, at, t.left(a), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	var x0: float = at.x + wide.call(t.left(a))
	var full: float = wide.call(t.substr(a, b - a + 1))
	var key := t.substr(a + 1, b - a - 1)
	draw_rect(Rect2(x0, at.y - fs + 1.0, full, fs + 3.0), Color("fffbe8"), false, 1.0)
	draw_string(f, Vector2(x0 + (full - wide.call(key)) * 0.5, at.y), key, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("fffbe8"))
	draw_string(f, Vector2(x0 + full, at.y), t.substr(b + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


const SIGN := 24.0   # px: room for the triangle before an order

## A sleeping star near you has begun its count.
func star_counts() -> bool:
	return _void_line.begins_with("A STAR WAKES")


func line_ink(t: String) -> Color:
	return DangerSign.AMBER if t.ends_with(WakeStar.ORDER) else WreckWarn.COL if t.begins_with("WRECK") else Color("f0c080") if t.begins_with("METEOR") or t.begins_with("LEAVING") or t.begins_with("PLANE LIMIT") or t.begins_with("STAR HEAT") or t == StrangeWarn.LOW or t.begins_with("JET") or t.begins_with("PULSAR") or (ShadeWay.line() != "" and t.get_slice(" · ", 0) == ShadeWay.line().get_slice(" · ", 0)) or LightEcho.soon(t) or RockRing.soon(t) else Color(0.92, 0.94, 1.0)


func _seen_ship() -> Node:
	return arena.ships.get(int(controller.my().get("ship", 0)))


func _docked() -> bool:
	var s := _seen_ship()
	var e = arena.get("economy")
	return e != null and s != null and (e.docked_base(s) != null or e.merchants != null and e.merchants.docked(s) >= 0)


var fog_said: Array = []   # guard: the lines last drawn
var fog_frame := -10       # and when
var body_said := ""

func _watches() -> bool:
	return controller.watching != null and controller.watching.on()


## The line for somebody who only watches that ship: about the ship, whose name
## stands at the top, and without the order to its pilot (QA, 28 Dec).
static func told(line: String) -> String:
	for w: String in ORDERS:
		if w in line:
			line = line.left(line.find(w))
	for w: Array in [["YOU ARE IN IT", "RIGHT IN IT"], ["you see ", "it sees "], ["see you ", "see it "], ["sees you", "sees it"], [" you ", " it "]]:
		line = line.replace(w[0], w[1])
	return line.trim_suffix(" you") + (" it" if line.ends_with(" you") else "")

## A label out in space for a watcher: nobody can slow or burn them, so it speaks
## of ships (vision, 28 Dec): "DUST CLOUD · slows ships, grit hurts".
static func told_place(line: String) -> String:
	if _you == null:
		_you = RegEx.create_from_string("\\byou\\b")
	return _you.sub(line, "ships", true)

static var _you: RegEx


## The label as it reads now; its own words come back with the next match.
static func tell_place(l: Label3D, other: bool) -> void:
	if other and " you" in l.text:
		l.set_meta("to_you", l.text)
		l.text = told_place(l.text)
	elif not other and l.has_meta("to_you"):
		l.text = l.get_meta("to_you")
		l.remove_meta("to_you")

const ORDERS := ["   SLOW DOWN", "   TURN AWAY", " · nothing out here", ", cruise past", ", keep [", " · get behind", " · safe here", ": jump out"]


## While a notice has STANDS, where you are is only a name beside it: it comes
## back whole when the notice goes. No room left or right of it = not drawn.
func _fog_name(names: Array) -> void:
	var f := ThemeDB.fallback_font
	var words := " · ".join(names.slice(0, 2))
	var other := _watches()
	var cw := -9.0 if other else f.get_string_size("YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 8.0
	var at := Clarity.stands_rect
	var sz := Vector2(cw + f.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 26.0, 30.0)
	var span: Vector2 = controller.stands_span(size, controller._stands_blocks())
	var box := Rect2(Vector2(at.end.x + 6.0, at.position.y), sz)
	if box.end.x > span.y:
		box.position.x = at.position.x - 6.0 - sz.x
		if box.position.x < span.x:
			return
	name_rect = box
	_fog_last = box   # the long plate that comes back takes its place: it stepped 30 px down off this one (29 Dec)
	Clarity.add_block(box)
	var you := Color("fffbe8")
	draw_rect(box, Color(0, 0, 0, 0.72))
	draw_rect(Rect2(box.position, Vector2(sz.x, 2.0)), you)
	draw_rect(Rect2(Vector2(box.position.x, box.end.y - 2.0), Vector2(sz.x, 2.0)), you)
	var chip := Rect2(box.position + Vector2(7.0, 6.5), Vector2(cw, 17.0))
	if not other:
		draw_rect(chip, you)
		draw_string(f, chip.position + Vector2(4, 13), "YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.BLACK)
	draw_string(f, Vector2(chip.position.x + cw + 9.0, box.position.y + 20.0), words, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.92, 0.94, 1.0))


var name_rect := Rect2()    # guard: that plate this frame
var _body_own := Rect2()    # and the CAUTION line

## A free place for a line at the top centre: at its usual height or just
## below what stands there, else above it. In a fight INCOMING's place stays
## free all the time (the line used to jump down on the target's name with
## each volley); below INCOMING only clear of the target, last of all.
## `calm`: a line that only tells what is near. It gives way to every ship's name
## and mark, and is not drawn where nothing is free (vision, 24 Dec: DWARF PLANET
## lay across the name of the post under attack).
func _top_place(box: Rect2, own: Rect2, calm := false) -> Rect2:
	var keep := Clarity.incoming_keep
	var end := keep.position.y if keep.has_area() else box.position.y + 300.0
	var tries: Array = []
	var y := box.position.y
	while y + box.size.y <= end - 2.0:
		tries.append(y)
		y += 4.0
	y = box.position.y - 4.0
	while y >= 8.0:
		tries.append(y)
		y -= 4.0
	if keep.has_area():
		y = keep.end.y + 4.0
		while y < size.y * 0.6:
			tries.append(y)
			y += 4.0
	for t: float in tries:
		var r := Rect2(Vector2(box.position.x, t), box.size)
		if not Clarity.under_hud_but(r.grow(1.0), own) and not Clarity.notice_now().intersects(r) and (t < end and not calm or not Clarity.under_marks(r, own)) \
				and not (Clarity.target_label_on() and Clarity.target_label_rect.grow(2.0).intersects(r)):
			return r
	return Rect2() if calm else box


## What kills your ship on touch, with its clock, for the plate at NOW in a
## fight (vision, 24 Dec); "" = nothing that near. A blast more than 10 s off is
## a line at STANDS.
const NOW_S := 10.0
## Something hurts the ship here, or is about to, and has its plate. A cloud that
## only slows or hides you does not count.
func harmed() -> bool:
	return _in_heat or _in_storm or _burn_line != "" or _strange_line != "" or WreckWarn.active or not _w.is_empty() \
		or _region in ["ion_storm", "radiation", "strangelet", "jet_lobe"] or SweepWarn.active or ShadeWay.active and not ShadeWay.safe


func now_words() -> String:
	return "" if Clarity.map_open else deadly()


func deadly() -> String:
	if Clarity.walking:
		return ""
	if SweepWarn.active and SweepWarn.eta < NOW_S:
		return _now_line(SweepWarn.line())
	if ShadeWay.active and not ShadeWay.safe and ShadeWay.due < NOW_S:
		return _now_line(ShadeWay.line())
	if _void_line.ends_with(WakeStar.ORDER):
		return _void_line.replace(" · ", "\n")
	if not _w.is_empty() and int(_w.level) == 2 and float(_w.d) >= 0.0:
		return "%s   %s\n%s" % ["SLOW DOWN" if _w.get("land", false) else "TURN AWAY", _dist(_w.d), str(_w.kind).get_slice(" · ", 0) + (" · too fast to land" if _w.get("land", false) else " · no way back past it" if _w.kind == "BLACK HOLE" else " · kills on touch")]
	return ""


static func _now_line(line: String) -> String:
	var parts := line.split(" · ")
	return "%s   %s\n%s" % [parts[0], parts[1], " · ".join(parts.slice(2))] if parts.size() > 2 else line


func _draw() -> void:
	Clarity.plate_body = ""
	_draw_fog()
	if PageWarn.up():   # its arrows stuck out half covered from under a page (vision, 29 Dec)
		return
	_draw_sweep()
	_draw_warhead()
	_draw_shade()
	_draw_home()
	_draw_clear()
	_draw_wind()
	_draw_zone_names()
	if _w.is_empty() or Clarity.map_open or PageWarn.up():
		return
	# Dead: no ship of yours to warn (QA r11: "TURN AWAY" on the killcam).
	if float(controller.my().get("dead", 0.0)) > 0.0:
		return
	var f := ThemeDB.fallback_font
	var lvl: int = _w.level
	# On foot it is only a warning (vision v15): no standing "surface 2 km"
	# line over the rooms unless something is closing or deadly.
	if lvl == 0 and controller.my().get("walk", 0) != 0 and not Clarity.informed and float(_w.d) >= 0.0:
		return
	if Clarity.fight_now and float(_w.d) >= 0.0:
		return   # NOW has it, or the YOU plate
	Clarity.plate_body = _w.kind
	var col: Color = [Color(1, 1, 1, 0.85), Clarity.ACT, Color("ff9a1f")][lvl]
	var d: float = _w.d
	var text: String
	if d < 0.0:
		text = "%s: INSIDE THE %s" % [_w.kind, str(_w.line).to_upper()]
	else:
		text = "%s · %s · %s %s" % [_w.kind, _w.name, str(_w.line), _dist(d)]
		if str(_w.kind).begins_with("SOLAR PROMINENCE"):
			text = "%s · %s" % [_w.kind, "YOU ARE IN IT" if d <= 0.0 else _dist(d)]
	if lvl == 2 and d >= 0.0:
		text += "   SLOW DOWN" if _w.get("land", false) else "   TURN AWAY" + ("  (no way back past it)" if _w.kind == "BLACK HOLE" else "")
	if _watches():
		text = told(text)
	body_said = text
	var fs := 16 if lvl > 0 else 14
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var y := size.y * 0.13
	var box := Rect2(size.x / 2.0 - w / 2.0 - 12.0, y - fs - 6.0, w + 24.0, fs + 14.0)
	box = _top_place(box, _body_own, lvl == 0)
	if not box.has_area():
		_body_own = Rect2()
		return
	_body_own = box
	Clarity.add_mark(box)
	var pulse := 0.6 + 0.4 * sin(_t * 9.0) if lvl == 2 else 1.0
	draw_rect(box, Color(0, 0, 0, 0.62 if lvl == 0 else 0.86))   # warnings stay readable on a white-hot star
	if lvl == 1:
		# Dashed frame: caution.
		var x := box.position.x
		while x < box.end.x:
			draw_line(Vector2(x, box.position.y), Vector2(minf(x + 8.0, box.end.x), box.position.y), col, 2.0)
			draw_line(Vector2(x, box.end.y), Vector2(minf(x + 8.0, box.end.x), box.end.y), col, 2.0)
			x += 14.0
	elif lvl == 2:
		draw_rect(box, Color(col, pulse), false, 3.0)
	draw_string(f, Vector2(box.position.x + 12.0, box.end.y - 9.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, maxf(pulse, 0.75)))
