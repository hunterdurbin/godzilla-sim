extends RefCounted

## Log tokens as a test compares them with GameLog constructors: the cause
## scope's stamp fields (`eid` / `cause` / `from` / `result`, ADR 0007)
## dropped and the ability resolution and phase entries left out, so an
## assertion names only the lines it is about.

const SKIPPED_TYPES: Array[String] = ["ability_resolved", "phase_start"]
const STAMP_KEYS: Array[String] = [CauseScope.KEY_EID, CauseScope.KEY_CAUSE, CauseScope.KEY_FROM,
		CauseScope.KEY_RESULT]


static func entries(tokens: Array) -> Array:
	var out: Array = []
	for token: Dictionary in tokens:
		if str(token.get("type", "")) in SKIPPED_TYPES:
			continue
		var plain := token.duplicate()
		for key in STAMP_KEYS:
			plain.erase(key)
		out.append(plain)
	return out
