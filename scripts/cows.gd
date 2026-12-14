extends Node3D
## Korsande kor på alpvägen – ett rörligt hinder i några utvalda sektioner av backen.
##
## Skapas av hazards.gd (bara på alpvägen) och ligger som dess barn, så origin shift följer med.
## Korna går långsamt tvärs över vägen, betar en stund i vägrenen och vänder tillbaka.
## Vad som händer med åkaren avgörs av trickmodulen (alpine_tricks.gd):
##   krock på marken     -> on_cow_hit(): snubbla, tappa farten, kombon bryts (ingen vurpa)
##   över kon i luften   -> on_cow_passed(true):  "Kohopp!"
##   tätt förbi i sladd  -> on_cow_passed(false): "Sladd runt kon!"
## Ett hopp med en ko rakt fram blir extra högt (cow_ahead()), så ett vältajmat hopp går över.
##
## Modellen byggs av enkla former med hörnfärger: en kropp + fyra ben + huvud + svans per ko,
## samma toon-material för allt (få draw calls på mobilen). Benen och huvudet animeras här.

const RC := preload("res://scripts/road_chunk.gd")
const COURSE := preload("res://scripts/course.gd")
const TOON := preload("res://shaders/toon.gdshader")

@export var sections := 3                   ## Så många sektioner med kor per åk.
@export var first_s := 300.0                ## Inga kor i början av backen (m).
@export var finish_margin := 170.0          ## ... och inte de sista metrarna före målet.
@export var section_gap := 260.0            ## Minsta avstånd mellan två sektioner (m).
@export var walk_speed := 0.95              ## Kornas gångfart tvärs över vägen (m/s).
@export var graze_time := Vector2(1.2, 3.0) ## Så länge de betar i vägrenen innan de vänder (s).
@export var cow_height := 0.85              ## Fötterna måste vara så högt för att gå fri (m).
@export var pass_margin := 1.6              ## "Tätt förbi" = inom så här många meter i sidled.
@export var warn_dist := 75.0               ## Varningen "Kor på vägen!" kommer så långt före (m).

const BODY_HALF_LEN := 1.0      # halva kroppens längd (nos till svans ~2 m)
const BODY_HALF_W := 0.38
const ROAM := RC.ROAD_HALF + 1.1    # korna går ut i vägrenen på båda sidor innan de vänder

## Sektionernas början (s), slumpade vid start.
var section_s: Array = []
## Korna som finns just nu: {s, lat, dir, yaw, wait, phase, node, legs, head, tail, hit, passed, startle}
var cows: Array = []

var _road: Node
var _player: Node
var _game: Node
var _rng := RandomNumberGenerator.new()
var _spawned := {}
var _warned := {}
var _prev_ps := 0.0
var _mat: ShaderMaterial
var _began := false
var _meshes := {}


func setup(road: Node, player: Node, game: Node) -> void:
	_road = road
	_player = player
	_game = game


func _ready() -> void:
	_rng.randomize()
	_mat = ShaderMaterial.new()
	_mat.shader = TOON
	_mat.set_shader_parameter("albedo", Color.WHITE)
	_mat.set_shader_parameter("use_vertex_color", true)
	_mat.set_shader_parameter("patch_amount", 0.0)
	_mat.set_shader_parameter("paint_strength", 0.04)
	_mat.set_shader_parameter("rim_strength", 0.25)
	_build_meshes()
	_pick_sections()


func _pick_sections() -> void:
	section_s.clear()
	var lo := first_s
	var hi := COURSE.FINISH_S - finish_margin
	var tries := 0
	while section_s.size() < sections and tries < 200:
		tries += 1
		var s := _rng.randf_range(lo, hi)
		var ok := true
		for o in section_s:
			if absf(s - float(o)) < section_gap:
				ok = false
		if ok:
			section_s.append(s)
	section_s.sort()


## Ligger s i (eller nära) en kosektion? hazards.gd lägger inga andra hinder där.
func near_section(s: float, margin := 30.0) -> bool:
	for o in section_s:
		if s > float(o) - margin and s < float(o) + 14.0 + margin:
			return true
	return false


## Står en ko på marken inom dist meter rakt fram (används för det höga hoppet)?
func cow_ahead(s: float, lat: float, dist: float) -> bool:
	for c in cows:
		var ds: float = c["s"] - s
		if ds > 0.0 and ds < dist and not c["hit"] and absf(c["lat"] - lat) < _ext(c).y + 0.6:
			return true
	return false


## Alla kor bort (nytt åk) och nya sektioner.
func reset() -> void:
	_began = false
	for c in cows:
		(c["node"] as Node).queue_free()
	cows.clear()
	_spawned.clear()
	_warned.clear()
	_prev_ps = 0.0
	_pick_sections()


## En ko vid (s, lat) som går åt dir (+1 = mot höger). Används av sektionerna och av testerna.
func spawn_cow(s: float, lat: float, dir: float, walking := true) -> Dictionary:
	var root := Node3D.new()
	root.name = "Cow"
	add_child(root)
	var body := _mi(root, _meshes["body"], Transform3D())
	body.name = "Body"
	var legs := []
	for p in [Vector3(-0.2, 0.82, -0.52), Vector3(0.2, 0.82, -0.52), Vector3(-0.2, 0.82, 0.55), Vector3(0.2, 0.82, 0.55)]:
		legs.append(_mi(root, _meshes["leg"], Transform3D(Basis(), p)))
	var head := _mi(root, _meshes["head"], Transform3D(Basis(), Vector3(0.0, 1.12, -0.82)))
	var tail := _mi(root, _meshes["tail"], Transform3D(Basis(), Vector3(0.0, 1.22, 0.98)))
	var c := {"s": s, "lat": lat, "dir": dir, "yaw": 0.0 if dir > 0.0 else PI, "wait": 0.0 if walking else 999.0,
			"phase": _rng.randf() * TAU, "node": root, "legs": legs, "head": head, "tail": tail,
			"hit": false, "passed": false, "startle": 0.0, "graze": 0.0}
	cows.append(c)
	_place(c, 0.0)
	root.reset_physics_interpolation()
	return c


# ---------------------------------------------------------------- uppdatering

func _physics_process(delta: float) -> void:
	if _road == null or _player == null:
		return
	var ps: float = _road.player_s()    # nytt åk: hazards.gd anropar reset()
	if not _began:
		# Start från en checkpoint: sektionerna bakom spelaren är redan passerade.
		_began = true
		for i in section_s.size():
			if section_s[i] < ps + 30.0:
				_spawned[i] = true
				_warned[i] = true
	# Sektionerna: en ko eller två dyker upp en bit fram, med en varning först.
	for i in section_s.size():
		var s0: float = section_s[i]
		if not _spawned.has(i) and ps > s0 - 150.0:
			_spawned[i] = true
			var n := 1 if _rng.randf() < 0.45 else 2
			for k in n:
				var dir := 1.0 if _rng.randf() < 0.5 else -1.0
				spawn_cow(s0 + k * _rng.randf_range(6.0, 10.0), _rng.randf_range(-ROAM, ROAM) * 0.8, dir)
		if not _warned.has(i) and ps > s0 - warn_dist:
			_warned[i] = true
			if _game and _game.has_method("hazard_event"):
				_game.hazard_event("Kor på vägen!", 0, false)
	var active: bool = _player.get("active") and not _player.get("is_crashed")
	for i in range(cows.size() - 1, -1, -1):
		var c: Dictionary = cows[i]
		if c["s"] < ps - 40.0:
			(c["node"] as Node).queue_free()
			cows.remove_at(i)
			continue
		_walk(c, delta)
		_place(c, delta)
		if active:
			_check_player(c, ps)
	_prev_ps = ps


func _walk(c: Dictionary, delta: float) -> void:
	if c["startle"] > 0.0:
		# Skrämd: travar snabbt bort från vägens mitt.
		c["startle"] = maxf(c["startle"] - delta, 0.0)
		c["lat"] = clampf(c["lat"] + c["dir"] * walk_speed * 2.6 * delta, -ROAM - 1.0, ROAM + 1.0)
		c["phase"] += delta * 13.0
		return
	if c["wait"] > 0.0:
		c["wait"] -= delta
		c["graze"] = minf(c["graze"] + delta * 1.5, 1.0)
		if c["wait"] <= 0.0:
			c["dir"] = -c["dir"]
		return
	c["graze"] = maxf(c["graze"] - delta * 2.0, 0.0)
	c["lat"] += c["dir"] * walk_speed * delta
	c["phase"] += delta * walk_speed * 5.5
	if absf(c["lat"]) > ROAM and signf(c["lat"]) == c["dir"]:
		c["wait"] = _rng.randf_range(graze_time.x, graze_time.y)


func _place(c: Dictionary, delta: float) -> void:
	var s: float = c["s"]
	var lat: float = c["lat"]
	var h := -0.04 if absf(lat) > RC.ROAD_HALF else 0.0
	var a := to_local(_road.world_point(s - 0.5, lat, h))
	var b := to_local(_road.world_point(s + 0.5, lat, h))
	var fwd := (b - a).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var road_b := Basis(right, Vector3.UP, -fwd)
	# Kon tittar åt det håll den går: yaw 0 = mot vägens högerkant.
	var target: float = -PI * 0.5 if c["dir"] > 0.0 else PI * 0.5
	c["yaw"] = lerp_angle(c["yaw"], target, 1.0 - exp(-3.0 * delta)) if delta > 0.0 else target
	var bob := 0.0
	if c["startle"] > 0.0:
		bob = absf(sin(c["phase"] * 0.5)) * 0.18
	var node: Node3D = c["node"]
	node.transform = Transform3D(road_b * Basis(Vector3.UP, c["yaw"]), (a + b) * 0.5 + Vector3.UP * bob)
	# Benen: diagonala par i takt, stilla när kon betar.
	var moving: bool = c["wait"] <= 0.0 or c["startle"] > 0.0
	var swing := sin(c["phase"]) * (0.42 if moving else 0.0)
	var legs: Array = c["legs"]
	for i in 4:
		var sgn := 1.0 if i == 0 or i == 3 else -1.0
		var leg: MeshInstance3D = legs[i]
		leg.basis = Basis(Vector3.RIGHT, swing * sgn)
	# Huvudet: ner mot gräset när den betar, guppar lite när den går.
	var head: MeshInstance3D = c["head"]
	head.basis = Basis(Vector3.RIGHT, -0.75 * c["graze"] + 0.05 * sin(c["phase"] * 2.0))
	var tail: MeshInstance3D = c["tail"]
	tail.basis = Basis(Vector3.FORWARD, 0.25 * sin(_t() * 2.3 + c["phase"]))


func _t() -> float:
	return Time.get_ticks_msec() * 0.001


## Kons halva utbredning i (s, sidled) efter hur den står vriden.
func _ext(c: Dictionary) -> Vector2:
	var across := absf(sin(c["yaw"]))      # 1 = står tvärs över vägen
	return Vector2(across * BODY_HALF_W + (1.0 - across) * BODY_HALF_LEN,
			across * BODY_HALF_LEN + (1.0 - across) * BODY_HALF_W)


func _check_player(c: Dictionary, ps: float) -> void:
	if c["hit"] or c["passed"]:
		return
	var plat: float = _player.get("lateral")
	var air: float = float(_player.get("air_height")) - float(_player.get("ground_height"))
	var e := _ext(c)
	var ds: float = ps - c["s"]
	var dl: float = plat - c["lat"]
	if absf(ds) < e.x + 0.3 and absf(dl) < e.y + 0.22 and air < cow_height:
		c["hit"] = true
		c["startle"] = 1.6
		c["wait"] = 0.0
		c["dir"] = signf(c["lat"] - plat) if absf(c["lat"] - plat) > 0.05 else c["dir"]
		var tricks = _player.get("alpine_tricks")
		if tricks:
			tricks.on_cow_hit()
		else:
			_player.call("stumble")
		return
	if _prev_ps < c["s"] and ps >= c["s"]:
		c["passed"] = true
		if absf(dl) < e.y + pass_margin:
			var tricks = _player.get("alpine_tricks")
			if tricks:
				tricks.on_cow_passed(air >= cow_height and absf(dl) < e.y + 0.4)
			if air < cow_height:
				c["startle"] = 0.8           # kon hoppar till när man susar förbi


# ---------------------------------------------------------------- modellen

func _mi(parent: Node3D, mesh: Mesh, xf: Transform3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat
	mi.transform = xf
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Ett ArrayMesh med alla delar [mesh, transform, färg] ihopslagna (hörnfärg per del).
static func _merge(parts: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for part in parts:
		var arr: Array = (part[0] as Mesh).surface_get_arrays(0)
		var xf: Transform3D = part[1]
		var col: Color = part[2]
		var base := verts.size()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for i in v.size():
			verts.append(xf * v[i])
			norms.append((xf.basis * n[i]).normalized())
			cols.append(col)
		var ii: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for i in ii:
			idx.append(base + i)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = norms
	out[Mesh.ARRAY_COLOR] = cols
	out[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return m


static func _sph(r: float, seg := 12) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = seg
	m.rings = maxi(seg >> 1, 4)
	return m


static func _cap(r: float, h: float, seg := 10) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = seg
	m.rings = 3
	return m


static func _cyl(r0: float, r1: float, h: float, seg := 10) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = r0
	m.bottom_radius = r1
	m.height = h
	m.radial_segments = seg
	m.rings = 1
	return m


static func _boxm(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


## Simmentalare: rödbrun med vitt huvud och vit buk, horn och en koskälla. -Z = framåt.
func _build_meshes() -> void:
	var brown := Color(0.62, 0.46, 0.38)
	var white := Color(0.97, 0.94, 0.88)
	var dark := Color(0.32, 0.25, 0.22)
	var pink := Color(0.93, 0.68, 0.64)
	var horn := Color(0.93, 0.87, 0.70)
	var gold := Color(0.95, 0.74, 0.30)
	var along := Basis(Vector3.RIGHT, PI * 0.5)       # kapslar ligger längs z
	_meshes["body"] = _merge([
		[_cap(0.4, 1.85, 14), Transform3D(along.scaled(Vector3(1.0, 1.0, 1.08)), Vector3(0.0, 1.0, 0.05)), brown],
		[_sph(0.36, 12), Transform3D(Basis().scaled(Vector3(0.95, 0.6, 1.9)), Vector3(0.0, 0.8, 0.05)), white],
		[_sph(0.3, 12), Transform3D(Basis().scaled(Vector3(1.2, 0.9, 0.9)), Vector3(0.0, 1.12, -0.62)), brown],   # nacke/manke
		[_sph(0.13, 8), Transform3D(Basis(), Vector3(0.0, 0.66, 0.5)), pink],                                      # juver
		[_boxm(Vector3(0.5, 0.05, 0.07)), Transform3D(Basis(Vector3.RIGHT, 0.5), Vector3(0.0, 0.98, -0.82)), dark], # halsband
		[_cyl(0.07, 0.1, 0.16, 10), Transform3D(Basis(), Vector3(0.0, 0.8, -0.86)), gold],                         # skälla
	])
	_meshes["leg"] = _merge([
		[_cap(0.09, 0.86, 8), Transform3D(Basis(), Vector3(0.0, -0.4, 0.0)), brown],
		[_cyl(0.085, 0.1, 0.12, 8), Transform3D(Basis(), Vector3(0.0, -0.78, 0.0)), dark],
	])
	_meshes["head"] = _merge([
		[_sph(0.22, 12), Transform3D(Basis().scaled(Vector3(0.95, 1.0, 1.35)), Vector3(0.0, 0.02, -0.2)), white],
		[_boxm(Vector3(0.3, 0.22, 0.2)), Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(0.0, -0.1, -0.45)), pink],   # mule
		[_sph(0.035, 6), Transform3D(Basis(), Vector3(-0.08, -0.08, -0.56)), dark],
		[_sph(0.035, 6), Transform3D(Basis(), Vector3(0.08, -0.08, -0.56)), dark],
		[_sph(0.04, 6), Transform3D(Basis(), Vector3(-0.17, 0.08, -0.3)), dark],                                     # ögon
		[_sph(0.04, 6), Transform3D(Basis(), Vector3(0.17, 0.08, -0.3)), dark],
		[_sph(0.12, 8), Transform3D(Basis(Vector3.FORWARD, 0.35).scaled(Vector3(1.2, 0.45, 0.7)), Vector3(-0.3, 0.1, -0.05)), brown],  # öron
		[_sph(0.12, 8), Transform3D(Basis(Vector3.FORWARD, -0.35).scaled(Vector3(1.2, 0.45, 0.7)), Vector3(0.3, 0.1, -0.05)), brown],
		[_cyl(0.012, 0.04, 0.22, 6), Transform3D(Basis(Vector3.FORWARD, 0.9), Vector3(-0.2, 0.24, -0.08)), horn],   # horn
		[_cyl(0.012, 0.04, 0.22, 6), Transform3D(Basis(Vector3.FORWARD, -0.9), Vector3(0.2, 0.24, -0.08)), horn],
		[_sph(0.1, 8), Transform3D(Basis().scaled(Vector3(1.4, 0.7, 1.0)), Vector3(0.0, 0.2, -0.12)), brown],        # pannlugg
	])
	_meshes["tail"] = _merge([
		[_cap(0.03, 0.75, 6), Transform3D(Basis(Vector3.RIGHT, 0.12), Vector3(0.0, -0.36, 0.04)), brown],
		[_sph(0.07, 8), Transform3D(Basis().scaled(Vector3(1.0, 1.6, 1.0)), Vector3(0.0, -0.76, 0.08)), dark],
	])


## En ko för shader-uppvärmningen på webben (anroparen frigör noden).
func warmup_node() -> Node3D:
	var root := Node3D.new()
	_mi(root, _meshes["body"], Transform3D())
	add_child(root)                    # shader_warmup.gd flyttar noden från sin förälder
	return root
