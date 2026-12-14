extends RefCounted
## Genvägar: breda kullerstensgränder som viker av från kustvägen in mellan husen på höger
## sida och ansluter tillbaka längre fram. En gränd sträcker sig över två vägbitar, så att
## svängarna ut och in blir långa och mjuka och mitten är en lång rak sträcka med en backe
## upp till ett krön som ger ett litet hopp. Kanterna styr bara emot – man kan hålla hög fart
## utan att riskera en vurpa.
##
## Allt beskrivs i vägens koordinater (sträcka s, sidoläge lat, höjd över vägytan), så att
## vägbitarna (bygger den), spelaren (åker i den) och kameran delar exakt samma form.
## index = vägbiten där gränden börjar; den fortsätter in i index + 1.

const CHUNK := 60.0
const FIRST_CHUNK := 3          ## Första gränden (ca 190 m in).
const LAST_CHUNK := 17          ## Sista möjliga start (gränden slutar före byn).
const FORK := 10.0              ## Där gränden viker av, meter in i första vägbiten.
const MERGE := 110.0            ## Där den ansluter igen (i andra vägbiten).
const TURN := 26.0              ## Svängen ut (och in) – lång och mjuk.
const MOUTH_LAT := 1.25         ## Grändens mitt där den börjar (högra körfältet).
const OUT_LAT := 12.5           ## Grändens mitt inne mellan husen.
const HALF := 2.2               ## Halva bredden (gränden är 4,4 m, vägen 5 m).
const BASE_H := 0.55            ## Gårdsplanens höjd över vägytan inne bland husen.
const ENTER_LAT := 0.35         ## Ligg på högra halvan av vägen vid öppningen så svänger du in.
# Krönet: en jämn backe upp, en tydlig kant som kastar upp brädan lite, en mjuk backe ner.
const KICK_START := 50.0
const KICK_TOP := 62.0
const KICK_END := 74.0
const KICK_H := 0.9

const COURSE := preload("res://scripts/course.gd")

static var _plan: Dictionary = {}     # index -> true
static var _plan_level := ""          # banan planen gäller (alpvägen har inga gränder)


static func _ensure() -> void:
	if _plan_level == COURSE.LEVEL:
		return
	_plan_level = COURSE.LEVEL
	_plan.clear()
	if not COURSE.ALLEYS:
		return
	# Var 4:e eller 5:e vägbit (varje gränd tar två).
	var idx := FIRST_CHUNK
	while idx <= LAST_CHUNK:
		_plan[idx] = true
		idx += 4 + (absi(hash(idx * 31 + 7)) % 2)


static func indices() -> Array:
	_ensure()
	return _plan.keys()


## Gränden som går genom vägbiten chunk (den börjar i chunk eller chunk - 1), eller -1.
static func covering(chunk: int) -> int:
	_ensure()
	if _plan.has(chunk):
		return chunk
	if _plan.has(chunk - 1):
		return chunk - 1
	return -1


## Gränden som sträckan s ligger i (dess startindex), eller -1.
static func at(s: float) -> int:
	return covering(int(floor(s / CHUNK)))


static func start_s(index: int) -> float:
	return index * CHUNK + FORK


static func end_s(index: int) -> float:
	return index * CHUNK + MERGE


## Hur långt ut gränden har svängt (0 = vid vägen, 1 = inne bland husen), a = meter från index*CHUNK.
static func _m(a: float) -> float:
	return minf(smoothstep(FORK, FORK + TURN, a), 1.0 - smoothstep(MERGE - TURN, MERGE, a))


## Grändens mittlinje (sidoläge) vid sträckan s.
static func center(index: int, s: float) -> float:
	return lerpf(MOUTH_LAT, OUT_LAT, _m(s - index * CHUNK))


## Mittlinjens lutning d(lat)/ds – hur snett gränden går relativt vägen.
static func center_slope(index: int, s: float) -> float:
	return (center(index, s + 0.25) - center(index, s - 0.25)) / 0.5


## Halva bredden mätt i vägens sidled: där gränden går snett behöver den vara bredare i sidled
## för att vara lika bred vinkelrätt mot sin egen riktning.
static func half(index: int, s: float) -> float:
	var k := center_slope(index, s)
	return HALF * sqrt(1.0 + k * k)


## Markhöjd i gränden (över vägytan): gårdsplanen plus krönet.
static func ground(index: int, s: float) -> float:
	var a := s - index * CHUNK
	if a <= FORK or a >= MERGE:
		return 0.0
	return BASE_H * smoothstep(0.0, 0.25, _m(a)) + kicker(a)


## Backen upp (allt brantare, ca 9° vid kanten), sedan en mjuk backe ner till gårdsplanen.
static func kicker(a: float) -> float:
	if a <= KICK_START or a >= KICK_END:
		return 0.0
	if a <= KICK_TOP:
		var u := (a - KICK_START) / (KICK_TOP - KICK_START)
		return KICK_H * u * u
	var w := (a - KICK_TOP) / (KICK_END - KICK_TOP)
	return KICK_H * 0.5 * (1.0 + cos(PI * w))


static func ground_slope(index: int, s: float) -> float:
	return (ground(index, s + 0.2) - ground(index, s - 0.2)) / 0.4


## Dekor längs kanterna (inte i vägen): blomkrukor och en sovande katt.
## {s, off (sidled från mitten, utanför åkytan), kind, yaw}.
static func decorations(index: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(index * 6151 + 3)
	var out := []
	var a := FORK + TURN + 2.0
	var cat_at := rng.randf_range(FORK + TURN + 6.0, MERGE - TURN - 6.0)
	var side := 1.0
	while a < MERGE - TURN - 2.0:
		if a > KICK_START - 1.5 and a < KICK_END + 1.5:   # inte bredvid krönet
			a += 2.0
			continue
		var kind := "pot"
		if absf(a - cat_at) < 3.5:
			kind = "cat"
			cat_at = -100.0
		out.append({"s": index * CHUNK + a, "off": side * (HALF + 0.75), "kind": kind, "yaw": rng.randf_range(0.0, TAU)})
		side = -side if rng.randf() < 0.6 else side
		a += rng.randf_range(3.5, 7.0)
	return out


## Sant om punkten (s, lat) ligger i grändens korridor (med marginal) – för hus, buskar och gräs.
static func in_corridor(index: int, s: float, lat: float, margin := 0.6) -> bool:
	var a := s - index * CHUNK
	if a < FORK - 1.0 or a > MERGE + 1.0:
		return false
	return absf(lat - center(index, s)) < half(index, s) + margin


## Gårdsplanens andel (0..1) vid sträckan s: backen till höger planas ut där gränden går.
static func yard(index: int, s: float) -> float:
	var a := s - index * CHUNK
	return smoothstep(FORK - 6.0, FORK - 1.0, a) * (1.0 - smoothstep(MERGE + 1.0, MERGE + 6.0, a))
