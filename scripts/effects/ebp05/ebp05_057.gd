extends CardEffect

## EBP05-057: Operation Freezing Maser! - Strategy Rank 3 (Blue)
## Choose 1 of the following:
## • Choose 1 of your opponent's zones. <Destroy> all of your opponent's
##   rank 4 or lower battle cards in that zone and adjacent zones.
## • <Destroy> 1 of your opponent's battle cards with <《Destoroyah》>.
##
## Tested: Yes
## Known issues: None
## Edge cases: Either mode may be chosen even when it would destroy nothing.
##   The zone mode offers all 8 opponent zones; ranks are current field
##   ranks. The Destoroyah destroy is mandatory when one can be destroyed.
## Rules: 5.12.1.2 (the zone mode fixes its targets before destroying).
## Interactions: EBP05-035 places this card under itself from the hand;
##   Destoroyah battle cards.
## Implementation notes: No official EBP05 rulings yet.


const MAX_RANK := 4


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func get_bot_destroy_max_rank(_owner: PlayerState, _opponent: PlayerState) -> int:
	return MAX_RANK


func bot_can_fulfill_on_enter(_owner: PlayerState, opponent: PlayerState) -> bool:
	return opponent.has_battle_card_matching(func(card: Dictionary) -> bool:
		return int(card.get("rank", 0)) <= MAX_RANK \
			or CardUtils.has_trait(card, CardEnums.CardTrait.DESTOROYAH))


func on_enter(ctx: EffectContext) -> void:
	var handler := ctx.effect_handler
	var options: Array[String] = [tr("STR_EFF_EBP05_057_ZONE"), tr("STR_EFF_EBP05_057_DESTOROYAH")]
	var mode: int = await handler.select_choice(ctx.owner.player_id, options, tr("STR_EFF_EBP05_057_CHOICE"))
	if mode == 1:
		await handler.destroy_zone_target(
			ctx.owner.player_id, ctx.opponent,
			func(card: Dictionary) -> bool: return CardUtils.has_trait(card, CardEnums.CardTrait.DESTOROYAH),
			tr("STR_EFF_EBP05_057_DESTOROYAH_PROMPT"))
		return
	var all_zones: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7]
	await handler.destroy_zone_and_adjacent(
		ctx.owner.player_id, ctx.opponent, all_zones, tr("STR_EFF_EBP05_057_ZONE_PROMPT"), MAX_RANK)
