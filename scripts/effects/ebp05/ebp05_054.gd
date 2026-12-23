extends CardEffect

## EBP05-054: Eye of the King of the Monsters - Strategy Rank 5 (Red)
## Each player returns all cards in their hand to their deck and shuffles
## it. Then, your opponent draws until they have 3 cards in their hand.
##
## Tested: Yes
## Known issues: None
## Edge cases: Returning the hand is not a discard (no discard watchers).
##   Your own hand stays empty. The opponent's draw is an effect draw by a
##   strategy card (EffectHandler.draw_cards: EBP05-046 watches battle card
##   draws only).
## Rules: 5.20.1.1 "Then," — rule actions are performed when the effect
##   reaches it (EffectHandler.reach_then).
##   Official Q&A: Q726 "Q: Is it only your opponent who draws? A: Yes. Your
##   hand becomes 0 cards."
## Interactions: EBP05-046 (on_opponent_draw, battle card effects only).
## Implementation notes: The turn player's
##   hand goes first; nothing can trigger between the two returns.


func get_bot_tags() -> Array[String]:
	return ["disrupts_hand"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func on_enter(ctx: EffectContext) -> void:
	var handler := ctx.effect_handler
	handler.shuffle_hand_into_deck(ctx.owner.player_id)
	handler.shuffle_hand_into_deck(ctx.opponent.player_id)
	handler.reach_then()
	var to_draw: int = 3 - ctx.opponent.hand.size()
	if to_draw > 0:
		handler.draw_cards(ctx.opponent.player_id, to_draw)
