extends CardEffect

## EBP05-025: Godzilla(1972) - Battle Rank 4 (Red)
## At the beginning of your counter phase, you may send the top card of your
## deck to your discard pile. If you sent a card with <Step 2>, place it
## underneath this card.
## If there is a card underneath this card, this card gains +5,000 counter
## power.
##
## Tested: Yes
## Known issues: None
## Edge cases: Any card under it counts (e.g. one it was played on top of).
## Rules: <Step 2> is an invasion icon of 2 (2.8).
##   Official Q&A: Q766 "Q: When is “at the start of the Counter Phase”? A:
##   This timing is after all Main Phase actions are completed and before
##   battle begins in the Counter Phase." Q786 "Q: An ability requires me to
##   discard the top X cards of my deck, but there are not enough cards to
##   fulfill this condition. In this situation, is a new deck formed from the
##   discard pile? A: No. Discard as many cards as you can from your deck and
##   the ability is resolved." Q790 "Q: If multiple referenced cards exist,
##   does the effect apply multiple times (e.g., double or triple)? A: No, it
##   does not. It only checks whether the condition is met or not."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["mill_self", "boosts_cp"]


func bot_can_fulfill_on_phase_start(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	# Read for a copy not yet in play (nothing underneath): the bot mills
	# only while a <Step 2> card is left (get_bot_choice).
	return _deck_has_step_2(owner)


func get_bot_choice(owner: PlayerState, _opponent: PlayerState, card: Dictionary, options: Array[String], prompt: String, _effect_handler: EffectHandler = null) -> int:
	# Yes / No: mill only while it can still pay — nothing underneath yet
	# (a second card adds no counter power) and a <Step 2> card left in the
	# deck (own deck contents are fair knowledge; their order is not).
	if options.size() != 2 or prompt != tr("STR_EFF_EBP05_025_CONFIRM"):
		return -1
	for i in range(8):
		if owner.get_zone_top_card(i).get("id", "") == card.get("id", "") \
				and owner.get_zone_stack(i).size() > 1:
			return 1
	return 0 if _deck_has_step_2(owner) else 1


static func _deck_has_step_2(owner: PlayerState) -> bool:
	for deck_card in owner.main_deck:
		if int(deck_card.get("invasion_icon", 0)) == 2:
			return true
	return false


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	if ctx.owner.main_deck.is_empty():
		return
	var choice: int = await ctx.effect_handler.select_choice(
		ctx.owner.player_id, [tr("STR_EFF_BTN_YES"), tr("STR_EFF_BTN_NO")],
		tr("STR_EFF_EBP05_025_CONFIRM"))
	if choice != 0:
		return
	var sent: Dictionary = await ctx.mill_one()
	if int(sent.get("invasion_icon", 0)) != 2:
		return
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx >= 0:
		ctx.effect_handler.place_card_under_zone(ctx.owner, sent, zone_idx)


func get_counter_power_modifier(ctx: EffectContext) -> int:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return 0
	return 5000 if not ctx.effect_handler.get_cards_under_top(ctx.owner, zone_idx).is_empty() else 0
