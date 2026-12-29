class_name VolumeLevels
extends RefCounted
## The sound and music volume levels: 0 = Off, then 25% steps up to 100%.
## `GameSettings.sound_volume` / `music_volume` index into this table; the board
## system menu, main menu and options read their labels and steps from here
## (hunterdurbin/godzilla-sim-issue-tracker#305).

const COUNT: int = 5
const _LABEL_KEYS: Array[String] = ["STR_VOL_OFF", "25%", "50%", "75%", "100%"]


## The translated label for volume `level`.
static func label(level: int) -> String:
	return TranslationServer.translate(_LABEL_KEYS[level])


## Volume `level` moved `d` notches, wrapping past 100% to Off and below Off to 100%.
static func step(level: int, d: int) -> int:
	return posmod(level + d, COUNT)
