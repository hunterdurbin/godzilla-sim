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
## Interactions: EBP05-031 Baby Godzilla hosts it; EBP05-039 Godzilla Jr.
##   destroys every opponent strategy card with a card under it.
## Implementation notes: No official EBP05 rulings yet.


const TRIGGER_FILTERS = {
	"on_phase_start": {"phase": CardEnums.GamePhase.MAIN, "own_turn": true},
}


func get_bot_tags() -> Array[String]:
	return ["evolution"]


func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return
	await ctx.effect_handler.perform_evolution(ctx.owner.player_id, zone_idx)
