class_name RulesEngine
extends RefCounted

## Pure validation logic for the Godzilla TCG. No side effects.
##
## Effect-driven adjustments (rank modifiers, blocked zones, play
## restrictions, ...) come from the injected EffectQueries — the read-only
## aggregation layer over active card effects. `queries` must be bound to the
## same GameState the validation methods receive; TurnManager wires it from
## EffectHandler.queries. Cards without effect scripts contribute nothing,
## so a state without effects behaves identically to the base rules.

var queries: EffectQueries


# --- Table-dependent turn numbers (All Together: AT-5.3) ---

## The start-phase draw (7.2.2): the highest rank among `player_id`'s
## opponents' monsters — at All Together every opponent (AT-5.3.1; changes
## 7.2.2), at Head-to-head the opponent's monster rank.
static func start_phase_draw_count(state: GameState, player_id: int) -> int:
	var count: int = 0
	for opponent in state.get_opponents(player_id):
		count = maxi(count, opponent.get_monster_rank())
	return count


## The highest original rank of a battle card `player_id` may play (8.2.1):
## the zone of the most advanced opponent's monster — at All Together every
## opponent's (AT-5.3.2.1; changes 8.2.1), at Head-to-head the opponent's
## monster zone. Modifiers are the caller's (RulesEngine, EffectQueries).
static func battle_rank_limit(state: GameState, player_id: int) -> int:
	return state.most_advanced_zone(state.get_opponents(player_id))


## Whether `card`, still in `player`'s hand, may be played into `zone_index`
## by rank without its own play-rank reduction — what a declined optional
## play cost leaves (CardEffect.apply_play_cost: EBP04-045, ESC01-001;
## hunterdurbin/godzilla-sim-issue-tracker#333): the rank cost
## can_play_battle_card_at_zone checks, less EffectQueries.get_own_play_rank_modifier;
## every other modifier and the card's zone modifier stay. Rule legality is
## not re-asked (the play was offered).
static func battle_rank_fits_without_own_reduction(q: EffectQueries, player: PlayerState,
		card: Dictionary, zone_index: int) -> bool:
	return _battle_rank_fits(q, player, card, zone_index, false)


## The rank cost of playing battle card `card` from `player`'s hand into
## `zone_index` (_battle_rank_zones, one zone).
static func _battle_rank_fits(q: EffectQueries, player: PlayerState, card: Dictionary,
		zone_index: int, with_own: bool) -> bool:
	return not _battle_rank_zones(q, player, card, [zone_index], with_own).is_empty()


## Those of `zones` whose rank cost battle card `card` meets from `player`'s
## hand (8.2.1; at All Together against the most advanced opponent's
## zone, AT-5.3.2.1): its rank with the play-rank modifiers and its zone
## modifier is at most battle_rank_limit. A zone whose battle card hosts the
## card on top ignores its rank (EBP05-031), as does a card whose own text
## lets it (EffectQueries.ignores_play_rank, EBP05-060). `with_own` false
## leaves out the card's own self-modifier (battle_rank_fits_without_own_reduction).
static func _battle_rank_zones(q: EffectQueries, player: PlayerState, card: Dictionary,
		zones: Array[int], with_own: bool) -> Array[int]:
	if zones.is_empty() or q.ignores_play_rank(player.player_id, card):
		return zones
	var rank: int = int(card.get("rank", 99)) + q.get_play_rank_modifier(player.player_id, card)
	if not with_own:
		rank -= q.get_own_play_rank_modifier(player.player_id, card)
	var limit := battle_rank_limit(q.game_state, player.player_id)
	var fits: Array[int] = []
	for zi in zones:
		if rank + q.get_zone_play_rank_modifier(player.player_id, card, zi) <= limit \
				or q.is_play_on_top_hosted(player.player_id, card, zi):
			fits.append(zi)
	return fits


## The hand size the end-phase draw refills to (7.5.4): 5; at All Together,
## after the advance, the monster's zone number when it is in zones 6–8
## (AT-5.3.3.1, AT-5.3.3.2; changes 7.5.4).
static func end_phase_hand_size(state: GameState, player_id: int) -> int:
	if not state.is_all_together():
		return 5
	return maxi(5, mini(state.players[player_id].monster_zone, 8))


func get_valid_actions(state: GameState) -> Array:
	var actions: Array = [CardEnums.ActionType.PASS]
	var player := state.get_current_player()
	var opponent := any_opponent(state, player)

	# Can play battle card?
	if not get_playable_battle_cards(player, opponent).is_empty():
		actions.append(CardEnums.ActionType.PLAY_BATTLE)

	# Can activate strategy?
	if not get_playable_strategy_cards(player).is_empty():
		actions.append(CardEnums.ActionType.PLAY_STRATEGY)

	# Can gain rage? (has a monster card in hand to discard)
	if not get_monster_cards_for_rage(player).is_empty():
		actions.append(CardEnums.ActionType.GAIN_RAGE)

	# Can play monster? (same rank + matching trait as current monster)
	if not get_playable_monsters(player).is_empty():
		actions.append(CardEnums.ActionType.PLAY_MONSTER)

	# Can invade? (has any card to discard with invasion_icon > 0, hasn't invaded this turn)
	if _can_invade(player):
		# Check if opponent's cards block invasion (e.g. EBP02-068 column lock)
		if _opponents_invasion_blocker(player).is_empty():
			actions.append(CardEnums.ActionType.INVADE)

	return actions


## Server-side parameter validation for a submitted action: the action must
## be in the current valid set and its indices must match what the same
## queries the action context was built from would allow. Pure — no side
## effects, safe to call before ActionHandler.execute().
func validate_action(state: GameState, action: CardEnums.ActionType, params: Dictionary) -> bool:
	if not get_valid_actions(state).has(action):
		return false
	var player := state.get_current_player()
	var opponent := any_opponent(state, player)
	var hand_index: int = int(params.get("hand_index", -1))
	match action:
		CardEnums.ActionType.PASS:
			return true
		CardEnums.ActionType.PLAY_BATTLE:
			if not get_playable_battle_cards(player, opponent).has(hand_index):
				return false
			var card: Dictionary = player.hand[hand_index]
			return get_valid_zones_for_card(card, player, opponent).has(int(params.get("zone_index", -1)))
		CardEnums.ActionType.PLAY_STRATEGY:
			if not get_playable_strategy_cards(player).has(hand_index):
				return false
			# 10.5.2.1.3: the strategy zone the player indicated must be free.
			# Omitted, the engine takes the first empty one.
			return not params.has("strategy_index") \
					or player.get_empty_strategy_zone_indices().has(int(params["strategy_index"]))
		CardEnums.ActionType.GAIN_RAGE:
			return get_monster_cards_for_rage(player).has(hand_index)
		CardEnums.ActionType.PLAY_MONSTER:
			return get_playable_monsters(player).has(hand_index)
		CardEnums.ActionType.INVADE:
			return get_discardable_cards_for_invade(player, opponent).has(hand_index)
	return false


func get_playable_battle_cards(player: PlayerState, opponent: PlayerState) -> Array[int]:
	## Hand indices of the battle cards the Play action offers: free of a play
	## restriction (e.g. EBP01-073's discard pile requirement) and with at
	## least one zone they may be played into (get_valid_zones_for_card).
	## Playing one indicates "1 of your zones that your invading monster does
	## not occupy" (10.5.2.1.2), so a card none of whose zones is legal cannot
	## be played: EBP04-067 (zone 8 only) while the player's monster holds
	## zone 8, or an opponent blocks it (EBP02-055)
	## (hunterdurbin/godzilla-sim-issue-tracker#381).
	var indices: Array[int] = []
	for i in range(player.hand.size()):
		var card: Dictionary = player.hand[i]
		if CardUtils.is_battle(card) and queries.can_card_be_played(player.player_id, card) \
				and not get_valid_zones_for_card(card, player, opponent).is_empty():
			indices.append(i)
	return indices


func get_valid_zones_for_battle_card(player: PlayerState, _opponent: PlayerState) -> Array[int]:
	## Returns zone indices (0-7) any battle card may be played into by the
	## Play action, by rule (EnterZone owns rule legality: not the monster's
	## zone, not a zone an opponent blocks — at All Together every opponent's,
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 13). Occupied zones
	## are legal: the play overloads them (11.5). Like every Play / Invade
	## rule here, it reads the player's opponents (GameState.get_opponents),
	## whichever `opponent` the caller named.
	return EnterZone.rule_legal_zones(queries, player, {}, false)


func get_valid_zones_for_card(card: Dictionary, player: PlayerState, _opponent: PlayerState) -> Array[int]:
	## The zone indices battle card `card` may be played into: every zone
	## can_play_battle_card_at_zone accepts (rule legality, the card's own zone
	## limit included, and the rank cost).
	if not CardUtils.is_battle(card):
		return []
	return _battle_rank_zones(queries, player, card,
			EnterZone.rule_legal_zones(queries, player, card, false), true)


func can_play_battle_card_at_zone(card: Dictionary, zone_index: int, player: PlayerState, _opponent: PlayerState) -> bool:
	## Cost legality (rank vs the opponent's monster zone, 8.2.1 — at All
	## Together the most advanced opponent's, AT-5.3.2.1 — with modifiers:
	## _battle_rank_zones) is checked here; rule legality is asked of EnterZone.
	if card.get("card_type") != CardEnums.CardType.BATTLE:
		return false
	if not _battle_rank_fits(queries, player, card, zone_index, true):
		return false
	return EnterZone.is_rule_legal(queries, player, card, zone_index, false)


func get_playable_strategy_cards(player: PlayerState) -> Array[int]:
	## Returns hand indices of strategy cards that can be activated
	return _activatable_strategy_cards(player, true)


func get_strategy_cards_locked_by_opponent(player: PlayerState) -> Array[int]:
	## Hand indices of strategy cards the Activate action would offer but for
	## an opponent's per-card lock (is_opponent_strategy_card_blocked,
	## EBP05-045) — what that lock keeps from the player right now.
	var locked: Array[int] = []
	for i in _activatable_strategy_cards(player, false):
		if queries.is_opponent_strategy_card_blocked(player.player_id, player.hand[i]):
			locked.append(i)
	return locked


func get_battle_cards_raised_out_by_opponent(player: PlayerState, opponent: PlayerState) -> Array[int]:
	## Hand indices of battle cards the Play action would offer but for the
	## opponent's rank raise on the hand (EffectQueries.
	## get_opponent_battle_hand_rank_breakdown, EBP05-065): not playable now,
	## free of a play restriction, with a rule-legal zone, and their rank
	## without the raise fits the opponent's monster zone.
	var kept_out: Array[int] = []
	var playable := get_playable_battle_cards(player, opponent)
	for i in range(player.hand.size()):
		var card: Dictionary = player.hand[i]
		if not CardUtils.is_battle(card) or i in playable \
				or not queries.can_card_be_played(player.player_id, card):
			continue
		var raise: int = 0
		for entry: Dictionary in queries.get_opponent_battle_hand_rank_breakdown(player.player_id, card):
			raise += maxi(0, int(entry.get("amount", 0)))
		if raise == 0:
			continue
		if EnterZone.rule_legal_zones(queries, player, card, false).is_empty():
			continue  # no zone may take it, whatever its rank
		var rank: int = int(card.get("rank", 99)) + queries.get_play_rank_modifier(player.player_id, card) - raise
		if rank <= battle_rank_limit(queries.game_state, player.player_id):
			kept_out.append(i)
	return kept_out


func strategy_lock_blocker(player: PlayerState) -> Dictionary:
	## The opponent's card whose lock on every strategy play
	## (blocks_opponent_strategy_plays, EBP02-070) keeps `player` from the
	## Activate action now, or {} when nothing locks or `player` has no empty
	## strategy zone to play into anyway. TurnManager logs it when the main
	## phase passes, like invasion_blocker. Only public state counts: whether
	## the hand holds a strategy card that could be played does not, or the
	## line would reveal the hidden hand
	## (hunterdurbin/godzilla-sim-issue-tracker#123 row 26).
	if not player.has_empty_strategy_zone():
		return {}
	return queries.opponent_strategy_plays_blocker(player.player_id)


func strategy_rank_locks(player: PlayerState) -> Array[Dictionary]:
	## The opponent's per-card strategy locks (EBP05-045) that apply to
	## `player` now, as {card, rank}: the original rank each keeps from the
	## Activate action. TurnManager logs them when the main phase passes,
	## like strategy_lock_blocker, and from public state only: neither the
	## hand nor whether that rank fits the monster zone counts. (No empty
	## strategy zone check: a lock that applies needs no strategy in play.)
	## (hunterdurbin/godzilla-sim-issue-tracker#134,
	## hunterdurbin/godzilla-sim-issue-tracker#123 row 26).
	return queries.opponent_strategy_rank_locks(player.player_id)


func _activatable_strategy_cards(player: PlayerState, honour_card_locks: bool) -> Array[int]:
	var indices: Array[int] = []
	if not player.has_empty_strategy_zone():
		return indices
	# Check if opponent blocks strategy plays (e.g. EBP02-070)
	if queries.are_opponent_strategy_plays_blocked(player.player_id):
		return indices
	for i in range(player.hand.size()):
		var card: Dictionary = player.hand[i]
		if card.get("card_type") == CardEnums.CardType.STRATEGY:
			# A per-card lock from the opponent (EBP05-045).
			if honour_card_locks and queries.is_opponent_strategy_card_blocked(player.player_id, card):
				continue
			var effective_rank: int = card.get("rank", 99)
			effective_rank += queries.get_play_rank_modifier(player.player_id, card)
			effective_rank += queries.get_strategy_hand_rank_modifier(player.player_id, card)
			if effective_rank <= player.monster_zone or queries.ignores_play_rank(player.player_id, card):
				indices.append(i)
	return indices


func get_discardable_cards_for_invade(player: PlayerState, _opponent: PlayerState) -> Array[int]:
	## Returns hand indices of cards that can be discarded for invasion
	var indices: Array[int] = []
	if player.has_invaded_this_turn:
		return indices
	if queries.is_own_invasion_blocked(player.player_id):
		return indices
	if not _opponents_invasion_blocker(player).is_empty():
		return indices
	# Note: a fully blocked invasion (monster at 8 with opponent zone-8 battle card)
	# is still permitted as a discard-only invade for hand cycling. _invade skips
	# `<when invading>` and other movement-triggered effects when no zones are
	# crossed, so this is just a free discard with the invasion cost paid.
	# Q674/Q754: "Q: Your opponent has a battle card in their Zone 8. Can your
	# monster card in Zone 8 with a 【When Invading】 ability “discard a card to
	# invade, not advance, but activate only the ability”? A: No, you may not."
	for i in range(player.hand.size()):
		if player.hand[i].get("invasion_icon", 0) > 0:
			indices.append(i)
	return indices


func invasion_blocker(player: PlayerState) -> Dictionary:
	## The card whose block alone keeps `player` from the Invade action now
	## — their own (`can_monster_invade`, Biollante Rose Form) before an
	## opponent's (`prevents_opponent_invasion`, EBP02-068; at All Together
	## every opponent's, the first clockwise from the player's left:
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 13) — as {card,
	## owner}, or {} when nothing blocks or the player already invaded this
	## turn. TurnManager logs it when the main phase passes. Only public
	## state counts: whether the hand holds a card that pays the cost does
	## not, or the line would reveal the hidden hand
	## (hunterdurbin/godzilla-sim-issue-tracker#123 row 26).
	if player.has_invaded_this_turn:
		return {}
	var own := queries.own_invasion_blocker(player.player_id)
	if not own.is_empty():
		return {"card": own, "owner": player.player_id}
	return _opponents_invasion_blocker(player)


# --- Who "the opponent" is for the Play and Invade rules ---

static func any_opponent(state: GameState, player: PlayerState) -> PlayerState:
	## The `opponent` argument the Play / Invade rules take, for callers
	## that hold the state: at Head-to-head the opponent; at All Together
	## the first opponent clockwise, though every rule reads every opponent
	## (GameState.get_opponents) whichever one it is named.
	return state.get_opponents(player.player_id)[0]


func _opponents_invasion_blocker(player: PlayerState) -> Dictionary:
	## The first opponent's card, clockwise from `player`'s left, that keeps
	## `player` from invading (EffectQueries.invasion_blocker, EBP02-068), as
	## {card, owner}, or {} (hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	for other in queries.game_state.get_opponents(player.player_id):
		var theirs := queries.invasion_blocker(other.player_id, player.player_id)
		if not theirs.is_empty():
			return {"card": theirs, "owner": other.player_id}
	return {}


func get_monster_cards_for_rage(player: PlayerState) -> Array[int]:
	## Returns hand indices of monster cards that can be discarded for rage
	var indices: Array[int] = []
	for i in range(player.hand.size()):
		if player.hand[i].get("card_type") == CardEnums.CardType.MONSTER:
			indices.append(i)
	return indices


func get_playable_monsters(player: PlayerState) -> Array[int]:
	## Returns hand indices of monster cards that can be played onto the invading monster.
	## Includes Burst monsters: a card with Burst N can be played when current monster is rank N.
	## Limited to 1 monster play per turn (including burst). None while the
	## topmost monster card is an <Overlord> (EnterZone.can_play_monster_on_top).
	## Q654/Q773: "Q: Can you play monster cards via 【Burst】 any number of times
	## in the same turn? A: No, you may not. As with a normal play, you can use
	## 【Burst】 only once in each of your turns. Once you play a monster via
	## 【Burst】, you cannot use 【Burst】 or play a monster normally for the rest
	## of that turn." Q771: a 【Burst】 monster of the same rank as the current
	## monster cannot be played with Burst instead of normally (it is listed
	## once, as a normal play: Burst applies only to a rank mismatch).
	var indices: Array[int] = []
	var cur_rank: int = player.current_monster.get("rank", 0)
	var cur_traits: Array = player.current_monster.get("traits", [])

	if player.has_played_monster_this_turn:
		return indices
	if not EnterZone.can_play_monster_on_top(player, queries):
		return indices  # <Overlord> topmost: no normal, Burst or alternate-cost play

	for i in range(player.hand.size()):
		var card: Dictionary = player.hand[i]
		if card.get("card_type") != CardEnums.CardType.MONSTER:
			continue
		if not _traits_overlap(card.get("traits", []), cur_traits):
			continue
		# Normal play: same rank
		if card.get("rank") == cur_rank:
			indices.append(i)
			continue
		# Burst play: card's burst rank matches current monster rank
		if queries.get_burst_rank(card) == cur_rank:
			indices.append(i)
			continue
		# Alternate play cost (e.g. EBP04-012 Biollante Plant Beast Form)
		if queries.can_monster_be_played_from_hand(player.player_id, card):
			indices.append(i)
	return indices


func check_win_condition(state: GameState) -> int:
	## Returns winner player_id, or -1 if no winner yet. At an All Together
	## table one player wins: when several meet a win condition at once, the
	## first in clockwise order from the turn player (AT-3.3; changes 1.2.1;
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 18). Head-to-head
	## keeps its seat order.
	var order: Array[int] = state.seat_order_from(state.current_player_id) \
			if state.is_all_together() else state.seat_order_from(0)
	for i in order:
		if state.players[i].monster_zone > 8:
			# Invasion victory unless a battle card holds the zone 8 of the
			# player invaded into: the opponent, at All Together the previous
			# player (AT-3.1.2, AT-5.3.2.2; changes 5.13.1.1;
			# hunterdurbin/godzilla-sim-issue-tracker#211 row 10).
			var invaded := state.players[state.previous_player(i)]
			if not invaded.zone_has_battle_card(7):  # Zone 8 = index 7
				return i
	return -1


static func winner_when_player_loses(state: GameState, loser_id: int) -> int:
	## Who wins when an effect makes `loser_id` lose the game (1.2.4): at
	## Head-to-head the opponent (1.2.1). An All Together match has one
	## winner and nobody is eliminated: the turn player wins instead
	## (EBP03-013's ruling, scripts/cards/all_together/ledger.md), or, when
	## the loser is the turn player, the first player clockwise from them
	## (AT-3.3; hunterdurbin/godzilla-sim-issue-tracker#211 row 18).
	for pid in state.seat_order_from(state.current_player_id):
		if pid != loser_id:
			return pid
	return -1


# --- Counter rules (5.15) ---

## The current player's counter numbers against the counter opponent's
## monster (see counter_numbers; GameState.get_counter_opponent, AT-5.4.1).
## CounterResolver decides the outcome branch from these.
func compute_counter_numbers(state: GameState) -> Dictionary:
	return counter_numbers(queries, state.get_current_player(), state.get_counter_opponent())


## `counterer`'s counter numbers against `defender`'s monster:
## {total_cp, threat, rage_threat, effect_threat, immunity_threshold,
## prevented, gap, lands}. The one place the counter terms are summed: the
## bots and the board's CP/threat numbers read it too. The totals are the
## Total breakdown's (TotalBreakdown, reached through the injected queries:
## `q.totals`): total_cp is the sum of the counterer's counter power Shares
## (a battle card that cannot engage, 5.16.1, adds 0), threat the sum of the
## defender's threat level Shares. The effects are evaluated as of
## `counterer`'s counter phase (EffectQueries.in_counter_view) from any
## phase or turn, so turn-gated effects and the counter-phase-only
## engagement restriction apply as they will in that counter. The game state
## is not changed. A null `q` gives the printed numbers. `projected_cp` is CP
## a caller expects the counterer to add before that counter (the KAIJU
## planner's opponent growth); it counts toward total_cp and so toward a
## CP-conditional prevention.
static func counter_numbers(q: EffectQueries, counterer: PlayerState, defender: PlayerState,
		projected_cp: int = 0) -> Dictionary:
	var total_cp: int = counterer.get_total_counter_power() + projected_cp
	var threat: int = defender.get_threat_level()
	# Threat breakdown for the log (base printed threat + rage + effect modifiers).
	# rage_threat is the universal +5000-per-Rage term every monster carries.
	var rage_threat: int = defender.rage * 5000
	var effect_threat: int = 0
	var immunity_threshold: int = 0
	var prevented := false
	if q:
		var terms: Dictionary = q.in_counter_view(counterer.player_id,
				func() -> Dictionary: return _effect_terms(q, counterer.player_id, defender.player_id, projected_cp))
		total_cp = terms["total_cp"]
		effect_threat = int(terms["threat"]) - threat
		threat = terms["threat"]
		immunity_threshold = terms["immunity_threshold"]
		prevented = terms["prevented"]
	return {
		"total_cp": total_cp,
		"threat": threat,
		"rage_threat": rage_threat,
		"effect_threat": effect_threat,
		"immunity_threshold": immunity_threshold,
		"prevented": prevented,
		# Derived: threat minus CP (positive = the counterer falls short), and
		# whether the counter happens at all (immunity still retreats, so it
		# counts as landing).
		"gap": threat - total_cp,
		"lands": not prevented and total_cp >= threat,
	}


## The effect terms of counter_numbers, read inside the counterer's view.
static func _effect_terms(q: EffectQueries, counterer_id: int, defender_id: int,
		projected_cp: int) -> Dictionary:
	var total_cp: int = TotalBreakdown.sum(q.totals.cp(counterer_id)) + projected_cp
	return {
		"total_cp": total_cp,
		"threat": TotalBreakdown.sum(q.totals.threat(defender_id)),
		"immunity_threshold": q.get_counter_immunity_threshold(defender_id),
		# Full counter prevention (e.g. EBP04-014/031/032): no retreat, no rank
		# up — counter simply doesn't happen. Distinct from counter immunity
		# which still retreats. May be CP-conditional, hence total_cp.
		"prevented": q.is_counter_prevented(defender_id, total_cp),
	}


## Monster-deck indices the countered player may rank up to (5.15.1.2): the
## next rank with a shared trait, or a monster whose can_play_as_monster()
## alternate cost bridges the traits (e.g. EBP04-033/034 "play on top of
## Monster X" — their [Kaizer Ghidorah] trait does not overlap [Monster X]).
## None while the topmost monster card is an <Overlord>
## (EnterZone.can_play_monster_on_top). Empty means the counter wins the game (5.15.1.2.1).
func get_rank_up_candidates(player: PlayerState) -> Array[int]:
	var valid_indices: Array[int] = []
	if not EnterZone.can_play_monster_on_top(player, queries):
		return valid_indices  # <Overlord> topmost: never ranks up, at any rank
	var next_rank: int = player.current_monster.get("rank", 1) + 1
	var cur_traits: Array = player.current_monster.get("traits", [])
	for i in range(player.monster_deck.size()):
		var m: Dictionary = player.monster_deck[i]
		if m.get("rank") != next_rank:
			continue
		var trait_ok := _traits_overlap(m.get("traits", []), cur_traits)
		if not trait_ok and queries:
			trait_ok = queries.can_play_as_monster(player.player_id, m)
		if trait_ok:
			valid_indices.append(i)
	return valid_indices


## True when a counter against this player would force a rank-up rather
## than win the game (5.15.1.2.1): the predicate form of
## get_rank_up_candidates, the rule CounterResolver applies.
func can_opponent_rank_up(player: PlayerState) -> bool:
	return not get_rank_up_candidates(player).is_empty()


## True when the two trait lists share at least one trait (monster play
## and rank-up both require it, absent an alternate cost).
static func _traits_overlap(traits_a: Array, traits_b: Array) -> bool:
	for t in traits_a:
		if t in traits_b:
			return true
	return false


# --- Private helpers ---

func _can_invade(player: PlayerState) -> bool:
	if player.has_invaded_this_turn:
		return false
	# Check if monster prevents its own invasion (e.g. Biollante Rose Form)
	if queries.is_own_invasion_blocked(player.player_id):
		return false
	# Note: a defended opponent zone 8 does NOT block the action — the invade
	# still resolves as a discard-only invade (monster just doesn't advance;
	# no <When Invading>, Q674/Q754).
	return _has_invasion_card(player)


func _has_invasion_card(player: PlayerState) -> bool:
	## Whether a card in the hand could pay the invasion cost.
	for card in player.hand:
		if card.get("invasion_icon", 0) > 0:
			return true
	return false
