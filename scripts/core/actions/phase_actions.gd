class_name PhaseActions
extends ActionResolver

## Automated phase steps: start-phase draw / strategy discard / rage reset,
## end-phase burst discard / advance / hand refill.


func execute_start_phase_draw(state: GameState) -> void:
	## Draw as many cards as the opponent's monster rank (7.2.2) — at All
	## Together the highest among the opponents' (AT-5.3.1;
	## RulesEngine.start_phase_draw_count). Settles one rule DRAW
	## (ChangeFinish, ADR 0013): logged (GameLog.cards_drawn), flown (deck →
	## hand) and announced (GameEvents.cards_drawn, the count drawn); a rule's
	## draw reports to no draw watcher. Nothing drawn (deck and discard pile
	## empty) settles nothing.
	var player := state.get_current_player()
	_settle_rule_draw(player.player_id, player.draw_cards(RulesEngine.start_phase_draw_count(state, player.player_id)))


func _settle_rule_draw(player_id: int, drawn: Array[Dictionary]) -> void:
	## The start-phase draw's and the end-phase refill's finish: one rule
	## DRAW change, none for an empty draw.
	if not drawn.is_empty():
		var effect_draw := false  # a rule's draw (7.2.2, 7.5.4): no draw watcher sees it
		change_finish.settle(ChangeFinish.Change.draw(player_id, drawn, effect_draw))


func execute_start_phase_discard(state: GameState) -> void:
	var player := state.get_current_player()

	# Clear strategy cards placed before this turn
	# Collect indices to discard first, then process (replacement effects handled by helper)
	var indices_to_discard: Array[int] = []
	for i in range(player.strategy_zones.size()):
		if not player.strategy_zones[i].is_empty():
			if player.strategy_zone_turn_placed[i] < state.turn_number:
				# Base strategies are exempt from start phase discard (12.9.2 / 7.2.3)
				if queries.is_base_strategy(player.strategy_zones[i]):
					continue
				# Cards with custom anti-discard rule text (e.g. EBP04-089) are also exempt
				if queries.prevents_self_start_phase_discard(player.player_id, player.strategy_zones[i]):
					continue
				indices_to_discard.append(i)

	if not indices_to_discard.is_empty():
		var cleared: Array = []
		# The cleared cards fly together, one group (CardFlight
		# CAUSE_STRATEGY_CLEAR; hunterdurbin/godzilla-sim-issue-tracker#239 row 10).
		var group := CardFlight.new_group(events)
		for i in indices_to_discard:
			# Start phase discard (7.2.3) is a rule action, not <Destroy> — bypass protection.
			var card := await destruction.discard_strategy_from_zone(player.player_id, i, true,
					CardFlight.CAUSE_STRATEGY_CLEAR, group)
			if not card.is_empty():
				cleared.append(card)
		if not cleared.is_empty():
			events.strategy_cleared.emit(player.player_id, cleared)


func execute_start_phase_reset(state: GameState) -> void:
	var player := state.get_current_player()

	# Rage back to 0 unless an effect intercepts (EBP04-010); decrease
	# watchers (EBP04-089) see the drop.
	await rage_mover.reset(player.player_id)

	# Reset per-turn flags
	player.has_invaded_this_turn = false
	player.has_played_monster_this_turn = false
	player.invasion_zones_crossed = 0

	# Clear destroyed-this-turn tracking for both players
	for p in state.players:
		p.cards_destroyed_this_turn.clear()


func execute_end_phase_burst_discard(state: GameState) -> void:
	## Burst (12.5.2): at the beginning of the end phase the Burst card goes
	## from the invading monster to the discard pile — 12.5.2.1: "Even if
	## this card is not the topmost card at the beginning of the end phase
	## for any reason, the card is still sent to the discard pile." Only when
	## it is still on top does the monster card under it become the invading
	## monster again; neither case is a play, so nothing enters (12.5.3,
	## Q107: "No, it does not.")
	## (hunterdurbin/godzilla-sim-issue-tracker#35 row 15). Q769: "Q: If a
	## monster card is played via 【Burst】 and then returns to the original
	## monster during the End Phase, does the returned monster's 【Enter】 ability
	## activate again? A: No, it does not." (same as Q107). Q770 "Q: Can a card
	## with 【Burst】 be played normally instead of using Burst? A: Yes. If you do,
	## it is not returned during the End Phase." (A normal play never sets
	## `burst_monster`, PlayActions.play_monster.) Settles one PILE
	## change (ChangeFinish, ADR 0013): logged (GameLog.burst_discarded) and
	## flown from the monster to the discard pile (CardFlight
	## CAUSE_BURST_DISCARD); then its on_burst_discard resolves on the spot
	## (TriggerDispatcher.trigger_burst_discard: no change report, it awaits).
	var player := state.get_current_player()
	if player.burst_monster.is_empty():
		return
	var burst_card: Dictionary = player.burst_monster
	var pre_burst: Dictionary = player.pre_burst_monster
	player.burst_monster = {}
	player.pre_burst_monster = {}
	if player.current_monster == burst_card:
		player.remove_from_monster_stack(pre_burst)
		player.set_current_monster(pre_burst)
	elif not player.remove_from_monster_stack(burst_card):
		return  # an effect already moved it out of the invading monster
	player.add_to_discard(burst_card)
	change_finish.settle(ChangeFinish.Change.pile([burst_card], LogPlace.location(player.player_id,
			LogPlace.AREA_MONSTER), LogPlace.location(player.player_id, LogPlace.AREA_DISCARD),
			CardFlight.CAUSE_BURST_DISCARD, GameLog.burst_discarded(player.player_id, burst_card.get("id", ""))))
	await dispatcher.trigger_burst_discard(player.player_id, burst_card)


func execute_end_phase_advance(state: GameState) -> void:
	## Advance monster (7.5.2) and check crush rule.
	## Extra advance from effects (e.g. EBP02-056 SpaceGodzilla R4) adds additional zones.
	## The abilities the movement triggers enter standby and resolve at the
	## 7.5.3 check timing, after the whole advance.
	var player := state.get_current_player()
	# At zone 8 the 7.5.2 advance moves nothing (MonsterMover.advance): no
	# advance for a block to stop, so no stop line.
	if player.monster_zone >= 8:
		return

	# Blocked from advancing (e.g. Biollante Rose Form): the blocking card is
	# noted and logged (CheckTiming.note_passive_stopped advance_block).
	var blocker := queries.monster_advance_blocker(player.player_id)
	if not blocker.is_empty():
		effect_handler.check_timing.note_passive_stopped(player.player_id, blocker,
				GameEvents.PASSIVE_ADVANCE_BLOCK)
		return

	var extra: int = queries.get_extra_end_phase_advance(player.player_id)
	var total_advance: int = 1 + extra
	var from_invasion := false  # the 7.5.2 advance is not an invasion
	monster_mover.advance(player.player_id, total_advance, from_invasion)


func execute_end_phase_draw(state: GameState) -> void:
	## Draw up to 5 cards (7.5.4) — at All Together up to the monster's zone
	## in zones 6–8 (AT-5.3.3; RulesEngine.end_phase_hand_size): one rule
	## DRAW settled, as the start-phase draw's (`_settle_rule_draw`).
	var player := state.get_current_player()
	var hand_size := RulesEngine.end_phase_hand_size(state, player.player_id)
	# Skip silently if hand is already at the cap — no draw would happen anyway,
	# so the "draw blocked" log line would just be noise.
	if player.hand.size() >= hand_size:
		return
	var blocker := queries.opponent_end_phase_draw_blocker(player.player_id)
	if not blocker.is_empty():
		effect_handler.log_message.emit(GameLog.end_phase_draw_blocked(str(blocker.get("id", ""))))
		return
	_settle_rule_draw(player.player_id, player.draw_up_to(hand_size))
