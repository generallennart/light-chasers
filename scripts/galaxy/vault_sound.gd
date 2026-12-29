class_name VaultSound
## One heavy clank as the shutters over an Outpost's vault land (vision, 29 Dec): near
## the base and inside it, once a raid like its line (VaultWords.AGAIN). Opening is silent.

const LANDS := 1.6      # s after the vault goes shut: the leaves meet (VaultLid.FALL)
const LATE := 0.5       # s to wait for the picture: the lid looks only four times a second
const HEAR := 450.0     # m


## Every peer, every frame.
static func step(arena: Node, delta: float) -> void:
	for id in arena.ships:
		var base: Node = arena.ships[id]
		if not BattleStations.has(base) or not base.alive:
			continue
		var now := Defs.game_time()
		var on: bool = BattleStations.on(base, arena)
		if not base.has_meta("vault_snd"):   # as you find it: no sound
			base.set_meta("vault_snd", {"seen": now if on else -INF, "left": INF})
		var st: Dictionary = base.get_meta("vault_snd")
		if on:
			if now - st.seen > VaultWords.AGAIN:
				st.left = LANDS
			st.seen = now
		if st.left == INF:
			continue
		st.left -= delta
		var lid: VaultLid = base._win.get_node_or_null("VaultLid") if base._win else null
		if lid.shut >= 1.0 or st.left < -LATE if lid != null else st.left < 0.0:
			st.left = INF
			if on:
				_clank(arena, base)


static func _clank(arena: Node, base: Node) -> void:
	var i: int = base.types.find("vault")
	if i < 0 or base.hp[i] <= 0.0 or DisplayServer.get_name() == "headless":
		return
	var at: Vector3 = base.cell_pos(i)
	if arena._aboard() == base.ship_id:
		Sfx.through_hull("vault_shut", base.to_global(at), arena._ear_in(base).distance_to(at), null)
	elif arena.in_view_system(base.system):
		var p: AudioStreamPlayer3D = arena._play_near("vault_shut", base.to_global(at), 0.0, base, HEAR)
		if p:
			p.max_db = Sfx.level("vault_shut")   # right beside it no louder than inside: news, under every danger
