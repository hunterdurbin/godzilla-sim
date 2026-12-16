class_name MonsterMover
extends EffectModule

## The monster-movement module (GLOSSARY: Advance): the only engine code
## that moves a monster, i.e. writes `PlayerState.monster_zone` during a
## match. (State restore/simulation — state_codec, game_serializer, bot
## planning, deck analysis — and the F4 board editor dev tool write it
## outside play.) Every move goes through one of its operations:
##   * `advance` / `advance_to_zone` — step by step; per step the Crush rule
##     (11.3) runs through CheckTiming and the "when your monster advances"
##     abilities enter standby. Only an advance `from_invasion` (5.13) fires
##     <When invading> (12.3) and can move past zone 8 for victory through
##     invasion (5.13.1.1.2); any other advance stops at zone 8.
##   * `retreat_to_zone` — step by step with per-step Crush; no advance
##     triggers.
##   * `teleport` — straight to a zone without crossing the zones between;
##     only the destination is crushed. `counter_retreat` (5.15.1.1) is built
##     on it.
##   * `place_at_start` — the starting zone at match setup (no move, no
##     events).
## The abilities a move triggers enter standby as it happens (through
## TriggerDispatcher and CheckTiming.crush_now — the zone-write hook, run
## after each step's report whether or not an ActionHandler is wired); they
## resolve at the next check timing, after the whole move. Blocking checks (advance
## blocked, e.g. Biollante Rose Form; opponent-move blocked, EBP04-076) are
## the CALLERS' job — the operations themselves always move.
##
## The effect-facing entry points at the bottom (advance_monster_to_zone,
## …) are such callers: they apply the blocking checks, then use the
## operations above.
##
## Every move emits GameEvents.monster_advanced(player, from, to) and a card
## flight (CardFlight: advance, retreat, monster_move) per step for advance
## and retreat, once for a teleport; `to < from` is a move back. A flight's
## AREA_MONSTER index is the zone (0-7) the monster left or reached.
## Its log entry (GameLog.monster_moved) is one per move: the cause scope
## folds the steps (CauseScope.hold_move, hunterdurbin/godzilla-sim-issue-tracker#123
## row 24) and each operation ends the fold when it returns. `monster_changed` follows each step, except during an
## invasion, whose resolver emits it once after movement.


# --- Operations ---


func place_at_start(player_id: int, zone: int) -> void:
	## Put the monster in its starting zone at match setup. Not a move: no
	## events, no Crush.
	game_state.players[player_id].set_monster_zone(zone)


func advance(player_id: int, steps: int, from_invasion: bool) -> bool:
	## Advance up to `steps` zones, one at a time. Per step: emit the events,
	## submit <When invading> (only `from_invasion`) and the "monster
	## advances" abilities to standby, then run Crush (its abilities enter
	## standby too), and stamp the step's <When invading> contexts with
	## `crush_destroyed_battle_card` (that crush <Destroy>ed the invader's own
	## battle card). A non-invasion advance stops at zone 8. An invasion
	## at zone 8 moves past it when the opponent's zone 8 holds no battle
	## card — at All Together the previous player's (AT-3.1.2, AT-5.3.2.2;
	## changes 5.13.1.1) — victory through invasion (5.13.1.1.2), returned
	## as true — and otherwise stops.
	## Every step emits GameEvents.monster_advanced.
	var victory := _advance_steps(player_id, steps, from_invasion)
	h.log_scope.end_move()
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
			_emit_advanced(player_id, last_zone, player.monster_zone, CardFlight.CAUSE_ADVANCE)
			# Past zone 8 there is no zone and no crush: nothing <Destroy>ed.
			for ctx: EffectContext in dispatcher.trigger_when_invading(player_id, last_zone, player.monster_zone):
				ctx.metadata["crush_destroyed_battle_card"] = false
			return true
		var old_zone: int = player.monster_zone
		player.set_monster_zone(old_zone + 1)
		_emit_advanced(player_id, old_zone, player.monster_zone, CardFlight.CAUSE_ADVANCE)
		var invading: Array[EffectContext] = []
		if from_invasion:
			invading = dispatcher.trigger_when_invading(player_id, old_zone, player.monster_zone)
		dispatcher.trigger_monster_advance(player_id, old_zone, player.monster_zone)
		var crushed := check_timing.crush_now()
		# "When this card <Destroy> your battle cards" (EBP01-007): this
		# step's crush destroyed the invader's own battle card — not when a
		# replacement saved it (10.2.1.3). Protection does not stop it, Q227:
		# "Q: If your monster moves due to an opponent’s effect or counter
		# into a zone with a card that “cannot be destroyed,” is it
		# destroyed? A: Yes, they will be destroyed." The advance, crush
		# included, comes before <When invading> resolves; Q137: "Q: Which
		# resolves first: the 【When Invading】 effect, or the monster card’s
		# advancement from invading? A: Monster card effects that activate
		# as a result of advancing will activate first."
		var outcome: DestructionEngine.Outcome = crushed.get(player_id)
		var destroyed := outcome != null and not outcome.replaced
		for ctx: EffectContext in invading:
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
		_emit_advanced(player_id, old_zone, player.monster_zone, CardFlight.CAUSE_RETREAT)
		check_timing.crush_now()
	h.log_scope.end_move()


func teleport(player_id: int, target_zone: int, cause: String = CardFlight.CAUSE_MONSTER_MOVE) -> void:
	## Move straight to `target_zone` without crossing the zones between.
	## Only the destination is crushed, right away — Crush is an interrupt
	## rule action (11.1.2.1) — and the abilities it triggers enter standby
	## (10.6.2). Crush checks the moved player only: no other monster moved,
	## and no entry can put a card in a monster's zone. Emits
	## GameEvents.monster_advanced and one card flight of `cause`.
	var player := game_state.players[player_id]
	var old_zone: int = player.monster_zone
	player.set_monster_zone(target_zone)
	_emit_advanced(player_id, old_zone, player.monster_zone, cause)
	h.log_scope.end_move()
	check_timing.crush_now(player_id)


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


func _emit_advanced(player_id: int, from_zone: int, to_zone: int, cause: String) -> void:
	## Every step's notification, log step (folded per move) and card flight:
	## the monster's whole stack (3.3.2), one flight and group per step so a
	## multi-zone move plays zone by zone
	## (hunterdurbin/godzilla-sim-issue-tracker#246). Past zone 8 it flies
	## into the opponent's zone 8 (5.13.1.1.2) — at All Together the previous
	## player's, the zone 8 it invaded into (AT-3.1.2;
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 10).
	h.log_scope.hold_move(GameLog.monster_moved(player_id, from_zone, to_zone))
	var to := LogPlace.location(player_id, LogPlace.AREA_MONSTER, to_zone - 1)
	if to_zone > 8:
		to = LogPlace.location(game_state.previous_player(player_id), LogPlace.AREA_ZONE, 7)
	CardFlight.emit(events, LogPlace.monster_stack(game_state.players[player_id]),
			LogPlace.location(player_id, LogPlace.AREA_MONSTER, from_zone - 1), to, cause)
	if events:
		events.monster_advanced.emit(player_id, from_zone, to_zone)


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
	## than the current one. Blocked by `prevents_opponent_monster_move`
	## (e.g. EBP04-076; `_move_blocked`). Returns true if the move happened.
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
