extends GdUnitTestSuite

## Chat and player names are remote text: they render literally in the
## BBCode log and a received line is capped at the local field's length
## (hunterdurbin/godzilla-sim-issue-tracker#351).

const FORGED := "[/color][b]You[/b]"
const LINKED := "[url=x]y[/url] [lb] [img]res://icon.svg[/img]"

var _saved_names: Array[String] = []


class StubMobile extends RefCounted:
	func notify_chat_message() -> void:
		pass


class StubBoard extends Node:
	var mobile := StubMobile.new()


func before_test() -> void:
	_saved_names = GameLog.player_names.duplicate()
	GameLog.player_names = ["Alice", "[color=red]You"] as Array[String]


func after_test() -> void:
	GameLog.player_names = _saved_names


## What the log row's RichTextLabel shows for `bbcode`.
func _shown(bbcode: String) -> String:
	var label: RichTextLabel = auto_free(RichTextLabel.new())
	label.bbcode_enabled = true
	label.append_text(bbcode)
	return label.get_parsed_text()


func _chat(sender_id: int, text: String) -> Dictionary:
	return {"type": "chat", "sender_id": sender_id, "text": text}


func test_chat_markup_renders_literally() -> void:
	for text: String in [FORGED, LINKED]:
		var bbcode := GameLog.render(_chat(0, text))

		assert_str(_shown(bbcode)).is_equal("Alice: " + text)
		assert_str(bbcode).not_contains("[url=")
		assert_str(GameLog.to_plain_text(bbcode)).is_equal("Alice: " + text)


func test_normal_chat_is_unchanged() -> void:
	var bbcode := GameLog.render(_chat(0, "gg (well) played] :)"))

	assert_str(bbcode).is_equal("[color=#e6d279][b]Alice[/b]: gg (well) played] :)[/color]")


func test_a_name_with_markup_renders_literally() -> void:
	var forged := GameLog.player_names[1]
	for token: Dictionary in [_chat(1, "hi"), GameLog.player_pass(1),
			{"type": "chat", "sender_id": -1, "sender_name": forged, "text": "hi"},
			GameLog.game_over(0, GameLog.concede_reason_key(1))]:
		assert_str(_shown(GameLog.render(token))).contains(forged)
		assert_str(GameLog.render_plain(token)).contains(forged).not_contains("[lb]")
	assert_str(GameLog.turn_banner_text(GameLog.turn_start(2, 1))).contains(forged).not_contains("[lb]")


func test_a_received_line_is_capped_at_the_local_fields_length() -> void:
	var board: StubBoard = auto_free(StubBoard.new())
	var log_chat: LogChat = auto_free(LogChat.new())
	log_chat._board = board

	log_chat.receive_chat(1, "x".repeat(5000))
	log_chat.receive_chat(1, "gg")

	assert_str(log_chat.log_tokens[0]["text"]).is_equal("x".repeat(LogChat.CHAT_MAX_LENGTH))
	assert_str(log_chat.log_tokens[1]["text"]).is_equal("gg")
