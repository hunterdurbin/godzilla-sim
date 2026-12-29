extends GdUnitTestSuite

## A received chat line is one capped line of ordinary text
## (hunterdurbin/godzilla-sim-issue-tracker#351).


class StubTrays extends RefCounted:
	var notified := 0

	func notify_chat_message() -> void:
		notified += 1


class StubMobile extends RefCounted:
	var trays := StubTrays.new()


class StubBoard extends Node:
	var mobile := StubMobile.new()


var _board: StubBoard
var _log_chat: LogChat


func before_test() -> void:
	_board = auto_free(StubBoard.new())
	_log_chat = auto_free(LogChat.new())
	_log_chat._board = _board


func _received(text: String) -> String:
	_log_chat.log_tokens.clear()
	_log_chat.receive_chat(1, text)
	return "" if _log_chat.log_tokens.is_empty() else str(_log_chat.log_tokens[0]["text"])


func test_a_line_is_capped_at_the_local_fields_length() -> void:
	assert_str(_received("x".repeat(5000))).is_equal("x".repeat(LogChat.CHAT_MAX_LENGTH))
	assert_str(_received("gg")).is_equal("gg")


func test_control_characters_and_line_separators_become_spaces() -> void:
	for code: int in [0x01, 0x09, 0x0A, 0x0D, 0x1F, 0x7F, 0x85, 0x2028, 0x2029]:
		assert_str(_received("a" + String.chr(code) + "b")) \
				.override_failure_message("U+%04X" % code).is_equal("a b")


func test_bidi_overrides_are_dropped() -> void:
	for code: int in [0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069]:
		assert_str(_received("a" + String.chr(code) + "b")) \
				.override_failure_message("U+%04X" % code).is_equal("ab")


func test_an_empty_line_is_ignored() -> void:
	for text: String in ["", "   ", "\n\t", String.chr(0x202E), " " + String.chr(0x2028)]:
		_received(text)

		assert_array(_log_chat.log_tokens).is_empty()
	assert_int(_board.mobile.trays.notified).is_equal(0)


## The host's raw log lines are remote text too
## (hunterdurbin/godzilla-sim-issue-tracker#353).
func test_a_raw_log_line_renders_literally() -> void:
	var forged := "[url=x]y[/url] [img]res://icon.svg[/img]"
	_log_chat.receive_log(forged)

	var label: RichTextLabel = auto_free(RichTextLabel.new())
	label.bbcode_enabled = true
	label.append_text(str(_log_chat.log_tokens[0]))
	assert_str(label.get_parsed_text()).is_equal(forged)
	assert_array(GameLog.render_plain_lines(_log_chat.log_tokens)).is_equal([forged])


func test_a_raw_string_key_is_left_for_the_view_to_translate() -> void:
	_log_chat.receive_log("STR_LOG_EXPORT_FAILED")

	assert_array(_log_chat.log_tokens).is_equal(["STR_LOG_EXPORT_FAILED"])


func test_only_token_dictionaries_are_taken_from_the_host() -> void:
	for entry: Variant in ["[b]forged[/b]", "STR_X", 3, ["x"], null]:
		_log_chat.append_remote_entry(entry)
	var token := GameLog.player_pass(1)
	_log_chat.append_remote_entry(token)

	assert_array(_log_chat.log_tokens).is_equal([token])


func test_a_local_line_is_still_a_string() -> void:
	_log_chat.append_local_entry("STR_LOG_EXPORT_FAILED")

	assert_array(_log_chat.log_tokens).is_equal(["STR_LOG_EXPORT_FAILED"])
