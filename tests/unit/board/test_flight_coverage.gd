extends GdUnitTestSuite

## Every card-flight cause the engine can emit (CardFlight.CAUSES; an
## unknown one is an error at its emit site) has an animation kind on the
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
