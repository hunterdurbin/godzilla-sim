class_name MatchHost
extends RefCounted

## The host's match flow (GLOSSARY: MatchHost; ADR 0014,
## hunterdurbin/godzilla-sim-issue-tracker#275): build the match, bind its
## TurnManager, flip for the first player, broadcast and announce each change,
## route every seat-addressed event to the seat's screen, run the match end
## (`_end_match`), the rematch negotiation and restart the match. Owned by GameSession, which creates it
## only on a host (`GameSession.host_match`) and tears it down with the
## TurnManager (`discard_match`); a client has none.
##
## Seat-addressed events (the action context, the step confirmation, a
## cancelled play, the first-player choice) are routed by
## `TableView.kind(seat)`: REMOTE sends the RPC through MultiplayerSync
## (`send_to_seat`), LOCAL calls the board's LocalSeats adapter, BOT and
## SCRIPTED go to nobody (BotPlayer / the lesson's input answer the engine
## directly).
##
## Driven by signals: the engine's, and the first-player answer arriving
## through first_player_chosen (no per-frame poll). The board keeps its
## local-seat UI and its own wiring (the dedicated server's stall watchdog,
## log and flight wiring; GameBoard's board modules), and reacts to the match
## end on match_ended.
##
## The mode branches of a start live here too, read from the SessionConfig
## and the TableView: a loaded save resumes (a lesson's runner resumes its
## own), a bot seat gets its seed and its BotPlayer, a screen that plays a
## seat records the replay (a lesson records none), and the first player is
## decided per table (`begin`).
##
## Adapters: the dedicated server's HeadlessBoard (it seats nobody) and
## GameBoard (GameBoardLocalSeats). Both restart a rematch here: the server
## with restart(), GameBoard with prepare_restart() and begin() a frame
## later.

## The match changed: a phase began or ended, a sub-phase changed, or a
## player's hand, zones, rage, monster, discard, deck or strategy zones did.
## The one change source (hunterdurbin/godzilla-sim-issue-tracker#275 PR 4):
## the state broadcast for it is already queued, and boards redraw here
## (GameBoard._on_match_changed; the dedicated server's stall watchdog counts
## it as activity). A card-moving GameEvent is no change of its own: a play,
## an advance, a crush or a countered monster reports an area change its
## mutator already announced; a counter success changes no area until its
## retreat (zones 6-8 only) or its rank-up (after the choice), so the board
## redraws then, or at the next sub-phase or phase edge (ADR 0014, PR 4).
signal match_changed
## A system log entry of the flow (the coin flip, the first-player choice);
## the board hands it to its log sink, as it does the engine's, and the
## match's replay records it (`_record_log`).
signal log_message(token: Dictionary)
## The first player is decided; the first turn starts right after.
signal first_player_decided(seat: int)
## A loaded save is about to resume at its saved boundary (no first-player
## decision): the board draws the restored match before the engine moves.
signal match_resumed
## The match is over (`winner_id`, `reason_key` as TurnManager.game_ended) and
## everything the host does at its end is done (_end_match): GameBoard shows
## the end panel, the dedicated server tells its room. Once per match.
signal match_ended(winner_id: int, reason_key: String)
## A player's rematch deck passed the format check: the board stores it for
## the next match's SessionConfig before the rematch is agreed.
signal rematch_deck_changed(seat: int, deck_name: String, monster_entries: Array, main_entries: Array)
## A player asked for a rematch and it counts (`deck_changed`: with a
## changed deck, already handed over through rematch_deck_changed): the board
## can say so before the rematch may be agreed.
signal rematch_asked(seat: int, deck_changed: bool)
## A player declined the rematch (GLOSSARY: Declining a rematch: they left
## for the menu): the negotiation is reset, and the board's end panel says
## so and takes Rematch down.
signal rematch_declined_by(seat: int)
## Every player has asked for a rematch: the board restarts with the next
## match's config (the dedicated server restart(), GameBoard
## prepare_restart() and begin() a frame later).
signal rematch_agreed
## Resumes the first-player wait: the chosen seat, or -1 when the match was
## over or discarded mid-wait.
signal _first_player_answered(seat: int)

var _session: GameSession
var _sync: MultiplayerSync
var _local_seats: LocalSeats
## The board's answer to "may this seat claim the win now" (the dedicated
## server: its opponent's reconnect grace ran out), asked only while the
## match is live. Signature: (seat: int) -> bool.
var _claim_win_check: Callable
## The board's part of the stats report, asked at each match end:
## `() -> Dictionary`, {is_public: bool, reporter: String}, or {} for a match
## that is not reported. Invalid: this host reports none.
var _stats_details: Callable
## Sends the stats report (StatsUploader.upload_game_result's arguments);
## tests put their own here.
var upload_stats: Callable = StatsUploader.upload_game_result
## The running match's config (its format checks a rematch deck).
var _config: SessionConfig
## Bumped by teardown: a first-player wait from a discarded match ends there.
var _match_serial: int = 0
## The seat the coin flip chose, while its answer is awaited; -1 otherwise.
var _chooser: int = -1
## The seats that asked for a rematch since the match ended.
var _rematch_wants: Dictionary[int, bool] = {}
## No rematch follows the finished match (close_rematch), until a next match
## is prepared.
var _rematch_closed: bool = false
## The prepared match is over before its first turn (call_off_start), until a
## next match is prepared.
var _start_called_off: bool = false
## The running match has a first player: decided here, or a save's.
var _has_first_player: bool = false
## The prepared match's end has run (_end_match).
var _end_done: bool = false
## begin() is waiting for the client's board (client_ready).
var _begin_waiting: bool = false
## The prepared match was loaded from a save: begin() resumes it.
var _resuming: bool = false
## Matches prepared so far (a rematch is every one after the first).
var _matches_prepared: int = 0
## A bot game's seed and its rematch deck re-pick.
var _bot_setup := BotMatchSetup.new()


func _init(session: GameSession, sync: MultiplayerSync, local_seats: LocalSeats, claim_win_check: Callable,
		stats_details: Callable = Callable()) -> void:
	_session = session
	_sync = sync
	_local_seats = local_seats
	_claim_win_check = claim_win_check
	_stats_details = stats_details
	# The replay keeps the flow's lines too (the seed, the coin flip, the
	# first player chosen or drawn): hunterdurbin/godzilla-sim-issue-tracker#344.
	log_message.connect(_record_log)


# --- Start ---

## Build the match from `config` (or resume `loaded_save`, a
## GameSerializer save), then begin it: prepare() and begin() back to back.
## Returns once the first-player choice is offered, or the first turn has
## started where nobody chooses.
func start(config: SessionConfig = null, loaded_save: Dictionary = {}) -> void:
	prepare(config, loaded_save)
	begin()


## Build the match, seen from the table's viewer, and wire it: seed the RNG
## (a bot game's seed, announced in the log; a save's) and, on a bot game's
## rematch, re-pick the bots' decks (BotMatchSetup), build the TurnManager
## from `config` or `loaded_save` (GameSession.session_started: the board's
## own wiring connects first), bind its signals, then the seat's bot and the
## replay recorder. `config` null = the
## singletons' (SessionConfig.from_singletons), read after the seed and the
## deck pick. Decides nothing yet: a board that must lay itself out around
## the built match first (GameBoard) calls begin() later.
func prepare(config: SessionConfig = null, loaded_save: Dictionary = {}) -> void:
	_resuming = not loaded_save.is_empty()
	_rematch_closed = false
	_start_called_off = false
	_begin_waiting = false
	if _sync.net.awaits_client_board():
		_sync.hold_sends()
	_end_done = false
	_has_first_player = _resuming
	var rematch := _matches_prepared > 0
	# The replay is this screen's record of its player's match: a server
	# watches from no seat, and a lesson keeps none
	# (hunterdurbin/godzilla-sim-issue-tracker#152 row 14). Asked on every
	# start, a rematch's too, and opened before the seed is announced so its
	# line is recorded; started once the match is built.
	var records := _session.table.viewer() >= 0 and not _session.table.is_lesson()
	if records:
		_session.open_replay_recorder()
	else:
		_session.replay_recorder = null
	# RNG order: the seed, the bot decks, then the config and the build, so a
	# set seed replays the same decks and match.
	var bot_seed := _bot_setup.seed_match(_session.table, int(loaded_save.get("game_seed", -1)), rematch)
	if bot_seed >= 0:
		log_message.emit(GameLog.seed_announce(bot_seed))
	if rematch:
		_bot_setup.repick_decks(_session.table)
	_config = config if config else SessionConfig.from_singletons()
	if _resuming:
		_session.first_player_id = int(loaded_save.get("first_player_id", 0))
	var viewer := _session.table.viewer()
	# start_host_session emits session_started, so the board's own handlers
	# connect before _bind's and run first on each engine signal.
	var tm := _session.start_host_session(CardData, viewer, loaded_save, _config)
	_bind(tm)
	if _session.table.has_kind(TableView.SeatKind.BOT):
		_session.setup_bots(viewer)
	if records:
		_session.setup_replay_recorder()
	_matches_prepared += 1


## Begin the prepared match. A loaded save resumes at its saved boundary (a
## lesson's runner resumes it instead, once it has scripted the seat:
## LessonRunner.start). Otherwise the first player is decided per table:
## - All Together: the one MatchFactory drew (AT-4.2.1;
##   hunterdurbin/godzilla-sim-issue-tracker#269), not a choice;
## - Head-to-head with a remote seat: the coin flip, whose winner chooses;
## - Head-to-head with a bot: the human at this screen chooses;
## - otherwise (hotseat): seat 0 goes first.
## Nothing for a match that is already over (a player left as it was built).
## While the client's board is not ready it waits for client_ready: a message
## sent before would be lost (hunterdurbin/godzilla-sim-issue-tracker#397).
func begin() -> void:
	var tm := _session.turn_manager
	if tm == null or _start_called_off:
		return
	if _sync.is_holding_sends():
		_begin_waiting = true
		return
	if _resuming:
		_resuming = false
		match_resumed.emit()
		if not _session.table.is_lesson():
			tm.resume_game()
		return
	if not _session.table.is_head_to_head():
		if _session.table.has_remote_seats():
			# The table is local-only until online All Together
			# (hunterdurbin/godzilla-sim-issue-tracker#236): no coin flip or
			# remote chooser for it; the drawn first player starts.
			push_error("[MatchHost] An All Together table with remote seats has no online start (hunterdurbin/godzilla-sim-issue-tracker#236): starting the drawn first player, seat %d." % tm.first_player_id)
		# AT-4.2.1: log the draw so the log shows who starts
		log_message.emit(GameLog.first_player_drawn(tm.first_player_id))
		_decide_first_player(tm.first_player_id)
	elif _session.table.has_remote_seats():
		_offer_first_player_choice(randi() % 2)
	elif _session.table.has_kind(TableView.SeatKind.BOT):
		_offer_first_player_choice(_session.table.viewer())
	else:
		_decide_first_player(0)


## The client's board is ready (NetworkManager.client_board_ready): what was
## held for it goes out, a result included, and a waiting begin() goes on.
## Nothing when nothing was held (a client that reconnects mid-match).
func client_ready() -> void:
	if not _sync.is_holding_sends():
		return
	_sync.release_sends()
	if _begin_waiting:
		_begin_waiting = false
		begin()


## A flow log line, for this match's replay (none on a server or in a
## lesson).
func _record_log(token: Dictionary) -> void:
	if _session.replay_recorder != null:
		_session.replay_recorder.on_log_message(token)


func _bind(tm: TurnManager) -> void:
	tm.phase_started.connect(_on_match_changed.unbind(1))
	tm.phase_ended.connect(_on_match_changed.unbind(1))
	tm.sub_phase_changed.connect(_on_match_changed.unbind(1))
	tm.awaiting_player_action.connect(_route_action_context)
	tm.game_ended.connect(_end_match)
	tm.turn_started.connect(_on_turn_started)
	tm.events.play_cancelled.connect(_route_play_cancelled)
	if tm.player_input is SignalPlayerInput:
		(tm.player_input as SignalPlayerInput).confirmation_requested.connect(_route_confirmation)
	for player in tm.game_state.players:
		player.connect_area_changed(_on_match_changed)


## `chooser_seat` chooses who goes first; every other seat's screen waits. With a
## remote seat the chooser won the coin flip (logged), the clients get fresh
## state first, and they are told once the choice is made. The flow resumes
## on the chooser's answer (first_player_chosen).
func _offer_first_player_choice(chooser_seat: int) -> void:
	var serial := _match_serial
	var online := _session.table.has_remote_seats()
	if online:
		log_message.emit(GameLog.coin_flip_won(chooser_seat))
	_chooser = chooser_seat
	# Fresh state before the prompt: the clients answer against it.
	_sync.broadcast_state()
	_sync.flush_broadcast()
	for seat in range(_session.table.seat_count()):
		_route(seat,
			func() -> void: _sync.send_to_seat(seat, _first_player_message(seat)),
			func() -> void: _local_seats.offer_first_player_choice(seat, chooser_seat))

	var first: int = await _first_player_answered
	if serial != _match_serial or first < 0:
		return # the match was over or discarded while the chooser thought
	if online:
		_sync.send_to_peers(_sync._rpc_cleanup_first_player)
		log_message.emit(GameLog.first_player_chose(first, true))
	_decide_first_player(first)


## What a remote `seat` is told while the choice is open.
func _first_player_message(seat: int) -> Callable:
	return _sync._rpc_first_player_choice_requested if seat == _chooser else _sync._rpc_first_player_waiting


## `seat`'s client `peer_id` resyncs (MultiplayerSync.resync_client): it is
## told again how the first-player choice stands. While it is open, the
## choice or the wait, which a board opened since has not got; once it is made,
## that it is over, which may have been lost with the link
## (hunterdurbin/godzilla-sim-issue-tracker#420). A board that knows already
## changes nothing (FirstPlayerUI).
func resend_first_player_choice(peer_id: int, seat: int) -> void:
	if _chooser >= 0:
		_sync.send_to_peer(peer_id, _first_player_message(seat))
	elif _has_first_player:
		_sync.send_to_peer(peer_id, _sync._rpc_cleanup_first_player)


## `first` takes the first turn: recorded, announced, then the engine starts.
func _decide_first_player(first: int) -> void:
	_session.first_player_id = first
	_has_first_player = true
	first_player_decided.emit(first)
	_session.turn_manager.start_game(first)


## The seat whose first-player choice is awaited (the coin flip's winner, or
## the human at a bot table), or -1 while none is.
func chooser() -> int:
	return _chooser


## The chooser's answer (HostBoard port: a client's; the board's
## first-player sink: a seat at its screen). Taken only from the chooser,
## only while it is awaited, and only for seat 0 or 1.
func first_player_chosen(sender_seat: int, chosen_seat: int) -> void:
	if _chooser < 0:
		return
	if sender_seat != _chooser:
		push_warning("[MatchHost] Rejected first-player choice: seat %d is not the chooser" % sender_seat)
		return
	if chosen_seat != 0 and chosen_seat != 1:
		return
	_chooser = -1
	_first_player_answered.emit(chosen_seat)


## The match is over: an open first-player choice closes with nobody chosen,
## a late answer is dropped, and a match that has not begun never does. Run
## on every game end; the board calls it for an end the engine does not know
## of (a LAN opponent dropped).
func call_off_start() -> void:
	_start_called_off = true
	if _chooser >= 0:
		_chooser = -1
		_first_player_answered.emit(-1)


## Whether the running match has a first player: false for one that ended
## before the choice was made, whose GameSession.first_player_id says nothing.
func has_first_player() -> bool:
	return _has_first_player


# --- Match end ---

## The match ended in the engine: what the host does about it, in order, at
## every table (ADR 0014, hunterdurbin/godzilla-sim-issue-tracker#365). An open
## first-player choice closes; the clients, if any, get the final state and
## then the result, with no prompt left open; the replay, where one is
## recorded, is saved; the match is reported, where the board says so; then
## match_ended.
func _end_match(winner_id: int, reason_key: String) -> void:
	if _end_done:
		return
	_end_done = true
	call_off_start()
	_sync.broadcast_state()
	_sync.flush_broadcast()
	_sync.prompts.clear()
	if _session.table.has_remote_seats():
		_sync.send_game_ended(winner_id, reason_key)
	_keep_replay(winner_id, reason_key)
	_report_stats(winner_id, reason_key)
	match_ended.emit(winner_id, reason_key)


## Finish and save this screen's replay, and hold the client's copy until
## there is no rematch (MultiplayerSync.hand_over_replays;
## hunterdurbin/godzilla-sim-issue-tracker#378). Nothing on a server or in a
## lesson, which record none.
func _keep_replay(winner_id: int, reason_key: String) -> void:
	var recorder := _session.replay_recorder
	if recorder == null or not recorder.is_started():
		return
	recorder.finish(winner_id, reason_key, _session.first_player_id)
	recorder.save()
	if _session.table.has_remote_seats():
		var compressed := recorder.export_compressed()
		print("[Replay] Holding the client's replay (%d bytes compressed)" % compressed.size())
		_sync.hold_replay(compressed)


## Report the match, where the board gives its details. Not one that ended
## before its first player was chosen: the report names the starting player.
## A claimed win is reported as a disconnect.
func _report_stats(winner_id: int, reason_key: String) -> void:
	if not _stats_details.is_valid() or not _has_first_player:
		return
	var details: Dictionary = _stats_details.call()
	if details.is_empty():
		return
	var report := details.merged({
		"format": _config.format,
		"deck_names": _config.deck_names,
		"decklists": _config.decklists,
	})
	var state := _session.turn_manager.game_state
	# The active player's think time runs up to now.
	var clock := _session.match_clock
	var now := Time.get_ticks_msec()
	clock.close_turn(state.current_player_id, now)
	upload_stats.call(state, winner_id, reason_key, _session.first_player_id, clock.elapsed_ms,
			clock.total_ms(now), reason_key == TurnManager.REASON_OPPONENT_DISCONNECTED, report)


# --- Changes ---

func _on_match_changed() -> void:
	_sync.broadcast_state()
	match_changed.emit()


func _on_turn_started(seat: int) -> void:
	_session.match_clock.turn_started(seat, Time.get_ticks_msec())


# --- Seat routing ---

## Route one seat-addressed event by the seat's kind: REMOTE runs `remote`
## (its RPC through MultiplayerSync, with any pre-work), LOCAL runs `local`
## (the board's LocalSeats adapter), BOT and SCRIPTED nothing (what drives
## the seat answers the engine itself).
func _route(seat: int, remote: Callable, local: Callable) -> void:
	match _session.table.kind(seat):
		TableView.SeatKind.REMOTE:
			remote.call()
		TableView.SeatKind.LOCAL:
			local.call()


## The engine awaits the turn seat's game action. A remote seat gets fresh
## state first, then its action context: a remote prompt (RemotePrompts), like
## the step confirmation, so a resync sends it again.
func _route_action_context(valid_actions: Array) -> void:
	if not _is_live():
		return
	var seat := _session.match.current_seat()
	var remote := func() -> void:
		_sync.broadcast_state()
		_sync.flush_broadcast()
		_sync.prompts.open(&"action_context", seat,
			{&"valid_actions": valid_actions, &"playable": _session.match.playable()})
	_route(seat, remote, func() -> void: _local_seats.prompt_action(seat, valid_actions))


func _route_confirmation(seat: int, prompt: String, setting: String) -> void:
	if not _is_live():
		return
	var remote := func() -> void:
		_sync.flush_broadcast()
		_sync.prompts.open(&"confirmation", seat, {&"prompt": prompt, &"setting": setting})
	_route(seat, remote, func() -> void: _local_seats.request_confirmation(seat, prompt, setting))


## The acting player's dragged card lives on their screen; the board state
## itself arrives with the next broadcast.
func _route_play_cancelled(seat: int) -> void:
	_route(seat,
		func() -> void: _sync.send_to_seat(seat, _sync._rpc_play_cancelled, [seat]),
		func() -> void: _local_seats.restore_cancelled_play(seat))


## A resync with no prompt pending (HostBoard port): re-offer the turn's
## actions, if the engine awaits one. It may be waiting for the first-player
## choice, or for this screen's own draw step or effect choice.
func resume_action_prompt(valid_actions: Array) -> void:
	var tm := _session.turn_manager
	if tm == null or tm.flow_state != TurnManager.FlowState.AWAITING_ACTION:
		return
	_route_action_context(valid_actions)


# --- Concede and claim-win ---

## `seat` concedes; nothing once the match is over.
func concede(seat: int) -> void:
	if not _is_live():
		return
	_session.turn_manager.concede(seat)


## Whether `seat` may claim the win now: the match is live and the board's
## claim-win check (its constructor argument) allows it.
func can_claim_win(seat: int) -> bool:
	return _is_live() and _claim_win_check.call(seat)


## `seat` wins: its opponent left and the grace ran out (a relay host's own
## claim, from its reconnect overlay; a remote seat's goes from
## MultiplayerSync to the same TurnManager.claim_win once can_claim_win
## allowed it). The claim ends the match in the engine, so the game-over
## path (the end panel, the replay, the stats) runs as for any other end,
## and a rematch can be negotiated once the opponent is back. Nothing once
## the match is over.
func claim_win(seat: int) -> void:
	if not _is_live():
		return
	_session.turn_manager.claim_win(seat)


# --- Rematch ---
# Every player asks once the match is over (GLOSSARY: Rematch); a decline
# resets the negotiation. A player is a seat played on a screen (LOCAL or
# REMOTE); BOT and SCRIPTED seats never ask.

func rematch_requested(seat: int) -> void:
	_ask(seat, false)


## Count `seat`'s request (announced), then agree once every player asked.
func _ask(seat: int, deck_changed: bool) -> void:
	if not _rematch_open(seat):
		return
	_rematch_wants[seat] = true
	rematch_asked.emit(seat, deck_changed)
	for s in range(_session.table.seat_count()):
		if _is_player_seat(s) and not _rematch_wants.get(s, false):
			return
	_rematch_wants.clear()
	rematch_agreed.emit()


## A rematch request with a changed deck ({deck_name, monster, main}): checked
## against the match's format (DeckCheck, as before a first match), handed to
## the board, then counted as a request. Mid-match a deck change would stick
## for the next rematch even if the player never asked for one: it is ignored.
func rematch_with_deck(seat: int, payload: Dictionary) -> void:
	if not _rematch_open(seat):
		push_warning("[MatchHost] Ignored rematch deck from seat %d: the match is not over" % seat)
		return
	var deck := DeckCheck.check(_config.format if _config else "", payload)
	if not deck.is_legal():
		push_warning("[MatchHost] Refused the rematch deck of seat %d" % seat)
		return
	rematch_deck_changed.emit(seat, deck.deck_name, deck.monster, deck.main)
	_ask(seat, true)


## `seat` declined (HostBoard port: a client left for the menu): the
## negotiation resets, then rematch_declined_by announces it. Announced
## whatever the match's state, as the port delivered it: the board's end
## panel decides whether a decline shows (EndGameController._rematch_open).
func rematch_declined(seat: int) -> void:
	_rematch_wants.clear()
	rematch_declined_by.emit(seat)


## A player is leaving and the match is really over: what was asked is
## forgotten and no request counts any more, a returning player's included.
func close_rematch() -> void:
	_rematch_wants.clear()
	_rematch_closed = true


func is_rematch_closed() -> bool:
	return _rematch_closed


## Start the next match from `config` over the finished one:
## prepare_restart() and begin() back to back (the dedicated server's
## rematch). `config` null = the singletons', as for prepare().
func restart(config: SessionConfig = null) -> void:
	prepare_restart(config)
	begin()


## End the finished match and build the next one from `config`, without
## beginning it (GameBoard begins a frame later, as at its first start).
## What is buffered for the next broadcast goes; GameSession.reset_match
## resets the session and, on its match_reset, everything holding match
## state, once (MultiplayerSync its delta streams and in-flight prompt, a
## board its modules); the old TurnManager is torn down (the rematch
## negotiation with it); the clients, if any, reset their boards (the
## ordered RPC stream lands it before the new match's first-player prompts);
## then prepare().
func prepare_restart(config: SessionConfig = null) -> void:
	_sync.clear_broadcast_buffers()
	_session.reset_match()
	_session.discard_match()
	if _session.table.has_remote_seats():
		_sync.send_to_peers(_sync._rpc_execute_rematch)
	prepare(config)


func _rematch_open(seat: int) -> bool:
	return not _rematch_closed and _is_player_seat(seat) and _session.turn_manager != null and _session.turn_manager.is_game_over


func _is_player_seat(seat: int) -> bool:
	if seat < 0 or seat >= _session.table.seat_count():
		return false
	var seat_kind := _session.table.kind(seat)
	return seat_kind == TableView.SeatKind.REMOTE or seat_kind == TableView.SeatKind.LOCAL


# --- Teardown ---

## Let go of the current match (GameSession.discard_match, before its
## TurnManager is torn down): a first-player wait ends without starting it,
## and the rematch negotiation is forgotten. The MatchHost stays for the next
## start.
func teardown() -> void:
	_match_serial += 1
	_rematch_wants.clear()
	if _chooser >= 0:
		_chooser = -1
		_first_player_answered.emit(-1)


## The session leaves the tree, after its last match: the global RNG is no
## longer seeded for it (BotMatchSetup). Not part of teardown, which also runs
## between a match's seeding and its build (start_host_session).
func release_rng() -> void:
	_bot_setup.release_rng()


func _is_live() -> bool:
	return _session.turn_manager != null and not _session.turn_manager.is_game_over
