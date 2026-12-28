extends CardEffect

## EBP02-071: Godzilla vs. King Ghidorah - Strategy Rank 4 (Green)
## Choose one of the following:
## ・ <Destroy> 3 of your opponent's rank 4 or lower battle cards.
## ・ <Awakening6> <Destroy> 2 of your opponent's rank 6 or lower battle cards.
## ・ <Awakening8> <Destroy> 1 of your opponent's battle cards.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: PICK_ANY (docs/adr/0011): at an All Together table
## each card destroyed may belong to any opponent in the pool (AT-6.2.3).


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_bot_destroy_max_rank(owner: PlayerState, _opponent: PlayerState) -> int:
	if owner.is_awakening(8):
		return -1
	elif owner.is_awakening(6):
		return 6
	return 4


func on_enter(ctx: EffectContext) -> void:
	var options: Array[String] = []
	var option_ids: Array[int] = []
	var facts: Array[Dictionary] = []

	# Option 0: Destroy 3 rank 4 or lower (if targets exist)
	var has_r4_targets: bool = _any_in_rank_range(ctx, 4)
	if has_r4_targets:
		options.append("STR_EFF_EBP02_071_CHOICE_A")
		option_ids.append(0)
		facts.append({"destroys": 3, "max_rank": 4})

	# Option 1: Awakening6 — Destroy 2 rank 6 or lower
	if ctx.is_awakening(6):
		var has_r6_targets: bool = _any_in_rank_range(ctx, 6)
		if has_r6_targets:
			options.append("STR_EFF_EBP02_071_CHOICE_B")
			option_ids.append(1)
			facts.append({"destroys": 2, "max_rank": 6})

	# Option 2: Awakening8 — Destroy 1 any battle card
	if ctx.is_awakening(8):
		var has_any_target: bool = ctx.opponents.any(
				func(opp: PlayerState) -> bool: return not opp.get_battle_card_zone_indices().is_empty())
		if has_any_target:
			options.append("STR_EFF_EBP02_071_CHOICE_C")
			option_ids.append(2)
			facts.append({"destroys": 1})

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
			await ctx.effect_handler.destroy_zone_targets_among(
				ctx.owner.player_id, ctx.opponents,
				func(card: Dictionary, pid: int) -> bool: return ctx.field_rank(card, pid) <= 4,
				3, PromptText.of("STR_EFF_DESTROY_OPP_RANK_LOWER_FMT", [4]))
		1:
			await ctx.effect_handler.destroy_zone_targets_among(
				ctx.owner.player_id, ctx.opponents,
				func(card: Dictionary, pid: int) -> bool: return ctx.field_rank(card, pid) <= 6,
				2, PromptText.of("STR_EFF_DESTROY_OPP_RANK_LOWER_FMT", [6]))
		2:
			await ctx.effect_handler.destroy_zone_target_among(
				ctx.owner.player_id, ctx.opponents,
				func(_card: Dictionary, _pid: int) -> bool: return true,
				"STR_EFF_DESTROY_OPP_BATTLE")


func _any_in_rank_range(ctx: EffectContext, max_rank: int) -> bool:
	## Whether any opponent in the pool has a battle card of rank max_rank or lower.
	return ctx.opponents.any(func(opp: PlayerState) -> bool:
		return not ctx.effect_handler.get_zones_in_rank_range(opp.player_id, -1, max_rank).is_empty())
