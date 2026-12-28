extends GdUnitTestSuite

## MatchHost runs the host's match flow (ADR 0014,
## hunterdurbin/godzilla-sim-issue-tracker#275): it builds the match, flips
## for the first player, broadcasts and announces each change, and routes
## every seat-addressed event by the seat's kind: REMOTE through
## MultiplayerSync, LOCAL to the board's LocalSeats adapter, BOT and SCRIPTED
## to nobody. Driven here through its interface, with a recording sync and a
## recording adapter in place of the network and the board.


const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const LOCAL := TableView.SeatKind.LOCAL
const REMOTE := TableView.SeatKind.REMOTE
const BOT := TableView.SeatKind.BOT
const SCRIPTED := TableView.SeatKind.SCRIPTED


## Records what would go on the wire instead of sending it. Seat -1 = every
## peer.
class RecordingSync extends MultiplayerSync:
	var sent: Array = []
	var broadcasts: int = 0
	var flushes: int = 0
	var rematch_resets: int = 0

	func send_to_seat(seat: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append([seat, String(rpc_method.get_method())] + args)

	func send_to_peers(rpc_method: Callable, args: Array = []) -> void:
		sent.append([-1, String(rpc_method.get_method())] + args)

	## To the peer's seat, as the seat map has it.
	func send_to_peer(peer_id: int, rpc_method: Callable, args: Array = []) -> void:
		sent.append([int(net.peer_player_map[peer_id]), String(rpc_method.get_method())] + args)

	func broadcast_state() -> void:
		broadcasts += 1

	func flush_broadcast() -> void:
		flushes += 1

	func reset_for_rematch() -> void:
		rematch_resets += 1
		super()

	## The RPC method names sent, in order.
	func methods() -> Array:
		return sent.map(func(row: Array) -> String: return row[1])


## The board's local-seat UI, recorded.
class RecordingSeats extends LocalSeats:
	var calls: Array = []

	func offer_first_player_choice(seat: int, chooser: int) -> void:
		calls.append(["first_player", seat, chooser])

	func prompt_action(seat: int, valid_actions: Array) -> void:
		calls.append(["action", seat, valid_actions])

	func request_confirmation(seat: int, prompt: String, setting: String) -> void:
		calls.append(["confirmation", seat, prompt, setting])

	func restore_cancelled_play(seat: int) -> void:
		calls.append(["play_cancelled", seat])


var _tree: SessionTree
var _session: GameSession
var _sync: RecordingSync
var _seats: RecordingSeats
var _host: MatchHost
var _logs: Array[Dictionary] = []
var _decided: Array[int] = []
var _changes: int = 0
var _resumed: int = 0
## NetworkManager.bot_seed before the test (a bot start's BotMatchSetup sets
## it).
var _bot_seed_before: int = -1
## The seats the board's claim-win check allows.
var _claimable: Array[int] = []


func before_test() -> void:
	_sync = RecordingSync.new()
	_tree = SessionTree.new(self, false, null, _sync)
	_session = _tree.session
	_seats = RecordingSeats.new()
	_claimable = []
	_host = _session.host_match(_seats, func(seat: int) -> bool: return _claimable.has(seat))
	_logs = []
	_decided = []
	_changes = 0
	_resumed = 0
	_bot_seed_before = NetworkManager.bot_seed
	_host.log_message.connect(func(token: Dictionary) -> void: _logs.append(token))
	_host.first_player_decided.connect(func(seat: int) -> void: _decided.append(seat))
	_host.match_changed.connect(func() -> void: _changes += 1)
	_host.match_resumed.connect(func() -> void: _resumed += 1)


func after_test() -> void:
	_session.discard_match()
	NetworkManager.bot_seed = _bot_seed_before
	_tree.board.free()


## Seat 0 and 1 filled as `kinds`, watched from `viewer`.
func _bind(kinds: Array, viewer: int = -1) -> void:
	var fills: Array[TableView.Fill] = []
	for k: TableView.SeatKind in kinds:
		fills.append(TableView.Fill.new(k))
	_session.table.bind(fills, viewer)


## Start a match at a table filled as `kinds`; returns the coin flip's chooser.
func _start(kinds: Array = [REMOTE, REMOTE], viewer: int = -1) -> int:
	_bind(kinds, viewer)
	_host.start(SessionConfig.new())
	for token in _logs:
		if token.get("type") == "coin_flip_won":
			return int(token["player_id"])
	return -1


## The log tokens of `type` the flow emitted.
func _logged(type: String) -> Array[Dictionary]:
	return _logs.filter(func(t: Dictionary) -> bool: return t.get("type") == type)


## The first-player offers the board's adapter received.
func _offers() -> Array:
	return _seats.calls.filter(func(call_row: Array) -> bool: return call_row[0] == "first_player")


func _sent_to(seat: int, method: String) -> Array:
	return _sync.sent.filter(func(row: Array) -> bool: return row[0] == seat and row[1] == method)


# --- Start and the coin flip ---

func test_start_builds_the_match_and_flips_for_the_first_player() -> void:
	var chooser := _start()

	assert_object(_session.turn_manager).is_not_null()
	assert_int(chooser).is_between(0, 1)
	assert_array(_sent_to(chooser, "_rpc_first_player_choice_requested")).has_size(1)
	assert_array(_sent_to(1 - chooser, "_rpc_first_player_waiting")).has_size(1)
	# Fresh state reaches the clients before the prompt does.
	assert_int(_sync.flushes).is_greater(0)
	assert_array(_decided).is_empty()


func test_the_choosers_answer_starts_the_match() -> void:
	var chooser := _start()
	var tm := _session.turn_manager

	_host.first_player_chosen(chooser, 1)

	assert_array(_decided).is_equal([1])
	assert_int(_session.first_player_id).is_equal(1)
	assert_array(_sent_to(-1, "_rpc_cleanup_first_player")).has_size(1)
	assert_bool(_logs.any(func(t: Dictionary) -> bool: return t.get("type") == "first_player_chose" and t.get("player_id") == 1)).is_true()
	assert_int(tm.game_state.current_player_id).is_equal(1)
	assert_int(tm.game_state.turn_number).is_greater(0)


func test_another_seat_cannot_choose() -> void:
	var chooser := _start()

	_host.first_player_chosen(1 - chooser, 0)

	assert_array(_decided).is_empty()
	assert_array(_sent_to(-1, "_rpc_cleanup_first_player")).is_empty()


func test_only_seat_zero_or_one_can_go_first() -> void:
	var chooser := _start()

	_host.first_player_chosen(chooser, 5)

	assert_array(_decided).is_empty()


func test_the_choice_is_answered_once() -> void:
	var chooser := _start()
	_host.first_player_chosen(chooser, 0)

	_host.first_player_chosen(chooser, 1)

	assert_array(_decided).is_equal([0])


func test_a_local_seat_is_offered_the_choice_on_the_board() -> void:
	var chooser := _start([LOCAL, REMOTE], 0)

	assert_array(_seats.calls).is_equal([["first_player", 0, chooser]])
	var remote_method := "_rpc_first_player_choice_requested" if chooser == 1 else "_rpc_first_player_waiting"
	assert_array(_sent_to(1, remote_method)).has_size(1)


# --- A match that ends before the first player is chosen ---
# (hunterdurbin/godzilla-sim-issue-tracker#378)

func test_a_match_that_ends_during_the_choice_closes_it() -> void:
	var chooser := _start()

	_host.concede(1)
	assert_int(_host.chooser()).is_equal(-1)
	_host.first_player_chosen(chooser, 0)

	assert_array(_decided).is_empty()
	assert_array(_logged("first_player_chose")).is_empty()
	assert_int(_session.turn_manager.game_state.turn_number).is_equal(0)


## Both stats reports ask it: they name the starting player.
func test_a_match_has_a_first_player_once_one_is_chosen() -> void:
	_start()
	_host.concede(1)
	assert_bool(_host.has_first_player()).is_false()

	_host.restart(SessionConfig.new())
	assert_bool(_host.has_first_player()).is_false()
	_host.first_player_chosen(_host.chooser(), 1)
	assert_bool(_host.has_first_player()).is_true()


func test_a_claimed_win_during_the_choice_closes_it() -> void:
	var chooser := _start()

	_host.claim_win(0)
	_host.first_player_chosen(chooser, 0)

	assert_array(_decided).is_empty()


## A rematch agreed as a player left: its concession can land between the
## build and the start.
func test_a_match_that_ended_before_it_began_does_not_begin() -> void:
	_start()
	_host.concede(0)
	_host.prepare_restart(SessionConfig.new())
	_host.concede(1)
	_sync.sent.clear()
	_logs.clear()

	_host.begin()

	assert_int(_host.chooser()).is_equal(-1)
	assert_array(_logs).is_empty()
	assert_array(_sync.sent).is_empty()


func test_the_match_after_one_that_ended_during_the_choice_begins() -> void:
	_start()
	_host.concede(0)
	_logs.clear()

	_host.restart(SessionConfig.new())

	assert_int(_host.chooser()).is_between(0, 1)
	assert_array(_logged("coin_flip_won")).has_size(1)


# --- Seat routing ---

## Seat 1 filled as `seat_kind` (seat 0 the viewer's), seat 1's turn.
func _route_at(seat_kind: TableView.SeatKind) -> void:
	_bind([LOCAL, seat_kind], 0)
	_sync.sent.clear()
	_seats.calls.clear()
	_session.turn_manager.game_state.current_player_id = 1


func test_the_action_context_goes_to_the_turn_seat_by_kind() -> void:
	_start([LOCAL, REMOTE], 0)
	var actions: Array = [CardEnums.ActionType.PASS]

	_route_at(REMOTE)
	_session.turn_manager.awaiting_player_action.emit(actions)
	var rows := _sent_to(1, "_rpc_receive_action_context")
	assert_array(rows).has_size(1)
	assert_str(rows[0][2]).is_equal(JSON.stringify(actions))
	assert_str(String(_sync.prompts.kind())).is_equal("action_context")
	assert_int(_sync.prompts.seat()).is_equal(1)
	assert_array(_seats.calls).is_empty()

	_route_at(LOCAL)
	_session.turn_manager.awaiting_player_action.emit(actions)
	assert_array(_seats.calls).is_equal([["action", 1, actions]])
	assert_array(_sync.sent).is_empty()

	for automated: TableView.SeatKind in [BOT, SCRIPTED]:
		_route_at(automated)
		_session.turn_manager.awaiting_player_action.emit(actions)
		assert_array(_seats.calls).is_empty()
		assert_array(_sync.sent).is_empty()


func test_a_resync_re_offers_the_action_context() -> void:
	_start([LOCAL, REMOTE], 0)
	_host.first_player_chosen(_host.chooser(), 1)
	_route_at(REMOTE)
	_session.turn_manager.flow_state = TurnManager.FlowState.AWAITING_ACTION
	_sync.sent.clear()

	_host.resume_action_prompt([CardEnums.ActionType.PASS])

	assert_array(_sent_to(1, "_rpc_receive_action_context")).has_size(1)


func test_the_step_confirmation_goes_to_the_turn_seat_by_kind() -> void:
	_start([LOCAL, REMOTE], 0)
	var pin: SignalPlayerInput = _session.turn_manager.player_input

	_route_at(REMOTE)
	pin.confirmation_requested.emit(_session.match.current_seat(), "STR_DRAW", "auto_draw")
	assert_array(_sent_to(1, "_rpc_confirmation_requested")).is_equal([[1, "_rpc_confirmation_requested", "STR_DRAW", "auto_draw"]])
	assert_str(String(_sync.prompts.kind())).is_equal("confirmation")
	assert_array(_seats.calls).is_empty()

	_route_at(LOCAL)
	pin.confirmation_requested.emit(_session.match.current_seat(), "STR_DRAW", "auto_draw")
	assert_array(_seats.calls).is_equal([["confirmation", 1, "STR_DRAW", "auto_draw"]])
	assert_array(_sync.sent).is_empty()

	for automated: TableView.SeatKind in [BOT, SCRIPTED]:
		_route_at(automated)
		pin.confirmation_requested.emit(_session.match.current_seat(), "STR_DRAW", "auto_draw")
		assert_array(_seats.calls).is_empty()
		assert_array(_sync.sent).is_empty()


## The acting player's dragged card lives on their screen: a remote seat's
## goes back on its client (the dedicated server never sent this before
## hunterdurbin/godzilla-sim-issue-tracker#275).
func test_a_cancelled_play_is_restored_on_the_acting_seats_screen() -> void:
	_start([LOCAL, REMOTE], 0)

	_route_at(REMOTE)
	_session.turn_manager.events.play_cancelled.emit(1)
	assert_array(_sync.sent).is_equal([[1, "_rpc_play_cancelled", 1]])
	assert_array(_seats.calls).is_empty()

	_route_at(LOCAL)
	_session.turn_manager.events.play_cancelled.emit(1)
	assert_array(_seats.calls).is_equal([["play_cancelled", 1]])
	assert_array(_sync.sent).is_empty()

	for automated: TableView.SeatKind in [BOT, SCRIPTED]:
		_route_at(automated)
		_session.turn_manager.events.play_cancelled.emit(1)
		assert_array(_seats.calls).is_empty()
		assert_array(_sync.sent).is_empty()


# --- One change source ---

func test_each_change_broadcasts_and_announces_once() -> void:
	_start()
	var tm := _session.turn_manager
	var broadcasts_before := _sync.broadcasts

	tm.phase_started.emit(CardEnums.GamePhase.MAIN)
	tm.sub_phase_changed.emit(1)
	tm.game_state.players[1].hand_changed.emit()
	tm.game_state.players[0].rage_changed.emit(2)

	assert_int(_changes).is_equal(4)
	assert_int(_sync.broadcasts - broadcasts_before).is_equal(4)


## Every change a board redraws for comes through match_changed, once, with
## its broadcast queued: both phase edges, the sub-phase, and each of a
## player's seven areas (GameBoard's one redraw handler,
## hunterdurbin/godzilla-sim-issue-tracker#275 PR 4).
func test_every_phase_and_area_change_is_one_match_change() -> void:
	_start()
	var tm := _session.turn_manager
	var player := tm.game_state.players[0]
	var broadcasts_before := _sync.broadcasts
	_changes = 0

	tm.phase_started.emit(CardEnums.GamePhase.MAIN)
	tm.phase_ended.emit(CardEnums.GamePhase.MAIN)
	tm.sub_phase_changed.emit(1)
	player.hand_changed.emit()
	player.zones_changed.emit()
	player.rage_changed.emit(3)
	player.monster_changed.emit()
	player.discard_changed.emit()
	player.deck_changed.emit()
	player.strategy_zones_changed.emit()

	assert_int(_changes).is_equal(10)
	assert_int(_sync.broadcasts - broadcasts_before).is_equal(10)


## An engine event that moves cards (here the Play action's
## battle_card_played) is no change of its own: the mutator behind it already
## announced the zone it filled, and the board redraws on that
## match_changed, not on the GameEvent (ADR 0014, PR 4).
func test_a_card_move_is_announced_by_its_area_not_its_event() -> void:
	_start()
	var tm := _session.turn_manager
	var card: Dictionary = tm.game_state.players[0].hand[0]
	_changes = 0

	tm.events.battle_card_played.emit(0, card, 0)
	tm.events.monster_advanced.emit(0, 1, 2)
	assert_int(_changes).is_equal(0)

	tm.game_state.players[0].push_zone_card(0, card)
	assert_int(_changes).is_equal(1)


## The replay snapshots a frame in which a player's area changed, not a mere
## phase change: GameSession feeds the recorder the areas' own signals
## (GameBoard did, before match_changed replaced its handlers).
func test_the_replay_snapshots_area_changes_only() -> void:
	_bind([LOCAL, LOCAL], 0)
	_host.prepare(SessionConfig.new())
	var tm := _session.turn_manager
	var recorder := _session.replay_recorder

	tm.phase_started.emit(CardEnums.GamePhase.MAIN)
	tm.sub_phase_changed.emit(1)
	assert_bool(recorder._snapshot_pending).is_false()

	tm.game_state.players[1].discard_changed.emit()
	assert_bool(recorder._snapshot_pending).is_true()


func test_a_turn_start_opens_the_seats_clock() -> void:
	_start()

	assert_int(_session.match_clock.turn_start_ms).is_equal(0)

	_session.turn_manager.turn_started.emit(1)

	assert_int(_session.match_clock.turn_start_ms).is_greater(0)


# --- Concede and claim-win ---

func test_a_seat_concedes() -> void:
	_start()
	var ended: Array = []
	_session.turn_manager.game_ended.connect(func(winner: int, _reason: String) -> void: ended.append(winner))

	_host.concede(1)
	_host.concede(0)

	assert_array(ended).is_equal([0])


func test_claim_win_asks_the_boards_check_while_the_match_is_live() -> void:
	_start()
	assert_bool(_host.can_claim_win(0)).is_false()

	_claimable = [0]
	assert_bool(_host.can_claim_win(0)).is_true()
	assert_bool(_host.can_claim_win(1)).is_false()

	_host.concede(1)
	assert_bool(_host.can_claim_win(0)).is_false()


## A claimed win ends the match in the engine, with the disconnect reason,
## so the game-over path runs as for any other end.
func test_a_claimed_win_ends_the_match_in_the_engine() -> void:
	_start([LOCAL, REMOTE], 0)
	var ended: Array = []
	_session.turn_manager.game_ended.connect(func(winner: int, reason: String) -> void: ended.append([winner, reason]))

	_host.claim_win(0)

	assert_bool(_session.turn_manager.is_game_over).is_true()
	assert_array(ended).is_equal([[0, TurnManager.REASON_OPPONENT_DISCONNECTED]])


func test_a_claim_after_the_match_is_over_does_nothing() -> void:
	_start([LOCAL, REMOTE], 0)
	_host.concede(1)
	var ended: Array = []
	_session.turn_manager.game_ended.connect(func(winner: int, reason: String) -> void: ended.append([winner, reason]))

	_host.claim_win(0)

	assert_array(ended).is_empty()


## After a claimed win the rematch is negotiated as after any other end
## (the opponent is back): both players ask, then it is agreed.
func test_a_rematch_is_negotiated_after_a_claimed_win() -> void:
	var agreed: Array[int] = [0]
	var asked: Array = []
	_host.rematch_agreed.connect(func() -> void: agreed[0] += 1)
	_host.rematch_asked.connect(func(seat: int, deck_changed: bool) -> void: asked.append([seat, deck_changed]))
	_start([LOCAL, REMOTE], 0)
	_host.claim_win(0)

	_host.rematch_requested(1)
	assert_int(agreed[0]).is_equal(0)
	_host.rematch_requested(0)

	assert_array(asked).is_equal([[1, false], [0, false]])
	assert_int(agreed[0]).is_equal(1)


## A request mid-match is not counted, so nothing is announced.
func test_a_mid_match_request_is_not_announced() -> void:
	var asked: Array = []
	_host.rematch_asked.connect(func(seat: int, deck_changed: bool) -> void: asked.append([seat, deck_changed]))
	_start([LOCAL, REMOTE], 0)

	_host.rematch_requested(1)

	assert_array(asked).is_empty()


## A decline resets the negotiation and is announced with its seat, so the
## board's end panel can show it (hunterdurbin/godzilla-sim-issue-tracker#275
## PR 4): the request before it no longer counts.
func test_a_decline_is_announced_and_resets_the_negotiation() -> void:
	var agreed: Array[int] = [0]
	var declined: Array[int] = []
	_host.rematch_agreed.connect(func() -> void: agreed[0] += 1)
	_host.rematch_declined_by.connect(func(seat: int) -> void: declined.append(seat))
	_start([LOCAL, REMOTE], 0)
	_host.concede(1)
	_host.rematch_requested(0)

	_host.rematch_declined(1)
	_host.rematch_requested(1)

	assert_array(declined).is_equal([1])
	assert_int(agreed[0]).is_equal(0)


## The decline is announced as the port delivered it, mid-match too: the end
## panel decides whether it shows (EndGameController._rematch_open).
func test_a_mid_match_decline_is_announced() -> void:
	var declined: Array[int] = []
	_host.rematch_declined_by.connect(func(seat: int) -> void: declined.append(seat))
	_start([LOCAL, REMOTE], 0)

	_host.rematch_declined(1)

	assert_array(declined).is_equal([1])


# --- Teardown ---

func test_discarding_the_match_ends_the_first_player_wait() -> void:
	var chooser := _start()
	var tm := _session.turn_manager

	_session.discard_match()
	_host.first_player_chosen(chooser, 0)

	assert_bool(tm.is_game_over).is_true()
	assert_object(_session.turn_manager).is_null()
	assert_array(_decided).is_empty()
	assert_array(_sent_to(-1, "_rpc_cleanup_first_player")).is_empty()


func test_a_discarded_match_routes_nothing() -> void:
	_start([LOCAL, REMOTE], 0)
	var tm := _session.turn_manager
	_session.discard_match()
	_sync.sent.clear()

	_host.resume_action_prompt([CardEnums.ActionType.PASS])
	_host.concede(0)

	assert_array(_sync.sent).is_empty()
	assert_bool(tm.is_game_over).is_true()


# --- Restart (the dedicated server's rematch) ---

func test_restart_tells_the_clients_and_flips_again_on_a_fresh_match() -> void:
	var chooser := _start()
	_host.first_player_chosen(chooser, 0)
	var old_tm := _session.turn_manager
	_session.match_clock.turn_started(0, 1000)
	_sync.prompts.open(&"confirmation", 0, {&"prompt": "STR_DRAW", &"setting": "auto_draw"})
	_sync.sent.clear()
	_logs.clear()

	_host.restart(SessionConfig.new())

	assert_object(old_tm.action_handler).is_null() # torn down (#281)
	assert_object(_session.turn_manager).is_not_same(old_tm)
	assert_int(_session.first_player_id).is_equal(0)
	assert_bool(_sync.prompts.is_open()).is_false()
	assert_str(_sync.methods()[0]).is_equal("_rpc_execute_rematch")
	assert_bool(_logs.any(func(t: Dictionary) -> bool: return t.get("type") == "coin_flip_won")).is_true()
	assert_array(_decided).is_equal([0])


## The restart resets the session once: GameSession.reset_match clears the
## match facts and emits match_reset, on which MultiplayerSync resets its
## streams (no second, hand-made reset beside it), before the old match is
## torn down and the next one is built.
func test_restart_resets_the_session_once_before_the_next_match() -> void:
	var chooser := _start()
	_host.first_player_chosen(chooser, 0)
	var old_tm := _session.turn_manager
	var resets: Array[bool] = []
	_session.match_reset.connect(func() -> void: resets.append(old_tm.action_handler != null))
	_sync.rematch_resets = 0

	_host.restart(SessionConfig.new())

	assert_array(resets).is_equal([true]) # once, while the old match still stood
	assert_int(_sync.rematch_resets).is_equal(1)


## prepare_restart builds the next match like prepare(): the clients are
## told, nothing is decided until begin().
func test_prepare_restart_builds_the_next_match_and_waits_for_begin() -> void:
	var chooser := _start()
	_host.first_player_chosen(chooser, 0)
	var old_tm := _session.turn_manager
	_sync.sent.clear()
	_logs.clear()
	_decided.clear()

	_host.prepare_restart(SessionConfig.new())

	assert_object(_session.turn_manager).is_not_same(old_tm)
	assert_array(_sync.methods()).is_equal(["_rpc_execute_rematch"])
	assert_array(_logged("coin_flip_won")).is_empty()

	_host.begin()

	assert_array(_logged("coin_flip_won")).has_size(1)


## A rematch request made before the restart doesn't count toward the next
## match's negotiation.
func test_a_restart_forgets_the_negotiation() -> void:
	var agreed: Array[int] = [0]
	_host.rematch_agreed.connect(func() -> void: agreed[0] += 1)
	_start([LOCAL, REMOTE], 0)
	_session.turn_manager.concede(1)
	_host.rematch_requested(1)

	_host.restart(SessionConfig.new())
	_session.turn_manager.concede(1)
	_host.rematch_requested(0)

	assert_int(agreed[0]).is_equal(0)


# --- Starts by mode (hunterdurbin/godzilla-sim-issue-tracker#275 PR 2) ---

func test_prepare_builds_the_match_and_begin_decides_the_first_player() -> void:
	_bind([REMOTE, REMOTE])

	_host.prepare(SessionConfig.new())

	assert_object(_session.turn_manager).is_not_null()
	assert_array(_logged("coin_flip_won")).is_empty()
	assert_array(_sync.sent).is_empty()

	_host.begin()

	assert_array(_logged("coin_flip_won")).has_size(1)


## A bot game: no coin flip, the human at this screen chooses.
func test_a_bot_games_human_chooses_who_goes_first() -> void:
	_start([LOCAL, BOT], 0)

	assert_array(_offers()).is_equal([["first_player", 0, 0]])
	assert_array(_logged("coin_flip_won")).is_empty()
	assert_array(_decided).is_empty()

	_host.first_player_chosen(0, 0)

	assert_array(_decided).is_equal([0])
	assert_int(_session.turn_manager.game_state.current_player_id).is_equal(0)
	# Nobody else waits: no cleanup RPC, no "chose to go first" line.
	assert_array(_sync.methods()).not_contains(["_rpc_cleanup_first_player"])
	assert_array(_logged("first_player_chose")).is_empty()


func test_hotseat_starts_seat_zero_without_a_choice() -> void:
	_start([LOCAL, LOCAL], 0)

	assert_array(_decided).is_equal([0])
	assert_array(_offers()).is_empty()
	assert_array(_logged("coin_flip_won")).is_empty()
	assert_int(_session.turn_manager.game_state.current_player_id).is_equal(0)


## All Together: the first player is the one MatchFactory drew (AT-4.2.1;
## hunterdurbin/godzilla-sim-issue-tracker#269), not a choice.
func test_all_together_starts_with_the_drawn_first_player() -> void:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 3
	_bind([LOCAL, LOCAL, LOCAL], 0)

	_host.start(cfg)

	var drawn := _session.turn_manager.first_player_id
	assert_array(_decided).is_equal([drawn])
	assert_int(_session.first_player_id).is_equal(drawn)
	assert_array(_offers()).is_empty()
	assert_array(_logged("coin_flip_won")).is_empty()


## The draw is logged once at match start, naming the drawn seat
## (hunterdurbin/godzilla-sim-issue-tracker#330); no chooser lines.
func test_all_together_logs_who_was_drawn_to_go_first() -> void:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 3
	_bind([LOCAL, LOCAL, LOCAL], 0)

	_host.start(cfg)

	var logged := _logged("first_player_drawn")
	assert_array(logged).has_size(1)
	assert_int(int(logged[0].get("player_id"))).is_equal(_session.turn_manager.first_player_id)
	assert_array(_logged("first_player_chose")).is_empty()


## Head-to-head never logs the draw.
func test_head_to_head_does_not_log_a_drawn_first_player() -> void:
	_start([LOCAL, LOCAL], 0)

	assert_array(_logged("first_player_drawn")).is_empty()


## A saved All Together match resumes at its saved boundary: the draw was
## logged when it first started, so nothing is logged again.
func test_a_resumed_all_together_save_does_not_log_the_draw_again() -> void:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 3
	_bind([LOCAL, LOCAL, LOCAL], 0)
	_host.start(cfg)
	var save := GameSerializer.serialize_game_state(_session.turn_manager.game_state, 1, "solo", "", ["", "", ""] as Array[String])
	_session.discard_match()
	_session.reset_match_facts()
	_logs.clear()

	_host.start(cfg, save)

	assert_int(_resumed).is_equal(1)
	assert_array(_logged("first_player_drawn")).is_empty()


## A rematch draws again and logs the new draw once more.
func test_an_all_together_rematch_logs_the_new_draw() -> void:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 3
	_bind([LOCAL, LOCAL, LOCAL], 0)
	_host.start(cfg)
	_session.turn_manager.concede(0)

	_host.restart(cfg)

	assert_array(_logged("first_player_drawn")).has_size(2)


## An All Together rematch seats the same table again and starts its newly
## drawn first player; the screen's table view is refreshed for it.
func test_an_all_together_restart_seats_the_table_again() -> void:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 3
	_bind([LOCAL, LOCAL, LOCAL], 0)
	_host.start(cfg)
	_session.turn_manager.concede(0)
	_decided.clear()

	_host.restart(cfg)

	assert_int(_session.turn_manager.game_state.seat_count()).is_equal(3)
	assert_int(_session.table.seat_count()).is_equal(3)
	assert_array(_decided).is_equal([_session.turn_manager.first_player_id])
	assert_array(_offers()).is_empty()


## A local All Together table (hunterdurbin/godzilla-sim-issue-tracker#234):
## every BOT seat gets its own bot, at its seat's difficulty, named in seat
## order; the human's seat is not automated.
func test_each_all_together_bot_seat_gets_its_own_bot() -> void:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 4
	cfg.bot_difficulties = [LocalTableSetup.NO_BOT, BotConfig.Difficulty.EASY,
			BotConfig.Difficulty.HARD, BotConfig.Difficulty.NORMAL] as Array[int]
	_bind([LOCAL, BOT, BOT, BOT], 0)

	_host.start(cfg)

	var seats: Array[int] = []
	var tunings: Array = []
	for bot in _session.bots:
		seats.append(bot.bot_player_id)
		tunings.append([bot.config.tag_scores, bot.config.enable_synergies])
	assert_array(seats).is_equal([1, 2, 3])
	var expected: Array = []
	for preset: BotConfig in [BotConfig.easy(), BotConfig.hard(), BotConfig.normal()]:
		expected.append([preset.tag_scores, preset.enable_synergies])
	assert_array(tunings).is_equal(expected)
	var names := _session.turn_manager.game_state.player_names
	assert_array(names.slice(1)).is_equal(["Bot 1", "Bot 2", "Bot 3"])
	assert_bool(_session.is_automated_seat(0)).is_false()
	for seat in [1, 2, 3]:
		assert_bool(_session.is_automated_seat(seat)).is_true()


## A restart with no remote seat (solo, hotseat) has no client to tell.
func test_a_local_restart_sends_nothing() -> void:
	_start([LOCAL, LOCAL], 0)
	_sync.sent.clear()

	_host.restart(SessionConfig.new())

	assert_array(_sync.sent).is_empty()
	assert_array(_decided).is_equal([0, 0])


## A save of a hotseat match waiting on seat 0's draw, seat 1 having gone
## first.
func _hotseat_save() -> Dictionary:
	_start([LOCAL, LOCAL], 0)
	var save := GameSerializer.serialize_game_state(_session.turn_manager.game_state, 1, "solo", "", ["", ""] as Array[String])
	_session.discard_match()
	_session.reset_match_facts()
	_logs.clear()
	_decided.clear()
	_seats.calls.clear()
	return save


func test_a_loaded_save_resumes_without_a_choice() -> void:
	var save := _hotseat_save()
	_bind([LOCAL, LOCAL], 0)

	_host.start(SessionConfig.new(), save)

	assert_int(_resumed).is_equal(1)
	assert_array(_decided).is_empty()
	assert_array(_offers()).is_empty()
	assert_int(_session.first_player_id).is_equal(1)
	# The engine moved on from the saved boundary (its turn start opens the clock).
	assert_int(_session.match_clock.turn_start_ms).is_greater(0)


## A lesson boots from its snapshot, but its runner resumes the match once
## it has scripted the seat (LessonRunner.start), and a lesson records no
## replay (hunterdurbin/godzilla-sim-issue-tracker#152 row 14).
func test_a_lesson_is_resumed_by_its_runner_and_records_nothing() -> void:
	var save := _hotseat_save()
	_session.replay_recorder = null
	var cfg := SessionConfig.new()
	cfg.is_lesson = true
	cfg.scripted_seats = [1] as Array[int]
	_bind([LOCAL, SCRIPTED], 0)

	_host.start(cfg, save)

	assert_int(_resumed).is_equal(1)
	assert_int(_session.match_clock.turn_start_ms).is_equal(0)
	assert_object(_session.replay_recorder).is_null()


func test_a_seated_screen_records_a_replay() -> void:
	_start([LOCAL, LOCAL], 0)

	assert_object(_session.replay_recorder).is_not_null()


func test_the_dedicated_server_records_no_replay() -> void:
	_start([REMOTE, REMOTE], -1)

	assert_object(_session.replay_recorder).is_null()


## The seed itself is BotMatchSetup's (test_bot_match_setup.gd); MatchHost
## announces it once per start.
func test_a_bot_seat_gets_its_bot_and_an_announced_seed() -> void:
	_start([LOCAL, BOT], 0)

	assert_int(_session.bots.size()).is_equal(1)
	if _session.bots.size() == 1:
		assert_int(_session.bots[0].bot_player_id).is_equal(1)
	assert_str(_session.turn_manager.game_state.player_names[1]).is_equal("Bot")
	assert_int(NetworkManager.bot_seed).is_greater_equal(0)
	assert_array(_logged("seed")).is_equal([GameLog.seed_announce(NetworkManager.bot_seed)])


## The replay records the flow's lines too, the seed first: the recorder is
## opened before MatchHost announces it
## (hunterdurbin/godzilla-sim-issue-tracker#344). At Head-to-head these lines
## are the only new content of a replay file.
func test_the_replay_records_the_announced_seed() -> void:
	_start([LOCAL, BOT], 0)

	var replay := _session.replay_recorder.finish(-1, "", 0)
	assert_dict(replay.snapshots[0]["log_lines"][0]).is_equal(GameLog.seed_announce(NetworkManager.bot_seed))


## A rematch records its own seed line in its own replay, not the last one's.
func test_a_rematchs_replay_records_its_own_seed() -> void:
	_start([LOCAL, BOT], 0)
	var first := _session.replay_recorder

	_host.restart(SessionConfig.new())

	assert_object(_session.replay_recorder).is_not_same(first)
	var lines: Array = []
	for snap: Dictionary in _session.replay_recorder.finish(-1, "", 0).snapshots:
		lines.append_array(snap["log_lines"])
	var seeds := lines.filter(func(t: Variant) -> bool: return t is Dictionary and t.get("type") == "seed")
	assert_array(seeds).is_equal([GameLog.seed_announce(NetworkManager.bot_seed)])


## An All Together replay records the drawn first player's line, every
## seat's deck and the table's per-seat bot difficulties and format.
func test_an_all_together_replay_records_the_draw_and_every_seat() -> void:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 3
	cfg.format = "unrestricted"
	cfg.bot_difficulties = [LocalTableSetup.NO_BOT, BotConfig.Difficulty.EASY,
			BotConfig.Difficulty.HARD] as Array[int]
	_bind([LOCAL, BOT, BOT], 0)

	_host.start(cfg)

	var replay := _session.replay_recorder.finish(-1, "", _session.first_player_id)
	var lines: Array = []
	for snap: Dictionary in replay.snapshots:
		lines.append_array(snap["log_lines"])
		assert_array(snap["players"]).has_size(3)
		assert_bool(snap.has("counter_opponent_id")).is_true()
	assert_array(lines).contains([GameLog.first_player_drawn(_session.turn_manager.first_player_id)])
	assert_bool(replay.is_all_together()).is_true()
	assert_int(replay.seat_count).is_equal(3)
	assert_str(replay.format).is_equal("unrestricted")
	assert_array(Array(replay.bot_difficulties)).is_equal(Array(cfg.bot_difficulties))
	assert_array(Array(replay.deck_names)).has_size(3)
	assert_array(Array(replay.player_names)).is_equal(Array(_session.turn_manager.game_state.player_names))


func test_no_bot_seat_no_bot() -> void:
	_start([LOCAL, LOCAL], 0)

	assert_array(_session.bots).is_empty()
	assert_array(_logged("seed")).is_empty()


func test_a_restarted_bot_game_announces_its_seed_again() -> void:
	_start([LOCAL, BOT], 0)

	_host.restart(SessionConfig.new())

	var seeds := _logged("seed")
	assert_array(seeds).has_size(2)
	assert_dict(seeds[1]).is_equal(GameLog.seed_announce(NetworkManager.bot_seed))


# --- Wiring order ---

## GameSession.session_started fires before MatchHost binds the new match,
## so a board's per-match wiring connected there (GameBoard's
## _connect_match_signals) runs ahead of MatchHost's broadcast and routing on
## every engine signal: the board's handlers see the change before
## match_changed redraws and the routed prompt arrives.
func test_the_boards_per_match_wiring_runs_before_match_host_binds() -> void:
	var order: Array[String] = []
	var bound_at_start: Array[int] = []
	_session.session_started.connect(func() -> void:
		var tm := _session.turn_manager
		bound_at_start.append(tm.phase_started.get_connections().size())
		tm.phase_started.connect(func(_phase: int) -> void: order.append("board")))
	_host.match_changed.connect(func() -> void: order.append("match_host"))

	_start([LOCAL, LOCAL], 0)
	order.clear()
	_session.turn_manager.phase_started.emit(CardEnums.GamePhase.MAIN)

	assert_array(bound_at_start).is_equal([0])
	assert_array(order).is_equal(["board", "match_host"])


# --- Waiting for the client's board ---
# (hunterdurbin/godzilla-sim-issue-tracker#397)

## A context whose client's board loads until `loading` is false.
class LoadingClient extends NetContext:
	var loading: bool = true

	func awaits_client_board() -> bool:
		return loading


## A LAN host's table whose client's board is still loading.
func _start_with_a_loading_client(loaded_save: Dictionary = {}) -> LoadingClient:
	var net := LoadingClient.new()
	_sync.net = net
	_bind([LOCAL, REMOTE], 0)
	_host.start(SessionConfig.new(), loaded_save)
	return net


func test_the_match_begins_once_the_clients_board_is_ready() -> void:
	_start_with_a_loading_client()
	assert_int(_host.chooser()).is_equal(-1)
	assert_array(_logged("coin_flip_won")).is_empty()
	assert_array(_sync.sent).is_empty()
	assert_array(_seats.calls).is_empty()

	_host.client_ready()
	assert_array(_logged("coin_flip_won")).has_size(1)
	assert_int(_host.chooser()).is_between(0, 1)
	assert_array(_seats.calls).has_size(1)


func test_a_client_that_is_ready_again_does_not_begin_the_match_twice() -> void:
	_start_with_a_loading_client()
	_host.client_ready()
	_host.client_ready()

	assert_array(_logged("coin_flip_won")).has_size(1)


## Ready between the build and the start (GameBoard begins a frame later).
func test_a_client_ready_before_the_begin_does_not_begin_it() -> void:
	_sync.net = LoadingClient.new()
	_bind([LOCAL, REMOTE], 0)
	_host.prepare(SessionConfig.new())
	_host.client_ready()
	assert_array(_logged("coin_flip_won")).is_empty()

	_host.begin()
	assert_array(_logged("coin_flip_won")).has_size(1)


func test_a_match_that_ended_while_the_client_loaded_does_not_begin() -> void:
	_start_with_a_loading_client()
	_host.concede(0)
	_host.client_ready()

	assert_array(_logged("coin_flip_won")).is_empty()
	assert_bool(_sync.is_holding_sends()).is_false()


func test_a_loaded_save_resumes_once_the_clients_board_is_ready() -> void:
	var save := _hotseat_save()
	_start_with_a_loading_client(save)
	assert_int(_resumed).is_equal(0)

	_host.client_ready()
	assert_int(_resumed).is_equal(1)


## Saved at the pause after the client seat's counter phase
## (hunterdurbin/godzilla-sim-issue-tracker#417): the client is asked at it,
## as at every other step.
func test_a_hosted_save_at_a_phases_last_pause_asks_the_clients_seat_there() -> void:
	var save := _hotseat_save()
	save.merge({"current_player_id": 1, "current_phase": CardEnums.GamePhase.COUNTER, "current_sub_phase": 1,
			"sub_phase_done": true}, true)
	_start_with_a_loading_client(save)
	_host.client_ready()

	assert_array(_sent_to(1, "_rpc_confirmation_requested")).is_equal(
			[[1, "_rpc_confirmation_requested", "STR_PHASE_END", "auto_phase_advance"]])
	assert_str(String(_sync.prompts.kind())).is_equal("confirmation")


func test_a_rematch_does_not_wait() -> void:
	var net := _start_with_a_loading_client()
	net.loading = false
	_host.client_ready()
	_host.concede(0)
	_logs.clear()
	_host.restart(SessionConfig.new())

	assert_array(_logged("coin_flip_won")).has_size(1)


## A client can resync while the engine waits for something else: the
## first-player choice, or this screen's own draw step.
@warning_ignore("unused_parameter")
func test_a_resync_offers_no_actions_the_engine_does_not_await(first_player_chosen: bool,
		test_parameters := [[false], [true]]) -> void:
	_start([LOCAL, REMOTE], 0)
	if first_player_chosen:
		_host.first_player_chosen(_host.chooser(), 0)
	assert_int(_session.turn_manager.flow_state).is_not_equal(TurnManager.FlowState.AWAITING_ACTION)
	_seats.calls.clear()
	_host.resume_action_prompt([CardEnums.ActionType.PASS])

	assert_array(_seats.calls).is_empty()
	assert_array(_sent_to(1, "_rpc_receive_action_context")).is_empty()


# --- A client that comes back around the first-player choice ---
# (hunterdurbin/godzilla-sim-issue-tracker#420)

const PEER_OF_SEAT := {0: 20, 1: 21}


## A started match whose remote seats have a peer each; returns the chooser.
func _start_with_peers(kinds: Array, viewer: int) -> int:
	var peers := {}
	for seat in kinds.size():
		if kinds[seat] == REMOTE:
			peers[PEER_OF_SEAT[seat]] = seat
	_sync.net = NetContext.for_room(peers)
	var chooser := _start(kinds, viewer)
	_sync.sent.clear()
	_seats.calls.clear()
	return chooser


## On a player's host (seat 1 returns) and on the dedicated server (either).
@warning_ignore("unused_parameter")
func test_a_resync_during_the_choice_sends_the_seat_its_choice_or_its_wait(kinds: Array, viewer: int, chooser: int,
		seat: int, test_parameters := [
			[[LOCAL, REMOTE], 0, 1, 1],
			[[LOCAL, REMOTE], 0, 0, 1],
			[[REMOTE, REMOTE], -1, 0, 0],
			[[REMOTE, REMOTE], -1, 0, 1],
			[[REMOTE, REMOTE], -1, 1, 0],
		]) -> void:
	_start_with_peers(kinds, viewer)
	_host._chooser = chooser

	_sync.resync_client(PEER_OF_SEAT[seat])

	var method := "_rpc_first_player_choice_requested" if seat == chooser else "_rpc_first_player_waiting"
	assert_array(_sync.sent).is_equal([[seat, method]])
	assert_array(_seats.calls).is_empty()
	assert_int(_host.chooser()).is_equal(chooser)


func test_a_choice_asked_again_is_answered_once() -> void:
	var chooser := _start_with_peers([REMOTE, REMOTE], -1)
	_sync.resync_client(PEER_OF_SEAT[chooser])

	_host.first_player_chosen(chooser, 1)
	_host.first_player_chosen(chooser, 0)

	assert_array(_decided).is_equal([1])
	assert_array(_logged("coin_flip_won")).has_size(1)


func test_a_resync_during_a_rematchs_choice_asks_again() -> void:
	_start_with_peers([REMOTE, REMOTE], -1)
	_host.concede(1)
	_host.restart(SessionConfig.new())
	var chooser := _host.chooser()
	_sync.sent.clear()

	_sync.resync_client(PEER_OF_SEAT[chooser])

	assert_array(_sync.sent).is_equal([[chooser, "_rpc_first_player_choice_requested"]])


## The end of the choice can be lost with the link: a resync says it again,
## ahead of any prompt.
func test_a_resync_after_the_choice_closes_it_on_the_client() -> void:
	var chooser := _start_with_peers([REMOTE, REMOTE], -1)
	_host.first_player_chosen(chooser, 1)
	_sync.sent.clear()

	_sync.resync_client(PEER_OF_SEAT[1])

	assert_str(_sync.sent[0][1]).is_equal("_rpc_cleanup_first_player")
	assert_array(_sync.methods()).not_contains(["_rpc_first_player_choice_requested", "_rpc_first_player_waiting"])
	assert_int(_sync.sent.size()).is_greater(1) # and seat 1's open prompt


func test_a_resync_after_an_end_during_the_choice_asks_nobody() -> void:
	_start_with_peers([REMOTE, REMOTE], -1)
	_host.concede(0)
	_sync.sent.clear()

	_sync.resync_client(PEER_OF_SEAT[1])

	assert_array(_sync.methods()).is_equal(["_rpc_receive_game_ended"])
