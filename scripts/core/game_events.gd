class_name GameEvents
extends RefCounted

## Gameplay notification bus: the logic layer emits, presentation / sync /
## sfx connect. One instance per session (created in TurnManager.setup,
## exposed as `turn_manager.events` and `GameSession.events`).
##
## These are pure notifications — no engine code awaits them and no game
## state changes in response. PlayerState's fine-grained change signals
## (hand_changed, zones_changed, ...) remain the state-diff layer.

## passive_applied kinds (the site that emits each names it).
const PASSIVE_COUNTER_POWER := "counter_power"  # a CP term of the counter
const PASSIVE_THREAT := "threat"  # a threat term of the counter
const PASSIVE_CANNOT_ENGAGE := "cannot_engage"  # a battle card left out of the counter (5.16.1)
const PASSIVE_PLAY_RANK := "play_rank"  # a rank modifier the Play / Activate action needed
const PASSIVE_HOSTS_PLAY_ON_TOP := "hosts_play_on_top"  # a play stacked on its host
const PASSIVE_DESTROY_PROTECTION := "destroy_protection"  # a card not destroyed / not offered
const PASSIVE_DESTROY_REPLACEMENT := "destroy_replacement"  # <Destroy> replaced (10.2.1.3)
const PASSIVE_RAGE_FLOOR := "rage_floor"  # a Rage reduction stopped at the floor
const PASSIVE_ADVANCE_BLOCK := "advance_block"  # an advance refused (EBP05-012; a can_monster_advance block)
const PASSIVE_MONSTER_MOVE_BLOCK := "monster_move_block"  # an opponent's effect may not move the monster (EBP04-076)
const PASSIVE_INVASION_BLOCK := "invasion_block"  # an Invade action kept out of a main phase that passed
const PASSIVE_RAGE_REDUCTION_BLOCK := "rage_reduction_block"  # a Rage reduction prevented (EBP03-004)
const PASSIVE_CANNOT_MOVE := "cannot_move"  # a Move refused / a card not offered to one
const PASSIVE_STRATEGY_LOCK := "strategy_lock"  # a strategy card the opponent may not play, or a lock on every strategy play (EBP02-070)
const PASSIVE_DISCARD_RETURN_BLOCK := "discard_return_block"  # a discard pile kept
const PASSIVE_LOSE_ABILITIES := "lose_abilities"  # a monster ability skipped, or an Overlord ranked up on
const PASSIVE_KINDS: Array[String] = [
	PASSIVE_COUNTER_POWER, PASSIVE_THREAT, PASSIVE_CANNOT_ENGAGE, PASSIVE_PLAY_RANK,
	PASSIVE_HOSTS_PLAY_ON_TOP, PASSIVE_DESTROY_PROTECTION, PASSIVE_DESTROY_REPLACEMENT,
	PASSIVE_RAGE_FLOOR, PASSIVE_ADVANCE_BLOCK, PASSIVE_CANNOT_MOVE, PASSIVE_STRATEGY_LOCK,
	PASSIVE_DISCARD_RETURN_BLOCK, PASSIVE_LOSE_ABILITIES, PASSIVE_MONSTER_MOVE_BLOCK,
	PASSIVE_INVASION_BLOCK, PASSIVE_RAGE_REDUCTION_BLOCK,
]
## The kinds that stop something — a protection, prevention or block. They
## also get a log line where the engine applies them
## (CheckTiming.note_passive_stopped, GameLog.continuous_stop;
## hunterdurbin/godzilla-sim-issue-tracker#123 row 22); the others (counter
## terms, rank modifiers, hosted plays, a replacement with its own line,
## lose abilities) stay unlogged.
const STOP_KINDS: Array[String] = [
	PASSIVE_DESTROY_PROTECTION, PASSIVE_RAGE_FLOOR, PASSIVE_ADVANCE_BLOCK, PASSIVE_CANNOT_MOVE,
	PASSIVE_STRATEGY_LOCK, PASSIVE_DISCARD_RETURN_BLOCK, PASSIVE_MONSTER_MOVE_BLOCK,
	PASSIVE_INVASION_BLOCK, PASSIVE_RAGE_REDUCTION_BLOCK,
]

# Bus signals: emitted by the logic layer via `events.<signal>.emit(...)`,
# never from this class — silence the per-class unused_signal analysis.
@warning_ignore_start("unused_signal")
## A main-phase action submitted through TurnManager.submit_action has
## resolved: the action and its check timing ran (10.4.4.1), or, for PASS,
## the main phase ended (its end abilities resolve at the counter phase's
## opening check timing). Emitted before the win check's game end, so an
## invasion that wins the game is reported too. `card` is the hand card the
## action used, as it was when submitted ({} for PASS); `action` a
## CardEnums.ActionType. Not emitted by KAIJU rollouts (execute_action).
## Consumers: the lesson step engine (scripts/tutorial/), which passes an
## action step when its game action resolves.
signal action_resolved(player_id: int, action: int, card: Dictionary, params: Dictionary)
signal battle_card_played(player_id: int, card: Dictionary, zone_index: int)
signal strategy_card_played(player_id: int, card: Dictionary, strategy_index: int)
## Every monster move (MonsterMover), not only advances: retreats and
## teleports emit it too, with to_zone < from_zone for a move back.
signal monster_advanced(player_id: int, from_zone: int, to_zone: int)
signal rage_gained(player_id: int, new_rage: int)
## Every discard from hand (CardMover.discard_from_hand), once per operation.
signal cards_discarded_from_hand(player_id: int, cards: Array)
signal monster_played(player_id: int, old_monster: Dictionary, new_monster: Dictionary)
signal monster_countered(player_id: int, old_monster: Dictionary, new_monster: Dictionary)
signal battle_card_crushed(player_id: int, zone_index: int, card: Dictionary)
signal cards_drawn(player_id: int, count: int)
signal strategy_cleared(player_id: int, cards: Array)
signal counter_failed(player_id: int, total_cp: int, threat: int, rage_threat: int, effect_threat: int)
signal counter_succeeded(player_id: int, total_cp: int, threat: int, rage_threat: int, effect_threat: int)
signal counter_immunity_triggered(player_id: int, total_cp: int, threshold: int)
signal counter_prevented(player_id: int)
signal play_cancelled(player_id: int)
## A card's ability starts resolving (trigger, standby entry, <Revenge>,
## <When Invading>, alternate play cost, ...). Restoring an outer effect
## after a nested one does not re-emit. Consumers: the bot sim's per-card
## [SimEffects] counts.
signal effect_resolving(player_id: int, card: Dictionary)
## A card's passive effect — a modifier or rule its text states, not an
## ability that resolves — was applied and changed an outcome: a nonzero
## term in the numbers of the counter being resolved (whether or not it
## decided the branch), a rank modifier a Play / Activate action needed, a
## protection, replacement or block that stopped something. Never emitted
## by a query alone (the board and the bots ask them all the time).
## `player_id` is the card's master, `card_id` its base id, `kind` one of
## PASSIVE_KINDS. Consumers: the bot sim's per-card [SimPassives] counts.
signal passive_applied(player_id: int, card_id: String, kind: String)
## Pending standby-effect stack snapshot (see CheckTiming._publish_stack).
## Rows: { player_id, base_id, label, status: "resolving"|"pending", location }.
## Emitted with [] when the stack drains.
signal effect_stack_changed(stack: Array)
## A zone-mutation primitive moved cards (a CardFlight Dictionary, emitted
## through `CardFlight.emit`; ADR 0012). Emitted after the move, with full
## ids: a consumer that shows or sends it applies `CardFlight.for_viewer`.
## Consumers: the board's FlightQueue, MultiplayerSync (host), the replay
## recorder.
signal card_flight(flight: Dictionary)
@warning_ignore_restore("unused_signal")

## The last flight group handed out (`next_flight_group`): flights of one
## engine operation share a group (CardFlight). Not game state — only an
## ordering label for presentation.
var _flight_group: int = 0
## How many `open_flight_group` calls are still open: while any is, every
## flight joins the group the outermost one opened.
var _open_groups: int = 0


## A new flight group for one engine operation (CardFlight.emit takes one
## per call), or the open one (`open_flight_group`).
func next_flight_group() -> int:
	if _open_groups > 0:
		return _flight_group
	_flight_group += 1
	return _flight_group


## Start one engine operation whose flights fly together — a destroyed
## card and the cards under it, the start-phase strategy clear
## (hunterdurbin/godzilla-sim-issue-tracker#239 row 10). Nests: the
## outermost call's group holds until every call is closed
## (`close_flight_group`).
func open_flight_group() -> void:
	if _open_groups == 0:
		_flight_group += 1
	_open_groups += 1


func close_flight_group() -> void:
	_open_groups = maxi(0, _open_groups - 1)
