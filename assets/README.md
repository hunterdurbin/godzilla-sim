# assets/ — art, audio, fonts, lesson data

Buckets are **snake_case** and follow the same domain vocabulary as
`scripts/` and `scenes/`.

| Dir | Contents |
|---|---|
| `audio/music/` | Background music (`background.wav` — loaded by MusicManager) |
| `audio/sfx/` | Sound effects (`SfxManager` builds paths as `res://assets/audio/sfx/<name>.wav` — keep names in sync with its `SOUND_NAMES`) |
| `board/` | Playmat/board art |
| `cards/backs/` | Card back textures |
| `effects/icons/en/`, `effects/icons/ja/` | Per-locale effect/trait icons (`GameLog` builds paths under `res://assets/effects/icons/<locale>/…`) |
| `icons/` | App icons (`game_icon.png` referenced by export presets) and button icons (SVG; when to add one: `ui/fonts/README.md` § Symbols) |
| `icons/android/` | Android adaptive icons (referenced by the Android export preset) |
| `patreon/`, `rage/` | Misc UI art |
| `ui/buttons/` | Button textures |
| `ui/fonts/` | Fonts, their licences + `default_theme.tres` (project.godot `gui/theme/custom`); sources and the fallback order: `ui/fonts/README.md` |
| `tutorial/lessons/` | Lesson files (`NN_<name>.json`, JSON format in `scripts/tutorial/README.md` § Lesson file; opened by `LessonScene.open`) |
| `tutorial/boards/` | Their preset boards: F4 **Save lesson…** snapshots (`lesson_NN_<name>.json`), each rebuilt by a `.claude/skills/verify/scenarios/build_lesson_NN_snapshot.gd` scenario — never hand-edited |

Rules:

- Every asset carries a `.import` sidecar — move it with the asset and run
  `<godot> --headless --path . --import` after out-of-editor moves. Lesson
  JSON has none: it is read as text, and exports ship it through the
  presets' `*.json` include filter (`tests/*` is excluded, so shipped
  lesson data never lives under `tests/`).
- **Dynamic path builders exist** (SfxManager, MusicManager, GameLog) —
  renaming a bucket requires grepping for the prefix, not just full paths.
- Card artwork is NOT here — it downloads at runtime to
  `user://CardContent/Artwork/` (see `scripts/services/README.md`).
