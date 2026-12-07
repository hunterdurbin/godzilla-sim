extends CardEffect

## EBP02-073: Bloody Chainsaw - Strategy Rank 6 (Green)
## <Your Turn> Whenever you play a battle card, <Destroy> all of your opponent's
## rank 6 or lower battle cards in the same column as that battle card.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: 4.4.5.4 same column (Q305); Q327: "This icon indicates that the
##   ability is active only during your turn."
## Interactions: None
## Implementation notes: get_bot_battle_play_destroys tells the bot's zone
##   picker what a battle card played in each zone would destroy.


const TRIGGER_FILTERS = {
	"on_battle_card_played": {"own_turn": true},
}


func get_bot_tags() -> Array[String]:
	return ["destroys_zone", "column_dependent_battle"]


func get_bot_destroy_max_rank(_owner: PlayerState, _opponent: PlayerState) -> int:
	return 6


func get_bot_battle_play_destroys(_owner: PlayerState, opponent: PlayerState, zone_idx: int, effect_handler = null) -> int:
	# What on_battle_card_played would destroy for a card played in zone_idx.
	if effect_handler == null:
		return 0
	return _destroyed_zones(opponent, zone_idx, effect_handler).size()


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


func on_battle_card_played(ctx: EffectContext, zone_index: int, _played_from_deck: bool = false) -> void:
	var zones_to_destroy := _destroyed_zones(ctx.opponent, zone_index, ctx.effect_handler)
	if not zones_to_destroy.is_empty():
		await ctx.effect_handler.destroy_zones(ctx.opponent, zones_to_destroy)


func _destroyed_zones(opponent: PlayerState, zone_index: int, effect_handler: EffectHandler) -> Array[int]:
	## The opponent's zones holding a rank 6 or lower (field rank) battle card
	## in the same column as own zone `zone_index` (4.4.5.4).
	var out: Array[int] = []
	for opp_zi in get_opponent_column_zones_with_cards(opponent, zone_index):
		var opp_card := opponent.get_zone_top_card(opp_zi)
		if effect_handler.get_effective_field_rank(opp_card, opponent.player_id) <= 6:
			out.append(opp_zi)
	return out
