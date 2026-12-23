extends CardEffect

## EBP05-027: Godzilla(2026) - Battle Rank 5 (Red)
## <Enter> If your monster card invaded this turn, increase your monster
## card's <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: "Invaded this turn" is the main-phase invade action
##   (PlayerState.has_invaded_this_turn, as EBP01-012).
## Rules: Q791 "Q: For the condition "If your monster card invaded this turn,"
##   if it invaded 2 zones, is the effect also doubled? A: No, it is not."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_threat"]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.has_invaded_this_turn


func on_enter(ctx: EffectContext) -> void:
	if not ctx.owner.has_invaded_this_turn:
		return
	ctx.effect_handler.gain_rage(ctx.owner.player_id, 1, ctx.card_data.get("id", ""))
