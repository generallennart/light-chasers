class_name MatchRules
extends Node
## A galaxy match: teams, Outposts, the Core, elimination and the win.
## Host-authoritative; clients get a small state sync for the HUD and maps.
##
## The Core (G, vision doc): a pure objective, separate from respawns.
##   - It sits in a vault part of a base. Destroy the vault and it drops.
##   - Any enemy ship that touches a dropped Core takes it aboard. The carrier
##     is slowed steeply by its own base speed (slow ships hardly notice).
##   - Delivered within 300 m of a carrier team's base with a vault: a
##     5-minute countdown starts. Not retaken in time: the Core breaks and
##     its team is out. No rebuilding.
##   - A stolen Core's position is visible to everyone, always. The team that
##     lost it has its ships revealed every 60 s for 10 s.
##   - The Core has no fixed home (G): anyone may carry it. Owners who pick
##     up their own Core keep it in any ship, or store it in any of their
##     vaults by flying close. While fleeing enemies, an owner carrier gets a
##     small speed boost (CORE_ESCAPE_BOOST) so it can get away.
##   - Pirates never touch a Core.
## Ships: no free starters (G). Every player starts in a ship; the base also
## holds spare ships (51% of the team's players, rounded). A dead player
## respawns at a medbay and takes a spare or joins a teammate.
## A team is out with no ships and no bases left, or when its Core broke.
## Last team standing wins.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const OutpostDesign := preload("res://scripts/galaxy/outpost.gd")
const Bot := preload("res://scripts/combat/bot.gd")

const CORE_TOUCH := 30.0          # metres from a ship's hull to take a Core
const DELIVER_RANGE := 300.0
const CORE_COUNTDOWN := 300.0
const REVEAL_EVERY := 60.0
const REVEAL_FOR := 10.0
const STARTERS := ["Dart", "Mosquito", "Needle", "Mallet"]
const SPARE_SHARE := 0.51         # spare ships at base per starting player (G)
const CORE_ESCAPE_BOOST := 0.15   # owner carrier fleeing enemies: +15% speed
const CARRIER_CRUISE := 0.5   # part of its cruise speed a ship keeps with a Core aboard (vision 24 Dec, provisional)
const CORE_GRAB_TIME := 5.0       # seconds of R at a vault for a boarder to take the Core
const TAKEOUT_RANGE := 500.0     # an own ship this close to the Outpost's hull gets the Core taken from the own vault
const TAKEOUT_AWAY := 2000.0     # the Core goes back into the vault it came from only after its ship was this far away
const HANDOFF_RANGE := 150.0      # a friendly ship this close to the hull takes it from a boarder
const PIRATE_TEAM := 8

var arena: Node
var galaxy: Node
var teams := 2
## Synced clock (host time since the match started).
var clock := 0.0
var _clock_sync := 0.0
## team -> {"state": "home"|"dropped"|"carried"|"captured"|"broken",
##          "base": ship id holding it, "carrier": ship id, "pos": Vector3,
##          "countdown": seconds left (captured), "holder": team holding it}
var cores: Dictionary = {}
## team -> true once out
var out: Dictionary = {}
var out_order: Array = []
var winner := -2                  # -2 running, -1 draw, else team
## team -> time its ships are revealed until (synced)
var revealed_until: Dictionary = {}
## Synced every second: team -> [[ship id, world pos], ...] while revealed.
var reveal_pos: Dictionary = {}
var stats: Dictionary = {}        # team -> {...}
var _next_reveal: Dictionary = {}
var _reveal_heard := {}   # team -> true: told by ear during this theft
var _bot_state: Dictionary = {}   # ship_id -> {"goal", "at"}
var _shop_looks := {}    # team -> {"turn", "since"}: this turn's flight round the Exchange
var bot_posts: BotPosts = null    # what bot teams do about field posts
var _repair_clock := 0.0
var _grab: Dictionary = {}        # peer -> seconds spent taking a Core
var _grab_at: Dictionary = {}     # peer -> clock of the last held tick
var spares: Dictionary = {}       # ship_id -> true: parked at base until a player boards
var _started := false
var _hud: Control
var survey: DeepSurvey            # late-match survey of a beaten or hidden team


## Lobby knob "core_countdown" (seconds), default 5 minutes (G).
static func countdown_time() -> float:
	return float(Net.settings.get("core_countdown", CORE_COUNTDOWN))


func setup_host() -> void:
	teams = Gen.team_count(Net.settings)
	for t in teams:
		cores[t] = {"state": "home", "base": 0, "carrier": 0, "pos": Vector3.ZERO, "sys": -1, "countdown": countdown_time(), "holder": -1}
		stats[t] = {"ships_lost": 0, "value_lost": 0, "cores_taken": 0, "cores_delivered": 0, "kills": 0}
		_next_reveal[t] = 0.0
	_spawn_teams()
	_lab_start()
	_started = true


func _ready() -> void:
	survey = DeepSurvey.new()
	survey.name = "Survey"   # same path on host and clients (its rpc)
	survey.rules = self
	survey.arena = arena
	survey.galaxy = galaxy
	add_child(survey)
	if DisplayServer.get_name() != "headless":
		_hud = preload("res://scripts/galaxy/galaxy_hud.gd").new()
		_hud.arena = arena
		_hud.galaxy = galaxy
		_hud.rules = self
		var layer := CanvasLayer.new()
		layer.layer = 5
		add_child(layer)
		layer.add_child(_hud)
		if Net.settings.has("fly_here"):
			_say_way_back(layer)
	if not multiplayer.is_server():
		_request_state.rpc_id(1)


@rpc("any_peer", "reliable")
func _request_state() -> void:
	if multiplayer.is_server():
		var peer := multiplayer.get_remote_sender_id()
		_sync.rpc_id(peer, _state(arena.eyes(peer)))
		if galaxy != null and galaxy.phenomena != null:
			galaxy.phenomena.tell_seeds(peer)


func _peer_team(peer: int) -> int:
	return int(arena.crew.get(peer, {}).get("team", -1))


## Every player gets the match as their own team may know it (cores_for); a
## watcher as the one team they watch (arena.eyes), never more.
func _sync_all() -> void:
	for peer in multiplayer.get_peers():
		_sync.rpc_id(peer, _state(arena.eyes(peer)))


## G 23 Dec: a Core is "hidden until stolen": while its OWN team carries it,
## no other team's map, line, marker or network data says where it is.
## Everything that shows a Core to a player reads cores_for, never `cores`.
func core_hidden_from(team: int, t: int) -> bool:
	var c: Dictionary = cores.get(t, {})
	if team == t or str(c.get("state", "")) != "carried":
		return false
	var s = arena.ships.get(c.carrier)
	if s == null or s.team != t:
		return false
	# "... or the lategame scanner sees it" (G): a third deep survey, while it lasts.
	return survey == null or not survey.sees_core(team, t)


func cores_for(team: int) -> Dictionary:
	var seen := {}
	for t in cores:
		seen[t] = cores[t]
		if team != t and cores[t].state == "home":
			# Enemies know the place, not what is inside it: the same words
			# before and after the owners take the Core out (vision 23 Dec).
			seen[t] = _vault_only(arena.ships.get(cores[t].base))
		elif core_hidden_from(team, t):
			# Taken from its own vault: enemies aren't told. After a retake
			# they know it is out, not where.
			var from = arena.ships.get(cores[t].get("from", 0))
			if from != null and from.alive and has_vault(from):
				seen[t] = _vault_only(from)
				continue
			seen[t] = {"state": "hidden", "base": 0, "carrier": 0, "pos": Vector3.ZERO, "sys": -1,
				"countdown": countdown_time(), "holder": -1}
	return seen


func _vault_only(b: Node) -> Dictionary:
	return {"state": "vault", "base": b.ship_id if b else 0, "carrier": 0, "pos": vault_world(b) if b else Vector3.ZERO,
		"sys": galaxy.ship_system(b) if b else -1, "countdown": countdown_time(), "holder": -1}


func _state(team: int) -> Dictionary:
	return {"clock": clock, "teams": teams, "cores": cores_for(team), "out": out, "winner": winner,
		"revealed": revealed_until, "reveal_pos": reveal_pos, "stats": stats,
		"dark_ends": dark_ends.get(team, -1.0),   # its own team only
		"survey": survey.snapshot(team) if survey else {}}


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync(st: Dictionary) -> void:
	clock = st.clock
	teams = st.teams
	cores = st.cores
	out = st.out
	revealed_until = st.revealed
	reveal_pos = st.reveal_pos
	stats = st.stats
	dark_ends.clear()
	if float(st.get("dark_ends", -1.0)) >= 0.0:
		dark_ends[_my_dark_team()] = float(st.dark_ends)
	if survey:
		survey.apply(st.get("survey", {}))
	if st.winner != -2 and winner == -2:
		winner = st.winner
		_show_end()


# --- Core sounds ------------------------------------------------------------------

## A sound at the Core itself reaches this far (m).
const CORE_HEAR := 300.0
## Who last had each team's Core away from home (host): its return is bad news for them.
var _taker: Dictionary = {}


## Host: tell every player. near = sound at the Core ("" = none), news = the
## match-wide sound ("" = none), good / bad = the team it is good / bad news for.
## only = just this team hears it (-1 = everyone).
func _core_sound(t: int, near: String, news := "", good := -1, bad := -1, only := -1) -> void:
	var c: Dictionary = cores.get(t, {})
	if only < 0:
		told_all += 1
		_core_heard.rpc(near, c.get("pos", Vector3.ZERO), int(c.get("sys", -1)), news, good, bad)
		return
	for peer in [1] + Array(multiplayer.get_peers()):
		if arena.eyes(peer) == only and (arena.crew.has(peer) or peer != 1):
			_core_heard.rpc_id(peer, near, c.get("pos", Vector3.ZERO), int(c.get("sys", -1)), news, good, bad)


## Host: its owners carry their Core off on foot. had = the team that held it (-1 =
## none did): to them one was taken, to its owners it is good news (vision, 29 Dec).
func _got_back(t: int, near: String, had: int) -> void:
	if had >= 0:
		_core_sound(t, near, "core_taken", t, had)
	else:
		_core_sound(t, near)


func _tell_own(t: int, title: String, text: String) -> void:
	if out.has(t):
		return   # its people watch: nothing is theirs to do
	_told_at[t] = clock
	for peer in arena.crew:
		if arena.crew[peer].team == t:
			arena._tile_notice_to(peer, title, text)


## Core news sent to everyone so far (--core-hide-test counts it).
var told_all := 0


@rpc("authority", "call_local", "reliable")
func _core_heard(near: String, pos: Vector3, sys: int, news: String, good: int, bad: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var team: int = int(me.get("team", get_meta("snd_team", -1)))
	if news.begins_with("team_out") and team >= 0 and team == bad:
		EndSound.lost(self, news == "team_out_last")
	elif news != "" and news != "team_out_last":   # with the last team out the match ends: EndSound.over
		var mood := 0
		if team >= 0 and team == bad:
			mood = -1
		elif team >= 0 and (team == good or (news in ["team_out", "core_loose"] and not out.has(team))):
			mood = 1
		Sfx.news(news, mood)
	# Systems can share coordinates: only what happens in your own system is near.
	var ship = arena.ships.get(int(me.get("ship", arena.get_meta("snd_mine", -1))))
	if near != "" and ship != null and is_instance_valid(ship) and galaxy != null and galaxy.ship_system(ship) == sys:
		arena._play_near(near, pos, 0.03, null, CORE_HEAR)


func _process(delta: float) -> void:
	if not multiplayer.is_server():
		clock += delta   # smooth between syncs
	if _hud and winner == -2:
		EndSound.step(cores, out, _peer_team(multiplayer.get_unique_id()))


# --- Spawning ---------------------------------------------------------------------

func _spawn_teams() -> void:
	var per_team := _ships_per_team()
	for t in teams:
		var sys: int = galaxy.home_system(t)
		var op: Vector3 = galaxy.outpost_pos(t)
		var centre: Vector3 = galaxy.system(sys).offset
		var inward := (centre - op).normalized()
		var yaw := atan2(-inward.x, -inward.z)
		var base_id: int = arena.spawn_ship_at(t, OutpostDesign.NAME, Roof.on(OutpostDesign.design()), op, yaw, sys)
		arena.ships[base_id].set_meta("haul_time", float(Net.settings.get("base_staff_haul", OutpostDesign.STAFF_HAUL_TIME)))
		cores[t].base = base_id
		cores[t].pos = op
		cores[t].sys = sys
		var side := inward.cross(Vector3.UP).normalized()
		var base_r: float = arena.ships[base_id].radius
		var row := []
		var fly: bool = Net.settings.has("fly_here")   # the editor's test flight: your ship and nobody else
		for k in per_team if not fly else (1 if t == 0 else 0):
			var d: String = STARTERS[k % STARTERS.size()] if not fly else str(Net.settings.get("my_ship", STARTERS[0]))
			row.append(arena.spawn_ship_at(t, d, with_jump_drive(DesignLib.get_design(d)), op + inward * 300.0, yaw, sys))
		_lay_out(row, op, inward, side, base_r, 1.0)
		var n_spare := spare_count(per_team) + int(galaxy.system(sys).get("home_spares", 0)) if not fly else 0   # rough home help
		var parked := []
		for k in n_spare:
			var d: String = STARTERS[(k + 1) % STARTERS.size()]
			var id: int = arena.spawn_ship_at(t, d, with_jump_drive(DesignLib.get_design(d)), op - inward * 300.0, yaw, sys)
			spares[id] = true
			parked.append(id)
		_lay_out(parked, op, inward, side, base_r, -1.0)
		if Net.settings.get("spares_in_hangar", true):
			for id in parked:
				_stow(arena.ships[id], base_id)
		arena.log_event("team_spawned", {"team": t, "system": galaxy.system(sys).name, "ships": per_team, "spares": n_spare})


## Test lab "Where: start in <type>" (settings lab_start, CLI --lab-start=TYPE):
## team 0's flying ships start just inside a jump gate of that system.
func _lab_start() -> void:
	if Net.settings.has("fly_here"):
		_fly_here()
		return
	var want := str(Net.settings.get("lab_start", ""))
	if want == "":
		return
	for sy in galaxy.data.systems:
		if sy.type != want or sy.links.is_empty():
			continue
		var from: int = sy.links[0]
		var gate: Vector3 = galaxy.jump_point(sy.id, from)
		var inward: Vector3 = (sy.offset - gate).normalized()
		var side := inward.cross(Vector3.UP).normalized()
		var k := 0
		for id in arena.ships:
			var s = arena.ships[id]
			if s.team != 0 or spares.has(id) or MatchRules.is_base(s):
				continue
			galaxy.place(s, sy.id, gate + inward * Galaxy.JUMP_ARRIVE_IN + side * (k - 1) * 90.0)
			s.look_at(s.global_position + inward, Vector3.UP)
			s.velocity = Vector3.ZERO
			k += 1
		arena.log_event("lab_start", {"system": sy.name, "type": want, "ships": k})
		return


## Top middle, all flight long: this is a try, and Esc ends it.
func _say_way_back(layer: CanvasLayer) -> void:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_TOP_WIDE)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func():
		var f := ThemeDB.fallback_font
		var a := "TRYING %s" % str(galaxy.system(int(Net.settings.fly_here.sys)).name).to_upper() if Net.settings.has("fly_here") and galaxy.built else "TRYING YOUR SYSTEM"
		var b := "back to the editor"
		var wa := f.get_string_size(a, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var wb := f.get_string_size(b, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var w := wa + wb + 96.0
		var x := (c.size.x - w) * 0.5
		c.draw_rect(Rect2(x, 4, w, 30), Color(0.02, 0.035, 0.07, 0.85))
		c.draw_string(f, Vector2(x + 12, 25), a, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("8ccbff"))
		c.draw_rect(Rect2(x + wa + 28, 8, 42, 22), Color.WHITE, false, 1.5)
		c.draw_string(f, Vector2(x + wa + 28, 25), "Esc", HORIZONTAL_ALIGNMENT_CENTER, 42, 15, Color.WHITE)
		c.draw_string(f, Vector2(x + wa + 80, 25), b, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE))
	layer.add_child(c)
	c.resized.connect(c.queue_redraw)


## The star system editor's FLY HERE: your ship at the spot you pointed at,
## or just inside the system's first gate, looking at the star.
func _fly_here() -> void:
	var want: Dictionary = Net.settings.fly_here
	var sy: Dictionary = galaxy.system(int(want.sys))
	var at: Vector3
	if want.get("at") != null:
		at = Vector3(want.at[0], 0.0, want.at[1]) * Gen.radius_of(sy)
		var clear := Gen.star_reach(sy) * 1.1 + 500.0
		if at.length() < clear:
			at = (at.normalized() if at.length() > 1.0 else Vector3.RIGHT) * clear
		for p in sy.planets:
			var off: Vector3 = at - Gen.planet_pos(p, 0.0)
			if off.length() < float(p[1]) + 1500.0:
				at = Gen.planet_pos(p, 0.0) + (off.normalized() if off.length() > 1.0 else Vector3.RIGHT) * (float(p[1]) + 1500.0)
	else:
		var gate: Vector3 = sy.jumps.values()[0] if not sy.jumps.is_empty() else Vector3(Gen.radius_of(sy) * 0.8, 0, 0)
		at = gate - gate.normalized() * Galaxy.JUMP_ARRIVE_IN
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team == 0 and not spares.has(id) and not MatchRules.is_base(s):
			galaxy.place(s, sy.id, galaxy.to_world(sy.id, at))
			s.look_at(s.global_position - at.normalized(), Vector3.UP)
			s.velocity = Vector3.ZERO
			arena.log_event("fly_here", {"system": sy.name})
			return


## Puts a row of freshly spawned ships beside the Outpost (dir 1 in front,
## -1 behind) with SPAWN_GAP metres of clear space between hulls, so ships
## never touch at spawn (QA round 2: a 4 m/s bump at 3 s killed a helm).
const SPAWN_GAP := 40.0


func _lay_out(ids: Array, op: Vector3, inward: Vector3, side: Vector3, base_r: float, dir: float) -> void:
	if ids.is_empty():
		return
	var widest := 0.0
	var total := 0.0
	for id in ids:
		var r: float = arena.ships[id].radius
		widest = maxf(widest, r)
		total += r * 2.0
	total += SPAWN_GAP * (ids.size() - 1)
	var centre_line: Vector3 = op + inward * dir * (base_r + widest + SPAWN_GAP * 1.5)
	var x := -total * 0.5
	for id in ids:
		var s = arena.ships[id]
		x += s.radius
		s.global_position = centre_line + side * x
		s.velocity = Vector3.ZERO
		x += s.radius + SPAWN_GAP


## Spares wait INSIDE their Outpost's hangar (the shipyard), out of reach:
## G's "out only with no ships, spares or hangar" (vision 2026-12-10: camping
## a wiped team's home must not stretch its rebuild cheaply). Stowed ships
## are hidden, untargetable and off the sensors, parked under the Outpost.
## A player (or bot) taking one launches it on the side away from the nearest
## enemy with full shields. Breaking every yard part of the Outpost spills
## the spares out, exposed. Knobs: spares_in_hangar, spare_launch_away.
const HANGAR_PARTS := ["yard"]
const STOW_DEPTH := 4000.0   # metres under the Outpost while stowed


func _stow(s: Node, base_id: int) -> void:
	s.stowed = true
	s.set_meta("hangar_of", base_id)
	s.set_meta("park_pos", s.global_position)
	var b = arena.ships.get(base_id)
	s.global_position = (b.global_position if b else s.global_position) + Vector3(0, -STOW_DEPTH, 0)
	s.velocity = Vector3.ZERO


func _hangar_ok(s: Node) -> bool:
	var b = arena.ships.get(int(s.get_meta("hangar_of", -1)))
	if b == null or not b.alive:
		return false
	for i in b.types.size():
		if b.types[i] in HANGAR_PARTS and b.hp[i] > 0.0:
			return true
	return false


## Out of the hangar: beside the Outpost, on the side away from the nearest
## enemy (spare_launch_away), shields full. exposed = the hangar broke.
func _launch(s: Node, exposed := false) -> void:
	var b = arena.ships.get(int(s.get_meta("hangar_of", -1)))
	var pos: Vector3 = s.get_meta("park_pos", s.global_position + Vector3(0, STOW_DEPTH, 0))
	if b and b.alive and Net.settings.get("spare_launch_away", true):
		var threat = null
		var best := 6000.0
		for id in arena.ships:
			var e = arena.ships[id]
			if e.alive and e.team != s.team and not e.stowed and not is_base(e) and arena.same_system(e, b):
				var d: float = e.global_position.distance_to(b.global_position)
				if d < best:
					best = d
					threat = e
		if threat:
			var away: Vector3 = b.global_position - threat.global_position
			away.y = 0.0
			away = away.normalized() if away.length() > 1.0 else Vector3.FORWARD
			pos = b.global_position + away * (b.radius + s.radius + SPAWN_GAP * 1.5)
	s.stowed = false
	var out_dir: Vector3 = (pos - b.global_position).normalized() if b else Vector3.FORWARD
	s.global_position = galaxy._clear_arrival(pos, out_dir, out_dir.cross(Vector3.UP).normalized(), s.radius, s.system) if galaxy else pos
	s.velocity = Vector3.ZERO
	if b:
		s.look_at(s.global_position + (s.global_position - b.global_position).normalized() + Vector3(0, 0.001, 0), Vector3.UP)
	for a in s.shield_arc_hp.size():
		s.shield_arc_hp[a] = s.arc_max(a)
	s.remove_meta("hangar_of")
	arena.log_event("spare_launched", {"ship": s.display_name(), "team": s.team, "exposed": exposed})
	if exposed:
		arena._warn_team(s.team, "HANGAR LOST", "%s spilled out of the broken hangar" % s.display_name())


## Starters must be able to jump (bible). Until the presets carry a jump
## drive, a galaxy match fits one at the stern of the main deck.
static func with_jump_drive(d: Dictionary) -> Dictionary:
	if not Defs.MODULES.has("jump"):
		return d
	# Same count as ShipSystems.can_jump_size (one entry per part): a drive
	# already big enough means nothing to fit.
	var parts: int = d.cells.size()
	for c in d.cells:
		if int(Defs.MODULES.get(c[0], {}).get("jump", 0)) >= parts:
			return d
	parts += 1   # the drive we fit counts too
	# Big ships need the L drive (QA r8: an S drive fitted to a 60-part ship
	# could never jump). Both sit right behind the stern of the main deck.
	var kind := "jump" if int(Defs.MODULES.jump.jump) >= parts else "jump_l"
	if not Defs.MODULES.has(kind):
		return d
	var out := d.duplicate(true)
	var taken := {}
	for c in out.cells:
		for p in DesignLib.covered(c):
			taken[p] = true
	var sz: Vector3i = DesignLib.footprint(kind, 0)
	for x in [0, -1, 1, -2, 2, -3, 3]:
		# Just behind everything in the drive's own columns, so it is free
		# and touches the hull.
		var zmax := -999
		for p in taken:
			if p.x >= x and p.x < x + sz.x and p.y >= 0 and p.y < sz.y:
				zmax = maxi(zmax, p.z)
		if zmax == -999:
			continue
		out.cells.append([kind, x, 0, zmax + 1, "", ""])
		return DesignLib.normalize(out)
	return d


static func spare_count(players: int) -> int:
	return maxi(1, roundi(players * SPARE_SHARE))


## One starter per player of the biggest team, at least 2 (bots fly the rest).
func _ships_per_team() -> int:
	var humans: int = maxi(1, Net.players.size())
	return clampi(ceili(float(humans) / (1 if Net.settings.get("together", false) else teams)), 2, 5)


## A team's home: the base that holds its Core, else its oldest base with a
## vault, else its oldest base (ship ids count up).
func home_base(team: int) -> Node:
	var c: Dictionary = cores.get(team, {})
	if c.get("state", "") == "home":
		var b = arena.ships.get(int(c.get("base", 0)))
		if b != null and b.alive and b.team == team and is_base(b):
			return b
	var best = null
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team != team or not s.alive or not is_base(s):
			continue
		if best == null or [int(not s.types.has("vault")), id] < [int(not best.types.has("vault")), best.ship_id]:
			best = s
	return best


static func is_base(s: Node) -> bool:
	return Outpost.is_base(s)


func vault_index(s: Node) -> int:
	return s.types.find("vault")


func has_vault(s: Node) -> bool:
	var i := vault_index(s)
	return i >= 0 and s.hp[i] > 0.0


func vault_world(s: Node) -> Vector3:
	var i := vault_index(s)
	if i < 0:
		return s.global_position
	return s.global_transform * s.cell_pos(i)


# --- Host loop hooks --------------------------------------------------------------

## Called by the arena for every ship before control and flight.
func before_simulate(s: Node, delta: float) -> void:
	if s.has_meta("dev_helm"):
		# Dev tools (--wind-cross --wind-design): a crewed preset flown by script.
		s.helm_manned = true
		s.crew_aboard = maxi(s.crew_aboard, 4)
		s.inputs["helm"] = s.get_meta("dev_helm")
	if is_base(s):
		# Base staff: the command room is always manned (2 NPC hands), and
		# its guns fire on their own. Bases never steer. With the command deck
		# broken or lost nobody commands: the 12 s run, then two guns go on.
		s.helm_manned = not s.no_command()
		s.crew_aboard = maxi(s.crew_aboard, 2)
		s.inputs["helm"] = {}
		for seat in s.seats():
			if seat != "helm" and not arena.seat_taken(s.ship_id, seat) and ((Engine.get_physics_frames() + s.ship_id) % 2 == 0 or not s.inputs.has(seat)):
				s.inputs[seat] = Bot.think(s, seat, arena)   # 30 Hz (perf)
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		return
	if s.has_meta("test_helm"):
		s.inputs["helm"] = s.get_meta("test_helm")   # tests drive the stick
		return
	if s.has_meta("coast"):
		s.inputs["helm"] = {}   # benches: hands off the stick (free fall)
		return
	if s.has_meta("steer_to"):
		# Benches and tests: fly there like a bot (tangled space included).
		_steer(s, s.get_meta("steer_to"), 50.0)
		return
	if s.team == PIRATE_TEAM:
		arena.get_node("Pirates").navigate(s)
		return
	if s.team == Finds.TEAM:
		for seat in s.seats():
			s.inputs[seat] = {}   # abandoned: drifts until someone claims it
		return
	if s.team == Haulers.TRADER_TEAM:
		if arena.economy and arena.economy.haulers:
			arena.economy.haulers.navigate(s)
		return
	if s.stowed and not _hangar_ok(s):
		_launch(s, true)   # the hangar is broken: spares spill out, exposed
	if spares.has(s.ship_id):
		if arena._has_human(s.ship_id):
			spares.erase(s.ship_id)   # taken: from now on a normal ship
			if s.stowed:
				_launch(s)
		else:
			for seat in s.seats():
				s.inputs[seat] = {}
			return
	if s.has_meta("let_go"):
		s.remove_meta("let_go")
	if not arena.seat_taken(s.ship_id, "helm") and _bot_flies(s):
		_bot_navigate(s, delta)
		if not s.has_meta("let_go") and not "--no-keep-apart" in OS.get_cmdline_user_args():
			_keep_apart(s)


## Bots of one team leave clear space between their hulls: one reactor took six
## packed ships with it (soak seed 7, vision's rule 23 Dec: one loss stays one).
## A death blast reaches about 22 m past the reactor. Not in cruise, and not for
## a ship on its way with a Core or to one.
const KEEP_APART := 60.0       # m of clear space the push starts at

func _keep_apart(s: Node) -> void:
	var h: Dictionary = s.inputs.get("helm", {})
	if h.is_empty() or h.get("cruise", false) or int(s.cruise_state) == 2:
		return
	var push := Vector3.ZERO
	for id in arena.ships:
		var o = arena.ships[id]
		if o == s or not o.alive or o.team != s.team or o.stowed or not arena.same_system(o, s):
			continue
		var off: Vector3 = s.global_position - o.global_position
		var gap: float = off.length() - s.radius - o.radius
		if gap >= KEEP_APART:
			continue
		if off.length() < 1.0:
			off = Vector3(1, 0, 0).rotated(Vector3.UP, s.ship_id)
		push += off.normalized() * (1.0 - maxf(gap, 0.0) / KEEP_APART)
	if push == Vector3.ZERO:
		return
	var local: Vector3 = s.global_basis.inverse() * push
	h["move"] = ((h.get("move", Vector3.ZERO) as Vector3) * 0.6 + local * 1.6).limit_length(1.0)


## After flight: the Core carrier's speed limit.
func after_simulate(s: Node, _delta: float) -> void:
	var c := carried_core(s.ship_id)
	if c >= 0:
		if s.cruise_state == 2 and carrier_cruise() > 0.0 and float(s.get_meta("pulse_t", 0.0)) > 0.0:
			return   # cruise_share holds it back (pulse_t is 0 while an enemy near blocks the cruise)
		var cap := carrier_speed(s)
		if s.cruise_state == 3 and carrier_cruise() > 0.0:
			cap += s._cruise_excess.length()   # what the end of its cruise has not taken off yet
		if c == s.team and _fleeing(s):
			cap *= 1.0 + CORE_ESCAPE_BOOST
			var v: Vector3 = s.velocity
			if v.length() > 1.0:
				s.velocity += v.normalized() * CORE_ESCAPE_BOOST * base_speed(s) * Defs.DAMPING * _delta
		if s.velocity.length() > cap:
			s.velocity = s.velocity.limit_length(cap)


## The part of its cruise speed a ship keeps with a Core aboard (0: the hand
## flight limit holds in cruise too, as when systems were 6 km across).
func carrier_cruise() -> float:
	return float(Net.settings.get("carrier_cruise", CARRIER_CRUISE))


func cruise_share(s: Node) -> float:
	if carrier_cruise() > 0.0 and (carried_core(s.ship_id) >= 0 or _bot_state.get(s.ship_id, {}).get("pace", false) and _bot_flies(s)):
		return carrier_cruise()
	return 1.0


## Moving away from the nearest enemy its team can see.
func _fleeing(s: Node) -> bool:
	var best = null
	var best_d := INF
	for id in galaxy.contacts.get(s.team, []):
		var e = arena.ships.get(id)
		if e and e.alive:
			var d: float = e.global_position.distance_to(s.global_position)
			if d < best_d:
				best_d = d
				best = e
	if best == null or s.velocity.length() < 1.0:
		return false
	return s.velocity.normalized().dot((s.global_position - best.global_position).normalized()) > 0.3


func _bot_flies(s: Node) -> bool:
	if s.team == PIRATE_TEAM:
		return false   # pirates.gd flies them
	if arena.economy and FarmBot.wants(s, arena.economy):
		return false   # farmers fly their own trips (farm_bot.gd)
	# QA r14: a crew member out on a spacewalk is not "aboard", so the galaxy
	# bot took the helm and cruised/jumped away (200 km in 60 s). While any
	# of its crew is outside the arena's spacewalk hold flies it instead.
	if arena.has_method("crew_outside") and arena.crew_outside(s.ship_id):
		return false
	return not CrewDrones.on(s) and arena._bots_allowed(s.team, s) and not arena._has_human(s.ship_id)


## Top speed from thrust and mass (same model as CombatShip.simulate).
static func base_speed(s: Node) -> float:
	var thrust := 0.0
	for i in s.types.size():
		if Defs.family(s.types[i]) == "thruster" and s.hp[i] > 0.0:
			thrust += float(Defs.MODULES[s.types[i]].thrust)
	var accel := thrust / maxf(float(s.types.size()), 1.0) * 6.0
	return accel / Defs.DAMPING


## Carrier slowdown, steep in the ship's base speed (G): super slow ships
## barely notice, average and fast ones drop below a slow ship, scouts stay
## just above slow ships but below average ones.
static func carrier_speed(s: Node) -> float:
	var v := base_speed(s)
	return minf(v, maxf(16.0, 16.0 + (v - 50.0) * 0.8))


func carried_core(ship_id: int) -> int:
	for t in cores:
		if cores[t].state == "carried" and cores[t].carrier == ship_id:
			return t
	return -1


const BASE_CALL_AGAIN := 60.0   # s without a hit before the next one is news, as with a field post
var _base_hits := {}   # Outpost's ship id -> [hits counted so far, clock of the last]
var _told_at := {}     # team -> clock of the last match news it read
var _base_calls_at := 0.0
var _ship_calls := {}  # team -> [clock, weight, ship id, its name in the line, somebody aboard] of the last ship of its own it was told about; id 0 = its fire is over
var _shot_at := {}     # ship id -> when it last fired at an enemy, half a second ago
var _hit_said := {}    # team -> [its ships shot at, clock] as its maps were told
var _sought := {}      # ship id -> clock of the last hit in a fight it began itself
const MANNED := 10000  # a ship with people aboard is named before any empty one
const SHIP_SAFE := 10.0   # s without a hit: the firing has stopped
var base_sight := SightCall.new()   # it calls when it sees them come


## An Outpost under fire tells the team that owns it, and nobody else: it would
## give away where a base is (vision, 24 Dec). Never in one breath with other
## news, such as the Core's when the vault breaks: then it waits.
func _step_base_calls() -> void:
	if clock < _base_calls_at or galaxy == null:
		return
	_base_calls_at = clock + 0.5
	for t in _ship_calls:
		var c: Array = _ship_calls[t]
		var s = arena.ships.get(int(c[2]))
		if c[2] != 0 and (s == null or not s.alive or not _fired_on(s, SHIP_SAFE) or not c[4] and arena._crew_aboard(s) > 0):
			c[2] = 0
			arena.ship_safe(t, c[3])   # who has not read it yet need not any more
	_mark_hits()
	for id in arena.ships:
		var b = arena.ships[id]
		if not b.alive or FieldPost.is_post(b):
			continue
		if not is_base(b):
			_ship_call(b)
			_shot_at[id] = _fired_at_foe(b)
			continue
		var n := int(b.get_meta("foe_hit_n", 0))
		var had: Array = _base_hits.get_or_add(id, [0, -INF])
		if base_sight != null:
			base_sight.step(arena, b, clock, clock - float(had[1]) if n == had[0] else 0.0)
		if n == had[0]:
			continue
		if clock - float(had[1]) >= BASE_CALL_AGAIN:
			if clock - float(_told_at.get(b.team, -INF)) < 1.5:
				continue
			arena.log_event("base_called", {"team": b.team, "by": int(b.get_meta("foe_hit_team", -1))})
			arena._warn_base(b, "YOUR OUTPOST UNDER ATTACK", "in %s" % galaxy.system(galaxy.ship_system(b)).name)
			arena.news_to(b.team, "base_blow")
		_base_hits[id] = [n, clock]


## The ships a line would be about, until 10 s after the last hit, for the ring on
## the map. Told when it changes, and every 3 s for who joined since.
func _mark_hits() -> void:
	var now := {}
	for s in arena.ships.values():
		if s.alive and not is_base(s) and not FieldPost.is_post(s):
			var its: Array = now.get_or_add(s.team, [])
			if _fired_on(s, SHIP_SAFE) and _call_weight(s) > 0:
				its.append(s.ship_id)
	for t in now:
		var had: Array = _hit_said.get(t, [[], -INF])
		if now[t] != had[0] or not now[t].is_empty() and clock - float(had[1]) >= 3.0:
			_hit_said[t] = [now[t], clock]
			arena.ships_hit(t, now[t])


static func _fired_on(s: Node, secs: float) -> bool:
	return Defs.game_time() - float(s.get_meta("foe_hit_t", -100.0)) < secs


## When ship s last fired at an enemy: a shot into a rock is none.
func _fired_at_foe(s: Node) -> float:
	var shot := float(s.get_meta("last_fire", -100.0))
	return maxf(float(s.get_meta("did_hit_t", -100.0)), shot if ShipSystems._aims_at_foe(s, arena) else -100.0)


## What a ship's line weighs, 0 = none for it: empty, or somebody caught aboard.
func _call_weight(s: Node) -> int:
	if arena._crew_aboard(s) == 0:
		return s.types.size()
	return 0 if arena.people_on(s).is_empty() or clock - float(_sought.get(s.ship_id, -INF)) < BASE_CALL_AGAIN else MANNED + s.types.size()


## A ship of yours is shot at: the Outpost's own rule (vision, 29 Dec; a new Vanguard
## was shot to pieces at the dock without a word). An empty one, or one with a friend
## aboard who was caught: who fired at an enemy in the 25 s before the first hit went
## looking for it. Whoever is aboard or beside it sees it anyway. Several at once are
## one line, about the biggest.
func _ship_call(s: Node) -> void:
	var n := int(s.get_meta("foe_hit_n", 0))
	var had: Array = _base_hits.get_or_add(s.ship_id, [0, -INF])
	if n == had[0]:
		return
	var id: int = s.ship_id
	var fresh: bool = clock - float(had[1]) >= BASE_CALL_AGAIN
	if arena._crew_aboard(s) > 0 and (clock - float(_sought.get(id, -INF)) < BASE_CALL_AGAIN or fresh and Defs.game_time() - float(_shot_at.get(id, -100.0)) < Defs.FIGHT_HOLD):
		_sought[id] = clock
	var weighs := _call_weight(s)
	if weighs == 0:
		had[0] = n
		return
	var last: Array = _ship_calls.get(s.team, [-INF, 0])
	if fresh and (clock - float(last[0]) >= BASE_CALL_AGAIN or weighs > int(last[1])):
		if clock - float(_told_at.get(s.team, -INF)) < 1.5:
			return
		for o in arena.ships.values():   # hit in the same moment, and bigger: its turn comes in this step
			if o != s and o.alive and o.team == s.team and not is_base(o) and not FieldPost.is_post(o) \
					and int(o.get_meta("foe_hit_n", 0)) != int(_base_hits.get(o.ship_id, [0])[0]) and _call_weight(o) > weighs:
				had[0] = n
				return
		var more := 0
		for o in arena.ships.values():
			more += int(o != s and o.alive and o.team == s.team and not is_base(o) and not FieldPost.is_post(o) and _fired_on(o, 3.0) and _call_weight(o) > 0)
		_ship_calls[s.team] = [clock, weighs, id, arena.ship_whose(s), weighs > MANNED]
		_told_at[s.team] = clock
		arena.log_event("ship_called", {"team": s.team, "ship": arena.ship_whose(s), "by": int(s.get_meta("foe_hit_team", -1))})
		arena.warn_ship(s, more)
	_base_hits[id] = [n, clock]


func step(delta: float) -> void:
	if not _started:
		return
	clock = arena._time
	_step_cores(delta)
	_step_reveals()
	_step_looks()
	if bot_posts == null and arena.economy and arena.economy.posts and galaxy and not "--no-bot-posts" in OS.get_cmdline_user_args():
		bot_posts = BotPosts.new(self)
	if bot_posts:
		bot_posts.step()
	_step_base_calls()
	if survey and winner == -2:
		survey.step(delta)
	_step_repairs(delta)
	_step_bot_spares()
	if winner == -2:
		_check_elimination()
	_clock_sync -= delta
	if _clock_sync <= 0.0:
		_clock_sync = 0.5
		_sync_all()


func on_jump(_ship: Node, _from: int, _to: int) -> void:
	pass   # the Core rides along with its carrier


func on_ship_destroyed(s: Node) -> void:
	if s.team == PIRATE_TEAM:
		arena.get_node("Pirates").on_destroyed(s)
		var pc := carried_core(s.ship_id)
		if pc >= 0:
			_drop_core(pc, s.global_position, "its carrier was destroyed")
		return
	_lost_alone(s)
	if stats.has(s.team):
		stats[s.team].ships_lost += 1
		stats[s.team].value_lost += int(DesignLib.stats(s.design).value)
	# A carrier drops the Core where it died.
	var c := carried_core(s.ship_id)
	if c >= 0:
		_drop_core(c, s.global_position, "%s's carrier was destroyed" % Clarity.TEAM_NAMES[s.team % 4])
	if FieldPost.is_post(s):
		return   # told by Hulk.start, to the two teams it concerns
	if is_base(s):
		for t in cores:
			if cores[t].base == s.ship_id and cores[t].state in ["home", "captured"]:
				_drop_core(t, vault_world(s), "%s was destroyed" % s.display_name())
		_announce_all("BASE LOST", "%s %s was destroyed" % [Clarity.TEAM_NAMES[s.team % 4], s.display_name()])
		return
	spares.erase(s.ship_id)


## A player who is dead or whose ship is gone (needs a spare or a crew seat).
func _shipless(c: Dictionary) -> bool:
	if float(c.get("dead", 0.0)) > 0.0:
		return true
	var sh = arena.ships.get(int(c.get("ship", 0)))
	var wk = arena.ships.get(int(c.get("walk", 0)))
	# Waking at the medbay puts you on the Outpost: still shipless.
	return (sh == null or not sh.alive or is_base(sh)) and (wk == null or not wk.alive or is_base(wk))


## The wind of a system turned to strange matter blows round this spare's hangar, and it has no shield.
func _eaten_out_there(s: Node) -> bool:
	return galaxy != null and StrangeWarn.eats_print(arena, arena.ships.get(int(s.get_meta("hangar_of", -1))), s.design)


## Bot crews respawn too: when a team flown by bots has fewer ships out than
## it started with, a bot takes a spare from the base (like a player would).
func _step_bot_spares() -> void:
	if spares.is_empty():
		return
	var per := _ships_per_team()
	for t in teams:
		if out.has(t) or not arena._bots_allowed(t) or (t == 0 and clock < _camp_hold_until):
			continue
		var active := 0
		var spare_id := 0
		var n_spares := 0
		for id in arena.ships:
			var s = arena.ships[id]
			if s.team != t or not s.alive or is_base(s):
				continue
			if spares.has(id) and s.stowed and _eaten_out_there(s):
				continue   # it stays in: nobody flies a ship without a shield into that wind (vision, 29 Dec)
			if spares.has(id):
				spare_id = id
				n_spares += 1
			else:
				active += 1
		var humans := 0
		var shipless := 0
		for p in arena.crew:
			if arena.crew[p].team == t and BotBoard.person(arena.crew[p]):
				humans += 1
				if _shipless(arena.crew[p]):
					shipless += 1
		# Spares are held for players first (QA round 2: a bot took the only
		# spare while a player was dead).
		if spare_id != 0 and active < per and humans < per and n_spares > shipless:
			spares.erase(spare_id)
			if arena.ships[spare_id].stowed:
				_launch(arena.ships[spare_id])
			arena.log_event("spare_taken", {"team": t, "ship": arena.ships[spare_id].display_name()})


# --- The Core ---------------------------------------------------------------------

func _step_cores(delta: float) -> void:
	_step_core_safety(delta)
	for t in cores:
		var c: Dictionary = cores[t]
		match c.state:
			"home", "captured":
				var b = arena.ships.get(c.base)
				if b == null or not b.alive or not has_vault(b):
					_drop_core(t, c.pos, "the vault was breached")
					continue
				c.pos = vault_world(b)
				c.sys = galaxy.ship_system(b)
				if c.state == "captured":
					_tick_countdown(t, delta)
			"dropped":
				if c.holder >= 0:
					_tick_countdown(t, delta)
				_try_pickup(t)
			"on_foot":
				_step_on_foot(t, c)
			"carried":
				var s = arena.ships.get(c.carrier)
				if s == null or not s.alive:
					_drop_core(t, c.pos, "its carrier is gone")
					continue
				c.pos = s.global_position
				c.sys = galaxy.ship_system(s)
				if c.holder >= 0:
					_tick_countdown(t, delta)
				if s.team != t:
					c.erase("from")   # stolen, ship and all: from now on everybody knows
				var fb = arena.ships.get(c.get("from", 0))
				if fb != null and (not arena.same_system(s, fb) or s.global_position.distance_to(fb.global_position) > TAKEOUT_AWAY):
					c["left"] = true
				_try_deliver(t, s)
				_step_handover(t, c, s, delta)


## The countdown keeps running while the Core is away from its own vault
## (lobby switch "core_countdown_pauses" stops it while the Core is loose).
func _tick_countdown(t: int, delta: float) -> void:
	var c: Dictionary = cores[t]
	if c.state != "captured" and Net.settings.get("core_countdown_pauses", false):
		return
	var before: float = c.countdown
	c.countdown -= delta
	for mark in [240.0, 180.0, 120.0, 60.0]:   # the last seconds run on a plate (CoreWords.last_seconds)
		if before > mark and c.countdown <= mark:
			_announce_all("CORE", "%s CORE breaks in %s" % [Clarity.TEAM_NAMES[t % 4], in_minutes(mark)],
					arena.crew.keys().filter(func(p): return mark <= CoreWords.SAVE_FROM and _peer_team(p) == t))
	if c.countdown <= 0.0:
		c.state = "broken"
		arena.log_event("core_broken", {"team": t})
		_core_sound(t, "core_break")   # team out follows, match-wide
		_eliminate(t, CoreWords.broke(int(c.holder)))


## This person has a Core in their arms (any team's).
func carries_core(peer: int) -> bool:
	return cores.values().any(func(c): return str(c.state) == "on_foot" and int(c.get("peer", 0)) == peer)


## Boarding steal (G: "both"): an enemy on foot holds R at the vault for
## CORE_GRAB_TIME and carries the Core. It leaves the base when they stand
## on an outer tile with a ship of their team within HANDOFF_RANGE of the
## hull. If they die or leave first, the Core goes back into the vault.
## Owners can take their own captured Core back the same way.
func boarder_work(peer: int, s: Node, module: int, delta: float) -> bool:
	if s.types[module] != "vault" or s.hp[module] <= 0.0:
		return false
	var team: int = arena.crew[peer].team
	if clock - float(_grab_at.get(peer, -1.0)) > 0.4:
		_grab.erase(peer)   # let go: the hold starts again
	_grab_at[peer] = clock
	for t in cores:
		var c: Dictionary = cores[t]
		if c.base != s.ship_id or not c.state in ["home", "captured"]:
			continue
		if t == team and c.state == "home":
			return _take_out(t, peer, s, delta)
		if t != team or c.state == "captured":
			_grab[peer] = _grab.get(peer, 0.0) + delta
			if _grab[peer] >= CORE_GRAB_TIME:
				_grab.erase(peer)
				c["was"] = c.state
				c.state = "on_foot"
				c["peer"] = peer
				arena.log_event("core_grabbed", {"team": t, "by": team})
				c.pos = vault_world(s)
				_core_sound(t, "core_grab")
				_announce_all("CORE", "A %s boarder has the %s CORE inside %s!" % [Clarity.TEAM_NAMES[team % 4], Clarity.TEAM_NAMES[int(t) % 4], s.display_name()], [peer])   # the carrier's own line says what to do
			return true   # how far it is stands over your head, once (vision, 24 Dec)
	if s.team == team and can_put_back(team, s):
		_grab[peer] = _grab.get(peer, 0.0) + delta
		if _grab[peer] >= CORE_GRAB_TIME:
			_grab.erase(peer)
			_core_home(team, s)
			_sync_all()
		return true
	if s.team != team and cores.get(s.team, {}).get("from", 0) == s.ship_id:
		_grab[peer] = _grab.get(peer, 0.0) + delta
		if _grab[peer] >= CORE_GRAB_TIME:
			_grab.erase(peer)
			arena._tile_notice_to(peer, "CORE", "The vault is empty: %s hid its Core somewhere else" % Clarity.TEAM_NAMES[s.team % 4])
		return true
	return false


## Owners take their own Core out of their vault (G 23 Dec: "hidden until
## stolen", vision: hold 5 s, then it is aboard). Only the own team is told.
func _take_out(t: int, peer: int, b: Node, delta: float) -> bool:
	var ship := _takeout_ship(peer, b)
	if ship == null:
		arena._tile_notice_to(peer, "CORE", "No ship of yours near the Outpost to put the Core aboard")
		return true
	_grab[peer] = _grab.get(peer, 0.0) + delta
	if _grab[peer] < CORE_GRAB_TIME:
		return true
	_grab.erase(peer)
	var c: Dictionary = cores[t]
	c.state = "carried"
	c.carrier = ship.ship_id
	c.base = 0
	c.holder = -1
	c["from"] = b.ship_id
	c["left"] = false
	c.pos = ship.global_position
	c.sys = galaxy.ship_system(ship)
	arena.log_event("core_taken_out", {"team": t, "to": ship.display_name()})
	_sync_all()
	return true


## The same hold puts it back (vision 23 Dec): your Core is aboard a ship of
## yours that stands as near as a take-out reaches.
func can_put_back(t: int, b: Node) -> bool:
	var c: Dictionary = cores.get(t, {})
	if str(c.get("state", "")) != "carried" or not is_base(b) or b.team != t or not has_vault(b):
		return false
	var s = arena.ships.get(int(c.get("carrier", 0)))
	return s != null and s.alive and s.team == t and arena.same_system(s, b) \
			and s.global_position.distance_to(b.global_position) - s.radius - b.radius <= TAKEOUT_RANGE


## Close enough to walk into your own Outpost: the same reach that puts
## "DOCKED" on the screen.
func can_walk_in(from: Node, b: Node) -> bool:
	return from != null and from != b and from.alive and b.alive and from.team == b.team and is_base(b) \
			and arena.same_system(from, b) \
			and from.global_position.distance_to(b.global_position) < b.radius + maxf(EconDefs.DOCK_RANGE, from.radius + OutpostDesign.DOCK_GAP)


## The ship it goes aboard: the one you last sat in if near, else one with a
## player aboard, else the nearest that is no farmer or parked spare.
func _takeout_ship(peer: int, b: Node) -> Node:
	var best: Node = null
	var best_k := INF
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or s.team != b.team or is_base(s) or s.stowed or spares.has(id) or not arena.same_system(s, b):
			continue
		var gap: float = s.global_position.distance_to(b.global_position) - s.radius - b.radius
		if gap > TAKEOUT_RANGE:
			continue
		var mine: bool = id == arena.crew[peer].get("own", 0)
		if not mine and not arena._has_human(id) and arena.economy and FarmBot.wants(s, arena.economy):
			continue
		var k := gap + (0.0 if mine else (1.0e4 if arena._has_human(id) else 2.0e4))
		if k < best_k:
			best_k = k
			best = s
	return best


## What holding USE at this vault does for someone of `team`, from what that
## team knows (client side): "" = nothing.
func vault_prompt(s: Node, local: Vector3, team: int) -> String:
	var i := vault_index(s)
	if i < 0 or s.hp[i] <= 0.0 or not ShipInterior.in_reach(s, local, i):
		return ""
	if s.team == team and can_put_back(team, s):
		return "Hold {use}: put your Core back into the vault"
	var known := cores_for(team)
	for t in known:
		if known[t].base != s.ship_id or not known[t].state in ["home", "vault", "captured"]:
			continue
		if int(t) == team:
			return "Hold {use}: take your Core aboard your ship (enemies can't see it there)" if known[t].state == "home" \
					else "Hold {use}: take your Core back"
		if known[t].state == "vault":
			return "Hold {use}: break into the %s vault" % Clarity.TEAM_NAMES[int(t) % 4]
		if s.team != team:
			return "Hold {use}: take the %s CORE" % Clarity.TEAM_NAMES[int(t) % 4]
	return ""


## Whose Core this person carries on their back (every peer), -1 = none.
func core_on(peer: int) -> int:
	for t in cores:
		if cores[t].state == "on_foot" and int(cores[t].get("peer", 0)) == peer:
			return int(t)
	return -1


func _step_on_foot(t: int, c: Dictionary) -> void:
	var b = arena.ships.get(c.base)
	var peer: int = c.get("peer", 0)
	var cr = arena.crew.get(peer)
	var ok: bool = b != null and b.alive and cr != null and cr.walk == c.base and cr.get("dead", 0.0) <= 0.0 and arena.avatar_pos.has(peer)
	if not ok:
		if b != null and b.alive and has_vault(b):
			c.state = c.get("was", "home")
			c.pos = vault_world(b)
			c.sys = galaxy.ship_system(b)
			_core_sound(t, "core_set")
			_announce_all("CORE", "The boarder fell: the %s CORE is back in the vault" % Clarity.TEAM_NAMES[t % 4])
		else:
			_drop_core(t, c.pos, "its boarder fell")
		return
	var local: Vector3 = arena.avatar_pos[peer][1]
	c.pos = b.global_transform * local
	c.sys = galaxy.ship_system(b)
	if c.holder >= 0 and cr.team != t:
		_tick_countdown(t, get_physics_process_delta_time())
	if not _on_edge(b, local):
		return
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team == cr.team and not is_base(s) and arena.same_system(s, b) and s.global_position.distance_to(b.global_position) < b.radius + s.radius + HANDOFF_RANGE:
			c.state = "carried"
			c.carrier = s.ship_id
			c.base = 0
			var had := int(c.holder)
			if cr.team == t:
				c.holder = -1
				c.countdown = countdown_time()
			elif stats.has(cr.team):
				stats[cr.team].cores_taken += 1
			arena.log_event("core_handoff", {"team": t, "to": s.display_name()})
			if cr.team != t:
				_taker[t] = cr.team
				_core_sound(t, "core_handoff", "core_taken", cr.team, t)
			else:
				_got_back(t, "core_handoff", had)
			if cr.team != t:
				_tell_stolen(t, s)
			else:
				_announce_all("CORE", "The %s CORE left %s aboard %s" % [Clarity.TEAM_NAMES[t % 4], "its Outpost" if b.design.get("base", false) and b.team == t else b.display_name(), Sides.named(s, s.display_name())])
			return


## A thief whose engines are nearly all gone hands the stolen Core over to a
## friend (vision 24 Dec: two crept home at 2 m/s for 22 and 38 minutes with
## sound escorts beside them). Bots of a team without a person only. Everybody
## sees the stop, and with an enemy ship near there is no handing over.
const HANDOVER_ENGINES := 0.33   # of the thrust it was built with: under this it asks for help
const HANDOVER_FASTER := 1.5     # x its own speed a friend must do
const HANDOVER_STOP := 300.0     # m between the hulls at which it stops and waits
const HANDOVER_SECS := 20.0      # s alongside, as near as a boarder needs its ship

var _handovers := {}   # whose Core -> {to: ship id, secs: s alongside, wait: it has stopped}


## Living forward push of what it was built with, 0 to 1. Only the jets that
## push forward: without them a ship drifts at 2 m/s, whatever its side jets do.
static func engines_left(s: Node) -> float:
	var all := 0.0
	var left := 0.0
	for e in s._thruster_list():
		var f := float(e[1]) * maxf(-float(e[2].z), 0.0)
		all += f
		if s.hp[e[0]] > 0.0:
			left += f
	return left / all if all > 0.0 else 0.0


static func _forward_speed(s: Node) -> float:
	return s.thrust_by_dir().get(Vector3i(0, 0, -1), 0.0) / maxf(float(s.total_cells), 1.0)


## Is a person in this team? A bot that boards has a crew entry too.
func _has_person(team: int) -> bool:
	return arena.crew.values().any(func(c): return int(c.get("team", -1)) == team and BotBoard.person(c))


## Is anybody, friend or foe, in a seat or on foot aboard?
func _person_aboard(s: Node) -> bool:
	return arena.crew.values().any(func(c): return BotBoard.person(c) and (int(c.get("ship", 0)) == s.ship_id or int(c.get("walk", 0)) == s.ship_id))


func _gap(a: Node, b: Node) -> float:
	return a.global_position.distance_to(b.global_position) - a.radius - b.radius


## The friend that takes the Core over: of its escorts the nearest, however far
## ahead. (They fly on in cruise and wait: 24 Dec two stood 75 km ahead of a
## thief at 2 m/s for half an hour.)
func _takes_over(s: Node) -> Node:
	if s.team >= teams or _has_person(s.team) or _person_aboard(s) or home_base(s.team) == null or engines_left(s) >= HANDOVER_ENGINES or _blocks(s, not _nearest_fetches) != null:
		return null
	var best = null
	var near := INF
	for id in arena.ships:
		var o = arena.ships[id]
		if o == s or not o.alive or o.team != s.team or is_base(o) or spares.has(id) or o.stowed or st_prev(o) != "escort" \
				or not arena.same_space(o, s) or not _bot_flies(o) or _person_aboard(o) or carried_core(id) >= 0 \
				or engines_left(o) < HANDOVER_ENGINES or _forward_speed(o) < _forward_speed(s) * HANDOVER_FASTER:
			continue
		var d := _gap(o, s)
		if d < near:
			near = d
			best = o
	return best


func _step_handover(t: int, c: Dictionary, s: Node, delta: float) -> void:
	if s.team == t or c.state != "carried" or _no_handover:
		_handovers.erase(t)
		return
	var h: Dictionary = _handovers.get(t, {})
	var o := _takes_over(s)
	if o == null:
		_handovers.erase(t)
		return
	if int(h.get("to", 0)) != o.ship_id:
		h = {"to": o.ship_id, "secs": 0.0, "wait": false}
		_handovers[t] = h
	var gap := _gap(o, s)
	if not h.wait and gap < HANDOVER_STOP:
		h.wait = true
		if _bot_state.has(s.ship_id):
			_bot_state[s.ship_id].at = -99.0   # it stops at once
	h.secs = h.secs + delta if gap < HANDOFF_RANGE else 0.0
	if h.secs < HANDOVER_SECS:
		return
	_handovers.erase(t)
	c.carrier = o.ship_id
	c.pos = o.global_position   # the mark on every map moves with it
	c.sys = galaxy.ship_system(o)
	for id in [s.ship_id, o.ship_id]:
		_bot_state.erase(id)
	s.set_meta("handed", true)
	handed_over += 1
	_sync_all()   # at once on every screen, not with the next round
	arena.log_event("core_handoff", {"team": t, "to": o.display_name(), "from": s.display_name()})
	_core_sound(t, "core_handoff")
	_announce_all("CORE", "The %s CORE went over from %s to %s" % [Clarity.TEAM_NAMES[t % 4], Sides.named(s, s.display_name()), Sides.named(o, o.display_name())])


## Handovers so far (match soak).
var handed_over := 0
static var _no_handover := "--no-handover" in OS.get_cmdline_user_args()   # dev: shows what the test catches


static func _on_edge(b: Node, local: Vector3) -> bool:
	var tile: Vector3i = ShipInterior.tile_of(local)
	var all: Dictionary = ShipInterior.tiles(b)
	for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		if not all.has(tile + d) or ShipInterior.severed(b, tile + d):
			return true   # the outer wall, or a hole shot in it
	return false


# --- Test: --vault-hole-test: a hole you made is a way out for a Core on foot --------
# (vision 23 Dec: a floor tile beside a hole counts as an outer room)

func run_vault_hole_test() -> void:
	Engine.physics_ticks_per_second = 20
	await get_tree().create_timer(3.0).timeout
	const THIEF := 950
	var b := home_base(1)
	var fail := func(why: String):
		print("VAULT HOLE TEST FAILED: ", why)
		get_tree().quit(1)
	# A room in the middle of the Outpost: floor on all four sides, and one of
	# them a room whose own neighbours are no way out either.
	var all: Dictionary = ShipInterior.tiles(b)
	var sides: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
	var stand := Vector3i.ZERO
	var beside := -1
	for tile: Vector3i in all:
		if not ShipInterior.walkable(b, tile) or not sides.all(func(d): return all.has(tile + d)):
			continue
		for d in sides:
			var i: int = all[tile + d][0]
			if i != all[tile][0] and i != vault_index(b) and not Defs.family(b.types[i]) in ["reactor", "vault"]:
				stand = tile
				beside = i
		if beside >= 0:
			break
	if beside < 0:
		fail.call("no inner room found in the Outpost")
		return
	arena.crew[THIEF] = {"team": 0, "ship": 0, "seat": "", "walk": 0, "home": -1, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var spot: Vector3 = ShipInterior.tile_center(stand)
	var ship = arena.ships[arena.spawn_ship_at(0, "Ranger", DesignLib.get_design("Ranger"), b.global_position + Vector3(0, b.radius + 60.0, 0), 0.0, galaxy.ship_system(b))]
	var c: Dictionary = cores[1]
	# One second with the thief standing there; "" while the Core stays on foot.
	var wait := func() -> String:
		for _k in 20:
			arena.crew[THIEF].hp = Defs.CREW_HP   # an Outpost's crew may shoot at it
			arena.crew[THIEF].dead = 0.0
			arena._put_on_foot(THIEF, b.ship_id, spot)
			ship.global_position = b.global_position + Vector3(0, b.radius + 60.0, 0)
			await get_tree().physics_frame
		return "" if c.state == "on_foot" else str(c.state)
	c.state = "on_foot"
	c.was = "home"
	c.peer = THIEF
	c.base = b.ship_id
	var got: String = await wait.call()
	if got != "":
		fail.call("an inner room with floor all round let the Core out (%s)" % got)
		return
	b.hp[beside] = 0.0
	got = await wait.call()
	if got != "":
		fail.call("a broken room is no hole, and the Core got out beside it (%s)" % got)
		return
	b.ghost[beside] = 1
	b._mark_lost(beside)
	if not ShipInterior.part_severed(b, beside):
		fail.call("the test made no hole")
		return
	got = await wait.call()
	if got != "carried" or int(c.carrier) != ship.ship_id:
		fail.call("beside the hole the Core is '%s', not aboard the thief's ship" % ("on_foot" if got == "" else got))
		return
	print("vault hole: %s beside %s, whole and broken keep the Core in, the hole lets it out" % [stand, b.types[beside]])
	print("VAULT HOLE TEST PASSED")
	get_tree().quit(0)


func _drop_core(t: int, pos: Vector3, why: String) -> void:
	var c: Dictionary = cores[t]
	if c.state == "broken":
		return
	var was: String = c.state
	c.state = "dropped"
	c.erase("from")
	c.carrier = 0
	c.base = 0
	c.pos = pos
	# G 2026-12-16: space never destroys a Core, only capture does. One lost
	# in anything deadly is thrown clear of it (or out of a doomed system).
	var moved := _core_keep_safe(t)
	if moved != "":
		why += ", " + moved
	arena.log_event("core_dropped", {"team": t, "why": why, "was": was})
	# Loose, it is anybody's: every team hears it, once a drop, flat: from beside it the same knock.
	_core_sound(t, "", "core_loose", -1, t)
	# One colon, "loose" once (vision, QA r15): "CORE: BLUE CORE knocked loose (its carrier was destroyed)".
	_announce_all("CORE", "%s CORE knocked loose (%s)" % [Clarity.TEAM_NAMES[t % 4], why])


## G's Core rule (2026-12-16, G's decision, not a knob): no hazard ever
## destroys a Core. A LOOSE Core inside anything that would kill a ship
## coming for it is pushed clear; when its system can no longer hold it (a
## devourer sealed it) it goes to the nearest system that can. A Core
## aboard a living ship or in a vault is never moved by hazards (a
## sun-proof ship hiding it in the heat is valid play) - except that a
## devourer pushes even a vaulted Core out once it seals the system.
## Returns what happened in words ("" = nothing moved).
func _core_keep_safe(t: int) -> String:
	if galaxy == null or not galaxy.has_method("core_clear_of"):
		return ""
	var c: Dictionary = cores[t]
	var sys: int = int(c.get("sys", -1))
	if sys < 0:
		return ""
	var sy: Dictionary = galaxy.system(sys)
	var sealed: bool = galaxy.phenomena != null and (galaxy.phenomena.jumps_eaten(sy) or galaxy.no_entry(sys))
	if c.state in ["home", "captured"] and sealed:
		c.state = "dropped"
		c.base = 0
	if c.state != "dropped":
		return ""
	var out := ""
	# Past the system's edge (Galaxy.EDGE_STOP radii, where cruise stops):
	# brought back inside, so it is never lost in the dark (vision).
	var centre: Vector3 = galaxy.to_world(sys, Vector3.ZERO)
	var r_sys: float = GalaxyGen.radius_of(sy)
	var edged := false
	if not sealed and (c.pos - centre).length() > r_sys * Galaxy.EDGE_STOP:
		var dir: Vector3 = (c.pos - centre).normalized()
		c.pos = centre + dir * r_sys * 0.9
		edged = true
	if not sealed and not sy.has("tangle") and absf(c.pos.y - centre.y) > r_sys * Galaxy.PLANE_H * Galaxy.EDGE_STOP / Galaxy.EDGE_WARN:
		c.pos.y = centre.y + signf(c.pos.y - centre.y) * r_sys * Galaxy.PLANE_H * 0.7   # and down into the play disc
		edged = true
	if not sealed:
		var clear: Array = galaxy.core_clear_of(sys, c.pos)
		if clear.is_empty() and edged:
			arena.log_event("core_edge", {"team": t, "system": sy.name})
			return "brought back inside %s from past its edge" % sy.name
		if clear.is_empty():
			return ""
		if str(clear[1]) != "":
			c.pos = clear[0]
			return "thrown clear of %s" % clear[1]
	# No room left here: out of the system to the nearest one that can hold it.
	var to: Array = galaxy.core_refuge(sys)
	if to.is_empty():
		return ""
	c.sys = int(to[0])
	c.pos = to[1]
	out = "pushed out of %s into %s" % [sy.name, galaxy.system(c.sys).name]
	arena.log_event("core_expelled", {"team": t, "from": sy.name, "to": galaxy.system(c.sys).name})
	return out


## Every second: bodies move, holes grow, a devourer seals its system.
var _core_safe_t := 0.0

func _step_core_safety(delta: float) -> void:
	_core_safe_t -= delta
	if _core_safe_t > 0.0:
		return
	_core_safe_t = 1.0
	for t in cores:
		var c: Dictionary = cores[t]
		if not c.state in ["dropped", "home", "captured"]:
			continue
		var was: String = c.state
		var moved := _core_keep_safe(t)
		if moved != "":
			if was == "dropped":
				_core_sound(t, "core_drop")
			var text := "%s CORE %s%s" % [Clarity.TEAM_NAMES[t % 4], moved, " (it was in a vault there)" if was != "dropped" else ""]
			# A devourer's own "nothing is left" notice lands in the same
			# moment and would cover this one: say it a few seconds later.
			get_tree().create_timer(4.0).timeout.connect(func():
				_announce_all("CORE", text)
				if was != "dropped" and c.state == "dropped":
					_core_sound(t, "", "core_loose", -1, t))   # out of a vault: loose only now, and heard with its line


func _try_pickup(t: int) -> void:
	var c: Dictionary = cores[t]
	var best = null
	var best_d := INF
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or is_base(s) or s.team == PIRATE_TEAM or s.team >= teams or out.has(s.team):
			continue
		if galaxy.ship_system(s) != int(c.get("sys", -1)):
			continue   # stacked systems share coordinates: only ships in the Core's system
		var d: float = s.global_position.distance_to(c.pos) - s.radius
		if d < CORE_TOUCH and d < best_d:
			best_d = d
			best = s
	if best == null:
		return
	if best.team == t:
		c.state = "carried"
		c.carrier = best.ship_id
		# To whoever had it last one was taken, to its owners it is good news.
		_core_sound(t, "core_grab", "core_taken", t, int(c.holder) if c.holder >= 0 else int(_taker.get(t, -1)))
		# Whoever read that it was loose or stolen reads that this is over (vision, 29 Dec).
		told_all += 1
		for of in teams:
			_told_at[of] = clock
		for peer in arena.crew:
			var say := CoreWords.back(t, -1 if arena.team_out(_peer_team(peer)) else _peer_team(peer), c.holder >= 0)
			arena._tile_notice_to(peer, "CORE", say)
		if arena.crew.is_empty():
			print("[match] CORE: %s" % CoreWords.back(t, -1, c.holder >= 0))
		c.holder = -1
		c.countdown = countdown_time()
		return
	c.state = "carried"
	c.carrier = best.ship_id
	if stats.has(best.team):
		stats[best.team].cores_taken += 1
	arena.log_event("core_taken", {"team": t, "by": best.team, "ship": best.display_name()})
	_taker[t] = best.team
	_core_sound(t, "core_grab", "core_taken", best.team, t)
	_tell_stolen(t, best)


## Each side its own order (vision, 25 Dec).
func _tell_stolen(t: int, thief: Node) -> void:
	told_all += 1
	for of in teams:
		_told_at[of] = clock
	var seen: bool = arena.ships.values().any(func(s): return s.alive and s.team == t and Bot.sees(s, thief, arena))
	for peer in arena.crew:
		var say := CoreWords.stolen(arena, t, thief, peer, seen)
		arena._tile_notice_to(peer, say[0], say[1])
	if arena.crew.is_empty():
		print("[match] CORE STOLEN: %s took the %s Core" % [Clarity.TEAM_NAMES[thief.team % 4], Clarity.TEAM_NAMES[t % 4]])


func _core_home(t: int, b: Node) -> void:
	var c: Dictionary = cores[t]
	# Taken out by its owners and never lost since: the enemy does not know it
	# was away, so only its own team hears that it is back (G 23 Dec: "hidden
	# until stolen"). A dropped or stolen Core has no "from".
	var secret: bool = int(c.get("from", 0)) != 0
	c.state = "home"
	c.erase("from")
	c.base = b.ship_id
	c.carrier = 0
	c.holder = -1
	c.countdown = countdown_time()
	c.pos = vault_world(b)
	c.sys = galaxy.ship_system(b)
	arena.log_event("core_home", {"team": t})
	_core_sound(t, "core_set", "core_home", t, int(_taker.get(t, -1)), t if secret else -1)
	_taker.erase(t)
	if secret:
		_tell_own(t, "CORE", "YOUR CORE is back in its vault")
	else:
		_announce_all("CORE", "%s CORE is back home" % Clarity.TEAM_NAMES[t % 4])


func _try_deliver(t: int, carrier: Node) -> void:
	for id in arena.ships:
		var b = arena.ships[id]
		if not b.alive or b.team != carrier.team or not is_base(b) or not has_vault(b) or not arena.same_system(b, carrier):
			continue
		if b.global_position.distance_to(carrier.global_position) > DELIVER_RANGE + b.radius:
			continue
		var c: Dictionary = cores[t]
		if carrier.team == t:
			if c.get("from", 0) == b.ship_id and not c.get("left", false):
				continue   # just taken out of this very vault
			_core_home(t, b)
			return
		c.state = "captured"
		c.base = b.ship_id
		c.carrier = 0
		c.holder = carrier.team
		c.pos = vault_world(b)
		c.sys = galaxy.ship_system(b)
		if stats.has(carrier.team):
			stats[carrier.team].cores_delivered += 1
		arena.log_event("core_delivered", {"team": t, "to": carrier.team})
		_core_sound(t, "core_set", "core_delivered", carrier.team, t)
		# Each side in its own words, and what is at stake (vision, 24 Dec).
		var left := in_minutes(c.countdown)
		for peer in arena.crew:
			var of := _peer_team(peer)
			if of == carrier.team:
				arena._tile_notice_to(peer, "THE %s CORE IS IN YOUR VAULT" % Clarity.TEAM_NAMES[t % 4], "hold it %s and %s is out" % [left, Clarity.TEAM_NAMES[t % 4]])
			elif of == t:
				arena._tile_notice_to(peer, "%s HAS YOUR CORE" % Clarity.TEAM_NAMES[carrier.team % 4], "take it back within %s or your team is out" % left)
		_announce_all("CORE CAPTURED", "%s CORE is in the %s vault: %d s to retake it" % [Clarity.TEAM_NAMES[t % 4], Clarity.TEAM_NAMES[carrier.team % 4], int(c.countdown)],
				arena.crew.keys().filter(func(p): return _peer_team(p) in [t, carrier.team]))
		return


## The team that lost its Core: ships revealed every 60 s for 10 s.
func _step_reveals() -> void:
	for t in cores:
		# Carried by its own team it is not lost, and the reveal would point at it.
		var lost: bool = cores[t].state != "home" and cores[t].state != "broken" and not out.has(t) and not core_hidden_from(-1, t)
		if not lost:
			revealed_until.erase(t)
			reveal_pos.erase(t)
			if cores[t].state in ["home", "broken"]:
				_reveal_heard.erase(t)
			continue
		if clock >= _next_reveal.get(t, 0.0):
			_next_reveal[t] = clock + REVEAL_EVERY
			revealed_until[t] = clock + REVEAL_FOR
			_announce_all("%s SHIPS REVEALED for %d s" % [Clarity.TEAM_NAMES[t % 4], int(REVEAL_FOR)], "")
			if not _reveal_heard.has(t):   # they hear once for each theft that they are seen, as after a deep survey; every minute would nag (vision, 28 Dec)
				_reveal_heard[t] = true
				arena.news_to(t, "sonar_ping", 2)
		if clock < revealed_until.get(t, 0.0):
			var list := []
			for id in arena.ships:
				var s = arena.ships[id]
				if s.alive and s.team == t:
					list.append([id, s.global_position])
			reveal_pos[t] = list
		else:
			reveal_pos.erase(t)
	for t in teams:
		_show_last_bases(t)


## A team with nothing left but bases that can hold no Core is no longer
## hidden: everyone sees those bases until it has a ship or a vault again
## (specs/field-post-plan.md: a post never keeps a beaten team alive in hiding).
var _last_bases := {}   # team -> true while it is shown

func _show_last_bases(t: int) -> void:
	var list := []
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or s.team != t:
			continue
		if not is_base(s) or s.types.has("vault"):
			list.clear()
			break
		list.append([id, s.global_position])
	if list.is_empty() or out.has(t):
		_last_bases.erase(t)
		return
	reveal_pos[t] = list
	if not _last_bases.has(t):
		_last_bases[t] = true
		_announce_all("LAST BASES", "%s has no ships and no Outpost left. Its field posts are on every map" % Clarity.TEAM_NAMES[t % 4])


# --- Home advantage: a docked-only repair service -------------------------------
# A friendly ship parked against its Outpost (hulls within DOCK_GAP) gets ONE
# damaged part mended at a time, slowly (lobby "home_repair" HP/s, default
# OutpostDesign.REPAIR_RATE; 0 = off). Nothing is refilled: energy and ammo
# stay crew work. Was: every part of every ship within 1 km at 10 HP/s plus
# supply refill, which made defenders unkillable (loop soak, 2026-12-09;
# G Q22 "nothing recharges by itself"). Provisional: asked the vision thread.

func _step_repairs(delta: float) -> void:
	_repair_clock -= delta
	if _repair_clock > 0.0:
		return
	_repair_clock = 1.0
	var rate := float(Net.settings.get("home_repair", OutpostDesign.REPAIR_RATE))
	if rate <= 0.0:
		return
	for id in arena.ships:
		var b = arena.ships[id]
		if not b.alive or not is_base(b) or not b.has_power() or out.has(b.team):
			continue
		for id2 in arena.ships:
			var s = arena.ships[id2]
			if s == b or not s.alive or s.team != b.team or is_base(s) or not arena.same_system(s, b):
				continue
			if s.global_position.distance_to(b.global_position) > b.radius + s.radius + OutpostDesign.DOCK_GAP:
				continue
			arm_mends(s, rate)


static func arm_mends(s: Node, amount: float) -> void:
	for i in arm_part(s):
		var broken: bool = s.hp[i] <= 0.0
		s.heal_module(i, amount)
		if broken and s.hp[i] > 0.0:
			s.arm_raised[i] = Defs.game_time()


## Broken again so soon after the arm put it back: that blow hurts nobody in its
## room (vision, 29 Dec). The arm must never be what kills its own crew.
static func arm_spares(s: Node, i: int) -> bool:
	return s.hp[i] <= 0.0 and Defs.game_time() - float(s.arm_raised.get(i, -INF)) < BROKEN_WAITS


## What the dock's arm mends next: [part], [] = nothing. A part shot down a moment ago
## waits: mended by 10 HP at a time it broke again every second, and that killed
## whoever stood in its room (29 Dec).
static func arm_part(s: Node) -> Array:
	var now := Defs.game_time()
	return worst_parts(s, 1, s.broke_at.keys().filter(func(i: int) -> bool: return s.hp[i] <= 0.0 and now - float(s.broke_at[i]) < BROKEN_WAITS))


const BROKEN_WAITS := 10.0   # s the dock's arm leaves a part alone that was just shot down


## The n most damaged parts of a ship, by share of their HP, worst first.
static func worst_parts(s: Node, n: int, but := []) -> Array:
	var out := []
	for k in n:
		var worst := -1
		var worst_f := 1.0
		for i in s.hp.size():
			if s.max_hp[i] <= 0.0 or s.hp[i] >= s.max_hp[i] or s.ghost[i] or i in out or i in but:
				continue
			var f: float = s.hp[i] / s.max_hp[i]
			if f < worst_f:
				worst_f = f
				worst = i
		if worst >= 0:
			out.append(worst)
	return out


# --- Elimination and the win --------------------------------------------------------

func _check_elimination() -> void:
	if clock < 5.0:
		return
	for t in teams:
		if out.has(t):
			continue
		var alive := false
		for id in arena.ships:
			var s = arena.ships[id]
			if s.team == t and s.alive:
				alive = true
				break
		if not alive:
			_eliminate(t, "no ships and no bases left")
		else:
			_step_dark(t)
	var left := []
	for t in teams:
		if not out.has(t):
			left.append(t)
	if left.size() <= 1:
		winner = left[0] if left.size() == 1 else -1
		arena.log_event("match_won", {"team": winner, "minutes": snappedf(clock / 60.0, 0.1)})
		_sync_all()
		_show_end()


## No ship, no spare and no hangar is an out (G, 9 Dec), and a hangar is an
## Outpost whose yard can still print (vision 25 Dec): a yard and power. That
## is not an end at once (vision 23 Dec): the team has DARK_OUT to change that, then it is out. The clock
## stops the moment power is back or it owns a ship. Only that team is told;
## the others see a dark Outpost if they come and look. A stolen Core has no
## part in this: a team with power or a ship never gets this clock.
const DARK_OUT := 300.0
const DARK_WAY := "Restart a reactor or launch a ship."
const YARD_WAY := "Mend the yard or launch a ship."
var dark_ends: Dictionary = {}   # team -> clock at which it is out (clients: own team only)

func _step_dark(t: int) -> void:
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team == t and s.alive and (not is_base(s) or (s.has_power() and s.count_alive("yard") > 0)):   # a field post prints no ship
			if dark_ends.erase(t):
				_sync_all()
			return
	if not dark_ends.has(t):
		dark_ends[t] = clock + float(Net.settings.get("dark_out_secs", DARK_OUT))
		_sync_all()
	elif clock >= dark_ends[t]:
		var secs := float(Net.settings.get("dark_out_secs", DARK_OUT))
		_eliminate(t, "no ships and no working yard for %d minutes" % roundi(secs / 60.0))


func _my_dark_team() -> int:
	return maxi(0, arena.eyes(multiplayer.get_unique_id())) if arena.crew.has(multiplayer.get_unique_id()) else 0


## The team's own warning: [line, second line], or [] while all is well.
func dark_lines(team: int) -> Array:
	if not dark_ends.has(team) or out.has(team) or winner != -2:
		return []
	var left := maxi(0, ceili(float(dark_ends[team]) - clock))
	return ["YOUR TEAM IS OUT IN %d:%02d · no ships, no working yard" % [left / 60, left % 60], _dark_way(team)]


## What the team can still do. With nobody alive and no medbay to wake in,
## no one can reach a reactor: only the yard, which the dead can open.
func _dark_way(team: int) -> String:
	for p in arena.crew:
		if arena.crew[p].team == team and BotBoard.person(arena.crew[p]) and float(arena.crew[p].get("dead", 0.0)) <= 0.0:
			return _reach_way(team)
	var yard := false
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team == team and s.alive and is_base(s):
			if Respawn.station(s).part >= 0:
				return _reach_way(team)
			yard = yard or s.count_alive("yard") > 0
	return "Print a ship in the yard (Y)." if yard else "Nobody can wake and the yard is broken."


## What hands can mend: the yard where a reactor still runs, else the reactor.
func _reach_way(team: int) -> String:
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team == team and s.alive and is_base(s) and s.has_power() and "yard" in s.types:
			return YARD_WAY
	return DARK_WAY


func _eliminate(t: int, why: String) -> void:
	if out.has(t):
		return
	dark_ends.erase(t)
	out[t] = why
	out_order.append(t)
	arena.log_event("team_out", {"team": t, "why": why})
	_let_go_cores(t)
	for peer in arena.crew:
		var c: Dictionary = arena.crew[peer]
		if out.has(int(c.team)) and (int(c.team) == t or int(c.get("eyes", -1)) == t):
			c["eyes"] = _eyes_for(peer)
	arena._sync_crew.rpc(arena.crew)
	_core_sound(t, "", "team_out" if teams - out.size() > 1 else "team_out_last", -1, t)
	told_all += 1
	for of in teams:
		_told_at[of] = clock
	for peer in arena.crew:
		var team := _peer_team(peer)
		arena._tile_notice_to(peer, "YOUR TEAM IS OUT" if team == t else "%s IS OUT" % Clarity.TEAM_NAMES[t % 4], CoreWords.cause(t, why, team))
	if arena.ships.values().any(func(s): return s.alive and s.team == t and not is_base(s) and s.get("stowed") != true):
		get_tree().create_timer(5.0).timeout.connect(func():
			if winner == -2:
				_announce_all("FREE TO TAKE", "%s's ships stand without crew" % Clarity.TEAM_NAMES[t % 4], arena.crew.keys().filter(func(p): return out.has(_peer_team(p)))))
	if arena.crew.is_empty():
		print("[match] %s IS OUT: %s" % [Clarity.TEAM_NAMES[t % 4], why])


## Whatever this team stole lies loose where it was, its clock stopped: aboard
## a ship of its, in its vault, or still loose from its hands.
func _let_go_cores(t: int) -> void:
	for ot in cores:
		var c: Dictionary = cores[ot]
		if ot == t:
			continue
		var s = arena.ships.get(int(c.get("carrier", 0)))
		if (c.state == "captured" and int(c.holder) == t) or (c.state == "carried" and s != null and s.team == t):
			_drop_core(ot, c.pos, "%s is out" % Clarity.TEAM_NAMES[t % 4])
		if int(c.get("holder", -1)) == t:
			c.holder = -1


## Host: this watcher sees with that team's eyes from now on.
func watch(peer: int, team: int) -> bool:
	if not out.has(int(arena.crew[peer].team)) or team < 0 or team >= teams or out.has(team):
		return false
	arena.crew[peer]["eyes"] = team
	if peer != 1:
		_sync.rpc_id(peer, _state(team))
	return true


## The first team a watcher sees with: whose ship is nearest to where they
## last were (in the same system), else the first one still in.
func _eyes_for(peer: int) -> int:
	var c: Dictionary = arena.crew[peer]
	var own = arena.ships.get(int(c.get("ship", 0)) if int(c.get("ship", 0)) != 0 else int(c.get("walk", 0)))
	if own == null:
		own = arena.ships.get(int(c.get("last_ship", 0)))
	var best := -1
	var near := INF
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or s.team < 0 or s.team >= teams or out.has(s.team) or is_base(s) or s.stowed:
			continue
		var far := 1e12 + float(s.team)
		if own != null and is_instance_valid(own) and arena.same_system(own, s):
			far = s.global_position.distance_to(own.global_position)
		if far < near:
			near = far
			best = s.team
	if best < 0:
		for t in teams:
			if not out.has(t):
				return t
	return best


func _show_end() -> void:
	if _hud:
		_hud.show_end()
		EndSound.over(self, winner)


## "5 min", "4:20 min".
static func in_minutes(secs: float) -> String:
	var n := roundi(secs)
	return "%d min" % (n / 60) if n % 60 == 0 else "%d:%02d min" % [n / 60, n % 60]


## `but`: people who are told in other words.
func _announce_all(title: String, text: String, but := []) -> void:
	told_all += 1
	for t in teams:
		_told_at[t] = clock
	for peer in arena.crew:
		if peer in but:
			continue
		var t := int(arena.crew[peer].get("team", -1))
		if out.has(t) and not title.ends_with(" IS OUT"):
			t = -1   # a watcher belongs to nobody any more: the plain news
		arena._tile_notice_to(peer, own_words(title, t), own_words(text, t))
	if arena.crew.is_empty():
		print("[match] %s: %s" % [title, text])


## Match news as a member of `team` reads it: their own team is never told by
## its colour ("BLUE CORE is loose"), it is YOUR CORE (vision, 24 Dec).
static func own_words(text: String, team: int) -> String:
	if team < 0:
		return text
	var n: String = Clarity.TEAM_NAMES[team % 4]
	for r: Array in [["THE %s CORE", "YOUR CORE"], ["The %s CORE", "YOUR CORE"], ["the %s CORE", "YOUR CORE"], ["%s CORE", "YOUR CORE"], ["A %s boarder", "Your boarder"], ["The %s ", "Your "], ["the %s ", "your "], ["%s's ", "your "], ["aboard %s ", "aboard your "],
			["%s IS ", "YOUR TEAM IS "], ["%s is out", "Your team is out"], ["%s took", "Your team took"], ["%s has ", "Your team has "]]:
		text = text.replace(r[0] % n, r[1])
	text = text.replace("%s SHIPS " % n, "YOUR SHIPS ")
	return text.replace("%s " % n, "Your ")


# --- Bot strategy (ships with no human aboard) --------------------------------------
# Guard home early; from bot_raid_minute on, raid the nearest enemy home and go
# for its vault; fetch loose Cores; carry Cores home. Fights on the way are
# Bot.think's job (it takes over whenever an enemy is in range).

func _bot_navigate(s: Node, _delta: float) -> void:
	var st: Dictionary = _bot_state.get(s.ship_id, {"goal": "guard", "at": -99.0})
	if clock - st.at > 2.0 or (st.goal == "fetch" and carried_core(s.ship_id) >= 0):   # got it: leave at once
		st = _bot_decide(s)
		if galaxy.rots(s, int(st.get("sys", galaxy.ship_system(s)))):
			st = _bot_guard(s)
		st.at = clock
		_bot_state[s.ship_id] = st
	_raid_aim(s, st)
	var target = arena.ships.get(s.target_id)
	# A target the team cannot see is no fight (Bot.think drops it): two
	# Vanguards hung 600 m from a base in a dark cloud, neither flying nor firing.
	var fighting: bool = target != null and target.alive and target.global_position.distance_to(s.global_position) < Bot.ENGAGE_RANGE * 1.6 and Bot.sees(s, target, arena)
	fighting = fighting or s.has_meta("bench_apart")   # the raid bench: this pilot faces a silent post like a person does
	# An escort stays with its carrier: no siege on the way, no chase out of sight.
	if fighting and st.goal == "escort" and (is_base(target) or (_off_carrier(s, st) > ESCORT_LOOSE and not st.get("pest", false)) or st.has("takes")):
		fighting = false
	# On the way with a Core or to one a beam or line of its own would only
	# anchor it: a raider towed the whole Outpost behind it at 2 m/s.
	if st.goal == "carry" or (st.goal == "fetch" and _fetches(s, st)):
		s.set_meta("let_go", true)
		if not arena._has_human(s.ship_id):
			s.tractor_on = ""
			ShipSystems.hook_release(s, arena, "let go")
	if fighting and not st.goal in ["carry", "mend"] and not (st.goal == "fetch" and _fetches(s, st)):
		return
	var dest: Vector3 = st.get("dest", s.global_position)
	var here: int = galaxy.ship_system(s)
	var there: int = int(st.get("sys", here))   # every goal names its system (stacked space)
	if here != there:
		var path: Array = galaxy.route(here, there, s)
		if path.is_empty():
			return
		dest = galaxy.jump_point(here, path[0])
		if s.global_position.distance_to(dest) < Galaxy.JUMP_RANGE * 0.8:
			# Slow down and line up out through the lane, then jump (G: no odd turns).
			var dep: Array = galaxy.depart_helm(s, path[0])
			var h: Dictionary = dep[0]
			if "jump_charge" in s and ShipSystems.can_jump_size(s) == "":
				# The real jump drive (systems.gd): a press starts the charge.
				if dep[1] and s.jump_charge <= 0.0 and clock - st.get("pressed", -99.0) > 3.0:
					s.jump_target = path[0]
					h["jump"] = s._jump_seen + 1
					st["pressed"] = clock
			elif dep[1] and not galaxy.jumping.has(s.ship_id):
				galaxy.begin_jump(s, path[0])
			s.inputs["helm"] = h
			return
	var stop := 120.0 if st.goal == "guard" else 20.0
	_steer(s, dest, stop, GATE_CRUISE if here != there or st.goal in ["carry", "escort", "mend"] or s.has_meta("board_trip") else LOOK_CRUISE if st.get("round", false) else 1500.0)   # a Core crawls by hand


## The Outpost this ship is raiding right now, or null: the one its goal names,
## or the one its team's raid went in on while it fights beside it.
func _raid_base(s: Node, st: Dictionary) -> Node:
	var r: Dictionary = _raids.get(s.team, {})
	var id := int(st.get("base", 0)) if st.goal in ["raid", "strike"] else (int(r.base) if r.get("go", false) else 0)
	var b = arena.ships.get(id)
	return b if b and is_instance_valid(b) and b.alive and arena.same_system(s, b) else null


## A ship that answers a raid: armed, flown and no miner. A Prospector has a
## small gun: three Rangers shot at one docked behind the Outpost and left the
## vault at 99 % (siege bench 24 Dec). Nor a parked spare or a ship dead in space.
func _fights(e: Node) -> bool:
	return _armed(e) and not is_base(e) and not spares.has(e.ship_id) and not e.stowed and not _adrift(e) and not out.has(e.team) \
			and not (arena.economy and FarmBot.wants(e, arena.economy))


## What a raider shoots at (vision 24 Dec): an armed ship within its reach
## first, then the vault, never a random part of the Outpost. Only ships whose
## goal said "raid" used to aim at the vault, and most were "hunting" beside it:
## 4,000 worth of ships shot at an Outpost for 13 minutes and left its vault at 70 %.
func _raid_aim(s: Node, st: Dictionary) -> void:
	if not st.goal in ["raid", "hunt", "strike"]:
		return
	var b := _raid_base(s, st)
	if b == null or not _armed(s):
		return
	if arena._has_human(s.ship_id) and s.target_id != b.ship_id:
		return   # whoever is aboard picked another target
	var foe = null
	var near := maxf(Bot.ENGAGE_RANGE, Bot.engage_range(s, "helm"))
	for id in galaxy.contacts.get(s.team, []):
		var e = arena.ships.get(id)
		if e == null or not e.alive or e.team == s.team or e.team == Haulers.TRADER_TEAM or e.team == Finds.TEAM \
				or not _fights(e) or not arena.same_space(e, s):
			continue
		var d: float = e.global_position.distance_to(s.global_position) * (0.7 if id == s.target_id else 1.0)
		if d < near:
			near = d
			foe = e
	if foe and not arena._has_human(s.ship_id):
		if s.target_id != foe.ship_id:
			s.target_id = foe.ship_id
			s.target_module = -1
	elif s.global_position.distance_to(b.global_position) < HUNT_RANGE:   # on the way in too: a miner's fight held it there
		s.target_id = b.ship_id
		var vi: int = vault_index(b)
		if s.has_meta("bench_first"):   # the raid bench: these rooms before the vault
			for k in b.types.size():
				if b.types[k] in s.get_meta("bench_first") and b.hp[k] > 0.0:
					vi = k
					break
		if vi >= 0 and b.hp[vi] > 0.0:
			s.target_module = vi


## One ship breaks off a fight for a loose Core close by: its team's nearest
## (QA R19: the raiders fired on at the Outpost and the Core lay there). The
## others keep the enemy busy.
const FETCH_NEAR := 3000.0

func _fetches(s: Node, st: Dictionary) -> bool:
	if s.global_position.distance_to(st.dest) > FETCH_NEAR or galaxy.ship_system(s) != int(st.sys):
		return false
	if _tough_fetches and not _nearest_fetches:
		return _toughest_thief(s, st) == s
	var d := _core_run(s, st.dest)
	for id in arena.ships:
		var o = arena.ships[id]
		if o != s and o.alive and o.team == s.team and not is_base(o) and not spares.has(id) and arena.same_system(o, s) \
				and st_prev(o) == "fetch" and not arena.seat_taken(id, "helm"):
			if o.global_position.distance_to(st.dest) > FETCH_NEAR:
				continue
			var od := _core_run(o, st.dest)
			if od < d or (od == d and id < s.ship_id):
				return false
	return true


static var _tough_fetches := not "--quick-fetches" in OS.get_cmdline_user_args()
const RUN_ALIKE := 1.5   # as quick with the Core, within this

## Seconds with the Core's own limit on speed counted in, holding SHIFT.
func _thief_run(s: Node, at: Vector3) -> float:
	return s.global_position.distance_to(at) / maxf(s.boost_speed(), 0.1) + AWAY / maxf(minf(carrier_speed(s), s.boost_speed()), 0.1)


func _engine_hp(s: Node) -> float:
	return s._thruster_list().reduce(func(sum, e): return sum + (maxf(s.hp[e[0]], 0.0) if e[2].z < 0.0 else 0.0), 0.0)


## Seconds until the robbed team has a ship at its loose Core, as far as this team sees.
func _rival_there(s: Node, at: Vector3) -> float:
	var soon := INF
	for id in galaxy.contacts.get(s.team, []):
		var e = arena.ships.get(id)
		if e and e.alive and e.team != s.team and not is_base(e) and Galaxy.fight_foe(s, e) and arena.same_system(e, s) and e.global_position.distance_to(at) < FETCH_NEAR:
			soon = minf(soon, e.global_position.distance_to(at) / maxf(e.boost_speed(), 0.1))
	return soon


## Of the raiders about as quick with the Core as the quickest: the one whose engines take most.
## Would the others have it first, the first there grabs it (a friend can take it over).
func _toughest_thief(s: Node, st: Dictionary) -> Node:
	var runs := {}
	for o in arena.ships.values():
		if o == s or (o.alive and o.team == s.team and not is_base(o) and not spares.has(o.ship_id) and arena.same_system(o, s) and st_prev(o) == "fetch" \
				and not arena.seat_taken(o.ship_id, "helm") and o.global_position.distance_to(st.dest) <= FETCH_NEAR):
			runs[o] = _thief_run(o, st.dest)
	var quick: float = runs.values().min()
	var best: Node = null
	var there := func(o: Node) -> float: return o.global_position.distance_to(st.dest) / maxf(o.boost_speed(), 0.1)
	var rival := _rival_there(s, st.dest)
	for o in runs:
		if runs[o] <= quick * RUN_ALIKE and (best == null or _engine_hp(o) > _engine_hp(best) or (_engine_hp(o) == _engine_hp(best) and o.ship_id < best.ship_id)):
			best = o
	if best != null and there.call(best) > rival:
		for o in runs:
			if there.call(o) < there.call(best):
				best = o
	return best


## Seconds until this ship has the Core AWAY m from where it lies, with the engines it
## has left. The nearest used to take it, whatever it flew: at 8 to 15 m/s the Outpost
## shot off its engines in a minute, and only the quick ones got out (vision, 29 Dec).
const AWAY := 1000.0
static var _nearest_fetches := "--nearest-fetches" in OS.get_cmdline_user_args()   # dev: the old way

func _core_run(s: Node, at: Vector3) -> float:
	var d: float = s.global_position.distance_to(at)
	return d if _nearest_fetches else (d + AWAY) / maxf(_forward_speed(s) * 6.0 / Defs.DAMPING, 0.1)


func _bot_decide(s: Node) -> Dictionary:
	var t: int = s.team
	if carried_core(s.ship_id) >= 0:
		if survey and survey.evade.get(s.ship_id, {}).get("core", false):
			return survey.bot_goal(s)   # in hiding and warned: it runs with the Core
		var b := home_base(t)
		if _handovers.get(carried_core(s.ship_id), {}).get("wait", false):
			return {"goal": "carry", "dest": s.global_position, "sys": galaxy.ship_system(s)}   # a friend comes alongside for it
		return {"goal": "carry", "dest": b.global_position if b else s.global_position, "sys": galaxy.ship_system(b if b else s)}
	# Our Core is loose: get it.
	var mine: Dictionary = cores.get(t, {})
	if mine.get("state", "") == "dropped":
		return {"goal": "fetch", "dest": mine.pos, "sys": int(mine.get("sys", galaxy.ship_system(s)))}
	# An enemy Core is loose: grab it.
	for ot in cores:
		if ot != t and cores[ot].state == "dropped" and not out.has(ot):
			return {"goal": "fetch", "dest": cores[ot].pos, "sys": int(cores[ot].get("sys", galaxy.ship_system(s)))}
	var mend := _mend_goal(s)
	if not mend.is_empty():
		return mend
	if arena.economy and TeamBot.loads_warhead(arena.economy, s):
		var load := _to_dock(s, "load")
		if not load.is_empty():
			return load
	var theft := _theft_goal(s)
	if not theft.is_empty():
		return theft
	var party := BotBoard.trip(arena, s, self)
	if not party.is_empty():
		return party
	# Enemy ships our team senses close by in this system: go for them.
	var here_sys: int = galaxy.ship_system(s)
	var prey = null
	var prey_d := HUNT_RANGE
	# A team ready to raid goes for the enemy home, not for every pirate it
	# senses; NPC haulers are never prey for team bots.
	var raid_mode: bool = clock >= float(Net.settings.get("bot_raid_minute", 12.0)) * 60.0 \
			and _armed(s) and (_raid_ready(t, st_prev(s)) or not _beaten(t).is_empty())
	# Who still waits for the fleet lets nobody lure it under the Outpost's guns.
	var shy = arena.ships.get(int(_raids.get(t, {}).get("base", 0))) if raid_mode and not _raids.get(t, {}).get("go", false) else null
	if shy and (not is_instance_valid(shy) or not shy.alive):
		shy = null
	# Who raids leaves the miners alone until the vault is open.
	var raided := _raid_base(s, _bot_state.get(s.ship_id, {"goal": ""})) if raid_mode else null
	if raided and not has_vault(raided):
		raided = null
	for id in galaxy.contacts.get(t, []):
		var e = arena.ships.get(id)
		if e == null or not e.alive or is_base(e) or galaxy.ship_system(e) != here_sys:
			continue
		if out.has(e.team):
			continue   # nobody can fight it: a fleet hunted three empty ships for 36 minutes and raided nobody (28 Dec)
		if raided and not _fights(e):
			continue
		if e.team == Haulers.TRADER_TEAM or e.team == Finds.TEAM or (raid_mode and e.team >= 4):
			continue
		if scout_spares(s, e):
			continue
		if bot_posts and bot_posts.covered(s, e.global_position):
			continue
		if _under_their_guns(s, e):
			continue
		if shy and shy.team == e.team and e.global_position.distance_to(shy.global_position) < GATHER_SHY:
			continue
		var d: float = e.global_position.distance_to(s.global_position)
		if e.team >= 4:
			d *= 1.5   # pirates matter less than the other team
		if d < prey_d:
			prey_d = d
			prey = e
	if prey == null and _armed(s) and not raid_mode:
		# The starless void: a streak is seen from anywhere. Go and look.
		for id in galaxy.void_marks:
			var m: Array = galaxy.void_marks[id]
			var e = arena.ships.get(id)
			if e and e.alive and int(m[4]) == here_sys and int(m[3]) != t and int(m[3]) < 4 and not out.has(e.team) and s.global_position.distance_to(m[0]) < VOID_HUNT and not _outmatched(s, e):
				return {"goal": "hunt", "dest": m[0], "sys": here_sys}
	if prey and _armed(s) and not _outmatched(s, prey):
		return {"goal": "hunt", "dest": prey.global_position, "sys": galaxy.ship_system(prey)}
	# A deep survey: hunters go to the areas it showed, found stragglers move on.
	if survey:
		var sg := survey.bot_goal(s)
		if not sg.is_empty():
			return sg
	var raid_at := float(Net.settings.get("bot_raid_minute", 12.0)) * 60.0
	# One scout per team looks at the systems it has not seen yet.
	if clock < raid_at and _is_scout(s):
		var goal := _scout_dest(s)
		if not goal.is_empty():
			return goal
	# Raid together: armed ships go once the team has a group of them
	# (one ship at a time only feeds the enemy's base guns).
	if clock >= raid_at and _armed(s) and (_raid_ready(t, st_prev(s)) or not _beaten(t).is_empty()):
		var best = null
		var best_hops := 99
		var here: int = galaxy.ship_system(s)
		var beaten := _beaten(t)
		for ot in teams:
			if ot == t or out.has(ot) or not (ot in beaten or _raid_ready(t, st_prev(s), ot)):
				continue
			var b := home_base(ot)
			if b == null:
				continue
			var hops: int = galaxy.route(here, galaxy.ship_system(b)).size()
			if hops < best_hops:
				best_hops = hops
				best = b
		if best:
			if not best.team in beaten and not _raid_together(s, best):
				if bot_posts:
					var pf := bot_posts.first(s, best)
					if not pf.is_empty():
						return pf
				return {"goal": "gather", "dest": _gather_place(t, best) + _beside(s), "base": best.ship_id, "sys": galaxy.ship_system(best)}
			return {"goal": "raid", "dest": best.global_position, "base": best.ship_id, "sys": galaxy.ship_system(best)}
	var home := home_base(t)
	if home:
		if bot_posts:
			var pg := bot_posts.goal(s)
			if not pg.is_empty():
				return pg
		var trip := _patrol(s, home)
		if not trip.is_empty():
			return trip
	return _bot_guard(s)


func _bot_guard(s: Node) -> Dictionary:
	var home := home_base(s.team)
	if home:
		var a := float(s.ship_id) * 1.7 + clock * 0.02
		return {"goal": "guard", "dest": galaxy.inside(galaxy.ship_system(home), home.global_position + Vector3(cos(a), 0.1, sin(a)) * 450.0), "sys": galaxy.ship_system(home)}
	var last := _last_hunt(s)
	if not last.is_empty():
		return last
	return {"goal": "idle", "dest": s.global_position, "sys": galaxy.ship_system(s)}


## A Core on its way (soak 24 Dec: nobody chased a thief and nobody flew with
## one). Its owners' armed ships hunt the carrier, whom everybody can see, but
## for those in a raid under way; once it is in the thief's vault all of them
## go there at once, for the clock runs. The thief's two nearest armed ships
## fly with it.
const ESCORTS := 2
const ESCORT_LOOSE := 1200.0  # m from it at which an escort breaks off a fight
const ESCORT_FROM := 6000.0   # m from the carrier in which a ship joins it

func _theft_goal(s: Node) -> Dictionary:
	if not _armed(s) or _adrift(s) or _has_person(s.team):
		return {}   # for bot teams only: people decide for themselves
	var mine: Dictionary = cores.get(s.team, {})
	if mine.get("state", "") in ["carried", "captured"] and _keeps_home(s):
		return {}
	if mine.get("state", "") == "carried":
		var thief = arena.ships.get(int(mine.carrier))
		var raiding: bool = _raids.get(s.team, {}).get("go", false) and st_prev(s) == "raid"
		if thief and thief.alive and thief.team != s.team and not raiding:
			return {"goal": "hunt", "dest": thief.global_position, "sys": galaxy.ship_system(thief)}
	elif mine.get("state", "") == "captured":
		var b = arena.ships.get(int(mine.base))
		if b and b.alive and b.team != s.team and _trip_secs(s, b) < float(mine.countdown):
			return {"goal": "raid", "dest": b.global_position, "base": b.ship_id, "sys": galaxy.ship_system(b)}
	for ot in cores:
		if ot == s.team or cores[ot].state != "carried":
			continue
		var c = arena.ships.get(int(cores[ot].carrier))
		if c and c.alive and c.team == s.team and c != s and _escorts(s, c):
			return _escort_goal(s, c)
	return {}


## An escort flies the carrier's own way, gates and all: beside it at its pace,
## behind it at full speed. (It used to steer for the carrier itself and brake
## for it, 5 to 10 km behind the whole way.) Ahead of it, it waits, also when it
## came through the gate first: it used to jump back to the carrier, which was
## just coming. In cruise it may be further ahead: stopping there costs 25 km.
const ESCORT_BEHIND := 1500.0        # m behind it at which it hurries
const ESCORT_AHEAD := 800.0
const ESCORT_AHEAD_CRUISE := 6000.0
static var _escorts_wait := "--escorts-wait" in OS.get_cmdline_user_args()   # dev: the old way

func _escort_goal(s: Node, c: Node) -> Dictionary:
	var there: int = galaxy.ship_system(c)
	var here: int = galaxy.ship_system(s)
	var st := {"goal": "escort", "with": c.ship_id, "dest": c.global_position + _beside(s) * 0.3, "sys": there}
	for t in _handovers:
		if int(_handovers[t].to) == s.ship_id:
			st["takes"] = true
			return st   # it comes alongside for the Core
	var way: Dictionary = _bot_state.get(c.ship_id, {})
	if way.get("goal", "") != "carry":
		return st
	# Who stops its cruise is shot at first: that is what an escort is for.
	var foe := _blocks(c, not _nearest_fetches and _under_guns(c)) if here == there else null   # beside an Outpost a miner holds up nobody: it is the Outpost
	if foe:
		st.dest = foe.global_position
		if s.target_id != foe.ship_id and not arena._has_human(s.ship_id):
			s.target_id = foe.ship_id
			s.target_module = -1
		return st
	# Who keeps the escort itself from cruising is its next target: two Rangers
	# crept after a carrier for eight minutes with their guns on the Outpost and
	# one Dart at their heels (28 Dec). Out of the Outpost's reach it turns and
	# fights it: at the same speed nobody shakes off anybody.
	var pest := _blocks(s, not _nearest_fetches and _under_guns(s))
	if pest and s.target_id != pest.ship_id and not arena._has_human(s.ship_id) and not _pest_free:
		s.target_id = pest.ship_id
		s.target_module = -1
	st["pest"] = pest != null and not _pest_free and not _under_guns(s)
	var path: Array = galaxy.route(there, int(way.sys))
	if here != there:
		if here in path:
			st.dest = s.global_position
			st.sys = here
		return st
	var to: Vector3 = way.dest if path.is_empty() else galaxy.jump_point(there, path[0])
	var ahead: float = c.global_position.distance_to(to) - s.global_position.distance_to(to)
	st["pace"] = ahead > -ESCORT_BEHIND
	if ahead > ESCORT_AHEAD_CRUISE and int(c.cruise_state) != 2 and not _escorts_wait:
		return st   # far ahead of one that crawls: back to it (vision 25 Dec; one waited 57 km off)
	if ahead > (ESCORT_AHEAD_CRUISE if int(c.cruise_state) == 2 else ESCORT_AHEAD) and (_pest_free or not _under_guns(s)):
		st.dest = s.global_position   # never beside an enemy Outpost: it could not cruise when its carrier does
	else:
		st.dest = way.dest + (_beside(s) if path.is_empty() else Vector3.ZERO)
		st.sys = way.sys
	return st


static var _pest_free := "--escorts-pestered" in OS.get_cmdline_user_args()   # shows what it was before

## An enemy Outpost is so close that this ship cannot cruise.
func _under_guns(s: Node) -> bool:
	return galaxy.contacts.get(s.team, []).any(func(id):
		var e = arena.ships.get(id)
		return e != null and e.alive and is_base(e) and e.team != s.team and not out.has(e.team) and arena.same_system(e, s) and e.global_position.distance_to(s.global_position) < Galaxy.CRUISE_BLOCK_RANGE and not ShipSystems.spent_base(e))


## The nearest enemy ship so close to this one (a Core carrier, an escort) that it cannot cruise.
## `fighters`: only ships that fight. The robbed team's miners at their own dock stopped every
## hand-over beside an Outpost, and the escorts shot at them (vision, 29 Dec).
func _blocks(c: Node, fighters := false) -> Node:
	var foe = null
	var near: float = Galaxy.CRUISE_BLOCK_RANGE
	for id in galaxy.contacts.get(c.team, []):
		var e = arena.ships.get(id)
		if e and e.alive and not is_base(e) and Galaxy.fight_foe(c, e) and arena.same_system(e, c) and e.global_position.distance_to(c.global_position) < near and (not fighters or _fights(e)):
			near = e.global_position.distance_to(c.global_position)
			foe = e
	return foe


## Of more than two armed ships the one nearest to the Outpost stays there.
func _keeps_home(s: Node) -> bool:
	var home := home_base(s.team)
	if home == null or not arena.same_system(s, home):
		return false
	var d: float = s.global_position.distance_to(home.global_position)
	var n := 0
	for id in arena.ships:
		var o = arena.ships[id]
		if not o.alive or o.team != s.team or is_base(o) or spares.has(id) or not _armed(o) or _adrift(o):
			continue
		n += 1
		if o != s and arena.same_system(o, home):
			var od: float = o.global_position.distance_to(home.global_position)
			if od < d or (od == d and id < s.ship_id):
				return false
	return n > 2


## About how long a bot needs to a base (24 Dec: a Dart home over three
## systems: 375 km in 420 s of cruise, a minute at every gate).
func _trip_secs(s: Node, b: Node) -> float:
	var here: int = galaxy.ship_system(s)
	var way: Array = galaxy.route(here, galaxy.ship_system(b))
	if way.is_empty():
		return s.global_position.distance_to(b.global_position) / 900.0
	return s.global_position.distance_to(galaxy.jump_point(here, way[0])) / 900.0 + way.size() * 200.0


func _off_carrier(s: Node, st: Dictionary) -> float:
	var c = arena.ships.get(int(st.get("with", 0)))
	return s.global_position.distance_to(c.global_position) if c and arena.same_system(s, c) else INF


func _escorts(s: Node, c: Node) -> bool:
	if st_prev(s) == "escort":
		return true
	if not arena.same_system(s, c) or s.global_position.distance_to(c.global_position) > ESCORT_FROM:
		return false
	var n := 0
	for id in arena.ships:
		var o = arena.ships[id]
		if o != s and o != c and o.alive and o.team == s.team and st_prev(o) == "escort":
			n += 1
	return n < ESCORTS


## A team without an Outpost (economy's soak 24 Dec: both had lost theirs, each
## carried the other's Core, and nobody moved for the last eight minutes). Its
## armed ships go for the enemy that carries their Core, whom everybody can
## see, or, when no enemy has a home either, look for one system by system.
## Alone without a home against a team that has one, they stay hidden.
func _last_hunt(s: Node) -> Dictionary:
	if not _armed(s) or _adrift(s):
		return {}
	var mine: Dictionary = cores_for(s.team).get(s.team, {})
	var thief = arena.ships.get(int(mine.get("carrier", 0))) if mine.get("state", "") == "carried" else null
	if thief and is_instance_valid(thief) and thief.alive and thief.team != s.team:
		return {"goal": "hunt", "dest": thief.global_position, "sys": galaxy.ship_system(thief)}
	for ot in teams:
		if ot != s.team and not out.has(ot) and home_base(ot):
			return {}
	var open: Array = galaxy.data.systems.filter(func(sy): return not galaxy.no_entry(sy.id))
	if open.is_empty():
		return {}
	# All of them to the same place, a new one every leg.
	var leg := int(clock / PATROL_LEG)
	var sys: int = open[leg % open.size()].id
	return {"goal": "hunt", "dest": _place_in(sys, leg) + _beside(s), "sys": sys}


## Raiders go in together (soak 23 Dec: a fleet of 3,000 raided for 16 minutes
## and arrived one ship at a time, minutes apart, for the Outpost to pick off).
## They meet GATHER_OUT short of the Outpost, on the side they come from, and
## go once most of the fleet is there and worth a raid, or the first has waited
## long enough and half a raid is there. While any of them is still at it, latecomers fly straight in.
const GATHER_OUT := 9000.0     # m from the Outpost (it senses 4 km)
const GATHER_NEAR := 1500.0    # m round the place that count as there
const GATHER_IN := 1500.0      # m from the Outpost: under its guns, already at it
const GATHER_SHY := 6000.0     # m round the Outpost where who still gathers hunts nobody
const GATHER_SHARE := 0.6      # of the armed value of all who raid
const GATHER_WAIT := 480.0     # s the first one waits at most (a Lancer jumps 5 min after a Mosquito)
var _raids: Dictionary = {}    # team -> {"base", "since" (-1 = nobody there), "go"}

func _beside(s: Node) -> Vector3:
	return Vector3(160, 0, 0).rotated(Vector3.UP, float(s.ship_id) * 1.7)


func _gather_place(t: int, b: Node) -> Vector3:
	return gather_at(t, b.global_position, galaxy.ship_system(b))


func gather_at(t: int, target: Vector3, there: int) -> Vector3:
	var home := home_base(t)
	var path: Array = galaxy.route(there, galaxy.ship_system(home)) if home else []
	var from: Vector3 = galaxy.jump_point(there, path[0]) if not path.is_empty() else (home.global_position if home and galaxy.ship_system(home) == there else target + Vector3.FORWARD)
	var dir: Vector3 = from - target
	dir.y = 0.0
	return galaxy.inside(there, target + dir.normalized() * GATHER_OUT)


static var _half_raids := "--half-raids" in OS.get_cmdline_user_args()   # dev: the old way

func _raid_together(s: Node, b: Node) -> bool:
	if "--no-gather" in OS.get_cmdline_user_args():
		return true   # the old way, to show that --bots-gather-test catches it
	var r: Dictionary = _raids.get(s.team, {})
	if int(r.get("base", 0)) != b.ship_id:
		r = {"base": b.ship_id, "since": -1.0, "go": false}
		_raids[s.team] = r
	if arena.same_system(s, b) and s.global_position.distance_to(b.global_position) < GATHER_IN and (r.go or _half_raids):
		return true   # who comes close by chance waits with the others, it used to raid alone
	var place := _gather_place(s.team, b)
	var all := 0.0
	var there := 0.0
	var at_it := false
	for id in arena.ships:
		var o = arena.ships[id]
		if not o.alive or o.team != s.team or is_base(o) or spares.has(id) or _adrift(o):
			continue
		var here: bool = arena.same_system(o, b)
		# Who went in and chases a miner there is still at it (a raid was
		# called off after 20 s because all of them did, soak 24 Dec).
		at_it = at_it or here and st_prev(o) in ["raid", "hunt"]
		if not (o == s or st_prev(o) in ["raid", "gather"]):
			continue
		if not here and ShipSystems.can_jump_size(o) != "":
			continue   # its jump drive is shot out: nobody waits for it
		var w := _raid_worth(o)
		all += w
		if here and o.global_position.distance_to(place) < GATHER_NEAR:
			there += w
	if r.go:
		if not at_it and clock - float(r.went) > 20.0:
			r.go = false   # beaten off: the next ones gather anew
			r.since = -1.0
		return r.go
	if there <= 0.0:
		r.since = -1.0
	elif float(r.since) < 0.0:
		r.since = clock
	# Worth the whole raid, not just most of who set out: a 500 ship went in
	# alone while the rest of its fleet was hunting (soak 24 Dec).
	var waited: bool = r.since >= 0.0 and clock - float(r.since) > GATHER_WAIT
	var need := _raid_need(s.team, b.team)
	r.go = there >= maxf(all * GATHER_SHARE, need) or waited and there >= (need * 0.5 if _half_raids else need)
	if waited and not r.go and not _half_raids:
		_off[s.team] = clock
		r.since = -1.0
		arena.log_event("raid_called_off", {"team": s.team, "worth": int(there), "need": int(need)})
	if r.go:
		r["went"] = clock
		arena.log_event("raid_goes_in", {"team": s.team, "worth": int(there), "of": int(all), "waited": int(clock - float(r.since))})
	return r.go


## Between guarding and raiding (vision 23 Dec): a team too small to raid sat at
## home for half an hour. From minute 8 (knob "bot_patrol_minute") one armed ship
## in three stays, the others go out together: the field their miners work, then
## the places people go in the system half way to the enemy. Both teams keep the
## same clock, so that is where they meet. Every fourth trip is a look at the
## enemy's Outpost from outside its guns: only that tells a team that the enemy
## has no armed ship left (_beaten). An enemy near home calls them back.
const PATROL_MINUTE := 8.0
const PATROL_LEG := 240.0        # s per place
# No field post may stand within 3,500 m of an Exchange and a ship senses 3,000:
# from the stop itself nobody would ever see one. So the patrol flies round it.
const LOOK_ROUND := 2500.0       # m from the Exchange to the point it steers for ...
const LOOK_AHEAD := 0.7          # ... rad ahead of it: the ship itself flies about 1,900 m out
const LOOK_TIME := 75.0          # s, once round
const LOOK_CRUISE := 400.0       # and in cruise all the way: by hand a Ranger does 9 m/s
const PATROL_BACK := 6000.0      # m from the Outpost
const PATROL_LOOK := 2400.0      # m from the enemy's Outpost at most (closer where
                                 # weather cuts sensors, never within its guns)

func _patrol(s: Node, home: Node) -> Dictionary:
	if clock < float(Net.settings.get("bot_patrol_minute", PATROL_MINUTE)) * 60.0 or not _armed(s):
		return {}
	for id in galaxy.contacts.get(s.team, []):
		var e = arena.ships.get(id)
		if e and e.alive and e.team < teams and e.team != s.team and not out.has(e.team) and arena.same_system(e, home) \
				and e.global_position.distance_to(home.global_position) < PATROL_BACK:
			return {}
	var fleet := bot_fleet(s.team)
	if fleet.find(s.ship_id) < home_guard(fleet.size()):
		return {}
	var leg := int(clock / PATROL_LEG)
	if leg % 4 == 3 or _look_on(s.team):
		leg = leg - leg % 4 + 3   # a look goes on until somebody has looked
	if saves_up(s.team) and leg % 4 != 3:
		return {}   # only the look at the enemy's Outpost is left: it may be beaten
	var beside := _beside(s)
	var own: Node = bot_posts.own_post(s.team) if bot_posts and leg % 8 == 1 else null
	if own:
		return {"goal": "patrol", "dest": own.global_position + beside * 2.0, "sys": galaxy.ship_system(own)}
	if leg % 4 == 0 and arena.economy:
		for id in arena.ships:
			var m = arena.ships[id]
			if m.alive and m.team == s.team and FarmBot.wants(m, arena.economy) and m.global_position.distance_to(home.global_position) > 1000.0:
				return {"goal": "patrol", "dest": m.global_position + beside, "sys": galaxy.ship_system(m)}
	var way: Array = []
	var them: Node = null
	for ot in teams:
		var b := home_base(ot) if ot != s.team and not out.has(ot) else null
		if b and leg % 4 == 3 and not galaxy.is_known(s.team, galaxy.ship_system(b)):
			continue   # nobody of the team has found that home yet
		if b:
			var r: Array = galaxy.route(galaxy.ship_system(home), galaxy.ship_system(b), s)
			if not r.is_empty() and (way.is_empty() or r.size() < way.size()):
				way = r
				them = b
	if way.is_empty():
		return {}
	if leg % 4 == 3:
		var off: Vector3 = s.global_position - them.global_position if arena.same_system(s, them) else Vector3.FORWARD
		off.y = 0.0
		var there: int = galaxy.ship_system(them)
		var sight: float = Galaxy.SENSOR_RANGE
		if galaxy.phenomena:
			sight = minf(sight * galaxy.phenomena.sensor_mult(them.global_position, there), galaxy.phenomena.sight_limit(them.global_position, there))
		if arena.same_system(s, them):
			sight = minf(sight, galaxy.sensor_range(s))
		var far := clampf(sight * 0.8, them.radius + HOME_GUNS + 200.0, PATROL_LOOK)
		if not _looks_out.has(s.team):
			_looks_out[s.team] = {"on": them.team, "from": clock}
		return {"goal": "look", "dest": them.global_position + off.normalized() * far + beside, "sys": galaxy.ship_system(them)}
	var mid: int = way[(way.size() - 1) / 2] if way.size() > 1 else galaxy.ship_system(home)
	var places := bot_places(mid)
	if places.is_empty():
		return {}
	# Once a round past the Exchange, where everybody comes by; the other trips
	# go on through all the other stops (a system has up to 40 of them).
	var stop := 0
	if "--old-patrol" in OS.get_cmdline_user_args():   # to measure what the Exchange stop changes
		stop = leg % places.size()
	elif leg % 4 != 1 and places.size() > 1 and not (leg % 4 == 2 and bot_posts and _look_owed(s, mid, places[0], leg / 4)):
		stop = 1 + (leg / 4 * 2 + leg % 4 / 2) % (places.size() - 1)
	var round := Vector3.ZERO
	if stop == 0 and leg % 4 in [1, 2] and bot_posts and _look_owed(s, mid, places[0], leg / 4) and galaxy.ship_system(s) == mid:
		round = (s.global_position - places[0]) * Vector3(1, 0, 1)   # always a bit ahead of the ship, so it keeps its speed
		round = (round if round.length() > 1.0 else Vector3.BACK).normalized().rotated(Vector3.UP, LOOK_AHEAD) * LOOK_ROUND
	return {"goal": "patrol", "dest": galaxy.inside(mid, places[stop] + beside + round), "sys": mid, "round": round != Vector3.ZERO}


## A trip lasts 4 minutes, the way to an enemy's Outpost 5 to 8: every look was
## called home before it got there. Nobody ever learnt that an enemy had no guns
## and no armed ship left, and a team saved up for a whole Outpost while a ruin
## stood there (29 Dec 2026, map 7, minutes 78 to 120).
const LOOK_MOST := 900.0   # s a look may take, there and all
var _looks_out: Dictionary = {}   # team -> {"on": enemy team, "from": clock it set out}
static var _short_look := "--old-look" in OS.get_cmdline_user_args()   # dev: the old way

func _look_on(t: int) -> bool:
	var l: Dictionary = _looks_out.get(t, {})
	if l.is_empty() or _short_look:
		return false
	var seen: Array = _stands.get(t, {}).get(l.on, [0.0, -1.0])
	if seen[1] > l.from and not l.has("seen"):
		l["seen"] = clock
	if out.has(l.on) or clock - l.from > LOOK_MOST or l.has("seen") and clock - l.seen > BEATEN_LOOK + 5.0:
		if clock / PATROL_LEG - floorf(clock / PATROL_LEG / 4.0) * 4.0 < 3.0:   # not twice in one turn
			_looks_out.erase(t)
		return false
	return true


## The team still owes its look round the Exchange of this turn. From home it is
## 4 to 5 minutes away, one trip lasts 4: patrols turned off to the next stop
## just before they got there, and in 6 of 8 matches nobody ever saw a post
## (24 Dec). So the trip after it goes on until somebody has flown round once.
func _look_owed(s: Node, mid: int, shop: Vector3, turn: int) -> bool:
	var l: Dictionary = _shop_looks.get(s.team, {})
	if l.get("turn", -1) != turn:
		l = {"turn": turn, "since": INF}
		_shop_looks[s.team] = l
	if l.since == INF and galaxy.ship_system(s) == mid and s.global_position.distance_to(shop) < LOOK_ROUND * 1.2:
		l.since = clock
		arena.log_event("post_look", {"team": s.team})
	return clock - l.since < LOOK_TIME


## The armed ships of a team that bots fly (ids in order), and how many of
## them stay at home while the others go out.
func bot_fleet(t: int) -> Array:
	var fleet: Array = arena.ships.keys().filter(func(id): return arena.ships[id].alive and arena.ships[id].team == t \
			and not is_base(arena.ships[id]) and not spares.has(id) and _armed(arena.ships[id]) and _bot_flies(arena.ships[id]))
	fleet.sort()
	return fleet


static func home_guard(n: int) -> int:
	return maxi(1, ceili(n / 3.0))


const HUNT_RANGE := 3000.0
const RAID_VALUE := 2600.0   # one frigate or three corvettes break an Outpost (specs/outpost-siege-table.md)


## Has a gun that works. (It used to ask the design: a hunter whose only laser
## was gone flew beside a stolen Core for half an hour, soak 24 Dec.)
static func _armed(s: Node) -> bool:
	for i in s.types.size():
		if s.hp[i] > 0.0 and _is_gun(s.types[i]):
			return true
	return false


static func _is_gun(ty: String) -> bool:
	return Defs.family(ty) in ["laser", "cannon", "rocket"]


## A warship whose last gun is gone goes home to be mended and does nothing
## else until then (vision 24 Dec): close beside its Outpost, where the dock
## works on it.
func _mend_goal(s: Node) -> Dictionary:
	# One that handed its Core over goes there too, until its engines work again.
	var lame: bool = s.has_meta("handed") and engines_left(s) < HANDOVER_ENGINES
	if not lame and (_armed(s) or not Array(s.types).any(func(ty): return _is_gun(ty))) or arena.economy == null or FarmBot.wants(s, arena.economy):
		return {}
	return _to_dock(s, "mend")


func _to_dock(s: Node, goal: String) -> Dictionary:
	var home := home_base(s.team)
	if home == null:
		return {}
	var off: Vector3 = s.global_position - home.global_position if arena.same_system(s, home) else _beside(s)
	return {"goal": goal, "dest": home.global_position + off.normalized() * (home.radius + EconDefs.DOCK_RANGE * 0.5), "sys": galaxy.ship_system(home)}


## Every engine is gone: it only drifts, so no raid counts on it (a Dart hung
## dead in space for ten minutes as part of a fleet, soak 24 Dec).
static func _adrift(s: Node) -> bool:
	return s.count_alive("thruster") == 0


## The team's scout: its lowest-id armed ship that is not a spare.
func _is_scout(s: Node) -> bool:
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team == s.team and o.alive and not is_base(o) and not spares.has(id) and _armed(o) and id < s.ship_id \
				and not (arena.economy and FarmBot.wants(o, arena.economy)):
			return false
	return _armed(s) and not spares.has(s.ship_id)


## Before patrols go out (minute 8) a bot scout away from home looks and starts
## no fight with a team's ship: on map 6 both scouts met one gate from home and
## one was dead at 2:40 (vision 25 Dec: whoever is new has learnt nothing by
## then). Whoever shoots at it gets an answer.
const SCOUT_GRUDGE := 30.0   # s

func scout_spares(s: Node, e: Node) -> bool:
	if clock >= float(Net.settings.get("bot_patrol_minute", PATROL_MINUTE)) * 60.0 or st_prev(s) != "scout" or e.team >= teams or arena._has_human(s.ship_id):
		return false
	var home := home_base(s.team)
	if home and arena.same_system(e, home) and e.global_position.distance_to(home.global_position) < PATROL_BACK:
		return false
	return int(s.get_meta("foe_hit_team", -1)) != e.team or Defs.game_time() - float(s.get_meta("foe_hit_t", -100.0)) > SCOUT_GRUDGE


## A bot team that is too poor for a raid stops feeding single ships to patrols
## and buys corvettes until one is together (vision 25 Dec: on three maps of
## twelve both teams lost shuttles one by one, saving for a frigate, till the
## end). It starts after two ships lost alone since its last raid, or after
## SAVE_LONG without the worth of a raid, and ends with the raid. Of its patrols
## only every fourth trip is left, the look that tells whether an enemy is beaten.
const SAVE_LONG := 480.0   # s
const SAVE_LOST := 2
var _saving: Dictionary = {}   # team -> {lost, short: clock since when it is too poor (-1 = it is not), on}
static var _no_saving := "--no-raid-saving" in OS.get_cmdline_user_args()   # dev: the old way


func saves_up(t: int) -> bool:
	return _saving.get(t, {}).get("on", false)


func _step_saving() -> void:
	if _no_saving:
		return
	for t in teams:
		var v: Dictionary = _saving.get_or_add(t, {"lost": 0, "short": -1.0, "on": false})
		# Nobody left with an Outpost: no raid to save for, the last ships must be found
		# (a team bought Rangers for half an hour and no deep survey, 29 Dec 2026).
		var bases := range(teams).any(func(o): return o != t and not out.has(o) and home_base(o) != null)
		if out.has(t) or not bases or home_base(t) == null or _has_person(t) or not arena._bots_allowed(t):
			_saving.erase(t)
			continue
		if _raid_ready(t, "") or not _beaten(t).is_empty():
			v.short = -1.0
			v.on = false
			if _raids.get(t, {}).get("go", false):
				v.lost = 0
			continue
		if clock < float(Net.settings.get("bot_raid_minute", 12.0)) * 60.0:
			continue
		if v.short < 0.0:
			v.short = clock
		if not v.on and (v.lost >= SAVE_LOST or clock - v.short > SAVE_LONG):
			v.on = true
			arena.log_event("saves_for_raid", {"team": t, "lost": v.lost, "poor_for": int(clock - v.short), "worth": int(_armed_value(t))})


## A bot warship that died alone, away from home and not in a raid.
func _lost_alone(s: Node) -> void:
	var home := home_base(s.team)
	if not _saving.has(s.team) or _raids.get(s.team, {}).get("go", false) or not st_prev(s) in ["patrol", "look", "hunt"] \
			or home and arena.same_system(s, home) and s.global_position.distance_to(home.global_position) < PATROL_BACK:
		return
	for id in arena.ships:
		var o = arena.ships[id]
		if o != s and o.alive and o.team == s.team and not is_base(o) and not spares.has(id) and _armed(o) and arena.same_system(o, s) \
				and o.global_position.distance_to(s.global_position) < OUTMATCH_NEAR:
			return
	_saving[s.team].lost += 1


func _scout_dest(s: Node) -> Dictionary:
	var here: int = galaxy.ship_system(s)
	var best := -1
	var best_hops := 99
	for sy in galaxy.data.systems:
		if galaxy.is_known(s.team, sy.id) or galaxy.rots(s, sy.id):
			continue
		var hops: int = galaxy.route(here, sy.id, s).size()
		if hops > 0 and hops < best_hops:
			best_hops = hops
			best = sy.id
	if best < 0:
		# All seen: watch the middle of a neutral system next to an enemy home.
		# Watch a neutral system next to an enemy home, moving between the
		# places other ships come to (vision: fights come from where bots go).
		for sy in galaxy.data.systems:
			if sy.homes.is_empty() and not galaxy.no_entry(sy.id) and not galaxy.rots(s, sy.id):
				return {"goal": "scout", "dest": _place_in(sy.id, s.ship_id + int(clock / 90.0)), "sys": sy.id}
		return {}
	return {"goal": "scout", "dest": _place_in(best, s.ship_id), "sys": best}


## The places in a system that other ships come to: its Exchange, its ore
## pockets, its jump gates. A bot that goes somewhere goes to one of these,
## never to the bare middle (in the big systems that is the star).
func bot_places(sys: int) -> Array:
	var sy: Dictionary = galaxy.system(sys)
	var out_p: Array = []
	if sy.get("merchant", false) and sy.has("station"):
		out_p.append(galaxy.to_world(sys, sy.station))
	for pk in sy.get("pockets", []):
		out_p.append(galaxy.to_world(sys, pk.pos))
	for to in sy.jumps:
		if not galaxy.no_entry(int(to)):
			out_p.append(galaxy.jump_point(sys, int(to)))
	return out_p


func _place_in(sys: int, pick: int) -> Vector3:
	var places := bot_places(sys)
	if places.is_empty():
		return galaxy.inside(sys, galaxy.to_world(sys, Vector3(GalaxyGen.inner_orbit(galaxy.system(sys)) * 1.3, 0, 0).rotated(Vector3.UP, pick)))
	var p: Vector3 = places[posmod(pick, places.size())]
	return galaxy.inside(sys, p + Vector3(200, 0, 0).rotated(Vector3.UP, pick))


## Value of the team's armed, non-farming ships (economy value when on).
## A bot does not charge a group far stronger than its own ships near it,
## unless the fight is under its own Outpost's guns (camp bench: a lone
## Mosquito flew into three Lancers and died in 7 s).
const OUTMATCH := 0.5
const OUTMATCH_NEAR := 1200.0
const HOME_GUNS := 700.0

## Does this prey stand where an enemy Outpost shoots at who comes for it? Then
## only a raid that has gone in follows it there. Ships that came for a look, or
## alone, saw a miner at the dock and flew under the guns: 17 of 29 small visits
## began like that and lost 13 ships, no vault was opened (29 Dec 2026).
const GUNS_WIDE := 400.0   # m more than the guns reach: who shoots at the prey stands closer
static var _old_hunt := "--old-hunt" in OS.get_cmdline_user_args()   # dev: the old way

func _under_their_guns(s: Node, prey: Node) -> bool:
	if _old_hunt:
		return false
	for ot in teams:
		var b := home_base(ot) if ot != s.team and not out.has(ot) else null
		if b == null or not arena.same_system(b, prey) or prey.global_position.distance_to(b.global_position) > b.radius + HOME_GUNS + GUNS_WIDE:
			continue
		var r: Dictionary = _raids.get(s.team, {})
		if r.get("go", false) and int(r.get("base", 0)) == b.ship_id or ot in _beaten(s.team):
			return false
		return b.has_power() and range(b.types.size()).any(func(i): return b.hp[i] > 0.0 and Defs.WEAPONS.has(b.types[i]))
	return false


func _outmatched(s: Node, prey: Node) -> bool:
	var home := home_base(s.team)
	if home and prey.global_position.distance_to(home.global_position) < home.radius + HOME_GUNS:
		return false
	var ours := 0.0
	var theirs := 0.0
	for id in arena.ships:
		var o = arena.ships[id]
		if not o.alive or o.stowed or is_base(o) or spares.has(id) or not _armed(o) or not arena.same_system(o, s):
			continue
		var w: float = EconDefs.design_value(o.design) if arena.economy else 500.0
		if o.team == s.team and o.global_position.distance_to(s.global_position) < OUTMATCH_NEAR:
			ours += w
		elif o.team == prey.team and o.global_position.distance_to(prey.global_position) < OUTMATCH_NEAR:
			theirs += w
	return ours < theirs * OUTMATCH


func _armed_value(t: int) -> float:
	var v := 0.0
	for id in arena.ships:
		var o = arena.ships[id]
		if o.alive and o.team == t and not is_base(o) and not spares.has(id) and _armed(o) and not _adrift(o) \
				and not (arena.economy and FarmBot.wants(o, arena.economy)):
			v += _raid_worth(o)
	return v


## What a ship counts for in a raid fleet. Shuttles barely scratch an Outpost
## (galaxy's vault bench): they count half, at home and at the gathering place.
func _raid_worth(o: Node) -> float:
	var w: float = EconDefs.design_value(o.design) if arena.economy else 500.0
	return w * 0.5 if DesignLib.class_of(o.design.cells) in ["Shuttle", DesignLib.CLASS_BELOW] else w


## Finish it (vision 23 Dec): an enemy with no armed ship left is raided by any
## armed ship. A bot team knows that only as players would: its sensors had the
## enemy's Outpost in sight for BEATEN_LOOK seconds and met no armed ship of
## that team, and the look is not older than BEATEN_OLD.
const BEATEN_LOOK := 20.0
const BEATEN_OLD := 300.0
var _looks: Dictionary = {}   # team -> {enemy team: [seconds looked, clock of the last look]}
var _looks_at := 0.0

func _step_looks() -> void:
	if clock - _looks_at < 1.0:
		return
	var dt := minf(clock - _looks_at, 2.0)
	_looks_at = clock
	_step_saving()
	for t in teams:
		var mine: Dictionary = _looks.get_or_add(t, {})
		var base_seen := {}
		var armed_seen := {}
		for id in galaxy.contacts.get(t, []):
			var e = arena.ships.get(id)
			if e == null or not e.alive or e.team == t or e.team >= teams:
				continue
			if is_base(e):
				if not FieldPost.is_post(e):   # nobody at a field post says nothing about their home
					base_seen[e.team] = true
					if e == home_base(e.team):
						_stands.get_or_add(t, {})[e.team] = [_stands_now(e), clock]
			elif _armed(e) and not spares.has(id):
				armed_seen[e.team] = true
		for ot in base_seen:
			var l: Array = mine.get(ot, [0.0, clock])
			mine[ot] = [(l[0] if clock - l[1] < BEATEN_OLD else 0.0) + dt, clock]
		for ot in armed_seen:
			mine.erase(ot)


func _beaten(t: int) -> Array:
	var mine: Dictionary = _looks.get(t, {})
	return mine.keys().filter(func(ot): return mine[ot][0] >= BEATEN_LOOK and clock - mine[ot][1] < BEATEN_OLD and not out.has(ot))


func bot_goal_of(s: Node) -> Dictionary:
	return _bot_state.get(s.ship_id, {})


func st_prev(s: Node) -> String:
	return str(_bot_state.get(s.ship_id, {}).get("goal", ""))


## A team raids with a fleet, not one ship at a time: it sets out once its
## armed ships are worth RAID_VALUE (a knob, "bot_raid_value") and keeps
## going until the fleet has lost about half of that.
## `ot`: whose Outpost. The price is for a whole one (specs/outpost-siege-table.md,
## its guns shooting); of one shot up it is as much as was still standing when
## this team last saw it (vision 24 Dec).
func _raid_need(t := -1, ot := -1) -> float:
	return float(Net.settings.get("bot_raid_value", RAID_VALUE)) * base_stands(t, ot)


## Is the team strong enough to raid `ot` (-1: any enemy)?
func _raid_ready(t: int, prev: String, ot := -1) -> bool:
	if ot < 0:
		for o in teams:
			if o != t and not out.has(o) and _raid_ready(t, prev, o):
				return true
		return false
	var need := _raid_need(t, ot)
	var have := _armed_value(t)
	return have >= (need * 0.5 if prev in ["raid", "gather"] and not _called_off(t) else need)


## A fleet that waited GATHER_WAIT and still is not worth the raid flies home.
## The team sets out again once it has the whole price, after CALLED_OFF at the
## soonest. Of 39 visits below the price one broke a vault, from it on 8 of 12
## (specs/raids-whole-or-not-plan.md, 29 Dec 2026).
const CALLED_OFF := 120.0
var _off: Dictionary = {}   # team -> clock its last raid was called off

func _called_off(t: int) -> bool:
	return clock - float(_off.get(t, -INF)) < CALLED_OFF


## Share of an enemy's Outpost that stands as far as team `t` knows: half for
## its working guns, half for its hull. It counts as mended again, bit by bit,
## while nobody looks. A vault still shut needs half a raid whatever else is
## broken: one corvette never opens it.
const STANDS_MENDED := 600.0    # s after which a ruin counts as whole again
const STANDS_LEAST := 0.2       # one corvette's worth
const STANDS_VAULT := 0.5
var _stands: Dictionary = {}    # team -> {enemy team: [share, clock]}

func base_stands(t: int, ot: int) -> float:
	var seen: Array = _stands.get(t, {}).get(ot, [])
	return minf(1.0, seen[0] + (clock - seen[1]) / STANDS_MENDED) if not seen.is_empty() else 1.0


func _stands_now(b: Node) -> float:
	var guns := 0
	var work := 0
	var hull := 0.0
	var full := 0.0
	for i in b.types.size():
		if FieldPosts.planned(b, i) or b.types[i] == "vault":
			continue
		full += b.max_hp[i]   # parts shot off count too (Outpost.hull_left leaves them out)
		hull += maxf(b.hp[i], 0.0)
		if Defs.family(b.types[i]) in ["laser", "cannon", "rocket"]:
			guns += 1
			work += int(b.hp[i] > 0.0)
	var share: float = 0.5 * hull / maxf(full, 1.0) + (0.5 * work / guns if guns > 0 and b.has_power() else 0.0)
	return clampf(share, STANDS_VAULT if has_vault(b) else STANDS_LEAST, 1.0)


## A ship no human flies gets out of a jet's swept path before the beam comes
## (vision 23 Dec), by the way the pilots' arrow shows, whatever it was doing.
## Ships in cruise bend round it themselves (ShipSystems._cruise_sweep).
const DODGE_EVERY := 0.25   # s between looks
func dodge_sweep(s: Node) -> void:
	if galaxy == null or galaxy.phenomena == null or not s.alive or s.stowed or is_base(s):
		return
	if arena.seat_taken(s.ship_id, "helm") or s.has_meta("test_helm") or s.has_meta("dev_helm") or s.has_meta("coast") or int(s.cruise_state) == 2:
		return
	var sys: Dictionary = galaxy.system(galaxy.ship_system(s))
	if sys.is_empty() or not "jets" in galaxy.phenomena.effects(sys):
		return
	if s.team == Finds.TEAM or arena.crew_outside(s.ship_id) or "--sweep-no-steer" in OS.get_cmdline_user_args():
		return
	var way: Dictionary = s.get_meta("dodge", {})
	if way.is_empty() or clock >= float(way.t) or clock < float(way.t) - DODGE_EVERY * 2.0:
		way = {"t": clock + DODGE_EVERY, "side": float(way.get("side", 0.0)), "dir": Vector3.ZERO}
		var pw := SweepWarn.power(s)
		var on: bool = way.side != 0.0
		var hit := SweepWarn.next_hit(sys, s.global_position - sys.offset, s.velocity, s.radius, clock,
				SweepWarn.ahead_for(Phenomena.JET_RADIUS + s.radius, pw[0], pw[1]), SweepWarn.STILL if on else 0.0)
		if hit.is_empty():
			way.side = 0.0
		else:
			if not on:
				way.side = 1.0 if float(hit.off) + s.velocity.dot(hit.out) * 3.0 >= 0.0 else -1.0
			way.dir = (hit.out as Vector3) * float(way.side)
		s.set_meta("dodge", way)
	if way.dir != Vector3.ZERO:
		s.inputs["helm"] = {"pilot": 1, "lock": false, "volley": s.inputs.get("helm", {}).get("volley", 0), "heading": way.dir, "move": Vector3(0, 0, -1)}


## On the way to a gate: a jump starts within 480 m of it, and a cruise that
## ended 1.5 km out left a Vanguard two minutes at 6 m/s, at every gate.
const GATE_CRUISE := 650.0

const BASE_NEAR := 400.0  # m from a base in which a cruise needs a free nose

## Close to a base and the nose points at it: no cruise now.
func _base_ahead(s: Node) -> bool:
	var a: Vector3 = s.global_position
	for id in arena.ships:
		var b = arena.ships[id]
		if b == s or not b.alive or not is_base(b) or not arena.same_system(b, s) or b.global_position.distance_to(a) > BASE_NEAR:
			continue
		if Geometry3D.get_closest_point_to_segment(b.global_position, a, a - s.global_basis.z * BASE_NEAR * 2.0).distance_to(b.global_position) < b.radius + s.radius + BASE_ROOM * 0.5:
			return true
	return false


const BASE_ROOM := 40.0   # metres a bot leaves between its hull and a base it passes
const MATE_ROOM := 12.0   # ... and a ship of its own team
const MATE_NEAR := 500.0  # m: only mates this close are gone round
const MATE_SLOW := 15.0   # m/s: ... and only while they (nearly) stand

## `dest`, or a point beside the base that stands on the straight way there.
## A base that IS the goal is left alone: docking and raids fly up to it.
func round_base(s: Node, dest: Vector3) -> Vector3:
	var from: Vector3 = s.global_position
	var to := dest - from
	var dist := to.length()
	if dist < 1.0:
		return dest
	var dir := to / dist
	for id in arena.ships:
		var b = arena.ships[id]
		if b == s or not b.alive or not arena.same_system(b, s):
			continue
		var rel: Vector3 = b.global_position - from
		# A mate that stands close ahead counts too: on map 5 a team's Dart went
		# into cruise straight through its Mosquito 2 s into the match (QA r44).
		var mate: bool = not is_base(b)
		if mate and (b.team != s.team or b.velocity.length() > MATE_SLOW or rel.length() > MATE_NEAR):
			continue
		var room: float = b.radius + s.radius + (MATE_ROOM if mate else BASE_ROOM)
		var ahead := rel.dot(dir)
		if ahead <= 0.0 or ahead > dist or b.global_position.distance_to(dest) < room:
			continue
		var off: Vector3 = dir * ahead - rel   # from the base to the line
		if off.length() >= room:
			continue
		var out := off.normalized() if off.length() > 1.0 else dir.cross(Vector3.UP).normalized()
		return b.global_position + out * (room + 20.0)
	return dest


const ROCK_LOOK := 2.5   # s of flight a rock ahead is seen
const CRUISE_COAST := 1.6   # s of flight before its goal a bot lets go of its cruise
const CRUISE_BEND := -0.5   # it holds a running cruise until the way is 60 deg off its nose
var _old_let_go := "--old-let-go" in OS.get_cmdline_user_args()

## Helm input toward a point, like Bot.think's helm but to a place.
## It cruises until `cruise_min` m from there.
func _steer(s: Node, dest: Vector3, stop: float, cruise_min := 1500.0) -> void:
	var passing := false   # the point ahead lies on the way, it is not the goal
	if bot_posts:
		dest = bot_posts.way(s, dest)
	if galaxy:
		var nav: Vector3 = galaxy.nav_local(s.global_position, dest, s.system)
		if nav != dest:
			dest = nav
			stop = 0.0   # a throat: fly straight into it
		else:
			# Round regions by their openings (the CLEAR WAY points, vision)...
			var open: Vector3 = galaxy.way_round(s, dest)
			if open != dest:
				dest = open
				stop = 0.0
				passing = true
			# ... and round stars, giants and holes, never through them (QA r8).
			var way: Vector3 = galaxy.safe_detour(s.global_position, dest, 400.0, s.system)
			if way != dest:
				dest = way
				stop = 0.0
				passing = true
				cruise_min = minf(cruise_min, BASE_NEAR)   # only passing: past a giant asteroid it crawled 1.5 km
		if galaxy.system(galaxy.ship_system(s)).has("tangle"):
			cruise_min = 300.0   # hollows are small: cruise between throats
	# ... and round every Outpost on the way: a bot that starts behind its own
	# went into cruise straight through it and was gone 3 s into the match.
	var by_base := round_base(s, dest)
	if by_base != dest:
		dest = by_base
		stop = 0.0
		cruise_min = minf(cruise_min, BASE_NEAR)   # only passing: no crawl from 1.5 km out
	if _by_side and carried_core(s.ship_id) >= 0 and int(s.cruise_state) == 0:
		var out_by := _weak_side(s, dest)
		if out_by != dest:
			dest = out_by
			stop = 0.0
	s.set_meta("turn_at", [dest, Defs.game_time()])
	var to: Vector3 = dest - s.global_position
	var dist := to.length()
	var volley = s.inputs.get("helm", {}).get("volley", 0)
	if dist < stop:
		s.inputs["helm"] = {"move": Vector3.ZERO, "turn": Vector3.ZERO, "volley": volley}
		return
	var local: Vector3 = (s.global_basis.inverse() * to).normalized()
	var turn := Vector3(clampf(local.y * 3.0, -1, 1), clampf(-local.x * 3.0, -1, 1), 0.0)
	if local.z > 0.0:
		# Target behind: keep swinging the way it started (no left/right flip-flop).
		var sw: float = s.get_meta("swing", 1.0 if local.x <= 0.0 else -1.0)
		if absf(local.x) > 0.5:
			sw = 1.0 if local.x <= 0.0 else -1.0
		s.set_meta("swing", sw)
		turn.y = sw
	elif s.has_meta("swing"):
		s.remove_meta("swing")
	var move := Vector3(0, 0, -1.0 if local.z < -0.7 else -0.2)
	# The first rock on the way ahead, seen as early as the speed asks for (a
	# Dart from the start line did 166 m/s and saw it half a second before).
	var spd: float = s.velocity.length()
	var first := INF
	for rk in arena.rocks_near(s.global_position, s.system):
		var rel: Vector3 = s.global_basis.inverse() * (rk[0] - s.global_position)
		var gap: float = -rel.z - float(rk[1])
		if rel.z >= 0.0 or gap > maxf(80.0, spd * ROCK_LOOK) or gap >= first or Vector2(rel.x, rel.y).length() >= rk[1] + s.radius + 6.0:
			continue
		first = gap
		turn.y = -1.0 if rel.x < 0.0 else 1.0
		turn.x = -0.5 if rel.y > 0.0 else 0.5
		move.z = -0.3 if gap > spd else 0.5   # under a second away: brake
	# Long legs: cruise like a player holding Space (it drops near enemies),
	# letting go early enough to coast in rather than skid past (G: no scuffs):
	# a cruise bleeds 0.8 of its speed a second, so it needs 1.25 s of flight.
	# A point only passed is flown through, and a cruise is held through a bend:
	# let go 3 s before every point, it built its speed up anew some 45 times on
	# a trip of 13 minutes (24 Dec). --old-let-go shows the difference.
	var running: bool = int(s.cruise_state) == 2 and not _old_let_go
	var brake: float = 3.0 if _old_let_go else (0.0 if passing else CRUISE_COAST)
	s.inputs["helm"] = {"move": move, "turn": turn, "volley": volley, "boost": _runs(s), "cruise": not _runs(s) and dist > maxf(cruise_min, spd * brake) and local.z < (CRUISE_BEND if running else -0.9) and not _base_ahead(s) and not _goes_dark(s)}


## A thief under the Outpost's guns holds SHIFT, as a person does.
static var _boosts := not "--thief-no-shift" in OS.get_cmdline_user_args()

func _runs(s: Node) -> bool:
	return _boosts and carried_core(s.ship_id) >= 0 and int(s.cruise_state) == 0 and _under_guns(s)


static var _by_side := not "--thief-straight" in OS.get_cmdline_user_args()
const SIDE_LOOK := [150.0, 300.0, 450.0, 700.0]   # m from the Outpost where the guns are counted

## Can a side be flown: nothing on it that kills or burns, no dust to creep through. A gun
## is never dodged into a star (vision, 29 Dec).
func _side_open(sys: int, from: Vector3, base: Vector3, d: Vector3, deadly: Array) -> bool:
	for m in SIDE_CLEAR:
		var p: Vector3 = base + d * m
		if not galaxy.cruise_danger_at(p, deadly, 150.0, sys).is_empty() or (galaxy.phenomena and not galaxy.phenomena.heat_on(p, sys).is_empty()):
			return false
	var sd: Dictionary = galaxy.system(sys)
	return not DustWay.has_dust(sd) or not DustWay.on_line(sd, from - sd.offset, base + d * float(SIDE_CLEAR[-1]) - sd.offset, galaxy.phenomena.clock() if galaxy.phenomena else 0.0)

const SIDE_CLEAR := [200.0, 400.0, 600.0, 800.0, 1000.0, 1300.0, 1600.0, 2000.0]   # m


## The way out from under an enemy Outpost for a ship with a Core: toward the side where
## the fewest of its guns reach, as the target window tells a person. A base never turns.
func _weak_side(s: Node, dest: Vector3) -> Vector3:
	for id in galaxy.contacts.get(s.team, []):
		var b = arena.ships.get(id)
		if b == null or not b.alive or not is_base(b) or b.team == s.team or not arena.same_system(b, s) or b.global_position.distance_to(s.global_position) > UNDER_IT:
			continue
		var had: Array = s.get_meta("way_out", [])
		if had.size() == 3 and had[0] == b.ship_id and clock - float(had[2]) < 60.0:
			return b.global_position + (had[1] as Vector3) * 2000.0
		var guns: Array = range(b.types.size()).filter(func(i): return b.hp[i] > 0.0 and b.switched_on(i) and Defs.family(b.types[i]) in ["laser", "cannon", "rocket"])
		var best := INF
		var way := Vector3.ZERO
		var here: Vector3 = (s.global_position - b.global_position).normalized()
		var ahead: Vector3 = -s.global_basis.z
		var sys: int = galaxy.ship_system(s)
		var deadly: Array = galaxy.hazard_volumes(sys)
		for el in [0, 20, -20, 40, -40, 60, -60]:
			for az in range(0, 360, 15):
				var d: Vector3 = Vector3(0, 0, 1).rotated(Vector3.RIGHT, deg_to_rad(-el)).rotated(Vector3.UP, deg_to_rad(az))
				if not _side_open(sys, s.global_position, b.global_position, d, deadly):
					continue
				var n := 0.0
				for m in SIDE_LOOK:
					for i in guns:
						var to: Vector3 = b.global_position + d * m - b.to_global(b.cell_pos(i))
						if Gunnery.in_arc(b, i, to) and Gunnery.blocker(b, i, to) < 0:
							n += 1.0 / SIDE_LOOK.size()
				# Turning costs a light ship about a gun's worth of time for half a turn.
				n += ahead.angle_to(d) / PI * 0.8 + here.angle_to(d) / PI * 0.8 + s.global_position.direction_to(dest).angle_to(d) / PI * 0.1
				if n < best:
					best = n
					way = d
		if way == Vector3.ZERO:
			return dest   # nothing but fire and dust around it: the usual way
		s.set_meta("way_out", [b.ship_id, way, clock])
		return b.global_position + way * 2000.0
	return dest


const UNDER_IT := 1200.0   # m from an enemy Outpost: here a thief still leaves by its weak side


## Bots hide in the starless void as a player would: with an enemy near that
## they would not take on, they stop cruising and are unseen. Not for ever.
const VOID_HUNT := 40000.0    # m a streak lures a hunter
const VOID_HIDE := 25000.0    # m to an enemy's streak that makes a weak ship go dark
const VOID_DARK := 40.0       # s it stays dark at a time ...
const VOID_GO := 60.0         # ... and then flies on at least this long
func _goes_dark(s: Node) -> bool:
	if not VoidSight.here(galaxy.system(galaxy.ship_system(s))) or carried_core(s.ship_id) >= 0:
		return false
	var since: float = clock - float(s.get_meta("dark_at", -1000.0))
	if since < VOID_DARK:
		return true
	if since < VOID_DARK + VOID_GO:
		return false
	for id in galaxy.void_marks:
		var m: Array = galaxy.void_marks[id]
		var e = arena.ships.get(id)
		if e and e.alive and int(m[4]) == galaxy.ship_system(s) and int(m[3]) != s.team and _armed(e) and s.global_position.distance_to(m[0]) < VOID_HIDE \
				and (not _armed(s) or _outmatched(s, e)):
			s.set_meta("dark_at", clock)
			return true
	return false


# --- Benchmark: --vault-bench=DESIGN:N[,DESIGN:N] -------------------------------
# N raiders (team 1, bot-flown) against team 0's Outpost with nobody else in
# the galaxy: how long until the vault breaks, and what it costs. Run with
# --offline --spectate --no-economy --pirates=0. Prints one VAULT BENCH line.

var _bench_first := -1.0


func _shields_hit(b: Node) -> bool:
	for a in b.shield_arc_hp.size():
		if b.shield_arc_hp[a] < Defs.MODULES[b.types[b.shield_mods[a]]].get("shield_hp", 0.0) - 1.0:
			return true
	return false


func _vault_secs() -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vault-secs="):
			return float(a.trim_prefix("--vault-secs="))
	return 1200.0


## A person who does nothing but carry brings some twelve loads a minute
## (CarryWalk, the same count as the shipyard's CREW NEEDED).
const LOAD_SECS := 5.0

func _vault_arg(what: String, none: float) -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vault-%s=" % what):
			return float(a.get_slice("=", 1))
	return none


func _bench_dist() -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vault-dist="):
			return float(a.trim_prefix("--vault-dist="))
	return 2500.0


## The most damaged part first, as people do; a lost one waits for the end of the fight.
func _bench_mend(s: Node, amount: float) -> void:
	if s == null or not is_instance_valid(s) or not s.alive:
		return
	var worst := -1
	var least := 0.999
	for i in s.hp.size():
		if not s.ghost[i] and not s.part_gone(i) and s.hp[i] / maxf(1.0, s.max_hp[i]) < least:
			least = s.hp[i] / maxf(1.0, s.max_hp[i])
			worst = i
	if worst >= 0:
		s.heal_module(worst, amount, s.team)


## Guns a raider still has; a lost ship has none, but -1 tells it from a disarmed one.
func _bench_guns(s: Node) -> int:
	if s == null or not is_instance_valid(s) or not s.alive:
		return -1
	return range(s.types.size()).filter(func(k): return s.hp[k] > 0.0 and Defs.family(s.types[k]) in ["laser", "cannon", "rocket"]).size()


func run_vault_bench(spec: String) -> void:
	# Game time, not wall time (like the match soak): run with --fixed-fps 20.
	Engine.physics_ticks_per_second = 60 if "--vault-60" in OS.get_cmdline_user_args() else 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(1.0).timeout
	var b0 := home_base(0)
	for id in arena.ships.keys():
		var s = arena.ships[id]
		if s.alive and not is_base(s):
			s.alive = false
			s.destroyed.emit(s)
	await get_tree().create_timer(2.5).timeout
	var op: Vector3 = b0.global_position
	var centre: Vector3 = galaxy.system(galaxy.ship_system(b0)).offset
	var out_dir: Vector3 = (centre - op).normalized()
	var side: Vector3 = out_dir.cross(Vector3.UP).normalized()
	var ids := []
	var value := 0.0
	for part in spec.split(","):
		var bits := part.split(":")
		var n := int(bits[1]) if bits.size() > 1 else 1
		for k in n:
			var pos: Vector3 = op + out_dir * _bench_dist() + side * (ids.size() * 80.0)
			var d: Dictionary = with_jump_drive(DesignLib.get_design(bits[0]))
			ids.append(arena.spawn_ship_at(1, bits[0], d, pos, atan2(out_dir.x, out_dir.z), galaxy.ship_system(b0)))
			value += EconDefs.design_value(d)
	await get_tree().physics_frame
	for id in ids:
		_bot_state[id] = {"goal": "raid", "dest": op, "base": b0.ship_id, "sys": galaxy.ship_system(b0), "at": 1e9}
	# --vault-first=command: the raiders shoot these rooms out before the vault.
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vault-first="):
			for id in ids:
				arena.ships[id].set_meta("bench_first", a.get_slice("=", 1).split(","))
	# --vault-lost=command,gun_desk: these rooms are broken before anybody arrives.
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vault-lost="):
			for i in b0.types.size():
				if b0.types[i] in a.get_slice("=", 1).split(","):
					b0._hurt(i, 1e5, arena)
	if "--vault-parts" in OS.get_cmdline_user_args():
		var by := {}
		for i in b0.types.size():
			var k: String = b0.types[i]
			if not by.has(k):
				by[k] = []
			by[k].append("%s %d%s" % [str(b0.cells[i]), int(b0.max_hp[i]), "" if b0.hp[i] > 0.0 else " DEAD"])
		for k in by:
			print("PARTS %s x%d: %s" % [k, by[k].size(), "; ".join(by[k].slice(0, 12))])
		print("PARTS total %d, radius %.0f, cells %d" % [b0.types.size(), b0.radius, b0.total_cells])
	# --vault-stock: holds carry the rounds a skirmish ship starts with (a
	# normally stocked ship); without it a printed ship's hold is empty.
	# --vault-dock: what a home dock loads in a galaxy match instead.
	if "--vault-dock" in OS.get_cmdline_user_args():
		for id in ids:
			var spares: Dictionary = Storage.current.dock_targets(arena.ships[id])
			for kind in spares:
				Storage.current.put(arena.ships[id], kind, spares[kind])
			print("VAULT BENCH docked %s: %s" % [arena.ships[id].display_name(), str(Storage.current.store(id))])
	elif "--vault-stock" in OS.get_cmdline_user_args():
		for id in ids:
			Storage.current.stock_default(arena.ships[id])
			print("VAULT BENCH stocked %s: %s" % [arena.ships[id].display_name(), str(Storage.current.store(id))])
	# --vault-human: one player at the first raider's helm (flown by the bot
	# pilot's stick), bots in its other seats, so only the bots haul.
	var human = arena.ships.get(ids[0]) if "--vault-human" in OS.get_cmdline_user_args() else null
	var carriers := 0
	var full := "--vault-full" in OS.get_cmdline_user_args()   # go on until the whole base is dead
	if human:
		arena.crew[1] = {"team": 1, "ship": human.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		# --vault-crew=N: N people at the guns beside the pilot, --vault-carry=N: and
		# N on their feet, LOAD_SECS a load. Nobody works for free any more.
		human.set_meta("crew_rule", true)
		human.set_meta("crew_start", 0)
		human.set_meta("dev_people", ["helm"] + CrewDrones.guns(human).slice(0, int(_vault_arg("crew", 9))))
		carriers = int(_vault_arg("carry", 1))
		human.set_meta("haul_time", LOAD_SECS * human.seats().size() / maxi(1, carriers))
		print("VAULT BENCH crew: %d at guns %s, %d carrying" % [human.get_meta("dev_people").size() - 1, CrewDrones.guns(human), carriers])
		var stc := Supply.storage()
		print("VAULT BENCH human aboard: %s, hold %s" % [str(arena._has_human(human.ship_id)), str(stc.store(human.ship_id)) if stc else "-"])
	# --vault-two: two people in every raider, a pilot and a gunner who also fetches,
	# reckoned as a gun that never rests and loads that come at half the speed.
	var two := "--vault-two" in OS.get_cmdline_user_args()
	if two:
		for id in ids:
			arena.ships[id].set_meta("crew_rule", true)
			arena.ships[id].set_meta("crew_start", 0)
			arena.ships[id].set_meta("haul_time", LOAD_SECS * 2.0 * arena.ships[id].seats().size())
			arena.ships[id].set_meta("dev_people", ["helm"] + CrewDrones.guns(arena.ships[id]).slice(0, 1))
	# --vault-hover=DIST:UP or X:Y:Z: every raider stands that far off, UP degrees above the
	# base's stern, and never moves (is there a place no gun reaches?).
	var hover := Vector3.ZERO
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vault-hover="):
			var hv := a.trim_prefix("--vault-hover=").split_floats(":")
			hover = Vector3(0, sin(deg_to_rad(hv[1])), cos(deg_to_rad(hv[1]))) * hv[0]
			if hv.size() == 3:   # X:Y:Z, metres in the base's own directions (right, up, behind)
				hover = Vector3(hv[0], hv[1], hv[2])
	# --vault-hand: somebody sits at the roof guns and marks the raiders' guns. Told of every raid: the guns each
	# raider has a minute after the first shot, and its hull once the roof guns are silent.
	if "--vault-hand" in OS.get_cmdline_user_args():
		b0.set_meta("bench_hand", true)
	var minute_said := false
	var silent_said := false
	var last_log := 0.0
	var notes := []   # when the human's ship lost something that matters
	var aimed := {}   # what the base's crew declared as its target
	var gone := {}
	var hurt := {}
	var t0 := clock
	var vi := vault_index(b0)
	var vault_at := -1.0
	var base_at := -1.0
	var first_loss := -1.0
	var guard: RefCounted = (load("res://scripts/dev/raid_defender.gd") as GDScript).wanted(self, b0, out_dir)
	while clock - t0 < (float(_vault_secs()) if full else 600.0):
		for fr in Engine.physics_ticks_per_second / 2:
			await get_tree().physics_frame
			if is_instance_valid(b0) and b0.target_module >= 0:
				var aim_at = arena.ships.get(b0.target_id)
				if aim_at and is_instance_valid(aim_at) and b0.target_module < aim_at.types.size():
					aimed[Defs.family(aim_at.types[b0.target_module])] = true
			if "--vault-mend" in OS.get_cmdline_user_args():   # somebody aboard each mends, seven tenths of the time
				for id in ids:
					_bench_mend(arena.ships.get(id), Defs.REPAIR_RATE * 0.7 / Engine.physics_ticks_per_second)
			if is_instance_valid(b0) and b0.has_meta("bench_hand"):   # and marks guns, where the game lets anybody
				var foe = arena.ships.get(b0.target_id)
				if foe != null and foe.alive and not BattleStations.no_part(b0, foe):
					var its: Array = range(foe.types.size()).filter(func(k): return foe.hp[k] > 0.0 and Defs.family(foe.types[k]) in ["laser", "cannon", "rocket"])
					if not its.is_empty() and not b0.target_module in its:
						b0.target_module = its[0]
						b0.set_meta("staff_ship", b0.target_id)
						b0.remove_meta("staff_call")
			if guard:
				guard.step(clock - t0, 1.0 / Engine.physics_ticks_per_second)
			if hover.length() > 0.0:   # held like a pilot who found the spot: nose to the vault
				for id in ids:
					var h = arena.ships.get(id)
					if h != null and is_instance_valid(h) and h.alive and is_instance_valid(b0):
						h.global_position = b0.global_transform * hover
						h.velocity = Vector3.ZERO
						h.look_at(b0.global_transform * b0.cell_pos(vi))
			if human and is_instance_valid(human) and human.alive:
				human.set_meta("test_helm", Bot.think(human, "helm", arena))
				if carriers > 0:
					Supply._bot_haul(human, 1.0 / Engine.physics_ticks_per_second)
				for k in human.types.size():
					if human.hp[k] <= 0.0 and not gone.has(k) and not human.ghost[k]:
						gone[k] = true
						if Defs.family(human.types[k]) in ["laser", "cannon", "rocket", "thruster", "shield", "reactor", "helm", "bridge", "command", "tractor"]:
							notes.append("%s %.0f s" % [human.types[k], clock - t0])
				for q in [0.9, 0.75, 0.5]:
					if human.health_fraction() < q and not hurt.has(q):
						hurt[q] = clock - t0
						notes.append("HULL<%d%% %.0f s" % [q * 100, clock - t0])
		if human and is_instance_valid(human) and clock - last_log > (10.0 if clock - t0 < 200.0 else 30.0) and is_instance_valid(b0):
			last_log = clock
			var sh := 0.0
			for a in human.shield_arc_hp.size():
				sh += human.shield_arc_hp[a]
			var bsh := 0.0
			for a in b0.shield_arc_hp.size():
				bsh += b0.shield_arc_hp[a]
			var bg := []
			for k in b0.types.size():
				if Defs.MODULES[b0.types[k]].has("weapon") and b0.hp[k] > 0.0:
					bg.append("%s %.1f" % [b0.types[k], b0.store[k]])
			print("VAULT   reactor %d command %d power %s; ship shield %.0f, base shield %.0f, base target %d (we are %d), base guns %s, base shots %s, landed on hulls %s, on shields %d" % [b0.count_alive("reactor"), b0.count_brains(), str(b0.has_power()), sh, bsh, b0.target_id, human.ship_id, ", ".join(bg), str(arena.sim_fired), str(arena.sim_landed), arena.sim_shield_hits])
			# Where we stand from the base (0 = its front, 90 = its right, up +)
			# and which of its guns reach us: x yes, . arc, # own part in the way.
			var rel: Vector3 = b0.global_basis.inverse() * (human.global_position - b0.global_position)
			var see := ""
			for k in b0.types.size():
				if Defs.MODULES[b0.types[k]].has("weapon") and b0.hp[k] > 0.0:
					var why: String = Gunnery.can_bear(b0, k, (human.global_position - b0.global_transform * b0.cell_pos(k)).normalized())
					see += {"": "x", "arc": ".", "blocked": "#"}.get(why, "s")
			var goes: int = b0.target_module
			print("VAULT base aims at %s" % ("%s %s" % [human.types[goes], human.cells[goes]] if goes >= 0 and goes < human.types.size() else "nothing"))
			print("VAULT we stand at %d deg, %d up; its guns: %s" % [roundi(fposmod(rad_to_deg(atan2(rel.x, -rel.z)), 360.0)), roundi(rad_to_deg(asin(clampf(rel.normalized().y, -1.0, 1.0)))), see])
			var dry := []
			for k in human.types.size():
				if Defs.MODULES[human.types[k]].has("weapon") and human.store_max[k] > 0.0:
					dry.append("%s %.1f/%d%s" % [human.types[k], human.store[k], human.store_max[k], "" if human.hp[k] > 0.0 else " LOST"])
			# Why its guns are still: charge of each, who sits there, what is in the way.
			var idle := []
			for k in human.types.size():
				if Defs.MODULES[human.types[k]].has("weapon") and human.hp[k] > 0.0:
					var at_part: Vector3 = b0.global_transform * b0.cell_pos(vi) - human.global_transform * human.cell_pos(k)
					idle.append("%s %s %.1f %s %s" % [human.seat_of[k], human.types[k], human.charges[k] if k < human.charges.size() else -1.0, "on" if human.is_online(k) else "OFF", Gunnery.can_bear(human, k, at_part.normalized())])
			print("VAULT its own guns: %s, reactors %d, crew at %s" % [idle, human.count_alive("reactor"), arena.crew.values().filter(func(c): return int(c.get("ship", 0)) == human.ship_id).map(func(c): return [c.get("seat", ""), c.get("name", "")])])
			print("VAULT t %.0f s dist %.0f m base %d%% vault %d%% ship %d%% guns %s" % [clock - t0, human.global_position.distance_to(b0.global_position), roundi(b0.health_fraction() * 100), roundi(b0.hp[vi] / b0.max_hp[vi] * 100), roundi(human.health_fraction() * 100), ", ".join(dry)])
		if vault_at < 0.0 and (not is_instance_valid(b0) or b0.hp[vi] <= 0.0):
			vault_at = clock - t0
			notes.append("VAULT at hull %d%%" % (roundi(human.health_fraction() * 100) if human and is_instance_valid(human) else -1))
		if _bench_first < 0.0 and is_instance_valid(b0) and (b0.health_fraction() < 0.999 or _shields_hit(b0)):
			_bench_first = clock
		if not minute_said and _bench_first >= 0.0 and clock - _bench_first >= 60.0:
			minute_said = true
			print("VAULT BENCH after a minute, guns left: ", " ".join(ids.map(func(id): return str(_bench_guns(arena.ships.get(id))))))
		if not silent_said and is_instance_valid(b0) and not range(b0.types.size()).any(func(k): return b0.types[k] == BattleStations.GUN and b0.hp[k] > 0.0):
			silent_said = true
			print("VAULT BENCH roof guns silent at %.0f s, raiders' hull: %s" % [clock - t0, " ".join(ids.map(func(id): return "%.1f" % (arena.ships[id].health_fraction() * 100.0 if arena.ships.has(id) and arena.ships[id].alive else 0.0)))])
		if base_at < 0.0 and (not is_instance_valid(b0) or not b0.alive):
			base_at = clock - t0
		var alive := 0
		for id in ids:
			var r = arena.ships.get(id)
			if r and r.alive:
				alive += 1
		if first_loss < 0.0 and alive < ids.size():
			first_loss = clock - t0
		if alive == 0 or (vault_at >= 0.0 and not full) or base_at >= 0.0:
			break
		if human and not full and is_instance_valid(human) and not range(human.types.size()).any(func(k): return human.hp[k] > 0.0 and Defs.family(human.types[k]) in ["laser", "cannon", "rocket"]):
			notes.append("NO GUN LEFT %.0f s" % (clock - t0))
			break
	var left := 0
	var hull := 0.0
	for id in ids:
		var r = arena.ships.get(id)
		if r and r.alive:
			left += 1
			hull += r.health_fraction()
	var bh: float = b0.health_fraction() if is_instance_valid(b0) else 0.0
	print("VAULT BENCH base without its vault: %.1f%% left, wrecked below %.0f%%" % [100.0 * Outpost.hull_left(b0) if is_instance_valid(b0) else 0.0, 100.0 * Outpost.WRECKED_BELOW])
	var lost := 0.0
	var total := 0.0
	if is_instance_valid(b0):
		for i in b0.hp.size():
			total += b0.max_hp[i]
			lost += b0.max_hp[i] - maxf(0.0, b0.hp[i])
	var secs: float = vault_at if vault_at >= 0.0 else clock - t0
	if guard:
		print("VAULT BENCH defender: ", guard.story())
	print("VAULT BENCH base crew aimed at: ", ", ".join(aimed.keys()))
	print("VAULT BENCH story: ", ", ".join(notes))
	print("VAULT BENCH first shot on base at %.0f s; vault %s after it" % [_bench_first - t0 if _bench_first > 0.0 else -1.0,
		("%.0f s" % (vault_at - (_bench_first - t0))) if vault_at >= 0.0 and _bench_first > 0.0 else "-"])
	print("VAULT BENCH damage to base hull %d of %d HP (%.1f HP/s over %.0f s)" % [int(lost), int(total), lost / maxf(1.0, secs), secs])
	print("VAULT BENCH %s (value %d): vault %s, base %s, raiders left %d/%d (avg hull %d%%), first loss %s, base hull %d%%, vault %d%%" % [
		spec, int(value), ("%.0f s" % vault_at) if vault_at >= 0.0 else "HELD",
		("dead at %.0f s" % base_at) if base_at >= 0.0 else "alive",
		left, ids.size(), int(hull / maxf(1, left) * 100.0),
		("%.0f s" % first_loss) if first_loss >= 0.0 else "-", int(bh * 100.0),
		int((b0.hp[vi] / b0.max_hp[vi]) * 100.0) if is_instance_valid(b0) else 0])
	get_tree().quit(0)


# --- Benchmark: --storm-bench=DESIGN[,DESIGN] ------------------------------------
# Parks each design (team 1, nobody aboard) inside a meteor field for 90 s
# and prints what is left of it. Game time: run with --fixed-fps 20.

func run_storm_bench(spec: String) -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(1.0).timeout
	for id in arena.ships.keys():
		var s = arena.ships[id]
		if s.alive and not is_base(s):
			s.alive = false
			s.destroyed.emit(s)
	var field := {}
	var sys := -1
	for sy in galaxy.data.systems:
		if not sy.get("storms", []).is_empty():
			field = sy.storms[0]
			sys = sy.id
			break
	if field.is_empty():
		print("STORM BENCH: no meteor field in this galaxy")
		get_tree().quit(1)
		return
	await get_tree().create_timer(2.5).timeout
	var ids := []
	var names := spec.split(",")
	for k in names.size():
		var d: Dictionary = DesignLib.get_design(names[k])
		# Parked in the core of the main lobe (the drawn danger), close
		# together so the turning swarm never carries one out.
		var core: Vector3 = (field.pos as Vector3) + (CloudShape.lobes(StormShape.shape(field))[0].c as Vector3).rotated(Vector3.UP, StormShape.spin(field) * clock)
		var pos: Vector3 = galaxy.to_world(sys, core) + Vector3((k - (names.size() - 1) * 0.5) * 70.0, 0, 0)
		ids.append(arena.spawn_ship_at(1, names[k], d, pos, 0.0, sys))
	await get_tree().physics_frame
	for id in ids:
		if arena.ships.has(id):
			arena.ships[id].set_meta("test_helm", {})   # parked: no bot flies it out
	print("STORM BENCH field r %d m, %.0f rocks/min per ship" % [int(field.radius), field.rate])
	# Drawn = harmful (v0.15 rule 2): the drawn rocks sit inside the zone
	# that bombards, and points between the lobes are calm.
	var nin := 0
	var ntot := 0
	for n in get_tree().get_nodes_in_group("meteor_fields"):
		if n.get_meta("storm", {}) != field:
			continue
		for mi in n.find_children("*", "MultiMeshInstance3D", true, false):
			var mm: MultiMesh = mi.multimesh
			for i in mm.instance_count:
				var w: Vector3 = mi.global_transform * mm.get_instance_transform(i).origin
				ntot += 1
				nin += 1 if StormShape.inside(field, w - galaxy.system(sys).offset, clock) else 0
	var calm := 0
	for k in 200:
		var p := Vector3(randf_range(-1, 1), randf_range(-0.3, 0.3), randf_range(-1, 1)) * float(field.radius)
		if p.length() < float(field.radius) and not StormShape.inside(field, (field.pos as Vector3) + p, clock):
			calm += 1
	print("STORM BENCH shape: %d of %d drawn rocks inside the bombardment zone; %d of 200 points in the old sphere are calm" % [nin, ntot, calm])
	var t0 := clock
	var inside_n := {}
	var ticks := 0
	while clock - t0 < 90.0:
		await get_tree().create_timer(0.5).timeout
		ticks += 1
		for id in ids:
			var s = arena.ships.get(id)
			if s and s.alive:
				s.velocity = Vector3.ZERO
				if StormShape.inside(field, s.global_position - galaxy.system(sys).offset, clock):
					inside_n[id] = int(inside_n.get(id, 0)) + 1
	for k in ids.size():
		var s = arena.ships.get(ids[k])
		print("STORM BENCH %s: %s, hull %d%% (inside a lobe %d%% of the time)" % [names[k], "alive" if s and s.alive else "DESTROYED", int((s.health_fraction() if s else 0.0) * 100.0), int(100.0 * int(inside_n.get(ids[k], 0)) / maxf(ticks, 1))])
	get_tree().quit(0)


# --- Test: --hangar-test (spares in the Outpost's hangar, anti-camping) ----------

func run_hangar_test() -> void:
	var fail := func(why: String):
		print("HANGAR TEST FAILED: ", why)
		get_tree().quit(1)
	await get_tree().create_timer(1.0).timeout
	var b0 := home_base(0)
	var mine := []
	for id in spares:
		if arena.ships[id].team == 0:
			mine.append(id)
	if mine.is_empty():
		return fail.call("no team-0 spare")
	for id in mine:
		var sp = arena.ships[id]
		if not sp.stowed:
			return fail.call("spare not stowed at start")
		if sp.global_position.distance_to(b0.global_position) < STOW_DEPTH * 0.9:
			return fail.call("stowed spare is not out of reach")
	# An enemy camps the home, 900 m off the Outpost's side.
	var camper = null
	for id in arena.ships:
		var e = arena.ships[id]
		if e.team == 1 and not is_base(e) and not spares.has(id):
			camper = e
			break
	var side := Vector3(1, 0, 0)
	galaxy.place(camper, galaxy.ship_system(b0), b0.global_position + side * 900.0)
	await get_tree().create_timer(1.5).timeout
	for id in mine:
		if id in galaxy.contacts.get(1, []):
			return fail.call("camper's sensors see a stowed spare")
	if Bot._target(camper, arena) != null and Bot._target(camper, arena).stowed:
		return fail.call("camper's guns target a stowed spare")
	# Taking a spare launches it on the far side, shields full.
	var a = arena.ships[mine[0]]
	spares.erase(a.ship_id)
	_launch(a)
	if a.stowed:
		return fail.call("taken spare still stowed")
	var to_spare: Vector3 = a.global_position - b0.global_position
	if to_spare.normalized().dot(side) > -0.5:
		return fail.call("launched toward the camper (dot %.2f)" % to_spare.normalized().dot(side))
	if a.global_position.distance_to(b0.global_position) > b0.radius + a.radius + 400.0:
		return fail.call("launched too far from the Outpost")
	print("hangar: spare launched %d m from the Outpost, away from the camper" % roundi(to_spare.length()))
	# Breaking every yard part spills the rest out, exposed.
	_stow(a, b0.ship_id)
	spares[a.ship_id] = true
	mine = [a.ship_id, a.ship_id]
	for i in b0.types.size():
		if b0.types[i] in HANGAR_PARTS:
			b0.damage_module(i, 100000.0, 0.0, arena)
	for k in 10:
		await get_tree().physics_frame
	var bsp = arena.ships[mine[1]]
	if bsp.stowed:
		return fail.call("spare stayed stowed after the hangar broke")
	print("hangar: broken hangar spilled %s out" % bsp.display_name())
	print("HANGAR TEST PASSED")
	get_tree().quit(0)


# --- Bench: --camp-bench=Design:N (a camped team's comeback) --------------------
## Team 0 is wiped, then an enemy group parks off its Outpost and stays\n## (Design:N[,Design:N][@metres][+hold], default 900 m; +hold keeps the
## spare waiting 90 s, like a player still at the medbay).
## Prints every 20 s what team 0 gets out and how long it lives, for 8 minutes.
## Compare with --no-hangar (spares parked in the open, launched anywhere).
##   godot --headless --fixed-fps 20 --path . -- --offline --spectate --galaxy
##         --pirates=0 --seed=4 --camp-bench=Lancer:2

var _camp_hold_until := -1.0   # bench: team 0's spare waits for a "player" this long

func run_camp_bench(spec: String) -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(1.0).timeout
	var b0 := home_base(0)
	for id in arena.ships.keys():
		var s = arena.ships[id]
		if s.alive and s.team == 0 and not is_base(s) and not spares.has(id):
			s.alive = false
			s.destroyed.emit(s)
	var op: Vector3 = b0.global_position
	var centre: Vector3 = galaxy.system(galaxy.ship_system(b0)).offset
	var out_dir: Vector3 = (centre - op).normalized()
	var side: Vector3 = out_dir.cross(Vector3.UP).normalized()
	var camp_d := 900.0
	if "+hold" in spec:   # the spare waits 90 s, like a player still choosing
		spec = spec.replace("+hold", "")
		_camp_hold_until = clock + 90.0
	if "@" in spec:
		camp_d = float(spec.get_slice("@", 1))
		spec = spec.get_slice("@", 0)
	var campers := []
	for part in spec.split(","):
		var bits := part.split(":")
		var n := int(bits[1]) if bits.size() > 1 else 1
		for k in n:
			var pos: Vector3 = op + out_dir * camp_d + side * (campers.size() * 80.0)
			var d: Dictionary = with_jump_drive(DesignLib.get_design(bits[0]))
			var cid: int = arena.spawn_ship_at(1, bits[0], d, pos, atan2(-out_dir.x, -out_dir.z), galaxy.ship_system(b0))
			campers.append(cid)
	await get_tree().physics_frame
	for id in campers:
		arena.ships[id].set_meta("steer_to", arena.ships[id].global_position)
	var hangar: bool = Net.settings.get("spares_in_hangar", true)
	print("[camp] hangar %s, campers %s %d m off team 0's Outpost, team 0 wiped" % ["ON" if hangar else "OFF", spec, roundi(camp_d)])
	var t0 := clock
	var seen := {}        # team-0 ship id -> [name, out_at, died_at]
	var camper_dead := {}
	var next_line := 0.0
	var posts := {}
	for id in campers:
		posts[id] = arena.ships[id].global_position
	while clock - t0 < 480.0:
		await get_tree().create_timer(0.5).timeout
		var now := clock - t0
		# Campers hold their post and pounce on any team-0 ship within 1.3 km
		# of it, then go back.
		for id in campers:
			var c = arena.ships.get(id)
			if c == null or not is_instance_valid(c) or not c.alive:
				continue
			var prey = null
			var pd := 1300.0
			for oid in arena.ships:
				var o = arena.ships[oid]
				if o.team == 0 and o.alive and not o.stowed and not is_base(o):
					var d: float = o.global_position.distance_to(posts[id])
					if d < pd:
						pd = d
						prey = o
			if prey:
				var to_c: Vector3 = (c.global_position - prey.global_position)
				c.set_meta("steer_to", prey.global_position + (to_c.normalized() if to_c.length() > 1.0 else Vector3.FORWARD) * 180.0)
			else:
				c.set_meta("steer_to", posts[id])
		for id in arena.ships:
			var s = arena.ships[id]
			if s.team != 0 or is_base(s) or s.stowed or spares.has(id):
				continue
			if not seen.has(id) and s.alive:
				seen[id] = [s.display_name(), now, -1.0, 0.0]
				print("[camp] %3ds team 0 out: %s, %d m from the nearest camper" % [roundi(now), s.display_name(), roundi(_nearest_of(s, campers))])
		for id in seen:
			var s = arena.ships.get(id)
			var r: Array = seen[id]
			if r[2] < 0.0 and (s == null or not is_instance_valid(s) or not s.alive):
				r[2] = now
				print("[camp] %3ds team 0 lost %s after %d s" % [roundi(now), r[0], roundi(now - r[1])])
			elif r[2] < 0.0 and s and galaxy.ship_system(s) != galaxy.ship_system(b0):
				if r[3] == 0.0:
					r[3] = now
					print("[camp] %3ds %s got out of the home system" % [roundi(now), r[0]])
		for id in campers:
			var c = arena.ships.get(id)
			if not camper_dead.has(id) and (c == null or not is_instance_valid(c) or not c.alive):
				camper_dead[id] = now
				print("[camp] %3ds camper %d destroyed" % [roundi(now), id])
		if now >= next_line:
			next_line += 60.0
			var hp := []
			for id in campers:
				var c = arena.ships.get(id)
				hp.append(roundi(c.health_fraction() * 100) if c and is_instance_valid(c) and c.alive else 0)
			var stowed := 0
			var waiting := 0
			for id in spares:
				if arena.ships.has(id) and arena.ships[id].team == 0:
					waiting += 1
					stowed += 1 if arena.ships[id].stowed else 0
			var alive := 0
			for id in seen:
				if seen[id][2] < 0.0:
					alive += 1
			print("[camp] min %d: team 0 ships out %d (alive %d), spares waiting %d (stowed %d), campers hp %s, Outpost %d%%" % [roundi(now / 60.0), seen.size(), alive, waiting, stowed, str(hp), roundi(b0.health_fraction() * 100) if is_instance_valid(b0) and b0.alive else 0])
	var lived := []
	var escaped := 0
	for id in seen:
		var r: Array = seen[id]
		lived.append(roundi((r[2] if r[2] >= 0.0 else 480.0) - r[1]))
		escaped += 1 if r[3] > 0.0 else 0
	print("[camp] END hangar %s: team 0 put out %d ships, lifetimes %s s, %d left the system, campers destroyed %d/%d" % ["ON" if hangar else "OFF", seen.size(), str(lived), escaped, camper_dead.size(), campers.size()])
	get_tree().quit(0)


func _nearest_of(s: Node, ids: Array) -> float:
	var best := 1e9
	for id in ids:
		var c = arena.ships.get(id)
		if c and is_instance_valid(c) and c.alive:
			best = minf(best, c.global_position.distance_to(s.global_position))
	return best


# --- Test: --cruise-test (v0.15: Shift taps can't bank speed) -------------------

## Sound clip (dev, --jump-clip): your ship jumps through the gate (charge,
## count-in, go, arrive), then starts an emergency jump (pulses), then another
## ship 250 m away charges an emergency jump while you watch (you hear its pulses).
func _jump_clip(ship: Node, cam: Camera3D, gate: Vector3, out: Vector3) -> void:
	ship.global_position = gate + out * 150.0
	ship.velocity = Vector3.ZERO
	var follow := func(secs: float, helm: Dictionary, who: Node) -> void:
		var t := 0.0
		while t < secs:
			ship.set_meta("test_helm", helm)
			var b: Basis = who.global_basis
			cam.global_position = who.global_position + b.z * 45.0 + b.y * 14.0 + b.x * 10.0
			cam.look_at(who.global_position - b.z * 30.0, Vector3.UP)
			cam.current = true
			await get_tree().process_frame
			t += get_process_delta_time()
	await follow.call(1.5, {"pilot": 1, "jump": 0, "ejump": 0}, ship)
	await follow.call(1.0, {"pilot": 1, "jump": 1, "ejump": 0}, ship)
	print("JUMPCLIP gate charge started: charge %.3f kind %d note '%s'" % [ship.jump_charge, ship.jump_kind, ship.jump_note])
	var waited := 0.0
	while ship.jump_charge > 0.0 and waited < 25.0:
		await follow.call(0.5, {"pilot": 1, "jump": 1, "ejump": 0}, ship)
		waited += 0.5
	print("JUMPCLIP gate charge ended after %.1f s: charge %.3f" % [waited, ship.jump_charge])
	await follow.call(3.0, {"pilot": 1, "jump": 1, "ejump": 0}, ship)
	await follow.call(1.0, {"pilot": 1, "jump": 1, "ejump": 1}, ship)
	print("JUMPCLIP emergency started: charge %.3f kind %d note '%s'" % [ship.jump_charge, ship.jump_kind, ship.jump_note])
	await follow.call(9.0, {"pilot": 1, "jump": 1, "ejump": 1}, ship)
	await follow.call(1.0, {"pilot": 1, "jump": 1, "ejump": 2}, ship)   # cancel
	var other = null
	for id in arena.ships:
		var o = arena.ships[id]
		if o != ship and o.alive and not is_base(o) and "jump_kind" in o and o.types.size() > 3:
			other = o
			break
	if other == null:
		print("JUMPCLIP no other ship")
		return
	other.global_position = ship.global_position + ship.global_basis.x * 250.0
	other.velocity = Vector3.ZERO
	other.set_meta("test_helm", {"pilot": 1, "ejump": 0})
	await follow.call(1.0, {"pilot": 1, "jump": 1, "ejump": 2}, ship)
	other.set_meta("test_helm", {"pilot": 1, "ejump": 1})
	await follow.call(0.5, {"pilot": 1, "jump": 1, "ejump": 2}, ship)
	print("JUMPCLIP other emergency: charge %.3f kind %d note '%s' at %d m" % [other.jump_charge, other.jump_kind, other.jump_note, int(other.global_position.distance_to(ship.global_position))])
	if "--clip-lost" in OS.get_cmdline_user_args():
		# A hit on the other ship's drive stops its emergency charge.
		await follow.call(8.0, {"pilot": 1, "jump": 1, "ejump": 2}, ship)
		for i in other.types.size():
			if int(Defs.MODULES[other.types[i]].get("jump", 0)) > 0:
				other._hurt(i, 5.0, arena)
				break
		await follow.call(4.0, {"pilot": 1, "jump": 1, "ejump": 2}, ship)
	elif "--clip-fight" in OS.get_cmdline_user_args():
		# Both ships "fire" (their guns' real Sfx.weapon sounds, +2 dB for yours)
		# every 2.3 s: the pulses must be findable between the volleys.
		var tf := 0.0
		while tf < 27.0:
			for who in [ship, other]:
				for i in who.types.size():
					if Defs.MODULES[who.types[i]].has("weapon"):
						Sfx.weapon(who.types[i], who.global_position + who.global_basis * who.cell_pos(i), 2.0 if who == ship else 0.0)
			await follow.call(2.3, {"pilot": 1, "jump": 1, "ejump": 2}, ship)
			tf += 2.3
	else:
		await follow.call(27.0, {"pilot": 1, "jump": 1, "ejump": 2}, ship)
	print("JUMPCLIP done: other charge %.3f" % other.jump_charge)

## Sound clip (dev, --cruise-clip --clip-flight): your own ship in quiet
## flight: rest, push, coast, cruise, coast, a turn, a boost, a far shot, reactor lost.
func _flight_clip(ship: Node, cam: Camera3D, fwd: Vector3) -> void:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 30)
	label.position = Vector2(40, 30)
	var layer := CanvasLayer.new()
	layer.layer = 100
	layer.add_child(label)
	get_tree().root.add_child(layer)
	var go := Vector3(0, 0, -1)
	var steps := [["at rest", 5.0, Vector3.ZERO, fwd, false], ["pushing", 5.0, go, fwd, false], ["coasting", 4.0, Vector3.ZERO, fwd, false],
		["cruise key held", 7.0, go, fwd, true], ["cruise let go, coasting", 7.0, Vector3.ZERO, fwd, false],
		["turning", 3.0, Vector3.ZERO, -fwd, false], ["pushing, then a boost", 3.0, go, -fwd, false], ["the boost", 2.5, go, -fwd, false],
		["at rest again", 5.0, Vector3.ZERO, -fwd, false], ["at rest, heard on foot", 4.0, Vector3.ZERO, -fwd, false], ["a laser shot 250 m away", 4.0, Vector3.ZERO, -fwd, false], ["reactor lost", 3.0, Vector3.ZERO, -fwd, false]]
	for st in steps:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), st[0]])
		label.text = String(st[0]).to_upper()
		match st[0]:
			"at rest again":
				ship.velocity = Vector3.ZERO
			"the boost":
				Sfx.play("boost_burst", ship.global_position, 0.0, 0.0, ship)
			"at rest, heard on foot":
				arena.set_meta("snd_foot", true)
			"a laser shot 250 m away":
				arena.remove_meta("snd_foot")
				Sfx.play("laser_fire_m", ship.global_position + Vector3(0, 0, 250))
			"reactor lost":
				for i in ship.types.size():
					if Defs.family(ship.types[i]) == "reactor":
						ship.hp[i] = 0.0
		var t := 0.0
		var pushed := 0.0
		while t < float(st[1]):
			ship.set_meta("test_helm", {"pilot": 1, "move": st[2], "heading": st[3], "cruise": st[4]})
			var b: Basis = ship.global_basis
			cam.global_position = ship.global_position + b.z * 45.0 + b.y * 14.0
			cam.look_at(ship.global_position - b.z * 30.0, Vector3.UP)
			cam.current = true
			await get_tree().process_frame
			t += get_process_delta_time()
			pushed = maxf(pushed, arena.get_node("OwnShipSound").push)
		print("FLIGHT %s: state %d, %d m/s, hardest push %.2f, now %.2f" % [st[0], ship.cruise_state, roundi(ship.velocity.length()), pushed, arena.get_node("OwnShipSound").push])


func run_cruise_test() -> void:
	var clip := "--cruise-clip" in OS.get_cmdline_user_args() or "--jump-clip" in OS.get_cmdline_user_args()
	if not clip:
		Engine.physics_ticks_per_second = 20
		Engine.max_physics_steps_per_frame = 1
	var fail := func(why: String):
		print("CRUISE TEST FAILED: ", why)
		get_tree().quit(1)
	await get_tree().create_timer(1.0).timeout
	var ship = null
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team == 0 and o.alive and not is_base(o) and not spares.has(id):
			ship = o
			break
	if ship == null:
		return fail.call("no team-0 ship")
	# Open space: just inside a gate of the home system, nose outward, no
	# hazard steering, nobody near (cruise is blocked near enemies).
	var home: int = galaxy.system_of(ship.global_position)
	var to: int = galaxy.system(home).links[0]
	var gate: Vector3 = galaxy.jump_point(home, to)
	var centre: Vector3 = galaxy.system(home).offset
	var out: Vector3 = (centre - gate).normalized()
	ship.global_position = gate + out * 1500.0
	ship.look_at(ship.global_position + Vector3(out.x, 0, out.z).normalized(), Vector3.UP)
	ship.velocity = Vector3.ZERO
	ship.set_meta("coast", true)
	for id in arena.ships:
		var o = arena.ships[id]
		if o != ship and not is_base(o) and o.global_position.distance_to(ship.global_position) < 6000.0:
			o.global_position += Vector3(0, 20000, 0)
	var fwd: Vector3 = -ship.global_basis.z
	var helm := func(on: bool) -> Dictionary:
		return {"pilot": 1, "move": Vector3(0, 0, -1), "heading": fwd, "cruise": on}
	var boosted := [false]   # an array: lambdas copy plain values
	if clip:
		# Sound clip (dev): your ship's cruise from behind - a 0.3 s tap (spool
		# starts and drops), then held 5 s (spool, engage), then released (wind-down).
		arena.set_meta("snd_mine", ship.ship_id)
		if not "--clip-space" in OS.get_cmdline_user_args():
			Sfx._buses()   # star events near the home system would cover the cues: space muted for the clip only (not saved)
			for parent in [Sfx.BUS_OUT, Sfx.BUS_IN]:
				AudioServer.set_bus_mute(AudioServer.get_bus_index(Sfx.cat_bus("space", parent)), true)
		var cam := Camera3D.new()
		cam.far = 30000.0
		get_tree().root.add_child(cam)
		if "--jump-clip" in OS.get_cmdline_user_args():
			await _jump_clip(ship, cam, gate, out)
			get_tree().quit(0)
			return
		if "--clip-flight" in OS.get_cmdline_user_args():
			await _flight_clip(ship, cam, fwd)
			get_tree().quit(0)
			return
		var steps := [[2.0, false], [0.3, true], [2.5, false], [5.0, true], [5.0, false]]
		for st in steps:
			var t := 0.0
			while t < float(st[0]):
				ship.set_meta("test_helm", helm.call(st[1]))
				var b: Basis = ship.global_basis
				cam.global_position = ship.global_position + b.z * 45.0 + b.y * 14.0 + b.x * 10.0
				cam.look_at(ship.global_position - b.z * 30.0, Vector3.UP)
				cam.current = true
				await get_tree().process_frame
				t += get_process_delta_time()
			print("CRUISECLIP %.1f state %d v %d" % [t, ship.cruise_state, roundi(ship.velocity.length())])
		get_tree().quit(0)
		return
	var run := func(on_s: float, off_s: float, secs: float) -> float:
		# Nobody near (newly printed or launched ships would block cruise).
		for id in arena.ships:
			var o = arena.ships[id]
			if o != ship and not is_base(o) and o.global_position.distance_to(ship.global_position) < 8000.0:
				o.global_position += Vector3(0, 20000, 0)
		var top := 0.0
		var t := 0.0
		while t < secs:
			ship.set_meta("test_helm", helm.call(fmod(t, on_s + off_s) < on_s))
			await get_tree().physics_frame
			t += 1.0 / 20.0
			if not is_instance_valid(ship):
				break
			# Shift boosts in a fight (a stray hit or a passer-by): that is
			# boost, not banked cruise speed, so it does not count here.
			if ship.boosting or ship.shift_boost:
				boosted[0] = true
				continue
			top = maxf(top, ship.velocity.length())
			if OS.has_environment("CRUISE_DEBUG") and Engine.get_physics_frames() % 10 == 0:
				var near := []
				for oid in arena.ships:
					var o = arena.ships[oid]
					if is_instance_valid(o) and o != ship and o.alive and o.global_position.distance_to(ship.global_position) < 2000.0:
						near.append("%s t%d %dm" % [o.display_name(), o.team, roundi(o.global_position.distance_to(ship.global_position))])
				print("[cr] t %.1f st %d v %d boost %s fight %s gfight %s near %s" % [t, ship.cruise_state, roundi(ship.velocity.length()), ship.shift_boost, ShipSystems.in_fight(ship, arena), galaxy.in_fight(ship), near])
		return top
	# Full thrust, no cruise: the normal top speed.
	var plain: float = await run.call(0.0, 1.0, 20.0)
	var normal: float = ship.normal_top
	print("cruise: plain thrust %d m/s (normal top %d)" % [roundi(plain), roundi(normal)])
	# 1. Hammering the key (0.25 s taps) gives nothing.
	var hammer: float = await run.call(0.25, 0.25, 30.0)
	if hammer > maxf(normal, plain) * 1.08:
		return fail.call("hammered taps reached %d m/s, normal %d" % [roundi(hammer), roundi(normal)])
	print("cruise: 30 s of hammered taps: %d m/s%s" % [roundi(hammer), " (some frames boosted: a fight came by, not counted)" if boosted[0] else ""])
	# 2. A held cruise is much faster.
	var held: float = await run.call(8.0, 0.0, 8.0)
	if held < normal * 1.8:
		return fail.call("held cruise only reached %d m/s" % roundi(held))
	print("cruise: 8 s held: %d m/s" % roundi(held))
	# 3. Released, it bleeds back to normal within a few seconds.
	await run.call(0.0, 1.0, 6.0)
	if ship.velocity.length() > maxf(normal, plain) * 1.08:
		return fail.call("6 s after release still %d m/s" % roundi(ship.velocity.length()))
	print("cruise: 6 s after release: %d m/s" % roundi(ship.velocity.length()))
	var clear_at: Vector3 = ship.global_position
	# 4. Long taps (2 s on, 1 s off) never climb past one 2 s cruise.
	ship.velocity = Vector3.ZERO
	await run.call(0.0, 1.0, 6.0)
	var one: float = await run.call(2.0, 4.0, 6.0)
	# Speed left over from the last tap adds a little; it must not grow.
	var early: float = await run.call(2.0, 1.0, 9.0)
	var late: float = await run.call(2.0, 1.0, 21.0)
	if early > one * 1.3 or late > early * 1.05:
		return fail.call("2 s taps banked speed: one %d, first three %d, next seven %d m/s" % [roundi(one), roundi(early), roundi(late)])
	print("cruise: one 2 s tap %d m/s; taps in a row: first three %d, next seven %d m/s" % [roundi(one), roundi(early), roundi(late)])
	# 5. Fights: cruise can't start in one; a running cruise keeps going
	# while held; a neutral NPC miner near you is no fight.
	ship.velocity = Vector3.ZERO
	await run.call(0.0, 1.0, 2.0)
	ship.set_meta("foe_hit_t", Defs.game_time())
	await run.call(2.0, 0.0, 2.0)
	if ship.cruise:
		return fail.call("cruise started inside a fight")
	ship.set_meta("foe_hit_t", -100.0)
	# The fight linger counts wall seconds and the test runs faster than
	# that, so end it by hand: the next press is made in calm space.
	ship.remove_meta("fight_until")
	await run.call(0.0, 1.0, 1.0)
	ship.remove_meta("fight_until")
	ship.global_position = clear_at   # the taps before may have ended at a dust cloud, which stops a cruise
	ship.velocity = Vector3.ZERO
	# Press in calm space (a real foe can pass by: wait it out), and only
	# start the fight once the cruise really runs.
	var calm := 0
	while ShipSystems.shift_fight(ship, arena) and calm < 1800:
		calm += 1
		await get_tree().physics_frame
	ship.set_meta("test_helm", helm.call(true))
	for k in 300:   # a loaded machine can take longer to get there
		await get_tree().physics_frame
		if ship.cruise:
			break
	if not ship.cruise:
		return fail.call("no cruise 5 s after pressing Shift in calm space (fight: '%s', note: '%s')" % [ShipSystems._fight_why(ship, arena), ship.jump_note])
	ship.set_meta("foe_hit_t", Defs.game_time())
	for k in 20:
		await get_tree().physics_frame
	if not ship.cruise:
		return fail.call("a running cruise stopped when a fight began under a held key (note: '%s')" % ship.jump_note)
	ship.set_meta("foe_hit_t", -100.0)
	await run.call(0.0, 1.0, 1.0)
	# QA r14 guard: a Shift held from a fight into calm space must not stay a
	# boost with no reason (409 reasonless boost frames, cruise never came).
	ship.remove_meta("fight_until")
	ship.set_meta("foe_hit_t", Defs.game_time())
	ship.set_meta("test_helm", helm.call(true))
	for k in 10:
		await get_tree().physics_frame
	if not ship.shift_boost:
		return fail.call("Shift held in a fight did not boost")
	ship.set_meta("foe_hit_t", -100.0)
	ship.remove_meta("fight_until")
	for k in 40:
		ship.set_meta("test_helm", helm.call(true))
		await get_tree().physics_frame
		if ship.shift_boost and ShipSystems._fight_why(ship, arena).strip_edges() == "" and float(ship.get_meta("fight_until", -1.0)) <= Defs.game_time():
			return fail.call("a held Shift kept boosting after the fight ended (no reason)")
	print("cruise: a held boost ends with the fight")
	ship.set_meta("test_helm", helm.call(false))
	await run.call(0.0, 1.0, 1.0)
	var npc = null
	for id in arena.ships:
		var o = arena.ships[id]
		if o.alive and o.team == Haulers.TRADER_TEAM:
			npc = o
			break
	if npc:
		var keep: Vector3 = npc.global_position
		npc.global_position = ship.global_position + Vector3(0, 0, 400)
		var neutral: bool = galaxy.in_fight(ship)
		npc.global_position = keep
		if neutral:
			return fail.call("a neutral NPC trader 400 m away counted as a fight")
		print("cruise: a neutral trader near you is no fight")
	print("cruise: no start in a fight; a running cruise keeps going while held")
	print("CRUISE TEST PASSED")
	get_tree().quit(0)


# --- Test: --sun-test (v0.15 rule 3: hand flight is never protected) -----------
## A hand-flown ship aimed at the home star is never bent or braked and burns
## up. A cruising ship aimed the same way is steered round it (G: "unless you
## chose some fast travel stuff").

func run_sun_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	var fail := func(why: String):
		print("SUN TEST FAILED: ", why)
		get_tree().quit(1)
	await get_tree().create_timer(1.0).timeout
	var ph = galaxy.phenomena
	var picked := []
	for id in arena.ships:
		var o = arena.ships[id]
		if o.alive and not is_base(o) and not spares.has(id) and o.team in [0, 1] and o.has_family("thruster"):
			picked.append(o)
	if picked.size() < 2 or ph == null:
		return fail.call("need two ships and phenomena")
	var home: int = galaxy.ship_system(picked[0])
	var list: Array = ph.stars(galaxy.system(home))
	if list.is_empty() or str(list[0][1].kind) != "star" or float(list[0][1].get("binary", 0.0)) > 0.0:
		# A brown dwarf, hole or binary home (a binary's stars move away from
		# the aim point): run in the first system with one plain star.
		for sy in galaxy.data.systems:
			var l2: Array = ph.stars(sy)
			if not l2.is_empty() and str(l2[0][1].kind) == "star" and float(l2[0][1].get("binary", 0.0)) == 0.0:
				home = int(sy.id)
				list = l2
				break
	if list.is_empty() or str(list[0][1].kind) != "star":
		return fail.call("no system has a star")
	var c: Vector3 = list[0][0]
	var r: float = float(list[0][1].r)
	# Start just outside the heat (space-big: heat reaches out to 1.8 radii).
	var heat_max: float = float(list[0][1].get("heat", 0.0))
	if "pulsating" in SystemTypes.T[galaxy.system(home).type].effects:
		heat_max *= 1.0 + float(ph.PULSE_SWING)   # a Cepheid breathes out past its resting heat
	var start_d := maxf(r * 1.15 + 800.0, heat_max * 1.06 + 900.0)
	var runs := [[picked[0], false], [picked[1], true]]
	# --sun-clip: a chase camera and a readout, for --write-movie.
	var clip: bool = "--sun-clip" in OS.get_cmdline_user_args()
	var cam: Camera3D = null
	var lbl: Label = null
	if clip:
		cam = Camera3D.new()
		cam.far = 400000.0
		add_child(cam)
		cam.current = true
		var cl := CanvasLayer.new()
		cl.layer = 100
		var bg := ColorRect.new()
		bg.color = Color(0, 0, 0, 0.7)
		bg.position = Vector2(0, get_viewport().get_visible_rect().size.y - 96)
		bg.size = Vector2(get_viewport().get_visible_rect().size.x, 96)
		cl.add_child(bg)
		lbl = Label.new()
		lbl.add_theme_font_size_override("font_size", 24)
		lbl.position = Vector2(24, get_viewport().get_visible_rect().size.y - 86)
		cl.add_child(lbl)
		add_child(cl)
	for k in runs.size():
		var ship = runs[k][0]
		var cruise: bool = runs[k][1]
		var side := Vector3(cos(k * 2.4), 0.0, sin(k * 2.4))
		# A line clear of clouds and fields (they slow ships on purpose; the
		# test is about the star, not about them).
		var sysd: Dictionary = galaxy.system(home)
		for turn in 24:
			var ang := k * 2.4 + turn * 0.26
			side = Vector3(cos(ang), 0.0, sin(ang))
			var clear := true
			for f in sysd.features:
				if f.kind in ["belt", "rings", "comet", "world_tail", "gas_flash", "consumed", "lagrange"] or not f.has("radius"):
					continue
				var fp: Vector3 = sysd.offset + GalaxyGen.feature_pos(f, ph.clock())
				if Geometry3D.get_closest_point_to_segment(fp, c + side * start_d, c).distance_to(fp) < float(f.radius) + 500.0:
					clear = false
					break
			for pl in sysd.planets:   # a world in the way bounces the ship round
				var pp: Vector3 = sysd.offset + GalaxyGen.planet_pos(pl, ph.clock())
				if Geometry3D.get_closest_point_to_segment(pp, c + side * start_d, c).distance_to(pp) < float(pl[1]) * 1.5 + 800.0:
					clear = false
			for stm in sysd.get("storms", []):
				var sp: Vector3 = sysd.offset + (stm.pos as Vector3)
				if Geometry3D.get_closest_point_to_segment(sp, c + side * start_d, c).distance_to(sp) < float(stm.radius) + 500.0:
					clear = false
			if clear:
				break
		galaxy.place(ship, home, c + side * start_d)   # space-local: both runs in the home system
		ship.velocity = Vector3.ZERO
		ship.look_at(c, Vector3.UP)
		ship.set_meta("coast", true)
		var aim: Vector3 = (c - ship.global_position).normalized()
		var worst := 0.0
		var braked := -1.0
		var top_v := 0.0
		var closest := 1e12
		var t := 0.0
		# Giant stars start far out (their heat reaches 40+ km): more time.
		var limit: float = 75.0 if clip and cruise else maxf(240.0, (start_d - r) / 80.0 + 120.0)
		while t < limit and ship.alive:
			ship.set_meta("test_helm", {"pilot": 1, "move": Vector3(0, 0, -1), "heading": aim, "cruise": cruise})
			await get_tree().physics_frame
			t += 0.05
			if not is_instance_valid(ship):
				break
			if clip:
				# Behind the ship on its starting line, looking at the star:
				# a hand-flown ship stays on that line, cruise swings off it.
				var to_star: Vector3 = (c - ship.global_position).normalized()
				cam.global_position = ship.global_position - to_star * (ship.radius * 6.0 + 40.0) + Vector3.UP * (ship.radius * 2.0 + 12.0)
				cam.look_at(ship.global_position + to_star * 400.0, Vector3.UP)
				lbl.text = "%s  %s\n%d m to the star's surface   speed %d m/s   hull %d %%" % [
					"HAND FLIGHT (W held, no cruise): nothing steers or brakes" if not cruise else "CRUISE (Shift held): cruise steers round the star",
					ship.display_name(), roundi(ship.global_position.distance_to(c) - r), roundi(ship.velocity.length()), roundi(ship.health_fraction() * 100)]
			closest = minf(closest, ship.global_position.distance_to(c))
			var v: float = ship.velocity.length()
			# Braking counts only before the heat: inside it, burning thrusters
			# slow a ship on their own (space-big heat starts at 1.8 radii).
			if not cruise and braked < 0.0 and ship.health_fraction() > 0.95 and v < top_v * 0.85 and ship.global_position.distance_to(c) > heat_max * 1.06 + 600.0:
				braked = closest - r
			top_v = maxf(top_v, v)
			if ship.velocity.length() > 5.0 and not cruise and t > 3.0:
				var bend := rad_to_deg(ship.velocity.angle_to(aim))
				if bend > worst + 1.0 and OS.has_environment("SUN_DEBUG"):
					print("[sun] t %.1f d %d speed %d bend %.1f hp %d%% last_harm %s" % [t, roundi(ship.global_position.distance_to(c) - r), roundi(ship.velocity.length()), bend, roundi(ship.health_fraction() * 100), ship.get_meta("last_harm", "")])
				worst = maxf(worst, bend)
		var died: bool = not is_instance_valid(ship) or not ship.alive
		print("sun: %s %s: %s after %d s, closest %d m (star r %d m), worst bend %.1f deg" % [
			"cruise" if cruise else "hand", runs[k][0].display_name() if is_instance_valid(runs[k][0]) else "ship",
			"burned up" if died else "alive", roundi(t), roundi(closest), roundi(r), worst])
		if not cruise:
			if not died:
				return fail.call("a hand-flown ship flew at the star for %d s and lived (closest %d m)" % [roundi(t), roundi(closest)])
			# Worlds' pull bends a long giant-star approach up to ~13 deg;
			# avoidance turns 30+ deg.
			if worst > 20.0:
				return fail.call("hand flight was bent %.1f deg off its line" % worst)
			if braked > 0.0:
				return fail.call("hand flight was braked at %d m from the surface" % roundi(braked))
		elif died:
			return fail.call("cruise flew into the star")
	print("SUN TEST PASSED")
	get_tree().quit(0)


# --- Test: --core-hide-test (G 23 Dec: hidden until stolen) --------------------------

## What a team is told about Core t, on this machine and over the network:
## "" if nothing gives it away, else what did.
func _core_leak(team: int, t: int) -> String:
	var sent: Dictionary = _state(team)
	var c: Dictionary = sent.cores[t]
	if c.state != "hidden" or int(c.carrier) != 0 or c.pos != Vector3.ZERO or int(c.sys) != -1:
		return "network data %s" % str(c)
	if sent.revealed.has(t) or sent.reveal_pos.has(t):
		return "the reveal of its team's ships"
	for g in Objectives.compute(arena, galaxy, self, team, null):
		if Clarity.TEAM_NAMES[t % 4] in str(g.text) + str(g.mark):
			return "goal '%s'" % g.text
	return ""


func run_core_hide_test() -> void:
	var fail := func(why: String):
		print("CORE HIDE TEST FAILED: ", why)
		get_tree().quit(1)
	await get_tree().create_timer(2.0).timeout
	# No screen, line or marker may read the raw table (host player = a team).
	for f in ["res://scripts/galaxy/galaxy_hud.gd", "res://scripts/galaxy/objectives.gd"]:
		var src := FileAccess.get_file_as_string(f)
		if src.contains("rules.cores[") or src.contains("in rules.cores:") or src.contains("rules.cores.get("):
			return fail.call("%s reads rules.cores directly" % f)
	var t := 1
	var c: Dictionary = cores[t]
	# A system with no Outpost: near one, the thief's Dart delivers the Core.
	var far := -1
	for sy in galaxy.data.systems:
		if sy.homes.is_empty() and not galaxy.no_entry(sy.id) and not sy.has("tangle"):
			far = sy.id
	if far < 0:
		return fail.call("setup: no system without an Outpost")
	var spot := Vector3(GalaxyGen.inner_orbit(galaxy.system(far)) * 1.5, 0, 0)
	var own_id: int = arena.spawn_ship_at(t, "Dart", DesignLib.get_design("Dart"), galaxy.to_world(far, spot), 0.0, far)
	var thief_id: int = arena.spawn_ship_at(0, "Dart", DesignLib.get_design("Dart"), galaxy.to_world(far, spot + Vector3(0, 0, 9000)), 0.0, far)
	await get_tree().physics_frame
	var own = arena.ships[own_id]
	var thief = arena.ships[thief_id]
	# Loose: everyone sees it (that is how it gets fought over).
	c.state = "carried"
	c.carrier = own_id
	c.sys = far
	_drop_core(t, own.global_position + Vector3(0, 0, 3000), "test")
	await get_tree().create_timer(1.5).timeout
	if cores_for(0)[t].state != "dropped" or not reveal_pos.has(t):
		return fail.call("a loose Core must show to everyone")
	# Its own team picks it up by touching it: gone from enemy eyes at once.
	var loose := told_all
	own.global_position = c.pos
	await get_tree().create_timer(1.0).timeout
	if c.state != "carried" or c.carrier != own_id:
		return fail.call("setup: the owner did not pick it up (%s)" % c.state)
	if told_all != loose + 2:   # its sound and its line
		return fail.call("everybody read that the Core was loose, but not that its owners have it back (%d of 2 told)" % (told_all - loose))
	var until := clock + 65.0   # past the next minute's reveal
	while clock < until:
		var leak := _core_leak(0, t)
		if leak != "":
			return fail.call("an owner-carried Core leaks to the enemy: %s" % leak)
		if cores_for(t)[t].state != "carried" or _state(t).cores[t].carrier != own_id:
			return fail.call("the owners lost sight of their own Core")
		await get_tree().physics_frame
	print("core hide: owner-carried for 65 s, nothing sent or shown to the enemy; owners see it")
	# Stolen: shows to everyone.
	c.carrier = thief_id
	c["from"] = home_base(t).ship_id   # as if the thief had taken over the ship that hid it
	await get_tree().create_timer(1.5).timeout
	for team in [0, t]:
		var k: Dictionary = _state(team).cores[t]
		if k.state != "carried" or int(k.carrier) != thief_id or (k.pos as Vector3).distance_to(thief.global_position) > 50.0:
			return fail.call("a stolen Core does not show to team %d: %s" % [team, str(k)])
	print("core hide: stolen, shown to both teams")
	# Taken out of the own vault: enemies get exactly the data they got before.
	thief.alive = false
	thief.destroyed.emit(thief)
	var b: Node = home_base(t)
	var told2 := told_all
	_core_home(t, b)
	if told_all < told2 + 2:
		return fail.call("a stolen Core won back came home without the news to all")
	galaxy.place(own, galaxy.ship_system(b), b.global_position + Vector3(0, 0, b.radius + own.radius + 100.0))
	await get_tree().create_timer(1.0).timeout
	# The Outpost itself drifts by millimetres: compare its place to the metre.
	var told := func() -> String:
		var e: Dictionary = _state(0).cores[t].duplicate()
		var off: float = (e.pos as Vector3).distance_to(vault_world(b))
		e.pos = "at the vault" if off < 1.0 else str(e.pos)
		return var_to_str(e)
	var before: String = told.call()
	if _state(0).cores[t].state != "vault":
		return fail.call("enemies are told what is in the vault: %s" % before)
	var hold := func(team: int, secs: float) -> void:   # USE held at the vault
		arena.crew[1] = {"team": team, "ship": 0, "seat": "", "walk": b.ship_id, "home": -1, "hp": Defs.CREW_HP, "dead": 0.0}
		for k in int(secs * 20.0):
			boarder_work(1, b, vault_index(b), 0.05)
		arena.crew.erase(1)
	hold.call(t, 4.0)
	if c.state != "home":
		return fail.call("the owner's Core left the vault after 4 s, before the hold ended")
	await get_tree().create_timer(1.0).timeout
	hold.call(t, 5.2)
	own = arena.ships.get(c.carrier)
	if c.state != "carried" or own == null or own.team != t or is_base(own) or spares.has(own.ship_id):
		return fail.call("the owner's take-out: %s aboard %s" % [c.state, str(c.carrier)])
	for k in 60:
		await get_tree().physics_frame
		if c.state != "carried":
			return fail.call("the Core snapped back into the vault it came from (%s)" % c.state)
		if told.call() != before:
			return fail.call("a take-out tells the enemy: %s, was %s" % [told.call(), before])
	if cores_for(t)[t].state != "carried" or reveal_pos.has(t):
		return fail.call("after the take-out the owners must see the carrier, nobody else")
	# The same hold puts it back, silently, and takes it out again.
	var told1 := told_all
	hold.call(t, 4.0)
	if c.state != "carried":
		return fail.call("the Core went back after 4 s, before the hold ended")
	await get_tree().create_timer(1.0).timeout
	hold.call(t, 5.2)
	if c.state != "home" or told_all != told1 or told.call() != before:
		return fail.call("putting it back: %s, news to all %d, enemy knows %s" % [c.state, told_all - told1, told.call()])
	await get_tree().create_timer(1.0).timeout
	hold.call(t, 5.2)
	own = arena.ships.get(c.carrier)
	if c.state != "carried" or own == null:
		return fail.call("it cannot be taken out again after it was put back (%s)" % c.state)
	hold.call(0, 6.0)   # a boarder finds the vault empty
	if c.state != "carried" or c.carrier != own.ship_id:
		return fail.call("a boarder stole a Core that is not there")
	var near: Vector3 = b.global_position + Vector3(0, 0, b.radius + own.radius + 100.0)
	own.global_position = near + Vector3(0, 0, TAKEOUT_AWAY + 500.0)
	await get_tree().create_timer(0.5).timeout
	# What the owners' map draws YOUR CORE from follows the ship off the dock.
	var map_pos: Vector3 = _state(t).cores[t].pos
	if map_pos.distance_to(own.global_position) > 50.0 or map_pos.distance_to(b.global_position) < TAKEOUT_AWAY:
		return fail.call("YOUR CORE on the owners' map does not follow the carrier: %.0f m off" % map_pos.distance_to(own.global_position))
	var told0 := told_all
	own.global_position = near
	own.velocity = Vector3.ZERO
	await get_tree().create_timer(0.5).timeout
	if told_all != told0:
		return fail.call("the enemy is told that a Core it never knew was out is back home")
	if c.state != "home":
		return fail.call("the Core does not go back into its vault after a trip (%s)" % c.state)
	print("core hide: taken out of the own vault, enemy data unchanged, empty vault gives nothing, back home after a trip")
	print("CORE HIDE TEST PASSED")
	get_tree().quit(0)


## A base cannot fly, and nobody tows or pushes it either (vision 23 Dec): a
## Vanguard at full thrust pulls at it with its beam, then leans on it, 20 s
## each. Returns how far it went.
func _shove_base(b: Node, sid: int) -> Array:
	var gone := []
	for ram in [false, true]:
		var from: Vector3 = b.global_position
		var s = arena.ships[arena.spawn_ship_at(1, "Vanguard", with_jump_drive(DesignLib.get_design("Vanguard")), from + Vector3(48 if ram else 100, 0, 0), 0.0, sid)]
		s.look_at(from if ram else from + Vector3(1000, 0, 0), Vector3.UP)
		s.set_meta("test_helm", {"move": Vector3(0, 0, -1), "turn": Vector3.ZERO})
		var t0 := clock
		while clock - t0 < 20.0:
			await get_tree().physics_frame
			for i in s.hp.size():
				s.hp[i] = s.max_hp[i]
			if not ram:
				s.tractor_on = "ship:%d" % b.ship_id
				s.tractor_mod = s.types.find("tractor")
				s.tractor_time = 5.0
		gone.append(b.global_position.distance_to(from))
		print("  %s: ship now %.0f m from the Outpost" % ["leaning" if ram else "tractor", s.global_position.distance_to(b.global_position)])
		b.global_position = from
		arena.ships.erase(s.ship_id)
		s.queue_free()
	return gone


# --- Test: --core-carry-test: a stolen Core reaches the thief's vault ---------------
# Soak 24 Dec: a Dart and a Wayfarer took a Core and had it aboard for 13 minutes.

const CARRY_LIMIT := 900.0   # s from the enemy Outpost to the own vault over three systems; an empty Dart needs some 9 min

const CARRY_CRUISES := 25   # over three systems; 45 when it let go before every point it passed (24 Dec)

func run_core_carry_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	var b := home_base(0)
	var sid: int = galaxy.ship_system(b)
	for id in arena.ships.keys():   # only the Outposts and the thief
		var o = arena.ships[id]
		if not is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var bad := []
	print("core carry: route ", galaxy.route(sid, galaxy.ship_system(home_base(1))))
	for design in ["Dart", "Wayfarer"] if "--carry-both" in OS.get_cmdline_user_args() else ["Dart"]:
		cores[0].state = "home"
		var at: Vector3 = b.global_position + Vector3(0, 0, b.radius + 300.0)
		_drop_core(0, at, "test")
		cores[0].sys = sid
		cores[0].countdown = countdown_time()
		var id: int = arena.spawn_ship_at(1, design, with_jump_drive(DesignLib.get_design(design)), at + Vector3(0, 0, 30.0), 0.0, sid)
		var s = arena.ships[id]
		var t0 := clock
		var next := 0.0
		var was: Vector3 = s.global_position
		var spent := [0.0, 0.0, 0.0]
		var shot := 0.0   # by the robbed Outpost, within 3 km of it
		var lost := 0.0   # hit points: it is alone, so what it loses it flew into (or a star's flare: map 15)
		var starts := 0
		var ran := false
		while cores[0].state != "captured" and clock - t0 < CARRY_LIMIT and s.alive:
			await get_tree().physics_frame
			if (int(s.cruise_state) == 2) != ran:
				ran = not ran
				starts += int(ran)
			# The robbed Outpost shoots after it (since 28 Dec its guns bear to all sides).
			var near: bool = galaxy.ship_system(s) == sid and s.global_position.distance_to(b.global_position) < 3000.0
			for i in s.hp.size():
				var hurt := maxf(0.0, s.max_hp[i] - s.hp[i])
				if near:
					shot += hurt
				else:
					lost += hurt
				s.hp[i] = s.max_hp[i]   # it is about the way home, not who wins
			spent[1 if s.jump_charge > 0.0 else (0 if s.cruise_state >= 2 else 2)] += 1.0 / Engine.physics_ticks_per_second
			if clock - t0 >= next:
				next += 20.0
				var h: Dictionary = s.inputs.get("helm", {})
				var here: int = galaxy.ship_system(s)
				var way: Array = galaxy.route(here, galaxy.ship_system(home_base(1)))
				var to: Vector3 = home_base(1).global_position if way.is_empty() else galaxy.jump_point(here, way[0])
				print("  %s %3.0f s: %s in system %d, %.1f km to %s, %.0f m/s, cruise %s (state %d), jump %.1f" % [design, clock - t0, st_prev(s), here, s.global_position.distance_to(to) / 1000.0, "the vault" if way.is_empty() else "the gate", s.global_position.distance_to(was) / 20.0, h.get("cruise", false), s.cruise_state, s.jump_charge])
				was = s.global_position
		if cores[0].state == "captured":
			print("core carry: %s home after %.0f s (%.0f s in cruise, %.0f s charging jumps, %.0f s by hand), %d cruises, %.0f hit points lost to the Outpost, %.0f on the way" % [design, clock - t0, spent[0], spent[1], spent[2], starts, shot, lost])
			if starts > CARRY_CRUISES:
				bad.append("%s let go of its cruise %d times" % [design, starts])
			if lost > 60.0:
				bad.append("%s flew into something" % design)
		else:
			bad.append(design)
			print("core carry: %s NOT home after %.0f s" % [design, clock - t0])
		arena.ships.erase(id)
		s.queue_free()
	print("CORE CARRY TEST PASSED" if bad.is_empty() else "CORE CARRY TEST FAILED: %s" % [bad])
	get_tree().quit(0 if bad.is_empty() else 1)


# --- Test: --core-chase-test: does a pursuer 30 s behind catch a Core thief? --------
# Vision 24 Dec: at least half the time before the first gate, else the carrier
# is too fast (CARRIER_CRUISE down toward a third). Caught = near enough that
# the thief cannot cruise (Galaxy.CRUISE_BLOCK_RANGE).

const CHASE_BEHIND := 30.0   # s

func run_core_chase_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	var b := home_base(0)
	var sid: int = galaxy.ship_system(b)
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var gate: Vector3 = galaxy.jump_point(sid, galaxy.route(sid, galaxy.ship_system(home_base(1)))[0])
	# Outside the reach in which the Outpost itself holds back its cruise.
	var at: Vector3 = b.global_position + (gate - b.global_position).normalized() * 2500.0
	var caught := 0
	var runs := 0
	for pair in [["Dart", "Dart"], ["Dart", "Ranger"], ["Wayfarer", "Dart"], ["Ranger", "Ranger"], ["Vanguard", "Ranger"], ["Dart", "Vanguard"]]:
		cores[0].state = "home"
		_drop_core(0, at, "test")
		cores[0].sys = sid
		cores[0].countdown = countdown_time()
		var tid: int = arena.spawn_ship_at(1, pair[0], with_jump_drive(DesignLib.get_design(pair[0])), at + Vector3(0, 0, 20.0), 0.0, sid)
		var thief = arena.ships[tid]
		thief.look_at(gate, Vector3.UP)
		var hunter = null
		var hid := 0
		var t0 := clock
		var end := ""
		var got := -1.0
		while end == "" and clock - t0 < 600.0:
			await get_tree().physics_frame
			for id in arena.ships.keys():   # what the yards print meanwhile stays out
				var o = arena.ships[id]
				if id != tid and id != hid and not is_base(o) and o.team in [0, 1]:
					arena.ships.erase(id)
					o.queue_free()
			if got < 0.0:
				if cores[0].state == "carried":
					got = clock
			elif hunter == null and clock - got >= CHASE_BEHIND:
				hid = arena.spawn_ship_at(0, pair[1], with_jump_drive(DesignLib.get_design(pair[1])), at, 0.0, sid)
				hunter = arena.ships[hid]
				hunter.look_at(gate, Vector3.UP)
			if not is_instance_valid(thief) or not thief.alive:
				end = "caught and destroyed"
			elif galaxy.ship_system(thief) != sid:
				end = "got away through the gate"
			elif hunter != null and is_instance_valid(hunter) and hunter.global_position.distance_to(thief.global_position) < Galaxy.CRUISE_BLOCK_RANGE:
				end = "caught %.0f km before the gate" % (thief.global_position.distance_to(gate) / 1000.0)
				if "--chase-on" in OS.get_cmdline_user_args():   # dev: what comes of it
					await _chase_on(thief, hunter)
		runs += 1
		if end.begins_with("caught"):
			caught += 1
		print("core chase: %s with the Core, %s 30 s behind: %s after %.0f s" % [pair[0], pair[1], end if end != "" else "no end", clock - got])
		for id in [tid, hid]:
			var o = arena.ships.get(id)
			arena.ships.erase(id)
			if o != null and is_instance_valid(o):
				o.queue_free()
	print("CORE CHASE TEST %s: %d of %d caught at %.2f cruise" % ["PASSED" if caught * 2 >= runs else "FAILED", caught, runs, carrier_cruise()])
	get_tree().quit(0 if caught * 2 >= runs else 1)


## Dev (--core-chase-test --chase-on): five more minutes after the catch.
func _chase_on(thief: Node, hunter: Node) -> void:
	var t0 := clock
	var next := 0.0
	while is_instance_valid(thief) and thief.alive and is_instance_valid(hunter) and hunter.alive and clock - t0 < 300.0 and arena.same_system(thief, hunter):
		await get_tree().physics_frame
		if clock - t0 >= next:
			next += 20.0
			print("    %3.0f s: thief %.0f m/s %s hull %d %%, hunter %.0f m off, %.0f m/s, %s, aims at %s" % [clock - t0, thief.velocity.length(), st_prev(thief), roundi(100.0 * _share(thief)), hunter.global_position.distance_to(thief.global_position), hunter.velocity.length(), st_prev(hunter), "the thief" if hunter.target_id == thief.ship_id else str(hunter.target_id)])
	print("    then: thief %s, hunter %s, after %.0f s" % ["there" if is_instance_valid(thief) and thief.alive else "destroyed", "there" if is_instance_valid(hunter) and hunter.alive else "destroyed", clock - t0])


func _share(s: Node) -> float:
	var have := 0.0
	var full := 0.0
	for i in s.hp.size():
		have += maxf(s.hp[i], 0.0)
		full += s.max_hp[i]
	return have / maxf(full, 1.0)


# --- Test: --bots-ruin-test: a shot-up Outpost of a bot team -------------------------
# Vision 24 Dec: its staff rebuild dock, storage and vault and nothing else (with
# --staff-all, as the knob: refinery, yard and guns too),
# paid, out of a fight; a miner with a full hold waits there and its load pays for
# the dock; an enemy who saw the ruin raids it with less than a whole one takes.
# --no-staff shows that the test catches a base nobody mends.

func run_bots_ruin_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	var econ = arena.economy
	econ.team_bots_on = false   # no orders and no trades: only the staff spend
	econ.prints.clear()
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var b := home_base(1)
	var sid: int = galaxy.ship_system(b)
	var bad := []
	var whole := _stands_now(b)
	# What it takes to raid: whole, without its guns, and with vault and hull gone too.
	_stands[0] = {1: [whole, clock]}
	var full := _raid_need(0, 1)
	var broke := []
	for i in b.types.size():
		var fam := Defs.family(b.types[i])
		if fam == "cargo":
			b.hp[i] = 0.0   # broken: it still stands there
			broke.append(i)
		elif fam in ["dock", "refinery", "yard", "vault", "laser", "hull", "armor"]:
			b._destroy_part.rpc(i)   # shot off, as most of it is after a raid
			broke.append(i)
	b.break_off_loose(arena)
	_stands[0] = {1: [_stands_now(b), clock]}
	var ruin := _raid_need(0, 1)
	_stands[0] = {1: [_stands_now(b), clock - STANDS_MENDED]}
	var later := _raid_need(0, 1)
	if absf(full - RAID_VALUE) > 1.0 or ruin > RAID_VALUE * 0.6 or absf(later - RAID_VALUE) > 1.0:
		bad.append("a raid takes %d on a whole Outpost, %d on the ruin, %d ten minutes later" % [int(full), int(ruin), int(later)])
	print("bots ruin: a raid takes %d on a whole Outpost, %d on this ruin" % [int(full), int(ruin)])
	# Nothing in the store, a miner with ore and refined goods waits at its rock.
	var st: Dictionary = econ.store().store(b.ship_id)
	st.clear()
	if "--no-staff" in OS.get_cmdline_user_args():
		Net.settings["bot_base_rebuild"] = 0.0
	Net.settings["bot_base_rebuild"] = float(Net.settings.get("bot_base_rebuild", BaseStaff.RATE)) * 10.0
	var m: Node = arena.ships[arena.spawn_ship_at(1, "Gleaner", DesignLib.get_design("Gleaner"), b.global_position + Vector3(0, 0, b.radius + 900.0), 0.0, sid)]
	econ.store().put(m, Items.ore("ferrite"), 400.0)
	m.set_meta("hold_full", true)
	var foe: Node = arena.ships[arena.spawn_ship_at(0, "Dart", DesignLib.get_design("Dart"), b.global_position + Vector3(b.radius + 200.0, 0, 0), 0.0, sid)]
	var alive := func(fam: String) -> int:
		return b.count_alive(fam)
	var all := "--staff-all" in OS.get_cmdline_user_args()
	Net.settings["bot_base_rebuild_all"] = all
	var rest := broke.filter(func(i): return not Defs.family(b.types[i]) in BaseStaff.FEW)
	await get_tree().create_timer(4.0).timeout
	if alive.call("dock") > 0:
		bad.append("the staff worked in the middle of a fight")
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	var t0 := clock
	var order := []
	var stocked := false
	while clock - t0 < 120.0 and broke.any(func(i): return b.hp[i] <= 0.0) and not (alive.call("vault") > 0 and (not all or alive.call("laser") == 4)):
		for fam in ["dock", "cargo", "refinery", "yard", "vault", "laser"]:
			if not fam in order and alive.call(fam) > 0:
				order.append(fam)
				print("bots ruin: %s works again after %.0f s" % [fam, clock - t0])
		if not stocked and alive.call("dock") > 0 and alive.call("cargo") > 0:
			stocked = true
		if stocked:   # income: the rest is paid from the store
			st = econ.store().store(b.ship_id)
			econ.store().take(b, Items.ore("ferrite"), 999.0)   # one storage holds one kind
			for k in ["ferrite", "volatiles"]:
				if econ.store().count(b, k) < 300.0:
					econ.store().put(b, k, 100.0)
		await get_tree().physics_frame
	if not all:
		await get_tree().create_timer(20.0).timeout
		# A few of them stand between the body and what it does rebuild.
		var more: int = rest.filter(func(i): return b.hp[i] > 0.0).size()
		print("bots ruin: %d of %d other parts came back with it" % [more, rest.size()])
		if more > rest.size() / 5:
			bad.append("the staff rebuilt %d of %d other parts too" % [more, rest.size()])
	for fam in ["dock", "cargo", "refinery", "yard", "vault", "laser"]:
		if not fam in order and alive.call(fam) > 0:
			order.append(fam)
	# Cargo rooms are only broken and cost nothing: they may come before the
	# dock, which waits for the miner's load.
	# A gun may be on the way to another part.
	var want := ["dock", "refinery", "yard", "vault"] if all else ["dock", "vault"]
	# The refinery carries a storage room since 28 Dec: rebuilt as what stands between.
	if order.filter(func(f): return not f in (["cargo", "laser"] if all else ["cargo", "laser", "refinery"])) != want or order.size() < (6 if all else 3) or order.find("cargo") > 1:
		bad.append("back in this order: %s; the miner %d m from the base with %d in its hold" % [", ".join(order), int(m.global_position.distance_to(b.global_position) - b.radius), int(econ.used(m.ship_id))])
	if float(econ.stats[1].get("spent", 0.0)) < (1000.0 if all else 300.0):
		bad.append("only %d paid" % int(econ.stats[1].get("spent", 0.0)))
	# What hangs free drifts off at the next hit.
	var stood := order.map(func(f): return alive.call(f))
	b.break_off_loose(arena)
	if stood != order.map(func(f): return alive.call(f)):
		bad.append("rebuilt parts hung free: %s stood, then %s of %s" % [stood, order.map(func(f): return alive.call(f)), order])
	print("BOTS RUIN TEST PASSED" if bad.is_empty() else "BOTS RUIN TEST FAILED: " + "; ".join(bad))
	get_tree().quit(0 if bad.is_empty() else 1)


# --- Test: --bots-theft-test: who chases a Core thief, who flies with it ------------
# Vision 24 Dec: of more than two armed ships one stays home, the others hunt
# the thief; two fly with the carrier; nobody sets out for a vault too late;
# a team with a person in it is not flown for them.

func run_bots_theft_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var b := home_base(0)
	var sid: int = galaxy.ship_system(b)
	var at: Vector3 = b.global_position + Vector3(0, 0, 5000.0)
	var put := func(team: int, design: String, off: Vector3) -> Node:
		return arena.ships[arena.spawn_ship_at(team, design, with_jump_drive(DesignLib.get_design(design)), at + off, 0.0, sid)]
	var thief: Node = put.call(1, "Dart", Vector3.ZERO)
	var pals := [put.call(1, "Ranger", Vector3(400, 0, 0)), put.call(1, "Ranger", Vector3(600, 0, 0)), put.call(1, "Dart", Vector3(800, 0, 0))]
	var own := [put.call(0, "Dart", Vector3(0, 0, -4400.0)), put.call(0, "Dart", Vector3(0, 0, -3500.0)), put.call(0, "Ranger", Vector3(0, 0, -3000.0))]
	cores[0].merge({"state": "carried", "carrier": thief.ship_id, "pos": thief.global_position, "sys": sid}, true)
	await get_tree().physics_frame
	var bad := []
	var goals := func(ships: Array) -> Array:
		for s in ships:
			_bot_state.erase(s.ship_id)
		return ships.map(func(s):
			_bot_state[s.ship_id] = _bot_decide(s)
			_bot_state[s.ship_id]["at"] = clock
			return str(_bot_state[s.ship_id].goal))
	var g: Array = goals.call(own)
	print("bots theft: owners, nearest to home first: ", g)
	if g[0] == "hunt" or g[1] != "hunt" or g[2] != "hunt" or _bot_state[own[1].ship_id].dest.distance_to(thief.global_position) > 100.0:
		bad.append("one stays, two hunt the thief")
	arena.ships[own[2].ship_id].alive = false
	g = goals.call(own.slice(0, 2))
	print("bots theft: with two armed ships: ", g)
	if g != ["hunt", "hunt"]:
		bad.append("two ships both hunt")
	own[2].alive = true
	g = goals.call(pals)
	print("bots theft: the thief's friends: ", g)
	if g.count("escort") != ESCORTS:
		bad.append("two escorts")
	# One far ahead of a thief that crawls turns back; beside a cruising one it waits.
	var ahead: Node = pals.filter(func(s): return _bot_state[s.ship_id].goal == "escort")[0]
	var was: Vector3 = ahead.global_position
	goals.call([thief])
	var way: Dictionary = _bot_state[thief.ship_id]
	var path: Array = galaxy.route(sid, int(way.sys))
	var gate: Vector3 = way.dest if path.is_empty() else galaxy.jump_point(sid, path[0])
	ahead.global_position = thief.global_position + (gate - thief.global_position).normalized() * 30000.0
	var turns: Array = []
	for state in [0, 2]:
		thief.cruise_state = state
		turns.append(_escort_goal(ahead, thief).dest.distance_to(thief.global_position) < 1000.0)
	thief.cruise_state = 0
	ahead.global_position = was
	print("bots theft: an escort 30 km ahead turns back to a crawling thief, a cruising one: ", turns)
	if turns != [true, false]:
		bad.append("an escort far ahead turns back")
	# An enemy beside the thief: its escorts turn on it. One without a gun goes
	# home, hunts no more and gets its gun back at the dock.
	own[1].global_position = thief.global_position + Vector3(0, 0, -500.0)
	galaxy.contacts.get_or_add(1, []).append(own[1].ship_id)
	goals.call([thief])
	g = goals.call(pals)
	for s in pals:
		if _bot_state[s.ship_id].goal == "escort" and s.target_id != own[1].ship_id:
			bad.append("an escort shoots at who blocks the carrier")
	for i in own[1].types.size():
		if _is_gun(own[1].types[i]):
			own[1].hp[i] = 0.0
	g = goals.call([own[1]])
	print("bots theft: a hunter without a gun: ", g)
	if g != ["mend"]:
		bad.append("a ship without a gun goes home")
	# The thief too: it shot the engines off the unarmed ship in one run of
	# seven, which then never got home.
	for s in pals + [own[0], own[2], thief]:
		s.global_position += Vector3(0, 0, 20000.0)
	var t0 := clock
	while clock - t0 < 180.0 and not _armed(own[1]):
		await get_tree().physics_frame
	print("bots theft: armed again after %.0f s, %d m from its Outpost, engines %d %%, the Core %s" % [clock - t0, int(own[1].global_position.distance_to(b.global_position) - b.radius), roundi(engines_left(own[1]) * 100.0), cores[0].state])
	if not _armed(own[1]):
		bad.append("no gun back after 180 s, goal %s" % st_prev(own[1]))
	arena.crew[901] = {"team": 0, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	if not _theft_goal(own[1]).is_empty():
		bad.append("a team with a person in it is left to them")
	arena.crew.erase(901)
	# In the thief's vault now: with time enough they all go, without it nobody.
	var far := home_base(1)
	cores[0].merge({"state": "captured", "base": far.ship_id, "carrier": 0, "countdown": 3000.0}, true)
	var raid: String = _theft_goal(own[2]).get("goal", "")   # own[1] is at home, it stays
	cores[0].countdown = 60.0
	var late: Dictionary = _theft_goal(own[2])
	print("bots theft: trip of about %.0f s; with 3000 s left: %s, with 60 s left: %s" % [_trip_secs(own[2], far), raid, late])
	if raid != "raid" or not late.is_empty():
		bad.append("the raid on the thief's vault")
	print("BOTS THEFT TEST PASSED" if bad.is_empty() else "BOTS THEFT TEST FAILED: %s" % [bad])
	get_tree().quit(0 if bad.is_empty() else 1)


# --- Test: --core-handover-test: a crippled thief gives the Core to a friend --------
# Vision 24 Dec: handed over; no friend near; an enemy near, or only its miner. And
# never with a person aboard. --no-handover shows that it catches.

func run_core_handover_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	var b := home_base(0)
	var sid: int = galaxy.ship_system(b)
	var gate: Vector3 = galaxy.jump_point(sid, galaxy.route(sid, galaxy.ship_system(home_base(1)))[0])
	var at: Vector3 = b.global_position + (gate - b.global_position).normalized() * 12000.0
	var bad := []
	for case in ["handed over", "no friend near", "an enemy near", "a miner near", "a person aboard"]:
		if "--handover-only" in OS.get_cmdline_user_args() and not case.ends_with(" near"):
			continue
		for id in arena.ships.keys():
			var o = arena.ships[id]
			if not is_base(o):
				arena.ships.erase(id)
				o.queue_free()
		_bot_state.clear()
		_handovers.clear()
		var put := func(team: int, design: String, off: Vector3) -> Node:
			var n: Node = arena.ships[arena.spawn_ship_at(team, design, with_jump_drive(DesignLib.get_design(design)), at + off, 0.0, sid)]
			n.look_at(gate, Vector3.UP)
			return n
		var thief: Node = put.call(1, "Ranger", Vector3.ZERO)
		var kept := {thief.ship_id: true}
		var jets := range(thief.types.size()).filter(func(i): return Defs.family(thief.types[i]) == "thruster")
		for i in jets:
			if engines_left(thief) >= HANDOVER_ENGINES:
				thief._destroy_part(i)
		var pal: Node = null
		var ahead: bool = case == "handed over"   # its escort flew on and waits, as in the matches
		if case != "no friend near":
			pal = put.call(1, "Dart", Vector3(1200, 0, 0))
			kept[pal.ship_id] = true
		var foe: Node = null
		if case in ["an enemy near", "a miner near"]:   # who fights holds it up, the miner at its dock does not (vision, 29 Dec)
			foe = put.call(0, "Dart" if case == "an enemy near" else "Prospector", Vector3(-900, 0, 0))
			kept[foe.ship_id] = true
		if case == "a person aboard":
			arena.crew[901] = {"team": 0, "ship": 0, "seat": "", "walk": thief.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		cores[0].merge({"state": "carried", "carrier": thief.ship_id, "pos": thief.global_position, "sys": sid, "countdown": countdown_time()}, true)
		var n0 := handed_over
		var t0 := clock
		var near_at := -1.0
		var took := -1.0
		var unseen := false
		while clock - t0 < (240.0 if case == "handed over" else 80.0) and took < 0.0:
			await get_tree().physics_frame
			for id in arena.ships.keys():   # what the yards print meanwhile stays out
				var o = arena.ships[id]
				if not kept.has(id) and not is_base(o):
					arena.ships.erase(id)
					o.queue_free()
			if foe and is_instance_valid(foe) and is_instance_valid(thief):
				foe.global_position = thief.global_position + Vector3(-900, 0, 0)
				foe.velocity = Vector3.ZERO
				for n in [foe, pal]:   # who wins is not asked here
					if is_instance_valid(n):
						for i in n.hp.size():
							n.hp[i] = n.max_hp[i]
				if not foe.ship_id in galaxy.contacts.get(1, []) and clock - t0 > 3.0:
					unseen = true   # in a cloud: whom nobody senses holds nobody up (as with the cruise)
			if ahead and st_prev(pal) == "escort":
				ahead = false
				pal.global_position += (gate - at).normalized() * 30000.0
			if pal and near_at < 0.0 and _gap(pal, thief) < HANDOFF_RANGE:
				near_at = clock
			if handed_over > n0:
				took = clock - t0
				if cores[0].carrier != pal.ship_id or cores_for(0)[0].pos.distance_to(pal.global_position) > 1.0:
					bad.append("the Core and its mark are on the new ship")
				if clock - near_at < HANDOVER_SECS - 0.5:
					bad.append("only %.1f s alongside" % (clock - near_at))
		print("core handover, %s: engines %d %%, %s, the thief does %.0f m/s" % [case, roundi(engines_left(thief) * 100.0), "over after %.0f s" % took if took >= 0.0 else "not handed over", thief.velocity.length()])
		if unseen:
			print("core handover: nobody sensed the enemy here, the case says nothing on this map")
		elif (took >= 0.0) != (case in ["handed over", "a miner near"]):
			bad.append(case)
		if case == "handed over" and took >= 0.0:
			var far: Vector3 = pal.global_position
			var t1 := clock
			while clock - t1 < 40.0:
				await get_tree().physics_frame
			print("core handover: 40 s later the new carrier is %.1f km further, goal %s; the old one: %s" % [far.distance_to(pal.global_position) / 1000.0, st_prev(pal), st_prev(thief)])
			if st_prev(pal) != "carry" or far.distance_to(pal.global_position) < 3000.0 or st_prev(thief) != "mend":
				bad.append("the new carrier flies home, the old one to the dock")
		arena.crew.erase(901)
	print("CORE HANDOVER TEST PASSED" if bad.is_empty() else "CORE HANDOVER TEST FAILED: %s" % [bad])
	get_tree().quit(0 if bad.is_empty() else 1)


# --- Test: --bots-save-test: too poor for a raid, a team keeps its ships and saves -----
# Vision 25 Dec. Also: before minute 8 a scout starts no fight, but answers one.
# --no-raid-saving shows that it catches.

func run_bots_save_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	var bad := []
	var b := home_base(0)
	var mid: int = galaxy.route(galaxy.ship_system(b), galaxy.ship_system(home_base(1)))[0]
	var place: Vector3 = _place_in(mid, 0)
	var put := func(team: int, design: String, at: Vector3, sys: int) -> Node:
		return arena.ships[arena.spawn_ship_at(team, design, with_jump_drive(DesignLib.get_design(design)), at, 0.0, sys)]
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not is_base(o) and _armed(o) and not FarmBot.wants(o, arena.economy):
			arena.ships.erase(id)
			o.queue_free()
	# Two scouts meet.
	var scout: Node = put.call(0, "Dart", place, mid)
	var other: Node = put.call(1, "Dart", place + Vector3(600, 0, 0), mid)
	for s in [scout, other]:
		_bot_state[s.ship_id] = {"goal": "scout", "dest": place, "sys": mid, "at": clock}
	var spares_it := scout_spares(scout, other)
	ShipSystems.mark_foe_hit(scout, 1)
	var answers := not scout_spares(scout, other)
	print("bots save: a scout spares another: %s, answers its fire: %s" % [spares_it, answers])
	if not spares_it or not answers:
		bad.append("scouts")
	# Later on: two ships lost alone on patrol.
	arena._time = 20.0 * 60.0
	arena.economy.time = arena._time
	clock = arena._time
	var home_pal: Node = put.call(0, "Dart", b.global_position + Vector3(0, 0, 500), galaxy.ship_system(b))
	var third: Node = put.call(0, "Dart", b.global_position + Vector3(0, 0, 700), galaxy.ship_system(b))
	_step_saving()
	var before := saves_up(0)
	var out_before: bool = [scout, home_pal, third].any(func(s): return not _patrol(s, b).is_empty())
	for k in 2:
		var s: Node = put.call(0, "Dart", place + Vector3(0, 0, 3000.0 * (k + 1)), mid)
		_bot_state[s.ship_id] = {"goal": "patrol", "dest": place, "sys": mid, "at": clock}
		on_ship_destroyed(s)
		arena.ships.erase(s.ship_id)
		s.queue_free()
	_step_saving()
	var after := saves_up(0)
	var goes: bool = [scout, home_pal, third].any(func(s): return not _patrol(s, b).is_empty())
	print("bots save: saving before the losses %s, patrols then %s; after two lost alone %s, patrols %s" % [before, out_before, after, goes])
	if before or not out_before or not after or goes:
		bad.append("two lost alone: it stays at home and saves")
	# What it buys: a corvette, with the store full of what that costs.
	arena.economy.prints.clear()
	for k in 3:
		put.call(0, "Gleaner", b.global_position + Vector3(400, 0, 300.0 * k), galaxy.ship_system(b))
	var next := TeamBot.cheapest_armed(arena.economy, 0, true)
	var price: Dictionary = arena.economy.quote(0, next).cost
	arena.economy.set_materials(b, price)
	TeamBot._think(arena.economy, 0)
	var bought: Array = arena.economy.prints.filter(func(j): return j.team == 0).map(func(j): return str(j.design))
	print("bots save: it buys %s (cheapest corvette: %s)" % [bought, next])
	if bought != [next] or DesignLib.class_of(DesignLib.get_design(next).cells) != "Corvette":
		bad.append("buys a corvette")
	# With the worth of a raid it is over.
	for k in 3:
		put.call(0, "Ranger", b.global_position + Vector3(-400, 0, 300.0 * k), galaxy.ship_system(b))
	_step_saving()
	print("bots save: with three Rangers more: saving %s" % saves_up(0))
	if saves_up(0) or not _raid_ready(0, ""):
		bad.append("three Rangers are a raid")
	print("BOTS SAVE TEST PASSED" if bad.is_empty() else "BOTS SAVE TEST FAILED: %s" % [bad])
	get_tree().quit(0 if bad.is_empty() else 1)


# --- Test: --core-fetch-test: a bot takes the Core out of a broken vault ------------
# The Outpost still stands and shoots. QA R19: the raider broke the vault, then
# hovered 108 m off and fired on while the Core lay loose.

const FETCH_LIMIT := 60.0      # s from 300 m off to the Core aboard
const FETCH_AWAY := 400.0      # m: then it leaves with it (a frigate makes 10 m/s) ...
const FETCH_AWAY_IN := 75.0    # ... within this many s

func run_core_fetch_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	var b := home_base(0)
	var sid: int = galaxy.ship_system(b)
	var core_at := vault_world(b)
	b.hp[vault_index(b)] = 0.0
	for id in arena.ships.keys():   # only the Outpost and the raider
		var o = arena.ships[id]
		if not is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var out_dir: Vector3 = core_at - b.global_position
	out_dir.y = 0.0
	out_dir = out_dir.normalized() if out_dir.length() > 1.0 else Vector3.RIGHT
	var bad := []
	var moved: Array = await _shove_base(b, sid)
	print("core fetch: the Outpost moved %.2f m under a tractor, %.2f m under a ship leaning on it" % moved)
	if moved.max() > 0.01:
		bad.append("(the Outpost was moved)")
	var whole := "--fetch-home" in OS.get_cmdline_user_args()   # dev: one trip to its end, the enemy vault
	print("core fetch: vault %.0f m from the Outpost's middle, radius %.0f" % [core_at.distance_to(b.global_position), b.radius])
	for turn in ([] if "--thief-only" in OS.get_cmdline_user_args() else [0.0, 90.0, 180.0, 270.0] if "--all-sides" in OS.get_cmdline_user_args() else [0.0, 180.0]):
		await get_tree().physics_frame
		cores[0].state = "home"
		_drop_core(0, core_at, "test")
		cores[0].sys = sid
		var at: Vector3 = b.global_position + out_dir.rotated(Vector3.UP, deg_to_rad(turn)) * 300.0
		var id: int = arena.spawn_ship_at(1, "Vanguard", with_jump_drive(DesignLib.get_design("Vanguard")), at, 0.0, sid)
		var s = arena.ships[id]
		s.look_at(b.global_position, Vector3.UP)
		var t0 := clock
		var got := -1.0
		var away := -1.0
		var next := 10.0
		while (away < 0.0 and clock - t0 < (FETCH_LIMIT if got < 0.0 else got + FETCH_AWAY_IN)) or (whole and clock - t0 < 1500.0):
			await get_tree().physics_frame
			for i in s.hp.size():
				s.hp[i] = s.max_hp[i]   # it is about where the bot flies, not who wins
			if got < 0.0 and cores[0].state == "carried":
				got = clock - t0
			elif got >= 0.0 and away < 0.0 and (galaxy.ship_system(s) != sid or s.global_position.distance_to(b.global_position) > FETCH_AWAY):
				away = clock - t0
			if clock - t0 > next:
				next += 10.0
				print("  %3.0f s: %s, %.0f m from the Core, %.0f m from the Outpost, %.0f m/s, core %s" % [clock - t0, st_prev(s), s.global_position.distance_to(core_at), s.global_position.distance_to(b.global_position), s.velocity.length(), cores[0].state])
			if whole and cores[0].state == "captured":
				print("core fetch: delivered at home after %.0f s" % (clock - t0))
				get_tree().quit(0)
				return
		print("core fetch from %d degrees: %s, %s" % [int(turn), "Core aboard after %.0f s" % got if got >= 0.0 else "NOT taken", "gone with it after %.0f s" % away if away >= 0.0 else "did not leave"])
		if away < 0.0:
			bad.append(int(turn))
		arena.ships.erase(id)
		s.queue_free()
	var side: String = _thief_side_check(b, sid, core_at)
	print("core fetch: thief and way out: %s" % (side if side != "" else "a Ranger before a Dart, by the weak side, never through antimatter"))
	if side != "":
		bad.append("(%s)" % side)
	var fell: String = await _base_falls()
	print("core fetch: the Outpost falls with its Core inside: %s" % (fell if fell != "" else "the Core floats free, its team plays on"))
	if fell != "":
		bad.append("(%s)" % fell)
	if bad.is_empty():
		print("CORE FETCH TEST PASSED")
	else:
		print("CORE FETCH TEST FAILED: from %s degrees" % [bad])
	get_tree().quit(0 if bad.is_empty() else 1)


## Who takes the Core and which way it goes (vision, 29 Dec). "" = right.
func _thief_side_check(b: Node, sid: int, core_at: Vector3) -> String:
	cores[0].state = "home"
	_drop_core(0, core_at, "test")
	cores[0].sys = sid
	var two := []
	for design in ["Dart", "Ranger"]:
		var id: int = arena.spawn_ship_at(1, design, with_jump_drive(DesignLib.get_design(design)), core_at + Vector3(200.0 + two.size() * 60.0, 0, 0), 0.0, sid)
		two.append(arena.ships[id])
		_bot_state[id] = {"goal": "fetch", "dest": core_at, "sys": sid, "at": clock}
	var said := ""
	for id in arena.ships.keys():   # what the yard printed meanwhile would be a rival
		var o = arena.ships[id]
		if o.team == 0 and not is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	print("core fetch: with the Core %.0f s by Dart, %.0f s by Ranger; engines %.0f and %.0f HP" % [_thief_run(two[0], core_at), _thief_run(two[1], core_at), _engine_hp(two[0]), _engine_hp(two[1])])
	if _toughest_thief(two[0], _bot_state[two[0].ship_id]) != two[1]:
		said = "the Dart takes it before the Ranger"
	var far: Vector3 = b.global_position + Vector3(50000, 0, 0)
	galaxy.contacts.get_or_add(1, [])
	if not b.ship_id in galaxy.contacts[1]:
		galaxy.contacts[1].append(b.ship_id)
	var way: Vector3 = b.global_position.direction_to(_weak_side(two[1], far))
	var guns := func(d: Vector3) -> int:
		two[1].global_position = b.global_position + d * 450.0
		return Gunnery.guns_facing(b, two[1]).size()
	var straight: int = guns.call(Vector3.RIGHT)
	var by_side: int = guns.call(way)
	print("core fetch: %d guns reach it straight on, %d on the side it takes" % [straight, by_side])
	if by_side >= straight:
		said += " no weaker side found"
	# The same side with antimatter on it: another one.
	var sd: Dictionary = galaxy.system(sid)
	var hot: Dictionary = {"kind": "antimatter", "pos": b.global_position + way * 800.0 - sd.offset, "radius": 200.0}
	sd.features.append(hot)
	two[1].global_position = core_at + Vector3(260.0, 0, 0)
	two[1].remove_meta("way_out")
	var other: Vector3 = b.global_position.direction_to(_weak_side(two[1], far))
	sd.features.erase(hot)
	if rad_to_deg(other.angle_to(way)) < 20.0:
		said += " it leaves through antimatter"
	for s in two:
		arena.ships.erase(s.ship_id)
		_bot_state.erase(s.ship_id)
		s.queue_free()
	return said.strip_edges()


## An Outpost shot to a wreck with the vault whole (vision 23 Dec, G's rules):
## the Core floats free and can be taken, and its team is not out while it has
## a ship: a dead player comes back on that ship. Returns "" or what is wrong.
func _base_falls() -> String:
	var b := home_base(1)
	var sid: int = galaxy.ship_system(b)
	_core_home(1, b)
	var at: Vector3 = b.global_position + Vector3(0, 0, b.radius + 1500.0)
	arena.spawn_ship_at(1, "Ranger", with_jump_drive(DesignLib.get_design("Ranger")), at, 0.0, sid)
	var vault_at := vault_world(b)
	for i in b.hp.size():
		if b.types[i] != "vault":
			b.hp[i] = b.max_hp[i] * 0.02   # every room still answers, the hull is gone
	b._check_destroyed(arena)
	if b.alive:
		return "it stands at 2 % of its hull"
	await get_tree().create_timer(1.0).timeout
	if cores[1].state != "dropped":
		return "its Core is %s, not loose" % cores[1].state
	if (cores[1].pos as Vector3).distance_to(vault_at) > 50.0:
		return "its Core lies %.0f m from the vault" % (cores[1].pos as Vector3).distance_to(vault_at)
	arena.crew[1] = {"team": 1, "ship": 0, "seat": "", "walk": 0, "home": -1, "hp": Defs.CREW_HP, "dead": 0.3}
	for _i in 15:   # outside a fight coming back takes 10 s
		await get_tree().create_timer(1.0).timeout
		if not arena.crew.has(1) or float(arena.crew[1].get("dead", 0.0)) <= 0.0:
			break
	var c: Dictionary = arena.crew.get(1, {})
	arena.crew.erase(1)
	if out.has(1) or winner != -2:
		return "its team is out though it has a ship"
	var on = arena.ships.get(maxi(int(c.get("ship", 0)), int(c.get("walk", 0))))
	if float(c.get("dead", 1.0)) > 0.0 or on == null or not on.alive or on.team != 1 or is_base(on):
		return "its dead player did not come back on the ship (%s)" % str(c)
	var id: int = arena.spawn_ship_at(0, "Vanguard", with_jump_drive(DesignLib.get_design("Vanguard")), cores[1].pos + Vector3(0, 0, 10.0), 0.0, sid)   # on the spot: a defender near keeps a bot busy
	var t0 := clock
	while clock - t0 < FETCH_LIMIT and cores[1].state != "carried":
		await get_tree().physics_frame
	return "" if cores[1].state == "carried" and int(cores[1].carrier) == id else "nobody could take the loose Core (%s)" % cores[1].state


# --- Test: --bots-apart-test: one reactor takes at most one neighbour with it -------

func run_bots_apart_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	var b := home_base(0)
	var sid: int = galaxy.ship_system(b)
	for id in arena.ships.keys():
		if not is_base(arena.ships[id]):
			arena.ships[id].queue_free()
			arena.ships.erase(id)
	var ids := []
	for k in 6:   # packed, as they were when it happened
		ids.append(arena.spawn_ship_at(0, "Dart", with_jump_drive(DesignLib.get_design("Dart")), b.global_position + Vector3(150 + (k % 3) * 24, 0, (k / 3) * 24), 0.0, sid))
	var e = arena.ships[arena.spawn_ship_at(1, "Vanguard", DesignLib.get_design("Vanguard"), b.global_position + Vector3(420, 0, 0), 0.0, sid)]
	var gaps := []
	for blast in 3:
		var t0 := clock
		while clock - t0 < (30.0 if blast == 0 else 15.0):
			await get_tree().physics_frame
			for s in [e] + ids.map(func(i): return arena.ships.get(i)):
				if s != null and s.alive:
					for i in s.hp.size():
						s.hp[i] = s.max_hp[i]
			e.set_meta("coast", true)
			e.velocity = Vector3.ZERO
			if clock - t0 > 10.0:
				gaps.append(_least_gap(ids))
		var up: Array = ids.filter(func(i): return arena.ships.has(i) and arena.ships[i].alive)
		var first = arena.ships[up[blast % up.size()]]
		for i in first.types.size():
			if Defs.family(first.types[i]) == "reactor":
				first._hurt(i, 1.0e6, arena)
		for f in 40:
			await get_tree().physics_frame
		var left: int = ids.filter(func(i): return arena.ships.has(i) and arena.ships[i].alive).size()
		print("bots apart: blast %d: %d of %d ships lost" % [blast + 1, up.size() - left, up.size()])
		if up.size() - left > 2 or up.size() == left:
			print("BOTS APART TEST FAILED")
			get_tree().quit(1)
			return
	gaps.sort()
	var close: float = gaps.filter(func(g): return g < Defs.DEATH_BLAST_REACH).size() / float(gaps.size())
	print("bots apart: least hull gap in the group: typically %.0f m, at worst %.0f m" % [gaps[gaps.size() / 2], gaps[0]])
	if gaps[gaps.size() / 2] < 30.0 or close > 0.1:
		print("BOTS APART TEST FAILED: within a blast's reach of each other %d%% of the time" % int(close * 100.0))
		get_tree().quit(1)
		return
	print("BOTS APART TEST PASSED")
	get_tree().quit(0)


# --- Test: --bots-rebuild-test: a beaten team arms itself again with what it has ----

func run_bots_rebuild_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	var econ = arena.economy
	var b := home_base(0)
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not is_base(o) and o.team == 0:
			o.queue_free()
			arena.ships.erase(id)
	econ.prints = econ.prints.filter(func(j): return j.team != 0)
	for k in 3:
		arena.spawn_ship_at(0, "Prospector", DesignLib.get_design("Prospector"), b.global_position + Vector3(120, 0, k * 40), 0.0, galaxy.ship_system(b))
	econ.set_meta("team_bot_had", {0: true})
	econ.time = 37.0 * 60.0
	econ.set_materials(b, {"ferrite": 1500.0})   # and not one Volatile, as it was
	if not await _bots_rebuild_orders("a store of Ferrite"):
		return
	# Shot up: the refinery is gone, ore lies in most rooms, and what is left
	# holds less Ferrite than the cheapest armed ship costs.
	econ.prints = econ.prints.filter(func(j): return j.team != 0)
	for i in b.types.size():
		if b.types[i] == "refinery":
			b.set_module_hp(i, 0.0)
	var st = econ.store()
	econ.set_materials(b, {})
	var rooms: Array = st.zones(b)
	for k in range(4, rooms.size()):   # Ferrite needs two of them, ore and Volatiles one each
		for i in rooms[k].modules:
			b.set_module_hp(i, 0.0)
	st.put(b, Items.ore("ferrite"), 1.0)
	st.put(b, "ferrite", 240.0)
	st.put(b, "volatiles", 5000.0)
	print("bots rebuild: shot up, %s, room for %d Ferrite" % [econ.team_refined(0), int(st.room_for(b, "ferrite"))])
	if not await _bots_rebuild_orders("a shot-up Outpost", 150.0):
		return
	# Shot up while it saves for a raid: both materials at the top of their rooms, the
	# rest full of ore that nothing refines (map 8, 29 Dec: not a print for 33 minutes).
	econ.prints = econ.prints.filter(func(j): return j.team != 0)
	arena.spawn_ship_at(0, "Ranger", with_jump_drive(DesignLib.get_design("Ranger")), b.global_position + Vector3(-160, 0, 60), 0.0, galaxy.ship_system(b))
	econ.set_materials(b, {})
	for r in rooms:
		for i in r.modules:
			b.set_module_hp(i, b.max_hp[i])
	for k in rooms.size():
		st.put(b, "ferrite" if k == 0 else "volatiles" if k == 1 else Items.ore("ferrite"), 1.0e6 if k > 1 else 1.0)
	st.put(b, "ferrite", 240.0, true)   # past the room the store keeps for its ore
	st.put(b, "volatiles", 160.0, true)
	_saving[0] = {"lost": 2, "short": -1.0, "on": true}
	print("bots rebuild: saving for a raid, %s, room for %d Ferrite, %d Volatiles" % [econ.team_refined(0), int(st.room_for(b, "ferrite")), int(st.room_for(b, "volatiles"))])
	if not await _bots_rebuild_orders("saving up with a full store", 200.0):
		return
	# A team that has just paid for a ship is not stuck at once: its clock starts after the print.
	var now: float = econ.time
	var stuck := []
	for step in [[0.0, true], [200.0, true], [205.0, false], [290.0, false], [300.0, false]]:   # s, a ship is being printed
		econ.time = now + step[0]
		econ.prints = econ.prints.filter(func(j): return j.team != 0)
		if step[1]:
			econ.prints.append({"team": 0, "free": false})
		TeamBot._watch_stock(econ, 0)
		stuck.append(TeamBot._stuck(econ, 0))
	econ.time = now
	econ.prints = econ.prints.filter(func(j): return j.team != 0)
	if stuck != [false, false, false, false, true]:
		print("bots rebuild: stuck too soon or never after a ship was paid for: %s" % [stuck])
		print("BOTS REBUILD TEST FAILED")
		get_tree().quit(1)
		return
	print("BOTS REBUILD TEST PASSED")
	get_tree().quit(0)


func _bots_rebuild_orders(what: String, most := 120.0) -> bool:
	var econ = arena.economy
	var t0 := clock
	while clock - t0 < most:
		await get_tree().physics_frame
		for j in econ.prints:
			if j.team == 0 and TeamBot._shoots(DesignLib.get_design(j.design).cells.map(func(c): return c[0])):
				print("bots rebuild: %s, ordered %s after %.0f s" % [what, j.design, clock - t0])
				return true
	print("bots rebuild: %s, nothing armed ordered in %d s, it says '%s', store %s" % [what, int(most), econ.get_meta("team_bot_note", {}).get(0, ""), econ.team_refined(0)])
	print("BOTS REBUILD TEST FAILED")
	get_tree().quit(1)
	return false


# --- Test: --bots-frigate-test: a bot team can buy a ship its store cannot hold -----

func run_bots_frigate_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	var econ = arena.economy
	var b := home_base(0)
	econ.prints = econ.prints.filter(func(j): return j.team != 0)
	for d in ["Prospector", "Prospector", "Prospector", "Ranger", "Ranger"]:
		arena.spawn_ship_at(0, d, DesignLib.get_design(d), b.global_position + Vector3(140, 0, randf_range(-80, 80)), 0.0, galaxy.ship_system(b))
	econ.time = 30.0 * 60.0
	# A full store: Ferrite in every storage but one, and that one full of
	# Volatiles (matches of 24 Dec: no printing and no trade for 20 minutes).
	# Half of that one is shot away.
	var last: Dictionary = econ.store().zones(b).back()
	for m in last.modules.slice(0, last.modules.size() / 2):
		b.set_module_hp(m, 0.0)
	econ.set_materials(b, {})
	econ.store().put(b, "ferrite", 5000.0)
	econ.store().put(b, "volatiles", 5000.0)
	print("bots frigate: starts with %s, room for %d Volatiles" % [econ.team_refined(0), int(econ.store().room_for(b, "volatiles"))])
	var t0 := clock
	var got = null
	while clock - t0 < 900.0:
		await get_tree().create_timer(1.0).timeout
		econ.store().put(b, "ferrite", 4.0)   # an income of 240 a minute
		for j in econ.prints:
			if j.team == 0 and float(j.value) > 2000.0 and got == null:
				got = j
				print("bots frigate: %s (%d) started after %.0f s, the store holds %s" % [j.design, int(j.value), clock - t0, econ.team_refined(0)])
		if got and not got in econ.prints:
			break
	if got == null or got in econ.prints:
		print("BOTS FRIGATE TEST FAILED: %s, it says '%s', store %s" % ["none ordered" if got == null else "stuck at part %d of %d" % [got.next, got.order.size()],
			econ.get_meta("team_bot_note", {}).get(0, ""), econ.team_refined(0)])
		get_tree().quit(1)
		return
	var ghosts: int = got.get("ghosts", []).size()
	print("bots frigate: launched after %.0f s with %d of %d parts missing" % [clock - t0, ghosts, got.order.size()])
	print("BOTS FRIGATE TEST PASSED" if ghosts * 4 < got.order.size() else "BOTS FRIGATE TEST FAILED: it flies half built")
	get_tree().quit(0 if ghosts * 4 < got.order.size() else 1)


# --- Test: --bots-finish-test: a team with no armed ship left gets raided ------------
# Two Needles are far below the raid line: one stays home, one goes to look. Once it has seen the enemy's Outpost
# with no armed ship about it must raid; an armed ship in sight ends that.

func run_bots_finish_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	Net.settings["bot_raid_minute"] = 0.0
	Net.settings["bot_patrol_minute"] = 0.0
	await get_tree().create_timer(2.0).timeout
	arena._time = PATROL_LEG * 3.0 + 1.0   # the trip that looks at the enemy's home
	await get_tree().create_timer(0.2).timeout
	var b := home_base(1)
	var sys: int = galaxy.ship_system(b)
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not is_base(o):
			o.queue_free()
			arena.ships.erase(id)
	if arena.economy:
		arena.economy.prints.clear()
	var fail := func(why: String):
		print("BOTS FINISH TEST FAILED: ", why)
		get_tree().quit(1)
	arena.spawn_ship_at(0, "Needle", DesignLib.get_design("Needle"), home_base(0).global_position + Vector3(0, 0, 400), 0.0, galaxy.ship_system(home_base(0)))
	var n = arena.ships[arena.spawn_ship_at(0, "Needle", DesignLib.get_design("Needle"), b.global_position + Vector3(0, 0, 2500), 0.0, sys)]
	if _raid_ready(0, ""):
		fail.call("two Needles are over the raid line by themselves: the test proves nothing")
		return
	var t0 := clock
	while clock - t0 < 60.0 and st_prev(n) != "raid":
		await get_tree().physics_frame
		if not n.alive:
			break
	if st_prev(n) != "raid":
		fail.call("60 s in sight of an unarmed enemy and the Needle's goal is '%s' (looks %s, contacts %s, %d m from the Outpost)" % [st_prev(n), _looks, galaxy.contacts.get(0, []), n.global_position.distance_to(b.global_position)])
		return
	print("bots finish: raids after %.0f s of looking" % (clock - t0))
	if clock - t0 < BEATEN_LOOK - 2.0:
		fail.call("it raided before it had looked")
		return
	arena.spawn_ship_at(1, "Needle", DesignLib.get_design("Needle"), n.global_position + Vector3(400, 0, 0), 0.0, sys)
	t0 = clock
	while clock - t0 < 10.0 and not _beaten(0).is_empty():
		await get_tree().physics_frame
	if not _beaten(0).is_empty():
		fail.call("an armed enemy in sight and it still counts as beaten")
		return
	if arena.economy and arena.economy.posts:   # a post with nobody near it is not their home
		var home := home_base(0)
		for id in arena.ships.keys():
			var o = arena.ships[id]
			if not is_base(o) and (o.team == 1 or o == n):
				o.queue_free()
				arena.ships.erase(id)
		_looks.clear()
		var p: Node = arena.economy.posts.raise(1, home.global_position + Vector3(2000, 600, 0), 0.0, galaxy.ship_system(home))
		var held := 0.0
		t0 = clock
		while clock - t0 < 60.0 and held < BEATEN_LOOK + 5.0:
			await get_tree().physics_frame
			if p.ship_id in galaxy.contacts.get(0, []):
				held += get_physics_process_delta_time()
		if held < BEATEN_LOOK + 5.0:
			fail.call("the field post was in contact for %.0f s only: the test proves nothing" % held)
			return
		if not _beaten(0).is_empty():
			fail.call("%.0f s of looking at a field post and its team counts as beaten" % held)
			return
		print("bots finish: %.0f s of looking at a field post, not beaten" % held)
	print("BOTS FINISH TEST PASSED")
	get_tree().quit(0)


# --- Test: --team-dark-test: no ship and no power for 5 minutes means out ------------

func run_team_dark_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	Net.settings["dark_out_secs"] = 60.0
	await get_tree().create_timer(6.0).timeout
	var fail := func(why: String):
		print("TEAM DARK TEST FAILED: ", why)
		get_tree().quit(1)
	var b := home_base(1)
	var sys: int = galaxy.ship_system(b)
	var clear_ships := func():
		for id in arena.ships.keys():
			var o = arena.ships[id]
			if o.team == 1 and not is_base(o):
				o.queue_free()
				arena.ships.erase(id)
		if arena.economy:
			arena.economy.prints.clear()
	var power := func(on: bool):
		for i in b.types.size():
			if Defs.family(b.types[i]) == "reactor":
				b.hp[i] = b.max_hp[i] if on else 0.0
	# A stolen Core alone starts no clock: the team has power (and ships).
	cores[1].state = "dropped"
	await get_tree().create_timer(1.0).timeout
	if not dark_ends.is_empty():
		fail.call("a team with power and ships and its Core gone got the clock")
		return
	clear_ships.call()
	await get_tree().create_timer(1.0).timeout
	if not dark_ends.is_empty():
		fail.call("an Outpost with power got the clock")
		return
	power.call(false)
	await get_tree().create_timer(1.0).timeout
	if dark_lines(1).is_empty() or not dark_lines(0).is_empty():
		fail.call("no line for the dark team, or one for the other (%s / %s)" % [dark_lines(1), dark_lines(0)])
		return
	if float(_state(1).dark_ends) < 0.0 or float(_state(0).dark_ends) >= 0.0:
		fail.call("the enemy's network data tells of the clock")
		return
	print("team dark: ", dark_lines(1))
	# The dead can act on it: a dark Outpost still wakes its crew.
	arena.crew[778] = {"team": 1, "ship": 0, "seat": "", "walk": 0, "hp": 0.0, "dead": 0.3, "carry": 0, "item": {}}
	for _i in 15:   # outside a fight coming back takes 10 s
		await get_tree().create_timer(1.0).timeout
		if int(arena.crew[778].get("walk", 0)) == b.ship_id:
			break
	if int(arena.crew[778].get("walk", 0)) != b.ship_id:
		fail.call("a dark Outpost wakes nobody: %s" % arena.crew[778])
		return
	# No medbay either and everyone dead: the line names the one way left.
	var bay: int = Respawn.station(b).part
	if bay < 0:
		fail.call("the Outpost has no place to wake")
		return
	var bay_hp: float = b.hp[bay]
	if dark_lines(1)[1] != DARK_WAY:
		fail.call("someone is awake and the line says '%s'" % dark_lines(1)[1])
		return
	arena.crew[778].dead = 30.0
	for i in b.types.size():
		if Defs.family(b.types[i]) in Respawn.STATIONS:
			b.hp[i] = 0.0
	if dark_lines(1)[1] != "Print a ship in the yard (Y).":
		fail.call("nobody can wake and the line says '%s'" % dark_lines(1)[1])
		return
	b.hp[bay] = bay_hp
	if dark_lines(1)[1] != DARK_WAY:
		fail.call("the medbay works and the line says '%s'" % dark_lines(1)[1])
		return
	arena.crew.erase(778)
	power.call(true)
	await get_tree().create_timer(1.0).timeout
	if not dark_ends.is_empty():
		fail.call("power is back and the clock runs on")
		return
	power.call(false)
	await get_tree().create_timer(1.0).timeout
	arena.spawn_ship_at(1, "Prospector", DesignLib.get_design("Prospector"), b.global_position + Vector3(300, 0, 0), 0.0, sys)
	await get_tree().create_timer(1.0).timeout
	if not dark_ends.is_empty():
		fail.call("the team owns a ship and the clock runs on")
		return
	clear_ships.call()
	# It holds a stolen Core: that one must come loose when the team is out.
	cores[0].state = "captured"
	cores[0].holder = 1
	cores[0].base = b.ship_id
	cores[0].pos = vault_world(b)
	var t0 := clock
	while clock - t0 < 90.0 and not out.has(1):
		await get_tree().physics_frame
		clear_ships.call()
	if not out.has(1) or clock - t0 < 59.0:
		fail.call("out %s after %.0f s, wanted 60" % [out, clock - t0])
		return
	if cores[0].state != "dropped" or int(cores[0].holder) != -1:
		fail.call("the Core it stole is still '%s', held by %d" % [cores[0].state, int(cores[0].holder)])
		return
	await get_tree().create_timer(1.0).timeout
	print("team dark: %s after %.0f s, winner %d" % [out, clock - t0, winner])
	if winner != 0:
		fail.call("the other team did not win")
		return
	print("TEAM DARK TEST PASSED")
	get_tree().quit(0)


## No order of a bot team points at a team that is out (28 Dec: a fleet hunted
## three empty ships for 36 minutes and raided nobody). Each order is asked for
## twice: were team 1 still in, it would point there; now it must not.
func _left_in_peace(mine: Array, b: Node) -> String:
	if mine.is_empty():
		return "none of its ships lives to be hunted"
	var it = mine[0]
	var sys: int = galaxy.ship_system(it)
	var fleet := []
	for k in 4:
		fleet.append(arena.ships[arena.spawn_ship_at(2, "Ranger", DesignLib.get_design("Ranger"), it.global_position + Vector3(150 * k - 300, 260, 0), 0.0, sys)])
	var me = fleet[3]
	var was := Net.settings.duplicate()
	Net.settings["bot_raid_minute"] = 0.0
	Net.settings["bot_patrol_minute"] = 0.0
	Net.settings["bot_raid_value"] = 1.0
	await get_tree().physics_frame
	var knows: Array = mine.map(func(s): return s.ship_id)
	var asks := {
		"hunt": func() -> bool:
			galaxy.contacts[2] = knows
			var g := _bot_decide(me)
			return g.goal == "hunt" and mine.any(func(s): return s.global_position.distance_to(g.dest) < 1.0),
		"raid": func() -> bool:
			galaxy.contacts[2] = []
			return int(_bot_decide(me).get("base", 0)) == b.ship_id,
		"fight beside a raid": func() -> bool: return _fights(it),
		"escort's fight": func() -> bool:
			galaxy.contacts[2] = knows
			return _blocks(me) != null,
		"escort under its guns": func() -> bool:
			galaxy.contacts[2] = [b.ship_id]
			return _under_guns(me),
		"stay home from patrol": func() -> bool:
			galaxy.contacts[2] = knows
			return _patrol(me, b).is_empty(),
		"answer to a call": func() -> bool:
			galaxy.contacts[2] = knows
			bot_posts.hits[fleet[0].ship_id] = clock
			var g: Dictionary = bot_posts._help(me)
			bot_posts.hits.erase(fleet[0].ship_id)
			return not g.is_empty(),
		"target": func() -> bool:
			galaxy.contacts[2] = knows
			me.target_id = it.ship_id
			Bot.think(me, "helm", arena)
			return me.target_id in knows,
		"search after a survey": func() -> bool:
			survey.leads[2] = {"on": 1, "until": clock + 60.0, "areas": [{"sys": sys, "c": Vector3.ZERO, "r": 10.0, "core": false, "n": 1}]}
			survey.step(100.0)
			var on: bool = survey.leads.has(2)
			survey.leads.erase(2)
			return on,
		"raid on its field post": func() -> bool:
			bot_posts.known.get_or_add(2, {})[b.ship_id] = {"pos": b.global_position, "sys": sys}
			bot_posts.raids[2] = {"base": b.ship_id, "since": -1.0, "go": true, "went": clock, "first": false}
			var g: Dictionary = bot_posts._join(2, me, false, [])
			bot_posts.raids.erase(2)
			bot_posts.known[2].erase(b.ship_id)
			return int(g.get("base", 0)) == b.ship_id,
	}
	var bad := ""
	var cause: String = out[1]
	var loose: Array = cores.keys().filter(func(t): return cores[t].state == "dropped")
	for t in loose:
		cores[t].state = "home"   # a loose Core comes before every other order
	for what in asks:
		out.erase(1)
		_bot_state.erase(me.ship_id)
		var before: bool = asks[what].call()
		out[1] = cause
		_bot_state.erase(me.ship_id)
		var now: bool = asks[what].call()
		if not before or now:
			bad += "; %s: while it was in %s, now it is out %s, goal %s" % [what, before, now, _bot_decide(me).goal]
	for t in loose:
		cores[t].state = "dropped"
	Net.settings.assign(was)
	galaxy.contacts[2] = []
	for s in fleet:
		s.queue_free()
		arena.ships.erase(s.ship_id)
	if bad != "":
		return "orders that point at a team that is out (wanted true, then false)" + bad
	print("team out: %d orders of a bot team leave it alone" % asks.size())
	return ""


# --- Test: --team-out-test --teams=4: a team that is out watches, nothing of its acts --

func run_team_out_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	Net.settings["dark_out_secs"] = 30.0
	Net.settings["galaxy_bots"] = true   # a bot team: beside a person no bot would act at all
	await get_tree().create_timer(6.0).timeout
	var fail := func(why: String):
		print("TEAM OUT TEST FAILED: ", why)
		get_tree().quit(1)
	var put := func(t: int, at: Vector3, in_sys: int) -> Node:
		return arena.ships[arena.spawn_ship_at(t, "Ranger", DesignLib.get_design("Ranger"), at, 0.0, in_sys)]
	if teams != 4:
		fail.call("wants --teams=4, has %d" % teams)
		return
	var b := home_base(1)
	var sys: int = galaxy.ship_system(b)
	_shots_of(1)
	# Team 1: a ship under way, one with the Core of team 3 aboard, the Core of
	# team 2 in its vault, an enemy in front of its guns, and a person.
	var mine := []
	for k in 3:
		mine.append(put.call(1, b.global_position + Vector3(900 + 250 * k, 400, 0), sys))
	var foe = put.call(0, b.global_position + Vector3(0, 700, 900), sys)
	foe.set_meta("lab_crew", "empty")
	foe.set_meta("tutorial_safe", true)   # shot at, not down before the test has looked at it
	arena.crew[779] = {"team": 0, "ship": 0, "seat": "", "walk": home_base(0).ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	cores[3].state = "carried"
	cores[3].carrier = mine[1].ship_id
	cores[2].state = "captured"
	cores[2].holder = 1
	cores[2].base = b.ship_id
	# Team 0 carries its own Core: a secret to everybody else.
	var own = put.call(0, home_base(0).global_position + Vector3(4000, 0, 0), galaxy.ship_system(home_base(0)))
	cores[0].state = "carried"
	cores[0].carrier = own.ship_id
	var shot := 0
	for _i in 60:
		await get_tree().create_timer(1.0).timeout
		shot = _shots_of(1)
		if shot > 20:
			break
	if shot == 0:
		fail.call("team 1 never fired at the enemy at its Outpost before it was out: the test shows nothing")
		return
	arena.crew[778] = {"team": 1, "ship": 0, "seat": "", "walk": b.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	if arena.eyes(778) != 1 or watch(778, 0):
		fail.call("a team still in may watch another (%d)" % arena.eyes(778))
		return
	var why := _bodies_in(mine[0], foe)
	if why != "":
		fail.call(why)
		return
	cores[1].state = "captured"
	cores[1].holder = 0
	cores[1].base = home_base(0).ship_id
	cores[1].countdown = 0.1
	await get_tree().create_timer(1.0).timeout
	why = _bodies_left(mine[0])
	if why != "":
		fail.call(why)
		return
	if not arena.team_out(1) or winner != -2:
		fail.call("its Core broke: out %s, winner %d" % [out, winner])
		return
	for t in [2, 3]:
		if not cores[t].state in ["dropped", "carried"] or int(cores[t].holder) == 1 or arena.ships.get(int(cores[t].carrier), b).team == 1 and cores[t].state == "carried":
			fail.call("the Core of team %d it stole is %s" % [t, cores[t]])
			return
	# What a watcher still asks the host for is refused: no yard, no seat.
	var me = arena.crew.get(1)
	arena.crew[1] = {"team": 1, "ship": 0, "seat": "", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	var queued: int = arena.economy.prints.size()
	arena.economy.request_print("Dart")
	arena.request_seat(mine[1].ship_id, "helm")
	var sits: int = arena.crew[1].ship
	arena.crew[1].team = 0
	arena.economy.set_materials(home_base(0), arena.economy.quote(0, "Dart").cost)
	arena.economy.request_print("Dart")
	var now: int = arena.economy.prints.size()   # a team still in gets its ship
	if me == null:
		arena.crew.erase(1)
	else:
		arena.crew[1] = me
	if sits != 0 or now != queued + 1:
		fail.call("asked by a team that is out: seat aboard %d, prints %d then %d (one more, for the team still in, is right)" % [sits, queued, now])
		return
	# The watcher: one living team, no more than that team knows.
	if arena.eyes(778) in [-1, 1] or arena.eyes(779) != 0:
		fail.call("eyes of the watcher %d, of a player %d" % [arena.eyes(778), arena.eyes(779)])
		return
	for t in [2, 3, 0]:
		if not watch(778, t) or arena.eyes(778) != t:
			fail.call("cannot watch team %d" % t)
			return
		var known: bool = str(_state(arena.eyes(778)).cores[0].state) != "hidden"
		if known != (t == 0) and str(cores[0].state) == "carried":
			fail.call("watching team %d the hidden Core is %s" % [t, "shown" if known else "not shown"])
			return
	if watch(778, 1) or watch(778, 7) or watch(779, 2):
		fail.call("may watch a team that is out, pirates, or while still playing")
		return
	arena.crew.erase(778)   # or the ships would stand still for its sake
	# Crewless: a minute with no shot, no thrust, no income, no print.
	await get_tree().create_timer(3.0).timeout
	mine = mine.filter(func(s): return is_instance_valid(s) and s.alive)
	for s in mine:
		s.velocity = Vector3(30, 0, 0)
	var had: Dictionary = arena.economy.team_refined(1).duplicate()
	var living := []
	for id in arena.ships:
		if arena.ships[id].alive and arena.ships[id].team == 1:
			living.append(id)
	shot = _shots_of(1)
	var t0 := clock
	while clock - t0 < 60.0:
		await get_tree().physics_frame
		for id in living:
			var s = arena.ships.get(id)
			if s == null or not s.alive or s.team != 1:
				continue
			for seat in s.inputs:
				var i: Dictionary = s.inputs[seat]
				if i.get("fire", false) or i.get("cruise", false) or (i.get("move", Vector3.ZERO) as Vector3).length() > 0.01:
					fail.call("%s of the team that is out acts at %s: %s" % [s.display_name(), seat, i])
					return
	if _shots_of(1) != shot:
		fail.call("the team that is out fired %d times in a minute" % (_shots_of(1) - shot))
		return
	var has: Dictionary = arena.economy.team_refined(1)
	for m in has:
		if absf(float(has[m]) - float(had.get(m, 0.0))) > 0.5:
			fail.call("its store went from %s to %s" % [had, has])
			return
	for id in arena.ships:
		if arena.ships[id].alive and arena.ships[id].team == 1 and not id in living:
			fail.call("%s came to a team that is out" % arena.ships[id].display_name())
			return
	for s in mine:
		if is_instance_valid(s) and s.alive and s.team == 1 and s.velocity.length() > 2.0:
			fail.call("%s still drifts at %.0f m/s after a minute" % [s.display_name(), s.velocity.length()])
			return
	print("team out: by its Core, silent for a minute, %d ships stand" % (living.size() - 1))
	why = await _left_in_peace(mine, b)
	if why != "":
		fail.call(why)
		return
	why = "none of its ships lives to be taken" if mine.is_empty() else await _take_free(mine[0])
	if why != "":
		fail.call(why)
		return
	print("team out: bodies left, a ship taken by hand")
	# The other way: no ship, and an Outpost that has power but no yard left.
	arena.crew[778] = {"team": 1, "ship": 0, "seat": "", "walk": b.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	watch(778, 2)
	var b2 := home_base(2)
	var t1 := clock
	while clock - t1 < 60.0 and not out.has(2):
		for id in arena.ships.keys():
			var s = arena.ships[id]
			if s.team == 2 and not is_base(s):
				s.queue_free()
				arena.ships.erase(id)
		arena.economy.prints = arena.economy.prints.filter(func(j): return j.team != 2)
		for i in b2.types.size():
			if Defs.family(b2.types[i]) == "yard":
				b2.hp[i] = 0.0
		if clock - t1 > 5.0 and clock - t1 < 5.2 and (not b2.has_power() or dark_lines(2).is_empty() or dark_lines(2)[1] != YARD_WAY):
			fail.call("power %s, warning %s" % [b2.has_power(), dark_lines(2)])
			return
		await get_tree().physics_frame
	if not out.has(2) or clock - t1 < 29.0:
		fail.call("no yard, no ship: out %s after %.0f s" % [out, clock - t1])
		return
	if winner != -2 or arena.eyes(778) in [1, 2, -1]:
		fail.call("winner %d, the watcher of team 2 now sees with %d" % [winner, arena.eyes(778)])
		return
	print("team out: %s" % out)
	print("TEAM OUT TEST PASSED")
	get_tree().quit(0)


## Test: people of team 1 in every kind of place, a hired crewmate and a watch
## drone aboard ship s. "" = all stand as meant.
const BODIES := {801: "at the helm", 802: "on foot", 803: "outside", 804: "in a pod", 805: "aboard an enemy", 806: "dead, waiting"}

func _bodies_in(s: Node, foe: Node) -> String:
	for p: int in BODIES:
		arena.crew[p] = {"team": 1, "ship": 0, "seat": "", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
		arena._put_on_foot(p, s.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(s, "helm")))
	arena._put_in_seat(801, s.ship_id, "helm")
	arena.crew[802].carry = 1
	arena.eva_start(803, s.global_position + Vector3(0, 60, 0), s.velocity, s)
	arena._launch(804, arena.crew[804], s, 0, Vector3.UP)
	arena._put_on_foot(805, foe.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(foe, "helm")))
	arena._kill(806, "fire")
	CrewDrones.step(arena, s, 0.05)   # people aboard: the rule of empty seats holds
	s.crew_drones = 1
	CrewDrones.step(arena, s, 0.05)
	BayDrones._put(s, 0, {"kind": "watch", "hp": 120.0, "at": ShipInterior.tile_center(ShipInterior.seat_tile(s, "helm")), "yaw": 0.0, "job": ""})
	if not CrewDrones.on(s) or CrewDrones.alive(s) != 1 or BotBoard._nobody(arena, s) or not arena.evas.has(803) or not arena._pods.has(804) or arena.crew[806].dead <= 0.0:
		return "bodies: the scene shows nothing (crewmates %s, outside %s, pod %s)" % [s.crew_drones, arena.evas.has(803), arena._pods.has(804)]
	return ""


func _bodies_left(s: Node) -> String:
	for p: int in BODIES:
		var c: Dictionary = arena.crew[p]
		if c.ship != 0 or c.walk != 0 or c.seat != "" or c.dead > 0.0 or c.has("rs") or c.has("eva") or c.has("pod") or c.carry != 0 \
				or arena.avatar_pos.has(p) or arena.evas.has(p) or arena._pods.has(p) or int(c.get("last_ship", 0)) != s.ship_id:
			return "%s, and still there after their team is out: %s" % [BODIES[p], c]
		arena._put_in_seat(p, s.ship_id, "helm")
		arena._put_on_foot(p, s.ship_id, Vector3.ZERO)
		if c.ship != 0 or c.walk != 0:
			return "%s, and back in a body: %s" % [BODIES[p], c]
	if CrewDrones.alive(s) > 0 or not s.hand_seats.is_empty() or not s.house_drones.is_empty() or arena.capture_block(s, 0) != "" or not BotBoard._nobody(arena, s):
		return "its ship has %d crewmates, drones %s, taking it: '%s', bots may board it: %s" % [CrewDrones.alive(s), s.house_drones, arena.capture_block(s, 0), not BotBoard._nobody(arena, s)]
	for p: int in BODIES:
		arena.crew.erase(p)   # beside a person no bot would act: the minute after this would show nothing
	return ""


## Test: beside a ship of a team that is out there is no fight, with one crew
## aboard it neither; with two crews aboard there is.
func _no_fight(s: Node) -> String:
	var by: Node = null
	for id in arena.ships:
		var o = arena.ships[id]
		if o.alive and o.team == 0 and not is_base(o):
			by = o
	var was: Vector3 = by.global_position
	var said := []
	by.global_position = s.global_position + Vector3(200, 0, 0)
	for aboard: Array in [[], [0], [0, 2]]:
		for t: int in aboard:
			arena.crew[790 + t] = {"team": t, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
		said.append(Galaxy.fight_foe(by, s))
		for t: int in aboard:
			arena.crew.erase(790 + t)
	by.global_position = was
	return "" if said == [false, false, true] else "a fight beside its ship: empty, one crew aboard, two crews: %s" % [said]


## Test: person 779 of team 0 stands in its cockpit and takes it.
func _take_free(s: Node) -> String:
	var why := _no_fight(s)
	if why != "":
		return why
	var at := ShipInterior.tile_center(ShipInterior.seat_tile(s, "helm"))
	arena._put_on_foot(779, s.ship_id, at)
	arena._start_capture(779, s)
	var t0 := clock
	while clock - t0 < Defs.CAPTURE_HOLD + 5.0 and s.alive and s.team == 1:
		arena.crew[779].hp = 100.0
		await get_tree().physics_frame
	if not s.alive or s.team != 0:
		return "a ship of the team that is out cannot be taken (team %d, alive %s): %s" % [s.team, s.alive, arena.crew[779]]
	arena._put_in_seat(779, s.ship_id, "helm")
	await get_tree().create_timer(1.0).timeout
	return "" if s.helm_manned and arena.crew[779].ship == s.ship_id else "taken, but nobody can fly it: %s" % arena.crew[779]


## Test: shots this team fired since the first call.
var _shots_seen := {}   # projectile id -> team

func _shots_of(team: int) -> int:
	if _shots_seen.is_empty():
		_shots_seen[-1] = -1
		get_tree().physics_frame.connect(func():
			for id in arena._projectiles:
				_shots_seen[id] = int(arena._projectiles[id].team))
	return _shots_seen.values().count(team)


# --- Test: --bots-gather-test: raiders reach the Outpost together --------------------

func run_bots_gather_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	Net.settings["bot_raid_minute"] = 0.0
	Net.settings["bot_raid_value"] = 200.0
	await get_tree().create_timer(2.0).timeout
	var b := home_base(1)
	var sys: int = galaxy.ship_system(b)
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not is_base(o):
			o.queue_free()
			arena.ships.erase(id)
	if arena.economy:
		arena.economy.prints.clear()
		arena.economy.team_bots_on = false
	var fleet := []
	var place := _gather_place(0, b)
	# All who set out are there, but worth less than a raid: they wait.
	var lone = arena.ships[arena.spawn_ship_at(0, "Dart", DesignLib.get_design("Dart"), place, 0.0, sys)]
	Net.settings["bot_raid_value"] = RAID_VALUE
	var weak := _raid_together(lone, b)
	_raids.clear()
	Net.settings["bot_raid_value"] = 200.0
	var strong := _raid_together(lone, b)
	_raids.clear()
	var worth := _armed_value(0)
	# Two thirds of the price, and it has waited as long as it may: home, not in.
	Net.settings["bot_raid_value"] = worth * 1.5
	_raid_together(lone, b)
	clock += GATHER_WAIT + 1.0
	var went := _raid_together(lone, b)
	var still := _raid_ready(0, "gather")
	clock -= GATHER_WAIT + 1.0
	_raids.clear()
	_off.clear()
	Net.settings["bot_raid_value"] = 200.0
	if went or still:
		print("BOTS GATHER TEST FAILED: two thirds of a raid went in after the wait: %s, and gathers on after it was called off: %s" % [went, still])
		get_tree().quit(1)
		return
	for i in lone.types.size():
		if Defs.family(lone.types[i]) == "thruster":
			lone.hp[i] = 0.0
	if worth <= 0.0 or _armed_value(0) > 0.0:
		print("BOTS GATHER TEST FAILED: a Dart without engines is worth %d in a raid, a whole one %d" % [int(_armed_value(0)), int(worth)])
		get_tree().quit(1)
		return
	lone.queue_free()
	arena.ships.erase(lone.ship_id)
	if weak or not strong:
		print("BOTS GATHER TEST FAILED: a lone Dart goes in against a raid of %d: %s, against one of 200: %s" % [int(RAID_VALUE), weak, strong])
		get_tree().quit(1)
		return
	var dir: Vector3 = (place - b.global_position).normalized()
	for k in 3:
		var at: Vector3 = b.global_position + dir.rotated(Vector3.UP, 0.15 * k) * [14000.0, 30000.0, 45000.0][k]
		fleet.append(arena.ships[arena.spawn_ship_at(0, ["Needle", "Dart", "Mosquito"][k], DesignLib.get_design(["Needle", "Dart", "Mosquito"][k]), galaxy.inside(sys, at), 0.0, sys)])
	# One armed ship at the Outpost, so that it does not count as beaten.
	arena.spawn_ship_at(1, "Dart", DesignLib.get_design("Dart"), b.global_position + Vector3(0, 0, 400), 0.0, sys)
	var t0 := clock
	while clock - t0 < 120.0:
		await get_tree().physics_frame
		var d := fleet.map(func(o): return o.global_position.distance_to(b.global_position) if is_instance_valid(o) and o.alive else INF)
		if d.min() < 3000.0:
			var near := d.filter(func(x): return x < 6000.0).size()
			print("bots gather: the first is at the Outpost after %.0f s, the fleet is %s km off" % [clock - t0, ", ".join(d.map(func(x): return "%.1f" % (x / 1000.0)))])
			if near < 2:
				print("BOTS GATHER TEST FAILED: it came alone")
				get_tree().quit(1)
				return
			print("BOTS GATHER TEST PASSED")
			get_tree().quit(0)
			return
	print("BOTS GATHER TEST FAILED: nobody at the Outpost in 400 s: %s" % str(fleet.map(func(o): return st_prev(o))))
	get_tree().quit(1)


# --- Test: --bots-vault-test: a raider shoots at the vault ----------------------------
# Beside the Outpost it leaves a miner alone, answers an armed ship first, and
# goes back to the vault once that is gone.

func run_bots_vault_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	Net.settings["bot_raid_minute"] = 0.0
	Net.settings["bot_raid_value"] = 200.0
	await get_tree().create_timer(2.0).timeout
	var b := home_base(1)
	var sys: int = galaxy.ship_system(b)
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not is_base(o):
			o.queue_free()
			arena.ships.erase(id)
	if arena.economy:
		arena.economy.prints.clear()
		arena.economy.team_bots_on = false
	var fail := func(why: String):
		print("BOTS VAULT TEST FAILED: ", why)
		get_tree().quit(1)
	var put := func(t: int, n: String, at: Vector3) -> Node:
		return arena.ships[arena.spawn_ship_at(t, n, DesignLib.get_design(n), b.global_position + at, 0.0, sys)]
	var raider: Node = put.call(0, "Ranger", Vector3(0, 0, 1300))
	var miner: Node = put.call(1, "Prospector", Vector3(300, 0, 1500))   # it has a small gun
	# A parked spare is armed too, but nobody flies it (24 Dec: three Rangers
	# shot at the Outpost's spare and left its vault at 99 %).
	var spare: Node = put.call(1, "Ranger", Vector3(-150, 0, 1050))
	spares[spare.ship_id] = true
	_raids[0] = {"base": b.ship_id, "since": clock, "go": true, "went": clock}
	var vi := vault_index(b)
	var on := {"vault": 0, "miner": 0, "ship": 0, "other": 0}
	var look := func(secs: float, foe: Node) -> Dictionary:
		var got := on.duplicate()
		var t0 := clock
		while clock - t0 < secs:
			await get_tree().physics_frame
			if not raider.alive:
				break
			spares[spare.ship_id] = true   # else a team without a ship takes it
			var what := "other"
			if raider.target_id == b.ship_id and raider.target_module == vi:
				what = "vault"
			elif is_instance_valid(miner) and raider.target_id == miner.ship_id:
				what = "miner"
			elif foe != null and is_instance_valid(foe) and raider.target_id == foe.ship_id:
				what = "ship"
			if what == "other":
				var tt = arena.ships.get(raider.target_id)
				on["_"] = "%s of team %s, spare %s, %d m off, part %s, raider %d m from the Outpost" % [tt.design.name, tt.team, spares.has(tt.ship_id), int(tt.global_position.distance_to(raider.global_position)),
						tt.types[raider.target_module] if raider.target_module >= 0 else "-", int(raider.global_position.distance_to(b.global_position))] if tt else "nothing"
			got[what] += 1
		return got
	await look.call(3.0, null)
	var a: Dictionary = await look.call(30.0, null)
	print("bots vault: alone with a miner %s, goal %s" % [a, st_prev(raider)])
	if a.vault < 0.9 * (a.vault + a.miner + a.other):
		return fail.call("beside a miner the raider aims at %s (%s)" % [a, on.get("_", "")])
	var foe: Node = put.call(1, "Dart", raider.global_position - b.global_position + Vector3(400, 0, 200))
	await get_tree().create_timer(3.0).timeout
	var c: Dictionary = await look.call(4.0, foe)
	print("bots vault: with an armed ship beside it %s" % c)
	if is_instance_valid(foe) and foe.alive and c.ship < 0.5 * (c.vault + c.miner + c.other + c.ship):
		return fail.call("an armed ship beside the raider and it aims at %s" % c)
	if is_instance_valid(foe) and foe.alive:
		foe.queue_free()
		arena.ships.erase(foe.ship_id)
	await get_tree().create_timer(3.0).timeout
	var d: Dictionary = await look.call(10.0, null)
	print("bots vault: after it %s, vault at %d %%" % [d, int(100.0 * b.hp[vi] / b.max_hp[vi]) if "max_hp" in b else -1])
	if raider.alive and d.vault < 0.8 * (d.vault + d.miner + d.other):
		return fail.call("the armed ship is gone and the raider aims at %s" % d)
	print("BOTS VAULT TEST PASSED")
	get_tree().quit(0)


func _least_gap(ids: Array) -> float:
	var best := INF
	for x in ids:
		for y in ids:
			if x < y and arena.ships.has(x) and arena.ships.has(y) and arena.ships[x].alive and arena.ships[y].alive:
				best = minf(best, arena.ships[x].global_position.distance_to(arena.ships[y].global_position) - arena.ships[x].radius - arena.ships[y].radius)
	return best


# --- Test: --bots-way-test: bots cross a system whose dust stops a cruise ----------
# Without the way round it they flew in, lost their cruise and crawled for
# half an hour (soak seed 7). Two bots cross it, one each way, on every map given.
# --lone-dust: the dust is one cloud of its own, not one of the big regions.

const WAY_LIMIT := 480.0      # s for the whole crossing, jump charge included
const WAY_CRAWL := 60.0       # s in all below 100 m/s with more than 10 km to go

func run_bots_way_test() -> void:
	var fail := func(why: String):
		print("BOTS WAY TEST FAILED: ", why)
		get_tree().quit(1)
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(1.0).timeout
	# First: a bot whose way leads straight through its own Outpost goes round.
	var own := home_base(0)
	var goal: Vector3 = own.global_position + Vector3(0, 0, -9000.0)
	var bid: int = arena.spawn_ship_at(0, "Dart", with_jump_drive(DesignLib.get_design("Dart")), own.global_position + Vector3(3.0, 0, own.radius + 60.0), 0.0, galaxy.ship_system(own))
	_bot_state[bid] = {"goal": "raid", "dest": goal, "sys": galaxy.ship_system(own), "at": 1e9}
	# The Outpost right between the ship and the first point of its way.
	var home_sys: int = galaxy.ship_system(own)
	var first: Vector3 = galaxy.safe_detour(own.global_position, galaxy.way_round(arena.ships[bid], goal), 400.0, home_sys)
	var on: Vector3 = (first - own.global_position).normalized()
	arena.ships[bid].global_position = own.global_position - on * (own.radius + 60.0)
	var tb := clock
	while true:
		await get_tree().physics_frame
		var by = arena.ships.get(bid)
		if by == null or not by.alive or by.global_position.distance_to(own.global_position) < own.radius:
			return fail.call("a bot flew into its own Outpost")
		if (by.global_position - own.global_position).dot(on) > own.radius + 300.0:
			print("bots way: round the own Outpost in %.0f s" % (clock - tb))
			break
		if clock - tb > 60.0:
			return fail.call("a bot does not get past its own Outpost")
	arena.ships[bid].queue_free()
	arena.ships.erase(bid)
	var sid := -1
	var lone := "--lone-dust" in OS.get_cmdline_user_args()
	for sy in galaxy.data.systems:
		if sy.links.size() >= 2 and not sy.has("tangle") and (lone or "dust" in ClearWay.kinds_in(sy)):
			sid = sy.id
			break
	if lone and sid >= 0:
		# One cloud that is no lane region, put on the way ships took before it
		# stood there, where a way round it is left (soak seed 7: a Ranger and
		# a Shell stood before such a cloud for 14 minutes).
		var sl: Dictionary = galaxy.system(sid)
		var ja: Vector3 = galaxy.jump_point(sid, sl.links[0]) - sl.offset
		var jb: Vector3 = galaxy.jump_point(sid, sl.links[1]) - sl.offset
		var way: Array = [ja] + GalaxyGen.clear_way(sl, ja, jb)
		var put := false
		for k in range(1, way.size()):
			for q in [0.5, 0.25, 0.75]:
				var at: Vector3 = (way[k - 1] as Vector3).lerp(way[k], q)
				at.y = ja.y
				if put or minf(at.distance_to(ja), at.distance_to(jb)) < GalaxyGen.radius_of(sl) * 0.25:
					continue
				var cloud := {"kind": "dust", "radius": GalaxyGen.radius_of(sl) * 0.12, "pos": at}
				sl.features.append(cloud)
				put = not GalaxyGen.clear_way(sl, ja, jb, GalaxyGen.fly_free(sl)).is_empty()
				if not put:
					sl.features.erase(cloud)
		galaxy._way_free.clear()   # kept from before the cloud stood there
		if not put:
			return fail.call("setup: no room for a cloud on this map")
	if sid < 0:
		return fail.call("setup: no system with dust between two gates on this map")
	var links: Array = galaxy.system(sid).links
	var runs := []
	for k in 2:
		var from: int = links[k]
		var to: int = links[1 - k]
		var at: Vector3 = galaxy.jump_point(sid, from)
		at += (galaxy.system(sid).offset - at).normalized() * 900.0
		var id: int = arena.spawn_ship_at(0, "Mosquito", with_jump_drive(DesignLib.get_design("Mosquito")), at, 0.0, sid)
		_bot_state[id] = {"goal": "raid", "dest": galaxy.system(to).offset, "sys": to, "at": 1e9}
		runs.append({"id": id, "to": to, "crawl": 0.0, "done": -1.0})
	var t0 := clock
	while clock - t0 < WAY_LIMIT and runs.any(func(r): return r.done < 0.0):
		await get_tree().physics_frame
		# The match's own ships stay out of this system: a fight here says
		# nothing about the way.
		for id in arena.ships.keys():
			var o = arena.ships[id]
			if not is_base(o) and galaxy.ship_system(o) == sid and not runs.any(func(r): return r.id == id):
				arena.ships.erase(id)
				o.queue_free()
		for r in runs:
			var s = arena.ships.get(r.id)
			if r.done >= 0.0:
				continue
			if s == null or not s.alive:
				return fail.call("a bot died on the way")
			if galaxy.ship_system(s) != sid:
				r.done = clock - t0
			elif s.velocity.length() < 100.0 and s.global_position.distance_to(galaxy.jump_point(sid, r.to)) > 10000.0:
				r.crawl += 0.05
	for r in runs:
		print("bots way: %s to %s: %s, %.0f s of it below 100 m/s" % [galaxy.system(sid).name, galaxy.system(r.to).name,
			"%.0f s" % r.done if r.done >= 0.0 else "not across", r.crawl])
		if r.done < 0.0 or r.crawl > WAY_CRAWL:
			return fail.call("a bot does not get across %s (%s)" % [galaxy.system(sid).name, galaxy.system(sid).type])
	print("BOTS WAY TEST PASSED")
	get_tree().quit(0)


# --- Test: --bots-last-test: two teams without an Outpost still end their match ----

func run_bots_last_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(1.0).timeout
	var at := {}
	for t in 2:
		at[t] = [home_base(t).global_position, galaxy.ship_system(home_base(t))]
	if arena.economy:
		arena.economy.prints.clear()
	for id in arena.ships.keys():
		arena.ships[id].queue_free()
		arena.ships.erase(id)
	spares.clear()
	var gun := {}
	for t in 2:
		var there: Vector3 = at[t][0] + Vector3(0, 0, 400)
		var carrier: int = arena.spawn_ship_at(t, "Wayfarer", with_jump_drive(DesignLib.get_design("Wayfarer")), there, 0.0, at[t][1])
		gun[t] = arena.spawn_ship_at(t, "Ranger", with_jump_drive(DesignLib.get_design("Ranger")), there + Vector3(200, 0, 0), 0.0, at[t][1])
		cores[1 - t].merge({"state": "carried", "carrier": carrier, "base": 0, "sys": at[t][1]}, true)
	_sync_all()
	var t0 := clock
	var goals := {}
	while clock - t0 < 600.0 and [0, 1].all(func(t): return arena.ships.get(gun[t]) != null and arena.ships[gun[t]].alive):
		await get_tree().physics_frame
		for t in 2:
			var g = arena.ships.get(gun[t])
			if g:
				goals["%d %s" % [t, st_prev(g)]] = true
			for id in arena.ships:
				var e = arena.ships[id]
				if g and e.alive and e.team == 1 - t and arena.same_system(e, g) and e.global_position.distance_to(g.global_position) < HUNT_RANGE:
					print("bots last: a Ranger of team %d reaches the enemy %s after %.0f s" % [t, e.display_name(), clock - t0])
					print("BOTS LAST TEST PASSED")
					return get_tree().quit(0)
	print("BOTS LAST TEST FAILED: nobody met in %.0f s, goals %s" % [clock - t0, goals.keys()])
	get_tree().quit(1)


# --- Test: --bots-roof-test: fresh ships do not fly into their own Outpost ---------
# A Dart and a Ranger start at eight places round it, each with its goal behind it.

const ROOF_SECS := 60.0

func run_bots_roof_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(1.0).timeout
	var b := home_base(0)
	var sid: int = galaxy.ship_system(b)
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var bad := false
	for k in 8:   # one after the other: together they would bump into each other
		var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 8.0)
		var design: String = ["Dart", "Ranger"][k % 2]
		var id: int = arena.spawn_ship_at(0, design, with_jump_drive(DesignLib.get_design(design)), b.global_position + dir * 95.0, TAU * k / 8.0, sid)
		_bot_state[id] = {"goal": "patrol", "dest": b.global_position - dir * 9000.0, "sys": sid, "at": 1e9}
		var s = arena.ships[id]
		var hp := _hull_sum(s)
		var least := 1e9
		var t0 := clock
		while clock - t0 < ROOF_SECS and s.alive and s.global_position.distance_to(b.global_position) < 2000.0:
			await get_tree().physics_frame
			least = minf(least, s.global_position.distance_to(b.global_position))
		var off: bool = s.alive and s.global_position.distance_to(b.global_position) >= 2000.0
		var hurt := hp - _hull_sum(s)
		print("bots roof: %s from place %d: %s after %.0f s, %.0f m from its middle at the closest, damage %.0f" % [design, k,
			"2 km off" if off else ("still there" if s.alive else "LOST"), clock - t0, least, hurt])
		# (A scratch from a ship the yard has just printed is not its fault.)
		bad = bad or not off or least < b.radius + 20.0
		arena.ships.erase(id)
		s.queue_free()
	print("BOTS ROOF TEST ", "FAILED" if bad else "PASSED")
	get_tree().quit(1 if bad else 0)


# --- Test: --bots-gate-test: how long a ship takes over its last 30 km to a gate ---

const GATE_LIMIT := 95.0   # s until its jump charges (a Vanguard took 165)

func run_bots_gate_test() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(1.0).timeout
	var sid: int = galaxy.ship_system(home_base(0))
	var to: int = galaxy.system(sid).links[0]
	var gate: Vector3 = galaxy.jump_point(sid, to)
	var inw: Vector3 = (galaxy.system(sid).offset - gate).normalized()
	for id in arena.ships.keys():
		if not is_base(arena.ships[id]):
			arena.ships[id].queue_free()
			arena.ships.erase(id)
	var runs := []
	for design in ["Vanguard", "Ranger", "Dart"]:
		var at: Vector3 = gate + inw * 30000.0 + Vector3.UP * 300.0 * runs.size() + inw.cross(Vector3.UP) * 400.0 * (runs.size() - 1)
		var id: int = arena.spawn_ship_at(0, design, with_jump_drive(DesignLib.get_design(design)), at, atan2(inw.x, inw.z), sid)
		_bot_state[id] = {"goal": "raid", "dest": galaxy.system(to).offset, "sys": to, "at": 1e9}
		runs.append({"id": id, "design": design, "secs": -1.0})
	var t0 := clock
	while clock - t0 < GATE_LIMIT * 2.5 and runs.any(func(r): return r.secs < 0.0):
		await get_tree().physics_frame
		for r in runs:
			var s = arena.ships.get(r.id)
			if r.secs < 0.0 and s and s.alive and (s.jump_charge > 0.0 or galaxy.ship_system(s) != sid):
				r.secs = clock - t0
	var bad := false
	for r in runs:
		print("bots gate: %s charges its jump after %.0f s" % [r.design, r.secs])
		bad = bad or r.secs < 0.0 or r.secs > GATE_LIMIT
	print("BOTS GATE TEST ", "FAILED" if bad else "PASSED")
	get_tree().quit(1 if bad else 0)


func _hull_sum(s: Node) -> float:
	var v := 0.0
	for h in s.hp:
		v += maxf(h, 0.0)
	return v


## --takeout-shots=PREFIX (xvfb, player in team 0): the real path, keys and
## all: the yard row, the prompt at the vault, the hold, then the carrier's view.
func run_takeout_shots(prefix: String) -> void:
	var shot := func(n: String) -> void:
		await get_tree().create_timer(0.7).timeout
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, n])
		print("takeout shot: ", n)
	var press := func(k: int, on: bool) -> void:
		var e := InputEventKey.new()
		e.keycode = k as Key
		e.physical_keycode = k as Key
		e.pressed = on
		Input.parse_input_event(e)
	await get_tree().create_timer(8.0).timeout
	var b := home_base(0)
	var sid: int = arena.crew[1].ship
	press.call(KEY_Y, true)
	press.call(KEY_Y, false)
	await shot.call("1_yard")
	press.call(KEY_Y, true)
	press.call(KEY_Y, false)
	arena.request_seat.rpc_id(1, b.ship_id, "crew")
	await get_tree().create_timer(1.0).timeout
	print("takeout: on foot in the Outpost: ", arena.crew[1].walk == b.ship_id)
	var vi := vault_index(b)
	var spot := ShipInterior.tile_center(ShipInterior.nearest_walkable(b, Vector3i(b.cells[vi])))
	for t in ShipInterior.tiles(b):   # a floor tile whose centre reaches the vault
		if ShipInterior.in_reach(b, ShipInterior.tile_center(t), vi) and ShipInterior.nearest_walkable(b, t) == t:
			spot = ShipInterior.tile_center(t)
			break
	var ctl = arena.controller
	ctl._walk_pos = spot
	print("takeout: in reach %s, prompt '%s'" % [ShipInterior.in_reach(b, spot, vi), vault_prompt(b, spot, 0)])
	await shot.call("2_prompt")
	press.call(Keybinds.key("use"), true)
	await get_tree().create_timer(2.0).timeout
	await shot.call("3_hold")
	for k in 200:
		if cores[0].state == "carried":
			break
		await get_tree().create_timer(0.1).timeout
	press.call(Keybinds.key("use"), false)
	print("takeout: core is ", cores[0].state)
	await shot.call("4_done")
	arena.request_seat.rpc_id(1, sid, "helm")
	await get_tree().create_timer(5.0).timeout
	await shot.call("5_carrier")
	_hud.map_mode = 1
	await shot.call("6_map")
	# The same map as the other team reads it, your Outpost being scanned.
	arena.crew[1].team = 1
	for k in 20:
		var seen: Array = galaxy.contacts.get(1, [])
		if not b.ship_id in seen:
			galaxy.contacts[1] = seen + [b.ship_id]
		await get_tree().process_frame
	galaxy.contacts[1] = [b.ship_id]
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(prefix + "_7_enemy_map.png")
	get_tree().quit(0)


## --dark-shots=PREFIX (xvfb, player in team 0): your ships are gone and your
## Outpost has no power: the clock as you wait, on foot and with the yard open.
func run_dark_shots(prefix: String) -> void:
	var shot := func(n: String) -> void:
		await get_tree().create_timer(0.5).timeout
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, n])
		print("dark shot: ", n, " ", dark_lines(0))
	await get_tree().create_timer(3.0).timeout
	var b := home_base(0)
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if o.team == 0 and not is_base(o):
			for i in o.types.size():
				if Defs.family(o.types[i]) in ["reactor", "helm"]:
					o.damage_module(i, 1.0e6, 0.0, arena)
	for i in b.types.size():
		if Defs.family(b.types[i]) == "reactor":
			b.hp[i] = 0.0
	await get_tree().create_timer(2.0).timeout
	print("dark: ships left ", arena.ships.values().filter(func(o): return o.team == 0 and o.alive).map(func(o): return o.display_name()))
	await shot.call("1_dead")
	arena.request_seat.rpc_id(1, b.ship_id, "crew")
	await get_tree().create_timer(4.0).timeout
	await shot.call("2_on_foot")
	var e := InputEventKey.new()
	e.keycode = KEY_Y
	e.physical_keycode = KEY_Y
	e.pressed = true
	Input.parse_input_event(e)
	await shot.call("3_yard")
	get_tree().quit(0)


# --- Test: --core-test (G 2026-12-16: space never destroys a Core) -----------------
# Run: --offline --spectate --core-test --seed=S --systems=7 --system-pick=TYPES
#      [--core-need=plain,binary,cepheid,horizon,lone,devourer]
# Every case below runs when the galaxy has it; --core-need fails the run when
# a named case is missing. CI covers all of them with two galaxies (see
# .github/workflows/build.yml): seed 3 with blackhole,devourer and seed 21
# with binary,cepheid,lone_bh,devourer.
# Cases:
#  plain    a loose Core dropped into a plain star is pushed clear; its carrier
#           burns up in the star and the Core is thrown clear; a sun-hugger
#           (test-healed) holds it 300 s in the heat and it is never moved.
#  binary   a Core dropped into EACH star of a binary lands clear of both
#           stars and their heat.
#  cepheid  a hugger outside the swelling surface keeps it (in the heat part of
#           each beat); a ship swallowed by the swelling surface dies and the
#           Core is thrown clear, never destroyed.
#  horizon  a Core dropped past a black hole's horizon is pushed clear.
#  lone     a Core dropped in a lone black hole's system leaves it (no entry).
#  devourer a devourer sealing its system expels a Core lying in it.
#  edge     a Core past the system's edge (EDGE_STOP radii) comes back inside.

func run_core_test() -> void:
	var fail := func(why: String):
		print("CORE TEST FAILED: ", why)
		get_tree().quit(1)
	await get_tree().create_timer(1.0).timeout
	var t := 1
	var c: Dictionary = cores[t]
	var covered: Array = []
	var need: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--core-need="):
			need = Array(a.trim_prefix("--core-need=").split(",", false))
	# Is a Core position safe: no deadly zone or disc at the spot.
	var safe := func(sys: int, pos: Vector3) -> String:
		var d: Array = galaxy.cruise_danger_at(pos, galaxy.hazard_volumes(sys), 0.0, sys)
		if not d.is_empty():
			return str(d[0])
		var disc: Array = galaxy._core_disc(galaxy.system(sys), pos)
		return "" if disc.is_empty() else str(disc[0])
	var drop_at := func(sys: int, pos: Vector3, why: String) -> void:
		c.state = "carried"
		c.carrier = -1
		c.sys = sys
		_drop_core(t, pos, why)
	var stars_of := func(sy: Dictionary) -> Array:
		return galaxy.phenomena.stars(sy)
	var plain_sys := -1
	var binary_sys := -1
	var cepheid_sys := -1
	var hole_sys := -1
	var lone_sys := -1
	var devour_sys := -1
	for sy in galaxy.data.systems:
		var ls: Array = stars_of.call(sy)
		var pulsing: bool = "pulsating" in SystemTypes.T[sy.type].effects
		if sy.has("devour_at"):
			if devour_sys < 0:
				devour_sys = sy.id
		elif sy.type == "lone_bh":
			if lone_sys < 0:
				lone_sys = sy.id
		elif ls.size() == 1 and ls[0][1].kind == "star" and pulsing:
			if cepheid_sys < 0:
				cepheid_sys = sy.id
		elif ls.size() == 1 and ls[0][1].kind == "star" and SystemTypes.T[sy.type].effects.is_empty():
			if plain_sys < 0 or not sy.homes.is_empty():
				plain_sys = sy.id
		elif ls.size() >= 2 and ls[0][1].kind == "star" and ls[1][1].kind == "star" and float(GalaxyGen.star_of(sy).get("binary", 0.0)) > 0.0:
			if binary_sys < 0:
				binary_sys = sy.id
		elif not ls.is_empty() and ls[0][1].kind == "hole" and hole_sys < 0 and not galaxy.no_entry(sy.id):
			hole_sys = sy.id
	print("core: galaxy has plain %d, binary %d, cepheid %d, hole %d, lone %d, devourer %d" % [plain_sys, binary_sys, cepheid_sys, hole_sys, lone_sys, devour_sys])

	# --- plain star ---
	if plain_sys >= 0:
		var sy: Dictionary = galaxy.system(plain_sys)
		var star_at: Vector3 = stars_of.call(sy)[0][0]
		var star_d: Dictionary = stars_of.call(sy)[0][1]
		drop_at.call(plain_sys, star_at + Vector3(3, 0, 2), "test: into the star")
		var w: String = safe.call(int(c.sys), c.pos)
		if w != "" or c.state != "dropped":
			return fail.call("Core dropped into a star still sits in %s" % w)
		print("core: plain  dropped into the star of %s -> %d m out, safe" % [sy.name, roundi(c.pos.distance_to(star_at))])
		var sid: int = arena.spawn_ship_at(0, "Dart", DesignLib.get_design("Dart"), star_at + Vector3(float(star_d.kill) * 0.9, 0, 0), 0.0, plain_sys)
		await get_tree().physics_frame
		var ship = arena.ships.get(sid)
		ship.set_meta("test_helm", {})
		c.state = "carried"
		c.carrier = sid
		c.base = 0
		c.sys = plain_sys
		var t0 := clock
		while ship.alive and clock - t0 < 60.0:
			await get_tree().create_timer(0.5).timeout
		if ship.alive:
			return fail.call("the carrier did not burn up in the star")
		await get_tree().create_timer(1.5).timeout
		w = safe.call(int(c.sys), c.pos)
		if c.state != "dropped" or w != "":
			return fail.call("after the carrier burned up the Core is %s in %s" % [c.state, w])
		print("core: plain  carrier burned up in %.0f s; the Core was thrown clear, safe" % (clock - t0))
		var held: Array = await _core_hug(t, plain_sys, 300.0)
		if str(held[0]) != "":
			return fail.call(held[0])
		if int(held[1]) < 250:
			return fail.call("the sun-hugger was not in the heat (%d s of 300)" % held[1])
		print("core: plain  a sun-hugger held it %d s in the heat; never moved" % held[1])
		covered.append("plain")

	# --- binary: into EACH star, clear of both ---
	if binary_sys >= 0:
		var sy: Dictionary = galaxy.system(binary_sys)
		for k in 2:
			var ls: Array = stars_of.call(sy)
			drop_at.call(binary_sys, ls[k][0] + Vector3(2, 1, 3), "test: into star %d of a binary" % k)
			await get_tree().physics_frame
			ls = stars_of.call(sy)
			var w: String = safe.call(int(c.sys), c.pos)
			if w != "" or c.state != "dropped":
				return fail.call("binary: Core dropped into star %d still sits in %s" % [k, w])
			for j in 2:
				var heat_r: float = maxf(float(ls[j][1].kill), float(ls[j][1].heat))
				if c.pos.distance_to(ls[j][0]) < heat_r:
					return fail.call("binary: Core pushed out of star %d landed in star %d's heat" % [k, j])
			print("core: binary dropped into star %d of %s -> %d / %d m from the two stars, clear of both" % [k, sy.name, roundi(c.pos.distance_to(ls[0][0])), roundi(c.pos.distance_to(ls[1][0]))])
		covered.append("binary")

	# --- Cepheid: hugger outside the swelling surface keeps it; a swallowed ship drops it ---
	if cepheid_sys >= 0:
		var sy: Dictionary = galaxy.system(cepheid_sys)
		var held: Array = await _core_hug(t, cepheid_sys, 200.0)
		if str(held[0]) != "":
			return fail.call("cepheid: " + str(held[0]))
		if int(held[1]) < 60:
			return fail.call("cepheid: the hugger was not in the heat (%d s of 200)" % held[1])
		print("core: cepheid a hugger outside the swelling surface held it %d s of 200 in the heat; never moved" % held[1])
		var star_at: Vector3 = stars_of.call(sy)[0][0]
		var base_kill: float = float(stars_of.call(sy)[0][1].kill) / galaxy.phenomena.pulse_scale(sy)
		var sid: int = arena.spawn_ship_at(0, "Ranger", DesignLib.get_design("Ranger"), star_at + Vector3(0, 0, base_kill * (1.0 + galaxy.phenomena.PULSE_SWING * 0.5)), 0.0, cepheid_sys)
		await get_tree().physics_frame
		var sw = arena.ships.get(sid)
		sw.set_meta("test_helm", {})
		c.state = "carried"
		c.carrier = sid
		c.sys = cepheid_sys
		var t0 := clock
		while sw.alive and clock - t0 < galaxy.phenomena.PULSE_PERIOD * 1.1:
			await get_tree().physics_frame
			for i in sw.hp.size():
				if not sw.ghost[i] and sw.hp[i] > 0.0 and sw.hp[i] < sw.max_hp[i]:
					sw.set_module_hp(i, sw.max_hp[i])   # only the surface itself may kill it
			sw.velocity = Vector3.ZERO
		if sw.alive:
			return fail.call("cepheid: the swelling surface never reached a ship inside its biggest size")
		await get_tree().create_timer(1.5).timeout
		var w: String = safe.call(int(c.sys), c.pos)
		if c.state != "dropped" or w != "":
			return fail.call("cepheid: after the surface swallowed the carrier the Core is %s in %s" % [c.state, w])
		print("core: cepheid the swelling surface swallowed its carrier after %.0f s; the Core was thrown clear, safe" % (clock - t0))
		covered.append("cepheid")

	# --- horizon ---
	if hole_sys >= 0:
		drop_at.call(hole_sys, stars_of.call(galaxy.system(hole_sys))[0][0] + Vector3(5, 0, 5), "test: past the horizon")
		var w: String = safe.call(int(c.sys), c.pos)
		if w != "":
			return fail.call("Core dropped past a horizon still sits in %s" % w)
		print("core: horizon dropped past the horizon in %s -> %d m out, safe" % [galaxy.system(hole_sys).name, roundi(c.pos.distance_to(galaxy.to_world(hole_sys, Vector3.ZERO)))])
		covered.append("horizon")

	# --- lone black hole: nobody can enter, so the Core leaves ---
	if lone_sys >= 0:
		var lsy: Dictionary = galaxy.system(lone_sys)
		drop_at.call(lone_sys, galaxy.to_world(lone_sys, Vector3(GalaxyGen.radius_of(lsy) * 0.6, 0, 0)), "test: lost in a lone black hole's system")
		await get_tree().create_timer(2.5).timeout
		if int(c.sys) == lone_sys:
			return fail.call("lone: the Core stays in a lone black hole's system nobody can enter")
		var w: String = safe.call(int(c.sys), c.pos)
		if w != "" or galaxy.no_entry(int(c.sys)):
			return fail.call("lone: the expelled Core landed badly (%s)" % w)
		print("core: lone   dropped in %s (lone black hole); went to %s, safe" % [lsy.name, galaxy.system(int(c.sys)).name])
		covered.append("lone")

	# --- edge ---
	var esys: int = plain_sys if plain_sys >= 0 else 0
	var esy: Dictionary = galaxy.system(esys)
	var r_sys: float = GalaxyGen.radius_of(esy)
	drop_at.call(esys, galaxy.to_world(esys, Vector3(1, 0.05, 0.6).normalized() * r_sys * (Galaxy.EDGE_STOP + 0.4)), "test: past the edge")
	await get_tree().create_timer(2.5).timeout
	var de: float = (c.pos - galaxy.to_world(esys, Vector3.ZERO)).length()
	if int(c.sys) == esys and de > r_sys:
		return fail.call("edge: the Core is still %.2f radii out" % (de / r_sys))
	print("core: edge   dropped at %.1f radii of %s; back inside at %.2f radii, safe %s" % [Galaxy.EDGE_STOP + 0.4, esy.name, de / r_sys, safe.call(int(c.sys), c.pos) == ""])
	covered.append("edge")

	# --- devourer (last: it changes the galaxy) ---
	if devour_sys >= 0:
		var dsy: Dictionary = galaxy.system(devour_sys)
		drop_at.call(devour_sys, galaxy.to_world(devour_sys, Vector3(GalaxyGen.radius_of(dsy) * 0.6, 0, 0)), "test: lost in the devourer's system")
		if int(c.sys) != devour_sys:
			return fail.call("the Core left the devourer's system before it was sealed")
		dsy["devour_at"] = clock - float(galaxy.phenomena.DEVOUR_SWALLOW) - 5.0
		await get_tree().create_timer(2.5).timeout
		if int(c.sys) == devour_sys:
			return fail.call("the devourer sealed its system and the Core is still inside")
		var w: String = safe.call(int(c.sys), c.pos)
		if w != "" or galaxy.no_entry(int(c.sys)):
			return fail.call("the expelled Core landed badly (%s)" % w)
		print("core: devourer sealed %s; the Core went to %s (%d m from its centre), safe" % [dsy.name, galaxy.system(int(c.sys)).name, roundi((c.pos - galaxy.system(int(c.sys)).offset).length())])
		covered.append("devourer")
		# The sealed devourer is now a lone black hole: a Core dropped there
		# later (e.g. by a ship that flew in before) must leave it too.
		if lone_sys < 0:
			drop_at.call(devour_sys, galaxy.to_world(devour_sys, Vector3(GalaxyGen.radius_of(dsy) * 0.5, 0, 0)), "test: lost in a lone black hole's system")
			await get_tree().create_timer(2.5).timeout
			w = safe.call(int(c.sys), c.pos)
			if int(c.sys) == devour_sys or w != "" or galaxy.no_entry(int(c.sys)):
				return fail.call("lone: a Core in the eaten system stayed or landed badly (%s)" % w)
			print("core: lone   dropped in %s (now a lone black hole); went to %s, safe" % [dsy.name, galaxy.system(int(c.sys)).name])
			covered.append("lone")
	for n in need:
		if not n in covered:
			return fail.call("this galaxy has no %s case (covered: %s)" % [n, ", ".join(covered)])
	print("core: covered %s" % ", ".join(covered))
	print("CORE TEST PASSED")
	get_tree().quit(0)


## Test helper: a test-healed ship holds team t's Core in sys's star heat for
## secs; returns [fail reason or "", seconds in the heat]. The Core must never move.
func _core_hug(t: int, sys: int, secs: float, by := 0) -> Array:
	var c: Dictionary = cores[t]
	var sy: Dictionary = galaxy.system(sys)
	var st: Array = galaxy.phenomena.stars(sy)[0]
	var hid: int = arena.spawn_ship_at(by, "Ranger", DesignLib.get_design("Ranger"), st[0] + Vector3(0, 0, -_hug_dist(sy, st[1])), 0.0, sys)
	await get_tree().physics_frame
	var hug = arena.ships.get(hid)
	hug.set_meta("test_helm", {})
	c.state = "carried"
	c.carrier = hid
	c.sys = sys
	var t0 := clock
	var next_s := t0
	var in_heat := 0
	while clock - t0 < secs:
		# Healed every tick: stands in for a sun-proof build (a hot star can
		# break a part between two once-a-second checks).
		await get_tree().physics_frame
		if not hug.alive:
			return ["the sun-hugger died (test heals it every tick)", in_heat]
		for i in hug.hp.size():
			if not hug.ghost[i] and hug.hp[i] > 0.0 and hug.hp[i] < hug.max_hp[i]:
				hug.set_module_hp(i, hug.max_hp[i])
		hug.velocity = Vector3.ZERO
		if clock < next_s:
			continue
		next_s += 1.0
		if galaxy.cruise_danger_at(hug.global_position, galaxy.hazard_volumes(sys), 0.0, sys).size() > 0:
			in_heat += 1
		if c.state != "carried" or c.carrier != hid or c.pos.distance_to(hug.global_position) > 1.0:
			return ["a Core aboard a living ship in the heat was moved (%s)" % c.state, in_heat]
	hug.alive = false
	return ["", in_heat]


## Where a sun-hugger sits: in the heat band but clear of the surface at
## its biggest (a Cepheid's surface and heat swing by PULSE_SWING).
func _hug_dist(sy: Dictionary, st: Dictionary) -> float:
	var k: float = galaxy.phenomena.pulse_scale(sy)
	var swing: float = galaxy.phenomena.PULSE_SWING if k != 1.0 or "pulsating" in SystemTypes.T[sy.type].effects else 0.0
	var kill_max: float = float(st.kill) / k * (1.0 + swing) + 120.0
	var heat_min: float = float(st.heat) / k * (1.0 - swing)
	return (kill_max + heat_min) * 0.5 if heat_min > kill_max else kill_max + 200.0


## --core-sounds (dev; with --write-movie, xvfb, --spectate, --teams=4): plays the
## Core's story through the real match code, heard first by the thieves' team
## (0), then by the robbed team (1), then by a team not involved (2).
func run_core_sounds() -> void:
	await get_tree().create_timer(2.0).timeout
	var ship = null
	var mate = null
	for id in arena.ships:
		var s = arena.ships[id]
		if is_base(s) or not s.alive or spares.has(id):
			continue
		if s.team == 0 and ship == null:
			ship = s
		elif s.team == 1 and mate == null:
			mate = s
	var cam := Camera3D.new()
	cam.far = 20000.0
	add_child(cam)
	for heard in [0, 1, 2]:
		set_meta("snd_team", heard)
		for part in ["taken", "delivered", "home", "out"]:
			var who = mate if part == "home" else ship
			var c: Dictionary = cores[1]
			var base = null
			for id in arena.ships:
				var b = arena.ships[id]
				if b.alive and is_base(b) and b.team == who.team and has_vault(b):
					base = b
			galaxy.place(who, galaxy.ship_system(base), base.global_position + Vector3(base.radius + who.radius + (3000.0 if part == "taken" else 40.0), 0, 0))
			arena.set_meta("snd_mine", who.ship_id)
			cam.global_position = who.global_position + Vector3(40, 25, 60)
			cam.look_at(who.global_position, Vector3.UP)
			cam.current = true
			await get_tree().physics_frame
			print("CORESOUND team %d hears %s" % [heard, part])
			match part:
				"taken":
					c.state = "dropped"
					c.pos = who.global_position
					c.sys = galaxy.ship_system(who)
					_try_pickup(1)
				"delivered", "home":
					c.state = "carried"
					c.carrier = who.ship_id
					_try_deliver(1, who)
				"out":
					out.erase(1 if heard != 2 else 3)
					_eliminate(1 if heard != 2 else 3, "clip")
			await get_tree().create_timer(4.0).timeout
			out.clear()
	print("CORESOUND done")
	get_tree().quit(0)


## --core-clip (with --write-movie, xvfb, the player's own view): the
## devourer case for vision. Staging, said in the clip: your ship is held in
## place and kept alive, and the devourer's meal is brought forward so it
## ends ~20 s in (then the system is a lone hole: no entry). Run with --system-pick=blackhole,devourer.
func run_core_clip() -> void:
	await get_tree().create_timer(3.0).timeout
	var dev := -1
	for sy in galaxy.data.systems:
		if sy.has("devour_at"):
			dev = sy.id
			break
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var ship = arena.ships.get(me.get("ship", 0))
	if dev < 0 or ship == null:
		print("CORE CLIP: no devourer or no ship")
		get_tree().quit(1)
		return
	var sy: Dictionary = galaxy.system(dev)
	var reach: float = galaxy.phenomena.jump_reach(sy)
	var centre: Vector3 = galaxy.to_world(dev, Vector3.ZERO)
	var dir := Vector3(1, 0, 0.25).normalized()
	# Bring the devourer's whole meal forward (every world's and the
	# companion's end time with devour_at, by the same amount), so the last
	# meal ends 20 s in and the hole grows as it would in a match. Winding the
	# match clock instead ran past the match length and stopped it.
	var shift: float = clock + 24.0 - float(sy.devour_at)
	for f in sy.features:
		if f.has("t_end"):
			f.t_end = float(f.t_end) + shift
	for p in sy.planets:
		if p.size() >= 5:
			p[4].t_end = float(p[4].t_end) + shift
	sy.devour_at = float(sy.devour_at) + shift
	# Worlds whose (moved) end has passed are torn apart at once: let those
	# bursts settle before the ship and the Core are put in place.
	await get_tree().create_timer(4.0).timeout
	var c: Dictionary = cores[1]
	c.state = "carried"
	c.sys = dev
	_drop_core(1, centre + dir * reach * 0.55 + Vector3(0, 400, 0), "lost near the devourer (clip)")
	var hold_at: Vector3 = centre + dir * reach * 1.25 + Vector3(0, 900, 0)
	galaxy.place(ship, dev, hold_at)
	ship.look_at(c.pos, Vector3.UP)
	var cl := CanvasLayer.new()
	cl.layer = 100
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.7)
	bg.position = Vector2(0, vs.y - 70)
	bg.size = Vector2(vs.x, 70)
	cl.add_child(bg)
	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.position = Vector2(20, vs.y - 64)
	cl.add_child(lbl)
	add_child(cl)
	var hold := func():
		ship.set_meta("test_helm", {})
		ship.velocity = Vector3.ZERO
		for i in ship.hp.size():
			if not ship.ghost[i] and ship.hp[i] > 0.0 and ship.hp[i] < ship.max_hp[i]:
				ship.set_module_hp(i, ship.max_hp[i])
	var t := 0.0
	var moved_at := -1.0
	while t < 60.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		var shot_at: String = OS.get_environment("CORE_CLIP_SHOT")
		if shot_at != "" and int(t) != int(t - get_physics_process_delta_time()) and int(t) in [10, 24, 40]:
			get_viewport().get_texture().get_image().save_png("%s_%02d.png" % [shot_at, int(t)])
		if int(t * 4.0) != int((t - get_physics_process_delta_time()) * 4.0):
			print("CORE CLIP t=%.2f to_devour=%.2f growth=%.3f meal_left=%.3f" % [t, float(sy.devour_at) - clock, galaxy.phenomena.hole_growth(sy), galaxy.phenomena.meal_left(sy)])
		if moved_at < 0.0 or t - moved_at <= 8.0:
			ship.global_position = hold_at
			hold.call()
			var hr: float = float(GalaxyGen.star_of(sy).kill) * galaxy.phenomena.hole_growth(sy)
			lbl.text = "Staged: your ship is held here and kept alive; the devourer's meal is brought forward: it finishes in %d s.\nThen %s is a lone black hole nobody can enter: the %s Core (%d m from the hole) is pushed out to the nearest system." % [
				maxi(0, ceili(float(sy.devour_at) - clock)), sy.name, Clarity.TEAM_NAMES[1], roundi((c.pos - centre).length())] if int(c.sys) == dev else "Staged: your ship is held here and kept alive.\n%s is a lone black hole now; the %s Core was pushed out into %s (see the notice and the marker)." % [sy.name, Clarity.TEAM_NAMES[1], galaxy.system(int(c.sys)).name]
			if int(c.sys) != dev and moved_at < 0.0:
				moved_at = t
		elif t - moved_at > 8.0 and galaxy.ship_system(ship) != int(c.sys):
			var to: int = int(c.sys)
			galaxy.place(ship, to, c.pos + Vector3(700, 250, 300))
			ship.look_at(c.pos, Vector3.UP)
			lbl.text = "Staged jump to %s: the Core lies here, safe, and every team was told where it went." % galaxy.system(to).name
		elif t - moved_at > 8.0:
			hold.call()
			if t - moved_at > 18.0:
				break
	print("CORE CLIP done at %.0f s (Core moved at %.0f s)" % [t, moved_at])
	get_tree().quit(0)


# --- Test: --ejump-test (emergency jump / disengage) ------------------------------

func run_ejump_test() -> void:
	var fail := func(why: String):
		print("EJUMP TEST FAILED: ", why)
		get_tree().quit(1)
	await get_tree().create_timer(1.0).timeout
	var ship = null
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team == 0 and not is_base(o) and not spares.has(id) and ShipSystems.can_jump_size(o) == "":
			ship = o
			break
	if ship == null:
		return fail.call("no team ship with a jump drive")
	var press := func():
		var n: int = int(ship.get_meta("ejump_seen", 0))
		ShipSystems._step_emergency_press(ship, {"ejump": n}, arena)
		ShipSystems._step_emergency_press(ship, {"ejump": n + 1}, arena)
	var open_spot := func(sys: int) -> Vector3:
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for k in 400:
			var p: Vector3 = galaxy.to_world(sys, GalaxyGen._disc_point(rng, 1500.0, GalaxyGen.radius_of(galaxy.system(sys)) * 0.8))
			if galaxy.gravity_well(p, sys) == "" and galaxy.nearest_jump(p, sys)[1] > Galaxy.JUMP_RANGE * 2.0:
				var clear := true
				for rk in arena.rocks_near(p, sys):
					if p.distance_to(rk[0]) < rk[1] + 150.0:
						clear = false
				if clear:
					return p
		return Vector3.INF
	# How much of each system blocks an emergency jump (vision: escape must
	# stay possible in practice).
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 11
	for sy in galaxy.data.systems:
		var blocked := 0
		for k in 300:
			if galaxy.gravity_well(galaxy.to_world(sy.id, GalaxyGen._disc_point(rng2, 0.0, GalaxyGen.radius_of(sy)))) != "":
				blocked += 1
		print("ejump: %s (%s) %d%% blocked by gravity wells" % [sy.name, sy.type, roundi(blocked / 3.0)])
	var here: int = galaxy.ship_system(ship)
	# 1) Refused deep in a gravity well (if this system has a star).
	if GalaxyGen.star_reach(galaxy.system(here)) > 0.0:
		ship.global_position = galaxy.to_world(here, Vector3(GalaxyGen.star_reach(galaxy.system(here)) + 300.0, 0, 0))
		if galaxy.gravity_well(ship.global_position) == "":
			return fail.call("no gravity well next to the star")
		press.call()
		if ship.jump_charge > 0.0:
			return fail.call("emergency jump started inside a gravity well")
		print("ejump: refused near the star (%s)" % ship.jump_note)
	# 2) Open space: charges for EMERGENCY_CHARGE and arrives in the faced lane.
	var spot: Vector3 = open_spot.call(here)
	if spot == Vector3.INF:
		return fail.call("no open spot in %s" % galaxy.system(here).name)
	ship.global_position = spot
	ship.velocity = Vector3.ZERO
	# Face a lane into a system with open space (a tangle's hollows are
	# folded space all over: no emergency jump can start there, so steps 3-4
	# would have nowhere to run; the galaxy is random in CI).
	var to: int = galaxy.system(here).links[0]
	for l in galaxy.system(here).links:
		if not galaxy.no_entry(int(l)) and open_spot.call(int(l)) != Vector3.INF:
			to = int(l)
			break
	ship.look_at(galaxy.jump_point(here, to), Vector3.UP)
	press.call()
	if ship.jump_charge <= 0.0:
		return fail.call("emergency jump did not start: %s" % ship.jump_note)
	if ship.jump_target != galaxy.emergency_target(ship):
		return fail.call("target is not the faced lane")
	to = ship.jump_target
	var t0: float = arena._time
	while galaxy.ship_system(ship) != to and arena._time - t0 < Defs.EMERGENCY_CHARGE + 15.0:
		ship.global_position = spot   # hold still (bots may steer it)
		await get_tree().physics_frame
	if galaxy.ship_system(ship) != to:
		return fail.call("did not arrive in %s (%s)" % [galaxy.system(to).name, ship.jump_note])
	var took: float = arena._time - t0
	if took < Defs.EMERGENCY_CHARGE * 0.9:
		return fail.call("too quick: %.1f s" % took)
	print("ejump: arrived in %s after %.1f s" % [galaxy.system(to).name, took])
	# 3) A hit on the drive loses it.
	var start_sys: int = here
	here = to
	spot = open_spot.call(here)
	if spot == Vector3.INF:
		# Every lane led into folded space: test the rest back where it began.
		here = start_sys
		spot = open_spot.call(here)
		galaxy.place(ship, here, spot)
		print("ejump: %s has no open space; drive-hit and spike steps run in %s" % [galaxy.system(to).name, galaxy.system(here).name])
	ship.global_position = spot
	press.call()
	for k in 20:
		await get_tree().physics_frame
	var di := -1
	for i in ship.types.size():
		if int(Defs.MODULES[ship.types[i]].get("jump", 0)) > 0 and ship.hp[i] > 2.0:
			di = i
	if di < 0:
		return fail.call("no jump drive part")
	ship.damage_module(di, 1.0, 0.0, arena)
	for k in 3:
		await get_tree().physics_frame
	if ship.jump_charge > 0.0:
		return fail.call("drive hit did not stop the charge")
	print("ejump: lost to a drive hit (%s)" % ship.jump_note)
	# 4) A docking spike holds it.
	press.call()
	if ship.jump_charge <= 0.0:
		return fail.call("could not restart: %s" % ship.jump_note)
	arena.docks.append({"a": ship.ship_id, "b": -5})
	for k in 3:
		await get_tree().physics_frame
	arena.docks.pop_back()
	if ship.jump_charge > 0.0:
		return fail.call("a docking spike did not stop the charge")
	print("ejump: lost to a docking spike (%s)" % ship.jump_note)
	# 5) Sun denial never burns a Core (vision D5): dropped in a star, it is thrown clear.
	for sy in galaxy.data.systems:
		var vols: Array = galaxy.hazard_volumes(sy.id)
		if vols.is_empty():
			continue
		cores[1]["sys"] = sy.id   # space-local: the drop is in this system
		_drop_core(1, vols[0][0] + Vector3(5, 0, 0), "test")
		if cores[1].pos.distance_to(vols[0][0]) < float(vols[0][1]):
			return fail.call("Core left inside %s" % vols[0][2])
		print("ejump: Core dropped in %s lands %d m out (edge %d m)" % [vols[0][2], roundi(cores[1].pos.distance_to(vols[0][0])), roundi(float(vols[0][1]))])
		break
	print("EJUMP TEST PASSED")
	get_tree().quit(0)


## What is wrong with the names on a system map ([words, room], ...); "" = fine.
static func map_name_faults(names: Array, frame: Rect2, gates: Array, rings: Array, off_belts := true) -> String:
	for i in names.size():
		if not frame.grow(0.5).encloses(names[i][1]):
			return "%s leaves the map" % names[i][0]
		if rings.any(func(r): return (names[i][1] as Rect2).intersects(r)):
			return "%s lies on a gate, the YOU mark or a beam" % names[i][0]
		if off_belts and float(names[i][2]) > 1.0:   # (placing allows a quarter px²)
			return "%s lies on a belt (%d of %d px²)" % [names[i][0], roundi(names[i][2]), roundi((names[i][1] as Rect2).get_area())]
		for j in i:
			if (names[i][1] as Rect2).intersects(names[j][1]):
				return "%s lies on %s" % [names[i][0], names[j][0]]
	for g in gates:
		if not names.any(func(n): return n[0] == g):
			return "gate %s has no name" % g
	return ""


# --- CI test: --galaxy-test ------------------------------------------------------
# Runs a scripted match headless: jump a ship, break a vault, steal the Core,
# deliver it, let the countdown run out, and check the win. Exits 0 or 1.
func run_galaxy_test() -> void:
	var fail := func(why: String):
		print("GALAXY TEST FAILED: ", why)
		get_tree().quit(1)
	await get_tree().create_timer(1.0).timeout
	if galaxy.system_count() < 3:
		return fail.call("only %d systems" % galaxy.system_count())
	var b0 := home_base(0)
	var b1 := home_base(1)
	if b0 == null or b1 == null or not has_vault(b0) or not has_vault(b1):
		return fail.call("bases or vaults missing")
	print("galaxy: %d systems, homes %s / %s" % [galaxy.system_count(), galaxy.system(galaxy.home_system(0)).name, galaxy.system(galaxy.home_system(1)).name])
	# 0) Jump arrivals never touch an asteroid (QA 2026-12-10: arrivals crashed).
	# Checked over many seeds' worth of arrival jitter at every gate.
	var blocked := 0
	for sy in galaxy.data.systems:
		for from in sy.links:
			var gate: Vector3 = galaxy.jump_point(sy.id, from)
			var inward: Vector3 = (sy.offset - gate).normalized()
			var side: Vector3 = inward.cross(Vector3.UP).normalized()
			for k in 20:
				var want: Vector3 = gate + inward * Galaxy.JUMP_ARRIVE_IN + side * randf_range(-120.0, 120.0)
				var p: Vector3 = galaxy._clear_arrival(want, inward, side, 12.0, sy.id)
				for rk in arena.rocks_near(p, sy.id):
					if p.distance_to(rk[0]) < rk[1] + 12.0:
						blocked += 1
	if blocked > 0:
		return fail.call("%d jump arrivals inside an asteroid" % blocked)
	print("galaxy: jump arrivals clear of rocks")
	# Bot/pirate routes never pass into a no-entry system (lone black holes).
	var holes := 0
	for a in galaxy.data.systems:
		holes += 1 if galaxy.no_entry(a.id) else 0
		for b in galaxy.data.systems:
			for hop in galaxy.route(a.id, b.id):
				if galaxy.no_entry(hop):
					return fail.call("route %s -> %s enters a lone black hole" % [a.name, b.name])
	print("galaxy: routes avoid %d no-entry systems" % holes)
	# A team-0 ship (not a spare).
	var ship = null
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team == 0 and not is_base(s) and not spares.has(id):
			ship = s
			break
	if ship == null:
		return fail.call("no team ship")
	var rad: String = await _radiation_check(ship)
	if rad != "":
		return fail.call(rad)
	# Guard (vision, 23 Dec): whoever is at a hull goes or stays with that ship,
	# by drive or wormhole, whoever's it is; anybody else goes with the ship
	# they came out of, within 600 m (the pilot's row promises it).
	var home: Array = [ship.global_transform, int(ship.system), ship.velocity]
	var other: int = galaxy.system(home[1]).links[0]
	var aft := 0
	for i in ship.types.size():
		if ship.cell_pos(i).z > ship.cell_pos(aft).z:
			aft = i
	var at_hull: Vector3 = ship.cell_pos(aft) + Vector3(0, 0, ship.sizes[aft].z * Unit.CELL * 0.5 + 1.5)
	# A second ship 400 m beside it, with somebody at work on its hull.
	var near = null
	for s in arena.ships.values():
		if s != ship and s.alive and not is_base(s):
			near = s
			break
	if near == null:
		return fail.call("no second ship for the jump rule")
	var near_home: Array = [near.global_transform, int(near.system), near.velocity]
	galaxy.place(near, home[1], ship.global_transform * Vector3(400, 0, 0))
	near.global_basis = ship.global_basis
	var tail := 0
	for i in near.types.size():
		if near.cell_pos(i).z > near.cell_pos(tail).z:
			tail = i
	var at_near: Vector3 = Vector3(400, 0, 0) + near.cell_pos(tail) + Vector3(0, 0, near.sizes[tail].z * Unit.CELL * 0.5 + 1.5)
	var mine: int = ship.ship_id
	var out_there := {9901: [Vector3(0, 0, 500), 0, true, "its own at 500 m", mine], 9902: [Vector3(0, 0, 700.0 + ship.radius), 0, false, "its own at 700 m", mine],
		9903: [Vector3(0, 0, 300), 1, false, "an enemy at 300 m", 0], 9904: [at_hull, 1, true, "an enemy at the hull", 0],
		9905: [at_near, 0, false, "its own, at work on another hull", mine], 9906: [Vector3(0, 0, 300), 0, false, "a teammate out of another ship", near.ship_id],
		9907: [Vector3(0, 0, 300), 0, true, "a teammate whose ship is gone", 0]}
	for way in ["drive", "wormhole"]:
		for p in out_there:
			arena.evas[p] = {"pos": ship.global_transform * (out_there[p][0] as Vector3), "vel": Vector3.ZERO, "want": Vector3.ZERO, "air": 60.0, "team": out_there[p][1], "sys": home[1], "from": out_there[p][4]}
		if way == "drive":
			if Economy.current:   # the guard's jump costs the ship nothing
				Economy.current.jumps_left[ship.ship_id] = int(Economy.current.jumps_left.get(ship.ship_id, 0)) + 1
			galaxy.on_jump(ship, other)
		else:
			ship.set_meta("worm", {"from": home[1], "to": other, "exit": galaxy.jump_point(other, home[1]) - galaxy.system(other).offset, "dir": Vector3.FORWARD, "speed": 40.0, "mouth": ship.global_position, "swap": 0.0})
			galaxy._step_transit(ship, 1.0)
		var said := ""
		if int(ship.system) != other:
			said = "the %s did not jump" % way
		for p in out_there:
			var e: Dictionary = arena.evas[p]
			var along: bool = int(e.sys) == other and (e.pos as Vector3).distance_to(ship.global_transform * (out_there[p][0] as Vector3)) < 1.0
			if said == "" and along != out_there[p][2]:
				said = "%s: %s %s" % [way, out_there[p][3], "came along" if along else "was left"]
			arena.evas.erase(p)
		galaxy.place(ship, home[1], home[0].origin)
		ship.global_basis = home[0].basis
		ship.velocity = home[2]
		if said != "" or way == "wormhole":
			galaxy.place(near, near_home[1], near_home[0].origin)
			near.global_basis = near_home[0].basis
			near.velocity = near_home[2]
		if said != "":
			return fail.call(said)
	# Guard (HUD, 23 Dec): a wreck is on a team's map while its sensors see it,
	# whoever owned it, never as a contact, and not remembered.
	for ws in arena.ships.values():
		if ws.team != 1 or is_base(ws) or not ws.alive:
			continue
		var was := [ws.system, ws.global_position, ship.global_position]
		ws.alive = false
		ws.wreck = 42.0
		for far in [false, true]:
			galaxy.place(ws, int(ship.system), ship.global_position + Vector3(0, 0, galaxy.sensor_range(ship) * (30.0 if far else 0.0) + 60.0))
			galaxy._update_contacts()
			if (ws.ship_id in galaxy.wrecks_seen[0]) == far or ws.ship_id in galaxy.contacts[0]:
				return fail.call("a wreck %s: on the map %s, a contact %s" % ["out of sight" if far else "60 m off", ws.ship_id in galaxy.wrecks_seen[0], ws.ship_id in galaxy.contacts[0]])
			var gl := Globe.new()   # the sensor globe shows the same wrecks
			gl.arena = arena
			gl._mine = ship
			var on_globe: bool = ws in gl.wrecks()
			gl.free()
			if on_globe == far:
				return fail.call("a wreck %s: on the globe %s" % ["out of sight" if far else "60 m off", on_globe])
		var gw = preload("res://scripts/galaxy/galaxy_hud.gd")
		if gw.wreck_words(ws) != "WRECK  42 s":
			return fail.call("a hot wreck's mark says '%s'" % gw.wreck_words(ws))
		var icon := Rect2(-9, -9, 18, 18)
		var q1: Vector2 = gw.wreck_spot(Vector2(4, 0), 80.0, [icon])
		var q2: Vector2 = gw.wreck_spot(Vector2(-4, 0), 50.0, [icon, gw.wreck_box(q1, 80.0, Vector2(4, 0))])
		if gw.wreck_box(q1, 80.0, Vector2(4, 0)).intersects(icon) or gw.wreck_box(q2, 50.0, Vector2(-4, 0)).intersects(icon) or gw.wreck_box(q1, 80.0, Vector2(4, 0)).intersects(gw.wreck_box(q2, 50.0, Vector2(-4, 0))):
			return fail.call("a wreck's mark lies under a ship's icon or another mark")
		var chip := Rect2(-17, -31, 34, 16)   # the YOU chip over the icon
		var q3: Vector2 = gw.wreck_spot(Vector2.ZERO, 50.0, [icon, chip, Rect2(20, -20, 90, 60), Rect2(-130, 14, 128, 60)])
		for k in 12:
			if chip.has_point(q3 * (k / 12.0)):
				return fail.call("a wreck's line crosses the YOU chip")
		ws.wreck = 0.0
		if gw.wreck_words(ws) != "WRECK":
			return fail.call("a safe wreck's mark says '%s'" % gw.wreck_words(ws))
		ws.wreck = -1.0
		ws.alive = true
		galaxy.place(ws, was[0], was[1])
		galaxy._update_contacts()
		print("galaxy: a wreck is marked while it is seen")
		break
	# Guard (vision 19 Dec): before team 0 leaves home, no card or map
	# names or marks another team's home; an enemy home's card reads like
	# any unvisited system ("not scouted" rows).
	var gh = preload("res://scripts/galaxy/galaxy_hud.gd").new()
	gh.arena = arena
	gh.galaxy = galaxy
	gh.rules = self
	for sy in galaxy.data.systems:
		if 0 in sy.homes or galaxy.visited(0, int(sy.id)):
			continue
		var txt := ""
		for l in gh.card_lines(int(sy.id), 0, true):
			txt += str(l[0]) + "\n"
		if "home" in txt.to_lower() and ("rough home" in txt or "(enemy home)" in txt or "Home:" in txt):
			gh.free()
			return fail.call("card names a home before a visit: %s" % sy.name)
		# A neutral system scouted by your home's help: the card counts the skulls
		# its map shows, nothing more (vision, 25 Dec). Homes stay unsaid.
		var stand: int = galaxy.nests_known(0, int(sy.id)).size() if galaxy.is_known(0, int(sy.id)) and sy.homes.is_empty() else 0
		var pirates := "Pirates: not scouted\n" if stand == 0 else "Pirates: %d nest%s, not visited\n" % [stand, "" if stand == 1 else "s"]
		if not pirates in txt or (not galaxy.is_known(0, int(sy.id)) and not "Traders: not scouted" in txt):
			gh.free()
			return fail.call("unvisited card shows traders/pirates: %s" % sy.name)
	# Guard (vision 19 Dec): a region's map word is its world word, and its
	# map label stands on a drawn cell of that region.
	for sy in galaxy.data.systems:
		for f in sy.features:
			if GalaxyGen.static_cloud(f) and PhenomenaArt.REGION_NAME.has(str(f.kind)):
				var a: Vector3 = gh._region_anchor(sy, str(f.kind), f.pos)
				var mk: Array = gh._cloud_mask(sy)
				var G: int = gh.CLOUD_MAP_GRID
				var R: float = GalaxyGen.radius_of(sy)
				var ix := clampi(int((a.x / (R * 1.1) + 1.0) * 0.5 * G), 0, G - 1)
				var iz := clampi(int((a.z / (R * 1.1) + 1.0) * 0.5 * G), 0, G - 1)
				if (mk[0] as PackedInt32Array)[iz * G + ix] != (mk[1] as Array).find(str(f.kind)):
					gh.free()
					return fail.call("map label of %s in %s is off its region" % [f.kind, sy.name])
	# Guard (vision 23 Dec): the YOU chip and the gate names never touch,
	# wherever you stand round a gate or an already placed name.
	if gh._font == null:
		gh._font = ThemeDB.fallback_font
	for k in 24:
		var you := Vector2(500, 400) + Vector2(cos(TAU * k / 24.0), sin(TAU * k / 24.0)) * (18.0 + 5.0 * (k % 5))
		gh._ml_used.clear()
		gh._ml_used.append(Rect2(you.x - 60.0, you.y - 30.0, 50.0, 15.0))   # a base's name, up left
		var fixed: Rect2 = gh._ml_used[0]
		var chip: Rect2 = gh._you_spot(you, 11.0, 25.0)
		var at: Vector2 = gh._ml_spot(Vector2(500, 400), 11.0, "> Oscorpe", 12, true)
		var nr: Rect2 = gh._ml_used[-1]
		if chip.intersects(nr) or chip.intersects(fixed) or at == Vector2.INF:
			gh.free()
			return fail.call("the map's YOU chip touches a name (%d)" % k)
	gh._ml_used.clear()
	print("map YOU chip ok")
	var sw := sweep_guard()
	if sw != "":
		gh.free()
		return fail.call(sw)
	# Guard (vision 23 Dec): on every system map no name lies on another, on a
	# gate or outside the map, and every gate is named close to its ring.
	add_child(gh)
	var known0 = galaxy.known.duplicate(true)
	for sy in galaxy.data.systems:
		galaxy.known[gh._my_team()][int(sy.id)] = 1
	var map_names := 0
	for sy in galaxy.data.systems:
		# Each map as it is; then the found case on it: a meteor field whose name
		# would lie on a gate (squeezed in there, it may end up on a belt).
		for by_gate in [false, true]:
			if by_gate and (sy.has("tangle") or sy.links.is_empty()):
				continue
			if by_gate:
				var Rm: float = GalaxyGen.radius_of(sy)
				sy.get_or_add("storms", []).append({"pos": sy.jumps[sy.links[0]] - Vector3(Rm * 0.22, 0, 0), "radius": Rm * 0.08})
			for vs: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080)]:
				gh.map_only = [vs, int(sy.id)]
				gh.queue_redraw()
				await get_tree().process_frame
				await get_tree().process_frame
				var log: Array = gh._ml_log
				map_names += log.size()
				var bad := map_name_faults(log, gh._ml_frame, sy.links.map(func(to): return "> %s" % galaxy.system(to).name), gh._ml_rings_at, not by_gate)
				if bad != "":
					galaxy.known = known0
					gh.queue_free()
					return fail.call("map of %s at %s: %s" % [sy.name, vs, bad])
			if by_gate:
				sy.storms.pop_back()
	# The jet map (vision 23 Dec): beside the hole, no name under the YOU mark
	# or across a jet, all the way round.
	var js: Dictionary = galaxy.data.systems[0]
	var was: String = js.type
	var jet_bad := ""
	for ty in ["microquasar", "pulsar"]:
		js.type = ty
		for k in 12:
			gh.map_only = [Vector2(1280, 720), int(js.id), Vector3(cos(TAU * k / 12.0), 0, sin(TAU * k / 12.0)) * GalaxyGen.radius_of(js) * 0.09]
			gh.queue_redraw()
			await get_tree().process_frame
			await get_tree().process_frame
			if gh._ml_beam_at.is_empty():
				jet_bad = "no beam drawn"
			elif jet_bad == "":
				jet_bad = map_name_faults(gh._ml_log, gh._ml_frame, [], gh._ml_rings_at + gh._ml_beam_at)
			if jet_bad != "":
				js.type = was
				galaxy.known = known0
				gh.queue_free()
				return fail.call("%s map, you at %d of 12: %s" % [ty, k, jet_bad])
	js.type = was
	galaxy.known = known0
	remove_child(gh)
	# A belt right of a mark: its name goes elsewhere.
	var cells := PackedInt32Array()
	cells.resize(gh.CLOUD_MAP_GRID * gh.CLOUD_MAP_GRID)
	cells.fill(-1)
	for iz in gh.CLOUD_MAP_GRID:
		for ix in range(4, gh.CLOUD_MAP_GRID):
			cells[iz * gh.CLOUD_MAP_GRID + ix] = 0
	gh._ml_used.clear()
	gh._ml_frame = Rect2()
	gh._ml_band = [cells, [0], Vector2(500, 200), 5.0]
	gh._ml_spot(Vector2(500, 400), 11.0, "METEOR FIELD", 12, true, true)
	if gh._on_belt(gh._ml_used[-1]) > 0.0 or gh._on_belt(Rect2(515, 400, 40, 12)) <= 0.0:
		gh.free()
		return fail.call("a map name lies on a belt with free room beside it")
	gh._ml_band.clear()
	if map_names < 20:
		gh.free()
		return fail.call("map names were not measured (%d)" % map_names)
	print("map names ok (%d)" % map_names)
	if PhenomenaArt.region_name("nebula_emission", "") != "GLOWING NEBULA" or PhenomenaArt.region_name("soot", "carbon_star") != "SOOT" or PhenomenaArt.region_name("dust", "wolf_rayet", true) != "STELLAR WIND" or not PhenomenaArt.WIND_LINE.begins_with("STELLAR WIND · "):
		gh.free()
		return fail.call("region names differ between map and world")
	gh.free()
	# Guard (clarity 19 Dec): past the plane's height the words say the
	# plane (not the rim) and which way back, and the plate line agrees.
	var hs: int = galaxy.ship_system(ship)
	var hsd: Dictionary = galaxy.system(hs)
	if not hsd.has("tangle"):
		var Rh: float = GalaxyGen.radius_of(hsd)
		ship.jump_note = ""
		for up in [1, -1]:
			galaxy.place(ship, hs, hsd.offset + Vector3(Rh * 0.3, up * Rh * Galaxy.PLANE_H * 1.4, 0))
			ShipSystems._step_edge(ship, arena)
			var want: String = ShipSystems.plane_note(up > 0)
			if ship.jump_note != want or not ("turn back %s" % ("down" if up > 0 else "up")) in want.to_lower():
				return fail.call("plane note wrong (%s): '%s'" % ["above" if up > 0 else "below", ship.jump_note])
			var pl: String = preload("res://scripts/clarity/body_warn.gd").plane_line(up)
			if not pl.begins_with("LEAVING THE PLANE") or not ("turn back %s" % ("down" if up > 0 else "up")) in pl:
				return fail.call("plane plate line wrong: " + pl)
		ship.jump_note = ""
		if ship.has_meta("edge_block"):
			ship.remove_meta("edge_block")
		print("plane words ok")
	# Guard (QA r18b, vision): the lock line never says a station might close
	# in, and still says it of a ship that can.
	var ph := preload("res://scripts/combat/pilot_hud.gd")
	var n_base := 0
	for id in arena.ships:
		var o = arena.ships[id]
		if o == ship or not o.alive:
			continue
		var hw: String = ph.hold_words(ship, o, 1.0e9)
		if o.design.get("base", false):
			n_base += 1
			if "closer" in hw:
				return fail.call("the lock line lets a station close in: '%s'" % hw)
	if n_base == 0 or ph.hold_words(ship, ship, 1.0e9) != "lets it come closer":
		return fail.call("lock line check: %d stations, own ship '%s'" % [n_base, ph.hold_words(ship, ship, 1.0e9)])
	print("lock line on stations ok (%d)" % n_base)
	# Guard (vision 19 Dec): world labels keep off the target/card windows.
	var keep_cards: Array[Rect2] = Clarity.card_windows
	Clarity.card_windows = [Rect2(900, 10, 380, 270)]
	var on_card: bool = galaxy._label_blocked(Rect2(1000, 180, 200, 20))
	Clarity.card_windows = keep_cards
	if not on_card:
		return fail.call("world labels may sit on the target window")
	# One arrow per thing: a pointer published is found by a second marker.
	Clarity.add_pointer(Vector3(10, 0, 0), Rect2(100, 100, 40, 40))
	if Clarity.pointer_at(Vector3(11, 0, 0)).size.x <= 0.0 or Clarity.pointer_at(Vector3(40, 0, 0)).size.x > 0.0:
		return fail.call("Clarity.pointer_at does not find the arrow already pointing there")
	# On a spacewalk the home ship's edge arrow gives way to YOUR HATCH (QA r16).
	var MK = preload("res://scripts/combat/markers.gd")
	if not MK.hatch_covers(true, 8.0, 10.0, true) or MK.hatch_covers(true, 8.0, 10.0, false):
		return fail.call("the home ship's edge arrow piles on YOUR HATCH")
	# A wreck's tag sits on the wreck and is placed by the declutter (QA r16).
	var wt: Label3D = preload("res://scripts/economy/econ_view.gd").wreck_tag(5.0)
	var wt_ok: bool = wt.is_in_group("world_labels") and wt.position.y <= 5.0 * 0.3
	wt.free()
	if not wt_ok:
		return fail.call("the WRECK tag floats off its wreck or skips the label declutter")
	# Floor arrows rise off a key row just under their spot (QA r16 breach).
	var keep_blocks: Array[Rect2] = Clarity.hud_blocks
	Clarity.hud_blocks = [Rect2(400, 500, 400, 26)]
	var lift: float = preload("res://scripts/interior/crew_overlay.gd").arrow_lift(Vector2(600, 520))
	Clarity.hud_blocks = keep_blocks
	if lift <= 0.0:
		return fail.call("a floor arrow may touch a key row (lift %s)" % lift)
	# ...and keep a gap: 2 px from a panel is still too close (QA r16).
	Clarity.card_windows = [Rect2(900, 10, 380, 270)]
	var near_card: bool = galaxy._label_blocked(Rect2(700, 100, 198, 20))
	Clarity.card_windows = keep_cards
	if not near_card:
		return fail.call("world labels may touch a panel's edge")
	# Guard (vision 19 Dec): compass letters give way to star discs and labels.
	var no_k: Array[Rect2] = []
	var disc: Array[Rect2] = [Rect2(600, 250, 100, 100)]
	if Galaxy.compass_clear(Rect2(640, 280, 12, 16), no_k, disc) or not Galaxy.compass_clear(Rect2(100, 100, 12, 16), no_k, disc):
		return fail.call("compass letters do not yield to a star disc")
	# ...also a giant's disc bigger than the screen, and as a circle: the
	# corner of its square is open sky (vision disc group: W on the giant).
	var giant: Array[Rect2] = [Rect2(1000, -1500, 3000, 3000)]
	if Galaxy.compass_clear(Rect2(1010, 270, 12, 16), no_k, giant) or not Galaxy.compass_clear(Rect2(1002, -1490, 4, 4), no_k, giant):
		return fail.call("star discs are not tested as circles of any size")
	# 1) Jump: park at a jump point and charge.
	var here: int = galaxy.ship_system(ship)
	var to: int = galaxy.system(here).links[0]
	for l in galaxy.system(here).links:
		if not galaxy.no_entry(l):
			to = l
			break
	# Guard (QA r15): on foot (or under the killcam replay) no space label
	# shows in 3D over the rooms, even one left visible earlier.
	var probe := Label3D.new()
	probe.text = "PROBE · test"
	galaxy._roots[galaxy.view_system].add_child(probe)
	for flag in ["walking", "replay_on"]:
		probe.visible = true
		if flag == "walking":
			Clarity.walking = true
		else:
			Clarity.replay_on = true
		galaxy._declutter_labels()
		Clarity.walking = false
		Clarity.replay_on = false
		if probe.visible:
			probe.queue_free()
			return fail.call("space label shown while " + flag)
	probe.queue_free()
	# Guard (QA r14): a stale "Fly to a jump point" note follows the ship's
	# real distance, and clears at the gate.
	galaxy.place(ship, here, galaxy.jump_point(here, to) + Vector3(0, 0, galaxy.JUMP_RANGE + 3000.0))
	ship.jump_note = "Fly to a jump point (nowhere, 999.9 km)"
	ShipSystems.refresh_jump_note(ship, arena)
	var nj0: Array = galaxy.nearest_jump(ship.global_position, here)
	if ship.jump_note != "Fly to a jump point (%s, %.1f km)" % [galaxy.system(nj0[0]).name, nj0[1] / 1000.0]:
		return fail.call("jump note not live: " + ship.jump_note)
	galaxy.place(ship, here, galaxy.jump_point(here, to) + Vector3(50, 0, 0))
	ShipSystems.refresh_jump_note(ship, arena)
	if ship.jump_note != "":
		return fail.call("jump note kept at the gate: " + ship.jump_note)
	ship.velocity = Vector3.ZERO
	var why: String = galaxy.jump_allowed(ship)
	if why != "":
		return fail.call("jump refused: " + why)
	# The bot pilot flies there: same path as any bot (presses the drive).
	_bot_state[ship.ship_id] = {"goal": "test", "dest": galaxy.to_world(to, Vector3.ZERO), "sys": to, "at": 1e9}
	for k in 30:
		await get_tree().create_timer(1.0).timeout
		if galaxy.ship_system(ship) == to:
			break
	if galaxy.ship_system(ship) != to:
		return fail.call("jump did not arrive (%s)" % ship.get("jump_note"))
	if not galaxy.is_known(0, to):
		return fail.call("arrival system not discovered")
	print("jump ok: now in %s" % galaxy.system(to).name)
	_bot_state.erase(ship.ship_id)
	# 2) Break team 1's vault: the Core drops.
	var vi := vault_index(b1)
	b1.damage_module(vi, 10000.0, 0.0, arena)
	await get_tree().create_timer(0.5).timeout
	if cores[1].state != "dropped":
		return fail.call("core not dropped after vault broke (%s)" % cores[1].state)
	# 3) Touch it: carried, and slowed.
	galaxy.place(ship, galaxy.home_system(1), cores[1].pos + Vector3(0, 0, ship.radius + 5.0))
	ship.velocity = Vector3.ZERO  # no leftover cruise speed ramming the base
	# Count physics ticks, not wall-clock time: a busy machine runs fewer
	# ticks in 0.5 s, and the pickup is checked on the tick.
	for k in 60:
		await get_tree().physics_frame
		if cores[1].state == "carried":
			break
	if cores[1].state != "carried" or cores[1].carrier != ship.ship_id:
		return fail.call("core not picked up (%s)" % cores[1].state)
	ship.cruise_state = 0   # hand flight: what a cruise leaves behind goes over some seconds
	ship.velocity = Vector3(200, 0, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	if ship.velocity.length() > carrier_speed(ship) + 0.5:
		return fail.call("carrier not slowed (%.1f > %.1f, cruise state %d, pulse %.2f, excess %.1f)" % [ship.velocity.length(), carrier_speed(ship), ship.cruise_state, float(ship.get_meta("pulse_t", 0.0)), ship._cruise_excess.length()])
	print("core carried, speed cap %.1f m/s (base %.1f)" % [carrier_speed(ship), base_speed(ship)])
	# Cruise held with an enemy near gives no more and no less than hand flight.
	ship.set_meta("foe_hit_t", Defs.game_time())
	ship.cruise = true
	var held: float = arena.cruise_mult(ship)
	ship.cruise = false
	var hand: float = arena.cruise_mult(ship)
	if not is_equal_approx(held, hand):
		return fail.call("a Core carrier's blocked cruise moves it at %.2f of its hand flight" % (held / hand))
	ship.set_meta("foe_hit_t", -100.0)
	# 4) Deliver to team 0's base: countdown, then the Core breaks.
	galaxy.place(ship, galaxy.ship_system(b0), b0.global_position + Vector3(0, 0, b0.radius + ship.radius + 40.0))
	ship.velocity = Vector3.ZERO
	await get_tree().create_timer(0.5).timeout
	if cores[1].state != "captured":
		return fail.call("core not captured (%s)" % cores[1].state)
	cores[1].countdown = 2.0
	await get_tree().create_timer(3.5).timeout
	if cores[1].state != "broken" or not out.has(1):
		return fail.call("core did not break / team 1 not out")
	if teams == 2 and winner != 0:
		return fail.call("winner is %d, expected 0" % winner)
	if teams > 2 and winner != -2:
		return fail.call("match ended with %d teams still in" % (teams - out.size()))
	# Vision must 1: pirates and haulers still travel between systems, through
	# the one jump switch, and arrive with the system id to match.
	# The lane first: later the bots are at the gate and the pirates stay to fight.
	var why_travel: String = await _npc_travel_check()
	if why_travel == "":
		why_travel = await _led_group_check()
	if why_travel != "":
		return fail.call(why_travel)
	# Vision must 2: every linked system shows in the sky where its gate points.
	for sy in galaxy.data.systems:
		var bs: Array = galaxy.sky_beacons(sy.id)
		if bs.size() != galaxy.data.systems.size() - 1:
			return fail.call("sky beacons: %d for %d other systems" % [bs.size(), galaxy.data.systems.size() - 1])
		for bc in bs:
			if sy.jumps.has(bc.sys) and rad_to_deg((bc.dir as Vector3).angle_to(galaxy.jump_point(sy.id, bc.sys) - sy.offset)) > 2.0:
				return fail.call("sky beacon for %s is off its gate" % bc.name)
	# A friend's first frames: the galaxy's data is still on its way. An error in
	# here ends the test by itself (ErrorStop).
	var whole: Dictionary = galaxy.data
	galaxy.data = {}
	ClearWay.clear()
	for i in 3000:   # the way is built a slice at a time
		ClearWay.update(arena, arena.ships.values()[0])
	galaxy.data = whole
	if ClearWay.active:
		return fail.call("CLEAR WAY leads somewhere before the galaxy is there")
	if Space.STACKED and not galaxy.stack_guesses.is_empty():
		return fail.call("space-local: callers still name a system by position: %s" % str(galaxy.stack_guesses.keys()))
	if not galaxy.system_mismatches.is_empty():
		return fail.call("space-local: ships moved past Galaxy.place(): %s" % str(galaxy.system_mismatches.keys()))
	print("space-local: derived systems %s (callers that must pass sys before stage B)" % str(arena.derived_systems))
	print("GALAXY TEST PASSED (%d teams): Core stolen, delivered, broke; %s at %.0f s" % [teams, "team 0 won" if winner == 0 else "match goes on", clock])
	get_tree().quit(0)


## A pirate group and a hauler are sent one lane over (from beside the
## gate, so the test stays short); each must arrive with ship.system set to
## the new system and never be seen out of step with it (system_mismatches).
## "" = pass.
## Guard (vision 23 Dec): a radiation belt drains a working shield. The
## recharge used to make good every point, so the bar stayed full.
func _radiation_check(near: Node) -> String:
	var sid: int = galaxy.ship_system(near)
	var sy: Dictionary = galaxy.system(sid)
	var at: Vector3 = near.global_position + Vector3(0, 400, 0)
	var s = arena.ships.get(arena.spawn_design(0, "Vanguard", at, 0.0, 0, {}, sid))
	if s == null:
		return "radiation: no test ship"
	for i in 60:   # generators up and full
		await get_tree().physics_frame
	for a in s.shield_arc_hp.size():
		s.shield_arc_hp[a] = s.arc_max(a)
	var full: float = s.shield_arc_hp[0]
	var belt := {"kind": "radiation_belt", "pos": s.global_position - sy.offset - Vector3(4000, 0, 0), "inner": 2000.0, "radius": 6000.0}
	sy.features.append(belt)
	await get_tree().create_timer(5.0).timeout
	var line: String = preload("res://scripts/clarity/body_warn.gd").rad_belt_line(s) if galaxy.phenomena.in_radiation_belt(sy, s.global_position - sy.offset) else ""
	sy.features.erase(belt)
	var left: float = s.shield_arc_hp[0]
	arena.ships.erase(s.ship_id)
	s.queue_free()
	if full <= 0.0 or full - left < Phenomena.BELT_SHIELD * 3.5:
		return "a radiation belt took %.0f of %.0f shield HP in 5 s" % [full - left, full]
	if not "% left" in line:
		return "no plate line inside a radiation belt ('%s')" % line
	print("galaxy: radiation belt drains a working shield (%.0f of %.0f HP in 5 s)" % [full - left, full])
	return ""


## A Mallet and its shuttles go for a ship 2 km off: they get there together.
## Alone: --led-group-test --offline --spectate --galaxy --seed=3.
func _led_group_check(verbose := false) -> String:
	var pir: Node = arena.get_node_or_null("Pirates")
	if pir == null:
		return ""
	var open: Array = galaxy.data.systems.filter(func(sy): return not galaxy.no_entry(sy.id) and not sy.has("tangle")).map(func(sy): return int(sy.id))
	if open.is_empty():
		return ""
	var sid: int = open[0]
	var at: Vector3 = galaxy.to_world(sid, Vector3(3500, 300, 0))
	var prey = arena.ships.get(arena.spawn_design(0, "Vanguard", at, 0.0, 0, {}, sid))
	prey.set_meta("bots_gone", true)
	prey.set_meta("coast", true)
	pir._led_in = [true]
	var t_end := 150.0
	var ids: Array = pir._spawn_group(sid, "roam", at + Vector3(0, 0, 2000), 3)
	# Somewhere with a straight way in: no cloud, star or rock to go round.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for k in 400 * open.size():   # some homes are cloud from rim to rim
		sid = open[k / 400]
		at = galaxy.to_world(sid, GalaxyGen._disc_point(rng, 1500.0, GalaxyGen.radius_of(galaxy.system(sid)) * 0.8))
		var from := at + Vector3(0, 0, 2000)
		galaxy.place(arena.ships[ids[0]], sid, from)
		if galaxy.way_round(arena.ships[ids[0]], at) == at and galaxy.safe_detour(from, at, 400.0, sid) == at and galaxy.nearest_jump(at, sid)[1] > 5000.0 \
				and arena.rocks_near(at, sid).is_empty() and arena.rocks_near(from, sid).is_empty() \
				and not galaxy._in_cloud_region(arena.ships[ids[0]]) and galaxy.phenomena.thrust_mult(arena.ships[ids[0]]) >= 1.0:
			break
	galaxy.place(prey, sid, at)
	prey.velocity = Vector3.ZERO
	for k in 3:
		galaxy.place(arena.ships[ids[k]], sid, at + Vector3(k * 60.0 - 60.0, 0, 2000))
		arena.ships[ids[k]].velocity = Vector3.ZERO
	var why := "a led pirate group never came near its prey"
	var dart = arena.ships[ids[1]]
	var ahead: Vector3 = arena.ships[ids[0]].global_position - Vector3(0, 0, 500)
	dart.global_position = ahead
	var waits := [pir.waits_for_leader(dart, at)]
	arena.ships[ids[2]].last_hit = Defs.game_time()
	waits.append(pir.waits_for_leader(dart, at))
	arena.ships[ids[2]].last_hit = -100.0
	galaxy.place(dart, sid, at + Vector3(0, 0, 2000))
	if waits != [true, false]:
		why = "a shuttle ahead of its Mallet waits, and waits when the group is shot at: %s" % [waits]
		t_end = 0.0
	var t0 := clock
	while clock - t0 < t_end and prey.alive:
		await get_tree().create_timer(0.25).timeout
		var d: Array = ids.map(func(id): return arena.ships[id].global_position.distance_to(prey.global_position) if arena.ships.has(id) else INF)
		if verbose and int((clock - t0) * 4.0) % 20 == 0:
			print("led group %.0f s: %s m, speeds %s" % [clock - t0, d.map(func(x): return int(x)), ids.map(func(id): return int(arena.ships[id].velocity.length()) if arena.ships.has(id) else -1)])
		if minf(d[1], d[2]) < 550.0:
			why = "" if d[0] < minf(d[1], d[2]) + 250.0 else "the shuttles of a Mallet left it %.0f m behind" % (d[0] - minf(d[1], d[2]))
			print("galaxy: a led pirate group arrives, its Mallet at %.0f m, the shuttles at %.0f and %.0f m, after %.0f s" % [d[0], d[1], d[2], clock - t0])
			break
	for id in ids + [prey.ship_id]:
		var s = arena.ships.get(id)
		if s:
			arena.ships.erase(id)
			pir._info.erase(id)
			s.queue_free()
	return why


func _npc_travel_check() -> String:
	var pir: Node = arena.get_node_or_null("Pirates")
	var sent := []   # [ship, to, what]
	if pir:
		# One group in four is led by a Mallet, no other has one.
		pir._led_in.clear()
		var led := range(40).map(func(_k): return pir.group_ships(3))
		for k in 10:
			if led.slice(k * 4, k * 4 + 4).filter(func(g): return g[0] == pir.LEADER).size() != 1:
				return "not one pirate group in four is led by a %s: %s" % [pir.LEADER, led.slice(k * 4, k * 4 + 4)]
		if led.any(func(g): return pir.LEADER in g.slice(1)):
			return "a pirate group with more than its leader's %s" % pir.LEADER
	if pir and pir.level() > 0:
		# No roaming group out yet (a quiet galaxy, e.g. Test Lab tangle):
		# spawn one so the lane is still checked.
		var roaming := false
		for id in pir._info:
			var sh = arena.ships.get(id)
			if sh and sh.alive and pir._info[id].get("mode", "") == "roam":
				roaming = true
				break
		if not roaming:
			for sy in galaxy.data.systems:
				if not galaxy.no_entry(sy.id) and not sy.links.filter(func(l): return not galaxy.no_entry(l)).is_empty():
					pir._spawn_group(sy.id, "roam", galaxy.to_world(sy.id, Vector3(2500, 0, 0)))
					break
			await get_tree().physics_frame
	if pir and not pir._groups.is_empty():
		for gid in pir._groups:
			var members := []
			for id in pir._info:
				var sh = arena.ships.get(id)
				if pir._info[id].get("group", 0) == gid and sh and sh.alive and pir._info[id].get("mode", "") == "roam":
					members.append(sh)
			if members.is_empty():
				continue
			var here: int = galaxy.ship_system(members[0])
			var to := -1
			for l in galaxy.system(here).links:
				if not galaxy.no_entry(l):
					to = l
					break
			if to < 0:
				continue
			var g: Dictionary = pir._groups[gid]
			g.sys = to
			g.goal = galaxy.to_world(to, Vector3(1500, 0, 0))
			g.next = clock + 9999.0
			var jp: Vector3 = galaxy.jump_point(here, to)
			var out: Vector3 = (jp - galaxy.system(here).offset).normalized()
			for k in members.size():
				galaxy.place(members[k], here, jp - out * 250.0 + out.cross(Vector3.UP) * (k * 50.0))
				members[k].velocity = Vector3.ZERO
				sent.append([members[k], to, "pirate " + members[k].display_name()])
			break
	if sent.is_empty():
		if pir == null or pir.level() <= 0:
			print("space-local: pirates off: pirate travel not checked")
		else:
			return "no roaming pirate group to send through a lane"
	var hl = arena.economy.haulers if arena.economy else null
	var hauled := false
	if hl and not hl.trips.is_empty():
		for id in hl.trips:
			var sh = arena.ships.get(id)
			if sh == null or not sh.alive:
				continue
			var here: int = galaxy.ship_system(sh)
			var links: Array = galaxy.system(here).links.filter(func(l): return not galaxy.no_entry(l))
			if links.is_empty():
				continue
			var to: int = links[0]
			hl.trips[id].sys = to
			hl.trips[id].to = -1
			hl.trips[id].dest = galaxy.to_world(to, Vector3(2000, 0, 0))
			var jp: Vector3 = galaxy.jump_point(here, to)
			var out: Vector3 = (jp - galaxy.system(here).offset).normalized()
			galaxy.place(sh, here, jp - out * 150.0)
			sh.velocity = Vector3.ZERO
			sent.append([sh, to, "hauler " + sh.display_name()])
			hauled = true
			break
	if not hauled:
		print("space-local: no hauler to send (economy off?): hauler travel not checked")
	var t0 := clock
	while clock - t0 < 180.0:  # tangle hollows make lanes slow (84 s seen)
		await get_tree().create_timer(1.0).timeout
		var left := 0
		for e in sent:
			if is_instance_valid(e[0]) and e[0].alive and galaxy.ship_system(e[0]) != e[1]:
				left += 1
		if left == 0:
			break
	for e in sent:
		if not is_instance_valid(e[0]) or not e[0].alive:
			continue   # shot on the way: no verdict on travel
		if galaxy.ship_system(e[0]) != e[1]:
			return "%s never reached system %d (still in %d)" % [e[2], e[1], galaxy.ship_system(e[0])]
	print("space-local: %d NPC ships crossed a lane (%s) in %.0f s" % [sent.size(), ", ".join(sent.map(func(e): return e[2])), clock - t0])
	return ""


## --wind-cross (variety, vision: a Wolf-Rayet shell must not be a locked
## door): my ship starts just outside the shell on a wall bearing (no gap),
## nose on the core, full forward thrust without cruise; logs its distance,
## inward speed and whether it is in the shell, then prints the crossing
## time (or STUCK after 240 s). --wind-out flies outward instead.
## --ring-cross (variety disc pattern): a ship cruising from outside the rock
## ring to the clear lane, straight through the boulders (--wind-gap: round
## to the nearest opening), time + hull lost. --wind-out: lane to outside.
func _ring_cross(sy: Dictionary, R: float, args: PackedStringArray) -> void:
	var ring: Dictionary = {}
	for f in sy.features:
		if BeltField.is_wall(f):
			ring = f
	var stand: bool = ring.get("stand", false)
	var rl: float = float(ring.inner) - 3000.0 if stand else float(sy.lane.ring) * R
	var out := "--wind-out" in args
	var via_gap := "--wind-gap" in args
	var cruise := not ("--wind-no-cruise" in args)
	var opens: Array = []
	if stand:
		for k in ring.arcs.size():
			var e: float = float(ring.arcs[k][0]) + float(ring.arcs[k][1])
			opens.append(wrapf(e + fposmod(float(ring.arcs[(k + 1) % ring.arcs.size()][0]) - e, TAU) * 0.5, -PI, PI))
	for sg in ([] if stand else sy.lane.gap_segs):
		if (sg[1] as Vector3).length() > rl * 1.05:
			opens.append(atan2((sg[1] as Vector3).z, (sg[1] as Vector3).x))
	opens.sort()
	var a: float = float(opens[0]) + fposmod(float(opens[1 % opens.size()]) - float(opens[0]), TAU) * 0.5
	var u := Vector3(cos(a), 0.0, sin(a))
	var g: float = opens[0]
	for gg in opens:
		if absf(angle_difference(a, float(gg))) < absf(angle_difference(a, g)):
			g = float(gg)
	var r_out: float = float(ring.radius) + 4000.0
	var wps: Array = []
	var r_arc := rl if out else r_out
	var n := int(ceil(absf(angle_difference(a, g)) / 0.12))
	if stand:
		rl = float(ring.inner) * 0.8   # a goal well inside, not pressed to the rock
	if via_gap:
		for k in range(1, n + 1):
			var b2 := a + angle_difference(a, g) * k / n
			wps.append(Vector3(cos(b2), 0, sin(b2)) * r_arc)
		var gu := Vector3(cos(g), 0, sin(g))
		wps.append(gu * (r_out if out else rl))
		if not out:
			for k in range(1, n + 1):   # along the lane back to the wall bearing
				var b3 := g + angle_difference(g, a) * k / n
				wps.append(Vector3(cos(b3), 0, sin(b3)) * rl)
	else:
		wps.append(u * (r_out if out else rl))
	var start: Vector3 = u * r_arc
	if stand and via_gap:
		# The points the pilot's CLEAR WAY arrow and the bots use.
		wps = GalaxyGen.clear_way(sy, start, u * rl)
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var s = arena.ships.get(me.get("ship", 0))
	var ctl = arena.get_node("Controller")
	var direct := false
	for x in args:
		if x.begins_with("--wind-design="):
			var id: int = arena.spawn_ship_at(0, x.trim_prefix("--wind-design="), {}, sy.offset + start, 0.0, int(sy.id))
			await get_tree().physics_frame
			await get_tree().physics_frame
			s = arena.ships.get(id)
			direct = true
	galaxy.place(s, sy.id, sy.offset + start)
	s.velocity = Vector3.ZERO
	s.look_at(sy.offset + (wps[0] as Vector3), Vector3.UP)
	var hp0: float = _hp_sum(s)
	print("RING %s %s ring %.0f-%.0f m (half height %.0f m), lane %.0f m, %s %s, ship %s, cruise %s" % [sy.name, sy.type, float(ring.inner), float(ring.radius), BeltField.half_h(ring), rl, "out" if out else "in", "via opening" if via_gap else "straight", s.design_name, str(cruise)])
	var t0 := clock
	var t_band := 0.0
	var next_log := 0.0
	var wi := 0
	while clock - t0 < 1800.0:
		if not is_instance_valid(s) or not s.alive:
			print("RING SHIP LOST after %.0f s (%.0f s in the ring): %s" % [clock - t0, t_band, str(s.get_meta("last_harm", "?")) if is_instance_valid(s) else "?"])
			get_tree().quit(0)
			return
		var loc: Vector3 = s.global_position - sy.offset
		var wp: Vector3 = wps[wi]
		var to: Vector3 = wp - loc
		to.y = 0.0
		var v: float = s.velocity.length()
		if wi < wps.size() - 1 and to.length() < (clampf(v * 2.0, 2500.0, 5000.0) if stand else maxf(2500.0, v * 2.0)):
			wi += 1
			continue
		var inp := {"pilot": 1, "lock": false, "heading": to.normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": cruise and (not stand or (-s.global_basis.z).dot(to.normalized()) > 0.6)}   # a pilot eases off in a sharp turn
		if direct:
			s.set_meta("dev_helm", inp)
		else:
			ctl.dev_input = inp
		await get_tree().physics_frame
		if (galaxy.belts and galaxy.belts.in_band(int(sy.id), loc)) or not Phenomena.burn_ring_at(sy, loc).is_empty():
			t_band += get_physics_process_delta_time()
		if clock - t0 >= next_log:
			next_log += 5.0 if stand else 20.0
			print("RING t %5.0f s  rho %7.0f m  speed %6.0f m/s  hull %.0f%%  wp %d/%d, nose %.2f way %.2f cruise %d energy %.0f %s" % [clock - t0, Vector2(loc.x, loc.z).length(), v, 100.0 * _hp_sum(s) / hp0, wi + 1, wps.size(), (-s.global_basis.z).dot(to.normalized()), s.velocity.normalized().dot(to.normalized()), s.cruise_state, float(s.get("energy")) if s.get("energy") != null else -1.0, s.jump_note])
		if wi == wps.size() - 1 and to.length() < 1500.0:
			var hp1: float = _hp_sum(s)
			print("RING DONE %s %s in %.0f s (%.0f s in the ring), hull lost %.0f%%, ship %s" % ["out" if out else "in", "via opening" if via_gap else "straight", clock - t0, t_band, 100.0 * (1.0 - hp1 / hp0), s.design_name])
			get_tree().quit(0)
			return
	print("RING END after 1800 s")
	get_tree().quit(1)


static func _hp_sum(s: Node) -> float:
	var t := 0.0
	for h in s.hp:
		t += maxf(float(h), 0.0)
	return t


func run_wind_cross() -> void:
	# Wolf-Rayet shell crossing times (vision): cruise held, straight through
	# the wall vs round to a gap. --wind-out = from inside to outside.
	# --wind-gap = the gap route. --wind-design=NAME = fly that preset.
	await get_tree().create_timer(6.0).timeout
	var args := OS.get_cmdline_user_args()
	var ring_mode := "--ring-cross" in args
	if "--belt-cross" in args:
		for x in galaxy.data.systems:
			for f in x.features:
				if f.get("stand", false):
					await _ring_cross(x, GalaxyGen.radius_of(x), args)
					return
		print("RING no standing belt")
		get_tree().quit(1)
		return
	var sy: Dictionary = {}
	for x in galaxy.data.systems:
		if x.homes.is_empty() and x.has("lane") and str(x.lane.get("shape", "")) == ("disc" if ring_mode else "shell"):
			sy = x
			break
	if sy.is_empty():
		print("WIND no shell system")
		get_tree().quit(1)
		return
	var R: float = GalaxyGen.radius_of(sy)
	var lo: float = float(sy.lane.band[0]) * R
	var hi: float = float(sy.lane.band[1]) * R
	if ring_mode:
		await _ring_cross(sy, R, args)
		return
	var out := "--wind-out" in args
	var via_gap := "--wind-gap" in args
	var cruise := not ("--wind-no-cruise" in args)
	# A wall bearing: halfway between the two first gaps.
	var g0: float = float(sy.lane.gaps[0])
	var g1: float = float(sy.lane.gaps[1])
	var a := g0 + wrapf(g1 - g0, 0.0, TAU) * 0.5
	var u := Vector3(cos(a), 0.0, sin(a))
	# Wall extent along this bearing.
	var w_out := 0.0
	var w_in := INF
	var rr := hi * 1.3
	while rr > lo * 0.6:
		var p := u * rr
		for f in sy.features:
			if f.get("shell", false) and CloudShape.inside(f, p - (f.pos as Vector3)):
				w_out = maxf(w_out, rr)
				w_in = minf(w_in, rr)
				break
		rr -= 50.0
	var r_out := w_out + 3000.0
	var r_in := w_in - 3000.0
	print("WIND wall along bearing: %.0f-%.0f m (%.1f km thick)" % [w_out, w_in, (w_out - w_in) / 1000.0])
	# Nearest gap bearing to the wall bearing.
	var g := g0
	for gg in sy.lane.gaps:
		if absf(angle_difference(a, float(gg))) < absf(angle_difference(a, g)):
			g = float(gg)
	var wps: Array = []   # waypoints (system-local)
	var r_arc := minf(r_in, lo * 0.85) if out else maxf(r_out, hi * 1.12)
	if via_gap:
		var n := int(ceil(absf(angle_difference(a, g)) / 0.12))
		for k in range(1, n + 1):
			var b2 := a + angle_difference(a, g) * k / n
			wps.append(Vector3(cos(b2), 0, sin(b2)) * r_arc)
		var gu := Vector3(cos(g), 0, sin(g))
		wps.append(gu * (r_out if out else r_in))
	else:
		wps.append(u * (r_out if out else r_in))
	var start: Vector3 = u * r_arc
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var s = arena.ships.get(me.get("ship", 0))
	var ctl = arena.get_node("Controller")
	var direct := false
	for x in args:
		if x.begins_with("--wind-design="):
			var id: int = arena.spawn_ship_at(0, x.trim_prefix("--wind-design="), {}, sy.offset + start, 0.0, int(sy.id))
			await get_tree().physics_frame
			await get_tree().physics_frame
			s = arena.ships.get(id)
			s.helm_manned = true
			s.crew_aboard = maxi(s.crew_aboard, 4)
			s.assign_control()
			direct = true
	galaxy.place(s, sy.id, sy.offset + start)
	s.velocity = Vector3.ZERO
	s.look_at(sy.offset + (wps[0] as Vector3), Vector3.UP)
	print("WIND %s %s band %.0f-%.0f m, %s %s, ship %s cells %d, cruise %s" % [sy.name, sy.type, lo, hi, "out" if out else "in", "via gap" if via_gap else "straight", s.design_name, s.total_cells, str(cruise)])
	var t0 := clock
	var t_in := -1.0
	var t_wall := 0.0
	var next_log := 0.0
	var wi := 0
	var path := 0.0
	var last: Vector3 = s.global_position
	while clock - t0 < 1800.0:
		if not is_instance_valid(s) or not s.alive:
			print("WIND SHIP LOST after %.0f s" % (clock - t0))
			get_tree().quit(1)
			return
		var loc: Vector3 = s.global_position - sy.offset
		var wp: Vector3 = wps[wi]
		var to: Vector3 = wp - loc
		to.y = 0.0
		var v: float = s.velocity.length()
		if wi < wps.size() - 1 and to.length() < maxf(2500.0, v * 2.0):
			wi += 1
			continue
		var head: Vector3 = to.normalized()
		var inp := {"pilot": 1, "lock": false, "heading": head, "move": Vector3(0, 0, -1), "volley": 0,
			"cruise": cruise and (-s.global_basis.z).dot(head) > 0.6}   # nobody holds Shift through a hard turn: held, the last bend into the gap ended in the wall one time in two (69 or 104 s)
		if direct:
			s.set_meta("dev_helm", inp)
		else:
			ctl.dev_input = inp
		await get_tree().physics_frame
		path += s.global_position.distance_to(last)
		last = s.global_position
		var inside := Phenomena.in_shell_wind(sy, loc)
		if inside:
			t_wall += get_physics_process_delta_time()
		if clock - t0 >= next_log:
			next_log += 20.0
			var rho := Vector2(loc.x, loc.z).length()
			print("WIND t %5.0f s  rho %7.0f m  speed %6.0f m/s  in wall %s  wp %d/%d  acc %.2f manned %s pilot %s" % [clock - t0, rho, v, str(inside), wi + 1, wps.size(), float(s.fwd_accel), str(s.helm_manned), str(s.get("pilot_id"))])
		if wi == wps.size() - 1 and to.length() < 1500.0:
			print("WIND DONE %s %s in %.0f s (%.0f s in the wall, path %.1f km) ship %s" % ["out" if out else "in", "via gap" if via_gap else "straight", clock - t0, t_wall, path / 1000.0, s.design_name])
			get_tree().quit(0)
			return
	print("WIND END after 1800 s")
	get_tree().quit(1)

## --dust-guard (QA R17 guard, vision): a new player holds Shift from the
## home Outpost straight at every home gate. Cruise must never kill them
## (dust ahead drops it to under grit speed). Prints DUST lines; exit 1 on a
## death or when a gate is not reached. --dust-guard-hand = no cruise, fly
## by hand at full thrust through the dust (grit must build, not kill fast).
func run_dust_guard() -> void:
	await get_tree().create_timer(6.0).timeout
	var args := OS.get_cmdline_user_args()
	var hand := "--dust-guard-hand" in args
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var s = arena.ships.get(me.get("ship", 0))
	var ctl = arena.get_node("Controller")
	if s == null:
		print("DUST no ship")
		get_tree().quit(1)
		return
	# --dust-ship=NAME: the same legs in a big ship (cruise floor, QA R18).
	var heavy := false
	for x in args:
		if x.begins_with("--dust-ship="):
			var hn: String = x.trim_prefix("--dust-ship=")
			s = arena.ships.get(arena.spawn_ship_at(0, hn, with_jump_drive(DesignLib.get_design(hn)), s.global_position + Vector3(0, 400, 0), 0.0, galaxy.ship_system(s)))
			s.set_meta("test_helm", {})
			heavy = true
	var legs: Array = []   # [system, Outpost local, gate id] for every home team
	for sy0 in galaxy.data.systems:
		for tm in sy0.get("outposts", {}):
			for to0 in sy0.get("links", []):
				if sy0.jumps.has(to0):
					legs.append([sy0, sy0.outposts[tm], to0])
		if "--dust-guard-all" in args:
			# Gate to gate in every system too (arrival spot to the next gate).
			var ls: Array = sy0.get("links", []).filter(func(x): return sy0.jumps.has(x))
			for i in ls.size():
				for j in ls.size():
					if i != j:
						var ga: Vector3 = sy0.jumps[ls[i]]
						legs.append([sy0, ga - ga.normalized() * 850.0, ls[j]])
	var fails := _clear_way_outposts(s)
	var shot_done := false
	var way_done := false
	for leg in legs:
		var sy: Dictionary = leg[0]
		var hs: int = int(sy.id)
		var op: Vector3 = leg[1]
		var to = leg[2]
		var gp: Vector3 = sy.jumps[to]
		var start: Vector3 = op + (gp - op).normalized() * 600.0
		start.y = op.y
		# Undock spot clear of the home field's rocks (a placed ship inside a
		# rock is the tool's fault, not the cruise's).
		for k in 40:
			var hit := false
			for r in arena.rocks_near(sy.offset + start, hs):
				if (r[0] as Vector3).distance_to(sy.offset + start) < float(r[1]) + 250.0:
					hit = true
					break
			if not hit:
				break
			start += (gp - start).normalized() * 150.0
		galaxy.place(s, hs, sy.offset + start)
		s.velocity = Vector3.ZERO
		s.cruise_state = 0
		s.cruise = false
		s.look_at(sy.offset + gp, Vector3.UP)
		await get_tree().physics_frame
		var hp0 := 0.0
		for h in s.hp:
			hp0 += h
		var dust_line := 0.0
		var near_dust := false
		var steps := 96
		var side: Vector3 = (gp - start).cross(Vector3.UP).normalized() * 2000.0
		for k in steps:
			var q: Vector3 = start.lerp(gp, (k + 0.5) / steps)
			if Phenomena.grit_at(sy, q, clock):
				dust_line += 1.0 / steps
				near_dust = true
			elif not near_dust and (Phenomena.grit_at(sy, q + side, clock) or Phenomena.grit_at(sy, q - side, clock)):
				near_dust = true
		if not near_dust and not ("--dust-guard-fly-all" in args):
			# No dust within 2 km of the line: nothing for this guard to test.
			print("DUST %s seed %d gate %s: CLEAR line (no dust within 2 km), not flown" % [sy.name, int(galaxy.data.seed), str(to)])
			continue
		if hand and dust_line <= 0.0:
			continue
		var shot_near := false
		for x in args:
			shot_near = shot_near or (x.begins_with("--dust-guard-shot=") and not shot_done)
		if hand or shot_near:
			# Start 1.5 km (hand) / 9 km (still) before the first dust on the line.
			var dd := (gp - start).normalized()
			var x := 0.0
			while x < start.distance_to(gp) and not Phenomena.grit_at(sy, start + dd * x, clock):
				x += 200.0
			start += dd * maxf(x - (1500.0 if hand else 5000.0), 0.0)
			galaxy.place(s, hs, sy.offset + start)
			s.velocity = Vector3.ZERO
			s.look_at(sy.offset + gp, Vector3.UP)
			if shot_near:
				# Still (slow software render): arrive already cruising.
				s.cruise_state = 2
				s.cruise = true
				s.velocity = dd * 1200.0
		print("DUST leg %s gate %s from %s (wall %d ms)" % [sy.name, str(to), str(start.round()), Time.get_ticks_msec()])
		var t0 := clock
		var t_dust := 0.0
		var stops := 0
		var top_in := 0.0
		var ok := false
		var lost := false
		var last_brake := false
		var t_stop := -1.0
		var held := false
		while clock - t0 < (900.0 if not hand else 240.0):
			if not is_instance_valid(s) or not s.alive:
				lost = true
				break
			var loc: Vector3 = s.global_position - sy.offset
			var to_g: Vector3 = gp - loc
			if to_g.length() < 3000.0:
				ok = true
				break
			var inp := {"pilot": 1, "lock": false, "heading": to_g.normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": not hand}
			ctl.dev_input = inp
			if heavy:
				s.set_meta("test_helm", inp)
			await get_tree().physics_frame
			# (clarity: only after a real dust stop; at < 60 m/s right after
			# the start it caught a plain cruise cool-down, no dust seen.)
			if shot_near and not shot_done and stops > 0 and s.velocity.length() < 60.0 and clock - t0 > 1.0:
				# Still: the cruise has dropped out in front of the dust.
				shot_done = true
				for w in 10:
					ctl.dev_input = inp
					await get_tree().physics_frame
				await RenderingServer.frame_post_draw
				for x in args:
					if x.begins_with("--dust-guard-shot="):
						get_viewport().get_texture().get_image().save_png(x.trim_prefix("--dust-guard-shot="))
						print("DUST still saved")
						# Clarity: the stop's reason is on the SHIFT row.
						var sw0: String = preload("res://scripts/combat/pilot_hud.gd").shift_words
						print("DUST still SHIFT row: '%s'" % sw0)
				break
			var b: bool = s.has_meta("dust_brake")
			if b and not last_brake:
				stops += 1
				if stops == 1:
					# Clarity guard: at the stop the SHIFT row names the dust.
					var dwd: String = preload("res://scripts/combat/pilot_hud.gd").dust_words(s, Phenomena.grit_at(sy, s.global_position - sy.offset, clock))
					print("DUST LINE GUARD %s: '%s'" % ["PASS" if "dust" in dwd else "FAIL", dwd])
					if not way_done and not hand:
						way_done = true
						if not await _clear_way_guard(s, sy, hs, ctl):
							fails += 1
						if "--clear-way-only" in args:
							print("DUST DONE fails %d (CLEAR WAY only)" % fails)
							get_tree().quit(1 if fails > 0 else 0)
							return
						held = true   # held at the dust; the flight ends with that check
						break
				if t_stop < 0.0:
					t_stop = clock
					for x in args:
						if x.begins_with("--dust-guard-shot=") and not shot_done:
							# Still of the stop (vision: one still with the fix).
							shot_done = true
							for w in 25:
								ctl.dev_input = inp
								await get_tree().physics_frame
							await RenderingServer.frame_post_draw
							get_viewport().get_texture().get_image().save_png(x.trim_prefix("--dust-guard-shot="))
							print("DUST still saved")
							# Clarity: the stop's reason is on the SHIFT row.
							var sw: String = preload("res://scripts/combat/pilot_hud.gd").shift_words
							print("DUST still SHIFT row: '%s'" % sw)
			last_brake = b
			if not hand and ((t_stop >= 0.0 and clock - t_stop > 45.0) or (t_dust > 60.0 and s.velocity.length() < Phenomena.GRIT_SPEED)):
				held = true   # cruise held at the dust edge, ship alive: the guard's point
				break
			if Phenomena.grit_at(sy, s.global_position - sy.offset, clock):
				t_dust += get_physics_process_delta_time()
				top_in = maxf(top_in, s.velocity.length())
				if hand and int(t_dust * 60.0) % 300 == 0:
					var hpn := 0.0
					for h in s.hp:
						hpn += h
					print("DUST hand %.0f s in dust, %.0f m/s, hull %d%%, grit build %.1f s" % [t_dust, s.velocity.length(), roundi(hpn / maxf(hp0, 1.0) * 100.0), float(s.get_meta("grit_t", 0.0))])
		var hp1 := 0.0
		if is_instance_valid(s):
			for h in s.hp:
				hp1 += h
		var res := "LOST" if lost else ("OK" if ok else ("HELD by dust, alive" if held else "STUCK"))
		print("DUST %s seed %d %s gate %s: %s in %.0f s, dust on line %d%%, %.0f s in dust (top %.0f m/s), cruise stops %d, hull %d%%" % [sy.name, int(galaxy.data.seed), "hand" if hand else "cruise", str(to), res, clock - t0, roundi(dust_line * 100.0), t_dust, top_in, stops, roundi(hp1 / maxf(hp0, 1.0) * 100.0)])
		if lost:   # the guard's one rule: Shift alone never kills (a stop short of the gate is fine)
			fails += 1
			if lost:
				print("DUST death cause: %s" % str(s.get_meta("last_harm", "?")) if is_instance_valid(s) else "DUST death")
				break
		# Fresh hull for the next gate (the guard measures one leg at a time).
		if is_instance_valid(s):
			for i in s.hp.size():
				s.hp[i] = s.max_hp[i] if "max_hp" in s else s.hp[i]
	print("DUST DONE fails %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


## CLEAR WAY for a raid (QA R19): stopped on the way from a gate to an
## Outpost, with no objective up, the way must lead to that Outpost. It used
## to know gates only and led "out", 140 km back. Returns how many failed.
func _clear_way_outposts(s: Node) -> int:
	var fails := 0
	var was: Transform3D = s.global_transform
	var vel: Vector3 = s.velocity
	var sys: int = s.system
	for b in arena.ships.values():
		if not b.alive or not is_base(b):
			continue
		var sid: int = galaxy.ship_system(b)
		var sy: Dictionary = galaxy.system(sid)
		for to in sy.get("links", []):
			if not sy.jumps.has(to):
				continue
			var gate: Vector3 = sy.jumps[to] + sy.offset
			for f in [0.1, 0.5]:
				s.system = sid
				s.global_position = gate.lerp(b.global_position, f)
				s.look_at(b.global_position)
				s.velocity = Vector3.ZERO
				var d0: float = s.global_position.distance_to(b.global_position)
				while not ClearWay.build(galaxy, sid, sy, clock, 200.0):
					pass
				ClearWay.clear()
				ClearWay.shot = "dust"
				ClearWay.update(arena, s, null, true)
				ClearWay.shot = ""
				var left: float = (((ClearWay.path.back() if ClearWay.active else gate) - b.global_position) * Vector3(1, 0, 1)).length()
				var ok: bool = ClearWay.active and ClearWay.goal_kind != "out" and left < minf(1000.0, d0)
				print("CLEAR WAY to an Outpost in %s, %.0f km off: goal %s, ends %.1f km from it%s" % [sy.name, d0 / 1000.0, ClearWay.goal_kind, left / 1000.0, "" if ok else "  FAIL"])
				fails += 0 if ok else 1
				ClearWay.clear()
				# Out of a belt: the arrow may lead on, but the status line no
				# longer says the belt slows you (it stayed up for 48 s).
				if Phenomena.grit_at(sy, s.global_position - sy.offset, clock) or galaxy.belts.in_disc_ring(sid, s.global_position - sy.offset) or not galaxy.belts.stand_at(sid, s.global_position - sy.offset).is_empty():
					continue
				ClearWay.shot = "belt"
				for _k in 4000:   # whether going round is quicker is reckoned a slice at a time
					ClearWay.update(arena, s, null, true)
					if ClearWay.active or ClearWay.no_way:
						break
				ClearWay.shot = ""
				var said: String = ClearWay.crawl_line()
				var led: bool = ClearWay.active   # an arrow only where round it is quicker (vision, 29 Dec)
				ClearWay._seen_in -= 2.0
				ClearWay.update(arena, s, null, true)
				if said == "" or ClearWay.active != led or ClearWay.crawl_line() != "" or ClearWay.plate().contains("out of"):
					print("CLEAR WAY out of a belt: '%s' in it, then '%s' with '%s'  FAIL" % [said, ClearWay.crawl_line(), ClearWay.plate()])
					fails += 1
				ClearWay.clear()
	s.system = sys
	s.global_transform = was
	s.velocity = vel
	return fails


## CLEAR WAY at a real dust stop: the arrow is up, it stands on a spot free
## of grit, its plate names the region the stop line names, and flying where
## it points (cruise key held, like a new player) gets the ship cruising.
func _clear_way_guard(s: Node, sy: Dictionary, hs: int, ctl: Node) -> bool:
	var note: String = s.jump_note
	# Headless builds no HUD, so the guard steps the arrow itself there.
	var bare := DisplayServer.get_name() == "headless"
	# Its grid is built a few ms per frame: under load here (4 flights at
	# once) 200 frames were not enough and the stop had let go by then.
	while not ClearWay.build(galaxy, int(sy.id), sy, clock, 200.0):
		pass
	for w in 200:
		await get_tree().physics_frame
		await get_tree().process_frame
		if bare:
			ClearWay.update(arena, s, _hud)
		if ClearWay.active:
			break
	if not ClearWay.active:
		print("CLEAR WAY GUARD FAIL: no arrow at the stop ('%s'), me %s, fight %s, why %s" % [note, ctl.my(), ShipSystems.in_fight(s, arena), ClearWay.why(galaxy, s)])
		return false
	var word: String = ClearWay.NAME.get(ClearWay.kind, "?")
	var free: bool = not Phenomena.grit_at(sy, ClearWay.point - sy.offset, clock)
	var same: bool = note.contains(word) and ClearWay.plate().contains(word)
	var through := ClearWay.share_blocked(galaxy)   # first try: a straight line, 60 % dust
	var first: float = ClearWay.point.distance_to(s.global_position)
	print("CLEAR WAY plate '%s', goal %s, point %.1f km off, %d route points, %.0f%% of the way in a region" % [ClearWay.plate(), ClearWay.goal_kind, first / 1000.0, ClearWay.path.size(), through * 100.0])
	var t0 := clock
	var cruised := 0.0
	var from: Vector3 = s.global_position
	var aim: Vector3 = ClearWay.point
	var target: Vector3 = ClearWay.goal
	var hull0: float = maxf(Array(s.hp).reduce(func(x, y): return x + y, 0.0), 1.0)
	# The whole way with --clear-way-only; 60 s of it in the many-seed guard.
	var full := "--clear-way-only" in OS.get_cmdline_user_args()
	var hp_was: PackedFloat32Array = s.hp.duplicate()   # a nova on the way is not the route's fault: healed as it flies
	var best := 0.0        # longest cruise, s
	var nova := false
	var again := -1.0      # when the cruise had run 5 s
	var plate0 := ClearWay.plate()
	var grit := 0.0
	var stops := 0
	var was := true
	var there := false
	while clock - t0 < (900.0 if full else 60.0) and is_instance_valid(s) and s.alive:
		if bare:
			ClearWay.update(arena, s, _hud)
		s.hp = hp_was.duplicate()
		if ClearWay.active:
			aim = ClearWay.point
		elif s.global_position.distance_to(aim) < 1500.0:
			aim = target   # round the corner: the player looks for the goal again
		ctl.dev_input = {"pilot": 1, "lock": false, "heading": (aim - s.global_position).normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": true}
		await get_tree().physics_frame
		cruised = cruised + get_physics_process_delta_time() if s.cruise_state == 2 else 0.0
		best = maxf(best, cruised)
		if again < 0.0 and cruised >= 5.0:
			again = clock - t0
		if s.has_meta("dust_brake") and not was:
			stops += 1
		was = s.has_meta("dust_brake")
		if Phenomena.grit_at(sy, s.global_position - sy.offset, clock):
			grit += get_physics_process_delta_time()
		if "--clear-way-only" in OS.get_cmdline_user_args() and Engine.get_physics_frames() % 1800 == 0:
			print("CLEAR WAY .. %.0f s, %.0f m/s, cruise %d, aim %.1f km, goal %.1f km, up %s, at %.2f R, hull %d%%, shadow '%s' harm '%s'" % [clock - t0, s.velocity.length(), s.cruise_state, s.global_position.distance_to(aim) / 1000.0, s.global_position.distance_to(target) / 1000.0, ClearWay.active, (s.global_position - sy.offset).length() / GalaxyGen.radius_of(sy), roundi(100.0 * Array(s.hp).reduce(func(x, y): return x + y, 0.0) / hull0), galaxy.phenomena.shadow_why(s.global_position, hs), str(s.get_meta("last_harm", ""))])
		if s.global_position.distance_to(target) < 3000.0:
			there = true
			break
	cruised = best
	if is_instance_valid(s) and not s.alive:
		# The star's own nova kills in one hit wherever you fly: not the route.
		var harm := str(s.get_meta("last_harm", "?"))
		nova = harm.contains("flare")
		print("CLEAR WAY ship lost: %s" % harm)
	print("CLEAR WAY flown: %s after %.0f s, %.0f s in grit, %d more stops, %.1f km left" % ["there" if there else ("on the way" if not full else "NOT there"), clock - t0, grit, stops, s.global_position.distance_to(target) / 1000.0 if is_instance_valid(s) else -1.0])
	var ok: bool = free and same and cruised >= 5.0 and through < 0.02 and (there or not full or nova) and grit < 1.0
	print("CLEAR WAY GUARD %s: point free %s, plate '%s' and stop '%s' name '%s' %s, cruising again after %.0f s, %.1f km flown" % ["PASS" if ok else "FAIL", free, plate0, note, word, same, again, s.global_position.distance_to(from) / 1000.0 if is_instance_valid(s) else 0.0])
	return ok


## Guard (vision 23 Dec): a sweeping beam is announced before it kills. At ten
## places in the swept path the warning names the moment the rule's own beam
## arrives, a ship that then turns and flies out the way the arrow points is not
## touched, and one flying across is warned too. "" = fine.
func sweep_guard() -> String:
	var ahead_max := 0.0
	for e in [[30.0, 1.0], [45.0, 3.0], [12.0, 20.0]]:   # radius, push m/s^2
		var rad: float = e[0]
		var acc: float = e[1]
		for t in ["microquasar", "pulsar"]:
			var sy: Dictionary = {"id": 2, "type": t, "size": 1.0, "offset": Vector3.ZERO, "features": [], "planets": [], "links": [], "jumps": {}}
			var R := GalaxyGen.radius_of(sy)
			for n in 10:
				var clk := 37.0 * n
				var d := R * (0.1 + 0.08 * n)
				var edge: float = Phenomena.JET_RADIUS + rad if t == "microquasar" else Phenomena.pulsar_half(d).y
				var off := edge * lerpf(-0.9, 0.9, n / 9.0)
				var p: Vector3
				if t == "microquasar":
					p = PhenomenaArt.jet_dir_at(sy, 11.0 * n + 5.0, d / R, n % 2) * d
					p += (SweepWarn.jet_look(sy, n % 2, p, clk, edge)[2] as Vector3) * off
				else:
					p = Vector3(cos(n * 1.7) * d, off, sin(n * 1.7) * d)
				var on := func(q: Vector3, c: float) -> bool:   # the rule itself
					if t == "pulsar":
						return Phenomena.in_pulsar_beam(q, c)
					for k in 2:
						var jd := PhenomenaArt.jet_dir_at(sy, c, q.length() / R, k)
						if q.dot(jd) > 0.0 and (q - jd * q.dot(jd)).length() < Phenomena.JET_RADIUS + rad:
							return true
					return false
				var dt := 0.01
				var real := 0.0
				while real < 160.0 and not on.call(p, clk + real):
					real += dt
				var h := SweepWarn.next_hit(sy, p, Vector3.ZERO, rad, clk, 160.0)
				if h.is_empty() or absf(float(h.eta) - real) > 1.0:
					return "sweep warning: %s at %.0f km comes in %.1f s, warned for %s" % [t, d / 1000.0, real, h.get("eta", "never")]
				var ahead := SweepWarn.ahead_for(edge, acc)
				ahead_max = maxf(ahead_max, ahead)
				if t == "pulsar" and edge > 300.0:
					continue   # far out only a cruise gets over it in time
				if real < ahead:
					continue   # already closer than the warning when the test starts
				# Reads it, turns, flies out; the beam must miss.
				var t0 := real - ahead
				var way: Vector3 = (h.out as Vector3) * (1.0 if float(h.off) >= 0.0 else -1.0)
				var u := 0.0
				while u < ahead + 3.0:   # (turn rate 1 rad/s)
					var fl := maxf(u - SweepWarn.REACT * 0.8 - SweepWarn.TURN - 0.5, 0.0)
					var vt := Defs.PILOT_SPEED_FRAC * acc / Defs.DAMPING
					var up := minf(fl, vt / acc)
					var q := p + way * (0.5 * acc * up * up + vt * (fl - up))
					if on.call(q, clk + t0 + u):
						return "sweep warning: %s at %.0f km still hits a ship (%.0f m/s2) that follows the arrow for %.0f s" % [t, d / 1000.0, acc, ahead]
					u += 0.02
				# Flying into the path so that both arrive together.
				var v := way.cross(Vector3.UP).normalized() * 30.0 + way * 40.0
				var h2 := SweepWarn.next_hit(sy, p - v * real, v, rad, clk, real + 5.0)
				if h2.is_empty() or absf(float(h2.eta) - real) > 2.0:
					return "sweep warning: %s misses a ship flying into the path (%.1f s, warned %s)" % [t, real, h2.get("eta", "never")]
	print("sweep warning ok (up to %.0f s ahead)" % ahead_max)
	return ""


## --sweep-guard (with --system-types=common,microquasar,common): real flights
## under the real rule. Ships stand still in the jet's swept path, nose along
## it. One that stays is destroyed (the test bites); one whose pilot reads the
## arrow for 3 s and then flies where it points lives. Exit 1 on a fault.
func run_sweep_guard() -> void:
	await get_tree().create_timer(4.0).timeout
	var sy := {}
	for x in galaxy.data.systems:
		if x.type == "microquasar":
			sy = x
	var fails := 0 if not sy.is_empty() else 1
	if not sy.is_empty():
		var R := GalaxyGen.radius_of(sy)
		# (--sweep-auto: only the bot and cruise flights)
		for c in [] if "--sweep-auto" in OS.get_cmdline_user_args() else [["Dart", 0.3, false], ["Dart", 0.12, true], ["Dart", 0.6, true], ["Vanguard", 0.12, true], ["Vanguard", 0.5, true], ["Citadel", 0.3, true], ["Lighthouse", 0.3, true], ["Lighthouse", 0.7, true]]:
			var id: int = arena.spawn_ship_at(0, c[0], {}, sy.offset + Vector3(0, 0, R * 0.7), 0.0, int(sy.id))
			await get_tree().create_timer(0.3).timeout
			var s = arena.ships[id]
			s.set_meta("test_helm", {"pilot": 1, "lock": false, "volley": 0, "heading": Vector3.FORWARD, "move": Vector3.ZERO})   # no bot captain
			var pw: Array = SweepWarn.power(s)
			var ahead := SweepWarn.ahead_for(Phenomena.JET_RADIUS + s.radius, pw[0], pw[1])
			var arrive := clock + ahead + 3.0
			var d: float = R * float(c[1])
			var at: Vector3 = PhenomenaArt.jet_dir_at(sy, arrive, d / R, 0) * d
			galaxy.place(s, int(sy.id), sy.offset + at)
			s.look_at(sy.offset + at * 2.0, Vector3.UP)
			s.velocity = Vector3.ZERO
			SweepWarn.clear()
			var warned := -1.0
			var hold: Vector3 = -s.global_basis.z
			var aim := hold
			while clock < arrive + 6.0 and is_instance_valid(s) and s.alive:
				SweepWarn.update(galaxy, s)
				if SweepWarn.active and warned < 0.0:
					warned = arrive - clock
				if warned < 0.0:   # it keeps its place until then: near the hole the pull carried it out of the path, and rightly nobody warned it
					s.global_position = sy.offset + at
					s.velocity = Vector3.ZERO
				var go: bool = c[2] and warned > 0.0 and arrive - clock < warned - 3.0
				if go and SweepWarn.active:
					aim = (SweepWarn.point - s.global_position).normalized()
				s.set_meta("test_helm", {"pilot": 1, "lock": false, "volley": 0, "heading": aim if go else hold, "move": Vector3(0, 0, -1) if go else Vector3.ZERO})
				if "--sweep-trace" in OS.get_cmdline_user_args() and Engine.get_physics_frames() % 120 == 0:
					var lk := SweepWarn.jet_look(sy, 0, s.global_position - sy.offset, clock, Phenomena.JET_RADIUS + s.radius)
					print("SWEEP .. %s T-%.1f v %.1f (%s) moved %.0f off %.0f wait %.1f active %s eta %.1f side %.0f nose.aim %.2f piloted %s" % [c[0], arrive - clock, s.velocity.length(), s.velocity.snapped(Vector3.ONE * 0.1), s.global_position.distance_to(sy.offset + at), lk[0], lk[1], SweepWarn.active, SweepWarn.eta, SweepWarn._side, (-s.global_basis.z).dot(aim), s.helm_manned])
				await get_tree().physics_frame
			var lives: bool = is_instance_valid(s) and s.alive
			var off: float = SweepWarn.jet_look(sy, 0, s.global_position - sy.offset, clock, 0.0)[0] if lives else 0.0
			var ok: bool = lives == bool(c[2]) and warned >= ahead - 1.5
			if not ok:
				fails += 1
			print("SWEEP GUARD %s: %s at %.0f km, %s, warned %.0f s ahead (needs %.0f), %s, %.0f m off the path" % ["ok" if ok else "FAIL", c[0], d / 1000.0, "follows the arrow" if c[2] else "stays", warned, SweepWarn.time_out(Phenomena.JET_RADIUS + s.radius, pw[0], pw[1]) if is_instance_valid(s) else 0.0, "alive" if lives else "destroyed", absf(off)])
			if lives:
				galaxy.place(s, int(sy.id), sy.offset + Vector3(0, 0, R * 0.8))
		# All at once: they fly in different places and do not mind each other.
		var got: Array = []
		var flights: Array = [_sweep_bot.bind(sy, "Lighthouse", 0.5, got), _sweep_bot.bind(sy, "Vanguard", 0.12, got),
				_sweep_cruise.bind(sy, "Dart", 0.4, got), _sweep_cruise.bind(sy, "Vanguard", 0.25, got)]
		for a in OS.get_cmdline_user_args():   # --sweep-only=0..3: one of them (they run side by side in CI)
			if a.begins_with("--sweep-only="):
				flights = [flights[int(a.trim_prefix("--sweep-only="))]]
		for f in flights:
			f.call()
		while got.size() < flights.size():
			await get_tree().physics_frame
		fails += got.count(false)
	print("SWEEP GUARD %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	get_tree().quit(0 if fails == 0 else 1)


## --shade-guard (with --system-types=T,T,T, T a flare, nova or eruption star):
## real flights under the real rule. A ship lies still on a route or in the
## rock ring, a blast is announced; the pilot reads for 3 s and then flies
## where SHADE points, cruise held while it is far. Whoever is shown the arrow
## must be in the shade in time with a whole hull; the others get words only.
func run_shade_guard() -> void:
	await get_tree().create_timer(6.0).timeout
	var ph = galaxy.phenomena
	var sy := {}
	var kind := ""
	for x in galaxy.data.systems:
		for e in [["flares", "flare"], ["novae", "nova"], ["lbv", "lbv"]]:
			if sy.is_empty() and x.homes.is_empty() and e[0] in SystemTypes.T[x.type].effects:
				sy = x
				kind = e[1]
	var fails := 0
	var shown := 0
	var starts: Array = []
	if not sy.is_empty():
		var path: Array = []
		var to: Vector3 = sy.get("station", sy.jumps[sy.links[-1]])
		GalaxyGen.route_len(sy, sy.jumps[sy.links[0]], to, true, -1.0, 1500.0, path)
		for k in 4:
			starts.append(path[int((k + 0.5) / 4.0 * (path.size() - 1))])
		for f in sy.features:
			if f.kind == "belt" and starts.size() < 6:
				var an: float = float(f.arcs[0][0]) + float(f.arcs[0][1]) * 0.5
				for k in [0.15, 0.5]:
					starts.append(Vector3(cos(an), 0, sin(an)) * lerpf(float(f.inner), float(f.radius), k))
		for p in sy.planets.slice(0, 2):   # beside a world, on its sunny side
			var pp: Vector3 = GalaxyGen.planet_pos(p, ph.clock())
			starts.append(pp - pp.normalized() * (float(p[1]) * 1.6 + 1500.0))
	if "--shade-quick" in OS.get_cmdline_user_args():   # CI: one start on the route, one beside a world
		starts = [starts[0], starts[-1]] if starts.size() > 2 else starts
	var key := "%d:%s" % [int(sy.get("id", -1)), kind]
	for n in starts.size():
		for name in ["Dart", "Vanguard"]:
			ph._events[key] = {"next": INF, "warned": false}
			ph._alerts.erase(int(sy.id))
			var id: int = arena.spawn_ship_at(0, name, {}, sy.offset + (starts[n] as Vector3), 0.0, int(sy.id))
			await get_tree().create_timer(0.3).timeout
			var s = arena.ships[id]
			s.set_meta("test_helm", {"pilot": 1, "lock": false, "volley": 0, "move": Vector3.ZERO})
			galaxy.place(s, int(sy.id), sy.offset + (starts[n] as Vector3))
			s.velocity = Vector3.ZERO
			await get_tree().create_timer(0.5).timeout
			var hp0 := 0.0
			for h in s.hp:
				hp0 += maxf(h, 0.0)
			ph._events[key] = {"next": clock + 60.0, "warned": false}
			var hit := clock + 60.0
			var first := ""
			var est := INF
			var there := -1.0
			var lost := -1.0
			var words := ""
			var m0 := 0.0
			var us := 0
			while clock < hit - 0.1 and is_instance_valid(s) and s.alive:
				var u0 := Time.get_ticks_usec()
				ShadeWay.update(galaxy, s)
				us = maxi(us, Time.get_ticks_usec() - u0)
				var t := clock - (hit - 60.0)
				if ShadeWay.active and first == "" and t > 1.0:
					first = "arrow" if ShadeWay.arrow else ("safe" if ShadeWay.safe else "none")
					est = ShadeWay.need
					words = ShadeWay.line()
					m0 = ShadeWay.way_m
				if first == "arrow" and not ShadeWay.arrow and lost < 0.0 and there < 0.0:
					lost = t
				if ShadeWay.safe and there < 0.0:
					there = t
				var inp := {"pilot": 1, "lock": false, "volley": 0, "move": Vector3.ZERO}
				if t > ShadeWay.REACT and ShadeWay.arrow and not ShadeWay.safe:
					var to: Vector3 = ShadeWay.point - s.global_position
					var last: bool = ShadeWay.point.distance_to(ShadeWay.goal) < 1.0
					var v: float = s.velocity.length()
					var go: bool = not last or v < sqrt(2.0 * maxf(s.fwd_accel, 5.0) * 0.6 * to.length())
					if to.length() > 25.0:
						inp["heading"] = to.normalized()
						inp.move = Vector3(0, 0, -1.0 if go else 0.0)
						inp["cruise"] = (not last and to.length() > 300.0) or to.length() > ShadeWay.HAND_M + v * 1.3
				s.set_meta("test_helm", inp)
				if "--shade-trace" in OS.get_cmdline_user_args() and Engine.get_physics_frames() % 240 == 0:
					print("SHADE .. T-%.0f pt-goal %.0f goal-c %.0f v %.0f way %.0f need %.0f arrow %s safe %s cruise %s '%s'" % [hit - clock, ShadeWay.point.distance_to(ShadeWay.goal), (ShadeWay.goal - sy.offset).distance_to(ShadeWay._c), s.velocity.length(), ShadeWay.way_m, ShadeWay.need, ShadeWay.arrow, ShadeWay.safe, s.cruise_state, s.jump_note])
				await get_tree().physics_frame
			var lives: bool = is_instance_valid(s) and s.alive
			var end_safe: bool = lives and ph.in_shadow(sy, s)
			await get_tree().create_timer(1.0).timeout
			var hp1 := 0.0
			if is_instance_valid(s):
				for h in s.hp:
					hp1 += maxf(h, 0.0)
			var ok: bool = first != "" and lives
			if first == "arrow":
				shown += 1
				ok = ok and end_safe and hp1 > hp0 * 0.9
			elif first == "none":
				ok = ok and "no shade near" in words
			if not ok:
				fails += 1
			print("SHADE GUARD %s: %s %d at %.0f km: %s, %.1f km, needs %.0f s, there after %.0f s, lost %.0f, in shade at the hit %s, hull %.0f%%, %.1f ms at most, '%s'" % ["ok" if ok else "FAIL", name, n, (starts[n] as Vector3).length() / 1000.0, first, m0 / 1000.0, est, there, lost, end_safe, 100.0 * hp1 / hp0, us / 1000.0, words])
			if is_instance_valid(s):
				galaxy.place(s, int(sy.id), sy.offset + Vector3(0, -GalaxyGen.radius_of(sy), 0))
	if shown == 0:
		fails += 1
	print("SHADE GUARD %s, %d arrows" % ["PASS" if fails == 0 else "FAIL (%d)" % fails, shown])
	get_tree().quit(0 if fails == 0 else 1)


## A ship the bots fly, left in the jet's swept path, gets out by itself.
func _sweep_bot(sy: Dictionary, design: String, share: float, got: Array) -> void:
	var R := GalaxyGen.radius_of(sy)
	var id: int = arena.spawn_ship_at(0, design, {}, sy.offset + Vector3(0, 0, R * 0.7), 0.0, int(sy.id))
	await get_tree().create_timer(0.3).timeout
	var s = arena.ships[id]
	var pw: Array = SweepWarn.power(s)
	var arrive := clock + SweepWarn.ahead_for(Phenomena.JET_RADIUS + s.radius, pw[0], pw[1]) + 3.0
	var at: Vector3 = PhenomenaArt.jet_dir_at(sy, arrive, share, 0) * R * share
	galaxy.place(s, int(sy.id), sy.offset + at)
	s.look_at(sy.offset + at * 2.0, Vector3.UP)
	s.velocity = Vector3.ZERO
	while clock < arrive + 6.0 and is_instance_valid(s) and s.alive:
		await get_tree().physics_frame
	var lives: bool = is_instance_valid(s) and s.alive
	var want: bool = not "--sweep-no-steer" in OS.get_cmdline_user_args()
	print("SWEEP GUARD [%.0f s] %s: bot %s at %.0f km, %s, moved %.0f m" % [clock, "ok" if lives == want else "FAIL", design, R * share / 1000.0, "alive" if lives else "destroyed", s.global_position.distance_to(sy.offset + at) if lives else 0.0])
	if lives:
		galaxy.place(s, int(sy.id), sy.offset + Vector3(0, 0, R * 0.8))
	got.append(lives == want)


## A pilot in cruise, in the plane, on a straight course that meets the jet in
## 8 s: cruise steers clear of the beam and its hot sheath.
func _sweep_cruise(sy: Dictionary, design: String, share: float, got: Array) -> void:
	var R := GalaxyGen.radius_of(sy)
	var id: int = arena.spawn_ship_at(0, design, {}, sy.offset + Vector3(0, 0, R * 0.7), 0.0, int(sy.id))
	await get_tree().create_timer(0.3).timeout
	var s = arena.ships[id]
	s.set_meta("test_helm", {"pilot": 1, "lock": false, "volley": 0, "heading": Vector3.FORWARD, "move": Vector3.ZERO})
	# When a jet next lies near the plane, where ships travel.
	var arrive := clock + 9.0
	var flat := INF
	for k in 300:
		var y := absf(PhenomenaArt.jet_dir_at(sy, clock + 9.0 + k * 0.5, share, 0).y)
		if y < flat - 0.001:
			flat = y
			arrive = clock + 9.0 + k * 0.5
		if flat < 0.12:
			break
	while clock < arrive - 8.0:
		await get_tree().physics_frame
	var meet: Vector3 = PhenomenaArt.jet_dir_at(sy, arrive, share, 0) * R * share
	var dir := Vector3(-meet.z, 0, meet.x).normalized()
	if absf(SweepWarn.jet_look(sy, 0, meet - dir * 24000.0, clock, 0.0)[1]) < 8.0:
		dir = -dir   # come from ahead of the beam, not from behind it
	galaxy.place(s, int(sy.id), sy.offset + meet - dir * 24000.0)
	s.look_at(sy.offset + meet, Vector3.UP)
	s.cruise_state = 2
	s.velocity = dir * 3000.0
	var due := SweepWarn.next_hit(sy, s.global_position - sy.offset, s.velocity, s.radius, clock, 12.0)
	var close := INF
	var steered := false
	while clock < arrive + 4.0 and is_instance_valid(s) and s.alive:
		s.set_meta("test_helm", {"pilot": 1, "lock": false, "volley": 0, "heading": dir, "move": Vector3(0, 0, -1), "cruise": true})
		var local: Vector3 = s.global_position - sy.offset
		var jd: Vector3 = PhenomenaArt.jet_dir_at(sy, clock, local.length() / R, 0)
		if local.dot(jd) > 0.0:
			close = minf(close, (local - jd * local.dot(jd)).length())
		steered = steered or "jet's path" in str(s.jump_note)
		await get_tree().physics_frame
	var lives: bool = is_instance_valid(s) and s.alive
	var ok: bool = lives and not due.is_empty() and steered and close >= Phenomena.JET_RADIUS * Phenomena.JET_SHEATH
	print("SWEEP GUARD %s: %s in cruise, %.0f degrees off the plane, course meets the jet in %s s, %s, %s, never nearer than %.0f m" % ["ok" if ok else "FAIL", design, rad_to_deg(flat), "%.1f" % due.eta if not due.is_empty() else "no", "steers clear" if steered else "flies on", "alive" if lives else "destroyed", close])
	if lives:
		galaxy.place(s, int(sy.id), sy.offset + Vector3(0, 0, R * 0.8))
	got.append(ok)


## --shot-sweep=SECONDS[,sheath][,fight][,ship=NAME]: your ship in a sweeping beam's path, that many
## seconds before it arrives (jet: microquasar, else the pulsar); the beam
## keeps coming, the stills are take_galaxy_shots's.
func _shot_sweep(what: String) -> void:
	var secs := float(what.get_slice(",", 0))
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var s = arena.ships.get(me.get("ship", 0))
	if s == null:
		return
	for o in what.split(","):
		if o.begins_with("ship="):   # another ship under you (the starter has no shields)
			var nid: int = arena.spawn_ship_at(s.team, o.trim_prefix("ship="), {}, s.global_position + Vector3(0, 300, 0), 0.0, int(s.system))
			await get_tree().create_timer(0.5).timeout
			s = arena.ships[nid]
			me["ship"] = nid
			me["seat"] = "helm"
	for sy in galaxy.data.systems:
		if not str(sy.type) in ["microquasar", "pulsar"]:
			continue
		var R := GalaxyGen.radius_of(sy)
		var jet: bool = sy.type == "microquasar"
		var fr := 0.12 if jet else 0.2
		var arrive := clock + 5.0 + secs   # the still is taken 5 s from now
		var spot: Vector3 = PhenomenaArt.jet_dir_at(sy, arrive, fr, 0) * R * fr if jet else Vector3(cos(TAU * fmod(arrive / Phenomena.PULSAR_PERIOD, 1.0)), 0, sin(TAU * fmod(arrive / Phenomena.PULSAR_PERIOD, 1.0))) * R * fr
		if "sheath" in what:
			spot += (SweepWarn.jet_look(sy, 0, spot, clock, 0.0)[2] as Vector3) * 250.0
		galaxy.place(s, int(sy.id), sy.offset + spot)
		# Nose along the path's edge, so the beam comes in from the side.
		s.look_at(sy.offset + spot * (0.2 if not "away" in what.split(",") else 2.0), Vector3.UP)
		s.velocity = Vector3.ZERO
		s.set_meta("shot_hold", s.global_position)
		if _hud:
			_hud.shot_sys = int(sy.id)
		if "fight" in what.split(","):
			# Level with you, so both ships stand in the picture.
			s.look_at(s.global_position + s.global_basis.x, Vector3.UP)
			var foe: int = arena.spawn_ship_at(1, "Vanguard", {}, s.global_position - s.global_basis.z * 260.0 + s.global_basis.x * 30.0, 0.0, int(sy.id))
			await get_tree().create_timer(0.3).timeout
			arena.ships[foe].set_meta("shot_hold", arena.ships[foe].global_position)
			arena.ships[foe].look_at(s.global_position, Vector3.UP)
			s.target_id = foe
			s.target_module = 0
			arena.controller._lock_on = true
			_shot_foe_fires(arena.ships[foe], s)
		await get_tree().create_timer(5.0).timeout
		print("[shot] sweep in %s (%s): '%s' in %.1f s, line '%s', push %s, alive %s" % [sy.name, sy.type, SweepWarn.plate() if SweepWarn.active else "MISSING", SweepWarn.eta, SweepWarn.line(), SweepWarn.power(s), s.alive])
		return
	print("[shot] sweep: no microquasar or pulsar in this galaxy")


## --shot-shade=CASE[,turn][,fight][,due=S][,ship=NAME]: a blast announced at
## the first flare, nova or eruption star that is no home. CASE: planet (the
## shade behind a world), rock, in (you hide already), none (nothing in
## reach). "turn" looks away from the shade, "fight" puts a locked foe ahead,
## "fire" makes it shoot at you.
func _shot_shade(what: String) -> void:
	var opts := what.split(",")
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var s = arena.ships.get(me.get("ship", 0))
	var left := 42.0
	for o in opts:
		if o.begins_with("due="):
			left = float(o.trim_prefix("due="))
		if o.begins_with("ship=") and s != null:
			var nid: int = arena.spawn_ship_at(s.team, o.trim_prefix("ship="), {}, s.global_position + Vector3(0, 300, 0), 0.0, int(s.system))
			await get_tree().create_timer(0.5).timeout
			s = arena.ships[nid]
			me["ship"] = nid
			me["seat"] = "helm"
	if s != null and arena.economy:
		arena.economy.jumps_left[s.ship_id] = 2   # fuel aboard: "jump out" is true
	var ph = galaxy.phenomena
	for sy in galaxy.data.systems:
		var kind := ""
		for e in [["flares", "flare"], ["novae", "nova"], ["lbv", "lbv"]]:
			if e[0] in SystemTypes.T[sy.type].effects:
				kind = e[1]
		if kind == "" or not sy.homes.is_empty() or s == null:
			continue
		var R := GalaxyGen.radius_of(sy)
		var best := Vector3.ZERO
		var score := -INF
		var goal := Vector3.ZERO
		for n in 48:
			var a := TAU * n / 12.0
			var at: Vector3 = Vector3(cos(a), 0.0, sin(a)) * R * [0.45, 0.6, 0.75, 0.9][n / 12]
			if galaxy.phenomena.shadow_why(sy.offset + at, int(sy.id)) != "" or Phenomena.grit_at(sy, at, clock):
				continue
			galaxy.place(s, int(sy.id), sy.offset + at)
			var sh: Array = ph.shelter_for(sy, s, ShadeWay.NEAR_M, opts[0] != "rock")
			if sh.is_empty() or (opts[0] in ["planet", "rock"] and (sh[2] == "rock") != (opts[0] == "rock")):
				continue
			var d: float = sh[1]
			var v: float = d if opts[0] == "none" else -absf(d - (8000.0 if opts[0] == "planet" else 900.0))
			if v > score:
				score = v
				best = at
				goal = sh[0]
		if score == -INF:
			continue
		if opts[0] == "in":
			best = goal
		if "fight" in opts:   # no cruise in a fight: lit, just beside a small world's shadow
			var worlds: Array = sy.planets.duplicate()
			worlds.sort_custom(func(m: Array, n: Array) -> bool: return float(m[1]) < float(n[1]))
			for k in worlds.size() * 4:
				var w: Array = worlds[k / 4]
				var pc: Vector3 = GalaxyGen.planet_pos(w, clock)
				var side := pc.cross(Vector3.UP).normalized().rotated(pc.normalized(), k % 4 * PI / 2.0)
				goal = pc + pc.normalized() * (float(w[1]) * 1.3 + 500.0)
				best = goal + side * (float(w[1]) * 1.4 + 350.0)
				galaxy.place(s, int(sy.id), sy.offset + best)
				if not ph.in_shadow(sy, s):
					break
		galaxy.place(s, int(sy.id), sy.offset + best)
		var look: Vector3 = goal if opts[0] in ["planet", "rock"] else Vector3.ZERO
		s.look_at(sy.offset + (best * 2.0 - look if "turn" in opts else look) + Vector3(0, 1, 0), Vector3.UP)
		s.velocity = Vector3.ZERO
		s.set_meta("shot_hold", s.global_position)
		if _hud:
			_hud.shot_sys = int(sy.id)
		if "fight" in opts:
			var foe: int = arena.spawn_ship_at(1, "Vanguard" if "--shot-film" in OS.get_cmdline_user_args() else "Ranger", {}, s.global_position - s.global_basis.z * 220.0 + s.global_basis.x * 30.0, 0.0, int(sy.id))
			await get_tree().create_timer(0.3).timeout
			arena.ships[foe].set_meta("shot_hold", arena.ships[foe].global_position)
			arena.ships[foe].look_at(s.global_position, Vector3.UP)
			s.target_id = foe
			s.target_module = 0
			arena.controller._lock_on = true
			if "fire" in opts:
				_shot_foe_fires(arena.ships[foe], s)
		ph._events["%d:%s" % [int(sy.id), kind]] = {"next": clock + 60.0, "warned": false}
		await get_tree().create_timer(maxf(60.0 - left, 0.0)).timeout
		print("[shot] shade in %s (%s): line '%s', arrow %s '%s' needs %.0f s, alive %s" % [sy.name, sy.type, ShadeWay.line(), ShadeWay.arrow, ShadeWay.plate(), ShadeWay.need, s.alive])
		return
	print("[shot] shade: no such place in this galaxy")


func _shot_foe_fires(foe: Node, at: Node) -> void:
	var n := 1
	while is_instance_valid(foe) and is_instance_valid(at) and foe.alive and at.alive:
		foe.target_id = at.ship_id
		foe.target_module = 0
		foe.set_meta("test_helm", {"pilot": 1, "lock": true, "volley": n, "move": Vector3.ZERO})
		foe.inputs["gun1"] = {"aim": (at.global_position - foe.global_position).normalized(), "volley": n}
		n += 1
		await get_tree().create_timer(0.2).timeout


## --shot-place=TYPE,OUT[,UP]: your ship in the first system of that type, OUT of
## its radius from the star (UP: at that share of the plane's height limit),
## nose past the star (stills of the plate lines).
func _shot_place(what: String) -> void:
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var s = arena.ships.get(me.get("ship", 0))
	for sy in galaxy.data.systems:
		if s == null or str(sy.type) != what.get_slice(",", 0):
			continue
		var spot := Vector3(0.94, 0.12, 0.32).normalized() * GalaxyGen.radius_of(sy) * float(what.get_slice(",", 1))
		if what.get_slice_count(",") > 2:
			spot.y = GalaxyGen.radius_of(sy) * Galaxy.PLANE_H * float(what.get_slice(",", 2))
		galaxy.place(s, int(sy.id), sy.offset + spot)
		s.look_at(sy.offset + (Vector3(0, spot.length() * 0.2, 0) if what.get_slice_count(",") < 3 else spot * Vector3(0, 1, 0)), Vector3.UP)
		s.velocity = Vector3.ZERO
		s.set_meta("shot_hold", s.global_position)
		if _hud:
			_hud.shot_sys = int(sy.id)
		await get_tree().create_timer(3.0).timeout
		print("[shot] place in %s (%s), alive %s" % [sy.name, sy.type, s.alive])
		return
	print("[shot] place: no %s in this galaxy" % what)


## --shot-clear-way=dust|ring|disc|wind[,out][,turn]: the CLEAR WAY arrow at
## a region of that kind (clarity stills): nose on a gate behind it, or with
## "out" where no gate lies ahead, with "caught" inside a closed dust ring;
## "turn" looks away so the edge arrow shows.
func _shot_clear_way(what: String) -> void:
	var opts := what.split(",")
	var k: String = opts[0]
	var out := "out" in opts
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var s = arena.ships.get(me.get("ship", 0))
	if s == null:
		return
	for sy in galaxy.data.systems:
		var sid: int = int(sy.id)
		var R := GalaxyGen.radius_of(sy)
		var spot := Vector3.INF
		var aim := Vector3.ZERO
		for ring in [0.75, 0.6, 0.45, 0.3, 0.2]:
			for i in 48:
				var p: Vector3 = Vector3(cos(TAU * i / 48.0), 0, sin(TAU * i / 48.0)) * R * float(ring)
				var inside: bool = ClearWay.blocked(galaxy, k, sy, sid, p, clock)
				if inside == (k == "dust"):
					continue   # stopped in front of dust; crawling inside the others
				var aims: Array = []
				if out:
					for j in 16:
						aims.append(p + Vector3(cos(TAU * j / 16.0), 0, sin(TAU * j / 16.0)) * R * 0.5)
				else:
					for to in sy.get("links", []):
						if sy.jumps.has(to):
							aims.append(sy.jumps[to])
				for q: Vector3 in aims:
					var d: Vector3 = (q - p) * Vector3(1, 0, 1)
					if d.length() < R * 0.25:
						continue
					d = d.normalized()
					if k == "dust" and (not ClearWay.blocked(galaxy, k, sy, sid, p + d * 1800.0, clock) or not ClearWay.blocked(galaxy, k, sy, sid, p + d * 4000.0, clock)):
						continue
					if out:
						var gate := false
						for to in sy.get("links", []):
							if sy.jumps.has(to) and d.dot((((sy.jumps[to] as Vector3) - p) * Vector3(1, 0, 1)).normalized()) > ClearWay.GATE_COS - 0.05:
								gate = true
						if gate:
							continue
					if k == "nebula":   # with an arrow, or ("stay") where straight on is as quick
						while not ClearWay.build(galaxy, sid, sy, clock, 50.0):
							pass
						if ClearWay.leads(galaxy, sid, sy, ClearWay.way(galaxy, sid, sy, p, Vector3(q.x, 0, q.z), clock)) == ("stay" in opts):
							continue
					spot = p
					aim = p + d * 10000.0
					break
				if spot != Vector3.INF:
					break
			if spot != Vector3.INF:
				break
		if "caught" in opts:   # inside a closed dust ring, flown over its rim
			while not ClearWay.build(galaxy, sid, sy, clock, 50.0):
				pass
			spot = Vector3.INF
			for i: int in ClearWay._shut:
				var c: Vector3 = ClearWay._at_cell(sy, Vector2i(i % ClearWay.N, i / ClearWay.N)) + Vector3(0, -2450, 0)
				var home: Vector3 = (sy.outposts.values()[0] if not sy.outposts.is_empty() else Vector3.ZERO)
				var to: Vector3 = ((home - c) * Vector3(1, 0, 1)).normalized()
				if ClearWay.blocked(galaxy, k, sy, sid, c + to * 1800.0, clock) and not ClearWay.blocked(galaxy, k, sy, sid, c, clock):
					spot = c
					aim = c + to * 10000.0
					break
		if spot == Vector3.INF:
			continue
		if "turn" in opts:
			aim = spot + (aim - spot).rotated(Vector3.UP, PI * 0.8)
		galaxy.place(s, sid, sy.offset + spot)
		s.look_at(sy.offset + aim, Vector3.UP)
		s.velocity = Vector3.ZERO
		s.set_meta("shot_hold", s.global_position)
		ClearWay.shot = k
		if k == "dust":
			preload("res://scripts/combat/pilot_hud.gd").shot_dust_stop = true
		if _hud:
			_hud.shot_sys = sid
		var t0 := Time.get_ticks_usec()
		while not ClearWay.build(galaxy, sid, sy, clock, 50.0):
			pass
		print("[shot] grid of %s ready after %d more ms, kinds %s" % [sy.name, (Time.get_ticks_usec() - t0) / 1000, ClearWay.kinds_in(sy)])
		if k == "nebula":   # held in it at the slowest cruise, the picture too
			get_tree().process_frame.connect(func():
				if is_instance_valid(s):
					s.cruise = true)
		var until := Time.get_ticks_msec() + 9000
		while Time.get_ticks_msec() < until or (k == "nebula" and not ClearWay.active and not ClearWay.no_way and Time.get_ticks_msec() < until + 90000):
			await get_tree().process_frame
		print("[shot] clear way %.0f%% in a region, %s in %s (%s): '%s' %s, goal %s, crawl line '%s'" % [ClearWay.share_blocked(galaxy) * 100.0, k, sy.name, sy.type, ClearWay.plate(), "up" if ClearWay.active else "MISSING", ClearWay.goal_kind, ClearWay.crawl_line()])
		return
	print("[shot] clear way: no %s region in this galaxy" % k)


## --shot-labels=PREFIX: the world labels of every system in this galaxy (the
## clarity sweep), two stills each: "gate" as you arrive, "near" beside the
## biggest region, looking at the star. PREFIX-TYPE-gate.png / -near.png;
## prints what the labels say and any that touch each other or the HUD.
func take_label_shots(prefix: String) -> void:
	await get_tree().create_timer(5.0).timeout
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var s = arena.ships.get(me.get("ship", 0))
	if s == null:
		return
	_shot_keep_whole(s)
	for sy in galaxy.data.systems:
		var R := GalaxyGen.radius_of(sy)
		var gate: Vector3 = sy.jumps[sy.links[0]]
		var spots := {"gate": gate - gate.normalized() * GalaxyGen.ARRIVE_IN}
		var big := {}
		for f in sy.features:
			if f.get("pos") is Vector3 and (f.pos as Vector3).length() > R * 0.1 and float(f.get("radius", 0.0)) > float(big.get("radius", 0.0)):
				big = f
		var c: Vector3 = big.pos if not big.is_empty() else gate.rotated(Vector3.UP, 2.0) * 0.6
		var off := c.normalized() * (float(big.get("radius", 0.0)) * 1.15 + 600.0)
		spots["near"] = c + off.rotated(Vector3.UP, 0.5)
		for k: String in spots:
			var at: Vector3 = sy.offset + (spots[k] as Vector3)
			galaxy.place(s, int(sy.id), at)
			s.look_at(sy.offset, Vector3.UP)
			s.velocity = Vector3.ZERO
			s.set_meta("shot_hold", at)
			if _hud:
				_hud.shot_sys = int(sy.id)
			await get_tree().create_timer(4.0).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s-%s-%s.png" % [prefix, sy.type, k])
			print("[labels] %s %s: %s%s" % [sy.type, k, " | ".join(galaxy.label_texts()), "" if galaxy.label_faults().is_empty() else "   FAULTS: " + ", ".join(galaxy.label_faults())])
	get_tree().quit()


## --shot-glare=PREFIX: in a hot star's glare, 1300 m, 300 m and -20 m from the
## edge of a radiation cloud (--system-types=common,black_widow,common).
## PREFIX-far|near|in.png and GLARE GUARD: the plate says STAR GLARE, then both,
## and RADIATION the moment the ship is in the cloud.
func take_glare_shots(prefix: String) -> void:
	await get_tree().create_timer(5.0).timeout
	var s = arena.ships.get(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var spot := _glare_spot()
	if s == null or spot.is_empty():
		print("GLARE GUARD FAIL: no ship, or no radiation cloud in a star's glare")
		get_tree().quit()
		return
	_shot_keep_whole(s)
	var bad: Array = []
	for c: Array in [["far", 1300.0, ["STAR GLARE"]], ["near", 300.0, ["STAR GLARE", "RADIATION NEAR"]], ["in", -20.0, ["RADIATION"]]]:
		var at: Vector3 = spot.sy.offset + spot.edge + spot.out * float(c[1])
		galaxy.place(s, int(spot.sy.id), at)
		s.look_at(spot.sy.offset + spot.mid, Vector3.UP)
		s.velocity = Vector3.ZERO
		s.set_meta("shot_hold", at)
		await get_tree().create_timer(2.5).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s-%s.png" % [prefix, c[0]])
		if Clarity.plate_names != c[2]:
			bad.append("%s reads %s" % [c[0], Clarity.plate_names])
	print("GLARE GUARD %s" % ("PASS" if bad.is_empty() else "FAIL: " + ", ".join(bad)))
	get_tree().quit()


## The edge of a radiation cloud, with clear glare for 1300 m outside it.
const BODY_WARN := preload("res://scripts/clarity/body_warn.gd")
func _glare_spot() -> Dictionary:
	var now: float = galaxy.phenomena.clock()
	for sy in galaxy.data.systems:
		for f in sy.features:
			if str(f.kind) != "radiation":
				continue
			var mid := GalaxyGen.feature_pos(f, now)
			for k in 24:
				var out := Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 24.0)
				var d: float = float(f.radius)
				while d > 0.0 and not CloudShape.inside(f, out * d):
					d -= 5.0
				var free := true
				for m: float in [1300.0, 300.0]:
					var p := mid + out * (d + m)
					free = free and BODY_WARN.whole_line(sy, p).begins_with("STAR GLARE") and p.length() > float(GalaxyGen.star_of(sy).get("heat", 0.0)) * 1.2 \
						and not sy.features.any(func(o: Dictionary) -> bool: return o != f and o.get("pos") is Vector3 and (CloudShape.inside(o, p - GalaxyGen.feature_pos(o, now)) if o.has("arm") else p.distance_to(GalaxyGen.feature_pos(o, now)) < float(o.get("radius", 0.0)) + 600.0))   # a black widow's tail turns through the whole system
				if free:
					return {"sy": sy, "mid": mid, "out": out, "edge": mid + out * d}
	return {}


## Dev stills: what burns or rots there does not break the ship.
func _shot_keep_whole(s: Node) -> void:
	var whole: Array = Array(s.hp).duplicate()
	while is_instance_valid(s) and s.alive:
		for i in mini(whole.size(), s.hp.size()):
			s.hp[i] = whole[i]
		await get_tree().physics_frame


## --galaxy-shot=PREFIX: world view, then system map, then galaxy map.
func take_galaxy_shots(prefix: String) -> void:
	await get_tree().create_timer(6.0).timeout
	if "--shot-finds" in OS.get_cmdline_user_args() and arena.economy:
		# The map of the first system with finds, one of each kind on it.
		for sy in galaxy.data.systems:
			if sy.finds.is_empty():
				continue
			var f0: Dictionary = sy.finds[0]
			for k in 3:
				var f := f0.duplicate()
				f.kind = ["derelict", "cache", "half_ship"][k]
				f.pos = f0.pos.rotated(Vector3.UP, k * 0.7)
				if k == 0:
					sy.finds = []
				sy.finds.append(f)
			for t in galaxy.known:
				galaxy.known[t][sy.id] = 1
			_hud.shot_sys = int(sy.id)
			_hud.map_mode = 1
			break
		await get_tree().create_timer(4.0).timeout
		get_viewport().get_texture().get_image().save_png(prefix + "_finds.png")
		get_tree().quit(0)
		return
	if "--shot-wrecks" in OS.get_cmdline_user_args():
		# HUD still: two foes die near you, one's reactor is shut down.
		var mw = arena.ships.get(int(arena.crew[multiplayer.get_unique_id()].ship))
		var nw := 0
		for ws in arena.ships.values():
			if mw != null and nw < (1 if "--shot-one-wreck" in OS.get_cmdline_user_args() else 2) and ws.team != mw.team and ws.alive and not is_base(ws):
				galaxy.place(ws, int(mw.system), mw.global_position + Vector3(900.0 - 1800.0 * nw, 0.0, -900.0))
				ws.alive = false
				Hulk.start(arena, ws)
				if nw == 1:
					ws.wreck = 0.0
				nw += 1
	if "--shot-storm" in OS.get_cmdline_user_args():
		# Look at a meteor field from just outside it (or from inside).
		for sy in galaxy.data.systems:
			if sy.get("storms", []).is_empty():
				continue
			var f: Dictionary = sy.storms[0]
			var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
			var s = arena.ships.get(me.get("ship", 0))
			if s:
				var c: Vector3 = galaxy.to_world(sy.id, f.pos)
				var inside := "--shot-storm-in" in OS.get_cmdline_user_args()
				var at: Vector3 = c + Vector3(0, 40, f.radius * (0.3 if inside else 1.6))
				galaxy.place(s, sy.id, at)
				s.look_at(c, Vector3.UP)
				s.velocity = Vector3.ZERO
			break
		await get_tree().create_timer(6.0).timeout
	var wall := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-wall="):
			wall = a.trim_prefix("--shot-wall=")   # home | lane
	var from_gate := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-gate="):
			from_gate = a.trim_prefix("--shot-gate=")   # NAME: arrive by the gate to system NAME, look at the core
	if from_gate != "":
		for sy in galaxy.data.systems:
			if not sy.homes.is_empty() or not sy.has("lane") or not str(sy.lane.get("shape", "")) in ["shell", "disc"]:
				continue
			for to in sy.jumps:
				if str(galaxy.data.systems[int(to)].name) != from_gate:
					continue
				var gp: Vector3 = sy.jumps[to]
				var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
				var s = arena.ships.get(me.get("ship", 0))
				if s:
					galaxy.place(s, sy.id, sy.offset + gp - gp.normalized() * GalaxyGen.ARRIVE_IN)
					s.look_at(sy.offset, Vector3.UP)
					s.velocity = Vector3.ZERO
					print("[shot] arrival from gate %s in %s" % [from_gate, sy.name])
				if _hud:
					_hud.shot_sys = int(sy.id)
			break
		await get_tree().create_timer(5.0).timeout
	if wall != "":
		# Play camera at a lane region's wall (variety: lanes and home collar
		# re-shown standing): just off the biggest region cloud, nose on it.
		# With --shot-limit: the same spot at the plane limit, looking down.
		for sy in galaxy.data.systems:
			if not sy.has("lane") or (wall == "home") == sy.homes.is_empty() or str(sy.lane.get("shape", "")) == "fill":
				continue
			var lc: Array = sy.features.filter(func(f): return str(f.get("region", "")) == "lane" and not f.get("plug", false))
			if lc.is_empty():
				continue
			lc.sort_custom(func(x, y): return float(x.radius) > float(y.radius))
			var f0: Dictionary = lc[0]
			var fp: Vector3 = f0.pos
			var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
			var s = arena.ships.get(me.get("ship", 0))
			if s:
				var dirw := Vector3(fp.x, 0, fp.z).normalized()
				var at: Vector3 = sy.offset + dirw * maxf(Vector3(fp.x, 0, fp.z).length() - float(f0.radius) * 1.05, GalaxyGen.star_reach(sy) * 1.3)
				var Rs: float = GalaxyGen.radius_of(sy)
				var lim := 0.0
				for a in OS.get_cmdline_user_args():
					if a == "--shot-limit":
						lim = 0.95
				at += Vector3(0, Rs * Galaxy.PLANE_H * lim, 0)
				galaxy.place(s, sy.id, at)
				s.look_at(sy.offset + fp, Vector3.UP)
				s.velocity = Vector3.ZERO
				print("[shot] wall of %s (%s, %s) cloud r %.2f R" % [sy.name, sy.type, wall, float(f0.radius) / Rs])
			if _hud:
				_hud.shot_sys = int(sy.id)
			break
		await get_tree().create_timer(5.0).timeout
	var ring_view := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-ring="):
			ring_view = a.trim_prefix("--shot-ring=")   # lane | open | outside
	if ring_view != "":
		# Disc pattern (vision): the rock ring as met in play.
		for sy in galaxy.data.systems:
			if str(sy.get("lane", {}).get("shape", "")) != "disc":
				continue
			var ring: Dictionary = {}
			for f in sy.features:
				if f.get("disc_ring", false):
					ring = f
			var Rr: float = GalaxyGen.radius_of(sy)
			var rl: float = float(sy.lane.ring) * Rr
			var opens: Array = []
			for sg in sy.lane.gap_segs:
				if (sg[1] as Vector3).length() > rl * 1.05:
					opens.append(atan2((sg[1] as Vector3).z, (sg[1] as Vector3).x))
			opens.sort()
			var g0: float = opens[0]
			var aw: float = g0 + fposmod(float(opens[1 % opens.size()]) - g0, TAU) * 0.5
			var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
			var s = arena.ships.get(me.get("ship", 0))
			var at := Vector3.ZERO
			var look := Vector3.ZERO
			match ring_view:
				"lane":   # in the lane, nose on the ring's inner face
					at = Vector3(cos(aw), 0, sin(aw)) * (rl + 600.0)
					look = Vector3(cos(aw), 0, sin(aw)) * float(ring.radius)
				"open":   # outside the ring at an opening, looking in through it
					var u := Vector3(cos(g0), 0, sin(g0))
					var back := 2500.0
					for a2 in OS.get_cmdline_user_args():
						if a2.begins_with("--shot-ring-back="):
							back = float(a2.trim_prefix("--shot-ring-back="))   # art: see rock on both sides
					at = u * (float(ring.radius) + back) + Vector3(0, 150, 0)
					look = u * rl
				"outside":   # outside the ring off the openings, nose on its outer face
					at = Vector3(cos(aw), 0, sin(aw)) * (float(ring.radius) + 2500.0)
					look = Vector3(cos(aw), 0, sin(aw)) * rl
				"face", "face_fly":   # 400 m off the outer face, looking along it (art: depth check)
					var u := Vector3(cos(aw), 0, sin(aw))
					var tg := u.cross(Vector3.UP)
					at = u * (float(ring.radius) + 400.0) + Vector3(0, 60, 0)
					look = at + tg * 1000.0 - u * 700.0
			if s:
				galaxy.place(s, sy.id, sy.offset + at)
				s.look_at(sy.offset + look, Vector3.UP)
				s.velocity = Vector3.ZERO
				if ring_view == "face_fly":   # drift along the face (clip)
					s.velocity = -s.global_transform.basis.z * 90.0
				print("[shot] rock ring %s in %s (ring %.0f-%.0f m, lane %.0f m)" % [ring_view, sy.name, float(ring.inner), float(ring.radius), rl])
			if _hud:
				_hud.shot_sys = int(sy.id)
			break
		await get_tree().create_timer(5.0).timeout
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-belt="):
			await _shot_belt(a.trim_prefix("--shot-belt="))
	if "--shot-tunnel" in OS.get_cmdline_user_args():
		# Play camera inside a fill system's tunnel (variety: fill pattern).
		for sy in galaxy.data.systems:
			if not sy.homes.is_empty() or not (str(sy.get("lane", {}).get("shape", "")) in ["fill", "shell", "disc"]) or sy.get("links", []).is_empty():
				continue
			var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
			var s = arena.ships.get(me.get("ship", 0))
			if s:
				var g: Vector3 = sy.jumps[sy.links[0]]
				var at: Vector3 = sy.offset + g * 0.55
				var aim: Vector3 = sy.offset
				var tun: Array = sy.get("fill_tunnels", [])
				if tun.size() >= 8 or str(sy.lane.shape) in ["shell", "disc"]:
					# Inside a real tunnel (vision): the segment with cloud on both
					# sides nearest its middle, looking along it.
					var Rt: float = GalaxyGen.radius_of(sy)
					var wt: float = Rt * GalaxyGen.FILL_TUNNEL
					var fills: Array = sy.features.filter(func(f): return str(f.get("shape", "")) == "fill")
					var best := -1.0
					for sg in tun:
						var a0: Vector3 = sg[0]
						var b0: Vector3 = sg[1]
						if a0.distance_to(b0) < wt:
							continue
						var u: Vector3 = (b0 - a0).normalized()
						var side := Vector3(-u.z, 0, u.x)
						var score := 0.0
						for fr in [0.35, 0.5, 0.65]:
							var m: Vector3 = a0.lerp(b0, fr)
							for sd in [-1.0, 1.0]:
								for kd in [1.2, 1.6, 2.2]:
									var pt: Vector3 = m + side * sd * wt * kd
									for f in fills:
										if CloudShape.inside(f, pt - (f.pos as Vector3)):
											score += 1.0 / kd
											break
						if score > best:
							best = score
							at = sy.offset + a0.lerp(b0, 0.35)
							aim = sy.offset + b0
				var lim_at := -1.0
				for a in OS.get_cmdline_user_args():
					if a == "--shot-limit":
						lim_at = 0.95
					elif a.begins_with("--shot-limit="):
						lim_at = float(a.trim_prefix("--shot-limit="))   # share of the limit (clarity: 1.3 = past it)
				if "--shot-burn-ring" in OS.get_cmdline_user_args():
					# Clarity still: inside a feeding hole's burning disc (plate line).
					for bf in sy.features:
						if bf.get("burn", false):
							var rho: float = (float(bf.inner) + float(bf.radius)) * 0.5
							for k in 72:
								var lp := Vector3(cos(TAU * k / 72.0), 0.0, sin(TAU * k / 72.0)) * rho
								if not Phenomena.burn_ring_at(sy, lp).is_empty():
									at = sy.offset + lp
									aim = sy.offset
									break
							break
				if lim_at > 0.0:
					# At the play disc's height limit, looking along and down the tunnel.
					var Rs: float = GalaxyGen.radius_of(sy)
					at += Vector3(0, Rs * Galaxy.PLANE_H * lim_at, 0)
				if "--shot-tunnel-in" in OS.get_cmdline_user_args():
					aim = sy.offset   # through the gap at the centre (giant/shell world views)
				galaxy.place(s, sy.id, at)
				s.look_at(aim, Vector3.UP)
				if "--shot-limit-up" in OS.get_cmdline_user_args():
					s.look_at(s.global_position + Vector3(aim.x - at.x, 0, aim.z - at.z).normalized() + Vector3(0, 0.6, 0), Vector3.UP)   # nose outward (clarity: greyed SHIFT)
				s.velocity = Vector3.ZERO
				s.set_meta("shot_hold", s.global_position)
				for a in OS.get_cmdline_user_args():
					if a.begins_with("--shot-tunnel-foe="):
						# A foe this far ahead along the tunnel, firing at you (vision: a ship
						# 300 m off must still be seen in a bright cloud).
						var dfoe := float(a.trim_prefix("--shot-tunnel-foe="))
						var dirf: Vector3 = (aim - at).normalized()
						for id in arena.ships:
							var o = arena.ships[id]
							if is_instance_valid(o) and o.alive and o.team != s.team and o.cells.size() < 60:
								galaxy.place(o, sy.id, s.global_position + dirf * dfoe + Vector3(0, 12, 0))
								o.look_at(s.global_position, Vector3.UP)
								o.velocity = Vector3.ZERO
								o.set_meta("shot_hold", o.global_position)
								break
				print("[shot] tunnel of %s (%s) at %.2f R" % [sy.name, sy.type, 0.55 * g.length() / GalaxyGen.radius_of(sy)])
			if _hud:
				_hud.shot_sys = int(sy.id)
			break
		await get_tree().create_timer(5.0).timeout
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-jet="):
			_shot_jet(a.trim_prefix("--shot-jet=").split_floats(","))
			await get_tree().create_timer(5.0).timeout
	var look := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-centre="):
			look = a.trim_prefix("--shot-centre=")
	if look != "":
		# Look at the first non-home system's centre from DIST metres (variety looks).
		# Optional ",feature" looks at the first feature of that kind instead.
		var parts := look.split(",")
		var dist := float(parts[0].trim_suffix("R"))
		for sy in galaxy.data.systems:
			if not sy.homes.is_empty():
				continue
			if parts[0].ends_with("R"):
				dist *= GalaxyGen.radius_of(sy)   # "0.6R": a share of the system radius
			var c: Vector3 = sy.offset
			if parts.size() > 1:
				for f in sy.features:
					if f.kind == parts[1]:
						c = sy.offset + GalaxyGen.feature_pos(f, clock)
						break
			# Stay inside the play disc (vision views: no LEAVING THE PLANE note).
			var side_c := Vector3(0.6, 0, 0.75)
			if parts.size() == 1:
				# From the side with no world in the way; a pair is seen broadside
				# (both holes or suns in frame).
				var pair: Vector3 = GalaxyGen.binary_pos(sy, clock + 5.0)[0] if float(GalaxyGen.star_of(sy).binary) > 0.0 else Vector3.ZERO
				var best_c := -INF
				for ka in 72:
					var uc := Vector3(cos(ka * TAU / 72.0), 0, sin(ka * TAU / 72.0))
					var sc := 0.0
					for pw in sy.planets:
						var pp: Vector3 = GalaxyGen.planet_pos(pw, clock)
						pp.y = 0.0
						if pp.dot(uc) < dist:
							sc = minf(sc, (pp - uc * dist).normalized().dot(-uc) * -1.0 + 0.8 if (pp - uc * dist).normalized().dot(-uc) > 0.8 else 0.0)
					if pair.length() > 1.0:
						sc -= absf(uc.dot(pair.normalized())) * 0.5
					if sc > best_c + 0.0001:
						best_c = sc
						side_c = uc * 0.96
			var up_c: float = minf(dist * 0.35, GalaxyGen.radius_of(sy) * Galaxy.PLANE_H * 0.7)
			var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
			var s = arena.ships.get(me.get("ship", 0))
			if s:
				galaxy.place(s, sy.id, c + side_c * dist + Vector3(0, up_c, 0))
				s.look_at(c, Vector3.UP)
				s.velocity = Vector3.ZERO
				s.set_meta("shot_hold", s.global_position)
				print("[shot] looking at %s from %s (%s)" % [c, s.global_position, sy.type])
			if _hud:
				_hud.shot_sys = int(sy.id)   # its system map too
			print("[shot] side %s, pair now %s, R %.0f" % [side_c, GalaxyGen.binary_pos(sy, clock)[0], GalaxyGen.radius_of(sy)])
			# Own camera: the look check must not depend on the chase view.
			var eye: Vector3 = c + side_c * dist + Vector3(0, up_c, 0)
			var xf := Transform3D(Basis.looking_at(c - eye, Vector3.UP), eye)
			# Override whatever camera draws, right before each frame is drawn.
			RenderingServer.frame_pre_draw.connect(func():
				var vp := get_viewport()
				var cams: Array = [vp.get_camera_3d()]
				var split = arena.controller.get("_split") if arena.controller else null
				if split:
					cams.append_array(split._cams)
				for cm in cams:
					if cm:
						cm.global_transform = xf
						cm.far = Clarity.far() * 1.2)
			break
		await get_tree().create_timer(4.0).timeout
	if "--shot-drain-home" in OS.get_cmdline_user_args():
		# Home fields mined down (map check: "% left" and the richer-field hint).
		var hs: int = galaxy.home_system(0)
		for info in arena.rock_info:
			if info.system == hs and info.kind == "rock":
				info.amount = float(info.max_amount) * 0.2
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-map-sys=") and _hud:
			for sy in galaxy.data.systems:
				if str(sy.name) == a.trim_prefix("--shot-map-sys="):
					_hud.shot_sys = int(sy.id)
					# --shot-map-visit: as if your team had been there (card after a visit).
					if "--shot-map-visit" in OS.get_cmdline_user_args():
						var mt: int = int(arena.crew.get(multiplayer.get_unique_id(), {}).get("team", 0))
						galaxy.known[mt][int(sy.id)] = 1
				print("[map] %s homes %s%s" % [sy.name, str(sy.homes), " cool" if sy.has("cool") else ""])
	if "--shot-lock-base" in OS.get_cmdline_user_args():
		# Clarity still: locked on an enemy Outpost (the hold line's words).
		var lme: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
		var ls = arena.ships.get(lme.get("ship", 0))
		for id in arena.ships:
			var o = arena.ships[id]
			if ls and o.design.get("base", false) and o.team != ls.team:
				var lsys: int = galaxy.ship_system(o)
				galaxy.place(ls, lsys, o.global_position + Vector3(640, 60, 0))
				ls.look_at(o.global_position, Vector3.UP)
				ls.velocity = Vector3.ZERO
				ls.hold_range = 640.0
				ls.target_id = id
				arena.controller._lock_on = true
				await get_tree().create_timer(2.0).timeout
				break
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-shade="):
			await _shot_shade(a.trim_prefix("--shot-shade="))
		if a.begins_with("--shot-place="):
			await _shot_place(a.trim_prefix("--shot-place="))
		if a.begins_with("--shot-sweep="):
			await _shot_sweep(a.trim_prefix("--shot-sweep="))
		if a.begins_with("--shot-clear-way="):
			await _shot_clear_way(a.trim_prefix("--shot-clear-way="))
		if a.begins_with("--shot-rad-zone") and galaxy:
			# Clarity still: a blue giant's radiation zone, from inside (=in,
			# plate line) or just outside its edge looking in (label).
			var inside := a == "--shot-rad-zone=in"
			for sy in galaxy.data.systems:
				if not Gen.GIANT_RAD.has(str(sy.type)) or not sy.homes.is_empty():
					continue
				var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
				var s = arena.ships.get(me.get("ship", 0))
				if s:
					var rz := Gen.giant_zone(sy)
					var dir := Vector3(1, 0, 0.35).normalized()
					var at: Vector3 = sy.offset + dir * (rz * (0.85 if inside else 1.12))
					galaxy.place(s, sy.id, at)
					s.look_at(sy.offset + dir.cross(Vector3.UP) * rz * 0.6, Vector3.UP)
					s.velocity = Vector3.ZERO
					s.set_meta("shot_hold", s.global_position)
					print("[shot] radiation zone of %s (%s) %s, zone %d m" % [sy.name, sy.type, "inside" if inside else "outside", int(rz)])
				if _hud:
					_hud.shot_sys = int(sy.id)
				break
			await get_tree().create_timer(5.0).timeout
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--clutter-audit="):
			var ca: Node = load("res://scripts/dev/clutter_audit.gd").new()
			ca.arena = arena
			ca.dir = a.trim_prefix("--clutter-audit=")
			add_child(ca)
			await ca.done
			get_tree().quit(0)
			return
	if "--shot-film" in OS.get_cmdline_user_args():   # with --write-movie: the scene goes on until --quit-after
		return
	for mode in [0, 1, 2]:
		if _hud:
			_hud.map_mode = mode
		await get_tree().create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s-%d.png" % [prefix, mode])
		if mode == 0 and "--label-guard" in OS.get_cmdline_user_args() and "--shot-notice" in OS.get_cmdline_user_args():
			# Windowed guard (QA r16, clarity): the yard's notice is a HUD
			# block, so world labels step clear of it.
			var ok := false
			if arena.economy and arena.economy.view and arena.economy.view.hud:
				var nr: Array = arena.economy.view.hud._notice_rects
				ok = not nr.is_empty() and Clarity.under_hud(nr[0])
			print("NOTICE GUARD %s" % ("PASS" if ok else "FAIL: the yard notice is not a HUD block"))
		if mode == 0 and "--leader-guard" in OS.get_cmdline_user_args():
			# Windowed guard (variety's shell arrival, clarity): no world
			# label's leader or dot touches another label.
			var bad: Array = galaxy.leader_faults()
			print("LEADER GUARD %s (%d labels)" % ["PASS" if bad.is_empty() else "FAIL: " + ", ".join(bad), galaxy._flat_labels.size()])
			var wg: Node = load("res://scripts/dev/label_window_guard.gd").new()
			wg.arena = arena
			add_child(wg)
			await wg.done
			# A disc's rock ring is named ROCK RING on its world label (one
			# source, PhenomenaArt.belt_line; it read SHATTERED BELT before).
			var rings := 0
			var ring_ok := 0
			for sy in galaxy.data.systems:
				for f in sy.features:
					if f.get("disc_ring", false):
						rings += 1
						for n in galaxy.find_children("*", "Label3D", true, false):
							if n.get_meta("ring_f", {}) == f and str(n.text).begins_with(PhenomenaArt.belt_name(f)) and PhenomenaArt.belt_name(f) in ["ROCK RING", "BURNING DISC"]:
								ring_ok += 1
								break
			if "--shot-rad-zone=in" in OS.get_cmdline_user_args():
				print("RAD PLATE %s (plate %s)" % ["PASS" if PhenomenaArt.RAD_ZONE_NAME in Clarity.plate_names else "FAIL", str(Clarity.plate_names)])
			if Array(OS.get_cmdline_user_args()).any(func(x): return str(x).begins_with("--shot-rad-zone")):
				var zl_ok := false
				for n in galaxy.find_children("*", "Label3D", true, false):
					if str(n.text) == PhenomenaArt.RAD_ZONE_LINE:
						zl_ok = true
				print("RAD LABEL %s" % ("PASS" if zl_ok else "FAIL"))
			if "--shot-burn-ring" in OS.get_cmdline_user_args():
				# Inside a feeding hole's burning disc the plate says so (clarity).
				print("BURN PLATE %s (plate %s)" % ["PASS" if "BURNING DISC" in Clarity.plate_names else "FAIL", str(Clarity.plate_names)])
			if rings > 0:
				print("RING WORDS %s (%d of %d disc rings)" % ["PASS" if ring_ok == rings else "FAIL", ring_ok, rings])
	get_tree().quit(0)


## Art and clarity stills of a standing asteroid belt as met in play:
## gate (arriving), open (2.5 km outside an opening, --shot-belt-back=M),
## outside (its outer face), face (along it), inside (in the middle of it).
func _shot_belt(view: String) -> void:
	for sy in galaxy.data.systems:
		var belt: Dictionary = {}
		for f in sy.features:
			if f.get("stand", false):
				belt = f
		if belt.is_empty():
			continue
		var spot := BeltField.view_spot(sy, belt, view)
		var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
		var s = arena.ships.get(me.get("ship", 0))
		if s:
			galaxy.place(s, sy.id, sy.offset + spot[0])
			s.look_at(sy.offset + spot[1], Vector3.UP)
			s.velocity = Vector3.ZERO
			print("[shot] belt %s in %s (%s): %.0f-%.0f m, half height %.0f m, %d arcs, from %.0f m out" % [view, sy.name, sy.type,
				float(belt.inner), float(belt.radius), BeltField.half_h(belt), belt.get("arcs", []).size(), (spot[0] as Vector3).length()])
		if _hud:
			_hud.shot_sys = int(sy.id)
		break
	await get_tree().create_timer(5.0).timeout


## Look check: --shot-jet=FRAC,DIST rides DIST metres ahead of the first
## microquasar's sweeping jet, at FRAC of the system radius, nose on the jet.
## --shot-jet=FRAC,MISS,SECS stands still instead: the jet passes MISS metres
## off in SECS seconds (clips).
func _shot_jet(v: PackedFloat64Array) -> void:
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var s = arena.ships.get(me.get("ship", 0))
	for sy in galaxy.data.systems:
		if s == null or not sy.homes.is_empty() or sy.type != "microquasar":
			continue
		var R := GalaxyGen.radius_of(sy)
		if v.size() > 2:
			var hit: Vector3 = PhenomenaArt.jet_dir_at(sy, clock + v[2], v[0]) * R * v[0]
			var from: Vector3 = PhenomenaArt.jet_dir_at(sy, clock + v[2] - 1.0, v[0]) * R * v[0]
			var off := (hit - from).cross(hit).normalized()
			galaxy.place(s, sy.id, sy.offset + hit + off * v[1])
			s.look_at(sy.offset + from - off * v[1], Vector3.UP)
			s.velocity = Vector3.ZERO
			s.set_meta("shot_hold", s.global_position)
			return
		var hold := func():
			if not is_instance_valid(s):
				return
			var at: Vector3 = PhenomenaArt.jet_dir_at(sy, clock, v[0]) * R * v[0]
			var next: Vector3 = PhenomenaArt.jet_dir_at(sy, clock + 0.2, v[0]) * R * v[0]
			var p: Vector3 = sy.offset + at + (next - at).normalized() * v[1]
			s.set_meta("shot_hold", p)
			s.global_position = p
			s.look_at(sy.offset + at + at.normalized() * v[1] * 0.35, Vector3.UP)
			s.velocity = Vector3.ZERO
		galaxy.place(s, sy.id, sy.offset + PhenomenaArt.jet_dir_at(sy, clock, v[0]) * R * v[0])
		hold.call()
		get_tree().physics_frame.connect(hold)
		print("[shot] jet of %s: R %.0f m, sweeps %.0f m/s here" % [sy.name, R, R * v[0] * sin(Phenomena.JET_CONE) * TAU / Phenomena.JET_PERIOD])
		return
