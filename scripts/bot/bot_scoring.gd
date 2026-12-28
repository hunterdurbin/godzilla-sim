extends RefCounted
## Bot card, synergy, rank-up and choice scoring — method bodies moved verbatim from bot_player.gd
## (Phase 7 split); BotPlayer state/methods are reached via `_bot`.
## Weak back-reference: BotPlayer owns this helper strongly, so a strong
## ref back would form an uncollectable RefCounted cycle.

## The bot_can_fulfill_* hooks that take the bot's EffectHandler as a third
## argument (CardEffect: hints that ask the engine, e.g. EBP05-062's Rage
## floor); the rest take (owner, opponent).
const _HANDLER_FULFILL_METHODS: Array[StringName] = [
	&"bot_can_fulfill_on_enter",
	&"bot_can_fulfill_on_when_invading",
	&"bot_can_fulfill_on_phase_start",
	&"bot_can_fulfill_on_invasion_observed",
]

## Cards whose ability the bot plays ahead of its other waiting ones, in this
## order: Destroy All Monsters, Oxygen Destroyer.
const RESOLVES_FIRST: Array[String] = ["EBP01-076", "EBP01-077"]

var _bot_ref: WeakRef
var _bot: BotPlayer:
	get:
		return _bot_ref.get_ref()


func _init(bot) -> void:
	_bot_ref = weakref(bot)


func _score_card(card: Dictionary, player: PlayerState, opponent: PlayerState, near_winning: bool, z8_blocked: bool) -> int:
	var score: int = _bot.config.base_play_score

	# Score based on trigger map (applies to all cards with effects)
	score += _bot._score_from_triggers(card, opponent)

	var effect := _bot.effect_handler.get_effect(card)
	if not effect:
		return score

	# Hand cards this play makes playable (its get_hand_play_rank_modifier,
	# e.g. EBP05-023 Mothra Larva): the next action can play them.
	score += _hand_unlock_count(card, player, opponent) * _bot.config.hand_unlock_bonus

	var tags: Array[String] = effect.get_bot_tags()
	if tags.is_empty():
		return score

	# Penalize unfulfillable triggers (the card's effect won't fully fire)
	score -= _unfulfilled_trigger_penalty(card, effect, player, opponent)

	# Base tag scores from config
	for tag in tags:
		score += _bot.config.tag_scores.get(tag, 0)

	# Situational tag bonuses
	for tag in tags:
		if tag in _bot.config.tag_situational_bonuses:
			var bonuses: Dictionary = _bot.config.tag_situational_bonuses[tag]
			if bonuses.has("near_winning_z8_blocked") and near_winning and z8_blocked:
				score += bonuses["near_winning_z8_blocked"]
			if bonuses.has("opponent_zone_6_plus") and opponent.monster_zone >= 6:
				score += bonuses["opponent_zone_6_plus"]
			if bonuses.has("opponent_zone_5_plus") and opponent.monster_zone >= 5:
				score += bonuses["opponent_zone_5_plus"]
			if bonuses.has("near_winning") and near_winning:
				score += bonuses["near_winning"]

	# Zone/column dependent cards — special logic beyond flat scores
	if "zone_dependent" in tags:
		var preferred: Array[int] = effect.get_bot_preferred_zones()
		for z in preferred:
			if z == player.monster_zone - 1 or z == player.monster_zone:
				score += _bot.config.zone_dependent_bonus
				break

	if _bot.config.consider_column_tags:
		if "column_dependent_battle" in tags:
			var opp_card_count: int = 0
			if CardUtils.is_monster(card):
				# A monster's column effect reaches the cards facing its own
				# zone (4.4.5.4).
				opp_card_count = CardEffect.get_opponent_column_zones_with_cards(
						opponent, player.monster_zone - 1).size()
			else:
				# A battle or strategy card's column is where a battle card is
				# placed; every opponent zone faces one of ours (4.4.5.4).
				for z in range(8):
					if opponent.zone_has_battle_card(z):
						opp_card_count += 1
			if opp_card_count > 0:
				score += _bot.config.column_dependent_battle_base + opp_card_count * _bot.config.column_dependent_battle_per_card

		if "column_dependent_monster" in tags:
			# Own zones facing the opponent's monster (4.4.5.4 is symmetric).
			var opp_monster_idx: int = opponent.monster_zone - 1
			var opp_column_zones := CardEffect.get_opponent_column_zones(opp_monster_idx)
			if not opp_column_zones.is_empty():
				score += _bot.config.column_dependent_monster_bonus

	# Tag synergies — bonus when this card synergizes with active/deck tags
	if _bot.config.enable_synergies:
		score += _bot._score_synergies(tags, player, opponent)

	# Opponent-context bonuses — adjust scores based on opponent's current state
	var opp_hand_size: int = opponent.hand.size()
	var opp_deck_size: int = opponent.main_deck.size()
	var opp_zone_count: int = 0
	for z in range(8):
		if opponent.zone_has_battle_card(z):
			opp_zone_count += 1
	# Count opponent battle cards in zones this card can actually target
	var effective_target_count: int = opp_zone_count
	if "destroys_zone" in tags:
		var destroy_max_rank: int = -1
		if effect:
			destroy_max_rank = effect.get_bot_destroy_max_rank(player, opponent)
		if "column_dependent_monster_self" in tags:
			var own_monster_idx: int = player.monster_zone - 1
			var column_zones := CardEffect.get_opponent_column_zones(own_monster_idx)
			effective_target_count = 0
			for z in column_zones:
				if _bot._is_valid_destroy_target(opponent, z, destroy_max_rank):
					effective_target_count += 1
		elif "column_dependent_battle" in tags and CardUtils.is_monster(card):
			# Destroys only in its own column (4.4.5.4).
			effective_target_count = 0
			for z in CardEffect.get_opponent_column_zones(player.monster_zone - 1):
				if _bot._is_valid_destroy_target(opponent, z, destroy_max_rank):
					effective_target_count += 1
		elif destroy_max_rank > 0:
			effective_target_count = 0
			for z in range(8):
				if _bot._is_valid_destroy_target(opponent, z, destroy_max_rank):
					effective_target_count += 1

	for tag in tags:
		if tag == "disrupts_hand" and opp_hand_size >= 5:
			score += 15
		elif tag == "mill_opponent" and opp_deck_size <= 15:
			score += 15
		elif tag == "destroys_zone":
			if effective_target_count >= 5:
				score += 10
			elif effective_target_count == 0:
				# No targets — not worth playing unless duplicate in hand (play to thin)
				var card_id: String = card.get("id", "")
				var copies_in_hand: int = 0
				if not card_id.is_empty():
					for h_card in player.hand:
						if h_card.get("id", "") == card_id:
							copies_in_hand += 1
				if copies_in_hand <= 1:
					score -= 100  # Heavy penalty — don't play with no targets
		elif tag == "weakens_opponent" and opponent.rage >= 3:
			score += 10
		elif tag == "advances_opponent":
			var max_zone: int = -1
			if effect:
				max_zone = effect.get_bot_max_advance_zone(player, opponent)
			var target_zone: int
			if max_zone > 0:
				target_zone = mini(max_zone, opponent.monster_zone + 1)
			else:
				target_zone = opponent.monster_zone + 1
			if target_zone <= opponent.monster_zone:
				score -= 100  # No effect — don't play
			elif target_zone >= 6:
				# Advancing opponent to zone 6+ is dangerous — they're near winning.
				# Only acceptable if it crushes a battle card or sets up our own win.
				var crushes_card := false
				for z in range(opponent.monster_zone - 1, mini(target_zone, 8)):
					if opponent.zone_has_battle_card(z):
						crushes_card = true
						break
				var can_win := player.monster_zone >= 7 and not opponent.zone_has_battle_card(7)
				if can_win and target_zone >= 8 and opponent.zone_has_battle_card(7):
					score += 30  # Crush z8 to clear win path
				elif crushes_card:
					score += 10  # Acceptable — crushes a card
				else:
					score -= 100  # Don't advance opponent into win range without crushing
		elif tag == "advances_self":
			var max_zone: int = -1
			if effect:
				max_zone = effect.get_bot_max_advance_zone(player, opponent)
			if max_zone > 0 and player.monster_zone >= max_zone:
				score -= 100  # Already past cap — no value
		elif tag == "boosts_cp" and not _bot.is_ahead_on_cp():
			score += 15

	# Playstyle multipliers — amplify tags that align with the deck's strategy
	if _bot.playstyle == _bot.Playstyle.INVASION:
		for tag in tags:
			if tag in ["boosts_threat", "disrupts_hand", "destroys_zone", "advances_self",
					"advances_opponent", "weakens_opponent", "mill_opponent", "column_dependent_monster"]:
				score += _bot.config.playstyle_multiplier
	elif _bot.playstyle == _bot.Playstyle.COUNTER:
		for tag in tags:
			if tag in ["boosts_cp", "evolves", "evolution", "draws_cards", "searches_deck",
					"blocks_invade", "blocks_zone", "heals_deck", "column_dependent_battle"]:
				score += _bot.config.playstyle_multiplier

	return score


func _hand_unlock_count(card: Dictionary, player: PlayerState, opponent: PlayerState) -> int:
	## Battle cards in the hand that `card`, once in play, makes playable by
	## the Play action's rank cost (rank <= the opponent monster's zone): its
	## hand-play rank modifier (CardEffect.get_hand_play_rank_modifier, e.g.
	## EBP05-023 Mothra Larva's -1 for red Godzilla / Rodan) brings them
	## within reach. Cards already playable (a zone-specific reduction or a
	## hosting zone included) and cards no zone may take do not count.
	if card.get("card_type") != CardEnums.CardType.BATTLE:
		return 0
	var triggers: Array = _bot._TriggerMap.TRIGGERS.get(card.get("effect_script", ""), [])
	if not "get_hand_play_rank_modifier" in triggers:
		return 0
	var q: EffectQueries = _bot.effect_handler.queries
	var pid: int = player.player_id
	var playable := _bot.rules_engine.get_playable_battle_cards(player, opponent)
	var count: int = 0
	for i in range(player.hand.size()):
		var other: Dictionary = player.hand[i]
		if i in playable or other.get("id", "") == card.get("id", "") \
				or other.get("card_type") != CardEnums.CardType.BATTLE:
			continue
		var delta: int = q.get_hand_play_rank_modifier_from(pid, card, other)
		if delta >= 0:
			continue
		var rank: int = int(other.get("rank", 99)) + q.get_play_rank_modifier(pid, other)
		if rank + delta <= opponent.monster_zone \
				and not EnterZone.rule_legal_zones(q, player, other).is_empty():
			count += 1
	return count


func _score_from_triggers(card: Dictionary, opponent: PlayerState) -> int:
	## Infer a score bonus from the trigger map when bot tags are not defined.
	var script_path: String = card.get("effect_script", "")
	if script_path.is_empty():
		return 0
	var triggers: Array = _bot._TriggerMap.TRIGGERS.get(script_path, [])
	if triggers.is_empty():
		return 0

	var bonus: int = 0

	# Score from trigger rules (grouped triggers — any match adds score once)
	for rule in _bot.config.trigger_score_rules:
		var trigger_names: Array = rule[0]
		var rule_score: int = rule[1]
		for t_name in trigger_names:
			if t_name in triggers:
				bonus += rule_score
				break

	# Situational trigger bonuses
	for entry in _bot.config.trigger_situational_bonuses:
		var trigger_name: String = entry[0]
		var condition: String = entry[1]
		var sit_bonus: int = entry[2]
		if trigger_name in triggers:
			if condition == "opponent_zone_5_plus" and opponent.monster_zone >= 5:
				bonus += sit_bonus

	return bonus


func _score_synergies(card_tags: Array[String], player: PlayerState, _opponent: PlayerState) -> int:
	## Check if this card's tags synergize with tags on active board cards or in deck/hand.
	if card_tags.is_empty():
		return 0

	# Collect tags from all active board cards (zones + strategies)
	var board_tags: Dictionary = {}
	for z in range(8):
		var zone_card := player.get_zone_top_card(z)
		if zone_card.is_empty():
			continue
		var zone_effect := _bot.effect_handler.get_effect(zone_card)
		if zone_effect:
			for tag in zone_effect.get_bot_tags():
				board_tags[tag] = board_tags.get(tag, 0) + 1
	for sz_card in player.strategy_zones:
		if sz_card.is_empty():
			continue
		var sz_effect := _bot.effect_handler.get_effect(sz_card)
		if sz_effect:
			for tag in sz_effect.get_bot_tags():
				board_tags[tag] = board_tags.get(tag, 0) + 1

	# Collect tags from hand (near-future potential)
	var hand_tags: Dictionary = {}
	for h_card in player.hand:
		var h_effect := _bot.effect_handler.get_effect(h_card)
		if h_effect:
			for tag in h_effect.get_bot_tags():
				hand_tags[tag] = hand_tags.get(tag, 0) + 1

	# Collect tags from deck (distant potential)
	var deck_tags: Dictionary = {}
	for d_card in player.main_deck:
		var d_effect := _bot.effect_handler.get_effect(d_card)
		if d_effect:
			for tag in d_effect.get_bot_tags():
				deck_tags[tag] = deck_tags.get(tag, 0) + 1

	var bonus: int = 0
	for synergy in _bot.config.tag_synergies:
		var card_tag: String = synergy[0]
		var synergy_tag: String = synergy[1]
		var synergy_bonus: int = synergy[2]
		if card_tag in card_tags:
			if board_tags.has(synergy_tag):
				bonus += int(synergy_bonus * _bot.config.synergy_board_multiplier)
			elif hand_tags.has(synergy_tag):
				bonus += int(synergy_bonus * _bot.config.synergy_hand_multiplier)
			elif deck_tags.has(synergy_tag):
				bonus += int(synergy_bonus * _bot.config.synergy_deck_multiplier)
	return bonus


func _score_enabler_bonus(my_idx: int, my_tags: Array, all_playable_tags: Dictionary) -> int:
	## Bonus for cards that enable synergies for other playable cards in hand.
	## If this card's tags match the synergy_tag another card needs on the board,
	## playing this card first sets up the synergy — boost its score.
	var bonus: int = 0
	for synergy in _bot.config.tag_synergies:
		var needed_on_board: String = synergy[1]  # tag the other card wants on the board
		var other_card_tag: String = synergy[0]    # tag the other card must have
		var synergy_bonus: int = synergy[2]
		# Check if this card provides what another card needs on the board
		if needed_on_board not in my_tags:
			continue
		for other_idx in all_playable_tags:
			if other_idx == my_idx:
				continue
			var other_tags: Array = all_playable_tags[other_idx]
			if other_card_tag in other_tags:
				bonus += synergy_bonus
	return bonus


func _unfulfilled_trigger_penalty(card: Dictionary, effect: CardEffect, player: PlayerState,
		opponent: PlayerState, fires: Callable = Callable()) -> int:
	## The activation check, shared by card-play and rank-up scoring: the
	## penalty for each of the card's triggers (BotPlayer.fulfill_method_for)
	## that won't fire — `fires` (trigger: String) -> bool, when given, says
	## no, or else its bot_can_fulfill_* hint is false. 0 with
	## config.use_activation_check off. Rank-up passes the gate pre-filter
	## (_rankup_score: _trigger_filters_pass), so monster hints hold only the
	## conditions beyond a declared keyword
	## (hunterdurbin/godzilla-sim-issue-tracker#109). Card play passes none:
	## battle and strategy hints still copy their thresholds.
	if not _bot.config.use_activation_check:
		return 0
	var penalty: int = 0
	var has_destroy := "destroys_zone" in effect.get_bot_tags()
	for trigger: String in _bot.triggers_of(card):
		var method: StringName = _bot.fulfill_method_for(trigger)
		if method == &"":
			continue
		var result: bool = not fires.is_valid() or fires.call(trigger)
		if result:
			if method in _HANDLER_FULFILL_METHODS:
				result = effect.call(method, player, opponent, _bot.effect_handler)
			else:
				result = effect.call(method, player, opponent)
		if not result:
			if has_destroy and trigger == "on_enter":
				penalty += _bot.config.unfulfilled_destroy_penalty
			else:
				penalty += _bot.config.unfulfilled_trigger_penalty
	return penalty


func _trigger_filters_pass(card: Dictionary, method: String, player: PlayerState) -> bool:
	## Whether one of `card`'s printed abilities on `method` passes its
	## declared filters (TriggerGate steps 1–3:
	## EffectQueries.ability_filters_pass) in one of the events the bot plans
	## for it once `card` is its invading monster in its current zone
	## (_planned_events). The <Awakening N> / <Dominate> gate is the engine's
	## own, never a threshold copied into the card's hint. Passes for a
	## method the gate doesn't filter, and when one of the card's own
	## declarations on it (BotPlayer.declared_abilities) holds a key whose
	## event field the planned events leave unset (a subject card's trait or
	## type: the plan can't know it).
	if not TriggerEvent.is_automatic(method):
		return true
	var events := _planned_events(method, player)
	var fields := TriggerEvent.supported_keys(method)
	for ability: Dictionary in _bot.declared_abilities(card, method):
		for key: String in ability:
			if fields.has(key) and not events[0].has(fields[key]):
				return true
	for event: TriggerEvent in events:
		if _bot.ability_filters_pass(card, event):
			return true
	return false


func _planned_events(method: String, player: PlayerState) -> Array[TriggerEvent]:
	## The events a rank-up candidate's ability on `method` could see as
	## `player`'s invading monster: <Enter> is the rank-up itself — now, a
	## play from the monster deck (by_effect, EnterZone.play_monster); any
	## other trigger comes at some phase of a later turn of any seat (so
	## <Dominate> is read against each turn's opponent pool; no seat is ever
	## eliminated, so every seat's turn comes: AT-3.3, AT-5.4.5.1), in either Rage
	## direction and by any seat's effect where the method's keys read those.
	## Every event sets the same fields (_trigger_filters_pass reads the
	## first's). Like bot_zone_picker's, a hypothetical event: the bot's own
	## reading of the turn and phase.
	var pid: int = player.player_id
	var events: Array[TriggerEvent] = []
	if method == "on_enter":
		events.append(TriggerEvent.new(method).for_master(pid).in_turn(
				_bot.game_state.current_player_id, _bot.game_state.current_phase).from_effect(true))
		return events
	var seats: Array[int] = []
	for seat in range(_bot.game_state.seat_count()):
		seats.append(seat)
	var fields: Array = TriggerEvent.supported_keys(method).values()
	# Each shaper fills the fields one planned variant gives a value.
	var shapers: Array[Callable] = [func(event: TriggerEvent) -> TriggerEvent: return event]
	if fields.has("cause_player_id"):
		var by_seat: Array[Callable] = []
		for seat in seats:
			by_seat.append(func(event: TriggerEvent) -> TriggerEvent: return event.caused_by(seat))
		shapers = _compose(shapers, by_seat)
	if fields.has("old_value"):
		var rage: int = player.rage
		shapers = _compose(shapers, [
			func(event: TriggerEvent) -> TriggerEvent: return event.rage(rage, rage + 1),
			func(event: TriggerEvent) -> TriggerEvent: return event.rage(rage, rage - 1),
		])
	for turn_id in seats:
		for phase: CardEnums.GamePhase in CardEnums.GamePhase.values():
			for shaper in shapers:
				events.append(shaper.call(TriggerEvent.new(method).for_master(pid).in_turn(turn_id, phase)))
	return events


static func _compose(firsts: Array[Callable], thens: Array[Callable]) -> Array[Callable]:
	## Every first-then pair of event shapers, as one shaper each.
	var composed: Array[Callable] = []
	for first in firsts:
		for then in thens:
			composed.append(func(event: TriggerEvent) -> TriggerEvent: return then.call(first.call(event)))
	return composed


func _score_rankup_candidates(monsters: Array[Dictionary], valid_indices: Array[int]) -> int:
	## Score each rankup candidate (_rankup_score) and return the best index.
	var player := _bot.game_state.players[_bot.bot_player_id]
	var opponent := _bot.primary_opponent()
	var best_idx: int = valid_indices[valid_indices.size() - 1]
	var best_score: int = -999

	for idx in valid_indices:
		var score := _rankup_score(monsters[idx], player, opponent)
		if score > best_score:
			best_score = score
			best_idx = idx

	return best_idx


func _rankup_score(monster: Dictionary, player: PlayerState, opponent: PlayerState) -> int:
	## One rank-up candidate's score. Layers: base rank, effect tags, the
	## activation check (_unfulfilled_trigger_penalty, as for a card play),
	## combo preferences.
	var score: int = 0

	# Base: prefer higher rank (primary tiebreaker)
	score += monster.get("rank", 0) * 10

	# Threat level: prefer higher threat
	score += monster.get("threat_level", 0) / 1000

	# Effect tags: score useful abilities
	var effect := _bot.effect_handler.get_effect(monster)
	if effect:
		var tags: Array[String] = effect.get_bot_tags()
		# Advancing opponent is valuable when they're in z5+
		if "advances_opponent" in tags and opponent.monster_zone >= 5:
			score += 40
		# Destroying zones is valuable near endgame
		if "destroys_zone" in tags:
			score += 20
		# Threat boost scales with rage
		if "boosts_threat" in tags and player.rage >= 2:
			score += 15
		# Advancement effects when combo is active
		if "advances_self" in tags:
			score += 10
		# Abilities that won't fire in the zone it ranks up in
		# (the gate pre-filter asks TriggerGate for the declared keywords)
		score -= _unfulfilled_trigger_penalty(monster, effect, player, opponent,
				func(trigger: String) -> bool: return _trigger_filters_pass(monster, trigger, player))

	# Combo preferences (highest priority layer)
	score += _bot._get_combo_rankup_bonus(monster, player, opponent)

	return score


func _score_choice_options(options: Array[String], prompt: String = "") -> int:
	## The index of the option the bot takes. Decided by the resolving card's
	## own answer, else by what the options do (EffectHandler.
	## choice_option_facts) and the game state. The option texts
	## (PromptText) are only handed to the card's hint.
	var player := _bot.game_state.players[_bot.bot_player_id]
	var opponent := _bot.primary_opponent()

	var search := deck_search_answer()
	if search >= 0:
		return search

	# The resolving ability's own card answers its prompt when it declares
	# a preference (CardEffect.get_bot_choice, e.g. EBP05-001's Rage cost).
	var declared := _declared_choice(options, prompt, player, opponent)
	if declared >= 0:
		return declared

	var facts: Array[Dictionary] = []
	if _bot.effect_handler != null:
		facts = _bot.effect_handler.choice_option_facts
	if facts.is_empty():
		return _choice_without_facts()
	if facts[0].has("evolves_zone"):
		return _bot._pick_evolve_choice(facts, opponent)

	var best_idx: int = facts.size() - 1  # Default: last option
	var best_score: int = -1
	for i in range(facts.size()):
		var score := _score_option_facts(facts[i], player, opponent)
		if score > best_score:
			best_score = score
			best_idx = i
	return best_idx


func deck_search_answer() -> int:
	## The bot's answer when it is asked whether to search its deck
	## (CardMover's question, before an Evolve's or a "you may search your
	## deck"), -1 for any other choice. It searches unless nothing found could
	## be played (an Evolve into a refused zone).
	var facts: Array[Dictionary] = []
	if _bot.effect_handler != null:
		facts = _bot.effect_handler.choice_option_facts
	if facts.is_empty() or not facts[0].has("searches_deck"):
		return -1
	return 0 if facts[0]["searches_deck"] else 1


func _score_option_facts(facts: Dictionary, player: PlayerState, opponent: PlayerState) -> int:
	## What an option doing `facts` (EffectHandler.CHOICE_FACT_KEYS) is worth
	## to the bot on this board; {} is worth 0.
	var score: int = facts.get("count", 0)

	# Destruction — more valuable when opponent has lots of cards on field,
	# with a higher rank cap (more targets) and for more cards
	var destroys: int = facts.get("destroys", 0)
	var destroys_strategies: int = facts.get("destroys_strategies", 0)
	var destroys_all: bool = facts.get("destroys_all", false)
	if destroys > 0 or destroys_strategies > 0 or destroys_all:
		score += 20 + opponent.get_battle_card_zone_indices().size() * 3
		score += int(facts.get("max_rank", 0)) * 2
		score += 30 if destroys_all else (destroys + destroys_strategies) * 5
		# Zone 8 destruction is high priority when near winning
		if facts.get("in_zone", -1) == 7 and player.monster_zone >= 6:
			score += 25
		if destroys_strategies > 0 and opponent.has_any_strategy_in_play():
			score += 25

	# Hand disruption — better when opponent has many cards, and the fewer
	# they keep
	if facts.has("opponent_discards_to"):
		score += 15 + opponent.hand.size() * 2
		score += maxi(0, 5 - int(facts["opponent_discards_to"])) * 5

	# Rage increase for bot: already ahead on CP, rage builds threat
	if facts.has("gains_rage"):
		score += 15
		if _bot.is_ahead_on_cp():
			score += 10

	# Rage reduction for opponent — good when opponent has high rage,
	# worthless when they have none
	if facts.has("reduces_opponent_rage") and opponent.rage > 0:
		score += 10 + opponent.rage * 3

	# Mill self — low priority unless synergy-driven
	if facts.has("mills_own_deck"):
		score += 5

	# Return monster — generally good; a broader target is better
	if facts.has("returns_monster"):
		score += 20
		if facts.has("any_rank"):
			score += 10

	# Self-destruction is a cost, not a payoff — only worth it if the rest
	# of the option scores enough benefit to offset it.
	if facts.has("destroys_self"):
		score -= 15
	return score


func _choice_without_facts() -> int:
	## The option of a prompt without facts: the first, except that among
	## its waiting abilities (CheckTiming._choose_entry, which sends each
	## option's card id) the bot plays RESOLVES_FIRST's cards first.
	if _bot.effect_handler == null:
		return 0
	for id in RESOLVES_FIRST:
		var idx := _bot.effect_handler.choice_card_ids.find(id)
		if idx >= 0:
			return idx
	return 0


func _declared_choice(options: Array[String], prompt: String, player: PlayerState, opponent: PlayerState) -> int:
	## The option the bot's own resolving ability wants (CheckTiming's active
	## card, CardEffect.get_bot_choice), or -1: no ability of the bot's is
	## resolving, or its card has no opinion.
	var card: Dictionary = _bot._own_resolving_card()
	var effect := _bot.effect_handler.get_effect(card) if not card.is_empty() else null
	if effect == null:
		return -1
	var pick: int = effect.get_bot_choice(player, opponent, card, options, prompt, _bot.effect_handler)
	return pick if pick >= 0 and pick < options.size() else -1


func _card_sort_value(card: Dictionary) -> int:
	## Score a card for selection priority: highest CP/threat first, then lowest rank.
	## Higher return value = better pick.
	var cp: int = card.get("counter_power", 0)
	var threat: int = card.get("threat_level", 0)
	var rank: int = card.get("rank", 0)
	# Primary: highest CP or threat (whichever is larger)
	# Secondary: lowest rank (subtract rank so lower rank scores higher)
	var base := maxi(cp, threat) * 10 - rank

	# Monster cards that match the bot's active monster get a big bonus
	if card.get("card_type") == CardEnums.CardType.MONSTER:
		var player := _bot.game_state.players[_bot.bot_player_id]
		var active := player.current_monster
		if not active.is_empty():
			var active_rank: int = active.get("rank", 0)
			var active_traits: Array = active.get("traits", [])
			var card_rank: int = card.get("rank", 0)
			var card_traits: Array = card.get("traits", [])
			# Burst rank matching active rank is highest priority
			var has_burst_match := false
			if _bot.effect_handler != null:
				var effect := _bot.effect_handler.get_effect(card)
				if effect != null and effect.get_burst_rank() == active_rank:
					has_burst_match = true
					base += _bot.config.monster_burst_match_bonus
			# Same rank as active monster is next best for rank-up
			if not has_burst_match and card_rank == active_rank:
				base += _bot.config.monster_rank_match_bonus
			# Shared traits indicate same monster line
			for t in card_traits:
				if t in active_traits:
					base += _bot.config.monster_trait_bonus
					break
	return base


func _pick_best_card(cards: Array[Dictionary]) -> Dictionary:
	## Pick the best card from a list using _card_sort_value.
	if cards.is_empty():
		return {}
	var best: Dictionary = cards[0]
	var best_val: int = _bot._card_sort_value(best)
	for i in range(1, cards.size()):
		var val := _bot._card_sort_value(cards[i])
		if val > best_val:
			best_val = val
			best = cards[i]
	return best


func _sort_cards_by_value(cards: Array[Dictionary]) -> Array[Dictionary]:
	## Sort cards by _card_sort_value descending (best first).
	var sorted: Array[Dictionary] = cards.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _bot._card_sort_value(a) > _bot._card_sort_value(b))
	return sorted
