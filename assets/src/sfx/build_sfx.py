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
def L(rel, **kw):
    """One layer, loaded lazily (only sounds being built need their library)."""
    return lambda: _layer(rel, **kw)

def _layer(rel, start=0.0, dur=None, pitch=1.0, gain=0.0, at=0.0, hp=None, lp=None, fin=0.002, fout=0.05, rev=False, env=None, sat=0.0):
    """pitch < 1 = lower and longer (tape style). at = offset in the mix (s). sat = drive (dB) into a soft clip."""
    if rel not in _cache:
        _cache[rel] = load(rel)
    x = _cache[rel]
    a = int(start * SR)
    b = len(x) if dur is None else a + int(dur * SR * pitch)   # dur in output seconds
    y = x[a:b].copy()
    if pitch != 1.0:
        n = int(len(y) / pitch)
        y = signal.resample_poly(y, 1000, int(round(1000 * pitch)))[:max(n, 1)] if len(y) > 0 else y
    if hp:
        y = signal.sosfilt(signal.butter(2, hp, 'hp', fs=SR, output='sos'), y)
    if lp:
        y = signal.sosfilt(signal.butter(2, lp, 'lp', fs=SR, output='sos'), y)
    if sat:
        g = 10 ** (sat / 20.0)
        y = np.tanh(y / (np.abs(y).max() + 1e-9) * g)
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
    layers = [l() if callable(l) else l for l in layers]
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
LIFT = {"hit_hull": 2.0, "hit_shield": 2.0, "part_destroyed": 2.0, "laser_fire_l": 1.5, "cannon_fire_l": 2.0, "cannon_fire_m": 1.0,
        "explosion_large": 1.5, "explosion_huge": 2.0}   # v2: G wants weight and oomph   # dB above the old mix where the old was too timid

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

# ---- v2 sources: real recordings ------------------------------------------------------------
# G (pack 1): "8-bit-y, samey, not distinct". v2 builds every outside sound from real recordings:
# Sonniss #GameAudioGDC bundles (royalty-free, no credit needed; archive.org mirrors) under
# LIB/sonniss/<year>/<pack>/<file>, and CC0 Freesound recordings under LIB/fs/<x>_<id>.mp3.
# Every source is listed in assets/src/sfx/SOURCES.md. Raw library files never go in the repo.
_index = None
def S(key):
    """Unique Sonniss file whose path contains key."""
    global _index
    if _index is None:
        _index = []
        for d, _, fs in os.walk(os.path.join(LIB, "sonniss")):
            _index += [os.path.relpath(os.path.join(d, f), LIB) for f in fs if f.lower().endswith(".wav")]
    hits = sorted(set(p for p in _index if key in p), key=lambda p: (p.split("/", 2)[2], p))
    hits = list({p.split("/", 2)[2]: p for p in hits}.values())
    if len(hits) != 1:
        raise SystemExit("S(%r): %d matches %s" % (key, len(hits), hits[:4]))
    return hits[0]
def F(prefix, fid):
    return "fs/%s_%d.mp3" % (prefix, fid)

# Sub layer: one deep "felt" thump under heavy sounds (laptops lose it; the mids carry identity).
BOOM = lambda k: S("Effective Trailer Booms/Boom %03d" % k)
SUB = lambda k, **kw: L(BOOM(k), lp=kw.pop("lp", 160), **kw)

# ---- lasers: Star Wars-style blasters from real slinky / cable recordings (contact mic) ---------
# Sharp attack, falling pitch, metallic ring. Size = pitch + body.
SL_S = [(F("b", 316976), t) for t in (0.13, 2.38, 4.53)] + [(F("b", 334227), 0.0)]
SL_M = [(F("b", 214990), t) for t in (0.31, 2.17, 4.48)]
SL_L = [(F("b", 376694), 0.21), (F("b", 334224), 0.15), (F("b", 214990), 2.17)]
out("laser_fire_s", [[L(f, start=t, dur=0.30, pitch=1.18, fout=0.12, hp=250),
        L(F("b", 466868), start=0.04, dur=0.06, pitch=1.3, gain=-12, hp=1500, fout=0.04)] for f, t in SL_S])
out("laser_fire_m", [[L(f, start=t, dur=0.45, pitch=0.95, fout=0.2, hp=150),
        L(F("b", 466834), dur=0.35, gain=-7, hp=300, fout=0.2),
        L(S("GS broadside 001"), dur=0.25, gain=-16, lp=250, fout=0.15)] for f, t in SL_M])
out("laser_fire_l", [[L(f, start=t, dur=0.75, pitch=0.7, fout=0.35, hp=80),
        L(F("b", 466868), start=0.03, dur=0.5, pitch=0.75, gain=-5, fout=0.3),
        SUB(36, dur=0.6, gain=-8, fout=0.3)] for f, t in SL_L])
# Ion: an electric crack, not a blaster (stun gun arc + a high slinky flick).
out("ion_fire", [[L(F("e", 264779), dur=0.22, gain=0, hp=200, fout=0.08), L(F("b", 334227), pitch=1.5, gain=-9, fout=0.08),
        L(F("e", 210878), start=s0, dur=0.35, gain=-8, hp=1500, fout=0.2)] for s0 in (0.5, 2.0)])

# ---- cannons: "huge cannonballs" -- real naval guns, howitzers and tank guns ------------------------
# Crack + chest boom + a long rolling tail; nothing tonal, nothing pew.
out("cannon_fire_s", [[L(S("MK44 - 03"), start=t - 0.01, dur=0.9, pitch=0.9, fout=0.5),
        L(S("GS broadside 001"), dur=0.7, pitch=1.25, gain=-7, fout=0.4), SUB(40, dur=0.4, gain=-10, fout=0.2)] for t in (0.29, 2.17)]
    + [[L(F("c", 162455), start=0.04, dur=0.9, pitch=1.1, fout=0.5), SUB(40, dur=0.4, gain=-10, fout=0.2)]])
CRACK = lambda g=-4: L(S("MK44 - 03"), start=0.28, dur=0.18, gain=g, hp=600, fout=0.1)   # the muzzle report: what makes a cannon not an explosion
out("cannon_fire_m", [[L(S("GS broadside 001"), dur=1.6, pitch=0.92, fout=0.8), CRACK(),
        L(S("105 mm,Medium Distant"), dur=1.4, gain=-6, fout=0.7), SUB(36, dur=0.9, gain=-9, fout=0.5)],
    [L(S("tank_artillery_cannon_shot_012"), dur=1.8, fout=0.9), CRACK(), L(S("GS broadside 001"), dur=0.8, gain=-8, fout=0.4), SUB(40, dur=0.9, gain=-9, fout=0.5)],
    [L(S("steampunk_weapon_cannon_shot_013"), dur=1.7, pitch=0.85, fout=0.8), CRACK(), L(S("105 mm,Distant,Right Side,Shot,Explode"), dur=1.2, gain=-5, fout=0.6), SUB(91, dur=0.9, gain=-9, fout=0.5)]])
out("cannon_fire_l", [[L(S("Shot,Pound,Thick"), dur=2.6, pitch=0.85, fout=1.3), L(S("GS broadside 001"), dur=2.4, pitch=0.72, gain=-3, fout=1.2),
        L(S("Tank Battle Cannon Fire"), start=0.03, dur=0.45, gain=-3, fout=0.25), CRACK(-6), SUB(5, dur=1.8, gain=-7, fout=0.9)],
    [L(F("c", 239135), dur=3.0, pitch=0.85, lp=5000, fout=1.5), CRACK(-5), L(S("105 mm,Distant,Right Side,Shot,Explode"), dur=1.5, gain=-4, fout=0.7), SUB(5, dur=1.8, gain=-7, fout=0.9)],
    [L(F("c", 239137), start=0.55, dur=1.8, pitch=0.8, lp=5000, fout=0.9), CRACK(-5), L(S("GS broadside 001"), dur=2.4, pitch=0.75, gain=-4, fout=1.2), SUB(91, dur=1.8, gain=-7, fout=0.9)]])
# Point defence: a dry rapid gun -- thin and short, never a boom.
out("pd_fire", [[L(S("Gun Sound Pack/gun_submachine_auto"), start=t, dur=0.22, pitch=0.85, hp=300, fout=0.1)] for t in (0.0, 0.12, 0.24)])

# ---- missiles: a pneumatic kick, then the motor (real rockets: hobby F engine, fireworks) -----------
out("missile_launch_s", [[L(F("r", 840511), start=t, dur=0.8, pitch=1.3, hp=250, fin=0.01, fout=0.4),
        L(S("Potato Gun Shot Without"), start=k, dur=0.25, pitch=1.25, gain=-5, fout=0.1)] for t, k in ((0.0, 0.0), (0.4, 3.0))])
out("missile_launch_m", [[L(F("r", 840511), dur=1.5, fin=0.005, fout=0.6), L(S("Potato Gun Shot Without"), dur=0.35, gain=-4, fout=0.15),
        SUB(40, dur=0.4, gain=-12, fout=0.2)], [L(F("r", 555063), dur=1.6, pitch=1.1, fout=0.7), L(S("Potato Gun Shot Without"), dur=0.35, gain=-4, fout=0.15)]])
out("missile_launch_l", [[L(F("r", 730041), start=4.2, dur=2.4, pitch=0.82, fout=1.0), L(S("Potato Gun Shot Without"), dur=0.5, pitch=0.8, gain=-2, fout=0.2),
        SUB(36, dur=0.8, gain=-6, fout=0.4)]])
out("missile_ignite", [[L(F("r", 587173), start=0.25, dur=0.9, fin=0.03, fout=0.5, hp=150)]])
out("pod_launch", [[L(S("Potato Gun Shot Without"), dur=0.6, pitch=0.8, fout=0.3), L(S("heavy_metal_impact_metal_plate_medium"), dur=0.5, gain=-8, fout=0.3), L(F("r", 840511), at=0.25, dur=1.4, pitch=0.9, gain=-2, fout=0.6)]])

# ---- hits: hull = metal (clang, crunch, rattle); shield = electric (arc crack + soft whump) ------------
HULL = [S("heavy_metal_impact_metal_plate_medium"), F("m", 321482), F("m", 344592), S("metal impact with rust debris 20"), S("Hit Impact Metal Scrap Debris_UC 06")]
out("hit_hull", [[L(h, dur=0.7, fout=0.35), L(S("explosion_large_no_tail_03"), dur=0.5, pitch=1.2, gain=-7, fout=0.25),
        L(F("m", 587443), start=r, dur=0.6, gain=-14, hp=800, at=0.05, fout=0.3)] for h, r in zip(HULL, (0.03, 2.45, 4.59, 7.98, 10.82))])
out("part_destroyed", [[L(S("rusty metal impact with collapse 08"), dur=1.6, fout=0.7), L(S("explosion_large_no_tail_03"), dur=0.8, gain=-3, fout=0.4),
        L(S("metal_debris_055"), at=0.1, dur=1.4, gain=-8, fout=0.6), SUB(40, dur=0.7, gain=-6, fout=0.3)],
    [L(S("Car Explosion With Metal Breaking"), dur=1.8, fout=0.8), L(S("Metal Impact Smash Move 07"), start=0.83, dur=1.0, gain=-6, fout=0.4), SUB(36, dur=0.7, gain=-6, fout=0.3)]])
out("hit_shield", [[L(F("e", 264779), dur=0.2, gain=-3, hp=400, fout=0.08), L(F("e", 210878), start=s0, dur=0.45, gain=-6, hp=900, fout=0.3),
        L(S("Impact 045"), dur=0.45, gain=-4, lp=500, fout=0.3)] for s0 in (0.3, 1.6, 3.2)])
out("shield_down", [[L(F("e", 415962), start=1.55, dur=1.4, fout=0.7), L(S("Weapon Power Down 04"), dur=1.4, gain=-4, fout=0.6),
        L(S("Impact 021"), dur=1.0, gain=-3, lp=400, fout=0.5)]])
out("shot_intercept", [[L(S("Bullet Impact 22"), dur=0.4, fout=0.15), L(S("short_bright_004"), dur=0.5, pitch=1.3, gain=-7, fout=0.3)]])

# ---- explosions: real blasts + a sub thump + metal debris tail; scale with size ------------------------
out("explosion_small", [[L(S("explosion_large_no_tail_03"), dur=1.0, fout=0.4), L(F("m", 587443), start=r, dur=0.8, gain=-7, at=0.12, hp=500, fout=0.4), L(F("r", 730041), start=5.0, dur=0.9, gain=-13, hp=1200, at=0.1, fout=0.4), SUB(40, dur=0.6, gain=-8, fout=0.3)] for r in (2.45, 7.98)]
    + [[L(S("explosion_mortar_002"), dur=1.4, fout=0.6), L(S("metal_debris_097"), at=0.15, dur=1.0, gain=-8, fout=0.5), L(F("r", 730041), start=5.4, dur=0.9, gain=-13, hp=1200, at=0.1, fout=0.4), SUB(36, dur=0.6, gain=-8, fout=0.3)],
       [L(S("Medium Realistic Explosion 15"), dur=1.6, fout=0.7), L(S("metal_debris_097"), at=0.2, dur=1.0, gain=-8, fout=0.5)]])
out("explosion_large", [[L(S("explosion_outdoors_large_005"), dur=3.0, fout=1.4, sat=4), L(S("metal_debris_055"), at=0.3, dur=2.2, gain=-9, fout=1.0), SUB(5, dur=2.0, gain=-3, fout=1.0)],
    [L(S("explosion_large_08"), dur=3.2, fout=1.4, sat=4), L(S("explosion_urban_004"), dur=2.0, gain=-5, fout=1.0), L(S("metal_debris_097"), at=0.4, dur=2.0, gain=-10, fout=1.0), SUB(91, dur=2.0, gain=-3, fout=1.0)],
    [L(F("x", 165808), start=0.0, dur=3.5, gain=0, fout=1.5, lp=9000), L(S("Guns, Bullets and Explosions/explosion_large_07"), dur=2.0, gain=-4, fout=0.8), SUB(5, dur=2.0, gain=-3, fout=1.0)]])
# Ship death: the biggest sound in the game. Blast, collapse, a sub-bass punch, the hull groaning apart, debris.
out("explosion_huge", [[L(S("BigExplosion02"), dur=7.0, fout=3.0, sat=2), L(S("Nuclear Explosion 07"), dur=6.0, gain=-5, fout=3.0),
        L(S("Impact_Boom_Distorted_02"), dur=2.5, gain=-2, fout=1.2), SUB(5, dur=3.5, gain=0, lp=120, fout=1.5),
        L(S("heavy sheet metal low groan 13"), at=0.9, start=2.6, dur=4.0, gain=-8, fin=0.4, fout=2.0),
        L(S("metal_debris_055"), at=1.2, dur=3.0, gain=-10, fout=1.5), L(S("Car Explosion With Metal Breaking"), at=0.05, dur=2.5, gain=-7, fout=1.2)]])
out("reactor_blast", [[L(S("DeepExplosion02"), dur=4.0, fout=2.0, sat=4), L(F("e", 415962), start=1.55, dur=1.6, gain=-4, fout=0.8),
        L(S("Heavy Magical Explosion_SI 03"), dur=2.5, gain=-4, fout=1.2), SUB(91, dur=2.5, gain=-2, fout=1.2)]])

# ---- your own ship is hit: a felt hull thud (no siren). Flat, close, dry. ------------------------------
out("alarm_hit_on_you", [[L(S("heavy_metal_impact_large_tank_01"), dur=0.9, fout=0.45), L(S("Impact 059"), dur=0.7, gain=-4, lp=300, fout=0.35)],
    [L(S("heavy_metal_impact_steel_barrel_01"), dur=0.9, fout=0.45), L(S("Impact 038"), dur=0.7, gain=-4, lp=300, fout=0.35)],
    [L(S("cinematic_metal_impact_069"), dur=0.9, fout=0.45, lp=4000), L(S("Impact 059"), dur=0.7, gain=-4, lp=300, fout=0.35)]])
# Inside the ship: a blast outside comes through the hull as a deep thud and rattling fittings.
out("inside_rumble", [[L(S(b), dur=2.2, lp=700, fout=1.0), L(S("dry hard sheet metal movement 05"), start=r, dur=1.4, gain=-9, hp=300, at=0.08, fout=0.7),
        SUB(k, dur=1.6, gain=-2, fout=0.8)] for b, r, k in (("Distant Blast 26", 0.5, 5), ("Distant Blast 38", 3.0, 91), ("Distant Blast 17", 5.5, 40))])
out("incoming_warning", [[L(S("cockpit_alarm_006"), dur=0.9, fout=0.2)]])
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
# v2: a real rocket motor's burn (firework fizz, lowered) over a deep ship rumble.
out("thruster_loop", [[L(F("r", 587173), start=0.5, dur=3.0, pitch=0.55, lp=3500, fin=0.3, fout=0.3), L(S("amb_SpaceShip_rumble_low_pulse"), start=4.0, dur=5.4, gain=-4, lp=900, fin=0.3, fout=0.3)]], loop=True)
out("ambient_space", [[L(S("Space_Ambiences_07"), start=20.0, dur=12.0, lp=2500, fin=0.6, fout=0.6), L(S("amb_SpaceShip_rumble_low_pulse"), start=10.0, dur=12.0, gain=-8, lp=500, fin=0.6, fout=0.6)]], loop=True)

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
