class_name TestFlight
extends Object
## A test flight out of the builder and straight back into it: Esc in the
## flight opens the builder as it was left, Undo included, and the menu
## keeps its own Skirmish choices (hand play 2026-12-23).

const BUILDER := "res://scenes/ship_builder.tscn"
const KEYS := ["mode", "scenario", "my_ship", "enemy_ship", "swap", "bots"]

static var left := {}      # the builder's state, taken up by its next _ready
static var _menu := {}     # the menu's own choices, null = had none


static func on() -> bool:
	return bool(Net.settings.get("test_flight", false))


static func begin(ship: String, enemy: String, bots: int, builder: Dictionary) -> void:
	if _menu.is_empty():
		for k in KEYS:
			_menu[k] = Net.settings.get(k)
	left = builder
	# A test flight is a duel, never a galaxy match, whatever the menu last
	# played (cold run 2026-12-19: it launched a galaxy match in a Dart).
	Net.settings.scenario = Scenarios.DUEL
	Net.settings.mode = "test"
	Net.settings.my_ship = ship
	Net.settings.enemy_ship = enemy
	Net.settings.swap = false
	Net.settings.bots = bots
	Net.settings["test_flight"] = true


## The flight is over, however it ended.
static func end() -> void:
	for k in _menu:
		if _menu[k] == null:
			Net.settings.erase(k)
		else:
			Net.settings[k] = _menu[k]
	_menu = {}
	Net.settings.erase("test_flight")
	Net.settings.erase("first_flight")


## Top middle, all flight long: what this is, and the way back.
static func way_back(layer: CanvasLayer) -> void:
	var c := Control.new()
	c.name = "WayBack"
	c.set_anchors_preset(Control.PRESET_TOP_WIDE)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var loose := DesignLib.loose_count(DesignLib.get_design(str(Net.settings.get("my_ship", ""))))
	c.draw.connect(func():
		var f := ThemeDB.fallback_font
		var a := "TEST FLIGHT"
		var b := "back to the builder"
		var wa := f.get_string_size(a, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var wb := f.get_string_size(b, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var w := wa + wb + 96.0
		var x := (c.size.x - w) * 0.5
		c.draw_rect(Rect2(x, 4, w, 30), Color(0.02, 0.035, 0.07, 0.85))
		c.draw_string(f, Vector2(x + 12, 25), a, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("8ccbff"))
		c.draw_rect(Rect2(x + wa + 28, 8, 42, 22), Color.WHITE, false, 1.5)
		c.draw_string(f, Vector2(x + wa + 28, 25), "Esc", HORIZONTAL_ALIGNMENT_CENTER, 42, 15, Color.WHITE)
		c.draw_string(f, Vector2(x + wa + 80, 25), b, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
		if loose > 0:
			var l := "%d PART%s LEFT BEHIND: not attached" % [loose, "" if loose == 1 else "S"]
			var wl := f.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			# Pale with the warning sign: yellow is a team's colour in a match.
			var lx := (c.size.x - wl) * 0.5 + 11.0
			c.draw_rect(Rect2(lx - 30.0, 36, wl + 38.0, 22), Color(0.02, 0.035, 0.07, 0.85))
			var tri := Vector2(lx - 14.0, 47.0)
			c.draw_colored_polygon(PackedVector2Array([tri + Vector2(0, -8), tri + Vector2(8, 7), tri + Vector2(-8, 7)]), Color("e8e4d8"))
			c.draw_string(f, tri + Vector2(-2, 6), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.BLACK)
			c.draw_string(f, Vector2(lx, 52), l, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("e8e4d8")))
	layer.add_child(c)
	c.resized.connect(c.queue_redraw)
