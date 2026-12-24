class_name RaceSigns
extends RefCounted
## The sign of a person's race beside their name (vision, 23 Dec): on the crew
## chips for all eight, Human too, and large on the pointing plate. White
## shapes by art (assets/icons/races); the badge keeps the initials.

const SIZE := 14.0

static var _tex := {}


static func of(c: Dictionary) -> String:
	var r := str(c.get("race", "human"))
	return r if Skill.RACES.has(r) else "human"


## The picture is made at the size it has on screen (`k` = the panel's scale):
## 64 px squeezed to 14 by the graphics card alone would lose thin lines.
static func draw(on: CanvasItem, r: Rect2, race: String, col := Color.WHITE, k := 1.0) -> void:
	var px := maxi(8, roundi(r.size.x * k))
	var key := "%s%d" % [race, px]
	if not _tex.has(key):
		var img: Image = (load("res://assets/icons/races/%s.png" % race) as Texture2D).get_image()
		img.resize(px, px, Image.INTERPOLATE_LANCZOS)
		_tex[key] = ImageTexture.create_from_image(img)
	on.draw_texture_rect(_tex[key], r, false, col)
