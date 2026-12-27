# scripts/audio/ — sound & music

| File | Role |
|---|---|
| `sfx_manager.gd` | **Autoload `SfxManager`** — preloads the WAVs named in `SOUND_NAMES` into a 4-player pool; `play(sound_name)` / `stop_all()` / `playing_count()` / `sound_length(name)`; per-sound gain in `_VOLUME_DB`; volume from `GameSettings.sound_volume`. `release_playbacks()` stops the pool and returns every playback not yet freed for `AppQuit` (`scripts/util/app_quit.gd`), which every quit goes through; the window close (`NOTIFICATION_WM_CLOSE_REQUEST`, handled here) calls `AppQuit.quit`. Plays nothing once `AppQuit.is_quitting()`. |
| `music_manager.gd` | **Autoload `MusicManager`** — one looping background track across scenes; `set_volume(level)` / `stop_playback()`; volume from `GameSettings.music_volume`. `release_playbacks()` stops the track (it stays loaded) and returns every playback not yet freed for `AppQuit`; starts nothing once `AppQuit.is_quitting()`. |

Asset locations (paths are built dynamically — keep in sync if assets move):

- SFX: `SFX_DIR = "res://assets/audio/sfx/"` + `sound_name + ".wav"`
- Music: `MUSIC_PATH = "res://assets/audio/music/background.wav"`

Adding a sound: drop the `.wav` in the sfx dir, add its base name to
`SOUND_NAMES` (+ optional `_VOLUME_DB` entry), call `SfxManager.play("name")`
— typically from a GameEvents subscription, not from engine code. A name
missing from `SOUND_NAMES` plays nothing, silently:
`scripts/tools/check_sfx_names.py` fails on one passed as a literal.
