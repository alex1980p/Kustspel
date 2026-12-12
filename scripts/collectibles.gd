extends Node3D
## Samlarobjekt längs vägen och i gränderna:
##  * Papperslyktor i mjuka S-bågar (carve-linjer) – på vägen, i gränderna och över lådorna.
##  * Stora stjärnlyktor högt uppe över hoppen. Tas de medan ett trick pågår i luften:
##    "Stylish Air!" – dubbel poäng och ett varmt partikelmoln.
##  * Ljusgirlanger precis ovanför muren och räckena – plockas som ett pärlband när man grindar.
## Varje objekt försvinner i ett ljusskimmer med ett pling som stiger i tonhöjd för varje objekt i rad.
## Fem i rad utan att missa = Flow-läge: varm glöd runt brädan och poängmultiplikator (×2, ×3 …).

const RC := preload("res://scripts/road_chunk.gd")
const ALLEY := preload("res://scripts/alley.gd")
const COURSE := preload("res://scripts/course.gd")
const TOON := preload("res://shaders/toon.gdshader")

@export var road_path: NodePath
@export var player_path: NodePath
@export var game_path: NodePath
@export var hazards_path: NodePath
@export var hud_path: NodePath
@export var row_spacing := Vector2(85.0, 140.0)       ## Meter mellan lyktraderna på vägen.
@export var garland_spacing := Vector2(150.0, 240.0)  ## Meter mellan ljusgirlangerna.
@export var flow_time := 6.0                          ## Flow-läget varar så länge efter senaste objektet.
@export var flow_streak := 5                          ## Så många i rad startar Flow-läget.

const POINTS := {"lantern": 25, "star": 150, "bulb": 15}
const LANTERN_Y := 0.95            ## Lyktornas höjd över marken (i brösthöjd).
const START_S := 50.0
## Pentatonisk skala (halvtoner): plinget stiger för varje objekt i rad.
const SCALE := [0, 2, 4, 7, 9, 12, 14, 16, 19, 21, 24, 26, 28, 31]
const LANTERN_COLORS := [Color(0.98, 0.42, 0.16), Color(0.92, 0.26, 0.2), Color(1.0, 0.58, 0.2)]
const BULB_COLORS := [Color(1.0, 0.74, 0.36), Color(1.0, 0.62, 0.3), Color(1.0, 0.82, 0.45), Color(1.0, 0.5, 0.34)]

var _road: Node
var _player: Node3D
var _game: Node
var _hazards: Node
var _hud: Node
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _next_row := START_S
var _next_garland := 120.0
var _ramps_done := {}
var _alleys_done := {}
var _items: Array = []            # {kind, s, lat, y, group, node, bob, taken}
var _groups := {}                 # grupp -> antal tagna (en miss räknas bara i en påbörjad rad)
var _group_id := 0
var _prev_ps := 0.0

## Räknare och flow.
var collected := 0
var streak := 0
var flow_left := 0.0
var flow_mult := 1

var _mats := {}
var _meshes := {}
var _pling: AudioStreamWAV
var _star_snd: AudioStreamWAV
var _star_player: AudioStreamPlayer
var _players: Array[AudioStreamPlayer] = []
var _pi := 0
var _shimmer: Array[CPUParticles3D] = []
var _shimmer_i := 0
var _cloud: CPUParticles3D
var _flow_light: OmniLight3D
var _flow_motes: CPUParticles3D


func _ready() -> void:
	add_to_group("origin_shift")
	_road = get_node(road_path)
	_player = get_node(player_path)
	_game = get_node_or_null(game_path)
	_hazards = get_node_or_null(hazards_path)
	_hud = get_node_or_null(hud_path)
	_rng.randomize()
	_pling = _make_pling()
	_star_snd = _make_star_sound()
	var bus := "Sfx" if AudioServer.get_bus_index("Sfx") >= 0 else "Master"
	for i in 8:
		var a := AudioStreamPlayer.new()
		a.stream = _pling
		a.bus = bus
		a.volume_db = -11.0
		add_child(a)
		_players.append(a)
	_star_player = AudioStreamPlayer.new()
	_star_player.stream = _star_snd
	_star_player.bus = bus
	_star_player.volume_db = -8.0
	add_child(_star_player)
	for i in 4:
		_shimmer.append(_make_particles(18, 0.55, 0.6, Color(1.0, 0.85, 0.55), false))
	_cloud = _make_particles(70, 1.3, 1.4, Color(1.0, 0.68, 0.35), true)
	_build_flow_glow()


func shift_origin(shift: Vector3) -> void:
	position -= shift
	for c in get_children():
		if c is Node3D:
			(c as Node3D).reset_physics_interpolation()


# ---------------------------------------------------------------- hjälp

func _pt(s: float, lat: float, h := 0.0) -> Vector3:
	return to_local(_road.world_point(s, lat, h))


func _glow(c: Color, energy: float) -> ShaderMaterial:
	var key := "%s_%.2f" % [c.to_html(), energy]
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = TOON
		m.set_shader_parameter("albedo", c)
		m.set_shader_parameter("patch_color", c)
		m.set_shader_parameter("patch_amount", 0.0)
		m.set_shader_parameter("paint_strength", 0.0)
		m.set_shader_parameter("emission_color", c)
		m.set_shader_parameter("emission_energy", energy)
		_mats[key] = m
	return _mats[key]


func _plain(c: Color) -> ShaderMaterial:
	return _glow(c, 0.0)


func _mi(parent: Node3D, mesh: Mesh, mat: Material, xf := Transform3D()) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _sphere(r: float, seg := 12) -> SphereMesh:
	var key := "sph_%.3f_%d" % [r, seg]
	if not _meshes.has(key):
		var m := SphereMesh.new()
		m.radius = r
		m.height = r * 2.0
		m.radial_segments = seg
		m.rings = maxi(seg >> 1, 4)
		_meshes[key] = m
	return _meshes[key]


func _cyl(r: float, h: float) -> CylinderMesh:
	var key := "cyl_%.3f_%.3f" % [r, h]
	if not _meshes.has(key):
		var m := CylinderMesh.new()
		m.top_radius = r
		m.bottom_radius = r
		m.height = h
		m.radial_segments = 10
		m.rings = 1
		_meshes[key] = m
	return _meshes[key]


## En femuddig stjärna, utdragen till en tjock platta (stjärnlyktan).
func _star_mesh() -> ArrayMesh:
	if _meshes.has("star"):
		return _meshes["star"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[Vector2] = []
	for i in 10:
		var r := 0.46 if i % 2 == 0 else 0.2
		var a := PI * 0.5 + TAU * i / 10.0
		pts.append(Vector2(cos(a), sin(a)) * r)
	var d := 0.09
	for side in [-1.0, 1.0]:
		st.set_normal(Vector3(0, 0, side))
		for i in 10:
			var p0 := pts[i]
			var p1 := pts[(i + 1) % 10]
			var tri := [Vector3(0, 0, side * d * 1.6), Vector3(p0.x, p0.y, side * d), Vector3(p1.x, p1.y, side * d)]
			if side < 0.0:
				tri = [tri[0], tri[2], tri[1]]
			for v in tri:
				st.set_uv(Vector2(v.x, v.y + v.z))
				st.add_vertex(v)
	for i in 10:
		var p0 := pts[i]
		var p1 := pts[(i + 1) % 10]
		var n := Vector3(p1.y - p0.y, -(p1.x - p0.x), 0).normalized()
		st.set_normal(n)
		for v in [Vector3(p0.x, p0.y, d), Vector3(p0.x, p0.y, -d), Vector3(p1.x, p1.y, -d),
				Vector3(p0.x, p0.y, d), Vector3(p1.x, p1.y, -d), Vector3(p1.x, p1.y, d)]:
			st.set_uv(Vector2(v.x + v.y, v.z))
			st.add_vertex(v)
	st.generate_tangents()
	var mesh := st.commit()
	_meshes["star"] = mesh
	return mesh


## Mjuk gloria bakom stjärnan (billboard med radiell gradient, additiv).
func _halo_mesh() -> QuadMesh:
	if _meshes.has("halo"):
		return _meshes["halo"]
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.8, 0.45, 0.55))
	g.set_color(1, Color(1.0, 0.6, 0.3, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_texture = tex
	mat.no_depth_test = false
	var q := QuadMesh.new()
	q.size = Vector2(1.9, 1.9)
	q.material = mat
	_meshes["halo"] = q
	return q


# ---------------------------------------------------------------- objekten

func _wire_mat() -> Material:
	if not _mats.has("wire"):
		var wm := StandardMaterial3D.new()
		wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wm.albedo_color = Color(0.2, 0.18, 0.16)
		_mats["wire"] = wm
	return _mats["wire"]


## Ett av varje utseende, för shader-uppvärmningen på webben (anroparen frigör noderna).
func warmup_nodes() -> Array:
	var out := []
	for kind in ["lantern", "star", "bulb"]:
		_new_item(kind, 0.0, 0.0, 0.0, -1)
		out.append(_items.pop_back()["node"])
	var wire := MeshInstance3D.new()
	wire.mesh = _sphere(0.01, 4)
	wire.material_override = _wire_mat()
	add_child(wire)
	out.append(wire)
	return out


func _new_item(kind: String, s: float, lat: float, y: float, group: int) -> void:
	var root := Node3D.new()
	add_child(root)
	match kind:
		"lantern":
			var c: Color = LANTERN_COLORS[_rng.randi() % LANTERN_COLORS.size()]
			_mi(root, _sphere(0.17, 14), _glow(c, 0.75), Transform3D(Basis().scaled(Vector3(1.0, 0.82, 1.0)), Vector3.ZERO))
			for yy in [0.135, -0.135]:
				_mi(root, _cyl(0.075, 0.04), _plain(Color(0.45, 0.16, 0.12)), Transform3D(Basis(), Vector3(0, yy, 0)))
			_mi(root, _cyl(0.008, 0.12), _plain(Color(0.45, 0.16, 0.12)), Transform3D(Basis(), Vector3(0, -0.21, 0)))
		"star":
			_mi(root, _halo_mesh(), null)
			var spin := Node3D.new()
			spin.name = "Spin"
			root.add_child(spin)
			_mi(spin, _star_mesh(), _glow(Color(1.0, 0.8, 0.36), 2.6))
		"bulb":
			var c: Color = BULB_COLORS[_rng.randi() % BULB_COLORS.size()]
			_mi(root, _sphere(0.075, 10), _glow(c, 1.3))
			_mi(root, _cyl(0.03, 0.05), _plain(Color(0.25, 0.24, 0.22)), Transform3D(Basis(), Vector3(0, 0.08, 0)))
	var it := {"kind": kind, "s": s, "lat": lat, "y": y, "group": group, "node": root,
			"bob": _rng.randf_range(0.0, TAU), "taken": false}
	_place(it)
	root.reset_physics_interpolation()
	_items.append(it)


func _place(it: Dictionary) -> void:
	var n: Node3D = it["node"]
	var bob := 0.0
	match it["kind"]:
		"lantern": bob = sin(_t * 1.6 + it["bob"]) * 0.07
		"star": bob = sin(_t * 1.2 + it["bob"]) * 0.1
	n.position = _pt(it["s"], it["lat"], it["y"] + bob)
	if it["kind"] == "lantern":
		n.rotation = Vector3(sin(_t * 1.1 + it["bob"]) * 0.08, _t * 0.3 + it["bob"], 0.0)
	elif it["kind"] == "star":
		(n.get_node("Spin") as Node3D).rotation.y = _t * 1.4 + it["bob"]


func _new_group() -> int:
	_group_id += 1
	_groups[_group_id] = 0
	return _group_id


# ---------------------------------------------------------------- placering

func _physics_process(delta: float) -> void:
	if _road == null or _player == null:
		return
	_t += delta
	var ps: float = _road.player_s()
	if ps < _prev_ps - 50.0:
		_clear()
	_place_ahead(ps)
	var active: bool = _player.get("active") and not _player.get("is_crashed")
	_update_items(ps, active)
	_update_flow(delta)
	_prev_ps = ps


func _clear() -> void:
	for it in _items:
		(it["node"] as Node).queue_free()
	_items.clear()
	_groups.clear()
	_ramps_done.clear()
	_alleys_done.clear()
	_next_row = START_S
	_next_garland = 120.0


func _ramps() -> Array:
	return _hazards.get("_ramps") if _hazards else []


func _blocked(s0: float, s1: float) -> bool:
	for r in _ramps():
		if r["alley"] < 0 and s1 > r["s"] - 5.0 and s0 < r["s"] + r["len"] + 14.0:
			return true
	return false


func _place_ahead(ps: float) -> void:
	var horizon := ps + 200.0
	# Lyktrader i S-bågar på vägen.
	while _next_row < horizon:
		var s0 := _next_row
		var length := _rng.randf_range(20.0, 30.0)
		if s0 + length > COURSE.PIER_S - 15.0:
			_next_row = INF
			break
		if _blocked(s0, s0 + length):
			_next_row += 12.0
			continue
		_lantern_row(s0, length, -1)
		_next_row += length + _rng.randf_range(row_spacing.x, row_spacing.y)
	# Ljusgirlanger över muren eller ett räcke.
	while _next_garland < horizon and _next_garland < COURSE.PIER_S - 30.0:
		_garland(_next_garland)
		_next_garland += _rng.randf_range(garland_spacing.x, garland_spacing.y)
	# Stjärnor över hoppen, lyktor över lådorna.
	for r in _ramps():
		var key := str(r["node"].get_instance_id())
		if _ramps_done.has(key) or r["s"] > horizon:
			continue
		_ramps_done[key] = true
		_over_ramp(r)
	# Gränderna: en lyktrad före kullen och en stjärna över den.
	for idx in ALLEY.indices():
		if not _alleys_done.has(idx) and ps > ALLEY.start_s(idx) - 200.0:
			_alleys_done[idx] = true
			_alley_items(idx)


func _lantern_row(s0: float, length: float, alley: int) -> void:
	var g := _new_group()
	var amp := _rng.randf_range(0.9, 1.4)
	var mid := _rng.randf_range(-0.4, 0.4) if alley < 0 else 0.0
	var wave := _rng.randf_range(18.0, 26.0)
	var ph := 0.0 if _rng.randf() < 0.5 else PI
	var s := s0
	while s <= s0 + length:
		var off := mid + amp * sin(ph + TAU * (s - s0) / wave)
		var lat := off
		var base := 0.0
		if alley >= 0:
			lat = ALLEY.center(alley, s) + off
			base = ALLEY.ground(alley, s)
		_new_item("lantern", s, lat, base + LANTERN_Y, g)
		s += 2.6


func _garland(s0: float) -> void:
	var g := _new_group()
	# Räcke om det finns ett i närheten, annars muren.
	var chunk := int(floor(s0 / RC.CHUNK_LENGTH))
	var line_lat: float = RC.LEDGE_LAT
	var line_h: float = RC.WALL_H
	var a := s0
	var b := s0 + _rng.randf_range(10.0, 15.0)
	if ALLEY.covering(chunk) < 0:
		for rr: Vector2 in RC.rails_for(chunk):
			if rr.y - rr.x > 8.0:
				line_lat = RC.RAIL_LAT
				line_h = RC.RAIL_H
				a = rr.x + 1.5
				b = minf(rr.y - 1.5, a + 15.0)
				break
	var s := a
	while s <= b:
		_new_item("bulb", s, line_lat, line_h + 0.42, g)
		s += 0.95
	# Tunn tråd mellan lamporna.
	var wire := MeshInstance3D.new()
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, _wire_mat())
	s = a
	var origin := _pt(a, line_lat, line_h + 0.5)
	while s <= b + 0.01:
		im.surface_add_vertex(_pt(s, line_lat, line_h + 0.5 + 0.03 * sin(s * 3.3)) - origin)
		s += 0.475
	im.surface_end()
	wire.mesh = im
	wire.position = origin
	add_child(wire)
	_items.append({"kind": "wire", "s": b, "lat": line_lat, "y": 0.0, "group": -1, "node": wire, "bob": 0.0, "taken": true})


## Stjärna högt där flygbanan når toppen; lyktor över lådans topp.
func _over_ramp(r: Dictionary) -> void:
	var alley: int = r["alley"]
	var at := func(a: float) -> Array:
		var s: float = r["s"] + a
		var lat: float = (ALLEY.center(alley, s) + r["lat"]) if alley >= 0 else r["lat"]
		var base := ALLEY.ground(alley, s) if alley >= 0 else 0.0
		return [s, lat, base]
	var parts: Array = r["parts"]
	match r["kind"]:
		"kicker":
			var p: Array = parts[0]
			# Strax efter kanten, i brösthöjd över flygbanan – nås i nästan alla farter.
			var q: Array = at.call(p[1] + 3.5)
			_new_item("star", q[0], q[1], q[2] + p[3] + 1.25, _new_group())
		"gap":
			var p0: Array = parts[0]
			var p1: Array = parts[1]
			var q: Array = at.call((p1[0] + p1[1]) * 0.5)
			_new_item("star", q[0], q[1], q[2] + p0[3] + 1.2, _new_group())
		"funbox":
			var top: Array = parts[1]
			var g := _new_group()
			var a: float = top[0] + 0.3
			while a <= top[1] - 0.2:
				var q: Array = at.call(a)
				_new_item("lantern", q[0], q[1], q[2] + top[2] + LANTERN_Y, g)
				a += 1.1


func _alley_items(idx: int) -> void:
	var base := float(idx) * ALLEY.CHUNK
	_lantern_row(base + 37.0, 10.0, idx)
	# Stjärnan över kullen: nås med fart (eller ett trick från krönet).
	var s := base + ALLEY.KICK_TOP + 3.0
	_new_item("star", s, ALLEY.center(idx, s), ALLEY.ground(idx, s) + 1.85, _new_group())


# ---------------------------------------------------------------- upplockning

func _update_items(ps: float, active: bool) -> void:
	var plat: float = _player.get("lateral")
	var board: float = _player.get("air_height")
	var tricking: bool = _player.get("trick") != "" and bool(_player.get("airborne"))
	for i in range(_items.size() - 1, -1, -1):
		var it: Dictionary = _items[i]
		if it["s"] < ps - 30.0:
			(it["node"] as Node).queue_free()
			_items.remove_at(i)
			continue
		if it["taken"]:
			continue
		if absf(it["s"] - ps) < 60.0:
			_place(it)
		if not active:
			continue
		var ds: float = it["s"] - ps
		var dl := absf(float(it["lat"]) - plat)
		var dy: float = it["y"] - board          # objektets höjd över brädan
		var hit := false
		match it["kind"]:
			"lantern": hit = absf(ds) < 0.75 and dl < 0.7 and dy > -0.3 and dy < 1.7
			"star": hit = absf(ds) < 2.2 and dl < 1.2 and dy > -1.0 and dy < 1.65   # stor och generös
			"bulb": hit = absf(ds) < 0.6 and dl < 0.45 and dy > -0.25 and dy < 1.2
		if hit:
			_take(it, tricking)
		elif ds < -1.0 and _groups.get(it["group"], 0) > 0:
			# Missade ett objekt i en rad man hade börjat på: raden i rad bryts.
			it["taken"] = true
			_miss()


func _take(it: Dictionary, tricking: bool) -> void:
	it["taken"] = true
	_groups[it["group"]] = _groups.get(it["group"], 0) + 1
	collected += 1
	streak += 1
	if streak >= flow_streak:
		if flow_left <= 0.0:
			_flow_start()
		flow_mult = clampi(1 + int(streak / float(flow_streak)), 2, 5)
		flow_left = flow_time
	var stylish: bool = it["kind"] == "star" and tricking
	var pts: int = POINTS[it["kind"]] * (2 if stylish else 1) * (flow_mult if flow_left > 0.0 else 1)
	if _game and _game.has_method("collect"):
		_game.call("collect", pts, it["kind"], stylish)
	if it["kind"] == "star":
		_star_player.pitch_scale = 1.12 if stylish else 1.0
		_star_player.volume_db = -6.0 if stylish else -8.0
		_star_player.play()
	else:
		_pling_at(streak)
	var pos: Vector3 = (it["node"] as Node3D).global_position
	_burst(pos, stylish)
	# Ljusskimmer: en snabb uppblåsning och sedan borta.
	var n: Node3D = it["node"]
	var tw := create_tween()
	tw.tween_property(n, "scale", Vector3.ONE * 1.6, 0.09).set_trans(Tween.TRANS_SINE)
	tw.tween_property(n, "scale", Vector3.ONE * 0.01, 0.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(func(): n.visible = false)
	_update_hud()


func _miss() -> void:
	streak = 0
	if flow_left > 0.0:
		_flow_end()
	_update_hud()


func _update_flow(delta: float) -> void:
	if flow_left > 0.0:
		flow_left -= delta
		if flow_left <= 0.0:
			streak = 0
			_flow_end()
		_update_hud()
	# Glöden runt brädan.
	var target := 1.6 if flow_left > 0.0 else 0.0
	_flow_light.light_energy = lerpf(_flow_light.light_energy, target, 1.0 - exp(-5.0 * delta))
	_flow_light.visible = _flow_light.light_energy > 0.02
	_flow_motes.emitting = flow_left > 0.0


func _flow_start() -> void:
	flow_left = flow_time
	# Ett litet arpeggio när Flow-läget börjar.
	for k in 3:
		get_tree().create_timer(0.07 * k, false).timeout.connect(func(): _play(1.0 * pow(2.0, [12, 16, 19][k] / 12.0), -14.0))
	if _game and _game.has_method("flow_changed"):
		_game.call("flow_changed", true)


func _flow_end() -> void:
	flow_left = 0.0
	flow_mult = 1
	if _game and _game.has_method("flow_changed"):
		_game.call("flow_changed", false)


func _update_hud() -> void:
	if _hud and _hud.has_method("set_collect"):
		_hud.call("set_collect", collected, flow_mult if flow_left > 0.0 else 1, clampf(flow_left / flow_time, 0.0, 1.0))


# ---------------------------------------------------------------- ljud och ljus

## Ett mjukt, klockliknande pling (syntetiserat): grundton + några svaga övertoner.
func _make_pling() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.9)
	var data := PackedByteArray()
	data.resize(n * 2)
	var f := 880.0
	for i in n:
		var t := float(i) / rate
		var env := (1.0 - exp(-t * 400.0)) * exp(-t * 4.2)
		var v := sin(TAU * f * t) + 0.32 * sin(TAU * f * 2.0 * t) * exp(-t * 3.0) \
				+ 0.12 * sin(TAU * f * 3.01 * t) * exp(-t * 6.0) + 0.05 * sin(TAU * f * 4.2 * t) * exp(-t * 9.0)
		data.encode_s16(i * 2, int(clampf(v * env * 0.42, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


## Stjärnljudet: ett glittrande, uppåtgående klockspel (C–E–G–C–E) med ett skimrande eko.
func _make_star_sound() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 1.6)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var notes := [1046.5, 1318.5, 1568.0, 2093.0, 2637.0]
	for k in notes.size():
		var f: float = notes[k]
		var start := int(rate * 0.055 * k)
		for i in range(start, n):
			var t := float(i - start) / rate
			var env := (1.0 - exp(-t * 600.0)) * exp(-t * (3.2 + k * 0.4))
			var v := sin(TAU * f * t) + 0.25 * sin(TAU * f * 2.0 * t) * exp(-t * 5.0) \
					+ 0.08 * sin(TAU * f * 3.0 * t) * exp(-t * 8.0)
			# Lite vibrato ger skimmer.
			v *= 1.0 + 0.15 * sin(TAU * 6.0 * t)
			buf[i] += v * env * 0.22
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


func _play(pitch: float, db := -11.0) -> void:
	var a := _players[_pi]
	_pi = (_pi + 1) % _players.size()
	a.pitch_scale = pitch
	a.volume_db = db
	a.play()


func _pling_at(n: int) -> void:
	var step: int = SCALE[mini(n - 1, SCALE.size() - 1)]
	_play(pow(2.0, step / 12.0) * 0.75)


func _make_particles(amount: int, life: float, speed: float, col: Color, cloud: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.local_coords = false
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0.0, 0.6 if cloud else -0.5, 0.0)
	p.damping_min = 1.5
	p.damping_max = 2.5
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4 if cloud else 1.0
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = curve
	if cloud:
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.5
	var q := QuadMesh.new()
	q.size = Vector2(0.09, 0.09) if not cloud else Vector2(0.22, 0.22)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = (_halo_mesh().material as StandardMaterial3D).albedo_texture
	q.material = mat
	p.mesh = q
	p.color = Color(col.r * 2.0, col.g * 2.0, col.b * 2.0, 1.0)
	add_child(p)
	return p


func _burst(pos: Vector3, stylish: bool) -> void:
	var p := _shimmer[_shimmer_i]
	_shimmer_i = (_shimmer_i + 1) % _shimmer.size()
	p.global_position = pos
	p.restart()
	if stylish:
		_cloud.global_position = pos
		_cloud.restart()
		for k in 3:
			_play(pow(2.0, [0, 4, 7][k] / 12.0) * 1.0, -12.0)


## Varm glöd runt brädan i Flow-läget: ett mjukt ljus och svävande gnistor.
func _build_flow_glow() -> void:
	var board := _player.get_node_or_null("Visual/Board") as Node3D
	var parent: Node3D = board if board else _player
	_flow_light = OmniLight3D.new()
	_flow_light.light_color = Color(1.0, 0.68, 0.36)
	_flow_light.light_energy = 0.0
	_flow_light.omni_range = 2.6
	_flow_light.shadow_enabled = false
	_flow_light.position = Vector3(0, 0.25, 0)
	_flow_light.visible = false
	parent.add_child(_flow_light)
	_flow_motes = _make_particles(26, 0.9, 0.5, Color(1.0, 0.7, 0.38), false)
	remove_child(_flow_motes)
	_flow_motes.one_shot = false
	_flow_motes.explosiveness = 0.0
	_flow_motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_flow_motes.emission_box_extents = Vector3(0.3, 0.05, 0.5)
	_flow_motes.gravity = Vector3(0, 0.8, 0)
	_flow_motes.position = Vector3(0, 0.1, 0)
	parent.add_child(_flow_motes)
