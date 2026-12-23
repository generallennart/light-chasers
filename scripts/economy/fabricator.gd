class_name Fabricator
extends RefCounted
## The fabricator room (rare matter, step 2; specs/fabricator-room-plan.md,
## passed by vision 23 Dec 2026). One rule: what you bring decides what it
## makes. No menu.
##   In by hand: rare matter and Ferrite (Ferrite also comes by itself from the
##   hold if a storage room touches the machine). JOB_TIME later the result lies in
##   the OUT tray, to be carried away. A base works from its own store and puts
##   the result back there.
##   A hit on the room loses what is in the IN tray and in the press. What lies
##   finished in the OUT tray survives until the room is lost.
## OFF unless --fabricator or the match setting "fabricator" (until seen played).
##
## State, host-authoritative, on the ship as meta "fabs": {module: job}, job =
##   {"kind": rare matter it works on, "rare": n, "ferrite": n (IN tray),
##    "left": seconds (0 = idle), "out": n finished, "hp": hp at the last look,
##    "lost": kind lost to a hit, "lost_t": seconds the line about it stays}.
## Clients get the same dictionary with the economy snapshot (4 times a second).

const PART := "fabricator"
const JOB_TIME := 30.0
## What each rare matter becomes. Numbers are knobs, worked out and not played.
const RECIPES := {
	"heavy_metals": {"make": "dense_shell", "n": 6, "rare": 1, "ferrite": 10},
	"neutronium": {"make": "plate", "n": 1, "rare": 2, "ferrite": 20},
}
## The IN tray holds this many batches beside the one in the press.
const IN_BATCHES := 2
## The machine waits when this many batches lie in the OUT tray.
const OUT_BATCHES := 3
## HP lost at once (within one 0.1 s step) that count as a hit: a scratch or a
## fire eating at the room does not.
const HIT_HP := 8.0
const LOST_LINE := 10.0


static func on() -> bool:
	return "--fabricator" in OS.get_cmdline_user_args() or bool(Net.settings.get("fabricator", false))


static func make_of(kind: String) -> String:
	return str(RECIPES.get(kind, {}).get("make", ""))


static func state(s: Node, i: int) -> Dictionary:
	return s.get_meta("fabs", {}).get(i, {})


static func _state_rw(s: Node, i: int) -> Dictionary:
	if not s.has_meta("fabs"):
		s.set_meta("fabs", {})
	var all: Dictionary = s.get_meta("fabs")
	if not all.has(i):
		all[i] = {"kind": "", "rare": 0, "ferrite": 0, "left": 0.0, "out": 0, "hp": s.hp[i], "lost": "", "lost_t": 0.0}
	return all[i]


static func is_fab(s: Node, i: int) -> bool:
	return i >= 0 and i < s.types.size() and s.types[i] == PART and s.hp[i] > 0.0


static func has_power(s: Node, i: int) -> bool:
	return s.has_power() and s.is_online(i)


# --- Carrying in and out ----------------------------------------------------------

static func register(st: Storage) -> void:
	for kind in RECIPES.keys() + ["ferrite"]:
		st.register_sink(kind, func(s, i, n): return bring(s, i, kind, int(n)))
	for kind in RECIPES:
		var made := make_of(kind)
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
			if at == "" or k == at:
				need = maxi(need, int(RECIPES[k].ferrite))
		return maxi(0, need * IN_BATCHES - int(j.get("ferrite", 0)))
	if not RECIPES.has(kind) or (at != "" and at != kind):
		return 0
	return maxi(0, int(RECIPES[kind].rare) * IN_BATCHES - int(j.get("rare", 0)))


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
	return make_of(j.get("kind", "")) if int(j.get("out", 0)) > 0 else ""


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
				j.out += int(RECIPES[j.kind].n)
		if j.left <= 0.0:
			_start(j)
		if base and int(j.out) > 0:
			j.out -= roundi(Storage.current.put(s, make_of(j.kind), j.out))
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
	var r: Dictionary = RECIPES.get(j.kind, {})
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
			if (j.kind == "" or j.kind == kind) and st.count(s, kind) >= RECIPES[kind].rare:
				j.kind = kind
				j.rare += roundi(st.take(s, kind, RECIPES[kind].rare))
				break
	if j.kind == "" or int(j.rare) < int(RECIPES[j.kind].rare):
		return
	var short: int = int(RECIPES[j.kind].ferrite) - int(j.ferrite)
	if short > 0 and (base or next_door(s, i)):
		j.ferrite += int(st.take(s, "ferrite", mini(short, int(st.count(s, "ferrite")))))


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
	if Items.is_rare(holding) and not RECIPES.has(holding):
		return "%s: sell it at an Exchange" % Items.label(holding)
	var j := state(s, i)
	if float(j.get("lost_t", 0.0)) > 0.0:
		return "FABRICATOR HIT: the %s inside is lost" % Items.label(j.lost)
	var kind: String = j.get("kind", "")
	if kind == "" and RECIPES.has(holding):
		return "%s: %d %s and %d Ferrite" % [made_name(holding), int(RECIPES[holding].rare), Items.label(holding), int(RECIPES[holding].ferrite)]
	if kind == "" and not next_door(s, i):
		return "FABRICATOR: no storage room beside it"
	if kind == "":
		return "FABRICATOR: bring rare matter"
	var made := made_name(kind)
	if RECIPES.has(holding) and holding != kind:
		return "%s first: take it out, then bring %s" % [made, Items.label(holding)] if int(j.out) > 0 else "Busy with %s: bring %s after it" % [Items.label(kind), Items.label(holding)]
	if j.left > 0.0:
		return "%s: %d s" % [made, ceili(j.left)] + ("   %d ready" % int(j.out) if int(j.out) > 0 else "")
	if int(j.out) > 0:
		return "%s ready: take it" % made if int(j.out) == 1 else "%d ready: take them" % int(j.out) if int(RECIPES[kind].n) == 1 else "%d %s ready: take them" % [int(j.out), Items.label(make_of(kind))]
	var r: Dictionary = RECIPES[kind]
	var no_rare: int = int(r.rare) - int(j.rare)
	if no_rare > 0:
		return "%s: %d more %s" % [made, no_rare, Items.label(kind)]
	return "%s: %d Ferrite missing%s" % [made, int(r.ferrite) - int(j.ferrite), "" if next_door(s, i) else ", no storage room beside it"]


static func made_name(kind: String) -> String:
	var n := Items.label(make_of(kind))
	return n.left(1).to_upper() + n.substr(1)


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
