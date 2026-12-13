extends Camera3D
## Kamera nära bakom och strax ovanför spelaren, vinklad nedåt längs den branta vägen så att man ser
## brädan i förgrunden, den slingrande vägen nedanför och kustbukten långt där nere.
## Följer vägens kurvor mjukt.

@export var target_path: NodePath
@export var road_path: NodePath
@export var back := 2.7               ## Hur långt bakom (längs vägen) kameran hänger.
@export var height := 2.6             ## Höjd över vägen bakom spelaren.
@export var side := 0.3               ## Lite åt höger (landsidan), så havet fyller vänster del.
@export var look_ahead := 18.0        ## Titta på vägen så här långt fram...
@export var look_height := -1.6       ## ...och lite under den, för en tydlig nedåtvinkel.
@export var follow_speed := 4.5
@export var look_speed := 3.5
@export var base_fov := 62.0
@export var fast_fov := 68.0
@export var turn_roll := 0.04         ## Lätt krängning i svängar (radianer).
@export var hover_fov := 58.0         ## Startskärmens svävande vy.

## 1 = startskärmens svävande vy över kusten, 0 = följer spelaren. Tweenas av Game.
var intro_weight := 0.0

var _target: Node3D
var _road: Node
var _look_point: Vector3
var _roll := 0.0
var _pos: Vector3
var _hover_time := 0.0
var _shake := 0.0
var _shake_t := 0.0
var _crash_cam := false
## Målgången: kameran kretsar runt åkaren medan den flyger ut över vattnet.
var _orbit := false
var _orbit_a := 0.0
var _orbit_t := 0.0
var _orbit_center := Vector3.ZERO
@export var orbit_radius := 4.6
@export var orbit_height := 1.3
@export var orbit_speed := 1.25        ## Radianer per verklig sekund (oberoende av slowmotion).

const GROUND_LAYER := 1 << 5
const ALLEY := preload("res://scripts/alley.gd")
var _lift := 0.0
var _fov := 62.0
## 0 = liggande skärm, 1 = smal stående mobilskärm. På den smala skärmen hänger kameran
## närmare och lägre bakom åkaren och tittar mer nedåt, så att åkaren syns stort i nederkanten.
var _pf := 0.0
## Vägens mittlinje vid åkaren förra bilden: kameran flyttas med åkaren innan den mjukas mot sin plats,
## så att den inte släpar efter (och åkaren krymper) när farten ökar.
var _last_tp := Vector3.ZERO
var _dip := 0.0
var _dip_v := 0.0


const PORTRAIT_BACK := 0.3
const PORTRAIT_RAISE := -0.3
const PORTRAIT_FOV := 0.12    # synfältet i höjdled växer med så här stor andel på smal skärm
const PORTRAIT_LOOK := 1.1    # tittpunkten sänks så här mycket på smal skärm
const KEEP_MARGIN := 0.7      # åkaren hålls inom så här stor del av halva bildbredden...
const KEEP_MARGIN_V := 0.82   # ...och av halva bildhöjden (nederkanten har knapparna)


## Punkten på vägens mittlinje där åkaren är (utan hopphöjd och sidled, som mjukas för sig).
func _anchor() -> Vector3:
	return _road.world_point(_target.get("distance"), 0.0, 0.0)


func _back() -> float:
	return back + PORTRAIT_BACK * _pf


func _process(_delta: float) -> void:
	var vs := get_viewport().get_visible_rect().size
	var aspect := vs.x / maxf(vs.y, 1.0)
	# 16:9 och bredare = 0; från kvadratiskt och smalare (9:19,5 ≈ 0,46) = 1.
	_pf = clampf(inverse_lerp(1.25, 0.55, aspect), 0.0, 1.0)
	fov = minf(_fov * (1.0 + PORTRAIT_FOV * _pf), 120.0)


func _ready() -> void:
	_fov = base_fov
	_target = get_node(target_path)
	if _target.has_signal("impact"):
		_target.connect("impact", func(_p: Vector3, strength: float): shake(strength))
	if _target.has_signal("landed"):
		_target.connect("landed", _on_landed)
	_road = get_node(road_path)
	_snap()


func _desired() -> Array:
	var s: float = _target.get("distance")
	var lat: float = _target.get("lateral")
	# I tuck sjunker kameran lite och hänger närmare – känns snabbare och mer fokuserat.
	var tk: float = _target.get("tuck_amount")
	var pos_lat := lat * (0.75 + 0.2 * _pf) + side * (1.0 - _pf)
	var look_lat := lat * 0.4
	var idx = _target.get("alley_idx")
	if idx != null and int(idx) >= 0:
		# I gränden: häng efter längs gränden och titta längs den.
		var off: float = _target.get("alley_off")
		pos_lat = ALLEY.center(idx, s - _back()) + off * 0.75 + side * 0.5 * (1.0 - _pf)
		look_lat = ALLEY.center(idx, s + look_ahead * 0.6) + off * 0.4
	var lift := _lift + _dip
	var pos: Vector3 = _road.world_point(s - _back() + 0.35 * tk, pos_lat, height + PORTRAIT_RAISE * _pf - 0.45 * tk + lift)
	var look: Vector3 = _road.world_point(s + look_ahead, look_lat, look_height + PORTRAIT_LOOK * _pf + _lift * 0.8)
	return [pos, look]


## Kameran lyfter med marken (kullarna i gränden) och lite med hoppen; landningar ger en kort dipp.
func _update_lift(delta: float) -> void:
	var g = _target.get("ground_height")
	var air: float = _target.get("air_height")
	var want := 0.0
	if g != null:
		want = float(g) + maxf(air - float(g), 0.0) * 0.45
	_lift = lerpf(_lift, want, 1.0 - exp(-4.0 * delta))
	_dip_v += (-_dip * 70.0 - _dip_v * 9.0) * delta
	_dip += _dip_v * delta


func _on_landed(impact: float) -> void:
	_dip_v -= 0.55 + impact * 0.65
	if impact > 1.0:
		shake((impact - 1.0) * 0.35)


## Kort, subtil skakning (0..1) – t.ex. när hon slår i asfalten.
func shake(strength: float) -> void:
	_shake = maxf(_shake, clampf(strength, 0.0, 1.0))


## Börja kretsa runt åkaren (anropas av FinishLine när rampen kastar ut hen).
func start_orbit(target: Node3D = null) -> void:
	if target:
		_target = target
	_orbit = true
	_orbit_t = 0.0
	_orbit_center = _target.global_position
	var off := global_position - _orbit_center
	_orbit_a = atan2(off.x, off.z)


func _physics_process(delta: float) -> void:
	if _orbit:
		_update_orbit(delta)
		return
	var tp := _anchor()
	var moved := tp - _last_tp
	_last_tp = tp
	if _target.get("ragdoll_active"):
		_follow_ragdoll(delta)
		return
	_update_lift(delta)
	var d := _desired()
	# Flytta med åkaren först; mjukningen tar då bara hand om svängar och höjdändringar.
	if moved.length() < 5.0:
		_pos += moved
		_look_point += moved
	var t := 1.0 - exp(-follow_speed * delta)
	var tl := 1.0 - exp(-look_speed * delta)
	_pos = _pos.lerp(d[0], t)
	_look_point = _look_point.lerp(d[1], tl)
	_keep_in_frame()
	var follow := Transform3D(Basis(), _pos).looking_at(_look_point)

	var turn: float = _target.get("turn_amount")
	_roll = lerpf(_roll, -turn * turn_roll, tl)
	follow.basis = follow.basis * Basis(Vector3.FORWARD, _roll)

	var speed_t := inverse_lerp(_target.get("start_speed"), _target.get("max_speed"), _target.get("forward_speed"))
	var follow_fov := lerpf(base_fov, fast_fov, clampf(speed_t, 0.0, 1.3))

	if intro_weight > 0.001:
		_hover_time += delta
		var w := intro_weight
		global_transform = follow.interpolate_with(_hover(), w)
		_fov = lerpf(follow_fov, hover_fov, w)
	else:
		global_transform = follow
		_fov = lerpf(_fov, follow_fov, t)


## Mjukningen släpar efter i skarpa svängar, och på en smal stående skärm är bilden bara
## någon meter bred där åkaren är. Hamnar åkaren för långt ut åt sidan (eller upp/ner, som
## över grändernas kullar) flyttas kameran och punkten den tittar på tills hen är innanför igen.
func _keep_in_frame() -> void:
	var xf := Transform3D(Basis(), _pos).looking_at(_look_point)
	var vs := get_viewport().get_visible_rect().size
	var aspect := vs.x / maxf(vs.y, 1.0)
	var half_h := atan(tan(deg_to_rad(fov) * 0.5) * aspect)     # halva synfältet i sidled
	var limit := tan(half_h * KEEP_MARGIN)
	var limit_v := tan(deg_to_rad(fov) * 0.5 * KEEP_MARGIN_V)
	for h: float in [0.2, 1.4]:                                  # fötterna och huvudet
		var q: Vector3 = xf.affine_inverse() * (_target.global_position + Vector3.UP * h)
		var depth := -q.z
		if depth < 0.5:
			continue
		var shift := Vector3.ZERO
		var over := absf(q.x) - limit * depth
		if over > 0.0:
			shift += xf.basis.x * signf(q.x) * over
		var over_v := absf(q.y) - limit_v * depth
		if over_v > 0.0:
			shift += xf.basis.y * signf(q.y) * over_v
		if shift != Vector3.ZERO:
			_pos += shift
			_look_point += shift
			xf.origin = _pos


## Efter en vurpa: följ kroppen mjukt bakifrån-snett när hon tumlar framåt, utan att gå
## igenom marken eller muren, med en kort skakning vid smällen.
func _follow_ragdoll(delta: float) -> void:
	var f: Vector3 = _target.get_node("Visual/Rider/Character").call("ragdoll_focus")
	var dir: Vector3 = _target.get("crash_dir")
	dir = Vector3(dir.x, 0.0, dir.z).normalized()
	var right := dir.cross(Vector3.UP).normalized()
	if not _crash_cam:
		_crash_cam = true
	var want := f - dir * 3.4 + right * 1.0 + Vector3.UP * 1.7
	var space := get_world_3d().direct_space_state
	# Inte genom muren/marken mellan kroppen och kameran.
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(f + Vector3.UP * 0.4, want, GROUND_LAYER))
	if not hit.is_empty():
		want = (hit["position"] as Vector3) + (hit["normal"] as Vector3) * 0.3
	# Alltid en bit över marken under kameran.
	var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(want + Vector3.UP * 4.0, want - Vector3.UP * 6.0, GROUND_LAYER))
	if not down.is_empty():
		want.y = maxf(want.y, (down["position"] as Vector3).y + 0.8)
	_pos = _pos.lerp(want, 1.0 - exp(-2.6 * delta))
	_look_point = _look_point.lerp(f + Vector3.UP * 0.25, 1.0 - exp(-5.0 * delta))
	var xf := Transform3D(Basis(), _pos).looking_at(_look_point)
	_roll = lerpf(_roll, 0.0, 1.0 - exp(-3.0 * delta))
	# Skak: snabbt avklingande, små förskjutningar och en aning roll.
	_shake_t += delta
	_shake *= exp(-6.5 * delta)
	if _shake > 0.002:
		var a := _shake * _shake
		xf.origin += xf.basis * Vector3(sin(_shake_t * 53.0), sin(_shake_t * 61.0 + 1.3), 0.0) * a * 0.09
		xf.basis = xf.basis * Basis(Vector3.FORWARD, sin(_shake_t * 41.0 + 0.7) * a * 0.025)
	global_transform = xf
	_fov = lerpf(_fov, base_fov - 4.0, 1.0 - exp(-2.0 * delta))


## Kretsar runt åkaren i verklig tid: delta delas med Engine.time_scale, så att kamerans
## rörelse är lika snabb på skärmen fast världen går i slowmotion.
func _update_orbit(delta: float) -> void:
	var real := delta / maxf(Engine.time_scale, 0.01)
	_orbit_t += real
	var in_water: bool = _target.get("in_water")
	# Kretsa snabbt i början och sakta in, så att den sista bilden blir en lugn sidovy.
	_orbit_a += orbit_speed * real * lerpf(1.0, 0.25, smoothstep(1.5, 3.5, _orbit_t))
	var p := _target.global_position
	# Mitten följer åkaren, men sjunker inte ner i vattnet med hen.
	var c := Vector3(p.x, maxf(p.y, _orbit_center.y - 1.6) + 0.9, p.z)
	_orbit_center = _orbit_center.lerp(c, 1.0 - exp(-8.0 * real))
	var r := orbit_radius + (1.8 if in_water else 0.0) * smoothstep(0.0, 1.5, _orbit_t - 1.0)
	var want := _orbit_center + Vector3(sin(_orbit_a) * r, orbit_height + (0.8 if in_water else 0.0), cos(_orbit_a) * r)
	_pos = _pos.lerp(want, 1.0 - exp(-6.0 * real))
	_look_point = _look_point.lerp(_orbit_center, 1.0 - exp(-10.0 * real))
	global_transform = Transform3D(Basis(), _pos).looking_at(_look_point)
	_fov = lerpf(_fov, base_fov - 6.0, 1.0 - exp(-2.0 * real))


## Lugn, svävande vy högt över kustvägen ut mot havet och bukten. Driver sakta fram och tillbaka.
func _hover() -> Transform3D:
	var s: float = _target.get("distance")
	var h := _hover_time
	var pos: Vector3 = _road.world_point(s - 7.0 + 2.5 * sin(h * 0.06), -5.5 + 1.5 * sin(h * 0.045), 4.8 + 0.8 * sin(h * 0.08))
	var look: Vector3 = _road.world_point(s + 140.0 + 12.0 * sin(h * 0.05), -38.0 + 8.0 * sin(h * 0.035), -6.0)
	return Transform3D(Basis(), pos).looking_at(look)


## Anropas av vägen när världen flyttas tillbaka mot origo.
func shift_origin(shift: Vector3) -> void:
	global_position -= shift
	_pos -= shift
	_look_point -= shift
	_last_tp -= shift
	reset_physics_interpolation()


func _snap() -> void:
	var d := _desired()
	global_position = d[0]
	_pos = d[0]
	_look_point = d[1]
	_last_tp = _anchor()
	look_at(_look_point)
	_fov = base_fov
	reset_physics_interpolation()
