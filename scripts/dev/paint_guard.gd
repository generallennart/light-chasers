extends Node
## --paint-guard: does every part of every ship look the way a fresh coat of
## paint would make it look? A ship is painted only when something changed
## (CombatShip._look_again), so whatever _paint reads and _look_of leaves out
## would stay stale. Four times a second it notes how each part looks, paints
## it afresh and compares. Any match or test can run with it, also a friend's:
## "[paint] FAULT ..." lines, and one "[paint] ..." sum every five seconds.

const EVERY := 15   # steps

var arena: Node
var _n := 0
var _looked := 0
var _faults := 0
var _late := {}   # ship id * 1000 + part -> times running that its state was not painted yet


func _physics_process(_d: float) -> void:
	_n += 1
	if _n % 300 == 0:
		print("[paint] %d parts looked at, %d faults" % [_looked, _faults])
	if _n % EVERY:
		return
	for id in arena.ships:
		var s = arena.ships[id]
		if is_instance_valid(s) and s.is_inside_tree() and not s._mats.is_empty() and s._hulk == null:
			_look(s)


func _look(s: Node) -> void:
	var n := mini(s._mats.size(), s.types.size())
	# 1. Did what came get painted? A friend's copy hears of its own ship 30 times a second.
	if not multiplayer.is_server():
		for i in n:
			var k: int = s.ship_id * 1000 + i
			if i >= s._looks.size() or s._looks[i] != s._look_of(i):
				_late[k] = _late.get(k, 0) + 1
				if _late[k] == 3:
					_fault(s, i, "its state has waited for paint for half a second")
			else:
				_late.erase(k)
	# 2. Is the paint all that a fresh coat would give?
	s._look_again()
	var now: float = Time.get_ticks_msec() / 1000.0
	for i in n:
		if i < s.hit_time.size() and now - s.hit_time[i] < 5.0:
			continue   # its flash may still run (game time, slower than the clock here)
		var was := _of(s, i)
		s._paint(i)
		var new := _of(s, i)
		_looked += 1
		for k in new:
			if was.get(k) != new[k]:
				_fault(s, i, "%s was %s, fresh paint gives %s" % [k, was.get(k), new[k]])
				break


func _fault(s: Node, i: int, what: String) -> void:
	_faults += 1
	if _faults <= 40:
		print("[paint] FAULT ship %d %s part %d %s (hp %.0f, ghost %d, on %s): %s" % [s.ship_id, s.design.name, i, s.types[i], s.hp[i], s.ghost[i], s.is_online(i), what])


func _of(s: Node, i: int) -> Dictionary:
	var m: StandardMaterial3D = s._mats[i]
	var out := {"colour": m.albedo_color, "clear": m.transparency, "lit": m.emission_enabled, "light": m.emission, "strength": m.emission_energy_multiplier, "line": m.next_pass}
	if s._far_hull:
		out["far"] = s._far_hull._colour(i)
	if s._sign:
		out["sign"] = s._sign.mesh.surface_get_arrays(0) if s._sign.mesh else []
	if s.has_meta("off_lines"):
		out["off line"] = s.get_meta("off_lines")._full.has(i)
	_deep(s._meshes[i], "", out)
	return out


func _deep(n: Node, at: String, out: Dictionary) -> void:
	if n is Node3D and not n is ThrusterPlume:
		out[at + " shown"] = n.visible
		out[at + " size"] = n.scale if at == "" else Vector3.ONE   # barrels and doors move by themselves
	if n is MeshInstance3D:
		out[at + " paint"] = n.material_override
		out[at + " over"] = n.material_overlay
	for c in n.get_children():
		_deep(c, "%s/%s" % [at, c.get_index()], out)
