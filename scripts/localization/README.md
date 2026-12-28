# scripts/localization/ — translation helper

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
