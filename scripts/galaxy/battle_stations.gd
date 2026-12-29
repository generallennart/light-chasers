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
const SHELLS := 16                # volleys ready in each gun: 80 s
const SLOW := 16.0                # charges per volley once they are gone: the odd shell
const STAY := 20.0                # s until it stands down after the last big ship left
const REFILL := 5.0               # s per volley put back while nobody big is near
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
	if not has(base):
		return false
	if not arena.multiplayer.is_server():
		return told(base)   # a guest's own look would miss what only the base's team sees
	var st: Dictionary = base.get_meta("battle", {})
	if st.is_empty():
		st = {"look": -1.0, "until": -INF, "shells": {}}
		base.set_meta("battle", st)
	var now := Defs.game_time()
	if now >= st.look:
		st.look = now + 0.5
		if _big_near(base, arena):
			if now > st.until:
				st["since"] = now
			if now > st.until:   # it was calm: the crew has filled the guns since
				for i in st.shells:
					st.shells[i] = minf(SHELLS, st.shells[i] + (now - st.until) / REFILL)
			st.until = now + STAY
	return now <= st.until


const LID_FALLS := 2.0            # s until the shutters lie (VaultLid.FALL and its bars)

## Do the shutters lie over the vault, so that a shot bursts on them?
static func lid_down(base: Node, arena: Node) -> bool:
	return on(base, arena) and Defs.game_time() - lid_since(base) >= LID_FALLS


## When they began to fall. A guest has no such note (only `told`): there they lie at once.
static func lid_since(base: Node) -> float:
	return float(base.get_meta("battle", {}).get("since", -LID_FALLS))


static func _big_near(base: Node, arena: Node) -> bool:
	return not big_near(base, arena).is_empty()


## What a guest is told: the last byte of the base's charges (CombatShip.pack_interior).
static func told(base: Node) -> bool:
	return not base.charge_bytes.is_empty() and base.charge_bytes[-1] == 1


## The enemies near that are big enough to shut the vault. A guest does not know what
## the base's team sees.
static func big_near(base: Node, arena: Node) -> Array:
	var knows: bool = arena.multiplayer.is_server()
	return arena.ships.values().filter(func(s: Node) -> bool:
		return s.alive and s.team != base.team and str(s.design.get("class", "")) in Defs.WEAPONS[GUN].tracks \
				and arena.same_space(base, s) and s.global_position.distance_to(base.global_position) <= reach() \
				and (not knows or arena.Bot.sees(base, s, arena)))   # else its shutters gave a cloaked frigate away (vision, 29 Dec)


## A volley of part i leaves: how many charges until the next one.
static func volley(base: Node, i: int, arena: Node) -> float:
	if base.types[i] != GUN or not on(base, arena):
		return 1.0
	var shells: Dictionary = base.get_meta("battle").shells
	shells[i] = maxf(0.0, float(shells.get(i, SHELLS)) - 1.0)
	return 1.0 if shells[i] >= 1.0 else SLOW


## The weapon part i fires with just now.
static func weapon(base: Node, i: int, arena: Node) -> String:
	return SHELL if base.types[i] == GUN and on(base, arena) else str(Defs.MODULES[base.types[i]].weapon)


## Share of a hit on the vault that gets through the shutters.
static func through(base: Node, i: int, arena: Node) -> float:
	return OPEN_HP / Outpost.VAULT_HP if base.types[i] == "vault" and on(base, arena) else 1.0
