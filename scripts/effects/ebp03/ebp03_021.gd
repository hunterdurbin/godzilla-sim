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
	return owner.discard_pile.any(
			func(c: Dictionary) -> bool: return CardUtils.is_strategy(c) and CardUtils.is_base(c))


func on_enter(ctx: EffectContext) -> void:
	var selected := await ctx.effect_handler.search_discard(
		ctx.owner.player_id,
		func(c: Dictionary) -> bool: return CardUtils.is_strategy(c) and CardUtils.is_base(c),
		tr("STR_EFF_EBP03_021_PROMPT"),
		false  # mandatory: no optional wording
	)
	if not selected.is_empty():
		ctx.effect_handler.return_discard_to_hand(ctx.owner.player_id, selected)
