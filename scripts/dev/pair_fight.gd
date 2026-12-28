extends "res://scripts/dev/whole_fight.gd"
## Two attackers on one big ship: does one of them get at its side? You fly one
## with real keys (whole_fight.gd), a bot the other, --pair-wing=DESIGN (none:
## alone). --pair-way=apart: you circle away from the other one without end;
## beside: to and fro, as a pilot does who does not think of the other.
## Counted twice a second from the first hit: which side of the enemy each of
## you has before it, how far apart you stand seen from it, whom it aims at.

const Face := preload("res://scripts/dev/armour_face.gd")
const ABREAST := 80.0   # m between you at the start

var way := "beside"
var wing: Node
var _seen := {"you": {}, "wing": {}}
var _apart: Array = []
var _aims := {"you": 0, "wing": 0, "nobody": 0}
var _hp: Array = []
var _shield := 0.0
var _hits := {"shield": 0.0, "armour": 0.0, "hull": 0.0, "system": 0.0}
var _broke: Array = []
var _began := -1.0
var _next := 0.0
var _foe: Node
var _over := {}         # ship -> s after the first hit at which it was lost
var _t_last := 0.0


func run(gun: bool) -> void:
	var other := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pair-wing="):
			other = a.trim_prefix("--pair-wing=")
		elif a.begins_with("--pair-way="):
			way = a.trim_prefix("--pair-way=")
	var s = pt.ship()
	s.set_meta("dev_people", Array(s.seats()).filter(func(x): return x != "helm"))
	s._ctl_key = []
	if other != "":
		var id: int = pt.arena.spawn_ship_at(s.team, other, {}, s.global_position - s.global_basis.x * ABREAST, s.global_rotation.y, int(s.system))
		await pt.wait(0.3)
		wing = pt.arena.ships.get(id)
	if way == "apart":
		flip_every = INF
	await pt.frames(3)
	await super(gun)


func _each(at: float, t: Node) -> void:
	_t_last = at
	if _foe == null:
		_foe = t
		_hp = Array(t.hp)
		_shield = t.shield_hp
	var s = pt.ship()
	var lost := maxf(_shield - t.shield_hp, 0.0)
	_hits.shield += lost
	_shield = t.shield_hp
	for i in mini(_hp.size(), t.hp.size()):
		if t.hp[i] < _hp[i]:
			lost += _hp[i] - t.hp[i]
			var k: String = Face.kind(t.types[i])
			_hits[k] += _hp[i] - t.hp[i]
			if t.hp[i] <= 0.0 and k == "system":
				_broke.append([snappedf(at - maxf(_began, 0.0), 0.1), t.types[i]])
		_hp[i] = t.hp[i]
	if _began < 0.0 and lost > 0.0:
		_began = at
	if wing != null and not _over.has("wing") and not (is_instance_valid(wing) and wing.alive):
		_over["wing"] = snappedf(at - maxf(_began, 0.0), 0.1)
	if _began < 0.0 or at < _next:
		return
	_next = at + 0.5
	var there: bool = wing != null and is_instance_valid(wing) and wing.alive
	for row: Array in [["you", s]] + ([["wing", wing]] if there else []):
		var side: String = Face.face_word(Face.face_to(t, row[1].global_position))
		_seen[row[0]][side] = _seen[row[0]].get(side, 0) + 1
	if there:
		_apart.append(roundi(rad_to_deg((s.global_position - t.global_position).angle_to(wing.global_position - t.global_position))))
	_aims["you" if t.target_id == s.ship_id else ("wing" if there and t.target_id == wing.ship_id else "nobody")] += 1


func _extra() -> Dictionary:
	var sum: float = _hits.values().reduce(func(a, b): return a + b, 0.0)
	var share := {}
	for k in _hits:
		share[k] = snappedf(_hits[k] / maxf(sum, 1.0), 0.01)
	return {"way": way, "wing": wing.display_name() if is_instance_valid(wing) else ("lost" if wing != null else "none"), "first_hit_s": snappedf(_began, 0.1),
		"foe_took": roundi(sum), "foe_took_on": share, "foe_first": _broke.slice(0, 3), "foe_systems": _broke.size(), "their_side": _seen,
		"apart_deg": [_apart.front(), _apart.max(), _apart.back()] if not _apart.is_empty() else [], "aims_at": _aims, "lost": _over, "fight_s": snappedf(_t_last - maxf(_began, 0.0), 0.1)}
