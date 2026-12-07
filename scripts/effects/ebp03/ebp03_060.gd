extends CardEffect
# Mothra(imago)(1961) (Battle R5)
# <Revenge> Reduce your opponent’s <Rage> by 1. (Activates when destroyed by a card
# effect or monster card movement.)
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: 5.19.2.1 (Rage floor caps the reduction; bot hint)
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_revenge(owner: PlayerState, opponent: PlayerState, effect_handler = null) -> bool:
	## The -1 would lower the opponent's Rage: it is neither prevented
	## (EBP03-004) nor held at a Rage floor (EBP05-005; 5.19.2.1: 'If, for
	## any reason, this value can only be decreased down to a certain value,
	## the value is decreased until it reaches that value.') —
	## EffectHandler.get_reducible_rage, the cap RageMover applies.
	## <Revenge> resolves later (maybe on the other turn): today's floor and
	## prevention are only the best estimate.
	if effect_handler == null:
		return opponent.has_rage()
	return effect_handler.get_reducible_rage(opponent.player_id, owner.player_id) > 0


func on_revenge(ctx: EffectContext) -> void:
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)
