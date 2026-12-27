class_name PlayActions
extends ActionResolver

## Main-phase card plays: battle cards, strategies, rage gain, monster plays
## (normal / burst / alternate-cost), and effect-driven monster plays.


func play_battle_card(hand_index: int, zone_index: int, state: GameState) -> void:
	## The Play action. Signals: GameEvents.play_cancelled when `zone_index`
	## is not a zone the card may enter (the card stays in the hand), or when
	## the optional cost is declined and the card's rank needs its reduction;
	## else passive_applied per rank modifier the play used
	## (read while the card is still in the hand, as RulesEngine offered it).
	var player := state.get_current_player()
	var hand_card: Dictionary = player.hand[hand_index]
	if not EnterZone.is_rule_legal(queries, player, hand_card, zone_index, false):
		# The host refuses this in validate_action; a local submit is not
		# validated (10.5.2.1.2, hunterdurbin/godzilla-sim-issue-tracker#381).
		push_warning("[PlayActions] %s may not be played into zone index %d" % [hand_card.get("id", "?"), zone_index])
		_cancel(player.player_id)
		return

	# An optional play cost (ESC01-001: discard a <Godzilla> card for -4)
	# reports only paid / declined; a declined one still plays the card when
	# its rank fits without its own reduction
	# (hunterdurbin/godzilla-sim-issue-tracker#333). Both that fit and the
	# passive terms are read now, while the card is still in the hand as
	# RulesEngine offered it: the card's own modifier and the other cards'
	# can depend on the hand (EBP04-045 reads it for a discard).
	var rank_terms := _play_passive_terms(player.player_id, hand_card, zone_index)
	var has_cost: bool = registry.has_trigger(hand_card, "apply_play_cost")
	var fits_unpaid: bool = has_cost and RulesEngine.battle_rank_fits_without_own_reduction(
			queries, player, hand_card, zone_index)
	# Played unpaid, the card's own reduction decided nothing.
	var unpaid_terms: Array = _without_own_term(rank_terms, player.player_id, hand_card) \
			if fits_unpaid else []
	var card: Dictionary = player.remove_hand_card_at(hand_index)
	# The play's entry comes first: its cost and the Overload at placement
	# nest under it (CauseScope.announce_action;
	# hunterdurbin/godzilla-sim-issue-tracker#123 row 27).
	effect_handler.log_scope.announce_action(enter_zone.played_battle_token(player.player_id, card, zone_index))

	var paid: bool = not has_cost or await mover.apply_play_cost(player.player_id, card, zone_index)
	if not paid and not fits_unpaid:
		# Declined, and the rank needs the reduction: restore card to hand
		player.insert_into_hand(mini(hand_index, player.hand.size()), card)
		effect_handler.log_scope.cancel_action()
		_cancel(player.player_id)
		return

	check_timing.note_passive_terms(rank_terms if paid else unpaid_terms)
	# Rule legality was checked above; the enter-zone operation does the rest:
	# stack-on-play or Overload (11.5), placement, the log line, and the
	# leave-play / <Enter> / "when played" entries.
	enter_zone.enter(player.player_id, card, zone_index, EnterZone.Source.HAND, false)


func _cancel(player_id: int) -> void:
	## A Play action called off before anything moved: its log line, then
	## GameEvents.play_cancelled (the board restores the dragged card).
	if effect_handler:
		effect_handler.log_message.emit(GameLog.play_cancelled(player_id))
	events.play_cancelled.emit(player_id)


func play_strategy_card(hand_index: int, state: GameState, strategy_index: int = -1) -> void:
	## The Activate action; legality was decided when RulesEngine offered it.
	## `strategy_index` is the strategy zone the player indicated (10.5.2.1.3,
	## hunterdurbin/godzilla-sim-issue-tracker#189); -1 = the first empty one.
	## Signals: GameEvents.passive_applied per rank modifier the play used.
	var player := state.get_current_player()
	if strategy_index >= 0 and strategy_index not in player.get_empty_strategy_zone_indices():
		# The host refuses this in validate_action; a local submit is not
		# validated, so keep the card out of limbo.
		push_warning("[PlayActions] strategy zone %d is not free; using the first empty one" % strategy_index)
		strategy_index = -1
	check_timing.note_passive_terms(_play_passive_terms(player.player_id, player.hand[hand_index], -1))
	var card: Dictionary = player.remove_hand_card_at(hand_index)
	enter_zone.play_strategy(player.player_id, card, EnterZone.Source.HAND, false, strategy_index)


func _play_passive_terms(player_id: int, card: Dictionary, zone_index: int) -> Array:
	## EffectQueries.get_play_passive_terms, or none when nothing listens.
	if not check_timing.passives_watched():
		return []
	return queries.get_play_passive_terms(player_id, card, zone_index)


func _without_own_term(terms: Array, player_id: int, card: Dictionary) -> Array:
	## `terms` less the card's own play-rank reduction
	## (EffectQueries.get_own_play_rank_modifier): its breakdown entry comes
	## first among the card's own terms (a zone-modifier term follows it).
	## A card that ignores its rank has only that term, and keeps it.
	if terms.is_empty() or queries.get_own_play_rank_modifier(player_id, card) == 0 \
			or queries.ignores_play_rank(player_id, card):
		return terms
	var own_id := ModifierBreakdown.template_id(card)
	var kept := terms.duplicate()
	for i in range(kept.size()):
		if str((kept[i] as Dictionary).get("source", "")) == own_id:
			kept.remove_at(i)
			break
	return kept


func gain_rage(hand_index: int, state: GameState) -> void:
	var player := state.get_current_player()
	var card: Dictionary = player.hand[hand_index]
	mover.discard_from_hand(player.player_id, [card], CardMover.DiscardCause.GAIN_RAGE)
	rage_mover.increase(player.player_id, 1, RageMover.Cause.GAIN_RAGE_ACTION, card.get("id", ""))


func play_monster(hand_index: int, state: GameState) -> void:
	## The Play Monster action. It owns the once-per-turn flag, the +1 Rage,
	## Burst detection and the alternate cost; EnterZone.play_monster does
	## the play itself (hunterdurbin/godzilla-sim-issue-tracker#35 row 16).
	## RulesEngine never offers it onto an <Overlord>; should one slip past
	## validation, it is cancelled before anything changes.
	var player := state.get_current_player()
	if not EnterZone.can_play_monster_on_top(player, queries):
		_cancel(player.player_id)
		return
	var card: Dictionary = player.remove_hand_card_at(hand_index)
	var old_monster: Dictionary = player.current_monster

	# Alternate play cost (e.g. EBP04-012): execute cost before committing, allow cancel
	var rank_mismatch: bool = card.get("rank", 0) != old_monster.get("rank", 0)
	if rank_mismatch and effect_handler and registry.has_trigger(card, "apply_play_cost"):
		# The play's entry comes first, its alternate cost under it (row 27):
		# a paid cost makes it a normal play.
		effect_handler.log_scope.announce_action(GameLog.played_monster(player.player_id, card.get("id", ""), player.rage))
		var cost_ok: bool = await mover.apply_play_cost(player.player_id, card, -1)
		if not cost_ok:
			# Cost declined — restore card to hand
			player.insert_into_hand(hand_index, card)
			effect_handler.log_scope.cancel_action()
			_cancel(player.player_id)
			return
		rank_mismatch = false  # Not a burst play — cost was paid

	# Detect Burst play: card rank doesn't match current monster rank
	if rank_mismatch:
		player.pre_burst_monster = old_monster
		player.burst_monster = card

	player.has_played_monster_this_turn = true
	enter_zone.play_monster(player.player_id, card, EnterZone.MonsterSource.HAND)
	# 8.5.1.1: the +1 comes once the played card is the invading monster, so
	# its own "whenever this card's <Rage> is increased" abilities see it.
	# Q657 "Q: I played this card from my hand and my 【Rage】 increased by 1.
	# Does that 【Rage】 also activate this card's effect? A: Yes, it activates."
	# Q655/Q774: a monster card played via 【Burst】 gains the 1 Rage too: "Yes,
	# you will."
	rage_mover.increase(player.player_id, 1, RageMover.Cause.MONSTER_PLAY, card.get("id", ""))


func play_monster_from_effect(_state: GameState, player_id: int, monster_card: Dictionary) -> void:
	## Play a monster card from the monster deck without rage increase. Does
	## NOT set `has_played_monster_this_turn` — effect-driven plays don't
	## consume the player's once-per-turn monster-play action.
	## Used by strategy effects like EBP03-074 (A Journey of 130 Million Years).
	## A Burst card it covers is still discarded at the end phase (12.5.2.1).
	## Nothing is played on top of an <Overlord> (EnterZone.play_monster).
	enter_zone.play_monster(player_id, monster_card, EnterZone.MonsterSource.MONSTER_DECK)
