extends GdUnitTestSuite

## The animation smoke (.claude/skills/verify/animation_smoke.sh,
## hunterdurbin/godzilla-sim-issue-tracker#250) captures every animation
## kind: a plan maps each CardFlight cause to a scenario and a shot. This
## check needs no headful run: a cause added to CardFlight.CAUSES without a
## smoke step fails here, as does a plan entry for a cause that is gone or a
## scenario file that does not exist.

const VERIFY_DIR := "res://.claude/skills/verify/"
const PLAN_PATH := VERIFY_DIR + "animation_smoke_plan.json"


func _plan() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PLAN_PATH))
	assert_bool(parsed is Dictionary).override_failure_message("%s does not parse" % PLAN_PATH).is_true()
	return parsed if parsed is Dictionary else {}


func test_every_cause_has_a_smoke_step() -> void:
	var shots: Dictionary = _plan().get("shots", {})
	var missing: Array[String] = []
	for cause in CardFlight.CAUSES:
		if not shots.has(cause):
			missing.append(cause)
	assert_array(missing).override_failure_message(
			"Flight causes with no animation smoke step (add one to %s and its scenario): %s" % [
			PLAN_PATH, str(missing)]).is_empty()


func test_the_plan_names_only_real_causes() -> void:
	var shots: Dictionary = _plan().get("shots", {})
	var stale: Array[String] = []
	for cause: String in shots:
		if not CardFlight.CAUSES.has(cause):
			stale.append(cause)
	assert_array(stale).override_failure_message(
			"Smoke plan entries for causes CardFlight.CAUSES lacks: %s" % str(stale)).is_empty()


func test_every_shot_names_a_planned_scenario_with_a_script() -> void:
	var plan := _plan()
	var scenarios: Dictionary[String, String] = {}
	for entry: Dictionary in plan.get("scenarios", []):
		var script_path := VERIFY_DIR + "scenarios/" + str(entry.get("script", ""))
		assert_bool(FileAccess.file_exists(script_path)).override_failure_message(
				"Smoke scenario script missing: %s" % script_path).is_true()
		scenarios[str(entry.get("name", ""))] = script_path
	var shots: Dictionary = plan.get("shots", {})
	for cause: String in shots:
		var ref: Dictionary = shots[cause]
		assert_bool(scenarios.has(str(ref.get("scenario", "")))).override_failure_message(
				"%s names scenario '%s', not in the plan's scenarios" % [cause, ref.get("scenario", "")]).is_true()
		assert_str(str(ref.get("shot", ""))).override_failure_message(
				"%s has no shot name" % cause).is_not_empty()
