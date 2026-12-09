extends RefCounted
class_name ShotLook
## Projectile visuals per weapon "look" (weapons thread: bolt, shell, missile,
## flak). Shape says the WEAPON, colour says WHO fired (arena.shot_color),
## size says how heavy (the weapon's "size" entry, L clearly bigger).
## In the projectile node's space +Y points BACKWARDS (see
## CombatArena._step_projectile_visuals), so noses sit at -Y.
## Laptop budget: unshaded, few segments, meshes and materials cached.

static var _mesh_cache := {}
static var _mat_cache := {}


static func _capsule(r: float, h: float, seg := 8) -> Mesh:
	var key := "c%.2f_%.2f_%d" % [r, h, seg]
	if not _mesh_cache.has(key):
		var m := CapsuleMesh.new()
		m.radius = r
		m.height = maxf(h, r * 2.0)
		m.radial_segments = seg
		m.rings = 2
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _cyl(top: float, bottom: float, h: float, seg := 8) -> Mesh:
	var key := "y%.2f_%.2f_%.2f_%d" % [top, bottom, h, seg]
	if not _mesh_cache.has(key):
		var m := CylinderMesh.new()
		m.top_radius = top
		m.bottom_radius = bottom
		m.height = h
		m.radial_segments = seg
		m.rings = 1
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _box(size: Vector3) -> Mesh:
	var key := "b%.2f_%.2f_%.2f" % [size.x, size.y, size.z]
	if not _mesh_cache.has(key):
		var m := BoxMesh.new()
		m.size = size
		_mesh_cache[key] = m
	return _mesh_cache[key]


static func _glow(col: Color, energy: float, alpha := 1.0) -> StandardMaterial3D:
	var key := "%s_%.1f_%.2f" % [col.to_html(), energy, alpha]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(col, alpha)
		if alpha < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = energy
		_mat_cache[key] = m
	return _mat_cache[key]


static func _body(col: Color) -> StandardMaterial3D:
	var key := "body_" + col.to_html()
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("3a3f48").lerp(col, 0.15)
		m.roughness = 0.6
		m.metallic = 0.4
		_mat_cache[key] = m
	return _mat_cache[key]


static func _part(parent: Node3D, mesh: Mesh, mat: Material, y: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = Vector3(0, y, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## The projectile node: a MeshInstance3D (callers type it so) whose own mesh
## is the main shape; extra parts are children.
static func make(weapon: String, col: Color, big: float) -> MeshInstance3D:
	var w: Dictionary = Defs.WEAPONS.get(weapon, {})
	var look: String = w.get("look", _guess(weapon))
	var sz: Array = w.get("size", [])
	var k := big * Clarity.FX * 0.7
	var root := MeshInstance3D.new()
	root.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var hot := col.lerp(Color.WHITE, 0.65)
	match look:
		"bolt":
			# Laser: a thin white-hot core inside a coloured glow, long.
			var r: float = (sz[0] if sz else 0.14) * k
			var h: float = (sz[1] if sz else 6.0) * k
			root.mesh = _capsule(r * 2.2, h * 1.08, 6)
			root.material_override = _glow(col, 2.5, 0.55)
			_part(root, _capsule(r * 0.8, h, 6), _glow(hot, 4.0), 0.0)
		"shell":
			# Cannon: a short heavy slug with a hot nose and a tracer glow tail.
			var r: float = (sz[0] if sz else 0.3) * k
			var h: float = (sz[1] if sz else 1.4) * k
			root.mesh = _capsule(r, h, 8)
			root.material_override = _glow(hot, 3.5)
			_part(root, _cyl(r * 0.12, r * 0.85, h * 2.4, 6), _glow(col, 2.0, 0.45), h * 1.6)
		"missile":
			# Missile: a solid body (lit, so it reads as an object) with a
			# glowing nose and band in the shooter's colour; ArtFx adds exhaust.
			var r: float = (sz[0] if sz else 0.24) * k * 1.5
			var h: float = (sz[1] if sz else 1.8) * k * 1.5
			root.mesh = _cyl(r, r, h, 8)
			# Soft halo so a missile still reads at range (PD needs to see it).
			_part(root, _capsule(r * 2.6, h * 1.5, 6), _glow(col, 1.5, 0.28), 0.0)
			root.material_override = _body(col)
			_part(root, _cyl(0.0, r, r * 2.2, 8), _glow(hot, 3.0), -h * 0.5 - r * 1.1)
			_part(root, _cyl(r * 1.08, r * 1.08, h * 0.16, 8), _glow(col, 2.5), h * 0.18)
			# Fins: two thin crossed plates at the tail.
			for a in 2:
				var fin := _part(root, _box(Vector3(r * 4.2, h * 0.22, r * 0.25)), _body(col), h * 0.42)
				fin.rotation.y = a * PI / 2.0
		"flak":
			# Flak: a small bright pellet; the burst is the impact flash.
			var r: float = (sz[0] if sz else 0.22) * k
			root.mesh = _capsule(r, r * 2.0, 6)
			root.material_override = _glow(hot, 4.0)
			_part(root, _capsule(r * 2.0, r * 4.0, 6), _glow(col, 2.0, 0.4), 0.0)
		_:
			var r: float = (sz[0] if sz else 0.2) * k
			var h: float = (sz[1] if sz else 2.0) * k
			root.mesh = _capsule(r, h, 6)
			root.material_override = _glow(col, 4.0)
	root.set_meta("look", look)
	return root


static func _guess(weapon: String) -> String:
	if "laser" in weapon:
		return "bolt"
	if "cannon" in weapon or "flak" in weapon:
		return "shell"
	if "rocket" in weapon or "missile" in weapon:
		return "missile"
	return "bolt"
