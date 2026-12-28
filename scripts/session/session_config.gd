class_name SessionConfig
extends RefCounted

## Per-match configuration injected into TurnManager.setup() so the logic
## layer never reads the NetworkManager/GameSettings/DecklistManager
## singletons directly. Local host/solo sessions build it from those
## singletons via from_singletons(); a dedicated server builds it from room
## seat data instead.

## Active format string (e.g. "" or a named mode); drives per-format card
## printing in TurnManager.setup().
var format: String = ""

## The table the match seats (GLOSSARY: Table), a separate axis from the
## format (hunterdurbin/godzilla-sim-issue-tracker#211 row 2). Head-to-head
## seats 2; All Together 3 or more (seat_count).
var table: GameState.Table = GameState.Table.HEAD_TO_HEAD

## Seats at the table, in the order added
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 26). The per-seat arrays
## below may be shorter: a missing entry means the default (fallback deck,
## "Player N").
var seat_count: int = 2

## Per-player deck payloads. Entry i is {} to use the card-data fallback
## deck, otherwise {"monster_deck": Array, "main_deck": Array}.
var decks: Array = [{}, {}]

## Initial player names (overridden per-seat by callers that know better).
var player_names: Array = ["Player 1", "Player 2"]

## The local player's display name (GameSettings.player_name on a normal
## host; unused on a dedicated server where both names come from seats).
var local_player_name: String = ""

## Stats metadata broadcast to clients for disconnect reporting.
var deck_names: Array = ["", ""]
var decklists: Array = [null, null]

## A tutorial lesson (NetworkManager.Mode.LESSON): offline, one human seat
## and one scripted seat (hunterdurbin/godzilla-sim-issue-tracker#152 rows 4,
## 14; ADR 0009).
var is_lesson: bool = false

## Per seat: the BotConfig.Difficulty of the bot playing it (a local All
## Together table, LocalTableSetup), or LocalTableSetup.NO_BOT. A seat past
## the end, or NO_BOT at a seat a bot plays (Solo v Bot's), takes the
## session's bot config (NetworkManager.bot_config).
var bot_difficulties: Array[int] = []

## Seats the lesson script plays: no bot, hand face down, prompts never shown
## on the board (an automated seat, GameSession.is_automated_seat). Empty
## outside a lesson.
var scripted_seats: Array[int] = []


## Capture the current singleton state (deck selection, mode, names) into a
## config. Behavior-identical to what TurnManager.setup() used to read.
static func from_singletons() -> SessionConfig:
	var cfg := SessionConfig.new()
	# Public/online MP syncs the chosen format into NetworkManager.format;
	# solo-bot games leave it empty and use the player's saved default format.
	if NetworkManager.mode == NetworkManager.Mode.SOLO_BOT:
		cfg.format = GameSettings.default_format
	else:
		cfg.format = NetworkManager.format
	cfg.local_player_name = GameSettings.player_name
	if NetworkManager.mode == NetworkManager.Mode.LESSON:
		cfg.is_lesson = true
		cfg.scripted_seats = [1 - NetworkManager.LESSON_HUMAN_SEAT] as Array[int]
	# A local All Together table (the setup screen's; Solo v Bot mode only,
	# so a stale one never seats an online or hotseat game).
	var local_table: LocalTableSetup = NetworkManager.local_table \
			if NetworkManager.mode == NetworkManager.Mode.SOLO_BOT else null
	if local_table != null:
		cfg.table = GameState.Table.ALL_TOGETHER
		cfg.format = local_table.format
		cfg.seat_count = local_table.seat_count()
		cfg.bot_difficulties = local_table.difficulties.duplicate()
		for per_seat: Array in [cfg.decks, cfg.deck_names, cfg.decklists]:
			per_seat.resize(cfg.seat_count)
		cfg.decks.fill({})
		cfg.deck_names.fill("")
		cfg.player_names.clear()
		for i in range(cfg.seat_count):
			cfg.player_names.append("Player %d" % (i + 1))
	for i in range(cfg.seat_count):
		if DecklistManager.has_player_deck(i):
			cfg.decks[i] = {
				"monster_deck": DecklistManager.get_player_monster_deck(i).duplicate(true),
				"main_deck": DecklistManager.build_main_deck_for_player(i),
			}
		cfg.deck_names[i] = DecklistManager.get_player_deck_name(i)
		var deck_data = DecklistManager._player_decks[i]
		if deck_data != null:
			cfg.decklists[i] = {
				"main_entries": deck_data["main_entries"],
				"monster_deck": deck_data["monster_deck"],
			}
	return cfg
