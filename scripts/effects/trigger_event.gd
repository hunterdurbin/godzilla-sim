class_name TriggerEvent
extends RefCounted

## What happened, as one filtered CardEffect method sees it: the question
## TriggerGate answers (ADR 0006; hunterdurbin/godzilla-sim-issue-tracker#112
## rows 2 and 15). The module that saw it happen builds one with its event
## factory — `_live_event(method)` (EffectModule: the live turn and phase) or
## `_view_event(method)` (EffectQueries: the counter view's) — the only engine
## code that reads the turn and phase, then adds what it knows with the
## chained setters. The exceptions are the bot's planners, which build
## hypothetical events for what hasn't happened: bot_zone_picker.gd (its own
## turn, MAIN) for a play, bot_scoring.gd (_planned_events) for a rank-up.
## A field the method doesn't use stays unset; a declared key whose field is
## unset never matches (row 19).
##
## SUPPORTED_KEYS is the one table of the keys each method may declare and
## the event field each key reads; TriggerGate evaluates them and validates
## declarations against it. A new filter key is a row here plus a clause in
## TriggerGate._key_passes.

enum Kind { AUTOMATIC, QUERY }

## Keys every automatic method may declare, with the field each reads:
## <Your Turn> / <Opponent's Turn> and the phase, the condition keywords
## (<Dominate> 12.10, <Awakening N> 12.4: the master's monster zone, ADR 0004)
## and "this ability can only activate once per turn" (the master's
## activation record).
const AUTOMATIC_KEYS := {
	"own_turn": "turn_player_id",
	"phase": "phase",
	"dominate": "master_id",
	"awakening": "master_id",
	"once_per_turn": "master_id",
}
## The condition keywords among AUTOMATIC_KEYS (TriggerGate step 2), in the
## order the ability resolution entry shows them (TriggerMatch.keywords).
const CONDITION_KEYWORDS: Array[String] = ["awakening", "dominate"]

## The keys whose value is one of a closed set; TriggerGate.validate rejects
## any other value, so a typo fails when the script is cached instead of never
## matching (TriggerFilters.card_is_type is false for an unknown type).
const KEY_VALUES := {
	"card_type": ["battle", "strategy", "monster"],
	"source_card_type": ["battle", "strategy", "monster"],
	"column": ["monster"],
	"direction": ["increase", "decrease", "both"],
}

## The type each key's value must have (a Variant.Type); TriggerGate.validate
## rejects any other, so `"own_turn": 1` or a trait given by name fails when
## the script is cached instead of silently comparing wrong. Keys of a closed
## set (KEY_VALUES) are strings and not listed.
const KEY_TYPES := {
	"own_turn": TYPE_BOOL,
	"phase": TYPE_INT,
	"dominate": TYPE_BOOL,
	"awakening": TYPE_INT,
	"once_per_turn": TYPE_BOOL,
	"zone": TYPE_INT,
	"reached_zone": TYPE_INT,
	"subject_trait": TYPE_INT,
	"played_from_hand": TYPE_BOOL,
	"played_from_deck": TYPE_BOOL,
	"caused_by_opponent": TYPE_BOOL,
	"played_by_opponent": TYPE_BOOL,
	"returned_by_opponent": TYPE_BOOL,
	"invaded_by_opponent": TYPE_BOOL,
	"target_is_owner": TYPE_BOOL,
}

## Per method: whether it is an automatic ability or a query / protection
## virtual (row 1), and the keys it may declare beyond AUTOMATIC_KEYS, each
## with the event field it reads. A query virtual declares only these.
const SUPPORTED_KEYS := {
	# Automatic abilities.
	"on_enter": {"kind": Kind.AUTOMATIC, "keys": {"played_from_hand": "played_from_effect"}},
	"on_when_invading": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_revenge": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_crush": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_destroy": {"kind": Kind.AUTOMATIC, "keys": {"caused_by_opponent": "cause_player_id"}},
	"on_discard_from_hand": {"kind": Kind.AUTOMATIC, "keys": {"caused_by_opponent": "cause_player_id"}},
	"on_discarded_for_invasion": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_rage_reset": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_rage_changed": {"kind": Kind.AUTOMATIC, "keys": {"direction": "old_value"}},
	"on_opponent_rage_changed": {"kind": Kind.AUTOMATIC, "keys": {"direction": "old_value"}},
	"on_opponent_draw": {"kind": Kind.AUTOMATIC,
		"keys": {"source_card_type": "subject_card", "zone": "master_id"}},
	"on_monster_advance": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_monster_reached_zone": {"kind": Kind.AUTOMATIC, "keys": {"reached_zone": "zone_idx"}},
	"on_phase_start": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_phase_end": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_monster_played": {"kind": Kind.AUTOMATIC, "keys": {}},
	"can_play_from_discard_on_monster_played": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_battle_card_played": {"kind": Kind.AUTOMATIC, "keys": {"played_by_opponent": "actor_id",
		"played_from_deck": "played_from_deck", "subject_trait": "subject_card"}},
	"on_hand_card_discarded": {"kind": Kind.AUTOMATIC,
		"keys": {"card_type": "subject_card", "subject_trait": "subject_card",
			"caused_by_opponent": "cause_player_id"}},
	"on_counter_success": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_self_countered": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_strategy_discarded": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_strategy_area_left": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_invasion_observed": {"kind": Kind.AUTOMATIC, "keys": {"invaded_by_opponent": "actor_id"}},
	"on_leave_play": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_zone_changed": {"kind": Kind.AUTOMATIC, "keys": {}},
	"on_ally_zone_card_destroyed": {"kind": Kind.AUTOMATIC, "keys": {"column": "zone_idx"}},
	"on_opponent_zone_card_destroyed": {"kind": Kind.AUTOMATIC, "keys": {"column": "zone_idx"}},
	"on_card_returned_from_discard": {"kind": Kind.AUTOMATIC, "keys": {"returned_by_opponent": "actor_id"}},
	# Query / protection virtuals: the turn is the caller's view's.
	"can_be_destroyed": {"kind": Kind.QUERY,
		"keys": {"own_turn": "turn_player_id", "caused_by_opponent": "cause_player_id"}},
	"protects_card_from_destruction": {"kind": Kind.QUERY,
		"keys": {"own_turn": "turn_player_id", "caused_by_opponent": "cause_player_id"}},
	"on_would_be_destroyed": {"kind": Kind.QUERY,
		"keys": {"own_turn": "turn_player_id", "caused_by_opponent": "cause_player_id"}},
	"get_strategy_hand_rank_modifier": {"kind": Kind.QUERY,
		"keys": {"own_turn": "turn_player_id", "target_is_owner": "target_player_id"}},
	"can_monster_invade": {"kind": Kind.QUERY, "keys": {"own_turn": "turn_player_id"}},
	"can_monster_advance": {"kind": Kind.QUERY, "keys": {"own_turn": "turn_player_id"}},
	"prevents_opponent_monster_move": {"kind": Kind.QUERY,
		"keys": {"own_turn": "turn_player_id", "caused_by_opponent": "cause_player_id"}},
	"prevents_rage_reduction": {"kind": Kind.QUERY,
		"keys": {"own_turn": "turn_player_id", "caused_by_opponent": "cause_player_id"}},
}

## The filtered CardEffect method this event is about.
var method: String
## The player whose card is asked: its master (the watcher), whose turn
## "own_turn" means and whose monster zone the condition keywords read.
var master_id: int = -1
## The turn player and phase, as the building module's view sees them.
var turn_player_id: int = -1
var phase: CardEnums.GamePhase = CardEnums.GamePhase.START
## A Rage change (on_rage_changed / on_opponent_rage_changed).
var old_value: int = 0
var new_value: int = 0
## The controller of the effect causing it; -1 = a rule (no effect).
var cause_player_id: int = -1
## The player who played / returned the card (on_battle_card_played,
## on_card_returned_from_discard).
var actor_id: int = -1
## The other card the event is about: the played, discarded or drawing card.
var subject_card: Dictionary = {}
## How the entering card was played (on_enter): true = by an effect.
var played_from_effect: bool = false
## Whether the played battle card came from the deck.
var played_from_deck: bool = false
## The destroyed card's zone index (the zone-card-destroyed watchers), or the
## one the monster arrived in (on_monster_reached_zone).
var zone_idx: int = -1
## The player whose hand holds the modified strategy card.
var target_player_id: int = -1
## The opponent an opponent watcher's event is about (the player whose Rage
## changed, who drew, played or lost a battle card): the match's
## ctx.opponent, named (EffectContext.name_opponent; TriggerGate._context).
## Every opponent's event reaches the watcher
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13). Not a key: -1
## keeps the context's own opponent.
var against_id: int = -1

## The fields a setter gave a value (has).
var _given: Dictionary = {}


func _init(p_method: String) -> void:
	method = p_method


## Whether a setter gave `field` a value.
func has(field: String) -> bool:
	return _given.has(field)


func for_master(player_id: int) -> TriggerEvent:
	master_id = player_id
	_given["master_id"] = true
	return self


func in_turn(p_turn_player_id: int, p_phase: CardEnums.GamePhase) -> TriggerEvent:
	turn_player_id = p_turn_player_id
	_given["turn_player_id"] = true
	return in_phase(p_phase)


func in_phase(p_phase: CardEnums.GamePhase) -> TriggerEvent:
	## A phase trigger names the phase it reports (trigger_phase_start / _end).
	phase = p_phase
	_given["phase"] = true
	return self


func rage(p_old: int, p_new: int) -> TriggerEvent:
	old_value = p_old
	new_value = p_new
	_given["old_value"] = true
	return self


func caused_by(player_id: int) -> TriggerEvent:
	cause_player_id = player_id
	_given["cause_player_id"] = true
	return self


func by_player(player_id: int) -> TriggerEvent:
	actor_id = player_id
	_given["actor_id"] = true
	return self


func about(card: Dictionary) -> TriggerEvent:
	subject_card = card
	_given["subject_card"] = true
	return self


func from_effect(by_effect: bool) -> TriggerEvent:
	played_from_effect = by_effect
	_given["played_from_effect"] = true
	return self


func from_deck(p_from_deck: bool) -> TriggerEvent:
	played_from_deck = p_from_deck
	_given["played_from_deck"] = true
	return self


func at_zone(p_zone_idx: int) -> TriggerEvent:
	zone_idx = p_zone_idx
	_given["zone_idx"] = true
	return self


func targeting(player_id: int) -> TriggerEvent:
	target_player_id = player_id
	_given["target_player_id"] = true
	return self


func against(player_id: int) -> TriggerEvent:
	against_id = player_id
	return self


## Whether `p_method` is a filtered automatic ability.
static func is_automatic(p_method: String) -> bool:
	return SUPPORTED_KEYS.has(p_method) and SUPPORTED_KEYS[p_method]["kind"] == Kind.AUTOMATIC


## Whether `p_method` is one of the filtered query / protection virtuals.
static func is_query(p_method: String) -> bool:
	return SUPPORTED_KEYS.has(p_method) and SUPPORTED_KEYS[p_method]["kind"] == Kind.QUERY


## Every key `p_method` may declare -> the event field it reads ({} for a
## method the table doesn't name).
static func supported_keys(p_method: String) -> Dictionary:
	if not SUPPORTED_KEYS.has(p_method):
		return {}
	var keys: Dictionary = {}
	if is_automatic(p_method):
		keys.merge(AUTOMATIC_KEYS)
	keys.merge(SUPPORTED_KEYS[p_method]["keys"])
	return keys
