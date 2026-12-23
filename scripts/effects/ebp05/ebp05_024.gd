extends CardEffect

## EBP05-024: Anguirus(1972) - Battle Rank 3 (Red)
## Each time you play a battle card with <《Godzilla》>, look at the top 3
## cards of your deck. Place any number of them on top of your deck in any
## order, and send the rest to your discard pile.
##
## Tested: Yes
## Known issues: None
## Edge cases: Every play counts (hand, deck, discard pile, Evolve), but only
##   yours, and only a played card with <《Godzilla》>.
## Rules: Q752 "Q: If an effect requires looking at or revealing the top X
##   cards of the deck but there are not enough cards, do you reshuffle the
##   discard pile into a new deck? A: No. Look at as many cards as you can
##   from your deck and the ability is resolved."
## Interactions: None
## Implementation notes: The played card's
##   trait is checked at trigger time ("subject_trait" in ON_BATTLE_CARD_PLAYED_ABILITIES).


func get_bot_tags() -> Array[String]:
	return ["mill_self"]


const ON_BATTLE_CARD_PLAYED_ABILITIES := [
	{"played_by_opponent": false, "subject_trait": CardEnums.CardTrait.GODZILLA},
]
func on_battle_card_played(ctx: EffectContext, _zone_index: int, _played_from_deck: bool = false) -> void:
	await ctx.effect_handler.arrange_deck_top(ctx.owner.player_id, 3, tr("STR_EFF_EBP05_024_PROMPT"))
