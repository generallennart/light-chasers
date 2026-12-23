extends Node
## Measures what designing costs a player (specs/design-time-plan.md, section 6).
## In a bots-only match (--match-soak) one mining ship of team 0 plays "the
## player". At minute 10 its player leaves for the builder for AWAY_MIN minutes.
##
##   --away-case=base    never left: the usual bot flies on (the yardstick)
##   --away-case=still   nobody flies the ship
##   --away-case=standin a careful stand-in flies it (goes home when hurt)
##   --away-case=pay     nobody flies it, the team is paid the player's own
##                       earlier rate for each minute
##   --away-case=both    stand-in, and pay tops it up to that rate
##
## Prints "[away] ..." lines at the start and at 5, 15 and 25 min after it.
## "earned" counts ore value unloaded at a base, per ship.

const AWAY_MIN := 15.0
const MARKS := [5.0, 15.0, 25.0]   # minutes after leaving

var econ: Node
var arena: Node
var kind := "base"
var at_min := 10.0       # --away-at=MIN (short trials)
var ship_id := 0
var rate := 0.0          # value per minute the player earned before leaving
var mates := 0.0         # the same, averaged over the team's other three players
var paid := 0.0
var _start := {}
var _next_mark := 0
var _pay_t := 0.0
var _pay_from := 0.0
var _lost_at := -1.0
var _done := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--away-case="):
			kind = a.trim_prefix("--away-case=")
		elif a.begins_with("--away-at="):
			at_min = float(a.trim_prefix("--away-at="))


func _physics_process(_delta: float) -> void:
	if _done or not multiplayer.is_server():
		return
	var t: float = econ.time / 60.0
	if t < at_min:
		return
	if _start.is_empty():
		_leave()
		return
	var s = arena.ships.get(ship_id)
	if _lost_at < 0.0 and (s == null or not s.alive):
		_lost_at = t - at_min
	if t - at_min >= AWAY_MIN and s != null:
		for m in ["nobody_flies", "stand_in", "stand_in_hurt"]:
			if s.has_meta(m):
				s.remove_meta(m)
	elif econ.time - _pay_t >= 60.0:
		_pay_t += 60.0
		if kind in ["pay", "both"]:
			_pay()
	if t - at_min >= MARKS[_next_mark]:
		_report(MARKS[_next_mark])
		_next_mark += 1
		_done = _next_mark >= MARKS.size()


## The player is the farmer that earned the most so far (a busy player); its
## teammates are the other farmers and one fighter, who earns nothing.
func _leave() -> void:
	var farmers := []
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team == 0 and FarmBot.wants(s, econ) and not econ.is_parked(id):
			farmers.append(s)
	if farmers.is_empty():
		return   # try again next step
	farmers.sort_custom(func(a, b): return _earned(a) > _earned(b))
	var me = farmers[0]
	ship_id = me.ship_id
	rate = _earned(me) / at_min
	var sum := 0.0
	for i in range(1, mini(3, farmers.size())):
		sum += _earned(farmers[i])
	mates = sum / 3.0 / at_min
	_pay_t = econ.time
	_pay_from = _earned(me)
	_start = _team()
	_start["me"] = _earned(me)
	match kind:
		"still", "pay":
			me.set_meta("nobody_flies", true)
		"standin", "both":
			me.set_meta("stand_in", true)
	print("[away] case %s: %s (ship %d) leaves at min %.1f, earned %.1f a min so far, teammates %.1f" % [kind, me.display_name(), ship_id, econ.time / 60.0, rate, mates])


func _earned(s: Node) -> float:
	return float(s.get_meta("earned", 0.0)) if s != null else 0.0


## One minute's pay: what the player used to earn, minus what the ship brought.
## Over the whole absence, so a stand-in's trip that ends a minute later counts.
func _pay() -> void:
	var s = arena.ships.get(ship_id)
	var brought: float = _earned(s) - _pay_from if s != null else 0.0
	var due: float = rate * (econ.time / 60.0 - at_min) - brought - paid
	if due <= 0.0:
		return
	var f: float = due * EconDefs.START_FERRITE_SHARE
	var v: float = due - f
	paid += econ.team_store(0, "ferrite", f)
	paid += econ.team_store(0, "volatiles", v / EconDefs.MATERIALS.volatiles.value) * EconDefs.MATERIALS.volatiles.value


func _team() -> Dictionary:
	var st: Dictionary = econ.stats[0]
	var fleet := 0.0
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team == 0 and not econ.is_base(s):
			fleet += EconDefs.design_value(s.design)
	return {"unloaded": float(st.get("unloaded", 0.0)), "income": float(st.get("income", 0.0)), "lost": float(st.get("lost", 0.0)),
		"store": EconDefs.value_of(econ.team_refined(0)) + EconDefs.value_of(econ.team_raw(0)), "fleet": fleet}


func _report(mark: float) -> void:
	var now := _team()
	var s = arena.ships.get(ship_id)
	print("[away] CASE %s +%d min: me %d (rate %.1f, mates %.1f) paid %d | team unloaded %d income %d lost %d store %d fleet %d | ship %s" % [kind, int(mark),
		int(_earned(s) - _start.me) if s != null else -1, rate, mates, int(paid),
		int(now.unloaded - _start.unloaded), int(now.income - _start.income), int(now.lost - _start.lost), int(now.store - _start.store), int(now.fleet - _start.fleet),
		"alive" if _lost_at < 0.0 else "lost at +%.1f" % _lost_at])
