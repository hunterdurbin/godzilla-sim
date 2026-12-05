# Sourced by the sim scripts: decklist_dir prints the user's decklist dir
# ($SIM_DECKLIST_DIR, else the Godot user-data decklists dir on macOS /
# Linux) — where a deck given by name (not @path) lives.
decklist_dir() {
	local app="Unofficial Godzilla Sim"
	if [ -n "${SIM_DECKLIST_DIR:-}" ]; then
		printf '%s' "$SIM_DECKLIST_DIR"
	elif [ -d "$HOME/Library/Application Support/Godot/app_userdata/$app/decklists" ]; then
		printf '%s' "$HOME/Library/Application Support/Godot/app_userdata/$app/decklists"
	else
		printf '%s' "${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/$app/decklists"
	fi
}
