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
	## The -1 would lower the opponent's Rage now (it resolves on our turn):
	## it is neither prevented (EBP03-004) nor held at a Rage floor
	## (EBP05-005; 5.19.2.1: 'If, for any reason, this value can only be
	## decreased down to a certain value, the value is decreased until it
	## reaches that value.') — EffectHandler.get_reducible_rage, the cap
	## RageMover applies.
	if effect_handler == null:
		return opponent.has_rage()
	return effect_handler.get_reducible_rage(opponent.player_id, owner.player_id) > 0


func on_enter(ctx: EffectContext) -> void:
	var selected := await ctx.effect_handler.select_hand_card(
		ctx.owner.player_id,
		func(card): return CardUtils.is_strategy(card),
		tr("STR_EFF_EBP03_034_PROMPT"),
		true
	)
	if selected.is_empty():
		return

	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)
