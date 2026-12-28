extends Node

## Runs N-seat bot self-play at an All Together table and prints a per-game
## report (hunterdurbin/godzilla-sim-issue-tracker#218; hunterdurbin/godzilla-sim-issue-tracker#211 rows 5 and 21).
## The Head-to-head runner (bot_simulation_runner.gd) hands off here when it
## sees `--table=all-together`, so one command line serves both:
##   godot --headless --path . res://tests/sim/BotSimulationRunner.tscn -- \
##       --table=all-together --seats=4 --games=5 [--seed=S] \
##       [--decks=<spec>,<spec>,...] [--deck1=<spec> ... --deck4=<spec>] \
##       [--p1=HARD ... --p4=KAIJU] [--max-turns=100] [--game-timeout=120]
## A deck spec is a decklist name or @<path> (as bot_simulation_runner.gd);
## --decks cycles when shorter than the table, --deckN pins one seat.
## Output lines (tests/sim/README.md § All Together): [SimATGame] at each
## game's start, [SimATResult] at its end, [SimATSummary], [SimATDone].
## The bots are not N-aware yet: they call get_opponent(), which push_errors
## at this table, so ERROR / SCRIPT ERROR lines are expected;
## all_together_report.py (run_all_together_sim.sh) tallies them per game.
## A game that outlives --game-timeout seconds, or --max-turns turns, is
## ended and reported (win_type=hang / turn-limit) instead of stalling the run.

const TABLE_ALL_TOGETHER := "all-together"
const DEFAULT_DECKS: Array[String] = [
	"@tests/sim/decks/esd01_starter.deck",
	"@tests/sim/decks/esd02_starter.deck",
]
const WIN_INVASION := "invasion"
const WIN_COUNTER_POINT := "counter-point"
const WIN_TURN_LIMIT := "turn-limit"
const WIN_HANG := "hang"
const WIN_CARD := "card"
const WIN_ABANDONED := "abandoned"
const WIN_UNKNOWN := "unknown"
## Game-over reasons of the cards that make a player win or lose the game
## (EffectHandler.win_game / lose_game; EBP03-013, EBP04-089).
const CARD_WIN_REASONS: Array[String] = ["STR_LOG_REASON_NO_STRATEGIES", "STR_LOG_REASON_INHERITED_LIFE"]

var num_games: int = 5
var seat_count: int = 4
var base_seed: int = 0
var max_turns: int = 100
var game_timeout_s: float = 120.0
## The deck specs --decks named (cycled over the seats); empty = DEFAULT_DECKS.
var decks_list: Array[String] = []
## Per-seat overrides from --deckN= / --pN= (seat index, 0-based).
var deck_overrides: Dictionary[int, String] = {}
var difficulty_overrides: Dictionary[int, BotConfig.Difficulty] = {}
## The spec and .deck file each seat's deck resolved to (resolve_decks()).
var seat_specs: Array[String] = []
var seat_files: Array[String] = []
var arg_error: String = ""

var _games_completed: int = 0
var _results: Array[Dictionary] = []
var _tm: TurnManager
var _bots: Array[BotPlayer] = []
var _game_running: bool = false
var _game_started_ms: int = 0
var _game_first: int = 0


func _ready() -> void:
	Engine.max_fps = 0
	Engine.physics_ticks_per_second = 10000
	parse_args(OS.get_cmdline_user_args())
	if base_seed == 0:
		base_seed = randi()
	if not arg_error.is_empty():
		_fatal(arg_error)
		return
	var failure := resolve_decks()
	if not failure.is_empty():
		_fatal(failure)
		return
	print("=== All Together Bot Simulation (%d games, %d seats, seed=%d) ===" % [
			num_games, seat_count, base_seed])
	for i in range(seat_count):
		print("[SimDeck] p%d %s" % [i + 1, seat_files[i]])
	_start_next_game()


## Reads the runner's -- args. Unknown args warn; a bad value sets arg_error
## (reported as [SimFatal]).
func parse_args(args: PackedStringArray) -> void:
	for arg in args:
		var key: String = arg.get_slice("=", 0)
		var value: String = arg.substr(key.length() + 1)
		match key:
			"--table":
				if value != TABLE_ALL_TOGETHER:
					arg_error = "--table=%s: this runner plays only %s" % [value, TABLE_ALL_TOGETHER]
			"--seats": seat_count = int(value)
			"--games": num_games = int(value)
			"--seed": base_seed = int(value)
			"--max-turns": max_turns = int(value)
			"--game-timeout": game_timeout_s = float(value)
			"--decks":
				decks_list.clear()
				for spec in value.split(",", false):
					decks_list.append(spec.strip_edges())
			_:
				if not _parse_seat_arg(key, value):
					push_warning("AllTogetherSimRunner: unknown arg %s" % arg)
	if seat_count < 3 or seat_count > 4:
		arg_error = "--seats=%d: an All Together table seats 3 or 4" % seat_count


func _parse_seat_arg(key: String, value: String) -> bool:
	## --deckN=<spec> / --pN=<difficulty> for seat N (1-based).
	for prefix: String in ["--deck", "--p"]:
		if not key.begins_with(prefix) or not key.substr(prefix.length()).is_valid_int():
			continue
		var seat: int = int(key.substr(prefix.length())) - 1
		if seat < 0 or seat > 3:
			return false
		if prefix == "--deck":
			deck_overrides[seat] = value
		else:
			var idx: int = BotConfig.Difficulty.keys().find(value.to_upper())
			if idx < 0:
				push_warning("AllTogetherSimRunner: unknown difficulty %s" % value)
			else:
				difficulty_overrides[seat] = idx as BotConfig.Difficulty
		return true
	return false


## The deck spec of seat <seat> (0-based): its --deckN, else the --decks list
## cycled over the seats (DEFAULT_DECKS when none was given).
func spec_for_seat(seat: int) -> String:
	if deck_overrides.has(seat):
		return deck_overrides[seat]
	var pool: Array[String] = decks_list if not decks_list.is_empty() else DEFAULT_DECKS
	return pool[seat % pool.size()]


func difficulty_for_seat(seat: int) -> BotConfig.Difficulty:
	return difficulty_overrides.get(seat, BotConfig.Difficulty.HARD)


## The absolute .deck path a spec names, or "" when none ("@<path>" is a file
## (res://, absolute or project-relative); anything else a decklist name).
func deck_file(spec: String) -> String:
	if spec.is_empty():
		return ""
	var path: String
	if spec.begins_with("@"):
		path = spec.substr(1)
		if not path.begins_with("res://") and not path.is_absolute_path():
			path = "res://" + path
	else:
		path = DecklistManager._find_decklist_path(spec)
	if path.is_empty() or not FileAccess.file_exists(path):
		return ""
	return ProjectSettings.globalize_path(path)


## Resolves every seat's spec. Returns "" when all name a file, else why the
## first that does not.
func resolve_decks() -> String:
	seat_specs.clear()
	seat_files.clear()
	for i in range(seat_count):
		var spec := spec_for_seat(i)
		seat_specs.append(spec)
		seat_files.append(deck_file(spec))
		if seat_files[i].is_empty():
			return "deck%d \"%s\" names no .deck file (a decklist name, or @<path>)" % [i + 1, spec]
	return ""


## Ends the run before (or instead of) the next game: one [SimFatal] line,
## exit code 1.
func _fatal(reason: String) -> void:
	print("[SimFatal] %s" % reason)
	_game_running = false
	get_tree().quit(1)


## The win type the engine's game-over reason key stands for. Victory
## through countering (STR_LOG_REASON_COUNTER_VICTORY) never happens at an
## All Together table (hunterdurbin/godzilla-sim-issue-tracker#211 row 10),
## so it maps to no win type there. A game that ended with no winner
## (TurnManager.NO_WINNER) was abandoned: an All Together concession
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 18).
static func win_type_for(winner_id: int, reason: String) -> String:
	if winner_id == TurnManager.NO_WINNER:
		return WIN_ABANDONED
	if winner_id < 0:
		return WIN_UNKNOWN
	if reason == "STR_LOG_REASON_INVASION_VICTORY":
		return WIN_INVASION
	if reason == CounterResolver.REASON_COUNTER_POINT_VICTORY:
		return WIN_COUNTER_POINT
	if reason in CARD_WIN_REASONS:
		return WIN_CARD
	return WIN_UNKNOWN


func _build_config() -> SessionConfig:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = seat_count
	cfg.decks = []
	cfg.player_names = []
	cfg.deck_names = []
	for i in range(seat_count):
		var text := FileAccess.get_file_as_string(seat_files[i])
		@warning_ignore("static_called_on_instance")
		var data: Dictionary = DecklistManager.parse_decklist_text(text)
		# DecklistManager seats two players: slot 0 is only the builder here,
		# the seat's deck goes into the config.
		var deck_name: String = seat_files[i].get_file().get_basename()
		DecklistManager.set_player_deck_from_entries(0, deck_name, data["monster"], data["main"])
		cfg.decks.append({
			"monster_deck": DecklistManager.get_player_monster_deck(0).duplicate(true),
			"main_deck": DecklistManager.build_main_deck_for_player(0),
		})
		cfg.player_names.append("Seat %d" % (i + 1))
		cfg.deck_names.append(deck_name)
	return cfg


func _start_next_game() -> void:
	if _tm:
		_tm.teardown()
		_tm = null
	_bots = []
	if _games_completed >= num_games:
		_print_summary()
		print("[SimATDone]")
		get_tree().quit()
		return

	seed(base_seed + _games_completed)
	_tm = TurnManager.new()
	_tm.setup(CardData, _build_config())

	var pin: SignalPlayerInput = _tm.player_input
	pin.confirmation_requested.connect(_on_sim_confirmation)
	for i in range(seat_count):
		var bot := BotPlayer.new()
		bot.config = BotConfig.from_difficulty(difficulty_for_seat(i))
		bot.config.action_delay = 0.0
		bot.bot_player_id = i
		bot.game_state = _tm.game_state
		bot.rules_engine = _tm.rules_engine
		bot.turn_manager = _tm
		bot.action_handler = _tm.action_handler
		bot.effect_handler = _tm.action_handler.effect_handler
		bot.scene_tree = get_tree()
		bot.player_input = pin
		_bots.append(bot)
		_tm.awaiting_player_action.connect(bot._on_awaiting_action)
		pin.monster_rankup_requested.connect(bot._on_monster_rankup_requested)
		pin.choice_requested.connect(bot._on_choice_requested)
		pin.hand_discard_requested.connect(bot._on_hand_discard_requested)
		pin.deck_search_requested.connect(bot._on_deck_search_requested)
		pin.deck_arrange_requested.connect(bot._on_deck_arrange_requested)
		pin.card_select_requested.connect(bot._on_card_select_requested)
		pin.hand_card_selection_requested.connect(bot._on_hand_card_selection_requested)
		pin.zone_target_requested.connect(bot._on_zone_target_requested)
		pin.strategy_target_requested.connect(bot._on_strategy_target_requested)
		pin.opponent_choice_requested.connect(bot._on_opponent_choice_requested)
		pin.cards_revealed_requested.connect(bot._on_cards_revealed_requested)
	for bot in _bots:
		bot.adapt_config_to_table()
		bot.analyze_deck()

	_tm.game_ended.connect(_on_game_ended)
	_tm.turn_started.connect(_on_turn_started)

	_game_first = _tm.first_player_id
	print("[SimATGame] game=%d seed=%d seats=%d first=p%d" % [
			_games_completed + 1, base_seed + _games_completed, seat_count, _game_first + 1])
	_game_running = true
	_game_started_ms = Time.get_ticks_msec()
	_tm.start_game(_game_first)


func _process(_delta: float) -> void:
	# The wall-clock guard: a game whose bots never answer (an await nobody
	# resolves) emits no more turns, so only a timer can end it.
	if _game_running and Time.get_ticks_msec() - _game_started_ms > int(game_timeout_s * 1000.0):
		print("[Sim] Game %d exceeded %ss wall clock: hang" % [_games_completed + 1, game_timeout_s])
		_end_unfinished(WIN_HANG, "wall-clock-timeout")


## Runs on a base tree too (as the Head-to-head runner): before
## hunterdurbin/godzilla-sim-issue-tracker#336 the signal had no seat
## (`seat_or_prompt` was the prompt) and the answer took none.
func _on_sim_confirmation(seat_or_prompt: Variant, _prompt_or_setting: String, _setting: Variant = null) -> void:
	if _tm and _tm.player_input:
		var pin: PlayerInput = _tm.player_input
		if pin.get_method_argument_count(&"resolve_confirmation") == 0:
			pin.call(&"resolve_confirmation")
		else:
			pin.call(&"resolve_confirmation", int(seat_or_prompt))


func _on_turn_started(_player_id: int) -> void:
	if _game_running and _tm.game_state.turn_number > max_turns:
		print("[Sim] Game %d exceeded %d turns" % [_games_completed + 1, max_turns])
		_end_unfinished(WIN_TURN_LIMIT, "turn-limit-exceeded")


## Ends a game nobody won (turn limit, hang): is_game_over stops the engine,
## the result is recorded and the next game starts.
func _end_unfinished(win_type: String, reason: String) -> void:
	_record_result(-1, reason, win_type)
	_tm.is_game_over = true
	_game_running = false
	_start_next_game.call_deferred()


func _on_game_ended(winner_id: int, reason: String) -> void:
	_record_result(winner_id, reason, win_type_for(winner_id, reason))
	_game_running = false
	_start_next_game.call_deferred()


func _record_result(winner_id: int, reason: String, win_type: String) -> void:
	var gs: GameState = _tm.game_state
	var zones: Array[String] = []
	for p: PlayerState in gs.players:
		zones.append(str(p.monster_zone))
	_results.append({"winner": winner_id, "win_type": win_type, "turns": gs.turn_number})
	print("[SimATResult] game=%d winner=%s win_type=%s turns=%d first=p%d zones=%s reason=%s" % [
			_games_completed + 1, "p%d" % (winner_id + 1) if winner_id >= 0 else "none",
			win_type, gs.turn_number, _game_first + 1, ",".join(zones), reason])
	_games_completed += 1


func _print_summary() -> void:
	var wins: Array[int] = []
	wins.resize(seat_count)
	wins.fill(0)
	var types: Dictionary[String, int] = {}
	var total_turns: int = 0
	for r in _results:
		total_turns += r["turns"]
		if r["winner"] >= 0:
			wins[r["winner"]] += 1
		types[r["win_type"]] = types.get(r["win_type"], 0) + 1
	var win_parts: PackedStringArray = []
	for i in range(seat_count):
		win_parts.append("p%d=%d" % [i + 1, wins[i]])
	var type_parts: PackedStringArray = []
	var type_names: Array[String] = types.keys()
	type_names.sort()
	for t in type_names:
		type_parts.append("%s=%d" % [t, types[t]])
	print("[SimATSummary] games=%d seats=%d wins: %s | win types: %s | avg turns: %.1f" % [
			_results.size(), seat_count, " ".join(win_parts),
			" ".join(type_parts) if not type_parts.is_empty() else "none",
			float(total_turns) / maxi(_results.size(), 1)])
