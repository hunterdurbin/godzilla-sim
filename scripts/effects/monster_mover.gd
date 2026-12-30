class_name MonsterMover
extends EffectModule

## The monster-movement module (GLOSSARY: Advance): the only engine code
## that moves a monster, i.e. writes `PlayerState.monster_zone` during a
## match. (State restore/simulation — state_codec, game_serializer, bot
## planning, deck analysis — and the F4 board editor dev tool write it
## outside play.) Every move goes through one of its operations:
##   * `advance` / `advance_to_zone` — step by step; per step the Crush rule
##     (11.3) runs through CheckTiming and the "when your monster advances"
##     and "when this card reaches zone X" abilities enter standby. Only an
##     advance `from_invasion` (5.13) fires <When invading> (12.3) and can
##     move past zone 8 for victory through invasion (5.13.1.1.2); any other
##     advance stops at zone 8. Rulings:
##     Q679/Q753 "Q: Does 【When Invading】 also trigger from advancement during
##     the End Phase or from card effects? A: No, it does not. The monster card
##     must advance as a result of invading." Q694/Q748 "Q: If a monster card
##     in zone 8 will advance due to a card's ability, do I achieve a Victory
##     through Invasion? A: No, you do not. Victory through Invasion will only
##     occur as a result of manual advancing. In such a situation, the monster
##     card will remain in zone 8."
##   * `retreat_to_zone` — step by step with per-step Crush; no advance
##     triggers, and no "reaches" report: it never ends in zone 8, the only
##     zone a card's text names.
##   * `teleport` — straight to a zone without crossing the zones between;
##     only the destination is crushed. No advance (5.13.1), so no advance
##     triggers, but the monster reaches the zone it lands in (EC-9,
##     comprehensive_rules/edge-cases.md). `counter_retreat` (5.15.1.1, "move
##     that monster to the zone behind") is built on it and reports the same,
##     always for zone 3, 4 or 5.
##   * `place_at_start` — the starting zone at match setup (no move, no
##     events).
## Every operation writes the monster's zone, then ends each step (a
## teleport: the move) with one change finish (ChangeFinish.settle of a
## Change.advance_step / retreat_step / teleport; ADR 0013,
## hunterdurbin/godzilla-sim-issue-tracker#261), which runs the step's log
## line, card flight, GameEvents.monster_advanced, report and Crush in that
## order. The abilities a move triggers enter standby as it happens (the
## finish's report and its CheckTiming.crush_now, run after each step's
## report whether or not an ActionHandler is wired); they resolve at the
## next check timing, after the whole move. Blocking checks (advance
## blocked, e.g. Biollante Rose Form; opponent-move blocked, EBP04-076) are
## the CALLERS' job — the operations themselves always move.
##
## The effect-facing entry points at the bottom (advance_monster_to_zone,
## …) are such callers: they apply the blocking checks, then use the
## operations above.
##
## Every move emits GameEvents.monster_advanced(player, from, to) and a card
## flight of the monster's whole stack (3.3.2; CardFlight: advance, retreat,
## monster_move), one flight group per step for advance and retreat
## (hunterdurbin/godzilla-sim-issue-tracker#246), once for a teleport;
## `to < from` is a move back. A flight's AREA_MONSTER index is the zone
## (0-7) the monster left or reached; past zone 8 it flies into the zone 8
## it invaded. Its log entry (GameLog.monster_moved) is one per move: the
## cause scope folds the steps (CauseScope.hold_move,
## hunterdurbin/godzilla-sim-issue-tracker#123 row 24); advance and retreat
## end the fold when they return (ChangeFinish.close_fold), a teleport's
## settle ends it before its crush (the TELEPORT row's `ends_fold`).
## `monster_changed` follows each step (the PlayerState write).


# --- Operations ---


func place_at_start(player_id: int, zone: int) -> void:
	## Put the monster in its starting zone at match setup. Not a move: no
	## events, no Crush.
	game_state.players[player_id].set_monster_zone(zone)


func advance(player_id: int, steps: int, from_invasion: bool) -> bool:
	## Advance up to `steps` zones, one at a time. Per step, settle it
	## (ChangeFinish): its log line, flight and monster_advanced, then
	## <When invading> (only `from_invasion`), the "monster advances" and the
	## "reaches zone X" abilities to standby, then Crush (its abilities enter
	## standby too); then stamp the step's <When invading> contexts with
	## `crush_destroyed_battle_card` (that crush <Destroy>ed the invader's own
	## battle card). A non-invasion advance stops at zone 8. An invasion
	## at zone 8 moves past it when the opponent's zone 8 holds no battle
	## card — at All Together the previous player's (AT-3.1.2, AT-5.3.2.2;
	## changes 5.13.1.1) — victory through invasion (5.13.1.1.2), returned
	## as true — and otherwise stops.
	## Every step emits GameEvents.monster_advanced.
	## Q645: <When invading> "activates once for each zone the card actually
	## moves forward as a result of the invade action" (one entry per step
	## below). Q656/Q787 "Q: Your opponent has a battle card in their Zone 8,
	## and this card is in Zone 7. If you invade by discarding a card with an
	## Invade value of 2, can you destroy your opponent's battle card with the
	## 【When Invading】 ability right after advancing 1 zone, then advance 1
	## more zone and achieve a Victory through Invasion? A: No, you may not.
	## Resolve all advancement from invading first, then resolve the 【When
	## Invading】 ability. At the time this card advances, the effect has not
	## resolved yet, so the battle card has not been destroyed, and this card
	## will remain in Zone 8." (Entries only resolve at the next check
	## timing, after the whole move.)
	var victory := _advance_steps(player_id, steps, from_invasion)
	change_finish.close_fold()
	return victory


func _advance_steps(player_id: int, steps: int, from_invasion: bool) -> bool:
	var player := game_state.players[player_id]
	for _step in range(steps):
		if player.monster_zone >= 8:
			if not from_invasion:
				return false
			# Invading into the previous player's zone 8 (AT-3.1.2,
			# AT-5.3.2.2; hunterdurbin/godzilla-sim-issue-tracker#211 row 10):
			# at Head-to-head, the opponent's.
			var invaded := game_state.players[game_state.previous_player(player_id)]
			if invaded.zone_has_battle_card(7):  # Zone 8 = index 7
				return false
			var last_zone: int = player.monster_zone
			player.set_monster_zone(9)  # Past zone 8
			# Past zone 8 there is no zone, no advance watcher and no crush
			# (Change.past_zone_8): nothing <Destroy>ed.
			var past := change_finish.settle(ChangeFinish.Change.advance_step(
					player_id, last_zone, player.monster_zone, true))
			for ctx: EffectContext in past.invading:
				ctx.metadata["crush_destroyed_battle_card"] = false
			return true
		var old_zone: int = player.monster_zone
		player.set_monster_zone(old_zone + 1)
		# The step's log line, flight, monster_advanced, <When invading> (only
		# from an invasion), "monster advances" and "reached" reports, then the
		# Crush of every player (ChangeFinish).
		var step := change_finish.settle(ChangeFinish.Change.advance_step(
				player_id, old_zone, player.monster_zone, from_invasion))
		# "When this card <Destroy> your battle cards" (EBP01-007): this
		# step's crush destroyed the invader's own battle card — not when a
		# replacement saved it (10.2.1.3). Protection does not stop it, Q227:
		# "Q: If your monster moves due to an opponent’s effect or counter
		# into a zone with a card that “cannot be destroyed,” is it
		# destroyed? A: Yes, they will be destroyed." (Repeated verbatim as
		# Q803 for EBP05-040.) The advance, crush
		# included, comes before <When invading> resolves; Q137: "Q: Which
		# resolves first: the 【When Invading】 effect, or the monster card’s
		# advancement from invading? A: Monster card effects that activate
		# as a result of advancing will activate first."
		var outcome: DestructionEngine.Outcome = step.crush_outcomes.get(player_id)
		var destroyed := outcome != null and not outcome.replaced
		for ctx: EffectContext in step.invading:
			ctx.metadata["crush_destroyed_battle_card"] = destroyed
	return false


func advance_to_zone(player_id: int, target_zone: int) -> void:
	## Advance (not from an invasion) until the monster reaches `target_zone`
	## or zone 8. See `advance`.
	var steps: int = target_zone - game_state.players[player_id].monster_zone
	if steps > 0:
		advance(player_id, steps, false)


func retreat_to_zone(player_id: int, target_zone: int) -> void:
	## Retreat one zone at a time down to `target_zone`, running Crush per
	## step (its abilities enter standby). Retreating is not advancing: no
	## advance triggers. Emits GameEvents.monster_advanced (a downward move)
	## per step.
	var player := game_state.players[player_id]
	while player.monster_zone > target_zone:
		var old_zone: int = player.monster_zone
		player.set_monster_zone(old_zone - 1)
		change_finish.settle(ChangeFinish.Change.retreat_step(player_id, old_zone, player.monster_zone))
	change_finish.close_fold()


func teleport(player_id: int, target_zone: int, cause: String = CardFlight.CAUSE_MONSTER_MOVE) -> void:
	## Move straight to `target_zone` without crossing the zones between.
	## Only the destination is crushed, right away — Crush is an interrupt
	## rule action (11.1.2.1) — and the abilities it triggers enter standby
	## (10.6.2), beside the "when this card reaches zone X" ones the move
	## itself triggers. Crush checks the moved player only: no other monster
	## moved, and no entry can put a card in a monster's zone. Emits
	## GameEvents.monster_advanced and one card flight of `cause`. Its log
	## entry is emitted before the crush (the TELEPORT row's `ends_fold`), so
	## a crushed card's flight and line follow the move's.
	var player := game_state.players[player_id]
	var old_zone: int = player.monster_zone
	player.set_monster_zone(target_zone)
	change_finish.settle(ChangeFinish.Change.teleport(player_id, old_zone, player.monster_zone, cause))


func counter_retreat(player_id: int) -> bool:
	## Counter retreat (5.15.1.1): only zones 6-8 move back (8→3, 7→4, 6→5),
	## as a teleport (same events and destination Crush). Returns true if
	## the monster moved.
	var player := game_state.players[player_id]
	var retreat_zone: int = ActionHandler.get_counter_retreat_zone(player.monster_zone)
	if retreat_zone == player.monster_zone:
		return false
	teleport(player_id, retreat_zone, CardFlight.CAUSE_RETREAT)
	return true


# --- Effect-facing entry points (callers: blocking checks, then an operation) ---


func advance_monster_to_zone(player_id: int, target_zone: int) -> void:
	## Effect-driven advance to `target_zone`. Blocked by advance blocking
	## (e.g. Biollante Rose Form; advance_block), by
	## `prevents_opponent_monster_move` (e.g. EBP04-076 Godzilla's Dormancy
	## when the caller is the opponent's effect; monster_move_block) and, for
	## the opponent's effects, by the monster's own
	## `can_be_advanced_by_opponent` (EBP05-012; advance_block). The blocking
	## card is noted and logged (CheckTiming.note_passive_stopped).
	## Emits GameEvents.monster_advanced per step (see `advance`). A target
	## at or behind the monster is no advance: nothing to block.
	if target_zone <= game_state.players[player_id].monster_zone:
		return
	var blocker := queries.monster_advance_blocker(player_id)
	if not blocker.is_empty():
		check_timing.note_passive_stopped(player_id, blocker, GameEvents.PASSIVE_ADVANCE_BLOCK)
		return
	if _move_blocked(player_id):
		return
	if queries.is_opponent_advance_blocked(player_id):
		check_timing.note_passive_stopped(player_id, game_state.players[player_id].current_monster,
				GameEvents.PASSIVE_ADVANCE_BLOCK)
		return
	advance_to_zone(player_id, target_zone)


func retreat_monster_to_zone(player_id: int, target_zone: int) -> void:
	## Effect-driven retreat to `target_zone`. Blocked by
	## `prevents_opponent_monster_move` (e.g. EBP04-076; `_move_blocked`).
	## Emits GameEvents.monster_advanced per step (see `retreat_to_zone`).
	## A target at or ahead of the monster is no retreat: nothing to block.
	if target_zone >= game_state.players[player_id].monster_zone or _move_blocked(player_id):
		return
	retreat_to_zone(player_id, target_zone)


func teleport_monster(player_id: int, target_zone: int) -> bool:
	## Effect-driven "move vertically" (e.g. EBP03-068 Godzilla Flies,
	## EBP04-078 The Slithering Disaster): a teleport to a zone 1-8 other
	## than the current one. "When this card reaches zone X" abilities enter
	## standby, advance abilities don't (EC-9). Blocked by
	## `prevents_opponent_monster_move` (e.g. EBP04-076; `_move_blocked`). Returns true if the move happened.
	var player := game_state.players[player_id]
	if target_zone == player.monster_zone or target_zone < 1 or target_zone > 8:
		return false
	if _move_blocked(player_id):
		return false
	teleport(player_id, target_zone)
	return true


func move_monster_as_countered(player_id: int) -> void:
	## Move a player's monster as though it were countered (rule 5.15.1.1):
	## the counter retreat without a rank-up — distinct from
	## retreat_monster_to_zone (which crushes step by step) and force_counter
	## (which also forces a rank-up). Used for "moves as though it were
	## countered" wording (e.g. EBP01-077 Oxygen Destroyer). Blocked by
	## `prevents_opponent_monster_move` (e.g. EBP04-076; `_move_blocked`); the
	## counter phase's own retreat is a rule action and is not. Outside
	## zones 6-8 the monster stays put: nothing to block.
	var player := game_state.players[player_id]
	if ActionHandler.get_counter_retreat_zone(player.monster_zone) == player.monster_zone \
			or _move_blocked(player_id):
		return
	counter_retreat(player_id)


func _move_blocked(player_id: int) -> bool:
	## Whether `prevents_opponent_monster_move` stops the effect moving this
	## player's monster now (EffectQueries.opponent_monster_move_blocker,
	## EBP04-076); the blocking card is noted and logged
	## (CheckTiming.note_passive_stopped monster_move_block).
	var blocker := queries.opponent_monster_move_blocker(player_id)
	if blocker.is_empty():
		return false
	check_timing.note_passive_stopped(player_id, blocker, GameEvents.PASSIVE_MONSTER_MOVE_BLOCK)
	return true
