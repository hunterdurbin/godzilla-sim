extends CardEffect

## EBP01-061: Scale Attack - Strategy Rank 1 (Blue)
## If your opponent has 5 or more <Rage> , reduce their <Rage> by 3.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The reduction resolves on our turn (a strategy card, played by the turn
	## player, 8.3.1): what it can take now.
	return opponent.rage >= 5 and opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_enter(ctx: EffectContext) -> void:
	if ctx.opponent.rage >= 5:
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 3)
