extends RefCounted

## A match's game log written to a file, one JSON entry per line, so a runner
## can compare the two sides' (`harness_compare_match_logs` in lib.sh;
## hunterdurbin/godzilla-sim-issue-tracker#448). It holds what the host sends:
## a host's own copy is blanked as its broadcast is, and the lines each screen
## writes for itself are left out.

const OWN_CONNECTION_TYPES: Array[String] = ["connection_lost_reconnecting", "reconnected"]
const OPPONENT_CONNECTION_TYPES: Array[String] = [
	"opponent_disconnected_waiting", "opponent_reconnected", "claimed_win_disconnect"]
const OWN_SCREEN_TYPES: Array[String] = ["chat", "log_exported", "opponent_wants_rematch"]


static func save(path: String, entries: Array) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	for entry: Variant in entries:
		if not entry is Dictionary:
			continue # a String: this screen's own message
		var type := str(entry.get("type", ""))
		if type in OWN_CONNECTION_TYPES or type in OPPONENT_CONNECTION_TYPES or type in OWN_SCREEN_TYPES:
			continue
		file.store_line(JSON.stringify(GameLog.for_broadcast(entry), "", true))
	file.close()


## How many of `entries` are of one of `types`.
static func count(entries: Array, types: Array[String]) -> int:
	return entries.filter(func(entry: Variant) -> bool:
		return entry is Dictionary and str(entry.get("type", "")) in types).size()
