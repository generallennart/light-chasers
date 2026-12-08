class_name Hazards
## Jobs under fire, FTL style: fires, hull breaches and oxygen.
##
## Heavy hits can start a FIRE in the room they land in. Fire slowly wrecks
## the parts in that room, burns crew standing in it and spreads to
## neighbouring rooms. Hits on bare hull can tear a BREACH, which vents the
## ship's OXYGEN; with too little air everybody inside chokes. Crew fix all of
## it by holding R in the room: fire first, then the breach, then repairs.
##
## State lives on the ship (host-simulated, synced to clients):
##   fires:    {Vector3i tile: strength 0..1}
##   breaches: {Vector3i tile: patch progress 0..1 (1 = sealed)}
##   air:      {Vector3i tile: oxygen 0..100} (per room, flows through open doors)
##   oxygen:   0..100 (ship average, for HUDs)

const Interior := preload("res://scripts/interior/interior.gd")

const FIRE_CHANCE := {"cannon": 0.35, "rocket": 0.45, "laser": 0.08, "halberd": 0.25}
const BREACH_CHANCE := {"cannon": 0.2, "rocket": 0.35, "laser": 0.0}
const FIRE_DAMAGE := 3.0           # module HP per second per burning room
const FIRE_CREW_DAMAGE := 8.0      # crew HP per second standing in fire
const FIRE_SPREAD_TIME := 8.0      # seconds between spread attempts
const FIRE_SPREAD_CHANCE := 0.4
const EXTINGUISH_TIME := 2.5       # seconds of R to put a full fire out
const PATCH_TIME := 4.0            # seconds of R to seal a breach
const O2_BREACH_DRAIN := 18.0     # percent per second in the breached room
const O2_FIRE_USE := 3.0           # fire burns the room's air
const O2_FLOW := 1.2               # how fast air evens out through open doorways
const O2_REFILL := 1.5             # percent per second with power, no breach
const O2_DANGER := 20.0
const SUFFOCATE_DAMAGE := 6.4      # crew HP per second below the danger line


## A weapon hit module i: maybe start a fire or tear a breach in its room.
static func on_hit(s: Node, module: int, weapon: String, cell := Vector3i(1 << 20, 0, 0)) -> void:
	var c: Vector3i = cell if s.cell_owner.get(cell, -1) == module else s.cells[module]
	var t: Vector3i = c
	if not Interior.walkable(s, t):
		t = Interior.nearest_walkable(s, t)
	var is_hull: bool = s.types[module] in Interior.STRUCTURE
	if not is_hull and randf() < FIRE_CHANCE.get(weapon, 0.0):
		_set_fire(s, t, 1.0)
	if is_hull and randf() < BREACH_CHANCE.get(weapon, 0.0) and not s.breaches.has(t):
		var b: Dictionary = s.breaches.duplicate()
		b[t] = 0.0
		s.breaches = b


static func _set_fire(s: Node, t: Vector3i, v: float) -> void:
	var f: Dictionary = s.fires.duplicate()
	if v <= 0.0:
		f.erase(t)
	else:
		f[t] = v
	s.fires = f


## Host, every physics tick.
static func step(s: Node, delta: float, arena: Node) -> void:
	if not s.alive:
		return
	# Fire burns what is in the room and creeps into neighbouring rooms.
	if not s.fires.is_empty():
		var layout: Dictionary = Interior.tiles(s)
		for t in s.fires.keys():
			for i in layout.get(t, []):
				if s.hp[i] > 0.0:
					s.damage_module(i, FIRE_DAMAGE * delta, 0.0, arena)
		s.fire_clock += delta
		if s.fire_clock >= FIRE_SPREAD_TIME:
			s.fire_clock = 0.0
			for t in s.fires.keys():
				if randf() < FIRE_SPREAD_CHANCE:
					var n: Vector3i = t + (Interior.FLAT + Interior.UPDOWN).pick_random()
					# Closed doors hold fire back (FTL).
					if Interior.walkable(s, n) and not s.fires.has(n) and not Interior.door_blocks(s, t, n):
						_set_fire(s, n, 0.6)
		# Fire eats the room's air and dies without it.
		var f: Dictionary = s.fires
		for t in f.keys():
			if s.air.get(t, 100.0) < 8.0:
				_set_fire(s, t, 0.0)
	_step_air(s, delta)


## Oxygen per room: life support (needs the reactor) refills every room,
## breaches vent theirs, and air flows between rooms through open doorways.
static func _step_air(s: Node, delta: float) -> void:
	var powered: bool = s.has_power()
	# Calm ship (power on, no fires or breaches, air full): nothing to do.
	# Saves a lot on big ships and bases.
	if powered and s.fires.is_empty() and s.breaches.is_empty() and s.oxygen >= 99.99:
		return
	var air: Dictionary = s.air.duplicate()
	var layout: Dictionary = Interior.tiles(s)
	for t in layout:
		if not Interior.walkable(s, t):
			continue
		var v: float = air.get(t, 100.0)
		if powered:
			v += O2_REFILL * delta
		if s.breaches.has(t) and s.breaches[t] < 1.0:
			v -= O2_BREACH_DRAIN * delta
		if s.fires.has(t):
			v -= O2_FIRE_USE * delta
		air[t] = clampf(v, 0.0, 100.0)
	for t in layout:
		if not Interior.walkable(s, t):
			continue
		for d in [Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 1, 0)]:
			var n: Vector3i = t + d
			if air.has(n) and not Interior.door_blocks(s, t, n):
				var flow: float = (air[t] - air[n]) * clampf(O2_FLOW * delta, 0.0, 0.5)
				air[t] -= flow
				air[n] += flow
	s.air = air
	var total := 0.0
	for t in air:
		total += air[t]
	s.oxygen = total / maxf(1.0, air.size())


## Crew working in a room (host). Returns true if the R press went to a
## hazard (so it should not also repair this tick).
static func work(s: Node, local: Vector3, delta: float) -> bool:
	var t := Interior.tile_of(local)
	var near := [t]
	for d in Interior.FLAT:
		var c := Interior.tile_center(t + d)
		if Vector2(c.x - local.x, c.z - local.z).length() <= Interior.REACH:
			near.append(t + d)
	for n in near:
		if s.fires.has(n):
			_set_fire(s, n, s.fires[n] - delta / EXTINGUISH_TIME)
			return true
	for n in near:
		if s.breaches.has(n) and s.breaches[n] < 1.0:
			var b: Dictionary = s.breaches.duplicate()
			b[n] = b[n] + delta / PATCH_TIME
			if b[n] >= 1.0:
				b.erase(n)
			s.breaches = b
			return true
	return false


## What R would do here, for the HUD ("" if no hazard in reach).
static func work_label(s: Node, local: Vector3) -> String:
	var t := Interior.tile_of(local)
	for d in [Vector3i.ZERO] + Interior.FLAT:
		var c := Interior.tile_center(t + d)
		if d != Vector3i.ZERO and Vector2(c.x - local.x, c.z - local.z).length() > Interior.REACH:
			continue
		if s.fires.has(t + d):
			return "Hold R: PUT OUT THE FIRE (%d%%)" % roundi(s.fires[t + d] * 100)
	for d in [Vector3i.ZERO] + Interior.FLAT:
		var c := Interior.tile_center(t + d)
		if d != Vector3i.ZERO and Vector2(c.x - local.x, c.z - local.z).length() > Interior.REACH:
			continue
		if s.breaches.has(t + d):
			return "Hold R: SEAL THE HULL BREACH (%d%%)" % roundi(s.breaches[t + d] * 100)
	return ""


## Damage per second to a crew member standing at local on ship s.
static func crew_damage(s: Node, local: Vector3) -> float:
	var dmg := 0.0
	var t := Interior.tile_of(local)
	if s.fires.has(t):
		dmg += FIRE_CREW_DAMAGE
	if s.air.get(t, 100.0) < O2_DANGER:
		dmg += SUFFOCATE_DAMAGE
	return dmg


## Ships with no human aboard have a weak drone crew that slowly fights
## fires and seals breaches (players do it much faster).
static func bot_crew(s: Node, delta: float) -> void:
	if not s.fires.is_empty() and randf() < delta * 2.0:
		var t: Vector3i = s.fires.keys().pick_random()
		_set_fire(s, t, s.fires[t] - 0.5 * delta / EXTINGUISH_TIME * 3.0)
	if not s.breaches.is_empty() and randf() < delta * 2.0:
		var b: Dictionary = s.breaches.duplicate()
		var t: Vector3i = b.keys().pick_random()
		b[t] += 0.5 * delta / PATCH_TIME * 3.0
		if b[t] >= 1.0:
			b.erase(t)
		s.breaches = b
