class_name BotPlayer
extends RefCounted

## AI bot that controls Player 2 in Solo v Bot mode.
## Connects to the same signals as game_board.gd and calls resolve methods directly.

## A Quiet-board wait hit the ceiling; `message` is the warning it logged.
signal quiet_board_ceiling_hit(message: String)

const _TriggerMap = preload("res://scripts/effects/trigger_map.gd")

const _TRIGGER_FULFILL_MAP: Dictionary = {
	"on_enter": &"bot_can_fulfill_on_enter",
	"on_when_invading": &"bot_can_fulfill_on_when_invading",
	"on_revenge": &"bot_can_fulfill_on_revenge",
	"on_crush": &"bot_can_fulfill_on_crush",
	"on_discard_from_hand": &"bot_can_fulfill_on_discard_from_hand",
	"on_burst_discard": &"bot_can_fulfill_on_burst_discard",
	"on_rage_changed": &"bot_can_fulfill_on_rage_changed",
	"on_opponent_rage_changed": &"bot_can_fulfill_on_opponent_rage_changed",
	"on_monster_advance": &"bot_can_fulfill_on_monster_advance",
	"on_phase_start": &"bot_can_fulfill_on_phase_start",
	"on_monster_played": &"bot_can_fulfill_on_monster_played",
	"on_invasion_observed": &"bot_can_fulfill_on_invasion_observed",
	"get_counter_power_modifier": &"bot_can_fulfill_counter_power",
	"get_field_cp_modifiers": &"bot_can_fulfill_field_cp",
	"get_total_cp_modifier": &"bot_can_fulfill_total_cp",
	"get_threat_level_modifier": &"bot_can_fulfill_threat_level",
	"on_counter_success": &"bot_can_fulfill_counter_success",
}

## About 3 s: a bot waits no longer than this for a Quiet board
## (hunterdurbin/godzilla-sim-issue-tracker#256 Q136).
const QUIET_BOARD_CEILING_SEC: float = 3.0
## A KAIJU rollout's recorded "deck_search" value for "don't evolve"
## (PlayerInput.DECLINED_SEARCH); a skip records "" and a pick its card id.
const SCRIPTED_DECLINE := "<declined>"

enum Playstyle {INVASION, COUNTER, BALANCED}

var bot_player_id: int = 1
var config: BotConfig = BotConfig.normal()
var playstyle: Playstyle = Playstyle.BALANCED

# Combo system — detects multi-card win paths, protects pieces, boosts scores.
var _combos: Array[BotCombo] = []
var _active_combo_plan: Dictionary = {}
var combo_stats: Dictionary = {
	"detected": 0, "full": 0, "partial": 0, "executed": 0,
	"max_viability": 0,
}
## Key moment log — array of strings describing game state at critical decisions.
var combo_log: Array[String] = []

var game_state: GameState
var rules_engine: RulesEngine
var turn_manager: TurnManager
var action_handler: ActionHandler
var effect_handler: EffectHandler
var player_input: SignalPlayerInput
var scene_tree: SceneTree
## The board's Quiet-board gate (GameSession.presentation_gate), awaited
## before every answer (_wait_for_quiet_board); null where no board plays.
var presentation_gate: PresentationGate = null
## The longest one Quiet-board wait lasts before the bot acts anyway (Q136).
var quiet_board_ceiling: float = QUIET_BOARD_CEILING_SEC
## How many waits hit that ceiling (each also warns): for verify scenarios.
var quiet_board_ceiling_hits: int = 0
var _selections: RefCounted = null
var _invasion: RefCounted = null
var _zones: RefCounted = null

# Split-out decision helpers (see scripts/bot/README.md)
var _scoring: RefCounted = null

# Plays the engine cancelled this main phase, and the card play last
# submitted: {action, card_id, zone}
# (hunterdurbin/godzilla-sim-issue-tracker#334).
var _cancelled := preload("res://scripts/bot/bot_cancelled_plays.gd").new()
var _submitted: Dictionary = {}

# KAIJU turn-plan search (scripts/bot/kaiju/), lazily created when
# config.use_planner. Holds a weakref back to this bot.
var _planner: RefCounted = null

# Deck-analysis bridge (max CP still fieldable on the current board). Inert
# unless config.kaiju_use_counter_oracle — see max_counter_power_remaining().
var counter_oracle: KaijuCounterOracle = KaijuCounterOracle.new()

# Sub-decisions the winning KAIJU rollout recorded for the current plan step
# ({"m": kind, "v": value} entries, primed by KaijuPlanner.decide_action).
# The _on_* handlers consume them in order so live play follows the planned
# line instead of re-deriving heuristically. Always empty below KAIJU.
var _scripted_decisions: Array[Dictionary] = []


func _init() -> void:
	_selections = preload("res://scripts/bot/bot_selections.gd").new(self)
	_invasion = preload("res://scripts/bot/bot_invasion.gd").new(self)
	_zones = preload("res://scripts/bot/bot_zone_picker.gd").new(self)
	_scoring = preload("res://scripts/bot/bot_scoring.gd").new(self)



func init_combos(quiet: bool = false) -> void:
	## Initialize combo detectors based on difficulty config. Call after game setup.
	## Only enables combos if the deck has the required pieces.
	## quiet: suppress logging — KAIJU rollouts build a policy bot per clone.
	_combos.clear()
	var player := game_state.players[bot_player_id]
	for combo_name in config.enabled_combos:
		match combo_name:
			"shin":
				var shin := BotComboShin.new()
				if shin.is_deck_compatible(player, self):
					shin.enabled = true
					_combos.append(shin)
					if not quiet:
						print("[Bot] Shin combo enabled — deck has counter-retreat path")
				elif not quiet:
					print("[Bot] Shin combo skipped — deck lacks key pieces")


func adapt_config_to_table() -> void:
	## Setup step, once `game_state` (the table) is wired and before
	## analyze_deck: KAIJU plays Head-to-head only, so at an All Together
	## table the bot swaps in the HARD preset, keeping its action delay and
	## playstyle override (hunterdurbin/godzilla-sim-issue-tracker#211 row 20;
	## BotConfig.preset_at_table). Head-to-head: no change.
	if not config.use_planner or not game_state.is_all_together():
		return
	config = BotConfig.preset_at_table(BotConfig.Difficulty.KAIJU, true, config)
	print("[Bot] p%d: KAIJU plays Head-to-head only; HARD at this All Together table" % (bot_player_id + 1))


func analyze_deck() -> void:
	## Scan all cards in the bot's deck + hand to determine playstyle.
	## Call after game setup when deck is populated (after adapt_config_to_table).
	init_combos()

	var player := game_state.players[bot_player_id]
	var all_cards: Array[Dictionary] = []
	all_cards.append_array(player.hand)
	all_cards.append_array(player.main_deck)
	var scores := _scan_playstyle_scores(all_cards)

	# KAIJU deck-shape profile: computed before the forced-playstyle return so
	# the evaluator's viability scaling works regardless of playstyle override.
	if config.use_planner and not all_cards.is_empty():
		config.kaiju_deck_profile = BotDeckProfile.compute(
				all_cards, _bot_tags_for_card, scores["invasion"], scores["counter"])
		var dp: Dictionary = config.kaiju_deck_profile
		print("[Kaiju] Deck profile — viability %.2f (clear %.1f, destroys %d, adv %d, steps %d)" % [
				dp["invasion_viability"], dp["clear_capability"], dp["destroy_count"],
				dp["advance_opp_count"], dp["invade_steps"]])
		if config.kaiju_use_counter_oracle:
			config.kaiju_deck_counter_ceiling = KaijuCounterOracle.deck_ceiling(player)
			print("[Kaiju] Deck counter ceiling: %d" % config.kaiju_deck_counter_ceiling)

	if config.forced_playstyle >= 0:
		playstyle = config.forced_playstyle as Playstyle
		print("[Bot] Forced playstyle: %s" % Playstyle.keys()[playstyle])
		return
	if all_cards.is_empty():
		return

	var invasion_score: float = scores["invasion"]
	var counter_score: float = scores["counter"]

	# Determine playstyle from ratio
	var total := invasion_score + counter_score
	if total == 0:
		playstyle = Playstyle.BALANCED
	elif invasion_score / total >= config.playstyle_threshold:
		playstyle = Playstyle.INVASION
	elif counter_score / total >= config.playstyle_threshold:
		playstyle = Playstyle.COUNTER
	else:
		playstyle = Playstyle.BALANCED

	print("[Bot] Deck analysis — invasion: %.1f, counter: %.1f, playstyle: %s" % [
		invasion_score, counter_score, Playstyle.keys()[playstyle]])


func _bot_tags_for_card(card: Dictionary) -> Array[String]:
	var effect := effect_handler.get_effect(card)
	return effect.get_bot_tags() if effect else ([] as Array[String])


## Tag/trigger scan behind analyze_deck — extracted verbatim so the KAIJU
## deck profile can reuse the scores. Pure: no state writes, no prints.
func _scan_playstyle_scores(all_cards: Array[Dictionary]) -> Dictionary:
	var invasion_score: float = 0.0
	var counter_score: float = 0.0
	if all_cards.is_empty():
		return {"invasion": 0.0, "counter": 0.0}

	# Count monster cards (high monster count suggests aggressive play)
	var monster_count: int = 0
	for card in all_cards:
		if card.get("card_type") == CardEnums.CardType.MONSTER:
			monster_count += 1

	# Monster ratio contributes to aggressive score (small factor)
	invasion_score += monster_count * 0.5

	for card in all_cards:
		var effect := effect_handler.get_effect(card)
		var tags: Array[String] = []
		if effect:
			tags = effect.get_bot_tags()

		# Tag-based scoring (primary weight)
		if "boosts_threat" in tags:
			invasion_score += 3.0
		if "disrupts_hand" in tags:
			invasion_score += 2.0
		if "destroys_zone" in tags:
			invasion_score += 2.0
		if "advances_self" in tags:
			invasion_score += 3.0
		if "advances_opponent" in tags:
			invasion_score += 2.0
		if "weakens_opponent" in tags:
			invasion_score += 1.5
		if "mill_opponent" in tags:
			invasion_score += 1.0
		if "column_dependent_monster" in tags:
			invasion_score += 1.0

		if "boosts_cp" in tags:
			counter_score += 3.0
		if "evolves" in tags:
			counter_score += 2.5
		if "evolution" in tags:
			counter_score += 2.0
		if "draws_cards" in tags:
			counter_score += 1.5
		if "searches_deck" in tags:
			counter_score += 1.5
		if "heals_deck" in tags:
			counter_score += 1.5
		if "blocks_invade" in tags:
			counter_score += 2.0
		if "blocks_zone" in tags:
			counter_score += 1.5
		if "column_dependent_battle" in tags:
			counter_score += 1.0

		# Trigger map scoring (secondary weight — half value)
		var script_path: String = card.get("effect_script", "")
		if script_path.is_empty():
			continue
		var triggers: Array = _TriggerMap.TRIGGERS.get(script_path, [])

		if "get_threat_level_modifier" in triggers:
			invasion_score += 1.0
		if "on_when_invading" in triggers:
			invasion_score += 1.5
		if "get_extra_end_phase_advance" in triggers:
			invasion_score += 1.5
		if "on_opponent_rage_changed" in triggers:
			invasion_score += 0.5

		if "get_counter_power_modifier" in triggers or "get_field_cp_modifiers" in triggers \
				or "get_total_cp_modifier" in triggers:
			counter_score += 1.5
		if "get_engagement_restriction" in triggers:
			counter_score += 1.5
		if "get_counter_immunity_threshold" in triggers:
			counter_score += 1.0
		if "prevents_opponent_invasion" in triggers:
			counter_score += 1.5
		if "get_blocked_opponent_zones" in triggers:
			counter_score += 1.0
		if "can_be_destroyed" in triggers or "on_would_be_destroyed" in triggers:
			counter_score += 0.5

	return {"invasion": invasion_score, "counter": counter_score}


## The pause before every answer (a turn action, a prompt answer, a draw or
## next-turn confirmation): a Quiet board first, then the bot's own
## `action_delay` (hunterdurbin/godzilla-sim-issue-tracker#256 Q133). Only
## with a scene tree (KAIJU rollouts have none); only a board's gate makes it
## wait for a Quiet board.
func _delay() -> void:
	if not scene_tree:
		return
	var match_ended: bool = await _wait_for_quiet_board()
	if match_ended:
		# Skip the pause: once the game is over every late resolve_*() is a
		# no-op and submit_action refuses (TurnManager.teardown, is_game_over),
		# so the answer that follows is dropped anyway, and no timer is left
		# pending to leak at exit.
		return
	if config.action_delay > 0:
		await _timeout_after(config.action_delay)
	else:
		await Engine.get_main_loop().process_frame


## A fresh timer's timeout, `seconds` from now. Made here, not inline in an
## `await`: a coroutine holds what its await expression made, so it and the
## timer would hold each other, and a quit before the timeout leaks both.
func _timeout_after(seconds: float) -> Signal:
	return scene_tree.create_timer(seconds).timeout


## Wait until `presentation_gate` is quiet, woken by its changes
## (PresentationGate.wait_change) and at most `quiet_board_ceiling` seconds
## in all, then act anyway with a warning (Q136). No gate, or a quiet one: no
## wait. Returns whether the match ended (or was torn down) meanwhile.
func _wait_for_quiet_board() -> bool:
	if presentation_gate == null or not presentation_gate.is_busy():
		return false
	var deadline_ms := Time.get_ticks_msec() + int(quiet_board_ceiling * 1000.0)
	while presentation_gate.is_busy():
		var left := float(deadline_ms - Time.get_ticks_msec()) / 1000.0
		if left <= 0.0:
			_hit_quiet_board_ceiling()
			break
		# Teardown can free the gate mid-await; after waking, the loop
		# re-checks the match, not the gate.
		await presentation_gate.wait_change(scene_tree, left)
		# Woken inside the code that changed the gate: look again a frame on,
		# so a source that starts straight after (the next flight group)
		# keeps the bot waiting.
		await scene_tree.process_frame
		if _match_ended_or_torn_down():
			return true
	return _match_ended_or_torn_down()


func _hit_quiet_board_ceiling() -> void:
	quiet_board_ceiling_hits += 1
	var message := "[Bot] p%d: the board is still busy after %.1f s; acting anyway" % [
			bot_player_id + 1, quiet_board_ceiling]
	push_warning(message)
	quiet_board_ceiling_hit.emit(message)


## Whether the game is over: it ended, or its TurnManager was torn down
## (teardown sets is_game_over too).
func _match_ended_or_torn_down() -> bool:
	return turn_manager != null and turn_manager.is_game_over


func is_bot_turn() -> bool:
	return game_state.current_player_id == bot_player_id


## KAIJU plan divergences this bot's planner has counted (0 without one).
func kaiju_diverged_count() -> int:
	var planner := _planner as KaijuPlanner
	return planner.diverged_count if planner != null else 0


# --- Main action decision ---

func _on_awaiting_action(valid_actions: Array) -> void:
	if not is_bot_turn():
		return
	await _delay()
	var action_params: Array
	if config.use_planner:
		if _planner == null:
			_planner = KaijuPlanner.new(self)
		action_params = await _planner.decide_action(valid_actions)
	else:
		action_params = _decide_main_action(valid_actions)
	action_params = _refuse_cancelled(action_params)
	var action: CardEnums.ActionType = action_params[0]
	var params: Dictionary = action_params[1]
	_remember_submitted(action, params)
	turn_manager.submit_action(action, params)


# --- Cancelled plays ---

## Note the card play about to be submitted, so a play_cancelled during it
## names it. Connects to the engine's bus on the first prompt.
func _remember_submitted(action: CardEnums.ActionType, params: Dictionary) -> void:
	_submitted = {}
	if turn_manager.events == null:
		return
	if not turn_manager.events.play_cancelled.is_connected(_on_play_cancelled):
		turn_manager.events.play_cancelled.connect(_on_play_cancelled)
	var card := _hand_card(params)
	if not card.is_empty():
		_submitted = {"action": action, "card_id": CardUtils.base_id(card),
				"zone": params.get("zone_index", -1)}


func _on_play_cancelled(player_id: int) -> void:
	if player_id != bot_player_id or _submitted.is_empty():
		return
	var turn := game_state.turn_number
	var action: CardEnums.ActionType = _submitted["action"]
	var card_id: String = _submitted["card_id"]
	if _cancelled.has_any_zone(turn, action, card_id):
		push_warning("[Bot] p%d: %s %s cancelled again this main phase" % [
				bot_player_id + 1, CardEnums.ActionType.keys()[action], card_id])
	_cancelled.add(turn, action, card_id, _submitted["zone"])
	_submitted = {}
	# The plan was searched with the cancelled play succeeding.
	if _planner != null:
		(_planner as KaijuPlanner).drop_plan()


## Whether this play of `card` was cancelled this main phase. `zone` is the
## battle zone, -1 for an action without one.
func is_card_play_cancelled(action: CardEnums.ActionType, card: Dictionary, zone: int = -1) -> bool:
	return _cancelled.has(game_state.turn_number, action, CardUtils.base_id(card), zone)


## is_card_play_cancelled for a submit_action's `params`, against the live hand.
func is_play_cancelled(action: CardEnums.ActionType, params: Dictionary) -> bool:
	var card := _hand_card(params)
	return not card.is_empty() and is_card_play_cancelled(action, card, params.get("zone_index", -1))


## `zones` less those where playing battle card `card` was cancelled.
func open_zones(card: Dictionary, zones: Array[int]) -> Array[int]:
	return zones.filter(func(zone: int) -> bool:
		return not is_card_play_cancelled(CardEnums.ActionType.PLAY_BATTLE, card, zone))


## The last guard: the choosers leave cancelled plays out, and one that gets
## through anyway (a path that does not filter) becomes a PASS.
func _refuse_cancelled(action_params: Array) -> Array:
	var action: CardEnums.ActionType = action_params[0]
	if not is_play_cancelled(action, action_params[1]):
		return action_params
	push_warning("[Bot] p%d: chose a cancelled play again (%s %s); passing instead" % [
			bot_player_id + 1, CardEnums.ActionType.keys()[action],
			CardUtils.base_id(_hand_card(action_params[1]))])
	return [CardEnums.ActionType.PASS, {}]


func _hand_card(params: Dictionary) -> Dictionary:
	var hand: Array[Dictionary] = game_state.players[bot_player_id].hand
	var at: int = params.get("hand_index", -1)
	return hand[at] if at >= 0 and at < hand.size() else {}


func _prime_scripted_decisions(decisions: Array) -> void:
	## Replace the scripted sub-decision queue for the plan step about to run.
	## An empty array (e.g. the terminal PASS step) clears any leftovers so
	## stale answers never leak into later prompts.
	_scripted_decisions = []
	for entry in decisions:
		if entry is Dictionary:
			_scripted_decisions.append(entry)


func _pop_scripted(kind: String) -> Variant:
	## Next scripted sub-decision if its kind matches; null otherwise. A kind
	## mismatch means the live effect chain diverged from the rollout — drop
	## the rest of the script and fall back to heuristics (the planner's hash
	## check replans on the next step). Callers still validate the value
	## against the live prompt before using it.
	if _scripted_decisions.is_empty():
		return null
	if _scripted_decisions[0].get("m", "") != kind:
		_scripted_decisions.clear()
		return null
	return _scripted_decisions.pop_front().get("v")


func _decide_main_action(valid_actions: Array) -> Array:
	var player := game_state.players[bot_player_id]
	var opponent := primary_opponent()
	var near_winning := player.monster_zone >= 6
	# The invasion past zone 8 is blocked by the previous player's zone 8 only
	# (AT-3.1.2); at Head-to-head that is the opponent.
	var z8_blocked := invasion_defender().zone_has_battle_card(7)
	var cp_gap := get_cp_gap()  # positive = behind on CP, needs defense
	var needs_defense := cp_gap > 0

	# 0. Combo check — detect multi-card win paths
	_active_combo_plan = {}
	for combo in _combos:
		if not combo.enabled:
			continue
		var plan := combo.check(player, opponent, self)
		if plan.is_empty():
			continue
		if _active_combo_plan.is_empty() \
				or (plan.get("state") == "full" and _active_combo_plan.get("state") != "full") \
				or (plan.get("state") == "full" and plan.get("viability", 0) > _active_combo_plan.get("viability", 0)):
			_active_combo_plan = plan
	if not _active_combo_plan.is_empty():
		print("[Bot] Combo detected: %s state=%s viability=%d" % [
			_active_combo_plan.get("combo_name", "?"),
			_active_combo_plan.get("state", "?"),
			_active_combo_plan.get("viability", 0)])
		combo_stats["detected"] += 1
		var viability: int = _active_combo_plan.get("viability", 0)
		if viability > combo_stats["max_viability"]:
			combo_stats["max_viability"] = viability
		if _active_combo_plan.get("state") == "full":
			combo_stats["full"] += 1
			if combo_stats["full"] == 1:
				_combo_log_state("FIRST_FULL")
		elif _active_combo_plan.get("state") == "partial":
			combo_stats["partial"] += 1

	var combo_monster_rules := _get_combo_monster_rules(player)

	# Downgrade full → partial for scoring if combo can't execute yet
	# (e.g. advancement monster not playable). Pieces stay protected.
	# Exception: counter-retreat path doesn't need hand-playable advancement.
	if _active_combo_plan.get("state") == "full" \
			and not _active_combo_plan.get("counter_retreat_path", false) \
			and combo_monster_rules.get("force_play_idx", -1) < 0 \
			and combo_monster_rules.get("skip_all", false):
		_active_combo_plan["state"] = "partial"

	# 1. Play monster if available (increases rage/threat, no downside)
	#    Combo system may skip, force, or exclude specific monsters.
	if CardEnums.ActionType.PLAY_MONSTER in valid_actions:
		if not combo_monster_rules.get("skip_all", false):
			var force_idx: int = combo_monster_rules.get("force_play_idx", -1)
			if force_idx >= 0 \
					and not is_play_cancelled(CardEnums.ActionType.PLAY_MONSTER, {"hand_index": force_idx}):
				return [CardEnums.ActionType.PLAY_MONSTER, {"hand_index": force_idx}]
			var playable := rules_engine.get_playable_monsters(player)
			var exclude_idx: int = combo_monster_rules.get("exclude_idx", -1)
			if exclude_idx >= 0:
				playable = playable.filter(func(idx: int) -> bool: return idx != exclude_idx)
			playable = playable.filter(func(idx: int) -> bool:
				return not is_play_cancelled(CardEnums.ActionType.PLAY_MONSTER, {"hand_index": idx}))
			if not playable.is_empty():
				return [CardEnums.ActionType.PLAY_MONSTER, {"hand_index": playable[0]}]

	# 2. Win check: zone 7+ and opponent zone 8 empty → invade to win immediately
	#    No exclusions — winning is always top priority.
	if CardEnums.ActionType.INVADE in valid_actions:
		if player.monster_zone >= 7 and not z8_blocked:
			var win_invade_idx := _find_best_invade_card(player)
			if win_invade_idx >= 0:
				return [CardEnums.ActionType.INVADE, {"hand_index": win_invade_idx}]

	# 2.5. Combo execution: play combo pieces in sequence when all key pieces are ready.
	#       This overrides normal card scoring to enforce correct play order.
	if not _active_combo_plan.is_empty():
		var combo_exec := _get_combo_execution_action(valid_actions, player, opponent)
		if not combo_exec.is_empty() and not is_play_cancelled(combo_exec[0], combo_exec[1]):
			combo_stats["executed"] += 1
			_combo_log_state("EXEC_%s" % CardEnums.ActionType.keys()[combo_exec[0]])
			return combo_exec

	# 3. Aggressive: INVASION playstyle tries to invade early with 2-step cards.
	#    Skip when combo prefers 1-step (saves 2-step cards for the win).
	var combo_inv_excludes := _get_combo_invasion_excludes()
	var combo_suppress := _should_combo_suppress_invasion(player, opponent)
	var combo_pref := _get_combo_invasion_preference()
	var combo_prefers_1step: bool = combo_pref.get("preferred_steps", 0) == 1
	if config.use_early_invasion and playstyle == Playstyle.INVASION and not combo_prefers_1step:
		if CardEnums.ActionType.INVADE in valid_actions:
			if not combo_suppress:
				if player.monster_zone <= config.early_invasion_zone_threshold \
						or (player.monster_zone == config.early_invasion_zone_threshold + 1 \
						and randf() < config.zone_6_two_step_chance):
					var two_step_idx := find_invade_card_with_steps(player, 2, combo_inv_excludes)
					if two_step_idx >= 0:
						var monsters := _count_monster_cards_in_hand(player)
						if not _invasion_blocked_by_rage(player, two_step_idx, monsters):
							return [CardEnums.ActionType.INVADE, {"hand_index": two_step_idx}]

	# 4. Combo cycling: gain rage to dig for combo pieces before playing cards.
	#    This trades a monster card for rage + draws at end of turn.
	var combo_cycling := _should_combo_prioritize_cycling(player, opponent)
	if combo_cycling and CardEnums.ActionType.GAIN_RAGE in valid_actions:
		var rage_result := _try_gain_rage(player)
		if not rage_result.is_empty():
			_combo_log_state("CYCLE")
			return rage_result

	# 5. When ahead on CP, gain rage early to build threat before playing cards
	if not combo_cycling and not needs_defense \
			and CardEnums.ActionType.GAIN_RAGE in valid_actions:
		var rage_result := _try_gain_rage(player)
		if not rage_result.is_empty():
			return rage_result

	# 6. Score all playable cards and play the highest-value one
	var best_action := _decide_best_card_play(valid_actions, player, opponent, near_winning, z8_blocked, cp_gap)
	if not best_action.is_empty():
		return best_action

	# 7. Gain rage (when behind on CP, rage was skipped earlier — try now as fallback)
	if needs_defense and CardEnums.ActionType.GAIN_RAGE in valid_actions:
		var rage_result := _try_gain_rage(player)
		if not rage_result.is_empty():
			return rage_result

	# 7. Invade based on position and playstyle (skip when behind on CP)
	#    - INVASION: always tries to invade strategically
	#    - BALANCED: invades unless a base strategy is in play (when config allows)
	#    - COUNTER: invades here only for the invading monster's payoff
	#      (a <When Invading> / invaded-this-turn ability it can fire)
	#    Combo may suppress invasion (e.g. pace-matching in early zones).
	if not needs_defense and not combo_suppress \
			and CardEnums.ActionType.INVADE in valid_actions:
		var try_invade := false
		match playstyle:
			Playstyle.INVASION:
				try_invade = true
			Playstyle.BALANCED:
				try_invade = config.balanced_can_invade \
						and player.monster_zone >= 4 \
						and not player.has_strategy_in_play_matching(CardUtils.is_base)
		# Off schedule, only the invading monster's own payoff makes it invade
		# (BALANCED only while its config lets it invade at all).
		var payoff_only := not try_invade and config.invade_for_payoff \
				and (playstyle == Playstyle.COUNTER or config.balanced_can_invade)
		if payoff_only:
			try_invade = true

		if try_invade:
			var invade_result := _decide_invade(player, opponent, payoff_only)
			if not invade_result.is_empty():
				return invade_result

	# 8. Pass
	return [CardEnums.ActionType.PASS, {}]


func _try_gain_rage(player: PlayerState) -> Array:
	## Try to gain rage by discarding a monster card. Returns empty array if not possible.
	var rage_cards := rules_engine.get_monster_cards_for_rage(player)
	if rage_cards.is_empty():
		return []

	var safe_rage_cards: Array = []
	var combo_reserved := _get_combo_reserved_indices()
	if config.protect_two_step_cards:
		var two_step_count := _count_invade_cards_with_steps(player, 2)
		for idx in rage_cards:
			if idx in combo_reserved:
				continue
			var icon: int = player.hand[idx].get("invasion_icon", 0)
			if icon == 2 and two_step_count <= 1:
				continue
			safe_rage_cards.append(idx)
	else:
		for idx in rage_cards:
			if idx in combo_reserved:
				continue
			safe_rage_cards.append(idx)

	if safe_rage_cards.is_empty():
		return []

	# Invasion playstyle with only monsters: keep best invasion card, discard worst
	if playstyle == Playstyle.INVASION and _all_hand_cards_are_monsters(player):
		if safe_rage_cards.size() > 1 or _find_best_invade_card(player) < 0:
			var worst_invade_idx := _find_worst_invade_card(safe_rage_cards, player)
			return [CardEnums.ActionType.GAIN_RAGE, {"hand_index": worst_invade_idx}]
		return []

	# Discard the least valuable monster — preserve rank-up matches and high-CP cards
	var worst_idx: int = safe_rage_cards[0]
	var worst_val: int = _card_sort_value(player.hand[worst_idx])
	for i in range(1, safe_rage_cards.size()):
		var idx: int = safe_rage_cards[i]
		var val := _card_sort_value(player.hand[idx])
		if val < worst_val:
			worst_val = val
			worst_idx = idx
	return [CardEnums.ActionType.GAIN_RAGE, {"hand_index": worst_idx}]


## The params of the bot's Activate action for hand card `hand_idx`: it
## indicates the first free strategy zone (rule 10.5.2.1.3,
## hunterdurbin/godzilla-sim-issue-tracker#189). Which zone holds a strategy
## card changes nothing in play, so the bot does not weigh it.
static func strategy_play_params(player: PlayerState, hand_idx: int) -> Dictionary:
	var params := {"hand_index": hand_idx}
	var zone := player.get_first_empty_strategy_zone_index()
	if zone >= 0:
		params["strategy_index"] = zone
	return params


func _decide_best_card_play(valid_actions: Array, player: PlayerState, opponent: PlayerState, near_winning: bool, z8_blocked: bool, cp_gap: int = 0) -> Array:
	## Score all playable strategies and battle cards, pick the highest-value one.
	## When cp_gap > 0 (behind on CP), battle cards get a large bonus proportional to their CP.
	## Cards with score <= 0 are never played (e.g. combo-reserved cards with heavy penalty).
	var best_score: int = 0
	var best_result: Array = []
	# Score playable strategies
	if CardEnums.ActionType.PLAY_STRATEGY in valid_actions:
		var playable := rules_engine.get_playable_strategy_cards(player)
		for hand_idx in playable:
			var card: Dictionary = player.hand[hand_idx]
			if is_card_play_cancelled(CardEnums.ActionType.PLAY_STRATEGY, card):
				continue
			var score := _score_card(card, player, opponent, near_winning, z8_blocked)
			score = _get_combo_adjusted_score(hand_idx, score)
			if score > best_score:
				best_score = score
				best_result = [CardEnums.ActionType.PLAY_STRATEGY, strategy_play_params(player, hand_idx)]

	# Score playable battle cards — plan zone assignments for all cards at once.
	# Zone-preferring cards reserve their zones first, then generic cards pick from the rest.
	if CardEnums.ActionType.PLAY_BATTLE in valid_actions:
		var battle_playable := rules_engine.get_playable_battle_cards(player, opponent)

		# Collect tags for all playable battle cards to detect synergy ordering
		var playable_tags: Dictionary = {}  # hand_idx -> Array[String]
		for hand_idx in battle_playable:
			var b_effect := effect_handler.get_effect(player.hand[hand_idx])
			if b_effect:
				playable_tags[hand_idx] = b_effect.get_bot_tags()
			else:
				playable_tags[hand_idx] = []

		# Build scored entries for all playable battle cards
		var entries: Array[Dictionary] = []
		for hand_idx in battle_playable:
			var b_card: Dictionary = player.hand[hand_idx]
			var valid_zones := open_zones(b_card,
					rules_engine.get_valid_zones_for_card(b_card, player, opponent))
			if valid_zones.is_empty():
				continue
			var b_score := _score_card(b_card, player, opponent, near_winning, z8_blocked)
			var b_cp: int = b_card.get("counter_power", 0)
			b_score += int(b_cp / float(config.cp_bonus_divisor))
			# Scale CP bonus with how far behind we are
			if cp_gap > 0:
				b_score += int(b_cp * mini(cp_gap, 20000) / 10000.0)
			# Emergency CP: when opponent at z7+, heavily weight CP to survive invasion
			if opponent.monster_zone >= 7:
				b_score += int(b_cp / 200.0)

			# Synergy enabler bonus: if playing this card first would enable synergies
			# for other cards in hand, boost score so it gets played first
			if config.enable_synergies:
				var my_tags: Array = playable_tags.get(hand_idx, [])
				b_score += _score_enabler_bonus(hand_idx, my_tags, playable_tags)

			# Combo score adjustment (boost when full, penalize when partial)
			b_score = _get_combo_adjusted_score(hand_idx, b_score)

			var has_zone_pref := _card_has_zone_preference(b_card)
			entries.append({
				"hand_idx": hand_idx, "card": b_card, "score": b_score,
				"valid_zones": valid_zones, "has_zone_pref": has_zone_pref,
				"rank": b_card.get("rank", 0), "cp": b_card.get("counter_power", 0),
			})

		# Assign zones: prioritized cards first, then generic cards
		var reserved_zones: Dictionary = {}  # zone_idx -> hand_idx
		# Pass 1: zone-preferring cards claim their preferred zones
		for entry in entries:
			if not entry.has_zone_pref or not entry.has_zone_pref:
				continue
			var zone := _pick_battle_zone(entry.valid_zones, player, opponent, entry.card)
			# An in-play card's destroy zone (EBP02-073 Bloody Chainsaw) serves
			# any battle card: not reserved for this one.
			if zone not in _zones._best_battle_play_destroy_zones(entry.valid_zones, player, opponent):
				reserved_zones[zone] = entry.hand_idx
			entry["assigned_zone"] = zone

		# Pass 2: generic cards pick zones, avoiding reserved ones
		for entry in entries:
			if entry.has("assigned_zone"):
				continue
			var available: Array[int] = []
			for z in entry.valid_zones:
				if z not in reserved_zones:
					available.append(z)
			if available.is_empty():
				available.assign(entry.valid_zones)  # Fallback: use all zones
			var zone := _pick_battle_zone(available, player, opponent, entry.card)
			entry["assigned_zone"] = zone

		# Pick the best entry: highest score, tiebreak by lower rank, higher CP, random
		var best_rank: int = 999
		var best_cp: int = -1
		for entry in entries:
			var is_better: bool = false
			if entry.score > best_score:
				is_better = true
			elif entry.score == best_score:
				if entry.rank < best_rank:
					is_better = true
				elif entry.rank == best_rank:
					if entry.cp > best_cp:
						is_better = true
					elif entry.cp == best_cp:
						is_better = randi() % 2 == 0
			if is_better:
				best_score = entry.score
				best_rank = entry.rank
				best_cp = entry.cp
				best_result = [CardEnums.ActionType.PLAY_BATTLE, {
					"hand_index": entry.hand_idx, "zone_index": entry.assigned_zone}]

	return best_result


func _score_card(card: Dictionary, player: PlayerState, opponent: PlayerState, near_winning: bool, z8_blocked: bool) -> int:
	return _scoring._score_card(card, player, opponent, near_winning, z8_blocked)


func _hand_unlock_count(card: Dictionary, player: PlayerState, opponent: PlayerState) -> int:
	return _scoring._hand_unlock_count(card, player, opponent)


func _score_from_triggers(card: Dictionary, opponent: PlayerState) -> int:
	return _scoring._score_from_triggers(card, opponent)


func _is_valid_destroy_target(opp: PlayerState, zone: int, max_rank: int) -> bool:
	return _zones._is_valid_destroy_target(opp, zone, max_rank)


func _score_synergies(card_tags: Array[String], player: PlayerState, _opponent: PlayerState) -> int:
	return _scoring._score_synergies(card_tags, player, _opponent)


func _score_enabler_bonus(my_idx: int, my_tags: Array, all_playable_tags: Dictionary) -> int:
	return _scoring._score_enabler_bonus(my_idx, my_tags, all_playable_tags)


const ZONE_PREF_TAGS: Array[String] = [
	"zone_dependent", "column_dependent_monster", "column_dependent_battle",
	"avoid_own_adjacent",
]


func _card_has_zone_preference(card: Dictionary) -> bool:
	## Returns true if this card has tags that prefer specific zones, or its
	## effect prefers one now (CardEffect.bot_prefers_zone, EBP05-045).
	var effect := effect_handler.get_effect(card)
	if not effect:
		return false
	var tags := effect.get_bot_tags()
	for tag in tags:
		if tag in ZONE_PREF_TAGS:
			return true
	var player := game_state.players[bot_player_id]
	var opponent := primary_opponent()
	for z in range(8):
		if effect.bot_prefers_zone(player, opponent, z):
			return true
	return false


func _decide_battle_play(player: PlayerState, opponent: PlayerState) -> Array:
	var playable := rules_engine.get_playable_battle_cards(player, opponent)
	if playable.is_empty():
		return []

	# Pick the first playable battle card and best zone, considering effect tags
	for hand_idx in playable:
		var card: Dictionary = player.hand[hand_idx]
		var valid_zones := rules_engine.get_valid_zones_for_card(card, player, opponent)
		if valid_zones.is_empty():
			continue
		var zone := _pick_battle_zone(valid_zones, player, opponent, card)
		return [CardEnums.ActionType.PLAY_BATTLE, {"hand_index": hand_idx, "zone_index": zone}]
	return []


func _get_crush_zone_indices(turns: int = 1) -> Array[int]:
	return _zones._get_crush_zone_indices(turns)


func _is_zone_kept_for_hosted(player: PlayerState, zone_idx: int, card: Dictionary) -> bool:
	return _zones._is_zone_kept_for_hosted(player, zone_idx, card)


func _combo_log_state(event: String) -> void:
	## Log a game state snapshot at a key combo moment.
	var player := game_state.players[bot_player_id]
	var opponent := primary_opponent()
	var our_counter := _our_counter_numbers()
	var their_counter := RulesEngine.counter_numbers(effect_handler.queries, opponent, player)
	# A player's CP is what their counter brings; their threat is what the
	# other side's counter faces.
	var cp: int = our_counter["total_cp"]
	var threat: int = their_counter["threat"]
	var opp_cp: int = their_counter["total_cp"]
	var opp_threat: int = our_counter["threat"]
	var strats: int = 0
	for card in player.hand:
		if card.get("card_type") == CardEnums.CardType.STRATEGY:
			strats += 1
	combo_log.append("T%d %s | z%d(r%d) hand=%d strats=%d rage=%d CP=%d threat=%d | opp z%d CP=%d threat=%d | combo=%s viab=%d" % [
		game_state.turn_number, event,
		player.monster_zone, player.current_monster.get("rank", 0),
		player.hand.size(), strats, player.rage, cp, threat,
		opponent.monster_zone, opp_cp, opp_threat,
		_active_combo_plan.get("state", "none"),
		_active_combo_plan.get("viability", 0)])


func _our_counter_numbers() -> Dictionary:
	## The bot's counter numbers against the opponent (RulesEngine.counter_numbers).
	return RulesEngine.counter_numbers(effect_handler.queries,
			game_state.players[bot_player_id], primary_opponent())


func get_cp_gap() -> int:
	## Returns opponent threat minus bot CP. Positive = bot is behind, negative/zero = bot is ahead.
	return _our_counter_numbers()["gap"]


func can_counter_opponent() -> bool:
	## Returns true if the bot's counter power meets the opponent's threat and
	## no effect prevents the counter — whether the counter will happen.
	return _our_counter_numbers()["lands"]


func is_ahead_on_cp() -> bool:
	## Returns true if the bot's counter power meets the opponent's threat,
	## prevention aside — for CP-investment heuristics, where a prevented
	## counter is no reason to build more CP.
	return get_cp_gap() <= 0


func max_counter_power_remaining(include_hand: bool = true) -> int:
	## Best-case total CP the bot could still field ON TOP of its current
	## board (monster/zones/strategies locked in place) from the remaining
	## main deck (+ hand by default) — engine-evaluated lower bound via the
	## deck-analysis optimizer, cached per composition (KaijuCounterOracle).
	## Own-deck CONTENTS are fair knowledge; draw order is never consulted.
	## -1 when the oracle is disabled (non-KAIJU tiers).
	if not config.kaiju_use_counter_oracle:
		return -1
	return counter_oracle.max_remaining(game_state, bot_player_id, include_hand)


func _pick_battle_zone(valid_zones: Array[int], player: PlayerState, opponent: PlayerState, card: Dictionary = {}) -> int:
	return _zones._pick_battle_zone(valid_zones, player, opponent, card)


func _get_zone_priority(monster_zone: int) -> Array[int]:
	return _zones._get_zone_priority(monster_zone)


func _shuffled(arr: Array) -> Array:
	var copy := arr.duplicate()
	copy.shuffle()
	return copy


func _all_hand_cards_are_monsters(player: PlayerState) -> bool:
	for card in player.hand:
		if card.get("card_type") != CardEnums.CardType.MONSTER:
			return false
	return not player.hand.is_empty()


func _count_monster_cards_in_hand(player: PlayerState) -> int:
	var count: int = 0
	for card in player.hand:
		if card.get("card_type") == CardEnums.CardType.MONSTER:
			count += 1
	return count


func _invasion_blocked_by_rage(player: PlayerState, inv_idx: int, monsters_in_hand: int) -> bool:
	return _invasion._invasion_blocked_by_rage(player, inv_idx, monsters_in_hand)


func _count_invade_cards_with_steps(player: PlayerState, steps: int) -> int:
	return _invasion._count_invade_cards_with_steps(player, steps)


func _find_worst_invade_card(indices: Array, player: PlayerState) -> int:
	return _invasion._find_worst_invade_card(indices, player)


func _find_best_invade_card(player: PlayerState, exclude: Array = []) -> int:
	return _invasion._find_best_invade_card(player, exclude)


func _is_invade1_cost_blocked(player: PlayerState) -> bool:
	return _invasion._is_invade1_cost_blocked(player)


func _ensure_combo_plan() -> void:
	## Ensure combo plan is populated. Called before any card selection/discard
	## that might happen before _decide_main_action (e.g. start-of-turn effects).
	if not _active_combo_plan.is_empty():
		return
	if _combos.is_empty():
		return
	var player := game_state.players[bot_player_id]
	var opponent := primary_opponent()
	for combo in _combos:
		if not combo.enabled:
			continue
		var plan := combo.check(player, opponent, self)
		if plan.is_empty():
			continue
		if _active_combo_plan.is_empty() \
				or (plan.get("state") == "full" and _active_combo_plan.get("state") != "full") \
				or (plan.get("state") == "full" and plan.get("viability", 0) > _active_combo_plan.get("viability", 0)):
			_active_combo_plan = plan


func _get_combo_reserved_indices() -> Array[int]:
	## Returns hand indices reserved by the active combo plan.
	## Full state: all reserved. Partial: only critical pieces (invasion + advancement).
	_ensure_combo_plan()
	if _active_combo_plan.get("state") == "full":
		var reserved: Array[int] = []
		reserved.assign(_active_combo_plan.get("reserved_indices", []))
		return reserved
	# Partial: delegate to the combo for which pieces are critical
	var combo_name_key: String = _active_combo_plan.get("combo_name", "")
	for combo in _combos:
		if combo.combo_name == combo_name_key:
			return combo.get_partial_reserved_indices(_active_combo_plan)
	return []


func _get_combo_invasion_excludes() -> Array[int]:
	## Returns hand indices excluded from invasion use.
	## Only excludes in full state — partial shouldn't block invasion.
	if _active_combo_plan.get("state") != "full":
		return []
	var reserved: Array[int] = []
	reserved.assign(_active_combo_plan.get("reserved_indices", []))
	return reserved


func _get_combo_score_adjustment(hand_idx: int) -> int:
	## Returns score adjustment for a card from the active combo.
	if _active_combo_plan.is_empty():
		return 0
	var name: String = _active_combo_plan.get("combo_name", "")
	for combo in _combos:
		if combo.combo_name == name:
			return combo.get_score_adjustment(_active_combo_plan, hand_idx)
	return 0


func _get_combo_adjusted_score(hand_idx: int, base_score: int) -> int:
	## Returns context-aware adjusted score from the active combo.
	if _active_combo_plan.is_empty():
		return base_score
	var combo_name_key: String = _active_combo_plan.get("combo_name", "")
	var player := game_state.players[bot_player_id]
	var opponent := primary_opponent()
	for combo in _combos:
		if combo.combo_name == combo_name_key:
			return combo.adjust_card_score(_active_combo_plan, hand_idx, base_score,
					player, opponent)
	return base_score


func _get_combo_invasion_preference() -> Dictionary:
	## Returns invasion guidance from the active combo.
	if _active_combo_plan.is_empty():
		return {"preferred_steps": 0, "max_zone": -1, "target_zone": -1}
	var combo_name_key: String = _active_combo_plan.get("combo_name", "")
	var player := game_state.players[bot_player_id]
	var opponent := primary_opponent()
	for combo in _combos:
		if combo.combo_name == combo_name_key:
			return combo.get_invasion_preference(_active_combo_plan, player, opponent, effect_handler.queries)
	return {"preferred_steps": 0, "max_zone": -1, "target_zone": -1}


func _get_combo_battle_zone_avoidance() -> Array[int]:
	## Returns zones to avoid placing battle cards in (combo will crush them).
	if _active_combo_plan.is_empty():
		return []
	var combo_name_key: String = _active_combo_plan.get("combo_name", "")
	var player := game_state.players[bot_player_id]
	for combo in _combos:
		if combo.combo_name == combo_name_key:
			return combo.get_battle_zone_avoidance(_active_combo_plan, player)
	return []


func _should_combo_prioritize_cycling(player: PlayerState, opponent: PlayerState) -> bool:
	## Ask the active combo if the bot should cycle hand (gain rage) before playing cards.
	if _active_combo_plan.is_empty():
		return false
	var combo_name_key: String = _active_combo_plan.get("combo_name", "")
	for combo in _combos:
		if combo.combo_name == combo_name_key:
			return combo.should_prioritize_cycling(_active_combo_plan, player, opponent)
	return false


func _get_combo_execution_action(valid_actions: Array, player: PlayerState,
		opponent: PlayerState) -> Array:
	## Ask the active combo for the next forced action in the execution sequence.
	if _active_combo_plan.is_empty():
		return []
	var combo_name_key: String = _active_combo_plan.get("combo_name", "")
	for combo in _combos:
		if combo.combo_name == combo_name_key:
			return combo.get_execution_action(_active_combo_plan, valid_actions,
					player, opponent, self)
	return []


func _get_combo_monster_rules(player: PlayerState) -> Dictionary:
	## Returns monster play rules from the active combo.
	if _active_combo_plan.is_empty():
		return {}
	var combo_name_key: String = _active_combo_plan.get("combo_name", "")
	for combo in _combos:
		if combo.combo_name == combo_name_key:
			return combo.get_monster_play_rules(_active_combo_plan, player, self)
	return {}


func _should_combo_suppress_invasion(player: PlayerState, opponent: PlayerState) -> bool:
	## Ask the active combo if invasion should be suppressed this frame.
	if _active_combo_plan.is_empty():
		return false
	var combo_name_key: String = _active_combo_plan.get("combo_name", "")
	for combo in _combos:
		if combo.combo_name == combo_name_key:
			return combo.should_suppress_invasion(_active_combo_plan, player, opponent)
	return false


func _decide_invade(player: PlayerState, opponent: PlayerState, payoff_only: bool = false) -> Array:
	return _invasion._decide_invade(player, opponent, payoff_only)


func find_invade_card_with_steps(player: PlayerState, steps: int, exclude: Array = []) -> int:
	return _invasion.find_invade_card_with_steps(player, steps, exclude)


func invasion_cost_preference(player: PlayerState) -> Callable:
	return _invasion.invasion_cost_preference(player)


func _on_confirmation_requested(player_id: int, _prompt: String, _setting: String) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	player_input.resolve_confirmation(bot_player_id)


# --- Monster rank-up ---

func _on_monster_rankup_requested(player_id: int, monsters: Array[Dictionary], valid_indices: Array[int], _prompt: String) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	_combo_log_state("RANKUP")
	var scripted: Variant = _pop_scripted("rankup")
	if scripted is int and scripted in valid_indices:
		player_input.resolve_monster_rankup(bot_player_id, scripted)
		return
	var best := _score_rankup_candidates(monsters, valid_indices)
	player_input.resolve_monster_rankup(bot_player_id, best)


func _score_rankup_candidates(monsters: Array[Dictionary], valid_indices: Array[int]) -> int:
	return _scoring._score_rankup_candidates(monsters, valid_indices)


func triggers_of(card: Dictionary) -> Array:
	## The trigger-map methods `card`'s effect script overrides.
	return _TriggerMap.TRIGGERS.get(card.get("effect_script", ""), [])


func fulfill_method_for(trigger: String) -> StringName:
	## The bot_can_fulfill_* hint answering for `trigger`; &"" = none.
	return _TRIGGER_FULFILL_MAP.get(trigger, &"")


func declared_abilities(card: Dictionary, method: String) -> Array:
	## `card`'s printed-ability declarations on `method`
	## (EffectRegistry.get_abilities): which filter keys the bot's planned
	## events must fill.
	return effect_handler.registry.get_abilities(card, method)


func ability_filters_pass(card: Dictionary, event: TriggerEvent) -> bool:
	## EffectQueries.ability_filters_pass: a planning question, never noting
	## a lost ability.
	return effect_handler.queries.ability_filters_pass(card, event)


func _get_combo_rankup_bonus(monster: Dictionary, player: PlayerState,
		opponent: PlayerState) -> int:
	## Ask all active combos for rank-up preference on this monster.
	if _active_combo_plan.is_empty():
		return 0
	var combo_name_key: String = _active_combo_plan.get("combo_name", "")
	for combo in _combos:
		if combo.combo_name == combo_name_key:
			return combo.get_rankup_bonus(_active_combo_plan, monster,
					player, opponent, self)
	return 0


# --- Effect choice ---

func _on_choice_requested(player_id: int, options: Array[String], _prompt: String) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	var scripted: Variant = _pop_scripted("choice")
	if scripted is int and scripted >= 0 and scripted < options.size():
		player_input.resolve_choice(bot_player_id, scripted)
		return
	var pick: int
	match config.choice_pick_mode:
		0:
			pick = 0
		1:
			pick = randi() % options.size()
		_:
			pick = _score_choice_options(options, _prompt)
	player_input.resolve_choice(bot_player_id, pick)


func _score_choice_options(options: Array[String], prompt: String = "") -> int:
	return _scoring._score_choice_options(options, prompt)


func _pick_evolve_choice(facts: Array[Dictionary], opponent: PlayerState) -> int:
	return _zones._pick_evolve_choice(facts, opponent)


func _on_hand_discard_requested(player_id: int, discard_count: int) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	var player := game_state.players[bot_player_id]
	var scripted: Variant = _pop_scripted("hand_discard")
	if scripted is Array and _valid_scripted_indices(scripted, discard_count, player.hand.size()):
		var scripted_indices: Array[int] = []
		scripted_indices.assign(scripted)
		player_input.resolve_hand_discard(bot_player_id, scripted_indices)
		return
	var indices: Array[int] = _pick_discard_indices(player, discard_count)
	player_input.resolve_hand_discard(bot_player_id, indices)


## True if `values` is exactly `count` unique ints, all valid hand indices.
func _valid_scripted_indices(values: Array, count: int, hand_size: int) -> bool:
	if values.size() != count:
		return false
	var seen: Dictionary = {}
	for v in values:
		if not (v is int) or v < 0 or v >= hand_size or seen.has(v):
			return false
		seen[v] = true
	return true


func _pick_discard_indices(player: PlayerState, count: int) -> Array[int]:
	return _selections._pick_discard_indices(player, count)


func _pick_evolution_card(candidates: Array[Dictionary]) -> Dictionary:
	return _selections._pick_evolution_card(candidates)


func _card_sort_value(card: Dictionary) -> int:
	return _scoring._card_sort_value(card)


func _pick_best_card(cards: Array[Dictionary]) -> Dictionary:
	return _scoring._pick_best_card(cards)


func _sort_cards_by_value(cards: Array[Dictionary]) -> Array[Dictionary]:
	return _scoring._sort_cards_by_value(cards)


func _on_deck_search_requested(player_id: int, matching_cards: Array[Dictionary], _all_cards: Array[Dictionary], _prompt: String, allow_skip: bool = true, decline: PlayerInput.SearchDecline = PlayerInput.SearchDecline.NONE) -> void:
	if player_id != bot_player_id:
		return
	await _delay()

	var scripted: Variant = _pop_scripted("deck_search")
	# An Evolve that can't be played into its zone: the search gains nothing,
	# so the bot doesn't evolve (hunterdurbin/godzilla-sim-issue-tracker#328).
	# A rollout's recorded decline replays as one where it is offered.
	if decline == PlayerInput.SearchDecline.EVOLVE_BLOCKED \
			or (scripted is String and scripted == SCRIPTED_DECLINE and decline != PlayerInput.SearchDecline.NONE):
		player_input.resolve_deck_search(bot_player_id, PlayerInput.DECLINED_SEARCH)
		return
	if scripted is String:
		if scripted.is_empty() and allow_skip:
			player_input.resolve_deck_search(bot_player_id, {})
			return
		var found := _find_card_by_id(matching_cards, scripted)
		if not found.is_empty():
			player_input.resolve_deck_search(bot_player_id, found)
			return

	var selected: Dictionary
	# Evolution search: only evolve if a candidate has >= CP, prefer highest rank
	if decline == PlayerInput.SearchDecline.EVOLVE:
		selected = _pick_evolution_card(matching_cards)
	else:
		# Default: pick best matching card by CP/threat then lowest rank
		selected = _pick_best_card(matching_cards)
	player_input.resolve_deck_search(bot_player_id, selected)


## Find a card by exact instance id, falling back to another copy of the same
## base card (rollout determinization can hand the plan a different copy).
func _find_card_by_id(cards: Array[Dictionary], card_id: String) -> Dictionary:
	for card in cards:
		if str(card.get("id", "")) == card_id:
			return card
	for card in cards:
		if CardUtils.base_id(card) == CardUtils.base_id({"id": card_id}):
			return card
	return {}


# --- Deck arrange ---

func _on_deck_arrange_requested(player_id: int, cards: Array[Dictionary], _prompt: String) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	var scripted: Variant = _pop_scripted("deck_arrange")
	if scripted is Dictionary:
		var arranged := _scripted_deck_arrange(cards, scripted)
		if not arranged.is_empty():
			player_input.resolve_deck_arrange(bot_player_id, arranged["keep"], arranged["discard"])
			return
	var plan := _plan_deck_arrange(cards)
	player_input.resolve_deck_arrange(bot_player_id, plan["keep"], plan["discard"])


## Rebuild a recorded keep/discard arrangement against the live card list.
## Returns {} unless the recorded ids cover the live cards exactly.
func _scripted_deck_arrange(cards: Array[Dictionary], scripted: Dictionary) -> Dictionary:
	var pool: Array[Dictionary] = cards.duplicate()
	var keep: Array[Dictionary] = []
	var discard: Array[Dictionary] = []
	for ids_key in ["keep", "discard"]:
		var target: Array[Dictionary] = keep if ids_key == "keep" else discard
		var ids: Variant = scripted.get(ids_key, [])
		if not (ids is Array):
			return {}
		for card_id in ids:
			var found := _find_card_by_id(pool, str(card_id))
			if found.is_empty():
				return {}
			target.append(found)
			pool.erase(found)
	if not pool.is_empty():
		return {}
	return {"keep": keep, "discard": discard}


## Pure keep/discard/reorder decision — shared by the live handler above and
## the KAIJU rollout input.
func _plan_deck_arrange(cards: Array[Dictionary]) -> Dictionary:
	var player := game_state.players[bot_player_id]
	var active := player.current_monster
	var active_rank: int = active.get("rank", 0) if not active.is_empty() else -1
	var active_traits: Array = active.get("traits", []) if not active.is_empty() else []

	var keep: Array[Dictionary] = []
	var discard: Array[Dictionary] = []

	for card in cards:
		if card.get("card_type") == CardEnums.CardType.MONSTER:
			# Keep monsters that match active monster (rank-up / burst potential)
			var dominated := true
			if not active.is_empty():
				var card_rank: int = card.get("rank", 0)
				var card_traits: Array = card.get("traits", [])
				if card_rank == active_rank:
					dominated = false  # Same rank = rank-up candidate
				for t in card_traits:
					if t in active_traits:
						dominated = false  # Shared trait = same monster line
						break
				if card.get("invasion_icon", 0) > 0:
					dominated = false  # Has invasion value
				if effect_handler:
					var effect := effect_handler.get_effect(card)
					if effect and effect.get_burst_rank() == active_rank:
						dominated = false  # Burst rank match
			else:
				dominated = false  # No active monster, keep everything
			if dominated:
				discard.append(card)
			else:
				keep.append(card)
		else:
			keep.append(card)

	# Sort kept cards: best on top (first drawn)
	keep.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _card_sort_value(a) > _card_sort_value(b))

	return {"keep": keep, "discard": discard}


# --- Card select ---

func _on_card_select_requested(player_id: int, matching_cards: Array[Dictionary], _all_cards: Array[Dictionary], _prompt: String, min_count: int, max_count: int) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	var scripted: Variant = _pop_scripted("card_select")
	if scripted is Array and scripted.size() >= min_count and scripted.size() <= max_count:
		var pool: Array[Dictionary] = matching_cards.duplicate()
		var picks: Array[Dictionary] = []
		for card_id in scripted:
			var found := _find_card_by_id(pool, str(card_id))
			if found.is_empty():
				picks.clear()
				break
			picks.append(found)
			pool.erase(found)
		if picks.size() == scripted.size():
			player_input.resolve_card_select(bot_player_id, picks)
			return
	# Pick best N matching cards sorted by CP/threat then lowest rank
	var sorted := _sort_cards_by_value(matching_cards)
	var selected: Array[Dictionary] = []
	for i in range(mini(min_count, sorted.size())):
		selected.append(sorted[i])
	player_input.resolve_card_select(bot_player_id, selected)


# --- Hand card selection ---

func _on_hand_card_selection_requested(player_id: int, valid_indices: Array[int], prompt: String, allow_skip: bool) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	if valid_indices.is_empty():
		player_input.resolve_hand_card_selection(bot_player_id, -1)
		return
	var scripted: Variant = _pop_scripted("hand_card")
	if scripted is int and (scripted in valid_indices or (scripted == -1 and allow_skip)):
		player_input.resolve_hand_card_selection(bot_player_id, scripted)
		return
	if declines_hand_card(prompt, allow_skip):
		player_input.resolve_hand_card_selection(bot_player_id, pick_triggering_discard(valid_indices))
		return
	var player := game_state.players[bot_player_id]
	# Protect combo pieces: recompute reserved indices fresh (hand may have changed
	# since _decide_main_action) and also protect the last 2-step invasion card.
	_active_combo_plan = {}  # Force recompute with current hand state
	var combo_reserved := _get_combo_reserved_indices()
	var safe_indices: Array[int] = []
	for idx in valid_indices:
		if idx in combo_reserved:
			continue
		# Protect last 2-step invasion card even if not in combo plan
		if _is_last_two_step_card(player, idx):
			continue
		safe_indices.append(idx)
	var pick_from: Array[int] = safe_indices if not safe_indices.is_empty() else valid_indices
	# Pick the hand card with highest CP/threat, lowest rank
	var best_idx: int = pick_from[0]
	var best_val: int = _card_sort_value(player.hand[best_idx])
	for i in range(1, pick_from.size()):
		var idx: int = pick_from[i]
		var val := _card_sort_value(player.hand[idx])
		if val > best_val:
			best_val = val
			best_idx = idx
	player_input.resolve_hand_card_selection(bot_player_id, best_idx)


func declines_hand_card(prompt: String, allow_skip: bool) -> bool:
	## Whether the bot won't pay a hand-card prompt for what it buys: an
	## optional one its own resolving ability does not want paid now
	## (CardEffect.bot_wants_hand_card). pick_triggering_discard then answers.
	if not allow_skip:
		return false
	var card: Dictionary = _own_resolving_card()
	var effect := effect_handler.get_effect(card) if not card.is_empty() else null
	return effect != null and not effect.bot_wants_hand_card(
			game_state.players[bot_player_id], primary_opponent(), card, prompt, effect_handler)


func pick_triggering_discard(valid_indices: Array[int]) -> int:
	return _selections.pick_triggering_discard(valid_indices)


func _is_last_two_step_card(player: PlayerState, hand_idx: int) -> bool:
	return _invasion._is_last_two_step_card(player, hand_idx)


func _on_zone_target_requested(player_id: int, target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, max_rank: int = -1) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	if valid_zones.is_empty() and allow_skip:
		player_input.resolve_zone_target(bot_player_id, -1)
	elif not valid_zones.is_empty():
		var scripted: Variant = _pop_scripted("zone")
		if scripted is int and (scripted in valid_zones or (scripted == -1 and allow_skip)):
			player_input.resolve_zone_target(bot_player_id, scripted)
			return
		if skips_protected_only(target_player_id, valid_zones, allow_skip):
			player_input.resolve_zone_target(bot_player_id, -1)
			return
		player_input.resolve_zone_target(bot_player_id, pick_zone_target(target_player_id, valid_zones, prompt, max_rank))
	else:
		player_input.resolve_zone_target(bot_player_id, -1)


func _own_resolving_card() -> Dictionary:
	## The card whose ability CheckTiming is resolving, when it is the
	## bot's ({} otherwise): the card that answers its own prompts
	## (CardEffect.get_bot_choice / get_bot_zone_target).
	if effect_handler == null or effect_handler.check_timing == null \
			or effect_handler.check_timing.active_player_id != bot_player_id:
		return {}
	return effect_handler.check_timing.active_card


func pick_zone_target(target_player_id: int, valid_zones: Array[int], prompt: String, max_rank: int = -1) -> int:
	## The bot's answer to a select_zone_target prompt (non-empty
	## `valid_zones`): what the bot's own resolving ability declares
	## (CardEffect.get_bot_zone_target, e.g. EBP05-056's Rodan), else the
	## opponent-zone pick for their zones and the zone priority for its own.
	var player := game_state.players[bot_player_id]
	var opponent := _target_board_owner(target_player_id)
	var declared: int = _zones._declared_zone_target(target_player_id, valid_zones, prompt, player, opponent)
	if declared >= 0:
		return declared
	if target_player_id != bot_player_id:
		return _pick_opponent_zone_target(valid_zones, player, opponent, max_rank, _resolving_destroy_whose(prompt))
	return _pick_own_zone_target(valid_zones, player)


func destroyable_zones(target_player_id: int, valid_zones: Array[int]) -> Array[int]:
	return _zones.destroyable_zones(target_player_id, valid_zones)


func prefer_destroyable(target_player_id: int, valid_zones: Array[int]) -> Array[int]:
	return _zones.prefer_destroyable(target_player_id, valid_zones)


func skips_protected_only(target_player_id: int, valid_zones: Array[int], allow_skip: bool) -> bool:
	return _zones.skips_protected_only(target_player_id, valid_zones, allow_skip)


func _resolving_destroy_whose(prompt: String) -> CardEnums.Whose:
	## Whose battle cards the bot's resolving ability destroys around the
	## zone it asks for (CardEffect.get_bot_destroy_whose); OPPONENTS when
	## no ability of the bot's is resolving.
	var card: Dictionary = _own_resolving_card()
	var effect := effect_handler.get_effect(card) if not card.is_empty() else null
	return effect.get_bot_destroy_whose(prompt) if effect else CardEnums.Whose.OPPONENTS


func _on_zones_target_requested(player_id: int, target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, _prompt: String, constraints: Dictionary = {}) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	var scripted: Variant = _pop_scripted("zones")
	if scripted is Array and _valid_scripted_zones(scripted, valid_zones, count, up_to) \
			and ZoneSelectConstraints.is_valid(constraints, scripted):
		var scripted_zones: Array[int] = []
		scripted_zones.assign(scripted)
		player_input.resolve_zones_target(bot_player_id, scripted_zones)
		return
	# Greedy: repeatedly take the best zone from the shrinking pool. Always
	# picks the max even in up-to mode — fine while every caller destroys
	# opponent zones; revisit if the primitive ever targets the bot's own board.
	var player := game_state.players[bot_player_id]
	var opponent := _target_board_owner(target_player_id)
	# In up-to mode, the bot never picks a card the open destroy cannot
	# destroy (destroyable_zones). In exact mode it may have to, but the
	# pickers below take those cards last (prefer_destroyable).
	var pool := (destroyable_zones(target_player_id, valid_zones) if up_to else valid_zones).duplicate()
	var picks: Array[int] = []
	while picks.size() < count and not pool.is_empty():
		# Constraints (rank budget): only offer zones that still fit.
		var fits: Array[int] = []
		for z in pool:
			if ZoneSelectConstraints.can_add(constraints, picks, z):
				fits.append(z)
		if fits.is_empty():
			break
		var zone: int = _pick_opponent_zone_target(fits, player, opponent) \
			if target_player_id != bot_player_id \
			else _pick_own_zone_target(fits, player)
		if zone < 0:
			break
		picks.append(zone)
		pool.erase(zone)
	player_input.resolve_zones_target(bot_player_id, picks)


## True if `values` are unique valid zones honoring the count contract
## (exactly `count` in exact mode, at most `count` in up-to mode).
func _valid_scripted_zones(values: Array, valid_zones: Array[int], count: int, up_to: bool) -> bool:
	if values.size() > count or (not up_to and values.size() != mini(count, valid_zones.size())):
		return false
	var seen: Dictionary = {}
	for v in values:
		if not (v is int) or v not in valid_zones or seen.has(v):
			return false
		seen[v] = true
	return true


func _pick_opponent_zone_target(valid_zones: Array[int], player: PlayerState, opponent: PlayerState, max_rank: int = -1, whose: CardEnums.Whose = CardEnums.Whose.OPPONENTS) -> int:
	return _zones._pick_opponent_zone_target(valid_zones, player, opponent, max_rank, whose)


func _pick_own_zone_target(valid_zones: Array[int], player: PlayerState) -> int:
	return _zones._pick_own_zone_target(valid_zones, player)


func _on_strategy_target_requested(player_id: int, _target_player_id: int, valid_indices: Array[int], _prompt: String) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	if valid_indices.is_empty():
		return
	var scripted: Variant = _pop_scripted("strategy")
	if scripted is int and scripted in valid_indices:
		player_input.resolve_strategy_target(bot_player_id, scripted)
		return
	player_input.resolve_strategy_target(bot_player_id, valid_indices[0])


# --- Opponents (All Together) ---

func primary_opponent(player_id: int = -1) -> PlayerState:
	## The opponent the bot's plans are made against
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 20): at Head-to-head,
	## the opponent; at an All Together table, the opponent closest to
	## winning among `player_id`'s opponents (GameState.closest_to_winning)
	## — the counter opponent the bot's counter phase would pick (AT-5.4.1),
	## and in it the counter opponent itself (get_opponents leaves the
	## isolated players out, AT-5.4.2). `player_id` -1: the bot's seat.
	if player_id < 0:
		player_id = bot_player_id
	if not game_state.is_all_together():
		return game_state.players[game_state.next_player(player_id)]
	var candidates: Array[int] = []
	for opponent in game_state.get_opponents(player_id):
		candidates.append(opponent.player_id)
	if candidates.is_empty():
		return invasion_defender(player_id)
	return game_state.players[game_state.closest_to_winning(candidates)]


func invasion_defender(player_id: int = -1) -> PlayerState:
	## The player whose zone 8 the bot's monster invades into: the previous
	## player (AT-3.1.2; GLOSSARY: Previous player). Its zone-8 battle card is
	## the only one that blocks the bot's victory through invasion. At
	## Head-to-head, the opponent. `player_id` -1: the bot's seat.
	return game_state.players[game_state.previous_player(bot_player_id if player_id < 0 else player_id)]


func _target_board_owner(target_player_id: int) -> PlayerState:
	## The opponent whose board a zone-target prompt asks about: the prompt's
	## target player, or the primary opponent when the bot's own board is asked.
	if target_player_id == bot_player_id or target_player_id < 0 \
			or target_player_id >= game_state.players.size():
		return primary_opponent()
	return game_state.players[target_player_id]


func _on_opponent_choice_requested(player_id: int, candidates: Array[int], _prompt: String,
		kind: PlayerInput.OpponentChoice) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	if candidates.is_empty():
		return
	player_input.resolve_opponent_choice(bot_player_id, pick_opponent(candidates, kind))


func pick_opponent(candidates: Array[int], kind: PlayerInput.OpponentChoice) -> int:
	## The bot's answer to PlayerInput.choose_opponent
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 20): for a choice of
	## player (PLAYER: an effect's SINGLE opponent, the counter-opponent tie)
	## the candidate closest to winning (GameState.closest_to_winning); for a
	## PICK_ANY target pick's board (TARGET_BOARD) the board whose best target
	## scores highest (pick_target_board).
	if kind == PlayerInput.OpponentChoice.TARGET_BOARD:
		return pick_target_board(candidates)
	return game_state.closest_to_winning(candidates)


func pick_target_board(candidates: Array[int]) -> int:
	## A PICK_ANY target pick's board (AT-6.2.3;
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 20): each candidate's
	## battle cards are scored as the opponent-zone pick scores them
	## (_pick_opponent_zone_target) and the board with the best target wins:
	## the previous player's zone-8 card when it blocks a near invasion
	## victory first, then the highest counted CP of the zone the pick would
	## take, then the candidate closest to winning. The card filter of the
	## pick is not known here, so every battle card counts — but during a
	## destroy's target prompt, only those the destroy can destroy
	## (destroyable_zones; Q804).
	var player := game_state.players[bot_player_id]
	var q: EffectQueries = effect_handler.queries
	var ordered: Array[int] = candidates.duplicate()
	var closest := game_state.closest_to_winning(candidates)
	ordered.erase(closest)
	ordered.push_front(closest)
	var best_pid: int = ordered[0]
	var best_score := Vector2i(-1, -1)
	for pid in ordered:
		var opponent: PlayerState = game_state.players[pid]
		var zones := destroyable_zones(pid, opponent.get_battle_card_zone_indices())
		if zones.is_empty():
			continue
		var zone := _pick_opponent_zone_target(zones, player, opponent)
		var blocks: int = 1 if zone == 7 and player.monster_zone >= 6 \
				and opponent == invasion_defender() else 0
		var counted: Array[int] = q.in_counter_view(pid,
				func() -> Array[int]: return TotalBreakdown.zone_cps(q.totals.cp(pid)))
		var score := Vector2i(blocks, counted[zone])
		if score > best_score:
			best_score = score
			best_pid = pid
	return best_pid


# --- Cards revealed ---

func _on_cards_revealed_requested(player_id: int, _cards: Array[Dictionary], _title: String) -> void:
	if player_id != bot_player_id:
		return
	await _delay()
	player_input.resolve_cards_revealed(bot_player_id)
