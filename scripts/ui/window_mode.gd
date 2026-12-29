class_name WindowMode
extends Node
## Full screen or a window. The game opens in full screen (borderless: other programs
## and a second screen stay reachable); F11 and Alt+Enter change it anywhere, at any
## time, and so does the Settings page. The choice is kept for the next start.
## A start with a test's command line, --resolution or --windowed keeps the window it asked for.

signal changed

static var one: WindowMode = null


static func full() -> bool:
	return DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]


## A normal start, by a person.
static func by_person() -> bool:
	if DisplayServer.get_name() == "headless" or not OS.get_cmdline_user_args().is_empty():
		return "--fullscreen-test" in OS.get_cmdline_user_args()
	for a in ["--resolution", "--windowed", "-w", "--position"]:
		if a in OS.get_cmdline_args():
			return false
	return true


func _ready() -> void:
	one = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameSettings.load_settings()
	if by_person():
		apply(GameSettings.fullscreen)   # Play.bat already opens in full screen: no window flashes up first


func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_F11 or (k.alt_pressed and k.keycode in [KEY_ENTER, KEY_KP_ENTER]):
		get_viewport().set_input_as_handled()
		choose(not full())


## A person's choice: done now, and kept.
static func choose(on: bool) -> void:
	apply(on)
	GameSettings.set_fullscreen(on)
	if one:
		one.changed.emit()


static func apply(on: bool) -> void:
	if on == full():
		return
	if on:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	# A window that fits this screen with its title bar in reach: 1600x900 hung
	# over the edge of a small laptop.
	var room := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var sz := fit(room.size)
	DisplayServer.window_set_size(sz)
	DisplayServer.window_set_position(room.position + (room.size - sz) / 2)


## 1600x900, or as much of it in the same shape as leaves a border around it.
static func fit(room: Vector2i) -> Vector2i:
	var k := minf(1.0, minf(room.x * 0.92 / 1600.0, room.y * 0.88 / 900.0))
	if room.x > 3000 and room.y > 1700:
		k = 1.6   # on a 4K screen 1600x900 is a stamp
	return Vector2i(int(1600 * k), int(900 * k))
