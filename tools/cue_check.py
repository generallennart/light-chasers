#!/usr/bin/env python3
"""Guard for event cues (vision, 2026-12-23): small speakers and good/bad news.
usage: tools/cue_check.py [assets/sfx]      (standard library only)
- Every cue below, every take: a 200 Hz high-pass costs under 3 dB.
- Every <name>_good / <name>_bad pair: the bad one's spectral centre is at
  least a quarter lower, over the whole sound and over its first second.
- Boarders arriving are never masked inside the ship they board, and still
  sound duller from far away.
- Cues that can happen together do not open alike.
"""
import array, cmath, glob, math, os, re, sys, wave

CUES = ["strange_near", "strange_near_loop", "strange_top_loop", "warhead_doors", "warhead_doors_loop", "warhead_away", "warhead_burn_loop", "warhead_roar_loop", "warhead_roar_near_loop", "warhead_crack", "warhead_blast", "warhead_blast_shield",
        "rocket_rattle", "base_blow", "sonar_ping", "low_air", "spike_snap", "post_blow", "mate_aboard", "sling_go", "zoltan_burst", "crystal_close", "crystal_open", "airless_loop", "pd_fire", "pd_drone", "crew_fall", "drone_break", "dock_has", "crate_down", "crate_last", "part_paid", "ship_paid", "dock_out", "dock_in", "dock_work_loop", "yard_loop", "yard_done",
        "mine_rock_loop", "mine_metal_loop", "mine_piece", "bin_stone", "bin_metal", "hold_full",
        "jump_lost", "cloak_go", "cloak_back", "hook_bite", "tractor_grab", "door_broken",
        "core_grab", "core_drop", "core_loose_good", "core_loose_bad", "core_handoff", "core_set", "core_break",
        "tele_out", "tele_in", "pod_launch", "pod_land", "spike_hit", "hatch_force_loop", "eva_out", "eva_in",
        "rock_hit", "rock_crash", "sp_worm_transit", "sp_throat",
        "hand_shot", "hand_shot_drone", "hand_hit", "power_off", "ping", "ship_ready",
        "emp_launch", "bomb_launch", "emp_hit", "stun_hit", "ion_hit", "fire_hit", "breach_hit", "ward_clap",
        "break_laser", "break_cannon", "break_rocket", "break_medbay", "break_bridge", "break_oxygen", "break_jump", "break_booster", "ship_ram",
        "ram_punch", "halberd_fire", "halberd_cut", "halberd_sizzle", "array_catch", "array_loop", "array_hot_loop", "array_off", "array_eat_loop", "array_burst",
        "drone_turn", "charge_bang", "charge_tick", "charge_armed", "halberd_wind", "charge_defused", "probe_launch", "probe_land", "probe_pulse", "probe_off",
        "hit_laser", "hit_missile", "hit_heavy", "hit_hull", "strange_take",
        "wake_medbay", "wake_clone", "wake_tick", "take_throw", "take_drop", "door_bolt", "door_unbolt", "door_pry_loop",
        "hulk_hum_loop", "ship_hum_loop", "flight_low_loop", "flight_high_loop",
        "beam_tick", "sp_pulsar_sweep", "field_off", "field_on", "echo_charge", "echo_flash", "blast_rise", "shield_drain_loop",
        "mine_tick", "mine_lay", "saw_cut_loop", "saw_free_loop", "saw_disc_off", "sp_dust_loop", "grinder_loop", "grinder_jam", "line_strain_loop",
        "match_win", "match_lost", "core_crack", "step_out", "step_in", "view_moves", "mate_step", "spill_knock",
        "gun_mount", "sp_hull_stone", "sp_broken_loop", "sp_broken_crack"]
# What hit you, by ear: each of these opens unlike the others and unlike all of HIT_OTHERS.
HITS = ["hit_laser", "hit_missile", "hit_heavy", "strange_take"]
HIT_OTHERS = ["hit_hull", "hit_shield", "shield_down", "ion_hit", "emp_hit", "stun_hit", "fire_hit", "breach_hit", "halberd_cut", "array_catch", "array_burst",
              "charge_bang", "probe_land", "ram_punch", "ship_ram", "spike_hit", "pod_land", "ward_clap", "explosion_small", "explosion_large", "reactor_blast"]
# Parts breaking: every take of these opens unlike every take of the other breaks.
BREAKS = ["break_laser", "break_cannon", "break_rocket", "break_medbay", "break_bridge", "break_oxygen", "break_jump", "break_booster"]
# Heard at the same strength all over the ship: never under a light volley.
SHIP_WIDE = ["break_medbay", "break_bridge", "break_oxygen", "break_jump"]
# Can happen together: their first 150 ms must differ (dB, over time and pitch).
TOGETHER = [("tele_out", "tele_in"), ("pod_land", "spike_hit"), ("tele_in", "spike_hit"), ("tele_in", "pod_land"), ("eva_out", "eva_in"),
            ("tractor_grab", "jump_lost"), ("tractor_grab", "hook_bite"), ("core_taken_good", "core_home_good"),
            ("rock_hit", "rock_crash"), ("rock_hit", "hit_hull"), ("rock_hit", "cannon_fire_s"), ("rock_crash", "hit_hull"), ("rock_crash", "spike_hit"),
            ("hand_shot", "hand_hit"), ("power_off", "ship_taken_bad"), ("power_off", "break_machine"), ("hand_shot", "take_throw"), ("hand_shot", "hit_hull"), ("hand_shot", "laser_fire_s"), ("hand_shot", "cannon_fire_s"), ("hand_shot", "footstep_metal"),
            ("hand_hit", "alarm_hit_on_you"), ("hand_hit", "footstep_metal"), ("ping", "take_throw"), ("ping", "ui_volley_ready"), ("ping", "ui_lock"), ("ping", "hand_shot"),
            ("ship_ready", "ship_taken_good"), ("ship_ready", "core_home_good"), ("ship_ready", "door_unbolt"),
            ("sp_worm_transit", "sp_throat"), ("sp_throat", "jump_go"),
            ("emp_launch", "missile_launch_s"), ("bomb_launch", "missile_launch_s"), ("emp_launch", "bomb_launch"), ("emp_hit", "ion_hit"),
            ("emp_hit", "shield_down"), ("ion_hit", "hit_shield"), ("fire_hit", "breach_hit"), ("fire_hit", "hit_hull"), ("breach_hit", "hit_hull"),
            ("ward_clap", "hit_shield"), ("ward_clap", "shot_intercept"), ("ward_clap", "hit_hull"), ("breach_hit", "pod_land"),
            ("ship_ram", "hit_hull"), ("ship_ram", "rock_crash"), ("ship_ram", "spike_hit"), ("ship_ram", "cannon_fire_m"), ("ship_ram", "explosion_large"),
            ("ship_ram", "break_hull"), ("ship_ram", "break_armor"), ("ship_ram", "break_rocket"), ("ship_ram", "death_crumble"),
            ("ram_punch", "hit_hull"), ("ram_punch", "spike_hit"), ("ram_punch", "cannon_fire_m"), ("ram_punch", "break_cannon"), ("ram_punch", "break_hull"),
            ("halberd_fire", "laser_fire_l"), ("halberd_fire", "missile_launch_s"), ("halberd_fire", "ion_fire"), ("halberd_fire", "emp_hit"), ("halberd_cut", "ship_ram"), ("halberd_cut", "hit_hull"), ("halberd_cut", "breach_hit"),
            ("drone_turn", "door_bolt"), ("drone_turn", "hand_shot_drone"), ("drone_turn", "door_unbolt"), ("drone_turn", "ui_lock"), ("drone_turn", "take_throw"), ("drone_turn", "man_station"), ("drone_turn", "cell_ready"), ("drone_turn", "footstep_metal"), ("drone_turn", "spike_hit"),
            ("halberd_sizzle", "halberd_cut"), ("halberd_sizzle", "hit_shield"), ("halberd_sizzle", "shield_down"),
            ("array_catch", "halberd_fire"), ("array_catch", "missile_launch_s"), ("array_burst", "break_laser"), ("array_burst", "break_medbay"), ("array_burst", "reactor_blast"),
            ("charge_bang", "reactor_blast"), ("charge_bang", "hit_hull"), ("charge_bang", "explosion_small"), ("charge_bang", "explosion_large"), ("charge_bang", "break_cannon"), ("charge_bang", "ward_clap"),
            ("probe_launch", "missile_launch_s"), ("probe_launch", "emp_launch"), ("probe_launch", "bomb_launch"), ("probe_land", "breach_hit"), ("probe_land", "pod_land"), ("probe_land", "spike_hit"),
            ("probe_pulse", "emp_hit"), ("probe_pulse", "stun_hit"), ("probe_pulse", "probe_land"), ("probe_off", "door_broken"), ("probe_off", "probe_land"), ("charge_tick", "ui_volley_ready"),
            ("halberd_wind", "rocket_rattle"), ("halberd_wind", "missile_launch_s"), ("halberd_wind", "missile_launch_m"), ("halberd_wind", "missile_ignite"), ("halberd_wind", "alert_fire"),
            ("halberd_wind", "alert_breach"), ("halberd_wind", "alert_reactor"), ("halberd_wind", "halberd_fire"), ("halberd_wind", "boost_burst"), ("halberd_wind", "cruise_charge"), ("halberd_wind", "array_catch"),
            ("halberd_wind", "probe_pulse"), ("charge_defused", "charge_tick"), ("charge_defused", "hit_hull"), ("charge_defused", "door_broken"), ("charge_defused", "probe_off"), ("charge_defused", "charge_bang"),
            ("wake_medbay", "wake_clone"), ("door_pry_loop", "hatch_force_loop"),
            ("take_throw", "take_drop"), ("take_throw", "ui_volley_ready"), ("take_throw", "wake_tick"), ("take_throw", "door_bolt"), ("take_throw", "cannon_fire_s"), ("take_drop", "ship_taken_bad"), ("door_bolt", "door_unbolt"),
            ("beam_tick", "mine_tick"), ("beam_tick", "charge_tick"), ("beam_tick", "jump_tick"), ("beam_tick", "ui_lock"), ("beam_tick", "ui_volley_ready"), ("beam_tick", "field_off"),
            ("field_off", "field_on"), ("field_off", "power_off"), ("field_off", "shield_down"), ("field_off", "take_throw"), ("field_off", "emp_hit"), ("field_off", "ion_hit"), ("field_on", "door_unbolt"), ("field_on", "take_throw"), ("field_on", "ship_ready"),
            ("echo_charge", "halberd_wind"), ("echo_charge", "cruise_charge"), ("echo_charge", "sp_warn_rise"), ("echo_charge", "rocket_rattle"), ("echo_charge", "echo_flash"), ("blast_rise", "echo_charge"), ("blast_rise", "halberd_wind"), ("blast_rise", "cruise_charge"), ("blast_rise", "shield_drain_loop"),
            ("echo_flash", "shield_down"), ("echo_flash", "hit_shield"), ("echo_flash", "emp_hit"),
            ("shield_drain_loop", "hit_shield"), ("shield_drain_loop", "halberd_sizzle"), ("shield_drain_loop", "array_eat_loop"),
            ("mine_tick", "charge_tick"), ("mine_tick", "jump_tick"), ("mine_tick", "ui_lock"), ("mine_tick", "ui_volley_ready"), ("mine_tick", "footstep_metal"),
            ("mine_lay", "bomb_launch"), ("mine_lay", "door_bolt"), ("mine_lay", "take_throw"), ("mine_lay", "drone_turn"),
            ("saw_cut_loop", "door_pry_loop"), ("saw_cut_loop", "hatch_force_loop"), ("saw_cut_loop", "array_eat_loop"), ("saw_cut_loop", "saw_free_loop"), ("saw_cut_loop", "shield_drain_loop"),
            ("grinder_jam", "hit_hull"), ("grinder_jam", "break_machine"), ("grinder_jam", "hook_bite"), ("grinder_loop", "hook_strain_loop"), ("grinder_loop", "saw_free_loop"),
            ("line_strain_loop", "grinder_loop"), ("line_strain_loop", "hook_bite"), ("line_strain_loop", "saw_cut_loop"), ("cloak_go", "cloak_back"), ("cloak_go", "field_off"), ("cloak_go", "power_off"), ("cloak_go", "jump_go"), ("cloak_go", "cruise_wind"), ("cloak_back", "field_on"), ("cloak_back", "jump_arrive"), ("cloak_back", "cruise_charge"), ("cloak_back", "echo_charge")]
# The antimatter warhead: its doors, its way to you, its end in flight, its blast.
TOGETHER += [("warhead_doors", "hatch_force_loop"), ("warhead_doors", "door_bolt"), ("warhead_doors_loop", "grinder_loop"), ("warhead_doors", "warhead_away"),
             ("warhead_away", "missile_launch_l"), ("warhead_away", "missile_ignite"),
             ("warhead_roar_loop", "sp_jet_loop"), ("warhead_roar_loop", "missile_launch_l"), ("warhead_roar_loop", "blast_rise"), ("warhead_roar_loop", "shield_drain_loop"),
             ("warhead_crack", "hand_hit"), ("warhead_crack", "shot_intercept"), ("warhead_crack", "hit_hull"), ("warhead_crack", "warhead_blast"),
             ("warhead_blast", "charge_bang"), ("warhead_blast", "reactor_blast"), ("warhead_blast", "strange_take"), ("warhead_blast", "hit_heavy")]
# Work: a mining laser is no saw in your hull and no door being forced; what comes aboard is no hit.
TOGETHER += [(a, b) for a in ("mine_rock_loop", "mine_metal_loop") for b in ("saw_cut_loop", "saw_free_loop", "door_pry_loop", "hatch_force_loop", "grinder_loop", "shield_drain_loop")]
TOGETHER += [(a, b) for a in ("bin_stone", "bin_metal", "mine_piece") for b in ("hit_hull", "rock_hit", "hold_full")]
TOGETHER += [("hold_full", b) for b in ("hit_hull", "door_bolt", "pod_land", "spike_hit", "power_off", "mine_rock_loop", "mine_metal_loop")] + [("bin_stone", "bin_metal"), ("mine_rock_loop", "mine_metal_loop")]
# Point defence is no gun in the corridor and no cannon; a fall is no bolt, no hit on you and no broken machine.
TOGETHER += [(a, b) for a in ("pd_fire", "pd_drone") for b in ("hand_shot", "hand_shot_drone", "cannon_fire_s", "laser_fire_s", "shot_intercept", "hit_hull")] + [("pd_fire", "pd_drone")]
TOGETHER += [(a, b) for a in ("crew_fall", "drone_break") for b in ("hand_shot", "hand_shot_drone", "hand_hit", "door_bolt", "door_broken", "put_down", "break_machine", "pod_land", "spike_hit", "bin_metal")] + [("crew_fall", "drone_break")]
# The races: the burst is no charge and no EMP, the closing room no bolt and no boarder, the thinning air no breach and no shield running down.
TOGETHER += [("zoltan_burst", b) for b in ("charge_bang", "emp_hit", "ion_hit", "stun_hit", "alert_reactor", "alert_fire", "alert_breach", "shield_down", "hand_shot", "hand_hit", "break_machine", "crew_fall", "hit_hull", "explosion_small", "part_destroyed")]
TOGETHER += [(a, b) for a in ("crystal_close", "crystal_open") for b in ("door_bolt", "door_unbolt", "door_broken", "door_close", "pod_land", "spike_hit", "hand_shot", "hand_hit", "crew_fall", "drone_break", "hit_hull", "dock_out", "dock_in", "bin_stone", "break_machine", "zoltan_burst")] + [("crystal_close", "crystal_open")]
TOGETHER += [("crystal_close", b) for b in ("hatch_force_loop", "door_pry_loop", "mine_rock_loop", "grinder_loop")]
TOGETHER += [("airless_loop", b) for b in ("breach_loop", "shield_drain_loop", "extinguish_loop", "fire_loop", "line_strain_loop", "interior_hum_loop", "charge_loop", "door_pry_loop", "hatch_force_loop", "repair_loop")]
# Once in a while: the snapping spike is no broken part, a far blow no hit on you, a drone set down no boarder, the sling no jump.
TOGETHER += [("spike_snap", b) for b in ("ram_punch", "ship_ram", "part_destroyed", "break_armor", "break_hull", "hit_hull", "spike_hit", "hook_tear", "break_machine", "crystal_open")]
# v0.21: a crack of the Core is no charge and no part breaking; a crewmate's step is no person's; the view's click is no seat, no lock.
TOGETHER += [("core_crack", b) for b in ("charge_tick", "charge_armed", "mine_tick", "beam_tick", "break_hull", "break_armor", "hit_hull", "part_destroyed", "ui_lock", "core_break", "rocket_rattle", "wake_tick")]
TOGETHER += [("mate_step", b) for b in ("footstep_metal", "ui_volley_ready", "mine_tick", "charge_tick", "door_bolt", "hand_shot")]
TOGETHER += [("gun_mount", b) for b in ("door", "man_station", "view_moves", "dry_click", "ui_volley_ready", "ui_lock", "low_air", "alarm_hit_on_you", "door_bolt", "pickup")]
TOGETHER += [("sp_hull_stone", b) for b in ("hit_hull", "hull_wave", "alarm_hit_on_you", "rocket_rattle", "rock_hit", "rock_crash", "hit_laser", "mine_tick", "beam_tick")]
TOGETHER += [("sp_broken_crack", b) for b in ("core_crack", "base_blow", "hit_hull", "cloak_go", "cloak_back")]
TOGETHER += [("alert_end", b) for b in ("match_win", "team_out_good", "alert_fire", "alert_breach", "alert_reactor", "low_energy", "low_air", "alarm_hit_on_you", "rocket_rattle", "shield_down", "strange_near", "break_bridge", "ui_volley_ready", "ui_lock", "tractor_grab", "ping", "sonar_ping", "base_blow")]
TOGETHER += [("seat_knock", b) for b in ("spill_knock", "gun_mount", "man_station", "alarm_hit_on_you", "hit_hull", "sp_hull_stone", "rock_hit", "footstep_metal", "door_bolt", "mate_step", "dry_click", "bin_stone", "ui_lock")]
# A deal is done: goods set down, no part placed, no hit, no yard stroke. A press refused is no alarm and no dry gun.
TOGETHER += [("deal_done", b) for b in ("build_place", "build_remove", "build_invalid", "put_down", "yard_done", "hit_hull", "alarm_hit_on_you", "dock_out", "dock_in", "fab_ready", "door_bolt")]
TOGETHER += [("build_invalid", b) for b in ("build_place", "build_remove", "alert_fire", "alert_breach", "alert_reactor", "low_energy", "dry_click", "low_air", "alarm_hit_on_you")]
CUES += ["deal_done", "build_invalid"]
# The bell for a lost ship is no ping, no crack of the Core and no horn; the shield that is back is no hit on it and no machine that starts.
TOGETHER += [("ship_bell", b) for b in ("sonar_ping", "ping", "core_crack", "match_win", "alert_end", "ship_ready", "low_air", "break_medbay", "team_out_good", "core_home_good", "hit_hull")]
TOGETHER += [("shield_back", b) for b in ("shield_down", "hit_shield", "man_station", "boost_ready", "cell_ready", "field_on", "field_off", "power_off", "door_bolt", "ui_volley_ready", "ui_lock", "low_energy", "alarm_hit_on_you", "deal_done")]
CUES += ["ship_bell", "shield_back"]
TOGETHER += [("saw_disc_off", b) for b in ("break_laser", "break_cannon", "break_machine", "break_hull", "hit_hull", "hook_bite", "ship_ram", "saw_cut_loop", "break_armor")]
# A mended part that works again: not the shield, not a part that goes off, not the boarders' stun that uses the same motor.
TOGETHER += [("works_again", b) for b in ("shield_back", "power_off", "cell_ready", "man_station", "boost_ready", "plug_in", "gun_mount", "put_down", "door_bolt", "stun_hit", "grinder_jam", "mate_aboard", "drone_turn", "low_energy", "alert_breach", "alert_fire", "hit_hull", "alarm_hit_on_you")]
CUES += ["works_again"]
TOGETHER += [("closing", b) for b in ("alert_end", "alert_breach", "alert_fire", "alert_reactor", "alarm_hit_on_you", "ping", "sonar_ping", "ship_bell", "mine_tick", "beam_tick", "drone_turn", "ui_lock", "hand_shot", "jump_arrive", "cruise_wind", "hit_hull", "hit_laser", "core_crack", "low_air")]
CUES += ["closing"]
TOGETHER += [("drone_roll_loop", b) for b in ("repair_loop", "extinguish_loop", "door_pry_loop", "grinder_loop", "saw_cut_loop", "hatch_force_loop", "fire_loop", "breach_loop", "mate_step", "drone_turn")]
CUES += ["drone_roll_loop"]
TOGETHER += [("vault_shut", b) for b in ("base_blow", "hit_hull", "hit_heavy", "part_destroyed", "explosion_small", "explosion_large", "pod_land", "spike_hit", "dock_in", "dock_out", "core_set", "core_grab", "core_taken_good", "core_taken_bad", "door_bolt", "door_broken", "cannon_fire_m", "cannon_fire_l", "wreck_down", "ship_bell", "break_cannon", "break_laser")]
CUES += ["vault_shut"]
# A player's step beside you (a crewmate's is the same boots, softer: no pair).
TOGETHER += [("player_step", b) for b in ("ui_volley_ready", "mine_tick", "charge_tick", "door_bolt", "hand_shot", "hand_hit", "seat_knock", "drone_turn", "drone_roll_loop", "step_in", "step_out", "sp_star_begins", "ui_lock")]
CUES += ["player_step"]
# v0.24: old rooms lifted off at the dock, a shell in the roof gun again, a tractor that lets go.
TOGETHER += [("yard_lift", b) for b in ("yard_done", "dock_in", "dock_out", "hit_hull", "part_destroyed", "break_hull", "door_broken", "plate_bolt", "vault_shut", "works_again", "ship_ram", "rock_crash", "base_blow", "shell_home", "ship_ready")]
TOGETHER += [("shell_home", b) for b in ("dry_click", "gun_mount", "load_switch", "man_station", "ui_volley_ready", "cell_ready", "door_bolt", "hit_hull", "warhead_load", "seat_knock", "boost_ready", "ui_lock", "tractor_free", "vault_shut")]
TOGETHER += [("tractor_free", b) for b in ("tractor_grab", "jump_lost", "jump_tick", "jump_go", "hook_bite", "hook_tear", "shield_back", "shield_down", "ui_lock", "lock_off", "hit_hull", "hit_shield", "hit_laser", "part_destroyed", "closing", "alert_end", "low_energy", "boost_ready", "boost_burst", "cruise_engage", "spike_snap", "power_off")]
CUES += ["yard_lift", "shell_home", "tractor_free"]
# A crewmate's request is no refused press, no enemies closing, no knock for your station and no alarm.
TOGETHER += [("crew_call", b) for b in ("build_invalid", "closing", "seat_knock", "alert_end", "alert_breach", "alert_fire", "alert_reactor", "low_energy", "low_air", "alarm_hit_on_you", "ping", "sonar_ping", "ui_lock", "ui_volley_ready", "man_station", "dry_click", "mine_tick", "beam_tick", "door_bolt", "hand_shot")]
CUES += ["crew_call"]
# A star turning to strange matter is no hit, no strange warhead, no quake and no crack of the Core or the broken planet.
TOGETHER += [("sp_star_turns", b) for b in ("strange_take", "strange_near", "sp_quake", "sp_flare", "sp_thunder", "sp_broken_crack", "core_crack", "hit_hull", "hull_wave", "reactor_blast", "explosion_large", "base_blow", "ship_bell", "break_hull")]
TOGETHER += [("sp_star_begins", b) for b in ("sp_star_turns", "strange_take", "strange_near", "sp_broken_crack", "core_crack", "hit_hull", "hand_shot", "hand_hit", "breach_hit", "shield_down", "crystal_open", "ui_lock", "mine_tick", "charge_tick", "footstep_metal")]
CUES += ["sp_star_turns", "sp_star_begins", "sp_ash_loop"]
# A sleeping star that wakes is no danger, no match end, no horn, no strange matter; its count is no engine and no charge.
TOGETHER += [("sp_wake_swell", b) for b in ("match_win", "match_lost", "sp_star_turns", "sp_star_begins", "strange_take", "strange_near", "sp_flare", "sp_warn_rise", "blast_rise", "ship_bell", "hull_wave")]   # (not its own count: that runs into it)
TOGETHER += [("sp_wake_count", b) for b in ("sp_warn_rise", "blast_rise", "strange_near", "sp_infall_pressure", "match_win")]
CUES += ["sp_wake_swell", "sp_wake_count"]
# The ash front hides you and hurts nobody: it is no grit, no shield running down, no air leaving and no fire.
TOGETHER += [("sp_ash_loop", b) for b in ("sp_dust_loop", "shield_drain_loop", "breach_loop", "airless_loop", "fire_loop", "extinguish_loop", "sp_field_loop", "flight_low_loop", "saw_free_loop")]
TOGETHER += [("view_moves", b) for b in ("man_station", "ui_lock", "dry_click", "ui_volley_ready", "charge_tick", "beam_tick", "ping", "cannon_fire_s", "laser_fire_s")]
TOGETHER += [(a, b) for a in ("step_out", "step_in") for b in ("eva_out", "eva_in", "footstep_metal", "crew_fall", "hand_hit", "put_down", "pod_land", "spike_hit", "door_bolt")] + [("step_out", "step_in")]
TOGETHER += [("spill_knock", b) for b in ("rock_hit", "hit_hull", "break_storage", "pod_land", "bin_metal", "bin_stone", "probe_land", "dock_out", "crew_fall")]
TOGETHER += [("match_win", "match_lost"), ("match_win", "team_out_good"), ("match_win", "sp_warn_rise"), ("match_lost", "power_off"), ("match_lost", "team_out_bad"), ("match_lost", "break_machine")]
# The strange warhead at your ship: no other warhead, no rocket, no saw, no fire, no shield being drained.
TOGETHER += [(a, b) for a in ("strange_near", "strange_near_loop") for b in ("warhead_roar_loop", "warhead_roar_near_loop", "warhead_burn_loop", "rocket_rattle", "missile_launch_l", "missile_ignite", "blast_rise", "shield_drain_loop", "line_strain_loop", "hook_strain_loop", "saw_cut_loop", "saw_free_loop", "grinder_loop", "alert_reactor", "alert_fire", "alert_breach", "low_air", "door_pry_loop", "hatch_force_loop", "airless_loop", "array_eat_loop", "fire_loop", "breach_loop", "extinguish_loop", "repair_loop")]
# A wooden rattle for rockets at your ship: no alarm of the ship, no tick of a count, no gun of yours, no hit.
TOGETHER += [("charge_armed", b) for b in ("charge_tick", "charge_defused", "ui_volley_ready", "ui_lock", "beam_tick", "mine_tick", "jump_tick", "dry_click", "rocket_rattle", "alarm_hit_on_you", "low_air")]
TOGETHER += [("rocket_rattle", b) for b in ("alert_reactor", "alert_fire", "alert_breach", "low_energy", "ui_volley_ready", "ui_lock", "ping", "missile_launch_s", "missile_launch_m", "missile_launch_l", "missile_ignite", "alarm_hit_on_you", "pd_fire", "pd_drone", "shot_intercept", "charge_tick", "mine_tick", "jump_tick", "beam_tick", "wake_tick", "echo_charge", "blast_rise", "hit_hull", "hit_shield", "hit_laser", "hit_missile", "laser_fire_s", "laser_fire_m", "cannon_fire_s", "cannon_fire_m", "door_bolt", "hand_shot", "spike_snap", "boost_ready", "man_station", "cell_ready", "warhead_doors", "warhead_away", "warhead_burn_loop", "warhead_roar_loop", "warhead_roar_near_loop", "warhead_crack", "warhead_blast", "warhead_blast_shield")]
TOGETHER += [("base_blow", b) for b in ("post_blow", "hit_hull", "hit_heavy", "explosion_small", "explosion_large", "death_wave", "reactor_blast", "ship_taken_bad", "team_out_bad", "core_taken_bad", "core_home_bad", "sonar_ping", "part_destroyed")]
TOGETHER += [("post_blow", b) for b in ("hit_hull", "hit_heavy", "explosion_small", "explosion_large", "death_wave", "reactor_blast", "ship_taken_bad", "team_out_bad", "core_taken_bad")]
TOGETHER += [("mate_aboard", b) for b in ("pod_land", "spike_hit", "tele_in", "crew_fall", "drone_break", "put_down", "man_station", "drone_turn", "door_bolt", "dock_in", "dock_out", "probe_land")]
TOGETHER += [("sling_go", b) for b in ("jump_go", "cruise_engage", "boost_burst", "sp_throat", "sp_horizon", "ship_ram", "rock_crash", "hit_heavy", "tractor_grab")]
# LOW AIR is the suit speaking, no alarm of the ship.
TOGETHER += [("low_air", b) for b in ("alert_reactor", "alert_fire", "alert_breach", "shield_drain_loop", "rocket_rattle", "alarm_hit_on_you", "low_energy", "beam_tick", "mine_tick", "charge_tick", "jump_tick", "cell_ready", "ping", "ui_lock", "ui_volley_ready", "wake_tick", "hold_full", "team_out_bad", "ship_taken_bad", "ship_ready", "probe_pulse", "airless_loop")]
TOGETHER += [(a, b) for a in ("core_loose_good", "core_loose_bad") for b in ("core_taken_good", "core_taken_bad", "core_grab", "core_home_good", "core_delivered_good", "team_out_good", "team_out_bad", "ship_taken_bad", "explosion_large", "part_destroyed", "hit_hull", "hit_heavy", "wreck_down", "power_off", "post_blow", "base_blow", "rocket_rattle")]
TOGETHER += [("sonar_ping", b) for b in ("low_air", "post_blow", "ping", "probe_pulse", "alert_reactor", "rocket_rattle", "ship_ready", "team_out_bad", "ship_taken_bad", "core_taken_bad", "core_delivered_bad", "sp_pulsar_tick", "cell_ready")]
# The dock's arm is nobody boarding you; the conveyor and the yard's press are no grinder and no door being forced.
TOGETHER += [(a, b) for a in ("dock_out", "dock_in") for b in ("pod_land", "spike_hit", "door_bolt", "hook_bite", "tractor_grab", "hold_full", "hit_hull")]
TOGETHER += [(a, b) for a in ("dock_work_loop", "yard_loop") for b in ("grinder_loop", "hatch_force_loop", "door_pry_loop", "saw_cut_loop", "mine_rock_loop", "mine_metal_loop", "fire_loop")]
POSTS = ["kit_aboard", "post_unfold_loop", "post_part", "post_stands", "post_silent", "fab_press", "fab_ready", "load_switch", "plate_bolt"]
# Raiders at the gate are not yet a shot at the Outpost.
TOGETHER += [("gate_seen", b) for b in ("base_blow", "post_blow", "post_silent", "ping", "sonar_ping", "take_throw", "hit_hull", "door_bolt", "put_down", "core_crack")]
CUES += ["gate_seen"]
CUES += POSTS
DANGER_LOOPS = ["grinder_loop", "hatch_force_loop", "door_pry_loop", "saw_cut_loop"]
TOGETHER += [("post_unfold_loop", b) for b in DANGER_LOOPS + ["mine_rock_loop", "mine_metal_loop", "yard_loop", "dock_work_loop", "fire_loop"]]
TOGETHER += [("post_part", b) for b in ("hit_hull", "door_bolt", "rock_hit", "bin_metal", "post_stands", "pod_land", "spike_hit")]
TOGETHER += [("post_stands", b) for b in ("hit_hull", "hit_heavy", "yard_done", "explosion_small", "pod_land", "rock_hit")]
TOGETHER += [("kit_aboard", b) for b in ("pod_land", "spike_hit", "bin_metal", "bin_stone", "hit_hull", "dock_out", "dock_in", "hold_full", "put_down", "crew_fall")]
TOGETHER += [("post_silent", b) for b in ("post_blow", "base_blow", "team_out_bad", "power_off", "core_taken_bad", "match_lost")]
TOGETHER += [(a, b) for a in ("post_blow", "post_silent", "base_blow") for b in ("rocket_rattle", "shield_down", "alarm_hit_on_you", "alert_breach", "alert_reactor")]
TOGETHER += [("fab_press", b) for b in DANGER_LOOPS + ["yard_loop", "door_bolt", "door_close", "hit_hull", "footstep_metal", "fab_ready"]]
TOGETHER += [("fab_ready", b) for b in ("dock_out", "dock_in", "door", "door_close", "door_bolt", "spike_hit", "put_down")]
# The reward at the dock (v0.25).
TOGETHER += [("dock_has", b) for b in ("dock_out", "dock_in", "man_station", "view_moves", "put_down", "seat_knock", "hit_hull", "door_bolt", "crate_down", "gun_mount", "lock_off")]
TOGETHER += [(a, b) for a in ("crate_down", "crate_last") for b in ("dock_out", "dock_in", "bin_stone", "bin_metal", "hit_hull", "part_paid", "ship_paid", "yard_done", "hold_full", "put_down", "door_bolt", "spike_hit", "pod_land")]
TOGETHER += [(a, b) for a in ("part_paid", "ship_paid") for b in ("yard_done", "yard_lift", "ship_ready", "deal_done", "hit_hull", "plate_bolt", "vault_shut", "door_bolt", "spike_hit", "pod_land", "hand_shot", "dock_out")] + [("part_paid", "ship_paid")]
TOGETHER += [("load_switch", b) for b in ("dry_click", "ui_lock", "man_station", "view_moves", "beam_tick", "charge_armed")]
TOGETHER += [("plate_bolt", b) for b in ("hand_shot", "hand_shot_drone", "saw_cut_loop", "door_pry_loop", "hatch_force_loop", "repair_loop", "put_down", "grinder_loop")]
TOGETHER += [("dock_work_loop", "yard_loop"), ("yard_done", "hit_heavy"), ("yard_done", "hit_hull"), ("yard_done", "spike_hit"), ("yard_done", "explosion_small")]
TOGETHER += [(a, b) for i, a in enumerate(HITS) for b in HITS[i + 1:] + HIT_OTHERS]
# Open with the same stroke on purpose; what follows (150 to 500 ms) must differ.
AFTER = [("emp_hit", "stun_hit")]
MIN_OPEN = 8.0    # two takes of one sound sit at 2 to 6
# Boarders arriving: near and at the far end of any ship ("_far"), never under
# a light volley (loudest tenth of a second with the game's level, dB).
ARRIVE = ["tele_in", "pod_land", "spike_hit", "emp_hit", "stun_hit", "ion_hit", "fire_hit", "breach_hit", "ward_clap", "ship_ram", "ram_punch", "halberd_cut", "probe_land", "probe_pulse", "take_throw", "take_drop"]
MIN_ABOARD = -19.0
# Warnings played flat to everybody it threatens (Sfx.danger): never under it either.
DANGERS = ["strange_near", "strange_near_loop", "beam_tick", "field_off", "echo_charge", "echo_flash", "blast_rise", "shield_drain_loop", "mine_tick", "saw_cut_loop", "line_strain_loop", "warhead_roar_loop", "warhead_crack"]
# Aboard, on foot, a sound straight ahead of you comes out 3 dB under its file and level.
FOOT = -3.0
MAX_FAR_BRIGHT = 0.6   # far spectral centre, share of the near one
MAX_LOSS = 3.0    # dB
MIN_APART = 0.25
N = 4096


def load(path):
    w = wave.open(path)
    if w.getsampwidth() != 2:
        raise SystemExit("%s: want 16-bit PCM" % path)
    a = array.array("h", w.readframes(w.getnframes()))
    if sys.byteorder == "big":
        a.byteswap()
    ch = w.getnchannels()
    return [sum(a[i:i + ch]) / (32768.0 * ch) for i in range(0, len(a), ch)], w.getframerate()


try:   # much faster where it is installed; the numbers are the same
    import numpy
except ImportError:
    numpy = None


def fft(x):
    if numpy:
        return numpy.fft.fft(x).tolist()
    n = len(x)
    if n == 1:
        return x
    e, o = fft(x[0::2]), fft(x[1::2])
    t = [cmath.exp(-2j * math.pi * k / n) * o[k] for k in range(n // 2)]
    return [e[k] + t[k] for k in range(n // 2)] + [e[k] - t[k] for k in range(n // 2)]


def spectrum(x):
    """Power per bin, summed over half-overlapping Hann windows."""
    p = [0.0] * (N // 2)
    win = [0.5 - 0.5 * math.cos(2 * math.pi * i / N) for i in range(N)]
    x = [0.0] * (N // 2) + x + [0.0] * N
    for s in range(0, len(x) - N, N // 2):
        f = fft([a * b for a, b in zip(x[s:s + N], win)])
        for k in range(N // 2):
            p[k] += abs(f[k]) ** 2
    return p


def centre(p, sr):
    return sum(k * sr / N * v for k, v in enumerate(p)) / sum(p)


def loss(p, sr):
    """What a 4th-order Butterworth high-pass at 200 Hz takes off (dB)."""
    kept = sum(v / (1.0 + (200.0 / (k * sr / N)) ** 8) for k, v in enumerate(p) if k > 0)
    return 10.0 * math.log10(sum(p) / kept)


def loudest(x, sr):
    n, best, e = int(0.1 * sr), 0.0, 0.0
    for i, v in enumerate(x):
        e += v * v - (x[i - n] ** 2 if i >= n else 0.0)
        best = max(best, e)
    return 10.0 * math.log10(best / n + 1e-12)


SFX = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "scripts", "sfx.gd")).read()


def level(name):
    """The cue's level (dB) in Sfx.MIX."""
    return float(re.search(r'"%s": \[(-?[\d.]+)' % name, SFX).group(1))


def opening(path, t0=0.0, t1=0.15):
    """From t0 to t1 (the first 150 ms) as a small picture: 12 bands (200 Hz to 10 kHz) by
    steps of 1024 samples, dB under the loudest spot, floor -40."""
    x, sr = load(path)
    n, bands = 1024, []
    edge = [200.0 * 50.0 ** (i / 12.0) for i in range(13)]
    win = [0.5 - 0.5 * math.cos(2 * math.pi * i / n) for i in range(n)]
    x = list(x) + [0.0] * max(0, int(t1 * sr) - len(x))
    for s in range(int(t0 * sr), int(t1 * sr) - n, n // 2):
        f = fft([a * b for a, b in zip(x[s:s + n], win)])
        p = [abs(v) ** 2 for v in f[:n // 2]]
        for lo, hi in zip(edge, edge[1:]):
            i = max(1, round(lo * n / sr))
            bands.append(sum(p[i:max(i + 1, round(hi * n / sr))]))
    top = max(bands)
    return [max(-40.0, 10.0 * math.log10(v / top + 1e-9)) for v in bands]


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "assets/sfx"
    fails = 0

    def check(ok, text):
        nonlocal fails
        fails += not ok
        print("%s %s" % ("ok  " if ok else "FAIL", text))

    pairs = sorted(os.path.basename(p)[:-9] for p in glob.glob(os.path.join(root, "*_good.wav")))
    check(bool(pairs), "%d good/bad pairs found" % len(pairs))
    for name in CUES + [p + m for p in pairs for m in ("_good", "_bad")]:
        takes = [p for p in [os.path.join(root, name + ".wav")] + sorted(glob.glob(os.path.join(root, name + "~*.wav"))) if os.path.exists(p)]
        check(bool(takes), "%s exists" % name)
        for path in takes:
            x, sr = load(path)
            d = loss(spectrum(x), sr)
            check(d < MAX_LOSS, "%s loses %.1f dB to a 200 Hz high-pass" % (os.path.basename(path), d))
    for name in pairs:
        (g, sr), (b, sb) = (load(os.path.join(root, name + m + ".wav")) for m in ("_good", "_bad"))
        for what, cg, cb in (("whole", centre(spectrum(g), sr), centre(spectrum(b), sb)),
                             ("first second", centre(spectrum(g[:sr]), sr), centre(spectrum(b[:sb]), sb))):
            check(cb <= cg * (1.0 - MIN_APART), "%s, %s: good %d Hz, bad %d Hz (%.0f%% lower)" % (name, what, cg, cb, 100.0 * (1.0 - cb / cg)))
    for a, b in TOGETHER:
        oa, ob = (opening(os.path.join(root, n + ".wav")) for n in (a, b))
        d = math.sqrt(sum((u - v) ** 2 for u, v in zip(oa, ob)) / len(oa))
        check(d >= MIN_OPEN, "%s and %s open %.1f dB apart" % (a, b, d))
    for a, b in AFTER:
        oa, ob = (opening(os.path.join(root, n + ".wav"), 0.15, 0.5) for n in (a, b))
        d = math.sqrt(sum((u - v) ** 2 for u, v in zip(oa, ob)) / len(oa))
        check(d >= MIN_OPEN, "%s and %s go on %.1f dB apart (150 to 500 ms)" % (a, b, d))
    for name in DANGERS:
        for path in sorted(glob.glob(os.path.join(root, name + ".wav")) + glob.glob(os.path.join(root, name + "~*.wav"))):
            v = loudest(*load(path)) + level(name)
            check(v >= MIN_ABOARD, "%s is %.1f dB aboard" % (os.path.basename(path), v))
    for name in ARRIVE:
        for near in sorted(glob.glob(os.path.join(root, name + ".wav")) + glob.glob(os.path.join(root, name + "~*.wav"))):
            suf = os.path.basename(near)[len(name):]
            far = os.path.join(root, name + "_far" + suf)
            if not os.path.exists(far):
                check(False, "%s has no far version" % os.path.basename(near))
                continue
            (a, sr), (b, _) = load(near), load(far)
            d = loss(spectrum(b), sr)
            check(d < MAX_LOSS, "%s loses %.1f dB to a 200 Hz high-pass" % (os.path.basename(far), d))
            mid = [(u + v) / 2.0 for u, v in zip(a, b)]   # how Sfx.through_hull fades half way
            lv = [loudest(x, sr) + level(name) for x in (a, mid, b)]
            check(min(lv) >= MIN_ABOARD, "%s aboard: near %.1f, half way %.1f, far %.1f dB" % ((os.path.basename(near),) + tuple(lv)))
            r = centre(spectrum(b), sr) / centre(spectrum(a), sr)
            check(r <= MAX_FAR_BRIGHT, "%s far is %.0f%% as bright as near" % (os.path.basename(near), 100 * r))
    takes = {}
    for path in sorted(glob.glob(os.path.join(root, "break_*.wav")) + glob.glob(os.path.join(root, "reactor_blast*.wav"))):
        takes.setdefault(os.path.basename(path)[:-4].split("~")[0], []).append(opening(path))
    for a in BREAKS:
        d, b = min((math.sqrt(sum((u - v) ** 2 for u, v in zip(x, y)) / len(x)), n) for n in takes if n != a for x in takes[a] for y in takes[n])
        check(d >= MIN_OPEN, "%s opens %.1f dB or more from any other break (nearest %s)" % (a, d, b))
    for name in SHIP_WIDE:
        for path in sorted(glob.glob(os.path.join(root, name + "*.wav"))):
            lv = loudest(*load(path)) + level(name)
            check(lv >= MIN_ABOARD, "%s aboard: %.1f dB" % (os.path.basename(path), lv))
    # On foot: a shot in your own room, and a shell on your hull (a middling hit) with what Sfx._hit adds.
    middling = 8.0 * 0.35 / 0.5 - 7.0
    aboard = lambda name: float(re.search(r'const ABOARD_HITS := \{.*?"%s": ([\d.]+)' % name, SFX).group(1))
    for name, more in (("hand_shot", 0.0), ("hand_shot_drone", 0.0), ("hit_hull", aboard("hit_hull") + middling), ("hit_missile", aboard("hit_missile") + middling)):
        for path in sorted(glob.glob(os.path.join(root, name + ".wav")) + glob.glob(os.path.join(root, name + "~*.wav"))):
            lv = loudest(*load(path)) + level(name) + more + FOOT
            check(lv >= MIN_ABOARD, "%s on foot aboard: %.1f dB" % (os.path.basename(path), lv))
        check(not os.path.exists(os.path.join(root, name + "_far.wav")), "%s falls over the ship's length (no far version holding it up)" % name)
    check(re.search(r"return -12\.0 \* clampf\(\(dist - 5\.0\) / HULL_REACH", SFX) is not None, "a sound falls 12 dB through the hull")
    print("FAILS: %d" % fails)
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
