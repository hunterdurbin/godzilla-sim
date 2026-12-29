# scripts/localization/ — translation helper

`prompt_text.gd` — `PromptText`, the one form of the text an engine prompt
carries (GLOSSARY: Prompt text;
hunterdurbin/godzilla-sim-issue-tracker#403). The engine passes a `STR_` key,
or `of(key, values)` for one with `%s` / `%d` (a value is a whole number, a
String, another prompt text, or a card through `card(card_data)`); it never
translates, because the player asked may read another language than the host.
The screen that shows the text calls `shown(text)`. A text that can't be read
(unknown key, values that don't fit) is shown as it came, never an error.
Code that compares a prompt compares keys.
`scripts/tools/check_prompt_texts.py` keeps finished sentences out of
`scripts/effects/` and `scripts/core/`; `tests/unit/localization/test_prompt_text.gd`
and `tests/unit/session/test_prompt_language.gd` cover both ends.

`card_names.gd` — `CardNames`, the one place that names a card for the
player (hunterdurbin/godzilla-sim-issue-tracker#320): `of(card_id)` its name
in the current locale; `in_text` / `in_label` engine text that names a card
by its raw English `name` (prompts, a choice's header with the ids its
caller gives as `named_ids`, choice options, "Mothra (Zone 1)"
labels), localized where it is shown. The engine's text, what is sent and
what is saved keep the raw name, and rules match only that.
`scripts/tools/check_card_names.py` keeps scenes on it.

`loc.gd` — `Loc.t(key)` wraps `TranslationServer.translate()` for
static contexts where a Node's `tr()` isn't available (validators, static
log/token code).

The translation DATA lives at the repo root in `translations/` (CSV sources
compiled to `.translation`, registered in project.godot) — see
[translations/README.md](../../translations/README.md) for the full
workflow, including regenerating card text with `generate_card_csv.py`.

Key families: `STR_*` UI strings, `STR_LOG_*` game-log strings,
`CARD_<id>_NAME` / `CARD_<id>_DESC` card text. Locales: `en`, `ja`
(set via `GameSettings.set_locale()`).
