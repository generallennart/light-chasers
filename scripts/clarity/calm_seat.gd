class_name CalmSeat
extends RefCounted
## The second person aboard with nothing to do (specs/calm-seat-plan.md, vision's
## yes of 28 Dec): the plate of an order that waits gets its key, [Y], for them
## alone. Never for whoever flies, never for a job that is there, and only while
## the yard sells what is missing and the team can pay: the plate's owner asks that.

const AFTER := 20.0     # s with nothing to do before the key comes
const LOW := 0.5        # of a full battery: below it somebody could bring one
const LOOK := 0.25      # s between two looks at the ship

var idle := false       # nothing to do, for AFTER s
var _since := 0.0
var _next := 0.0        # s to the next look
var _free := false


## Every frame; dt in seconds.
func step(arena: Node, controller: Node, dt: float) -> void:
	_next -= dt
	if _next <= 0.0:
		_next = LOOK
		_free = nothing_to_do(arena, controller)
	_since = _since + dt if _free else 0.0
	idle = _since >= AFTER


## Aboard your own team's ship that another person flies, with no job in it now.
static func nothing_to_do(arena: Node, controller: Node) -> bool:
	var c: Dictionary = controller.my()
	var over = controller._crew_overlay
	var seat := str(c.get("seat", ""))
	if over == null or seat == "helm" or float(c.get("dead", 0.0)) > 0.0 or c.get("away", false):
		return false
	var s = arena.ships.get(int(c.get("ship", 0)) if int(c.get("ship", 0)) != 0 else int(c.get("walk", 0)))
	if s == null or not s.alive or s.team != c.get("team", -1) or s.design.get("base", false) or ShipSystems.in_fight(s, arena):
		return false
	var me: int = controller.multiplayer.get_unique_id()
	if not arena.crew.keys().any(func(p: int) -> bool: return p != me and int(arena.crew[p].get("ship", 0)) == s.ship_id and arena.crew[p].get("seat", "") == "helm" and BotBoard.person(arena.crew[p])):
		return false
	if seat == "":
		return over.job_said == "" and int(c.get("carry", 0)) == 0
	if GunCut.offered(arena, s, seat) or BatteryRun.boarded(arena, s):
		return false
	if range(s.types.size()).any(func(i: int) -> bool: return Supply.kind(s.types[i]) == "energy" and over._used(s, i) and Supply.wants_battery(s, i) and s.store[i] < s.store_max[i] * LOW):
		return false
	return IdleGun.jobs(s, ShipInterior.seat_tile(s, seat), over).is_empty()
