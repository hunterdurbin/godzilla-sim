extends CardEffect
## EBP04-050: Battra(larva) - Battle Rank 6 (Blue)
## Whenever your monster card invades, if this card is in zone 8, choose one:
## ・Draw 1 card, then discard 1 card.
## ・Discard 1 card from your hand. If you do, reduce your opponent’s <Rage> by 1.
##
## Q582 (2026/07/04) [EBP04-025 : Godzilla Ultima] [EBP04-026 : SpaceGodzilla] [EBP04-050 : Battra(larva)] Q&A about cards
## Q: Does 【When Invading】 also trigger from advancement during the End Phase or from card effects?
## A: No, the effect does not activate. An invasion will always result in advancing.
##
## An invasion happens only in its controller's invasion step, so the printed
## text needs no <Your Turn> and the declaration carries no "own_turn" key
## (hunterdurbin/godzilla-sim-issue-tracker#117).
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Q582 (above): <When Invading> does not trigger from End Phase
##   advancement or card effects.
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent", "draws_cards"]


func bot_can_fulfill_on_invasion_observed(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## Either option will do: a card to draw (an empty deck is reshuffled from
	## the discard pile) or Rage to take. Zone 8 is not checked: the hint is
	## asked before a zone is picked.
	return not owner.main_deck.is_empty() or not owner.discard_pile.is_empty() \
			or opponent_rage_reducible_now(owner, opponent, effect_handler)


func get_bot_choice(owner: PlayerState, opponent: PlayerState, _card: Dictionary, options: Array[String], prompt: String, effect_handler: EffectHandler = null) -> int:
	# Draw, over discarding for a Rage reduction that would take nothing.
	if prompt != tr("STR_EFF_CHOOSE_ONE") or opponent_rage_reducible_now(owner, opponent, effect_handler):
		return -1
	return options.find(tr("STR_EFF_EBP04_050_CHOICE_A"))


# The owner check lives in "invaded_by_opponent": false.
const ON_INVASION_OBSERVED_ABILITIES := [{"invaded_by_opponent": false}]
func on_invasion_observed(ctx: EffectContext, _invading_player_id: int, _from_zone: int, _to_zone: int) -> void:
	var my_zone: int = find_zone_of_card(ctx)
	if my_zone != 7: # Must be zone 8 (index 7)
		return

	var options: Array[String] = [
		tr("STR_EFF_EBP04_050_CHOICE_A"),
		tr("STR_EFF_EBP04_050_CHOICE_B"),
	]
	var chosen: int = await ctx.effect_handler.select_choice(
		ctx.owner.player_id, options,
		tr("STR_EFF_CHOOSE_ONE"), [], -1, [{}, {"reduces_opponent_rage": 1}])

	match chosen:
		0:
			ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)
			await ctx.effect_handler.select_hand_card(
				ctx.owner.player_id,
				func(_card): return true,
				tr("STR_EFF_EBP04_050_HAND_DRAW"))
		1:
			var selected := await ctx.effect_handler.select_hand_card(
				ctx.owner.player_id,
				func(_card): return true,
				tr("STR_EFF_EBP04_050_HAND_RAGE"),
				true)
			if not selected.is_empty():
				ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
