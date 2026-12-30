class_name GameSession
extends Node

## Owns the runtime layer of a game session: TurnManager, BotPlayer,
## ReplayRecorder, and the match as this screen shows it (`match`, a
## MatchView: the engine's, or a client's state broadcasts). The
## presentation scene (game_board.gd) and its modules read these off the
## session (`GameBoard.session`, `BoardModule.find_session`).
##
## Cross-scene multiplayer contract: every GameBoard scene's root node must be
## named "GameBoard" so MultiplayerSync's NodePath is identical on host and
## client even when they load different .tscn files.

## Fired once the session is ready for module binding. On host/solo this fires
## at the end of start_host_session(). On client peers the board's RPC state
## handler calls mark_client_started() after the first broadcast populates
## `client_match` — modules can subscribe once and bind regardless of mode.
## On a host it fires before MatchHost binds the new match (MatchHost.prepare
## calls _bind after start_host_session returns), so a board's per-match
## wiring connected here (GameBoard._connect_match_signals) runs ahead of
## MatchHost's broadcast and seat routing on every engine signal; pinned by
## test_match_host's wiring-order test.
signal session_started

## Fired on every peer before the next match of this session starts (a
## rematch), once the finished match's facts are forgotten: each module that
## holds match state resets itself on it, bound the way it binds
## session_started (hunterdurbin/godzilla-sim-issue-tracker#276). Only
## reset_match emits it.
signal match_reset

## Fired by MultiplayerSync after every applied state broadcast (client
## peers only). Client-side PlayerState objects are rebuilt per receive,
## so bound HUD components rebind + refresh on this signal.
@warning_ignore("unused_signal") # emitted by MultiplayerSync, not this class
signal client_state_applied

## The match's engine; host / solo only (null on a client). Read-only:
## start_host_session builds it and discard_match tears it down and drops
## it, the only writers (hunterdurbin/godzilla-sim-issue-tracker#281).
var turn_manager: TurnManager:
	get: return _turn_manager
var _turn_manager: TurnManager
## The host's match flow (ADR 0014); set by host_match on a host (GameBoard
## hosting or solo, the dedicated server's HeadlessBoard), null on a client.
var match_host: MatchHost
## The board's send port for game actions and engine-choice answers
## (ADR 0009). Local (this session's engine) by default; a client board
## installs a RemoteMatchCommands, and a host / solo board one whose
## first-player sink is FirstPlayerUI.chosen_here.
var commands: MatchCommands = LocalMatchCommands.new(self)
## The bots playing this screen's BOT seats (setup_bots), in seat order;
## empty without one.
var bots: Array[BotPlayer] = []
## The board's Quiet-board gate, handed over by a board before it sets up
## bots (GameBoard `_ready`); every bot setup_bots builds waits for it before
## each answer (BotPlayer._delay; hunterdurbin/godzilla-sim-issue-tracker#256).
## Null without a board (the headless server, the unit tests): the bots never
## wait.
var presentation_gate: PresentationGate = null
var replay_recorder: ReplayRecorder
## The Table and its seats as this screen sees them (TableView;
## maintainability T3, hunterdurbin/godzilla-sim-issue-tracker#263): which
## Table, how each seat is filled, whose side the screen shows. Seat geometry
## is read from `game_state` on every call; the fills come from
## SeatFillPolicy through bind_table / bind_server_table, one per seat of the
## GameState this session runs.
var table: TableView = TableView.new(func() -> GameState: return game_state)
## The policy bind_table / bind_server_table chose; null until then (and in
## tests that bind `table` directly).
var _seat_fills: SeatFillPolicy = null

# Typed forwarders for the most-frequented members of `turn_manager`.
# Set during start_host_session(). Null on client peers.
var action_handler: ActionHandler
var effect_handler: EffectHandler
var rules_engine: RulesEngine
var game_state: GameState
var player_input: SignalPlayerInput
var events: GameEvents

## The match as this screen shows it (MatchView,
## hunterdurbin/godzilla-sim-issue-tracker#277): the engine's (HostMatchView)
## while this session runs a TurnManager, else the last state broadcast's
## (`client_match`). Read it fresh: a host's flips with each match it builds
## or discards.
var match: MatchView:
	get:
		if turn_manager != null:
			return _host_match
		return client_match
## MatchView's client adapter: the state broadcasts and action contexts this
## client received (MultiplayerSync writes them). Resets itself on
## match_reset. Empty on a host.
var client_match: ClientMatchView = ClientMatchView.new()
var _host_match: HostMatchView = HostMatchView.new(self)

# Match facts (hunterdurbin/godzilla-sim-issue-tracker#44 rows 4-5), written on
# the host. A client reads first_player_id from each state broadcast; the
# clock is the host's alone, for the stats report.
var first_player_id: int = 0
var match_clock: MatchClock = MatchClock.new()


## Forget the finished match's facts before a rematch. Not part of
## start_host_session: a save load sets first_player_id before that runs.
func reset_match_facts() -> void:
	first_player_id = 0
	match_clock.reset()


## Start this session's next match afresh, on any peer: forget the finished
## match's facts, then emit match_reset (on which `client_match` forgets the
## snapshot and that its monster gradients were drawn). The host's rematch
## calls it before it starts the next match (MatchHost.prepare_restart;
## GameBoard's through execute_rematch), a client's when the host tells it
## to (EndGameController.rpc_execute_rematch, through the same
## execute_rematch).
func reset_match() -> void:
	reset_match_facts()
	match_reset.emit()

var _client_started: bool = false
var _board: Node


func _init() -> void:
	match_reset.connect(client_match.reset)


func _ready() -> void:
	_board = get_parent()
	if _board and _board.name != "GameBoard":
		push_error("[GameSession] Parent node is named '%s' — must be named 'GameBoard' for cross-scene multiplayer to work." % _board.name)
	if get_node_or_null("MultiplayerSync") == null:
		push_error("[GameSession] No 'MultiplayerSync' child node — multiplayer RPCs will not route.")


func _exit_tree() -> void:
	discard_match()
	if match_host:
		match_host.release_rng()
	match_host = null
	action_handler = null
	effect_handler = null
	rules_engine = null
	game_state = null
	player_input = null
	events = null
	bots.clear()
	presentation_gate = null
	replay_recorder = null


## Returns the PlayerState for a seat of the table (every seat at All
## Together). On host/solo peers reads from the game state. On client peers
## (no game state) falls back to the last state broadcast (`client_match`).
func get_player(player_id: int) -> PlayerState:
	if player_id < 0:
		return null
	if game_state:
		return game_state.players[player_id] if player_id < game_state.players.size() else null
	return client_match.player(player_id)


## Fill this screen's seats from SeatFillPolicy (NetworkManager, read once
## here, and `config`'s Table and scripted seats when the board starts a
## match from one). The board calls it first thing in _ready, before reading
## the view; start_host_session refills it for the GameState it runs.
func bind_table(config: SessionConfig = null) -> void:
	_bind_seat_fills(SeatFillPolicy.local(config))


## The dedicated server's seats: every one REMOTE, watched by nobody.
func bind_server_table(seat_count: int) -> void:
	_bind_seat_fills(SeatFillPolicy.server(seat_count))


## A screen seated at `seat` with no NetworkManager seat of its own: the
## multiplayer harness's stub client (seated by the dedicated server; call
## again when it seats it, a rejoin seats it the same) and the session tests.
## Its seat LOCAL, the other REMOTE, watched from `seat`, at Head-to-head (two
## seats; online All Together, hunterdurbin/godzilla-sim-issue-tracker#236,
## will need the seat count). A real client GameBoard calls bind_table, which
## reads its seat from NetworkManager.
func bind_seated_table(seat: int) -> void:
	_bind_seat_fills(SeatFillPolicy.seated(seat))


func _bind_seat_fills(policy: SeatFillPolicy) -> void:
	_seat_fills = policy
	table.bind(policy.fills(policy.seats_before_match), policy.viewer_seat)


## Re-read the view for the GameState now run: one fill per seat of it (a
## loaded save or a config may seat another Table), then `changed` if the
## Table, a fill or the viewer differs.
func _refill_table() -> void:
	if _seat_fills == null or game_state == null:
		table.refresh()
		return
	table.bind(_seat_fills.fills(game_state.seat_count()), _seat_fills.viewer_seat)


## Called by the board's RPC state handler after the first state broadcast
## has populated `client_match`. Emits session_started once (idempotent).
func mark_client_started() -> void:
	if _client_started:
		return
	_client_started = true
	table.refresh()
	session_started.emit()


## True for a seat no one at this screen plays: the bot's, or a lesson's
## scripted seat (SessionConfig.scripted_seats). Its prompts never open on
## the board; whatever drives the seat answers them. Host/solo side: false
## on a client peer and on the dedicated server.
func is_automated_seat(player_id: int) -> bool:
	if is_bot_seat(player_id):
		return true
	if turn_manager == null or turn_manager.session_config == null:
		return false
	return player_id in turn_manager.session_config.scripted_seats


## True for a seat one of this screen's bots plays (setup_bots): the bot
## answers its prompts itself, after its pause (BotPlayer._delay).
func is_bot_seat(player_id: int) -> bool:
	for bot in bots:
		if player_id == bot.bot_player_id:
			return true
	return false


## True once the host session has been built and the game is running.
func is_running() -> bool:
	return turn_manager != null


## True once the match this peer runs has ended in the engine (a claimed win
## included). False on a client peer, which runs no engine.
func is_match_over() -> bool:
	return turn_manager != null and turn_manager.is_game_over


## Re-run each bot's deck analysis and drop any in-flight combo/planner state.
## Called by the F4 board editor after mid-game state edits — injected or
## removed cards invalidate the one-time deck scan and can leave the combo
## plan pointing at cards that no longer exist.
func refresh_bot_analysis() -> void:
	for bot in bots:
		bot._active_combo_plan = {}
		bot._planner = null
		bot.analyze_deck()


## Every seat's Total breakdowns in the board's views
## (ModifierBreakdown.board_totals: {"cp", "threat"}, Shares per seat) from
## this session's engine; none without an effect handler. Host side;
## clients receive these in the state broadcast.
func compute_total_breakdowns() -> Dictionary:
	if not turn_manager or not turn_manager.effect_handler:
		return ModifierBreakdown.board_totals(null, 0)
	return ModifierBreakdown.board_totals(turn_manager.effect_handler.queries,
			turn_manager.game_state.players.size())


## Compute the net play-cost modifier for each card in the given player's hand.
## Returned array is parallel to player.hand. Returns [] if no effect handler.
## Used by the board's hand display (host side) and the state broadcast.
func compute_hand_rank_mods(player: PlayerState) -> Array:
	var out: Array = []
	if not turn_manager:
		return out
	var eh: EffectHandler = turn_manager.effect_handler
	if not eh:
		return out
	for card in player.hand:
		var mod: int = eh.queries.get_play_rank_modifier(player.player_id, card)
		if card.get("card_type") == CardEnums.CardType.STRATEGY:
			mod += eh.queries.get_strategy_hand_rank_modifier(player.player_id, card)
		out.append(mod)
	return out


## Compute the counter-power preview for each card in the given player's hand
## (placement-independent CP modifiers only — see
## EffectQueries.get_hand_cp_preview). Variable-base cards ("counter power X",
## e.g. EBP03-067) preview their resolved X instead — the badge renders it
## unsigned (card.gd detects the variable base from the trigger map). The two
## never combine: no variable-base card declares HAND_CP_PREVIEW.
## Parallel to player.hand; [] if no effect handler.
func compute_hand_power_mods(player: PlayerState) -> Array:
	var out: Array = []
	if not turn_manager:
		return out
	var eh: EffectHandler = turn_manager.effect_handler
	if not eh:
		return out
	for card in player.hand:
		var var_base: int = eh.queries.get_hand_variable_base_cp(player.player_id, card)
		out.append(var_base if var_base >= 0 else eh.queries.get_hand_cp_preview(player.player_id, card))
	return out


## The host's match flow (MatchHost, ADR 0014) for a board whose seats this
## session hosts, with `local_seats` its adapter for the seats played at this
## screen and `claim_win_check` its answer to "may this seat claim the win
## now" (`(seat: int) -> bool`, asked only while the match is live), and
## `stats_details` its part of the stats report (`() -> Dictionary`,
## MatchHost._stats_details; none given: no match is reported). Call once, on a
## host only (a client has none: `match_host` stays null); the MatchHost lives
## as long as the session and runs each match it starts.
func host_match(local_seats: LocalSeats, claim_win_check: Callable,
		stats_details: Callable = Callable()) -> MatchHost:
	match_host = MatchHost.new(self, get_node("MultiplayerSync"), local_seats, claim_win_check, stats_details)
	return match_host


## Tear down the current match's TurnManager and drop it; a no-op without
## one. The engine graph is cyclic RefCounted, so an owner that only nulls the
## field leaks the whole match ("ObjectDB instances leaked at exit"); every
## GameSession path that discards a match goes through here (scene exit,
## rematch, a new start — hunterdurbin/godzilla-sim-issue-tracker#281). The
## MatchHost lets go of the match first (a first-player wait ends unstarted).
## The other match fields (game_state, action_handler, ...) are left as they
## are: the board may still read them until start_host_session replaces them.
func discard_match() -> void:
	if match_host:
		match_host.teardown()
	if turn_manager:
		turn_manager.teardown()
	_turn_manager = null


## Construct a fresh TurnManager for the host/solo path: runs setup() or
## setup_from_save(), seeds the local player name at `viewer_seat` (the
## board's `table.viewer()`; -1 on the dedicated server), wires the typed
## forwarders, and emits session_started. Single source of truth for
## host-side TurnManager construction (initial start and rematch).
func start_host_session(card_data_node: Node, viewer_seat: int, loaded_save: Dictionary = {}, config: SessionConfig = null) -> TurnManager:
	var cfg := config if config else SessionConfig.from_singletons()
	discard_match() # a rematch over a live TurnManager (the headless board's)
	_turn_manager = TurnManager.new()
	var lesson_input: LessonPlayerInput = null
	if cfg.is_lesson:
		# The lesson answers its scripted seat and paces the engine
		# (hunterdurbin/godzilla-sim-issue-tracker#187); its runner scripts
		# the seat and starts a ScriptedSeatDriver.
		lesson_input = LessonPlayerInput.new()
		turn_manager.player_input = lesson_input
	if loaded_save.is_empty():
		turn_manager.setup(card_data_node, cfg)
	else:
		turn_manager.setup_from_save(loaded_save)
		turn_manager.session_config = cfg
	if lesson_input != null:
		lesson_input.bind_match(turn_manager)

	if viewer_seat >= 0 and not cfg.local_player_name.is_empty():
		turn_manager.game_state.player_names[viewer_seat] = cfg.local_player_name
	if viewer_seat >= 0:
		# GameLog is display-only and process-global; a dedicated server
		# (viewer_seat -1) must not touch it — clients disambiguate names
		# themselves when applying state broadcasts.
		GameLog.player_names = GameLog.disambiguate(turn_manager.game_state.player_names, viewer_seat)

	action_handler = turn_manager.action_handler
	effect_handler = turn_manager.action_handler.effect_handler
	rules_engine = turn_manager.rules_engine
	game_state = turn_manager.game_state
	player_input = turn_manager.player_input
	events = turn_manager.events

	_refill_table() # the match may seat another Table (TableView.changed)
	session_started.emit()
	return turn_manager


## Construct + wire a BotPlayer for each BOT seat of the table (Solo v Bot's
## one, a local All Together table's two or three; TableView.kind). Caller
## must have already run start_host_session(). Each bot listens to every
## decision signal and answers its own seat's; its config is its seat's
## difficulty (SessionConfig.bot_difficulties), else the session's
## (NetworkManager.bot_config). Names the bots ("Bot"; "Bot 1", "Bot 2", ...
## in seat order at an All Together table) and re-disambiguates the log as
## seen from `viewer_seat` (the board's `table.viewer()`). Returns the bots.
func setup_bots(viewer_seat: int) -> Array[BotPlayer]:
	bots.clear()
	for seat in range(table.seat_count()):
		if table.kind(seat) == TableView.SeatKind.BOT:
			bots.append(_make_bot(seat))
	var names := turn_manager.game_state.player_names
	for i in range(bots.size()):
		names[bots[i].bot_player_id] = "Bot" if table.is_head_to_head() else "Bot %d" % (i + 1)
	GameLog.player_names = GameLog.disambiguate(names, viewer_seat)

	# KAIJU only: adapt evaluation to this opponent's replay history.
	# Fire-and-forget — the profile lands within a few frames and applies at
	# the bot's next replan; never wired in headless sims (determinism).
	for bot in bots:
		if bot.config.use_planner:
			_load_opponent_profile(bot)
	return bots


## The bot playing `seat`, wired to the engine's decision signals.
func _make_bot(seat: int) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = _bot_config_for(seat)
	bot.bot_player_id = seat
	bot.game_state = turn_manager.game_state
	bot.rules_engine = turn_manager.rules_engine
	bot.turn_manager = turn_manager
	bot.action_handler = turn_manager.action_handler
	bot.effect_handler = turn_manager.action_handler.effect_handler
	bot.player_input = turn_manager.player_input
	bot.scene_tree = get_tree()
	bot.presentation_gate = presentation_gate

	turn_manager.awaiting_player_action.connect(bot._on_awaiting_action)
	var pin: SignalPlayerInput = turn_manager.player_input
	pin.confirmation_requested.connect(bot._on_confirmation_requested)
	pin.monster_rankup_requested.connect(bot._on_monster_rankup_requested)
	pin.choice_requested.connect(bot._on_choice_requested)
	pin.hand_discard_requested.connect(bot._on_hand_discard_requested)
	pin.deck_search_requested.connect(bot._on_deck_search_requested)
	pin.deck_arrange_requested.connect(bot._on_deck_arrange_requested)
	pin.card_select_requested.connect(bot._on_card_select_requested)
	pin.hand_card_selection_requested.connect(bot._on_hand_card_selection_requested)
	pin.zone_target_requested.connect(bot._on_zone_target_requested)
	pin.zones_target_requested.connect(bot._on_zones_target_requested)
	pin.strategy_target_requested.connect(bot._on_strategy_target_requested)
	pin.cards_revealed_requested.connect(bot._on_cards_revealed_requested)
	# All Together's choose-opponent prompt (PlayerInput.choose_opponent): the
	# bot answers its own seat's ask. Required, not optional: the board's
	# listener skips an automated seat, so without this one the ask is
	# emitted to a connected listener and never answered
	# (hunterdurbin/godzilla-sim-issue-tracker#270).
	pin.opponent_choice_requested.connect(bot._on_opponent_choice_requested)

	bot.adapt_config_to_table()
	bot.analyze_deck()
	return bot


## `seat`'s bot config: its difficulty at a local All Together table
## (SessionConfig.bot_difficulties) with the session's action delay and
## playstyle override, else the session's own (NetworkManager.bot_config, as
## the menu tuned it).
func _bot_config_for(seat: int) -> BotConfig:
	var session_bot := NetworkManager.bot_config
	var cfg := turn_manager.session_config
	var difficulty := LocalTableSetup.NO_BOT
	if cfg != null and seat < cfg.bot_difficulties.size():
		difficulty = cfg.bot_difficulties[seat]
	if difficulty == LocalTableSetup.NO_BOT:
		return session_bot
	return BotConfig.preset_at_table(difficulty as BotConfig.Difficulty,
			turn_manager.game_state.is_all_together(), session_bot)


func _load_opponent_profile(bot: BotPlayer) -> void:
	# KAIJU only, so Head-to-head only (an All Together bot plays HARD): the
	# one opponent is the other seat.
	var opponent_id: int = 1 - bot.bot_player_id
	var opponent_name: String = turn_manager.game_state.player_names[opponent_id]
	var deck: String = DecklistManager.get_player_deck_name(opponent_id)
	var profile: Dictionary = await KaijuOpponentProfile.build_for_opponent_async(
			opponent_name, GameSerializer.id_to_card, get_tree(), deck)
	if bot not in bots or profile.is_empty():
		return # session torn down / rematch rebuilt the bot, or nothing usable
	bot.config.kaiju_opponent_profile = profile
	print("[Kaiju] Opponent profile loaded — %d games, cp/card %.0f, invade %.2f, hoard %.1f" % [
			profile["games"], profile.get("cp_per_card", 0.0),
			profile.get("invade_tempo", 0.0), profile.get("hand_hoard", 0.0)])


## The running match as a save (GameSerializer.serialize_game_state), for a
## file or a reload; {} when a save would lose part of it
## (TurnManager.can_save) or none runs here. Every save of a live match is
## made here. Draws the save's seed from the global RNG: the match's own seed
## is stale by now, and a load with this one gives the bot the same draws
## each time. With a bot it names the playstyle override too (`bot_playstyle`,
## BotConfig.forced_playstyle), which BotMatchSetup.apply_save reads.
func save_data() -> Dictionary:
	if turn_manager == null or not turn_manager.can_save():
		return {}
	var mode_str: String = "solo"
	match NetworkManager.mode:
		NetworkManager.Mode.SOLO_BOT: mode_str = "solo_bot"
		NetworkManager.Mode.LESSON: mode_str = GameSerializer.MODE_LESSON
	var diff_str: String = BotConfig.Difficulty.keys()[NetworkManager.bot_difficulty] if table.has_kind(TableView.SeatKind.BOT) else ""
	var data := GameSerializer.serialize_game_state(game_state, first_player_id, mode_str, diff_str,
			DecklistManager.get_player_deck_names(game_state.seat_count()), randi(),
			turn_manager.session_config, table.viewer())
	if table.has_kind(TableView.SeatKind.BOT):
		data["bot_playstyle"] = NetworkManager.bot_config.forced_playstyle
	return data


## A fresh, unstarted ReplayRecorder for the next match: it takes log tokens
## (MatchHost's seed line) before the match is built and
## setup_replay_recorder starts it (hunterdurbin/godzilla-sim-issue-tracker#344).
func open_replay_recorder() -> ReplayRecorder:
	replay_recorder = ReplayRecorder.new()
	return replay_recorder


## Start the recorder open_replay_recorder opened (a fresh one when none is
## open) and wire it to the engine. Caller must have already run
## start_host_session(). Records every seat's deck name and, at an All
## Together table, the SessionConfig's format and per-seat bot difficulties
## in place of the session's one.
func setup_replay_recorder() -> ReplayRecorder:
	if replay_recorder == null or replay_recorder.is_started():
		open_replay_recorder()
	var seed_val: int = NetworkManager.bot_seed if NetworkManager.bot_seed >= 0 else 0
	var mode_str: String
	match NetworkManager.mode:
		NetworkManager.Mode.SOLO: mode_str = "solo"
		NetworkManager.Mode.SOLO_BOT: mode_str = "solo_bot"
		NetworkManager.Mode.HOST, NetworkManager.Mode.CLIENT: mode_str = "lan"
		NetworkManager.Mode.ONLINE_HOST, NetworkManager.Mode.ONLINE_CLIENT, NetworkManager.Mode.ONLINE: mode_str = "online"
		_: mode_str = "unknown"
	var diff_str: String = BotConfig.Difficulty.keys()[NetworkManager.bot_difficulty] if table.has_kind(TableView.SeatKind.BOT) else ""
	var d_names := DecklistManager.get_player_deck_names(turn_manager.game_state.seat_count())
	replay_recorder.start(turn_manager.game_state, seed_val, mode_str, diff_str, d_names, get_tree(),
			turn_manager.session_config, table.viewer())
	replay_recorder.effect_handler = turn_manager.effect_handler
	turn_manager.log_message.connect(replay_recorder.on_log_message)
	# Effect-layer tokens (played_*, rage_gained, invaded, evolution, effect_*)
	# are emitted on the effect handler, not the TurnManager — without this the
	# replay carries only turn boundaries and replay-stats metrics read zero.
	turn_manager.effect_handler.log_message.connect(replay_recorder.on_log_message)
	turn_manager.sub_phase_changed.connect(replay_recorder.on_phase_boundary)
	turn_manager.events.card_flight.connect(replay_recorder.on_card_flight)
	# A snapshot per frame in which a player's area changed (debounced by the
	# recorder): the areas' own signals, not MatchHost's match_changed, which
	# a phase change fires too. GameBoard fed these until
	# hunterdurbin/godzilla-sim-issue-tracker#275 PR 4.
	for player in turn_manager.game_state.players:
		player.connect_area_changed(replay_recorder.on_state_changed)
	return replay_recorder
