extends Node

## Manages multiplayer connections using ENetMultiplayerPeer (LAN) or
## RelayMultiplayerPeer (Online via WebSocket relay server).
## Registered as an autoload singleton. Contains no game logic —
## just connection lifecycle, player assignment, and session state.

## ONLINE = dedicated server (neither player is host). LESSON = a tutorial
## lesson: offline, the human at seat 0, seat 1 a scripted seat (no bot) —
## see SessionConfig.scripted_seats (hunterdurbin/godzilla-sim-issue-tracker#186).
enum Mode {SOLO, SOLO_BOT, HOST, CLIENT, ONLINE_HOST, ONLINE_CLIENT, ONLINE, LESSON}

## The human's seat in a LESSON match; the other seat is scripted.
const LESSON_HUMAN_SEAT: int = 0

signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
signal connection_failed()
signal game_starting()
## Host, before the match: its own link to the relay closed, and the room with
## it. The session is still the room's: whoever shows it calls
## leave_closed_room.
signal room_closed()
signal version_mismatch(local_version: String, remote_version: String)
signal version_verified_ok()
signal match_declined()  ## emitted on the joined client when the host declined to start the match
## Host of a LAN or relay match: the client's board can take the match's
## messages (_rpc_board_ready). GameBoard hands it to MatchHost.client_ready.
signal client_board_ready()
signal server_seated(room: String, player_id: int)  ## dedicated server assigned us a seat
signal server_room_created(code: String)  ## dedicated server created our room
signal server_error(code: String)  ## dedicated server rejected a request
signal server_lobby_update(info: Dictionary)  ## pre-match seat/deck status from the dedicated server
signal server_peer_present(player_id: int, connected: bool, grace_s: float)  ## opponent dropped/returned mid-match (dedicated server)

const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 2
const VERSION_TIMEOUT: float = 5.0
## Not the UpdateChecker autoload: it is not there yet when this one starts.
const UpdateCheckerScript := preload("res://scripts/services/update_checker.gd")
var GAME_VERSION: String = ProjectSettings.get_setting("application/config/version", "unknown")
## Master switch for online play's backend. false = the WebSocket relay
## (host-client, today's production behavior). true = the dedicated game
## server (authoritative, validated, reconnectable) — flip once the server
## is deployed. The lobbies, room listing, and reconnect flows all branch
## on this; LAN is unaffected either way.
const USE_DEDICATED_SERVER: bool = false

## The WebSocket relay. Variables so tests can retarget localhost.
var relay_host: String = "godzillatcg.com"
var relay_port: int = 12090
## Dedicated game server (replaces the relay for online play). One server
## runs per release channel — the HELLO handshake version-gates clients, so
## each build targets its own channel's port. Variables so tests/dev can
## retarget localhost (see --server-host/--server-port in _ready).
const SERVER_PORT_STABLE: int = 12101
const SERVER_PORT_UNSTABLE: int = 12111
var server_host: String = "godzillatcg.com"
var server_port: int = server_port_for(GAME_VERSION)
const WS_CONNECT_TIMEOUT: float = 10.0
const KEEPALIVE_INTERVAL: float = 25.0  ## Idle keepalive; stays under typical 30–60s proxy timeouts

var mode: Mode = Mode.SOLO
var local_player_id: int = -1
var host_peer_id: int = 1 ## Always peer 1 (server) for both LAN and relay
var peer_player_map: Dictionary = {} # {peer_id: player_id}
var opponent_connected: bool = false
var version_verified: bool = false
var is_in_game: bool = false  ## True while actively in GameBoard
var _room_code: String = ""
## The match's Format (GLOSSARY.md): a FormatValidator.FORMATS id, or ""
## (private/LAN). On the wire to the relay and the dedicated server (room
## query `mode=`, CREATE/START/rooms-list `"mode"`) it keeps the name `mode`:
## the relay runs outside this repo and reads that key.
## Every way into a room sets it with is_public_room (_set_room_format), so
## none starts with an earlier room's.
var format: String = ""
var is_public_room: bool = false
var bot_config: BotConfig = BotConfig.normal()
var bot_difficulty: BotConfig.Difficulty = BotConfig.Difficulty.NORMAL
var bot_seed: int = -1  ## Deterministic RNG seed for bot games (-1 = auto-generate)
## A local All Together table the setup screen started (SOLO_BOT mode;
## hunterdurbin/godzilla-sim-issue-tracker#234), read by
## SessionConfig.from_singletons for every match of the session, rematches
## included. Null = a Head-to-head game. Handoff state with one rule: the
## main menu's _ready clears it (every game starts from there), and so does
## a lobby's bot game (enter_lobby_bot_game), which never passes the menu.
var local_table: LocalTableSetup = null
var server_peer: GameServerPeer  ## Live bridge to the dedicated server (Mode.ONLINE)
var room_token: String = ""  ## Reconnect credential issued by the dedicated server

# --- Lobby-bot game state (Play vs Bot While You Wait) ---
var _lobby_resume_mode: Mode = Mode.SOLO
var _lobby_resume_pid: int = -1
var _lobby_resume_active: bool = false
var _lobby_queued_deck_name: String = ""  ## Deck the host queued with; restored on exit so bot-rematch deck swaps don't leak into PvP
var _keepalive_elapsed: float = 0.0
## A LAN or relay match was started from the lobby (start_lan_game on the
## host, _rpc_start_game on the client) or is being rejoined (join_online),
## until disconnect_game. A client that has it opened its board, or is about to.
var _match_started: bool = false
## Host: the client said its board is ready, on the connection it has now.
var _client_board_is_ready: bool = false
## Who may send this node's RPCs (from_host_only, from_authority,
## from_seated_client).
var _sender_guard: RpcSenderGuard = RpcSenderGuard.new()
## LAN and relay: how long the connected player may still take to send their
## version. It is that connection's alone: started when it is made, stopped
## wherever it ends.
var _version_timer: Timer


## The bare preset. A way into a bot match goes through BotMatchSetup, which
## adds the player's action speed and playstyle.
func set_bot_difficulty(difficulty: BotConfig.Difficulty) -> void:
	bot_difficulty = difficulty
	bot_config = BotConfig.from_difficulty(difficulty)


# --- Lobby-bot game (Play vs Bot While You Wait) ---

## Switch to SOLO_BOT mode for an in-lobby bot match, with the menu's bot as
## Solo v Bot has it. The relay peer, room code, and host state are
## intentionally preserved so the lobby keeps accepting joins.
func enter_lobby_bot_game() -> void:
	_lobby_resume_mode = mode
	_lobby_resume_pid = local_player_id
	_lobby_queued_deck_name = DecklistManager.get_player_deck_name(local_player_id)
	_lobby_resume_active = true
	mode = Mode.SOLO_BOT
	local_player_id = 0
	local_table = null # a lobby's bot game is Head-to-head
	BotMatchSetup.apply_saved_settings()
	# Dedicated server: gate the room so the match can't start while we're away.
	if server_peer != null:
		server_peer.send_control({"type": "BUSY"})


## Restore the saved lobby state. Does NOT touch the relay peer or room state —
## the lobby remains live across the bot match. Also restores the host's queued
## deck so any deck swaps during bot rematches don't carry into the PvP match.
func exit_lobby_bot_game() -> void:
	if not _lobby_resume_active:
		return
	mode = _lobby_resume_mode
	local_player_id = _lobby_resume_pid
	if not _lobby_queued_deck_name.is_empty():
		DecklistManager.select_deck_for_player(_lobby_resume_pid, _lobby_queued_deck_name)
	_lobby_resume_active = false
	_lobby_resume_mode = Mode.SOLO
	_lobby_resume_pid = -1
	_lobby_queued_deck_name = ""
	# Dedicated server: we're back in the lobby — allow the match to start.
	if mode == Mode.ONLINE and server_peer != null:
		server_peer.send_control({"type": "READY"})


func is_lobby_bot_game() -> bool:
	return _lobby_resume_active


func _ready() -> void:
	_version_timer = Timer.new()
	_version_timer.one_shot = true
	_version_timer.wait_time = VERSION_TIMEOUT
	_version_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_version_timer.timeout.connect(_on_version_timeout)
	add_child(_version_timer)

	# Dev/test overrides for the dedicated server target, e.g. editor
	# Run Instances with "-- --server-host=127.0.0.1" to playtest against a
	# locally running server.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--server-host="):
			server_host = arg.get_slice("=", 1)
			print("[NetworkManager] server_host override: %s" % server_host)
		elif arg.begins_with("--server-port="):
			server_port = int(arg.get_slice("=", 1))
			print("[NetworkManager] server_port override: %d" % server_port)


## The dedicated server a build of `version` looks for: the stable one, except
## for an unstable build and a Preview build, whose code is not out yet.
static func server_port_for(version: String) -> int:
	if version.contains("unstable") or UpdateCheckerScript.is_preview_version(version):
		return SERVER_PORT_UNSTABLE
	return SERVER_PORT_STABLE


func _process(delta: float) -> void:
	# Idle keepalive — send a no-op text frame while idling so the relay/server
	# TCP path doesn't get killed by an idle proxy timeout. Relay: while
	# waiting for an opponent. Dedicated server: always (the server enforces
	# an idle timeout, so the heartbeat must keep flowing even mid-match
	# during long opponent turns).
	var peer := multiplayer.multiplayer_peer
	var idle := false
	if peer is RelayMultiplayerPeer:
		idle = not opponent_connected
	elif peer is GameServerPeer:
		idle = true
	if idle:
		_keepalive_elapsed += delta
		if _keepalive_elapsed >= KEEPALIVE_INTERVAL:
			_keepalive_elapsed = 0.0
			peer.send_keepalive()
	else:
		_keepalive_elapsed = 0.0


func change_scene(path: String) -> void:
	## Change scene safely — disables input on the current scene first to prevent
	## "_push_unhandled_input_internal: !is_inside_tree()" warnings.
	var tree := get_tree()
	var current := tree.current_scene
	if current:
		current.process_mode = Node.PROCESS_MODE_DISABLED
	# Defer to next frame so the process mode change takes effect first
	tree.call_deferred("change_scene_to_file", path)


## The room being entered has this format and listing; "" and false for LAN
## and private rooms, and when a room could not be entered.
func _set_room_format(p_format: String = "", p_is_public: bool = false) -> void:
	format = p_format
	is_public_room = p_is_public


# --- LAN ---

# Every way of opening or joining a room, here and on the relay below, closes
# the earlier one first: a room outlives its joiner, and a client keeps its
# dead connection until the next (hunterdurbin/godzilla-sim-issue-tracker#413).

func host_game(port: int = DEFAULT_PORT) -> Error:
	disconnect_game() # the earlier room, which may hold this port
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		return err

	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

	_set_room_format()
	mode = Mode.HOST
	host_peer_id = 1
	local_player_id = 0
	peer_player_map[1] = 0 # Server's own peer ID is always 1
	return OK


func join_game(ip: String, port: int = DEFAULT_PORT) -> Error:
	disconnect_game()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		return err

	multiplayer.multiplayer_peer = peer
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	_set_room_format()
	mode = Mode.CLIENT
	host_peer_id = 1
	return OK


# --- Online (WebSocket relay) ---

## Connect to the relay server and create a room. On success, get_game_code()
## returns the room code to share with the opponent.
func host_online() -> Error:
	disconnect_game()
	_room_code = _generate_room_code()
	_set_room_format()
	var relay_peer := RelayMultiplayerPeer.new()
	var url := "ws://%s:%d/%s" % [relay_host, relay_port, _room_code]
	var err := relay_peer.connect_as_host(url)
	if err != OK:
		return err

	multiplayer.multiplayer_peer = relay_peer

	# Connect signals before waiting so we don't miss peer_connected
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

	# Wait for WebSocket to open (host becomes CONNECTED immediately)
	err = await _wait_for_relay_connection(relay_peer)
	if err != OK:
		multiplayer.multiplayer_peer = null
		if multiplayer.peer_connected.is_connected(_on_peer_connected):
			multiplayer.peer_connected.disconnect(_on_peer_connected)
		if multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
			multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)
		return err

	multiplayer.server_disconnected.connect(_on_room_link_closed)
	mode = Mode.ONLINE_HOST
	host_peer_id = 1
	local_player_id = 0
	peer_player_map[1] = 0 # Host is player 0
	return OK


## Connect to the relay server and create a public room. Same as host_online()
## but appends ?public=true so the relay server lists it for other players.
## p_format: a FormatValidator.FORMATS id (e.g. "rumble_west", "unrestricted")
func host_public(p_format: String = "rumble_west") -> Error:
	disconnect_game()
	_room_code = _generate_room_code()
	_set_room_format(p_format, true)
	var relay_peer := RelayMultiplayerPeer.new()
	var host_name := ChatFilter.filter(GameSettings.player_name).uri_encode()
	var url := "ws://%s:%d/%s?public=true&version=%s&name=%s&mode=%s" % [relay_host, relay_port, _room_code, GAME_VERSION, host_name, format.uri_encode()]
	var err := relay_peer.connect_as_host(url)
	if err != OK:
		return err

	multiplayer.multiplayer_peer = relay_peer

	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

	err = await _wait_for_relay_connection(relay_peer)
	if err != OK:
		multiplayer.multiplayer_peer = null
		if multiplayer.peer_connected.is_connected(_on_peer_connected):
			multiplayer.peer_connected.disconnect(_on_peer_connected)
		if multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
			multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)
		return err

	multiplayer.server_disconnected.connect(_on_room_link_closed)
	mode = Mode.ONLINE_HOST
	host_peer_id = 1
	local_player_id = 0
	peer_player_map[1] = 0
	return OK


## Fetch the public room list — from the relay (which filters by the version
## param) or the dedicated server's HTTP endpoint on server_port + 1
## (versions are gated at HELLO there), depending on USE_DEDICATED_SERVER.
## Returns an Array of Dictionaries: [{"code": "ABC123", "players": 1, "mode": "rumble_west"}, ...]
## Returns an empty Array on failure.
## p_format: filter to a specific format, or "" for all formats.
func fetch_public_rooms(p_format: String = "") -> Array:
	var http := HTTPRequest.new()
	add_child(http)
	var url: String
	if USE_DEDICATED_SERVER:
		url = "http://%s:%d/rooms?version=%s" % [server_host, server_port + 1, GAME_VERSION]
	else:
		url = "http://%s:%d/rooms?version=%s" % [relay_host, relay_port, GAME_VERSION]
	if not p_format.is_empty():
		url += "&mode=%s" % p_format.uri_encode()
	var err := http.request(url)
	if err != OK:
		http.queue_free()
		return []
	var result: Array = await http.request_completed
	http.queue_free()
	var response_code: int = result[1]
	var body: PackedByteArray = result[3]
	if response_code != 200:
		return []
	var json_str := body.get_string_from_utf8()
	var parsed = JSON.parse_string(json_str)
	if parsed is Array:
		return parsed
	return []


## Connect to a host's room via the relay server using their room code.
## p_format and p_is_public: the room's, where they are known already (a
## reconnect); the host sends them once connected (_rpc_assign_format).
## rejoining: the caller opens the board of a match under way itself, so the
## host's start message opens none.
func join_online(game_code: String, p_format: String = "", p_is_public: bool = false,
		rejoining: bool = false) -> Error:
	print("[NetworkManager] join_online('%s') start" % game_code)
	disconnect_game()
	_room_code = game_code
	_set_room_format(p_format, p_is_public)
	var relay_peer := RelayMultiplayerPeer.new()
	var url := "ws://%s:%d/%s" % [relay_host, relay_port, game_code]
	var err := relay_peer.connect_as_client(url)
	if err != OK:
		print("[NetworkManager] join_online: connect_as_client failed: %d" % err)
		_set_room_format()
		return err

	multiplayer.multiplayer_peer = relay_peer

	# Set mode before connecting signals — connected_to_server fires during the
	# await below, and listeners check is_multiplayer() which requires mode != SOLO.
	mode = Mode.ONLINE_CLIENT
	host_peer_id = 1
	_match_started = rejoining

	# Connect signals before waiting — connected_to_server fires when the relay
	# peer transitions to CONNECTED (after the relay confirms the host is present).
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	# Wait for relay connection + host discovery
	err = await _wait_for_relay_connection(relay_peer)
	if err != OK:
		print("[NetworkManager] join_online: relay connection failed: %d" % err)
		multiplayer.multiplayer_peer = null
		if multiplayer.connected_to_server.is_connected(_on_connected_to_server):
			multiplayer.connected_to_server.disconnect(_on_connected_to_server)
		if multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
			multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)
		if multiplayer.server_disconnected.is_connected(_on_server_disconnected):
			multiplayer.server_disconnected.disconnect(_on_server_disconnected)
		mode = Mode.SOLO
		host_peer_id = 1
		_match_started = false
		_set_room_format()
		return err
	print("[NetworkManager] join_online: connected OK, version_verified=%s" % version_verified)
	return OK


func disconnect_game() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null

	# Disconnect signals safely
	if multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.disconnect(_on_peer_connected)
	if multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)
	if multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.disconnect(_on_connected_to_server)
	if multiplayer.connection_failed.is_connected(_on_connection_failed):
		multiplayer.connection_failed.disconnect(_on_connection_failed)
	if multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.disconnect(_on_server_disconnected)
	if multiplayer.server_disconnected.is_connected(_on_room_link_closed):
		multiplayer.server_disconnected.disconnect(_on_room_link_closed)
	mode = Mode.SOLO
	host_peer_id = 1
	local_player_id = -1
	server_peer = null
	room_token = ""
	peer_player_map.clear()
	opponent_connected = false
	_version_timer.stop()
	version_verified = false
	is_in_game = false
	_room_code = ""
	format = ""
	is_public_room = false
	_lobby_resume_active = false
	_lobby_resume_mode = Mode.SOLO
	_lobby_resume_pid = -1
	_lobby_queued_deck_name = ""
	_keepalive_elapsed = 0.0
	_match_started = false
	_client_board_is_ready = false


func is_multiplayer() -> bool:
	return mode != Mode.SOLO and mode != Mode.SOLO_BOT and mode != Mode.LESSON


func is_host() -> bool:
	return mode == Mode.HOST or mode == Mode.ONLINE_HOST


## Host, once its room has closed (room_closed, or room_is_open says so): ends
## the session, so the player can host again. Returns the strings.csv key of
## what every screen that hosted the room says.
func leave_closed_room() -> String:
	disconnect_game()
	return "STR_ONLINE_ROOM_CLOSED"


## Host (LAN or relay): the room still takes a player. It outlives its joiner;
## a relay room does not outlive the host's own link.
func room_is_open() -> bool:
	if not is_host():
		return false
	var relay_peer := multiplayer.multiplayer_peer as RelayMultiplayerPeer
	return relay_peer == null or relay_peer.has_link()


func is_local_player_turn(current_player_id: int) -> bool:
	if mode == Mode.SOLO:
		return true
	if mode == Mode.SOLO_BOT:
		return current_player_id == local_player_id
	return current_player_id == local_player_id


## Returns the game code to share with the opponent (room code for relay).
func get_game_code() -> String:
	return _room_code


func get_local_player_id() -> int:
	return local_player_id


## Host (LAN or relay): start the match with the connected client. Both sides
## open their boards; the host's begins the match once the client's is ready
## (awaits_client_board).
func start_lan_game() -> void:
	game_starting.emit()
	_match_started = true
	_client_board_is_ready = false
	_rpc_start_game.rpc(false)
	_open_board()


## Overridable: unit tests have no scene to change.
func _open_board() -> void:
	get_tree().change_scene_to_file("res://scenes/board/GameBoard.tscn")


## Host: a relay room outlives its client's app. One that is back in the
## room's lobby after the start never heard of it, or has no board any more:
## it hears again, once its version is known to match
## (hunterdurbin/godzilla-sim-issue-tracker#397). A client whose board is open
## ignores it. Not on LAN, where the drop ended the match, nor in a public
## room, which the relay lists again: anyone may have joined it.
func _start_again_if_awaited(peer_id: int) -> void:
	if mode == Mode.ONLINE_HOST and not is_public_room and awaits_client_board():
		_send_start_again(peer_id)


## Overridable: unit tests have no connection.
func _send_start_again(peer_id: int) -> void:
	_rpc_start_game.rpc_id(peer_id, true)


# --- The client's board (LAN and relay) ---
# A message for a board that does not exist yet is lost, so the host begins
# the match only once the client says its board is ready
# (hunterdurbin/godzilla-sim-issue-tracker#397). The dedicated server does the
# same with BOARD_READY (_start_online_game). It is this node's RPC, not
# MultiplayerSync's: the client's board can be up before the host's.

## Host: a started match's client has not said its board is ready. Asked
## again of a client that dropped: it says so once more when it is back.
func awaits_client_board() -> bool:
	return is_host() and _match_started and not _client_board_is_ready


## Client of a LAN or relay host: this screen's board can take the match's
## messages. Said when the board opens and after each reconnect
## (ReconnectController); nothing in any other mode, or with no connection.
func announce_board_ready() -> void:
	if opponent_connected and (mode == Mode.CLIENT or mode == Mode.ONLINE_CLIENT):
		_send_board_ready()


## Overridable: unit tests have no connection.
func _send_board_ready() -> void:
	_rpc_board_ready.rpc_id(host_peer_id)


## The other player of a started LAN or relay match is gone. A board that has
## just opened asks it: player_disconnected may have come before it listened.
func other_player_is_gone() -> bool:
	return _match_started and not opponent_connected


## The opponent can take this board's messages: accept a rematch, receive the
## replays. On a LAN or relay host their board must be ready: a connected peer
## may be loading, or someone else in a public room's lobby. Everyone else goes
## by the connection.
func opponent_is_there() -> bool:
	return opponent_connected and not awaits_client_board()


# --- Online (dedicated server) ---

## Connect the control-plane bridge to the dedicated server. The server
## version-gates at HELLO, so a successful WELCOME implies version_verified.
func connect_to_server() -> Error:
	var peer := GameServerPeer.new()
	var url := "ws://%s:%d/" % [server_host, server_port]
	var err := peer.connect_to_server(url, GameSettings.player_name, GAME_VERSION)
	if err != OK:
		return err

	server_peer = peer
	peer.control_received.connect(_on_server_control)
	multiplayer.multiplayer_peer = peer
	mode = Mode.ONLINE
	host_peer_id = 1
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)

	err = await _wait_for_relay_connection(peer)
	if err != OK:
		print("[NetworkManager] connect_to_server failed: %d" % err)
		multiplayer.multiplayer_peer = null
		server_peer = null
		mode = Mode.SOLO
		return err
	version_verified = true
	print("[NetworkManager] Connected to dedicated server as peer %d" % multiplayer.get_unique_id())
	return OK


## Mid-game reconnect to the dedicated server: fresh bridge + RECONNECT with
## the seat token issued at SEATED. Preserves mode, player id, and in-game
## state. Returns OK once re-seated (SEATED received), or an error.
func reconnect_to_server() -> Error:
	if room_token.is_empty() or _room_code.is_empty():
		return ERR_UNCONFIGURED
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	server_peer = null

	var peer := GameServerPeer.new()
	var url := "ws://%s:%d/" % [server_host, server_port]
	var err := peer.connect_to_server(url, GameSettings.player_name, GAME_VERSION)
	if err != OK:
		return err
	server_peer = peer
	peer.control_received.connect(_on_server_control)
	multiplayer.multiplayer_peer = peer
	mode = Mode.ONLINE # No-op for in-session reconnects; needed after app restart
	host_peer_id = 1
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)

	err = await _wait_for_relay_connection(peer)
	if err != OK:
		multiplayer.multiplayer_peer = null
		server_peer = null
		return err

	# Re-seat with the token, then wait for SEATED (or an error/timeout).
	var outcome := {"done": false, "ok": false}
	var on_seated := func(_room: String, _pid: int) -> void:
		outcome["done"] = true
		outcome["ok"] = true
	var on_error := func(_code: String) -> void:
		outcome["done"] = true
	server_seated.connect(on_seated)
	server_error.connect(on_error)
	peer.send_control({"type": "RECONNECT", "room": _room_code, "token": room_token})
	var elapsed := 0.0
	while not outcome["done"] and elapsed < WS_CONNECT_TIMEOUT:
		await get_tree().create_timer(0.1).timeout
		elapsed += 0.1
	server_seated.disconnect(on_seated)
	server_error.disconnect(on_error)
	if not outcome["ok"]:
		return ERR_CANT_CONNECT
	print("[NetworkManager] Reconnected to room %s as player %d" % [_room_code, local_player_id])
	return OK


## App-restart recovery: rejoin a dedicated-server match from a persisted
## session (room code + seat token). On success, loads the game board and
## pulls a full resync once the board chain exists.
func resume_online_session(room_code: String, token: String, p_format: String, p_is_public: bool) -> Error:
	_room_code = room_code
	room_token = token
	_set_room_format(p_format, p_is_public)
	var err := await reconnect_to_server()
	if err != OK:
		_set_room_format()
		return err
	opponent_connected = true
	is_in_game = true
	change_scene("res://scenes/board/GameBoard.tscn")
	while true:
		var sync_node := get_node_or_null("/root/GameBoard/GameSession/MultiplayerSync")
		if sync_node != null:
			await get_tree().process_frame
			sync_node.send_to_host(sync_node._rpc_request_resync)
			break
		if server_peer == null:
			break
		await get_tree().process_frame
	return OK


func create_room(p_public: bool = false, p_mode: String = "") -> void:
	format = p_mode
	is_public_room = p_public
	server_peer.send_control({"type": "CREATE", "public": p_public, "mode": p_mode})


func join_room(p_code: String) -> void:
	server_peer.send_control({"type": "JOIN", "room": p_code})


## Load a local decklist and submit it to the server for this match.
func send_deck_to_server(deck_name: String) -> bool:
	var data := DecklistManager.load_decklist(deck_name)
	if data.is_empty():
		return false
	submit_deck({"deck_name": deck_name, "monster": data["monster"], "main": data["main"]})
	return true


## Submit a deck {deck_name, monster, main} to the server for this match; {}
## leaves our seat with none.
func submit_deck(payload: Dictionary) -> void:
	server_peer.send_control(payload.merged({"type": "DECK"}, true))


func _on_server_control(msg: Dictionary) -> void:
	match str(msg.get("type", "")):
		"SEATED":
			local_player_id = int(msg.get("player_id", -1))
			_room_code = str(msg.get("room", ""))
			room_token = str(msg.get("token", ""))
			format = str(msg.get("mode", format))
			peer_player_map[multiplayer.get_unique_id()] = local_player_id
			server_seated.emit(_room_code, local_player_id)
		"ROOM_CREATED":
			server_room_created.emit(str(msg.get("room", "")))
		"START":
			if is_lobby_bot_game():
				# Safety: the BUSY gate should prevent this; never yank the
				# player out of a bot game mid-match.
				push_warning("[NetworkManager] START received during lobby-bot game — ignoring")
				return
			format = str(msg.get("mode", ""))
			opponent_connected = true
			is_in_game = true
			game_starting.emit()
			_start_online_game()
		"ERROR":
			push_warning("[NetworkManager] Server error: %s" % str(msg.get("code", "")))
			if str(msg.get("code", "")) == "version":
				version_mismatch.emit(GAME_VERSION, str(msg.get("server_version", "unknown")))
			server_error.emit(str(msg.get("code", "")))
		"LOBBY":
			opponent_connected = bool(msg.get("opponent_connected", false))
			server_lobby_update.emit(msg)
		"PEER_PRESENT":
			var present_pid := int(msg.get("player_id", -1))
			var present := bool(msg.get("connected", false))
			# The server only sends PEER_PRESENT about the OTHER seat — keep
			# opponent_connected truthful in dedicated mode (it otherwise stays
			# stuck at the START value, e.g. for the post-claim-win end panel).
			if present_pid != local_player_id:
				opponent_connected = present
			server_peer_present.emit(
				present_pid, present, float(msg.get("grace_remaining_s", 0.0)))
		_:
			pass # WELCOME is consumed by GameServerPeer itself


## Load the board, then tell the server it can start firing prompts — the
## server has no scene-load delay, so without this gate its first-player RPCs
## would arrive before the client's MultiplayerSync node exists.
func _start_online_game() -> void:
	change_scene("res://scenes/board/GameBoard.tscn")
	while get_node_or_null("/root/GameBoard/GameSession/MultiplayerSync") == null:
		if server_peer == null:
			return
		await get_tree().process_frame
	server_peer.send_control({"type": "BOARD_READY"})


# --- Reconnect ---

## Save this match as the one the main menu's Reconnect goes back to after an
## app restart (GameSettings). Nothing on LAN, where a drop ends the match.
func save_reconnect_session() -> void:
	if mode in [Mode.ONLINE_HOST, Mode.ONLINE_CLIENT, Mode.ONLINE]:
		GameSettings.save_reconnect_session(
				_room_code, is_host(), format, is_public_room, room_token)


## Client-only: attempt to reconnect to an existing relay room.
## Closes the old dead peer and creates a fresh WebSocket connection
## while preserving mode, player_id, and is_in_game state.
func attempt_reconnect(game_code: String) -> Error:
	print("[NetworkManager] attempt_reconnect('%s') start" % game_code)
	# Close old dead peer without full state reset
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null

	# Disconnect stale signals
	if multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.disconnect(_on_connected_to_server)
	if multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)
	if multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.disconnect(_on_server_disconnected)

	# Create fresh relay peer
	_room_code = game_code
	var relay_peer := RelayMultiplayerPeer.new()
	var url := "ws://%s:%d/%s" % [relay_host, relay_port, game_code]
	var err := relay_peer.connect_as_client(url)
	if err != OK:
		return err

	multiplayer.multiplayer_peer = relay_peer
	mode = Mode.ONLINE_CLIENT
	host_peer_id = 1

	# Connect fresh signals
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	# Wait for relay connection
	err = await _wait_for_relay_connection(relay_peer)
	if err != OK:
		print("[NetworkManager] attempt_reconnect: relay connection failed: %d" % err)
		multiplayer.multiplayer_peer = null
		if multiplayer.connected_to_server.is_connected(_on_connected_to_server):
			multiplayer.connected_to_server.disconnect(_on_connected_to_server)
		if multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
			multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)
		if multiplayer.server_disconnected.is_connected(_on_server_disconnected):
			multiplayer.server_disconnected.disconnect(_on_server_disconnected)
		return err

	print("[NetworkManager] attempt_reconnect: connected OK")
	return OK


# --- Relay helpers ---

func _generate_room_code() -> String:
	const CHARS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
	var code := ""
	for i in 6:
		code += CHARS[randi() % CHARS.length()]
	return code


## Waits for a relay/server peer to reach CONNECTION_CONNECTED.
## Relay host: when the WebSocket opens. Relay client: when the relay
## confirms the host is present. Dedicated server: when WELCOME arrives.
func _wait_for_relay_connection(relay_peer: MultiplayerPeer) -> Error:
	var elapsed := 0.0
	var last_status := -1
	while elapsed < WS_CONNECT_TIMEOUT:
		var status := relay_peer.get_connection_status()
		if status != last_status:
			print("[NetworkManager] relay status: %d (elapsed=%.1fs)" % [status, elapsed])
			last_status = status
		if status == MultiplayerPeer.CONNECTION_CONNECTED:
			return OK
		if status == MultiplayerPeer.CONNECTION_DISCONNECTED:
			return ERR_CANT_CONNECT
		await get_tree().create_timer(0.1).timeout
		elapsed += 0.1
	return ERR_TIMEOUT


# --- Host callbacks ---

func _on_peer_connected(peer_id: int) -> void:
	print("[NetworkManager] _on_peer_connected: peer=%d is_in_game=%s" % [peer_id, is_in_game])
	# Assign the connecting peer as the other player
	var client_pid := 1 - local_player_id
	peer_player_map[peer_id] = client_pid
	peer_player_map[multiplayer.get_unique_id()] = local_player_id
	opponent_connected = true
	_rpc_assign_player.rpc_id(peer_id, client_pid)
	_rpc_assign_format.rpc_id(peer_id, format, is_public_room)
	_rpc_exchange_version.rpc_id(peer_id, GAME_VERSION)
	_version_timer.start()
	if not is_in_game: # a board waits for client_board_ready instead
		player_connected.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	peer_player_map.erase(peer_id)
	opponent_connected = false
	_version_timer.stop()
	_client_board_is_ready = false
	player_disconnected.emit(peer_id)
	# After the signal: the lobbies ask whether the versions had agreed.
	version_verified = false


## Relay host: its own link closed (SceneMultiplayer's server_disconnected; a
## player who was in the room has gone through _on_peer_disconnected). From
## the match's start on, the board handles a lost connection.
func _on_room_link_closed() -> void:
	if not _match_started:
		room_closed.emit()


# --- Client callbacks ---

## Client connected to the host (peer 1) — used for both LAN and relay.
func _on_connected_to_server() -> void:
	print("[NetworkManager] _on_connected_to_server: connected to host (peer %d)" % host_peer_id)
	opponent_connected = true
	_rpc_exchange_version.rpc_id(host_peer_id, GAME_VERSION)
	_version_timer.start()
	player_connected.emit(host_peer_id)


func _on_connection_failed() -> void:
	disconnect_game()
	connection_failed.emit()


func _on_server_disconnected() -> void:
	opponent_connected = false
	_version_timer.stop()
	player_disconnected.emit(host_peer_id)


# --- RPCs ---

## The gates the RPCs below (and a lobby's host -> client one) open with
## (check_rpc_sender_guard.py; RpcSenderGuard, one warning per refused
## sender and RPC). On LAN and the WebSocket relay a client's one peer is the
## host, but a client seated on the dedicated server hears its opponent's
## RPCs through the server's relay, under the opponent's peer id: unchecked,
## a forged `_rpc_start_game` could reload its board mid-match and a forged
## version mismatch disconnect it (hunterdurbin/godzilla-sim-issue-tracker#204).
## Both ask the peer id, not the mode, which a lobby's bot game changes
## under a live lobby.
##
## from_host_only: a host -> client RPC. A client takes it only from the host;
## the host (this peer is `host_peer_id`) never takes one.
func from_host_only(method: StringName) -> bool:
	return _sender_guard.host_only(method, multiplayer.get_remote_sender_id(),
		multiplayer.get_unique_id(), host_peer_id)


## from_authority: an RPC both sides send (the version exchange, leaving).
## The host takes it from its one client, a client only from the host.
func from_authority(method: StringName) -> bool:
	return _sender_guard.two_way(method, multiplayer.get_remote_sender_id(),
		multiplayer.get_unique_id(), host_peer_id)


## from_seated_client: a client -> host RPC. The host takes it only from the
## peer seated as the other player; a client never takes one.
func from_seated_client(method: StringName) -> bool:
	var sender := _remote_sender_id()
	return _sender_guard.seated_client(method, sender, multiplayer.get_unique_id(), host_peer_id,
		is_host() and int(peer_player_map.get(sender, -1)) == 1 - local_player_id)


## The RPC's sending peer (overridable: unit tests have no connection).
func _remote_sender_id() -> int:
	return multiplayer.get_remote_sender_id()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_assign_player(pid: int) -> void:
	if not from_host_only(&"_rpc_assign_player"):
		return
	# Client receives its player ID from the host
	local_player_id = pid


## Host -> client: open the board, once. `under_way`: the match had started
## before this connection (_start_again_if_awaited).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_start_game(under_way: bool) -> void:
	if not from_host_only(&"_rpc_start_game"):
		return
	if _match_started:
		return # its board is open already, or about to
	_match_started = true
	if under_way:
		# GameBoard asks for the match's state; the host kept this seat's deck.
		is_in_game = true
		DecklistManager.clear_selections()
	# The app can close while the board loads; a public room does not repeat
	# the start (hunterdurbin/godzilla-sim-issue-tracker#419).
	save_reconnect_session()
	_open_board()


## Client -> host: the client's board is ready. Counts once per start and
## connection.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_board_ready() -> void:
	if not from_seated_client(&"_rpc_board_ready"):
		return
	if not awaits_client_board():
		return
	_client_board_is_ready = true
	client_board_ready.emit()


# Renamed from _rpc_assign_game_mode with no old-name handler: peers must run
# the same GAME_VERSION (checked on join, LAN included), so an old peer never
# talks to this one (hunterdurbin/godzilla-sim-issue-tracker#214).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_assign_format(p_format: String, p_is_public: bool) -> void:
	if not from_host_only(&"_rpc_assign_format"):
		return
	format = p_format
	is_public_room = p_is_public


## The connected player never sent their version: the room closes with them.
func _on_version_timeout() -> void:
	if not version_verified and opponent_connected:
		version_mismatch.emit(GAME_VERSION, "unknown")
		disconnect_game()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_peer_leaving() -> void:
	if not from_authority(&"_rpc_peer_leaving"):
		return
	opponent_connected = false
	_version_timer.stop()
	player_disconnected.emit(multiplayer.get_remote_sender_id())


func notify_leaving() -> void:
	if multiplayer.multiplayer_peer and opponent_connected:
		_rpc_peer_leaving.rpc()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_decline_match() -> void:
	if not from_host_only(&"_rpc_decline_match"):
		return
	match_declined.emit()


## Host-side: tell the joined client we're not starting the match.
func notify_match_declined() -> void:
	if not multiplayer.multiplayer_peer or not opponent_connected:
		return
	for peer_id in peer_player_map.keys():
		if peer_id != multiplayer.get_unique_id():
			_rpc_decline_match.rpc_id(peer_id)
			break


@rpc("any_peer", "call_remote", "reliable")
func _rpc_exchange_version(remote_version: String) -> void:
	if not from_authority(&"_rpc_exchange_version"):
		return
	print("[NetworkManager] _rpc_exchange_version: remote='%s' local='%s'" % [remote_version, GAME_VERSION])
	if remote_version != GAME_VERSION:
		version_mismatch.emit(GAME_VERSION, remote_version)
		disconnect_game()
		return
	version_verified = true
	version_verified_ok.emit()
	_start_again_if_awaited(_remote_sender_id())
