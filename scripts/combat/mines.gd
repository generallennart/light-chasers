class_name Mines
extends RefCounted
## Proximity mines (specs/weapons-wave3-plan.md, passed by vision 24 Dec).
## The pilot of a ship with a mine rack presses C: a mine leaves the stern, brakes
## and stays. It wakes after WAKE seconds and goes off when an enemy hull comes
## within NEAR metres of it. Shot to pieces (HP) it is a dud: no blast.
##   - None can be laid at a gate, a dock or in a belt's opening (NO_LAY).
##   - No map shows it; a pilot who looks sees its lamp from LAMP metres.
##   - One mine never kills a ship that was whole (vision: no shuttle).
##   - A ship in cruise does not set it off: it could never have seen it.
## arena.mines is the same on every machine: {id: {p0, v0, born, sys, team,
## owner}}. The way a mine drifts follows from its age, so nothing is synced but
## its start and its end.

const COOLDOWN := 20.0     # s the rack takes for the next mine
const MAX_OUT := 6         # per ship; the seventh takes the oldest away
const WAKE := 3.0          # s
const LIFE := 300.0        # s
const NEAR := 15.0         # m from the hull
const DAMAGE := 450.0      # on a hull without a shield there: one room, the rest wears down those beside it
const SHIELD_OUT := 25.0   # s the layers it took stay down: longer than from one laid mine to the next
const ROOMS := 1           # it breaks no more (vision 24 Dec: a corvette loses about a room, a shuttle a third of its hull)
const PARTS := 6           # ...and reaches no further
const EDGE := 25.0         # m from the hull: beyond this the blast does nothing
const HP := 320.0          # a volley or the biggest frigate shell alone does not end it (QA round 41: one stray bolt did)
const PD_SECS := 16.0      # s one point defence gun has to shoot at it
const PD_REACH := 60.0     # m from the gun: it wakes late, so flying slowly gets a way shot free, rushing in does not
const BODY := 1.8          # m: a shot this close hits it (at 3 m the shots meant for the layer cleared the field)
const BRAKE := 1.5         # 1/s: it stops after its speed / BRAKE metres
const PUSH := 12.0         # m/s out of the stern
const NO_LAY := 200.0      # m round gates and docks
const LAMP := 400.0        # m its lamp can be seen
const WARN := 120.0        # m the pilot is told of one in the way
const TICK := 40.0         # m its tick can be heard
const SPARED := 0.2        # share of a cockpit or reactor one mine leaves on a whole ship
const DUD := 0
const BLAST := 1
const GONE := 2            # too old, or the oldest of seven


static func at(m: Dictionary, now: float) -> Vector3:
	var t := maxf(now - float(m.born), 0.0)
	return (m.p0 as Vector3) + (m.v0 as Vector3) * (1.0 - exp(-BRAKE * t)) / BRAKE


static func awake(m: Dictionary, now: float) -> bool:
	return now - float(m.born) >= WAKE


static func here(m: Dictionary, s: Node) -> bool:
	return int(m.sys) < 0 or int(s.system) < 0 or int(m.sys) == int(s.system)


## A rack shows on the hull: like the drone bays it needs one side with a clear
## line out to space (vision 24 Dec). Looked up twice a second at most.
static func is_open(s: Node, i: int) -> bool:
	var known: Dictionary = s.get_meta("mine_open", {})
	var now := Defs.game_time()
	if not known.has(i) or absf(now - float(known[i][1])) > 0.5:
		known[i] = [not OutDrones.way_out(s, i).is_empty(), now]
		s.set_meta("mine_open", known)
	return known[i][0]


## The rack that can lay next (a live one, the readiest first), -1 without one.
static func rack(s: Node) -> int:
	var best := -1
	for i in s.types.size():
		if s.types[i] == "mines" and s.hp[i] > 0.0 and is_open(s, i) and (best < 0 or s.cooldown[i] < s.cooldown[best]):
			best = i
	return best


static func out_of(arena: Node, s: Node) -> Array:
	return arena.mines.keys().filter(func(id): return arena.mines[id].owner == s.ship_id)


## Why ship s can lay no mine right here ("" = it can). Every peer can ask.
static func why_not(arena: Node, s: Node) -> String:
	var i := rack(s)
	if i < 0:
		return "MINE RACK WALLED IN" if s.count_alive("mines") > 0 else "MINE RACK BROKEN"
	if not s.is_online(i):
		return "MINE RACK OFF"
	if s.cruise:
		return "NO MINES WHILE CRUISING"
	var place := no_lay(arena, s.global_position, int(s.system))
	if place != "":
		return place
	var left := ready_in(s, i)
	return "" if left <= 0.0 else "NEXT MINE IN %d s" % ceili(left)


## Seconds until rack i has the next one. The host knows, a client reads the
## synced charge.
static func ready_in(s: Node, i: int) -> float:
	if s.is_multiplayer_authority():
		return s.cooldown[i]
	return (1.0 - clampf(s.charges[i], 0.0, 1.0)) * COOLDOWN if i < s.charges.size() else 0.0


## Places everybody has to pass or dock at stay free of mines (vision 24 Dec).
static func no_lay(arena: Node, p: Vector3, sys: int) -> String:
	for id in arena.ships:
		var b = arena.ships[id]
		if b.alive and not b.stowed and (sys < 0 or int(b.system) == sys) and b.count_alive("dock") > 0 \
				and b.global_position.distance_to(p) < b.radius + NO_LAY:
			return "NO MINES AT A DOCK"
	var g = arena.galaxy
	if g == null or sys < 0 or sys >= g.system_count():
		return ""
	var sd: Dictionary = g.system(sys)
	for to in sd.get("links", []):
		if g.jump_point(sys, to).distance_to(p) < NO_LAY:
			return "NO MINES AT A GATE"
	if Economy.current != null and Economy.current.merchants != null:
		for st in Economy.current.merchants.stations:
			if Economy.same_sys(sys, int(st.sys)) and (st.pos as Vector3).distance_to(p) < Merchants.DOCK_RANGE + NO_LAY:
				return "NO MINES AT A DOCK"
	var local: Vector3 = p - g.to_world(sys, Vector3.ZERO)
	for si in LandingSites.all(sd):
		if (si.pos as Vector3).distance_to(local) < NO_LAY:
			return "NO MINES AT A LANDING SITE"
	for f in sd.get("features", []):
		if BeltField.is_wall(f) and in_opening(f, local):
			return "NO MINES IN AN OPENING"
	return ""


## Is this spot of the system in a gap of that belt: where everybody flies through?
static func in_opening(f: Dictionary, local: Vector3) -> bool:
	if f.has("split"):
		return absf(BeltField.split_across(f, local)) < float(f.width) * 0.5 and BeltField.split_past(f, local) < 0.0 and absf(local.y) < BeltField.half_h(f)
	var arcs: Array = f.get("arcs", [])
	if arcs.is_empty():
		return false
	var q: Vector3 = local - (f.get("pos", Vector3.ZERO) as Vector3)
	var r := Vector2(q.x, q.z).length()
	if r < float(f.inner) or r > float(f.radius) or absf(q.y) > float(f.get("half_h", 1000.0)):
		return false
	var a := atan2(q.z, q.x)
	return not arcs.any(func(c): return fposmod(a - float(c[0]), TAU) <= float(c[1]))


# --- Host --------------------------------------------------------------------------

## Once per tick and ship: the pilot's presses. A pilot who has just sat down
## brings the count of the last ship along: that lays nothing.
static func step_rack(s: Node, arena: Node) -> void:
	var n := int(s.inputs.get("helm", {}).get("mine", 0))
	if s.count_alive("mines") == 0 or not s.inputs.has("helm"):
		s.remove_meta("mine_pilot")
		return
	var pilot := 0
	for peer in arena.crew:
		if arena.crew[peer].get("ship", 0) == s.ship_id and arena.crew[peer].get("seat", "") == "helm":
			pilot = peer
	var seen: int = int(s.get_meta("mine_seen", 0)) if s.get_meta("mine_pilot", -1) == pilot else n
	s.set_meta("mine_pilot", pilot)
	s.set_meta("mine_seen", n)
	if n > seen and rack(s) >= 0 and not ShipSystems.stunned(s, "helm"):
		var why := why_not(arena, s)
		if why == "":
			Cloak.end(s, arena, "a mine was laid")
			lay(s, arena)
		else:
			ShipSystems._label_to_seat(arena, s, "helm", why)


static func lay(s: Node, arena: Node) -> int:
	var i := rack(s)
	s.cooldown[i] = COOLDOWN
	var back: Vector3 = s.global_basis.z
	var id: int = arena.next_mine
	arena.next_mine += 1
	arena.mine_add.rpc(id, s.global_position + back * (s.radius + 2.0), s.velocity * 0.5 + back * PUSH, int(s.system), s.team, s.ship_id, 0.0)
	var mine := out_of(arena, s)
	if mine.size() > MAX_OUT:
		arena.mine_gone.rpc(mine.min(), GONE)
	arena.log_event("mine_laid", {"ship": s.display_name()})
	return id


static func step(arena: Node) -> void:
	var now := Defs.game_time()
	for id in arena.mines.keys():
		if not arena.mines.has(id):
			continue
		var m: Dictionary = arena.mines[id]
		if now - float(m.born) > LIFE:
			arena.mine_gone.rpc(id, GONE)
			continue
		if not awake(m, now):
			continue
		var p := at(m, now)
		for sid in arena.ships:
			var s = arena.ships[sid]
			if sets_off(m, s) and gap(s, p) < NEAR:
				arena.log_event("mine_blast", {"by": s.display_name()})
				arena.mine_gone.rpc(id, BLAST)
				blast(arena, m, p)
				break


## Whose hull wakes it: enemies who could have seen it. Traders and ships that
## belong to nobody pass.
static func sets_off(m: Dictionary, s: Node) -> bool:
	return s.alive and not s.stowed and not s.cruise and s.team != int(m.team) and here(m, s) \
		and not s.team in [Haulers.TRADER_TEAM, Finds.TEAM] and not s.has_meta("covered")


## Metres from spot p to the nearest live part of ship s (INF when far off).
static func gap(s: Node, p: Vector3) -> float:
	if s.global_position.distance_to(p) > s.radius + EDGE + s.CELL:
		return INF
	var local: Vector3 = s.global_transform.affine_inverse() * p
	var best := INF
	for i in s.types.size():
		if s.hp[i] > 0.0:
			best = minf(best, local.distance_to(s.cell_pos(i)))
	return maxf(best - s.CELL * 0.5, 0.0)


static func share(far: float) -> float:
	return clampf((EDGE - far) / (EDGE - NEAR), 0.0, 1.0)


static func blast(arena: Node, m: Dictionary, p: Vector3) -> void:
	for sid in arena.ships.keys():
		var s = arena.ships.get(sid)
		if s == null or not s.alive or s.stowed or not here(m, s):
			continue
		var k := share(gap(s, p))
		if k <= 0.0:
			continue
		s.set_meta("last_harm", "flew into a mine" if s.team != int(m.team) else "caught in our own mine's blast")
		var block: Array = s.shield_blocks(p, s.global_position)
		if not block.is_empty():
			# Every layer on that side, however strong (vision 24 Dec): who laid
			# the field meets a ship without them, and the next mine finds the
			# hull (QA round 44). Farther off, less of each.
			for b in block:
				s.damage_shield(s.shield_arc_hp[b.arc] + 1.0 if k >= 1.0 else s.arc_max(b.arc) * k, b.arc)
				if k >= 1.0:
					s._arc_delay[b.arc] = maxf(s._arc_delay[b.arc], SHIELD_OUT)
			continue
		hit_hull(arena, s, p, DAMAGE * k)
	for peer in arena.evas.keys():
		var ev: Dictionary = arena.evas[peer]
		var sys := int(ev.get("sys", -1))
		if (sys < 0 or int(m.sys) < 0 or sys == int(m.sys)) and (ev.pos as Vector3).distance_to(p) < NEAR:
			arena.eva_dies(peer, "blown_hit")


## The nearest parts take the blow one after the other: ROOMS of them break, the
## others keep SPARED of themselves. A ship that was whole keeps its cockpits
## and reactors working and its own charges quiet.
static func hit_hull(arena: Node, s: Node, p: Vector3, amount: float) -> void:
	var local: Vector3 = s.global_transform.affine_inverse() * p
	var live := range(s.types.size()).filter(func(i): return s.hp[i] > 0.0)
	live.sort_custom(func(a, b): return local.distance_squared_to(s.cell_pos(a)) < local.distance_squared_to(s.cell_pos(b)))
	var whole: bool = s.health_fraction() > 0.95
	var left := amount
	var broken := 0
	for i in live.slice(0, PARTS):
		if s.hp[i] <= 0.0 or left <= 0.0:
			continue   # went with its neighbour
		var spared: bool = whole and (s.types[i] in Defs.BRAINS or Defs.family(s.types[i]) == "reactor" or Defs.MODULES[s.types[i]].get("explosive", false))
		var hurt := minf(left, s.hp[i])
		if hurt >= s.hp[i] and (spared or broken >= ROOMS):
			hurt = maxf(s.hp[i] - s.max_hp[i] * SPARED, 0.0)
		elif hurt >= s.hp[i]:
			broken += 1
		left -= hurt
		s._hurt(i, hurt, arena)
	s._check_destroyed(arena)


## Does this shot meet a mine on its way? Friend's or enemy's, the mine is a dud.
static func shot_meets(arena: Node, p: Dictionary, from: Vector3, to: Vector3) -> bool:
	var now := Defs.game_time()
	for id in arena.mines:
		var m: Dictionary = arena.mines[id]
		if int(p.get("sys", -1)) >= 0 and int(m.sys) >= 0 and int(p.sys) != int(m.sys):
			continue
		if m.owner == p.owner and now - float(m.born) < 1.0:
			continue   # still at our own stern
		var c := at(m, now)
		if Geometry3D.get_closest_point_to_segment(c, from, to).distance_to(c) <= BODY:
			var w: Dictionary = Defs.WEAPONS[p.weapon]
			wear(arena, id, float(w.damage), str(p.weapon))
			return true
	return false


## Host: a mine takes damage; its hull is nobody else's business.
static func wear(arena: Node, id: int, amount: float, by: String) -> void:
	var m: Dictionary = arena.mines[id]
	m["hp"] = float(m.get("hp", HP)) - amount
	if m.hp > 0.0:
		arena.mine_hit.rpc(id)
		return
	arena.mine_gone.rpc(id, DUD)
	arena.log_event("mine_shot", {"weapon": by})


## The enemy mine point defence can reach from `origin`: [id, spot, metres], [] = none.
static func for_pd(arena: Node, s: Node, origin: Vector3, reach: float) -> Array:
	reach = minf(reach, PD_REACH)
	var now := Defs.game_time()
	var out := []
	for id in arena.mines:
		var m: Dictionary = arena.mines[id]
		if int(m.team) != s.team and here(m, s):
			var d := origin.distance_to(at(m, now))
			if d < reach:
				reach = d
				out = [id, at(m, now), d]
	return out


# --- What a pilot is told ------------------------------------------------------------

## The live mine that will go off if ship s flies on as it does: [metres, id],
## [] = none within WARN. Only what lies in the way, never one off to the side.
static func ahead(arena: Node, s: Node) -> Array:
	var now := Defs.game_time()
	var best := []
	for id in arena.mines:
		var m: Dictionary = arena.mines[id]
		if not sets_off(m, s):
			continue
		var to: Vector3 = at(m, now) - s.global_position
		var far: float = to.length() - s.radius
		if far > WARN or (not best.is_empty() and far > best[0]):
			continue
		if in_way(to, s.velocity, s.radius + NEAR):
			best = [maxf(far, 0.0), id]
	return best


## Does a ship moving at `vel` come within `r` of a thing that lies at `to`?
static func in_way(to: Vector3, vel: Vector3, r: float) -> bool:
	if to.length() < r:
		return true
	if vel.length() < 2.0 or vel.dot(to) <= 0.0:
		return false
	return (to - vel.normalized() * to.dot(vel.normalized())).length() < r


## The key line under the pilot's guns: what K does now, or why not.
static func line(arena: Node, s: Node) -> String:
	if s.count_alive("mines") == 0:
		return ""
	var why := why_not(arena, s)
	return ("%s: lay a mine behind you" % Keybinds.label("mine").to_upper() if why == "" else "MINES: " + why.to_lower()) \
		+ "   (%d of %d out)" % [out_of(arena, s).size(), MAX_OUT]


# --- Bots ------------------------------------------------------------------------------

const BOT_REACH := 260.0   # m: an enemy this close gets the fight's ground mined
const BOT_APART := 50.0    # m between two mines of one bot

## Would a bot at the helm lay one now: in a fight, spread over the ground it is
## fought on (two ships that circle each other cross their own tracks), and at
## once when somebody follows close behind.
static func bot_lays(arena: Node, s: Node) -> bool:
	if rack(s) < 0 or why_not(arena, s) != "":
		return false
	var now := Defs.game_time()
	var apart: bool = out_of(arena, s).all(func(id): return at(arena.mines[id], now).distance_to(s.global_position) > BOT_APART)
	for id in arena.ships:
		var o = arena.ships[id]
		if not o.alive or o.stowed or o.team == s.team or not arena.same_space(o, s) or o.team in [Haulers.TRADER_TEAM, Finds.TEAM]:
			continue
		var to: Vector3 = o.global_position - s.global_position
		if to.length() < BOT_REACH + o.radius and (apart or to.normalized().dot(s.global_basis.z) > 0.8):
			return true
	return false


## Mines this bot has seen, as bodies to steer round: [[spot, radius]].
## It looks as often as it does for bombs.
static func bot_sees(arena: Node, s: Node) -> Array:
	var now := Defs.game_time()
	var out := []
	for id in arena.mines:
		var m: Dictionary = arena.mines[id]
		if sets_off(m, s) and BotDodge.notices(s, 7000000 + int(id)):
			out.append([at(m, now), NEAR + 3.0])
	return out
