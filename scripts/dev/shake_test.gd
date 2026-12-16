extends Node
## --shake-test: guard for G's v0.15 rule (no unbearable camera shake).
## 1. Ongoing damage (fire burning, parts losing HP every frame) never shakes.
## 2. A storm of shake requests (every 0.25 s for 60 s) passes the gate at most
##    MAX_IN_WINDOW times in any WINDOW s, never closer than GAP, never above
##    CEILING.
## 3. CameraShake.enabled = false lets nothing through.

var arena: Node


func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var fails := []
	CameraShake.reset()
	var own: Node = arena.ships[arena._sorted_ship_ids()[0]]
	# 1. A fire burning for 4 s plus steady HP loss on a part.
	var hull: int = own.types.find("hull")
	var ht := Vector3i(own.cells[maxi(hull, 0)])
	own.fires = {ht: 1.0}
	var victim := maxi(hull, 0)
	for f in 240:
		if f % 6 == 0 and own.hp[victim] > 20.0:
			own.set_module_hp(victim, own.hp[victim] - 2.0)
		await get_tree().process_frame
		if CameraShake.active():
			fails.append("camera shakes while a fire burns (frame %d)" % f)
			break
	if not CameraShake.log.is_empty():
		fails.append("fire / HP loss reached the shake gate: %s" % str(CameraShake.log))
	own.fires = {}
	# 2. Request storm on a test clock.
	CameraShake.reset()
	for k in 240:
		CameraShake.test_clock = 1000.0 + k * 0.25
		CameraShake.request(Vector3.ZERO, 1.0, 10.0, "storm")
	var times: Array = []
	for e in CameraShake.log:
		times.append(float(e[0]))
		if float(e[2]) > CameraShake.CEILING + 0.0001:
			fails.append("shake above ceiling: %s" % str(e))
	for i in range(1, times.size()):
		if times[i] - times[i - 1] < CameraShake.GAP - 0.0001:
			fails.append("two shakes %.2f s apart" % (times[i] - times[i - 1]))
	for i in times.size():
		var n := 0
		for t in times:
			if t >= times[i] and t - times[i] < CameraShake.WINDOW:
				n += 1
		if n > CameraShake.MAX_IN_WINDOW:
			fails.append("%d shakes inside %d s" % [n, int(CameraShake.WINDOW)])
			break
	if times.is_empty():
		fails.append("gate let nothing through (single events must still shake)")
	# 3. Setting off.
	CameraShake.reset()
	CameraShake.enabled = false
	CameraShake.test_clock = 5000.0
	CameraShake.request(Vector3.ZERO, 1.0, 10.0, "off")
	if not CameraShake.log.is_empty() or CameraShake.offset(Vector3(0, 0, 5), 0.1) != Vector3.ZERO:
		fails.append("shake with the setting off")
	CameraShake.enabled = true
	CameraShake.test_clock = -1.0
	print("SHAKE TEST: %d shakes passed of 240 requests in 60 s" % times.size())
	if fails.is_empty():
		print("SHAKE TEST PASS")
		get_tree().quit(0)
	else:
		for f in fails:
			print("SHAKE TEST FAIL: ", f)
		get_tree().quit(1)
