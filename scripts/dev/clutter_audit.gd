extends Node
## Dev (--clutter-audit=DIR): the busiest honest screen, then a take and a star too near, for the clutter audit
## (clarity, 24 Dec). A pilot in a radiation zone, three enemy ships that really
## shoot, a boarder aboard, a gunner and a fire. The first four stills are the
## fight alone. The bridge and the reactor are kept from dying. Needs a display:
##   --offline --galaxy --seed=5 --system-types=,blue_giant,blue_giant,blue_giant --pirates=0 --no-bot-teams
##   --shot-rad-zone=in --quality=0 --galaxy-shot=/tmp/z --clutter-audit=DIR

const Interior := preload("res://scripts/interior/interior.gd")
const FOES := [["Ranger", Vector3(-60, 20, -330)], ["Bomber", Vector3(190, -30, -420)], ["Lancer", Vector3(-420, 40, 60)]]

signal done
var _over := false
var _apart := 0
var _heard: Array = []
var bad: Array = []      # what the guard found, each once
var _said := {}
var _at := {}            # plate -> its height, the same all along
var arena: Node
var dir := ""
var _keep: Node   # stays alive for the length of the film: its bridge and reactor mend


func _physics_process(_d: float) -> void:
	if is_instance_valid(_keep):
		for i in _keep.types.size():
			if Defs.family(_keep.types[i]) in ["helm", "reactor"] and _keep.hp[i] < _keep.max_hp[i] * 0.6:
				_keep.set_module_hp(i, _keep.max_hp[i] * 0.6)


## Guard (vision, 24 Dec): the two plates never change their height, never touch,
## and lie on neither the target's name, the globe nor the target window.
func _look() -> void:   # after the drawing: every plate is this frame's
	if not Clarity.fight_now or _at.get("wait", 0) > Engine.get_process_frames():
		return
	var ctl: Node = arena.controller
	var warn: Control = ctl._body_warn
	var stands := Clarity.stands_now() if ctl._notice.modulate.a > 0.05 else Rect2()
	var fog: Rect2 = warn.name_rect if warn.name_rect.has_area() else (warn._fog_last if Clarity.plate_names.size() > 0 and not stands.has_area() else Rect2())
	var all := {"the notice": stands, "the YOU plate": fog, "INCOMING": ctl._incoming_rect}
	for k: String in all:
		var r: Rect2 = all[k]
		if not r.has_area():
			continue
		if absf(_at.get_or_add(k, r.position.y) - r.position.y) > 1.0:
			_fail("%s moved from y %d to %d: %s, there stood %s, the notice %s '%s' at %.2f, what is held %s" % [k, _at[k], r.position.y, r,
				Clarity.all_blocks().filter(func(b: Rect2) -> bool: return b.intersects(Rect2(r.position.x, _at[k], r.size.x, r.size.y)) and b != r), Clarity.notice_now(), ctl._notice.text, ctl._notice.modulate.a, Clarity.incoming_keep])
		for o: String in all:
			if o != k and (all[o] as Rect2).has_area() and r.intersects(all[o]):
				_fail("%s %s and %s %s touch" % [k, r, o, all[o]])
		for w: Array in [["the globe", ctl._globe.get_global_rect()], ["the target window", Clarity.card_windows[0] if not Clarity.card_windows.is_empty() else Rect2()],
				["the target's name", Clarity.target_label_rect if Clarity.target_label_on() else Rect2()]]:
			if (w[1] as Rect2).has_area() and r.intersects(w[1]):
				_fail("%s %s lies on %s %s" % [k, r, w[0], w[1]])
	# Two frames in a row: a label sees a name's place one frame after it.
	var over: Array = arena.galaxy.name_faults()
	if not over.is_empty() and _over:
		_fail(over[0])
	_over = not over.is_empty()
	if ctl.plates.now.get("rank", -1) == TopPlates.NEWS and ctl._danger_now():
		_fail("news stands over a danger plate")
	if ctl._notice.modulate.a > 0.05 and str(ctl._notice.text).begins_with("Running slow"):
		_fail("the slow hint stands in a fight")
	if not ctl.plates.aside.is_empty() and (not ctl.answer_rect.has_area() or ctl.answer_rect.position.y < 420.0):
		_fail("an answer to a key has no place at the key row: %s" % ctl.answer_rect)
	# One boarder, one room: the plate and the ship bar's chip.
	var told: String = ctl._plate_room()
	for e: Dictionary in ctl.ship_bar._crew:
		if e.foe and told != "" and e.where != told:
			_apart += 1
			if _apart > 20:
				_fail("the plate says %s, the chip %s" % [told, e.where])
	if ctl.plates.now.get("rank", 0) > TopPlates.LOSS and ctl.plates.waiting.any(func(e): return e.rank == TopPlates.BOARD and ctl._plate_t - e.t0 > 2.5):
		_fail("boarders wait behind '%s'" % ctl.plates.now.text)


func _fail(what: String) -> void:
	var kind := what.substr(0, 14)
	if not _said.has(kind):
		_said[kind] = true
		bad.append(what)
		print("[clutter] FAIL ", what)


func _ready() -> void:
	RenderingServer.frame_post_draw.connect(_look)
	var first: Node = arena.ships[arena.crew[1].ship]
	var at: Vector3 = first.global_position + Vector3(0, 60, 0)
	var s: Node = arena.ships[arena.lab_spawn("Vanguard", "mine", "idle", at, first.global_rotation.y)]
	arena.request_stand()
	await get_tree().create_timer(0.3).timeout
	arena.request_seat(s.ship_id, "helm")
	first.global_position += Vector3(0, -3000, 0)
	await get_tree().create_timer(0.7).timeout
	print("[clutter] aboard ", arena.crew[1])
	_keep = s
	var foes := []
	for f in FOES:
		var id: int = arena.lab_spawn(f[0], "enemy", "hostile", s.global_transform * (f[1] as Vector3), s.global_rotation.y + PI)
		foes.append(id)
	await get_tree().create_timer(2.0).timeout
	s.target_id = foes[0]
	arena.controller._lock_on = true
	# Beside the pilot: the bridge's own floor, not the room next to it.
	var bridge: Vector3i = Interior.seat_tile(s, "helm")
	for t: Vector3i in Interior.tiles(s):
		if t != bridge and Interior.tiles(s)[t][0] == Interior.tiles(s)[bridge][0] and Interior.walkable(s, t):
			bridge = t
			break
	for k in 26:
		if k == 2:   # it waits for the fight's end
			arena.controller._show_notice("Running slow (12 FPS). Main menu > Graphics: Low makes the game smoother.")
		if k == 4:
			Net.players[9001] = "Mara"
			arena.crew[9001] = {"team": s.team, "ship": s.ship_id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			Net.players[9100] = "Raider"
			arena.crew[9100] = {"team": 1 - int(s.team), "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP * 0.7, "dead": 0.0, "carry": 0, "item": {}}
			arena.avatar_pos[9100] = [s.ship_id, Interior.tile_center(bridge), 0.0]
			arena._warn_team(s.team, "BOARDERS IN THE BRIDGE", "")   # as Arena says it when a pod lands
			for i in s.types.size():
				if Defs.family(s.types[i]) == "medbay":
					var f: Dictionary = s.fires.duplicate()
					f[Interior.nearest_walkable(s, s.cells[i])] = 1.0
					s.fires = f
		if k == 8:
			arena._tile_notice("CORE", "Blue carries your Core toward the Outpost")
		if k == 10:
			# Into the next room, where Mara sees it: said again, for 6 s.
			var gun := Interior.nearest_walkable(s, Interior.seat_tile(s, "gun1"))
			arena.avatar_pos[9100] = [s.ship_id, Interior.tile_center(gun), 0.0]
		if k == 16:
			# They take the ship, beside you: the small plate has STANDS, the notices wait.
			arena.crew[9100]["capture"] = {"ship": s.ship_id, "need": Defs.CAPTURE_HOLD}
		if k == 18:
			arena.crew[9100].erase("capture")
			var warn: Control = arena.controller._body_warn
			warn._scan = 60.0   # keeps this one: too near a star, as _pick says it
			warn._w = {"kind": "STAR", "name": "Kera", "line": "corona", "d": 212.0, "secs": 5.0, "level": 2, "pos": Vector3.ZERO, "deadly": true, "land": false}
			arena.controller._show_notice("Sensor globe: turns with your heading")   # a key's answer: at once, at the key row
		if k == 20:
			arena.crew.erase(9100)   # the boarder is dead, the star far
			arena.avatar_pos.erase(9100)
			arena.controller._body_warn._scan = 0.0
		if k == 21:
			# A thruster breaks: its news comes to the plate whose long words are just back (integration, 29 Dec).
			s.set_module_hp(range(s.types.size()).filter(func(i: int) -> bool: return Defs.family(s.types[i]) == "thruster" and s.hp[i] > 0.0)[0], 0.0)
		if k == 23:
			# Your own room burns and you are nearly dead: the way out has NOW.
			s.fires = {Interior.seat_tile(s, "helm"): 0.8}
			arena.crew[1].hp = Defs.CREW_HP * 0.2
		if k == 14:
			arena.avatar_pos[9100] = [s.ship_id, Interior.tile_center(bridge), 0.0]
			arena._warn_team(s.team, "BOARDERS IN THE BRIDGE", "")
		await get_tree().create_timer(0.8).timeout
		var note: String = arena.controller.notice_now()
		if note != "" and (_heard.is_empty() or _heard[-1] != note):
			_heard.append(note)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%02d.png" % [dir, k])
		print("[clutter] %02d hull %.2f alive %s foes %s" % [k, Clarity.strength(s), s.alive, foes.map(func(i): return arena.ships.has(i) and arena.ships[i].alive)])
	print("CLUTTER GUARD %s, notices seen: %s" % ["OK" if bad.is_empty() else "FAIL", _heard])
	done.emit()
