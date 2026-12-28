#!/usr/bin/env python3
"""Make a THROWAWAY COPY of the project tell every word it draws (scripts/dev/word_tap.gd).

  word_tap.py COPY_OF_PROJECT      never the project itself: it rewrites the scripts

Every draw_string(font, place, TEXT, ...) becomes draw_string(font, place, WordTap.t(TEXT, "file"), ...).
Run the copy with --mix-match=... --mix-words --mix-probe=FILE, then tools/word_check.py FILE.
"""
import os, re, sys

CALL = re.compile(r"\bdraw_(?:multiline_)?string\(")


def args(s, i):
    """Spans of the arguments of the call whose bracket opens just before i."""
    depth, start, out, quote = 0, i, [], ""
    while True:
        c = s[i]
        if quote:
            if c == "\\":
                i += 1
            elif c == quote:
                quote = ""
        elif c in "\"'":
            quote = c
        elif c in "([{":
            depth += 1
        elif c in ")]}":
            if depth == 0:
                return out + [(start, i)]
            depth -= 1
        elif c == "," and depth == 0:
            out.append((start, i))
            start = i + 1
        i += 1


def main():
    root = os.path.abspath(sys.argv[1])
    if root == os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")):
        sys.exit("that is the project itself: give a copy")
    n = 0
    for at, dirs, files in os.walk(os.path.join(root, "scripts")):
        for f in files:
            if not f.endswith(".gd") or f == "word_tap.gd":
                continue
            p = os.path.join(at, f)
            s = open(p).read()
            for m in reversed(list(CALL.finditer(s))):
                if "#" in s[s.rfind("\n", 0, m.start()) + 1:m.start()] or s[:m.start()].endswith("func "):
                    continue
                a = args(s, m.end())
                if len(a) < 3:
                    continue
                i, k = a[2]
                s = "%s WordTap.t(%s, \"%s\")%s" % (s[:i], s[i:k].strip(), f[:-3], s[k:])
                n += 1
            open(p, "w").write(s)
    print("%d places tell their words" % n)


if __name__ == "__main__":
    main()
