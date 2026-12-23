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
##   Official Q&A: Q793 "Q: What is the 【Evolution】 icon? A: This icon
##   indicates that the card has the 【Evolution】 ability. 【Evolution】 allows
##   the card to become a stronger battle card over time. For example, with
##   【Evolution 5 (Mothra)】, at the start of your Main Phase, if this card is
##   in a zone, you may play a Rank 5 or lower “Mothra” battle card from your
##   deck on top of it." Q794 "Q: When cards are stacked by 【Evolution】, is
##   their Counter Power and so on added together? A: No, they do not. Only
##   the top-most card is present in the zone as a battle card." Q795 "Q: Can
##   you choose not to evolve at the start of the Main Phase? A: Yes, you
##   may." Q796 "Q: When searching the deck for the target of Evolution, what
##   happens when there are no suitable targets left? A: Nothing will happen.
##   Shuffle the deck and continue the game." Q797 "Q: At the start of the
##   Main Phase, if multiple battle cards with 【Evolution】 are resolved and
##   one evolves into a card with an 【Enter】 ability, in what order are that
##   【Enter】 effect and the other Evolution (B) resolved? A: You may resolve
##   them in any order you choose. For example, if the evolved card has a
##   “draw 1 card” 【Enter】 ability, you may resolve that first, or resolve
##   Evolution B first." Q798 "Q: If a valid card exists in the deck when
##   searching, can you choose not to find it? A: Yes, you may."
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
