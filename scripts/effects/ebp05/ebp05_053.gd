extends CardEffect

## EBP05-053: Beat of Destruction - Strategy Rank 5 (Red)
## Reveal the rank IV card in your monster deck. If it has <Step 2> or
## <Overlord>, draw 1 card.
## <Opponent’s Turn> At the beginning of the counter phase, if your monster
## card is rank III or higher, has <《MINUS ZERO》>, and has 3 or more <Rage>,
## <Destroy> 1 of your opponent's battle cards.
##
## Tested: Yes
## Known issues: None
## Edge cases: No rank IV card left in the monster deck (already played) →
##   nothing is revealed and nothing is drawn. <Step 2> is the printed
##   invasion icon (GLOSSARY: a printed value, not effect text). The counter
##   phase condition is checked when the ability resolves, not gated at
##   collection (scripts/effects/README.md § Conditional phase-start
##   triggers); the destroy is mandatory (not "up to").
## Rules: <Overlord> (12.11). Effect draws go through EffectHandler.draw_cards.
##   Official Q&A: Q724 "Q: What happens to the revealed monster deck card? A:
##   After this effect resolves, it returns to its original hidden state (face
##   down)." Q725 "Q: If you are already at Rank IV and have no monster deck
##   card to reveal, can you draw a card? A: No, you may not."
## Interactions: EBP05-005 / EBP05-019 (<Overlord> rank IV MINUS ZERO).
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["draws_cards", "destroys_zone"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT, CardEnums.EffectCategory.ACTIVATED]


func on_enter(ctx: EffectContext) -> void:
	var rank_iv := _rank_iv(ctx.owner)
	if rank_iv.is_empty():
		return
	await ctx.effect_handler.reveal_cards(ctx.owner.player_id, [rank_iv], tr("STR_EFF_EBP05_053_REVEAL"))
	if _draws_for(rank_iv):
		ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)


func bot_can_fulfill_on_phase_start(owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return _destroy_condition(owner) and not opponent.get_battle_card_zone_indices().is_empty()


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": false}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	if not _destroy_condition(ctx.owner):
		return
	await ctx.effect_handler.destroy_zone_target(
		ctx.owner.player_id, ctx.opponent,
		func(_card: Dictionary) -> bool: return true,
		tr("STR_EFF_DESTROY_OPP_BATTLE"))


static func _destroy_condition(owner: PlayerState) -> bool:
	## The counter-phase destroy's condition: a rank III or higher monster
	## card with <《MINUS ZERO》> and 3 or more <Rage>.
	return owner.get_monster_rank() >= 3 and owner.rage >= 3 \
			and CardUtils.has_trait(owner.current_monster, CardEnums.CardTrait.MINUS_ZERO)


static func _rank_iv(owner: PlayerState) -> Dictionary:
	for card: Dictionary in owner.monster_deck:
		if int(card.get("rank", 0)) == 4:
			return card
	return {}


static func _draws_for(card: Dictionary) -> bool:
	## <Step 2> or <Overlord>; false for {} (no rank IV card).
	return int(card.get("invasion_icon", 0)) == 2 or CardUtils.is_overlord(card)
