extends CardEffect
# Mothra(imago)(1961) (Battle R5)
# <Revenge> Reduce your opponent’s <Rage> by 1. (Activates when destroyed by a card
# effect or monster card movement.)
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: Q449 (Revenge resolves on either turn; bot hint)
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_revenge(_owner: PlayerState, opponent: PlayerState) -> bool:
	## The printed Rage, not opponent_rage_reducible_now: the Rage floor
	## (EBP05-005) and reduction prevention (EBP03-004) are both <Opponent's
	## Turn> abilities, on during our turn (when this is scored) only. Q449
	## (What is 【Revenge】?): 'It can activate during either player’s turn,
	## but it must be destroyed by an effect or movement.' The KAIJU and HARD
	## sims resolve it about as often on each turn, and an own-turn crush
	## moves our monster, which can end EBP05-005's <Dominate>. A
	## current-state read would penalise the card for a floor that is often
	## off when it resolves (hunterdurbin/godzilla-sim-issue-tracker#92).
	return opponent.has_rage()


func on_revenge(ctx: EffectContext) -> void:
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)
