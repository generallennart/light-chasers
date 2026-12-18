extends "res://scripts/tutorial/lesson.gd"
## Act 1, DAMAGE CONTROL. Pirates hit your small miner at the Outpost. You
## stand inside it: walk, fix the broken thruster (hold FIX), take the
## extinguisher and put out the fire in the cargo room, carry a battery from
## the core to the empty cockpit, then man the cockpit.

## Your ship: the starter miner (Gleaner) plus a wall cabinet with a fire
## extinguisher (at the back) and a PLANNED laser (ghost, sealed floor) that
## act 4 builds. Both go on free cells next to the hull, found from the
## preset, so redrawn presets (grid rescale) keep working.
var _walked := 0.0
var _last_local: Variant = null


static func ship_design(pick := 0) -> Dictionary:
	var d: Dictionary = DesignLib.get_design("Gleaner").duplicate(true)
	d.name = "Gleaner"
	var at := DesignLib.owners(d.cells)
	var free := []
	for p in at:
		var c: Vector3i = p
		if c.y != 0:
			continue
		for n in FLAT4:
			if not at.has(c + n) and not free.has(c + n):
				free.append(c + n)
	if free.is_empty():
		return DesignLib.normalize(d)
	# The extinguisher cabinet: the free notch the hull wraps most (crew can
	# reach it), back-most first.
	var hugs := func(c: Vector3i) -> int:
		var n := 0
		for o in FLAT4:
			if at.has(c + o):
				n += 1
		return n
	var cands := gun_spots(d, at, free)
	var gun: Dictionary = cands[pick % cands.size()] if not cands.is_empty() else {"replace": -1, "cell": free[0]}
	free.erase(gun.cell)
	free = free.filter(func(c): return not (c.x == gun.cell.x and c.z < gun.cell.z))   # not in its line of fire
	free.sort_custom(func(a, b): return int(hugs.call(a)) > int(hugs.call(b)) or (int(hugs.call(a)) == int(hugs.call(b)) and a.z > b.z))
	var cab: Vector3i = free[0]
	var g: Vector3i = gun.cell
	var entry := ["laser_lite", g.x, g.y, g.z, "helm", "", 0, true]
	if int(gun.replace) >= 0:
		d.cells[int(gun.replace)] = entry
	else:
		d.cells.append(entry)
	d.cells.append(["extinguisher", cab.x, cab.y, cab.z, "", "", 0, false])
	return DesignLib.normalize(d)


const FLAT4 := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]


## Where the planned gun may go: an armour block (wedge, nose, armour) or a
## free cell next to the hull, with nothing of the ship in front of its muzzle
## (pilot guns fire forward) and no thruster blowing into it. Front-most first.
## setup_host tries them in order until the crew can walk up to one.
static func gun_spots(d: Dictionary, at: Dictionary, free: Array) -> Array:
	var clear := func(c: Vector3i) -> bool:
		for p in at:
			if p.y == c.y and p.x == c.x and p.z < c.z:
				return false
		return true
	var out := []
	for k in d.cells.size():
		var e: Array = d.cells[k]
		if str(e[0]) in ["wedge", "nose", "armor"] and int(e[2]) == 0 and bool(clear.call(Vector3i(e[1], e[2], e[3]))):
			out.append({"replace": k, "cell": Vector3i(e[1], e[2], e[3])})
	for c in free:
		if bool(clear.call(c)):
			out.append({"replace": -1, "cell": c})
	# No thruster may blow into it.
	out = out.filter(func(g):
		var at2: Dictionary = at.duplicate()
		at2[g.cell] = -2
		for k in d.cells.size():
			if Defs.family(d.cells[k][0]) == "thruster" and DesignLib.exhaust_blocked(d.cells[k], at2, k):
				return false
		return true)
	out.sort_custom(func(a, b): return a.cell.z < b.cell.z or (a.cell.z == b.cell.z and a.cell.x > b.cell.x))
	return out


func setup_host() -> void:
	# Your team's starters make way for your own ship (spares stay at the base).
	var rules = arena.match_rules
	for id in arena.ships.keys():
		var s = arena.ships[id]
		if s.team == 0 and not s.design.get("base", false) and not rules.spares.has(id):
			arena.ships.erase(id)
			s.queue_free()
	# 1.3 km out from the Outpost (beyond its repair range): the raid caught
	# you on the way home. Nose toward the Ferrite field.
	var pos: Vector3 = tut.world(tut.ship_local)
	var to: Vector3 = tut.world(tut.field_local) - pos
	# Try gun spots until the crew can walk from the cockpit to the planned gun.
	var me: Node = null
	for pick in 12:
		me = spawn("me", 0, ship_design(pick), pos, atan2(-to.x, -to.z))
		if me == null:
			return
		if _gun_reachable(me) or pick == 11:
			if pick > 0:
				print("[tutorial] planned gun: spot %d is the first the crew can reach" % pick)
			break
		arena.ships.erase(me.ship_id)
		me.queue_free()
	# The raid: a broken thruster, a fire in the cargo room, a flat cockpit battery.
	var thr := _thruster()
	if thr >= 0:
		me.hp[thr] = 0.0
	# The laser is only PLANNED (a ghost part: sealed, walkable floor since
	# crew2 2cd7d5c). Act 4 builds it from the hold, so no "broken" nag before.
	me.fires = {_cargo_tile(): 1.0}
	var cp := first_part(me, "helm")
	me.store[cp] = 0.0
	Supply.pack(me)
	# Spare Ferrite in the hold pays for rebuilding what the raid destroyed;
	# the miners stay off until the job (act 2).
	if arena.economy:
		arena.economy.set_materials(me, {"ferrite": 40.0})
		arena.economy.mining_off[me.ship_id] = true


## Test runs that start later: the ship as act 1 leaves it, you in the seat.
func skip_to_here() -> void:
	var me := my_ship()
	if me == null:
		return
	var thr := _thruster()
	if thr >= 0:
		me.hp[thr] = me.max_hp[thr]
		if arena.economy:
			arena.economy.ship_pay(me.ship_id, EconDefs.part_cost(me.types[thr]))
	_out_once = true
	me.fires = {}
	var cp := first_part(me, "helm")
	me.store[cp] = me.store_max[cp]
	Supply.pack(me)
	arena._put_in_seat(1, me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)


func _gun_reachable(me: Node) -> bool:
	var g := -1
	for i in me.types.size():
		if me.types[i] == "laser_lite":
			g = i
	var h := first_part(me, "helm")
	if g < 0 or h < 0:
		return false
	var from: Vector3i = Interior.nearest_walkable(me, Vector3i(me.cells[h]))
	for o in FLAT4:
		var t: Vector3i = Vector3i(me.cells[g]) + o
		if Interior.walkable(me, t) and not Interior.severed(me, t) and not tile_path(me, from, t).is_empty():
			return true
	return false


func _thruster() -> int:
	# The left-most thruster (the one the raid broke).
	var me := my_ship()
	var best := -1
	for i in parts(me, "thruster"):
		if best < 0 or me.cells[i].x < me.cells[best].x:
			best = i
	return best


## The cargo room that burns: the left-most cargo part.
func _cargo_part() -> int:
	var me := my_ship()
	var best := -1
	for i in me.types.size():
		if Defs.family(me.types[i]) == "cargo" and (best < 0 or me.cells[i].x < me.cells[best].x):
			best = i
	return best


func _cargo_tile() -> Vector3i:
	var i := _cargo_part()
	return Interior.nearest_walkable(my_ship(), Vector3i(my_ship().cells[i])) if i >= 0 else Vector3i.ZERO


func _cabinet() -> int:
	return first_part(my_ship(), "extinguisher")


func tick(_delta: float) -> void:
	# The fire waits for you: it neither starves (its room keeps some air)
	# nor spreads to rooms or decks you can't see. Once it is out, by any
	# means and at any step, it stays out (G v0.15: putting it out first
	# thing used to re-light it until the card reached the fire step).
	var me := my_ship()
	if me and tut.act == 0 and not tut.free_play:
		if me.fires.is_empty():
			_out_once = true
			_stow_ext()
			_heal_fire_damage()
		elif not _out_once:
			me.fire_clock = 0.0
			for t in me.fires.keys():
				if float(me.air.get(t, 100.0)) < 25.0:
					var a: Dictionary = me.air.duplicate()
					a[t] = 25.0
					me.air = a
	var l = my_local()
	if l != null and _last_local != null:
		_walked += (l as Vector3).distance_to(_last_local)
	_last_local = l


func _solve_walk() -> void:
	await hold(KEY_A, 1.2); await hold(KEY_D, 1.2); await hold(KEY_S, 1.2)
	if not tut.clumsy:
		return
	# A first-timer goes for the flames before the card asks, bare-handed.
	print("[tutorial] clumsy: fighting the fire bare-handed at the start")
	await walk_to(my_ship(), _cargo_part())
	key(Keybinds.key("fix"), true)
	await until(_fire_out, 25.0)
	key(Keybinds.key("fix"), false)
	await wait(4.0)
	print("[tutorial] clumsy: fire %s after 4 s" % ("STILL OUT" if my_ship().fires.is_empty() else "BURNING AGAIN"))


func _put_aboard() -> void:
	var me := my_ship()
	if me == null:
		return
	# Wake up beside the extinguisher cabinet: the fire is the first job, so
	# the first prompt you see is the one the card asks for next.
	var start: Vector3i = Interior.nearest_walkable(me, Vector3i(me.cells[_cabinet() if _cabinet() >= 0 else _thruster()]))
	arena._put_on_foot(1, me.ship_id, Interior.tile_center(start))
	ctl().teleport(Interior.tile_center(start))
	arena._sync_crew.rpc(arena.crew)


var _out_once := false


func _fire_out() -> bool:
	var me := my_ship()
	var out: bool = me != null and me.fires.is_empty()
	if out:
		_out_once = true
	return out


## Fire's out: the extinguisher goes back in its cabinet by itself, so its
## "spray / put it back" line doesn't trail you through the next steps.
func _stow_ext() -> void:
	var c: Dictionary = arena.crew.get(1, {})
	if str(c.get("item", {}).get("kind", "")) == "extinguisher":
		c["item"] = {}
		arena._sync_crew.rpc(arena.crew)


## The flames scorched the cargo room's parts. That is not a lesson here:
## once the fire is out they are whole again, so the next {FIX} at the
## thruster repairs the thruster and nothing else calls for a repair.
func _heal_fire_damage() -> void:
	var me := my_ship()
	var thr := _thruster()
	for i in me.hp.size():
		if i != thr and me.hp[i] > 0.0 and me.hp[i] < me.max_hp[i]:
			me.set_module_hp.rpc(i, me.max_hp[i])


## Where the fire is now: the burning tile nearest to you (a fire that crept
## next door is still pointed at), else the cargo room.
func _fire_world() -> Variant:
	var me := my_ship()
	if me == null or me.fires.is_empty():
		return null
	var best: Vector3i = _cargo_tile()
	if not me.fires.has(best):
		best = me.fires.keys()[0]
	var l = my_local()
	if l != null:
		var bd := INF
		for t in me.fires.keys():
			var d: float = Interior.tile_center(t).distance_to(l)
			if d < bd:
				bd = d
				best = t
	return me.to_global(Interior.tile_center(best))


## Autoplay (crew's 70c860b): put out every fire, nearest first (one may
## have crept out of the cargo room).
func _solve_fires() -> void:
	for _n in 6:
		var me := my_ship()
		if me == null or me.fires.is_empty():
			return
		var here = my_local()
		var best: Vector3i = me.fires.keys()[0]
		if here != null:
			for t: Vector3i in me.fires:
				if Interior.tile_center(t).distance_to(here) < Interior.tile_center(best).distance_to(here):
					best = t
		var col: Array = Interior.tiles(me).get(best, [])
		if not col.is_empty():
			await walk_to(me, int(col[0]))
		key(Keybinds.key("fix"), true)
		await until(func(): return not my_ship().fires.has(best), 12.0)
		key(Keybinds.key("fix"), false)


## Fire left, 0..1 (all burning tiles), for the step's progress ring.
func _fire_left() -> float:
	var me := my_ship()
	if me == null:
		return 0.0
	var f := 0.0
	for t in me.fires.keys():
		f += float(me.fires[t])
	return clampf(f, 0.0, 1.0)


func _carry() -> bool:
	return int(me().get("carry", 0)) == 1


func _holding_ext() -> bool:
	return str(me().get("item", {}).get("kind", "")) == "extinguisher"


func _cockpit_fed() -> bool:
	var s := my_ship()
	var cp := first_part(s, "helm")
	return s != null and cp >= 0 and s.store[cp] > 0.0


## One instruction at a time (vision, 2026-12-16): until the card gets to
## them, the HUD's own calls for the battery, the broken part and the seat
## stay quiet (player_controller use prompts, clarity supply alert, crew
## next-job arrow read tut.step().quiet).
const EARLY_QUIET := ["take_cell", "econ_take", "econ_put", "supply_alert", "job_battery", "job_broken", "job_seat"]


func steps() -> Array:
	var s := my_ship()
	return [
		{"id": "intro", "card": true, "title": "DAMAGE CONTROL",
			"enter": _put_aboard, "quiet": EARLY_QUIET,
			"text": "Pirates jumped your little mining ship on its way home to the Outpost. It's on fire and a thruster is broken. You're standing inside it. Get it flying again."},
		{"id": "walk", "text": "Walk with {W} {A} {S} {D}, look around with the {MOUSE}.",
			"quiet": EARLY_QUIET,
			"check": func(): return _walked > 3.0, "progress": func(): return _walked / 3.0,
			"solve": _solve_walk},
		{"id": "ext", "text": "Fire in the cargo room! Grab the **extinguisher** from the red cabinet: {USE}.",
			"quiet": EARLY_QUIET + ["put_ext"],
			"check": func(): return _holding_ext() or _out_once,
			"marker": func(): return part_world(my_ship(), _cabinet()), "label": "EXTINGUISHER",
			"hint": "The red cabinet is on the wall. Bare hands work too ({FIX} at the flames), only three times slower.",
			"solve": func(): await walk_to(my_ship(), _cabinet()); await tap(Keybinds.key("use"))},
		{"id": "fire", "text": "Stand next to the flames and hold {FIX} until the fire is out.",
			"quiet": EARLY_QUIET + ["put_ext"],
			"check": _fire_out, "progress": func(): return 1.0 - _fire_left(),
			"marker": _fire_world, "label": "FIRE",
			"hint": "Walk right up to the flames and keep {FIX} held: the ring shows the fire shrinking. Fire damages the parts in its room, eats the air and burns whoever stands in it.",
			"solve": _solve_fires,
			"limit": 30.0},
		{"id": "fix", "text": "Now the **thruster**: it is broken. Stand at it and hold {FIX}.",
			"check": func(): return my_ship().hp[_thruster()] >= my_ship().max_hp[_thruster()] * 0.99,
			"progress": func(): return my_ship().hp[_thruster()] / my_ship().max_hp[_thruster()],
			"marker": func(): return part_world(my_ship(), _thruster()), "label": "BROKEN THRUSTER",
			"quiet": ["take_ext", "put_ext", "take_cell", "econ_take", "econ_put", "supply_alert", "job_battery", "job_seat"],   # the cabinet is next door: its prompt would contradict the card
			"hint": "Walk into the room with the wrench sign and keep {FIX} held. A destroyed part is rebuilt from the Ferrite in your hold.",
			"solve": func(): await walk_to(my_ship(), _thruster()); await hold(Keybinds.key("fix"), 12.0), "limit": 30.0},
		{"id": "battery", "text": "The cockpit's battery is flat. Hold {USE} at the **power core** to take a fresh one.",
			"quiet": ["econ_take", "econ_put", "job_seat", "job_broken"],
			"check": _carry,
			"marker": func(): return part_world(my_ship(), first_part(my_ship(), "reactor")), "label": "POWER CORE: BATTERIES",
			"hint": "The power core makes a new battery every few seconds. The bar on your screen shows the pick-up.",
			"solve": func(): await walk_to(my_ship(), first_part(my_ship(), "reactor")); await hold(Keybinds.key("use"), 2.5)},
		{"id": "plug", "text": "Carry it to the **cockpit** and hold {USE} to plug it in.",
			"quiet": ["econ_take", "econ_put", "job_seat", "job_broken"],
			"check": _cockpit_fed,
			"marker": func(): return part_world(my_ship(), first_part(my_ship(), "helm")), "label": "COCKPIT",
			"hint": "Everything that uses power has its own battery bar (bottom right). Nothing refills by itself.",
			"solve": func(): await walk_to(my_ship(), first_part(my_ship(), "helm")); await hold(Keybinds.key("use"), 2.5)},
		{"id": "sit", "text": "Take the pilot's seat: {MAN}.",
			"check": func(): return seated("helm"),
			"marker": func(): return part_world(my_ship(), first_part(my_ship(), "helm")), "label": "COCKPIT",
			"solve": func(): await tap(Keybinds.key("man"))},
	] if s else []
