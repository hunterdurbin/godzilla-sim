extends CardEffect
## EBP04-045: Manda(2004) - Battle Rank 3 (Blue)
## When playing this card from your hand, you may discard 1 non-blue battle card from
## your hand to play this card with its rank reduced by 2. (After being played, this
## card is rank 3.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: apply_play_cost reports only whether the discard
##   was paid; the engine plays a declined card when its rank fits without
##   the -2 against the battle rank limit (at All Together the most advanced
##   opponent's zone, AT-5.3.2.1; hunterdurbin/godzilla-sim-issue-tracker#333).


func get_bot_tags() -> Array[String]:
	return ["zone_dependent"]


func get_play_rank_modifier_for_card(ctx: EffectContext, target_card: Dictionary) -> int:
	if target_card.get("id") != ctx.card_data.get("id"):
		return 0
	if not _hand_has_non_blue_battle(ctx.owner):
		return 0
	return -2


func apply_play_cost(ctx: EffectContext, _zone_index: int) -> bool:
	# 'May' cost: report paid / declined only. A declined play goes ahead
	# when rank 3 fits without the reduction (the engine's call:
	# hunterdurbin/godzilla-sim-issue-tracker#333). Prompt whenever a discard
	# is available, so the player can cycle.
	if not _hand_has_non_blue_battle(ctx.owner):
		return false
	var selected := await ctx.effect_handler.select_hand_card(
		ctx.owner.player_id,
		_is_non_blue_battle,
		tr("STR_EFF_EBP04_045_PROMPT"),
		true)
	return not selected.is_empty()


func _is_non_blue_battle(card: Dictionary) -> bool:
	if not CardUtils.is_battle(card):
		return false
	return not CardUtils.has_color(card, CardEnums.CardColor.BLUE)


func _hand_has_non_blue_battle(player: PlayerState) -> bool:
	for card in player.hand:
		if not CardUtils.is_battle(card):
			continue
		if not CardUtils.has_color(card, CardEnums.CardColor.BLUE):
			return true
	return false
