class_name TriggerFilters
extends RefCounted

## Pure evaluation of the declarative TRIGGER_FILTERS DSL that effect scripts
## declare at class scope. Every function is static and takes its inputs
## explicitly — no game-state or active-effect reads — so the whole DSL is
## table-testable.
##
## Ambient values the callers must supply:
##  - is_own_turn: game_state.current_player_id == <watcher player id>
##  - active_effect_player_id: the player whose effect is currently executing
##    (-1 when no effect is active, i.e. a rules-based cause)
##
## An empty/missing filter dict always passes.
## "once_per_turn" is not evaluated here: TriggerDispatcher honours it on
## on_rage_changed only (StandbyEntry.once_per_turn_key);
## test_ebp05_bespoke_d.gd fails on any other method declaring it.


## Generic filter for delta triggers (on_rage_changed and friends).
## Keys: "phase", "own_turn", "direction" ("increase" | "decrease").
static func passes_basic(filter: Dictionary, current_phase: CardEnums.GamePhase, is_own_turn: bool, old_value: int, new_value: int) -> bool:
	if filter.is_empty():
		return true
	if filter.has("phase") and filter.phase != current_phase:
		return false
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	if filter.has("direction"):
		var dir: String = filter.direction
		if dir == "increase" and new_value <= old_value:
			return false
		if dir == "decrease" and new_value >= old_value:
			return false
	return true


## "on_opponent_draw" filter. Keys: "source_card_type" ("battle" |
## "strategy" | "monster" — the card whose effect drew), "zone" (the zone
## number, 1–8, the watcher must be in; EBP05-046 "If this card is in zone
## 8"). Checked when the draw happens: they are the trigger condition.
## `watcher_zone` is the watcher's zone number (0 when not in a zone).
static func passes_draw(filter: Dictionary, source_card: Dictionary, watcher_zone: int) -> bool:
	if filter.is_empty():
		return true
	if filter.has("source_card_type"):
		var wanted: String = filter.source_card_type
		var is_type := false
		match wanted:
			"battle":
				is_type = CardUtils.is_battle(source_card)
			"strategy":
				is_type = source_card.get("card_type", -1) == CardEnums.CardType.STRATEGY
			"monster":
				is_type = CardUtils.is_monster(source_card)
		if not is_type:
			return false
	if filter.has("zone") and int(filter.zone) != watcher_zone:
		return false
	return true


## "on_enter" filter. Key: "played_from_hand" (true = only when played from
## hand; false = only when entered via an effect). `played_from_effect` is the
## card's entry-mode flag (set by trigger_enter).
static func passes_enter(filter: Dictionary, played_from_effect: bool) -> bool:
	if filter.is_empty():
		return true
	if filter.has("played_from_hand"):
		var from_hand: bool = not played_from_effect
		if filter.played_from_hand != from_hand:
			return false
	return true


## Shared "caused_by_opponent" gate (on_discard_from_hand, on_hand_card_discarded,
## can_be_destroyed, protects_card_from_destruction, prevents_opponent_monster_move).
## true = pass only when the opponent's active effect is the cause; false =
## only when the watcher's own effect is. Rules-based causes (no active
## effect) match neither value.
static func passes_cause_gate(filter: Dictionary, active_effect_player_id: int, watcher_player_id: int) -> bool:
	if not filter.has("caused_by_opponent"):
		return true
	var by_effect: bool = active_effect_player_id >= 0
	var caused_by_opponent: bool = by_effect and active_effect_player_id != watcher_player_id
	var caused_by_self: bool = by_effect and active_effect_player_id == watcher_player_id
	if filter.caused_by_opponent and not caused_by_opponent:
		return false
	if not filter.caused_by_opponent and not caused_by_self:
		return false
	return true


## "on_discard_from_hand" filter. Keys: "caused_by_opponent", "own_turn".
static func passes_discard_from_hand(filter: Dictionary, is_own_turn: bool, active_effect_player_id: int, owner_player_id: int) -> bool:
	if filter.is_empty():
		return true
	if not passes_cause_gate(filter, active_effect_player_id, owner_player_id):
		return false
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	return true


## "on_phase_start" / "on_phase_end" filter. Keys: "phase", "own_turn".
static func passes_phase(filter: Dictionary, phase: CardEnums.GamePhase, is_own_turn: bool) -> bool:
	if filter.is_empty():
		return true
	if filter.has("phase") and filter.phase != phase:
		return false
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	return true


## "on_battle_card_played" filter.
## Keys: "own_turn", "played_by_opponent", "played_from_deck", "played_trait"
## (CardEnums.CardTrait — the played card must have it: "each time you play a
## battle card with <《Godzilla》>", EBP05-024).
static func passes_battle_card_played(filter: Dictionary, is_own_turn: bool, played_by_opponent: bool, played_from_deck: bool, played_card: Dictionary = {}) -> bool:
	if filter.is_empty():
		return true
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	if filter.has("played_by_opponent") and filter.played_by_opponent != played_by_opponent:
		return false
	if filter.has("played_from_deck") and filter.played_from_deck != played_from_deck:
		return false
	if filter.has("played_trait") and not CardUtils.has_trait(played_card, int(filter.played_trait)):
		return false
	return true


## "on_hand_card_discarded" filter. Keys: "card_type" ("battle" | "strategy" |
## "monster"), "own_turn", "caused_by_opponent" (passes_cause_gate: whose
## active effect discarded it — EBP05-059 "discarded from your hand by your
## opponent's effect").
static func passes_hand_discarded(filter: Dictionary, is_own_turn: bool, discarded_card: Dictionary,
		active_effect_player_id: int = -1, watcher_player_id: int = -1) -> bool:
	if filter.is_empty():
		return true
	if not passes_cause_gate(filter, active_effect_player_id, watcher_player_id):
		return false
	if filter.has("card_type"):
		match String(filter.card_type):
			"battle":
				if not CardUtils.is_battle(discarded_card):
					return false
			"strategy":
				if not CardUtils.is_strategy(discarded_card):
					return false
			"monster":
				if not CardUtils.is_monster(discarded_card):
					return false
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	return true


## Generic own-turn-only filter (on_invasion_observed, can_monster_advance,
## can_monster_invade, and other turn-gated overrides). Key: "own_turn".
static func passes_own_turn(filter: Dictionary, is_own_turn: bool) -> bool:
	if filter.is_empty():
		return true
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	return true


## "can_be_destroyed" / "protects_card_from_destruction" filter.
## Keys: "caused_by_opponent", "own_turn".
static func passes_destruction_gate(filter: Dictionary, is_own_turn: bool, active_effect_player_id: int, watcher_player_id: int) -> bool:
	if filter.is_empty():
		return true
	if not passes_cause_gate(filter, active_effect_player_id, watcher_player_id):
		return false
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	return true


## "prevents_opponent_monster_move" filter. Keys: "own_turn", "caused_by_opponent".
static func passes_prevents_monster_move(filter: Dictionary, is_own_turn: bool, active_effect_player_id: int, watcher_player_id: int) -> bool:
	if filter.is_empty():
		return true
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	if not passes_cause_gate(filter, active_effect_player_id, watcher_player_id):
		return false
	return true


## "get_strategy_hand_rank_modifier" filter. Keys: "own_turn", "target_is_owner".
static func passes_strategy_hand_rank_modifier(filter: Dictionary, is_own_turn: bool, target_is_owner: bool) -> bool:
	if filter.is_empty():
		return true
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	if filter.has("target_is_owner") and filter.target_is_owner != target_is_owner:
		return false
	return true


## "on_card_returned_from_discard" filter. Keys: "own_turn", "returned_by_opponent".
static func passes_card_returned(filter: Dictionary, is_own_turn: bool, returned_by_opponent: bool) -> bool:
	if filter.is_empty():
		return true
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	if filter.has("returned_by_opponent") and filter.returned_by_opponent != returned_by_opponent:
		return false
	return true


## "on_ally_zone_card_destroyed" / "on_opponent_zone_card_destroyed" filter.
## Keys: "column" ("monster" — destroyed zone must be in the watcher's monster
## column); "own_turn" (bool — gate by the watcher's turn ownership, e.g.
## EBP04-039 <Opponent's Turn>). `watcher_monster_zone` is the watcher's
## monster zone number (1-8; <= 0 means no anchor and the column filter
## fails). `is_cross_board` distinguishes ally (false, same side) vs opponent
## (true, cross-board).
static func passes_zone_destroyed(filter: Dictionary, watcher_monster_zone: int, zone_idx: int, is_cross_board: bool, is_own_turn: bool) -> bool:
	if filter.is_empty():
		return true
	if filter.has("own_turn") and filter.own_turn != is_own_turn:
		return false
	if filter.has("column"):
		var anchor: int = watcher_monster_zone - 1
		if anchor < 0:
			return false
		match String(filter.column):
			"monster":
				var allowed: Array[int]
				if is_cross_board:
					allowed = CardEffect.get_opponent_column_zones(anchor)
				else:
					allowed = CardEffect.get_column_zones(anchor)
				if zone_idx not in allowed:
					return false
	return true


## The condition keywords an automatic ability's filter can declare. Each is a
## continuous ability that makes the automatic ability active only while its
## condition holds (10.3.3), so the ability triggers only then (10.6.2).
## EffectModule.has_trigger (which TriggerDispatcher's collectors and the
## destruction engine's on-the-spot on_destroy ask) checks them when the
## trigger condition occurs — for every automatic ability, whatever its
## method — and never again: an ability already in standby resolves after the
## condition stops holding (10.6.7; ADR 0004). A new keyword is a key here and a clause in
## passes_condition_keywords.
const CONDITION_KEYWORDS: Array[String] = ["dominate", "awakening"]


## Whether `filter` declares any CONDITION_KEYWORDS key.
static func has_condition_keyword(filter: Dictionary) -> bool:
	for key in CONDITION_KEYWORDS:
		if filter.has(key):
			return true
	return false


## Condition-keyword filter for any automatic ability, against the master's
## board: `own_zone` / `opponent_zone` are the zone numbers of the master's
## and the opponent's invading monsters, `is_own_turn` whether it is the
## master's turn. Keys:
##  - "dominate": true — <Dominate> (12.10.2): own_zone is equal to or greater
##    than opponent_zone.
##  - "awakening": N — <Awakening N> (12.4.2): own_zone is N or greater. Or
##    {"own_turn": N, "opponent_turn": M} when one method carries two
##    <Awakening> abilities that differ by turn (EBP03-002); a turn missing
##    from the dict has no ability, so it fails.
static func passes_condition_keywords(filter: Dictionary, own_zone: int, opponent_zone: int,
		is_own_turn: bool) -> bool:
	if bool(filter.get("dominate", false)) and not is_dominate(own_zone, opponent_zone):
		return false
	if filter.has("awakening") and not is_awakening(own_zone, awakening_threshold(filter, is_own_turn)):
		return false
	return true


## The <Awakening N> threshold `filter` declares for this turn (see
## passes_condition_keywords); 0 when none applies.
static func awakening_threshold(filter: Dictionary, is_own_turn: bool) -> int:
	var value: Variant = filter.get("awakening", 0)
	if value is Dictionary:
		var by_turn: Dictionary = value
		var threshold: int = int(by_turn.get("own_turn" if is_own_turn else "opponent_turn", 0))
		# No ability on this turn: a threshold no zone reaches.
		return threshold if threshold > 0 else 99
	return int(value)


## <Dominate> (12.10.2), the one definition: the zone number of your invading
## monster is equal to or greater than the opponent's. EffectContext.is_dominate
## (continuous abilities) and passes_condition_keywords (automatic ones) read it.
static func is_dominate(own_zone: int, opponent_zone: int) -> bool:
	return own_zone >= opponent_zone


## <Awakening N> (12.4.2), the one definition: the zone number of your invading
## monster is N or greater. PlayerState.is_awakening (continuous abilities,
## bot hooks) and passes_condition_keywords (automatic ones) read it.
static func is_awakening(own_zone: int, threshold: int) -> bool:
	return own_zone >= threshold
