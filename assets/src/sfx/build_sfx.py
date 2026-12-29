# Builds Light Chasers' sound effects from licensed library recordings.
# usage: build.py LIBROOT OUTDIR [name ...]
# Every sound = layers of library files: trimmed, pitched (resample), filtered,
# faded, mixed, peak-normalised. Variants -> name.wav, name~2.wav, ...
import sys, os, subprocess, json, numpy as np
from scipy import signal
SR = 44100
LIB = sys.argv[1]; OUT = sys.argv[2]; ONLY = set(sys.argv[3:])

def load(rel):
    # "file.mp3#L" = its left channel alone, for a recording whose two sides cancel each other out in mono
    one = rel.endswith("#L")
    p = os.path.join(LIB, rel.removesuffix("#L"))
    r = subprocess.run(["ffmpeg", "-v", "quiet", "-i", p] + (["-af", "pan=mono|c0=c0"] if one else ["-ac", "1"]) + ["-ar", str(SR), "-f", "f32le", "-"], capture_output=True)
    x = np.frombuffer(r.stdout, dtype=np.float32).astype(np.float64)
    if len(x) == 0:
        raise SystemExit("empty: " + rel)
    return x

_cache = {}
def L(rel, **kw):
    """One layer, loaded lazily (only sounds being built need their library)."""
    return lambda: _layer(rel, **kw)

def _layer(rel, start=0.0, dur=None, pitch=1.0, gain=0.0, at=0.0, hp=None, lp=None, fin=0.002, fout=0.05, rev=False, env=None, sat=0.0, snap=False, notch=(), glide=None):
    """pitch < 1 = lower and longer (tape style). at = offset in the mix (s). sat = drive (dB) into a soft clip.
    glide = (from, to): the pitch climbs evenly over dur, like a tape run up by hand (instead of pitch)."""
    if rel not in _cache:
        _cache[rel] = load(rel)
    x = _cache[rel]
    a = int(start * SR)
    b = len(x) if dur is None else a + int(dur * SR * pitch)   # dur in output seconds
    y = x[a:b].copy()
    if glide:
        n = int(dur * SR)
        rate = glide[0] * (glide[1] / glide[0]) ** (np.arange(n) / n)
        at_ = a + np.cumsum(rate) - rate[0]
        z = x[a:int(at_[-1]) + 8]
        if max(glide) > 1.0:
            z = signal.sosfiltfilt(signal.butter(8, SR * 0.45 / max(glide), 'lp', fs=SR, output='sos'), z)
        from scipy.interpolate import CubicSpline
        y = CubicSpline(np.arange(len(z)), z)(at_ - a)
    if pitch != 1.0:
        n = int(len(y) / pitch)
        y = signal.resample_poly(y, 1000, int(round(1000 * pitch)))[:max(n, 1)] if len(y) > 0 else y
    if hp:
        y = signal.sosfilt(signal.butter(2, hp, 'hp', fs=SR, output='sos'), y)
    if lp:
        y = signal.sosfilt(signal.butter(2, lp, 'lp', fs=SR, output='sos'), y)
    for fq in notch:   # take out a held pitch (vision: no ringing/singing metal)
        b_, a_ = signal.iirnotch(fq, 6.0, fs=SR)
        y = signal.filtfilt(b_, a_, y)
    if snap and len(y) > 0:   # transient first: start 4 ms before the loudest moment of the first 0.8 s
        w = int(0.004 * SR)
        k = int(np.argmax(np.abs(y[:int(0.8 * SR)])))
        y = y[max(0, k - w):]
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

def laptop(m, sub_cut=0.55, presence=0.6):
    """v3 (vision review): identity must live in the mids, laptops have no bass.
    Pull the band under ~180 Hz down (sub_cut 0.55 ~ -7 dB) and lift 900 Hz-4 kHz."""
    lo = signal.sosfiltfilt(signal.butter(2, 180, 'lp', fs=SR, output='sos'), m)
    mid = signal.sosfiltfilt(signal.butter(2, [900, 4000], 'bp', fs=SR, output='sos'), m)
    return m - sub_cut * lo + presence * mid

def limit(m, ceiling, release=0.08):
    """Peak limiter: 2 ms look-ahead hold, smooth release. Brings a quiet take up without clipping its transient."""
    h = int(0.002 * SR)
    env = np.abs(m)
    from scipy.ndimage import maximum_filter1d
    env = maximum_filter1d(env, size=2 * h + 1)
    g = np.minimum(1.0, ceiling / (env + 1e-9))
    a = np.exp(-1.0 / (release * SR))
    out = np.empty_like(g); cur = 1.0
    for k in range(len(g)):   # instant attack (look-ahead covers it), slow release
        cur = g[k] if g[k] < cur else a * cur + (1 - a) * g[k]
        out[k] = cur
    return m * out

def out(name, variants, loop=False, peak=-1.0, tilt=None):
    if ONLY and name not in ONLY:
        return
    takes = []
    for i, v in enumerate(variants):
        m = mix(v, peak)
        if tilt:
            m = laptop(m, *tilt) if isinstance(tilt, tuple) else laptop(m)
            m = m / (np.abs(m).max() + 1e-9) * 10 ** (peak / 20)
        if loop:
            m = loopify(m)
        if name in TARGET:   # same loudness as the mix was tuned for (game balance stays)
            g = 10 ** ((TARGET[name] + LIFT.get(name, 0.0) - loud(m)) / 20)
            m = m * min(g, 10 ** (peak / 20) / (np.abs(m).max() + 1e-9))
        takes.append(m)
    # Takes within ~2 dB of each other (vision 2026-12-16: the same gun must not sound like two guns; variation is
    # character and onset, not level). Loud takes come down to the median + 0.75 dB; quiet ones go up to median - 0.75 dB
    # through the peak limiter (they were held back by the peak cap, not by the recipe).
    if len(takes) > 1:
        lv = [loud(m) for m in takes]
        med = float(np.median(lv))
        cap = 10 ** (peak / 20)
        for i, m in enumerate(takes):
            if lv[i] > med + 0.75:
                takes[i] = m * 10 ** ((med + 0.75 - lv[i]) / 20)
            elif lv[i] < med - 0.75:
                want = med - 0.75 - lv[i]
                for _ in range(4):   # the limiter eats a little of the gain: aim again
                    t = limit(m * 10 ** (want / 20), cap)
                    short = med - 0.75 - loud(t)
                    if short <= 0.2:
                        break
                    want += short
                takes[i] = t
    for i, m in enumerate(takes):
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
out("laser_fire_s", [[L(f, start=t, dur=0.30, pitch=1.18, fout=0.12, hp=700, snap=True), L(F("b", 466868), start=0.035, dur=0.03, gain=-6, hp=2500, fout=0.02)] for f, t in SL_S])
out("laser_fire_m", [[L(f, start=t, dur=0.42, pitch=1.0, fout=0.2, hp=600, snap=True), L(F("b", 466868), start=0.035, dur=0.03, gain=-3, hp=2500, fout=0.02),
        L(F("b", 466834), dur=0.3, gain=-8, hp=1200, fout=0.15)] for f, t in SL_M], tilt=(0.0, 0.5))
out("laser_fire_l", [[L(f, start=t, dur=0.65, pitch=0.85, fout=0.3, hp=380 if f == SL_L[0][0] else 750, snap=True), L(F("b", 466868), start=0.035, dur=0.03, gain=-1, hp=2500, fout=0.02),
        L(F("b", 466868), start=0.03, dur=0.45, pitch=0.85, gain=-5, hp=500, fout=0.25),
        SUB(36, dur=0.4, gain=-15, fout=0.2)] for f, t in SL_L], tilt=(0.3, 0.6))
out("ion_fire", [[L(F("e", 264779), dur=0.22, gain=0, hp=200, fout=0.08), L(F("b", 334227), pitch=1.5, gain=-9, fout=0.08),
        L(F("e", 210878), start=s0, dur=0.35, gain=-8, hp=1500, fout=0.2)] for s0 in (0.5, 2.0)])

# ---- cannons: "huge cannonballs" -- real naval guns, howitzers and tank guns ------------------------
# Crack + chest boom + a long rolling tail; nothing tonal, nothing pew.
CRACK = lambda g=0: L(S("MK44 - 03"), start=0.28, dur=0.14, gain=g, hp=1500, fout=0.08, snap=True)   # the muzzle report: what makes a cannon not an explosion
out("cannon_fire_s", [[CRACK(0), L(S("MK44 - 03"), start=t - 0.01, dur=0.7, pitch=0.9, fout=0.35, snap=True),
        L(S("GS broadside 001"), dur=0.5, pitch=1.25, gain=-9, fout=0.3, snap=True)] for t in (0.29, 2.17)]
    + [[CRACK(0), L(F("c", 162455), start=0.04, dur=0.7, pitch=1.1, fout=0.35, snap=True)]], tilt=(0.6, 0.8))
out("cannon_fire_m", [[CRACK(-1), L(S("GS broadside 001"), dur=1.3, pitch=0.92, fout=0.6, snap=True), L(S("105 mm,Medium Distant"), dur=1.1, gain=-6, fout=0.5, snap=True)],
    [CRACK(-1), L(S("tank_artillery_cannon_shot_012"), dur=1.3, fout=0.6, snap=True), L(S("GS broadside 001"), dur=0.8, gain=-8, fout=0.4, snap=True)],
    [CRACK(-1), L(S("steampunk_weapon_cannon_shot_013"), dur=1.3, pitch=0.85, fout=0.6, snap=True), L(S("105 mm,Distant,Right Side,Shot,Explode"), dur=1.0, gain=-5, fout=0.5, snap=True)]], tilt=(0.55, 0.8))
out("cannon_fire_l", [[CRACK(-2), L(S("Shot,Pound,Thick"), dur=2.0, pitch=0.85, fout=1.0, snap=True), L(S("GS broadside 001"), dur=1.8, pitch=0.72, gain=-3, fout=0.9, snap=True),
        L(S("Tank Battle Cannon Fire"), start=0.03, dur=0.45, gain=-3, fout=0.25, snap=True), SUB(5, dur=1.2, gain=-12, fout=0.6)],
    [CRACK(-2), L(F("c", 239135), dur=2.2, pitch=0.85, lp=5000, fout=1.1, snap=True), L(S("105 mm,Distant,Right Side,Shot,Explode"), dur=1.4, gain=-4, fout=0.7, snap=True), SUB(5, dur=1.2, gain=-12, fout=0.6)],
    [CRACK(-2), L(F("c", 239137), start=0.55, dur=1.8, pitch=0.8, lp=5000, fout=0.9, snap=True), L(S("GS broadside 001"), dur=1.8, pitch=0.75, gain=-4, fout=0.9, snap=True), SUB(91, dur=1.2, gain=-12, fout=0.6)]], tilt=(0.55, 0.7))
# (specs/sound-silent-plan.md, passed by vision 24 Dec) Point defence: a small, very fast gun, dry, three or four rounds each time it fires
# (every 0.25 to 0.35 s), so it runs together into one tear. A drone's: two rounds of a smaller one.
PPSH = S("PPSh41, Firing, t1, Burst, Long")
out("pd_fire", [[L(PPSH, start=t, dur=0.27, pitch=0.95, hp=300, sat=14, fout=0.09, snap=True)] for t in (0.13, 0.34, 0.62, 0.86)], tilt=(0.6, 0.7))
out("pd_drone", [[L(PPSH, start=t, dur=0.16, pitch=1.3, hp=500, sat=12, fout=0.07, snap=True)] for t in (0.2, 0.48, 0.75)], tilt=(0.5, 0.7))

# ---- missiles: a pneumatic kick, then the motor (real rockets: hobby F engine, fireworks) -----------
out("missile_launch_s", [[L(F("r", 840511), start=t, dur=0.8, pitch=1.3, hp=250, fin=0.01, fout=0.4),
        L(S("Potato Gun Shot Without"), start=k, dur=0.25, pitch=1.25, gain=0, fout=0.1, snap=True)] for t, k in ((0.0, 0.0), (0.4, 3.0))]
    # (24 Dec: a rocket ship played the same take 22 times in two minutes)
    + [[L(rel, start=t, dur=0.8, pitch=p, hp=250, fin=0.01, fout=0.4), L(S("Potato Gun Shot Without"), start=k, dur=0.25, pitch=1.25, fout=0.1, snap=True)]
        for rel, t, p, k in ((F("r", 555063), 0.05, 1.5, 6.0), (S("Fireworks_Launch_Close_01-03"), 0.15, 1.3, 9.0))])
out("missile_launch_m", [[L(S("Potato Gun Shot Without"), dur=0.35, gain=-1, fout=0.15, snap=True), L(F("r", 840511), dur=1.5, fin=0.005, fout=0.6)],
    [L(S("Potato Gun Shot Without"), dur=0.35, gain=-1, fout=0.15, snap=True), L(F("r", 555063), dur=1.6, pitch=1.1, hp=250, fout=0.7)]]
    + [[L(S("Potato Gun Shot Without"), start=k, dur=0.35, gain=-1, fout=0.15, snap=True), L(rel, start=t, dur=1.5, pitch=p, hp=200, fin=0.005, fout=0.6)]
        for rel, t, p, k in ((F("r", 730041), 4.35, 1.1, 3.0), (S("Fireworks_Launch_Close_01-03"), 0.15, 1.0, 6.0), (F("r", 840511), 0.45, 0.88, 9.0))])
out("missile_launch_l", [[L(F("r", 730041), start=4.2, dur=2.4, pitch=0.82, fout=1.0), L(S("Potato Gun Shot Without"), dur=0.5, pitch=0.8, gain=-2, fout=0.2),
        SUB(36, dur=0.8, gain=-6, fout=0.4)],
    [L(F("r", 555063), dur=2.2, pitch=0.78, hp=170, fout=1.0), L(S("Potato Gun Shot Without"), start=3.0, dur=0.5, pitch=0.8, gain=-2, fout=0.2), SUB(36, dur=0.8, gain=-6, fout=0.4)]])
out("missile_ignite", [[L(F("r", 587173), start=t, dur=0.9, pitch=p, fin=0.03, fout=0.5, hp=150)] for t, p in ((0.25, 1.0), (0.4, 1.14), (0.9, 0.9), (0.15, 0.85))])
# (pod_launch: see Boarding at the end)

# ---- hits: hull = metal (clang, crunch, rattle); shield = electric (arc crack + soft whump) ------------
HULL = [S("heavy_metal_impact_metal_plate_medium"), F("m", 321482), F("m", 344592), S("metal impact with rust debris 20"), S("Hit Impact Metal Scrap Debris_UC 06")]
out("hit_hull", [[L(h, dur=d, hp=180, fout=d / 2), L(S("explosion_large_no_tail_03"), dur=0.3, pitch=1.2, gain=-7, hp=130, fout=0.2),
        L(F("m", 587443), start=r, dur=0.5, gain=-14, hp=800, at=0.05, fout=0.3)] for h, r, d in zip(HULL, (0.03, 2.45, 4.59, 7.98, 10.82), (0.3, 0.7, 0.3, 0.26, 0.7))], tilt=(0.55, 0.5))
# What hit you, by ear (vision 2026-12-23): hit_hull above is the cannon shell's. A laser is a drop on a hot plate and
# its sizzle, no body; a missile a real small blast; the heavy missile one deep blast with a tail.
TINK = (15.54, 16.14, 16.51, 29.24, 57.01)
out("hit_laser", [[L(F("h", 523110), start=t, dur=0.05, pitch=0.6, hp=1200, fout=0.03, snap=True), L(F("h", 436470), start=z, at=0.075, dur=0.4, pitch=1.0, gain=4, hp=1500, fin=0.004, fout=0.25, env=[(0, 1.0), (0.12, 0.6), (0.4, 0.1)])]
    for t, z in zip(TINK, (0.12, 0.3, 0.5, 0.7, 0.9))], peak=-2.0)
out("hit_missile", [[L(F("x", 560510), start=b, dur=1.1, pitch=p, hp=130, fout=0.5, env=[(0, 0.03), (0.035, 0.12), (0.075, 1.0), (1.1, 0.8)]), L(S("metal_debris_097"), at=0.16, dur=0.9, gain=-6, hp=400, fout=0.4)]
    for b, p in ((0.0, 1.15), (3.0, 1.2), (8.0, 1.15), (3.0, 1.05))], tilt=(0.5, 0.7))
out("hit_heavy", [[L(F("h", 523110), start=t, dur=0.05, pitch=0.35, gain=-2, hp=500, fout=0.03, snap=True), L(F("h", 244394), at=0.1, dur=1.2, pitch=p, gain=3, hp=110, fout=0.5, snap=True, sat=3), L(S("FarExplosion03"), dur=2.8, pitch=1.5, gain=-3, hp=130, at=0.11, fout=1.2), L(S("Explosion 8"), start=0.1, dur=2.4, gain=-2, hp=200, at=0.13, fout=1.2), L(S("metal_debris_055"), at=0.35, dur=1.8, gain=-6, fout=0.8)]
    for p, t in ((0.9, 15.54), (0.82, 29.24))], tilt=(0.6, 0.5))
out("part_destroyed", [[L(S("Metal Impact Smash Move 07"), start=0.83, dur=1.2, fout=0.5, snap=True), L(S("rusty metal impact with collapse 08"), dur=1.5, gain=-2, hp=250, fout=0.7, snap=True),
        L(S("metal_debris_097"), at=0.08, dur=1.2, gain=-5, fout=0.6), L(S("explosion_large_no_tail_03"), dur=0.6, gain=-9, fout=0.3, snap=True)],
    [L(S("Metal Impact Smash Move 07"), start=0.85, dur=1.2, fout=0.5, snap=True), L(S("Car Explosion With Metal Breaking"), dur=1.6, gain=-2, hp=200, fout=0.7, snap=True), L(S("metal_debris_055"), at=0.1, dur=1.2, gain=-6, fout=0.6)]], tilt=(0.5, 0.6))
out("hit_shield", [[L(F("e", 264779), dur=0.2, gain=-3, hp=400, fout=0.08), L(F("e", 210878), start=s0, dur=0.45, gain=-6, hp=900, fout=0.3),
        L(S("Impact 045"), dur=0.45, gain=-4, lp=500, fout=0.3)] for s0 in (0.3, 1.6, 3.2)])
out("shield_down", [[L(F("e", 415962), start=1.55, dur=1.3, hp=300, fout=0.6, snap=True, env=[(0, 1.0), (0.25, 0.55), (1.3, 0.25)]), L(F("e", 210878), start=0.3, dur=0.5, gain=0, hp=1000, fout=0.3, snap=True),
        L(S("Weapon Power Down 04"), dur=1.4, gain=-6, hp=200, fout=0.6, env=[(0, 1.0), (1.4, 0.3)]), L(S("Impact 021"), dur=0.8, gain=-12, lp=400, fout=0.4, snap=True)]], tilt=(0.5, 0.5))
out("shot_intercept", [[L(S("Bullet Impact 22"), dur=0.4, pitch=p, fout=0.15), L(S("short_bright_004"), dur=0.5, pitch=q, gain=-7, fout=0.3)] for p, q in ((1.0, 1.3), (1.06, 1.45), (1.12, 1.15), (1.18, 1.05))])

# ---- explosions: real blasts + a sub thump + metal debris tail; scale with size ------------------------
out("explosion_small", [[L(S("explosion_large_no_tail_03"), dur=0.9, fout=0.4, snap=True), L(F("m", 587443), start=r, dur=0.8, gain=-5, at=0.03, hp=500, fout=0.4),
        L(F("r", 730041), start=5.0, dur=0.9, gain=-11, hp=1200, at=0.1, fout=0.4)] for r in (2.45, 7.98)]
    + [[L(S("explosion_mortar_002"), dur=1.2, fout=0.5, snap=True), L(S("metal_debris_097"), at=0.05, dur=1.0, gain=-5, fout=0.5), L(F("r", 730041), start=5.4, dur=0.9, gain=-11, hp=1200, at=0.1, fout=0.4)],
       [L(S("Medium Realistic Explosion 15"), dur=1.4, fout=0.6, snap=True), L(S("metal_debris_097"), at=0.05, dur=1.0, gain=-5, fout=0.5)]], tilt=(0.55, 0.8))
out("explosion_large", [[L(S("explosion_outdoors_large_005"), dur=2.6, fout=1.2, sat=4, snap=True), L(S("metal_debris_055"), at=0.15, dur=2.0, gain=-5, fout=0.9), L(S("explosion_large_no_tail_03"), dur=0.5, gain=-4, hp=300, lp=1500, fout=0.2, snap=True), SUB(5, dur=1.5, gain=-4, fout=0.8)],
    [L(S("explosion_large_08"), dur=2.8, fout=1.2, sat=4, snap=True), L(S("explosion_urban_004"), dur=1.8, gain=-5, fout=0.9, snap=True), L(S("metal_debris_097"), at=0.1, dur=1.8, gain=-5, fout=0.9), SUB(91, dur=1.5, gain=-4, fout=0.8)],
    [L(F("x", 165808), dur=1.5, lp=5000, fout=0.7, snap=True, env=[(0, 1.0), (0.4, 0.55), (1.2, 0.3), (3.0, 0.2)]), L(S("Guns, Bullets and Explosions/explosion_large_07"), dur=1.8, gain=-4, fout=0.8, snap=True), L(S("metal_debris_055"), at=0.15, dur=1.8, gain=-6, fout=0.8), SUB(5, dur=1.5, gain=-4, fout=0.8)]], tilt=(0.25, 0.7))
out("explosion_huge", [[L(S("BigExplosion02"), dur=6.5, gain=-2, fout=3.0, sat=2, snap=True, env=[(0, 1.0), (0.5, 0.75), (2.0, 0.5), (6.5, 0.35)]), L(S("Nuclear Explosion 07"), dur=5.5, gain=-6, fout=2.5, snap=True, env=[(0, 1.0), (1.0, 0.6), (5.5, 0.3)]),
        L(S("Car Explosion With Metal Breaking"), dur=2.5, gain=-2, hp=250, fout=1.2, snap=True), L(S("Impact_Boom_Distorted_02"), dur=2.0, gain=-5, fout=1.0, snap=True),
        L(S("heavy sheet metal low groan 13"), at=0.9, start=2.6, dur=4.0, gain=-5, hp=150, fin=0.4, fout=2.0),
        L(S("metal_debris_055"), at=0.6, dur=3.0, gain=-4, fout=1.5), L(S("metal_debris_097"), at=1.6, dur=2.0, gain=-7, fout=1.0), SUB(5, dur=2.5, gain=-4, lp=120, fout=1.2),
        L(S("explosion_large_no_tail_03"), dur=0.5, gain=0, hp=300, fout=0.25, snap=True), L(S("MK44 - 03"), start=0.28, dur=0.14, gain=-2, hp=1200, fout=0.08, snap=True)]], tilt=(0.35, 0.7))
# ---- your own ship is hit: a felt hull thud (no siren). Flat, close, dry. ------------------------------
out("alarm_hit_on_you", [[L(S(h), dur=0.8, fout=0.4, snap=True), L(S("heavy_metal_impact_metal_plate_medium"), dur=0.5, gain=-5, hp=300, lp=1500, fout=0.25, snap=True),
        L(S(i), dur=0.6, gain=-8, lp=300, fout=0.3, snap=True)] for h, i in (("heavy_metal_impact_large_tank_01", "Impact 059"), ("heavy_metal_impact_steel_barrel_01", "Impact 038"), ("cinematic_metal_impact_069", "Impact 059"))], tilt=(0.45, 0.5))
out("inside_rumble", [[L(S(b), dur=2.0, lp=900, fout=0.9, snap=True), L(S("dry hard sheet metal movement 05"), start=r, dur=1.3, gain=-5, hp=300, at=0.03, fout=0.6),
        SUB(k, dur=1.2, gain=-6, fout=0.6)] for b, r, k in (("Distant Blast 26", 0.5, 5), ("Distant Blast 38", 3.0, 91), ("Distant Blast 17", 5.5, 40))], tilt=(0.3, 0.3))
# State alerts (vision: short, low, once per change, each its own sound; never a looping siren).
# Real aircraft warnings: fire-detection bell, landing-gear horn, stall-warning clacker.
# v4 (G: "badeeeedbah" annoying; vision): one short stroke each, lower and softer; low_energy = one dull thunk + a brief dimming hum.
out("alert_fire", [[L(S("Plate_Impact_Hard_02"), dur=0.14, gain=0, hp=900, fout=0.06, snap=True), L(S("Fireworks_Multi_Close_01-04-Crackle"), start=1.80, at=0.04, dur=0.5, gain=-5, hp=1500, fin=0.02, fout=0.25)]], tilt=(0.5, 0.5))   # v4.1: a dry clack + a crackle of fire (vision: the bell read as a beep)
out("alert_breach", [[L(S("Landing Gear Warning"), start=0.22, dur=0.5, pitch=0.7, fin=0.005, fout=0.18, lp=3000), L(S("Steam Blast,Tube or Pipe"), start=1.5, dur=0.55, gain=-2, hp=1500, fin=0.02, fout=0.3)]], tilt=(0.5, 0.6))   # + air rushing out
out("alert_reactor", [[L(S("heavy_metal_impact_steel_barrel_01"), dur=0.3, hp=240, lp=2500, fout=0.15, snap=True), L(S("Mechanical Stall Warning Short 01"), start=0.22, at=0.02, dur=0.45, pitch=0.85, gain=-3, fin=0.003, fout=0.2, lp=3500, env=[(0, 1.0), (0.45, 0.35)])]])   # v4.1: hit first, then the clacker
out("low_energy", [[L(S("Impact 038"), dur=0.45, lp=1400, fout=0.25, snap=True), L(S("Weapon Power Down 04"), start=0.4, dur=0.6, pitch=0.8, gain=-9, hp=250, lp=1600, fin=0.03, fout=0.35)]], tilt=(0.6, 0.6))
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
# (its first version was nearly all under 200 Hz: a laptop lost it, and a dark ship boomed) a relay drops, the fans run down
out("power_off", [[L(S("Levers_Sliders_233"), start=2.18, dur=0.15, pitch=0.7, hp=300, gain=-5, fout=0.08, snap=True), L(F("st", 520722), start=7.0, at=0.03, dur=1.5, pitch=1.15, hp=200, fin=0.02, fout=1.0, notch=(272.0, 1488.0))]], tilt=(0.6, 0.4), peak=-5.0)
out("man_station", [[L(OC + "MECHSwtch_SwitchSmallOn_OS_0%d.ogg" % i, fout=0.05), L(OC + "MOTRSrvo_Servo_OS_01.ogg", start=0.2, dur=0.45, gain=-10, fout=0.2)] for i in (1, 2)])
out("extinguish_loop", [[L(LOOPS + "noise_01.ogg", start=2.0, dur=3.0, hp=1800, lp=9000, fin=0.2, fout=0.2), L(OC + "MACHInd_Hydraulic_OS_01.ogg", start=1.0, dur=3.0, gain=-14, hp=400, fin=0.2, fout=0.2)]], loop=True)
out("build_place", [[L(OC + "METLImpt_MetalHitSurface_OS_0%d.ogg" % i, dur=0.35, pitch=1.15, fout=0.15), L(OC + "MECHLock_DoorLockKey_OS_03.ogg", dur=0.3, gain=-8, fout=0.1)] for i in (1, 2, 3, 4)])
out("build_remove", [[L(OC + "WHSH_WhooshSmall_OS_0%d.ogg" % i, dur=0.35, gain=-4, fout=0.15), L(OC + "MECHSwtch_SwitchSmallOff_OS_02.ogg", gain=-4)] for i in (1, 2, 3)])
out("build_invalid", [[L(OC + "UIAlert_ScifiTraditionalError_OS_01.ogg", dur=0.7, fout=0.3)]])
out("ui_hover", [[L(OC + "UIClick_ScifiTraditionalOpen_OS_01.ogg", dur=0.12, pitch=1.2, gain=-10, fout=0.05)]])
out("ui_back", [[L(OC + "UIClick_ScifiTraditionalBack_OS_01.ogg", fout=0.05)]])

# ==== v4 (G pack 2): every part family breaks with its own sound, several takes each ===================
# FTL-like: short, dry, gritty. Core = what the part is made of, then a small blast, then a short tail.
# Families come from Defs.family (Sfx.part_break maps them). Takes differ in source, not only pitch.
SMALL_BLAST = [S("explosion_large_no_tail_03"), F("x", 207322), S("Medium Realistic Explosion 15"), S("Bluezone_BC0244_explosion_009_01"), S("explosion_mortar_002")]
RATTLE = [(S("Crush Rattle Metal Scrap Debris_UC 04"), 0.58), (S("metal_debris_097"), 0.0), (S("Drop Fall Metal Rattle Scrap Debris_UC 10"), 0.0),
          (S("METLCrsh_Drop Fall Metal Rattle"), 0.0), (S("Bouncing Metal Rattle Scrap Debris_UC 06"), 0.0)]
def fam(cores, blast_gain=-6, rattle_gain=-8, extra=None, dur=1.1):
    vs = []
    for i, core in enumerate(cores):
        r, rs = RATTLE[(i * 2 + 1) % len(RATTLE)]
        v = core + [L(SMALL_BLAST[(i * 3) % len(SMALL_BLAST)], dur=0.6, gain=blast_gain, fout=0.3, snap=True),
                    L(r, start=rs, at=0.06, dur=0.8, gain=rattle_gain, hp=400, fout=0.4)]
        if extra: v += extra(i)
        vs.append(v)
    return vs

# hull: plates tear and crunch (mid metal, bright edges)
out("break_hull", fam([
    [L(S("Metal Impact Smash Move 07"), start=0.80, dur=1.0, fout=0.45, snap=True)],
    [L(S("rusty metal impact with collapse 08"), dur=1.1, fout=0.5, hp=200, snap=True)],
    [L(F("m", 40158), start=0.45, dur=0.9, fout=0.4, snap=True)],
    [L(F("m", 237375), dur=1.0, fout=0.45, snap=True)],
    [L(S("Hit Impact Hard Metal Scrap Debris_UC 01"), start=1.98, dur=1.0, fout=0.45, snap=True)]]), tilt=(0.5, 0.6))
# armour: thick plate gives way -- a low, heavy clang, little fire
out("break_armor", fam([
    [L(S("heavy_metal_impact_large_tank_01_03"), start=2.3, dur=1.1, pitch=0.85, fout=0.5, snap=True)],
    [L(S("heavy_metal_impact_steel_barrel_01"), dur=1.1, pitch=0.8, fout=0.5, snap=True)],
    [L(S("cinematic_metal_impact_069"), dur=1.1, pitch=0.85, fout=0.5, snap=True)],
    [L(S("steel bulkhead hit, low 01"), dur=1.2, fout=0.55, snap=True)],
    [L(S("demolisher_metal_impact_002"), dur=1.0, pitch=0.8, fout=0.45, snap=True)]], blast_gain=-11, rattle_gain=-10,
    extra=lambda i: [L(S("Metal_Sheets_Sledgehammer_Hit_02"), start=0.1, dur=0.5, pitch=0.75 + 0.05 * i, gain=-4, fout=0.25, snap=True)]), tilt=(0.65, 0.8))
# weapons: the gun cooks off -- a sharp blast and crackling rounds
CRACKLE = [(S("Bullet Impacts - Multiple 1"), 3.19), (S("FIREWORKS_DR05_01"), 0.62), (S("Fireworks_Multi_Close_01-04-Crackle"), 1.82), (S("Bullet Impacts - Multiple 1"), 6.04), (S("FIREWORKS_DR05_01"), 2.28)]
out("break_weapon", [[L(b, start=s, dur=0.9, hp=180, fout=0.4, snap=True), L(c, start=cs, at=0.12, dur=0.7, gain=-6, hp=600, fout=0.35),
        L(S("metal_hit_004") if i % 2 else S("Plate_Impact_Hard_02"), dur=0.5, gain=-6, hp=300, fout=0.2, snap=True)]
    for i, ((b, s), (c, cs)) in enumerate(zip([(S("Grenade Launcher 2 - Hit 2"), 0.0), (S("combat_drone_weapon_explosion_004"), 0.0), (S("flare_shot_explosion_003"), 0.0),
                                                (F("x", 401628), 0.12), (S("explosion_mortar_002"), 0.0)], CRACKLE))], tilt=(0.5, 0.7))
# thrusters: fuel catches -- a whoomp of flame and a venting hiss
HISS = [(S("166000 - Steam Blasts"), 0.0), (S("Steam Blast,Tube or Pipe"), 1.4), (S("166000 - Steam Blasts"), 1.27), (S("166000 - Steam Blasts"), 4.12), (S("Steam Blast,Tube or Pipe"), 1.9)]
out("break_thruster", [[L(w, start=s, dur=0.9, fout=0.45, snap=True), L(h, start=hs, at=0.03, dur=1.0, gain=0, hp=900, fin=0.01, fout=0.5),
        L(S("metal_various_015") if i % 2 else S("Metal_Plate_Hit_02_06"), dur=0.4, gain=-7, fout=0.2, snap=True)]
    for i, ((w, s), (h, hs)) in enumerate(zip([(F("x", 592572), 0.0), (F("x", 431174), 0.15), (F("x", 592572), 0.6), (F("x", 592572), 1.18), (S("explosion_large_no_tail_03"), 0.0)], HISS))], tilt=(0.5, 0.6))
# shield generators: stored charge lets go -- an arc discharge, glassy shatter, a falling hum
ARC = [(S("electricity_surge_discharge_electrical_arc_crackling_002"), 0.0), (S("High Voltage Electric Arcs 2"), 1.57), (F("e", 675760), 2.76),
       (S("Electric_Arc_Reverberant_Shock_Long_05"), 0.0), (S("ELECArc_ArcDesign15"), 0.0)]
GLASS = [(S("shatter_ice_001"), 0.0), (S("Glass,Pint Glass,Break"), 0.0), (S("glass_bottle_smash_005"), 0.0), (S("Glass,Crush,Debris"), 0.93), (S("Glass,Crush,Debris"), 5.6)]
out("break_shield", [[L(a, start=s, dur=0.7, hp=300, fout=0.35, snap=True), L(F("e", 675760), start=0.55 + 0.6 * i, at=0.05, dur=0.5, gain=-3, hp=1500, fout=0.3), L(g, start=gs, at=0.02, dur=0.6, gain=-8, hp=1500, fout=0.3, snap=True),
        L(S("Weapon Power Down 04"), start=0.4, dur=0.7, pitch=0.9 + 0.05 * i, gain=-11, hp=200, fout=0.4), L(S("Impact 045"), dur=0.5, gain=-8, lp=500, fout=0.25, snap=True)]
    for i, ((a, s), (g, gs)) in enumerate(zip(ARC, GLASS))], tilt=(0.5, 0.5))
# storage: a dull, heavy thud and its contents spilling out
SPILL = [(S("Crush Rattle Metal Scrap Debris_UC 04"), 1.0), (S("Bluezone_BC0244_debris_011"), 1.37), (S("demolisher_debris_rubble_texture_004"), 0.05),
         (S("scrap wood falling  interior"), 0.0), (S("rock tumble down debris long 06"), 1.15)]
out("break_storage", [[L(t, start=s, dur=0.8, pitch=0.9, lp=3000, fout=0.4, snap=True), L(sp, start=ss, at=0.07, dur=1.0, gain=-7, hp=250, fout=0.5),
        L(SMALL_BLAST[i], dur=0.5, gain=-10, fout=0.25, snap=True)]
    for i, ((t, s), (sp, ss)) in enumerate(zip([(F("m", 640204), 0.15), (F("m", 445775), 0.66), (F("m", 445775), 2.61), (F("m", 244983), 0.0), (F("m", 445775), 4.51)], SPILL))], tilt=(0.45, 0.6))
# machines (control, crew rooms, teleporter, pd, scanners ...): crunch and a spit of sparks
SPARK = [(F("e", 572431), 0.53), (S("electric_crackling_001"), 1.10), (F("e", 265247), 0.2), (F("e", 512471), 0.0), (F("e", 675760), 0.55)]
out("break_machine", [[L(c, dur=0.7, fout=0.35, snap=True), L(sp, start=ss, at=0.03, dur=0.6, gain=-6, hp=1200, fout=0.3), L(SMALL_BLAST[(i + 2) % 5], dur=0.5, gain=-9, fout=0.25, snap=True)]
    for i, (c, (sp, ss)) in enumerate(zip([S("bullet_impact_metal_heavy_08"), S("METLImpt_Metal Impact-03"), S("metal_various_015"), S("Metal_Plate_Hit_02_06"), S("Metal Tool Drawer Punch 03")], SPARK))], tilt=(0.5, 0.6))
# guns by kind (vision, 23 Dec): laser = its tubes shatter, then the charge crawls away; cannon = shells cook off one
# by one; missile rack = one rocket burns loose and pops. Point defence, hooks and tractors keep break_weapon.
TUBE = [(F("bk", 558969), 0.0), (S("Rupture - Bulb_Impact_03"), 0.0), (S("BC0274_glass_impact_break_small_014"), 0.0), (S("Glass,Shards,Smash"), 0.0)]
out("break_laser", [[L(g, start=gs, dur=0.6, hp=2500, fout=0.3, snap=True), L(S("BC0274_glass_impact_break_small_014"), dur=0.4, gain=-3, hp=2500, fout=0.2, snap=True),
        L(F("bk", 210878), start=0.3 + 1.1 * i, at=0.16, dur=0.7, gain=0, hp=500, fin=0.02, fout=0.45), L(SMALL_BLAST[(i + 1) % 5], at=0.1, dur=0.5, gain=0, lp=1200, pitch=0.85, fout=0.3, snap=True)]
    for i, (g, gs) in enumerate(TUBE)], tilt=(0.5, 0.5))   # the blast gives it body: distance took the glass
CUT = [(0.0, 1.0), (0.07, 1.0), (0.12, 0.0)]   # a gap after the first stroke
COOK = [(0.0, 0.17, 0.41, 0.52, 0.83), (0.0, 0.24, 0.35, 0.68, 0.78), (0.0, 0.13, 0.30, 0.62, 0.90), (0.0, 0.28, 0.46, 0.57, 0.88)]
out("break_cannon", [[L(SMALL_BLAST[(i + 2 * k) % 5], at=t, dur=0.35, env=None if k else CUT, pitch=1.15 - 0.07 * k, gain=(0, -4, -2, -6, -4)[k], lp=2600 if k else 1300, fout=0.2, snap=True) for k, t in enumerate(ts)]
        + [L(F("bk", 651328), start=(0.02, 1.95, 4.95, 6.13)[i], at=ts[1], dur=0.9, pitch=0.6, gain=-9, hp=300, fout=0.4),
           L(S("steel bulkhead hit, low 01"), at=ts[1], dur=0.7, pitch=0.9 + 0.06 * i, gain=-5, fout=0.4, snap=True)]
    for i, ts in enumerate(COOK)], tilt=(0.6, 0.7))
LOOSE = [(F("bk", 140726), 0.0, 0.62), (F("bk", 140725), 0.08, 0.6), (S("Whistling Firecracker 08"), 0.0, 0.6), (F("bk", 140726), 0.05, 0.5)]
out("break_rocket", [[L(w, start=s, dur=0.75, pitch=p, gain=-3, hp=350, fin=0.14, fout=0.2), L(F("bk", (441500, 441499)[i % 2]), start=0.02, dur=0.85, pitch=1.0 + 0.1 * i, gain=0, hp=250, fin=0.2, fout=0.25),
        L(HISS[i][0], start=HISS[i][1], at=0.15, dur=0.65, gain=-6, hp=900, fin=0.1, fout=0.3), L(SMALL_BLAST[(i + 3) % 5], at=0.8, dur=0.45, gain=-3, pitch=1.2, fout=0.25, snap=True)]
    for i, (w, s, p) in enumerate(LOOSE)], peak=-5.5, tilt=(0.5, 0.6))
# medbay: a steel tray goes over, bottles break, their contents run out
out("break_medbay", [[L(S("MUG_Metal_TV_Tray_Drops"), start=t, dur=0.8, hp=600, lp=5000, fout=0.35, snap=True), L(b, start=bs, at=0.16, dur=0.6, gain=-2, hp=500, fout=0.3, snap=True),
        L(S("Burst,glass,release,bottle,spray"), start=0.55 + 0.3 * i, at=0.3, dur=0.9, gain=-7, hp=300, fin=0.05, fout=0.5), L(SMALL_BLAST[(i + 2) % 5], at=0.16, dur=0.4, gain=-12, fout=0.2, snap=True)]
    for i, (t, (b, bs)) in enumerate(zip((0.05, 8.1, 11.8), [(S("Glass,Pint Glass,Break"), 0.0), (S("glass_bottle_smash_005"), 0.0), (F("bk", 244238), 0.28)]))], tilt=(0.5, 0.5))
# bridge or cockpit, the one break to recognise: the screens burst, then three panels drop out one after the other, lower
# each time, and nothing follows.
out("break_bridge", [[L(S("PaverTV"), start=0.08, dur=0.4, env=CUT, pitch=0.8 + 0.06 * i, fout=0.1, sat=8, snap=True), L(SPARK[i][0], start=SPARK[i][1], at=0.16, dur=0.2, gain=-6, hp=900, fout=0.1),
        L(S("Impact 045"), dur=0.4, env=CUT, gain=-5, lp=900, fout=0.1, snap=True)]
        + [L(F("bk", 139970), start=1.38, at=t, dur=0.2, pitch=q, gain=g, fout=0.1, sat=8, snap=True) for t, q, g in ((0.36, 1.25, 0), (0.56, 1.0, 1), (0.80, 0.78, 3))]
    for i in range(3)], tilt=(0.5, 0.5))
# oxygen generator: its tank bursts and the air rushes out, dying away in a second.
out("break_oxygen", [[L(b, start=bs, at=0.08, dur=0.6, pitch=p, hp=1800, fout=0.35, snap=True), L(S("heavy_metal_impact_large_tank_01_03"), start=2.3, dur=0.3, pitch=1.3 * p, gain=-2, hp=300, lp=1500, fout=0.2, snap=True), L(S("Compressed Air 06"), start=1.27, dur=0.2, pitch=p, gain=2, hp=600, fout=0.1, snap=True),
        L(F("pt", 479300), start=r, at=0.08, dur=1.2, pitch=1.25 * p, gain=-3, hp=900, fin=0.05, env=[(0, 1.0), (0.35, 0.8), (1.2, 0.0)]), L(F("pt", 504865), start=0.05, at=0.1, dur=1.2, pitch=0.8 * p, gain=2, hp=900, fin=0.05, fout=0.7)]
    for b, bs, r, p in ((F("pt", 504865), 0.0, 1.0, 1.0), (F("pt", 140578), 0.45, 12.2, 0.9))], peak=-5.0, tilt=(0.5, 0.4))
# jump drive: its charge lets go in one deep discharge, then the big rotor runs down.
out("break_jump", [[L(F("e", 415962), start=t, dur=0.45, pitch=0.45, hp=200, lp=5000, fout=0.2, sat=6, snap=True), L(F("j", 438494), start=j, dur=0.7, pitch=0.7, gain=-4, hp=150, fout=0.4, snap=True),
        L(F("pt", 680117), start=25.6, at=0.2, dur=1.7, pitch=q, gain=1, hp=170, fin=0.15, fout=0.4)] for t, j, q in ((7.25, 1.0, 0.62), (10.65, 2.45, 0.56))], tilt=(0.6, 0.6))
# booster: full of fuel. It catches with a spit of flame, then goes in one heavy short burst.
out("break_booster", [[L(S("Steampunk Weapons - Firestorm Flamer - set_1"), start=0.50, dur=0.95, pitch=p, gain=2, hp=200, lp=4000, fin=0.01, fout=0.45, sat=4), L(S("explosion_med_long_tail_01"), at=0.17, dur=0.7, pitch=p, hp=150, fout=0.4, sat=4, snap=True)]
    for p in (0.9, 0.8)], peak=-4.0, tilt=(0.6, 0.6))
# reactors: two more takes beside v3's
REACTOR_SIG = lambda: [L(S("electricity_surge_discharge_electrical_arc_crackling_002"), dur=0.8, gain=-4, hp=800, fout=0.4, snap=True),
                       L(S("Weapon Power Down 04"), dur=1.4, pitch=0.65, gain=-5, hp=150, fout=0.6)]
out("reactor_blast", [v + REACTOR_SIG() for v in [[L(F("e", 415962), start=1.55, dur=1.5, hp=300, fout=0.7), L(S("DeepExplosion02"), dur=3.5, gain=-2, fout=1.6, sat=4, snap=True),
        L(S("Heavy Magical Explosion_SI 03"), dur=2.2, gain=-5, fout=1.0, snap=True), L(S("metal_debris_055"), at=0.1, dur=2.0, gain=-6, fout=1.0), SUB(91, dur=2.0, gain=-8, fout=1.0)],
    [L(S("electricity_surge_discharge_electrical_arc_crackling_002"), dur=1.2, hp=300, fout=0.6, snap=True), L(S("explosion_outdoors_large_005"), dur=2.6, gain=-1, fout=1.2, sat=4, snap=True),
        L(S("Explosives - Sweetners_07"), dur=2.0, gain=-6, fout=1.0, snap=True), L(S("metal_debris_097"), at=0.1, dur=1.8, gain=-6, fout=0.9)],
    [L(S("Electric_Energy_Bit_Erosion_Blast"), start=0.8, dur=1.4, hp=300, fout=0.7, snap=True), L(F("x", 165808), start=1.75, dur=2.5, gain=-1, fout=1.2, snap=True),
        L(S("Impact_Boom_Distorted_02"), dur=2.0, gain=-6, fout=1.0, snap=True), L(S("Bluezone_BC0244_debris_011"), at=0.15, dur=1.8, gain=-7, fout=0.9)]]], tilt=(0.6, 0.7))

# ==== v4 ship death, FTL-style: pops (break_* per part) -> crumble under them -> BAM at separation -> wave ==
# death_crumble: the hull groaning and buckling while parts cook off; Sfx fades it out at the BAM.
GROAN = [(S("heavy sheet metal low groan 13"), 2.4), (S("shipwreck, submarine deformation under pressure 07"), 0.4), (S("shipwreck, ship scraping its broadside 02"), 1.1)]
DRAG = [(S("steel frame dragged long 03"), 2.1), (S("sci-fi metal deformation, buckling and melting 33"), 2.1), (S("dry hard metal grind 09"), 0.2)]
out("death_crumble", [[L(g, start=gs, dur=5.0, hp=120, fin=0.25, fout=1.2), L(d, start=ds, at=0.3, dur=4.6, gain=-5, hp=300, fin=0.3, fout=1.2),
        L(F("m", 238289), at=1.4, dur=3.0, gain=-6, fin=0.2, fout=0.8), L(S("Distant Blast %d" % b), at=0.9, dur=1.6, gain=-8, lp=1500, fout=0.8),
        L(S("rock tumble down debris long 06"), at=2.2, dur=2.6, gain=-9, hp=500, fin=0.2, fout=1.0),
        # FTL's crumble is many small breaks: scrap clatter and snaps in the mids
        L(F("m", 587443), start=cs, at=0.2, dur=4.6, gain=-2, hp=700, fin=0.1, fout=1.0), L(S("Crush Rattle Metal Scrap Debris_UC 04"), at=1.5, dur=3.0, gain=-4, hp=600, fout=0.8),
        L(S("Hit Impact Hard Metal Scrap Debris_UC 01"), start=hs, at=2.6, dur=1.6, gain=-4, hp=500, fout=0.6)]
    for (g, gs), (d, ds), b, cs, hs in zip(GROAN, DRAG, (26, 38, 17), (0.5, 6.0, 11.0), (3.95, 6.0, 8.05))], tilt=(0.6, 0.9))
# death_bam: the ship separates -- the one huge hit; size picks _s/_m/_l.
BAM_HIT = [(S("Cinematic Hit 2_344"), 0.3), (S("Distorted Hit 07"), 0.8), (S("Impact Hit_Chef"), 0.3)]
DECAY = [(0, 1.0), (0.06, 0.8), (0.4, 0.45), (2.0, 0.25)]   # every later layer falls: the peak stays on the first frame
out("death_bam_s", [[CRACK(0), L(b, start=bs - 0.05, dur=1.2, gain=-3, fout=0.6, snap=True, env=DECAY), L(x, start=xs, dur=1.6, fout=0.8, sat=3, snap=True, env=DECAY),
        L(S("Car Explosion With Metal Breaking"), dur=1.4, gain=-4, hp=250, fout=0.7, snap=True, env=DECAY), L(r, start=rs, at=0.12, dur=1.3, gain=-9, hp=300, fout=0.6)]
    for (b, bs), (x, xs), (r, rs) in zip(BAM_HIT, [(S("explosion_large_08"), 0.0), (F("x", 207322), 0.0), (F("x", 431174), 0.15)], RATTLE[:3])], tilt=(0.4, 0.7))
out("death_bam_m", [[CRACK(-1), L(b, start=bs - 0.05, dur=1.8, gain=-2, fout=0.9, snap=True), L(x, start=xs, dur=2.6, fout=1.2, sat=4, snap=True),
        L(S("Car Explosion With Metal Breaking"), dur=1.8, gain=-3, hp=250, fout=0.9, snap=True), L(S("metal_debris_055"), at=0.2, dur=2.2, gain=-6, fout=1.0), SUB(k, dur=1.8, gain=-5, fout=0.9)]
    for (b, bs), (x, xs), k in zip(BAM_HIT, [(S("explosion_outdoors_large_005"), 0.0), (F("x", 165808), 1.75), (S("explosion_urban_004"), 0.0)], (5, 91, 40))], tilt=(0.35, 0.7))
out("death_bam_l", [[CRACK(0), L(b, start=bs - 0.05, dur=2.5, gain=-1, fout=1.2, snap=True), L(x, start=xs, dur=6.0, gain=-1, fout=3.0, sat=2, snap=True, env=[(0, 1.0), (0.6, 0.7), (2.5, 0.45), (6.0, 0.3)]),
        L(S("Nuclear Explosion 07"), dur=5.0, gain=-6, fout=2.5, snap=True, env=[(0, 1.0), (1.0, 0.6), (5.0, 0.3)]), L(S("Car Explosion With Metal Breaking"), dur=2.5, gain=-2, hp=250, fout=1.2, snap=True),
        L(S("Impact_Boom_Distorted_02"), dur=2.0, gain=-4, fout=1.0, snap=True), L(S("heavy sheet metal low groan 13"), at=1.0, start=2.6, dur=4.0, gain=-6, hp=150, fin=0.4, fout=2.0),
        L(S("metal_debris_055"), at=0.5, dur=3.0, gain=-4, fout=1.5), SUB(k, dur=2.8, gain=-3, lp=120, fout=1.4), L(S("explosion_large_no_tail_03"), dur=0.5, gain=0, hp=300, fout=0.25, snap=True),
        # mids laptops can hear: a second heavy hit as the halves tear apart, then a long rolling roar
        L(h2, at=0.42, dur=2.2, gain=-1, hp=250, fout=1.0, snap=True), L(S("Medium Realistic Explosion 15"), at=0.05, dur=1.6, gain=-3, hp=400, fout=0.8, snap=True),
        L(F("x", 165808), start=9.3, at=0.7, dur=4.5, gain=-4, hp=300, fin=0.1, fout=2.5), L(F("m", 587443), start=2.0, at=0.8, dur=3.5, gain=-7, hp=800, fout=1.5)]
    for (b, bs), (x, xs), k, h2 in zip(BAM_HIT, [(S("BigExplosion02"), 0.0), (S("DeepExplosion02"), 0.0), (S("BigExplosion02"), 0.0)], (5, 91, 36),
                                      (S("explosion_outdoors_large_005"), S("explosion_large_08"), S("explosion_urban_004")))], tilt=(0.7, 1.0))
# death_wave: a wave of energy tearing out past you (starts with art's blast_wave ring).
out("death_wave", [[L(w, start=ws, dur=2.2, hp=150, fin=0.01, fout=1.1, snap=True), L(e, start=es, at=0.04, dur=1.4, gain=-5, hp=700, fout=0.7, snap=True),
        L(S("Distant Blast %d" % b), at=0.25, dur=1.8, gain=-9, lp=900, fout=0.9)]
    for (w, ws), (e, es), b in zip([(S("sonic_boom_002"), 0.0), (S("explosion_large_07"), 0.0), (S("Power Whoosh Large 05"), 0.84)],
                                   [(S("Electric_Energy_Bit_Erosion_Blast"), 0.8), (S("electricity_surge_discharge_electrical_arc_crackling_002"), 1.7), (S("High Voltage Electric Arcs 2"), 0.0)], (17, 26, 38))], tilt=(0.45, 0.6))

# ==== v5 space phenomena (G 2026-12-10 15:17: "have some sound accompany those all even if unrealistic") ====
# Real recordings, each phenomenon its own sound family (vision: recognisable by ear, identity in the mids):
#   stars = burning fire + lava crackle, black holes = deep storm rumble + howling wind, white holes = geyser
#   bursts, jets = hurricane + roaring hiss, nebulae = soft tonal wind, ion storms = electrical crackle +
#   thunder, strange matter = singing bowl + ice cracks, Tangled space = creaking wood, pulsars = a steam
#   engine's rhythm, rock fields = tumbling rubble. Beds loop (Sfx/SpaceSound sets their level by distance).
BED = dict(fin=0.01, fout=0.01)
# G 19:03: suns too metallic -> only fire, lava and wind; no saturation, no metal, no high-passed crackle carpet
out("sp_star_loop", [[L(S("Lava Lava Gets Close"), start=17.0, dur=12.0, hp=150, gain=0, **BED), L(F("f", 234550), start=0.5, dur=12.0, pitch=0.7, hp=150, lp=5000, gain=-4, **BED),
        L(S("Designed Fire - Winds - Binaural"), start=1.0, dur=12.0, pitch=0.7, lp=3000, gain=-9, **BED), L(S("Lava Lava Short Windy Crackles"), start=1.0, dur=12.0, hp=400, lp=6000, gain=-13, **BED)]], loop=True, tilt=(0.4, 0.5))
out("sp_hole_loop", [[L(S("Thunder_Rumble_Deep_Fienup_003"), start=1.0, dur=14.0, hp=35, gain=-5, **BED), L(S("strong_hurricane blast 3"), start=10.0, dur=14.0, pitch=0.6, hp=350, gain=-11, **BED),
        L(S("SOS 085"), start=2.0, dur=14.0, pitch=0.5, hp=200, gain=-12, **BED)]
    # the disc swirls past: slow airy passes, a deep growl once a loop (G 16:31: beds were a flat wash)
    + [L(S("Shudder,Very Slow,Aftershock"), at=a, dur=4.2, pitch=0.55, hp=180, gain=g, fin=0.6, fout=1.6) for a, g in ((0.4, 0), (5.0, -1), (9.3, 0))]
    + [L(S("Thunder_Rumble_Mid_Fienup_024"), at=6.8, dur=4.0, pitch=0.7, hp=60, gain=-5, fin=0.6, fout=1.5)]], loop=True, tilt=(0.3, 0.7))
out("sp_white_loop", [[L(S("166000 - Steam Blasts"), start=0.0, dur=6.9, hp=700, **BED), L(S("166000 - Steam Blasts"), start=0.3, at=5.5, dur=6.5, pitch=0.8, hp=700, gain=-2, **BED),
        L(S("Steam Blast,Tube or Pipe"), start=0.5, dur=3.0, at=4.0, hp=1200, gain=-10, fin=0.3, fout=1.0)]], loop=True, tilt=(0.5, 0.7))
# the jet: a thin plasma hiss with knots shooting outward every 1.4 s (countable, unlike fire)
# G 19:03: 05 sounded bad -> a plain deep wind roar; the knots come from art's CueClock in step with the visible bullets (sp_jet_knot)
out("sp_jet_loop", [[L(S("strong_hurricane blast 3"), start=55.0, dur=14.0, pitch=0.75, hp=120, lp=2500, gain=0, **BED), L(S("strong_hurricane blast 3"), start=20.0, dur=14.0, pitch=0.6, hp=100, lp=1500, gain=-5, **BED)]], loop=True, tilt=(0.3, 0.4))
out("sp_jet_knot", [[L(S("Whoosh,Sound Design,Airy,Full,Forceful,Soft"), dur=1.4, pitch=p, hp=150, lp=4000, fout=0.6)] for p in (0.75, 0.85)], tilt=(0.3, 0.4))
out("sp_nebula_loop", [[L(S("Wind,Int,Howl,Forceful,Tonal"), start=0.2, dur=8.6, pitch=0.8, lp=3000, **BED), L(S("strong_hurricane blast 3"), start=20.0, dur=10.7, lp=1500, hp=150, gain=-6, **BED)]], loop=True, tilt=(0.5, 0.5))
# Round 3 (vision: wash -> discrete events with space between them)
out("sp_storm_loop", [[L(S("Thunder_Rumble_Deep_Fienup_003"), start=15.0, dur=14.0, hp=60, gain=-16, **BED),
        L(S("Electric_Arc_Reverberant_Shock_Long_05"), at=0.5, dur=2.5, gain=0, fout=1.0, snap=True),
        L(F("e", 415962), start=2.0, at=3.8, dur=1.4, gain=-3, fout=0.5, snap=True),
        L(S("thunder_mountainous_big_crack_02"), at=4.2, dur=3.0, pitch=1.2, hp=400, gain=-7, fout=1.5, snap=True),
        L(S("Electric,Arc,Buzz,Resonant,Fizzle"), at=8.2, dur=1.8, gain=-4, fin=0.02, fout=0.6),
        L(F("e", 512471), at=11.0, gain=-2, snap=True), L(F("e", 210878), at=11.35, dur=0.3, gain=-5, hp=800, fout=0.1, snap=True)]], loop=True, tilt=(0.4, 0.6))
out("sp_strange_loop", [[L(S("Thunder_Rumble_Deep_Fienup_003"), start=20.0, dur=14.0, hp=80, gain=-20, **BED), L(S("Steam Blast,Tube or Pipe"), start=0.5, at=8.5, dur=3.0, hp=3000, gain=-16, fin=0.6, fout=1.2),
        L(S("Ice,Block,Crack,Distant"), start=0.4, at=1.2, dur=1.6, hp=500, gain=0, snap=True), L(S("Ice,Block,Crack,Distant"), start=0.4, at=1.75, dur=1.2, pitch=1.4, hp=500, gain=-4, snap=True),
        L(S("shatter_ice_001"), at=4.4, dur=0.5, pitch=0.8, hp=900, gain=-8, snap=True),
        L(S("Ice,Block,Crack,Distant"), start=0.4, at=7.3, dur=2.0, pitch=0.8, hp=400, gain=-1, snap=True),
        L(S("Ice,Block,Crack,Distant"), start=0.4, at=10.9, dur=1.2, pitch=1.6, hp=700, gain=-5, snap=True),
        L(S("shatter_ice_001"), at=12.2, dur=0.8, hp=800, gain=-6, snap=True)]], loop=True, tilt=(0.5, 0.6))
out("sp_tangle_loop", [[L(F("w", 397620), start=4.0, dur=14.0, hp=200, env=[(0, 1), (3, 1), (4, 0.2), (7.5, 0.2), (8.5, 1), (11, 1), (12, 0.35), (13.5, 1), (14, 1)], **BED),
        L(F("w", 335891), start=30.0, dur=14.0, hp=300, gain=-8, **BED),
        L(S("Whale Call Low (echo) 9"), start=0.3, at=4.3, dur=4.0, pitch=0.8, lp=1500, gain=0, fin=0.3, fout=1.0)]], loop=True, tilt=(0.5, 0.6))
# the count-in pulse before a pulsar sweep: a short dry electric tick
out("sp_pulsar_tick", [[L(F("e", 512471), dur=0.2, pitch=0.5, hp=300, fout=0.08, snap=True)]], tilt=(0.5, 0.7))
# a radio pulsar's beat (~1.4 Hz, like PSR B0329+54): dry ice ticks over a faint wind; never 5-10 Hz
out("sp_pulsar_loop", [[L(S("strong_hurricane blast 3"), start=70.0, dur=6.11, pitch=0.8, hp=200, lp=2500, gain=-17, **BED)]
    + [L(S("Ice,Block,Crack,Distant"), start=0.4, at=k * 0.714, dur=0.09, pitch=0.9, hp=600, gain=-1 if k % 2 == 0 else -3, fout=0.05, snap=True) for k in range(8)]], loop=True, tilt=(0.5, 0.7))
out("sp_field_loop", [[L(S("rock tumble down debris long 06"), start=0.1, dur=5.0, hp=250, **BED), L(S("rock tumble down debris long 06"), start=0.5, at=4.6, dur=5.0, pitch=0.85, hp=250, gain=-2, **BED),
        L(S("Thunder_Rumble_Mid_Fienup_024"), start=0.0, dur=9.5, hp=60, gain=-6, **BED)]], loop=True, tilt=(0.5, 0.7))
# events
out("sp_thunder", [[L(S("thunder_mountainous_big_crack_02"), dur=4.0, fout=1.5, snap=True), L(F("e", 210878), start=0.3, dur=0.25, gain=-6, hp=1200, fout=0.1, snap=True)],
    [L(S("Thunder_Extremely-Close_03"), start=0.8, dur=5.0, fout=2.0, snap=True), L(F("e", 264779), dur=0.2, gain=-6, hp=1200, fout=0.08)],
    [L(S("Thunder_Crack_Fienup_016"), start=6.4, dur=5.0, fout=2.0, snap=True), L(F("e", 210878), start=1.6, dur=0.25, gain=-6, hp=1200, fout=0.1, snap=True)]], tilt=(0.4, 0.6))
out("sp_flare", [[L(S("Burst, evolving 34"), start=s, dur=2.5, gain=0, lp=5000, fout=1.0, snap=True), L(S("ignition 03"), start=0.5, dur=3.5, fin=0.01, fout=1.6, hp=300, lp=5000, gain=-7),
        L(S("Designed Fire - Winds - Binaural"), start=w, dur=3.0, hp=400, lp=5000, gain=-7, fin=0.01, fout=1.4), L(F("f", 234550), start=c, dur=3.0, hp=200, gain=-9, fout=1.2)] for s, w, c in ((1.5, 4.0, 2.0), (5.2, 12.0, 8.0))], tilt=(0.4, 0.5))
out("sp_prominence", [[L(S("Distant Blast %d" % b), dur=1.6, pitch=1.1, gain=-3, lp=4000, fout=0.8, snap=True), L(S("Lava Gets Close"), start=g, dur=2.6, hp=150, gain=-2, fin=0.01, fout=1.2),
        L(S("Burst, evolving 34"), start=s, dur=2.4, hp=150, lp=5000, gain=-5, fout=1.0, snap=True)] for b, g, s in ((26, 60.0, 1.4), (38, 75.0, 5.0))], tilt=(0.4, 0.5))
out("sp_quake", [[L(S("Iceberg,Designed,Impact,Crack"), start=c, dur=2.5, pitch=0.7, gain=0, hp=200, fout=1.2, snap=True), L(S("Thunder_Rumble_Deep_Fienup_003"), start=s, dur=5.0, hp=80, gain=-3, fin=0.01, fout=2.0, env=[(0, 1), (1.2, 0.7), (5, 0.35)]),
        L(S("Thunder_Rumble_Mid_Fienup_024"), start=1.8, at=0.6, dur=3.0, gain=-6, fout=1.2)] for s, c in ((3.0, 0.0), (8.0, 3.0))], tilt=(0.7, 0.9))
out("sp_eruption", [[L(S("Geyser Errupt Breathy"), start=s, dur=3.2, fout=1.2, snap=True), L(S("Distant Blast %d" % b), dur=2.0, gain=-4, fout=1.0, snap=True),
        L(S("thunder_mountainous_big_crack_02"), dur=2.5, gain=-7, fout=1.2, snap=True)] for s, b in ((0.9, 26), (4.8, 38))], tilt=(0.4, 0.7))
out("sp_gasflash", [[L(S("Burst, evolving 34"), start=1.6, dur=2.0, hp=220, fout=0.9, snap=True), L(S("ignition 03"), start=1.0, dur=1.2, gain=-4, fin=0.02, fout=0.6)]], tilt=(0.5, 0.7))
out("sp_white_burst", [[L(S("Geyser Errupt Breathy"), start=s, dur=2.6, pitch=0.85, fin=0.05, fout=1.0), L(S("Steam Blast,Tube or Pipe"), start=h, dur=1.6, hp=1000, gain=-6, fout=0.8)]
    for s, h in ((0.9, 1.4), (4.8, 1.9), (8.8, 2.4))], tilt=(0.5, 0.7))
out("sp_pulsar_sweep", [[L(S("Whoosh,Sound Design,Airy,Full,Soft,Buffet,Medium"), dur=2.4, pitch=0.8, hp=120, fout=0.8), L(S("thunder_mountainous_big_crack_02"), at=0.9, dur=1.8, hp=300, lp=4000, gain=-6, fout=0.9, snap=True)]], tilt=(0.5, 0.7))
out("sp_horizon", [[L(S("Thunder_Rumble_Deep_Fienup_003"), start=4.0, dur=3.5, rev=True, hp=60, fin=0.8, fout=0.02), L(S("strong_hurricane blast 3"), start=30.0, dur=3.5, rev=True, pitch=0.7, hp=200, lp=3000, gain=-3, fin=1.0, fout=0.02),
        L(S("Iceberg,Designed,Impact,Crack"), at=3.45, dur=0.6, pitch=0.6, hp=150, gain=-8, fout=0.4, snap=True)]], tilt=(0.5, 0.6))
out("sp_infall_pressure", [[L(S("Thunder_Rumble_Deep_Fienup_003"), start=2.0, dur=10.0, hp=35, **BED), L(S("heavy sheet metal low groan 13"), start=0.5, dur=7.0, gain=-5, hp=120, **BED),
        L(S("strong_hurricane blast 3"), start=60.0, dur=10.0, pitch=0.7, lp=1200, gain=-6, **BED)]], loop=True, tilt=(0.4, 0.6))
out("sp_infall_whine", [[L(S("METLFric_Metal Squeal 02"), start=0.3, dur=5.0, pitch=1.4, gain=-3, **BED), L(S("Signpost,Distinct clanking"), start=10.0, dur=5.5, hp=600, gain=-6, **BED),
        L(S("Bowed Alien Metals 02"), start=0.5, dur=5.5, pitch=0.45, gain=-11, **BED), L(S("Piano_MetalMallet_Scrape_FullString_Damp_Long_18"), dur=3.0, at=1.2, gain=-8, fin=0.4, fout=1.0)]], loop=True, tilt=(0.6, 0.6))
out("sp_warn_rise", [[L(S("Thunder_Rumble_Deep_Fienup_003"), start=2.0, dur=4.0, rev=True, hp=50, fin=0.8, fout=0.03), L(S("strong_hurricane blast 3"), start=40.0, dur=4.0, rev=True, hp=250, gain=0, fin=1.0, fout=0.03)]], tilt=(0.6, 0.8))
# ---- Boost (v0.15 fight boost; vision 2026-12-16) -------------------------------------------
# Burst when Shift kicks in: an ignition, then a real afterburner / rocket roar that falls away. Four takes from
# four roar sources, different lengths and onsets (vision: must survive ten bursts in a row). Freesound CC0:
# 162242 + 413312 + 104883 afterburners, 182794 rocket launch, 260555 fire whoosh, 453408 blowtorch light.
out("boost_burst", [
    [L(F("b", 260555), dur=0.9, gain=-3, hp=120, fout=0.5, snap=True), L(F("b", 162242), start=10.9, dur=2.6, hp=90, fin=0.03, fout=1.5)],
    [L(F("b", 453408), start=3.6, dur=0.55, gain=-4, hp=200, fout=0.3), L(F("b", 413312), at=0.04, dur=2.1, pitch=0.88, hp=90, lp=7000, fin=0.04, fout=1.1)],
    [L(F("b", 182794), start=0.45, dur=2.0, hp=80, lp=6000, fin=0.005, fout=1.2, snap=True), L(F("b", 260555), dur=0.8, pitch=0.8, gain=-6, hp=120, fout=0.4, snap=True)],
    [L(F("b", 260555), dur=0.7, pitch=1.15, gain=-5, hp=150, fout=0.4, snap=True), L(F("b", 104883), start=7.1, at=0.05, dur=3.0, pitch=1.05, hp=90, fin=0.25, fout=1.4)]],
    tilt=(0.4, 0.5))
# Resting boosters (own ship only): a hot nozzle cooling off - sparse dry ticks (real car engine cooling, 613135) at
# irregular gaps over an 11.5 s loop (longer than any rest, started at a random point) over a faint pilot flame.
TICKS = (0.66, 1.75, 1.98, 2.12, 0.85, 0.39)
_rng = np.random.default_rng(7)
# hand-placed: gaps .7 1.7 .4 2.1 .5 2.3 1.5 .4 1.2 .8 (wrap) - no two alike in a row, never a beat
_tk = [(t, float(_rng.uniform(-7, 0)), float(_rng.uniform(0.85, 1.15))) for t in (0.2, 0.9, 2.6, 3.0, 5.1, 5.6, 7.9, 9.4, 9.8, 11.0)]
out("boost_rest_loop", [[L(F("b", 453408), start=12.0, dur=12.0, hp=150, lp=1600, gain=-16, **BED)]
    + [L(F("b", 613135), start=TICKS[k % 6] - 0.01, at=at, dur=0.06, pitch=pt, hp=1500, gain=g, fout=0.03) for k, (at, g, pt) in enumerate(_tk)]],
    loop=True, tilt=(0.5, 0.6))
# Boosters ready again (own ship only): a pilot light catching - one igniter click (791952) and a small gas puff
# (260448, a hob lit by a lighter). Short and soft, no whoosh tail: never like the burst.
out("boost_ready", [[L(F("b", 791952), start=1.72, dur=0.08, hp=800, gain=-2, fout=0.03, snap=True),
    L(F("b", 260448), start=2.95, at=0.07, dur=0.3, hp=250, lp=3500, gain=-4, fin=0.01, fout=0.2)]], tilt=(0.5, 0.6))
# ---- Hook strain (boosting against a hook; vision 2026-12-16) --------------------------------
# Your own hull groaning under the line (metal allowed: own hull strain, like the infall layers): Sonniss sheet-metal
# groan + an old spring creaking; the game raises level and pitch with hook_strain.
# Held pitches notched out (the groan's 59-72 Hz hum lines at pitch 0.8, the spring's 565 Hz squeal) and a deep
# thunder rumble underneath so the load reads as noise, not a note (vision: no ringing or singing metal).
out("hook_strain_loop", [[L(S("heavy sheet metal low groan 13"), start=0.4, dur=6.0, pitch=0.8, hp=110, lp=2500, gain=-3, notch=(47.0, 48.0, 55.0, 57.0), **BED),
    L(S("Grinding_old_spring_breaking_alien_break_door_hinge"), at=0.9, dur=4.4, hp=300, lp=6000, gain=-5, fin=0.2, fout=0.6, notch=(565.0, 1130.0, 123.0, 153.0, 2496.0, 2634.0, 5195.0)),
    L(S("Thunder_Rumble_Deep_Fienup_003"), start=2.0, dur=6.0, hp=60, lp=900, gain=-4, **BED)]], loop=True, tilt=(0.5, 0.6))
# The tear: a rope breaking (443833), a wire-fence snap (185927), a can tearing (35279) and a heavy metal thud (640204) - one clear crack.
out("hook_tear", [[L(F("h", 443833), dur=0.2, pitch=p, hp=150, fout=0.05, snap=True), L(F("h", 185927), start=1.48, dur=0.6, pitch=p, hp=400, gain=-5, fout=0.3, snap=True),
    L(F("h", 35279), at=0.02, dur=0.6, pitch=p * 0.8, hp=200, gain=-5, fout=0.3, snap=True),
    L(F("m", 640204), start=0.15, at=0.03, dur=0.9, pitch=p, gain=-6, fout=0.5, snap=True)] for p in (1.0, 0.85)], tilt=(0.4, 0.6))
# ---- Cruise (v0.15 flight keys; vision 2026-12-16) ------------------------------------------
# Own ship only, short and quiet; never like the boost burst (afterburner roar) or a warning rise.
# Charge (0.6 s, held Shift): an air rush building (Freesound 457294, a board deflating, raw take), a big intake
# vent breathing in (26904) and the F-16 spool (322178) only as a low-passed motion under them - no whine on top
# (vision: the most used key, so no tonal whine; held pitches <= +9 dB).
out("cruise_charge", [[L(F("c", 457294), start=8.2, dur=0.62, pitch=1.5, hp=300, lp=8000, fin=0.25, fout=0.06, notch=(7315.0,)),
    L(F("c", 26904), start=3.0, dur=0.62, hp=150, lp=4000, gain=-4, fin=0.3, fout=0.06, notch=(1302.0, 611.0)),
    L(F("c", 322178), start=1.0, dur=0.62, pitch=1.6, hp=120, lp=900, gain=-12, fin=0.12, fout=0.06, notch=(266.0,))]], tilt=(0.5, 0.6))
# Engage: a soft low catch - a trailer-boom sub thump and the valve's air release; no roar.
out("cruise_engage", [[SUB(k, dur=0.9, gain=0, fout=0.6, snap=True), L(F("c", 185515), dur=0.4, hp=500, lp=6000, gain=-5, fout=0.2, snap=True),
    L(F("c", 322178), start=6.0, at=0.02, dur=0.5, hp=300, lp=4000, gain=-10, fin=0.01, fout=0.4)] for k in (40, 36)], tilt=(0.4, 0.6))
# Wind-down (cruise released): the same engine spool played backwards (pitch falls), fading out.
out("cruise_wind", [[L(F("c", 322178), start=2.0, dur=1.4, pitch=1.3, rev=True, hp=200, lp=5000, fin=0.03, fout=0.02, env=[(0, 1), (0.5, 0.8), (1.4, 0.0)])]], tilt=(0.5, 0.6))
# ---- Jump (Space: gate jump, emergency jump, hop; vision 2026-12-16) --------------------------
# Electric, never air: cruise is air and engine, so a jump can't be mistaken for it. Freesound CC0:
# 522690 arcs and sparks (long), 438494 massive electrical discharges (Flash Gordon stock), 644035 contactors,
# 457294 air rush (raw deflate). Held pitches: the arc recordings are noise-like (<= +6 dB over the median).
# Gate charge bed (own ship; level and pitch follow jump_charge): crackling arcs over a low discharge rumble.
out("jump_charge_loop", [[L(F("j", 522690), start=10.0, dur=8.0, hp=150, lp=9000, **BED), L(F("j", 438494), start=3.0, dur=8.0, hp=40, lp=400, gain=-8, notch=(400.0, 300.0), **BED)]], loop=True, tilt=(0.5, 0.6))
# Count-in for the last 3 s: a contactor clunking shut (one per tick, quickening).
out("jump_tick", [[L(F("j", 644035), start=s - 0.02, dur=0.3, hp=200, fout=0.15, notch=(1590.0, 1633.0, 1678.0))] for s in (1.1, 1.64, 2.16)], tilt=(0.5, 0.7))
# Go (heard near, at the ship leaving): a massive discharge crack with a sub punch and air rushing into the gap.
out("jump_go", [[L(F("j", 438494), start=2.45, dur=2.2, hp=60, fout=1.2, snap=True), SUB(36, dur=1.0, gain=-3, fout=0.6, snap=True),
    L(F("c", 457294), start=9.0, at=0.15, dur=1.0, pitch=0.7, hp=200, lp=5000, gain=-8, fin=0.2, fout=0.5)]], tilt=(0.4, 0.6))
# Arrival (heard near, where the ship appears): a different discharge, the air pushed out.
out("jump_arrive", [[L(F("j", 438494), start=14.4, dur=2.0, hp=60, fout=1.0, snap=True), SUB(40, dur=0.8, gain=-4, fout=0.5, snap=True),
    L(F("c", 457294), start=0.0, dur=1.2, pitch=0.8, hp=200, lp=6000, gain=-8, fout=0.6)]], tilt=(0.4, 0.6))
# Emergency spin-up pulse (own ship and every crew within ~600 m; the game quickens them over the 25 s):
# a short heavy discharge with a sub thump - a rhythm of throbs, unlike the gate charge's steady crackle.
out("jump_pulse", [[L(F("j", 438494), start=s, dur=0.5, hp=80, fout=0.3, snap=True, notch=(150.0, 298.0, 450.0)), SUB(36, dur=0.45, gain=-6, fout=0.3, snap=True)] for s in (0.35, 1.5)], tilt=(0.4, 0.6))   # 0.95 dropped: 4 dB louder than the others and humming (vision: takes within ~2 dB)
# ---- Answers to what a crew just did (vision 2026-12-23) --------------------------------------
# Emergency jump LOST (heard by every crew within ~600 m: "you stopped it"): the breaker trips (contactor 644035),
# the arcs sputter out (522690, the charge bed's own source) and a big motor runs down (685765, a vacuum cleaner
# switched off). Falls and dies: no crack and no sub punch, those mean a jump that worked.
out("jump_lost", [[L(F("j", 644035), start=s - 0.02, dur=0.35, pitch=0.7, hp=120, fout=0.2, notch=(1113.0, 1143.0, 1175.0)),
    L(F("j", 522690), start=a, at=0.03, dur=1.3, hp=250, lp=8000, gain=-3, env=[(0, 1), (0.25, 0.7), (0.3, 0.15), (0.45, 0.6), (0.6, 0.1), (0.8, 0.35), (1.3, 0.0)]),
    L(F("ev", 685765), start=6.2, at=0.02, dur=2.4, pitch=1.4, hp=70, lp=1400, gain=-2, fin=0.02, fout=0.9, env=[(0, 1), (0.8, 0.7), (2.4, 0.0)])]
    for s, a in ((1.1, 12.0), (2.16, 30.0))], tilt=(0.5, 0.6))
# A hook biting into a hull tile: steel jaws snapping shut (644245, a bear trap), a vise arm hit (386197), a heavy thud (640204).
out("hook_bite", [[L(F("ev", 644245), start=s, dur=0.5, pitch=p, hp=150, lp=3500, fout=0.2, snap=True, notch=n), L(F("ev", 386197), at=0.01, dur=0.5, pitch=p * 0.7, lp=2800, gain=-4, fout=0.3, snap=True),
    L(F("m", 640204), start=0.15, at=0.01, dur=0.7, pitch=p, gain=-3, fout=0.45, snap=True)] for s, p, n in ((0.7, 0.8, (749.0, 1283.0, 1303.0, 4831.0)), (3.98, 0.7, (987.0, 1122.0, 4229.0)))], tilt=(0.4, 0.6))
# Tractor beam taking hold ("caught"): a large metal clamp snapping shut (657769, slowed; never
# the contactor 644035, that opens jump_lost) and a big neon lamp striking
# (351430: ballast thunk and flicker), body 300 Hz - 3 kHz so laptops play it; the sub is only an extra
# (vision: every cue must still read through a 200 Hz high-pass).
out("tractor_grab", [[L(F("ev", 351430), start=0.25, dur=0.9, pitch=p, hp=280, lp=6000, gain=0, fout=0.5, snap=True, sat=6),
    L(F("ev", 657769), start=s - 0.03, at=0.005, dur=0.35, pitch=0.55, hp=280, lp=6000, gain=-1, fout=0.2, snap=True),
    SUB(40, dur=0.4, gain=-14, fout=0.3, snap=True)] for p, s in ((1.0, 1.13), (0.9, 2.01))], tilt=(0.6, 0.6))
# A ship door giving way to boarders (inside): someone breaking out through a metal door (188063), an old metal door hit, metal tearing (35279).
out("door_broken", [[L(F("ev", 188063), start=s, dur=0.9, pitch=0.85, fout=0.5, snap=True), L(S("Creepy Door, Metal,Door,Medium,Impact_01"), start=c, at=0.02, dur=1.0, pitch=0.8, gain=-3, fout=0.6, snap=True),
    L(F("h", 35279), at=0.05, dur=0.6, pitch=0.7, hp=250, gain=-5, fout=0.35, snap=True)] for s, c in ((1.3, 0.0), (6.7, 3.2))], tilt=(0.4, 0.6))
# ---- The Core, match-wide (vision 2026-12-23): every player hears these flat, wherever they are ------------
# Told apart by rhythm and material, never a tune. good = as recorded; bad = the same thing lower (about 4
# semitones), darker, with a sub drop. No voices.
def core(name, layers, sub_at=0.0, dark=2000, sub=-8):
    """layers(k, lp) -> list of L(); k = pitch factor, lp = top end (Hz), None for the good version, dark for the bad one.
    tools/cue_check.py guards that bad stays at least a quarter lower than good."""
    out(name + "_good", [layers(1.0, None)], tilt=(0.5, 0.6))
    out(name + "_bad", [layers(0.79, dark) + [SUB(36, dur=1.0, at=sub_at, gain=sub, fout=0.7, snap=True)]], tilt=(0.6, 0.2))
# TAKEN: a big metal door goes (814976), then an anchor chain is dragged away (477129), fading off unfinished.
core("core_taken", lambda k, lp: [L(F("co", 814976), start=0.0, dur=0.5, pitch=k, lp=lp, fout=0.3, snap=True),
    L(F("co", 477129), start=8.0, at=0.4, dur=1.7, pitch=k, hp=200, lp=lp, gain=-3, fin=0.02, notch=(336.0 * k, 1383.0 * k), env=[(0, 1), (0.7, 0.8), (1.7, 0.0)])])
# DELIVERED: three drum hits, each bigger, the last left to ring out (Sonniss drum hits; the big drum's 107 Hz note
# notched), each with a hard stick crack on top (a drumstick on steel, its 2 kHz ring notched) so small speakers play it.
# Bad news: the same three, dull and deep, almost no stick.
core("core_delivered", lambda k, lp: [y for at, g, d in ((0.0, -7, 0.3), (0.32, -4, 0.3), (0.64, 0, 1.5)) for y in (
    L(S("Impact_Drum Hit_03"), at=at, dur=d, pitch=(1.9 if lp is None else 1.5), hp=200, lp=lp, gain=g, fout=d * 0.7, snap=True),
    L(S("03 Hit Big Drum"), at=at, dur=d, pitch=1.3 * k, hp=90, lp=lp, gain=g - 9, fout=d * 0.7, snap=True, notch=(139.0 * k,)),
    L(S("Spade - HIT - Drumstick - Ring - Mute"), at=at, dur=0.25, pitch=k, hp=1000 if lp is None else 400, lp=lp, gain=g + (0 if lp is None else -14), fout=0.18, snap=True, notch=(2030.0 * k, 1880.0 * k)))],
    dark=700, sub=-14)
# HOME: a big door rolling closed (814881), one slam (814976 and a tank hatch), then quiet. The roll before the slam is
# what tells it from a gun: a slam alone sat as close to the small cannon as two cannon takes do.
core("core_home", lambda k, lp: [L(F("co", 814881), start=1.0, dur=0.95, pitch=k, hp=200, lp=lp, gain=-3, fin=0.3, fout=0.04, sat=8),
    L(F("co", 814976), start=2.95, at=0.93, dur=1.0, pitch=k, hp=80, lp=lp, fout=0.7, snap=True),
    L(S("tiger_ii_t29_var_sfx_hatch_close_slam"), start=0.4, at=0.93, dur=0.5, pitch=0.8 * k, hp=200, lp=min(lp or 9000, 9000), gain=-4, fout=0.3, snap=True)], sub_at=0.93)
# Team OUT: a wreck giving way. One struck steel tank, opening on its ring (no low end: that would be a cannon), then a
# hull groaning and rubble falling away. (A far gun salute was tried: a gun in a gun fight can only mean a gun.)
core("team_out", lambda k, lp: [L(S("heavy_metal_impact_large_tank_01_03"), dur=1.2, pitch=k, hp=450 if lp is None else 300, lp=lp, gain=-2, fout=0.9, snap=True),
    L(S("submarine deformation under pressure 07"), start=0.6, at=0.2, dur=3.0, pitch=1.6 * k, hp=250 if lp is None else 180, lp=lp, fin=0.1, fout=1.6),
    L(S("collapse_debris_falling_rock_008"), start=1.5, at=0.4, dur=2.7, pitch=k, hp=200, lp=lp or 6000, gain=-6 if lp is None else -12, fin=0.2, fout=1.5)], sub_at=0.35, dark=800, sub=-12)
# At the Core itself (positional, near): lifted out, knocked loose, passed on to a ship, set down in a vault, breaking.
out("core_grab", [[L(S("tiger_ii_t29_var_sfx_hatch_close_slam"), start=5.9, dur=0.5, pitch=0.9, hp=120, fout=0.3, snap=True),
    L(S("Metal_Chain_Hit_10"), at=0.03, dur=0.5, pitch=0.8, hp=250, gain=-6, fout=0.35, snap=True)]], tilt=(0.5, 0.6))
out("core_drop", [[L(F("m", 640204), start=0.15, dur=0.8, pitch=0.9, hp=220, fout=0.5, snap=True), L(S("Metal_Plate_Hit_02_06"), at=0.01, dur=0.6, pitch=0.6, hp=250, lp=5000, gain=-1, fout=0.4, snap=True),
    L(F("m", 640204), start=0.15, at=0.38, dur=0.5, pitch=1.1, hp=220, gain=-7, fout=0.35, snap=True)]], tilt=(0.5, 0.6))
# LOOSE: the same drop as news for everybody, dull and deep for its owners. Its low end is cut:
# its carrier blows up in that moment, and a blast must not swallow it (cue_check).
core("core_loose", lambda k, lp: [L(F("m", 640204), start=0.15, dur=0.8, pitch=1.0 * k, hp=1200, lp=lp, fout=0.5, snap=True), L(S("Metal_Plate_Hit_02_06"), at=0.01, dur=0.6, pitch=0.6 * k, hp=900, lp=lp, gain=-1, fout=0.4, snap=True),
    L(F("m", 640204), start=0.15, at=0.38, dur=0.5, pitch=1.1 * k, hp=220, lp=lp, gain=-7, fout=0.35, snap=True)], sub=-14)
out("core_handoff", [[L(S("Metal_Chain_Hit_10"), dur=0.35, pitch=0.7, hp=200, gain=-3, fout=0.25, snap=True),
    L(S("tiger_ii_t29_var_sfx_hatch_close_slam"), start=0.4, at=0.28, dur=0.6, pitch=0.85, hp=120, fout=0.4, snap=True)]], tilt=(0.5, 0.6))
out("core_set", [[L(F("co", 541029), dur=0.9, pitch=1.4, hp=60, lp=3000, gain=-16, fout=0.6, snap=True), L(F("co", 814976), start=2.95, at=0.0, dur=0.8, pitch=0.8, hp=250, fout=0.5, snap=True)]], tilt=(0.5, 0.6))
out("core_break", [[L(S("dry rusty metal impact with collapse 08"), dur=1.8, pitch=0.75, hp=120, fout=1.0, snap=True, notch=(2662.0,)),
    L(S("Metal_Plate_Hit_02_06"), at=0.02, dur=0.8, pitch=0.5, hp=150, lp=4000, gain=-5, fout=0.5, snap=True)]], tilt=(0.5, 0.6))
# ---- Boarding (vision 2026-12-23, wave A) -------------------------------------------------------
# Heard by the boarded crew anywhere in their ship, duller with distance (Sfx.through_hull). Never the alarm, never an
# explosion. Pairs that can happen together open differently (tools/cue_check.py).
# Teleporter, leaving: an electric snap (512471), then the air falling into the gap (457294, fading and dark).
out("tele_out", [[L(F("e", 512471), dur=0.2, pitch=0.8, hp=400, fout=0.1, snap=True), L(S("ELECZap_Bug zapper"), start=0.05, at=0.01, dur=0.35, pitch=p, hp=400, gain=-6, fout=0.2),
    L(F("c", 457294), start=9.0, at=0.06, dur=0.8, pitch=0.8 * p, hp=250, lp=3500, gain=-3, fin=0.02, env=[(0, 1), (0.25, 0.45), (0.8, 0.0)])] for p in (1.0, 0.85)], tilt=(0.6, 0.6))
# Teleporter, arriving: the air pushed aside first, rising (an air hiss 367125 backwards), then the snap and a body landing on deck plate.
out("tele_in", [[L(F("bo", 367125), start=0.0, dur=0.42, pitch=0.75 * p, rev=True, hp=250, lp=5000, gain=-3, fin=0.05, fout=0.01),
    L(F("e", 512471), at=0.42, dur=0.2, pitch=0.7, hp=350, fout=0.1, snap=True), L(S("ELECZap_Bug zapper"), start=0.05, at=0.43, dur=0.3, pitch=0.8 * p, hp=400, gain=-6, fout=0.2),
    L(F("m", 640204), start=0.15, at=0.5, dur=0.5, pitch=1.2 * p, hp=150, gain=-5, fout=0.3, snap=True)] for p in (1.0, 0.88)], tilt=(0.6, 0.6))
# Pod launch: a bolt drawn, then a short kick of gas (a nail gun's air line let go, 131302).
out("pod_launch", [[L(S("Metal_Barrel_Bolt_Lock_Loose_Handling_03"), start=s, dur=0.2, pitch=0.7, hp=200, gain=-3, fout=0.1, snap=True),
    L(F("bo", 131302), start=0.24, at=0.14, dur=0.7, pitch=0.6, hp=150, lp=7000, fout=0.45, snap=True)] for s in (0.04,)], tilt=(0.6, 0.5))
# Pod landing: sheet steel tearing open as it bores in (35279 twice, a steel frame dragged), one clang inside that, then
# the pod's pressure let out. The tear leads: a hit alone sat as close to an ordinary hull hit as two of those do.
out("pod_land", [[L(F("h", 35279), dur=0.8, pitch=0.6 * p, hp=250, fout=0.3), L(F("h", 35279), at=0.28, dur=0.6, pitch=0.45 * p, hp=250, gain=-2, fout=0.3),
    L(S("steel frame dragged long 03"), start=2.0, dur=1.0, pitch=0.9 * p, hp=250, gain=-3, fin=0.03, fout=0.4), L(S("Metal_Sheets_Sledgehammer_Hit_02"), at=0.12, dur=0.5, pitch=0.7 * p, hp=200, gain=-5, fout=0.35, snap=True, notch=(108.0 * p,)),
    L(S("MECHHydr_Hydraulic Pressure Releasing"), start=2.6, at=0.95, dur=0.55, pitch=0.9, hp=400, gain=-9, fin=0.03, fout=0.4)] for p in (1.0, 0.88)], tilt=(0.5, 0.6))
# Docking spike: one narrow punch through plate, then a winch ratcheting the two ships together (454148).
out("spike_hit", [[L(F("bo", 614062), dur=0.35, pitch=0.7 * p, hp=220, lp=3500, fout=0.25, snap=True, notch=(202.0 * p, 798.0 * p, 818.0 * p)), L(F("ev", 386197), dur=0.3, pitch=0.6, hp=220, lp=3000, gain=-3, fout=0.2, snap=True),
    L(F("bo", 454148), start=2.3, at=0.3, dur=0.9, pitch=0.8 * p, hp=200, gain=-2, fin=0.02, fout=0.3)] for p in (1.0, 0.9)], tilt=(0.6, 0.6))
# Forcing a hatch from outside (loop while they work): a crowbar striking (443243, uneven by nature) and steel under strain.
out("hatch_force_loop", [[L(F("bo", 443243), start=0.0, dur=9.0, pitch=0.75, hp=200, gain=0, **BED),
    L(S("steel frame dragged long 03"), start=0.5, dur=9.0, pitch=0.8, hp=200, lp=4000, gain=-10, **BED)]], loop=True, tilt=(0.6, 0.5))
# Spacewalk. Out: the lock's air bursting out, then quiet. In: the latch, the lock filling, the inner latch.
out("eva_out", [[L(F("bo", 367125), dur=1.3, pitch=0.8, hp=250, lp=6000, fin=0.02, env=[(0, 1), (0.4, 0.5), (1.3, 0.0)])]], tilt=(0.6, 0.5))
out("eva_in", [[L(S("Exterior Metal Door Gate Bolt Latch 7"), dur=0.25, pitch=0.8, hp=200, notch=(256.0, 862.0), gain=-2, fout=0.1, snap=True),
    L(F("bo", 367125), at=0.15, dur=0.75, pitch=0.9, rev=True, hp=300, lp=5000, gain=-6, fin=0.15, fout=0.1),
    L(S("Metal_Barrel_Bolt_Lock_Loose_Handling_03"), start=1.2, at=0.88, dur=0.3, pitch=0.6, hp=200, fout=0.15, snap=True)]], tilt=(0.6, 0.5))
# Boarders arriving, as heard at the far end of the ship: the same takes with the top end gone (shelf -20 dB from 1.2 kHz)
# but held at a light volley's level, so a fight never masks them (vision; tools/cue_check.py guards it). at = loudest
# tenth of a second in the file; with the cue's level in Sfx.MIX it lands at -17.9 dB. Sfx.through_hull fades to these.
def far(name, takes, at):
    if ONLY and name + "_far" not in ONLY:
        return
    for i in range(takes):
        suf = "" if i == 0 else "~%d" % (i + 1)
        r = subprocess.run(["ffmpeg", "-v", "quiet", "-i", os.path.join(OUT, name + suf + ".wav"), "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"], capture_output=True)
        x = np.frombuffer(r.stdout, dtype=np.float32).astype(np.float64)
        q = (np.fft.rfftfreq(len(x), 1.0 / SR) / 1200.0) ** 4
        x = np.fft.irfft(np.fft.rfft(x) * np.sqrt((1 + 0.01 * q) / (1 + q)), len(x))
        w = int(0.1 * SR)
        for _ in range(6):
            x = limit(x * 10 ** ((at - 10 * np.log10(np.convolve(x ** 2, np.ones(w) / w, 'same').max() + 1e-12)) / 20), 10 ** (-1.0 / 20))
        write(name + "_far" + suf, x)
    print(name + "_far", takes)
far("pod_land", 2, -16.9)
far("spike_hit", 2, -13.9)
far("ship_ram", 3, -11.0)
far("ram_punch", 2, -13.9)
far("halberd_cut", 2, -11.9)
far("probe_land", 2, -11.9)
far("probe_pulse", 2, -11.9)
far("tele_in", 2, -13.9)
# ---- Rocks and folded space (vision 2026-12-23, wave B) --------------------------------------
# A shot stopped by an asteroid: one dry stone crack and a few chips, small and near. No metal, no blast under it.
out("rock_hit", [[L(S(src), start=s, dur=0.3, pitch=p, hp=300, fout=0.2, snap=True, notch=n), L(F("wb", 179365), start=c, at=0.07, dur=0.5, pitch=0.9, hp=400, gain=-9, fout=0.3)]
    for src, s, p, c, n in (("PM_RI_Source_92", 0.0, 0.9, 0.0, ()), ("PM_RI_Source_53", 0.0, 0.85, 4.2, ()), ("BC0297_stone_impact_015", 0.0, 0.7, 9.9, (2357.0,)), ("BC0297_stone_impact_041", 0.0, 0.75, 12.8, ()))], tilt=(0.6, 0.5))
# A ship running into an asteroid: a boulder dropped on stones, then rubble let go. Heavier and lower than a shot's crack.
out("rock_crash", [[L(S("boulder_impact_on_stones_14"), dur=0.8, pitch=0.75 * p, hp=110, fout=0.4, snap=True), L(S("Smash Rock On Debris"), start=s, at=0.05, dur=1.0, pitch=0.7 * p, hp=200, gain=-3, fout=0.5),
    L(S("rock tumble down debris long 06"), start=1.0, at=0.35, dur=1.4, pitch=0.8, hp=250, gain=-7, fin=0.1, fout=0.9)] for p, s in ((1.0, 0.0), (0.88, 1.5))], tilt=(0.6, 0.6))
# Two ships running into each other: a grind for an instant, plates crash, then two hulls drag along and tear. No shot
# starts with a grind, and none is that long.
out("ship_ram", [[L(F("rm", 592388), start=s, at=0.15, dur=1.1, pitch=0.62, hp=120, fin=0.02, fout=0.6, sat=4), L(F("rm", 703247), start=0.10, at=0.15, dur=1.3, pitch=0.7 + 0.08 * i, gain=-3, fout=0.8, sat=3),
    L(S("dry hard metal grind 09"), start=0.55 + 0.9 * i, at=0.0, dur=1.9, pitch=1.25, hp=1400, gain=-1, env=[(0, 0.03), (0.08, 0.12), (0.16, 1.0)], fout=0.9),
    L(S(g), start=gs, at=0.3, dur=2.2, pitch=1.7, hp=220, gain=-1, fin=0.15, fout=1.1)]
    for i, (s, g, gs) in enumerate(((0.08, "submarine deformation under pressure 07", 0.9), (0.84, "ship scraping its broadside 02", 13.3), (0.10, "ship scraping its broadside 02", 22.2)))], tilt=(0.6, 0.6))
# ==== hidden weapons, wave 2 (vision, 23 Dec) ==
W2 = lambda i: F("w2", i)
# Ram spike: one hard punch, then the ships grind as in any crash. Loud only in the ship that has the spike in it.
out("ram_punch", [[L(S("texture_heavy_impact_011"), dur=0.5, pitch=p, hp=170, env=CUT, fout=0.1, sat=8, snap=True)] for p in (0.85, 0.75)], tilt=(0.6, 0.7))
# Halberd: the arc strikes, then it saws through the hull as long as the sweep takes (Defs.HALBERD_SWEEP_TIME) and stops dead.
out("halberd_fire", [[L(W2(256915), start=s, dur=0.35, pitch=p, hp=200, fout=0.2, sat=6, snap=True), L(W2(362975), start=1.0 + i, dur=0.7, pitch=0.7, gain=-6, hp=400, fin=0.005, fout=0.25)]
    for i, (s, p) in enumerate(((0.75, 0.9), (5.25, 0.8)))], tilt=(0.5, 0.5))
# ... before that it winds up for Defs.HALBERD_WIND: a motor's contactor slams shut, a big drill run up by hand, and the whine of a camera flash charging in it.
WIND_ENV = [(0, 0.45), (0.15, 0.6), (2.9, 1.0), (3.0, 1.0)]
out("halberd_wind", [[L(F("w3", 807384), start=c, dur=0.25, pitch=0.8, gain=0, hp=220, fout=0.15), L(F("w3", 95562), start=d, dur=3.0, glide=(0.24, 1.15), hp=260, env=WIND_ENV, fin=0.01, fout=0.03),
    L(F("w3", 95562), start=5.7, dur=3.0, glide=(0.27, 1.0), gain=-3, hp=260, env=WIND_ENV, fin=0.01, fout=0.03),   # a second run of the same drill: no pitch stands out (all under +12 dB)
    L(F("w3", 842933), start=1.0, dur=3.0, glide=(0.22, 0.5), gain=-11, hp=400, env=WIND_ENV, fin=0.02, fout=0.03)] for d, c in ((11.4, 66.585), (11.6, 77.385))], tilt=(0.5, 0.3))
CUT_ENV = [(0, 0.5), (0.1, 0.9), (0.55, 1.0), (0.64, 0.0)]
out("halberd_cut", [[L(W2(386094), start=s, dur=0.66, pitch=0.62, hp=220, env=CUT_ENV, notch=()), L(S("hand sawing metal 2"), start=h, dur=0.66, pitch=0.7, gain=-2, hp=300, env=CUT_ENV), L(W2(396240), start=1.55 + i, dur=0.66, gain=-7, hp=800, env=CUT_ENV)]
    for i, (s, h) in enumerate(((0.95, 10.5), (9.6, 8.75)))], tilt=(0.5, 0.6))
# ... stopped by a shield: water on a hot plate, dull. No metal in it.
out("halberd_sizzle", [[L(S("water_dropped_on_electric_stove"), start=s, dur=0.75, pitch=0.5, hp=250, lp=2800, fin=0.15, fout=0.35)] for s in (0.05, 0.6)], tilt=(0.4, 0.5))
# Beam array: it catches, burns (rougher the hotter it gets: the two loops cross over with ship.array_heat), and goes out.
out("array_catch", [[L(S("torch_whoosh_20"), start=0.12, dur=0.6, pitch=1.1, hp=150, fout=0.3), L(W2(256915), start=2.38, at=0.05, dur=0.4, gain=-3, hp=300, lp=1500, fout=0.2)]], tilt=(0.5, 0.5))
out("array_loop", [[L(F("b", 453408), start=8.0, dur=4.0, pitch=0.6, hp=200, lp=4000), L(W2(362975), start=6.0, dur=4.0, pitch=0.45, notch=(5060.0,), hp=250, lp=4000, gain=-6)]], loop=True, peak=-5.0, tilt=(0.4, 0.5))
out("array_hot_loop", [[L(S("High Voltage Electric Arcs 2"), start=0.4, dur=4.0, pitch=0.8, hp=350, sat=8, notch=(96.0, 98.0, 144.0, 192.0, 239.0, 288.0, 338.0, 384.0)), L(W2(396240), start=0.2, dur=1.0, gain=-3, hp=400, sat=4), L(W2(396240), start=1.5, at=1.0, dur=2.8, gain=-3, hp=400, sat=4)]], loop=True, tilt=(0.4, 0.4))
out("array_off", [[L(S("sizzling_crackling_006"), start=1.3, dur=0.6, pitch=0.6, hp=300, fout=0.45), L(F("bk", 139970), start=1.38, dur=0.2, gain=-3, fout=0.1, snap=True)]], tilt=(0.4, 0.5))
# ... the ship it burns hears it eat the hull: a grinder in thick steel, dull.
out("array_eat_loop", [[L(W2(386094), start=6.0, dur=4.0, pitch=0.5, hp=220, lp=1500), L(S("dry hard metal grind 09"), start=0.8, dur=4.0, pitch=0.8, hp=200, lp=1800, gain=-6)]], loop=True, tilt=(0.4, 0.6))
# ... and when it bursts: the glass first, then the deep blast.
out("array_burst", [[L(S("Glass,Plate Glass,Thick"), start=0.35, dur=1.2, pitch=0.6, hp=300, lp=6000, env=[(0, 1.0), (0.05, 0.7), (0.1, 0.12), (0.2, 0.7), (1.2, 0.0)], fout=0.6, sat=4, snap=True), L(S("EFX EXT Mortar Explosion 08"), start=0.2, at=0.2, dur=1.6, pitch=0.7, gain=2, hp=60, fout=0.9, sat=5, snap=True)]], tilt=(0.6, 0.7))
# Demolition charge: flat, short, over at once. No boom under it, no tail: nothing like a reactor.
FLAT = [(0, 1.0), (0.06, 0.9), (0.12, 0.05), (0.3, 0.0)]
out("charge_bang", [[L(F("w2", 609588), dur=0.8, pitch=p, hp=170, env=FLAT, sat=8, snap=True), L(S("EFX EXT Mortar Explosion 08"), start=0.2, dur=0.8, pitch=1.3, gain=-4, hp=170, env=FLAT, snap=True)] for p in (0.5, 0.43)], tilt=(0.6, 0.6))
out("charge_tick", [[L(W2(112844), start=1.495, dur=0.12, pitch=1.15, hp=300, fout=0.06)]], peak=-2.5)   # a boarder must hear it at the far end too: over -19 dB
# ... armed: the same relay, higher and harder, thrown over and back, at the pace it has reached.
out("charge_armed", [[L(W2(112844), start=1.495, at=t, dur=0.06, pitch=1.8, hp=500, sat=14, fout=0.03) for t in (0.0, 0.06)]], peak=-2.5)
# ... defused: a bolt cutter goes through a bolt. The silence after it says the rest.
out("charge_defused", [[L(F("w3", 516591), dur=0.45, pitch=p, hp=200, env=[(0, 1.0), (0.12, 0.6), (0.25, 0.15), (0.45, 0.0)], sat=4, snap=True)] for p in (0.8, 0.72)], tilt=(0.4, 0.5))
# Hacking probe: a click and a small motor on its way; a clamp and a drill where it lands; relays chattering and the part
# running down each time it bites; a wrench and a snap when the crew tear it off.
DRILL = S("TOOLPowr_Drill Burst, Rev, Mechanical Tool, Electric,_Jake Fielding_Drill_22")
out("probe_launch", [[L(W2(384701), dur=0.12, hp=300, fout=0.06, snap=True), L(DRILL, start=s, at=0.12, dur=0.7, pitch=1.35, gain=-7, hp=500, lp=5000, fin=0.05, fout=0.4)] for s in (3.72, 5.35)], tilt=(0.4, 0.5))
out("probe_land", [[L(W2(181635), start=c, dur=0.3, pitch=0.7, hp=200, gain=2, fout=0.15, sat=6, snap=True), L(W2(181635), start=c, at=0.17, dur=0.25, pitch=0.6, hp=200, fout=0.12, sat=6, snap=True),
    L(DRILL, start=s, at=0.4, dur=0.75, pitch=0.72, hp=250, gain=-1, fin=0.03, fout=0.12)] for c, s in ((1.4, 3.0), (0.42, 3.5))], tilt=(0.5, 0.6))
CHATTER = [(0.0, 1.0), (0.10, 0.9), (0.15, 1.05), (0.22, 0.95), (0.26, 1.1), (0.33, 0.9), (0.37, 0.8)]
out("probe_pulse", [[L(W2(112844), start=1.495, at=t * k, dur=0.05, pitch=p * q, hp=200, fout=0.03) for t, p in CHATTER]
    + [L(S("Electric_Mower_Engine_Isolated"), start=3.0, at=0.42 * k, dur=1.2, pitch=0.9 * q, gain=-2, hp=200, env=[(0, 0.6), (0.3, 1.0), (1.2, 0.0)])] for k, q in ((1.0, 1.0), (1.15, 0.9))], tilt=(0.5, 0.6))
out("probe_off", [[L(W2(786899), start=s, dur=0.35, pitch=0.6, hp=250, lp=5000, gain=-2, fin=0.15, fout=0.05), L(S("MECHClik_Tools Metal Snapping"), start=t, at=0.34, dur=0.4, hp=150, gain=2, fout=0.2, sat=4, snap=True)] for s, t in ((2.35, 0.15), (5.75, 2.2))], tilt=(0.5, 0.5))
# Wormhole transit, for those aboard: wind drawn through a gap. It pulls harder and harder for the first half, lets go when
# the ship comes out (3.25 s, Galaxy.WORM_TRANSIT / 2) and falls away behind you.
WORM = [(0, 0.12), (1.5, 0.4), (3.1, 1.0), (3.4, 0.8), (4.6, 0.3), (6.5, 0.0)]
out("sp_worm_transit", [[L(S("Howl,Forceful,Tonal"), start=3.2, dur=6.5, pitch=0.8, hp=90, notch=(600.0, 740.0), fin=0.3, env=WORM),
    L(S("strong_hurricane blast 3"), start=20.0, dur=6.5, pitch=0.6, hp=150, lp=3000, gain=-3, fin=0.3, env=WORM),
    L(S("strong_hurricane blast 3"), start=52.0, at=3.2, dur=2.2, pitch=1.2, hp=500, gain=-5, fin=0.08, fout=1.8)]], tilt=(0.5, 0.6))
# Tangled space, through a throat: water, not wind. A drain gulping under water (hydrophone 422655), then the swirl closing.
out("sp_throat", [[L(F("wb", 422655), start=s, dur=1.1, pitch=0.6 * p, hp=130, fin=0.02, fout=0.4), L(S("Water-Swirled_M_012"), at=0.55, dur=1.5, pitch=0.7 * p, hp=150, gain=-3, fin=0.1, fout=0.9)]
    for s, p in ((10.1, 1.0), (13.0, 0.9))], tilt=(0.5, 0.6))
# ---- Weapons that switch off, burn and let the air out (vision 2026-12-23, weapons wave 1) ------
# EMP launch: a tube coughs (a canister's air let go), no rocket burn. Bombs: a heavy lever thrown, the same cough lower.
out("emp_launch", [[L(S("QuickAirReleaseSuckIn"), start=0.0, dur=0.6, pitch=0.55 * p, hp=130, lp=5000, fout=0.35, snap=True), L(F("st", 130153), start=0.04, at=0.0, dur=0.3, pitch=0.5 * p, hp=150, gain=-5, fout=0.15, snap=True)] for p in (1.0, 0.9)], tilt=(0.6, 0.5))
out("bomb_launch", [[L(S("Designed Mega Steam Lever"), start=0.0, dur=0.6, pitch=0.7 * p, hp=120, fout=0.3, snap=True), L(S("QuickAirReleaseSuckIn"), start=0.0, at=0.16, dur=0.6, pitch=0.4 * p, hp=120, lp=3500, gain=-3, fout=0.35, snap=True)] for p in (1.0, 0.88)], tilt=(0.6, 0.5))
# EMP and stun EMP hit: the same hard spark. EMP: a motor cut off, running down to nothing (327511, a real one switched off).
# Stun: the machines keep running but choke, on and off (the mower's motor, cut by hand), over a lamp that can't catch (484157).
SLAP = lambda p: [L(F("wv", 189630), dur=0.3, pitch=0.55 * p, hp=250, fout=0.2, snap=True), L(S("Electric_Arc_Reverberant_Shock_Long_05"), start=1.0, dur=0.3, pitch=0.8 * p, hp=250, gain=-5, fout=0.2)]
STUTTER = [(0.0, 0.0), (0.12, 0.0), (0.13, 1.0), (0.2, 1.0), (0.21, 0.0), (0.29, 0.0), (0.3, 1.0), (0.42, 1.0), (0.43, 0.0), (0.49, 0.0), (0.5, 1.0), (0.55, 1.0), (0.56, 0.0), (0.7, 0.0), (0.71, 0.9), (0.85, 0.9), (0.86, 0.0), (1.0, 0.0), (1.01, 0.7), (1.08, 0.7), (1.09, 0.0), (1.3, 0.0)]
out("emp_hit", [SLAP(p) + [L(F("wv", 327511), start=6.9, at=0.06, dur=1.9, pitch=0.66 * p, hp=200, gain=-2, fin=0.02, env=[(0, 1), (0.6, 0.7), (1.9, 0.0)])] for p in (1.0, 0.9)], tilt=(0.6, 0.6))
out("stun_hit", [SLAP(p) + [L(S("Electric_Mower_Engine_Isolated_running_turn_on_off"), start=1.8, dur=1.3, pitch=1.1 * p, hp=250, gain=-2, env=STUTTER), L(F("wv", 484157), start=0.45, at=0.2, dur=1.1, pitch=1.0 * p, hp=400, gain=-7, fout=0.3)] for p in (1.0, 0.9)], tilt=(0.6, 0.6))
# Ion hit: real high-voltage sparks (396470) crawling over the part, thinning out.
out("ion_hit", [[L(F("wv", 396470), start=s, dur=0.9, pitch=0.6, hp=300, env=[(0, 1), (0.18, 0.8), (0.2, 0.1), (0.3, 0.1), (0.31, 0.7), (0.4, 0.6), (0.42, 0.05), (0.58, 0.05), (0.59, 0.45), (0.7, 0.35), (0.9, 0)]), L(F("wv", 189630), dur=0.15, pitch=0.9, hp=400, gain=-4, fout=0.1, snap=True)] for s in (2.0, 6.0)], tilt=(0.6, 0.6))
# Fire bomb: a bottle breaks, the fire catches (a torch swung past the microphone, 483322).
out("fire_hit", [[L(S(g) if isinstance(g, str) else F("wv", g), start=gs, dur=0.7, pitch=0.8, hp=250, fout=0.4, snap=True), L(F("wv", 483322), start=s, at=0.18, dur=1.3, pitch=0.9, hp=130, gain=-1, fin=0.12, fout=0.7)] for g, gs, s in (("glass_bottle_smash_005", 0.0, 12.6), (118198, 0.3, 15.2))], tilt=(0.6, 0.6))
# Breach bomb: a drill bites, one dull blow, the air tears out. Escaping air is right here: it is a real breach.
out("breach_hit", [[L(F("wv", 455339), start=s, dur=0.28, pitch=0.5, hp=200, lp=2200, fout=0.04), L(S("Metal_Sheets_Sledgehammer_Hit_02"), at=0.26, dur=0.5, pitch=0.5 * p, hp=120, gain=0, fout=0.3, snap=True),
    L(S("Steam Blast,Tube or Pipe"), start=0.2, at=0.36, dur=1.5, pitch=0.7 * p, hp=300, gain=-3, fin=0.03, fout=1.1)] for s, p in ((13.3, 1.0), (15.6, 0.9))], tilt=(0.6, 0.6))
# Bomb ward: one clean dull clap (a big book slapped on the floor, 162356). 20 ms of quiet first: the engine fades a 3D
# sound in over its first few milliseconds, which would eat the clap.
out("ward_clap", [[L(F("wv", 162356), start=s, at=0.02, dur=0.45, pitch=p, hp=130, lp=6000, fout=0.3, snap=True)] for s, p in ((1.62, 0.75), (1.62, 0.84))], tilt=(0.6, 0.6))
far("emp_hit", 2, -11.9)
far("stun_hit", 2, -12.9)
far("ion_hit", 2, -21.9)
far("fire_hit", 2, -10.9)
far("breach_hit", 2, -11.9)
far("ward_clap", 2, -17.9)

# ---- strange warhead: the one death that takes sound away (vision 2026-12-23): a clear dry crack of ice, the cracks
# racing outward finer and faster, a breath drawn in through a chimney, cut off. The silence after it is the game's.
def _ICE(n=26, span=0.85):
    starts = (0.40, 0.55, 1.90, 2.50, 4.50, 4.62, 5.30)   # i_342546: single cracks
    v = []
    for k in range(n):
        u = 1.0 - (1.0 - k / n) ** 1.7   # wide apart first, then ever closer
        v.append(L(F("i", 342546), start=starts[k * 3 % 7], at=0.10 + span * u, dur=0.10 - 0.05 * u, pitch=0.8 + 1.1 * u, gain=-4 - 4 * u, hp=600, fout=0.04, snap=True))
    return v
out("strange_take", [[L(S("thick ice hits impacts debris bright 03"), start=0.0, dur=0.5, gain=4, hp=120, fout=0.3, snap=True), L(S("Ice,Impact,Medium,Slide_04"), start=0.18, dur=0.6, pitch=0.85, gain=0, hp=150, fout=0.35, snap=True)] + _ICE()
    + [L(F("i", 453850), start=0.4, at=0.62, dur=0.62, pitch=1.5, gain=-5, hp=130, lp=2500, fin=0.02, fout=0.012, env=[(0, 0.02), (0.3, 0.25), (0.55, 1.0), (0.62, 1.0)])]], tilt=(0.4, 0.5))
# ---- Respawn stations, taking a ship, locked doors (vision 2026-12-23) -----------------------
# Waking at a medbay: the bed's latch and its motor (a real hospital bed, 125300), then two feet on deck plate.
out("wake_medbay", [[L(F("st", 125300), start=b, dur=0.6, pitch=0.8, hp=200, fout=0.2, snap=True), L(F("st", 125300), start=9.25, at=0.25, dur=0.7, pitch=0.7, hp=200, gain=-8, fin=0.1, fout=0.3),
    L(F("st", 834029), start=1.09, at=0.95, dur=0.5, pitch=0.8, hp=100, gain=-3, fout=0.2, snap=True), L(F("st", 834029), start=1.58, at=1.4, dur=0.5, pitch=0.75, hp=100, gain=-4, fout=0.2, snap=True)] for b in (0.57, 3.24)], tilt=(0.6, 0.5))
# Waking at a clone cockpit: the tank drains (80932, water only, no hiss: hissing air means a leak), the seal gives, wet feet.
out("wake_clone", [[L(F("st", 80932), start=s, dur=1.5, pitch=0.6, hp=120, fin=0.02, fout=0.3), L(S("Exterior Metal Door Gate Bolt Latch 7"), at=1.4, dur=0.5, pitch=0.55, hp=150, gain=-3, notch=(176.0, 592.0), fout=0.3, snap=True),
    L(F("st", 834029), start=3.73, at=1.95, dur=0.4, pitch=0.7, hp=100, gain=-5, fout=0.2, snap=True)] for s in (1.95, 1.8)], tilt=(0.6, 0.5))
# The last three seconds of your own wait: one soft click each.
out("wake_tick", [[L(S("Levers_Sliders_233"), start=2.18, dur=0.15, pitch=1.0, hp=400, fout=0.08, snap=True)]], tilt=(0.6, 0.4))
# Taking a ship: one big breaker thrown (the game times them, quickening). Broken off: they all fall back. Taken: the ship
# spins up again (a server's fans, 520722); for those who lose it, the same fans run down.
def throw(at=0.0, p=1.0, k=130154, gain=0.0):   # a tank hatch slammed, a real circuit breaker in it (131599 is out: its page says "generated")
    return [L(S("tiger_ii_t29_var_sfx_hatch_close_slam_and_open_tracking_MKH60"), start=0.55, at=at, dur=0.75, pitch=0.8 * p, hp=130, gain=gain, fout=0.35, snap=True), L(F("st", k), start=0.04, at=at + 0.005, dur=0.4, pitch=0.6 * p, hp=250, gain=gain - 4, fout=0.1, snap=True)]
out("take_throw", [throw(0.0, p, k) for p, k in ((1.0, 130154), (0.94, 130153), (1.06, 130152), (0.97, 130152))], tilt=(0.6, 0.6))
out("take_drop", [sum([throw(t, p, 130153, g) for t, p, g in ((0.0, 0.95, 0), (0.09, 0.85, -1), (0.2, 0.75, -1), (0.33, 0.62, 0))], []) + [L(F("st", 520722), start=9.0, at=0.35, dur=1.2, pitch=0.8, hp=150, gain=-9, fin=0.05, fout=0.9)]], tilt=(0.6, 0.6))
out("ship_taken_good", [throw(0.0, 1.15) + [L(F("st", 520722), start=1.9, at=0.1, dur=2.4, pitch=1.5, hp=250, gain=-3, fin=0.1, fout=0.8, notch=(800.0, 2400.0, 3200.0))] + throw(0.45, 1.3, 130152, -2) + throw(0.75, 1.45, 130153, -1)], tilt=(0.6, 0.7))
out("ship_taken_bad", [throw(0.0, 0.7) + [L(F("st", 520722), start=7.0, at=0.1, dur=2.4, pitch=0.7, hp=100, lp=1500, gain=-3, fin=0.05, fout=1.4, notch=(272.0, 1488.0))] + throw(0.5, 0.55, 130153, -1)], tilt=(0.6, 0.3), peak=-4.0)
# Doors: the bolt shot home and drawn; a boarder prying at a bolted one (loop). The crowbar's strain leads there, its
# strikes lead on an outer hatch (hatch_force_loop), so the two are told apart at once.
out("door_bolt", [[L(S("Metal_Barrel_Bolt_Lock_Loose_Handling_03"), start=0.22, dur=0.3, pitch=0.6, hp=150, gain=-4, fout=0.1, snap=True), L(S("hotel_door_metal_deadbolt_unlock_02"), start=0.57, at=0.16, dur=0.6, pitch=0.6, hp=130, fout=0.25, snap=True)]], tilt=(0.6, 0.5))
out("door_unbolt", [[L(S("hotel_door_metal_deadbolt_unlock_02"), start=0.57, dur=0.45, pitch=0.8, hp=200, fout=0.2, snap=True), L(S("Metal_Barrel_Bolt_Lock_Loose_Handling_03"), start=0.58, at=0.14, dur=0.35, pitch=0.7, hp=200, gain=-4, fout=0.1, snap=True)]], tilt=(0.6, 0.5))
out("door_pry_loop", [[L(S("steel frame dragged long 03"), start=2.5, dur=8.0, pitch=1.15, hp=350, notch=(768.0, 1197.0), **BED), L(F("bo", 443243), start=0.9, dur=8.0, pitch=1.05, hp=350, gain=-7, **BED)]], loop=True, tilt=(0.6, 0.6))
far("take_throw", 4, -14.9)
far("take_drop", 1, -14.9)
# Your own ship's drive, heard only from aboard it: two gas burners, a dark one under every push (and alone while
# cruising) and a bright one that comes in as you push harder (scripts/combat/own_ship_sound.gd).
out("flight_low_loop", [[L(F("q", 243763), start=3.0, dur=6.4, pitch=0.9, hp=130, lp=1000)]], loop=True, peak=-6.0, tilt=(0.5, 0.4))
out("flight_high_loop", [[L(F("q", 778358), start=3.0, dur=6.0, pitch=0.8, hp=200, lp=4500)]], loop=True, peak=-6.0, tilt=(0.4, 0.5))
# The ship at rest around you, at your seat and (fuller) on foot: a ferry's engine heard from the stairs above it.
out("ship_hum_loop", [[L(F("q", 74915), start=6.0, dur=12.4, pitch=0.75, hp=120, lp=1600, notch=(198.0, 247.0, 296.0, 399.0, 645.0, 706.0, 797.0, 2231.0, 3198.0, 6396.0))]], loop=True, peak=-6.0, tilt=(0.5, 0.3))
# A wreck's reactor running hot: a generator's drone with its electric buzz on top. The game swells it with the light
# and raises its pitch over the last minute (combat_arena._hulk_hum).
out("hulk_hum_loop", [[L(F("pt", 536509), start=20.0, dur=6.0, pitch=1.2, hp=200, lp=3000, sat=6, notch=(656.0, 240.0, 120.0)), L(F("e", 675760), start=4.0, dur=6.0, pitch=0.35, gain=-6, hp=250, lp=2500, sat=4)]], loop=True, peak=-4.0, tilt=(0.4, 0.5))

# A watch drone has just seen you: its camera's motor slams round, runs up and locks. A real autofocus, old and clunky (116608),
# with a small servo (723999) in it. Over in 0.6 s: a second later it shoots.
AF = F("dt", 116608)
out("drone_turn", [[L(AF, start=c, dur=0.13, pitch=0.7, hp=180, gain=2, sat=10, fout=0.06, snap=True), L(AF, start=r, at=0.09, dur=0.34, glide=(0.65, g), hp=250, gain=-5.5, sat=6, fin=0.01, fout=0.02),
        L(F("dt", 723999), start=q, at=0.09, dur=0.34, glide=(0.3, 0.75), hp=300, gain=-8.5, fin=0.01, fout=0.02), L(AF, start=e, at=0.41, dur=0.16, pitch=1.1, hp=180, gain=2, sat=10, fout=0.1, snap=True)]
    for c, r, g, q, e in ((16.98, 2.44, 1.38, 10.2, 2.78), (2.78, 16.52, 1.4, 11.62, 16.98), (16.98, 16.6, 1.5, 12.0, 2.78))], tilt=(0.5, 0.5))

# ==== the last silent things (vision 2026-12-23) ===============================================
# Hand guns are air tools, never gunpowder or laser, so a ship's gun is never mistaken for one: five real nail guns.
NAIL = [(F("hg", 131304), 0.18, 1.0), (F("hg", 362329), 0.0, 1.05), (F("hg", 583574), 0.18, 1.0), (F("hg", 712890), 0.0, 0.95), (S("Impact Nail Gun 01 Single Shot Compressed Air"), 0.03, 0.9)]
def nail(f, t, p, sat):
    return [L(f, start=t, dur=0.28, pitch=p, hp=180, sat=sat, fout=0.15, snap=True), L(F("hg", 185515), dur=0.25, pitch=1.2, gain=-9, hp=800, fout=0.15, snap=True)]
out("hand_shot", [nail(f, t, p, sat) for (f, t, p), sat in zip(NAIL, (13, 3, 4, 11, 12))], tilt=(0.55, 0.6))
# A drone's is the same tool a quarter lower: a person or a machine, by ear.
out("hand_shot_drone", [nail(f, t, p * 0.72, sat) for (f, t, p), sat in zip(NAIL, (16, 2, 2))], tilt=(0.55, 0.6))
# Somebody dies aboard: a body and its gear fall on a steel deck. No voice, and the same for both sides.
BODY = S("RL_bodyfall_Dirt_M4_Close_Stereo_Hard_Impact_10")
out("crew_fall", [[L(BODY, dur=0.8, pitch=p, hp=110, sat=8, fout=0.3), L(S("foley_soldier_gear_equipment_metal_cloth_heavy"), at=0.02, dur=0.8, pitch=0.95, gain=-6, hp=250, fout=0.3),
    L(S("Throw_Metal_Thing"), start=1.0, at=0.03, dur=0.6, pitch=0.6, hp=150, lp=1600, gain=-11, fout=0.4)] for p in (0.9, 1.0)], tilt=(0.5, 0.5))
# A drone is beaten: a small machine snaps and its parts skid over the floor.
SNAP = S("MECHClik_Tools Metal Snapping")
out("drone_break", [[L(SNAP, start=t, dur=0.25, pitch=0.65, hp=200, sat=8, fout=0.1, snap=True), L(S("Throw_Metal_Thing"), start=1.0, at=0.1, dur=1.0, pitch=p, hp=350, gain=-3, sat=6, fout=0.4)]
    for t, p in ((4.38, 1.4), (4.36, 1.15))], tilt=(0.6, 0.6))
# A Zoltan dies: one spark of several thousand volts, no fire after it.
out("zoltan_burst", [[L(F("wk", 549878), start=6.64, dur=0.9, pitch=p, hp=1000, fout=0.3, snap=True)] for p in (1.0, 0.85)], tilt=(0.5, 0.3))
# A Crystal closes a room: stone dragged over stone, then the slab stands. When the 8 s are over the ice cracks and falls.
out("crystal_close", [[L(F("wk", 347391), start=t, dur=0.42, pitch=1.5, hp=250, sat=6, fin=0.03, fout=0.08), L(S("BC0297_stone_impact_041"), at=0.38, dur=0.9, pitch=p, hp=170, fout=0.3, snap=True)]
    for t, p in ((3.8, 0.75), (4.5, 0.7))], tilt=(0.6, 0.6))
out("crystal_open", [[L(S("Ice - HIT - Frozen Lake Surface - Impact - Break Through"), dur=0.9, pitch=p, hp=250, fout=0.3, snap=True), L(S("Crumbling Rock Slide_RBDII 07"), start=t, at=0.07, dur=1.1, pitch=1.3, gain=-8, hp=500, fout=0.6)]
    for t, p in ((0.4, 1.2), (1.0, 1.05))], tilt=(0.6, 0.6))
# A Lanius takes a room's air: winter wind drawn through the gaps of a window. Pitch and level follow the air that is left.
out("airless_loop", [[L(F("wk", 69512), start=144.7, dur=6.4, pitch=1.0, hp=350, lp=7000)]], loop=True, tilt=(0.5, 0.4))
# Spike plates break a ram's spike: one thick steel bar snaps and rings out.
out("spike_snap", [[L(SNAP, start=t, dur=0.3, pitch=0.7, hp=900, sat=10, fout=0.15, snap=True), L(S("Detuned Boing Spring_VS 06"), start=1.58, at=0.05, dur=0.9, pitch=0.6, hp=300, gain=-4, fout=0.4)]
    for t in (4.38, 4.36)], tilt=(0.4, 0.3))
# News: far away, somebody shoots at a field post of yours. One dull blow.
out("post_blow", [[L(S("explosion_far_distant_02"), dur=1.8, pitch=2.2, hp=250, fout=0.9, snap=True), L(S("Mounted on Metal Beam - DISTANT"), start=0.95, at=0.1, dur=1.6, pitch=0.9, hp=200, lp=1200, fin=0.05, fout=0.9)]], tilt=(0.5, 0.4))
# The same news about an Outpost: nearer the heart, heavier, longer.
out("base_blow", [[L(S("explosion_far_distant_02"), dur=2.0, pitch=1.7, hp=200, sat=8, fout=0.9, snap=True), L(S("Mounted on Metal Beam - DISTANT"), start=0.9, at=0.08, dur=2.0, pitch=0.7, hp=180, lp=1500, sat=6, gain=2, fout=1.0)]], tilt=(0.6, 0.5))
# The Outpost's Lookout has seen raiders at a gate: metal falls far off in a hall, twice. A softer relative of base_blow, without its explosion.
out("gate_seen", [[L(S("Fall_Metal_Thing_Distant"), dur=1.4, pitch=0.8, hp=260, sat=4, fout=0.4, snap=True)]], tilt=(0.6, 0.5))
# The strange warhead flies at your ship: dry ice shrieks on steel and then grinds on it, until it is stopped or hits.
out("strange_near", [[L(S("dry ice shriek - block of dry ice on thin metal plate 002"), start=1.45, dur=1.9, hp=250, sat=4, fin=0.02, fout=0.5)]], tilt=(0.4, 0.3))
out("strange_near_loop", [[L(S("Metal_Dry_Ice_Spoon_14"), start=0.4, dur=7.0, hp=250, sat=6, env=[(0.00, 1.8), (0.35, 1.4), (0.70, 1.0), (1.05, 1.2), (1.40, 3.4), (1.75, 2.0), (2.10, 1.8), (2.45, 2.5), (2.80, 5.1), (3.15, 7.6), (3.50, 5.6), (3.85, 4.0), (4.20, 2.3), (4.55, 2.6), (4.90, 2.1), (5.25, 2.1), (5.60, 2.1), (5.95, 1.4), (6.30, 1.4), (6.65, 1.3), (7.00, 2.1)])]], loop=True, tilt=(0.4, 0.3), peak=-2.0)
out("strange_top_loop", [[L(S("Metal_Dry_Ice_Spoon_14"), start=1.0, dur=6.0, pitch=1.2, hp=3000, sat=10, env=[(0.00, 1.0), (0.35, 1.2), (0.70, 3.6), (1.05, 1.7), (1.40, 1.9), (1.75, 3.9), (2.10, 7.2), (2.45, 5.1), (2.80, 3.1), (3.15, 2.3), (3.50, 2.1), (3.85, 2.1), (4.20, 2.0), (4.55, 1.4), (4.90, 1.3)])]], loop=True, tilt=(0.4, 0.3), peak=-2.0)
# Rockets are on their way to your ship: a wooden alarm rattle, three dry clacks.
out("rocket_rattle", [[L(F("b", 870838), start=1.33, dur=1.0, pitch=1.5, hp=250, lp=3000, sat=5, fout=0.12, snap=True)]], tilt=(0.6, 0.5))
# A hired crewmate comes aboard: the kit on their back, and two steps in boots.
out("mate_aboard", [[L(S("foley_soldier_gear_equipment_metal_cloth_heavy"), start=0.08, dur=0.5, pitch=0.9, hp=250, fout=0.2, sat=4, snap=True),
    L(S("FS Metal Soldier Walk N05"), at=0.42, dur=0.4, pitch=0.95, hp=200, gain=2, fout=0.2), L(S("FS Metal Soldier Walk N01"), at=0.86, dur=0.5, pitch=0.98, hp=200, fout=0.25)]], tilt=(0.5, 0.5), peak=-3.0)
# A black hole throws you: the hull is pulled long, and a rush.
out("sling_go", [[L(S("submarine deformation under pressure 07"), start=5.55, dur=1.4, hp=700, fin=0.01, fout=0.6), L(S("Shudder,Very Slow,Aftershock"), start=1.7, at=0.3, dur=1.5, gain=2, hp=250, fin=0.3, fout=0.7)]], tilt=(0.4, 0.4))
# Somebody searches for you: a real active sonar ping.
out("sonar_ping", [[L(F("wk", 12677), start=0.0, dur=1.9, hp=250, fout=0.7, snap=True)]], tilt=(0.3, 0.3))
# The air you breathe runs low: the suit's own two soft notes, for you alone (a microwave oven's key).
KEY = S("Microwave,Panasonic,The Genius,Keypad")
out("low_air", [[L(KEY, start=0.04, dur=0.14, pitch=0.5, hp=250, lp=3000, fin=0.01, fout=0.05, snap=True), L(KEY, start=0.04, at=0.2, dur=0.16, pitch=0.4, hp=250, lp=3000, fin=0.01, fout=0.08, snap=True)]])
# You are hit: a thump on the body and gear, over everything else in the room, because it means "move".
out("hand_hit", [[L(S(a), dur=0.35, pitch=p, hp=160, sat=4, fout=0.2, snap=True), L(F("hg", 276600), start=0.18, dur=0.3, pitch=0.9, gain=-3, hp=200, fout=0.2, snap=True)]
    for a, p in (("punch_grit_wet_impact_05", 1.1), ("punch_general_body_impact_03", 1.25), ("RL_bodyfall_Metal_Grid_M3_Close_Stereo_Hard_Impact_07", 0.9))], tilt=(0.65, 0.6))
# A teammate points at something: a double knock on a pipe.
out("ping", [[L(F("hg", 530216), start=4.75, dur=0.14, pitch=0.7, hp=250, lp=5000, gain=-3, fout=0.1, snap=True), L(F("hg", 530216), start=9.3, at=0.13, dur=0.3, pitch=0.85, hp=250, lp=5000, fout=0.24, snap=True)]], tilt=(0.6, 0.5))
# The ship you ordered is ready: the clamps spring open, the air lets go.
out("ship_ready", [[L(F("hg", 644245), start=0.75, dur=0.7, pitch=0.8, hp=130, fout=0.5, snap=True), L(F("hg", 644245), start=4.0, at=0.32, dur=0.7, pitch=0.9, hp=130, gain=-2, fout=0.5, snap=True),
        L(F("hg", 131302), start=0.33, at=0.5, dur=0.8, pitch=0.8, hp=300, lp=7000, gain=-5, fin=0.03, fout=0.5)]], tilt=(0.6, 0.6), peak=-5.0)

# ==== the big dangers of space (specs/sound-big-dangers-plan.md, passed by vision 24 Dec) =========
# The pulsar's beam is on its way to YOU: the zap of the far ticks (512471), lower, longer, driven.
out("beam_tick", [[L(F("e", 512471), dur=0.16, pitch=p, hp=260, sat=12, fout=0.08)] for p in (0.42, 0.45)], tilt=(0.5, 0.7))
# Into a magnetar's field: a fuse box thrown, then a big fan runs down. Out of it: thrown back in, short.
FUSE = F("dg", 352881); BOX = F("dg", 770481)
out("field_off", [[L(FUSE, start=t, dur=0.4, pitch=0.55, hp=180, sat=10, fout=0.25, snap=True), L(BOX, start=b, at=0.0, dur=0.4, pitch=0.6, hp=180, gain=-2, sat=6, fout=0.25, snap=True),
        L(F("dg", 271658), start=1.5, at=0.08, dur=1.5, glide=(0.75, 0.12), hp=200, gain=-9, sat=8, fin=0.04, fout=0.8)] for t, b in ((6.8, 9.2), (8.9, 5.35))], tilt=(0.5, 0.6))
out("field_on", [[L(BOX, start=b, dur=0.25, pitch=0.95, hp=220, sat=6, fout=0.12, snap=True), L(FUSE, start=t, at=0.13, dur=0.35, pitch=0.85, hp=220, sat=8, fout=0.2, snap=True),
        L(F("dg", 271658), start=1.5, at=0.1, dur=0.8, glide=(0.2, 0.8), hp=250, gain=-12, sat=8, fin=0.1, fout=0.35)] for t, b in ((4.2, 12.3), (0.0, 15.0))], tilt=(0.5, 0.6), peak=-6.0)
# The cepheid's light is ten seconds off, then on you: a photo flash charges, and fires. The Polaroid's own rasp (151799),
# run up; the big flash guns (148267) charge on one pure whistle, which nobody wants for eight seconds.
out("echo_charge", [[L(F("dg", 151799), start=0.95, dur=2.6, glide=(0.45, 0.95), hp=300, sat=8, env=[(0, 0.7), (2.2, 1.0), (2.6, 0.9)], fin=0.005, fout=0.12)]], tilt=(0.5, 0.6), peak=-3.0)
out("echo_flash", [[L(F("dg", 148267), start=t, dur=0.7, pitch=0.8, hp=700, sat=34, fout=0.4, snap=True), L(F("dg", 151799), start=0.88, dur=0.4, pitch=1.1, hp=900, gain=-3, sat=20, fout=0.25)] for t in (6.0, 14.4)], tilt=(0.5, 0.6))
# A flare, nova or eruption is about to burn YOU (no shade): the storm of sp_warn_rise, all wind, heard through a fight.
out("blast_rise", [[L(S("strong_hurricane blast 3"), start=30.0, dur=4.0, pitch=1.3, rev=True, hp=900, sat=16, env=[(0, 0.0), (0.5, 0.1), (2.0, 0.45), (4.0, 1.0)], fin=0.3, fout=0.03), L(S("Thunder_Rumble_Deep_Fienup_003"), start=2.0, dur=4.0, rev=True, hp=150, gain=-3, fin=0.05, fout=0.03)]], tilt=(0.5, 0.6), peak=-1.0)
# Your shield is going, and nobody aboard is hurt: high-voltage sparks, hissing. One voice for every place that does it.
out("shield_drain_loop", [[L(F("dg", 499690), start=22.0, dur=6.4, pitch=0.8, hp=500, lp=9000)]], loop=True, tilt=(0.6, 0.4), peak=-3.0)
# ==== mines and the saw =============================================================================
# A mine ahead: a metronome, quicker the nearer (MineArt times it). Dry wood and spring, nothing like a charge's relay.
out("mine_tick", [[L(F("dg", 164215), start=t, dur=0.2, pitch=1.5, hp=900, sat=26, fout=0.1, snap=True), L(F("dg", 164215), start=t, dur=0.2, pitch=2.2, hp=1500, sat=26, gain=-2, fout=0.1, snap=True)] for t in (9.0, 9.7)], tilt=(0.5, 0.6), peak=-1.0)
# A saw eats your hull (loop): an angle grinder in steel. Turning free: the same kind of machine, idling into the cut.
out("saw_cut_loop", [[L(F("dg", 347446), start=34.4, dur=5.6, pitch=0.8, hp=220, sat=6, notch=(275.0, 307.0, 345.0, 554.0, 624.0, 829.0, 1378.0, 1244.0, 1658.0, 415.0, 1518.0, 1933.0, 2213.0, 2277.0, 2557.0, 4829.0))]], loop=True, tilt=(0.5, 0.5))
out("saw_free_loop", [[L(F("dg", 512992), start=15.0, dur=5.0, pitch=0.9, hp=250, notch=(398.0, 786.0))]], loop=True, tilt=(0.5, 0.4), peak=-6.0)
# Your ship lays a mine: a push of air sends it off, and the bolt falls shut behind it.
out("mine_lay", [[L(F("dg", 475427), start=0.3, dur=0.5, pitch=0.8, hp=250, fin=0.005, fout=0.4), L(S("Metal_Barrel_Bolt_Lock_Loose_Handling_03"), start=0.22, at=0.16, dur=0.3, pitch=0.8, hp=180, gain=-2, fout=0.12, snap=True)]], tilt=(0.5, 0.5), peak=-3.0)
# Dust along your hull (the pilot's bed while flying through it): sand poured out, a little slowed.
SAND = dict(hp=420, lp=7000, notch=(264.0, 307.0, 350.0))
out("sp_dust_loop", [[L(F("dg", 627070), start=1.8, dur=5.6, pitch=0.7, **SAND), L(F("dg", 627070), start=55.8, dur=5.6, pitch=0.62, **SAND)]], loop=True, tilt=(0.5, 0.4), peak=-4.0)
# The grinder's rollers, idling and with somebody on the hook (GrinderArt speeds them up): a Heidelberg press at full run.
PRESS = "Printing Press,Fast"
out("grinder_loop", [[L(S(PRESS), start=8.0, dur=6.4, pitch=0.75, hp=150, lp=6000, notch=(383.0, 2176.0))]], loop=True, tilt=(0.5, 0.4), peak=-4.0)
# Something went in: the rollers bog down on it and tear through. No voice, no gore.
out("grinder_jam", [[L(S(PRESS), start=t, dur=1.0, glide=(1.0, 0.45), hp=150, sat=10, fin=0.25, fout=0.3, notch=(511.0, 2902.0)), L(F("dg", 139663), start=5.0, dur=1.1, pitch=1.3, hp=700, sat=8, gain=-1, fin=0.01, fout=0.4)] for t in (10.0, 24.0)], tilt=(0.6, 0.6))
# A ship cloaks: everything aboard runs down (a vacuum cleaner switched off) and its hiss goes with it. It comes back: a
# motor pulls up to speed over the crackle of a tube television coming on.
out("cloak_go", [[L(F("dg", 685765), start=5.5, dur=3.0, glide=(1.9, 0.7), hp=300, sat=12, gain=0, env=[(0, 0.5), (0.6, 0.7), (3.0, 1.0)], fin=0.05, fout=0.9), L(F("dg", 838726), start=8.3, dur=1.5, pitch=0.7, hp=900, lp=9000, gain=-6, fin=0.02, fout=1.2)]], tilt=(0.5, 0.6))
out("cloak_back", [[L(F("dg", 651941), start=0.42, dur=1.0, glide=(0.25, 0.9), hp=220, lp=7000, sat=10, gain=-2, env=[(0, 0.3), (0.7, 1.0), (1.0, 0.9)], notch=(6223.0,), fin=0.02, fout=0.3), L(F("dg", 616850), start=1.65, at=0.5, dur=0.5, hp=300, fin=0.002, fout=0.3)]], tilt=(0.5, 0.6))
# The same strain with you on the hook in a suit: at your own ear, so all rope and spring and no rumble. Three seconds to cut it.
out("line_strain_loop", [[L(S("heavy sheet metal low groan 13"), start=0.4, dur=3.9, pitch=1.3, hp=600, lp=8000, sat=16, gain=-3, **BED),
    L(S("Grinding_old_spring_breaking_alien_break_door_hinge"), dur=3.9, pitch=1.2, hp=900, lp=9000, sat=18, fin=0.02, fout=0.3, notch=(678.0, 1356.0, 2995.0, 3161.0, 6234.0))]], loop=True, tilt=(0.5, 0.6), peak=-1.0)
# ==== the antimatter warhead (specs/sound-warhead-plan.md, passed by vision 24 Dec) ================
# Its launcher's doors: the bomb bay doors of a B-17, driven open to a hard stop; the motor then holds them until it flies.
BAY = "Bomb_Bay_Doors_Close_Interior"
DOOR_HUM = (161.0, 215.0, 285.0, 151.0, 2390.0, 361.0, 484.0, 1130.0, 1297.0, 2234.0, 318.0, 646.0, 813.0, 969.0, 1453.0, 2083.0, 2595.0)
out("warhead_doors", [[L(S(BAY), start=0.62, dur=2.0, hp=160, sat=12, gain=-9, fin=0.01, fout=0.2, notch=DOOR_HUM), L(S(BAY), start=19.1, at=1.8, dur=0.7, hp=130, sat=12, fout=0.35, snap=True)]], tilt=(0.6, 0.7))
out("warhead_doors_loop", [[L(S(BAY), start=6.0, dur=7.0, hp=160, sat=10, notch=DOOR_HUM)]], loop=True, tilt=(0.5, 0.6), peak=-4.0)
# Away, and what bystanders hear of it in flight: a big weed burner, slowed.
out("warhead_away", [[L(F("wh", 244230), start=1.0, dur=2.6, glide=(0.95, 0.5), hp=110, sat=10, env=[(0, 1.0), (0.35, 0.7), (2.6, 0.25)], fin=0.004, fout=1.2)]], tilt=(0.6, 0.5))
out("warhead_burn_loop", [[L(F("wh", 244230), start=3.0, dur=7.0, pitch=0.6, hp=110, lp=3500)]], loop=True, tilt=(0.6, 0.4), peak=-4.0)
# It flies at YOU: the burner of a hot air balloon over your head. The second file is its top end, faded in as it nears (WarheadSound).
out("warhead_roar_loop", [[L(F("wh", 778358), start=12.5, dur=6.0, pitch=0.8, hp=180, lp=2500, sat=8, gain=-9), L(F("wh", 778358), start=12.5, dur=6.0, pitch=1.1, hp=4200, sat=14)]], loop=True, tilt=(0.5, 0.8), peak=-2.0)
out("warhead_roar_near_loop", [[L(F("wh", 778358), start=13.0, dur=5.0, pitch=1.25, hp=3000, sat=14)]], loop=True, tilt=(0.5, 0.7), peak=-2.0)
# Shot down, or a dud: its casing breaks. Dry steel and nothing after it.
out("warhead_crack", [[L(S("Metal_Plate_Hit_02_06"), dur=0.22, pitch=0.95, hp=700, sat=14, fout=0.18, snap=True), L(S("MECHClik_Tools Metal Snapping"), start=t, dur=0.35, pitch=0.7, hp=300, sat=12, at=0.05, fout=0.2, snap=True)] for t in (0.1, 2.35)], tilt=(0.6, 0.6))
# It goes off: dynamite in a mountain valley, with a large open-air blast under it. The second file is what a raised shield lets through.
for name, top in (("warhead_blast", None), ("warhead_blast_shield", 1100)):
    out(name, [[L(F("wh", 251401), dur=2.4, pitch=0.85, hp=45, lp=top, sat=9, gain=-2, fout=1.6, snap=True), L(F("wh", 251401), dur=0.5, pitch=1.0, hp=2200, lp=top and 3500, sat=16, gain=-2 if top is None else -10, fout=0.45, snap=True), L(S("explosion_outdoors_large_005"), dur=2.4, pitch=0.8, hp=45, lp=top, gain=-5, fout=1.8, snap=True)]], tilt=(0.6, 0.8), peak=-1.0)
# ==== work: mining (specs/sound-work-plan.md, passed by vision 24 Dec) =============================
# A machine doing it, heard where it is done; when it stops, the silence is the news. Quiet, never a warning.
# Rock: a pick hammer breaking up a street, with real grit running off. Hammering, so it is no saw. A wreck: a torch cutting through steel sheet, all hiss.
out("mine_rock_loop", [[L(F("wk", 337096), start=11.1, dur=4.9, pitch=1.08, hp=230), L(S("Scree Rock_RBD 06"), start=0.3, dur=4.9, pitch=0.7, hp=400, lp=5000, gain=-20, fin=0.1, fout=0.4)]], loop=True, peak=-4.0)
out("mine_metal_loop", [[L(F("wk", 386382), start=62.0, dur=6.6, pitch=0.9, hp=300)]], loop=True, tilt=(0.5, 0.4), peak=-4.0)
# The rock gives up a piece.
out("mine_piece", [[L(S("Debris Brick_RBD 02"), dur=0.7, pitch=0.8, hp=150, sat=6, fout=0.4, snap=True)],
    [L(S("Hit Rock Debris_RBD 02"), dur=0.8, pitch=0.8, hp=150, sat=6, fout=0.4, snap=True)],
    [L(S("stone_impact_041"), dur=0.8, pitch=0.8, hp=150, sat=6, fout=0.4, snap=True)]]
    + [[L(S(n), dur=0.8, pitch=0.8, hp=150, sat=6, fout=0.4, snap=True)] for n in ("Drop Rock On Rock Debris_RBD 03", "PM_SB_SOURCE_61", "stone_impact_hammer_015", "Rock Hit and Bounce Dirt", "PM_SB_SOURCE_16")], tilt=(0.5, 0.5))
# It comes aboard: stones shovelled into a bucket, an ammunition box set down.
out("bin_stone", [[L(F("wk", 212039), start=t, dur=0.5, pitch=0.65, hp=150, lp=4500, sat=26, fout=0.3)] for t in (0.78, 8.5, 12.0, 23.55)], tilt=(0.5, 0.4))
out("bin_metal", [[L(F("wk", 586544), start=t, dur=0.4, pitch=0.65, hp=150, lp=4500, sat=24, fout=0.28)] for t in (4.05, 9.45, 24.35, 36.85)], tilt=(0.5, 0.4))
# The hold is full: an old metal hatch falls shut, and its handle.
out("hold_full", [[L(F("wk", 488221), start=0.95, dur=0.32, pitch=0.8, hp=220, sat=10, gain=-3, fin=0.02, fout=0.05), L(F("wk", 586544), start=51.98, at=0.3, dur=0.6, pitch=0.7, hp=170, sat=26, fout=0.4, snap=True), L(F("wk", 488221), start=9.95, dur=0.5, at=0.32, pitch=0.8, hp=170, sat=16, gain=-2, fout=0.3), L(F("wk", 586544), start=28.4, at=0.72, dur=0.45, pitch=0.85, hp=250, sat=22, gain=-3, fout=0.3, snap=True)]], tilt=(0.6, 0.6))
# ==== work: dock and yard (step B) ================================================================
# The dock's arm: a forklift's lifting arm. Out: its latch lets go, the arm runs. In: the arm runs lower and folds with two clacks.
ARM = F("wk", 221925)
out("dock_out", [[L(ARM, start=36.36, dur=0.35, hp=180, fout=0.2, snap=True), L(ARM, start=25.6, at=0.1, dur=2.0, pitch=1.15, hp=200, gain=-3, fin=0.15, fout=0.5)]], tilt=(0.5, 0.5))
out("dock_in", [[L(ARM, start=36.36, dur=0.3, pitch=0.8, hp=180, fout=0.15, snap=True, gain=-3), L(ARM, start=13.4, at=0.1, dur=1.5, pitch=0.85, hp=200, gain=-4, fin=0.15, fout=0.3), L(ARM, start=21.85, at=1.6, dur=0.6, hp=180, fout=0.4)]], tilt=(0.5, 0.5))
# At the dock: the conveyor of a parcel centre, the arm at work over it.
out("dock_work_loop", [[L(F("wk", 519027), start=78.0, dur=9.4, pitch=0.75, hp=180, lp=6500), L(ARM, start=5.0, dur=9.4, hp=300, gain=-18)]], loop=True, peak=-4.0)
# The yard prints: a heavy steam hammer's strokes, one every 2.02 s, over a press running at half speed (its own beat is 1.01 s). Done: one last stroke, slower, its steam let off.
YARD = F("wk", 609759)
out("yard_loop", [[L(F("wk", 209219), start=4.0, dur=8.48, pitch=0.5, hp=150, gain=-15)] + [L(YARD, start=t, at=0.15 + 2.02 * k, dur=1.5, hp=130, sat=8, fin=0.03, fout=0.7) for k, t in enumerate((14.32, 17.95, 28.13, 36.72))]], loop=True, tilt=(0.5, 0.5), peak=-3.0)
out("yard_done", [[L(YARD, start=28.38, dur=2.4, pitch=0.72, hp=110, sat=10, fin=0.01, fout=1.4)]], tilt=(0.5, 0.5))
# ==== v0.20: what was still silent (24 Dec) =======================================================
# A warhead is lowered into its launcher: a chain hoist runs, then a heavy steel lid falls shut.
out("warhead_load", [[L(S("gear_chain_element_start_stop_014"), dur=1.25, pitch=0.8, hp=160, gain=-5, fin=0.02, fout=0.1), L(S("bearproof_trashcan_metal_open_close_10"), start=6.0, at=1.2, dur=0.9, pitch=0.85, hp=150, sat=10, fout=0.5, snap=True)]], tilt=(0.5, 0.5))
# A shot is refused: one small lever that does nothing.
out("dry_click", [[L(S("steampunk_mechanical_mechanism_metal_039_03"), start=t, dur=0.09, hp=300, fout=0.05, snap=False)] for t in (0.205,)], tilt=(0.5, 0.5))
# A wave goes through the whole hull (two black holes merged, a supernova's shock front): a big steel sheet bends and swings back.
out("hull_wave", [[L(S("Metal_Large_Sheet_Oscillating_19"), start=0.05, dur=2.8, pitch=0.75, hp=130, sat=10, fout=1.2)]], tilt=(0.5, 0.6))
# ==== v0.21: the end of a match, the Core's last seconds, people at an empty ship (25 Dec) ==========
# Your team wins: one long blast of a cruise liner's horn as it leaves a harbour, and the harbour answering.
out("match_win", [[L(F("v21", 352374), start=12.17, dur=11.0, hp=100, fin=0.01, fout=4.5)]], tilt=(0.4, 0.4), peak=-2.0)
# Your team is out: a 400 kW generator is shut down and turns out, lower and lower (nobody can take it for the horn).
out("match_lost", [[L(F("v21", 169940), start=56.8, dur=9.6, glide=(0.95, 0.3), hp=110, env=[(0, 1.0), (1.5, 1.0), (6.0, 3.2), (9.6, 3.2)], fin=0.05, fout=2.5)]], tilt=(0.4, 0.4), peak=-2.0)
# The Core's last seconds: its shell cracks, the metal that breaks at the end (core_break).
CRK = S("dry rusty metal impact with collapse 08")
out("core_crack", [[L(CRK, start=s, dur=0.5, pitch=p, hp=250, lp=2500, fout=0.3, sat=14, snap=True)] for s, p in ((1.33, 0.5), (2.61, 0.5), (1.33, 0.6))], tilt=(0.6, 0.6), peak=-1.5)
# Out through a hole: a foot drags over the steel edge and pushes off. In again: two feet land on the deck plates.
out("step_out", [[L(S("Metal Plate Slide Barefoot Male - 11"), dur=0.45, pitch=0.7, hp=200, fout=0.2, sat=6, snap=True), L(S("Metal Plate Jump Barefoot Male - 17"), start=0.17, at=0.4, dur=0.4, pitch=0.7, hp=180, gain=-2, fout=0.2, sat=6, snap=True)]], tilt=(0.5, 0.5), peak=-3.0)
out("step_in", [[L(S("Metal Plate Land Barefoot Male - 1"), dur=0.5, pitch=0.62, hp=170, lp=5000, fout=0.3, sat=6, snap=True), L(S("Metal Board Land Barefoot Male - 1"), at=0.24, dur=0.4, pitch=0.7, hp=170, gain=-3, fout=0.25, sat=6, snap=True)]], tilt=(0.5, 0.5), peak=-3.0)
# The control room looks from another gun: a panel breaker, thrown once.
out("view_moves", [[L(S("Switch,ElectricalPanelBreaker,On"), dur=0.3, pitch=0.75, hp=250, fout=0.2, snap=True)]], tilt=(0.5, 0.5), peak=-3.0)
# A crewmate walks: boots on a steel deck, a person's (G, 29 Dec: crewmates are people).
BOOT = lambda n: S("FS Metal Soldier Walk N0%d" % n)
out("mate_step", [[L(BOOT(n), dur=0.3, pitch=p, hp=250, fout=0.15, sat=4, snap=True)] for n, p in ((1, 1.12), (5, 1.08), (1, 1.04), (5, 1.16))], tilt=(0.4, 0.5), peak=-3.0)
# Another player walks: the same boots, a heavier person in a suit.
out("player_step", [[L(BOOT(n), dur=0.34, pitch=p, hp=190, lp=3000, fout=0.17, sat=4, snap=True)] for n, p in ((1, 0.9), (5, 0.87), (1, 0.94), (5, 0.92))], tilt=(0.4, 0.5), peak=-3.0)
# Goods drift out of a broken cargo bay and knock along the hull outside.
BOX = lambda k: S("Metal Tackle Box " + k)
out("spill_knock", [[L(BOX("From Metal Bucket, 03"), at=0.27, dur=0.4, pitch=0.7, hp=180, lp=3500, fout=0.2, snap=True), L(BOX("Onto Wood Table, 01"), start=0.58, at=0.0, dur=0.4, pitch=1.1, hp=180, lp=3500, fout=0.2, snap=True),
    L(BOX("From Metal Bucket, 01"), start=0.3, at=0.46, dur=0.4, pitch=0.75, hp=180, lp=3500, gain=4, fout=0.2, snap=True), L(BOX("From Metal Bucket, 03"), at=0.83, dur=0.4, pitch=0.6, hp=180, lp=2500, gain=-6, fout=0.25, snap=True)]], tilt=(0.5, 0.5), peak=-3.0)
# ==== v0.21: places and a gun that bears again (28 Dec) =============================================
# Your gun bears again while you are up: a tank's turret from inside its hull, a short run and the stop.
out("gun_mount", [[L(S("WR_INT_Turret Movements_Short_Troop Area POV_Mono"), start=16.25, dur=0.8, pitch=0.9, hp=220, fin=0.02, fout=0.2)]], tilt=(0.5, 0.5), peak=-3.0)
# Small stones on the hull in a belt: hail on a car's roof, from inside, each stone alone and lower.
HAIL = F("v22", 849019)
out("sp_hull_stone", [[L(HAIL, start=t - 0.03, dur=0.2, pitch=p, hp=260, lp=7000, fin=0.003, fout=0.14)] for t, p in ((8.32, 0.7), (109.21, 0.65), (43.74, 0.7), (115.40, 0.6), (49.49, 0.7), (25.86, 0.6), (16.35, 0.65), (66.07, 0.6))], tilt=(0.4, 0.5), peak=-6.0)
# The broken planet: a rock slide on a mountain, slow and low, and big falls dull with distance.
SLIDE = F("v22", 500638)
out("sp_broken_loop", [[L(SLIDE, start=3.0, dur=24.0, pitch=0.5, hp=170, lp=2500, sat=16, fin=0.1, fout=0.1), L(SLIDE, start=5.0, dur=24.0, pitch=0.38, hp=170, lp=2500, sat=18, gain=-1, fin=0.1, fout=0.1)]], loop=True, tilt=(0.4, 0.4), peak=-4.0)
FALL = F("v22", 381645); FALL2 = F("v22", 389303)
out("sp_broken_crack", [[L(x, start=t, dur=2.8, pitch=p, hp=170, lp=900, fin=0.06, fout=1.6)] for x, t, p in ((FALL, 20.08, 0.5), (FALL, 28.02, 0.5), (FALL2, 0.22, 0.45), (FALL2, 6.8, 0.45))], tilt=(0.5, 0.4), peak=-3.0)

# ==== v0.21: the field post and the fabricator (28 Dec, specs/sound-posts-fabricator-plan.md) ==========
# The kit comes aboard: a heavy steel box set down on one edge, then on the other.
out("kit_aboard", [[L(F("v22", 509464), start=1.95, dur=0.5, pitch=0.7, hp=190, fout=0.25, sat=6, snap=True), L(F("v22", 509464), start=8.75, at=0.28, dur=0.6, pitch=0.65, hp=190, gain=-2, fout=0.4, sat=6, snap=True)]], tilt=(0.5, 0.5), peak=-3.0)
# A field post unfolds: the hydraulic pump that drives out a steel ramp.
out("post_unfold_loop", [[L(F("v22", 784981), start=1.3, dur=3.6, pitch=0.8, hp=160, fin=0.2, fout=0.2, notch=(857.0, 840.0, 770.0))]], loop=True, tilt=(0.4, 0.4))
# One more part of it stands: the stop at the end of a scissor lift's travel.
out("post_part", [[L(F("v22", 637811), start=t - 0.05, dur=0.45, pitch=p, hp=180, fout=0.3, sat=6, snap=True)] for t, p in ((5.08, 0.9), (9.72, 0.9), (49.46, 0.9), (61.16, 0.95))], tilt=(0.5, 0.5), peak=-3.0)
# It stands: the masts of a fork stacker come down on their stops, twice, the second time for good.
out("post_stands", [[L(F("v22", 877385), start=22.42, dur=0.5, pitch=0.9, hp=100, gain=-5, fout=0.3, snap=True), L(F("v22", 877385), start=20.56, at=0.45, dur=1.3, pitch=0.7, hp=100, fout=0.9, snap=True)]], tilt=(0.4, 0.4), peak=-3.0)
# The fabricator's press: one stroke of a hydraulic press, in time with the head you see come down.
out("fab_press", [[L(F("v22", 866648), start=t, dur=0.75, pitch=1.0, hp=200, fin=0.02, fout=0.45)] for t in (6.9, 19.26)], tilt=(0.5, 0.5), peak=-3.0)
# It is ready: the steel tray of an old till slides out to its stop.
out("fab_ready", [[L(F("v22", 217173), start=16.5, dur=1.35, pitch=0.8, hp=180, fout=0.4)]], tilt=(0.5, 0.5), peak=-3.0)
# What a gun or the machine takes is switched: the bolt of an old rifle, back and home.
out("load_switch", [[L(F("v22", 267895), start=2.12, dur=0.35, pitch=0.7, hp=220, fin=0.01, fout=0.12)]], tilt=(0.5, 0.5), peak=-3.0)
# A plate is bolted on: an air impact wrench, two bursts.
out("plate_bolt", [[L(F("v22", 349398), start=t, dur=0.3, pitch=0.85, hp=200, fout=0.08), L(F("v22", 349398), start=t + 0.32, at=0.42, dur=0.45, pitch=0.8, hp=200, fout=0.12)] for t in (0.02, 4.42)], tilt=(0.5, 0.5), peak=-3.0)
# Your field post falls silent: a hydraulic press is switched off under load and stops dead.
out("post_silent", [[L(F("v22", 866648), start=24.3, dur=2.6, pitch=0.75, hp=110, fin=0.02, fout=0.5)]], tilt=(0.4, 0.4), peak=-3.0)
# The last warning before your ship is lost (NearEnd's plate): the stall horn of a real light aeroplane, two blasts.
out("alert_end", [[L(S("Beechcraft Baron 58 - t12"), start=12.0, at=t, dur=d, hp=250, lp=5000, fin=0.004, fout=0.05) for t, d in ((0.0, 0.26), (0.36, 0.5))]], tilt=(0.5, 0.5))
# ==== after v0.21: a friend stands at your station and wants it (28 Dec) ============================
# Knuckles on a metal door, one quick knocking. A tap on the hull (damage) is one dull blow, this is two light ones.
out("seat_knock", [[L(F("v22", 661640), start=0.17, dur=0.42, pitch=1.25, hp=600, fout=0.12, snap=True)]], tilt=(0.5, 0.5))
# A deal is done (bought, sold, ordered, hired): a big box of goods is set down.
out("deal_done", [[L(S("Big Cardboard Box Impact_ 02"), start=0.24, dur=0.4, hp=260, fout=0.12)]], tilt=(0.5, 0.5))
# A ship of your team is lost: one stroke of a real ship's bell, lower than it is.
out("ship_bell", [[L(F("v22", 353233), start=0.08, dur=2.6, pitch=0.6, hp=220, fout=1.2, snap=True)]], tilt=(0.5, 0.5))
# Armed enemies close in on you in peace: a wooden ratchet, two quick turns, the old gas alarm of the trenches.
out("closing", [[L(F("n", 375708), start=0.55, dur=0.38, pitch=0.66, hp=300, sat=8, fout=0.06, snap=True), L(F("n", 375708), start=1.02, dur=0.5, pitch=0.7, hp=300, sat=8, at=0.46, fout=0.12)]], tilt=(0.4, 0.2))
# A crewmate asks you for something: the buzzer inside an old office telephone, two short calls.
out("crew_call", [[L(F("call", 763483), start=0.565, dur=0.15, pitch=0.75, hp=300, fin=0.004, fout=0.02), L(F("call", 763483), start=2.575, dur=0.26, pitch=0.75, at=0.25, hp=300, fin=0.004, fout=0.04)]], tilt=(0.5, 0.5))
# A mended part works again: an electric mower is switched on and its motor runs up.
out("works_again", [[L(S("Electric_Mower_Engine_Isolated_running_turn_on_off"), start=0.05, dur=1.1, pitch=1.6, hp=240, sat=8, fout=0.3, snap=True, env=[(0, 0.3), (0.06, 0.3), (0.14, 1.0), (1.1, 1.0)])]], tilt=(0.5, 0.5))
# Your shield is back: a real switch closes and the current behind it holds.
out("shield_back", [[L(S("Electric, Switch ON OFF, power, turn-on, medium frequency"), start=0.08, dur=1.1, pitch=1.45, hp=220, sat=6, fout=0.45, snap=True, env=[(0, 0.35), (0.07, 0.35), (0.16, 1.0), (1.1, 1.0)])]], tilt=(0.5, 0.5))
# ==== after v0.21: a saw's arm is shot off (28 Dec, specs/saw-look-plan.md) ==========================
# Its disc comes off the axle and sails away: metal lets go (a hubcap), and the free saw's own whirr falls and thins out.
out("saw_disc_off", [[L(S("EFX INT Metal Impact Hubcap Rolling Ring Out 03 C"), dur=0.5, pitch=p, hp=220, fout=0.35, sat=6, snap=True), L(F("dg", 512992), start=15.0, at=0.06, dur=1.5, glide=(0.95, 0.32), hp=250, gain=-3, env=[(0, 1.0), (0.5, 0.9), (1.5, 0.15)], fin=0.02, fout=0.4, notch=(398.0,))] for p in (1.0, 0.92)], tilt=(0.4, 0.5), peak=-3.0)
# An enemy ship is beaten and stays behind as a wreck: its machines run down (a vacuum cleaner switched off, slower and slower).
OFFM = F("v22", 207321) + "#L"
out("wreck_down", [[L(OFFM, start=0.3, dur=2.8, glide=(1.1, 0.38), hp=230, sat=8, fin=0.01, fout=0.9)]], tilt=(0.4, 0.4), peak=-1.5)
# Your lock on a target is gone and you did not let go: a breaker drops out, softly.
out("lock_off", [[L(F("v22", 829850), dur=0.3, pitch=0.7, hp=220, lp=3500, fout=0.2, snap=True)]], tilt=(0.5, 0.5), peak=-3.0)
# A star turns to strange matter: the ice of a whole lake breaks (the same matter as the strange warhead's ice, far bigger).
out("sp_star_turns", [[L(F("lake", 737896), start=43.74, dur=4.2, pitch=0.65, hp=230, fin=0.03, fout=1.2)]], tilt=(0.5, 0.5), peak=-1.0)
# ... and as the system begins to turn: hair cracks in the same ice, high and thin, minutes before it breaks.
out("sp_star_begins", [[L(F("lake", 737896), start=29.63, dur=1.7, pitch=0.8, hp=230, fin=0.01, fout=0.5, sat=6)]], tilt=(0.5, 0.5), peak=-3.0)
# A flare star's ash rolls over you: a dune's sand that flows and flows. It hurts nobody, so it is wide and soft beside the grit of sp_dust_loop.
out("sp_ash_loop", [[L(F("ash", 825860), start=4.0, dur=11.0, pitch=0.8, hp=220, lp=2600, **BED)]], loop=True, tilt=(0.5, 0.5), peak=-4.0)
# A watch or mending drone drives by on its wheels: an empty steel cart on a concrete floor, made smaller.
out("drone_roll_loop", [[L(F("roll", 877756), start=13.0, dur=1.9, pitch=1.6, hp=600, fin=0.02, fout=0.02)]], loop=True, tilt=(0.4, 0.5), peak=-3.0)
# The shutters over an Outpost's vault land: the steel door of a real prison cell slams, slower and bigger than it is.
# (Its first moment has no low end: nobody may take it for a Core set down or a gun. The weight comes right after.)
out("vault_shut", [[L(F("vlt", 214234), start=2.9, dur=1.9, pitch=0.66, hp=420, fout=1.0, snap=True),
    L(F("vlt", 214234), start=10.52, at=0.14, dur=1.35, pitch=0.66, hp=110, lp=500, fin=0.1, gain=2, fout=0.9)]], tilt=(0.4, 0.5))
# A sleeping star wakes: a steel gong 80 cm wide rubbed with a soft mallet until it sings, an Indian shruti box's warm
# fifth on the gong's own notes, and under them the roar of a balloon's burner. No blow anywhere.
SHR, GNG, BRN = F("wk", 788403), F("wk", 853654), F("wk", 778358)
out("sp_wake_swell", [[L(GNG, start=43.5, dur=7.6, pitch=1.5, hp=190, fin=2.2, fout=3.0),
    L(SHR, start=12.0, dur=7.6, pitch=1.09, hp=190, gain=-5, fin=3.2, fout=3.2),
    L(BRN, start=13.4, dur=7.0, pitch=0.8, hp=700, lp=9000, gain=-9, fin=0.4, fout=3.0)]], tilt=(0.4, 0.4), peak=-2.0)
# The seconds before it (WakeStar.COUNT, 25), only near it: the same shruti box, its tone climbs into the swell's.
out("sp_wake_count", [[L(SHR, start=7.2, dur=25.7, glide=(0.55, 1.09), hp=190, lp=360, fin=0.6, fout=0.8, env=[(0, 0.13), (8, 0.3), (17, 0.62), (24.5, 1.0), (25.7, 1.0)])]], tilt=(0.4, 0.4), peak=-2.0)

# ---- v0.24: the dock, the roof guns, the tractor (specs/sound-v024-plan.md) ---------------------
# The yard takes the old rooms off your ship: a scrapyard's magnet crane grips a load of steel and lifts it.
out("yard_lift", [[L(F("ev", 529698), start=71.75, dur=2.2, pitch=0.72, hp=180, fin=0.01, fout=1.2)]], tilt=(0.4, 0.5))
# A roof gun has a hard shell again: a mortar shell slides home, and a steel bolt shuts behind it.
out("shell_home", [[L(F("ev", 854481), dur=0.6, pitch=0.8, hp=220, sat=14, fout=0.12), L(S("Metal_Barrel_Bolt_Lock_Loose_Handling_03"), start=1.2, at=0.62, dur=0.3, pitch=0.6, hp=220, gain=-3, fout=0.15, snap=True)]], tilt=(0.5, 0.5))
# A tractor lets go: a crossbow let loose, slowed, and long steel strings under load that swing free. The opposite of the clamp that took you.
out("tractor_free", [[L(S("crossbow1,carbonbolt,atbow"), dur=0.6, pitch=0.42, hp=190, lp=1500, sat=8, fout=0.7, snap=True),
    L(S("piano 1805 gesture strings impact heavy metal bar 02"), start=0.0, at=0.03, dur=1.2, pitch=0.8, hp=200, lp=3500, gain=-5, fout=0.9, snap=True)]], tilt=(0.5, 0.5))

# ---- v0.25: the reward at the dock (specs/sound-reward-plan.md) ---------------------------------
# A crate from your hold is set down in the Outpost: a full steel toolbox set down on a floor, made bigger and duller. The last one is fuller.
BOX = S("Metal Hit Sweeteners Library/Toolbox - DROP")
out("crate_down", [[L(BOX, start=t, dur=0.42, pitch=0.7, hp=170, lp=3200, fout=0.25)] for t in (0.10, 3.62, 5.32, 7.24, 8.90, 12.38, 15.86)], tilt=(0.4, 0.4), peak=-3.0)
out("crate_last", [[L(BOX, start=t, dur=0.75, pitch=0.55, hp=140, lp=3200, sat=4, fout=0.45)] for t in (1.89, 14.13)], tilt=(0.4, 0.4), peak=-3.0)
# A part of the ship your team saves for is paid: a steel bar slides back into its steel stand, slowed. It must not ring: no slot machine.
GYMB = S("Barbell steel bar, place back in metal stand")
out("part_paid", [[L(GYMB, start=t, dur=0.42, pitch=0.6, hp=190, lp=4200, sat=6, fin=0.05, fout=0.22)] for t in (1.10, 4.12, 8.24, 11.46, 16.61, 20.05)], tilt=(0.4, 0.4), peak=-3.0)
# ... and the whole ship is paid: a tank's hatch falls shut.
out("ship_paid", [[L(S("Cromwell_t9_Var_SFX_Loaders_Hatch"), start=1.13, dur=1.0, pitch=0.85, hp=130, sat=5, fout=0.5)]], tilt=(0.5, 0.5), peak=-3.0)
# Your dock has you: a hard case set down, slow and dull, one soft clack.
out("dock_has", [[L(S("OBJLug_CaseDown_Concrete12"), start=0.02, dur=0.35, pitch=0.6, hp=170, lp=900, sat=6, fout=0.25, fin=0.012)]], tilt=(0.5, 0.5), peak=-3.0)
