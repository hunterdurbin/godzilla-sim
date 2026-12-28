extends CardEffect

## EBP01-042: Godzilla(2000) - Monster Rank 3 (Blue)
## <Enter> If you have 5 or more monster cards in your discard pile, you may discard
## 1 card from your hand to reduce your opponent's <Rage> by 1.
## If you have 5 or more monster cards in your discard pile, this card gains
## +10,000 threat level.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_threat", "weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	if not opponent_rage_reducible_now(owner, opponent, effect_handler):
		return false
	var monster_count: int = 0
	for card in owner.discard_pile:
		if CardUtils.is_monster(card):
			monster_count += 1
			if monster_count >= 5:
				return true
	return false


func bot_can_fulfill_threat_level(owner: PlayerState, _opponent: PlayerState) -> bool:
	var monster_count: int = 0
	for card in owner.discard_pile:
		if CardUtils.is_monster(card):
			monster_count += 1
			if monster_count >= 5:
				return true
	return false


func bot_wants_hand_card(owner: PlayerState, opponent: PlayerState, _card: Dictionary, prompt: String, effect_handler: EffectHandler = null) -> bool:
	# Keep the card while the Rage reduction it pays for would take nothing.
	return prompt != tr("STR_EFF_EBP01_042_PROMPT") or opponent_rage_reducible_now(owner, opponent, effect_handler)


func on_enter(ctx: EffectContext) -> void:
	if CardUtils.count_monsters_in_discard(ctx.owner.discard_pile) < 5:
		return

	var discarded := await ctx.effect_handler.select_hand_card(
		ctx.owner.player_id,
		func(_card: Dictionary) -> bool: return true,
		tr("STR_EFF_EBP01_042_PROMPT"),
		true # allow_skip
	)
	if not discarded.is_empty():
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)


func get_threat_level_modifier(ctx: EffectContext) -> int:
	if CardUtils.count_monsters_in_discard(ctx.owner.discard_pile) >= 5:
		return 10000
	return 0
