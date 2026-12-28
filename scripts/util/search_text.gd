class_name SearchText
extends RefCounted
## Text as a typed search and a sort by name compare it: the variants of a
## character a Japanese keyboard gives count as one
## (hunterdurbin/godzilla-sim-issue-tracker#404).
##
## Full-width letters, digits, signs and spaces become half-width, hiragana
## becomes katakana. Half-width katakana stays as it is.

const _FULL_WIDTH_FIRST := 0xFF01 # ！
const _FULL_WIDTH_LAST := 0xFF5E # ～
const _FULL_WIDTH_OFFSET := 0xFEE0
const _WIDE_SPACE := 0x3000
const _HIRAGANA_FIRST := 0x3041 # ぁ
const _HIRAGANA_LAST := 0x3096 # ゖ
const _KATAKANA_OFFSET := 0x60

static var _variant_regex := RegEx.create_from_string("[\\x{3000}\\x{3041}-\\x{3096}\\x{FF01}-\\x{FF5E}]")


## `text` with its variants replaced and its case kept: the key a sort by
## name compares. Text without any comes back unchanged.
static func same_width(text: String) -> String:
	if _variant_regex.search(text) == null:
		return text
	var out := text
	for i in range(text.length()):
		var code := text.unicode_at(i)
		if code == _WIDE_SPACE:
			out[i] = " "
		elif code >= _FULL_WIDTH_FIRST and code <= _FULL_WIDTH_LAST:
			out[i] = String.chr(code - _FULL_WIDTH_OFFSET)
		elif code >= _HIRAGANA_FIRST and code <= _HIRAGANA_LAST:
			out[i] = String.chr(code + _KATAKANA_OFFSET)
	return out


## `same_width` without case: what a search compares, on both sides.
static func fold(text: String) -> String:
	return same_width(text).to_lower()
