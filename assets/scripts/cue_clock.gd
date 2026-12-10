class_name CueClock
extends Node3D
## Fires SpaceSound cues in step with a shader's own timing (art thread, for
## the sound thread): each entry [rate, offset] fires when
## floor(TIME * rate + offset) steps up, the same moment the shader starts a
## burst / bullet. Shader TIME and this clock both count from engine start.

var entries: Array = []   # [rate, offset]
var sound := ""
var reach := 3000.0
var volume_db := 0.0
var _last: Array = []


static func make(cue: String, cue_reach: float, list: Array, vol := 0.0) -> CueClock:
	var c := CueClock.new()
	c.name = "CueClock"
	c.sound = cue
	c.reach = cue_reach
	c.entries = list
	c.volume_db = vol
	return c


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if _last.size() != entries.size():
		_last.clear()
		for e in entries:
			_last.append(floorf(t * float(e[0]) + float(e[1])))
		return
	for i in entries.size():
		var n := floorf(t * float(entries[i][0]) + float(entries[i][1]))
		if n != _last[i]:
			_last[i] = n
			SpaceSound.cue(sound, global_position, reach, volume_db)
