#!/usr/bin/env python3
"""A dictionary with NODES as keys must not be walked with "for n in d:".

When a key's node is freed and a new one gets the same memory, two keys look
alike to Godot and the loop jumps back to the first one for good: the host stood
still at a jump (QA, 29 Dec 2026, lone_target.gd). Loop over d.keys(), which
always ends, or better keep get_instance_id() as the key.

Finds, in every script: a loop straight over a dictionary whose loop variable is
used as an object in the body (n.something, is_instance_valid(n)), and a loop over
a dictionary that is filled somewhere in the same file with a node as key.
Prints NODEKEY CHECK PASS / FAIL.
"""
import glob
import re
import sys

LOOP = re.compile(r"^(\t*)for (\w+)(?:\s*:\s*\w+)? in (.+?):\s*(#.*)?(\S.*)?$")
KEYLIKE = {"size", "x", "y", "z", "begins_with", "ends_with", "get_slice", "split", "contains", "to_lower", "to_upper", "length", "left", "right", "substr",
           "capitalize", "is_empty", "trim_prefix", "trim_suffix", "replace", "find", "strip_edges", "keys", "values", "get", "has", "team", "is_valid_int", "to_int", "distance_to", "get_file", "get_extension", "md5_text", "hash", "distance_squared_to", "normalized", "dot", "is_valid_float", "path_join", "get_basename", "abs", "min", "max", "text", "position", "end", "count", "rfind", "erase"}


def dicts(src):
    """Names that hold a dictionary in this file: var, member, argument, or a value of one."""
    names = set(re.findall(r"var (\w+)\s*:\s*Dictionary", src)) | set(re.findall(r"(\w+)\s*:\s*Dictionary\b", src))
    names |= set(re.findall(r"var (\w+)\s*:?=\s*\{", src))
    return names


def body(lines, i, depth):
    out = []
    for l in lines[i + 1:]:
        if l.strip() and len(l) - len(l.lstrip("\t")) <= depth:
            break
        out.append(l)
    return "\n".join(out)


NODE = r"(Node\w*|\w*Instance3D|Control|Label\w*|\w*Light3D|Object|Sprite\w*|GPUParticles\w*|CombatShip|\w*Material3?D?|\w*Player3?D?|Mesh|\w*Mesh)"


def funcs(lines):
    """Each line's function: [first line, end)."""
    at = [k for k, l in enumerate(lines) if re.match(r"(static )?func ", l)] + [len(lines)]
    out = {}
    for a, b in zip(at, at[1:]):
        for k in range(a, b):
            out[k] = (a, b)
    return out


def is_node(var, text, src):
    """Is this name a node (or another object) by its declaration here, else in the file's head?"""
    return any(re.search(r"\b%s\s*:\s*%s\b" % (re.escape(var), NODE), t) or re.search(r"var %s\s*:?=\s*(%s\.new|\w+\.instantiate|arena\.ships\[|_foe\()" % (re.escape(var), NODE), t) for t in (text, src))


def node_filled(lines, fn, head, name, local):
    out = set()
    for k, l in enumerate(lines):
        for m in re.finditer(r"(?<![\w.])%s(?:\[(\w+)\]\s*[+\-*|]?=(?!=)|\.get_or_add\((\w+),)" % re.escape(name), l):
            a, b = fn.get(k, (0, 0))
            if local and local != (a, b):
                continue
            key = m.group(1) or m.group(2)
            if is_node(key, "\n".join(lines[a:k + 1]), head):
                out.add(key)
    return sorted(out)


def check(path, src):
    bad = []
    lines = src.split("\n")
    fn = funcs(lines)
    head = "\n".join(l for l in lines if re.match(r"(static )?var |const ", l))
    members = dicts(head)
    for i, l in enumerate(lines):
        m = LOOP.match(l)
        if not m or "# nodekey:" in l:
            continue
        tabs, var, over, _c, tail = m.groups()
        over = over.strip()
        base = re.match(r"^(\w+)(\[[^\]]+\])?$", over)
        if not base:
            continue
        name = base.group(1)
        a, b = fn.get(i, (0, 0))
        local = (a, b) if name in dicts("\n".join(lines[a:i])) else None
        if not local and name not in members:
            continue
        inner = (tail or "") + "\n" + body(lines, i, len(tabs))
        uses = set(re.findall(r"(?<![\w.])%s\.(\w+)" % re.escape(var), inner)) - KEYLIKE
        if re.search(r"is_instance_valid\(%s\)" % re.escape(var), inner):
            uses.add("is_instance_valid")
        filled = node_filled(lines, fn, head, name, local)
        indexed = re.search(r"(?<!\w)%s\[%s\]" % (re.escape(over), re.escape(var)), inner) is not None
        if base.group(2) and not indexed:
            continue   # a list inside the dictionary
        if uses and indexed or "is_instance_valid" in uses or filled:
            bad.append("%s:%d  for %s in %s  (used as %s%s)" % (path, i + 1, var, over, ", ".join(sorted(uses)) or "-", "; filled with " + ", ".join(filled) if filled else ""))
    return bad


def main():
    bad = []
    n = 0
    for p in sorted(glob.glob("scripts/**/*.gd", recursive=True) + glob.glob("assets/**/*.gd", recursive=True) + glob.glob("tools/**/*.gd", recursive=True)):
        n += 1
        bad += check(p, open(p, encoding="utf-8").read())
    for b in bad:
        print(b)
    print("NODEKEY CHECK %s (%d scripts, %d loops)" % ("FAIL" if bad else "PASS", n, len(bad)))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
