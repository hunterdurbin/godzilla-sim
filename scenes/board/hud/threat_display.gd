extends BoundLabel

## Drop-in threat-level display: the seat's threat level as its board shows
## it (MatchView.threat_total — the sum of its threat Total breakdown:
## printed threat level, rage and modifiers). BoundLabel handles binding; we
## just render.

@export var format_string: String = "Threat: %d"


func _refresh(session: GameSession, player: PlayerState) -> void:
	text = format_string % session.match.threat_total(player.player_id)
