extends CardEffect
## EBP04-004: Godzilla(2004) - Monster Rank 3 (Red)
## <Enter> If you have a rank 1 strategy card in play, increase this card’s <Rage> by 2.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_threat"]


func on_enter(ctx: EffectContext) -> void:
	if not ctx.owner.has_strategy_in_play_matching(
			func(c: Dictionary) -> bool: return c.get("rank", 99) == 1):
		return
	ctx.effect_handler.gain_rage(ctx.owner.player_id, 2, ctx.card_data.get("id", ""))
