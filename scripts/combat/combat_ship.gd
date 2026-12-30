extends Node3D
## A crewed, modular ship. The host simulates everything; clients only draw.
##
## Modules sit on a 1 m grid. Each has its own hit points: hits break the
## module they land on (and splash nearby ones), so ships lose guns,
## thrusters or shields long before they die.

signal destroyed(ship: Node)

const CELL := Unit.CELL   # metres per grid cell: see unit.gd (the only place the unit is set)

var ship_id := 0
var team := 0
## The galaxy system this ship is in (space-local: positions only mean
## something with it). -1 outside galaxy matches. Host sets it through
## Galaxy.place(); synced.
var system := -1
var design_name := ""
var design: Dictionary

# Module data, index-aligned.
var types: PackedStringArray = []
var cells: Array[Vector3i] = []
var seat_of: PackedStringArray = []
## Multi-cell parts (Cosmoteer footprints): cells[i] is the part's anchor
## (lowest corner), sizes[i] its footprint in cells, cell_owner maps every
## covered cell to its module. Use cells_of(i) / cell_pos(i), not cells[i].
var sizes: Array[Vector3i] = []
var cell_owner: Dictionary = {}
## Ghost parts: planned in the blueprint, not built yet (hp 0, no wreck,
## not counted in health). Repairing one builds it.
var ghost: PackedByteArray = []
var total_cells := 0
## The cell raycast_module last hit (rooms for fires and breaches).
var last_ray_cell := Vector3i.ZERO
## Shield facing per module ("" = outward from the centre, see DesignLib).
var facing_of: PackedStringArray = []
## Storage zone id per module ("" = none); see storage_zones().
var zone_of: PackedStringArray = []
var hp: PackedFloat32Array = []
## Hazards: air time not yet simulated (air steps at 20 Hz).
var air_dt := 0.0
var max_hp: PackedFloat32Array = []
var cooldown: PackedFloat32Array = []

# Synced state.
var shield_hp := 0.0
var shield_max := 0.0
var alive := true
## A wreck people can go aboard (Hulk has the rules): -1 = no, > 0 = seconds
## until its reactor blows, 0 = shut down and safe. Synced.
var wreck := -1.0
var aim_gun1 := Vector3.FORWARD
var aim_control := Vector3.FORWARD   # control room aiming its linked guns (ControlLinks)
## Host, this tick: the control room fires its linked guns (ControlLinks).
var control_guns := false
var aim_gun2 := Vector3.FORWARD
var aim_gun3 := Vector3.FORWARD
var aim_gun4 := Vector3.FORWARD
## Ship the crew has locked (0 = none) and the declared tile on it (-1 = whole ship).
var target_id := 0
var bots_left := false:   # synced: the host's "bots_gone", so clients count nobody at its seats either
	set(v):
		bots_left = v
		if v:
			set_meta("bots_gone", true)
		else:
			remove_meta("bots_gone")
var target_module := -1
## Reactor fuel. Firing and shield regeneration burn it; crew refill it by
## working at the reactor. Small ships make the pilot leave the seat for this.
var fuel := 100.0
## Power cells in the shield bank (Cosmoteer logistics): crew carry cells
## from the reactor to the guns (fuel) and to the shield generators (this).
var shield_power := 100.0
## Cosmoteer energy and ammo (scripts/combat/supply.gd): per part, segments
## of battery or rounds in the built-in magazine. Host owns store; clients
## read it from store_bytes.
var store: PackedFloat32Array = []
var store_max: PackedFloat32Array = []
var store_bytes: PackedByteArray = []:
	set(v):
		store_bytes = v
		if is_inside_tree() and not multiplayer.is_server():
			Supply.unpack(self)
var reactor_store := 0.0
var feed_of: PackedInt32Array = []
var store_touch: Dictionary = {}
var feed_t: Dictionary = {}
## CONTROL: 1 per module while it is online (host decides, synced as bits).
var online: PackedByteArray = []
var online_bits: PackedByteArray = []:
	set(v):
		online_bits = v
		if not multiplayer.is_server():
			_unpack_online()
		_look_again()   # offline parts look powered down
## Pilot's priority preset (index into Defs.CP_MODES), synced.
var cp_mode := 0
## Host: players and seat bots aboard (the arena sets it every tick). Synced.
var crew_aboard := 0
## The arena (set with the interior), for crew lookups like control_manned.
var arena_node: Node
## Host: someone (player or bot) sits in the pilot seat. Synced.
var helm_manned := false
## Seconds the pilot seat has been empty (systems hold for a while). Synced.
var helm_empty_for := 0.0
## What the ship does with nobody at the helm, synced: Autopilot.STATES.
var auto_state := 0
## ... and what ended its hold since the pilot left, synced: Autopilot.LOST.
var auto_lost := 0
var auto_kept := []   # host: [target, distance, set by hand] the pilot left; theirs again when they sit down
var auto_name := ""   # ... the target it held, by name
var cp_used := 0
## Weapon charge per module (host). Clients get it as charge_bytes, one
## byte per weapon, so big ships stay under the network packet size.
var charges: PackedFloat32Array = []
var charge_bytes: PackedByteArray = []:
	set(v):
		charge_bytes = v
		if not multiplayer.is_server():
			_unpack_charges()
## Client-side: when each module was last hit (panels flash it).
var hit_time: PackedFloat32Array = []
## The walkable inside (scripts/interior/interior.gd), set by the arena.
var interior: Node3D
## Hazards inside (scripts/interior/hazards.gd), host-simulated and synced.
var fires: Dictionary = {}
var breaches: Dictionary = {}
var oxygen := 100.0
var air: Dictionary = {}
## Boarding pod bay loaded with a power cell (needed to launch).
## One charge readies every pod of the ship; each goes once (vision 24 Dec).
var pod_loaded := false
var pods_out: PackedInt32Array = []   # pod bays whose pod left on this charge
## Doorways {Vector4i: 0 open, 1 closed, -1 broken} (scripts/interior/interior.gd).
var doors: Dictionary = {}
## LOCKED doors {Vector4i: true}: shut and bolted, by hand or by a lockdown.
## Boarders need Defs.LOCK_BREAK for one, its own crew wait Defs.LOCK_PASS.
## Drawn with a bolt exactly while it holds. Synced inside door_bytes (+3).
var locked_doors: Dictionary = {}
## Damage boarders did to shut doors {Vector4i: [percent, being broken now]}.
## Host (Skill): parts a Zoltan stands at {part: share of energy they use},
## tiles a Lanius takes the air of, and health lost to standing hazards.
var thrift: Dictionary = {}
var air_eaters: Dictionary = {}
var air_low: Dictionary = {}    # tile -> since when its air is below the danger line (Hazards.note_air)
var shots_saved: Dictionary = {}   # synced: gun -> 0..1 of a free shot its gunner has saved up (Supply.use)
var bot_out: Dictionary = {}    # synced: bots away from their station (BotFix)
var worn: Dictionary = {}
var sealed: Dictionary = {}       # RoomSeal: {tile: part}, every peer
var seal_left: Dictionary = {}    # {part: seconds}
## {door key: game time} when somebody last walked out through that wall, on
## every peer, for its picture: the wall itself never opens (RoomSeal.note).
var seal_out: Dictionary = {}
var wearing := false   # what hurts right now is the system itself
var door_work: Dictionary = {}   # the second value is how fast (Skill), or false
## BUILT doors and deck hatches {Vector4i: true} (scripts/interior/doorways.gd):
## where a wall between two parts has a way through. From the design, or
## auto doors when the design lists none.
var door_set: Dictionary = {}
var fire_clock := 0.0
var shield_hit_time := -10.0
## Directional shields: one entry per shield generator (module index), with
## its own strength. shield_hp / shield_max stay as totals for HUDs.
var shield_mods: PackedInt32Array = []
var shield_arc_hp: PackedFloat32Array = []
var _arc_delay: PackedFloat32Array = []
## Whole seconds left until each broken shield reboots (0 = up or not
## rebooting), synced; read with shield_reboot_left(a).
var reboot_bytes: PackedByteArray = []
## Interior state packed for the network (a dictionary each was too big).
var air_bytes: PackedByteArray = []:
	set(v):
		air_bytes = v
		if not multiplayer.is_server():
			_unpack_air()
var door_bytes: PackedByteArray = []:
	set(v):
		door_bytes = v
		if not multiplayer.is_server():
			_unpack_doors()

# Workstream D (scripts/combat/systems.gd). Host state, synced where noted.
var mag_dead := false:                  # stands in a magnetar's field (MagField, every peer): what it kills is off
	set(v):
		if v != mag_dead:
			mag_dead = v
			_look_again()
var ion_t: PackedFloat32Array = []      # seconds each part stays switched off
var ion_free: PackedFloat32Array = []   # host: game time from which a shot can switch it off again
var ion_emp: PackedByteArray = []       # what did it: ShipSystems.OFF_BY
var ion_bytes: PackedByteArray = []:    # synced: ion_t in tenths of a second
	set(v):
		ion_bytes = v
		if is_inside_tree() and not multiplayer.is_server():
			_unpack_ion()
		_look_again()
## synced: attach part -> [tile, tear-off progress, age, part, owner id, [cluster parts], seconds on]
var hacks: Dictionary = {}:
	set(v):
		hacks = v
		# Against what was painted last: the host changes the entries in place.
		var now := _hack_on_key()
		if now != _hacks_shown:
			_hacks_shown = now
			_repaint_all()
var _hacks_shown := "[]"
var stun: Dictionary = {}               # seat -> seconds without control (every peer: stun_bytes)
var stun_bytes: PackedByteArray = []:   # synced: stun in tenths of a second, in seats() order
	set(v):
		stun_bytes = v
		if is_inside_tree() and not multiplayer.is_server():
			ShipSystems.unpack_stun(self)
var jump_charge := 0.0                  # synced 0..1 while a jump charges
var jump_target := -1                   # system index (-1 = lane of this jump point)
var jump_note := ""                     # synced: why Space did not start a jump
var jump_kind := 0                      # synced: what is charging (sound): 0 none, 1 gate jump, 2 emergency jump
var cruise := false                     # synced: cruise boost is on (state 2)
## synced: 0 off, 1 charging (key held, no boost yet), 2 on, 3 cooling
## (released: speed above normal top bleeds off). systems.gd _step_cruise.
## True while every human aboard is still under the loading cover (host sets
## it, synced): cannot be hit, flown or fired. HUD: "LOADING IN" line.
var loading_in := false
var fwd_accel := 0.0   # this tick's thrust acceleration (m/s^2, after dust/ion slows): Wolf-Rayet shell wind scales with it
var cruise_state := 0
var cruise_cap := -1.0                  # host: <0 = no excess noted yet
var _cruise_excess := Vector3.ZERO       # host: cruise speed still to take away
var normal_top := 0.0                   # host: top speed without cruise
var own_top := 0.0  # host: top speed from thrust/mass alone (no cruise, no environment; galaxy.cruise_floor)
## Boost (v0.15, Shift in a fight): synced while the helm boosts; host keeps
## each booster's burst left and rest time (part index -> seconds).
var boosting := false
var shift_boost := false                 # synced: Shift boosts now (a fight), not cruise
var boost_t := {}
var boost_empty := 0.0   # synced: s until it can boost again after a ship tore free of its saw (Saws.thrown_off)
var boost_cd := {}
## Synced 0..1: how much of the boosters' rest is left (1 = just burnt out),
## so every crew can see "its boosters are resting" (plumes show embers).
var boost_rest := 0.0
## Holder side: how close a boosting runner is to tearing the hook out (0-1), synced for looks.
var hook_strain := 0.0
## Star heat on the shields (synced, for the sheen and the HUD word):
## shield_heat = heat rate / the held arc's regen (1+ = the arc is losing),
## shield_heat_arc = the arc taking it, -1 = none.
var shield_heat := 0.0
var shield_heat_arc := -1
var _heat_acc := 0.0
var _heat_rate := 0.0
var stowed := false                     # synced: a spare inside its Outpost's hangar (hidden, out of play)
## Cloak: synced state, seconds left in it, the teams that see it (a bit each),
## the nearest ship that does, and on every ship the locked one it lost to a cloak.
var cloak := 0
var cloak_t := 0.0
var cloak_seen := 0
var cloak_by := 0
var cloak_lock := 0
var _cloak_look: CloakArt = null
var cloak_last := {}                    # every peer: team -> [place, velocity, game time] it was seen last
var saws := PackedInt32Array()          # synced (Saws): arm, ship id or 0, its part; for every arm that turns
## Held by an enemy's tractor (ShipSystems.TRACTOR_REST, vision 29 Dec): seconds until
## the hold on this ship must end (0: not held), and after a full one the seconds in
## which no enemy tractor takes it again. Both synced in tenths, for every screen.
var hold_left := 0.0
var beam_rest := 0.0
var beam_held := 0.0                    # host: s of hold it has sat out since it was last left alone
var beam_free := -INF                   # host: when its rest ends
var beam_last := -INF                   # host: when a beam last held it
var tractor_on := ""                    # synced: "ship:ID" / "rock:N" / ""
var tractor_mod := -1                   # synced: the tractor part holding
## Grapple hook (ShipSystems hook_*): synced "ship:ID:PART" (what our
## harpoon bit), the launcher part, and the line length (host).
var hook_on := ""
var hook_mod := -1
var hook_len := 0.0
var reeling := false                     # synced: its pilot pulls the line in for the saw (Saws.reels)
var tractor_push := false               # synced: it pushes (Q held) instead of pulling
var tractor_time := 0.0
var array_on := false                   # synced: beam array burning
var array_mod := -1                     # synced: its aperture
var array_heat := 0.0                   # synced 0..100
var array_locked := false               # synced: overheated until vented
var arming: float:                      # 0..1 while the pilot holds the detonate key (charge_hold is what is synced)
	get:
		return charge_hold / Defs.DETONATE_HOLD
	set(v):
		charge_hold = v * Defs.DETONATE_HOLD
var array_end := Vector3.ZERO           # synced: where the array beam ends
var last_hit := -100.0                  # host: game time (Defs.game_time) of the last hit taken
var last_fired := -100.0                # host: when this ship last fired a weapon
## Seconds until the ship counts as out of battle (synced; 0 = calm). G
## 2026-12-10: "you can't repair lost parts mid battle".
var battle_left := 0.0
var _jump_seen := 0
var _det_seen := 0
## A Halberd winding up, for every screen: [] or [seconds left, muzzle, one end
## of the cut, the other, ship id it meets (0 = none), gun part].
var wind: Array = []
## Synced: the launcher whose doors stand open for an antimatter warhead (-1 =
## none) and the s until it flies (Warhead).
var doors_part := -1
var doors_t := 0.0
var doors_bow := Vector3.UP   # synced: the side it will bow to; ZERO = no clear way yet
## Synced: the part whose strange seed is armed (-1 = none) and the s until it
## goes off. Ask Boarding.seed_left.
var seed_part := -1
var seed_t := 0.0
var _wind_t := {}                       # host: gun part -> seconds left
var charges_off := 0                    # synced: counts blasts called off by a boarder at a charge
var charge_hold := 0.0                  # synced: seconds the pilot has held K over live charges

# Host-only simulation state.
var velocity := Vector3.ZERO
var ang_velocity := Vector3.ZERO  # local: x pitch, y yaw, z roll
var _last_volley: Dictionary = {}   # seat -> volley counter already fired
static var _clicks: Dictionary = {}   # peer -> their volley counter as last seen, in whatever ship and seat
var seat_part := {}                 # seat -> [part, target ship, frame]: what a bot there aims at (BotAim)
var _queued: Array = []             # [delay, module, dir, pilot scatter] shots of a burst still to fire
var radius := 4.0
## seat -> latest input dictionary (set by Arena from players or bots)
var inputs: Dictionary = {}

var _meshes: Array[Node3D] = []
var _mats: Array[StandardMaterial3D] = []
var _outline: StandardMaterial3D
## The ink line pass in use: _outline, or none on Graphics Low (it doubles
## every hull draw call, and draw calls are what laptops choke on).
var _ink: StandardMaterial3D
var _tag: Label3D
var _view_team := -1
var _barrels: Array = []           # Node3D or null per module (turret that aims)
var _parts: Array = []             # Art.make_part() result per module
var _shield_mesh: MeshInstance3D
var _shield_mat: StandardMaterial3D


const STRUCTURE_PARTS := ["hull", "armor", "spikes", "cargo", "refinery", "dock", "yard", "medbay", "medbay_s"]


func setup(data: Dictionary) -> void:
	ship_id = data.id
	team = data.team
	design_name = data.design
	# The host sends the whole design, so designs saved on the host's PC
	# (ship builder) work for every player.
	design = DesignLib.normalize(data.design_data) if data.has("design_data") else DesignLib.get_design(design_name)
	name = "Ship%d" % ship_id
	position = data.pos
	if data.has("yaw"):
		rotation.y = data.yaw
	for c in design.cells:
		types.append(c[0])
		cells.append(Vector3i(c[1], c[2], c[3]))
		var sz := DesignLib.footprint(c[0], c[6] if c.size() > 6 else 0)
		sizes.append(sz)
		for p in DesignLib.covered(c):
			cell_owner[p] = types.size() - 1
			total_cells += 1
			radius = maxf(radius, Vector3(p).length() * CELL + 1.5 * CELL)
		var is_ghost: bool = c.size() > 7 and c[7]
		ghost.append(1 if is_ghost else 0)
		var zoned: bool = c[0] == "cargo" and str(c[4]).begins_with("z")
		seat_of.append("control" if Defs.family(c[0]) == "control" else ("" if zoned else c[4]))
		zone_of.append(c[4] if zoned else "")
		facing_of.append(c[5] if c.size() > 5 else "")
		var m: float = Defs.part_hp(c[0])
		# A design may scale its plain structure (Outpost: how deep a raid
		# digs to reach the vault). Systems keep their normal HP.
		if design.has("structure_hp") and c[0] in STRUCTURE_PARTS:
			m *= float(design.structure_hp)
		elif c[0] == "cargo" and design.has("store_hp"):
			m *= float(design.store_hp)
		elif c[0] == "vault" and design.has("vault_hp"):
			m *= float(design.vault_hp)
		elif design.has("reactor_hp") and Defs.family(c[0]) == "reactor":
			m *= float(design.reactor_hp)
		elif design.has("systems_hp"):
			m *= float(design.systems_hp)   # a base's machinery is built heavier than a ship's
		hp.append(0.0 if is_ghost else m)
		max_hp.append(m)
		cooldown.append(float(Defs.WEAPONS.halberd.charge) if types[types.size() - 1] == "halberd" else randf() * 0.3)   # no Halberd starts a fight charged (vision 23 Dec)
		hit_time.append(-10.0)
		ion_t.append(0.0)
		ion_free.append(0.0)
		ion_emp.append(0)
		if Defs.family(c[0]) == "shield":
			shield_max += float(Defs.MODULES[c[0]].shield_hp)
			shield_mods.append(types.size() - 1)
			shield_arc_hp.append(float(Defs.MODULES[c[0]].shield_hp))
			_arc_delay.append(0.0)
		radius = maxf(radius, Vector3(c[1], c[2], c[3]).length() * CELL + 1.5 * CELL)
	shield_hp = shield_max
	for k in Doorways.of_design(design):
		door_set[k] = true
	Supply.init(self)
	_build_visuals()
	JumpSpinup.attach(self)   # art: the drive spinning up shows on the ship
	RcsPuffs.attach(self)     # art: manoeuvring jets puff when strafing/braking/turning
	_build_sync()


func _ready() -> void:
	if not multiplayer.is_server():
		_ask_parts.rpc_id(1)


## In another system, in a hangar or out of sight in a cloud (split view's
## _apply_sight) the ship is not drawn: then its hull does not follow it, each
## move would go through hundreds of nodes. Its parts keep their numbers and
## stand on the ship again in the same call that shows it. So on a ship that is
## not drawn never ask a part where it is in the world: ask cell_pos.
var _hull_left := false
static var hull_rides := "--hull-rides" in OS.get_cmdline_user_args()   # dev: the old way, to compare


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
		var left := not hull_rides and not is_visible_in_tree()
		if left != _hull_left:
			_hull_left = left
			for n in _meshes:
				_stay_or_ride(n, left)


## Does any camera (the window, a target's card, the replay) have it in the
## picture, or nearly? What only shows on it may rest while none has.
func seen() -> bool:
	return _eye != null and _eye.is_on_screen()


var _eye: VisibleOnScreenNotifier3D


static func _stay_or_ride(n: Node3D, left: bool) -> void:
	if left == n.top_level or (left and not n.find_children("*", "AudioStreamPlayer3D", true, false).is_empty()):
		return   # what sounds is heard where the ship is
	var at := n.transform
	n.top_level = left
	n.transform = at


## A loose copy of part i as it looks now, free of the ship.
func copy_part(i: int) -> Node3D:
	var c: Node3D = _meshes[i].duplicate()
	c.top_level = false
	return c


## A friend who comes in the middle of a match gets every ship as it was built.
## What was shot, lost, rebuilt or taken since is told ship by ship.
@rpc("any_peer", "reliable")
func _ask_parts() -> void:
	if multiplayer.is_server():
		_tell_parts.rpc_id(multiplayer.get_remote_sender_id(), hp, ghost, lost, ruin_shown, team, int(get_meta("built_by", -1)))


@rpc("authority", "reliable")
func _tell_parts(h: PackedFloat32Array, holes: PackedByteArray, gone: PackedByteArray, ruin: PackedByteArray, t: int, built: int) -> void:
	if h.size() != types.size():
		return
	for i in types.size():
		if ghost[i] and not holes[i] and i < design.cells.size():
			design.cells[i][7] = false   # the crew built it (set_module_hp)
	hp = h
	ghost = holes
	lost = gone
	ruin_shown = ruin
	if built >= 0:
		set_meta("built_by", built)
	set_team(t)
	_look_again()


## Economy's carry layer: how many rounds gun i still takes, and loading them.
func ammo_room(i: int) -> int:
	return Supply.ammo_room(self, i)


func load_ammo(i: int, n: int) -> int:
	return Supply.load_ammo(self, i, n)


## Has bay i a pod with a charge?
func pod_ready(i: int) -> bool:
	return types[i] == "pod" and hp[i] > 0.0 and pod_loaded and not i in pods_out


## Host: a battery went into a pod bay.
func load_pods() -> void:
	pod_loaded = true
	pods_out = PackedInt32Array()


## Host: the pod of bay i is gone. The last one takes the charge with it.
func pod_left(i: int, now: float) -> void:
	pods_out = pods_out + PackedInt32Array([i])
	var back: Dictionary = get_meta("pod_back", {})
	back[i] = now + Defs.POD_COOLDOWN
	set_meta("pod_back", back)
	if not range(types.size()).any(pod_ready):
		pod_loaded = false
		pods_out = PackedInt32Array()


## Host: a new pod stands in bay i again after its last one left.
func pod_back(i: int, now: float) -> bool:
	return now >= float((get_meta("pod_back", {}) as Dictionary).get(i, 0.0))


## Crew thread's carry hooks (hold G): batteries from a reactor or core to
## any energy system (lasers, shields, cockpit, thrusters) or a pod bay.
func cell_sink_wants(i: int) -> bool:
	return Supply.wants_battery(self, i) or (types[i] == "pod" and hp[i] > 0.0 and not pod_ready(i))


func cell_sink_add(i: int) -> void:
	if types[i] == "pod" and not pod_ready(i) and not Supply.wants_battery(self, i):
		load_pods()
	else:
		Supply.load_battery(self, i)


func cell_source_ready(i: int) -> bool:
	return Supply.battery_ready(self, i)


func cell_source_take(i: int) -> bool:
	return Supply.take_battery(self, i) > 0


## Host: a crew member's carried battery goes back to the reactor store
## (crew calls this when someone sits down holding one). True if taken.
func cell_return() -> bool:
	return Supply.return_battery(self) > 0


## Its team is out: it stands without crew, for whoever takes it (vision, 25 Dec).
func left_behind() -> bool:
	return team >= 0 and team <= 3 and arena_node != null and arena_node.has_method("team_out") and arena_node.team_out(team)


func display_name() -> String:
	if left_behind():
		return "Abandoned %s %s" % [Clarity.TEAM_NAMES[team], design.name]
	if team == Finds.TEAM:
		return "Abandoned %s" % design.name   # a galaxy find nobody has claimed
	if FieldPost.is_post(self):
		return FieldPost.NAME
	if str(design.name).begins_with("Practice "):
		return design.name   # a lesson's target: "Pod Practice ship" named two sizes (QA r84)
	if design["class"] == "Base":
		return design.name   # "Outpost", never "Base Outpost"
	if RefitYard.in_yard(self):   # neither the old class nor the new one yet (vision, 29 Dec: "Pod Ranger")
		return "%s, in the yard" % design.name
	return "%s %s" % [design["class"], design.name]


## Two ships of one name in a team are told apart by a number on their marks
## ("Ranger 1", "Ranger 2"; vision, 23 Dec). The host deals it at the spawn
## (name_no), so every screen says the same; it stays for the ship's life.
var name_no := 0


func _no_text() -> String:
	if name_no > 1 or FieldPost.is_post(self):
		return " %d" % name_no
	if name_no == 1 and int(Net.settings.get("teams", 2)) > 2 and team in [0, 1, 2, 3] and not design.get("base", false):
		return " 1"   # each side counts from 1: "star Ranger 1", "bell Ranger 1" (vision, 24 Dec)
	if name_no == 1 and is_instance_valid(arena_node):
		for id in arena_node.ships:
			var o = arena_node.ships[id]
			if o != self and o.alive and o.team == team and o.name_no > 1 and o.design.name == design.name:
				return " 1"
	return ""


func mark_name() -> String:
	if left_behind():
		return "ABANDONED %s %s" % [Clarity.TEAM_NAMES[team], design.name] + _no_text()
	return ("ABANDONED " if team == Finds.TEAM and alive else "") + str(design.name) + _no_text()


func mark_title() -> String:
	return display_name() + _no_text()


func seats() -> Array:
	return design.seats


## Every part of this station is shot away: nobody sits down at it. (The helm of a
## wreck or a base has its own rules.)
func seat_gone(seat: String) -> bool:
	if seat == "helm" or wreck >= 0.0:
		return false
	var any := false
	for i in types.size():
		if seat_of[i] == seat:
			if not part_gone(i):
				return false
			any = true
	return any


## Control room (G answer 28): is `kind` ("doors", "cameras", "drones",
## "scanners", "guns", "mining") run from a MANNED, working, online control
## seat right now? Host and clients (crew is synced).
func control_manned(kind: String) -> bool:
	var a = arena_node
	if a == null or not ("crew" in a):
		return false
	var manned := false
	for p in a.crew:
		if a.crew[p].get("ship", 0) == ship_id and a.crew[p].get("seat", "") == "control":
			manned = true
	if not manned:
		return false
	for i in types.size():
		if Defs.family(types[i]) == "control" and hp[i] > 0.0 and is_online(i) and kind in Defs.MODULES[types[i]].get("controls", []):
			return true
	return false


## Link range in cells of the best working control part that runs `kind`
## (0 = none). For the weapons thread's linked guns / mining lasers.
func control_link_range(kind: String) -> int:
	var best := 0
	for i in types.size():
		if Defs.family(types[i]) == "control" and hp[i] > 0.0 and kind in Defs.MODULES[types[i]].get("controls", []):
			best = maxi(best, int(Defs.MODULES[types[i]].get("link_range", 0)))
	return best


# --- Visuals ------------------------------------------------------------------

var _win: Node3D = null
var _sign: HullSign = null   # its team's shape on its sides (small ships)
var _far_hull: FarHull = null   # solid plating at range on Low and Medium
## The clone tank on the hull of a ship designed without a medbay.
var _tank: Node3D = null
var _rs := {}
var _rs_at := -1000


## What this ship's respawn station shows, for the pictures of it (the medbay's
## bed, the clone tank): Respawn.station_state, asked at most 5 times a second.
func respawn_state() -> Dictionary:
	var now := Time.get_ticks_msec()
	if now - _rs_at >= 200 or _rs.is_empty():
		_rs_at = now
		if arena_node != null and "crew" in arena_node:
			_rs = Respawn.station_state(arena_node, self)
		else:
			var st := Respawn.station(self)
			_rs = {"part": st.part, "why": st.why, "progress": 0.0, "left": -1.0, "waiting": 0}
		if RespawnBed.DEV_STATE.size() == 2 and _rs.why == "":   # --respawn=PROGRESS,WAITING for stills
			# "run" = one person after the other, 8 s each (clips)
			_rs.progress = fmod(Engine.get_physics_frames() / 480.0, 1.0) if RespawnBed.DEV_STATE[0] == "run" else float(RespawnBed.DEV_STATE[0])
			_rs.left = 1.0 if _rs.progress >= 0.0 else -1.0
			_rs.waiting = int(RespawnBed.DEV_STATE[1]) + (1 if _rs.left >= 0.0 else 0)
	return _rs


var _hulk: HulkLook = null   # the ship is a wreck (HulkLook.wear)
var _worn: PackedInt32Array = []   # whose paints each part wears (a taken ship changes them), Art.BARE = none
var _take: TakeLook = null   # being taken: its colours are running out (TakeLook)


func _build_visuals() -> void:
	_worn.resize(types.size())
	_worn.fill(team)
	var team_color: Color = Clarity.glow(team)
	for i in types.size():
		var def: Dictionary = Defs.MODULES[types[i]]
		var node := Node3D.new()
		node.position = cell_pos(i)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = DesignLib.paint_tint(def.color.lerp(team_color, 0.25), design.get("paint", {}), cells[i], types[i])
		mat.vertex_color_use_as_albedo = true   # the model's panel shading
		if not types[i] in ["hull", "armor", "spikes"]:
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # their plates may face down in the model
		if Defs.family(types[i]) in ["helm", "bridge", "command", "reactor", "shield", "thruster"]:
			mat.emission_enabled = true
			mat.emission = def.color * 0.5
		_mats.append(mat)
		# Low-poly part model (assets/, Art): unit cell, scaled to CELL. Child
		# 0 of the node is the hull look that set_cutaway() hides.
		var c: Vector3i = cells[i]
		var part := Art.make_part(types[i], team, mat, Art.part_facing(self, i), sizes[i], true,
			HullSkin.mask_of(self, i), HullSkin.paint_variant(self, i))
		part.root.scale = Vector3.ONE * CELL
		if FarHull.fits(types[i]) and not types[i] in FAR_LAMPS:
			_detail_range(part.root, part.body, Quality.detail_range())
		node.add_child(part.root)
		if NestGuns.wants(design, types[i]):
			part.barrel.add_child(NestGuns.tubes())
		_parts.append(part)
		_barrels.append(part.barrel)
		add_child(node)
		_meshes.append(node)

	_far_hull = FarHull.make(self, Quality.detail_range())
	add_child(_far_hull)

	# Room windows seen from outside (art; crew decides where they are).
	_win = WindowSlots.make(self)
	add_child(_win)
	if Outpost.is_base(self) and "dock" in types:
		_win.add_child(DockLights.make(self))   # rides with the windows
	if BattleStations.has(self):
		_win.add_child(GunLamps.make(self))
	if BattleStations.has(self) and "vault" in types:
		_win.add_child(VaultLid.make(self))
	if PostMast.wants(self):
		add_child(PostMast.make(self))
	_sign = HullSign.make(self)
	if _sign:
		add_child(_sign)
	if Respawn.clone_cockpit(self) or CloneTank.DEV_ALWAYS:
		_tank = CloneTank.make(self)
		if _tank:
			add_child(_tank)

	var sfx: Node3D = load("res://scripts/combat/systems_fx.gd").new()
	sfx.ship = self
	add_child(sfx)
	if "saw" in types:
		SawArt.add(self)
	if "grinder" in types:
		GrinderArt.add(self)
	if "cloak" in types:
		CloakArt.add(self)

	_eye = VisibleOnScreenNotifier3D.new()
	_eye.aabb = AABB(Vector3.ONE * -(radius * 1.5 + 30.0), Vector3.ONE * (radius * 3.0 + 60.0))
	_eye.layers = 0xFFFFF   # whichever layers the camera looks at
	add_child(_eye)

	_shield_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius + 1.0
	sm.height = (radius + 1.0) * 2.0
	_shield_mesh.mesh = sm
	_shield_mat = StandardMaterial3D.new()
	_shield_mat.albedo_color = Color(0.5, 0.4, 1.0, 0.10)
	_shield_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shield_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shield_mesh.material_override = _shield_mat
	_shield_mesh.visible = shield_max > 0.0
	add_child(_shield_mesh)

	_tag = Label3D.new()
	_tag.text = display_name()
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.position = Vector3(0, radius * 0.6 + 2.0, 0)
	_tag.font_size = 64
	_tag.modulate = Clarity.ink(team_color)
	add_child(_tag)

	# Glowing outline around every block; its colour says friend or foe.
	_outline = StandardMaterial3D.new()
	_outline.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_outline.cull_mode = BaseMaterial3D.CULL_FRONT
	_outline.grow = true
	_outline.grow_amount = 0.035
	_ink = null if Quality.low() else _outline
	for m in _mats:
		m.next_pass = _ink


## Graphics Medium/Low: a part's small extras (trim metal, skirts, lights,
## barrel details) stop drawing beyond `reach` metres (FarHull stands in for them) from the camera that
## looks (target cards zoom in, so they keep them). The body, its ink line
## and thruster plumes always draw.
static func _detail_range(n: Node, body: Node, reach: float) -> void:
	if reach <= 0.0 or n is ThrusterPlume or n.is_in_group("part_light") or n.is_in_group("round_aboard"):
		return
	if n is GeometryInstance3D and n != body:
		(n as GeometryInstance3D).visibility_range_end = reach
	for c in n.get_children():
		_detail_range(c, body, reach)


## Someone looks inside this ship (their own, or a scanned enemy): the hull
## blocks give way to the interior, which is the same grid. Decks above
## `deck` are cut away so the camera sees the deck the viewer stands on.
var _cutaway := -999
## Parts whose lamps and shape say at any distance what this ship is (vision 24 Dec).
const FAR_LAMPS := ["probe", "probe2", "mines", "cloak", "lookout"]


## Those lamps follow the part and the ship's power, never who is aboard or sits
## at it: nobody outside learns that from a lamp (vision 24 Dec). A part an
## enemy or a storm switched off is dark before it gets here.
func _far_lamp_lit(i: int) -> bool:
	return types[i] in FAR_LAMPS and wreck < 0.0 and hp[i] > 0.0 and has_power()


var _lamp_power := true


func _far_lamps_follow_power() -> void:
	if has_power() == _lamp_power:
		return
	_lamp_power = has_power()
	if _sign:
		_sign.redraw()
	for i in mini(_mats.size(), types.size()):
		if types[i] in FAR_LAMPS:
			_paint(i)


func set_cutaway(on: bool, deck := 0) -> void:
	# (deck: interior shows decks up to it; the hull is outside-only either way)
	var key := deck if on else -999
	if key == _cutaway or _meshes.is_empty():
		return
	_cutaway = key
	if interior:
		interior.visible = on
		if on:
			interior.show_up_to(deck)
	# The hull is not hidden but moved to a render layer that only the
	# OUTSIDE window sees: you walk in the opened ship, the window shows
	# the real hull taking hits.
	for i in _meshes.size():
		var node: Node3D = _meshes[i]
		node.visible = not _hides(i)
		_set_layers(node, Clarity.LAYER_OUTSIDE if on else 1)
	for plan: Node3D in _plans.values():
		_set_layers(plan, Clarity.LAYER_OUTSIDE if on else 1)
	if has_meta("hole_edge"):
		_set_layers(get_meta("hole_edge"), Clarity.LAYER_OUTSIDE if on else 1)
	if _far_hull:
		_set_layers(_far_hull, Clarity.LAYER_OUTSIDE if on else 1)
	if _hulk:
		_set_layers(_hulk, Clarity.LAYER_OUTSIDE if on else 1)
	if _win:
		_set_layers(_win, Clarity.LAYER_OUTSIDE if on else 1)   # windows ride with the hull
	if _sign:
		_set_layers(_sign, Clarity.LAYER_OUTSIDE if on else 1)
	if _tank:
		_set_layers(_tank, Clarity.LAYER_OUTSIDE if on else 1)
	for big in ["SawArt", "GrinderArt"]:
		if has_node(big):
			LineGhost.swap(get_node(big), on)


static func _set_layers(n: Node, mask: int) -> void:
	if n is VisualInstance3D:
		n.layers = mask
	for c in n.get_children():
		_set_layers(c, mask)


const FRIEND_HULL := Color("2f7cff")
const FRIEND_GLOW := Color("38d0ff")
const ENEMY_HULL := Color("e0281c")
const ENEMY_GLOW := Color("ff4a1c")


## Ships wear their team colour (blue, red, yellow, grey) on every screen.
## A ship changes hands (capture, a claimed find): new team, and every part
## model, hull band, light and interior trim repainted in its colours (the
## models share per-team materials, so swap old team's for the new team's).
func set_team(t: int) -> void:
	var old := team
	team = t
	if old == t:
		return
	if interior and interior.has_method("retint"):
		interior.retint()
	_view_team = -999   # next set_view_team repaints friend/foe looks


## Whose paints it wears: an abandoned find has none left.
func _paints() -> int:
	return Art.BARE if team == Finds.TEAM else team


func set_view_team(my_team: int) -> void:
	if my_team == _view_team or _mats.is_empty():
		return
	if _take == null and team >= 0 and team != Finds.TEAM and _worn.count(Art.BARE) == _worn.size():
		TakeLook.claimed(self)   # somebody took it: his colours run out from the cockpit
	_view_team = my_team
	if _take == null:
		for i in _meshes.size():
			dress(i, _paints(), false)
	FindLook.see(self)
	var glow := Clarity.glow(team)
	# Dark team-hue ink line (art review 2026-12-09): edges and part shapes
	# read, and the bright glow no longer floods the whole silhouette at range.
	_outline.albedo_color = Clarity.hull(team).darkened(0.5)
	_tag.modulate = Clarity.ink(glow)
	for i in _mats.size():
		_paint(i)


## This ship is the one you are aboard (or left on a spacewalk): a lost part
## shows the edges of its box there, since your crew rebuilds it. On any other
## ship it is a hole and nothing else. Never a filled box: against dark space
## it read as solid (vision 24 Dec: what looks solid is solid).
var _view_mine := false


func set_view_mine(on: bool) -> void:
	if on == _view_mine or _mats.is_empty():
		return
	_view_mine = on
	for i in _mats.size():
		if ghost[i]:
			_paint(i)


var _plans := {}   # lost part -> the edges of its box, on your own ship


func _show_plan(i: int) -> void:
	var shown := lost_mark(i) if part_gone(i) and _view_mine and not has_meta("hull_hidden") else 0.0
	var on := shown > 0.0
	if on and _plans.has(i):
		(_plans[i].mesh.surface_get_material(0) as StandardMaterial3D).albedo_color.a = PLAN_EDGE.a * shown
	if _plans.has(i):
		_plans[i].visible = on
		return
	if not on:
		return
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for c: Vector3i in cells_of(i):
		lo = lo.min(Vector3(c))
		hi = hi.max(Vector3(c))
	var half := (hi - lo + Vector3.ONE) * CELL * 0.5 - Vector3.ONE * 0.1
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = PLAN_EDGE
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for axis in 3:
		for k in 4:
			var a := -half
			a[(axis + 1) % 3] *= 1.0 if k & 1 else -1.0
			a[(axis + 2) % 3] *= 1.0 if k & 2 else -1.0
			var b := a
			b[axis] = half[axis]
			im.surface_add_vertex(a)
			im.surface_add_vertex(b)
	im.surface_end()
	var box := MeshInstance3D.new()
	box.name = "Plan%d" % i
	box.mesh = im
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	box.layers = Clarity.LAYER_OUTSIDE if _cutaway != -999 else 1
	add_child(box)
	box.position = cell_pos(i)
	_plans[i] = box


const PLAN_EDGE := Color(0.72, 0.8, 0.9, 0.75)


func _hides(i: int) -> bool:
	return part_gone(i) or CloakArt.hides(self, i) or has_meta("hull_hidden") or (ghost[i] and design.has("places") and FieldPosts.hidden(self, i)) or (ghost[i] and design.has("roof") and Roof.hidden(self, i))


## Part i wears team t's paints from now on (Art.BARE: none, pale steel).
func dress(i: int, t: int, paint := true) -> void:
	if i >= _meshes.size() or _worn[i] == t:
		return
	Art.reteam(_meshes[i], _worn[i], t)
	_worn[i] = t
	if paint:
		_paint(i)


## The team's paint on this ship's gun plates (Art.PADS), as on its hull.
const PAD_DEEP := 0.5
const PAD_RICH := 1.4
const PAD_LIT := 0.22
var _pad_mats: Dictionary = {}
func _pad_paint(hull: Color, t: int) -> StandardMaterial3D:
	if not _pad_mats.has(hull):
		# A step towards the team's light: the blue alone turns violet when it is deep.
		var flag := hull.lerp(Clarity.glow(t), 0.4) if t >= 0 else hull
		var c := DesignLib.paint_tint(Art.part_albedo(flag, Defs.MODULES.hull.color, true), design.get("paint", {}), Vector3i.ZERO, "")
		# Deeper than the hull and matt: the grey gun on it stands clear.
		var m := Art.body_material(Color.from_hsv(c.h, minf(1.0, c.s * PAD_RICH), c.v * PAD_DEEP))
		m.roughness = 0.85
		m.metallic = 0.0
		m.cull_mode = BaseMaterial3D.CULL_DISABLED   # many of these plates face down in their models
		m.emission_enabled = true   # the flag's own colour, whatever colour the star is
		m.emission = flag
		m.emission_energy_multiplier = PAD_LIT
		Art.weather(m)
		_pad_mats[hull] = m
	return _pad_mats[hull]


## What part i's look hangs on: all that _paint, the sign and the far hull read.
func _look_of(i: int) -> int:
	return hash([hp[i], ghost[i], ruin_frac(i), _worn[i], team, _view_team, _view_mine, types[i], _hides(i),
		wreck >= 0.0, ShipSystems.disabled(self, i), is_online(i)])


var _looks: PackedInt64Array = []   # part -> _look_of when it was last painted
var _look_key := 0


## State has come: paint the parts that look different from what was painted
## last. A friend's computer gets the state 30 times a second, nearly always
## the same. What _paint reads belongs in _look_of and in the key here.
func _look_again() -> void:
	var n := mini(_mats.size(), types.size())
	if n == 0:
		return
	for k in hacks:   # their seconds run in place
		for i in hacks[k][5]:
			if i < n and hp[i] > 0.0 and not ghost[i] and ShipSystems.disabled(self, i):
				OffLines.of(self).mark(i)
	var key := hash([online_bits, ion_bytes, hp, ghost, lost, ruin_shown, _worn, team, _view_team, mag_dead, wreck >= 0.0, types, _hacks_shown])
	if key == _look_key and _looks.size() == _mats.size():
		return
	_look_key = key
	for i in n:
		if i >= _looks.size() or _looks[i] != _look_of(i):
			_paint(i)
		elif hp[i] > 0.0 and not ghost[i] and ShipSystems.disabled(self, i):
			OffLines.of(self).mark(i)   # a second hit made it longer
	_far_lamps_follow_power()


## One module's look: team colour, darker when damaged, a black crumpled
## wreck when broken (it stays visible so everyone sees what was lost).
func _paint(i: int) -> void:
	if _looks.size() != _mats.size():
		_looks.resize(_mats.size())
	_looks[i] = _look_of(i)
	if _far_hull:
		_far_hull.mark(i)
	if _sign:
		_sign.mark(i)
	if _hulk:
		_hulk.repainted.call_deferred(i)   # a wreck stays charred, a rebuilt part is bare steel
	var friend := team == _view_team or _view_team < 0
	var hull := Clarity.hull(_worn[i]) if _worn[i] >= 0 else Art.BARE_STEEL
	var base: Color = Defs.MODULES[types[i]].color
	var is_system: bool = types[i] in ["hull", "armor", "spikes"]
	var m := _mats[i]
	var frac := hp[i] / max_hp[i]
	var node := _meshes[i]
	node.visible = not _hides(i)
	var pad: bool = types[i] in Art.PADS
	if pad:
		Art.paint_pad(_parts[i], m)   # knows every state but the sound one
	_show_plan(i)
	HoleEdge.mark(self, i)
	if ghost[i]:
		# Planned, not built: a faint see-through frame in the team colour.
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(hull.lightened(0.4), 0.14)
		m.emission_enabled = false
		m.next_pass = null
		node.scale = Vector3.ONE
		Art.set_damage(node, 1.0)
		if _barrels[i]:
			_barrels[i].visible = false
		return
	m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	if frac <= 0.0:
		Art.set_off(_parts[i], false)
		m.albedo_color = Color(0.07, 0.06, 0.06)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.3, 0.05)
		m.emission_energy_multiplier = 0.15
		m.next_pass = null
		# Broken (FTL): still there, dark; it sags and cracks as it nears
		# destruction (ruin_frac), so you can read it won't last: the crack
		# overlay glows hotter with each step toward breaking off.
		node.scale = Vector3.ONE * (0.8 - 0.12 * ruin_frac(i))
		Art.set_damage(node, 0.0, ruin_frac(i), self)
		Art.set_wrecked(_parts[i], true)
		return
	if ShipSystems.disabled(self, i):
		if _barrels[i]:
			_barrels[i].visible = true
		m.next_pass = _ink
		# ION / EMP / HACK: dead dark at full size, with a thin line that runs
		# down (in crawling dashes for a hack).
		node.scale = Vector3.ONE
		Art.set_wrecked(_parts[i], false)
		Art.set_off(_parts[i], true)
		m.albedo_color = Art.off_material().albedo_color
		m.emission_enabled = false
		OffLines.of(self).mark(i)
		return
	Art.set_off(_parts[i], false)
	if not is_online(i):
		# OFFLINE (no control): lights out, grey and pulled in a little,
		# so it reads as switched off by shape and brightness, not hue.
		node.scale = Vector3.ONE * 0.86
		Art.set_wrecked(_parts[i], false)
		if _parts[i].glow:
			_parts[i].glow.visible = _far_lamp_lit(i)   # lights out
		m.next_pass = _ink
		if Outpost.is_base(self) and ChartTable.is_gun(types[i]):   # plainly dark: a raider sees which guns are left
			Art.set_off(_parts[i], true)
		m.albedo_color = hull.lerp(Color(0.3, 0.31, 0.34), 0.75).darkened(0.35)
		m.emission_enabled = false
		return
	node.scale = Vector3.ONE
	Art.set_wrecked(_parts[i], false)
	if types[i] in FAR_LAMPS and _parts[i].glow:
		_parts[i].glow.visible = _far_lamp_lit(i)
	Art.set_damage(node, frac, -1.0, self)
	if _worn[i] == Art.BARE:   # being taken (TakeLook)
		m.next_pass = _ink
		m.albedo_color = Art.BARE_STEEL.darkened(0.55 * (1.0 - frac))
		m.emission_enabled = false
		return
	m.next_pass = _ink
	m.albedo_color = DesignLib.paint_tint(Art.part_albedo(hull, base, is_system), design.get("paint", {}), cells[i], types[i]).darkened(0.55 * (1.0 - frac))
	if pad:
		Art.paint_pad(_parts[i], _pad_paint(hull, _worn[i]))
	m.emission_enabled = true
	m.emission = hull
	# Faint self-light only: real light and shadow shape the hull; team lights
	# come from the glow meshes (art review 2026-12-09: emission flattened ships).
	m.emission_energy_multiplier = 0.06


func _flash_module(i: int) -> void:
	if Time.get_ticks_msec() < int(get_meta("blast_until", 0)):
		return   # an antimatter blast struck all of it at once: a whole ship in white is a flash
	var m := _mats[i]
	if hp[i] <= 0.0:
		return
	# It lights up as the hit's own flash dies, not in the same frame: four parts
	# of a near hull and four flashes at once lit too much of the view.
	var tw := create_tween()
	tw.tween_property(m, "emission", Color(1.0, 0.95, 0.8), 0.13)
	tw.parallel().tween_property(m, "emission_energy_multiplier", 2.5, 0.13).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(m, "emission_energy_multiplier", 0.35, 0.35)
	tw.tween_callback(_paint.bind(i))


## "Thrusters 3/5  Guns 4/6 ..." for panels.
func parts_summary() -> String:
	var n := {}   # family -> [working, all]
	for i in types.size():
		var c: Array = n.get_or_add(Defs.family(types[i]), [0, 0])
		c[0] += int(hp[i] > 0.0)
		c[1] += 1
	var out := []
	for g in SUMMARY:
		var ok := 0
		var total := 0
		for f in SUMMARY[g]:
			if n.has(f):
				ok += n[f][0]
				total += n[f][1]
		if total > 0:
			out.append("%s %d/%d" % [g, ok, total])
	return "  ".join(out)


const SUMMARY := {"Cockpit": Defs.BRAINS, "Reactor": ["reactor"], "Thrusters": ["thruster"],
	"Guns": ["laser", "cannon", "rocket", "ion", "emp", "stunner", "halberd", "aperture", "tractor", "firebomb", "breachbomb", "probe", "probe2"], "Jump": ["jump", "jump_l"], "Shield": ["shield"], "PD": ["pd"], "Medbay": ["medbay"]}


## 0..1 charge of the weapons in a seat group (1 = volley ready).
func seat_charge(seat: String) -> float:
	var best := 0.0
	var any := false
	for i in types.size():
		if hp[i] > 0.0 and Defs.MODULES[types[i]].has("weapon") and ControlLinks.gun_seat(self, i, control_guns) == seat and is_online(i):
			any = true
			best = maxf(best, charges[i] if i < charges.size() else 1.0)
	return best if any else 0.0


## 0..1 charge of the slowest working weapon in a seat: 1 = the full volley is ready.
func seat_full_charge(seat: String) -> float:
	var low := 1.0
	var any := false
	for i in types.size():
		if hp[i] > 0.0 and Defs.MODULES[types[i]].has("weapon") and ControlLinks.gun_seat(self, i, control_guns) == seat and is_online(i):
			any = true
			low = minf(low, charges[i] if i < charges.size() else 1.0)
	return low if any else 0.0


## Synced in place of :position / :quaternion. The host sends the tick
## transform (Smooth.tick_xf, never a drawn in-between); a client keeps the
## arrival in net_p / net_q and Smooth draws the ship between arrivals.
var net_p := Vector3.ZERO
var net_q := Quaternion.IDENTITY
var net_dirty := false
var net_pos: Vector3:
	get:
		return Smooth.tick_xf(self).origin
	set(v):
		net_p = v
		net_dirty = true
		if not Smooth.on or not Smooth.has_trail(self):
			position = v
var net_quat: Quaternion:
	get:
		return Smooth.tick_xf(self).basis.get_rotation_quaternion()
	set(v):
		net_q = v
		net_dirty = true
		if not Smooth.on or not Smooth.has_trail(self):
			quaternion = v


func _build_sync() -> void:
	var sync := MultiplayerSynchronizer.new()
	var cfg := SceneReplicationConfig.new()
	for p in [":net_pos", ":net_quat", ":shield_hp", ":alive", ":aim_gun1", ":aim_gun2", ":aim_gun3", ":aim_gun4", ":aim_control", ":control_guns", ":fuel", ":target_id", ":target_module", ":charge_bytes", ":fires", ":breaches", ":oxygen", ":shield_power", ":store_bytes", ":air_bytes", ":door_bytes", ":door_work", ":pod_loaded", ":pods_out", ":shield_arc_hp", ":reboot_bytes", ":online_bits", ":cp_mode", ":crew_aboard", ":cp_used", ":helm_manned", ":helm_mode", ":helm_face", ":hold_range", ":hold_set",
			":ion_bytes", ":stun_bytes", ":hacks", ":jump_charge", ":jump_note", ":jump_kind", ":cruise", ":cruise_state", ":boosting", ":shift_boost", ":boost_rest", ":boost_empty", ":stowed", ":saws", ":cloak", ":cloak_t", ":cloak_seen", ":cloak_by", ":cloak_lock", ":hold_left", ":beam_rest", ":tractor_on", ":tractor_push", ":tractor_mod", ":hook_on", ":hook_mod", ":hook_len", ":reeling", ":hook_strain", ":shield_heat", ":shield_heat_arc", ":array_on", ":array_mod",
			":array_heat", ":doors_part", ":doors_t", ":doors_bow", ":seed_part", ":seed_t", ":array_locked", ":array_end", ":battle_left", ":loading_in", ":system", ":drones_down", ":wreck", ":charge_hold", ":wind", ":charges_off", ":house_drones", ":drone_rack", ":bot_out", ":shots_saved", ":crew_drones", ":drones_lost", ":hand_seats", ":crew_jobs", ":hand_foe", ":bots_left", ":manned_seats", ":helm_empty_for", ":auto_state", ":auto_lost", ":auto_name", ":crew_hp", ":crew_back"]:
		cfg.add_property(NodePath("." + p))
	sync.replication_config = cfg
	sync.replication_interval = 1.0 / 30.0
	add_child(sync)
	Net.make_room_for(types.size())


var _prev_pos := Vector3.ZERO
## Space-local stage C (specs/system-local-coords.md): positions are float32,
## so far from a system's centre a slow ship's step rounds away (a 1.5 m/s
## creep froze at 1,000 km). The rounding left over each tick is kept and
## added to the next step (GDScript floats are 64-bit), so a ship's average
## speed is exact at any distance on the stock signed runtime.
var _carry := Vector3.ZERO

## A strange warhead lies in its cradle only while one is loaded, on every screen
## and with the power off too: it is a thing, not a lamp.
func _show_rounds() -> void:
	for i in _parts.size():
		if _parts[i].get("round"):
			_parts[i].round.visible = hp[i] > 0.0 and not ghost[i] and Supply.shots_left(self, i).x > 0


func _carried(step: Vector3) -> Vector3:
	var wx: float = position.x + step.x + _carry.x
	var wy: float = position.y + step.y + _carry.y
	var wz: float = position.z + step.z + _carry.z
	var p := Vector3(wx, wy, wz)
	_carry = Vector3(wx - p.x, wy - p.y, wz - p.z)
	return p


## Per seat: [guns that can fire at the seat's aim now, guns of the seat]
## (Gunnery.bearing), refreshed a few times a second on every peer, for the
## "3/4 guns in arc" readout.
var bearing := {}
var _bearing_t := 0.0


func _process(delta: float) -> void:
	if _view_mine:
		for i: int in lost_at:
			_show_plan(i)
	_bearing_t -= delta
	if _bearing_t <= 0.0:
		_show_rounds()
	if _bearing_t <= 0.0 and alive:
		_bearing_t = 0.25
		for seat in seats():
			var b := Gunnery.bearing(self, seat)
			bearing[seat] = [b.x, b.y]
	# Clients only get positions: estimate velocity for lead markers.
	if not multiplayer.is_server() and delta > 0.0:
		velocity = velocity.lerp((position - _prev_pos) / delta, clampf(delta * 6.0, 0.0, 1.0))
	_prev_pos = position
	# Directional shields draw their own arcs (clarity_fx.gd), not a bubble.
	var bubble := shield_hp > 1.0 and alive and shield_mods.is_empty()
	if _shield_mesh.visible != bubble:
		_shield_mesh.visible = bubble
	if shield_max > 0.0:
		_shield_mat.albedo_color.a = 0.02 + 0.06 * shield_hp / shield_max
	var on_view := seen()
	for i in _barrels.size():
		var b: Node3D = _barrels[i]
		if b == null or not on_view:
			continue
		if types[i] == "lookout":   # nobody aims it: it looks left, waits, looks right
			var sees: bool = hp[i] > 0.0 and is_online(i) and has_power()
			var eyes: Node3D = b.get_node_or_null("Glow")
			if eyes:
				eyes.visible = sees
			if sees:
				b.rotation = Vector3(0, 1.0 * clampf(1.5 * sin(Defs.game_time() * 0.45), -1.0, 1.0), 0)
			continue
		_turn_barrel(i, b, delta)


## A barrel tracks the seat's aim only inside its firing arc; out of arc it
## rests along its facing, so it never looks like it can shoot there. A base's
## gun that is switched off follows nobody: it sinks back to that rest, so
## raiders see which guns fell silent with the command deck (vision 29 Dec).
func _turn_barrel(i: int, b: Node3D, delta: float) -> void:
	var local := Gunnery.gun_dir(self, i)
	var off: bool = design.get("base", false) and not switched_on(i)
	var aim := Vector3.ZERO if off else _aim_for(seat_of[i])
	if aim != Vector3.ZERO:
		var dir := Gunnery.fire_dir(self, i, aim.normalized())
		if Gunnery.in_arc(self, i, dir):
			local = (global_basis.inverse() * dir).normalized()
	if local.length() > 0.1:
		var to := Basis.looking_at(local, Vector3.UP if absf(local.dot(Vector3.UP)) < 0.98 else Vector3.BACK)
		b.basis = b.basis.orthonormalized().slerp(to, clampf(delta * 3.0, 0.0, 1.0)) if off else to


func _aim_for(seat: String) -> Vector3:
	match seat:
		"gun1": return aim_gun1
		"gun2": return aim_gun2
		"gun3": return aim_gun3
		"gun4": return aim_gun4
		"control": return aim_control
		"helm": return -global_basis.z
	return Vector3.ZERO


# --- Module state -------------------------------------------------------------

## Best working, online scanner on board (0 = none).
func scan_tier() -> int:
	var best := 0
	for i in types.size():
		if hp[i] > 0.0 and is_online(i):
			best = maxi(best, int(Defs.MODULES[types[i]].get("scan_tier", 0)))
	return best


## What my scanners see inside t now, my locked enemy: 0 nothing, 1 rooms, 2 people
## too. One rule for the picture and for the word aboard the ship looked into.
func looks_inside(t: Node) -> int:
	if not alive or t == null or not t.alive or t.team == team or target_id != t.ship_id or system != t.system \
			or global_position.distance_to(t.global_position) > Defs.SCAN_RANGE:
		return 0
	return scan_tier()


## Ship-local centre of module i in metres.
## Centre of module i's footprint, ship-local metres.
func cell_pos(i: int) -> Vector3:
	return (Vector3(cells[i]) + Vector3(sizes[i] - Vector3i.ONE) * 0.5) * CELL


## Every cell module i covers.
## Gap between two parts in cells: the distance between their nearest cells
## (0 = the same part). Blasts and EMP use it, so a big room's neighbours
## count as neighbours wherever they touch it.
func cell_gap(i: int, j: int) -> float:
	if sizes[i] == Vector3i.ONE and sizes[j] == Vector3i.ONE:
		return Vector3(cells[i] - cells[j]).length()
	var best := INF
	for a in cells_of(i):
		for b in cells_of(j):
			best = minf(best, Vector3(a - b).length())
	return best


## Storage rooms (G Q6): [{"id": zone, "cells": [module indices]}], each a
## group of touching cargo cells with one zone id (economy: one kind each).
func storage_zones() -> Array:
	var ents := []
	var mods := []
	for i in types.size():
		if types[i] == "cargo":
			ents.append(["cargo", cells[i].x, cells[i].y, cells[i].z, zone_of[i] if i < zone_of.size() else "", "", 0, false])
			mods.append(i)
	var out := []
	var k := 0
	for g in DesignLib.storage_zones(ents):
		var ids := []
		for j in g:
			ids.append(mods[j])
		var zid: String = ents[g[0]][4]
		out.append({"id": "%s%d" % [zid if zid != "" else "auto", k], "cells": ids})
		k += 1
	return out


func cells_of(i: int) -> Array:
	var out := []
	var sz := sizes[i]
	for dx in sz.x:
		for dy in sz.y:
			for dz in sz.z:
				out.append(cells[i] + Vector3i(dx, dy, dz))
	return out


func module_alive(i: int) -> bool:
	return hp[i] > 0.0


func count_alive(type: String) -> int:
	return _alive_counts().get(type, 0)


## Perf: living parts per type and family, rebuilt only when hp or types
## change (hashes are native and cheap; this is called many times a tick).
var _alive_key := 0
var _alive_memo := {}
var _family_key := 0
var _family_memo := {}

func _alive_counts() -> Dictionary:
	var key := hash(hp) ^ (hash(types) * 31) ^ types.size()
	if key != _alive_key or _alive_memo.is_empty() and not types.is_empty():
		_alive_key = key
		_alive_memo = {}
		var mask := PackedByteArray()
		mask.resize(types.size())
		for i in mini(types.size(), hp.size()):
			if hp[i] > 0.0:
				mask[i] = 1
				var t := types[i]
				_alive_memo[t] = _alive_memo.get(t, 0) + 1
				var f := Defs.family(t)
				if f != t:
					_alive_memo[f] = _alive_memo.get(f, 0) + 1
		_alive_sig = hash(mask) ^ (hash(types) * 31)
	return _alive_memo


## Changes whenever a part dies, comes back or the part list changes (not on
## mere damage): a cache key for layouts that only care what is alive.
var _alive_sig := 0

func alive_sig() -> int:
	_alive_counts()
	return _alive_sig


## Perf: which parts are of a kind that is asked for many times a tick, by index and
## in order. Only what the part list itself says, so a hit, a mend, an empty battery or
## an ion hit changes nothing here: whoever asks looks at hp, is_online and store
## himself, on the host as on a joined computer.
## "weapon", "bomb", "stun", "boost" (pushes harder while boosting), "scan", "power"
## (makes energy), a family ("booster", "cargo") or "=type" for one exact type.
var _of_key := 0
var _of := {}

func parts_of(what: String) -> PackedInt32Array:
	var key := hash(types)
	if key != _of_key:
		_of_key = key
		_of = {}
	var got = _of.get(what)
	if got == null:
		got = PackedInt32Array()
		for i in types.size():
			if _is_a(types[i], what):
				got.append(i)
		_of[what] = got
	return got


static func _is_a(t: String, what: String) -> bool:
	if what.begins_with("="):
		return t == what.substr(1)
	var d: Dictionary = Defs.MODULES.get(t, {})
	match what:
		"weapon":
			return str(d.get("weapon", "")) != ""
		"bomb":
			return Defs.WEAPONS.get(str(d.get("weapon", "")), {}).has("turns")
		"stun":
			return bool(Defs.WEAPONS.get(str(d.get("weapon", "")), {}).get("stun", false))
		"boost":
			return Defs.family(t) == "booster" or Defs.family(t) == "thruster" and float(d.get("boost", 0.0)) > 1.0
		"scan":
			return int(d.get("scan_tier", 0)) > 0
		"power":
			return d.has("power_out")
	return Defs.family(t) == what


## 1 for each part the trigger loop in simulate() has work with: guns, point
## defence, wards and mine racks. The rest only counts its rest time down.
var _acts_key := 0
var _acts := PackedByteArray()

func _acting() -> PackedByteArray:
	var key := hash(types)
	if key != _acts_key or _acts.size() != types.size():
		_acts_key = key
		_acts = PackedByteArray()
		_acts.resize(types.size())
		for i in types.size():
			var d: Dictionary = Defs.MODULES[types[i]]
			if d.has("weapon") or d.has("ward") or d.has("mine_rack") or d.has("point_defense"):
				_acts[i] = 1
	return _acts


## True if the ship has any part of this family, alive or not.
func has_family(type: String) -> bool:
	var key := hash(types) ^ types.size()
	if key != _family_key or _family_memo.is_empty() and not types.is_empty():
		_family_key = key
		_family_memo = {}
		for t in types:
			_family_memo[t] = true
			_family_memo[Defs.family(t)] = true
	return _family_memo.has(type)


## Full strength of shield arc a (its generator's size).
func arc_max(a: int) -> float:
	if a < 0 or a >= shield_mods.size():
		return Defs.MODULES.shield.shield_hp
	return float(Defs.MODULES[types[shield_mods[a]]].shield_hp)


## The reactor runs (life support, shields and guns need it).
func has_power() -> bool:
	return count_alive("reactor") > 0


func nearest_module(local_pos: Vector3, max_dist: float) -> int:
	var best := -1
	var best_d := max_dist
	for i in cells.size():
		var d := cell_pos(i).distance_to(local_pos - Vector3(0, 0.9, 0))
		if d < best_d:
			best_d = d
			best = i
	return best


## by_team: whose crew mends it (matters aboard a wreck, which anyone may rebuild).
func heal_module(i: int, amount: float, by_team := -1) -> void:
	# Lost (destroyed, broken-off) parts are not rebuilt mid battle (G).
	if part_gone(i) and battle_left > 0.0:
		return
	# Economy: rebuilding a destroyed or ghost part costs its recipe once.
	# Broken parts are fixed by hand for free; destroyed ones need materials.
	if ghost[i] and Economy.current and not Economy.current.allow_rebuild(self, i, by_team):
		return
	amount *= FieldPost.mend_worth(self, i)
	var rate := amount if hp[i] > 0.0 else amount * 0.4
	if hp[i] <= 0.0 and ruin.size() == types.size():
		ruin[i] = 0.0
	if hp[i] < max_hp[i]:
		set_module_hp.rpc(i, minf(max_hp[i], hp[i] + rate))


## The hull number everybody reads: what is left of the ship as it was built.
## A lost part counts as nothing (vision 24 Dec: it said 90 % with a third of
## the ship gone); one that was never built does not count at all.
func health_fraction() -> float:
	return _hull(true)


## How whole the parts are that are still there. For the rules that were made
## with it: a ship breaks up below 0.35 of it, a wreck is taken from there on,
## bots flee by it. Never shown as "hull".
func rest_fraction() -> float:
	return _hull(false)


## A ship under work: every room lost counts against at least this share of the
## finished ship, so with two of 23 rooms standing one storage cell no longer
## ends it (QA, 29 Dec). But never against more than WORK_LAST times what has
## stood: when nine tenths of that are gone the ship ends, however little it was
## (else the yard waits, nobody can end it, and both sides stand there).
const WORK_HULL := 0.5
const WORK_LAST := 1.4

func _hull(count_lost: bool) -> float:
	var total := 0.0
	var cur := 0.0
	var gone := 0.0
	var planned := 0.0   # what the yard still has to build
	for i in hp.size():
		if not ghost[i]:
			total += max_hp[i]
			cur += hp[i]
		elif part_gone(i):
			gone += max_hp[i]
		else:
			planned += max_hp[i]
	var all := total + gone
	var share := cur / (all if count_lost else total) if total > 0.0 else 0.0
	if planned > 0.0:
		if all <= 0.0:
			return 1.0   # the yard has not begun yet
		var of := maxf(all, minf(WORK_HULL * (all + planned), WORK_LAST * all))
		share = (of - all + cur) / of
	return share


var raising := {}    # part that never stood and is not whole yet: no alarm for it while the yard builds
var broke_at := {}   # part -> game time it last broke
var arm_raised := {}   # broken part -> game time the dock's arm put it back (host)

@rpc("authority", "call_local", "reliable")
func set_module_hp(i: int, value: float) -> void:
	var hurt := value < hp[i]
	if hurt and value <= 0.0 and alive and not ghost[i] and arena_node:
		arena_node.part_broke(self, i)
		broke_at[i] = Defs.game_time()
	hp[i] = value
	if hurt or value >= max_hp[i]:
		raising.erase(i)
	if value > 0.0 and ruin_shown.size() == types.size():
		ruin_shown[i] = 0
	if value > 0.0 and ghost[i]:
		ghost[i] = 0  # The crew built it.
		if value < max_hp[i] and not (i < lost.size() and lost[i]):
			raising[i] = true
		if i < design.cells.size():
			design.cells[i][7] = false   # from now on it is part of the design (a medbay counts, Respawn)
		if i < lost.size():
			lost[i] = 0
	if hurt:
		hit_time[i] = Time.get_ticks_msec() / 1000.0
	if i < _mats.size():
		_paint(i)
		if hurt:
			_flash_module(i)
		_far_lamps_follow_power()


# --- Host simulation ------------------------------------------------------------

func _step_shields(delta: float) -> void:
	# Shields: each generator's arc regenerates on its own after a pause,
	# only with the reactor running and shield power in the bank.
	var shields_on := has_power()
	shield_max = 0.0
	var total := 0.0
	for a in shield_mods.size():
		var amax: float = arc_max(a)
		var sdef: Dictionary = Defs.MODULES[types[shield_mods[a]]]
		if hp[shield_mods[a]] <= 0.0 or not shields_on or not is_online(shield_mods[a]):
			shield_arc_hp[a] = 0.0
			continue
		shield_max += amax
		_arc_delay[a] -= delta
		var rb: int = clampi(ceili(_arc_delay[a]), 0, 255) if shield_arc_hp[a] <= 0.0 else 0
		if reboot_bytes.size() != shield_mods.size():
			reboot_bytes.resize(shield_mods.size())
		if reboot_bytes[a] != rb:
			reboot_bytes[a] = rb
		if _arc_delay[a] <= 0.0 and shield_arc_hp[a] < amax:
			# Regeneration spends the generator's own battery (Supply).
			var regen: float = Supply.shield_draw(self, shield_mods[a], minf(float(sdef.regen) * delta, amax - shield_arc_hp[a]))
			shield_arc_hp[a] = minf(amax, shield_arc_hp[a] + regen)
		total += shield_arc_hp[a]
	shield_hp = total


func simulate(delta: float, arena: Node) -> void:
	if not alive:
		return
	var helm: Dictionary = inputs.get("helm", {})
	if ShipSystems.stunned(self, "helm"):
		helm = {}
	_step_boost(helm, delta, arena)
	var mass := float(total_cells)
	var thrusters := turn_thrusters()
	var can_steer := ShipSystems.brains_working(self) > 0
	var thrust := 0.0
	for e in _thruster_list():
		var i: int = e[0]
		if hp[i] > 0.0 and not ShipSystems.disabled(self, i) and Supply.has_charge(self, i):
			thrust += e[1]
	var smult: float = ShipSystems.speed_mult(self, arena)
	var accel := thrust / mass * 6.0 * smult
	# Cosmoteer: each thruster pushes one way. Forward acceleration comes from
	# the thrusters pushing forward; other directions from theirs, never less
	# than Defs.RCS_FLOOR of forward (manoeuvring jets).
	var by_dir := thrust_by_dir()
	var fwd: float = by_dir.get(Vector3i(0, 0, -1), 0.0)
	var scale := 6.0 * smult / mass
	_acc_dir.clear()
	for d in DesignLib.FACING_DIRS.values():
		var di := Vector3i(d)
		_acc_dir[di] = maxf(by_dir.get(di, 0.0), fwd * Defs.RCS_FLOOR) * scale
	if Defs.DIRECTIONAL_THRUST:
		accel = fwd * scale if fwd > 0.0 else Defs.DRIFT_ACCEL
	fwd_accel = accel
	# A ram's run-in is committed: it goes where it was aimed.
	var ram_run := ShipSystems.ram_committed(self)
	if ram_run:
		for d in _acc_dir:
			if d != Vector3i(0, 0, -1):
				_acc_dir[d] *= Defs.RAM_RUN_SIDE
	var piloted := false
	var v_before := velocity
	var w_before := ang_velocity
	# Bases are ships without thrusters: anchored, they never move or turn.
	if not has_family("thruster"):
		can_steer = false
		velocity = Vector3.ZERO
		ang_velocity = Vector3.ZERO
	if helm.has("pilot") and not helm.has("auto"):
		if not auto_kept.is_empty():
			if helm.get("lock", false) and lock_ok(arena) and target_id == auto_kept[0]:
				hold_range = auto_kept[1]
				hold_set = auto_kept[2]
			auto_kept = []
		# Autopilot (G 2026-12-09): cockpit only, two behaviours. Locked on:
		# hold the current distance (and the pilot's pose). Otherwise: hold
		# the current movement. Nothing else; it never shoots.
		if helm.get("lock", false) and lock_ok(arena):
			autopilot = {"pilot": 1, "lock": true, "auto": 1, "face": helm.get("face", Vector3.ZERO), "move": Vector3.ZERO}
		else:
			autopilot = {"auto": 1, "hold_vel": velocity}
	if can_steer and helm.has("hold_vel"):
		_thrust_toward(helm.hold_vel, delta, accel)
		ang_velocity = ang_velocity.move_toward(Vector3.ZERO, Defs.ANGULAR_DAMPING * delta * maxf(ang_velocity.length(), 0.2))
		piloted = true
	elif helm.has("drift"):
		# Nobody at the helm and no energy in the cockpit: it goes on as it was.
		ang_velocity = ang_velocity.move_toward(Vector3.ZERO, Defs.ANGULAR_DAMPING * delta * maxf(ang_velocity.length(), 0.2))
		piloted = true
	elif can_steer and helm.has("pilot"):
		piloted = _pilot(helm, delta, accel, thrusters, mass, arena)
	elif can_steer and not helm.is_empty():
		var move: Vector3 = helm.get("move", Vector3.ZERO)
		if ram_run:
			move = Vector3(move.x * Defs.RAM_RUN_SIDE, move.y * Defs.RAM_RUN_SIDE, move.z if move.z < 0.0 else move.z * Defs.RAM_RUN_SIDE)
		velocity += global_basis * move.limit_length(1.0) * accel * delta
		var turn: Vector3 = helm.get("turn", Vector3.ZERO) * (Defs.RAM_RUN_TURN if ram_run else 1.0)
		var turn_rate := Defs.BASE_TURN * clampf(float(thrusters) / 3.0, 0.2, 1.0) * (12.0 / maxf(mass, 12.0)) ** 0.5
		if Supply.helm_dry(self):
			turn_rate *= Supply.HELM_DRY_TURN
		ang_velocity += turn.limit_length(1.0) * turn_rate * 4.0 * delta
	# Thrusters burn battery in proportion to how hard the helm pushed them.
	if accel > 0.0 and delta > 0.0:
		var usage := (velocity - v_before).length() / (accel * delta) + (ang_velocity - w_before).length() / (Defs.BASE_TURN * 4.0 * delta)
		# Pilot away on autopilot: "demands slightly more energy" (G).
		Supply.thrust_drain(self, clampf(usage, 0.0, 1.0) * (Defs.AUTOPILOT_ENERGY if helm.has("auto") else 1.0) * (Defs.BOOST_DRAIN_MULT if boosting else 1.0), delta, Skill.lasts(self, "helm") if boosting else 1.0)
	if not piloted:
		# Near a black hole nothing slows a falling ship (galaxy sets "free_fall").
		if not has_meta("free_fall"):
			velocity = velocity.move_toward(Vector3.ZERO, Defs.DAMPING * delta * velocity.length())
		ang_velocity = ang_velocity.move_toward(Vector3.ZERO, Defs.ANGULAR_DAMPING * delta * maxf(ang_velocity.length(), 0.2))
	_cruise_bleed(accel / smult if smult > 0.001 else accel, arena, delta)
	# Place and turn in one write: each write goes through every node of the ship.
	var turned := basis * Basis(Vector3.RIGHT, ang_velocity.x * delta) * Basis(Vector3.UP, ang_velocity.y * delta) * Basis(Vector3.FORWARD, ang_velocity.z * delta)
	turned = Basis(turned.get_rotation_quaternion().normalized()) * Basis.from_scale(turned.get_scale())
	var place := Transform3D(turned, _carried(velocity * delta))
	if place != transform:
		transform = place

	_step_shields(delta)
	# Star heat level for the sheen/HUD (heat arrives in 0.25 s chunks).
	_heat_rate = lerpf(_heat_rate, _heat_acc / maxf(delta, 0.001), 1.0 - exp(-delta * 1.5))
	_heat_acc = 0.0
	if _heat_rate < 0.5:
		shield_heat = 0.0
		shield_heat_arc = -1
	elif shield_heat_arc >= 0 and shield_heat_arc < shield_mods.size():
		shield_heat = snappedf(_heat_rate / maxf(float(Defs.MODULES[types[shield_mods[shield_heat_arc]]].regen), 1.0), 0.02)

	# Aim and weapons.
	control_guns = control_manned("guns")
	for g in ["gun1", "gun2", "gun3", "gun4", "control"]:
		var gi: Dictionary = inputs.get(g, {})
		if gi.has("aim") and not ShipSystems.stunned(self, g):
			set("aim_" + g, gi.aim)
	if not has_power():
		return
	var spread := helm_scatter()
	# Seats that clicked since last tick fire every charged weapon they own.
	var volley_seats := []
	for seat in seats():
		var inp: Dictionary = inputs.get(seat, {})
		if not inp.has("volley") or ShipSystems.stunned(self, seat):
			continue   # nobody clicks here; or the click waits until the stun wears off
		var v: int = inp.volley
		var hand: int = inp.get("by", 0)   # whose clicks these are (submit_input), 0 = a bot's
		# Who sits down brings the count of their last seat along: that is no click.
		# (A count that fell belongs to a new match.)
		if v != _last_volley.get(seat, 0) if hand == 0 else v > int(_clicks.get(hand, 0)):
			volley_seats.append(seat)
		if hand == 0:
			_last_volley[seat] = v
		else:
			_clicks[hand] = v
	volley_seats = Cloak.hold_fire(self, volley_seats, arena)
	BattleStations.on(self, arena)   # a base keeps its watch while its guns are silent too
	if charges.size() != types.size():
		charges.resize(types.size())
	var acts := _acting()
	for i in types.size():
		if acts[i] == 0:
			if cooldown[i] != 0.0:
				cooldown[i] = maxf(0.0, cooldown[i] - delta)
			continue
		cooldown[i] = maxf(0.0, cooldown[i] - delta)
		var def: Dictionary = Defs.MODULES[types[i]]
		if not is_online(i):
			# No control: the system is off. Guns lose their charge.
			if def.has("weapon"):
				var full: float = Defs.WEAPONS[def.weapon].charge
				cooldown[i] = minf(full, cooldown[i] + full * Defs.CP_OFFLINE_DRAIN * delta)
				charges[i] = 1.0 - cooldown[i] / full
			continue
		if def.has("weapon"):
			var w0: Dictionary = Defs.WEAPONS[def.weapon]
			charges[i] = maxf(0.0, 1.0 - cooldown[i] / (w0.charge * (Defs.HELM_COOLDOWN_MULT if seat_of[i] == "helm" else 1.0)))   # a share is never below zero
		var gseat := ControlLinks.gun_seat(self, i, control_guns) if def.has("weapon") else seat_of[i]
		if array_on and array_mod == i and gseat in volley_seats:
			array_on = false   # a click on a burning beam array switches it off
			continue
		if def.has("ward"):
			charges[i] = 1.0 - cooldown[i] / Defs.WARD_RECHARGE
		if def.has("mine_rack"):
			charges[i] = 1.0 - cooldown[i] / Mines.COOLDOWN
		if hp[i] <= 0.0 or cooldown[i] > 0.0:
			continue
		if doors_part == i:
			continue   # its doors stand open for a warhead
		if def.has("point_defense"):
			if Cloak.quiet(self):
				continue   # it would give the ship away
			cooldown[i] = arena.point_defense(self, i)
			continue
		if not def.has("weapon") or not gseat in volley_seats:
			continue
		var seat := gseat
		if Warhead.armed(self, i):
			Warhead.open(self, i, seat, arena)
			continue
		var w: Dictionary = Defs.WEAPONS[def.weapon]
		var muzzle_local := cell_pos(i)
		var dir: Vector3 = Gunnery.fire_dir(self, i, _aim_for(seat).normalized())
		if seat == "control":
			dir = ControlLinks.dir_of(self, i, int(inputs[seat].get("eye", -1)), dir, float(inputs[seat].get("reach", 0.0)))
		dir = _assist(dir, global_transform * muzzle_local, w, Defs.HELM_AIM_ASSIST if seat == "helm" else Defs.AIM_ASSIST, arena, seat if w.has("effect") else "", person_aims(seat, arena), Gunnery.by_nose(self, i))
		# Firing arcs (Cosmoteer): out of its cone, or with one of our own
		# parts in the line of fire, the gun holds its fire and its charge.
		if Gunnery.can_bear(self, i, dir) != "":
			continue
		if w.has("turns") and inputs.get(seat, {}).get("hold_bomb", false):
			continue
		if w.get("effect", "") == "hack" and inputs.get(seat, {}).get("hold_probe", false):
			continue   # a bot keeps the probe while a shield would throw it off
		var probe: int = ShipSystems.hack_pulse(self, arena) if w.get("effect", "") == "hack" else ShipSystems.NO_PROBE
		if probe != ShipSystems.NO_PROBE:
			# A probe of ours is already on the enemy: this click switches it on.
			if probe == ShipSystems.PULSED:
				cooldown[i] = w.charge
			continue
		if w.get("effect", "") == "hook" and hook_on == "" and Saws.spent(self):
			continue   # the arm is gone: the click that fires its lasers must not tie it to the enemy it runs from
		# A hook already biting: a player's next shot lets go (bots hold on).
		if w.get("effect", "") == "hook" and hook_on != "":
			if arena._has_human(ship_id):
				ShipSystems.hook_release(self, arena, "let go")
				cooldown[i] = 1.0
			continue
		# Empty battery or magazine: the gun keeps its charge until refilled.
		if not Supply.can_fire(self, i):
			continue
		if w.has("kind"):
			# Beams, beam arrays and tractors act at once, no projectile.
			if w.kind == "beam":
				if not _wind_t.has(i):
					_wind_t[i] = Defs.HALBERD_WIND   # the cut comes when it is wound up (ShipSystems._step_wind)
				continue
			if ShipSystems.fire_special(self, i, dir, arena):
				cooldown[i] = w.charge
				Supply.use(self, i)
			continue
		cooldown[i] = w.charge * (Defs.HELM_COOLDOWN_MULT if seat == "helm" else 1.0) * BattleStations.volley(self, i, arena)
		var dense := FabGear.spend(self, i)
		var work: bool = GunCut.works(arena, self, i, dir)   # ore, not a fight
		var src := Supply.source_of(self, i)
		var had: float = store[src] if src >= 0 else 0.0
		if not dense:
			Supply.use(self, i)
			if work and src >= 0:
				store[src] = lerpf(had, store[src], GunCut.BATTERY)
		if not work:
			last_fired = Defs.game_time()
		for b in int(w.burst):
			_queued.append([b * w.burst_gap, i, dir, spread if seat == "helm" else 0.0, dense, work])
	# Fire queued burst shots.
	for q in _queued.duplicate():
		q[0] -= delta
		if q[0] <= 0.0:
			_queued.erase(q)
			var m: int = q[1]
			if hp[m] <= 0.0 or not is_online(m):
				continue
			var wd: Dictionary = Defs.WEAPONS[Defs.MODULES[types[m]].weapon]
			var qdir: Vector3 = q[2]
			# Every gun scatters a little (Defs.GUN_SPREAD): a fixed angle, so
			# standing far off misses more and closing in is rewarded.
			var sp: float = wd.get("spread", 0.0) * (Defs.OWN if seat_of[m] == "helm" else 1.0) + Defs.GUN_SPREAD + float(q[3]) + BattleStations.scatter(self, m, arena)   # each bolt its own: a volley is never all or nothing
			if wd.has("straight"):
				sp = 0.0
			if sp > 0.0:
				if seat_of[m] == "helm":   # a disc, no wider than the ring in the pilot's sight
					var right := qdir.cross(global_basis.y if absf(qdir.dot(global_basis.y)) < 0.9 else global_basis.x).normalized()
					qdir = (qdir + right.rotated(qdir, randf() * TAU) * sqrt(randf()) * sp).normalized()
				else:
					qdir = (qdir + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * sp).normalized()
			# Shooting slows you slightly (G 21:37: fleeing is favoured, only
			# very slightly). Defs.FIRE_SLOW per gun fired, provisional knob.
			if not has_meta("base"):
				# Bigger guns kick harder (recoil): scaled by shot weight
				# against a 100-damage gun, 0.3x-3x.
				var kick: float = clampf(float(wd.damage) * float(wd.get("burst", 1)) * float(wd.get("barrels", 1)) / 100.0, 0.3, 3.0)
				velocity *= 1.0 - Defs.FIRE_SLOW * kick
			if not q[5]:
				set_meta("last_fire", Defs.game_time())
			var muzzle: Vector3 = global_transform * cell_pos(m) + qdir * 1.2 * CELL
			var barrels: int = wd.get("barrels", 1)
			var side := qdir.cross(global_basis.y).normalized() * 0.7
			for bi in barrels:
				var off := side * (float(bi) - (barrels - 1) * 0.5) * 2.0 if barrels > 1 else Vector3.ZERO
				arena.fire(self, BattleStations.weapon(self, m, arena), muzzle + off, qdir * Clarity.speed(wd) + velocity, seat_of[m], bool(q[4]))


# --- Pilot assists (lock-on and free flight) -------------------------------------
# The pilot never fights the physics: they say where the ship should point
# and how it should move, and the ship's thrusters do it as fast as they can.
# A ship with fewer thrusters or more mass simply does it slower.

## Pilot lock: the range the ship holds to its target (W/S change it).
var hold_range := 0.0
## W and S while locked are the pilot's own way: ahead is ahead, back is back
## (art + vision, 28 Dec: W flew a Vanguard backwards at 9 m/s, because the way of
## a faster enemy was matched whole). How much of the enemy's speed along the line
## between the ships (`its`, + = towards me) is NOT matched; `push` is my wish on
## the same line (+ = back), `room` the metres left to touching distance.
static func _own_way(its: float, push: float, room: float, accel: float) -> float:
	if its * push >= 0.0:
		return 0.0   # it goes the way I push: S before one that comes, W after one that flees
	if push > 0.0:
		return its   # S: its flight does not pull me along
	# W: it comes on top of my own speed. In the last stretch, from where both speeds
	# could still be braked away, only as much as leaves me standing at worst.
	var brake := (its - push) * (its - push) / (2.0 * maxf(accel, 0.1))
	return maxf(its * clampf(room / maxf(brake, 1.0) - 1.0, 0.0, 1.0), its + push)


## True once the pilot chose the distance by hand (W/S while locked).
var hold_set := false


## Vision 19 Dec (QA r14): does the lock hold let a closing enemy come in?
## Yes beyond our own longest reach, and whenever the pilot set no distance;
## inside reach a distance set by hand is held, backing off if need be.
## Nobody at the helm: never, the autopilot holds what it has (vision, 25 Dec).
func hold_yields(dist: float) -> bool:
	if Autopilot.state(self) == "distance":
		return false
	return Defs.LOCK_HOLD_YIELDS and (not hold_set or dist > weapon_reach())
## Cannot move itself: a station, or a ship with no working thruster.
func is_stuck() -> bool:
	return _hulk != null or bool(design.get("base", false)) or thrust_by_dir().values().all(func(v): return float(v) <= 0.0)
## What the helm is doing, for the crew's HUD: "" free, "lock" orbiting.
var helm_mode := ""
var helm_face := Vector3.ZERO
var _free_roll := 0.0


## Turn rate and acceleration limits of this ship right now.
## Ship-local acceleration per push direction (filled each tick).
var _acc_dir: Dictionary = {}


## Live thrust per push direction (ship-local Vector3i): a thruster pushes
## the way its facing names (default forward); a small 2-way thruster also
## pushes half its thrust inward, away from its side nozzle.
func thrust_by_dir() -> Dictionary:
	var out := {}
	for e in _thruster_list():
		var i: int = e[0]
		if hp[i] <= 0.0 or ShipSystems.disabled(self, i) or not Supply.has_charge(self, i):
			continue
		var t: float = e[1]
		if boosting:
			t *= maxf(1.0, float(Defs.MODULES[types[i]].get("boost", 0.0)))
		out[e[2]] = out.get(e[2], 0.0) + t
		for n in e[3]:
			out[-n] = out.get(-n, 0.0) + t * 0.5
	if boosting:
		for i in parts_of("booster"):
			if _booster_ready(i):
				var e := [types[i], cells[i].x, cells[i].y, cells[i].z, "", facing_of[i] if i < facing_of.size() else "", 0]
				var push := DesignLib.thruster_push(e)
				out[push] = out.get(push, 0.0) + float(Defs.MODULES[types[i]].boost_thrust)
	return out


## Nothing left in any battery that pushes it ahead: thrusters are there, and only
## people can make them work again. False with none left (that is damage).
func forward_dry() -> bool:
	var any := false
	for e in _thruster_list():
		var i: int = e[0]
		if e[2] != Vector3i(0, 0, -1) and not Vector3i(0, 0, 1) in e[3] or hp[i] <= 0.0 or ShipSystems.disabled(self, i):
			continue
		if Supply.has_charge(self, i) and (i >= store_max.size() or store_max[i] <= 0.0 or store[i] > store_max[i] * 0.02):
			return false
		any = true
	return any


## The speed this ship ends at flying ahead with everything it has: thrusters
## boosting and boosters lit (m/s).
func boost_speed() -> float:
	var was := boosting
	boosting = true
	var push: float = thrust_by_dir().get(Vector3i(0, 0, -1), 0.0)
	boosting = was
	return maxf(velocity.length(), push * 6.0 / maxf(float(total_cells), 1.0) / Defs.DAMPING)


# --- Boost (v0.15: Shift in a fight) ---------------------------------------------------
# Thrusters with a "boost" stat push harder while the helm boosts; boosters
# (family "booster") push only then, for "burst" s, then rest "recharge" s.
# Refused while cruising, charging a jump or held by a hook / tractor beam.

func _booster_ready(i: int) -> bool:
	return Defs.family(types[i]) == "booster" and hp[i] > 0.0 and not ShipSystems.disabled(self, i) \
		and Supply.has_charge(self, i) and float(boost_cd.get(i, 0.0)) <= 0.0 and float(boost_t.get(i, 1.0)) > 0.0


## Can any part of this ship boost right now (ignoring holds)?
func can_boost() -> bool:
	for i in parts_of("boost"):
		if hp[i] <= 0.0:
			continue
		if Defs.family(types[i]) == "thruster" and float(Defs.MODULES[types[i]].get("boost", 0.0)) > 1.0 and Supply.has_charge(self, i):
			return true
		if _booster_ready(i):
			return true
	return false


func _step_boost(helm: Dictionary, delta: float, arena: Node) -> void:
	# dev_boost: clip tools hold boost from a real pilot seat.
	boost_empty = maxf(0.0, boost_empty - delta)
	if boost_empty > 0.0 and Saws.arms(self).is_empty():
		boost_empty = 0.0   # the hunt is over: it may run home
	var want: bool = helm.get("boost", false) or (shift_boost and helm.get("cruise", false)) or bool(get_meta("dev_boost", false))
	var why := ""
	if want:
		why = ShipSystems.boost_blocked(self, arena)
		if why == "" and not can_boost():
			why = "no thruster or booster can boost now"
	if want and why != "" and not bool(get_meta("boost_told", false)):
		ShipSystems._label_to_crew(arena, self, "BOOST: " + why)
		set_meta("boost_told", true)
	if not want:
		set_meta("boost_told", false)
	boosting = want and why == ""
	if boosting and not cruise:
		set_meta("ram_run_until", Defs.game_time() + Defs.RAM_RUN_AFTER)
	var longer := Skill.lasts(self, "helm")
	for i in parts_of("booster"):
		var d: Dictionary = Defs.MODULES[types[i]]
		var burst: float = float(d.burst) * longer
		if not boost_t.has(i):
			boost_t[i] = burst
		if float(boost_cd.get(i, 0.0)) > 0.0:
			boost_cd[i] = float(boost_cd[i]) - delta
			if boost_cd[i] <= 0.0:
				boost_cd[i] = 0.0
				boost_t[i] = burst
			continue
		if boosting and _booster_ready(i):
			boost_t[i] = float(boost_t[i]) - delta
			# One battery segment per full burst.
			if i < store_max.size() and store_max[i] > 0.0:
				store[i] = maxf(0.0, store[i] - delta / float(d.burst) * minf(float(thrift.get(i, 1.0)), 1.0 / longer))
			if boost_t[i] <= 0.0:
				boost_cd[i] = float(d.recharge)
	var rest := 0.0
	for i in boost_cd:
		if float(boost_cd[i]) > 0.0 and i < types.size():
			rest = maxf(rest, float(boost_cd[i]) / float(Defs.MODULES[types[i]].get("recharge", 1.0)))
	boost_rest = rest
	if boosting and not can_boost():
		boosting = false


## Perf: the ship's thrusters with what never changes in a match (thrust,
## push direction, side nozzles, turn weight), rebuilt if the part list does.
## Rows: [module, thrust, push, side nozzles, turn weight].
var _thr_key := 0
var _thr: Array = []
var _ctl_key := []

func _thruster_list() -> Array:
	var key: int = hash(types) ^ (hash(facing_of) * 3) ^ (hash(cells) * 5)
	if key == _thr_key and (not _thr.is_empty() or types.is_empty()):
		return _thr
	_thr_key = key
	_thr = []
	for i in types.size():
		if Defs.family(types[i]) != "thruster":
			continue
		var e := [types[i], cells[i].x, cells[i].y, cells[i].z, "", facing_of[i] if i < facing_of.size() else "", 0]
		var push := DesignLib.thruster_push(e)
		var side := []
		for n in DesignLib.nozzles(e):
			if n != -push:
				side.append(n)
		_thr.append([i, float(Defs.MODULES[types[i]].thrust), push, side, Defs.turn_weight(types[i])])
	return _thr


## Change velocity toward v_goal as fast as the thrusters allow along each
## ship axis (Cosmoteer: slow to brake or strafe without thrusters that way).
func _thrust_toward(v_goal: Vector3, delta: float, accel: float) -> void:
	if _acc_dir.is_empty() or not Defs.DIRECTIONAL_THRUST:
		velocity = velocity.move_toward(v_goal, accel * delta)
		return
	var local := global_basis.inverse() * (v_goal - velocity)
	var v_loc := global_basis.inverse() * velocity
	for k in 3:
		if absf(local[k]) < 1e-5:
			continue
		var di := Vector3i.ZERO
		di[k] = 1 if local[k] > 0.0 else -1
		var a: float = _acc_dir.get(di, accel)
		var dv: float = clampf(local[k], -a * delta, a * delta)
		if a <= 0.0001:
			# No thruster pushes this way (G Q15): only a slow drift, and only
			# up to Defs.DRIFT_SPEED that way (slowing down is always allowed
			# here, since that is the opposite direction's job... or drift).
			dv = clampf(local[k], -Defs.DRIFT_ACCEL * delta, Defs.DRIFT_ACCEL * delta)
			var along := v_loc[k] * float(di[k])
			if along >= Defs.DRIFT_SPEED:
				dv = 0.0
			else:
				dv = signf(dv) * minf(absf(dv), Defs.DRIFT_SPEED - along)
		local[k] = dv
	velocity += global_basis * local


## Live thrusters weighted for turning (small 2-direction ones count 1.5).
func turn_thrusters() -> float:
	var n := 0.0
	for e in _thruster_list():
		if hp[e[0]] > 0.0:
			n += e[4]
	return n


func turn_limits(thrusters: float, mass: float) -> Vector2:
	var turn_rate := Defs.BASE_TURN * clampf(float(thrusters) / 3.0, 0.2, 1.0) * (12.0 / maxf(mass, 12.0)) ** 0.5
	if ShipSystems.ram_committed(self):
		turn_rate *= Defs.RAM_RUN_TURN
	if Supply.helm_dry(self):
		turn_rate *= Supply.HELM_DRY_TURN
	return Vector2(turn_rate * 1.3, turn_rate * 4.0)


## Frame looking from this ship at a point: -Z toward it, Y as close to the
## system's up as possible (so the view never tips over).
static func los_basis(from: Vector3, to: Vector3, up_hint: Vector3) -> Basis:
	var d := to - from
	if d.length() < 0.01:
		d = Vector3.FORWARD
	d = d.normalized()
	var up := Vector3.UP
	if absf(d.dot(up)) > 0.97:
		up = up_hint
	return Basis.looking_at(d, up)


func lock_ok(arena: Node) -> bool:
	var t = arena.ships.get(target_id)
	return Hulk.boardable(t, team) and arena.same_space(self, t)


## Lock-on steers around asteroids by itself: a push away from any rock the
## ship would reach within three seconds.
func _rock_avoid(arena: Node, top: float, v_want: Vector3) -> Vector3:
	var push := Vector3.ZERO
	var ahead := global_position + velocity * 3.0
	for rk in arena.rocks_near(global_position, system):
		var c: Vector3 = rk[0]
		var clear: float = rk[1] + radius + 3.0 * CELL
		# Closest point of the path (now -> 3 s ahead) to the rock.
		var seg := ahead - global_position
		var k := clampf((c - global_position).dot(seg) / maxf(seg.length_squared(), 0.001), 0.0, 1.0)
		var p := global_position + seg * k
		var away := p - c
		var d := away.length()
		if d < clear:
			if d < 0.01:
				away = Vector3.UP
				d = 0.01
			var n := away / d
			# Never ask to move into the rock, and lean away from it.
			var into := v_want.dot(-n)
			if into > 0.0:
				v_want += n * into
			push += n * top * (1.0 - d / clear) * 2.0
	return v_want + push.limit_length(top)


## PREFERRED POSITION (Cosmoteer, G 2026-12-09): the pilot picks a spot
## around the locked enemy, spot = (yaw, elevation, distance). Yaw is
## measured from the enemy's heading (Defs.SPOT_FROM_HEADING, "sit behind
## its engines" stays behind as it turns) or from the system's north;
## elevation from the system plane. The helm flies there and holds it,
## also while a solo pilot is away manning something else (autopilot).
static func spot_frame(t: Node) -> Vector3:
	var f := Vector3.FORWARD
	if Defs.SPOT_FROM_HEADING:
		var tb: Basis = t.global_basis
		f = -tb.z
		f.y = 0.0
		if f.length() < 0.05:
			f = -tb.y
			f.y = 0.0
		if f.length() < 0.05:
			f = Vector3.FORWARD
	return f.normalized()


static func spot_dir(t: Node, spot: Vector3) -> Vector3:
	var h := Basis(Vector3.UP, spot.x) * spot_frame(t)
	return (h * cos(spot.y) + Vector3.UP * sin(spot.y)).normalized()


static func spot_point(t: Node, spot: Vector3) -> Vector3:
	var o: Vector3 = t.global_position
	return o + spot_dir(t, spot) * spot.z


## The spot that describes where `pos` is now, seen from the target.
static func spot_of(t: Node, pos: Vector3) -> Vector3:
	var d: Vector3 = pos - t.global_position
	var dist: float = d.length()
	if dist < 0.01:
		return Vector3(0.0, 0.0, 100.0)
	var n: Vector3 = d / dist
	var flat := Vector3(n.x, 0.0, n.z)
	var yaw := 0.0
	if flat.length() > 0.01:
		var f := spot_frame(t)
		yaw = atan2(f.cross(flat.normalized()).y, f.dot(flat.normalized()))
	return Vector3(yaw, asin(clampf(n.y, -1.0, 1.0)), dist)


## What the helm flies when nobody sits there: the last locked pose and spot.
var autopilot := {}
## Seats players sit in right now. Synced.
var manned_seats := PackedStringArray()
## Seats whose drone (bot crew body) was killed, synced: those seats run no
## bot any more (capture route B; arena.shoot_drone).
var drones_down := PackedStringArray()
## Drones walking aboard and the bodies left per drone bay, synced: BayDrones.
var house_drones := {}
## Crew the team bought for this ship, synced: CrewDrones.
var crew_drones := -1
var drones_lost := 0
var hand_seats := PackedStringArray()
var crew_jobs := PackedStringArray()
var crew_hp := PackedByteArray()   # health of each in percent, 0 = dead
var crew_back := -1                # s until the next dead one is back, -1 = nothing counts
var crew_sits: Array = []   # host: the gun each of them sits at, "" = on its feet
var hand_foe := 0
var drone_rack := {}


## After cruise ends, nothing kept a ship at cruise speed except slow damping,
## so tapping cruise banked speed (G v0.15: "you can spam click space to gain
## endless speed"). On release the speed above the normal top is noted as an
## excess vector and only that is taken away over a few seconds. Speed gained
## afterwards (a star's or hole's pull) is never braked: a pilot who lets go
## beside a sun still falls in (vision, rule 3).
func _cruise_bleed(base_accel: float, arena: Node, delta: float) -> void:
	var env: float = float(arena.env_thrust_mult(self)) if arena.has_method("env_thrust_mult") else 1.0
	normal_top = base_accel * env / Defs.DAMPING
	own_top = base_accel / Defs.DAMPING
	if cruise_state == 2 or cruise_state == 0:
		cruise_cap = -1.0
		return
	if cruise_cap < 0.0:
		var sp := velocity.length()
		_cruise_excess = velocity * (1.0 - normal_top / sp) if sp > normal_top else Vector3.ZERO
		cruise_cap = 0.0
	var ex := _cruise_excess.length()
	if ex > 0.001:
		var dir := _cruise_excess / ex
		# Damping, a turn or a crash take some of it too: never more than
		# what is still above the normal top along that way.
		ex = minf(ex, maxf(velocity.dot(dir) - normal_top, 0.0))
		var take := minf(ex, maxf(ex * Defs.CRUISE_BLEED, Defs.CRUISE_BLEED_MIN) * delta)
		velocity -= dir * take
		_cruise_excess = dir * (ex - take)
	if _cruise_excess.length() <= 0.001 and cruise_state == 3:
		cruise_state = 0


## Returns true when it handled both turning and movement (no plain damping).
func _pilot(helm: Dictionary, delta: float, accel: float, thrusters: float, mass: float, arena: Node) -> bool:
	var lim := turn_limits(thrusters, mass)
	var move: Vector3 = helm.get("move", Vector3.ZERO)
	var want: Basis
	var t = arena.ships.get(target_id)
	var locked: bool = helm.get("lock", false) and lock_ok(arena)
	helm_mode = "lock" if locked else ""
	if locked:
		var face: Vector3 = helm.get("face", Vector3.ZERO)
		helm_face = face
		var f := los_basis(global_position, t.global_position, global_basis.y)
		want = f * Basis.from_euler(face)
		var dist: float = global_position.distance_to(t.global_position)
		var min_range: float = radius + t.radius + 12.0
		if hold_range <= 0.0:
			hold_range = dist
		var top: float = Defs.PILOT_SPEED_FRAC * accel / Defs.DAMPING
		if helm.has("auto"):
			top *= Defs.AUTOPILOT_SPEED   # a worse pilot than any player (G)
		var radial := 0.0
		var closing: float = (velocity - t.velocity).dot((t.global_position - global_position).normalized())
		var spot: Vector3 = helm.get("spot", Vector3.ZERO)
		var side := Vector3(move.x, move.y, 0.0).limit_length(1.0) * top
		var manual: bool = move.length() > 0.1 or spot.z <= 0.0
		if absf(move.z) > 0.1:
			# W closes in, S backs off; when let go, the ship stops where its
			# speed carries it (the pilot's spot is re-recorded there).
			radial = move.z * top
			hold_set = true
			var stop := closing * absf(closing) / (2.0 * maxf(accel, 0.1))
			hold_range = clampf(dist - stop, min_range, Defs.LOCK_MAX_RANGE)
		elif manual:
			# An enemy that closes in on a holding ship gets closer unless the
			# pilot set this distance inside their own reach (hold_yields; QA
			# r14: a locked, idle player ran from a closing Vanguard at its own
			# speed and no duel ever began).
			if hold_yields(dist) and t.velocity.dot(f.z) > 0.0:
				hold_range = minf(hold_range, dist)
			hold_range = maxf(hold_range, min_range)
			var err := hold_range - dist
			radial = signf(err) * minf(top, minf(sqrt(2.0 * accel * absf(err)) * 0.8, absf(err) * 2.0))
		if not manual:
			# Fly to the preferred spot and hold it (matching the enemy's motion).
			# Go AROUND the enemy, not through it: aim at a point at most
			# ~30 deg further along the sphere toward the spot.
			var cur := spot_of(t, global_position)
			var dyaw := wrapf(spot.x - cur.x, -PI, PI)
			var step := Vector3(cur.x + clampf(dyaw, -0.5, 0.5), cur.y + clampf(spot.y - cur.y, -0.4, 0.4),
				maxf(spot.z, min_range) if absf(dyaw) < 0.8 else maxf(maxf(spot.z, cur.z), min_range))
			var goal := spot_point(t, step)
			hold_range = maxf(spot.z, min_range)
			var off := goal - global_position
			var d := off.length()
			var sp := minf(top, minf(sqrt(2.0 * accel * d) * 0.8, d * 1.5))
			var v_goal: Vector3 = t.velocity + (off / maxf(d, 0.001)) * sp
			v_goal = _rock_avoid(arena, top, v_goal.limit_length(top))
			_thrust_toward(v_goal, delta, accel)
			if accel < 0.01:
				velocity = velocity.move_toward(Vector3.ZERO, Defs.DAMPING * delta * velocity.length())
			side = Vector3.ZERO
		if manual:
			var t_vel: Vector3 = t.velocity
			if absf(move.z) <= 0.1 and hold_yields(dist):
				t_vel -= f.z * maxf(t_vel.dot(f.z), 0.0)   # don't match its approach
			elif absf(move.z) > 0.1:
				t_vel -= f.z * _own_way(t_vel.dot(f.z), radial, dist - min_range, accel)
			var v_want: Vector3 = t_vel + f.x * side.x + f.y * side.y + f.z * radial
			v_want = _rock_avoid(arena, top, v_want.limit_length(top))   # a lock lends nobody the enemy's speed
			_thrust_toward(v_want, delta, accel)
			if accel < 0.01:
				velocity = velocity.move_toward(Vector3.ZERO, Defs.DAMPING * delta * velocity.length())
	else:
		hold_range = 0.0
		hold_set = false
		var h: Vector3 = helm.get("heading", -global_basis.z)
		if h.length() < 0.1:
			h = -global_basis.z
		h = h.normalized()
		# Free flight: nose to the mouse aim point, wings level with the
		# system plane; Y/X sidestep, holding roll tilts while held.
		var roll_in: float = helm.get("roll", 0.0)
		_free_roll = move_toward(_free_roll, roll_in * 0.9, delta * 1.5)
		want = los_basis(Vector3.ZERO, h, global_basis.y) * Basis(Vector3.FORWARD, _free_roll)
		if helm.has("acro"):
			# Free roll (pilot pressed U): any attitude, loops allowed.
			want = Basis(helm.acro as Quaternion)
		var thrust_dir := want * Vector3(move.x, move.y, move.z)
		# Cruise is bending round a star or giant (systems.gd _cruise_hazards):
		# the engines push along the clear heading instead of into it (QA r9).
		var detour: Array = get_meta("cruise_detour", [])
		if cruise and not detour.is_empty() and Engine.get_physics_frames() - int(detour[1]) <= 2 and thrust_dir.dot(detour[0]) < 0.95 * thrust_dir.length():
			thrust_dir = (detour[0] as Vector3) * thrust_dir.length()
		var goal := velocity + thrust_dir.limit_length(1.0) * 1000.0
		if not cruise and not _acc_dir.is_empty() and move.length() > 0.05:
			# The keys say which way: along those the engines push, across them the ship
			# comes to rest, so it flies where the pilot points; a boost keeps the old way
			# (who breaks aside before a ram needs it). A push without measure
			# called for all side thrusters while the nose stood half a degree beside the
			# aim: with W held it slid 15 to 28 degrees beside its nose (QA, 29 Dec).
			var most := 0.0
			for d in _acc_dir:
				most = maxf(most, _acc_dir[d])
			var along := want.inverse() * velocity
			for k in 3:
				along[k] = along[k] + move[k] * most * delta if absf(move[k]) > 0.05 else along[k] if boosting else 0.0
			goal = want * along
		_thrust_toward(goal, delta, accel)
		velocity = velocity.move_toward(Vector3.ZERO, Defs.DAMPING * delta * velocity.length())
	# Attitude: turn toward the wanted pose as fast as the ship can and stop
	# on it without overshoot.
	var q_err := (want.get_rotation_quaternion() * global_basis.get_rotation_quaternion().inverse()).normalized()
	if q_err.w < 0.0:
		q_err = -q_err
	var angle := 2.0 * acos(clampf(q_err.w, -1.0, 1.0))
	var w_world := Vector3.ZERO
	if angle > 0.0005:
		var axis := Vector3(q_err.x, q_err.y, q_err.z).normalized()
		var speed := minf(lim.x, sqrt(2.0 * lim.y * angle) * 0.85)
		speed = minf(speed, angle / maxf(delta, 0.001))
		w_world = axis * speed
	var wl := global_basis.inverse() * w_world
	# ang_velocity is (about +X, about +Y, about -Z), see rotate_object_local below.
	ang_velocity = ang_velocity.move_toward(Vector3(wl.x, wl.y, -wl.z), lim.y * delta)
	return true


## What the ship's size adds to the scatter of its pilot's guns, in radians.
func helm_scatter() -> float:
	return Defs.helm_scatter(total_cells)


## How far off its line a bolt of the pilot's guns can go, in radians: the
## widest of them. The ring in the pilot's sight is this wide at the target.
func pilot_scatter() -> float:
	var wide := 0.0
	var harpoon := false
	var guns := false
	for i in types.size():
		var def: Dictionary = Defs.MODULES[types[i]]
		if seat_of[i] == "helm" and hp[i] > 0.0 and def.has("weapon") and not Defs.WEAPONS[def.weapon].has("kind"):
			if Defs.WEAPONS[def.weapon].has("straight"):
				harpoon = true
				continue
			guns = true
			wide = maxf(wide, float(Defs.WEAPONS[def.weapon].get("spread", 0.0)))
	if harpoon and not guns:
		return 0.0   # a harpoon flies straight
	return wide + Defs.GUN_SPREAD + helm_scatter()


var _nose_foe := 0        # under_nose's answer of this tick
var _nose_tick := -1

## Nothing locked: the enemy in sight (within Defs.FIGHT_SIGHT) that the pilot points at (the one
## nearest to the nose's line, its hull no farther off it than the help reaches), or null.
## For the shot alone, nothing is locked or marked by it. Asked once a tick for all guns.
func under_nose(dir: Vector3, arena: Node) -> Node:
	if _nose_tick == Engine.get_physics_frames():
		return arena.ships.get(_nose_foe)
	_nose_tick = Engine.get_physics_frames()
	_nose_foe = 0
	var least := INF
	for id in arena.ships:
		var o: Node = arena.ships[id]
		if o == self or not o.alive or not ShipSystems.fight_foe(self, o) or not arena.same_space(self, o) or Cloak.hides(o, team):
			continue
		var to: Vector3 = o.global_position - global_position
		if to.length() > Defs.FIGHT_SIGHT + o.radius:
			continue
		var off := dir.angle_to(to)
		if off < least and off - atan2(o.radius, to.length()) < Defs.HELM_AIM_ASSIST:
			least = off
			_nose_foe = id
	return arena.ships.get(_nose_foe)


## Aim helper: if the shot points close enough to the declared target tile
## (or the locked ship), steer it onto the tile with lead.
func _assist(dir: Vector3, muzzle: Vector3, w: Dictionary, max_angle: float, arena: Node, seat := "", person := false, pilot := false) -> Vector3:
	var t = arena.ships.get(target_id)
	if t == null and person and pilot:
		t = under_nose(dir, arena)
	if t == null or not (t.alive or t.wreck >= 0.0) or not arena.same_space(self, t):
		return dir
	# A pilot points with the nose, from the ship's middle: asked from each gun, two
	# guns side by side shot past a narrow part left and right (QA by hand, 29 Dec).
	var eye: Vector3 = global_position if person and pilot else muzzle
	var point: Vector3 = t.global_position
	if BattleStations.no_part(self, t):
		point = BattleStations.place(self, t)   # neither a part marked nor the one pointed at
	elif target_module >= 0 and target_module < t.cells.size() and t.hp[target_module] > 0.0:
		point = t.global_transform * (t.cell_pos(target_module))
	elif person:
		var at := pointed_part(t, eye, dir, Clarity.speed(w))
		if at >= 0:
			point = t.global_transform * t.cell_pos(at)
			if points_past(t, eye, dir, Clarity.speed(w)):
				point = inside_edge(t, eye, point)
	var sp: Array = seat_part.get(seat, [])
	if sp.size() == 3 and sp[0] >= 0 and sp[1] == target_id and Engine.get_physics_frames() - int(sp[2]) < 10 and sp[0] < t.cells.size():
		point = t.global_transform * t.cell_pos(sp[0])
	var dist := muzzle.distance_to(point)
	var lead: Vector3 = point + (t.velocity - velocity) * (dist / Clarity.speed(w))
	var want := (lead - muzzle).normalized()
	if dir.angle_to(want if eye == muzzle else lead - eye) <= max_angle:
		return want
	return dir


## True if a person aims this seat's guns; hired hands and bots get no such help.
func person_aims(seat: String, arena: Node) -> bool:
	return arena.seat_taken(ship_id, seat) or seat in get_meta("dev_point", [])   # bench (duel_sim)


## The part of ship t a person points at along dir from "from": the living one
## nearest to that line, where it is seen now or where a shot would meet it
## (some aim at the ship, some ahead of it). -1 = t has no part left.
func pointed_part(t: Node, from: Vector3, dir: Vector3, speed: float) -> int:
	var best := -1
	var least := INF
	var way := dir.normalized()
	var drift: Vector3 = (t.velocity - velocity) * (from.distance_to(t.global_position) / speed)
	for i in t.cells.size():
		if t.hp[i] <= 0.0 or t.ghost[i]:
			continue
		var p: Vector3 = t.global_transform * t.cell_pos(i) - from
		var off := minf(way.angle_to(p), way.angle_to(p + drift))
		if off < least:
			least = off
			best = i
	return best


## A place on ship t beside the point, Defs.AIM_INSIDE nearer to its middle as seen
## from "from", and never beyond the middle.
static func inside_edge(t: Node, from: Vector3, point: Vector3) -> Vector3:
	var rel: Vector3 = point - t.global_position
	return point - rel.slide((t.global_position - from).normalized()).limit_length(Defs.AIM_INSIDE)


## Does the line along dir miss ship t altogether, where it is seen now and where
## a shot would meet it?
func points_past(t: Node, from: Vector3, dir: Vector3, speed: float) -> bool:
	var far: Vector3 = dir.normalized() * (from.distance_to(t.global_position) + t.radius * 2.0)
	var drift: Vector3 = (t.velocity - velocity) * (from.distance_to(t.global_position) / speed)
	return t.raycast_module(from, from + far) < 0 and t.raycast_module(from - drift, from - drift + far) < 0


## Returns true if the point (world space) is inside the shield bubble.
func shield_up() -> bool:
	return shield_hp > 1.0 and alive


# --- Interior state on the network -------------------------------------------------

const _Interior := preload("res://scripts/interior/interior.gd")


## Host: pack room air (0..255) and door states into bytes, in layout order.
func pack_interior() -> void:
	var cb := PackedByteArray()
	for i in charges.size():
		if _charge_shown(i):
			cb.append(clampi(roundi(charges[i] * 255.0), 0, 255))
	if BattleStations.has(self):
		cb.append(BattleStations.packed(self))   # is its vault shut, and the shells left (BattleStations.told, shells_left)
	if cb != charge_bytes:
		charge_bytes = cb
	var a := PackedByteArray()
	for t in _Interior.tiles(self):
		if _Interior.walkable(self, t):
			a.append(clampi(roundi(air.get(t, 100.0) * 2.55), 0, 255))
	if a != air_bytes:
		air_bytes = a
	var d := PackedByteArray()
	for k in _Interior.door_edges(self):
		var st: int = doors.get(k, 0)
		if st != 1 and locked_doors.has(k):
			locked_doors.erase(k)   # opened or broken since: no longer locked
		d.append(st + 1 + (3 if locked_doors.has(k) else 0))
	if d != door_bytes:
		door_bytes = d


## Parts whose charge every peer sees: guns, and the bomb ward's recharge.
func _charge_shown(i: int) -> bool:
	return Defs.MODULES[types[i]].has("weapon") or Defs.MODULES[types[i]].has("ward") or Defs.MODULES[types[i]].has("mine_rack")


func _unpack_charges() -> void:
	if charges.size() != types.size():
		charges.resize(types.size())
	var n := 0
	for i in types.size():
		if _charge_shown(i):
			charges[i] = charge_bytes[n] / 255.0 if n < charge_bytes.size() else 1.0
			n += 1


# --- Control (command points) ------------------------------------------------

## Part i gets its Command Points and stands switched on. Lasting, unlike
## is_online, which also counts the seconds of an ion hit or a hack.
func switched_on(i: int) -> bool:
	return i >= online.size() or online[i] == 1


func is_online(i: int) -> bool:
	if wreck >= 0.0:
		return false
	# Same as ShipSystems.disabled(), inlined: this runs thousands of times a second.
	if i < online.size() and online[i] != 1:
		return false
	if i < ion_t.size() and ion_t[i] > 0.0:
		return false
	if mag_dead and MagField.kills(types[i]):
		return false
	return hacks.is_empty() or not ShipSystems.hacked(self, i)


func _hack_on_key() -> String:
	var on := []
	for k in hacks:
		if hacks[k][6] > 0.0:
			on.append_array(hacks[k][5])
	return str(on)


func _repaint_all() -> void:
	for i in mini(_mats.size(), types.size()):
		_paint(i)


func _unpack_ion() -> void:
	var n := types.size()
	ion_t.resize(n)
	ion_emp.resize(n)
	for i in n:
		ion_t[i] = ion_bytes[i] / 10.0 if i < ion_bytes.size() else 0.0
		ion_emp[i] = ion_bytes[n + i / 4] >> (i % 4 * 2) & 3 if n + i / 4 < ion_bytes.size() else 0


## Working command parts (helm, bridge, command deck).
func count_brains() -> int:
	var n := 0
	for b in Defs.BRAINS:
		n += count_alive(b)
	return n


## An Outpost whose command deck is broken or lost: whoever sits at its helm
## commands nothing, and only the gun control place still gives points.
func no_command() -> bool:
	return wreck < 0.0 and "gun_desk" in types and count_brains() == 0


func cp_supply(helm := helm_manned) -> int:
	if no_command():
		return house_cp()   # an Outpost without its command deck: its staff's own points steer nothing
	var helm_cp := int(design.get("own_cp", 0))   # a field post runs itself
	if helm:
		for i in types.size():
			if hp[i] > 0.0:
				helm_cp = maxi(helm_cp, int(Defs.MODULES[types[i]].get("cp_supply", 0)))
		if Respawn.clone_cockpit(self):
			helm_cp = roundi(helm_cp * Defs.CLONE_CP)
	return helm_cp + house_cp() + crew_aboard * Defs.CP_PER_PLAYER + CrewDrones.points(self)


## What a base's own control places give, whoever sits where (Outpost).
func house_cp() -> int:
	var n := 0
	if design.get("base", false):
		for i in types.size():
			if hp[i] > 0.0:
				n += int(Defs.MODULES[types[i]].get("house_cp", 0))
	return n


## The bridge or command deck that is broken or lost while a lesser one flies
## the ship: its missing Command Points are why parts stand still. -1 = none.
func lost_brain() -> int:
	var best := -1
	var top := 0
	var had := 0
	for i in types.size():
		var n := int(Defs.MODULES[types[i]].get("cp_supply", 0))
		if hp[i] > 0.0:
			top = maxi(top, n)
		elif n > had:
			had = n
			best = i
	return best if had > top and top > 0 else -1


func cp_needed() -> int:
	var n := 0
	for i in types.size():
		if hp[i] > 0.0 and not BayDrones.shelved(types[i]):
			n += int(Defs.MODULES[types[i]].get("cp", 0))
	return n


static func cp_group(type: String) -> String:
	var def: Dictionary = Defs.MODULES[type]
	if def.has("weapon"):
		return "guns"
	if type == "pod":
		return "pod"
	return "defence"


## What a priority would switch on and off now: [Command Points used, {parts off: true}].
func control_plan(prio: int, helm := helm_manned) -> Array:
	var off := {}
	var groups := {"guns": [], "defence": [], "pod": []}
	for i in types.size():
		if hp[i] > 0.0 and Defs.MODULES[types[i]].has("cp") and not BayDrones.shelved(types[i]):
			off[i] = true
			groups[cp_group(types[i])].append(i)
	# Bots stand in at the empty seats (Test lab, training): the guns of the
	# seats people sit at run first, or a lone pilot's own stay dark for good
	# to feed a bot's (28 Dec, the new Vanguard).
	if not CrewDrones.on(self) and not manned_seats.is_empty():
		var mine: Array = groups.guns.filter(func(i): return seat_of[i] in manned_seats)
		groups.guns = mine + groups.guns.filter(func(i): return not i in mine)
	# Defence: shields before point defence. Guns keep layout order.
	groups.defence.sort_custom(func(a, b): return (Defs.family(types[a]) == "shield") and Defs.family(types[b]) != "shield")
	var order := []
	var mode: Dictionary = Defs.CP_MODES[clampi(prio, 0, Defs.CP_MODES.size() - 1)]
	if mode.order[0] == "mix":
		# Round robin: one shield, one gun, one PD, ... then the pod.
		var lists := [groups.defence.duplicate(), groups.guns.duplicate()]
		while not lists[0].is_empty() or not lists[1].is_empty():
			for l in lists:
				if not l.is_empty():
					order.append(l.pop_front())
		order.append_array(groups.pod)
	else:
		for g in mode.order:
			order.append_array(groups[g])
	if not helm and prio == 0:
		# Nobody flies: point defence first, so no pod gets in while the player
		# is away. A mode picked with [P] stands (vision, 24 Dec).
		var pds: Array = groups.defence.filter(func(i): return Defs.family(types[i]) == "pd")
		order = pds + order.filter(func(i): return not i in pds)
	# A gun nobody can fire comes last of all: a ship never switches off what its
	# people can use to feed what nobody sits at (vision, 24 Dec).
	if CrewDrones.on(self):
		# `helm`: as if the pilot sat there, so the pilot's own guns count as used
		# (else standing up for one battery cost them their charge).
		var idle := order.filter(func(i): return not CrewDrones.worked(self, i) and not (helm and seat_of[i] == "helm"))
		order = order.filter(func(i): return not i in idle) + idle
		# Somebody sits in the control room: it runs before the guns it fires.
		if "control" in manned_seats:
			var desk := order.filter(func(i): return Defs.family(types[i]) == "control")
			order = desk + order.filter(func(i): return not i in desk)
	# A base that lost its command deck: the gun control place holds two guns, the
	# first and the one farthest from it, so that they see all round (vision, 29 Dec),
	# whoever sits where: this comes last.
	if not helm and count_brains() == 0 and house_cp() > 0 and not groups.guns.is_empty():
		var one: int = groups.guns[0]
		var far: Array = groups.guns.duplicate()
		far.sort_custom(func(a, b): return cell_pos(a).distance_squared_to(cell_pos(one)) > cell_pos(b).distance_squared_to(cell_pos(one)))
		order = far.slice(0, 1) + [one] + order.filter(func(i): return i != one and i != far[0])
	var budget := cp_supply(helm)
	var used := 0
	for i in order:
		var c: int = Defs.MODULES[types[i]].cp
		if used + c <= budget:
			used += c
			off.erase(i)
	var hands: Array = SeatFirst.hands(self)
	if hands.any(func(i): return off.has(i)):
		# A gun somebody sits at is paid before the pilot's guns, point defence and
		# pods; before the shields only on GUNS FIRST (vision, 29 Dec: guns for shields
		# won nothing and cost one fight in three). Otherwise it has what the shields
		# leave, and stays dark without. From the top of the order down everything keeps
		# its place while the points last; nothing new comes on.
		var kept := [] if mode.order[0] == "guns" else order.filter(func(i): return Defs.family(types[i]) == "shield" and not off.has(i))
		used = 0
		for i in kept:
			used += int(Defs.MODULES[types[i]].cp)
		for i in hands:   # who sat down first comes first: nobody's gun goes dark for another person's
			var c: int = Defs.MODULES[types[i]].cp
			if kept.is_empty() or used + c <= budget:   # no shield in its way: on, even where the points do not reach
				used = mini(budget, used + c)
				off.erase(i)
			else:
				off[i] = true
		for i in order:
			var c: int = Defs.MODULES[types[i]].cp
			if i in hands or i in kept or off.has(i):
				continue
			if used + c <= budget:
				used += c
			else:
				off[i] = true
	return [used, off]


## What runs with somebody at the helm, or with nobody: one byte a part. Every peer.
func online_plan(helm: bool) -> PackedByteArray:
	var watch := house_drones.keys().filter(func(b): return house_drones[b].kind == "watch")
	var on := PackedByteArray()
	on.resize(types.size())
	var off: Dictionary = control_plan(cp_mode, helm)[1]
	for i in types.size():
		on[i] = 0 if off.has(i) else 1
	if not helm and Defs.SOLO_STATION_STAYS_ON:
		_man_stations(on)
	if not helm and crew_aboard > 0:
		# Everybody up and fighting a fire: the drones inside still help (vision).
		for i in types.size():
			if hp[i] > 0.0 and Defs.MODULES[types[i]].get("bay", "") in ["mend", "watch"]:
				on[i] = 1
	# A watch drone somebody started hunts on when the last of the crew is down
	# (vision, 24 Dec). It still needs its bay and power (BayDrones.running).
	for i: int in watch:
		if i >= 0 and i < types.size() and hp[i] > 0.0:
			on[i] = 1
	return on


## The station a player physically mans keeps working (vision knob). True = one came on.
func _man_stations(on: PackedByteArray) -> bool:
	var more := false
	if Defs.SOLO_STATION_STAYS_ON:
		for i in types.size():
			if hp[i] > 0.0 and seat_of[i] in manned_seats and on[i] == 0:
				on[i] = 1
				more = true
	return more


## Host: switch systems on in the pilot's priority order until the budget
## runs out. Broken parts cost nothing (Cosmoteer).
func assign_control() -> void:
	battle_left = maxf(0.0, Defs.REBUILD_CALM_SECS - (Defs.game_time() - maxf(last_hit, last_fired)))
	var helm := helm_manned
	if helm_manned:
		helm_empty_for = 0.0
	elif Defs.CP_HOLD_WHEN_HELM_EMPTY and online.size() == types.size() and helm_empty_for < Defs.CP_HOLD_SECONDS:
		# Nobody at the helm: for a bit it is as if the pilot still sat there, so
		# a gun they sit down at goes on. A lost cockpit: what was on runs on.
		helm_empty_for += get_physics_process_delta_time()
		if count_brains() == 0:
			if _man_stations(online):
				pack_online()
			return
		helm = true
	# Perf: same parts alive, same crew, same mode as last tick: same answer.
	var watch := house_drones.keys().filter(func(b): return house_drones[b].kind == "watch")
	var key := [alive_sig(), cp_mode, helm, crew_aboard, manned_seats, types.size(), watch, CrewDrones.points(self), hand_seats, CrewDrones.on(self), SeatFirst.on]
	if key == _ctl_key and online.size() == types.size():
		return
	_ctl_key = key
	online = online_plan(helm)
	if not helm_manned:   # also in those first seconds (vision, 29 Dec: at a gun, and it said TOO FEW CREW)
		_man_stations(online)
	cp_used = control_plan(cp_mode, helm)[0]
	pack_online()


## Host: which parts are on, a bit each.
func pack_online() -> void:
	var bits := PackedByteArray()
	bits.resize((types.size() + 7) / 8)
	for i in types.size():
		if i < online.size() and online[i] == 1:
			bits[i / 8] |= 1 << (i % 8)
	if bits != online_bits:
		online_bits = bits


func _unpack_online() -> void:
	online.resize(types.size())
	for i in types.size():
		online[i] = 1 if i / 8 < online_bits.size() and online_bits[i / 8] & (1 << (i % 8)) else 0


## Names of systems that are switched off (for HUDs). which: "" all of them,
## "control" those short of Command Points or a pilot, "ion" / "hacked" those
## an enemy or a storm knocked out for a few seconds.
func offline_summary(which := "") -> String:
	var n := {}
	for i in offline_parts(which):
		n[types[i]] = n.get(types[i], 0) + 1
	var out := []
	for t in n:
		out.append(("%dx %s" % [n[t], Clarity.part_name(t)]) if n[t] > 1 else Clarity.part_name(t))
	return ", ".join(out)


## The parts that are off now; `which`: only those off by "ion", "hacked", "field" (a magnetic field) or "control"
## (not a gun nobody sits at: that one waits for a person, not for points).
func offline_parts(which := "") -> Array:
	return range(types.size()).filter(func(i): return hp[i] > 0.0 and not is_online(i) \
		and (which != "control" or CrewDrones.worked(self, i)) \
		and (which == "" or which == ("ion" if i < ion_t.size() and ion_t[i] > 0.0 else ("hacked" if ShipSystems.hacked(self, i) else ("field" if ShipSystems.mag_dead(self, i) else "control")))))


## Player line for parts switched off by Command Points: names the parts and
## the cause a solo player can act on (vision 2026-12-16: a crewed preset
## flown alone must not read as a fault). "" when everything runs.
func offline_note(seat: String = "") -> String:
	var off := offline_summary("control")
	if off == "":
		# An ion hit is not a lack of crew (hazard tour, 23 Dec: the line told
		# a pilot in an ion storm to find more Command Points).
		var hit := offline_summary("ion")
		if hit != "":
			var off_now := range(types.size()).filter(func(i): return ShipSystems.off_secs(self, i) > 0 and ShipSystems.can_be_off(self, i))
			if off_now.is_empty():
				return ""   # only plating was hit
			var secs := 0
			for i in off_now:
				secs = maxi(secs, ShipSystems.off_secs(self, i))
			if off_now.size() > 2:
				return "OFF %d s: %d systems, back by themselves" % [secs, off_now.size()]
			return "OFF %d s: %s, back by %s" % [secs, " and ".join(off_now.map(func(i): return Clarity.part_name(types[i]))), "itself" if off_now.size() == 1 else "themselves"]
		hit = offline_summary("hacked")
		if hit != "":
			return Keybinds.fmt("HACKED: %s, hold {fix} at the probe") % hit
		return ""
	if not helm_manned and preload("res://scripts/clarity/walk_hud.gd").no_cockpit(self) != "":
		return ""   # a pilot in a bridge that was never built: the plate says why nobody flies
	if no_command():
		var dark := offline_parts("control").size()
		return "OFF: %d system%s, the COMMAND DECK is %s" % [dark, "" if dark == 1 else "s", HelmLines.command_state(self)]
	var many := off.contains(",") or off.contains("x ")
	var short := cp_needed() - cp_supply()
	var need := "need" if many else "needs"
	var cure := "%s a pilot in the %s" % [need, Clarity.brain_word(self).to_lower()] if not helm_manned else "%s more Command Points" % need
	if helm_manned and short > 0:
		var gone := lost_brain()
		if gone >= 0:
			# A full crew was told to fetch six more people when a hit took the
			# command deck and the cockpit was left to do its work (24 Dec).
			# Counted, not listed: in a list the bridge read as one more system that is off.
			var n := offline_parts("control").size()
			return "OFF: %d system%s, the %s is %s%s" % [n, "" if n == 1 else "s", _Interior.module_label(types[gone]), "LOST" if part_gone(gone) else "BROKEN", "   (P: what stays on)" if seat == "helm" else ""]
		cure = "%s %d more crew aboard (Command Points)" % [need, ceili(float(short) / float(Defs.CP_PER_PLAYER))]
	return "OFF: %s %s%s" % [off, cure, "   (P: what stays on)" if seat == "helm" else ""]


func _unpack_air() -> void:
	if air_bytes.is_empty():   # just spawned, the host's numbers come a frame later
		return
	var out := {}
	var n := 0
	for t in _Interior.tiles(self):
		if _Interior.walkable(self, t) and n < air_bytes.size():
			out[t] = air_bytes[n] / 2.55
			n += 1
	air = out
	Hazards.note_air(self)


func _unpack_doors() -> void:
	if door_bytes.is_empty():   # a changed ship had no doors for a frame or two on a friend's screen
		return
	var out := {}
	var lk := {}
	var edges: Array = _Interior.door_edges(self)
	for n in mini(edges.size(), door_bytes.size()):
		var b: int = door_bytes[n]
		if b >= 3:
			lk[edges[n]] = true
			b -= 3
		out[edges[n]] = b - 1
	doors = out
	locked_doors = lk


## True when door k is LOCKED (drawn with a bolt).
func door_locked(k: Vector4i) -> bool:
	return locked_doors.has(k) and doors.get(k, 0) == 1


func shield_radius() -> float:
	var r := radius + CELL
	for a in shield_mods.size():
		r = maxf(r, cell_pos(shield_mods[a]).length() + shield_reach(a))
	return r


## World point where a segment first reaches a live part's outer face, or
## null. Sets last_ray_cell like raycast_module.
func hull_entry(from: Vector3, to: Vector3):
	var m := raycast_module(from, to)
	if m < 0:
		return null
	var inv := global_transform.affine_inverse()
	var a: Vector3 = inv * from
	var b: Vector3 = inv * to
	if last_ray_tank != Vector3.INF:
		return global_transform * last_ray_tank
	if last_ray_lid != Vector3.INF:
		return global_transform * last_ray_lid
	var box := AABB(Vector3(last_ray_cell) * CELL - Vector3.ONE * CELL * 0.5, Vector3.ONE * CELL)
	var hit = box.intersects_segment(a, b)
	if hit == null:
		hit = box.get_center() if box.has_point(a) == false else a
	return global_transform * hit


## The clone tank on this hull as a body: [cockpit part, foot, top, radius] in the
## ship's space, [] without one; at an Outpost the eyes of its Lookout. A hit on it is a hit on the cockpit (vision, 23 Dec).
func _tank_body() -> Array:
	if _tank_for != types.size():
		_tank_for = types.size()
		_tank_solid = []
		var at: Dictionary = CloneTank.spot(self) if Respawn.clone_cockpit(self) else {}
		if not at.is_empty():
			var r: float = CloneTank.R * float(at.scale)
			var foot: Vector3 = at.pos
			var up: Vector3 = (at.dir as Vector3).normalized()
			if absf(up.y) < 0.5:
				up = Vector3.UP   # on a side it stands upright in its bracket
			_tank_solid = [int(at.part), foot + up * r, foot + up * (CloneTank.TALL * float(at.scale) - r), r]
		# The Lookout's mast stands three cells over the roof, its part is one high:
		# whoever aims at the eyes hits it (art, 29 Dec).
		for i in types.size():
			if types[i] == "lookout":
				var eyes: Vector3 = cell_pos(i) + Vector3.UP * 2.86 * CELL
				_tank_solid = [i, eyes - Vector3(1.15, 0, 0) * CELL, eyes + Vector3(1.15, 0, 0) * CELL, 0.5 * CELL]
	return _tank_solid


## Where the way a->b (ship space) first meets the tank, 0..1, or 2 = never.
func _tank_met(a: Vector3, b: Vector3) -> float:
	var t := _tank_body()
	if t.is_empty() or ghost[t[0]] or a.is_equal_approx(b):
		return 2.0
	if Geometry3D.get_closest_point_to_segment(a, t[1], t[2]).distance_to(a) < t[3]:
		return 2.0   # already in it: never stuck there
	var near := Geometry3D.get_closest_points_between_segments(a, b, t[1], t[2])
	var off: float = near[0].distance_to(near[1])
	if off > t[3]:
		return 2.0
	return clampf((a.distance_to(near[0]) - sqrt(t[3] * t[3] - off * off)) / a.distance_to(b), 0.0, 1.0)


var _tank_for := -1
var _tank_solid: Array = []
var last_ray_tank := Vector3.INF   # the last raycast_module met the clone tank here


var last_ray_lid := Vector3.INF   # ... or an Outpost's shut vault lid here

## Where the way a->b (ship space) first meets the shut lid over the vault, 0..1, or
## 2 = never. What looks solid is solid (vision, 29 Dec): a shot bursts on it and is a
## hit on the shut vault. Open, the frames stop nothing.
func _lid_met(a: Vector3, b: Vector3) -> float:
	if not BattleStations.has(self) or arena_node == null or a.is_equal_approx(b):
		return 2.0
	var v := types.find("vault")
	if v < 0 or ghost[v] or hp[v] <= 0.0:
		return 2.0
	var box := AABB(VaultLid.BOX.position + cell_pos(v), VaultLid.BOX.size)
	if box.has_point(a):
		return 2.0   # already in it: never stuck there
	var met = box.intersects_segment(a, b)
	if met == null or not BattleStations.lid_down(self, arena_node):
		return 2.0
	return a.distance_to(met) / a.distance_to(b)


## Finds the alive module cell hit by a segment (world space), or -1.
func raycast_module(from: Vector3, to: Vector3) -> int:
	var inv := global_transform.affine_inverse()
	var a := inv * from
	var b := inv * to
	var tank := _tank_met(a, b)
	last_ray_tank = Vector3.INF
	var lid := _lid_met(a, b)
	last_ray_lid = Vector3.INF
	var steps := int(ceil(a.distance_to(b) / (0.35 * CELL))) + 1
	for s in steps + 1:
		if float(s) / float(steps) >= tank:
			last_ray_tank = a.lerp(b, tank)
			last_ray_cell = cells[_tank_solid[0]]
			return _tank_solid[0]
		if float(s) / float(steps) >= lid:
			last_ray_lid = a.lerp(b, lid)
			var v := types.find("vault")
			last_ray_cell = cells[v]
			return v
		var p := a.lerp(b, float(s) / float(steps))
		var c := Vector3i(roundi(p.x / CELL), roundi(p.y / CELL), roundi(p.z / CELL))
		var idx: int = cell_owner.get(c, -1)
		if idx >= 0 and not ghost[idx]:
			last_ray_cell = c
			return idx
	return -1


func damage_module(i: int, amount: float, splash: float, arena: Node) -> void:
	_hurt(i, amount, arena)
	if splash > 0.0:
		var center := cell_pos(i) / CELL
		for j in cells.size():
			if j != i and not ghost[j]:
				var d := (cell_pos(j) / CELL).distance_to(center)
				if d <= splash:
					_hurt(j, amount * 0.5 * (1.0 - d / (splash + 0.01)), arena)
	_check_destroyed(arena)


func damage_shield(amount: float, arc := -1) -> void:
	if arc < 0:
		arc = 0
	if arc >= shield_arc_hp.size() or has_meta("covered"):
		return
	var was: float = shield_arc_hp[arc]
	shield_arc_hp[arc] = maxf(0.0, shield_arc_hp[arc] - amount)
	_arc_delay[arc] = maxf(_arc_delay[arc], float(Defs.MODULES[types[shield_mods[arc]]].regen_delay) if arc < shield_mods.size() else Defs.MODULES.shield.regen_delay)
	# Cosmoteer: a shield broken under focused fire collapses and stays down
	# while it reboots, then regrows from nothing (vision 2026-12-09).
	if was > 0.0 and shield_arc_hp[arc] <= 0.0:
		_arc_delay[arc] = maxf(_arc_delay[arc], Defs.SHIELD_REBOOT_TIME)
	last_hit = Defs.game_time()
	shield_hp = 0.0
	for v in shield_arc_hp:
		shield_hp += v
	_shield_hit.rpc()


## Steady drain (star heat): unlike a hit it does not hold back regrowth, so
## an arc holds while its recharge beats the drain. Returns what it could not
## hold (only when the arc collapses; then it reboots like a broken shield).
var _drain_glow := 0.0
func drain_shield(amount: float, arc: int) -> float:
	if arc < 0 or arc >= shield_arc_hp.size():
		return amount
	var was: float = shield_arc_hp[arc]
	if was <= 0.0:
		return amount
	_heat_acc += amount
	shield_heat_arc = arc
	# Holding heat costs extra shield energy from the generator's store; what
	# the store cannot pay comes off the arc itself.
	var extra := amount * maxf(0.0, Defs.SUN_SHIELD_COST - 1.0)
	var g: int = shield_mods[arc] if arc < shield_mods.size() else -1
	if g >= 0 and extra > 0.0 and store_max[g] > 0.0:
		var per: float = Defs.MODULES[types[g]].get("seg_hp", 100.0)
		var pay := minf(extra, store[g] * per)
		store[g] = maxf(0.0, store[g] - pay / per)
		extra -= pay
	shield_arc_hp[arc] = maxf(0.0, was - amount - extra)
	var left := 0.0
	if shield_arc_hp[arc] <= 0.0:
		_arc_delay[arc] = maxf(_arc_delay[arc], Defs.SHIELD_REBOOT_TIME)
		left = maxf(0.0, amount + extra - was)
	shield_hp = 0.0
	for v in shield_arc_hp:
		shield_hp += v
	var now := Time.get_ticks_msec() / 1000.0
	if now - _drain_glow > 0.35 or left > 0.0:
		_drain_glow = now
		_shield_hit.rpc()   # the bubble glows where it takes the heat
	return left


## Pilot stances (Cosmoteer-style "attack with this side"). Each entry:
## name, ship-local direction that points at the target, lock-on pose.
const STANCE_FACES := [
	["NOSE", Vector3.FORWARD, Vector3.ZERO],
	["LEFT SIDE", Vector3.LEFT, Vector3(0, -PI / 2.0, 0)],
	["RIGHT SIDE", Vector3.RIGHT, Vector3(0, PI / 2.0, 0)],
	["TOP", Vector3.UP, Vector3(-PI / 2.0, 0, 0)],
	["BELLY", Vector3.DOWN, Vector3(PI / 2.0, 0, 0)],
]


## Longest range at which every working gun still reaches.
func weapon_reach() -> float:
	var r := INF
	for i in types.size():
		var m: Dictionary = Defs.MODULES.get(types[i], {})
		if m.has("weapon") and hp[i] > 0.0 and not ghost[i] and Defs.WEAPONS.has(m.weapon):
			r = minf(r, float(Defs.WEAPONS[m.weapon].range))
	return 600.0 if r == INF else r


## Outward facing of shield arc a, ship-local.
func arc_dir(a: int) -> Vector3:
	var f: String = facing_of[shield_mods[a]] if shield_mods[a] < facing_of.size() else ""
	if DesignLib.FACING_DIRS.has(f):
		return DesignLib.FACING_DIRS[f]
	# Unset = outward along the main axis, as the builder draws its arc
	# (DesignLib.arc_dir_of): a diagonal here disagreed with the builder and
	# gave the part model an infinite stretch (cold run 3, 2026-12-19).
	var c := cell_pos(shield_mods[a]) / CELL
	c.y = 0.0
	if c.length() < 0.1:
		return Vector3.FORWARD
	return Vector3(signf(c.x), 0, 0) if absf(c.x) > absf(c.z) else Vector3(0, 0, signf(c.z))


## Shields are physical (Cosmoteer): generator a projects a spherical cap of
## radius shield_reach(a) around its own centre, shield_half(a) degrees either
## side of arc_dir(a). Parts outside the cap are bare.
## Seconds until broken shield arc a comes back (whole seconds, synced);
## 0 when it is up or simply recharging.
func shield_reboot_left(a: int) -> float:
	return float(reboot_bytes[a]) if a < reboot_bytes.size() else 0.0


func shield_reach(a: int) -> float:
	return float(Defs.MODULES[types[shield_mods[a]]].get("reach", 6.0)) * CELL


func shield_half(a: int) -> float:
	return float(Defs.MODULES[types[shield_mods[a]]].get("arc_half", 45.0))


## Every shield surface a segment (world) crosses from outside, nearest
## first: [{arc, point, t}]. min_frac: only arcs at least that strong.
func shield_blocks(from: Vector3, to: Vector3, min_frac := 0.0) -> Array:
	var out := []
	if not alive:
		return out
	var inv := global_transform.affine_inverse()
	var a0: Vector3 = inv * from
	var a1: Vector3 = inv * to
	var seg := a1 - a0
	var slen := seg.length()
	if slen < 0.0001:
		return out
	var dv := seg / slen
	for a in shield_mods.size():
		if hp[shield_mods[a]] <= 0.0 or shield_arc_hp[a] <= 1.0 or shield_arc_hp[a] < min_frac * arc_max(a):
			continue
		var c: Vector3 = cell_pos(shield_mods[a])
		var r := shield_reach(a)
		var oc := a0 - c
		if oc.length() <= r:
			continue   # starts inside the bubble: shields stop shots from outside only
		var bq := oc.dot(dv)
		var disc := bq * bq - (oc.length_squared() - r * r)
		if disc < 0.0:
			continue
		var t := -bq - sqrt(disc)
		if t < 0.0 or t > slen:
			continue
		var pt := a0 + dv * t
		if rad_to_deg(arc_dir(a).angle_to((pt - c).normalized())) > shield_half(a):
			continue
		out.append({"arc": a, "point": global_transform * pt, "t": t})
	out.sort_custom(func(x, y): return x.t < y.t)
	return out


## The first shield a straight line from a world point to this ship's centre
## (or to "to") would run into, or -1. Callers ask "does a shield stand
## between me and them?".
func shield_arc_for(world: Vector3, min_frac := 0.0, to = null) -> int:
	var b := shield_blocks(world, global_position if to == null else to, min_frac)
	return b[0].arc if not b.is_empty() else -1


@rpc("authority", "call_local", "unreliable")
func _shield_hit() -> void:
	shield_hit_time = Time.get_ticks_msec() / 1000.0


func _hurt(i: int, amount: float, arena: Node) -> void:
	if ghost[i] or has_meta("covered"):
		return   # covered: a crew member is still under the loading cover (nobody is shot under it)
	if wreck >= 0.0 and FieldPost.is_post(self):
		FieldPost.count_hit(self, amount)
	if hp[i] <= 0.0:
		_ruin(i, amount, arena)
		return
	amount *= BattleStations.through(self, i, arena)
	last_hit = Defs.game_time()
	ShipSystems.on_part_hit(self, i, amount, arena)
	if hp[i] <= 0.0:
		return   # the hit blew its beam array
	var v := maxf(0.0, hp[i] - amount)
	# Overkill carries on (Cosmoteer): a hit far bigger than what the part had
	# left wears it through at once, so heavy hits break tiles off early.
	var overkill := maxf(0.0, amount - hp[i])
	if v <= 0.0 and has_meta("tutorial_safe") and Defs.family(types[i]) in ["reactor", "helm", "bridge", "command"]:
		v = 1.0   # Flight School: the brain and heart survive, so the lesson goes on
	elif v <= 0.0 and has_meta("tutorial_guns") and Defs.family(types[i]) == "laser":
		v = 1.0   # the lesson's only gun: a lucky hit broke it and its charge started over
	if has_meta("mercy") and i in get_meta("mercy"):
		v = maxf(v, minf(hp[i], max_hp[i] * Warhead.SPARED))   # its last brain and reactor outlive the first warhead
	if wearing:
		worn[i] = float(worn.get(i, 0.0)) + hp[i] - v
	set_module_hp.rpc(i, v)
	if v <= 0.0:
		arena.log_event("module_destroyed", {"ship": display_name(), "team": team, "module": types[i]})
		if Defs.family(types[i]) == "reactor":
			_reactor_blast(i, arena)
		elif Defs.MODULES[types[i]].has("pop_damage"):
			# Small parts that pop (G: thrusters "mildly prone to popping").
			_blast(i, 1.1, Defs.MODULES[types[i]].pop_damage, arena)
		ShipSystems.on_part_destroyed(self, i, arena)
		if overkill > 0.0 and not ghost[i] and hp[i] <= 0.0:
			_ruin(i, overkill, arena)


## Host: a hit shoves and twists the ship by its weight (Cosmoteer-like), so
## a heavy volley visibly rocks it; the pilot (and autopilot) steady it again.
## world_point: where it struck; dir: the shot's travel; power: raw damage.
func take_impulse(world_point: Vector3, dir: Vector3, power: float) -> void:
	if not alive or not has_family("thruster"):
		return   # bases are anchored
	var mass := maxf(float(total_cells), 4.0)
	var dv: Vector3 = dir.normalized() * minf(power * Defs.KNOCK_LINEAR / mass, Defs.KNOCK_MAX_DV)
	velocity += dv
	var r: Vector3 = global_transform.affine_inverse() * world_point
	var f: Vector3 = (global_basis.inverse() * dir).normalized()
	var arm := maxf(radius * 0.5, CELL)
	var tq: Vector3 = r.cross(f) * power * Defs.KNOCK_ANGULAR / (mass * arm * arm)
	# ang_velocity is (about +X, about +Y, about -Z).
	ang_velocity += Vector3(tq.x, tq.y, -tq.z).limit_length(Defs.KNOCK_MAX_SPIN)


# --- Breaking apart (Cosmoteer) --------------------------------------------------
# Two stages per part (G 2026-12-10, "yes" to vision's proposal):
#  1 BROKEN (hp 0, FTL): offline, still there, walkable, holds the ship
#    together, repaired by hand for free.
#  2 DESTROYED (more damage on a broken part, Defs.RUIN_SHARE of its max HP):
#    it flies off, its slot is a hole to space (a ghost/blueprint part the
#    crew can't walk through), sections it held drift away as salvage, and
#    it is rebuilt only with materials.

var ruin: PackedFloat32Array = []   # host: damage taken while broken
## Every peer: 1 = destroyed in this match (a hole where a part was, shown
## as an empty outline), as opposed to a blueprint part never built. Cleared
## when the crew rebuilds it.
var lost: PackedByteArray = []


## Stage 2: the part is destroyed or broke off: a hole, nobody walks there.
func part_gone(i: int) -> bool:
	return ghost[i] == 1 and i < lost.size() and lost[i] == 1


## 0..1: how close a broken part is to being destroyed (same as ruin_frac).
func part_doom(i: int) -> float:
	return ruin_frac(i)


## The marks over a part your own ship lost: 1 = shown .. 0 = gone. They say what
## went, then leave the torn hole to speak; Tab and being on foot (where it is
## built again) bring them back (vision, 28 Dec).
const LOST_MARK := 3.0        # s
const LOST_MARK_FADE := 0.6   # s of them it fades
var lost_at := {}             # part -> game time it went

func lost_mark(i: int) -> float:
	if Clarity.informed or Clarity.walking:
		return 1.0
	return clampf((float(lost_at.get(i, -INF)) + LOST_MARK - Defs.game_time()) / LOST_MARK_FADE, 0.0, 1.0)


func _mark_lost(i: int) -> void:
	if lost.size() != types.size():
		lost.resize(types.size())
	lost[i] = 1
	lost_at[i] = Defs.game_time()
	# Nobody goes on aiming at a hole.
	if arena_node and is_inside_tree() and multiplayer.is_server():
		for o in arena_node.ships.values():
			if o.target_id == ship_id and o.target_module == i:
				o.target_module = -1
var ruin_shown: PackedByteArray = []  # every peer: 0..4 quarters to destruction (art: cracks/smoke)


## Damage that lands on a broken part wears it toward destruction.
func _ruin(i: int, amount: float, arena: Node) -> void:
	if has_meta("tutorial_safe"):
		return   # Flight School: your ship's parts break but never fly off
	if ruin.size() != types.size():
		ruin.resize(types.size())
	ruin[i] += amount
	var need: float = max_hp[i] * Defs.RUIN_SHARE
	if ruin[i] >= need and has_meta("mercy") and Warhead.holds_much(self, i):
		ruin[i] = need * 0.9   # it stays as a broken frame: one warhead does not cut a frigate in two
	if ruin[i] >= need:
		ruin[i] = 0.0
		arena.log_event("part_lost", {"ship": display_name(), "team": team, "module": types[i], "i": i, "cells": str(cells_of(i))})
		_destroy_part.rpc(i)
		break_off_loose(arena, i)
		_check_destroyed(arena)
		return
	var q := clampi(int(4.0 * ruin[i] / need), 0, 3)
	if ruin_shown.size() != types.size() or ruin_shown[i] != q:
		_set_ruin.rpc(i, q)


## 0..1: how close broken part i is to being destroyed (for looks).
func ruin_frac(i: int) -> float:
	if i >= ruin_shown.size() or ghost[i] or hp[i] > 0.0:
		return 0.0
	return float(ruin_shown[i]) / 4.0


@rpc("authority", "call_local", "reliable")
func _set_ruin(i: int, q: int) -> void:
	if ruin_shown.size() != types.size():
		ruin_shown.resize(types.size())
	ruin_shown[i] = q
	if i < _mats.size():
		_paint(i)


## Every peer: a strange warhead converted the ship. Every part is dead
## (the host's _check_destroyed then ends it); ArtFx.strange_death draws it.
@rpc("authority", "call_local", "reliable")
func _strange_erase(at: Vector3, by: int) -> void:
	set_meta("erased", true)   # every peer: its death is a vanishing, not a blast
	set_meta("erased_at", to_local(at))
	if arena_node:
		arena_node.strange_heard(self, at, by)
	for i in hp.size():
		hp[i] = 0.0


## Every peer: part i is destroyed, it flies off and leaves a hole.
@rpc("authority", "call_local", "reliable")
func _destroy_part(i: int) -> void:
	if ghost[i]:
		return
	_shed_shard(i)
	ghost[i] = 1
	hp[i] = 0.0
	_mark_lost(i)
	if ruin_shown.size() == types.size():
		ruin_shown[i] = 0
	if i < _mats.size():
		_paint(i)

## Every peer: a failed pass, not a shot, took the last of its saw arm (Saws.used_up).
var saw_used := false

@rpc("authority", "call_local", "reliable")
func saw_worn(used: bool) -> void:
	saw_used = used


## Speed (m/s) a broken-off section drifts away from its ship at, plus spin.
const BREAK_DRIFT := 3.0
const BREAK_SPIN := 0.5


## True when part j is there (built; working or broken): it holds the ship
## together. Only destroyed parts (holes) don't.
func _holds(j: int) -> bool:
	return j >= 0 and not ghost[j]


## Live parts touching part i (sharing a cell face).
func touching(i: int) -> Array:
	var out := []
	for p in cells_of(i):
		for dv in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK]:
			var j: int = cell_owner.get(p + dv, -1)
			if j != i and _holds(j) and not out.has(j):
				out.append(j)
	return out


## Groups of live parts joined face to face: [[part indices], ...].
func part_groups() -> Array:
	var seen := {}
	var groups := []
	for i in types.size():
		if not _holds(i) or seen.has(i):
			continue
		var g := [i]
		seen[i] = true
		var k := 0
		while k < g.size():
			for j in touching(g[k]):
				if not seen.has(j):
					seen[j] = true
					g.append(j)
			k += 1
		groups.append(g)
	return groups


## Host, after a part is destroyed: as in Cosmoteer, every section no longer
## joined through live parts to the main body (the biggest group with a
## working helm, bridge or command deck) breaks away and drifts off as a
## wreck that can be salvaged. Its slots stay on the ship as blueprint
## (ghost) parts the crew can rebuild. Shooting out the parts that hold a
## ship together is a real tactic (G 2026-12-09).
func break_off_loose(arena: Node, lost := -1) -> void:
	if not alive or not multiplayer.is_server():
		return
	# Only groups the lost part used to join can have come loose now (a
	# design half-printed with blueprint gaps is left alone).
	var near := {}
	if lost >= 0:
		for p in cells_of(lost):
			for dv in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK]:
				var j: int = cell_owner.get(p + dv, -1)
				if j != lost and _holds(j):
					near[j] = true
	var groups := part_groups()
	if groups.size() < 2:
		return
	var main := -1
	for gi in groups.size():
		var brain := false
		for j in groups[gi]:
			if Defs.family(types[j]) in Defs.BRAINS:
				brain = true
				break
		if brain and (main < 0 or groups[gi].size() > groups[main].size()):
			main = gi
	if main < 0:
		return   # no brain left: the ship is going anyway
	for gi in groups.size():
		if gi == main:
			continue
		var g: Array = groups[gi]
		if design.get("base", false) and g.size() > groups[main].size():
			continue   # shot loose round its heart, a base does not lose the bigger half, guns and all
		if lost >= 0:
			var touched := false
			for j in g:
				if near.has(j):
					touched = true
					break
			if not touched:
				continue
		var centre := Vector3.ZERO
		for j in g:
			centre += cell_pos(j)
		centre /= float(g.size())
		var out_dir: Vector3 = (global_basis * centre).normalized() if centre.length() > 0.1 else Vector3.UP
		var vel: Vector3 = velocity + out_dir * BREAK_DRIFT * randf_range(0.7, 1.3)
		var spin: Vector3 = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * BREAK_SPIN * randf_range(0.4, 1.0)
		var wid := -1
		var world_c: Vector3 = global_transform * centre
		if Economy.current:
			var pool := {}
			for j in g:
				EconDefs.add_to(pool, EconDefs.scrap_of(self, j))
			var ext := 0.0
			for j in g:
				ext = maxf(ext, cell_pos(j).distance_to(centre))
			wid = Economy.current.add_wreck(world_c, ext + CELL, pool, Economy.builder_team(self), null, false, [], Basis.IDENTITY, system)
			arena.drifting_wrecks.append({"id": wid, "p0": world_c, "vel": vel, "t": 0.0})
		arena.log_event("broke_off", {"ship": display_name(), "parts": g.size()})
		_break_away.rpc(PackedInt32Array(g), wid, vel, spin)


## Every peer: the parts of group g leave the ship as one drifting chunk
## (their own models), and their slots become blueprint parts.
@rpc("authority", "call_local", "reliable")
func _break_away(g: PackedInt32Array, wid: int, vel: Vector3, spin: Vector3) -> void:
	if _meshes.size() == types.size() and arena_node and DisplayServer.get_name() != "headless":
		var centre := Vector3.ZERO
		for j in g:
			centre += cell_pos(j)
		centre /= float(g.size())
		var chunk := WreckChunk.new()
		chunk.name = "Chunk"
		arena_node._fx_root.add_child(chunk)
		chunk.global_transform = global_transform * Transform3D(Basis.IDENTITY, centre)
		for j in g:
			var piece: Node3D = copy_part(j)
			piece.position = cell_pos(j) - centre
			FarHull.keep_detail(piece)
			chunk.add_child(piece)
		chunk.vel = vel
		chunk.spin = spin
		chunk.start()
		ArtFx.burn_piece(chunk, CELL * 1.5, true)
		if wid >= 0 and Economy.current and Economy.current.view:
			Economy.current.view._wreck_nodes[wid] = chunk
		elif wid >= 0:
			pass
		else:
			chunk.life = 90.0
			chunk.fade_time = 6.0
	for j in g:
		ghost[j] = 1
		hp[j] = 0.0
		_mark_lost(j)
		if j < _mats.size():
			_paint(j)
	_far_lamps_follow_power()


## Every peer, when part i is destroyed: its model flies off the hull as a
## tumbling, burnt shard (the slot keeps a charred stub to repair), so the
## ship visibly comes apart during the fight instead of all at the end.
func _shed_shard(i: int) -> void:
	if i >= _meshes.size() or arena_node == null or DisplayServer.get_name() == "headless":
		return
	var shard := WreckChunk.new()
	arena_node._fx_root.add_child(shard)
	shard.global_transform = global_transform * _meshes[i].transform
	var piece: Node3D = copy_part(i)
	piece.transform = Transform3D.IDENTITY
	piece.scale = Vector3.ONE * 0.8
	FarHull.keep_detail(piece)
	shard.add_child(piece)
	var out_dir: Vector3 = (global_basis * cell_pos(i)).normalized() if cell_pos(i).length() > 0.1 else global_basis.y
	shard.vel = velocity + (out_dir + Vector3(randf_range(-0.4, 0.4), randf_range(-0.2, 0.6), randf_range(-0.4, 0.4))).normalized() * randf_range(5.0, 9.0)
	shard.spin = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(1.5, 3.5)
	shard.drag = 0.25
	shard.life = 7.0
	shard.fade_time = 2.0
	shard.start()
	ArtFx.burn_piece(shard, CELL, false)


## A dying reactor explodes and wrecks what is around it.
func _reactor_blast(i: int, arena: Node) -> void:
	if count_alive("reactor") == 0 and count_brains() > 0:
		set_meta("heart_first", true)   # NearEnd.why
	arena.reactor_exploded(self, i)
	var d0: Dictionary = Defs.MODULES[types[i]]
	_blast(i, d0.get("blast_radius", Defs.REACTOR_BLAST_RADIUS), d0.get("blast_damage", Defs.REACTOR_BLAST_DAMAGE), arena)
	_blast_outward(i, arena)


## The blast also reaches out of the hull (vision 2026-12-10: a ship that
## sits on top of the one it kills gets hurt). Parts of other ships within
## Defs.DEATH_BLAST_REACH metres of the reactor take falling-off damage;
## bigger reactors (blast_damage) throw harder. Shields don't stop it.
func _blast_outward(i: int, arena: Node) -> void:
	var center: Vector3 = global_transform * cell_pos(i)
	var power := _blast_power(i)
	var reach := _blast_reach(i)
	for id in arena.ships:
		var o = arena.ships[id]
		if o == self or not o.alive or not arena.same_space(self, o) or o.global_position.distance_to(center) > o.radius + reach:
			continue
		var hit := false
		for k in o.cells.size():
			if o.hp[k] <= 0.0 or o.ghost[k]:
				continue
			var d: float = (o.global_transform * o.cell_pos(k)).distance_to(center)
			if d < reach:
				o._hurt(k, Defs.DEATH_BLAST_DAMAGE * power * (1.0 - d / reach), arena)
				hit = true
		if hit:
			o.take_impulse(o.global_position, o.global_position - center, Defs.DEATH_BLAST_DAMAGE * power * 3.0)
			arena.log_event("death_blast", {"from": display_name(), "hit": o.display_name()})
			o._check_destroyed(arena)


func _blast_power(i: int) -> float:
	return float(Defs.MODULES[types[i]].get("blast_damage", Defs.REACTOR_BLAST_DAMAGE)) / Defs.REACTOR_BLAST_DAMAGE


## Metres from reactor i its blast reaches outside the hull.
func _blast_reach(i: int) -> float:
	return Defs.DEATH_BLAST_REACH * sqrt(maxf(_blast_power(i), 0.2))


## How deep ship `o` is in what this ship's reactors reach when they blow:
## metres it must back off until no part of it is hurt; 0 = out of it.
func blast_over(o: Node) -> float:
	var deep := 0.0
	for i in types.size():
		if hp[i] <= 0.0 or Defs.family(types[i]) != "reactor":
			continue
		var center: Vector3 = global_transform * cell_pos(i)
		var reach := _blast_reach(i)
		if o.global_position.distance_to(center) > o.radius + reach:
			continue
		for k in o.cells.size():
			if o.hp[k] > 0.0 and not o.ghost[k]:
				deep = maxf(deep, reach - (o.global_transform * o.cell_pos(k)).distance_to(center))
	return deep


## Damage around part i, falling off with distance (cells).
func _blast(i: int, radius_cells: float, damage: float, arena: Node) -> void:
	for j in cells.size():
		if j != i and not ghost[j]:
			var d := cell_gap(i, j)
			if d <= radius_cells:
				_hurt(j, damage * (1.0 - d / (radius_cells + 0.5)), arena)


## The living enemy this ship is locked on, or null.
func enemy_target() -> Node:
	if arena_node == null or target_id == 0:
		return null
	var t = arena_node.ships.get(target_id)
	return t if t != null and is_instance_valid(t) and t.alive and t.team != team else null


## No cockpit or bridge (`brain`), or no reactor, any more. One the yard still
## has to build in a changed ship is not lost (cold run at the dock, 29 Dec).
func core_lost(brain: bool) -> bool:
	if (count_brains() if brain else count_alive("reactor")) > 0:
		return false
	var planned := false
	for i in types.size():
		if types[i] in Defs.BRAINS if brain else Defs.family(types[i]) == "reactor":
			if not ghost[i] or part_gone(i):
				return true
			planned = true
	return not planned


func _check_destroyed(arena: Node) -> void:
	if not alive or has_meta("mercy"):
		return
	# Critical systems, Cosmoteer style: without its helm (brain) or reactor
	# (heart) the ship is out. Also out when most of it is wrecked.
	if has_meta("tutorial_safe"):
		return
	# A home base is no ship (vision 23 Dec): losing its reactor or command
	# room shuts things down, only wrecking the whole structure ends it. A field
	# post without its reactor is a wreck to take (vision 24 Dec).
	var heart_gone: bool = count_alive("reactor") == 0 if FieldPost.is_post(self) else (not design.get("base", false) and (core_lost(true) or core_lost(false)))
	var wrecked: bool = Outpost.hull_left(self) < Outpost.WRECKED_BELOW if design.get("base", false) else rest_fraction() < 0.35
	if wrecked or heart_gone:
		alive = false
		cloak = Cloak.OFF
		arena.log_event("ship_destroyed", {"ship": display_name(), "team": team})
		destroyed.emit(self)
