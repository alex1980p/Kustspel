extends RefCounted
## Banans upplägg (ca 2 minuter i normal fart, ~14 m/s):
##   0–1200 m   Bergsvägen: brant (17°) och slingrande högt över havet, planar ut mot slutet.
##   1200–1560 m Byn vid vattenbrynet: butiker, bilar, båtar i hamnen och publik som hejar.
##   1560–1609 m Bryggan: mållinjen (FINISH_S) och en sista ramp ut över vattnet.
## Havet ligger på en fast nivå (PIER_H under bryggdäcket), så vägen faktiskt når ner till det.
## Vägbitarna är 60 m (road_chunk.gd), och byn och bryggan börjar på jämna vägbitsgränser.

const CHUNK := 60.0
const VILLAGE_S := 1200.0        ## Infarten till byn (vägbit 20).
const PIER_S := 1560.0           ## Bryggan börjar (vägbit 26, den sista).
const FINISH_S := 1590.0         ## Mållinjen under banderollen.
const RAMP_S := 1604.0           ## Rampen längst ut på bryggan...
const RAMP_LEN := 5.0
const RAMP_H := 0.75             ## ...och hur högt den lyfter brädan.
const END_S := RAMP_S + RAMP_LEN ## Bryggans slut – härifrån flyger man ut över vattnet.
const LAST_CHUNK := 26
const PIER_H := 2.2              ## Bryggdäcket över vattenytan.
const TARGET_TIME := 120.0       ## Måltid (s) för tidsbonusen.

## Lutningen (grader) längs banan: brant bergsväg som planar ut genom byn och är plan på kajen.
const MOUNTAIN_SLOPE := 17.0
const EASE_START := 900.0
const VILLAGE_SLOPE := 5.0
const FLAT_S := 1500.0

## Vägen rätas ut mot bryggan, så att den pekar rakt ut i havet.
const STRAIGHT_S := 1470.0
const STRAIGHT_LEN := 60.0


static func slope_deg(s: float) -> float:
	if s < EASE_START:
		return MOUNTAIN_SLOPE
	if s < VILLAGE_S:
		return lerpf(MOUNTAIN_SLOPE, VILLAGE_SLOPE, smoothstep(EASE_START, VILLAGE_S, s))
	return lerpf(VILLAGE_SLOPE, 0.0, smoothstep(VILLAGE_S, FLAT_S, s))


static func in_village(s: float) -> bool:
	return s >= VILLAGE_S and s < PIER_S


static func on_pier(s: float) -> bool:
	return s >= PIER_S
