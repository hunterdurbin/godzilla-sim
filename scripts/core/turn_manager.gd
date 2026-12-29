class_name TurnManager
extends RefCounted

## Core state machine driving the Godzilla TCG game loop:
## START → MAIN (player actions) → COUNTER → END → next turn.
## Construction and wiring live in MatchFactory; player decisions (including
## phase-step confirmations) go through the injected PlayerInput.

signal phase_started(phase: CardEnums.GamePhase)
signal phase_ended(phase: CardEnums.GamePhase)
signal sub_phase_changed(sub_index: int)
signal awaiting_player_action(valid_actions: Array)
signal turn_started(player_id: int)
signal turn_ended(player_id: int)
# Emitted by MatchFactory at the end of setup, not from this class.
@warning_ignore("unused_signal")
signal game_started()
signal game_ended(winner_id: int, reason_key: String)
signal log_message(token: Dictionary)

## Where the loop currently is, replacing the old _processing_action /
## _waiting_for_input flag pair with explicit states:
##  IDLE              — before start_game()
##  AWAITING_ACTION   — main phase, waiting for submit_action()
##  PROCESSING_ACTION — a submitted action is executing
##  ADVANCING_PHASES  — automated phase flow (START / COUNTER / END)
##  GAME_OVER         — terminal
enum FlowState { IDLE, AWAITING_ACTION, PROCESSING_ACTION, ADVANCING_PHASES, GAME_OVER }

## game_ended's winner_id for a match that ended with no winner: an All
## Together concession abandons it (concede;
## hunterdurbin/godzilla-sim-issue-tracker#211 row 18).
const NO_WINNER := -1
## game_ended's reason for a claimed win: the opponent left and did not come
## back in time (claim_win).
const REASON_OPPONENT_DISCONNECTED := "STR_LOG_REASON_OPPONENT_DISCONNECTED"
## The sub-phase each phase that ends in a pause of its own ends with
## (_leave_phase): the only places GameState.sub_phase_done can be true. MAIN
## ends with the player's pass instead.
const LAST_SUB_PHASE: Dictionary[CardEnums.GamePhase, int] = {
	CardEnums.GamePhase.START: 3,
	CardEnums.GamePhase.COUNTER: 1,
	CardEnums.GamePhase.END: 2,
}

var game_state: GameState
var rules_engine: RulesEngine
var action_handler: ActionHandler
var effect_handler: EffectHandler
## Gameplay notification bus (presentation / sync / sfx subscribe here).
var events: GameEvents
## The session's player-decision port. Assign before setup() to inject a
## custom implementation (tests use ScriptedPlayerInput); defaults to
## SignalPlayerInput for live play.
var player_input: PlayerInput
var session_config: SessionConfig
## The seat MatchFactory drew to go first at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 26); the session passes
## it to start_game. 0 at Head-to-head, where the session's first-player
## flow decides instead.
var first_player_id: int = 0
var is_game_over: bool = false
var flow_state: FlowState = FlowState.IDLE
## The loop waits at a phase step (_await_confirmation, _await_step), where a
## load can go on: can_save, unless an ability waits in standby. Stays set
## when the match ends during the wait, which the loop then never goes on from.
var _at_phase_step: bool = false
## Instance ids of the hand cards whose opponent's lock (_note_strategy_locks)
## or rank raise ("raise:<id>", _note_hand_rank_raises) was noted this main
## phase: one note per card per phase.
var _hand_notes_this_phase: Dictionary[String, bool] = {}


# --- Construction (delegates to MatchFactory) ---

func _init() -> void:
	# First listener: the cause scope stamps each token before the board,
	# replay recorder or sim runner sees it (ADR 0007).
	log_message.connect(_stamp_log_entry)


func _stamp_log_entry(token: Dictionary) -> void:
	if effect_handler:
		effect_handler.log_scope.on_entry(token)


func setup(card_data_node: Node, config: SessionConfig = null) -> void:
	MatchFactory.setup(self, card_data_node, config)


func setup_from_save(data: Dictionary) -> void:
	## Restore a game from a saved state dictionary.
	MatchFactory.setup_from_save(self, data)


func teardown() -> void:
	## Break the match's internal RefCounted reference cycles so the whole
	## component graph can be freed once the owner drops its reference —
	## without this, EffectHandler <-> modules / ActionHandler <-> resolvers
	## keep every match object alive forever ("ObjectDB instances leaked at
	## exit"). Idempotent. An abandoned match (GLOSSARY.md) may be left with a
	## decision open: its listeners are cut first, then the PlayerInput
	## resumes every open decision with its default answer, so no coroutine
	## stays suspended holding the match (#192). The effect it returns into
	## runs to its end on this match's state, heard by no one; the turn flow
	## stops on is_game_over, and late resolve_*() calls become no-ops.
	is_game_over = true
	flow_state = FlowState.GAME_OVER
	# Only a SignalPlayerInput (live play, lessons) suspends coroutines that
	# teardown then resumes; KAIJU rollouts and tests skip the walk (~0.2 ms,
	# once per released rollout).
	if player_input is SignalPlayerInput:
		_silence_listeners()
	if player_input:
		player_input.teardown()
	if effect_handler:
		effect_handler.teardown()
	if action_handler:
		action_handler.teardown()
	effect_handler = null
	action_handler = null
	rules_engine = null
	events = null
	player_input = null
	# game_state intentionally kept: session forwarders may still read it
	# during the frame the owning scene exits.


## Disconnect everything listening to this match — the GameEvents bus, this
## turn manager's, the EffectHandler's, the game state's and the PlayerInput's
## signals — so what an abandoned match still does reaches no board, log,
## sound, replay, lesson runner or peer. Disconnecting (rather than guarding
## each emit) covers every emit site at once, card scripts included. Private
## `_`-prefixed signals stay: the input's open decisions are parked on them
## and must still be resumed. The engine's own handlers on these signals go
## too (game-over and hand-limit rechecks, log stamping, the reshuffle log):
## they only log or react to a game the abandoned match no longer plays, and
## is_game_over is already set.
func _silence_listeners() -> void:
	var emitters: Array[Object] = [self]
	if events:
		emitters.append(events)
	if effect_handler:
		emitters.append(effect_handler)
	if player_input:
		emitters.append(player_input)
	if game_state:
		emitters.append(game_state)
		emitters.append_array(game_state.players)
	for emitter in emitters:
		for sig: Dictionary in emitter.get_signal_list():
			var sig_name: String = sig["name"]
			if sig_name.begins_with("_"):
				continue
			for connection: Dictionary in emitter.get_signal_connection_list(sig_name):
				emitter.disconnect(sig_name, connection["callable"])


# --- Game flow ---

func start_game(starting_player_id: int = 0) -> void:
	_begin_turn(starting_player_id)


func resume_game() -> void:
	## Resume a loaded game at the restored (phase, sub_phase) boundary.
	## Boundary snapshots are captured at sub-phase ENTRY, before the step
	## runs — resume executes the saved sub-phase's step and everything after,
	## then flows naturally into later phases/turns. A save made at the pause
	## after a phase's work (GameState.sub_phase_done) resumes at that pause
	## instead: the phase is announced (phase_started, sub_phase_changed) and
	## nothing of it runs again.
	## Saves taken mid-sub-phase, or at such a pause without the flag (none are
	## made any more, but old ones load), re-run that sub-phase from its
	## entry, so partially resolved effects may re-apply. "Until end of turn"
	## modifiers ride on the saved cards (GameSerializer.per_copy_state_to_dict).
	var from_sub: int = game_state.current_sub_phase
	flow_state = FlowState.ADVANCING_PHASES

	log_message.emit(GameLog.turn_start(game_state.turn_number, game_state.current_player_id))
	turn_started.emit(game_state.current_player_id)

	if game_state.sub_phase_done:
		_announce_phase(game_state.current_phase)
		sub_phase_changed.emit(from_sub)
		await _leave_phase()
		return

	match game_state.current_phase:
		CardEnums.GamePhase.START:
			await _execute_start_phase(from_sub)
		CardEnums.GamePhase.MAIN:
			await _begin_main_phase(from_sub)
		CardEnums.GamePhase.COUNTER:
			await _begin_counter_phase(from_sub)
		CardEnums.GamePhase.END:
			await _begin_end_phase(from_sub)
		_:
			await _execute_start_phase()


func submit_action(action: CardEnums.ActionType, params: Dictionary = {}) -> void:
	if is_game_over or flow_state != FlowState.AWAITING_ACTION:
		return
	flow_state = FlowState.PROCESSING_ACTION
	var player_id := game_state.current_player_id
	var card := _action_card(player_id, action, params)

	if action == CardEnums.ActionType.PASS:
		# The pass is an action (cause scope): the main phase's end abilities
		# it triggers belong to it, wherever they resolve.
		effect_handler.log_scope.begin_action()
		log_message.emit(GameLog.player_pass(game_state.current_player_id))
		_note_invasion_block()
		_note_strategy_lock_block()
		_note_strategy_rank_locks()
		effect_handler.dispatcher.trigger_phase_end(CardEnums.GamePhase.MAIN)
		effect_handler.log_scope.end_action()
		phase_ended.emit(CardEnums.GamePhase.MAIN)
		if events:
			events.action_resolved.emit(player_id, action, card, params)
		# Stay out of AWAITING_ACTION through the automated phases
		# (COUNTER → END → START) so submit_action calls are dropped until
		# the next MAIN phase is ready for input.
		flow_state = FlowState.ADVANCING_PHASES
		await _await_confirmation("STR_PHASE_COUNTER", "auto_phase_advance")
		_begin_counter_phase()
		return

	var winner := await execute_action(action, params)
	if events:
		# Before the game end below; teardown (events null) reports nothing.
		events.action_resolved.emit(player_id, action, card, params)
	if is_game_over:
		return
	if winner >= 0:
		_on_game_over(winner, "STR_LOG_REASON_INVASION_VICTORY")
		return

	# Loop back for more actions
	_prompt_player_actions()


## The hand card a main-phase action uses (params "hand_index"), as a copy
## taken before the action moves it; {} for PASS or no such card.
func _action_card(player_id: int, action: CardEnums.ActionType, params: Dictionary) -> Dictionary:
	if action == CardEnums.ActionType.PASS:
		return {}
	var hand: Array[Dictionary] = game_state.players[player_id].hand
	var at := int(params.get("hand_index", -1))
	return hand[at].duplicate() if at >= 0 and at < hand.size() else {}


func execute_action(action: CardEnums.ActionType, params: Dictionary) -> int:
	## Run one non-PASS main-phase action and its check timing (10.4.4.1):
	## the shared sequence of submit_action and the KAIJU rollout
	## (KaijuRollout.apply). Returns the winner by the win check after the
	## action, or -1. When the action itself ended the game (is_game_over),
	## nothing more runs and -1 is returned: victory through invasion ends
	## the game before the abilities the invasion put in standby resolve.
	## Action handlers emit their own log lines during execute() (after the
	## action's state mutations, before its abilities resolve), so the log
	## reads in causal order. The action's own log line opens the cause
	## scope, which closes after its check timing (ADR 0007).
	var scope := effect_handler.log_scope
	scope.begin_action()
	await action_handler.execute(action, params, game_state)
	if is_game_over:
		return -1
	await effect_handler.check_timing.resolve() # 10.4.4.1
	scope.end_action()
	if is_game_over:
		return -1
	return rules_engine.check_win_condition(game_state)


## Whether a save taken now holds the whole match. False while a card effect,
## or the action or phase step around it, is unfinished: the open effect and a
## card it holds are in no saved area
## (hunterdurbin/godzilla-sim-issue-tracker#411). The same while an ability
## waits in standby (CheckTiming.has_unresolved): at the "Reset Rage" pause
## after 7.2.3 cleared a strategy with a "leaves the strategy area" ability,
## which resolves at 7.2.5. So too during the counter's
## rank-up and the counter opponent's choice, and before the first turn
## (a load would not ask who goes first). True while the turn player may act,
## at a phase confirmation, before a step's work (the load runs it) or after
## a phase's (GameState.sub_phase_done: the load does not run it again), and
## once the match has ended, unless it ended with an effect still waiting for
## an answer or, conceded at a phase confirmation, with an ability waiting
## there. The open confirmation itself does not count, nor do abilities a
## victory through invasion left in standby: they never resolve. The one home
## of that question: GameSession.save_data and the Save Game button ask it.
func can_save() -> bool:
	if player_input == null:
		return false # torn down
	if _at_phase_step:
		return not effect_handler.check_timing.has_unresolved()
	match flow_state:
		FlowState.AWAITING_ACTION:
			return not player_input.has_open_decision() and not effect_handler.check_timing.has_unresolved()
		FlowState.GAME_OVER:
			return not player_input.has_open_decision()
	return false


# --- Internal phase machine ---

func _await_confirmation(prompt: String, setting: String) -> bool:
	## A phase step's pause (PlayerInput.confirm_step); `prompt` is the
	## Confirm button's text (PromptText). False when the match
	## is over once it returns: teardown can resume it (LessonPlayerInput
	## releases its holds so no coroutine is left suspended), and a caller
	## that runs a step after it then returns at once. A match already over
	## asks nothing.
	if is_game_over:
		return false
	_at_phase_step = true
	# Not redundant: SignalPlayerInput's confirm_step override is a coroutine.
	@warning_ignore("redundant_await")
	await player_input.confirm_step(game_state.current_player_id, prompt, setting)
	if is_game_over:
		return false
	_at_phase_step = false
	return true


func _await_step(step: StringName) -> bool:
	## A phase step that asks nothing (PlayerInput.step_reached): a lesson
	## may hold the engine here. False when the match is over once it
	## returns, as _await_confirmation.
	if is_game_over:
		return false
	_at_phase_step = true
	# Not redundant: LessonPlayerInput's step_reached override is a coroutine.
	@warning_ignore("redundant_await")
	await player_input.step_reached(game_state.current_player_id, step)
	if is_game_over:
		return false
	_at_phase_step = false
	return true


## `phase` begins, or a load comes back to it.
func _announce_phase(phase: CardEnums.GamePhase) -> void:
	game_state.current_phase = phase
	phase_started.emit(phase)
	log_message.emit(GameLog.phase_start(phase))


## The one writer of the sub-phase: its work is still to come.
func _enter_sub_phase(sub: int) -> void:
	game_state.current_sub_phase = sub
	game_state.sub_phase_done = false
	sub_phase_changed.emit(sub)


## The START, COUNTER or END phase's work is done, its end abilities
## triggered: the pause after it, then the next phase or turn. A save made at
## the pause resumes here (GameState.sub_phase_done). Not for MAIN
## (LAST_SUB_PHASE).
func _leave_phase() -> void:
	game_state.sub_phase_done = true
	match game_state.current_phase:
		CardEnums.GamePhase.START:
			if await _await_confirmation("STR_PHASE_MAIN", "auto_phase_advance"):
				_begin_main_phase()
		CardEnums.GamePhase.COUNTER:
			if await _await_confirmation("STR_PHASE_END", "auto_phase_advance"):
				_begin_end_phase()
		CardEnums.GamePhase.END:
			if await _await_confirmation("STR_STEP_NEXT_TURN", "auto_phase_advance"):
				# Turns go clockwise (AT-4.2.2, AT-5.2; hunterdurbin/godzilla-sim-issue-tracker#211 row 10).
				_begin_turn(game_state.next_player(game_state.current_player_id))


func _begin_turn(player_id: int) -> void:
	if is_game_over:
		return

	flow_state = FlowState.ADVANCING_PHASES
	game_state.current_player_id = player_id
	game_state.turn_number += 1

	effect_handler.log_scope.reset()
	log_message.emit(GameLog.turn_start(game_state.turn_number, player_id))
	turn_started.emit(player_id)

	await _execute_start_phase()


func _execute_start_phase(from_sub: int = 0) -> void:
	if is_game_over:
		return

	_announce_phase(CardEnums.GamePhase.START)

	if from_sub <= 0:
		_enter_sub_phase(0) # Resolve Effects
		effect_handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.START)
		await effect_handler.check_timing.resolve() # 7.2.1

	if from_sub <= 1:
		_enter_sub_phase(1) # Draw Cards
		var draw_count := RulesEngine.start_phase_draw_count(game_state, game_state.current_player_id)
		if not await _await_confirmation(PromptText.of("STR_STEP_DRAW_FMT", [draw_count]), "auto_draw"):
			return
		action_handler.execute_start_phase_draw(game_state)

	if from_sub <= 2:
		_enter_sub_phase(2) # Discard Strategies
		if not await _await_confirmation("STR_GB_PHASE_SUB_DISCARD_STRATEGIES", "auto_discard_strategies"):
			return
		await action_handler.execute_start_phase_discard(game_state)

	if from_sub <= 3:
		_enter_sub_phase(3) # Reset Rage
		if not await _await_confirmation("STR_GB_PHASE_SUB_RESET_RAGE", "auto_reset_rage"):
			return
		await action_handler.execute_start_phase_reset(game_state)

	await effect_handler.check_timing.resolve() # 7.2.5
	# Phase-end abilities of START / MAIN / COUNTER enter standby and resolve
	# at the next phase's opening check timing (7.3.1 / 7.4.1 / 7.5.1), in one
	# pool with that phase's start abilities. END's resolve before 7.5.5.
	effect_handler.dispatcher.trigger_phase_end(CardEnums.GamePhase.START)
	phase_ended.emit(CardEnums.GamePhase.START)
	await _leave_phase()


func _begin_main_phase(from_sub: int = 0) -> void:
	if is_game_over:
		return

	_hand_notes_this_phase.clear()
	_announce_phase(CardEnums.GamePhase.MAIN)

	if from_sub <= 0:
		_enter_sub_phase(0) # Resolve Effects
		effect_handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN)
		await effect_handler.check_timing.resolve() # 7.3.1

	_enter_sub_phase(1) # Player Actions
	_prompt_player_actions()


func _prompt_player_actions() -> void:
	if is_game_over:
		return

	flow_state = FlowState.AWAITING_ACTION
	var valid_actions := rules_engine.get_valid_actions(game_state)
	_note_strategy_locks()
	_note_hand_rank_raises()
	awaiting_player_action.emit(valid_actions)


func _note_invasion_block() -> void:
	## The main phase passes: a card whose block keeps the acting player from
	## the Invade action stopped that invasion — noted and logged inside the
	## pass (RulesEngine.invasion_blocker, CheckTiming.note_passive_stopped
	## invasion_block; hunterdurbin/godzilla-sim-issue-tracker#123 row 22,
	## hunterdurbin/godzilla-sim-issue-tracker#130). At every pass while the
	## block is active and the player has not invaded, whatever the hand
	## holds: a line that depended on the hand would reveal it
	## (hunterdurbin/godzilla-sim-issue-tracker#123 row 26). Asked once, at
	## the pass: the action prompts before it only offer what is legal.
	var blocker := rules_engine.invasion_blocker(game_state.get_current_player())
	if not blocker.is_empty():
		effect_handler.check_timing.note_passive_stopped(int(blocker["owner"]), blocker["card"],
				GameEvents.PASSIVE_INVASION_BLOCK)


func _note_strategy_lock_block() -> void:
	## The main phase passes: an opponent's card that locks every strategy
	## play (EBP02-070) stopped the acting player's Activate action — noted
	## and logged inside the pass like _note_invasion_block
	## (RulesEngine.strategy_lock_blocker, CheckTiming.note_passive_stopped
	## strategy_lock; hunterdurbin/godzilla-sim-issue-tracker#123 row 22,
	## hunterdurbin/godzilla-sim-issue-tracker#132). At every pass while the
	## lock is active and a strategy zone is empty, whatever the hand holds
	## (hunterdurbin/godzilla-sim-issue-tracker#123 row 26).
	var player := game_state.get_current_player()
	var blocker := rules_engine.strategy_lock_blocker(player)
	if not blocker.is_empty():
		effect_handler.check_timing.note_passive_stopped(effect_handler.queries.active_card_owner(blocker), blocker,
				GameEvents.PASSIVE_STRATEGY_LOCK)


func _note_strategy_rank_locks() -> void:
	## The main phase passes: each opponent's card whose per-card strategy
	## lock (EBP05-045) applies to the acting player stopped their strategy
	## plays of its rank — noted and logged inside the pass like
	## _note_strategy_lock_block, one line per locking card
	## (RulesEngine.strategy_rank_locks, CheckTiming.note_passive_stopped
	## strategy_lock with the rank; hunterdurbin/godzilla-sim-issue-tracker#134).
	## Whatever the hand holds and whatever rank the monster zone allows: a
	## line that depended on the hand would reveal it
	## (hunterdurbin/godzilla-sim-issue-tracker#123 row 26).
	var player := game_state.get_current_player()
	for lock: Dictionary in rules_engine.strategy_rank_locks(player):
		effect_handler.check_timing.note_passive_stopped(int(lock["owner"]), lock["card"],
				GameEvents.PASSIVE_STRATEGY_LOCK, int(lock["rank"]))


func _note_strategy_locks() -> void:
	## GameEvents.passive_applied (strategy_lock) for each strategy card in
	## the acting player's hand an opponent's per-card lock keeps out of
	## the action prompt (RulesEngine.get_strategy_cards_locked_by_opponent),
	## once per card per main phase: the number of prompts (actions taken)
	## does not move the count.
	if effect_handler == null or not effect_handler.check_timing.passives_watched():
		return
	var player := game_state.get_current_player()
	for i in rules_engine.get_strategy_cards_locked_by_opponent(player):
		var instance_id := str(player.hand[i].get("id", ""))
		if _hand_notes_this_phase.has(instance_id):
			continue
		_hand_notes_this_phase[instance_id] = true
		var blocker := effect_handler.queries.opponent_strategy_card_blocker(player.player_id, player.hand[i])
		effect_handler.check_timing.note_passive_applied(effect_handler.queries.active_card_owner(blocker),
				blocker, GameEvents.PASSIVE_STRATEGY_LOCK)


func _note_hand_rank_raises() -> void:
	## GameEvents.passive_applied (play_rank) for each opponent's card whose
	## rank raise on the acting player's hand keeps a battle card out of the
	## action prompt (RulesEngine.get_battle_cards_raised_out_by_opponent,
	## EBP05-065), once per card per main phase like _note_strategy_locks.
	if effect_handler == null or not effect_handler.check_timing.passives_watched():
		return
	var player := game_state.get_current_player()
	var opponent := RulesEngine.any_opponent(game_state, player)
	for i in rules_engine.get_battle_cards_raised_out_by_opponent(player, opponent):
		var key := "raise:" + str(player.hand[i].get("id", ""))
		if _hand_notes_this_phase.has(key):
			continue
		_hand_notes_this_phase[key] = true
		var raises: Array = []
		for entry: Dictionary in effect_handler.queries.get_opponent_battle_hand_rank_breakdown(
				player.player_id, player.hand[i]):
			if int(entry.get("amount", 0)) > 0:
				raises.append(entry)
		effect_handler.check_timing.note_passive_terms(
				ModifierBreakdown.passive_terms(raises, GameEvents.PASSIVE_PLAY_RANK))


func _begin_counter_phase(from_sub: int = 0) -> void:
	if is_game_over:
		return

	_announce_phase(CardEnums.GamePhase.COUNTER)
	if game_state.counter_opponent_id < 0:
		await _choose_counter_opponent()
		if is_game_over:
			return

	if from_sub <= 0:
		_enter_sub_phase(0) # Resolve Effects
		effect_handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER)
		await effect_handler.check_timing.resolve() # 7.4.1

	if from_sub <= 1:
		_enter_sub_phase(1) # Counter Check
		if not await _await_confirmation("STR_GB_PHASE_SUB_COUNTER_CHECK", "auto_counter_check"):
			return
		# The counter is an action (cause scope): its counter line opens it,
		# through the check timing after it.
		effect_handler.log_scope.begin_action()
		await action_handler.resolve_counter(game_state)

	if is_game_over:
		return

	await effect_handler.check_timing.resolve() # 7.4.4
	effect_handler.log_scope.end_action()
	effect_handler.dispatcher.trigger_phase_end(CardEnums.GamePhase.COUNTER)
	# The counter phase ends: the isolation with it (AT-5.4.2).
	game_state.counter_opponent_id = -1
	phase_ended.emit(CardEnums.GamePhase.COUNTER)
	await _leave_phase()


func _choose_counter_opponent() -> void:
	## The turn player's counter opponent, before the 7.4.1 check timing: the
	## most advanced opponent by monster zone number; the turn player chooses
	## (PlayerInput.choose_opponent) only among a tie (AT-5.4.1;
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 16). From here until
	## the counter phase ends the other opponents are isolated
	## (GameState.is_isolated, AT-5.4.2). At Head-to-head, the opponent, with
	## no prompt. At All Together the choice is logged
	## (GameLog.counter_opponent_chosen). Signals: GameEvents.counter_opponent_chosen.
	var turn_player_id := game_state.current_player_id
	var candidates := game_state.counter_opponent_candidates(turn_player_id)
	var chosen: int = candidates[0]
	if candidates.size() > 1:
		# Not redundant: SignalPlayerInput's override is a coroutine.
		@warning_ignore("redundant_await")
		var answer: int = await player_input.choose_opponent(turn_player_id, candidates,
				"STR_AH_CHOOSE_COUNTER_OPPONENT", PlayerInput.OpponentChoice.PLAYER)
		if answer in candidates:
			chosen = answer
	game_state.counter_opponent_id = chosen
	if game_state.is_all_together():
		log_message.emit(GameLog.counter_opponent_chosen(turn_player_id, chosen))
	if events:
		events.counter_opponent_chosen.emit(turn_player_id, chosen)


func _begin_end_phase(from_sub: int = 0) -> void:
	if is_game_over:
		return

	_announce_phase(CardEnums.GamePhase.END)

	if from_sub <= 0:
		_enter_sub_phase(0) # Resolve Effects
		# "At the beginning of the end phase" abilities resolve before the
		# advance and the refill below. Q692/Q746 "Q: Which resolves first:
		# effects that trigger “at the start of the End Phase,” or the monster’s
		# advancement and hand refill? A: All “at the start of the End Phase”
		# abilities resolve first." Q693/Q747 "Q: When is “at the start of the
		# End Phase”? A: This timing is after the Counter Phase ends and before
		# monster advancement in the End Phase."
		effect_handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.END)
		await effect_handler.check_timing.resolve() # 7.5.1

	var player := game_state.get_current_player()

	if from_sub <= 1:
		# Burst discard, then advance (7.5.2)
		_enter_sub_phase(1) # Advance
		if not await _await_confirmation("STR_GB_PHASE_SUB_ADVANCE", "auto_advance"):
			return
		await action_handler.execute_end_phase_burst_discard(game_state)
		action_handler.execute_end_phase_advance(game_state)

		# Check win from end-phase advance
		if is_game_over:
			return

		var winner := rules_engine.check_win_condition(game_state)
		if winner >= 0:
			_on_game_over(winner, "STR_LOG_REASON_INVASION_VICTORY")
			return

		await effect_handler.check_timing.resolve() # 7.5.3

	if from_sub <= 2:
		# Draw up to 5 cards (7.5.4; at All Together up to the monster's
		# zone in zones 6-8, AT-5.3.3)
		_enter_sub_phase(2) # Refill Hand
		if not await _await_step(PlayerInput.STEP_END_REFILL):
			return
		var draw_count := RulesEngine.end_phase_hand_size(game_state, player.player_id) - player.hand.size()
		if draw_count > 0:
			if not await _await_confirmation(PromptText.of("STR_STEP_DRAW_FMT", [draw_count]), "auto_draw"):
				return
		action_handler.execute_end_phase_draw(game_state)

	# End-of-turn abilities enter standby before the last check timing: the
	# turn cannot end while abilities it triggered are unresolved (7.5.7).
	effect_handler.dispatcher.trigger_phase_end(CardEnums.GamePhase.END)
	await effect_handler.check_timing.resolve() # 7.5.5
	# 7.5.6: "All effects with “until end of turn” and “during that turn”
	# durations disappear." — after the 7.5.5 check timing, so an end-phase
	# ability resolving there still sees them (LastingModifier).
	effect_handler.lasting_modifier.end_turn()
	if not is_game_over:
		log_message.emit(GameLog.turn_end(game_state.turn_number, game_state.current_player_id))

	phase_ended.emit(CardEnums.GamePhase.END)
	turn_ended.emit(game_state.current_player_id)

	await _leave_phase()


func _on_hand_changed() -> void:
	# Recompute valid actions if the hand changed while waiting for input
	# (e.g. an effect added cards mid-main-phase).
	if flow_state == FlowState.AWAITING_ACTION:
		_prompt_player_actions()


## Seat `loser_id` concedes (1.2.3): the game ends at once, with no check
## timing. At Head-to-head the opponent wins. At an All Together table the
## concession abandons the match (GLOSSARY: Abandoned match): it ends with no
## winner, game_ended(NO_WINNER, …), and nothing after it counts
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 18). Does nothing once
## the game is over.
func concede(loser_id: int) -> void:
	var winner_id := NO_WINNER if game_state.is_all_together() else game_state.next_player(loser_id)
	_on_game_over(winner_id, GameLog.concede_reason_key(loser_id))


## `winner_id` claims the win: its opponent left the match and did not come
## back within the host's grace (the host checked it), so the game ends:
## game_ended(winner_id, REASON_OPPONENT_DISCONNECTED), after the game-over
## log line. Does nothing once the game is over.
func claim_win(winner_id: int) -> void:
	_on_game_over(winner_id, REASON_OPPONENT_DISCONNECTED)


func _on_game_over(winner_id: int, reason_key: String) -> void:
	if is_game_over:
		return
	is_game_over = true
	flow_state = FlowState.GAME_OVER
	game_state.counter_opponent_id = -1  # A counter-point victory ends the counter phase too.
	log_message.emit(GameLog.game_over(winner_id, reason_key))
	game_ended.emit(winner_id, reason_key)
