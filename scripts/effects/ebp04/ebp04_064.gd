extends CardEffect
## EBP04-064: Jet Jaguar(2021) - Battle Rank 6 (Green)
## At the beginning of your counter phase, if you have 10 or more green battle cards in
## your discard pile, you may <Destroy> this card. If you do, reduce your opponent’s
## <Rage> by 3.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_phase_start(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	return _has_ten_green_battle_cards(owner) \
			and opponent_rage_reducible_now(owner, opponent, effect_handler)


func get_bot_choice(owner: PlayerState, opponent: PlayerState, _card: Dictionary, options: Array[String], prompt: String, effect_handler: EffectHandler = null) -> int:
	# Skip, over destroying this card for a Rage reduction that would take
	# nothing.
	if prompt != tr("STR_EFF_EBP04_064_PROMPT") or opponent_rage_reducible_now(owner, opponent, effect_handler):
		return -1
	return options.find(tr("STR_EFF_BTN_SKIP"))


static func _has_ten_green_battle_cards(owner: PlayerState) -> bool:
	return CardUtils.count(owner.discard_pile, _is_green_battle) >= 10


static func _is_green_battle(card: Dictionary) -> bool:
	return CardUtils.is_battle(card) and CardUtils.has_color(card, CardEnums.CardColor.GREEN)


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	# Only condition is 10+ green battle cards in discard. Opponent's current
	# rage isn't a gate — the player may still choose to destroy this even if
	# the rage reduction caps at 0.
	if not _has_ten_green_battle_cards(ctx.owner):
		return

	var selected := await ctx.effect_handler.select_choice(
		ctx.owner.player_id,
		[tr("STR_EFF_EBP04_064_CHOICE"), tr("STR_EFF_BTN_SKIP")],
		tr("STR_EFF_EBP04_064_PROMPT"), [], -1,
		[{"destroys_self": true, "reduces_opponent_rage": 3}, {}])
	if selected != 0:
		return

	var my_zone: int = find_zone_of_card(ctx)
	if my_zone >= 0:
		await ctx.effect_handler.destroy_zones(ctx.owner, [my_zone])
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 3)
