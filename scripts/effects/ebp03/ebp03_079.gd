extends CardEffect
# Godzilla Captured! (Strategy R7)
# Set your opponent’s <Rage> to 0.
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: 5.19.3 "set to 0" = decrease by the difference from the Rage when
#   it is first applied (set_rage_to_zero): a Rage floor stops it.
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The reduction resolves on our turn (a strategy card, played by the turn
	## player, 8.3.1): what it can take now.
	return opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_enter(ctx: EffectContext) -> void:
	# Rule 5.19.3 set to 0: a decrease by the difference (floors apply).
	ctx.effect_handler.set_rage_to_zero(ctx.opponent.player_id)
