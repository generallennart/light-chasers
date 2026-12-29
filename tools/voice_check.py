#!/usr/bin/env python3
"""Every line written in docs/hud-voice.md must still exist in the code.

Takes each `line` of the doc, cuts it at the parts that change (numbers, names,
key caps, example names) and looks for the fixed words in the game's string literals. Prints
the lines whose words are gone. A line may be left out only in
docs/hud-voice-allow.txt, one per row with its reason after a tab. The rules
at the top are grammar, not lines; a table row marked "not built" waits.

    python3 tools/voice_check.py [--list]
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
DOC = ROOT / "docs" / "hud-voice.md"
ALLOW = ROOT / "docs" / "hud-voice-allow.txt"
LITERAL = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
MIN_RUN = 3
# Names and stand-ins the doc uses inside its examples.
EXAMPLE = re.compile(r"\b(Cleo|Dan|Corlo b|Corlo|Zandra|Vasni|Lony|Anna's|Ben's|reason|tl;dr)\b", re.I)
FORMAT = re.compile(r"%[-+0-9.]*[sdf]|\{\w*\}")


def norm(s):
    s = s.replace("\\n", " ").replace("\\t", " ").replace('\\"', '"')
    return re.sub(r"\s+", " ", re.sub(r"[^\w%'&]+", " ", s)).strip().lower()


def code_strings():
    """The words of every literal; a format hole splits it."""
    out = set()
    for d in ("scripts", "assets/scripts"):
        for p in (ROOT / d).rglob("*.gd"):
            if "dev" in p.parts:
                continue
            for line in p.read_text(encoding="utf-8").splitlines():
                if line.lstrip().startswith("#"):
                    continue
                for lit in LITERAL.findall(line):
                    for bit in FORMAT.split(lit):
                        w = norm(bit)
                        if w:
                            out.add(w)
    return out


# A key the player can move is never written out: Keybinds.fmt("{fix}"), .label("fix").
# Keys the game keeps (W A S D, Q, R nose back, H side, Y, M, K ...) may stand in words.
MOVED_KEY = re.compile(r"\b(?:[Hh]old|HOLD|[Pp]ress|PRESS|[Tt]ap|TAP|[Pp]resses|[Hh]olding)\b:? \[?(?:[ERFCIGJOL]|SPACE|SHIFT|Space|Shift)\b\]?(?![\w'+-])|^(?:SHIFT|SPACE)\b(?::| (?:hold|jumps|to)\b)")


# Nobody mans a station for free (G, 24 Dec): on the match screen nobody is a BOT.
BOT = re.compile(r"\bBOTS?\b")
MATCH = ("scripts/clarity", "scripts/interior", "scripts/combat", "scripts/galaxy", "scripts/economy")


def bot_words():
    for d in MATCH:
        for p in (ROOT / d).rglob("*.gd"):
            if p.name.endswith("_test.gd"):
                continue
            for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
                if not line.lstrip().startswith("#") and "print(" not in line and any(BOT.search(w) for w in LITERAL.findall(line)):
                    yield "%s:%d %s" % (p.relative_to(ROOT), n, line.strip()[:140])


# "Core" is the one you steal: no comet, cloud or star has a core on the screen (vision, 28 Dec).
NO_CORE = re.compile(r"(?<![Pp]ower )\bcore\b")


# One name for each mouse button (vision, 28 Dec): CLICK, RIGHT CLICK, MIDDLE CLICK.
OTHER_BUTTON = re.compile(r"\b[LRM]MB\b|\bLEFT[ -]CLICK\b")


def mouse_words():
    for p in (ROOT / "scripts").rglob("*.gd"):
        if "dev" in p.parts:
            continue
        for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            if not line.lstrip().startswith("#") and "print(" not in line and "_log(" not in line and any(OTHER_BUTTON.search(w) for w in LITERAL.findall(line)):
                yield "%s:%d %s" % (p.relative_to(ROOT), n, line.strip()[:140])


# One fact, one wording (vision, 28 Dec): how far a cloud lets anybody see, and
# no promise that you are hidden. These were said before.
OLD_WAYS = re.compile(r"hides ships past|nebula · you see only|can't be seen past|unseen · slow|nobody sees you|slow is unseen|hides slow ships", re.I)


def old_ways():
    files = [DOC] + sorted((ROOT / "scripts").rglob("*.gd"))
    for p in files:
        for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            for text in [line] if p == DOC else LITERAL.findall(line.split(" #")[0]):
                m = OLD_WAYS.search(text)
                if m:
                    yield "%s:%d `%s`" % (p.relative_to(ROOT), n, m.group(0))


def old_drone():
    """The drone outside is the POINT DEFENCE DRONE (vision, v0.25): GUARD was taken for the WATCH DRONE."""
    for p in sorted((ROOT / "scripts").rglob("*.gd")):
        if "dev" in p.parts or p.name.endswith("_test.gd"):
            continue
        for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            if any(re.search(r"guard\W* (?:drone|bay)", t, re.I) for t in LITERAL.findall(line.split(" #")[0])):
                yield "%s:%d" % (p.relative_to(ROOT), n)


def other_cores():
    for d in ("scripts/galaxy", "scripts/clarity"):
        for p in (ROOT / d).rglob("*.gd"):
            if p.name.endswith("_test.gd"):
                continue
            for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
                if line.lstrip().startswith("#") or "print(" in line or "fail" in line:
                    continue
                if any(" " in w and NO_CORE.search(w) for w in LITERAL.findall(line)):
                    yield "%s:%d %s" % (p.relative_to(ROOT), n, line.strip()[:140])


def hard_keys():
    for d in ("scripts", "assets/scripts"):
        for p in (ROOT / d).rglob("*.gd"):
            if "dev" in p.parts or p.name.endswith("_test.gd") or p.name == "keybinds.gd":
                continue
            for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
                if line.lstrip().startswith("#") or "fails.append" in line or "keys: fixed" in line:
                    continue
                for lit in LITERAL.findall(line):
                    if MOVED_KEY.search(lit):
                        yield "%s:%d  \"%s\"" % (p.relative_to(ROOT), n, lit[:110])


def doc_lines():
    rules = False
    for n, line in enumerate(DOC.read_text(encoding="utf-8").splitlines(), 1):
        if line.startswith("## "):
            rules = line.startswith("## The five rules")
        if rules or "not built" in line and line.startswith("|"):
            continue
        for span in re.findall(r"`([^`]+)`", line):
            yield n, span


def is_code(span):
    """Names of things in the code, colours and paths are not player lines."""
    return bool(re.search(r"\w_\w|\.gd|\.md|\(\)|^#|^[0-9a-f]{6}$|[A-Za-z]\.[A-Za-z]", span)) \
        or not re.search(r"[A-Za-z]{2}", span)


def covered(words, strings, blob):
    """Can the span's words be laid out from runs that stand in the code?
    Runs of one word need to be a whole literal bit, so 'jump' alone proves
    nothing about a sentence. Returns the words left over."""
    left, i = [], 0
    while i < len(words):
        for j in range(len(words), i, -1):
            run = " ".join(words[i:j])
            if (j - i >= MIN_RUN and " " + run + " " in blob) or run in strings:
                break
        else:
            left.append(words[i])
            j = i + 1
        i = j
    return left


def keys_in_bold():
    """A lesson card draws a key cap only outside **bold**: inside, the learner
    reads the raw {K}."""
    out = []
    for p in sorted((ROOT / "scripts" / "tutorial").glob("*.gd")):
        for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            for lit in LITERAL.findall(line):
                for bold in re.findall(r"\*\*(.*?)\*\*", lit):
                    if re.search(r"\{\w+\}", bold):
                        out.append((p.name, n, bold))
    return out


def main():
    strings = code_strings()
    blob = " " + " | ".join(sorted(strings)) + " "
    allow = {}
    if ALLOW.exists():
        for row in ALLOW.read_text(encoding="utf-8").splitlines():
            if row.strip() and not row.startswith("#"):
                key, _, why = row.partition("\t")
                allow[key] = why
    bad, seen, used = [], 0, set()
    for n, span in doc_lines():
        if is_code(span):
            continue
        seen += 1
        text = re.sub(r"\[[^\]]*\]|\{[^}]*\}|\.\.\.", " ", EXAMPLE.sub(" ", span))
        words = [w for w in norm(text).split() if not re.search(r"\d", w)]
        left = covered(words, strings, blob)
        if not left:
            continue
        if span in allow:
            used.add(span)
            continue
        bad.append((n, span, left))
    for n, span, left in bad:
        print("hud-voice.md:%d  `%s`  not in the code: %s" % (n, span, " ".join(left)))
    for key in allow:
        if key not in used:
            print("note: hud-voice-allow.txt: `%s` is found now (or gone from the doc), its row can go" % key)
    raw = keys_in_bold()
    for f, n, bold in raw:
        print("%s:%d  a key inside bold words shows as raw text: **%s**" % (f, n, bold))
    hard = list(hard_keys())
    for h in hard:
        print("%s  names a key the player can move: Keybinds.fmt / .label" % h)
    bots = list(bot_words())
    for b in bots:
        print("%s  says BOT on the match screen: CrewDrones.word" % b)
    cores = list(other_cores())
    for c in cores:
        print("%s  says core of something else than the Core" % c)
    old = list(old_ways())
    for o in old:
        print("%s  is the old wording: nobody sees past N m" % o)
    mice = list(mouse_words())
    for m in mice:
        print("%s  another name for a mouse button: CLICK, RIGHT CLICK, MIDDLE CLICK" % m)
    drones = list(old_drone())
    for d in drones:
        print("%s  says guard drone: it is the POINT DEFENCE DRONE" % d)
    off = len(drones) + len(mice) + len(bad) + len(raw) + len(hard) + len(bots) + len(cores) + len(old)
    print("VOICE CHECK %s (%d lines, %d off)" % ("FAIL" if off else "PASS", seen, off))
    return 1 if off else 0


if __name__ == "__main__":
    sys.exit(main())
