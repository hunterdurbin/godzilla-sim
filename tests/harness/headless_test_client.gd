extends Node

## Headless protocol test client for the dedicated server. Connects, creates
## or joins a room (room code handed off via a temp file), submits a deck,
## and builds a stub GameBoard chain that speaks the real MultiplayerSync
## contract.
##
## Default mode: handshake smoke — exits 0 once it has applied a state
## broadcast (and, when it is the active player, received an action context).
##
## --play mode: full random-game harness — plays uniformly random legal
## actions and answers every prompt type with a random valid response until
## the match ends (the creator concedes if the game passes MAX_TURNS).
## The runner script greps the logs for [DESYNC] / SCRIPT ERROR afterwards.
##
## Run (two processes, after starting ServerMain):
##   godot --headless --path . tests/harness/HeadlessTestClient.tscn -- --create [--play] [--seed=N]
##   godot --headless --path . tests/harness/HeadlessTestClient.tscn -- --join [--play] [--seed=N]

const STUB_BOARD := preload("res://tests/harness/stub_client_board.gd")
const GAME_SESSION := preload("res://scripts/session/game_session.gd")
const MULTIPLAYER_SYNC := preload("res://scripts/session/multiplayer_sync.gd")
const MatchLogFile := preload("res://tests/harness/match_log_file.gd")
const DEFAULT_CODE_FILE := "/tmp/godzilla_test_room_code.txt"
const HANDSHAKE_TIMEOUT_S := 30.0
const PLAY_TIMEOUT_S := 600.0
const MAX_TURNS := 100
## --drop-mid: how long the client stands still after its action, so the server
## has answered it, before the connection closes with that unread.
const DROP_MID_STANDSTILL_MS := 500
## The marker of a --malicious client's forged host -> client RPCs.
const FORGED := "STR_FORGED_BY_PEER"
## A --malicious client sends a set of extra messages only while it has sent
## at most this many frames in the last second, its own play included; the
## first set of each kind always goes out (_may_send_extras). The server closes
## a connection above ServerConnectionManager.KICK_FRAMES_PER_S (300). The
## largest set is under 30 frames and the first sets of every kind under 80
## together, so extras end near 200 at the most.
const EXTRAS_MAX_FRAMES_PER_S := 100


## The game's own peer, counting the frames it sends as the server counts them:
## one per packet, so a broadcast counts once per copy.
class CountingPeer extends GameServerPeer:
	var peak_frames_per_s := 0
	var _sent_ms: Array[int] = [] # when each frame of the last second was sent

	func send_control(msg: Dictionary) -> void:
		_count_frame()
		super(msg)

	func frames_last_second() -> int:
		var now := Time.get_ticks_msec()
		while not _sent_ms.is_empty() and now - _sent_ms[0] >= 1000:
			_sent_ms.pop_front()
		return _sent_ms.size()

	func close_description() -> String:
		return "code %d '%s'" % [_ws.get_close_code(), _ws.get_close_reason()]

	func _put_packet_script(p_buffer: PackedByteArray) -> Error:
		_count_frame()
		return super(p_buffer)

	func _count_frame() -> void:
		_sent_ms.append(Time.get_ticks_msec())
		peak_frames_per_s = maxi(peak_frames_per_s, frames_last_second())


var peer: CountingPeer
var board: Node
var session_node: GameSession
var sync_node: MultiplayerSync
var is_creator := false
var play_mode := false
var rng := RandomNumberGenerator.new()
var my_pid := -1
var got_state := false
var got_action_context := false
var answered_first_player := false
var match_over := false
## Set once this client has passed and is quitting: a late error or
## reconnect then cannot turn the PASS into exit 1 (see _fail).
var _finished := false
var actions_submitted := 0
var conceded := false

# --drop-after=N: hard-drop the connection after N of our actions, then
# reconnect with the seat token and resume (reconnect drill).
# --drop-mid=N: hard-drop just after the N-th action, and again after the
# 2N-th, with what the server sent since unread; reconnect and resume.
# --match-log=PATH: write the last match's log there before passing
# (MatchLogFile).
# --drop-forever: drop and never return (claim-win drill — the opponent waits
# out the grace period and claims; pass --grace=N to the server).
# --malicious: interleave invalid/forged RPCs with normal play; the server
# must reject them all and the game must still complete cleanly. It also
# broadcasts forged host -> client RPCs, which the server's relay hands the
# opponent under this client's peer id: the opponent must refuse them
# (MultiplayerSync._from_authority) and fails if one gets through
# (hunterdurbin/godzilla-sim-issue-tracker#204). The extras are paced
# (EXTRAS_MAX_FRAMES_PER_S), so not every action and prompt gets its set.
# --rematch[=N]: after each match ends, request a rematch until N rematches
# have been played (bare --rematch = 1, i.e. two full games; both clients must
# pass the same flag).
var drop_after := 0
var drop_mid := 0
var match_log_path := ""
var drop_forever := false
var malicious := false
var do_rematch := false
var rematch_target := 1
var matches_completed := 0
# --codefile=PATH: room-code handoff file (override for concurrent pairs)
var code_file := DEFAULT_CODE_FILE
# --port=N: server port (harness passes $PORT through)
var server_port := 12091
var _did_drop := false
var _reconnecting := false
var _my_room := ""
var _my_token := ""
## Set when this client asks for a rematch: an execute rematch without one is
## a forgery that got past the sender guard.
var _rematch_asked := false


## The saved decks a room without a format takes (GameRoom.set_deck).
static func legal_decklists() -> Array:
	return DecklistManager.get_all_decklists().filter(func(deck_name: String) -> bool:
		return DeckCheck.check("", DecklistManager.load_decklist(deck_name)).is_legal())


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	is_creator = "--create" in args
	play_mode = "--play" in args
	rng.randomize()
	for arg in args:
		if arg.begins_with("--seed="):
			rng.seed = int(arg.get_slice("=", 1)) + (0 if is_creator else 1)
		elif arg.begins_with("--drop-after="):
			drop_after = int(arg.get_slice("=", 1))
		elif arg.begins_with("--drop-mid="):
			drop_mid = int(arg.get_slice("=", 1))
		elif arg.begins_with("--match-log="):
			match_log_path = arg.get_slice("=", 1)
		elif arg == "--drop-forever":
			drop_forever = true
		elif arg == "--malicious":
			malicious = true
		elif arg == "--rematch":
			do_rematch = true
		elif arg.begins_with("--rematch="):
			do_rematch = true
			rematch_target = maxi(1, int(arg.get_slice("=", 1)))
		elif arg.begins_with("--codefile="):
			code_file = arg.get_slice("=", 1)
		elif arg.begins_with("--port="):
			server_port = int(arg.get_slice("=", 1))
	if is_creator and FileAccess.file_exists(code_file):
		DirAccess.remove_absolute(code_file)

	_build_client_chain()
	await get_tree().process_frame

	var err := _connect_peer("Creator" if is_creator else "Joiner")
	if err != OK:
		_fail("connect error %d" % err)
		return
	multiplayer.multiplayer_peer = peer

	while peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
		await get_tree().process_frame
	if peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		_fail("connection dropped during handshake")
		return
	print("[TestClient %s] Connected as peer %d" % [_tag(), peer.get_unique_id()])

	if is_creator:
		peer.send_control({"type": "CREATE", "public": "--public" in args, "mode": "rumble_west" if "--public" in args else ""})
	else:
		var code := await _wait_for_code_file()
		if code.is_empty():
			_fail("no room code file")
			return
		peer.send_control({"type": "JOIN", "room": code})

	_run_watchdog()


func _connect_peer(player_name: String) -> Error:
	peer = CountingPeer.new()
	peer.control_received.connect(_on_control)
	peer.peer_disconnected.connect(_on_connection_closed)
	var version: String = ProjectSettings.get_setting("application/config/version", "unknown")
	return peer.connect_to_server("ws://127.0.0.1:%d/" % server_port, player_name, version)


## The peer emits this only for a close this client did not ask for: a drop
## drill closes and releases its peer, which is then never polled again.
func _on_connection_closed(_id: int) -> void:
	_fail("connection closed, not by this client: %s (sent %d frames in the last second, peak %d)" % [
		peer.close_description(), peer.frames_last_second(), peer.peak_frames_per_s])


func _build_client_chain() -> void:
	board = Node.new()
	board.set_script(STUB_BOARD)
	board.name = "GameBoard"
	session_node = GAME_SESSION.new()
	session_node.name = "GameSession"
	session_node.client_match.seat_blanks(2)
	sync_node = MULTIPLAYER_SYNC.new()
	sync_node.name = "MultiplayerSync"
	session_node.add_child(sync_node)
	board.add_child(session_node)
	get_tree().root.add_child.call_deferred(board)
	board.prompt_received.connect(_on_prompt)
	board.action_context_received.connect(_on_action_context)
	board.state_applied.connect(func() -> void: got_state = true)
	board.match_ended.connect(_on_match_ended)
	board.rematch_executed.connect(_on_rematch_executed)


func _on_control(msg: Dictionary) -> void:
	match str(msg.get("type", "")):
		"WELCOME":
			if _reconnecting:
				peer.send_control({"type": "RECONNECT", "room": _my_room, "token": _my_token})
		"ROOM_CREATED":
			var code := str(msg.get("room", ""))
			print("[TestClient %s] Room created: %s" % [_tag(), code])
			var f := FileAccess.open(code_file, FileAccess.WRITE)
			f.store_string(code)
			f.close()
		"SEATED":
			my_pid = int(msg.get("player_id", -1))
			session_node.bind_seated_table(my_pid)
			_my_room = str(msg.get("room", ""))
			_my_token = str(msg.get("token", ""))
			print("[TestClient %s] Seated as player %d (token=%s...)" % [_tag(), my_pid, _my_token.left(8)])
			if _reconnecting:
				_reconnecting = false
				print("[TestClient %s] RECONNECTED — requesting resync" % _tag())
				var had: int = board.log_entries.size()
				board.state_applied.connect(func() -> void:
					print("[TestClient %s] Log after the return: %d entries, %d of them missed" % [
							_tag(), board.log_entries.size(), board.log_entries.size() - had]), CONNECT_ONE_SHOT)
				sync_node.reset_client_stream()
				sync_node._rpc_request_resync.rpc_id.call_deferred(1)
				return
			var decks := legal_decklists()
			if decks.is_empty():
				_fail("no legal decklists available")
				return
			var deck_name: String = decks[rng.randi() % decks.size()] if play_mode else decks[0]
			var data := DecklistManager.load_decklist(deck_name)
			peer.send_control({"type": "DECK", "deck_name": deck_name, "monster": data["monster"], "main": data["main"]})
			print("[TestClient %s] Sent deck '%s'" % [_tag(), deck_name])
		"START":
			print("[TestClient %s] START received (pid=%d mode='%s' vs '%s')" % [
				_tag(), int(msg.get("player_id", -1)), str(msg.get("mode", "")), str(msg.get("opponent_name", ""))])
			peer.send_control({"type": "BOARD_READY"})
		"PEER_PRESENT":
			var opp_connected: bool = bool(msg.get("connected", false))
			var grace: float = float(msg.get("grace_remaining_s", 0.0))
			print("[TestClient %s] PEER_PRESENT connected=%s grace=%.0fs" % [_tag(), opp_connected, grace])
			if play_mode and not opp_connected:
				_claim_win_after(grace)
		"ERROR":
			_fail("server error: %s" % str(msg.get("code", "")))


# --- Prompt answering (random valid responses) ---

func _on_prompt(kind: String, args: Array) -> void:
	print("[TestClient %s] Prompt: %s %s" % [_tag(), kind, str(args).left(120)])
	if kind == "choice" and str(args[1]) == FORGED:
		_fail("took a forged choice prompt from the opponent")
		return
	if malicious and kind not in ["first_player_choice", "first_player_waiting", "cards_revealed_shown"] \
			and _may_send_extras(kind):
		# No answer to this prompt: refused, the prompt still open for the real one.
		sync_node._rpc_submit_action.rpc_id(1, CardEnums.ActionType.PASS, "")
		_send_malformed_answers(kind, args)
	match kind:
		"first_player_choice":
			answered_first_player = true
			sync_node._rpc_first_player_choice_resolved.rpc_id(1, rng.randi() % 2)
		"first_player_waiting", "cards_revealed_shown":
			pass # display-only
		"confirmation":
			sync_node._rpc_confirmation_resolved.rpc_id(1)
		"hand_discard":
			var count := int(args[0])
			var hand: Array = session_node.match.player(my_pid).hand
			var indices: Array[int] = []
			var pool := range(hand.size())
			pool.shuffle()
			for i in range(mini(count, hand.size())):
				indices.append(pool[i])
			sync_node._rpc_hand_discard_resolved.rpc_id(1, JSON.stringify(indices))
		"hand_card_selection":
			var valid: Array[int] = args[0]
			var allow_skip: bool = args[2]
			if valid.is_empty() or (allow_skip and rng.randf() < 0.3):
				sync_node._rpc_hand_card_selection_resolved.rpc_id(1, -1)
			else:
				sync_node._rpc_hand_card_selection_resolved.rpc_id(1, valid[rng.randi() % valid.size()])
		"deck_search":
			var matching: Array[Dictionary] = args[0]
			var allow_skip: bool = args[3]
			if matching.is_empty() or (allow_skip and rng.randf() < 0.2):
				sync_node._rpc_deck_search_resolved.rpc_id(1, "{}")
			else:
				sync_node._rpc_deck_search_resolved.rpc_id(1, JSON.stringify({"id": matching[rng.randi() % matching.size()]["id"]}))
		"deck_arrange":
			# Keep everything in the given order, discard nothing.
			var ids := StateCodec.cards_to_ids(args[0])
			sync_node._rpc_deck_arrange_resolved.rpc_id(1, JSON.stringify(ids), "[]")
		"card_select":
			var matching: Array[Dictionary] = args[0]
			var min_count: int = args[3]
			var picks: Array = []
			var pool := matching.duplicate()
			pool.shuffle()
			for i in range(mini(min_count, pool.size())):
				picks.append(str(pool[i].get("id", "")))
			sync_node._rpc_card_select_resolved.rpc_id(1, JSON.stringify(picks))
		"zone_target":
			var zones: Array[int] = args[1]
			var allow_skip: bool = args[3]
			if zones.is_empty() or (allow_skip and rng.randf() < 0.2):
				sync_node._rpc_zone_target_resolved.rpc_id(1, -1)
			else:
				sync_node._rpc_zone_target_resolved.rpc_id(1, zones[rng.randi() % zones.size()])
		"zones_target":
			var zones: Array[int] = (args[1] as Array[int]).duplicate()
			var count: int = args[2]
			var up_to: bool = args[3]
			var constraints: Dictionary = args[5]
			zones.shuffle()
			var take := rng.randi_range(0, mini(count, zones.size())) if up_to \
				else mini(count, zones.size())
			var picks: Array = []
			var added := true
			while added and picks.size() < take:  # lowest_first unlocks later passes
				added = false
				for z in zones:
					if picks.size() >= take:
						break
					if z not in picks and ZoneSelectConstraints.can_add(constraints, picks, z):
						picks.append(z)
						added = true
			sync_node._rpc_zones_target_resolved.rpc_id(1, JSON.stringify(picks))
		"strategy_target":
			var indices: Array[int] = args[1]
			if indices.is_empty():
				sync_node._rpc_strategy_target_resolved.rpc_id(1, -1)
			else:
				sync_node._rpc_strategy_target_resolved.rpc_id(1, indices[rng.randi() % indices.size()])
		"choice":
			var options: Array[String] = args[0]
			sync_node._rpc_choice_resolved.rpc_id(1, rng.randi() % maxi(1, options.size()))
		"monster_rankup":
			var valid: Array[int] = args[1]
			if valid.is_empty():
				sync_node._rpc_monster_rankup_resolved.rpc_id(1, -1)
			else:
				sync_node._rpc_monster_rankup_resolved.rpc_id(1, valid[rng.randi() % valid.size()])
		_:
			push_warning("[TestClient %s] Unhandled prompt '%s' (args=%s)" % [_tag(), kind, args])


## Answers to the prompt just shown that name nothing it offers: the server
## refuses each, and the prompt stays open for the real one.
func _send_malformed_answers(kind: String, args: Array) -> void:
	match kind:
		"hand_discard":
			for json: String in ["", "not json", "{}", "[[]]", "[0.5]", "[\"0\"]", "[null]", "[1e999]"]:
				sync_node._rpc_hand_discard_resolved.rpc_id(1, json)
		"zones_target":
			for json: String in ["", "not json", "{}", "[[]]", "[0.5]", "[\"0\"]", "[null]", "[1e999]"]:
				sync_node._rpc_zones_target_resolved.rpc_id(1, json)
		"deck_search":
			for json: String in ["", "not json", "[]", "5", "{\"id\":[]}", "{\"declined\":\"true\"}"]:
				sync_node._rpc_deck_search_resolved.rpc_id(1, json)
		"card_select":
			for json: String in ["", "not json", "{}", "[5]", "[{}]", "[\"NOT-OFFERED\"]"]:
				sync_node._rpc_card_select_resolved.rpc_id(1, json)
		"deck_arrange":
			var ids := JSON.stringify(StateCodec.cards_to_ids(args[0]))
			for json: String in ["not json", "{}", JSON.stringify(args[0])]:
				sync_node._rpc_deck_arrange_resolved.rpc_id(1, json, "[]")
			sync_node._rpc_deck_arrange_resolved.rpc_id(1, ids, ids)
		"hand_card_selection":
			sync_node._rpc_hand_card_selection_resolved.rpc_id(1, 99)
		"zone_target":
			sync_node._rpc_zone_target_resolved.rpc_id(1, 99)
		"strategy_target":
			sync_node._rpc_strategy_target_resolved.rpc_id(1, 99)
			sync_node._rpc_strategy_target_resolved.rpc_id(1, -1)
		"monster_rankup":
			sync_node._rpc_monster_rankup_resolved.rpc_id(1, 99)
			sync_node._rpc_monster_rankup_resolved.rpc_id(1, -1)
		"choice":
			sync_node._rpc_choice_resolved.rpc_id(1, 99)


# --- Random legal action play ---

func _on_action_context(actions: Array, playable: Dictionary) -> void:
	got_action_context = true
	if not play_mode:
		print("[TestClient %s] Action context: %s" % [_tag(), str(actions)])
		return
	if match_over:
		return

	# Reconnect drill: hard-drop right after receiving our action context (the
	# server holds it as the pending interaction and must replay it on resync).
	if drop_after > 0 and actions_submitted >= drop_after and not _did_drop:
		_did_drop = true
		_drop_and_reconnect()
		return

	# Past the turn cap, the creator concedes to exercise the game-end path.
	if session_node.match.turn_number() > MAX_TURNS and is_creator and not conceded:
		conceded = true
		print("[TestClient %s] Turn cap reached (turn %d) — conceding" % [_tag(), session_node.match.turn_number()])
		sync_node._rpc_concede.rpc_id(1)
		return

	if malicious and _may_send_extras("action"):
		_send_garbage()

	var action := int(actions[rng.randi() % actions.size()])
	var params := _params_for(action, playable)
	if params.is_empty() and action != CardEnums.ActionType.PASS:
		action = CardEnums.ActionType.PASS
		params = {}
	actions_submitted += 1
	print("[TestClient %s] Action #%d turn %d: %s %s" % [
		_tag(), actions_submitted, session_node.match.turn_number(),
		CardEnums.ActionType.keys()[action], str(params)])
	sync_node._rpc_submit_action.rpc_id(1, action, JSON.stringify(params) if not params.is_empty() else "")
	if drop_mid > 0 and actions_submitted in [drop_mid, 2 * drop_mid]:
		OS.delay_msec(DROP_MID_STANDSTILL_MS)
		_drop_and_reconnect()


func _params_for(action: int, playable: Dictionary) -> Dictionary:
	match action:
		CardEnums.ActionType.PLAY_BATTLE:
			var cards: Array = playable.get("battle_cards", [])
			if cards.is_empty():
				return {}
			var hand_index := int(cards[rng.randi() % cards.size()])
			var hand: Array = session_node.match.player(my_pid).hand
			if hand_index >= hand.size():
				return {}
			var card_id: String = hand[hand_index].get("id", "")
			var zones: Array = playable.get("battle_zones", {}).get(card_id, [])
			if zones.is_empty():
				return {}
			return {"hand_index": hand_index, "zone_index": int(zones[rng.randi() % zones.size()])}
		CardEnums.ActionType.PLAY_STRATEGY:
			# A random free strategy zone (10.5.2.1.3): the host validates it.
			var params := _hand_index_params(playable, "strategy_cards")
			var free := (session_node.match.player(my_pid) as PlayerState).get_empty_strategy_zone_indices()
			if not params.is_empty() and not free.is_empty():
				params["strategy_index"] = free[rng.randi() % free.size()]
			return params
		CardEnums.ActionType.GAIN_RAGE:
			return _hand_index_params(playable, "rage_cards")
		CardEnums.ActionType.PLAY_MONSTER:
			return _hand_index_params(playable, "monster_cards")
		CardEnums.ActionType.INVADE:
			return _hand_index_params(playable, "invade_cards")
	return {}


func _hand_index_params(playable: Dictionary, key: String) -> Dictionary:
	var cards: Array = playable.get(key, [])
	if cards.is_empty():
		return {}
	return {"hand_index": int(cards[rng.randi() % cards.size()])}


func _on_match_ended(winner_id: int, reason_key: String) -> void:
	if reason_key == FORGED:
		_fail("took a forged game end from the opponent")
		return
	if NetworkManager.format == FORGED:
		_fail("took a forged NetworkManager format from the opponent")
		return
	matches_completed += 1
	print("[TestClient %s] Match %d ended: winner=%d reason=%s (after %d actions)" % [
		_tag(), matches_completed, winner_id, reason_key, actions_submitted])
	if do_rematch and matches_completed <= rematch_target:
		print("[TestClient %s] Requesting rematch %d/%d" % [_tag(), matches_completed, rematch_target])
		await get_tree().create_timer(1.0).timeout
		_rematch_asked = true
		sync_node._rpc_rematch_requested.rpc()
		return
	match_over = true


## Server told us to reset for the rematch — mirror the real client's reset.
func _on_rematch_executed() -> void:
	if not _rematch_asked:
		_fail("took a forged execute rematch from the opponent")
		return
	_rematch_asked = false
	print("[TestClient %s] Rematch executing — resetting client state" % _tag())
	session_node.client_match.reset()
	sync_node.reset_for_rematch()
	board.log_entries.clear()


## Survivor side of the claim-win drill: send the claim once (and a beat
## after) the server's grace window has elapsed, then expect game-ended.
func _claim_win_after(grace_s: float) -> void:
	await get_tree().create_timer(grace_s + 1.5).timeout
	if match_over or not is_inside_tree():
		return
	print("[TestClient %s] Claiming win after grace" % _tag())
	sync_node._rpc_claim_win.rpc_id(1)


## Whether the set of extra messages for [param kind] (a prompt kind, or
## "action") goes out now: always the first time that kind comes up in this
## run, later only within EXTRAS_MAX_FRAMES_PER_S. Counts the set as sent.
func _may_send_extras(kind: String) -> bool:
	var sets: Array = _extra_sets.get_or_add(kind, [0, 0])
	sets[1] += 1
	if sets[0] > 0 and peer.frames_last_second() > EXTRAS_MAX_FRAMES_PER_S:
		return false
	sets[0] += 1
	return true


## The extras sent, by kind, and the busiest second: run_harness.sh prints it.
func _print_extras() -> void:
	var parts: Array[String] = []
	for kind: String in _extra_sets:
		parts.append("%s %d/%d" % [kind, _extra_sets[kind][0], _extra_sets[kind][1]])
	print("[TestClient %s] Extras sent (sets/chances): %s | peak %d frames/s" % [
		_tag(), ", ".join(parts), peer.peak_frames_per_s])


## Fire a battery of invalid RPCs the server must reject without crashing:
## out-of-range action params, unsolicited prompt resolutions, premature
## claim-win, and malformed payloads.
var _garbage_volleys := 0
var _extra_sets: Dictionary = {} # kind -> [sets sent, times it came up]

func _send_garbage() -> void:
	_garbage_volleys += 1
	print("[TestClient %s] garbage volley #%d" % [_tag(), _garbage_volleys])
	sync_node._rpc_submit_action.rpc_id(1, CardEnums.ActionType.PLAY_BATTLE, JSON.stringify({"hand_index": 99, "zone_index": 42}))
	sync_node._rpc_submit_action.rpc_id(1, CardEnums.ActionType.PLAY_STRATEGY, JSON.stringify({"hand_index": 0, "strategy_index": 7}))
	for params_json: String in ["not json at all", "[0]", "{\"hand_index\":[]}", "{\"hand_index\":{}}",
			"{\"hand_index\":0.5}", "{\"hand_index\":\"0\"}", "{\"hand_index\":null}"]:
		sync_node._rpc_submit_action.rpc_id(1, CardEnums.ActionType.INVADE, params_json)
	sync_node._rpc_submit_action.rpc_id(1, CardEnums.ActionType.PASS, "{\"zone_index\":[]}")
	sync_node._rpc_choice_resolved.rpc_id(1, 7)
	sync_node._rpc_monster_rankup_resolved.rpc_id(1, 3)
	sync_node._rpc_hand_discard_resolved.rpc_id(1, "[0,0,99]")
	sync_node._rpc_zone_target_resolved.rpc_id(1, 5)
	sync_node._rpc_deck_search_resolved.rpc_id(1, JSON.stringify({"id": "EBP01-001"}))
	sync_node._rpc_claim_win.rpc_id(1)
	# Forged host -> client RPCs, broadcast: the server drops them (a client
	# sent them) and relays them to the opponent, who must refuse them.
	sync_node._rpc_execute_rematch.rpc()
	sync_node._rpc_receive_game_ended.rpc(my_pid, FORGED)
	sync_node._rpc_choice_requested.rpc(JSON.stringify([FORGED]), FORGED, "[]", "[]")
	# And a connection RPC: NetworkManager is on every client's tree too. Sent
	# to the opponent's peer only (the server's room has no NetworkManager
	# node to resolve it on), which the relay announced to this client.
	for peer_id: int in multiplayer.get_peers():
		if peer_id != 1:
			NetworkManager._rpc_assign_format.rpc_id(peer_id, FORGED, true)


func _drop_and_reconnect() -> void:
	print("[TestClient %s] DROPPING connection (after %d actions)" % [_tag(), actions_submitted])
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	if drop_forever:
		print("[TestClient %s] Staying dropped (claim-win drill) — exiting" % _tag())
		await get_tree().create_timer(1.0).timeout
		_quit_passed()
		return
	await get_tree().create_timer(2.0).timeout

	_reconnecting = true
	var err := _connect_peer(_tag())
	if err != OK:
		_fail("reconnect: connect error %d" % err)
		return
	multiplayer.multiplayer_peer = peer
	# WELCOME triggers the RECONNECT control message; SEATED resumes play.


# --- Exit conditions ---

func _run_watchdog() -> void:
	var games := (rematch_target + 1) if do_rematch else 1
	var timeout := PLAY_TIMEOUT_S * games if play_mode else HANDSHAKE_TIMEOUT_S
	var elapsed := 0.0
	while elapsed < timeout:
		await get_tree().create_timer(0.25).timeout
		elapsed += 0.25
		if play_mode:
			if match_over:
				await get_tree().create_timer(2.0).timeout
				if malicious:
					_print_extras()
				if not match_log_path.is_empty():
					MatchLogFile.save(match_log_path, board.log_entries)
				print("[TestClient %s] PASS (full game, %d actions submitted)" % [_tag(), actions_submitted])
				_quit_passed()
				return
		elif got_state and (got_action_context or not answered_first_player):
			# Give the other client a moment to receive its own broadcasts.
			await get_tree().create_timer(2.0).timeout
			print("[TestClient %s] PASS (state=%s, action_context=%s, chose_first=%s)" % [
				_tag(), got_state, got_action_context, answered_first_player])
			_quit_passed()
			return
	_fail("timeout (state=%s action_context=%s actions=%d turn=%d match_over=%s)" % [
		got_state, got_action_context, actions_submitted, session_node.match.turn_number(), match_over])


func _wait_for_code_file() -> String:
	var elapsed := 0.0
	while elapsed < HANDSHAKE_TIMEOUT_S:
		if FileAccess.file_exists(code_file):
			var f := FileAccess.open(code_file, FileAccess.READ)
			var code := f.get_as_text().strip_edges()
			f.close()
			if not code.is_empty():
				return code
		await get_tree().create_timer(0.25).timeout
		elapsed += 0.25
	return ""


func _tag() -> String:
	return "creator" if is_creator else "joiner"


func _quit_passed() -> void:
	_finished = true
	AppQuit.quit(get_tree(), 0)


func _fail(why: String) -> void:
	if _finished:
		return
	_finished = true
	push_error("[TestClient %s] FAIL: %s" % [_tag(), why])
	AppQuit.quit(get_tree(), 1)
