extends RefCounted
## Builder selftest for the second weapon wave: the beam array's marks, its
## Fixes, the numbers before the click, the ready-made array, charge and ram.


static func kinds(d: Dictionary) -> Array:
	return DesignLib.check(d).issues.map(func(it): return it.kind).filter(func(k): return str(k).begins_with("array") or k in ["blast_beside", "ram_behind"])


static func _with(cells: Array) -> Dictionary:
	var d := {"name": "T", "cells": []}
	for c in [["helm", 0, 0, 6], ["hull", 0, 0, 5], ["hull", 0, 0, 4], ["hull", 0, 0, 3], ["reactor", 0, 0, 7], ["thruster", 0, 0, 9]] + cells:
		d.cells.append([c[0], c[1], c[2], c[3], "gun1" if DesignLib.is_weapon(c[0]) else "", "", 0, false])
	return d


static func _fixed(d: Dictionary, kind: String) -> Dictionary:
	for it in DesignLib.check(d).issues:
		if it.kind == kind and it.fix.has("part"):
			d.cells.append([it.fix.part, it.fix.at.x, it.fix.at.y, it.fix.at.z, it.fix.get("seat", ""), "", 0, false])
	return d


static func run(b: Node, fails: Array) -> void:
	var a := ["aperture", 0, 0, 0]
	var p1 := ["prism", 0, 0, 1]
	var p2 := ["prism", 0, 0, 2]
	var e1 := ["emitter", -1, 0, 2]
	var e2 := ["emitter", 1, 0, 2]
	for t in [["a whole array", [a, p1, p2, e1, e2], []],
			["no muzzle", [p1, p2, e1], ["array_no_muzzle"]],
			["no source", [a, p1], ["array_no_source"]],
			["a piece apart", [a, p1, e1, p2, ["emitter", 4, 0, 5]], ["array_idle", "array_loose"]],
			["one prism too many", [a, p1, p2, e1], ["array_idle"]],
			["two arrays", [a, ["emitter", 0, 0, 1], ["aperture", 5, 0, 0], ["emitter", 5, 0, 1]], ["array_two"]],
			["an array at the cockpit", [["aperture", 0, 0, 3], ["emitter", 1, 0, 5], ["emitter", 1, 0, 4], ["emitter", 1, 0, 3]], ["blast_beside"]],
			["a charge at the cockpit", [["charge", 1, 0, 6]], ["blast_beside"]],
			["a charge far off", [["charge", 0, 0, 2]], []],
			["a spike in front", [["ram", 0, 0, 1], ["hull", 0, 0, 2]], []],
			["a spike behind", [["ram", 1, 0, 3], ["hull", 0, 0, 2]], ["ram_behind"]]]:
		var got := kinds(_with(t[1]))
		got.sort()
		if got != t[2]:
			fails.append("%s: marks %s, wanted %s" % [t[0], got, t[2]])
	if not kinds(DesignLib.get_design("Prism")).is_empty():
		fails.append("our own Prism has array marks: %s" % [kinds(DesignLib.get_design("Prism"))])
	for t in [["array_no_muzzle", [p1, p2, e1, e2]], ["array_no_source", [a, p1]]]:
		if not kinds(_fixed(_with(t[1]), t[0])).is_empty():
			fails.append("Fix of %s leaves %s" % [t[0], kinds(_fixed(_with(t[1]), t[0]))])
	# The card says what the click then does.
	var keep: bool = b.mirror
	b.mirror = false
	b._load("Prism")
	var q := Vector3i.ZERO
	for c in b.cells:
		if b.cells[c][0] == "prism":
			q = c   # the last one: only its emitters touch it
	b.cells.erase(q)
	b._rebuild_owner()
	var l: Array = b.array_view._list()
	var was := BeamArray.read(l)
	b._set_tool("prism")
	var say: Array = b.array_view.change("prism", [[q, ""]])
	if was.arrays[0].e == 0 and (say.size() != 2 or say[0][0] != "Beam array: 100 damage/s" or say[1][0] != "Overheats after 10 s"):
		fails.append("the prism that joins the array says %s" % [say])
	# The ready-made array: five parts at their price, no fault, on a new ship.
	b._new()
	b._set_tool("aperture")
	if b.array_view.kit:
		fails.append("a plain muzzle in the hand is the ready-made array")
	b._set_tool(ArrayView.KIT)
	var had: int = b.cells.values().filter(func(e): return e[0] in BeamArray.PIECES).size()
	var at = null
	for x in [3, 2]:   # one cell off the cockpit, out of its own blast
		for z in range(-3, 3):
			if at == null and b.array_view.kit_why(Vector3i(x, 0, z)) == "" and b.array_view.kit_touches(Vector3i(x, 0, z)):
				at = Vector3i(x, 0, z)
	if at == null:
		fails.append("the ready-made array fits nowhere on a new ship")
	else:
		b._place(at)
		b._redoor()
		var put: Array = b.cells.values().filter(func(e): return e[0] in BeamArray.PIECES)
		if put.size() - had != 5:
			fails.append("the ready-made array put down %d parts" % (put.size() - had))
		var issues: Array = DesignLib.check(b._design()).issues
		if issues.any(func(it): return it.sev == DesignLib.STOP) or not kinds(b._design()).is_empty():
			fails.append("the ready-made array on a new ship: %s" % [issues.map(func(it): return it.tag)])
		var l2: Array = b.array_view._list()
		b._set_tool("prism")
		var more: Array = b.array_view.change("prism", [[at + Vector3i(0, 0, 3), ""]])
		if more.size() != 1 or not str(more[0][0]).contains("adds nothing"):
			fails.append("a third prism on two emitters says %s" % [more])
		var em: Array = b.array_view.change("emitter", [[at + Vector3i(0, 0, 3), ""]])
		if em.size() != 2 or em[0][0] != "100 → 150 damage/s" or em[1][0] != "Overheats after 10 → 7 s":
			fails.append("a third emitter says %s (%d pieces)" % [em, l2.size()])
	b.mirror = keep
	b._set_tool("laser")
	b._new()
