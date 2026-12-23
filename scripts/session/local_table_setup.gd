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
	difficulties.append(bot_difficulty_for_table(difficulty))
	return true


## Unseat the bot at `seat`: the seats after it move up one. False for the
## human's seat or a seat out of range.
func remove_bot(seat: int) -> bool:
	if seat == HUMAN_SEAT or seat < 0 or seat >= seat_count():
		return false
	difficulties.remove_at(seat)
	return true


## Set the bot at `seat` to `difficulty`. False for the human's seat.
func set_difficulty(seat: int, difficulty: BotConfig.Difficulty) -> bool:
	if seat == HUMAN_SEAT or seat < 0 or seat >= seat_count():
		return false
	difficulties[seat] = bot_difficulty_for_table(difficulty)
	return true


func is_bot(seat: int) -> bool:
	return seat >= 0 and seat < seat_count() and difficulties[seat] != NO_BOT


## Enough seats to start (MIN_SEATS..MAX_SEATS).
func is_full_enough() -> bool:
	return seat_count() >= MIN_SEATS and seat_count() <= MAX_SEATS


## KAIJU plays Head-to-head only: it seats as HARD here
## (hunterdurbin/godzilla-sim-issue-tracker#211 row 20), as BotPlayer.adapt_config_to_table would swap it in at the table anyway.
static func bot_difficulty_for_table(difficulty: BotConfig.Difficulty) -> int:
	if difficulty == BotConfig.Difficulty.KAIJU:
		return BotConfig.Difficulty.HARD
	return difficulty
