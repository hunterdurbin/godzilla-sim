class_name BotMatchSetup
extends RefCounted

## The bot a match opens with, on every way into one: apply_saved_settings (a
## new match) and apply_save (a loaded one) put it on NetworkManager
## (hunterdurbin/godzilla-sim-issue-tracker#452).
##
## An instance is what a bot game needs before its match is built (ADR 0014,
## hunterdurbin/godzilla-sim-issue-tracker#275): the RNG seed and, on a
## rematch, each bot seat's random deck. MatchHost owns one and calls
## seed_match() then (on a rematch) repick_decks() before it reads the
## SessionConfig and builds the match, in that order: a set seed then draws
## the same decks and the same match.
##
## The seed lives on `NetworkManager.bot_seed` (the replay recorder and the
## bug report read it there); the deck pick on DecklistManager's per-seat
## selection, as the menus leave them.

## Picks a deck name from the player's random-deck pool, "" for none.
## Signature: () -> String.
var _pick_deck: Callable
## Selects deck `name` for `seat` (DecklistManager's selection).
## Signature: (seat: int, name: String) -> bool.
var _select_deck: Callable
## The first match's bot seed was set (by the player or a save), not drawn:
## every rematch keeps it; a drawn one is drawn afresh.
var _seed_was_explicit: bool = false
## The instance whose match the global RNG is seeded for (its instance id), 0
## for none: Godot's own random seed, or a runner's (a scenario, a pilot).
static var _seeder_id: int = 0


## `pick_deck` / `select_deck` default to GameSettings' weighted pool and
## DecklistManager's selection; a test passes its own.
func _init(pick_deck: Callable = Callable(), select_deck: Callable = Callable()) -> void:
	_pick_deck = pick_deck if pick_deck.is_valid() else GameSettings.pick_weighted_random_deck
	_select_deck = select_deck if select_deck.is_valid() else DecklistManager.select_deck_for_player


## The player's saved bot settings (the menu's gear: difficulty, action speed,
## playstyle, seed) onto the session's bot (NetworkManager.bot_config and
## bot_seed), before a new bot game's board opens: Solo v Bot, a lobby's bot
## game (NetworkManager.enter_lobby_bot_game) and a local All Together table
## (whose seats keep their own difficulty but take the speed and playstyle from
## here: GameSession.setup_bots).
static func apply_saved_settings() -> void:
	_apply_difficulty(GameSettings.bot_difficulty)
	var seed_text := GameSettings.bot_seed_text.strip_edges()
	NetworkManager.bot_seed = seed_text.to_int() if seed_text.is_valid_int() else -1


## The session's bot at `difficulty`, with the player's action speed (automatic
## = the difficulty's own) and playstyle. The seed stays as it is.
static func _apply_difficulty(difficulty: BotConfig.Difficulty) -> void:
	NetworkManager.set_bot_difficulty(difficulty)
	if GameSettings.bot_speed_value > 0:
		NetworkManager.bot_config.action_delay = GameSettings.bot_speed_value * 0.1
	NetworkManager.bot_config.forced_playstyle = GameSettings.bot_playstyle_value - 1


## The bot of the saved match `data` goes on as it played: at the save's
## difficulty and playstyle (a save written before it named one: the player's),
## at the player's action speed. A difficulty that isn't one of
## BotConfig.Difficulty's plays NORMAL, with a warning. For a save that loads as
## a bot game (LocalTableSetup.apply_save).
static func apply_save(data: Dictionary) -> void:
	var saved_name := str(data.get("bot_difficulty", ""))
	var difficulty := BotConfig.Difficulty.NORMAL
	if BotConfig.Difficulty.has(saved_name):
		difficulty = BotConfig.Difficulty[saved_name]
	else:
		push_warning("[BotMatchSetup] The save's bot difficulty \"%s\" is unknown: the bot plays NORMAL." % saved_name)
	_apply_difficulty(difficulty)
	var playstyle: Variant = data.get("bot_playstyle")
	# JSON reads a number back as a float; -1 is automatic.
	if (playstyle is int or playstyle is float) \
			and int(playstyle) >= -1 and int(playstyle) < BotPlayer.Playstyle.size():
		NetworkManager.bot_config.forced_playstyle = int(playstyle)


## Seed the RNG for the match about to be built at `table`. A save's seed
## (`saved_seed` > 0) is reused; at a bot table it is the bot's seed. A bot
## table seeds from NetworkManager.bot_seed, drawn (randi) when unset. A seed
## the player or a save set is kept for every rematch; a drawn one is drawn
## afresh. Returns the bot seed for the caller to announce, or -1 at a table
## with no bot. A match with no seed of its own never goes on from a seeded
## match's sequence (_let_go_of_seed); any other seed set before it stays.
func seed_match(table: TableView, saved_seed: int, rematch: bool) -> int:
	if saved_seed > 0:
		NetworkManager.bot_seed = saved_seed
	if not table.has_kind(TableView.SeatKind.BOT):
		if saved_seed > 0:
			_seed_rng(saved_seed)
		else:
			_let_go_of_seed()
		return -1
	if not rematch or saved_seed > 0:
		_seed_was_explicit = NetworkManager.bot_seed >= 0
	elif not _seed_was_explicit:
		NetworkManager.bot_seed = -1
	var bot_seed := NetworkManager.bot_seed
	if bot_seed < 0:
		bot_seed = randi()
	NetworkManager.bot_seed = bot_seed
	_seed_rng(bot_seed)
	return bot_seed


## The match's board is gone (GameSession): what comes next, a room code or
## another match, draws from a new random sequence. Nothing when the RNG is not
## seeded for this match: a board that opened since keeps its own seed.
func release_rng() -> void:
	if _seeder_id == get_instance_id():
		_let_go_of_seed()


func _seed_rng(value: int) -> void:
	seed(value)
	_seeder_id = get_instance_id()


static func _let_go_of_seed() -> void:
	if _seeder_id != 0:
		_seeder_id = 0
		randomize()


## A bot game's rematch: each BOT seat of `table` gets a deck drawn again
## from the player's random-deck pool, when it is on and set to re-pick on
## rematch (call after seed_match, so a set seed draws the same decks). An
## empty pick keeps the seat's deck. Head-to-head only: an All Together
## table's bots keep the decks picked for them seat by seat
## (hunterdurbin/godzilla-sim-issue-tracker#234; its setup never draws from
## the pool).
func repick_decks(table: TableView) -> void:
	if not GameSettings.bot_random_deck_enabled or not GameSettings.bot_random_deck_on_rematch:
		return
	if not table.is_head_to_head():
		return
	for seat in range(table.seat_count()):
		if table.kind(seat) != TableView.SeatKind.BOT:
			continue
		var picked: String = _pick_deck.call()
		if not picked.is_empty():
			_select_deck.call(seat, picked)
