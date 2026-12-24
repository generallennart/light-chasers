class_name GoodsArt
## Raw goods as things you tell apart by shape, not by a coloured strap on the
## same crate: bars, lumps, barrels, shards, a canister, a ring, a caged cross.
## One armful each, about 0.36 m, centred. In the crew's hands (CrewProps) and
## on the storage's trays (StockShelf) alike. What the fabricator uses and makes
## has its own things in FabArt.

const ITEMS := ["ferrite", "ferrite_ore", "volatiles", "volatiles_ore", "exotics", "axion_condensate", "antimatter", "post_kit"]
const STEEL := Color(0.42, 0.44, 0.47)
const DARK := Color(0.10, 0.11, 0.13)


static func item(kind: String) -> Node3D:
	var b := {"root": Node3D.new(), "metal": null}
	var col: Color = Items.KINDS.get(kind, {}).get("color", Color.GRAY)
	match kind:
		"ferrite":
			# Bars, stacked crosswise.
			var m := FabArt._metal(Color(0.34, 0.40, 0.47), 0.4)
			for k in 3:
				RoomArt._box(b, Vector3((k - 1) * 0.125, -0.06, 0), Vector3(0.08, 0.09, 0.36), m)
				RoomArt._box(b, Vector3(0, 0.045, (k - 1) * 0.125), Vector3(0.36, 0.09, 0.08), m)
		"ferrite_ore":
			_lumps(b, FabArt._metal(col.darkened(0.35), 0.95), FabArt._metal(Color(0.42, 0.24, 0.16), 0.95))
		"volatiles":
			# Two barrels with pale hoops.
			for x in [-0.09, 0.09]:
				RoomArt._cyl(b, Vector3(x, 0, 0), 0.085, 0.32, FabArt._metal(col, 0.6), Vector3.ZERO, -1.0, 10)
				for y in [-0.09, 0.09]:
					RoomArt._cyl(b, Vector3(x, y, 0), 0.09, 0.025, FabArt._metal(Color(0.78, 0.74, 0.66), 0.6), Vector3.ZERO, -1.0, 10)
				RoomArt._cyl(b, Vector3(x, 0.162, 0), 0.03, 0.02, FabArt._metal(DARK, 0.6), Vector3.ZERO, -1.0, 6)
		"volatiles_ore":
			# Shards of dirty ice.
			var ice := FabArt._metal(Color(0.74, 0.64, 0.50), 0.3)
			var dirt := FabArt._metal(col, 0.7)
			for q: Array in [[Vector3(0, 0.04, 0.02), 0.125, 0.40, Vector3(0.1, 0, 0.05), ice], [Vector3(0.10, 0.0, -0.03), 0.10, 0.30, Vector3(-0.1, 0.5, -0.45), dirt],
					[Vector3(-0.10, -0.01, 0.0), 0.10, 0.28, Vector3(0.1, 0.9, 0.5), ice], [Vector3(0.02, -0.06, 0.12), 0.08, 0.24, Vector3(0.5, 0.2, 0.1), dirt]]:
				RoomArt._cyl(b, q[0], q[1], q[2], q[4], q[3], 0.015, 5)
		"exotics":
			# A pressure canister: a bright column between steel caps.
			RoomArt._cyl(b, Vector3.ZERO, 0.095, 0.26, FabArt._shine(col, 0.9), Vector3.ZERO, -1.0, 10)
			for y in [-0.15, 0.15]:
				RoomArt._cyl(b, Vector3(0, y, 0), 0.13, 0.07, FabArt._metal(STEEL, 0.45), Vector3.ZERO, -1.0, 6)
			for k in 3:
				var a := TAU * k / 3.0
				RoomArt._box(b, Vector3(sin(a) * 0.115, 0, cos(a) * 0.115), Vector3(0.025, 0.28, 0.025), FabArt._metal(DARK, 0.5))
		"axion_condensate":
			# A bright ring held flat over a dark foot.
			var t := TorusMesh.new()
			t.inner_radius = 0.085
			t.outer_radius = 0.165
			t.rings = 16
			t.ring_segments = 6
			RoomArt._mesh(b, t, Vector3(0, 0.05, 0), FabArt._shine(col, 0.9), Vector3(0.5, 0, 0))
			RoomArt._cyl(b, Vector3(0, -0.12, 0), 0.15, 0.07, FabArt._metal(DARK, 0.5), Vector3.ZERO, -1.0, 8)
			RoomArt._box(b, Vector3(0, -0.02, -0.08), Vector3(0.05, 0.18, 0.05), FabArt._metal(STEEL, 0.5))
		"antimatter":
			# A violet cross that touches nothing, in an open steel cage.
			var cage := FabArt._metal(Color(0.55, 0.57, 0.62), 0.5)
			var w := FabArt._shine(col, 0.75)   # any brighter and the glow washes the violet out
			RoomArt._box(b, Vector3.ZERO, Vector3(0.20, 0.06, 0.06), w)
			RoomArt._box(b, Vector3.ZERO, Vector3(0.06, 0.20, 0.06), w)
			RoomArt._box(b, Vector3.ZERO, Vector3(0.06, 0.06, 0.20), w)
			for y in [-0.15, 0.15]:
				for k in [-1, 1]:
					RoomArt._box(b, Vector3(k * 0.15, y, 0), Vector3(0.035, 0.035, 0.335), cage)
					RoomArt._box(b, Vector3(0, y, k * 0.15), Vector3(0.335, 0.035, 0.035), cage)
			for k in 4:
				RoomArt._box(b, Vector3(0.15 if k % 2 else -0.15, 0, 0.15 if k < 2 else -0.15), Vector3(0.035, 0.30, 0.035), cage)
		_:
			# A field post, folded: a pale case with corner irons.
			RoomArt._box(b, Vector3.ZERO, Vector3(0.36, 0.26, 0.36), FabArt._metal(col.darkened(0.2), 0.7))
			for k in 4:
				RoomArt._box(b, Vector3(0.17 if k % 2 else -0.17, 0, 0.17 if k < 2 else -0.17), Vector3(0.05, 0.28, 0.05), FabArt._metal(DARK, 0.5))
			RoomArt._box(b, Vector3(0, 0, 0), Vector3(0.05, 0.275, 0.37), FabArt._metal(DARK, 0.5))
	return b.root


static func _lumps(b: Dictionary, stone: Material, rust: Material) -> void:
	for q: Array in [[Vector3(-0.08, -0.04, 0.07), 0.12, stone], [Vector3(0.10, -0.05, 0.05), 0.10, rust], [Vector3(0.02, -0.04, -0.10), 0.12, stone], [Vector3(0.01, 0.08, 0.0), 0.10, stone]]:
		var s := SphereMesh.new()
		s.radius = q[1]
		s.height = q[1] * 1.7
		s.radial_segments = 6
		s.rings = 2
		RoomArt._mesh(b, s, q[0], q[2], Vector3(0.4, q[0].x * 20.0, 0.3))
