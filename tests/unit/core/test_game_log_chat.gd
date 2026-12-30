extends GdUnitTestSuite

## Chat and player names are remote text: they render literally in the
## BBCode log
## (hunterdurbin/godzilla-sim-issue-tracker#351).

const FORGED := "[/color][b]You[/b]"
const LINKED := "[url=x]y[/url] [lb] [img]res://icon.svg[/img]"

var _saved_names: Array[String] = []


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


func test_a_name_with_markup_renders_literally_as_a_possessive() -> void:
	var bbcode := GameLog.render(GameLog.effect_destroyed_card(0, "A", 1, 2, "B"), 0)

	assert_str(_shown(bbcode)).contains(GameLog.player_names[1] + "'s")


## Token fields from a modified host or a crafted replay file
## (hunterdurbin/godzilla-sim-issue-tracker#353).
func test_a_card_id_with_brackets_makes_no_link() -> void:
	for raw_id: String in ["x][img]res://icon.svg[/img", "[b]X", "X]", "EBP01-001_0]"]:
		assert_str(GameLog.card_link(raw_id)).override_failure_message(raw_id).is_empty()
	assert_str(GameLog.card_link("EBP01-001_0_1")).starts_with("[url=EBP01-001_0_1]‹")


func test_an_unknown_cards_label_is_escaped() -> void:
	assert_str(GameLog.card_label("[b]X")).is_equal("[lb]b]X")
	assert_str(GameLog.card_label("NOPE-999_0_1")).is_equal("NOPE-999")


func test_an_exported_file_name_renders_literally() -> void:
	var file := "[url=x]log[/url].txt"
	var token := GameLog.log_exported(0, file)

	assert_str(_shown(GameLog.render(token))).contains(file)
	assert_str(GameLog.render_plain(token)).contains(file)


func test_a_forged_reshuffle_entry_stays_out_of_the_link() -> void:
	var forged := "x][img]res://icon.svg[/img][url=y"
	var token := {"type": "effect_shuffled_discard_into_deck", "player_id": 0,
			"cards": ["EBP01-001_0_1", forged, "a\"b", "a[", "EBP01-002_0_1"]}

	var bbcode := GameLog.render(token)

	assert_str(bbcode).not_contains("[img").not_contains("a\"b")
	assert_str(bbcode).contains("[url=reshuffle:EBP01-001_0_1,EBP01-002_0_1]5 ")
	assert_str(_shown(bbcode)).not_contains("[").contains("5 cards")
