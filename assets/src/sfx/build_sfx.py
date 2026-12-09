# Builds Light Chasers' sound effects from licensed library recordings.
# usage: build.py LIBROOT OUTDIR [name ...]
# Every sound = layers of library files: trimmed, pitched (resample), filtered,
# faded, mixed, peak-normalised. Variants -> name.wav, name~2.wav, ...
import sys, os, subprocess, json, numpy as np
from scipy import signal
SR = 44100
LIB = sys.argv[1]; OUT = sys.argv[2]; ONLY = set(sys.argv[3:])

def load(rel):
    p = os.path.join(LIB, rel)
    r = subprocess.run(["ffmpeg", "-v", "quiet", "-i", p, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"], capture_output=True)
    x = np.frombuffer(r.stdout, dtype=np.float32).astype(np.float64)
    if len(x) == 0:
        raise SystemExit("empty: " + rel)
    return x

_cache = {}
def L(rel, start=0.0, dur=None, pitch=1.0, gain=0.0, at=0.0, hp=None, lp=None, fin=0.002, fout=0.05, rev=False, env=None):
    """One layer. pitch < 1 = lower and longer (tape style). at = offset in the mix (s)."""
    if rel not in _cache:
        _cache[rel] = load(rel)
    x = _cache[rel]
    a = int(start * SR)
    b = len(x) if dur is None else a + int(dur * SR / 1.0 * pitch)   # dur in output seconds
    y = x[a:b].copy()
    if pitch != 1.0:
        n = int(len(y) / pitch)
        y = signal.resample_poly(y, 1000, int(round(1000 * pitch)))[:max(n, 1)] if len(y) > 0 else y
    if hp:
        y = signal.sosfilt(signal.butter(2, hp, 'hp', fs=SR, output='sos'), y)
    if lp:
        y = signal.sosfilt(signal.butter(2, lp, 'lp', fs=SR, output='sos'), y)
    if rev:
        y = y[::-1]
    nf = int(fin * SR); no = int(fout * SR)
    if nf > 0 and len(y) > nf:
        y[:nf] *= np.linspace(0, 1, nf)
    if no > 0 and len(y) > no:
        y[-no:] *= np.linspace(1, 0, no) ** 2
    if env is not None:   # [(t, gain)] breakpoints in seconds
        t = np.arange(len(y)) / SR
        y *= np.interp(t, [e[0] for e in env], [e[1] for e in env])
    pk = np.abs(y).max() + 1e-9
    y = y / pk * (10 ** (gain / 20.0))       # each layer at its own gain, peak-relative
    return (int(at * SR), y)

def mix(layers, peak_db=-1.0, length=None, tail=0.03):
    n = max(o + len(y) for o, y in layers)
    if length:
        n = int(length * SR)
    m = np.zeros(n)
    for o, y in layers:
        e = min(n, o + len(y))
        m[o:e] += y[:e - o]
    # gentle soft clip, then normalise
    m = np.tanh(m * 1.2) / np.tanh(1.2)
    nt = int(tail * SR)
    if nt and len(m) > nt:
        m[-nt:] *= np.linspace(1, 0, nt)
    m = m / (np.abs(m).max() + 1e-9) * 10 ** (peak_db / 20)
    return m

def loopify(m, xf=0.4):
    """Seamless loop: crossfade the last xf seconds into the start."""
    k = int(xf * SR)
    head = m[:k].copy(); tail = m[-k:].copy()
    w = np.linspace(0, 1, k)
    out = m[k:].copy()
    out[-k:] = tail * (1 - w) + head * w
    return out

def write(name, m):
    os.makedirs(OUT, exist_ok=True)
    pcm = (np.clip(m, -1, 1) * 32767).astype('<i2').tobytes()
    p = os.path.join(OUT, name + ".wav")
    subprocess.run(["ffmpeg", "-v", "quiet", "-y", "-f", "s16le", "-ar", str(SR), "-ac", "1", "-i", "-", p], input=pcm, check=True)

TARGET = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "targets.json")))
LIFT = {"hit_hull": 2.0, "hit_shield": 2.0, "part_destroyed": 2.0, "laser_fire_l": 1.5, "cannon_fire_l": 1.0}   # dB above the old mix where the old was too timid

def loud(m):
    w = int(0.3 * SR)
    e = np.convolve(m ** 2, np.ones(w) / w, 'valid') if len(m) > w else np.array([np.mean(m ** 2)])
    return 10 * np.log10(e.max() + 1e-12)

def out(name, variants, loop=False, peak=-1.0):
    if ONLY and name not in ONLY:
        return
    for i, v in enumerate(variants):
        m = mix(v, peak)
        if loop:
            m = loopify(m)
        if name in TARGET:   # same loudness as the mix was tuned for (game balance stays)
            g = 10 ** ((TARGET[name] + LIFT.get(name, 0.0) - loud(m)) / 20)
            m = m * min(g, 10 ** (peak / 20) / (np.abs(m).max() + 1e-9))
        write(name if i == 0 else "%s~%d" % (name, i + 1), m)
    print(name, len(variants))

# ---- library shorthands -------------------------------------------------------------
K = "boyquotes/kenney-sci-fi-sounds-for-godot/addons/kenney sci-fi sounds/"
KI = "zuujis-cc0/opengameart-kenney-sound-effect/interface-sounds/kenney_interfaceSounds/Audio/"
OC = "facebookincubator/meta-open-sound/corpora/oculus-audio-pack/ogg/"
C150 = "zuujis-cc0/oga1/150-combat-sound-effects/150gameeffectsounds/"
FA = "zuujis-cc0/oga11/the-free-firearm-sound-library/Prepared SFX Library/Prepared SFX Library/"
SF = "zuujis-cc0/oga11/space-sound-effects/SpaceSFX1/SpaceSFX1/"
EL = "zuujis-cc0/oga8/electricity-game-sound-pack/"
BLG = "zuujis-cc0/oga10/50-free-scifi-soundfx-192khz-64-bit-24576kbps-wav/50-Free-SciFi-SFX-blacklodgegames.com_/50-Free-SciFi-SFX-blacklodgegames.com/"
MW = "zuujis-cc0/oga10/100-cc0-metal-and-wood-sfx/100-CC0-wood-metal-SFX/"
SC = "zuujis-cc0/oga10/50-cc0-sci-fi-sfx/sci-fi-sfx/"
LOOPS = "zuujis-cc0/oga10/30-cc0-sfx-loops/sfx_loops/"
THUMP = K + "low_frequency_explosion_001.ogg"
THUMP_BIG = K + "low_frequency_explosion_000.ogg"

# ---- weapons (FTL/Cosmoteer: short, punchy, a low body under every shot) --------------------
out("laser_fire_s", [[L(K + "laser_retro_%03d.ogg" % i, fout=0.06), L(THUMP, dur=0.14, gain=-13, lp=300, fout=0.08)] for i in (0, 1, 3, 4)])
out("laser_fire_m", [[L(K + "laser_large_%03d.ogg" % i, dur=0.45, fout=0.2), L(THUMP, dur=0.2, gain=-9, lp=260, fout=0.12)] for i in (0, 1, 3)])
out("laser_fire_l", [[L(K + "laser_large_%03d.ogg" % i, dur=0.6, pitch=0.78, fout=0.25),
		L(C150 + "04_magic_spells/HeavyZap_s01.wav", pitch=0.8, gain=-6, fout=0.2),
		L(THUMP_BIG, dur=0.45, gain=-5, lp=220, fout=0.25)] for i in (1, 2, 4)])
out("pd_fire", [[L(SC + "shoot_01.ogg", fout=0.03), L(K + "laser_small_001.ogg", gain=-6, fout=0.05)]])
mos = [1.03, 5.02, 9.15, 14.13]
out("cannon_fire_s", [[L(FA + "SKS/U_19P.wav", start=t - 0.02, dur=0.55, pitch=0.82, fout=0.3), L(THUMP, dur=0.18, gain=-8, lp=240)] for t in (2.61, 8.01, 12.78)])
out("cannon_fire_m", [[L(FA + "Mosin Nagant/M_21P.wav", start=t - 0.02, dur=0.9, pitch=0.7, fout=0.45), L(THUMP, dur=0.3, gain=-5, lp=200, fout=0.15)] for t in mos[:3]])
out("cannon_fire_l", [[L(FA + "Model 12/K_17P.wav", start=t - 0.02, dur=1.3, pitch=0.55, fout=0.6),
		L(FA + "Mosin Nagant/M_21P.wav", start=mos[3] - 0.02, dur=0.6, pitch=0.62, gain=-5, fout=0.3),
		L(THUMP_BIG, dur=0.7, gain=-2, lp=180, fout=0.35)] for t in (0.91, 7.06)])
out("missile_launch_s", [[L(THUMP, dur=0.16, gain=-4, lp=300), L(SC + "rocket_01.ogg", dur=0.8, pitch=1.25, gain=-3, fout=0.4),
		L("zuujis-cc0/oga1/boost-or-launch-or-thruster-sound-effect/boost_0.mp3", gain=-6)]])
out("missile_launch_m", [[L(THUMP, dur=0.25, gain=-3, lp=260), L(SC + "rocket_01.ogg", dur=1.2, gain=-2, fout=0.5),
		L(K + "thruster_fire_00%d.ogg" % i, start=1.1, dur=0.9, gain=-8, fin=0.02, fout=0.5)] for i in (1, 3)])
out("missile_launch_l", [[L(THUMP_BIG, dur=0.5, gain=-2, lp=200, fout=0.25), L(SC + "rocket_01.ogg", dur=1.6, pitch=0.8, gain=-2, fout=0.7),
		L("zuujis-cc0/oga3/starship-take-off/starship_take_off_0.mp3", start=1.3, dur=1.6, gain=-6, fin=0.05, fout=0.8)]])
out("pod_launch", [[L(OC + "DOORMetl_HatchOpen_OS_01.ogg", gain=-4), L(SC + "rocket_01.ogg", at=0.25, dur=1.4, pitch=0.9, gain=-2, fout=0.6)]])

# ---- hits and destruction --------------------------------------------------------------------
out("hit_hull", [[L(K + "explosion_crunch_00%d.ogg" % c, dur=0.45, fout=0.25), L(MW + "metal_slam_01.ogg", gain=-6),
		L(OC + "METLImpt_MetalHitSurface_OS_0%d.ogg" % m, dur=0.4, gain=-8, fout=0.2)] for c, m in ((0, 1), (3, 5), (1, 3))])
out("part_destroyed", [[L(K + "explosion_crunch_00%d.ogg" % c, dur=0.9, fout=0.4), L("zuujis-cc0/oga8/mechanical-explosion/mechanical_explosion.wav", gain=-4, fout=0.4),
		L(THUMP_BIG, dur=0.6, gain=-4, lp=200, fout=0.3), L(MW + "metal_falling_02.ogg", at=0.15, gain=-12)] for c in (1, 3)])
out("hit_shield", [[L(EL + "shieldhit.wav", dur=0.8, fout=0.35), L(K + "force_field_00%d.ogg" % i, gain=-4, fout=0.2)] for i in (0, 3)])
out("shield_down", [[L(EL + "powerdown.wav", fout=0.5), L(BLG + "blg_energy_field_08.wav", gain=-4, fout=0.4), L(EL + "shieldhit.wav", gain=-3, pitch=0.8)]])
out("explosion_small", [[L(SF + "explosion%d.ogg" % i, fout=0.25), L(K + "explosion_crunch_000.ogg", dur=0.5, gain=-6, fout=0.25), L(THUMP, dur=0.35, gain=-6, lp=200)] for i in (2, 3, 6)])
out("explosion_large", [[L(K + "explosion_crunch_00%d.ogg" % c, fout=0.5), L("zuujis-cc0/oga11/chunky-explosion/Chunky Explosion.mp3", dur=2.2, gain=-3, fout=1.0),
		L(THUMP_BIG, gain=-2, lp=180, fout=0.4)] for c in (1, 3)])
out("explosion_huge", [[L("zuujis-cc0/oga11/chunky-explosion/Chunky Explosion.mp3", pitch=0.75, fout=1.5), L(K + "explosion_crunch_001.ogg", pitch=0.7, gain=-3, fout=0.6),
		L(C150 + "03_explosions_destruction/Retro Explosion Long 02_s05.wav", start=0.4, gain=-8, lp=2500, fout=1.5), L(THUMP_BIG, pitch=0.7, gain=-1, lp=150, fout=0.6),
		L("zuujis-cc0/oga11/explosion-somewhere-far/explosion_somewhere_far.mp3", at=0.3, gain=-6, fout=1.0)]])
out("reactor_blast", [[L(EL + "deathboom.wav", fout=1.0), L(C150 + "03_explosions_destruction/ElectricExplosion_s01.wav", gain=-3, fout=0.4),
		L("zuujis-cc0/oga11/chunky-explosion/Chunky Explosion.mp3", pitch=0.85, gain=-3, fout=1.2), L(THUMP_BIG, pitch=0.8, gain=-2, lp=160)]])

# ---- warnings and HUD ---------------------------------------------------------------------------
out("alarm_hit_on_you", [[L(BLG + "blg_warning_alarm_02.wav", dur=0.45, fout=0.2), L(MW + "metal_slam_01.ogg", gain=-8)]])
out("incoming_warning", [[L("zuujis-cc0/oga9/alarm-1/" + os.listdir(os.path.join(LIB, "zuujis-cc0/oga9/alarm-1"))[0], dur=0.9, fout=0.2)]] if os.path.isdir(os.path.join(LIB, "zuujis-cc0/oga9/alarm-1")) else [[L(LOOPS + "alarm_02.ogg")]])
out("ui_click", [[L(OC + "UIClick_ScifiTraditionalConfirm_OS_01.ogg", fout=0.05)]])
out("ui_lock", [[L(OC + "UIClick_ScifiHightechConfirm_OS_01.ogg", fout=0.08)]])
out("ui_volley_ready", [[L(OC + "UIClick_ScifiHightechOpen_OS_01.ogg", fout=0.08)]])

# ---- interior -------------------------------------------------------------------------------------
out("door", [[L(OC + "DOORSlid_SlidingDoorOpen_OS_01.ogg", dur=0.9, fout=0.3), L(K + "door_open_00%d.ogg" % i, gain=-8)] for i in (0, 1)])
out("door_close", [[L(OC + "DOORSlid_SlidingDoorClose_OS_01.ogg", start=1.2, dur=0.9, fin=0.05, fout=0.3), L(OC + "DOORMetl_HatchClose_OS_01.ogg", at=0.25, gain=-8)]])
out("hatch", [[L(OC + "DOORMetl_HatchOpen_OS_01.ogg")]])
out("footstep_metal", [[L(OC + "FEETHmn_ShoeMetalWalk_OS_0%d.ogg" % i, fout=0.05)] for i in (2, 3, 4, 5)])
out("fire_loop", [[L("zuujis-cc0/oga11/fire-crackling/fire-1_0.ogg", fin=0.2, fout=0.2), L(OC + "MACHHvac_HVAC_LOOP_01.ogg", start=4.0, dur=3.5, gain=-14, lp=500)]], loop=True)
out("breach_loop", [[L(LOOPS + "noise_01.ogg", start=1.0, dur=5.0, hp=300, fin=0.3, fout=0.3), L(OC + "MACHHvac_HVAC_LOOP_01.ogg", start=6.0, dur=5.0, gain=-8, hp=150, fin=0.3, fout=0.3)]], loop=True)
out("repair_loop", [[L(OC + "TOOLPowr_PowerTool_OS_04.ogg", start=3.0, dur=3.0, gain=-4, lp=4000, fin=0.1, fout=0.1), L(MW + "hammer_01.ogg", at=0.6, gain=-6), L(MW + "hammer_03.ogg", at=1.9, gain=-7)]], loop=True)
out("interior_hum_loop", [[L(OC + "AMBInd_RoomToneMachineRoom_LOOP_01.ogg", start=5.0, dur=12.0, fin=0.5, fout=0.5)]], loop=True)
out("thruster_loop", [[L(K + "thruster_fire_001.ogg", start=1.3, dur=3.4, fin=0.2, fout=0.2), L(K + "space_engine_low_000.ogg", start=0.5, dur=3.4, gain=-6, fin=0.2, fout=0.2)]], loop=True)
out("ambient_space", [[L(K + "space_engine_low_003.ogg", dur=5.0, gain=-3, lp=600, fin=0.5, fout=0.5), L(LOOPS + "ambient_01.ogg", dur=5.0, gain=-6, fin=0.5, fout=0.5)]], loop=True)

# ---- crew hands, supply and builder (v1) -----------------------------------------------------
# FTL/Cosmoteer: tactile, short and dry; a mechanical click on every action, an electric
# rise where energy moves. Layers stay quiet so they sit under combat.
out("pickup", [[L(OC + "CLOTHMvmt_MovementWithGear_OS_0%d.ogg" % i, dur=0.45, fout=0.2), L(OC + "MECHSwtch_SwitchSmallOn_OS_0%d.ogg" % (1 + i % 2), at=0.08, gain=-6)] for i in (1, 2, 3)])
out("put_down", [[L(OC + "METLImpt_MetalObjDrop_OS_0%d.ogg" % i, dur=0.5, pitch=0.85, lp=5000, fout=0.2)] for i in (1, 2, 3)])
out("plug_in", [[L(OC + "MECHLock_DoorLockKey_OS_0%d.ogg" % i, dur=0.6, fout=0.2), L(OC + "UIMisc_Powerup_OS_02.ogg", at=0.18, dur=0.9, gain=-7, fout=0.4)] for i in (1, 2)])
out("charge_loop", [[L(OC + "MACHMisc_MachineHum_LOOP_02.ogg", start=6.0, dur=4.0, pitch=1.35, hp=180, gain=0, fin=0.3, fout=0.3),
                     L(EL + "powerdown.wav", rev=True, dur=1.0, gain=-24, hp=900, at=1.5, fout=0.4)]], loop=True)
out("cell_ready", [[L(OC + "UIAlert_Notification_OS_03.ogg", fout=0.2), L(OC + "MECHSwtch_SwitchSmallOff_OS_01.ogg", gain=-8)]])
out("power_off", [[L(OC + "MACHFan_FanOff_OS_01.ogg", start=0.0, dur=1.6, gain=0, fout=0.8), L(EL + "powerdown.wav", gain=-4, fout=0.5)]])
out("man_station", [[L(OC + "MECHSwtch_SwitchSmallOn_OS_0%d.ogg" % i, fout=0.05), L(OC + "MOTRSrvo_Servo_OS_01.ogg", start=0.2, dur=0.45, gain=-10, fout=0.2)] for i in (1, 2)])
out("extinguish_loop", [[L(LOOPS + "noise_01.ogg", start=2.0, dur=3.0, hp=1800, lp=9000, fin=0.2, fout=0.2), L(OC + "MACHInd_Hydraulic_OS_01.ogg", start=1.0, dur=3.0, gain=-14, hp=400, fin=0.2, fout=0.2)]], loop=True)
out("build_place", [[L(OC + "METLImpt_MetalHitSurface_OS_0%d.ogg" % i, dur=0.35, pitch=1.15, fout=0.15), L(OC + "MECHLock_DoorLockKey_OS_03.ogg", dur=0.3, gain=-8, fout=0.1)] for i in (1, 2, 3, 4)])
out("build_remove", [[L(OC + "WHSH_WhooshSmall_OS_0%d.ogg" % i, dur=0.35, gain=-4, fout=0.15), L(OC + "MECHSwtch_SwitchSmallOff_OS_02.ogg", gain=-4)] for i in (1, 2, 3)])
out("build_invalid", [[L(OC + "UIAlert_ScifiTraditionalError_OS_01.ogg", dur=0.7, fout=0.3)]])
out("ui_hover", [[L(OC + "UIClick_ScifiTraditionalOpen_OS_01.ogg", dur=0.12, pitch=1.2, gain=-10, fout=0.05)]])
out("ui_back", [[L(OC + "UIClick_ScifiTraditionalBack_OS_01.ogg", fout=0.05)]])
