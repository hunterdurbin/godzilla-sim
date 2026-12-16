extends CardEffect

## EBP05-041: MOTHER - Battle Rank 1 (Green)
## <Awakening 4> All green battle cards in zones adjacent to this card gain
## +3,000 counter power. (Active if your monster card is in zone 4 or
## beyond.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Only the top card of each adjacent zone. In your zone 8 it
##   also boosts a green battle card in your opponent's zone 8: the text
##   says "All green battle cards", not "your" (maintainer, #193).
## Rules: 4.4.5.2 (your zone 8 and your opponent's zone 8 are adjacent),
##   which beats the older ruling Q128 (ADR 0010): "Q: Are the opponent's zones considered as adjacent zones? A: No, they
##   are not. However, zone 8 is adjacent to the opponent's side, so a
##   Monster Card in zone 8 can reach the opponent's zones by advancing."
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_field_cp_modifiers(ctx: EffectContext) -> Dictionary:
	var mods := {}
	var my_zone := find_zone_of_card(ctx)
	if my_zone < 0 or not ctx.is_awakening(4):
		return mods
	for ref in get_adjacent_zone_refs(ctx.owner.player_id, my_zone, ctx.game_state.seat_count()):
		var top := ctx.game_state.players[ref.x].get_zone_top_card(ref.y)
		if CardUtils.is_battle(top) and CardUtils.has_color(top, CardEnums.CardColor.GREEN):
			mods[ref] = 3000
	return mods
