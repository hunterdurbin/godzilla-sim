extends CardEffect
# Jet Jaguar(1973) (Battle R5)
# <Enter> You may discard 1 strategy card from your hand. If you do, reduce your
# opponent’s <Rage> by 1.
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: 5.19.2.1 (Rage floor caps the reduction; bot hint)
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The -1 resolves on our turn (<Enter>), and only once we pay its cost: a
	## strategy card from our hand to discard.
	return owner.hand.any(CardUtils.is_strategy) \
			and opponent_rage_reducible_now(owner, opponent, effect_handler)


func bot_wants_hand_card(owner: PlayerState, opponent: PlayerState, _card: Dictionary, prompt: String, effect_handler: EffectHandler = null) -> bool:
	# Keep the card while the Rage reduction it pays for would take nothing.
	return prompt != tr("STR_EFF_EBP03_034_PROMPT") or opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_enter(ctx: EffectContext) -> void:
	var selected := await ctx.effect_handler.select_hand_card(
		ctx.owner.player_id,
		func(card): return CardUtils.is_strategy(card),
		tr("STR_EFF_EBP03_034_PROMPT"),
		true
	)
	if selected.is_empty():
		return

	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
