class_name EffectContext
extends RefCounted

## Context bundle passed to all CardEffect trigger methods.
## Provides access to game state, the card's owner, opponent, and the triggering card.

var game_state: GameState
var owner: PlayerState
var opponent: PlayerState
var card_data: Dictionary
var effect_handler: EffectHandler
var metadata: Dictionary = {}  ## Extra data set at collection time for deferred resolution
## Which printed ability of the method this context runs: the index into the
## method's declaration list (TriggerGate; 0 when it has one ability).
var ability: int = 0
## Set by EffectQueries for a context built inside in_counter_view: the
## counterer whose counter phase this context is evaluated in; -1 = live.
var counter_view_pid: int = -1
## The turn and phase this context is evaluated in: the counterer's counter
## phase under a counter view, else the live ones — read when asked, so a
## context kept until later (a standby entry resolving after its phase
## ended) sees the turn and phase it resolves in. Card scripts read turn
## and phase through these, never game_state directly.
var turn_player_id: int:
	get:
		return counter_view_pid if counter_view_pid >= 0 else game_state.current_player_id
var phase: CardEnums.GamePhase:
	get:
		return CardEnums.GamePhase.COUNTER if counter_view_pid >= 0 else game_state.current_phase


static func create(
	p_game_state: GameState,
	owner_id: int,
	p_card_data: Dictionary,
	p_effect_handler: EffectHandler
) -> EffectContext:
	var ctx := EffectContext.new()
	ctx.game_state = p_game_state
	ctx.owner = p_game_state.players[owner_id]
	ctx.opponent = p_game_state.players[1 - owner_id]
	ctx.card_data = p_card_data
	ctx.effect_handler = p_effect_handler
	return ctx


func field_rank(p_card_data: Dictionary, owner_player_id: int) -> int:
	## Get the effective rank of an in-play battle card, accounting for field rank modifiers.
	return effect_handler.queries.get_effective_field_rank(p_card_data, owner_player_id)


# --- Player identity ---

func is_owner(p_player_id: int) -> bool:
	return p_player_id == owner.player_id


func is_opponent(p_player_id: int) -> bool:
	return p_player_id == opponent.player_id


# --- Turn ownership ---

func is_own_turn() -> bool:
	return turn_player_id == owner.player_id


func is_opponent_turn() -> bool:
	return turn_player_id == opponent.player_id


func is_turn(p_player_id: int) -> bool:
	return turn_player_id == p_player_id


# --- Awakening (rule-text shorthand for owner.monster_zone >= threshold) ---

func is_awakening(threshold: int) -> bool:
	return owner.is_awakening(threshold)


func is_dominate() -> bool:
	## <Dominate> (early fan translations: "Overwhelm"), 12.10.2: active while
	## the zone number of owner's invading monster is equal to or greater than
	## the opponent's.
	return TriggerFilters.is_dominate(owner.monster_zone, opponent.monster_zone)


# --- Monster stack ---

func has_monster_stack(min_count: int) -> bool:
	return owner.has_monster_stack(min_count)


# --- Rage ---

func has_rage() -> bool:
	return owner.has_rage()


func opponent_has_rage() -> bool:
	return opponent.has_rage()


# --- Column queries ---

# --- Public choices ---

func announce_zone_choice(player: PlayerState, zone_idx: int) -> void:
	## Make `player`'s zone choice public (card text like "each player
	## chooses…" / "declare" — ESD03-008): log it and highlight the zone on
	## both players' boards. The highlight stays on — the caller clears it
	## with effect_handler.unhighlight_zone_card when the effect finishes.
	var card := player.get_zone_top_card(zone_idx)
	if card.is_empty():
		return
	effect_handler.log_message.emit(GameLog.effect_chose_zone(
		player.player_id, card_data.get("id", ""), zone_idx, card.get("id", "")))
	effect_handler.highlight_zone_card(player.player_id, zone_idx)


# --- Mill ---

func mill(count: int = 1, show_reveal: bool = true) -> Array[Dictionary]:
	## Send the top `count` cards from owner's deck to the discard pile.
	## Returns the milled cards (empty if the deck was empty). Flies them
	## (CardFlight.CAUSE_EFFECT_DISCARD, deck → discard pile). Logs an
	## effect_milled_cards entry attributed to ctx.card_data. When `show_reveal`
	## is true (default) the milled cards are shown to the player via
	## reveal_cards; pass false when the caller has already presented the
	## cards (e.g. EBP03-031 prompts before milling).
	var milled := owner.mill_cards(count)
	CardFlight.emit(effect_handler.events, milled, LogPlace.location(owner.player_id, LogPlace.AREA_DECK),
			LogPlace.location(owner.player_id, LogPlace.AREA_DISCARD), CardFlight.CAUSE_EFFECT_DISCARD)
	if not milled.is_empty():
		effect_handler.log_message.emit(
			GameLog.effect_milled_cards(owner.player_id, card_data.get("id", ""), milled))
		if show_reveal:
			await effect_handler.reveal_cards(owner.player_id, milled, tr("STR_EFF_DISCARDED_PILE"))
	return milled


func mill_one(show_reveal: bool = true) -> Dictionary:
	## Send the top card of owner's deck to the discard pile and return it.
	## Returns {} if the deck was empty. See mill() for `show_reveal` semantics.
	var milled := await mill(1, show_reveal)
	return milled[0] if not milled.is_empty() else {}


# --- Column queries ---

func get_opponent_column_zones_with_cards(zone_idx: int) -> Array[int]:
	## The opponent's column-zone indices that map to zone_idx and currently hold a battle card.
	return CardEffect.get_opponent_column_zones_with_cards(opponent, zone_idx)
