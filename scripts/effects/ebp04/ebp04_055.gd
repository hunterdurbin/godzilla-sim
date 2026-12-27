extends CardEffect
## EBP04-055: Void Ghidorah - Battle Rank 1 (Green)
## <Enter> You may <Destroy> 4 of your other green battle cards in your zones. If you do
## not, <Destroy> this card.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Q596 "Q: Is this effect mandatory? A: Yes." — the ability always
##   resolves: declining the "may" ("破壊してよい。そうしないなら") destroys this card,
##   so one of the two always happens. Q532 (3 or fewer other green cards → this card
##   is destroyed).
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


## Option B is the refusal of the "may" (EffectHandler.select_choice).
const DECLINE := 1


func on_enter(ctx: EffectContext) -> void:
	var my_zone: int = find_zone_of_card(ctx)

	# Count eligible green battle cards (excluding self)
	var green_zones: Array[int] = ctx.owner.get_battle_card_zone_indices_matching(
		func(c: Dictionary) -> bool:
			return CardUtils.is_battle(c) and CardUtils.has_color(c, CardEnums.CardColor.GREEN))
	green_zones.erase(my_zone)

	if green_zones.size() < 4:
		# Can't pay cost, destroy self
		if my_zone >= 0:
			await ctx.effect_handler.destroy_zones(ctx.owner, [my_zone])
		return

	var options: Array[String] = [
		tr("STR_EFF_EBP04_055_CHOICE_A"),
		tr("STR_EFF_EBP04_055_CHOICE_B"),
	]
	var chosen: int = await ctx.effect_handler.select_choice(
		ctx.owner.player_id, options, tr("STR_EFF_EBP04_055_PROMPT"), [], DECLINE,
		[{}, {"destroys_self": true}])

	if chosen == 1:
		if my_zone >= 0:
			await ctx.effect_handler.destroy_zones(ctx.owner, [my_zone])
		return

	# Player must choose 4 green zones to destroy
	var to_destroy: Array[int] = []
	var remaining_green: Array[int] = green_zones.duplicate()

	for _i in range(4):
		if remaining_green.is_empty():
			break
		var picked: int = await ctx.effect_handler.select_zone_target(
			ctx.owner.player_id, ctx.owner.player_id, remaining_green,
			tr("STR_EFF_DESTROY_GREEN_REMAINING_FMT") % (4 - to_destroy.size()))
		if picked < 0:
			break
		to_destroy.append(picked)
		remaining_green.erase(picked)

	if to_destroy.size() == 4:
		await ctx.effect_handler.destroy_zones(ctx.owner, to_destroy)
	else:
		# Didn't pay full cost, destroy self
		if my_zone >= 0:
			await ctx.effect_handler.destroy_zones(ctx.owner, [my_zone])
