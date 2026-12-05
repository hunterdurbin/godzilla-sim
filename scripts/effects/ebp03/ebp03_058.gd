extends CardEffect
# Zilla (Battle R4)
# At the beginning of your end phase, move this card to an adjacent zone horizontal to
# the zone this card currently occupies. Then, if this card is in a zone adjacent to
# your monster card, <Destroy> this card..
#
# Tested: Yes
# Known issues: None
# Edge cases: Occupied destination zone is overloaded (not destroyed). With no zone
#   to move to (the only neighbour is the monster's) or a refused move, the "Then,"
#   check still runs from where it is (adjacent to the monster -> <Destroy>).
# Rules: 5.20.1.1 "Then," performs rule actions before the adjacency check
# Interactions: None
# Implementation notes: None


const TRIGGER_FILTERS = {
	"on_phase_start": {"phase": CardEnums.GamePhase.END, "own_turn": true},
}


func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return

	# "Adjacent horizontal" = same row neighbors
	# Back row: zones 1-5 (indices 0-4), front row: zones 6-8 (indices 5-7)
	var horizontal_adj: Array[int] = []
	if zone_idx <= 4:
		# Back row
		if zone_idx > 0:
			horizontal_adj.append(zone_idx - 1)
		if zone_idx < 4:
			horizontal_adj.append(zone_idx + 1)
	else:
		# Front row
		if zone_idx > 5:
			horizontal_adj.append(zone_idx - 1)
		if zone_idx < 7:
			horizontal_adj.append(zone_idx + 1)

	# Filter to non-monster zones (occupied zones are valid — overloaded on move)
	var monster_idx: int = ctx.owner.monster_zone - 1
	var valid: Array[int] = []
	for adj in horizontal_adj:
		if adj != monster_idx:
			valid.append(adj)

	if not valid.is_empty():
		var dest := await ctx.effect_handler.select_zone_target(
			ctx.owner.player_id, ctx.owner.player_id, valid,
			tr("STR_EFF_EBP03_058_PROMPT"))
		if dest >= 0:
			ctx.effect_handler.move_zone_stack(ctx.owner, zone_idx, dest)

	# "Then," (5.20.1.1): rule actions before the adjacency check. The check
	# reads where this card is now — moved, refused a move (EBP05-044), or
	# left with no zone to go to — and that it is still in play.
	ctx.effect_handler.reach_then()

	var here := find_zone_of_card(ctx)
	if here >= 0 and (ctx.owner.monster_zone - 1) in get_adjacent_zones(here):
		# <Destroy> this card — the engine fires <Revenge> and the other
		# "when destroyed" abilities.
		await ctx.effect_handler.destroy_zones(ctx.owner, [here])
