class_name Economy
extends Node
## The thin economy slice (design bible, "Thin slice for code"): mine, haul,
## refine, print, lose, salvage. Host-authoritative; clients get a compact
## state a few times a second for the HUD and the visuals.
##
## Storage is physical: every unit sits in the cargo bays of a ship, and a
## team's storage is the cargo of its bases (ships with a dock and no
## thrusters). Raw takes 3x the space of refined and cannot be printed.
##
## Hooks into the combat code (all no-ops when the economy is off):
##   arena.economy            this node, or null
##   on_ship_destroyed(ship)  wreck instead of the free 20 s rebuild
##   Guns' ammo lives in Supply (weapons); docks refill it, paid per round
##   allow_rebuild(ship, i, by_team)   rebuilding a destroyed or ghost part costs its recipe
##   can_rebuild(ship, i, by_team)     same check without paying (for LOST labels)
##   on_mined(ship, kind, index, value)   the mining laser (or any later tool)

const ShipScript := preload("res://scripts/combat/combat_ship.gd")
const EconView := preload("res://scripts/economy/econ_view.gd")

static var current: Economy = null

var arena: Node
var rock_info: Array = []        # parallel to arena.rocks: {material, amount, start, kind}
var wrecks: Dictionary = {}      # id -> {pos, radius, team, pool: {m: units}, born, value0}
var prints: Array = []           # jobs, see request_print
var parked: Dictionary = {}      # ship_id -> true: spare ship waiting at base, no bot flies it
var spares_made: Array = [0, 0]  # spare ships each team got so far
var players_seen: Array = [0, 0] # players each team had
var owner_of: Dictionary = {}    # ship_id -> peer who ordered it (-1 = nobody)
var team_bots_on := true          # off in the scripted econ/greed/trade tests
var team_bot_clock := 0.0         # TeamBot (team_bot.gd) thinks every few seconds
var merchants: Merchants = null  # galaxy matches: NPC trade and contracts (host)
var roof: Roof = null            # what teams add to their Outpost (off by default, see roof.gd)
var posts: FieldPosts = null     # bases a team builds itself (off by default, see field_posts.gd)
var home: HomeMarket = null      # passive Scrip and the base's own market (off by default, see home_market.gd)
var haulers: Haulers = null      # galaxy matches: NPC haulers between Exchanges (host)
var war: WarheadDock = null      # antimatter warheads bought at the dock (off by default, see warhead_dock.gd)
var finds: Finds = null          # galaxy matches: derelicts, caches, abandoned ships (host)
const READY_LINE := " IS READY at your base: [Y] and FLY IT"
const READY_BARE := " IS READY at your base"   # while you cannot change to it: a framed key works now
var ready_for: Dictionary = {}   # ship_id -> peer whose order it is, until somebody sits at its helm
var jumps_left: Dictionary = {}  # ship_id -> jumps in the tank
var mining_off: Dictionary = {}  # ship_id -> true when the pilot switched miners off
var beams: Array = []            # [ship_id, module, kind, index] mining right now
var stats: Array = [{}, {}]      # per team counters for tests and the log
var time := 0.0

var _rebuild_paid: Dictionary = {} # Vector2i(ship_id, module) -> true
var _dock_work: Dictionary = {}  # ship_id -> value of rebuild work done
var _next_wreck := 1
var _sync_clock := 0.0
var _spill_clock := 0.0
var view: Node                   # EconView (visuals and HUD), not on headless servers
var asteroids: Asteroids         # chunked rocks (Cosmoteer mining)
var drift: Drift                 # ore and crates floating in space


func _init(the_arena: Node) -> void:
	arena = the_arena
	name = "Economy"
	current = self
	Supply.warhead_at_dock = true


func _exit_tree() -> void:
	if current == self:
		current = null
		Supply.warhead_at_dock = false


func _ready() -> void:
	_init_rocks()
	asteroids = Asteroids.new(self)
	add_child(asteroids)
	drift = Drift.new(self)
	add_child(drift)
	store().on_spill = _on_spill
	Fabricator.register(store())
	war = WarheadDock.new(self)
	FabGear.register(store())
	view = EconView.new()
	view.econ = self
	add_child(view)
	if multiplayer.is_server():
		print("[econ] economy on (%s match)" % ("galaxy" if arena.get("galaxy") != null else "test"))
		_spawn_bases.call_deferred()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--match-soak") and multiplayer.is_server():
			var soak: Node = load("res://scripts/economy/match_soak.gd").new()
			soak.econ = self
			soak.arena = arena
			soak.limit_min = float(a.trim_prefix("--match-soak=")) if "=" in a else 60.0
			add_child(soak)
		if a == "--econ-test" or a == "--greed-test" or a == "--trade-test":
			var script = load("res://scripts/economy/econ_test.gd")
			if script == null or not script.can_instantiate():
				push_error("econ test script failed to load")
				get_tree().quit(1)
				return
			var t: Node = script.new()
			t.econ = self
			t.arena = arena
			t.mode = {"--econ-test": "econ", "--greed-test": "greed", "--trade-test": "trade"}[a]
			team_bots_on = false
			add_child(t)


# --- Knobs ------------------------------------------------------------------------

func gather_mult() -> float:
	return float(EconDefs.knob("econ_gather", 45.0)) / 45.0


func start_bank() -> float:
	var bank := float(EconDefs.knob("econ_bank", EconDefs.START_BANK))
	return maxf(0.0, bank - EconDefs.START_MINER_PRICE) if arena.get("galaxy") != null and start_miner() else bank


static func start_miner() -> bool:
	return bool(EconDefs.knob("start_miner", true))


func abundance(material: String) -> float:
	return EconDefs.ABUNDANCE.get(str(EconDefs.knob("econ_abund_" + material, "normal")), 1.0)


# --- Rocks --------------------------------------------------------------------------

## Material and amount per asteroid. The galaxy branch fills arena.rock_info;
## until then every machine derives the same values from the rock index.
func _init_rocks() -> void:
	if "rock_info" in arena and arena.rock_info.size() == arena.rocks.size():
		rock_info = arena.rock_info
		for r in rock_info:
			if not r.has("start"):
				r["start"] = r.get("max_amount", r.get("amount", 0.0))
		return
	rock_info = []
	for i in arena.rocks.size():
		var rng := RandomNumberGenerator.new()
		rng.seed = 9001 + i * 31
		var m := "volatiles" if rng.randf() < EconDefs.ICE_SHARE else "ferrite"
		var r: float = arena.rocks[i][1]
		var amount: float = r * r * EconDefs.ROCK_UNITS_PER_R2 * abundance(m) / EconDefs.MATERIALS[m].value
		rock_info.append({"material": m, "amount": amount, "start": amount, "kind": "rock"})


# --- Space-local (specs/system-local-coords.md) ---------------------------------
# Every ship, rock, wreck, pickup and station belongs to one system. Once
# systems are stacked at the origin (stage B) positions of different systems
# overlap, so every distance test here first checks the system.

## The system a ship (or node with "system") is in; -1 outside galaxy matches.
func sys_of(n: Node) -> int:
	var g = arena.get("galaxy")
	return g.ship_system(n) if g != null and n != null else -1


## Stage-A fallback for things that only have a position (old callers).
func sys_at(pos: Vector3) -> int:
	var g = arena.get("galaxy")
	return g.system_of(pos) if g != null and g.built else -1


## Whether two system ids can see each other (-1 = not keyed / no galaxy).
static func same_sys(a: int, b: int) -> bool:
	return a < 0 or b < 0 or a == b


func rock_sys(k: int) -> int:
	return int(rock_info[k].get("system", -1)) if k >= 0 and k < rock_info.size() else -1


## Clients: the galaxy's rock list can arrive (or be rebuilt) after the
## economy started, without "start". Re-bind and fill it in (perf, v0.15:
## "Invalid access to key 'start'" on every client update).
func refresh_rock_info() -> void:
	if "rock_info" in arena and arena.rock_info.size() == arena.rocks.size() and not is_same(rock_info, arena.rock_info):
		_init_rocks()
		return
	if rock_info.size() > 0 and not rock_info[rock_info.size() - 1].has("start"):
		for r in rock_info:
			if not r.has("start"):
				r["start"] = r.get("max_amount", r.get("amount", 0.0))


func rock_amounts() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for r in rock_info:
		out.append(r.amount)
	return out


# --- Cargo ------------------------------------------------------------------------------

## Cargo lives in Storage (storage.gd, Cosmoteer squares: one kind each).
func store() -> Storage:
	return Storage.current


## Ore and refined material a ship holds: {"raw": {m: n}, "ref": {m: n}}.
## A read-only view; change contents through store().put / take.
func hold(ship_id: int) -> Dictionary:
	var out := {"raw": {}, "ref": {}}
	var st: Dictionary = store().store(ship_id)
	for k in st:
		var m := Items.material(k)
		if m != "":
			out["raw" if Items.is_ore(k) else "ref"][m] = st[k]
	return out


## Storage squares of working cargo bays.
func capacity(ship: Node) -> float:
	return store().squares_total(ship)


## Squares in use, fractional (1.5 = one and a half squares).
func used(ship_id: int) -> float:
	var s = arena.ships.get(ship_id)
	return store().fill(s) if s else 0.0


func refined(ship_id: int, m: String) -> float:
	return float(store().store(ship_id).get(m, 0.0))


## Sets a ship's or base's materials outright (tests): refined and ore.
func set_materials(ship: Node, ref: Dictionary, raw := {}) -> void:
	clear_materials(ship)
	for m in ref:
		store().put(ship, m, ref[m])
	for m in raw:
		store().put(ship, Items.ore(m), raw[m])


## Empties a ship's or base's materials (tests).
func clear_materials(ship: Node) -> void:
	var st: Dictionary = store().store(ship.ship_id)
	for k in st.keys():
		if Items.material(k) != "":
			st.erase(k)


func is_base(ship: Node) -> bool:
	return ship.alive and "dock" in ship.types and Outpost.is_base(ship)


## A design that would be a base if it were printed.
static func base_design(d: Dictionary) -> bool:
	if d.get("base", false):
		return true
	var fams: Array = d.cells.map(func(c): return Defs.family(c[0]))
	return "dock" in fams and not "thruster" in fams


func team_bases(team: int) -> Array:
	var out := []
	for id in _sorted_ids():
		var s = arena.ships[id]
		if s.team == team and is_base(s):
			out.append(s)
	return out


func _sorted_ids() -> Array:
	var ids: Array = arena.ships.keys()
	ids.sort()
	return ids


## Refined material a team can spend (its bases' cargo).
func team_refined(team: int) -> Dictionary:
	var out := {}
	for b in team_bases(team):
		for m in EconDefs.MATERIALS:
			out[m] = out.get(m, 0.0) + store().count(b, m)
	return out


func team_raw(team: int) -> Dictionary:
	var out := {}
	for b in team_bases(team):
		for m in EconDefs.MATERIALS:
			out[m] = out.get(m, 0.0) + store().count(b, Items.ore(m)) + b.get_meta("refine_buf", {}).get(m, 0.0)
	return out


func can_pay(have: Dictionary, cost: Dictionary) -> bool:
	for m in cost:
		if have.get(m, 0.0) + 0.001 < cost[m]:
			return false
	return true


func team_can_pay(team: int, cost: Dictionary) -> bool:
	return can_pay(team_refined(team), cost)


## Takes refined material from the team's bases. Call team_can_pay first.
## Field posts pay first: they are small, and a full one takes no more ore.
func team_pay(team: int, cost: Dictionary) -> void:
	var left := cost.duplicate()
	var from := team_bases(team)
	if posts:
		from = from.filter(func(b): return FieldPost.is_post(b)) + from.filter(func(b): return not FieldPost.is_post(b))
	for b in from:
		for m in left:
			left[m] -= store().take(b, m, left[m])
	_count(team, "spent", EconDefs.value_of(cost))


func ship_pay(ship_id: int, cost: Dictionary) -> bool:
	var s = arena.ships.get(ship_id)
	if s == null or not can_pay(hold(ship_id).ref, cost):
		return false
	for m in cost:
		store().take(s, m, cost[m])
	return true


## Puts refined material into a team's bases, as far as there is room.
func team_store(team: int, m: String, units: float) -> float:
	var left := units
	for b in team_bases(team):
		left -= store().put(b, m, left)
	return units - left


func _count(team: int, key: String, amount: float) -> void:
	if team >= 0 and team < stats.size():
		stats[team][key] = stats[team].get(key, 0.0) + amount


# --- Mining and salvage --------------------------------------------------------------

## A chunk of ore broke free of a rock (Asteroids): it floats as a pickup.
func on_rock_mined(by: Node, material: String, units: float) -> void:
	if by != null:
		_count(by.team, "mined", units * EconDefs.ore_info(material).value)


## Nothing more goes in: the last pickup was refused and no square came free
## since. (All squares in use alone is not it: a half-filled one takes more.)
func hold_full(s: Node) -> bool:
	var fits := capacity(s)
	return fits > 0.0 and store().squares_used(s) >= fits and (s.has_meta("hold_full") or used(s.ship_id) >= fits - 0.001)   # a pickup was refused, or it is full to the brim: never "320 of 320"


## A collector or the hull took a pickup aboard.
func on_collected(s: Node, kind: String, n: float) -> void:
	s.remove_meta("hold_full")
	var m := Items.material(kind)
	if m != "" and EconDefs.MATERIALS.has(m):
		_count(s.team, "collected", n * EconDefs.MATERIALS[m].value)
		Grinder.stored(s, m, n, time)


## A tool took `value` from a wreck this tick. Returns false when the
## ship's cargo had no room (the beam may stop).
func on_mined(ship: Node, kind: String, index: int, value: float) -> bool:
	if kind == "wreck":
		var w = wrecks.get(index)
		if w == null:
			return false
		var total := EconDefs.value_of(w.pool)
		if total <= 0.01:
			return false
		var fade := lerpf(1.0, EconDefs.WRECK_FADE_TO, clampf((time - w.born) / EconDefs.WRECK_LIFE, 0.0, 1.0))
		var share := minf(1.0, value / total)
		# Cosmoteer: the laser cuts pieces loose; they float free as
		# salvage pickups that collectors (or crew on EVA) bring aboard.
		var loose: Dictionary = w.get("loose", {})
		for m in w.pool:
			var take: float = w.pool[m] * share
			w.pool[m] -= take
			loose[m] = loose.get(m, 0.0) + take * fade * wreck_rate(ship.team, w, m)
			if loose[m] >= EconDefs.SALVAGE_PICKUP or w.pool[m] <= 0.01:
				var n: float = loose[m]
				loose[m] = 0.0
				if n > 0.01:
					var out: Vector3 = (ship.global_position - w.pos).normalized()
					var at: Vector3 = w.pos + out * w.radius * 0.7
					var side := Vector3(sin(time * 7.3), cos(time * 5.1), sin(time * 3.7)) * 1.2
					drift.spawn(m, n, at, out * 2.0 + side, int(w.get("sys", -1)))
					_count(ship.team, "salvaged", n * EconDefs.MATERIALS[m].value)
		w["loose"] = loose
		return true
	return false


func wreck_list() -> Array:
	var out := []
	for id in wrecks:
		out.append({"id": id, "pos": wrecks[id].pos, "radius": wrecks[id].radius, "team": wrecks[id].team, "sys": int(wrecks[id].get("sys", -1))})
	return out


func _step_mining(delta: float) -> void:
	beams.clear()
	var rate := EconDefs.MINING_VALUE_PER_S * gather_mult() * delta
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or mining_off.has(id) or not s.has_power() or hold_full(s):
			continue   # (a full hold: the lasers rest, and nothing gives the ship away any more)
		var thaw := WakeStar.thaw(arena.galaxy, s)   # ore in a woken star's light, rare matter not (economy, 29 Dec)
		var hand := HandCut.piece(arena, s)   # what a person at the control room looks at and cuts
		var nose := HandCut.piece(arena, s, "helm")   # ... and the pilot, who holds the button on something bright
		if not HandCut.bright(self, nose):
			nose = []
		for i in s.types.size():
			if s.types[i] != "mining" or s.hp[i] <= 0.0 or not s.is_online(i):
				continue
			# Mining lasers must be manned (G answer 8): a linked control
			# room, a pilot close by, or a bot crew (ControlLinks).
			if not ControlLinks.mining_manned(s, i, arena):
				continue
			var from: Vector3 = s.global_transform * s.cell_pos(i)
			if HandCut.by_hand(s, i, arena):
				if hand.size() == 2 and hand[0] is String:
					if from.distance_to(wrecks[hand[1]].pos) - wrecks[hand[1]].radius < EconDefs.MINING_RANGE and on_mined(s, "wreck", hand[1], HandCut.STRENGTH * rate):
						beams.append([id, i, "wreck", hand[1]])
						s.set_meta("last_mine", Defs.game_time())
				elif not hand.is_empty():
					var hit = asteroids.cut_piece(s, hand[0], hand[1], from, HandCut.STRENGTH * EconDefs.CUT_RATE * gather_mult() * (1.0 if Items.is_rare(rock_info[hand[0]].material) else thaw) * delta)
					if hit != null:
						s.set_meta("last_mine", Defs.game_time())
						beams.append([id, i, "rock", hand[0], hit])
						Skill.earn(arena, HandCut.person(s, arena), "station", Skill.PER_CUT * delta / maxf(1.0, HandCut.lasers(s).size()))
				continue
			if not nose.is_empty() and ControlLinks.near_helm(s, i):
				# Out of this laser's reach: it goes on by itself, as ever.
				var bit = asteroids.cut_piece(s, nose[0], nose[1], from, HandCut.STRENGTH * EconDefs.CUT_RATE * gather_mult() * delta) if nose[0] is int else null
				var by_hand: bool = bit != null or nose[0] is String and from.distance_to(wrecks[nose[1]].pos) - wrecks[nose[1]].radius < EconDefs.MINING_RANGE and on_mined(s, "wreck", nose[1], HandCut.STRENGTH * rate)
				if by_hand:
					s.set_meta("last_mine", Defs.game_time())
					beams.append([id, i, "rock", nose[0], bit] if bit != null else [id, i, "wreck", nose[1]])
					continue
			var t := _mine_target(from, s)
			if t.is_empty():
				continue
			if t[0] == "rock":
				# Cosmoteer: the laser breaks chunks; ore floats free and a
				# collector (or the hull) brings it aboard.
				var at = asteroids.cut(s, i, t[1], from, EconDefs.CUT_RATE * gather_mult() * (1.0 if Items.is_rare(rock_info[t[1]].material) else thaw) * delta, hand[1] if hand.size() == 2 and hand[0] is int and hand[0] == t[1] else -1)
				if at != null:
					s.set_meta("last_mine", Defs.game_time())   # it shows in an ore cluster (VoidSight)
					beams.append([id, i, "rock", t[1], at])
			elif on_mined(s, t[0], t[1], rate):
				s.set_meta("last_mine", Defs.game_time())
				beams.append([id, i, t[0], t[1]])


## What a mining laser works on: the wreck or rock the ship points at most
## directly, within range (the pilot aims by pointing the nose; bots fly at
## the rock they chose).
func _mine_target(from: Vector3, s: Node) -> Array:
	var fwd: Vector3 = -s.global_basis.z
	var sys := sys_of(s)
	var pick: int = s.get_meta("farm_rock", -1)
	if pick >= 0 and pick < rock_info.size() and rock_info[pick].amount > 0.01 and asteroids.minable(pick) and same_sys(sys, rock_sys(pick)) \
			and from.distance_to(arena.rocks[pick][0]) - arena.rocks[pick][1] < EconDefs.MINING_RANGE:
		return ["rock", pick]
	var best := []
	var best_score := INF
	for id in wrecks:
		if not same_sys(sys, int(wrecks[id].get("sys", -1))):
			continue
		var d: float = from.distance_to(wrecks[id].pos) - wrecks[id].radius
		if d < EconDefs.MINING_RANGE and EconDefs.value_of(wrecks[id].pool) > 0.5:
			var sc := maxf(d, 1.0) * (1.6 - fwd.dot((wrecks[id].pos - from).normalized()))
			if sc < best_score:
				best_score = sc
				best = ["wreck", id]
	for k in rock_info.size():
		var r: Dictionary = rock_info[k]
		if r.amount <= 0.01 or not asteroids.minable(k) or not same_sys(sys, int(r.get("system", -1))):
			continue
		var d: float = from.distance_to(arena.rocks[k][0]) - arena.rocks[k][1]
		if d < EconDefs.MINING_RANGE:
			var sc := maxf(d, 1.0) * (1.6 - fwd.dot((arena.rocks[k][0] - from).normalized()))
			if sc < best_score:
				best_score = sc
				best = ["rock", k]
	return best


@rpc("any_peer", "call_local", "reliable")
func toggle_mining(ship_id: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	var c = arena.crew.get(peer)
	if c == null or c.ship != ship_id or c.seat != "helm":
		return
	if mining_off.has(ship_id):
		mining_off.erase(ship_id)
	else:
		mining_off[ship_id] = true


# --- Bases: docking, unloading, refining, repairs ---------------------------------

func docked_base(s: Node) -> Node:
	if is_base(s) or not s.alive:
		return null
	for b in team_bases(s.team):
		if b.count_alive("dock") > 0 and same_sys(sys_of(b), sys_of(s)) and b.global_position.distance_to(s.global_position) < EconDefs.DOCK_RANGE + b.radius:
			return b
	return null


func _step_bases(delta: float) -> void:
	war.step(delta)
	for id in _sorted_ids():
		var s = arena.ships[id]
		if not s.alive or arena.team_out(s.team):
			continue
		Fabricator.step(self, s, delta)
		FabGear.step(s)
		WarheadDock.watch(s, arena)
		if is_base(s):
			_refine(s, delta)
			_mend_medbay(s, delta)
			BaseStaff.step(self, s, delta)
			continue
		var b := docked_base(s)
		if b == null:
			_say_unloaded(s)
			s.remove_meta("dock_load")
			s.remove_meta("dock_crates")
			s.remove_meta("dock_made")
			s.remove_meta("dock_waits")
			s.remove_meta("dock_did")
			s.remove_meta("dock_fuel")
			if arena.get("galaxy") != null:
				_fuel_from_hold(s)
			continue
		if not s.has_meta("dock_did"):
			_dock_did(s, "came")
		_unload(s, b, delta)
		_unload_rare(s, b)
		if time - float(s.get_meta("dock_did", {}).get("unload", time)) > SAY_UNLOADED:
			_say_unloaded(s)
		_fuel_at_dock(s)
		_rearm_at_dock(s)
		_load_made(s, b)
		_load_hold(s, delta)
		_dock_repair(s, b, delta)


## What a visit brought, once, when nothing more comes out of the hold (vision, 29
## Dec: the screen never said what a load was worth). The price is the base's own.
const SAY_UNLOADED := 1.5   # s without a piece
const UNLOADED_LEAST := 10.0
const UNLOADED := "UNLOADED · "

func _say_unloaded(s: Node) -> void:
	var brought: Dictionary = s.get_meta("dock_brought", {})
	s.remove_meta("dock_brought")
	if brought.is_empty() or brought.values().reduce(func(a, n): return a + n, 0.0) < UNLOADED_LEAST:
		return
	NextShip.unloaded(self, s.team, brought)
	var paid := NextShip.paid(self, s.team, brought)
	var words := unloaded_words(brought, home != null)
	for p in arena.crew:
		if arena.crew[p].ship == s.ship_id and BotBoard.person(arena.crew[p]):
			arena.notify_peer(p, words)
			if not paid.is_empty() and p == multiplayer.get_unique_id():
				view.load_paid(paid)
			elif not paid.is_empty() and multiplayer.get_peers().has(p):
				view.load_paid.rpc_id(p, paid)


static func unloaded_words(brought: Dictionary, sold: bool) -> String:
	var what := []
	var costs := 0.0
	for m in EconDefs.MATERIALS:
		if brought.get(m, 0.0) >= 0.5:
			what.append("%s %s" % [Items.num(brought[m]), EconDefs.MATERIALS[m].name])
			costs += roundf(brought[m]) * HomeMarket.price(m, true)
	return UNLOADED + " and ".join(what) + (" · would cost %s Scrip to buy" % Items.num(costs) if sold else "")


## The dock is unloading, arming or mending this ship right now (every screen
## hears it, DockSound).
func _dock_works(s: Node, what := "") -> void:
	s.set_meta("dock_works", time)
	_dock_did(s, "last")
	if what != "":
		_dock_did(s, what)


## When the dock last did what for this ship, for the crew's line (CrewLine).
func _dock_did(s: Node, what: String, value: Variant = null) -> void:
	var did: Dictionary = s.get_meta("dock_did", {})
	did[what] = time if value == null else value
	s.set_meta("dock_did", did)


## Base staff mend ONE medbay when a base has no working one, once the base is
## out of a fight (vision 2026-12-23). Nothing else repairs a base's own parts,
## so without this a team whose players are all dead could never wake again.
## Free, and only at the end of the job: a raid that starts again resets it.
var _mend := {}   # base ship_id -> seconds worked


func _mend_medbay(b: Node, delta: float) -> void:
	var i := -1
	var works := false
	for k in b.types.size():
		if Defs.family(b.types[k]) == "medbay" and not FieldPosts.planned(b, k):
			works = works or b.hp[k] > 0.0
			i = k if i < 0 else i
	if works:
		i = -1
	if i < 0 or ShipSystems.in_fight(b, arena) or _enemy_aboard(b):
		_mend.erase(b.ship_id)
		return
	if not _mend.has(b.ship_id):
		_tell_team(b.team, "BASE MEDBAY BROKEN: the base staff mend it in %d s" % roundi(_mend_time()))
	_mend[b.ship_id] = _mend.get(b.ship_id, 0.0) + delta
	if _mend[b.ship_id] >= _mend_time():
		_mend.erase(b.ship_id)
		b.set_module_hp.rpc(i, b.max_hp[i])
		_tell_team(b.team, "BASE MEDBAY WORKS AGAIN: mended by the base staff")
		arena.log_event("base_medbay_mended", {"team": b.team})


## Goods went into the store just now: every screen lets crates cross (CrateRun), one
## run a visit, for as long as something really goes over. [base, main material, when]
func _crates_run(s: Node, b: Node, m: String) -> void:
	var run: Array = s.get_meta("dock_crates", [])
	if run.is_empty():
		var held := {m: 0.0}
		for k in store().store(s.ship_id):
			if Items.material(k) != "":
				held[Items.material(k)] = held.get(Items.material(k), 0.0) + float(store().store(s.ship_id)[k])
		for o in held:
			if held[o] > held[m]:
				m = o
		run = [b.ship_id, m, time]
	run[2] = time
	s.set_meta("dock_crates", run)


## ship -> [base, material] of all whose load goes ashore right now.
func _crates_now() -> Dictionary:
	var out := {}
	for id in arena.ships:
		var run: Array = arena.ships[id].get_meta("dock_crates", [])
		if run.size() != 3:
			continue
		if time - run[2] < CRATES_GO_ON:
			out[id] = [run[0], run[1]]
		else:
			run.append("over")   # one run a visit, also when a crumb goes over later
	return out


const CRATES_GO_ON := 0.7   # s without a piece: the run is over


func _mend_time() -> float:
	return maxf(0.1, float(EconDefs.knob("econ_medbay_mend_time", EconDefs.MEDBAY_MEND_TIME)))


func _enemy_aboard(b: Node) -> bool:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.walk == b.ship_id and c.team != b.team and c.dead <= 0.0:
			return true
	return false


## Seconds until the staff have a base's medbay working, -1 when they are not
## at it. Every peer can ask (labels on the base's row).
func medbay_mend_left(base_id: int) -> float:
	if multiplayer.is_server():
		return _mend_time() - _mend[base_id] if _mend.has(base_id) else -1.0
	return float(view.snap.get("mend", {}).get(base_id, -1.0))


## Squares a refining base keeps free for refined output when ships unload ore.
const UNLOAD_RESERVE := 2


## Materials (ore and refined) move to the base; ammo and batteries stay.
func _unload(s: Node, b: Node, delta: float) -> void:
	var budget := EconDefs.UNLOAD_RATE * delta
	var st: Dictionary = store().store(s.ship_id)
	var stays := false
	for k in Items.ORDER:
		var m := Items.material(k)
		if m == "" or not st.has(k) or budget <= 0.0:
			continue
		var give: float = minf(st[k] - _along(s, k), budget)
		if Items.is_ore(k) and b.count_alive("refinery") > 0:
			# Keep a few squares free for the refinery's output, or a base
			# packed with ore stalls: no square left for what it refines.
			var free: int = store().squares_total(b) - store().squares_used(b)
			if free <= UNLOAD_RESERVE:
				var have: float = store().count(b, k)
				var partial: float = Items.squares_for(k, have) * Items.per_square(k) - have
				give = minf(give, partial)
		var n: float = store().put(b, k, give) if give > 0.0 else 0.0
		if n <= 0.0:
			stays = stays or st[k] - _along(s, k) >= 1.0
			continue
		store().take(s, k, n)
		s.remove_meta("hold_full")
		_dock_works(s, "unload")
		var brought: Dictionary = s.get_meta("dock_brought", {})
		brought[m] = brought.get(m, 0.0) + n
		s.set_meta("dock_brought", brought)
		if brought.values().reduce(func(a, q): return a + q, 0.0) >= UNLOADED_LEAST:   # no crate for a crumb that found room in a full store
			_crates_run(s, b, m)
		budget -= n
		if Items.is_ore(k):
			_count(s.team, "unloaded", n * EconDefs.MATERIALS[m].value)
	if stays:   # a full store takes no more: the crew's line says why the hold stays full
		_dock_did(s, "full_t")


## The dock fills the jump tank, paid in Volatiles. Before, a ship had fuel for
## its first two jumps and never again: the dock takes all Volatiles out of the
## hold, so nobody could "take Volatiles aboard" at home, and every later jump
## charged for a minute.
func _fuel_at_dock(s: Node) -> void:
	if arena.galaxy == null or int(jumps_left.get(s.ship_id, 0)) >= EconDefs.START_JUMPS:
		return
	var cost := {"volatiles": float(arena.galaxy.jump_volatiles(s))}
	if team_can_pay(s.team, cost):
		team_pay(s.team, cost)
		jumps_left[s.ship_id] = int(jumps_left.get(s.ship_id, 0)) + 1
		var got: Array = s.get_meta("dock_fuel", [0, 0.0])
		s.set_meta("dock_fuel", [got[0] + 1, got[1] + cost.volatiles])
		_dock_works(s, "fuel")


## Goods aboard for a delivery contract: neither the dock nor the tank takes them.
static func _along(s: Node, kind: String) -> float:
	return float(s.get_meta("take_along", {}).get(kind, 0.0))


## Goods from the base that a docked ship is to carry away (a delivery contract):
## the dock would else take them out of the hold again. Returns units loaded.
func load_along(s: Node, kind: String, n: float) -> float:
	var b := docked_base(s)
	if b == null or not Items.KINDS.has(kind):
		return 0.0
	n = minf(n - store().count(s, kind), minf(store().room_for(s, kind), store().count(b, kind)))
	if n <= 0.0:
		return 0.0
	return store().put(s, kind, store().take(b, kind, n))


## Loads the goods of one more contract; what is aboard for others stays.
func load_for(s: Node, q: Dictionary) -> void:
	var ids: Array = s.get_meta("take_along_for", []).duplicate()
	if not q.id in ids:
		ids.append(q.id)
	s.set_meta("take_along_for", ids)
	count_along(s)
	load_along(s, q.item, _along(s, q.item))


## Which contracts a ship carries goods for, and how much of each kind that is.
## The goods of one that is over are plain cargo again.
func count_along(s: Node) -> void:
	var ids := []
	var along := {}
	for id in s.get_meta("take_along_for", []):
		var q: Dictionary = merchants.quest(id)
		if not q.is_empty():
			ids.append(id)
			along[q.item] = float(along.get(q.item, 0.0)) + float(q.n)
	if ids.is_empty():
		s.remove_meta("take_along_for")
		s.remove_meta("take_along")
		return
	s.set_meta("take_along_for", ids)
	s.set_meta("take_along", along)


## LOAD on the shipyard's board of contracts: the goods of a delivery go into
## the ship you are in, while it lies at the dock.
@rpc("any_peer", "call_local", "reliable")
func request_contract_load(quest_id: int) -> void:
	if not multiplayer.is_server() or merchants == null:
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = multiplayer.get_unique_id()
	var c = arena.crew.get(peer)
	var q: Dictionary = merchants.quest(quest_id)
	if c == null or q.get("kind", "") != "deliver":
		return
	var s = arena.ships.get(c.ship)
	var why := load_why(s, q.item, q.n)
	if why == "":
		load_for(s, q)
	_answer(peer, "%d %s aboard for the contract" % [int(q.n), Items.label(q.item)] if why == "" else "Not loaded: %s" % why, why == "")


## Why a delivery's goods cannot go aboard right now, "" = they can. Every peer.
func load_why(s: Node, item: String, n: float) -> String:
	if s == null or is_base(s):
		return "be in a ship at the dock"
	var b := docked_base(s)
	if b == null:
		return "your ship is not at the dock"
	if store().count(b, item) + 0.001 < n:
		return "the base has %d" % int(store().count(b, item))
	if store().room_for(s, item) + 0.001 < n:
		return "no room aboard"
	return ""


## A base with a working fabricator takes the rare matter it can use, so a
## pilot who only docks still gets plates. Without one it stays aboard.
func _unload_rare(s: Node, b: Node) -> void:
	if b.count_alive(Fabricator.PART) == 0:
		return
	for kind in Fabricator.RECIPES:
		if kind in Fabricator.ASK_FIRST:
			continue   # never used up unasked, and an unshielded base cannot hold strange matter
		var n: float = store().put(b, kind, store().count(s, kind))
		if n > 0.0:
			_dock_works(s, "unload")
		store().take(s, kind, n)


## Meta "dock_made": {kind: n} that came out of the base's store on this visit.
func _load_made(s: Node, b: Node) -> void:
	var came := FabGear.at_dock(s, b, arena._has_human(s.ship_id))
	s.set_meta("dock_waits", FabGear.waiting(s, b))
	if came.is_empty():
		return
	var all: Dictionary = s.get_meta("dock_made", {}).duplicate()
	for kind in came:
		all[kind] = int(all.get(kind, 0)) + int(came[kind])
	s.set_meta("dock_made", all)
	_dock_works(s, "arm")


func _refine(b: Node, delta: float) -> void:
	var tiles: int = b.count_alive("refinery")
	var rate: float = tiles * EconDefs.REFINE_PER_TILE * delta
	# Each refinery holds one square of ore inside it (Cosmoteer factories
	# hold their input). Pulling a whole square out frees a storage square,
	# so a base stuffed with ore can always make room for refined output.
	var buf: Dictionary = b.get_meta("refine_buf", {})
	var cap: float = tiles * Items.per_square(Items.ore("ferrite"))
	for m in EconDefs.MATERIALS:
		var have: float = buf.get(m, 0.0)
		var pull: float = minf(cap - have, store().count(b, Items.ore(m)))
		if pull > 0.0 and (have <= 0.0 or pull >= 1.0):
			store().take(b, Items.ore(m), pull)
			have += pull
		var n: float = minf(rate, have)
		if n > 0.0:
			n = store().put(b, m, n, true)
			have -= n
			rate -= n
			_count(b.team, "refined", n * EconDefs.MATERIALS[m].value)
		buf[m] = have
	b.set_meta("refine_buf", buf)


## Docked ships get destroyed and ghost parts rebuilt from the base's storage
## at the printing rate (20 value per second), damaged parts patched for free.
## Not in a fight: then the dock's one arm is all (MatchRules._step_repairs, one
## part at a time), and lost parts wait. A Vanguard at half was whole after 13 s
## in the middle of a raid (measured and changed 28 Dec 2026, vision).
func _dock_repair(s: Node, b: Node, delta: float) -> void:
	if s.battle_left > 0.0 or b.battle_left > 0.0:
		return
	var yard := RefitYard.at_work(self, s.ship_id)
	for i in s.types.size():
		if yard and s.raising.has(i):
			continue   # begun by hand: the person or the yard goes on, one touch in each room is no shortcut
		if s.hp[i] > 0.0 and s.hp[i] < s.max_hp[i]:
			s.heal_module(i, EconDefs.DOCK_REPAIR_HP * delta)
			_dock_works(s, "mend")
	if yard:
		return   # the yard builds its new parts first
	for i in s.types.size():
		if s.hp[i] > 0.0:
			continue
		var cost := EconDefs.part_cost(s.types[i])
		var paid := _rebuild_paid.has(Vector2i(s.ship_id, i))   # by the crew's own start on it, or by a change at the yard
		if not paid and not team_can_pay(s.team, cost):
			_dock_did(s, "short", _short_of(s.team, cost))
			_dock_did(s, "short_t")
			return
		_dock_works(s, "mend")
		_dock_work[s.ship_id] = _dock_work.get(s.ship_id, 0.0) + EconDefs.print_rate() * delta
		if _dock_work[s.ship_id] >= EconDefs.value_of(cost):
			_dock_work[s.ship_id] = 0.0
			if not paid:
				team_pay(s.team, cost)
			s.set_module_hp.rpc(i, s.max_hp[i])
		return


## Crew rebuilding a destroyed or ghost part in the field pay its recipe once,
## from the ship's own cargo (or the base storage when docked). by_team: whose
## crew does it; only a wreck needs it, since anyone may rebuild that.
func allow_rebuild(s: Node, i: int, by_team := -1) -> bool:
	if FieldPosts.planned(s, i):
		return false   # bought as a whole at the post
	if Hulk.is_wreck(s):
		return _wreck_rebuild(s, i, by_team, true)
	if is_base(s):
		var key0 := Vector2i(s.ship_id, i)
		if _rebuild_paid.has(key0):
			return true
		var c0 := EconDefs.part_cost(s.types[i])
		if team_can_pay(s.team, c0):
			team_pay(s.team, c0)
			_rebuild_paid[key0] = true
			return true
		return false
	var key := Vector2i(s.ship_id, i)
	if _rebuild_paid.has(key):
		return true
	var cost := _build_cost(s, i)
	var paid := ship_pay(s.ship_id, cost)
	if not paid and docked_base(s) and team_can_pay(s.team, cost):
		team_pay(s.team, cost)
		paid = true
	if paid:
		_rebuild_paid[key] = true
	return paid


## Read-only twin of allow_rebuild for labels ("LOST: not enough parts to
## rebuild"): true when the part is already paid for or the ship (or, docked,
## its team's base) holds the recipe. Pays nothing; safe on every peer.
func can_rebuild(s: Node, i: int, by_team := -1) -> bool:
	if i < 0 or i >= s.types.size() or FieldPosts.planned(s, i):
		return false
	if Hulk.is_wreck(s):
		return _wreck_rebuild(s, i, by_team, false)
	if _is_paid(Vector2i(s.ship_id, i)):
		return true
	var cost := _build_cost(s, i)
	if is_base(s):
		return team_can_pay(s.team, cost)
	if can_pay(hold(s.ship_id).ref, cost):
		return true
	return docked_base(s) != null and team_can_pay(s.team, cost)


## What `team` pays for a destroyed part of wreck s: its builders the recipe,
## anyone else more (specs/economy-medbay-and-hulk-pay.md, B2).
func rebuild_cost(s: Node, i: int, team: int) -> Dictionary:
	var cost := EconDefs.part_cost(s.types[i]).duplicate()
	if Hulk.is_wreck(s) and team != builder_team(s):
		var mult := float(EconDefs.knob("capture_rebuild_mult", EconDefs.CAPTURE_REBUILD_MULT))
		for m in cost:
			cost[m] *= mult
	return cost


## Whose storage pays for a wreck, in this order (B3): the wreck's own hold,
## the team's ships within dock range, nearest first, then its base in range.
func _wreck_payers(s: Node, team: int) -> Array:
	var ships := []
	var bases := []
	for id in _sorted_ids():
		var o = arena.ships[id]
		if o == s or not o.alive or o.team != team or not same_sys(sys_of(o), sys_of(s)):
			continue
		if o.global_position.distance_to(s.global_position) > EconDefs.DOCK_RANGE + o.radius + s.radius:
			continue
		(bases if is_base(o) else ships).append(o)
	ships.sort_custom(func(a, b): return a.global_position.distance_squared_to(s.global_position) < b.global_position.distance_squared_to(s.global_position))
	return [s] + ships + bases


## Pays for one part of a wreck (or only says whether it could). The payers add
## up. A part once paid stays paid, whoever paid it (B4).
func _wreck_rebuild(s: Node, i: int, team: int, pay: bool) -> bool:
	var key := Vector2i(s.ship_id, i)
	if _is_paid(key):
		return true
	if team < 0:
		return false
	var left := rebuild_cost(s, i, team)
	var takes := []
	for o in _wreck_payers(s, team):
		for m in left:
			var n: float = minf(left[m], store().count(o, m))
			if n > 0.0:
				takes.append([o, m, n])
				left[m] -= n
	for m in left:
		if left[m] > 0.001:
			return false
	if pay:
		for t in takes:
			store().take(t[0], t[1], t[2])
		_count(team, "wreck_spent", EconDefs.value_of(rebuild_cost(s, i, team)))
		_rebuild_paid[key] = true
	return true


## Host: the live list. Clients: the snapshot's, so their label is as true.
func _is_paid(key: Vector2i) -> bool:
	if multiplayer.is_server():
		return _rebuild_paid.has(key)
	return view != null and key in view.snap.get("paid", [])


func _clear_paid() -> void:
	for k in _rebuild_paid.keys():
		var s = arena.ships.get(k.x)
		if s == null or s.hp[k.y] > 0.0:
			_rebuild_paid.erase(k)


# --- Ammo ----------------------------------------------------------------------------
# Guns hold their own rounds (weapons branch, Supply): they fire only from
# that built-in store, crew carry shells and rockets into it (Storage sinks),
# and docks fill it, paid per round.

## Rounds a gun type holds when full.
static func full_rounds(t: String) -> float:
	return Supply.capacity(t) if Supply.kind(t) == "ammo" else 0.0


func _rearm_at_dock(s: Node) -> void:
	# Guns with built-in ammo storage (weapons branch): paid per round.
	for i in s.types.size():
		if not EconDefs.AMMO.has(s.types[i]) or s.hp[i] <= 0.0:
			continue
		var cost: Dictionary = EconDefs.AMMO[s.types[i]].cost
		while s.ammo_room(i) > 0 and team_can_pay(s.team, cost):
			if s.load_ammo(i, 1) < 1:
				break
			_dock_works(s, "arm")
			team_pay(s.team, cost)
	BayDrones.refill(s, team_can_pay.bind(s.team), team_pay.bind(s.team))


## Spare rounds a dock puts into this ship's hold: {"shell": n, "rocket": n}.
## A miner carries none, its hold is for ore. Same on every peer.
func spares_for(s: Node) -> Dictionary:
	return {} if "mining" in s.types else store().dock_targets(s)


## Material price of one spare round of a kind for this ship: what its guns'
## rounds cost, averaged by how fast each fires, but cheap bulk: a full load
## costs at most SPARES_SHARE of the ship's own value (vision 23 Dec).
func spare_cost(s: Node, kind: String) -> Dictionary:
	var want := spares_for(s)
	var full := 0.0
	for k in want:
		full += want[k] * EconDefs.value_of(_gun_round_cost(s, k))
	var out := _gun_round_cost(s, kind)
	if full > 0.0:
		if not s.has_meta("design_value"):
			s.set_meta("design_value", EconDefs.design_value(s.design))
		var f := minf(1.0, EconDefs.SPARES_SHARE * float(s.get_meta("design_value")) / full)
		for m in out:
			out[m] *= f
	return out


static func _gun_round_cost(s: Node, kind: String) -> Dictionary:
	var sum := 0.0
	var out := {}
	for t in s.types:
		if Supply.ammo_kind(t) == kind and EconDefs.AMMO.has(t):
			var w: float = 1.0 / float(Defs.WEAPONS[Defs.MODULES[t].weapon].charge)
			sum += w
			EconDefs.add_to(out, EconDefs.AMMO[t].cost, w)
	for m in out:
		out[m] /= sum
	return out


## The dock fills the hold with spare rounds, paid per round, once the guns
## are full (vision 23 Dec: before, nothing in a galaxy match ever put a round
## into a hold). The team keeps DOCK_RESERVE for its next ship.
## Meta "dock_load": [shells, missiles, {material: paid}, 1 = store too low].
func _load_hold(s: Node, delta: float) -> void:
	var want := spares_for(s)
	if want.is_empty():
		return
	var got: Array = s.get_meta("dock_load", [0, 0, {}, 0])
	var due: float = float(s.get_meta("dock_load_due", 0.0)) + EconDefs.DOCK_ROUNDS_PER_S * delta
	got[3] = 0
	for kind in want:
		var cost := spare_cost(s, kind)
		while not cost.is_empty() and store().count(s, kind) + 1.0 <= want[kind] + 0.001 and store().room_for(s, kind) >= 1.0:
			if EconDefs.value_of(team_refined(s.team)) - EconDefs.value_of(cost) < EconDefs.DOCK_RESERVE or not team_can_pay(s.team, cost):
				got[3] = 1
				break
			_dock_works(s, "arm")
			if due < 1.0:
				break
			due -= 1.0
			team_pay(s.team, cost)
			store().put(s, kind, 1.0)
			got[0 if kind == "shell" else 1] += 1
			EconDefs.add_to(got[2], cost)
	s.set_meta("dock_load_due", minf(due, 1.0))
	s.set_meta("dock_load", got)


## The dock line about spare rounds: [words, {material: paid} to show after
## them, true = trouble], or [] when there is nothing to say.
static func load_words(got: Array) -> Array:
	if got.is_empty():
		return []
	if got[3]:
		return ["Store too low for spare rounds (keeps %d for a new ship)" % EconDefs.DOCK_RESERVE, {}, true]
	var bits := []
	if got[0] > 0:
		bits.append("%d spare shell%s" % [got[0], "" if got[0] == 1 else "s"])
	if got[1] > 0:
		bits.append("%d spare missile%s" % [got[1], "" if got[1] == 1 else "s"])
	return [] if bits.is_empty() else [" and ".join(bits) + " loaded for", got[2], false]


func ammo_summary(s: Node) -> Vector2i:
	var out := Vector2i.ZERO
	for i in s.types.size():
		if Supply.kind(s.types[i]) == "ammo" and s.hp[i] > 0.0:
			out += Supply.shots_left(s, i)
	return out


# --- Printing ------------------------------------------------------------------------

## The team's shipyard: a base with a working yard.
func yard_of(team: int) -> Node:
	for b in team_bases(team):
		if b.count_alive("yard") > 0:
			return b
	return null


## The yard a job is printed at. Each yard builds one ship at a time; a job
## whose yard is lost moves to the team's oldest working one, or waits.
func yard_for(j: Dictionary) -> Node:
	var y = arena.ships.get(int(j.get("yard", 0)))
	if y == null or y.team != j.team or not is_base(y) or y.count_alive("yard") == 0:
		y = yard_of(j.team)
		j["yard"] = y.ship_id if y else 0
	return y


## What a design costs and how much of it the team can pay right now.
func quote(team: int, design_name: String) -> Dictionary:
	return quote_design(team, DesignLib.get_design(design_name))


func quote_design(team: int, d: Dictionary) -> Dictionary:
	return quote_bill(team, bill_of(d))


## What a design costs, part by part: never changes while the design does not.
## The yard keeps it, so asking what the store pays of it is cheap.
func bill_of(d: Dictionary) -> Dictionary:
	d = DesignLib.flying(d)
	var cost := EconDefs.design_cost(d)
	var value := EconDefs.value_of(cost)   # of the parts: what the yard works on
	var fuel := 0.0
	if arena.get("galaxy") != null:
		fuel = float(EconDefs.START_JUMPS * Galaxy.jump_volatiles_of(MatchRules.with_jump_drive(d).cells.size()))
		EconDefs.add_to(cost, {"volatiles": fuel})
	return {"cost": cost, "value": value, "parts": _bill_parts(d), "fuel": fuel}


## The one wording for a tank the store cannot fill: yard, notice and dock line.
static func unfilled_words(jumps: int, lack: float) -> String:
	return "JUMP TANK %s: %d Volatiles short" % ["EMPTY" if jumps <= 0 else "HALF FULL", ceili(lack)]


## How a ship of this bill will leave the yard, and what the store lacks for a
## full jump tank: [jumps, Volatiles]. The tank comes last, after all parts, and
## never holds an order back (vision, 29 Dec).
static func tank_of(cost: Dictionary, fuel: float, have: Dictionary) -> Array:
	var lack := clampf(float(cost.get("volatiles", 0.0)) - float(have.get("volatiles", 0.0)), 0.0, fuel)
	return [EconDefs.START_JUMPS if lack <= 0.01 else int((fuel - lack) / fuel * EconDefs.START_JUMPS + 0.001), lack]


func quote_bill(team: int, bill: Dictionary) -> Dictionary:
	var plan := _plan_bill(team, bill.parts)
	return {"have": team_refined(team), "value": bill.value, "time": EconDefs.print_time(bill.value), "cost": bill.cost.duplicate(), "fuel": bill.fuel,
		"ghosts": plan.ghosts.size(), "later": plan.later, "ok": plan.ok, "full": plan.ghosts.is_empty() and plan.ok}


## [[cell index or -1 for a door, cost, critical?, part]], in the order they are paid.
func _bill_parts(d: Dictionary) -> Array:
	var free_hatch := true   # as in EconDefs.design_cost, or the price shown would not be enough
	var order: Array = []
	for i: int in EconDefs.print_order(d)[0]:
		if i >= 0 and d.cells[i][0] == "hatch" and free_hatch:
			free_hatch = false
			continue
		order.append(i)
	return order.map(func(i): return [-1, EconDefs.part_cost("door"), true, ""] if i < 0 else [i, _part_cost_full(d.cells[i][0]), d.cells[i][0] in EconDefs.CRITICAL, d.cells[i][0]])


## Which parts the team can pay, critical ones first. The yard prints them in
## this order and waits at the first it cannot pay, so nothing after that one
## stands on a ship launched now. ok = false when even the helm, reactor and
## thrusters are out of reach.
func _plan_bill(team: int, parts: Array) -> Dictionary:
	var have := team_refined(team)
	var ghosts := []
	var later := []
	var ok := true
	for p: Array in parts:
		if ghosts.is_empty() and ok and can_pay(have, p[1]):
			for m in p[1]:
				have[m] -= p[1][m]
			continue
		if p[0] >= 0:
			ghosts.append(p[0])
			later.append(p[3])
		ok = ok and not p[2]
	return {"ghosts": ghosts, "ok": ok, "later": later}


## Client or host: ask the team's yard to print a design (every PRINT button
## goes through here).
## A ship of your own (not a preset) travels as its ship code, so a host
## that does not have the file can print it (cold run 4, LAN).
var last_refused := ""   # the last ship code the host refused, and why (guard test)


func ask_print(design_name: String) -> void:
	if DesignLib.is_preset(design_name) or not DesignLib.has(design_name):
		request_print.rpc_id(1, design_name)
	else:
		request_print_code.rpc_id(1, DesignLib.to_code(DesignLib.get_design(design_name)))


## Host: a player's own ship, as a ship code. Checked as the builder checks
## a ship's code; a refused one is answered with the reason, never dropped
## silently. A ship with a STOP is printed: the builder has asked ("Print
## anyway"), and a warning never blocks (G). It used to be turned down here.
@rpc("any_peer", "call_local", "reliable")
func request_print_code(code: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	var c = arena.crew.get(peer)
	if c == null or arena.team_out(int(c.team)):   # a team that is out only watches
		return
	var got: Array = DesignLib.from_code_checked(code, true)
	var d: Dictionary = got[0]
	if d.is_empty():
		var why := str(got[1])
		last_refused = "The yard can't print this ship. %s%s" % [why[0].to_upper() + why.substr(1), "" if why.ends_with(".") else "."]
		_answer(peer, last_refused, false)
		return
	var who := str(Net.players.get(peer, Net.NAMELESS))
	var key := DesignLib.take_remote(d, who)
	if order_print(c.team, key, peer) and not DesignLib.is_preset(key):
		_share_design(int(c.team), key, who, peer)


## TEAM DESIGNS (vision 2026-12-23): every ship a player's own design was
## printed from, for their team's yard. Name here -> maker, on each PC.
var team_designs := {}
var _shared: Array = []               # host: [team, name, maker, peer, code]


func _share_design(team: int, key: String, who: String, peer: int) -> void:
	var row := [team, key, who, peer, DesignLib.to_code(DesignLib.get_design(key))]
	for x in _shared:
		if x[0] == team and x[1] == key:
			if x[4] == row[4]:
				return
			_shared.erase(x)   # the host changed their ship: the team gets the new one too
			break
	_shared.append(row)
	for p in arena.crew:
		if arena.crew[p].team == team:
			_send_design(p, row)


func _send_design(p: int, row: Array) -> void:
	if p != row[3] and (p == multiplayer.get_unique_id() or p in multiplayer.get_peers()):
		_team_design.rpc_id(p, row[2], row[4])


## A yard opens: what the team printed before you joined or changed sides.
@rpc("any_peer", "call_local", "reliable")
func ask_team_designs() -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	var c = arena.crew.get(peer)
	if c == null:
		return
	for x in _shared:
		if x[0] == int(c.team):
			_send_design(peer, x)


@rpc("authority", "call_local", "reliable")
func _team_design(who: String, code: String) -> void:
	var got: Array = DesignLib.read_code(code)
	if got[1] == "":
		team_designs[DesignLib.take_remote(got[0], who)] = who


@rpc("any_peer", "call_local", "reliable")
func request_print(design_name: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	var c = arena.crew.get(peer)
	if c == null or arena.team_out(int(c.team)):   # a team that is out only watches
		return
	if not DesignLib.has(design_name):
		_answer(peer, "The yard can't print %s: the host does not have that ship." % design_name, false)
		return
	order_print(c.team, design_name, peer)


## Share of a wreck's material m a salvager gets back. Hull and parts pay by
## who built the ship; cargo and loaded ammo by who owned it when it died
## (vision 2026-12-23: a captor's own ore must not shrink for a reason nobody
## can see). The two are cut in proportion, so the mix stays the same however
## much was already taken.
func wreck_rate(salvager_team: int, w: Dictionary, m: String) -> float:
	if w.get("base", false):
		# The same for everyone, its owner included: blowing up your old base
		# must not pay for the next one (vision 23 Dec).
		return float(EconDefs.knob("econ_salvage_enemy", EconDefs.SALVAGE_ENEMY))
	return lerpf(salvage_rate(salvager_team, w.team), salvage_rate(salvager_team, int(w.get("cargo_team", w.team))),
		float(w.get("cargo_part", {}).get(m, 0.0)))


## The team that built a ship, however often it changed hands. Its wreck pays
## by this team, so nobody takes a ship to scrap it at the own-wreck rate.
static func builder_team(s: Node) -> int:
	return int(s.get_meta("built_by", s.team))


func salvage_rate(salvager_team: int, wreck_team: int) -> float:
	if wreck_team < 0:
		return float(EconDefs.knob("econ_salvage_derelict", EconDefs.SALVAGE_DERELICT))
	if salvager_team == wreck_team:
		return float(EconDefs.knob("econ_salvage_own", EconDefs.SALVAGE_OWN))
	return float(EconDefs.knob("econ_salvage_enemy", EconDefs.SALVAGE_ENEMY))


const NO_BASES := "A yard prints ships, not bases: this design has a dock and no thrusters."

## Paid print at the team's yard, one at a time per team. The frame grows
## part by part (critical parts first) at 20 value per second, each part paid
## from storage as it is built, so a Behemoth can be printed from income that
## would never fit in the bays at once. "Launch now" flies it as soon as the
## helm, reactor and thrusters exist; the rest stay ghost parts.
func order_print(team: int, design_name: String, peer := -1) -> bool:
	if yard_of(team) == null:
		_answer(peer, "No shipyard: your team needs a base with a yard.", false)
		return false
	var d := DesignLib.flying(DesignLib.get_design(design_name))
	if base_design(d):
		_answer(peer, NO_BASES, false)
		return false
	var by := EconDefs.print_order(d)
	var order: Array = by[0]
	var core: int = by[1]
	var costs := []
	var free_hatch := true   # G: the first outer hatch per ship is free (as in EconDefs.design_cost)
	for i in order:
		if i >= 0 and d.cells[i][0] == "hatch" and free_hatch:
			free_hatch = false
			costs.append({})
			continue
		costs.append(EconDefs.part_cost("door") if i < 0 else _part_cost_full(d.cells[i][0]))
	var total := EconDefs.design_value(d)
	# At the yard of the base you stand in, else at the oldest.
	var at = arena.ships.get(int(arena.crew.get(peer, {}).get("walk", 0)))
	prints.append({"team": team, "yard": at.ship_id if at != null else 0, "design": design_name, "data": d, "peer": peer, "free": false, "order": order, "costs": costs,
		"core": core, "next": 0, "work": 0.0, "paid": 0.0, "value": total, "launch": false,
		"left": EconDefs.print_time(total), "total": EconDefs.print_time(total), "started": false, "fuel": bill_of(d).fuel})
	_answer(peer, "", true)
	return true


## The builder's FIT IT TO MY SHIP: the drawing for the ship you sit in (RefitYard).
@rpc("any_peer", "call_local", "reliable")
func request_refit(ship_id: int, code: String, all := false, renamed := false) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = multiplayer.get_unique_id()
	var c = arena.crew.get(peer)
	if c == null or arena.team_out(int(c.team)):   # a team that is out only watches
		return
	var got: Array = DesignLib.from_code_checked(code, true)
	var why := str(got[1]) if got[0].is_empty() else RefitYard.order(self, peer, ship_id, got[0], all, renamed)
	last_refused = why
	_answer(peer, "" if why == "" else "The yard can't change your ship. %s" % why, why == "")


## CALL IT OFF: a change of the ship that has not begun.
@rpc("any_peer", "call_local", "reliable")
func request_refit_off(ship_id: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = multiplayer.get_unique_id()
	var why := RefitYard.call_off(self, peer, ship_id)
	_answer(peer, why, why == "")


## A FIELD POST KIT: printed in even slices, never launched half done.
func order_kit(team: int, peer := -1) -> bool:
	if posts == null or yard_of(team) == null:
		_answer(peer, "No shipyard: your team needs a base with a yard.", false)
		return false
	var order := range(20)
	var at = arena.ships.get(int(arena.crew.get(peer, {}).get("walk", 0)))
	prints.append({"team": team, "yard": at.ship_id if at != null else 0, "design": Items.label(FieldPost.KIT), "peer": peer, "free": false,
		"order": order, "costs": order.map(func(_k): return FieldPost.cost_of(FieldPost.KIT_VALUE / order.size())),
		"core": order.size(), "next": 0, "work": 0.0, "paid": 0.0, "value": FieldPost.KIT_VALUE, "launch": false, "kit": true,
		"left": EconDefs.print_time(FieldPost.KIT_VALUE), "total": EconDefs.print_time(FieldPost.KIT_VALUE), "started": false})
	_answer(peer, "", true)
	return true


## Everything a player does with a field post: "print" a kit, "load" it at the
## yard, "unfold" it (both from the helm), "buy" an addition at the post.
@rpc("any_peer", "call_local", "reliable")
func post_action(what: String, post_id := 0, addition := "") -> void:
	if not multiplayer.is_server() or posts == null:
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = multiplayer.get_unique_id()
	var c = arena.crew.get(peer)
	if c == null or arena.team_out(int(c.team)):   # a team that is out only watches
		return
	if what == "print":
		order_kit(c.team, peer)
		return
	var s = arena.ships.get(c.ship)
	if what in ["load", "unfold"]:
		if s == null or not s.alive or s.team != c.team or c.get("seat", "") != "helm":
			return
		var why: String = posts.load_kit(s) if what == "load" else posts.unfold_refusal(s)
		if why != "":
			_answer(peer, "FIELD POST: " + why, false)
		elif what == "unfold":
			posts.unfold(s)
		return
	var p = arena.ships.get(post_id)
	if what == "buy" and p != null and p.alive and p.team == c.team and p.has_meta("post") \
			and (c.get("walk", 0) == post_id or (s != null and docked_base(s) == p)):
		posts.buy(p, addition)


## Any crew member docked at their Outpost or in it adds to it (Roof).
@rpc("any_peer", "call_local", "reliable")
func add_to_base(base_id: int, what: String) -> void:
	if not multiplayer.is_server() or roof == null:
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = multiplayer.get_unique_id()
	var c = arena.crew.get(peer)
	var b = arena.ships.get(base_id)
	if c == null or b == null or not b.alive or b.team != c.team:
		return
	var s = arena.ships.get(c.ship)
	if c.get("walk", 0) != base_id and (s == null or docked_base(s) != b):
		return
	var why := roof.refusal(b, what)
	if why != "":
		_tell(peer, "Your Outpost: " + why)
		return
	roof.buy(b, what)


## What a person pays who builds part i. In the yard the same as the yard: a new gun
## comes with its rounds (29 Dec: by hand they were a present).
func _build_cost(s: Node, i: int) -> Dictionary:
	if s.ghost[i] and not s.part_gone(i) and (RefitYard.at_work(self, s.ship_id) or RefitYard.in_yard(s)):
		return _part_cost_full(s.types[i])
	return EconDefs.part_cost(s.types[i])


func _part_cost_full(t: String) -> Dictionary:
	var c := EconDefs.part_cost(t)
	if EconDefs.AMMO.has(t):
		EconDefs.add_to(c, EconDefs.AMMO[t].cost, full_rounds(t))
	return c


@rpc("any_peer", "call_local", "reliable")
func launch_print(index: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	var c = arena.crew.get(peer)
	if c != null and not arena.team_out(int(c.team)) and index >= 0 and index < prints.size() and prints[index].team == c.team and not prints[index].free:
		prints[index].launch = true


func launch_now(team: int, design_name: String) -> void:
	for j in prints:
		if j.team == team and j.design == design_name and not j.free:
			j.launch = true
			return


@rpc("any_peer", "call_local", "reliable")
func cancel_print(index: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	var c = arena.crew.get(peer)
	if c == null or arena.team_out(int(c.team)) or index < 0 or index >= prints.size():
		return
	var j: Dictionary = prints[index]
	if j.team != c.team or j.free or j.started:
		return  # Parts already built are paid for: no refunds.
	prints.remove_at(index)
	if j.has("refit"):
		RefitYard.give_back(self, j, yard_for(j))


## What each yard is at: ship_id -> [printing (false = its material is short), prints finished].
var yards_at := {}   # base -> [the press runs, prints and changes done, old rooms lifted off (RefitYard)]


var held_owed := {}   # team -> {kind: units} a changed ship's old hold left without room anywhere
var _held_t := 0.0


func _step_prints(delta: float) -> void:
	_held_t += delta
	if _held_t >= 1.0:
		_held_t = 0.0
		if not held_owed.is_empty():
			RefitYard.pay_held(self)
	var busy := {}
	for id in yards_at:
		yards_at[id][0] = false
	for j in prints.duplicate():
		if arena.team_out(j.team):
			prints.erase(j)
			continue
		if j.free:
			j.left -= delta
			if j.left <= 0.0:
				prints.erase(j)
				_finish(j)
			continue
		var yard := yard_for(j)
		if yard == null or busy.has(yard.ship_id):
			continue   # no working yard: it waits
		if j.has("refit"):
			if RefitYard.step(self, j, yard, delta):
				busy[yard.ship_id] = true
				yards_at.get_or_add(yard.ship_id, [false, 0, 0])[0] = j.short == ""
			continue
		busy[yard.ship_id] = true
		j.work = minf(j.work + EconDefs.print_rate() * delta, EconDefs.print_rate() * 2.0 + _next_value(j))
		j.short = ""
		while j.next < j.order.size():
			var c: Dictionary = j.costs[j.next]
			var v := EconDefs.value_of(c)
			if j.work < v:
				break
			if not team_can_pay(j.team, c):
				j.short = _short_of(j.team, c)
				break
			team_pay(j.team, c)
			j.work -= v
			j.paid += v
			j.next += 1
			if not j.started:
				j.started = true
				arena.log_event("print_started", {"team": j.team, "design": j.design, "value": j.value})
		j.left = EconDefs.print_time(j.value - j.paid)
		var at: Array = yards_at.get_or_add(yard.ship_id, [false, 0, 0])
		at[0] = j.short == ""
		var done: bool = j.next >= j.order.size()
		if done or (j.launch and j.next >= j.core):
			j.ghosts = j.order.slice(j.next)
			prints.erase(j)
			at[1] += 1
			if j.get("kit", false):
				posts.kits[yard.ship_id] = int(posts.kits.get(yard.ship_id, 0)) + 1
				_tell_team(j.team, "FIELD POST KIT ready at your shipyard: dock a ship with an empty storage room and load it")
				continue
			_finish(j)


## The material a print waits for: the one most of the part is short of.
func _short_of(team: int, c: Dictionary) -> String:
	var have := team_refined(team)
	var worst := ""
	var gap := 0.0
	for m in c:
		if float(c[m]) - float(have.get(m, 0.0)) > gap:
			gap = float(c[m]) - float(have.get(m, 0.0))
			worst = m
	return worst


## What the store does not hold of the rest of each print: [{kind: units}], as
## `prints`. A print takes from the store what the ones before it leave.
func print_lacks() -> Array:
	var have := {}   # team -> what is left of its store
	var out := []
	for j in prints:
		var lack := {}
		if j.has("costs"):
			if j.has("refit"):   # its goods are set aside as they come
				j["rest"] = RefitYard.rest(self, j)
			elif j.get("rest_at", -1) != j.next:   # summed once per part built
				j["rest_at"] = j.next
				j["rest"] = {}
				for c in j.costs.slice(j.next):
					EconDefs.add_to(j.rest, c)
				EconDefs.add_to(j.rest, {"volatiles": float(j.get("fuel", 0.0))})   # the full jump tank comes last
			var store_has: Dictionary = have.get_or_add(j.team, team_refined(j.team).duplicate())
			for m in j.rest:
				var n := float(j.rest[m]) - float(store_has.get(m, 0.0))
				store_has[m] = maxf(0.0, -n)
				if n > 0.01:
					lack[m] = ceilf(n - 0.001)
		out.append(lack)
	return out


## The button at a frame that lacks something: buys it at the base's market.
## `design` = the name on the row, in case the queue moved on.
@rpc("any_peer", "call_local", "reliable")
func request_frame_rest(index: int, design: String) -> void:
	if not multiplayer.is_server() or home == null:
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = multiplayer.get_unique_id()
	var c = arena.crew.get(peer)
	if c == null or index < 0 or index >= prints.size() or prints[index].team != c.team or prints[index].design != design:
		return
	var got: Dictionary = home.buy_lack(c.team, print_lacks()[index], str(prints[index].get("short", "")))
	_answer(peer, "Bought %s for the %s" % [", ".join(got.keys().map(func(m): return "%s %s" % [Items.num(got[m]), Items.label(m)])), design] if not got.is_empty()
		else "Not enough Scrip or storage room", not got.is_empty())


func _next_value(j: Dictionary) -> float:
	if j.has("works"):   # a change: a moved part is work without a price
		return j.works[j.next] if j.next < j.works.size() else 0.0
	return EconDefs.value_of(j.costs[j.next]) if j.next < j.costs.size() else 0.0


## The ship as it was ordered. Never by name alone: the host may have saved a
## changed ship under that name since, and "order" counts this one's parts.
func _drawn(j: Dictionary) -> Dictionary:
	return j.data.duplicate(true) if j.has("data") else DesignLib.flying(DesignLib.get_design(j.design))


func _finish(j: Dictionary) -> void:
	var yard := yard_for(j)
	# The two start places are the arena's; teams 3 and 4 play only with a yard.
	# (Without the modulo their paid ships never came out.)
	var at: Vector3 = arena.TEAM_SPAWNS[j.team % 2]
	var yaw: float = arena.TEAM_YAW[j.team % 2]
	if yard:
		yaw = yard.rotation.y
		var d := _drawn(j)
		var r := 6.0
		for c in d.cells:
			r = maxf(r, Vector3(c[1], c[2], c[3]).length() * ShipScript.CELL + 4.0)
		# Out of the yard's front, side by side so prints never overlap.
		var fwd: Vector3 = -yard.global_basis.z
		var side: Vector3 = yard.global_basis.x
		var slot := 0
		at = yard.global_position + fwd * (yard.radius + r + 12.0)
		while _crowded(at, r, sys_of(yard)) and slot < 12:
			slot += 1
			at = yard.global_position + fwd * (yard.radius + r + 12.0) + side * (slot - 6) * (r * 2.0 + 6.0)
	# Unbuilt parts launch as ghosts (planned, hp 0); a dock or the crew
	# builds them later.
	var data := _drawn(j)
	for g in j.get("ghosts", []):
		if g < 0:
			continue  # doors are always printed before launch
		var e: Array = data.cells[g]
		while e.size() < 8:
			e.append(0 if e.size() == 6 else false)
		e[7] = true
	# QA r8: printed ships had no jump drive (no preset carries one yet), so a
	# fresh print was stuck in the home system. Galaxy matches fit one at the
	# stern, as for starters and spares (MatchRules.with_jump_drive).
	if "galaxy" in arena and arena.galaxy != null:
		data = MatchRules.with_jump_drive(data)
	# Space-local: the print appears in the yard's own system (never read off
	# the position, which stops working once systems are stacked).
	var sys := -1
	if yard and "galaxy" in arena and arena.galaxy != null:
		sys = arena.galaxy.ship_system(yard)
	# A camped yard: the print appears clear of the campers' reach (vision 12-19).
	if arena.has_method("clear_spawn"):
		at = arena.clear_spawn(j.team, data, at, sys)
	var id: int = arena.spawn_design(j.team, j.design, at, yaw, 0, data, sys)
	var s = arena.ships.get(id)
	if s == null:
		return
	owner_of[id] = j.peer
	if not j.free:
		s.set_meta("crew_paid", true)   # CrewDrones: a paid ship may come without crew
	# It lies at the dock, so the dock fills it and the team pays (vision, 29 Dec);
	# also where a camped yard puts it out of the dock's reach.
	for k in EconDefs.START_JUMPS:
		_fuel_at_dock(s)
	if j.free and not j.get("seat", false):
		parked[id] = true
	arena.log_event("printed", {"team": j.team, "design": j.design, "free": j.free, "ghosts": j.get("ghosts", []).size(), "minute": snappedf(time / 60.0, 0.01)})
	_count(j.team, "printed", 1)
	# Whoever ordered it and has nothing to fly takes the helm.
	var c = arena.crew.get(j.peer)
	if j.free and not j.get("seat", false):
		pass  # Spares wait at base for whoever needs one.
	elif c == null:
		if not j.get("bot", false):
			parked[id] = true   # nobody to fly it yet (a team bot's ships are flown by seat bots)
	elif c.get("seat", "") != "helm" and not arena.seat_taken(id, "helm"):
		arena._put_in_seat(j.peer, id, "helm")
		c.dead = 0.0
		arena._sync_crew.rpc(arena.crew)
	# One notice says where it is and how to board it, in the words of the
	# yard's page. It goes with its reason: player_controller._ready_lines().
	if c != null and not j.free:
		if not arena.seat_taken(id, "helm"):
			ready_for[id] = j.peer
		if arena.has_method("ship_ready"):
			arena.ship_ready(id, j.peer)
		if c.get("ship", -1) == id:
			arena.notify_peer(j.peer, "%s printed at your base: you fly it now." % j.design)
		else:
			arena.notify_peer(j.peer, str(j.design).to_upper() + READY_LINE)
		var tank := int(jumps_left.get(id, 0))
		if arena.galaxy != null and tank < EconDefs.START_JUMPS:   # said while it is still at the dock
			arena.notify_peer(j.peer, unfilled_words(tank, float(EconDefs.START_JUMPS - tank) * _jump_cost(s) - float(team_refined(j.team).get("volatiles", 0.0))))


func _crowded(at: Vector3, r: float, sys := -1) -> bool:
	for id in arena.ships:
		var s = arena.ships[id]
		if same_sys(sys, sys_of(s)) and s.global_position.distance_to(at) < r + s.radius + 4.0:
			return true
	return false


# --- Match start, joins and deaths --------------------------------------------------

## Stand-in Outposts, only for teams the galaxy code gave no base.
func _spawn_bases() -> void:
	var g = arena.get("galaxy")
	if g != null and g.built:
		merchants = Merchants.new(self)
		merchants.setup(g, hash(g.system(0).name))
		haulers = Haulers.new(self, merchants)
		if HomeMarket.switched_on():
			home = HomeMarket.new(self)
		if FieldPost.switched_on():
			posts = FieldPosts.new(self)
		if Roof.switched_on():
			roof = Roof.new(self)
		finds = Finds.new(self)
	var teams: int = arena.team_count() if arena.has_method("team_count") else 2
	while players_seen.size() < teams:
		players_seen.append(0)
		spares_made.append(0)
	while stats.size() < teams:
		stats.append({})
	# Ships already out (galaxy starting ships and spares) get starting fuel.
	for id in arena.ships:
		if not is_base(arena.ships[id]):
			jumps_left[id] = EconDefs.START_JUMPS
	for t in teams:
		if not team_bases(t).is_empty():
			_fill_bank(team_bases(t)[0])
			continue
		if arena.get("galaxy") != null:
			continue   # galaxy matches place their own Outposts (scripts/galaxy/outpost.gd)
		var d := DesignLib.get_design("Outpost")
		d["base"] = true
		var id: int = arena.spawn_design(t, "Outpost", arena.TEAM_SPAWNS[t] + Vector3(0, 0, 60 if t == 0 else -60), arena.TEAM_YAW[t], 0, d)
		var b = arena.ships[id]
		owner_of[id] = -1
		_fill_bank(b)


## Teams that start in a rougher home system (hostility 2-3) get more
## starting money (G, galaxy review 2026-12-10; GalaxyGen.HOME_BOOST).
func home_boost(team: int) -> float:
	var g = arena.get("galaxy")
	if g == null or g.data.is_empty():
		return 0.0
	return float(g.system(g.home_system(team)).get("home_boost", 0.0))


var next_for := {}    # team -> [loads, short kind, the store then] since the last empty hold (NextShip)
var next_costs := {}   # ship -> its price with a full tank
var next_seen := {}   # team -> when that was
var income_lost := {}   # team -> the material whose income finds no room right now, "" = both: gone, not owed
var bank_owed := {}   # team -> value of the starting bank that did not fit yet

## Host: whoever starts in a ship cheaper than the others has the difference in the
## team's store (pick on the loading cover, vision 30 Dec). Paid like the start money.
func start_even(team: int, ship_name: String) -> void:
	bank_owed[team] = bank_owed.get(team, 0.0) + maxf(0.0, EconDefs.START_LEVEL - EconDefs.design_value(DesignLib.get_design(ship_name)))


## The starting bank sits in the Outpost's cargo bays.
func _fill_bank(b: Node) -> void:
	var bank := start_bank() + float(EconDefs.knob("econ_bank", EconDefs.START_BANK)) * home_boost(b.team)
	clear_materials(b)
	bank_owed[b.team] = bank
	_pay_bank(b)


## Puts what is still owed of the starting bank into the base, always in the
## same mix, as far as EconDefs.BANK_FILL of its storage goes.
func _pay_bank(b: Node) -> void:
	var owed: float = bank_owed.get(b.team, 0.0)
	if owed <= 0.0:
		return
	var f_share := EconDefs.START_FERRITE_SHARE
	var v_share: float = (1.0 - f_share) / EconDefs.MATERIALS.volatiles.value
	var per_value: float = f_share / Items.per_square("ferrite") + v_share / Items.per_square("volatiles")
	var space: float = store().squares_total(b) * EconDefs.BANK_FILL - store().squares_used(b)
	var pay: float = minf(owed, space / per_value)
	if pay < 1.0 and pay < owed:
		return
	var got: float = store().put(b, "volatiles", pay * v_share) * EconDefs.MATERIALS.volatiles.value
	got += store().put(b, "ferrite", pay * f_share)
	bank_owed[b.team] = maxf(0.0, owed - got) if got > 0.0 else owed
	if bank_owed[b.team] < 0.5:
		bank_owed.erase(b.team)


## A player joins: their starting ship is ready at once, and the base gets
## spare ships up to 51% of the team's players. Returns true when seated.
## A joining client hears which rocks and pieces are left.
func send_rocks(peer: int) -> void:
	if peer != 1 and multiplayer.has_multiplayer_peer() and peer in multiplayer.get_peers():
		asteroids.send_state(peer)
		drift.send_state(peer)


func on_join(peer: int) -> bool:
	send_rocks(peer)
	var c = arena.crew.get(peer)
	if c == null:
		return false
	var t: int = c.team
	while players_seen.size() <= t:
		players_seen.append(0)
		spares_made.append(0)
	var n: int = players_seen[t]
	players_seen[t] += 1
	var rules = arena.get("match_rules")
	if rules != null:
		# The galaxy code spawns a ship per player slot at match start: seat
		# the player in a free one; only late joiners without one get a ship.
		for id in _sorted_ids():
			var s = arena.ships[id]
			if s.alive and s.team == t and not is_base(s) and not is_parked(id) and not arena.seat_taken(id, "helm"):
				arena._put_in_seat(peer, id, "helm")
				return true
		if float(rules.get("clock") if "clock" in rules else 0.0) <= 5.0 and _team_ships(t) >= players_seen[t]:
			return false
	prints.append({"team": t, "design": EconDefs.START_SHIPS[n % EconDefs.START_SHIPS.size()], "peer": peer,
		"free": true, "seat": true, "left": 0.0, "total": 0.0, "started": true})
	add_spares(t, roundi(players_seen[t] * EconDefs.SPARE_SHARE))
	_step_prints(0.0)
	return c.get("ship", 0) != 0


func is_parked(id: int) -> bool:
	if parked.has(id):
		return true
	var rules = arena.get("match_rules")
	return rules != null and "spares" in rules and rules.spares.has(id)


func _team_ships(team: int) -> int:
	var n := 0
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team == team and not is_base(s) and not is_parked(id):
			n += 1
	return n


func spare_for(team: int) -> int:
	for id in _sorted_ids():
		var s = arena.ships[id]
		if is_parked(id) and s.alive and s.team == team and not arena.seat_taken(id, "helm"):
			return id
	return 0


## What Y at the base can do for a player on foot right now (QA r8: the
## "take a spare ship" hint stayed up with no spare left).
func rejoin_hint(team: int) -> String:
	# Clients only know parked ships from the synced snapshot.
	var snap_parked: Array = view.snap.get("parked", []) if not multiplayer.is_server() and view else []
	var spare := false
	var seat := false
	for id in _sorted_ids():
		var s = arena.ships[id]
		if not s.alive or s.team != team or is_base(s):
			continue
		var p: bool = is_parked(id) or id in snap_parked
		for st in s.seats():
			if p and st != "helm":
				continue
			if not arena.seat_taken(id, st):
				if p:
					spare = true
					continue
				seat = true
				break
	if spare and seat:
		return "take a spare ship or join a teammate's crew"
	if spare:
		return "take a spare ship"
	if seat:
		return "join a teammate's crew (no spare ship left)"
	return "print a new ship at the yard (no spare ship left)"


## Tops a team's spare ships up to `target` (never takes any away).
func add_spares(team: int, target: int) -> void:
	if "galaxy" in arena and arena.galaxy != null:
		return  # The galaxy code spawns and parks the spares.
	while spares_made[team] < target:
		var k: int = spares_made[team]
		spares_made[team] += 1
		prints.append({"team": team, "design": EconDefs.START_SHIPS[(k + 1) % EconDefs.START_SHIPS.size()], "peer": -1,
			"free": true, "left": 0.0, "total": 0.0, "started": true})


## Everything paid for goes into the wreck: parts, cargo, loaded ammo. What a
## salvager gets back depends on whose wreck it is (salvage_rate).
const BURN_WINDOW := 3.0   # seconds after the last star/disc heat that a death counts as burned up


## A ship is lost once, however long its wreck stays (Hulk).
func ship_lost(s: Node) -> void:
	if not s.has_meta("lost_logged"):
		s.set_meta("lost_logged", true)
		_count(s.team, "lost", EconDefs.design_value(s.design))
	mining_off.erase(s.ship_id)
	parked.erase(s.ship_id)
	WarheadDock.ship_gone(s, arena)


## ONE RULE for goods aboard when what holds them dies (vision, 25 Dec 2026):
## what it CARRIED drifts out whole, for whoever loads it; what it was BUILT OF
## is scrap in the wreck. So for ships, bases and pirate nests, for Ferrite
## as for rare matter, and for a storage room that is shot away. Only a star's
## fire and a strange warhead leave nothing. A dead ship that stays in one piece
## (Hulk) keeps its hold until somebody takes it or it blows.
const OUT_PIECES := 8       # a kind drifts out in at most so many pieces
const OUT_LIFE := EconDefs.WRECK_LIFE   # s, as long as the wreck beside it

func let_out(s: Node, goods: Dictionary) -> void:
	var sys := sys_of(s)
	for kind: String in goods.keys():
		var n: float = goods[kind]
		if not Items.KINDS.has(kind) or kind in ["core", "battery", WarheadDock.ITEM, FieldPost.KIT] or n <= 0.01:
			continue   # those have rules of their own
		var piece := maxf(Items.per_square(kind), n / OUT_PIECES)
		while n > 0.01:
			var out := Vector3(randf_range(-1, 1), randf_range(-0.4, 0.4), randf_range(-1, 1)).normalized()
			var id: int = drift.spawn(kind, minf(n, piece), s.global_position + out * s.radius * randf_range(0.5, 1.1), s.velocity * 0.3 + out * 1.5, sys)
			n -= piece
			if id != 0:
				drift.items[id].born = time + OUT_LIFE - EconDefs.PICKUP_LIFE
		goods.erase(kind)


## Returns the wreck's id, -1 if nothing is left. draw = false: Scrap shows it.
func on_ship_destroyed(s: Node, draw := true) -> int:
	if s.get_meta("erased", false):
		# Strange warhead: the ship became strange matter, nothing to salvage.
		ship_lost(s)
		return -1
	if s.has_meta("heat_t") and arena._time - float(s.get_meta("heat_t")) < BURN_WINDOW:
		# G 2026-12-10: flying into a sun denies the resources. Hull and cargo
		# burn up; nothing is left to salvage.
		ship_lost(s)
		return -1
	for k in int(store().take(s, FieldPost.KIT, 1.0)):
		drift.spawn(FieldPost.KIT, 1.0, s.global_position, s.velocity * 0.3, sys_of(s))   # anyone may take it
	WarheadDock.ship_gone(s, arena)   # before its hold is counted as loot
	let_out(s, store().store(s.ship_id))
	var pool := {}   # scrap: the rounds in its guns and what it was built of
	for i in s.types.size():
		if s.ghost[i] != 1 and EconDefs.AMMO.has(s.types[i]):
			EconDefs.add_to(pool, EconDefs.AMMO[s.types[i]].cost, Supply.shots_left(s, i).x)
	var cargo := pool.duplicate()
	for i in s.types.size():
		if s.ghost[i] != 1:
			EconDefs.add_to(pool, EconDefs.scrap_of(s, i))
	ship_lost(s)
	var wid := add_wreck(s.global_position, s.radius, pool, builder_team(s), s, draw)
	if Outpost.is_base(s):
		wrecks[wid]["base"] = true
	if builder_team(s) != s.team:
		var part := {}
		for m in cargo:
			part[m] = float(cargo[m]) / maxf(float(pool[m]), 0.001)
		wrecks[wid]["cargo_team"] = s.team
		wrecks[wid]["cargo_part"] = part
	return wid


## A dead ship fell into two pieces (Scrap): wreck `wid` becomes the first,
## the second is new (its id is returned). Each holds the material of its own
## parts and half of everything else (reactor, cargo, rounds).
func split_wreck(wid: int, s: Node, gs: Array) -> int:
	var w: Dictionary = wrecks[wid]
	var own := [{}, {}]
	var size := [0.0, 0.0]
	for k in 2:
		var mid := Vector3.ZERO
		for i in gs[k]:
			EconDefs.add_to(own[k], EconDefs.scrap_of(s, i))
			mid += s.cell_pos(i) / gs[k].size()
		for i in gs[k]:
			size[k] = maxf(size[k], s.cell_pos(i).distance_to(mid) + ShipScript.CELL)
	var pools := [{}, {}]
	var cargo := [{}, {}]
	for m in w.pool:
		var rest: float = maxf(0.0, float(w.pool[m]) - own[0].get(m, 0.0) - own[1].get(m, 0.0)) * 0.5
		for k in 2:
			var n: float = own[k].get(m, 0.0) + rest
			if n <= 0.0:
				continue
			pools[k][m] = n
			if w.get("cargo_part", {}).has(m):
				cargo[k][m] = float(w.cargo_part[m]) * float(w.pool[m]) * 0.5 / n
	var id := _next_wreck
	_next_wreck += 1
	wrecks[id] = w.duplicate()
	for k in 2:
		var x: Dictionary = wrecks[[wid, id][k]]
		x.pool = pools[k]
		x.radius = size[k]
		x.value0 = EconDefs.value_of(pools[k])
		if w.has("cargo_part"):
			x["cargo_part"] = cargo[k]
	return id


## Galaxy: put a rare find into the world (see finds.gd). find = {kind:
## derelict|cache|half_ship, pos, tier 1..3, seed}. Host only.
func spawn_find(find: Dictionary) -> int:
	if finds == null:
		finds = Finds.new(self)
	return finds.spawn_find(find)


## CAPTURE (G 2026-12-16, specs/capture-rules.md): a ship changes hands with
## everything aboard. Host only; crew code calls this once the cockpit hold
## is done (route B) or a hulk is made usable (route A). Accounting:
## - the old team logs the ship as lost (design value, no refund, G 7 Dec),
##   once (if it later dies, that is the NEW team's loss, logged then);
## - the new team logs "captured" (design value) and "captured_cargo"
##   (its storage, which stays aboard: the winner's profit, rule B6);
## - broken parts stay broken; rebuild credits already paid are dropped,
##   so the captor pays recipes like on its own ships.
## A rebuilt wreck (why "wreck"; the crew code sets it alive first): its loss was
## logged at its death, so not again here, and parts already paid stay paid.
## Its old owners may take it back too: that logs "reclaimed" instead.
## Both teams are told at once (rule B5).
func capture(s: Node, new_team: int, why := "captured") -> void:
	if not multiplayer.is_server() or s == null or not s.alive:
		return
	var old: int = s.team
	var wreck := why == "wreck"
	if old == new_team and not wreck:
		return
	var value: float = EconDefs.design_value(s.design)
	var cargo: float = EconDefs.value_of(_materials_of(store().store(s.ship_id)))
	var worth := team_worth(s)
	if old == new_team:
		_count(old, "reclaimed", value)
		s.remove_meta("lost_logged")
		arena.log_event("ship_reclaimed", {"ship": s.display_name(), "team": old, "value": snappedf(value, 1.0)})
		_tell_team(old, "SHIP BACK: %s flies for you again. Broken parts still need repairs" % s.display_name())
		return
	if old >= 0 and old < 8 and not s.has_meta("lost_logged"):
		_count(old, "lost", value)
	_count(new_team, "captured", value)
	_count(new_team, "captured_cargo", cargo)
	s.remove_meta("lost_logged")   # from now on it is the new team's to lose
	parked.erase(s.ship_id)
	mining_off.erase(s.ship_id)
	var rules = arena.get("match_rules")
	if rules != null and "spares" in rules:
		rules.spares.erase(s.ship_id)
	for k in _rebuild_paid.keys():
		if k.x == s.ship_id and not wreck:
			_rebuild_paid.erase(k)
	var name: String = s.display_name()
	_ship_team.rpc(s.ship_id, new_team)
	arena.log_event("ship_captured", {"ship": name, "from": old, "to": new_team, "value": snappedf(value, 1.0), "cargo": snappedf(cargo, 1.0), "why": why,
		"left": snappedf(value_left(s), 1.0), "standing": standing(worth, new_team), "worth": worth})
	if old >= 0 and old < 4:
		_tell_team(old, "SHIP LOST: %s was taken from you by %s" % [name, Clarity.TEAM_NAMES[new_team % 4]])
	if new_team >= 0 and new_team < 4 and why != "find":
		_tell_team(new_team, "SHIP CAPTURED: %s is yours, with its cargo (%d value). Broken parts still need repairs" % [name, int(cargo)])


## What each team has: its living ships at the value of the parts still there,
## plus the refined material in its bases. `without`: the ship that changes hands, or
## its own value would tip the scale. For the log only (vision 23 Dec: do the
## teams that are ahead take most of the wrecks?).
func team_worth(without: Node = null) -> Dictionary:
	var out := {}
	for id in arena.ships:
		var o = arena.ships[id]
		if o != without and o.alive and o.team >= 0 and o.team < 4 and not is_base(o):
			out[o.team] = out.get(o.team, 0.0) + value_left(o)
	for t in 4:
		if out.has(t) or not team_bases(t).is_empty():
			out[t] = roundf(out.get(t, 0.0) + EconDefs.value_of(team_refined(t)))
	return out


## The recipes of a ship's parts that are not destroyed.
func value_left(s: Node) -> float:
	var v := 0.0
	for i in s.types.size():
		if s.hp[i] > 0.0 and not s.ghost[i]:
			v += EconDefs.value_of(EconDefs.part_cost(s.types[i]))
	return v


## "ahead", "behind" or "level" (within 5 %) of the best other team.
static func standing(worth: Dictionary, team: int) -> String:
	var mine: float = worth.get(team, 0.0)
	var best := 0.0
	for t in worth:
		if t != team:
			best = maxf(best, worth[t])
	if absf(mine - best) <= 0.05 * maxf(mine, best):
		return "level"
	return "ahead" if mine > best else "behind"


## A ship changes hands (a claimed abandoned ship). Everyone repaints it.
@rpc("authority", "call_local", "reliable")
func _ship_team(ship_id: int, team: int) -> void:
	var s = arena.ships.get(ship_id)
	if s == null:
		return
	# Its wreck still counts as the builders' (builder_team). Nobody built an
	# abandoned find for a team, so its claimer owns it fully.
	if s.team != team and s.team != Finds.TEAM and not s.has_meta("built_by"):
		s.set_meta("built_by", s.team)
	s.set_team(team)   # crew thread: repaints models, lights and trim too


## Team-less wreck (team < 0): derelicts from galaxy finds.
func add_wreck(pos: Vector3, radius: float, pool: Dictionary, team: int, from: Node = null, draw := true, cells_override: Array = [], basis_override := Basis.IDENTITY, sys := -1, hull := "") -> int:
	var id := _next_wreck
	_next_wreck += 1
	if sys < 0:
		sys = sys_of(from) if from != null else sys_at(pos)
	wrecks[id] = {"pos": pos, "radius": radius, "team": team, "pool": pool, "born": time, "value0": EconDefs.value_of(pool), "sys": sys}
	var cells := cells_override.duplicate()
	var basis := basis_override
	if from:
		basis = from.global_basis
		for i in from.cells.size():
			if not from.ghost[i] == 1:
				cells.append(from.cells[i])
	arena.log_event("wreck", {"value": snappedf(EconDefs.value_of(pool), 1.0)})
	if draw:
		view.wreck_added.rpc(id, pos, radius, cells, basis, hull, sys)
		if hull != "":
			wrecks[id]["look"] = [basis, hull]   # for whoever joins later
	return id


## Host: the broken ships among the finds, for somebody who joined later: they
## are solid, so they must be seen.
func tell_finds(peer: int) -> void:
	for id in wrecks:
		var w: Dictionary = wrecks[id]
		if w.has("look"):
			view.wreck_added.rpc_id(peer, id, w.pos, w.radius, [], w.look[0], w.look[1], w.sys)


func _step_wrecks() -> void:
	for id in wrecks.keys():
		var w: Dictionary = wrecks[id]
		if time - w.born > EconDefs.WRECK_LIFE or EconDefs.value_of(w.pool) < 0.5:
			wrecks.erase(id)
			view.wreck_removed.rpc(id)


## Materials in a store, ammo counted at its material price: {m: units}.
func _materials_of(st: Dictionary) -> Dictionary:
	var pool := {}
	for k in st:
		var m := Items.material(k)
		if m != "":
			pool[m] = pool.get(m, 0.0) + st[k]
		elif k == "shell" and EconDefs.AMMO.has("cannon"):
			EconDefs.add_to(pool, EconDefs.AMMO.cannon.cost, st[k])
		elif k == "rocket" and EconDefs.AMMO.has("rocket"):
			EconDefs.add_to(pool, EconDefs.AMMO.rocket.cost, st[k])
	return pool


## A cargo bay was shot and its squares' contents no longer fit (Storage):
## they drift out (let_out).
func _on_spill(s: Node, lost: Dictionary) -> void:
	if lost.has(WarheadDock.ITEM):
		# Its own room is gone: it goes off (WarheadDock.watch). Another room is,
		# and its place was needed: it floats outside, anyone may take it.
		if s.get_meta("war_rooms", []).all(func(i): return s.hp[i] > 0.0):
			drift.spawn(WarheadDock.ITEM, lost[WarheadDock.ITEM], s.global_position + Vector3(0, -s.radius, 0), s.velocity * 0.3, sys_of(s))
		lost.erase(WarheadDock.ITEM)
	if s.alive and not lost.is_empty():
		arena.board_heard.rpc("spill_knock", s.ship_id, Vector3.ZERO, 0, SPILL_AFTER)
	let_out(s, lost)

const SPILL_AFTER := 0.5   # s after the bay's own breaking it knocks along the hull


# --- Hooks for the galaxy code ---------------------------------------------------

## Jump fuel lives in one place, the tank: jumps_left, START_JUMPS at most
## (vision 28 Dec: one source for the number). The dock fills it from the store,
## away from home the hold does (Volatiles = tiles / 10 a jump).
func has_fuel(s: Node, _n := 0.0) -> bool:
	return int(jumps_left.get(s.ship_id, 0)) > 0


## An emergency jump burns more than one jump's worth (n), as far as there is.
func take_fuel(s: Node, n: float) -> bool:
	var had := int(jumps_left.get(s.ship_id, 0))
	jumps_left[s.ship_id] = maxi(0, had - maxi(1, roundi(n / _jump_cost(s))))
	return had > 0


func _jump_cost(s: Node) -> float:
	return float(arena.galaxy.jump_volatiles(s)) if arena.get("galaxy") != null else ceilf(s.types.size() / 10.0)


## Away from the dock: Volatiles bought or refined on the way go into the tank
## first. A contract's goods never do, nor what a pirate nest guards: it never
## jumps, and the map says how much there is to win.
func _fuel_from_hold(s: Node) -> void:
	var had := int(jumps_left.get(s.ship_id, 0))
	if had >= EconDefs.START_JUMPS or s.has_meta("scrap_share"):
		return
	var n := _jump_cost(s)
	if store().count(s, "volatiles") - _along(s, "volatiles") + 0.001 >= n and ship_pay(s.ship_id, {"volatiles": n}):
		jumps_left[s.ship_id] = had + 1


## Pirate loot is its wreck (normal salvage). Scrip bounties come with Scrip.
func on_pirate_killed(s: Node) -> void:
	_count(1 - s.team if s.team < 2 else 0, "pirates", 1)
	if merchants:
		merchants.on_pirate_killed(s)


## Host: a line for this team that nobody needs to read any more.
func drop_notice(team: int, text: String) -> void:
	if dev_said != null:
		dev_said.append([team, "-" + text])
	for peer in arena.crew:
		if arena.crew[peer].team == team and peer > 0 and (peer in multiplayer.get_peers() or peer == multiplayer.get_unique_id()):
			view.unnotice.rpc_id(peer, text)


var dev_said: Variant = null   # tests: an Array that takes what teams are told
func _tell_team(team: int, text: String) -> void:
	if dev_said != null:
		dev_said.append([team, text])
	for peer in arena.crew:
		if arena.crew[peer].team == team:
			_tell(peer, text)


# --- Trade (merchants.gd) -------------------------------------------------------------

## Buy (buy = true) or sell n of an item at the merchant your ship is docked at.
@rpc("any_peer", "call_local", "reliable")
func request_trade(kind: String, n: float, buy: bool) -> void:
	if not multiplayer.is_server() or merchants == null:
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = multiplayer.get_unique_id()
	var c = arena.crew.get(peer)
	if c == null:
		return
	var s = arena.ships.get(c.ship if c.ship != 0 else c.walk)
	if s == null or not s.alive or s.team != c.team or merchants.docked(s) < 0:
		_answer(peer, "Dock at an Exchange to trade", false)
		return
	if buy:
		var got: float = merchants.buy(s, kind, n)
		_answer(peer, ("Bought %s %s" % [Items.num(got), Items.label(kind)]) if got > 0.0 else "Not enough Scrip or storage room", got > 0.0)
	else:
		var pay: float = merchants.sell(s, kind, n)
		_answer(peer, ("Sold for %s Scrip" % Items.num(pay)) if pay > 0.0 else "Nothing of that to sell", pay > 0.0)


## Trade at your own base (home_market.gd): n units of a kind, or with
## `design` everything that ship still needs.
@rpc("any_peer", "call_local", "reliable")
func request_home_trade(kind: String, n: float, buy: bool, design := "") -> void:
	if not multiplayer.is_server() or home == null:
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = multiplayer.get_unique_id()
	var c = arena.crew.get(peer)
	if c == null or arena.team_out(int(c.team)):   # a team that is out only watches
		return
	if home.base_of(c.team) == null:
		_answer(peer, "Your base has no working dock: no trade", false)
	elif design != "":
		var got := home.buy_rest(c.team, design) if DesignLib.has(design) else 0.0
		_answer(peer, ("Bought %d value of materials" % int(got)) if got > 0.0 else "Not enough Scrip or storage room", got > 0.0)
	elif buy:
		var got := home.buy(c.team, kind, n)
		_answer(peer, ("Bought %s %s" % [Items.num(got), Items.label(kind)]) if got > 0.0 else "Not enough Scrip or storage room", got > 0.0)
	else:
		var pay := home.sell(c.team, kind, n)
		_answer(peer, ("Sold for %s Scrip" % Items.num(pay)) if pay > 0.0 else "Nothing of that to sell", pay > 0.0)


## One NPC crewmate (CrewDrones) for the ship this player is aboard, docked at a
## base of theirs.
@rpc("any_peer", "call_local", "reliable")
func request_crew_drone() -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = multiplayer.get_unique_id()
	var c = arena.crew.get(peer)
	if c == null or c.get("dead", 0.0) > 0.0:
		return
	var s = arena.ships.get(c.ship if c.ship != 0 else c.walk)
	var why := CrewDrones.refusal(s)
	if s == null or s.team != c.team or not CrewDrones.on(s):
		_answer(peer, "Board your ship to hire crewmates for it", false)
	elif docked_base(s) == null:
		_answer(peer, "Dock at your base to hire a crewmate", false)
	elif why != "":
		_answer(peer, "%s: %s" % [s.display_name(), why], false)
	elif not team_can_pay(s.team, CrewDrones.cost()):
		_answer(peer, "Not enough %s for a crewmate" % EconDefs.MATERIALS[_short_of(s.team, CrewDrones.cost())].name, false)
	else:
		team_pay(s.team, CrewDrones.cost())
		s.crew_drones += 1
		_count(s.team, "crew_drones", 1)
		arena.log_event("crewmate_hired", {"ship": s.display_name(), "team": s.team, "now": s.crew_drones})
		_answer(peer, "", true)
		_tell_team(s.team, "%s has a new crewmate aboard: %d of %d" % [s.display_name(), s.crew_drones, CrewDrones.room(s)])


## The answer to a press: its words, if any, and for whoever pressed one sound
## for "done" (bought, sold, ordered, hired) and one for "refused".
func _answer(peer: int, text: String, done: bool) -> void:
	if text != "":
		_tell(peer, text)
	if peer > 0 and (peer in multiplayer.get_peers() or peer == multiplayer.get_unique_id()):
		view.pressed.rpc_id(peer, done)


func _tell(peer: int, text: String) -> void:
	if peer > 0 and (peer in multiplayer.get_peers() or peer == multiplayer.get_unique_id()):
		view.notice.rpc_id(peer, text)


# --- Host tick and sync ------------------------------------------------------------

## Passive base income: the first base with a working dock earns a trickle.
## With `home` on it is Scrip instead (home_market.gd); only the starting bank
## still owed follows as material.
func _step_income(delta: float) -> void:
	if home:
		home.step(delta)
		for t in players_seen.size():
			if arena.team_out(t):
				continue
			var b := home.base_of(t)
			if b != null:
				_pay_bank(b)
		return
	var per_s: float = float(EconDefs.knob("econ_base_income", EconDefs.BASE_INCOME_PER_MIN)) / 60.0 * delta
	if per_s <= 0.0:
		return
	var f: float = per_s * EconDefs.START_FERRITE_SHARE
	var v: float = per_s * (1.0 - EconDefs.START_FERRITE_SHARE) / EconDefs.MATERIALS.volatiles.value
	for t in players_seen.size():
		income_lost.erase(t)
		if arena.team_out(t):
			continue
		for b in team_bases(t):
			if b.count_alive("dock") > 0:
				var fe := store().put(b, "ferrite", f)
				var vo := store().put(b, "volatiles", v)
				_count(t, "income", fe + vo * EconDefs.MATERIALS.volatiles.value)
				if fe < f * 0.99 or vo < v * 0.99:
					income_lost[t] = "" if fe < f * 0.99 and vo < v * 0.99 else "ferrite" if fe < f * 0.99 else "volatiles"
				_pay_bank(b)
				break


## Perf: mining, docking (unload/rearm/repair) and income run at 20 / 10 Hz
## with the time they missed, not every 60 Hz tick: same totals, a sixth of
## the work (they were ~a third of the host's tick in a galaxy match).
var _mine_dt := 0.0
var _base_dt := 0.0

func step(delta: float) -> void:
	time += delta
	_mine_dt += delta
	if _mine_dt >= 0.05:
		_step_mining(_mine_dt)
		_mine_dt = 0.0
	drift.step(delta)
	_base_dt += delta
	if _base_dt >= 0.1:
		_step_bases(_base_dt)
		_step_income(_base_dt)
		_base_dt = 0.0
	_step_prints(delta)
	if posts:
		posts.step(delta)
	if roof:
		roof.step(delta)
	if team_bots_on:
		TeamBot.step(self, delta)
	if merchants:
		merchants.step(delta, time)
	if haulers and multiplayer.is_server():
		haulers.step(delta, time)
	for id in parked.keys():
		if not arena.ships.has(id) or arena.seat_taken(id, "helm"):
			parked.erase(id)
	for id in ready_for.keys():
		if not arena.ships.has(id) or not arena.ships[id].alive or arena.seat_taken(id, "helm"):
			ready_for.erase(id)
	_spill_clock += delta
	if _spill_clock > 1.0:
		_spill_clock = 0.0
		_step_wrecks()
		if finds:
			finds.step()
		_clear_paid()
		if merchants:
			merchants.auto_turn_in()
	_sync_clock += delta
	if _sync_clock >= 0.25:
		_sync_clock = 0.0
		if multiplayer.get_peers().size() > 0 or not DisplayServer.get_name() == "headless":
			_send_view(_snapshot())


## The view goes out in parts: only what changed, and everything again every
## VIEW_ALL seconds for whoever has just joined. Whole it was 6 kB four times a
## second in one unreliable packet, four times what a packet holds: on a weak
## WLAN a friend's money and queue stood still (crew, 28 Dec). The rocks are a
## third of it and need no more than one word a second.
const VIEW_ALL := 3.0
var _view_told := {}   # part -> its fingerprint when last sent
var _view_all := 0.0
var _view_rocks := 0.0

func _send_view(now: Dictionary) -> void:
	view.receive(now)
	if multiplayer.get_peers().is_empty():
		return
	var part := view_part(now)
	if not part.is_empty():
		view.receive_part.rpc(part)


## What the others do not have yet.
func view_part(now: Dictionary) -> Dictionary:
	if time - _view_all >= VIEW_ALL:
		_view_all = time
		_view_told.clear()
	var part := {}
	for k in now:
		if k == "rocks" and time - _view_rocks < 1.0 and _view_told.has(k):
			continue
		var mark := hash(var_to_bytes(now[k]))
		if _view_told.get(k) != mark:
			_view_told[k] = mark
			part[k] = now[k]
			if k == "rocks":
				_view_rocks = time
	return part


func _snapshot() -> Dictionary:
	var ships := {}
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive:
			continue
		var st: Dictionary = store().store(id)
		var a := ammo_summary(s)
		ships[id] = [st.get("ferrite_ore", 0.0), st.get("volatiles_ore", 0.0), st.get("ferrite", 0.0),
			st.get("volatiles", 0.0), capacity(s), a.x, a.y, mining_off.has(id), owner_of.get(id, -1), jumps_left.get(id, 0),
			store().squares_used(s), st.get("shell", 0.0), st.get("rocket", 0.0),
			s.get_meta("dock_load", []), hold_full(s), time - float(s.get_meta("dock_works", -10.0)) < 0.5,
			s.get_meta("dock_made", {}), s.get_meta("dock_waits", {}), s.get_meta("take_along_for", []), s.get_meta("dock_fuel", [])]
	var fabs := {}
	for id in ships:
		if arena.ships[id].has_meta("fabs"):
			fabs[id] = arena.ships[id].get_meta("fabs")
	var gear := {}
	for id in ships:
		var gd := FabGear.pack(arena.ships[id])
		if not gd.is_empty():
			gear[id] = gd
	var jobs := []
	var lacks := print_lacks()
	for j in prints:
		jobs.append([j.team, j.design, j.peer, j.free, j.left, j.total, j.started,
			j.order.size() - j.next if j.has("order") else 0, j.get("launch", false), j.next >= j.get("core", 0),
			j.get("short", ""), minf(j.get("work", 0.0), _next_value(j) if j.has("order") else 0.0) / EconDefs.print_rate(), lacks[jobs.size()],
			[j.refit, j.wait, j.aside.duplicate()] if j.has("refit") else []])
	var wl := {}
	for id in wrecks:
		var w: Dictionary = wrecks[id]
		wl[id] = [w.pos, w.radius, EconDefs.value_of(w.pool)]
	var mend := {}
	for id in _mend:
		mend[id] = _mend_time() - _mend[id]
	return {"t": time, "mend": mend, "paid": _rebuild_paid.keys(), "ships": ships, "fabs": fabs, "gear": gear, "jobs": jobs, "yards": yards_at.duplicate(true), "beams": beams.duplicate(), "rocks": rock_amounts(),
		"wrecks": wl, "meals": Grinder.meals(self), "parked": arena.ships.keys().filter(func(id): return is_parked(id)), "ready": ready_for.duplicate(),
		"merchants": merchants.snapshot() if merchants else {},
		"finds": finds.snapshot() if finds else [],
		"nests": arena.get_node("Pirates").nests() if arena.has_node("Pirates") else [],
		"roofs": roof.snapshot() if roof else {}, "posts": posts.snapshot() if posts else {}, "silent": posts.silent() if posts else {}, "ruins": PostGround.ruins(arena), "kits": posts.kits.duplicate() if posts else {}, "kit_lines": posts.helm_lines() if posts else {},
		"home": home.snapshot() if home else {},
		"crates": _crates_now(),
		"next": NextShip.snapshot(self),
		"lost_income": income_lost.duplicate(),
		"war": war.snapshot(),
		"owed": bank_owed.duplicate()}   # team -> value of start money waiting for room in the store
