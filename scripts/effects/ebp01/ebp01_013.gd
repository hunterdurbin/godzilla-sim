extends CardEffect

## EBP01-013: Godzilla(Fest Godzilla) - Monster Rank 3 (Burst II)
## <Burst2> (You can play this card from rank II. If you do, send this card to your
## discard pile at the beginning of your next end phase.)
## <Enter> If you have 4 or more battle cards in your zones, reduce your opponent’s
## <Rage> by 1.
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
	## The reduction resolves on our turn (<Enter>): what it can take now.
	if not opponent_rage_reducible_now(owner, opponent, effect_handler):
		return false
	return owner.count_battle_cards_matching(CardUtils.is_battle) >= 4


func get_burst_rank() -> int:
	return 2


func on_enter(ctx: EffectContext) -> void:
	if ctx.owner.get_battle_card_zone_indices().size() >= 4:
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
