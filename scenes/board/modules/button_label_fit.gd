class_name ButtonLabelFit
extends RefCounted
## Fits a button's label into a fixed width
## (hunterdurbin/godzilla-sim-issue-tracker#425): on one line at the size
## asked for, else on one line down to MIN_SIZE, else on two lines from
## TWO_LINE_SIZE down to MIN_SIZE. The break is written into the text, not
## left to autowrap: exported builds hold no line-break data for Japanese, so
## autowrap there breaks anywhere. Pure (tests/unit/board/test_button_label_fit.gd).

## The least a label shrinks to (BoardTextScale's floor).
const MIN_SIZE := BoardTextScale.FLOOR
const TWO_LINE_SIZE := 16
## Kana (and the long-vowel mark) that never start a line.
const NOT_FIRST := "ァィゥェォッャュョヮーぁぃぅぇぉっゃゅょゎ、。）」"


## `label` as shown in `width` (a line break in it when it takes two lines)
## with its font size: {text, size}. MIN_SIZE when even that is too wide.
static func fit(label: String, width: float, font: Font, base_size: int) -> Dictionary:
	var one_line := one_line_size(label, width, font, base_size)
	if one_line > 0:
		return {"text": label, "size": one_line}
	var broken := break_in_two(label, font)
	for size in range(mini(base_size, TWO_LINE_SIZE), MIN_SIZE - 1, -1):
		if text_width(broken, font, size) <= width:
			return {"text": broken, "size": size}
	return {"text": broken, "size": MIN_SIZE}


## The largest size from `base_size` down to MIN_SIZE that `label` fits
## `width` at on one line; 0 when even MIN_SIZE is too wide.
static func one_line_size(label: String, width: float, font: Font, base_size: int) -> int:
	for size in range(base_size, MIN_SIZE - 1, -1):
		if text_width(label, font, size) <= width:
			return size
	return 0


## The width of `text`'s widest line.
static func text_width(text: String, font: Font, size: int) -> float:
	var widest := 0.0
	for line in text.split("\n"):
		widest = maxf(widest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
	return widest


## `label` on the two most even lines: broken at a space, in a text with none
## where one script meets the next (戦略カード / 廃棄), else between two
## characters (メイン / フェイズ). Unchanged when it can't be broken.
static func break_in_two(label: String, font: Font) -> String:
	var best := label
	var best_width := INF
	var best_rank := 0
	for i in range(1, label.length()):
		var rank := _break_rank(label, i)
		if rank == 0 or rank < best_rank:
			continue
		var broken := label.left(i).strip_edges() + "\n" + label.substr(i).strip_edges()
		var width := text_width(broken, font, MIN_SIZE)
		if rank > best_rank or width <= best_width: # as even: the longer line first
			best = broken
			best_width = width
			best_rank = rank
	return best


## How good a break before `label`'s character `i` is: 3 at a space, 2 where
## the script changes, 1 elsewhere in Japanese, 0 where there is none.
static func _break_rank(label: String, i: int) -> int:
	if label[i - 1] == " ":
		return 3
	if label[i] in NOT_FIRST:
		return 0
	var before := _script_of(label.unicode_at(i - 1))
	var after := _script_of(label.unicode_at(i))
	if before == &"latin" and after == &"latin":
		return 0
	return 2 if before != after else 1


static func _script_of(code: int) -> StringName:
	if code >= 0x3041 and code <= 0x309F:
		return &"hiragana"
	if code >= 0x30A0 and code <= 0x30FF:
		return &"katakana"
	return &"kanji" if code >= 0x3000 else &"latin"
