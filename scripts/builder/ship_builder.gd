extends Node3D
## Ship builder, Cosmoteer style: a flat top-down grid per deck (3 m cells),
## a live 3D preview of the real ship beside it, an automatic hull skin,
## symmetry, paint and live checks; save, share as a text code, test at once.
## Every edit is an op (apply_op), so several players can edit one design
## together at a yard: the yard sends ops between peers.
##
## Grid: left = place (drag paints), right = remove (drag erases), middle
## drag or Space+drag = pan, wheel = zoom, Shift+wheel = deck.
## 3D preview: drag = orbit, wheel = zoom.
## Keys: 1-0 parts of the open category, [ ] category, R turn part, Q/E deck,
## M mirror left/right, N mirror front/back, K auto skin, H show all decks,
## G ghost brush, Tab seat, F shield facing, Ctrl+Z / Ctrl+Y undo / redo,
## Home re-centre, T test, Esc menu.

const MENU := "res://scenes/main_menu.tscn"
const ARENA := "res://scenes/combat_arena.tscn"
const TEAM := 0

## Every edit, as data: {"op": "place", "at": Vector3i, "e": [type, seat,
## facing, rot, ghost]}, {"op": "remove", "at": Vector3i}, {"op":
## "suppress", "at": Vector3i}, {"op": "paint", "paint": {...}}, {"op":
## "name", "name": String}. "by" = the peer who made it.
signal op_applied(op: Dictionary)

## Catalogue: category -> parts. Parts in Defs that are in no list land in
## "Other", so new parts from other workstreams show up on their own.
const CATEGORIES := [
	["Structure", ["hull", "armor", "wedge", "nose", "spikes"]],
	["Command", ["helm", "bridge", "command", "control", "control_l"]],
	["Power & drive", ["core_s", "reactor", "reactor_l", "thruster_s", "thruster", "thruster_l", "booster_s", "booster", "jump", "jump_l"]],
	# Here because it fits here: eleven tabs in three rows at 1280 x 720.
	["Drones", ["drones", "drones_watch", "drones_guard", "drones_fight"]],
	["Defence", ["shield", "shield_l", "pd", "pd_l", "ward", "cloak"]],
	["Weapons", ["laser_lite", "laser", "laser_rapid", "laser_m", "laser_l", "cannon_lite", "cannon", "cannon_m", "cannon_l",
		"rocket_lite", "rocket", "rocket_m", "rocket_l", "halberd"]],
	["Disrupt", ["ion", "emp", "stunner", "firebomb", "breachbomb", "tractor", "probe", "probe2"]],
	["Beam array", ["emitter", "prism", "aperture"]],
	["Boarding & tricks", ["pod", "teleporter", "teleporter_l", "dock_spike", "ram", "charge", "saw", "grinder", "hook", "mines", "strange_seeder", "strange_launcher"]],
	["Crew & sensors", ["medbay_s", "medbay", "o2", "extinguisher", "hatch", "scanner", "deep_scanner"]],
	["Industry", ["mining", "collector", "cargo", "refinery", "fabricator", "dock", "yard"]],
]
## Not in the part list. The Storage block does what four Storage cells do
## (vision 24 Dec); ships saved with one keep it.
const HIDDEN_PARTS := ["vault", "storage_l"]
## Small headings inside a tab, over the first part of each kind.
const HEADINGS := {"laser_lite": "LASERS", "cannon_lite": "CANNONS", "rocket_lite": "ROCKETS", "halberd": "BEAM", "pod": "BOARDING", "ram": "CLOSE UP"}
## Greyed tiles under a tab's list: weapons people look for here that stand in
## another tab. [name, the tab, the parts it means] (vision 24 Dec). Of two for
## the same tab the first with a part you can build stands.
const ELSEWHERE := {"Weapons": [["Bombs", "Disrupt", ["firebomb", "breachbomb"]], ["Ram, saw, mines", "Boarding & tricks", ["saw"]], ["Ram, mines, charges", "Boarding & tricks", ["mines"]], ["Ram, charges", "Boarding & tricks", ["ram", "charge"]]]}
const PART_NAMES := DesignLib.PART_NAMES
## One line per part tile: what it is best for (vision 2026-12-18: tiles
## that tell parts apart at a glance). Missing ones show the first words
## of PART_HELP.
const BEST_FOR := {
	"hull": "crew corridor", "armor": "cheap protection", "spikes": "hurts who rams you", "wedge": "angled corners", "nose": "pointed ends",
	"helm": "small ships, 10 CP", "bridge": "corvettes, 24 CP", "command": "big ships, 50 CP",
	"control": "doors from a seat", "control_l": "links nearby guns",
	"core_s": "cheap power", "reactor": "steady power", "reactor_l": "big ships' power",
	"thruster_s": "shuttles, two ways", "thruster": "speed, any size", "thruster_l": "heavy ships",
	"booster_s": "short boosts", "booster": "strong boosts", "jump": "jumps, small ships", "jump_l": "jumps, any size",
	"shield": "guards one side", "shield_l": "wide arc guard", "pd": "stops rockets", "pd_l": "stops swarms", "ward": "stops bombs",
	"laser_lite": "cheap first gun", "laser": "accurate, quick", "laser_rapid": "many weak bolts", "laser_m": "damage per cell",
	"laser_l": "pierces a part", "cannon_lite": "cheap and punchy", "cannon": "punch and splash", "cannon_m": "through two parts",
	"cannon_l": "top-deck turret", "rocket_lite": "cheap volley", "rocket": "homing, big blast", "rocket_m": "beats point defence",
	"rocket_l": "one huge hit", "ion": "peels shields", "emp": "switches systems off", "stunner": "stuns crew too",
	"halberd": "strongest, 12 m cut", "hook": "stops runaways", "tractor": "grabs ships, rocks",
	"emitter": "source, 20 damage/s", "prism": "+50 %, but hotter", "aperture": "where the beam leaves", "array_kit": "5 cells in one click",
	"pod": "boarding by pod", "teleporter": "boarding beam", "teleporter_l": "past one shield", "dock_spike": "boarding up close",
	"strange_seeder": "ends a system", "strange_launcher": "erases a ship", "firebomb": "starts a fire", "breachbomb": "lets the air out",
	"probe": "hacks one part", "probe2": "hacks three parts", "charge": "you lose your bow", "mines": "leaves mines behind", "saw": "eats what it touches", "cloak": "gone for 20 s", "grinder": "kills crew, eats wrecks", "ram": "crash into them",
	"medbay_s": "crew wake, heals", "medbay": "crew wake, heals 2x", "o2": "air for all rooms", "extinguisher": "fights fires",
	"hatch": "a way on and off", "drones": "does not start", "drones_watch": "shoots boarders", "drones_guard": "stops missiles", "drones_fight": "attacks ships", "scanner": "sees farther", "deep_scanner": "sees much farther",
	"mining": "cuts asteroids", "collector": "pulls in ore", "cargo": "one storage cell", "storage_l": "big storage, 2x2",
	"refinery": "refines cargo", "fabricator": "rare matter to gear", "dock": "rearm and repair", "yard": "prints ships",
}


## S / M / L on a tile: the name's own size word if it has one, else by
## footprint (small parts 1-2 cells, medium up to 6, large above).
static func size_letter(t: String, pname: String) -> String:
	for l in ["S", "M", "L"]:
		if pname.ends_with(" " + l):
			return l
	var f := DesignLib.footprint(t)
	var n := f.x * f.y * f.z
	return "S" if n <= 2 else ("M" if n <= 6 else "L")


## The parts list takes all the room the card below it leaves (first-timer
## round 3, 24 Dec: the Weapons tab showed 4 of 15 parts over an empty panel).
## A longer card makes the list shorter: the tile you picked stays in sight.
func _keep_tile_in_sight(t: String) -> void:
	for k in 2:   # the card is laid out first, then the list
		await get_tree().process_frame
	var b: Control = _part_buttons.get(t)
	if b == null or not is_instance_valid(b) or _pscroll == null or not b.is_inside_tree():
		return
	var y := b.position.y
	var page := _pscroll.size.y - 28.0   # the bar MORE BELOW lies over the last lines
	if y + b.size.y > _pscroll.scroll_vertical + page:
		_pscroll.scroll_vertical = int(ceilf(y + b.size.y - page))
	elif y < _pscroll.scroll_vertical:
		_pscroll.scroll_vertical = int(y)


## How many size letters a part's family comes in (parts on the catalogue).
func _family_sizes(t: String) -> int:
	var fam := Defs.family(t)
	var seen := {}
	for c in _categories():
		for u in c[1]:
			if Defs.family(u) == fam:
				seen[size_letter(u, _pname(u))] = true
	return seen.size()


func _best_for(t: String) -> String:
	if BEST_FOR.has(t):
		return BEST_FOR[t]
	var h: String = _help(t).get_slice(".", 0).get_slice(":", 0).to_lower()
	var words := h.split(" ")
	return " ".join(words.slice(0, 3))


## Rooms you know by what stands in them: their picture is the room itself, cut
## open as on the plan. As closed blocks they were all the same blue slab.
const AS_ROOM := ["helm", "bridge", "command", "control", "control_l", "gun_desk", "core_s", "reactor", "reactor_l", "medbay_s", "medbay", "o2", "extinguisher", "cargo", "scanner"]
const NO_MODEL := ["hatch", "fabricator", "booster", "booster_s", "hook", "drones", "drones_watch", "drones_guard", "drones_fight"]

## What stops a special part, on its card (vision 24 Dec). Plain guns carry
## none: a line on every card is read by nobody. {ward} = Defs.WARD_RECHARGE.
const BEATS := {
	"halberd": "two shield layers. One halves it.",
	"emitter": "shoot any piece while it glows: it all blows up.",
	"prism": "shoot any piece while it glows: it all blows up.",
	"aperture": "shoot any piece while it glows: it all blows up.",
	"mines": "fly round, shoot it, point defence.",
	"saw": "a boost tears them free. Or they shoot the arm.",
	"spikes": "any gun. Against shots they are plain armour.",
	"cloak": "coming within {see} m, a Scanner.",
	"grinder": "stay off its mouth. Holding {fix} for {cut} s cuts the hook's line.",
	"probe": "point defence. Or crew at the part holds {fix}.",
	"probe2": "point defence, with more hits. Or crew at the part holds {fix}.",
	"ward": "a second bomb within {ward} s.",
	"firebomb": "point defence, or a Bomb ward.",
	"breachbomb": "point defence, or a Bomb ward.",
	"ram": "break sideways in time.",
}

const PART_HELP := {
	"hull": "Corridor cell: crew walk here. Cheap.",
	"armor": "Solid wall that soaks hits. Crew can't walk through it. The auto skin lays it for you.",
	"helm": "A brain: the pilot sits here, 10 Command Points. Lose every cockpit/bridge/command deck and the ship is out.",
	"bridge": "Bigger brain: 24 Command Points. A bigger target too. Extra cockpits are backups that work once someone sits there.",
	"command": "Behemoth brain: 50 Command Points. The biggest target on the ship: protect it.",
	"reactor": "The heart: makes batteries for guns and shields. Lose every reactor and the ship is out; it explodes.",
	"reactor_l": "Big reactor, cheaper than four small ones. A bigger blast when it dies.",
	"thruster": "Pushes the ship one way, the way you face it (F). More of them for the same ship: faster, and turns better. Needs 2 clear cells behind its nozzle.",
	"core_s": "Makes power, half as much as a Reactor, and cheap. Wants to explode when hit. Crew carry its batteries to the cockpit and thrusters.",
	"thruster_s": "Small 2-way thruster: nozzles back and outward (F: left/right/up/down), counts 1.5 for turning. Needs 1 clear cell per nozzle. Pops when it dies.",
	"wedge": "A triangular half-cell for corners (F turns it). Soaks a hit like armour.",
	"nose": "A pointed half-cell for the bow or stern (F turns it). Soaks a hit like armour.",
	"storage_l": "Holds 16 squares of cargo, each one kind of thing. Line several up for a hold.",
	"thruster_l": "Big thruster: pushes harder than three Thrusters on the same floor, but never boosts. Needs 2 clear cells behind.",
	"shield": "A bubble of 200 HP, 6 cells out, 45 degrees each side of its facing: only what sits behind the bubble is covered. Works through hull. Breaks under focus and stays down 8 s.",
	"shield_l": "Big shield: 700 HP bubble 11.5 cells out, 80 degrees each side of its facing. Must sit on the OUTER hull with nothing in front of its face.",
	"laser_lite": "Cheap and a bit wild. Half damage on shields, armour shrugs it off.",
	"laser_rapid": "A hail of weak bolts. Shreds missiles and bare parts; armour soaks most of each bolt.",
	"laser": "Fast, accurate bolts. Half damage on shields, armour shrugs them off.",
	"laser_m": "Two synced barrels: more damage per cell and per value than two lasers.",
	"laser_l": "Lance: heavy bolts that burn through a part each. Narrow cone.",
	"cannon_lite": "Cheap, a bit wild, no pierce. Strong against shields. Uses shells.",
	"cannon": "Shells punch through a part and splash. Strong against shields. Uses shells.",
	"cannon_m": "Big shells that punch through two parts. Uses shells.",
	"cannon_l": "Top deck turret, huge cone, punches through three parts. Uses shells.",
	"rocket_lite": "Cheap unguided rocket. Point defence can shoot it.",
	"rocket": "Homing rocket with a big blast. Point defence can shoot it.",
	"rocket_m": "A salvo of three homing missiles: swamps point defence.",
	"rocket_l": "One slow, tough, huge missile. Hard to shoot down, wrecks a whole area. Docked at a shipyard, its gunner can buy an antimatter warhead for it.",
	"pd_l": "Longer reach, and every burst hurts all missiles, bombs and pods near it.",
	"pd": "Shoots down rockets, bombs and boarding pods nearby.",
	"medbay_s": "Dead crew wake here, and it heals crew standing in it, half as fast as a Medbay. Every ship but a shuttle wants one of the two.",
	"medbay": "Dead crew wake here, and it heals crew standing in it. One medbay is enough: a second is a spare if the first is shot.",
	"o2": "Makes air for every room while it works. Without one only the cockpit makes a little air, so breaches and fire choke the crew.",
	"extinguisher": "Cabinet with a fire extinguisher: take it with {use}, then hold {fix} at a fire to put it out 3x faster.",
	"hatch": "The way on and off the ship. {door} opens it, and the room's air vents to space: that starves a fire and chokes anyone inside.",
	"pod": "Launches a boarding pod at the marked room.",
	"teleporter": "Stand on it, press use: beams you into the targeted room if no shield covers the line of sight. Needs a battery.",
	"teleporter_l": "Like the teleporter, longer range, and it gets through one small shield (not a big one or two).",
	"dock_spike": "Makes a way into an enemy ship. It points forward: get close and use it, it pierces the hull and opens a passage both ways for 3 s.",
	"strange_seeder": "Turns a whole system into strange matter, once. Stand on it in a system and use: it starts 20 s later and takes about 7 min.",
	"strange_launcher": "One slow strange warhead. If it reaches a hull it erases the whole ship and leaves a strangelet cloud. Shields and point defence stop it. Very expensive to load.",
	"scanner": "Sees enemy ships farther away in the galaxy (sensor range x1.3), and looks inside the locked enemy (700 m): rooms and systems. Nebulae still blind it.",
	"control": "A crew seat for the ship's doors and cameras: open, close and lock down doors from here (only while someone mans it). Cheap.",
	"control_l": "Big control room: doors, cameras, drones and scanners, and it links nearby guns and mining lasers so one player works them all. Only while manned.",
	"deep_scanner": "Like the scanner, but sees much farther (sensor range x1.8) and also shows enemy crew, fires and breaches. Far from the cockpit nobody mends it in a fight.",
	"mining": "Cuts asteroid chunks loose and salvages wrecks. At a big control room you aim it by hand, and aimed by hand it cuts faster.",
	"collector": "Tractor beams pull drifting ore and salvage into storage (150 m, 4 beams).",
	"cargo": "Holds 4 squares of cargo, each one kind of thing (goods, shells, batteries). Raidable.",
	"ion": "Strips shields and switches parts off: 2 bolts every 7 s, each takes a shield layer or a part for 5 s.",
	"emp": "Slow EMP torpedo every 16 s (point defence can stop it). Switches off a shield generator or everything in 1.5 cells.",
	"stunner": "EMP torpedo that also stuns everyone in the blast for 3 s, yours too.",
	"halberd": "The strongest single gun: one long cut across the target every 10 s. One stroke takes at most 40 % of a room.",
	"emitter": "Each one adds 20 damage a second.",
	"prism": "Only as many prisms count as there are emitters.",
	"aperture": "If it breaks, or any piece is lost while the array is hot, all of it blows up.",
	"tractor": "Grabs a ship or small rock within 300 m. Pulls; hold Q to push.",
	"booster_s": "Pushes only while you boost (hold {cruise} in a fight), bursts of 2.5 s, then rests 8 s. Needs 2 clear cells behind. Fragile: pops when it dies.",
	"booster": "A strong push while you boost (hold {cruise} in a fight), bursts of 3.5 s, then rests 10 s. Needs 2 clear cells behind.",
	"hook": "Fires a harpoon on a line (260 m, 60 deg): it bites a tile and holds the ship, so it can't jump away. E reels in, Q pays out.",
	"firebomb": "Slow bomb, point defence can stop it. Starts a fire in the room it hits.",
	"breachbomb": "Slow bomb, point defence can stop it. Tears a hull breach in the room it hits.",
	"charge": "Holding K opens every inner door, so boarders can still reach it and defuse it. It also goes off when it is shot.",
	"ram": "Put it at the very front: only what touches first counts.",
	"jump": "Jumps a ship of up to {parts} parts. The pilot presses {jump} at a jump point.",
	"jump_l": "Jump drive for any ship size.",
	"ward": "Stops one fire or breach bomb every 12 s, wherever it hits your ship: put it anywhere.",
	"drones": "Its bay does not start in a match: people mend.",
	"drones_watch": "Rolls to boarders and shoots them. Guards your ship until the drone is destroyed.",
	"drones_guard": "Flies round your ship and shoots missiles, bombs, pods and enemy drones. Never ships.",
	"drones_fight": "Goes for the ship your pilot locks on to, else for the nearest that fired at you. Up to 600 m.",
	"refinery": "Refines raw cargo (bases and big farmers).",
	"fabricator": "Cuts rare matter and makes plates and shells of it aboard. Heavy metals become dense shells, Neutronium a plate that makes an armour block twice as strong. Plates count on armour, not on thin skin: at the front, where you get hit first, four to a ship. A hit loses what is inside.",
	"dock": "Ships nearby unload, rearm and repair here. A ship with a dock and no thrusters is a base.",
	"yard": "Prints ships.",
}
const MIN_BOUNDS := Vector3i(12, 4, 16)
const MAX_BOUNDS := Vector3i(40, 8, 60)
const SEAT_COLORS := {"helm": Color("f0e442"), "gun1": Color("56b4e9"), "gun2": Color("e69f00"), "gun3": Color("cc79a7"), "gun4": Color("ffffff"), "control": Color("4fc3f7")}
const SEAT_DIGIT := {"helm": "P", "gun1": "1", "gun2": "2", "gun3": "3", "gun4": "4", "control": "C"}
const ARC_COLOR := Color(0.34, 0.71, 0.91, 0.14)
const OK_COLOR := Color(0.34, 0.71, 0.91)      # placement fits (sky blue)
const BAD_COLOR := Marks.STOP_COLOR       # blocked (vermillion)
const ACCENT := Color("56b4e9")
const WARN := Marks.ADVICE_COLOR
const ERR := Color("ff9a6a")
const PANEL_BG := Color(0.035, 0.05, 0.085, 0.9)

## Editor state. cells: anchor -> [type, seat, facing, rot, ghost].
var cells: Dictionary = {}
var _owner: Dictionary = {}          # covered cell -> anchor
var _auto: Dictionary = {}           # anchors laid by the auto skin
var _suppressed: Dictionary = {}     # cells the player cleared of auto skin
var rot := 0
var ghost_brush := false
var design_name := "My ship"
var note := ""
var paint := {"shade": 0, "pattern": 0}
var layer := 0
var tool := "hull"
var seat := "helm"
var facing := ""
var mirror := true          # left/right
var mirror_fb := false      # front/back (both on = 4-way)
var auto_skin := true
## Doors (Cosmoteer, G 2026-12-09): built and paid edge parts, see Doorways.
## doors = every door and deck hatch in the design; _door_off = spots you
## cleared by hand, so auto doors never put one back there.
var doors: Dictionary = {}
var _door_off: Dictionary = {}
var auto_doors := true
var door_mode := false
var _hover_door = null               # Vector4i under the cursor in door mode
var _door_box: CheckBox
var _lay: Dictionary = {}            # cached door layout, cleared when cells change
var _auto_door_box: CheckBox
var show_all := true               # the picture shows the finished ship, closed (vision, 29 Dec); H opens it
var _turning := true               # it turns slowly until you touch it
const TURN := 0.12                 # rad/s
var _look_note: Label              # names the key, on the picture
var _point_box: MeshInstance3D     # the part you point at in the plan
var bounds := MIN_BOUNDS

var _undo: Array = []
var _redo: Array = []
var _camera: Camera3D
var _cam_yaw := 0.6
var _cam_pitch := 0.72
var _cam_dist := 28.0
var _cam_target := Vector3.ZERO
var _cam_goal_target := Vector3.ZERO
var _cam_goal_dist := 28.0
var _ship_root: Node3D
var _labels_root: Node3D
var _nodes: Dictionary = {}          # anchor -> [signature, Node3D]
var _mats: Dictionary = {}
var _grid: MeshInstance3D
var _deck_plane: MeshInstance3D
var _arcs: MeshInstance3D
var _caps_root: Node3D   # shield bubbles (Cosmoteer caps) of the placed generators
const CAP_COLOR := Color(0.62, 0.5, 1.0, 0.16)
var _preview_root: Node3D
var _preview_sig := ""
var _sign: HullSign = null
var _sign_at := []   # [[cell, side], ...] of the signs it shows
var _hover := Vector3i(0, 0, 0)
var _hover_ok := false
var _right_down := false
var _right_moved := 0.0
var _mid_down := false
var _left_down := false
var _last_painted := Vector3i(999, 999, 999)

# UI
var _ui: Control
var _vp3d: SubViewport
var _vp3d_box: SubViewportContainer
var _ed: Control                     # the 2D grid editor
var _ed_cs := 28.0                   # pixels per cell
## Interior view (BuilderInterior): floor plans, routes, walk times.
var interior_view := true
var _ed_pan := Vector2.ZERO          # grid centre offset, pixels
var _ed_drag := 0                    # 0 none, 1 paint, 2 erase, 3 pan
var _ed_last := Vector2.ZERO
var _rect_from = null                # Shift+drag: rectangle fill / erase start cell
var _space := false
var _deck_buttons: HBoxContainer
var _orbit_down := false
var _cat_tabs: HBoxContainer
var _cat := 0
var _part_grid: GridContainer
var _elsewhere: HBoxContainer        # greyed tiles that lead to another tab
var _recipe: Control               # how a beam array goes together, over its tiles
var array_view := ArrayView.new(self)
var fit_spots := FitSpots.new(self)   # where the part in the hand fits and works
var part_move := PartMove.new(self)   # a part dragged with an empty hand
var _hover_fine := false              # a click at the mouse would be fine: no outlines then
var _part_buttons: Dictionary = {}
var _icons: Dictionary = {}
var _right_panel: Control
var _glance: BuildGlance
var _sys_flow: HFlowContainer
var _sys_title: Control
var _about: Label   # the ship's description, in full
var _sys_key := ""   # which systems the chips show (rebuilt on change)
var _find_type := ""   # hovered chip: these parts light up on the grid
var _seat_buttons: Dictionary = {}
var _facing_buttons: Dictionary = {}
var _mirror_box: CheckBox
var _mirror_fb_box: CheckBox
var _auto_box: CheckBox
var _ghost_box: CheckBox
var _all_box: CheckBox
var _layer_label: Label
var _name_edit: LineEdit
var _save_btn: Button
var _delete_btn: Button
const HINT_PX := 14        # the key hints at the foot of the plan
var _ship_btn: Button      # "Ship ...": code and Delete
var _ship_menu: Control
var _class_badge: Label
var _class_bar: ProgressBar
var _crew_label: Label   # CREW NEEDED: 3
var _class_note: Label
var _class_tip: PanelContainer   # what the class is made of, beside the page: it covers nothing there
var _class_next: Label   # what is missing for the next class, right under the word
var _stats: RichTextLabel
var _bars: Dictionary = {}
var _guns_more: Label
var _weak: Label    # the ship's weakness, under the bars
const GUNS_TOP := 300.0   # damage a second at the right end of the Guns bar
const GUNS_TIP := "Damage a second while every gun fires. When a load is spent, crew carry the next one: batteries from the reactor, shells and missiles from storage."
var _acts := 0             # changes made so far
var _shown_acts := 0
var _shown := {}           # bar -> its value now
var _was := {}             # bar -> its value before the last change
var _cp_bar: ProgressBar
var _cp_label: Label
var _checks: RichTextLabel
var _load_pick: OptionButton
var _enemy_pick: OptionButton
var _mode_pick: OptionButton
var _pin_box: VBoxContainer   # 3D picture + paint row, never scrolls
var _paint_row: HFlowContainer
var _shade_buttons: Array = []
var _pattern_buttons: Array = []
var _status: Label
var _tool_card: RichTextLabel
var _tool_icon: TextureRect
var _icons_done := false
## 3D-aware building (v1 workstream 1). Prototype A: the side view strip
## (decks stacked, front left) under the grid; click a deck to edit it.
## Prototype B: "Build in 3D" (B) swaps the grid for a big 3D view and you
## place on the deck slice with the mouse. Both stay; A is the default.
var _side: Control
var _right_box: VBoxContainer
var _key_pin := false                 # a click on it keeps it open
var _key_rect := Rect2()
var _key_open := false                # the grid key, opened from its KEY tab
var build3d := false
## Inside view (I): parts on the deck you edit are shown cut open in 3D
## (floor, low walls, machinery), so you build rooms, not boxes.
var show_inside := true
## Sheets (G Q4): 0 = top-down per deck, 1 = front/back slice (looking from
## the bow, one row of cells across the ship), 2 = left/right slice (looking
## from the right flank, front to the left). E / Q step the slice.
var view_axis := 0
## 3D attach mode (G Q4, X in 3D build): click any face of the ship and the
## part goes on the cell next to it, on any deck, like snapping bricks.
var attach3d := false
var _attach_box: CheckBox
var _hover_hit = null                # occupied cell the attach ray hit
var slice_z := 0
var slice_x := 0
var _view_buttons: Array = []
const VIEW_NAMES := ["Top", "Front", "Side"]
var _b3_box: CheckBox
var _p_down := Vector2.ZERO
var _p_btn := 0
var _p_moved := 0.0
var _side_row := 19.0   # side strip row height (16 on short screens)
var _top_panel: PanelContainer
var _left_panel: PanelContainer
var _layout_busy := false
# Ship check marks (G 2026-12-10: "tell you what would be missing and where").
var _issues: Array = []              # DesignLib.check issues of the design
var _musts: Array = []               # [name, has] for the must-have strip
var _must: Control
var _info_dirty := false
var _ed_dirty := true
var _skin_told := false
var _redraw_t := 0.0
var _focus_issue := -1               # issue pulsing on the grid
var _focus_t := 0.0
var _rev := 0                        # bumps when the cells change
var _ana: Dictionary = {}            # cached BuilderInterior.analyse
var _ana_key := ""
var _shape_tex: Dictionary = {}      # "stop" / "advice" badge textures
var show_times := false              # walk seconds per station (vision: off by default)
var more_tools := false
var _guide: Control                  # Build School (build_guide.gd)
var _deck_up_btn: Button
var _test_btn: Button
var _more_row: VBoxContainer
var _more_btn: Button
var _rare_btn: Button
var _rare_row: HFlowContainer
var _deck_title: Label
var _deck_dn: Button
var _times_box: CheckBox
var _seat_title: Label
var _seat_row: Control
var _facing_title: Label
var _facing_row: Control


## Set (before it enters the tree) when this builder lies over a running match.
var in_match: MatchBuilder
var _layer_ui: CanvasLayer
var _draft_was := ""


func _ready() -> void:
	_build_world()
	_build_ui()
	get_viewport().size_changed.connect(_relayout)
	_relayout.call_deferred()
	if in_match:
		# Over a match: your last draft, else a fresh frame. No lessons and no
		# first steps here, LEARN stays (vision 2026-12-23).
		if not _load_draft():
			_new()
			_undo.clear()
			_say("A new ship: build around the cockpit. T prints it.")
		else:
			_empty_hand()
		_render_icons()
		return
	var start := "Ranger"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--builder="):
			start = a.trim_prefix("--builder=")
	if Net.settings.has("builder_design") and DesignLib.has(str(Net.settings.builder_design)):
		start = str(Net.settings.builder_design)
	_load(start)
	# A player opening the builder (not a dev shot or test) starts where a
	# Cosmoteer player expects: their last saved ship, else a fresh frame
	# (cockpit, reactor, thruster), never a finished preset (G 21:37: easy
	# on the surface, even with Build School skipped).
	var cli := Array(OS.get_cmdline_user_args())
	# --builder-cold: the same first screen in a screenshot (QA, fresh profile).
	if cli.has("--builder-cold") or (not cli.any(func(x): return x.begins_with("--builder=") or x.begins_with("--shot=") or x == "--builder-selftest" or x == "--builder-bench") and not Net.settings.has("builder_design")):
		var last := str(_cfg_get("last_saved", ""))
		if bool(_cfg_get("draft_unsaved", false)) and _load_draft():
			_cfg_set("draft_unsaved", false)
			_say("Your draft from the match is here. Save it to keep it.")
		elif last != "" and DesignLib.has(last) and not DesignLib.is_preset(last):
			_load(last)
		else:
			_new()
			_undo.clear()
			# Fix this ship loads its broken Ranger next and says its own line
			# (QA r11: this one contradicted the lesson card).
			var fixing: bool = cli.has("--builder-fix") or cli.has("--builder-fix-autoplay") or Net.settings.get("builder_lesson", "") == "fix"
			if not fixing:
				_say("")   # START HERE says what to do; the status line waits for a click
	_land()
	var steps := int(_cfg_get("first_steps", 0))
	_fs_picked = _fs_picked or steps > 0
	_placed_by_hand = maxi(_placed_by_hand, steps - 1)
	_render_icons()
	# Dev: break the loaded ship to show the check marks (screenshots, QA).
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--builder-add="):
			# Dev shots: TYPE@x,y,z;TYPE@x,y,z ... placed as they are.
			for item in a.trim_prefix("--builder-add=").split(";"):
				var xyz := item.get_slice("@", 1).split(",")
				var st := item.get_slice("@", 2) if item.get_slice_count("@") > 2 else ""   # optional seat: laser@0,1,0@gun1
				cells[Vector3i(int(xyz[0]), int(xyz[1]), int(xyz[2]))] = [item.get_slice("@", 0), st, "", 0, false]
			_rebuild_owner()
			_reskin()
			_rebuild()
		elif a.begins_with("--builder-drop="):
			for t in a.trim_prefix("--builder-drop=").split(","):
				for p in cells.keys():
					if cells[p][0] == t:
						cells.erase(p)
			_rebuild_owner()
			_reskin()
			_rebuild()
		elif a == "--builder-nodoors":
			auto_doors = false
			if _auto_door_box:
				_auto_door_box.set_pressed_no_signal(false)
			doors.clear()
			_rebuild()
	# Build School: asked for (Flight School, --builder-guide) or the first
	# time anyone opens the builder.
	var args := Array(OS.get_cmdline_user_args())
	var dev: bool = args.any(func(x): return x.begins_with("--shot=") or x == "--builder-selftest")
	if args.has("--builder-fix") or args.has("--builder-fix-autoplay") or Net.settings.get("builder_lesson", "") == "fix":
		Net.settings.erase("builder_lesson")
		_start_guide.call_deferred("fix")
		if args.has("--builder-fix-autoplay"):
			(func(): await get_tree().create_timer(1.0).timeout; _guide.run_autoplay()).call_deferred()
	elif args.has("--builder-guide") or args.has("--builder-guide-autoplay") or Net.settings.get("builder_guide", false) or (not dev and not Net.settings.has("builder_design") and not BuildGuide.seen()):
		Net.settings.erase("builder_guide")
		_start_guide.call_deferred()
		if args.has("--builder-guide-autoplay"):
			(func(): await get_tree().create_timer(1.0).timeout; _guide.run_autoplay()).call_deferred()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_screenshot(a.trim_prefix("--shot="))
		elif a == "--interior":
			interior_view = true
		elif a == "--bake-ships" or a == "--ships-check":
			_bake_ships.call_deferred(a == "--bake-ships")
		elif a == "--preset-audit":
			PresetAudit.report()
			get_tree().quit()
		elif a == "--builder-selftest":
			_selftest()
		elif a == "--fix-test":
			var ft: Node = load("res://scripts/dev/fix_test.gd").new()
			ft.b = self
			add_child(ft)
		elif a == "--move-test":
			var mt: Node = load("res://scripts/dev/move_test.gd").new()
			mt.b = self
			add_child(mt)
		elif a == "--draw-together-test":
			var dt: Node = load("res://scripts/dev/draw_test.gd").new()
			dt.b = self
			add_child(dt)
		elif a == "--builder-coldrun":
			var cr: Node = load("res://scripts/builder/cold_run.gd").new()
			cr.set_meta("builder", self)
			get_tree().root.add_child.call_deferred(cr)
		elif a == "--builder-bench":
			_bench()


var _fitted := false


var _fold_last = null   # null: take the current state without a refit (open, new, load)


func _process(delta: float) -> void:
	# Opening or closing the side view moves the grid: refit once, so the
	# ship never slides past the edge by itself (vision cold run 3).
	if _ed and _side_folded() != _fold_last:
		if _fold_last != null:
			_refit_after_layout.call_deferred()
		_fold_last = _side_folded()
	if _ed:
		var ob := _badge_under(_ed.get_local_mouse_position()) if _ed.get_global_rect().has_point(get_viewport().get_mouse_position()) else -1
		if ob != _badge_text or (_on_badge >= 0) != (ob >= 0 and _hand_empty):
			_badge_text = ob
			_on_badge = ob if _hand_empty else -1   # a part in hand always places (vision, 24 Dec)
			_ed_dirty = true
		var lm := _ed.get_local_mouse_position()
		var hand := _on_badge >= 0 or (_fs_close.has_point(lm) and _first_steps_left() > 0) or _fit_btn.has_point(lm)
		_ed.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hand else Control.CURSOR_ARROW
	if _check_hi_t > 0.0:
		_check_hi_t -= delta
		if _check_hi_t <= 0.0:
			_fill_checks()
			_ed_dirty = true   # its mark on the grid goes too
	if in_match:
		_price_t -= delta
		if _price_t <= 0.0:
			_price_t = 0.5
			_show_price()
			refit_bar.refresh()
	_sync_toggles()
	_place_checks_glow()
	if _parts_more and _pscroll:
		if _parts_more.get_parent() == null:
			_ui.add_child(_parts_more)
		var r := _pscroll.get_global_rect()
		var top := r.end.y - 24.0
		var vb := _pscroll.get_v_scroll_bar()
		var more: bool = vb.max_value - vb.page > _pscroll.scroll_vertical + 2.0
		var hidden := 0
		var kinds := []   # headings whose tiles are out of sight, their names in a tab without headings
		if more:
			for c in _part_grid.get_children():
				var cr: Rect2 = c.get_global_rect()
				if cr.position.y < top and cr.end.y > top:
					top = minf(top, cr.position.y - 2.0)
			var head: Label = null
			for c in _part_grid.get_children():
				if c is Label:
					head = c
				elif c is Button:
					var below: bool = c.get_global_rect().end.y > top + 1.0
					if below:
						hidden += 1
						if head == null:
							kinds.append(DesignLib._plain(str(c.get_meta("part", ""))).to_lower())
						elif not kinds.has(head.text.to_lower()):
							kinds.append(head.text.to_lower())
		_parts_more.visible = more and hidden > 0
		if _parts_more.visible:
			var say := "MORE BELOW (%d)%s" % [hidden, ": " + ", ".join(kinds) if not kinds.is_empty() else ""]
			var room := func(txt: String) -> bool:
				return _parts_more.get_theme_font("font").get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, _parts_more.get_theme_font_size("font_size")).x < r.size.x - 8.0
			var left := kinds.size()
			while left > 1 and not room.call(say):
				left -= 1
				say = "MORE BELOW (%d): %s ..." % [hidden, ", ".join(kinds.slice(0, left))]
			_parts_more.text = say + ("  scroll" if room.call(say + "  scroll") else "")
			_parts_more.global_position = Vector2(r.position.x, top)
			_parts_more.size = Vector2(r.size.x, r.end.y - top)
	if _more_below and _rscroll:
		var vb := _rscroll.get_v_scroll_bar()
		var more: bool = _right_panel.visible and vb.max_value - vb.page > _rscroll.scroll_vertical + 2.0
		_more_below.visible = more
		if more:
			var r := _rscroll.get_global_rect()
			var top := r.end.y - 24.0
			# Grow up over the row the edge would cut, so the sheet ends on
			# a whole row; the parts under ON THIS SHIP wrap into rows of their own.
			for c in _right_box.get_children().filter(func(k): return k != _sys_flow) + _sys_flow.get_children():
				if c is Control and c.is_visible_in_tree():
					var cr: Rect2 = c.get_global_rect()
					if cr.position.y < top and cr.end.y > top and top - cr.position.y < 60.0:
						top = cr.position.y - 2.0
			_more_below.global_position = Vector2(r.position.x, top)
			_more_below.size = Vector2(r.size.x, r.end.y - top)
	if _ed:
		if not _fitted and _ed.size.x > 10.0:
			_fitted = true
			_ed_fit()
		_keep_in_view()
	if _storage_late and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_storage_late = false
		_info_dirty = true
	if _info_dirty:
		_refresh_info_now()
	if fit_spots.step():
		_ed_dirty = true
	# Redraw the grid only when something changed or moves (a big ship's
	# grid costs tens of ms to draw: drawing it every frame was builder lag).
	_redraw_t += delta
	var moving: bool = _focus_t > 0.0 or _added_t > 0.0 or _find_type != "" or (_guide != null and _guide.active())
	if _ed and (_ed_dirty or moving or _redraw_t > 0.25):
		_ed.queue_redraw()
		if _side:
			_side.queue_redraw()
		_ed_dirty = false
		_redraw_t = 0.0
	_focus_t = maxf(0.0, _focus_t - delta)
	_added_t = maxf(0.0, _added_t - delta)
	if _turning and _whole() and not _orbit_down:
		_cam_yaw += delta * TURN
	_show_pointed()
	# Smooth camera.
	var k := 1.0 - exp(-delta * 12.0)
	_cam_target = _cam_target.lerp(_cam_goal_target, k)
	_cam_dist = lerpf(_cam_dist, _cam_goal_dist, k)
	_apply_camera()


# --- World ------------------------------------------------------------------------

func _build_world() -> void:
	# The 3D preview lives in its own viewport, shown beside the grid.
	_vp3d_box = SubViewportContainer.new()
	_vp3d_box.stretch = true
	add_child(_vp3d_box)
	_vp3d = SubViewport.new()
	_vp3d.own_world_3d = true
	_vp3d.msaa_3d = Viewport.MSAA_2X
	_vp3d.size = Vector2i(380, 270)
	_vp3d_box.add_child(_vp3d)
	var w: Node = _vp3d
	WorldArt.build(w, {"mood": "common", "seed": 11, "sun_dir": Vector3(-0.5, 0.75, 0.35)})
	# A soft key light from the camera side so the hull reads in the hangar.
	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.45
	fill.light_color = Color(0.75, 0.82, 1.0)
	fill.rotation_degrees = Vector3(-30, 150, 0)
	w.add_child(fill)
	_camera = Camera3D.new()
	_camera.fov = 50
	w.add_child(_camera)
	_camera.make_current()
	_ship_root = Node3D.new()
	w.add_child(_ship_root)
	_labels_root = Node3D.new()
	w.add_child(_labels_root)
	_deck_plane = MeshInstance3D.new()
	w.add_child(_deck_plane)
	_grid = MeshInstance3D.new()
	w.add_child(_grid)
	_arcs = MeshInstance3D.new()
	w.add_child(_arcs)
	_caps_root = Node3D.new()
	w.add_child(_caps_root)
	_preview_root = Node3D.new()
	w.add_child(_preview_root)
	_place_camera(true)


func _place_camera(snap := false) -> void:
	_cam_pitch = clampf(_cam_pitch, 0.08, 1.52)
	_cam_goal_dist = clampf(_cam_goal_dist, 5.0, 220.0)
	if snap:
		_cam_target = _cam_goal_target
		_cam_dist = _cam_goal_dist
	_apply_camera()


func _apply_camera() -> void:
	if _camera == null:
		return
	var t := _cam_target + Vector3(0, _ship_mid if _whole() else float(layer), 0)
	var off := Vector3(sin(_cam_yaw) * cos(_cam_pitch), sin(_cam_pitch), cos(_cam_yaw) * cos(_cam_pitch)) * _cam_dist
	_camera.position = t + off
	_camera.look_at(t, Vector3.UP)


## Body material for a part, as the ship will look in the fight (team hull
## colour mixed in, paint shade on top), dimmed on decks below the one you
## edit, pale and see-through for ghost parts.
func _mat(type: String, state: int, is_ghost: bool, p: Vector3i) -> Material:
	var col := _part_color(type, p)
	var key := "%s|%d|%s|%s" % [type, state, is_ghost, col.to_html()]
	if _mats.has(key):
		return _mats[key]
	var m := Art.body_material(col)
	if state == 2:
		m.albedo_color = col.darkened(0.72)
	if is_ghost:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(col.lightened(0.45), 0.28 if state == 0 else 0.1)
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[key] = m
	return m


## The colour the part has in the fight (CombatShip._paint), with paint.
func _part_color(type: String, p: Vector3i) -> Color:
	var base: Color = Clarity.hull(TEAM).lerp(Defs.MODULES[type].color, 0.08 if type in ["hull", "armor", "spikes"] else 0.35)
	return DesignLib.paint_tint(base, paint, p, type)


## 0 = on the deck you edit (or all decks shown), 1 = above (hidden),
## 2 = below (dimmed).
func _whole() -> bool:
	return _paint_peek or show_all and not build3d and view_axis == 0


func _deck_state(p: Vector3i, sz: Vector3i) -> int:
	if _whole() or (attach3d and build3d):
		return 0
	if view_axis == 1:
		if slice_z >= p.z and slice_z < p.z + sz.z:
			return 0
		return 1 if p.z + sz.z - 1 < slice_z else 2
	if view_axis == 2:
		if slice_x >= p.x and slice_x < p.x + sz.x:
			return 0
		return 1 if p.x > slice_x else 2
	if layer >= p.y and layer < p.y + sz.y:
		return 0
	return 1 if p.y > layer else 2


## Shields and weapons can be turned with F.
func _faces(t: String) -> bool:
	return not DesignLib.facings_for(t).is_empty()


func _entry(a: Vector3i, e: Array) -> Array:
	return [e[0], a.x, a.y, a.z, e[1], e[2], e[3], e[4]]


## True if the weapon anchored at a would fire straight into one of our own
## parts (the same test the game uses; ghosts do not block).
func _gun_blocked(a: Vector3i) -> bool:
	var e: Array = cells[a]
	if DesignLib.gun_arc_deg(e[0]) >= 180.0:
		return false
	var sz := DesignLib.footprint(e[0], e[3])
	var from := Vector3(a) + Vector3(sz.x - 1, 0, sz.z - 1) * 0.5
	var d := DesignLib.gun_dir_of(_entry(a, e))
	var t := 0.4
	while t < 80.0:
		var p := from + d * t
		t += 0.4
		var q := Vector3i(roundi(p.x), roundi(p.y), roundi(p.z))
		if not _owner.has(q) or _owner[q] == a:
			continue
		if not cells[_owner[q]][4]:
			return true
	return false


## Weapon firing cone in the grid: centred on the gun, its half-angle from
## Defs.WEAPONS "arc". Up/down guns and all-round ones (PD) draw none.
func _gun_fan(a: Vector3i, e: Array, radius: float, c: Color, rim := false) -> void:
	var arc := DesignLib.gun_arc_deg(e[0])
	var d := DesignLib.gun_dir_of(_entry(a, e))
	if arc >= 180.0 or absf(d.y) > 0.5:
		return
	var sz := DesignLib.footprint(e[0], e[3])
	_fan(_cell_rect(a, sz).get_center(), Vector2(d.x, d.z), deg_to_rad(arc), radius, c, rim)


func _part_facing(p: Vector3i, e: Array) -> Vector3:
	if DesignLib.has_nozzle(e[0]):
		var full := [e[0], p.x, p.y, p.z, "", e[2], e[3]]
		if Defs.MODULES[e[0]].get("side_nozzle", false):
			for n in DesignLib.nozzles(full):
				if n != Vector3i(0, 0, 1):
					return Vector3(n)
			return Vector3.LEFT
		var push := Vector3(DesignLib.thruster_push(full))
		return Vector3.ZERO if push.is_equal_approx(Vector3.FORWARD) else push
	if PartShapes.shape_of(e[0]) != "":
		return DesignLib.FACING_DIRS.get(e[2], Vector3.FORWARD)
	if Defs.family(e[0]) != "shield" and not (DesignLib.is_weapon(e[0]) and e[2] != ""):
		return Vector3.ZERO
	return DesignLib.arc_dir_of([e[0], p.x, p.y, p.z, e[1], e[2], e[3], e[4]])


## Lower-deck parts: their own colours, a touch darker, no shadows.
func _dim(node: Node) -> void:
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.transparency = 0.15


func _rebuild() -> void:
	_ed_dirty = true
	_plan_stale = true
	if _ship_root == null:
		return
	_rebuild_owner()
	_fit_bounds()
	# Parts: only rebuild what changed (big ships have hundreds of parts).
	var keep := {}
	var wide := HullSkin.width_of(cells.keys()) if HullSkin.sloped else Vector2i.ZERO
	for p in cells:
		var e: Array = cells[p]
		var sz := DesignLib.footprint(e[0], e[3])
		var state := _deck_state(p, sz)
		var inside: bool = show_inside and state != 1 and not _whole() and not e[4] and view_axis == 0 and not (attach3d and build3d)
		var cone := ""
		if DesignLib.has_nozzle(e[0]) and state == 0 and not e[4]:
			cone = str(_exhaust_blocked_any(p, e))
		# Sloped edges: the hull as it flies, plating joined to its neighbours.
		var skin := -1
		var coat := 0
		if HullSkin.sloped and not inside and not e[4] and sz == Vector3i.ONE:
			skin = HullSkin.mask_at(p, _owner, func(o: Vector3i) -> String: return cells[o][0])
			coat = HullSkin.paint_at(p, skin, wide)
		var sig := "%s|%s|%s|%d|%s|%d|%d|%d|%s|%s|%d|%d" % [e[0], e[1], e[2], e[3], e[4], state, paint.shade, paint.pattern, inside, cone, skin, coat]
		keep[p] = true
		if _nodes.has(p) and _nodes[p][0] == sig:
			continue
		if _nodes.has(p):
			_nodes[p][1].queue_free()
		var node := Node3D.new()
		node.position = _center(p, sz)
		if inside:
			node.add_child(Art.cutaway(e[0], TEAM, _part_facing(p, e), sz))
		else:
			var part := Art.make_part(e[0], TEAM, _mat(e[0], state, e[4], p), _part_facing(p, e), Vector3i.ONE, false, skin, coat)
			part.root.scale = Vector3(sz)
			if part.glow and (state != 0 or e[4]):
				part.glow.visible = state == 0
			node.add_child(part.root)
		if cone != "":
			_add_exhaust(node, p, e, sz, cone == "true")
		# Lower decks keep their real look (QA: grey boxes were unreadable); the
		# translucent plane of the edited deck sits above them and dims them a little.
		if state == 2 and not e[4] and not inside:
			_dim(node)
		node.visible = state != 1
		_ship_root.add_child(node)
		_nodes[p] = [sig, node]
	for p in _nodes.keys():
		if not keep.has(p):
			_nodes[p][1].queue_free()
			_nodes.erase(p)
	_draw_deck()
	_draw_arcs()
	var whole := _whole()
	_frame_ship()
	for n in [_deck_plane, _grid, _labels_root]:
		n.visible = not whole
	if _look_note:
		_look_note.visible = not build3d and view_axis == 0
		_look_note.text = "H  look inside" if whole else "H  close the ship"
	_place_signs()
	_refresh_info()
	_refresh_decks()


## Who fires each gun, and where the brain and heart are, on the deck you edit.
func _rebuild_labels() -> void:
	for c in _labels_root.get_children():
		c.queue_free()
	for p in cells:
		var e: Array = cells[p]
		var sz := DesignLib.footprint(e[0], e[3])
		var on_layer: bool = layer >= p.y and layer < p.y + sz.y
		var fam := Defs.family(e[0])
		var text := ""
		var tcol := Color.WHITE
		if DesignLib.is_weapon(e[0]):
			text = SEAT_DIGIT.get(e[1], "?")
			tcol = SEAT_COLORS.get(e[1], Color.WHITE)
		elif fam in Defs.BRAINS:
			text = {"helm": "COCKPIT", "bridge": "BRIDGE", "command": "COMMAND"}[fam]
		elif fam == "reactor":
			text = "REACTOR"
		elif fam == "shield":
			text = {"": "S", "front": "S^", "back": "Sv", "left": "<S", "right": "S>"}.get(e[2], "S")
		if e[4] and on_layer:
			text = "plan " + (text if text != "" else _pname(e[0]).to_lower())
		if text == "" or not (on_layer or (fam in ["helm", "bridge", "command", "reactor"] and p.y < layer)):
			continue
		var l := Label3D.new()
		l.text = text
		l.font_size = 64 if text.length() == 1 else 40
		l.pixel_size = 0.01
		l.outline_size = 14
		l.modulate = tcol if on_layer else Color(tcol, 0.45)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = on_layer
		l.position = _center(p, sz) + Vector3(0, sz.y * 0.5 + 0.3, 0)
		_labels_root.add_child(l)


## The deck you edit: a dark glass plate with a fine grid, only around the
## ship, so the parts and the sky stay the picture.
func _draw_deck() -> void:
	var lo := Vector2i(-6, -8)
	var hi := Vector2i(6, 8)
	for p in _owner:
		lo = Vector2i(mini(lo.x, p.x - 3), mini(lo.y, p.z - 3))
		hi = Vector2i(maxi(hi.x, p.x + 3), maxi(hi.y, p.z + 3))
	lo = Vector2i(maxi(lo.x, -bounds.x), maxi(lo.y, -bounds.z))
	hi = Vector2i(mini(hi.x, bounds.x), mini(hi.y, bounds.z))
	var y := layer - 0.5
	var pm := PlaneMesh.new()
	pm.size = Vector2(hi.x - lo.x + 1, hi.y - lo.y + 1)
	_deck_plane.mesh = pm
	_deck_plane.position = Vector3((lo.x + hi.x) * 0.5, y - 0.01, (lo.y + hi.y) * 0.5)
	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.albedo_color = Color(0.1, 0.22, 0.4, 0.5) if build3d else Color(0.1, 0.16, 0.26, 0.35)
	pmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_deck_plane.material_override = pmat
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for x in range(lo.x, hi.x + 2):
		var c := Color(0.55, 0.75, 1.0, 0.32 if x == 0 or x == 1 else (0.22 if build3d else 0.1))
		_line(im, Vector3(x - 0.5, y, lo.y - 0.5), Vector3(x - 0.5, y, hi.y + 0.5), c)
	for z in range(lo.y, hi.y + 2):
		var c := Color(0.55, 0.75, 1.0, 0.22 if build3d else 0.1)
		_line(im, Vector3(lo.x - 0.5, y, z - 0.5), Vector3(hi.x + 0.5, y, z - 0.5), c)
	# Bow arrow: which way is front.
	var bz := lo.y - 1.5
	var ac := Color(0.95, 0.9, 0.5, 0.7)
	_line(im, Vector3(0, y, bz + 1.2), Vector3(0, y, bz - 0.6), ac)
	_line(im, Vector3(0, y, bz - 0.6), Vector3(-0.6, y, bz), ac)
	_line(im, Vector3(0, y, bz - 0.6), Vector3(0.6, y, bz), ac)
	# Mirror axes.
	if mirror:
		_line(im, Vector3(0, y + 0.01, lo.y - 0.5), Vector3(0, y + 0.01, hi.y + 0.5), Color(0.34, 0.71, 0.91, 0.5))
	if mirror_fb:
		_line(im, Vector3(lo.x - 0.5, y + 0.01, 0), Vector3(hi.x + 0.5, y + 0.01, 0), Color(0.34, 0.71, 0.91, 0.5))
	im.surface_end()
	_grid.mesh = im


func _line(im: ImmediateMesh, a: Vector3, b: Vector3, c: Color) -> void:
	im.surface_set_color(c)
	im.surface_add_vertex(a)
	im.surface_set_color(c)
	im.surface_add_vertex(b)


## A shield bubble as a 3D cap: the curved surface "reach" cells from the
## generator's centre, "half" degrees either side of its facing.
func _cap_node(cap: Dictionary, strength: float) -> Node3D:
	var root := Node3D.new()
	root.position = cap.centre
	var dir: Vector3 = cap.dir
	if dir.length() > 0.1:
		root.basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.9 else Vector3.FORWARD)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r: float = cap.reach
	var half := deg_to_rad(float(cap.half))
	var rings := 10
	var segs := 32
	var pt := func(a: float, b: float) -> Vector3:
		return Vector3(sin(a) * cos(b), sin(a) * sin(b), -cos(a)) * r
	for i in rings:
		var a0 := half * i / rings
		var a1 := half * (i + 1) / rings
		for k in segs:
			var b0 := TAU * k / segs
			var b1 := TAU * (k + 1) / segs
			for v in [pt.call(a0, b0), pt.call(a1, b0), pt.call(a1, b1), pt.call(a0, b0), pt.call(a1, b1), pt.call(a0, b1)]:
				st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(CAP_COLOR, CAP_COLOR.a * strength)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	# Rim: where the bubble ends; past it the hull is bare.
	var rim := ImmediateMesh.new()
	rim.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for k in segs + 1:
		rim.surface_set_color(Color(0.8, 0.7, 1.0, 0.8))
		rim.surface_add_vertex(pt.call(half, TAU * k / segs))
	rim.surface_end()
	var rm := MeshInstance3D.new()
	rm.mesh = rim
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.vertex_color_use_as_albedo = true
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.material_override = lm
	root.add_child(rm)
	return root


## Shield bubbles and gun cones in the 3D view.
func _draw_arcs() -> void:
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	var r := 3.0
	for p in _owner:
		r = maxf(r, Vector2(p.x, p.z).length() + 3.0)
	var any := false
	var show_shields := Defs.family(tool) == "shield"
	var show_guns := DesignLib.is_weapon(tool)
	# Shield bubbles: each generator's real cap (weapons' physical shields),
	# shown while a shield is the tool, like Cosmoteer.
	for k in _caps_root.get_children():
		k.queue_free()
	if show_shields:
		for p in cells:
			var e: Array = cells[p]
			if Defs.family(e[0]) != "shield" or e[4]:
				continue
			_caps_root.add_child(_cap_node(DesignLib.shield_cap([e[0], p.x, p.y, p.z, e[1], e[2], e[3], e[4]]), 1.0))
	# Weapon cones, centred on each gun just above its deck: yellow can fire,
	# vermillion faces into its own hull.
	var guns := false
	for p in cells:
		var e: Array = cells[p]
		if not DesignLib.is_weapon(e[0]) or e[4]:
			continue
		var arc := DesignLib.gun_arc_deg(e[0])
		var gd := DesignLib.gun_dir_of(_entry(p, e))
		if arc >= 180.0 or absf(gd.y) > 0.5:
			continue
		var bad := _gun_blocked(p)
		if not show_guns or e[0] != tool:   # the gun in your hand only: all at once hid the ship
			continue
		# Begin only once a cone is drawn: an empty surface logs engine errors.
		if not guns:
			im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
			guns = true
		var col := Color(BAD_COLOR, 0.22) if bad else Color(WARN, 0.09)
		var sz := DesignLib.footprint(e[0], e[3])
		var cen := Vector3(p) + Vector3(sz.x - 1, 0, sz.z - 1) * 0.5 + Vector3(0, 0.55, 0)
		var a0 := atan2(gd.x, -gd.z)
		var hw := deg_to_rad(arc)
		var rr := r * (0.4 if bad else 0.75)
		for k in 16:
			var t0 := a0 - hw + 2.0 * hw * k / 16
			var t1 := a0 - hw + 2.0 * hw * (k + 1) / 16
			for v in [Vector3.ZERO, Vector3(sin(t0), 0, -cos(t0)) * rr, Vector3(sin(t1), 0, -cos(t1)) * rr]:
				im.surface_set_color(col)
				im.surface_add_vertex(cen + v)
	if guns:
		im.surface_end()
	_arcs.mesh = im


## The team's shape where the finished ship will wear it (HullSign: the same rule).
func _place_signs() -> void:
	if _sign:
		_sign.queue_free()
		_sign = null
	_sign_at = []
	if not HullSign.wears(_design()):
		return
	var at := HullSign.places(_owner, func(o: Vector3i) -> String: return cells[o][0])
	_sign_at = at.filter(func(p): return not cells[_owner[p[0]]][4] and (_whole() or p[0].y <= layer))
	_sign = HullSign.preview(_sign_at, TEAM)
	_ship_root.add_child(_sign)


func _fit_bounds() -> void:
	var b := MIN_BOUNDS
	for p in _owner:
		b = Vector3i(maxi(b.x, absi(p.x) + 6), maxi(b.y, absi(p.y) + 2), maxi(b.z, absi(p.z) + 6))
	bounds = Vector3i(mini(b.x, MAX_BOUNDS.x), mini(b.y, MAX_BOUNDS.y), mini(b.z, MAX_BOUNDS.z))


# --- Editing ----------------------------------------------------------------------

func _center(anchor: Vector3i, sz: Vector3i) -> Vector3:
	return Vector3(anchor) + Vector3(sz - Vector3i.ONE) * 0.5


func _state() -> Array:
	return [cells.duplicate(true), _auto.duplicate(), _suppressed.duplicate(), doors.duplicate(), _door_off.duplicate(), _ship_no, design_name, _home, _from]


func _restore(s: Array) -> void:
	_mid_swap = false
	cells = s[0]
	_auto = s[1]
	_suppressed = s[2]
	doors = s[3]
	_door_off = s[4]
	if s.size() > 5 and s[5] != _ship_no:   # back over New or Paste: the other ship, with its name
		_ship_no = s[5]
		design_name = s[6]
		_home = s[7]
		_from = s[8] if s.size() > 8 else AsDesigned.origin({"name": design_name})
		_name_edit.text = design_name
		if DesignLib.has(_home):
			_load_pick.selected = DesignLib.names().find(_home)
		else:
			_unsaved_pick()
	_say("")
	_rebuild_owner()
	_rebuild()


## The drawing as it stands at a shared table (DrawLine): the other's step comes
## in, or mine is put right. No new entry for Undo, no word, no sound.
func take_shared(d: Array) -> void:
	part_move.forget()
	cells = d[0]
	_auto = d[1]
	_suppressed = d[2]
	doors = d[3]
	_door_off = d[4]
	_rebuild_owner()
	_rebuild()


## Another's ship comes onto my grid: name, paint and all. Mine only once saved.
func take_ship(d: Dictionary) -> void:
	_parts_mode()
	_mid_swap = false
	_last_put = null
	_apply_design(d)
	_undo.clear()
	_redo.clear()
	_focus()
	_place_camera(true)
	_unsaved_pick()
	_empty_hand()
	_rebuild()


## The list goes back to the ship that is still on the grid.
func pick_back() -> void:
	var i := -1 if draw_along.guest() else DesignLib.names().find(design_name)
	if i >= 0:
		_load_pick.selected = i
	else:
		_unsaved_pick()


var draw_along := DrawAlong.new(self)


func _shared_line() -> DrawLine:
	var l: DrawLine = in_match.arena.get_node_or_null("DrawLine") if in_match != null else null
	return l if l != null and l.shared() and l.builder == self else null


var edited_ms := -1000000   # the last real change (MatchBuilder tells the host)


func _snapshot() -> void:
	edited_ms = Time.get_ticks_msec()
	_acts += 1
	_undo.append(_state())
	_redo.clear()
	if _undo.size() > 120:
		_undo.pop_front()


func _do_undo() -> void:
	if _shared_line():
		_shared_line().undo()
		return
	if _undo.is_empty():
		return
	_acts += 1
	_redo.append(_state())
	_step_to(_undo.pop_back())


func _do_redo() -> void:
	if _shared_line():
		_shared_line().undo(true)
		return
	if _redo.is_empty():
		return
	_acts += 1
	_undo.append(_state())
	_step_to(_redo.pop_back())


## Undo and redo sound like what they do: a part goes, or one comes (back).
func _step_to(to: Array) -> void:
	var had := cells.size() - _auto.size() + doors.size()   # the skin that fills a gap by itself is no part
	var same: bool = to[0] == cells and to[3] == doors
	_restore(to)
	if not same:
		_sfx("build_remove" if cells.size() - _auto.size() + doors.size() < had else "build_place")


func _in_bounds(p: Vector3i) -> bool:
	return absi(p.x) <= MAX_BOUNDS.x and absi(p.y) <= MAX_BOUNDS.y and absi(p.z) <= MAX_BOUNDS.z


## Mirror image of a part's anchor (the part keeps its width).
func _mirror_of(p: Vector3i, sz := Vector3i.ONE) -> Vector3i:
	return Vector3i(-p.x - (sz.x - 1), p.y, p.z)


func _mirror_fb_of(p: Vector3i, sz := Vector3i.ONE) -> Vector3i:
	return Vector3i(p.x, p.y, -p.z - (sz.z - 1))


## The front/back mirror sits under More tools: while it is on, the Mirror
## button you always see says so (first-timer run on two decks, 29 Dec).
func _name_mirror() -> void:
	if _mirror_box == null:
		return
	_mirror_box.text = "Mirror (M)" if not mirror_fb else ("Mirror + front/back" if mirror else "Only front/back (N)")


## All anchors a placement at p makes under the symmetry settings, each with
## its mirrored shield facing.
func _sym(p: Vector3i, sz: Vector3i, f: String) -> Array:
	return [[p, f]] if _once() else _twins(p, sz, f)


## A part a ship needs only once is never doubled by Mirror (vision, 29 Dec).
func _once() -> bool:
	return not part_move.on() and ONE_IS_ENOUGH.has(Defs.family(tool))


func _no_double() -> String:
	var one: String = ONE_IS_ENOUGH[Defs.family(tool)]
	return "Mirror does not double %s %s." % ["an" if one[0].to_lower() in "aeiou" else "a", one]


func _twins(p: Vector3i, sz: Vector3i, f: String) -> Array:
	var out := [[p, f]]
	if mirror:
		out.append([_mirror_of(p, sz), DesignLib.mirror_facing(tool, f, true)])
	if mirror_fb:
		for k in out.duplicate():
			out.append([_mirror_fb_of(k[0], sz), DesignLib.mirror_facing(tool, k[1], false)])
	var seen := {}
	var uniq := []
	for k in out:
		# A wide part on the middle line has no room for its copy: one part,
		# where you point (it used to land on the other side).
		if not seen.has(k[0]) and not uniq.any(func(u): return _overlap(u[0], k[0], sz)):
			seen[k[0]] = true
			uniq.append(k)
	return uniq


func _overlap(a: Vector3i, b: Vector3i, sz: Vector3i) -> bool:
	var d := (a - b).abs()
	return d.x < sz.x and d.y < sz.y and d.z < sz.z


## ONE RULE FOR EVERY CELL (vision 2026-12-19): a click never removes a part
## of another kind. A part of footprint sz fits at anchor p when every cell
## is in bounds and free, auto skin, or held by ONE part of the held part's
## own family (a swap: the card names it, undo brings the old part back).
func _fits(p: Vector3i, sz: Vector3i) -> bool:
	var b = _blockers(p, sz)
	return b != null and (b.is_empty() or (b.size() == 1 and _swappable(b[0])))


## The real (not auto skin) parts under a footprint at p, by anchor; null if
## any cell is off the building area.
func _blockers(p: Vector3i, sz: Vector3i):
	var out: Array[Vector3i] = []
	for dx in sz.x:
		for dy in sz.y:
			for dz in sz.z:
				var c := p + Vector3i(dx, dy, dz)
				if not _in_bounds(c):
					return null
				if _owner.has(c) and not _auto.has(_owner[c]) and not out.has(_owner[c]):
					out.append(_owner[c])
	return out


## Swap groups: the held part may replace a part of its own family. Corridor
## and armour are one group (both plain structure), so are the three brains.
const SWAP_GROUP := {"hull": "structure", "armor": "structure", "spikes": "structure", "helm": "brain", "bridge": "brain", "command": "brain"}


func _swap_group(t: String) -> String:
	var f := Defs.family(t)
	return SWAP_GROUP.get(f, f)


func _swappable(a: Vector3i) -> bool:
	return not part_move.on() and cells.has(a) and _swap_group(cells[a][0]) == _swap_group(tool)


## The very same part already sits at p (a click changes nothing).
func _same_here(p: Vector3i, sz: Vector3i) -> bool:
	var b = _blockers(p, sz)
	if b == null or b.size() != 1 or b[0] != p:
		return false
	var e: Array = cells[p]
	return e[0] == tool and e[3] == rot and e[2] == _way(p) and e[4] == ghost_brush


var _way_key := ""
var _way_val := ""
var _way_stop := ""   # what stands in front of a middle gun, "" = nothing


## Which way the held part will face at p: F's choice, or Auto's. A gunner's
## gun in the middle columns looks forward, unless the ship itself stands in
## that line: then the nearest free way (vision, 24 Dec). It is written into
## the part, so ships saved before keep the way they face.
func _way(p: Vector3i) -> String:
	if not _faces(tool):
		return ""
	if facing != "" or seat == "helm" or not DesignLib.is_weapon(tool) or DesignLib.gun_arc_deg(tool) >= 180.0:
		_way_stop = ""
		return facing
	var k := "%s|%s|%d|%d" % [p, tool, rot, _rev]
	if k != _way_key:
		_way_key = k
		_way_stop = ""
		_way_val = _middle_way(p)
	return _way_val


func _middle_way(p: Vector3i) -> String:
	var sz := DesignLib.footprint(tool, rot)
	var off := p.x + (sz.x - 1) * 0.5
	if absf(off) > 1.0:
		return ""   # a gun at the side looks outward, as ever
	var mine := {}
	for q in DesignLib.covered([tool, p.x, p.y, p.z, "", "", rot]):
		mine[q] = true
		if _owner.has(q):   # what it replaces is gone
			for q2 in DesignLib.covered(_entry(_owner[q], cells[_owner[q]])):
				mine[q2] = true
	var out := ["right", "left"] if off >= 0.0 else ["left", "right"]
	for way: String in ["front"] + out + ["back"]:
		var stop := _in_way(mine, Vector3i(DesignLib.FACING_DIRS[way]))
		if way == "front":
			_way_stop = stop
		if stop == "":
			return "" if DesignLib.arc_dir_of([tool, p.x, p.y, p.z, seat, "", rot, false]) == DesignLib.FACING_DIRS[way] else way
	return ""


## The part of ours in the line these cells look along, by name. Grey skin
## does not count: it makes way for guns.
func _in_way(mine: Dictionary, dir: Vector3i) -> String:
	for q: Vector3i in mine:
		for k in range(1, 40):
			var c := q + dir * k
			if _owner.has(c) and not mine.has(c) and not _auto.has(_owner[c]) and not cells[_owner[c]][4]:
				return _pname(cells[_owner[c]][0])
	return ""


## The part a placement at p would swap out (its anchor), or null.
func _swap_at(p: Vector3i, sz: Vector3i):
	var b = _blockers(p, sz)
	if b == null or b.size() != 1 or not _swappable(b[0]):
		return null
	var a: Vector3i = b[0]
	var e: Array = cells[a]
	var f := _way(p)
	if a == p and e[0] == tool and e[3] == rot and e[2] == f and e[4] == ghost_brush:
		return null   # the very same part: nothing changes
	return a


## True when a part at p would touch the ship (or the ship is empty).
## A placement that floats free is drawn yellow and labelled "not attached",
## so the cursor ghost never reads as a part of the ship.
func _touches_ship(p: Vector3i, sz: Vector3i) -> bool:
	if _owner.is_empty():
		return true
	for dx in range(-1, sz.x + 1):
		for dy in range(-1, sz.y + 1):
			for dz in range(-1, sz.z + 1):
				var inside_x := dx >= 0 and dx < sz.x
				var inside_y := dy >= 0 and dy < sz.y
				var inside_z := dz >= 0 and dz < sz.z
				var outs := int(not inside_x) + int(not inside_y) + int(not inside_z)
				if outs == 1 and _owner.has(p + Vector3i(dx, dy, dz)):
					return true
	return false


var _jn_rev := -1
var _jn := {}   # spot and part -> joined, for the ship as it stands


## True when a click at p leaves the part joined to the ship: it touches it, or
## the skin opens a corridor that reaches it (the card said "not attached" and
## the click joined it, hand play 2026-12-24).
func _joins(p: Vector3i, sz: Vector3i) -> bool:
	if _touches_ship(p, sz):
		return true
	var f := _way(p)
	if ghost_brush or not auto_skin or array_view.kit or not Doorways.walkable_type(tool) or _why_not(p, sz, f) != "":
		return false
	if _jn_rev != _rev:
		_jn_rev = _rev
		_jn.clear()
	var k := "%s|%s|%s|%d" % [p, tool, f, rot]
	if _jn.has(k):
		return _jn[k]
	_jn[k] = false
	var near := AABB(Vector3(p), Vector3(sz)).grow(_dig_depth + 1.0)
	if not _owner.keys().any(func(c): return near.has_point(Vector3(c) + Vector3.ONE * 0.5)):
		return false   # too far for any corridor
	var ours := {}
	for a in cells:
		if not _auto.has(a):
			ours[a] = true
	var keep := _try_place(p, sz, f)
	_jn[k] = _reaches(p, ours)
	_put_back(keep)
	return _jn[k]


## Is one of these parts face to face with the part at p, over any others?
func _reaches(p: Vector3i, these: Dictionary) -> bool:
	var seen := {p: true}
	var todo := [p]
	while not todo.is_empty():
		var c: Vector3i = todo.pop_back()
		if these.has(_owner.get(c)):
			return true
		for dv in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK]:
			var n: Vector3i = c + dv
			if not seen.has(n) and _owner.has(n):
				seen[n] = true
				todo.append(n)
	return false


func _clear_auto_under(p: Vector3i, sz: Vector3i) -> void:
	for dx in sz.x:
		for dy in sz.y:
			for dz in sz.z:
				var c := p + Vector3i(dx, dy, dz)
				if _owner.has(c) and _auto.has(_owner[c]):
					cells.erase(_owner[c])
					_auto.erase(_owner[c])
	_rebuild_owner()


## Why a part may not go at p (thruster exhaust rule), or "" if it may.
## G: thrusters never point into the ship, and nothing sits in an exhaust.
func _exhaust_conflict(p: Vector3i, t: String, f: String, r: int, gone = null) -> String:
	var mine := {}
	for q in DesignLib.covered([t, p.x, p.y, p.z, "", f, r]):
		mine[q] = true
	if gone != null:   # a swap: the old part's cells leave with it
		for q in DesignLib.covered([cells[gone][0], gone.x, gone.y, gone.z, "", "", cells[gone][3]]):
			mine[q] = true
	if DesignLib.has_nozzle(t):
		var solid := {}
		for q in _owner:
			if not _auto.has(_owner[q]):
				solid[q] = true
		for q in DesignLib.exhaust_ray([t, p.x, p.y, p.z, "", f, r]):
			if solid.has(q) and not mine.has(q):
				return "EXHAUST BLOCKED: it would blow into the ship. Face it so the exhaust points out to space (F turns it)."
	for a in cells:
		var e: Array = cells[a]
		if not DesignLib.has_nozzle(e[0]) or mine.has(a) or (gone != null and a == gone):
			continue
		for q in DesignLib.exhaust_ray(_entry(a, e)):
			if mine.has(q):
				return "IN AN EXHAUST: that spot is in a thruster's exhaust (striped). Keep it clear."
	return ""


## The neighbour deck you build on: the one toward the crew deck (deck 0
## shows deck -1 under it).
func _base_deck() -> int:
	return layer + 1 if layer < 0 else layer - 1


## THE CURSOR CARD (vision 2026-12-18): the one thing drawn at the cursor.
## Line 1, largest: the verdict, with a tick or a cross (readable without
## colour): "CLICK: place Laser S" or why not. Then what you hold (seat,
## ghost), then what is under the cursor and any problem marked there. It
## sits beside the ghost and the part under the cursor, never on them, and
## flips side at the grid's edge. No delay, no fade.
var _card_docked := false   # the cursor card sits in the key-hint strip
var _rscroll: ScrollContainer
var _held_box: VBoxContainer
var _pscroll: ScrollContainer
var _parts_more: Label
var _more_below: Label


var _card_hold := false
var _card_hold_at := Vector2.ZERO


## Loading a ship empties the hand: first you look at it, then you pick.
var _hand_empty := false
## Cell where a click was just refused: only there the card turns orange.
var _refused := Vector3i(999, 999, 999)


func _empty_hand() -> void:
	_hand_empty = true
	array_view.kit = false
	for k in _part_buttons:
		_part_buttons[k].button_pressed = false
	_tool_card.text = "[b]Nothing[/b]\n[color=#9aa6b8]Pick a part above to build. Drag a part of the ship to move it. Point at a room to read what it is.[/color]"
	_tool_icon.texture = null
	for c in [_seat_title, _seat_row, _seat_say, _facing_title, _facing_row]:
		if c:
			c.visible = false
	_ed_dirty = true


## Pointing at a room the held part does not fit on is reading, not a
## mistake: the card names the room, nothing turns orange (cold run 6).
## Why the held part (or the ready-made array) can't go to p.
func _held_why(p: Vector3i) -> String:
	if array_view.kit:
		return array_view.kit_why(p)
	return _why_not(p, DesignLib.footprint(tool, rot), _way(p))


func _just_looking(why: String) -> bool:
	return _hand_empty or (not part_move.on() and why != "" and _hover != _refused and _owner.has(_hover) and not _auto.has(_owner[_hover]))


func _cursor_card(ed: Control, font: Font) -> void:
	_card_docked = false
	if _card_hold:
		if ed.get_local_mouse_position().distance_to(_card_hold_at) < 4.0 and not door_mode:
			return
		_card_hold = false
	var rows := []   # [text, colour, size, mark] mark: "ok" | "no" | "warn" | ""
	var keep := Rect2()   # what the card must not cover
	var looking := not door_mode and _just_looking("" if _hand_empty else _held_why(_hover))
	if array_view.kit and not door_mode and not looking:
		keep = array_view.kit_rect(_hover)
		var kw := array_view.kit_why(_hover).trim_prefix("X  ")
		if kw != "":
			rows.append([kw[0].to_upper() + kw.substr(1), BAD_COLOR.lightened(0.35), 15, "no"])
		else:
			var free: bool = not array_view.kit_touches(_hover)
			rows.append(["CLICK: place the array" + (", not attached" if free else ""), WARN if free else OK_COLOR.lightened(0.25), 15, "warn" if free else "ok"])
			rows.append(["%s, %s" % [ArrayView.damage(BeamArray.dps(2, 2)), ArrayView.hot(2, 2)], ArrayView.SAY, 13, ""])
	elif not door_mode and not looking:
		var sz := DesignLib.footprint(tool, rot)
		var f := _way(_hover)
		keep = _view_rect(_hover, sz)
		for k in _sym(_hover, sz, f):   # mirror copies are part of the ghost
			keep = keep.merge(_view_rect(k[0], sz))
		var why := _why_not(_hover, sz, f).trim_prefix("X  ")
		var nm := _pname(tool)
		if why != "":
			var head := why.get_slice(": ", 0) if why.contains(": ") else why
			rows.append([head[0].to_upper() + head.substr(1), BAD_COLOR.lightened(0.35), 15, "no"])
			if why.contains(": "):
				var rest := why.substr(head.length() + 2)
				rows.append([rest[0].to_upper() + rest.substr(1), Color(1, 1, 1, 0.85), 13, ""])
		elif not _joins(_hover, sz):
			rows.append(["CLICK: place %s, not attached" % nm, WARN, 15, "warn"])
			rows.append(["It would float free: join it to the ship face to face.", Color(1, 1, 1, 0.8), 13, ""])
		else:
			var gone = _swap_at(_hover, sz)
			if _same_here(_hover, sz):
				if DesignLib.is_weapon(tool) and cells[_hover][1] != seat:   # the way to give a gun to somebody else
					rows.append(["CLICK: %s fires this %s" % ["the pilot" if seat == "helm" else str(DesignLib.SEAT_NAMES[seat]).to_lower(), nm], OK_COLOR.lightened(0.25), 15, "ok"])
				else:
					rows.append(["%s is already here" % nm, Color(1, 1, 1, 0.8), 15, ""])
			elif gone != null:
				var was := _pname(cells[gone][0])
				rows.append([("CLICK: swap %s for %s" % [was, nm]) if was != nm else ("CLICK: turn this %s" % nm), WARN, 15, "warn"])
			else:
				rows.append(["CLICK: place %s" % nm, OK_COLOR.lightened(0.25), 15, "ok"])
		# Mirror copies: say what each one will really do.
		if why == "":
			var cp_no := ""
			var cp_swap := 0
			for k in _sym(_hover, sz, f):
				if k[0] == _hover:
					continue
				var w2 := _why_not(k[0], sz, k[1]).trim_prefix("X  ")
				if w2 != "":
					cp_no = w2
				elif _swap_at(k[0], sz) != null:
					cp_swap += 1
			if _once():
				if _twins(_hover, sz, f).size() > 1:
					rows.append([_no_double(), Color(1, 1, 1, 0.85), 13, ""])
			elif mirror and _sym(_hover, sz, f).size() == 1 and _mirror_of(_hover, sz) != _hover:
				rows.append(["On the middle line: one part, no mirror copy.", Color(1, 1, 1, 0.85), 13, ""])
			if cp_no != "":
				rows.append(["Mirror copy left out (%s)" % cp_no.get_slice(" (", 0).get_slice(": ", 0), WARN, 13, ""])
			elif cp_swap > 0:
				rows.append(["Mirror copy swaps too.", WARN, 13, ""])
		if view_axis == 0 and layer != 0 and why == "" and _joins(_hover, sz):
			var under := 0
			for dx in sz.x:
				for dz in sz.z:
					if _owner.has(Vector3i(_hover.x + dx, _base_deck(), _hover.z + dz)):
						under += 1
			if under == 0:
				rows.append(["Over open space: allowed, it only has to touch the ship face to face.", Color(1, 1, 1, 0.8), 13, ""])
			elif under < sz.x * sz.z:
				rows.append(["Partly over open space: allowed.", Color(1, 1, 1, 0.8), 13, ""])
		if why == "" and _joins(_hover, sz) and not _same_here(_hover, sz):
			var bx := _boxed_after(_hover, sz, f)
			if bx != "":
				rows[0] = ["CLICK: place %s, %s after" % [nm, "CUT OFF" if Defs.family(tool) == "hull" else "BOXED IN"], WARN, 15, "warn"]
				rows.append([bx, Color(1, 1, 1, 0.85), 13, ""])
			elif DroneGate.needs(tool) and _bx_gate != null and _bx_gate.is_empty():
				rows[0] = ["CLICK: place %s, NO WAY OUT after" % nm, WARN, 15, "warn"]
				rows.append(["Every side is walled in: its %s can't get out." % DroneGate.what(tool), Color(1, 1, 1, 0.85), 13, ""])
			elif _in_line(_hover, sz):
				rows[0] = ["CLICK: place %s, LINE BLOCKED after" % nm, WARN, 15, "warn"]
				rows.append(["A gun behind it would shoot into it.", Color(1, 1, 1, 0.85), 13, ""])
		if why == "" and not _same_here(_hover, sz):
			var cp := _cp_after(_hover, sz, f)
			if cp != Vector2i.ZERO:
				rows[0] = ["CLICK: place %s, GUNS STAY OFF after" % nm, BAD_COLOR.lightened(0.35), 15, "warn"]
				rows.insert(1, ["Needs %d Command Points, a full crew gives %d. %s." % [cp.x, cp.y, DesignLib.more_cp(_cp_list)], Color(1, 1, 1, 0.85), 13, ""])
			var bad := _useless_after(_hover, sz, f) if _joins(_hover, sz) else {}
			if not bad.is_empty():
				rows[0] = ["CLICK: place %s, %s after" % [nm, bad.tag], WARN, 15, "warn"]
				rows.insert(1, [bad.text, Color(1, 1, 1, 0.85), 13, ""])
		if why == "" and _joins(_hover, sz) and not _same_here(_hover, sz):
			for s in _change_after(_hover, sz, f):
				rows.append([s, Color(1, 1, 1, 0.95), 13, "", true])   # true: kept whole when the card docks
		if tool in BeamArray.PIECES and why == "" and not ghost_brush and not _same_here(_hover, sz):
			var ch: Array = array_view.change(tool, _sym(_hover, sz, f))
			if ch.size() != 2 or not array_view.told():
				rows.append_array(ch)
		if DesignLib.has_nozzle(tool):
			var pw := push_word([tool, _hover.x, _hover.y, _hover.z, "", f, rot, false])
			rows.append([("Auto picked: pushes the ship %s" if f == "" else "Pushes the ship %s") % pw, Color(1, 1, 1, 0.92), 13, ""])
		if why == "" and facing == "" and DesignLib.is_weapon(tool) and seat != "helm" and DesignLib.gun_arc_deg(tool) < 180.0:
			# Only a faint fan said where it looks (hand play 2026-12-24).
			var to := DesignLib.arc_dir_of([tool, _hover.x, _hover.y, _hover.z, seat, f, rot, false])
			if to != Vector3.FORWARD:
				var because := "" if _way_stop == "" else "%s stands in front: " % _way_stop
				rows.insert(1, ["%sAuto turns it to the %s here. F turns it." % [because, "back" if to == Vector3.BACK else "side"], WARN if to == Vector3.BACK else Color(1, 1, 1, 0.92), 13, "", true])
		if why == "" and _scatters(tool, seat):
			rows.append([SCATTER, Color(1, 1, 1, 0.92), 13, ""])
		var held := []
		if DesignLib.is_weapon(tool):
			held.append("fired by " + DesignLib.SEAT_NAMES.get(seat, "").to_lower())
		if ghost_brush:
			held.append("as a ghost (planned, not built)")
		if (mirror or mirror_fb) and why == "":
			held.append("mirror on")
		if not held.is_empty():
			rows.append([", ".join(held).capitalize().substr(0, 1) + ", ".join(held).substr(1), Color(1, 1, 1, 0.75), 13, ""])
	if door_mode and not _door_v.is_empty():
		keep = _view_rect(_hover)
		var dv := _door_v
		rows.append([dv.head, OK_COLOR.lightened(0.25) if dv.ok and not dv.has else (Color(1, 1, 1, 0.92) if dv.ok else BAD_COLOR.lightened(0.35)), 15, ("ok" if not dv.has else "") if dv.ok else "no"])
		rows.append([dv.why, Color(1, 1, 1, 0.85), 13, ""])
	elif door_mode:
		pass
	elif _owner.has(_hover):
		var ho: Vector3i = _owner[_hover]
		var he: Array = cells[ho]
		keep = keep.merge(_view_rect(ho, DesignLib.footprint(he[0], he[3]))) if keep.size != Vector2.ZERO else _view_rect(ho, DesignLib.footprint(he[0], he[3]))
		var txt := ("" if looking else "Here: ") + _pname(he[0])
		if DesignLib.is_weapon(he[0]) and DesignLib.SEAT_NAMES.get(he[1], "") != "":
			txt += " (" + DesignLib.SEAT_NAMES.get(he[1], "").to_lower() + ")"
		if he[4]:
			txt += ", ghost"
		elif _auto.has(ho):
			txt += " (auto skin)"
		# What sits here, by name only: what a part does is IN YOUR HAND's job.
		if not rows.is_empty() and rows[0][3] == "no" and str(rows[0][0]).begins_with(_stands(ho)):
			pass   # the refusal already names this room
		elif _auto.has(ho) or looking or door_mode or rows.is_empty() or rows[0][3] == "no":
			rows.append([txt, Color(1, 1, 1, 0.92), 15 if looking else 13, ""])
		else:
			rows.push_front([txt.trim_prefix("Here: "), Color(1, 1, 1, 0.92), 15, ""])   # the room first, then what a click does
		if looking and not he[4] and _scatters(he[0], he[1]):
			rows.append([SCATTER, WARN, 13, ""])
		if looking and not he[4] and he[0] != "hull" and _best_for(he[0]) != "":
			var ar: Array = array_view.about(ho)
			if not ar.is_empty() and not array_view.told():
				rows.append_array(ar)
			rows.append([_best_for(he[0])[0].to_upper() + _best_for(he[0]).substr(1) + ".", Color(1, 1, 1, 0.8), 13, ""])
		if looking and not _hand_empty and tool != he[0] and _swappable(ho) and not Defs.family(tool) in ["hull", "armor"]:
			# A Bridge held over the Cockpit: say why it does not just take its place.
			var stop := _why_not(_hover, DesignLib.footprint(tool, rot), _way(_hover)).trim_prefix("X  ").get_slice(" (right-click", 0)
			if stop != "":
				rows.insert(1, ["No room for %s here, %s." % [_pname(tool), stop], WARN, 13, ""])
		if looking and not _hand_empty:
			rows.append(["Right-click removes it.", Color(1, 1, 1, 0.75), 13, ""])
		if _auto.has(ho) and not he[4] and not rows.any(func(w): return w[3] == "no"):   # never beside "X is in the way"
			rows.append(["Grey skin wraps the ship by itself: build over it freely.", Color(0.8, 0.84, 0.9), 13, ""])
	elif keep.size == Vector2.ZERO:
		keep = _view_rect(_hover)
	if part_move.on():   # the same verdict, but the mouse lets go instead of clicking
		for row in rows:
			row[0] = str(row[0]).replace("CLICK: place", "LET GO: put") + (" here" if row[3] == "ok" and str(row[0]).begins_with("CLICK: place") else "")
	var level := _above_below(_hover) if view_axis == 0 and not door_mode else ""
	if level != "":
		rows.append([level, Color(1, 1, 1, 0.85), 13, ""])
	if not looking and not _hover_fine and fit_spots.say() != "":
		rows.append([fit_spots.say(), Color(1, 1, 1, 0.92), 13, "", true])
	var bay := _bay_reach()
	if not bay.is_empty():
		var bw := DroneReach.words(bay.reach, bay.list)
		rows.append([bw[0], Color(1, 1, 1, 0.92) if bw[1] else WARN, 13, "" if bw[1] else "warn"])
	var mark_row := []   # what the mark under the mouse means
	var hi := _issue_at(_hover)
	if hi < 0:
		hi = _badge_text
	if hi >= 0 and hi < _issues.size():
		var it: Dictionary = _issues[hi]
		mark_row = ["%d %s: %s" % [_issue_number(hi), it.tag, it.text], ERR if it.sev == DesignLib.STOP else WARN, 13, ""]
		rows.append(mark_row)
	if rows.is_empty():
		return
	var tw := minf(300.0, ed.size.x - 40.0)
	var mark_w := 22.0
	var hs := []
	var th := 10.0
	for r in rows:
		var w: float = tw - (mark_w if r[3] != "" else 0.0)
		var h := font.get_multiline_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, w, r[2]).y
		hs.append(h)
		th += h + 3.0
	var cw := tw + 14.0
	# Beside what it describes (right, left, below, above), on free grid
	# only: never over a ship part or a ghost. No free spot: it docks in
	# its fixed home, the strip at the foot of the grid where the key hints
	# are (they hide meanwhile; they are in KEY too). Vision 2026-12-18.
	var bottom := ed.size.y - 66.0
	var solid: Array[Rect2] = [keep.grow(4.0)]
	if _first_steps_left() > 0 and _first_steps_bottom > 0.0:
		solid.append(Rect2(0, 0, ed.size.x, _first_steps_bottom + 4.0))   # START HERE stays readable
	if _drew_disc.size != Vector2.ZERO:
		solid.append(_drew_disc)
	# Off deck 0 the deck below shows through, shaded: that is what you build
	# on, so the card keeps off it too (vision cold run 2026-12-18).
	var under := _base_deck() if layer != 0 else layer
	for q: Vector3i in _owner:
		if _in_slice(q, Vector3i.ONE) if view_axis != 0 else (q.y == layer or q.y == under):
			solid.append(_view_rect(q))
	var cands := [Vector2(keep.end.x + 12.0, keep.position.y), Vector2(keep.position.x - 12.0 - cw, keep.position.y),
		Vector2(keep.get_center().x - cw * 0.5, keep.end.y + 10.0), Vector2(keep.get_center().x - cw * 0.5, keep.position.y - th - 10.0),
		Vector2(4.0, keep.position.y), Vector2(ed.size.x - cw - 4.0, keep.position.y)]   # free grid at either edge
	var pos = null
	for ci in cands.size():
		var c: Vector2 = cands[ci]
		if ci == 2 or ci == 3:
			c.x = clampf(c.x, 4.0, maxf(4.0, ed.size.x - cw - 4.0))
		else:
			c.y = clampf(c.y, 4.0, maxf(4.0, bottom - th))
		var r := Rect2(c, Vector2(cw, th))
		if c.x >= 4.0 and c.x + cw <= ed.size.x - 4.0 and c.y >= 4.0 and c.y + th <= bottom and not solid.any(func(o): return o.intersects(r)):
			pos = c
			break
	_card_docked = pos == null
	if _card_docked:
		# Docked: grid-wide and short, the verdict then the rest on one
		# line, inside the strip the hints and the deck line leave free.
		if rows.size() > 1:
			rows.erase(mark_row)   # comes back whole, as the last line
		else:
			mark_row = []
		var does := rows.filter(func(q): return q.size() > 4)
		if not does.is_empty():
			# The click first (it names the part that is here), then what it changes.
			rows = rows.filter(func(q): return q.size() == 4)
			if not str(rows[0][0]).begins_with("CLICK: ") and rows.size() > 1 and str(rows[1][0]).begins_with("CLICK: "):
				rows.remove_at(0)
			if rows.any(func(q): return q[0] == "Mirror copy swaps too."):
				rows[0][0] += ", both sides"
		if rows.size() > 2 or (rows.size() > 1 and not does.is_empty()):
			var rest := []
			for r in rows.slice(1):
				var t: String = r[0]
				# Short forms: the part's name, the problem's tag.
				if t.begins_with("Here: "):
					t = "Here: " + t.get_slice(": ", 1)
				elif (r[1] == ERR or r[1] == WARN) and not t.begins_with("CLICK: "):
					t = t.get_slice(": ", 0)
				rest.append(t)
			# One line, broken only between phrases: drop "Here:" first, then
			# from the end, until it fits (vision 2026-12-18).
			var lim := ed.size.x - 44.0
			while rest.size() > 1 and font.get_string_size("   ".join(rest), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > lim:
				var hi_i := -1
				for k in rest.size():
					if str(rest[k]).begins_with("Here: "):
						hi_i = k
				rest.remove_at(hi_i if hi_i >= 0 else rest.size() - 1)
			rows = [rows[0], ["   ".join(rest), Color(1, 1, 1, 0.8), 13, ""]] if does.is_empty() or str(rows[0][3]) == "warn" and not str(rows[0][0]).begins_with("CLICK: swap") else [rows[0]]
		rows.append_array(does)
		if not mark_row.is_empty():
			rows.append(mark_row)
		tw = ed.size.x - 30.0
		cw = tw + 14.0
		hs.clear()
		th = 10.0
		for r in rows:
			var h := font.get_multiline_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, tw - (mark_w if r[3] != "" else 0.0), r[2]).y
			hs.append(h)
			th += h + 3.0
		pos = Vector2(8.0, ed.size.y - th - 4.0)
		# Never over the cell it is about: at the stern it docks at the top.
		var low := Rect2(pos - Vector2(0, RangeLine.SLIM), Vector2(cw, th + RangeLine.SLIM)).intersects(keep)
		var top := maxf(38.0, _first_steps_bottom + 4.0 if _first_steps_left() > 0 else 38.0)   # under KEY
		if low and not Rect2(8.0, top, cw, th).intersects(keep):
			pos.y = top
		elif _range_part() != "":
			RangeLine.draw_slim(ed, _range_part(), _built_types(), pos.y)
	var cpos: Vector2 = pos
	var box := Rect2(cpos, Vector2(cw, th))
	ed.draw_rect(box, Color(0.02, 0.03, 0.05, 0.94))
	ed.draw_rect(box, Color(rows[0][1], 0.7) if rows[0][3] != "" else Color(0.45, 0.65, 1.0, 0.5), false, 1.5)
	var y := cpos.y + 6.0
	for i in rows.size():
		var r: Array = rows[i]
		var x := cpos.x + 7.0
		if r[3] != "":
			_verdict_mark(ed, Vector2(x + 8.0, y + font.get_ascent(r[2]) * 0.55), r[3], r[1])
			x += mark_w
		ed.draw_multiline_string(font, Vector2(x, y + font.get_ascent(r[2])), r[0], HORIZONTAL_ALIGNMENT_LEFT, tw - (x - cpos.x - 7.0), r[2], -1, r[1])
		y += hs[i] + 3.0


## Tick, cross or "!" drawn as shapes: the verdict reads without colour.
func _verdict_mark(ed: Control, c: Vector2, kind: String, col: Color) -> void:
	match kind:
		"ok":
			ed.draw_polyline(PackedVector2Array([c + Vector2(-6, 0), c + Vector2(-2, 5), c + Vector2(7, -6)]), col, 3.0)
		"no":
			ed.draw_line(c + Vector2(-6, -6), c + Vector2(6, 6), col, 3.0)
			ed.draw_line(c + Vector2(-6, 6), c + Vector2(6, -6), col, 3.0)
		"warn":
			ed.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -8), c + Vector2(8, 6), c + Vector2(-8, 6)]), col)
			ed.draw_line(c + Vector2(0, -3), c + Vector2(0, 2), Color.BLACK, 2.0)
			ed.draw_circle(c + Vector2(0, 4.2), 1.1, Color.BLACK)


## Short reason a part can't go here ("" when it can), for the cursor.
## The part at a, as the one that is in the way: "The corridor", "Medbay S".
func _stands(a: Vector3i) -> String:
	return "The corridor" if cells[a][0] == "hull" else _pname(cells[a][0])


func _why_not(p: Vector3i, sz: Vector3i, f: String) -> String:
	if part_move.on() and part_move.why(p) != "":
		return part_move.why(p)
	if part_move.on() and not _fits(p, sz):   # right-click puts it back here, it removes nothing
		var on: Variant = _blockers(p, sz)
		return "X  off the building area" if on == null else "X  %s is in the way" % _stands(on[0])
	if not _fits(p, sz):
		var b = _blockers(p, sz)
		if b == null:
			return "X  off the building area"
		var stay: Array = b.filter(func(a): return not _swappable(a))
		if not stay.is_empty():   # all that has to go at once, and what need not (cold run of 29 Dec)
			var names := []
			for a in stay:
				if not _stands(a) in names:
					names.append(_stands(a) if names.is_empty() else _stands(a).replace("The ", "the "))
			var what: String = names[0] if names.size() == 1 else (" and ".join(PackedStringArray(names)) if names.size() == 2 else "%s, %s and %d more" % [names[0], names[1], names.size() - 2])
			var brain: Array = b.filter(func(a): return _swappable(a) and cells[a][0] in Defs.BRAINS)
			var one := stay.size() == 1
			return "X  %s %s in the way (right-click removes %s)%s" % [what, "is" if one else "are", "it" if one else "them",
				": the %s is swapped by itself" % _pname(cells[brain[0]][0]) if not brain.is_empty() else ""]
		return "X  %s and %s are in the way (right-click removes them)" % [_stands(b[0]), _stands(b[1]).replace("The ", "the ")]
	var ex := _exhaust_conflict(p, tool, f, rot, _swap_at(p, sz))
	if ex != "":
		return "X  " + ex
	return ""


## Rooms a ship needs once. Mirror still copies them (it always does one
## thing), but the first time the status line says so (vision, cold run 6).
const ONE_IS_ENOUGH := {"medbay": "medbay", "o2": "O2 generator", "cloak": "cloak"}
var _one_told := {}


func _place(p: Vector3i) -> void:
	if array_view.kit:
		array_view.kit_place(p)
		_ed_drag = 0   # one click, one array: dragging lays no row of them
		return
	var sz := DesignLib.footprint(tool, rot)
	var f := _way(p)
	var why := _why_not(p, sz, f)
	if why != "":
		_refused = p   # the plate beside it says why; not a second time below the grid
		_sfx("build_invalid")
		return
	_sfx("build_place")
	var s := seat if DesignLib.is_weapon(tool) else ""
	if tool == "cargo":
		s = _zone_for(p)
	var placed := 0
	var swapped := []
	var open_before := _skin_open_cells.duplicate()
	for k in _sym(p, sz, f):
		# Mirror copies obey the same rule: a refused copy is left out (the
		# card said so), it never swaps out a part of another kind.
		var gone = _swap_at(k[0], sz)
		if k[0] != p and (not _fits(k[0], sz) or _exhaust_conflict(k[0], tool, k[1], rot, gone) != ""):
			continue
		_put(k[0], [tool, s, k[1], rot, ghost_brush], gone)
		if gone != null:
			swapped.append(k[0])
		placed += 1
	_reskin()
	# A good click is never followed by a warning about the next one: the
	# card waits until the mouse moves (vision cold run 3).
	_card_hold = true
	_card_hold_at = _ed.get_local_mouse_position() if _ed else Vector2.ZERO
	_last_put = p
	if _side:
		_side.queue_redraw()
	var way_up := _ladder_line(p)
	if _once() and _twins(p, sz, f).size() > 1 and not _one_told.has(Defs.family(tool)):
		_one_told[Defs.family(tool)] = true
		way_up += " " + _no_double()
	var newly := _skin_open_cells.keys().filter(func(q): return not open_before.has(q)).size()
	if newly > 0 and tool != "hull" and tool != "armor":
		_say("%s %s%s.%s Skin opened into a corridor to reach it.%s" % ["Swapped in" if not swapped.is_empty() else "Placed", ("a ghost " if ghost_brush else ""), _pname(tool),
			(" Mirror copy too." if placed > 1 else ""), way_up])
	elif ghost_brush:
		_say("Planned %s%s as a ghost: your crew builds it in the field (R)." % [_pname(tool), " and its mirror copy" if placed == 2 else (" and %d copies" % (placed - 1) if placed > 1 else "")])
	elif tool != "hull" and tool != "armor":
		_say("%s %s%s on %s%s.%s" % ["Swapped in" if not swapped.is_empty() else "Placed", ("a ghost " if ghost_brush else ""), _pname(tool), DesignLib.deck_name(layer),
			(" and %d mirror cop%s" % [placed - 1, "y" if placed == 2 else "ies"]) if placed > 1 else "",
			(" Fired by: %s." % DesignLib.SEAT_NAMES.get(s, "").to_lower()) if DesignLib.is_weapon(tool) else ""] + way_up)
		if auto_skin and not _skin_told:
			_skin_told = true
			_say(_status.tooltip_text + " The grey armour around it is laid by itself (Skin, under More).")


## A room was taken out and nothing stands there yet: until the next part goes
## in, or a line is clicked, the warnings are only their titles. Ten sentences
## about a ship you are in the middle of changing read as if it were broken.
var _mid_swap := false
var _last_put = null   # where the last part went: it wins its slice in the side view


## How the crew gets to a room on another deck: the ladder lays itself, so the
## line says where it starts (first-timer run on two decks, 29 Dec).
func _ladder_line(p: Vector3i) -> String:
	if layer == 0 or not _owner.has(p) or not Doorways.walkable_type(tool):
		return ""
	for k: Vector4i in doors:
		if not Doorways.is_deck_hatch(k):
			continue
		var ab := Doorways.cells_of(k)
		for i in 2:
			if _owner.get(ab[i]) != _owner[p] or not _owner.has(ab[1 - i]):
				continue
			var from: String = cells[_owner[ab[1 - i]]][0]
			return " Its ladder comes %s from the %s." % ["up" if ab[1 - i].y < ab[i].y else "down", "corridor" if from == "hull" else _pname(from)]
	return ""


## Place one part, first taking out the part it swaps (gone: its anchor).
func _put(at: Vector3i, e: Array, gone = null) -> void:
	if gone != null and cells.has(gone):
		_do_op({"op": "remove", "at": gone})
	_do_op({"op": "place", "at": at, "e": e})


func _remove(p: Vector3i) -> void:
	if not _owner.has(p):
		return
	var a: Vector3i = _owner[p]
	var sz := DesignLib.footprint(cells[a][0], cells[a][3])
	_sfx("build_remove")
	var kind := str(cells[a][0])
	var skin: bool = _auto.has(a)
	_mid_swap = not skin and Defs.family(kind) != "hull"
	for k in _twins(a, sz, ""):
		# The copy goes with it, never another part that stands there: on the
		# Vanguard a pod bay taken out took the reactor along (29 Dec).
		if not cells.has(k[0]) or cells[k[0]][0] != kind or _auto.has(k[0]) != skin:
			continue
		# Taking away auto skin keeps the cell clear (suppress).
		_do_op({"op": "suppress" if _auto.has(k[0]) else "remove", "at": k[0]})
	_reskin()


## Does anything of the ship sit in this thruster's exhaust?
func _exhaust_blocked_any(a: Vector3i, e: Array) -> bool:
	for q in DesignLib.exhaust_cells(_entry(a, e)):
		if _owner.has(q) and _owner[q] != a:
			return true
	return false


## Exhaust cones in the 3D view: warm when clear, striped cold when blocked.
func _add_exhaust(node: Node3D, a: Vector3i, e: Array, sz: Vector3i, blocked: bool) -> void:
	for d in DesignLib.nozzles(_entry(a, e)):
		var dv := Vector3(d)
		var cone := Art.exhaust_cone(1.8, blocked)
		var half := absf(dv.x) * sz.x + absf(dv.y) * sz.y + absf(dv.z) * sz.z
		cone.position = dv * half * 0.5
		var up := Vector3.UP if absf(dv.y) < 0.9 else Vector3.FORWARD
		cone.basis = Basis.looking_at(-dv, up)
		node.add_child(cone)


## Build sounds, at most one every 60 ms so a drag does not machine-gun.
var _sfx_t := 0
func _sfx(name: String) -> void:
	if name == "build_invalid" and _hover_ok:
		_refuse.call_deferred(_hover)
	var now := Time.get_ticks_msec()
	if now - _sfx_t < 60:
		return
	_sfx_t = now
	Sfx.ui(name)


## Storage zone for a cargo cell placed at p: the zone of touching cargo on
## this deck (so painting grows one room), else a new one. _rect_zone wins
## during a Shift+drag fill, so a dragged rectangle is one room.
var _rect_zone := ""
func _zone_for(p: Vector3i) -> String:
	if _rect_zone != "":
		return _rect_zone
	for dv in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		var n: Vector3i = p + dv
		if cells.has(n) and cells[n][0] == "cargo" and str(cells[n][1]).begins_with("z"):
			return cells[n][1]
	return _new_zone()


func _new_zone() -> String:
	var used := {}
	for a in cells:
		if cells[a][0] == "cargo":
			used[cells[a][1]] = true
	for c in "abcdefghijklmnopqrsuvwxyz":
		if not used.has("z" + c):
			return "z" + c
	return "za"


## Shift+drag: fill (or clear) a rectangle on this deck, part by part.
func _fill_rect(a: Vector3i, b: Vector3i, add: bool) -> void:
	if add and _hand_empty:
		_no(EMPTY_HAND)
		return
	if add and array_view.kit:
		array_view.kit_place(a)
		_rebuild()
		return
	var lo := Vector3i(mini(a.x, b.x), layer, mini(a.z, b.z))
	var hi := Vector3i(maxi(a.x, b.x), layer, maxi(a.z, b.z))
	var sz := DesignLib.footprint(tool, rot)
	var keep_mirror := [mirror, mirror_fb]
	mirror = false
	mirror_fb = false
	if add and tool == "cargo" and (hi.x - lo.x < 1 or hi.z - lo.z < 1):
		_say("A storage room needs at least 2 x 2 cells: drag a bigger rectangle.")
		_sfx("build_invalid")
		mirror = keep_mirror[0]
		mirror_fb = keep_mirror[1]
		return
	_rect_zone = _new_zone() if add and tool == "cargo" else ""
	if add:
		var z := lo.z
		while z + sz.z - 1 <= hi.z:
			var x := lo.x
			while x + sz.x - 1 <= hi.x:
				var at := Vector3i(x, layer, z)
				var f := _way(at)
				if _fits(at, sz) and _exhaust_conflict(at, tool, f, rot, _swap_at(at, sz)) == "":
					_put(at, [tool, _rect_zone if tool == "cargo" else (seat if DesignLib.is_weapon(tool) else ""), f, rot, ghost_brush], _swap_at(at, sz))
				x += sz.x
			z += sz.z
	else:
		for x in range(lo.x, hi.x + 1):
			for z in range(lo.z, hi.z + 1):
				var c := Vector3i(x, layer, z)
				if _owner.has(c) and cells.has(_owner[c]):
					var at: Vector3i = _owner[c]
					_do_op({"op": "suppress" if _auto.has(at) else "remove", "at": at})
	_rect_zone = ""
	mirror = keep_mirror[0]
	mirror_fb = keep_mirror[1]
	_reskin()
	_rebuild()


## Ctrl+arrows: move the whole ship one cell (all decks).
func _shift_all(d: Vector3i) -> void:
	_snapshot()
	var moved := {}
	for p in cells:
		moved[p + d] = cells[p]
	cells = moved
	var au := {}
	for p in _auto:
		au[p + d] = true
	_auto = au
	_suppressed.clear()
	_rebuild_owner()
	_rebuild()


## Apply one edit locally and tell listeners (a yard sends it to the other
## editors of this design).
func _do_op(op: Dictionary) -> void:
	op["by"] = multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 1
	apply_op(op)
	op_applied.emit(op)


## Apply an edit, from this editor or from another player at the same yard.
## Auto skin is not an op: every editor lays it the same way from the parts.
func apply_op(op: Dictionary, remote := false) -> void:
	var at: Vector3i = op.get("at", Vector3i.ZERO)
	match str(op.op):
		"place":
			var e: Array = op.e
			var sz := DesignLib.footprint(e[0], e[3])
			_mid_swap = false
			_clear_auto_under(at, sz)
			cells[at] = e.duplicate()
			_auto.erase(at)
			for c in DesignLib.covered([e[0], at.x, at.y, at.z, "", "", e[3]]):
				_suppressed.erase(c)
		"remove":
			cells.erase(at)
		"door":
			var k: Vector4i = op.k
			if op.on:
				doors[k] = true
				_door_off.erase(k)
			else:
				doors.erase(k)
				_door_off[k] = true
		"suppress":
			_suppressed[at] = true
			_auto.erase(at)
			cells.erase(at)
		"paint":
			paint = op.paint.duplicate()
			_mats.clear()
		"name":
			design_name = str(op.name)
			if _name_edit and _name_edit.text != design_name:
				_name_edit.text = design_name
	_rebuild_owner()
	if str(op.op) == "door":
		_redoor()
	if remote:
		_reskin()
		_rebuild()


func _rebuild_owner() -> void:
	_lay = {}
	_rev += 1
	_owner.clear()
	for p in cells:
		for c in DesignLib.covered([cells[p][0], p.x, p.y, p.z, "", "", cells[p][3]]):
			_owner[c] = p


## Auto skin: lay armour around everything you build and fill enclosed gaps
## with corridor, on every deck, leaving thruster exhaust, pilot gun lines,
## big shield faces and turret sides open. Cells you clear stay clear;
## anything you place on the skin replaces it.
func _reskin() -> void:
	_reskin_cells()
	_redoor()


## {list, at, types, spots} for door work, cached until the cells change.
func _layout() -> Dictionary:
	if _lay.is_empty():
		var list := _entries()
		_lay = {"list": list, "at": DesignLib.owners(list), "types": list.map(func(e): return str(e[0])), "spots": Doorways.every_spot(list), "plan": FloorPlan.build(list)}
	return _lay


## Entries in design order for Doorways (same as _design() but cheap).
func _entries() -> Array:
	var list := []
	for p in cells:
		var e: Array = cells[p]
		list.append([e[0], p.x, p.y, p.z, e[1], e[2], e[3], e[4]])
	return list


## Drop doors whose spot no longer exists (a part moved) and, with auto
## doors on, add the fewest doors that let crew reach every room.
func _redoor() -> void:
	var lay := _layout()
	for k in doors.keys():
		if not Doorways.can_hold(lay.at, lay.types, k, lay.plan):
			doors.erase(k)
	if not auto_doors:
		return
	for k in Doorways.complete(lay.list, doors.keys(), _door_off.keys()):
		doors[k] = true


func _reskin_cells() -> void:
	# Skin off stops it following; the grey armour already there is part of
	# the design and stays, so the ship never looks broken (vision 2026-12-23).
	if not auto_skin:
		_rebuild_owner()
		return
	_gate_keep = {}
	for a in _auto.keys():
		cells.erase(a)
	_auto.clear()
	_rebuild_owner()
	var keep_open := {}
	var core := {}
	# Only what touches first counts: no skin further forward than the first
	# ram spike, or the skin beside it makes it a spike behind plates.
	var bow := -(1 << 20)
	for p in cells:
		if cells[p][0] == "ram" and not cells[p][4]:
			bow = p.z if bow < -(1 << 19) else mini(bow, p.z)
	# Ghosts are a plan: the skin wraps only what is built, and a planned
	# part neither closes nor opens it (vision 2026-12-23).
	var ghost_cells := {}
	for p in cells:
		var e: Array = cells[p]
		if e[4]:
			for c in DesignLib.covered([e[0], p.x, p.y, p.z, "", "", e[3]]):
				ghost_cells[c] = true
			continue
		var fam := Defs.family(e[0])
		for c in DesignLib.covered([e[0], p.x, p.y, p.z, "", "", e[3]]):
			if not e[0] in ["armor", "spikes"]:   # no grey skin over plates: it would take the ram for them
				core[c] = true
			if DesignLib.is_weapon(e[0]) and e[1] == "helm" or e[0] == "ram":   # a spike counts only when it touches first
				for k in range(1, 40):
					keep_open[c + Vector3i(0, 0, -k)] = true
			elif DesignLib.is_weapon(e[0]):
				for dv in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
					keep_open[c + dv] = true
		if DesignLib.works_ahead(e[0]):
			for q in DesignLib.ahead_cells(_entry(p, e)):
				keep_open[q] = true
		if fam == "thruster" or fam == "booster":
			for q in DesignLib.exhaust_ray([e[0], p.x, p.y, p.z, e[1], e[2], e[3]], 12):
				keep_open[q] = true
		if Defs.MODULES[e[0]].get("outside", false):
			var out := Vector3i(DesignLib.arc_dir_of([e[0], p.x, p.y, p.z, e[1], e[2], e[3], e[4]]).round())
			for c in DesignLib.covered([e[0], p.x, p.y, p.z, "", "", e[3]]):
				for k in range(1, 4):
					keep_open[c + out * k] = true
	for p in cells:
		if DroneGate.needs(cells[p][0]) and not cells[p][4]:
			for q in DroneGate.lane(_gate_at(p)):
				_gate_keep[q] = true
		if DesignLib.works_ahead(cells[p][0]) and not cells[p][4]:   # nor may a corridor grow there
			for q in DesignLib.ahead_cells(_entry(p, cells[p])):
				_gate_keep[q] = true
		if cells[p][0] == "spikes" and not cells[p][4]:
			for q in DroneGate.lane(_gate_at(p), 1):
				keep_open[q] = true
	keep_open.merge(_gate_keep)
	var add := {}
	# Per deck: which empty cells are open space (flood from outside the
	# ship's box). Armour rings only the outside; a gap inside the hull
	# (a part removed from the middle) becomes corridor, never armour that
	# would box in its neighbours (QA builder-learn #3/#4).
	var decks := {}
	for c in core:
		decks[c.y] = true
	var outside := {}
	for y in decks:
		var lo := Vector2i(1 << 20, 1 << 20)
		var hi := -lo
		for c in _owner:
			if c.y == y:
				lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.z))
				hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.z))
		lo -= Vector2i.ONE * 2
		hi += Vector2i.ONE * 2
		var todo := [Vector3i(lo.x, y, lo.y)]
		outside[todo[0]] = true
		while not todo.is_empty():
			var q: Vector3i = todo.pop_back()
			for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
				var n: Vector3i = q + d
				if n.x < lo.x or n.z < lo.y or n.x > hi.x or n.z > hi.y or outside.has(n) or (_owner.has(n) and not ghost_cells.has(n)):
					continue
				outside[n] = true
				todo.append(n)
		for x in range(lo.x + 1, hi.x):
			for z in range(lo.y + 1, hi.y):
				var c3 := Vector3i(x, y, z)
				if not outside.has(c3) and not _owner.has(c3) and not keep_open.has(c3) and not _suppressed.has(c3):
					add[c3] = "hull"
	# Armour ring around every built cell, deck by deck, on the outside.
	for c in core:
		for dv in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
			var q: Vector3i = c + dv
			if outside.has(q) and not _owner.has(q) and not keep_open.has(q) and not _suppressed.has(q) and _in_bounds(q) and q.z >= bow:
				add[q] = "armor"
	for q in add:
		cells[q] = [add[q], "", "", 0, false]
		_auto[q] = true
	_rebuild_owner()
	_open_skin()


var _bx_bay := {}                 # the held drone bay, tried where the mouse is
var _bay_key := ""
var _bay_val := {}


## The drone bay you point at or hold over a spot that takes it: {kind,
## reach, list}, {} when there is none.
func _bay_reach() -> Dictionary:
	if door_mode or not _hover_ok or _on_badge >= 0:
		return {}
	if _owner.has(_hover):
		var a: Vector3i = _owner[_hover]
		var e: Array = cells[a]
		if DroneReach.kind(e[0]) != "" and not e[4]:
			var k := "%s|%d|%d" % [a, _rev, doors.hash()]
			if k != _bay_key:
				_bay_key = k
				_bay_val = {"kind": DroneReach.kind(e[0]), "reach": DroneReach.of(_built(), doors.keys(), DesignLib.covered(_entry(a, e))), "list": _built()}
			return _bay_val
	var sz := DesignLib.footprint(tool, rot)
	if _hand_empty or ghost_brush or DroneReach.kind(tool) == "" or _why_not(_hover, sz, "") != "" or not _joins(_hover, sz):
		return {}
	return _bx_bay if _boxed_after(_hover, sz, "") == "" else {}


var _bx_twins := []               # and of its mirror copies
var _bx_gate = null               # the same for a bay whose drone flies outside: DroneGate.of


## Before the click: would the held part, or a mirror copy of it, never work
## there? {} or DesignLib.useless. The skin's own cells give way before it.
func _useless_after(p: Vector3i, sz: Vector3i, f: String) -> Dictionary:
	if ghost_brush or not (DesignLib.works_ahead(tool) or Defs.MODULES[tool].get("cloak", false) or Defs.MODULES[tool].has("jump") or Defs.MODULES[tool].get("spiked", false) or tool == Warhead.LAUNCHER):
		return {}
	var k := "%s|%s|%s|%d|%d" % [p, tool, f, rot, _rev]
	if k == _ul_key:
		return _ul_val
	_ul_key = k
	_ul_val = {}
	var gone := {}
	var add := []
	for s in _sym(p, sz, f):
		if s[0] != p and not _fits(s[0], sz):
			continue
		var was = _swap_at(s[0], sz)
		if was != null:
			gone[was] = true
		add.append([tool, s[0].x, s[0].y, s[0].z, "", s[1], rot, false])
	if Defs.MODULES[tool].has("jump"):
		var all := add.duplicate()
		for a in cells:
			if not gone.has(a) and not cells[a][4]:
				all.append(_entry(a, cells[a]))
		var weak := DesignLib.weak_drive(all)
		if weak != Vector2i.ZERO:
			_ul_val = {"kind": "jump_weak", "tag": "JUMP DRIVE TOO SMALL", "text": DesignLib.weak_say(weak)}
		return _ul_val
	var list := add.duplicate()
	var open := {}
	for e in add:
		for q in DesignLib.ahead_cells(e) if DesignLib.works_ahead(tool) else []:
			open[q] = true
	for a in cells:
		if not gone.has(a) and not (_auto.has(a) and (open.has(a) or not DesignLib.works_ahead(tool))) and not cells[a][4]:
			list.append(_entry(a, cells[a]))
	var at := {}
	for i in list.size():
		for q in DesignLib.covered(list[i]):
			if not at.has(q):
				at[q] = i
	var cls := DesignLib.class_of(list)
	for i in add.size():
		var own: Dictionary = DesignLib.useless(add[i], at, cls, func(q): return DesignLib._plain(list[at[q]][0]))
		if not own.is_empty():
			_ul_val = own
			if i > 0:
				_ul_val.text = "The mirror copy: " + own.text
			break
	return _ul_val


var _ul_key := ""
var _ul_val := {}


## The guard or fighting bay you point at or hold over a spot that takes it:
## {type, gate}, {} when there is none.
func _bay_gate() -> Dictionary:
	if door_mode or not _hover_ok or _on_badge >= 0:
		return {}
	if _owner.has(_hover):
		var a: Vector3i = _owner[_hover]
		if DroneGate.needs(cells[a][0]) and not cells[a][4]:
			return {"type": cells[a][0], "gate": _gate_at(a)}
	var sz := DesignLib.footprint(tool, rot)
	if _hand_empty or ghost_brush or not DroneGate.needs(tool) or _why_not(_hover, sz, "") != "" or not _joins(_hover, sz):
		return {}
	return {"type": tool, "gate": _bx_gate, "twins": _bx_twins} if _boxed_after(_hover, sz, "") == "" and _bx_gate != null else {}


var _drew_disc := Rect2()   # the discs drawn this time: the card beside the mouse keeps off them


## Where the saw's disc turns while the arm is in your hand, at its true size.
func _draw_saw_disc(ed: Control, a: Vector3i) -> void:
	var mid := _cell_rect(a + Vector3i.FORWARD * Saws.REACH).get_center()
	var r: float = SawArt.R / DesignLib.CELL_M * _ed_cs
	var box := Rect2(mid - Vector2(r, r), Vector2(r, r) * 2.0)
	_drew_disc = box if _drew_disc.size == Vector2.ZERO else _drew_disc.merge(box)
	for k in 24:
		var a0 := TAU * k / 24.0
		var tooth := PackedVector2Array([mid + Vector2.from_angle(a0) * r * 0.86, mid + Vector2.from_angle(a0 + 0.13) * r, mid + Vector2.from_angle(a0 + TAU / 24.0) * r * 0.86])
		ed.draw_polyline(tooth, Color(0.02, 0.03, 0.05, 0.9), 5.0)
		ed.draw_polyline(tooth, DroneReach.COL, 2.0)
	ed.draw_circle(mid, r * 0.86, Color(DroneReach.COL, 0.12))


func _gate_at(a: Vector3i) -> Dictionary:
	return DroneGate.of(DesignLib.covered(_entry(a, cells[a])), func(q): return _owner.has(q) and not cells[_owner[q]][4])


var _cp_list := []   # the ship _cp_after counted


## Command Points after this click, mirror copies counted: (needs, gives) when
## the crew would be too small for it, else zero.
func _cp_after(p: Vector3i, sz: Vector3i, f: String) -> Vector2i:
	if ghost_brush or not Defs.MODULES[tool].has("cp"):
		return Vector2i.ZERO
	var gone := {}
	var add := []
	for k in _sym(p, sz, f):
		var was = _swap_at(k[0], sz)
		if k[0] != p and (not _fits(k[0], sz) or _exhaust_conflict(k[0], tool, k[1], rot, was) != ""):
			continue
		if add.any(func(e): return DesignLib.covered(e).any(func(q): return q in DesignLib.covered([tool, k[0].x, k[0].y, k[0].z, "", k[1], rot]))):
			continue   # the copy takes the first one's place
		if was != null:
			gone[was] = true
		add.append([tool, k[0].x, k[0].y, k[0].z, seat if DesignLib.is_weapon(tool) else "", k[1], rot, false])
	for a in cells:
		if not gone.has(a):
			add.append(_entry(a, cells[a]))
	_cp_list = add
	var cp := DesignLib.cp_of(add)
	return cp if cp.x > cp.y else Vector2i.ZERO


## Places the held part (and its mirror copies) for real, as a click would, and
## lays the skin. Returns what _put_back needs to undo it without a trace.
func _try_place(p: Vector3i, sz: Vector3i, f: String) -> Array:
	var keep := [cells.duplicate(true), _auto.duplicate(), _suppressed.duplicate(), _skin_opened, _skin_open_cells.duplicate(), _rev, _gate_keep]
	var gone = _swap_at(p, sz)
	if gone != null:
		cells.erase(gone)
	_rebuild_owner()
	var st := seat if DesignLib.is_weapon(tool) else ""
	for sk in _sym(p, sz, f):   # the mirror copies go in too, as a click would
		if sk[0] != p and (not _fits(sk[0], sz) or _exhaust_conflict(sk[0], tool, sk[1], rot, _swap_at(sk[0], sz)) != ""):
			continue
		var g2 = _swap_at(sk[0], sz)
		if g2 != null:
			cells.erase(g2)
		_rebuild_owner()
		_clear_auto_under(sk[0], sz)
		cells[sk[0]] = [tool, st, sk[1], rot, false]
		_rebuild_owner()
	_reskin_cells()
	_af_key = "%s|%s|%s|%s|%d|%d" % [p, tool, f, seat, rot, keep[5]]
	_af_list = _entries()
	return keep


func _put_back(keep: Array) -> void:
	cells = keep[0]
	_auto = keep[1]
	_suppressed = keep[2]
	_skin_opened = keep[3]
	_skin_open_cells = keep[4]
	_gate_keep = keep[6]
	_rebuild_owner()
	_rev = keep[5]   # nothing really changed: caches stay valid


var _ln_rev := -1
var _ln_val := {}


## Before the click: would the held part stand in the line of fire of one of
## our guns? A swap changes nothing about that.
func _in_line(p: Vector3i, sz: Vector3i) -> bool:
	if ghost_brush or _swap_at(p, sz) != null:
		return false
	if _ln_rev != _rev:
		_ln_rev = _rev
		_ln_val = _lanes()
	return DesignLib.covered([tool, p.x, p.y, p.z, "", "", rot]).any(func(q): return _ln_val.has(q))


var _af_key := ""
var _af_list := []       # the ship as it would be after the click
var _af_said := ["", []]  # key -> the lines made from it


## What this click would do to the ship's numbers, in up to two short lines
## (GunSum.change). Empty for a plan, or when nothing worth a word moves.
func _change_after(p: Vector3i, sz: Vector3i, f: String) -> Array:
	if ghost_brush or _owner.is_empty():
		return []
	var k := "%s|%s|%s|%s|%d|%d" % [p, tool, f, seat, rot, _rev]
	if _af_said[0] == k:
		return _af_said[1]
	if _af_key != k:
		_put_back(_try_place(p, sz, f))
	var now := {"cells": part_move.before if part_move.on() else _entries()}
	_af_said = [k, GunSum.change(_sums(now), _sums({"cells": _af_list})).filter(func(s): return s != "")]
	return _af_said[1]


## The numbers of a design as it would fly.
func _sums(d: Dictionary) -> Dictionary:
	var fl := DesignLib.flying(d)
	return {"st": DesignLib.stats(fl), "guns": GunSum.of(fl.cells)}


var _bx_key := ""
var _bx_val := ""


## Before the click (vision 2026-12-19 (a)): would this part end up where
## no crew can walk (hand-placed armour, a dead end)? The auto skin opens by
## itself, so only what it cannot fix warns. "" when fine. Cached per spot.
func _boxed_after(p: Vector3i, sz: Vector3i, f: String) -> String:
	if ghost_brush or not Doorways.walkable_type(tool) or Defs.family(tool) == "armor" or tool in DesignLib.NO_WAY or _owner.is_empty():
		return ""
	var k := "%s|%s|%s|%d|%d" % [p, tool, f, rot, _rev]
	if k == _bx_key:
		return _bx_val
	_bx_key = k
	_bx_val = ""
	var mine := {}
	for q in DesignLib.covered([tool, p.x, p.y, p.z, "", f, rot]):
		mine[q] = true
	# Try it for real on a copy: place, lay the skin (which opens what it
	# can), see if crew can walk to it; then put everything back.
	var keep := _try_place(p, sz, f)
	var list := _skin_list()
	# One cell off the middle the mirror copy takes the first one's place.
	var sits := p
	for sk in _sym(p, sz, f):
		if not cells.has(p) and cells.has(sk[0]) and cells[sk[0]][0] == tool:
			sits = sk[0]
			mine = {}
			for q in DesignLib.covered([tool, sits.x, sits.y, sits.z, "", sk[1], rot]):
				mine[q] = true
	var me: int = list[1].find(sits)
	var sealed: Array = Doorways.unreachable(list[0], Doorways.every_spot(list[0]))
	var boxed := me >= 0 and me in sealed
	_bx_bay = {}
	_bx_gate = null
	_bx_twins = []
	if DroneGate.needs(tool) and cells.has(sits):
		_bx_gate = _gate_at(sits)
		for sk in _sym(p, sz, f):
			if sk[0] != sits and cells.has(sk[0]) and cells[sk[0]][0] == tool:
				_bx_twins.append(_gate_at(sk[0]))
	if DroneReach.kind(tool) != "" and me >= 0:
		var ways: Array = Doorways.complete(list[0], doors.keys(), _door_off.keys()) if auto_doors else doors.keys()
		_bx_bay = {"kind": DroneReach.kind(tool), "reach": DroneReach.of(list[0], ways, mine.keys()), "list": list[0]}
	var by_hand := false
	if boxed:
		for q in mine:
			for dv in _FLAT4:
				var n: Vector3i = q + dv
				if _owner.has(n) and not _auto.has(_owner[n]) and Defs.family(cells[_owner[n]][0]) == "armor":
					by_hand = true
	_put_back(keep)
	if boxed:
		_bx_val = ("Your armour walls it off: crew can't get through armour." if by_hand else "No door can join it to a room or corridor here.")
	return _bx_val


## THE SKIN NEVER BOXES IN (vision 2026-12-19, cold run 1): an auto-skin
## cell between a room or system and the walkable ship turns corridor in the
## same step. Hand-placed armour stays armour (that keeps BOXED IN + Fix).
var dig_all := false    # dev: the old way, every corridor tried (--draw-together-test compares)
var _dig_depth := 3     # how far _open_skin digs a corridor (FitSpots looks nearer)
var _skin_opened := 0   # skin cells opened into corridor by the last reskin
var _skin_open_cells := {}
var _gun_lanes := {}    # cells in front of the guns: a corridor goes there only if there is no other way
var _gate_keep := {}    # cells in front of a drone bay's way out: never skin, never corridor


func _open_skin() -> void:
	_gun_lanes = _lanes()
	_skin_opened = 0
	_skin_open_cells = {}
	if _auto.is_empty():
		return
	var tried := {}
	for round in 16:
		var list := _skin_list()
		var walked := {}
		var sealed: Array = Doorways.unreachable(list[0], Doorways.every_spot(list[0]), walked)
		var target := -1
		for i in sealed:
			var fam := Defs.family(list[0][i][0])
			if fam != "hull" and fam != "armor" and not list[0][i][0] in DesignLib.NO_WAY and not tried.has(list[1][i]):
				target = i
				break
		if target < 0:
			return
		var anchor: Vector3i = list[1][target]
		tried[anchor] = true
		# Shortest walk first: corridors of 1, then 2, then 3 skin or gap
		# cells from the part toward the ship; keep the first that joins.
		var mine := {}
		for q in DesignLib.covered(list[0][target]):
			mine[q] = true
		var done := false
		for clear in [true, false]:   # first past the guns, then anywhere
			if done or (not clear and _gun_lanes.is_empty()):
				break
			var paths := []
			var seen := {}
			for q in mine:
				for dv in _FLAT4:
					var n: Vector3i = q + dv
					if not mine.has(n) and _skin_free(n, clear) and not seen.has(n):
						seen[n] = true
						paths.append([n])
			var depth := 1
			while not paths.is_empty() and depth <= _dig_depth and not done:
				var next := []
				for path in paths:
					# Only a corridor that touches where people already walk can
					# join: trying the others cost 1.4 s a click on a ship with a
					# room nobody can reach (29 Dec).
					if (dig_all or path.any(func(c): return Doorways.SIX.any(func(dv): return walked.has(c + dv)))) and _try_corridor(path, anchor):
						done = true
						break
					if depth < _dig_depth:
						var last: Vector3i = path[-1]
						for dv in _FLAT4:
							var n2: Vector3i = last + dv
							if not mine.has(n2) and _skin_free(n2, clear) and not seen.has(n2):
								seen[n2] = true
								next.append(path + [n2])
				paths = next.slice(0, 40)
				depth += 1


const _FLAT4 := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]


## A cell the skin may open: auto skin armour, or an open gap next to the
## ship (never exhaust lanes or a hand-placed part).
func _skin_free(c: Vector3i, clear := false) -> bool:
	if not _in_bounds(c) or _gate_keep.has(c) or (clear and _gun_lanes.has(c)):
		return false
	if _owner.has(c):
		var a: Vector3i = _owner[c]
		return _auto.has(a) and cells.has(a) and cells[a][0] == "armor"
	for a in cells:
		var e: Array = cells[a]
		if DesignLib.has_nozzle(e[0]) and a.y == c.y:
			if c in DesignLib.exhaust_cells(_entry(a, e)):
				return false
	return false if _suppressed.has(c) else true


## The cells the guns shoot over, on their own deck.
func _lanes() -> Dictionary:
	var out := {}
	for a in cells:
		var e: Array = cells[a]
		if not DesignLib.is_weapon(e[0]) or DesignLib.gun_arc_deg(e[0]) >= 180.0 and e[1] != "helm":
			continue
		var way := Vector3i(DesignLib.gun_dir_of(_entry(a, e)).round())
		for q in DesignLib.covered(_entry(a, e)):
			for k in range(1, 13):
				out[q + way * k] = true
	return out


## Lay the path as auto corridor; keep it if the part at anchor is reachable
## then, else put the cells back. True when kept.
func _try_corridor(path: Array, anchor: Vector3i) -> bool:
	var was := {}
	for c in path:
		was[c] = cells.get(c)
		cells[c] = ["hull", "", "", 0, false]
		_auto[c] = true
	_rebuild_owner()
	var list := _skin_list()
	var idx: int = list[1].find(anchor)
	var sealed: Array = Doorways.unreachable(list[0], Doorways.every_spot(list[0]))
	if idx >= 0 and not (idx in sealed):
		for c in path:
			_skin_open_cells[c] = true
			_skin_opened += 1
		return true
	for c in path:
		if was[c] == null:
			cells.erase(c)
			_auto.erase(c)
		else:
			cells[c] = was[c]
	_rebuild_owner()
	return false


## [entries, anchors] of the ship, in a fixed order.
func _skin_list() -> Array:
	var keys := cells.keys()
	keys.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and (a.z < b.z or (a.z == b.z and a.x < b.x))))
	keys = keys.filter(func(p): return not cells[p][4])   # built parts only
	var list := []
	for p in keys:
		var e: Array = cells[p]
		list.append([e[0], p.x, p.y, p.z, e[1], e[2], e[3], e[4]])
	return [list, keys]

## On load: armour that hugs a built part counts as skin, so the auto skin
## follows when you move things around.
func _adopt_skin() -> void:
	_auto.clear()
	_suppressed.clear()
	for p in cells:
		if cells[p][0] != "armor" or cells[p][4]:
			continue
		for dv in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
			var o = _owner.get(p + dv)
			if o != null and cells[o][0] != "armor" and not cells[o][4]:
				_auto[p] = true
				break
	# The design's own skin stands: ring cells it leaves open (weak sides,
	# gun lanes) count as cleared by hand, and adopted armour the auto skin
	# would not grow stays as plain armour. So dropping one part regrows
	# skin only where that part was, not round the whole ship (QA #4).
	var before := cells.duplicate(true)
	var was_auto := _auto.duplicate()
	var on := auto_skin
	auto_skin = true   # find the open cells even while Skin is off
	_reskin_cells()
	auto_skin = on
	for p in _auto.keys():
		if not before.has(p):
			cells.erase(p)
			_auto.erase(p)
			_suppressed[p] = true
	for p in was_auto:
		if not cells.has(p) or cells[p] != before[p]:
			cells[p] = before[p]
			_auto.erase(p)
	_rebuild_owner()


func _paint_at(p: Vector3i, add: bool) -> void:
	if p == _last_painted:
		return
	_last_painted = p
	if add and _hand_empty:
		_no(EMPTY_HAND)
		return
	if add:
		var f := _way(p)
		if cells.has(p) and cells[p][0] == tool and (cells[p][1] == (seat if DesignLib.is_weapon(tool) else "")) and cells[p][2] == f and cells[p][3] == rot and cells[p][4] == ghost_brush and not _auto.has(p):
			return
		_place(p)
		if _first_steps_left() > 0 or (_guide != null and _guide.active()):   # placed in Build School counts too
			_set_fs(true, _placed_by_hand + 1)
	else:
		if not _owner.has(p):
			return
		_remove(p)
	_rebuild()


func _unhandled_input(event: InputEvent) -> void:
	_ed_dirty = true
	if in_match and event is InputEventKey:
		get_viewport().set_input_as_handled()   # no key reaches the ship
		if event.pressed and not event.echo and event.keycode == KEY_F10:
			in_match.close()
			return
	if is_instance_valid(_glance):
		return   # BUILDING AT A GLANCE is open: it takes the keys
	if event is InputEventKey:
		if event.keycode == KEY_SPACE:
			_space = event.pressed
		if event.pressed and not event.echo:
			_key(event)


## The room you point at in the plan lights up on the ship in the picture.
func _show_pointed() -> void:
	if _point_box == null:
		_point_box = MeshInstance3D.new()
		_point_box.mesh = BoxMesh.new()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.no_depth_test = true
		m.albedo_color = Color(1, 1, 1, 0.42)
		_point_box.material_override = m
		_vp3d.add_child(_point_box)
	var on: bool = _whole() and _hand_empty and _hover_ok and _owner.has(_hover) and not _auto.has(_owner[_hover])
	_point_box.visible = on
	if on:
		var a: Vector3i = _owner[_hover]
		var sz := DesignLib.footprint(cells[a][0], cells[a][3])
		(_point_box.mesh as BoxMesh).size = Vector3(sz) + Vector3.ONE * 0.08
		_point_box.position = _center(a, sz)


func _set_whole(on: bool) -> void:
	show_all = on
	_rebuild()
	_say("Look inside off (H): the 3D picture shows the finished ship." if on else "Look inside on (H): the 3D picture is cut open at your deck.")


## 3D preview: drag orbits, wheel zooms.
func _preview_input(event: InputEvent) -> void:
	_ed_dirty = true
	if build3d:
		_build3d_input(event)
		return
	if event is InputEventMouseButton:
		_turning = false
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			_orbit_down = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam_goal_dist *= 0.88
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam_goal_dist *= 1.13
		_place_camera()
	elif event is InputEventMouseMotion and _orbit_down:
		_cam_yaw -= event.relative.x * 0.01
		_cam_pitch += event.relative.y * 0.01
		_place_camera()


# --- Prototype B: build in 3D on the deck slice --------------------------------------

func _set_build3d(on: bool) -> void:
	if on and view_axis != 0:
		_set_view(0)   # 3D builds on a deck
	build3d = on
	if on:
		_vp3d_box.reparent(_ui)
		_ui.move_child(_vp3d_box, 1)
		_vp3d_box.set_anchors_preset(Control.PRESET_FULL_RECT)
		_vp3d_box.offset_left = _ed.offset_left
		_vp3d_box.offset_right = _ed.offset_right
		_vp3d_box.offset_top = _ed.offset_top
		_vp3d_box.offset_bottom = _ed.offset_bottom
		_vp3d_box.custom_minimum_size = Vector2.ZERO
		_vp3d_box.tooltip_text = ""
		_ed.visible = false
		_cam_yaw = 0.6
		_cam_pitch = 0.72   # from above, whatever view came before
		_place_camera()
		_say("3D build on (B): click the glowing deck to place, right-click removes. Drag turns the view, E / Q change deck.")
	else:
		_vp3d_box.reparent(_pin_box)
		_pin_box.move_child(_vp3d_box, 0)
		_vp3d_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_vp3d_box.custom_minimum_size = Vector2(360, 250)
		_vp3d_box.tooltip_text = "Live 3D preview. Drag to turn, wheel to zoom, H looks inside or closes the ship."
		_ed.visible = true
		_say("3D build off (B): back to the deck grid.")
	_hover_ok = false
	_rebuild()
	_update_preview()


## The cell under the mouse on the deck you edit: the ray from the camera
## meets the deck slice at the middle of its cells' height.
func _hover_3d(pos: Vector2) -> void:
	_hover_ok = false
	_hover_hit = null
	var o := _camera.project_ray_origin(pos)
	var d := _camera.project_ray_normal(pos)
	if attach3d:
		var hit := _ray_cells(o, d)
		if not hit.is_empty():
			_hover_hit = hit[0]
			var p: Vector3i = hit[0] + hit[1]
			if _in_bounds(p):
				_hover = p
				_hover_ok = true
				_update_preview()
				return
	if absf(d.y) > 0.0001:
		var t := (float(layer) - o.y) / d.y
		if t > 0.0:
			var h := o + d * t
			var p := Vector3i(roundi(h.x), layer, roundi(h.z))
			if _in_bounds(p):
				_hover = p
				_hover_ok = true
	_update_preview()


## Walk a ray through the cell grid (cells centred on integers) and return
## [first occupied cell, normal of the face it came in through], or [].
func _ray_cells(o: Vector3, d: Vector3) -> Array:
	var q := o + Vector3.ONE * 0.5
	var c := Vector3i(floori(q.x), floori(q.y), floori(q.z))
	var step := Vector3i(signi(int(signf(d.x))), signi(int(signf(d.y))), signi(int(signf(d.z))))
	var t_max := Vector3.ZERO
	var t_delta := Vector3.ZERO
	for k in 3:
		if absf(d[k]) < 1e-6:
			t_max[k] = INF
			t_delta[k] = INF
		else:
			var edge := float(c[k] + (1 if step[k] > 0 else 0))
			t_max[k] = (edge - q[k]) / d[k]
			t_delta[k] = absf(1.0 / d[k])
	var normal := Vector3i.ZERO
	for i in 600:
		if _owner.has(c) and i > 0:
			return [c, normal]
		var k := 0
		if t_max.y < t_max[k]:
			k = 1
		if t_max.z < t_max[k]:
			k = 2
		c[k] += step[k]
		t_max[k] += t_delta[k]
		normal = Vector3i.ZERO
		normal[k] = -step[k]
	return []


func _build3d_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var b: int = event.button_index
		if event.pressed and b == MOUSE_BUTTON_WHEEL_UP:
			if event.shift_pressed:
				_set_layer(layer + 1)
			else:
				_cam_goal_dist *= 0.88
		elif event.pressed and b == MOUSE_BUTTON_WHEEL_DOWN:
			if event.shift_pressed:
				_set_layer(layer - 1)
			else:
				_cam_goal_dist *= 1.13
		elif b in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if event.pressed:
				_p_down = event.position
				_p_btn = b
				_p_moved = 0.0
			elif b == _p_btn:
				# A click (no drag) builds; a drag only turned the view.
				if _p_moved < 6.0 and b != MOUSE_BUTTON_MIDDLE:
					_hover_3d(event.position)
					if _hover_ok:
						_snapshot()
						_last_painted = Vector3i(999, 999, 999)
						if b == MOUSE_BUTTON_LEFT:
							_paint_at(_hover, true)
						elif attach3d and _hover_hit != null:
							_paint_at(_hover_hit, false)
						elif _owner.has(_hover):
							_paint_at(_hover, false)
				_p_btn = 0
		_place_camera()
	elif event is InputEventMouseMotion:
		if _p_btn != 0:
			_p_moved += event.relative.length()
			if _p_moved >= 6.0:
				_cam_yaw -= event.relative.x * 0.01
				_cam_pitch += event.relative.y * 0.01
				_place_camera()
		_hover_3d(event.position)


# --- Prototype A: side view strip ---------------------------------------------------

## Decks shown in the side view: every used deck, one spare above and below,
## and the deck you edit.
func _deck_span() -> Vector2i:
	var lo := mini(layer, 0)
	var hi := maxi(layer, 0)
	for p in _owner:
		lo = mini(lo, p.y)
		hi = maxi(hi, p.y)
	return Vector2i(maxi(lo - 1, -MAX_BOUNDS.y), mini(hi + 1, MAX_BOUNDS.y))


## SIDE VIEW FOLD (vision 2026-12-19): while the ship has one deck the side
## strip is a one-line header and its height goes to the grid. It opens on a
## click, by itself once a second deck has a part or you go to another deck,
## and never folds again by itself until New or Load (a deck visit or a
## click keeps it open).
const SIDE_FOLD_H := 30.0
var _side_open := false


func _side_folded() -> bool:
	if _side_open or layer != 0 or (_guide != null and _guide.active()):
		return false
	for p in _owner:
		if p.y != 0 and not _auto.has(_owner[p]):
			_side_open = true   # a second deck has a part: stays open
			return false
	return true


func _side_geom() -> Dictionary:
	var span := _deck_span()
	var z0 := -4
	var z1 := 4
	for p in _owner:
		z0 = mini(z0, p.z)
		z1 = maxi(z1, p.z)
	var rows := span.y - span.x + 1
	var left := 176.0
	var cw := clampf((_side.size.x - left - 12.0) / float(z1 - z0 + 1), 4.0, _side_row * 1.25)
	return {"lo": span.x, "hi": span.y, "z0": z0, "z1": z1, "cw": cw, "left": left, "top": 24.0, "rows": rows}


func _side_cells() -> Dictionary:
	var col_of := {}
	var at_mouse = _owner.get(_hover) if _hover_ok else null
	var placed = _owner.get(_last_put) if _last_put != null else null
	for p in _owner:
		var a: Vector3i = _owner[p]
		var t: String = cells[a][0]
		var k := Vector2i(p.y, p.z)
		var rank := 0 if t == "hull" else (1 if Defs.family(t) == "armor" else 2)
		if a == at_mouse:
			rank = 4   # the room you point at, then the one you just placed
		elif a == placed:
			rank = 3
		if not col_of.has(k) or col_of[k][0] < rank:
			col_of[k] = [rank, t, cells[a][4]]
	return col_of


func _draw_side() -> void:
	var sd := _side
	var g := _side_geom()
	if absf(sd.size.y - _side_height()) > 0.5:
		_relayout.call_deferred()
	var font := ThemeDB.fallback_font
	sd.draw_rect(Rect2(Vector2.ZERO, sd.size), Color(0.02, 0.03, 0.05, 0.97))
	sd.draw_rect(Rect2(Vector2.ZERO, sd.size), Color(0.45, 0.65, 1.0, 0.8), false, 2.0)
	if _side_folded():
		sd.draw_string(font, Vector2(10, 20), "SIDE VIEW", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.7, 0.85, 1.0, 1.0))
		sd.draw_string(font, Vector2(96, 20), "one deck so far  ·  E: build on the deck above  ·  click to open", HORIZONTAL_ALIGNMENT_LEFT, sd.size.x - 106.0, 13, Color(0.85, 0.9, 1.0, 0.8))
		return
	sd.draw_string(font, Vector2(10, 17), "SIDE VIEW  (click a deck)", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.7, 0.85, 1.0, 1.0))
	sd.draw_string(font, Vector2(g.left, 17), "< FRONT", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.95, 0.9, 0.5, 0.95))
	# What each (deck, column) holds, seen from the side: the most important part
	# wins; neighbours of one kind are one room with its sign.
	var col_of := _side_cells()
	for y in range(g.hi, g.lo - 1, -1):
		var ry: float = g.top + (g.hi - y) * _side_row
		var on := y == layer
		if on:
			var row := Rect2(4, ry, sd.size.x - 8, _side_row)
			sd.draw_rect(row, Color(OK_COLOR, 0.16))
			sd.draw_rect(row, Color(OK_COLOR, 1.0), false, 1.5)
		sd.draw_string(font, Vector2(10, ry + _side_row * 0.5 + 4.5), _deck_label(y), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 1.0 if on else 0.75))
		var z: int = g.z0
		while z <= g.z1:
			var it = col_of.get(Vector2i(y, z))
			var from := z
			z += 1
			if it == null:
				continue
			while col_of.has(Vector2i(y, z)) and col_of[Vector2i(y, z)] == it:
				z += 1
			var r := Rect2(g.left + (from - g.z0) * g.cw + 0.5, ry + 1.5, (z - from) * g.cw - 1.0, _side_row - 3.0)
			var c: Color = [Color(0.32, 0.38, 0.48), Color(0.58, 0.63, 0.7)][it[0]] if it[0] < 2 else _hue(it[1])
			if it[2]:
				sd.draw_rect(r, Color(c, 0.6), false, 1.0)
				continue
			sd.draw_rect(r, c.darkened(0.35 if on else 0.5) if it[0] < 2 else c.darkened(0.62 if on else 0.72))
			if it[0] < 2:
				continue
			sd.draw_rect(r, Color(c, 1.0 if on else 0.7), false, 1.0)
			var ic: Texture2D = RoomArt.tex("icon_" + RoomArt.icon_name(it[1]))
			var side := minf(r.size.y, r.size.x) - 1.0
			if ic and side >= 8.0:
				sd.draw_texture_rect(ic, Rect2(r.get_center() - Vector2(side, side) * 0.5, Vector2(side, side)), false, Color(c.lightened(0.35), 1.0 if on else 0.8))
	# The column under the cursor, so the side view and the grid line up.
	if _hover_ok and _hover.z >= g.z0 and _hover.z <= g.z1:
		var x: float = g.left + (_hover.z - g.z0 + 0.5) * g.cw
		sd.draw_line(Vector2(x, g.top - 2), Vector2(x, g.top + g.rows * _side_row), Color(1, 1, 1, 0.8), 1.5)
	if _shared_line():
		draw_along.draw_side(sd, _shared_line(), g, _side_row)
	sd.draw_string(font, Vector2(sd.size.x - 32.0, 17.0), "E/Q", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.75))


func _side_input(event: InputEvent) -> void:
	_ed_dirty = true
	if not (event is InputEventMouseButton and event.pressed):
		return
	var b: int = event.button_index
	if b == MOUSE_BUTTON_WHEEL_UP:
		_set_layer(layer + 1)
		return
	if b == MOUSE_BUTTON_WHEEL_DOWN:
		_set_layer(layer - 1)
		return
	if b != MOUSE_BUTTON_LEFT:
		return
	if _side_folded():
		_side_open = true
		_relayout()
		return
	var g := _side_geom()
	var pos: Vector2 = event.position
	var row := int(floor((pos.y - g.top) / _side_row))
	if row >= 0 and row < g.rows:
		_set_layer(g.hi - row)
		_say("Editing %s." % DesignLib.deck_name(layer))


func _key(event: InputEventKey) -> void:
	if _name_edit.has_focus():
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_ENTER:
			_name_edit.release_focus()
		return
	var k := event.keycode
	if part_move.on():   # a part hangs on the mouse: only another deck, or back
		if k == KEY_ESCAPE:
			part_move.back("Put back: nothing changed.")
		elif k in [KEY_Q, KEY_PAGEDOWN, KEY_E, KEY_PAGEUP]:
			_step_slice(-1 if k in [KEY_Q, KEY_PAGEDOWN] else 1)
			_update_hover(_ed.get_local_mouse_position())
		return
	if event.ctrl_pressed and k == KEY_Z:
		_do_undo()
	elif event.ctrl_pressed and k == KEY_Y:
		_do_redo()
	elif event.ctrl_pressed and k == KEY_S:
		_save()
	elif (k >= KEY_1 and k <= KEY_9) or k == KEY_0:
		var parts: Array = _cat_parts(_cat)
		var idx: int = 9 if k == KEY_0 else k - KEY_1
		if idx < parts.size():
			_set_fs(true, _placed_by_hand)
			_set_tool(parts[idx])
	elif event.physical_keycode == KEY_BRACKETLEFT:   # the two keys right of P, whatever is printed on them
		_open_tab((_cat - 1 + _categories().size()) % _categories().size())
	elif event.physical_keycode == KEY_BRACKETRIGHT:
		_open_tab((_cat + 1) % _categories().size())
	elif k == KEY_Q or k == KEY_PAGEDOWN:
		_step_slice(-1)
	elif k == KEY_E or k == KEY_PAGEUP:
		_step_slice(1)
	elif k == KEY_V:
		_set_view((view_axis + 1) % 3)
	elif k == KEY_X:
		_attach_box.button_pressed = not attach3d
	elif k == KEY_M:
		_mirror_box.button_pressed = not mirror
	elif k == KEY_N:
		_mirror_fb_box.button_pressed = not mirror_fb
	elif k == KEY_K:
		_auto_box.button_pressed = not auto_skin
	elif k == KEY_H:
		_all_box.button_pressed = show_all
	elif k == KEY_R:
		rot = 1 - rot
		var sz := DesignLib.footprint(tool, rot)
		_say("Turned: %s is now %d wide, %d long." % [_pname(tool), sz.x, sz.z])
		_update_hover(get_viewport().get_mouse_position())
	elif k == KEY_G:
		_ghost_box.button_pressed = not ghost_brush
	elif k == KEY_D:
		_door_box.button_pressed = not door_mode
	elif k == KEY_B:
		_b3_box.button_pressed = not build3d
	elif k == KEY_I:
		show_inside = not show_inside
		interior_view = show_inside
		_say("Inside view on: the deck you edit is cut open." if show_inside else "Inside view off: closed hull.")
		_rebuild()
	elif k == KEY_O:
		_auto_door_box.button_pressed = not auto_doors
	elif k == KEY_TAB:
		var i := DesignLib.SEAT_ORDER.find(seat)
		_set_seat(DesignLib.SEAT_ORDER[(i + (-1 if event.shift_pressed else 1) + 5) % 5])
	elif k == KEY_F:
		var fl: Array = DesignLib.facings_for(tool)
		if not fl.is_empty():
			_set_facing(fl[(fl.find(facing) + 1) % fl.size()])
	elif k == KEY_T:
		_test()
	elif k == KEY_F1:
		_open_glance()
	elif k == KEY_HOME:
		_focus()
	elif event.ctrl_pressed and k in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		_shift_all({KEY_LEFT: Vector3i(-1, 0, 0), KEY_RIGHT: Vector3i(1, 0, 0), KEY_UP: Vector3i(0, 0, -1), KEY_DOWN: Vector3i(0, 0, 1)}[k])
	elif k == KEY_LEFT:
		_cam_yaw += 0.15
	elif k == KEY_RIGHT:
		_cam_yaw -= 0.15
	elif k == KEY_UP:
		_cam_pitch += 0.1
	elif k == KEY_DOWN:
		_cam_pitch -= 0.1
	elif k == KEY_ESCAPE:
		_to_menu()
	_place_camera()


## The whole ship fills the picture, also while it grows, until you turn it yourself.
func _frame_ship() -> void:
	if not _whole() or not _turning or _owner.is_empty():
		return
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in _owner:
		lo = lo.min(Vector3(p) - Vector3.ONE * 0.5)
		hi = hi.max(Vector3(p) + Vector3.ONE * 0.5)
	var mid := (lo + hi) * 0.5
	var far := 0.0   # the cell farthest from the middle, seen from above: it swings by as the ship turns
	for p in _owner:
		far = maxf(far, Vector2(p.x - mid.x, p.z - mid.z).length() + 0.6)
	_ship_mid = mid.y
	_cam_goal_target = Vector3(mid.x, 0, mid.z)
	_cam_goal_dist = clampf(far * 1.68 + (hi.y - lo.y) * 0.5 + 1.6, 6.0, 220.0)


func _focus() -> void:
	var r := 3.0
	var c := Vector3.ZERO
	for p in _owner:
		r = maxf(r, Vector3(p).length())
	_cam_goal_target = c
	_cam_goal_dist = maxf(14.0, r * 2.6)
	_turning = true
	_frame_ship()
	_ed_fit()


## mouse is in the editor's own coordinates.
const EMPTY_HAND := "Empty hand: pick a part on the left or drag one of the ship."


func _update_hover(mouse: Vector2) -> void:
	_hover_ok = false
	if _ed and Rect2(Vector2.ZERO, _ed.size).has_point(mouse):
		var g := (mouse - _ed_origin()) / _ed_cs
		var p := _view_cell(g)
		if _in_bounds(p):
			p = part_move.anchor(p) if part_move.on() else _snap_swap(p)
			if _guide != null and _guide.active() and not door_mode and _ed_drag == 0:
				p = _guide.snap(p)
			_hover = p
			if p != _refused:
				_refused = Vector3i(999, 999, 999)
			_hover_ok = true
			if _hand_empty and not door_mode and not _owner.has(p) and _ed_drag == 0 and _status and _status.text != EMPTY_HAND:
				_say(EMPTY_HAND)   # under the grid: a plate here lay over the ship
			if _refused_at != null and _refused_at != p:
				_say("")   # it was about the cell you left
			_hover_door = _door_spot(p, g - Vector2(p.x, p.z)) if door_mode and view_axis == 0 else null
			_door_frac = g - Vector2(p.x, p.z)
			_door_v = _door_verdict(p, _door_frac) if door_mode and view_axis == 0 else {}
	_update_preview()


## Pointing at any cell of a part that the held one swaps with, size for size,
## means that part: nobody looks for its front corner first.
func _snap_swap(p: Vector3i) -> Vector3i:
	if door_mode or _hand_empty or array_view.kit or _ed_drag != 0 or not _owner.has(p):
		return p
	var a: Vector3i = _owner[p]
	if _auto.has(a) or not _swappable(a) or a.y != p.y:
		return p
	return a if DesignLib.footprint(cells[a][0], cells[a][3]) == DesignLib.footprint(tool, rot) else p


## Door mode: the edge nearest the cursor (or the cell middle = deck hatch
## up), if a door can stand there.
func _door_spot(p: Vector3i, frac: Vector2):
	var n := p + Vector3i(0, 1, 0)
	if absf(frac.x) > 0.22 or absf(frac.y) > 0.22:
		if absf(frac.x) >= absf(frac.y):
			n = p + Vector3i(1 if frac.x > 0 else -1, 0, 0)
		else:
			n = p + Vector3i(0, 0, 1 if frac.y > 0 else -1)
	var k := Doorways.key(p, n)
	var lay := _layout()
	if Doorways.can_hold(lay.at, lay.types, k, lay.plan):
		return k
	return null


var _door_v: Dictionary = {}   # door mode: the wall under the cursor, its verdict
var _door_frac := Vector2.ZERO


## Door mode, on opening and on each deck: how many walls take a door here
## (they are lit), where else they are, or in one line why none fits.
func _door_summary() -> String:
	if _guide != null and _guide.one_door() != null:
		return "DOORS: right-click the outlined door to take it out."
	var lay := _layout()
	var here := 0
	var hatch_here := 0
	var per_deck := {}
	for k: Vector4i in lay.spots:
		if doors.has(k):
			continue
		if Doorways.is_deck_hatch(k):
			if k.y == layer:
				hatch_here += 1
			continue
		per_deck[k.y] = int(per_deck.get(k.y, 0)) + 1
		if k.y == layer:
			here += 1
	if here > 0 or hatch_here > 0:
		# One status line (a second line would shift the grid under the cursor).
		var parts := []
		if here > 0:
			parts.append("%s lit yellow take%s a door" % [_count(here, "wall"), "s" if here == 1 else ""])
		if hatch_here > 0:
			parts.append("%s a ladder hatch" % _count(hatch_here, "cell"))
		return "DOORS: %s. Right-click removes." % ", ".join(parts)
	var other := -999
	for d in per_deck:
		if other == -999 or absi(d - layer) < absi(other - layer):
			other = d
	if other != -999:
		return "DOORS: none on this deck. %s has %d: %s." % [DesignLib.deck_name(other), per_deck[other], "Deck up (E)" if other > layer else "Deck down (Q)"]
	# None anywhere: say why in one line.
	var touching := 0
	for p: Vector3i in lay.at:
		if not Doorways.open_cell(lay.at, lay.types, p, lay.plan):
			continue
		for dv in [Vector3i(1, 0, 0), Vector3i(0, 0, 1)]:
			if Doorways.open_cell(lay.at, lay.types, p + dv, lay.plan):
				touching += 1
	if touching > 0:
		return "DOORS: none needed: every room already opens into the next."
	return "DOORS: none fit: no two rooms or corridors touch. Join them with corridor."


## Door mode: what the wall under the cursor can take, and if not, why, in
## plain words (vision cold run 3: the card never speaks building here, and
## a refused click says why). {hatch, ok, has, head, why}
func _door_verdict(p: Vector3i, frac: Vector2) -> Dictionary:
	var n := p + Vector3i(0, 1, 0)
	if absf(frac.x) > 0.22 or absf(frac.y) > 0.22:
		if absf(frac.x) >= absf(frac.y):
			n = p + Vector3i(1 if frac.x > 0 else -1, 0, 0)
		else:
			n = p + Vector3i(0, 0, 1 if frac.y > 0 else -1)
	var hatch := n.y != p.y
	var k := Doorways.key(p, n)
	var lay := _layout()
	var v := {"hatch": hatch, "ok": false, "has": doors.has(k), "head": "No ladder hatch here" if hatch else "No door here", "why": ""}
	# What stands on each side, in words ("" = room or corridor floor).
	var what := []
	for c in [p, n]:
		var w := ""
		var i: int = lay.at.get(c, -1)
		if i < 0:
			w = "open space"
		elif not Doorways.walkable_type(lay.types[i]):
			w = "armour"
		elif not lay.plan.is_empty() and not FloorPlan.cell_open(lay.plan, c):
			w = "the %s's machinery" % _pname(lay.types[i])
		what.append(w)
	if what[0] != "" or what[1] != "":
		var tail := " A ladder hatch joins two rooms on decks above each other." if hatch else " Doors join two rooms or corridors."
		if what[0] != "" and what[1] != "":
			v.why = "No room on either side: %s and %s." % [what[0], what[1]] if what[0] != what[1] else "No room on either side: %s." % what[0]
		elif hatch:
			v.why = ("Above this room: %s." % what[1]) if what[1] != "" else ("This cell is %s." % what[0])
		else:
			var here: String = _pname(lay.types[lay.at[p if what[0] == "" else n]])
			var w: String = what[1] if what[0] == "" else what[0]
			v.why = "%s across this %s wall." % [w[0].to_upper() + w.substr(1) + (" stands" if w.ends_with("machinery") else " lies"), here]
		v.why += tail
		return v
	if not lay.plan.is_empty() and not FloorPlan.edge_open(lay.plan, p, n):
		v.why = "Machinery stands against this wall: no room for a door."
		return v
	if Doorways.free_pass(lay.at, lay.types, p, n, lay.plan):
		v.head = "No door needed"
		v.why = "Same room, or two corridors: crew already walk through."
		return v
	v.ok = true
	var a: String = _pname(lay.types[lay.at[p]])
	var b: String = _pname(lay.types[lay.at[n]])
	if v.has:
		v.head = ("Ladder hatch here" if hatch else "Door here") + ": RIGHT-CLICK removes it"
		v.why = "Joins %s and %s." % [a, b] if a != b else "Joins two %s cells." % a
	else:
		v.head = "CLICK: ladder hatch up here" if hatch else "CLICK: door here"
		var cost := EconDefs.part_cost("door")
		v.why = ("Joins %s and %s." % [a, b] if a != b else "Joins two %s cells." % a) + " Costs %d Ferrite and %d Volatiles." % [cost.ferrite, cost.volatiles]
	if not hatch:
		v.why += " Boarders break it in %d s, LOCKED in %d s." % [floori(Defs.DOOR_HP / Defs.SABOTAGE_RATE), roundi(Defs.LOCK_BREAK)]
	return v


## A door and its mirror copies.
func _door_sym(k: Vector4i) -> Array:
	var ab := Doorways.cells_of(k)
	var out := [k]
	if mirror:
		out.append(Doorways.key(_mirror_of(ab[0]), _mirror_of(ab[1])))
	if mirror_fb:
		for q in out.duplicate():
			var qa := Doorways.cells_of(q)
			out.append(Doorways.key(_mirror_fb_of(qa[0]), _mirror_fb_of(qa[1])))
	var uniq := []
	for q in out:
		if not uniq.has(q):
			uniq.append(q)
	return uniq


func _toggle_door(on: bool) -> void:
	if _hover_door == null:
		return
	var lay := _layout()
	var changed := false
	for k in _door_sym(_hover_door):
		if Doorways.can_hold(lay.at, lay.types, k, lay.plan) and doors.has(k) != on:
			_do_op({"op": "door", "k": k, "on": on})
			changed = true
	if changed:
		_sfx("build_place" if on else "build_remove")
		var hatch := Doorways.is_deck_hatch(_hover_door)
		_say(("Added %s." if on else "Removed %s.") % ("a ladder hatch" if hatch else "a door") + (" Mirror copy too." if _door_sym(_hover_door).size() > 1 else ""))
		_rebuild()
		_door_v = _door_verdict(_hover, _door_frac)


## The part you are about to place, as its real model, at the cursor and at
## every mirror position: blue where it fits, orange where it does not.
func _update_preview() -> void:
	_preview_root.visible = _hover_ok and not _hand_empty
	if not _preview_root.visible:
		return
	var sz := DesignLib.footprint(tool, rot)
	var f := _way(_hover)
	var spots := _sym(_hover, sz, f)
	var sig := "%s|%d|%d|%s" % [tool, rot, spots.size(), f]
	if sig != _preview_sig:
		_preview_sig = sig
		for c in _preview_root.get_children():
			c.queue_free()
		for i in spots.size():
			var n := Node3D.new()
			var part := Art.make_part(tool, TEAM, StandardMaterial3D.new(), Vector3.ZERO, Vector3i.ONE, false)
			part.root.scale = Vector3(sz) * 1.02
			n.add_child(part.root)
			var box := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(sz) + Vector3.ONE * 0.06
			box.mesh = bm
			n.add_child(box)
			n.set_meta("part", part)
			n.set_meta("box", box)
			_preview_root.add_child(n)
	var kids := _preview_root.get_children()
	for i in mini(kids.size(), spots.size()):
		var n: Node3D = kids[i]
		var at: Vector3i = spots[i][0]
		n.position = _center(at, sz)
		var ok := _fits(at, sz)
		var col := (OK_COLOR if _joins(at, sz) else WARN) if ok else BAD_COLOR
		var part: Dictionary = n.get_meta("part")
		var pm := StandardMaterial3D.new()
		pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pm.albedo_color = Color(col.lightened(0.2), 0.55 if i == 0 else 0.3)
		part.body.material_override = pm
		part.holder.basis = Art.facing_basis(_part_facing(at, [tool, "", spots[i][1], rot, false]))
		var bm := StandardMaterial3D.new()
		bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.albedo_color = Color(col, 0.32 if build3d else 0.12)
		bm.cull_mode = BaseMaterial3D.CULL_FRONT
		n.get_meta("box").material_override = bm
		if n.has_meta("cap"):
			n.get_meta("cap").queue_free()
			n.remove_meta("cap")
		if Defs.family(tool) == "shield":
			var cap := DesignLib.shield_cap([tool, at.x, at.y, at.z, "", spots[i][1], rot, false])
			cap.centre = Vector3.ZERO
			var cn := _cap_node(cap, 1.6 if ok else 0.6)
			n.add_child(cn)
			n.set_meta("cap", cn)


# --- UI ------------------------------------------------------------------------------

func _categories() -> Array:
	var out := CATEGORIES.duplicate(true)
	var known := {}
	for c in out:
		for p in c[1]:
			known[p] = true
	var other := []
	for t in Defs.MODULES:
		if not known.has(t) and not t in HIDDEN_PARTS and not Defs.MODULES[t].get("hidden", false):
			other.append(t)
	if not other.is_empty():
		out.append(["Other", other])
	for c in out:
		c[1] = c[1].filter(func(t): return Defs.MODULES.has(t) and (DesignLib.all_parts() or not DesignLib.is_later(t)))
	return out.filter(func(c): return not c[1].is_empty())


func _cat_parts(i: int) -> Array:
	var c: Array = _categories()[i]
	return c[1] + [ArrayView.KIT] if c[0] == ArrayView.TAB else c[1]


## One line of firing numbers, read from Defs.WEAPONS so it never goes stale.
func _weapon_facts(t: String, who := "") -> String:
	var wn: String = Defs.MODULES.get(t, {}).get("weapon", "")
	var say := weapon_effect(t)
	if t == "halberd":
		return "[color=#f0e442]%s[/color]\n[color=#9aa6b8]Every %s\u00a0s, %s, %d\u00a0m[/color]\n" % [say, _num(Defs.WEAPONS[wn].charge + Defs.HALBERD_WIND), "straight ahead" if who == "helm" else "all round", int(Defs.WEAPONS[wn].range)]
	if not Defs.WEAPONS.has(wn) or Defs.WEAPONS[wn].get("kind", "") != "":
		return "[color=#f0e442]%s[/color]\n" % say if say != "" else ""
	var w: Dictionary = Defs.WEAPONS[wn]
	var shots := GunSum.shots(w)
	var dmg := "%d x %d" % [shots, int(w.damage)] if shots > 1 else "%d" % int(w.damage)
	var arc := float(w.get("arc", 180.0))
	# The pilot aims with the ship: a turret's round fan is a gunner's.
	var cone := "straight ahead" if who == "helm" else ("all round" if arc >= 180.0 else "%d°" % int(arc * 2.0))
	# The volley, then what it comes to: the number the ship's Guns bar adds up.
	var a_s := " (%d/s)" % roundi(GunSum.dps(t)) if GunSum.plain(t) else ""
	var txt := "%s damage every %s\u00a0s%s, %s, %d\u00a0m" % [dmg, _num(w.charge), a_s, cone, int(w.range)]
	if dmg == "0":
		txt = "Every %s\u00a0s, %s, %d\u00a0m" % [_num(w.charge), cone, int(w.range)]
	return "%s[color=#9aa6b8]%s[/color]\n" % ["[color=#f0e442]%s[/color]\n" % weapon_effect(t) if weapon_effect(t) != "" else "", txt]


## The same second line on all four drone cards, in the words of the lesson.
static func bay_start() -> String:
	return "START IT: a battery, hold {use} for %d\u00a0s. Holds %d, a dock refills it." % [int(BayDrones.START), BayDrones.BODIES]


## How you use a part that is no plain gun: the second line of its card.
## Keys come from the key settings, numbers from the game.
static func use_line(t: String) -> String:
	var say := ""
	match t:
		"mines":
			say = "{mine} at the helm, every %s s. It stays behind you, wherever the rack stands, as long as it has a way out." % _num(Mines.COOLDOWN)
		"saw":
			say = "at the bow. Touch them and hold {saw}. Grapple a slow ship first."
		"spikes":
			say = "outermost, nothing to press."
		"grinder":
			say = "at the bow, it runs by itself. A Grapple hook aboard pulls people in."
		"cloak":
			say = "{cloak} at the helm, before they are on you: a hit on the hull stops the %s s fade. A shot or a boost ends it." % _num(Cloak.FADE)
		"probe", "probe2":
			say = "hit them, then click again to switch %s off." % ("it" if t == "probe" else "them")
	return "USE IT: " + Keybinds.fmt(say) if say != "" else ""


static func beats_line(t: String) -> String:
	return "BEATS IT: " + Keybinds.fmt(BEATS[t].format({"ward": _num(Defs.WARD_RECHARGE), "see": _num(Cloak.SEE), "cut": _num(Grinder.CUT)})) if BEATS.has(t) else ""


static func _num(v: float) -> String:
	return String.num(v, 1).trim_suffix(".0")


## What a gun does to them, said before its damage (vision, wave 1): "2 x 10
## damage" alone makes an ion pulser look like a bad laser. Numbers come from
## Defs, so the words never drift from the game.
static func weapon_effect(t: String) -> String:
	match t:
		"halberd":
			return "Cuts %s m across, %d a room, after a %s s wind-up they see." % [_num(Defs.HALBERD_SWEEP), int(Defs.WEAPONS.halberd.damage), _num(Defs.HALBERD_WIND)]
		"probe", "probe2":
			return "Switches %s off for %s s, up to %d times, then drops off." % ["a part" if t == "probe" else "%d parts" % int(Defs.WEAPONS.probe2.hack_parts), _num(Defs.HACK_ON_TIME), Defs.HACK_ROUNDS]
		"saw":
			return "Eats one part after the other, %s m in front of it, through shields and armour." % _num(Saws.REACH * DesignLib.CELL_M)
		"grinder":
			return "Kills an enemy in a suit at its mouth. Grinds wrecks into your hold, %s times as fast as a Mining laser." % _num(Grinder.RATE)
		"cloak":
			return "%s s unseen from beyond %s m, no shields. Then %s s of rest." % [_num(Cloak.HIDE), _num(Cloak.SEE), _num(Cloak.REST)]
		"mines":
			return "%s m from an enemy hull it breaks a room or a raised shield." % _num(Mines.NEAR)
		"spikes":
			return "A ship that rams them breaks its spike. Give %s of a blow back to any hull that touches them." % ("half" if Defs.RAM_BACK == 0.5 else "%d %%" % roundi(Defs.RAM_BACK * 100.0))
		"charge":
			return "Breaks up to %d rooms of a ship within %s m. You lose your bow. The pilot holds K." % [Defs.CHARGE_ROOMS, _num(Defs.CHARGE_RADIUS * DesignLib.CELL_M)]
		"ram":
			return "Ram at %s m/s or more: it breaks the first two rooms it meets. Boosting in, you hardly turn." % _num(Defs.RAM_MIN_SPEED)
		"emitter":
			return "The source of the beam. It must touch the rest of the array."
		"prism":
			return "Half as much beam again, and hotter."
		"aperture":
			return "Where the beam leaves. One is enough."
	var w: Dictionary = Defs.WEAPONS.get(Defs.MODULES.get(t, {}).get("weapon", ""), {})
	if w.is_empty():
		return ""
	var through := ", through shields." if Defs.BOMBS_PIERCE_SHIELDS else "."
	if w.has("turns"):
		through += " Steers a little: a sharp turn shakes it off."
	match str(w.get("effect", "")):
		"ion":
			return "Strips a shield or switches a part off for %s s, not again for %s s. Barely scratches the hull." % [_num(Defs.ION_TIME), _num(Defs.ION_REST)]
		"emp":
			return "Drops a shield, or switches off all within %s cells for %s s%s. No damage." % [_num(Defs.EMP_RADIUS), _num(Defs.EMP_TIME),
				" and stuns crew there" if w.get("stun", false) else ""]
		"fire":
			return "A sure fire in the room it hits" + through
		"breach":
			return "A sure hole in the room it hits" + through
		"hook":
			return "Bites into a ship and holds it: it can't jump away."
		"strange":
			return "Erases the whole ship it hits."
		"":
			pass
		_:
			return ""
	var say := []
	if w.has("homing"):
		say.append("follows its target")
	if int(w.get("pierce", 0)) > 0:
		say.append("%s %s" % ["burns through" if w.type == Defs.Dmg.LASER else "punches through", "a part" if int(w.pierce) == 1 else "%d parts" % int(w.pierce)])
	if float(w.get("splash", 0.0)) > 0.0:
		say.append("blast %s cell%s" % [_num(w.splash), "" if float(w.splash) == 1.0 else "s"])
	if float(w.get("dmg_vs_shield", 1.0)) > 1.0:
		say.append("strong on shields")
	elif float(w.get("dmg_vs_shield", 1.0)) < 1.0:
		say.append("half damage on shields" if is_equal_approx(w.dmg_vs_shield, 0.5) else "weak on shields")
	if say.is_empty():
		return ""
	var out := ", ".join(say) + "."
	if t == "rocket_l":
		out = "one huge hit, or an antimatter warhead from a dock. F" + out.substr(1)
	return out[0].to_upper() + out.substr(1)


func _pname(t: String) -> String:
	return PART_NAMES.get(t, t.capitalize())


func _theme() -> Theme:
	var th := Theme.new()
	# A hover text is a solid plate, so no other words shine through it.
	var tip := StyleBoxFlat.new()
	tip.bg_color = Color(0.03, 0.045, 0.075, 1.0)
	tip.border_color = Color(0.45, 0.65, 1.0, 0.6)
	tip.set_border_width_all(1)
	tip.set_content_margin_all(7)
	th.set_stylebox("panel", "TooltipPanel", tip)
	th.set_font_size("font_size", "TooltipLabel", 13)
	th.default_font_size = 15
	var panel := StyleBoxFlat.new()
	panel.bg_color = PANEL_BG
	panel.border_color = Color(0.34, 0.71, 0.91, 0.25)
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(6)
	panel.set_content_margin_all(10)
	th.set_stylebox("panel", "PanelContainer", panel)
	var b := StyleBoxFlat.new()
	b.bg_color = Color(0.09, 0.12, 0.18, 0.95)
	b.set_corner_radius_all(4)
	b.set_content_margin_all(6)
	var bh := b.duplicate()
	bh.bg_color = Color(0.13, 0.18, 0.27, 0.98)
	var bp := b.duplicate()
	bp.bg_color = Color(0.12, 0.28, 0.42, 1.0)
	bp.border_color = ACCENT
	bp.set_border_width_all(2)
	for kind in ["Button", "OptionButton"]:
		th.set_stylebox("normal", kind, b)
		th.set_stylebox("hover", kind, bh)
		th.set_stylebox("pressed", kind, bp)
		th.set_stylebox("hover_pressed", kind, bp)
		th.set_stylebox("focus", kind, StyleBoxEmpty.new())
	th.set_color("font_color", "Label", Color(0.86, 0.9, 0.96))
	return th


func _build_ui() -> void:
	var cl := CanvasLayer.new()
	_layer_ui = cl
	add_child(cl)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	if in_match:
		cl.layer = MatchBuilder.LAYER
		_ui.offset_top = MatchBuilder.STRIP_H
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.theme = _theme()
	cl.add_child(_ui)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.05)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Over a match no click may fall through to it.
	bg.mouse_filter = Control.MOUSE_FILTER_STOP if in_match else Control.MOUSE_FILTER_IGNORE
	_ui.add_child(bg)

	# Left: catalogue.
	var left := _panel(Vector2(10, 10), Vector2(330, 0))
	_left_panel = left
	left.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left.offset_left = 10
	left.offset_top = 10
	left.offset_right = 340
	left.offset_bottom = -62
	# Catalogue on top, the parts list scrolls by itself; the part you hold
	# (card, who fires it, which way it faces) is pinned at the bottom so it
	# is always on screen, even at 1280 x 720 (vision 2026-12-18).
	var lroot := VBoxContainer.new()
	lroot.add_theme_constant_override("separation", 6)
	left.add_child(lroot)
	var lbox := VBoxContainer.new()
	lbox.add_theme_constant_override("separation", 6)
	lbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lroot.add_child(lbox)
	_title(lbox, "PARTS   %s %s category   1-0 pick" % [KEY_BRACKETLEFT, KEY_BRACKETRIGHT].map(func(k): return char(Keybinds._letter(k))))   # as printed on this keyboard
	_cat_tabs = HBoxContainer.new()
	var flow := HFlowContainer.new()
	flow.custom_minimum_size = Vector2(310, 0)
	flow.add_theme_constant_override("h_separation", 4)
	lbox.add_child(flow)
	var cats := _categories()
	for i in cats.size():
		var b := Button.new()
		b.text = cats[i][0]
		b.toggle_mode = true
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(_open_tab.bind(i))
		flow.add_child(b)
		for st in ["normal", "hover", "pressed", "hover_pressed"]:   # a little less air: three rows, not four
			var sb: StyleBox = b.get_theme_stylebox(st).duplicate()
			sb.content_margin_left = 5.0
			sb.content_margin_right = 5.0
			b.add_theme_stylebox_override(st, sb)
		_cat_tabs.set_meta("b%d" % i, b)
	var pscroll := ScrollContainer.new()
	pscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pscroll.custom_minimum_size = Vector2(0, 120)
	# Room for the bar is kept: coming and going it changed the width, the tabs
	# wrapped anew, the height changed, the bar went, without end (a crash).
	pscroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_recipe = ArrayView.Recipe.new()
	_recipe.picked.connect(func(t): _set_fs(true, _placed_by_hand); _set_tool(t))
	_recipe.visible = false
	lroot.add_child(_recipe)
	lroot.add_child(pscroll)
	_elsewhere = HBoxContainer.new()
	_elsewhere.add_theme_constant_override("separation", 6)
	lroot.add_child(_elsewhere)
	_part_grid = GridContainer.new()
	_part_grid.columns = 2
	_part_grid.add_theme_constant_override("h_separation", 6)
	_part_grid.add_theme_constant_override("v_separation", 4)
	pscroll.add_child(_part_grid)
	var held := VBoxContainer.new()
	held.add_theme_constant_override("separation", 4)
	lroot.add_child(held)
	_held_box = held
	_pscroll = pscroll
	# Parts that don't fit: a bar at the list's foot says how many.
	_parts_more = Label.new()
	_parts_more.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_parts_more.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_parts_more.add_theme_font_size_override("font_size", 12)
	_parts_more.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	var pmb := StyleBoxFlat.new()
	pmb.bg_color = Color(0.03, 0.045, 0.075, 1.0)
	pmb.border_color = Color(0.45, 0.65, 1.0, 0.5)
	pmb.border_width_top = 1
	_parts_more.add_theme_stylebox_override("normal", pmb)
	_parts_more.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_parts_more.visible = false
	lbox = held   # seat and facing rows below go into the pinned part
	_hand_title = _title(held, "IN YOUR HAND")
	var card := HBoxContainer.new()
	held.add_child(card)
	_tool_icon = TextureRect.new()
	_tool_icon.custom_minimum_size = Vector2(56, 56)
	_tool_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tool_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card.add_child(_tool_icon)
	_tool_card = RichTextLabel.new()
	_tool_card.bbcode_enabled = true
	_tool_card.fit_content = true
	_tool_card.custom_minimum_size = Vector2(240, 0)
	_tool_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tool_card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tool_card.add_theme_font_size_override("normal_font_size", 13)
	_tool_card.add_theme_font_size_override("bold_font_size", 15)
	card.add_child(_tool_card)

	# The words stand beside their buttons: over them they took two more rows from
	# the list, and with a gun in the hand it showed four parts (cold run, 29 Dec).
	var srow := HBoxContainer.new()
	_seat_row = srow
	lbox.add_child(srow)
	_seat_title = _title(srow, "WHO FIRES IT\n(Tab)")
	_seat_title.custom_minimum_size.x = 88
	_seat_title.add_theme_constant_override("line_spacing", -3)
	for s in DesignLib.SEAT_ORDER:
		if s == "control":
			continue   # the control room's seat comes with the room, not with guns
		var b := Button.new()
		b.text = SEAT_DIGIT[s]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(40, 0)
		b.add_theme_color_override("font_color", SEAT_COLORS[s])
		b.add_theme_color_override("font_pressed_color", SEAT_COLORS[s])
		b.tooltip_text = DesignLib.SEAT_NAMES[s] + (" (fires straight ahead)\nPilot guns scatter more the bigger the ship. Big ships want gunner seats." if s == "helm" else " (aims freely)")
		b.pressed.connect(_set_seat.bind(s))
		srow.add_child(b)
		_seat_buttons[s] = b
	_seat_say = Label.new()
	_seat_say.add_theme_font_size_override("font_size", 12)
	_seat_say.add_theme_color_override("font_color", Color(0.75, 0.82, 0.92))
	lbox.add_child(_seat_say)
	var frow := HBoxContainer.new()
	_facing_row = frow
	lbox.add_child(frow)
	_facing_title = _title(frow, "IT FACES\n(F)")
	_facing_title.custom_minimum_size.x = 70
	_facing_title.add_theme_constant_override("line_spacing", -3)
	for f in DesignLib.WEAPON_FACINGS:
		var b := Button.new()
		b.text = {"": "Auto", "front": "^", "right": ">", "back": "v", "left": "<", "up": "Up", "down": "Dn"}[f]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(29, 0)
		b.add_theme_font_size_override("font_size", 14)
		for st in ["normal", "hover", "pressed", "hover_pressed"]:   # seven beside their name
			var sb: StyleBox = b.get_theme_stylebox(st).duplicate()
			sb.content_margin_left = 4.0
			sb.content_margin_right = 4.0
			b.add_theme_stylebox_override(st, sb)
		b.tooltip_text = "In the middle: forward, or the nearest free way. At the sides: outward. Pilot guns: forward." if f == "" else "Faces " + f
		b.pressed.connect(_set_facing.bind(f))
		frow.add_child(b)
		_facing_buttons[f] = b
	# The rows the guide asks you to click sit right under the card.
	lbox.move_child(card, 1)
	# Top: deck switcher and build toggles, over the grid.
	var top := _panel(Vector2.ZERO, Vector2.ZERO)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 350
	top.offset_right = -400
	top.offset_top = 10
	top.offset_bottom = 58
	_top_panel = top
	# Wraps onto a second row on small screens instead of running under the
	# ship sheet (QA at 1280 x 720).
	# Two rows (G v0.14: "very confusing"): the everyday tools always, the
	# rest under MORE TOOLS. Both wrap on small screens.
	var tcol := VBoxContainer.new()
	tcol.add_theme_constant_override("separation", 4)
	top.add_child(tcol)
	# Row 1: where you build (deck buttons, deck chips, the deck's name).
	# Row 2: the everyday tools. Two rows at 1280 x 720 (vision 2026-12-18).
	var tbox := HFlowContainer.new()
	tcol.add_child(tbox)
	var tbox2 := HFlowContainer.new()
	tcol.add_child(tbox2)
	_more_row = VBoxContainer.new()
	_more_row.add_theme_constant_override("separation", 3)
	_more_row.visible = more_tools
	tcol.add_child(_more_row)
	# Decks: where you build, said in words, with plain up / down buttons.
	var dn := Button.new()
	dn.text = "Deck down (Q)"
	dn.tooltip_text = "Build one deck lower."
	_deck_dn = dn
	dn.pressed.connect(func():
		if view_axis != 0:
			_step_slice(-1)
			return
		_set_layer(layer - 1)
		_say("%s: %s" % [DesignLib.deck_name(layer), "most ships live here." if layer == 0 else "the deck you see below shows through, shaded."]))
	tbox.add_child(dn)
	_deck_buttons = HBoxContainer.new()
	tbox.add_child(_deck_buttons)
	_deck_title = Label.new()
	_deck_title.add_theme_color_override("font_color", Color(0.95, 0.9, 0.5))
	_deck_title.tooltip_text = "The deck you are building on. Every ship needs a CREW DECK; it can grow up and down from there."
	var up := Button.new()
	up.text = "Deck up (E)"
	up.tooltip_text = "Build one deck higher: stack parts on top of the ship."
	_deck_up_btn = up
	up.pressed.connect(func():
		if view_axis != 0:
			_step_slice(1)
			return
		_set_layer(layer + 1)
		_say("%s: %s" % [DesignLib.deck_name(layer), "most ships live here." if layer == 0 else "the deck below shows through, shaded: build on top of it. Ladders join decks by themselves."]))
	tbox.add_child(up)
	tbox.add_child(_deck_title)
	_layer_label = Label.new()
	_layer_label.visible = false
	tbox.add_child(_layer_label)
	_mirror_box = _check(tbox2, "Mirror (M)", mirror, func(on): mirror = on; _name_mirror(); _rebuild(); _say("Mirror on: everything you place gets a copy on the other side." if on else "Mirror off: parts go only where you click."))
	_mirror_box.tooltip_text = "M: mirror left / right, everything you place gets a copy on the other side.\nN: mirror front / back, a copy at the other end."
	_door_box = _check(tbox2, "Doors (D)", door_mode, func(on):
		door_mode = on
		_hover_door = null
		_show_hand()
		_say(_door_summary() if on else "Back to placing parts."))
	_door_box.tooltip_text = "Doors are built and paid, as in Cosmoteer: crew, air and fire pass between rooms only through a door. Corridor cells join each other freely. Auto doors add them for you."
	var ub := Button.new()
	ub.text = "Undo"
	ub.tooltip_text = "Undo (Ctrl+Z)"
	ub.pressed.connect(_do_undo)
	tbox2.add_child(ub)
	var rb := Button.new()
	rb.text = "Redo"
	rb.tooltip_text = "Redo (Ctrl+Y)"
	rb.pressed.connect(_do_redo)
	tbox2.add_child(rb)
	_more_btn = Button.new()
	_more_btn.toggle_mode = true
	_more_btn.button_pressed = more_tools
	_more_btn.text = "More"   # short, and always the same: beside "Mirror + front/back" the row must not grow a second line
	_more_btn.tooltip_text = "How you look at the ship, helpers that build along with you, and planned parts."
	_more_btn.toggled.connect(func(on): more_tools = on; _more_row.visible = on; _refit_after_layout.call_deferred())
	tbox2.add_child(_more_btn)
	var learn := Button.new()
	learn.text = "Learn"
	learn.tooltip_text = "F1. Everything the builder shows on one screen, and the 3-minute guided build (Build School)."
	learn.add_theme_color_override("font_color", Color("8ccbff"))
	learn.pressed.connect(_open_glance)
	tbox2.add_child(learn)
	# Three groups by what you want to do, the rare ones folded away
	# (vision 2026-12-23: eleven toggles in one row were a wall of words).
	var mflow := HFlowContainer.new()
	_more_row.add_child(mflow)
	var g_view := _tool_group(mflow, "VIEW")
	for i in 3:
		var vb := Button.new()
		vb.text = VIEW_NAMES[i]
		vb.toggle_mode = true
		vb.button_pressed = i == 0
		vb.focus_mode = Control.FOCUS_NONE
		vb.tooltip_text = ["Deck plan: one deck from above", "From the front: one row across the ship, decks stacked", "From the right side: one column along the ship, decks stacked"][i] + "  (V: next view)"
		vb.pressed.connect(_set_view.bind(i))
		g_view.add_child(vb)
		_view_buttons.append(vb)
	_b3_box = _toggle(g_view, "3D build (B)", build3d, _set_build3d)
	_b3_box.tooltip_text = "Swap the grid for a big 3D view and build on the deck slice with the mouse. Decks above are cut away, the deck below is dimmed."
	var g_plan := _tool_group(mflow, "PLAN")
	_ghost_box = _toggle(g_plan, "Ghost (G)", ghost_brush, func(on): ghost_brush = on; _say("Ghost on (G): new parts are only planned, crew build them later (R)." if on else "Ghost off (G): parts are built for real."))
	_ghost_box.tooltip_text = "Plan parts as ghosts: in the blueprint but not built yet. They count for nothing until the crew builds them in the field."
	var g_help := _tool_group(mflow, "HELPERS")
	_auto_box = _toggle(g_help, "Skin (K)", auto_skin, func(on):
		_snapshot()
		auto_skin = on
		_reskin()
		_rebuild()
		_say("Skin on (K): grey armour follows what you build." if on else "Skin off (K): the grey armour stays, new parts get none. K turns it back on."))
	_auto_box.tooltip_text = "On: grey armour wraps what you build and enclosed gaps become corridor. Clear a grey cell to keep it open, place a part on it to replace it.\nOff: the grey armour that is there stays; new parts get none."
	_auto_door_box = _toggle(g_help, "Auto doors (O)", auto_doors, func(on):
		_snapshot()
		auto_doors = on
		if on:
			_door_off.clear()
		var had := doors.size()
		_redoor()
		_rebuild()
		var more := doors.size() - had
		_say(("Auto doors on (O): %s." % ("added " + _count(more, "door") if more > 0 else "every room has its door")) if on else "Auto doors off (O): the doors stay, new rooms get none. D places them."))
	_auto_door_box.tooltip_text = "Adds the fewest doors that let crew walk from the cockpit to every room as you build. Doors you remove stay removed."
	_mirror_fb_box = _toggle(g_help, "Mirror F|B (N)", mirror_fb, func(on): mirror_fb = on; _name_mirror(); _rebuild(); _say("Front/back mirror on (N): each part gets a copy at the other end." if on else "Front/back mirror off (N): no copies at the other end."))
	_mirror_fb_box.tooltip_text = "Mirror front / back. With left / right on too: 4-way."
	_rare_btn = Button.new()
	_rare_btn.toggle_mode = true
	_rare_btn.focus_mode = Control.FOCUS_NONE
	_rare_btn.tooltip_text = "Rarely needed: Attach, Look inside, Walk times."
	_rare_btn.add_theme_font_size_override("font_size", 13)
	mflow.add_child(_rare_btn)
	_rare_row = HFlowContainer.new()
	_rare_row.visible = false
	_more_row.add_child(_rare_row)
	_rare_btn.toggled.connect(func(on): _rare_row.visible = on; _sync_toggles(); _refit_after_layout.call_deferred())
	_attach_box = _toggle(_rare_row, "Attach (X)", attach3d, func(on):
		attach3d = on
		if on and not build3d:
			_b3_box.button_pressed = true
		_rebuild()
		_say("Attach on (X): in 3D, click any face of the ship to build on the cell next to it. Right-click removes the part you point at." if on else "Attach off (X): 3D build places on the deck slice."))
	_attach_box.tooltip_text = "3D attach mode: parts snap onto the face you click, like bricks. Works on every deck at once."
	_all_box = _toggle(_rare_row, "Look inside (H)", not show_all, func(on): _set_whole(not on))
	_all_box.tooltip_text = "The 3D picture is cut open at the deck you edit. Off: the finished ship from outside."
	_times_box = _toggle(_rare_row, "Walk times", show_times, func(on): show_times = on; _say("Walk times on: seconds on foot from the cockpit to each station." if on else "Walk times off."))
	_times_box.tooltip_text = "Seconds a crew member walks from the cockpit to each station."
	for row in [tbox, mflow, _rare_row]:
		row.add_theme_constant_override("h_separation", 3)
		row.add_theme_constant_override("v_separation", 3)
		row.minimum_size_changed.connect(func(): _relayout.call_deferred())
		for c in row.get_children():
			if c is Button or c is Label:
				c.add_theme_font_size_override("font_size", 13)
	_deck_title.add_theme_font_size_override("font_size", 14)
	_deck_buttons.add_theme_constant_override("separation", 2)

	# Centre: the grid editor.
	_ed = Control.new()
	_ed.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ed.offset_left = 350
	_ed.offset_right = -400
	_ed.offset_top = 64
	_ed.offset_bottom = -62
	_ed.clip_contents = true
	_ed.mouse_filter = Control.MOUSE_FILTER_STOP
	_ed.draw.connect(_draw_editor)
	_ed.item_rect_changed.connect(_hold_still)
	_ed.gui_input.connect(_editor_input)
	_ed.mouse_exited.connect(func(): _hover_ok = false; _update_preview())
	_ui.add_child(_ed)
	_ui.move_child(_ed, 1)
	# Side view strip (prototype A), over the bottom left of the grid.
	_side = Control.new()
	_side.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_side.offset_left = 362
	_side.offset_right = 362 + 600
	_side.offset_bottom = -104
	_side.offset_top = -104 - 160
	_side.mouse_filter = Control.MOUSE_FILTER_STOP
	_side.draw.connect(_draw_side)
	_side.gui_input.connect(_side_input)
	_ui.add_child(_side)

	# Right: ship sheet.
	var right := _panel(Vector2.ZERO, Vector2(380, 0))
	right.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	right.offset_left = -390
	right.offset_bottom = -62
	right.offset_right = -10
	right.offset_top = 10
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_right_panel = right
	var rcol := VBoxContainer.new()
	rcol.add_theme_constant_override("separation", 5)
	right.add_child(rcol)
	# The picture and its paint stay put; only the sheet below scrolls, so a
	# paint click always shows its result (vision 2026-12-23).
	_pin_box = VBoxContainer.new()
	_pin_box.add_theme_constant_override("separation", 3)
	rcol.add_child(_pin_box)
	var rscroll := ScrollContainer.new()   # checks stay reachable on short screens
	rscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rcol.add_child(rscroll)
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 5)
	rbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rscroll.add_child(rbox)
	_right_box = rbox
	# A sheet taller than the screen ends on a clear mark, never on a line
	# cut in half (vision 2026-12-18).
	_rscroll = rscroll
	_more_below = Label.new()
	_more_below.text = "MORE BELOW  (scroll)"
	_more_below.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_more_below.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_more_below.add_theme_font_size_override("font_size", 12)
	_more_below.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	var mb := StyleBoxFlat.new()
	mb.bg_color = Color(0.03, 0.045, 0.075, 1.0)
	mb.border_color = Color(0.45, 0.65, 1.0, 0.5)
	mb.border_width_top = 1
	_more_below.add_theme_stylebox_override("normal", mb)
	_more_below.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_more_below.visible = false
	_ui.add_child(_more_below)   # placed over the sheet's foot in _process
	_vp3d_box.reparent(_pin_box)
	_vp3d_box.custom_minimum_size = Vector2(360, 250)
	_vp3d_box.gui_input.connect(_preview_input)
	_look_note = Label.new()
	_look_note.add_theme_font_size_override("font_size", 13)
	_look_note.position = Vector2(8, 6)
	_look_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ln := StyleBoxFlat.new()
	ln.bg_color = Color(0.02, 0.03, 0.055, 0.8)
	ln.set_content_margin_all(4)
	_look_note.add_theme_stylebox_override("normal", ln)
	_vp3d_box.add_child(_look_note)
	_vp3d_box.tooltip_text = "Live 3D preview. Drag to turn, wheel to zoom, H looks inside or closes the ship."
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Ship name"
	_name_edit.add_theme_font_size_override("font_size", 20)
	_name_edit.text_changed.connect(func(t): _do_op({"op": "name", "name": t}); _refresh_info())
	rbox.add_child(_name_edit)
	draw_along.build_row(rbox)
	var crow := HBoxContainer.new()
	rbox.add_child(crow)
	_class_badge = Label.new()
	_class_badge.add_theme_font_size_override("font_size", 22)
	_class_badge.add_theme_color_override("font_color", WARN)
	crow.add_child(_class_badge)
	_class_bar = ProgressBar.new()
	_class_bar.show_percentage = false
	_class_bar.custom_minimum_size = Vector2(60, 12)
	_class_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_class_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	crow.add_child(_class_bar)
	_crew_label = Label.new()
	_crew_label.add_theme_font_size_override("font_size", 15)
	_crew_label.mouse_filter = Control.MOUSE_FILTER_STOP
	crow.add_theme_constant_override("separation", 8)
	crow.add_child(_crew_label)
	var edge := Control.new()   # keeps the number off the scroll bar
	edge.custom_minimum_size.x = 6
	crow.add_child(edge)
	_class_next = Label.new()
	_class_next.add_theme_font_size_override("font_size", 12)
	_class_next.modulate = Color(1, 1, 1, 0.8)
	_class_next.mouse_filter = Control.MOUSE_FILTER_STOP
	rbox.add_child(_class_next)
	_class_note = Label.new()
	_class_note.add_theme_font_size_override("font_size", 12)
	_class_note.modulate = Color(1, 1, 1, 0.65)
	_class_note.autowrap_mode = TextServer.AUTOWRAP_WORD
	_class_note.custom_minimum_size = Vector2(360, 0)
	rbox.add_child(_class_note)
	for b in [["guns", "Guns", RangeLine.HELD], ["speed", "Speed", ACCENT], ["turn", "Turn", ACCENT], ["shield", "Shields", Color("9a86ff")], ["hull", "Hull", Color("c8ccd4")], ["power", "Uses", WARN]]:
		_bars[b[0]] = _bar(rbox, b[1], b[2])
		_bars[b[0]][0].draw.connect(_draw_was.bind(b[0]))
		if b[0] == "guns":   # reach, how long a load lasts, what has no number
			_guns_more = Label.new()
			_guns_more.add_theme_font_size_override("font_size", 12)
			_guns_more.add_theme_color_override("font_color", Color(0.62, 0.7, 0.8))
			_guns_more.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_guns_more.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_guns_more.custom_minimum_size = Vector2(300, 0)
			var clear := StyleBoxEmpty.new()   # its last letter off the scroll bar
			clear.content_margin_right = 8.0
			_guns_more.add_theme_stylebox_override("normal", clear)
			_guns_more.mouse_filter = Control.MOUSE_FILTER_PASS
			_guns_more.tooltip_text = GUNS_TIP
			rbox.add_child(_guns_more)
		if b[0] == "speed":   # back and sideways, small under it
			_speed_more = Label.new()
			_speed_more.add_theme_font_size_override("font_size", 12)
			_speed_more.add_theme_color_override("font_color", Color(0.62, 0.7, 0.8))
			_speed_more.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_speed_more.tooltip_text = "Each thruster pushes one way only. Back is also how hard it brakes."
			_speed_more.mouse_filter = Control.MOUSE_FILTER_PASS
			rbox.add_child(_speed_more)
	_sys_title = _title(rbox, "ON THIS SHIP  (hover to find, click to go)")
	_sys_flow = HFlowContainer.new()
	_sys_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sys_flow.add_theme_constant_override("h_separation", 4)
	_sys_flow.add_theme_constant_override("v_separation", 4)
	rbox.add_child(_sys_flow)
	_cp_label = Label.new()
	_cp_label.add_theme_font_size_override("font_size", 13)
	rbox.add_child(_cp_label)
	_cp_bar = ProgressBar.new()
	_cp_bar.show_percentage = false
	_cp_bar.custom_minimum_size = Vector2(0, 12)
	rbox.add_child(_cp_bar)
	_stats = RichTextLabel.new()
	_stats.fit_content = true
	_stats.bbcode_enabled = true
	_stats.custom_minimum_size = Vector2(360, 0)
	_stats.add_theme_font_size_override("normal_font_size", 13)
	rbox.add_child(_stats)
	# One row right under the picture it changes.
	var prow := HFlowContainer.new()
	prow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prow.add_theme_constant_override("h_separation", 3)
	_pin_box.add_child(prow)
	_paint_row = prow
	var plab := Label.new()
	plab.text = "PAINT"
	plab.add_theme_font_size_override("font_size", 12)
	plab.add_theme_color_override("font_color", Color(0.62, 0.72, 0.88))
	plab.tooltip_text = "Shade and pattern of hull and armour, inside your team's colour."
	plab.mouse_filter = Control.MOUSE_FILTER_PASS
	prow.add_child(plab)
	for i in DesignLib.PAINT_SHADES.size():
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(26, 24)
		var sb := StyleBoxFlat.new()
		sb.bg_color = DesignLib.paint_tint(Clarity.hull(TEAM).lerp(Defs.MODULES.armor.color, 0.08), {"shade": i, "pattern": 0}, Vector3i.ZERO, "armor")
		sb.set_corner_radius_all(4)
		var sbp := sb.duplicate()
		sbp.border_color = Color.WHITE
		sbp.set_border_width_all(2)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sbp)
		b.add_theme_stylebox_override("hover_pressed", sbp)
		b.tooltip_text = DesignLib.PAINT_SHADES[i][0]
		b.pressed.connect(func(): _set_paint("shade", i); _say_paint())
		prow.add_child(b)
		_shade_buttons.append(b)
	var sep := Control.new()
	sep.custom_minimum_size = Vector2(4, 0)
	prow.add_child(sep)
	for i in DesignLib.PAINT_PATTERNS.size():
		var b := Button.new()
		b.text = DesignLib.PAINT_PATTERNS[i]
		b.toggle_mode = true
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(func(): _set_paint("pattern", i); _say_paint())
		prow.add_child(b)
		_pattern_buttons.append(b)
	# CHECKS sit above PAINT: they matter more and must show without
	# scrolling on a 1366x768 laptop (QA round 4).
	var checks_title := _title(rbox, "CHECKS")
	_checks_title = checks_title
	_checks = RichTextLabel.new()
	_checks.fit_content = true
	_checks.bbcode_enabled = true
	_checks.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_checks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_checks.custom_minimum_size = Vector2(300, 0)
	_checks.add_theme_font_size_override("normal_font_size", 13)
	_checks.add_theme_font_size_override("bold_font_size", 13)
	_checks.meta_underlined = false
	_checks.meta_clicked.connect(_on_check_meta)
	_checks.meta_hover_started.connect(func(m): _point_tip(int(str(m).get_slice(":", 1)) if str(m).begins_with("go:") or str(m).begins_with("fix:") else -1))
	_checks.meta_hover_ended.connect(func(_m): _point_tip(-1))
	# Inner padding, so the START HERE outline round CHECKS never touches a word.
	var pad := StyleBoxEmpty.new()
	pad.content_margin_left = 8
	pad.content_margin_right = 8
	pad.content_margin_bottom = 4
	_checks.add_theme_stylebox_override("normal", pad)
	var tpad := StyleBoxEmpty.new()
	tpad.content_margin_left = 8
	tpad.content_margin_top = 4
	checks_title.add_theme_stylebox_override("normal", tpad)
	_checks.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_must = Control.new()
	_must.custom_minimum_size = Vector2(300, 22)
	_must.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_must.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_must.draw.connect(_draw_musts)
	_must.resized.connect(_must.queue_redraw)
	rbox.add_child(_must)
	rbox.add_child(_checks)
	# CHECKS right under the class line: while building they matter most,
	# and every entry with its Fix link must show without scrolling on a
	# 1366x768 laptop (QA builder-learn #6, #8). Stats and paint follow.
	var at_checks := crow.get_index() + 1
	rbox.move_child(checks_title, at_checks)
	rbox.move_child(_must, at_checks + 1)
	rbox.move_child(_checks, at_checks + 2)
	# What the ship is, at a glance: its systems, then its description in
	# full (it used to run out of the status line, vision 2026-12-18).
	_about = Label.new()
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_about.custom_minimum_size = Vector2(300, 0)
	_about.add_theme_font_size_override("font_size", 12)
	_about.modulate = Color(1, 1, 1, 0.75)
	rbox.add_child(_about)
	# The numbers change with every part: bars and Command Points right
	# under the systems; the size note, stats and the prose after them
	# (vision 2026-12-18: all five bars + CP in view at 1280 x 720).
	var at := at_checks + 3
	for k in ["guns", "speed", "turn", "shield", "hull"]:
		rbox.move_child(_bars[k][0].get_parent(), at)
		at += 1
		if k == "guns":
			rbox.move_child(_guns_more, at)
			at += 1
		if k == "speed":
			rbox.move_child(_speed_more, at)
			at += 1
	# Less to read at once (vision, 29 Dec): name, class, one line that says what
	# is wrong, five bars. The rest folds, and stays as you left it.
	_sheet_btn = Button.new()
	_sheet_btn.focus_mode = Control.FOCUS_NONE
	_sheet_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_sheet_btn.add_theme_font_size_override("font_size", 13)
	_sheet_btn.pressed.connect(func(): _open_sheet(not _sheet_open))
	_weak = Label.new()
	_weak.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_weak.custom_minimum_size = Vector2(300, 0)
	_weak.add_theme_font_size_override("font_size", 13)
	_weak.add_theme_color_override("font_color", Color("b8c8de"))
	rbox.add_child(_weak)
	rbox.add_child(_sheet_btn)
	rbox.move_child(_bars.power[0].get_parent(), -1)
	for n in [_weak, _sheet_btn, _sys_title, _sys_flow, _bars.power[0].get_parent(), _cp_label, _cp_bar, _class_note, _stats, _about]:
		rbox.move_child(n, -1)
	_sheet_open = bool(_cfg_get("sheet_open", false))
	rbox.move_child(_class_next, _class_badge.get_parent().get_index() + 1)
	_class_tip = _panel(Vector2.ZERO, Vector2.ZERO)
	var why := Label.new()
	why.custom_minimum_size = Vector2(400, 0)
	why.autowrap_mode = TextServer.AUTOWRAP_WORD
	why.add_theme_font_size_override("font_size", 14)
	_class_tip.add_child(why)
	_class_tip.visible = false
	_class_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c: Control in [_class_next, _class_badge, _class_bar]:
		c.mouse_filter = Control.MOUSE_FILTER_STOP
		c.mouse_entered.connect(_show_class_tip)
		c.mouse_exited.connect(func(): _class_tip.visible = false)

	# Bottom bar.
	var bottom := _panel(Vector2.ZERO, Vector2.ZERO)
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -52
	bottom.offset_left = 10
	bottom.offset_right = -10
	bottom.offset_bottom = -6
	var bbox := HBoxContainer.new()
	bbox.add_theme_constant_override("separation", 6)
	bottom.add_child(bbox)
	_button(bbox, "New", func(): _ask_unsaved("Start a new ship", func():
		_leave_lesson()
		_new()))
	_load_pick = OptionButton.new()
	_load_pick.custom_minimum_size = Vector2(170, 0)
	bbox.add_child(_load_pick)
	_list_button(_load_pick, "Open a ship", func(n):
		_ask_unsaved("Load %s" % n, func():
			var lesson := _leave_lesson()
			_load(n)
			_empty_hand()
			if lesson:
				_say("Loaded %s. Build School waits under Learn." % n)))
	_save_btn = _button(bbox, "Save", _save_pressed)
	for look in [["normal", Color(0.12, 0.16, 0.24)], ["hover", Color(0.18, 0.24, 0.35)]]:   # beside TEST FLIGHT the one to find
		var f := StyleBoxFlat.new()
		f.bg_color = look[1]
		f.border_color = Color(0.8, 0.88, 1.0, 0.85)
		f.set_border_width_all(2)
		f.set_corner_radius_all(4)
		f.set_content_margin_all(6)
		f.content_margin_left = 14.0
		f.content_margin_right = 14.0
		_save_btn.add_theme_stylebox_override(look[0], f)
	# What you want once in an hour waits behind one button (29 Dec).
	_ship_btn = _button(bbox, "Ship ...", func(): _open_ship_menu(not _ship_menu.visible))
	_ship_btn.tooltip_text = "Give the ship to a friend as text, take one from a friend, or delete it."
	_ship_menu = _panel(Vector2.ZERO, Vector2.ZERO)
	_ship_menu.visible = false
	_ship_menu.z_index = 5
	var sm := VBoxContainer.new()
	sm.add_theme_constant_override("separation", 4)
	_ship_menu.add_child(sm)
	_button(sm, "Copy code", _copy_code).tooltip_text = "The whole ship as text, to send to a friend."
	_button(sm, "Paste code", _paste_code).tooltip_text = "Opens the ship whose code you copied."
	_delete_btn = _button(sm, "Delete", _delete)
	for b: Button in sm.get_children():
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func(): _open_ship_menu(false))
	_status = Label.new()
	_status.clip_text = false
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.max_lines_visible = 2
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.add_theme_font_size_override("font_size", 14)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st_bg := StyleBoxFlat.new()
	st_bg.bg_color = Color(0.02, 0.03, 0.05, 0.9)
	st_bg.content_margin_left = 10
	st_bg.content_margin_right = 10
	st_bg.content_margin_top = 2
	st_bg.content_margin_bottom = 2
	_status.add_theme_stylebox_override("normal", st_bg)
	_status.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_ui.add_child(_status)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bbox.add_child(spacer)
	var vs := Label.new()
	vs.text = "Test flight vs"
	vs.tooltip_text = "The ship you fly against in TEST FLIGHT"
	bbox.add_child(vs)
	_enemy_pick = OptionButton.new()
	_enemy_pick.custom_minimum_size = Vector2(150, 0)
	bbox.add_child(_enemy_pick)
	_list_button(_enemy_pick, "Fly against", func(n): _enemy_pick.select(DesignLib.names().find(n)))
	_mode_pick = OptionButton.new()
	for m in ["fights back", "holds still", "flies, never shoots"]:
		_mode_pick.add_item(m)
	# First flight: the target holds still; later, the last choice.
	_mode_pick.select(int(_cfg_get("test_mode", 0)) if bool(_cfg_get("flown_once", false)) else 1)
	_mode_pick.item_selected.connect(func(i): _cfg_set("test_mode", i))
	bbox.add_child(_mode_pick)
	_mode_pick.get_popup().popup_hide.connect(func(): _popup_gone = Engine.get_process_frames())
	var tb := Button.new()
	tb.text = "  TEST FLIGHT  (T)  "
	tb.add_theme_color_override("font_color", WARN)
	tb.pressed.connect(_test)
	_test_btn = tb
	if not in_match:
		main_button(tb, true)
	bbox.add_child(tb)
	if in_match:
		_enemy_pick.visible = false
		_mode_pick.visible = false
		vs.visible = false
		_price = RichTextLabel.new()
		_price.bbcode_enabled = true
		_price.fit_content = true
		_price.scroll_active = false
		_price.autowrap_mode = TextServer.AUTOWRAP_OFF
		_price.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_price.add_theme_font_size_override("normal_font_size", 13)
		_price.tooltip_text = "What your team has of what this ship costs at the yard"
		bbox.add_child(_price)
		bbox.move_child(_price, tb.get_index())
		refit_bar = RefitBar.new(self)
		_ui.add_child(refit_bar)
		tb.text = "  PRINT  (T)  "   # the way back is on the strip
	else:
		_button(bbox, "Menu", _to_menu)
	_refresh_lists()
	_no_focus(_ui)
	_set_category(0)
	# First open: Structure with Hull (corridor) in hand, so the first click
	# grows the frame. Returning players get the part they last held.
	var last_tool := str(_cfg_get("last_tool", ""))
	if last_tool != "" and Defs.MODULES.has(last_tool) and str(_cfg_get("last_saved", "")) != "" and not "--builder-cold" in OS.get_cmdline_user_args():
		tool = last_tool
	_set_tool(tool)
	_set_seat(seat, false)
	_set_facing(facing)
	_set_layer(0)
	_set_paint("shade", 0)


## Buttons never take keyboard focus: keys belong to the editor.
func _no_focus(n: Node) -> void:
	if n is BaseButton:
		n.focus_mode = Control.FOCUS_NONE
	for c in n.get_children():
		_no_focus(c)


func _panel(pos: Vector2, min_size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = pos
	p.custom_minimum_size = min_size
	_ui.add_child(p)
	return p


func _title(box: Node, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	l.modulate = Color(0.55, 0.75, 1.0, 0.8)
	box.add_child(l)
	return l


## A named group of tools: "VIEW  [Top] [Front] [Side]".
func _tool_group(box: Node, title: String) -> HBoxContainer:
	var g := HBoxContainer.new()
	g.add_theme_constant_override("separation", 3)
	box.add_child(g)
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(0.62, 0.72, 0.88))
	g.add_child(l)
	return g


## A toggle that says its state on itself: "Skin (K): ON", lit while on.
var _toggles: Array[CheckBox] = []
var _no_icon := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))


func _toggle(box: Node, text: String, on: bool, cb: Callable) -> CheckBox:
	var c := _check(box, text, on, cb)
	c.focus_mode = Control.FOCUS_NONE
	c.add_theme_font_size_override("font_size", 13)
	c.set_meta("name", text)
	# The word says the state; an empty tick box only pushed it aside.
	for k in ["checked", "unchecked", "radio_checked", "radio_unchecked", "checked_disabled", "unchecked_disabled", "radio_checked_disabled", "radio_unchecked_disabled"]:
		c.add_theme_icon_override(k, _no_icon)
	c.add_theme_constant_override("h_separation", 0)
	c.alignment = HORIZONTAL_ALIGNMENT_CENTER
	# As wide as "OFF" from the start: a switch never moves its neighbours.
	c.text = text + ": OFF"
	(func(): c.custom_minimum_size.x = maxf(c.custom_minimum_size.x, c.get_combined_minimum_size().x)).call_deferred()
	_toggles.append(c)
	return c


## Runs every frame too: lessons switch toggles without a signal.
func _sync_toggles() -> void:
	var rare_on := 0
	for c in _toggles:
		var t: String = "%s: %s" % [c.get_meta("name"), "ON" if c.button_pressed else "OFF"]
		if c.text != t:
			c.text = t
			for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
				c.add_theme_color_override(k, Color("8ccbff") if c.button_pressed else Color(0.72, 0.75, 0.8))
		if c.button_pressed and c.get_parent() == _rare_row:
			rare_on += 1
	if _rare_btn:
		var rt := "Less" if _rare_btn.button_pressed else ("More  (%d on)" % rare_on if rare_on > 0 else "More")
		if _rare_btn.text != rt:
			_rare_btn.text = rt


func _check(box: Node, text: String, on: bool, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.add_theme_font_size_override("font_size", 14)
	c.toggled.connect(cb)
	box.add_child(c)
	return c


func _bar(box: Node, title: String, col: Color) -> Array:
	var row := HBoxContainer.new()
	box.add_child(row)
	var l := Label.new()
	l.text = title
	l.custom_minimum_size = Vector2(64, 0)
	l.add_theme_font_size_override("font_size", 13)
	row.add_child(l)
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(90, 10)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = col
	fill.set_corner_radius_all(3)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bg.set_corner_radius_all(3)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_stylebox_override("background", bg)
	row.add_child(b)
	var v := Label.new()
	v.add_theme_font_size_override("font_size", 13)
	v.custom_minimum_size = Vector2(178, 0)
	v.clip_text = true   # a long value must never widen the sheet over the grid
	v.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(v)
	return [b, v]


func _set_bar(key: String, value: float, top: float, text: String) -> void:
	var b: ProgressBar = _bars[key][0]
	b.max_value = maxf(top, 0.001)
	b.value = clampf(value, 0.0, top)
	_shown[key] = value
	b.queue_redraw()
	_bars[key][1].text = text
	_bars[key][1].tooltip_text = text


## A white tick on a bar where it stood before the last change.
func _draw_was(key: String) -> void:
	var b: ProgressBar = _bars[key][0]
	if not _was.has(key) or is_equal_approx(_was[key], _shown.get(key, 0.0)):
		return
	var x := clampf(_was[key] / b.max_value, 0.0, 1.0) * b.size.x
	b.draw_rect(Rect2(x - 2.5, -3.0, 5.0, b.size.y + 6.0), Color(0, 0, 0, 0.8))
	b.draw_rect(Rect2(x - 1.0, -2.0, 2.0, b.size.y + 4.0), Color.WHITE)


func _button(row: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	row.add_child(b)
	return b


## Another tab of parts: what you held stays behind, or the next click would
## build a part you no longer see (cold run of 29 Dec).
func _open_tab(i: int) -> void:
	var held: bool = not _hand_empty and not door_mode
	_set_category(i)
	if held and not (ArrayView.KIT if array_view.kit else tool) in _cat_parts(i):
		_empty_hand()


func _set_category(i: int) -> void:
	_cat = i
	for k in _categories().size():
		if _cat_tabs.has_meta("b%d" % k):
			_cat_tabs.get_meta("b%d" % k).button_pressed = k == i
	for c in _part_grid.get_children():
		_part_grid.remove_child(c)   # at once: the headings count what is in the grid
		c.queue_free()
	_part_buttons.clear()
	var parts := _cat_parts(i)
	_recipe.visible = ArrayView.KIT in parts
	for j in parts.size():
		var t: String = parts[j]
		if HEADINGS.has(t):
			if _part_grid.get_child_count() % 2 == 1:
				_part_grid.add_child(Control.new())
			var hl := Label.new()
			hl.text = HEADINGS[t]
			hl.add_theme_font_size_override("font_size", 11)
			hl.add_theme_color_override("font_color", Color(0.62, 0.7, 0.8))
			_part_grid.add_child(hl)
			_part_grid.add_child(Control.new())
		# A row tile: icon with its size letter, the name, and what it is
		# best for. Two columns: a whole tab fits at 1280 x 720.
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(150, 50)
		b.tooltip_text = "%s\n%s" % [_pname(t), _tip(t)]
		b.pressed.connect(func():
			if t == tool and not _hand_empty and not door_mode and not array_view.kit:   # pressed again: back on the shelf
				_empty_hand()
				_say(EMPTY_HAND)
			else:
				_set_fs(true, _placed_by_hand)
				_set_tool(t))
		b.focus_mode = Control.FOCUS_NONE
		b.button_pressed = t == (ArrayView.KIT if array_view.kit else tool) and not _hand_empty
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 1
		row.offset_right = -3
		row.add_theme_constant_override("separation", 4)
		b.add_child(row)
		var ib := Control.new()
		ib.custom_minimum_size = Vector2(48, 48)
		ib.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ib.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(ib)
		var ic := TextureRect.new()
		ic.texture = _icons.get(t) if t != ArrayView.KIT else RoomArt.tex(ArrayView.KIT)
		if ic.texture == null:   # its room's sign, faint, until the picture is taken: never a bare tile
			ic.texture = _sign_of(t)
			ic.modulate.a = 0.35
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ib.add_child(ic)
		b.set_meta("icon_rect", ic)   # the thumbnail arrives later (_render_icons)
		var sl := Label.new()
		sl.text = size_letter(t, _pname(t))
		sl.visible = t != ArrayView.KIT and _family_sizes(t) > 1   # one size only: the letter says nothing
		sl.add_theme_font_size_override("font_size", 11)
		sl.add_theme_color_override("font_color", Color(0.02, 0.03, 0.05))
		var sst := StyleBoxFlat.new()
		sst.bg_color = Color(0.85, 0.9, 1.0)
		sst.set_corner_radius_all(3)
		sst.content_margin_left = 3
		sst.content_margin_right = 3
		sl.add_theme_stylebox_override("normal", sst)
		sl.position = Vector2(0, 33)
		sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ib.add_child(sl)
		var tv := VBoxContainer.new()
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.add_theme_constant_override("separation", -2)
		row.add_child(tv)
		var nl := Label.new()
		# The tile drops the name's "(...)" part: the line under it says it.
		nl.text = ("%s %s" % [str((j + 1) % 10) if j < 10 else "", _pname(t).get_slice(" (", 0)]).strip_edges()
		nl.add_theme_font_size_override("font_size", 12)
		nl.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98))
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(nl)
		var bl := Label.new()
		bl.text = _best_for(t)
		bl.add_theme_font_size_override("font_size", 11)
		bl.add_theme_color_override("font_color", Color(0.62, 0.7, 0.8))
		bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(bl)
		# Never cut: a long name or line steps its font down to fit.
		for lab: Label in [nl, bl]:
			var fs := lab.get_theme_font_size("font_size")
			while fs > 9 and ThemeDB.fallback_font.get_string_size(lab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > 92.0:
				fs -= 1
			lab.add_theme_font_size_override("font_size", fs)
		b.set_meta("part", t)
		_part_grid.add_child(b)
		_part_buttons[t] = b
	_fill_elsewhere(_categories()[i][0])


static func elsewhere(tab: String) -> Array:
	var out := []
	for e in ELSEWHERE.get(tab, []):
		if e[2].any(func(t): return DesignLib.all_parts() or not DesignLib.is_later(t)) and not out.any(func(o): return o[1] == e[1]):
			out.append(e)
	return out


## On a low screen a gun's card needs the place: the list itself comes first.
func _show_elsewhere() -> void:
	var low := get_viewport().get_visible_rect().size.y < 850.0
	_elsewhere.visible = _elsewhere.get_child_count() > 0 and not (low and _seat_row != null and _seat_row.visible)


## Under the list, always in sight: "Bombs, in Disrupt". A click goes there.
## Nothing stands here for parts that are kept back.
func _fill_elsewhere(tab: String) -> void:
	for c in _elsewhere.get_children():
		_elsewhere.remove_child(c)
		c.queue_free()
	var cats := _categories()
	for e in elsewhere(tab):
		var to := -1
		for k in cats.size():
			if cats[k][0] == e[1] and e[2].any(func(t): return t in cats[k][1]):
				to = k
		if to < 0:
			continue
		var b := Button.new()
		b.custom_minimum_size = Vector2(150, 38)
		b.focus_mode = Control.FOCUS_NONE
		b.modulate = Color(1, 1, 1, 0.62)
		b.tooltip_text = "Opens the tab %s." % e[1]
		b.mouse_entered.connect(func(): b.modulate.a = 1.0)
		b.mouse_exited.connect(func(): b.modulate.a = 0.62)
		b.pressed.connect(_open_tab.bind(to))
		var tv := VBoxContainer.new()
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tv.offset_left = 10
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.add_theme_constant_override("separation", -2)
		b.add_child(tv)
		for line in [[e[0], 12, Color(0.92, 0.94, 0.98)], ["in %s" % e[1], 11, Color(0.62, 0.7, 0.8)]]:
			var l := Label.new()
			l.text = line[0]
			l.add_theme_font_size_override("font_size", line[1])
			l.add_theme_color_override("font_color", line[2])
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tv.add_child(l)
		b.set_meta("to", e[1])
		_elsewhere.add_child(b)
	_show_elsewhere()


var _ship_list: ShipList
var _list_take := Callable()
var _popup_gone := -10   # frame a drop-down closed: the click that closed it does no more


## The pick keeps its look, a press opens the one-page ship list instead.
func _list_button(pick: OptionButton, title: String, take: Callable) -> void:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.tooltip_text = "Every ship on one page: yours first."
	for st in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	b.pressed.connect(func():
		if _ship_list == null:
			_ship_list = ShipList.new()
			_ui.add_child(_ship_list)
			_ship_list.picked.connect(func(n): _list_take.call(n))
		_list_take = take
		_ship_list.open(title, pick, pick.text, _design() if pick == _load_pick else {}))
	pick.focus_mode = Control.FOCUS_NONE
	pick.add_child(b)


func _refresh_lists() -> void:
	var names := DesignLib.names()
	_load_pick.clear()
	for n in names:
		_load_pick.add_item(n)
	var cur_enemy := _enemy_pick.get_item_text(_enemy_pick.selected) if _enemy_pick.item_count > 0 else str(Net.settings.get("enemy_ship", "Ranger"))
	_enemy_pick.clear()
	for n in names:
		_enemy_pick.add_item(n)
	_enemy_pick.selected = maxi(0, names.find(cur_enemy))


func _set_tool(t: String) -> void:
	array_view.kit = false
	if t == ArrayView.KIT:
		_set_tool("aperture")
		array_view.kit = true
		for k in _part_buttons:
			_part_buttons[k].button_pressed = k == t
		_tool_card.text = array_view.kit_card()
		_tool_icon.texture = RoomArt.tex(ArrayView.KIT)
		_facing_title.visible = false
		_facing_row.visible = false
		return
	_hand_empty = false
	tool = t
	if door_mode and _door_box:
		_door_box.set_pressed_no_signal(false)
		door_mode = false
		_hover_door = null
	for k in _part_buttons:
		_part_buttons[k].button_pressed = k == t
	var cats := _categories()
	if not t in cats[_cat][1]:
		for i in cats.size():
			if t in cats[i][1]:
				_set_category(i)
				break
	var fl := DesignLib.facings_for(t)
	if not fl.is_empty() and not facing in fl:
		_set_facing(fl[0])
	_card_say(t)
	_keep_tile_in_sight(t)
	_scatter_note()
	_tool_icon.visible = true
	_tool_icon.texture = _icons.get(t)
	_preview_sig = ""
	# Seat and facing rows only for the parts that use them.
	var gun := DesignLib.is_weapon(t)
	if _seat_row:
		_seat_title.visible = gun
		_seat_row.visible = gun
		_show_elsewhere()
		_seat_say.visible = gun
		_say_seat()
		_name_facing(t)
		_facing_title.visible = _faces(t)
		_facing_row.visible = _faces(t)
	if _arcs:
		_draw_arcs()
	# Picking a part changes nothing on the ship: YOU HOLD says what it is,
	# the status line stays for what happens (vision 2026-12-19).
	_say("")


var _hand_title: Label
var _seat_say: Label
var _speed_more: Label
var _sheet_btn: Button
var _sheet_open := false


## Doors in the hand, or the part again: what a click makes is what the
## panel shows and what is lit (hand play 2026-12-23).
func _show_hand() -> void:
	if _hand_title == null:
		return
	if not door_mode:
		_set_tool(tool)
		return
	for k in _part_buttons:
		_part_buttons[k].button_pressed = false
	_tool_icon.visible = false
	_tool_card.text = "[b]Doors[/b]\nClick a wall for a door, the middle of a room for a ladder hatch. Right-click removes. D: back to parts."
	_show_elsewhere.call_deferred()
	for n in [_seat_title, _seat_row, _seat_say, _facing_title, _facing_row]:
		if n:
			n.visible = false


func _parts_mode() -> void:
	if door_mode and _door_box:
		_door_box.button_pressed = false


## Why gunner seats pay (weapons and vision, 24 Dec): said once the pilot's
## scatter has reached its cap, whatever size that is.
const SCATTER := "Pilot guns scatter on a ship this big: add gunner seats."


## Is that true for this gun, fired from this seat, on the ship as it stands?
## Homing missiles steer themselves, a harpoon flies straight.
func _scatters(t: String, s: String) -> bool:
	if s != "helm" or not DesignLib.scatters(t):
		return false
	return is_equal_approx(Defs.helm_scatter(_owner.values().filter(func(a): return not cells[a][4]).size()), Defs.HELM_SPREAD_MAX)


## The same words on the card of the gun in the hand.
func _scatter_note() -> void:
	if _tool_card == null:
		return
	var say := "[color=#f0e442]%s[/color]" % SCATTER
	var was := _tool_card.text
	var bare := was.replace("\n" + say, "").replace(say, "")
	var want := bare
	if not _hand_empty and not door_mode and not array_view.kit and _scatters(tool, seat):
		want = bare + ("" if bare.ends_with("\n") else "\n") + say
	if want != was:
		_tool_card.text = want


func _set_seat(s: String, pick := true) -> void:
	seat = s
	if _tool_card and not _hand_empty and not array_view.kit and DesignLib.is_weapon(tool):
		_card_say(tool)   # who fires it decides where it can shoot
	_scatter_note()
	for k in _seat_buttons:
		_seat_buttons[k].button_pressed = k == s
	_say_seat()
	if not pick:
		return
	if not DesignLib.is_weapon(tool):
		_set_tool("laser")
	_say("New weapons go to: " + DesignLib.SEAT_NAMES[s] + (". Big ships want gunner seats." if s == "helm" else "."))


## Under P 1 2 3 4: who that is, and that a gunner's gun is silent when you
## fly alone (first-timer round, 24 Dec).
func _say_seat() -> void:
	if _seat_say:
		_seat_say.text = "The pilot fires it: turn the ship to aim." if seat == "helm" else "%s fires it. Fly alone and nobody does." % DesignLib.SEAT_NAMES[seat].capitalize()


## IN YOUR HAND: name, size, cost, numbers, what it does, what beats it.
static func _help(t: String) -> String:
	return Keybinds.fmt(str(PART_HELP.get(t, "")).replace("{parts}", str(Defs.MODULES.jump.jump)))


## All a tile's tooltip says of the part.
static func _tip(t: String) -> String:
	return "\n".join([weapon_effect(t), use_line(t), beats_line(t)]) if use_line(t) != "" else _help(t)


func _card_say(t: String) -> void:
	var def: Dictionary = Defs.MODULES[t]
	var sz := DesignLib.footprint(t)
	var facts := ["%d x %d%s" % [sz.x, sz.z, (" x %d" % sz.y) if sz.y > 1 else ""], "%d HP" % def.hp, "value %d" % DesignLib.part_value(t)]
	if def.get("cp", 0) > 0:
		facts.append("%d CP" % def.cp)
	if DesignLib.power_draw(t) > 0.0:
		facts.append("power\u00a0%.0f\u00a0per\u00a0min" % DesignLib.power_draw(t))
	if sz == Vector3i.ONE and facts.size() > 4:   # one cell shows on the grid; the line stays one line
		facts.pop_front()
	# Short screens: the help text's first sentence only (the tile says what
	# it is best for, the tooltip has the rest), so a whole tab of tiles fits.
	var help := _help(t)
	if get_viewport().get_visible_rect().size.y < 850.0 and _weapon_facts(t) != "":
		help = ""
	elif get_viewport().get_visible_rect().size.y < 850.0:
		help = help.get_slice(". ", 0).trim_suffix(".") + "."
	if Defs.MODULES.get(t, {}).has("bay"):   # what it does, how you start it, what beats it
		help = Keybinds.fmt(PART_HELP[t] + "\n" + bay_start()) + "\n[color=#%s]BEATS IT: %s[/color]" % [WARN.to_html(false), DroneReach.beats(Defs.MODULES[t].bay)]
	elif use_line(t) != "":   # the same three lines
		help = "%s\n[color=#%s]%s[/color]" % [use_line(t), WARN.to_html(false), beats_line(t)]
	elif beats_line(t) != "":
		help = (help + "\n" if help != "" else "") + "[color=#%s]%s[/color]" % [WARN.to_html(false), beats_line(t)]
	_tool_card.text = "[b]%s[/b]\n[color=#9aa6b8]%s[/color]\n%s%s" % [_pname(t), "  ".join(facts), _weapon_facts(t, seat) if use_line(t) == "" else _weapon_facts(t, seat).replace("#f0e442", "#e8edf5"), help]


## A thruster's arrows are the way it pushes, not the way its nozzle points.
func _name_facing(t: String) -> void:
	var small: bool = Defs.MODULES[t].get("side_nozzle", false)
	var push: bool = DesignLib.has_nozzle(t) and not small
	_facing_title.text = "IT PUSHES\nYOU (F)" if push else ("ITS SIDE\nNOZZLE (F)" if small else "IT FACES\n(F)")
	for f in _facing_buttons:
		_facing_buttons[f].tooltip_text = ("Pushes the ship " + {"": "forward", "front": "forward", "back": "back"}.get(f, f)) if push else (
			"In the middle: forward, or the nearest free way. At the sides: outward. Pilot guns: forward." if f == "" else "Faces " + f)


func _set_facing(f: String) -> void:
	facing = f
	for k in _facing_buttons:
		_facing_buttons[k].button_pressed = k == f
	_preview_sig = ""


func _set_layer(l: int) -> void:
	layer = clampi(l, -MAX_BOUNDS.y, MAX_BOUNDS.y)
	_say(_door_summary() if door_mode else "")   # news from another deck is old news
	if layer != 0 and not _side_open:
		_side_open = true   # another deck: the side view opens and stays
		_relayout.call_deferred()
	_layer_label.text = DesignLib.deck_name(layer)
	_name_deck_bar()
	_place_camera()
	_rebuild()
	if _side:
		_side.queue_redraw()


## Paint is on the outside: after a paint click the 3D picture closes the
## hull so you see it, and opens again once the mouse is back on the grid
## (the cut-open picture showed almost none of it, 2026-12-23).
var _paint_peek := false
var _ship_mid := 0.0


func _set_peek(on: bool) -> void:
	if _paint_peek == on:
		return
	_paint_peek = on
	_rebuild()


func _refuse(at: Vector3i) -> void:
	_refused_at = at


func _say_paint() -> void:
	_set_peek(true)
	_say("Paint: %s, %s. Hull and armour change, your team colour stays." % [
		str(DesignLib.PAINT_SHADES[int(paint.shade)][0]).to_lower(), str(DesignLib.PAINT_PATTERNS[int(paint.pattern)]).to_lower()])


func _set_paint(key: String, v: int) -> void:
	if int(paint.get(key, -1)) != v:
		var np := paint.duplicate()
		np[key] = v
		_do_op({"op": "paint", "paint": np})
	for i in _shade_buttons.size():
		_shade_buttons[i].button_pressed = paint.shade == i
	for i in _pattern_buttons.size():
		_pattern_buttons[i].button_pressed = paint.pattern == i
	_mats.clear()
	if not cells.is_empty():
		_rebuild()


## Side strip height for the decks it shows.
func _side_height() -> float:
	if _side_folded():
		return SIDE_FOLD_H
	var g := _side_geom()
	var h: float = g.top + g.rows * _side_row + 8.0
	# A lesson card in the side view's place gets the room it needs.
	if _guide != null and _guide.active() and _guide.has_method("side_card_height"):
		h = maxf(h, _guide.side_card_height())
	return h


## Lays the work area out for the window: toolbar (wraps), grid or 3D view,
## status line, side strip, bottom bar, top to bottom; nothing overlaps the
## ship (QA round 3 at 1280 x 720 and 1366 x 768).
func _relayout() -> void:
	if _layout_busy or _top_panel == null or _ed == null:
		return
	_layout_busy = true
	var vs := get_viewport().get_visible_rect().size
	_side_row = 19.0 if vs.y >= 850.0 else 16.0
	# The sheet grows past its 380 px when its content needs it: measure it,
	# so the status line never runs under it (seen 2026-12-18).
	var right_w := maxf(400.0, (_right_panel.get_combined_minimum_size().x + 20.0) if _right_panel else 400.0)
	var left_w := 350.0
	_top_panel.offset_right = -right_w
	_ed.offset_right = -right_w
	if build3d:
		_vp3d_box.offset_right = -right_w
	_top_panel.offset_bottom = 10.0 + _top_panel.get_combined_minimum_size().y
	var top_y: float = _top_panel.offset_bottom + 6.0
	var sh := _side_height()
	var side_bottom := -58.0
	if refit_bar and refit_bar.visible:
		refit_bar.offset_left = left_w + 2.0
		refit_bar.offset_right = left_w + 2.0 + minf(620.0, vs.x - left_w - right_w - 4.0)
		refit_bar.offset_bottom = side_bottom
		refit_bar.offset_top = side_bottom - refit_bar.get_combined_minimum_size().y
		side_bottom = refit_bar.offset_top - 4.0
	_side.offset_left = left_w + 2.0
	_side.offset_right = left_w + 2.0 + minf(620.0, vs.x - left_w - right_w - 4.0)
	_side.offset_bottom = side_bottom
	_side.offset_top = side_bottom - sh
	_status.offset_left = left_w
	_status.offset_right = -right_w
	_status.offset_bottom = side_bottom - sh - 4.0
	# Two lines when the message would not fit on one (narrow screens).
	var sw := vs.x - left_w - right_w - 20.0
	var tw := ThemeDB.fallback_font.get_string_size(_status.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	_status.offset_top = _status.offset_bottom - (42.0 if tw > sw else 24.0)
	_ed.offset_top = top_y
	_ed.offset_bottom = _status.offset_top - 4.0
	if build3d:
		_vp3d_box.offset_top = _ed.offset_top
		_vp3d_box.offset_bottom = _ed.offset_bottom
	else:
		# Short laptop screens: a smaller preview keeps CHECKS and PAINT in
		# view without scrolling (QA round 6, 1366x768).
		_vp3d_box.custom_minimum_size = Vector2(360, (250.0 if vs.y >= 850.0 else 180.0) + (0.0 if _sheet_open else 90.0))   # the folded sheet leaves the ship more room
	_side.queue_redraw()
	_ed.queue_redraw()
	_layout_busy = false


## "1 cell", "2 cells".
func _count(n: int, one: String, many := "") -> String:
	return "%d %s" % [n, one if n == 1 else (many if many != "" else one + "s")]


var _refused_at = null   # the cell a refusal on the status line is about


## A press that is refused: why, and the sound every refusal has.
func _no(t: String) -> void:
	_say(t)
	Sfx.refused()


func _say(t: String, two_lines := false) -> void:
	_ed_dirty = true
	_refused_at = null
	if _status:
		_status.tooltip_text = t
		_status.text = _fit_status(t, two_lines)
		_relayout()


## The status line is one line: as many whole sentences as fit (the full
## message stays in its tooltip). A first sentence too long for one line
## still shows whole, on two.
func _fit_status(t: String, two_lines := false) -> String:
	var vs := get_viewport().get_visible_rect().size
	var right_w := maxf(400.0, (_right_panel.get_combined_minimum_size().x + 20.0) if _right_panel else 400.0)
	var sw := vs.x - 350.0 - right_w - 20.0
	var font := ThemeDB.fallback_font
	var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	if tw <= sw or (two_lines and tw <= sw * 1.8):
		return t   # two_lines: a line that says where to go next keeps both sentences (Save)
	var out := ""
	var first: String = t.get_slice(". ", 0)
	if font.get_string_size(first, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > sw:
		# One sentence too long for the line: end it at the last comma or
		# colon that fits (no ellipsis), so the line still says something whole.
		# Prefer a cut past half the line; else the longest cut that fits.
		var best := ""
		var any := ""
		var depth := 0   # never cut inside brackets (vision 2026-12-19)
		for i in first.length():
			if first[i] == "(":
				depth += 1
			elif first[i] == ")":
				depth = maxi(0, depth - 1)
			if depth == 0 and first[i] in [",", ":"]:
				var w := font.get_string_size(first.substr(0, i) + ".", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
				if w <= sw:
					any = first.substr(0, i) + "."
					if w > sw * 0.5:
						best = any
		if best == "":
			best = any
		if best != "":
			return best
	for part in t.split(". "):
		var sentence: String = part if part.ends_with(".") or part.ends_with("!") or part.ends_with("?") else part + "."
		var cand: String = sentence if out == "" else out + " " + sentence
		if out != "" and font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > sw:
			break
		out = cand
	return out


func _design() -> Dictionary:
	var list := []
	var keys := cells.keys()
	keys.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and (a.z < b.z or (a.z == b.z and a.x < b.x))))
	for p in keys:
		var e: Array = cells[p]
		list.append([e[0], p.x, p.y, p.z, e[1], e[2], e[3], e[4]])
	var dk: Array = doors.keys()
	dk.sort()
	return DesignLib.normalize({"name": design_name.strip_edges(), "from": _from, "note": note, "cells": list, "paint": paint.duplicate(),
		"doors": Doorways.to_list(dk)})


## Ship info and checks are rebuilt once per frame at most (drag-painting
## a big ship used to run every check per cell: builder lag, G v0.14).
func _refresh_info() -> void:
	_info_dirty = true


## What this frame still needs to be a ship at all: ["reactor", "thrusters"].
func _lacks() -> Array[String]:
	var d := _design()
	var out: Array[String] = []
	for m in DesignLib.must_haves(d.cells, DesignLib.check(d).issues).slice(0, 3):
		if not m[1]:
			out.append(str(m[0]).to_lower())
	return out


## CREW NEEDED beside the class; people = your team in a match, else 0.
func _say_crew(need: Dictionary, a_ship: bool, alone: String, people: int) -> void:
	var many := CrewNeed.too_many(need, people)
	_crew_label.visible = a_ship and need.n > 0
	_crew_label.text = CrewNeed.head(need) if many == "" else many
	_crew_label.tooltip_text = (CrewNeed.jobs(need) + "\n" + alone).strip_edges()
	_crew_label.add_theme_font_size_override("font_size", 15 if many == "" else 13)
	_crew_label.add_theme_color_override("font_color", WARN if many != "" else Color(0.9, 0.94, 1.0))
	_class_bar.visible = a_ship and many == ""   # the long line needs its room


## "Size 9. CORVETTE from 11: guns and shields add to it." nxt = "Corvette at 11".
static func class_line(score: int, nxt: String) -> String:
	if nxt == "":
		return "Size %d, the biggest class there is." % score
	return "Size %d%s. %s from %s: guns and shields add to it." % [score, ", the smallest there is" if score < int(DesignLib.CLASSES[-1][1]) else "", nxt.get_slice(" at ", 0).to_upper(), nxt.get_slice(" at ", 1)]


func _show_class_tip() -> void:
	if not _class_next.visible:
		return
	_class_tip.visible = true
	_class_tip.reset_size()
	_class_tip.global_position = Vector2(_right_panel.get_global_rect().position.x - _class_tip.size.x - 8.0, _class_badge.get_global_rect().position.y)


static func class_why(st: Dictionary) -> String:
	return "The class comes from size: 1 for each Command Point (CP) your parts need, 1 for each %d power they use in a minute.\nThis ship: %d CP and %d power.\nGuns, shields, control rooms, scanners and mining lasers add to it. Cockpit, reactors, thrusters, storage and corridors do not." % [roundi(1.0 / DesignLib.CLASS_POWER_WEIGHT), st.cp_used, st.power_used]


func _refresh_info_now() -> void:
	_info_dirty = false
	_ed_dirty = true
	if _stats == null:
		return
	_scatter_note()
	var d := _design()
	var st := DesignLib.stats(DesignLib.flying(d))   # the numbers of the ship you will fly
	var ck := DesignLib.check(d)
	# A frame without cockpit, reactor or thrusters is not a ship: the line says
	# what is missing instead of a class (vision cold run 2026-12-18).
	var lacks := _lacks()
	if not in_match:   # yellow is the next step: not while it can't fly, nor while a lesson points elsewhere
		main_button(_test_btn, lacks.is_empty() and not (_guide and _guide.active() and not _guide.at_test()))
	if lacks.is_empty():
		_class_badge.text = str(st["class"]).to_upper() + "  "
		_class_badge.add_theme_font_size_override("font_size", 22)
		_class_bar.visible = true
	else:
		_class_badge.text = "NOT A SHIP YET: needs " + ", ".join(lacks)
		_class_badge.add_theme_font_size_override("font_size", 15)
		_class_bar.visible = false
	_say_crew(st.crew, lacks.is_empty(), DesignLib.alone(d.cells), CrewNeed.people(in_match.arena, int(in_match.me().get("team", -1))) if in_match != null else 0)
	var next_at := 0.0
	var prev_at := 0.0
	for k in DesignLib.CLASSES:
		if float(k[1]) > st.class_score:
			next_at = float(k[1])
		else:
			prev_at = maxf(prev_at, float(k[1]))
	_class_bar.min_value = prev_at
	_class_bar.max_value = next_at if next_at > 0.0 else maxf(st.class_score, prev_at + 1.0)
	_class_bar.value = st.class_score
	# Plain words first; the formula is in the tooltip (QA builder-learn #14).
	var nxt := str(st.class_hint).trim_prefix("next: ")
	_class_note.text = "Size %d, from the power it uses and the Command Points it needs.%s" % [st.class_score,
		(" A %s from size %s." % [nxt.get_slice(" at ", 0), nxt.get_slice(" at ", 1)]) if nxt != "" else ""]
	_class_note.tooltip_text = "Size score %d = power %d per min x %s + Command Points %d. %s" % [st.class_score, st.power_used, str(DesignLib.CLASS_POWER_WEIGHT), st.cp_used, st.class_hint]
	_class_note.mouse_filter = Control.MOUSE_FILTER_PASS
	# Under the word, on the first screen: a newcomer built bridge and reactors
	# and stayed a SHUTTLE without a word why (cold run of 29 Dec).
	_class_next.visible = lacks.is_empty() and str(st["class"]) != "Base"
	_class_next.text = class_line(int(st.class_score), nxt)
	var why := class_why(st)
	(_class_tip.get_child(0) as Label).text = why
	if _acts != _shown_acts:   # a new change: the bars mark what they showed before it
		_shown_acts = _acts
		_was = {} if _undo.is_empty() else _shown.duplicate()
	var gun := GunSum.of(DesignLib.flying(d).cells)
	_set_bar("guns", gun.dps, GUNS_TOP, GunSum.head(gun).get_slice(", on shields", 0))
	# Its own row: beside the bar the line ended in dots at 1280 (vision, 29 Dec).
	_guns_more.text = ("on shields %s damage/s" % Items.num(roundi(gun.shield))) if gun.dps > 0.0 else ""
	if _sheet_open and GunSum.more(gun) != "":
		_guns_more.text += "\n" + GunSum.more(gun)
	_guns_more.visible = _guns_more.text != ""
	_set_bar("speed", st.top_speed, 50.0, ("%.0f m/s, boost %.0f%s" % [st.top_speed, st.boost_speed, (" for %.1f s" % st.boost_burst) if st.boost_burst > 0.0 else ""]) if st.get("boost_speed", 0.0) > st.top_speed else "%.0f m/s, no boost" % st.top_speed)
	_speed_more.text = "back %.0f, side %.0f m/s  " % [st.back_speed, st.side_speed]
	_set_bar("turn", st.turn_deg, 100.0, "%.0f deg/s" % st.turn_deg)
	_set_bar("shield", st.shield, 3000.0, "%d HP, %s" % [st.shield, _count(st.count.get("shield", 0), "arc")])
	_set_bar("hull", st.hp, 30000.0, "%d HP" % st.hp)
	# What guns, shields and machines use: "Power 0 per min" beside two reactors
	# read as if they made none (cold run, 29 Dec).
	_set_bar("power", st.power_used, 600.0, "%d power per min" % st.power_used)
	_bars.power[0].get_parent().visible = st.power_used > 0
	_bars.power[0].get_parent().tooltip_text = "Guns, shields and machines, all running. Flying needs batteries too."
	var guns := []
	for s in DesignLib.SEAT_ORDER:
		if st.guns.has(s):
			guns.append("[color=#%s]%s[/color]: %s" % [SEAT_COLORS[s].to_html(false), DesignLib.SEAT_NAMES[s], _count_parts(st.guns[s])])
	if st.ghosts > 0:
		var pl := []
		for t in st.planned:
			for k in st.planned[t]:
				pl.append(t)
		guns.append("[color=#9fb4d0]Planned (ghosts, not built)[/color]: " + _count_parts(pl))
	if st.guns.is_empty():
		guns.push_front("No weapons")
	_stats.text = "%.0f m long, %.0f m wide, %s\nValue [b]%s[/b]   %s, %s%s\n%s" % [
		st.length_m, st.width_m, _count(st.tiles, "cell"), Items.num(st.value),
		_count(st.doors, "door"), _count(st.hatches, "deck hatch", "deck hatches"),
		("\nRespawn: " + DesignLib.respawn_line(d)) if DesignLib.respawn_line(d) != "" else "", "\n".join(guns)]
	if DesignLib.pilot_volleys(d.cells) > 0:   # a rule of the game, so a number, never a warning (vision 23 Dec)
		_stats.text += "\nPilot guns: %d volleys per battery" % DesignLib.pilot_volleys(d.cells)
	_cp_label.text = "Command Points: needs %d CP, full crew gives %d" % [st.cp_cost, st.cp_supply]
	_cp_bar.max_value = maxf(st.cp_supply, st.cp_cost)
	_cp_bar.value = st.cp_cost
	_cp_bar.modulate = WARN if st.cp_cost <= st.cp_supply else BAD_COLOR
	_fill_systems()
	if _about:
		_about.text = AsDesigned.note_of(d)
		_about.visible = _about.text != ""
		_weak.text = AsDesigned.weakness(_about.text)   # stays when the rest folds (vision, 29 Dec)
		_weak.visible = _weak.text != ""
	_fold_sheet()
	var parted := AsDesigned.split(ck.issues, _from)
	_as_designed = parted[1]
	_issues = _merge_twins(_storage_fix(_name_skin(parted[0])))
	_musts = DesignLib.must_haves(d.cells, _issues)
	if _focus_issue >= _issues.size():
		_focus_issue = -1
	if _must:
		_must.queue_redraw()
	_fill_checks()
	_refresh_decks()


## Part types in words, repeats counted (vision 2026-12-23): "4 cheap lasers",
## "2 laser S, cannon M". A size letter stays a capital and takes no plural.
func _count_parts(types: Array) -> String:
	var n := {}
	for t in types:
		n[t] = int(n.get(t, 0)) + 1
	var out := []
	for t in n:
		var w := _pname(t)
		var sized := w.length() > 2 and w[-2] == " "
		w = w.left(-1).to_lower() + w[-1] if sized else w.to_lower()
		if n[t] > 1:
			w = "%d %s%s" % [n[t], w, "" if sized or w.ends_with("s") else "s"]
		out.append(w)
	return ", ".join(out)


# --- The grid editor (Cosmoteer style, top-down, front up) ---------------------------

## Screen position (editor coordinates) of cell (0, 0).
func _ed_origin() -> Vector2:
	return _ed.size * 0.5 + _ed_pan


## Global screen position of a cell's centre (for clicks in the self test).
func _ed_screen(p: Vector3i) -> Vector2:
	return _ed.global_position + _ed_origin() + _view_xy(p) * _ed_cs


## A cell's place on the sheet you look at (grid units).
func _view_xy(p: Vector3i) -> Vector2:
	match view_axis:
		1: return Vector2(p.x, -p.y)
		2: return Vector2(p.z, -p.y)
	return Vector2(p.x, p.z)


## The cell under a sheet point on the current slice.
func _view_cell(g: Vector2) -> Vector3i:
	match view_axis:
		1: return Vector3i(roundi(g.x), -roundi(g.y), slice_z)
		2: return Vector3i(slice_x, -roundi(g.y), roundi(g.x))
	return Vector3i(roundi(g.x), layer, roundi(g.y))


## Screen rect of a footprint on the current sheet.
func _view_rect(a: Vector3i, sz := Vector3i.ONE) -> Rect2:
	var o := _ed_origin()
	match view_axis:
		1: return Rect2(o + (Vector2(a.x, -(a.y + sz.y - 1)) - Vector2(0.5, 0.5)) * _ed_cs, Vector2(sz.x, sz.y) * _ed_cs)
		2: return Rect2(o + (Vector2(a.z, -(a.y + sz.y - 1)) - Vector2(0.5, 0.5)) * _ed_cs, Vector2(sz.z, sz.y) * _ed_cs)
	return _cell_rect(a, sz)


## Does a footprint cut the slice you edit?
func _in_slice(a: Vector3i, sz: Vector3i, off := 0) -> bool:
	match view_axis:
		1: return slice_z + off >= a.z and slice_z + off < a.z + sz.z
		2: return slice_x + off >= a.x and slice_x + off < a.x + sz.x
	return layer + off >= a.y and layer + off < a.y + sz.y


func _step_slice(d: int) -> void:
	match view_axis:
		1:
			slice_z = clampi(slice_z - d, -MAX_BOUNDS.z, MAX_BOUNDS.z)
			_say("Row %d, %s." % [slice_z, "toward the bow" if d > 0 else "toward the stern"])
			_name_deck_bar()
			_rebuild()
		2:
			slice_x = clampi(slice_x + d, -MAX_BOUNDS.x, MAX_BOUNDS.x)
			_say("Column %d, %s." % [slice_x, "toward the right" if d > 0 else "toward the left"])
			_name_deck_bar()
			_rebuild()
		_:
			_set_layer(layer + d)


func _set_view(v: int) -> void:
	view_axis = v
	if v == 1:
		slice_z = _fullest(1)
	elif v == 2:
		slice_x = _fullest(2)
	_name_deck_bar()
	_fit_btn = Rect2()
	for i in _view_buttons.size():
		_view_buttons[i].button_pressed = i == v
	match v:
		1:
			_cam_yaw = PI
			_cam_pitch = 0.3
			_say("From the front: you build on one row across the ship. Q / E: other row.")
		2:
			_cam_yaw = PI * 0.5
			_cam_pitch = 0.3
			_say("From the right side: you build on one column. Q / E: other column.")
		_:
			_cam_yaw = 0.6
			_cam_pitch = 0.72
			_say("Deck plan: one deck from above. Q / E: other deck.")
	_place_camera()
	_ed_fit()
	_rebuild()


## Zoom and pan so the whole ship fits the grid.
const FIT_RING := 2.0


## A ship that was all in the picture stays so when the builder changes its own
## window: another deck, the side view, a gun's reach bar, a taller card. What the
## person did (a wheel turn, a drag, a part built past the edge) stays theirs.
## A click must land on the spot one was looking at, so nothing the hand or a card
## does moves the drawing (the judge as a stranger, 30 Dec: picking the laser
## pushed the ship 21 px up, and GUN HERE lay on the reactor).
var _win_was := []
var _mid_was := Vector2.INF   # the middle of the grid on the screen
var _mid_win := Vector2.ZERO
var _whole_seen := false
var _fit_was := []   # zoom and place of the last fit: still the same = nobody moved it since


func _keep_in_view() -> void:
	var win := [layer, view_axis, _guide.steps.size() if _guide and _guide.active() else 0, get_viewport().get_visible_rect().size]
	if win != _win_was and not _win_was.is_empty():
		var was := [_ed_cs, _ed_pan]
		if _whole_seen and not _ship_in_view():
			_ed_fit()
		elif was == _fit_was and win[2] != _win_was[2]:   # a lesson ends or begins: the ship takes the room it leaves
			_ed_fit()
			if _ed_cs < was[0] * 1.12:
				_ed_cs = was[0]
				_ed_pan = was[1]
				_fit_was = was
		_ed_dirty = true
	_win_was = win
	_whole_seen = _ship_in_view()


## The grid got another size because a card or a line beside it grew: what is
## drawn stays where it is on the screen.
func _hold_still() -> void:
	var mid := _ed.get_global_rect().get_center()
	var win := get_viewport().get_visible_rect().size   # another window: everything moves
	if _mid_was != Vector2.INF and mid != _mid_was and _fitted and win == _mid_win:
		var untouched: bool = [_ed_cs, _ed_pan] == _fit_was
		_ed_pan += _mid_was - mid
		if untouched:
			_fit_was = [_ed_cs, _ed_pan]
		_ed_dirty = true
	_mid_was = mid
	_mid_win = win


func _reach_bar() -> bool:   # wherever the mouse is: the view must not jump as it comes and goes
	return not _hand_empty and not door_mode and RangeLine.reach(tool) > 0.0


## The part of the grid that nothing of the builder's covers.
func _free_view() -> Rect2:
	var top := _hover_y()
	return Rect2(0, top, _ed.size.x, _ed.size.y - top - _foot_room())


## The key hints, or the bar with the reach of the gun in hand.
func _foot_room() -> float:
	return RangeLine.H + RangeLine.ROW + 8.0 if _reach_bar() else 52.0


func _ship_in_view() -> bool:
	if view_axis != 0:
		return true
	var box := Rect2()
	for q: Vector3i in _owner:
		var r := _cell_rect(Vector3i(q.x, layer, q.z))
		box = r if box.size == Vector2.ZERO else box.merge(r)
	var see := _free_view()
	return see.size.y <= 0.0 or see.encloses(box)


func _refit_after_layout() -> void:
	_relayout()
	await get_tree().process_frame
	await get_tree().process_frame
	_ed_fit()
	_ed_dirty = true


func _ed_fit() -> void:
	if _ed == null or _ed.size.x < 10.0:
		return
	# Fit to the ship plus FIT_RING free cells to build into (vision
	# 2026-12-19: start closer). Never refits by itself while you build:
	# only on open, load, sheet change, the side view opening or folding,
	# and Home / the edge offer.
	var lo := Vector2(-2, -3) if view_axis == 0 else Vector2(-2, -2)
	var hi := Vector2(2, 3) if view_axis == 0 else Vector2(2, 2)
	for p in _owner:
		var v := _view_xy(p)
		lo = Vector2(minf(lo.x, v.x - FIT_RING), minf(lo.y, v.y - FIT_RING))
		hi = Vector2(maxf(hi.x, v.x + FIT_RING), maxf(hi.y, v.y + FIT_RING))
	var span := hi - lo + Vector2.ONE
	# Room at the top for a guide card (Build School or START HERE).
	var top := maxf(_hover_y(), 152.0 + 34.0 if _first_steps_left() > 0 and not (_guide and _guide.active()) and view_axis == 0 else 0.0)   # + FRONT under the card
	# And at the foot for the key hints, where the cursor card docks.
	# (always with room for the reach bar: it comes with every gun picked)
	var foot := maxf(_foot_room(), RangeLine.H + RangeLine.ROW + 8.0)
	_ed_cs = clampf(minf(_ed.size.x / span.x, (_ed.size.y - top - foot) / span.y), 6.0, 56.0)
	_ed_pan = -(lo + hi) * 0.5 * _ed_cs + Vector2(0, (top - foot) * 0.5)
	_fit_was = [_ed_cs, _ed_pan]


## Deck buttons: every deck the ship uses, plus one free deck above and below.
func _refresh_decks() -> void:
	if _deck_buttons == null:
		return
	var lo := mini(layer, 0)
	var hi := maxi(layer, 0)
	for p in _owner:
		lo = mini(lo, p.y)
		hi = maxi(hi, p.y)
	lo = maxi(lo - 1, -MAX_BOUNDS.y)
	hi = mini(hi + 1, MAX_BOUNDS.y)
	var want := []
	for y in range(hi, lo - 1, -1):
		want.append(y)
	var have := _deck_buttons.get_children().map(func(b): return b.get_meta("deck"))
	if have != want:
		for c in _deck_buttons.get_children():
			c.queue_free()
			_deck_buttons.remove_child(c)
		for y in want:
			var b := Button.new()
			b.set_meta("deck", y)
			b.toggle_mode = true
			b.focus_mode = Control.FOCUS_NONE
			b.text = ("+%d" % y) if y > 0 else ("CREW" if y == 0 else str(y))
			b.add_theme_font_size_override("font_size", 13)
			b.tooltip_text = DesignLib.deck_name(y)
			b.pressed.connect(_set_layer.bind(y))
			_deck_buttons.add_child(b)
	for b in _deck_buttons.get_children():
		b.button_pressed = b.get_meta("deck") == layer
		var used := false
		for p in _owner:
			if p.y == b.get_meta("deck"):
				used = true
				break
		b.modulate = Color(1, 1, 1, 1.0 if used or b.get_meta("deck") == layer else 0.5)
		var y: int = b.get_meta("deck")
		var probs := 0
		for it in _issues:
			if it.cells.any(func(q): return q is Vector3i and q.y == y):
				probs += 1
		# Warning sign + count on other decks (vision cold run 2026-12-18).
		b.text = (("+%d" % y) if y > 0 else ("CREW" if y == 0 else str(y))) + (" ⚠%d" % probs if probs > 0 and y != layer else "")
		b.tooltip_text = "%s%s" % [DesignLib.deck_name(y), ("\n%d %s marked on this deck" % [probs, "problem" if probs == 1 else "problems"]) if probs > 0 else ""]


func _editor_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _key_rect.has_point(event.position):
		_key_pin = not _key_pin
		_ed.queue_redraw()
		return
	_ed_dirty = true
	if event is InputEventMouseMotion:
		_set_peek(false)
		if _ed_drag == 3:
			_ed_pan += event.relative
		if _ed_drag == 6:
			part_move.drag(event.position)
		_update_hover(event.position)
		if door_mode or _ed_drag == 6:
			pass
		elif _hover_ok and _ed_drag == 1 and not event.shift_pressed:
			_paint_at(_hover, true)
		elif _hover_ok and _ed_drag == 2 and _owner.has(_hover):
			_paint_at(_hover, false)
	elif event is InputEventMouseButton:
		var b: int = event.button_index
		if b in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
			var up := b == MOUSE_BUTTON_WHEEL_UP
			if event.shift_pressed:
				_set_layer(layer + (1 if up else -1))
			else:
				# Zoom around the cursor.
				var before: Vector2 = (event.position - _ed_origin()) / _ed_cs
				_ed_cs = clampf(_ed_cs * (1.15 if up else 1.0 / 1.15), 6.0, 90.0)
				_ed_pan = event.position - _ed.size * 0.5 - before * _ed_cs
			_update_hover(event.position)
			return
		if part_move.on() and (event.pressed or b != MOUSE_BUTTON_LEFT):
			if event.pressed and b == MOUSE_BUTTON_RIGHT:
				_ed_drag = 0
				part_move.back("Put back: nothing changed.")
			return
		if not event.pressed:
			if _ed_drag == 6:
				_update_hover(event.position)
				part_move.drop()
			if _ed_drag in [4, 5] and _rect_from != null and _hover_ok:
				_snapshot()
				_fill_rect(_rect_from, _hover, _ed_drag == 4)
			_rect_from = null
			_ed_drag = 0
			_last_painted = Vector3i(999, 999, 999)
			return
		_update_hover(event.position)
		if Engine.get_process_frames() - _popup_gone <= 1:
			return
		if b == MOUSE_BUTTON_MIDDLE or (b == MOUSE_BUTTON_LEFT and _space):
			_ed_drag = 3
		elif event.shift_pressed and _hover_ok and b in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			_ed_drag = 4 if b == MOUSE_BUTTON_LEFT else 5
			_rect_from = _hover
		elif door_mode and b in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if _hover_door != null:
				_snapshot()
				_toggle_door(b == MOUSE_BUTTON_LEFT)
			elif not _door_v.is_empty():
				_no("%s: %s" % [_door_v.head, _door_v.why])
		elif b == MOUSE_BUTTON_LEFT and view_axis != 0 and _fit_btn.has_point(event.position):
			_set_view(0)
		elif b == MOUSE_BUTTON_LEFT and _fit_btn.has_point(event.position):
			_ed_fit()
			_ed_dirty = true
		elif b == MOUSE_BUTTON_LEFT and _fs_close.has_point(event.position) and _first_steps_left() > 0:
			_cfg_set("first_steps_done", true)   # closed by hand: stays closed
			_ed_dirty = true
		elif b == MOUSE_BUTTON_LEFT and _hand_empty and _badge_under(event.position) >= 0:
			_show_in_checks(_badge_under(event.position))
		elif b == MOUSE_BUTTON_LEFT and _hover_ok and part_move.press(_hover, event.position):
			_ed_drag = 6
			_say("Hold and drag to move the %s." % _pname(cells[_owner[_hover]][0]))
		elif b == MOUSE_BUTTON_LEFT and _hover_ok and _hand_empty:
			_no(EMPTY_HAND)
		elif b == MOUSE_BUTTON_RIGHT and _hover_ok and not _hand_empty and not _owner.has(_hover):
			_empty_hand()   # beside the ship: the part goes back on the shelf
			_say(EMPTY_HAND)
		elif b == MOUSE_BUTTON_LEFT and _hover_ok:
			_ed_drag = 1
			_snapshot()
			_last_painted = Vector3i(999, 999, 999)
			_paint_at(_hover, true)
		elif b == MOUSE_BUTTON_RIGHT and _hover_ok:
			_ed_drag = 2
			_snapshot()
			_last_painted = Vector3i(999, 999, 999)
			if _owner.has(_hover):
				_paint_at(_hover, false)


const ED_BG := Color(0.035, 0.055, 0.09)
const ED_LINE := Color(0.35, 0.55, 0.85, 0.09)
const ED_LINE5 := Color(0.35, 0.55, 0.85, 0.2)


func _cell_rect(p: Vector3i, sz := Vector3i.ONE) -> Rect2:
	var o := _ed_origin()
	return Rect2(o + (Vector2(p.x, p.z) - Vector2(0.5, 0.5)) * _ed_cs, Vector2(sz.x, sz.z) * _ed_cs)


## Do parts of the ship or a mark's words lie where these lines at the foot of the
## grid stand? Then the hints step aside.
func _foot_taken(font: Font, lines: Array, top: float, foot: float) -> bool:
	if _ed_cs < 2.0:   # no room for a grid (a game without a window)
		return false
	var wide := 0.0
	for l: String in lines:
		wide = maxf(wide, font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, HINT_PX).x)
	var r := Rect2(6, top, wide + 8, foot - top)
	if Marks.last_tags.values().any(func(t): return r.intersects(t)):
		return true
	var a := ((r.position - _ed_origin()) / _ed_cs + Vector2(0.5, 0.5)).floor()
	var z := ((r.end - _ed_origin()) / _ed_cs + Vector2(0.5, 0.5)).floor()
	for x in range(int(a.x), int(z.x) + 1):
		for y in range(int(a.y), int(z.y) + 1):
			if _owner.has(Vector3i(x, layer, y)):
				return true
	return false


var _draw_us := 0
var _plan: RealPlan              # the ship's own rooms, under the signs
var _plan_stale := true
var _plan_deck := 0


## Is the ground of the plan the ship itself? Not for the front and side sheets.
func _real() -> bool:
	return show_inside and view_axis == 0 and _ed_cs >= 2.0


## Whose walking lines the plan shows (vision, 29 Dec; before that all, always):
## every one while Doors or Walk times is on and in the lesson that speaks of
## them, else only the room you point at.
func _walk_shown():
	if not _real() or door_mode or show_times or (_guide != null and _guide.active() and _guide.steps[_guide.index].get("walk", false)):
		return true
	if not _hover_ok or not _owner.has(_hover):
		return false
	return DesignLib.covered(_entry(_owner[_hover], cells[_owner[_hover]]))


func _plan_ground() -> void:
	if _plan == null:
		_plan = RealPlan.new()
		add_child(_plan)
	_plan.aim(_ed.size, _ed_cs, -_ed_pan / _ed_cs, layer)
	if not _plan_stale and _plan_deck == layer:
		return
	_plan_stale = false
	_plan_deck = layer
	var rooms := {}
	for p in cells:
		var e: Array = cells[p]
		if e[4] or p.y > layer:
			continue
		var sz := DesignLib.footprint(e[0], e[3])
		var plate: bool = Defs.family(e[0]) == "armor" or e[0] in ["wedge", "nose"]
		var facing := _part_facing(p, e)
		rooms[p] = {"what": "%s|%s|%s|%s" % [e[0], facing, sz, [paint.shade, paint.pattern] if plate else ""], "type": e[0], "sz": sz, "team": TEAM,
			"at": _center(p, sz), "facing": facing, "mat": _mat(e[0], 0, false, p) if plate else null}
	_plan.show_rooms(rooms, layer)


func _draw_editor() -> void:
	var t0 := Time.get_ticks_usec()
	_draw_editor_now()
	_draw_us += Time.get_ticks_usec() - t0


func _draw_editor_now() -> void:
	if view_axis != 0:
		_draw_sheet()
		return
	var ed := _ed
	var cs := _ed_cs
	var o := _ed_origin()
	ed.draw_rect(Rect2(Vector2.ZERO, ed.size), ED_BG)
	var real := _real()
	if real:
		_plan_ground()
		ed.draw_texture_rect(_plan.get_texture(), Rect2(Vector2.ZERO, ed.size), false)
	# Blueprint grid: fine lines every cell, stronger every 5, axis brightest.
	var x0 := int(floor((-o.x) / cs)) - 1
	var x1 := int(ceil((ed.size.x - o.x) / cs)) + 1
	var z0 := int(floor((-o.y) / cs)) - 1
	var z1 := int(ceil((ed.size.y - o.y) / cs)) + 1
	for x in range(x0, x1 + 1):
		var sx := o.x + (x - 0.5) * cs
		ed.draw_line(Vector2(sx, 0), Vector2(sx, ed.size.y), ED_LINE5 if posmod(x, 5) == 0 else ED_LINE, 1.0)
	for z in range(z0, z1 + 1):
		var sy := o.y + (z - 0.5) * cs
		ed.draw_line(Vector2(0, sy), Vector2(ed.size.x, sy), ED_LINE5 if posmod(z, 5) == 0 else ED_LINE, 1.0)
	if real and not _hand_empty and _hover_ok:   # a part in hand: the cells it may take, clear on the floors too
		for x in range(_hover.x - 4, _hover.x + 6):
			ed.draw_line(o + Vector2(x - 0.5, _hover.z - 4.5) * cs, o + Vector2(x - 0.5, _hover.z + 4.5) * cs, Color(0.6, 0.78, 1.0, 0.3), 1.0)
		for z in range(_hover.z - 4, _hover.z + 6):
			ed.draw_line(o + Vector2(_hover.x - 4.5, z - 0.5) * cs, o + Vector2(_hover.x + 4.5, z - 0.5) * cs, Color(0.6, 0.78, 1.0, 0.3), 1.0)
	if mirror:
		ed.draw_line(Vector2(o.x, 0), Vector2(o.x, ed.size.y), Color(OK_COLOR, 0.35), 2.0)
	if mirror_fb:
		ed.draw_line(Vector2(0, o.y), Vector2(ed.size.x, o.y), Color(OK_COLOR, 0.35), 2.0)
	var font := ThemeDB.fallback_font
	var ft := _front_top()
	ed.draw_string(font, Vector2(o.x - 30, ft + 14.0), "FRONT", HORIZONTAL_ALIGNMENT_CENTER, 60, 13, Color(0.95, 0.9, 0.5, 0.7))
	ed.draw_colored_polygon(PackedVector2Array([Vector2(o.x, ft + 20.0), Vector2(o.x - 7, ft + 30.0), Vector2(o.x + 7, ft + 30.0)]), Color(0.95, 0.9, 0.5, 0.7))

	# Ghosts of the neighbour decks, so decks line up. The deck toward the
	# crew deck (below when you build up, above when you build down) is the
	# hull you build on: shaded floor, a clear outline round its hull and
	# its room icons dimmed but readable (vision 2026-12-18). The deck the
	# other way is a dashed outline.
	var base_y := _base_deck()
	var other_y := layer + 1 if base_y == layer - 1 else layer - 1
	var below_col := Color(0.55, 0.7, 1.0, 0.22)
	var above_col := Color(0.95, 0.85, 0.45, 0.5)
	var base_cells := {}
	for p in _owner:
		if p.y == base_y:
			base_cells[p] = true
	for a in cells:
		var e: Array = cells[a]
		var sz := DesignLib.footprint(e[0], e[3])
		if base_y >= a.y and base_y < a.y + sz.y:
			if real and base_y < layer:
				continue   # it lies there itself, under a dark veil
			var r := _cell_rect(a, sz).grow(-1)
			ed.draw_rect(r, below_col)
			# The same flat room icon the deck itself uses, in its job colour.
			if not e[0] in TAG_SKIP and Defs.family(e[0]) != "cargo" and _ed_cs >= 12.0:
				var ic: Texture2D = RoomArt.tex("icon_" + RoomArt.icon_name(e[0]))
				if ic:
					var side := minf(minf(r.size.x, r.size.y) * 0.6, 34.0)
					ed.draw_texture_rect(ic, Rect2(r.get_center() - Vector2(side, side) * 0.5, Vector2(side, side)), false, Color(_hue(e[0]), 0.55))
	for p in base_cells:
		var r := _cell_rect(Vector3i(p.x, layer, p.z))
		for side in [[r.position, r.position + Vector2(r.size.x, 0), Vector3i(0, 0, -1)], [r.position + Vector2(0, r.size.y), r.end, Vector3i(0, 0, 1)],
				[r.position, r.position + Vector2(0, r.size.y), Vector3i(-1, 0, 0)], [r.position + Vector2(r.size.x, 0), r.end, Vector3i(1, 0, 0)]]:
			if not base_cells.has(p + side[2]):
				ed.draw_line(side[0], side[1], Color(0.7, 0.82, 1.0, 0.75), 2.0)
	for p in _owner:
		if p.y == other_y:
			var r := _cell_rect(p).grow(-3)
			for side in [[r.position, r.position + Vector2(r.size.x, 0), Vector3i(0, 0, -1)], [r.position + Vector2(0, r.size.y), r.end, Vector3i(0, 0, 1)],
					[r.position, r.position + Vector2(0, r.size.y), Vector3i(-1, 0, 0)], [r.position + Vector2(r.size.x, 0), r.end, Vector3i(1, 0, 0)]]:
				if not _owner.has(p + side[2]):
					ed.draw_dashed_line(side[0], side[1], above_col, 1.5, 4.0)

	# Shield and gun arcs on this deck.
	var reach := 3.0
	for p in _owner:
		reach = maxf(reach, Vector2(p.x, p.z).length() + 3.0)
	for a in cells:
		var e: Array = cells[a]
		var sz := DesignLib.footprint(e[0], e[3])
		if not (layer >= a.y and layer < a.y + sz.y) or e[4]:
			continue
		if Defs.family(e[0]) == "shield":
			_cap_2d(DesignLib.shield_cap([e[0], a.x, a.y, a.z, e[1], e[2], e[3], e[4]]), cs, Defs.family(tool) == "shield")
		elif DesignLib.is_weapon(e[0]):
			var hot: bool = _hover_ok and _owner.get(_hover, Vector3i(9999, 0, 0)) == a
			if _gun_blocked(a):
				_gun_fan(a, e, reach * cs * 0.5, Color(BAD_COLOR, 0.16 if hot else 0.08))
			else:
				_gun_fan(a, e, reach * cs * 0.75, Color(WARN, 0.2 if hot else 0.04))

	# Parts on this deck.
	for a in cells:
		var e: Array = cells[a]
		var sz := DesignLib.footprint(e[0], e[3])
		if not (layer >= a.y and layer < a.y + sz.y):
			continue
		_draw_part(a, e, sz, 1.0)

	if interior_view:
		BuilderInterior.draw(_ed, _built(), layer, func(p: Vector3i, sz: Vector3i) -> Rect2: return _cell_rect(p, sz), doors, _analysis(), show_times, real, _walk_shown())
		for a in cells:   # planned parts have no floor plan yet: outline and name
			var gz := DesignLib.footprint(cells[a][0], cells[a][3])
			if cells[a][4] and layer >= a.y and layer < a.y + gz.y:
				_draw_part(a, cells[a], gz, 1.0)
	else:
		_draw_doors()
	var bay := _bay_reach()
	if not bay.is_empty():
		DroneReach.draw(_ed, bay.reach, layer, func(p: Vector3i) -> Rect2: return _cell_rect(p))
	for a in cells:   # where the drones that fly outside leave
		if DroneGate.needs(cells[a][0]) and not cells[a][4] and a.y == layer:
			DroneGate.draw(_ed, _gate_at(a), layer, func(p: Vector3i) -> Rect2: return _cell_rect(p))
		elif DesignLib.works_ahead(cells[a][0]) and not cells[a][4] and a.y == layer:
			DroneGate.draw(_ed, DroneGate.ahead(_entry(a, cells[a])), layer, func(p: Vector3i) -> Rect2: return _cell_rect(p))
	_draw_door_spots()   # door mode, either view (the floor-plan view skipped them: QA r16)
	_plates.clear()
	_draw_room_tags()
	_draw_storage_rooms()
	_draw_ladders()
	array_view.draw()
	_draw_find()
	_draw_issues()
	array_view.draw_plates()
	_draw_blast_reach()
	_draw_added()

	# Clear zones: thruster exhaust and pilot lines of fire, so you see what
	# must stay open.
	for a in cells:
		var e: Array = cells[a]
		var sz := DesignLib.footprint(e[0], e[3])
		if a.y != layer:
			continue
		if DesignLib.has_nozzle(e[0]):
			for q in DesignLib.exhaust_cells(_entry(a, e)):
				var blocked: bool = _owner.has(q) and _owner[q] != a and not cells[_owner[q]][4] and not e[4]
				_hatch(_cell_rect(q).grow(-2), Color(BAD_COLOR, 0.55) if blocked else Color(1.0, 0.6, 0.3, 0.18))
			_draw_push(ed, _entry(a, e), _cell_rect(a, sz))
		if DesignLib.is_weapon(e[0]) and e[1] == "helm" and e[2] in ["", "front"]:
			var c := _cell_rect(a, sz).get_center()
			var blocked := false
			for k in range(1, 40):
				var ahead = _owner.get(a + Vector3i(0, 0, -k))
				if ahead != null and not cells[ahead][4] and not e[4]:
					blocked = true
					break
			ed.draw_dashed_line(c - Vector2(0, sz.z * cs * 0.5), Vector2(c.x, 0), Color(BAD_COLOR, 0.8) if blocked else Color(WARN, 0.35), 2.0, 6.0)

	_draw_above_below()
	part_move.draw()
	_drew_disc = Rect2()
	_hover_fine = false
	# Hover: the part you are about to place (blue fits, orange blocked),
	# with its mirror copies. In door mode: the door spot instead.
	if door_mode:
		if _hover_door != null:
			for k in _door_sym(_hover_door):
				_draw_door_mark(k, Color(OK_COLOR, 0.9) if not doors.has(k) else Color(BAD_COLOR, 0.9), true)
	elif _hover_ok and _on_badge < 0 and _just_looking("" if _hand_empty else _held_why(_hover)):
		if _owner.has(_hover):   # the room you point at, no part ghost over it
			ed.draw_rect(_cell_rect(_owner[_hover], DesignLib.footprint(cells[_owner[_hover]][0], cells[_owner[_hover]][3])), Color(1, 1, 1, 0.9), false, 2.0)
	elif _hover_ok and _on_badge < 0:   # over a mark: no part ghost, the click shows the mark
		var sz := DesignLib.footprint(tool, rot)
		var f := _way(_hover)
		if array_view.kit:
			array_view.kit_draw(_hover)
			f = "kit"
		var gun_reach := 3.0
		for p in _owner:
			gun_reach = maxf(gun_reach, Vector2(p.x, p.z).length() + 3.0)
		for k in ([] if f == "kit" else _sym(_hover, sz, f)):
			var gone = _swap_at(k[0], sz)
			var ok := _fits(k[0], sz) and _exhaust_conflict(k[0], tool, k[1], rot, gone) == ""
			var loose := ok and not _joins(k[0], sz)
			var swap := ok and gone != null
			# The outline says what the card says: a click with a fault after it is not blue.
			var after: bool = ok and not loose and (_boxed_after(_hover, sz, f) != "" or _in_line(_hover, sz) or not _useless_after(_hover, sz, f).is_empty() or (DroneGate.needs(tool) and _bx_gate != null and _bx_gate.is_empty()) or _cp_after(_hover, sz, f) != Vector2i.ZERO)
			if k[0] == _hover:
				_hover_fine = ok and not loose and not swap and not after
			var r := _cell_rect(k[0], sz)
			if DesignLib.is_weapon(tool):
				_gun_fan(k[0], [tool, seat, k[1], rot, false], gun_reach * cs * 0.75, Color(WARN, 0.045), true)
			elif Defs.family(tool) == "shield":
				_cap_2d(DesignLib.shield_cap([tool, k[0].x, k[0].y, k[0].z, "", k[1], rot, false]), cs, true)
			var hc: Color = (WARN if loose or swap or after else OK_COLOR) if ok else BAD_COLOR
			ed.draw_rect(r, Color(hc, 0.14 if loose else 0.22))
			var gent := [tool, k[0].x, k[0].y, k[0].z, "", k[1], rot, false]
			if DesignLib.has_nozzle(tool):
				# The exhaust lane it will need, before the click: hatched,
				# in the fault colour where the ship is in the way.
				var mine := {}
				for q in DesignLib.covered(gent):
					mine[q] = true
				var blow := _exhaust_conflict(k[0], tool, k[1], rot, gone).begins_with("EXHAUST BLOCKED")
				for q in DesignLib.exhaust_cells(gent):
					if q.y != layer:
						continue
					var hit: bool = _owner.has(q) and not _auto.has(_owner[q]) and not mine.has(q) and (gone == null or _owner[q] != gone)
					_hatch(_cell_rect(q).grow(-2), Color(BAD_COLOR, 0.75) if hit or blow else Color(1.0, 0.6, 0.3, 0.35))
					if hit or blow:
						ed.draw_rect(_cell_rect(q).grow(-2), BAD_COLOR, false, 2.0)
			var ic: Texture2D = _icons.get(tool)
			if tool in BeamArray.PIECES:
				ArrayView.symbol(ed, r.get_center(), _ed_cs * 0.28, tool, Color(ArrayView.HUE[tool], 0.6 if loose else 1.0), Vector2.UP, true)
			elif ic:
				ed.draw_texture_rect(ic, _icon_rect(r), false, Color(1, 1, 1, 0.45 if loose else 0.75))
			if DesignLib.has_nozzle(tool):
				_draw_push(ed, gent, r, 0.95)
			if DesignLib.works_ahead(tool) and ok and not loose:
				DroneGate.draw(ed, DroneGate.ahead(gent), layer, func(p: Vector3i) -> Rect2: return _cell_rect(p))
				if Defs.MODULES[tool].get("saw", false):
					_draw_saw_disc(ed, k[0])
			if loose:
				# Dashed outline: a free-floating cursor, not a part of the ship.
				var cn := [r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y)]
				for ci in 4:
					ed.draw_dashed_line(cn[ci], cn[(ci + 1) % 4], hc, 2.0, 5.0)
			else:
				ed.draw_rect(r, hc, false, 2.0)
		if _owner.has(_hover):
			ed.draw_rect(_cell_rect(_owner[_hover], DesignLib.footprint(cells[_owner[_hover]][0], cells[_owner[_hover]][3])), Color(1, 1, 1, 0.5), false, 1.0)
	if _rect_from != null and _hover_ok:
		var r0 := _cell_rect(Vector3i(mini(_rect_from.x, _hover.x), layer, mini(_rect_from.z, _hover.z)))
		var r1 := _cell_rect(Vector3i(maxi(_rect_from.x, _hover.x), layer, maxi(_rect_from.z, _hover.z)))
		var rr := r0.merge(r1)
		ed.draw_rect(rr, Color(OK_COLOR if _ed_drag == 4 else BAD_COLOR, 0.15))
		ed.draw_rect(rr, OK_COLOR if _ed_drag == 4 else BAD_COLOR, false, 2.0)
	if not _hover_fine:
		fit_spots.draw(ed)
	if _shared_line():
		draw_along.draw(ed, _shared_line())
	_draw_front_plate()
	var way := _bay_gate()
	if not way.is_empty():
		for g in [way.gate] + way.get("twins", []):
			DroneGate.draw(ed, g, layer, func(p: Vector3i) -> Rect2: return _cell_rect(p))
		if way.type == "drones_guard" and not way.gate.is_empty():
			var far := 0.0   # as CombatShip.radius counts it
			for q: Vector3i in _owner:
				far = maxf(far, Vector3(q).length() + 1.5)
			DroneGate.draw_ring(ed, _cell_rect(Vector3i(0, layer, 0)).get_center(), (far + OutDrones.RING / DesignLib.CELL_M) * _ed_cs, Rect2(0, 0, ed.size.x, ed.size.y - 66.0))
	if _on_badge >= 0:
		_mark_card(ed, font, _on_badge)
	elif _hover_ok:
		_cursor_card(ed, font)
	if _guide:
		_guide.draw_grid(ed)
	_first_steps_bottom = _draw_first_steps(ed, font)
	_draw_fit_offer(ed, font)
	# Key legend.
	# Two that nobody guesses, at reading size; all keys stand under Learn (29 Dec).
	var legend := ("Click a wall for a door   Right-click removes" if door_mode else ("Drag a part to move it   Right-click removes" if _hand_empty or part_move.on() else "Right-click removes   R turns the part"))
	# Wrapped at the key groups so narrow screens never cut a word.
	var lines := [""]
	for part in legend.split("   "):
		var cand: String = part if lines[-1] == "" else lines[-1] + "   " + part
		if lines[-1] != "" and font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, HINT_PX).x > ed.size.x - 20:
			lines.append(part)
		else:
			lines[-1] = cand
	var gun := "" if (_hover_ok and _card_docked) or _hover_y() > 0.0 else _range_part()   # (docked: the card draws it slim)
	if gun != "":   # the reach of the gun in the hand takes the place of the key legend
		RangeLine.draw(ed, gun, _built_types())
	if fit_spots.say() != "":
		lines = [fit_spots.say()]
	var foot := gun == "" and not (_hover_ok and _card_docked)
	var taken := foot and _foot_taken(font, lines, ed.size.y - 30 - 17 * lines.size(), ed.size.y - 6)
	if taken and fit_spots.say() != "":   # an answer, not a hint: it stays, on a plate
		ed.draw_rect(Rect2(6, ed.size.y - 44, font.get_string_size(lines[0], HORIZONTAL_ALIGNMENT_LEFT, -1, HINT_PX).x + 8, 19), Color(0.02, 0.03, 0.05, 0.93))
	for li in (lines.size() if foot and (not taken or fit_spots.say() != "") else 0):
		ed.draw_string(font, Vector2(10, ed.size.y - 30 - 17 * (lines.size() - 1 - li)), lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, HINT_PX, Color(1, 1, 1, 0.7 if fit_spots.say() == "" else 0.95))
	# Deck label.
	if foot and not taken:
		var deck := "%s   %d x %d m per cell" % [DesignLib.deck_name(layer), DesignLib.CELL_M, DesignLib.CELL_M]
		ed.draw_string(font, Vector2(10, ed.size.y - 12), deck, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.55, 0.75, 1.0, 0.7))
	# Neighbour decks key, top right: what the ghosts are (hidden under the
	# Build School card).
	if _hover_y() > 0.0:
		return
	# Legend: what every kind of line and mark on the grid means.
	var rows := [
		["below", ("%s below, shaded  (Q)" % DesignLib.deck_name(layer - 1)) if layer >= 0 else ("%s above, shaded  (E)" % DesignLib.deck_name(layer + 1))],
		["above", ("%s above, dashed  (E)" % DesignLib.deck_name(layer + 1)) if layer >= 0 else ("%s below, dashed  (Q)" % DesignLib.deck_name(layer - 1))],
		["skin", "plate laid by itself: build over it" if _real() else "grey stripes: auto skin, build over it"],
		["plate", "with bolts: armour you placed" if _real() else "bolted plate: armour you placed"],
		["walk", "crew walk routes"],
		["door", "door (Doors tool: D)"],
		["ladder", "ladder to the deck above or below"],
		["stop", "will not work: crossed out"],
		["advice", "advice: dashed"],
	]
	if not interior_view:
		rows.remove_at(4)
	var kw := 266.0
	var kh := 12.0 + rows.size() * 21.0
	# A small KEY tab, open while the mouse is on it: never over the ship, its
	# marks or a card, and nothing to read before you ask (29 Dec).
	var key_r := Rect2(ed.size.x - kw - 14.0, 8, kw, kh)
	var tab := Rect2(ed.size.x - 74.0, 8, 66, 24)
	if not _key_force and not _key_pin and not tab.grow(4).has_point(ed.get_local_mouse_position()) and not (_key_open and key_r.has_point(ed.get_local_mouse_position())):
		_key_open = false
		_key_rect = tab
		ed.draw_rect(tab, Color(0.02, 0.03, 0.05, 0.85))
		ed.draw_rect(tab, Color(0.45, 0.65, 1.0, 0.6), false, 1.5)
		ed.draw_string(font, tab.position + Vector2(10, 17), "KEY  ?", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.82, 0.88, 0.96))
		return
	_key_open = true
	_key_rect = key_r
	var kx := key_r.position.x + 10.0
	ed.draw_rect(key_r, Color(0.02, 0.03, 0.05, 0.85))
	ed.draw_rect(key_r, Color(0.45, 0.65, 1.0, 0.6), false, 1.5)
	for ri in rows.size():
		var y := key_r.position.y + 8.0 + ri * 21.0
		var sw := Rect2(kx, y, 22, 14)
		match rows[ri][0]:
			"below":
				ed.draw_rect(sw, Color(below_col, 0.5))
				ed.draw_rect(sw, Color(0.7, 0.8, 1.0), false, 1.0)
			"above":
				ed.draw_dashed_line(Vector2(kx, y + 4), Vector2(kx + 22, y + 4), above_col, 2.5, 4.0)
				ed.draw_dashed_line(Vector2(kx, y + 10), Vector2(kx + 22, y + 10), above_col, 2.5, 4.0)
			"skin":
				if _real():
					ed.draw_rect(sw, Color(0.13, 0.22, 0.42))
				else:
					_draw_plate(sw, 1.0, false)
			"plate":
				if _real():
					ed.draw_rect(sw, Color(0.13, 0.22, 0.42))
					_bolts(sw)
				else:
					_draw_plate(sw, 1.0, true)
			"walk":
				ed.draw_line(Vector2(kx, y + 7), Vector2(kx + 22, y + 7), BuilderInterior.ROUTE_COL, 3.0)
				ed.draw_circle(Vector2(kx + 22, y + 7), 3.5, BuilderInterior.STATION_COL)
			"door":
				ed.draw_line(Vector2(kx + 11, y), Vector2(kx + 11, y + 14), WALL_LINE, 3.0)
				ed.draw_rect(Rect2(kx + 8, y + 3, 6, 8), DOOR_COLOR)
			"ladder":
				_plates.clear()   # in the key it dodges nothing
				_ladder_mark(Rect2(kx - 13, y - 2, 32, 32), true)
			"stop":
				ed.draw_rect(sw, Color(0, 0, 0, 0.5))
				_crosses(sw, BAD_COLOR)
				ed.draw_rect(sw, BAD_COLOR, false, 2.0)
			"advice":
				var cn := [sw.position, sw.position + Vector2(sw.size.x, 0), sw.end, sw.position + Vector2(0, sw.size.y)]
				for ci in 4:
					ed.draw_dashed_line(cn[ci], cn[(ci + 1) % 4], WARN, 1.5, 4.0)
			"deck":
				ed.draw_string(font, Vector2(kx, y + 12), "!2", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ERR)
		ed.draw_string(font, Vector2(kx + 32, y + 12), rows[ri][1], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.82, 0.88, 0.96))


## Front and side sheets: the ship cut along one row or column of cells,
## parts drawn as their cross-section, the next slice behind as a ghost.
func _draw_sheet() -> void:
	var ed := _ed
	var cs := _ed_cs
	var o := _ed_origin()
	ed.draw_rect(Rect2(Vector2.ZERO, ed.size), ED_BG)
	var x0 := int(floor((-o.x) / cs)) - 1
	var x1 := int(ceil((ed.size.x - o.x) / cs)) + 1
	var y0 := int(floor((-o.y) / cs)) - 1
	var y1 := int(ceil((ed.size.y - o.y) / cs)) + 1
	for x in range(x0, x1 + 1):
		var sx := o.x + (x - 0.5) * cs
		ed.draw_line(Vector2(sx, 0), Vector2(sx, ed.size.y), ED_LINE5 if posmod(x, 5) == 0 else ED_LINE, 1.0)
	for y in range(y0, y1 + 1):
		var sy := o.y + (y - 0.5) * cs
		ed.draw_line(Vector2(0, sy), Vector2(ed.size.x, sy), ED_LINE, 1.0)
	var font := ThemeDB.fallback_font
	# The whole ship behind the row you build on, as one shape.
	var seen := {}
	for q: Vector3i in _owner:
		seen[_view_xy(q)] = true
	for v: Vector2 in seen:
		ed.draw_rect(Rect2(o + (v - Vector2(0.5, 0.5)) * cs, Vector2(cs, cs)), Color(0.12, 0.16, 0.23))
	for v: Vector2 in seen:
		var c := o + (v - Vector2(0.5, 0.5)) * cs
		for e in [[Vector2.LEFT, Vector2.ZERO, Vector2(0, cs)], [Vector2.RIGHT, Vector2(cs, 0), Vector2(cs, cs)], [Vector2.UP, Vector2.ZERO, Vector2(cs, 0)], [Vector2.DOWN, Vector2(0, cs), Vector2(cs, cs)]]:
			if not seen.has(v + e[0]):
				ed.draw_line(c + e[1], c + e[2], Color(0.45, 0.58, 0.78, 0.8), 1.5)
	# Each row of the view is a deck; the names keep clear of the head and foot.
	for y in range(-MAX_BOUNDS.y, MAX_BOUNDS.y + 1):
		var sy := o.y + (-y) * cs
		if sy < SHEET_HEAD + 8.0 or sy > ed.size.y - SHEET_FOOT - 8.0:
			continue
		ed.draw_string(font, Vector2(6, sy + 5), DesignLib.deck_name(y), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.6, 0.78, 1.0, 0.9 if y == 0 else 0.6))
	if view_axis == 1 and mirror:
		ed.draw_line(Vector2(o.x, 0), Vector2(o.x, ed.size.y), Color(OK_COLOR, 0.35), 2.0)
	# Parts cut by the slice.
	for a in cells:
		var e: Array = cells[a]
		var sz := DesignLib.footprint(e[0], e[3])
		if not _in_slice(a, sz):
			continue
		var r := _view_rect(a, sz).grow(-1.0)
		var t: String = e[0]
		var col: Color = Defs.MODULES[t].color
		if e[4]:
			_dashed_rect(r, Color(0.8, 0.85, 1.0, 0.7))
		elif t == "hull":
			ed.draw_rect(r, Color(0.13, 0.16, 0.22))
		elif Defs.family(t) == "armor":
			ed.draw_rect(r, Color(0.44, 0.49, 0.57))
			_hatch(r, Color(0.2, 0.23, 0.29, 0.6))
		else:
			ed.draw_rect(r, col.darkened(0.62))
			ed.draw_rect(r, Color(col.lightened(0.1), 0.85), false, 2.0)
			var ic: Texture2D = _icons.get(t)
			if ic:
				ed.draw_texture_rect(ic, _icon_rect(r), false)
	# Hover: the part you are about to place.
	if _hover_ok and not _hand_empty:
		var sz := DesignLib.footprint(tool, rot)
		var f := _way(_hover)
		for k in _sym(_hover, sz, f):
			var ok := _fits(k[0], sz) and _exhaust_conflict(k[0], tool, k[1], rot, _swap_at(k[0], sz)) == ""
			var r := _view_rect(k[0], sz)
			ed.draw_rect(r, Color(OK_COLOR if ok else BAD_COLOR, 0.22))
			ed.draw_rect(r, OK_COLOR if ok else BAD_COLOR, false, 2.0)
	# Head: what you look at, and the way back to the deck plan.
	ed.draw_rect(Rect2(0, 0, ed.size.x, SHEET_HEAD), Color(0.02, 0.03, 0.05, 0.94))
	ed.draw_string(font, Vector2(10, 21), _view_title(), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.95, 0.9, 0.5))
	var back := "BACK TO THE DECK PLAN"
	var bw := font.get_string_size(back, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 20.0
	_fit_btn = Rect2(ed.size.x - bw - 6.0, 4.0, bw, 24.0)
	ed.draw_rect(_fit_btn, Color(0.12, 0.28, 0.42))
	ed.draw_rect(_fit_btn, Color(0.55, 0.8, 1.0), false, 1.5)
	ed.draw_string(font, _fit_btn.position + Vector2(10, 17), back, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
	ed.draw_rect(Rect2(0, ed.size.y - SHEET_FOOT, ed.size.x, SHEET_FOOT), Color(0.02, 0.03, 0.05, 0.94))
	ed.draw_string(font, Vector2(10, ed.size.y - 8), "Left-click place   Right-click remove   Q / E other row   V next view   Wheel zoom   R turn", HORIZONTAL_ALIGNMENT_LEFT, ed.size.x - 20, 11, Color(1, 1, 1, 0.6))
	if _hover_ok:
		_cursor_card(ed, font)


const SHEET_HEAD := 32.0
const SHEET_FOOT := 22.0


func _view_title() -> String:
	if view_axis == 1:
		return "FRONT VIEW · row %d" % slice_z
	return "SIDE VIEW · column %d   < FRONT" % slice_x


## The deck bar names what Q and E move: decks on the plan, rows in a view.
func _name_deck_bar() -> void:
	if _deck_dn == null:
		return
	var plan := view_axis == 0
	_deck_dn.text = "Deck down (Q)" if plan else ("Row back (Q)" if view_axis == 1 else "Column left (Q)")
	_deck_up_btn.text = "Deck up (E)" if plan else ("Row forward (E)" if view_axis == 1 else "Column right (E)")
	_deck_buttons.visible = plan
	_deck_title.text = " " + (_deck_label(layer) if plan else _view_title().get_slice("   ", 0))


## A view opens on the row that cuts the most of the ship.
func _fullest(axis: int) -> int:
	var n := {}
	for q: Vector3i in _owner:
		var k: int = q.z if axis == 1 else q.x
		n[k] = int(n.get(k, 0)) + 1
	var best := 0
	for k in n:
		if int(n[k]) > int(n.get(best, 0)) or (int(n[k]) == int(n.get(best, 0)) and absi(k) < absi(best)):
			best = k
	return best


## Which way a thruster pushes the ship: a bold arrow over the part (up: a
## ring, down: a dot). The SAME mark on placed thrusters and on the cursor
## ghost, dark-edged so it reads on any fill and in grey.
func _draw_push(ed: Control, c: Array, pr: Rect2, a := 0.85) -> void:
	if _ed_cs < 10.0:
		return
	var push := Vector3(DesignLib.thruster_push(c))
	var pv := Vector2(push.x, push.z)
	var ctr := pr.get_center()
	var w := Color(1, 1, 1, a)
	var k := Color(0, 0, 0, a * 0.7)
	if pv.length() > 0.1:
		var hl := minf(pr.size.x, pr.size.y) * 0.34
		var tip := ctr + pv * hl
		var side := Vector2(-pv.y, pv.x) * hl * 0.45
		var head := PackedVector2Array([tip + pv * 4.0, tip - pv * hl * 0.5 + side, tip - pv * hl * 0.5 - side])
		ed.draw_line(ctr - pv * hl, tip, k, 5.0)
		ed.draw_polyline(PackedVector2Array([head[0], head[1], head[2], head[0]]), k, 3.0)
		ed.draw_line(ctr - pv * hl, tip, w, 2.5)
		ed.draw_colored_polygon(head, w)
	elif push.y > 0.0:
		ed.draw_arc(ctr, minf(pr.size.x, pr.size.y) * 0.22, 0, TAU, 16, k, 4.0)
		ed.draw_arc(ctr, minf(pr.size.x, pr.size.y) * 0.22, 0, TAU, 16, w, 2.0)
	else:
		ed.draw_circle(ctr, 5.0, k)
		ed.draw_circle(ctr, 3.5, w)


## Plain words for a thruster's push: "forward", "left", ...
static func push_word(c: Array) -> String:
	var v := DesignLib.thruster_push(c)
	return {Vector3i(0, 0, -1): "forward", Vector3i(0, 0, 1): "backward", Vector3i(-1, 0, 0): "left",
		Vector3i(1, 0, 0): "right", Vector3i(0, 1, 0): "up", Vector3i(0, -1, 0): "down"}.get(v, "forward")


## Storage rooms: one outline around each zone's cells, its size and what
## it can hold; vermillion when it is under the 2 x 2 minimum.
func _draw_storage_rooms() -> void:
	var ents := []
	var keys := []
	for a in cells:
		if cells[a][0] == "cargo" and a.y == layer:
			ents.append(["cargo", a.x, a.y, a.z, cells[a][1], "", 0, false])
			keys.append(a)
	if ents.is_empty():
		return
	var font := ThemeDB.fallback_font
	for g in DesignLib.storage_zones(ents):
		var ok := DesignLib.zone_ok(ents, g)
		var col := Color(0.9, 0.85, 0.6, 0.9) if ok else Color(BAD_COLOR, 0.95)
		var mine := {}
		for j in g:
			mine[keys[j]] = true
		var top_left := Vector2(INF, INF)
		for q in mine:
			var r := _cell_rect(q)
			top_left = Vector2(minf(top_left.x, r.position.x), minf(top_left.y, r.position.y))
			for side in [[Vector3i(0, 0, -1), r.position, r.position + Vector2(r.size.x, 0)], [Vector3i(0, 0, 1), r.position + Vector2(0, r.size.y), r.end],
					[Vector3i(-1, 0, 0), r.position, r.position + Vector2(0, r.size.y)], [Vector3i(1, 0, 0), r.position + Vector2(r.size.x, 0), r.end]]:
				if not mine.has(q + side[0]):
					_ed.draw_line(side[1], side[2], col, 2.5)
		var box := Rect2()
		var first := true
		for q in mine:
			box = _cell_rect(q) if first else box.merge(_cell_rect(q))
			first = false
		if interior_view:
			_tag(box, "cargo", ("Storage, %d cells" % g.size()) if ok else "Storage: needs 2 x 2", Color(0.95, 0.97, 1.0) if ok else BAD_COLOR)
		elif _ed_cs >= 12.0:
			_ed.draw_string(font, top_left + Vector2(4, 13), ("storage %d cells" % g.size()) if ok else "storage: needs 2 x 2", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)


## Walls between parts with no door (dark lines), doors (amber leaf in a
## gap) and deck hatches (ladder square) on this deck, as Cosmoteer shows them.
const DOOR_COLOR := Color("e69f00")
const WALL_LINE := Color(0.02, 0.03, 0.05, 0.95)


func _draw_doors() -> void:
	var lay := _layout()
	var at: Dictionary = lay.at
	var types: Array = lay.types
	for p: Vector3i in at:
		if p.y != layer or not Doorways.open_cell(at, types, p, lay.plan):
			continue
		for d in [Vector3i(1, 0, 0), Vector3i(0, 0, 1)]:
			var n: Vector3i = p + d
			if not Doorways.open_cell(at, types, n, lay.plan) or Doorways.free_pass(at, types, p, n, lay.plan):
				continue
			var k := Doorways.key(p, n)
			if doors.has(k):
				_draw_door_mark(k, DOOR_COLOR, false)
			else:
				var r := _cell_rect(p)
				var a := r.position + (Vector2(r.size.x, 0) if d.x == 1 else Vector2(0, r.size.y))
				var b := r.end
				_ed.draw_line(a, b, WALL_LINE, maxf(2.0, _ed_cs * 0.1))

func _draw_door_spots() -> void:
	var lay := _layout()
	if door_mode:
		# Every wall that takes a door is lit (QA r16: a first-timer never
		# found one by hovering). Ladder hatch spots show as a faint ladder.
		# The rest of the deck steps back a little so the lit walls pop.
		_ed.draw_rect(Rect2(Vector2.ZERO, _ed.size), Color(0, 0, 0, 0.32))
		var lit := Color("f0e442")   # yellow, not the parts' orange (colourblind-safe)
		# A lesson about one door: no other wall calls for a click meanwhile.
		var one: bool = _guide != null and _guide.one_door() != null
		for k in ([] if one else lay.spots):
			if doors.has(k):
				continue
			if Doorways.is_deck_hatch(k) and k.y != layer:
				continue
			if not Doorways.is_deck_hatch(k) and k.y != layer:
				continue
			var r := _door_lit_rect(k)
			if Doorways.is_deck_hatch(k):
				# A whole lit cell outline: "this cell takes a ladder hatch up".
				var th := maxf(3.0, _ed_cs * 0.14)
				_ed.draw_rect(r.grow(1.5), Color(0, 0, 0, 0.85), false, th + 3.0)
				_ed.draw_rect(r, lit, false, th)
				_draw_door_mark(k, lit, true)
			else:
				_ed.draw_rect(r.grow(1.5), Color(0, 0, 0, 0.85))
				_ed.draw_rect(r, lit)


## Door mode: the lit shape for a door spot. A wall = the WHOLE shared edge
## (QA r17: dots of ~6 px did not answer "where can a door go"); a ladder
## hatch spot = its cell.
func _door_lit_rect(k: Vector4i) -> Rect2:
	var ab := Doorways.cells_of(k)
	if Doorways.is_deck_hatch(k):
		return _cell_rect(ab[0]).grow(-maxf(1.0, _ed_cs * 0.08))
	var mid := (_cell_rect(ab[0]).get_center() + _cell_rect(ab[1]).get_center()) * 0.5
	var long := _ed_cs
	var wide := maxf(4.0, _ed_cs * 0.22)
	var sz := Vector2(wide, long) if k.w == 0 else Vector2(long, wide)
	return Rect2(mid - sz * 0.5, sz)


func _draw_door_mark(k: Vector4i, c: Color, hover: bool) -> void:
	var cs := _ed_cs
	if Doorways.is_deck_hatch(k):
		# Ladder square in the cell's corner: up from this deck, or down.
		var cell := Vector3i(k.x, k.y, k.z)
		var r := _cell_rect(cell)
		var side := cs * 0.36
		var box := Rect2(r.position + Vector2(r.size.x - side - cs * 0.06, cs * 0.06), Vector2(side, side))
		_ed.draw_rect(box, Color(c, 0.25 if not hover else 0.4))
		_ed.draw_rect(box, c, false, 1.5)
		for i in 3:
			var y := box.position.y + side * (0.25 + 0.25 * i)
			_ed.draw_line(Vector2(box.position.x + 2, y), Vector2(box.end.x - 2, y), c, 1.0)
		var up := k.y == layer
		var mid := box.get_center()
		var tip := Vector2(0, -side * 0.75 if up else side * 0.75)
		_ed.draw_line(mid, mid + tip, c, 2.0)
		return
	var ab := Doorways.cells_of(k)
	var ra := _cell_rect(ab[0])
	var along_z := k.w == 0          # door between x neighbours: the wall runs along z
	var mid := (ra.get_center() + _cell_rect(ab[1]).get_center()) * 0.5
	var half := cs * 0.5
	var open := cs * 0.22
	var thick := maxf(2.0, cs * 0.1)
	if along_z:
		_ed.draw_line(mid + Vector2(0, -half), mid + Vector2(0, -open), WALL_LINE, thick)
		_ed.draw_line(mid + Vector2(0, open), mid + Vector2(0, half), WALL_LINE, thick)
		_ed.draw_rect(Rect2(mid - Vector2(thick * 0.9, open), Vector2(thick * 1.8, open * 2.0)), c)
	else:
		_ed.draw_line(mid + Vector2(-half, 0), mid + Vector2(-open, 0), WALL_LINE, thick)
		_ed.draw_line(mid + Vector2(open, 0), mid + Vector2(half, 0), WALL_LINE, thick)
		_ed.draw_rect(Rect2(mid - Vector2(open, thick * 0.9), Vector2(open * 2.0, thick * 1.8)), c)
	if hover:
		_ed.draw_circle(mid, cs * 0.3, Color(c, 0.25))


## One hue per JOB, so families part at a glance (vision 2026-12-18: guns,
## drives and rockets all read amber). Okabe-Ito based; the icon always
## carries the meaning alone (grey / colour-blind). Shared on purpose:
## thrusters + boosters + jump drives (moving), every gun + boarding parts
## (hurting the enemy), shields + point defence (defence), medbay + clone +
## O2 + extinguisher (keeping the crew alive).
const HUES := {
	"command": Color("56b4e9"),   # sky blue: cockpit, bridge, command deck, control room
	"power": Color("f0e442"),     # yellow: reactors, cores, batteries
	"drive": Color("e69f00"),     # orange: thrusters, boosters, jump drives
	"defence": Color("a58cff"),   # violet: shields, point defence
	"weapon": Color("ff6f9c"),    # reddish pink: guns, boarding
	"crew": Color("2ec4a0"),      # bluish green: medbay, O2, extinguisher
	"sensor": Color("e8eef5"),    # white: scanners
	"cargo": Color("c49a6c"),     # tan: storage, mining, industry
	"other": Color("9aa6b8"),
}

static func job_of(t: String) -> String:
	var f := Defs.family(t)
	if f in ["helm", "bridge", "command", "control"]: return "command"
	if f in ["reactor", "core_s", "battery"] or t in ["core_s", "vault"]: return "power"
	if f in ["thruster", "booster", "jump"] or t in ["jump", "jump_l"]: return "drive"
	if f in ["shield", "pd", "ward"]: return "defence"
	if DesignLib.is_weapon(t) or t in BeamArray.PIECES or t in ["charge", "mines", "saw", "grinder", "cloak", "ram"] or f in ["pod", "teleporter", "dock_spike"] or t in ["pod", "dock_spike"]: return "weapon"
	if f in ["medbay", "o2", "extinguisher"]: return "crew"
	if f in ["scanner", "deep_scanner"] or t in ["scanner", "deep_scanner"]: return "sensor"
	if f in ["cargo", "storage_l", "mining", "collector", "refinery", "fabricator", "factory", "yard", "dock"] or t == "cargo": return "cargo"
	return "other"

static func _hue(t: String) -> Color:
	return HUES[job_of(t)]


## Learn / F1: BUILDING AT A GLANCE, with Build School one click away.
func _open_glance() -> void:
	if is_instance_valid(_glance):
		return
	# Over a match: no lessons (they would take over the screen), and the
	# sheet starts under the strip.
	_glance = BuildGlance.open(self, in_match == null, in_match != null)
	if in_match:
		_glance.offset_top = MatchBuilder.STRIP_H
		return
	_glance.start_here.connect(func():
		_cfg_set("first_steps_done", false)
		_set_fs(false, 0)
		_fs_fresh = true
		_fs_moved = false
		if view_axis != 0:
			_set_view(0)
		_parts_mode()
		_ed_fit())
	_glance.play_school.connect(func(): _ask_unsaved("Start Build School", _start_guide))
	_glance.play_more.connect(func(): _ask_unsaved("Start the lesson", _start_guide.bind("more")))
	_glance.play_fix.connect(func(): _ask_unsaved("Start the lesson", _start_guide.bind("fix")))


## FTL-like system list (G 2026-12-18): one chip per kind of system on the
## ship, with its icon and count. Hover lights those parts up on the grid
## (other decks named), click goes to the deck of the first one.
func _fill_systems() -> void:
	if _sys_flow == null:
		return
	var count := {}
	var order := []
	for a in cells:
		var t: String = cells[a][0]
		if cells[a][4] or Defs.family(t) in TAG_SKIP or t in TAG_SKIP:
			continue
		if not count.has(t):
			order.append(t)
		count[t] = int(count.get(t, 0)) + 1
	order.sort_custom(func(x, y): return _sys_rank(x) < _sys_rank(y) or (_sys_rank(x) == _sys_rank(y) and _pname(x) < _pname(y)))
	var key := str(order) + str(count)
	if key == _sys_key:
		return
	_sys_key = key
	for c in _sys_flow.get_children():
		c.queue_free()
	if order.is_empty():
		var none := Label.new()
		none.text = "Nothing yet: place a cockpit, a reactor and a thruster."
		none.modulate = Color(1, 1, 1, 0.6)
		none.add_theme_font_size_override("font_size", 12)
		_sys_flow.add_child(none)
		return
	for t in order:
		var b := Button.new()
		b.text = ("%d %s" % [count[t], _pname(t)]) if count[t] > 1 else _pname(t)
		b.icon = RoomArt.tex("icon_" + RoomArt.icon_name(t))
		b.expand_icon = false
		b.add_theme_constant_override("icon_max_width", 18)
		b.add_theme_font_size_override("font_size", 12)
		var acc: Color = _hue(t)
		b.add_theme_color_override("icon_normal_color", acc.lightened(0.2))
		b.add_theme_color_override("icon_hover_color", Color.WHITE)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(acc.darkened(0.75), 0.9)
		sb.border_color = Color(acc, 0.8)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 4
		sb.content_margin_right = 6
		var sh := sb.duplicate()
		sh.bg_color = Color(acc.darkened(0.45), 0.95)
		sh.set_border_width_all(2)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sh)
		b.add_theme_stylebox_override("pressed", sh)
		b.tooltip_text = "%s\n%s" % [_pname(t), _tip(t)] if _tip(t) != "" else _pname(t)
		b.mouse_entered.connect(func(): _find_type = t; _ed_dirty = true; _say_find(t))
		b.mouse_exited.connect(func(): if _find_type == t: _find_type = ""; _ed_dirty = true)
		b.pressed.connect(_find_go.bind(t))
		_sys_flow.add_child(b)


static func _sys_rank(t: String) -> int:
	var f := Defs.family(t)
	if f in ["helm", "bridge", "command"]: return 0
	if f in ["reactor", "core_s"] or t == "core_s": return 1
	if f in ["thruster", "booster"]: return 2
	if f == "shield": return 3
	if DesignLib.is_weapon(t): return 4
	if f == "pd": return 5
	return 6


func _say_find(t: String) -> void:
	var decks := {}
	for a in cells:
		if cells[a][0] == t and not cells[a][4]:
			decks[a.y] = int(decks.get(a.y, 0)) + 1
	var parts := []
	var ks := decks.keys()
	ks.sort()
	for y in ks:
		parts.append("%d on %s" % [decks[y], DesignLib.deck_name(y)])
	_say("%s: %s. Click the chip to go there." % [_pname(t), ", ".join(parts)])


## Side view row name: what the deck is, never a bare number next to a word.
static func _deck_label(y: int) -> String:
	if y == 0:
		return DesignLib.deck_name(0)
	return "%s · %s" % [DesignLib.deck_name(y), "above" if y > 0 else "below"]


func _find_go(t: String) -> void:
	var best = null
	for a in cells:
		if cells[a][0] == t and not cells[a][4]:
			if best == null or absi(a.y - layer) < absi(best.y - layer):
				best = a
	if best != null:
		_set_layer(best.y)
		_find_type = t
		_ed_dirty = true


## Hovered chip: its parts on this deck get a bright pulsing frame; parts
## of that kind on other decks get a dashed frame and their deck number.
func _draw_find() -> void:
	if _find_type == "":
		return
	var ed := _ed
	var font := ThemeDB.fallback_font
	var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 160.0)
	for a in cells:
		var e: Array = cells[a]
		if e[0] != _find_type or e[4]:
			continue
		var sz := DesignLib.footprint(e[0], e[3])
		var r := _cell_rect(a, sz)
		if layer >= a.y and layer < a.y + sz.y:
			ed.draw_rect(r.grow(3.0), Color(1, 1, 1, pulse), false, 3.0)
			ed.draw_rect(r.grow(6.0), Color(0, 0, 0, 0.7), false, 2.0)
		else:
			_dashed_rect(r.grow(2.0), Color(1, 1, 1, 0.75))
			var w := DesignLib.deck_name(a.y)
			ed.draw_string_outline(font, r.position + Vector2(2, -4), w, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(0, 0, 0, 0.9))
			ed.draw_string(font, r.position + Vector2(2, -4), w, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


## Room tags (G 2026-12-18: everything clear at a glance, FTL-like): every
## system on this deck gets its colour wash, an outline and a flat FTL icon
## on a dark badge, plus its name when the room is wide enough. Drawn over
## the floor plan so the walk view never hides what a room is.
const TAG_SKIP := ["hull", "armor", "spikes", "wedge", "nose"]

func _draw_room_tags() -> void:
	var ed := _ed
	var font := ThemeDB.fallback_font
	for a in cells:
		var e: Array = cells[a]
		var t: String = e[0]
		if e[4] or Defs.family(t) in TAG_SKIP or t in TAG_SKIP:
			continue
		var sz := DesignLib.footprint(t, e[3])
		if not (layer >= a.y and layer < a.y + sz.y):
			continue
		var r := _cell_rect(a, sz).grow(-1.0)
		var acc: Color = _hue(t)
		ed.draw_rect(r, Color(acc, 0.0 if not interior_view else 0.13 if _real() else 0.16))
		ed.draw_rect(r, Color(acc, 0.8), false, 2.0 if minf(sz.x, sz.z) > 1 else 1.5)
		if t in BeamArray.PIECES or not interior_view or t == "cargo":   # the array draws its own symbols
			continue   # the part tile already shows its icon; storage rooms get one tag per room
		_tag(r, t, _pname(t))
		if DesignLib.is_weapon(t):
			# Who fires it: the seat chip in the corner, readable over the plan.
			var sc: Color = SEAT_COLORS.get(e[1], Color.WHITE)
			var tag := r.position + Vector2(9, 9)
			ed.draw_circle(tag, 8.0, Color(0.02, 0.03, 0.05, 0.95))
			ed.draw_arc(tag, 8.0, 0, TAU, 16, sc, 1.5)
			ed.draw_string(font, tag + Vector2(-3.5, 4.5), SEAT_DIGIT.get(e[1], "?"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, sc)


## The room on a neighbouring deck over or under a cell, or null. Grey skin and
## corridor laid by itself are no room.
func _room_at(p: Vector3i):
	var a = _owner.get(p)
	return null if a == null or _auto.has(a) else a


## The rooms on the deck above (or below) the cells you point at: one cell with
## an empty hand, all that the part in your hand would cover.
func _rooms_level(p: Vector3i, up: bool) -> Array:
	var spots := [p]
	if not _hand_empty and not _just_looking(_held_why(p)):
		spots = DesignLib.covered([tool, p.x, p.y, p.z, "", "", rot])
	var out := []
	for q in spots:
		var a = _room_at(q + (Vector3i.UP if up else Vector3i.DOWN))
		if a != null and a != _owner.get(q) and not a in out and not (q + (Vector3i.UP if up else Vector3i.DOWN)) in spots:
			out.append(a)
	return out


## "Above: Cannon M. Below: nothing." (vision, 29 Dec). Nothing at all when
## both are empty.
func _above_below(p: Vector3i) -> String:
	var said := []
	for up in [true, false]:
		var names := []
		for a in _rooms_level(p, up):
			if not _pname(cells[a][0]) in names:
				names.append(_pname(cells[a][0]))
		said.append("nothing" if names.is_empty() else ", ".join(names))
	return "" if said == ["nothing", "nothing"] else "Above: %s. Below: %s." % said


## Only those rooms get an outline, only while you point: the ones above dashed.
func _draw_above_below() -> void:
	if not _hover_ok or door_mode:
		return
	for up in [false, true]:
		for a in _rooms_level(_hover, up):
			var r := _cell_rect(Vector3i(a.x, layer, a.z), DesignLib.footprint(cells[a][0], cells[a][3])).grow(1.0)
			_ed.draw_rect(r, Color(0, 0, 0, 0.8), false, 5.0)
			if not up:
				_ed.draw_rect(r, Color(1, 1, 1, 0.9), false, 2.0)
				continue
			var cn := [r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y)]
			for i in 4:
				_ed.draw_dashed_line(cn[i], cn[(i + 1) % 4], Color(1, 1, 1, 0.95), 2.5, 6.0)


## Ladders stand above the room icons, at the right edge of their cell: an arrow
## up or down. Under a small room's icon nobody saw them (29 Dec).
func _draw_ladders() -> void:
	if door_mode:
		return
	for k: Vector4i in doors:
		if not Doorways.is_deck_hatch(k) or (k.y != layer and k.y != layer - 1):
			continue
		var at := Vector3i(k.x, layer, k.z)
		var r := _cell_rect(at)
		var a = _owner.get(at)
		if a != null and DesignLib.is_weapon(cells[a][0]):   # clear of the sign that says who fires it
			var all := _cell_rect(a, DesignLib.footprint(cells[a][0], cells[a][3]))
			r = Rect2(all.end - r.size, r.size)
		_ladder_mark(r, k.y == layer)


## A ladder with an arrow, white on dark: no triangle and no amber, those are
## the marks for "put this right" (vision, 29 Dec).
func _ladder_mark(r: Rect2, up: bool) -> void:
	var side := clampf(r.size.x * 0.56, 11.0, 20.0)
	var box := Rect2(r.end.x - side, r.position.y if up else r.end.y - side, side, side)
	# Clear of names and signs: another corner of its cell, or just above or
	# below the plate that is in the way.
	var spots := [box.position, r.position, r.end - box.size, Vector2(r.position.x, r.end.y - side), Vector2(r.end.x - side, r.position.y)]
	for q in _plates:
		if q.intersects(r):
			spots.append_array([Vector2(box.position.x, q.position.y - side - 2.0), Vector2(box.position.x, q.end.y + 2.0), Vector2(q.end.x + 2.0, box.position.y), Vector2(q.position.x - side - 2.0, box.position.y)])
	var best := INF
	for at: Vector2 in spots:
		var on := Rect2(at, box.size)
		var bad: float = _plates.reduce(func(sum, q): return sum + q.grow(1.5).intersection(on).get_area(), 0.0) * 10.0 + at.distance_to(box.position) * 0.1
		if bad < best:
			best = bad
			r.position = at
	box.position = r.position
	_plates.append(box)
	_ed.draw_rect(box, Color(0.02, 0.03, 0.05, 0.92))
	var c := LADDER_MARK
	var small := side < 15.0   # from afar only the ladder, its arrow would be a smudge
	var wide := 1.0 if small else 1.5
	var x := box.position.x + side * (0.26 if small else 0.14)
	var w := side * (0.48 if small else 0.36)
	var y0 := box.position.y + side * 0.1
	var y1 := box.end.y - side * 0.1
	_ed.draw_line(Vector2(x, y0), Vector2(x, y1), c, wide)
	_ed.draw_line(Vector2(x + w, y0), Vector2(x + w, y1), c, wide)
	for q in 3:
		var y := lerpf(y0, y1, 0.2 + 0.3 * q)
		_ed.draw_line(Vector2(x, y), Vector2(x + w, y), c, wide)
	if small:
		return
	var ax := box.position.x + side * 0.76
	var tip := y0 if up else y1
	var way := 1.0 if up else -1.0
	_ed.draw_line(Vector2(ax, y0), Vector2(ax, y1), c, 1.5)
	_ed.draw_line(Vector2(ax, tip), Vector2(ax - side * 0.14, tip + way * side * 0.2), c, 1.5)
	_ed.draw_line(Vector2(ax, tip), Vector2(ax + side * 0.14, tip + way * side * 0.2), c, 1.5)


const LADDER_MARK := Color(0.93, 0.96, 1.0)


## One room tag: FTL icon on a dark badge, name under it if it fits.
func _tag(r: Rect2, t: String, name: String, col := Color(0.95, 0.97, 1.0)) -> void:
		var ed := _ed
		var font := ThemeDB.fallback_font
		var acc: Color = _hue(t)
		var side := clampf(minf(r.size.x, r.size.y) * 0.55, 12.0, 40.0)
		if side > minf(r.size.x, r.size.y) - 2.0:
			side = maxf(8.0, minf(r.size.x, r.size.y) - 2.0)
		# Every room 2+ cells wide both ways is named; smaller ones show the
		# icon only and name themselves on hover (one rule, vision 2026-12-18).
		var fs := int(clampf(_ed_cs * 0.32, 9.0, 13.0))
		var tw := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		while tw + 6.0 > r.size.x and fs > 8:
			fs -= 1
			tw = font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var big := minf(r.size.x, r.size.y) >= _ed_cs * 1.8
		if big and r.size.y < side + fs + 8.0:
			side = maxf(10.0, r.size.y - fs - 10.0)
		var show_name := big and tw + 4.0 <= r.size.x
		var c := r.get_center() - Vector2(0, (fs * 0.6) if show_name else 0.0)
		var br := Rect2(c - Vector2(side, side) * 0.5, Vector2(side, side))
		if _real():   # icon and name on one dark plate at the room's foot: the machine stays free
			_foot_plate(r, t, name, col, acc, show_name, tw, fs)
			return
		ed.draw_rect(br.grow(2.0), Color(0.02, 0.03, 0.05, 0.85))
		ed.draw_rect(br.grow(2.0), Color(acc, 0.9), false, 1.5)
		var ic: Texture2D = RoomArt.tex("icon_" + RoomArt.icon_name(t))
		if ic:
			ed.draw_texture_rect(ic, br.grow(-side * 0.08), false, acc.lightened(0.25))
		if show_name:
			var p := Vector2(r.get_center().x - tw * 0.5, br.end.y + fs + 3.0)
			ed.draw_string_outline(font, p, name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.9))
			ed.draw_string(font, p, name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


var _plates: Array[Rect2] = []   # signs drawn this time: a ladder steps aside for them


func _bolts(r: Rect2) -> void:
	var d := maxf(1.2, r.size.x * 0.05)
	for k in [Vector2(0.16, 0.16), Vector2(0.84, 0.16), Vector2(0.16, 0.84), Vector2(0.84, 0.84)]:
		_ed.draw_circle(r.position + r.size * k, d, Color(0.86, 0.91, 1.0, 0.95))


func _foot_plate(r: Rect2, t: String, name: String, col: Color, acc: Color, show_name: bool, tw: float, fs: int) -> void:
	var font := ThemeDB.fallback_font
	# Big rooms say from afar what they are (vision, 29 Dec): the sign takes
	# half the room, the name its foot; the machine shows beside it.
	var big := minf(r.size.x, r.size.y) >= _ed_cs * 1.8
	var side := clampf(minf(r.size.x, r.size.y) * 0.54, 11.0, 58.0) if big else clampf(_ed_cs * 0.62, 11.0, 30.0)
	if show_name:
		side = minf(side, r.size.y - fs - 12.0)
	var plates := [Rect2(r.position + Vector2(4, 4), Vector2(side, side)) if big else Rect2(r.get_center().x - side * 0.5, r.end.y - side - 3.0, side, side)]
	if show_name:
		plates.append(Rect2(r.get_center().x - tw * 0.5 - 2.0, r.end.y - fs - 6.0, tw + 4.0, fs + 3.0))
	_plates.append_array(plates)
	for q: Rect2 in plates:
		_ed.draw_rect(q.grow(1.5), Color(0.02, 0.03, 0.05, 0.88))
		_ed.draw_rect(q.grow(1.5), Color(acc, 0.75), false, 1.0)
	var ic: Texture2D = RoomArt.tex("icon_" + RoomArt.icon_name(t))
	if ic:
		_ed.draw_texture_rect(ic, Rect2(plates[0].position, Vector2(side, side)).grow(-side * 0.06), false, acc.lightened(0.3))
	if show_name:
		_ed.draw_string(font, Vector2(plates[1].position.x + 2.0, plates[1].end.y - 3.5), name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _built_types() -> Array:
	return cells.values().filter(func(e): return not e[4]).map(func(e): return e[0])


## The gun whose reach is shown: the one pointed at, else the one in the hand.
func _range_part() -> String:
	if door_mode:
		return ""
	if _hover_ok and _owner.has(_hover) and RangeLine.reach(cells[_owner[_hover]][0]) > 0.0:
		return cells[_owner[_hover]][0]
	return tool if not _hand_empty and RangeLine.reach(tool) > 0.0 else ""


## The true reach of an explosive charge: in the hand, or pointed at.
func _draw_blast_reach() -> void:
	if door_mode or not _hover_ok:
		return
	var at := []
	if _owner.has(_hover) and cells[_owner[_hover]][0] == "charge":
		at = [_owner[_hover]]
	elif not _hand_empty and tool == "charge" and _held_why(_hover) == "":
		at = _sym(_hover, Vector3i.ONE, "").map(func(k): return k[0])
	var font := ThemeDB.fallback_font
	for p in at:
		var c := _cell_rect(p).get_center()
		var r := Defs.CHARGE_RADIUS * _ed_cs
		_ed.draw_circle(c, r, Color(BAD_COLOR, 0.12))
		_ed.draw_arc(c, r, 0, TAU, 48, BAD_COLOR, 2.5)
		if p != at[0]:
			continue   # the mirror copy's ring needs no second label over the first
		var w := "BLAST  %s m" % _num(Defs.CHARGE_RADIUS * DesignLib.CELL_M)
		var tp := Vector2(c.x - font.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x * 0.5, c.y - r - 6.0)
		_ed.draw_string_outline(font, tp, w, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 5, Color(0.02, 0.03, 0.05))
		_ed.draw_string(font, tp, w, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, BAD_COLOR.lightened(0.35))


func _icon_rect(r: Rect2) -> Rect2:
	var side := minf(r.size.x, r.size.y) * 0.92
	return Rect2(r.get_center() - Vector2(side, side) * 0.5, Vector2(side, side))


## Armour on the grid. Auto skin = grey hatched tile, thin edge. Armour the
## player placed = brighter plate, thick edge and a bolt in each corner, so
## the two read apart by shape, not only shade (vision 2026-12-19).
## Four points out of the plate: spike plates in the grid.
func _draw_spikes(r: Rect2, alpha: float) -> void:
	var ed := _ed
	var c := r.get_center()
	for d in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		var out: Vector2 = d * r.size.x * 0.42
		var side: Vector2 = d.orthogonal() * r.size.x * 0.16
		ed.draw_colored_polygon(PackedVector2Array([c + out, c + out * 0.35 + side, c + out * 0.35 - side]), Color(0.86, 0.89, 0.93, alpha))


func _draw_plate(r: Rect2, alpha: float, hand: bool) -> void:
	var ed := _ed
	if not hand:
		ed.draw_rect(r, Color(0.38, 0.43, 0.51, alpha))
		_hatch(r, Color(0.2, 0.23, 0.29, 0.6 * alpha))
		ed.draw_rect(r, Color(0.62, 0.68, 0.76, 0.6 * alpha), false, 1.0)
		return
	ed.draw_rect(r, Color(0.56, 0.6, 0.67, alpha))
	ed.draw_rect(r, Color(0.86, 0.9, 0.95, 0.9 * alpha), false, 2.0)
	var b := maxf(1.5, minf(r.size.x, r.size.y) * 0.09)
	var ins := b + 2.5
	for cn: Vector2 in [r.position + Vector2(ins, ins), Vector2(r.end.x - ins, r.position.y + ins), r.end - Vector2(ins, ins), Vector2(r.position.x + ins, r.end.y - ins)]:
		ed.draw_circle(cn, b, Color(0.12, 0.14, 0.18, alpha))


## One part in the grid. Hull = dark corridor floor, armour = bright hatched
## plate (reads apart at a glance), systems = their model's icon on a tile in
## the part colour, weapons tagged with the seat that fires them.
func _draw_part(a: Vector3i, e: Array, sz: Vector3i, alpha: float) -> void:
	var ed := _ed
	var r := _cell_rect(a, sz).grow(-1.0)
	var t: String = e[0]
	var col: Color = Defs.MODULES[t].color
	var is_auto := _auto.has(a)
	if e[4]:
		# Ghost: planned, not built. Dashed outline and a faint icon.
		_dashed_rect(r, Color(0.8, 0.85, 1.0, 0.7))
		var ic: Texture2D = _icons.get(t)
		if ic:
			ed.draw_texture_rect(ic, _icon_rect(r), false, Color(1, 1, 1, 0.45))
		if _ed_cs >= 20.0:
			var gf := ThemeDB.fallback_font
			var gw := gf.get_string_size("GHOST", HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			ed.draw_string_outline(gf, Vector2(r.get_center().x - gw * 0.5, r.end.y - 3.0), "GHOST", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 4, Color(0.02, 0.03, 0.05))
			ed.draw_string(gf, Vector2(r.get_center().x - gw * 0.5, r.end.y - 3.0), "GHOST", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.85, 0.9, 1.0))
		return
	match "real" if _real() and alpha == 1.0 else t:
		"real":
			# It stands there itself; armour you laid by hand shows its bolts.
			if t == "armor" and not is_auto:
				_bolts(r)
		"hull":
			ed.draw_rect(r, Color(0.13, 0.16, 0.22, alpha))
			ed.draw_rect(r.grow(-_ed_cs * 0.18), Color(0.17, 0.21, 0.29, alpha))
		"wedge", "nose":
			var pts := PackedVector2Array()
			for q in PartShapes.outline(PartShapes.shape_of(t), e[2]):
				pts.append(r.get_center() + q * r.size.x)
			ed.draw_colored_polygon(pts, Color(0.44, 0.49, 0.57, alpha))
			pts.append(pts[0])
			ed.draw_polyline(pts, Color(0.62, 0.68, 0.76, 0.8 * alpha), 1.5)
		"armor":
			_draw_plate(r, alpha, not is_auto)
		"spikes":
			_draw_plate(r, alpha, true)
			_draw_spikes(r, alpha)
		_:
			ed.draw_rect(r, Color(col.darkened(0.62), alpha))
			ed.draw_rect(r, Color(col.lightened(0.1), 0.85 * alpha), false, 2.0 if minf(sz.x, sz.z) > 1 else 1.0)
			var ic: Texture2D = _icons.get(t)
			if ic:
				ed.draw_texture_rect(ic, _icon_rect(r), false, Color(1, 1, 1, alpha))
			else:
				ed.draw_string(ThemeDB.fallback_font, r.get_center() + Vector2(-_ed_cs * 0.25, _ed_cs * 0.2), _pname(t).left(1), HORIZONTAL_ALIGNMENT_LEFT, -1, int(_ed_cs * 0.6), col)
	if DesignLib.is_weapon(t):
		var sc: Color = SEAT_COLORS.get(e[1], Color.WHITE)
		var tag := r.position + Vector2(_ed_cs * 0.2, _ed_cs * 0.2)
		ed.draw_circle(tag, _ed_cs * 0.18, Color(0.02, 0.03, 0.05, 0.9))
		if _ed_cs >= 14.0:
			ed.draw_string(ThemeDB.fallback_font, tag + Vector2(-_ed_cs * 0.09, _ed_cs * 0.1), SEAT_DIGIT.get(e[1], "?"), HORIZONTAL_ALIGNMENT_LEFT, -1, int(_ed_cs * 0.3), sc)
		else:
			ed.draw_circle(tag, _ed_cs * 0.12, sc)
	if _faces(t) and (Defs.family(t) == "shield" or DesignLib.is_weapon(t)):
		var shield := Defs.family(t) == "shield"
		var d: Vector3 = DesignLib.arc_dir_of(_entry(a, e)) if shield else DesignLib.gun_dir_of(_entry(a, e))
		var bad: bool = not shield and not e[4] and cells.has(a) and _gun_blocked(a)
		var acol := Color(BAD_COLOR, 0.95) if bad else Color(1, 1, 1, 0.8 if (shield or e[2] != "") else 0.45)
		var c := r.get_center()
		var v := Vector2(d.x, d.z)
		if v.length() > 0.1:
			var tip := c + v * minf(r.size.x, r.size.y) * 0.5
			ed.draw_line(c, tip, acol, 3.0 if bad else 2.0)
			ed.draw_circle(tip, 4.0 if bad else 3.0, acol)
		elif not shield:
			# Up or down: a ring (up) or a dot (down) in the middle of the part.
			if d.y > 0.0:
				ed.draw_arc(c, minf(r.size.x, r.size.y) * 0.22, 0, TAU, 16, acol, 2.0)
			else:
				ed.draw_circle(c, 3.0, acol)


## Nobody can walk or work here. Never stripes: those say "keep this free".
func _crosses(r: Rect2, c: Color) -> void:
	var n := Vector2i(maxi(1, roundi(r.size.x / 15.0)), maxi(1, roundi(r.size.y / 15.0)))
	var step := r.size / Vector2(n)
	var h := minf(step.x, step.y) * 0.24
	for i in n.x:
		for j in n.y:
			var m := r.position + Vector2(i + 0.5, j + 0.5) * step
			_ed.draw_line(m - Vector2(h, h), m + Vector2(h, h), c, 2.0)
			_ed.draw_line(m + Vector2(-h, h), m + Vector2(h, -h), c, 2.0)


func _hatch(r: Rect2, c: Color) -> void:
	var step := maxf(4.0, _ed_cs * 0.25)
	var k := -r.size.y
	while k < r.size.x:
		var a := Vector2(r.position.x + maxf(k, 0.0), r.position.y + maxf(-k, 0.0))
		var len := minf(r.size.x - maxf(k, 0.0), r.size.y - maxf(-k, 0.0))
		if len > 0.0:
			_ed.draw_line(a, a + Vector2(len, len), c, 1.0)
		k += step


func _dashed_rect(r: Rect2, c: Color) -> void:
	var pts := [r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y), r.position]
	for i in 4:
		_ed.draw_dashed_line(pts[i], pts[i + 1], c, 1.5, 5.0)


## A shield bubble seen from above: the covered wedge and its curved edge.
func _cap_2d(cap: Dictionary, cs: float, strong: bool) -> void:
	var d: Vector3 = cap.dir
	if absf(d.y) > 0.5:
		return
	var c3: Vector3 = cap.centre
	var o := _ed_origin() + Vector2(c3.x, c3.z) * cs
	var r: float = float(cap.reach) * cs
	var half := deg_to_rad(float(cap.half))
	_fan(o, Vector2(d.x, d.z), half, r, Color(0.62, 0.5, 1.0, 0.13 if strong else 0.05))
	var a0 := Vector2(d.x, d.z).angle()
	var pts := PackedVector2Array()
	for k in 33:
		var t := a0 - half + 2.0 * half * k / 32.0
		pts.append(o + Vector2(cos(t), sin(t)) * r)
	_ed.draw_polyline(pts, Color(0.8, 0.7, 1.0, 0.9 if strong else 0.35), 3.0 if strong else 1.5)


## rim: a faint fill with a clear edge, so the ship under it stays readable.
func _fan(o: Vector2, dir: Vector2, half: float, radius: float, c: Color, rim := false) -> void:
	if dir.length() < 0.01:
		return
	var a0 := dir.angle()
	var pts := PackedVector2Array([o])
	for k in 25:
		var t := a0 - half + 2.0 * half * k / 24.0
		pts.append(o + Vector2(cos(t), sin(t)) * radius)
	_ed.draw_colored_polygon(pts, c)
	if rim:
		pts.append(o)
		_ed.draw_polyline(pts, Color(c, 0.4), 1.5)


# --- Part icons ------------------------------------------------------------------------

static var _icon_store := {}   # colour of the hull -> the parts' pictures


func _give_picture(t: String) -> void:
	var ic: TextureRect = _part_buttons[t].get_meta("icon_rect")
	ic.texture = _icons[t]
	ic.modulate.a = 1.0


static func _sign_of(t: String) -> Texture2D:
	return RoomArt.bar_icon(t) if ResourceLoader.exists(RoomArt.ICON_DIR + "icon_" + RoomArt.icon_name(t) + ".png") else null


## The parts' pictures as they ship with the game (tools/part_pictures.sh), all there
## at once: taken one by one, a first look at the parts list was grey signs (vision, 29 Dec).
const BAKED := "res://assets/builder/parts.png"
const BAKED_ROW := 10


static func _baked() -> Dictionary:
	var out := {}
	if not ResourceLoader.exists(BAKED):
		return out
	var tex: Texture2D = load(BAKED)
	var f: JSON = load(BAKED.get_basename() + ".json")   # as a resource, so an exported game has it
	var names: Array = f.data if f else []
	for i in names.size():
		var a := AtlasTexture.new()
		a.atlas = tex
		a.region = Rect2(i % BAKED_ROW * 128, i / BAKED_ROW * 128, 128, 128)
		out[names[i]] = a
	return out


func _bake_ships(write: bool) -> void:
	if write:
		await ShipPortrait.bake()
	get_tree().quit(0 if write or await ShipPortrait.check() else 1)


## Dev: writes that file, or says which pictures no longer look like the part.
func _bake_icons(write: bool) -> void:
	var names: Array = _icons.keys().filter(func(t): return not t in NO_MODEL)
	names.sort()
	if write:
		var all := Image.create(BAKED_ROW * 128, ceili(names.size() / float(BAKED_ROW)) * 128, false, Image.FORMAT_RGBA8)
		for i in names.size():
			var img: Image = _icons[names[i]].get_image()
			img.clear_mipmaps()
			img.convert(Image.FORMAT_RGBA8)
			all.blit_rect(img, Rect2i(0, 0, 128, 128), Vector2i(i % BAKED_ROW, i / BAKED_ROW) * 128)
		DirAccess.make_dir_recursive_absolute(BAKED.get_base_dir())
		all.save_png(BAKED)
		FileAccess.open(BAKED.get_basename() + ".json", FileAccess.WRITE).store_string(JSON.stringify(names))
		print("PART PICTURES written: %d" % names.size())
	else:
		var old := _baked()
		var off := []
		var worst := 0.0
		for t in names:
			if not old.has(t):
				off.append(t + " missing")
				continue
			var far := ShipPortrait.apart(_icons[t], old[t])
			if far > ShipPortrait.STALE * (3.0 if t in ["helm", "gun_desk", "bridge", "command"] else 1.0):   # their screens move
				off.append("%s %.3f" % [t, far])
			else:
				worst = maxf(worst, far)
		print("PART PICTURES %s %s (the others up to %.3f of %.2f)" % ["PASS" if off.is_empty() else "FAIL, run tools/part_pictures.sh:", ", ".join(off), worst, ShipPortrait.STALE])
		get_tree().quit(0 if off.is_empty() else 1)
		return
	get_tree().quit(0)


## Every part's picture for the catalogue: the ones that ship with the game, or the
## models taken once where the hull has another colour or a part is new.
func _render_icons() -> void:
	var of_team := Clarity.hull(TEAM).to_html()
	var cli := OS.get_cmdline_user_args()
	var bake := cli.has("--bake-icons") or cli.has("--icons-check")
	if not _icon_store.has(of_team) and not bake:
		var ready := _baked()
		for t in Defs.MODULES:
			if t in NO_MODEL and not t in HIDDEN_PARTS:
				ready[t] = RoomArt.bar_icon(t)
		if not ready.is_empty():
			_icons = ready
			for t in _part_buttons:
				if _icons.has(t):
					_give_picture(t)
			_tool_icon.texture = _icons.get(tool)
			if of_team == Clarity.TEAM_HULL[0].to_html() and Defs.MODULES.keys().all(func(t): return ready.has(t) or t in HIDDEN_PARTS) and not Array(cli).any(func(a): return a.begins_with("--save-icons=")):
				_icon_store[of_team] = ready
	if _icon_store.has(of_team):   # taken before: the builder opened a second time
		_icons = _icon_store[of_team]
		for t in _part_buttons:
			if _icons.has(t):
				_give_picture(t)
		_tool_icon.texture = _icons.get(tool)
		_icons_done = true
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(256, 256)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.77, 0.86)   # small and on a dark tile: brighter than in space
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.7
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	vp.add_child(cam)
	cam.position = Vector3(2.2, 2.0, 2.6)
	cam.look_at(Vector3.ZERO)
	cam.current = true
	var holder := Node3D.new()
	vp.add_child(holder)
	# The open tab's parts first, also when you change tabs meanwhile.
	var turn: Array = _cat_parts(_cat).duplicate()
	for t in Defs.MODULES:
		if not t in turn and not t in HIDDEN_PARTS:
			turn.append(t)
	while not turn.is_empty():
		var here: Array = turn.filter(func(p): return _part_buttons.has(p))
		var t: String = turn[0] if here.is_empty() else here[0]
		turn.erase(t)
		for c in holder.get_children():
			c.free()
		var sz := DesignLib.footprint(t)
		var col := Clarity.hull(TEAM).lerp(Defs.MODULES[t].color, 0.08 if t in ["hull", "armor", "spikes"] else 0.35)
		if t in AS_ROOM:
			holder.add_child(BuilderArt.cutaway(t, TEAM, Vector3.ZERO, sz))
		else:
			var part := Art.make_part(t, TEAM, Art.body_material(col), Vector3.ZERO, Vector3i.ONE, false)
			part.root.scale = Vector3(sz)
			holder.add_child(part.root)
		cam.size = maxf(1.9, float(maxi(sz.x, maxi(sz.y, sz.z))) * 1.75) * 1.4
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		# No model of its own yet: the sign its room carries aboard, not one
		# more blue box (first-timer round, 24 Dec).
		_icons[t] = RoomArt.bar_icon(t) if t in NO_MODEL else ImageTexture.create_from_image(_filled(img))
		if _part_buttons.has(t) and is_instance_valid(_part_buttons[t]):
			_give_picture(t)
		if t == tool:
			_tool_icon.texture = _icons[t]
	vp.queue_free()
	_icon_store[of_team] = _icons
	_icons_done = true
	if bake:
		_bake_icons(cli.has("--bake-icons"))
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--save-icons="):   # dev: the tiles as files, for the learn sheets
			for t in _icons:
				_icons[t].get_image().save_png("%s/tile_%s.png" % [a.trim_prefix("--save-icons="), t])
			get_tree().quit(0)


## The part fills its picture: half of every tile was empty (29 Dec).
static func _filled(img: Image) -> Image:
	var u := img.get_used_rect()
	if u.size.x < 4 or u.size.y < 4:
		return img
	var side := maxi(u.size.x, u.size.y) + 4
	var out := Image.create(side, side, false, img.get_format())
	out.blit_rect(img, u, Vector2i((side - u.size.x) / 2, (side - u.size.y) / 2))
	out.resize(128, 128, Image.INTERPOLATE_LANCZOS)
	out.generate_mipmaps()
	return out


## Vision, 24 Dec: Auto looks forward from the middle columns unless the ship
## stands there, tips are marked one at a time, a part in hand always places.
func _mark_and_way_test() -> Array:
	var fails := []
	_new()
	_set_tool("laser_m")
	_set_seat("gun1", false)
	_set_facing("")
	_set_layer(1)
	var roof := Vector3i(0, 1, 1)
	_place(roof)
	if not cells.has(roof) or DesignLib.gun_dir_of(_entry(roof, cells[roof])) != Vector3.FORWARD:
		fails.append("a gunner's gun on the middle line, behind the middle, does not face forward")
	_set_tool("laser")
	_place(Vector3i(0, 1, 5))   # astern of it, no hull below: only the line counts
	var back := Vector3i(0, 1, 5)
	if _way(back) == "front" or _way_stop == "":
		fails.append("Auto looks forward into the ship's own %s" % cells[roof][0])
	var side := Vector3i(3, 1, 1)
	if _way(side) != "":
		fails.append("Auto changes a gun at the side")
	_set_seat("helm", false)
	_set_layer(0)
	_new()
	cells.erase(Vector3i(0, 0, 1))   # no thruster: an orange mark behind the ship
	_rebuild_owner()
	_reskin()
	_refresh_info_now()
	for i in _issues.size():
		if (_issues[i].sev != DesignLib.STOP) != _mark_folded(i):
			fails.append("%s: only orange stands on the grid by itself" % _issues[i].tag)
		if _issues[i].sev != DesignLib.STOP:
			_point_tip(i)
			if _mark_folded(i):
				fails.append("%s: pointing at the tip does not mark it" % _issues[i].tag)
			_point_tip(-1)
	# One guard for each half: the same click, with a part and without.
	var spot: Array = _issues.filter(func(it): return it.kind == "no_thrust")
	if spot.is_empty() or spot[0].cells.is_empty():
		fails.append("no NO THRUSTERS mark to click")
		return fails
	_badge_hits = [[Rect2(_cell_rect(spot[0].cells[0]).position, Vector2(20, 20)), _issues.find(spot[0])]]
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = _badge_hits[0][0].get_center()
	_hover = spot[0].cells[0]
	_hover_ok = true
	_empty_hand()
	_check_hi_t = 0.0
	var had := cells.size()
	_editor_input(ev)
	if _check_hi_t <= 0.0 or cells.size() != had:
		fails.append("an empty hand on a mark does not open its line in CHECKS")
	_ed_drag = 0
	_check_hi_t = 0.0
	_set_tool("thruster")
	_hover = spot[0].cells[0]
	_hover_ok = true
	_editor_input(ev)
	_ed_drag = 0
	if _check_hi_t > 0.0 or not cells.values().any(func(e): return e[0] == "thruster"):
		fails.append("a click on a mark with a part in hand does not place it")
	return fails


## CREW NEEDED: who counts, the edge of the carrying, the words, the tip.
func _crew_need_test() -> Array:
	var fails := []
	for w in [["Dart", 1], ["Mallet", 1], ["Ranger", 2], ["Tug", 2], ["Lancer", 3], ["Lighthouse", 5], ["Outpost", 0]]:
		var n: int = CrewNeed.of(DesignLib.get_design(w[0]).cells).n
		if n != w[1]:
			fails.append("%s: %d people counted, wanted %d" % [w[0], n, w[1]])
	# One large control room runs what it reaches, and only whole seats.
	var hull := [["helm", 0, 0, -2, "", "", 0, false], ["reactor", 0, 0, 0, "", "", 0, false],
		["laser", 2, 0, 0, "gun1", "", 0, false], ["laser", -2, 0, 0, "gun2", "", 0, false]]
	if CrewNeed.of(hull).n != 3:
		fails.append("two gunner seats and a pilot are not three people")
	var room := ["control_l", 0, 0, 3, "", "", 0, false]
	var led := CrewNeed.of(hull + [room])
	if led.n != 2 or not CrewNeed.jobs(led).contains("1 in the control room runs 2 guns"):
		fails.append("a large control room does not take over two gunner seats: %s" % CrewNeed.jobs(led))
	led = CrewNeed.of(hull + [room, ["laser", 0, 0, 40, "gun1", "", 0, false]])
	if led.n != 3 or led.guns != ["gun1"]:
		fails.append("a seat with one gun out of the room's reach still needs its gunner")
	if CrewNeed.of(hull + [["control", 0, 0, 3, "", "", 0, false]]).n != 3:
		fails.append("a small control room links no guns")
	# Too much to carry for one: a tip, and one more person.
	var many := [["helm", 0, 0, -2, "", "", 0, false], ["reactor_l", 0, 0, 0, "", "", 0, false]]
	var was := CrewNeed.of(many)
	while CrewNeed.loads(many) <= CrewNeed.LOADS_BY_HAND and many.size() < 40:
		many.append(["cannon", many.size() * 2, 0, 0, "helm", "", 0, false])
	var now := CrewNeed.of(many)
	if was.n != 1 or was.carry or now.n != 2 or not now.carry or not CrewNeed.jobs(now).ends_with("1 carries batteries and shells."):
		fails.append("more than %d loads a minute do not ask for a carrier" % int(CrewNeed.LOADS_BY_HAND))
	if not DesignLib.check({"cells": many}).issues.any(func(it): return it.tag == "TOO MUCH TO CARRY") or DesignLib.check(DesignLib.get_design("Ranger")).issues.any(func(it): return it.tag == "TOO MUCH TO CARRY"):
		fails.append("TOO MUCH TO CARRY stands on the wrong ship")
	if CrewNeed.too_many({"n": 4}, 2) != "CREW NEEDED: 4. Your team is 2." or CrewNeed.too_many({"n": 2}, 2) != "" or CrewNeed.too_many({"n": 4}, 0) != "":
		fails.append("the team line is wrong")
	# What one person alone goes without (the Hive's second bay: crew, 24 Dec).
	var hive := DesignLib.alone(DesignLib.get_design("Hive").cells)
	if not hive.begins_with("Flown alone, nobody fires ") or not hive.ends_with("and Fighting drone stays off (Command Points).") or DesignLib.alone(DesignLib.get_design("Dart").cells) != "":
		fails.append("what stays off alone: Hive '%s', Dart '%s'" % [hive, DesignLib.alone(DesignLib.get_design("Dart").cells)])
	if DesignLib.alone(DesignLib.get_design("Ranger").cells).contains("Command"):
		fails.append("a Ranger alone keeps all its pilot can use")
	# The card at the mouse tells it before the click.
	var a := {"st": DesignLib.stats({"cells": hull.slice(0, 3)}), "guns": GunSum.of(hull.slice(0, 3))}
	var b := {"st": DesignLib.stats({"cells": hull}), "guns": GunSum.of(hull)}
	if not GunSum.change(a, b)[1].begins_with("Crew needed 2 → 3"):
		fails.append("the click's line hides that one more person is needed: %s" % [GunSum.change(a, b)])
	return fails


# --- Files, codes, testing ---------------------------------------------------------------

var _from := ""        # the ship of ours this one began as (AsDesigned)
var _as_designed := []  # tips it had from the start: one plain line, no marks


func _apply_design(d: Dictionary) -> void:
	_ship_no += 1
	_home = ""
	_shown.clear()
	cells.clear()
	for c in d.cells:
		cells[Vector3i(c[1], c[2], c[3])] = [c[0], c[4], c[5], c[6], c[7]]
	_rebuild_owner()
	_adopt_skin()
	doors.clear()
	_door_off.clear()
	for k in Doorways.of_design(d):
		doors[k] = true
	design_name = d.name
	_from = AsDesigned.origin(d)
	note = d.get("note", "")
	var pt: Dictionary = d.get("paint", {})
	paint = {"shade": int(pt.get("shade", 0)), "pattern": int(pt.get("pattern", 0))}
	_name_edit.text = design_name
	_set_paint("shade", paint.shade)


## `given`: this very drawing instead of the saved one of that name.
func _load(n: String, given := {}) -> void:
	_parts_mode()
	from_new = false
	_fs_fresh = false
	_one_told.clear()
	var d := DesignLib.get_design(n) if given.is_empty() else given
	_last_put = null
	_mid_swap = false
	if layer != 0:
		_set_layer(0)   # not on the deck the last ship was left on
	_side_open = false
	_fold_last = null
	_apply_design(d)
	_undo.clear()
	_redo.clear()
	_focus()
	_place_camera(true)
	if is_inside_tree() and _status:
		_refit_after_layout.call_deferred()   # the side view may have opened with it
	var names := DesignLib.names()
	_load_pick.selected = names.find(n)
	if not n in names:
		_load_pick.text = n   # a teammate's ship is not on your own list
	_home = design_name
	_rebuild()
	_mark_saved()
	_took = _saved_code if given.is_empty() else ""
	_say(_clone_line(d) if d.has("clone_swap") else "Loaded %s." % n)


## Once, when a ship saved with a clone bay opens (the part is gone).
func _clone_line(d: Dictionary) -> String:
	return "Clone bays are gone: %s has %s in its place." % [d.name, "corridor" if d.clone_swap == "hull" else "a Medbay S"]


## The design list shows the new, unsaved ship instead of the last preset
## loaded (QA builder-learn #2: "Ranger" while building "My first ship").
func _unsaved_pick() -> void:
	if _load_pick:
		_load_pick.select(-1)
		_load_pick.text = design_name if draw_along.guest() else "%s (new)" % design_name
		_load_pick.custom_minimum_size.x = maxf(170.0, ThemeDB.fallback_font.get_string_size(_load_pick.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 48.0)


## UNSAVED WORK (vision 2026-12-23): New, Load, Paste and Menu ask once
## before they replace a ship that changed since its last save.
var _saved_code := ""   # the ship as last saved, loaded or started
var _home := ""         # the saved ship on the grid: Save writes over this one, never over another
var _ship_no := 0       # counts the ships on the grid, so Undo knows when it goes back over New
var _unsaved_dlg: AskBox
var _unsaved_then := Callable()


## One of our ships, unchanged: flying or printing it needs no copy of yours.
func _as_it_is() -> bool:
	return DesignLib.is_preset(design_name) and not _is_unsaved()


func _is_unsaved() -> bool:
	if _guide and _guide.active() and _guide.lesson == "fix":
		return false   # the broken Ranger is the lesson's ship, not yours
	return not cells.is_empty() and DesignLib.to_code(_design()) != _saved_code


func _mark_saved() -> void:
	_saved_code = DesignLib.to_code(_design())


## Runs `then` now when nothing would be lost, else asks first.
func _ask_unsaved(what: String, then: Callable, asked := false) -> void:
	var line := _shared_line()
	if line != null and not asked:
		# A guest loses nothing: the ship goes on with its owner.
		draw_along.ask(line, what, _ask_unsaved.bind(what, then, true) if line.owner_id == line.me() else then)
		return
	if not _is_unsaved():
		then.call()
		return
	_unsaved_then = then
	if _unsaved_dlg == null:
		_unsaved_dlg = AskBox.new()
		_ui.add_child(_unsaved_dlg)
		_unsaved_dlg.answered.connect(_unsaved_answer)
	_unsaved_dlg.ask("Not saved yet", "%s has changes you did not save.\n\nSave: keep them, then %s.\nCancel: keep building.\nDiscard: lose them." % [
		design_name if design_name.strip_edges() != "" else "This ship", what.left(1).to_lower() + what.substr(1)],
		[["save", "Save"], ["cancel", "Cancel"], ["discard", "Discard"]], "cancel")


func _to_menu() -> void:
	if in_match:
		in_match.close()   # nothing to ask: the draft keeps itself
		return
	_ask_unsaved("Go to the menu", func(): get_tree().change_scene_to_file(MENU))


func _unsaved_answer(a: String) -> void:
	var then := _unsaved_then
	_unsaved_then = Callable()
	if not then.is_valid():
		return
	if a == "cancel" or (a == "save" and not _save()):
		# The list goes back to the ship you are still building.
		pick_back()
		if a == "cancel":
			_say("Still building %s." % design_name)
		return
	var kept := design_name
	then.call()
	if a == "save" and is_inside_tree():
		_say("Saved %s. %s" % [kept, _status.tooltip_text])


var to_print := false   # opened to design a ship, not to change the docked one: PRINT is the button
var _took := ""         # the code of the listed design that was loaded: fitted as it is, the ship takes its name
var from_new := false   # begun with New: no ship at the dock turns into it


func _new() -> void:
	_parts_mode()
	from_new = true
	_fs_fresh = true
	_fs_moved = false
	_snapshot()
	_shown.clear()   # another ship: the bars have nothing to compare with
	_one_told.clear()
	_set_tool(tool)   # a fresh frame starts with a part in hand
	_side_open = false
	_fold_last = null
	_from = ""
	cells.clear()
	_auto.clear()
	_suppressed.clear()
	doors.clear()
	_door_off.clear()
	# Symmetric about the mirror line (vision 2026-12-19: with Mirror on both
	# sides must behave the same from the first click). A 2x2 reactor can't
	# sit on a cell-centred mirror line, so the frame runs on a power core:
	# cockpit, power core, thruster 1x2 behind, all on x = 0.
	cells[Vector3i(0, 0, -1)] = ["helm", "", "", 0, false]
	cells[Vector3i(0, 0, 0)] = ["core_s", "", "", 0, false]
	cells[Vector3i(0, 0, 1)] = ["thruster", "", "", 0, false]
	_rebuild_owner()
	_reskin()
	# And its hatch (vision (d)): a new player's first sight is all ticks,
	# not a fault they did not cause.
	# On the mirror line too: at the bow, in front of the cockpit.
	var hs = Vector3i(0, 0, -2)
	if hs != null:
		cells[hs] = ["hatch", "", "", 0, false]
		_auto.erase(hs)
		_rebuild_owner()
		_reskin()
	design_name = DesignLib.free_name("My ship")
	_ship_no += 1
	_home = ""
	note = ""
	_name_edit.text = design_name
	_unsaved_pick()
	_set_layer(0)
	_mark_saved()
	_say("New ship: a cockpit, a power core, a thruster and a hatch. Build around them%s." % ("; the skin follows" if auto_skin else ". Skin is off (K)"))


func _save_pressed() -> void:
	if draw_along.guest():
		draw_along.save_copy()
	else:
		_save()


func _save() -> bool:
	var d := _design()
	if d.name == "" or d.name == "Unnamed":
		_no("Give the ship a name first.")
		return false
	var copied := ""
	var other := ""
	var theirs := ""
	if DesignLib.is_preset(d.name):
		copied = d.name
		d.name = DesignLib.free_name(d.name + " mk2")
	elif DesignLib.only_theirs(d.name) and DesignLib.to_code(d) != DesignLib.to_code(DesignLib.get_design(d.name)):
		theirs = d.name
		d.name = DesignLib.free_name(d.name)
	elif d.name != _home and DesignLib.has(d.name):
		other = d.name   # another saved ship has this name: it is never written over
		d.name = DesignLib.free_name(d.name)
	if d.name != design_name:
		design_name = d.name
		_name_edit.text = d.name
	var err := DesignLib.save(d)
	if err != "":
		_no(err)
		return false
	_home = d.name
	_refresh_lists()
	_load_pick.selected = DesignLib.names().find(d.name)
	# Where the ship can be used now (cold run 4); the preset line only when
	# a copy was really made.
	var use := "Fly it from the menu (PLAY ALONE, QUICK FIGHT), or print it at a shipyard (Y) in a galaxy match."
	var lacks := _lacks()
	if in_match:
		_say("Saved as %s. Print it with T." % d.name)
	elif not lacks.is_empty():
		_say("Saved %s. It can't fly yet: needs %s." % [d.name, ", ".join(lacks)], true)
	elif theirs != "":
		_say("Saved as %s: %s stays your teammate's ship." % [d.name, theirs], true)
	elif other != "":
		_say("Saved as %s: you already have another ship called %s." % [d.name, other], true)
	elif copied != "":
		_say("Saved as %s (presets never change). Fly it from the menu (PLAY ALONE, QUICK FIGHT) or a galaxy shipyard (Y)." % d.name, true)
	else:
		_say("Saved %s. %s" % [d.name, use], true)
	_cfg_set("last_saved", d.name)
	_mark_saved()
	return true


var _delete_dlg: AskBox
var _delete_what := ""


## Asks first: a saved ship is somebody's evening (hand play 2026-12-23).
func _delete() -> void:
	if draw_along.guest():   # the name could be one of my own ships too
		_no(draw_along.not_mine("delete it"))
		return
	if DesignLib.is_preset(design_name):
		_no("Presets can't be deleted.")
		return
	if not DesignLib.has(design_name):
		_no("%s is not saved, so there is nothing to delete." % design_name)
		return
	if _delete_dlg == null:
		_delete_dlg = AskBox.new()
		_ui.add_child(_delete_dlg)
		_delete_dlg.answered.connect(_delete_answer)
	_delete_what = design_name
	_delete_dlg.ask("Delete %s?" % design_name, "It leaves your saved ships for good.\nIt stays open here until you load another one.",
		[["keep", "Keep it"], ["delete", "Delete"]], "keep")


func _delete_answer(a: String) -> void:
	if a != "delete":
		_say("Kept %s." % _delete_what)
		return
	DesignLib.delete(_delete_what)
	_refresh_lists()
	_unsaved_pick()   # the list names the ship on the grid, never another one
	_saved_code = ""
	_say("Deleted %s from your saved designs (still open here)." % _delete_what)


func _open_ship_menu(on: bool) -> void:
	_ship_menu.visible = on
	if not on:
		return
	_ship_menu.move_to_front()
	_ship_menu.reset_size()
	var r := _ship_btn.get_global_rect()
	_ship_menu.global_position = Vector2(r.position.x, r.position.y - _ship_menu.size.y - 10.0)


## A click beside it closes the small menu, and does what it does.
func _input(event: InputEvent) -> void:
	if _ship_menu == null or not _ship_menu.visible:
		return
	if event is InputEventMouseButton and event.pressed:
		if not _ship_menu.get_global_rect().has_point(event.position) and not _ship_btn.get_global_rect().has_point(event.position):
			_open_ship_menu(false)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_open_ship_menu(false)
		get_viewport().set_input_as_handled()


func _copy_code() -> void:
	var code := DesignLib.to_code(_design())
	DisplayServer.clipboard_set(code)
	_say("Code of %s copied: a friend gets it with Paste code." % design_name)


func _paste_code() -> void:
	_paste_text(DisplayServer.clipboard_get())


const PASTE_WHY := {
	"not": "That is not a ship code. Copy one first: Copy code makes it.",
	"cut": "This ship code is cut short: its end is missing. Copy all of it again.",
	"newer": "This ship is from a newer version of the game. Update, then paste it again.",
}


func _paste_text(text: String) -> void:
	var got := DesignLib.read_code(text)
	if got[1] != "":
		_say(PASTE_WHY[got[1]])
		_sfx("build_invalid")
		return
	_ask_unsaved("Paste %s" % got[0].name, _paste_design.bind(got[0]))


func _paste_design(d: Dictionary) -> void:
	_leave_lesson()
	_snapshot()
	_apply_design(d)
	_unsaved_pick()
	_saved_code = ""   # not in your designs yet
	_rebuild()
	_say(_clone_line(d) if d.has("clone_swap") else "Pasted %s. Save it to keep it." % d.name)


## TEST FLIGHT. Nothing is ever blocked (G: warn only), but serious
## problems are shown once more with "Fly anyway".
func _test(anyway := false) -> void:
	if in_match:
		_print()
		return
	var ck := DesignLib.check(_design())
	var stops: Array = ck.issues.filter(func(it): return it.sev == DesignLib.STOP or it.kind in DesignLib.BLOCKING)
	if not stops.is_empty() and not anyway:
		_issues = _merge_twins(_storage_fix(_name_skin(AsDesigned.split(ck.issues, _from)[0])))
		_ask_fly(stops)
		return
	if not _as_it_is() and not _save():
		return
	TestFlight.begin(design_name, _enemy_pick.get_item_text(_enemy_pick.selected), [1, Net.BOTS_DUMMIES, Net.BOTS_MOVING_DUMMIES][_mode_pick.selected],
		{"ship": design_name, "undo": _undo, "redo": _redo, "layer": layer, "tool": tool, "seat": seat, "facing": facing, "mirror": mirror, "ship_no": _ship_no})
	Net.settings["first_flight"] = not bool(_cfg_get("flown_once", false))   # its target waits close by
	_cfg_set("flown_once", true)   # the last step of Build School is a flight too
	_fs_finish()   # flown once: START HERE has done its work (vision 2026-12-23)
	if not (_guide and _guide.active()):   # the lesson sets its own target
		_cfg_set("test_mode", _mode_pick.selected)
	BuildGuide.flown = design_name if _guide and _guide.active() and _guide.lesson == "school" else ""
	Net.settings.builder_design = design_name
	Net.session_started.connect(func(): LoadingScreen.go(get_tree(), ARENA), CONNECT_ONE_SHOT)
	Net.start_offline()


## Back from a test flight: the ship, its Undo, the deck and the part in the
## hand as they were. Undo still reaches back to before the flight saved it.
func _land() -> void:
	var was := TestFlight.left
	TestFlight.left = {}
	TestFlight.end()
	if was.is_empty() or was.ship != design_name:
		return
	_undo = was.undo
	_redo = was.redo
	_ship_no = was.get("ship_no", _ship_no)
	seat = was.seat
	mirror = was.mirror
	_mirror_box.set_pressed_no_signal(mirror)
	_fs_picked = true
	_set_tool(was.tool)
	_set_seat(was.seat, false)
	_set_facing(was.facing)
	if was.layer != 0:
		_set_layer(was.layer)
	_say("Back from your flight. %s is saved." % design_name)
	if not BuildGuide.offering in ["", design_name]:   # another ship: the offer was about the first
		BuildGuide.offering = ""
	if (BuildGuide.flown == design_name or BuildGuide.offering == design_name) and not _cfg_get("school_offered", false):
		_start_guide.call_deferred("offer")
	BuildGuide.flown = ""


# --- Over a running match (MatchBuilder) --------------------------------------------

var _price: RichTextLabel
var refit_bar: RefitBar   # over a match: FIT IT TO MY SHIP
var _ordered := ""                 # code of the ship you ordered last
var _price_t := 0.0


func set_shown(on: bool) -> void:
	if not on and is_instance_valid(_glance):
		_glance._close()
	_layer_ui.visible = on
	_space = false
	_orbit_down = false
	_ed_dirty = true
	if on:
		_relayout.call_deferred()


## Tips a ship of ours had from the start stay quiet, also in your copy of it.
func _as_designed_test() -> Array:
	var bad := []
	for n in DesignLib.names():
		if not DesignLib.is_preset(n):
			continue
		_load(n)
		_refresh_info_now()
		var says := _checks.get_parsed_text()
		if not _issues.is_empty() or not "READY TO FLY" in says or "As designed" in says:
			bad.append("%s, as it is, shows tips: %s" % [n, says.left(80)])
	_load("Dart")   # no reverse from the start
	design_name = "My dart"
	var back := cells.keys().filter(func(p): return Defs.family(cells[p][0]) == "thruster")
	var lost = cells[back[0]]
	cells.erase(back[0])
	_rebuild()
	_refresh_info_now()
	if not "As designed: " in _checks.get_parsed_text() or not "no reverse" in _checks.get_parsed_text().get_slice("As designed: ", 1) or _issues.any(func(it): return it.kind == "thrust_back"):
		bad.append("a changed Dart does not say what it had from the start: %s" % _checks.get_parsed_text().left(90))
	var said: String = AsDesigned.note_of(_design())
	if not said.begins_with("Made from the Dart.") or "Weakness" in said or not "no reverse" in said:
		bad.append("the card of a changed Dart says '%s'" % said)
	cells[back[0]] = lost
	_rebuild()
	if AsDesigned.note_of(_design()) != str(DesignLib.get_design("Dart").note):
		bad.append("the card of a Dart under another name says '%s'" % AsDesigned.note_of(_design()))
	var copy: Dictionary = DesignLib.read_code(DesignLib.to_code(_design()))[0]
	if AsDesigned.origin(copy) != "Dart" or AsDesigned.origin({"name": "x", "from": "nonsense"}) != "":
		bad.append("a copy forgets which ship it began as (%s)" % [copy.get("from", "")])
	# A teammate's ship: it has a card, and a changed copy leaves theirs alone.
	copy.name = "Selftest Theirs"
	copy.erase("note")
	DesignLib.add_remote(copy)
	if AsDesigned.note_of(DesignLib.get_design("Selftest Theirs")) == "":
		bad.append("a teammate's ship has an empty card")
	_load("Selftest Theirs")
	var shown := _load_pick.text
	cells.erase(back[0])
	_rebuild()
	var kept := _save()
	if not kept or design_name == "Selftest Theirs" or shown != "Selftest Theirs" or not DesignLib.only_theirs("Selftest Theirs") \
			or DesignLib.get_design("Selftest Theirs").cells.size() != DesignLib.normalize(copy).cells.size():
		bad.append("a changed copy of a teammate's ship: saved %s as %s, the list said %s" % [kept, design_name, shown])
	if kept and design_name != "Selftest Theirs":
		DesignLib.delete(design_name)
	DesignLib._remote.erase("Selftest Theirs")
	_refresh_lists()
	# Mirror takes the copy away too, never a different part on the other side.
	var was_mirror := mirror
	mirror = true
	for n in ["Vanguard", "Citadel", "Ranger"]:
		_load(n)
		var had := cells.duplicate()
		for p in had:
			if not cells.has(p) or had[p][0] in ["armor", "hull"]:
				continue
			_remove(p)
			for q in had:
				if not cells.has(q) and had[q][0] != had[p][0] and not _auto.has(q) and not had[q][0] in ["armor", "hull"]:
					bad.append("%s: taking out %s at %s also took %s" % [n, had[p][0], p, had[q][0]])
					break
			_apply_design(DesignLib.get_design(n))
			_rebuild()
	_load("Dart")
	var tw := cells.keys().filter(func(q): return cells[q][0].begins_with("thruster") and _mirror_of(q, DesignLib.footprint(cells[q][0], cells[q][3])) != q and cells.has(_mirror_of(q, DesignLib.footprint(cells[q][0], cells[q][3]))))
	if tw.is_empty():
		bad.append("no twin thrusters on the Dart to test")
	else:
		var other := _mirror_of(tw[0], DesignLib.footprint(cells[tw[0]][0], cells[tw[0]][3]))
		var same: bool = cells[other][0] == cells[tw[0]][0]
		_remove(tw[0])
		if same and cells.has(other) and not _auto.has(other):
			bad.append("Mirror left the thruster's twin standing")
	mirror = was_mirror
	_load("Ranger")   # one that brakes well
	design_name = "My ranger"
	for p in cells.keys():
		if cells[p][0] == "medbay_s":
			cells.erase(p)
	_rebuild()
	_refresh_info_now()
	if not _issues.any(func(it): return it.kind == "no_medbay"):
		bad.append("a Ranger without its medbay is not told NO MEDBAY")
	_new()
	return bad


## Your draft survives closing, quitting and a lost connection.
func keep_draft() -> void:
	part_move.back()   # the draft is the whole ship, never one with a part on the mouse
	if cells.is_empty():
		return
	var code := DesignLib.to_code(_design())
	var key := code + str(_is_unsaved())
	if key != _draft_was:
		_draft_was = key
		_cfg_set("draft_code", code)
		_cfg_set("draft_home", _home)
		_cfg_set("draft_unsaved", _is_unsaved())


func _load_draft() -> bool:
	var got := DesignLib.read_code(str(_cfg_get("draft_code", "")))
	if got[1] != "":
		return false
	var d: Dictionary = got[0]
	_apply_design(d)
	_home = str(_cfg_get("draft_home", ""))
	_undo.clear()
	_redo.clear()
	_focus()
	_place_camera(true)
	var i := DesignLib.names().find(d.name)
	if i >= 0:
		_load_pick.selected = i
	else:
		_unsaved_pick()
	_rebuild()
	# Saved already when the design on disk is the same one.
	_saved_code = DesignLib.to_code(DesignLib.get_design(d.name)) if DesignLib.has(d.name) else ""
	_say("Your draft of %s, as you left it." % d.name)
	return true


## EDIT THIS DESIGN in the yard.
func match_change(n: String) -> void:
	if n == design_name and not _is_unsaved():
		return
	_ask_unsaved("Change %s" % n, func():
		_load(n)
		_empty_hand())


## CHANGE MY SHIP in the yard: the ship you sit in, as it flies. It need not be
## among your own drawings (a friend's print, or what the yard fitted to it).
func match_mine(s: Node) -> void:
	var d := DesignLib.normalize(s.design)
	for c in d.cells:
		c[7] = false   # what the dock still owes is part of the drawing
	if DesignLib.to_code(d) == DesignLib.to_code(_design()):
		return
	var ship_name := str(d.name)
	var n: String = _fit_as.get(s.ship_id, ship_name)   # what my last change of it was saved as: no new "mk3" each time
	d.name = n
	if DesignLib.has(n) and not DesignLib.is_preset(n) and DesignLib.to_code(DesignLib.get_design(n)) != DesignLib.to_code(d):
		d.name = DesignLib.free_name(n)   # your drawing of that name has gone on since: it is not written over
	_ask_unsaved("Change your ship", func():
		_load(d.name, d)
		_empty_hand()
		if mirror and not _alike(d):
			_mirror_box.button_pressed = false   # its copy would hang beside the ship
		_say("Your ship as it will be. The yard is at work." if RefitYard.in_yard(s) else "Your %s as it flies. Change it, then press FIT IT TO MY SHIP." % ship_name))


var _fit_as := {}   # {ship: the drawing its last change was saved as}


## Does a mirror copy of every part have its twin?
func _alike(d: Dictionary) -> bool:
	var has := {}
	for c in d.cells:
		has[Vector3i(c[1], c[2], c[3])] = c
	for c in d.cells:
		var o = has.get(_mirror_of(Vector3i(c[1], c[2], c[3]), DesignLib.footprint(c[0], c[6])))
		if o == null or o[0] != c[0]:
			return false
	return true


## FIT IT TO MY SHIP: the yard changes the ship you sit in to this drawing.
## how: "now" or "all", what was answered to _lack_asked.
func fit_to_ship(anyway := false, how := "") -> void:
	var arena: Node = in_match.arena
	var s := RefitBar.my_ship(arena)
	refit_bar.refresh()
	if s == null or refit_bar.btn.disabled:
		return
	if not anyway and (_stops_asked("fit") or _loss_asked()):
		return
	if how == "" and _lack_asked(arena, s):
		return
	var whole: bool = _took != "" and _took == DesignLib.to_code(_design())
	if draw_along.guest():
		if not _as_it_is() and draw_along.save_copy() == "":
			return
	elif not _as_it_is() and not _save():
		return
	var econ = arena.economy
	_say("The yard is asked.")
	econ.view.answered.connect(func(done: bool, why: String):
		if done:
			if not draw_along.guest():
				_fit_as[s.ship_id] = design_name
			_say(ORDERED)
		else:
			_say(why if why != "" else "The yard did not take the order.")
		refit_bar.refresh(), CONNECT_ONE_SHOT)
	econ.request_refit.rpc_id(1, s.ship_id, DesignLib.to_code(_design()), how == "all", whole)


## CALL IT OFF: the change that still waits in the yard's queue.
func fit_off() -> void:
	var s := RefitBar.ordered_ship(in_match.arena)
	if s == null:
		return
	in_match.arena.economy.view.answered.connect(func(done: bool, why: String):
		_say("Called off: your ship stays as it is." if done else why)
		refit_bar.refresh(), CONNECT_ONE_SHOT)
	in_match.arena.economy.request_refit_off.rpc_id(1, s.ship_id)


## More than half of the ship would go: asked once more (vision, 29 Dec: one
## click could turn a frigate into a shuttle). true = asked.
func _loss_asked() -> bool:
	var q: Dictionary = refit_bar.q
	if q.gone.size() * 2 <= q.of:
		return false
	_fly_what = "fit"
	_fly_box().ask("Most of your ship goes", "It loses %d of %d parts. Nothing back for them.\n\nStay: your ship stays as it is.\nFit it: your ship becomes this %s." % [q.gone.size(), q.of, design_name],
		[["stay", "Stay"], ["fly", "Fit it"]], "stay")
	_sfx("build_invalid")
	return true


## The store does not hold all of it: the ship would lie half built until the rest
## comes (cold run, 29 Dec: nothing asked, and it stood at 60 %). true = asked.
func _lack_asked(arena: Node, s: Node) -> bool:
	var have: Dictionary = arena.economy.team_refined(s.team)
	var lacks := []
	for m in refit_bar.q.cost:
		if RefitBar.short(m, have.get(m, 0.0), refit_bar.q.cost[m]):
			lacks.append("%s %s" % [Items.num(ceilf(refit_bar.q.cost[m] - have.get(m, 0.0))), Items.label(m)])
	if lacks.is_empty():
		return false
	_fly_what = "fit"
	_fly_box().ask("The store lacks " + " and ".join(lacks), "Wait for all: your ship stays whole until everything lies there.\nStart now: the yard builds as far as the goods reach. Half built, the ship may be unable to fly or fight until the rest comes.",
		[["all", "WAIT FOR ALL"], ["now", "START NOW"], ["stay", "Not yet"]], "stay")
	_sfx("build_invalid")
	return true


## A ship with a STOP is asked about once more, never refused (G). true = asked.
func _stops_asked(what: String) -> bool:
	var ck := DesignLib.check(_design())
	var stops: Array = ck.issues.filter(func(it): return it.sev == DesignLib.STOP or it.kind in DesignLib.BLOCKING)
	if stops.is_empty():
		return false
	_issues = _merge_twins(_storage_fix(_name_skin(AsDesigned.split(ck.issues, _from)[0])))
	_ask_fly(stops, what)
	return true


## DRAW ALONG in the yard: a teammate's ship onto my grid, mine is asked for first.
func match_join(owner_id: int) -> void:
	var line := DrawLine.of(in_match.arena)
	_ask_unsaved("Draw along with %s" % line._name(owner_id), func():
		line.leave()
		line.join(owner_id, self))


## PRINT over a match: save, then order it from your own base's yard.
func _print(anyway := false) -> void:
	if in_match.arena.economy == null:
		_no("No yard in this match.")
		return
	if not anyway and _stops_asked("print"):
		return
	if not anyway and _eaten():
		_fly_what = "print"
		_fly_box().ask("Eaten outside", "This ship has no shield. Your system is turned to strange matter: its wind eats ships without a shield.\n\nPrint anyway: it waits outside your yard, unprotected.",
			[["stay", "Back"], ["fly", "Print anyway"]], "stay")
		_sfx("build_invalid")
		return
	if not _as_it_is() and not _save():
		return
	var n := design_name
	if draw_along.guest() and not _as_it_is():
		n = draw_along.save_copy()
		if n == "":
			return
	elif not _as_it_is():
		if not _save():
			return
		n = design_name
	# "Ordered" only once the yard has said so: a client's order travels, and
	# the yard may turn it down.
	var econ = in_match.arena.economy
	var code := DesignLib.to_code(_design())
	_say("%s: the yard is asked." % n)
	econ.view.answered.connect(func(done: bool, why: String):
		if done:
			_ordered = code
			_show_price()
			_say("%s is ordered: the line at the top says when it is ready." % n)
			if _shared_line():
				_shared_line().ordered()
		else:
			_say(why if why != "" else "The yard did not take the order."), CONNECT_ONE_SHOT)
	econ.ask_print(n)


## No shield, and the wind of a seeded system blows round your yard, or will when this one is done.
func _eaten() -> bool:
	var econ = in_match.arena.economy
	if econ == null or in_match.me().is_empty():
		return false
	var team: int = in_match.me().team
	return StrangeWarn.eats_print(econ.arena, econ.yard_of(team), _design(), float(econ.quote_design(team, _design()).time))


## The price beside PRINT, and what your team still misses for it.
func _show_price() -> void:
	var econ = in_match.arena.economy
	if econ == null or in_match.me().is_empty():
		_price.text = ""
		return
	# The yard's own numbers and words, for the ship as it stands here.
	var d := _design()
	var q: Dictionary = econ.quote_design(in_match.me().team, d)
	var all := []
	for m in q.cost:
		if roundi(q.cost[m]) > 0:
			var has: float = q.have.get(m, 0.0)
			if has + 0.5 >= q.cost[m]:
				all.append("%s %s" % [Items.num(roundf(q.cost[m])), Items.label(m)])
			else:
				all.append("[color=#%s]! %s of %s %s[/color]" % [ERR.to_html(false), Items.num(has), Items.num(roundf(q.cost[m])), Items.label(m)])
	var state := []
	if _eaten():
		state.append(StrangeWarn.EATEN)
	elif StrangeWarn.one_print(econ.arena, econ.yard_of(in_match.me().team), d, float(q.time)):
		state.append("strange wind outside, " + StrangeWarn.ONE)
	var loose := DesignLib.loose_count(d)
	if not q.full:   # with loose parts beside it the names give way, or PRINT leaves the screen
		state.append("FLIES NOW, %s%s" % [EconDefs.later(q), (": " + EconDefs.later_what(q)) if EconDefs.later_what(q) != "" and loose == 0 else ""] if q.ok else "NEED MORE MATERIALS")
	if loose > 0:
		state.append("%d PART%s NOT ATTACHED: not printed" % [loose, "" if loose == 1 else "S"])
	var again: bool = _ordered != "" and DesignLib.to_code(d) == _ordered
	_test_btn.text = "  PRINT ANOTHER  (T)  " if again else "  PRINT A NEW ONE  (T)  " if refit_bar.visible else "  PRINT  (T)  "
	# The names give way, never the button (QA, 29 Dec: it ran over the edge).
	var room := get_viewport().get_visible_rect().size.x - 60.0
	for o in _price.get_parent().get_children():
		if o != _price and o.visible:
			room -= o.get_combined_minimum_size().x + 6.0
	if not state.is_empty() and ThemeDB.fallback_font.get_string_size("   ".join(state), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > room:
		state[0] = state[0].get_slice(": ", 0)
	if not state.is_empty() and ThemeDB.fallback_font.get_string_size("   ".join(state), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > room:
		state[0] = state[0].get_slice(", ", 0)
	_price.text = " · ".join(all) + ("" if state.is_empty() else "\n" + "   ".join(state))
	main_button(_test_btn, not again and (to_print or not refit_bar.visible))   # one click must not order a whole second ship by mistake


## The one button that is the point of the page has a heavy frame: told by its
## form, not by its colour alone (vision, 29 Dec).
func main_button(btn: Button, on: bool) -> void:
	if btn.has_meta("main") and btn.get_meta("main") == on:
		return
	btn.set_meta("main", on)
	btn.add_theme_color_override("font_color", WARN if on else Color(0.8, 0.85, 0.92))
	for look in ["normal", "hover"]:
		if not on:
			btn.remove_theme_stylebox_override(look)
			continue
		var f := StyleBoxFlat.new()
		f.bg_color = Color(0.16, 0.2, 0.28) if look == "normal" else Color(0.22, 0.28, 0.38)
		f.border_color = WARN
		f.set_border_width_all(3)
		f.set_corner_radius_all(4)
		f.set_content_margin_all(5)
		btn.add_theme_stylebox_override(look, f)


const ORDERED := "Ordered: the line at the top says how far your change is."

var _fly_dlg: AskBox


## What a problem is about, in a name: the part on its first marked cell.
func _issue_what(it: Dictionary) -> String:
	if str(it.kind).begins_with("no_"):
		return ""   # it marks a good place for what is missing, not a part
	for c in it.get("cells", []):
		if c is Vector3i and _owner.has(c) and not _auto.has(_owner[c]):
			var t: String = cells[_owner[c]][0]
			if Defs.family(t) != "hull":
				return _pname(t)
	return ""


## What a ship with this fault cannot do, in the question before "Print anyway"
## (vision 29 Dec: a ship nobody can fly says so before it is paid).
const LEADS_TO := {"no_brain": "nobody can fly it", "no_reactor": "has no power", "no_thrust": "can't move",
	"no_hatch": "crew can't get on or off", "no_deck0": "crew have nowhere to stand",
	"no_gun_fires": "can't shoot"}


var _fly_what := ""   # what "anyway" stands for: "print", "fit" (over a match) or a test flight


func _fly_box() -> AskBox:
	if _fly_dlg == null:
		_fly_dlg = AskBox.new()
		_ui.add_child(_fly_dlg)
		_fly_dlg.answered.connect(func(a):
			if a in ["now", "all"]:
				fit_to_ship(true, a)
			elif a == "fly" and _fly_what == "fit":
				fit_to_ship(true)
			elif a == "fly" and in_match:
				_print(true)
			elif a == "fly":
				_test(true)
			elif a != "stay" and not _issues.is_empty():
				_goto_issue(0))
	return _fly_dlg


func _ask_fly(stops: Array, what := "") -> void:
	_fly_what = what
	# Names only, one line each (vision 2026-12-19 (e)): the long lines are
	# in CHECKS, Show me goes there.
	var lines := []
	var count := {}
	for it in stops:
		var about: String = LEADS_TO.get(it.kind, _issue_what(it))
		var l: String = "%s: %s" % [it.tag, about] if about != "" else str(it.tag)
		if not count.has(l):
			lines.append(l)
		count[l] = int(count.get(l, 0)) + 1
	var more := lines.size() - 6
	lines = lines.slice(0, 6).map(func(l): return l if count[l] == 1 else "%s x%d" % [l, count[l]])
	if more > 0:
		lines.append("... and %d more" % more)
	var loose := DesignLib.loose_count(_design())
	var go := "Fly anyway: test it as it is."
	if what == "fit":
		go = "Fit anyway: your ship becomes this" + ("." if loose == 0 else ", %s." % DesignLib.left_behind(loose))
		if refit_bar.q.gone.size() * 2 > refit_bar.q.of:
			go += " It loses %d of %d parts." % [refit_bar.q.gone.size(), refit_bar.q.of]
	elif in_match:
		go = "Print anyway: " + ("print it as it is." if loose == 0 else DesignLib.left_behind(loose) + ", not paid either.")
	elif loose > 0:
		go = "Fly anyway: %s." % DesignLib.left_behind(loose)
	_fly_box().ask("This ship has problems", "\n".join(lines) + "\n\nShow me: go to the first one.\n" + go,
		[["show", "Show me"], ["fly", "Fit anyway" if what == "fit" else "Print anyway" if in_match else "Fly anyway"]], "show")
	_sfx("build_invalid")


func _screenshot(path: String) -> void:
	var mouse := Vector2(800, 430)
	var has_mouse := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--layer="):
			_set_layer(int(a.trim_prefix("--layer=")))
		elif a.begins_with("--tool="):
			_set_tool(a.trim_prefix("--tool="))
		elif a == "--all-decks":
			_all_box.button_pressed = true
		elif a.begins_with("--yaw="):
			_cam_yaw = float(a.trim_prefix("--yaw="))
		elif a.begins_with("--pitch="):
			_cam_pitch = float(a.trim_prefix("--pitch="))
		elif a == "--build3d":
			_b3_box.button_pressed = true
		elif a == "--attach":
			_attach_box.button_pressed = true
		elif a.begins_with("--view="):
			_set_view(int(a.trim_prefix("--view=")))
		elif a.begins_with("--zoom="):
			_cam_goal_dist *= float(a.trim_prefix("--zoom="))
		elif a == "--builder-glance":
			_open_glance()
		elif a.begins_with("--builder-find="):
			_find_type = a.trim_prefix("--builder-find=")
			_say_find(_find_type)
		elif a.begins_with("--mouse="):
			var xy := a.trim_prefix("--mouse=").split(",")
			mouse = Vector2(float(xy[0]), float(xy[1]))
			has_mouse = true
		elif a.begins_with("--paint="):
			var sp := a.trim_prefix("--paint=").split(",")
			_set_paint("shade", int(sp[0]))
			if sp.size() > 1:
				_set_paint("pattern", int(sp[1]))
			_say_paint()
	_place_camera(true)
	while not _icons_done:
		await get_tree().process_frame
	# Only show a cursor ghost when the shot asks for one (--mouse=): a
	# default ghost beside the hull read as a detached part (QA round 4).
	for a in OS.get_cmdline_user_args():
		if a == "--hand-skin":
			# Dev shots: the skin as armour placed by hand (auto skin off).
			for q in _auto.keys():
				if cells.has(q) and cells[q][0] != "armor":
					cells.erase(q)
			_auto.clear()
			auto_skin = false
			_rebuild_owner()
			_rebuild()
	for a in OS.get_cmdline_user_args():
		if a == "--ask-fly":
			# Dev shots: press TEST FLIGHT (the problems dialog when there are any).
			(func(): await get_tree().process_frame; _refresh_info_now(); _test()).call_deferred()
		if a == "--empty-hand":
			_empty_hand()
		if a == "--mirror":
			mirror = true
		if a == "--fix-medbay":
			# Dev shots: press Fix on NO MEDBAY.
			_refresh_info_now()
			for j in _issues.size():
				if _issues[j].kind == "no_medbay":
					_fix_issue(j)
					_added_t = INF   # the still catches the blink lit
					break
		if a.begins_with("--scroll-sheet="):
			for n in 3:
				await get_tree().process_frame
			_rscroll.scroll_vertical = int(a.trim_prefix("--scroll-sheet="))
		if a == "--fix-stops":
			# Dev shots: press Fix on every must-fix line that has one.
			for n in 6:
				_refresh_info_now()
				var k := -1
				for j in _issues.size():
					if _issues[j].sev == DesignLib.STOP and not _issues[j].fix.is_empty():
						k = j
						break
				if k < 0:
					break
				_fix_issue(k)
			_refresh_info_now()
		if a.begins_with("--click-cell="):
			# Dev shots: place the held part as a click would.
			var cx := a.trim_prefix("--click-cell=").split(",")
			_set_fs(true, _placed_by_hand)
			_paint_at(Vector3i(int(cx[0]), int(cx[1]), int(cx[2])), true)
			_refresh_info_now()
		if a.begins_with("--show-mark="):
			for n in 3:
				await get_tree().process_frame
			_show_in_checks(int(a.trim_prefix("--show-mark=")) - 1)
			for n in 3:
				await get_tree().process_frame
		if a.begins_with("--hover-cell="):
			var xyz := a.trim_prefix("--hover-cell=").split(",")
			for i in 3:
				await get_tree().process_frame
			mouse = _ed_screen(Vector3i(int(xyz[0]), int(xyz[1]), int(xyz[2])))
			has_mouse = true
		if a.begins_with("--hover-frac="):
			# Dev shots: off the cell centre, toward a wall (door mode).
			var fr := a.trim_prefix("--hover-frac=").split(",")
			mouse += Vector2(float(fr[0]), float(fr[1])) * _ed_cs
		# Dev shots of cold run 5's finds.
		if a == "--more-tools":
			_more_btn.button_pressed = true
		if a == "--skin-off":
			_auto_box.button_pressed = false
		if a.begins_with("--ghost-part="):
			var gp := a.trim_prefix("--ghost-part=").split("@")
			var gc := gp[1].split(",")
			_ghost_box.button_pressed = true
			_set_tool(gp[0])
			_place(Vector3i(int(gc[0]), int(gc[1]), int(gc[2])))
			_rebuild()
		if a == "--copy-code":
			_copy_code()
		if a.begins_with("--paste-text="):
			_paste_text(a.trim_prefix("--paste-text="))
		if a == "--ask-unsaved":
			_ask_unsaved("Start a new ship", _new)
		if a == "--door-mode":
			_door_box.button_pressed = true
		if a == "--tips-open":
			_tips_open = 2 if "--tips-all" in OS.get_cmdline_user_args() else 1
			_fill_checks()
	if has_mouse and build3d:
		for i in 3:
			await get_tree().process_frame
		_hover_3d(mouse - _vp3d_box.global_position)
	elif has_mouse:
		_update_hover(mouse - _ed.global_position)
	var big := "--preview-only" in OS.get_cmdline_user_args()
	if big:
		# Only the 3D preview, large (preset audits and art review).
		_vp3d_box.stretch = false
		_vp3d.size = Vector2i(1400, 900)
		_place_camera(true)
		for i in 5:
			await get_tree().process_frame
	for i in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if big:
		_vp3d.get_texture().get_image().save_png(path)
	else:
		get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit(0)


## --builder-selftest: drives the editor with real mouse events, then
## saves, reloads and checks the result. Prints BUILDER TEST PASS/FAIL.
func _selftest() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var fails := []
	_new()
	_place_camera(true)
	await get_tree().process_frame
	_set_tool("armor")
	var target := Vector3i(3, 0, -1)
	var screen := _ed_screen(target)
	_click(screen, MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	if not cells.has(target) or cells[target][0] != "armor":
		fails.append("left click did not place armour at %s (hover %s)" % [target, _hover])
	if not cells.has(Vector3i(-3, 0, -1)):
		fails.append("mirror did not place the left copy")
	_click(screen, MOUSE_BUTTON_RIGHT)
	await get_tree().process_frame
	if cells.has(target) or cells.has(Vector3i(-3, 0, -1)):
		fails.append("right click did not remove both copies")
	# Auto skin: armour hugs the helm, thruster exhaust stays open.
	if not cells.has(Vector3i(1, 0, 0)) or cells[Vector3i(1, 0, 0)][0] != "armor":
		fails.append("auto skin laid no armour beside the reactor")
	if cells.has(Vector3i(0, 0, 4)):
		fails.append("auto skin blocked the thruster exhaust")
	_set_tool("laser")
	_set_seat("gun3")
	_set_layer(1)
	_place_camera(true)
	await get_tree().process_frame
	var t2 := Vector3i(0, 1, 0)
	_click(_ed_screen(t2), MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	if not cells.has(t2) or cells[t2][1] != "gun3":
		fails.append("laser for gunner 3 not placed on layer 1")
	_set_layer(0)
	_set_tool("shield")
	_set_facing("left")
	_snapshot()
	cells[Vector3i(5, 0, 5)] = ["shield", "", "left", 0, false]
	_do_undo()
	if cells.has(Vector3i(5, 0, 5)):
		fails.append("undo did not remove the last change")
	_do_redo()
	if not cells.has(Vector3i(5, 0, 5)):
		fails.append("redo did not bring the change back")
	_do_undo()
	# Front/back mirror: a part at z = -3 also lands at z = 3.
	mirror_fb = true
	_set_tool("pd")
	_place(Vector3i(2, 0, -3))
	if not (cells.has(Vector3i(2, 0, 3)) and cells.has(Vector3i(-2, 0, -3)) and cells.has(Vector3i(-2, 0, 3))):
		fails.append("4-way mirror did not place all four point defences")
	mirror_fb = false
	design_name = "Selftest Probe"
	_set_paint("shade", 2)
	if not _save():
		fails.append("save failed")
	DesignLib._loaded = false
	var back := DesignLib.get_design("Selftest Probe")
	if back.cells.size() != cells.size():
		fails.append("reload has %d parts, editor %d" % [back.cells.size(), cells.size()])
	if not "gun3" in back.seats:
		fails.append("seats after reload: %s" % str(back.seats))
	if int(back.get("paint", {}).get("shade", -1)) != 2:
		fails.append("paint did not survive saving")
	var code := DesignLib.from_code(DesignLib.to_code(back))
	if code.cells.size() != back.cells.size():
		fails.append("text code round trip lost parts")
	DesignLib.delete("Selftest Probe")
	# Multi-cell parts: a bridge covers 2 x 2 cells, right click on any of
	# them removes it, R turns a mining laser.
	_new()
	mirror = false
	_set_tool("bridge")
	var bp := Vector3i(2, 0, -5)
	_click(_ed_screen(bp), MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	if not cells.has(bp) or _owner.get(bp + Vector3i(1, 0, 1), Vector3i.ZERO) != bp:
		fails.append("bridge did not cover 2x2 cells from %s" % bp)
	_click(_ed_screen(bp + Vector3i(1, 0, 1)), MOUSE_BUTTON_RIGHT)
	await get_tree().process_frame
	if cells.has(bp):
		fails.append("right click on a covered cell did not remove the bridge")
	_set_tool("mining")
	rot = 1
	_place(Vector3i(-5, 0, 4))
	if _owner.get(Vector3i(-4, 0, 4), Vector3i.ZERO) != Vector3i(-5, 0, 4):
		fails.append("turned mining laser does not run along x")
	rot = 0
	# Big shield must be outside: buried, the check says so.
	_set_tool("shield_l")
	_set_facing("front")
	_place(Vector3i(14, 0, -20))   # clear water: the 3 x 6 shield needs room
	cells[Vector3i(15, 0, -21)] = ["armor", "", "", 0, false]   # right in front of its face
	_rebuild_owner()
	if not DesignLib.check(_design()).errors.any(func(e): return "Big shield" in e):
		fails.append("a buried big shield was not flagged")
	# G's shuttles (2026-12-09): the 5-cell Sparrow and the 10-cell Mosquito
	# are Shuttles, the 2-player Ranger is the class above.
	for nm in ["Sparrow", "Mosquito"]:
		if DesignLib.class_of(DesignLib.get_design(nm).cells) != "Shuttle":
			fails.append("%s is not a Shuttle" % nm)
	if DesignLib.class_of(DesignLib.get_design("Ranger").cells) != "Corvette":
		fails.append("Ranger is not a Corvette")
	# G's sketch counts parts: cockpit, core, one storage room, two thrusters.
	var sp_types: Array = DesignLib.get_design("Sparrow").cells.map(func(c): return c[0])
	if not ("helm" in sp_types and "core_s" in sp_types and "cargo" in sp_types and sp_types.count("thruster_s") == 2):
		fails.append("Sparrow does not have its 5 parts (cockpit, core, storage, two thrusters)")
	# Wedges mirror by corner; a small thruster blows back and outward.
	if DesignLib.mirror_facing("wedge", "front", true) != "right" or DesignLib.mirror_facing("wedge", "front", false) != "left":
		fails.append("wedge mirroring is wrong")
	var tn := DesignLib.nozzles(["thruster_s", -1, 0, 3, "", "", 0])
	if not (Vector3i(0, 0, 1) in tn and Vector3i(-1, 0, 0) in tn):
		fails.append("small thruster nozzles are not back + left: %s" % [tn])
	# A gun facing into its own hull is flagged in the grid and by the check;
	# turned to open space it is fine.
	mirror = false
	cells[Vector3i(9, 0, 0)] = ["laser", "gun1", "left", 0, false]
	cells[Vector3i(8, 0, 0)] = ["hull", "", "", 0, false]
	_rebuild_owner()
	# The only gun: a fault. Beside one that can shoot: a tip.
	var kinds := func() -> Array: return DesignLib.check(_design()).issues.map(func(it): return [it.kind, it.sev])
	if not ["no_gun_fires", DesignLib.STOP] in kinds.call():
		fails.append("the only gun faces into the hull and no fault says so")
	cells[Vector3i(9, 0, 5)] = ["laser", "gun1", "right", 0, false]
	_rebuild_owner()
	if kinds.call().any(func(k): return k[0] == "no_gun_fires"):
		fails.append("one gun can shoot, the page says none can")
	if not _gun_blocked(Vector3i(9, 0, 0)) or not DesignLib.check(_design()).warnings.any(func(w): return "faces into its own hull" in w):
		fails.append("a gun facing into its own hull was not flagged")
	cells.erase(Vector3i(9, 0, 5))
	_rebuild_owner()
	cells[Vector3i(9, 0, 0)][2] = "right"
	_rebuild_owner()
	if _gun_blocked(Vector3i(9, 0, 0)):
		fails.append("a gun facing open space was flagged")
	cells.erase(Vector3i(9, 0, 0))
	cells.erase(Vector3i(8, 0, 0))
	_rebuild_owner()
	# Shift+drag fills a rectangle; Ctrl+arrow moves the whole ship.
	_set_tool("cargo")
	_fill_rect(Vector3i(-8, 0, 6), Vector3i(-7, 0, 7), true)
	if not (cells.has(Vector3i(-8, 0, 6)) and cells.has(Vector3i(-7, 0, 7))):
		fails.append("rectangle fill missed cells")
	var n_before := cells.size()
	_shift_all(Vector3i(1, 0, 0))
	if not cells.has(Vector3i(-7, 0, 6)) or cells.size() != n_before:
		fails.append("moving the ship lost or misplaced parts")
	_shift_all(Vector3i(-1, 0, 0))
	# Co-op: an edit from another player at the yard lands like our own.
	var got := []
	op_applied.connect(func(op): got.append(op))
	apply_op({"op": "place", "at": Vector3i(-6, 0, 0), "e": ["cargo", "", "", 0, false], "by": 7}, true)
	if not cells.has(Vector3i(-6, 0, 0)) or not got.is_empty():
		fails.append("a remote op was not applied (or was echoed back)")
	_set_tool("hull")
	_place(Vector3i(6, 0, 0))
	if got.is_empty() or got[0].op != "place":
		fails.append("a local edit did not go out as an op")
	# Runtime: a ghost part spawns unbuilt and does not count toward health.
	var ship = load("res://scripts/combat/combat_ship.gd").new()
	var dd := DesignLib.get_design("Frame M")
	dd.cells[0][7] = true
	ship.setup({"id": 99, "team": 0, "design": "Frame M", "design_data": dd, "pos": Vector3.ZERO})
	if ship.ghost[0] != 1 or ship.hp[0] != 0.0 or absf(ship.health_fraction() - 1.0) > 0.001:
		fails.append("ghost part spawned wrong (hp %s, health %s)" % [ship.hp[0], ship.health_fraction()])
	var bd := DesignLib.get_design("Frame L")
	var ship2 = load("res://scripts/combat/combat_ship.gd").new()
	ship2.setup({"id": 98, "team": 0, "design": "Frame L", "design_data": bd, "pos": Vector3.ZERO})
	var bi: int = ship2.types.find("bridge")
	var bsz: Vector3i = Defs.MODULES["bridge"].size
	if bi < 0 or ship2.cells_of(bi).size() != bsz.x * bsz.y * bsz.z:
		fails.append("bridge in a live ship does not cover its %d cells" % (bsz.x * bsz.y * bsz.z))
	var ship3 = load("res://scripts/combat/combat_ship.gd").new()
	ship3.setup({"id": 97, "team": 0, "design": "Anvil", "design_data": DesignLib.get_design("Anvil"), "pos": Vector3.ZERO})
	if ship3.count_alive("reactor") != 1 or absf(ship3.arc_max(0) - Defs.MODULES.shield_l.shield_hp) > 0.1:
		fails.append("big parts in a live ship: reactors %d, arc %s" % [ship3.count_alive("reactor"), ship3.arc_max(0)])
	ship.free()
	ship2.free()
	ship3.free()
	await _selftest_decks(fails)
	await _selftest_reading(fails)
	_selftest_twins(fails)
	_selftest_run3(fails)
	await _selftest_run5(fails)
	await _selftest_handplay(fails)
	_selftest_respawn(fails)
	_selftest_run6(fails)
	_selftest_wave1(fails)
	_selftest_round3(fails)
	_selftest_storage_fix(fails)
	_selftest_hidden_wave(fails)
	await _selftest_list_room(fails)
	load("res://scripts/builder/array_test.gd").run(self, fails)
	_selftest_marks(fails)
	_selftest_scatter(fails)
	_selftest_swap(fails)
	_selftest_drones(fails)
	_selftest_out_drones(fails)
	_selftest_ram_reach(fails)
	await _selftest_doors(fails)
	print("BUILDER TEST %s %s" % ["PASS" if fails.is_empty() else "FAIL", "; ".join(fails)])


## Respawn stations (G 17 Dec): the clone bay is gone, old ships still load
## whole, and NO MEDBAY speaks up on ships that should have one, only there.
func _selftest_respawn(fails: Array) -> void:
	for t in Defs.MODULES:
		if t == "clone" or "clone" in _pname(t).to_lower():
			fails.append("the parts list still has a clone bay: %s" % t)
	if DesignLib.footprint("medbay_s") != Vector3i(1, 1, 2):
		fails.append("Medbay S is not 1x2: old clone bays no longer fit it")
	# An old ship: the same Wasp with its Medbay S called a clone bay again.
	for turned in [false, true]:
		var now: Dictionary = DesignLib.get_design("Ranger" if turned else "Wasp")
		var doors_now: Array = Doorways.of_design(now)
		now["doors"] = Doorways.to_list(doors_now)
		var old := now.duplicate(true)
		for c in old.cells:
			if c[0] == "medbay_s":
				c[0] = "clone"
		var got := DesignLib.read_code(DesignLib.to_code(old))
		if got[1] != "" or got[0].get("clone_swap", "") != "medbay_s":
			fails.append("a code with a clone bay came back as '%s', swap '%s'" % [got[1], got[0].get("clone_swap", "")])
		elif got[0].cells != now.cells or Doorways.of_design(got[0]) != doors_now:
			fails.append("a clone bay did not become a Medbay S in the same place")
		if DesignLib.from_code_checked(DesignLib.to_code(old))[1] != "":
			fails.append("a host refuses a ship with a clone bay: %s" % DesignLib.from_code_checked(DesignLib.to_code(old))[1])
		# The same with a medbay aboard: corridor, and nothing falls off.
		old.cells.append(["medbay", 0, 0, 40, "", "", 0, false])
		var cor := DesignLib.normalize(old)
		if cor.get("clone_swap", "") != "hull" or cor.cells.any(func(c): return c[0] in ["clone", "medbay_s"]) \
				or DesignLib.owners(cor.cells).size() != DesignLib.owners(now.cells).size() + 4:
			fails.append("a clone bay beside a medbay did not become corridor")
	# The CHECKS line.
	var tag := func(d: Dictionary) -> Dictionary:
		for it in DesignLib.check(d).issues:
			if it.kind == "no_medbay":
				return it
		return {}
	var words := _count_parts(["laser_lite", "laser_lite", "laser", "laser", "cannon_m"])
	if words != "2 %ss, 2 laser S, cannon M" % _pname("laser_lite").to_lower():
		fails.append("repeated guns read '%s'" % words)
	for dn in DesignLib.names():
		if not DesignLib.is_preset(dn):
			continue
		var d := DesignLib.get_design(dn)
		var want: bool = DesignLib.respawn_kind(d) != "medbay" and not DesignLib.class_of(d.cells) in ["Shuttle", DesignLib.CLASS_BELOW]
		if want == (tag.call(d) as Dictionary).is_empty():
			fails.append("%s: NO MEDBAY %s" % [dn, "missing" if want else "on a ship that needs none"])
	var gd := DesignLib.get_design("Ranger")
	for c in gd.cells:
		if Defs.family(c[0]) == "medbay":
			c[7] = true
	if (tag.call(gd) as Dictionary).is_empty():
		fails.append("a medbay that is only a ghost silences NO MEDBAY")
	# Its Fix clears it, brings no new must-fix, with Auto doors on or off.
	for ad in [true, false]:
		for dn in ["Mallet"]:
			_apply_design(DesignLib.get_design(dn))
			_from = ""
			var was := auto_doors
			auto_doors = ad
			_refresh_info_now()
			var at := -1
			for i in _issues.size():
				if _issues[i].kind == "no_medbay":
					at = i
			if at < 0 or _issues[at].fix.is_empty():
				fails.append("%s: NO MEDBAY has no Fix" % dn)
			else:
				_fix_issue(at)
				for it in _issues:
					if it.kind == "no_medbay" or it.sev == DesignLib.STOP:
						fails.append("%s after the Medbay S Fix (auto doors %s): %s %s" % [dn, ad, it.tag, it.text])
			auto_doors = was
	_new()


## ONE RULE FOR EVERY CELL: a click (mirror on) never takes out a part of
## another kind, a same-kind click swaps, and undo brings the old part back
## exactly. Fails if the rule is removed.
## Armour placed by hand that boxes in a mirrored pair: one "BOXED IN x2"
## line, its one Fix mends both, and the line names the player's armour.
## Cold run 6: names, tip order, the calm card, marks in place, Fix shown.
func _selftest_run6(fails: Array) -> void:
	# One part, one name: no code name in any CHECKS line. Every preset, and
	# every part once on its own, boxed in armour, to raise as many lines as it can.
	var odd := {}
	for t in Defs.MODULES:
		var raw: String = str(t).capitalize()
		if not DesignLib._plain(t).to_lower().begins_with(raw.to_lower()):
			odd[raw] = t
	var sets := []
	for n in DesignLib.names():
		sets.append([n, DesignLib.get_design(n)])
	for t in Defs.MODULES:
		if t in HIDDEN_PARTS or not Defs.MODULES[t].has("hp"):
			continue
		for seat_of in ["helm", "gun1"]:
			var c := [["helm", 0, 0, 8, "", "", 0, false], [t, 0, 0, 0, seat_of if DesignLib.is_weapon(t) else "", "front" if _faces(t) else "", 0, false]]
			for q in DesignLib.covered(c[1]):
				for v in Doorways.SIX:
					if not q + v in DesignLib.covered(c[1]) and not c.any(func(e): return Vector3i(e[1], e[2], e[3]) == q + v):
						c.append(["armor", q.x + v.x, q.y + v.y, q.z + v.z, "", "", 0, false])
			sets.append(["a boxed " + t, {"name": "x", "cells": c}])
	var lines := 0
	for st in sets:
		var issues: Array = DesignLib.check(st[1]).issues
		for it in issues:
			lines += 1
			for raw in odd:
				var re := RegEx.create_from_string("\\b%s\\b" % raw)
				if re.search(it.text) and not DesignLib._plain(odd[raw]).contains(raw):
					fails.append("%s: CHECKS says %s, the tile says %s: %s" % [st[0], raw, _pname(odd[raw]), it.text])
			if it.text.contains("_"):
				fails.append("%s: a code name in CHECKS: %s" % [st[0], it.text])
		# Tips: Fix first, then marked, then general.
		var last := 0
		for it in issues:
			var k := DesignLib.issue_rank(it)
			if k < last:
				fails.append("%s: %s is listed below a lesser line" % [st[0], it.tag])
			last = k
	if lines < 60:
		fails.append("the name guard saw only %d CHECKS lines" % lines)
	# The list: a tip with a Fix always shows, the rest is counted.
	var keep_issues := _issues
	var keep_open := _tips_open
	_issues = []
	for i in 6:
		_issues.append({"kind": "k%d" % i, "sev": DesignLib.ADVICE, "tag": "TIP%d" % i, "text": "words", "cells": [], "fix": {"part": "hull", "at": Vector3i.ZERO} if i == 0 else {}})
	for want in [[0, 1, "5 more tips"], [1, 3, "3 more tips"], [2, 6, "fold the tips"]]:
		_tips_open = want[0]
		_fill_checks()
		var got := _checks.get_parsed_text()
		if got.count("TIP") != want[1] or not got.contains(want[2]) or not got.contains("TIP0"):
			fails.append("tips at step %d: %s" % [want[0], got.replace("\n", " / ")])
	_issues = keep_issues
	_tips_open = keep_open
	# Pointing at a room is calm; a refused click is not; loading empties the hand.
	_load("Ranger")
	_set_tool("medbay_s")
	var room := Vector3i.ZERO
	for p in _owner:
		if p.y == 0 and cells[_owner[p]][0] == "reactor":
			room = p
	_hover = room
	_refused = Vector3i(999, 999, 999)
	if not _just_looking(_why_not(room, DesignLib.footprint(tool, rot), "")):
		fails.append("pointing at the reactor with a medbay in hand is not calm")
	_place(room)
	if _just_looking(_why_not(room, DesignLib.footprint(tool, rot), "")):
		fails.append("a refused click does not turn the card orange")
	_empty_hand()
	var n0 := cells.size()
	_last_painted = Vector3i(999, 999, 999)
	_paint_at(Vector3i(0, 0, -30), true)
	if cells.size() != n0 or not _hand_empty or _part_buttons.values().any(func(b): return b.button_pressed):
		fails.append("an empty hand still builds, or a tile stays lit")
	_set_tool("medbay_s")
	# A mark on screen never moves the grid; one off it moves it just enough.
	_ed_fit()
	var pan0 := _ed_pan
	_bring_into_view([room])
	if _ed_pan != pan0:
		fails.append("a mark in view moved the grid")
	_ed_pan += Vector2(5000, 0)
	_bring_into_view([room])
	if not Rect2(Vector2.ZERO, _ed.size).encloses(_cell_rect(room)):
		fails.append("a mark out of view was not brought in")
	fails.append_array(_as_designed_test())
	# Fix shows what it added.
	_load("Mallet")
	_from = ""   # as a ship of your own, where NO MEDBAY is news
	_refresh_info_now()
	for j in _issues.size():
		if _issues[j].kind == "no_medbay":
			_fix_issue(j)
			break
	if _added.size() != 2 or _added_t <= 0.0 or not _added.all(func(q): return cells[_owner[q]][0] == "medbay_s"):
		fails.append("the medbay Fix marks %s" % [_added])
	# Mirror never doubles what a ship needs once, and says so, once.
	_new()
	var keep_m := mirror
	mirror = true
	_set_tool("medbay_s")
	_place(Vector3i(4, 0, 0))
	if not _status.tooltip_text.contains("Mirror does not double a medbay.") or cells.values().filter(func(e): return e[0] == "medbay_s").size() != 1:
		fails.append("a medbay placed with Mirror on, status: " + _status.tooltip_text)
	_place(Vector3i(8, 0, 0))
	if _status.tooltip_text.contains("Mirror does not"):
		fails.append("the medbay line is said twice")
	# A second deck: the ladder is named, the new room is seen from the side,
	# and the next ship opens on the crew deck.
	_load("Vanguard")
	_set_layer(1)
	_set_tool("medbay_s")
	_place(Vector3i(-4, 1, 0))
	if not _status.tooltip_text.contains("Its ladder comes up from the "):
		fails.append("a room on deck +1 does not say how to get there: " + _status.tooltip_text)
	if _side_cells()[Vector2i(1, 0)][1] != "medbay_s":
		fails.append("the side view hides the room just placed behind a %s" % _side_cells()[Vector2i(1, 0)][1])
	_load("Citadel")
	if layer != 0:
		fails.append("a ship opens on deck %d" % layer)
	var gun = cells.keys().filter(func(q): return cells[q][0] == "cannon_m")[0]
	_hand_empty = true
	var beside: Vector3i = gun + Vector3i(DesignLib.footprint("cannon_m", 0).x, -1, 0)   # the next cell: the gun is gone from the card
	if gun in _rooms_level(beside, true):
		fails.append("the outline of the cannon stays when the pointer is off it")
	_apply_design({"name": "Two decks", "cells": [["cannon_m", 0, 1, 0, "gun1", "", 0, false], ["hull", 0, 0, 0, "", "", 0, false]]})
	_set_tool("medbay")
	_hand_empty = false
	if not Vector3i(0, 1, 0) in _rooms_level(Vector3i(-1, 0, 1), true) or Vector3i(0, 1, 0) in _rooms_level(Vector3i(-3, 0, 1), true):
		fails.append("a part in the hand does not show the room above its second cell")
	_hand_empty = true
	_load("Citadel")
	gun = cells.keys().filter(func(q): return cells[q][0] == "cannon_m")[0]
	var over := _above_below(gun + Vector3i.DOWN)
	if not over.begins_with("Above: Cannon M. Below: ") or _above_below(Vector3i(30, 0, 30)) != "":
		fails.append("under the Citadel's cannon the card says '%s'" % over)
	mirror = keep_m


## First-timer round 3 (24 Dec): the ship and the cards after a click that was right.
func _selftest_round3(fails: Array) -> void:
	# A ram spike before the Ranger's nose: nobody walks there, so no corridor
	# opens before the laser beside it.
	_apply_design(DesignLib.get_design("Ranger"))
	_set_layer(0)
	var before: Array = DesignLib.check(_design()).issues.map(func(it): return it.tag)
	var tip := 1 << 20
	for a in cells:
		tip = mini(tip, a.z)
	if DesignLib.all_parts() or not DesignLib.is_later("ram"):
		_set_tool("ram")
		_snapshot()
		_place(Vector3i(0, 0, tip - 1))
		if cells.get(Vector3i(0, 0, tip - 1), [""])[0] != "ram":
			fails.append("round 3: no ram spike before the Ranger's nose")
		for it in DesignLib.check(_design()).issues:
			if not it.tag in before and it.tag in ["GUN BLOCKED", "LINE BLOCKED", "NO GUN CAN FIRE", "BOXED IN", "NO DOOR"]:
				fails.append("round 3: a ram spike at the nose brought %s" % it.tag)
		_do_undo()
	# One card, one direction: the pilot's guns go straight ahead, a gunner's
	# turret all round.
	for t in ["halberd", "firebomb"]:
		_set_tool(t)
		for who in ["helm", "gun1"]:
			_set_seat(who, false)
			var txt := _tool_card.get_parsed_text()
			if txt.contains("all round") == (who == "helm") or txt.contains("straight ahead") != (who == "helm"):
				fails.append("round 3: %s fired by %s reads: %s" % [t, who, txt])
	_set_seat("helm", false)
	# One tab for all four drones, and tiles in Weapons that lead to the rest.
	var cats := _categories()
	var names := cats.map(func(c): return c[0])
	for t in Defs.MODULES:
		if Defs.MODULES[t].has("bay") and (DesignLib.all_parts() or not DesignLib.is_later(t)):
			if not "Drones" in names or not t in cats[names.find("Drones")][1]:
				fails.append("round 3: %s is not in the tab Drones" % _pname(t))
			_set_tool(t)
			var lines := _tool_card.get_parsed_text().split("\n", false)
			if lines.size() != 5 or not lines[3].begins_with("START IT:") or not lines[4].begins_with("BEATS IT:"):
				fails.append("round 3: %s reads in another order: %s" % [_pname(t), lines])
	var tab_rows := {}
	for i in cats.size():
		var tb: Control = _cat_tabs.get_meta("b%d" % i)
		tab_rows[int(tb.position.y)] = true
	if tab_rows.size() > 3:
		fails.append("round 3: the tabs take %d rows" % tab_rows.size())
	for tab in ELSEWHERE:
		_set_category(names.find(tab))
		var want := elsewhere(tab)
		if _elsewhere.get_child_count() != want.size():
			fails.append("round 3: %d tiles under %s lead elsewhere, not %d" % [_elsewhere.get_child_count(), tab, want.size()])
		for k in want.size():
			_set_category(names.find(tab))
			_elsewhere.get_child(k).pressed.emit()
			if cats[_cat][0] != want[k][1] or not want[k][2].any(func(t): return _part_buttons.has(t)):
				fails.append("round 3: the tile %s leads to %s" % [want[k][0], cats[_cat][0]])
	if DroneReach.beats("watch") != "shoot it, 6 hits, two people do it easily. Or break its bay.":
		fails.append("round 3: the watch drone's card no longer says what its lesson says: %s" % DroneReach.beats("watch"))
	if RangeLine.reach("drones_fight") != 600.0:
		fails.append("round 3: the fighting drone's card says 600 m, the game %s" % RangeLine.reach("drones_fight"))
	if not "wherever it hits" in PART_HELP.ward or not "%d s" % int(Defs.WARD_RECHARGE) in PART_HELP.ward:
		fails.append("round 3: the ward's card names no reach or another time")
	# Too few Command Points: the cheapest way out stands first, and it is enough.
	_apply_design(DesignLib.get_design("Ranger"))
	var cs: Array = _design().cells.duplicate(true)
	for k in 2:
		cs.append([ "halberd", 6 + k, 0, 0, "gun1", "", 0, false])
	var need := DesignLib.cp_of(cs)
	var say := DesignLib.more_cp(cs)
	if need.x <= need.y or not say.begins_with("Take off ") or not ", or build a " in say:
		fails.append("round 3: %s Command Points, the advice: %s" % [need, say])
	# Ships people find: no group named Test, no Anvil.
	for n in DesignLib.names():
		if DesignLib.is_preset(n) and str(Designs.ALL[n].get("category", "")) == "Test":
			fails.append("round 3: %s stands in the group Test" % n)


## Mines, saw arm, spike plates, grinder, cloak, probes: the skin leaves them
## their way, a place where they can never work is said, before the click too,
## and their cards have three lines with the keys of the key settings
## (specs/builder-hidden-wave-plan.md).
func _selftest_hidden_wave(fails: Array) -> void:
	var tags := func(kind: String) -> Array:
		return DesignLib.check(_design()).issues.filter(func(it): return it.kind == kind)
	var hull := func() -> void:
		_new()
		mirror = false
		mirror_fb = false
		auto_skin = true
		_set_layer(0)
		for x in range(-3, 4):
			for z in range(1, 8):
				if not _owner.has(Vector3i(x, 0, z)) or _auto.has(_owner[Vector3i(x, 0, z)]):
					_do_op({"op": "place", "at": Vector3i(x, 0, z), "e": ["hull", "", "", 0, false]})
		_reskin()
	var put := func(t: String, at: Vector3i) -> void:
		for q in DesignLib.covered([t, at.x, at.y, at.z, "", "", 0]):
			if _owner.has(q):
				_do_op({"op": "remove", "at": _owner[q]})
		_do_op({"op": "place", "at": at, "e": [t, "", "", 0, false]})
		_reskin()
	# What the line beside the mouse says there, and that it is what the check
	# says once it stands.
	var both := func(t: String, at: Vector3i, kind: String, want: bool, where: String) -> void:
		_set_tool(t)
		_ul_key = ""
		var said := _useless_after(at, DesignLib.footprint(t, 0), "")
		put.call(t, at)
		if (said.get("kind", "") == kind) != want:
			fails.append("hidden wave, %s: before the click it says '%s'" % [where, said.get("tag", "")])
		if tags.call(kind).is_empty() == want:
			fails.append("hidden wave, %s: %d faults, wanted %s" % [where, tags.call(kind).size(), want])
		elif want and kind != "jump_weak" and tags.call(kind)[0].text != said.get("text", ""):   # the drive counts parts: the skin adds some
			fails.append("hidden wave, %s: '%s' before the click, '%s' after" % [where, said.get("text", ""), tags.call(kind)[0].text])
	for k in [["saw", "saw_reach"], ["grinder", "mouth_blocked"]]:
		hull.call()
		var bow := 99
		for q: Vector3i in _owner:
			if not _auto.has(_owner[q]):
				bow = mini(bow, q.z)
		var nose := Vector3i(0, 0, bow - 2)
		both.call(k[0], nose, k[1], false, k[0] + " at the bow")
		var shut: Array = DesignLib.ahead_cells([k[0], nose.x, 0, nose.z, "", "", 0]).filter(func(q): return _owner.has(q))
		if not shut.is_empty():
			fails.append("hidden wave: the skin stands before the %s at %s" % [k[0], shut])
		if not _owner.has(nose + Vector3i(1, 0, 1)):
			fails.append("hidden wave: the skin left the sides of the %s bare too" % k[0])
		_do_op({"op": "place", "at": nose + Vector3i(0, 0, -1), "e": ["hull", "", "", 0, false]})
		_reskin()
		if tags.call(k[1]).is_empty() or not "Hull" in tags.call(k[1])[0].text:
			fails.append("hidden wave: a corridor before the %s: %s" % [k[0], tags.call(k[1]).map(func(it): return it.text)])
		hull.call()
		both.call(k[0], Vector3i(0, 0, 8), k[1], true, k[0] + " at the stern")
	# A bow that reaches farther than the disc, beside the arm.
	hull.call()
	for z in range(-8, 1):
		if not _owner.has(Vector3i(3, 0, z)) or _auto.has(_owner[Vector3i(3, 0, z)]):
			_do_op({"op": "place", "at": Vector3i(3, 0, z), "e": ["hull", "", "", 0, false]})
	_reskin()
	both.call("saw", Vector3i(-3, 0, -1), "saw_reach", true, "a saw behind a long bow")
	# Spike plates: no grey plate over them, a tip where nothing touches them.
	hull.call()
	both.call("spikes", Vector3i(4, 0, 4), "plate_inside", false, "a plate on the side")
	if _owner.has(Vector3i(5, 0, 4)):
		fails.append("hidden wave: the skin covers a spike plate")
	if not tags.call("armour_loose").is_empty():
		fails.append("hidden wave: a spike plate leaves loose armour")
	both.call("spikes", Vector3i(0, 0, 4), "plate_inside", true, "a plate in a corridor")
	# The large launcher: marked only while the match has warheads, and only
	# when something stands over it, also a deck higher up.
	var had := WarheadDock.told
	for on in [false, true]:
		WarheadDock.told = "on" if on else "off"
		for high in [0, 1, 2]:
			hull.call()
			if high > 0:
				_set_layer(high)
				_do_op({"op": "place", "at": Vector3i(1, high, 4), "e": ["hull", "", "", 0, false]})
				_set_layer(0)
				_reskin()
			both.call(Warhead.LAUNCHER, Vector3i(0, 0, 3), "roof_covered", on and high > 0, "a launcher, warheads %s, a room %d decks up" % ["on" if on else "off", high])
	WarheadDock.told = had
	# The cloak: a small ship may, a Behemoth may not.
	_apply_design(DesignLib.get_design("Ranger"))
	if not DesignLib.useless(["cloak", 0, 0, 0, "", "", 0], {}, DesignLib.class_of(_design().cells), func(_q): return "").is_empty():
		fails.append("hidden wave: a Ranger is too big to cloak")
	_apply_design(DesignLib.get_design("Beacon"))
	var spot = null
	for a: Vector3i in cells.keys():
		if spot == null and a.y == 0 and Defs.family(cells[a][0]) == "hull" and [Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(1, 0, 1)].all(func(dv): return cells.has(a + dv) and Defs.family(cells[a + dv][0]) in ["hull", "armor"]):
			spot = a
	if spot == null:
		fails.append("hidden wave: no room for a cloak in the Beacon, the test proves nothing")
	else:
		both.call("cloak", spot, "cloak_big", true, "a cloak on a Behemoth")
	# A small jump drive on a big ship (QA's Shade, one part too many).
	for a: Vector3i in cells.keys():
		if cells.has(a) and cells[a][0] == "jump_l":
			_do_op({"op": "remove", "at": a})
	both.call("jump", Vector3i(0, 0, 4), "jump_weak", true, "a small jump drive on a Behemoth")
	both.call("jump_l", Vector3i(0, 0, 4), "jump_weak", false, "a big jump drive on a Behemoth")
	# The mine rack: any side out to space will do, boxed in is a fault.
	hull.call()
	put.call("mines", Vector3i(4, 0, 4))
	if not tags.call("no_way_out").is_empty() or DroneGate.lane(_gate_at(Vector3i(4, 0, 4))).any(func(q): return _owner.has(q)):
		fails.append("hidden wave: a mine rack at the side has no way out")
	hull.call()
	_set_tool("mines")
	_bx_key = ""
	_boxed_after(Vector3i(0, 0, 3), DesignLib.footprint("mines", 0), "")
	if _bx_gate == null or not _bx_gate.is_empty():
		fails.append("hidden wave: held amidships the mine rack finds a way out: %s" % [_bx_gate])
	put.call("mines", Vector3i(0, 0, 3))
	if tags.call("no_way_out").is_empty() or not "mine" in tags.call("no_way_out")[0].text:
		fails.append("hidden wave: a boxed-in mine rack: %s" % [tags.call("no_way_out").map(func(it): return it.text)])
	# A pod leaves through the roof, else the floor, else an outer long wall. With
	# none of them free it is a red fault, as with a drone bay (28 Dec); a bay
	# with any of them free is never named.
	hull.call()
	put.call("pod", Vector3i(0, 0, 3))
	var ways := []
	for y in [1, -1, 0]:
		ways.append(DesignLib.pod_way(DesignLib.covered(["pod", 0, 0, 3, "", "", 0]), func(q): return _owner.has(q))[0])
		var said: Array = tags.call("no_way_out")
		if said.is_empty() != (ways[-1] != "none") or not said.all(func(it): return "pod" in it.text and it.sev == DesignLib.STOP and it.fix.is_empty()):
			fails.append("pod room: its way out is %s, CHECKS says %s" % [ways[-1], said.map(func(it): return it.text)])
		# The game says the same of the ship that flies: skin or not, closed in or open.
		var ship = load("res://scripts/combat/combat_ship.gd").new()
		ship.setup({"id": 95, "team": 0, "design": "x", "design_data": _design(), "pos": Vector3.ZERO})
		if OutDrones.pod_shut(ship, ship.types.find("pod")) != (ways[-1] == "none"):
			fails.append("pod room: the builder's way out is %s, in play it is %s" % [ways[-1], "closed" if ways[-1] != "none" else "open"])
		ship.free()
		if y != 0:
			for z in [3, 4]:
				put.call("hull", Vector3i(0, y, z))
	if ways != ["up", "down", "none"]:
		fails.append("pod room: its ways out are %s, not up, down, none" % [ways])
	# Under two plates alone its Fix takes them away again.
	for z in [3, 4]:
		_do_op({"op": "remove", "at": Vector3i(0, 1, z)})
		put.call("armor", Vector3i(0, 1, z))
	_refresh_info_now()
	var shut := range(_issues.size()).filter(func(k): return _issues[k].kind == "no_way_out")
	if shut.size() != 1 or not _issues[shut[0]].fix.has("clear"):
		fails.append("pod room: no Fix for the plates over it")
	else:
		_fix_issue(shut[0])
		if not tags.call("no_way_out").is_empty() or _owner.has(Vector3i(0, 1, 3)) or _owner.has(Vector3i(0, 1, 4)):
			fails.append("pod room: the Fix leaves it closed in")
	# The two ships that carry them stay without a fault of these.
	for n in ["Minelayer", "Sawfish"]:
		_apply_design(DesignLib.get_design(n))
		for kind in ["saw_reach", "mouth_blocked", "cloak_big", "plate_inside", "no_way_out"]:
			if not tags.call(kind).is_empty():
				fails.append("hidden wave: the %s: %s" % [n, tags.call(kind)[0].text])
	# The cards.
	var was: int = Keybinds.key("cloak")
	Keybinds.rebind("cloak", KEY_J)
	for t in ["mines", "saw", "spikes", "grinder", "cloak", "probe", "probe2"]:
		_card_say(t)
		var lines: PackedStringArray = _tool_card.get_parsed_text().split("\n", false)
		var n := lines.size()
		if n < 5 or lines[2] != weapon_effect(t) or not lines[n - 2].begins_with("USE IT: ") or not lines[n - 1].begins_with("BEATS IT: ") or "{" in _tool_card.get_parsed_text():
			fails.append("hidden wave: the card of %s: %s" % [_pname(t), lines])
	if not "J at the helm" in use_line("cloak"):
		fails.append("hidden wave: the cloak's card keeps an old key: %s" % use_line("cloak"))
	Keybinds.rebind("cloak", was)
	# A card never pushes tiles out of the list at 1280 x 720 (seven lines of words).
	for t in ["mines", "saw", "spikes", "grinder", "cloak", "probe", "probe2"]:
		_card_say(t)
		if _tool_card.get_line_count() > (10 if t.begins_with("probe") else 9):   # Disrupt has fewer tiles
			fails.append("hidden wave: the card of %s takes %d lines" % [_pname(t), _tool_card.get_line_count()])
	# What a player reads names no part that is still kept back.
	for t in BEST_FOR:
		if not Defs.MODULES.has(t) or DesignLib.is_later(t):
			continue
		_card_say(t)
		var said: String = (_tool_card.get_parsed_text() + " " + BEST_FOR[t]).to_lower()
		for k in ["saw", "grinder", "probe", "fabricator"]:
			if DesignLib.is_later(k) and RegEx.create_from_string("\\b%ss?\\b" % k).search(said) != null:
				fails.append("hidden wave: the card of %s names the %s, which is kept back" % [_pname(t), k])
	# No line runs out of its tile at the size it steps down to.
	for c in _categories():
		for t in c[1]:
			if not BEST_FOR.has(t):
				fails.append("hidden wave: the tile of %s has no line of its own" % _pname(t))
	for t in BEST_FOR:
		if ThemeDB.fallback_font.get_string_size(BEST_FOR[t], HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x > 104.0:
			fails.append("hidden wave: '%s' runs out of its tile" % BEST_FOR[t])
	mirror = true


## NO STORAGE BESIDE IT: its Fix offers itself only where it mends the mark and
## breaks nothing, one Undo takes it back, else the line says what is in the way.
func _selftest_storage_fix(fails: Array) -> void:
	var find := func() -> int:
		for i in _issues.size():
			if _issues[i].kind == "fab_alone":
				return i
		return -1
	var kinds := func() -> Dictionary:
		var n := {}
		for it in _issues:
			n[it.kind] = n.get(it.kind, 0) + int(it.get("count", 1))
		return n
	var fixed := 0
	var refused := 0
	var longest := 0
	for n in ["Ranger", "Vanguard", "Reclaimer", "Lancer", "Ravager"]:
		_apply_design(DesignLib.get_design(n))
		_set_layer(0)
		var base := _state()
		var tried := 0
		# Every place beside the hull where a fabricator can stand.
		for a: Vector3i in base[0].keys():
			if a.y != 0 or tried >= 6 or (a.x + a.z) % 3 != 0:
				continue
			for dv in [Vector3i(1, 0, 0), Vector3i(-2, 0, 0), Vector3i(0, 0, 1)]:
				var spot: Vector3i = a + dv
				if not DesignLib.covered([Fabricator.PART, spot.x, spot.y, spot.z, "", "", 0]).all(func(q): return not _owner.has(q) or _auto.has(q)):
					continue
				_do_op({"op": "place", "at": spot, "e": [Fabricator.PART, "", "", 0, false]})
				_reskin()
				var t := Time.get_ticks_msec()
				_refresh_info_now()
				longest = maxi(longest, Time.get_ticks_msec() - t)
				var i: int = find.call()
				if i >= 0:
					tried += 1
					if _issues[i].fix.is_empty():
						refused += 1
						if not "In the way: " in _issues[i].text or _issues[i].text.ends_with("In the way: ."):
							fails.append("storage fix: %s offers none and gives no reason: %s" % [n, _issues[i].text])
					else:
						fixed += 1
						var was: Dictionary = kinds.call()
						var placed := cells.duplicate(true)
						var undos := _undo.size()
						var room: Array = _issues[i].fix.storage
						_fix_issue(i)
						var now: Dictionary = kinds.call()
						for k in now:
							if now[k] > was.get(k, 0):
								fails.append("storage fix: %s, fabricator at %s, storage at %s brought %s" % [n, spot, room, k])
						if int(now.get("fab_alone", 0)) >= int(was.fab_alone):
							fails.append("storage fix: %s, fabricator at %s still stands alone" % [n, spot])
						if not "value +" in _status.text:
							fails.append("storage fix: it does not say what it cost: %s" % _status.text)
						_do_undo()
						if _undo.size() != undos or not cells.recursive_equal(placed, 4):
							fails.append("storage fix: one Undo does not take it back (%s)" % n)
						# Armour of yours all round it: no Fix, the line names the armour.
						var body: Array = DesignLib.covered([Fabricator.PART, spot.x, spot.y, spot.z, "", "", 0])
						for q: Vector3i in body:
							for side in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
								if not q + side in body and (not _owner.has(q + side) or _auto.has(q + side)):
									_do_op({"op": "place", "at": q + side, "e": ["armor", "", "", 0, false]})
						_reskin()
						_refresh_info_now()
						i = find.call()
						if i < 0 or not _issues[i].fix.is_empty() or not "Armour" in _issues[i].text.get_slice("In the way: ", 1):
							fails.append("storage fix: %s, walled in, the line reads: %s" % [n, _issues[i].text if i >= 0 else "nothing"])
						else:
							refused += 1
				_restore([base[0].duplicate(true), base[1].duplicate(), base[2].duplicate(), base[3].duplicate(), base[4].duplicate()])
				break
	print("storage fix: %d mended, %d with a reason, longest check %d ms" % [fixed, refused, longest])
	if fixed < 10:
		fails.append("storage fix: only %d fabricators got one" % fixed)


## The parts list takes the room its card leaves, and the picked tile is in it.
func _selftest_list_room(fails: Array) -> void:
	for i in _categories().size():
		if _categories()[i][0] != "Weapons":
			continue
		_set_tool("hull")
		_set_category(i)
		for k in 4:
			await get_tree().process_frame
		var gap := _held_box.get_global_rect().size.y - _held_box.get_combined_minimum_size().y
		if gap > 6.0:
			fails.append("round 3: %d px stand empty under the card while the list is cut" % gap)
		for t in _categories()[i][1]:
			_set_tool(t)
			for k in 5:
				await get_tree().process_frame
			var b: Control = _part_buttons.get(t)
			var y := b.position.y - _pscroll.scroll_vertical
			if y < -1.0 or y + b.size.y > _pscroll.size.y + 1.0:
				fails.append("round 3: the tile of %s is out of sight after it was picked" % _pname(t))


## Weapons wave 1: what a gun does comes before its damage; the tabs hold.
func _selftest_wave1(fails: Array) -> void:
	for t in Defs.MODULES:
		var w: Dictionary = Defs.WEAPONS.get(Defs.MODULES[t].get("weapon", ""), {})
		if w.is_empty() or w.get("kind", "") in ["array", "tractor"]:
			continue
		var special: bool = w.has("effect") or int(w.get("pierce", 0)) > 0 or float(w.get("splash", 0.0)) > 0.0
		var facts := _weapon_facts(t)
		if special and (weapon_effect(t) == "" or facts.find(weapon_effect(t)) > facts.to_lower().find("every") or not facts.contains(weapon_effect(t))):
			fails.append("%s: the card does not say first what it does: %s" % [_pname(t), facts])
		if weapon_effect(t).length() > 96:
			fails.append("%s: the effect line is too long (%d)" % [_pname(t), weapon_effect(t).length()])
	# Power is written one way: "9 per min".
	for t in Defs.MODULES:
		if DesignLib.power_draw(t) > 0.0 and not t in HIDDEN_PARTS:
			_set_tool(t)
			if not _tool_card.get_parsed_text().contains("\u00a0per\u00a0min") or _tool_card.get_parsed_text().contains("/min"):
				fails.append("%s: power is not written 'per min': %s" % [_pname(t), _tool_card.get_parsed_text()])
				break
	# What beats a special part stands on its card, numbers from the game.
	for t in BEATS:
		_set_tool(t)
		if not _tool_card.get_parsed_text().contains(beats_line(t)) or beats_line(t).contains("{"):
			fails.append("%s: its card does not say what beats it: %s" % [_pname(t), _tool_card.get_parsed_text()])
	_set_tool("halberd")
	if not _tool_card.get_parsed_text().contains("Every %s\u00a0s" % _num(Defs.WEAPONS.halberd.charge + Defs.HALBERD_WIND)):
		fails.append("the Halberd's card leaves the wind-up out of its time")
	if absf(RangeLine.cut_cells() * DesignLib.CELL_M - Defs.HALBERD_SWEEP) > 0.01:
		fails.append("the Halberd's picture draws another cut than the gun makes")
	# A part in the list is on a ship people meet (vision 24 Dec).
	fails.append_array(PresetAudit.unmet(_categories()))
	for c in CATEGORIES:
		if c[0] == "Weapons" and c[1].any(func(t): return t in ["ion", "emp", "hook", "tractor"]):
			fails.append("a disrupting part is back on the Weapons tab")
	var ion := DesignLib.get_design("Ionizer").duplicate(true)
	if not DesignLib.check(ion).issues.any(func(it): return it.kind == "no_breaker") and not ion.cells.any(func(c): return c[0] == "laser"):
		fails.append("a ship of ion pulsers only is not told that nothing breaks them")
	ion.cells.append(["laser", 0, 1, 0, "helm", "", 0, false])
	if DesignLib.check(ion).issues.any(func(it): return it.kind == "no_breaker"):
		fails.append("TOO LITTLE DAMAGE although a laser is aboard")
	var tug := DesignLib.get_design("Ranger")
	if DesignLib.check(tug).issues.any(func(it): return it.kind == "no_breaker"):
		fails.append("TOO LITTLE DAMAGE on Ranger")


## Piled marks: no two badges touch, whatever the spots; one alone stays home.
## Pilot guns on a big ship say why gunner seats pay, by the size the game
## itself counts; small ships, gunner seats and homing missiles stay silent.
func _selftest_scatter(fails: Array) -> void:
	for n in ["Ranger", "Lancer", "Vanguard"]:
		_load(n)
		var ship = load("res://scripts/combat/combat_ship.gd").new()
		ship.setup({"id": 94, "team": 0, "design": n, "design_data": _design(), "pos": Vector3.ZERO})
		var big: bool = is_equal_approx(ship.helm_scatter(), Defs.HELM_SPREAD_MAX)
		ship.free()
		if big != (n != "Ranger"):
			fails.append("scatter: %s counts as big: %s" % [n, big])
		for c in [["laser", "helm", big], ["laser", "gun1", false], ["rocket", "helm", false], ["cannon", "helm", big], ["hook", "helm", false]]:
			_set_tool(c[0])
			_set_seat(c[1])
			if _tool_card.text.contains(SCATTER) != c[2] or _tool_card.text.count(SCATTER) > 1:
				fails.append("scatter: %s, %s from %s says it: %s" % [n, c[0], c[1], not c[2]])
	_set_seat("helm")


func _selftest_marks(fails: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6
	for run in 200:
		var homes: Array[Vector2] = []
		var ids := []
		for k in rng.randi_range(1, 9):
			ids.append(rng.randi_range(0, 5))
			homes.append(Vector2(rng.randi_range(0, 5), rng.randi_range(0, 5)) * 22.0 + Vector2(200, 200))
		var at := Marks.lay_marks(homes, ids, 9.0, 0.0, [] as Array[Rect2], 0.0)
		for a in at.size():
			for b in range(a + 1, at.size()):
				if (ids[a] != ids[b] or at[a] != at[b]) and absf(at[a].x - at[b].x) < 18.0 and absf(at[a].y - at[b].y) < 18.0:
					fails.append("marks %d and %d pile up: %s" % [a, b, homes])
					return
	if Marks.lay_marks([Vector2(50, 50)] as Array[Vector2], [0], 9.0, 0.0, [] as Array[Rect2], 0.0)[0] != Vector2(50, 50):
		fails.append("a lone mark left its cell")


## Reading in the right place (first-timer run on two decks, 29 Dec).
func _selftest_reading(fails: Array) -> void:
	_load("Vanguard")
	var room: Vector3i = cells.keys().filter(func(q): return Defs.family(cells[q][0]) == "medbay")[0]
	_remove(room)
	_refresh_info_now()
	var cut := _checks.get_parsed_text()
	if _issues.is_empty() or _issues.any(func(it): return cut.contains(it.text)) or not cut.contains(_issues[0].tag):
		fails.append("a room out, nothing in yet: the checks say %s" % cut)
	var stop: int = _issues.map(func(it): return it.sev).find(DesignLib.STOP)
	if stop < 0 or not _checks.text.is_empty() and not _checks.get_parsed_text().contains(_issues[stop].tag):
		fails.append("a STOP lost its title in the middle of a swap")
	# The next part opens the text, and so does a click on a title.
	_set_tool("medbay_s")
	_hand_empty = false
	mirror = false
	_place(room)
	_refresh_info_now()
	if _mid_swap or (not _issues.is_empty() and not _checks.get_parsed_text().contains(_issues[0].text)):
		fails.append("the next part is in and the checks still show only titles")
	_do_undo()
	_remove(room)
	_refresh_info_now()
	mirror = true
	_on_check_meta("go:0")
	if not _checks.get_parsed_text().contains(_issues[0].text):
		fails.append("a click on a title does not open the text")
	_set_view(0)
	_do_undo()
	var row: Control = _mirror_box.get_parent()
	for on in [true, false]:
		_mirror_box.button_pressed = on
		_mirror_fb_box.button_pressed = true
		if not _mirror_box.text.contains("front/back"):
			fails.append("front/back mirror is on and the Mirror button does not say so")
		for i in 3:
			await get_tree().process_frame
		if row.get_children().any(func(c): return c.visible and absf(c.position.y - _mirror_box.position.y) > 12.0):
			fails.append("front/back mirror on: the tool row grew a second line")
	_mirror_box.button_pressed = true
	_mirror_fb_box.button_pressed = false
	if _mirror_box.text != "Mirror (M)":
		fails.append("the Mirror button reads '%s' with front/back off" % _mirror_box.text)
	for w in [[0.01, "few"], [0.099, "few"], [0.101, "quarter"], [0.299, "quarter"], [0.301, "third"], [0.38, "third"], [0.419, "third"], [0.421, "half"], [0.599, "half"], [0.601, "most"], [1.0, "most"]]:
		if not EconDefs.later({"cost": {"ferrite": 100.0}, "have": {"ferrite": 100.0 * (1.0 - w[0])}}).contains(w[1]):
			fails.append("%.2f of the price does not say %s" % w)


func _selftest_twins(fails: Array) -> void:
	_new()
	mirror = true
	mirror_fb = false
	_set_layer(0)
	for q in _auto.keys():
		if cells.has(q) and cells[q][0] != "armor":
			cells.erase(q)
	_auto.clear()
	auto_skin = false
	_rebuild_owner()
	_set_tool("laser")
	_place(Vector3i(2, 0, -1))
	_refresh_info_now()
	var hit := -1
	for i in _issues.size():
		if _issues[i].kind == "sealed":
			if hit >= 0:
				fails.append("twin BOXED IN lines were not merged")
			hit = i
	if hit < 0:
		fails.append("hand armour round a mirrored laser pair gave no BOXED IN")
	else:
		var it: Dictionary = _issues[hit]
		if int(it.get("count", 1)) != 2:
			fails.append("BOXED IN twin count is %s, want 2" % it.get("count", 1))
		if not str(it.text).contains("armour you placed") or not str(it.text).begins_with("Laser S"):
			fails.append("BOXED IN line does not name the player's armour: " + str(it.text))
		_fix_issue(hit)
		_refresh_info_now()
		for j in _issues:
			if j.kind == "sealed":
				fails.append("one Fix did not mend both BOXED IN parts: " + str(j.text))
				break
	auto_skin = true


## Cold run 3 guards: Doors mode says why a wall can't take a door, a
## gunner-only ship gets NO PILOT GUN, a crawler gets SLOW with its number.
func _selftest_run3(fails: Array) -> void:
	_new()
	# Cold run 4 (LAN clip): the Save line lost its second sentence to the
	# one-line status. It keeps where to fly the ship.
	_say("Saved Hornet Mark Two. Fly it from the menu (PLAY ALONE, QUICK FIGHT), or print it at a shipyard (Y) in a galaxy match.", true)
	if not _status.text.contains("QUICK FIGHT"):
		fails.append("save line lost where to fly the ship: '%s'" % _status.text)
	var no := _door_verdict(Vector3i(0, 0, -1), Vector2(0.45, 0.0))
	if no.ok or not str(no.why).begins_with("Armour lies across this Cockpit wall"):
		fails.append("door verdict on the cockpit's armour side: %s" % [no])
	var yes := _door_verdict(Vector3i(0, 0, -1), Vector2(0.0, 0.45))
	if not yes.ok:
		fails.append("door verdict cockpit -> power core refused: %s" % [yes])
	mirror = true
	_set_layer(0)
	_set_seat("gun1")
	_set_tool("laser")
	_place(Vector3i(2, 0, -1))
	_set_seat("helm")
	var ck := DesignLib.check(_design())
	var tags: Array = ck.issues.map(func(it): return it.tag)
	if not "NO PILOT GUN" in tags:
		fails.append("gunner-only ship has no NO PILOT GUN tip: %s" % [tags])
	_set_tool("medbay")
	_place(Vector3i(1, 0, 2))
	_set_tool("shield")
	_place(Vector3i(2, 0, 1))
	for z in [4, 6, 8]:
		if float(DesignLib.stats(_design()).top_speed) < Defs.SLOW_TIP_SPEED:
			break
		_set_tool("medbay")
		_place(Vector3i(1, 0, z))
	var st := DesignLib.stats(_design())
	tags = DesignLib.check(_design()).issues.map(func(it): return it.tag)
	if float(st.top_speed) < Defs.SLOW_TIP_SPEED and not "SLOW" in tags:
		fails.append("%.1f m/s ship has no SLOW tip: %s" % [st.top_speed, tags])
	if float(st.top_speed) >= Defs.SLOW_TIP_SPEED:
		fails.append("run3 guard ship not slow enough (%.1f m/s): pick heavier parts" % st.top_speed)
	if not _card_hold:
		fails.append("cursor card not held after a placement")
	# One column before the bridge with two plates fewer than the others is named.
	var thin := DesignLib.get_design("Vanguard").duplicate(true)
	var at_bridge: Array = thin.cells.filter(func(c): return c[0] in Defs.BRAINS)[0]
	var plates: Array = thin.cells.filter(func(c): return DesignLib.is_plate(c[0]) and c[1] == at_bridge[1] and c[2] == 0 and c[3] < at_bridge[3])
	thin.cells.erase(plates[0])
	var hint: Array = DesignLib.check(thin).issues.filter(func(it): return it.kind == "thin_column")
	if hint.size() != 1 or not hint[0].text.contains("The left one has 1") or DesignLib.check(DesignLib.get_design("Vanguard")).issues.any(func(it): return it.kind == "thin_column"):
		fails.append("THIN COLUMN: %s" % [hint])
	# A nose is no plate: with noses in place of its plates a bridge lies open.
	var noses := DesignLib.get_design("Siege Barge").duplicate(true)
	for c in noses.cells:
		if c[0] == "armor":
			c[0] = "nose"
	var open_front: Array = DesignLib.check(noses).issues.filter(func(it): return it.kind == "open_line")
	if open_front.size() != 1 or not open_front[0].text.contains("too thin to count"):
		fails.append("noses in front of a bridge: %s" % [open_front])
	# A mining laser the pilot cannot reach: said, and not on a ship that can mine.
	for far in [0, 9]:
		var miner := DesignLib.get_design("Prospector").duplicate(true)
		for c in miner.cells:
			if Defs.family(c[0]) == "mining":
				c[1] += far * signi(c[1])
		if ("NOBODY CAN MINE" in DesignLib.check(miner).issues.map(func(it): return it.tag)) != (far > 0):
			fails.append("NOBODY CAN MINE with the mining lasers %d cells off" % far)
	# No room for spare rounds: said from corvette up, gone with a 2nd room,
	# and on none of our own ships.
	for n in DesignLib.names():
		if DesignLib.is_preset(n) and DesignLib.check(DesignLib.get_design(n)).issues.any(func(it): return it.kind == "no_spare_rounds"):
			fails.append("%s: NO SPARE ROUNDS on our own ship" % n)
	fails.append_array(PresetAudit.faults())
	# The range line and the pilot guns' number (vision 23 Dec).
	for n in Designs.ALL:   # names on the ruler never run into each other, on no ship of ours
		var font := ThemeDB.fallback_font
		var types: Array = DesignLib.get_design(n).cells.map(func(c): return c[0])
		var said := RangeLine.place(font, RangeLine.others(types, "laser").map(func(o): return [o[0], 16.0 + minf(o[1], 1000.0) * 0.47]), 10.0, Vector2(74.0, 135.0), 510.0)
		if said.size() != RangeLine.others(types, "laser").size():
			fails.append("range line of %s: marks share a name: %s" % [n, said])
		for i in said.size():
			if said[i][1] < (144.0 if said[i][3] == 0 else 9.0) or said[i][2] > 511.0 or range(i).any(func(j): return said[j][3] == said[i][3] and said[i][1] < said[j][2] + RangeLine.APART - 0.5):
				fails.append("range line of %s: names touch or share a mark: %s" % [n, said])
				break
	if RangeLine.others(["laser", "laser", "cannon", "hull", "rocket_l"], "cannon") != [["Laser S", 560.0], [DesignLib._plain("rocket_l"), 1000.0]]:
		fails.append("range line: %s" % [RangeLine.others(["laser", "laser", "cannon", "hull", "rocket_l"], "cannon")])
	if DesignLib.pilot_volleys(DesignLib.get_design("Ranger").cells) <= 0 or DesignLib.pilot_volleys(DesignLib.get_design("Prospector").cells) != 0:
		fails.append("pilot guns: volleys per battery")
	if not DesignLib.all_parts() and DesignLib.is_later("halberd") and "Halberdier" in DesignLib.group("Offensive"):
		fails.append("Halberdier left the group Test before its beam can be built")
	# An old ship with a Mending drone: one line, no Command Points for it.
	var old_bay: Dictionary = DesignLib.get_design("Redoubt").duplicate(true)
	var had_cp: int = DesignLib.cp_of(old_bay.cells).x
	for c in old_bay.cells:
		if c[0] == "cargo" and c[4] != "za":
			c[0] = "drones"
			break
	var told: int = DesignLib.check(old_bay).issues.filter(func(it): return it.kind == "bay_stays_off").size()
	if not DesignLib.all_parts() and (told != 1 or DesignLib.cp_of(old_bay.cells).x != had_cp):
		fails.append("a saved Mending drone: %d lines, Command Points %d, before %d" % [told, DesignLib.cp_of(old_bay.cells).x, had_cp])
	var one: Dictionary = DesignLib.get_design("Redoubt").duplicate(true)
	one.cells = one.cells.filter(func(c): return not (c[0] == "cargo" and c[4] != "za"))
	if not DesignLib.check(one).issues.any(func(it): return it.kind == "no_spare_rounds"):
		fails.append("Redoubt with one storage room: no NO SPARE ROUNDS tip")
	_selftest_r16(fails)
	_selftest_round2(fails)


## Every place an outline shows is fine after the click: no fault or tip on the
## new part. No single look takes so long that a giant stutters.
func _fit_spots_test(fails: Array) -> void:
	var keep := [_state(), tool, seat, rot, facing, mirror, _guide, layer]
	_guide = null
	mirror = false
	rot = 0
	var slow := 0
	var lit := 0
	for n in ["Ranger", "Mosquito", "Beacon"]:
		var sum := 0
		_load(n)
		_set_layer(0)
		for t in ["thruster", "booster", "drones_guard", "mines", "pod", "saw", "grinder"]:
			if DesignLib.is_later(t) and not DesignLib.all_parts():
				continue
			_empty_hand()
			_set_tool(t)
			_hand_empty = false
			_set_facing("")
			var looks := 0
			fit_spots.step(0)
			while not fit_spots.done and looks < 20000:
				var t0 := Time.get_ticks_usec()
				fit_spots._look()
				var took := Time.get_ticks_usec() - t0
				slow = maxi(slow, took)
				sum += took
				looks += 1
			var there := fit_spots.good.duplicate()
			lit += there.size()
			if there.is_empty() == (fit_spots.say() == ""):
				fails.append("%s on %s: %d places, but it says '%s'" % [t, n, there.size(), fit_spots.say()])
			if "--fit-say" in OS.get_cmdline_user_args():
				print("FIT %s %s: %d places, %d looks, %.0f ms so far, slowest %.0f, %s" % [n, t, there.size(), looks, sum / 1000.0, slow / 1000.0, fit_spots.say()])
			for p in there:
				if _in_line(p, DesignLib.footprint(t, 0)):
					fails.append("%s on %s: the outline at %s stands before a gun" % [t, n, p])
			for p in there.slice(0, 4 if n == "Beacon" else 40):
				_snapshot()
				_place(p)
				_refresh_info_now()
				if not cells.has(p) or cells[p][0] != t:
					fails.append("%s on %s: the outline at %s takes no click" % [t, n, p])
				var mine := DesignLib.covered(_entry(p, cells[p])) if cells.has(p) else []
				for it in _issues:
					if it.cells.any(func(q): return q in mine):
						fails.append("%s on %s: the outline at %s ends in %s" % [t, n, p, it.tag])
				_do_undo()
				_refresh_info_now()
	# Before a gun the card warns, and the click proves it.
	_load("Ranger")
	_set_layer(0)
	_set_tool("hull")
	for a in cells.keys():
		if cells.has(a) and cells[a][0] == "laser":
			var ahead: Vector3i = a + Vector3i.FORWARD
			_snapshot()
			var said := _in_line(ahead, Vector3i.ONE)
			_place(ahead)
			_refresh_info_now()
			if not said or not _issues.any(func(it): return it.tag in ["GUN BLOCKED", "LINE BLOCKED", "NO GUN CAN FIRE"]):
				fails.append("hull before the laser at %s: the card warns %s, the checks say %s" % [a, said, _issues.map(func(it): return it.tag)])
			_do_undo()
	print("[builder] outlines: %d places, slowest look %.1f ms" % [lit, slow / 1000.0])
	if lit == 0:
		fails.append("no part shows where it fits")
	_restore(keep[0])
	_guide = keep[6]
	mirror = keep[5]
	rot = keep[3]
	_set_tool(keep[1])
	_set_seat(keep[2])
	_set_facing(keep[4])
	_set_layer(keep[7])
	_refresh_info_now()


## What the card says before a click is what the click does, the trial leaves no
## trace, any cell of a gun stands for it, and the bars mark what was.
func _change_test(fails: Array) -> void:
	var keep := [_state(), tool, seat, rot, facing, mirror]
	_load("Ranger")
	mirror = true
	rot = 0
	_set_facing("")
	_set_seat("helm")
	var gun = null
	for a in cells:
		if cells[a][0] == "laser":
			gun = a
	if gun == null:
		fails.append("Ranger has no Laser S to swap")
		return
	var said := {}
	for t in ["laser_rapid", "laser_lite", "cannon_lite", "laser"]:
		_empty_hand()
		_hand_empty = false
		_set_tool(t)
		var sz := DesignLib.footprint(tool, rot)
		if _swap_at(gun, sz) == null:
			continue
		_refresh_info_now()
		var was := cells.duplicate(true)
		var rev := _rev
		var a := _sums(_design())
		var say := _change_after(gun, sz, "")
		if cells != was or _rev != rev:
			fails.append("%s: looking at a swap changed the ship" % t)
		var bar: float = _shown.guns
		_snapshot()
		_place(gun)
		_refresh_info_now()
		var b := _sums(_design())
		var did := GunSum.change(a, b).filter(func(s): return s != "")
		if say != did or say.is_empty():
			fails.append("%s: the card says %s, the click does %s" % [t, say, did])
		if not is_equal_approx(_was.get("guns", -1.0), bar) or not is_equal_approx(_shown.guns, b.guns.dps):
			fails.append("%s: the Guns bar marks %s, it stood at %s" % [t, _was.get("guns"), bar])
		said[t] = " ".join(say)
	if not "Guns 51 → 65 damage/s, on shields 39 → 46" in said.get("laser_rapid", "") or not "reach 560 → 480" in said.get("laser_rapid", ""):
		fails.append("Laser S to Rapid laser says '%s'" % said.get("laser_rapid", ""))
	_new()
	_refresh_info_now()
	if not _was.is_empty():
		fails.append("a new ship's bars mark the numbers of the last one: %s" % _was)
	_load("Frame M")
	_set_tool("laser_rapid")
	for q in DesignLib.covered(_entry(gun, cells[gun])):
		if _snap_swap(q) != gun:
			fails.append("pointing at %s of a gun does not mean the gun at %s" % [q, gun])
	var none := GunSum.of([])
	if GunSum.head(none) != "none" or GunSum.more(none) != "":
		fails.append("a ship without guns has a Guns number")
	for t in Defs.MODULES.keys().filter(DesignLib.is_weapon):
		if Defs.MODULES.has(t) and not GunSum.plain(t) and not GunSum.ALSO.has(t) and not DesignLib.is_later(t) and not Defs.MODULES[t].get("hidden", false):
			fails.append("%s has no number and no word on the Guns bar" % t)
	_restore(keep[0])
	mirror = keep[5]
	rot = keep[3]
	_set_tool(keep[1])
	_set_seat(keep[2])
	_set_facing(keep[4])
	_refresh_info_now()


## First-timer round of 24 Dec: what the builder said wrong or not at all.
func _selftest_round2(fails: Array) -> void:
	# 1. Speed is what really pushes forward, on every ship of ours.
	for n in DesignLib.names():
		if not DesignLib.is_preset(n):
			continue
		var d := DesignLib.get_design(n)
		var st := DesignLib.stats(d)
		var ship: Node3D = load("res://scripts/combat/combat_ship.gd").new()
		add_child(ship)
		ship.setup({"id": 77, "team": 0, "design": n, "design_data": d, "pos": Vector3.ZERO})
		var by: Dictionary = ship.thrust_by_dir()
		var k := 6.0 / float(ship.total_cells) / Defs.DAMPING
		for w in [["top_speed", Vector3i(0, 0, -1)], ["back_speed", Vector3i(0, 0, 1)]]:
			if absf(float(st[w[0]]) - float(by.get(w[1], 0.0)) * k) > 0.05:
				fails.append("%s: %s says %.1f, the ship does %.1f" % [n, w[0], st[w[0]], float(by.get(w[1], 0.0)) * k])
		ship.free()
		var cp := DesignLib.cp_of(d.cells)
		if cp != Vector2i(st.cp_cost, st.cp_supply):
			fails.append("%s: Command Points told two ways, %s and %d/%d" % [n, cp, st.cp_cost, st.cp_supply])
	# 2, 5, 9. A pod with nothing on it, then too many guns; the two Fixes.
	_new()
	var find := func(kind: String) -> int: return _issues.map(func(it): return it.kind).find(kind)
	_refresh_info_now()
	if find.call("no_gun") < 0:
		fails.append("a ship without a gun has no NO GUN tip")
	# What the page says about the class is what the size is made of.
	for t in Defs.MODULES:
		if DesignLib.is_later(t):
			continue
		var adds: bool = DesignLib.power_draw(t) > 0.0 or int(Defs.MODULES[t].get("cp", 0)) > 0
		if not adds and ((DesignLib.is_weapon(t) and t != "aperture") or Defs.family(t) in ["shield", "control", "scanner", "mining"]):
			fails.append("%s adds nothing to the size, the page says it does" % t)
		if adds and Defs.family(t) in ["helm", "bridge", "command", "reactor", "thruster", "hull", "cargo"]:
			fails.append("%s adds to the size, the page says it does not" % t)
	for kind in ["thrust_back", "thrust_side"]:
		var i: int = find.call(kind)
		if i < 0 or _issues[i].fix.is_empty():
			fails.append("%s on the starter ship has no Fix" % kind)
			continue
		var before := cells.size()
		var depth := _undo.size()
		_fix_issue(i)
		if find.call(kind) >= 0 or _issues.any(func(it): return it.sev == DesignLib.STOP):
			fails.append("%s: the Fix left %s" % [kind, _issues.map(func(it): return it.tag)])
		if not "Undo removes" in _status.text or not "forward" in _status.text:
			fails.append("%s: the Fix says '%s'" % [kind, _status.text])
		if _undo.size() != depth + 1:
			fails.append("%s: the Fix is %d undo steps" % [kind, _undo.size() - depth])
		_do_undo()
		_refresh_info_now()
		if cells.size() != before or find.call(kind) < 0:
			fails.append("%s: one Undo does not take the Fix back" % kind)
	mirror = true
	_set_seat("helm")
	_set_tool("halberd" if DesignLib.all_parts() or not DesignLib.is_later("halberd") else "laser_l")
	var guard := 0
	while DesignLib.cp_of(_design().cells).x <= DesignLib.cp_of(_design().cells).y and guard < 8:
		var at := Vector3i(3 + guard, 0, 0)
		var will := _cp_after(at, DesignLib.footprint(tool, rot), "")
		_place(at)
		var now := DesignLib.cp_of(_design().cells)
		if (will != Vector2i.ZERO) != (now.x > now.y) or (will != Vector2i.ZERO and will != now):
			fails.append("GUNS STAY OFF before the click says %s, after it %s" % [will, now])
		guard += 1
	_refresh_info_now()
	var g: int = find.call("cp")
	if g < 0 or _issues[g].sev != DesignLib.STOP or _issues[g].tag != "GUNS STAY OFF" or not "GUNS STAY OFF" in _checks.get_parsed_text():
		fails.append("too many guns for the crew: no orange GUNS STAY OFF line")
	_change_test(fails)
	_fit_spots_test(fails)
	# 4, 11. Help texts carry no size (the grey line has it) and open with a use.
	var size := RegEx.create_from_string("\\d ?x ?\\d|cells? long")
	var bare := RegEx.create_from_string("^[\\d\\s]")
	for t in PART_HELP:
		if size.search(PART_HELP[t]) != null or bare.search(PART_HELP[t]) != null or str(PART_HELP[t]).get_slice(".", 0).split(" ").size() < 2:
			fails.append("help of %s carries a size or opens without a use: %s" % [t, PART_HELP[t]])
	# 6. Who fires it, in words.
	_set_tool("laser")
	_set_seat("gun1")
	if not "nobody" in _seat_say.text:
		fails.append("a gunner's gun does not say nobody fires it alone: '%s'" % _seat_say.text)
	_set_seat("helm")
	# 12. The beam array's pictures are buttons.
	_recipe.picked.emit("prism")
	if tool != "prism":
		fails.append("the PRISM picture does not take the prism")
	_new()


## Cold run 5 guards (vision 2026-12-23): More tools, Skin off, ghosts,
## paint in view, codes in plain words, unsaved work.
func _selftest_run5(fails: Array) -> void:
	# A. Every toggle says its state; the rare ones stay folded.
	_more_btn.button_pressed = true
	for i in 3:
		await get_tree().process_frame
	for c in _toggles:
		if not (c.text.ends_with(": ON") or c.text.ends_with(": OFF")) or c.text.ends_with(": ON") != c.button_pressed:
			fails.append("tool button does not say its state: '%s'" % c.text)
	if _attach_box.is_visible_in_tree() or not _auto_box.is_visible_in_tree():
		fails.append("More tools: rare tools must be folded, Skin must show")
	var tall := _top_panel.size.y
	for c in [_auto_box, _ghost_box]:
		c.button_pressed = not c.button_pressed
		for i in 3:
			await get_tree().process_frame
		if _top_panel.size.y != tall or _rare_btn.global_position.y > _auto_box.get_global_rect().end.y:
			fails.append("switching %s moved the tool rows" % c.get_meta("name"))
		c.button_pressed = not c.button_pressed
	for c: CheckBox in [_auto_box, _auto_door_box, _mirror_fb_box, _ghost_box, _all_box, _b3_box]:
		for k in 2:
			_say("")
			c.button_pressed = not c.button_pressed
			var key: String = str(c.get_meta("name")).get_slice("(", 1).left(1)
			if not _status.text.contains("(%s)" % key) or _status.text.length() < 30:
				fails.append("%s says no key in the status line: '%s'" % [c.get_meta("name"), _status.text])
	# B. Skin off and on again leaves the design alone.
	for nm in ["Ranger", "Vanguard"]:
		_load(nm)
		var was := DesignLib.to_code(_design())
		var kinds: Array = DesignLib.check(_design()).issues.map(func(it): return it.tag)
		_auto_box.button_pressed = false
		if DesignLib.to_code(_design()) != was:
			fails.append("Skin off changed %s" % nm)
		if DesignLib.check(_design()).issues.map(func(it): return it.tag) != kinds:
			fails.append("Skin off changed the checks of %s" % nm)
		_auto_box.button_pressed = true
		if DesignLib.to_code(_design()) != was:
			fails.append("Skin off and on again changed %s" % nm)
	_new()
	_auto_box.button_pressed = false
	var grey := _auto.size()
	_set_tool("medbay")
	_place(Vector3i(6, 0, 0))
	if _auto.size() > grey:
		fails.append("Skin off still wrapped a new part")
	_auto_box.button_pressed = true
	if _auto.size() <= grey:
		fails.append("Skin back on did not wrap the new part")
	# C. A ghost gets no skin, no check and no line under a seat.
	_new()
	mirror = false
	var skin0 := _auto.keys()
	var tags0: Array = DesignLib.check(_design()).issues.map(func(it): return it.tag)
	var st0 := DesignLib.stats(_design())
	ghost_brush = true
	_set_tool("laser")
	_set_seat("helm")
	_place(Vector3i(5, 0, 0))
	_set_tool("thruster")
	_place(Vector3i(-5, 0, 0))
	ghost_brush = false
	mirror = true
	if _auto.keys().any(func(p): return not p in skin0) or _auto.size() != skin0.size():
		fails.append("the skin changed round a ghost")
	var tags1: Array = DesignLib.check(_design()).issues.map(func(it): return it.tag)
	if tags1 != tags0:
		fails.append("ghosts changed the checks: %s, was %s" % [tags1, tags0])
	var st := DesignLib.stats(_design())
	if not st.guns.is_empty() or st.ghosts != 2 or int(st.planned.get("laser", 0)) != 1 or st.top_speed != st0.top_speed:
		fails.append("ghosts count as parts in the stats: guns %s, planned %s" % [st.guns, st.planned])
	_refresh_info_now()
	if not _stats.get_parsed_text().contains("Planned (ghosts") or _stats.get_parsed_text().contains("Pilot:"):
		fails.append("ghost gun not listed as planned: " + _stats.get_parsed_text())
	for t in ["helm", "core_s"]:
		var d := _design()
		for c in d.cells:
			if c[0] == t:
				c[7] = true
		if not DesignLib.check(d).issues.any(func(it): return it.tag == "ONLY A GHOST" and it.sev == DesignLib.STOP):
			fails.append("a ghost %s as the only one is not flagged" % t)
	# D. Paint: buttons and picture on screen whatever the sheet is
	# scrolled to, and a click changes the picture and says so.
	_load("Ranger")
	_refresh_info_now()
	for i in 3:
		await get_tree().process_frame
	var screen := get_viewport().get_visible_rect()
	for pos in [0, 100000]:
		_rscroll.scroll_vertical = pos
		await get_tree().process_frame
		for b: Control in [_vp3d_box, _paint_row] + _shade_buttons + _pattern_buttons:
			if not screen.encloses(b.get_global_rect()) or not b.is_visible_in_tree() or not _right_panel.get_global_rect().grow(1.0).encloses(b.get_global_rect()):
				fails.append("paint or its picture is off screen at scroll %d: %s %s" % [pos, b, b.get_global_rect()])
	_rscroll.scroll_vertical = 0
	if DisplayServer.get_name() != "headless":
		var shots: Array[Image] = []
		for v in [0, 1, 2]:
			(_shade_buttons[v] as Button).pressed.emit()
			for i in 6:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			shots.append(_vp3d.get_texture().get_image())
		for v in [1, 2]:
			var diff := 0
			for x in range(0, shots[0].get_width(), 4):
				for y in range(0, shots[0].get_height(), 4):
					var a := shots[0].get_pixel(x, y)
					var c := shots[v].get_pixel(x, y)
					diff += int(absf(a.r - c.r) + absf(a.g - c.g) + absf(a.b - c.b) > 0.06)
			var part := diff / float(shots[0].get_width() * shots[0].get_height() / 16.0)
			print("[run5] paint %s changes %.1f %% of the picture" % [DesignLib.PAINT_SHADES[v][0], part * 100.0])
			if part < 0.02:
				fails.append("paint %s changes only %.1f %% of the picture" % [DesignLib.PAINT_SHADES[v][0], part * 100.0])
	_say("")
	(_pattern_buttons[1] as Button).pressed.emit()
	_ed.gui_input.emit(InputEventMouseMotion.new())
	if _paint_peek:
		fails.append("the 3D picture stays closed after painting, back on the grid")
	if not _status.text.contains("stripes"):
		fails.append("a paint click says nothing: '%s'" % _status.text)
	# E. Codes in plain words; a bad paste names which of three it is.
	_new()
	var code := DesignLib.to_code(_design())
	for c in [["hey look at my ship lol", "not"], ["", "not"], [code.left(code.length() - 9), "cut"], [code.left(12), "cut"], ["LC2:" + code.substr(4), "newer"],
			[code, ""], ["my ship: `%s` try it" % code, ""]]:
		var got := DesignLib.read_code(c[0])
		if got[1] != c[1] or (c[1] == "") == got[0].is_empty():
			fails.append("code '%s...' read as '%s', want '%s'" % [str(c[0]).left(14), got[1], c[1]])
	var odd := _design()
	odd.cells[0][0] = "part_from_2030"
	if DesignLib.read_code(DesignLib.to_code(odd))[1] != "newer":
		fails.append("a code with an unknown part is not called newer")
	for why in PASTE_WHY:
		if _fit_status(PASTE_WHY[why]) != PASTE_WHY[why]:
			fails.append("paste line does not fit the status line: " + PASTE_WHY[why])
	# F. Unsaved work asks once, and only when something changed.
	_new()
	var last := str(_cfg_get("last_saved", ""))
	var ran := [0]
	var go := func(): ran[0] += 1
	_ask_unsaved("Test", go)
	if ran[0] != 1 or _is_unsaved():
		fails.append("a new, untouched ship asks to be saved")
	_set_tool("medbay")
	_place(Vector3i(6, 0, 0))
	for a in ["cancel", "discard", "save"]:
		var n0: int = ran[0]
		design_name = "Selftest Unsaved"
		_ask_unsaved("Test", go)
		if ran[0] != n0 or not _unsaved_dlg.visible:
			fails.append("unsaved work was not asked about (%s)" % a)
		_unsaved_dlg.answer(a)
		if ran[0] != n0 + (0 if a == "cancel" else 1):
			fails.append("unsaved dialog, %s: went on %d times" % [a, ran[0] - n0])
	if _is_unsaved() or not DesignLib.has("Selftest Unsaved"):
		fails.append("Save in the unsaved dialog did not save")
	# Enter saves, Esc cancels, nothing but a click on it discards.
	for kc in [[KEY_ESCAPE, "cancel"], [KEY_ENTER, "save"], [KEY_KP_ENTER, "save"]]:
		var got := [""]
		var hear := func(a): got[0] = a
		_unsaved_dlg.ask("Not saved yet", "x", [["save", "Save"], ["cancel", "Cancel"], ["discard", "Discard"]], "cancel")
		_unsaved_dlg.answered.connect(hear, CONNECT_ONE_SHOT)
		for key in [KEY_TAB, KEY_RIGHT, KEY_RIGHT, KEY_SPACE, kc[0]]:
			var ev := InputEventKey.new()
			ev.keycode = key
			ev.physical_keycode = key
			ev.pressed = true
			get_viewport().push_input(ev)
			await get_tree().process_frame
		if got[0] != kc[1]:
			fails.append("unsaved question: %s answers '%s', want %s" % [OS.get_keycode_string(kc[0]), got[0], kc[1]])
	var ids: Array = _unsaved_dlg.buttons.keys()
	if ids != ["save", "cancel", "discard"]:
		fails.append("unsaved question buttons in the order %s" % [ids])
	_do_undo()
	if not _is_unsaved():
		fails.append("a change after saving does not count as unsaved")
	# F1. A ram stays the very front: no skin and no Fix thruster before it. A
	# wide part on the middle line stands once, where you point. A Bridge
	# takes the Cockpit's place (hand play 2026-12-24).
	_new()
	_set_tool("ram")
	_place(Vector3i(0, 0, -3))
	_set_tool("charge")
	_place(Vector3i(1, 0, -3))
	if cells.keys().any(func(q): return q.z < -3):
		fails.append("the skin grows in front of a ram")
	for c in DesignLib.push_spots(_entries(), ["back"]):
		if DesignLib.covered(c).any(func(q): return q.z < -3):
			fails.append("a thruster from Fix stands in front of a ram")
	cells.erase(Vector3i(0, 0, 1))   # the thruster: its exhaust is kept clear
	_rebuild_owner()
	_reskin()
	_set_tool("bridge")
	_place(Vector3i(0, 0, 2))
	if not cells.has(Vector3i(0, 0, 2)) or cells.values().filter(func(e): return e[0] == "bridge").size() != 1:
		fails.append("a Bridge on the middle line does not stand once, where the mouse was")
	if not _joins(Vector3i(0, 0, 7), DesignLib.footprint(tool, rot)) or _joins(Vector3i(0, 0, 19), DesignLib.footprint(tool, rot)):
		fails.append("a corridor's reach: the card is wrong about what a click joins")
	_new()
	fails.append_array(_mark_and_way_test())
	fails.append_array(_crew_need_test())
	# F2. A second new ship never writes over the first, and Undo over New
	# brings the first one back with its name (hand play 2026-12-24).
	_new()
	_save()
	var first := design_name
	_new()
	_set_tool("reactor")
	_place(Vector3i(1, 0, 0))
	_save()
	var second := design_name
	if second == first or DesignLib.get_design(first).cells.size() == DesignLib.get_design(second).cells.size():
		fails.append("a second new ship is saved over the first (%s, %s)" % [first, second])
	design_name = first
	_save()
	if design_name == first or DesignLib.get_design(first).cells.size() == DesignLib.get_design(design_name).cells.size():
		fails.append("a ship renamed to another saved ship's name writes over it")
	var third := design_name
	_new()
	_do_undo()
	if design_name != third or _home != third:
		fails.append("Undo over New: the ship is called %s, it was %s" % [design_name, third])
	for n in [first, second, third]:
		DesignLib.delete(n)
	_load("Ranger")
	_set_tool("laser")
	_place(Vector3i(0, 1, -2))
	design_name = "Selftest Unsaved"
	_home = design_name
	_save()
	_place(Vector3i(0, 1, 0))
	# G. Delete asks, Enter and Esc keep the ship, and the list never names
	# another ship afterwards.
	for kc in [KEY_ENTER, KEY_ESCAPE]:
		_delete()
		if _delete_dlg == null or not _delete_dlg.visible:
			fails.append("Delete does not ask")
			break
		var ev := InputEventKey.new()
		ev.keycode = kc
		ev.physical_keycode = kc
		ev.pressed = true
		get_viewport().push_input(ev)
		await get_tree().process_frame
		if _delete_dlg.visible or not DesignLib.has("Selftest Unsaved"):
			fails.append("%s in the delete question did not keep the ship" % OS.get_keycode_string(kc))
	_delete()
	_delete_dlg.answer("delete")
	if DesignLib.has("Selftest Unsaved") or cells.is_empty() or not _is_unsaved():
		fails.append("Delete: the ship is still saved, or gone from the grid")
	if _load_pick.selected != -1 or not _load_pick.text.begins_with(design_name):
		fails.append("after Delete the list says '%s', the grid holds %s" % [_load_pick.text, design_name])
	_delete()
	if _delete_dlg.visible:
		fails.append("Delete asks about a ship that is not saved")
	_cfg_set("last_saved", last)
	_more_btn.button_pressed = false
	_new()


func _editor_input_click(at: Vector2) -> void:
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		_editor_input(ev)


## Hand play 2026-12-23: what vanished, misled or lost work at 1280x720.
func _selftest_handplay(fails: Array) -> void:
	# The flight's settings never stay in the menu; its Undo comes back.
	var before := var_to_str([Net.settings.get("mode"), Net.settings.get("bots"), Net.settings.get("my_ship"), Net.settings.get("enemy_ship")])
	_load("Ranger")
	_set_layer(1)
	_place(Vector3i(9, 1, 0))
	var undo_n := _undo.size()
	TestFlight.begin("Ranger", "Dart", Net.BOTS_DUMMIES, {"ship": "Ranger", "undo": _undo.duplicate(), "redo": [], "layer": 1, "tool": "cannon", "seat": "gun1", "facing": "", "mirror": false})
	if not TestFlight.on() or Net.settings.enemy_ship != "Dart":
		fails.append("a test flight does not set up its duel")
	_load("Ranger")
	_land()
	if var_to_str([Net.settings.get("mode"), Net.settings.get("bots"), Net.settings.get("my_ship"), Net.settings.get("enemy_ship")]) != before or TestFlight.on():
		fails.append("a test flight changed the menu's Skirmish choices")
	if _undo.size() != undo_n or layer != 1 or tool != "cannon" or seat != "gun1" or mirror:
		fails.append("back from a flight: undo %d of %d, deck %d, %s, %s, mirror %s" % [_undo.size(), undo_n, layer, tool, seat, mirror])
	mirror = true
	_mirror_box.set_pressed_no_signal(true)
	# Opening another deck, the grid or a mode wipes old news.
	_say("old news")
	_set_layer(0)
	if _status.text != "":
		fails.append("the status line keeps old news on another deck: " + _status.text)
	_hover = Vector3i(0, 0, 0)
	_say("Can't go here.")
	_refuse(_hover)
	_update_hover(_ed_origin() + Vector2(3.5, 0.5) * _ed_cs)
	if _status.text != "" and _hover != Vector3i(0, 0, 0):
		fails.append("a refusal stays when the cursor has left its cell")
	# Doors in the hand look like doors; New and Load go back to parts.
	_door_box.button_pressed = true
	if not _tool_card.text.contains("Doors") or _part_buttons.values().any(func(b): return b.button_pressed) or _seat_row.visible:
		fails.append("DOORS on: the panel still shows a part in the hand")
	_load("Dart")
	if door_mode or not _tool_card.text.contains(_pname(tool)):
		fails.append("DOORS stays on after loading a ship")
	# CREW NEEDED keeps its place beside the longest class and name, also when
	# the match adds the team (vision, 24 Dec).
	for n in ["Lighthouse", "Citadel", "Lancer"]:
		_load(n)
		_name_edit.text = "The longest name anybody ever gave to a ship of this size"
		for people in [0, 1]:
			_refresh_info_now()
			_say_crew(CrewNeed.of(_design().cells), true, "", people)
			await get_tree().process_frame
			await get_tree().process_frame
			var room := _rscroll.get_global_rect().end.x - _rscroll.get_v_scroll_bar().size.x
			if _crew_label.get_global_rect().end.x > room - 4.0 or _crew_label.get_global_rect().position.x < _class_badge.get_global_rect().end.x or not _crew_label.is_visible_in_tree():
				fails.append("%s: '%s' at %s runs out of the panel (%d)" % [n, _crew_label.text, _crew_label.get_global_rect(), room])
	# The bar MORE BELOW never lies across a row of ON THIS SHIP (vision, 28 Dec).
	for n in ["Reclaimer", "Citadel", "Vanguard", "Siege Barge"]:
		_load(n)
		for k in 3:
			await get_tree().process_frame
		var bar := _more_below.global_position.y
		for chip: Control in _sys_flow.get_children():
			var cr := chip.get_global_rect()
			if _more_below.visible and cr.position.y < bar - 1.0 and cr.end.y > bar + 1.0:
				fails.append("%s: MORE BELOW cuts a row of ON THIS SHIP (%s, bar at %d)" % [n, cr, bar])
				break
	# A ship all in the picture stays so on another deck and beside a gun's reach bar.
	for n in ["Ranger", "Vanguard", "Dart"]:
		_load(n)
		_empty_hand()
		_side_open = false
		_set_layer(0)
		for f in 6:
			await get_tree().process_frame
		_ed_fit()
		await get_tree().process_frame
		for what: Callable in [func(): _set_layer(1), func(): _set_tool("laser"), func(): _set_layer(0), func(): _empty_hand()]:
			what.call()
			for f in 8:
				await get_tree().process_frame
			if not _ship_in_view():
				fails.append("%s runs past the edge by the builder's own doing (deck %d, reach bar %s)" % [n, layer, _reach_bar()])
	_load("Dart")
	await get_tree().process_frame
	# The ship list: every ship, on the screen, off the button; a click
	# outside only closes it.
	await get_tree().process_frame
	var open_btn: Button = _load_pick.get_child(_load_pick.get_child_count() - 1)
	open_btn.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var bare := Designs.ALL.keys().filter(func(n): return range(4).any(func(h): return not ShipPortrait._brought(h).has(ShipPortrait._key(DesignLib.get_design(n)))))
	bare.append_array(Defs.MODULES.keys().filter(func(t): return not t in HIDDEN_PARTS and not t in NO_MODEL and not _baked().has(t)))
	var black := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var none := ShipPortrait._dark(black)
	black.fill(Color(0.02, 0.02, 0.04))
	if not none or not ShipPortrait._dark(black) or Designs.ALL.keys().any(func(n): return ShipPortrait._dark(ShipPortrait._brought(0)[ShipPortrait._key(DesignLib.get_design(n))].get_image())):
		fails.append("an empty or black picture of a ship passes for a picture, or a good one does not")
	if not bare.is_empty():
		fails.append("no picture comes with the game for %s: run tools/part_pictures.sh" % ", ".join(bare))
	if _ship_list._mark != DesignLib.names().all(func(n): return DesignLib.is_preset(n)):
		fails.append("ship list: START HERE stands there although you have ships of your own, or is missing")
	var lr := _ship_list._box.get_global_rect()
	if _ship_list.rows.size() != DesignLib.names().size() or not get_viewport().get_visible_rect().encloses(lr) or lr.intersects(_load_pick.get_global_rect()):
		fails.append("ship list: %d of %d ships, box %s, button %s" % [_ship_list.rows.size(), DesignLib.names().size(), lr, _load_pick.get_global_rect()])
	if _ship_list.showing != design_name:
		fails.append("ship list opens on '%s', not on the ship in the builder" % _ship_list.showing)
	for n in _ship_list.rows:   # pointing at any ship of ours says its job and its weakness
		_ship_list.rows[n].mouse_entered.emit()
		if _ship_list._said.facts.size() > ShipList.FACT_ROWS:
			fails.append("ship list: the facts of %s run out of the card: %s" % [n, _ship_list._said.facts])
		var word: Label = _ship_list.rows[n].get_child(0)
		var called: Label = _ship_list.rows[n].get_child(1)
		if word.text != ShipList.row_word(n) or word.get_global_rect().intersects(called.get_global_rect()):
			fails.append("ship list: the row of %s hides its crew: '%s'" % [n, word.text])
		if DesignLib.is_preset(n) and called.get_theme_font("font").get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > called.size.x:
			fails.append("ship list: the name %s does not fit its row" % n)
		var told: String = ShipList.note_shown(str(DesignLib.get_design(n).note), _ship_list.card.size.x - 410.0)
		if _ship_list.showing != n or (DesignLib.is_preset(n) and n != "Outpost" and not ("Job:" in told and "Weakness:" in told)):
			fails.append("ship list: pointing at %s shows %s: '%s'" % [n, _ship_list.showing, told])
	var n_cells := cells.size()
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = Vector2(lr.get_center().x, lr.position.y - 12.0)   # beside it there may be no room
		ev.global_position = ev.position
		get_viewport().push_input(ev)
		await get_tree().process_frame
	if _ship_list.visible or cells.size() != n_cells or design_name != "Dart":
		fails.append("a click outside the ship list does more than close it")
	open_btn.pressed.emit()
	_ship_list.rows["Lancer"].pressed.emit()
	if design_name != "Lancer" or _ship_list.visible:
		fails.append("the ship list does not load what was picked")
	# Loaded ships are whole in view, also when their side view opens.
	for i in 6:
		await get_tree().process_frame
	for p in _owner:
		var at := _ed_origin() + Vector2(_view_xy(p)) * _ed_cs
		if p.y == layer and not Rect2(Vector2.ZERO, _ed.size).has_point(at):
			fails.append("a loaded ship is past the edge of the grid")
			break
	# START HERE: over a ship you start, not over a finished one; ticks stay.
	var had := bool(_cfg_get("first_steps_done", false))
	_cfg_set("first_steps_done", false)
	if _first_steps_left() != 0:
		fails.append("START HERE covers a finished ship")
	_new()
	_set_fs(false, 0)
	_set_fs(true, 0)
	if _first_steps_left() != 3 or int(_cfg_get("first_steps", 0)) != 1:
		fails.append("START HERE: %d steps left after picking a part, kept %s" % [_first_steps_left(), _cfg_get("first_steps", 0)])
	_cfg_set("first_steps", 0)
	_cfg_set("first_steps_done", had)
	# Loose parts: never flown, never printed, one word for each.
	var ld: Dictionary = DesignLib.get_design("Ranger").duplicate(true)
	var full: int = ld.cells.size()
	ld.cells.append(["laser", 20, 0, 0, "helm", "", 0, false])
	ld.cells.append(["hull", 20, 0, 2, "", "", 0, false])
	if DesignLib.loose_count(ld) != 2 or DesignLib.flying(ld).cells.size() != full or DesignLib.flying(DesignLib.get_design("Ranger")).cells.size() != full:
		fails.append("loose parts: %d counted, %d of %d fly" % [DesignLib.loose_count(ld), DesignLib.flying(ld).cells.size(), full])
	if DesignLib.loose_count(DesignLib.get_design("Outpost")) != 0:
		fails.append("a base loses its parts")
	var kinds: Array = DesignLib.check(ld).issues.map(func(it): return it.tag)
	if kinds.count("NOT ATTACHED") != 1 or "BOXED IN" in kinds:
		fails.append("a loose gun is told twice: %s" % [kinds])
	ld.cells[-1][7] = true
	if DesignLib.flying(ld).cells.size() != full + 2:
		fails.append("a design with planned parts loses its loose ones")
	# A mark's words stay whole at every edge of the map (vision 2026-12-23),
	# and a ship just loaded is fitted, also with a big part in the hand.
	_load("Ranger")
	_set_tool("medbay")
	cells[Vector3i(-9, 0, -6)] = ["medbay", "", "", 0, false]
	_rebuild_owner()
	_rebuild()
	for x in [30.0, 90.0, _ed.size.x - 30.0, _ed.size.x - 90.0]:
		for y in [60.0, _ed.size.y * 0.5]:
			_ed_pan += Vector2(x, y) - _cell_rect(Vector3i(-9, 0, -6)).get_center()
			_ed_dirty = true
			_ed.queue_redraw()
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var words: Rect2 = Marks.last_tags.get("NOT ATTACHED", Rect2())
			if words.size == Vector2.ZERO or not Rect2(Vector2.ZERO, _ed.size).encloses(words):
				fails.append("NOT ATTACHED with its mark at %s of %s stands at %s" % [Vector2(x, y), _ed.size, words])
	_load("Vanguard")
	for i in 6:
		await get_tree().process_frame
	for q: Vector3i in _owner:
		if not Rect2(Vector2.ZERO, _ed.size).encloses(_cell_rect(Vector3i(q.x, layer, q.z))):
			fails.append("a ship just loaded lies past the edge")
			break
	# Front and side view: named for what Q and E move, a way back.
	_load("Ranger")
	_set_view(1)
	await get_tree().process_frame
	await get_tree().process_frame
	if _deck_buttons.visible or not _deck_title.text.contains("FRONT VIEW") or _fit_btn.size.x < 50.0 or slice_z != _fullest(1):
		fails.append("front view: bar '%s', deck numbers %s, way back %s" % [_deck_title.text, _deck_buttons.visible, _fit_btn])
	_editor_input_click(_fit_btn.get_center())
	if view_axis != 0 or not _deck_buttons.visible:
		fails.append("BACK TO THE DECK PLAN does not go back")
	# The problems box names a thing once.
	var twice := {"tag": "BOXED IN", "kind": "x", "sev": DesignLib.STOP, "cells": []}
	_ask_fly([{"kind": "no_brain", "tag": "NO COCKPIT", "sev": DesignLib.STOP}])
	if not _fly_dlg.text.contains("NO COCKPIT: nobody can fly it"):
		fails.append("the question does not say what a ship without a cockpit cannot do: " + _fly_dlg.text)
	_ask_fly([twice, twice.duplicate()])
	if _fly_dlg.text.count("BOXED IN") != 1 or not _fly_dlg.text.contains("BOXED IN x2"):
		fails.append("the problems box repeats itself: " + _fly_dlg.text)
	_fly_dlg.visible = false
	_new()


## QA r16 (vision): Doors mode lights the walls that take a door, or says in
## one line why none does.
func _selftest_r16(fails: Array) -> void:
	_apply_design(DesignLib.get_design("Ranger"))
	_set_layer(0)
	door_mode = true
	var sm := _door_summary()
	if not (sm.contains("lit yellow") or sm.contains(" DECK")):
		fails.append("Doors on Ranger shows no lit wall and no other deck: %s" % sm)
	# QA r17: a lit wall is the whole edge, never a small dot.
	for k: Vector4i in _layout().spots:
		var lr := _door_lit_rect(k)
		var big := maxf(lr.size.x, lr.size.y)
		if big < _ed_cs * 0.8 or minf(lr.size.x, lr.size.y) < 4.0:
			fails.append("door spot lit as a %s px mark at cell size %.0f px: light the whole wall" % [lr.size, _ed_cs])
			break
	_new()
	sm = _door_summary()
	if not sm.begins_with("DOORS:") or _fit_status(sm) != sm:
		fails.append("Doors summary on the starter frame is not one line: %s" % sm)
	door_mode = false


func _selftest_swap(fails: Array) -> void:
	_apply_design(DesignLib.get_design("Ranger"))
	_set_layer(0)
	mirror = true
	mirror_fb = false
	var tools := ["laser", "laser_m", "hull", "armor", "reactor", "thruster", "thruster_s", "shield", "cargo", "medbay", "wedge"]
	var spots := {}
	for q in _owner:
		if q.y == 0 and not _auto.has(_owner[q]):
			spots[q] = true
	var groups_before := {}
	for a in cells:
		if not _auto.has(a):
			groups_before[a] = _swap_group(cells[a][0])
	var bad := 0
	for t in tools:
		if not Defs.MODULES.has(t):
			continue
		_set_tool(t)
		for q in spots:
			_snapshot()
			_place(q)
			for a in groups_before:
				if not cells.has(a) and groups_before[a] != _swap_group(t):
					if bad < 3:
						fails.append("a click with %s at %s took out %s at %s" % [t, q, groups_before[a], a])
					bad += 1
					break
			_do_undo()
	# THE SKIN NEVER BOXES IN: any system placed against the auto skin of
	# the starter frame or of three presets is never BOXED IN.
	var boxed := 0
	for dn in ["", "Ranger", "Sparrow", "Lancer"]:
		if dn == "":
			_new()
		else:
			_apply_design(DesignLib.get_design(dn))
		_set_layer(0)
		var skin: Array = _auto.keys().filter(func(q): return q.y == 0 and cells[q][0] == "armor")
		for t in ["laser", "thruster_s", "cargo", "medbay", "shield"]:
			if not Defs.MODULES.has(t) and t != "cargo":
				continue
			_set_tool(t)
			var tries := 0
			for q in skin:
				if tries >= 6:
					break
				var out: Vector3i = q
				for dv in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
					if not _owner.has(q + dv):
						out = q + dv
				if out == q:
					continue
				var sz := DesignLib.footprint(t, rot)
				if _why_not(out, sz, facing if _faces(t) else "") != "" or not _joins(out, sz):
					continue
				tries += 1
				_hover = out
				var warned := _boxed_after(out, sz, facing if _faces(t) else "") != ""
				_snapshot()
				_place(out)
				var ck := DesignLib.check(_design())
				# Only auto skin opens by itself; a preset's own drawn armour
				# keeps BOXED IN, but then it must come with its Fix.
				for it in ck.issues:
					# Never a surprise: if it ends up BOXED IN, the card said
					# so before the click (or it comes with its Fix).
					if it.kind == "sealed" and not warned and (dn == "" or it.fix.is_empty()):
						if boxed < 3:
							var nb := []
							for dv in _FLAT4:
								nb.append("%s:%s%s" % [out + dv, cells[_owner[out + dv]][0] if _owner.has(out + dv) else "-", "(auto)" if _owner.has(out + dv) and _auto.has(_owner[out + dv]) else ""])
							fails.append("%s against the skin of %s at %s came out BOXED IN%s: %s | auto_skin %s, nb %s" % [t, dn if dn != "" else "the new frame", out, "" if it.fix.is_empty() else " (has Fix)", it.text, auto_skin, nb])
						boxed += 1
						break
				_do_undo()
	# A same-kind click swaps, and undo restores the old part exactly.
	var gun := Vector3i.ZERO
	var found := false
	for a in cells:
		if a.y == 0 and cells[a][0] == "laser" and not _auto.has(a):
			gun = a
			found = true
			break
	if found:
		var was: Array = cells[gun].duplicate()
		_set_tool("laser_m")
		_snapshot()
		_place(gun)
		if not cells.has(gun) or cells[gun][0] != "laser_m":
			if _fits(gun, DesignLib.footprint("laser_m", rot)):
				fails.append("same-kind click did not swap laser for laser_m at %s" % gun)
		_do_undo()
		if not cells.has(gun) or cells[gun] != was:
			fails.append("undo did not restore the swapped laser exactly")
	mirror = true


## 3D building: the side view switches decks with a real click, and the
## 3D build mode places a part on the deck slice where the mouse points.
func _selftest_decks(fails: Array) -> void:
	_new()
	_set_layer(0)
	await get_tree().process_frame
	await get_tree().process_frame
	# One-deck ship: the side view is a folded header; a click opens it.
	if not _side_folded() or absf(_side.size.y - SIDE_FOLD_H) > 1.0:
		fails.append("side view not folded for a one-deck ship (h %.0f)" % _side.size.y)
	var ev0 := InputEventMouseButton.new()
	ev0.button_index = MOUSE_BUTTON_LEFT
	ev0.pressed = true
	ev0.position = Vector2(120, 15)
	_side_input(ev0)
	await get_tree().process_frame
	if _side_folded():
		fails.append("a click on the folded side view did not open it")
	var g := _side_geom()
	var row_y: float = g.top + (g.hi - 1) * _side_row + _side_row * 0.5
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(120, g.top + (g.hi - 1) * _side_row + _side_row * 0.5) if g.hi >= 1 else Vector2(120, row_y)
	_side_input(ev)
	if layer != 1:
		fails.append("side view click did not switch to deck 1 (now %d)" % layer)
	_set_layer(0)
	_b3_box.button_pressed = true
	_set_tool("hull")
	_cam_yaw = 0.0
	_cam_pitch = 1.4
	_place_camera(true)
	for i in 4:
		await get_tree().process_frame
	var target := Vector3i(3, 0, 0)
	var at := _camera.unproject_position(Vector3(target))
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		_build3d_input(e)
	if not cells.has(target) or cells[target][0] != "hull":
		fails.append("3D build click did not place hull at %s (hover %s)" % [target, _hover])
	# Attach: click the top face of the helm, the part lands on deck +1.
	_attach_box.button_pressed = true
	_set_tool("armor")
	_cam_yaw = 0.3
	_cam_pitch = 1.2
	_place_camera(true)
	for i in 3:
		await get_tree().process_frame
	var top := _camera.unproject_position(Vector3(0, 0.5, -1))
	for pressed in [true, false]:
		var e2 := InputEventMouseButton.new()
		e2.button_index = MOUSE_BUTTON_LEFT
		e2.pressed = pressed
		e2.position = top
		_build3d_input(e2)
	if not cells.has(Vector3i(0, 1, -1)):
		fails.append("3D attach did not put a part on top of the helm (hover %s hit %s)" % [_hover, _hover_hit])
	_attach_box.button_pressed = false
	_b3_box.button_pressed = false
	await get_tree().process_frame
	# Storage: a dragged 2 x 3 rectangle is one storage room; a lone cell warns.
	_set_layer(0)
	_set_tool("cargo")
	_snapshot()
	_fill_rect(Vector3i(4, 0, 0), Vector3i(5, 0, 2), true)
	var zs := DesignLib.storage_zones(_design().cells)
	var big := zs.filter(func(g): return g.size() == 6)
	if big.size() != 1 or not DesignLib.zone_ok(_design().cells, big[0]):
		fails.append("dragged storage is not one 6-cell room: %s" % [zs.map(func(g): return g.size())])
	_paint_at(Vector3i(-6, 0, 3), true)
	var small := false
	for w in DesignLib.check(_design()).warnings:
		small = small or "storage room needs" in w
	if not small:
		fails.append("no warning for a storage under 2 x 2")
	# Front sheet: a click on deck +1 above the reactor row places there.
	_set_view(1)
	await get_tree().process_frame
	var up := Vector3i(2, 1, 0)
	var sp := _ed_screen(up)
	_click(sp, MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	if not cells.has(up):
		fails.append("front sheet click did not place at %s (hover %s, why %s, tool %s, last %s, status %s, owner %s)" % [up, _hover, _why_not(up, DesignLib.footprint(tool, rot), ""), tool, _last_painted, _status.text, _owner.get(up)])
	_set_view(2)
	await get_tree().process_frame
	var side := Vector3i(0, -1, 3)
	_click(_ed_screen(side), MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	if not cells.has(side):
		fails.append("side sheet click did not place at %s (hover %s)" % [side, _hover])
	_set_view(0)
	await get_tree().process_frame


## Doors (Doorways): auto doors join a new ship's rooms, the door tool
## removes and builds them with real clicks, and they survive save, code and
## a live ship.
## The reach drawn for a drone bay is where a real drone finds a way, on
## whole ships and with the doors of a room taken out.
func _place_test_wall(at: Array) -> void:
	_set_tool("hull")
	for q in at:
		_place(q)


## How deep a ram breaks from the bow: a small ship's cockpit is in reach, one
## behind three rooms is not, and the check only speaks once a ram can be built.
func _selftest_ram_reach(fails: Array) -> void:
	for row in [["Ranger", true], ["Redoubt", false], ["Hive", false]]:
		var d := DesignLib.get_design(row[0])
		var occ := {}
		for i in d.cells.size():
			for q in DesignLib.covered(d.cells[i]):
				occ[q] = i
		var hit: Array = d.cells.filter(func(c): return Defs.family(c[0]) in ["helm", "bridge", "reactor"] and DesignLib.ram_reaches(occ, c))
		if hit.is_empty() == row[1]:
			fails.append("ram reach: %s, in reach %s" % [row[0], hit.map(func(c): return c[0])])
		var said: bool = DesignLib.check(d).issues.any(func(it): return it.kind == "ram_reach")
		if said != (row[1] and DesignLib.bow_breakers()):
			fails.append("ram reach: the check on %s says %s" % [row[0], said])


## The bays whose drone flies outside: a way out in the builder is the way out
## in play, the skin leaves it open, NO WAY OUT stands exactly without one, and
## its Fix opens hand-laid armour.
func _selftest_out_drones(fails: Array) -> void:
	var tags := func() -> Array: return DesignLib.check(_design()).issues.filter(func(it): return it.kind == "no_way_out")
	var live := func(want: bool, where: String) -> void:
		var ship = load("res://scripts/combat/combat_ship.gd").new()
		ship.setup({"id": 95, "team": 0, "design": "x", "design_data": _design(), "pos": Vector3.ZERO})
		var i: int = ship.types.find("drones_guard")
		var g := OutDrones.way_out(ship, i)
		if g.is_empty() == want or tags.call().is_empty() != want:
			fails.append("out drones, %s: a way out in play %s, faults %d, wanted %s" % [where, not g.is_empty(), tags.call().size(), want])
		if str(BayDrones.use(ship, i, 1).get("text", "")).contains("NO WAY OUT") == want:
			fails.append("out drones, %s: at the bay it says '%s'" % [where, BayDrones.use(ship, i, 1).get("text", "")])
		ship.free()
	_new()
	mirror = false
	mirror_fb = false
	auto_skin = true
	_set_layer(0)
	for x in range(-3, 4):
		for z in range(1, 8):
			if not _owner.has(Vector3i(x, 0, z)) or _auto.has(_owner[Vector3i(x, 0, z)]):
				_do_op({"op": "place", "at": Vector3i(x, 0, z), "e": ["hull", "", "", 0, false]})
	# At the rim: open to the outside, the skin leaves the lane free.
	var rim := Vector3i(4, 0, 3)
	_do_op({"op": "place", "at": rim, "e": ["drones_guard", "", "", 0, false]})
	_reskin()
	var g := _gate_at(rim)
	if g.is_empty() or g.dir != Vector3i(1, 0, 0) or g.from.size() != 2 or DroneGate.lane(g).any(func(q): return _owner.has(q)):
		fails.append("out drones: the skin closed a bay at the rim (%s)" % [g])
	if not _owner.has(rim + Vector3i(0, 0, -1)):
		fails.append("out drones: the skin left the bay's other sides bare too")
	live.call(true, "at the rim")
	# Hand-laid armour round it: a fault whose Fix opens it.
	auto_skin = false
	for q in [Vector3i(6, 0, 2), Vector3i(6, 0, 3), Vector3i(6, 0, 4), Vector3i(6, 0, 5), Vector3i(4, 0, 2), Vector3i(5, 0, 2), Vector3i(4, 0, 5), Vector3i(5, 0, 5)]:
		if _owner.has(q):
			_do_op({"op": "remove", "at": _owner[q]})
		_do_op({"op": "place", "at": q, "e": ["armor", "", "", 0, false]})
	live.call(false, "behind armour")
	_refresh_info_now()
	var n := -1
	for i in _issues.size():
		if _issues[i].kind == "no_way_out":
			n = i
	if n < 0 or not _issues[n].fix.has("clear"):
		fails.append("out drones: no Fix for armour in the way")
	else:
		_fix_issue(n)
		live.call(true, "after the Fix")
		# Walled in later by another part: at once, and the armour Fix is gone.
		var front := DroneGate.lane(_gate_at(rim), 1)
		_place_test_wall(front)
		live.call(false, "walled in later")
		for q in front:
			_do_op({"op": "remove", "at": q})
		live.call(true, "opened again")
		# And by the mirror copy of a part placed on the other side.
		mirror = true
		_place_test_wall(front.map(func(q): return Vector3i(-q.x, q.y, q.z)))
		mirror = false
		if not front.all(func(q): return _owner.has(q)):
			fails.append("out drones: no mirror copy, the test proves nothing")
		live.call(false, "walled in by the mirror copy")
	# In the middle of the ship: a fault nothing small can mend.
	_do_op({"op": "remove", "at": rim})
	for q in [Vector3i(0, 0, 3), Vector3i(1, 0, 3), Vector3i(0, 0, 4), Vector3i(1, 0, 4)]:
		_do_op({"op": "remove", "at": q})
	_do_op({"op": "place", "at": Vector3i(0, 0, 3), "e": ["drones_guard", "", "", 0, false]})
	live.call(false, "amidships")
	if not tags.call().is_empty() and not tags.call()[0].fix.is_empty():
		fails.append("out drones: a Fix that can't help amidships")
	# Before the click: the same answer, also where the mirror copy takes over.
	_do_op({"op": "remove", "at": Vector3i(0, 0, 3)})
	mirror = true
	_set_tool("drones_guard")
	for at in [Vector3i(0, 0, 3), Vector3i(-1, 0, 3)]:
		_bx_key = ""
		_boxed_after(at, DesignLib.footprint(tool, rot), "")
		if _bx_gate == null or not _bx_gate.is_empty():
			fails.append("out drones: held over %s amidships it finds a way out: %s" % [at, _bx_gate])
	mirror = false
	if RangeLine.reach("drones_fight") != OutDrones.REACH or RangeLine.reach("drones_guard") != Defs.MODULES.drones_guard.pd_range or RangeLine.reach("drones") != 0.0:
		fails.append("out drones: the range line shows another reach than they have")
	auto_skin = true


func _selftest_drones(fails: Array) -> void:
	var shut := 0
	for n in ["Vanguard", "Reclaimer", "Lighthouse"]:
		var d: Dictionary = DesignLib.get_design(n).duplicate(true)
		var bay := -1
		for i in d.cells.size():   # a medbay is as big as a bay
			if d.cells[i][0] == "medbay" and bay < 0:
				bay = i
				d.cells[i][0] = "drones"
		if bay < 0:
			fails.append("drones: %s has no room for the test bay" % n)
			continue
		var all: Array = Doorways.of_design(d)
		for cut in [false, true]:
			var ways := all.duplicate()
			if cut:   # the first room with doors that is not the bay
				var room := -1
				for i in d.cells.size():
					var own := DesignLib.covered(d.cells[i])
					if i != bay and Defs.family(d.cells[i][0]) in ["reactor", "shield"] and all.any(func(k): return Doorways.cells_of(k).any(func(c): return c in own)):
						room = i
						break
				var gone := DesignLib.covered(d.cells[room]) if room >= 0 else []
				ways = all.filter(func(k): return not Doorways.cells_of(k).any(func(c): return c in gone))
			d["doors"] = Doorways.to_list(ways)
			var ship = load("res://scripts/combat/combat_ship.gd").new()
			ship.setup({"id": 96, "team": 0, "design": n, "design_data": d, "pos": Vector3.ZERO})
			var r := DroneReach.of(d.cells, ways, DesignLib.covered(d.cells[bay]))
			shut += r.rooms.size()
			var from: Vector3 = ShipInterior.tile_center(ShipInterior.nearest_walkable(ship, ship.cells[bay]))
			var been := {}   # one search over the whole ship, noting every tile
			BayDrones.way(ship, from, func(_p, t):
				been[t] = true
				return false)
			for i in ship.types.size():
				if not ship.cells_of(i).any(func(c): return ShipInterior.walkable(ship, c)):
					continue
				var goes: bool = ship.cells_of(i).any(func(c): return been.has(c))
				if goes == (i in r.rooms):
					fails.append("drones: %s%s: %s at %s, drawn %s, a real drone %s" % [n, " cut" if cut else "", ship.types[i], ship.cells[i], "out of reach" if goes else "in reach", "gets there" if goes else "does not"])
			ship.free()
	if shut < 2:
		fails.append("drones: taking out doors cut no room off, the test proves nothing")


func _selftest_doors(fails: Array) -> void:
	_new()
	_set_layer(0)
	_place_camera(true)
	await get_tree().process_frame
	var k := Doorways.key(Vector3i(0, 0, -1), Vector3i(0, 0, 0))
	if not doors.has(k):
		fails.append("auto doors did not join the helm and the reactor")
	_door_box.button_pressed = true
	var edge := (_ed_screen(Vector3i(0, 0, -1)) + _ed_screen(Vector3i(0, 0, 0))) * 0.5
	_click(edge, MOUSE_BUTTON_RIGHT)
	await get_tree().process_frame
	if doors.has(k):
		fails.append("right click in door mode did not remove the door (hover %s)" % [_hover_door])
	var warned := false
	for it in DesignLib.check(_design()).issues:
		warned = warned or it.kind == "no_door"
	if not warned:
		fails.append("no warning for a room nobody can reach")
	_click(edge, MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	if not doors.has(k):
		fails.append("left click in door mode did not build the door")
	_door_box.button_pressed = false
	var d := _design()
	if not d.doors.has([k.x, k.y, k.z, k.w]):
		fails.append("design does not list its doors")
	var back := DesignLib.from_code(DesignLib.to_code(d))
	if not Doorways.of_design(back).has(k):
		fails.append("doors lost in the share code")
	if DesignLib.stats(d).doors < 1:
		fails.append("stats do not count doors")
	var live = load("res://scripts/combat/combat_ship.gd").new()
	live.setup({"id": 96, "team": 0, "design": d.name, "design_data": d, "pos": Vector3.ZERO})
	if not live.door_set.has(k):
		fails.append("a live ship did not get the design's doors")
	live.free()
	await _selftest_checks(fails)
	print("BUILDER CHECKS %s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)


## Check marks: a new ship lacks a hatch (blocking, with a spot), Fix adds
## it where crew can reach; doors taken away mark the cut-off rooms and Fix
## brings them back; every preset is free of blocking problems.
func _selftest_checks(fails: Array) -> void:
	_new()
	_refresh_info_now()
	# The cold-open frame: symmetric, with its hatch, nothing to fix.
	if _issues.any(func(it): return it.sev == DesignLib.STOP):
		fails.append("a new ship opens with a fault: %s" % [_issues.map(func(it): return it.kind)])
	for a in cells:
		if not _auto.has(a) and a.x != 0:
			fails.append("a new ship is not on the mirror line: %s at %s" % [cells[a][0], a])
	# Take the hatch away: NO HATCH with a Fix.
	for a in cells.keys():
		if cells[a][0] == "hatch":
			cells.erase(a)
	_rebuild_owner()
	_reskin()
	_rebuild()
	_refresh_info_now()
	var hi := _issues.map(func(it): return it.kind).find("no_hatch")
	if hi < 0 or _issues[hi].fix.is_empty():
		fails.append("a new ship shows no 'no hatch' mark with a fix: %s" % [_issues.map(func(it): return it.kind)])
	else:
		_fix_issue(hi)
		await get_tree().process_frame
		var kinds: Array = _issues.map(func(it): return it.kind)
		if "no_hatch" in kinds or "no_door" in kinds or not cells.values().any(func(e): return e[0] == "hatch"):
			fails.append("hatch fix did not leave a reachable hatch: %s" % [kinds])
	auto_doors = false
	doors.clear()
	_rebuild()
	_refresh_info_now()
	var di := _issues.map(func(it): return it.kind).find("no_door")
	if di < 0 or _issues[di].cells.is_empty() or not _issues[di].fix.has("doors"):
		fails.append("doors gone but no located 'no door' mark with a fix")
	else:
		_goto_issue(di)
		if _focus_issue != di:
			fails.append("clicking a problem did not focus it")
		_fix_issue(di)
		await get_tree().process_frame
		if _issues.any(func(it): return it.kind in ["no_door", "sealed"]):
			fails.append("door fix left rooms nobody can reach")
	auto_doors = true
	for n in DesignLib.names():
		for it in DesignLib.check(DesignLib.get_design(n)).issues:
			if it.kind in ["no_hatch", "no_door", "sealed", "loose", "no_brain"]:
				fails.append("preset %s: %s" % [n, it.text])


func _click(pos: Vector2, button: MouseButton) -> void:
	var m := InputEventMouseMotion.new()
	m.position = pos
	m.global_position = pos
	get_viewport().push_input(m)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = pressed
		e.position = pos
		e.global_position = pos
		get_viewport().push_input(e)


# --- Ship check marks (what is missing and where) ----------------------------------

## Floor plan + routes for the inside view, cached until the parts or the
## doors change (it used to run every frame).
func _built() -> Array:
	return _layout().list.filter(func(e): return not e[7])


func _analysis() -> Dictionary:
	var k := "%d|%d" % [_rev, doors.hash()]
	if k != _ana_key:
		_ana_key = k
		_ana = BuilderInterior.analyse(_built(), doors)
	return _ana


## The badge as a small picture. The kind never rests on colour alone (G is
## deutan/protan): STOP = a filled triangle, ADVICE = an outline (Marks).
func _shape_texture(stop: bool) -> Texture2D:
	var key := "stop" if stop else "advice"
	if _shape_tex.has(key):
		return _shape_tex[key]
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var poly := Marks.shape_points(Vector2(n, n) * 0.5, n * 0.37)
	var inner := Marks.shape_points(Vector2(n, n) * 0.5, n * 0.17)
	var col := BAD_COLOR if stop else WARN
	for y in n:
		for x in n:
			var at := Vector2(x + 0.5, y + 0.5)
			if Geometry2D.is_point_in_polygon(at, poly) and (stop or not Geometry2D.is_point_in_polygon(at, inner)):
				img.set_pixel(x, y, col)
	if stop:   # a white "!"
		for y in range(int(n * 0.36), int(n * 0.6)):
			for x in range(int(n * 0.44), int(n * 0.56)):
				img.set_pixel(x, y, Color.WHITE)
		for y in range(int(n * 0.66), int(n * 0.76)):
			for x in range(int(n * 0.44), int(n * 0.56)):
				img.set_pixel(x, y, Color.WHITE)
	_shape_tex[key] = ImageTexture.create_from_image(img)
	return _shape_tex[key]


## Every problem on the deck you edit: the cells darkened and hatched (must
## fix) or outlined (advice), a numbered badge in the shape of its kind and
## two words saying what it is. The suggested hatch spot is a dashed hatch.
## FRONT again on a dark plate, over gun lines and marks, so nothing crosses it.
func _draw_front_plate() -> void:
	var o := _ed_origin()
	var font := ThemeDB.fallback_font
	var ft := _front_top()
	_ed.draw_rect(Rect2(o.x - 26.0, ft + 1.0, 52.0, 17.0), Color(0.03, 0.05, 0.08, 0.85))
	_ed.draw_string(font, Vector2(o.x - 30, ft + 14.0), "FRONT", HORIZONTAL_ALIGNMENT_CENTER, 60, 13, Color(0.95, 0.9, 0.5, 0.85))


## Top of the FRONT label: the grid's top edge, or just under START HERE
## while it shows (vision 2026-12-19: a first-timer needs FRONT most then).
func _front_top() -> float:
	if _first_steps_left() > 0 and _first_steps_bottom > 0.0 and not (_guide and _guide.active()):
		return _first_steps_bottom + 4.0
	return 8.0


## THE EDGE OFFER (vision 2026-12-19): the grid never moves by itself while
## you build; when the ship runs past the view, a plate offers the fit.
var _fit_btn := Rect2()


func _draw_fit_offer(ed: Control, font: Font) -> void:
	_fit_btn = Rect2()
	if _owner.is_empty() or (_guide and _guide.active()):
		return
	var box := Rect2()
	for q: Vector3i in _owner:
		var r := _cell_rect(Vector3i(q.x, layer, q.z))
		box = r if box.size == Vector2.ZERO else box.merge(r)
	var view := Rect2(0, 0, ed.size.x, ed.size.y - 66.0)
	if view.size.y <= 0.0 or view.encloses(box):
		return
	var txt := "SHIP PAST THE EDGE     click or HOME: fit the view"
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 20.0
	var y := maxf(8.0, _first_steps_bottom + 6.0) if _first_steps_left() > 0 else 8.0
	_fit_btn = Rect2(8.0, y, w, 24.0)
	ed.draw_rect(_fit_btn, Color(0.03, 0.05, 0.08, 0.94))
	ed.draw_rect(_fit_btn, Color(0.55, 0.75, 1.0, 0.9), false, 1.5)
	ed.draw_string(font, _fit_btn.position + Vector2(10, 17), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.8, 0.9, 1.0))


## Where the FRONT label and its arrow sit on the grid.
func _front_rect() -> Rect2:
	var o := _ed_origin()
	return Rect2(o.x - 30.0, _front_top(), 60.0, 32.0)


## The room and door symbols on the deck being edited: tags keep off them.
func _symbol_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for a in cells:
		var e: Array = cells[a]
		var fam := Defs.family(e[0])
		if fam in ["hull", "armor"]:
			continue
		var sz := DesignLib.footprint(e[0], e[3])
		if layer >= a.y and layer < a.y + sz.y:
			# The room symbol is the middle of the room (BuilderInterior):
			# tags may still run along a room's edge.
			var r := _cell_rect(Vector3i(a.x, layer, a.z), sz)
			var side := minf(r.size.x, r.size.y) * 0.55
			out.append(Rect2(r.get_center() - Vector2(side, side) * 0.5, Vector2(side, side)))
	for k: Vector4i in doors:
		if Doorways.is_deck_hatch(k):
			continue
		var ab := Doorways.cells_of(k)
		if ab[0].y != layer:
			continue
		var c := (_cell_rect(ab[0]).get_center() + _cell_rect(ab[1]).get_center()) * 0.5
		out.append(Rect2(c - Vector2(_ed_cs, _ed_cs) * 0.3, Vector2(_ed_cs, _ed_cs) * 0.6))
	return out


## Where a Fix will put storage: filled and outlined as a part in your hand.
func _draw_room_to_be(room: Array) -> void:
	for q: Vector3i in room:
		if q.y != layer:
			continue
		var r := _cell_rect(q)
		_ed.draw_rect(r, Color(WARN, 0.3))
		var ic: Texture2D = _icons.get("cargo")
		if ic:
			_ed.draw_texture_rect(ic, _icon_rect(r), false, Color(1, 1, 1, 0.8))
		for side in [[Vector3i.FORWARD, r.position, r.position + Vector2(r.size.x, 0)], [Vector3i.BACK, r.position + Vector2(0, r.size.y), r.end],
				[Vector3i.LEFT, r.position, r.position + Vector2(0, r.size.y)], [Vector3i.RIGHT, r.position + Vector2(r.size.x, 0), r.end]]:
			if not q + side[0] in room:
				_ed.draw_line(side[1], side[2], WARN, 3.0)


func _draw_issues() -> void:
	_badge_hits.clear()
	var cs := _ed_cs
	var homes: Array[Vector2] = []    # where each badge belongs
	var marks := []
	var mid_x := _cell_rect(Vector3i(0, layer, 0)).get_center().x
	for i in _issues.size():
		var it: Dictionary = _issues[i]
		if _mark_folded(i):
			continue
		var on: Array = it.cells.filter(func(q): return q is Vector3i and q.y == layer)
		var focus: bool = i == _focus_issue and _focus_t > 0.0
		var stop: bool = it.sev == DesignLib.STOP
		var col: Color = BAD_COLOR if stop else WARN
		if it.fix.has("doors"):
			for k in it.fix.doors:
				if Doorways.cells_of(k).any(func(q): return q.y == layer):
					var pulse := (0.55 + 0.45 * sin(Time.get_ticks_msec() * 0.008)) if focus or _guide != null and _guide.active() else 1.0
					_draw_door_mark(k, Color(OK_COLOR, pulse), true)
		if it.fix.has("storage") and (not stop or _tips_open > 0 or focus):
			_draw_room_to_be(it.fix.storage)
		if on.is_empty():
			continue
		# A lesson that points at a place is the only one that does: a second
		# "put it here" (NO THRUSTERS, NO HATCH) waits in the list.
		if _guide != null and _guide.active() and _guide.points() and on.all(func(q): return not _owner.has(q) or _auto.has(_owner[q])):
			continue
		var set := {}
		for q in on:
			set[q] = true
		var box := Rect2()
		for q: Vector3i in on:
			var r := _cell_rect(q)
			box = r if box.size == Vector2.ZERO else box.merge(r)
			if it.kind == "no_hatch":
				var ic: Texture2D = _icons.get("hatch")
				if ic:
					_ed.draw_texture_rect(ic, _icon_rect(r), false, Color(1, 1, 1, 0.55))
			elif stop:
				_ed.draw_rect(r, Color(0, 0, 0, 0.5))
				_crosses(r, Color(col, 0.9))
			else:
				_ed.draw_rect(r, Color(col, 0.12))
			# Outline only where the marked area ends: one shape per problem.
			for side in [[Vector3i(0, 0, -1), r.position, r.position + Vector2(r.size.x, 0)], [Vector3i(0, 0, 1), r.position + Vector2(0, r.size.y), r.end],
					[Vector3i(-1, 0, 0), r.position, r.position + Vector2(0, r.size.y)], [Vector3i(1, 0, 0), r.position + Vector2(r.size.x, 0), r.end]]:
				if set.has(q + side[0]):
					continue
				if stop and it.kind != "no_hatch":
					_ed.draw_line(side[1], side[2], col, 2.5)
				else:
					_ed.draw_dashed_line(side[1], side[2], col, 2.0, 5.0)
		if focus:
			var g := 4.0 + 6.0 * (0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012))
			_ed.draw_rect(box.grow(g), Color.WHITE, false, 2.5)
		# One badge per separate patch of marked cells, at its top-left cell.
		var br := clampf(cs * 0.32, 8.0, 13.0)
		var seen := {}
		var labelled := false   # the tag once per problem, a badge per patch
		for q0: Vector3i in on:
			if seen.has(q0):
				continue
			var top := q0
			var bottom := q0
			var todo := [q0]
			seen[q0] = true
			while not todo.is_empty():
				var t: Vector3i = todo.pop_back()
				if t.z < top.z or (t.z == top.z and t.x < top.x):
					top = t
				if t.z > bottom.z or (t.z == bottom.z and t.x < bottom.x):
					bottom = t
				for dv in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
					if set.has(t + dv) and not seen.has(t + dv):
						seen[t + dv] = true
						todo.append(t + dv)
			var bc := _cell_rect(top).position + Vector2(br * 0.3, br * 0.3)
			# Under the Build School card: badge and tag go below the patch.
			if bc.y - br < _hover_y() + 2.0:
				var rb := _cell_rect(bottom)
				bc = Vector2(rb.position.x + br * 0.3, rb.end.y + br + 3.0)
			homes.append(bc)
			marks.append({"stop": stop, "i": i, "br": br, "tag": it.tag if cs >= 12.0 and not labelled else "", "col": col.lightened(0.25)})
			labelled = true
	var ship: Array[Rect2] = []
	var hull: Array[Rect2] = []
	for q: Vector3i in _owner:
		if q.y == layer:
			ship.append(_cell_rect(q))
			hull.append(_cell_rect(q).grow(-1.0))
	# Tags keep off the key legend, the FRONT label and room/door symbols.
	var keep_off: Array[Rect2] = [Rect2(0, _ed.size.y - 66.0, _ed.size.x, 66.0), _front_rect()]
	keep_off.append_array(_symbol_rects())
	keep_off.append_array(array_view.plate_rects())
	var step := str(_guide._text.text) if _guide != null and _guide.active() else ""
	_badge_hits = Marks.draw(_ed, homes, marks, _hover_y() + 2.0, ship, cs * 4.0, hull, keep_off, mid_x, _ed_cs, step)


## First steps: a small card over the grid that says what to do first,
## for anyone who skipped Build School, until they have placed a few parts.
const FIRST_STEPS_PLACES := 3
var _placed_by_hand := 0
var _fs_fresh := false             # the ship on the grid was started here, not loaded
var _first_steps_bottom := 0.0


func _cfg_get(k: String, def):
	var cf := ConfigFile.new()
	cf.load(BuildGuide.SEEN_FILE)
	return cf.get_value("builder", k, def)


func _exit_tree() -> void:
	var dev := Array(OS.get_cmdline_user_args()).any(func(x): return x.begins_with("--shot") or x.begins_with("--builder-selftest") or x.ends_with("-autoplay"))
	if not dev and Defs.MODULES.has(tool):
		_cfg_set("last_tool", tool)


func _cfg_set(k: String, v) -> void:
	_cfg_cache[k] = v
	var cf := ConfigFile.new()
	cf.load(BuildGuide.SEEN_FILE)
	cf.set_value("builder", k, v)
	cf.save(BuildGuide.SEEN_FILE)


## Another ship on the plan ends the lesson: its marks and its yellow frame meant
## the ship that is gone (cold run of 29 Dec).
func _leave_lesson() -> bool:
	if _guide == null or not _guide.active():
		return false
	_guide.stop()
	_refit_after_layout.call_deferred()   # its card is gone: the plan is higher now
	return true


## START HERE has done its work once you build on without it: a fourth part or
## a saved ship (vision, 29 Dec).
var _fs_moved := false

func _first_steps_left() -> int:
	if _fs_moved or _placed_by_hand >= 4 or _home != "":
		_fs_moved = _fs_fresh
		return 0
	if layer != 0:   # Q and E are pressed by accident: back on the crew deck it is there again
		return 0
	# Only over a ship you are starting, never over a finished one.
	if in_match or bool(_cfg_get_cached("first_steps_done")) or not _fs_fresh or (_guide and _guide.active()) or door_mode or view_axis != 0:
		return 0
	return 4 - _fs_step()


## START HERE: the first step not ticked yet (4 = all ticked). Picked a part,
## placed one by hand, nothing must be fixed, flown: only the flight takes the
## card away (vision 24 Dec).
func _fs_step() -> int:
	if bool(_cfg_get_cached("first_steps_done")):
		return 4
	if not _fs_picked:
		return 0
	if _placed_by_hand < 1:
		return 1
	if _issues.any(func(x): return x.sev == DesignLib.STOP):
		return 2
	return 3


## Steps stay ticked over a visit to the menu.
func _set_fs(got_part: bool, placed: int) -> void:
	if got_part == _fs_picked and placed == _placed_by_hand:
		return
	_fs_picked = got_part
	_placed_by_hand = placed
	if placed < 2 and not bool(_cfg_get_cached("first_steps_done")):
		_cfg_set("first_steps", placed + 1 if got_part else 0)


func _fs_finish() -> void:
	_cfg_set("first_steps_done", true)
	# Shared first-time store (tutorial thread's FirstTime), loaded by path.
	if ResourceLoader.exists("res://scripts/ui/first_time.gd"):
		load("res://scripts/ui/first_time.gd").mark("build")


## Drawn at the top of the grid while Build School is not running.
func _draw_first_steps(ed: Control, font: Font) -> float:
	if _first_steps_left() <= 0:
		return 0.0
	var lines := [
		["1", "Pick a part on the left."],
		["2", "Click the grid to place it. Right-click removes it."],
		["3", "Mend what has a filled triangle in CHECKS (right). An outlined one is only advice."],
		["4", "Press TEST\u00a0FLIGHT (bottom right)."],
	]
	var at := _fs_step()
	if at == 3:   # the rest is done: one line, the grid is yours again
		lines = lines.slice(3)
	var w := minf(520.0, ed.size.x - 40.0)
	# A long step wraps to a second line rather than being cut.
	var lh: Array[float] = []
	var h := 30.0
	for l in lines:
		var n := ceilf(font.get_multiline_string_size(l[1], HORIZONTAL_ALIGNMENT_LEFT, w - 44.0, 13).y / font.get_height(13) - 0.01)
		lh.append(maxf(1.0, n) * 17.0 + 3.0)
		h += lh[-1]
	var r := Rect2((ed.size.x - w) * 0.5, 8.0, w, h)
	ed.draw_rect(r, Color(0.035, 0.05, 0.085, 0.94))
	ed.draw_rect(r, Color("f0e442"), false, 2.0)
	ed.draw_string(font, r.position + Vector2(10, 18), "START HERE", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("f0e442"))
	ed.draw_string(font, r.position + Vector2(100, 18), "or press Learn (top) for a guided first ship", HORIZONTAL_ALIGNMENT_LEFT, w - 110.0, 12, Color(0.7, 0.78, 0.9))
	# Close: the card stays closed (Learn brings help back).
	_fs_close = Rect2(r.end.x - 26.0, r.position.y + 4.0, 20.0, 18.0)
	ed.draw_string(font, _fs_close.position + Vector2(5, 14), "X", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.7, 0.78, 0.9))
	var y := r.position.y + 38.0
	for i in lines.size():
		if i > 0:
			y += lh[i - 1]
		var c := Vector2(r.position.x + 18.0, y - 5.0)
		var done := i < at and lines.size() > 1
		if done:
			# Ticked: a check mark in a hollow ring, the line dimmed.
			ed.draw_arc(c, 8.0, 0.0, TAU, 20, OK_COLOR, 2.0)
			ed.draw_polyline(PackedVector2Array([c + Vector2(-4, 0), c + Vector2(-1, 3), c + Vector2(4, -3)]), OK_COLOR, 2.0)
		else:
			ed.draw_circle(c, 8.0, Color("f0e442"))
			ed.draw_string(font, Vector2(r.position.x + 14.0, y), lines[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.BLACK)
		ed.draw_multiline_string(font, Vector2(r.position.x + 34.0, y), lines[i][1], HORIZONTAL_ALIGNMENT_LEFT, w - 44.0, 13, -1, Color(0.6, 0.66, 0.75) if done else Color(0.9, 0.93, 0.98))
	return r.end.y


## The number a mark and its line in CHECKS share.
func _issue_number(i: int) -> int:
	return i + 1


## The grid marks what is orange, and of the tips only the one you point at in
## the list or just clicked: nine at once hid the ship (vision, 24 Dec).
func _mark_folded(i: int) -> bool:
	return _issues[i].sev != DesignLib.STOP and i != _tip_hover and not (i == _focus_issue and _focus_t > 0.0) and not (i == _check_hi and _check_hi_t > 0.0)


## The issue whose marked cells hold this cell, or -1.
func _issue_at(p: Vector3i) -> int:
	for i in _issues.size():
		if p in _issues[i].cells and not _mark_folded(i):
			return i
	return -1


## The CHECKS list: badge shape + number + two words, the sentence, and a
## Fix link where one click solves it. Click a line to see the spot.
## Identical faults (same kind and words), such as a mirrored pair, become
## one line "TAG x2" whose marks cover both parts and whose one Fix mends
## both: a repeat in the list reads as a mistake (vision 2026-12-19).
## BOXED IN behind the AUTO skin (it could not open, or auto skin is off):
## the line names the skin, not "armour you placed".
func _name_skin(list: Array) -> Array:
	for it in list:
		if it.kind != "sealed" or not it.fix.has("part"):
			continue
		var all_auto := true
		for q in [it.fix.at] + it.fix.get("also", []):
			if not (_owner.has(q) and _auto.has(_owner[q])):
				all_auto = false
		if all_auto:
			it.text = str(it.text).replace("is behind armour you placed:", "is behind the grey auto skin, which could not open a way:")
	return list


var _storage_late := false   # the search waits for the mouse button


## NO STORAGE BESIDE IT gets its Fix here, where the grey auto skin is known:
## it gives way, what you placed does not.
func _storage_fix(list: Array) -> Array:
	for it in list:
		if it.kind != "fab_alone":
			continue
		# The search checks the ship a few times over: not while you drag.
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_storage_late = true
			return list
		var soft := {}
		for q in _auto:
			soft[q] = true
		var spot := DesignLib.storage_spot(_design(), it.cells, soft)
		if spot.has("why"):
			it.text += " Storage must touch one of its sides, on the same deck. In the way: %s." % spot.why
		else:
			it.text += " Fix %s at the yellow outline." % ("lengthens the storage room" if spot.grown else "puts a storage room")
			it.fix = {"storage": spot.cells, "zone": spot.zone, "grown": spot.grown}
	return list


static func _merge_twins(list: Array) -> Array:
	var out: Array = []
	var at := {}
	for it in list:
		var fk := ""
		if it.fix.has("part"):
			fk = "part:" + str(it.fix.part)
		elif it.fix.has("doors"):
			fk = "doors"
		elif it.fix.has("clear"):
			fk = "clear"
		elif not it.fix.is_empty():
			fk = "other"
		var key := "%s|%s|%s|%d|%s" % [it.kind, it.tag, it.text, it.sev, fk]
		if fk != "other" and at.has(key):
			var m: Dictionary = out[at[key]]
			m.cells = m.cells + it.cells
			m["count"] = int(m.get("count", 1)) + 1
			# One Fix mends every twin: their spots join the first one's.
			if fk == "doors":
				var ds: Array = m.fix.doors.duplicate()
				for d in it.fix.doors:
					if not d in ds:
						ds.append(d)
				m.fix["doors"] = ds
			elif fk == "clear":
				m.fix["clear"] = m.fix.clear + it.fix.clear.filter(func(q): return not q in m.fix.clear)
			elif fk != "":
				var also: Array = m.fix.get("also", []).duplicate()
				for q in [it.fix.at] + it.fix.get("also", []):
					if q != m.fix.at and not q in also:
						also.append(q)
				m.fix["also"] = also
			continue
		var c: Dictionary = it.duplicate(true)
		if fk != "other":
			at[key] = out.size()
		out.append(c)
	return out


const TIPS_FIRST := 3              # tips on the first click; the rest behind "5 more tips"
var _tips_open := 0                # 0 folded, 1 the first ones, 2 all
var _badge_hits: Array = []        # [Rect2, issue index] drawn this frame
var _badge_text := -1              # issue whose grid mark is under the mouse
var _on_badge := -1                # the same with an empty hand: a click opens it in CHECKS
var _tip_hover := -1               # CHECKS line under the mouse: the only tip marked on the grid
var _check_hi := -1                # CHECKS line lit after a mark click
var _check_hi_t := 0.0
var _checks_title: Label
var _checks_glow: Panel            # START HERE step 3: outline on CHECKS
var _fs_picked := false            # START HERE ticks
var _fs_close := Rect2()
var _key_force := "--key-open" in OS.get_cmdline_user_args()   # dev shots


## The card over a grid mark: what the click does, then the problem.
func _mark_card(ed: Control, font: Font, i: int) -> void:
	var it: Dictionary = _issues[i]
	var lines := [["CLICK: show this in CHECKS", OK_COLOR.lightened(0.25), 15],
		["%d %s: %s" % [_issue_number(i), it.tag, it.text], ERR if it.sev == DesignLib.STOP else WARN, 13]]
	var tw := minf(300.0, ed.size.x - 40.0)
	var th := 10.0
	for l in lines:
		th += font.get_multiline_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, tw, l[2]).y + 3.0
	var at := ed.get_local_mouse_position() + Vector2(18, 12)
	at.x = clampf(at.x, 4.0, ed.size.x - tw - 18.0)
	at.y = clampf(at.y, 4.0, ed.size.y - 66.0 - th)
	var box := Rect2(at, Vector2(tw + 14.0, th))
	ed.draw_rect(box, Color(0.03, 0.05, 0.08, 0.95))
	ed.draw_rect(box, Color(0.45, 0.65, 1.0, 0.7), false, 1.5)
	var y := at.y + 5.0
	for l in lines:
		var h := font.get_multiline_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, tw, l[2]).y
		ed.draw_multiline_string(font, Vector2(at.x + 7.0, y + l[2]), l[0], HORIZONTAL_ALIGNMENT_LEFT, tw, l[2], -1, l[1])
		y += h + 3.0


## START HERE step 3 open: a steady yellow outline round the CHECKS block.
func _place_checks_glow() -> void:
	if _checks_title == null or _checks == null:
		return
	if _checks_glow == null:
		_checks_glow = Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0)
		sb.border_color = Color("f0e442")
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(4)
		_checks_glow.add_theme_stylebox_override("panel", sb)
		_checks_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ui.add_child(_checks_glow)
	var on: bool = _fs_step() == 2 and _checks.is_visible_in_tree() and not (_guide != null and _guide.active())   # Build School has its own outline
	_checks_glow.visible = on
	if on:
		# Same inner padding as the START HERE card: clear of every word.
		var r := _checks_title.get_global_rect().merge(_checks.get_global_rect()).grow_individual(0.0, 4.0, 0.0, 4.0)
		if _rscroll:
			r = r.intersection(_rscroll.get_global_rect())
		_checks_glow.global_position = r.position
		_checks_glow.size = r.size


var _cfg_cache := {}
func _cfg_get_cached(k: String):
	if not _cfg_cache.has(k):
		_cfg_cache[k] = _cfg_get(k, false)
	return _cfg_cache[k]


func _badge_under(pos: Vector2) -> int:
	if view_axis != 0 or build3d or door_mode:
		return -1   # marks are drawn on the top grid only: no stale hits
	for h in _badge_hits:
		if (h[0] as Rect2).has_point(pos):
			return int(h[1])
	return -1


## A grid mark was clicked: its CHECKS line lights for a moment (one soft
## glow, no flashing), the view goes to the spot.
func _show_in_checks(i: int) -> void:
	if i < 0 or i >= _issues.size():
		return
	if _issues[i].sev != DesignLib.STOP:
		var before := _issues.slice(0, i).filter(func(x): return x.sev != DesignLib.STOP).size()
		_tips_open = maxi(_tips_open, 1 if before < TIPS_FIRST else 2)
	_check_hi = i
	_check_hi_t = 1.8
	_fill_checks()
	_goto_issue(i)
	if _rscroll and _checks:
		_rscroll.ensure_control_visible(_checks)


func _fill_checks() -> void:
	_checks.clear()
	_must.visible = _musts.any(func(m): return not m[1])
	_checks_title.visible = _must.visible
	var shown := 0
	# Advice folds until opened, so must-fix lines stand alone and a fresh
	# frame reads as all ticks (vision 2026-12-19 (d)); only a tip one click
	# solves always shows. Opened, TIPS_FIRST show, the next click shows the
	# rest (cold run 6: eight at once drowned the one that mattered).
	var tips_all := 0
	var tips_fix := 0
	for it in _issues:
		if it.sev != DesignLib.STOP:
			tips_all += 1
			tips_fix += 1 if DesignLib.tip_first(it) else 0
	var tips_max: int = [tips_fix, maxi(TIPS_FIRST, tips_fix), tips_all][_tips_open]
	var tips := 0
	var tips_shown := 0
	var stops_hid := 0
	for i in _issues.size():
		var it: Dictionary = _issues[i]
		if it.sev != DesignLib.STOP:
			if tips_shown >= tips_max:
				tips += 1
				continue
			tips_shown += 1
		elif shown >= 8:
			stops_hid += 1
			continue
		if stops_hid > 0:
			_more_stops(stops_hid)
			stops_hid = 0
		shown += 1
		var stop: bool = it.sev == DesignLib.STOP
		var lit := i == _check_hi and _check_hi_t > 0.0
		if lit:
			_checks.push_bgcolor(Color(0.94, 0.89, 0.26, 0.22))
		_checks.add_image(_shape_texture(stop), 15, 15)
		_checks.push_meta("go:%d" % i)
		_checks.push_color(ERR if stop else WARN)
		_checks.push_bold()
		_checks.add_text(" %d %s%s" % [i + 1, it.tag, (" x%d" % it.count) if int(it.get("count", 1)) > 1 else ""])
		_checks.pop()
		_checks.pop()
		_checks.pop()   # leaves the "go" link: Fix gets its own
		# Fix comes first, beside the tag, so a long sentence never pushes it
		# out of sight (QA builder-learn #8).
		if not it.fix.is_empty():
			_checks.add_text("  ")
			_checks.push_meta("fix:%d" % i)
			# A plate to hit, not a word: three letters were easy to miss (by hand, 29 Dec).
			_checks.push_bgcolor(Color("8ccbff"))
			_checks.push_color(Color(0.03, 0.06, 0.1))
			_checks.push_bold()
			_checks.add_text("\u00a0\u00a0Fix\u00a0\u00a0")
			_checks.pop()
			_checks.pop()
			_checks.pop()
			_checks.pop()
		if not _mid_swap:
			_checks.push_meta("go:%d" % i)
			_checks.push_color(Color(0.86, 0.9, 0.96))
			_checks.add_text("  " + it.text)
			_checks.pop()
			_checks.pop()
		if not _mid_swap and not it.cells.is_empty():
			_checks.push_color(Color(0.6, 0.66, 0.75))
			_checks.add_text("  (show)" if it.fix.is_empty() else "")
			_checks.pop()
		if lit:
			_checks.pop()
		_checks.add_text("\n")
	if stops_hid > 0:
		_more_stops(stops_hid)
	if tips > 0:
		_checks.add_image(_shape_texture(false), 15, 15)
		_checks.push_meta("tips:%d" % (1 if _tips_open == 0 and tips_all > maxi(TIPS_FIRST, tips_fix) else 2))
		_checks.push_color(WARN)
		_checks.push_bold()
		_checks.add_text(" " + (_count(tips, "tip") if tips_shown == 0 else ("%d more tip%s" % [tips, "" if tips == 1 else "s"])))
		_checks.pop()
		_checks.pop()
		_checks.push_color(Color(0.6, 0.66, 0.75))
		_checks.add_text("  (click to open)\n")
		_checks.pop()
		_checks.pop()
	elif _tips_open > 0 and tips_all > tips_fix:
		_checks.push_meta("tips:0")
		_checks.push_color(Color(0.6, 0.66, 0.75))
		_checks.add_text("(fold the tips)\n")
		_checks.pop()
		_checks.pop()
	var ours := _from == design_name and _as_it_is()
	if not _as_designed.is_empty() and not ours:
		_checks.push_color(Color("9fb4d0"))
		_checks.add_text(AsDesigned.line(_as_designed) + "\n")
		_checks.pop()
	if shown == 0 and tips == 0:
		_checks.push_color(Color("8ccbff"))
		_checks.push_bold()
		_checks.add_text("READY TO FLY")
		_checks.pop()
		_checks.pop()


func _more_stops(n: int) -> void:
	_checks.push_color(Color("9aa6b8"))
	_checks.add_text("... and %d more to fix\n" % n)
	_checks.pop()


func _point_tip(i: int) -> void:
	_tip_hover = i if i < _issues.size() else -1
	_ed_dirty = true


func _on_check_meta(meta) -> void:
	var m := str(meta)
	var i := int(m.get_slice(":", 1))
	if m.begins_with("tips:"):
		_tips_open = clampi(i, 0, 2)
		_ed_dirty = true
		_fill_checks()
		return
	if i < 0 or i >= _issues.size():
		return
	if _mid_swap:
		_mid_swap = false
		_fill_checks()
	if m.begins_with("fix:"):
		_fix_issue(i)
	else:
		_goto_issue(i)


## The spots' deck, from the top. The grid stays where it is: only a spot
## outside the picture is brought in, by as little as it takes (cold run 6:
## centring a mark pushed half the ship off the grid).
func _bring_into_view(spots: Array) -> void:
	if view_axis != 0:
		_set_view(0)
	if not spots.any(func(q): return q.y == layer):
		_set_layer(spots[0].y)
	var box := Rect2()
	for q: Vector3i in spots:
		if q.y == layer:
			box = _cell_rect(q) if box.size == Vector2.ZERO else box.merge(_cell_rect(q))
	box = box.grow(12.0)
	var top := _hover_y() + 4.0
	var see := Rect2(4.0, top, _ed.size.x - 8.0, maxf(40.0, _ed.size.y - 66.0 - top))
	for ax in 2:
		if box.position[ax] < see.position[ax]:
			_ed_pan[ax] += see.position[ax] - box.position[ax]
		elif box.end[ax] > see.end[ax]:
			_ed_pan[ax] -= box.end[ax] - see.end[ax]
	_ed_dirty = true


## What a Fix added blinks twice on the grid.
const ADDED_BLINK := 0.55
var _added := []          # cells
var _added_doors := []
var _added_t := 0.0


func _show_added(before: Dictionary, doors_before: Dictionary) -> void:
	_added = _owner.keys().filter(func(q): return not _auto.has(_owner[q]) and before.get(q, "") != cells[_owner[q]][0])
	_added_doors = doors.keys().filter(func(k): return not doors_before.has(k))
	var spots := _added.duplicate()
	if spots.is_empty():
		for k in _added_doors:
			spots.append_array(Doorways.cells_of(k))
	if spots.is_empty():
		return
	_added_t = ADDED_BLINK * 2.0
	_bring_into_view(spots)


func _draw_added() -> void:
	if _added_t <= 0.0 or fmod(_added_t, ADDED_BLINK) < ADDED_BLINK * 0.35:
		return
	for q: Vector3i in _added:
		if q.y == layer:
			_ed.draw_rect(_cell_rect(q), Color(1, 1, 1, 0.45))
			for v: Vector3i in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
				if not q + v in _added:
					var c := _cell_rect(q).get_center() + Vector2(v.x, v.z) * _ed_cs * 0.5
					var along := Vector2(v.z, v.x) * _ed_cs * 0.5
					_ed.draw_line(c - along, c + along, Color.WHITE, 3.0)
	for k in _added_doors:
		if Doorways.cells_of(k).any(func(q): return q.y == layer):
			_draw_door_mark(k, Color.WHITE, true)


## Show a problem: its deck, the top view, pulsing a moment in place.
func _goto_issue(i: int) -> void:
	var it: Dictionary = _issues[i]
	_focus_issue = i
	_focus_t = 2.5
	var spots: Array = it.cells.duplicate()
	if it.fix.has("doors"):
		for k in it.fix.doors:
			spots.append_array(Doorways.cells_of(k))
	spots.append_array(it.fix.get("storage", []))
	if spots.is_empty():
		_say(it.text)
		return
	var p: Vector3i = spots[0]
	_bring_into_view(spots)
	_cam_goal_target = _center(p, Vector3i.ONE)
	_say(it.text)


## One-click fix: the doors that let crew in, or the first (free) hatch.
## Red and orange lines by name, with how much of the ship each covers.
func _faults() -> Dictionary:
	var out := {}
	for it in DesignLib.check(_design()).issues:
		if it.sev == DesignLib.STOP:
			out[it.tag] = int(out.get(it.tag, 0)) + maxi(1, it.cells.size())
	return out


var fix_more := 0   # dev: faults a Fix brought and mended itself (--fix-test)


## A Fix never leaves a fault that was not there (cold run of 29 Dec): what it
## brings is mended in the same step; if that fails, nothing is changed and the
## line says why.
func _fix_issue(i: int) -> void:
	if _issues[i].fix.is_empty():
		_goto_issue(i)
		return
	var tag: String = _issues[i].tag
	var before := _faults()
	var was := _state()
	var undos := _undo.duplicate()
	var redos := _redo.duplicate()
	_snapshot()
	_apply_fix(_issues[i])
	var said: String = _status.text
	var brought := ""
	for n in 4:
		brought = ""
		var after := _faults()
		for t in after:
			if after[t] > int(before.get(t, 0)):
				brought = t
				break
		if brought == "" or n == 3:
			break
		var k := -1
		for j in _issues.size():
			if _issues[j].tag == brought and not _issues[j].fix.is_empty():
				k = j
				break
		if k < 0:
			break
		_apply_fix(_issues[k])
		_say(said)
		fix_more += 1
	if brought == "":
		return
	_restore(was)
	_undo = undos
	_redo = redos
	_added_t = 0.0
	_refresh_info_now()
	_no("Nothing changed: a Fix of %s would bring %s." % [tag, brought])


func _apply_fix(it: Dictionary) -> void:
	var had := {}
	for q in _owner:
		had[q] = cells[_owner[q]][0]
	var had_doors := doors.duplicate()
	if it.fix.has("doors"):
		for k in it.fix.doors:
			_do_op({"op": "door", "k": k, "on": true})
		_say("Added %s: crew can walk in now." % _count(it.fix.doors.size(), "door"))
	elif it.fix.has("clear"):   # armour in front of a drone bay
		for q in it.fix.clear:
			if _owner.has(q):
				_do_op({"op": "suppress" if _auto.has(_owner[q]) else "remove", "at": _owner[q]})
		_say("Opened a way out: its drone can leave now.")
	elif it.fix.has("storage"):
		var worth: int = DesignLib.stats(_design()).value
		for q in it.fix.storage:
			_do_op({"op": "place", "at": q, "e": ["cargo", it.fix.zone, "", 0, false]})
		_reskin()
		_medbay_doors()
		worth = int(DesignLib.stats(_design()).value) - worth
		_say("%s value %+d. Undo removes it." % [("Lengthened the storage room by %s," % _count(it.fix.storage.size(), "cell")) if it.fix.grown else "Added a storage room of 4 cells,", worth])
	elif it.fix.has("put"):   # whole parts, each with its own facing
		var was: float = DesignLib.stats(_design()).top_speed
		for e in it.fix.put:
			_do_op({"op": "place", "at": Vector3i(e[1], e[2], e[3]), "e": [e[0], e[4], e[5], e[6], false]})
		_reskin()   # the skin round them weighs too: say what it costs
		var speed: float = DesignLib.stats(_design()).top_speed
		var cost := "" if roundi(was) == roundi(speed) else ", forward %.0f \u2192 %.0f m/s" % [was, speed]
		_say("Added %s%s. Undo removes %s." % [_count(it.fix.put.size(), "Thruster"), cost, "it" if it.fix.put.size() == 1 else "them"])
	elif it.fix.has("part"):
		var spots: Array = [it.fix.at] + it.fix.get("also", [])
		var med: bool = Defs.family(str(it.fix.part)) == "medbay"
		for q in spots:
			if med:   # corridor and armour placed by hand give way (the skin does by itself)
				for u in DesignLib.covered([it.fix.part, q.x, q.y, q.z, "", "", int(it.fix.get("rot", 0))]):
					if cells.has(u) and cells[u][0] in ["armor", "hull"] and not _auto.has(u):
						_do_op({"op": "remove", "at": u})
			_do_op({"op": "place", "at": q, "e": [str(it.fix.part), str(it.fix.get("seat", "")), "", int(it.fix.get("rot", 0)), false]})
		if med:
			_reskin()
			_redoor()
			_medbay_doors()
			_say("Added a Medbay S: your crew come back here, and it heals them.")
		elif it.fix.part == "hatch":
			var pn := _pname(str(it.fix.part)).to_lower()
			_say("Added %s %s on the hull, where crew can reach it." % ["an" if pn.substr(0, 1) in ["a", "e", "i", "o", "u"] else "a", pn])
		else:
			_say("Added %s at the marked spot%s." % [_count(spots.size(), _pname(str(it.fix.part)).to_lower()), "s" if spots.size() > 1 else ""])
	_sfx("build_place")
	_reskin()
	_rebuild()
	_refresh_info_now()
	_show_added(had, had_doors)


## With Auto doors off a new medbay would be shut, or shut off a room behind
## the corridor it took: the Fix adds the doors that are missing.
func _medbay_doors() -> void:
	var d := _design()
	var have: Array = Doorways.of_design(d)
	if Doorways.unreachable(d.cells, have).is_empty():
		return
	for k in Doorways.complete(d.cells, have):
		if not have.has(k):
			_do_op({"op": "door", "k": k, "on": true})


## Must-have strip above the checks: a tick or a cross per thing every ship
## needs (shape, not colour, tells which).
func _draw_musts() -> void:
	# They stand only while one is missing (see _fill_checks).
	var font := ThemeDB.fallback_font
	var x := 8.0   # inner padding, as the CHECKS text
	var y := 0.0
	var h := 22.0
	var fs := 12
	for m in _musts:
		var w := font.get_string_size(m[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 30.0
		if x + w > _must.size.x - 8.0 and x > 8.0:
			x = 8.0
			y += h + 4.0
		var r := Rect2(x, y, w, h)
		var ok: bool = m[1]
		# Good ones are outlines, what is missing is a filled box with dark
		# letters: the fault stands out without colour (seen in grey, 29 Dec).
		var col: Color = Color("8ccbff", 0.75) if ok else BAD_COLOR.lightened(0.25)
		_must.draw_rect(r, col, not ok, -1.0 if not ok else 1.5)
		var c := Vector2(x + 11, y + h * 0.5)
		if ok:
			_must.draw_polyline(PackedVector2Array([c + Vector2(-5, 0), c + Vector2(-1.5, 4), c + Vector2(5, -4.5)]), col, 2.5)
		else:
			_must.draw_line(c + Vector2(-4.5, -4.5), c + Vector2(4.5, 4.5), Color(0.05, 0.03, 0.0), 3.0)
			_must.draw_line(c + Vector2(4.5, -4.5), c + Vector2(-4.5, 4.5), Color(0.05, 0.03, 0.0), 3.0)
		_must.draw_string(font, Vector2(x + 21, y + h * 0.5 + fs * 0.36), m[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.9, 0.93, 0.98) if ok else Color(0.05, 0.03, 0.0))
		x += w + 4.0
	var need := y + h
	if absf(_must.custom_minimum_size.y - need) > 0.5:
		_must.custom_minimum_size.y = need


## Folds and opens what is only for who wants to know more.
func _fold_sheet() -> void:
	if _sheet_btn == null:
		return
	_sheet_btn.text = "LESS ABOUT THIS SHIP" if _sheet_open else "MORE ABOUT THIS SHIP"
	for n: Control in [_sys_title, _sys_flow, _cp_label, _cp_bar, _class_note, _stats, _speed_more]:
		n.visible = _sheet_open
	if not _sheet_open and _class_badge.text.strip_edges() in ["POD", "SHUTTLE"]:   # a newcomer's first word here: say what it means
		_class_next.text = "The smallest ship there is." if _class_badge.text.begins_with("POD") else "A small ship for one or two people."
	else:
		_class_next.visible = _class_next.visible and _sheet_open
	for n: Control in [_about, _bars.power[0].get_parent()]:   # these may have nothing to say
		n.visible = n.visible and _sheet_open


func _open_sheet(on: bool) -> void:
	_sheet_open = on
	_cfg_set("sheet_open", on)
	_refresh_info_now()
	_relayout()


## Room the Build School card takes at the top of the grid.
func _hover_y() -> float:
	return maxf(_guide.card_bottom() if _guide else 0.0, _first_steps_bottom)


func _start_guide(lesson := "school") -> void:
	if _guide == null:
		_guide = load("res://scripts/builder/build_guide.gd").new()
		_guide.b = self
		_ui.add_child(_guide)
	_guide.lesson = lesson
	_guide.begin()


## Dev: how long the builder takes on the loaded ship (lag, G v0.14):
## checks, one placed part, and frame time. --builder=NAME --builder-bench.
func _bench() -> void:
	for i in 10:
		await get_tree().process_frame
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--builder="):   # the lesson of a first visit may have put its own ship there
			_load(a.trim_prefix("--builder="))
	for i in 20:
		await get_tree().process_frame
	var t := Time.get_ticks_usec()
	_refresh_info_now()
	var t_check := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	_set_tool("hull")
	_snapshot()
	_paint_at(Vector3i(0, 0, -40), true)
	var t_place := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	_draw_us = 0
	for i in 60:
		await get_tree().process_frame
	var t_frame := (Time.get_ticks_usec() - t) / 60000.0
	_draw_us = 0
	var d0 := 0
	for i in 40:   # the mouse wanders over the plan: drawn anew every frame
		_ed_dirty = true
		await get_tree().process_frame
		d0 = maxi(d0, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
	print("BUILDER BENCH moving: grid drawing %.1f ms a frame, up to %d draw calls" % [_draw_us / 40000.0, d0])
	print("BUILDER BENCH %s: %d parts, check %.1f ms, place %.1f ms, frame %.1f ms (grid drawing %.1f ms)" % [design_name, cells.size(), t_check, t_place, t_frame, _draw_us / 60000.0])
	get_tree().quit()
