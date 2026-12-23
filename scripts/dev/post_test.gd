extends Node
## LAN guard for the field post (field_posts.gd): a player who joined another
## computer's match loads a kit, unfolds it and adds a medbay, and sees each step.
##   host:   --host --galaxy --field-posts --post-test=host
##   client: --play --post-test=client      (needs no switch of its own)
## tools/post_lan.sh runs both; the client prints "POST CLIENT PASS" or "... FAIL".
## The host only carries the ship from place to place and hurries the building.

var arena: Node
var role := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--post-test="):
			role = a.trim_prefix("--post-test=")
	if role == "client":
		_client.call_deferred()
	else:
		_host.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


## Waits until check() holds, at most `secs`.
func _until(check: Callable, secs: float) -> bool:
	var t := 0.0
	while t < secs:
		if check.call():
			return true
		await _wait(0.25)
		t += 0.25
	return false


func _host() -> void:
	var guest := func() -> Node:
		for peer in arena.crew:
			if peer != 1 and arena.crew[peer].get("seat", "") == "helm":
				return arena.ships.get(arena.crew[peer].ship)
		return null
	if not await _until(func(): return arena.economy != null and guest.call() != null, 120.0):
		return
	var s: Node = guest.call()
	var econ: Node = arena.economy
	var posts: FieldPosts = econ.posts
	var home: Node = econ.yard_of(s.team)
	var g = arena.galaxy
	var sys: int = g.ship_system(home)
	econ.clear_materials(s)
	posts.kits[home.ship_id] = 1
	g.place(s, sys, home.global_position + home.global_basis.x * (home.radius + 30.0))
	s.velocity = Vector3.ZERO
	await _until(func(): return posts.carries(s), 60.0)
	await _wait(3.0)   # the client reads why it may not unfold beside its home
	for k in 400:
		var at: Vector3 = home.global_position + Vector3.RIGHT.rotated(Vector3.UP, k * 2.4) * (2000.0 + 150.0 * k)
		if posts.refusal(s.team, at, sys) == "":
			g.place(s, sys, at)
			break
	s.velocity = Vector3.ZERO
	await _until(func(): return not posts.posts_of(s.team).is_empty(), 60.0)
	var p: Node = posts.posts_of(s.team)[0]
	await _wait(4.0)   # it grows at its own pace for a while
	posts.finish(p)
	econ.set_materials(home, {"ferrite": 500.0, "volatiles": 250.0})


func _done(ok: bool, what: String) -> void:
	print("POST CLIENT %s: %s" % ["PASS" if ok else "FAIL", what])
	get_tree().quit(0 if ok else 1)


func _client() -> void:
	var me := multiplayer.get_unique_id()
	var line := func() -> Array:
		return arena.economy.view.snap.get("kit_lines", {}).get(arena.crew[me].get("ship", 0), ["", ""])
	if not await _until(func(): return arena.economy != null and arena.crew.has(me) and not arena.economy.view.snap.is_empty(), 90.0):
		_done(false, "never got into the match")
		return
	if not await _until(func(): return line.call()[0] == "load", 60.0):
		_done(false, "docked beside a kit, but the helm says %s" % [line.call()])
		return
	arena.economy.post_action.rpc_id(1, "load")
	if not await _until(func(): return line.call()[0] == "no", 10.0):
		_done(false, "loaded, but the helm says %s" % [line.call()])
		return
	print("POST client: ", line.call()[1])
	if not await _until(func(): return line.call()[0] == "unfold", 30.0):
		_done(false, "at a free place the helm says %s" % [line.call()])
		return
	arena.economy.post_action.rpc_id(1, "unfold")
	var posts := func() -> Array:
		return arena.economy.team_bases(arena.crew[me].team).filter(func(b): return FieldPost.is_post(b))
	if not await _until(func(): return not posts.call().is_empty() and line.call()[0] == "work", 15.0):
		_done(false, "no post after unfolding; the helm says %s" % [line.call()])
		return
	var p: Node = posts.call()[0]
	print("POST client: ", line.call()[1], ", ", p.mark_name())
	if not await _until(func(): return p.count_alive("cargo") == 16, 30.0):
		_done(false, "the post does not fill in here: %d of 16 storages" % p.count_alive("cargo"))
		return
	var bed: int = FieldPost.parts_of(p.design, "medbay")[0]
	var unseen: bool = FieldPosts.hidden(p, bed)
	if not await _until(func(): return arena.economy.docked_base(arena.ships[arena.crew[me].ship]) == p, 10.0):
		_done(false, "beside the post but not docked at it")
		return
	arena.economy.post_action.rpc_id(1, "buy", p.ship_id, "medbay")
	var built: bool = await _until(func(): return p.count_alive("medbay") == 1, 40.0)
	_done(unseen and built and not FieldPosts.hidden(p, bed) and p.mark_name() == "Field post 1",
		"%s unfolded and grew a medbay (place hidden before %s, built %s)" % [p.mark_name(), unseen, built])
