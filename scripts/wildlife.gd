extends Node3D
## Levande kust: måsar som svävar och glider förbi över havet, flockar av tornseglare som
## svischar över vägen, katter på trottoaren och muren som följer åkaren med blicken, måsar
## på murkrönet som lyfter när man kommer, och fjärilar vid blombuskarna.
## Modellerna kommer från Blender (models/props/animals.glb, blender/scripts/animals.py);
## vingar, huvud och svans är egna delar som animeras här.
## Allt ligger i den här nodens rum, som flyttas med världen när origo flyttas (shift_origin).

const ANIMALS := preload("res://models/props/animals.glb")
const ENV := preload("res://scripts/env_library.gd")
const RC := preload("res://scripts/road_chunk.gd")
const ROAD_PATH := preload("res://scripts/road_path.gd")

@export var road_path: NodePath
@export var player_path: NodePath
@export var sky_gulls := 5                      ## Måsar i luften samtidigt.
@export var flock_interval := Vector2(12.0, 26.0)   ## Sekunder mellan tornseglarflockarna.
@export var ground_spacing := Vector2(22.0, 48.0)   ## Meter mellan djuren längs vägen.

## Kattfärger: [päls, ljus (bröst/nos)].
const CAT_COLORS := [
	[Color(0.92, 0.58, 0.26), Color(0.98, 0.92, 0.82)],   # rödrandig
	[Color(0.52, 0.53, 0.56), Color(0.95, 0.94, 0.92)],   # grå med vitt
	[Color(0.13, 0.12, 0.13), Color(0.96, 0.95, 0.93)],   # svart med vit bringa
	[Color(0.95, 0.90, 0.80), Color(0.99, 0.97, 0.93)],   # gräddvit
]
const BUTTERFLY_COLORS := [Color(0.98, 0.97, 0.92), Color(0.99, 0.88, 0.32), Color(0.98, 0.62, 0.25),
		Color(0.55, 0.72, 0.98)]
const GULL_PERCH := 0.15            ## Mås-kroppens höjd över fötterna.

var _road: Node
var _player: Node3D
var _lib: Node                      # instans av animals.glb (mallar, ligger utanför trädet)
var _tmpl := {}
var _cat_mats := {}
var _rng := RandomNumberGenerator.new()
var _t := 0.0

var _gulls: Array = []              # måsar i luften
var _flocks: Array = []             # tornseglarflockar
var _ground: Array = []             # katter, sittande måsar, fjärilar
var _next_flock := 6.0
var _next_ground_s := -1.0


func _ready() -> void:
	add_to_group("origin_shift")
	_road = get_node(road_path)
	_player = get_node(player_path)
	_rng.randomize()
	_lib = ANIMALS.instantiate()
	for n in ["Gull", "Swift", "Cat"]:
		var node: Node3D = _lib.find_child(n, true, false)
		if node == null:
			push_warning("animals.glb saknar " + n)
			continue
		_toonify(node)
		_tmpl[n] = node


func _exit_tree() -> void:
	if _lib:
		_lib.free()
		_lib = null


func _toonify(root: Node) -> void:
	var list: Array = [root]
	list.append_array(root.find_children("*", "MeshInstance3D", true, false))
	for n in list:
		var mi := n as MeshInstance3D
		if mi == null:
			continue
		for i in mi.mesh.get_surface_count():
			mi.set_surface_override_material(i, ENV._toon_for(mi.mesh.surface_get_material(i)))


## Flytta allt med världen när vägen flyttar tillbaka mot origo.
func shift_origin(shift: Vector3) -> void:
	position -= shift
	for c in get_children():
		(c as Node3D).reset_physics_interpolation()


# ---------------------------------------------------------------- hjälp

func _pt(s: float, lat: float, h := 0.0) -> Vector3:
	return to_local(_road.world_point(s, lat, h))


func _fwd(s: float) -> Vector3:
	return (_pt(s + 1.0, 0.0) - _pt(s, 0.0)).normalized()


func _right(s: float) -> Vector3:
	return ROAD_PATH.right(s)


func _player_pos() -> Vector3:
	return to_local(_player.global_position)


func _spawn(kind: String) -> Node3D:
	var n: Node3D = (_tmpl[kind] as Node3D).duplicate()
	n.transform = Transform3D()
	add_child(n)
	return n


## Riktning -> nodens rotation (modellen tittar längs -Z), med krängning kring färdriktningen.
static func _face(dir: Vector3, bank := 0.0) -> Basis:
	if dir.length() < 0.001:
		return Basis()
	var b := Basis.looking_at(dir.normalized(), Vector3.UP)
	return b * Basis(Vector3.BACK, bank)


## Vingarnas läge: up > 0 lyfter vingarna (radianer), fold 0..1 viker in dem längs ryggen.
static func _wings(bird: Node3D, prefix: String, up: float, fold := 0.0) -> void:
	for side in [-1.0, 1.0]:
		var w := bird.get_node_or_null(prefix + ("_WingR" if side > 0.0 else "_WingL")) as Node3D
		if w == null:
			continue
		var open := Basis(Vector3.BACK, up * side)
		var folded := Basis(Vector3.UP, -1.45 * side) * Basis(Vector3.BACK, -0.25 * side)
		var s := lerpf(1.0, 0.6, fold)
		w.basis = open.slerp(folded, fold).scaled(Vector3.ONE * s)


# ---------------------------------------------------------------- uppdatering

func _physics_process(delta: float) -> void:
	if _road == null or _tmpl.is_empty():
		return
	_t += delta
	var ps: float = _road.player_s()
	_update_sky_gulls(delta, ps)
	_update_flocks(delta, ps)
	_update_ground(delta, ps)


# ---------------------------------------------------------------- måsar i luften

func _new_sky_gull(ps: float, initial: bool) -> Dictionary:
	var g := {"node": _spawn("Gull")}
	var n: Node3D = g["node"]
	n.get_node("Gull_Legs").visible = false
	n.scale = Vector3.ONE * _rng.randf_range(1.5, 1.8)   # lite större än verkligheten, så de syns
	(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var s := ps + (_rng.randf_range(20.0, 100.0) if initial else _rng.randf_range(80.0, 120.0))
	g["s"] = s
	g["mode"] = "circle" if _rng.randf() < 0.6 else "pass"
	if g["mode"] == "circle":
		g["center"] = _pt(s, -_rng.randf_range(6.0, 26.0), _rng.randf_range(3.5, 9.0))
		g["radius"] = _rng.randf_range(5.0, 11.0)
		g["ang"] = _rng.randf_range(0.0, TAU)
		g["w"] = _rng.randf_range(5.5, 8.0) / g["radius"] * (1.0 if _rng.randf() < 0.5 else -1.0)
	else:
		# Glider förbi: från havet in över vägen (eller tvärtom), lite snett framåt/bakåt.
		var dir := 1.0 if _rng.randf() < 0.6 else -1.0
		var lat0 := -30.0 if dir > 0.0 else 20.0
		g["pos"] = _pt(s, lat0, _rng.randf_range(3.5, 9.0))
		g["vel"] = (_right(s) * dir + _fwd(s) * _rng.randf_range(-0.5, 0.4)).normalized() * _rng.randf_range(6.0, 8.5)
		g["life"] = 0.0
	g["phase"] = _rng.randf_range(0.0, TAU)
	g["flap"] = 0.0                  # vingslag kvar i en serie
	g["flap_wait"] = _rng.randf_range(1.0, 5.0)
	g["wing_ph"] = 0.0
	g["bank"] = 0.0
	_place_sky_gull(g, 0.0)
	n.reset_physics_interpolation()
	return g


func _update_sky_gulls(delta: float, ps: float) -> void:
	while _gulls.size() < sky_gulls:
		_gulls.append(_new_sky_gull(ps, _t < 1.0))
	for i in range(_gulls.size() - 1, -1, -1):
		var g: Dictionary = _gulls[i]
		_place_sky_gull(g, delta)
		var gone: bool = g["s"] < ps - 35.0
		if g["mode"] == "pass" and g["life"] > 24.0:
			gone = true
		if gone:
			(g["node"] as Node).queue_free()
			_gulls.remove_at(i)


func _place_sky_gull(g: Dictionary, delta: float) -> void:
	var n: Node3D = g["node"]
	var pos: Vector3
	var vel: Vector3
	var bank := 0.0
	if g["mode"] == "circle":
		g["ang"] = g["ang"] + g["w"] * delta
		var a: float = g["ang"]
		var r: float = g["radius"]
		var bob := sin(_t * 0.35 + g["phase"]) * 1.2
		pos = g["center"] + Vector3(cos(a), 0.0, sin(a)) * r + Vector3.UP * bob
		vel = Vector3(-sin(a), 0.0, cos(a)) * r * g["w"] + Vector3.UP * cos(_t * 0.35 + g["phase"]) * 0.4
		bank = -signf(g["w"]) * 0.38               # lutar in mot cirkelns mitt
		g["center"] = g["center"] + Vector3(0.4, 0.0, 0.0) * delta   # driver lite i vinden
	else:
		g["life"] = g["life"] + delta
		var v: Vector3 = g["vel"]
		v = v.rotated(Vector3.UP, sin(_t * 0.25 + g["phase"]) * 0.08 * delta)
		g["vel"] = v
		g["pos"] = g["pos"] + v * delta + Vector3.UP * sin(_t * 0.5 + g["phase"]) * 0.3 * delta
		pos = g["pos"]
		vel = v
		bank = sin(_t * 0.25 + g["phase"]) * 0.2
	g["bank"] = lerpf(g["bank"], bank, 1.0 - exp(-2.0 * delta))
	n.transform = Transform3D(_face(vel, g["bank"]).scaled(n.scale), pos)
	# Mest glid, ibland en serie lugna vingslag.
	g["flap_wait"] = g["flap_wait"] - delta
	if g["flap_wait"] <= 0.0 and g["flap"] <= 0.0:
		g["flap"] = float(_rng.randi_range(3, 6))
		g["flap_wait"] = _rng.randf_range(3.0, 8.0)
	var up := 0.08 + 0.05 * sin(_t * 1.7 + g["phase"])          # glid, vingarna böjer lite
	if g["flap"] > 0.0:
		g["wing_ph"] = g["wing_ph"] + delta * TAU * 2.6
		up = sin(g["wing_ph"]) * 0.62 + 0.12
		if g["wing_ph"] >= TAU:
			g["wing_ph"] = g["wing_ph"] - TAU
			g["flap"] = g["flap"] - 1.0
	_wings(n, "Gull", up)


# ---------------------------------------------------------------- tornseglare

func _update_flocks(delta: float, ps: float) -> void:
	_next_flock -= delta
	if _next_flock <= 0.0:
		_next_flock = _rng.randf_range(flock_interval.x, flock_interval.y)
		_flocks.append(_new_flock(ps))
	for i in range(_flocks.size() - 1, -1, -1):
		var f: Dictionary = _flocks[i]
		f["life"] = f["life"] + delta
		f["center"] = f["center"] + (f["vel"] as Vector3) * delta
		var dir: Vector3 = (f["vel"] as Vector3).normalized()
		for b in f["birds"]:
			var n: Node3D = b["node"]
			var ph: float = b["phase"]
			# Var och en svänger lite egna vägar runt flockens mitt.
			var wob := Vector3(sin(_t * 1.3 + ph) * 1.4, sin(_t * 1.9 + ph * 1.7) * 0.7, cos(_t * 1.1 + ph) * 1.4)
			var pos: Vector3 = f["center"] + (b["off"] as Vector3) + wob
			var vel: Vector3 = dir * f["speed"] + Vector3(cos(_t * 1.3 + ph) * 1.8, cos(_t * 1.9 + ph * 1.7) * 1.3, -sin(_t * 1.1 + ph) * 1.5)
			n.transform = Transform3D(_face(vel, sin(_t * 1.3 + ph) * 0.5).scaled(n.scale), pos)
			# Tornseglare: snabba vingslag i korta serier, sedan glid.
			var cyc := fmod(_t * 0.9 + ph, 1.0)
			var up := 0.05
			if cyc < 0.55:
				up = sin(_t * TAU * 9.0 + ph * 3.0) * 0.55
			_wings(n, "Swift", up)
		if f["life"] > f["max_life"]:
			for b in f["birds"]:
				(b["node"] as Node).queue_free()
			_flocks.remove_at(i)


func _new_flock(ps: float) -> Dictionary:
	var s := ps + _rng.randf_range(40.0, 60.0)
	var dir := 1.0 if _rng.randf() < 0.5 else -1.0
	var speed := _rng.randf_range(10.0, 13.0)
	# Startar vid sidan och korsar vägen ~25 m framför åkaren (som hinner ikapp en bit).
	var start := _pt(s, -40.0 * dir, _rng.randf_range(2.5, 6.0))
	var vel := (_right(s) * dir + _fwd(s) * _rng.randf_range(-0.2, 0.2)).normalized() * speed
	var f := {"center": start, "vel": vel, "speed": speed, "life": 0.0, "max_life": 85.0 / speed, "birds": []}
	for k in _rng.randi_range(6, 13):
		var n := _spawn("Swift")
		n.scale = Vector3.ONE * _rng.randf_range(1.7, 2.1)
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var off := Vector3(_rng.randf_range(-4.0, 4.0), _rng.randf_range(-1.5, 1.5), _rng.randf_range(-4.0, 4.0))
		n.position = start + off
		n.reset_physics_interpolation()
		f["birds"].append({"node": n, "off": off, "phase": _rng.randf_range(0.0, TAU)})
	return f


# ---------------------------------------------------------------- djur längs vägen

func _update_ground(delta: float, ps: float) -> void:
	if _next_ground_s < 0.0:
		_next_ground_s = ps + 25.0
	while _next_ground_s < ps + 160.0:
		_spawn_ground(_next_ground_s)
		_next_ground_s += _rng.randf_range(ground_spacing.x, ground_spacing.y)
	var pp := _player_pos()
	var plat: float = _player.get("lateral")
	var speed: float = _player.get("forward_speed")
	for i in range(_ground.size() - 1, -1, -1):
		var a: Dictionary = _ground[i]
		match a["kind"]:
			"cat": _update_cat(a, delta, pp, ps, plat, speed)
			"gull": _update_perched_gull(a, delta, pp, ps)
			"butterfly": _update_butterfly(a, delta)
		var done: bool = a["s"] < ps - 25.0 or a.get("gone", false)
		if done:
			(a["node"] as Node).queue_free()
			_ground.remove_at(i)


func _spawn_ground(s: float) -> void:
	if s > preload("res://scripts/course.gd").PIER_S - 6.0:
		return                       # inga djur ute på bryggan
	var r := _rng.randf()
	if r < 0.36:
		var on_wall := _rng.randf() < 0.3
		_ground.append(_new_cat(s, on_wall))
	elif r < 0.62:
		for k in _rng.randi_range(1, 3):
			_ground.append(_new_perched_gull(s + k * _rng.randf_range(0.8, 1.6)))
	else:
		var lat := -(RC.ROAD_HALF + RC.WALL_W + _rng.randf_range(0.4, 1.1))
		for k in _rng.randi_range(1, 3):
			_ground.append(_new_butterfly(s + _rng.randf_range(-2.0, 2.0), lat))


# Katt ------------------------------------------------------------------

func _cat_material(src: Material, variant: int, light: bool) -> Material:
	var key := "%d_%s" % [variant, light]
	if not _cat_mats.has(key):
		var m := (src as ShaderMaterial).duplicate() as ShaderMaterial
		var c: Color = CAT_COLORS[variant][1 if light else 0]
		m.set_shader_parameter("albedo", c)
		m.set_shader_parameter("patch_color", c.darkened(0.12))
		m.set_shader_parameter("patch_amount", 0.0 if light else 0.35)
		_cat_mats[key] = m
	return _cat_mats[key]


func _new_cat(s: float, on_wall: bool) -> Dictionary:
	var n := _spawn("Cat")
	var variant := _rng.randi() % CAT_COLORS.size()
	for mi in [n] + n.find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		for i in m3.mesh.get_surface_count():
			var mat_name := String(m3.mesh.surface_get_material(i).resource_name)
			if mat_name == "Env_CatFur" or mat_name == "Env_CatLight":
				m3.set_surface_override_material(i, _cat_material(m3.get_surface_override_material(i), variant, mat_name == "Env_CatLight"))
	var lat := -(RC.ROAD_HALF + RC.WALL_W * 0.5) if on_wall else RC.ROAD_HALF + _rng.randf_range(0.75, 1.0)
	var h := RC.WALL_H if on_wall else RC.SIDEWALK_H
	var base := _pt(s, lat, h)
	# Tittar mest ut mot vägen, lite snett.
	var to_road := -_right(s) * signf(lat)
	var yaw_dir := to_road.rotated(Vector3.UP, _rng.randf_range(-0.9, 0.9))
	var sc := _rng.randf_range(0.95, 1.15)
	n.transform = Transform3D(_face(yaw_dir).scaled(Vector3.ONE * sc), base)
	n.reset_physics_interpolation()
	return {"kind": "cat", "node": n, "s": s, "lat": lat, "wall": on_wall, "base": base, "basis": n.basis,
			"phase": _rng.randf_range(0.0, TAU), "head_yaw": 0.0, "head_pitch": 0.0,
			"look_t": 0.0, "look": Vector2.ZERO, "hop": -1.0, "hop_from": base, "hop_to": base}


func _update_cat(a: Dictionary, delta: float, pp: Vector3, ps: float, plat: float, speed: float) -> void:
	var n: Node3D = a["node"]
	var ph: float = a["phase"]
	var head := n.get_node_or_null("Cat_Head") as Node3D
	var tail := n.get_node_or_null("Cat_Tail") as Node3D
	# Svansen sveper sakta längs marken, ibland ett snabbare vift.
	if tail:
		var flick := maxf(0.0, sin(_t * 0.37 + ph)) ** 6.0
		tail.rotation = Vector3(0.0, sin(_t * 1.2 + ph) * 0.3 + sin(_t * 6.0 + ph) * 0.25 * flick, 0.0)
	# Andning.
	var breathe := 1.0 + 0.012 * sin(_t * 2.2 + ph)
	# Blicken: följer åkaren när hon är nära, annars tittar katten sig omkring.
	var to_p := pp - (n.position + n.basis.y.normalized() * 0.25)
	var local: Vector3 = (n.basis.orthonormalized().inverse() * to_p)
	var want := Vector2.ZERO
	if to_p.length() < 24.0 and local.z < 6.0:
		want = Vector2(atan2(-local.x, -local.z), atan2(local.y, Vector2(local.x, local.z).length()))
	else:
		a["look_t"] = a["look_t"] - delta
		if a["look_t"] <= 0.0:
			a["look_t"] = _rng.randf_range(1.5, 4.0)
			a["look"] = Vector2(_rng.randf_range(-0.9, 0.9), _rng.randf_range(-0.15, 0.25))
		want = a["look"]
	want.x = clampf(want.x, -1.25, 1.25)
	want.y = clampf(want.y, -0.4, 0.45)
	var k := 1.0 - exp(-5.0 * delta)
	a["head_yaw"] = lerpf(a["head_yaw"], want.x, k)
	a["head_pitch"] = lerpf(a["head_pitch"], want.y, k)
	if head:
		head.rotation = Vector3(a["head_pitch"], a["head_yaw"], sin(_t * 0.8 + ph) * 0.06)
	# Skuttar undan från vägen om åkaren susar förbi alldeles intill.
	if a["hop"] < 0.0 and not a["wall"] and absf(a["s"] - ps) < 4.0 and absf(a["lat"] - plat) < 1.7 and speed > 5.0:
		a["hop"] = 0.0
		a["hop_from"] = n.position
		a["hop_to"] = n.position + _right(a["s"]) * signf(a["lat"]) * 0.35 + _fwd(a["s"]) * _rng.randf_range(-0.4, 0.4)
	var pos: Vector3 = a["base"]
	if a["hop"] >= 0.0 and a["hop"] < 1.0:
		a["hop"] = minf(a["hop"] + delta / 0.38, 1.0)
		var u: float = a["hop"]
		pos = (a["hop_from"] as Vector3).lerp(a["hop_to"], u) + Vector3.UP * sin(PI * u) * 0.22
		if u >= 1.0:
			a["base"] = a["hop_to"]
	n.transform = Transform3D((a["basis"] as Basis).orthonormalized().scaled(Vector3(1.0, breathe, 1.0) * (a["basis"] as Basis).get_scale()), pos)


# Mås på murkrönet --------------------------------------------------------

func _new_perched_gull(s: float) -> Dictionary:
	var n := _spawn("Gull")
	var lat := -(RC.ROAD_HALF + RC.WALL_W * 0.5) + _rng.randf_range(-0.08, 0.08)
	var base := _pt(s, lat, RC.WALL_H + GULL_PERCH)
	var dir := _fwd(s).rotated(Vector3.UP, _rng.randf_range(-2.5, 2.5))
	n.scale = Vector3.ONE * _rng.randf_range(0.95, 1.1)
	n.transform = Transform3D(_face(dir).scaled(n.scale), base)
	_wings(n, "Gull", 0.0, 1.0)
	n.reset_physics_interpolation()
	return {"kind": "gull", "node": n, "s": s, "base": base, "dir": dir, "phase": _rng.randf_range(0.0, TAU),
			"turn_t": _rng.randf_range(1.0, 4.0), "fly": -1.0, "vel": Vector3.ZERO,
			"wary": _rng.randf_range(9.0, 16.0), "wing_ph": 0.0}


func _update_perched_gull(a: Dictionary, delta: float, _pp: Vector3, ps: float) -> void:
	var n: Node3D = a["node"]
	if a["fly"] < 0.0:
		# Sitter: vänder sig ibland, små nickar. Lyfter när åkaren kommer nära.
		a["turn_t"] = a["turn_t"] - delta
		if a["turn_t"] <= 0.0:
			a["turn_t"] = _rng.randf_range(1.5, 4.5)
			a["dir"] = (a["dir"] as Vector3).rotated(Vector3.UP, _rng.randf_range(-1.2, 1.2))
		var cur := -n.basis.z.normalized()
		var d := cur.slerp((a["dir"] as Vector3).normalized(), 1.0 - exp(-4.0 * delta))
		var bob := absf(sin(_t * 1.5 + a["phase"])) * 0.006
		n.transform = Transform3D(_face(d).scaled(n.scale), (a["base"] as Vector3) + Vector3.UP * bob)
		_wings(n, "Gull", 0.0, 1.0)
		if (a["s"] - ps) < a["wary"] and (a["s"] - ps) > -3.0:
			a["fly"] = 0.0
			var away := -_right(a["s"])       # ut över havet
			a["vel"] = away * 2.5 + _fwd(a["s"]) * _rng.randf_range(0.5, 2.5) + Vector3.UP * 2.8
			n.get_node("Gull_Legs").visible = false
		return
	# Lyfter: vingarna fälls ut, kraftiga slag, stiger ut över stupet.
	a["fly"] = a["fly"] + delta
	var t: float = a["fly"]
	var v: Vector3 = a["vel"]
	var target: Vector3 = -_right(a["s"]) * 6.5 + _fwd(a["s"]) * 2.0 + Vector3.UP * 1.6
	v = v.lerp(target, 1.0 - exp(-0.8 * delta))
	a["vel"] = v
	n.position += v * delta
	var unfold := clampf(1.0 - t / 0.18, 0.0, 1.0)
	a["wing_ph"] = a["wing_ph"] + delta * TAU * (4.2 if t < 1.6 else 2.4)
	var up := sin(a["wing_ph"]) * (0.75 if t < 1.6 else 0.45) + 0.1
	if t > 3.2:
		up = 0.1 + 0.04 * sin(_t * 1.6)        # glider bort
	n.basis = _face(v, sin(t * 1.3) * 0.15).scaled(n.scale)
	_wings(n, "Gull", up, unfold)
	if t > 14.0:
		a["gone"] = true


# Fjäril ----------------------------------------------------------------

func _new_butterfly(s: float, lat: float) -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	var col: Color = BUTTERFLY_COLORS[_rng.randi() % BUTTERFLY_COLORS.size()]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 1.0
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.12, 0.1, 0.1)
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.006
	cap.height = 0.035
	body.mesh = cap
	body.material_override = body_mat
	body.rotation.x = PI * 0.5
	root.add_child(body)
	for side in [-1.0, 1.0]:
		var hinge := Node3D.new()
		hinge.name = "WingR" if side > 0.0 else "WingL"
		root.add_child(hinge)
		for part in [[Vector3(0.024, 0.0, -0.008), Vector3(0.042, 0.002, 0.032)],
				[Vector3(0.018, 0.0, 0.016), Vector3(0.03, 0.002, 0.022)]]:
			var w := MeshInstance3D.new()
			var bx := BoxMesh.new()
			bx.size = part[1]
			w.mesh = bx
			w.material_override = mat
			w.position = Vector3((part[0] as Vector3).x * side, 0.0, (part[0] as Vector3).z)
			w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			hinge.add_child(w)
	var anchor := _pt(s, lat, _rng.randf_range(0.6, 1.3))
	root.position = anchor
	root.reset_physics_interpolation()
	return {"kind": "butterfly", "node": root, "s": s, "anchor": anchor, "phase": _rng.randf_range(0.0, 100.0),
			"last": anchor, "rate": _rng.randf_range(9.0, 13.0)}


func _update_butterfly(a: Dictionary, delta: float) -> void:
	var n: Node3D = a["node"]
	var ph: float = a["phase"]
	var t := _t * 0.55 + ph
	# Fladdrig, oregelbunden bana kring busken.
	var off := Vector3(sin(t * 1.1) * 0.9 + sin(t * 2.7) * 0.3, sin(t * 1.9) * 0.25 + sin(t * 5.3) * 0.08,
			cos(t * 0.9) * 1.1 + sin(t * 2.3) * 0.35)
	var pos: Vector3 = (a["anchor"] as Vector3) + off
	var vel: Vector3 = (pos - (a["last"] as Vector3)) / maxf(delta, 0.001)
	a["last"] = pos
	var flat := Vector3(vel.x, 0.0, vel.z)
	n.transform = Transform3D(_face(flat if flat.length() > 0.01 else Vector3.FORWARD), pos)
	var flap := sin(_t * TAU * a["rate"] + ph) * 1.1 + 0.35
	var wl := n.get_node("WingL") as Node3D
	var wr := n.get_node("WingR") as Node3D
	wr.rotation = Vector3(0.0, 0.0, flap)
	wl.rotation = Vector3(0.0, 0.0, -flap)
