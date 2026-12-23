extends CardEffect

## EBP05-033: Little Godzilla - Battle Rank 4 (Blue)
## <Evolution7> <《Godzilla Jr.》> (At the beginning of your main phase, you
## may play a rank 7 or lower <《Godzilla Jr.》> battle card from your deck by
## placing it on top of this card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Evolve (5.17) is a play from the deck (Q176), engine-run by
##   perform_evolution from the card's evolution_rank / evolution_trait.
##   Official Q&A: Q793: <Evolution> is a play from the deck at the start of
##   your Main Phase. Q794: stacked cards' Counter Power is not added
##   together: only the top card is in the zone. Q795: you may choose not to
##   evolve. Q796: with no suitable target left, nothing happens: shuffle the
##   deck and continue. Q797: when an evolved card's <Enter> and another
##   <Evolution> are both waiting, you choose the order. Q798: you may choose
##   not to find a valid card in the deck.
## Interactions: EBP05-031 Baby Godzilla hosts it; EBP05-039 Godzilla Jr.
##   destroys every opponent strategy card with a card under it.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["evolution"]


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.MAIN, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return
	await ctx.effect_handler.perform_evolution(ctx.owner.player_id, zone_idx)
