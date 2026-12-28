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
##   row (zones 6–8) when there is one, else the back-row one (Q720). Its
##   counter power is its current one, with every modifier (Q721).
## Rules: "Cannot be moved" is engine-enforced (can_be_moved: the Moves
##   refuse it).
##   Official Q&A: Q720 "Q: What exactly does “closest” mean? A: For example,
##   if this card is in Zone 8 and your opponent has battle cards in their
##   Zones 8 and 3, the battle card in your opponent's Zone 8 is the “closest”
##   battle card." Q721 "Q: If the Counter Power of the closest opponent's
##   battle card has been increased or decreased by an effect, is that
##   included? A: Yes, it is included. For example, if its original Counter
##   Power is 2000 and it has +3000 from an ability, its Counter Power is
##   “5000,” so this card gains “+5000” Counter Power." Q740 "Q: Can this card
##   be moved by “swap zones”? A: No, it cannot. “Swapping the zones” of 2
##   battle cards also counts as movement, so it cannot be swapped either."
##   Q813: "same column" is the zones aligned vertically (your Zones 3 and 8
##   and the opponent's Zones 8 and 3).
## Interactions: EBP05-045 Gigan(1972) gains +3,000 with it in play.
## Implementation notes: Only one side's
##   Tower is active at a time (<Your Turn>), so two Towers facing each
##   other never read each other's bonus.


func get_bot_tags() -> Array[String]:
	return ["boosts_cp", "column_dependent_monster", "column_dependent_battle"]


func can_be_moved(_ctx: EffectContext) -> bool:
	return false


## Placed now in `zone_idx`, as of the owner's coming counter (own turn):
## the bot plays it where this is largest — it can never move afterwards.
func get_bot_zone_cp_bonus(_owner: PlayerState, opponent: PlayerState, zone_idx: int, effect_handler: EffectHandler = null) -> int:
	return _column_bonus(opponent, zone_idx, true, effect_handler)


func get_counter_power_modifier(ctx: EffectContext) -> int:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return 0
	return _column_bonus(ctx.opponent, zone_idx, ctx.is_own_turn(), ctx.effect_handler)


func _column_bonus(opponent: PlayerState, zone_idx: int, own_turn: bool, effect_handler: EffectHandler) -> int:
	var facing := get_opponent_column_zones(zone_idx)
	var bonus: int = 0
	if opponent.monster_zone - 1 in facing:
		bonus += 3000
	if own_turn and effect_handler != null:
		var nearest: int = -1
		for opp_zone in facing:
			# Higher indices are the opponent's front row: nearer.
			if opponent.zone_has_battle_card(opp_zone) and opp_zone > nearest:
				nearest = opp_zone
		if nearest >= 0:
			bonus += effect_handler.zone_counter_power(opponent.player_id, nearest)
	return bonus
