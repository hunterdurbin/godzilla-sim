extends CardEffect

## EBP05-060: Familial Bond - Strategy Rank 7 (Blue)
## If your monster card is a rank IV card with <《Godzilla》>, you may play this
## card from your hand ignoring its rank.
## If there is a battle card with <《Baby Godzilla》>, <《Little Godzilla》> or
## <《Godzilla Jr.》> in your zones, add +10,000 counter power to your total.
## <Opponent's Turn> Your monster card with <《Godzilla》> loses its abilities.
##
## Tested: Yes
## Known issues: None
## Edge cases: The +10,000 is the total's ("Add to your total", GLOSSARY).
##   The loss applies to your topmost monster card while it has
##   <《Godzilla》>, on your opponent's turn only — where your rank-up
##   happens, so an <Overlord> that lost its abilities can be ranked up on.
## Rules: Lose abilities (GLOSSARY; hunterdurbin/godzilla-sim-issue-tracker#65
##   rows 1 and 12, provisional): all of its effect text counts as not
##   existing — automatic and continuous abilities and keywords (<Overlord>,
##   <Dominate>, <Revenge>); <Step N>, stats and traits stay. The engine
##   applies it (EffectQueries.has_abilities, ADR 0002).
##   Official Q&A: Q729 "Q: When a card “loses its abilities,” does it also
##   lose its printed Rank, Threat Level, Counter Power, 【Rage】, and so on? A:
##   No. The card's original values and its 【Rage】 are not lost." Q739 "Q:
##   After “loses its abilities” is applied, can the card be referenced as a
##   card with 【Dominate】 or other abilities? A: No, it cannot."
## Interactions: EBP05-005 / EBP05-019 (<Overlord> Godzilla monsters).
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


func can_play_ignoring_rank(ctx: EffectContext) -> bool:
	return CardUtils.rank_at_least(ctx.owner.current_monster, 4) \
			and CardUtils.has_trait(ctx.owner.current_monster, CardEnums.CardTrait.GODZILLA)


func bot_can_fulfill_total_cp(owner: PlayerState, _opponent: PlayerState) -> bool:
	return _has_offspring(owner)


func get_total_cp_modifier(ctx: EffectContext) -> int:
	return 10000 if _has_offspring(ctx.owner) else 0


func makes_lose_abilities(ctx: EffectContext, card: Dictionary) -> bool:
	return not ctx.is_own_turn() \
			and card.get("id", "") == ctx.owner.current_monster.get("id", "") \
			and CardUtils.has_trait(card, CardEnums.CardTrait.GODZILLA)


static func _has_offspring(owner: PlayerState) -> bool:
	return owner.has_battle_card_matching(func(c: Dictionary) -> bool:
		return CardUtils.has_any_trait(c, CardUtils.GODZILLA_OFFSPRING_TRAITS))
