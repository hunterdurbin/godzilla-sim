class_name ActionHandler
extends RefCounted

## Dispatches game actions to the resolver classes that mutate GameState
## (PlayActions, InvasionResolver, CounterResolver, PhaseActions).
## Check timing (rule actions + standby) is CheckTiming's, reached through
## effect_handler.check_timing. Assumes validation has already passed.
## Gameplay notifications are emitted on the shared GameEvents bus.

var effect_handler: EffectHandler
var input: PlayerInput
var events: GameEvents
## Rules queries (counter numbers, rank-up eligibility) the resolvers ask;
## the same RulesEngine TurnManager validates actions with. Must be wired by
## every builder (MatchFactory, States.make_session, MaxCounterState).
var rules_engine: RulesEngine

var plays := PlayActions.new()
var invasion := InvasionResolver.new()
var counter := CounterResolver.new()
var phases := PhaseActions.new()


func _init() -> void:
	plays.ah = self
	invasion.ah = self
	counter.ah = self
	phases.ah = self


func teardown() -> void:
	## Break the resolver back-refs (resolver.ah -> self) and cross-refs so
	## the match component graph can be freed. Idempotent.
	for r in [plays, invasion, counter, phases]:
		if r:
			r.ah = null
	plays = null
	invasion = null
	counter = null
	phases = null
	effect_handler = null
	events = null
	input = null
	rules_engine = null


func execute(action: CardEnums.ActionType, params: Dictionary, state: GameState) -> void:
	match action:
		CardEnums.ActionType.PLAY_BATTLE:
			await plays.play_battle_card(params["hand_index"], params["zone_index"], state)
		CardEnums.ActionType.PLAY_STRATEGY:
			plays.play_strategy_card(params["hand_index"], state, int(params.get("strategy_index", -1)))
		CardEnums.ActionType.GAIN_RAGE:
			plays.gain_rage(params["hand_index"], state)
		CardEnums.ActionType.PLAY_MONSTER:
			await plays.play_monster(params["hand_index"], state)
		CardEnums.ActionType.INVADE:
			await invasion.invade(params["hand_index"], state)


# --- Phase steps ---

func execute_start_phase_draw(state: GameState) -> void:
	phases.execute_start_phase_draw(state)


func execute_start_phase_discard(state: GameState) -> void:
	await phases.execute_start_phase_discard(state)


func execute_start_phase_reset(state: GameState) -> void:
	await phases.execute_start_phase_reset(state)


func execute_end_phase_burst_discard(state: GameState) -> void:
	await phases.execute_end_phase_burst_discard(state)


func execute_end_phase_advance(state: GameState) -> void:
	phases.execute_end_phase_advance(state)


func execute_end_phase_draw(state: GameState) -> void:
	phases.execute_end_phase_draw(state)


# --- Counter phase ---

func resolve_counter(state: GameState) -> void:
	await counter.resolve_counter(state)


func force_counter(state: GameState, target_player_id: int, counterer_id: int = -1) -> void:
	await counter.force_counter(state, target_player_id, counterer_id)


# --- Effect-driven plays ---

func play_monster_from_effect(state: GameState, player_id: int, monster_card: Dictionary) -> void:
	plays.play_monster_from_effect(state, player_id, monster_card)


# --- Pure zone math ---

static func get_retreat_zone(current_zone: int) -> int:
	## Retreat: move back by 1 zone (5.13.2). Zone 1 stays in zone 1 (5.13.2.1).
	return maxi(current_zone - 1, 1)


static func get_counter_retreat_zone(current_zone: int) -> int:
	## Get the zone a monster moves to when countered (5.15.1.1).
	## Only zones 6, 7, 8 move — to the zone behind (4.4.5.1).
	## Zones 1-5 do not move when countered.
	match current_zone:
		6: return 5
		7: return 4
		8: return 3
	return current_zone
