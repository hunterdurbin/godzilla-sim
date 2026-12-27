extends CardEffect

## EBP03-029: Thousand-Year Dragon King Ghidorah - Monster Rank 4 (Green)
## <Your Turn> If there are 5 or more cards under this card, reduce the rank of all
## battle cards in your opponent’s zones by 3.
## <When Invading> If there are 7 or more cards under this card, choose one:
## ・ <Destroy> all battle cards of both players.
## ・Each player discards cards until they have 2 cards remaining in their hand.
## ・Reduce each player’s monster card’s <Rage> by 2.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: EACH (docs/adr/0011): "both players" / "each
## player" is you and every opponent in the pool (AT-6.2.1).


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent", "destroys_zone", "disrupts_hand"]


func bot_can_fulfill_on_when_invading(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.has_monster_stack(7)


func get_bot_choice(owner: PlayerState, opponent: PlayerState, _card: Dictionary, options: Array[String], prompt: String, effect_handler: EffectHandler = null) -> int:
	# While the Rage reduction would take nothing from the opponent: destroy
	# all battle cards unless we have more of them; else discard to 2 if we
	# lose no cards, or no more than the opponent does; else the Rage option,
	# which costs us only our own Rage. The hands are read after the invasion
	# cost is paid
	# (hunterdurbin/godzilla-sim-issue-tracker#309).
	if prompt != tr("STR_EFF_CHOOSE_ONE") or opponent_rage_reducible_now(owner, opponent, effect_handler):
		return -1
	if opponent.get_battle_card_zone_indices().size() >= owner.get_battle_card_zone_indices().size():
		return options.find(tr("STR_EFF_EBP03_029_CHOICE_A"))
	var own_loss: int = maxi(owner.hand.size() - 2, 0)
	var opponent_loss: int = maxi(opponent.hand.size() - 2, 0)
	if own_loss <= opponent_loss:
		return options.find(tr("STR_EFF_EBP03_029_CHOICE_B"))
	return options.find(tr("STR_EFF_EBP03_029_CHOICE_C"))


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS, CardEnums.EffectCategory.ACTIVATED]


func get_opponent_field_rank_modifier(ctx: EffectContext) -> int:
	if ctx.is_opponent_turn():
		return 0
	if not ctx.has_monster_stack(5):
		return 0
	return -3


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	if not ctx.has_monster_stack(7):
		return

	var options: Array[String] = [
		tr("STR_EFF_EBP03_029_CHOICE_A"),
		tr("STR_EFF_EBP03_029_CHOICE_B"),
		tr("STR_EFF_EBP03_029_CHOICE_C")
	]
	var chosen: int = await ctx.effect_handler.select_choice(
		ctx.owner.player_id, options, tr("STR_EFF_CHOOSE_ONE"), [], -1,
		[{"destroys_all": true}, {}, {"reduces_opponent_rage": 2}])

	match chosen:
		0:
			# Destroy all battle cards of both players
			for player in ctx.you_and_opponents():
				var zones_to_destroy: Array[int] = player.get_battle_card_zone_indices()
				if not zones_to_destroy.is_empty():
					await ctx.effect_handler.destroy_zones(player, zones_to_destroy)
		1:
			# Each player discards to 2
			for player in ctx.you_and_opponents():
				if player.hand.size() > 2:
					await ctx.effect_handler.discard_hand_to(player.player_id, 2)
		2:
			# Reduce each player's rage by 2
			for player in ctx.you_and_opponents():
				ctx.effect_handler.reduce_rage(player.player_id, 2)
