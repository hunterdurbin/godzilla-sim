extends RefCounted
## ESD05: Starter Deck 05 — card data only.

var CARDS: Array[Dictionary] = [
	{
		"id": "ESD05-001",
		"name": "King Ghidorah(1991)",
		"card_type": CardEnums.CardType.MONSTER,
		"rank": 3,
		"colors": [CardEnums.CardColor.GREEN],
		"traits": [CardEnums.CardTrait.KING_GHIDORAH],
		"threat_level": 19000,
		"invasion_icon": 1,
		"description": "<Enter> Send a number of cards equal to the number of the zone this card occupies from the top of your deck to your discard pile.",
		"effect_script": "res://scripts/effects/esd05/esd05_001.gd"
	},
	{
		"id": "ESD05-002",
		"name": "King Ghidorah(1991)",
		"card_type": CardEnums.CardType.MONSTER,
		"rank": 4,
		"colors": [CardEnums.CardColor.GREEN],
		"traits": [CardEnums.CardTrait.KING_GHIDORAH],
		"threat_level": 37000,
		"invasion_icon": 2,
		"description": "<Enter> Send the top card of your deck to your discard pile. You may choose any number of battle cards in your opponent's zones whose total rank is less than or equal to the rank of the discarded card, and <Destroy> them.",
		"effect_script": "res://scripts/effects/esd05/esd05_002.gd"
	},
	{
		"id": "ESD05-003",
		"name": "Dorat",
		"card_type": CardEnums.CardType.BATTLE,
		"rank": 3,
		"colors": [CardEnums.CardColor.GREEN],
		"traits": [CardEnums.CardTrait.DORAT],
		"counter_power": 2000,
		"invasion_icon": 1,
		"description": "<Dominate> <Enter> Send the top 3 cards of your deck to your discard pile. (Active if your monster card is in the same zone as or a zone ahead of your opponent's monster card.)",
		"effect_script": "res://scripts/effects/esd05/esd05_003.gd"
	},
	{
		"id": "ESD05-004",
		"name": "Godzillasaurus",
		"card_type": CardEnums.CardType.BATTLE,
		"rank": 5,
		"colors": [CardEnums.CardColor.GREEN],
		"traits": [CardEnums.CardTrait.GODZILLASAURUS],
		"counter_power": 3000,
		"invasion_icon": 1,
		"description": "If there is a card under your monster card, this card gains +3000 counter power.",
		"effect_script": "res://scripts/effects/esd05/esd05_004.gd"
	},
	{
		"id": "ESD05-005",
		"name": "Engineered Future",
		"card_type": CardEnums.CardType.STRATEGY,
		"rank": 6,
		"colors": [CardEnums.CardColor.WHITE],
		"traits": [],
		"invasion_icon": 2,
		"description": "<Destroy> 3 of your battle cards in your zones, starting with the lowest rank. If you <Destroy> 3 cards this way, play 1 battle card with the highest rank from your discard pile.",
		"effect_script": "res://scripts/effects/esd05/esd05_005.gd"
	},
]
