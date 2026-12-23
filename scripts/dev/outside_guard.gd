extends "res://scripts/dev/mend_shots.gd"
## What the HUD says about a spacewalk is true, for the one outside and for the
## pilot (specs/hud-outside-repair-plan.md). Needs a display (xvfb):
##   --offline --bots=0 --scenario=1 --no-loading --my-ship=Ranger --enemy-ship=Vanguard --outside-guard[=DIR]

const SIZES := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1920, 1080)]
const DANA := 77

var ctl: Node
var _size: Vector2i
var _anna_at = null   # [spot in the ship's space, air]
var _hold_hp := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--outside-guard="):
			_dir = a.trim_prefix("--outside-guard=")
	_run.call_deferred()


func _physics_process(d: float) -> void:
	super(d)
	if not is_instance_valid(_me):
		return
	for i in _hold_hp:
		_me.hp[i] = _hold_hp[i]
	_me.ang_velocity = Vector3.ZERO
	if _anna_at != null:
		arena.crew[DANA] = {"team": _me.team, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "eva": true, "out_of": _me.ship_id, "carry": 0, "item": {}}
		arena.evas[DANA] = {"pos": _me.global_transform * (_anna_at[0] as Vector3), "vel": Vector3.ZERO, "want": Vector3.ZERO, "air": _anna_at[1], "team": _me.team, "sys": -1, "from": _me.ship_id}


func _frames(n: int) -> void:
	for k in n:
		await RenderingServer.frame_post_draw


func _snap(what: String) -> void:
	if _dir != "":
		get_viewport().get_texture().get_image().save_png("%s/%s_%d.png" % [_dir, what, _size.x])


func _rows() -> Array:
	return ctl.walk_hud.rows_drawn


func _run() -> void:
	await _wait(2.5)
	ctl = arena.controller
	_me = arena.ships[arena.crew[1].ship]
	Net.players[DANA] = "Dana"
	for id in arena.ships:
		if arena.ships[id] != _me:
			arena.ships[id].global_position += Vector3(0, 0, -900)
			arena.ships[id].set_meta("tutorial_safe", true)
	var bad := ""
	for size: Vector2i in SIZES:
		_size = size
		get_window().size = size
		await _frames(4)
		bad = await _pilot()
		if bad == "":
			bad = await _suit()
		if bad != "":
			break
	print("OUTSIDE GUARD %s" % ("PASS" if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


## The one outside.
func _suit() -> String:
	var side := [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]
	var p := _place(_me, true, side)
	_me.set_module_hp(p[0], _me.max_hp[p[0]] * 0.45)
	_out(_me, p[1], p[2])
	await _wait(0.8)
	await _frames(3)
	_snap("suit_hint")
	var rows := _rows()
	if rows.is_empty() or not str(rows[-1][0]).begins_with("mend the ") or not str(rows[-1][0]).contains("45 %"):
		return "a hurt plate in reach, the rows read %s" % [rows]
	for a in rows:
		if not ctl.walk_hud.get_viewport_rect().encloses(a[1]) or (a[1] as Rect2).intersects(Clarity.top_plate):
			return "the row '%s' lies badly: %s" % a
		for b in rows:
			if a != b and (a[1] as Rect2).intersects(b[1]):
				return "two rows touch: %s %s" % [a, b]
	if ctl._hud.text != "" or ctl.eva_home != null and ctl.eva_home_word == "YOUR SHIP":
		return "at the hull it still says '%s' / %s" % [ctl._hud.text, ctl.eva_home_word]
	# R takes the outlined one, and nothing else.
	var want: int = ctl.eva_job.part
	var hp0: Array = Array(_me.hp)
	_press("fix", true)
	await _wait(0.4)
	await _frames(2)
	_snap("suit_mending")
	if _me.hp[want] <= hp0[want] + 0.5:
		return "R does not mend the outlined part"
	if not ctl.eva_working or not str(_rows()[-1][0]).begins_with("mending the "):
		return "at work the row reads %s" % [_rows()]
	_press("fix", false)
	# Air runs out: nothing else counts.
	arena.evas[1].air = 15.0
	_me.set_module_hp(p[0], _me.max_hp[p[0]] * 0.45)
	await _wait(0.5)
	await _frames(2)
	_snap("suit_low_air")
	var now := _rows()
	if str(now[0][0]) != "GET BACK IN!" or (now[0][1] as Rect2).end.y > ctl.walk_hud.get_viewport_rect().size.y * 0.4 or now.any(func(r): return str(r[0]).contains("mend")):
		return "15 s of air, and the screen reads %s" % [now]
	arena.evas[1].air = 80.0
	_me.set_module_hp(p[0], _me.max_hp[p[0]])
	# A machine: said when you try it, for 3 s.
	var m := _place(_me, false, [Vector3.BACK] + side)
	_me.set_module_hp(m[0], _me.max_hp[m[0]] * 0.4)
	arena.evas[1].erase("frame")
	_out(_me, m[1], m[2])
	await _wait(0.6)
	if _rows().any(func(r): return str(r[0]).contains("INSIDE JOB")):
		return "INSIDE JOB is said before anybody tried"
	_press("fix", true)
	await _wait(0.3)
	await _frames(2)
	_snap("suit_inside_job")
	_press("fix", false)
	if not _rows().any(func(r): return str(r[0]).contains("INSIDE JOB")):
		return "R at a machine says nothing (job %s, key %s, part %s at %.1f hp %.2f)" % [ctl.eva_job, ctl.eva_mending, _me.types[m[0]], EvaMend._off(_me, m[0], _me.global_transform.affine_inverse() * (arena.evas[1].pos as Vector3)), _me.hp[m[0]] / _me.max_hp[m[0]]]
	await _wait(3.4)
	if _rows().any(func(r): return str(r[0]).contains("INSIDE JOB")):
		return "INSIDE JOB does not go away"
	_me.set_module_hp(m[0], _me.max_hp[m[0]])
	arena.evas.erase(1)
	arena.crew[1].erase("eva")
	arena.crew[1].ship = _me.ship_id
	arena.crew[1].seat = "helm"
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.4)
	return ""


## The pilot of the ship somebody left.
func _pilot() -> String:
	var hull := _place(_me, true, [Vector3.UP, Vector3.RIGHT, Vector3.LEFT])
	_anna_at = [hull[1], 84.0]
	await _wait(1.0)
	await _frames(3)
	_snap("pilot_out")
	var hud: Control = ctl._pilot_hud
	var chip: Array = ctl.ship_bar._crew.filter(func(e): return e.peer == DANA)
	if chip.is_empty() or chip[0].where != "OUTSIDE  84 s":
		return "her chip reads %s" % [chip]
	if Outside.drawn.size() != 1:
		return "her sign on the hull is drawn %d times" % Outside.drawn.size()
	if hud.plates_drawn.keys() != ["DANA IS OUTSIDE"] or hud.shift_words.contains("DANA"):
		return "she is at the hull, the plates read %s beside '%s'" % [hud.plates_drawn, hud.shift_words]
	_anna_at = [Vector3(0, 0, Eva.CARRY_RANGE + _me.radius + 40.0), 15.0]
	await _wait(0.8)
	await _frames(3)
	_snap("pilot_far_low_air")
	if not hud.plates_drawn.has("LEAVES DANA BEHIND"):
		return "she is 640 m off, and the plates read %s" % [hud.plates_drawn]
	for w in hud.plates_drawn:
		var r: Rect2 = hud.plates_drawn[w]
		if not Clarity.travel_row_rect.grow(3.0).encloses(r) or Clarity.card_windows.any(func(c): return c.intersects(r)):
			return "the plate '%s' at %s leaves its row %s" % [w, r, Clarity.travel_row_rect]
	# The jump does what the row says.
	for far: bool in [false, true]:
		_anna_at = [Vector3(0, 0, Eva.CARRY_RANGE + _me.radius + (40.0 if far else -40.0)), 60.0]
		await _wait(0.3)
		var said := Outside.left_words(arena, _me) != ""
		_anna_at = null
		var home: Vector3 = _me.global_position
		arena.on_jump(_me, -1)
		var left: bool = (arena.evas[DANA].pos as Vector3).distance_to(_me.global_position) > 2000.0
		_me.global_position = home
		if left != said or left != far:
			return "%s off the hull: said left behind %s, was %s" % ["640 m" if far else "560 m", said, left]
	# At work on another ship's hull, 300 m off: she stays there, and the row
	# says so.
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id] != _me and arena.ships[id].alive:
			foe = arena.ships[id]
	var was: Vector3 = foe.global_position
	foe.global_position = _me.global_transform * Vector3(0, 300, 0)
	var spot := _place(foe, true, [Vector3.UP, Vector3.RIGHT, Vector3.LEFT])
	_anna_at = [_me.global_transform.affine_inverse() * (foe.global_transform * (spot[1] as Vector3)), 60.0]
	await _wait(0.3)
	var warned := Outside.left_words(arena, _me)
	foe.global_position = was
	if warned != "LEAVES DANA BEHIND":
		return "she works on another hull 300 m off, and the row says '%s'" % warned
	_anna_at = null
	arena.evas.erase(DANA)
	arena.crew.erase(DANA)
	arena._sync_crew.rpc(arena.crew)
	return ""
