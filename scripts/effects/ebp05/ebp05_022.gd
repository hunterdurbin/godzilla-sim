extends CardEffect

## EBP05-022: RESTRICTED ZONE GINZA, TOKYO - Battle Rank 2 (Red)
## If you have a strategy card with a trait in play, increase your total
## counter power by +4,000.
##
## Tested: Yes
## Known issues: None
## Edge cases: The bonus is the total's, not this card's counter power (a 0
##   counter power card): doubling, "this card's counter power" reads and not
##   engaging leave it alone. Only your own strategy cards count.
## Rules: Q781 "Q: Do multiple abilities that increase the total Counter Power
##   stack? A: Yes." Q790 "Q: If multiple referenced cards exist, does the
##   effect apply multiple times (e.g., double or triple)? A: No, it does not.
##   It only checks whether the condition is met or not."
## Interactions: Heat Ray (EBP05-066) and the other MINUS ZERO strategy cards
##   carry a trait.
## Implementation notes: get_total_cp_modifier
##   on a zone card (EffectQueries.get_zone_total_cp_modifiers).


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func bot_can_fulfill_total_cp(owner: PlayerState, _opponent: PlayerState) -> bool:
	return _has_traited_strategy(owner)


func get_total_cp_modifier(ctx: EffectContext) -> int:
	return 4000 if _has_traited_strategy(ctx.owner) else 0


static func _has_traited_strategy(owner: PlayerState) -> bool:
	for sz_card in owner.strategy_zones:
		if sz_card is Dictionary and not sz_card.is_empty() and not (sz_card.get("traits", []) as Array).is_empty():
			return true
	return false
