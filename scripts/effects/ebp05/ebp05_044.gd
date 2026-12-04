extends CardEffect

## EBP05-044: Godzilla Tower - Battle Rank 4 (Green)
## This card cannot be moved. (It can still be destroyed.)
## If this card is in the same column as your opponent's monster card, this
## card gains +3,000 counter power.
## <Your Turn> Add the counter power of the nearest opponent's battle card in
## the same column as this card to this card's counter power.
##
## Tested: Yes
## Known issues: None
## Edge cases: The nearest opposing card is the one in the opponent's front
##   row (zones 6–8) when there is one, else the back-row one. Its counter
##   power is its current one, with every modifier.
## Rules: "Cannot be moved" is engine-enforced (can_be_moved: the Moves
##   refuse it).
## Interactions: EBP05-045 Gigan(1972) gains +3,000 with it in play.
## Implementation notes: No official EBP05 rulings yet. Only one side's
##   Tower is active at a time (<Your Turn>), so two Towers facing each
##   other never read each other's bonus.


func get_bot_tags() -> Array[String]:
	return ["boosts_cp", "column_dependent_monster", "column_dependent_battle"]


func can_be_moved(_ctx: EffectContext) -> bool:
	return false


func get_counter_power_modifier(ctx: EffectContext) -> int:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return 0
	var facing := get_opponent_column_zones(zone_idx)
	var bonus: int = 0
	if ctx.opponent.monster_zone - 1 in facing:
		bonus += 3000
	if ctx.is_own_turn():
		var nearest: int = -1
		for opp_zone in facing:
			# Higher indices are the opponent's front row: nearer.
			if ctx.opponent.zone_has_battle_card(opp_zone) and opp_zone > nearest:
				nearest = opp_zone
		if nearest >= 0:
			bonus += ctx.effect_handler.zone_counter_power(ctx.opponent.player_id, nearest)
	return bonus
