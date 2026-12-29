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
##   says "All green battle cards", not "your" (Q741). At an
##   All Together table that is every opponent's zone 8: geometry is
##   pairwise (hunterdurbin/godzilla-sim-issue-tracker#211 row 9) and the
##   continuous effect applies to every opponent (row 13).
## Rules: 4.4.5.2 (your zone 8 and your opponent's zone 8 are adjacent),
##   which beats the older ruling Q128 (ADR 0010): "Q: Are the opponent's zones considered as adjacent zones? A: No, they
##   are not. However, zone 8 is adjacent to the opponent's side, so a
##   Monster Card in zone 8 can reach the opponent's zones by advancing."
##   Official Q&A: Q741 "Q: When this card is in Zone 8, do green battle cards
##   in your opponent's Zone 8 also gain Counter Power? A: Yes, they do." Q805
##   "Q: What exactly are “all adjacent zones”? A: For example, if this card
##   is in Zone 8, it refers to both Zones 3 and 7. If it is in Zone 1, it
##   refers only to Zone 2."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_field_cp_modifiers(ctx: EffectContext) -> Dictionary:
	var mods := {}
	var my_zone := find_zone_of_card(ctx)
	if my_zone < 0 or not ctx.is_awakening(4):
		return mods
	# The opponent asked about (EffectQueries asks each in turn, row 13):
	# from zone 8 this reaches that opponent's zone 8 (pairwise, row 9).
	for ref in get_adjacent_zone_refs(ctx.owner.player_id, my_zone, [ctx.opponent.player_id] as Array[int]):
		var top := ctx.game_state.players[ref.x].get_zone_top_card(ref.y)
		if CardUtils.is_battle(top) and CardUtils.has_color(top, CardEnums.CardColor.GREEN):
			mods[ref] = 3000
	return mods
