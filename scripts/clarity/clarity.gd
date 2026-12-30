class_name Clarity
## Switchable readability options, so different ways of showing a 3D fight
## can be compared in game. F1 shows the list; F2..F6 change one option each.
## Every option draws the REAL world (what you see is what you play): no
## fake 2D stand-ins.

enum View { BATTLE, DUEL, CHASE, SIMPLE, AUTO }
const VIEW_NAMES := ["BATTLE: your ship on the left, a card per enemy on the right",
	"DUEL: your ship and one target side by side",
	"CHASE: one camera behind your ship, old markers",
	"SIMPLE: one big view behind your ship, your target in a window",
	"AUTO: SIMPLE while calm; in a fight the target window grows and gunners get the BATTLE cards"]

## SIGHT RADIUS (G 2026-12-08): ships farther than this from you are not
## drawn or marked at all; planets, rocks and asteroid fields stay visible.
## One knob, a little beyond the longest weapon range (900 m).
const SIGHT_RADIUS := 1100.0

## True if a ship is close enough to your ship to be seen (sight radius).
## System on screen (galaxy matches): set every frame by the galaxy from the
## VIEWED ship (seat, walk, killcam, ally view, spectate), -1 = no galaxy.
## Space-local: every system sits at the origin, so a ship of another
## system can share coordinates with yours; nothing of it may show.
static var view_sys := -1
## Camera far plane for the system on screen (set with view_sys): its whole
## width plus its sun's glow, never past Space.FAR. Space-local: a far plane
## sized to the galaxy would reach into nothing (other systems are hidden).
## Nothing comes nearer to a camera outside a ship. How far off the picture still
## tells near from far goes by this: at the usual 5 cm a star 100 km away and the
## light before its face came out in either order (black star, 24 Dec).
const NEAR_OUTSIDE := 0.5
static var view_far := 0.0


## A distance as every sign writes it: "720 m", and from a kilometre on
## "1.7 km", on every plate and label (vision, 29 Dec).
static func metres(d: float) -> String:
	return "%.1f km" % (d / 1000.0) if roundf(d) >= 1000.0 else "%d m" % roundi(d)


## Places and ships that stand named in the picture: [words, where, frame]. A
## lesson's marker on the same thing says neither name nor distance again.
static var named := {}

static func name_said(words: String, where: Vector3) -> void:
	named[words] = [where, Engine.get_process_frames()]


static func is_named(words: String, where: Vector3, near := 150.0) -> bool:
	return words != "" and named.keys().any(func(k: String) -> bool:   # "DRONE" is said by "Practice drone"
		return k.to_upper().contains(words.to_upper()) and Engine.get_process_frames() - int(named[k][1]) <= 2 and (named[k][0] as Vector3).distance_to(where) < near)


## The one ship a person calls theirs: the one they last sat or stood in, else, in
## a fight with a set fleet, the one rebuilt in its place. In a galaxy match
## every ship has fleet slot 0: a dead pilot's only ship was gone and the screen
## said "your Shuttle Mosquito flies on" of a friend's (QA, 25 Dec).
static func my_ship(arena: Node, me: Dictionary) -> Node:
	var ok := func(s: Node) -> bool: return s != null and s.alive and s.team == me.get("team", -1) and not s.design.get("base", false)
	var last: Node = arena.ships.get(int(me.get("last_ship", 0)))
	if ok.call(last):
		return last
	if arena.match_rules:
		return null
	for s: Node in arena.ships.values():
		if ok.call(s) and int(s.get_meta("slot", -2)) == int(me.get("home", -1)):
			return s
	return null


## Places for an arrow on the edge r, nearest to p first, all on p's side of the
## middle: it slides ALONG its edge and round the corner when a panel is in its
## way. Stepping inward, arrows that mean "left" stood on the right of the
## screen (a raid filmed on 25 Dec).
static func edge_slots(r: Rect2, p: Vector2, step := 20.0) -> Array:
	var c := r.get_center()
	var way := (p - c).normalized()
	var out := [p]
	for a in 2:   # 0: top and bottom, 1: left and right
		var n := int(r.size[a] / step)
		for k in n + 1:
			for side: float in [r.position[1 - a], r.end[1 - a]]:
				var q := Vector2()
				q[a] = r.position[a] + r.size[a] * k / n
				q[1 - a] = side
				# Round the corner only where the arrow still points off the
				# screen: one at the bottom that points up says nothing.
				if (q - c).dot(p - c) > 0.0 and way[1 - a] * signf(q[1 - a] - c[1 - a]) > 0.2:
					out.append(q)
	out.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.distance_squared_to(p) < y.distance_squared_to(p))
	return out


## A plate that names a ship with its distance: the name in its team's colour,
## the distance in white, or, behind a team's colour, in a grey as strong as the
## name and no stronger (vision, 28 Dec: in grey the name was the dimmer one).
static var _metres_re := RegEx.create_from_string("(nearest )?[0-9][0-9,.]* k?m(?![a-z])")

static func name_dist(on: CanvasItem, font: Font, at: Vector2, text: String, col: Color, fs: int, edge := 5, dark := 0.85) -> void:
	on.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, edge, Color(0, 0, 0, dark * col.a))
	var found := _metres_re.search_all(text)
	if found.is_empty():
		on.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink(col))
		return
	var a := found[-1].get_start()
	var b := found[-1].get_end()
	var num := number_ink(col)
	col = ink(col)
	for run: Array in [[text.left(a), 0, col], [text.substr(a, b - a), a, num], [text.substr(b), b, Color(1, 1, 1, col.a) if text.ends_with(" MORE") else col]]:   # "· 1 MORE" belongs to the warning, not to the name (vision, 29 Dec)
		if run[0] != "":
			on.draw_string(font, at + Vector2(font.get_string_size(text.left(run[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, 0), run[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, run[2])


static func far() -> float:
	return view_far if view_far > 0.0 else Space.FAR


## True when s is in the system on screen (always outside galaxy matches).
static func here(s: Node) -> bool:
	if view_sys < 0 or s == null:
		return true
	var sy = s.get("system")
	return sy == null or int(sy) < 0 or int(sy) == view_sys


## The pilot room's one name on this ship, everywhere on the HUD (vision:
## a Frigate's header, prompt, supply row and notices all say BRIDGE).
static func brain_word(ship: Node) -> String:
	if ship != null:
		if FieldPost.is_post(ship):
			return "REACTOR"
		for b in ["command", "bridge"]:
			if b in ship.types:
				return ShipInterior.module_label(b)
	return "COCKPIT"


## 0..1: how deep the viewed ship is in a solar prominence (1 = inside the
## tube, burning; eases to 0 within PROM_NEAR m outside). Set by body_warn
## from the same tube test as the burn; art's screen-edge heat shimmer
## reads it (the tube itself fades near the camera).
static var prominence_in := 0.0
const PROM_NEAR := 60.0


static func in_sight(mine: Node, s: Node) -> bool:
	if s.get("stowed") == true:
		return false   # a spare in its Outpost's hangar (galaxy): not out in space
	if not here(s):
		return false   # another system (space-local: same coordinates, other space)
	if mine == null or s == mine:
		return true
	return fog_sees(mine.global_position, s, mine.team)


## Nebula sight (art r3 / vision): set every 0.2 s by body_warn from the ship
## you view. Inside a glowing nebula you see 600 m, in a dark one 300 m
## (Phenomena sight constants); a ship inside cover is unseen past its own
## limit too. fog_phen = the galaxy's Phenomena, or null outside the galaxy.
static var fog_limit := INF
## Names on the where-you-are plate (body_warn), e.g. "ION NEBULA": the
## same name's world labels hide while you are in it (vision r13).
static var plate_names: Array = []
## The body the distance plate at the top names just now ("" without one): its
## own label in space stays away meanwhile (vision, 24 Dec: one name at a time).
static var plate_body := ""
## Where a ship lost in the fog is lost ("LOST IN ..."), by fog_kind.
static func lost_where() -> String:
	match fog_kind:
		"TANGLED SPACE":
			return "TANGLED SPACE"
		"STELLAR WIND":
			return "THE DUST"
		"SOOT":
			return "THE SOOT"
		"GAS DISC":
			return "THE GAS"
	return "THE NEBULA"


static var fog_kind := ""   # "GLOWING NEBULA", "DARK NEBULA", "TANGLED SPACE", "STELLAR WIND", "SOOT", "GAS DISC" or ""
static var fog_phen = null
## Dev shots that fly their own camera set it, so the fog line reads from the view they save.
static var shot_cam: Camera3D = null
## Seconds a ship mark fades after nebula cover swallows it (vision: never blink out).
static var lost_fade := 1.6
## When the pilot's SHIFT/SPACE travel row last drew (other lines skip what it says).
static var travel_row_at := -10.0
## Your own ship's box on screen while piloting (world labels keep off it).
static var own_ship_rect := Rect2()
static var own_ship_frame := -10
## Your own ship on the screen now, locked on or not; nothing once another
## seat has the view.
static func own_ship_now() -> Rect2:
	return own_ship_rect if Engine.get_process_frames() - own_ship_frame <= 2 else Rect2()
## Training sheet stills (tutorial.gd _sheet_shot): no target window while set.
static var sheet_bare := false
## A sheet still without the pilot's nose ring and stick dot (tutorial "sheet_hide": ["aim"]).
static var sheet_no_aim := false
## Dev sheet stills (training): no ship brackets or name plates.
static var sheet_no_marks := false
## Dev sheet stills (training): no wreck clock or take plate.
static var sheet_no_clock := false
## The on-foot title plate (INSIDE ..., HEALTH, AIR) this frame, for the big
## notice line, which must not slide under it (QA r13).
static var top_plate := Rect2()
## The big notice line as laid out this frame (set by the player controller
## the moment it places it), so a world label never prints over a notice on
## the frame it appears (QA r14: compass "S" over SCOUTING).
static var notice_rect := Rect2()
static var notice_frame := -10
## The economy's small notices as drawn last: they queue under the big one,
## which therefore never steps aside for them.
static var side_notices: Array = []
## You sit in a ship that is in a fight: the top middle has its two fixed
## plates, NOW (INCOMING's place) and STANDS (TopPlates).
static var fight_now := false
static var fight_seen := false   # fight_now, or you are dead and the ship you wait for fights: names wait
static var wait_ship: Node = null  # that ship: metres are counted from it
static var walk_fight := false   # I walk in a ship that is in a fight
static var suit_fight := false   # I float outside in my suit and the ship I left is in a fight
## Your ship is docked and nobody fights it.
static var docked_now := false
## Names of worlds and dangers wait for TAB: in a fight, docked, and at a seat that
## does not steer, unless one could hurt the ship soon (vision, 29 Dec).
static var names_wait := false
## Where small news stands in peace, also while there is none: names in space keep
## off it, so that none jumps when a line comes (vision, 29 Dec).
static var news_home := Rect2()
static var news_home_frame := -10
static func news_now() -> Rect2:
	return news_home if Engine.get_process_frames() - news_home_frame <= 1 else Rect2()
## What stands at STANDS this frame: the place's name goes to its right end.
static var stands_rect := Rect2()
static var stands_frame := -10
static func stands_now() -> Rect2:
	return stands_rect if Engine.get_process_frames() - stands_frame <= 1 else Rect2()
static func notice_now() -> Rect2:
	return notice_rect if Engine.get_process_frames() - notice_frame <= 1 else Rect2()
## The YOU plate (where you are, the plane's limit): the kit's line steps below it.
static var you_rect := Rect2()
static var you_frame := -10
static func you_now() -> Rect2:
	return you_rect if Engine.get_process_frames() - you_frame <= 1 else Rect2()
## [top, end] of its row, one line, in peace, on a screen h px high. The news has the
## row under it, also while this one is empty (vision, 29 Dec).
static func you_row(h: float) -> Vector2:
	return Vector2(h * 0.13 - 21.0, h * 0.13 + 8.0)
## The Tab info lines under the globe (clock and system, heading, Core
## lines) this frame: notices step below them (QA r14).
static var tab_info_rect := Rect2()
## TAB's one plate at the left: the store on top, your ship's plan under it, the clock,
## the goal and the Cores beside the plan, all on one ground (no size = no such plate now).
static var tab_sheet := Rect2()
static var tab_sheet_frame := -10
static var tab_split := false   # guard: the six plates of before, to compare
static func sheet_now() -> Rect2:
	return tab_sheet if Engine.get_process_frames() - tab_sheet_frame <= 2 else Rect2()
static var sheet_plates: Array[Rect2] = []   # the same plate as it is drawn: wide on top, the ship's plan under it
const SHEET_SIDE := 321.0   # the room for the words beside the plan
const SHEET_CLEAR := 74.0   # its edge keeps this far from the middle of the picture: the aim ring and a clear gap
static var tab_info_frame := -10
## The Core lines under the globe (top right on foot): notices step below them.
static var core_line_rect := Rect2()
static var core_line_frame := -10
static var top_plate_frame := -10
static var travel_row_rect := Rect2()   # the pilot's SHIFT/SPACE row last frame
static var travel_row_frame := -10


## The pilot's travel row was drawn last frame or this one (by frames, not
## seconds: at low frame rates a 0.3 s window misses every other frame).
static func travel_row_on() -> bool:
	return Engine.get_process_frames() - travel_row_frame <= 2


## Can a viewer at eye see ship s? Sight radius, your cover and theirs, its
## cloak. Without a team it is the one of the person at this screen.
static func fog_sees(eye: Vector3, s: Node, team := -2) -> bool:
	if s.get("cloak") == Cloak.HIDDEN and Cloak.hides(s, Cloak.viewer_team(Gunnery.arena) if team == -2 else team):
		return false
	# Measured to the hull's edge, so a huge ship shows up when its bow does.
	var r: float = s.radius if "radius" in s else 0.0
	var d: float = s.global_position.distance_to(eye) - r
	if d > SIGHT_RADIUS:
		return false
	var lim: float = fog_limit
	if fog_phen != null and is_instance_valid(fog_phen) and d > minf(lim, 300.0):
		if not "design" in s:
			lim = minf(lim, fog_phen.sight_limit(s.global_position, int(s.system) if "system" in s else -1))
		else:
			lim = minf(lim, VoidSight.reach(fog_phen.galaxy, s))
			if LightEcho.lit(fog_phen.galaxy, s):
				lim = fog_limit   # the ring of light is on it
	return d <= lim
const PANEL_NAMES := ["small", "medium", "large"]
## Shot speed multipliers (host setting, F7). Defaults (v0.6.1) are 2/3 of
## the v0.5 speeds, so volleys can be read and answered by turning; "fast"
## brings back the v0.5 speeds. Range stays the same.
const SPEEDS := [1.0, 0.6, 1.5]
const SPEED_NAMES := ["normal", "slower", "fast (v0.5 speeds)"]

## Camera layout, see split_view.gd. CHASE is the old single view.
## Team colours (G, 2026-12-07): blue and red for two teams, yellow for a
## third, grey for a fourth. Fixed per team, the same on every screen. Red
## vs yellow differ strongly in brightness and blue vs anything in hue, so
## they also hold for red-green colour blindness without looking "special".
const TEAM_HULL := [Color("2f6fe0"), Color("c8281c"), Color("c99a10"), Color("6b7280")]
const TEAM_GLOW := [Color("38c0ff"), Color("ff4a1c"), Color("ffd21f"), Color("c3c8d0")]
## Everything that marks YOUR TARGET: bracket, name, window frame, declared
## tile, lock ring. Warm white with a dark edge, in every match (vision 18
## Dec: gold was team yellow's glow and the health ramp's "damaged"; one
## meaning per colour). Same family as your own shots.
const TARGET := Color("fffbe8")
## Something for you to do now: the words and arrows over the rooms, the keys of
## a changed row, the part of an enemy to hit. Never yellow: yellow is a team and
## nothing else (vision, 23 Dec; tools/yellow_check.py).
const ACT := Color("fffbe8")
## Between white (a state) and orange (it kills you).
const AMBER := Color("ff9a1f")
## Half worn, between whole (blue) and nearly gone (vermillion).
const WORN := Color("e6dcc4")
const TEAM_NAMES := ["BLUE", "RED", "YELLOW", "GREY"]

## NPCs (team 4 and up, pirates are 8): dark hull, mint glow, outside the team set.
const NPC_HULL := Color("1f2b27")   # near-black hull: "not a team" in any vision
const TRADER_GLOW := Color("d8d4c8")   # the merchant's own tone on the map; unarmed, so not the pirates' mint
const NPC_GLOW := Color("2ee8b0")   # bright mint glow (clarity, colourblind-checked)
## Render layer for things only the OUTSIDE window may see (your hull
## while you walk inside it). Main cameras leave it out then.
const LAYER_OUTSIDE := 1 << 10
## Render layer of the rooms you walk in: the OUTSIDE window leaves them out, they
## are inside the closed hull there (and stuck out of it).
const LAYER_ROOMS := 1 << 12
## Render layer only the main view draws (target cards leave it out): shot
## tracer ribbons, which the cards don't need since bolts streak there.
const LAYER_FAR := 1 << 11
## Hit confirm cues on/off (provisional knob).
static var knob_range_fx := true
## Seconds left on the hit confirm (your volley landed); markers / pilot camera read it.
static var hit_confirm := 0.0
static var hit_confirm_broke := false
## Your ship's misses: [ship_id, local point of the closest pass, seconds left].
static var misses: Array = []
## Screen rects of this frame's combat marks (target bracket + its label,
## enemy marks). World labels (phenomena, fields) give way to them: in a
## fight "TARGET Ranger" must never sit under "COMPANION STAR" (G r10 clip).
static var _marks: Array[Rect2] = []
static var _marks_prev: Array[Rect2] = []   # last frame's: whoever draws first still sees them
static var _marks_frame := -10


## Arrows already pointing at a thing this frame (crew_overlay floor arrows,
## the suit's YOUR HATCH arrow): [world point, screen rect of arrow + words].
## Another marker for the same thing uses the one there (one arrow per
## thing): pointer_at(world, metres) gives its rect, or an empty Rect2.
static var _pointers: Array = []
static var _pointers_prev: Array = []
static var _pointers_frame := -10


static func add_pointer(world: Vector3, r: Rect2) -> void:
	var f := Engine.get_process_frames()
	if f != _pointers_frame:
		_pointers_prev = _pointers if f - _pointers_frame == 1 else []
		_pointers = []
		_pointers_frame = f
	_pointers.append([world, r])


static func pointer_at(world: Vector3, metres := 2.5) -> Rect2:
	var age := Engine.get_process_frames() - _pointers_frame
	var lists: Array = []
	if age <= 1:
		lists.append(_pointers)
	if age <= 2:
		lists.append(_pointers_prev)
	for l in lists:
		for e in l:
			if (e[0] as Vector3).distance_to(world) <= metres:
				return e[1]
	return Rect2()


## The mark back to a system's middle: its name while it shows ("STAR"), and
## what else the world label there would say (" · burns close, ..."), so that
## one plate says both.
static var way_home := ""
static var way_home_fx := ""
## The main goal's piece on screen (diamond or edge arrow + words), from
## galaxy_hud._waypoint. It has priority: CLEAR WAY steps off it.
## The base whose vault holds the Core that the way mark names, or the ship that
## carries it: the mark is its label too, one place has one name (vision, 25 Dec).
static var core_base := 0
static var core_base_frame := -10


static func named_by_core(s: Node) -> bool:
	return s.ship_id == core_base and Engine.get_process_frames() - core_base_frame <= 2


static var goal_rect := Rect2()
static var goal_rect_frame := -10
## The system a gate leads to whose way mark names it now ("... via Corpeos ·
## gate 172 km"): the gate's own name goes, one spot has one name.
static var way_gate := ""
static var way_gate_frame := -10

## Goal marks in the picture (a Core, home), last frame's and this one's: no
## notice lies on them or on the aim (vision, 24 Dec).
static var _sights: Array[Rect2] = []
static var _sights_prev: Array[Rect2] = []
static var _sights_frame := -10


static func add_sight(r: Rect2) -> void:
	var f := Engine.get_process_frames()
	if f != _sights_frame:
		_sights_prev = _sights if f - _sights_frame == 1 else ([] as Array[Rect2])
		_sights = []
		_sights_frame = f
	_sights.append(r)


static func sights() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var f := Engine.get_process_frames()
	if f - _sights_frame <= 2:
		out.append_array(_sights)
		for r in _sights_prev:   # this frame is not all drawn yet
			if f == _sights_frame and not r in out:
				out.append(r)
	if f - stick_ring_frame <= 2:
		out.append(stick_ring)
	if nose_now().has_area():
		out.append(nose_ring)
	return out


## The small ring where the pilot's guns fire, as it stood last; no area = none.
static var nose_ring := Rect2()
static var nose_ring_frame := -10

static func nose_now() -> Rect2:
	return nose_ring if Engine.get_process_frames() - nose_ring_frame <= 2 else Rect2()



static func add_mark(r: Rect2) -> void:
	var f := Engine.get_process_frames()
	if f != _marks_frame:
		_marks_prev.clear()
		if f - _marks_frame == 1:
			_marks_prev.append_array(_marks)
		_marks.clear()
		_marks_frame = f
	_marks.append(r)


## `but`: your own piece, drawn last frame.
static func under_marks(r: Rect2, but := Rect2()) -> bool:
	var age := Engine.get_process_frames() - _marks_frame
	if age > 2:
		return false
	for b in _marks:
		if b.intersects(r) and b != but:
			return true
	for b in _marks_prev:
		if b.intersects(r) and b != but:
			return true
	return false


## The marks under_marks() asks.
static func marks_now() -> Array[Rect2]:
	return _marks + _marks_prev if Engine.get_process_frames() - _marks_frame <= 2 else ([] as Array[Rect2])


## The same for a mark that moves: `mine` = its own places of the last frames.
static func on_marks(r: Rect2, mine: Array) -> bool:
	if Engine.get_process_frames() - _marks_frame > 2:
		return false
	return (_marks + _marks_prev).any(func(b: Rect2) -> bool: return b.intersects(r) and not b in mine)


## World labels (Label3D: gates, fields, stations) get a dark outline so
## they read on a white or orange star disc (space rescale: stars fill the
## view now). Called once per label.
static func style_world_label(l: Label3D) -> void:
	if l.outline_size < 8:
		l.outline_size = 10
		l.outline_modulate = Color(0, 0, 0, 0.85)
	# Never cut by the body it names or washed out behind a nebula's glow
	# (arrival stills: "GAS GIA", "HEAT B", faded ION NEBULA): drawn on top,
	# the declutter keeps them off each other.
	# Dark sign text (the EXCHANGE station's hull lettering) is drawn flat on
	# a dark plate like every name: give it a light ink (QA r13: unreadable).
	if l.modulate.get_luminance() < 0.35:
		l.modulate = Color(0.86, 0.88, 0.92, l.modulate.a)
	l.no_depth_test = true
	l.render_priority = 10
	l.outline_render_priority = 9
## Size of shots and hit effects in metres per "unit": ships grew 3x with
## the 3 m grid, so effects grow with them and keep their on-screen size.
const FX := 3.0

## Plays a HUD sound from the art thread's Sfx (assets/scripts/sfx.gd) when
## it exists; silent otherwise, so this works on any branch.
static var _sfx: Script = null
static var _sfx_checked := false

static func sound(name: String) -> void:
	if not _sfx_checked:
		_sfx_checked = true
		if ResourceLoader.exists("res://assets/scripts/sfx.gd"):
			_sfx = load("res://assets/scripts/sfx.gd")
	if _sfx:
		_sfx.call("ui", name)

## Shared HUD layout (top left of your ship view), so panels from other
## workstreams stack instead of overprinting each other:
## top_reserved = height of the economy bar above the globe;
## under_globe = first free y under the globe; under_globe_next = after the
## galaxy status lines (economy print jobs go there).
static var top_reserved := 0.0
## The team store's plate at the top left, last frame it was drawn (econ_hud.gd).
static var store_plate := Rect2()
static var store_frame := -10
## A card that owns part of the top band (the tutorial card). Its owner sets
## top_card and top_card_frame every frame; the HUD keeps clear of it.
static var top_card := Rect2()
static var top_card_frame := -10
## HUD panels on screen this frame (ship map, supply, volley bar, cards):
## floating labels (markers, part labels) never draw under them.
static var hud_blocks: Array[Rect2] = []
## A big panel open over the view (shipyard, trade), or empty.
## Seconds since your ship came into the system it is in (INF: it began there).
static var since_arrival := INF
static var modal_rect := Rect2()
## Target windows of the split view (screen rects), for marks in the main view.
static var card_windows: Array[Rect2] = []


## Height the ship bar (clarity/ship_bar.gd) holds at the bottom-left this
## frame; the ship card and everything stacked on it sit above.
static var bar_h := 0.0
## The ship bar carries battery and ammunition blocks on its rows; the old
## SUPPLY panel then only runs its alerts (vision 2026-12-18: one place per system).
static var supply_in_bar := true
## What the player points at on the ship bar: the ship card marks it, and the
## 3D rooms may too. Valid while pointed() is true.
static var point_ship := 0
static var point_parts: Array = []
static var point_tiles: Array = []
static var point_crew := false
static var point_frame := -10


static func point_at(ship_id: int, parts: Array, tiles: Array, is_crew: bool) -> void:
	point_ship = ship_id
	point_parts = parts
	point_tiles = tiles
	point_crew = is_crew
	point_frame = Engine.get_process_frames()


static func pointed(ship_id: int) -> bool:
	return point_ship == ship_id and Engine.get_process_frames() - point_frame <= 2


## A dialog stands in the middle of the screen (drill done, lesson menu):
## key rows and prompts step aside while it shows (QA r11: pieces of the key
## row stuck out at its sides). Its owner calls dialog_up() every frame.
static var _dialog_frame := -10
static func dialog_up() -> void:
	_dialog_frame = Engine.get_process_frames()
static func dialog_open() -> bool:
	return Engine.get_process_frames() - _dialog_frame <= 2 or modal_rect.size.x > 0.0   # shipyard, trade panel


## The part the pilot called for every gun (vision 23 Dec): one wording in the
## gun window, under the bracket and in the Tab plan. Never "AIMING AT": a
## gunner may aim elsewhere.
static func target_part_words(s: Node, part: int, arena: Node) -> String:
	return "TARGET PART: " + VaultWords.part_name(s, part, arena)


static func card_rect() -> Rect2:
	return top_card if Engine.get_process_frames() - top_card_frame <= 2 else Rect2()


static var _extra: Array[Rect2] = []
static var _extra_frame := -10
## Last frame's marks: a drawer that runs before this frame's marks are all
## in still sees where they were (prompt rows versus station key caps).
static var _extra_prev: Array[Rect2] = []
static var _extra_prev_frame := -10


## Other screen marks (e.g. the tutorial's marker ring and its words) call
## this every frame they draw; ship labels then keep clear of them.
static func add_block(r: Rect2) -> void:
	var f := Engine.get_process_frames()
	if f != _extra_frame:
		_extra_prev = _extra
		_extra_prev_frame = _extra_frame
		_extra = []
		_extra_frame = f
	_extra.append(r)


static func _in_extra(r: Rect2, skip := Rect2()) -> bool:
	var f := Engine.get_process_frames()
	if f - _extra_frame <= 1:
		for b in _extra:
			if b != skip and b.intersects(r):
				return true
	if f - _extra_prev_frame <= 2:
		for b in _extra_prev:
			if b != skip and b.intersects(r):
				return true
	return false


## Every HUD block and window known now (for one pass over many labels).
static func all_blocks() -> Array[Rect2]:
	var out: Array[Rect2] = []
	out.append_array(hud_blocks)
	out.append_array(card_windows)
	var f := Engine.get_process_frames()
	if f - _extra_frame <= 1:
		out.append_array(_extra)
	if f - _extra_prev_frame <= 1:
		out.append_array(_extra_prev)
	return out


## This frame's add_block rects (empty when stale).
static func extra_blocks() -> Array[Rect2]:
	if Engine.get_process_frames() - _extra_frame <= 1:
		return _extra
	return []


## The boxes under_hud() asks, as they stand now.
static func under_hud_blocks() -> Array[Rect2]:
	var out: Array[Rect2] = hud_blocks.duplicate()
	var f := Engine.get_process_frames()
	if f - _extra_frame <= 1:
		out.append_array(_extra)
	if f - _extra_prev_frame <= 2:
		out.append_array(_extra_prev)
	return out


## True if a label at r would sit under a HUD panel or another screen mark.
static func under_hud(r: Rect2) -> bool:
	for b in hud_blocks:
		if b.intersects(r):
			return true
	return _in_extra(r)

## A mark in the world may pass behind a panel, never over one (vision, 25 Dec).
## The pieces of a filled shape, or of a line, that no panel or window covers.
static func behind_panels(shape: PackedVector2Array, line := false) -> Array[PackedVector2Array]:
	return _outside(shape, all_blocks(), line)


## The same for a line and words that are no panel: key rows, news, who fires.
static func behind_words(line: PackedVector2Array) -> Array[PackedVector2Array]:
	var words := _extra_prev.duplicate() if Engine.get_process_frames() - _extra_prev_frame <= 2 else ([] as Array[Rect2])
	words.append_array(extra_blocks())
	return _outside(line, words, true)


static func _outside(shape: PackedVector2Array, blocks: Array[Rect2], line: bool) -> Array[PackedVector2Array]:
	var left: Array[PackedVector2Array] = [shape]
	var lo := shape[0]
	var hi := shape[0]
	for q in shape:
		lo = lo.min(q)
		hi = hi.max(q)
	var box := Rect2(lo, hi - lo).grow(2.0)
	for b in blocks:
		if not b.intersects(box):
			continue
		var pane := PackedVector2Array([b.position, Vector2(b.end.x, b.position.y), b.end, Vector2(b.position.x, b.end.y)])
		var next: Array[PackedVector2Array] = []
		for piece in left:
			next.append_array(Geometry2D.clip_polyline_with_polygon(piece, pane) if line else Geometry2D.clip_polygons(piece, pane))
		left = next
	return left


## Where the INCOMING line comes and goes in a fight. World labels keep off it
## for the whole fight, so a name does not jump each time a volley is on its
## way (builder's overlap note, 23 Dec). Empty outside a fight.
static var incoming_now := Rect2()   # the INCOMING line itself, empty while nothing comes
static var incoming_keep := Rect2()
## The ring of a way mark on the screen (body_warn): world labels keep off it.
static var way_ring := Rect2()
static var way_ring_frame := -10

## under_hud, ignoring one rect (your own block from the last frame, so a
## row that steps clear of the HUD does not keep stepping away from itself).
static func under_hud_but(r: Rect2, skip: Rect2) -> bool:
	for b in hud_blocks:
		if b.intersects(r):
			return true
	return _in_extra(r, skip)

## The helm status line's block (also in hud_blocks). The pilot's travel row
## does NOT step away from it: the row is placed first (under your ship) and
## the status line then finds a place clear of the row. With each stepping
## away from the other they swapped places every frame (gunless Bomber).
static var status_block := Rect2()
static func under_hud_row(r: Rect2, skip: Rect2) -> bool:
	for b in hud_blocks:
		if b != status_block and b.intersects(r):
			return true
	return _in_extra(r, skip)


## Gun view: can any gun of your seat fire where you point right now?
## Written by gun_sight each frame; the weapon bar reads it so it never says
## "CLICK TO FIRE" over an OUT OF ARC cross.
static var gun_bears := true
static var gun_why := "arc"   # and if not, why: "arc", "blocked", "slow"
## Where the gun sight's crosshair is drawn (labels keep off it).
static var gun_sight_at := Vector2(-999, -999)
## The locked target's bracket on screen (markers.gd, each frame it draws).
static var target_bracket := Rect2()
static var target_bracket_frame := -10
## Guard (row_truth.gd): every bright key cap on screen, name -> frame.
static var caps_seen := {}
## A key's name in its cap. A lone I reads as a line, so it gets its serifs
## (weapons, 24 Dec: the cloak's key).
static func key_string(ci: CanvasItem, font: Font, at: Vector2, text: String, fs: int, col: Color) -> void:
	if col.a >= 0.6 and ci.modulate.a >= 0.6:
		caps_seen[text] = [Engine.get_process_frames(), str((ci.get_script() as Script).resource_path.get_file()) if ci.get_script() else ci.name]
	ci.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	for bar: Rect2 in key_serifs(font, text, fs):
		ci.draw_rect(Rect2(at.x + bar.position.x, roundf(at.y + bar.position.y), bar.size.x, bar.size.y), col)


## The serifs of a lone I at the end of `text`, from its baseline's start.
static func key_serifs(font: Font, text: String, fs: int) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if text != "I" and not text.ends_with(" I"):
		return out
	var full := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var w := font.get_string_size("I", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var wide := maxf(roundf(fs * 0.46), 5.0)
	var thick := maxf(roundf(fs * 0.1), 1.0)
	for y: float in [-fs * 0.714, -thick]:
		out.append(Rect2(full - (w + wide) * 0.5, y, wide, thick))
	return out


## A plate covers what is behind it whole: a bracket's corner that INCOMING
## or TAB's plate lies on is not drawn at all, no ends stick out of it (vision, 24 Dec).
static func corner_covered(a: Vector2, b: Vector2) -> bool:
	var leg := Rect2(a, Vector2.ZERO).expand(b)
	return incoming_now.has_area() and incoming_now.grow(4.0).intersects(leg) or sheet_now().has_area() and sheet_plates.any(func(r: Rect2) -> bool: return r.grow(4.0).intersects(leg))


## The big danger plate (NOBODY FLIES, NO AIR ...) keeps its place and never covers a
## corner of the target's bracket: the bracket draws that side in and frames what is
## seen of the target (vision, 29 Dec). Empty = nothing worth framing is left.
static var danger_plate := Rect2()
static var danger_plate_frame := -10
const PLATE_GAP := 7.0
static func off_plate(box: Rect2) -> Rect2:
	if Engine.get_process_frames() - danger_plate_frame > 2:
		return box
	var plate := danger_plate.grow(PLATE_GAP)
	if not plate.intersects(box):
		return box
	var best := Rect2()
	for q: Rect2 in [Rect2(box.position.x, plate.end.y, box.size.x, box.end.y - plate.end.y), Rect2(box.position, Vector2(box.size.x, plate.position.y - box.position.y)),
			Rect2(box.position, Vector2(plate.position.x - box.position.x, box.size.y)), Rect2(plate.end.x, box.position.y, box.end.x - plate.end.x, box.size.y)]:
		if minf(q.size.x, q.size.y) >= 20.0 and q.get_area() > best.get_area():
			best = q
	return best


static func bracket_now() -> Rect2:
	return target_bracket if Engine.get_process_frames() - target_bracket_frame <= 2 else Rect2()
static var gun_bears_frame := -10
static func gun_blocked() -> bool:
	return not gun_bears and Engine.get_process_frames() - gun_bears_frame <= 2


## A full-screen overlay (system / galaxy map) is open: combat HUD hides.
static var map_open := false
## Seconds the basic key hints have been on screen (G/vision: minimal HUD,
## hints fade once learned). F1 brings them back (reset to 0).
static var hint_t := 0.0
const HINT_SHOW := 12.0   # s of actually flying (keys held) before the rows fade
const HINT_FADE := 4.0


## HUD knobs. G answered 2026-12-09: focused HUD with Tab for extra info
## (Clarity.informed), store on Tab, killcam then ally views.
## Key hint rows fade out once learned (false = always shown).
static var knob_hints_fade := true
## Killcam replay after death (G Q32). Off = straight to ally views.
static var knob_killcam := true


static func hint_alpha() -> float:
	if not knob_hints_fade:
		return 1.0
	return clampf(1.0 - (hint_t - HINT_SHOW) / HINT_FADE, 0.0, 1.0)
static var under_globe := 352.0
static var under_globe_next := 352.0
static var under_globe_x := 20.0

## Dev (--team-shift=N): draw team t in team t+N's colours, to stage
## red-vs-yellow or yellow-vs-grey stills in a two-team skirmish.
static var dev_team_shift := -1
static func _shift() -> int:
	if dev_team_shift < 0:
		dev_team_shift = 0
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--team-shift="):
				dev_team_shift = int(a.trim_prefix("--team-shift="))
	return dev_team_shift

static func hull(team: int) -> Color:
	if team == Finds.TEAM:
		team = -1   # nobody's, no pirate
	if team >= 4:
		return NPC_HULL
	return TEAM_HULL[posmod(team + _shift(), 4)] if team >= 0 else Color("6b7280")

static func glow(team: int) -> Color:
	if team == Finds.TEAM:
		team = -1
	if team == Sides.TRADER:
		return TRADER_GLOW
	if team >= 4:
		return NPC_GLOW
	return TEAM_GLOW[posmod(team + _shift(), 4)] if team >= 0 else Color("c3c8d0")

## A team's colour for letters: thin strokes of team red are dim in grey, so red
## and blue are lighter there, still red and blue (vision, 28 Dec). Frames, signs
## and hulls keep the full colour, and so does every colour that is no team's.
const INK_GREY := 0.66

static func ink(col: Color) -> Color:
	var have := grey_of(col)
	if have >= INK_GREY or not _is_team(col):
		return col
	return col.lerp(Color(1, 1, 1, col.a), (INK_GREY - have) / (1.0 - have))


## The metres behind a name in `col`: no stronger than the name without colour.
static func number_ink(col: Color) -> Color:
	if not _is_team(col):
		return Color(1, 1, 1, col.a)
	var g := grey_of(ink(col)) - 0.01
	return Color(g, g, g, col.a)


## How bright a colour is once its hue is gone, 0..1.
static func grey_of(col: Color) -> float:
	return col.r * 0.299 + col.g * 0.587 + col.b * 0.114


static func _is_team(col: Color) -> bool:
	var full := Color(col, 1.0)
	return full.is_equal_approx(NPC_GLOW) or full.is_equal_approx(TRADER_GLOW) or TEAM_GLOW.any(func(c: Color) -> bool: return full.is_equal_approx(c))


## A ship's colour: its team's, grey where nobody owns it.
static func ship_glow(s: Node) -> Color:
	return glow(-1) if Sides.is_free(s) else glow(s.team)


static var view := View.AUTO
## The pilot's stick ring on screen this frame (goal text keeps off it).
static var stick_ring := Rect2()
static var stick_ring_frame := -10
## AUTO view state, set every frame by the split view: a fight is on (enemy
## in weapon range or shooting at you, held a few seconds), and whether this
## seat then gets the BATTLE layout.
static var fighting := false
## Frame in which the words at a hook's bite last said who holds your ship.
static var hook_said := -10
## Marker health bars always, or only on Tab (vision default: Tab only).
static var knob_health_always := false
## The locked target's "TARGET name N m" line as drawn last frame (split
## view): other marks on the same thing say it once, never twice (vision).
static var target_label_rect := Rect2()
static var target_at := Vector2.INF
static var target_frame := -10
static var target_text := ""


## True when the TARGET line was drawn in the last two frames.
static func target_label_on() -> bool:
	return Engine.get_process_frames() - target_frame <= 2


## The ship you are on, seated or walking (set by the player controller).
static var me_ship: Node3D = null


## ONE distance for every mark and label (vision, QA r11): from the centre of
## the ship you are on to the point, the same number TARGET and HOLDING show.
## Never from the camera, which sits far behind in the lock view (a part mark
## said 254 m while TARGET said 140 m). No ship (dead, menu): the camera.
static func range_to(p: Vector3, cam: Node3D = null) -> float:
	if me_ship != null and is_instance_valid(me_ship) and me_ship.is_inside_tree():
		return me_ship.global_position.distance_to(p)
	if wait_ship != null and is_instance_valid(wait_ship) and wait_ship.is_inside_tree():
		return wait_ship.global_position.distance_to(p)
	if cam != null and is_instance_valid(cam):
		return cam.global_position.distance_to(p)
	return 0.0


## True while you walk inside a ship (set by the player controller).
static var walking := false
## True while the killcam replay covers the screen: the live space labels
## belong to another camera, so they hide (QA r15).
static var replay_on := false
## Your head tag on foot (BURNING / LOW AIR / NO AIR plate and health bar),
## as drawn last frame by crew_overlay: room trouble badges keep off it.
static var head_rect := Rect2()
static var head_frame := -10


static func head_tag_on() -> bool:
	return Engine.get_process_frames() - head_frame <= 2


## G 2026-12-09: focused HUD by default; while Tab is held the extra info
## (store, cargo, fuel, system, clock, sensor keys) shows small in corners.
static var informed := false
## Set by the controller when the left HUD column overflows (small screens):
## the supply strip goes here instead (x < 0 = its normal place).
static var supply_at := Vector2(-1, -1)
static var auto_battle := false
## Damaged parts smoke, badly damaged parts burn, broken parts glow black.
static var damage_fx := true
## Glowing trails behind every shot and pins that stay on hit tiles.
static var trails := true
## Red warning when an enemy volley is fired at your ship.
static var incoming := true
## Size of the panels (ship maps, target window).
static var panel_size := 1


static func speed(w: Dictionary) -> float:
	return w.speed * float(Net.settings.get("shot_speed", 1.0))


## The layout in use: AUTO resolves to SIMPLE or BATTLE.
## Gunner view (G 2026-12-09, Q30 prototype): Z at a gun swaps the big
## target window for a view from just over the gun, looking where it points.
## G 2026-12-10 asked for exactly this as a free-aim mode ("see from the pov
## of the gun and just aim freely and shoot"); it is the default at a gun
## (provisional, our call: a newcomer moves the mouse and the gun turns),
## Z still swaps to the window. gun_sight.gd draws its crosshair and cone.
static var gun_pov := true
## Set by the controller: you sit at a gun (any seat but the helm).
static var at_gun := false


static func eff() -> View:
	if gun_pov and at_gun:
		return View.CHASE
	if view == View.AUTO:
		return View.BATTLE if auto_battle else View.SIMPLE
	return view


static func split() -> bool:
	return eff() != View.CHASE


static func simple() -> bool:
	return eff() == View.SIMPLE


## Short HUD texts (SIMPLE and AUTO, also while AUTO shows BATTLE).
static func compact() -> bool:
	return view == View.SIMPLE or view == View.AUTO


static func panel_scale() -> float:
	# Laptop screens: panels shrink with the window height (900 px = 1.0).
	var h := 900.0
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root:
		h = (ml as SceneTree).root.get_visible_rect().size.y
	return [0.8, 1.15, 1.5][panel_size] * clampf(h / 900.0, 0.8, 1.0)


static func _on(b: bool) -> String:
	return "ON" if b else "OFF"


# --- Who mans what (G 2026-12-09: "unclear who mans what and when it broke") --

## The parts that make up a seat's station: the helm's brains, a gunner's guns.
static func station_parts(ship: Node, seat: String) -> Array:
	var out := []
	for i in ship.types.size():
		if seat == "helm":
			if ship.types[i] in Defs.BRAINS:
				out.append(i)
		elif ship.seat_of[i] == seat and Defs.MODULES[ship.types[i]].has("weapon"):
			out.append(i)
	return out


## A station is broken when every part of it is destroyed.
static func station_broken(ship: Node, seat: String) -> bool:
	var parts := station_parts(ship, seat)
	if parts.is_empty():
		return false
	for i in parts:
		if ship.hp[i] > 0.0:
			return false
	return true


## Who sits at a seat ("" = nobody): the player's name; bots count as "bot".
static func seat_player(arena: Node, ship_id: int, seat: String) -> String:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.get("ship", 0) == ship_id and c.get("seat", "") == seat:
			return str(Net.players.get(p, "Crew"))
	return ""


## Badge text for a name: up to two letters ("Anna" -> "AN", "Bo Li" -> "BL").
static func initials(name: String) -> String:
	var words := name.strip_edges().split(" ", false)
	if words.size() >= 2:
		return (words[0].left(1) + words[1].left(1)).to_upper()
	return name.left(2).to_upper()


## Player-facing part name: "laser_m" -> "Laser M", "pd" -> "Point defence".
static var _builder_names = null


const THROWN_OFF := "PROBE STOPPED BY SHIELD"

## Things that hold on to a hull do nothing on a raised shield.
static func thrown_off(weapon: String) -> bool:
	return Defs.WEAPONS.get(weapon, {}).get("pod_like", false)


static func part_name(type: String) -> String:
	# The builder's catalogue names are the player-facing ones (one name per
	# part everywhere); qualifiers like "(corridor)" are dropped.
	if _builder_names == null:
		var bs = load("res://scripts/builder/ship_builder.gd")
		_builder_names = bs.get_script_constant_map().get("PART_NAMES", {}) if bs else {}
	if type == "helm":
		return "Cockpit"   # player text says COCKPIT (vision naming call, 2026-12-10 21:00)
	if type in _builder_names:
		var n: String = _builder_names[type]
		var cut := n.find(" (")
		return n.substr(0, cut) if cut > 0 else n
	var special := {"pd": "Point defence", "pd_l": "Point defence L", "pod": "Boarding pod", "helm": "Cockpit",
		"deep_scanner": "Deep scanner", "shield": "Shield", "medbay_s": "Medbay S", "core_s": "Power core",
		"laser_lite": "Cheap laser", "laser_rapid": "Rapid laser", "rocket_lite": "Cheap rocket", "thruster_s": "Small thruster",
		"thruster_l": "Big thruster", "reactor_l": "Big reactor", "shield_l": "Big shield", "storage_l": "Big storage"}
	if special.has(type):
		return special[type]
	var words := type.split("_", false)
	var out := []
	for w in words:
		out.append(w.to_upper() if w.length() <= 1 else w.capitalize())
	return " ".join(out)


## The colour of what is left, 0..1: blue, pale at half, vermillion near nothing.
static func wear(f: float) -> Color:
	if f < 0.5:
		return Color("d55e00").lerp(WORN, clampf(f * 2.0, 0.0, 1.0))
	return WORN.lerp(Color("8ccbff"), clampf(f * 2.0 - 1.0, 0.0, 1.0))


## Fighting strength under a ship's bracket (systems weigh more than hull):
## the clarity health ramp, a black edge, and 4 notches so "half gone" can be
## read without colour.
static func health_bar(ci: CanvasItem, c: Vector2, w: float, f: float) -> void:
	if f < 0.0 or not (informed or knob_health_always):
		return   # focused HUD: marker health bars only while Tab is held
	w = minf(w, 120.0)
	var r := Rect2(c - Vector2(w * 0.5, 0), Vector2(w, 5))
	ci.draw_rect(r.grow(1.5), Color(0, 0, 0, 0.8))
	var col := wear(f)
	ci.draw_rect(Rect2(r.position, Vector2(w * clampf(f, 0.0, 1.0), 5)), col)
	for k in range(1, 4):
		var x := r.position.x + w * k / 4.0
		ci.draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(0, 0, 0, 0.9), 1.0)


## A ship's fighting strength 0..1 (systems weigh more than hull), or -1.
## G 2026-12-10: no who-is-winning bar; read it from the parts themselves.
static func strength(s: Node) -> float:
	var cur := 0.0
	var mx := 0.0
	for i in s.hp.size():
		if s.ghost[i]:
			continue
		var w := 1.0 if Defs.family(s.types[i]) in ["hull", "armor"] else 3.0
		mx += w * s.max_hp[i]
		if s.alive:
			cur += w * clampf(s.hp[i], 0.0, s.max_hp[i])
	return cur / mx if mx > 0.0 else -1.0


## Cracks on a part near breaking: a shape cue on top of the colour ramp
## (deutan/protan safe). n = 1..3 jagged lines through p, size k, fixed per
## part (seed) so they do not flicker.
static func cracks(ci: CanvasItem, p: Vector2, k: float, seed: int, n: int, col := Color.WHITE) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919 + 13
	for c in n:
		var a := rng.randf() * TAU
		var d := Vector2.from_angle(a)
		var o := d.orthogonal()
		var pts := PackedVector2Array()
		for t in 5:
			var u := lerpf(-1.0, 1.0, t / 4.0)
			pts.append(p + d * u * k + o * rng.randf_range(-0.28, 0.28) * k)
		ci.draw_polyline(pts, Color(0, 0, 0, 0.9), 3.5)
		ci.draw_polyline(pts, col, 1.5)


## Star heat on a shield (weapons' synced ship.shield_heat = heat / the held
## arc's regen, ship.shield_heat_arc): 0 none, 1 holding, 2 failing (losing,
## or the arc under 30 %). arc -1 = whichever arc takes the heat.
static func sun_heat_state(ship: Node, arc := -1) -> int:
	var h = ship.get("shield_heat")
	var ha = ship.get("shield_heat_arc")
	if h == null or ha == null or float(h) <= 0.0 or int(ha) < 0:
		return 0
	if arc >= 0 and arc != int(ha):
		return 0
	var a := int(ha)
	var frac := 1.0
	if a < ship.shield_arc_hp.size():
		frac = ship.shield_arc_hp[a] / maxf(ship.arc_max(a), 0.001)
	return 2 if float(h) >= 1.0 or frac < 0.3 else 1


## The heated arc's strength, 0..1 (1 when no arc takes heat).
static func sun_heat_arc_frac(ship: Node) -> float:
	var ha = ship.get("shield_heat_arc")
	if ha == null or int(ha) < 0 or int(ha) >= ship.shield_arc_hp.size():
		return 1.0
	return clampf(ship.shield_arc_hp[int(ha)] / maxf(ship.arc_max(int(ha)), 0.001), 0.0, 1.0)


## A panel's picture stands on a dark ground of its own (vision 18 Dec: over
## a white sky the target window's frame, cone and lead ring vanished). The
## world's environment with the sky drawn near black; light on the ships
## stays the sky's. Cached per world environment.
static var _panel_env: Environment
static var _panel_env_src := 0
static func panel_env(world: World3D) -> Environment:
	var src: Environment = world.environment if world != null else null
	if src == null:
		return null
	if _panel_env == null or _panel_env_src != src.get_instance_id():
		_panel_env_src = src.get_instance_id()
		_panel_env = src.duplicate()
		if src.background_mode == Environment.BG_SKY:
			if _panel_env.ambient_light_source == Environment.AMBIENT_SOURCE_BG:
				_panel_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
			if _panel_env.reflected_light_source == Environment.REFLECTION_SOURCE_BG:
				_panel_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		_panel_env.background_mode = Environment.BG_COLOR
		_panel_env.background_color = Color(0.008, 0.01, 0.018)
		_panel_env.fog_enabled = false
		_panel_env.volumetric_fog_enabled = false
	return _panel_env


## What a locked ship is called before its name: a wreck is no target
## (vision 23 Dec). WRECK = can be taken, SCRAP = only its material.
static func target_word(s: Node) -> String:
	if Sides.is_free(s):
		return "ABANDONED"
	if s == null or s.get("_hulk") == null:
		return "TARGET"
	if FieldPost.is_post(s):
		return "SILENT"   # no scrap: rebuild its reactor and it is yours
	return "WRECK" if s.count_alive("reactor") > 0 else "SCRAP"
