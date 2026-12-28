class_name Fabricator
extends RefCounted
## The fabricator room (rare matter, step 2; specs/fabricator-room-plan.md,
## passed by vision 23 Dec 2026). One rule: what you bring decides what it
## makes. No menu.
##   In by hand: rare matter and Ferrite (Ferrite, or ore where there is none, also
##   comes by itself from the hold if a storage room touches the machine). JOB_TIME later the result lies in
##   the OUT tray, to be carried away. A base works from its own store and puts
##   the result back there.
##   A hit on the room loses what is in the IN tray and in the press. What lies
##   finished in the OUT tray survives until the room is lost.
##   Strange matter: a base never uses it unasked, the IN tray holds one load
##   only, a raised shield must hold it as in the storage (Phenomena._contain),
##   and a room lost with any inside leaves a strangelet cloud.
## On since v0.21 (G 28 Dec 2026); --off=fabricator or the match setting
## "fabricator" = false switches it off. It makes no antimatter warheads, those
## are sold at a dock only (vision), unless the setting "fabricator_warhead" is on.
##
## State, host-authoritative, on the ship as meta "fabs": {module: job}, job =
##   {"kind": rare matter it works on, "rare": n, "ferrite": n (IN tray),
##    "left": seconds (0 = idle), "out": n finished, "seed": the switch, "hp": hp at the last look,
##    "lost": kind lost to a hit, "lost_t": seconds the line about it stays}.
## Clients get the same dictionary with the economy snapshot (4 times a second).

const PART := "fabricator"
const JOB_TIME := 30.0
## What each rare matter becomes. Numbers are knobs, worked out and not played.
const RECIPES := {
	"heavy_metals": {"make": "dense_shell", "n": 6, "rare": 1, "ferrite": 10},
	"neutronium": {"make": "plate", "n": 1, "rare": 2, "ferrite": 20},
	STRANGE: {"make": "strange_warhead", "n": 1, "rare": 3, "ferrite": 30},
	WarheadDock.MATTER: {"make": WarheadDock.ITEM, "n": 1, "rare": 2, "ferrite": 40},
}
## A base never works on these by itself: they need a shield, or they go off.
const ASK_FIRST := [STRANGE, WarheadDock.MATTER]
## Strange matter has two uses (specs/fabricator-strange-loads-plan.md): the
## switch at the machine (key "shells", the one that also switches a gun).
const STRANGE := "strange_matter"
const SEED := {"make": "strange_seed", "n": 1, "rare": 6, "ferrite": 100}
## The IN tray holds this many batches beside the one in the press.
const IN_BATCHES := 2
## The machine waits when this many batches lie in the OUT tray.
const OUT_BATCHES := 3
## HP lost at once (within one 0.1 s step) that count as a hit: a scratch or a
## fire eating at the room does not.
const HIT_HP := 8.0
const LOST_LINE := 10.0


static func on() -> bool:
	return bool(Net.settings.get("fabricator", true))


## Can the machine use this matter in this match?
static func uses(kind: String) -> bool:
	return RECIPES.has(kind) and (kind != WarheadDock.MATTER or (WarheadDock.on() and bool(Net.settings.get("fabricator_warhead", false))))


static func recipe(kind: String, seed := false) -> Dictionary:
	if not uses(kind):
		return {}
	return SEED if kind == STRANGE and seed else RECIPES.get(kind, {})


static func make_of(kind: String, seed := false) -> String:
	return str(recipe(kind, seed).get("make", ""))


static func _recipe(j: Dictionary) -> Dictionary:
	return recipe(j.get("kind", ""), j.get("seed", false))


static func _made(j: Dictionary) -> String:
	return make_of(j.get("kind", ""), j.get("seed", false))


## The switch: warhead or seed. Only while nothing is in the press or the OUT
## tray; what lies in the IN tray counts for the new choice.
static func switch(s: Node, i: int) -> bool:
	if not is_fab(s, i):
		return false
	var j := _state_rw(s, i)
	if not j.kind in ["", STRANGE] or j.left > 0.0 or int(j.out) > 0:
		return false
	j.seed = not j.seed
	return true


## Pieces of strange matter open in the machine: they need a raised shield.
static func strange_in(s: Node) -> int:
	var n := 0
	for i in s.get_meta("fabs", {}):
		var j := state(s, i)
		if j.kind == STRANGE:
			n += int(j.rare) + (int(_recipe(j).rare) if j.left > 0.0 else 0)
	return n


static func holds_strange(j: Dictionary) -> bool:
	return j.get("kind", "") == STRANGE and (int(j.rare) > 0 or j.left > 0.0 or int(j.out) > 0)


## An antimatter warhead in the press or in the OUT tray.
static func holds_warhead(j: Dictionary) -> bool:
	return j.get("kind", "") == WarheadDock.MATTER and (j.left > 0.0 or int(j.out) > 0)


static func state(s: Node, i: int) -> Dictionary:
	return s.get_meta("fabs", {}).get(i, {})


static func _state_rw(s: Node, i: int) -> Dictionary:
	if not s.has_meta("fabs"):
		s.set_meta("fabs", {})
	var all: Dictionary = s.get_meta("fabs")
	if not all.has(i):
		all[i] = {"kind": "", "rare": 0, "ferrite": 0, "left": 0.0, "out": 0, "hp": s.hp[i], "lost": "", "lost_t": 0.0, "seed": false}
	return all[i]


static func is_fab(s: Node, i: int) -> bool:
	return i >= 0 and i < s.types.size() and s.types[i] == PART and s.hp[i] > 0.0


static func has_power(s: Node, i: int) -> bool:
	return s.has_power() and s.is_online(i)


# --- Carrying in and out ----------------------------------------------------------

static func register(st: Storage) -> void:
	for kind in RECIPES.keys() + ["ferrite"]:
		st.register_sink(kind, func(s, i, n): return bring(s, i, kind, int(n)))
	for made: String in RECIPES.values().map(func(r): return r.make) + [SEED.make]:
		st.register_source(made, func(s, i, n): return fetch(s, i, made, int(n)), func(s, i): return ready(s, i) == made)


## How many of a kind the IN tray takes now.
static func room(s: Node, i: int, kind: String) -> int:
	if not is_fab(s, i):
		return 0
	var j := state(s, i)
	var at: String = j.get("kind", "")
	if kind == "ferrite":
		# Before the rare matter is there it takes what the dearest job needs.
		var need := 0
		for k in RECIPES:
			if uses(k) and (at == "" or k == at):
				need = maxi(need, int(recipe(k, j.get("seed", false)).ferrite))
		return maxi(0, need * IN_BATCHES - int(j.get("ferrite", 0)))
	if not uses(kind) or (at != "" and at != kind):
		return 0
	var batches := 1 if kind == STRANGE else IN_BATCHES
	return maxi(0, int(recipe(kind, j.get("seed", false)).rare) * batches - int(j.get("rare", 0)))


static func bring(s: Node, i: int, kind: String, n: int) -> int:
	var got := mini(n, room(s, i, kind))
	if got <= 0:
		return 0
	var j := _state_rw(s, i)
	if kind == "ferrite":
		j.ferrite += got
	else:
		j.kind = kind
		j.rare += got
		j.lost_t = 0.0
	return got


## What lies ready in the OUT tray ("" = nothing).
static func ready(s: Node, i: int) -> String:
	if not is_fab(s, i):
		return ""
	var j := state(s, i)
	return _made(j) if int(j.get("out", 0)) > 0 else ""


static func fetch(s: Node, i: int, made: String, n: int) -> int:
	if ready(s, i) != made:
		return 0
	var j := _state_rw(s, i)
	var got := mini(n, int(j.out))
	j.out -= got
	_forget(j)
	return got


## An empty machine is free for another kind.
static func _forget(j: Dictionary) -> void:
	if int(j.rare) <= 0 and float(j.left) <= 0.0 and int(j.out) <= 0:
		j.kind = ""


# --- Working ----------------------------------------------------------------------

## Host, from the economy's base step (every 0.1 s).
static func step(econ: Node, s: Node, delta: float) -> void:
	if s.count_alive(PART) == 0 and not s.has_meta("fabs"):
		return
	for i in s.types.size():
		if s.types[i] != PART:
			continue
		if s.hp[i] <= 0.0:
			if s.has_meta("fabs") and s.get_meta("fabs").has(i):
				if holds_strange(state(s, i)):
					econ.arena.add_strange_cloud(s.global_transform * s.cell_pos(i), int(s.system))
				if holds_warhead(state(s, i)):
					WarheadDock.boom(s, i, econ.arena)
				s.get_meta("fabs").erase(i)   # the room is lost with all in it
			continue
		var j := _state_rw(s, i)
		j.lost_t = maxf(0.0, j.lost_t - delta)
		_hits(s, i, j)
		if not has_power(s, i):
			continue
		var base: bool = econ.is_base(s)
		_feed(s, i, j, base)
		if j.left > 0.0:
			j.left -= delta
			if j.left <= 0.0:
				j.left = 0.0
				j.out += int(_recipe(j).n)
		if j.left <= 0.0:
			_start(j)
		if base and int(j.out) > 0:
			j.out -= roundi(Storage.current.put(s, _made(j), j.out))
			_forget(j)


static func _hits(s: Node, i: int, j: Dictionary) -> void:
	var drop: float = j.hp - s.hp[i]
	j.hp = s.hp[i]
	if drop > HIT_HP:
		if int(j.rare) > 0 or j.left > 0.0:
			j.lost = j.kind
			j.lost_t = LOST_LINE
			j.rare = 0
			j.ferrite = 0
			j.left = 0.0
			_forget(j)


static func _start(j: Dictionary) -> void:
	var r := _recipe(j)
	if r.is_empty() or int(j.rare) < int(r.rare) or int(j.ferrite) < int(r.ferrite) or int(j.out) > int(r.n) * (OUT_BATCHES - 1):
		return
	j.rare -= int(r.rare)
	j.ferrite -= int(r.ferrite)
	j.left = JOB_TIME


## Ferrite for one job from the hold, if a storage room touches the machine. A base
## also brings the rare matter, from anywhere in its store.
static func _feed(s: Node, i: int, j: Dictionary, base: bool) -> void:
	var st := Storage.current
	if base and int(j.rare) == 0:
		for kind in RECIPES:
			if not kind in ASK_FIRST and (j.kind == "" or j.kind == kind) and st.count(s, kind) >= RECIPES[kind].rare:
				j.kind = kind
				j.rare += roundi(st.take(s, kind, RECIPES[kind].rare))
				break
	if j.kind == "" or int(j.rare) < int(_recipe(j).rare):
		return
	var short: int = int(_recipe(j).ferrite) - int(j.ferrite)
	if short > 0 and (base or next_door(s, i)):
		# A miner out there holds ore and no Ferrite: the press takes either.
		for kind in ["ferrite", Items.ore("ferrite")]:
			j.ferrite += int(st.take(s, kind, mini(int(_recipe(j).ferrite) - int(j.ferrite), int(st.count(s, kind)))))


## A storage room shares a wall with the machine. Any one will do: players do
## not choose which of their rooms the Ferrite lies in.
static func next_door(s: Node, i: int) -> bool:
	var around := {}
	for c: Vector3i in s.cells_of(i):
		for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			around[c + d] = true
	for z in Storage.current.zones(s):
		for c in z.cells:
			if around.has(c):
				return true
	return false


# --- Words ------------------------------------------------------------------------

## The one line at the machine, the first that fits (plan section 4).
## holding = the kind in your hands.
static func line(s: Node, i: int, holding := "") -> String:
	if s.types[i] != PART:
		return ""
	if s.hp[i] <= 0.0:
		return ""   # the BROKEN / hold R line is already there
	if not has_power(s, i):
		return "FABRICATOR: no power"
	if Items.is_rare(holding) and not uses(holding):
		return "%s: sell it at an Exchange" % Items.label(holding)
	var j := state(s, i)
	if float(j.get("lost_t", 0.0)) > 0.0:
		return "FABRICATOR HIT: the %s inside is lost" % Items.label(j.lost)
	var kind: String = j.get("kind", "")
	if kind == "" and uses(holding):
		var want := recipe(holding, j.get("seed", false))
		return "%s: %d %s and %d Ferrite" % [_cap(Items.label(want.make)), int(want.rare), Items.label(holding), int(want.ferrite)]
	if kind == "" and not next_door(s, i):
		return "FABRICATOR: no storage room beside it"
	if kind == "":
		return "FABRICATOR: bring rare matter"
	var made := _cap(Items.label(_made(j)))
	if uses(holding) and holding != kind:
		return "%s first: take it out, then bring %s" % [made, Items.label(holding)] if int(j.out) > 0 else "Busy with %s: bring %s after it" % [Items.label(kind), Items.label(holding)]
	if j.left > 0.0:
		return "%s: %d s" % [made, ceili(j.left)] + ("   %d ready" % int(j.out) if int(j.out) > 0 else "")
	if int(j.out) > 0:
		return "%s ready: take it" % made if int(j.out) == 1 else "%d ready: take them" % int(j.out) if int(_recipe(j).n) == 1 else "%d %s ready: take them" % [int(j.out), Items.label(_made(j))]
	var r := _recipe(j)
	var no_rare: int = int(r.rare) - int(j.rare)
	if no_rare > 0:
		return "%s: %d more %s" % [made, no_rare, Items.label(kind)]
	return "%s: %d Ferrite missing%s" % [made, int(r.ferrite) - int(j.ferrite), "" if next_door(s, i) else ", no storage room beside it"]


static func _cap(n: String) -> String:
	return n.left(1).to_upper() + n.substr(1)


const NO_SHIELD := "NO SHIELD UP: strange matter eats your ship until one is"


## More lines at the machine while you hold strange matter, or while some lies
## waiting: the other use, and what a hit costs, BEFORE anything is loaded.
static func strange_lines(s: Node, i: int, holding := "") -> Array:
	var j := state(s, i)
	if is_fab(s, i) and has_power(s, i) and uses(WarheadDock.MATTER) and (j.get("kind", "") == WarheadDock.MATTER or j.get("kind", "") == "" and holding == WarheadDock.MATTER):
		var big := range(s.types.size()).filter(func(k): return s.types[k] == Warhead.LAUNCHER and s.hp[k] > 0.0)
		var no_way: Array = [WarheadDock.ROOF.replace("this launcher", "this ship's launcher")] if not big.is_empty() and big.all(func(k): return Warhead.roofed(s, k)) else []
		return [WarheadDock.CARD, WarheadDock.CARD2, WarheadDock.DANGER] + no_way
	if not is_fab(s, i) or not has_power(s, i) or not j.get("kind", "") in ["", STRANGE]:
		return []
	if holding != STRANGE and int(j.get("rare", 0)) <= 0:
		return []
	var out := []
	# First and on an amber plate (vision 23 Dec): it costs parts within seconds.
	if s.shield_hp <= 0.0:
		out.append(NO_SHIELD)
	if j.get("left", 0.0) <= 0.0 and int(j.get("out", 0)) <= 0:
		var other := recipe(STRANGE, not j.get("seed", false))
		out.append("{shells}: make a %s instead (%d and %d Ferrite)" % [Items.label(other.make), int(other.rare), int(other.ferrite)])
	if holding == STRANGE:
		out.append("A hit here loses what is inside. A destroyed room spreads strangelets over your ship.")
	return out


## For the ship bar, all fabricators of a ship in one: {"word": "12 s" |
## "READY" | "", "frac": 0..1 of the job done}. Ready wins: somebody must come.
static func bar(s: Node, parts: Array) -> Dictionary:
	var best := {"word": "", "frac": 0.0}
	var least := INF
	for i in parts:
		var j := state(s, i)
		if ready(s, i) != "":
			return {"word": "READY", "frac": 1.0}
		var left: float = j.get("left", 0.0)
		if is_fab(s, i) and left > 0.0 and left < least:
			least = left
			best = {"word": "%d s" % ceili(left), "frac": 1.0 - left / JOB_TIME}
	return best
