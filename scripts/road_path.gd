extends RefCounted
## Vägens mittlinje: en brant nedförsbacke med mjuka S-kurvor som planar ut mot slutet och
## rätas ut mot bryggan/målet (banans värden i course.gd).
## s = sträcka längs vägen (meter). Allt räknas i 64-bitars flyttal och görs om till
## Vector3 relativt ett origo, så precisionen håller även efter många kilometer.

const COURSE := preload("res://scripts/course.gd")
const STEP := 0.5         ## Integrationssteg (meter).
const S_MIN := -400.0     ## Första sträckan vi kan fråga efter (bakom start).

## Lutningen vid start (bakåtkompatibelt – använd slope_at(s) där vägen planar ut).
var slope := deg_to_rad(COURSE.MOUNTAIN_SLOPE)
var _x := PackedFloat64Array()
var _y := PackedFloat64Array()
var _z := PackedFloat64Array()
var _sea_y := NAN


## Lutningen (radianer) vid sträckan s.
static func slope_at(s: float) -> float:
	return deg_to_rad(COURSE.slope_deg(s))


## Sträckan "som kurvorna ser den": följer s fram till STRAIGHT_S och planar sedan mjukt ut,
## så att kurshållningen fryser och vägen går rakt ut på bryggan.
static func _g(s: float) -> float:
	if s <= COURSE.STRAIGHT_S:
		return s
	return COURSE.STRAIGHT_S + COURSE.STRAIGHT_LEN * (1.0 - exp(-(s - COURSE.STRAIGHT_S) / COURSE.STRAIGHT_LEN))


static func _g_prime(s: float) -> float:
	return 1.0 if s <= COURSE.STRAIGHT_S else exp(-(s - COURSE.STRAIGHT_S) / COURSE.STRAIGHT_LEN)


## Kurshållning: summan av tre långsamma vågor ger organiska S-kurvor (radie >= ~40 m).
## Vågorna (amplitud, våglängd, fas) är banans egna (course.gd: HEADING_WAVES).
## Riktning framåt = (sin θ, 0, -cos θ); θ > 0 svänger åt höger.
static func heading(s: float) -> float:
	var g := _g(s)
	var th := 0.0
	for w in COURSE.HEADING_WAVES:
		th += w[0] * sin(TAU * g / w[1] + w[2])
	return th


## Kurvatur dθ/ds (positiv = högersväng).
static func curvature(s: float) -> float:
	var g := _g(s)
	var k := 0.0
	for w in COURSE.HEADING_WAVES:
		k += w[0] * TAU / w[1] * cos(TAU * g / w[1] + w[2])
	return k * _g_prime(s)


func _ensure(s: float) -> void:
	if _x.is_empty():
		_x.append(0.0)
		_y.append(-S_MIN * sin(slope))   # så att s = 0 ligger på y = 0
		_z.append(0.0)
	var need := int(ceil((s - S_MIN) / STEP)) + 2
	while _x.size() < need:
		var i := _x.size() - 1
		var sm := S_MIN + (i + 0.5) * STEP
		var th := heading(sm)
		var sl := slope_at(sm)
		var h := cos(sl) * STEP
		_x.append(_x[i] + sin(th) * h)
		_y.append(_y[i] - sin(sl) * STEP)
		_z.append(_z[i] - cos(th) * h)


## Absolut position (x, y, z) i 64-bitars precision.
func pos64(s: float) -> PackedFloat64Array:
	s = maxf(s, S_MIN)
	_ensure(s)
	var f := (s - S_MIN) / STEP
	var i := int(floor(f))
	var t := f - i
	var x := lerpf(_x[i], _x[i + 1], t)
	var y := lerpf(_y[i], _y[i + 1], t)
	var z := lerpf(_z[i], _z[i + 1], t)
	return PackedFloat64Array([x, y, z])


## Havsytans absoluta höjd (samma koordinater som pos64): PIER_H under bryggdäcket.
func sea_y() -> float:
	if is_nan(_sea_y):
		_sea_y = pos64(COURSE.PIER_S)[1] - COURSE.PIER_H
	return _sea_y


## Hur långt ovanför havsytan vägen ligger vid sträckan s.
func sea_depth(s: float) -> float:
	return pos64(s)[1] - sea_y()


## Position relativt ett origo (från pos64) som vanlig Vector3.
func local(s: float, origin: PackedFloat64Array) -> Vector3:
	var p := pos64(s)
	return Vector3(p[0] - origin[0], p[1] - origin[1], p[2] - origin[2])


## Horisontell riktning framåt.
static func forward_flat(s: float) -> Vector3:
	var th := heading(s)
	return Vector3(sin(th), 0.0, -cos(th))


## Horisontell riktning åt höger (vinkelrätt mot vägen).
static func right(s: float) -> Vector3:
	var th := heading(s)
	return Vector3(cos(th), 0.0, sin(th))


## Riktning längs vägen inklusive lutningen.
func tangent(s: float) -> Vector3:
	var sl := slope_at(s)
	return (forward_flat(s) * cos(sl) + Vector3.DOWN * sin(sl)).normalized()
