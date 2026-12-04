extends CardEffect

## EBP05-030: Godzilla(2023) - Battle Rank 7 (Red)
## If you have 0 cards in your hand, this card gains +10,000 counter power.
## When this card would be <Destroy>, place it on the bottom of your deck
## instead.
## <Dominate> You may play this card from your hand with its rank reduced by
## 1. (Active if your monster card is in the same zone as or ahead of your
## opponent's monster card. After being played, this card is rank 7.)
##
## Tested: Yes
## Known issues: None
## Edge cases: The replacement applies to every destroy (effect, Crush,
##   Overload); the cards under it still go to the discard pile.
## Rules: Replacement effect (10.2.1.3), engine-applied
##   (DestructionEngine._applies_destroy_replacement).
## Interactions: Same replacement as ESC01-004.
## Implementation notes: No official EBP05 rulings yet.


const HAND_CP_PREVIEW := true


func get_bot_tags() -> Array[String]:
	return ["boosts_cp", "heals_deck", "wants_empty_hand"]


func bot_can_fulfill_counter_power(owner: PlayerState, _opponent: PlayerState) -> bool:
	return owner.hand.is_empty()


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 10000 if ctx.owner.hand.is_empty() else 0


func on_would_be_destroyed(_ctx: EffectContext) -> bool:
	return true


func get_play_rank_modifier_for_card(ctx: EffectContext, target_card: Dictionary) -> int:
	if target_card.get("id") != ctx.card_data.get("id"):
		return 0
	return -1 if ctx.is_dominate() else 0
