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

const GAME_PORT := 47000
const DISCOVERY_PORT := 47001
const MAX_PLAYERS := 10
const ANNOUNCE_INTERVAL := 1.0
## Clients drop a game they have not heard from for this long. The host
## announces from its own thread (_announce_loop), so a slow or hitching host
## (galaxy generation, a weak laptop) keeps announcing; the margin covers a
## few lost broadcast packets.
const GAME_TIMEOUT := 6.0
const PROTOCOL := "light-chasers/0"

var player_name := "Pilot"
## peer_id -> name. Kept in sync by the host.
var players: Dictionary = {}
## Match settings chosen by the host. Every player always sees them.
## bots: 0 = off, 1 = fill every empty seat, 2 = only the team with fewer players,
## 3 = target dummies (no bots; enemy ships sit still), 4 = moving dummies
## (bots fly the enemy ships but never fire; no bots on human teams)
var settings: Dictionary = {"bots": 1}
const BOT_MODES := ["Off", "Fill every empty seat", "Only the smaller team",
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
## "ip:port" -> {ip, port, name, players, seen}
var _games: Dictionary = {}


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		get_tree().root.size_changed.connect(_fit_ui)
		_fit_ui()
	player_name = _default_name()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(func(): _fail("Could not reach the host."))
	multiplayer.server_disconnected.connect(func(): _fail(HOST_ENDED if _host_ended else LOST_HOST))
	start_listening()
	if "--announce-test" in OS.get_cmdline_user_args():
		run_announce_test.call_deferred()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--host-leave-test="):
			_host_leave_test.call_deferred(a.trim_prefix("--host-leave-test="))


## Guard (tools/host_leave_lan.sh): host role leaves 5 s after a client is in;
## client role passes when the menu it lands on says why (want = ended|lost).
func _host_leave_test(role: String) -> void:
	var t0 := Time.get_ticks_msec()
	if role == "host":
		while players.size() < 2 and Time.get_ticks_msec() - t0 < 60000:
			await get_tree().create_timer(0.5).timeout
		await get_tree().create_timer(5.0).timeout
		print("HOSTLEAVE host: leaving with %d players" % players.size())
		leave()
		await get_tree().create_timer(2.0).timeout
		get_tree().quit(0)
		return
	var want := HOST_ENDED if role == "ended" else LOST_HOST
	var was_in := false
	while Time.get_ticks_msec() - t0 < 120000:
		await get_tree().create_timer(0.5).timeout
		was_in = was_in or players.size() >= 2
		var sc := get_tree().current_scene
		if was_in and players.is_empty() and sc and sc.scene_file_path.ends_with("main_menu.tscn") and sc.get("_status"):
			var got := str(sc._status.text)
			print("HOSTLEAVE %s: menu says '%s' (want '%s')" % ["PASS" if got == want else "FAIL", got, want])
			get_tree().quit(0 if got == want else 1)
			return
	print("HOSTLEAVE FAIL: never back in the menu with a reason")
	get_tree().quit(1)


func _process(delta: float) -> void:
	_poll_discovery()
	if _announcer:
		_announce_timer -= delta
		if _announce_timer <= 0.0:
			_announce_timer = ANNOUNCE_INTERVAL
			_announce()
	elif _ann_run:
		_stop_announcing()


# --- Sessions -------------------------------------------------------------

func host(port: int = GAME_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS)
	if err != OK:
		_fail("Could not start a game on port %d (%s)." % [port, error_string(err)])
		return err
	multiplayer.multiplayer_peer = peer
	players = {1: player_name}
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
var _host_ended := false   # client: the host said it is ending


## Host -> clients, just before the host closes: the next disconnect is the
## host ending the game, not a lost connection.
@rpc("authority", "reliable")
func _host_ending() -> void:
	_host_ended = true


## Host: tell every client the game is ending and push it out now (the peer
## closes right after, which would drop a queued packet).
func _tell_ending() -> void:
	if multiplayer.is_server() and is_online() and players.size() > 1:
		_host_ending.rpc()
		multiplayer.multiplayer_peer.poll()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_tell_ending()
		if multiplayer.multiplayer_peer:
			OS.delay_msec(200)
			multiplayer.multiplayer_peer.poll()


func leave() -> void:
	settings_received = false
	var telling := multiplayer.multiplayer_peer is ENetMultiplayerPeer and multiplayer.is_server() and players.size() > 1
	_tell_ending()
	_host_ended = false
	var old := multiplayer.multiplayer_peer
	multiplayer.multiplayer_peer = null
	if old and telling:
		# Let the goodbye leave before the peer closes (closing at once drops it).
		get_tree().create_timer(0.4, true, false, true).timeout.connect(func(): old.poll(); old.close())
	elif old:
		old.close()
	_announcer = null
	_stop_announcing()
	players.clear()
	start_listening()
	players_changed.emit()


func is_online() -> bool:
	return multiplayer.multiplayer_peer != null \
		and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer


func is_offline_session() -> bool:
	return multiplayer.multiplayer_peer is OfflineMultiplayerPeer and not players.is_empty()


func games() -> Array:
	return _games.values()


# --- Player list ------------------------------------------------------------

func _on_connected_to_server() -> void:
	_register.rpc_id(1, player_name)
	session_started.emit()


func _on_peer_connected(_id: int) -> void:
	pass  # Clients announce their name through _register.


func _on_peer_disconnected(id: int) -> void:
	if players.erase(id) and multiplayer.is_server():
		_sync_players.rpc(players)
	players_changed.emit()


@rpc("any_peer", "reliable")
func _register(name: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	players[id] = name.strip_edges().left(24) if name.strip_edges() != "" else "Pilot %d" % id
	_sync_players.rpc(players)
	_sync_settings.rpc_id(id, settings, "Match settings: bots %s" % BOT_MODES[settings.bots])
	players_changed.emit()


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
		"name": "%s's game" % player_name,
		"port": GAME_PORT,
		"players": players.size(),
		"bots": settings.bots,
		"mode": str(settings.get("mode", "test")),   # the menu says what SKIRMISH really joins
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
		if typeof(msg) != TYPE_DICTIONARY or msg.get("p") != PROTOCOL:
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
	last_fail = reason
	leave()
	session_failed.emit(reason)


func _default_name() -> String:
	for key in ["USERNAME", "USER"]:
		var v := OS.get_environment(key)
		if v != "":
			return v.left(24)
	return "Pilot"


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
