extends CardEffect

## ESD04-004: Destoroyah Perfect Form - Monster Rank 4 (Blue)
## <Enter> You may discard 1 strategy card from your hand. If you do, reduce
## your opponent's <Rage> by 1.
## <Dominate> If you have a strategy card named "Godzilla vs. Destoroyah" in
## play, increase your total counter power by +10,000. (Active if this card
## is in the same zone as or a zone ahead of your opponent's monster card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Q700 "Q: In abilities like "By discarding a card from your hand" or
##   "By reducing 【Rage】," is it mandatory to discard a card or reduce 【Rage】?
##   A: No, it is not mandatory. For effects phrased as "By doing [X], do [Y]"
##   (Optional replacement effects), you can choose not to do [X]. In that
##   case, [Y] is not executed." Q701 "Q: When resolving an effect that says
##   “by doing X, do Y,” can you choose to discard more cards or reduce more
##   Rage than specified? A: No, you may not."
## Interactions: EBP01-062 / EBP01-065 / EBP04-083 (Godzilla vs. Destoroyah)
## Implementation notes: "In play" for a strategy card = a strategy zone.
##   <Dominate> = ctx.is_dominate() (own monster zone >= opponent's).


const GVD_NAME := "Godzilla vs. Destoroyah"


func get_bot_tags() -> Array[String]:
	return ["boosts_cp", "weakens_opponent"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS, CardEnums.EffectCategory.ACTIVATED]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	return opponent_rage_reducible_now(owner, opponent, effect_handler) \
			and owner.hand.any(CardUtils.is_strategy)


func bot_wants_hand_card(owner: PlayerState, opponent: PlayerState, _card: Dictionary, prompt: String, effect_handler: EffectHandler = null) -> bool:
	# Keep the card while the Rage reduction it pays for would take nothing.
	return prompt != "STR_EFF_ESD04_004_PROMPT" or opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_enter(ctx: EffectContext) -> void:
	var selected := await ctx.effect_handler.select_hand_card(
		ctx.owner.player_id,
		CardUtils.is_strategy,
		"STR_EFF_ESD04_004_PROMPT",
		true)
	if not selected.is_empty():
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)


func get_counter_power_modifier(ctx: EffectContext) -> int:
	if not ctx.is_dominate():
		return 0
	for sz_card in ctx.owner.strategy_zones:
		if not sz_card.is_empty() and sz_card.get("name", "") == GVD_NAME:
			return 10000
	return 0
