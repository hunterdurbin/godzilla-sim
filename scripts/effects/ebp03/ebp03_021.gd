extends CardEffect
# Rainbow Mothra R3
# <Enter> Return 1 strategy card with <Base> from your discard pile to your hand.
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: "Return 1 strategy card" (JA 「手札に戻す」) has no optional wording — the discard pick offers no skip.
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["draws_cards"]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	for card in owner.discard_pile:
		if CardUtils.is_strategy(card) and card.get("is_base", false):
			return true
	return false


func on_enter(ctx: EffectContext) -> void:
	var selected := await ctx.effect_handler.search_discard(
		ctx.owner.player_id,
		func(card): return CardUtils.is_strategy(card) and card.get("is_base", false),
		tr("STR_EFF_EBP03_021_PROMPT"),
		false  # mandatory: no optional wording
	)
	if not selected.is_empty():
		ctx.effect_handler.return_discard_to_hand(ctx.owner.player_id, selected)
