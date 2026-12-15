extends Node3D
## Hinder längs vägen – inget av dem får en att vurpa, och inget tar hela vägen:
##  * Hoppramper, lådor (funbox) och gap-hopp med höjd på ena halvan av vägen. Åk upp och flyg,
##    och gör trick i luften (mellanslag/E/Q). Man väljer själv – vägen bredvid är alltid fri.
##  * Vattenpölar (vägen och gränderna): farten sjunker mjukt ~25 % under en sekund, vatten stänker.
## Ramperna ger marken höjd via ground_at(), som spelaren läser i _ground_h().
##
## Alpvägen (COURSE.LEVEL == "alpine") har egna hinder, och reglerna för hur åkaren klarar dem
## finns i trickmodulen (alpine_tricks.gd):
##  * Grus och smältvatten i stället för pölar: utan manual tappar man fästet (farten sjunker
##    kraftigt, kombon bryts); i en manual glider man över (on_rough_ground()).
##  * Träramper vid vägarbeten (plankor, avspärrning, vedtrave). Genvägsrampen står på
##    kurvans insida i skarpa svängar (on_ramp_launch()).
##  * Korsande kor i några sektioner (cows.gd).

const RC := preload("res://scripts/road_chunk.gd")
const ALLEY := preload("res://scripts/alley.gd")
const COURSE := preload("res://scripts/course.gd")
const TOON := preload("res://shaders/toon.gdshader")
const PUDDLE_SHADER := preload("res://shaders/puddle.gdshader")
const SPLASH_SOUND := preload("res://audio/Water_splash.mp3")
const GRAVEL_SHADER := preload("res://shaders/gravel.gdshader")
const COWS := preload("res://scripts/cows.gd")

@export var road_path: NodePath
@export var player_path: NodePath
@export var game_path: NodePath
@export var spacing := Vector2(48.0, 90.0)   ## Meter mellan hindren på huvudvägen.
@export var ramp_share := 0.6                ## Andel ramper/lådor (resten är vattenpölar).
@export var puddle_slowdown := 0.25          ## Hur mycket av farten en pöl tar (under en sekund).
@export var big_air_time := 0.75             ## Så länge i luften (s) räknas som ett stort hopp.
@export_group("Alpvägen")
@export var alpine_ramp_share := 0.45        ## Andel träramper (resten är grus/smältvatten).
@export var gravel_share := 0.6              ## Andel grus av underlagen (resten smältvatten).
@export var shortcut_curvature := 1.0 / 75.0 ## Så skarp sväng (1/radie) för en genvägsramp.

const START_S := 90.0            ## Inga hinder i början av backen.
const BEVEL := 0.22             ## Mjuk kant i sidled (åker man in från sidan glider man upp).
const RAMP_COLORS := [Color(0.30, 0.62, 0.66), Color(0.93, 0.52, 0.42), Color(0.96, 0.78, 0.36),
		Color(0.45, 0.55, 0.82), Color(0.62, 0.78, 0.45)]

var _road: Node
var _player: Node3D
var _game: Node
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _next_s := START_S
var _prev_ps := 0.0
var _alleys_done := {}

var _puddles: Array = []   # {s, lat, k, L, W, alley, node, hit, kind, pass}
var _ramps: Array = []     # {kind, s, len, lat, W, parts: [[a0, a1, h0, h1, pow]], node}
var _air_t := -1.0         # tid i luften under pågående flygning
var _alpine := false
var _cows: Node            # cows.gd (bara på alpvägen)
var _pasture: Node         # pasture.gd: Betesvägarnas hinder (bara på alpvägen)
var _dust: Array[CPUParticles3D] = []
var _dust_i := 0

var _mats := {}
var _splash: Array[CPUParticles3D] = []
var _splash_i := 0
var _sound: AudioStreamPlayer
var _sound_tw: Tween


func _ready() -> void:
	add_to_group("origin_shift")
	add_to_group("ground_obstacles")
	_road = get_node(road_path)
	_player = get_node(player_path)
	_game = get_node_or_null(game_path)
	_rng.randomize()
	_alpine = COURSE.LEVEL == "alpine"
	for i in 3:
		_splash.append(_make_splash())
	if _alpine:
		for i in 2:
			_dust.append(_make_splash(Color(0.62, 0.55, 0.45, 0.8)))
		_cows = COWS.new()
		_cows.name = "Cows"
		_cows.setup(_road, _player, _game)
		add_child(_cows)
		_pasture = preload("res://scripts/pasture.gd").new()
		_pasture.name = "Pasture"
		_pasture.setup(_road, _player, _game)
		add_child(_pasture)
	_sound = AudioStreamPlayer.new()
	_sound.stream = SPLASH_SOUND
	_sound.bus = "Sfx" if AudioServer.get_bus_index("Sfx") >= 0 else "Master"
	add_child(_sound)
	_player.connect("took_off", _on_took_off)
	_player.connect("landed", _on_landed)


## Står en ko rakt fram (alpine_tricks.gd hoppar då högre)?
func cow_ahead(s: float, lat: float, dist: float) -> bool:
	return (_cows != null and _cows.cow_ahead(s, lat, dist)) \
			or (_pasture != null and _pasture.obstacle_ahead(s, lat, dist))


func _on_took_off() -> void:
	_air_t = 0.0
	if not _alpine:
		return
	var tricks = _player.get("alpine_tricks")
	if tricks == null:
		return
	# Vilken ramp lämnade åkaren? (genvägsrampen ger en riskfylld flygning över svängen)
	var ps: float = _road.player_s()
	var plat: float = _player.get("lateral")
	for r in _ramps:
		if ps > r["s"] - 0.5 and ps < r["s"] + r["len"] + 1.0 and absf(plat - _rlat(r, ps)) < r["W"] + 0.4:
			tricks.on_ramp_launch(r.get("shortcut", false))
			return
	tricks.on_ramp_launch(false)


func shift_origin(shift: Vector3) -> void:
	position -= shift
	for c in get_children():
		if c is Node3D:
			(c as Node3D).reset_physics_interpolation()


# ---------------------------------------------------------------- hjälp

func _pt(s: float, lat: float, h := 0.0) -> Vector3:
	return to_local(_road.world_point(s, lat, h))


func _toon(c: Color, emission := 0.0) -> ShaderMaterial:
	var key := "%s_%.2f" % [c.to_html(), emission]
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = TOON
		m.set_shader_parameter("albedo", c)
		m.set_shader_parameter("patch_color", c)
		m.set_shader_parameter("patch_amount", 0.0)
		m.set_shader_parameter("paint_strength", 0.03)
		m.set_shader_parameter("rim_strength", 0.22)
		if emission > 0.0:
			m.set_shader_parameter("emission_color", c)
			m.set_shader_parameter("emission_energy", emission)
		_mats[key] = m
	return _mats[key]


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, xf := Transform3D()) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _sphere(r: float, seg := 12) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = seg
	m.rings = maxi(seg >> 1, 4)
	return m


static func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 10
	m.rings = 3
	return m


static func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


## Vägens bas vid s (x = höger, y = upp, -z = framåt).
func _basis(s: float, lat := 0.0) -> Basis:
	var a := _pt(s - 0.5, lat)
	var b := _pt(s + 0.5, lat)
	var fwd := (b - a).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	return Basis(right, Vector3.UP, -fwd)


func _event(text: String, points := 0, breaks := false) -> void:
	if _game and _game.has_method("hazard_event"):
		_game.call("hazard_event", text, points, breaks)


# ---------------------------------------------------------------- uppdatering

func _physics_process(delta: float) -> void:
	if _road == null or _player == null:
		return
	_t += delta
	var ps: float = _road.player_s()
	if ps < _prev_ps - 50.0:
		_clear()
	_place_ahead(ps)
	var active: bool = _player.get("active") and not _player.get("is_crashed")
	_update_puddles(ps, active)
	if _air_t >= 0.0:
		_air_t += delta
	_prev_ps = ps


func _clear() -> void:
	for list in [_puddles, _ramps]:
		for e in list:
			(e["node"] as Node).queue_free()
		list.clear()
	if _cows:
		_cows.reset()
	if _pasture:
		_pasture.reset()
	_alleys_done.clear()
	_next_s = START_S


func _place_ahead(ps: float) -> void:
	while _next_s < ps + 230.0:
		_place_main(_next_s)
		_next_s += _rng.randf_range(spacing.x, spacing.y)
	# Grändens hinder läggs ut ett per bildruta (alla på en gång ger ett ryck på mobilen).
	for idx in ALLEY.indices():
		var part: int = _alleys_done.get(idx, 0)
		if part < 3 and ps > ALLEY.start_s(idx) - 160.0:
			if _alpine:
				_alleys_done[idx] = 3          # Betesvägen: färist, höbal och bom (pasture.gd)
				_pasture.place(idx)
				break
			_alleys_done[idx] = part + 1
			_place_alley(idx, part)
			break
	_cull(_puddles, ps)
	_cull(_ramps, ps)


func _cull(list: Array, ps: float) -> void:
	for i in range(list.size() - 1, -1, -1):
		if list[i]["s"] < ps - 30.0:
			(list[i]["node"] as Node).queue_free()
			list.remove_at(i)


## Ett hinder på huvudvägen vid s – inte vid grändernas öppningar, inte i byn.
func _place_main(s: float) -> void:
	if s > COURSE.VILLAGE_S - 40.0:
		return
	for idx in ALLEY.indices():
		var a0 := ALLEY.start_s(idx)
		var a1 := ALLEY.end_s(idx)
		if (s > a0 - 18.0 and s < a0 + 10.0) or (s > a1 - 10.0 and s < a1 + 18.0):
			return
	if _alpine:
		_place_alpine(s)
		return
	if _rng.randf() < ramp_share:
		var r := _rng.randf()
		_ramps.append(_new_ramp(s, "kicker" if r < 0.42 else ("funbox" if r < 0.75 else "gap")))
	else:
		var W := _rng.randf_range(0.55, 0.9)
		var L := _rng.randf_range(1.1, 1.9)
		var lat: float
		if _rng.randf() < 0.7:
			# Mot ena kanten – resten av vägen (minst ~3 m) är fri.
			lat = (1.0 if _rng.randf() < 0.5 else -1.0) * (RC.ROAD_HALF - W * 0.8)
		else:
			# Mitt i vägen men smal – fritt på båda sidor.
			W = minf(W, 0.7)
			lat = _rng.randf_range(-0.35, 0.35)
		_puddles.append(_new_puddle(s, lat, 0.0, L, W, -1))


## Alpvägen: träramp (genväg i skarpa svängar), grus eller smältvatten – aldrig där korna går.
func _place_alpine(s: float) -> void:
	if _cows and _cows.near_section(s, 25.0):
		return
	if s > COURSE.FINISH_S - 60.0:
		return
	# Skarp sväng strax fram: genvägsrampen på kurvans insida.
	var curv: float = _road.path.curvature(s + 8.0) if _road.get("path") else 0.0
	if absf(curv) > shortcut_curvature and _rng.randf() < 0.7:
		_ramps.append(_new_ramp(s, "kicker", -1, false, signf(curv)))
		return
	if _rng.randf() < alpine_ramp_share:
		_ramps.append(_new_ramp(s, "kicker" if _rng.randf() < 0.6 else "funbox"))
		return
	if _rng.randf() < gravel_share:
		# Grus: rasat ner från bergssidan – ett brett stråk från ena kanten (andra sidan fri).
		var W := _rng.randf_range(0.9, 1.4)
		var side := 1.0 if _rng.randf() < 0.6 else -1.0
		_puddles.append(_new_puddle(s, side * (RC.ROAD_HALF - W * 0.7), 0.0, _rng.randf_range(1.6, 2.6), W, -1, "grus"))
	else:
		# Smältvatten: en bäck som rinner tvärs över vägen från bergssidan (höger).
		var W := _rng.randf_range(1.2, 1.6)
		_puddles.append(_new_puddle(s, RC.ROAD_HALF - W * 0.75, _rng.randf_range(-0.25, 0.25),
				_rng.randf_range(0.7, 1.0), W, -1, "smältvatten"))


## För testerna: ett underlag eller en ramp precis där testet vill ha det.
func spawn_patch(s: float, lat: float, kind: String, L := 2.0, W := 1.2) -> void:
	_puddles.append(_new_puddle(s, lat, 0.0, L, W, -1, kind))


func spawn_ramp(s: float, kind: String, lat: float, shortcut_side := 0.0) -> void:
	var r := _new_ramp(s, kind, -1, false, shortcut_side)
	if shortcut_side == 0.0:
		r["lat"] = lat
		(r["node"] as Node).queue_free()
		r["node"] = _build_ramp(r, [])
	_ramps.append(r)


# ---------------------------------------------------------------- vattenpölar

## Ett av varje utseende, för shader-uppvärmningen på webben (anroparen frigör noderna).
func warmup_nodes() -> Array:
	var out := [_new_puddle(0.0, 0.0, 0.0, 1.0, 0.6, -1)["node"]]
	if _alpine:
		out.append(_new_puddle(0.0, 0.0, 0.0, 1.0, 0.6, -1, "grus")["node"])
		out.append(_new_puddle(0.0, 0.0, 0.0, 1.0, 0.6, -1, "smältvatten")["node"])
		out.append(_new_ramp(0.0, "kicker", -1, false, 1.0)["node"])
		out.append(_new_ramp(0.0, "funbox")["node"])
		out.append(_cows.warmup_node())
		return out
	for kind in ["kicker", "funbox", "gap"]:
		out.append(_new_ramp(0.0, kind)["node"])
	return out


func _new_puddle(s: float, lat: float, k: float, L: float, W: float, alley: int, kind := "pöl") -> Dictionary:
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var h0 := (ALLEY.ground(alley, s) if alley >= 0 else 0.0) + 0.014
	var center := _pt(s, lat, h0)
	mi.position = center
	var ph1 := _rng.randf_range(0.0, TAU)
	var ph2 := _rng.randf_range(0.0, TAU)
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	const N := 28
	# Ringar: mitten, vattenkant (helt vatten), vattnets ytterkant, blöt kant runt om.
	var rings := [[0.78, Color(0, 0, 0, 1)], [1.0, Color(1, 0, 0, 0)], [1.32, Color(0, 0, 0, 0)]]
	verts.append(Vector3.ZERO)
	cols.append(Color(0, 0, 0, 1))
	norms.append(Vector3.UP)
	for ring in rings:
		for i in N:
			var th := TAU * i / N
			var r := 1.0 + 0.16 * sin(3.0 * th + ph1) + 0.09 * sin(5.0 * th + ph2)
			var u: float = cos(th) * r * ring[0] * L
			var v: float = sin(th) * r * ring[0] * W
			var ss := s + u
			var hh := (ALLEY.ground(alley, ss) if alley >= 0 else 0.0) + 0.014
			verts.append(_pt(ss, lat + k * u + v, hh) - center)
			cols.append(ring[1])
			norms.append(Vector3.UP)
	for i in N:
		var j := (i + 1) % N
		idx.append_array([0, 1 + i, 1 + j])
		for r in 2:
			var a := 1 + r * N
			var b := 1 + (r + 1) * N
			idx.append_array([a + i, b + i, b + j, a + i, b + j, a + j])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if not _mats.has("puddle"):
		var m := ShaderMaterial.new()
		m.shader = PUDDLE_SHADER
		_mats["puddle"] = m
		var g := ShaderMaterial.new()
		g.shader = GRAVEL_SHADER
		_mats["grus"] = g
		var w := ShaderMaterial.new()      # smältvatten: klarare, turkos fjällvatten
		w.shader = PUDDLE_SHADER
		w.set_shader_parameter("water_color", Color(0.22, 0.42, 0.50))
		w.set_shader_parameter("sky_tint", Color(0.72, 0.88, 0.96))
		w.set_shader_parameter("wet_color", Color(0.24, 0.22, 0.21))
		w.set_shader_parameter("ripple", 0.06)
		_mats["smältvatten"] = w
	mesh.surface_set_material(0, _mats.get(kind, _mats["puddle"]))
	mi.mesh = mesh
	add_child(mi)
	return {"s": s, "lat": lat, "k": k, "L": L, "W": W, "alley": alley, "node": mi, "hit": false,
			"kind": kind, "pass": false}


func _update_puddles(ps: float, active: bool) -> void:
	if not active:
		return
	var plat: float = _player.get("lateral")
	var air: float = float(_player.get("air_height")) - float(_player.get("ground_height"))
	var aidx: int = _player.get("alley_idx")
	for p in _puddles:
		if p["hit"] or p["alley"] != aidx or absf(p["s"] - ps) > 3.0:
			continue
		var du: float = ps - p["s"]
		var dv: float = plat - (p["lat"] + p["k"] * du)
		var e := pow(du / (p["L"] * 0.95), 2.0) + pow(dv / (p["W"] * 0.95 + 0.15), 2.0)
		if p["kind"] != "pöl":
			if e < 1.0 and air < 0.15:
				_rough(p, ps, plat)
			continue
		if e < 1.0 and air < 0.15:
			p["hit"] = true
			_player.call("soft_slowdown", puddle_slowdown, 1.0)
			_splash_at(ps, plat)
			get_tree().create_timer(0.22, false).timeout.connect(func():
				if is_instance_valid(_player):
					_splash_at(_road.player_s(), _player.get("lateral"), 0.6))


## Alpvägen: åkaren rullar på grus/smältvatten. Trickmodulen avgör (manual = glider över).
## Släpper man manualen mitt på gruset tappar man fästet där.
func _rough(p: Dictionary, ps: float, plat: float) -> void:
	var tricks = _player.get("alpine_tricks")
	if tricks == null:
		return
	if p["pass"] and tricks.is_manual():
		return
	if tricks.on_rough_ground(p["kind"]):
		if not p["pass"]:
			p["pass"] = true
			_puff(p["kind"], ps, plat, 0.5)
		return
	p["hit"] = true
	_puff(p["kind"], ps, plat, 1.0)


func _puff(kind: String, s: float, lat: float, strength: float) -> void:
	if kind == "smältvatten":
		_splash_at(s, lat, strength)
		return
	var p := _dust[_dust_i]
	_dust_i = (_dust_i + 1) % _dust.size()
	var b := _basis(s, lat)
	var speed: float = _player.get("forward_speed")
	p.global_transform = Transform3D(b, global_transform * _pt(s + 0.3, lat, 0.05))
	p.direction = (Vector3.UP * 0.6 + (-b.z) * clampf(speed / 18.0, 0.2, 1.0)).normalized()
	p.initial_velocity_max = 1.6 + 1.8 * strength
	p.amount = int(46 * strength) if strength < 1.0 else 46
	p.restart()


func _make_splash(color := Color(0.86, 0.94, 1.0, 0.85)) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.local_coords = false
	p.amount = 46
	p.lifetime = 0.6
	p.explosiveness = 0.9
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.28, 0.02, 0.45)
	p.direction = Vector3.UP
	p.spread = 50.0
	p.initial_velocity_min = 1.6
	p.initial_velocity_max = 3.4
	p.gravity = Vector3(0.0, -11.0, 0.0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(1.0, 0.15))
	p.scale_amount_curve = curve
	var mesh := _sphere(0.032, 6)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mesh.material = mat
	p.mesh = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


func _splash_at(s: float, lat: float, strength := 1.0) -> void:
	var speed: float = _player.get("forward_speed")
	var aidx: int = _player.get("alley_idx")
	var h := (ALLEY.ground(aidx, s) if aidx >= 0 else 0.0) + 0.05
	var p := _splash[_splash_i]
	_splash_i = (_splash_i + 1) % _splash.size()
	var b := _basis(s, lat)
	p.global_transform = Transform3D(b, global_transform * _pt(s + 0.4, lat, h))
	# Vattnet sprutar uppåt och lite framåt med åkaren.
	p.direction = (Vector3.UP + (-b.z) * clampf(speed / 18.0, 0.2, 1.0) * 0.7).normalized()
	p.initial_velocity_max = 2.4 + 1.6 * strength
	p.amount = int(46 * strength) if strength < 1.0 else 46
	p.restart()
	if strength >= 1.0:
		_sound.pitch_scale = _rng.randf_range(1.35, 1.6)
		_sound.volume_db = -14.0
		_sound.play()
		if _sound_tw:
			_sound_tw.kill()
		_sound_tw = create_tween()
		_sound_tw.tween_interval(0.35)
		_sound_tw.tween_property(_sound, "volume_db", -50.0, 0.45)
		_sound_tw.tween_callback(_sound.stop)


# ---------------------------------------------------------------- gränderna: pöl och ramper

## Del 0: en pöl i svängen in, på ena halvan. Del 1: en liten låda i svängen in. Del 2: en
## hoppramp eller ett gap i svängen ut efter kullen (landningen hinner före utfarten).
## Kullen i mitten är grändens egen.
func _place_alley(idx: int, part: int) -> void:
	var base := float(idx) * ALLEY.CHUNK
	match part:
		0:
			var side := 1.0 if _rng.randf() < 0.5 else -1.0
			var ps_ := base + _rng.randf_range(27.0, 31.0)
			_puddles.append(_new_puddle(ps_, ALLEY.center(idx, ps_) + side * 0.95, ALLEY.center_slope(idx, ps_),
					_rng.randf_range(1.2, 1.6), 0.7, idx))
		1:
			_ramps.append(_new_ramp(base + _rng.randf_range(14.0, 17.0), "funbox", idx, true))
		_:
			_ramps.append(_new_ramp(base + _rng.randf_range(85.0, 87.0), "kicker" if _rng.randf() < 0.6 else "gap", idx, true))


# ---------------------------------------------------------------- ramper och lådor

## Höjden från ramperna vid (s, lat) över marken under dem – 0 utanför. alley = grändens index
## (-1 = huvudvägen). Spelaren läser den i _ground_h().
func ground_at(s: float, lat: float, alley := -1) -> float:
	var g := 0.0
	for r in _ramps:
		if r["alley"] != alley:
			continue
		var a: float = s - r["s"]
		if a < 0.0 or a > r["len"]:
			continue
		var dl := absf(lat - _rlat(r, s))
		var W := _rw(r, s)
		if dl > W + BEVEL:
			continue
		var edge := 1.0 - smoothstep(W, W + BEVEL, dl)
		g = maxf(g, _profile(r, a) * edge)
	return g


## Rampens mittlinje i vägens sidled (i en gränd följer den grändens kurva).
static func _rlat(r: Dictionary, s: float) -> float:
	return ALLEY.center(r["alley"], s) + r["lat"] if r["alley"] >= 0 else r["lat"]


## Marken under rampen (gårdsplanen i gränden).
static func _rbase(r: Dictionary, s: float) -> float:
	return ALLEY.ground(r["alley"], s) if r["alley"] >= 0 else 0.0


## Halva bredden i vägens sidled (bredare där gränden går snett, som grändens egen bredd).
static func _rw(r: Dictionary, s: float) -> float:
	if r["alley"] < 0:
		return r["W"]
	var k := ALLEY.center_slope(r["alley"], s)
	return r["W"] * sqrt(1.0 + k * k)


## Höjden längs rampen (a = meter från början). Delarna: [a0, a1, h0, h1, kurva].
static func _profile(r: Dictionary, a: float) -> float:
	for p in r["parts"]:
		if a >= p[0] and a <= p[1]:
			var u: float = (a - p[0]) / maxf(p[1] - p[0], 0.001)
			return lerpf(p[2], p[3], pow(u, p[4]))
	return 0.0


## En ramp: på huvudvägen (alley = -1) eller i en gränd (lat är då sidled från grändens mitt).
## shortcut_side != 0: alpvägens genvägsramp på kurvans insida (+1 höger, -1 vänster), högre och
## längre, så att man flyger över svängen.
func _new_ramp(s: float, kind: String, alley := -1, small := false, shortcut_side := 0.0) -> Dictionary:
	var parts := []
	var W := 0.85
	var extras := []
	match kind:
		"kicker":
			# Böjd hoppramp: allt brantare upp till kanten, sedan rakt ner bakom.
			var H := _rng.randf_range(0.55, 0.75)
			if shortcut_side != 0.0:
				H = 0.85
			var L := H * 4.4
			parts = [[0.0, L, 0.0, H, 1.8]]
		"funbox":
			# Låda: ramp upp, platt topp att landa/åka på, ramp ner.
			W = 0.8 if small else 0.95
			var H := _rng.randf_range(0.38, 0.45) if small else _rng.randf_range(0.4, 0.5)
			var up := 1.5 if small else 1.8
			var top := _rng.randf_range(1.8, 2.4) if small else _rng.randf_range(2.4, 3.4)
			parts = [[0.0, up, 0.0, H, 1.0], [up, up + top, H, H, 1.0], [up + top, up + top + up, H, 0.0, 1.0]]
		"gap":
			# Hoppramp, ett gap med fisklådor, och en landningsramp ner.
			var H := 0.65
			var L := 2.8
			var gap := _rng.randf_range(3.0, 3.6) if small else _rng.randf_range(3.0, 4.2)
			parts = [[0.0, L, 0.0, H, 1.8], [L, L + gap, 0.36, 0.36, 1.0], [L + gap, L + gap + 3.2, H, 0.0, 0.85]]
			extras = [L + 0.4, L + gap - 0.4]
	var last: Array = parts[-1]
	var length: float = last[1]
	# På ena halvan, en bit från kanten (på vägen: fri landning från kant- och murgrindar).
	# Andra halvan (minst ~2 m) är alltid fri.
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var lat := side * ((ALLEY.HALF - W - 0.3) if alley >= 0 else (RC.ROAD_HALF - W - 0.6))
	if shortcut_side != 0.0:
		lat = shortcut_side * (RC.ROAD_HALF - W - 0.35)
	var r := {"kind": kind, "s": s, "len": length, "lat": lat, "W": W, "parts": parts, "alley": alley,
			"shortcut": shortcut_side != 0.0}
	r["node"] = _build_ramp(r, extras)
	return r


func _build_ramp(r: Dictionary, crate_span: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "Ramp_" + r["kind"]
	add_child(root)
	var s0: float = r["s"]
	root.position = _pt(s0, _rlat(r, s0), _rbase(r, s0))
	var paint: Color = RAMP_COLORS[_rng.randi() % RAMP_COLORS.size()]
	var top_mat := _toon(Color(0.84, 0.68, 0.47))
	if _alpine:
		# Vägarbetets träramp: råa plankor, mörkare trä på sidorna.
		paint = Color(0.62, 0.45, 0.30)
		top_mat = _wood_mat()
	var side_mat := _toon(paint)
	var dark := _toon(paint.darkened(0.35))
	var metal := _toon(Color(0.62, 0.64, 0.66))
	var st_top := SurfaceTool.new()
	var st_side := SurfaceTool.new()
	st_top.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_side.begin(Mesh.PRIMITIVE_TRIANGLES)
	var origin := root.position
	# Punkt på rampen: a längs, u = -1..1 över bredden, h över marken under rampen.
	var P := func(a: float, u: float, h: float) -> Vector3:
		var ss := s0 + a
		return _pt(ss, _rlat(r, ss) + u * _rw(r, ss), _rbase(r, ss) + h) - origin
	for p in r["parts"]:
		if r["kind"] == "gap" and p[2] == p[3] and p[2] < 0.5:
			continue   # gapet: ingen yta (fisklådorna står där)
		var n := 14 if p[4] != 1.0 else 6
		for i in n:
			var a0: float = lerpf(p[0], p[1], float(i) / n)
			var a1: float = lerpf(p[0], p[1], float(i + 1) / n)
			var h0 := _profile(r, a0 + 0.0001) if i > 0 else float(p[2])
			var h1 := _profile(r, a1 - 0.0001) if i < n - 1 else float(p[3])
			# Ovansidan.
			_quad(st_top, P.call(a0, -1.0, h0), P.call(a0, 1.0, h0), P.call(a1, 1.0, h1), P.call(a1, -1.0, h1), Vector3.UP)
			# Sidorna (målade).
			for e in [-1.0, 1.0]:
				var out: Vector3 = P.call(a0, e, 0.0) - P.call(a0, 0.0, 0.0)
				_quad(st_side, P.call(a0, e, 0.0), P.call(a0, e, h0), P.call(a1, e, h1), P.call(a1, e, 0.0), out)
		# Lodräta gavlar där höjden slutar tvärt (hoppkanten, lådans/landningens kant).
		for end in [[p[0], p[2], -0.2], [p[1], p[3], 0.2]]:
			if end[1] > 0.05:
				var out: Vector3 = P.call(end[0] + end[2], 0.0, 0.0) - P.call(end[0], 0.0, 0.0)
				_quad(st_side, P.call(end[0], -1.0, 0.0), P.call(end[0], -1.0, end[1]), P.call(end[0], 1.0, end[1]), P.call(end[0], 1.0, 0.0), out)
	for pair in [[st_top, top_mat], [st_side, side_mat]]:
		var st: SurfaceTool = pair[0]
		st.generate_tangents()
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = pair[1]
		root.add_child(mi)
	# Lokal bas längs rampen (vriden efter grändens riktning).
	var B := func(a: float) -> Basis:
		var fwd: Vector3 = (P.call(a + 0.25, 0.0, 0.0) - P.call(a - 0.25, 0.0, 0.0)).normalized()
		var right := fwd.cross(Vector3.UP).normalized()
		return Basis(right, Vector3.UP, -fwd)
	# Metallkant vid hoppkanterna.
	for p in r["parts"]:
		if p[3] > 0.3 and (p[4] > 1.0 or r["kind"] == "funbox" and p[2] == 0.0):
			# Kanten går tvärs över vägen (rampens tvärsnitt), lika bred som rampen.
			var e0: Vector3 = P.call(p[1], -1.0, p[3])
			var e1: Vector3 = P.call(p[1], 1.0, p[3])
			var x := (e1 - e0).normalized()
			var bb := Basis(x, Vector3.UP, x.cross(Vector3.UP).normalized())
			_mesh(root, _box(Vector3(e0.distance_to(e1) + 0.02, 0.04, 0.06)), metal, Transform3D(bb, (e0 + e1) * 0.5))
	# Fisklådor i gapet.
	if not crate_span.is_empty():
		var colors := [Color(0.26, 0.55, 0.78), Color(0.93, 0.52, 0.42), Color(0.96, 0.78, 0.36)]
		var a := float(crate_span[0])
		while a <= float(crate_span[1]) + 0.01:
			for u in [-0.5, 0.5]:
				var c: Color = colors[_rng.randi() % colors.size()]
				var at: Vector3 = P.call(a, u + _rng.randf_range(-0.05, 0.05), 0.0)
				var bb: Basis = B.call(a)
				_mesh(root, _box(Vector3(0.78, 0.34, 0.55)), _toon(c), Transform3D(bb * Basis(Vector3.UP, _rng.randf_range(-0.12, 0.12)), at + Vector3.UP * 0.17))
				_mesh(root, _box(Vector3(0.8, 0.05, 0.57)), _toon(c.darkened(0.3)), Transform3D(bb, at + Vector3.UP * 0.32))
			a += 0.62
	# Stöttor under hoppkanten (syns från sidan).
	for p in r["parts"]:
		if p[4] > 1.0:
			for e in [-0.9, 0.9]:
				var at: Vector3 = P.call(p[1] - 0.06, e, 0.0)
				_mesh(root, _box(Vector3(0.08, float(p[3]), 0.08)), dark, Transform3D(B.call(p[1]), at + Vector3.UP * float(p[3]) * 0.5))
	if _alpine:
		_roadworks(root, r, P)
	root.reset_physics_interpolation()
	return root


## Plankorna: toon med fläckar i ljust/mörkt trä (plankfogarna ritas som mörka ränder).
func _wood_mat() -> ShaderMaterial:
	if not _mats.has("wood"):
		var m := _toon(Color(0.86, 0.70, 0.48)).duplicate() as ShaderMaterial
		m.set_shader_parameter("patch_color", Color(0.70, 0.52, 0.34))
		m.set_shader_parameter("patch_amount", 0.55)
		m.set_shader_parameter("patch_scale", 0.9)
		_mats["wood"] = m
	return _mats["wood"]


## Vägarbetet runt en träramp: rödvit avspärrning före rampen (på vägkantens sida) och en
## vedtrave bredvid. Allt slås ihop till två meshar (få draw calls). Genvägsrampen får en
## skylt med en pil som visar åt vilket håll svängen går.
func _roadworks(root: Node3D, r: Dictionary, P: Callable) -> void:
	var side := signf(r["lat"]) if r["lat"] != 0.0 else 1.0
	var parts := []   # [mesh, transform, färg]
	var red := Color(0.86, 0.24, 0.20)
	var white := Color(0.96, 0.94, 0.90)
	var wood := Color(0.55, 0.38, 0.24)
	var log_end := Color(0.86, 0.68, 0.46)
	var fwd: Vector3 = (P.call(0.5, 0.0, 0.0) - P.call(-0.5, 0.0, 0.0)).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var B := Basis(right, Vector3.UP, -fwd)
	# Avspärrningen: två bockar och en randig planka, en bit utanför rampens yttre kant.
	var u := 1.0 + 0.35 / float(r["W"])
	var bar_c: Vector3 = P.call(-0.6, u * side, 0.0)
	for e in [-0.45, 0.45]:
		var leg: Vector3 = bar_c + B.z * e
		for tilt in [-0.25, 0.25]:
			parts.append([_box(Vector3(0.06, 0.8, 0.06)), Transform3D(B * Basis(Vector3.RIGHT, tilt), leg + Vector3.UP * 0.38), wood])
	for i in 6:
		var z := -0.55 + 0.22 * i
		parts.append([_box(Vector3(0.05, 0.2, 0.22)), Transform3D(B, bar_c + B.z * (z + 0.11) + Vector3.UP * 0.72), red if i % 2 == 0 else white])
	# Vedtraven: stockar staplade längs rampens yttre sida.
	var pile_c: Vector3 = P.call(float(r["len"]) * 0.5, u * side, 0.0) + right * side * 0.25
	var logs := CylinderMesh.new()
	logs.top_radius = 0.11
	logs.bottom_radius = 0.11
	logs.height = 0.55
	logs.radial_segments = 8
	logs.rings = 1
	var rows := [5, 4, 3]
	for row in rows.size():
		var n: int = rows[row]
		for i in n:
			var z := (i - (n - 1) * 0.5) * 0.23
			var at := pile_c + B.z * z + Vector3.UP * (0.11 + row * 0.2)
			var lb := B * Basis(Vector3.FORWARD, PI * 0.5) * Basis(Vector3.UP, _rng.randf_range(0.0, TAU))
			parts.append([logs, Transform3D(lb, at), wood.lerp(log_end, 0.25 * _rng.randf())])
			# Ändträet (ljust) syns som en tunn skiva i varje ände.
			for e2 in [-0.28, 0.28]:
				parts.append([_disc, Transform3D(lb, at + right * e2), log_end])
	if r.get("shortcut", false):
		# Skylt: gul pil mot svängens insida (där rampen står) – "genväg".
		var post: Vector3 = P.call(-1.6, u * side, 0.0)
		parts.append([_box(Vector3(0.07, 1.3, 0.07)), Transform3D(B, post + Vector3.UP * 0.65), wood])
		parts.append([_box(Vector3(0.62, 0.36, 0.04)), Transform3D(B, post + Vector3.UP * 1.25 - B.z * 0.05), Color(0.98, 0.80, 0.25)])
		var arrow := Basis(Vector3.FORWARD, -side * PI * 0.5)
		parts.append([_arrow, Transform3D(B * arrow, post + Vector3.UP * 1.25 - B.z * 0.08), Color(0.16, 0.14, 0.13)])
	var mi := MeshInstance3D.new()
	mi.mesh = COWS._merge(parts)
	mi.material_override = _vc_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


var _disc: CylinderMesh = (func() -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = 0.1
	m.bottom_radius = 0.1
	m.height = 0.01
	m.radial_segments = 8
	m.rings = 1
	return m).call()
var _arrow: PrismMesh = (func() -> PrismMesh:
	var m := PrismMesh.new()
	m.size = Vector3(0.26, 0.24, 0.03)
	return m).call()


func _vc_mat() -> ShaderMaterial:
	if not _mats.has("vc"):
		var m := _toon(Color.WHITE).duplicate() as ShaderMaterial
		m.set_shader_parameter("use_vertex_color", true)
		_mats["vc"] = m
	return _mats["vc"]


## En fyrhörning med normalen åt hållet out (utåt från rampen).
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length() < 1e-6:
		n = (c - a).cross(d - a)
	n = n.normalized()
	var verts := [a, c, b, a, d, c] if n.dot(out) < 0.0 else [a, b, c, a, c, d]
	if n.dot(out) < 0.0:
		n = -n
	# Plan UV (för tangenterna toon-shadern vill ha).
	var tu := (b - a).normalized()
	var tv := n.cross(tu)
	for v in verts:
		st.set_normal(n)
		st.set_uv(Vector2((v - a).dot(tu), (v - a).dot(tv)))
		st.add_vertex(v)


func _on_landed(_impact: float) -> void:
	if _air_t < 0.0:
		return
	var t := _air_t
	_air_t = -1.0
	if t < big_air_time or not _player.get("active") or _player.get("is_crashed"):
		return
	# Trick i luften får sina egna poäng (de räknas strax efter); annars belönas själva hoppet.
	var tricked: bool = _player.get("_air_trick") or not (_player.get("_air_tricks") as Array).is_empty()
	var pts := int(round(t * 120.0 / 10.0)) * 10
	_event("" if tricked else "Stort hopp!", pts)
