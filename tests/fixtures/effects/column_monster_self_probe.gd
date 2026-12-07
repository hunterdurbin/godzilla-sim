extends CardEffect

## Test-only battle-card effect carrying only the
## "column_dependent_monster_self" bot tag: every printed carrier is a monster
## or strategy card, so this probe is what reaches the zone picker's branch.


func get_bot_tags() -> Array[String]:
	return ["column_dependent_monster_self"]
