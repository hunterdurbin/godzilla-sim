extends CardEffect

## Test-only battle-card effect carrying only the "column_dependent_battle"
## bot tag, with no zone counter-power bonus: the zone picker reaches its
## generic column_dependent_battle branch (EBP05-044 Godzilla Tower answers
## through get_bot_zone_cp_bonus first).


func get_bot_tags() -> Array[String]:
	return ["column_dependent_battle"]
