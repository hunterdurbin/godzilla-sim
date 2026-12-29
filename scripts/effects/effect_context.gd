class_name EffectContext
extends RefCounted

## Context bundle passed to all CardEffect trigger methods.
## Provides access to game state, the card's owner, opponent, and the triggering card.

var game_state: GameState
var owner: PlayerState
## "Your opponent". At Head-to-head the one opponent. At an All Together
## table, for every opponent scope: the opponent the event that set the
## ability off, or the query, named (opponent_named); else the one player of
## the opponent pool when it holds one — the turn player on an opponent's
## turn (AT-6.1.1), the counter opponent in the owner's counter phase
## (AT-6.1.2). A larger pool (the owner's own turn) leaves it to the scope
## (docs/adr/0011, hunterdurbin/godzilla-sim-issue-tracker#211 rows 7, 12):
## the engine resolves it before a SINGLE effect resolves
## (EffectModule.resolve_opponent); until then, and for every other scope, it
## is the previous player, and a PICK_ANY or EACH script reads `opponents`.
## Read when asked, like `opponents`.
var opponent: PlayerState:
	get:
		if opponent_named or game_state == null or not game_state.is_all_together():
			return opponent
		var pool := opponents
		return pool[0] if pool.size() == 1 else opponent
## Whether `opponent` is the one the triggering event or query named (an
## opponent watcher's TriggerEvent.against, the controller of the effect that
## set off a "by your opponent's effect" ability, an `*opponent*` hook asked
## about one opponent): resolve_opponent keeps it, as no choice is needed
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 7). Set by name_opponent.
var opponent_named: bool = false
## The opponent pool (hunterdurbin/godzilla-sim-issue-tracker#211 row 6,
## AT-6.1): every opponent on the owner's own turn, only the turn player on
## an opponent's turn, only the counter opponent in the owner's counter
## phase. Read when asked, in the turn and phase this context is evaluated
## in (see turn_player_id). At Head-to-head, [opponent].
var opponents: Array[PlayerState]:
	get:
		return game_state.opponent_pool(owner.player_id, turn_player_id, phase, is_live)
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
## Whether turn_player_id and phase are the live turn (EffectQueries.
## is_live_view): a counter view of another seat is not, so the live counter
## opponent and isolation do not apply to it
## (hunterdurbin/godzilla-sim-issue-tracker#271).
var is_live: bool:
	get:
		return EffectQueries.is_live_view(game_state, counter_view_pid)


static func create(
	p_game_state: GameState,
	owner_id: int,
	p_card_data: Dictionary,
	p_effect_handler: EffectHandler
) -> EffectContext:
	var ctx := EffectContext.new()
	ctx.game_state = p_game_state
	ctx.owner = p_game_state.players[owner_id]
	ctx.opponent = p_game_state.players[p_game_state.previous_player(owner_id)]
	ctx.card_data = p_card_data
	ctx.effect_handler = p_effect_handler
	return ctx


func name_opponent(player: PlayerState) -> void:
	## Make `player` this context's opponent, named by its event or query
	## (opponent_named): SINGLE resolution leaves it be.
	opponent = player
	opponent_named = true


func field_rank(p_card_data: Dictionary, owner_player_id: int) -> int:
	## Get the effective rank of an in-play battle card, accounting for field rank modifiers.
	return effect_handler.queries.get_effective_field_rank(p_card_data, owner_player_id)


# --- Player identity ---

func is_owner(p_player_id: int) -> bool:
	return p_player_id == owner.player_id


func is_opponent(p_player_id: int) -> bool:
	## Whether `p_player_id` is one of the owner's opponents: any other seat
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13). At Head-to-head,
	## the opponent.
	return p_player_id >= 0 and p_player_id < game_state.seat_count() and p_player_id != owner.player_id


func swept_opponents() -> Array[PlayerState]:
	## The opponents an effect on each player's cards covers ("each player",
	## "both players"): it chooses no opponent, so every one of them on
	## anyone's turn (AT-6.2), not only the opponent pool; in a counter phase
	## the isolated players are left out (AT-5.4.2;
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 6). Clockwise from the
	## owner's left. At Head-to-head, [opponent].
	var pid := owner.player_id
	return game_state.get_opponents(pid) if is_live else game_state.every_opponent(pid)


func you_and_opponents() -> Array[PlayerState]:
	## "Both players" / "each player": the owner and swept_opponents, in seat
	## order. At Head-to-head, both players.
	var swept := swept_opponents()
	var out: Array[PlayerState] = []
	for player in game_state.players:
		if player == owner or player in swept:
			out.append(player)
	return out


# --- Turn ownership ---

func is_own_turn() -> bool:
	return turn_player_id == owner.player_id


func is_opponent_turn() -> bool:
	## <Opponent's Turn>: any turn that is not the owner's
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	return turn_player_id != owner.player_id


func is_turn(p_player_id: int) -> bool:
	return turn_player_id == p_player_id


# --- Awakening (rule-text shorthand for owner.monster_zone >= threshold) ---

func is_awakening(threshold: int) -> bool:
	return owner.is_awakening(threshold)


func is_dominate() -> bool:
	## <Dominate> (early fan translations: "Overwhelm"), 12.10.2: active while
	## the zone number of owner's invading monster is equal to or greater than
	## the opponent's — at All Together the opponent pool's most advanced, in
	## the turn and phase this context is evaluated in
	## (TriggerFilters.dominate_holds; provisional:
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 14).
	return TriggerFilters.dominate_holds(game_state, owner.player_id, turn_player_id, phase, is_live)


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
	## (CardMover.mill: deck → discard pile). Logs an
	## effect_milled_cards entry attributed to ctx.card_data. When `show_reveal`
	## is true (default) the milled cards are shown to the player via
	## reveal_cards; pass false when the caller has already presented the
	## cards (e.g. EBP03-031 prompts before milling).
	var milled := effect_handler.mover.mill(owner.player_id, count)
	if not milled.is_empty():
		effect_handler.log_message.emit(
			GameLog.effect_milled_cards(owner.player_id, card_data.get("id", ""), milled))
		if show_reveal:
			await effect_handler.reveal_cards(owner.player_id, milled, "STR_EFF_DISCARDED_PILE")
	return milled


func mill_one(show_reveal: bool = true) -> Dictionary:
	## Send the top card of owner's deck to the discard pile and return it.
	## Returns {} if the deck was empty. See mill() for `show_reveal` semantics.
	var milled := await mill(1, show_reveal)
	return milled[0] if not milled.is_empty() else {}


# --- Column queries ---

func get_opponent_column_zones_with_cards(zone_idx: int) -> Array[int]:
	## The opponent's column-zone indices that map to zone_idx and currently hold a battle card:
	## the column shared with ctx.opponent, the opponent the effect resolves
	## against (pairwise, hunterdurbin/godzilla-sim-issue-tracker#211 row 9).
	return CardEffect.get_opponent_column_zones_with_cards(opponent, zone_idx)
