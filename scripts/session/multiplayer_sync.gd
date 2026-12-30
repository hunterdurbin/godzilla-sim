class_name MultiplayerSync
extends Node

## Owns the multiplayer RPC contract and host<->client state sync for the
## game board. Lives at a stable NodePath (GameBoard/GameSession/MultiplayerSync)
## so RPC dispatch works on host and client without depending on the
## presentation script.
##
## Owns outright: state broadcast (debounced, versioned, delta+gzip encoded
## via StateCodec), client-side receive/apply, resync (the open remote prompt
## again, `prompts`; after game over the match's result), action
## submission (sent by RemoteMatchCommands via send_to_host),
## and the host's log / sound broadcast buffers. A prompt's two RPCs (the
## request a client receives, the answer the host does) are gated here and
## handed to `prompts`, which decodes the one and judges the other
## (hunterdurbin/godzilla-sim-issue-tracker#364). Every other RPC is
## gated by direction, decoded here and handed to a port with typed
## arguments: what a client receives (prompts, effect highlights and stack,
## action context, applied state, log, chat, first-player choice, rematch,
## game end) to ClientBoard; what the host receives (with the sender's seat)
## to HostBoard (hunterdurbin/godzilla-sim-issue-tracker#44). A client takes
## a host -> client RPC only from the host or server (`_from_authority`,
## hunterdurbin/godzilla-sim-issue-tracker#204); the host takes a client's
## only with the sender's seat (`_sender_seat`); the
## peer-to-peer ones (chat, rematch requested / with deck / declined) are
## open on a client. check_rpc_sender_guard.py holds every handler to one of
## the three. It reads no board field: whose side this screen shows is the
## session's `table.viewer()` (hunterdurbin/godzilla-sim-issue-tracker#264).

const RESYNC_COOLDOWN_MS: int = 2000
## Host: a client's resync requests are answered at most this often.
const RESYNC_ANSWER_INTERVAL_MS: int = 1000

## Connection context (host identity + seat map). Defaults to the
## NetworkManager-backed singleton view; a dedicated-server room injects its
## own per-room context before the node enters the tree.
var net: NetContext = NetContext.new()

## Client-side prompt display. The base port is all no-ops (the dedicated
## server's HeadlessBoard keeps it); GameBoard and the harness stub install
## their adapter in _ready.
var client_board: ClientBoard = ClientBoard.new()

## Host-side receive port. The base is all no-ops (the harness stub is never
## a host); GameBoard and HeadlessBoard install their adapter in _ready.
var host_board: HostBoard = HostBoard.new()

## Whether this board's match is a multiplayer one, recorded once when the
## node is ready. NetworkManager's mode can change under a live board (a
## lobby-bot game switches back to online mode just before its scene is
## freed); that match must still never broadcast.
var is_multiplayer_match: bool = false

## Host: GameLog tokens and SFX names buffered for the next state broadcast
## (piggybacked on the envelope, then cleared). Appended via queue_log_token /
## queue_sound.
var pending_log_tokens: Array = []
var pending_sound_events: PackedStringArray = []
## Host: card flights (CardFlight, full ids) buffered for the next state
## broadcast; each peer's envelope carries them as that seat may see them
## (`CardFlight.for_viewer`). Appended via queue_flight.
var pending_flights: Array[Dictionary] = []

## Host: the one open remote prompt. MatchHost and EffectUIRouter open every
## prompt a remote seat must answer through it; a resync sends it again.
var prompts: RemotePrompts = RemotePrompts.new(self)

var _session: GameSession

# Host broadcast state
var _state_version: int = 0 # Incremented on each broadcast (host only)
var _broadcast_pending: bool = false # Debounce flag for frame-based coalescing
var _last_sent_states: Dictionary = {} # Host: peer_id -> last serialized state sent
var _last_sent_versions: Dictionary = {} # Host: peer_id -> version of that peer's last state
# Host: the match's log as broadcast so far (tokens blanked by queue_log_token).
# A full state carries all of it, for a client that missed some
# (hunterdurbin/godzilla-sim-issue-tracker#448).
var _sent_log: Array = []
# Host: the finished match's result as it went out (send_game_ended),
# re-sent to a client that resyncs after game over (resync_client).
# _game_ended is false while the match is live.
var _game_ended: bool = false
var _game_end_winner_id: int = -1
var _game_end_reason_key: String = ""
# Host: the replay of every match finished since the board opened
# (gzip-compressed JSON, oldest first), held until the players are done
# (hold_replay / hand_over_replays), each until the client confirms it. A
# rematch's reset keeps them.
var _held_replays: Array[PackedByteArray] = []
# Host: the oldest held replay is out and its receipt has not come back.
var _handing_over: bool = false
# Host: peer_id -> when its last resync request was answered (ticks), or will
# be while one is held (_take_resync_request).
var _resync_answers_ms: Dictionary[int, int] = {}

# Host: the client's board is not ready (hold_sends): nothing goes out.
var _holding: bool = false
# Host: what send_to_peers was given meanwhile, in order ([rpc_method, args]).
var _held_sends: Array[Array] = []

# Client receive state
var _client_state_version: int = 0 # Last received version (client only)
var _client_full_state: Dictionary = {} # Client: accumulated full state from deltas
var _client_log_count: int = 0 # Client: how many of the match's log entries it has
var _last_resync_request_ms: int = 0 # Client: rate-limit resync requests
# Client: who may send a host -> client RPC (_from_authority).
var _sender_guard: RpcSenderGuard = RpcSenderGuard.new()


func _ready() -> void:
	is_multiplayer_match = net.is_multiplayer()
	_session = get_parent()
	# Null for a bare MultiplayerSync whose _ready a test calls by hand
	# (test_state_broadcast_fields: the match type is fixed at _ready).
	if _session:
		_session.match_reset.connect(_on_match_reset)
		multiplayer.peer_connected.connect(_forget_resync_answers)


# --- State broadcast (host) ---

## Queue a state broadcast for the end of the current frame. Multiple calls
## per frame coalesce into one packet.
func broadcast_state() -> void:
	if not is_multiplayer_match or not net.is_host():
		return
	if not _session.turn_manager or not _session.turn_manager.game_state:
		return
	if not _broadcast_pending:
		_broadcast_pending = true
		_do_broadcast.call_deferred()


## Force any pending broadcast to send immediately.
## Call before sending RPCs that depend on the client having up-to-date state.
func flush_broadcast() -> void:
	if _broadcast_pending:
		_do_broadcast()


func _do_broadcast() -> void:
	_broadcast_pending = false
	if _holding:
		return # release_sends broadcasts; the log, sounds and flights stay buffered
	if not is_multiplayer_match or not net.is_host():
		return
	if not _session.turn_manager or not _session.turn_manager.game_state:
		return

	_state_version += 1
	var sent_any := false
	# Viewer-independent numbers, computed once per broadcast.
	var shared := _shared_state_numbers()
	for peer_id in net.peer_player_map:
		if peer_id == 1:
			continue # Don't send to self (server peer ID is 1)
		var viewer_id: int = net.peer_player_map[peer_id]
		var state_dict := _serialize_game_state(viewer_id, shared)

		var last_state: Dictionary = _last_sent_states.get(peer_id, {})
		var is_full := last_state.is_empty()
		var envelope: Dictionary
		if is_full:
			# First broadcast to this peer or after resync: send full state
			envelope = {"v": _state_version, "bv": - 1, "d": state_dict}
		else:
			var delta := StateCodec.compute_delta(last_state, state_dict)
			if delta.is_empty() and pending_log_tokens.is_empty() and pending_sound_events.is_empty() \
					and pending_flights.is_empty():
				# Nothing changed for this peer, no logs, no sounds — skip
				continue
			envelope = {"v": _state_version, "bv": _last_sent_versions.get(peer_id, 0), "d": delta}

		# Piggyback the log on the envelope: the buffered tokens, on a full
		# state after everything sent before them. "ln" is the first one's
		# place in the match's log (_take_log).
		var log_entries := _sent_log + pending_log_tokens if is_full else pending_log_tokens
		if not log_entries.is_empty():
			envelope["log"] = log_entries
			envelope["ln"] = 0 if is_full else _sent_log.size()

		# Piggyback buffered sound events on the envelope
		if not pending_sound_events.is_empty():
			envelope["sfx"] = Array(pending_sound_events)

		# Piggyback buffered card flights, blanked for this peer's seat: a
		# card id the viewer may not see never leaves the host
		# (hunterdurbin/godzilla-sim-issue-tracker#239 row 9).
		if not pending_flights.is_empty():
			envelope["fl"] = flights_for(viewer_id)

		_last_sent_states[peer_id] = state_dict.duplicate(true)
		_last_sent_versions[peer_id] = _state_version
		sent_any = true

		var raw_bytes := var_to_bytes(envelope)
		if raw_bytes.size() > 32768:
			# Telemetry, not a fault — keep out of the warning channel.
			print("[BROADCAST] Large state packet: %d bytes (v=%d, full=%s)" % [
				raw_bytes.size(), _state_version, str(is_full)])
		send_to_peer(peer_id, _rpc_receive_state, [StateCodec.wrap_state_payload(raw_bytes)])
	if not sent_any:
		# Nothing went out to anyone (skips only happen with empty log/sfx/
		# flight buffers) — reclaim the version so idle frames don't churn it.
		_state_version -= 1
		return
	_sent_log.append_array(pending_log_tokens)
	pending_log_tokens.clear()
	pending_sound_events.clear()
	pending_flights.clear()


## Host: buffer a log token for the next broadcast and request one, so a
## log-only event (no state change) still reaches the clients — and the
## pre-prompt flush sends it before the next remote prompt. Hidden cards'
## ids are blanked first (GameLog.for_broadcast,
## hunterdurbin/godzilla-sim-issue-tracker#123 row 17): a client never
## receives the id of a card that moved hidden → hidden, while `token`
## itself (the host's log and replay recorder) keeps it.
func queue_log_token(token: Dictionary) -> void:
	pending_log_tokens.append(GameLog.for_broadcast(token))
	broadcast_state()


## Host: buffer a played sound for the next broadcast (clients play the
## envelope's sounds on receive).
func queue_sound(sound_name: String) -> void:
	pending_sound_events.append(sound_name)


## Host: buffer a card flight (GameEvents.card_flight, full ids) for the
## next broadcast and request one. Each peer gets it blanked for its seat.
func queue_flight(flight: Dictionary) -> void:
	pending_flights.append(flight)
	broadcast_state()


## Host: the buffered flights as seat `viewer_id` receives them.
func flights_for(viewer_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for flight in pending_flights:
		out.append(CardFlight.for_viewer(flight, viewer_id))
	return out


## Host: drop whatever is buffered for the next broadcast (dedicated-server
## rematch, before the new match's first broadcast).
func clear_broadcast_buffers() -> void:
	pending_log_tokens.clear()
	pending_sound_events.clear()
	pending_flights.clear()


## The viewer-independent parts of the state message — every seat's Total
## breakdowns (the counter labels, CP / threat badges and chips) and the
## modifier breakdowns — so a broadcast computes them once for every peer.
func _shared_state_numbers() -> Dictionary:
	var tm: TurnManager = _session.turn_manager
	var eh := tm.effect_handler
	return {
		"totals": _session.compute_total_breakdowns(),
		"breakdowns": ModifierBreakdown.build_board(eh, tm.game_state) if eh else {},
	}


func _serialize_game_state(viewer_id: int, shared: Dictionary = {}) -> Dictionary:
	var tm: TurnManager = _session.turn_manager
	var gs := tm.game_state
	var eh := tm.effect_handler
	if shared.is_empty():
		shared = _shared_state_numbers()
	var seats := gs.players.size()
	var zone_rank: Array = []
	var hand_rank: Array = []
	var hand_power: Array = []
	for i in range(seats):
		zone_rank.append(eh.queries.get_zone_rank_modifiers(i) if eh else [])
		hand_rank.append(_session.compute_hand_rank_mods(gs.players[i]) if eh else [])
		hand_power.append(_session.compute_hand_power_mods(gs.players[i]) if eh else [])
	var data := {
		"state_version": _state_version,
		"current_player_id": gs.current_player_id,
		"current_phase": int(gs.current_phase),
		"current_sub_phase": gs.current_sub_phase,
		"turn_number": gs.turn_number,
		"is_game_over": tm.is_game_over,
		"players": [],
		"total_breakdowns": shared["totals"],
		"zone_rank_modifiers": zone_rank,
		"hand_rank_modifiers": hand_rank,
		"hand_power_modifiers": hand_power,
		"modifier_breakdowns": ModifierBreakdown.build_all(eh, gs, viewer_id, shared["breakdowns"]) if eh else {},
		"player_names": Array(gs.player_names),
		"first_player_id": _session.first_player_id,
	}
	for i in range(seats):
		var pd := StateCodec.serialize_player_state(gs.players[i])
		if i != viewer_id:
			# Strip hand and monster deck data for opponent — hand_count /
			# monster_deck_count (already serialized) carry the sizes
			pd.erase("hand")
			pd["monster_deck_count"] = pd["monster_deck"].size()
			pd.erase("monster_deck")
		data["players"].append(pd)
	# Include hash of shared game state for desync detection
	data["state_hash"] = StateCodec.compute_state_hash(gs)
	return data


# --- Holding until the client's board is ready (host) ---

## The client's board can't take messages yet (MatchHost.prepare,
## NetContext.awaits_client_board): state broadcasts and what goes to every
## peer (chat, a result) wait for release_sends.
func hold_sends() -> void:
	_holding = true


func is_holding_sends() -> bool:
	return _holding


## The client's board is ready: the state goes out, then what was held, in
## order.
func release_sends() -> void:
	_holding = false
	broadcast_state()
	flush_broadcast()
	var held := _held_sends
	_held_sends = []
	for send: Array in held:
		send_to_peers(send[0], send[1])


# --- Reset / resync helpers ---

## A rematch (the session's match_reset): the sync state starts afresh.
func _on_match_reset() -> void:
	reset_for_rematch()


## Reset all sync state for a rematch (host and client paths): on the
## session's match_reset (GameSession.reset_match, which every host's and
## board client's rematch runs), and called by the harness's headless test
## client.
func reset_for_rematch() -> void:
	_state_version = 0
	_client_state_version = 0
	_broadcast_pending = false
	_last_sent_states = {}
	_last_sent_versions = {}
	_client_full_state = {}
	_sent_log.clear()
	_client_log_count = 0
	prompts.clear()
	_game_ended = false
	_game_end_winner_id = -1
	_game_end_reason_key = ""


## Client: reset the delta stream so the next broadcast must be a full state
## (used after a reconnect re-established the peer), and a prompt answered
## before it may be shown again. The log it has stays, and stays counted.
func reset_client_stream() -> void:
	_client_full_state = {}
	_client_state_version = 0
	_last_resync_request_ms = 0
	prompts.forget_answer()


## Host: force the next broadcast to carry full state, and send it now.
## peer_id > 0 resets only that peer's delta stream; 0 resets everyone's.
func force_full_broadcast(peer_id: int = 0) -> void:
	if peer_id > 0:
		_last_sent_states.erase(peer_id)
		_last_sent_versions.erase(peer_id)
	else:
		_last_sent_states.clear()
		_last_sent_versions.clear()
	broadcast_state()
	flush_broadcast()


## Host: full-state resync for a (re)connected client, telling it how the
## first-player choice stands (MatchHost) and sending the open remote prompt
## again if the host was waiting on that client's input, otherwise
## re-prompting whoever's turn it is. After game over it re-sends that
## client the match's result instead, as it first went out
## (send_game_ended): a client that was away when the match ended (the
## opponent claimed the win) would otherwise be left on a frozen board
## (hunterdurbin/godzilla-sim-issue-tracker#297). Never a replay: those go
## out once there is no rematch (hand_over_replays).
## Nothing while the sends are held: release_sends brings the client all of it.
func resync_client(peer_id: int) -> void:
	if _holding:
		return
	force_full_broadcast(peer_id)
	if _session.is_match_over():
		_resend_game_end(peer_id)
		return
	if _session.match_host:
		_session.match_host.resend_first_player_choice(peer_id, int(net.peer_player_map.get(peer_id, -1)))
	if prompts.is_open():
		prompts.resend(peer_id)
	elif _session.turn_manager and not _session.turn_manager.is_game_over:
		# (_on_awaiting_action handles both host and client turn cases)
		var valid_actions := _session.turn_manager.rules_engine.get_valid_actions(_session.turn_manager.game_state)
		if not valid_actions.is_empty():
			host_board.resume_action_prompt(valid_actions)


## Host: answer `peer_id`'s resync request: at once and in full
## (resync_client), or, when its last one was answered less than
## RESYNC_ANSWER_INTERVAL_MS ago, as soon as that has passed, with the state
## alone. Requests that come while one is held share its answer. It needs no
## more: the client was there for its last answer, which held its open prompt or
## the result, and has been sent every one since.
func _take_resync_request(peer_id: int) -> void:
	var now := Time.get_ticks_msec()
	var next: int = _resync_answers_ms.get(peer_id, now - RESYNC_ANSWER_INTERVAL_MS) + RESYNC_ANSWER_INTERVAL_MS
	if next <= now:
		_resync_answers_ms[peer_id] = now
		resync_client(peer_id)
	elif next <= now + RESYNC_ANSWER_INTERVAL_MS:
		_resync_answers_ms[peer_id] = next
		get_tree().create_timer((next - now) / 1000.0, true, false, true).timeout.connect(
				_answer_held_resync.bind(peer_id, next))


## The answer held until `due`; nothing when the client has left, or is back on
## a new connection (_forget_resync_answers).
func _answer_held_resync(peer_id: int, due: int) -> void:
	if net.peer_player_map.has(peer_id) and _resync_answers_ms.get(peer_id, -1) == due:
		force_full_broadcast(peer_id)


## A new connection may reuse a peer id (relay: always the same one), and what
## went out on the old one may be lost: its first request is answered in full.
func _forget_resync_answers(peer_id: int) -> void:
	_resync_answers_ms.erase(peer_id)


## Host: the recorded result, to `peer_id` alone, and the decline where no
## rematch can follow any more. Nothing when no end was sent.
func _resend_game_end(peer_id: int) -> void:
	if not _game_ended or peer_id <= 0:
		return
	send_to_peer(peer_id, _rpc_receive_game_ended, [_game_end_winner_id, _game_end_reason_key])
	if _session.match_host and _session.match_host.is_rematch_closed():
		send_to_peer(peer_id, _rpc_rematch_declined)


## A JSON array of card ids -> display copies.
static func _json_cards(json: String) -> Array[Dictionary]:
	var parsed: Variant = JSON.parse_string(json)
	return StateCodec.ids_to_cards(parsed if parsed is Array else [])


## A {player_id, index, ...} card location with its JSON floats restored.
static func _int_location(loc: Dictionary) -> Dictionary:
	if not loc.is_empty():
		loc["player_id"] = int(loc.get("player_id", -1))
		loc["index"] = int(loc.get("index", -1))
	return loc


## Rate-limited resync request (client only). Prevents flooding the host with
## resync RPCs when multiple deltas fail in quick succession.
func _request_resync_throttled() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_resync_request_ms < RESYNC_COOLDOWN_MS:
		return # Too soon — skip this resync request
	_last_resync_request_ms = now
	RpcLogger.log_send("request_resync", 0)
	_rpc_request_resync.rpc_id(net.host_peer_id)


## Client -> host: send one of this node's RPCs (`rpc_method`, e.g.
## `_rpc_choice_resolved`) to the host with `args`, exactly as
## `rpc_method.rpc_id(host, ...)` would, and logs it to RpcLogger.
## RemoteMatchCommands' only way out, and the board modules' client sends
## (concede, resync, claim win); overridable so unit tests record the wire
## instead of sending it.
func send_to_host(rpc_method: Callable, args: Array = []) -> void:
	var method := rpc_method.get_method()
	RpcLogger.log_send(String(method).trim_prefix("_rpc_"), _wire_size(args))
	callv(&"rpc_id", [net.host_peer_id, method] + args)


## Host -> the client(s) seated at `seat`: send one of this node's RPCs
## (`rpc_method`, e.g. `_rpc_receive_action_context`) with `args`, as
## `rpc_method.rpc_id(peer, ...)` would for each peer of the seat in the seat
## map; nothing when no peer holds the seat (it is disconnected: its resync
## sends the open prompt again). MatchHost's way to a REMOTE seat; overridable
## so unit tests record the wire instead of sending it.
func send_to_seat(seat: int, rpc_method: Callable, args: Array = []) -> void:
	for peer_id: int in net.peer_player_map:
		if int(net.peer_player_map[peer_id]) == seat:
			send_to_peer(peer_id, rpc_method, args)


## This peer -> every connected peer: send one of this node's RPCs with
## `args`, as `rpc_method.rpc(...)` would (a host's mirrors; LogChat's chat
## from either side). Kept for release_sends while the client's board is not
## ready. Overridable like send_to_seat.
func send_to_peers(rpc_method: Callable, args: Array = []) -> void:
	if _holding:
		_held_sends.append([rpc_method, args])
		return
	var method := rpc_method.get_method()
	RpcLogger.log_send(String(method).trim_prefix("_rpc_"), _wire_size(args))
	callv(&"rpc", [method] + args)


## This peer -> the one peer `peer_id`: send one of this node's RPCs with `args`,
## as `rpc_method.rpc_id(peer_id, ...)` would. Overridable like send_to_seat.
func send_to_peer(peer_id: int, rpc_method: Callable, args: Array = []) -> void:
	var method := rpc_method.get_method()
	RpcLogger.log_send(String(method).trim_prefix("_rpc_"), _wire_size(args))
	callv(&"rpc_id", [peer_id, method] + args)


## Host -> every peer: the match ended (`winner_id`, `reason_key`). Recorded
## as sent, so a client that resyncs after game over gets the same result
## (resync_client). Every host's game end goes out here.
func send_game_ended(winner_id: int, reason_key: String) -> void:
	_game_ended = true
	_game_end_winner_id = winner_id
	_game_end_reason_key = reason_key
	send_to_peers(_rpc_receive_game_ended, [winner_id, reason_key])


## Host: keep a finished match's replay (gzip-compressed JSON) for the
## client until hand_over_replays.
func hold_replay(compressed: PackedByteArray) -> void:
	_held_replays.append(compressed)


func has_held_replays() -> bool:
	return not _held_replays.is_empty()


## Host -> every peer: the held replays, oldest first and one at a time (a
## relay connection buffers 1 MB and drops what does not fit): the next goes
## out when the client has answered with _rpc_replay_saved (confirm_replay),
## and _rpc_replays_sent after the last answer. For when the match is really
## over, with no rematch to follow. With nothing held the closing message
## goes out at once, so a client waiting to leave can. Nothing while a
## handover is under way.
func hand_over_replays() -> void:
	if not _handing_over:
		_send_next_replay()


## The oldest held replay, or the closing message when none is left.
func _send_next_replay() -> void:
	_handing_over = has_held_replays()
	if _handing_over:
		send_to_peers(_rpc_receive_replay, [_held_replays[0]])
	else:
		send_to_peers(_rpc_replays_sent)


## Host: the client saved the replay that is out: it is held no longer and
## the next goes out. False, and nothing happens, when none is out.
func confirm_replay() -> bool:
	if not _handing_over:
		return false
	_held_replays.pop_front()
	_send_next_replay()
	return true


## Host: the client is gone, so no receipt will come. What it has not
## confirmed stays held, for a next handover should it return.
func stop_handover() -> void:
	_handing_over = false


## Host: how many replays the handover under way still has to get across,
## the one that is out included; 0 when none is under way.
func replays_owed() -> int:
	return _held_replays.size() if _handing_over else 0


## This screen's player asks for a rematch with a changed deck, `deck`
## ({deck_name, monster, main}). The host builds the next match, so the deck
## goes to it alone; any other peer (a host's client, the opponent of a
## dedicated server's client) gets an empty object, which says only that the
## deck changed. The host last: its restart, once every player asked, would
## overtake the others' message.
func send_rematch_with_deck(deck: Dictionary) -> void:
	if net.is_host():
		send_to_peers(_rpc_rematch_with_deck, ["{}"])
		return
	for peer_id: int in _connected_peers():
		if peer_id != net.host_peer_id:
			send_to_peer(peer_id, _rpc_rematch_with_deck, ["{}"])
	send_to_host(_rpc_rematch_with_deck, [JSON.stringify(deck)])


## The peers this one reaches (overridable: unit tests have no connection).
func _connected_peers() -> PackedInt32Array:
	return multiplayer.get_peers()


## The RpcLogger size of an RPC's arguments: string lengths, byte-array
## sizes, 4 per number.
static func _wire_size(args: Array) -> int:
	var size := 0
	for arg: Variant in args:
		if arg is String:
			size += (arg as String).length()
		elif arg is PackedByteArray:
			size += (arg as PackedByteArray).size()
		else:
			size += 4
	return size


## The RPC's sending peer (overridable: unit tests have no SceneMultiplayer).
## 0 outside an RPC (a direct call), and off the tree.
func _remote_sender_id() -> int:
	return multiplayer.get_remote_sender_id() if is_inside_tree() else 0


## Client-side gate for every host -> client RPC, the first statement of
## each such handler (check_rpc_sender_guard.py): true when this peer is a
## client and the call came from the host or dedicated server, or is a
## direct call (RpcSenderGuard: one warning per refused sender and RPC;
## `method` is the handler's name). Without it the server's relay let a
## modified client reset its opponent into a rematch, end its game or open
## prompts on it (hunterdurbin/godzilla-sim-issue-tracker#204). On the host
## the RPC is dropped silently, as before: the server receives every client
## broadcast it relays.
func _from_authority(method: StringName) -> bool:
	if net.is_host():
		return false
	return _sender_guard.allows(method, _remote_sender_id(), net.host_peer_id)


## Host: the sending peer's seat, or -1 when it has none (then the RPC is
## dropped).
func _sender_seat() -> int:
	return int(net.peer_player_map.get(_remote_sender_id(), -1))


## The host's seat names as a client takes them (before disambiguation, so
## its " (2)" suffix is never cut).
static func _received_names(names_data: Array) -> Array[String]:
	var names: Array[String] = []
	for seat in names_data.size():
		names.append(ChatFilter.sanitize_name(str(names_data[seat]), "Player %d" % (seat + 1)))
	return names


## A JSON object payload, or null when it isn't one.
static func _json_dict(json: String) -> Variant:
	var parsed: Variant = JSON.parse_string(json)
	return parsed if parsed is Dictionary else null


# --- First-player choice ---

## Host -> Client
@rpc("any_peer", "call_remote", "reliable")
func _rpc_first_player_waiting() -> void:
	RpcLogger.log_receive("first_player_waiting", 0)
	if not _from_authority(&"_rpc_first_player_waiting"):
		return
	client_board.first_player_waiting()


## Host -> Client
@rpc("any_peer", "call_remote", "reliable")
func _rpc_first_player_choice_requested() -> void:
	RpcLogger.log_receive("first_player_choice_requested", 0)
	if not _from_authority(&"_rpc_first_player_choice_requested"):
		return
	client_board.first_player_choice_requested()


## Client -> Host
@rpc("any_peer", "call_remote", "reliable")
func _rpc_first_player_choice_resolved(chosen_id: int) -> void:
	RpcLogger.log_receive("first_player_choice_resolved", 4)
	if not net.is_host():
		return
	var seat := _sender_seat()
	if seat < 0:
		return
	host_board.first_player_chosen(seat, chosen_id)


## Host -> Client
@rpc("any_peer", "call_remote", "reliable")
func _rpc_cleanup_first_player() -> void:
	RpcLogger.log_receive("cleanup_first_player", 0)
	if not _from_authority(&"_rpc_cleanup_first_player"):
		return
	client_board.first_player_cleanup()


# --- Concede / rematch ---

## Client -> Host
@rpc("any_peer", "call_remote", "reliable")
func _rpc_concede() -> void:
	RpcLogger.log_receive("concede", 0)
	if not net.is_host():
		return
	var seat := _sender_seat()
	if seat < 0:
		return
	host_board.concede(seat)


## Peer -> Peer
@rpc("any_peer", "call_remote", "reliable")
func _rpc_rematch_requested() -> void:
	RpcLogger.log_receive("rematch_requested", 0)
	if not net.is_host():
		client_board.rematch_requested()
		return
	var seat := _sender_seat()
	if seat >= 0:
		host_board.rematch_requested(seat)


## Peer -> Peer (send_rematch_with_deck). The host reads the payload
## {deck_name, monster, main}, anything but a JSON object dropped; to a client
## the RPC itself says the opponent's deck changed, and it reads no payload.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_rematch_with_deck(payload_json: String) -> void:
	RpcLogger.log_receive("rematch_with_deck", payload_json.length())
	if not net.is_host():
		client_board.rematch_with_deck()
		return
	var payload: Variant = _json_dict(payload_json)
	if payload == null:
		push_warning("[Rematch] Dropped a rematch deck payload that isn't a JSON object")
		return
	var seat := _sender_seat()
	if seat >= 0:
		host_board.rematch_with_deck(seat, payload)


## Host -> Client
@rpc("any_peer", "call_remote", "reliable")
func _rpc_execute_rematch() -> void:
	RpcLogger.log_receive("execute_rematch", 0)
	if not _from_authority(&"_rpc_execute_rematch"):
		return
	client_board.rematch_executed()


## Peer -> Peer
@rpc("any_peer", "call_remote", "reliable")
func _rpc_rematch_declined() -> void:
	RpcLogger.log_receive("rematch_declined", 0)
	if not net.is_host():
		client_board.rematch_declined()
		return
	var seat := _sender_seat()
	if seat >= 0:
		host_board.rematch_declined(seat)


# --- Action submission and state sync (real bodies live here) ---

## Client -> Host: submit an action, the answer to the action prompt open for
## the sender's seat. It is taken only while the engine awaits it; refused, the
## open prompt stays.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_submit_action(action_type: int, params_json: String) -> void:
	RpcLogger.log_receive("submit_action", 4 + params_json.length())
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"action_context", _sender_seat(), [action_type, params_json])


## Host -> Client: full or delta game state update
@rpc("any_peer", "call_remote", "reliable")
func _rpc_receive_state(state_bytes: PackedByteArray) -> void:
	RpcLogger.log_receive("receive_state", state_bytes.size())
	if not _from_authority(&"_rpc_receive_state"):
		return
	if state_bytes.is_empty():
		return
	var raw_bytes := StateCodec.unwrap_state_payload(state_bytes)
	if raw_bytes.is_empty():
		push_warning("[STATE] Payload unwrap failed (wire size=%d)" % state_bytes.size())
		_request_resync_throttled()
		return
	var decoded: Variant = bytes_to_var(raw_bytes)
	if decoded == null or not decoded is Dictionary:
		push_warning("[STATE] bytes_to_var failed or returned non-Dictionary (raw size=%d)" % raw_bytes.size())
		_request_resync_throttled()
		return
	var envelope: Dictionary = decoded
	if envelope.is_empty():
		return

	# A log row is drawn once, with the names known then: a full state's come
	# before its log (a new process knows none yet).
	if int(envelope.get("bv", -1)) == -1:
		_take_player_names(envelope.get("d", {}))
	_take_log(envelope)

	# Play piggybacked sound events from host
	if envelope.has("sfx"):
		for sfx_name in envelope["sfx"]:
			SfxManager.play(str(sfx_name))

	var version: int = int(envelope.get("v", 0))
	var base_version: int = int(envelope.get("bv", -1))
	var payload: Dictionary = envelope.get("d", {})

	# Unwrap envelope: full state or delta
	var data: Dictionary
	if base_version == -1:
		# Full state
		data = payload
		_client_full_state = data.duplicate(true)
	else:
		if _client_state_version != base_version:
			# Self-healing (resync requested) — routine under packet loss.
			print("[DELTA] Base version mismatch: have %d, got bv=%d. Requesting resync." % [_client_state_version, base_version])
			_request_resync_throttled()
			return
		_client_full_state = StateCodec.apply_delta(_client_full_state, payload)
		data = _client_full_state

	# Validate that the data has required fields before processing
	if not data.has("current_player_id") or not data.has("players"):
		push_warning("[STATE] Received state missing required fields — requesting resync")
		_request_resync_throttled()
		return

	# Track state version for desync detection
	if version > 0 and _client_state_version > 0 and version < _client_state_version:
		# Benign out-of-order delivery, not a state divergence — tagged
		# [STATE] (not [DESYNC]) so the harness grep doesn't false-positive.
		print("[STATE] Received state version %d but already at %d — out-of-order delivery" % [version, _client_state_version])
	_client_state_version = version

	var players_data: Array = data["players"]
	if players_data.size() < 2:
		push_warning("[STATE] players array too small: %d" % players_data.size())
		_request_resync_throttled()
		return
	_session.first_player_id = int(data.get("first_player_id", 0))
	# The match as this client shows it (ClientMatchView): whose turn, the
	# phase, every seat's player state and display values.
	var view := _session.client_match
	view.apply_snapshot(data, _session.table.viewer())

	# Apply monster color gradient and send player name on first state receive
	if not view.gradients_applied:
		view.gradients_applied = true
		client_board.apply_monster_gradients()
		RpcLogger.log_send("send_player_name", GameSettings.player_name.length())
		_rpc_send_player_name.rpc_id(net.host_peer_id, GameSettings.player_name)

	_take_player_names(data)

	# Desync detection: compare state hash from host with locally reconstructed state
	if data.has("state_hash"):
		var host_hash: int = int(data["state_hash"])
		var local_hash: int = StateCodec.compute_client_state_hash(
			view.players(),
			int(data.get("turn_number", 0)),
			view.current_seat(),
			int(data.get("current_phase", 0)))
		if host_hash != local_hash:
			push_warning("[DESYNC] State hash mismatch at version %d (turn %d, phase %d) — host=%d local=%d" % [
				_client_state_version,
				int(data.get("turn_number", 0)),
				int(data.get("current_phase", 0)),
				host_hash, local_hash])
			# Auto-resync if this was a delta (full state hash mismatch is a real desync)
			if base_version >= 0:
				push_warning("[DELTA] Hash mismatch after delta apply — requesting resync")
				_request_resync_throttled()

	# Queue piggybacked card flights just before the state applies, so the
	# board holds their landing places when it renders the new state. Only
	# here: an envelope refused above (a stale delta base, a resync) never
	# applies, so its flights must not play (hunterdurbin/godzilla-sim#373
	# review).
	_play_envelope_flights(envelope)

	# Update UI
	var client_phase := int(data["current_phase"]) as CardEnums.GamePhase
	var client_sub_phase: int = int(data.get("current_sub_phase", 0))
	client_board.apply_state(view.current_seat(), client_phase, client_sub_phase)

	# First successful apply: session is ready for client-side module binding
	_session.mark_client_started()
	_session.client_state_applied.emit()


## Client: hand a state's player names to the ClientBoard port, which tells two
## equal ones apart from this seat's side.
func _take_player_names(data: Dictionary) -> void:
	var names_data: Variant = data.get("player_names", [])
	if names_data is Array and names_data.size() == 2:
		client_board.set_player_names(_received_names(names_data))


## Client: hand a state envelope's log entries (`log`, tokens rendered in the
## local locale) to the ClientBoard port, each once: `ln` is the first one's
## place in the match's log, and those this client has are skipped. When entries
## before it are missing, an envelope was lost: none is taken, as the resync its
## delta asks for brings them all in order.
func _take_log(envelope: Dictionary) -> void:
	var entries: Array = envelope.get("log", [])
	var first := int(envelope.get("ln", _client_log_count))
	if first > _client_log_count:
		return
	for i in range(_client_log_count - first, entries.size()):
		client_board.append_log_entry(entries[i])
	_client_log_count = maxi(_client_log_count, first + entries.size())


## Client: hand a state envelope's card flights (`fl`, CardFlight wire form,
## already blanked for this seat) to the ClientBoard port, decoded; a
## malformed one is dropped.
func _play_envelope_flights(envelope: Dictionary) -> void:
	if not envelope.get("fl") is Array:
		return
	var flights: Array[Dictionary] = []
	for raw: Variant in envelope["fl"]:
		var flight := CardFlight.from_wire(raw)
		if not flight.is_empty():
			flights.append(flight)
	if not flights.is_empty():
		client_board.play_flights(flights)


## Client -> Host: request full state resend (delta base version mismatch or
## hash mismatch) and of the open prompt, if it is this client's.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_resync() -> void:
	if not net.is_host():
		return
	RpcLogger.log_receive("request_resync", 0)
	if _sender_seat() < 0:
		return # A seatless peer has no match view to resync
	_take_resync_request(_remote_sender_id())


## Host -> Client: the valid actions and playable card data for this
## client's turn. Top-level arrays come back as ints; a payload of the wrong
## shape is dropped.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_receive_action_context(actions_json: String, playable_json: String) -> void:
	RpcLogger.log_receive("receive_action_context", actions_json.length() + playable_json.length())
	if not _from_authority(&"_rpc_receive_action_context"):
		return
	prompts.receive(&"action_context", [actions_json, playable_json])


## Host -> Client: legacy raw-string log line.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_receive_log(text: String) -> void:
	RpcLogger.log_receive("receive_log", text.length())
	if not _from_authority(&"_rpc_receive_log"):
		return
	client_board.receive_log(text)


## Peer -> Peer. The sender's seat argument is not trusted: the host takes
## the seat from its seat map, and a client's only peer is its opponent.
## (Senders still pass it — the RPC's wire signature is unchanged.)
@rpc("any_peer", "call_remote", "reliable")
func _rpc_receive_chat(_sender_player_id: int, text: String) -> void:
	RpcLogger.log_receive("receive_chat", 4 + text.length())
	if not net.is_host():
		client_board.receive_chat(text)
		return
	var seat := _sender_seat()
	if seat >= 0:
		host_board.receive_chat(seat, text)


## Host -> Client: which ability the NEXT prompt belongs to (sent reliably
## just before the prompt RPC, so ordering is guaranteed).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_ability_banner(card_id: String, label: String) -> void:
	if not _from_authority(&"_rpc_ability_banner"):
		return
	var router: EffectUIRouter = get_node_or_null("../EffectUIRouter")
	if router:
		router.set_remote_banner(card_id, label)


## Host -> Client: the number of the prompt sent right after it, by which the
## client knows one sent again (RemotePrompts).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_prompt_number(number: int) -> void:
	RpcLogger.log_receive("prompt_number", 4)
	if not _from_authority(&"_rpc_prompt_number"):
		return
	prompts.expect(number)


# --- Effect overlay request/resolve pairs ---

@rpc("any_peer", "call_remote", "reliable")
func _rpc_deck_search_requested(matching_json: String, all_json: String, prompt: String, allow_skip: bool = true) -> void:
	RpcLogger.log_receive("deck_search_requested", matching_json.length() + all_json.length() + prompt.length())
	if not _from_authority(&"_rpc_deck_search_requested"):
		return
	prompts.receive(&"deck_search", [matching_json, all_json, prompt, allow_skip])


## Client -> Host: deck search resolved (player chose a card or skipped)
@rpc("any_peer", "call_remote", "reliable")
func _rpc_deck_search_resolved(selected_json: String) -> void:
	RpcLogger.log_receive("deck_search_resolved", selected_json.length())
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"deck_search", _sender_seat(), [selected_json])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_deck_arrange_requested(cards_json: String, prompt: String) -> void:
	RpcLogger.log_receive("deck_arrange_requested", cards_json.length() + prompt.length())
	if not _from_authority(&"_rpc_deck_arrange_requested"):
		return
	prompts.receive(&"deck_arrange", [cards_json, prompt])


## Client -> Host: deck arrange resolved: the kept cards' ids (top first) and
## the discarded ones'.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_deck_arrange_resolved(keep_json: String, discard_json: String) -> void:
	RpcLogger.log_receive("deck_arrange_resolved", keep_json.length() + discard_json.length())
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"deck_arrange", _sender_seat(), [keep_json, discard_json])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_card_select_requested(matching_json: String, all_json: String, prompt: String, min_count: int, max_count: int) -> void:
	RpcLogger.log_receive("card_select_requested", matching_json.length() + all_json.length() + prompt.length())
	if not _from_authority(&"_rpc_card_select_requested"):
		return
	prompts.receive(&"card_select", [matching_json, all_json, prompt, min_count, max_count])


## Client -> Host: card select resolved (player selected cards or skipped)
@rpc("any_peer", "call_remote", "reliable")
func _rpc_card_select_resolved(selected_json: String) -> void:
	RpcLogger.log_receive("card_select_resolved", selected_json.length())
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"card_select", _sender_seat(), [selected_json])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_hand_card_selection_requested(indices_json: String, prompt: String, allow_skip: bool, source_id: String = "") -> void:
	RpcLogger.log_receive("hand_card_selection_requested", indices_json.length() + prompt.length() + 1)
	if not _from_authority(&"_rpc_hand_card_selection_requested"):
		return
	prompts.receive(&"hand_card_selection", [indices_json, prompt, allow_skip, source_id])


## Client -> Host: hand card selection resolved
@rpc("any_peer", "call_remote", "reliable")
func _rpc_hand_card_selection_resolved(hand_index: int) -> void:
	RpcLogger.log_receive("hand_card_selection_resolved", 4)
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"hand_card_selection", _sender_seat(), [hand_index])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_confirmation_requested(prompt: String, setting: String) -> void:
	RpcLogger.log_receive("confirmation_requested", prompt.length() + setting.length())
	if not _from_authority(&"_rpc_confirmation_requested"):
		return
	prompts.receive(&"confirmation", [prompt, setting])


## Client -> Host: confirmation resolved
@rpc("any_peer", "call_remote", "reliable")
func _rpc_confirmation_resolved() -> void:
	RpcLogger.log_receive("confirmation_resolved", 0)
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"confirmation", _sender_seat(), [])


## Client -> Host: send player name
@rpc("any_peer", "call_remote", "reliable")
func _rpc_send_player_name(pname: String) -> void:
	RpcLogger.log_receive("send_player_name", pname.length())
	if not net.is_host() or not _session.turn_manager:
		return
	var sender_player_id := _sender_seat()
	if sender_player_id >= 0 and sender_player_id < 2:
		var names := _session.turn_manager.game_state.player_names
		names[sender_player_id] = ChatFilter.sanitize_name(pname, names[sender_player_id])
		host_board.player_names_changed()
		# Re-broadcast so clients get the updated names
		broadcast_state()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_hand_discard_requested(discard_count: int, source_id: String = "") -> void:
	RpcLogger.log_receive("hand_discard_requested", 4)
	if not _from_authority(&"_rpc_hand_discard_requested"):
		return
	prompts.receive(&"hand_discard", [discard_count, source_id])


## Client -> Host: hand discard resolved (player chose cards)
@rpc("any_peer", "call_remote", "reliable")
func _rpc_hand_discard_resolved(indices_json: String) -> void:
	RpcLogger.log_receive("hand_discard_resolved", indices_json.length())
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"hand_discard", _sender_seat(), [indices_json])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_zone_target_requested(target_player_id: int, zones_json: String, prompt: String, allow_skip: bool, card_id: String = "", source_id: String = "") -> void:
	RpcLogger.log_receive("zone_target_requested", 4 + zones_json.length() + prompt.length() + 1)
	if not _from_authority(&"_rpc_zone_target_requested"):
		return
	prompts.receive(&"zone_target", [target_player_id, zones_json, prompt, allow_skip, card_id, source_id])


## Client -> Host: zone target resolved (player chose a zone)
@rpc("any_peer", "call_remote", "reliable")
func _rpc_zone_target_resolved(zone_index: int) -> void:
	RpcLogger.log_receive("zone_target_resolved", 4)
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"zone_target", _sender_seat(), [zone_index])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_zones_target_requested(target_player_id: int, zones_json: String, count: int, up_to: bool, prompt: String, source_id: String = "", constraints_json: String = "") -> void:
	RpcLogger.log_receive("zones_target_requested", 4 + zones_json.length() + prompt.length() + 2)
	if not _from_authority(&"_rpc_zones_target_requested"):
		return
	prompts.receive(&"zones_target", [target_player_id, zones_json, count, up_to, prompt, source_id, constraints_json])


## Client -> Host: multi-zone target resolved (player chose zones + confirmed)
@rpc("any_peer", "call_remote", "reliable")
func _rpc_zones_target_resolved(zones_json: String) -> void:
	RpcLogger.log_receive("zones_target_resolved", zones_json.length())
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"zones_target", _sender_seat(), [zones_json])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_strategy_target_requested(target_player_id: int, indices_json: String, prompt: String, source_id: String = "") -> void:
	RpcLogger.log_receive("strategy_target_requested", 4 + indices_json.length() + prompt.length())
	if not _from_authority(&"_rpc_strategy_target_requested"):
		return
	prompts.receive(&"strategy_target", [target_player_id, indices_json, prompt, source_id])


## Client -> Host: strategy target resolved (player chose a strategy zone)
@rpc("any_peer", "call_remote", "reliable")
func _rpc_strategy_target_resolved(strategy_index: int) -> void:
	RpcLogger.log_receive("strategy_target_resolved", 4)
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"strategy_target", _sender_seat(), [strategy_index])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_choice_requested(options_json: String, prompt: String, card_ids_json: String = "[]", source_refs_json: String = "[]", named_ids_json: String = "[]") -> void:
	RpcLogger.log_receive("choice_requested", options_json.length() + prompt.length())
	if not _from_authority(&"_rpc_choice_requested"):
		return
	prompts.receive(&"choice", [options_json, prompt, card_ids_json, source_refs_json, named_ids_json])


## Client -> Host: choice resolved (player chose an option)
@rpc("any_peer", "call_remote", "reliable")
func _rpc_choice_resolved(index: int) -> void:
	RpcLogger.log_receive("choice_resolved", 4)
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"choice", _sender_seat(), [index])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_monster_rankup_requested(monsters_json: String, indices_json: String, prompt: String) -> void:
	RpcLogger.log_receive("monster_rankup_requested", monsters_json.length() + indices_json.length() + prompt.length())
	if not _from_authority(&"_rpc_monster_rankup_requested"):
		return
	prompts.receive(&"monster_rankup", [monsters_json, indices_json, prompt])


## Client -> Host: resolve monster rank-up selection
@rpc("any_peer", "call_remote", "reliable")
func _rpc_monster_rankup_resolved(index: int) -> void:
	RpcLogger.log_receive("monster_rankup_resolved", 4)
	if not net.is_host() or not _session.turn_manager:
		return
	prompts.answer(&"monster_rankup", _sender_seat(), [index])


## Client -> Server (dedicated only): claim the win after the opponent's
## reconnect grace period expired. Validated against the room's seat state;
## the legacy host-client path keeps its local claim-win flow instead.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_claim_win() -> void:
	RpcLogger.log_receive("claim_win", 0)
	if not net.is_host() or not _session.turn_manager or _session.turn_manager.is_game_over:
		return
	var winner_id := _sender_seat()
	if winner_id < 0 or not host_board.can_claim_win(winner_id):
		return # Only a dedicated server's HostBoard allows it
	_session.turn_manager.claim_win(winner_id)


## Server -> Client (dedicated only): display-only copy of a cards-revealed
## overlay the server auto-resolved (e.g. milled cards). Fire-and-forget —
## dismissing it resolves nothing.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_cards_revealed_shown(cards_json: String, title: String) -> void:
	RpcLogger.log_receive("cards_revealed_shown", cards_json.length() + title.length())
	if not _from_authority(&"_rpc_cards_revealed_shown"):
		return
	var cards := _json_cards(cards_json)
	if not cards.is_empty():
		client_board.show_cards_revealed(cards, title)


## Host -> Client: a pending play was cancelled (cost declined / invasion
## aborted) — the acting client restores its dragged card to the hand.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_play_cancelled(player_id: int) -> void:
	RpcLogger.log_receive("play_cancelled", 4)
	if not _from_authority(&"_rpc_play_cancelled"):
		return
	client_board.play_cancelled(player_id)


# --- Effect highlights ---

@rpc("any_peer", "call_remote", "reliable")
func _rpc_effect_zone_highlighted(pid: int, zone_index: int) -> void:
	RpcLogger.log_receive("effect_zone_highlighted", 8)
	if not _from_authority(&"_rpc_effect_zone_highlighted"):
		return
	client_board.set_zone_highlight(pid, zone_index, true)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_effect_zone_unhighlighted(pid: int, zone_index: int) -> void:
	RpcLogger.log_receive("effect_zone_unhighlighted", 8)
	if not _from_authority(&"_rpc_effect_zone_unhighlighted"):
		return
	client_board.set_zone_highlight(pid, zone_index, false)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_effect_card_highlighted(pid: int, card_id: String) -> void:
	RpcLogger.log_receive("effect_card_highlighted", 4 + card_id.length())
	if not _from_authority(&"_rpc_effect_card_highlighted"):
		return
	client_board.set_card_highlight(pid, card_id, true)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_effect_card_unhighlighted(pid: int, card_id: String) -> void:
	RpcLogger.log_receive("effect_card_unhighlighted", 4 + card_id.length())
	if not _from_authority(&"_rpc_effect_card_unhighlighted"):
		return
	client_board.set_card_highlight(pid, card_id, false)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_effect_stack_changed(stack_json: String) -> void:
	RpcLogger.log_receive("effect_stack_changed", stack_json.length())
	if not _from_authority(&"_rpc_effect_stack_changed"):
		return
	var rows: Array[Dictionary] = []
	var parsed: Variant = JSON.parse_string(stack_json)
	if parsed is Array:
		for v in parsed:
			var row: Dictionary = v if v is Dictionary else {}
			if row.is_empty():
				continue
			row["player_id"] = int(row.get("player_id", -1))
			if row.get("location") is Dictionary:
				row["location"] = _int_location(row["location"])
			rows.append(row)
	client_board.show_effect_stack(rows)


# --- Game end / replay ---

@rpc("any_peer", "call_remote", "reliable")
func _rpc_receive_game_ended(winner_id: int, reason_key: String) -> void:
	RpcLogger.log_receive("receive_game_ended", 4 + reason_key.length())
	if not _from_authority(&"_rpc_receive_game_ended"):
		return
	client_board.game_ended(winner_id, reason_key)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_receive_replay(compressed: PackedByteArray) -> void:
	RpcLogger.log_receive("receive_replay", compressed.size())
	if not _from_authority(&"_rpc_receive_replay"):
		return
	client_board.replay_received(compressed)


## Host -> Client: every replay the host held has gone out (ordered after
## them), so the client may leave.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_replays_sent() -> void:
	RpcLogger.log_receive("replays_sent", 0)
	if not _from_authority(&"_rpc_replays_sent"):
		return
	client_board.replays_sent()


## Client -> Host: the client has one more of the replays (one for each
## _rpc_receive_replay): the host sends the next, and after the last it may
## close the connection.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_replay_saved() -> void:
	RpcLogger.log_receive("replay_saved", 0)
	if not net.is_host():
		return
	var seat := _sender_seat()
	if seat >= 0:
		host_board.replay_saved(seat)
