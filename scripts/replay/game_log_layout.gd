class_name GameLogLayout
extends RefCounted

## Where each game-log entry sits: its depth, its kind, its `⤷ from` caption
## and whether it is shown yet. One per log being displayed; entries are
## added in order (the log is append-only, hunterdurbin/godzilla-sim-issue-tracker#123
## row 3) and `add` returns the rows that become visible. Shared by
## GameLogView and GameLog.render_plain_lines, so the board, the replay
## viewer, the export and the bug report lay the log out the same way.
##
## - Depth follows `cause` up the chain (ADR 0007): an entry sits one level
##   below its cause's entry. No `cause`, a cause never seen, a chat line or
##   a turn / phase entry sits at depth 0 (hunterdurbin/godzilla-sim-issue-tracker#123 rows 7, 9).
## - Indentation stops at MAX_INDENT; deeper rows keep their real depth for
##   the depth badge (hunterdurbin/godzilla-sim-issue-tracker#123 row 11).
## - A phase divider is held back until its phase has an entry (hunterdurbin/godzilla-sim-issue-tracker#123 row 13);
##   a phase with none never shows.

const MAX_INDENT := 4
## Entry types that never nest and never reveal a held-back phase divider.
const TURN_LEVEL_TYPES: Array[String] = ["turn_start", "phase_start", "turn_end"]


## One shown row.
class Row:
	extends RefCounted
	## The log entry: a GameLog token Dictionary or a legacy String.
	var entry: Variant
	## Levels below depth 0 (the whole cause chain).
	var depth: int = 0
	## Levels drawn: depth capped at MAX_INDENT.
	var indent: int = 0
	## The entry that made this automatic ability trigger ({} for none).
	var from_entry: Dictionary = {}

	func shows_depth_badge() -> bool:
		return depth > MAX_INDENT


## eid → depth of every entry seen.
var _depth_by_eid: Dictionary[int, int] = {}
## eid → the entry, for `⤷ from` captions.
var _entry_by_eid: Dictionary[int, Dictionary] = {}
## A phase_start row waiting for its phase's first entry.
var _held_phase: Row = null


## Adds the next entry; returns the rows that become visible, in order (a
## held-back phase divider first, then this entry's row when shown).
func add(entry: Variant) -> Array[Row]:
	var row := Row.new()
	row.entry = entry
	var shown: Array[Row] = []
	if typeof(entry) != TYPE_DICTIONARY:
		shown.append(row)
		return shown
	var token: Dictionary = entry
	var type := str(token.get("type", ""))
	if type not in TURN_LEVEL_TYPES and type != "chat" and token.has(CauseScope.KEY_CAUSE):
		var cause := int(token[CauseScope.KEY_CAUSE])
		if _depth_by_eid.has(cause):
			row.depth = _depth_by_eid[cause] + 1
	row.indent = mini(row.depth, MAX_INDENT)
	if token.has(CauseScope.KEY_FROM):
		row.from_entry = _entry_by_eid.get(int(token[CauseScope.KEY_FROM]), {})
	if token.has(CauseScope.KEY_EID):
		var eid := int(token[CauseScope.KEY_EID])
		_depth_by_eid[eid] = row.depth
		_entry_by_eid[eid] = token
	if type == "phase_start":
		_held_phase = row
		return shown
	if type == "turn_start" or type == "turn_end":
		_held_phase = null
	elif type != "chat" and _held_phase != null:
		shown.append(_held_phase)
		_held_phase = null
	shown.append(row)
	return shown
