class_name WarheadSound
extends RefCounted
## What an antimatter warhead sounds like, and to whom (vision 24 Dec,
## specs/sound-warhead-plan.md). Every screen, from what Warhead syncs:
##   - loaded into its launcher (bought at a dock): lowered in and locked, aboard only
##   - its launcher's doors: whoever can see the ship. Silent while there is no clear way.
##   - in flight: a roar of its own for the crew it flies at, swelling as it nears;
##     bystanders hear the launch's darker burn; the crew that fired hears nothing
##   - shot down or a dud: one dry crack for both crews and whoever is near
##   - the blast: everything else dips first, then one hard crack, out to HEAR
## None of it is told by sound alone.

const HEAR := 600.0          # m: the blast
const BURN_HEAR := 250.0     # m: it flies past at somebody else
const CRACK_HEAR := 300.0
const NEAR := 40.0           # m from the hull: the roar at its fullest ...
const FAR := 500.0           # ... and at its least, still over a fight
const FAR_DB := -6.0
const DIP := [-18.0, -6.0]   # dB: the fight, and everything under it (warnings: lowered, never cut)
const DIP_SECS := 0.15

static var _roar: AudioStreamPlayer = null
static var _top: AudioStreamPlayer = null
static var _at_us_ms := -10000   # when one was last on its way to us


## Once per physics tick, not headless.
static func step(arena: Node) -> void:
	for id in arena.ships:
		var s = arena.ships[id]
		if is_instance_valid(s):
			_doors(arena, s)
			_loaded(arena, s)
	var mine: int = arena._aboard()
	var ship = arena.ships.get(mine)
	var near := INF
	for m: Node3D in arena._proj_nodes.values():
		if m.get_meta("weapon", "") != Warhead.WEAPON or m.get_meta("ended", false):
			continue
		if int(m.get_meta("target", 0)) == mine and ship != null and ship.alive:
			near = minf(near, maxf(0.0, m.position.distance_to(ship.global_position) - ship.radius))
		_burn(m, int(m.get_meta("target", 0)) != mine and int(m.get_meta("owner", 0)) != mine)
	_at_you(near)
	_strange_at_you(_nearest(arena, "strange_warhead", mine, ship))


## m from our hull to the nearest `weapon` that flies at the ship we are in, INF = none.
static func _nearest(arena: Node, weapon: String, mine: int, ship) -> float:
	var near := INF
	if ship == null or not ship.alive:
		return near
	for m: Node3D in arena._proj_nodes.values():
		if m.get_meta("weapon", "") == weapon and not m.get_meta("ended", false) and int(m.get_meta("target", 0)) == mine:
			near = minf(near, maxf(0.0, m.position.distance_to(ship.global_position) - ship.radius))
	return near


static func _loaded(arena: Node, s: Node) -> void:
	var now: Array = s.get_meta("warhead", {}).keys()
	var was: Array = s.get_meta("snd_loaded", now)
	s.set_meta("snd_loaded", now)
	if arena._aboard() != s.ship_id:
		return
	for i in now:
		if not i in was and s.alive:
			Sfx.through_hull("warhead_load", s.to_global(s.cell_pos(i)), arena._ear_in(s).distance_to(s.cell_pos(i)), s)


static func _doors(arena: Node, s: Node) -> void:
	var lp = s.get_meta("snd_doors") if s.has_meta("snd_doors") else null
	var open: bool = s.alive and s.doors_part >= 0 and not Warhead.held(s)
	var aboard: bool = arena._aboard() == s.ship_id
	if open and not aboard:   # a sound gives nobody away
		var ear = Ear.at(arena)
		open = ear != null and Clarity.fog_sees(ear, s) and arena.in_view_system(int(s.system))
	if open and lp == null:
		var at: Vector3 = s.cell_pos(s.doors_part)
		var one := Sfx.play("warhead_doors", s.global_transform * at, 0.0, 0.0, s) if s.doors_t > Warhead.DOORS - 1.0 else null
		lp = Sfx.loop("warhead_doors_loop", s)
		if lp == null:
			return
		lp.position = at
		s.set_meta("snd_doors", lp)
		if aboard:
			var d: float = arena._ear_in(s).distance_to(at)
			for p: AudioStreamPlayer3D in [one, lp]:
				if p != null:
					p.bus = Sfx.cat_bus("combat", Sfx.BUS_IN)
					Sfx.set_hull(p, Sfx.level("warhead_doors" if p == one else "warhead_doors_loop"), d)
	elif not open and lp != null:
		s.remove_meta("snd_doors")
		Sfx.run_down(lp, 0.15 if s.doors_part < 0 and s.alive and Defs.game_time() - s.last_fired < 0.5 else 0.8)


static func _burn(m: Node3D, on: bool) -> void:
	var lp = m.get_meta("snd_burn") if m.has_meta("snd_burn") else null
	var ear = Ear.at(m)
	on = on and ear != null and (ear as Vector3).distance_to(m.position) < BURN_HEAR
	if on and lp == null:
		m.set_meta("snd_burn", Sfx.loop("warhead_burn_loop", m))
	elif not on and lp != null:
		m.remove_meta("snd_burn")
		Sfx._fade_out(lp, 0.4)


## `gap` = m from the nearest one that flies at us to our hull, INF = none.
static func _at_you(gap: float) -> void:
	if gap < INF:
		_at_us_ms = Time.get_ticks_msec()
	else:
		if _roar != null:
			for p in [_roar, _top]:
				if is_instance_valid(p):
					Sfx._fade_out(p, 0.05)   # it is over: at once
			_roar = null
			_top = null
		return
	if not is_instance_valid(_roar) or not is_instance_valid(_top):
		_roar = Sfx.danger("warhead_roar_loop", FAR_DB)
		_top = Sfx.danger("warhead_roar_near_loop", -60.0)
		if _roar == null or _top == null:
			return
	var k := 1.0 - clampf((gap - NEAR) / (FAR - NEAR), 0.0, 1.0)
	_roar.volume_db = Sfx.level("warhead_roar_loop") + lerpf(FAR_DB, 0.0, k)
	_top.volume_db = Sfx.level("warhead_roar_near_loop") + linear_to_db(maxf(k * k, 0.001))


## The strange warhead (specs/sound-strange-approach-plan.md): dry ice shrieks once
## when it turns on us and then grinds, brighter as it nears, and shrieks once more
## in the last ICE_AGAIN metres: for everybody aboard its target and nobody else. Stopped, it is silent at once.
## Its end is breaking ice (Sfx.strange_take).
const ICE_FAR_DB := -1.0
const ICE_AGAIN := 170.0
const ICE_IN := 1.4   # s: the grinding comes up under the shriek
static var _ice: AudioStreamPlayer = null
static var _ice_top: AudioStreamPlayer = null
static var _ice_cry: AudioStreamPlayer = null
static var _ice_t := 0.0
static var _ice_near := false

static func _strange_at_you(gap: float) -> void:
	if gap == INF:
		if _ice != null:
			for p in [_ice, _ice_top, _ice_cry]:
				if is_instance_valid(p):
					Sfx._fade_out(p, 0.05)
			_ice = null
			_ice_top = null
			_ice_cry = null
		return
	if not is_instance_valid(_ice) or not is_instance_valid(_ice_top):
		_ice = Sfx.danger("strange_near_loop", -60.0)
		_ice_top = Sfx.danger("strange_top_loop", -60.0)
		if _ice == null or _ice_top == null:
			return
		_ice_cry = Sfx.danger("strange_near")
		_ice_t = Defs.game_time()
		_ice_near = gap < ICE_AGAIN
	if gap < ICE_AGAIN and not _ice_near:
		_ice_near = true
		_ice_cry = Sfx.danger("strange_near")
	var k := 1.0 - clampf((gap - NEAR) / (FAR - NEAR), 0.0, 1.0)
	var up := linear_to_db(clampf((Defs.game_time() - _ice_t) / ICE_IN, 0.001, 1.0))
	_ice.volume_db = Sfx.level("strange_near_loop") + lerpf(ICE_FAR_DB, 0.0, k) + up
	_ice_top.volume_db = Sfx.level("strange_top_loop") + linear_to_db(maxf(k * k, 0.001)) + up


## It was shot down, or was a dud (arena._impact).
static func crack(arena: Node, at: Vector3, owner: int) -> void:
	if owner != 0 and arena._aboard() == owner or Time.get_ticks_msec() - _at_us_ms < 500:
		Sfx.danger("warhead_crack")
	else:
		arena._play_near("warhead_crack", at, 0.03, null, CRACK_HEAR)


## It went off. `held` = the ships whose raised shield took it, `struck` = it touched a hull.
static func blast(arena: Node, at: Vector3, reach: float, sys: int, held: Array, struck: bool) -> void:
	if DisplayServer.get_name() == "headless" or sys >= 0 and not arena.in_view_system(sys):
		return
	var ear = Ear.at(arena)
	if ear == null or (ear as Vector3).distance_to(at) > HEAR:
		return
	var mine: int = arena._aboard()
	var s = arena.ships.get(mine)
	var on_us: bool = s != null and s.global_position.distance_to(at) < s.radius + reach
	var name := "warhead_blast_shield" if (mine in held if on_us else not held.is_empty() and not struck) else "warhead_blast"
	Sfx.duck(DIP[0], DIP_SECS - 0.04, 0.03, [Sfx.cat_bus("combat", Sfx.BUS_OUT), Sfx.cat_bus("combat", Sfx.BUS_IN)])
	Sfx.duck(DIP[1], DIP_SECS - 0.04, 0.03)
	arena.get_tree().create_timer(DIP_SECS).timeout.connect(func() -> void:
		var p := Sfx.play(name, at, 0.0, 0.0)
		if p == null:
			return
		p.bus = Sfx.cat_bus("combat", Sfx.BUS_BIG)
		if on_us:   # through your own hull, wherever you stand
			p.bus = Sfx.cat_bus("combat", Sfx.BUS_IN)
			p.max_db = Sfx.level(name)
			p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
			p.attenuation_filter_db = 0.0)
