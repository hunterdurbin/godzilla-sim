class_name EndGameController
extends Node

## Game-end concern: the end panel, concede, rematch negotiation (request /
## deck change / execute / decline RPbodies), stats upload, and the
## replays' way to the client: the host holds each finished match's until
## there is no rematch, then hands them all over; the client saves them, one
## a frame, and confirms each.
## Binds tm.game_ended on session_started (idempotent, rematch-safe) and
## forgets the finished match's end on match_reset.
##
## The rematch itself runs GameBoard.execute_rematch (invoked from here): a
## host restarts through MatchHost, which tells the client
## (`_rpc_execute_rematch`); either way GameSession.reset_match has every
## module reset itself.

## What start_handover said to wait for is over: the client has the replays
## (or, on the client, they are all here), or the other player is gone.
signal handover_finished
## One more replay is across (on the client: arrived, or saved): the other
## side is still there, so whoever waits goes on waiting.
signal handover_progressed
## The end panel is up: the match is over on this screen, however it ended.
signal end_shown

var _board: Node
var _table: TableView
var _session: GameSession
## The game end, replay, concede and rematch sends.
var _sync: MultiplayerSync

var rematch_requested: bool = false
var opponent_rematch_requested: bool = false
## The match ended on the opponent's disconnect: no rematch is possible
## (written by ReconnectController too).
var game_ended_by_disconnect: bool = false
var rematch_deck_select: VBoxContainer = null
var rematch_deck_changed: bool = false
var rematch_deck_name: String = ""
var stats_uploaded: bool = false
## Client: the result the end panel shows ([winner_id, reason_key]), empty
## until the host's game end arrives; a repeat of it is ignored
## (rpc_receive_game_ended).
var _shown_result: Array = []
## This screen's player is leaving (lock_for_leaving): Rematch stays shut.
var _leaving: bool = false
## Host: how many replays went out that the client has not confirmed yet.
var _receipts_due: int = 0
## Client: the replays that arrived and are not saved yet, oldest first.
var _unsaved_replays: Array[PackedByteArray] = []
## Client: the host's closing message is in; it counts once they are saved.
var _all_sent: bool = false
## Client: the host has sent every replay it held since the last match.
var _replays_arrived: bool = false

## How long a leaving player or a closing window waits for the next replay
## to get across: past it, the other side has stopped answering. The whole
## handover may take longer.
const HANDOVER_STALL_S := 2.0

const REASON_DISCONNECT := TurnManager.REASON_OPPONENT_DISCONNECTED


## A disconnect-reason game end with the opponent still absent means nobody is
## on the other side to accept a rematch — the button would hang at "Waiting".
## When the opponent later reconnects, their resync re-sends them the game end
## (MultiplayerSync.resync_client), and on a relay host ReconnectController
## re-shows this screen's Rematch.
func _rematch_possible(reason_key: String) -> bool:
	return reason_key != REASON_DISCONNECT or NetworkManager.opponent_connected


## Rematch-button + deck-select state shared by the host and client
## game-ended paths.
func _show_rematch_controls(reason_key: String) -> void:
	if _table.is_lesson():
		# A lesson has no rematch: Restart replays it (hunterdurbin/godzilla-sim-issue-tracker#152 row 19).
		withdraw_rematch()
		return
	if _leaving:
		withdraw_rematch()
		return
	if _rematch_possible(reason_key):
		_board.btn_rematch.visible = true
		_board.btn_rematch.disabled = false
		_board.btn_rematch.text = tr("STR_GB_REMATCH")
		populate_rematch_deck_select()
	else:
		game_ended_by_disconnect = true
		withdraw_rematch()


## Hides Rematch and its deck pick (once built): there is no rematch to
## offer (a lesson, the opponent gone or declined).
func withdraw_rematch() -> void:
	_board.btn_rematch.visible = false
	if rematch_deck_select:
		rematch_deck_select.visible = false


## The end panel's result line, or null on a board without one.
func _win_label() -> Label:
	return _board.end_game_panel.get_node_or_null("VBox/WinLabel")


## A LAN game whose opponent dropped mid-match: no reconnect is possible, so
## the match ends here (no engine game over) with the end panel saying so
## and no Rematch. No stats: only a relay host uploads them (upload_stats).
func end_by_disconnect() -> void:
	game_ended_by_disconnect = true
	_board.end_game_panel.visible = true
	var win_label := _win_label()
	if win_label:
		win_label.text = tr("STR_GB_OPPONENT_DISCONNECTED")
	withdraw_rematch()
	end_shown.emit()


func _ready() -> void:
	_board = get_parent()
	_table = BoardModule.find_table(self)
	_sync = BoardModule.find_multiplayer_sync(self)
	var session_node := _board.get_node_or_null("GameSession")
	if session_node == null:
		push_error("[EndGameController] No GameSession sibling.")
		return
	_session = session_node
	_session.session_started.connect(_bind_session)
	_session.match_reset.connect(_on_match_reset)
	NetworkManager.player_disconnected.connect(_on_player_disconnected)
	AppQuit.finish_first(_replays_owed_at_quit, int(HANDOVER_STALL_S * 1000.0))


## The board goes: what arrived is saved.
func _exit_tree() -> void:
	_save_arrived_replays()


func _process(_delta: float) -> void:
	_save_next_replay()


## The next match starts: the end panel goes, and with it the finished
## match's rematch negotiation, deck pick and stats upload.
func _on_match_reset() -> void:
	_board.end_game_panel.visible = false
	rematch_requested = false
	opponent_rematch_requested = false
	game_ended_by_disconnect = false
	if rematch_deck_select:
		rematch_deck_select.visible = false
		rematch_deck_select.set_disabled(false)
	rematch_deck_changed = false
	rematch_deck_name = ""
	stats_uploaded = false
	_shown_result = []
	_replays_arrived = false
	_all_sent = false


func _bind_session() -> void:
	var tm: TurnManager = _session.turn_manager
	if tm == null:
		return # Client peer: game end arrives via _rpc_receive_game_ended
	if not tm.game_ended.is_connected(on_game_ended):
		tm.game_ended.connect(on_game_ended)


func on_game_ended(winner_id: int, reason_key: String) -> void:
	SfxManager.play("game_win" if winner_id == _table.viewer() else "game_lose")
	_board.clear_action_pending()
	game_ended_by_disconnect = false
	_board.hide_ability_banner()
	_clear_prompt_previews()
	# Defensive: hide reconnect overlay if game ends normally
	_board.reconnect.hide_overlay()
	rematch_requested = false
	opponent_rematch_requested = false
	if _table.is_lesson():
		# "Lesson complete" replaces the end-game panel: the lesson layer
		# shows it when the runner completes (hunterdurbin/godzilla-sim-issue-tracker#152,
		# hunterdurbin/godzilla-sim-issue-tracker#157 amendment;
		# hunterdurbin/godzilla-sim-issue-tracker#190). A lesson keeps no replay or stats (row 14).
		_board.selection.disable_action_buttons()
		return
	_board.end_game_panel.visible = true
	var win_label := _win_label()
	if win_label:
		win_label.text = _end_text(winner_id, reason_key)
	_show_rematch_controls(reason_key)
	end_shown.emit()
	_board.selection.disable_action_buttons()
	if _table.has_remote_seats() and NetworkManager.is_host():
		# Flush any buffered logs before game end
		if _sync.has_pending_logs():
			_sync.broadcast_state()
			_sync.flush_broadcast()
		_sync.send_game_ended(winner_id, reason_key)
	# Save replay (host)
	# A recorder opened but never started (its match was never built) has
	# nothing to save.
	if _session.replay_recorder != null and _session.replay_recorder.is_started():
		_session.replay_recorder.finish(winner_id, reason_key, _session.first_player_id)
		_session.replay_recorder.save()
		# The client's complete copy, sent once there is no rematch
		# (hand_over_replays)
		if _table.has_remote_seats() and NetworkManager.is_host():
			var replay_json := JSON.stringify(_session.replay_recorder._replay.to_dict())
			var compressed := replay_json.to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
			print("[Replay] Holding the client's replay (%d bytes compressed)" % compressed.size())
			_sync.hold_replay(compressed)
	RpcLogger.print_summary()
	# A claimed win (the opponent left) is reported as a disconnect.
	upload_stats(winner_id, reason_key, reason_key == REASON_DISCONNECT)


## The end panel's text: the winner and the reason, or, for a match that
## ended with no winner (TurnManager.NO_WINNER: an All Together concession
## abandons it; hunterdurbin/godzilla-sim-issue-tracker#211 row 18), that it
## was abandoned and why; at an All Together table every player's counter
## points follow (`_counter_points_line`). A win this screen's player claimed because the
## opponent left reads "You Win! Opponent disconnected". The winner's name
## is the engine's seat name
## (GameState.player_names) where this peer runs the engine, else GameLog's
## player table (which disambiguates a Head-to-head name clash, so the two
## differ there).
func _end_text(winner_id: int, reason_key: String) -> String:
	if reason_key == REASON_DISCONNECT and winner_id == _table.viewer():
		return tr("STR_GB_YOU_WIN_OPP_DISC")
	var reason_text := GameLog.render_reason(reason_key)
	if winner_id == TurnManager.NO_WINNER:
		return tr("STR_GB_MATCH_ABANDONED") + "\n" + reason_text + _counter_points_line()
	var winner_name: String = _session.turn_manager.game_state.player_names[winner_id] \
			if _session.turn_manager else GameLog.player_name(winner_id)
	return tr("STR_GB_WINS_FMT").replace("{NAME}", winner_name) + "\n" + reason_text \
			+ _counter_points_line()


## At an All Together table, the lines under the result with every
## player's counter points (AT-3.2, AT-5.4.3): a header, then one player per
## line in seat order (one long line overflowed the panel at 1280×800). ""
## at Head-to-head, which has none. A counter-point victory reads its 10
## there.
func _counter_points_line() -> String:
	if _table.table() != GameState.Table.ALL_TOGETHER:
		return ""
	var lines: PackedStringArray = []
	for player in _session.match.players():
		if player != null:
			lines.append(tr("STR_GB_END_COUNTER_POINTS_ENTRY_FMT") \
					.replace("{NAME}", GameLog.player_name(player.player_id)) \
					.replace("{N}", str(player.counter_points)))
	if lines.is_empty():
		return ""
	return "\n" + tr("STR_GB_END_COUNTER_POINTS_HEADER") + "\n" + "\n".join(lines)


# --- Concede ---

## BoardInputRouter's CONCEDE executor: seat `loser_id` gives up. A client
## sends the concession; the host applies it to the seat it came from.
## TurnManager.concede decides the outcome (the opponent wins at
## Head-to-head; no winner at an All Together table).
func concede(loser_id: int) -> void:
	if _table.has_remote_seats() and not NetworkManager.is_host():
		_sync.send_to_host(_sync._rpc_concede)
	elif _session.turn_manager:
		_session.turn_manager.concede(loser_id)


# --- Rematch deck select ---

## Builds the rematch deck pick, hidden until a match end offers Rematch,
## and wires the Rematch button. Once per board.
func setup_rematch_deck_select() -> void:
	_board.btn_rematch.pressed.connect(on_rematch_pressed)
	var scene := preload("res://scenes/deck_builder/DeckSelect.tscn")
	rematch_deck_select = scene.instantiate()
	rematch_deck_select.persist_key = "rematch_deck"
	# Add as direct child of game board, positioned below Save Game button
	_board.add_child(rematch_deck_select)
	var y_pos := 130.0
	var save: Button = _board.system_menu.save_game_button
	if save:
		y_pos = save.position.y + save.custom_minimum_size.y + 4
	rematch_deck_select.position = Vector2(10, y_pos)
	rematch_deck_select.set_header_visible(false)
	rematch_deck_select.visible = false
	rematch_deck_select.deck_selected.connect(_on_rematch_deck_selected)


## Offers the rematch deck pick afresh (no change picked yet, enabled) with
## the decks legal at this table, the current one selected, or none when this
## screen has no current pick (a loaded Head-to-head save records none) or
## its pick is not legal here. A
## current pick that is not on disk as saved (a loaded save's deck, since
## deleted, renamed or edited) is offered as its own entry, marked
## "(from save)", beside the disk deck of that name if there is one
## (hunterdurbin/godzilla-sim-issue-tracker#350,
## hunterdurbin/godzilla-sim-issue-tracker#356). Hidden when there is no
## other deck to pick.
func populate_rematch_deck_select() -> void:
	rematch_deck_changed = false
	rematch_deck_name = ""
	rematch_deck_select.set_disabled(false)

	var current_deck := DecklistManager.get_player_deck_name(_table.viewer())
	var all_decks := _listed_decks()
	var valid_set: Dictionary = {}
	var skip_validation: bool = not _table.has_remote_seats()
	for deck_name in all_decks:
		if skip_validation:
			valid_set[deck_name] = true
			continue
		var data := DecklistManager.load_decklist(deck_name)
		if data.is_empty():
			continue
		var errors := FormatValidator.validate(
			NetworkManager.format,
			data.get("monster", []),
			data.get("main", []),
		)
		if errors.is_empty():
			valid_set[deck_name] = true

	var from_save := not current_deck.is_empty() and (not all_decks.has(current_deck)
			or not DecklistManager.selection_matches_disk(_table.viewer()))
	rematch_deck_select.empty_text_key = "STR_DLV_PICKER_PLACEHOLDER"
	rematch_deck_select.from_save_deck = current_deck if from_save else ""
	# A from-save pick is not in valid_set, so one listed deck is a choice.
	if valid_set.size() < (1 if from_save else 2):
		rematch_deck_select.visible = false
		return

	rematch_deck_select.set_filter(func(deck_name): return valid_set.has(deck_name))
	rematch_deck_select.refresh()
	if from_save:
		rematch_deck_select.select_deck(DeckListView.FROM_SAVE_KEY)
	elif valid_set.has(current_deck):
		rematch_deck_select.select_deck(current_deck)
	else:
		# No current pick, or one not listed here (not legal at this table):
		# the picker's remembered pick is not what Rematch would play.
		rematch_deck_select.clear_selection()
	rematch_deck_select.visible = true


## Every deck on disk (a test lists its own).
func _listed_decks() -> Array[String]:
	return DecklistManager.get_all_decklists()


func _on_rematch_deck_selected(deck_name: String) -> void:
	if deck_name == DeckListView.FROM_SAVE_KEY:
		rematch_deck_changed = false
		rematch_deck_name = ""
		return
	# Beside a from-save entry, the disk deck of the same name is another deck.
	rematch_deck_changed = not rematch_deck_select.from_save_deck.is_empty() \
			or deck_name != DecklistManager.get_player_deck_name(_table.viewer())
	rematch_deck_name = deck_name


# --- Rematch negotiation ---

## The end panel's Rematch button: this screen's player asks for a rematch,
## with the deck picked. An IMMEDIATE table restarts at once; a NEGOTIATED
## one sends the request and waits for the other player. Nothing happens
## after a match that ended on a disconnect.
func on_rematch_pressed() -> void:
	if game_ended_by_disconnect:
		return

	# Apply local deck change before rematch
	if rematch_deck_changed and not rematch_deck_name.is_empty():
		DecklistManager.select_deck_for_player(_table.viewer(), rematch_deck_name)

	rematch_requested = true

	if _table.rematch() != TableView.Rematch.NEGOTIATED:
		_board.execute_rematch()
		return

	# Multiplayer: notify opponent, wait for them
	_board.btn_rematch.disabled = true
	_board.btn_rematch.text = tr("STR_GB_WAITING")
	rematch_deck_select.set_disabled(true)

	if rematch_deck_changed and not rematch_deck_name.is_empty():
		var data := DecklistManager.load_decklist(rematch_deck_name)
		_sync.send_rematch_with_deck({
			"deck_name": rematch_deck_name,
			"monster": data.get("monster", []),
			"main": data.get("main", []),
		})
	else:
		_sync.send_to_peers(_sync._rpc_rematch_requested)

	if NetworkManager.is_host():
		# MatchHost counts this screen's request with the client's and, once
		# both asked, emits rematch_agreed, on which GameBoard restarts
		# (execute_rematch).
		_session.match_host.rematch_requested(_table.viewer())


## Relay host: the opponent is back after the match ended
## (ReconnectController), so Rematch is offered again where it is gone: the
## button is hidden (their drop hid it) or the match ended on their
## disconnect (a claimed win, which offered none). A button still showing is
## left as it is, and none comes back once the rematch is closed (the
## replays went out: MatchHost.close_rematch). Where this screen already
## asked (rematch_requested, which MatchHost still counts), it comes back
## disabled at "Waiting" with no deck pick, since the deck already went out
## with the request.
func reoffer_rematch() -> void:
	if _session.match_host.is_rematch_closed():
		return
	if _board.btn_rematch.visible and not game_ended_by_disconnect:
		return
	game_ended_by_disconnect = false
	_board.btn_rematch.visible = true
	if rematch_requested:
		_board.btn_rematch.disabled = true
		_board.btn_rematch.text = tr("STR_GB_WAITING")
		return
	_board.btn_rematch.disabled = false
	_board.btn_rematch.text = tr("STR_GB_REMATCH")
	populate_rematch_deck_select()


## Rematch negotiation only happens once the match has ended
## (hunterdurbin/godzilla-sim-issue-tracker#202): the check of the rematch
## handlers here. A client's adapter forwards the host's request, deck
## change, execute and decline; a host hears only the decline here, from
## MatchHost (its requests are MatchHost's, which checks the engine's game
## over). A client runs no engine, so the end-game panel is its signal: it
## is where a player presses Rematch. (A relay host's claimed win now ends
## the engine too; only a LAN disconnect shows the panel with no game over,
## and offers no Rematch.)
func _rematch_open() -> bool:
	if _board.end_game_panel.visible:
		return true
	push_warning("[Rematch] Ignored a rematch RPC: no match end is showing")
	return false


## MatchHost counted a seat's rematch request (a host's board): a remote
## player's is logged; this screen's own press says nothing.
func on_rematch_asked(seat: int, deck_changed: bool) -> void:
	if _table.kind(seat) == TableView.SeatKind.REMOTE:
		note_opponent_rematch(deck_changed)


## The opponent asked for a rematch (`deck_changed`: with a changed deck):
## the log says so. A host hears it from MatchHost (rematch_asked), a client
## from the RPCs below.
func note_opponent_rematch(deck_changed: bool) -> void:
	opponent_rematch_requested = true
	_board.log_chat.append_message(GameLog.opponent_wants_rematch(deck_changed))


## Host -> Client: the host's player wants a rematch.
func rpc_rematch_requested() -> void:
	if not _rematch_open():
		return
	note_opponent_rematch(false)


## Host -> Client: the host's player asks for a rematch with a changed deck,
## which only the host needs: it builds the next match.
func rpc_rematch_with_deck() -> void:
	if not _rematch_open():
		return
	note_opponent_rematch(true)


## Host -> Client: instruct client to execute the rematch reset
func rpc_execute_rematch() -> void:
	if not _rematch_open():
		return
	_board.execute_rematch()
	if _leaving:
		# The rematch was agreed just as this player left: leave the new
		# match too, as from any other.
		_sync.send_to_host(_sync._rpc_concede)
		_sync.send_to_peers(_sync._rpc_rematch_declined)


## The opponent declined the rematch (chose Main Menu), heard once the
## match has ended: the end panel says so and takes Rematch down.
func show_rematch_declined() -> void:
	if not _rematch_open():
		return
	var win_label := _win_label()
	if win_label:
		win_label.text = win_label.text + "\nOpponent returned to menu."
	withdraw_rematch()


# --- Leaving: the replays' handover ---
# The host holds every finished match's replay and hands them over once there
# is no rematch: the client declined, or the host's player leaves. Whoever
# leaves waits for it (SystemMenuController), so the client gets its copies
# whichever side goes first.

## A host's board: the client declined the rematch. The end panel says so,
## and the replays go to it (a client leaving waits for them).
func on_opponent_declined() -> void:
	show_rematch_declined()
	if _session.is_match_over():
		_hand_over_replays()


## The match's end shows on this screen.
func is_end_showing() -> bool:
	return _board.end_game_panel.visible


## This screen's player is leaving: no rematch can be asked for or offered
## on it any more.
func lock_for_leaving() -> void:
	_leaving = true
	_board.btn_rematch.disabled = true
	if rematch_deck_select:
		rematch_deck_select.set_disabled(true)


## This screen's player is leaving, and the other one was told. True when
## replays are still on their way between the two: the caller stays connected
## until handover_finished. A host sends what it holds; a player-hosted
## client's decline has asked the host for it. False when nothing is owed:
## nobody is there, they already arrived, or the match is on the dedicated
## server, which keeps no replay.
func start_handover() -> bool:
	if not NetworkManager.opponent_connected:
		return false
	if NetworkManager.is_host():
		if _sync.has_held_replays():
			_hand_over_replays()
		return _receipts_due > 0
	return is_player_hosted_client() and not _replays_arrived


## A client whose host is the other player's screen (LAN or relay), not the
## dedicated server.
func is_player_hosted_client() -> bool:
	return not NetworkManager.is_host() and NetworkManager.mode != NetworkManager.Mode.ONLINE


func _hand_over_replays() -> void:
	_session.match_host.close_rematch()
	var count := _sync.hand_over_replays()
	print("[Replay] Sent %d replay(s) to the client" % count)
	_receipts_due += count


## Host: the client has one more of the replays.
func on_replay_saved() -> void:
	if _receipts_due == 0:
		return
	_receipts_due -= 1
	handover_progressed.emit()
	if _receipts_due == 0:
		handover_finished.emit()


## AppQuit's finish_first: a host whose window closes hands over the replays
## it holds and stays until the client has them. How many it still lacks.
func _replays_owed_at_quit() -> int:
	if _table.has_remote_seats() and NetworkManager.is_host() and start_handover():
		return _receipts_due
	return 0


func _on_player_disconnected(_peer_id: int) -> void:
	_receipts_due = 0
	_save_arrived_replays()
	handover_finished.emit()


# --- Client-side game end + replay receive ---

## Host -> Client: every held replay has arrived. Once the last is saved, a
## player waiting to leave may go.
func rpc_replays_sent() -> void:
	_all_sent = true
	_finish_receiving()


func _finish_receiving() -> void:
	if _all_sent and _unsaved_replays.is_empty() and not _replays_arrived:
		_replays_arrived = true
		handover_finished.emit()


## Host -> Client: a finished match's replay, saved from _process: one a
## frame, so that between two saves the connection is served and each
## confirmation goes out.
func rpc_receive_replay(compressed: PackedByteArray) -> void:
	_unsaved_replays.append(compressed)
	handover_progressed.emit()


## Saves the oldest unsaved replay, if any, and tells the host (one that
## cannot be read too: the host has nothing better to send).
func _save_next_replay() -> void:
	if _unsaved_replays.is_empty():
		return
	_save_replay(_unsaved_replays.pop_front())
	if NetworkManager.opponent_connected:
		_sync.send_to_host(_sync._rpc_replay_saved)
	handover_progressed.emit()
	_finish_receiving()


func _save_arrived_replays() -> void:
	while not _unsaved_replays.is_empty():
		_save_next_replay()


## Host -> Client: the match ended. A repeat of the result the end panel
## already shows is ignored: the host re-sends the end on every resync after
## game over (MultiplayerSync.resync_client), which a version gap asks for
## too, and the sound, the panel text and a pressed Rematch must not reset
## (hunterdurbin/godzilla-sim-issue-tracker#297).
func rpc_receive_game_ended(winner_id: int, reason_key: String) -> void:
	var result: Array = [winner_id, reason_key]
	if _board.end_game_panel.visible and _shown_result == result:
		return
	_shown_result = result
	SfxManager.play("game_win" if winner_id == _table.viewer() else "game_lose")
	_board.clear_action_pending()
	game_ended_by_disconnect = false
	_board.hide_ability_banner()
	_clear_prompt_previews()
	rematch_requested = false
	opponent_rematch_requested = false
	_board.end_game_panel.visible = true
	var win_label := _win_label()
	if win_label:
		win_label.text = _end_text(winner_id, reason_key)
	_show_rematch_controls(reason_key)
	end_shown.emit()
	_board.selection.disable_action_buttons()
	RpcLogger.print_summary()


## The match is over: a prompt's mini previews and the sticky
## pending-effect slot go, so nothing of the last prompt stays on the end
## screen (at an All Together table they would keep the log short beside
## the rematch pick; hunterdurbin/godzilla-sim-issue-tracker#332).
func _clear_prompt_previews() -> void:
	_board.selection.clear_prompt_previews()
	_board.selection.clear_stack_hover_preview()


func _save_replay(compressed: PackedByteArray) -> void:
	var json_bytes := compressed.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	if json_bytes.is_empty():
		push_warning("[Replay] Failed to decompress replay data")
		return
	var json := JSON.new()
	if json.parse(json_bytes.get_string_from_utf8()) != OK:
		push_warning("[Replay] Failed to parse replay JSON")
		return
	var replay := ReplayData.new()
	replay.from_dict(json.data)
	replay.drop_non_token_log_lines()
	if replay.timestamp_unix > 0.0:
		# Rewrite the host's local-time string into this client's timezone
		replay.timestamp = ReplayData.local_datetime_string_from_unix(replay.timestamp_unix)
	var ver := ReplayData._get_game_version()
	# The timestamp is the host's: no path characters reach the file name.
	var fname := ("replay_%s.json" % replay.timestamp.replace(" ", "_").replace(":", "").replace("-", "")) \
			.validate_filename()
	var path := ReplayData.get_version_recent_dir(ver) + fname
	var err := ReplayData.save_to_file(replay, path)
	if err == OK:
		print("[Replay] Client saved replay to %s (%d snapshots)" % [path, replay.snapshots.size()])
		ReplayData.prune_recent(ver)
	else:
		push_warning("[Replay] Client failed to save replay (error %d)" % err)


# --- Stats upload ---

## Uploads the match result, once per match and only from a relay host (the
## dedicated server uploads its own, HeadlessBoard).
func upload_stats(winner_id: int, reason: String, is_disconnect: bool) -> void:
	if stats_uploaded or NetworkManager.mode != NetworkManager.Mode.ONLINE_HOST:
		return
	if not _session.match_host.has_first_player():
		return # the report names the starting player, and nobody started
	stats_uploaded = true

	var gs: GameState = _session.turn_manager.game_state
	# Finalize the active player's think time.
	var clock: MatchClock = _session.match_clock
	var now := Time.get_ticks_msec()
	clock.close_turn(gs.current_player_id, now)
	StatsUploader.upload_game_result(
		gs,
		winner_id,
		reason,
		_session.first_player_id,
		clock.elapsed_ms,
		clock.total_ms(now),
		is_disconnect,
	)
