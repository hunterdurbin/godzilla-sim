extends CardEffect

## EBP05-059: Persistent Threat - Strategy Rank 5 (Blue)
## <Opponent's Turn> When a battle card with <《Destoroyah》> is discarded from
## your hand by your opponent's effect, you may play it. (Its rank can be
## ignored.)
##
## Tested: Yes
## Known issues: None
## Edge cases: One ability per discarded card; it plays the card from the
##   discard pile into a zone you choose (an effect play: rank never
##   applies), or you decline. A card no longer in the discard pile when it
##   resolves is not played.
## Rules: "By your opponent's effect" — "caused_by_opponent" in
##   ON_HAND_CARD_DISCARDED_ABILITIES: the Gain Rage action or the invasion
##   cost (no effect) never count.
##   Official Q&A: Q801 "Q: If this card is discarded by an opponent’s effect,
##   who activates its effect? A: You do."
## Interactions: Destoroyah battle cards (EBP05-037 and the like).
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["plays_from_discard"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


const ON_HAND_CARD_DISCARDED_ABILITIES := [
	{"own_turn": false, "card_type": "battle", "subject_trait": CardEnums.CardTrait.DESTOROYAH,
		"caused_by_opponent": true},
]
func on_hand_card_discarded(ctx: EffectContext, discarded_card: Dictionary) -> void:
	if not discarded_card in ctx.owner.discard_pile:
		return
	await ctx.effect_handler.play_from_discard_or_skip(ctx.owner.player_id, discarded_card,
			PromptText.of("STR_EFF_EBP05_059_PROMPT_FMT", [PromptText.card(discarded_card)]))
