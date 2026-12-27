extends CardEffect

## EBP02-012: Godzilla(2016) Frozen - Battle Rank 4 (Red)
## If this card is in zone 8, whenever your strategy cards would be discarded from
## the strategy zone, you may place them under this card instead.
## <Awakening4> At the beginning of your main phase, if there are 2 or more cards
## under this card, counter your opponent's monster card.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["zone_dependent"]


func get_bot_preferred_zones() -> Array[int]:
	return [7]  # zone 8 (0-indexed)


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS, CardEnums.EffectCategory.REPLACEMENT]


func can_intercept_strategy_discard(ctx: EffectContext) -> bool:
	# Only intercepts if this card is in zone 8 (index 7)
	var zone_idx := find_zone_of_card(ctx)
	return zone_idx == 7


func should_intercept_strategy_discard(ctx: EffectContext, discarded_card: Dictionary) -> bool:
	# "May" — prompt the controller to place the strategy under this card or
	# let it go to discard.
	var card_name: String = ctx.card_data.get("name", "card")
	var strategy_name: String = discarded_card.get("name", "card")
	var chosen: int = await ctx.effect_handler.select_choice(
		ctx.owner.player_id,
		[tr("STR_EFF_BTN_YES"), tr("STR_EFF_BTN_NO")],
		tr("STR_EFF_EBP02_012_PROMPT_FMT") % [strategy_name, card_name], [], -1, [],
		[CardUtils.base_id(discarded_card), CardUtils.base_id(ctx.card_data)])
	return chosen == 0


const ON_PHASE_START_ABILITIES := [
	{"phase": CardEnums.GamePhase.MAIN, "own_turn": true, "awakening": 4},
]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	# Need 2+ cards under this card
	var zone_idx := find_zone_of_card(ctx)
	var stack_size: int = ctx.owner.get_zone_stack(zone_idx).size()
	if stack_size < 3: # 1 (self) + 2 (under)
		return
	# Force counter the opponent's monster; this card's controller counters
	# (counter points: hunterdurbin/godzilla-sim-issue-tracker#211 row 17).
	await ctx.effect_handler.force_counter(ctx.opponent.player_id, ctx.owner.player_id)
