extends GdUnitTestSuite

## A received chat line is one capped line of ordinary text
## (hunterdurbin/godzilla-sim-issue-tracker#351).


class StubMobile extends RefCounted:
	var notified := 0

	func notify_chat_message() -> void:
		notified += 1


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
	assert_int(_board.mobile.notified).is_equal(0)
