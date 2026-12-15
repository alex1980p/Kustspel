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
# Formen per bana: kustens värden här, alpvägens sätts i _ensure() (statiska variabler, så att
# samma spelar-, kamera-, hinder- och lykt-kod fungerar för båda – som course.gd).
static var FIRST_CHUNK := 3          ## Första gränden (ca 190 m in).
static var LAST_CHUNK := 17          ## Sista möjliga start (gränden slutar före byn).
static var FORK := 10.0              ## Där gränden viker av, meter in i första vägbiten.
static var MERGE := 110.0            ## Där den ansluter igen (i andra vägbiten).
static var TURN := 26.0              ## Svängen ut (och in) – lång och mjuk.
static var MOUTH_LAT := 1.25         ## Grändens mitt där den börjar (högra körfältet).
static var OUT_LAT := 12.5           ## Grändens mitt inne mellan husen.
static var HALF := 2.2               ## Halva bredden (gränden är 4,4 m, vägen 5 m).
static var BASE_H := 0.55            ## Gårdsplanens höjd över vägytan inne bland husen.
static var ENTER_LAT := 0.35         ## Ligg på högra halvan av vägen vid öppningen så svänger du in.
# Krönet: en jämn backe upp, en tydlig kant som kastar upp brädan lite, en mjuk backe ner.
static var KICK_START := 50.0
static var KICK_TOP := 62.0
static var KICK_END := 74.0
static var KICK_H := 0.9
## Alpvägen ("Betesvägen"): en grusväg ut i betet till höger som slingrar sig (WIGGLE m åt
## sidorna), klättrar med ängen och går över en rundad kulle – fallet efter krönet är brantare
## än en kastbana i fart, så man flyger. Sedan nedför tillbaka till vägen.
static var WIGGLE := 0.0
const PASTURE := {"FIRST_CHUNK": 3, "LAST_CHUNK": 21, "FORK": 8.0, "MERGE": 112.0, "TURN": 24.0,
	"MOUTH_LAT": 1.25, "OUT_LAT": 10.0, "HALF": 2.0, "BASE_H": 1.2, "ENTER_LAT": 0.35,
	"KICK_START": 54.0, "KICK_TOP": 70.0, "KICK_END": 76.0, "KICK_H": 1.5, "WIGGLE": 1.6}
const HARBOR := {"FIRST_CHUNK": 3, "LAST_CHUNK": 17, "FORK": 10.0, "MERGE": 110.0, "TURN": 26.0,
	"MOUTH_LAT": 1.25, "OUT_LAT": 12.5, "HALF": 2.2, "BASE_H": 0.55, "ENTER_LAT": 0.35,
	"KICK_START": 50.0, "KICK_TOP": 62.0, "KICK_END": 74.0, "KICK_H": 0.9, "WIGGLE": 0.0}

const COURSE := preload("res://scripts/course.gd")

static var _plan: Dictionary = {}     # index -> true
static var _plan_level := ""          # banan planen och formen gäller


static func _ensure() -> void:
	if _plan_level == COURSE.LEVEL:
		return
	_plan_level = COURSE.LEVEL
	_plan.clear()
	var alpine := COURSE.LEVEL == "alpine"
	var shape: Dictionary = PASTURE if alpine else HARBOR
	FIRST_CHUNK = shape["FIRST_CHUNK"]
	LAST_CHUNK = shape["LAST_CHUNK"]
	FORK = shape["FORK"]
	MERGE = shape["MERGE"]
	TURN = shape["TURN"]
	MOUTH_LAT = shape["MOUTH_LAT"]
	OUT_LAT = shape["OUT_LAT"]
	HALF = shape["HALF"]
	BASE_H = shape["BASE_H"]
	ENTER_LAT = shape["ENTER_LAT"]
	KICK_START = shape["KICK_START"]
	KICK_TOP = shape["KICK_TOP"]
	KICK_END = shape["KICK_END"]
	KICK_H = shape["KICK_H"]
	WIGGLE = shape["WIGGLE"]
	if not COURSE.ALLEYS:
		return
	if alpine:
		_plan_pasture()
		return
	# Var 4:e eller 5:e vägbit (varje gränd tar två).
	var idx := FIRST_CHUNK
	while idx <= LAST_CHUNK:
		_plan[idx] = true
		idx += 4 + (absi(hash(idx * 31 + 7)) % 2)


## Alpvägen: var 5:e–6:e vägbit, men inte där en checkpoint ligger (porten står på vägen) och
## inte där vägen svänger skarpt åt höger (då trycks bergsidans terräng ihop över betet).
static func _plan_pasture() -> void:
	var road_path := preload("res://scripts/road_path.gd")
	var idx := FIRST_CHUNK
	while idx <= LAST_CHUNK:
		var a := idx * CHUNK - 20.0
		var b := idx * CHUNK + MERGE + 20.0
		var ok := true
		for c: float in COURSE.CHECKPOINTS:
			if c > a and c < b:
				ok = false
		var s := a
		while ok and s < b:
			if road_path.curvature(s) > 1.0 / 40.0:   # skarpare högersväng: terrängen trycks ihop
				ok = false
			s += 5.0
		if ok:
			_plan[idx] = true
			idx += 5 + (absi(hash(idx * 31 + 7)) % 2)
		else:
			idx += 1


static func indices() -> Array:
	_ensure()
	_ensure()
	return _plan.keys()


## Gränden som går genom vägbiten chunk (den börjar i chunk eller chunk - 1), eller -1.
static func covering(chunk: int) -> int:
	_ensure()
	_ensure()
	if _plan.has(chunk):
		return chunk
	if _plan.has(chunk - 1):
		return chunk - 1
	return -1


## Gränden som sträckan s ligger i (dess startindex), eller -1.
static func at(s: float) -> int:
	_ensure()
	return covering(int(floor(s / CHUNK)))


static func start_s(index: int) -> float:
	_ensure()
	return index * CHUNK + FORK


static func end_s(index: int) -> float:
	_ensure()
	return index * CHUNK + MERGE


## Hur långt ut gränden har svängt (0 = vid vägen, 1 = inne bland husen), a = meter från index*CHUNK.
static func _m(a: float) -> float:
	_ensure()
	return minf(smoothstep(FORK, FORK + TURN, a), 1.0 - smoothstep(MERGE - TURN, MERGE, a))


## Grändens mittlinje (sidoläge) vid sträckan s.
static func center(index: int, s: float) -> float:
	_ensure()
	var a := s - index * CHUNK
	var c := lerpf(MOUTH_LAT, OUT_LAT, _m(a))
	if WIGGLE > 0.0:
		# Betesvägen slingrar sig ute på ängen (inte i svängarna ut och in).
		var w := smoothstep(FORK + TURN - 4.0, FORK + TURN + 8.0, a) * (1.0 - smoothstep(MERGE - TURN - 8.0, MERGE - TURN + 4.0, a))
		c += WIGGLE * sin(TAU * (a - FORK - TURN) / 60.0) * w
	return c


## Mittlinjens lutning d(lat)/ds – hur snett gränden går relativt vägen.
static func center_slope(index: int, s: float) -> float:
	_ensure()
	return (center(index, s + 0.25) - center(index, s - 0.25)) / 0.5


## Halva bredden mätt i vägens sidled: där gränden går snett behöver den vara bredare i sidled
## för att vara lika bred vinkelrätt mot sin egen riktning.
static func half(index: int, s: float) -> float:
	_ensure()
	var k := center_slope(index, s)
	return HALF * sqrt(1.0 + k * k)


## Markhöjd i gränden (över vägytan): gårdsplanen plus krönet.
static func ground(index: int, s: float) -> float:
	_ensure()
	var a := s - index * CHUNK
	if a <= FORK or a >= MERGE:
		return 0.0
	if WIGGLE > 0.0:
		return BASE_H * smoothstep(0.0, 0.7, _m(a)) + kicker(a)     # klättrar med ängen
	return BASE_H * smoothstep(0.0, 0.25, _m(a)) + kicker(a)


## Backen upp (allt brantare, ca 9° vid kanten), sedan en mjuk backe ner till gårdsplanen.
static func kicker(a: float) -> float:
	_ensure()
	if a <= KICK_START or a >= KICK_END:
		return 0.0
	if WIGGLE > 0.0:
		# Kullen: mjukt upp, rundat krön, brant fall (flyger i fart).
		if a <= KICK_TOP:
			return KICK_H * (0.5 - 0.5 * cos(PI * (a - KICK_START) / (KICK_TOP - KICK_START)))
		return KICK_H * (0.5 + 0.5 * cos(PI * (a - KICK_TOP) / (KICK_END - KICK_TOP)))
	if a <= KICK_TOP:
		var u := (a - KICK_START) / (KICK_TOP - KICK_START)
		return KICK_H * u * u
	var w := (a - KICK_TOP) / (KICK_END - KICK_TOP)
	return KICK_H * 0.5 * (1.0 + cos(PI * w))


static func ground_slope(index: int, s: float) -> float:
	_ensure()
	return (ground(index, s + 0.2) - ground(index, s - 0.2)) / 0.4


## Dekor längs kanterna (inte i vägen): blomkrukor och en sovande katt.
## {s, off (sidled från mitten, utanför åkytan), kind, yaw}.
static func decorations(index: int) -> Array:
	_ensure()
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
	_ensure()
	var a := s - index * CHUNK
	if a < FORK - 1.0 or a > MERGE + 1.0:
		return false
	return absf(lat - center(index, s)) < half(index, s) + margin


## Gårdsplanens andel (0..1) vid sträckan s: backen till höger planas ut där gränden går.
static func yard(index: int, s: float) -> float:
	_ensure()
	var a := s - index * CHUNK
	return smoothstep(FORK - 6.0, FORK - 1.0, a) * (1.0 - smoothstep(MERGE + 1.0, MERGE + 6.0, a))
