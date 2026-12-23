extends CardEffect

## EBP05-035: Super X3 - Battle Rank 5 (Blue)
## <Enter> You may place 1 「Operation Freezing Maser!」 from your hand
## underneath this card.
## At the beginning of your counter phase, if there are cards underneath this
## card, you may send all of them to your discard pile. If you do, decrease
## your opponent's <Rage> by 3.
##
## Tested: Yes
## Known issues: None
## Edge cases: Any card under it counts (e.g. one it was played on top of);
##   the Rage decrease follows even when the opponent has less than 3 Rage.
## Rules: Q766 "Q: When is “at the start of the Counter Phase”? A: This timing
##   is after all Main Phase actions are completed and before battle begins in
##   the Counter Phase." Q784 "Q: Can Rage become a negative value when
##   reduced? A: No, it does not. If 【Rage】 is 0, reducing it has no effect."
## Interactions: EBP05-057 Operation Freezing Maser!
## Implementation notes: None


const FREEZING_MASER := "Operation Freezing Maser!"


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.hand.any(_is_freezing_maser)


func bot_can_fulfill_on_phase_start(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The -3 resolves on our turn (the start of our counter phase): what it
	## can take now.
	return opponent_rage_reducible_now(owner, opponent, effect_handler)


func get_bot_choice(owner: PlayerState, opponent: PlayerState, _card: Dictionary, options: Array[String], prompt: String, effect_handler: EffectHandler = null) -> int:
	# Yes / No: spend the cards under it only when the decrease would lower
	# the opponent's Rage — not prevented, not held at a floor.
	if options.size() != 2 or prompt != tr("STR_EFF_EBP05_035_CONFIRM"):
		return -1
	return 0 if opponent_rage_reducible_now(owner, opponent, effect_handler) else 1


func on_enter(ctx: EffectContext) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return
	var maser: Dictionary = await ctx.effect_handler.take_hand_card(
		ctx.owner.player_id, _is_freezing_maser, tr("STR_EFF_EBP05_035_PLACE"), true)
	if not maser.is_empty():
		ctx.effect_handler.place_card_under_zone(ctx.owner, maser, zone_idx)


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0 or ctx.effect_handler.get_cards_under_top(ctx.owner, zone_idx).is_empty():
		return
	var choice: int = await ctx.effect_handler.select_choice(
		ctx.owner.player_id, [tr("STR_EFF_BTN_YES"), tr("STR_EFF_BTN_NO")],
		tr("STR_EFF_EBP05_035_CONFIRM"))
	if choice != 0:
		return
	if ctx.effect_handler.send_cards_under_top_to_discard(ctx.owner, zone_idx).is_empty():
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 3)


static func _is_freezing_maser(card: Dictionary) -> bool:
	return card.get("name", "") == FREEZING_MASER
