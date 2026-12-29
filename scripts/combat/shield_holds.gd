class_name ShieldHolds
## Is a ship's fire wasted on one side's shield? Two people in a frigate shot
## at an Outpost's front for 400 s: the shield there filled up again between
## their shells and took more than any part (measured, 29 Dec), while the same
## two people a quarter round it had the vault open after 256 s. Vision's word
## SHIELD HOLDS for the target window: over the last 20 s more than half of
## your ship's damage ended on that side's shield, although you have been at it
## for longer than that. Three Rangers keep the same shield down: no word.
## Every machine hears every hit (combat_arena._impact) and counts by itself.

const SPAN := 20.0     # s looked back
const ON := 0.5        # of the damage on one side's shield: it holds
const OFF := 0.35      # and stops holding below this (no flicker)
const LEAST := 60.0    # damage in the span; less says nothing
const REST := 20.0     # s without a hit: a new fight, the first shells may meet a full shield


## A hit of ship `by` on ship t: on its shield at `at` (world), or on the hull.
static func hit(by: int, t: Node, at: Vector3, shield: bool, dmg: float) -> void:
	if by == 0 or dmg <= 0.0:
		return
	var all: Dictionary = t.get_meta("shield_holds", {})
	var now := Defs.game_time()
	var e: Dictionary = all.get(by, {})
	if e.is_empty() or now - e.last > REST:
		e = {"since": now, "hits": [], "side": -1}
		all[by] = e
	e.last = now
	e.hits.append([now, side_at(t, at) if shield else -1, dmg])
	_drop_old(e, now)
	t.set_meta("shield_holds", all)


## The side of t (its shield arc) that holds against ship `by`, or -1.
static func side(by: int, t: Node) -> int:
	var e: Dictionary = t.get_meta("shield_holds", {}).get(by, {})
	if e.is_empty():
		return -1
	var now := Defs.game_time()
	_drop_old(e, now)
	var sum := 0.0
	var on := {}
	for h in e.hits:
		sum += h[2]
		if h[1] >= 0:
			on[h[1]] = on.get(h[1], 0.0) + h[2]
	var was: int = e.side
	e.side = -1
	if sum >= LEAST and now - e.since >= SPAN:
		for a in on:
			if on[a] / sum > (OFF if a == was else ON):
				e.side = a
	return e.side


## Which shield arc of t covers the place `at`: the one facing it most.
static func side_at(t: Node, at: Vector3) -> int:
	var d: Vector3 = (t.global_transform.affine_inverse() * at).normalized()
	var best := -1
	var most := -2.0
	for a in mini(t.shield_mods.size(), t.shield_arc_hp.size()):
		var v: float = d.dot(t.arc_dir(a))
		if v > most:
			most = v
			best = a
	return best


static func _drop_old(e: Dictionary, now: float) -> void:
	while not e.hits.is_empty() and now - e.hits[0][0] > SPAN:
		e.hits.pop_front()
