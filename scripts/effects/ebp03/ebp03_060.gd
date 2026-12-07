extends CardEffect
# Mothra(imago)(1961) (Battle R5)
# <Revenge> Reduce your opponent’s <Rage> by 1. (Activates when destroyed by a card
# effect or monster card movement.)
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: None
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_revenge(_owner: PlayerState, opponent: PlayerState) -> bool:
	## The printed Rage, not EffectHandler.get_reducible_rage: the Rage floor
	## (EBP05-005) and reduction prevention (EBP03-004) are both <Opponent's
	## Turn> abilities, active on our turn when this is scored but off on
	## their owner's turn, when this card is usually destroyed and the
	## <Revenge> resolves — a current-state read points the wrong way
	## (hunterdurbin/godzilla-sim-issue-tracker#92).
	return opponent.has_rage()


func on_revenge(ctx: EffectContext) -> void:
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)
