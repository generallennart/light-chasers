extends RefCounted
## Dev, for the vault bench: --vault-defender=SHIP:TIMES puts one ship of the
## base's own team between it and the raiders. Down to 80 % of its hull it flies to
## the dock, up to TIMES times, stays until it is whole or a minute is over, and
## comes back. TIMES 0 = it fights on. --dock-calm: the dock mends slowly in a fight.

const HALF := 0.8     # most ships are lost by their bridge or reactor with 50 to 75 % hull left
const AT_DOCK := 60.0
const SPEED := 45.0     # m/s on the way to the dock and back

var rules: Node
var arena: Node
var base: Node
var ship: Node
var left := 0
var state := "fight"
var since := 0.0
var seen := []


static func wanted(r: Node, b: Node, toward: Vector3) -> RefCounted:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vault-defender="):
			var bits := a.get_slice("=", 1).split(":")
			var d: RefCounted = (load("res://scripts/dev/raid_defender.gd") as GDScript).new()
			d.rules = r
			d.arena = r.arena
			d.base = b
			d.left = int(bits[1])
			var id: int = r.arena.spawn_ship_at(b.team, bits[0], r.with_jump_drive(DesignLib.get_design(bits[0])), b.global_position + toward * 260.0, atan2(-toward.x, -toward.z), r.galaxy.ship_system(b))
			d.ship = r.arena.ships[id]
			Storage.current.stock_default(d.ship)
			r._bot_state[id] = {"goal": "guard", "dest": b.global_position + toward * 260.0, "sys": r.galaxy.ship_system(b), "at": 1e9}
			return d
	return null


## Every physics frame; t = seconds since the raid began.
func step(t: float, delta: float) -> void:
	if not is_instance_valid(ship) or not ship.alive or not is_instance_valid(base):
		if state != "dead":
			state = "dead"
			seen.append("lost %.0f s" % t)
		return
	var part: float = ship.health_fraction()
	if state == "fight":
		if part <= HALF and left > 0:
			left -= 1
			state = "dock"
			since = -1.0
			seen.append("leaves %.0f s with %d %%" % [t, roundi(part * 100)])
		return
	var foe := Vector3.ZERO
	for s in arena.ships.values():
		if s.alive and s.team != base.team and arena.same_space(s, base):
			foe = s.global_position
	var berth: Vector3 = base.global_position + (base.global_position - foe).normalized() * (base.radius + ship.radius + 30.0)
	ship.velocity = Vector3.ZERO
	ship.global_position = ship.global_position.move_toward(berth, SPEED * delta)
	if since < 0.0:
		if ship.global_position.distance_to(berth) < 5.0:
			since = t
			seen.append("docks %.0f s with %d %%" % [t, roundi(part * 100)])
	elif part >= 0.98 or t - since > AT_DOCK:
		state = "fight"
		seen.append("back %.0f s with %d %%" % [t, roundi(part * 100)])


func story() -> String:
	return ", ".join(seen) + (", at the end %d %% hull" % roundi(ship.health_fraction() * 100) if is_instance_valid(ship) and ship.alive else "")
