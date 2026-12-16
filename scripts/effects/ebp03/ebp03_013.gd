extends CardEffect

## EBP03-013: Godzilla(1995) - Monster Rank 4 (Blue)
## <Enter> For the rest of the game, you have 3 strategy card zones.
## (It remains 3 even if this leaves play.)
## <Opponent's Turn> At the beginning of the counter phase, if there are no cards in
## your strategy zones, you lose the game.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: All Together ruling (scripts/cards/all_together/ledger.md;
## hunterdurbin/godzilla-sim-issue-tracker#211 row 18): the turn player wins
## instead, one winner. At Head-to-head that is the opponent.


func get_bot_tags() -> Array[String]:
	return ["plays_other_cards"]


func on_enter(ctx: EffectContext) -> void:
	# 3 strategy zones for the rest of the game (never shrinks back)
	ctx.effect_handler.ensure_strategy_zone_count(ctx.owner, 3)


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": false}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	# Check if any strategy cards are in play
	var has_strategy: bool = false
	for sz_card in ctx.owner.strategy_zones:
		if not sz_card.is_empty():
			has_strategy = true
			break

	if not has_strategy:
		# You lose the game: the turn player wins (it is an opponent's turn).
		ctx.game_state.game_over.emit(ctx.turn_player_id, "STR_LOG_REASON_NO_STRATEGIES")
