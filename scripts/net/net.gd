extends Node
## Networking entry point (autoload "Net").
##
## One player's PC hosts; everyone else joins. On a LAN, hosts announce
## themselves by UDP broadcast so joining is a single click. Online play
## (room codes over a relay) plugs in here later without touching game code.

signal games_changed(games: Array)
signal session_started
signal session_failed(reason: String)
signal players_changed
## Host: a friend is in and has said their name (the crew entry follows it).
signal friend_in(id: int)

const GAME_PORT := 47000
const DISCOVERY_PORT := 47001
const MAX_PLAYERS := 10
const ANNOUNCE_INTERVAL := 1.0
## Clients drop a game they have not heard from for this long. The host
## announces from its own thread (_announce_loop), so a slow or hitching host
## (galaxy generation, a weak laptop) keeps announcing; the margin covers a
## few lost broadcast packets.
const GAME_TIMEOUT := 6.0
const PROTOCOL := "light-chasers/1"   # /0: up to v0.23.1, without a version in it

## Nobody typed a name and the computer knows none. Never the name of a seat:
## "Pilot marked: ..." while nobody flies (vision, 29 Dec).
const NAMELESS := "Player"
var player_name := NAMELESS
## The race picked in the menu (Skill.RACES), and on the host everyone's.
var race := "human"
var races: Dictionary = {}
## peer_id -> name. Kept in sync by the host.
var players: Dictionary = {}
## Match settings chosen by the host. Every player always sees them.
## bots: 0 = off, 1 = fly every ship no player is on (a ship with players gets none), 2 = only the team with fewer players,
## 3 = target dummies (no bots; enemy ships sit still), 4 = moving dummies
## (bots fly the enemy ships but never fire; no bots on human teams)
var settings: Dictionary = {"bots": 1}
const BOT_MODES := ["Off", "Fly every ship without a player", "Only for the smaller team",
	"Target dummies (enemies hold still)", "Moving dummies (enemies fly, never shoot)"]
const BOTS_DUMMIES := 3
const BOTS_MOVING_DUMMIES := 4

signal settings_changed(note: String)
## Clients: true once the host's settings arrived (the arena waits for them
## to know whether to build a galaxy match or a test fight).
var settings_received := false
## Skirmish on a network (vision 2026-12-19): the ship this player picked
## before joining (the host's settings replace settings.my_ship on join), and
## whether they bring it as a ship of their own ("Bring my own ship").
var my_pick := ""
var bring_own := false

var _listener := PacketPeerUDP.new()
var _announcer: PacketPeerUDP
var _announce_timer := 0.0
## The announce runs on its own thread, never on the frame (vision 19 Dec: a
## host under 1 fps fell off the games list). The frame only refreshes the
## message; the thread sends the latest one every ANNOUNCE_INTERVAL.
var _ann_thread: Thread
var _ann_mutex := Mutex.new()
var _ann_msg := PackedByteArray()
var _ann_run := false
## Written under the title of the start menu, so friends can see who has which one.
const VERSION := "v0.24"
var version := VERSION   # dev: --as-version= plays an older copy (tools/version_lan.sh)
## "ip:port" -> {ip, port, name, players, seen}
var _games: Dictionary = {}


func _ready() -> void:
	MenuLook.mend_bold()
	MenuLook.mend_tick_box()
	if DisplayServer.get_name() != "headless":
		get_tree().root.size_changed.connect(_fit_ui)
		_fit_ui()
		add_child(WindowMode.new())
	player_name = _default_name()
	race = RacePanel.saved()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--race=") and Skill.RACES.has(a.trim_prefix("--race=")):
			race = a.trim_prefix("--race=")
		if a.begins_with("--as-version="):
			version = a.trim_prefix("--as-version=")
		if a.begins_with("--off="):   # dev: a match without these (passive_money,...); the host's word reaches every client
			for k in a.trim_prefix("--off=").split(",", false):
				settings[k] = false
		if a.begins_with("--on="):    # dev: the same the other way (contract_board)
			for k in a.trim_prefix("--on=").split(",", false):
				settings[k] = true
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(func(): _fail("Could not reach the host."))
	# ENet only reports a disconnect here when the host closed the session
	# (its own timeout is pushed past ours, see _on_connected_to_server); a
	# host that went silent is dropped by _step_heartbeat with LOST_HOST.
	multiplayer.server_disconnected.connect(func(): _fail(_cut_words()))
	multiplayer.peer_packet.connect(func(id: int, data: PackedByteArray):
		if id == 1 and not multiplayer.is_server() and data == GOODBYE.to_ascii_buffer():
			_fail(HOST_ENDED))
	start_listening()
	if "--announce-test" in OS.get_cmdline_user_args():
		run_announce_test.call_deferred()
	if ErrorStop.wanted(OS.get_cmdline_user_args()):
		OS.add_logger(ErrorStop.new())
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--click-guard=")):
		add_child(load("res://scripts/dev/click_guard.gd").new())
	if "--load-all-test" in OS.get_cmdline_user_args():
		load("res://scripts/dev/load_all_test.gd").run.call_deferred(get_tree())
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--host-leave-test="):
			_host_leave_test.call_deferred(a.trim_prefix("--host-leave-test="))


var _stalled_once := false   # guard: the faked hang is done


## Guard (tools/host_leave_lan.sh): host role leaves 45 s after a client is in;
## client role passes when the menu it lands on says why (want = ended|lost|stood).
func _host_leave_test(role: String) -> void:
	var t0 := Time.get_ticks_msec()
	if role == "host":
		while players.size() < 2 and Time.get_ticks_msec() - t0 < 60000:
			await get_tree().create_timer(0.5).timeout
		await get_tree().create_timer(45.0).timeout
		print("HOSTLEAVE host: leaving with %d players" % players.size())
		leave()
		while _leaving:
			await get_tree().create_timer(0.5).timeout
		# Hosting again while a hung friend is still being told: the port is free.
		host()
		_leaving = multiplayer.multiplayer_peer
		multiplayer.multiplayer_peer = null
		print("HOSTLEAVE host hosts again: %s" % ("ok" if host() == OK else "FAIL, the port is still taken"))
		leave()
		get_tree().quit(0)
		return
	var want: String = {"ended": HOST_ENDED, "stood": STOOD_STILL}.get(role, LOST_HOST)
	var was_in := false
	# The host goes at a known moment: 45 s after the join, once a slow
	# (xvfb) client is past its load (ended), or the
	# script kills it as soon as this prints "joined" (lost).
	var gone_at := 0
	var quiet_at := 0
	while Time.get_ticks_msec() - t0 < 200000:
		await get_tree().create_timer(0.5).timeout
		if not was_in and players.size() >= 2:
			was_in = true
			gone_at = Time.get_ticks_msec() + (45000 if role == "ended" else 0)
			print("HOSTLEAVE client joined at %d ms" % Time.get_ticks_msec())
		if role == "lost" and quiet_at == 0:
			gone_at = maxi(gone_at, _last_hang)   # the match still loading: the silence counts from there
		if quiet_at == 0 and _quiet_label and _quiet_label.is_visible_in_tree():
			quiet_at = Time.get_ticks_msec()
		var sc := get_tree().current_scene
		if role == "ended" and was_in and not _stalled_once and Time.get_ticks_msec() > gone_at - 24000:
			# A PC that hung longer than HOST_DROP_SECS (heartbeats lost in a
			# full socket) must not blame the host. The hang is faked: both
			# clocks go back, and the next frame's delta is the capped one.
			_stalled_once = true
			var hang := int(HOST_DROP_SECS * 1000.0) + 1500
			_last_beat = Time.get_ticks_msec() - hang
			_last_frame = Time.get_ticks_msec() - hang
			_step_heartbeat(0.13)
			print("HOSTLEAVE after its own long hang: %s" % ("still in" if is_online() else "threw itself out"))
		# A slow PC may hear the goodbye while it still loads: it never counted
		# itself in, but its menu owes it the same words.
		if last_fail != "" and not was_in:
			was_in = true
			_stalled_once = true
			gone_at = Time.get_ticks_msec()
		if was_in and players.is_empty() and sc and sc.scene_file_path.ends_with("main_menu.tscn") and sc.get("notice"):
			await get_tree().process_frame
			var n: Control = sc.notice
			var got := str(n.get_node("Text").text)
			var shown := n.is_visible_in_tree() and get_viewport().get_visible_rect().encloses(n.get_global_rect())
			var secs := (Time.get_ticks_msec() - gone_at) / 1000.0
			if DisplayServer.get_name() == "headless":
				shown = n.visible   # timing run: the in-view check runs windowed (ended case)
			var ok := got == want and shown and (role != "lost" or (quiet_at > 0 and (quiet_at - gone_at) / 1000.0 <= HOST_QUIET_SECS + 1.5 and secs <= HOST_DROP_SECS + 5.0))
			if role == "lost":
				print("HOSTLEAVE quiet line after %.1f s" % ((quiet_at - gone_at) / 1000.0 if quiet_at > 0 else -1.0))
			print("HOSTLEAVE %s: menu notice '%s' (want '%s'), in view %s at %s, %.1f s after the host went" % ["PASS" if ok else "FAIL", got, want, shown, n.get_global_rect(), secs])
			get_tree().quit(0 if ok else 1)
			return
	print("HOSTLEAVE FAIL: never back in the menu with a reason")
	get_tree().quit(1)


func _process(delta: float) -> void:
	_poll_discovery()
	_step_heartbeat(delta)
	if _announcer:
		_announce_timer -= delta
		if _announce_timer <= 0.0:
			_announce_timer = ANNOUNCE_INTERVAL
			_announce()
	elif _ann_run:
		_stop_announcing()


# --- Sessions -------------------------------------------------------------

func host(port: int = GAME_PORT) -> Error:
	if _leaving:
		_leaving.close()
		_leaving = null
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS)
	if err != OK:
		_fail("Could not start a game on port %d (%s)." % [port, error_string(err)])
		return err
	multiplayer.multiplayer_peer = peer
	(multiplayer as SceneMultiplayer).max_sync_packet_size = SYNC_ROOM
	players = {1: player_name}
	races = {1: race}
	names = {}
	_silent = {}
	# Free the discovery port so another copy on this PC can still find us.
	_listener.close()
	_announcer = PacketPeerUDP.new()
	_announcer.set_broadcast_enabled(true)
	_announce_timer = 0.0
	_announce()
	_start_announcing()
	session_started.emit()
	players_changed.emit()
	return OK


## Practice alone: no network at all, nothing is hosted.
func start_offline() -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players = {1: player_name}
	races = {1: race}
	_announcer = null
	_stop_announcing()
	session_started.emit()
	players_changed.emit()


func set_setting(key: String, value) -> void:
	if not multiplayer.is_server():
		return
	settings[key] = value
	if is_online():
		_sync_settings.rpc(settings, _describe(key))
	else:
		_sync_settings(settings, _describe(key))


func _describe(key: String) -> String:
	if key == "bots":
		return "Host changed bots to: %s" % BOT_MODES[settings.bots]
	if key == "shot_speed":
		return "Host changed shot speed to: %s" % Clarity.SPEED_NAMES[Clarity.SPEEDS.find(float(settings.shot_speed))]
	return "Host changed %s" % key


@rpc("authority", "call_local", "reliable")
func _sync_settings(data: Dictionary, note: String) -> void:
	settings = data
	settings_received = true
	settings_changed.emit(note)


const SYNC_ROOM := 1350   # bytes, Godot's own: one packet on the wire

## Host: a ship of so many parts must fit into one sync packet. Godot sends a
## bigger state not at all: a ship of 420 parts stood still for ever on a
## friend's screen, and an Outpost under EMP fire for as long as parts were off
## (28 Dec). What is over the wire's size goes out in pieces. About 700 bytes
## for any ship, and per part up to: store 1, tile's air 1.3, off 1.25, starts
## again 1, on 0.13, doors and charges; 28 for each fire and each hole: a burning
## Outpost stood still on a friend's screen from 26 of them on (QA, 29 Dec).
func make_room_for(parts: int, burning := 0) -> void:
	var api := multiplayer as SceneMultiplayer
	if api != null and multiplayer.is_server():
		api.max_sync_packet_size = maxi(api.max_sync_packet_size, 900 + 6 * parts + 32 * burning)


## Host, a few times a second: room for what burns now, and no more. A packet
## over the wire's size goes in pieces, and all is lost with one of them.
func fit_room(ships: Dictionary) -> void:
	var api := multiplayer as SceneMultiplayer
	if api == null:
		return
	var need := SYNC_ROOM
	for id in ships:
		var s: Node = ships[id]
		need = maxi(need, 900 + 6 * s.types.size() + 32 * (s.fires.size() + s.breaches.size() + 12))   # 12 more may catch fire until the next look
	if api.max_sync_packet_size != need:
		api.max_sync_packet_size = need


func join(ip: String, port: int = GAME_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		_fail("Could not connect to %s:%d (%s)." % [ip, port, error_string(err)])
		return err
	multiplayer.multiplayer_peer = peer
	return OK


## Menu lines when a session ends from the host's side (vision, QA r16).
const HOST_ENDED := "The host ended the game."
const LOST_HOST := "Lost connection to the host."
const STOOD_STILL := "Your PC stood still too long and lost the game. Join again: your place is kept."
const HOST_QUIET_SECS := 3.0
const HOST_DROP_SECS := 15.0
var _last_beat := 0   # client: ticks of the host's last heartbeat
var _beat_at := 0     # ticks of our own last sign of life
var _quiet_label: Label


## Host -> clients, twice a second, from the frame: proof the host is alive.
@rpc("authority", "unreliable")
func _beat() -> void:
	_last_beat = Time.get_ticks_msec()


func host_quiet_secs() -> float:
	if multiplayer.multiplayer_peer == null or multiplayer.is_server() or not is_online() or _last_beat == 0:
		return 0.0
	return (Time.get_ticks_msec() - _last_beat) / 1000.0


var _last_frame := 0   # ms, when _step_heartbeat last ran
var _last_hang := 0    # ms, end of our own last long frame (guard)
var _hung := 0         # ms our own long frames took, one soon after the other


## Why the line is cut without a goodbye. A PC that stood still for so long was
## let go by the host (FRIEND_DROP_SECS), which plays on: it did not end the
## game. This frame's own hang is not in _hung yet: the news comes first.
func _cut_words() -> String:
	var now := Time.get_ticks_msec()
	var still := (now - _last_frame if _last_frame != 0 else 0) + (_hung if now - _last_hang < 20000 else 0)
	return STOOD_STILL if still > int(FRIEND_DROP_SECS * 500.0) else HOST_ENDED


func _step_heartbeat(delta: float) -> void:
	# By the clock: Godot cuts `delta` to 8 physics steps, so a host at one long
	# frame every 1.7 s told of itself every 6.8 s, and a slower one lost its friends.
	var due := Time.get_ticks_msec() - _beat_at >= 500
	if due and is_online() and multiplayer.is_server() and players.size() > 1:
		_beat_at = Time.get_ticks_msec()
		_beat.rpc()
	if is_online() and multiplayer.is_server():
		# By the frame's own delta, never the clock: a host that hung for
		# seconds must not call everyone silent.
		for id in players:
			if id != 1:
				_silent[id] = float(_silent.get(id, 0.0)) + delta
	elif is_online() and _last_beat != 0:
		if due:
			_beat_at = Time.get_ticks_msec()
			_alive.rpc_id(1)
	# Our own frame stalled: no verdict on the host. By the clock, because
	# Godot cuts `delta` to 8 physics steps (0.13 s) however long a frame took.
	var now := Time.get_ticks_msec()
	if _last_frame != 0 and now - _last_frame > 1000 and _last_beat != 0:
		# Each frame still counts 1 s, so a PC at 1 frame/s hears of a lost host too.
		_last_beat = mini(now, _last_beat + now - _last_frame - 1000)
		_hung = now - _last_frame + (_hung if now - _last_hang < 20000 else 0)
		_last_hang = now
	_last_frame = now
	var q := host_quiet_secs()
	if q >= HOST_DROP_SECS:
		# After a stand of our own that long the host let us go: it is not lost.
		_fail(STOOD_STILL if _hung > int(FRIEND_DROP_SECS * 1000.0) and now - _last_hang < 20000 else LOST_HOST)
		q = 0.0
	var show := q >= HOST_QUIET_SECS
	if show and (_quiet_label == null or not _quiet_label.visible) and Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--host-leave-test=")):
		var ep := multiplayer.multiplayer_peer as ENetMultiplayerPeer
		print("HOSTLEAVE client quiet: status %d, server peer state %s" % [multiplayer.multiplayer_peer.get_connection_status(), str(ep.get_peer(1).get_state()) if ep and ep.get_peer(1) else "none"])
	if show and _quiet_label == null:
		var layer := CanvasLayer.new()
		layer.layer = 120
		add_child(layer)
		_quiet_label = Label.new()
		_quiet_label.add_theme_font_size_override("font_size", 26)
		_quiet_label.add_theme_color_override("font_color", Color("ffe6a8"))
		_quiet_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_quiet_label.add_theme_constant_override("outline_size", 8)
		_quiet_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		layer.add_child(_quiet_label)
	if _quiet_label:
		_quiet_label.visible = show
		if show:
			_quiet_label.text = "HOST NOT RESPONDING  %d s\nThe game ends for you at %d s if the host does not answer." % [int(q), int(HOST_DROP_SECS)]
			var vw := get_viewport().get_visible_rect().size
			_quiet_label.size = Vector2(vw.x, 80)
			_quiet_label.position = Vector2(0, vw.y * 0.18)


## Where the HOST NOT RESPONDING words are right now (empty when hidden), so
## HUD lines step off them.
func quiet_rect() -> Rect2:
	if _quiet_label == null or not _quiet_label.visible:
		return Rect2()
	var f: Font = _quiet_label.get_theme_font("font")
	var w := 0.0
	for ln in _quiet_label.text.split("\n"):
		w = maxf(w, f.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x)
	var r := _quiet_label.get_global_rect()
	return Rect2(r.position.x + (r.size.x - w) / 2.0 - 8.0, r.position.y, w + 16.0, 80.0)


## Host window closed: close the session properly so clients hear "The host
## ended the game." at once instead of waiting out the silence.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and multiplayer.multiplayer_peer is ENetMultiplayerPeer and multiplayer.is_server():
		var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
		for p in multiplayer.get_peers():
			if mp.get_peer(p):
				mp.get_peer(p).peer_disconnect()
		for i in 10:   # the app is closing: service the goodbye for 0.5 s
			mp.poll()
			OS.delay_msec(50)
		mp.close()


func leave() -> void:
	settings_received = false
	_last_beat = 0
	var old := multiplayer.multiplayer_peer
	var on: bool = old != null and old.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED   # one the host closed has no id to ask for
	if on and old is ENetMultiplayerPeer and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		# Host: says goodbye until each client has left, then closes. Clients
		# read "The host ended the game." (QA r17).
		multiplayer.multiplayer_peer = null
		_service_then_close(old)
	else:
		if old:
			old.close()
		multiplayer.multiplayer_peer = null
	_announcer = null
	_stop_announcing()
	players.clear()
	start_listening()
	players_changed.emit()


## What the host sends its friends when it ends the game: a raw packet
## (SceneMultiplayer's NETWORK_COMMAND_RAW = 3, it arrives as peer_packet).
const GOODBYE := "lc-goodbye"
const GOODBYE_SECS := 60.0
var _leaving: MultiplayerPeer   # still saying goodbye; hosting again ends it (same port)


## Said five times a second until everyone is gone. One reliable goodbye was
## not enough: a PC that draws a frame every few seconds has a full buffer when
## it comes, and ENet tries again only after 9 s and more at such a ping.
## A normal PC is gone within a frame; the long wait is for one that hangs.
func _service_then_close(old: MultiplayerPeer) -> void:
	var host := (old as ENetMultiplayerPeer).host
	var bye := PackedByteArray([3]) + GOODBYE.to_ascii_buffer()
	_leaving = old
	for ep: ENetPacketPeer in (host.get_peers() if host else []):
		# ENet gives up on a friend that is silent for 5 s and more: a hanging
		# PC was dropped here before it had heard the goodbye.
		if ep.get_state() == ENetPacketPeer.STATE_CONNECTED:
			ep.set_timeout(32, int(GOODBYE_SECS * 1000.0), int(GOODBYE_SECS * 1000.0))
	for i in int(GOODBYE_SECS * 10.0):
		var here := false
		for ep: ENetPacketPeer in (host.get_peers() if host else []):
			if ep.get_state() == ENetPacketPeer.STATE_CONNECTED:
				here = true
				if i % 2 == 0:
					ep.send(0, bye, ENetPacketPeer.FLAG_UNSEQUENCED)
		if not here:
			break
		if i == 0:
			host.flush()   # out at once, also when the game closes now
		await get_tree().create_timer(0.1, true, false, true).timeout
		if _leaving != old:
			return   # host() closed it
		old.poll()
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--host-leave-test=")):
		var st := []
		for ep in (host.get_peers() if host else []):
			st.append(ep.get_state())
		print("HOSTLEAVE host peers after goodbye: %s" % str(st))
	_leaving = null
	old.close()


func is_online() -> bool:
	return multiplayer.multiplayer_peer != null \
		and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer


func is_offline_session() -> bool:
	return multiplayer.multiplayer_peer is OfflineMultiplayerPeer and not players.is_empty()


func games() -> Array:
	return _games.values().filter(func(g): return g.version == version)


## Games on the network this copy cannot join: another version. What one of the
## two does not know the other draws wrong (a changed ship's doors, v0.23).
func other_games() -> Array:
	return _games.values().filter(func(g): return g.version != version)


## Which one both should have is said, or two friends each fetch the other's.
func other_version(g: Dictionary) -> String:
	var newer: String = g.version if g.version.begins_with("v") and g.version.naturalnocasecmp_to(version) > 0 else version
	return "%s has %s, you have %s. Both need %s." % [g.name, g.version, version, newer]


# --- Player list ------------------------------------------------------------

func _on_connected_to_server() -> void:
	var ep := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if ep and ep.get_peer(1):
		ep.get_peer(1).set_timeout(32, int(HOST_DROP_SECS * 1000.0) + 5000, int(HOST_DROP_SECS * 1000.0) + 15000)
	# A host that vanishes (crash, cable): the client shows HOST NOT
	# RESPONDING after HOST_QUIET_SECS and leaves at HOST_DROP_SECS, not after
	# ENet's 30 s default (QA r17). Not sooner: a host generating a big galaxy
	# stalls up to ~10 s and must not lose its players.
	_last_beat = Time.get_ticks_msec()
	_register.rpc_id(1, player_name, race, version)
	session_started.emit()


## How long a friend's PC may stand still before the host lets it go. ENet's
## own 5 s and more dropped slow PCs in the middle of loading a match, and they
## did not notice until the host was gone (guard: tools/host_leave_lan.sh).
const FRIEND_DROP_SECS := 30.0


func _on_peer_connected(id: int) -> void:
	# Clients announce their name through _register.
	var ep := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if multiplayer.is_server() and ep and ep.get_peer(id):
		ep.get_peer(id).set_timeout(32, int(FRIEND_DROP_SECS * 1000.0), int(FRIEND_DROP_SECS * 1000.0) + 10000)


func _on_peer_disconnected(id: int) -> void:
	_silent.erase(id)
	races.erase(id)
	if players.erase(id) and multiplayer.is_server():
		_sync_players.rpc(players)
	players_changed.emit()


## Two people without a name read "Player" and "Player 2"; a typed name stays as it is.
static func free_name(typed: String, taken: Array) -> String:
	if typed != "" and typed != NAMELESS:
		return typed
	var k := 1
	while (NAMELESS if k == 1 else "%s %d" % [NAMELESS, k]) in taken:
		k += 1
	return NAMELESS if k == 1 else "%s %d" % [NAMELESS, k]


@rpc("any_peer", "reliable")
func _register(name: String, picked := "human", theirs := "") -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if theirs != version:   # joined by a typed address: the list does not offer such a game
		_refused.rpc_id(id, {"name": "This game", "version": version})
		return
	print("VERSION let in %s" % name)
	_drop_silent(name.strip_edges().left(24), id)
	players[id] = free_name(name.strip_edges().left(24), players.values())
	races[id] = picked if Skill.RACES.has(picked) else "human"
	_sync_players.rpc(players)
	_sync_settings.rpc_id(id, settings, "ALL PLAYERS TOGETHER: bots fly the other teams" if settings.get("together", false) and settings.get("mode", "galaxy") == "galaxy" else "Match settings: bots %s" % BOT_MODES[settings.bots])
	names[id] = players[id]
	friend_in.emit(id)
	players_changed.emit()


@rpc("authority", "reliable")
func _refused(g: Dictionary) -> void:
	print("VERSION refused: ", other_version(g))
	_fail(other_version(g))


## Host: whoever ever joined, by id; kept after they leave, so a friend who
## comes back under the same name gets their old place (CombatArena).
var names: Dictionary = {}
const SILENT_SECS := 4.0     # no word for so long = that game is gone
var _silent: Dictionary = {}   # peer -> seconds since its last word


## Client -> host, twice a second.
@rpc("any_peer", "unreliable")
func _alive() -> void:
	if multiplayer.is_server():
		_silent[multiplayer.get_remote_sender_id()] = 0.0


## A friend whose game crashed is back before their old connection ran out
## (QA round 48): the dead one goes now, or they would count twice and could
## land on the other team. Two friends of one name both speak: both stay.
func _drop_silent(who: String, but: int) -> void:
	for old in players.keys():
		if old == 1 or old == but or players[old] != who or float(_silent.get(old, 0.0)) < SILENT_SECS:
			continue
		var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
		if mp and mp.get_peer(old):
			mp.disconnect_peer(old, true)
		if players.has(old):   # forced: nobody else is told
			multiplayer.peer_disconnected.emit(old)


@rpc("authority", "reliable")
func _sync_players(list: Dictionary) -> void:
	players = list
	players_changed.emit()


# --- LAN discovery ----------------------------------------------------------

func start_listening() -> void:
	if _listener.is_bound():
		return
	_listener.set_broadcast_enabled(true)
	var err := _listener.bind(DISCOVERY_PORT)
	if err != OK:
		push_warning("LAN discovery unavailable: %s" % error_string(err))


func _announce() -> void:
	var msg := JSON.stringify({
		"p": PROTOCOL,
		"v": version,
		"name": "%s's game" % player_name,
		"port": GAME_PORT,
		"players": players.size(),
		"bots": settings.bots,
		"mode": str(settings.get("mode", "test")),   # the menu says what kind of game it is
	})
	_ann_mutex.lock()
	_ann_msg = msg.to_utf8_buffer()
	_ann_mutex.unlock()


func _start_announcing() -> void:
	_stop_announcing()
	_ann_run = true
	_ann_thread = Thread.new()
	_ann_thread.start(_announce_loop.bind(_announcer))


func _stop_announcing() -> void:
	_ann_run = false
	if _ann_thread and _ann_thread.is_started():
		_ann_thread.wait_to_finish()
	_ann_thread = null


## Announce thread: sends the latest message every ANNOUNCE_INTERVAL, whatever
## the frame rate. It owns its socket; the frame never touches it.
func _announce_loop(sock: PacketPeerUDP) -> void:
	sock.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	while _ann_run:
		_ann_mutex.lock()
		var msg := _ann_msg
		_ann_mutex.unlock()
		if not msg.is_empty():
			sock.put_packet(msg)
		for i in int(ANNOUNCE_INTERVAL * 10.0):
			if not _ann_run:
				break
			OS.delay_msec(100)


func _exit_tree() -> void:
	_stop_announcing()


## Guard (--announce-test, headless): host, then stall the main thread for
## 5 s like a hitching galaxy host; a listener must still hear the game at
## least 4 times. Fails if announcing ever goes back to the frame.
func run_announce_test() -> void:
	host()
	var ear := PacketPeerUDP.new()
	ear.bind(DISCOVERY_PORT)
	OS.delay_msec(5000)   # one 5 s frame
	var heard := 0
	while ear.get_available_packet_count() > 0:
		var m = JSON.parse_string(ear.get_packet().get_string_from_utf8())
		if m is Dictionary and m.get("p") == PROTOCOL:
			heard += 1
	ear.close()
	print("ANNOUNCE TEST %s: heard %d announces during a 5 s stall (need 4)" % ["PASS" if heard >= 4 else "FAIL", heard])
	_stop_announcing()
	get_tree().quit(0 if heard >= 4 else 1)


func _poll_discovery() -> void:
	var changed := false
	var now := Time.get_ticks_msec() / 1000.0
	while _listener.is_bound() and _listener.get_available_packet_count() > 0:
		var data := _listener.get_packet().get_string_from_utf8()
		var ip := _listener.get_packet_ip()
		var msg = JSON.parse_string(data)
		if typeof(msg) != TYPE_DICTIONARY or not str(msg.get("p", "")).begins_with("light-chasers/"):
			continue
		var key := "%s:%d" % [ip, int(msg.get("port", GAME_PORT))]
		if not _games.has(key):
			changed = true
		_games[key] = {
			"ip": ip,
			"port": int(msg.get("port", GAME_PORT)),
			"name": str(msg.get("name", "Game")),
			"players": int(msg.get("players", 0)),
			"mode": str(msg.get("mode", "test")),
			"version": str(msg.get("v", "an older version")),
			"seen": now,
		}
	for key in _games.keys():
		if now - _games[key].seen > GAME_TIMEOUT:
			_games.erase(key)
			changed = true
	if changed:
		games_changed.emit(games())


# --- Helpers ------------------------------------------------------------------

## Why the last session ended, for the menu a client lands on (QA r16: the
## host quit and the client was back in the menu with no word).
var last_fail := ""


func _fail(reason: String) -> void:
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--host-leave-test=")):
		print("HOSTLEAVE session ended at %d ms: %s" % [Time.get_ticks_msec(), reason])
	last_fail = reason
	leave()
	session_failed.emit(reason)


const WHO_PATH := "user://player.cfg"

## The name typed on the start page stays for the next start.
func keep_name(n: String) -> void:
	player_name = n
	var cf := ConfigFile.new()
	cf.set_value("player", "name", n)
	cf.save(WHO_PATH)


func _default_name() -> String:
	var cf := ConfigFile.new()
	if cf.load(WHO_PATH) == OK:
		var kept := str(cf.get_value("player", "name", "")).strip_edges()
		if kept != "":
			return kept.left(24)
	for key in ["USERNAME", "USER"]:
		var v := OS.get_environment(key)
		if v != "":
			return v.left(24)
	return NAMELESS


## Big screens (G 2026-12-18: responsive): every HUD and menu is laid out for
## a 900-line window, so on taller windows the whole 2D layer scales up to
## match (1080p = 1.2x, 1440p = 1.6x) and text stays the same share of the
## screen. Smaller windows keep real pixels (panels shrink themselves there).
## The 3D view always renders at the window's own resolution.
static var ui_scale := 1.0


const MIN_UI := Vector2i(1280, 720)


func _fit_ui() -> void:
	var root := get_tree().root
	var sz := Vector2(root.size)
	var k := clampf(minf(sz.y / 900.0, sz.x / 1280.0), 1.0, 4.0)
	k = snappedf(k, 0.05)
	# 1280x720 is the smallest size the game is laid out for (vision, 19 Dec:
	# every screen is reviewed there; at 960x540 the ship bar covered the
	# weapon bar). The window cannot be dragged smaller, and a picture that
	# is smaller anyway (a tiny display, a forced size) is the 1280x720
	# layout scaled down as a whole, never laid out at fewer pixels.
	if root.min_size == Vector2i.ZERO and DisplayServer.get_name() != "headless":
		var usable: Vector2i = DisplayServer.screen_get_usable_rect(root.current_screen).size
		if usable.x >= MIN_UI.x and usable.y >= MIN_UI.y:
			root.min_size = MIN_UI
	if sz.x < MIN_UI.x - 0.5 or sz.y < MIN_UI.y - 0.5:
		k = maxf(0.3, minf(sz.x / float(MIN_UI.x), sz.y / float(MIN_UI.y)))
	ui_scale = k
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.content_scale_size = Vector2i.ZERO
	if not is_equal_approx(root.content_scale_factor, k):
		root.content_scale_factor = k
