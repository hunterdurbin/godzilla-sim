extends GdUnitTestSuite

## Every card-flight cause the engine can emit (CardFlight.CAUSES, and every
## CardFlight.CAUSE_* the engine sources name: an emit site with a cause not
## in CAUSES fails here) has an animation kind on the
## board (FlightQueue.KIND_BY_CAUSE), or is on NOT_ANIMATED_YET
## (hunterdurbin/godzilla-sim-issue-tracker#239 row 7). The Animations
## track's tickets shrink the list; #248 empties it.

const NOT_ANIMATED_YET: Array[String] = [
	CardFlight.CAUSE_RAGE_DISCARD, CardFlight.CAUSE_INVADE_DISCARD, CardFlight.CAUSE_EFFECT_DISCARD,
	CardFlight.CAUSE_PLAY_BATTLE, CardFlight.CAUSE_PLAY_STRATEGY, CardFlight.CAUSE_PLAY_MONSTER,
	CardFlight.CAUSE_ACTIVATE, CardFlight.CAUSE_OVERLOAD, CardFlight.CAUSE_CRUSH,
	CardFlight.CAUSE_DESTROY, CardFlight.CAUSE_STRATEGY_CLEAR, CardFlight.CAUSE_FIELD_MOVE,
	CardFlight.CAUSE_RAGE_GAIN, CardFlight.CAUSE_RAGE_RESET, CardFlight.CAUSE_DECK_REFILL,
	CardFlight.CAUSE_DECK_MOVE,
]

const KINDS: Array[String] = [FlightQueue.KIND_DIRECT, FlightQueue.KIND_SHOWCASE]


func test_every_cause_has_an_animation_kind_or_is_allowlisted() -> void:
	var missing: Array[String] = []
	for cause in CardFlight.CAUSES:
		if not FlightQueue.KIND_BY_CAUSE.has(cause) and not NOT_ANIMATED_YET.has(cause):
			missing.append(cause)
	assert_array(missing).override_failure_message(
			"Flight causes with no animation kind: %s" % str(missing)).is_empty()


func test_the_allowlist_only_names_unanimated_causes() -> void:
	for cause in NOT_ANIMATED_YET:
		assert_bool(CardFlight.CAUSES.has(cause)).override_failure_message(
				"%s is not a flight cause" % cause).is_true()
		assert_bool(FlightQueue.KIND_BY_CAUSE.has(cause)).override_failure_message(
				"%s is animated now: drop it from NOT_ANIMATED_YET" % cause).is_false()


func test_every_animated_cause_is_a_cause_with_a_known_kind() -> void:
	for cause: String in FlightQueue.KIND_BY_CAUSE:
		assert_bool(CardFlight.CAUSES.has(cause)).is_true()
		assert_bool(KINDS.has(FlightQueue.KIND_BY_CAUSE[cause])).is_true()


## Engine sources an emit can live in. card_flight.gd itself is skipped: it
## declares the causes and holds the helpers the others call.
const ENGINE_DIRS: Array[String] = ["res://scripts/core", "res://scripts/effects"]
const CARD_FLIGHT_PATH := "res://scripts/core/card_flight.gd"


## The causes the engine's emit sites name: a CardFlight.CAUSE_* constant, or
## an emit_<kind> helper (whose cause is CAUSE_<KIND>). A cause written as a
## string literal in an emit / make call is reported as one, with its file.
func test_every_cause_the_engine_names_is_declared() -> void:
	var constant_re := RegEx.create_from_string("CardFlight\\.(CAUSE_[A-Z_]+)")
	var helper_re := RegEx.create_from_string("CardFlight\\.emit_([a-z_]+)\\(")
	var literal_re := RegEx.create_from_string("CardFlight\\.(?:emit|make)\\([^)]*\"")
	var named: Dictionary[String, String] = {}
	var literals: Array[String] = []
	for path in _engine_scripts():
		var text := FileAccess.get_file_as_string(path)
		for m in constant_re.search_all(text):
			named[m.get_string(1)] = path
		for m in helper_re.search_all(text):
			named["CAUSE_" + m.get_string(1).to_upper()] = path
		if literal_re.search(text):
			literals.append(path)
	assert_dict(named).override_failure_message("no engine source emits a flight").is_not_empty()
	assert_array(literals).override_failure_message(
			"Flight causes written as string literals (use CardFlight.CAUSE_*): %s" % str(literals)).is_empty()
	var constants: Dictionary = load(CARD_FLIGHT_PATH).get_script_constant_map()
	var undeclared: Array[String] = []
	for constant: String in named:
		if not CardFlight.CAUSES.has(str(constants.get(constant, ""))):
			undeclared.append("%s (%s)" % [constant, named[constant]])
	assert_array(undeclared).override_failure_message(
			"Flight causes the engine names but CardFlight.CAUSES lacks: %s" % str(undeclared)).is_empty()


func _engine_scripts() -> Array[String]:
	var out: Array[String] = []
	for dir in ENGINE_DIRS:
		_collect(dir, out)
	out.erase(CARD_FLIGHT_PATH)
	return out


func _collect(dir: String, out: Array[String]) -> void:
	for sub in DirAccess.get_directories_at(dir):
		_collect(dir.path_join(sub), out)
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".gd"):
			out.append(dir.path_join(file))
