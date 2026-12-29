extends SceneTree
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")
const CS := preload("res://scripts/galaxy/cloud_shape.gd")
func grit(s: Dictionary, p: Vector3) -> bool:
	for f in s.features:
		if not f.has("radius") or str(f.kind) != "dust" or f.has("arm") or (f.get("shell", false) and "wind" in ST.T.get(str(s.type), {}).get("effects", [])):
			continue
		var rel: Vector3 = p - Gen.feature_pos(f, 0.0)
		if rel.length() <= float(f.radius) * 2.5 and CS.inside(f, rel):
			return true
	return false
func _init() -> void:
	for teams in [2, 4]:
		var bad := 0
		var homes := 0
		var way := 0
		var ways := 0
		for sd in range(3, 27):
			var d: Dictionary = Gen.generate(sd, {"teams": teams}, 4)
			for s in d.systems:
				for tm in s.get("outposts", {}):
					homes += 1
					var at: Vector3 = s.outposts[tm]
					var g := []
					for j in s.jumps:
						ways += 1
						var u: Vector3 = (s.jumps[j] - at).normalized()
						for q in range(1, 41):
							if grit(s, at + u * q * 500.0):
								g.append("%.1f" % (q * 0.5))
								way += 1
								break
					var n := 0
					for k in 72:
						for q in range(1, 27):
							if grit(s, at + Vector3(cos(k * TAU / 72), 0, sin(k * TAU / 72)) * q * 500.0):
								n += 1
								break
					if n > 0:
						bad += 1
						print("teams %d seed %d %s (%s) R %.0f km: dust within 13 km in %d of 72 directions; toward gates at km %s" % [teams, sd, s.name, s.type, Gen.radius_of(s) / 1000.0, n, g])
		print("== teams %d: %d of %d bases with dust near; %d of %d gate lines meet it in the last 20 km" % [teams, bad, homes, way, ways])
	quit()
