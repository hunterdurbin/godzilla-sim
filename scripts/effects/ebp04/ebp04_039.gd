extends CardEffect
## EBP04-039: Zilla - Battle Rank 4 (Red)
## <Opponent’s Turn> Whenever one of your non-red battle cards is <Destroy>, move this
## card to a zone adjacent to your monster card.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Q561 (Opponent's Turn = active only on the opponent's turn, "own_turn": false); Q525 (moving onto a battle card destroys it);
##   Q596 "Q: Is this effect mandatory? A: Yes." — the zone prompt offers no skip;
##   Q524 "Since this effect is mandatory, you move it as much as possible. However,
##   if your monster card is in Zone 1 and this card is in Zone 2, moving to an
##   adjacent zone is impossible, so nothing happens." — its own zone is never a
##   destination, and with no other adjacent zone there is no prompt.
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["zone_dependent"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


# <Opponent's Turn>: the ability only triggers on the opponent's turn.
const ON_ALLY_ZONE_CARD_DESTROYED_ABILITIES := [{"own_turn": false}]
func on_ally_zone_card_destroyed(ctx: EffectContext, destroyed_card: Dictionary, _zone_idx: int) -> void:
	# Destroyed card must be a non-red battle card (not this card itself)
	if not CardUtils.is_battle(destroyed_card):
		return
	if CardUtils.has_color(destroyed_card, CardEnums.CardColor.RED):
		return

	# Find where this card currently is
	var self_zone := find_zone_of_card(ctx)
	if self_zone < 0:
		return

	# Find zones adjacent to own monster
	var monster_idx: int = ctx.owner.monster_zone - 1
	var adjacent := get_adjacent_zones(monster_idx)
	var valid_targets: Array[int] = []
	for zi in adjacent:
		if zi != self_zone:
			valid_targets.append(zi)

	# Q524: staying put is no "move"; no other adjacent zone → nothing happens.
	if valid_targets.is_empty():
		return

	# Q596: mandatory — the prompt cannot be declined.
	var chosen: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, valid_targets,
		tr("STR_EFF_EBP04_039_PROMPT"))
	if chosen < 0:
		return

	ctx.effect_handler.move_zone_stack(ctx.owner, self_zone, chosen)
