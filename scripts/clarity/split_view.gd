extends Control
## The seated combat view: live 3D cameras on the real world, laid out so a
## 3D fight reads like FTL or Cosmoteer. What you see is what you play.
##
## BATTLE (default): the left 58% shows your ship and the fight beyond it
## (pilots from behind the ship, gunners from behind and above, looking at
## the enemies). The right column holds up to three TARGET CARDS, one per
## relevant enemy: the locked one big on top, others compact below. Each card
## is a side-on camera on that ship, with the line of fire running left to
## right, so your shots arrive from the left and you see exactly which tile
## they hit.
## DUEL: the v0.6 layout, your ship side-on on the left, one card on the right.
##
## Gunners always have the same cursor and one action: point at a tile on any
## card (or on a ship in the big view) and click to fire the volley there,
## with lead. Point at empty space to fire freely. Right click declares the
## tile for the crew. Click a card's title bar to lock that ship. No modes.

const TILT := 0.42          # radians the card cameras look down onto the plane
## Cards swing this far from pure side-on toward YOUR side, so the faces
## your guns can reach are the ones you see (G: "know what you can hit").
const SWING := 0.55
const FOV := 32.0
const FIT := 1.35           # ship radius * FIT fills half the view width
const CARD_RANGE := 450.0
const MAX_CARDS := 3
const TITLE_H := 64.0       # card title bar (click to lock)
const SIMPLE_TITLE_H := 34.0
const VIEWS := 1 + MAX_CARDS

var pilot_ring := 0.0   # guard: the pilot's ring in px
var window_ring := false   # guard: that ring stands in a target window now
var arena: Node
var controller: Node

var mine: Node = null
var target: Node = null              # the primary card's ship
var cards: Array = []                # ships shown on cards, primary first
var more := 0                        # relevant enemies without a card
var hover_ship: Node = null
var hover_tile := -1
var hover_card := -1                 # card whose title bar is under the cursor
## Right column when no ship is on a card (nothing sensed nearby): the
## galaxy HUD draws the system map there, else a short note.
var idle_rect := Rect2()
var hit_tile := -1                   # what a shot from your ship would really hit
var deep_words := DeepWords.new()
var shield_words := ShieldWords.new()
var open_said := ""     # guard: the line under it, OPEN FROM ABOVE
var shield_said := ""   # guard: SHIELD HOLDS as the window writes it, "" = not there
var note_said := ""   # guard: the words under the pointed part's name
var hit_shield := false              # ...or a shield arc that faces you first
## World point under the cursor that gunners aim at (with lead), or null.
var aim_point = null
var _aim_view := 0

var _holders: Array[SubViewportContainer] = []
var _subs: Array[SubViewport] = []
var _cams: Array[Camera3D] = []
var _rects: Array[Rect2] = []
var _bases: Array[Basis] = []
## Card inspection (G 18:24: zoom on the enemy, move around it): per view
## zoom, yaw/pitch offset from the side-on angle, and a focus point in the
## ship's own coordinates. Reset when the card shows another ship.
var _cz: Array[float] = []
var _cyaw: Array[float] = []
var _cpitch: Array[float] = []
var _cfocus: Array[Vector3] = []
var _cfocus_want: Array[Vector3] = []
var _cship: Array[int] = []
var _orbit_view := -1
var _orbit_moved := 0.0
const ZOOM_MAX := 6.0
var _fly_xform := Transform3D.IDENTITY
var _deck_xform := Transform3D.IDENTITY


func _ready() -> void:
	for i in 1 + MAX_CARDS:
		_cz.append(1.0)
		_cyaw.append(0.0)
		_cpitch.append(0.0)
		_cfocus.append(Vector3.ZERO)
		_cfocus_want.append(Vector3.ZERO)
		_cship.append(0)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in VIEWS:
		var holder := SubViewportContainer.new()
		holder.stretch = true
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.show_behind_parent = true  # the overlay (_draw) goes on top
		add_child(holder)
		var sub := SubViewport.new()
		sub.world_3d = get_viewport().world_3d
		sub.msaa_3d = Viewport.MSAA_2X
		holder.add_child(sub)
		Quality.apply_viewport(sub)
		var cam := Camera3D.new()
		cam.fov = FOV
		cam.far = Space.FAR   # galaxy scale: stars and worlds 20-40 km away must draw
		# Opened ships (scanned targets) show their inside, not their hull.
		cam.cull_mask = 0xFFFFF & ~Clarity.LAYER_OUTSIDE
		if not _holders.is_empty():   # target cards: true size, no range cues
			cam.cull_mask &= ~Clarity.LAYER_FAR
		sub.add_child(cam)
		cam.current = true
		_holders.append(holder)
		_subs.append(sub)
		_cams.append(cam)
		_rects.append(Rect2())
		_bases.append(Basis.IDENTITY)
	_fade = TextureRect.new()
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.show_behind_parent = true
	_fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fade.visible = false
	add_child(_fade)
	move_child(_fade, _holders[0].get_index() + 1)   # over your view, under the target windows
	_still = SubViewport.new()
	_still.disable_3d = true
	_still.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_still_pic = TextureRect.new()
	_still_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_still.add_child(_still_pic)
	add_child(_still)


## A still of your view, copied on the graphics card: a view that would have to
## turn too far fades over to the new one instead (pilot_cam). Two steps, one
## frame apart: hold_view() while the old view is drawn, then fade_view().
var _fade: TextureRect
var _still: SubViewport
var _still_pic: TextureRect
var _fade_left := 0.0
var _fade_time := 0.4


func hold_view() -> void:
	_still.size = _subs[0].size
	_still_pic.size = Vector2(_still.size)
	_still_pic.texture = _subs[0].get_texture()
	_still.render_target_update_mode = SubViewport.UPDATE_ONCE


func fade_view(seconds: float) -> void:
	_fade.texture = _still.get_texture()
	_fade.position = _rects[0].position
	_fade.size = _rects[0].size
	_fade_time = seconds
	_fade_left = seconds
	_fade.modulate.a = 1.0
	_fade.visible = true


func _step_fade(delta: float) -> void:
	if not _fade.visible:
		return
	_fade.modulate.a = smoothstep(0.0, 1.0, _fade_left / _fade_time)
	if _fade_left <= 0.0:
		_fade.visible = false
	_fade_left -= delta


var _card_low := false

func half_rect(i: int) -> Rect2:
	return _rects[i]


var _card_last := Rect2()
var _card_short := 0.0   # px: its height while your own ship stands under it, 0 = its own

## Screen rectangles: view 0 is your ship, views 1.. are the cards.
func _layout(n_cards: int) -> void:
	var vs := get_viewport().get_visible_rect().size
	var battle := Clarity.eff() == Clarity.View.BATTLE
	if Clarity.simple():
		# SIMPLE: one full-screen view behind your ship; the target (if any)
		# in one window top right.
		_rects[0] = Rect2(Vector2.ZERO, vs)
		for i in range(1, VIEWS):
			_rects[i] = Rect2()
		idle_rect = Rect2()
		if n_cards > 0:
			# Vision batch 3 D: the window shows the target's facing and the
			# declared tile, which the bracket cannot, so it never hides by
			# size. It is small while you fight (about half the old area) and
			# full size on Tab. A gunner aiming THROUGH the window (Z, no gun
			# view) keeps it big: it is their sight.
			var aiming_window: bool = controller != null and controller.my().get("seat", "") not in ["", "helm"] and not Clarity.gun_pov
			var full := Clarity.informed or aiming_window
			var cw := floorf(vs.x * (0.42 if full else 0.30))
			var ch := floorf(vs.y * (0.54 if full else 0.38))
			# One size in both lock views (vision 2026-12-23): it must not
			# grow and shrink as a fight crosses between them.
			# Never over the target itself: when the target's place on screen
			# lies under the window's corner, the window drops to the lower
			# right (and stays there until the upper corner is well clear).
			var tp = _project(0, target.global_position) if target != null and is_instance_valid(target) else null
			if target == null and not _blast.is_empty():
				tp = _project(0, ArtFx.blast_place(_blast))
			# The full (Tab) window is as big as fits beside the target, in
			# steps so it does not breathe as the target drifts.
			if full and not aiming_window and tp != null and tp.y < 12.0 + ch + 120.0:
				# 150 px: the target's bracket and name plus a clear gap.
				var fit: float = clampf(floorf((vs.x - 12.0 - tp.x - 150.0) / (vs.x * 0.04)) * 0.04, 0.30, 0.42)
				ch = floorf(ch * fit / 0.42)
				cw = floorf(vs.x * fit)
			# Nor over your own ship (QA r13: the Tab window's bottom edge cut
			# into the top of your own Ranger): it shrinks, in steps, to end
			# above it.
			var own: Rect2 = Clarity.own_ship_rect
			# The small one too (28 Dec: a Lighthouse 75 m from its enemy).
			if not aiming_window and own.size.x > 0.0 and own.end.x > vs.x - cw - 12.0 and own.position.y < 12.0 + ch + (24.0 if _card_short > 0.0 else 10.0):
				var step := vs.y * 0.04
				var ch2 := floorf((own.position.y - 22.0) / step) * step
				# Short at once, taller again only with half a step to spare: it
				# does not breathe while your ship drifts at the edge.
				if _card_short > 0.0 and ch2 > _card_short:
					ch2 = maxf(_card_short, floorf((own.position.y - 22.0 - step * 0.5) / step) * step)
				_card_short = minf(ch2, ch)
				if ch2 >= vs.y * 0.26 and ch2 < ch:
					cw = floorf(cw * ch2 / ch)
					ch = floorf(ch2)
			else:
				_card_short = 0.0
			var top := Rect2(vs.x - cw - 12.0, 12.0, cw, ch)
			if tp != null:
				if top.grow(40.0).has_point(tp):
					_card_low = true
				elif not top.grow(110.0).has_point(tp):
					_card_low = false
			else:
				_card_low = false
			var low := Rect2(vs.x - cw - 12.0, vs.y - ch - 130.0, cw, ch)   # over the key row, whose one place is under the weapon bar
			# Lower right, it must not lie on your own ship (a ram, 28 Dec). With
			# both ships there the upper place wins: the window shows the target
			# anyway, your own ship stands nowhere else.
			if _card_low and not aiming_window and own.size.x > 0.0 and low.intersects(own) and not top.intersects(own):
				_card_low = false
			_rects[1] = low if _card_low else top
		# It comes and goes softly (_fade_window). With its ship out of this
		# system it is only a picture: the last one, frozen.
		if n_cards > 0:
			_card_last = _rects[1]
		for i in VIEWS:
			var on := _rects[i].size.x > 0.0 and visible
			_holders[i].visible = on or (i == 1 and visible and _win_a > 0.0)
			_subs[i].render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
			if on:
				_fit(i)
		return
	var left_w := floorf(vs.x * (0.58 if battle else 0.5)) - 2.0
	_rects[0] = Rect2(0, 0, left_w, vs.y)
	var x := left_w + 4.0
	var w := vs.x - x
	var shown := maxi(n_cards, 1)
	if not battle:
		shown = 1
	for i in range(1, VIEWS):
		_rects[i] = Rect2()
	idle_rect = Rect2()
	if n_cards == 0:
		idle_rect = Rect2(x, 0, w, vs.y)
	elif shown == 1:
		_rects[1] = Rect2(x, 0, w, vs.y)
	else:
		# Primary card big, the rest share the bottom.
		var big := floorf(vs.y * 0.6)
		_rects[1] = Rect2(x, 0, w, big)
		var each := (vs.y - big - 4.0 * (shown - 1)) / float(shown - 1)
		for k in range(2, shown + 1):
			_rects[k] = Rect2(x, big + 4.0 + (k - 2) * (each + 4.0), w, each)
	for i in VIEWS:
		var on := _rects[i].size.x > 0.0 and visible
		_holders[i].visible = on
		_subs[i].render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
		if on:
			_fit(i)


## Puts view i on its rectangle. On High it is drawn at the window's real pixels
## and shown smaller by the same step; everybody who asks its camera for a place
## on the screen still gets the layout's own (size_2d_override).
func _fit(i: int) -> void:
	var k := Quality.view_px(get_viewport())
	Quality.use_view_px(k)
	_holders[i].position = _rects[i].position
	_holders[i].scale = Vector2.ONE / k
	_holders[i].size = (_rects[i].size * k).round()
	_subs[i].size_2d_override = Vector2i(_rects[i].size.round())


func _process(delta: float) -> void:
	_step_fade(delta)
	_apply_sight()
	var me0: Dictionary = controller.my()
	mine = arena.ships.get(me0.get("ship", 0), arena.ships.get(me0.get("walk", 0), controller.watched()))
	_auto_state(me0.get("seat", ""))
	_watch_target_leave()
	# Only while seated: walking inside, the main camera is in the interior.
	var was := visible
	var watch: bool = controller.watched() != null
	visible = Clarity.split() and (watch or controller.my().get("seat", "") != "")
	if was and not visible:
		controller.view_closed()
	if not visible:
		for s in _subs:
			s.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_cover_main(false)
		Clarity.card_windows = []
		return
	var me: Dictionary = controller.my()
	_pick_cards()
	_keep_picture()
	_fade_window(delta)
	target = cards[0] if not cards.is_empty() else null
	_layout(_windows_now())
	Clarity.card_windows = windows()   # this frame's: whoever draws after us keeps off it at once
	# Perf: when our views cover the whole screen the main 3D view behind
	# them is never seen; rendering it anyway cost a full extra frame.
	_cover_main(idle_rect.size.x <= 0.0 and _rects[0].size.x > 0.0)
	_place_cameras(delta, "helm" if watch else str(me.get("seat", "")))   # a watcher looks from its helm
	_keep_off_own()
	_update_hover(me)
	queue_redraw()


## The window was laid out by where your own ship stood in the LAST picture. On a
## slow machine a ship flying past has moved under it since: now that the camera
## stands, look again and lay it out once more, in the same picture.
func _keep_off_own() -> void:
	# At a gun and in the control room too no name of a place lies on your own ship:
	# JUMP > Morqutir ran across it with TAB (29 Dec).
	if mine != null and controller._pilot_hud != null and _rects[0].size.x > 0.0 and Engine.get_process_frames() - Clarity.own_ship_frame > 1:
		var own = controller._pilot_hud._ship_rect(mine, [_cams[0], _rects[0], _subs[0].get_visible_rect().size])
		Clarity.own_ship_rect = own if own != null else Rect2()
		Clarity.own_ship_frame = Engine.get_process_frames()
	if not Clarity.simple() or _rects[1].size.x <= 0.0 or mine == null or controller._pilot_hud == null:
		return
	var now = controller._pilot_hud._ship_rect(mine, [_cams[0], _rects[0], _subs[0].get_visible_rect().size])
	if now == null or not _rects[1].intersects(now):
		return
	Clarity.own_ship_rect = now
	_layout(_windows_now())
	Clarity.card_windows = windows()


func _windows_now() -> int:
	return 0 if Clarity.sheet_bare else maxi(cards.size(), int(not _blast.is_empty()))


## Screen rects of the target windows that are there, also one that is still
## fading out after its ship is gone.
func windows() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if visible:
		for k in range(1, _holders.size()):
			if _holders[k].visible:
				out.append(Rect2(_holders[k].position, _holders[k].size * _holders[k].scale))
	return out


## The SIMPLE target window opens softly, and fades with a ship that is gone
## instead of cutting to the next one (vision 23 Dec, flash guard). A target
## the player changes himself shows at once: gunners aim through it.
const WINDOW_FADE := 0.35
var _win_ship: Node = null
var _win_alive := false
var _win_died := false
var _win_a := 0.0   # 0 closed .. 1 fully there

## The ship you had locked blows up: the window stays on it until the great blast
## is over (vision, 28 Dec: at 600 m there is nothing else to see it by). Only the
## picture and the name; a new lock takes the window at once.
const BLAST_LOOK := 1.5       # s after the blast
const BLAST_WIDE := 1.35      # times as far away by then, so that the fire fits
const BLAST_LATE := 0.4       # s the news of the blast may come after the ship's end
var _blast := {}              # ArtFx.blast_of it, {} = none
var _blast_id := 0
var _blast_name := ""
var _blast_wait := 0.0
var _blast_out := false       # it is over: the window fades with its last picture


## True while the window is taken by a ship that blows up.
func _on_blast(delta: float, step: float) -> bool:
	if _blast_id == 0:
		return false
	var next = arena.ships.get(mine.target_id) if mine != null else null
	if next != null and next.alive and next.ship_id != _blast_id:
		_blast_id = 0
		_blast = {}
		return false
	if not _blast_out:
		_blast = ArtFx.blast_of(_blast_id)
		_blast_wait -= delta
		_blast_out = _blast_wait <= 0.0 if _blast.is_empty() else Defs.game_time() > _blast.blast + BLAST_LOOK
	if _blast_out:
		_blast = {}
		_win_a = maxf(0.0, _win_a - step)
		if _win_a <= 0.0:
			_blast_id = 0
	cards = []
	_win_ship = null
	_win_died = false
	_holders[1].modulate.a = _win_a
	return true


func _place_blast_camera(delta: float) -> void:
	var line := (ArtFx.blast_place(_blast) - Smooth.pos(mine)).normalized()
	if _rects[1].size.x <= 0.0 or line == Vector3.ZERO:
		return
	var b := _side_basis(1, line, delta)
	var k := smoothstep(0.0, 1.0, (Defs.game_time() - _blast.since) / maxf(ArtFx.burn_secs(_blast) + 0.4, 0.1))
	var d := _fit_dist(1, _blast.r) * lerpf(1.0, BLAST_WIDE, k)
	_cams[1].fov = FOV
	_cams[1].global_transform = Transform3D(b, ArtFx.blast_place(_blast) + b.z * d)
	_cams[1].near = maxf(0.05, d - _blast.r * 4.0)
	_cams[1].far = minf(Clarity.far(), d + maxf(_blast.r * 6.0, 300.0))
	_cams[1].environment = Clarity.panel_env(get_viewport().world_3d)


func _blast_card(font: Font) -> void:
	var hr := _card_last
	draw_rect(Rect2(hr.position, Vector2(hr.size.x, 34.0)), Color(0.02, 0.03, 0.06, 0.9 * _win_a))
	_card_frame(hr, 0.0, _win_a)
	_label(font, hr.position + Vector2(12, 24), _blast_name, Color(1, 1, 1, _win_a), 18)

func _fade_window(delta: float) -> void:
	if not Clarity.simple():
		_win_ship = null
		_win_a = 0.0
		# This picture does not fade. It stayed as clear as the small window had been
		# left: [Z] at a gun showed the target's marks and no ship (29 Dec).
		_holders[1].modulate.a = 1.0
		return
	if not is_instance_valid(_win_ship):
		_win_ship = null
	var want: Node = cards[0] if not cards.is_empty() else null
	# The Exchange's page and the yard never lie half on it: whole or not at all.
	var paged: bool = Clarity.modal_rect.has_area() and Clarity.modal_rect.intersects(_card_last)
	if Clarity.sheet_bare or Clarity.map_open or paged:   # an open map and its notes stand there
		_win_ship = null
		want = null
	if Clarity.map_open or paged:
		cards = []
		_win_a = 0.0
	elif _gone_ship() != null and not Clarity.sheet_bare and (mine.cloak_lock > 0 or want == null):
		cards = []
		_win_ship = _gone_ship()
		_win_alive = true
		_win_a = 1.0
		_holders[1].modulate.a = 1.0
		return
	var step := delta / WINDOW_FADE
	if _win_ship != null and _win_alive and not _win_ship.alive:
		_win_died = true   # killed while you looked, wreck or not: it fades, then the next one
		if _lock_a > 0.5 and _win_a >= 1.0:
			_blast_id = _win_ship.ship_id
			_blast_name = _win_ship.mark_title()
			_blast_wait = BLAST_LATE
			_blast_out = false
	if _on_blast(delta, step):
		return
	if want != _win_ship:
		var gone: bool = _win_ship != null and (want == null or _win_died or not (_win_ship.alive or Hulk.is_wreck(_win_ship)))
		if gone and _win_a > 0.0 and Clarity.here(_win_ship):
			_win_a = maxf(0.0, _win_a - step)
			cards = [_win_ship]
		else:
			if want != null and (_win_ship == null or gone):
				_win_a = 0.0
			_win_ship = want
			_win_died = false
	_win_alive = _win_ship != null and _win_ship.alive
	if want == _win_ship and want != null:
		_win_a = minf(1.0, _win_a + step)
	elif want == null and _win_ship == null:
		_win_a = maxf(0.0, _win_a - step)
	_holders[1].modulate.a = _win_a


var _main_off := false

## Space-local: a target that leaves the system vanishes from every view
## (other systems are not drawn). Say where it went instead of a blank
## (galaxy-variety's ask): through a wormhole if it was at an open mouth.
var _tw_id := 0
var _tw_sys := -1
var _tw_pos := Vector3.ZERO

func _watch_target_leave() -> void:
	var g = arena.get("galaxy")
	if g == null or mine == null or not is_instance_valid(mine):
		_tw_id = 0
		return
	var t = arena.ships.get(mine.target_id)
	if t == null or not is_instance_valid(t) or not (t.alive or t.wreck >= 0.0):
		_tw_id = 0
		return
	var sy: int = g.ship_system(t)
	if t.ship_id == _tw_id and sy != _tw_sys and _tw_sys >= 0 and sy >= 0:
		var worm := false
		for w in g.open_wormholes():
			for k in [["a", "pos_a"], ["b", "pos_b"]]:
				if int(w[k[0]]) == _tw_sys and (w[k[1]] as Vector3).distance_to(g.local_of(_tw_pos)) < 900.0:
					worm = true
		var where: String = g.system(sy).name
		controller._show_notice("TARGET %s %s   (it is out of reach here)" % ["ENTERED A WORMHOLE TO" if worm else "JUMPED TO", where.to_upper()])
	_tw_id = t.ship_id
	_tw_sys = sy
	_tw_pos = t.global_position

func _cover_main(off: bool) -> void:
	if off == _main_off:
		return
	_main_off = off
	get_viewport().disable_3d = off
	if off:
		RenderingServer.set_default_clear_color(Color.BLACK)   # the thin gaps between views


func _exit_tree() -> void:
	_cover_main(false)


## AUTO view: a fight is on while an enemy is within weapon range or shots
## come at you, and for FIGHT_HOLD seconds after. Gunners then get BATTLE.
const FIGHT_HOLD := 8.0
var _fight_until := 0.0

func _auto_state(seat: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if mine != null:
		if not controller._fx.shooters.is_empty():
			_fight_until = now + FIGHT_HOLD
		else:
			for id in arena.ships:
				var s = arena.ships[id]
				if not Clarity.here(s):
					continue
				if s.alive and s.team != mine.team and s.visible \
						and s.global_position.distance_to(mine.global_position) - s.radius <= Defs.LOCK_MAX_RANGE:
					_fight_until = now + FIGHT_HOLD
					break
	Clarity.fighting = now < _fight_until
	Clarity.auto_battle = Clarity.fighting and seat != "" and seat != "helm"


## Sight radius (G): ships beyond it are simply not there for you. Planets,
## rocks and dust stay. Wrecks and hulls in other systems fall out the same way.
func _apply_sight() -> void:
	var me: Dictionary = controller.my()
	var own = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	if own == null and is_instance_valid(controller.dead_watch):
		own = controller.dead_watch   # dead: see what the watched ship sees
	for id in arena.ships:
		var s = arena.ships[id]
		var on := Clarity.in_sight(own, s)
		if s.visible != on:
			s.visible = on


## Which enemies get a card, by relevance: the locked ship, ships with shots
## on the way to you, then the nearest. Never more than three.
func _pick_cards() -> void:
	cards.clear()
	more = 0
	if mine == null:
		return
	var locked = arena.ships.get(mine.target_id)
	var scored := []
	for id in arena.ships:
		var s = arena.ships[id]
		if not Clarity.here(s):
			continue
		var wreck: bool = Hulk.is_wreck(s) and s == locked   # a window only for the wreck you chose
		if not wreck and (not s.alive or s.team == mine.team):
			continue
		# Galaxy match: never a card for what your sensors don't see (a lock
		# on a ship 40 km away in another system shows nothing useful).
		if arena.galaxy and not wreck and not id in arena.galaxy.contacts.get(mine.team, []):
			continue
		# Sight radius: ships beyond it are not seen at all.
		if not Clarity.in_sight(mine, s):
			continue
		var d: float = s.global_position.distance_to(mine.global_position)
		var score := d
		if s == locked:
			score -= 100000.0
		elif controller.watched() != null:
			continue   # a watcher's window is the pilot's target and nothing else (vision, 28 Dec)
		elif controller._fx.shooters.has(id):
			score -= 10000.0
		elif d > CARD_RANGE or Sides.harmless(s):   # (a trader comes below, after any foe)
			continue
		scored.append([score, id])
	scored.sort()
	if scored.is_empty():
		if controller.watched() != null:
			return
		# Nothing near: still show the nearest enemy anywhere.
		var best = null
		var bd := INF
		for id in arena.ships:
			var s = arena.ships[id]
			if not Clarity.here(s):
				continue
			# Any foe before a trader, also one far off (controls, 29 Dec: a trader at 825 m
			# stood there with an enemy nearer).
			var far: float = s.global_position.distance_to(mine.global_position) + (100000.0 if Sides.harmless(s) else 0.0)
			if s.alive and s.team != mine.team and Clarity.in_sight(mine, s) and far < bd:
				# Galaxy match: only what your team's sensors see in this system.
				if arena.galaxy and not id in arena.galaxy.contacts.get(mine.team, []):
					continue
				bd = far
				best = s
		if best:
			cards.append(best)
		return
	var cap := MAX_CARDS if Clarity.eff() == Clarity.View.BATTLE else 1
	for k in scored.size():
		if k < cap:
			cards.append(arena.ships[scored[k][1]])
		else:
			more += 1


func _side_basis(i: int, line: Vector3, delta: float) -> Basis:
	# Screen X runs along the line of fire; the camera looks down onto the
	# system plane from the side.
	var up := Vector3.UP
	if absf(line.dot(up)) > 0.95:
		up = mine.global_basis.y
		if absf(line.dot(up)) > 0.95:   # straight over a level ship: its nose is up in the picture
			up = -mine.global_basis.z
	var y := (up - line * line.dot(up)).normalized()
	var want := Basis(line, y, line.cross(y)).rotated(line, -TILT).orthonormalized()
	if i >= 1:
		want = want.rotated(y, -SWING).orthonormalized()
	var k := clampf(1.0 - exp(-delta * 5.0), 0.0, 1.0)
	_bases[i] = Basis(_bases[i].get_rotation_quaternion().slerp(want.get_rotation_quaternion(), k)).orthonormalized()
	return _bases[i]


func _reset_inspect(i: int) -> void:
	_cz[i] = 1.0
	_cyaw[i] = 0.0
	_cpitch[i] = 0.0
	_cfocus[i] = Vector3.ZERO
	_cfocus_want[i] = Vector3.ZERO


func inspected(i: int) -> bool:
	return _cz[i] > 1.01 or absf(_cyaw[i]) > 0.01 or absf(_cpitch[i]) > 0.01


## Wheel over a card (or Shift + wheel anywhere): zoom toward the part under
## the cursor. Middle drag or Shift + right drag over a card: turn around the
## ship. Middle click: back to the normal view.
func _input(event: InputEvent) -> void:
	if MatchBuilder.showing() or not visible or cards.is_empty():
		return
	var mp := get_viewport().get_mouse_position()
	var over := _view_at(mp)
	if over >= 1 and over - 1 >= cards.size():
		over = -1
	if event is InputEventMouseButton:
		var wheel: bool = event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]
		if wheel and event.pressed and (over >= 1 or event.shift_pressed):
			var i: int = over if over >= 1 else 1
			var zin: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
			_cz[i] = clampf(_cz[i] * (1.18 if zin else 1.0 / 1.18), 1.0, ZOOM_MAX)
			var s: Node = cards[i - 1]
			if zin and over == i and hover_ship == s and hover_tile >= 0:
				_cfocus_want[i] = s.cell_pos(hover_tile)
			elif _cz[i] <= 1.01:
				_cfocus_want[i] = Vector3.ZERO
			get_viewport().set_input_as_handled()
			return
		var orbit_btn: bool = event.button_index == MOUSE_BUTTON_MIDDLE or (event.button_index == MOUSE_BUTTON_RIGHT and event.shift_pressed)
		if orbit_btn and event.pressed and over >= 1:
			_orbit_view = over
			_orbit_moved = 0.0
			get_viewport().set_input_as_handled()
			return
		if orbit_btn and not event.pressed and _orbit_view >= 1:
			if _orbit_moved < 4.0 and event.button_index == MOUSE_BUTTON_MIDDLE:
				_reset_inspect(_orbit_view)
			_orbit_view = -1
			get_viewport().set_input_as_handled()
			return
	elif event is InputEventMouseMotion and _orbit_view >= 1:
		_orbit_moved += event.relative.length()
		_cyaw[_orbit_view] -= event.relative.x * 0.008
		_cpitch[_orbit_view] = clampf(_cpitch[_orbit_view] - event.relative.y * 0.006, -1.35, 1.35)
		get_viewport().set_input_as_handled()


## Camera distance so a ship of radius r fits the view below its title bar.
func _fit_dist(i: int, r: float) -> float:
	var rs := _rects[i].size
	var aspect := rs.x / maxf(rs.y, 1.0)
	var t := tan(deg_to_rad(FOV) / 2.0)
	var by_w := r * FIT / (t * aspect)
	var by_h := r * FIT * 0.85 / t * (rs.y / maxf(rs.y - TITLE_H, 1.0))
	return maxf(by_w, by_h)


func _place_cameras(delta: float, seat: String) -> void:
	if not _cams.is_empty() and _cams[0]:
		_cams[0].far = Clarity.far()   # space-local: sized to the viewed system (perf, stage B)
		_cams[0].near = Clarity.NEAR_OUTSIDE
	if mine == null:
		# Dead: every view watches the middle of the arena.
		var t := Time.get_ticks_msec() / 6000.0
		for c in _cams:
			c.global_position = Vector3(cos(t) * 260, 90, sin(t) * 260)
			c.look_at(Vector3.ZERO, Vector3.UP)
		return
	var k := clampf(delta * 8.0, 0.0, 1.0)
	# Cards: side-on on each card's ship.
	for c in cards.size():
		var s: Node = cards[c]
		var i := c + 1
		if _rects[i].size.x <= 0.0:
			continue
		var line: Vector3 = (Smooth.pos(s) - Smooth.pos(mine)).normalized()
		if line == Vector3.ZERO:
			continue   # the frame you take a ship its card still shows it, now yours
		var b := _side_basis(i, line, delta)
		if _cship[i] != s.ship_id:
			_reset_inspect(i)
			_cship[i] = s.ship_id
		# Your own turn and zoom on top of the side-on view.
		b = b.rotated(Vector3.UP, _cyaw[i]).orthonormalized()
		b = b.rotated(b.x.normalized(), _cpitch[i]).orthonormalized()
		_cfocus[i] = _cfocus[i].lerp(_cfocus_want[i], clampf(delta * 6.0, 0.0, 1.0))
		var centre: Vector3 = Smooth.xf(s) * _cfocus[i]
		_cams[i].fov = FOV
		var cd: float = _fit_dist(i, s.radius) / _cz[i]
		_cams[i].global_transform = Transform3D(b, centre + b.z * cd)
		# Clip whatever sits between the camera and this ship (a station
		# behind a small buoy filled the window with its hull, QA r5).
		# Only the slice around the target: a station wrapped round a small
		# buoy otherwise fills the window with its hull (QA r5/r6).
		var crowded := false
		for oid in arena.ships:
			var o = arena.ships[oid]
			if not Clarity.here(o):
				continue
			if o != s and o.alive and Smooth.pos(o).distance_to(Smooth.pos(s)) < o.radius + s.radius * 3.0 + 20.0:
				crowded = true
				break
		_cams[i].near = maxf(0.05, cd - s.radius * (1.15 if crowded else 1.6))
		# The window is a panel: only what is near the target is drawn, on
		# a dark ground (no star, world or bright cloud behind it).
		_cams[i].far = (cd + s.radius * 1.6 + 40.0) if crowded else minf(Clarity.far(), cd + maxf(s.radius * 6.0, 300.0))
		_cams[i].environment = Clarity.panel_env(get_viewport().world_3d)
	if not _blast.is_empty():
		_place_blast_camera(delta)
	# Your ship.
	var r: float = mine.radius
	if Clarity.eff() == Clarity.View.DUEL and seat != "helm":
		var line0: Vector3 = (Smooth.pos(target) - Smooth.pos(mine)).normalized() if target else -Smooth.xf(mine).basis.z
		var b0 := _side_basis(0, line0, delta)
		_cams[0].fov = FOV
		_cams[0].h_offset = 0.0
		_cams[0].v_offset = 0.0
		var rr: float = maxf(r, target.radius) if target else r
		_cams[0].global_transform = Transform3D(b0, Smooth.pos(mine) + b0.z * _fit_dist(0, rr) * controller._zoom)
	elif seat == "helm":
		# Behind and above, tipped down a little, so the ship sits just
		# below the middle and clear of the panels.
		# Pilot camera (controls thread): level horizon, see player_controller.pilot_cam.
		_cams[0].global_transform = controller.pilot_cam(mine, delta)
		_cams[0].fov = controller.pilot_fov(70.0)
		# Slide your ship right, clear of the ship map bottom left; far things
		# (the aim point, the target) barely move.
		_cams[0].h_offset = 0.0 if Clarity.simple() else -r * 0.45 * controller._zoom * (1.0 - controller.pair_blend())
		_cams[0].v_offset = 0.0
	else:
		# Gunner deck: behind and above your ship, looking at the enemies on
		# the cards, so the whole fight is in front of you.
		var focus: Vector3 = Smooth.pos(mine) - Smooth.xf(mine).basis.z * 120.0
		if not cards.is_empty():
			focus = Vector3.ZERO
			for s in cards:
				focus += Smooth.pos(s)
			focus /= cards.size()
			focus = focus.lerp(Smooth.pos(cards[0]), 0.5)
		var to: Vector3 = focus - Smooth.pos(mine)
		var dir: Vector3 = to.normalized() if to.length() > 1.0 else -Smooth.xf(mine).basis.z
		var up: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Smooth.xf(mine).basis.y
		var pos: Vector3 = Smooth.pos(mine) - dir * r * 4.6 * controller._zoom + up * r * 1.7 * controller._zoom
		var want := Transform3D(Basis.IDENTITY, pos).looking_at(focus, up)
		_deck_xform = Transform3D(_deck_xform.basis.slerp(want.basis, k).orthonormalized(), pos)
		_cams[0].global_transform = _deck_xform
		_cams[0].fov = 46.0
		# Slide the picture so your ship sits right of and above your ship
		# map (bottom left); matters for big ships that would hide under it.
		_cams[0].h_offset = 0.0 if Clarity.simple() else -r * 0.55 * controller._zoom
		_cams[0].v_offset = 0.0 if Clarity.simple() else -r * 0.45 * controller._zoom
		if Clarity.simple():
			_cams[0].fov = 62.0


# --- Cursor aiming --------------------------------------------------------------

func cursor_aims(seat: String) -> bool:
	return visible and seat != "" and seat != "helm" and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED


func _view_at(p: Vector2) -> int:
	# Last first: in SIMPLE the target window lies on top of the big view.
	for k in VIEWS:
		var i: int = VIEWS - 1 - k
		if _rects[i].size.x > 0.0 and _rects[i].has_point(p):
			return i
	return -1


func _update_hover(me: Dictionary) -> void:
	hover_ship = null
	hover_tile = -1
	hover_card = -1
	hit_tile = -1
	hit_shield = false
	aim_point = null
	var seat: String = me.get("seat", "")
	if mine == null:
		return
	var mp := get_viewport().get_mouse_position()
	var i := _view_at(mp)
	if i >= 1 and i - 1 < cards.size() and mp.y - _rects[i].position.y < (SIMPLE_TITLE_H if Clarity.simple() else TITLE_H):
		hover_card = i - 1
		return
	if not cursor_aims(seat) or i < 0:
		return
	_aim_view = i
	var cam := _cams[i]
	var local := (mp - _rects[i].position) * (Vector2(_subs[i].size) / _rects[i].size)   # rays count drawn pixels, places on the screen the layout's
	var o := cam.project_ray_origin(local)
	var d := cam.project_ray_normal(local)
	# On a card: that card's ship. In the big view: any enemy the ray meets.
	var candidates := []
	if i >= 1 and i - 1 < cards.size():
		candidates.append(cards[i - 1])
	else:
		# Friendly fire is real: allies can be aimed at too (with a warning).
		for id in arena.ships:
			var s = arena.ships[id]
			if not Clarity.here(s):
				continue
			if s.alive and s != mine and s.visible:
				candidates.append(s)
	var best_t := INF
	for s in candidates:
		var hit := ray_tile(s, o, d)
		if not hit.is_empty() and hit[1] < best_t:
			best_t = hit[1]
			hover_ship = s
			hover_tile = hit[0]
	var point: Vector3
	if hover_ship:
		point = hover_ship.global_transform * hover_ship.cell_pos(hover_tile)
		# From where you are, does the shot reach that tile, or does
		# something in front (or a shield arc facing you) take it first?
		var fdir: Vector3 = (point - mine.global_position).normalized()
		var from: Vector3 = point - fdir * (hover_ship.radius * 2.0 + 3.0)
		hit_tile = hover_ship.raycast_module(from, point + fdir * 0.4 * hover_ship.CELL)
		hit_shield = hover_ship.shield_arc_for(mine.global_position, 0.05, point) >= 0   # physical caps: test the real line
	else:
		# Free fire: at the depth of the card's ship, or of the primary target.
		var center: Vector3 = mine.global_position - mine.global_basis.z * 150.0
		if i >= 1 and i - 1 < cards.size():
			center = cards[i - 1].global_position
		elif target:
			center = target.global_position
		var p = Plane(cam.global_basis.z, center).intersects_ray(o, d)
		point = p if p != null else o + d * 200.0
	var speed: float = controller._markers._seat_speed(mine, seat)
	var lead := Vector3.ZERO
	var moving: Node = hover_ship
	if moving == null and i >= 1 and i - 1 < cards.size():
		moving = cards[i - 1]
	if moving and speed > 0.0:
		lead = (moving.velocity - mine.velocity) * (mine.global_position.distance_to(point) / speed)
	aim_point = point + lead


## [module index, distance] of the first alive tile a ray meets, or [].
static func ray_tile(ship: Node, origin: Vector3, dir: Vector3) -> Array:
	var inv: Transform3D = ship.global_transform.affine_inverse()
	var o := inv * origin
	var d := (inv.basis * dir).normalized()
	var best := -1
	var best_t := INF
	for i in ship.cells.size():
		if ship.hp[i] <= 0.0:
			continue
		var c: Vector3 = ship.cell_pos(i)
		var half: Vector3 = Vector3(ship.sizes[i]) * 0.5 * ship.CELL
		var t := _ray_box(o, d, c - half, c + half)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = i
	return [] if best < 0 else [best, best_t]


static func _ray_box(o: Vector3, d: Vector3, lo: Vector3, hi: Vector3) -> float:
	var tmin := -INF
	var tmax := INF
	for a in 3:
		if absf(d[a]) < 1e-6:
			if o[a] < lo[a] or o[a] > hi[a]:
				return -1.0
			continue
		var t1 := (lo[a] - o[a]) / d[a]
		var t2 := (hi[a] - o[a]) / d[a]
		tmin = maxf(tmin, minf(t1, t2))
		tmax = minf(tmax, maxf(t1, t2))
	if tmax < maxf(tmin, 0.0):
		return -1.0
	return maxf(tmin, 0.0)


# --- Overlay ----------------------------------------------------------------------

func _project(i: int, world: Vector3) -> Variant:
	var cam := _cams[i]
	if cam.is_position_behind(world):
		return null
	var hr := _rects[i]
	return hr.position + cam.unproject_position(world) * (hr.size / _subs[i].get_visible_rect().size)


## Marks of the world never lie on the target window (vision, 28 Dec: a corner of
## the target's bracket stood inside its frame): its picture once more over all
## that was drawn so far, then come its own words and marks.
func _cover_marks() -> void:
	if _holders[1].visible and _win_a > 0.0 and _holders[1].size.x > 0.0:
		draw_texture_rect(_subs[1].get_texture(), Rect2(_holders[1].position, _holders[1].size), false, Color(1, 1, 1, _win_a))


## Is this place of the big view under a window?
func _under_window(p: Vector2) -> bool:
	return range(1, VIEWS).any(func(k: int) -> bool: return _rects[k].size.x > 0.0 and _rects[k].has_point(p))


func _draw() -> void:
	if not visible:
		return
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(_rects[0].end.x, 0, 4.0, size.y), Color.BLACK)
	if mine == null:
		return
	fire_marked.clear()
	off_drawn.clear()
	_sign_at = pod_marks   # of the last frame: _ship_parts comes before the sign
	pod_marks = []
	fire_edged.clear()
	fire_words_at.clear()
	if Clarity.simple():
		_ship_parts(0, mine, font)
		if not Clarity.map_open:   # a name stuck out from under the map's notes
			_simple_marks(font)
			pod_marks = SawOrder.draw(self, arena, mine, str(controller.my().get("seat", "")), _cams[0], _rects[0].grow(-24.0))
			Outside.signs(self, func(w): return _project(0, w), _rects[0], arena, mine)
		_cover_marks()
		if not cards.is_empty() and _rects[1].size.x > 0.0:
			_simple_card(font)
		elif _gone_ship() != null and _win_a > 0.0:
			_gone_card(font, _gone_ship())
		elif _blast_id != 0 and _win_a > 0.0:
			_blast_card(font)
		elif _win_a > 0.0:
			_card_frame(_card_last, _lock_a, _win_a)
	else:
		# Your ship's view: your parts and facing, brackets on every other ship.
		_ship_parts(0, mine, font)   # (no arrow for its nose: nobody could say what it meant, vision, 29 Dec)
		_brackets(font)
		_last_seen(font)
		_own_header(font)
		for c in cards.size():
			if _rects[c + 1].size.x > 0.0:
				_card(c, font)
	_sensed()
	_shooters(font)
	fire_drawn += 1
	if not Clarity.simple():
		Outside.signs(self, func(w): return _project(0, w), _rects[0], arena, mine)
	if idle_rect.size.x > 0.0 and arena.get("galaxy") == null:
		var c := idle_rect.get_center()
		draw_rect(idle_rect, Color(0.02, 0.03, 0.06, 0.6))
		for k in 3:
			var t: String = ["NO CONTACTS", "No enemy in sensor range (%.1f km)." % (Globe.SENSOR_RANGE / 1000.0), "Enemies appear here as cards when they come close or shoot at you."][k]
			var fs: int = [22, 15, 15][k]
			_label(font, c + Vector2(-font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x / 2.0, -20.0 + k * 26.0), t, Color(1, 1, 1, 0.8 if k == 0 else 0.6), fs)
	# Hovered tile, in every view that shows it, so a click on a card is
	# visibly the same tile on the real ship in the big view.
	if hover_ship and hover_tile >= 0 and BattleStations.no_part(mine, hover_ship):
		note_said = BattleStations.SMALL_WORDS   # no part of it to point at: no box, no "mark for crew"
		if _aim_view >= 0:
			var at := get_viewport().get_mouse_position() + Vector2(18, 24)
			at.x = clampf(at.x, 8.0, maxf(8.0, size.x - font.get_string_size(note_said, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x - 8.0))
			_label(font, at, note_said, Color.WHITE, 14)
	elif hover_ship and hover_tile >= 0:
		var world: Vector3 = hover_ship.global_transform * hover_ship.cell_pos(hover_tile)
		for i in VIEWS:
			if _rects[i].size.x <= 0.0:
				continue
			var p = _project(i, world)
			if p == null or not _rects[i].has_point(p):
				continue
			var r := _tile_px(i, hover_ship) * 0.6 + 4.0
			var covered: bool = hit_tile >= 0 and hit_tile != hover_tile
			if covered:
				_dashed_box(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), Color(1, 1, 1, 0.8))
				# The tile that will really take the shot from where you are.
				var hw: Vector3 = hover_ship.global_transform * hover_ship.cell_pos(hit_tile)
				var hp2 = _project(i, hw)
				if hp2 != null:
					draw_rect(Rect2(hp2 - Vector2(r, r), Vector2(r, r) * 2.0), Color(1, 1, 1), false, 3.0)
					draw_line(hp2, p, Color(1, 1, 1, 0.5), 1.5)
			else:
				draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), Color(1, 1, 1), false, 2.0)
			if i == _aim_view:
				var boxes := [Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0)]
				if covered and _project(i, hover_ship.global_transform * hover_ship.cell_pos(hit_tile)) != null:
					boxes.append(Rect2(_project(i, hover_ship.global_transform * hover_ship.cell_pos(hit_tile)) - Vector2(r, r), Vector2(r, r) * 2.0))
				var frac: float = hover_ship.hp[hover_tile] / hover_ship.max_hp[hover_tile]
				var note := "click: fire   right click: mark for crew"
				if covered:
					note = "COVERED from where you are: hits %s first" % Clarity.part_name(hover_ship.types[hit_tile]).to_upper()
				if hit_shield:
					note = ("SHIELD facing you takes it first.  " if not covered else "SHIELD first, then %s.  " % Clarity.part_name(hover_ship.types[hit_tile]).to_upper()) + "Move around it or break the arc"
				# Behind armour wherever you stand: that before all else, for moving
				# round is what the other two advise.
				var deep: String = deep_words.of(hover_ship, hover_tile, mine.global_position) if hover_ship.team != mine.team else ""
				var shut := VaultWords.line(hover_ship, hover_tile, arena, mine.team)
				if deep != "":
					note = deep
				elif shut != "":
					note = shut
				note_said = note
				# Keep the text inside the view: flip to the left side if needed.
				var nw := font.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
				# Right of the part, else left of it, else under it: never over the two
				# boxes that say what you point at and what takes the shot.
				var head := "%s  %d %%" % [VaultWords.part_name(hover_ship, hover_tile, arena), roundi(frac * 100)]
				note_boxes = boxes
				note_rect = note_place(Vector2(maxf(nw, font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x), 42.0), boxes, _rects[i])
				var lx := note_rect.position.x
				var ly := note_rect.position.y + 17.0
				_label(font, Vector2(lx, ly), head, Color.WHITE, 18)
				_label(font, Vector2(lx, ly + 20), note, Color(1, 1, 1, 0.85) if (covered or hit_shield or deep != "" or shut != "") else Color(1, 1, 1, 0.7), 14)
	# Pilot: where the nose guns point, at the target's distance.
	window_ring = false
	if controller.my().get("seat", "") == "helm" and not Clarity.sheet_no_aim:
		var reach: float = mine.global_position.distance_to(target.global_position) if target else 150.0
		var nose: Vector3 = mine.global_position - mine.global_basis.z * reach
		for i in VIEWS:
			if _rects[i].size.x <= 0.0:
				continue
			var np = _project(i, nose)
			# The big view's ring never lies on a window: side on it stood in the
			# target's picture, where it pointed at nothing (vision, 28 Dec).
			if i == 0 and np != null and _under_window(np):
				continue
			if np != null and _rects[i].has_point(np):
				# As wide as the bolts scatter there, so what it covers is where they
				# go (vision 23 Dec); never so small that it is lost.
				var edge = _project(i, nose + _cams[i].global_basis.x * reach * tan(mine.pilot_scatter()))
				var ring := maxf(6.0, np.distance_to(edge) if edge != null else 0.0)
				pilot_ring = ring if i == 0 else pilot_ring
				if i == 0:   # nothing is ever written over where your guns fire (vision, 28 Dec)
					Clarity.nose_ring = Rect2(global_position + np, Vector2.ZERO).grow(ring + 9.0)
					Clarity.nose_ring_frame = Engine.get_process_frames()
				# In a window only where your guns do reach it: below an Outpost it
				# stood in empty space and read as misplaced (vision, 28 Dec).
				if i > 0:
					if not _nose_meets():
						continue
					window_ring = true
				# Dark first: on a white star the pale ring was gone (vision).
				# In a window only what lies on its picture: it crossed the title
				# and the line about its clone cockpit.
				var words := 26 if target != null and target.cloak == Cloak.FADING else 0   # they stand under the title
				var pic := _rects[i] if i == 0 else Rect2(_rects[i].position + Vector2(3, 35 + words), _rects[i].size - Vector2(6, 38 + words + (0 if station_said == "" else 36)))
				for w in [[Color(0, 0, 0, 0.75), 5.0, 1.5], [Color(0.75, 0.95, 1.0, 0.95), 2.0, 0.0]]:
					if pic.encloses(Rect2(np, Vector2.ZERO).grow(ring + 8.0)):
						draw_arc(np, ring, 0, TAU, 48, w[0], w[1])
					else:
						for k in 48:
							var a0: Vector2 = np + Vector2.from_angle(TAU * k / 48.0) * ring
							var a1: Vector2 = np + Vector2.from_angle(TAU * (k + 1) / 48.0) * ring
							if pic.has_point(a0) and pic.has_point(a1):
								draw_line(a0, a1, w[0], w[1])
						continue
					for sx: float in [-1.0, 1.0]:
						draw_line(np + Vector2((ring + 6.0 + w[2]) * sx, 0), np + Vector2((ring - 4.0 - w[2]) * sx, 0), w[0], w[1])
	# Aim point, in the view you point in and in the big view.
	if aim_point != null and controller.my().get("seat", "") != "helm":
		for i in [0, _aim_view]:
			var ap = _project(i, aim_point)
			if ap != null and _rects[i].has_point(ap) and not (i == 0 and _under_window(ap)):
				draw_arc(ap, 7.0, 0, TAU, 16, Color(0, 0, 0, 0.7), 4.0)
				draw_arc(ap, 7.0, 0, TAU, 16, Clarity.TARGET, 2.0)
	# Aiming at a friendly ship: say so at the cursor (friendly fire is real).
	if hover_ship and mine and hover_ship.team == mine.team:
		var mp := get_viewport().get_mouse_position()
		var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 110.0)
		var txt := "FRIENDLY: %s - you will hit them" % hover_ship.display_name()
		var tri := mp + Vector2(22, -22)
		draw_colored_polygon(PackedVector2Array([tri + Vector2(0, -11), tri + Vector2(10, 8), tri + Vector2(-10, 8)]), Color(1, 1, 1, pulse))
		draw_string(font, tri + Vector2(-2, 6), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.BLACK)
		_label(font, tri + Vector2(16, 6), txt, Color(1, 1, 1, pulse), 17)


## The Slug's sight (Skill.sensed): the ROOM an enemy is in, on your locked
## target only, in the main view and on its card (vision, 23 Dec). It never
## glides: a room left behind fades for half a second, the new one is there.
const SEEN_FADE := 500.0   # ms
var _seen_rooms := {}      # part -> [people, ms last sensed]
var _seen_ship := 0


func _sensed() -> void:
	var s: Node = arena.ships.get(int(mine.target_id))
	if s == null or int(s.ship_id) != _seen_ship:
		_seen_rooms = {}
		_seen_ship = int(s.ship_id) if s else 0
	if s == null or not s.alive or not s.visible or not Clarity.fog_sees(mine.global_position, s):
		return
	var now := float(Time.get_ticks_msec())
	var on: Dictionary = arena.sensed.get(s.ship_id, {}) if arena.get("sensed") else {}
	for part: int in on:
		_seen_rooms[part] = [on[part], now]
	for i in VIEWS:
		if _rects[i].size.x <= 0.0 or _tile_px(i, s) < 2.0:
			continue
		var marks := []   # [outline, middle, people, strength]
		for part: int in _seen_rooms.keys():
			var a := 1.0 - (now - float(_seen_rooms[part][1])) / SEEN_FADE
			if a <= 0.0 or part >= s.types.size():
				_seen_rooms.erase(part)
				continue
			var outline := _room_outline(i, s, part)
			if outline.is_empty():
				continue
			var mid := DoorMark.box_of(outline).get_center()
			if i == 0 and _under_window(mid):
				continue
			# Far away two rooms lie on top of each other: one figure, both counts.
			var joined := false
			for m in marks:
				if mid.distance_to(m[1]) < DoorMark.SEEN_LEAST * 0.8:
					m[2] += _seen_rooms[part][0]
					m[3] = maxf(m[3], a)
					joined = true
					break
			if not joined:
				marks.append([outline, mid, _seen_rooms[part][0], a])
		for m in marks:
			if _rects[i].has_point(m[1]):
				DoorMark.room_seen(self, m[0], m[2], m[3])


## A room's outline as view i shows it, [] = behind the camera.
func _room_outline(i: int, s: Node, part: int) -> PackedVector2Array:
	var half := Vector3(s.sizes[part]) * Unit.CELL * 0.5
	var out := PackedVector2Array()
	for k in 8:
		var c = _project(i, s.global_transform * (s.cell_pos(part) + half * Vector3(1 if k & 1 else -1, 1 if k & 2 else -1, 1 if k & 4 else -1)))
		if c == null:
			return PackedVector2Array()
		out.append(c)
	out = Geometry2D.convex_hull(out)
	out.remove_at(out.size() - 1)   # it repeats the first
	return out


func _tile_px(i: int, ship: Node) -> float:
	var a = _project(i, ship.global_position)
	var b = _project(i, ship.global_position + _cams[i].global_basis.x)
	if a == null or b == null:
		return 10.0
	return (b - a).length()


## Broken parts get a red X and damaged parts a ring, seen through the hull;
## reactor and helm (lose either and the ship is finished) get diamonds.
## Below this a part is "about to break" and gets cracks on the cards.
const NEAR_BREAK := OwnMarks.NEAR_BREAK


## Would one of the pilot's guns hit the target now?
func _nose_meets() -> bool:
	if target == null:   # the window stands on a ship that blows up
		return false
	for g in mine.types.size():
		if mine.seat_of[g] == "helm" and mine.hp[g] > 0.0 and not Gunnery.weapon_of(mine, g).is_empty() and Gunnery.on_target(mine, g, target, -mine.global_basis.z):
			return true
	return false


## Where the other ships near your target stand in the big view, those big enough to
## carry a name by mistake.
func _other_hulls(t: Node) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for id in arena.ships:
		var o: Node = arena.ships[id]
		if o == t or o == mine or not Clarity.here(o) or not Clarity.in_sight(mine, o):
			continue
		var at = _project(0, o.global_position)
		if at == null:
			continue
		var r: float = _tile_px(0, o) * o.radius * 0.55
		if r >= 14.0:
			out.append(Rect2(at - Vector2(r, r * 0.7), Vector2(r * 2.0, r * 1.4)))
		if Clarity.informed and o.alive and o.team != mine.team:   # its bracket and the health bar under it (Tab)
			var b := maxf(14.0, _tile_px(0, o) * Saws.frame(o) * 0.8)
			out.append(Rect2(at - Vector2(b, b), Vector2(b * 2.0, b * 2.0 + 16.0)))
	return out


var target_name := Rect2()   # guard: the plate of the target's name in the big view
var rings_drawn := []   # guard: [view, ship id, part] of this frame


func _ship_parts(i: int, ship: Node, font: Font) -> void:
	if Clarity.sheet_no_marks:
		return   # a sheet still of the ship itself
	if ship.get("_hulk") != null:
		return   # a wreck has no weak points (art, 23 Dec)
	var px := _tile_px(i, ship)
	var k := clampf(px * 0.32, 4.0, 14.0)
	var small := px < 14.0
	var placed: Array[Rect2] = []   # labels already drawn: never overlap two
	var ending := NearEnd.shown(ship)   # the part that ends this ship next, when that is near
	var end_part: int = ending.get("part", -1)
	var ring_at := Vector2.INF
	var ring_r := 0.0
	if i == 0:
		rings_drawn.clear()
		own_labels.clear()
		corners_drawn.clear()
		own_marks.clear()
	for m in ship.cells.size():
		if ship.ghost[m]:
			var a: float = ship.lost_mark(m) if ship == mine and ship.part_gone(m) else 0.0
			if a > 0.0:
				# DESTROYED (broken off), on your own ship: an empty dashed square
				# where it was, for a moment. On any other ship the torn hole says
				# it alone. A BROKEN part (still there) keeps the white X below.
				var hp_ = _project(i, ship.global_transform * ship.cell_pos(m))
				if hp_ != null and _rects[i].has_point(hp_) and not (i == 0 and _in_sign(hp_, k)):
					OwnMarks.hole(self, hp_, k, a)
			continue  # Planned, never built: nothing (it was never there).
		var frac: float = ship.hp[m] / ship.max_hp[m]
		var critical: bool = Defs.family(ship.types[m]) == "reactor" or ship.types[m] in Defs.BRAINS   # a frigate's bridge had no mark
		if i > 0 and VaultWords.is_shut(ship, m, arena):
			var vp = _project(i, ship.global_transform * ship.cell_pos(m))
			if vp != null and _rects[i].has_point(vp):
				VaultWords.bars(self, Rect2(vp - Vector2(k, k), Vector2(k, k) * 2.0))
		# Only parts about to break (G: "red or smoking or cracked tiles"):
		# lighter damage shows on the model itself (art's charring).
		if frac >= NEAR_BREAK and not critical:
			continue
		var p = _project(i, ship.global_transform * ship.cell_pos(m))
		if p == null or not _rects[i].has_point(p):
			continue
		if critical and frac > 0.0:
			var cc := Clarity.ACT if Defs.family(ship.types[m]) == "reactor" else Color(0.5, 0.95, 1.0)
			var d := k + 3.0
			OwnMarks.diamond(self, p, d, cc)
			if m == end_part:
				ring_at = p
				ring_r = d + 7.0
				rings_drawn.append([i, ship.ship_id, m])
			if not small and frac < 0.999:
				# Only once it is hurt: a healthy helm/core needs no words.
				# Percent only on Tab (G: no numbers in the default view).
				var pl := Clarity.part_name(ship.types[m]).to_upper()
				if Clarity.informed:
					pl += " %d %%" % roundi(frac * 100)
				if i == 0:
					pl += _own_trouble(ship, m)
				_part_label(font, placed, p + Vector2(-d, -d - 4), pl, cc, 12, i == 0)
			if frac >= NEAR_BREAK:
				continue
		if i == 0:
			if _in_sign(p, k):
				continue
			own_marks.append(Rect2(p - Vector2(k, k), Vector2(k, k) * 2.0))
		if frac <= 0.0:
			var c := Color.WHITE
			OwnMarks.cross(self, p, k)
			if not small and not ship.types[m] in OwnMarks.BARE:
				_part_label(font, placed, p + Vector2(k + 3, 5), Clarity.part_name(ship.types[m]).to_upper() + (_own_trouble(ship, m) if i == 0 else ""), c, 13, i == 0)
		else:
			# Damaged: a ring; near breaking: cracks too (G: "red or smoking or
			# cracked tiles"), more of them the closer it is.
			OwnMarks.cracked(self, p, k, ship, m, frac)
	if ring_at != Vector2.INF:   # over every other mark; its sign on the side away from the ship's middle
		var mid = _project(i, ship.global_position)
		var out: Vector2 = ring_at - mid if mid != null and ring_at.distance_to(mid) > 2.0 else Vector2(-1, -1)
		NearEnd.ring(self, ring_at, ring_r, ending, Vector2(signf(out.x) if out.x != 0.0 else -1.0, -0.8))


var _sign_at := []    # rects of "shoot this", last frame
var own_marks := []   # guard: the marks of our own hurt parts in the big picture


## Hull on hull, a lost part of ours lies behind the wedges on the saw's arm: its mark
## gives way, the order is what counts now.
func _in_sign(p: Vector2, k: float) -> bool:
	return _sign_at.any(func(q: Rect2) -> bool: return q.intersects(Rect2(p - Vector2(k, k), Vector2(k, k) * 2.0)))


var _you_at := []      # the YOU label and arrow of the target window
var _off_lines := 1   # lines under the target window's title
var pod_marks := []   # guard: the parts marked to shoot off for a boarder
var off_drawn := []    # guard: [view, rect, text ("" = a sign)] of this frame


## Parts a hit switched off, marked in the target window (OffMarks).
func _off_card(ship: Node, font: Font) -> void:
	var taken := _you_at.duplicate()
	taken.append(Rect2(_rects[1].position, Vector2(_rects[1].size.x, 43.0 + 19.0 * _off_lines)))   # title and shield line
	var aim := Rect2()
	if ship.ship_id == mine.target_id and mine.target_module >= 0 and mine.target_module < ship.types.size():
		var ap = _project(1, ship.global_transform * ship.cell_pos(mine.target_module))
		if ap != null:
			aim = Rect2(ap - Vector2(13, 13), Vector2(26, 26))   # where you aim stays free
	var at := func(m: int): return _project(1, ship.global_transform * ship.cell_pos(m))
	for d in OffMarks.draw(self, font, ship, at, _rects[1].grow(-5.0), clampf(_tile_px(1, ship) * 0.42, 6.0, 10.0), taken, true, aim):
		off_drawn.append([1, d[0], d[1]])
	pod_marks += BoarderNeeds.draw_told(self, arena, mine, str(controller.my().get("seat", "")), multiplayer.get_unique_id(), ship, at, _rects[1].grow(-5.0), clampf(_tile_px(1, ship) * 0.42, 8.0, 11.0), mine.target_module if ship.ship_id == mine.target_id else -1)


## The target in the big view.
func _off_target(ship: Node, p: Vector2, r: float, font: Font) -> void:
	var at := func(m: int): return _project(0, ship.global_transform * ship.cell_pos(m))
	var taken := Clarity.hud_blocks.duplicate()
	taken.append_array(_names_placed)
	if _holders[1].visible:
		taken.append(_rects[1])
	for d in OffMarks.on_target(self, font, ship, at, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), _tile_px(0, ship), _rects[0].grow(-6.0), taken, mine.target_module):
		_names_placed.append(d[0])
		off_drawn.append([0, d[0], d[1]])


## A ship's name over its bracket; under it when something else is drawn
## there (HUD panel, tutorial marker); left out if both places are taken.
## Ship names placed this frame (reset in _simple_marks): plates never pile up.
var _names_placed: Array[Rect2] = []
var _names_frame := -1


## What the name plates said last: ship id -> [words, plate, frame]. A lesson's
## arrow leaves its own word out where the ship's name already says it.
var names_said: Dictionary = {}


## An unlocked ship's name: on a near-black plate cut to the text
## (vision r11: edge-only names were weak over a star or bright nebula; the
## locked TARGET plate stays darker so it still stands out). Free place:
## above, below, right, left of the bracket; never over the HUD, a mark or
## another ship's name.
## off_ring: rather beside the aiming circle than on it (a warning there hides
## what you aim at; builder's still, 23 Dec).
func _mark_label(font: Font, p: Vector2, r: float, text: String, col: Color, size: int, off_ring := false, step_out := false, head := "", ship: Node = null) -> bool:
	if Engine.get_process_frames() != _names_frame:
		_names_frame = Engine.get_process_frames()
		_names_placed.clear()
	var hw := font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + FIRE_ROOM if head != "" else 0.0
	var tm := TeamSign.ROOM if ship != null and ship.alive and TeamSign.named(ship.team) else 0.0
	var weak: bool = ship != null and NearEnd.weak(ship)
	var rm := NearEnd.SIGN_ROOM if weak else 0.0
	hw += tm + rm   # the team's shape first, the broken ring, then the head and the name
	var w := hw + font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var tries := [p + Vector2(-r, -r - 6), p + Vector2(-r, r + size + 18), p + Vector2(r + 8, size * 0.4), p + Vector2(-r - 8 - w, size * 0.4),
		p + Vector2(-r, -r - 6 - (size + 8)), p + Vector2(-r, r + size + 18 + (size + 8))]
	if off_ring:
		# Right-aligned too: the inner end of a name reaches onto the circle.
		tries.insert(1, p + Vector2(r - w, -r - 6))
		tries.insert(3, p + Vector2(r - w, r + size + 18))
		# Two ships close together: a line lower or higher at either side, then
		# farther over and under.
		for k in [1.0, -1.0, 2.0, -2.0]:
			tries.append(p + Vector2(r + 8, size * 0.4 + k * (size + 12)))
			tries.append(p + Vector2(-r - 8 - w, size * 0.4 + k * (size + 12)))
		for k in [2, 3]:
			tries.append(p + Vector2(-r, -r - 6 - k * (size + 12)))
			tries.append(p + Vector2(-r, r + size + 18 + k * (size + 12)))
		# Over and under it, pushed sideways between your target and the picture of
		# it: with Tab both are at their largest (vision, 24 Dec).
		var from := _target_box.end.x + 6.0 if _target_box.has_area() and _target_box.get_center().x < p.x else -INF
		var to := _target_box.position.x - 6.0 if _target_box.has_area() and _target_box.get_center().x > p.x else INF
		for win: Rect2 in Clarity.card_windows:
			if win.position.x > p.x:
				to = minf(to, win.position.x - 9.0)
		var slid := maxf(minf(p.x - w * 0.5, to - w), from)
		if slid <= p.x + r and slid + w >= p.x - r:   # still at its ship
			tries.append(Vector2(slid, p.y - r - 6))
			tries.append(Vector2(slid, p.y + r + size + 18))
		for k in [1, 2, 3]:
			tries.append(p + Vector2(r - w, -r - 6 - k * (size + 12)))
			tries.append(p + Vector2(r - w, r + size + 18 + k * (size + 12)))
		var ring := Clarity.stick_ring if Engine.get_process_frames() - Clarity.stick_ring_frame <= 2 else Rect2()
		if step_out and ring.grow(30.0).has_point(p):
			tries = beside_ring(p, w, size, ring) + tries
		tries = clear_of_ring_first(tries, w, size, ring, _marks_at, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), _marks_at + _quiet_marks)
	# Off your target's bracket and bar altogether, else at least off its corners.
	if ship != null and _target_box.has_area():
		var off := func(at: Vector2) -> bool: return not _target_box.intersects(Rect2(at + Vector2(-4, -size - 7), Vector2(w + 8, size + 13)))
		var free: Array = tries.filter(off)
		tries = free + tries.filter(func(at: Vector2) -> bool: return not at in free and not _target_corners.any(func(q: Rect2) -> bool: return q.grow(6.0).intersects(Rect2(at + Vector2(-4, -size - 7), Vector2(w + 8, size + 13)))))
	# Off the line to your target first (three ships behind it, 24 Dec).
	if lock_line.size() == 2:
		var crossed := func(at: Vector2) -> bool: return line_before(lock_line[0], lock_line[1], Rect2(at + Vector2(-4, -size - 1), Vector2(w + 8, size + 7)))[1] != lock_line[1]
		tries = tries.filter(func(at: Vector2) -> bool: return not crossed.call(at)) + tries.filter(crossed)
	# Nor under the small ring where your guns fire: just locked on, with the nose still
	# beside the target, FIRING AT YOU read "RING AT YOU" (vision, 29 Dec).
	var aim := Clarity.nose_now()
	if aim.has_area():
		aim = Rect2(aim.position - global_position, aim.size).grow(-4.0)
		var under := func(at: Vector2) -> bool: return aim.intersects(Rect2(at + Vector2(-4, -size - 1), Vector2(w + 8, size + 7)))
		tries = tries.filter(func(at: Vector2) -> bool: return not under.call(at)) + tries.filter(under)
	for at in tries:
		var plate := Rect2(at + Vector2(-4, -size - 1), Vector2(w + 8, size + 7))
		if tm > 0.0:
			plate = plate.merge(Rect2(at + Vector2(-4, -size * 0.35 - 14.0), Vector2(8, 28)))
		if not plate_free(plate) or Clarity.own_ship_rect.intersects(plate):
			continue
		_names_placed.append(plate)
		if ship != null:
			names_said[ship.ship_id] = [text, plate, Engine.get_process_frames()]
		Clarity.add_mark(plate)   # a cloud's or a world's name gives way (vision, 24 Dec: DUST CLOUD on LAST SEEN)
		# Near-black at 0.86: on dark sky it melts into the sky (no clutter),
		# on a bright star or nebula it is the dark ground the red name needs
		# (vision r11b: 0.42 went mid-grey there). The target stands apart by
		# white, its heavier bracket and the word TARGET, not plate strength.
		if ship != null:
			_tie(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), plate, col)
		draw_rect(plate, Color(0.02, 0.03, 0.06, 0.86))
		if tm > 0.0:
			TeamSign.before(self, at, size, ship.team)
		if weak:
			NearEnd.before(self, at + Vector2(tm, 0), size, ship, ship.team == mine.team)
		if head != "":
			_fire_words(font, at + Vector2(tm + rm, 0), head, size)
		if text != "":
			Clarity.name_dist(self, font, at + Vector2(hw, 0), text, col, size)
		return true
	if weak:
		# No room for the name: the ring alone at the bracket.
		for at: Vector2 in [p + Vector2(r + 6, size * 0.4), p + Vector2(-r - 28, size * 0.4), p + Vector2(-r, -r - 8), p + Vector2(-r, r + size + 18)]:
			var small := Rect2(at + Vector2(-2, -size * 0.35 - 11.0), Vector2(23, 22))
			if plate_free(small) and not _target_corners.any(func(q: Rect2) -> bool: return q.grow(4.0).intersects(small)):
				_names_placed.append(small)
				Clarity.add_mark(small)
				draw_rect(small, Color(0.02, 0.03, 0.06, 0.86))
				NearEnd.before(self, at, size, ship, ship.team == mine.team)
				break
	return false


## A name that found its room only a step away from its bracket gets the thin line
## that places have (vision, 28 Dec: "Outpost" stood under another ship's name).
const TIE_FROM := 24.0
var ties := []                 # guard: [mark, plate] of each such line, this frame
func _tie(mark: Rect2, plate: Rect2, col: Color) -> void:
	var l := tie_line(mark, plate)
	if l.is_empty():
		return
	draw_line(l[0], l[1], Color(0, 0, 0, 0.75), 3.0)
	draw_line(l[0], l[1], Color(col, 0.8), 1.2)
	ties.append([mark, plate])


## [at the mark, at the plate], or [] while the name still stands at its mark.
static func tie_line(mark: Rect2, plate: Rect2) -> Array:
	var to := mark.get_center().clamp(plate.position, plate.end)
	var from := to.clamp(mark.position, mark.end)
	return [] if from.distance_to(to) <= TIE_FROM else [from, to]


var _target_box := Rect2()     # your target's bracket (with its bar on Tab), this frame
var _target_corners: Array = []
var lock_line: Array = []      # guard: the line to your target as drawn, [from, to]

## From a to b, but no farther than the first edge of `words`.
static func line_before(a: Vector2, b: Vector2, words: Rect2) -> Array:
	if not words.has_area() or words.has_point(a):
		return [a, b]
	var best := b
	var c := [words.position, Vector2(words.end.x, words.position.y), words.end, Vector2(words.position.x, words.end.y)]
	for k in 4:
		var hit = Geometry2D.segment_intersects_segment(a, b, c[k], c[(k + 1) % 4])
		if hit != null and a.distance_to(hit) < a.distance_to(best):
			best = hit
	return [a, best]


## The plates of the ships' names drawn this frame.
func names_now() -> Array:
	return _names_placed if Engine.get_process_frames() == _names_frame else []


## FIRING AT YOU: the words stand still in full white, grey is the look of what is
## off. A short bar before them breathes, 1.7 times a second; no arrowhead, an
## arrow means "there" (vision, 25 Dec).
const FIRE_ROOM := 12.0   # px the bar takes before the words

static func fire_white() -> Color:
	var share := -1.0 if "--shot-fire-dim" in OS.get_cmdline_user_args() else sin(Defs.game_time() * FIRE_PULSE)   # dev still: the dimmest moment
	return Color(1, 1, 1, 0.8 + 0.2 * share)


## The bar at the baseline `at`, the words FIRE_ROOM px further right.
var fire_words_at: Array[Rect2] = []   # guard: where FIRING AT YOU stands this frame
func _fire_words(font: Font, at: Vector2, words: String, size: int) -> void:
	fire_words_at.append(Rect2(at.x, at.y - size, FIRE_ROOM + font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x, size * 1.2))
	draw_rect(Rect2(at.x, at.y - size * 0.85, 6.0, size * 1.0).grow(1.5), Color(0, 0, 0, 0.85))
	draw_rect(Rect2(at.x, at.y - size * 0.85, 6.0, size * 1.0), fire_white())
	_label(font, at + Vector2(FIRE_ROOM, 0), words, Color.WHITE, size)


## For a ship inside or at the aiming circle: level with it beside the circle, on
## its own side first, then a line lower or higher, then the other side.
static func beside_ring(p: Vector2, w: float, size: int, ring: Rect2) -> Array:
	var left := ring.position.x - 12.0 - w
	var right := ring.end.x + 12.0
	var out := []
	for x: float in ([left, right] if p.x < ring.get_center().x else [right, left]):
		for dy: float in [0.0, size + 12.0, -size - 12.0]:
			out.append(Vector2(x, p.y + size * 0.4 + dy))
	return out


## The same places, those whose plate stays clear of the aiming circle and of
## every ship's bracket first; of these the ones that read as `own`'s before any
## that need a line to it, and last those at another ship or across the circle (four teams in one fight, 28
## Dec: GREY's name hung on YELLOW's bracket, its line ran through the aim).
static func clear_of_ring_first(tries: Array, w: float, size: int, ring: Rect2, brackets: Array = [], own := Rect2(), ships: Array = []) -> Array:
	var c := ring.get_center()
	var clear := []
	var far := []
	var strange := []
	var on := []
	for at: Vector2 in tries:
		var plate := Rect2(at + Vector2(-4, -size - 1), Vector2(w + 8, size + 7))
		var off: bool = not ring.has_area() or c.distance_to(c.clamp(plate.position, plate.end)) > ring.size.x * 0.5 + 4.0
		if not off or brackets.any(func(b): return b.intersects(plate)):
			on.append(at)
		elif own.has_area() and (at_another(own, plate, ships) or across_ring(own, plate, ring)):
			strange.append(at)
		elif own.has_area() and not tie_line(own, plate).is_empty():
			far.append(at)
		else:
			clear.append(at)
	return clear + far + strange + on


## A plate that stands right at another ship's bracket and nearer to it than to its own.
const AT_IT := 16.0   # px
static func at_another(own: Rect2, plate: Rect2, ships: Array) -> bool:
	var gap := func(b: Rect2) -> float:
		var to := b.get_center().clamp(plate.position, plate.end)
		return to.distance_to(to.clamp(b.position, b.end))
	var mine_far: float = gap.call(own)
	return ships.any(func(b: Rect2) -> bool:
		return b.get_center().distance_to(own.get_center()) > 2.0 and gap.call(b) < minf(AT_IT, mine_far + 0.01))


## The line from a bracket to its plate would run through the aiming circle. A ship
## in the circle has no other way out.
static func across_ring(own: Rect2, plate: Rect2, ring: Rect2) -> bool:
	var c := ring.get_center()
	var far := ring.size.x * 0.5
	if not ring.has_area() or c.distance_to(own.get_center()) < far:
		return false
	var l := tie_line(own, plate)
	return not l.is_empty() and Geometry2D.get_closest_point_to_segment(c, l[0], l[1]).distance_to(c) < far - 2.0


## Your crew went for its medbay: the tile is declared, or one of yours is
## aboard. Until then the window does not point at it.
func _knows_medbay(s: Node) -> bool:
	if mine.target_id == s.ship_id and mine.target_module >= 0 and mine.target_module < s.types.size() \
			and Defs.family(s.types[mine.target_module]) in Respawn.STATIONS:
		return true
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.get("walk", 0) == s.ship_id and c.team == mine.team and float(c.get("dead", 0.0)) <= 0.0:
			return true
	return false


var station_said := ""   # guard: the target window's line about where its crew comes back

var corners_drawn: Array[Rect2] = []   # guard: bracket corners drawn this frame
var name_searches := false   # guard: every usual place of the target's name is taken
var corner_reach := 0.0   # px the target\'s thick corners stand out past them, edge included
var own_labels := {}   # guard: words beside your own ship this frame -> rect


## A part label that is skipped when it would overlap one already drawn.
## " · FIRE" behind the name of a part of your own ship, in the ship bar's word.
func _own_trouble(ship: Node, m: int) -> String:
	return controller.part_trouble(ship, m) if controller != null else ""


func _part_label(font: Font, placed: Array[Rect2], at: Vector2, text: String, col: Color, size: int, beside := false) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var own := Clarity.own_ship_now()
	if beside and own.has_area():
		# Your own ship's: always beside it, at the part's height, never under
		# its marks (vision, 24 Dec), on the side the part is nearer to.
		var sides := [own.end.x + 8.0, own.position.x - 8.0 - w]
		if at.x < own.get_center().x:
			sides.reverse()
		for dy in [0.0, 18.0, -18.0, 36.0]:
			for x: float in sides:
				var q := Rect2(x, at.y - size + dy, w, size + 4)
				if OwnMarks.near(q, at) and Rect2(Vector2.ZERO, self.size).encloses(q) and not Clarity.under_hud(q) and not placed.any(func(o): return o.intersects(q)):
					placed.append(q)
					own_labels[text] = q
					_label(font, q.position + Vector2(0, size), text, col, size)
					return
		return
	var r := Rect2(at - Vector2(0, size), Vector2(w, size + 4))
	if Clarity.under_hud(r):
		return   # would hide under the ship map or another panel
	for q in placed:
		if q.intersects(r):
			return
	placed.append(r)
	_label(font, at, text, col, size)


## Which way a ship points: an arrow from its middle past its nose.
func _facing(i: int, ship: Node) -> void:
	var c = _project(i, ship.global_position)
	var n = _project(i, ship.global_position - ship.global_basis.z * (ship.radius + 2.5))
	if c == null or n == null:
		return
	var col := Clarity.glow(ship.team)
	var d: Vector2 = n - c
	if d.length() < 4.0:
		draw_arc(c, 10.0, 0, TAU, 16, Color(col, 0.8), 2.0)
		return
	var dir := d.normalized()
	draw_line(c + dir * d.length() * 0.55, n, Color(col, 0.9), 3.0)
	draw_colored_polygon(PackedVector2Array([n + dir * 10.0, n + dir.orthogonal() * 7.0, n - dir.orthogonal() * 7.0]), col)


## Big view: a bracket on every other ship (team colour, gold if locked, card
## number if it has a card), so the cards connect to the real ships.
var framed := []   # guard: [the whole bracket of the target, its corners as drawn]
func _brackets(font: Font) -> void:
	var locked = arena.ships.get(mine.target_id)
	for id in arena.ships:
		var s = arena.ships[id]
		if not Clarity.here(s):
			continue
		if not (s.alive or Hulk.is_wreck(s)) or s == mine:
			continue
		var p = _project(0, s.global_position)
		if p == null or not _rects[0].has_point(p):
			continue
		var col := Clarity.ship_glow(s)
		if s == locked:
			col = Clarity.TARGET
		var r := maxf(12.0, _tile_px(0, s) * Saws.frame(s) * 0.8)
		var full := Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0)
		var box := Clarity.off_plate(full)
		var kk := minf(box.size.x, box.size.y) * 0.2
		if s == locked:
			framed = [full, []]
		for cx in [-1, 1] if box.has_area() and (s == locked or not Sides.harmless(s)) else []:
			for cy in [-1, 1]:
				var corner := Vector2(box.end.x if cx > 0 else box.position.x, box.end.y if cy > 0 else box.position.y)
				if Clarity.corner_covered(corner, corner - Vector2(cx * kk, cy * kk)):
					continue
				if s == locked:
					framed[1].append(Rect2(corner, Vector2.ZERO).expand(corner - Vector2(cx * kk, cy * kk)))
				draw_line(corner, corner - Vector2(cx * kk, 0), col, 2.0)
				draw_line(corner, corner - Vector2(0, cy * kk), col, 2.0)
		var tag: String = ("" if s.alive else Hulk.word(s) + " ") + s.mark_name()
		var n := cards.find(s)
		if n >= 0:
			tag = "[%d] %s" % [n + 1, tag]
		_mark_label(font, p, r, "%s %s" % [tag, Clarity.metres(s.global_position.distance_to(mine.global_position))], col, 14, false, false, "", s)
		Clarity.health_bar(self, p + Vector2(0, r + 7.0), maxf(36.0, r * 2.0), Clarity.strength(s))


# --- SIMPLE view ---------------------------------------------------------------
# G 2026-12-08: "very difficult to even know what you're targeting and where
# it is in proportion to you". One unmissable answer in the main view:
# your TARGET gets big pale brackets, its name and distance, and a line
# from your ship to it; off screen, a big arrow on the edge points to it.
# Other ships in sight get small brackets in their team colour (or a small
# edge arrow). Ships beyond the sight radius are not shown at all.

const TARGET_COL := Clarity.TARGET


## Where a world point lies for view 0: [screen point, on_screen].
## Off screen or behind the camera, the point is pushed to the screen edge.
func _screen_or_edge(world: Vector3, margin: float) -> Array:
	# Keep clear of the hint line and the volley text at the bottom.
	var r := _rects[0].grow_individual(-margin, -margin, -margin, -margin - 70.0)
	var cam := _cams[0]
	var p = _project(0, world)
	if p != null and r.has_point(p):
		return [p, true]
	var local: Vector3 = cam.global_transform.affine_inverse() * world
	var d := Vector2(local.x, -local.y)
	if d.length() < 0.001:
		d = Vector2(0, 1)
	d = d.normalized()
	var c := r.get_center()
	var t := INF
	for a in 2:
		if absf(d[a]) > 1e-4:
			var lim: float = (r.end[a] if d[a] > 0.0 else r.position[a])
			t = minf(t, (lim - c[a]) / d[a])
	return [c + d * t, false]


## A name plate may go here: on screen with a margin, 4 px clear of every
## HUD panel and card window, and of every name placed this frame.
func plate_free(r: Rect2) -> bool:
	if not Rect2(Vector2.ZERO, get_viewport_rect().size).grow(-4.0).encloses(r):
		return false
	var g := r.grow(4.0)
	if Clarity.under_hud(g) or preload("res://scripts/combat/markers.gd").on_incoming(r) or Clarity.notice_now().intersects(g):   # INCOMING lay on a close target's name (QA r32), small news with TAB too
		return false
	for c: Rect2 in Clarity.card_windows:
		if c.intersects(g):
			return false
	for q in _names_placed:
		if q.intersects(g):
			return false
	return true


## [arrow point, label baseline, label placed?] for an off-screen ship: the
## arrow slides along its edge and round the corner (then a little inward) until arrow and name
## are both clear; with no room the arrow stays and the name is dropped
## (never a pile of text).
const EDGE_APART := 16.0       # px between two such pairs, or nobody knows whose arrow it is (vision, 28 Dec)
var _edge_placed: Array[Rect2] = []

func edge_spot(p: Vector2, dir: Vector2, tw: float, fsz: int, is_t: bool, named: bool) -> Array:
	var side := dir.orthogonal()
	var back := 36.0 if is_t else 24.0
	var shifts: Array = [0.0]
	for k in range(1, 10):
		shifts.append(k * 40.0)
		shifts.append(-k * 40.0)
	var bounds := _rects[0].grow(-8.0)
	var m := 40.0 if is_t else 28.0
	var edge := _rects[0].grow_individual(-m, -m, -m, -m - 70.0)   # as in _screen_or_edge
	var at_edge := not edge.grow(-2.0).has_point(p)
	var slots: Array = Clarity.edge_slots(edge, p) if at_edge else shifts.map(func(sh: float) -> Vector2: return p + side * sh)
	for inset in [0.0, 30.0, 60.0]:
		for slot: Vector2 in slots:
			var a: Vector2 = slot - (dir if not at_edge else (slot - edge.get_center()).normalized()) * inset
			if not bounds.has_point(a):
				continue
			var ar := Rect2(a - Vector2(14, 14), Vector2(28, 28))
			if Clarity.under_hud(ar.grow(2.0)) or (_holders[1].visible and _rects[1].intersects(ar.grow(4.0))):
				continue
			var hit := false
			for q in _names_placed:
				if q.intersects(ar):
					hit = true
					break
			if hit or _edge_placed.any(func(u: Rect2) -> bool: return u.grow(EDGE_APART).intersects(ar)):
				continue
			if not named:
				return [a, Vector2.ZERO, false]
			# The name behind the arrow (toward the middle), else beside it.
			var behind := a - dir * back - Vector2(tw / 2.0, -6.0)
			behind.x = clampf(behind.x, _rects[0].position.x + 44.0, _rects[0].end.x - tw - 44.0)
			for lp: Vector2 in [behind, a + Vector2(20.0, fsz * 0.4), a + Vector2(-20.0 - tw, fsz * 0.4), a + Vector2(-tw / 2.0, -22.0)]:
				var pr := Rect2(lp + Vector2(-5, -fsz - 1), Vector2(tw + 10, fsz + 8))
				if plate_free(pr) and not pr.intersects(ar) and not pr.intersects(Clarity.own_ship_rect) \
						and not _edge_placed.any(func(u: Rect2) -> bool: return u.grow(EDGE_APART).intersects(pr)):
					_names_placed.append(ar)   # the arrow is taken ground too
					_edge_placed.append_array([ar, pr])
					return [a, lp, true]
	return [p, Vector2.ZERO, false]


func _edge_arrow(at: Vector2, dir: Vector2, col: Color, size: float, hollow := false) -> void:
	var o := dir.orthogonal()
	if hollow:   # your own team, as in free flight
		var tri := PackedVector2Array([at + dir * size, at - dir * size * 0.6 + o * size * 0.8, at - dir * size * 0.6 - o * size * 0.8, at + dir * size])
		draw_polyline(tri, Color(0, 0, 0, 0.8), 4.5)
		draw_polyline(tri, col, 2.0)
		return
	draw_colored_polygon(PackedVector2Array([at + dir * size, at - dir * size * 0.6 + o * size * 0.8, at - dir * size * 0.6 - o * size * 0.8]), col)
	draw_polyline(PackedVector2Array([at + dir * size, at - dir * size * 0.6 + o * size * 0.8, at - dir * size * 0.6 - o * size * 0.8, at + dir * size]), Color(0, 0, 0, 0.8), 2.0)


## A ship that slipped past nebula cover: faded brackets and a short note.
func _lost_mark(font: Font, s: Node, a: float) -> void:
	var se := _screen_or_edge(s.global_position, 28.0)
	if not se[1]:
		return
	var p: Vector2 = se[0]
	var col: Color = Clarity.ship_glow(s)
	col.a = a
	var r := maxf(14.0, _tile_px(0, s) * Saws.frame(s) * 0.8)
	var kk := r * 0.45
	for cx in [-1, 1]:
		for cy in [-1, 1]:
			var corner: Vector2 = p + Vector2(cx * r, cy * r)
			if Clarity.corner_covered(corner, corner - Vector2(cx * kk, cy * kk)):
				continue
			draw_line(corner, corner - Vector2(cx * kk, 0), col, 2.0)
			draw_line(corner, corner - Vector2(0, cy * kk), col, 2.0)
	# On a dark plate in near-white: it must read mid-fade on any murk (vision).
	var where := Clarity.lost_where()
	var txt := "LOST IN %s" % where
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var lp := p + Vector2(-tw * 0.5, -r - 12)
	draw_rect(Rect2(lp + Vector2(-6, -16), Vector2(tw + 12, 22)), Color(0, 0, 0, 0.7 * a))
	_label(font, lp, txt, Color(0.95, 0.96, 1.0, a), 15)


var pack := ShipPack.new()   # far enemies on one spot of the screen: one plate
var edge_pack := ShipPack.new()   # far enemies off the screen in one direction: one arrow


## `s` = the nearest ship of the pack.
func _pack_mark(font: Font, s: Node, spot: Dictionary, shooters: Dictionary) -> void:
	var col: Color = Clarity.ship_glow(s)
	var box: Rect2 = spot.rect
	for k in 4:
		var side := Vector2(1 if k % 2 else -1, 1 if k > 1 else -1)
		var corner := box.get_center() + side * box.size * 0.5
		var leg := side * minf(box.size.x, box.size.y) * 0.3
		var room := Rect2(corner, Vector2.ZERO).expand(corner - leg).grow(3.0)   # your target's own corners stay clean
		if not Clarity.corner_covered(corner, corner - leg) and not _target_corners.any(func(q: Rect2) -> bool: return q.intersects(room)):
			draw_line(corner, corner - Vector2(leg.x, 0), col, 2.0)
			draw_line(corner, corner - Vector2(0, leg.y), col, 2.0)
	var r := maxf(box.size.x, box.size.y) * 0.5
	var head := ShipPack.head(spot) if spot.ids.any(func(i: int) -> bool: return shooters.has(i)) else ""   # the one that hurts most flies elsewhere: it has the words
	var more: String = controller._fx.fire_more(spot.firing) if head != "" else ""
	if _mark_label(font, box.get_center(), r, ShipPack.plate(spot, arena.ships) + more, col, 14, true, true, head if controller.watched() == null else head.replace(" AT YOU", ""), s):
		for i: int in spot.ids:
			if shooters.has(i):
				fire_marked[i] = true
	Clarity.add_mark(box.grow(4.0))


## A trader has no corners: when its name found no place beside it, a thin line
## leads from the name to the ship.
func _thread(p: Vector2, plate: Rect2, col: Color) -> void:
	var from := p.clamp(plate.position, plate.end)
	if from.distance_to(p) < 34.0:
		return
	var to := p - (p - from).normalized() * 12.0
	draw_line(from, to, Color(0, 0, 0, 0.7), 3.0)
	draw_line(from, to, Color(col, 0.7), 1.2)


## The frame in which your target dies changed too much at once (art, 29 Dec:
## 3.5 % of the picture, limit 3): its corners and its window's frame go within
## FADE s, not in one frame.
const FADE := 0.2
var _bracket: Array = []        # [bar, bar, colour] of each corner, this frame
var _bracket_of := 0            # whose they were
var _bracket_gone: Array = []   # those of the target that died
var target_died := -10.0        # s of the clock

func _fade_corners(locked: Node) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if not _bracket.is_empty() and _bracket_of != 0:
		var was: Node = arena.ships.get(_bracket_of)
		if was == null or not was.alive:
			_bracket_gone = _bracket.duplicate()
			target_died = now
	_bracket.clear()
	_bracket_of = locked.ship_id if locked != null and locked.alive else 0
	var a := died_ink(now)
	for q: Array in _bracket_gone if a > 0.0 else []:
		for k in 2:
			draw_rect((q[k] as Rect2).grow(1.5), Color(0, 0, 0, a))
		for k in 2:
			draw_rect(q[k], Color(q[2], a))


## 1 when the target dies, 0 after FADE s.
func died_ink(now: float) -> float:
	return clampf(1.0 - (now - target_died) / FADE, 0.0, 1.0)


var _foe_marks := []     # every enemy's frame of this frame: a friend's arcs give way
var mate_corners := []   # guard: friends' round corners of this frame
var aimed_trader := 0   # Sides: its name shows in any fight
func _simple_marks(font: Font) -> void:
	_names_frame = Engine.get_process_frames()
	_names_placed.clear()
	_edge_placed.clear()
	ties.clear()
	var now_s := Time.get_ticks_msec() / 1000.0
	var locked = arena.ships.get(mine.target_id)
	var shooters := _attackers()
	var me_p = _project(0, mine.global_position)
	# The target names first, then the nearest (QA r16: an attacker's plate
	# lost its place to a farther ship's): one plate per ship, first come.
	var order: Array = arena.ships.keys()
	order.sort_custom(func(a, b):
		var sa = arena.ships[a]
		var sb = arena.ships[b]
		var da: float = -1.0 if sa == locked else sa.global_position.distance_squared_to(mine.global_position)
		var db: float = -1.0 if sb == locked else sb.global_position.distance_squared_to(mine.global_position)
		return da < db)
	_marks_at.clear()
	_foe_marks.clear()
	_quiet_marks.clear()
	_target_box = Rect2()
	_target_corners = []
	_fade_corners(locked)
	lock_line = []
	var pack_marks := {}
	var pack_far := {}
	var pack_team := {}
	var off_dirs := {}
	var sides := []
	var others_here := []
	for id in order:
		var o = arena.ships[id]
		if not o.alive and o.get("_hulk") != null and Clarity.here(o):
			var qe := _screen_or_edge(o.global_position, 28.0)
			if qe[1]:
				var qr := maxf(14.0, _tile_px(0, o) * o.radius * 0.8)
				_quiet_marks.append(Rect2(qe[0] - Vector2(qr, qr), Vector2(qr, qr) * 2.0))
		if o.alive and o.team != mine.team and Clarity.here(o) and (Clarity.in_sight(mine, o) or Closing.shown.has(id)):
			if (o.team in [0, 1, 2, 3] or TeamSign.OTHERS.has(o.team)) and not o.team in sides:
				sides.append(o.team)
			others_here.append(o)
			var oe := _screen_or_edge(o.global_position, 28.0)
			if oe[1]:
				var rr := maxf(14.0 if o != locked else 26.0, _tile_px(0, o) * Saws.frame(o) * 0.8)
				var mark := Rect2(oe[0] - Vector2(rr, rr), Vector2(rr, rr) * 2.0)
				_marks_at.append(mark)
				if o.team != mine.team and o.alive and not Sides.harmless(o):
					_foe_marks.append(mark)
				if ShipPack.may(o, mine, locked) and not (_holders[1].visible and _rects[1].grow(16.0).has_point(oe[0])):
					pack_marks[id] = mark
					pack_team[id] = o.team
					pack_far[id] = o.global_position.distance_to(mine.global_position)
			elif ShipPack.may(o, mine, locked):
				off_dirs[id] = oe[0] - _rects[0].get_center()
				pack_team[id] = o.team
				pack_far[id] = o.global_position.distance_to(mine.global_position)
	TeamSign.see(sides if controller.watched() == null else [0, 1])   # a watcher belongs to nobody: always the signs
	var my_aim: Vector3 = controller.pilot_heading() if controller.my().get("seat", "") == "helm" else (aim_point - mine.global_position if aim_point != null else -_cams[0].global_basis.z)
	aimed_trader = Sides.aimed_trader(mine.global_position, my_aim, others_here)
	mate_corners.clear()
	pack.find(pack_marks, pack_far, pack_team, shooters if "--shot-firing" in OS.get_cmdline_user_args() else controller._fx.firing, Defs.game_time())
	edge_pack.find_edge(off_dirs, pack_far, pack_team, shooters, Defs.game_time())
	for id in order:
		var s = arena.ships[id]
		if not Clarity.here(s):
			continue
		if not (s.alive or Hulk.is_wreck(s)) or s == mine:
			continue
		if not Clarity.in_sight(mine, s) and not Closing.shown.has(id):
			# Swallowed by nebula murk a moment ago: fade out with a note,
			# never blink out (vision). Plain sight radius: gone at once.
			var lost: float = now_s - float(_fog_seen.get(id, -99.0))
			if Clarity.fog_kind != "" and lost < Clarity.lost_fade and s.team != mine.team:
				_lost_mark(font, s, 1.0 - lost / Clarity.lost_fade)
			else:
				_fog_seen.erase(id)
			continue
		_fog_seen[id] = now_s
		# Friends wear their team colour; one that is nearly lost gets its name.
		var friend: bool = s.team == mine.team and s.alive
		if friend and not NearEnd.weak(s) and not FriendMark.shows(s, mine.global_position) or Clarity.sheet_no_marks:
			continue
		var in_pack := pack.of(id)
		if in_pack:
			if in_pack.ids[0] == id:
				_pack_mark(font, s, in_pack, shooters)
			continue
		var off_pack := edge_pack.of(id)
		if off_pack and off_pack.ids[0] != id:
			continue   # the nearest of them holds the arrow
		var is_t: bool = s == locked
		if Sides.steps_back(s, mine.target_id, aimed_trader):
			continue
		var dead: bool = not s.alive
		if dead and not is_t and s.global_position.distance_to(mine.global_position) > Hulk.MARK_RANGE:
			continue
		var col: Color = TARGET_COL if is_t else ((WreckWarn.COL if s == WreckWarn.ship else Hulk.MARK_COL) if dead else Clarity.ship_glow(s))
		var hot := Hulk.clock_text(s)
		var dist := roundi(s.global_position.distance_to(mine.global_position))
		var far := Clarity.metres(dist) + CloakWords.plate(s)
		var se := _screen_or_edge(s.global_position, 40.0 if is_t else 28.0)
		var p: Vector2 = se[0]
		var firing: bool = shooters.has(id)
		# Under the target window: it has its own picture. But an attacker
		# there still says so, on an arrow beside the window that points in.
		var hid: bool = _holders[1].visible and _rects[1].grow(16.0).has_point(p)
		if hid and not firing:
			continue
		if friend and se[1] and not hid:
			# The round corners of free flight tie the name to its ship.
			var fr := maxf(14.0, _tile_px(0, s) * Saws.frame(s) * 0.8)
			# Not where your target's bracket is: then its name alone (vision, 29 Dec).
			var clash := Clarity.bracket_now().has_area() and Clarity.bracket_now().intersects(Rect2(p - Vector2(fr, fr), Vector2(fr, fr) * 2.0))
			var arcs := 0 if clash else FriendMark.corners(self, p, fr, col, _foe_marks)
			if arcs == 0 or FriendMark.named(s, mine.global_position, my_aim):
				_mark_label(font, p, fr, FriendMark.words(s, far), col, 14, true, false, "", s)
			if arcs > 0:
				mate_corners.append(Rect2(p - Vector2(fr, fr), Vector2(fr, fr) * 2.0))
				Clarity.add_mark(Rect2(p - Vector2(fr, fr), Vector2(fr, fr) * 2.0))   # a sun's name lay across it
			continue
		if se[1] and not hid:
			var r := maxf(14.0 if not is_t else 26.0, _tile_px(0, s) * Saws.frame(s) * 0.8)
			var kk := r * 0.45
			var w := 4.0 if is_t else 2.0
			# It fires at you: your own target says it with its corners, thick and
			# swelling slowly (vision, 24 Dec), and in words with Tab.
			var thick := clampf(r * 0.2, 5.0, 9.0)
			if is_t and (firing or controller._fx.firing.has(id)):   # also when another hurts more
				w = thick * (1.0 + 0.33 * sin(Defs.game_time() * TAU * 0.9))
				kk = r * 0.55
			var shown := 0
			var box := Clarity.off_plate(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0))
			kk = minf(kk, minf(box.size.x, box.size.y) * 0.4)
			for cx in [-1, 1] if box.has_area() else []:
				for cy in [-1, 1]:
					var corner := Vector2(box.end.x if cx > 0 else box.position.x, box.end.y if cy > 0 else box.position.y)
					if Clarity.corner_covered(corner, corner - Vector2(cx * kk, cy * kk)) or Sides.harmless(s) and not is_t:   # no threat, no corners
						continue
					shown += int(not PaneMask.hides(Rect2(corner, Vector2.ZERO).expand(corner - Vector2(cx * kk, cy * kk))))   # behind a panel it tells nothing
					corners_drawn.append(Rect2(corner, Vector2.ZERO).expand(corner - Vector2(cx * kk, cy * kk)))
					if is_t:
						# One clean corner each, growing outward, on one dark edge.
						var out := Vector2(cx, cy) * maxf(w - 4.0, 0.0)
						var a := Rect2(corner + out, Vector2.ZERO).expand(corner - Vector2(cx * kk, 0)).expand(corner + out - Vector2(0, cy * w))
						var b := Rect2(corner + out, Vector2.ZERO).expand(corner - Vector2(0, cy * kk)).expand(corner + out - Vector2(cx * w, 0))
						for q: Rect2 in [a, b]:
							draw_rect(q.grow(1.5), Color.BLACK)
						for q: Rect2 in [a, b]:
							draw_rect(q, col)
						_bracket.append([a, b, col])
						continue
					var legs := [corner - Vector2(cx * kk, 0), corner - Vector2(0, cy * kk)]
					for q: Vector2 in legs:   # a dark edge, as your target's have: red on red ash was gone (vision, 29 Dec)
						draw_line(corner + (corner - q).normalized() * (w * 0.5 + 1.5), q - (corner - q).normalized() * 1.5, Color(0, 0, 0, 0.8), w + 3.0)
					for q: Vector2 in legs:
						draw_line(corner, q, col, w)
			if is_t:
				_off_target(s, p, r, font)
				_target_box = Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0).grow(thick)
				if Clarity.informed:
					_target_box.end.y = maxf(_target_box.end.y, p.y + r + 16.0)   # its health bar
				_target_corners = corners_drawn.slice(-shown) if shown > 0 else []
				framed = [Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), _target_corners]
				var tt := "%s  %s  %s%s" % [Clarity.target_word(s), Sides.titled(s), far, hot]
				var tm := TeamSign.ROOM if s.alive and TeamSign.named(s.team) else 0.0
				if s.alive and hot == "" and _holders[1].visible and not Clarity.informed:
					tt = "%s  %s" % [Clarity.target_word(s), far]   # the window beside it has the name
					tm = 0.0
				var rm := NearEnd.SIGN_ROOM if NearEnd.weak(s) else 0.0
				var team_w := tm
				tm += rm
				var tw := font.get_string_size(tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + tm
				# Clear of the corners at their thickest, firing or not: the name
				# neither lies on them nor jumps when the shooting starts.
				var reach := thick * 1.33 - 4.0 + 3.5
				corner_reach = reach - 2.0
				var lp := p + Vector2(-r, -r - 7.0 - reach)
				# The bracket and the place its name wants, for panels that
				# must keep off the target (the ship bar's pointing plate).
				Clarity.target_bracket = Rect2(p - Vector2(r, r), Vector2(r * 2.0, r * 2.0)).merge(Rect2(lp - Vector2(6, 20), Vector2(tw + 12.0, 27)))
				Clarity.target_bracket_frame = Engine.get_process_frames()
				# The name keeps to the bracket's far side from your own ship
				# and is never drawn across it (vision r12): above the bracket
				# when your ship is below the target, else below; then beside.
				var own: Rect2 = Clarity.own_ship_rect
				var above := lp
				var below := p + Vector2(-r, r + 20.0 + maxf(10.0, reach))
				# Above but ending at the bracket's right side, when the target
				# window is in the way of the usual place.
				var spots: Array[Vector2] = [above, p + Vector2(r - tw, above.y - p.y), below]
				if own.size.x > 0.0 and own.get_center().y < p.y:
					spots = [below, above]
				var placed := false
				# A wreck's name carries its clock and is long: where no side has
				# room for all of it, the class word and "reactor" go.
				var words: Array[String] = [tt]
				if hot != "":
					words.append("WRECK  %s · %s%s" % [s.mark_name(), far, hot])
				elif s.alive and _holders[1].visible and Clarity.informed:
					words.append("%s  %s" % [Clarity.target_word(s), far])   # with Tab too, where the whole name fits nowhere
				var tries: Array = []
				for wd in words:
					var ww := font.get_string_size(wd, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + tm
					for sp0 in spots:
						tries.append([sp0, wd, ww])
					tries.append([p + Vector2(r + 12.0, 7.0), wd, ww])
					tries.append([p + Vector2(-r - 12.0 - ww, 7.0), wd, ww])
					# Ending before the target window, or a line farther off.
					if _holders[1].visible:
						for y: float in [below.y, above.y, below.y + 28.0, above.y - 28.0]:
							tries.append([Vector2(minf(p.x - r, _rects[1].position.x - 14.0 - ww), y), wd, ww])
					tries.append([below + Vector2(0, 28), wd, ww])
					tries.append([above - Vector2(0, 28), wd, ww])
				# Off the other ships first: TARGET printed across a second enemy
				# reads as that one's name (close fight, 24 Dec).
				var others := _other_hulls(s)
				if not others.is_empty():
					var bare := func(tr: Array) -> bool:
						var lr := Rect2(tr[0] - Vector2(6, 20), Vector2(tr[2] + 12.0, 27))
						return not others.any(func(o: Rect2): return o.intersects(lr))
					tries = tries.filter(bare) + tries.filter(func(tr): return not bare.call(tr))
				# Then off the ring where your nose points: it lay on the word TARGET (vision, 29 Dec).
				var ring := Clarity.nose_now()
				if ring.has_area():
					var free := func(tr: Array) -> bool: return not ring.grow(2.0).intersects(Rect2(tr[0] - Vector2(6, 20) + global_position, Vector2(tr[2] + 12.0, 27)))
					tries = tries.filter(free) + tries.filter(func(tr): return not free.call(tr))
				for tr in tries:
					var sp: Vector2 = tr[0]
					tt = tr[1]
					tw = tr[2]
					var sr := Rect2(sp - Vector2(6, 20), Vector2(tw + 12.0, 27))
					if sr.position.x < 4.0 or sr.end.x > size.x - 4.0 or sr.position.y < 4.0 or sr.end.y > size.y - 4.0:
						continue
					if _rects.size() > 1 and _holders[1].visible and sr.intersects(_rects[1]):
						continue
					if not plate_free(sr) or (own.size.x > 0.0 and own.intersects(sr)):
						continue
					lp = sp
					placed = true
					break
				if name_searches:
					placed = false
				if not placed:
					# A target that fills the view has no free side: the nearest
					# free place on the screen (QA, 24 Dec: the name lay under
					# the Core line while Tab was held).
					var near := 170.0
					var want := lp + Vector2(tw * 0.5, 0)
					var own_corners := corners_drawn.slice(-shown) if shown > 0 else []
					for y in range(30, int(size.y) - 30, 14):
						for x: float in [p.x - r, p.x + r - tw, p.x - tw * 0.5, size.x * 0.5 - tw * 0.5]:
							var gap := Vector2(x + tw * 0.5, y).distance_to(want)
							var fr := Rect2(x - 6.0, y - 20.0, tw + 12.0, 27.0)
							if gap < near and plate_free(fr) and not own_corners.any(func(q): return q.grow(reach).intersects(fr)) \
									and not (own.size.x > 0.0 and own.intersects(fr)) and not (_rects.size() > 1 and _holders[1].visible and fr.intersects(_rects[1])):
								near = gap
								lp = Vector2(x, y)
					placed = near < 170.0
				# Nowhere near it, and the target window's title says the same: no
				# name at the bracket, never one across other words.
				target_name = Rect2(lp - Vector2(6, 20), Vector2(tw + 12.0, 27)) if placed else Rect2()
				var told: bool = placed or not (_rects.size() > 1 and _holders[1].visible)
				if not placed and told:
					# Never under the target window: flip to the other side.
					if _rects.size() > 1 and _holders[1].visible and Rect2(lp - Vector2(0, 20), Vector2(tw, 26)).intersects(_rects[1]):
						lp.x = minf(p.x + r, _rects[1].position.x - 8.0) - tw
					# Never under a HUD panel (supply, ship card): below the
					# bracket, else pushed right of the panel (vision v15).
					if Clarity.under_hud(Rect2(lp - Vector2(0, 20), Vector2(tw, 26))):
						if not Clarity.under_hud(Rect2(below - Vector2(0, 20), Vector2(tw, 26))):
							lp = below
						else:
							for bb: Rect2 in Clarity.hud_blocks:
								if bb.intersects(Rect2(lp - Vector2(0, 20), Vector2(tw, 26))):
									lp.x = bb.end.x + 8.0
				if told:
					# On a dark plate: an edge alone is weak over a bright sky.
					draw_rect(Rect2(lp - Vector2(6, 20), Vector2(tw + 12.0, 27)), Color(0.02, 0.03, 0.06, 0.78))
					_names_placed.append(Rect2(lp - Vector2(6, 20), Vector2(tw + 12.0, 27)))
					_label(font, lp + Vector2(tm, 0), tt, WreckWarn.COL if s == WreckWarn.ship else TARGET_COL, 20)
					if team_w > 0.0:
						TeamSign.before(self, lp, 20, s.team)
					if rm > 0.0:
						NearEnd.before(self, lp + Vector2(team_w, 0), 20, s, false)
					Clarity.add_mark(Rect2(lp - Vector2(0, 20), Vector2(tw, 26)))
					Clarity.target_label_rect = Rect2(lp - Vector2(6, 20), Vector2(tw + 12.0, 27))
				else:
					Clarity.target_label_rect = Rect2()
				# The line from you to your target: where it is from you. It ends
				# before the target's words, never in them (vision, 24 Dec).
				if me_p != null:
					lock_line = line_before(me_p, p - (p - me_p).normalized() * r, Clarity.target_label_rect.grow(4.0) if told else Rect2())
					_line_behind(lock_line[0], lock_line[1], Color(TARGET_COL, 0.6), 2.0)
				Clarity.target_at = p
				Clarity.target_frame = Engine.get_process_frames()
				Clarity.target_text = tt
			elif dead:
				if not _mark_label(font, p, r, "%s %s · %s%s" % [Hulk.word(s), s.mark_name(), far, hot], col, 14, true, false, "", s) and hot != "":
					# Low beside your ship there was no room for all of it, and its
					# last minute went untold (film, 28 Dec): the clock alone.
					_mark_label(font, p, r, "%s%s" % [Hulk.word(s), hot], col, 14, true, false, "", s)
			elif firing and _mark_label(font, p, r, "%s · %s%s" % [s.mark_name(), far, controller._fx.fire_more()], col, 14, true, true, _at_you() + ":  ", s):
				# Warning and name on one plate, as on the edge arrows: two
				# attackers side by side had no room for four plates.
				fire_marked[id] = true
			elif not Clarity.named_by_core(s):
				if _mark_label(font, p, r, "%s · %s" % [Sides.mark(s), far], col, 14, true, true, "", s) and Sides.harmless(s):
					_thread(p, _names_placed.back(), col)
			if not dead and not Sides.is_free(s):
				Clarity.health_bar(self, p + Vector2(0, r + 8.0), maxf(40.0, r * 2.0), Clarity.strength(s))
			Clarity.add_mark(Rect2(p - Vector2(r, r + 26.0), Vector2(maxf(r * 2.0, 160.0), r * 2.0 + 30.0)))
			if firing and not fire_marked.has(id):
				# Placed like a name, after the names: beside the bracket it was
				# printed through "TARGET  Frigate ..." (frigate still, 23 Dec).
				if _mark_label(font, p, r + (thick + 2.0 if is_t else 0.0), "", Color.WHITE, 15, true, true, _at_you() + controller._fx.fire_more()):
					fire_marked[id] = true
		elif not dead or is_t or hot != "":
			# Off screen: an arrow on the edge pointing at it.
			var c := _rects[0].get_center()
			var dir := (p - c).normalized()
			# Name it too: off screen (and in murk) you cannot look and check.
			var txt := ("%s %s · %s%s" % [Clarity.target_word(s), s.mark_name().trim_prefix("ABANDONED "), far, hot]) if is_t or dead else ("%s · %s" % [FriendMark.whose(s) if friend else Sides.mark(s), far])
			if off_pack:
				txt = ShipPack.plate(off_pack, arena.ships)
			elif not is_t and not firing and Clarity.named_by_core(s):
				continue   # the Core's own arrow leads there
			var named := true
			var fsz := 18 if is_t else 13
			# It fires at you: said here, on the plate that already names it
			# and points at it (vision, 23 Dec), not on the side line.
			var head := _at_you() + ":  " if firing and named else ""
			if firing:
				txt += controller._fx.fire_more()
			if firing and not is_t:
				fsz = 15
			var hw := font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x + FIRE_ROOM if head != "" else 0.0
			var tm := TeamSign.ROOM if named and s.alive and TeamSign.named(s.team) else 0.0
			var weak: bool = named and NearEnd.weak(s)
			var rm := NearEnd.SIGN_ROOM if weak else 0.0
			hw += tm + rm
			var tw := hw + font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			# Arrow and plate together find a free place (QA r16: two attackers'
			# names overprinted each other under the weapon bar): along the
			# edge first, then a little inward. One plate per ship, never on a
			# panel, a card, your own ship or another name.
			var spot := edge_spot(p, dir, tw, fsz if tm == 0.0 else maxi(fsz, 20), is_t, named)
			if hid and not spot[2]:
				continue   # no room beside the window: the side line has it
			if hid and se[1]:
				dir = (p - spot[0]).normalized()
			p = spot[0]
			_edge_arrow(p, dir, col, 22.0 if is_t else (16.0 if firing else 12.0), friend)
			if named and spot[2]:
				var lp: Vector2 = spot[1]
				var pr := Rect2(lp + Vector2(-5, -fsz - 1), Vector2(tw + 10, fsz + 8))
				_names_placed.append(pr)
				Clarity.add_mark(pr)
				if tm > 0.0:
					pr = Rect2(lp + Vector2(-5, -21), Vector2(tw + 10, 28))
					lp.y -= 2.0
				draw_rect(pr, Color(0.02, 0.03, 0.06, 0.86))
				if tm > 0.0:
					TeamSign.before(self, lp, fsz, s.team)
				if weak:
					NearEnd.before(self, lp + Vector2(tm, 0), fsz, s, friend)
				if head != "":
					fire_marked[id] = true
					fire_edged[id] = pr
					_fire_words(font, lp + Vector2(tm + rm, 0), head, fsz)
				Clarity.name_dist(self, font, lp + Vector2(hw, 0), txt, col, fsz)
			if is_t and me_p != null:
				_line_behind(me_p, p - dir * 26.0, Color(TARGET_COL, 0.45), 2.0)
	_last_seen(font)


## Where your team saw a cloaked ship last: a ring with a short tail, no arrow
## (arrows say where to fly). It places its words after every threat.
func _last_seen(font: Font) -> void:
	CloakWords.drawn = []
	for l in CloakWords.lost(arena, mine.team):
		var se := _screen_or_edge(l[1], 28.0)
		var p: Vector2 = se[0]
		var words := CloakWords.last(l[0], l[3])
		if se[1]:
			var q = _project(0, l[1] + (l[2] as Vector3).normalized() * 40.0)
			CloakWords.ring(self, p, q - p if q != null else Vector2.ZERO)
			_mark_label(font, p, CloakWords.RING_PX, words, CloakWords.INK, 14, true)
		else:
			var dir := (p - _rects[0].get_center()).normalized()
			var tw := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			var spot := edge_spot(p, dir, tw, 13, false, true)
			CloakWords.edge(self, spot[0], dir)
			if spot[2]:
				var pr := Rect2(spot[1] + Vector2(-5, -14), Vector2(tw + 10, 21))
				_names_placed.append(pr)
				Clarity.add_mark(pr)
				draw_rect(pr, Color(0.02, 0.03, 0.06, 0.86))
				_label(font, spot[1], words, CloakWords.INK, 13)
		CloakWords.drawn.append([l[0].ship_id, words, se[1]])


## The target window of a ship that is gone: its last picture, dimmed and
## still, under the words. It belongs to the lost lock (mine.cloak_lock); a new
## target takes it at once.
var _gone_pic: ImageTexture
var _gone_id := 0

func _gone_ship() -> Node:
	if mine == null:
		return null
	# The lock, or else the ship the window showed when it began to fade.
	var s = arena.ships.get(mine.cloak_lock if mine.cloak_lock > 0 else _gone_id)
	return s if s != null and is_instance_valid(s) and Cloak.hides(s, mine.team) else null


## A picture of the whole ship, kept from the moment it began to fade.
func _keep_picture() -> void:
	var t = arena.ships.get(mine.target_id) if mine != null else null
	if t == null and not cards.is_empty():
		t = cards[0]
	if t == null or t.cloak != Cloak.FADING:
		if _gone_ship() == null:
			_gone_id = 0
		return
	if _gone_id == t.ship_id or not cards.has(t) or _win_a < 1.0 or DisplayServer.get_name() == "headless":
		return
	_gone_id = t.ship_id
	_gone_pic = ImageTexture.create_from_image(_subs[1].get_texture().get_image())


func _gone_card(font: Font, s: Node) -> void:
	var hr := _card_last
	draw_rect(hr, Color(0.02, 0.03, 0.06, 0.92))
	if _gone_id == s.ship_id and _gone_pic != null:
		draw_texture_rect(_gone_pic, hr, false, Color(0.42, 0.45, 0.5))
	draw_rect(Rect2(hr.position, Vector2(hr.size.x, 34.0)), Color(0.02, 0.03, 0.06, 0.9))
	_lock_a = move_toward(_lock_a, 0.0, get_process_delta_time() / FADE)
	_card_frame(hr, _lock_a, 1.0)
	_label(font, hr.position + Vector2(12, 24), s.mark_title(), Clarity.ship_glow(s), 18)
	_window_words(font, hr, CloakWords.window(s))


func _window_words(font: Font, hr: Rect2, words: String) -> void:
	var fs := 16
	while fs > 11 and font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > hr.size.x - 22.0:
		fs -= 1
	_label(font, hr.position + Vector2(12, 54), words, Color.WHITE, fs)


## A white frame needs a dark edge: in front of a bright star it had none.
var _lock_a := 0.0   # 0 = just looked at, 1 = the locked target

func _card_frame(r: Rect2, lock: float, a: float) -> void:
	draw_rect(r.grow(2.5), Color(0, 0, 0, 0.8 * a), false, 2.0)
	draw_rect(r, Color(TARGET_COL, lerpf(0.35, 1.0, lock) * a), false, lerpf(1.5, 3.0, lock))


## The room an enemy team's shape takes before a window's title.
func _title_sign(s: Node) -> float:
	return TeamSign.ROOM if s.team != mine.team and s.alive and not TeamSign.points(s.team).is_empty() else 0.0


var gunless_said := ""      # guard: the window says that this ship cannot shoot
var match_said := ""        # guard: the same line, with TAB an enemy frigate's too
var base_said := ""         # guard: what the window says a base takes
var base_rect := Rect2()    # ... and where the window's lowest line stands
var facing_said := ""       # guard: which of a base's guns bear on us
var facing_rect := Rect2()
var _facing_at := 0.0       # looked up four times a second, not every frame
var _facing_of := 0


static func _label_box(font: Font, at: Vector2, words: String, fs: int) -> Rect2:
	return Rect2(at.x, at.y - fs, font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, fs + 4.0)


## Over a base's lowest line: which of its guns bear on us from here, so that a
## pilot can choose a side before he is in reach (vision 28 Dec). Nothing for
## ships: they turn, and reading them is the pilot's skill.
func _guns_facing(font: Font, s: Node) -> void:
	if not base_said.begins_with("A match"):
		facing_said = ""
		return
	var now := Time.get_ticks_msec() * 0.001
	if facing_said == "" or _facing_of != s.ship_id or now >= _facing_at:
		_facing_at = now + 0.25
		_facing_of = s.ship_id
		facing_said = Gunnery.facing_words(s, mine)
	facing_rect = _label_box(font, base_rect.position + Vector2(0, -8.0), facing_said, 14)
	_label(font, facing_rect.position + Vector2(0, facing_rect.size.y - 4.0), facing_said, Color(1, 1, 1, 0.9), 14)


## The target window (SIMPLE): name, distance and hull; the live picture
## from your side with clickable tiles (gunners aim here).
func _simple_card(font: Font) -> void:
	var s: Node = cards[0]
	var hr := _rects[1]
	var locked: bool = mine.target_id == s.ship_id
	draw_rect(Rect2(hr.position, Vector2(hr.size.x, 34.0)), Color(0.02, 0.03, 0.06, 0.9 * _win_a))   # title strip: red name on dark, not grey (vision r11b)
	_lock_a = move_toward(_lock_a, float(locked), get_process_delta_time() / WINDOW_FADE)
	_card_frame(hr, _lock_a, _win_a)
	# Hull % only on Tab (G: no winning bar; damage reads from the tiles).
	var title := "%s%s   %s%s" % [Clarity.target_word(s) + "  " if locked or Sides.is_free(s) else "", Sides.titled(s), Clarity.metres(s.global_position.distance_to(mine.global_position)), ("   hull %d %%" % roundi(s.health_fraction() * 100)) if Clarity.informed else ""]
	# A title is never cut by its own frame (QA r11: "... Vanguard  71"):
	# the class word goes first, then the type shrinks; the distance stays.
	var tfs := 18
	# An enemy's team by its shape, always, not only on Tab.
	var tm := _title_sign(s)
	var room := hr.size.x - 22.0 - tm
	if font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > room:
		title = title.replace(s.mark_title(), s.mark_name())
	while tfs > 12 and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > room:
		tfs -= 1
	if tm > 0.0 and _win_a >= 1.0:
		TeamSign.draw(self, hr.position + Vector2(18, 17), TeamSign.LEAST, s.team)
	Clarity.name_dist(self, font, hr.position + Vector2(12 if tm == 0.0 else 37, 24), title, Color(TARGET_COL if locked else Clarity.ship_glow(s), _win_a), tfs)
	if _win_a < 1.0:
		return   # still opening or closing: frame, name and picture only
	if not locked and Clarity.informed and controller.watched() == null:   # focused HUD: the how-to only on Tab
		_label(font, hr.position + Vector2(12, hr.size.y - 12), "click the title to make it your target", Color(1, 1, 1, 0.6), 13)
	# A base says what it takes before the first shot, locked or only looked at;
	# that is the one line there is room for.
	base_said = FieldPost.base_words(s) if s.team != mine.team else ""
	match_said = FieldPost.match_words(s, mine.team, Clarity.informed)
	var seen := Gunnery.roof_seen_words(s, mine)   # how far it reaches a frigate; that it has fired at a ship as small as mine
	var roof := seen if seen != "" else match_said if match_said != "" else (Gunnery.roof_gun_words(s, mine) if locked else "")
	if roof != "":
		var rfs := 14
		while rfs > 11 and font.get_string_size(roof, HORIZONTAL_ALIGNMENT_LEFT, -1, rfs).x > hr.size.x - 22.0:
			rfs -= 1
		base_rect = _label_box(font, hr.position + Vector2(12, hr.size.y - (30.0 if not locked and Clarity.informed else 12.0)), roof, rfs)
		_label(font, base_rect.position + Vector2(0, base_rect.size.y - 4.0), roof, Color(1, 1, 1, 0.9), rfs)
	_guns_facing(font, s)
	var off := OffMarks.status(s)
	shield_said = ""
	open_said = ""
	gunless_said = ""
	_off_lines = 1
	if s.cloak == Cloak.FADING and s.team != mine.team:
		_window_words(font, hr, CloakWords.window(s))
	elif s.team != mine.team and TakeWords.friends(arena, s, mine.team) > 0:
		TakeWords.figure(self, hr.position + Vector2(20, 41), 16.0)
		var cw := "YOUR CREW ABOARD: " + TakeWords.WARN
		if font.get_string_size(cw, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > hr.size.x - 44.0:
			cw = "YOUR CREW ABOARD"   # the small window; the plate at the target has the rest
		_label(font, hr.position + Vector2(32, 54), cw, TakeWords.INK, 14)
	elif s.get("loading_in") == true:
		# Still under its loading cover (clarity's words, plain colour):
		# said while true, gone the frame it clears. Shields are moot then.
		var lw := "LOADING IN: takes no damage, can't fire yet"
		var lfs := 15
		while lfs > 11 and font.get_string_size(lw, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs).x > hr.size.x - 22.0:
			lfs -= 1
		_label(font, hr.position + Vector2(12, 54), lw, Color(1, 1, 1, 0.9), lfs)
	elif off != "":
		var ln := 0
		for lt in preload("res://scripts/clarity/volley_bar.gd").wrap_items(font, off, hr.size.x - 24.0, 15).split("\n"):
			_label(font, hr.position + Vector2(12, 54 + 19 * ln), lt, Color.WHITE, 15)
			ln += 1
		_off_lines = ln
	elif s.team != mine.team and GunsLost.target(s) != "":
		gunless_said = GunsLost.target(s)
		_window_words(font, hr, gunless_said)
	elif shield_words.of(mine, s) != "":
		shield_said = shield_words.said
		_window_words(font, hr, shield_said)
		open_said = shield_words.open_said
		if open_said != "":
			_off_lines = 2
			_label(font, hr.position + Vector2(12, 73), open_said, Color.WHITE, 15)
	elif _vault_line(s) != "":
		_window_words(font, hr, vault_said)
	elif s.alive and s.shield_max > 0.0 and s.shield_hp <= 1.0:
		_label(font, hr.position + Vector2(12, 54), "SHIELD DOWN", Color(0.75, 0.65, 1.0), 15)
	# Where its crew comes back (vision 23 Dec): a thing to aim at.
	var sl := StationMark.line(arena, s, _knows_medbay(s))
	station_said = sl if s.team != mine.team or FieldPost.is_post(s) else ""
	if station_said != "":
		var sfs := 14   # "REBUILD ITS REACTOR to take it  ·  38 % shot apart" in the smallest window
		while sfs > 11 and font.get_string_size(sl, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x > hr.size.x - 22.0:
			sfs -= 1
		base_rect = _label_box(font, hr.position + Vector2(12, hr.size.y - (30.0 if not locked and Clarity.informed else 12.0)), sl, sfs)
		_label(font, base_rect.position + Vector2(0, base_rect.size.y - 4.0), sl, Color(1, 1, 1, 0.9), sfs)
	_ship_parts(1, s, font)
	_from_you(1, s, font)
	_off_card(s, font)


var note_rect := Rect2()  # guard: the words at the part you point at ...
var note_boxes := []      # ... and the boxes on it and on what covers it

## Where the words of the part you point at stand in window `w`: boxes[0] is the part.
static func note_place(size_: Vector2, boxes: Array, w: Rect2) -> Rect2:
	var b: Rect2 = boxes[0]
	var inner := w.grow(-6.0)
	var all: Rect2 = boxes.reduce(func(x: Rect2, y: Rect2) -> Rect2: return x.merge(y))
	var x := clampf(b.get_center().x - size_.x * 0.5, inner.position.x, maxf(inner.position.x, inner.end.x - size_.x))
	var tries := [Vector2(b.end.x + 6.0, b.position.y - 17.0), Vector2(all.end.x + 6.0, b.position.y - 17.0), Vector2(b.position.x - 6.0 - size_.x, b.position.y - 17.0),
		Vector2(all.position.x - 6.0 - size_.x, b.position.y - 17.0), Vector2(x, all.end.y + 6.0), Vector2(x, all.position.y - 6.0 - size_.y)]
	for at: Vector2 in tries:
		var q := Rect2(at, size_)
		if inner.encloses(q) and not boxes.any(func(o: Rect2) -> bool: return o.grow(2.0).intersects(q)):
			return q
	return Rect2(Vector2(x, clampf(all.end.y + 6.0, inner.position.y, inner.end.y - size_.y)), size_)


var own_head := Rect2()   # guard: my ship's title and signs in the big view, empty = not there

func _own_header(font: Font) -> void:
	own_head = Rect2()
	# With TAB the plan says the same name and hull, and the team store stands
	# where this row would (vision, 29 Dec): one title, never half under a panel.
	var plan: Control = controller.own_panel
	if plan != null and plan.is_visible_in_tree() and plan.modulate.a > 0.05:
		return
	var hr := _rects[0]
	var title: String = "YOUR SHIP  " + mine.display_name()
	var wide := maxf(font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x, _parts_icons_width(mine))
	own_head = Rect2(hr.end.x - 18.0 - wide, 10.0, wide, 66.0)
	_label(font, Vector2(hr.end.x - 18.0 - font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x, 32), title, Clarity.glow(mine.team), 22)
	# Parts as icons with counts (what you still have), right-aligned.
	var iw := _parts_icons_width(mine)
	_parts_icons(Vector2(hr.end.x - 18.0 - iw, 42.0), mine, font)
	var ly := 76.0
	if mine.shield_max > 0.0:
		var w := 220.0
		var bx := hr.end.x - 18.0 - w
		draw_rect(Rect2(bx, ly - 9.0, w, 7), Color(0.15, 0.15, 0.25))
		draw_rect(Rect2(bx, ly - 9.0, w * clampf(mine.shield_hp / mine.shield_max, 0.0, 1.0), 7), Color(0.6, 0.5, 1.0))


const PART_ICONS := [
	["HULL", ""], ["Cockpit", "icon_helm"], ["Reactor", "icon_reactor"], ["Thrusters", "icon_engine"], ["Guns", "icon_laser"],
	["Shield", "icon_shield"], ["PD", "icon_pd"], ["Jump", "icon_jump"], ["Medbay", "icon_medbay"]]
var _icon_tex := {}


func _icon(name: String) -> Texture2D:
	if not _icon_tex.has(name):
		var p := "res://assets/icons/rooms/%s.png" % name
		_icon_tex[name] = load(p) if ResourceLoader.exists(p) else null
	return _icon_tex[name]


## [label, icon, ok, total] for each part group the ship has (+ hull %).
func _part_groups(ship: Node) -> Array:
	var counts := {}
	for part in ship.parts_summary().split("  ", false):
		var sp: PackedStringArray = String(part).rsplit(" ", true, 1)
		if sp.size() == 2 and "/" in sp[1]:
			counts[sp[0]] = [int(sp[1].get_slice("/", 0)), int(sp[1].get_slice("/", 1))]
	var out := []
	for e in PART_ICONS:
		if e[0] == "HULL":
			if Clarity.informed:   # hull bar only on Tab (G: no winning bar)
				out.append(["HULL", "", roundi(ship.health_fraction() * 100), 100])
		elif counts.has(e[0]):
			out.append([e[0], e[1], counts[e[0]][0], counts[e[0]][1]])
	return out


func _chip_w(g: Array) -> float:
	if g[0] == "HULL":
		return 74.0
	return 30.0 if g[3] <= 1 else 62.0


func _parts_icons_width(ship: Node) -> float:
	var w := 0.0
	for g in _part_groups(ship):
		w += _chip_w(g) + 4.0
	return w


const CHIP_FLASH_S := 1.6
var _chip_seen := {}   # "ship:group" -> last count seen
var _fog_seen := {}    # ship id -> last time its mark showed (nebula fade)
var _chip_lost := {}   # "ship:group" -> time a part of it was lost


## FTL-style part row: an icon per system ("have/total" when it has several);
## a lost one is dimmed with a white X, all lost = black chip with a big X.
## Hull is a small bar. Shape + words, never colour alone.
func _parts_icons(at: Vector2, ship: Node, font: Font) -> void:
	var x := at.x
	var now := Time.get_ticks_msec() / 1000.0
	for g in _part_groups(ship):
		var r := Rect2(x, at.y, _chip_w(g), 24.0)
		draw_rect(r, Color(0.02, 0.03, 0.06, 0.8))
		# Just lost one: the chip flashes and pulses for a moment, so a loss
		# is seen when it happens (G clip 03: "damage is badly shown").
		var key: String = "%d:%s" % [ship.ship_id, g[0]]
		if g[0] != "HULL":
			var prev: int = _chip_seen.get(key, g[2])
			if g[2] < prev:
				_chip_lost[key] = now
			_chip_seen[key] = g[2]
		var age: float = now - _chip_lost.get(key, -10.0)
		if age < CHIP_FLASH_S:
			var k := 1.0 - age / CHIP_FLASH_S
			draw_rect(r.grow(3.0 + 3.0 * k), Color(1, 1, 1, 0.55 * k))
			draw_rect(r.grow(2.0), Clarity.ACT, false, 2.0 + 2.0 * k * (0.5 + 0.5 * sin(age * 18.0)))
		if g[0] == "HULL":
			var f: float = g[2] / 100.0
			var col := Clarity.wear(f)
			draw_rect(Rect2(r.position + Vector2(4, 16), Vector2((r.size.x - 8) * f, 5)), col)
			_label(font, r.position + Vector2(4, 13), "HULL %d %%" % g[2], Color(1, 1, 1, 0.9), 11)
		else:
			var ok: int = g[2]
			var total: int = g[3]
			var tex := _icon(g[1])
			var tint := Color(1, 1, 1, 0.95) if ok == total else (Clarity.WORN if ok > 0 else Color(1, 1, 1, 0.4))
			if ok == 0:
				draw_rect(r, Color(0, 0, 0, 0.92))
			if tex:
				draw_texture_rect(tex, Rect2(r.position + Vector2(4, 2), Vector2(20, 20)), false, tint)
			if total > 1:
				_label(font, r.position + Vector2(28, 17), "%d/%d" % [ok, total], tint, 13)
			if ok < total:
				var xc := r.position + Vector2(14, 12)
				var k := 7.0 if ok == 0 else 4.0
				draw_line(xc + Vector2(-k, -k), xc + Vector2(k, k), Color.BLACK, 4.0)
				draw_line(xc + Vector2(k, -k), xc + Vector2(-k, k), Color.BLACK, 4.0)
				draw_line(xc + Vector2(-k, -k), xc + Vector2(k, k), Color.WHITE, 2.0)
				draw_line(xc + Vector2(k, -k), xc + Vector2(-k, k), Color.WHITE, 2.0)
		draw_rect(r, Color(1, 1, 1, 0.25), false, 1.0)
		x += r.size.x + 4.0


## One target card's overlay: title bar (click to lock), stats, shield, the
## shots in flight between you and it, its parts and facing.
func _card(c: int, font: Font) -> void:
	var i := c + 1
	var s: Node = cards[c]
	var hr := _rects[i]
	var locked: bool = mine.target_id == s.ship_id
	var firing: bool = controller._fx.fires_most == s.ship_id
	var bg := Color(0.2, 0.19, 0.17, 0.75) if locked else Color(0, 0, 0, 0.6)
	if hover_card == c:
		bg = bg.lightened(0.15)
	draw_rect(Rect2(hr.position, Vector2(hr.size.x, TITLE_H)), bg)
	var died := 0.0 if locked else died_ink(Time.get_ticks_msec() / 1000.0)
	draw_rect(hr, Clarity.TARGET if locked else Color(1, 1, 1, 0.2).lerp(Clarity.TARGET, died), false, 3.0 if locked else 1.0 + 2.0 * died)
	var title: String = "%d  %s%s" % [c + 1, Clarity.target_word(s) + "  " if locked or Sides.is_free(s) else "", Sides.titled(s)]
	var tm := _title_sign(s)
	if tm > 0.0:
		TeamSign.draw(self, hr.position + Vector2(20, 17), TeamSign.LEAST, s.team)
	_label(font, hr.position + Vector2(14 + tm, 24), title, Clarity.TARGET if locked else Clarity.ship_glow(s), 20)
	if not locked:
		_label(font, hr.position + Vector2(hr.size.x - 150, 24), "click here: lock", Color(1, 1, 1, 0.55), 13)
	var dist: float = mine.global_position.distance_to(s.global_position)
	_label(font, hr.position + Vector2(14, 44), Clarity.metres(dist), Color(0.9, 0.9, 0.95), 13)
	_parts_icons(hr.position + Vector2(70, 28), s, font)
	if s.shield_max > 0.0:
		var w := 160.0
		var bx := hr.position.x + 14.0
		draw_rect(Rect2(bx, hr.position.y + 52, w, 6), Color(0.15, 0.15, 0.25))
		draw_rect(Rect2(bx, hr.position.y + 52, w * clampf(s.shield_hp / s.shield_max, 0.0, 1.0), 6), Color(0.6, 0.5, 1.0))
		_label(font, Vector2(bx + w + 8, hr.position.y + 62), "SHIELD" if s.shield_hp > 1.0 else "SHIELD DOWN", Color(0.7, 0.6, 1.0), 12)
	if c == 0:   # both lines together, under the bar of distance
		shield_said = shield_words.of(mine, s) if s.shield_max > 0.0 else ""
		open_said = shield_words.open_said if shield_said != "" else ""
		var sy := hr.position.y + TITLE_H + (40.0 if TakeWords.friends(arena, s, mine.team) == 0 or s.team == mine.team else 74.0)
		_label(font, Vector2(hr.position.x + 14, sy), shield_said if shield_said != "" else _vault_line(s), Color.WHITE, 15)
		_label(font, Vector2(hr.position.x + 14, sy + 20.0), open_said, Color.WHITE, 15)
	if firing:
		_fire_words(font, hr.position + Vector2(hr.size.x - 190, 56), _at_you(), 18)
	_lane(c, Rect2(hr.position.x + 14, hr.position.y + TITLE_H + 8, hr.size.x - 28, 14))
	if s.team != mine.team and TakeWords.friends(arena, s, mine.team) > 0:
		var cat := Vector2(hr.position.x + 14, hr.position.y + TITLE_H + 32)
		draw_rect(Rect2(cat, Vector2(330.0, 24.0)), Color(0.02, 0.03, 0.06, 0.86))
		TakeWords.figure(self, cat + Vector2(12, 4), 16.0)
		_label(font, cat + Vector2(24, 17), "YOUR CREW ABOARD: " + TakeWords.WARN, TakeWords.INK, 14)
	_ship_parts(i, s, font)
	_facing(i, s)
	_from_you(i, s, font)
	var worth := FieldPost.match_words(s, mine.team, Clarity.informed)
	if c == 0:
		match_said = worth
	if worth != "":
		_label(font, Vector2(hr.position.x + 14, hr.end.y - (30.0 if c == 0 and more > 0 else 12.0)), worth, Color(1, 1, 1, 0.9), 14)
	if c == 0 and more > 0:
		_label(font, Vector2(hr.position.x + 14, hr.end.y - 10), "+%d more enemies nearby (radar)" % more, Color(1, 1, 1, 0.6), 13)


var vault_said := ""   # guard: the window's line about a shut vault your guns aim at

## "VAULT SHUT: a frigate is near, hits count about a third", "" = none. DEEP goes first.
func _vault_line(s: Node) -> String:
	vault_said = ""
	if mine != null and mine.target_id == s.ship_id and mine.target_module >= 0:
		var l := VaultWords.line(s, mine.target_module, arena, mine.team)
		if l != "":
			vault_said = "VAULT " + l
	return vault_said


## Aim lines (G 18:34): from each of your guns to where its shot would land,
## drawn in the target window, so you see where you shoot from and what is
## in the way. An ally in the line turns it into a warning.
## Every line starts from the YOU arrow (vision, 28 Dec: bare lines came from
## nowhere) and ends where the shot does. A shot that passes the target by has none.
func _aim_lines(i: int, s: Node, font: Font) -> void:
	aim_drawn.clear()
	var seat: String = controller.my().get("seat", "")
	if seat == "" or mine == null:
		return
	var title := SIMPLE_TITLE_H if Clarity.simple() else TITLE_H
	var area := _rects[i].grow(-2.0).grow_side(SIDE_TOP, 2.0 - title)   # never through the title's words
	var want: Vector3 = s.global_position
	if hover_ship == s and aim_point != null and _aim_view == i:
		want = aim_point
	elif mine.target_id == s.ship_id and mine.target_module >= 0 and mine.target_module < s.cells.size():
		want = s.global_transform * s.cell_pos(mine.target_module)
	var ally_hit: Node = null
	var n := 0
	if _you_line.is_empty():
		return
	for g in mine.types.size():
		if n >= 6:
			break
		if mine.seat_of[g] != seat or mine.hp[g] <= 0.0 or not Defs.MODULES.get(mine.types[g], {}).has("weapon"):
			continue
		n += 1
		var m: Vector3 = mine.global_transform * mine.cell_pos(g)
		var dir := (want - m).normalized()
		if seat == "helm":
			dir = Gunnery.fire_dir(mine, g, dir)   # pilot guns fire along their mount
		if not Gunnery.on_target(mine, g, s, dir):
			continue
		dir = Gunnery.shot_dir(mine, g, dir)
		# The weapons thread's prediction: arc, own parts in the way, shields,
		# rocks, allies; the straight line at the gun's full range.
		var ph: Dictionary = ShipSystems.predict_hit(mine, g, dir)
		var hit_at: Vector3 = ph.point
		var hit_ship: Node = arena.ships.get(int(ph.ship_id)) if int(ph.ship_id) != 0 and not ph.own_block else null
		var bears: bool = ph.in_arc and not ph.own_block
		# Near a black hole the line bends exactly as the shot will (vision:
		# what you see is what the shot does), sampled from the same function.
		var bent: PackedVector3Array = _bent_path(m, dir, m.distance_to(hit_at))
		var meets := func(q: Vector3) -> bool: return q.distance_to(s.global_position) < s.radius * 1.2   # a bent shot: by its path
		if not bent.is_empty():
			if not range(1, bent.size()).any(func(k: int) -> bool: return meets.call(Geometry3D.get_closest_point_to_segment(s.global_position, bent[k - 1], bent[k]))):
				continue
			var colb := Color(Color("fffbe8"), 0.6)
			var prev = _project(i, bent[0])
			var entered := false
			for k in range(1, bent.size()):
				var q = _project(i, bent[k])
				if prev != null and q != null:
					var sg := _clip(prev, q, area)
					if not sg.is_empty():
						if not entered:
							entered = true
							draw_line(_you_line[0], sg[0], colb, 1.5)
						draw_line(sg[0], sg[1], colb, 1.5)
				prev = q
			if entered and prev != null and area.has_point(prev):
				draw_arc(prev, 5.0, 0, TAU, 12, colb, 2.0)
			continue
		var past: Vector3 = Geometry3D.get_closest_point_to_segment(s.global_position, m, m + dir * maxf(m.distance_to(hit_at), m.distance_to(s.global_position)))
		# A near miss ends beside the target, not far behind it.
		var lands: bool = m.distance_to(hit_at) <= m.distance_to(past) + s.radius * 1.2
		var friendly: bool = bool(ph.ally) and bears
		if friendly:
			ally_hit = hit_ship   # said also when it stands outside this picture
		var b = _project(i, hit_at if lands else past)
		if b == null or not area.has_point(b):
			continue
		aim_drawn.append([_you_line[0], b])
		var col := Color(1, 1, 1, 0.95) if friendly else Color(Color("fffbe8"), 0.55)
		if not bears:
			# Can't fire that way (outside its arc, or your own hull in the way).
			col = Color(0.6, 0.62, 0.68, 0.5)
			_dash_line(_you_line[0], b, col, 1.0)
		elif friendly:
			_dash_line(_you_line[0], b, col, 3.0)
		else:
			draw_line(_you_line[0], b, col, 1.5)
		if lands:
			draw_arc(b, 5.0, 0, TAU, 12, col, 2.0)
	if ally_hit:
		var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 110.0)
		var txt := "ALLY IN YOUR LINE OF FIRE: %s" % ally_hit.display_name()
		var at := Vector2(area.position.x + 12.0, area.end.y - 40.0)
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		draw_rect(Rect2(at - Vector2(6, 20), Vector2(tw + 42, 28)), Color(0, 0, 0, 0.75))
		var tri := at + Vector2(8, -6)
		draw_colored_polygon(PackedVector2Array([tri + Vector2(0, -10), tri + Vector2(9, 7), tri + Vector2(-9, 7)]), Color(1, 1, 1, pulse))
		draw_string(font, tri + Vector2(-2, 5), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.BLACK)
		_label(font, at + Vector2(24, 0), txt, Color(1, 1, 1, pulse), 17)


## Segment a-b clipped to rect r (Liang-Barsky); [] when fully outside.
## The path a shot from `from` along `dir` really takes past black holes
## (Phenomena.advance_shot), or empty when no hole is near the straight line.
func _bent_path(from: Vector3, dir: Vector3, length: float) -> PackedVector3Array:
	var gal = arena.get("galaxy")
	if gal == null or gal.phenomena == null:
		return PackedVector3Array()
	var near := false
	for h in gal.phenomena.holes_cached(gal.system_of(from)):
		var reach: float = float(h.M) * Phenomena.LENS_REACH
		var t: float = clampf((h.pos - from).dot(dir), 0.0, length)
		if (from + dir * t).distance_to(h.pos) < reach:
			near = true
			break
	if not near:
		return PackedVector3Array()
	var out := PackedVector3Array([from])
	var pos := from
	var vel := dir * 1000.0
	var step := clampf(length / 60.0, 20.0, 200.0)
	var went := 0.0
	while went < length and out.size() < 120:
		var r: Array = gal.phenomena.advance_shot(pos, vel, step / 1000.0)
		pos = r[0]
		vel = r[1]
		went += step
		out.append(pos)
		if r[2]:
			break   # swallowed: the line ends at the horizon
	return out


static func _clip(a: Vector2, b: Vector2, r: Rect2) -> Array:
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	for k in 4:
		var p: float = [-d.x, d.x, -d.y, d.y][k]
		var q: float = [a.x - r.position.x, r.end.x - a.x, a.y - r.position.y, r.end.y - a.y][k]
		if absf(p) < 1e-6:
			if q < 0.0:
				return []
			continue
		var t := q / p
		if p < 0.0:
			t0 = maxf(t0, t)
		else:
			t1 = minf(t1, t)
		if t0 > t1:
			return []
	return [a + d * t0, a + d * t1]


var _you_line := []      # the YOU arrow's inner end and the target's middle in this window
var aim_drawn := []      # guard: [start, end] of every aim line drawn


func _from_you(i: int, s: Node, font: Font) -> void:
	_you_marker(i, s, font)
	_aim_lines(i, s, font)


## Where YOU are seen from this card: an arrow on the card's edge pointing
## back at your ship, with a faint line of fire onto the target, so it is
## clear which side of the target faces your guns.
func _you_marker(i: int, s: Node, font: Font) -> void:
	_you_at.clear()
	_you_line = []
	var hr := _rects[i]
	var area := Rect2(hr.position + Vector2(10, TITLE_H + 30), hr.size - Vector2(20, TITLE_H + 40))
	var tc = _project(i, s.global_position)
	if tc == null:
		return
	# Direction on screen from the target toward your ship, also when it is so
	# close that it stands beside the camera.
	var off: Vector3 = _cams[i].global_basis.inverse() * (mine.global_position - s.global_position)
	var dir := Vector2(off.x, -off.y)
	if dir.length() < off.length() * 0.1:
		return
	dir = dir.normalized()
	# Walk from the target to the card's edge.
	var t := INF
	for a in 2:
		if absf(dir[a]) > 1e-4:
			var lim: float = (area.end[a] if dir[a] > 0.0 else area.position[a])
			t = minf(t, (lim - tc[a]) / dir[a])
	var edge: Vector2 = (tc + dir * t).clamp(area.position, area.end)
	var col := Clarity.glow(mine.team)
	# Line of fire: a soft wedge from the edge onto the target.
	var side := dir.orthogonal() * maxf(10.0, _tile_px(i, s) * s.radius * 0.45)
	draw_colored_polygon(PackedVector2Array([edge, tc + side, tc - side]), Color(col, 0.06))
	# The arrow and label, pointing out toward your ship.
	var tip := edge
	var back := edge - dir * 18.0
	draw_colored_polygon(PackedVector2Array([tip, back + dir.orthogonal() * 10.0, back - dir.orthogonal() * 10.0]), col)
	var label: String = "YOU" if controller.watched() == null else mine.mark_name()   # how far stands in the title over it
	var lw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	# Beside the arrow, never on it, on the side the lines do not go to.
	var lp := Vector2(tip.x + 18.0 if dir.x > 0.0 else tip.x - 18.0 - lw, tip.y + (5.0 if dir.y > 0.0 else 15.0))
	if absf(dir.x) > 0.5:
		lp.x = (tip.x + 22.0) if dir.x < 0.0 else (tip.x - 22.0 - lw)
		lp.y = tip.y + (28.0 if dir.y > 0.05 else -14.0)
	lp.x = clampf(lp.x, area.position.x, area.end.x - lw)
	lp.y = clampf(lp.y, area.position.y + 12.0, area.end.y + 6.0)
	# The dashes start past the label (one showed inside it: "YOU .800 m").
	var lr := Rect2(lp + Vector2(-4.0, -15.0), Vector2(lw + 8.0, 21.0))
	var from := edge
	var to: Vector2 = tc + dir * (_tile_px(i, s) * s.radius * 0.9)
	for k in 40:
		var q := edge.lerp(to, k / 40.0)
		if lr.has_point(q):
			from = edge.lerp(to, (k + 1) / 40.0)
	_dash_line(from, to, Color(col, 0.55), 1.5)
	_label(font, lp, label, col, 15)
	_you_line = [back, tc]
	_you_at = [lr, Rect2(back - Vector2(10, 10), Vector2(20, 20)).expand(tip)]


## The line to your target stops at words on the screen as at a panel: words are
## a panel for this rule, plate or not (vision, 28 Dec).
func _line_behind(a: Vector2, b: Vector2, col: Color, w: float) -> void:
	for piece: PackedVector2Array in Clarity.behind_words(PackedVector2Array([a, b])):
		_dash_line(piece[0], piece[piece.size() - 1], col, w)


func _dash_line(a: Vector2, b: Vector2, col: Color, w: float) -> void:
	var len := a.distance_to(b)
	if len < 1.0:
		return
	var d := (b - a) / len
	var x := 0.0
	while x < len:
		draw_line(a + d * x, a + d * minf(x + 7.0, len), col, w)
		x += 12.0


func _dashed_box(r: Rect2, col: Color) -> void:
	var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for k in 4:
		_dash_line(pts[k], pts[(k + 1) % 4], col, 2.0)


## A strip from you (left) to the card's ship (right) with every shot in
## flight between you, so you see volleys travel and when they arrive.
func _lane(c: int, r: Rect2) -> void:
	var s: Node = cards[c]
	var a := Vector2(r.position.x + 8, r.position.y + r.size.y / 2.0)
	var b := Vector2(r.end.x - 8, a.y)
	draw_rect(r, Color(0, 0, 0, 0.55))
	draw_line(a, b, Color(1, 1, 1, 0.2), 1.5)
	draw_circle(a, 4.0, Clarity.glow(mine.team))
	draw_circle(b, 4.0, Clarity.ship_glow(s))
	var from: Vector3 = mine.global_position
	var to: Vector3 = s.global_position
	var dist := from.distance_to(to)
	var line := (to - from) / maxf(dist, 0.01)
	for id in arena._proj_nodes:
		var m: MeshInstance3D = arena._proj_nodes[id]
		var rel: Vector3 = m.position - from
		var t := rel.dot(line) / maxf(dist, 0.01)
		if t < -0.05 or t > 1.05 or (rel - line * rel.dot(line)).length() > 40.0:
			continue
		var vel: Vector3 = m.get_meta("vel")
		var dy := -3.0 if vel.dot(line) > 0.0 else 3.0
		# Shots may use a shader material (no albedo): colour by relation.
		var col: Color = Clarity.ship_glow(s) if int(m.get_meta("rel", -1)) == arena.REL_ENEMY else Color("fffbe8")
		draw_circle(a.lerp(b, clampf(t, 0.0, 1.0)) + Vector2(0, dy), 3.0, col)


## A watcher is told what happens, nothing is addressed to them.
func _at_you() -> String:
	return "FIRING AT YOU" if controller.watched() == null else "FIRING"


const FIRE_PULSE := TAU * 1.7   # FIRING AT YOU: 1.7 soft pulses a second
var _marks_at := []     # brackets of the ships on screen this frame
var _quiet_marks := []  # and of wrecks: no other ship's name goes there first
var fire_marked := {}   # ship id -> true: says FIRING AT YOU itself (ship or edge arrow) this frame
var fire_edged := {}    # ship id -> plate: says it on its edge arrow this frame
var fire_listed := []   # ship ids on the side line this frame
var fire_drawn := 0     # frames drawn (guard)


## Ship id -> anything: who FIRING AT YOU names, the one that hurts you most (the
## same at every seat, clarity_fx.gd _see_fire).
func _attackers() -> Dictionary:
	if "--shot-firing" in OS.get_cmdline_user_args():
		var all := {}   # dev still: every enemy fires at you
		for id in arena.ships:
			if arena.ships[id].alive and arena.ships[id].team != mine.team:
				all[id] = true
		return all
	return {controller._fx.fires_most: true} if controller._fx.fires_most != 0 else {}


## The attackers with no mark of their own, on one line at the left: hidden by
## murk, or no room for their plate. A ship on screen and an edge arrow say
## FIRING AT YOU themselves, so nobody is named twice (vision, 23 Dec).
func _shooters(font: Font) -> void:
	fire_listed = []
	var who := []
	for id in _attackers():
		var s = arena.ships.get(id)
		if s == null or not s.alive or fire_marked.has(id):
			continue
		if not Clarity.simple() and cards.find(s) >= 0:
			continue   # BATTLE view: its card says it
		fire_listed.append(id)
		# In nebula murk you get the name, not where it hides.
		who.append([Sides.named(s), side_word(_cams[0].global_transform.affine_inverse() * s.global_position) if Clarity.in_sight(mine, s) else ""])
	if "--shot-also-firing" in OS.get_cmdline_user_args():
		who.append(["Mosquito", "behind"])   # dev still
	if not who.is_empty():
		_also_firing(font, side_line(who, not fire_marked.is_empty()).replace("FIRING AT YOU", _at_you()) + controller._fx.fire_more())


## Which way to look for a place seen from the camera (x right, y up, -z ahead).
static func side_word(local: Vector3) -> String:
	if local.z > maxf(absf(local.x), absf(local.y)):
		return "behind"
	if absf(local.x) >= absf(local.y):
		return "right" if local.x > 0.0 else "left"
	return "above" if local.y > 0.0 else "below"


## [[name, side], ...] as one line: "FIRING AT YOU, out of view: Ranger left,
## 2x Dart behind". ALSO only when a ship on screen fires at you too.
static func side_line(who: Array, others: bool) -> String:
	var n := {}
	for w in who:
		n[w] = int(n.get(w, 0)) + 1
	var parts := []
	for w in n:
		parts.append(("%s %s" % [w[0] if n[w] == 1 else "%dx %s" % [n[w], w[0]], w[1]]).strip_edges())
	if parts.size() > 3:
		parts = parts.slice(0, 3) + ["+%d more" % (parts.size() - 3)]
	return ("ALSO FIRING" if others else "FIRING") + " AT YOU, out of view: " + ", ".join(parts)


## On a plate, and a HUD block: distance labels and edge arrows step off it
## (QA r18b: "Prospector 663 m" was printed through it).
## Under the globe wherever that stands (below the store it ran through its
## glass, 28 Dec), a line lower while other words are there.
var also_rect := Rect2()   # its plate, also for the guard
func _also_firing(font: Font, text: String) -> void:
	var sz := Vector2(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 16.0, 28.0)
	var ball: Rect2 = controller._globe.get_global_rect()
	var top := ball.end.y + 6.0
	var plate := Rect2(Vector2(16.0, top), sz)
	for k in 27:   # under the globe first, then level with it to its right
		var r := Rect2(Vector2(16.0, top + 14.0 * k) if k < 14 else Vector2(ball.end.x + 10.0, top - 14.0 * (k - 13)), sz)
		if not Clarity.under_hud_but(r, also_rect) and not Clarity.own_ship_rect.intersects(r) and not Clarity.card_windows.any(func(w: Rect2) -> bool: return w.grow(10.0).intersects(r)):
			plate = r
			break
	also_rect = plate
	var at := plate.position + Vector2(8, 20)
	draw_rect(plate, Color(0.02, 0.03, 0.06, 0.86))
	_label(font, at, text, Color(1.0, 0.3, 0.2), 18)
	Clarity.add_block(Rect2(global_position + plate.position, plate.size))


## Top-left: top-down radar of everything within 400 m. Stems show height.
func _radar(font: Font) -> void:
	const R := 88.0
	const RANGE := 400.0
	var c := Vector2(24 + R, 24 + R)
	draw_circle(c, R + 4.0, Color(0, 0, 0, 0.65))
	draw_arc(c, R, 0, TAU, 48, Color(1, 1, 1, 0.25), 1.5)
	draw_arc(c, R * 0.5, 0, TAU, 48, Color(1, 1, 1, 0.12), 1.0)
	_label(font, c + Vector2(-R, R + 18), "RADAR 400 m", Color(1, 1, 1, 0.5), 12)
	var fwd: Vector3 = -mine.global_basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	for id in arena.ships:
		var s = arena.ships[id]
		if not Clarity.here(s):
			continue
		if not s.alive:
			continue
		var rel: Vector3 = s.global_position - mine.global_position
		var p := Vector2(rel.dot(right), -rel.dot(fwd)) / RANGE * R
		if p.length() > R:
			p = p.normalized() * R
		var col := Clarity.ship_glow(s)
		var h := clampf(rel.y / RANGE * R, -R * 0.4, R * 0.4)
		var at := c + p
		if absf(h) > 2.0:
			draw_line(at, at - Vector2(0, h), Color(col, 0.6), 1.5)
		var top := at - Vector2(0, h)
		var sz: float = 4.0 + s.radius * 0.6
		if s == mine:
			draw_colored_polygon(PackedVector2Array([top + Vector2(0, -sz), top + Vector2(sz * 0.7, sz * 0.7), top + Vector2(-sz * 0.7, sz * 0.7)]), Color.WHITE)
		elif s.team == mine.team:
			draw_circle(top, sz * 0.7, col)
		else:
			draw_colored_polygon(PackedVector2Array([top + Vector2(0, -sz), top + Vector2(sz, 0), top + Vector2(0, sz), top + Vector2(-sz, 0)]), col)
			var n := cards.find(s)
			if n >= 0:
				_label(font, top + Vector2(sz + 2, -sz), str(n + 1), col, 12)
		if s.ship_id == mine.target_id:
			draw_arc(top, sz + 4.0, 0, TAU, 16, Clarity.TARGET, 2.0)
		if controller._fx.shooters.has(s.ship_id):
			var pulse := 0.5 + 0.5 * sin(Defs.game_time() * FIRE_PULSE)
			draw_arc(top, sz + 8.0, 0, TAU, 16, Color(1.0, 0.2, 0.1, 0.4 + 0.6 * pulse), 2.5)


func _label(font: Font, pos: Vector2, text: String, col: Color, fs: int) -> void:
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0, 0, 0, 0.85 * col.a))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Clarity.ink(col))
