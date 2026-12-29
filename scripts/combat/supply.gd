class_name Supply
## Cosmoteer energy and ammo (G 2026-12-09), host logic + synced read API.
##
## Every powered system (lasers, shields) has its own BATTERY counted in
## segments: a laser that shoots 3 times holds 3 segments, one empties per
## volley. Cannons and missile launchers have a built-in MAGAZINE that holds
## only their own rounds (shells or rockets) and fires from it by itself.
##
## Refilling:
##  - crew carry a battery from the reactor (fills one battery) or rounds from
##    storage (economy's carry API: load_ammo / "battery" sink);
##  - OUR ADDITION (vision-approved knobs, slower than a runner): a reactor
##    trickles into systems touching it, or touching a cockpit that touches it
##    (G's solo shuttle); a storage square with matching rounds trickles into a
##    gun touching it;
##  - ships of NPCs are resupplied by their crew; on a ship of people nobody
##    carries but they themselves and the crewmates they paid for (CrewDrones).
##
## Read API (any peer, every frame): shots_left(ship, i) -> Vector2i(left, max),
## kind(type) -> "energy" / "ammo" / "", ammo_kind(type) -> "shell" / "rocket" / "".

## OFF by default (G 2026-12-09: even the solo pilot stands up and carries
## energy; "fly, fight, get up and refuel"). Knobs: segments per second a
## reactor trickles into a touching system, rounds per second a touching
## storage square trickles into a gun.
const FEED_SEG_PER_S := 0.0
const STORE_FEED_PER_S := 0.0
## Ships with no storage at all reload one round in this many seconds (0 = off),
## so old designs still fight until presets carry storage.
const SELF_RELOAD_TIME := 0.0  # G 2026-12-09 Q22: nothing recharges or reloads by itself
## Bot crews (no human aboard) haul like players would: one delivery (a
## battery from the reactor, or one hand load of rounds) every BOT_HAUL_TIME
## seconds per seat, to whatever is emptiest. Same limits as a human crew.
const BOT_HAUL_TIME := 9.0
const HAND_ROUNDS := {"shell": 5, "rocket": 1}
## Reactors and cores make BATTERIES (Defs "power_out" per second) and hold
## "power_store" of them ready; crew carry one at a time; one battery fills
## one system completely.
const REACTOR_STORE := 4.0
## Thrusters burn this many segments per second at full thrust.
## 0.12 starved a Ranger at full dodge (8 thrusters ate more cells than its
## reactor made, QA 2026-12-10): one battery lasts a thruster ~110 s.
const THRUST_DRAIN := 0.08
## Pilot guns fire from the cockpit's battery: segments per pilot VOLLEY,
## shared by all the pilot's guns (4 nose guns cost the same as 1), so a
## 9-segment cockpit gives a solo pilot 9 volleys between refuels.
const PILOT_VOLLEY_COST := 1.0
## Byte encoding for sync: value * SCALE. The biggest store (15, a command
## room) must fit into 255.
const SCALE := 16.0


static var _kind_of := {}

static func kind(type: String) -> String:
	var k = _kind_of.get(type)
	if k == null:
		k = _kind(type)
		_kind_of[type] = k
	return k


static func _kind(type: String) -> String:
	var def: Dictionary = Defs.MODULES.get(type, {})
	if def.has("battery") and not def.has("power_out"):
		return "energy"
	var w: Dictionary = Defs.WEAPONS.get(def.get("weapon", ""), {})
	if w.has("battery"):
		return "energy"
	if w.has("mag"):
		return "ammo"
	return ""


## A strange warhead is no missile from the hold: with materials in the match
## only a dock loads one, at its own price (730), or a 15-value rocket carried
## to the launcher would erase a ship. Set by Economy, on every peer.
static var warhead_at_dock := false

static func is_warhead(type: String) -> bool:
	return Defs.WEAPONS.get(Defs.MODULES.get(type, {}).get("weapon", ""), {}).get("effect", "") == "strange"


static func ammo_kind(type: String) -> String:
	var f := Defs.family(type)
	if warhead_at_dock and is_warhead(type):
		return ""
	if f == "cannon" and kind(type) == "ammo":
		return "shell"
	if f == "rocket" and kind(type) == "ammo":
		return "rocket"
	return ""


## What part type is out of when its store is empty, as the bars say it after
## NO and LOW: "battery", "missiles", "bombs", "shells"; "" = needs no store.
static func store_word(type: String) -> String:
	match kind(type):
		"energy": return "battery"
		"ammo":
			if is_warhead(type):
				return "warheads"
			var f := Defs.family(type)
			return "bombs" if f in ["firebomb", "breachbomb"] else ("missiles" if ammo_kind(type) == "rocket" else "shells")
	return ""


## Every battery and magazine holds this many times what Defs says, so nobody
## has to fetch that often (G's answer 9: parts "have their own storage bits
## that can just store lots"; G 24 Dec: no automation; vision's yes 24 Dec).
## Lone pilots walk 28 % of a steady fight, it was 37 % (duel_sim --duel-supply).
## Whole numbers, so a launcher of one round keeps one. The only knob for it:
## read capacity(), never "battery" or "mag" in Defs.
static var store_mult := 1.5   # a var only for duel_sim --store-mult

## Capacity of part type: segments or rounds (0 = no store).
static func capacity(type: String) -> float:
	var def: Dictionary = Defs.MODULES.get(type, {})
	var w: Dictionary = Defs.WEAPONS.get(def.get("weapon", ""), {})
	return floorf(float(def.get("battery", w.get("battery", w.get("mag", 0)))) * store_mult)


static func shots_left(s: Node, i: int) -> Vector2i:
	var src := source_of(s, i)
	if src != i:
		return shots_left(s, src) if src >= 0 else Vector2i.ZERO
	var rest := 0.001 if cockpit_of(s) != i else 1.0 - last_shot() + 0.001
	var cap := capacity(s.types[i])
	if cap <= 0.0 or i >= s.store.size():
		return Vector2i.ZERO
	return Vector2i(mini(floori(s.store[i] + rest), roundi(cap)), roundi(cap))


## The part whose store a volley of part i spends: pilot energy guns fire
## from the cockpit (G: "the cockpit also fuels the guns"); everything else
## from its own store. -1 if the pilot gun has no working cockpit.
static func source_of(s: Node, i: int) -> int:
	if i < s.seat_of.size() and s.seat_of[i] == "helm" and kind(s.types[i]) == "energy" and Defs.MODULES[s.types[i]].has("weapon"):
		return cockpit_of(s)
	return i


## The working command part with a battery the pilot sits at (best first).
static func cockpit_of(s: Node) -> int:
	for b in ["command", "bridge", "helm"]:
		for i in s.parts_of("=" + b):
			if s.hp[i] > 0.0 and s.store_max.size() > i and s.store_max[i] > 0.0:
				return i
	return -1


## Fraction full (0..1), for bars that show partial segments.
static func fill(s: Node, i: int) -> float:
	var cap := capacity(s.types[i])
	if cap <= 0.0 or i >= s.store.size():
		return 1.0
	return clampf(s.store[i] / cap, 0.0, 1.0)


# --- Host -----------------------------------------------------------------------

## Fills every working battery by this share of its size (host).
static func charge(s: Node, share: float) -> void:
	for i in s.types.size():
		if i < s.store_max.size() and s.store_max[i] > 0.0 and s.hp[i] > 0.0 and kind(s.types[i]) == "energy":
			s.store[i] = minf(s.store_max[i], s.store[i] + s.store_max[i] * share)


## Whether it has a working battery at all.
static func has_batteries(s: Node) -> bool:
	for i in s.types.size():
		if i < s.store_max.size() and s.store_max[i] > 0.0 and s.hp[i] > 0.0 and kind(s.types[i]) == "energy":
			return true
	return false


## How full a ship's working batteries are together, 0..1 (1 without any).
static func charged(s: Node) -> float:
	var has := 0.0
	var cap := 0.0
	for i in s.types.size():
		if i < s.store_max.size() and s.store_max[i] > 0.0 and s.hp[i] > 0.0 and kind(s.types[i]) == "energy":
			has += s.store[i]
			cap += s.store_max[i]
	return has / cap if cap > 0.0 else 1.0


## Called once from CombatShip.setup: full stores, feed links.
static func init(s: Node) -> void:
	s.store.resize(s.types.size())
	s.store_max.resize(s.types.size())
	for i in s.types.size():
		s.store_max[i] = capacity(s.types[i])
		s.store[i] = s.store_max[i]
	s.reactor_store = 0.0
	for i in s.types.size():
		s.reactor_store += float(Defs.MODULES[s.types[i]].get("power_store", 0.0))
	_link(s)
	pack(s)


## Which reactor feeds each system (touching it, or touching a command part
## that touches it), and which storage squares touch each gun.
static func _link(s: Node) -> void:
	s.feed_of.resize(s.types.size())
	s.feed_of.fill(-1)
	s.store_touch = {}
	var reactors := []
	var brains := []
	var storages := []
	for i in s.types.size():
		var f := Defs.family(s.types[i])
		if f == "reactor":
			reactors.append(i)
		elif s.types[i] in Defs.BRAINS:
			brains.append(i)
		elif f == "cargo":
			storages.append(i)
	var powered_brains := {}
	for b in brains:
		for r in reactors:
			if touching(s, b, r):
				powered_brains[b] = r
				break
	for i in s.types.size():
		if s.store_max.size() <= i or s.store_max[i] <= 0.0:
			continue
		if kind(s.types[i]) == "energy":
			for r in reactors:
				if touching(s, i, r):
					s.feed_of[i] = r
					break
			if s.feed_of[i] < 0:
				for b in powered_brains:
					if touching(s, i, b):
						s.feed_of[i] = powered_brains[b]
						break
		else:
			var near := []
			for c in storages:
				if touching(s, i, c):
					near.append(c)
			if not near.is_empty():
				s.store_touch[i] = near


## True if parts a and b share a face.
static func touching(s: Node, a: int, b: int) -> bool:
	var mine := {}
	for c in s.cells_of(a):
		mine[c] = true
	for c in s.cells_of(b):
		for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			if mine.has(c + d):
				return true
	return false


## Flying takes a little of the cockpit's battery all the time: half a segment
## is still a volley, or every battery would lose its last one.
const LAST_SHOT := 0.5

static func last_shot() -> float:
	return LAST_SHOT if helm_energy else 1.0



static func can_fire(s: Node, i: int) -> bool:
	if FabGear.armed(s, i):
		return true   # its dense shells lie beside the magazine
	var src := source_of(s, i)
	if src < 0:
		return false
	return s.store_max[src] <= 0.0 or s.store[src] >= cost(s, i) * (last_shot() if src != i else 1.0) * (float(s.thrift.get(src, 1.0)) if kind(s.types[src]) == "energy" else 1.0) - 0.001


## Segments or rounds one volley of part i spends.
static func cost(s: Node, i: int) -> float:
	var src := source_of(s, i)
	if src == i or src < 0:
		return 1.0
	var n := 0
	for k in s.types.size():
		if source_of(s, k) == src and k != src and s.hp[k] > 0.0:
			n += 1
	return PILOT_VOLLEY_COST / maxf(1.0, float(n))


## Spends one volley's energy segment or round.
static func use(s: Node, i: int) -> void:
	var src := source_of(s, i)
	if src >= 0 and s.store_max[src] > 0.0:
		var share: float = s.thrift.get(src, 1.0) if kind(s.types[src]) == "energy" else 1.0
		var skilled := 1.0 / Skill.lasts(s, s.seat_of[i])
		if skilled < share and src == i:
			# A gun's few shots are whole ones: a good gunner saves up for a
			# free shot (ship.shots_saved, 0..1), also over a reload.
			share = 1.0
			var saved: Dictionary = s.shots_saved.duplicate()
			saved[i] = float(saved.get(i, 0.0)) + 1.0 - skilled
			if saved[i] >= 0.999:
				saved[i] -= 1.0
				share = 0.0
			s.shots_saved = saved
		else:
			share = minf(share, skilled)   # a Zoltan's saving and a level do not multiply (vision): the larger counts
		s.store[src] = maxf(0.0, s.store[src] - cost(s, i) * share)


## Thrusters: how much of full thrust is used this tick (0..1) drains every
## working thruster's battery. `longer`: a skilled pilot's boost (Skill.lasts).
static func thrust_drain(s: Node, usage: float, delta: float, longer := 1.0) -> void:
	# Cruising between jump points (Space held) coasts on the drive and burns
	# nothing: travel must not be a chore (QA 2026-12-09). Fights still drain.
	if usage <= 0.0 or s.get("cruise"):
		return
	# Out of a fight (no enemy ship within TRAVEL_RANGE) thrusters sip:
	# travelling must not be a chore (QA 2026-12-09); dodging in a fight is
	# what empties them.
	if not _enemy_near(s):
		usage *= TRAVEL_DRAIN_SHARE
	for i in s.types.size():
		if Defs.family(s.types[i]) == "thruster" and s.hp[i] > 0.0 and s.store_max[i] > 0.0:
			s.store[i] = maxf(0.0, s.store[i] - THRUST_DRAIN * usage * delta * minf(float(s.thrift.get(i, 1.0)), 1.0 / longer))


const TRAVEL_RANGE := 1500.0
const TRAVEL_DRAIN_SHARE := 0.1


static func _enemy_near(s: Node) -> bool:
	var now := Time.get_ticks_msec()
	if now - int(s.get_meta("enemy_near_t", -100000)) < 500:
		return s.get_meta("enemy_near", true)
	var near := false
	var a = s.get("arena_node")
	if a != null and "ships" in a:
		for id in a.ships:
			var o = a.ships[id]
			if o.alive and o.team != s.team and not Cloak.hides(o, s.team) and a.same_space(o, s) and o.global_position.distance_to(s.global_position) < TRAVEL_RANGE:
				near = true
				break
	else:
		near = true
	s.set_meta("enemy_near", near)
	s.set_meta("enemy_near_t", now)
	return near


## A thruster with an empty battery gives no thrust.
static func has_charge(s: Node, i: int) -> bool:
	return i >= s.store_max.size() or s.store_max[i] <= 0.0 or s.store[i] > 0.0


## Shields: regeneration spends battery. Returns the HP it may regenerate.
static func shield_draw(s: Node, i: int, want_hp: float) -> float:
	if s.store_max[i] <= 0.0:
		return want_hp
	var per: float = Defs.MODULES[s.types[i]].get("seg_hp", 100.0) / float(s.thrift.get(i, 1.0))
	var can: float = s.store[i] * per
	var got := minf(want_hp, can)
	s.store[i] = maxf(0.0, s.store[i] - got / per)
	return got


static func step(s: Node, delta: float, arena: Node) -> void:
	register(storage())
	if not s.alive:
		return
	var bot: bool = not arena._has_human(s.ship_id)
	# Reactors produce.
	var make := 0.0
	var hold := 0.0
	for i in s.parts_of("power"):
		var d: Dictionary = Defs.MODULES[s.types[i]]
		if s.hp[i] > 0.0:
			make += float(d.power_out)
			hold += float(d.get("power_store", REACTOR_STORE))
	s.reactor_store = minf(hold, s.reactor_store + make * delta)
	# A base's staff go on carrying when one of its team is at home: until 29 Dec
	# all of them stopped then, and its guns ran dry in a raid.
	if (bot or s.design.get("base", false)) and not CrewDrones.on(s):   # bought crew carries on foot (CrewDrones.work)
		_bot_haul(s, delta)
	_clone_drain(s, delta, arena)
	_helm_drain(s, delta)
	if bot:
		return   # nothing feeds itself on a ship without people
	var has_storage := false
	for i in s.parts_of("cargo"):
		if s.hp[i] > 0.0:
			has_storage = true
			break
	for i in s.types.size():
		var cap: float = s.store_max[i]
		if cap <= 0.0 or s.hp[i] <= 0.0 or s.store[i] >= cap:
			continue
		if kind(s.types[i]) == "energy":
			var r: int = s.feed_of[i]
			if FEED_SEG_PER_S > 0.0 and r >= 0 and s.hp[r] > 0.0 and s.reactor_store > 0.0:
				var add := minf(FEED_SEG_PER_S * delta, cap - s.store[i])
				add = minf(add, s.reactor_store * cap)
				s.store[i] += add
				s.reactor_store -= add / cap
		else:
			var near: Array = s.store_touch.get(i, [])
			var fed := false
			for c in near:
				if STORE_FEED_PER_S > 0.0 and s.hp[c] > 0.0 and _storage_has(s, c, ammo_kind(s.types[i]), arena):
					s.feed_t[i] = s.feed_t.get(i, 0.0) + delta * STORE_FEED_PER_S
					if s.feed_t[i] >= 1.0:
						s.feed_t[i] = 0.0
						if _storage_take(s, c, ammo_kind(s.types[i]), i, arena):
							s.store[i] = minf(cap, s.store[i] + 1.0)
					fed = true
					break
			if not fed and not has_storage and SELF_RELOAD_TIME > 0.0:
				s.store[i] = minf(cap, s.store[i] + delta / SELF_RELOAD_TIME)


## A clone cockpit's tank lives off the cockpit battery, always. Empty stops
## the pilot guns and the respawn, never the ship.
static func _clone_drain(s: Node, delta: float, arena: Node) -> void:
	if arena.tutorial and not arena.tutorial.free_play:
		return   # Flight School and the drills teach other things
	var i := cockpit_of(s)
	if i >= 0 and s.store[i] > 0.0:
		s.store[i] = maxf(0.0, s.store[i] - Respawn.drain(s) * delta)


## Flying lives off the cockpit's battery, whoever sits there (G 9 Dec: the
## core's energy is carried to the cockpit, "which also fuels the guns"; vision
## 25 Dec). A ship that stands uses none; without a pilot the autopilot pays more.
## OFF until the version after v0.20 (vision's freeze plan, 25 Dec): this turns
## all of it on together, the use, the slow turning, its words, LAST_SHOT.
static var helm_energy: bool = "--helm-energy" in OS.get_cmdline_user_args()
const HELM_LASTS := 450.0   # s a full one lasts with a pilot in the seat (knob)
const HELM_DRY_TURN := 0.5  # an empty cockpit turns this well; it always flies

static func _helm_drain(s: Node, delta: float) -> void:
	if not s.helm_manned or s.velocity.length() < Autopilot.STILL or not _helm_lives_off(s):
		return
	var i := cockpit_of(s)
	if i >= 0:
		s.store[i] = maxf(0.0, s.store[i] - s.store_max[i] / HELM_LASTS * float(s.thrift.get(i, 1.0)) * delta)


## Not in lessons (they teach other things), and a base does not fly.
static func _helm_lives_off(s: Node) -> bool:
	var a = s.get("arena_node")
	return helm_energy and not s.design.get("base", false) and (a == null or a.get("tutorial") == null or a.tutorial.free_play)


## Somebody flies and the cockpit has no energy. True on every peer.
static func helm_dry(s: Node) -> bool:
	if not s.helm_manned or not _helm_lives_off(s):
		return false
	var i := cockpit_of(s)
	return i >= 0 and s.store[i] <= 0.0


## The working battery or magazine with the smallest share left (-1 = none to
## fill); batteries only while a reactor has one ready, and with `from_hold`
## a magazine only while the hold has a round for it.
static func _emptiest(s: Node, from_hold := false) -> int:
	var st := storage() if from_hold else null
	var best := -1
	var best_f := 0.999
	for i in s.types.size():
		if s.store_max[i] <= 0.0 or s.hp[i] <= 0.0:
			continue
		if kind(s.types[i]) == "energy" and s.reactor_store < 1.0:
			continue
		if st != null and kind(s.types[i]) != "energy" and st.count(s, ammo_kind(s.types[i])) <= 0:
			continue
		var f: float = s.store[i] / s.store_max[i]
		if f < best_f:
			best_f = f
			best = i
	return best


static func _bot_haul(s: Node, delta: float) -> void:
	if s.has_meta("dev_no_haul"):
		return   # bench: a crew that never leaves its seats (duel_sim --duel-supply)
	var t: float = s.get_meta("bot_haul_t", 0.0) + delta * maxf(1.0, float(s.seats().size()))
	# A ship may set its own crew speed (meta "haul_time"): an Outpost's NPC
	# staff are slower than a bot standing in for a player (G: NPC crew are
	# "leagues worse than a player").
	if t < float(s.get_meta("haul_time", CrewDrones.CARRY_EVERY if NpcHands.on(s) else BOT_HAUL_TIME)):
		s.set_meta("bot_haul_t", t)
		return
	s.set_meta("bot_haul_t", 0.0)
	if BotBoard.wants_load(s) and s.reactor_store >= 1.0:
		s.reactor_store -= 1.0
		s.load_pods()
		return
	var best := _emptiest(s)
	if best < 0:
		return
	NpcHands.carries(s)
	if kind(s.types[best]) == "energy":
		s.reactor_store -= 1.0
		s.store[best] = s.store_max[best]
	else:
		s.store[best] = minf(s.store_max[best], s.store[best] + HAND_ROUNDS.get(ammo_kind(s.types[best]), 1))


## The ship's storage (economy thread's Storage.current: one kind per square,
## always present). Until that branch lands, storage holds endless rounds.
static var _storage_script: Script = null

static func storage() -> Object:
	if _storage_script == null:
		if not ResourceLoader.exists("res://scripts/economy/storage.gd"):
			return null
		_storage_script = load("res://scripts/economy/storage.gd")
	return _storage_script.get("current")


static func _storage_has(s: Node, c: int, k: String, arena: Node) -> bool:
	var st := storage()
	return st == null or st.count(s, k) > 0


static func _storage_take(s: Node, c: int, k: String, gun: int, arena: Node) -> bool:
	var st := storage()
	return st == null or st.take(s, k, 1) > 0


## Hooks the carry layer up once (sinks for rounds and batteries, the
## reactor as the source of batteries). Safe to call every frame.
static var _registered: Object = null

static func register(st: Object) -> void:
	if st == null or _registered == st:
		return
	_registered = st
	st.register_sink("shell", func(ship, module, n): return load_ammo(ship, module, n) if ammo_kind(ship.types[module]) == "shell" else 0)
	st.register_sink("rocket", func(ship, module, n): return load_ammo(ship, module, n) if ammo_kind(ship.types[module]) == "rocket" else 0)
	st.register_sink("battery", func(ship, module, n): return load_battery(ship, module) if n > 0 else 0)
	st.register_source("battery", func(ship, module, n): return take_battery(ship, module) if n > 0 else 0,
		func(ship, module): return battery_ready(ship, module))


## Carried ammo arrives at gun i: how many rounds it still takes.
static func ammo_room(s: Node, i: int) -> int:
	if kind(s.types[i]) != "ammo" or s.hp[i] <= 0.0:
		return 0
	return maxi(0, floori(s.store_max[i] - s.store[i] + 0.001))


static func load_ammo(s: Node, i: int, n: int) -> int:
	var k := mini(n, ammo_room(s, i))
	s.store[i] += k
	return k


## System i would take a carried battery.
static func wants_battery(s: Node, i: int) -> bool:
	return kind(s.types[i]) == "energy" and s.hp[i] > 0.0 and i < s.store.size() and s.store[i] < s.store_max[i] - 0.05


## A carried battery arrives at system i: fills it (returns 1 if it took it).
static func load_battery(s: Node, i: int) -> int:
	if not wants_battery(s, i):
		return 0
	s.store[i] = s.store_max[i]
	return 1


static func battery_ready(s: Node, reactor: int) -> bool:
	return s.hp[reactor] > 0.0 and Defs.MODULES[s.types[reactor]].has("power_out") and s.reactor_store >= 1.0


## Crew take a battery at a working reactor or core (1 if one was ready).
static func take_battery(s: Node, reactor: int) -> int:
	if not battery_ready(s, reactor):
		return 0
	s.reactor_store -= 1.0
	return 1


## How many batteries this ship's working reactors/cores can hold.
static func reactor_hold(s: Node) -> float:
	var hold := 0.0
	for i in s.types.size():
		var d: Dictionary = Defs.MODULES[s.types[i]]
		if s.hp[i] > 0.0 and d.has("power_out"):
			hold += float(d.get("power_store", REACTOR_STORE))
	return hold


## A carried battery goes back into the reactor's store (v0.15, G: sitting
## down with a battery "should return it to the core"). Returns 1 if the
## store took it, 0 if no reactor works or the store is full (then the
## caller keeps it in hand or puts it down; nothing is silently lost).
static func return_battery(s: Node) -> int:
	var hold := reactor_hold(s)
	if hold <= 0.0 or s.reactor_store > hold - 1.0:
		return 0
	s.reactor_store += 1.0
	return 1


## Everything full (docks, match rules, cheats).
static func fill_all(s: Node, frac := 1.0, which := "") -> void:
	for i in s.types.size():
		if s.store_max[i] > 0.0 and (which == "" or kind(s.types[i]) == which):
			s.store[i] = minf(s.store_max[i], s.store[i] + s.store_max[i] * frac)


## Drain every battery by a share (EMP); family "shield" = only shields.
static func drain_energy(s: Node, frac: float, family := "") -> void:
	for i in s.types.size():
		if s.store_max[i] > 0.0 and kind(s.types[i]) == "energy" and (family == "" or Defs.family(s.types[i]) == family):
			s.store[i] = maxf(0.0, s.store[i] - s.store_max[i] * frac)
	pack(s)


## Host: sync bytes plus the old summary numbers the HUD reads (fuel %,
## shield power %).
static func pack(s: Node) -> void:
	var b := PackedByteArray()
	b.resize(s.types.size() + 1)
	b[s.types.size()] = clampi(roundi(s.reactor_store * SCALE), 0, 255)
	var gun := Vector2.ZERO
	var sh := Vector2.ZERO
	for i in s.types.size():
		b[i] = clampi(roundi(s.store[i] * SCALE), 0, 255)
		if s.store_max[i] <= 0.0:
			continue
		if Defs.family(s.types[i]) == "shield":
			sh += Vector2(s.store[i], s.store_max[i])
		elif kind(s.types[i]) == "energy":
			gun += Vector2(s.store[i], s.store_max[i])
	s.fuel = 100.0 * gun.x / gun.y if gun.y > 0.0 else 100.0
	s.shield_power = 100.0 * sh.x / sh.y if sh.y > 0.0 else 100.0
	if b != s.store_bytes:
		s.store_bytes = b


static func unpack(s: Node) -> void:
	var n: int = s.store_bytes.size() - 1
	if n < 0:
		return
	if s.store.size() != n:
		s.store.resize(n)
	for i in n:
		s.store[i] = s.store_bytes[i] / SCALE
	s.reactor_store = s.store_bytes[n] / SCALE
