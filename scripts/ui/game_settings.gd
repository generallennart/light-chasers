class_name GameSettings
## Player settings that are not graphics (Quality), sound (Sfx.set_volume,
## user://sound.cfg) or keys (Keybinds): today camera shake. Saved to
## user://settings.cfg. The Settings page writes it; the shake gate reads it.

const PATH := "user://settings.cfg"

## Camera shake on big single events (G 2026-12-16: "some is fine", never
## frequent or heavy, and a setting turns it off). --no-shake turns it off.
static var camera_shake := true
## Full screen, or a window (WindowMode).
static var fullscreen := true
static var _loaded := false


static func load_settings() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		camera_shake = bool(cf.get_value("camera", "shake", true))
		fullscreen = bool(cf.get_value("window", "full", true))
	for a in OS.get_cmdline_user_args():
		if a == "--no-shake":
			camera_shake = false
	CameraShake.enabled = camera_shake


static func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("camera", "shake", camera_shake)
	cf.set_value("window", "full", fullscreen)
	cf.save(PATH)


static func shake_on() -> bool:
	load_settings()
	return camera_shake


static func set_camera_shake(on: bool) -> void:
	load_settings()
	camera_shake = on
	CameraShake.enabled = on
	save_settings()


static func set_fullscreen(on: bool) -> void:
	load_settings()
	fullscreen = on
	save_settings()
