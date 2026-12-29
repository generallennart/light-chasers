class_name IdleGun
extends RefCounted
## A gunner whose guns cannot reach the enemy (vision, 28 Dec,
## specs/idle-gunner-plan.md): after 4 s one line over the weapon bar names the
## one job aboard that nobody is led to. Once they are up, the bar's owner is
## told when the gun bears again, and the arrow leads back to it after the job
## in hand. Nobody is moved and nothing works by itself.

const AFTER := 4.0       # s without a shot before the line comes
const AGAIN := 1.0       # s the gun must bear before you are told
const LOST := 3.0        # s it must pass the enemy by before the arrow gives up on it

var line := ""           # what stands over the weapon bar now
var back := ""           # my old station whose gun bears again, on foot ("" = none)
var _share := JobShare.new()
var _seat := []          # [ship id, seat] I sat at last
var _dull := 0.0
var _good := 0.0
var _passed := false     # it did not bear since I sat there last
var _told := false


## Can a loaded, working gun of that seat hit an enemy from here, your target or
## another? 1 = yes, 0 = enemies are in reach and no gun bears on any (NO ARC,
## BLOCKED), -1 = nobody in reach, or no gun that could fire.
static func bears(arena: Node, s: Node, seat: String) -> int:
	if not ShipSystems.in_fight(s, arena):
		return -1
	var foes: Array = arena.ships.values().filter(func(o): return o.alive and ShipSystems.fight_foe(s, o) and arena.same_space(s, o) and not Cloak.hides(o, s.team))
	var any := false
	for i in s.types.size():
		if s.hp[i] <= 0.0 or not Defs.MODULES[s.types[i]].has("weapon") or ControlLinks.gun_seat(s, i, s.get("control_guns") == true) != seat \
				or not s.is_online(i) or not Supply.can_fire(s, i):
			continue
		for t in foes:
			var reach := Gunnery.reach_on(s, i, t)
			if reach > 0.0 and s.global_position.distance_to(t.global_position) > reach:
				continue
			any = true
			if why(s, i, t) == "":
				return 1
	return 0 if any else -1


## What keeps gun i from ship t: "slow" (it cannot follow one so small: the arrow led
## to the Outpost's roof laser, and there it said TOO SLOW), "arc", "blocked", or "".
static func why(s: Node, i: int, t: Node) -> String:
	if Gunnery.too_slow_for(s, i, t):
		return "slow"
	var w := Gunnery.can_bear(s, i, (t.global_position - s.global_transform * s.cell_pos(i)).normalized(), BattleStations.is_roof(s, i))
	return w if w in ["arc", "blocked"] else ""


## What a gunner may be called away for, priced from tile `at` as the arrow on
## foot prices it: fires, holes, and what the fight needs. job -> [cost, kind, deck, tile].
static func jobs(s: Node, at: Vector3i, over: Control) -> Dictionary:
	var out := {}
	var here := ShipInterior.tile_center(at)
	var reach := ShipInterior.reachable(s, at)
	var tiles := ShipInterior.tiles(s)
	var add := func(i: int, t: Vector3i, kind: String, more: float) -> void:
		var d: float = ShipInterior.tile_center(t).distance_to(here) + absf(t.y - at.y) * over.DECK_WAY + over.WORTH[kind] + more
		if reach.has(t) and (not out.has(i) or d < out[i][0]):
			out[i] = [d, kind, t.y, t]
	for t: Vector3i in s.fires:
		if tiles.has(t):
			add.call(tiles[t][0], t, "FIRE", 0.0)
	for t: Vector3i in s.breaches:
		if tiles.has(t) and not out.has(tiles[t][0]) and float(s.breaches[t]) < 1.0:
			add.call(tiles[t][0], t, "HULL BREACH", 0.0)
	for i in s.types.size():
		if s.hp[i] <= 0.0 and not s.ghost[i] and not s.part_gone(i) and not out.has(i) and over._for_the_fight(s, i) and not over._breaking(s, i) \
				and Hazards.good_air(s, s.cells[i]) and ShipInterior.tiles(s).has(s.cells[i]):
			add.call(i, s.cells[i], "BROKEN", over.WORTH_PART.get(Defs.family(s.types[i]), 0.0))
	return out


## Every frame for whoever sits here or walks aboard; dt in seconds.
func step(arena: Node, controller: Node, s: Node, dt: float) -> void:
	line = ""
	var me: int = controller.multiplayer.get_unique_id()
	var c: Dictionary = controller.my()
	var over = controller._crew_overlay
	if s == null or over == null or s.team != c.get("team", -1) or s.design.get("base", false) or arena.get("tutorial") != null and not arena.tutorial.step().is_empty():
		back = ""
		return
	var seat: String = c.get("seat", "")
	if seat != "":
		back = ""
		_told = false
		_good = 0.0
		_passed = false
		if not seat.begins_with("gun"):
			_seat = []
			return
		_seat = [s.ship_id, seat]
		if bears(arena, s, seat) != 0:
			_dull = 0.0
			return
		_passed = true
		_dull += dt
		if _dull < AFTER or arena.person_stun(me) > 0.0:
			return
		var at := ShipInterior.seat_tile(s, seat)
		var found := jobs(s, at, over)
		if found.is_empty():
			return
		var idle := [me]
		for p in arena.crew:
			var o: Dictionary = arena.crew[p]
			if p != me and o.team == s.team and int(o.get("ship", 0)) == s.ship_id and str(o.get("seat", "")).begins_with("gun") \
					and not o.get("away", false) and not o.get("designing", false) and bears(arena, s, o.seat) == 0:
				idle.append(p)
		_share.look(arena, s, me, ShipInterior.tile_center(at), found, Defs.game_time(), over.DECK_WAY, over.STICK, idle)
		var job := _share.job_of(me)
		if not _share.has_job(me) or not found.has(job):
			return
		var room: String = ShipInterior.room_here(s, ShipInterior.tile_center(found[job][3])).to_lower()
		var what: String = "%s BROKEN" % ShipInterior.place_name(s.types[job]).to_upper() if found[job][1] == "BROKEN" else "%s in the %s" % [found[job][1], room]
		line = Keybinds.fmt("NO SHOT · %s · [{man}] stand up and fix" % what)
		return
	_dull = 0.0
	if _seat.is_empty() or _seat[0] != s.ship_id or c.get("dead", 0.0) > 0.0 or int(c.get("walk", 0)) != s.ship_id or arena.seat_taken(s.ship_id, _seat[1]):
		back = ""
		if c.get("dead", 0.0) > 0.0 or int(c.get("walk", 0)) != s.ship_id:
			_seat = []
		return
	var now := bears(arena, s, _seat[1])
	if now == 1:
		_good = maxf(_good, 0.0) + dt
	else:
		_passed = _passed or now == 0
		_good = minf(_good, 0.0) - dt
	if _good >= AGAIN and _passed:
		back = _seat[1]
		if not _told:
			_told = true
			arena._notice("%s BEARS AGAIN" % SeatSwap.place(s, back))
			Sfx.ui("gun_mount", Sfx.level("gun_mount") + 4.0)   # ui() takes 4 off; once, it leads and does not pull (vision)
	elif _good <= -LOST:
		back = ""
