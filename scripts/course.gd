extends RefCounted
## Banornas upplägg. Värdena är statiska variabler (inte konstanter), så att samma spelar-,
## kamera- och hinderkod kan köra flera banor: banans rotscen anropar configure() i _init(),
## innan något annat i scenen skapas (se level_root.gd och levels.gd).
##
## Kustvägen ("coast", Main.tscn), ca 2 minuter i normal fart (~14 m/s):
##   0–1200 m   Bergsvägen: brant (17°) och slingrande högt över havet, planar ut mot slutet.
##   1200–1560 m Byn vid vattenbrynet: butiker, bilar, båtar i hamnen och publik som hejar.
##   1560–1609 m Bryggan: mållinjen (FINISH_S) och en sista ramp ut över vattnet.
## Havet ligger på en fast nivå (PIER_H under bryggdäcket), så vägen faktiskt når ner till det.
## Vägbitarna är 60 m (road_chunk.gd), och byn och bryggan börjar på jämna vägbitsgränser.
##
## Alpvägen ("alpine", scenes/AlpineLevel.tscn): en brant, kurvig asfaltsväg högt över en
## dal, utan by och brygga. Mållinjen står på vägen; efter den planar vägen ut och åkaren
## rullar till stopp. By, brygga och gränder finns inte där, så deras sträckor ligger "aldrig".

const NEVER := 1.0e7             ## En sträcka som banan aldrig når.
const CHUNK := 60.0

static var LEVEL := "coast"
static var VILLAGE_S := 1200.0        ## Infarten till byn (vägbit 20).
static var PIER_S := 1560.0           ## Bryggan börjar (vägbit 26, den sista).
static var FINISH_S := 1590.0         ## Mållinjen under banderollen.
static var RAMP_S := 1604.0           ## Rampen längst ut på bryggan...
static var RAMP_LEN := 5.0
static var RAMP_H := 0.75             ## ...och hur högt den lyfter brädan.
static var END_S := 1609.0            ## Bryggans slut – härifrån flyger man ut över vattnet.
static var LAST_CHUNK := 26
static var PIER_H := 2.2              ## Bryggdäcket över vattenytan.
static var TARGET_TIME := 120.0       ## Måltid (s) för tidsbonusen.
static var ALLEYS := true             ## Genvägar genom kustbyn (alley.gd).
## Checkpoints (sträcka s). Når man dem inom tiden ger de poäng, och efter en vurpa kan man
## fortsätta från den senaste (game.gd, checkpoints.gd). Före byn/målrakan, så att allt som
## startar där (byns publik, mållinjen) fungerar som vanligt.
static var CHECKPOINTS: Array[float] = [400.0, 800.0, 1150.0]
## Där åket börjar. Sätts av game.gd innan banan laddas om från en checkpoint (rörs inte av
## configure(); spelaren läser den när den skapas och game.gd nollställer den sedan).
static var START_S := 0.0

## Lutningen (grader) längs banan: brant bergsväg som planar ut genom byn och är plan på kajen.
static var MOUNTAIN_SLOPE := 17.0
static var EASE_START := 900.0
static var EASE_END := 1200.0
static var VILLAGE_SLOPE := 5.0
static var FLAT_S := 1500.0
static var FLAT_SLOPE := 0.0
## Krön efter målet (bara alpvägen): vägen stiger lite (man rullar ut uppför) och stupar sedan
## ner bakom krönet, så att vägens slut aldrig syns. CREST_S = krönets topp.
static var CREST_S := NEVER
static var CREST_UP := -5.0           ## Lutningen uppför mot krönet (negativ = uppför).
static var CREST_DOWN := 22.0         ## Lutningen nedför bakom krönet.

## Vägen rätas ut mot slutet (kusten: rakt ut på bryggan, alperna: rakt in mot målportalen).
static var STRAIGHT_S := 1470.0
static var STRAIGHT_LEN := 60.0

## Kurshållningen (road_path.heading): vågor [amplitud (rad), våglängd (m), fas].
static var HEADING_WAVES: Array = [[0.38, 240.0, 0.0], [0.22, 150.0, 1.3], [0.10, 90.0, 0.4]]


static func configure(level: String) -> void:
	if level == "alpine":
		LEVEL = "alpine"
		VILLAGE_S = NEVER
		PIER_S = NEVER
		FINISH_S = 1500.0
		RAMP_S = NEVER
		END_S = NEVER + 5.0
		LAST_CHUNK = 27                 # vägen slutar 180 m efter målet, gömd bakom krönet
		CREST_S = 1580.0
		TARGET_TIME = 110.0
		ALLEYS = true                   # Betesvägarna (alley.gd, egen form på alpvägen)
		CHECKPOINTS = [400.0, 800.0, 1150.0]
		MOUNTAIN_SLOPE = 16.0
		EASE_START = 1380.0
		EASE_END = 1560.0
		VILLAGE_SLOPE = 2.5
		FLAT_S = 1640.0
		FLAT_SLOPE = 1.0
		STRAIGHT_S = 1430.0             # rakt in mot målet, så portalen syns i god tid
		STRAIGHT_LEN = 70.0
		# Längre, svepande svängar (serpentinkänsla); minsta radien ~38 m som på kusten.
		HEADING_WAVES = [[0.55, 320.0, 0.6], [0.24, 170.0, 2.1], [0.09, 95.0, 0.9]]
		return
	LEVEL = "coast"
	VILLAGE_S = 1200.0
	PIER_S = 1560.0
	FINISH_S = 1590.0
	RAMP_S = 1604.0
	END_S = RAMP_S + RAMP_LEN
	LAST_CHUNK = 26
	CREST_S = NEVER
	TARGET_TIME = 120.0
	ALLEYS = true
	CHECKPOINTS = [400.0, 800.0, 1150.0]
	MOUNTAIN_SLOPE = 17.0
	EASE_START = 900.0
	EASE_END = 1200.0
	VILLAGE_SLOPE = 5.0
	FLAT_S = 1500.0
	FLAT_SLOPE = 0.0
	STRAIGHT_S = 1470.0
	STRAIGHT_LEN = 60.0
	HEADING_WAVES = [[0.38, 240.0, 0.0], [0.22, 150.0, 1.3], [0.10, 90.0, 0.4]]


static func slope_deg(s: float) -> float:
	if s < EASE_START:
		return MOUNTAIN_SLOPE
	if s < EASE_END:
		return _crest(s, lerpf(MOUNTAIN_SLOPE, VILLAGE_SLOPE, smoothstep(EASE_START, EASE_END, s)))
	return _crest(s, lerpf(VILLAGE_SLOPE, FLAT_SLOPE, smoothstep(EASE_END, FLAT_S, s)))


## Krönet: mjukt över i uppförsbacke de sista ~60 m före CREST_S, sedan brant nedför.
static func _crest(s: float, base: float) -> float:
	if s < CREST_S - 65.0:
		return base
	var up := lerpf(base, CREST_UP, smoothstep(CREST_S - 65.0, CREST_S - 40.0, s))
	return lerpf(up, CREST_DOWN, smoothstep(CREST_S - 12.0, CREST_S + 30.0, s))


static func in_village(s: float) -> bool:
	return s >= VILLAGE_S and s < PIER_S


static func on_pier(s: float) -> bool:
	return s >= PIER_S
