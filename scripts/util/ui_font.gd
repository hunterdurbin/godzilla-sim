class_name UiFont
extends RefCounted

## Weights made from the theme's font, which ships as regular faces only.


## `font` drawn `amount` thicker. A FontVariation thickens its base font only,
## so the fallback fonts (the Japanese text's) get the same thickness here.
static func emboldened(font: Font, amount: float) -> FontVariation:
	var fallbacks: Array[Font] = []
	for fallback: Font in font.fallbacks:
		fallbacks.append(emboldened(fallback, amount))
	var bold := FontVariation.new()
	bold.base_font = font
	bold.variation_embolden = amount
	bold.fallbacks = fallbacks
	return bold
