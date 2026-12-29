class_name CounterResolver
extends ActionResolver

## Counter-phase resolution (rule 5.15): the four outcome branches
## (prevention / immunity / success / failure), retreat zones, and the
## rank-up flow (including loss when no rank-up exists).
## The rules themselves (counter numbers, rank-up eligibility) are
## RulesEngine's; this resolver applies their outcome.
## At an All Together table a counter also scores counter points (AT-5.4.3)
## and a monster that cannot rank up only retreats (AT-5.4.5;
## hunterdurbin/godzilla-sim-issue-tracker#211 rows 11, 17).

## The game-over reason of a counter-point victory (AT-5.4.4; GLOSSARY:
## Counter-point victory). Victory through countering
## (STR_LOG_REASON_COUNTER_VICTORY, 5.15.1.2.2) never happens at that table
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 10).
const REASON_COUNTER_POINT_VICTORY := "STR_LOG_REASON_COUNTER_POINT_VICTORY"
## Counter points that win (AT-3.2.1, AT-5.4.4).
const COUNTER_POINTS_TO_WIN := 10


func resolve_counter(state: GameState) -> void:
	## The current player's counter (5.15) against the counter opponent
	## (GameState.get_counter_opponent). Signals: GameEvents
	## counter_prevented / counter_immunity_triggered / counter_succeeded /
	## counter_failed, each after its log line (the counter action's opener,
	## ADR 0007), counter_points_scored on a success at an All Together
	## table, and passive_applied per passive term of its numbers.
	var player := state.get_current_player()
	var opponent := state.get_counter_opponent()
	var numbers := rules_engine.compute_counter_numbers(state)
	var total_cp: int = numbers["total_cp"]
	var threat: int = numbers["threat"]
	_note_counter_passives(player.player_id, opponent.player_id)
	# All Together lines name the counter opponent (head-to-head: unchanged).
	var defender_id: int = opponent.player_id if state.is_all_together() else -1

	if numbers["prevented"]:
		if effect_handler:
			# The line names the preventing card (hunterdurbin/godzilla-sim-issue-tracker#123 row 22).
			var preventer := queries.counter_preventer(opponent.player_id, total_cp)
			effect_handler.log_message.emit(GameLog.counter_prevented(opponent.player_id,
					str(preventer.get("id", "")), player.player_id if state.is_all_together() else -1))
		events.counter_prevented.emit(opponent.player_id)
		return

	# Counter immunity (e.g. EBP02-027: CP between threat and threshold →
	# retreat without rank up). Per rule wording the opponent must still have
	# enough counter power to "pseudo-counter" — if CP < threat the counter
	# just fails normally.
	var immunity_threshold: int = numbers["immunity_threshold"]
	if immunity_threshold > 0 and total_cp >= threat and total_cp <= immunity_threshold:
		# Counter is immune — monster retreats but does NOT rank up
		if effect_handler:
			effect_handler.log_message.emit(GameLog.counter_immunity(player.player_id, total_cp, immunity_threshold, defender_id))
		events.counter_immunity_triggered.emit(player.player_id, total_cp, immunity_threshold)
		_apply_counter_retreat(opponent)
	elif total_cp >= threat:
		if effect_handler:
			effect_handler.log_message.emit(GameLog.counter_succeeded(player.player_id, total_cp, threat,
					numbers["rage_threat"], numbers["effect_threat"], defender_id))
		events.counter_succeeded.emit(player.player_id, total_cp, threat, numbers["rage_threat"], numbers["effect_threat"])
		var points: int = opponent.get_monster_rank()
		_apply_counter_retreat(opponent)
		if _score_counter_points(state, player.player_id, points):
			return

		# Counter success abilities enter standby after the retreat: counterer
		# (player, current player) on_counter_success, countered monster
		# (opponent) on_self_countered. They resolve at the 7.4.4 check timing
		# in one pool with the new monster's <Enter>. Q513: "The player who
		# controls that monster card chooses the order of resolution." If the
		# rank-up is impossible the game ends first (5.15.1.2.1).
		if effect_handler:
			dispatcher.trigger_counter_success(player.player_id, opponent.player_id)

		# Opponent must rank up their monster
		await _rank_up_monster(state, opponent, player.player_id)
	else:
		if effect_handler:
			effect_handler.log_message.emit(GameLog.counter_failed(player.player_id, total_cp, threat,
					numbers["rage_threat"], numbers["effect_threat"], defender_id))
		events.counter_failed.emit(player.player_id, total_cp, threat, numbers["rage_threat"], numbers["effect_threat"])


func _note_counter_passives(counterer_id: int, defender_id: int) -> void:
	## GameEvents.passive_applied for every passive term of this counter's
	## numbers (EffectQueries.get_counter_passive_terms), whatever the
	## outcome branch: they decided it. Skipped when nothing listens.
	if effect_handler and check_timing.passives_watched():
		check_timing.note_passive_terms(queries.get_counter_passive_terms(counterer_id, defender_id))


func force_counter(state: GameState, target_player_id: int, counterer_id: int = -1) -> void:
	## Force a successful counter against target_player_id's monster
	## (EBP02-012, EBP04-027). The target's monster retreats and ranks up;
	## when it cannot, at Head-to-head its opponent wins through countering
	## (5.15.1.2.1), at an All Together table it only retreats (AT-5.4.5).
	## At an All Together table `counterer_id`, the player the card says
	## counters (the effect controller, or who paid its cost), scores the
	## counter points (hunterdurbin/godzilla-sim-issue-tracker#211 row 17);
	## nobody scores for -1 or a self-counter (EBP04-027 on its own turn,
	## scripts/cards/all_together/ledger.md). Signals: GameEvents
	## counter_points_scored when someone scores, after its GameLog
	## counter_points_scored line (one per score).
	var target := state.players[target_player_id]
	var winner_id: int = counterer_id
	if not state.is_all_together():
		winner_id = state.get_opponent(target_player_id).player_id
	var points: int = target.get_monster_rank()
	_apply_counter_retreat(target)
	if counterer_id != target_player_id and _score_counter_points(state, counterer_id, points):
		return
	# Target must rank up their monster
	await _rank_up_monster(state, target, winner_id)


func _score_counter_points(state: GameState, counterer_id: int, points: int) -> bool:
	## At an All Together table, credit `counterer_id` with `points` counter
	## points — the rank of the topmost monster card countered, a Burst-played
	## card at its printed rank (AT-5.4.3;
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 17) — and end the game
	## on a counter-point victory at 10 (AT-5.4.4) through game_over. Returns
	## whether the game ended. Logs one GameLog.counter_points_scored line
	## per score. Does nothing at Head-to-head or for -1.
	if not state.is_all_together() or counterer_id < 0:
		return false
	var counterer := state.players[counterer_id]
	counterer.counter_points += points
	if effect_handler:
		effect_handler.log_message.emit(GameLog.counter_points_scored(counterer_id, points, counterer.counter_points))
	if events:
		events.counter_points_scored.emit(counterer_id, points, counterer.counter_points)
	if counterer.counter_points < COUNTER_POINTS_TO_WIN:
		return false
	state.game_over.emit(counterer_id, REASON_COUNTER_POINT_VICTORY)
	return true


func _apply_counter_retreat(target: PlayerState) -> void:
	## Counter retreat (5.15.1.1) through the monster movement module. A
	## battle card in the retreat zone is crushed right away — crush is an
	## interrupt rule action (11.1.2.1, 11.3) — so the crushed card's
	## abilities go to standby before the counter-success triggers and the
	## new monster's <Enter>. A rule action: no move blocking applies.
	monster_mover.counter_retreat(target.player_id)


func _rank_up_monster(state: GameState, opponent: PlayerState, winner_player_id: int) -> void:
	## Prompt the opponent to choose a rank-up monster from their monster
	## deck: any candidate of the next rank (AT-4.1.1.1, a 7-card monster
	## deck may hold two). If none can be played, the opponent loses
	## immediately (5.15.1.2.1) — at an All Together table it only retreats,
	## already done, and nobody loses (_cannot_rank_up).
	if opponent.monster_deck.is_empty():
		_cannot_rank_up(state, winner_player_id)
		return

	var next_rank: int = opponent.current_monster.get("rank", 1) + 1
	var valid_indices := rules_engine.get_rank_up_candidates(opponent)

	if valid_indices.is_empty():
		# No valid rank-up targets — opponent loses
		_cannot_rank_up(state, winner_player_id)
		return

	# Request player selection via the input layer (UI/RPC/bot or test script)
	var prompt := PromptText.of("STR_AH_CHOOSE_RANKUP_FMT", [next_rank])
	var monsters: Array[Dictionary] = []
	monsters.assign(opponent.monster_deck)
	# Not redundant: SignalPlayerInput's override is a coroutine.
	@warning_ignore("redundant_await")
	var chosen_index: int = await input.choose_rankup(opponent.player_id, monsters, valid_indices, prompt)

	if chosen_index >= 0 and chosen_index < opponent.monster_deck.size():
		var m: Dictionary = opponent.monster_deck[chosen_index]
		var old_monster: Dictionary = opponent.current_monster
		# The rank-up is a play (5.11.2, Q288): it fires <Enter> and the
		# "when your monster card is played" watchers
		# (hunterdurbin/godzilla-sim-issue-tracker#35 row 14).
		# Rage carries over on counter rank-up — the start-phase reset on the
		# countered player's next turn handles the decrease (and lets watchers
		# like EBP04-089, which gate to "<Your Turn>", claim the markers).
		if not enter_zone.play_monster(opponent.player_id, m, EnterZone.MonsterSource.MONSTER_DECK):
			# No monster card can be played on top (<Overlord>): 5.15.1.2.1.
			_cannot_rank_up(state, winner_player_id)
			return
		events.monster_countered.emit(opponent.player_id, old_monster, m)
	else:
		# Opponent loses - can't find valid rank-up monster
		_cannot_rank_up(state, winner_player_id)


func _cannot_rank_up(state: GameState, winner_player_id: int) -> void:
	## The countered monster cannot rank up (rank IV, an <Overlord> with its
	## abilities, no next-rank card, a trait mismatch). At Head-to-head its
	## opponent wins through countering (5.15.1.2.1). At an All Together table
	## it only retreats (5.15.1.1, done before the rank-up) and the game goes
	## on (AT-5.4.5, AT-5.4.5.1; hunterdurbin/godzilla-sim-issue-tracker#211
	## rows 10, 11).
	if state.is_all_together():
		return
	state.game_over.emit(winner_player_id, "STR_LOG_REASON_COUNTER_VICTORY")
