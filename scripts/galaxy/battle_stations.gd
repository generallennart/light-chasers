class_name BattleStations
## A frigate or anything bigger within reach of an Outpost's heavy roof guns
## sends it to battle stations (vision 28 Dec, specs/outpost-battle-stations-plan.md):
## shutters close over its vault and those guns fire shells that hurt. The shells
## have to be fed: each gun has SHELLS ready, after that one comes every SLOW
## charges. So a full crew pays on its way in, and two people, who need four
## times as long, pay the same and then have time to mend. With only corvettes
## near, the vault stays open and is softer.
## By what the raiders are, never by how hard they shoot: holding fire must not pay.

const GUN := "laser_heavy"        # the part; its "tracks" are the classes that count, its "range" the reach
const SHELL := "laser_shell"      # what it fires at battle stations
const BOLT := "laser_plain"       # what a person's gun goes on with after them
const SHELLS := 16                # volleys ready in each gun: 80 s
const SMALL := 0.75               # what a hard shell does to a ship smaller than a frigate. Three Rangers by hand (controls, 29 Dec): with 1.0 the first fell in the shells' 80 s in 6 of 9 raids and none of those opened, with 0.5 all 6 opened and one ship was lost
const SLOW := 16.0                # charges per volley once they are gone: the odd shell
const STAY := 20.0                # s until it stands down after the last big ship left
const REFILL := 5.0               # s per volley put back while nobody big is near
static var HAND := not "--no-roof-by-hand" in OS.get_cmdline_user_args()   # a person at a roof gun: see by_hand. On since v0.24 (vision, after QA's raids with two at home, 29 Dec); the switch is for benches
static var PLAIN := not "--no-plain-bolts" in OS.get_cmdline_user_args()   # by hand, its hard shells gone, a gun goes on with its plain bolts (QA, 29 Dec: a seat with nothing to do after 80 s)
const HAND_REACH := 640.0         # m: a small ship further off than this dodges even a person's shells
const HAND_FAR := HAND_REACH / 0.98   # where that ends: the weapon bar counts a gun as reaching from 0.98 of it (VolleyBar.EDGE), so all say 640
const FAR_SCATTER := 0.006         # rad each way past HAND_REACH: the shells find the ship, seldom the part. 0.03, 0.012: a frigate at 690 m went unhurt; 0: it lost every gun on its way in
const PLACE_FOR := 1.0            # s a gun keeps the place it drew on a small ship: every volley another
const SMALL_WORDS := "SMALL SHIP: SHOTS HIT IT, YOU CANNOT CHOOSE THE PART"
const OPEN_HP := 3.0              # the vault's multiplier with the shutters open (Outpost.VAULT_HP with them shut)


static func has(base: Node) -> bool:
	return bool(base.design.get("battle_stations", false))


## Dev (--no-battle-stations): the Outpost of v0.21, to compare.
static func wanted() -> bool:
	return not "--no-battle-stations" in OS.get_cmdline_user_args()


static func reach() -> float:
	return Defs.WEAPONS[GUN].range


## Is a big enemy near enough? Looked up twice a second, remembered for STAY.
## The base asks every frame (CombatShip): left to its own shots, which come rarely
## once the shells are gone, it thought the enemy had left and filled them up.
static func on(base: Node, arena: Node) -> bool:
	if arena == null or not has(base):   # no arena round a picture of it (ShipPortrait)
		return false
	if not arena.multiplayer.is_server():
		return told(base)   # a guest's own look would miss what only the base's team sees
	var st: Dictionary = base.get_meta("battle", {})
	if st.is_empty():
		st = {"look": -1.0, "until": -INF, "shells": {}}
		base.set_meta("battle", st)
	var now := Defs.game_time()
	if now >= st.look:
		if now > st.until:   # it is calm: the crew fills the guns that have not fired for a while, whoever sits there
			for i in st.shells:
				if now - float(st.get("shot", {}).get(i, -INF)) > STAY or not by_hand(base, i):
					st.shells[i] = minf(SHELLS, st.shells[i] + maxf(now - float(st.get("fed", now)), 0.0) / REFILL)
		st["fed"] = now
		st.look = now + 0.5
		if _big_near(base, arena):
			if now > st.until:
				st["since"] = now
			st.until = now + STAY
	return now <= st.until


const LID_FALLS := 2.0            # s until the shutters lie (VaultLid.FALL and its bars)

## Do the shutters lie over the vault, so that a shot bursts on them?
static func lid_down(base: Node, arena: Node) -> bool:
	return on(base, arena) and Defs.game_time() - lid_since(base) >= LID_FALLS


## When they began to fall. A guest has no such note (only `told`): there they lie at once.
static func lid_since(base: Node) -> float:
	return float(base.get_meta("battle", {}).get("since", -LID_FALLS))


static func is_roof(base: Node, i: int) -> bool:
	return base.types[i] == GUN and has(base)


## A person sits at this roof gun: by hand it follows any ship and fires its hard
## shells at it (vision, 29 Dec, a trial, specs/base-buys-time-plan.md). The staff
## stay too slow for a small one, so this is what somebody at home adds.
static func by_hand(base: Node, i: int) -> bool:
	if not HAND or not is_roof(base, i) or base.arena_node == null:
		return false
	if base.has_meta("bench_hand"):   # dev (--vault-hand): as if somebody sat there
		return true
	var crew: Dictionary = base.arena_node.crew
	return crew.values().any(func(c: Dictionary) -> bool: return int(c.get("ship", 0)) == base.ship_id and c.get("seat", "") == base.seat_of[i] and BotBoard.person(c))


const SEEN := 60.0                # s raiders read that a roof gun follows small ships, after its last shot at one

## A bolt leaves base `b` (every peer): a shell that flies at a small enemy ship shows
## that somebody turns this gun by hand. Raiders are told what they could see, never
## who sits where (vision, 29 Dec).
static func saw_shot(arena: Node, b: Node, weapon: String, pos: Vector3, vel: Vector3, seat: String) -> void:
	if not weapon in [SHELL, BOLT] or b == null or not has(b) or on(b, arena):   # with a frigate about, the staff fire them too
		return
	for s in arena.ships.values():
		var way: Vector3 = s.global_position - pos
		if s.alive and s.team != b.team and arena.same_space(b, s) and not str(s.design.get("class", "")) in Defs.WEAPONS[GUN].tracks \
				and way.length() < reach() * 1.5 and vel.normalized().cross(way).length() < s.radius * 2.0 and vel.dot(way) > 0.0:
			var seen: Dictionary = b.get_meta("by_hand_seen", {})
			seen[seat] = Defs.game_time()
			b.set_meta("by_hand_seen", seen)
			return


static func hand_seen(b: Node, i: int) -> bool:
	return HAND and is_roof(b, i) and Defs.game_time() - float(b.get_meta("by_hand_seen", {}).get(b.seat_of[i], -INF)) < SEEN


static func _big_near(base: Node, arena: Node) -> bool:
	return not big_near(base, arena).is_empty()


## What a guest is told: the last byte of the base's charges (CombatShip.pack_interior).
static func told(base: Node) -> bool:
	return not base.charge_bytes.is_empty() and (base.charge_bytes[-1] & 1) == 1


## The enemies near that are big enough to shut the vault. A guest does not know what
## the base's team sees.
static func big_near(base: Node, arena: Node) -> Array:
	var knows: bool = arena.multiplayer.is_server()
	return arena.ships.values().filter(func(s: Node) -> bool:
		return s.alive and s.team != base.team and str(s.design.get("class", "")) in Defs.WEAPONS[GUN].tracks \
				and arena.same_space(base, s) and s.global_position.distance_to(base.global_position) <= reach() \
				and (not knows or arena.Bot.sees(base, s, arena)))   # else its shutters gave a cloaked frigate away (vision, 29 Dec)


static var _soft := {}

## The weapon as this ship feels it: a hard shell is made for thick hulls and does less
## to a ship smaller than a frigate, whoever fires it (vision, 29 Dec).
static func against(w: String, s: Node) -> Dictionary:
	if w != SHELL or str(s.design.get("class", "")) in Defs.WEAPONS[GUN].tracks or s.design.get("base", false):
		return Defs.WEAPONS[w]
	if _soft.is_empty():
		_soft = Defs.WEAPONS[SHELL].duplicate()
		_soft.damage *= SMALL
	return _soft


## How much a roof gun's shells stray: past HAND_REACH they fly at the ship, not at the
## part somebody marked. With a sure aim a person broke a frigate's guns one by one on
## its way in, 960 to 640 m, before one of them reached (controls, 29 Dec: 0 of 7).
static func scatter(base: Node, i: int, arena: Node) -> float:
	if not is_roof(base, i):
		return 0.0
	for s in arena.ships.values():
		if s.alive and s.team != base.team and arena.same_space(base, s) and s.global_position.distance_to(base.global_position) <= HAND_FAR:
			return 0.0
	return FAR_SCATTER


## An Outpost's guns hit a small ship, never a chosen part of it. A Ranger has three
## guns and each dies from one volley: once somebody at home marked them, three
## Rangers had none left after 45 s, whoever fired (specs/small-ship-marks-plan.md).
## One rule for a person and the staff: no part can be marked at all, every volley
## goes to another place on the hull (what the staff always did, Outpost.STAFF_AIM).
static func no_part(base: Node, target: Node) -> bool:
	return base != null and target != null and has(base) and target.team != base.team and not target.design.get("base", false) \
			and not str(target.design.get("class", "")) in Defs.WEAPONS[GUN].tracks


## Where the volley at a small ship goes: a part of its hull that lies open.
static func place(base: Node, target: Node) -> Vector3:
	var had: Array = base.get_meta("small_place", [0, -1, -INF])
	var now := Defs.game_time()
	if had[0] != target.ship_id or now > float(had[2]) or had[1] < 0 or had[1] >= target.hp.size() or target.hp[had[1]] <= 0.0:
		had = [target.ship_id, base.arena_node.Bot._staff_part(base, target), now + PLACE_FOR]
		base.set_meta("small_place", had)
	return target.global_transform * target.cell_pos(had[1]) if had[1] >= 0 else target.global_position


## A volley of part i leaves: how many charges until the next one.
static func volley(base: Node, i: int, arena: Node) -> float:
	if base.types[i] != GUN or not (on(base, arena) or by_hand(base, i)):
		return 1.0
	var st: Dictionary = base.get_meta("battle")
	var left := float(st.shells.get(i, SHELLS))
	var hand := PLAIN and by_hand(base, i)
	st.get_or_add("plain", {})[i] = hand and left < 1.0
	st.get_or_add("shot", {})[i] = Defs.game_time()
	st.shells[i] = maxf(0.0, left - 1.0)
	return 1.0 if hand or st.shells[i] >= 1.0 else SLOW


## Hard shells left in the roof guns that still stand, for the seat's line. Every
## screen: guests read it from the same byte as the shut vault (packed).
static func shells_left(base: Node) -> int:
	if base.arena_node != null and not base.arena_node.multiplayer.is_server():
		return base.charge_bytes[-1] >> 1 if not base.charge_bytes.is_empty() else 0
	var n := 0
	for i in base.types.size():
		if is_roof(base, i) and base.hp[i] > 0.0:
			n += int(base.get_meta("battle", {}).get("shells", {}).get(i, SHELLS))
	return n


## The last byte of the base's charges: is the vault shut, and how many shells are left.
static func packed(base: Node) -> int:
	return int(on(base, base.arena_node)) | mini(shells_left(base), 127) << 1


## What the seat says of them, "" while more than half are there: a gun that falls
## silent without a word is a broken gun to whoever sits there (QA, 29 Dec).
static func shell_words(base: Node, guns: Array) -> String:
	var mine: Array = guns.filter(func(i: int) -> bool: return is_roof(base, i) and base.hp[i] > 0.0)
	if mine.is_empty() or not PLAIN:
		return ""
	var left := shells_left(base)
	if left > mine.size() * SHELLS / 2:
		return ""
	if left > 0:
		return "HARD SHELLS LEFT: %d" % left
	# How they come back (vision, 29 Dec). Both roof guns are one seat: there is no other to change to.
	return "HARD SHELLS GONE, WEAK BOLTS: " + ("NEW ONES ONCE THE BIG SHIP IS GONE" if on(base, base.arena_node) else "REST THE GUN %d s FOR NEW ONES" % int(STAY))


## The weapon part i fires with just now.
static func weapon(base: Node, i: int, arena: Node) -> String:
	if base.types[i] == GUN and base.get_meta("battle", {}).get("plain", {}).get(i, false) and by_hand(base, i):
		return BOLT
	return SHELL if base.types[i] == GUN and (on(base, arena) or by_hand(base, i)) else str(Defs.MODULES[base.types[i]].weapon)


## Share of a hit on the vault that gets through the shutters.
static func through(base: Node, i: int, arena: Node) -> float:
	return OPEN_HP / Outpost.VAULT_HP if base.types[i] == "vault" and on(base, arena) else 1.0
