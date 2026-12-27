extends CardEffect

## EBP02-042: Gigan(1972) - Monster Rank 2 (Green)
## <Enter> You may discard a card with <《King Ghidorah》> or <《Megalon》> from your hand
## to reduce your opponent's <Rage> by 2.
## At the beginning of your end phase, if your opponent's monster card is in zone 1–5,
## increase this card's <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_threat", "weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## Only once we pay its cost: a matching card from our hand to discard.
	return owner.hand.any(_is_discard_cost) \
			and opponent_rage_reducible_now(owner, opponent, effect_handler)


func bot_wants_hand_card(owner: PlayerState, opponent: PlayerState, _card: Dictionary, prompt: String, effect_handler: EffectHandler = null) -> bool:
	# Keep the card while the Rage reduction it pays for would take nothing.
	return prompt != tr("STR_EFF_EBP02_042_PROMPT") or opponent_rage_reducible_now(owner, opponent, effect_handler)


static func _is_discard_cost(card: Dictionary) -> bool:
	return CardUtils.has_any_trait(card, [CardEnums.CardTrait.KING_GHIDORAH, CardEnums.CardTrait.MEGALON])


func on_enter(ctx: EffectContext) -> void:
	var selected := await ctx.effect_handler.select_hand_card(
		ctx.owner.player_id,
		_is_discard_cost,
		tr("STR_EFF_EBP02_042_PROMPT"),
		true)

	if not selected.is_empty():
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 2)


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.END, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	if ctx.opponent.monster_zone <= 5:
		ctx.effect_handler.gain_rage(ctx.owner.player_id, 1, ctx.card_data.get("id", ""))
