extends Node

## Runs N bot-vs-bot games headlessly and prints summary statistics.
## Usage: godot --headless --path . tests/sim/BotSimulationRunner.tscn \
##          [-- --games=N --seed=S --p1=HARD --p2=KAIJU --deck1="Name" --deck2="Name"]
##          [--only-game=N] [--trace]
##          [--table=all-together --seats=3|4 ...]  (N-seat: all_together_sim_runner.gd)
## Command-line args override the exports below (difficulty by enum name).
## --only-game=N plays just game N of the run (its seed and starting player),
## numbered N. --trace prints [SimTrace] lines: a pile snapshot at each turn
## start, each log token, each ability that starts resolving and each
## passive effect applied (`passive:<kind>`). Together
## they replay one split game of a sim diff with the detail to explain it
## (run_sim_diff.sh, trace_divergence.py).
## Before any game it resolves both deck specs to .deck files and prints a
## `[SimDeck] p<n> <absolute path>` line per player; a spec that names no
## file (an unknown decklist name, a missing @file) prints one
## `[SimFatal] <reason>` line instead and quits with exit code 1, with no
## game played (run_sim_diff.sh fails the pair on it).

@export var num_games: int = 200
@export var p1_difficulty: BotConfig.Difficulty = BotConfig.Difficulty.HARD
@export var p2_difficulty: BotConfig.Difficulty = BotConfig.Difficulty.HARD
@export var p1_deck_name: String = "@tests/sim/decks/esd01_starter.deck"
@export var p2_deck_name: String = "@tests/sim/decks/esd02_starter.deck"
@export var base_seed: int = 0
## Record a replay JSON per game for the replay-stats tuning loop
## (scripts/tools/replay_stats/). Off by default: recording consumes no RNG,
## but baselines stay provably byte-identical this way.
@export var record_replays: bool = false
## Outside user://replays/<version>/recent/ so prune_recent never eats them.
@export var replay_dir: String = "user://replays/sim/"
## Print [SimTrace] lines (see the header). Consumes no RNG.
@export var trace: bool = false

## The .deck file each player's spec resolved to (absolute), set by
## resolve_decks() before the first game.
var deck_files: Array[String] = ["", ""]

var _games_completed: int = 0
var _results: Array[Dictionary] = []
var _current_turn_manager: TurnManager
var _current_bots: Array = [] # [BotPlayer, BotPlayer]
var _game_running: bool = false
var _recorder: ReplayRecorder = null
## base card id -> number of times one of its abilities started resolving,
## summed over every game. Printed as the [SimEffects] line.
var _effect_counts: Dictionary[String, int] = {}
var _effect_counts_available: bool = false
## KAIJU plan divergences summed over every game, from each bot's
## kaiju_diverged_count(). Printed as the [SimKaiju] line ("unavailable" on a
## base tree older than that method; run_sim_diff shows it as "?").
var _kaiju_diverged: int = 0
var _kaiju_counts_available: bool = false
## base card id -> number of times one of its passive effects was applied
## and changed an outcome (GameEvents.passive_applied), summed over every
## game. Printed as the [SimPassives] line ("unavailable" on a tree older
## than the signal). Each application also counts under
## `passive_kind:<kind>` in [SimEvents].
var _passive_counts: Dictionary[String, int] = {}
var _passive_counts_available: bool = false
## Rule-event counts summed over every game, printed as the [SimEvents] line:
## each GameEvents script-signal emission under its signal name
## (`monster_countered`), and each EffectHandler log token under `log:<type>`
## (`log:burst_played`). Engine events that start no card ability — a Burst
## play, a counter rank-up — show up here, not in [SimEffects]. Every name
## this tree can emit is seeded at 0 (its GameEvents signals and the token
## types in its game_log.gd), so event_counts.py tells "never happened" (0)
## from "not in this tree" (absent): a signal or token type only one side
## has is reported as added / removed, not as a moved count.
var _event_counts: Dictionary[String, int] = {}
## Card conservation: card id -> how many areas hold it, at the last check
## this game (reset per game). See _check_card_conservation.
var _card_census: Dictionary[String, int] = {}
const _GAME_LOG_PATH := "res://scripts/replay/game_log.gd"


func _ready() -> void:
	# Uncap frame rate for maximum simulation speed
	Engine.max_fps = 0
	Engine.physics_ticks_per_second = 10000
	if _hand_off_to_all_together():
		return
	_apply_cmdline_overrides()
	if base_seed == 0:
		base_seed = randi()
	print("=== Bot Simulation Starting (%d games, seed=%d) ===" % [num_games, base_seed])
	print("P1: %s  |  P2: %s" % [
		BotConfig.Difficulty.keys()[p1_difficulty],
		BotConfig.Difficulty.keys()[p2_difficulty]])
	var failure := resolve_decks()
	if not failure.is_empty():
		_fatal(failure)
		return
	for i in range(2):
		print("[SimDeck] p%d %s" % [i + 1, deck_files[i]])
	_start_next_game()


## `--table=all-together` plays an N-seat table: the All Together runner
## takes over with the same arguments (all_together_sim_runner.gd). Reads
## the arguments only: a Head-to-head run (no --table, or --table=head-to-head)
## goes on exactly as before. An unknown table is a [SimFatal].
func _hand_off_to_all_together() -> bool:
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--table="):
			continue
		var table: String = arg.substr("--table=".length())
		if table == "all-together":
			get_tree().change_scene_to_file.call_deferred("res://tests/sim/AllTogetherSimRunner.tscn")
			return true
		if table != "head-to-head":
			_fatal("--table=%s: unknown table (head-to-head or all-together)" % table)
			return true
	return false


## The absolute path of the .deck file a deck spec names, or "" when none:
## "@<path>" is that file (res://, absolute, or relative to the project);
## any other spec is a decklist name, looked up as the game looks it up.
func deck_file(spec: String) -> String:
	if spec.is_empty():
		return ""
	var path: String
	if spec.begins_with("@"):
		path = spec.substr(1)
		if not path.begins_with("res://") and not path.is_absolute_path():
			path = "res://" + path
	else:
		# The private lookup by name: the base worktree of a sim diff runs this
		# runner against its own DecklistManager, and every tree has this one.
		path = DecklistManager._find_decklist_path(spec)
	if path.is_empty() or not FileAccess.file_exists(path):
		return ""
	return ProjectSettings.globalize_path(path)


## Resolves both deck specs into deck_files. Returns "" when both name a
## file, else why the first one does not (the [SimFatal] reason).
func resolve_decks() -> String:
	for i in range(2):
		var spec: String = p1_deck_name if i == 0 else p2_deck_name
		deck_files[i] = deck_file(spec)
		if spec.is_empty():
			return "deck%d is empty: pass a decklist name or @<path>" % (i + 1)
		if deck_files[i].is_empty():
			return "deck%d \"%s\" names no .deck file (a decklist name in %s, or @<path>)" % [
					i + 1, spec, ProjectSettings.globalize_path(DecklistManager.DECKLIST_DIR)]
	return ""


## Ends the run before (or instead of) the next game: one [SimFatal] line,
## exit code 1. run_sim_diff.sh stops waiting on it and fails the pair.
func _fatal(reason: String) -> void:
	print("[SimFatal] %s" % reason)
	_game_running = false
	get_tree().quit(1)


func _apply_cmdline_overrides() -> void:
	var only_game: int = 0
	for arg in OS.get_cmdline_user_args():
		var key: String = arg.get_slice("=", 0)
		var value: String = arg.substr(key.length() + 1)
		match key:
			"--games": num_games = int(value)
			"--seed": base_seed = int(value)
			"--p1": p1_difficulty = _difficulty(value, p1_difficulty)
			"--p2": p2_difficulty = _difficulty(value, p2_difficulty)
			"--deck1": p1_deck_name = value
			"--deck2": p2_deck_name = value
			"--record-replays": record_replays = true
			"--trace": trace = true
			"--only-game": only_game = maxi(int(value), 1)
			"--table": pass # head-to-head: checked by _hand_off_to_all_together
			_: push_warning("BotSimulationRunner: unknown arg %s" % arg)
	# After the loop, so it wins over --games in any argument order. Games
	# run in order from _games_completed: start at N-1 and stop after N.
	if only_game > 0:
		_games_completed = only_game - 1
		num_games = only_game


## Loads the .deck file at <path> (absolute, from deck_file) as the player's
## deck, named <deck_name>; false when it cannot be read.
func _select_deck_file(player_id: int, path: String, deck_name: String) -> bool:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return false
	var data: Dictionary = DecklistManager.parse_decklist_text(text)
	DecklistManager.set_player_deck_from_entries(player_id, deck_name, data["monster"], data["main"])
	return true


func _difficulty(value: String, fallback: BotConfig.Difficulty) -> BotConfig.Difficulty:
	var idx: int = BotConfig.Difficulty.keys().find(value.to_upper())
	if idx < 0:
		push_warning("BotSimulationRunner: unknown difficulty %s" % value)
		return fallback
	return idx as BotConfig.Difficulty


func _start_next_game() -> void:
	# Break the previous match's reference cycles so each game's engine graph
	# can be freed (otherwise every game leaks until process exit). Runs via
	# call_deferred, so the finished game's coroutine stack has unwound.
	if _current_turn_manager:
		_current_turn_manager.teardown()
		_current_turn_manager = null
	_current_bots = []
	_card_census = {}

	if _games_completed >= num_games:
		_print_summary()
		get_tree().quit()
		return

	seed(base_seed + _games_completed)

	# Set up decks via DecklistManager from the .deck files resolve_decks()
	# found and [SimDeck] reported, so every game plays exactly that file (a
	# deck saved mid-run under the same name cannot swap in). Named as
	# select_deck_for_player names it: the decklist name, or an @file's
	# basename. A deck that fails to load ends the run: playing on would use
	# another deck.
	for i in range(2):
		var spec: String = p1_deck_name if i == 0 else p2_deck_name
		var deck_name: String = deck_files[i].get_file().get_basename() if spec.begins_with("@") else spec
		if not _select_deck_file(i, deck_files[i], deck_name):
			_fatal("deck%d \"%s\" failed to load from %s" % [i + 1, spec, deck_files[i]])
			return

	# Create TurnManager and set up the game
	_current_turn_manager = TurnManager.new()
	_current_turn_manager.setup(CardData)

	# Create two bots
	var bot1 := BotPlayer.new()
	bot1.config = BotConfig.from_difficulty(p1_difficulty)
	bot1.config.action_delay = 0.0
	bot1.bot_player_id = 0
	bot1.game_state = _current_turn_manager.game_state
	bot1.rules_engine = _current_turn_manager.rules_engine
	bot1.turn_manager = _current_turn_manager
	bot1.action_handler = _current_turn_manager.action_handler
	bot1.effect_handler = _current_turn_manager.action_handler.effect_handler
	bot1.scene_tree = get_tree() # Needed for async signal timing

	var bot2 := BotPlayer.new()
	bot2.config = BotConfig.from_difficulty(p2_difficulty)
	bot2.config.action_delay = 0.0
	bot2.bot_player_id = 1
	bot2.game_state = _current_turn_manager.game_state
	bot2.rules_engine = _current_turn_manager.rules_engine
	bot2.turn_manager = _current_turn_manager
	bot2.action_handler = _current_turn_manager.action_handler
	bot2.effect_handler = _current_turn_manager.action_handler.effect_handler
	bot2.scene_tree = get_tree()

	_current_bots = [bot1, bot2]

	# Per-card resolution counts for run_sim_diff's [SimEffects] line. A base
	# tree older than GameEvents.effect_resolving reports no counts.
	var bus: GameEvents = _current_turn_manager.events
	if bus.has_signal("effect_resolving"):
		_effect_counts_available = true
		bus.connect("effect_resolving", _on_effect_resolving)
		if trace:
			bus.connect("effect_resolving", _trace_resolving)
	# Per-card passive counts ([SimPassives]); a base tree older than
	# GameEvents.passive_applied reports none.
	if bus.has_signal("passive_applied"):
		_passive_counts_available = true
		bus.connect("passive_applied", _on_passive_applied)
		var kinds: Array = bus.get_script().get_script_constant_map().get("PASSIVE_KINDS", [])
		for kind: String in kinds:
			_event_counts.get_or_add("passive_kind:" + kind, 0)
	for sig: Dictionary in bus.get_script().get_script_signal_list():
		var sig_name: String = sig["name"]
		_event_counts.get_or_add(sig_name, 0)
		bus.connect(sig_name, _count_event.bind(sig_name).unbind(sig["args"].size()))
	_seed_log_types()
	# Both log sources: the engine's (effects, plays) and the turn flow's
	# (turn_start, phase_start, player_pass, turn_end, game_over).
	_current_turn_manager.action_handler.effect_handler.log_message.connect(_on_log_message)
	_current_turn_manager.log_message.connect(_on_log_message)

	# Instant confirmation — resolve synchronously (no await, no frame wait).
	# Must be connected BEFORE bot handlers so it fires first. Uses a named
	# method: a lambda capturing `pin` would store a strong self-reference on
	# the pin's own signal and leak one SignalPlayerInput per game.
	var pin: SignalPlayerInput = _current_turn_manager.player_input
	pin.confirmation_requested.connect(_on_sim_confirmation)

	# Connect signals for both bots (same pattern as GameSession._make_bot)
	for bot in _current_bots:
		bot.player_input = pin
		_current_turn_manager.awaiting_player_action.connect(bot._on_awaiting_action)
		pin.monster_rankup_requested.connect(bot._on_monster_rankup_requested)
		pin.choice_requested.connect(bot._on_choice_requested)
		pin.hand_discard_requested.connect(bot._on_hand_discard_requested)
		pin.deck_search_requested.connect(bot._on_deck_search_requested)
		pin.deck_arrange_requested.connect(bot._on_deck_arrange_requested)
		pin.card_select_requested.connect(bot._on_card_select_requested)
		pin.hand_card_selection_requested.connect(bot._on_hand_card_selection_requested)
		pin.zone_target_requested.connect(bot._on_zone_target_requested)
		# Multi-zone picks too, as game_session.setup_bot: unconnected, the
		# pin answers with PlayerInput's default (the first zones offered).
		pin.zones_target_requested.connect(bot._on_zones_target_requested)
		pin.strategy_target_requested.connect(bot._on_strategy_target_requested)
		pin.cards_revealed_requested.connect(bot._on_cards_revealed_requested)

	# Analyze decks / init combos
	bot1.analyze_deck()
	bot2.analyze_deck()

	# Connect game_ended to record result
	_current_turn_manager.game_ended.connect(_on_game_ended)

	# Safety: cap at 50 turns to avoid infinite loops
	_current_turn_manager.turn_started.connect(_on_turn_started)

	if record_replays:
		_recorder = ReplayRecorder.new()
		var deck_names: Array[String] = [p1_deck_name, p2_deck_name]
		_recorder.start(_current_turn_manager.game_state, base_seed + _games_completed, "sim",
				"%s_vs_%s" % [BotConfig.Difficulty.keys()[p1_difficulty], BotConfig.Difficulty.keys()[p2_difficulty]],
				deck_names, get_tree())
		# set(): a base tree's recorder (run_sim_diff copies this runner
		# there) may have no `effect_handler` yet.
		_recorder.set(&"effect_handler", _current_turn_manager.effect_handler)
		_current_turn_manager.log_message.connect(_recorder.on_log_message)
		# Effect-layer tokens (played_*, rage_gained, invaded, effect_*) are
		# emitted on the effect handler, not the TurnManager.
		_current_turn_manager.effect_handler.log_message.connect(_recorder.on_log_message)
		_current_turn_manager.sub_phase_changed.connect(_recorder.on_phase_boundary)
		_current_turn_manager.turn_started.connect(func(_pid: int) -> void:
			if _recorder:
				_recorder.on_state_changed())

	_game_running = true
	_current_turn_manager.start_game(_games_completed % 2) # Alternate starting player


## Runs on a base tree too (run_sim_diff copies this runner there): before
## hunterdurbin/godzilla-sim-issue-tracker#336 the signal had no seat
## (`seat_or_prompt` was the prompt) and the answer took none.
func _on_sim_confirmation(seat_or_prompt: Variant, _prompt_or_setting: String, _setting: Variant = null) -> void:
	if _current_turn_manager and _current_turn_manager.player_input:
		var pin: PlayerInput = _current_turn_manager.player_input
		if pin.get_method_argument_count(&"resolve_confirmation") == 0:
			pin.call(&"resolve_confirmation")
		else:
			pin.call(&"resolve_confirmation", int(seat_or_prompt))


func _on_turn_started(player_id: int) -> void:
	if _game_running:
		_print_turn_trace(player_id)
		_check_card_conservation()
		if trace:
			_trace_piles()
	if _current_turn_manager.game_state.turn_number > 50:
		print("[Sim] Game %d exceeded 50 turns — forcing draw" % (_games_completed + 1))
		_record_result(-1, "Turn limit exceeded")
		_current_turn_manager.is_game_over = true
		_game_running = false
		_start_next_game.call_deferred()


## One [SimTurn] line per turn start: both players' zone, monster (base id
## and rank), rage and hand size. run_sim_diff.sh copies this runner into the
## base worktree, so base and head print the same format and the first
## differing line shows where a seed-matched game split.
func _print_turn_trace(active_player_id: int) -> void:
	var gs: GameState = _current_turn_manager.game_state
	var sides: Array[String] = []
	for i in range(2):
		var p: PlayerState = gs.players[i]
		sides.append("p%d z%d %s r%d rage=%d hand=%d" % [i + 1, p.monster_zone,
				CardUtils.base_id(p.current_monster), p.current_monster.get("rank", 0),
				p.rage, p.hand.size()])
	print("[SimTurn] game=%d t=%d active=p%d | %s" % [_games_completed + 1,
			gs.turn_number, active_player_id + 1, " | ".join(sides)])


func _on_game_ended(winner_id: int, reason: String) -> void:
	_record_result(winner_id, reason)
	_game_running = false
	_start_next_game.call_deferred()


func _record_result(winner_id: int, reason: String) -> void:
	var gs: GameState = _current_turn_manager.game_state
	# Snapshot final state into combo stats
	for i in range(2):
		_current_bots[i].combo_stats["final_rank"] = gs.players[i].current_monster.get("rank", 0)
		_current_bots[i].combo_stats["final_zone"] = gs.players[i].monster_zone
		if _current_bots[i].has_method("kaiju_diverged_count"):
			_kaiju_counts_available = true
			_kaiju_diverged += _current_bots[i].call("kaiju_diverged_count")
	if _recorder:
		var replay := _recorder.finish(winner_id, reason, _games_completed % 2)
		DirAccess.make_dir_recursive_absolute(replay_dir)
		var path := replay_dir.path_join("sim_g%03d_seed%d.json" % [_games_completed + 1, base_seed + _games_completed])
		# Saved directly (not via ReplayRecorder.save) so the recent-replays
		# pruning never touches sim output.
		var err := ReplayData.save_to_file(replay, path)
		if err != OK:
			push_warning("[Sim] Failed to save replay %s (error %d)" % [path, err])
		_recorder = null
	var result := {
		"winner": winner_id,
		"reason": reason,
		"turns": gs.turn_number,
		"p1_zone": gs.players[0].monster_zone,
		"p2_zone": gs.players[1].monster_zone,
		"p1_combo_stats": _current_bots[0].combo_stats.duplicate(),
		"p2_combo_stats": _current_bots[1].combo_stats.duplicate(),
		"p1_combo_log": _current_bots[0].combo_log.duplicate(),
	}
	_results.append(result)
	print("[SimResult] game=%d winner=%d turns=%d p1z=%d p2z=%d reason=%s" % [_games_completed + 1, winner_id, gs.turn_number, gs.players[0].monster_zone, gs.players[1].monster_zone, reason])
	_games_completed += 1
	if _games_completed % 10 == 0 or _games_completed == num_games:
		print("[Sim] %d/%d games complete" % [_games_completed, num_games])


func _on_effect_resolving(_player_id: int, card: Dictionary) -> void:
	var id: String = CardUtils.base_id(card)
	_effect_counts[id] = _effect_counts.get(id, 0) + 1


func _on_passive_applied(player_id: int, card_id: String, kind: String) -> void:
	_passive_counts[card_id] = _passive_counts.get(card_id, 0) + 1
	_count_event("passive_kind:" + kind)
	if trace:
		_trace("passive:%s p%d %s" % [kind, player_id + 1, card_id])


func _count_event(event_name: String) -> void:
	_event_counts[event_name] = _event_counts.get(event_name, 0) + 1


func _seed_log_types() -> void:
	## Every `"type": "<name>"` token this tree's GameLog can build, at 0.
	var source := FileAccess.get_file_as_string(_GAME_LOG_PATH)
	var re := RegEx.create_from_string("\"type\": \"(\\w+)\"")
	for m in re.search_all(source):
		_event_counts.get_or_add("log:" + m.get_string(1), 0)


func _on_log_message(token: Dictionary) -> void:
	_count_event("log:" + str(token.get("type", "")))
	if trace:
		_trace("log:%s %s" % [token.get("type", ""), GameLog.render_plain(token)])


func _trace(text: String) -> void:
	var turn: int = _current_turn_manager.game_state.turn_number if _current_turn_manager else 0
	print("[SimTrace] game=%d t=%d %s" % [_games_completed + 1, turn, text])


func _trace_resolving(player_id: int, card: Dictionary) -> void:
	_trace("resolve p%d %s" % [player_id + 1, CardUtils.base_id(card)])


func _trace_piles() -> void:
	## Hand, discard pile (bottom first) and zone tops by base id, per player:
	## pile ORDER differences show up here before any result moves.
	for i in range(2):
		var p: PlayerState = _current_turn_manager.game_state.players[i]
		var zones: Array[String] = []
		for z in range(8):
			var top: Dictionary = p.get_zone_top_card(z)
			zones.append("-" if top.is_empty() else CardUtils.base_id(top))
		_trace("piles p%d hand=[%s] discard=[%s] zones=[%s]" % [i + 1,
				",".join(p.hand.map(CardUtils.base_id)),
				",".join(p.discard_pile.map(CardUtils.base_id)), ",".join(zones)])


## Card conservation, checked at each turn start (no effect holds a card
## mid-move then): the first census of a game is the baseline, and every
## later one must hold each card id the same number of times — a card is
## never lost (count drops), gained (an id that wasn't there) or duplicated
## (an id's count rises). Counts, not uniqueness: monster-deck cards keep
## their bare ids, so a mirror match legitimately holds two of one id.
## Prints one [SimInvariant] line per NEW break, so a lost card is reported
## once, not every turn. run_sim_diff.sh counts these lines like SCRIPT ERRORs.
func _check_card_conservation() -> void:
	var now := _take_card_census()
	if _card_census.is_empty():
		_card_census = now
		return
	var lost: Array[String] = []
	var gained: Array[String] = []
	var duplicated: Array[String] = []
	for id: String in now:
		var before: int = _card_census.get(id, 0)
		if now[id] > before:
			(gained if before == 0 else duplicated).append(id)
	for id: String in _card_census:
		if now.get(id, 0) < _card_census[id]:
			lost.append(id)
	_card_census = now
	if lost.is_empty() and gained.is_empty() and duplicated.is_empty():
		return
	print("[SimInvariant] game=%d t=%d card conservation: lost=[%s] gained=[%s] duplicated=[%s]" % [
			_games_completed + 1, _current_turn_manager.game_state.turn_number,
			",".join(lost), ",".join(gained), ",".join(duplicated)])


func _take_card_census() -> Dictionary[String, int]:
	## Card id -> number of areas holding it, over both players' monster
	## deck, current monster, monster stack, main deck, hand, discard pile,
	## zone stacks, strategy zones and the cards under them. Tokens and Rage
	## markers (RAGE-MARKER, e.g. under EBP04-089) are excluded: effects create
	## and remove them. burst_monster /
	## pre_burst_monster / last_invasion_card / cards_destroyed_this_turn are
	## references to cards already counted, not areas.
	var census: Dictionary[String, int] = {}
	for p: PlayerState in _current_turn_manager.game_state.players:
		var cards: Array = []
		cards.append_array(p.monster_deck)
		if not p.current_monster.is_empty():
			cards.append(p.current_monster)
		cards.append_array(p.monster_stack)
		cards.append_array(p.main_deck)
		cards.append_array(p.hand)
		cards.append_array(p.discard_pile)
		for stack: Array in p.zones:
			cards.append_array(stack)
		for strategy: Dictionary in p.strategy_zones:
			if not strategy.is_empty():
				cards.append(strategy)
		for stack: Array in p.strategy_zone_stacks:
			cards.append_array(stack)
		# Read by name: the base worktree of a sim diff runs this runner
		# against a PlayerState that may predate the field.
		var under_strategy: Dictionary = p.get("stacks_under_strategy") if "stacks_under_strategy" in p else {}
		for strategy_id: String in under_strategy:
			for stack: Array in under_strategy[strategy_id]:
				cards.append_array(stack)
		for card: Dictionary in cards:
			if PlayerState.is_token(card) or card.get("card_type") == CardEnums.CardType.RAGE:
				continue
			var id: String = card.get("id", "")
			census[id] = census.get(id, 0) + 1
	return census


func _print_summary() -> void:
	# [SimEvents], [SimPassives], [SimKaiju], then [SimEffects]: run_sim_diff.sh waits for
	# [SimEffects], so all are printed by then. It reads the event counts per
	# side and the ability + passive counts for the cards the diff touches.
	var event_parts: PackedStringArray = []
	var event_names: Array[String] = _event_counts.keys()
	event_names.sort()
	for event_name in event_names:
		event_parts.append("%s=%d" % [event_name, _event_counts[event_name]])
	print("[SimEvents] %s" % " ".join(event_parts))
	var passive_parts: PackedStringArray = []
	var passive_ids: Array[String] = _passive_counts.keys()
	passive_ids.sort()
	for id in passive_ids:
		passive_parts.append("%s=%d" % [id, _passive_counts[id]])
	print("[SimPassives] %s" % (" ".join(passive_parts) if _passive_counts_available else "unavailable"))
	var parts: PackedStringArray = []
	var ids: Array[String] = _effect_counts.keys()
	ids.sort()
	for id in ids:
		parts.append("%s=%d" % [id, _effect_counts[id]])
	print("[SimKaiju] %s" % ("diverged=%d" % _kaiju_diverged if _kaiju_counts_available else "unavailable"))
	print("[SimEffects] %s" % (" ".join(parts) if _effect_counts_available else "unavailable"))
	var p1_wins: int = 0
	var p2_wins: int = 0
	var draws: int = 0
	var total_turns: int = 0
	var p1_combo_detected: int = 0
	var p1_combo_full: int = 0
	var p1_combo_executed: int = 0
	var p2_combo_detected: int = 0
	var p2_combo_full: int = 0
	var p2_combo_executed: int = 0

	for r in _results:
		total_turns += r.turns
		if r.winner == 0:
			p1_wins += 1
		elif r.winner == 1:
			p2_wins += 1
		else:
			draws += 1
		if r.p1_combo_stats.get("detected", 0) > 0:
			p1_combo_detected += 1
		if r.p1_combo_stats.get("full", 0) > 0:
			p1_combo_full += 1
		if r.p1_combo_stats.get("executed", 0) > 0:
			p1_combo_executed += 1
		if r.p2_combo_stats.get("detected", 0) > 0:
			p2_combo_detected += 1
		if r.p2_combo_stats.get("full", 0) > 0:
			p2_combo_full += 1
		if r.p2_combo_stats.get("executed", 0) > 0:
			p2_combo_executed += 1

	var n: int = _results.size()
	var avg_turns: float = float(total_turns) / maxi(n, 1)

	print("")
	print("=== Bot Simulation Results (%d games) ===" % n)
	print("P1 (%s) wins: %d  |  P2 (%s) wins: %d  |  Draws: %d" % [
		BotConfig.Difficulty.keys()[p1_difficulty], p1_wins,
		BotConfig.Difficulty.keys()[p2_difficulty], p2_wins, draws])
	print("Avg turns: %.1f" % avg_turns)
	print("")
	print("P1 Combo Stats:")
	print("  Detected: %d/%d games  |  Full: %d/%d  |  Executed: %d/%d" % [
		p1_combo_detected, n, p1_combo_full, n, p1_combo_executed, n])
	print("P2 Combo Stats:")
	print("  Detected: %d/%d games  |  Full: %d/%d  |  Executed: %d/%d" % [
		p2_combo_detected, n, p2_combo_full, n, p2_combo_executed, n])
	print("")

	# Win reason breakdown
	var reasons: Dictionary = {}
	for r in _results:
		var key: String = "P%d: %s" % [r.winner + 1, r.reason] if r.winner >= 0 else "Draw: %s" % r.reason
		reasons[key] = reasons.get(key, 0) + 1
	print("Win reasons:")
	for key in reasons:
		print("  %s: %d" % [key, reasons[key]])

	# Per-game combo diagnostics
	print("")
	print("=== Per-Game Combo Log (P1) ===")
	for i in range(_results.size()):
		var r: Dictionary = _results[i]
		var winner_str: String = "P1 WIN" if r.winner == 0 else "P2 WIN"
		var cs: Dictionary = r.p1_combo_stats
		var log: Array = r.get("p1_combo_log", [])
		print("Game %d: %s (%s) | T%d z%d r%d | full=%d exec=%d viab=%d" % [
			i + 1, winner_str, r.reason,
			r.turns, r.p1_zone, cs.get("final_rank", 0),
			cs.get("full", 0), cs.get("executed", 0), cs.get("max_viability", 0)])
		for entry in log:
			print("  %s" % entry)
