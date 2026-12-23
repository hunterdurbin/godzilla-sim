extends CardEffect

## EBP01-045: Meganula - Battle Rank 2 (Blue)
## <Enter> If this card is in the same column as your opponent's monster card and you
## have 2 or more battle cards in your zones, reduce your opponent's <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["column_dependent_monster", "weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The reduction resolves on our turn (<Enter>): what it can take now.
	if not opponent_rage_reducible_now(owner, opponent, effect_handler):
		return false
	return owner.count_battle_cards_matching(CardUtils.is_battle) >= 2


func on_enter(ctx: EffectContext) -> void:
	if not is_in_opponent_monster_column(ctx):
		return

	if ctx.owner.get_battle_card_zone_indices().size() < 2:
		return

	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
