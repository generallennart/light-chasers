class_name ShipPack
extends RefCounted
## Far enemies that stand on one spot of the screen share one bracket and one
## plate, "4 SHIPS · nearest 664 m" (specs/after-fight.md): their names lay
## round the gun sight, none beside its ship (film, 24 Dec). SplitView asks
## once a frame and draws.

const FAR := 400.0      # nearer ships always have their own name
const LEAST := 3        # two names find a place each
const JOIN := 0.4       # seconds of touching before two ships are one spot
const PART := 0.5       # seconds apart before they are two again
const TOUCH := 3.0      # px between two brackets that count as touching

var packs: Array = []   # [{ids: nearest first, rect, metres, firing}], this frame
var _pairs := {}        # "a:b" -> [touching since, last touched, joined]
var _firing := {}       # ship id -> game time it last fired at you


## `marks` = ship id -> its bracket, for the ships that may stand in a pack,
## `metres` = ship id -> distance, `teams` = ship id -> team (only one side's ships
## make a pack), `shooters` = who fires at you now.
func find(marks: Dictionary, metres: Dictionary, teams: Dictionary, shooters: Dictionary, now: float) -> void:
	packs.clear()
	var ids: Array = marks.keys().filter(func(i: int) -> bool: return metres[i] > FAR)
	ids.sort_custom(func(a: int, b: int) -> bool: return metres[a] < metres[b])
	for i: int in shooters:
		_firing[i] = now
	var spot := {}   # ship id -> the first ship of its spot
	for i: int in ids:
		spot[i] = i
	var pairs := {}
	for x in ids.size():
		for y in x:
			var a: int = ids[y]
			var b: int = ids[x]
			if teams[a] != teams[b]:
				continue
			var key := "%d:%d" % [mini(a, b), maxi(a, b)]
			var t: Array = _pairs.get(key, [now, -INF, false])
			if (marks[a] as Rect2).grow(TOUCH).intersects(marks[b]):
				if now - t[1] > PART:
					t = [now, now, false]
				t[1] = now
				t[2] = t[2] or now - t[0] >= JOIN
			elif now - t[1] > PART:
				continue
			pairs[key] = t
			if t[2]:
				var from: int = spot[b]
				var to: int = spot[a]
				for i: int in ids:
					if spot[i] == from:
						spot[i] = to
	_pairs = pairs
	for first: int in ids:
		var of: Array = ids.filter(func(i: int) -> bool: return spot[i] == first)
		if of.size() < LEAST:
			continue
		of.sort_custom(func(a: int, b: int) -> bool: return metres[a] < metres[b])
		var box: Rect2 = marks[of[0]]
		for i: int in of:
			box = box.merge(marks[i])
		# Counted over a second: shots come in bursts, the number must not flicker.
		var fire: int = of.filter(func(i: int) -> bool: return now - _firing.get(i, -INF) < 1.0).size()
		packs.append({"ids": of, "rect": box, "metres": metres[of[0]], "firing": fire})


## The same for ships off the screen (specs/late-fight.md): `dirs` = ship id ->
## which way it lies on the screen. Three or more within about 20 degrees share
## one arrow. Whoever shot at you in the last 2 s keeps an arrow of its own.
func find_edge(dirs: Dictionary, metres: Dictionary, teams: Dictionary, shooters: Dictionary, now: float) -> void:
	for i: int in shooters:
		_firing[i] = now
	var marks := {}
	for i: int in dirs:
		if now - _firing.get(i, -INF) >= 2.0:
			var at: Vector2 = (dirs[i] as Vector2).normalized() * 100.0
			marks[i] = Rect2(at - Vector2(13, 13), Vector2(26, 26))
	find(marks, metres, teams, {}, now)
	for p: Dictionary in packs:   # a chain of ships may not reach round the screen
		p.ids = p.ids.filter(func(i: int) -> bool: return absf((dirs[i] as Vector2).angle_to(dirs[p.ids[0]])) < deg_to_rad(35.0))
	packs = packs.filter(func(p: Dictionary) -> bool: return p.ids.size() >= LEAST)


func of(id: int) -> Dictionary:
	for p: Dictionary in packs:
		if id in p.ids:
			return p
	return {}


## The plate of a pack, with the ships looked up.
static func plate(p: Dictionary, ships: Dictionary) -> String:
	var names: Array = p.ids.map(func(i: int) -> String: return str(ships[i].design.name)) if ships[p.ids[0]].team >= 4 else []
	return words(p, p.ids.map(func(i: int) -> String: return str(ships[i].design.get("class", ""))), names)


## `classes` = the class of each ship in it. Not all of one: the largest is
## named, it changes the fight (vision, 24 Dec). `names` = the name of each, for
## pirates: a lone largest one leads them and is called by its name ("1 Mallet").
static func words(p: Dictionary, classes: Array, names: Array = []) -> String:
	var big := ""
	for c: Array in DesignLib.CLASSES:
		var n := classes.count(c[0])
		if n == classes.size():
			break
		if n > 0:
			big = ", %d %s%s" % [n, str(c[0]).to_lower(), "" if n == 1 else "s"]
			if n == 1 and not names.is_empty():
				big = ", 1 " + str(names[classes.find(c[0])])
			break
	return "%d SHIPS%s · nearest %s" % [p.ids.size(), big, Clarity.metres(p.metres)]


static func head(p: Dictionary) -> String:
	return "%d FIRING AT YOU:  " % p.firing if p.firing > 0 else ""


## May this ship stand in a pack? Your target, a ship nearly lost, a cloak, a
## base and a post keep their own words; with Tab everybody has a name.
static func may(s: Node, mine: Node, locked: Node) -> bool:
	return s.alive and s.team != mine.team and not Sides.is_trader(s) and s != locked and not Clarity.informed and not NearEnd.weak(s) \
		and CloakWords.plate(s) == "" and not FieldPost.is_post(s) and not MatchRules.is_base(s)
