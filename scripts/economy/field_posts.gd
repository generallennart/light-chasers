class_name FieldPosts
extends RefCounted
## Runs the field posts of a match (host): kits at the yard, where one may
## stand, unfolding, additions. Design and prices: field_post.gd. Clients read
## the snapshot ("posts", "kits").
##
## A post's state is its meta "post": {todo: part indices still to build,
## costs: {index: value}, work, own: places bought, carrier: ship id while it
## unfolds (0 when it stands), stopped, no}.

const FROM_GATE := 3500.0          # m, gates and trade stations
const FROM_ENEMY := 5000.0         # enemy bases, their homes included
const FROM_OWN := 1500.0
const FROM_BODY := 400.0           # beyond what a world, star or hole does to a ship
const SITE_REACH := 350.0          # m, this near a landing site a kit goes onto it
const LOAD_RANGE_NOTE := "Dock at your shipyard first"

var econ: Node
var arena: Node
var unfold_time := FieldPost.UNFOLD_TIME   # s; the FIELD POST lesson makes it shorter
var kits := {}                     # base ship id -> kits waiting there


func _init(the_econ: Node) -> void:
	econ = the_econ
	arena = the_econ.arena


# --- Where ---------------------------------------------------------------------

## The circles a post may not stand in: [world centre, radius, what].
func forbidden(team: int, sys: int) -> Array:
	var stations: Array = econ.merchants.stations.map(func(st): return [st.pos, st.sys]) if econ.merchants else []
	var out := circles(arena, stations, team, sys)
	for z in arena.galaxy.hazard_volumes(sys):
		out.append([z[0], float(z[1]) + FROM_BODY, z[2]])
	return out


## Those round gates, stations and bases, on any peer. sees(ship): the bases
## that count (the map draws only enemy bases it shows).
static func circles(the_arena: Node, stations: Array, team: int, sys: int, sees := func(_b): return true) -> Array:
	var g = the_arena.galaxy
	var out := []
	for to in g.system(sys).links:
		out.append([g.jump_point(sys, int(to)), FROM_GATE, "a gate"])
	for st in stations:
		if int(st[1]) == sys:
			out.append([st[0], FROM_GATE, "a trade station"])
	for id in the_arena.ships:
		var b = the_arena.ships[id]
		if b.alive and Outpost.is_base(b) and g.ship_system(b) == sys:
			if b.team == team:
				out.append([b.global_position, FROM_OWN, "your own base"])
			elif sees.call(b):
				out.append([b.global_position, FROM_ENEMY, "an enemy base" if b.team < 8 else "a pirate nest"])
	return out


## "" when a post may stand at pos, else why not.
func refusal(team: int, pos: Vector3, sys: int) -> String:
	if posts_of(team).size() >= FieldPost.MAX_POSTS:
		return "your team has %d posts already" % FieldPost.MAX_POSTS
	if arena.galaxy.system(sys).has("tangle"):
		return "not in tangled space"
	var site := site_near(pos, sys)
	if not site.is_empty() and taken(site, sys):
		return "a base stands on this landing site already"
	var worst := ""
	var most := 0.0
	for c in forbidden(team, sys):
		if not site.is_empty() and c[2] == "a world" and (c[0] as Vector3).distance_to(site.centre) < 50.0:
			continue   # the one it stands on
		var d: float = pos.distance_to(c[0])
		if d < c[1] and c[1] - d > most:
			most = c[1] - d
			worst = "too near %s, %s m of %s m" % [c[2], _m(d), _m(c[1])]
	return worst


## The landing site at pos: {pos, up, centre of its world}, all in world
## coordinates, or {}.
func site_near(pos: Vector3, sys: int) -> Dictionary:
	var s: Dictionary = arena.galaxy.system(sys)
	var si := LandingSites.nearest(s, pos - s.offset, SITE_REACH)
	return {} if si.is_empty() else {"pos": s.offset + si.pos, "up": si.up, "centre": s.offset + LandingSites.centre(s, si)}


## A post stands there, or its wreck.
func taken(site: Dictionary, sys: int) -> bool:
	return arena.ships.values().any(func(b): return (b.alive or Hulk.is_wreck(b)) and Outpost.is_base(b) \
		and arena.galaxy.ship_system(b) == sys and b.global_position.distance_to(site.pos) < SITE_REACH)


static func _m(d: float) -> String:
	var n := int(d / 10.0) * 10
	return str(n) if n < 1000 else "%d,%03d" % [n / 1000, n % 1000]


## A slow ship at the dock of a post that stands on a world: the ground does
## not pull it down.
static func held(the_arena: Node, s: Node) -> bool:
	if s.velocity.length() > 4.0 or the_arena.economy == null:
		return false
	var b: Node = the_arena.economy.docked_base(s)
	return b != null and FieldPost.is_post(b) and FieldPost.on_ground(b)


func posts_of(team: int) -> Array:
	return econ.team_bases(team).filter(func(b): return FieldPost.is_post(b))


# --- The kit -------------------------------------------------------------------

func carries(s: Node) -> bool:
	return econ.store().count(s, FieldPost.KIT) >= 1.0


## "" when the ship can take a kit waiting at the base it is docked at.
func load_refusal(s: Node) -> String:
	var b: Node = econ.docked_base(s)
	if b == null or int(kits.get(b.ship_id, 0)) <= 0:
		return LOAD_RANGE_NOTE
	if carries(s):
		return "One FIELD POST KIT is aboard already"
	if econ.store().room_for(s, FieldPost.KIT) < 1.0:
		return "It needs one empty storage room"
	return ""


func load_kit(s: Node) -> String:
	var why := load_refusal(s)
	if why == "":
		kits[econ.docked_base(s).ship_id] -= 1
		econ.store().put(s, FieldPost.KIT, 1.0)
		arena.board_heard.rpc("kit_aboard", s.ship_id, WorkSound._bin(s), 0, 0.0)
	return why


# --- Unfolding -----------------------------------------------------------------

func unfold_refusal(s: Node) -> String:
	if not carries(s):
		return "no FIELD POST KIT aboard"
	if s.velocity.length() > FieldPost.UNFOLD_SPEED:
		return "slow down first, under %d m/s" % int(FieldPost.UNFOLD_SPEED)
	return refusal(s.team, spot(s), arena.galaxy.ship_system(s))


## Beside the carrier, clear of its hull.
func spot(s: Node) -> Vector3:
	return s.global_position - s.global_basis.z * (s.radius + 45.0)


func unfold(s: Node) -> Node:
	if unfold_refusal(s) != "":
		return null
	econ.store().take(s, FieldPost.KIT, 1.0)
	var sys: int = arena.galaxy.ship_system(s)
	var p := raise(s.team, spot(s), s.rotation.y + PI * 0.5, sys, site_near(spot(s), sys))
	p.get_meta("post").carrier = s.ship_id
	return p


## A new post as an empty frame: its dock and reactor stand at once.
func raise(team: int, at: Vector3, yaw: float, sys: int, site := {}) -> Node:
	var d := FieldPost.design(false)
	var stand := Transform3D.IDENTITY
	if not site.is_empty():
		stand = PostGround.stand(site.pos, site.up)
		at = stand.origin
	var id: int = arena.spawn_design(team, FieldPost.NAME, at, yaw, 0, d, sys)
	var p = arena.ships[id]
	if not site.is_empty():
		p.global_basis = stand.basis
	p.set_meta("haul_time", Outpost.STAFF_HAUL_TIME)
	var parts := FieldPost.parts_of(d, "")
	parts.sort_custom(func(a, b): return d.cells[a][3] < d.cells[b][3])   # from the dock backwards
	var costs := {}
	for i in parts:
		costs[i] = EconDefs.value_of(EconDefs.part_cost(d.cells[i][0]))
	if not site.is_empty():
		p.set_meta("post_ground", true)
		parts = parts.filter(func(i): return not FieldPost.buried(p, i)) + FieldPost.moved(p)
	p.set_meta("post", {"todo": parts, "costs": costs, "work": 0.0, "own": [], "carrier": 0, "stopped": false, "kit": true, "ground": not site.is_empty()})
	for t in ["dock", "reactor"]:
		var first: int = p.types.find(t)
		_build(p, first)
		costs.erase(first)
	arena.log_event("post_unfolding", {"team": team, "sys": sys})
	return p


## Everything the kit brings, at once (tests, soaks).
func finish(p: Node) -> void:
	for i in p.get_meta("post").todo.duplicate():
		_build(p, i)
	p.get_meta("post").kit = false


func _build(p: Node, i: int) -> void:
	p.set_module_hp.rpc(i, p.max_hp[i])
	p.get_meta("post").todo.erase(i)


func step(delta: float) -> void:
	for id in arena.ships.keys():
		var p = arena.ships[id]
		if p.alive and p.has_meta("post") and not arena.team_out(p.team):
			_step_post(p, p.get_meta("post"), delta)


func _step_post(p: Node, j: Dictionary, delta: float) -> void:
	if j.todo.is_empty():
		j.kit = false
		return
	var rate := EconDefs.print_rate()
	if j.kit:
		var c = arena.ships.get(j.carrier)
		j.stopped = not (c != null and c.alive and arena.same_system(c, p)
			and c.global_position.distance_to(p.global_position) < c.radius + p.radius + FieldPost.UNFOLD_RANGE)
		if j.stopped:
			# Any other ship of the team may finish it.
			for id in arena.ships:
				var o = arena.ships[id]
				if o.alive and o.team == p.team and not Outpost.is_base(o) and arena.same_system(o, p) \
						and o.global_position.distance_to(p.global_position) < o.radius + p.radius + FieldPost.UNFOLD_RANGE:
					j.carrier = o.ship_id
			return
		rate = _total(j.costs) / unfold_time
	j.work += rate * delta
	while not j.todo.is_empty():
		var i: int = j.todo[0]
		var v: float = j.costs[i]
		if j.work < v:
			return
		if not j.kit:
			var cost := FieldPost.cost_of(v)
			if not econ.team_can_pay(p.team, cost):
				j.work = v
				j.stopped = true   # no material: the motor runs down (PostSound)
				return
			econ.team_pay(p.team, cost)
			j.stopped = false
		j.work -= v
		_build(p, i)
	j.work = 0.0
	if j.kit:
		j.kit = false
		econ._tell_team(p.team, "%s stands in %s" % [p.mark_name().to_upper(), arena.galaxy.system(arena.galaxy.ship_system(p)).name])
		arena.log_event("post_ready", {"team": p.team})


static func _total(costs: Dictionary) -> float:
	return costs.values().reduce(func(a, b): return a + b, 0.0)


# --- Additions -----------------------------------------------------------------

## Places in use: bought, and not shot away completely.
func used(p: Node) -> Array:
	var j: Dictionary = p.get_meta("post")
	return j.own.filter(func(pl): return FieldPost.parts_of(p.design, pl).any(func(i): return i in j.todo or not p.ghost[i]))


## "" when the addition can be bought, else why not.
func buy_refusal(p: Node, what: String) -> String:
	if p.get_meta("post").kit:
		return "it is still unfolding"
	var now := used(p)
	if FieldPost.places(p, what).all(func(pl): return pl in now):
		return "built already"
	if now.size() >= FieldPost.max_places(p):
		return "all %d places are used" % FieldPost.max_places(p)
	return ""


func buy(p: Node, what: String) -> bool:
	if not FieldPost.ADDITIONS.has(what) or buy_refusal(p, what) != "":
		return false
	var now := used(p)
	var j: Dictionary = p.get_meta("post")
	var place: String = FieldPost.places(p, what).filter(func(pl): return not pl in now)[0]
	var parts := FieldPost.parts_of(p.design, place)
	var own := {}
	for i in parts:
		own[i] = EconDefs.value_of(EconDefs.part_cost(p.types[i]))
	var k: float = FieldPost.price(what) / _total(own)   # walls and extra price spread over its parts
	for i in parts:
		j.costs[i] = own[i] * k
		if p.ghost[i]:
			j.todo.append(i)
	if not place in j.own:
		j.own.append(place)
	return true


## A planned part nobody bought, of a post or on an Outpost's roof: not for
## repair crews, not for the staff.
static func planned(s: Node, i: int) -> bool:
	if Roof.has(s):
		return Roof.planned(s, i)
	return FieldPost.is_post(s) and s.ghost[i] == 1 and not s.part_gone(i)


## Nobody bought this place: it is not drawn at all (every peer).
static func hidden(s: Node, i: int) -> bool:
	var place: String = s.design.places[i]
	if FieldPost.buried(s, i):
		return true
	if place == "guns2" and i in FieldPost.moved(s):
		return false
	return place != "" and not place in own_of(s)


## Places bought, on every peer.
static func own_of(p: Node) -> Array:
	if p.has_meta("post"):
		return p.get_meta("post").own
	return p.get_meta("post_own", [])


## The field posts of this ship's team in its system, nearest first: where the
## HUD points an arrow, like at YOUR CORE (vision 24 Dec). On every peer.
static func own_here(at: Node, ship: Node) -> Array:
	var out: Array = at.ships.values().filter(func(p): return FieldPost.is_post(p) and p.alive and p.team == ship.team and at.same_system(p, ship))
	out.sort_custom(func(a, b): return a.global_position.distance_squared_to(ship.global_position) < b.global_position.distance_squared_to(ship.global_position))
	return out


## Silent posts: id -> how far they are shot apart, for everyone's target window.
func silent() -> Dictionary:
	var out := {}
	for id in arena.ships:
		var p = arena.ships[id]
		if FieldPost.is_post(p) and Hulk.is_wreck(p):
			out[id] = snappedf(FieldPost.apart(p), 0.01)
			p.set_meta("apart", out[id])
	return out


## Clients: what the snapshot says about the posts; repaints what changed.
static func receive(ships: Dictionary, snap: Dictionary) -> void:
	for id in snap.get("silent", {}):
		if ships.has(id) and is_instance_valid(ships[id]):
			ships[id].set_meta("apart", float(snap.silent[id]))
	for id in snap.get("posts", {}):
		var p = ships.get(id)
		if p == null or not is_instance_valid(p) or not p.design.has("places"):
			continue
		var own: Array = snap.posts[id].own
		p.set_meta("post_ground", bool(snap.posts[id].get("ground", false)))
		p.set_meta("post_hit", bool(snap.posts[id].get("hit", false)))
		if not p.has_meta("post_seen") or p.get_meta("post_seen") != own:
			p.set_meta("post_seen", own.duplicate())
			p.set_meta("post_own", own.duplicate())
			for i in p._mats.size():
				if p.design.places[i] != "":
					p._paint(i)


## What the helm of each ship is told about kits: ship id -> [state, words].
## States: load, no_load, unfold, no (why not), work, stopped.
func helm_lines() -> Dictionary:
	var out := {}
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or s.team >= 8 or Outpost.is_base(s):
			continue
		if carries(s):
			var why := unfold_refusal(s)
			out[id] = ["unfold", "UNFOLD the FIELD POST %s (%d s)" % ["here" if site_near(spot(s), arena.galaxy.ship_system(s)).is_empty() else "on this LANDING SITE", int(unfold_time)]] if why == "" else ["no", "FIELD POST: " + why]
			continue
		var b: Node = econ.docked_base(s) if not kits.is_empty() else null
		if b != null and int(kits.get(b.ship_id, 0)) > 0:
			var why := load_refusal(s)
			out[id] = ["load", "LOAD the FIELD POST KIT"] if why == "" else ["no_load", "FIELD POST KIT waits here: it needs one empty storage room"]
	for id in arena.ships:
		var p = arena.ships[id]
		if p.alive and p.has_meta("post") and p.get_meta("post").kit and not out.has(p.get_meta("post").carrier):
			var j: Dictionary = p.get_meta("post")
			out[j.carrier] = ["stopped", "UNFOLDING STOPPED: come back within %d m of the post" % int(FieldPost.UNFOLD_RANGE)] if j.stopped \
				else ["work", "UNFOLDING %d %%   stay within %d m" % [int(_done(j) * 100.0), int(FieldPost.UNFOLD_RANGE)]]
	return out


## Share of the kit that stands.
static func _done(j: Dictionary) -> float:
	var left := 0.0
	for i in j.todo:
		left += j.costs[i]
	return 1.0 - (left - j.work) / maxf(_total(j.costs), 1.0)


func snapshot() -> Dictionary:
	var out := {}
	for id in arena.ships:
		var p = arena.ships[id]
		if p.alive and p.has_meta("post"):
			var j: Dictionary = p.get_meta("post")
			out[id] = {"hit": BotPosts.of(arena) != null and BotPosts.of(arena).attacked(id), "kit": j.kit, "stopped": j.stopped, "own": used(p), "parts": j.todo.size(), "done": _done(j) if j.kit else 1.0, "ground": j.get("ground", false)}
	return out
