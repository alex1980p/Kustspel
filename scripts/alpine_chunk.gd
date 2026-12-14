extends Node3D
## En 60 m vägbit på alpvägen (scenes/AlpineLevel.tscn, byggs av alpine_road.gd).
##
## Medvetet lite 3D-geometri, så att mobilen håller 60 FPS: allt i vägbiten är tre ritanrop
## (terrängen i en mesh med några ytor, räcke + stolpar + ledningar i en mesh, elstolparna).
## Resten av miljön – dalen långt nere, klippor, kullar, berget och molnen – är målade
## kulisser (alpine_backdrop.gd).
##
## Tvärsnitt (lat = sidoläge från vägens mitt, höger = +, h = höjd över vägytan):
##   vänster: dalsidan. Grus, ett lågt vägräcke (grindbart), en smal gräsren och sedan en
##            gräsbrant som stupar ner mot dalen.
##   mitten:  5 m asfalt (samma bredd som kustvägen – spelaren styr inom RC.ROAD_HALF) med
##            heldragna vita kantlinjer och streckad gul mittlinje.
##   höger:   bergsidan. Grus, gräsren med elstolpar och en slänt som stiger upp mot klipporna.

const RC := preload("res://scripts/road_chunk.gd")
const COURSE := preload("res://scripts/course.gd")
const ENV := preload("res://scripts/env_library.gd")
const PLATFORM := preload("res://scripts/platform.gd")
const FINISH := preload("res://scenes/FinishLine.tscn")
const TOON := preload("res://shaders/toon.gdshader")
const ROAD_SHADER := preload("res://shaders/road.gdshader")
const ROAD_ALBEDO := preload("res://textures/road_albedo.png")
const ROAD_NORMAL := preload("res://textures/road_normal.png")
const ROAD_ROUGH := preload("res://textures/road_roughness.png")

const CHUNK_LENGTH := RC.CHUNK_LENGTH
const SAMPLE_STEP := 2.0
const HALF := RC.ROAD_HALF
const RAIL_LAT := -RC.RAIL_LAT        ## Vägräcket står på dalsidan (vänster).
const RAIL_H := RC.RAIL_H             ## Räckets överkant = grindkanten.
const POST_SPACING := 2.5
const POLE_LAT := 4.9                 ## Elstolparna på bergsidan (höger).
const POLE_SPACING := 30.0
const WIRE_SEGMENTS := 8
const WIRE_SAG := 1.1
const FINISH_GAP := Vector2(-26.0, 34.0)   ## Inget räcke runt målportalen (publiken står där).

const SURFACES := ["road", "gravel", "grass", "slope_down", "slope_up"]

static var _mats := {}

var path            # road_path.gd
var s0 := 0.0
var index := 0
var grass_pending := false   # (samma namn som kustens vägbitar: byggs klart i portioner)
var _origin: PackedFloat64Array
var _rows: Array[Dictionary] = []
var _ss: Array[float] = []
var _terrain: ArrayMesh
var _jobs: Array[Callable] = []


func setup(idx: int, road_path, start_s: float, defer := false) -> void:
	path = road_path
	s0 = start_s
	index = idx
	_origin = path.pos64(s0)
	_ensure_materials()
	_jobs = [_begin_terrain]
	for key in SURFACES:
		_jobs.append(_terrain_surface.bind(key))
	_jobs.append(_build_hardware)
	_jobs.append(_build_poles)
	if _has_finish():
		_jobs.append(_place_finish)
	if defer:
		grass_pending = true
	else:
		while not _jobs.is_empty():
			_jobs.pop_front().call()


## Ett byggsteg per bildruta (vägbitar långt fram). Returnerar true när vägbiten är klar.
func build_step(_deadline: int) -> bool:
	if not _jobs.is_empty():
		_jobs.pop_front().call()
	return _jobs.is_empty()


func _has_finish() -> bool:
	return COURSE.FINISH_S >= s0 and COURSE.FINISH_S < s0 + CHUNK_LENGTH


# ---------------------------------------------------------------- räcken (delas med spelaren)

## Räckessträckor i en vägbit: Vector2(s_start, s_slut). Samma slump varje gång, så att
## grindkanterna (alpine_road.grind_lines) ligger exakt där räcket ritas. Långa sträckor med
## korta öppningar, som ett riktigt vägräcke på en bergsväg.
static func rails_for(idx: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if idx < 0:
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(idx * 7919 + 13)
	var a := idx * CHUNK_LENGTH
	var b := a + CHUNK_LENGTH
	var s := a + (6.0 if idx == 0 else rng.randf_range(0.0, 8.0))
	var gap0: float = COURSE.FINISH_S + FINISH_GAP.x
	var gap1: float = COURSE.FINISH_S + FINISH_GAP.y
	while s < b - 6.0:
		var e := minf(s + rng.randf_range(18.0, 40.0), b - 0.5)
		# Klipp bort det som hamnar vid målportalen.
		if e > gap0 and s < gap1:
			if s < gap0 - 6.0:
				out.append(Vector2(s, gap0))
			s = gap1
			continue
		if e - s > 6.0:
			out.append(Vector2(s, e))
		s = e + rng.randf_range(5.0, 12.0)
	return out


# ---------------------------------------------------------------- terräng

func _sample(s: float, lat: float, h: float) -> Vector3:
	return path.local(s, _origin) + path.right(s) * lat + Vector3.UP * h


## Tvärsnittets profiler vid s: punktlistor (lat, h), från vänster till höger inom varje yta.
func _profiles(s: float) -> Dictionary:
	# Mjuka vågor längs vägen gör slänterna organiska (inga raka linjer i landskapet).
	var n1 := sin(s * 0.053 + 1.0) * 1.6 + sin(s * 0.021) * 2.4
	var n2 := sin(s * 0.11 + 2.0) * 0.5
	var n3 := sin(s * 0.037 + 0.4) * 3.0 + sin(s * 0.013 + 1.7) * 4.0
	# Innerkurvor: terrängen får inte nå så långt ut att den korsar vägen på andra sidan
	# svängen (radien kan vara under 40 m). k > 0 = högersväng = höger sida är innersidan.
	var k: float = path.curvature(s)
	var reach_r := 1e6 if k <= 0.0 else 0.7 / k
	var reach_l := 1e6 if k >= 0.0 else 0.7 / -k
	var down := PackedVector2Array([
		Vector2(-120.0 - n3, -112.0 + n1), Vector2(-62.0 - n3, -58.0 + n1), Vector2(-34.0 - n3 * 0.5, -30.0 + n1 * 0.6),
		Vector2(-17.0 - n1 * 0.4, -11.0 + n2), Vector2(-9.0 - n2, -2.6), Vector2(-6.4 - n2, -0.55 + n2 * 0.3)])
	var up := PackedVector2Array([
		Vector2(HALF, 0.0), Vector2(3.1, -0.05), Vector2(7.2 + n2, 0.25), Vector2(10.5 + n2, 1.3 + n2 * 0.5),
		Vector2(16.0 + n1 * 0.4, 3.2 + n1 * 0.25), Vector2(26.0 + n3 * 0.3, 5.0 + n1 * 0.4)])
	return {
		"road": PackedVector2Array([Vector2(-HALF, 0.0), Vector2(0.0, 0.0), Vector2(HALF, 0.0)]),
		"gravel": PackedVector2Array([Vector2(-3.25, -0.06), Vector2(-HALF, 0.0)]),
		"grass": PackedVector2Array([Vector2(-6.4 - n2, -0.55 + n2 * 0.3), Vector2(-3.25, -0.06)]),
		"slope_down": _squeeze(down, reach_l),
		"slope_up": _squeeze(up, reach_r),
	}


## Trycker ihop en profil i sidled så att den slutar inom reach meter från vägens mitt
## (höjderna behålls, så slänten blir brantare i stället för att gå igenom vägen).
static func _squeeze(prof: PackedVector2Array, reach: float) -> PackedVector2Array:
	var far := 0.0
	for p in prof:
		far = maxf(far, absf(p.x))
	if far <= reach:
		return prof
	var edge := 6.5
	var f := clampf((reach - edge) / (far - edge), 0.08, 1.0)
	var out := PackedVector2Array()
	for p in prof:
		var a := absf(p.x)
		if a > edge:
			a = edge + (a - edge) * f
		out.append(Vector2(signf(p.x) * a, p.y))
	return out


func _begin_terrain() -> void:
	_rows.clear()
	_ss.clear()
	var steps := int(CHUNK_LENGTH / SAMPLE_STEP)
	for i in steps + 1:
		var s := s0 + i * SAMPLE_STEP
		_ss.append(s)
		_rows.append(_profiles(s))
	_terrain = ArrayMesh.new()
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = _terrain
	add_child(mi)


func _terrain_surface(key: String) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in _ss.size() - 1:
		var pa: PackedVector2Array = _rows[i][key]
		var pb: PackedVector2Array = _rows[i + 1][key]
		for j in pa.size() - 1:
			var v00 := _sample(_ss[i], pa[j].x, pa[j].y)
			var v01 := _sample(_ss[i], pa[j + 1].x, pa[j + 1].y)
			var v10 := _sample(_ss[i + 1], pb[j].x, pb[j].y)
			var v11 := _sample(_ss[i + 1], pb[j + 1].x, pb[j + 1].y)
			var n := (v01 - v00).cross(v10 - v00)
			if n.length_squared() < 1e-8:
				continue
			n = n.normalized()
			# UV = (sidoläge, sträcka) i meter: vägens linjer och gräsets textur ritas i världsmått.
			var q := [[v00, Vector2(pa[j].x, _ss[i])], [v10, Vector2(pb[j].x, _ss[i + 1])], [v01, Vector2(pa[j + 1].x, _ss[i])],
				[v01, Vector2(pa[j + 1].x, _ss[i])], [v10, Vector2(pb[j].x, _ss[i + 1])], [v11, Vector2(pb[j + 1].x, _ss[i + 1])]]
			for pair in q:
				st.set_normal(n)
				st.set_uv(pair[1])
				st.add_vertex(pair[0])
	if key != "gravel":
		st.generate_tangents()
	st.commit(_terrain)
	_terrain.surface_set_material(_terrain.get_surface_count() - 1, _mats[key])


# ---------------------------------------------------------------- räcke och ledningar

## Vägräcket (balk + stolpar) och elledningarna byggs ihop till en enda mesh.
func _build_hardware() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r: Vector2 in rails_for(index):
		_rail_beam(st, r.x, r.y)
		var ps := r.x + 0.4
		while ps < r.y - 0.2:
			_box(st, _sample(ps, RAIL_LAT - 0.07, -0.08), path.right(ps), Vector3(0.09, RAIL_H - 0.02, 0.09))
			ps += POST_SPACING
	var hw := MeshInstance3D.new()
	hw.name = "GuardRail"
	hw.mesh = st.commit()
	hw.material_override = _mats["rail"]
	add_child(hw)
	# Ledningarna (tunna, utan skugga) mellan elstolparna.
	var wt := SurfaceTool.new()
	wt.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := _first_pole()
	while s < s0 + CHUNK_LENGTH:
		var t1 := _pole_transform(s)
		var t2 := _pole_transform(s + POLE_SPACING)
		for p in ENV.POLE_ATTACH:
			var a: Vector3 = t1 * p
			var b: Vector3 = t2 * p
			var prev := a
			for k in range(1, WIRE_SEGMENTS + 1):
				var f := float(k) / WIRE_SEGMENTS
				var q := a.lerp(b, f) + Vector3.DOWN * WIRE_SAG * 4.0 * f * (1.0 - f)
				_wire(wt, prev, q)
				prev = q
		s += POLE_SPACING
	var wires := MeshInstance3D.new()
	wires.name = "Wires"
	wires.mesh = wt.commit()
	wires.material_override = _mats["wire"]
	wires.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wires)


## Räckesbalken: en låg, bred plåtbalk längs vägkurvan (rak framsida, rundad topp i ljuset).
func _rail_beam(st: SurfaceTool, a: float, b: float) -> void:
	var n := maxi(1, int(ceil((b - a) / 1.0)))
	var prof := [Vector2(-0.07, RAIL_H - 0.28), Vector2(-0.07, RAIL_H), Vector2(-0.03, RAIL_H), Vector2(0.0, RAIL_H - 0.03), Vector2(0.0, RAIL_H - 0.28)]
	for i in n:
		var sa := a + (b - a) * float(i) / n
		var sb := a + (b - a) * float(i + 1) / n
		for j in prof.size() - 1:
			var p0 := _sample(sa, RAIL_LAT + 0.035 + prof[j].x, prof[j].y)
			var p1 := _sample(sa, RAIL_LAT + 0.035 + prof[j + 1].x, prof[j + 1].y)
			var p2 := _sample(sb, RAIL_LAT + 0.035 + prof[j].x, prof[j].y)
			var p3 := _sample(sb, RAIL_LAT + 0.035 + prof[j + 1].x, prof[j + 1].y)
			var nrm := (p1 - p0).cross(p2 - p0).normalized()
			for v in [p0, p2, p1, p1, p2, p3]:
				st.set_normal(nrm)
				st.add_vertex(v)
		if i == 0:
			_cap(st, sa, prof, -1.0)
		if i == n - 1:
			_cap(st, sb, prof, 1.0)


func _cap(st: SurfaceTool, s: float, prof: Array, dir: float) -> void:
	var fwd: Vector3 = path.tangent(s) * dir
	var c := _sample(s, RAIL_LAT, RAIL_H - 0.14)
	for j in prof.size() - 1:
		var a := _sample(s, RAIL_LAT + 0.035 + prof[j].x, prof[j].y)
		var b := _sample(s, RAIL_LAT + 0.035 + prof[j + 1].x, prof[j + 1].y)
		for v in [c, a, b, c, b, a]:      # båda varven: syns från båda hållen
			st.set_normal(fwd)
			st.add_vertex(v)


## En låda (stolpe) med botten i base, x-axeln längs right. Godot ritar framsidan medurs:
## en triangel (a, b, c) har normalen (c - a) × (b - a).
func _box(st: SurfaceTool, base: Vector3, right: Vector3, size: Vector3) -> void:
	var x := right.normalized() * size.x * 0.5
	var z := right.cross(Vector3.UP).normalized() * size.z * 0.5
	var hy := Vector3.UP * size.y * 0.5
	# [normal-riktning (halva lådan), u, v] med u × v = -normal.
	for f in [[x, z, hy], [-x, -z, hy], [z, -x, hy], [-z, x, hy], [hy * 2.0, x, z]]:
		var c: Vector3 = base + hy + f[0]
		if f[0] == hy * 2.0:
			c = base + hy * 2.0
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var nrm: Vector3 = (f[0] as Vector3).normalized()
		var quad := [c - u - v, c + u - v, c + u + v, c - u + v]
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_normal(nrm)
			st.add_vertex(quad[k])


func _wire(st: SurfaceTool, a: Vector3, b: Vector3) -> void:
	# Ett tunt band som vänder sig uppåt/åt sidan: syns från både vägen och kameran bakom.
	var d := (b - a).normalized()
	var side := d.cross(Vector3.UP).normalized() * 0.018
	var up := Vector3.UP * 0.018
	for w in [side, up]:
		for v in [a - w, b - w, b + w, a - w, b + w, a + w, a - w, b + w, b - w, a - w, a + w, b + w]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)


# ---------------------------------------------------------------- elstolpar

func _first_pole() -> float:
	return ceil(s0 / POLE_SPACING) * POLE_SPACING


func _pole_transform(s: float) -> Transform3D:
	var x_axis: Vector3 = path.right(s)
	return Transform3D(Basis(x_axis, Vector3.UP, x_axis.cross(Vector3.UP)), _sample(s, POLE_LAT, 0.05))


func _build_poles() -> void:
	ENV.ensure()
	var xforms: Array[Transform3D] = []
	var s := _first_pole()
	while s < s0 + CHUNK_LENGTH:
		if absf(s - COURSE.FINISH_S) > 8.0:
			xforms.append(_pole_transform(s))
		s += POLE_SPACING
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = ENV.batch_mesh(ENV.pole)
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Poles"
	mmi.multimesh = mm
	add_child(mmi)


func _place_finish() -> void:
	# Målportalen med publik och konfetti (samma som på bryggan, men mitt på vägen).
	var fin: Node3D = FINISH.instantiate()
	var x: Vector3 = path.right(COURSE.FINISH_S)
	fin.transform = Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), _sample(COURSE.FINISH_S, 0.0, 0.0))
	fin.name = "FinishLine"
	# Publiken står på den lutande marken (vägen sluttar och vägrenarna lutar).
	for crowd in fin.find_children("Crowd*", "Node3D", false, false):
		crowd.set("ground_height", _ground_y)
	add_child(fin)


## Markens höjd (världens y) under världspunkten gp: vägläge och sidoläge räknas fram från
## mittlinjen, höjden tas ur tvärsnittets profiler.
func _ground_y(gp: Vector3) -> float:
	var lp := to_local(gp)
	var s := COURSE.FINISH_S
	for i in 4:
		s += (lp - _sample(s, 0.0, 0.0)).dot(path.forward_flat(s))
	var lat := (lp - _sample(s, 0.0, 0.0)).dot(path.right(s))
	var pts: Array[Vector2] = []
	for prof: PackedVector2Array in _profiles(s).values():
		for q in prof:
			pts.append(q)
	pts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var h := pts[0].y if lat < pts[0].x else pts[-1].y
	for i in pts.size() - 1:
		if lat >= pts[i].x and lat <= pts[i + 1].x:
			var span := pts[i + 1].x - pts[i].x
			h = pts[i].y if span < 1e-4 else lerpf(pts[i].y, pts[i + 1].y, (lat - pts[i].x) / span)
			break
	return to_global(_sample(s, lat, h)).y


# ---------------------------------------------------------------- material

static func _toon(albedo: Color, patch := Color(), patch_amount := 0.0, patch_scale := 0.08, paint := 0.08) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", albedo)
	m.set_shader_parameter("patch_color", patch if patch_amount > 0.0 else albedo)
	m.set_shader_parameter("patch_amount", patch_amount)
	m.set_shader_parameter("patch_scale", patch_scale)
	m.set_shader_parameter("paint_strength", paint)
	return m


static func _ensure_materials() -> void:
	if not _mats.is_empty():
		return
	# Grå alpasfalt: samma målade vägtextur som kusten, men kallare och mörkare, med
	# heldragna vita kantlinjer och en streckad gul mittlinje (som i referensbilden).
	var road := ShaderMaterial.new()
	road.shader = ROAD_SHADER
	road.set_shader_parameter("road_albedo", ROAD_ALBEDO)
	road.set_shader_parameter("road_normal", ROAD_NORMAL)
	road.set_shader_parameter("road_roughness", ROAD_ROUGH)
	road.set_shader_parameter("toon_specular", 0.1)
	road.set_shader_parameter("road_color", Color(0.66, 0.68, 0.72))
	road.set_shader_parameter("road_patch", Color(0.56, 0.58, 0.62))
	road.set_shader_parameter("center_line", 1.0)
	road.set_shader_parameter("center_color", Color(0.96, 0.78, 0.26))
	road.set_shader_parameter("dash_length", 7.0)
	road.set_shader_parameter("edge_lines", 1.0)
	road.set_shader_parameter("edge_shade", 0.06)
	_mats["road"] = road
	_mats["gravel"] = _toon(Color(0.66, 0.62, 0.55), Color(0.55, 0.52, 0.47), 0.5, 0.6, 0.12)
	var grass := _toon(Color(0.33, 0.48, 0.23), Color(0.45, 0.52, 0.26), 0.45, 0.25, 0.08)
	RC._grass_ground(grass)
	_mats["grass"] = grass
	# Slänterna: lite mörkare och blåare grönt ner mot dalen, ljusare uppåt bergsidan.
	var down := _toon(Color(0.28, 0.44, 0.24), Color(0.38, 0.47, 0.25), 0.6, 0.035, 0.1)
	RC._grass_ground(down)
	down.set_shader_parameter("uv_scale", 1.0 / 5.0)
	_mats["slope_down"] = down
	var up := _toon(Color(0.31, 0.46, 0.22), Color(0.44, 0.45, 0.30), 0.6, 0.05, 0.1)
	RC._grass_ground(up)
	up.set_shader_parameter("uv_scale", 1.0 / 5.0)
	_mats["slope_up"] = up
	var rail := _toon(Color(0.80, 0.82, 0.84), Color(0.62, 0.60, 0.56), 0.25, 0.9, 0.04)
	rail.set_shader_parameter("toon_specular", 0.6)
	_mats["rail"] = rail
	_mats["wire"] = _toon(Color(0.15, 0.14, 0.17), Color(), 0.0, 0.08, 0.0)
