extends CardEffect

## EBP05-042: KIDS - Battle Rank 3 (Green)
## <Revenge> Return 1 other battle card with <《23rd century》> from your
## discard pile to your hand. (Activates when destroyed by a card effect or
## monster card movement. This card cannot be returned.)
## <Dominate> This card gains +3,000 counter power. (Active if your monster
## card is in the same zone as or ahead of your opponent's monster card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: The return is mandatory while another 23rd century battle card
##   is in the discard pile.
## Rules: <Revenge> (12.7) is engine-dispatched.
## Interactions: EBP05-016 plays <Revenge> battle cards from the discard pile.
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func bot_can_fulfill_counter_power(owner: PlayerState, opponent: PlayerState) -> bool:
	return owner.monster_zone >= opponent.monster_zone


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 3000 if ctx.is_dominate() else 0


func on_revenge(ctx: EffectContext) -> void:
	var self_id: String = ctx.card_data.get("id", "")
	var is_target := func(card: Dictionary) -> bool:
		return CardUtils.is_battle(card) and card.get("id", "") != self_id \
				and CardUtils.has_trait(card, CardEnums.CardTrait.TWENTY_THIRD_CENTURY)
	if not ctx.owner.discard_pile.any(is_target):
		return
	var selected := await ctx.effect_handler.search_discard(
		ctx.owner.player_id, is_target, tr("STR_EFF_EBP05_042_PROMPT"), false)
	if not selected.is_empty():
		ctx.effect_handler.return_discard_to_hand(ctx.owner.player_id, selected)
