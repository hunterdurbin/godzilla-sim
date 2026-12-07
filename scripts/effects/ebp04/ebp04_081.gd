extends CardEffect
## EBP04-081: Entangling Fear - Strategy Rank 3 (Blue)
## <Your Turn> Your monster card cannot advance nor invade.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return []


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


const CAN_MONSTER_ADVANCE_ABILITIES := [{"own_turn": true}]
func can_monster_advance(_ctx: EffectContext) -> bool:
	return false


const CAN_MONSTER_INVADE_ABILITIES := [{"own_turn": true}]
func can_monster_invade(_ctx: EffectContext) -> bool:
	return false
