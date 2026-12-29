class_name SavedMatchKind
extends RefCounted
## What a SavedMatchList lists: its titles, which entries it shows and what a
## row says. Entries are the metadata dictionaries `ReplayData.list_replays`
## and `GameSerializer.list_saves` return, newest first; the order is theirs.
## Needs no scene, so filters and row text are tested here
## (tests/unit/menus/test_saved_match_kind.gd).


## The files behind a list the player manages: open folder, favorite, label,
## delete. A kind without one offers its entries only for choosing.
class Store:
	extends RefCounted

	var read: Callable  ## () -> Array[Dictionary]: every entry, read again
	var folder: Callable  ## () -> String: the folder Open Folder shows
	var toggle_favorite: Callable  ## (path)
	var set_label: Callable  ## (path, label)
	var delete: Callable  ## (path)
	var delete_all_recent: Callable  ## (): every entry that is no favorite
	var confirm_delete_key: String
	var confirm_delete_all_key: String


var title_key: String
var subtitle_key: String = ""  ## Under the title; "" shows none.
var empty_key: String  ## The message in place of a list with no entries.
var store: Store = null

## (entry) -> String: the row's own line, between the label and the version.
var _line: Callable
## (entry) -> bool: an entry that never gets a row; the count still has it.
var _left_out: Callable = _never
## (entry) -> bool: an entry whose row can be chosen; a row that can't is
## listed disabled.
var _choosable: Callable = _always
## (entry) -> String: the key of a line that tells the player why the entry's
## row can't be chosen; "" when there is nothing to say.
var _explain: Callable = _nothing


static func replays() -> SavedMatchKind:
	var kind := SavedMatchKind.new()
	kind.title_key = "STR_EXTRAS_SELECT_REPLAY"
	kind.empty_key = "STR_EXTRAS_NO_REPLAYS"
	kind._line = _replay_line
	kind.store = Store.new()
	kind.store.read = ReplayData.list_replays
	kind.store.folder = ReplayData.get_replay_base_dir
	kind.store.toggle_favorite = ReplayData.toggle_favorite
	kind.store.set_label = ReplayData.update_label
	kind.store.delete = ReplayData.delete_replay
	kind.store.delete_all_recent = ReplayData.delete_all_recent
	kind.store.confirm_delete_key = "STR_EXTRAS_CONFIRM_DELETE_REPLAY"
	kind.store.confirm_delete_all_key = "STR_EXTRAS_CONFIRM_DELETE_ALL_REPLAYS"
	return kind


static func saves() -> SavedMatchKind:
	var kind := SavedMatchKind.new()
	kind.title_key = "STR_EXTRAS_LOAD_GAME"
	kind.empty_key = "STR_EXTRAS_NO_SAVES"
	kind._line = _save_line
	kind._choosable = AllTogetherSetup.can_open
	kind._explain = AllTogetherSetup.why_not_open
	kind.store = Store.new()
	kind.store.read = GameSerializer.list_saves
	kind.store.folder = GameSerializer.get_save_base_dir
	kind.store.toggle_favorite = GameSerializer.toggle_save_favorite
	kind.store.set_label = GameSerializer.update_save_label
	kind.store.delete = GameSerializer.delete_save
	kind.store.delete_all_recent = GameSerializer.delete_all_recent_saves
	kind.store.confirm_delete_key = "STR_EXTRAS_CONFIRM_DELETE_SAVE"
	kind.store.confirm_delete_all_key = "STR_EXTRAS_CONFIRM_DELETE_ALL_SAVES"
	return kind


## The saves offered for hosting an online game: chosen from, not managed.
static func saves_to_host() -> SavedMatchKind:
	var kind := SavedMatchKind.new()
	kind.title_key = "STR_EXTRAS_LOAD_GAME_ONLINE"
	kind.subtitle_key = "STR_EXTRAS_SELECT_SAVE_HOST"
	kind.empty_key = "STR_EXTRAS_NO_SAVES"
	kind._line = _save_line
	# Online All Together is hunterdurbin/godzilla-sim-issue-tracker#236:
	# an All Together save is loaded locally only.
	kind._left_out = GameSerializer.is_all_together_save
	return kind


## The entries that get a row under the two filters, in their given order.
func shown(entries: Array[Dictionary], favorites_only: bool,
		current_version_only: bool) -> Array[Dictionary]:
	var current := _current_version()
	return entries.filter(func(entry: Dictionary) -> bool:
		if favorites_only and not entry.get("is_favorite", false):
			return false
		if current_version_only and entry.get("game_version", "") != current:
			return false
		return not _left_out.call(entry))


## Whether `entry`'s row can be chosen (SavedMatchList disables it if not).
func can_choose(entry: Dictionary) -> bool:
	return _choosable.call(entry)


## The key of the line under the titles for `shown_entries`: why some of them
## can't be chosen. "" shows none.
func notice_key(shown_entries: Array[Dictionary]) -> String:
	for entry in shown_entries:
		var key: String = _explain.call(entry)
		if not key.is_empty():
			return key
	return ""


## "2 shown / 3 total (1 favorited)": the total and the favorites count every
## entry, whatever the filters or the kind leave out.
func count_text(entries: Array[Dictionary], shown_count: int) -> String:
	var favorites := entries.filter(func(entry: Dictionary) -> bool:
		return entry.get("is_favorite", false))
	return tr("STR_EXTRAS_LIST_COUNT_FMT") % [shown_count, entries.size(), favorites.size()]


## A row's text: its label, its line and, for another game version, that
## version; below it every seat's deck, when any seat names one.
func row_text(entry: Dictionary) -> String:
	var text: String = _line.call(entry)
	var label: String = entry.get("label", "")
	if not label.is_empty():
		text = "[%s] %s" % [label, text]
	var version: String = entry.get("game_version", "")
	if not version.is_empty() and version != _current_version():
		text += "  (v%s)" % version
	var decks := GameSerializer.seats_line(entry.get("deck_names", ["", ""]))
	return text if decks.is_empty() else text + "\n" + decks


static func _never(_entry: Dictionary) -> bool:
	return false


static func _always(_entry: Dictionary) -> bool:
	return true


static func _nothing(_entry: Dictionary) -> String:
	return ""


static func _replay_line(entry: Dictionary) -> String:
	var names: Array = entry.get("player_names", ["?", "?"])
	var winner: int = entry.get("winner_id", -1)
	var values: Array = [entry.get("timestamp", ""), names[0], _others(names), entry.get("turns", 0)]
	# A replay with no winner (-1) reads as abandoned
	# (hunterdurbin/godzilla-sim-issue-tracker#346).
	if winner < 0:
		return TranslationServer.translate("STR_EXTRAS_REPLAY_LINE_ABANDONED_FMT") % values
	values.append(str(names[winner]) if winner < names.size() else "?")
	return TranslationServer.translate("STR_EXTRAS_REPLAY_LINE_FMT") % values


static func _save_line(entry: Dictionary) -> String:
	var names: Array = entry.get("player_names", ["?", "?"])
	return TranslationServer.translate("STR_EXTRAS_SAVE_LINE_FMT") % [entry.get("timestamp", ""),
		names[0], _others(names), entry.get("turn_number", 0), entry.get("mode", "")]


## Every seat after the first: an All Together table has two or three
## (hunterdurbin/godzilla-sim-issue-tracker#344).
static func _others(names: Array) -> String:
	return " vs ".join(PackedStringArray(names.slice(1)))


static func _current_version() -> String:
	return GameSerializer._get_game_version()
