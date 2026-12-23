class_name RageMover
extends EffectModule

## The Rage module: the only engine code that changes a monster card's
## <Rage> during a match (hunterdurbin/godzilla-sim-issue-tracker#35 row 18).
## `scripts/tools/check_rage_writers.py` keeps `set_rage(` here, plus
## match setup (match_factory.gd) and the F4 board editor dev tool.
## Every change goes through one of its operations:
##   * `increase` — a Rage increase (GLOSSARY): the Gain Rage action
##     (8.4.1), playing a monster card (8.5.1.1) or an effect. Each one
##     emits GameEvents.rage_gained, writes the log line (row 21) and puts
##     the Rage abilities in standby — one entry per point for "increase"
##     watchers (Q381, TriggerDispatcher.trigger_rage_changed).
##   * `decrease` — an effect reducing Rage. It asks the prevention effects
##     with the effect controller (CheckTiming.effect_controller_id,
##     docs/adr/0008; row 20: EBP03-004 stops only the opponent's effects)
##     and stops at the Rage floor (EBP05-005), writes the log line, leaves
##     one RAGE marker per point for claiming abilities (EBP04-089) and puts
##     the Rage abilities in standby.
##   * `reduce_by_half` / `set_to_zero` — rule 5.19.2 / 5.19.3 for Rage
##     (ValueChange): a decrease by an amount fixed from the Rage at first
##     application, through `decrease` (floor = 5.19.2.1, prevention).
##   * `reset` — the start phase (7.2.4): a 5.19.3 set to 0 by a rule (no
##     effect controller) unless an on_rage_reset effect intercepts it
##     (EBP04-010); a decrease, so floors and prevention apply.
## Rulings: Q658 "Q: Is there an upper limit to 【Rage】? A: No, there is not."
## Q695 "Q: Can Rage become a negative value when reduced? A: No, it does not.
## If 【Rage】 is 0, reducing it has no effect." Q712 "Q: While “【Rage】 cannot be
## reduced below 3” is in effect, if an effect would “set 【Rage】 to 0,” “reduce
## it by 2 from 4,” or “reduce it by half,” does it become 0, or 2 or less? A:
## No. In every case, it is only reduced to 3." Q730 "Q: Is “reduce 【Rage】 by
## half” included in “reduce 【Rage】”? A: Yes, it is included." (so a
## reduction prevention and the floor judge `reduce_by_half` and
## `set_to_zero` as any decrease).
## The abilities enter standby; they resolve at the next check timing.
## Every change writes the Rage, then ends with one change finish
## (ChangeFinish.settle of a Change.rage; ADR 0013,
## hunterdurbin/godzilla-sim-issue-tracker#261), in its fixed order: the log
## line, the flight of its **Rage cards** (GLOSSARY) as one card-flight group
## (ADR 0012, hunterdurbin/godzilla-sim-issue-tracker#247) — onto the stack
## for an increase, off it for a decrease (CAUSE_RAGE_DECREASE) or the reset
## (CAUSE_RAGE_RESET) — GameEvents.rage_gained (an increase only), then the
## report (TriggerDispatcher.trigger_rage_changed).

## What caused an increase; picks the log line (the Gain Rage action has its
## own; the others share rage_gained with the source card).
enum Cause {
	## The Gain Rage action (8.4.1); `source_card_id` = the discarded card.
	GAIN_RAGE_ACTION,
	## Playing a monster card (8.5.1.1); `source_card_id` = the played card.
	MONSTER_PLAY,
	## An effect; `source_card_id` = the card whose effect it is ("" = none).
	EFFECT,
}


func increase(player_id: int, amount: int, cause: Cause, source_card_id: String = "") -> int:
	## Raise the player's Rage by `amount` (a Rage increase of `amount`,
	## GLOSSARY), then settle it (ChangeFinish): the log line, its rage cards
	## flying onto the stack (CAUSE_RAGE_INCREASE: one group),
	## GameEvents.rage_gained, then the Rage abilities to standby
	## (TriggerDispatcher.trigger_rage_changed: one entry per point for
	## increase watchers, Q381). Returns the amount gained.
	if amount <= 0:
		return 0
	var player := game_state.players[player_id]
	var old_rage: int = player.rage
	player.set_rage(old_rage + amount)
	var line: Dictionary
	if cause == Cause.GAIN_RAGE_ACTION:
		line = GameLog.gained_rage(player_id, player.rage, source_card_id)
	else:
		line = GameLog.rage_gained(player_id, amount, player.rage, source_card_id)
	change_finish.settle(ChangeFinish.Change.rage(player_id, old_rage, player.rage,
			CardFlight.CAUSE_RAGE_INCREASE, line))
	return amount


func decrease(player_id: int, amount: int) -> int:
	## An effect reduces the player's Rage by up to `amount`. Returns the
	## amount reduced (0 when prevented — the preventing card noted and
	## logged, CheckTiming.note_passive_stopped rage_reduction_block,
	## EBP03-004 — or already 0). The reducing effect is the effect
	## controller's (CheckTiming.effect_controller_id, the card code running
	## now; docs/adr/0008), never the resolving ability's player: an
	## opponent's hook the engine runs outside run_effect still counts as the
	## opponent (hunterdurbin/godzilla-sim-issue-tracker#144). Prevention
	## effects judge it (EBP03-004 stops only the opponent's,
	## hunterdurbin/godzilla-sim-issue-tracker#35 row 20). It never goes
	## below the Rage floor ("cannot be reduced below N", EBP05-005,
	## EffectQueries.get_rage_floor_source); when the floor holds Rage up,
	## its card is noted and logged (CheckTiming.note_passive_stopped
	## rage_floor). Leaves one RAGE marker per point, then settles: the log
	## line, the rage cards it takes off (CAUSE_RAGE_DECREASE: one group),
	## the Rage abilities.
	return _decrease(player_id, amount, check_timing.effect_controller_id,
			CardFlight.CAUSE_RAGE_DECREASE)


func reduce_by_half(player_id: int) -> int:
	## Rule 5.19.2 "reduce by half" for Rage, by an effect: decrease the
	## player's Rage by half of its value at this point in time — the point
	## the effect is first applied — fractions rounded down
	## (ValueChange.half_decrease: 8 → 4, 3 → 2; EBP05-062 Gravity Beam).
	## The decrease goes through `decrease`, so 5.19.2.1 holds ("If, for any
	## reason, this value can only be decreased down to a certain value, the
	## value is decreased until it reaches that value": the Rage floor,
	## EBP05-005) and reduction prevention (EBP03-004) judges the effect
	## controller as for any decrease. Never prompts; markers, triggers and
	## the rage_floor note as `decrease`. Returns the amount reduced.
	var at_first_application: int = game_state.players[player_id].rage
	return decrease(player_id, ValueChange.half_decrease(at_first_application))


func set_to_zero(player_id: int) -> int:
	## Rule 5.19.3 "set to 0" for Rage, by an effect: change the player's
	## Rage by the difference that makes its value at this point in time 0
	## (ValueChange.set_to_zero_change) — a decrease, through `decrease`, so
	## the Rage floor stops it (EBP05-005) and reduction prevention
	## (EBP03-004) judges the effect controller. Never prompts; markers,
	## triggers and the rage_floor note as `decrease`. Returns the amount
	## reduced.
	var at_first_application: int = game_state.players[player_id].rage
	return decrease(player_id, -ValueChange.set_to_zero_change(at_first_application))


func reset(player_id: int) -> void:
	## Start phase Rage reset, rule 7.2.4: "The rage of the turn player's
	## invading monster is set to 0." — a rule 5.19.3 "set to 0": a decrease
	## by the difference, so a Rage floor stops it and reduction prevention
	## judges it like any decrease (hunterdurbin/godzilla-sim-issue-tracker#74).
	## A rule names no controller (-1), whatever card code is open around it,
	## as Crush and Overload (docs/adr/0008): EBP03-004's "your opponent's
	## effects" never matches it.
	## An on_rage_reset effect may set it to another value instead (EBP04-010
	## keeps 2; its choice may prompt, so await this). The kept value is a
	## drop, never an increase — Q508: "No, it does not increase. For
	## example, if Rage is 5, it becomes 5 → 2. It does not go 5 → 0 → 2." —
	## the same decrease by the difference, to that value.
	## A drop leaves markers and triggers like any decrease.
	var kept: int = await dispatcher.apply_rage_reset(player_id)
	var at_first_application: int = game_state.players[player_id].rage
	if kept < at_first_application:
		_decrease(player_id, at_first_application - kept, -1, CardFlight.CAUSE_RAGE_RESET)


func _decrease(player_id: int, amount: int, controller_id: int, flight_cause: String) -> int:
	## `decrease` by an effect controlled by `controller_id` (-1 = a rule);
	## its rage cards fly as `flight_cause` (CardFlight).
	var player := game_state.players[player_id]
	if not player.has_rage() or amount <= 0:
		return 0
	var preventer := queries.rage_reduction_preventer_for(player_id, controller_id)
	if not preventer.is_empty():
		check_timing.note_passive_stopped(player_id, preventer, GameEvents.PASSIVE_RAGE_REDUCTION_BLOCK)
		return 0
	# The cap is the bot hints' too (EBP05-017): one rule for both.
	var actual: int = mini(amount, queries.reducible_rage_for(player_id, controller_id))
	if actual < mini(amount, player.rage):
		check_timing.note_passive_stopped(player_id,
				queries.get_rage_floor_source(player_id)["card"], GameEvents.PASSIVE_RAGE_FLOOR)
	if actual <= 0:
		return 0
	_lower(player_id, player.rage - actual, flight_cause)
	return actual


func _lower(player_id: int, new_rage: int, flight_cause: String) -> void:
	## Set the lower Rage and leave one RAGE marker per point for claiming
	## abilities (EBP04-089; CheckTiming.resolve drops the unclaimed ones),
	## then settle (ChangeFinish): the log line (GameLog.rage_reduced: every
	## decrease, the start phase reset included), the rage cards it takes off
	## (as `flight_cause`), the Rage abilities in standby.
	var player := game_state.players[player_id]
	var old_rage: int = player.rage
	player.set_rage(new_rage)
	player.push_pending_rage_markers(old_rage - new_rage)
	change_finish.settle(ChangeFinish.Change.rage(player_id, old_rage, new_rage, flight_cause,
			GameLog.rage_reduced(player_id, old_rage - new_rage, new_rage)))
