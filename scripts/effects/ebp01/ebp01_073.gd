extends CardEffect

## EBP01-073: Godzilla Against Mechagodzilla - Battle Rank 7 (White)
## This card cannot be played if you have 7 or fewer monster cards in your discard pile.
## When your monster card invades, if there are no monster cards under this card,
## you may place 1 monster card from your discard pile under this card to set your
## opponent's <Rage> to 0.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: The play condition binds every play, an effect's too (the engine asks
##   can_be_played, EnterZone.rule_legal_zones). Q215: "Q: Even when played by
##   another effect or swapped with a card in hand, must this card still meet
##   its appearance conditions? A: Yes, it does." / 「他のカードの効果による
##   出現や「手札とエリアのカードを入れ替える」といった効果の場合でも、この
##   カードの条件を満たしていないと出現できないのですか？」「はい、そうです。」
##   JA card text: 「あなたの捨て札の怪獣カードが７枚以下ではこれは出現でき
##   ない。」 What an effect does instead: EC-2 (Engineered Future, esd05_005.gd)
##   and EC-3 (Crystal Prison, ebp05_058.gd), comprehensive_rules/edge-cases.md.
##   5.19.3 "set to 0" = decrease by the difference from the Rage when
##   it is first applied (set_rage_to_zero): a Rage floor stops it.
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_threat", "weakens_opponent"]


func bot_can_fulfill_on_invasion_observed(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## "If there are no monster cards under this card" is not checked: it is
	## about the card in play, and the hint scores playing it.
	return CardUtils.count_monsters_in_discard(owner.discard_pile) > 0 \
			and opponent_rage_reducible_now(owner, opponent, effect_handler)


func can_be_played(ctx: EffectContext) -> bool:
	# Cannot be played if 7 or fewer monster cards in discard pile (need 8+)
	return CardUtils.count_monsters_in_discard(ctx.owner.discard_pile) > 7


const ON_INVASION_OBSERVED_ABILITIES := [{"own_turn": true}]
func on_invasion_observed(ctx: EffectContext, _invading_player_id: int, _from_zone: int, _to_zone: int) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return

	# Check if there are already monster cards under this card
	var stack: Array = ctx.owner.get_zone_stack(zone_idx)
	for i in range(1, stack.size()):
		if CardUtils.is_monster(stack[i]):
			return # Already has a monster under it

	# Search discard for a monster card to place under
	var selected := await ctx.effect_handler.search_discard(
		ctx.owner.player_id,
		func(card: Dictionary) -> bool:
			return CardUtils.is_monster(card),
		tr("STR_EFF_EBP01_073_PROMPT")
	)
	if selected.is_empty():
		return

	# Place under this card
	ctx.effect_handler.place_card_under_zone(ctx.owner, selected, zone_idx)

	# Rule 5.19.3 set to 0: a decrease by the difference (floors apply).
	ctx.effect_handler.set_rage_to_zero(ctx.opponent.player_id)
