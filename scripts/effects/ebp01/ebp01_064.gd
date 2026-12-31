extends CardEffect

## EBP01-064: Godzilla vs. Megaguirus - Strategy Rank 5 (Blue)
## Choose one of the following:
## ・ <Destroy> 1 of your opponent’s rank 4 or lower battle cards.
## ・If you have 4 or more battle cards in your zones, choose 1 of your opponent’s zones
## and <Destroy> all battle cards in that zone and zones adjacent to it.
##
## Tested: Yes
## Known issues: None
## Edge cases: Choosing your opponent's zone 8 leaves the battle card in YOUR
##   zone 8 alone: the zones are adjacent (4.4.5.2), but only your
##   opponent's battle cards are destroyed.
## Rules: 4.4.5.2
## Interactions: None
## Implementation notes: Follows the JAPANESE text, which wins by default
##   (hunterdurbin/godzilla-sim#537, hunterdurbin/godzilla-sim-issue-tracker#485).
##   The printed English, "<Destroy> all battle cards in that zone and zones
##   adjacent to it", leaves out whose. Japanese:
##   「相手のエリア１つを指定し、そのエリアおよび隣接エリアにいる相手の交戦カードを
##   すべて<破壊>する。」 (the opponent's battle cards only).


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func on_enter(ctx: EffectContext) -> void:
	var options: Array[String] = []
	var option_ids: Array[int] = []
	var facts: Array[Dictionary] = []

	# Option 0: Destroy 1 rank 4 or lower (always available if targets exist)
	var has_r4_targets: bool = not ctx.effect_handler.get_zones_in_rank_range(
		ctx.opponent.player_id, -1, 4).is_empty()
	if has_r4_targets:
		options.append("STR_EFF_EBP01_064_CHOICE_A")
		option_ids.append(0)
		facts.append({"destroys": 1, "max_rank": 4})

	# Option 1: Destroy zone + adjacent (requires 4+ own battle cards)
	if ctx.owner.get_battle_card_zone_indices().size() >= 4:
		var has_opp_cards: bool = not ctx.opponent.get_battle_card_zone_indices().is_empty()
		if has_opp_cards:
			options.append("STR_EFF_EBP01_064_CHOICE_B")
			option_ids.append(1)
			facts.append({"destroys_all": true})

	if options.is_empty():
		return

	var chosen_id: int
	if options.size() == 1:
		chosen_id = option_ids[0]
	else:
		var chosen_idx: int = await ctx.effect_handler.select_choice(
			ctx.owner.player_id, options, "STR_EFF_CHOOSE_ONE", [], -1, facts)
		if chosen_idx < 0 or chosen_idx >= option_ids.size():
			chosen_id = option_ids[0]
		else:
			chosen_id = option_ids[chosen_idx]

	match chosen_id:
		0:
			await ctx.effect_handler.destroy_zone_target(
				ctx.owner.player_id, ctx.opponent,
				func(card: Dictionary) -> bool: return ctx.field_rank(card, ctx.opponent.player_id) <= 4,
				PromptText.of("STR_EFF_DESTROY_OPP_RANK_LOWER_FMT", [4]))
		1:
			var all_zones: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7]
			await ctx.effect_handler.destroy_zone_and_adjacent(
				ctx.owner.player_id, ctx.opponent, all_zones,
				"STR_EFF_EBP01_064_PROMPT", CardEnums.Whose.OPPONENTS)
