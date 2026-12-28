extends CardEffect

## EBP05-064: Operation Narukami - Strategy Rank 6 (Green)
## If your monster card invaded this turn, increase your monster card's
## <Rage> by 2.
## <Your Turn> If your monster card has <《Ghidorah》> or <《King Ghidorah》>,
## add +5,000 counter power to your total.
##
## Tested: Yes
## Known issues: None
## Edge cases: "Invaded this turn" is the Invade action
##   (PlayerState.has_invaded_this_turn), checked when it resolves. The
##   +5,000 is the total's ("Add to your total", GLOSSARY), read from your
##   topmost monster card's traits.
## Rules: Q791 "Q: For the condition "If your monster card invaded this turn,"
##   if it invaded 2 zones, is the effect also doubled? A: No, it is not."
## Interactions: Ghidorah / King Ghidorah monsters.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT, CardEnums.EffectCategory.CONTINUOUS]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.has_invaded_this_turn


func bot_can_fulfill_total_cp(owner: PlayerState, _opponent: PlayerState) -> bool:
	return _ghidorah_monster(owner)


func on_enter(ctx: EffectContext) -> void:
	if ctx.owner.has_invaded_this_turn:
		ctx.effect_handler.gain_rage(ctx.owner.player_id, 2, ctx.card_data.get("id", ""))


func get_total_cp_modifier(ctx: EffectContext) -> int:
	return 5000 if ctx.is_own_turn() and _ghidorah_monster(ctx.owner) else 0


static func _ghidorah_monster(owner: PlayerState) -> bool:
	return CardUtils.has_any_trait(owner.current_monster,
			[CardEnums.CardTrait.GHIDORAH, CardEnums.CardTrait.KING_GHIDORAH])
