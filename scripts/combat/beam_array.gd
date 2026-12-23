class_name BeamArray
extends RefCounted
## The beam array as ONE thing: which pieces belong together, what it does and
## how fast it gets hot. The match, the HUD and the builder all read it here,
## so what the builder promises is what the gun then does.
##
## Emitters are the source, prisms add half the beam each (never more prisms
## than emitters), the muzzle ("aperture" in the code) is where it leaves. The
## pieces must touch face to face.

const PIECES := ["emitter", "prism", "aperture"]
const SIX: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]


## Damage per second of e emitters and p prisms.
static func dps(e: int, p: int) -> float:
	return Defs.WEAPONS.array.damage * e * (1.0 + 0.5 * mini(p, e))


## Heat per second (100 = shut down). It counts at least one prism: without
## that, emitters alone hardly got hot and prisms never paid (vision 23 Dec).
static func heat(e: int, p: int) -> float:
	return Defs.ARRAY_HEAT_PER_EP * maxi(1, e) * maxi(1, mini(p, e))


## Seconds of burning until it shuts down, from the heat it has now.
static func secs(e: int, p: int, from := 0.0) -> float:
	return (100.0 - from) / heat(e, p)


## The arrays of a design. list = entries [type, x, y, z, ...], no ghosts.
## {arrays: [{muzzle, chain, back, e, p, idle}], loose: [...]}, all by index:
## chain = its pieces, muzzle first, nearest first; back = piece -> the next
## one toward the muzzle (the way the light runs); idle = prisms beyond the
## number of emitters; loose = pieces that reach no muzzle.
static func read(list: Array) -> Dictionary:
	var at := {}
	for i in list.size():
		if list[i][0] in PIECES:
			at[Vector3i(list[i][1], list[i][2], list[i][3])] = i
	var arrays := []
	var used := {}
	for i: int in at.values():
		if list[i][0] != "aperture":
			continue
		var chain := [i]
		var back := {i: -1}
		var k := 0
		while k < chain.size():
			var c: Array = list[chain[k]]
			for d in SIX:
				var j: int = at.get(Vector3i(c[1], c[2], c[3]) + d, -1)
				if j >= 0 and not back.has(j) and list[j][0] != "aperture":
					back[j] = chain[k]
					chain.append(j)
			k += 1
		var e := 0
		var prisms := []
		for j in chain:
			used[j] = true
			if list[j][0] == "emitter":
				e += 1
			elif list[j][0] == "prism":
				prisms.append(j)
		prisms.sort()   # the last one put down is the one that adds nothing
		arrays.append({"muzzle": i, "chain": chain, "back": back, "e": e, "p": mini(prisms.size(), e), "idle": prisms.slice(e) if e > 0 else []})
	return {"arrays": arrays, "loose": at.values().filter(func(j): return not used.has(j))}
