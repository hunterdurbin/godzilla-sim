class_name LocalTableSetup
extends RefCounted

## A local All Together table as the setup screen leaves it
## (hunterdurbin/godzilla-sim-issue-tracker#234;
## hunterdurbin/godzilla-sim-issue-tracker#211 rows 5, 20, 26): one human
## and two or three bots, seated in the order added (the human first), each
## bot with its own difficulty, and the match's format. The decks are
## DecklistManager's per-seat selections, as the main menu leaves
## Head-to-head's.
##
## The setup screen parks it on `NetworkManager.local_table`;
## SessionConfig.from_singletons reads it for every match of the session (a
## rematch's too) and the main menu clears it. A test builds one directly.

## Fewest and most seats the product seats at the table
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 4).
const MIN_SEATS := 3
const MAX_SEATS := 4
## The human's seat: the first added.
const HUMAN_SEAT := 0
## The difficulty entry of a seat no bot plays.
const NO_BOT := -1

## The format the table plays (a FormatValidator id; "" = no restriction).
var format: String = ""
## Per seat, in seat order: the bot's BotConfig.Difficulty, NO_BOT for the
## human's seat.
var difficulties: Array[int] = [NO_BOT]


func seat_count() -> int:
	return difficulties.size()


## Seat a bot of `difficulty` after the last seat. False at a full table.
func add_bot(difficulty: BotConfig.Difficulty) -> bool:
	if seat_count() >= MAX_SEATS:
		return false
	difficulties.append(BotConfig.difficulty_at_table(difficulty, true))
	return true


## Unseat the bot at `seat`: the seats after it move up one. False for the
## human's seat or a seat out of range.
func remove_bot(seat: int) -> bool:
	if not is_bot(seat):
		return false
	difficulties.remove_at(seat)
	return true


## Set the bot at `seat` to `difficulty`. False for the human's seat.
func set_difficulty(seat: int, difficulty: BotConfig.Difficulty) -> bool:
	if not is_bot(seat):
		return false
	difficulties[seat] = BotConfig.difficulty_at_table(difficulty, true)
	return true


func is_bot(seat: int) -> bool:
	return seat >= 0 and seat < seat_count() and difficulties[seat] != NO_BOT


## Enough seats to start (MIN_SEATS..MAX_SEATS).
func is_full_enough() -> bool:
	return seat_count() >= MIN_SEATS and seat_count() <= MAX_SEATS


## Seats the table `data` (a save) was taken at for the load that follows:
## NetworkManager.local_table (SessionConfig.from_singletons reads it for the
## load and every rematch; local only, so a Solo v Bot game). A Head-to-head
## save seats none, clears a stale one and leaves the mode as it is, which the
## caller has set. A Solo v Bot game gets the save's bot
## (BotMatchSetup.apply_save). Shared by
## Extras' Load Game, Play From Here and the F4 board editor's Load / Turn…
## (hunterdurbin/godzilla-sim-issue-tracker#340).
static func apply_save(data: Dictionary) -> void:
	NetworkManager.local_table = GameSerializer.local_table_from_save(data)
	if NetworkManager.local_table != null:
		NetworkManager.mode = NetworkManager.Mode.SOLO_BOT
	if NetworkManager.mode == NetworkManager.Mode.SOLO_BOT:
		BotMatchSetup.apply_save(data)
	_restore_deck_picks(data)


## Each seat's saved deck pick back into DecklistManager's selections, where a
## rematch reads them (hunterdurbin/godzilla-sim-issue-tracker#342). A save with
## none (Head-to-head, or written before them) leaves the selections alone; a
## seat with no usable pick has none selected.
static func _restore_deck_picks(data: Dictionary) -> void:
	var picks := GameSerializer.deck_picks_from_save(data)
	if picks.is_empty():
		return
	DecklistManager.clear_selections()
	for seat in range(mini(picks.size(), DecklistManager.SEATS)):
		var pick := picks[seat]
		if not pick.is_empty():
			DecklistManager.set_player_deck_from_entries(seat, pick["deck_name"],
					pick["monster_entries"], pick["main_entries"])
