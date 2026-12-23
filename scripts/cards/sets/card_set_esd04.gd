extends RefCounted
## ESD04: Starter Deck 04 — card data only.

var CARDS: Array[Dictionary] = [
	{
		"id": "ESD04-001",
		"name": "Destoroyah Larva Form",
		"card_type": CardEnums.CardType.MONSTER,
		"rank": 1,
		"colors": [CardEnums.CardColor.BLUE],
		"traits": [CardEnums.CardTrait.DESTOROYAH],
		"threat_level": 5000,
		"invasion_icon": 1,
		"description": "<Dominate> At the beginning of your end phase, you may reveal 1 battle card from your hand and place it on the bottom of your deck. If you do, draw 1 card. (Active if your monster card is in the same zone as or a zone ahead of your opponent's monster card.)",
		"effect_script": "res://scripts/effects/esd04/esd04_001.gd"
	},
	{
		"id": "ESD04-002",
		"name": "Destoroyah Aggregate Form",
		"card_type": CardEnums.CardType.MONSTER,
		"rank": 2,
		"colors": [CardEnums.CardColor.BLUE],
		"traits": [CardEnums.CardTrait.DESTOROYAH],
		"threat_level": 10000,
		"invasion_icon": 1,
		"description": "<When Invading> Evolve 1 of your rank 6 or lower battle cards with <Evolution>. (If you invaded 2 zones, activate this effect 2 times.)",
		"effect_script": "res://scripts/effects/esd04/esd04_002.gd"
	},
	{
		"id": "ESD04-003",
		"name": "Destoroyah Flying Form",
		"card_type": CardEnums.CardType.MONSTER,
		"rank": 3,
		"colors": [CardEnums.CardColor.BLUE],
		"traits": [CardEnums.CardTrait.DESTOROYAH],
		"threat_level": 21000,
		"invasion_icon": 1,
		"description": "<Enter> Return 1 card named 「Godzilla vs. Destoroyah」 from your discard pile to your hand.\n<When Invading> Place 1 《Destoroyah》 battle card from your discard pile on the bottom of your deck. (If you invaded 2 zones, activate this effect 2 times.)",
		"effect_script": "res://scripts/effects/esd04/esd04_003.gd"
	},
	{
		"id": "ESD04-004",
		"name": "Destoroyah Perfect Form",
		"card_type": CardEnums.CardType.MONSTER,
		"rank": 4,
		"colors": [CardEnums.CardColor.BLUE],
		"traits": [CardEnums.CardTrait.DESTOROYAH],
		"threat_level": 35000,
		"invasion_icon": 2,
		"description": "<Enter> You may discard 1 strategy card from your hand. If you do, reduce your opponent's <Rage> by 1.\n<Dominate> If you have a strategy card named 「Godzilla vs. Destoroyah」 in play, increase your total counter power by +10,000. (Active if your monster card is in the same zone as or a zone ahead of your opponent's monster card.)",
		"effect_script": "res://scripts/effects/esd04/esd04_004.gd"
	},
	{
		"id": "ESD04-005",
		"name": "Godzilla(1995)",
		"card_type": CardEnums.CardType.BATTLE,
		"rank": 7,
		"colors": [CardEnums.CardColor.BLUE],
		"traits": [CardEnums.CardTrait.GODZILLA],
		"counter_power": 12000,
		"invasion_icon": 2,
		"description": "<Opponent’s Turn> At the beginning of the counter phase, if there are no cards in your strategy zones, <Destroy> all battle cards in your zones. (This card is also destroyed.)",
		"effect_script": "res://scripts/effects/esd04/esd04_005.gd"
	},
	{
		"id": "ESD04-006",
		"name": "Godzilla vs. Destoroyah",
		"card_type": CardEnums.CardType.STRATEGY,
		"rank": 5,
		"colors": [CardEnums.CardColor.BLUE],
		"traits": [],
		"invasion_icon": 2,
		"description": "<Opponent’s Turn> Your monster card gains +5000 threat level for each 《Destoroyah》 battle card in your zones. (Cards stacked by evolution are treated as 1 card.)",
		"effect_script": "res://scripts/effects/esd04/esd04_006.gd"
	},
]
