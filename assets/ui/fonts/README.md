# assets/ui/fonts/ — the UI's fonts

`default_theme.tres` is the project theme (`gui/theme/custom`). Its default font
draws every character with the first of these that has it:

1. `NotoSans-Regular.ttf` — Latin text. Its lines set the height of every row.
2. `NotoSansJP-Regular.otf` — Japanese text, and the arrows, shapes and Roman
   numerals (→ ▼ Ⅱ) Noto Sans lacks.
3. The player's system fonts (`allow_system_fallback`): emoji and other scripts
   in player names and chat, nothing the game writes itself.

`scripts/tools/check_font_glyphs.py` fails when a translation, a scene, a
lesson file or a string in a script has a character neither font covers, and
when the Japanese font's lines are taller than Noto Sans's.

Both fonts have one weight. Bold text takes
`UiFont.emboldened(font, amount)` (`scripts/util/ui_font.gd`): a plain
`FontVariation` would leave the Japanese characters thin.

## Symbols

A system without a symbol font shows an empty box for a character neither font
has (hunterdurbin/godzilla-sim-issue-tracker#435). Use a symbol they have
(▶ ▼ ◆ × └ ‹ ›), or an icon in the others' stroke style: `assets/icons/`
(buttons, in the button text's `#dfdfdf`) or `assets/ui/log_kinds/` (game log,
white, tinted when drawn).

| Shown | Is |
|---|---|
| Kind of a log entry | an icon of `GameLogRow.KIND_ICONS` |
| Bent arrow of a log caption and depth badge | `log_kinds/nested.svg` |
| Bot settings, close, expand, search | `icons/settings.svg`, `close.svg`, `expand.svg`, `search.svg` |
| Plain-text log (export, bug report) | `◆` ability, `└ from`, `‹card›` |

`SYSTEM_FONT` in the check holds the one exception: `old_log_marks.gd` names the
marks of older versions' logs (❰ ❱ ✦ ⤷) to replace them before they are drawn.

## Sources

Both are under the SIL Open Font License 1.1, in the `*-OFL.txt` beside each
font. The export presets name these files in `include_filter`, so every
download carries them.

| Font | Version | Source |
|---|---|---|
| `NotoSans-Regular.ttf` | 2.015 | <https://github.com/notofonts/latin-greek-cyrillic> |
| `NotoSansJP-Regular.otf` | 2.004 | <https://github.com/notofonts/noto-cjk>, tag `Sans2.004` (commit `523d033d6cb47f4a80c58a35753646f5c3608a78`), `Sans/SubsetOTF/JP/NotoSansJP-Regular.otf`, with the line height changed |

SHA-256 of the Japanese font:

- as published: `dff723ba59d57d136764a04b9b2d03205544f7cd785a711442d6d2d085ac5073`
- as shipped: `9787776f605ef08719d2c9bbc46c51f68551c9ab8d41090264ac629f94cb0643`

The published font's lines are taller than Noto Sans's (1160 above and 288 below
the baseline, against 1069 and 293). Godot gives a font the height of its
tallest fallback, so the whole UI would grow, English included. This rewrites
those numbers and no glyph:

```
python3 scripts/tools/match_font_line_height.py <published font> \
    assets/ui/fonts/NotoSans-Regular.ttf assets/ui/fonts/NotoSansJP-Regular.otf
```

Git keeps every version of the 4.5 MB file: replace it only for a reason.
