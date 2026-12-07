extends CardEffect
# Mechagodzilla(1975) (Battle R7)
# At the beginning of your counter phase, you may move this card to an unoccupied zone.
# If this is in the same column as your opponent’s monster card, this card gains +3000
# counter power.
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: None
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp", "column_dependent_monster"]


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return

	var empty := ctx.owner.get_empty_zone_indices()
	if empty.is_empty():
		return

	var dest := await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, empty,
		tr("STR_EFF_MOVE_TO_EMPTY_OR_SKIP"), true)
	if dest < 0:
		return

	ctx.effect_handler.move_zone_stack(ctx.owner, zone_idx, dest)


func get_counter_power_modifier(ctx: EffectContext) -> int:
	if is_in_opponent_monster_column(ctx):
		return 3000
	return 0
