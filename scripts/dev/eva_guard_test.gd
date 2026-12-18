extends Node
## --eva-guard-test (vision 18 Dec): a lone human goes out on a spacewalk for
## 60 s of game time with an enemy about; the bots aboard must not fly the
## ship away. PASS = the ship stays within MAX_DRIFT m of where it was when
## the human left. Run: --offline --bots=1 --scenario=1 --eva-guard-test
## (add --eva-guard-off to see the drift without the guard).

const SECS := 60.0
const MAX_DRIFT := 50.0

var arena: Node


func _ready() -> void:
	for f in 90:
		await get_tree().physics_frame
	var me := multiplayer.get_unique_id()
	var own: Node = arena.ships.get(int(arena.crew[me].ship))
	if own == null:
		_done(["no own ship"])
		return
	Engine.time_scale = 4.0
	var off := "--eva-guard-off" in OS.get_cmdline_user_args()
	var out_at: Vector3 = own.global_position + own.global_basis.x * (own.radius() + 6.0 if own.has_method("radius") else 14.0)
	arena.eva_start(me, out_at, own.velocity, own)
	if off:
		arena.evas[me]["from"] = 0
	var p0: Vector3 = own.global_position
	var t0: float = arena._time
	var far := 0.0
	var braked := false
	while arena._time - t0 < SECS:
		await get_tree().physics_frame
		if not arena.evas.has(me):
			_done(["the suit came back or died after %.0f s" % (arena._time - t0)])
			return
		arena.evas[me].air = 999.0   # the suit must outlast the test
		arena.crew[me].hp = Defs.CREW_HP
		far = maxf(far, own.global_position.distance_to(p0))
		braked = braked or own.inputs.get("helm", {}).has("hold_vel")
	Engine.time_scale = 1.0
	print("EVA GUARD: ship moved at most %.1f m in %.0f s (guard %s)" % [far, SECS, "OFF" if off else "on"])
	var fails := []
	if not off and far > MAX_DRIFT:
		fails.append("the bots flew the ship %.0f m away while its crew was outside" % far)
	if not off and not braked:
		fails.append("helm never held position while its crew was outside")
	_done(fails)


func _done(fails: Array) -> void:
	Engine.time_scale = 1.0
	if fails.is_empty():
		print("EVA GUARD TEST PASS")
		get_tree().quit(0)
	else:
		for f in fails:
			print("EVA GUARD FAIL: ", f)
		get_tree().quit(1)
