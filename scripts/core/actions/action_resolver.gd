class_name ActionResolver
extends RefCounted

## Base for the resolvers split out of ActionHandler (PlayActions,
## InvasionResolver, CounterResolver, PhaseActions). Each holds
## the ActionHandler hub `ah` and reaches the shared collaborators through
## the lazy forwarders below, so wiring order doesn't matter. The engine
## modules (dispatcher, queries, check_timing, ...) are called directly —
## the EffectHandler facade is the card-script interface; resolvers use it
## only for what it owns (log_message, the select_choice prompt).

var ah: ActionHandler

var effect_handler: EffectHandler:
	get: return ah.effect_handler
var input: PlayerInput:
	get: return ah.input
var events: GameEvents:
	get: return ah.events
var registry: EffectRegistry:
	get: return ah.effect_handler.registry
var check_timing: CheckTiming:
	get: return ah.effect_handler.check_timing
var dispatcher: TriggerDispatcher:
	get: return ah.effect_handler.dispatcher
var destruction: DestructionEngine:
	get: return ah.effect_handler.destruction
var mover: CardMover:
	get: return ah.effect_handler.mover
var monster_mover: MonsterMover:
	get: return ah.effect_handler.monster_mover
var enter_zone: EnterZone:
	get: return ah.effect_handler.enter_zone
var rage_mover: RageMover:
	get: return ah.effect_handler.rage_mover
var change_finish: ChangeFinish:
	get: return ah.effect_handler.change_finish
var queries: EffectQueries:
	get: return ah.effect_handler.queries
var rules_engine: RulesEngine:
	get: return ah.rules_engine
