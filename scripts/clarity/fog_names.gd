class_name FogNames
extends RefCounted
## Names of things in space when fog lifts or you fly out of it (vision, 29 Dec): six in
## one frame changed 6 % of the picture, a wall of words just when the pilot must look.
## What kills is named at once; the others wait until the news has its place, then come
## one after another, what hurts first, then the nearest. Fog closes: they go as softly.

const FIRST := 0.3    # s after the first of them is free
const EACH := 0.2     # s one takes to come, and to go

static var _hid := {}         # key -> true: fog hides it, or it is not all there yet
static var _start := {}       # key -> when it begins to come
static var _last := -10.0     # the start of the one before
static var _asked := -10.0
static var _lift := -10.0


## Fog hides it now.
static func hide(key: Variant) -> void:
	_hid[key] = true
	_start.erase(key)
	if _start.is_empty():   # at a cloud's edge it lifts and closes again and again: the wait must not add up
		_last = -10.0
		_asked = -10.0


static func waits(key: Variant) -> bool:
	return _hid.has(key)


## Out of the fog, or never in it: how much of it is there, 0 to 1. Ask first what comes first.
static func ink(key: Variant, now: float, at_once: bool) -> float:
	if not _hid.has(key):
		return 1.0
	if at_once:
		_hid.erase(key)
		_start.erase(key)
		return 1.0
	if now - _asked > EACH:   # nobody waited: the fog lifts now
		_lift = now
	_asked = now
	if not _start.has(key):
		_start[key] = maxf(_lift + FIRST, _last + EACH)
		_last = _start[key]
	var k := clampf((now - float(_start[key])) / EACH, 0.0, 1.0)
	if k >= 1.0:
		_hid.erase(key)
		_start.erase(key)
	return k


## A new system or match: nothing of the last one waits.
static func clear() -> void:
	_hid.clear()
	_start.clear()
	_last = -10.0
	_asked = -10.0
