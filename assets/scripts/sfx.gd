class_name Sfx
## Sound effects (assets/sfx/*.wav): recorded library sounds (CC0 / CC BY, see
## assets/LICENSES.md), layered and levelled by assets/src/sfx/build_sfx.py.
##
##   Sfx.play("hook_bite", world_pos)         3D one-shot
##   Sfx.ui("ui_volley_ready")                flat (HUD) one-shot
##   Sfx.loop("fire_loop", node)              looping 3D sound on a node
##
## A few voices per sound at most, so a 10-gun volley stays a punch and not
## a wall of noise. Distances are metres (3 m ship cells).

const DIR := "res://assets/sfx/"
const MAX_VOICES := 6
## Per sound: base volume (dB) and how far it carries (unit size, metres).
const MIX := {
	"laser_fire": [-6.0, 60.0], "rocket_launch": [-4.0, 80.0],
	"laser_fire_s": [-10.0, 45.0], "laser_fire_m": [-8.0, 60.0], "laser_fire_l": [-5.0, 110.0],
	"cannon_fire_s": [-7.0, 60.0], "cannon_fire_m": [-4.0, 90.0], "cannon_fire_l": [-1.0, 160.0],
	"missile_launch_s": [-7.0, 55.0], "missile_launch_m": [-4.0, 80.0], "missile_launch_l": [-1.0, 130.0],
	"pd_fire": [-2.0, 30.0], "pd_drone": [-1.0, 30.0], "crew_fall": [-3.0, 20.0], "spike_snap": [-4.0, 60.0], "drone_roll_loop": [0.0, 6.0], "player_step": [-8.0, 6.0], "mate_aboard": [-5.0, 20.0], "sling_go": [-10.0, 60.0], "low_air": [-6.0, 0.0], "post_blow": [-8.0, 0.0], "post_silent": [-5.0, 0.0], "base_blow": [-3.0, 0.0], "gate_seen": [-8.0, 0.0], "sonar_ping": [-10.0, 0.0], "zoltan_burst": [-5.0, 20.0], "crystal_close": [-3.0, 20.0], "crystal_open": [0.0, 20.0], "airless_loop": [-14.0, 12.0], "drone_break": [-3.0, 30.0], "hit_hull": [-7.0, 70.0], "strange_take": [-1.0, 300.0], "hit_laser": [-11.0, 60.0], "hit_missile": [-4.0, 80.0], "hit_heavy": [-8.9, 120.0],
	"hit_shield": [-6.0, 70.0], "shield_down": [-2.0, 120.0], "part_destroyed": [-2.0, 100.0],
	"explosion_small": [-3.0, 90.0], "explosion_large": [0.0, 200.0], "explosion_huge": [3.0, 600.0],
	"reactor_blast": [1.0, 300.0], "door": [-8.0, 12.0], "thruster_loop": [-16.0, 25.0],
	"fire_loop": [-10.0, 10.0], "breach_loop": [-10.0, 10.0], "repair_loop": [-12.0, 8.0],
	"door_close": [-8.0, 12.0], "hatch": [-6.0, 14.0], "footstep_metal": [-13.0, 6.0], "interior_hum_loop": [-14.0, 10.0],
	"pickup": [-8.0, 6.0], "put_down": [-8.0, 8.0], "plug_in": [-6.0, 8.0], "charge_loop": [-12.0, 5.0],
	"cell_ready": [-8.0, 8.0], "power_off": [-7.0, 14.0], "man_station": [-8.0, 6.0], "extinguish_loop": [-8.0, 8.0],
	"build_place": [-6.0, 0.0], "build_remove": [-6.0, 0.0], "build_invalid": [-6.0, 0.0], "deal_done": [-9.0, 0.0], "closing": [-11.0, 0.0], "ship_bell": [-6.0, 0.0], "shield_back": [-12.0, 0.0], "works_again": [-7.0, 14.0],
	"ui_hover": [-10.0, 0.0], "ui_back": [-6.0, 0.0],
	"ion_fire": [-6.0, 55.0], "missile_ignite": [-6.0, 70.0], "shot_intercept": [-6.0, 60.0],
	# v4: every part family breaks with its own sound; ship deaths in beats.
	"break_hull": [-2.0, 100.0], "break_armor": [-2.0, 110.0], "break_weapon": [-2.0, 100.0], "break_thruster": [-2.5, 100.0],
	"break_laser": [-2.0, 100.0], "break_cannon": [-2.0, 100.0], "break_rocket": [-2.0, 100.0], "break_medbay": [-3.0, 100.0], "break_oxygen": [-2.0, 100.0], "break_jump": [-2.0, 100.0], "break_booster": [-1.0, 100.0], "break_bridge": [-1.0, 120.0],
	"break_shield": [-2.0, 100.0], "break_storage": [-2.0, 90.0], "break_machine": [-3.0, 90.0],
	"death_crumble": [-2.0, 250.0], "death_bam_s": [0.0, 250.0], "death_bam_m": [3.0, 400.0], "death_bam_l": [7.0, 700.0],
	"death_wave": [0.0, 400.0],
	# v0.15 fight boost: ignition + afterburner roar; resting boosters tick as they cool; a soft relight when ready.
	"boost_burst": [-14.0, 60.0], "boost_rest_loop": [-7.0, 24.0], "boost_ready": [-9.0, 30.0],
	# Boosting against a hook: your own hull groans (level/pitch by hook_strain); a clear crack when it tears.
	"hulk_hum_loop": [-5.0, 30.0], "hook_strain_loop": [-2.0, 20.0], "hook_tear": [-4.0, 60.0],
	# Cruise (own ship only): charge spool while Shift charges, engage catch, wind-down on release.
	"cruise_charge": [-4.0, 40.0], "cruise_engage": [-6.0, 40.0], "cruise_wind": [-7.0, 40.0],
	# Jumps (Space): drive charge (own ship), count-in, go / arrive (near), emergency pulses (near, others too).
	"jump_charge_loop": [-6.0, 40.0], "jump_tick": [-6.0, 40.0], "jump_go": [-2.0, 120.0], "jump_arrive": [-3.0, 120.0], "jump_pulse": [-8.0, 150.0],
	# Answers to what a crew just did (near only): emergency jump stopped, hook bites, tractor takes hold, a door gives way.
	"cloak_go": [-5.0, 150.0], "cloak_back": [-5.0, 150.0], "line_strain_loop": [-6.0, 0.0],
	"warhead_load": [-7.0, 40.0], "warhead_doors": [-2.0, 150.0], "warhead_doors_loop": [-10.0, 60.0], "warhead_away": [-3.0, 150.0], "warhead_burn_loop": [-4.0, 60.0],
	"warhead_roar_loop": [-6.0, 0.0], "strange_near": [-11.0, 0.0], "strange_near_loop": [-3.5, 0.0], "strange_top_loop": [-10.0, 0.0], "warhead_roar_near_loop": [-12.0, 0.0], "warhead_crack": [-7.0, 80.0], "warhead_blast": [-1.0, 250.0], "warhead_blast_shield": [-7.0, 250.0],
	"mine_rock_loop": [-13.0, 20.0], "mine_metal_loop": [-13.0, 20.0], "mine_piece": [-12.0, 25.0], "bin_stone": [-18.0, 20.0], "bin_metal": [-14.0, 20.0], "hold_full": [-11.0, 40.0],
	"dock_out": [-9.0, 20.0], "dock_in": [-10.5, 20.0], "dock_work_loop": [-12.0, 20.0], "yard_loop": [-12.0, 60.0], "yard_done": [-10.5, 70.0],
	"grinder_loop": [-3.0, 35.0], "grinder_jam": [-2.0, 40.0],
	"jump_lost": [-3.0, 150.0], "hook_bite": [-7.0, 60.0], "tractor_grab": [-1.0, 60.0], "door_broken": [-4.0, 14.0],
	# At the Core itself (near): lifted out, knocked loose, passed to a ship, set down in a vault, breaking.
	"core_grab": [-4.0, 40.0], "core_drop": [-2.0, 60.0], "core_handoff": [-4.0, 60.0], "core_set": [-1.0, 40.0], "core_break": [-3.0, 60.0],
	# Boarding: teleporter leaving / arriving, pod off / in, docking spike, a hatch being forced, spacewalk out / in.
	# Respawn stations, taking a ship, bolted doors (vision 23 Dec). A take's throws are timed by combat_arena._take_sounds.
	"wake_medbay": [-6.0, 30.0], "wake_clone": [-9.0, 30.0], "take_throw": [-3.0, 40.0], "hand_shot": [-1.2, 30.0], "hand_shot_drone": [-2.8, 30.0], "take_drop": [-3.0, 40.0],
	"door_bolt": [-8.0, 20.0], "door_unbolt": [-9.0, 20.0], "door_pry_loop": [-4.0, 25.0],
	# Weapons that switch off, burn and let the air out (vision 23 Dec, wave 1): their launch, and what a hit does to you.
	"emp_launch": [-3.0, 60.0], "bomb_launch": [-5.0, 60.0],
	"emp_hit": [-6.0, 60.0], "stun_hit": [-5.0, 60.0], "ion_hit": [4.0, 50.0], "fire_hit": [-7.0, 60.0], "breach_hit": [-6.0, 60.0], "ward_clap": [0.0, 60.0],
	# Rocks and folded space (vision 23 Dec): a shot stopped by an asteroid, a ship running into one, a tangle's throat.
	"match_win": [-5.5, 0.0], "match_lost": [-4.5, 0.0], "core_crack": [-11.0, 0.0], "step_out": [-9.0, 20.0], "step_in": [-6.0, 20.0],
	"seat_knock": [-6.5, 0.0], "crew_call": [-5.0, 0.0], "lock_off": [-6.0, 0.0], "wreck_down": [-6.5, 200.0], "vault_shut": [-5.0, 200.0], "gun_mount": [-9.0, 0.0], "yard_lift": [-9.0, 70.0], "shell_home": [-14.0, 0.0], "tractor_free": [-6.0, 0.0], "sp_hull_stone": [-3.0, 0.0], "sp_broken_crack": [-6.0, 0.0],
	"kit_aboard": [-4.0, 20.0], "post_unfold_loop": [-8.0, 60.0], "post_part": [-8.0, 80.0], "post_stands": [-1.0, 80.0], "fab_press": [-14.0, 10.0], "fab_ready": [-5.0, 14.0], "load_switch": [-5.0, 0.0], "plate_bolt": [-4.0, 14.0],
	"view_moves": [-8.0, 0.0], "mate_step": [-12.0, 6.0], "spill_knock": [-7.0, 20.0],
	"dry_click": [-10.0, 0.0], "hull_wave": [-2.0, 60.0], "rock_hit": [-2.0, 40.0], "rock_crash": [-6.0, 60.0], "ship_ram": [-5.0, 80.0], "ram_punch": [-1.0, 80.0],
	# A watch drone has just seen you (BayDrones.look): a second later it shoots.
	"drone_turn": [2.5, 15.0],
	# The big dangers of space (DangerSound), flat at your ears: these levels are what you hear.
	"beam_tick": [0.0, 0.0], "field_off": [0.0, 0.0], "field_on": [0.0, 0.0], "echo_charge": [-1.0, 0.0], "echo_flash": [0.0, 0.0], "blast_rise": [-4.0, 0.0], "shield_drain_loop": [-1.0, 0.0],
	# Mines and the saw: a mine near you, one laid, a disc in a hull, a disc turning free.
	"mine_tick": [0.0, 0.0], "mine_lay": [-6.0, 0.0], "saw_cut_loop": [-5.0, 40.0], "saw_free_loop": [-8.0, 30.0], "saw_disc_off": [-3.0, 40.0],
	# Hidden weapons, wave 2.
	"halberd_fire": [-1.0, 80.0], "halberd_cut": [-6.0, 80.0], "halberd_sizzle": [-2.0, 80.0], "halberd_wind": [-6.0, 80.0],
	"array_catch": [-5.0, 60.0], "array_loop": [-12.0, 60.0], "array_hot_loop": [-6.0, 60.0], "array_off": [-6.0, 60.0], "array_eat_loop": [-3.0, 40.0], "array_burst": [-3.0, 110.0],
	"charge_bang": [3.5, 110.0], "charge_tick": [-1.0, 10.0], "charge_armed": [-5.0, 10.0], "charge_defused": [-6.0, 20.0],
	"probe_launch": [-1.0, 60.0], "probe_land": [-5.0, 60.0], "probe_pulse": [-5.0, 60.0], "probe_off": [-6.0, 30.0], "sp_throat": [-8.0, 60.0],
	"tele_out": [-7.0, 30.0], "tele_in": [-4.0, 40.0], "pod_launch": [-6.0, 60.0], "pod_land": [-1.0, 60.0], "spike_hit": [-4.0, 60.0],
	"hatch_force_loop": [2.0, 30.0], "eva_out": [-7.0, 20.0], "eva_in": [-8.0, 20.0],
}
## Master switch (e.g. for screenshots and bots).
static var enabled := true
## How much the fight outside is muffled while you walk inside a ship
## (0 = not at all, 1 = through a thick hull). Space is film-style audible.
static var muffle := 1.0
## Sounds that happen inside a ship: never muffled.
const INSIDE := ["airless_loop", "player_step", "mate_step", "door", "door_close", "door_broken", "hatch", "footstep_metal", "fire_loop", "breach_loop", "repair_loop", "interior_hum_loop",
	"pickup", "put_down", "plug_in", "charge_loop", "cell_ready", "power_off", "works_again", "man_station", "extinguish_loop", "drone_turn"]
const NEWS_DB := -3.0
const BUS_OUT := "SfxOutside"
const BUS_IN := "SfxInside"
## The ship-death BAM gets its own bus so everything else can duck under it.
const BUS_BIG := "SfxBig"
## Match-wide news (Sfx.news): never muffled by a hull, never ducked.
const BUS_NEWS := "SfxNews"
static var _inside := false
static var _news_free_ms := 0
static var _rumble_ms := 0
static var _alert_ms: Dictionary = {}
## Last time (ms) a combat sound or an alert played: SpaceSound ducks its beds under them.
static var combat_ms := -100000
## Last time (ms) a fight sound proper played (weapons, hits, blasts): OwnShipSound steps back.
static var fight_ms := -100000
static var alert_last_ms := -100000
static var _streams: Dictionary = {}
const BAM_NEAR := 600.0     # m: a ship's death this near covers any alarm (SelfSound says its own again)
static var bams := 0        # how many there were
static var _late: Dictionary = {}   # name -> its last takes, not to be played again at once
## Volume categories for the Settings page: [id, label]. Each has a child bus
## under every main bus it can play on (CAT_BUSES), so its slider sits BEFORE
## the inside muffle and the ducks: those keep working whatever the sliders say.
## "master" is the Master bus.
const CATEGORIES := [["combat", "Weapons & impacts"], ["space", "Space"], ["alerts", "Alerts"], ["crew", "Crew & inside"], ["hum", "Ship hum"]]
const SETTINGS_PATH := "user://sound.cfg"
## Slider range (dB); at MUTE_DB or below a category is muted.
const MIN_DB := -40.0
const MAX_DB := 6.0
const MUTE_DB := -40.0
## Alerts and HUD warnings (Sfx.alert, Sfx.ui with these names).
const ALERTS := ["closing", "ship_bell", "core_crack", "match_win", "match_lost", "low_air", "post_blow", "post_silent", "gate_seen", "base_blow", "sonar_ping", "ping", "hand_hit", "ship_ready", "alert_fire", "alert_breach", "alert_reactor", "alert_end", "low_energy", "alarm_hit_on_you", "rocket_rattle", "ui_volley_ready", "ui_lock",
	"beam_tick", "field_off", "field_on", "echo_charge", "echo_flash", "blast_rise", "warhead_roar_loop", "warhead_roar_near_loop", "strange_near", "strange_near_loop", "strange_top_loop", "line_strain_loop", "shield_drain_loop", "mine_tick"]
## Sounds that carry a count: each tells how long is left of something. Many are soft, so
## while one is heard your own ship's bed makes room (vision 29 Dec, OwnShipSound).
const COUNTS := ["sp_wake_count", "sp_warn_rise", "blast_rise", "echo_charge", "beam_tick", "mine_tick", "charge_tick", "charge_armed", "charge_loop",
	"jump_tick", "jump_charge_loop", "warhead_doors_loop", "shield_drain_loop", "line_strain_loop"]
const COUNT_HEARD := -55.0   # dB at the ear: softer, and it is too far off to count for you
const COUNT_HOLD := 5000     # ms: counts that follow each other are one, the hum goes down once and comes back once (vision)
## Work is no fight, and space goes on sounding under it (WorkSound).
const WORK := ["mine_rock_loop", "mine_metal_loop", "mine_piece", "bin_stone", "bin_metal", "hold_full",
	"dock_out", "dock_in", "dock_work_loop", "yard_loop", "yard_done", "yard_lift",
	"kit_aboard", "post_unfold_loop", "post_part", "post_stands", "fab_press", "fab_ready", "load_switch", "plate_bolt"]
## UI clicks and building sounds count as crew & interface.
const CREW_EXTRA := ["shell_home", "drone_roll_loop", "player_step", "lock_off", "seat_knock", "crew_call", "gun_mount", "step_out", "step_in", "view_moves", "mate_step", "spill_knock", "mate_aboard", "crew_fall", "zoltan_burst", "crystal_close", "crystal_open", "airless_loop", "drone_break", "hand_shot", "hand_shot_drone", "wake_medbay", "wake_clone", "wake_tick", "take_throw", "take_drop", "door_bolt", "door_unbolt", "door_pry_loop", "tele_out", "tele_in", "pod_launch", "pod_land", "spike_hit", "hatch_force_loop", "eva_out", "eva_in", "ui_hover", "ui_back", "ui_click", "build_place", "build_remove", "build_invalid", "deal_done", "shield_back"]
## A short sound per category for the Settings test button.
const TEST_SOUND := {"master": "explosion_small", "combat": "cannon_fire_m", "space": "sp_thunder", "alerts": "alert_fire", "crew": "door", "hum": "ship_hum_loop"}
static var _vol: Dictionary = {}       # category or "master" -> dB
static var _vol_loaded := false
static var _preloaded := false
static var _voices: Dictionary = {}   # name -> Array of players


static func _ok() -> bool:
	if not enabled or DisplayServer.get_name() == "headless":
		return false
	_buses()
	return true


## Two sound buses: outside (with a low-pass that closes while you are
## inside a ship) and inside.
static func _buses() -> void:
	if AudioServer.get_bus_index(BUS_OUT) != -1:
		return
	for name in [BUS_OUT, BUS_IN, BUS_BIG, BUS_NEWS]:
		var i := AudioServer.bus_count
		AudioServer.add_bus(i)
		AudioServer.set_bus_name(i, name)
		AudioServer.set_bus_send(i, "Master")
	for name in [BUS_OUT, BUS_BIG]:
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 20000.0
		AudioServer.add_bus_effect(AudioServer.get_bus_index(name), lp)
	# Duck stage on the outside and inside buses (Sfx.duck).
	for name in [BUS_OUT, BUS_IN]:
		AudioServer.add_bus_effect(AudioServer.get_bus_index(name), AudioEffectAmplify.new())
	# A limiter on Master: a 10-gun volley or three blasts at once get louder
	# without crackling (G: weight, never distortion).
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -0.5
	lim.release = 0.12
	AudioServer.add_bus_effect(0, lim)
	# Category child buses (after their parents: Godot only sends to buses
	# on its left). Each sends into its main bus, so muffle + ducks still apply.
	for parent in [BUS_OUT, BUS_IN, BUS_BIG, BUS_NEWS]:
		for c in CATEGORIES:
			var i := AudioServer.bus_count
			AudioServer.add_bus(i)
			AudioServer.set_bus_name(i, cat_bus(c[0], parent))
			AudioServer.set_bus_send(i, parent)
			if parent in [BUS_OUT, BUS_IN] and c[0] == "combat":   # the strange warhead and a drone that has seen you dip the fight alone
				AudioServer.add_bus_effect(i, AudioEffectAmplify.new())
	_apply_volumes()


## Call every frame or on change: true while the local player is on foot
## inside a ship.
static func set_inside(on: bool) -> void:
	if on == _inside or DisplayServer.get_name() == "headless":
		return
	_apply_inside(on)


static func _apply_inside(on: bool) -> void:
	_inside = on
	_buses()
	for bus in [BUS_OUT, BUS_BIG]:
		var b := AudioServer.get_bus_index(bus)
		var lp := AudioServer.get_bus_effect(b, 0) as AudioEffectLowPassFilter
		lp.cutoff_hz = lerpf(20000.0, 650.0, muffle) if on else 20000.0
		AudioServer.set_bus_volume_db(b, (-7.0 * muffle if on else 0.0) + _sunk_db)


## The match is over: everything sinks away in `secs` and stays away until
## `page` (what stands on the screen) is gone. Only clicks and the end's own
## sound are left (match_over).
const SUNK_DB := -80.0
static var _sunk_db := 0.0
static var sunk := false

static func sink(page: Node, secs: float) -> void:
	if not _ok() or sunk:
		return
	sunk = true
	page.tree_exiting.connect(func():
		sunk = false
		_sink_to(0.0))
	page.create_tween().tween_method(_sink_to, 0.0, SUNK_DB, secs).set_ease(Tween.EASE_IN)


static func _sink_to(db: float) -> void:
	_sunk_db = db
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(BUS_IN), db)
	_apply_inside(_inside)


## The end's own sound, past everything that has sunk.
static func match_over(name: String) -> void:
	if not _ok():
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream(name)
	p.volume_db = MIX[name][0]
	p.bus = cat_bus("alerts", BUS_NEWS)
	_root().add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	_track(name, p)
	if OS.has_environment("SFX_LOG"):
		print("SFX %.2f end %s vol %.1f" % [Time.get_ticks_msec() / 1000.0, name, p.volume_db])


static var _ducks: Dictionary = {}   # bus effect -> {dip number: dB now}
static var _duck_n := 0

## Everything but the BAM bus dips by db, holds, then recovers (a ship
## breaking owns the mix for a moment).
static func duck(db: float, hold: float, release: float, buses := [BUS_OUT, BUS_IN]) -> void:
	var root := _root()
	if root == null:
		return
	var amps: Array = []
	for bus: String in buses:
		var b := AudioServer.get_bus_index(bus)
		var fx := AudioServer.get_bus_effect(b, AudioServer.get_bus_effect_count(b) - 1)
		if fx is AudioEffectAmplify:
			amps.append(fx)
	# Dips can overlap (a heavy missile lands while a ship dies): the deepest wins.
	_duck_n += 1
	var me := _duck_n
	var set_db := func(v: float):
		for a in amps:
			var now: Dictionary = _ducks.get_or_add(a, {})
			now[me] = v
			a.volume_db = now.values().min()
	var tw := root.create_tween()
	tw.tween_method(set_db, 0.0, db, 0.04)
	tw.tween_interval(hold)
	tw.tween_method(set_db, db, 0.0, release)
	tw.tween_callback(func():
		for a in amps:
			_ducks[a].erase(me)
			a.volume_db = _ducks[a].values().min() if not _ducks[a].is_empty() else 0.0)


## Only the gunfire outside steps back. What reaches your own ship (hits, breaking
## parts, bombs, charges, saws: BUS_IN) and every alert stay as they are: what
## happens near you never loses to news (vision 28 Dec).
static var _gun_dip_ms := 0

static func dip_gunfire(db: float, hold: float, release: float) -> void:
	_gun_dip_ms = maxi(_gun_dip_ms, Time.get_ticks_msec() + int(1000.0 * (hold + release)))
	duck(db, hold, release, [cat_bus("combat", BUS_OUT)])


## One take of a sound. Library sounds come in takes (name.wav, name~2.wav,
## ...); each play picks one at random, not one of the last few, so repeats don't sound copied.
static func stream(name: String) -> AudioStream:
	if not _streams.has(name):
		var takes: Array = []
		for i in 8:
			var path := DIR + name + (".wav" if i == 0 else "~%d.wav" % (i + 1))
			if not ResourceLoader.exists(path):
				break
			var s: AudioStream = load(path)
			if s is AudioStreamWAV and (name.ends_with("_loop") or name == "ambient_space" or name.begins_with("sp_infall")):
				s = s.duplicate()
				s.loop_mode = AudioStreamWAV.LOOP_FORWARD
				s.loop_begin = 0
				s.loop_end = int(s.get_length() * s.mix_rate)
			takes.append(s)
		_streams[name] = takes
	var list: Array = _streams[name]
	if list.size() < 3:
		return null if list.is_empty() else list[randi() % list.size()]
	# Many takes: none of the last few again, or eight sound like three.
	var late: Array = _late.get_or_add(name, [])
	var fresh := list.filter(func(t): return not t in late)
	var take: AudioStream = fresh[randi() % fresh.size()]
	late.append(take)
	if late.size() > list.size() / 2:
		late.pop_front()
	return take


static var _counting: Array = []
static var _count_ms := -100000

static func _counts_on(name: String, p: Node) -> void:
	if name in COUNTS:
		_counting.append(p)


## A sound that carries a count is heard now, or was a moment ago.
static func counting() -> bool:
	_counting = _counting.filter(func(p): return is_instance_valid(p) and p.is_inside_tree())
	if _counting.any(func(p): return p.playing and _heard(p) > COUNT_HEARD):
		_count_ms = Time.get_ticks_msec()
	return Time.get_ticks_msec() - _count_ms < COUNT_HOLD


static func _root() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.current_scene if tree and tree.current_scene else (tree.root if tree else null)


static func _track(name: String, p: Node) -> void:
	var list: Array = _voices.get(name, [])
	list = list.filter(func(x): return is_instance_valid(x))
	while list.size() >= MAX_VOICES:
		var old = _softest(list)
		list.erase(old)
		_fade_out(old, 0.08)
	list.append(p)
	_voices[name] = list


## Who gives up a voice: the one heard least by now, never simply the oldest. In a big
## fight a gun beside you kept its voice only until six far ones had fired after it.
static func _softest(list: Array) -> Node:
	var out: Node = null
	var low := INF
	for p: Node in list:
		var db: float = _heard(p) - TAIL * p.get_playback_position() / maxf(p.stream.get_length(), 0.1)
		if db < low:
			low = db
			out = p
	return out


const TAIL := 24.0   # dB a sound has roughly lost by its end

## dB at the ear, without the buses and the recording's own level.
static func _heard(p: Node) -> float:
	if not p is AudioStreamPlayer3D or p.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED:
		return p.volume_db
	var ear = Ear.at(p)
	if ear == null:
		return p.volume_db
	return minf(p.volume_db + linear_to_db(p.unit_size / maxf((ear as Vector3).distance_to(p.global_position), 0.1)), p.max_db)


## Fade a stolen voice out (a hard cut clicks and chops a tail).
static func _fade_out(p: Node, secs: float) -> void:
	if not p.is_inside_tree():
		p.queue_free()
		return
	var tw: Tween = p.create_tween()
	tw.tween_property(p, "volume_db", -60.0, secs)
	tw.tween_callback(p.queue_free)


## A watch drone has just seen somebody. db 0 = it means you: the fight, heard from
## outside or through the hull, steps back until just before its first shot.
static func drone_turn(pos: Vector3, db: float) -> void:
	var p := play("drone_turn", pos, db, 0.02)
	if p == null:
		return
	p.max_db = 0.5 + db   # at arm's length too, those it does not mean hear it lower
	if db >= 0.0:
		duck(-6.0, 0.5, 0.25, [cat_bus("combat", BUS_OUT), cat_bus("combat", BUS_IN)])


## Something that was running up and is called off: it runs down and is gone.
static func run_down(p: Node, secs: float) -> void:
	if not is_instance_valid(p):
		return
	if p.is_inside_tree():
		p.create_tween().tween_property(p, "pitch_scale", 0.5, secs)
	_fade_out(p, secs)


const AS_LOUD := 3.0   # dB

static func _cap(name: String) -> float:
	return -2.0 if not name.begins_with("death_bam") else 3.0 + float(MIX[name][0])


## A sound at a world position. pitch_var: random pitch spread (+-).
static func play(name: String, pos: Vector3, volume_db := 0.0, pitch_var := 0.06, parent: Node = null) -> AudioStreamPlayer3D:
	if not _ok():
		return null
	var s := stream(name)
	var root := parent if parent else _root()
	if s == null or root == null:
		return null
	var m: Array = MIX.get(name, [0.0, 60.0])
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	# Only those about as loud as this one, at the ear, or louder: faint far shots do not
	# push down the one beside you (vision 29 Dec).
	var ear0 = Ear.at(root)
	var raw: float = minf(m[0] + volume_db + (0.0 if ear0 == null else linear_to_db(m[1] / maxf((ear0 as Vector3).distance_to(pos), 0.1))), _cap(name))
	var busy: int = _voices.get(name, []).filter(func(x): return is_instance_valid(x) and x.playing and float(x.get_meta("raw", 0.0)) >= raw - AS_LOUD).size()
	p.set_meta("raw", raw)
	p.volume_db = m[0] + volume_db - 2.5 * log(1.0 + busy) / log(2.0)   # same-sound pile-up ducks
	p.unit_size = m[1]
	if lean:
		p.panning_strength = LEAN
	p.max_db = _cap(name)   # close-up cap: however close a fight gets, ordinary shots and hits stop growing here, so the ship death stays clearly the biggest event (vision); the BAMs keep their size steps
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	p.bus = cat_bus(category(name), BUS_IN if name in INSIDE else (BUS_BIG if name.begins_with("death_bam") else BUS_OUT))
	root.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	if OS.has_environment("SFX_LOG"):
		var ear = Ear.at(p)
		print("SFX %.2f %s vol %.1f dist %d" % [Time.get_ticks_msec() / 1000.0, name, p.volume_db, int((ear as Vector3).distance_to(pos)) if ear != null else -1])
	_counts_on(name, p)
	# With all voices taken a far one never takes a near one's: it stays unheard. (A sound
	# through the hull gets its own level after this, see set_hull, and is heard.)
	var all: Array = _voices.get(name, []).filter(func(x): return is_instance_valid(x) and x.playing)
	if all.size() >= MAX_VOICES and all.all(func(x): return _heard(x) - TAIL * x.get_playback_position() / maxf(x.stream.get_length(), 0.1) > _heard(p)):
		p.volume_db = -80.0
	else:
		_track(name, p)
	if not name.begins_with("sp_") and not name in WORK:
		combat_ms = Time.get_ticks_msec()
		if category(name) == "combat":
			fight_ms = combat_ms
	return p


## While set, what is played sits clearly in the ear it comes from: a hit on your
## ship from an enemy you do not see.
static var lean := false
const LEAN := 1.4
const LEAN_COSTS := 1.3   # dB the leaning takes from the loudest tenth

## The thud of a hit on you, from the side the shot came from. Same level as ui().
static func thud(volume_db: float, from: Vector3) -> void:
	if not _ok():
		return
	if HitThuds.crowded():
		HitThuds.later(Engine.get_main_loop(), _thud.bind(volume_db, from, lean))
	else:
		_thud(volume_db, from, lean)


static func _thud(volume_db: float, from: Vector3, leans: bool) -> void:
	var db := HitThuds.room(volume_db - 4.0) + 4.0   # ui() takes 4 off
	if db < volume_db + HitThuds.LOST:
		return
	var p := ui("alarm_hit_on_you", db)
	if p == null:
		return
	if not leans:
		HitThuds.add(p)
		return
	var q := AudioStreamPlayer3D.new()
	q.stream = p.stream
	q.volume_db = p.volume_db + LEAN_COSTS
	q.set_meta("lean", LEAN_COSTS)
	q.bus = p.bus
	q.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	q.attenuation_filter_db = 0.0
	q.panning_strength = LEAN
	_root().add_child(q)
	q.global_position = from
	q.finished.connect(q.queue_free)
	q.play()
	p.stop()
	p.queue_free()
	HitThuds.add(q)


## A press of yours was refused, wherever you pressed: always this one sound,
## and a hand that presses again at once hears it once.
static var _refused_ms := -1000

static func refused() -> void:
	if Time.get_ticks_msec() - _refused_ms < 300:
		return
	_refused_ms = Time.get_ticks_msec()
	ui("build_invalid")


## A flat sound for the HUD (alarms, ready chimes, clicks).
## Set while a ship of yours is being taken: the regular "guns ready" tick
## steps back, so the breaker throws are the only pulse you hear (vision).
static var beat_until_ms := -1
const BEAT_UNDER := {"ui_volley_ready": -8.0}

static func ui(name: String, volume_db := 0.0) -> AudioStreamPlayer:
	if not _ok() or sunk and category(name) != "crew":
		return null
	var s := stream(name)
	var root := _root()
	if s == null or root == null:
		return null
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = volume_db - 4.0
	if Time.get_ticks_msec() < beat_until_ms:
		p.volume_db += BEAT_UNDER.get(name, 0.0)
	p.bus = cat_bus(category(name), BUS_NEWS if sunk else BUS_IN)
	root.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	_track("ui:" + name, p)
	_counts_on(name, p)
	if OS.has_environment("SFX_LOG"):
		print("SFX %.2f ui %s vol %.1f" % [Time.get_ticks_msec() / 1000.0, name, p.volume_db])
	return p


static func level(name: String) -> float:
	return float(MIX.get(name, [0.0])[0])


## A danger to the ship you are aboard, the same at the seat and on foot, whatever
## outside is muffled; the beds of space step back for it. Loops run until faded out.
static func danger(name: String, volume_db := 0.0) -> AudioStreamPlayer:
	var p := ui(name, level(name) + volume_db + 4.0)   # ui() takes 4 off
	if p:
		p.bus = cat_bus("alerts", BUS_IN)
		alert_last_ms = Time.get_ticks_msec()
	return p


## Somebody of your crew asks you for something: one call, the same whatever it is and
## at whatever seat you are. False: an alarm rings, ask again when it is over (vision).
const CALL_AFTER_ALARM := 1500   # ms

static func crew_call() -> bool:
	if Time.get_ticks_msec() - alert_last_ms < CALL_AFTER_ALARM:
		return false
	ui("crew_call", level("crew_call") + 4.0)   # ui() takes 4 off
	return true


## Armed enemies close in on your ship in peace: one call for the group. When, and for
## whom, is decided where the line on the screen is (clarity), so neither goes without
## the other.
static func closing() -> void:
	danger("closing")


## A machine goes dark. A whole ship losing its power is one sound, not eight.
static var _off_ms := -1000

## With `ship`: through its hull, `dist` m away, for every seat.
const OFF_IN_FIGHT := 7.0   # dB

static func power_off(pos: Vector3, ship: Node = null, dist := 0.0) -> void:
	var now := Time.get_ticks_msec()
	if now - _off_ms < 500:
		return
	_off_ms = now
	if ship != null:
		var fight := now - fight_ms < OwnShipSound.FIGHT_MS   # shields that go off under fire are a danger (vision)
		if fight:
			dip_gunfire(-6.0, 0.6, 0.5)
		through_hull("power_off", pos, dist, ship, 3.0 + (OFF_IN_FIGHT if fight else 0.0))   # as clear in any seat as beside it
	else:
		play("power_off", pos)


## A teammate pinged: a double knock, at most one a second. Your own ping only
## confirms, 6 dB softer. It stays under every alert.
const PING_DB := -10.0
const PING_GAP_MS := 1000
static var _ping_ms := -PING_GAP_MS

static func ping(own: bool) -> void:
	var now := Time.get_ticks_msec()
	if now - _ping_ms < PING_GAP_MS:
		return
	_ping_ms = now
	ui("ping", PING_DB + 4.0 - (6.0 if own else 0.0))   # ui() takes 4 off


## How a sound somewhere in your own ship reaches you: quieter and duller with
## distance (m) through its rooms, so you can tell where to run.
const HULL_REACH := 60.0

static func hull_db(dist: float) -> float:
	return -12.0 * clampf((dist - 5.0) / HULL_REACH, 0.0, 1.0)


## Sets a player to sound like that (call again as you walk).
static func set_hull(p: AudioStreamPlayer3D, base_db: float, dist: float) -> void:
	var k := clampf((dist - 5.0) / HULL_REACH, 0.0, 1.0)
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED   # distance through the ship, not from the camera
	p.volume_db = base_db + hull_db(dist)
	# Godot scales the filter by (1 - loudness): undo that to get up to -20 dB of the top end.
	p.attenuation_filter_cutoff_hz = lerpf(5000.0, 1200.0, k)
	p.attenuation_filter_db = -20.0 * k / maxf(1.0 - db_to_linear(minf(p.volume_db, 0.0)), 0.25)


## How loud a sound may get aboard (dB), where not 0: the charges' blast is one short
## crack, and must stand clear of the ticks before it and of a single part breaking (vision).
const HULL_CAP := {"charge_bang": 4.0, "power_off": 4.0}


## A one-shot aboard your ship, heard anywhere in it (also from the helm).
static func through_hull(name: String, pos: Vector3, dist: float, parent: Node, volume_db := 0.0) -> AudioStreamPlayer3D:
	var p := play(name, pos, volume_db, 0.0, parent)
	if p == null:
		return null
	p.bus = cat_bus(category(name), BUS_IN)
	p.max_db = HULL_CAP.get(name, 0.0)
	# Boarders arriving have a "_far" version of every take: as dull, but never
	# quieter than a light volley, however long the ship (vision). Fade to it.
	if ResourceLoader.exists(DIR + name + "_far.wav"):
		stream(name + "_far")
		var take: int = maxi(0, (_streams[name] as Array).find(p.stream))
		var k := clampf((dist - 5.0) / HULL_REACH, 0.0, 1.0)
		var f := p.duplicate() as AudioStreamPlayer3D
		f.stream = _streams[name + "_far"][take]
		for q: AudioStreamPlayer3D in [p, f]:
			q.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
			q.attenuation_filter_db = 0.0
			q.volume_db = MIX[name][0] + volume_db + linear_to_db(maxf(1.0 - k if q == p else k, 0.001))
		p.get_parent().add_child(f)
		f.global_position = pos
		f.finished.connect(f.queue_free)
		f.play()
	else:
		set_hull(p, MIX[name][0] + volume_db, dist)
	if name.begins_with("break_") and volume_db >= 0.0:   # softer = another ship's, that our hook or saw broke
		HitThuds.breaks(p, minf(p.volume_db, p.max_db))
	if OS.has_environment("SFX_LOG"):
		print("SFX hull %s %.0f m vol %.1f dull %.0f" % [name, dist, p.volume_db, p.attenuation_filter_db])
	return p


## s until the news that plays now has been heard.
static func news_wait() -> float:
	return maxf(0.0, (_news_free_ms - Time.get_ticks_msec()) / 1000.0)


## Match-wide news, heard the same wherever you are ("core_taken",
## "core_delivered", "core_home", "team_out"). mood: 1 good for you (bright),
## -1 bad for you (lower, darker), 0 between other teams (plain, 6 dB under).
## The fight steps back 5 dB for a second under it.
static func news(name: String, mood: int) -> void:
	if not _ok() or sunk:
		return
	var take := name + ("_bad" if mood < 0 else "_good")
	if not ResourceLoader.exists(DIR + take + ".wav"):
		take = name   # news that can only be good ("ship_ready")
	var s := stream(take)
	var root := _root()
	if s == null or root == null:
		return
	# Two pieces of news at once (taken and delivered in one go) play one after the other.
	var wait := _news_free_ms - Time.get_ticks_msec()
	if wait > 0:
		root.get_tree().create_timer(wait / 1000.0 + 0.02).timeout.connect(news.bind(name, mood))
		return
	_news_free_ms = Time.get_ticks_msec() + int(s.get_length() * 700.0)
	news_rung[take] = int(news_rung.get(take, 0)) + 1
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = NEWS_DB - (6.0 if mood == 0 else 0.0)
	p.bus = cat_bus("alerts", BUS_NEWS)
	root.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	duck(-5.0 if mood != 0 else -2.0, 1.0, 0.8)
	alert_last_ms = Time.get_ticks_msec()
	if OS.has_environment("SFX_LOG"):
		print("SFX %.2f news %s vol %.1f" % [Time.get_ticks_msec() / 1000.0, take, p.volume_db])


## One beat of a piece of news that goes on (a ship of yours being taken): on
## the news bus like news(), but at once and without a queue, so it can be
## timed and stops when the beats stop.
static var news_rung := {}   # take -> how often it rang, for the guards
static var news_last := ""   # the last news sound asked for, for the guards
static var news_last_ms := -100000


static func news_beat(name: String, db := 0.0) -> void:
	news_last = name
	news_last_ms = Time.get_ticks_msec()
	if not _ok():
		return
	var s := stream(name)
	var root := _root()
	if s == null or root == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = MIX.get(name, [NEWS_DB])[0] - 4.0 + db   # on both ears at once: as loud as the same beat heard aboard
	p.bus = cat_bus("alerts", BUS_NEWS)
	root.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	alert_last_ms = Time.get_ticks_msec()
	if OS.has_environment("SFX_LOG"):
		print("SFX %.2f news beat %s vol %.1f" % [Time.get_ticks_msec() / 1000.0, name, p.volume_db])


## A looping sound that follows a node (fire in a room, thruster hum).
## Free the returned player (or the node) to stop it.
static func loop(name: String, node: Node3D, volume_db := 0.0) -> AudioStreamPlayer3D:
	if not _ok() or node == null:
		return null
	var s := stream(name)
	if s == null:
		return null
	var m: Array = MIX.get(name, [-10.0, 20.0])
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = m[0] + volume_db
	p.unit_size = m[1]
	p.autoplay = true
	p.bus = cat_bus(category(name), BUS_IN if name in INSIDE else BUS_OUT)
	node.add_child(p)
	_counts_on(name, p)
	if OS.has_environment("SFX_LOG"):
		print("SFX loop %s" % name)
	return p


## The firing sound of a weapon type: family by name (laser, cannon or
## bullet, missile or rocket), size by an _s / _m / _l suffix (default m).
## for_us = it leaves your own ship or comes for it.
static func weapon(type: String, pos: Vector3, volume_db := 0.0, for_us := true) -> void:
	var size := "m"
	if type.ends_with("_lite") or type in ["laser", "cannon", "rocket", "pd"]:
		size = "s"
	for suf in ["_s", "_m", "_l"]:
		if type.ends_with(suf):
			size = suf.substr(1)
	# An Outpost's roof guns by ear: hard shells, plain bolts by hand, their own (specs/sound-v024-plan.md, 3).
	if type == "laser_shell":
		size = "l"
	elif type == "laser_plain":
		size = "s"
	var fam := "laser_fire_"
	if "cannon" in type or "gun" in type or "bullet" in type or "flak" in type:
		fam = "cannon_fire_"
	elif "missile" in type or "rocket" in type or "torpedo" in type or "emp" in type or "stunner" in type or "bomb" in type or "probe" in type:
		fam = "missile_launch_"
	elif type == "ion":
		play("ion_fire", pos, volume_db, 0.05)
		return
	# Lobbed, not rocket-driven: a tube's cough, so nobody takes them for missiles.
	if type in ["emp", "stunner"]:
		play("emp_launch", pos, volume_db, 0.05)
		return
	if type in ["firebomb", "breachbomb"]:
		play("bomb_launch", pos, volume_db, 0.05)
		return
	if type == "antimatter_warhead":
		play("warhead_away", pos, volume_db, 0.0)
		return
	if type == "strange_warhead":   # its name says neither rocket nor missile: it left with a laser's shot
		play("missile_launch_l", pos, volume_db, 0.05)
		return
	if type in ["probe", "probe2"]:
		play("probe_launch", pos, volume_db, 0.05)
		return
	if fam == "missile_launch_" and not for_us:
		volume_db += far_launch(pos)
	play(fam + size, pos, volume_db, 0.05)


## In a full fight other ships' missiles leave every moment (vision 29 Dec): those far off
## that are not meant for you step back a little. Never silent, never one at you.
const FAR_LAUNCH := 300.0      # m from the ear
const FAR_LAUNCH_DB := -3.0

static func far_launch(pos: Vector3) -> float:
	var ear = Ear.at(_root()) if _root() != null else null
	return FAR_LAUNCH_DB if ear != null and (ear as Vector3).distance_to(pos) > FAR_LAUNCH else 0.0


## Explosion sound picked by how big the blast is (metres).
static func boom(pos: Vector3, radius: float) -> void:
	if radius >= 30.0:
		play("explosion_huge", pos, 0.0, 0.03)
	elif radius >= 8.0:
		play("explosion_large", pos, 0.0, 0.05)
	else:
		play("explosion_small", pos, 0.0, 0.1)


## A part broke off: its family's own sound (G: "more than one for any kind
## of tile"). Five takes per family, so a chain of break-offs never repeats.
## Your own ship's machines and rooms (vision 29 Dec): losing one is more than a hit. Not
## the armour, which goes first and most often. In order: hits, armour, a machine, the ship.
const OWN_BREAK := 3.0   # dB

const ON_BEAT := ["break_cannon", "break_rocket", "break_thruster"]   # their pops stand at the picture's times: hardly any change of pitch

static func part_break(type: String, pos: Vector3, volume_db := 0.0, own := false, small := false) -> AudioStreamPlayer3D:
	var p := play(break_sound(type), pos, volume_db + (BreakSound.SMALL if small else 0.0), 0.02 if break_sound(type) in ON_BEAT else 0.07)
	if small and p:   # no last breath
		var tw: Tween = p.create_tween()
		tw.tween_interval(BreakSound.SMALL_CUT)
		tw.tween_callback(_fade_out.bind(p, 0.15))
	_own_through(p, break_sound(type), own)
	if own and p:
		if break_sound(type) != "break_armor":
			p.max_db += OWN_BREAK
			p.volume_db += OWN_BREAK
		var ear = Ear.at(p)
		var far := 0.0 if ear == null else linear_to_db(p.unit_size / maxf((ear as Vector3).distance_to(pos), 1.0))
		HitThuds.breaks(p, minf(p.volume_db + far, p.max_db))
	return p


## A shot on a shield, or the shot that takes it down.
static func shield_hit(down: bool, pos: Vector3, own := false, mine := false, db := 0.0) -> void:
	var snd := "shield_down" if down else "hit_shield"
	var p := play(snd, pos, YOUR_HIT_SHIELD if mine and not own and not down else db)
	if mine and p:
		_yours(p, snd)
	_own_through(p, snd, own)


## Your own ship's damage is never lowered by a strange warhead's silence, nor by news.
static func _own_through(p: AudioStreamPlayer3D, snd: String, own: bool) -> void:
	if p and own and Time.get_ticks_msec() < maxi(_strange_ms, _gun_dip_ms):
		p.bus = cat_bus(category(snd), BUS_IN)


## The strange warhead's death: STRANGE_TAKE seconds of ice, then STRANGE_HUSH of
## silence. Other fight sounds outside drop by STRANGE_DIP meanwhile; a second
## warhead close behind adds no second dip.
const STRANGE_TAKE := 1.24
const STRANGE_HUSH := 0.7
const STRANGE_DIP := -12.0
const STRANGE_OURS := 7.0   # dB: our own ship's death stays louder than the warhead's approach
static var _strange_ms := -1

static func strange_take(pos: Vector3, aboard: bool) -> void:
	if aboard:   # around you, wherever you stand
		var own := ui("strange_take", level("strange_take") + 4.0 + STRANGE_OURS)   # ui() takes 4 off
		if own == null:
			return
		own.bus = cat_bus("combat", BUS_IN)
	else:
		var p := play("strange_take", pos)
		if p == null:
			return
		p.bus = cat_bus("combat", BUS_BIG)
		p.attenuation_filter_db = 0.0   # cracks are all top end: distance must not take them
	var now := Time.get_ticks_msec()
	if now < _strange_ms:
		return
	_strange_ms = now + int((STRANGE_TAKE + STRANGE_HUSH + 0.6) * 1000.0)
	duck(STRANGE_DIP, STRANGE_TAKE + STRANGE_HUSH, 0.6, [cat_bus("combat", BUS_OUT)])


## One cut can break many parts at once: at most CHAIN_VOICES of them are heard,
## one after the other, spread over the sweep that broke them.
static var _cut_ms := -10000
static var _cut_n := 0

static func cut_break(type: String, pos: Vector3, sweep: float) -> void:
	var now := Time.get_ticks_msec()
	if now - _cut_ms > 200:
		_cut_ms = now
		_cut_n = 0
	_cut_n += 1
	if _cut_n > CHAIN_VOICES or not _ok():
		return
	(Engine.get_main_loop() as SceneTree).create_timer(0.1 + sweep * float(_cut_n - 1) / CHAIN_VOICES).timeout.connect(_chain_pop.bind(type, pos, -2.0))


static func break_sound(type: String) -> String:
	var fam := Defs.family(type)
	var d: Dictionary = Defs.MODULES.get(type, {})
	if fam == "reactor":
		return "reactor_blast"
	if fam in ["armor", "thruster", "shield", "booster"]:
		return "break_" + fam
	if fam == "o2":
		return "break_oxygen"
	if fam in ["jump", "jump_l"]:
		return "break_jump"
	if fam in Defs.BRAINS:
		return "break_bridge"   # the one break to recognise
	if fam in ["laser", "cannon", "rocket", "medbay"]:
		return "break_" + fam
	if d.has("weapon") or fam == "pd":
		return "break_weapon"
	if fam in ["cargo", "storage_l", "vault", "collector", "refinery"] or type.begins_with("storage"):
		return "break_storage"
	if fam in ["hull", "wedge", "nose", "hatch", "dock_spike", "ram"]:
		return "break_hull"
	return "break_machine"


## A hit on a part: louder the more of the part it took (glance, dent, big
## chunk). frac = damage / the part's max hp.
## What hit is told by the sound (hit_sound). inside = how far through your own
## ship it is from your ears, -1 when it lands on another ship.
## mine = your own ship fired it at another: whether your volley lands was lost in
## every third volley under your own point defence and parts breaking (mix round).
static func hit(pos: Vector3, frac: float, weapon := "", inside := -1.0, mine := false) -> void:
	_hit(hit_sound(weapon), pos, lerpf(-7.0, 1.0, clampf(frac / 0.5, 0.0, 1.0)) + (YOUR_HIT if mine and inside < 0.0 else 0.0), inside, mine)


const STAR_HIT_MS := 500   # no faster than that, whatever the guns do
static var _star_ms := -STAR_HIT_MS

## `warm` 0 to 1: how far the shots have woken the star.
static func star_hit(pos: Vector3, warm: float) -> void:
	if Time.get_ticks_msec() - _star_ms < STAR_HIT_MS:
		return
	_star_ms = Time.get_ticks_msec()
	warm = clampf(warm, 0.0, 1.0)
	var p := play("rock_hit", pos, lerpf(-1.5, 1.5, warm), 0.0)
	if p:   # from its side, as loud at 100 m as at 3 km
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		p.attenuation_filter_db = 0.0
		p.pitch_scale = lerpf(0.85, 1.05, warm)
		p.set_meta("mine", true)


const YOUR_HIT := 9.0
## The shield takes the damage, not the news (vision): as loud as your hit on a hull.
const YOUR_HIT_SHIELD := 14.0
## Heard from afar, but never over a danger to your own ship (vision, 28 Dec): close
## up your hits stop growing here, each at about -23 dB, a volley of them under -19.
const YOUR_HIT_TOP := {"hit_laser": -12.5, "hit_shield": -12.0, "hit_hull": -9.5, "hit_missile": -9.5}

static func _yours(p: AudioStreamPlayer3D, snd: String) -> void:
	p.set_meta("mine", true)   # tools/mix_check.py counts your own hits apart
	p.max_db = YOUR_HIT_TOP.get(snd, p.max_db)
	p.attenuation_filter_db = 0.0   # distance takes the top end, and a laser's sizzle is nothing else: at 500 m it was gone


const ABOARD_HITS := {"hit_hull": 7.3, "hit_missile": 4.5, "": 3.0}   # through your own hull; a shell and a missile stay over a pistol in your room
const FAR_SIZZLE := 3.0    # distance takes the top end, and a sizzle has nothing else

static func _hit(snd: String, pos: Vector3, db: float, inside: float, mine := false) -> void:
	# The heavy missile stands over a full volley by making room, not by more level
	# (it stays under the smallest ship's last blast): it plays beside the bus that dips.
	var heavy := snd == "hit_heavy" and db > BLAST_UNDER
	if heavy:
		duck(-6.0, 0.35, 0.5)
	var p := through_hull(snd, pos, inside, null, db + ABOARD_HITS.get(snd, ABOARD_HITS[""])) if inside >= 0.0 else play(snd, pos, db + (FAR_SIZZLE if snd == "hit_laser" else 0.0), 0.07)
	if mine and p:
		_yours(p, snd)
	if inside >= 0.0 and p:
		HitThuds.hit(p, snd)
	if heavy and p:
		p.bus = cat_bus("combat", BUS_BIG)


## By ear, without looking: a laser sizzles, a shell clangs, a missile blasts, a
## heavy missile booms (vision 2026-12-23). Weapons with an effect of their own
## (ion, EMP, bombs) keep the plain clang under their own sound.
const HEAVY_DAMAGE := 500.0

static func hit_sound(weapon: String) -> String:
	var w: Dictionary = Defs.WEAPONS.get(weapon, {})
	if w.is_empty() or w.has("effect"):
		return "hit_hull"
	match int(w.type):
		Defs.Dmg.LASER:
			return "hit_laser"
		Defs.Dmg.ROCKET:
			return "hit_heavy" if float(w.damage) >= HEAVY_DAMAGE else "hit_missile"
	return "hit_hull"


## A missile's blast where another sound is the news: a part breaking (both
## kinds) or a shield taking it (only the heavy one).
const BLAST_UNDER := -8.0

static func blast_under(weapon: String, pos: Vector3, inside := -1.0) -> void:
	var snd := hit_sound(weapon)
	if snd in ["hit_missile", "hit_heavy"]:
		_hit(snd, pos, BLAST_UNDER, inside)


## A pop in a ship's death. At most CHAIN_VOICES ring at once: the oldest makes
## way, so every pop is heard to start and the chain stays a chain (vision).
const CHAIN_VOICES := 3
static var _chain: Array = []

static func _chain_pop(type: String, pos: Vector3, volume_db: float) -> void:
	var p := play(break_sound(type), pos, volume_db, 0.07)
	if p == null:
		return
	_chain = _chain.filter(func(x): return is_instance_valid(x) and x.playing)
	while _chain.size() >= CHAIN_VOICES:
		_fade_out(_chain.pop_front(), 0.12)
	_chain.append(p)
	if OS.has_environment("SFX_LOG"):
		print("SFX chain: %d pops ringing" % _chain.size())


## A ship dies, FTL-style, on the same clock as ArtFx.ship_death's picture:
## each cook-off pops with its part's break sound, the hull groans and
## crumbles under them, then one huge BAM as it separates (size by stakes)
## and the energy wave tearing out with art's blast ring.
## pops: Array of [time, part type, world position].
static func ship_death(pops: Array, heart: Vector3, chain_time: float, stakes: float) -> void:
	if not _ok():
		return
	var tree := Engine.get_main_loop() as SceneTree
	var pop_db := -1.0 - minf(pops.size(), 24.0) * 0.15   # many pops: each a bit smaller
	for pp in pops:
		tree.create_timer(maxf(pp[0], 0.0)).timeout.connect(_chain_pop.bind(pp[1], pp[2], pop_db))
	if chain_time >= 0.7:
		var c := play("death_crumble", heart, clampf(-7.0 + stakes * 3.0, -7.0, 1.0), 0.04)
		if c:
			var tw := c.create_tween()
			tw.tween_interval(maxf(chain_time - 0.05, 0.0))
			tw.tween_property(c, "volume_db", -50.0, 0.3)
			tw.tween_callback(c.queue_free)
	var size := "s" if stakes < 0.5 else ("m" if stakes < 1.6 else "l")
	var bam := func():
		var p := play("death_bam_" + size, heart, 0.0, 0.03)
		var ear := tree.root.get_viewport().get_audio_listener_3d()
		if p != null and size != "s" and ear != null and ear.global_position.distance_to(heart) < BAM_NEAR:
			bams += 1
		if size != "s":
			duck(-5.0 if size == "m" else -9.0, 0.5 + 0.3 * stakes, 1.2 + 0.4 * stakes)
		play("death_wave", heart, clampf(-7.0 + stakes * 3.0, -7.0, 3.0), 0.05)
	# The flash builds over its first frames: the BAM lands just after the
	# picture starts to brighten, never before it (vision: 13-83 ms lead).
	tree.create_timer(chain_time + 0.02 + 0.01 * stakes).timeout.connect(bam)


## Inside your ship: a hit or a blast outside comes through the hull as a
## deep thud with rattling fittings (flat, never muffled). No-op outside.
static func inside_rumble(volume_db := 0.0) -> void:
	if not _inside or not _ok():
		return
	var now := Time.get_ticks_msec()
	if now - _rumble_ms < 120:   # a volley lands as one shake, not ten
		return
	_rumble_ms = now
	var s := stream("inside_rumble")
	var root := _root()
	if s == null or root == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = volume_db - 2.0
	p.pitch_scale = randf_range(0.92, 1.06)
	p.bus = cat_bus("combat", BUS_IN)   # a hit on your ship, felt through the hull
	root.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	_track("ui:inside_rumble", p)


## A ship-state alert (alert_fire, alert_breach, alert_reactor, alert_end, low_energy):
## short, flat, once per change; the same alert at most every 6 s, a fire or
## a hole every 15 s (the ship bar shows each; the first after CALM always rings).
## [dB for the first of its kind after CALM s without one, dB for what follows]: the
## first says look, the rest only count (vision 28 Dec: dangers aboard over -19).
const ALERT_DB := {"alert_fire": [4.0, 0.0], "alert_breach": [5.0, 0.0], "alert_reactor": [4.0, 4.0], "alert_end": [-4.0, -4.0], "low_energy": [6.0, 6.0]}
const CALM := 30000   # ms
static var _alert_seen := {}   # alert -> when it was last called for, rung or not

static func alert(name: String, volume_db := 0.0) -> void:
	if not _ok():
		return
	var now := Time.get_ticks_msec()
	var first := now - int(_alert_seen.get(name, -100000)) >= CALM
	_alert_seen[name] = now
	volume_db += float(ALERT_DB.get(name, [0.0, 0.0])[0 if first else 1])
	if now - int(_alert_ms.get(name, -100000)) < (15000 if name in ["alert_fire", "alert_breach"] else 6000):
		return
	_alert_ms[name] = now
	# Two in the same half second would ring as one and too loud: the second waits.
	var wait := maxi(_alert_free - now, 0)
	_alert_free = now + wait + ALERT_GAP
	if wait > 0 and _root() != null:
		_root().get_tree().create_timer(wait / 1000.0).timeout.connect(_ring_alert.bind(name, volume_db))
	else:
		_ring_alert(name, volume_db)


const ALERT_GAP := 500      # ms (vision, 29 Dec)
static var _alert_free := 0


static func _ring_alert(name: String, volume_db: float) -> void:
	alert_last_ms = Time.get_ticks_msec()
	var s := stream(name)
	var root := _root()
	if s == null or root == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = volume_db - 4.0
	p.bus = cat_bus("alerts", BUS_IN)
	root.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	HitThuds.alarm(p, name)
	if OS.has_environment("SFX_LOG"):
		print("SFX %.2f alert %s vol %.1f" % [Time.get_ticks_msec() / 1000.0, name, p.volume_db])


# --- Settings: category volumes, test sounds, loading ------------------------

## Which volume category a sound belongs to.
static func category(name: String) -> String:
	if name.begins_with("sp_") or name == "ambient_space":
		return "space"
	if name in ALERTS or name.begins_with("alert_") or name.ends_with("_good") or name.ends_with("_bad"):
		return "alerts"
	if name in INSIDE or name in CREW_EXTRA or name in WORK:
		return "crew"
	return "combat"


## The bus a category plays on under one of the main buses (BUS_OUT/IN/BIG).
static func cat_bus(cat: String, parent: String) -> String:
	_buses()   # SpaceSound may make its players before the first Sfx sound
	return parent + "." + cat


## Volume of a category ("combat", "space", "alerts", "crew") or "master", dB.
## 0 = as mixed; MUTE_DB or below = silent.
static func get_volume(cat: String) -> float:
	_load_volumes()
	return float(_vol.get(cat, 0.0))


## Set and save a category's (or "master") volume. Takes effect at once.
static func set_volume(cat: String, db: float) -> void:
	_load_volumes()
	_vol[cat] = clampf(db, MIN_DB, MAX_DB)
	var cf := ConfigFile.new()
	for k in _vol:
		cf.set_value("volume", k, _vol[k])
	cf.save(SETTINGS_PATH)
	_apply_volumes()


## The Settings page's test button: a short typical sound of the category,
## played flat (no position) through that category's bus.
static func test_sound(cat: String) -> void:
	if not _ok():
		return
	var name: String = TEST_SOUND.get(cat, "ui_click")
	var s := stream(name)
	var root := _root()
	if s == null or root == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = float(MIX.get(name, [-6.0])[0]) - 4.0
	p.bus = cat_bus("hum", BUS_IN) if cat == "hum" else cat_bus(category(name), BUS_IN if name in INSIDE or category(name) == "alerts" else BUS_OUT)
	root.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	_track("test:" + cat, p)
	if name.ends_with("_loop"):   # it would never end
		p.volume_db = OwnShipSound.HUM_SEAT
		p.create_tween().tween_callback(_fade_out.bind(p, 0.5)).set_delay(3.0)


static func _load_volumes() -> void:
	if _vol_loaded:
		return
	_vol_loaded = true
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) == OK:
		for k in cf.get_section_keys("volume") if cf.has_section("volume") else []:
			_vol[k] = clampf(float(cf.get_value("volume", k, 0.0)), MIN_DB, MAX_DB)
	if _vol.has("crew") and not _vol.has("hum"):   # until v0.24 the hum went by that slider
		_vol["hum"] = _vol["crew"]


static func _apply_volumes() -> void:
	_load_volumes()
	if AudioServer.get_bus_index(BUS_OUT) == -1:
		return   # applied when the buses are made
	var mdb := get_volume("master")
	AudioServer.set_bus_volume_db(0, mdb)
	AudioServer.set_bus_mute(0, mdb <= MUTE_DB)
	for c in CATEGORIES:
		var db := get_volume(c[0])
		for parent in [BUS_OUT, BUS_IN, BUS_BIG, BUS_NEWS]:
			var b := AudioServer.get_bus_index(cat_bus(c[0], parent))
			if b != -1:
				AudioServer.set_bus_volume_db(b, db)
				AudioServer.set_bus_mute(b, db <= MUTE_DB)


## For the loading screen: load every take of the combat and alert sounds
## now, so the first volley never stalls on a disk read. Space and crew
## sounds stay lazy (they come in slowly). Returns how many takes loaded.
static func preload_combat() -> int:
	if _preloaded:
		return 0
	_preloaded = true
	var n := 0
	var names := {}
	for f in ResourceLoader.list_directory(DIR):   # works in exported builds too (remapped files)
		var f2 := String(f)
		if not f2.ends_with(".wav"):
			continue
		var base := f2.get_basename().get_slice("~", 0)
		if category(base) in ["combat", "alerts"]:
			names[base] = true
		elif base.ends_with("_far"):
			names[base] = true
	for base in names:
		stream(base)
		n += (_streams[base] as Array).size()
	return n
