extends Node3D
## En vägbit på 60 m som byggs längs den kurviga vägkurvan (road_path.gd).
## Tvärsnitt från vänster till höger:
##   stup ner mot havet | buskremsa | låg stenmur | väg | trottoar | sluttning med hus
## Allt byggs i lokala koordinater relativt vägbitens början (chunk-origo).

const CHUNK_LENGTH := 60.0
const SAMPLE_STEP := 2.0

const ROAD_HALF := 2.5          ## Smal väg (5 m).
const WALL_W := 0.45            ## Låg stenmur mot stupet (vänster).
const WALL_H := 0.6
const VERGE := 2.6              ## Buskremsa mellan muren och stupkanten.
const SIDEWALK_W := 1.3         ## Trottoar till höger.
const SIDEWALK_H := 0.15
const CLIFF_DROP := 420.0       ## Stupet går långt ner under havsytan.
const CLIFF_RUN := 320.0        ## ...och planar ut långt ut, så vattnets djupfärg övergår mjukt.
const POLE_SPACING := 30.0

# Grindbara kanter (se player.gd): trottoarkanten, murkrönet och räcken på trottoaren.
const LEDGE_LAT := -(ROAD_HALF + 0.14)   ## Grindspåret uppe på muren, nära vägsidan.
const RAIL_LAT := ROAD_HALF + 0.38       ## Räcket står på trottoaren nära kanten.
const RAIL_H := 0.5                      ## Räckets överkant över vägytan.
const RAIL_R := 0.035
const RAIL_POST_SPACING := 2.0

const ENV := preload("res://scripts/env_library.gd")
const GRASS := preload("res://scripts/grass_library.gd")
const PLATFORM := preload("res://scripts/platform.gd")
const WIRE_SEGMENTS := 8
const WIRE_SAG := 1.1
const PALM := preload("res://scenes/props/PalmTree.tscn")
const TREE := preload("res://scenes/props/RoundTree.tscn")
const TOON := preload("res://shaders/toon.gdshader")
const ROAD_SHADER := preload("res://shaders/road.gdshader")
const ROAD_ALBEDO := preload("res://textures/road_albedo.png")
const ROAD_NORMAL := preload("res://textures/road_normal.png")
const ROAD_ROUGH := preload("res://textures/road_roughness.png")
const STONE_ALBEDO := preload("res://textures/stone_wall_albedo.png")
const STONE_NORMAL := preload("res://textures/stone_wall_normal.png")
const STONE_ROUGH := preload("res://textures/stone_wall_roughness.png")
const CAP := 0.05             ## Täckstenarnas överhäng på muren.
const GRASS_ALBEDO := preload("res://textures/grass_ground_albedo.png")
const GRASS_NORMAL := preload("res://textures/grass_ground_normal.png")
const COURSE := preload("res://scripts/course.gd")
const VILLAGE := preload("res://scripts/village_library.gd")
const CROWD := preload("res://scenes/CrowdGroup.tscn")
const FINISH := preload("res://scenes/FinishLine.tscn")
const VILLAGE_ZONE := preload("res://scenes/VillageZone.tscn")
const ALLEY := preload("res://scripts/alley.gd")
const VILLAGE_CHUNK := 20                  ## Första vägbiten i byn (COURSE.VILLAGE_S / 60).
const QUAY_TAPER := 45.0                   ## Backen sjunker ner till en kaj sista biten före bryggan.
const SHOPS := ["Café", "Glass", "Fisk & Skaldjur", "Bageri", "Hamnkrog", "Souvenirer", "Kiosk", "Sjöbod", "Rökeri", "Loppis"]

static var _mats := {}
static var _meshes := {}

var path            # road_path.gd
var s0 := 0.0       # sträckan där vägbiten börjar
var _origin: PackedFloat64Array
var _footprints: Array[Rect2] = []   # husens fotavtryck i (s, lateral), så gräset inte växer inne i husen
var _index := 0
var _village := false                # vägbit i byn: butiker, bilar, publik, båtar
var _house_end := INF                # inga hus efter den här sträckan (kajen före bryggan)
var _shop_i := 0
var _vrng := RandomNumberGenerator.new()
var _left_crowds: Array[float] = []   # där publik står på vänster sida (inga buskar där)
var _alley := false                  # en genväg (kullerstensgränd) går genom vägbiten
var _aidx := -1                      # grändens startindex (den här vägbiten eller den förra)

@onready var _props: Node3D = $Props


static func edge_x() -> float:
	return ROAD_HALF + WALL_W + VERGE


## Höjd på sluttningen till höger, som funktion av avstånd från vägens mitt.
static func hill_height(lateral: float) -> float:
	var pts := _hill_profile()
	for i in pts.size() - 1:
		if lateral <= pts[i + 1].x:
			var t := inverse_lerp(pts[i].x, pts[i + 1].x, lateral)
			return lerpf(pts[i].y, pts[i + 1].y, clampf(t, 0.0, 1.0))
	return pts[pts.size() - 1].y


## Högra sidan vid sträckan s: bergssluttningen planar ut genom byn och sjunker sista biten
## före bryggan ner till en låg kaj som slutar i vattnet.
func _hill_prof(s: float) -> PackedVector2Array:
	var base := _hill_profile()
	var h0 := ROAD_HALF + SIDEWALK_W
	var v := smoothstep(COURSE.VILLAGE_S - 60.0, COURSE.VILLAGE_S, s)
	if _alley:
		# Gränden: backen planas ut till en låg gårdsplan mellan husen, som sedan stiger brant bakom.
		var y: float = ALLEY.yard(_aidx, s)
		if y > 0.0:
			var hh := ROAD_HALF + SIDEWALK_W
			var yard := PackedVector2Array([Vector2(hh, SIDEWALK_H), Vector2(hh + 1.5, 0.25), Vector2(hh + 15.0, 0.5),
					Vector2(hh + 32.0, 11.0), Vector2(hh + 55.0, 22.0), Vector2(hh + 170.0, 31.0)])
			var yout := PackedVector2Array()
			for i in base.size():
				yout.append(base[i].lerp(yard[i], y))
			return yout
	if v <= 0.0:
		return base
	var town := PackedVector2Array([Vector2(h0, SIDEWALK_H), Vector2(h0 + 1.5, 0.3), Vector2(h0 + 12.0, 2.5),
			Vector2(h0 + 30.0, 9.0), Vector2(h0 + 55.0, 16.0), Vector2(h0 + 170.0, 24.0)])
	var d: float = path.sea_depth(s)
	var quay := PackedVector2Array([Vector2(h0, SIDEWALK_H), Vector2(h0 + 1.5, SIDEWALK_H), Vector2(h0 + 8.0, SIDEWALK_H),
			Vector2(h0 + 8.6, -(d + 1.0)), Vector2(h0 + 40.0, -(d + 4.0)), Vector2(h0 + 170.0, -(d + 6.0))])
	var q := smoothstep(COURSE.PIER_S - QUAY_TAPER, COURSE.PIER_S - 8.0, s)
	var out := PackedVector2Array()
	for i in base.size():
		out.append(base[i].lerp(town[i], v).lerp(quay[i], q))
	return out


func _hill_at(s: float, lat: float) -> float:
	var pts := _hill_prof(s)
	for i in pts.size() - 1:
		if lat <= pts[i + 1].x:
			var t := inverse_lerp(pts[i].x, pts[i + 1].x, lat)
			return lerpf(pts[i].y, pts[i + 1].y, clampf(t, 0.0, 1.0))
	return pts[pts.size() - 1].y


static func _hill_profile() -> PackedVector2Array:
	var h0 := ROAD_HALF + SIDEWALK_W
	return PackedVector2Array([
		Vector2(h0, SIDEWALK_H), Vector2(h0 + 1.5, 0.9), Vector2(h0 + 12.0, 6.5),
		Vector2(h0 + 30.0, 17.0), Vector2(h0 + 55.0, 26.0), Vector2(h0 + 170.0, 31.0)])


func setup(index: int, road_path, start_s: float, defer_grass := false) -> void:
	path = road_path
	s0 = start_s
	_index = index
	if _props == null:
		_props = $Props       # byggs utanför världen (shader-uppvärmningen): @onready har inte körts
	_origin = path.pos64(s0)
	_ensure_materials()
	if index >= COURSE.LAST_CHUNK:
		# Sista biten: bryggan med mållinjen och rampen ut över vattnet.
		_jobs = [_pier_deck, _pier_posts, _build_ramp, _pier_finish, _pier_boats]
		if defer_grass:
			grass_pending = true    # byggs en del per bildruta (annars ett ryck på mobilen)
		else:
			_run_jobs()
		return
	_village = index >= VILLAGE_CHUNK
	_aidx = ALLEY.covering(index)
	_alley = _aidx >= 0
	_house_end = COURSE.PIER_S - QUAY_TAPER - 3.0
	_vrng.seed = hash(index * 4441 + 9)
	if defer_grass:
		_mesh_begin()         # terräng, props och gräs byggs klart i portioner av road_generator
		for key in SURFACES:
			_jobs.append(_mesh_surface.bind(key))
		_jobs.append_array(_props_jobs(index))
		_jobs.append(_grass_begin.bind(index))
		grass_pending = true
		return
	_build_mesh()
	_build_props(index)
	_build_grass(index)


## Uppskjutna byggdelar, en per bildruta: terrängytorna, husen och sakerna i små portioner.
## Varje del tar bara någon millisekund, så att en långsam mobil aldrig hinner rycka till.
var _jobs: Array[Callable] = []


func _run_jobs() -> void:
	while not _jobs.is_empty():
		_jobs.pop_front().call()


## Ett steg av det uppskjutna bygget: först en byggdel per bildruta, sedan gräset inom
## tidsbudgeten. Returnerar true när vägbiten är helt klar.
func build_step(deadline: int) -> bool:
	if not _jobs.is_empty():
		_jobs.pop_front().call()
		return false
	return grass_step(deadline)


# ---------------------------------------------------------------- geometri

func _sample(s: float, lateral: float, height: float) -> Vector3:
	return path.local(s, _origin) + path.right(s) * lateral + Vector3.UP * height


func _profiles(s: float) -> Dictionary:
	# Mjukt brus längs vägen gör stupkanten organisk.
	var n1 := sin(s * 0.11) * 1.4 + sin(s * 0.047 + 2.0) * 2.0
	var n2 := sin(s * 0.19 + 1.0) * 0.6
	var e := edge_x()
	var w0 := ROAD_HALF + WALL_W
	# Nere vid vattnet: klippan går bara en bit under havsytan och planar sedan ut (hamnbotten).
	var d: float = path.sea_depth(s)
	return {
		"cliff": PackedVector2Array([
			Vector2(-(e + CLIFF_RUN + n1 * 4.0), maxf(-CLIFF_DROP, -(d + 30.0))),
			Vector2(-(e + 70.0 + n1 * 2.0), maxf(-200.0, -(d + 18.0))),
			Vector2(-(e + 16.0 + n1), maxf(-70.0, -(d + 8.0))),
			Vector2(-(e + 4.0 + n1 * 0.5), maxf(-10.0 + n2, -(d + 3.0))),
			Vector2(-(e + 0.8 + n2 * 0.3), -1.4),
			Vector2(-e, -0.35)]),
		"verge": PackedVector2Array([Vector2(-e, -0.35), Vector2(-(w0 + 1.0), -0.12), Vector2(-w0, 0.0)]),
		# Låg kallmurad stenmur mot stupet, med täckstenar som sticker ut lite på båda sidor.
		"wall": PackedVector2Array([
			Vector2(-w0, -0.35), Vector2(-w0, WALL_H - 0.1), Vector2(-w0 - CAP, WALL_H - 0.1),
			Vector2(-w0 - CAP, WALL_H), Vector2(-ROAD_HALF + CAP, WALL_H), Vector2(-ROAD_HALF + CAP, WALL_H - 0.1),
			Vector2(-ROAD_HALF, WALL_H - 0.1), Vector2(-ROAD_HALF, 0.0)]),
		"road": PackedVector2Array([Vector2(-ROAD_HALF, 0.0), Vector2(0.0, 0.0), Vector2(ROAD_HALF, 0.0)]),
		"sidewalk": PackedVector2Array([Vector2(ROAD_HALF, 0.0), Vector2(ROAD_HALF, SIDEWALK_H), Vector2(ROAD_HALF + SIDEWALK_W, SIDEWALK_H)]),
		"hill": _hill_prof(s),
	}


static func _arc(prof: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array([0.0])
	for k in range(1, prof.size()):
		out.append(out[k - 1] + prof[k].distance_to(prof[k - 1]))
	return out


const SURFACES := ["cliff", "verge", "wall", "road", "sidewalk", "hill"]
var _m_rows: Array[Dictionary] = []
var _m_ss: Array[float] = []
var _m_mesh: ArrayMesh


func _build_mesh() -> void:
	_mesh_begin()
	for key in SURFACES:
		_mesh_surface(key)


## Beräknar profilerna och skapar en tom terräng; ytorna läggs till en i taget (_mesh_surface).
func _mesh_begin() -> void:
	var steps := int(CHUNK_LENGTH / SAMPLE_STEP)
	_m_rows.clear()
	_m_ss.clear()
	for i in steps + 1:
		var s := s0 + i * SAMPLE_STEP
		_m_ss.append(s)
		_m_rows.append(_profiles(s))
	_m_mesh = ArrayMesh.new()
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = _m_mesh
	add_child(mi)


func _mesh_surface(key: String) -> void:
	var steps := _m_ss.size() - 1
	var rows := _m_rows
	var ss := _m_ss
	var mesh := _m_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in steps:
		var pa: PackedVector2Array = rows[i][key]
		var pb: PackedVector2Array = rows[i + 1][key]
		# Muren texturmappas längs profilen (båglängd), så stenarna inte dras ut på höjden.
		var arc_a := _arc(pa)
		var arc_b := _arc(pb)
		for j in pa.size() - 1:
			var v00 := _sample(ss[i], pa[j].x, pa[j].y)
			var v01 := _sample(ss[i], pa[j + 1].x, pa[j + 1].y)
			var v10 := _sample(ss[i + 1], pb[j].x, pb[j].y)
			var v11 := _sample(ss[i + 1], pb[j + 1].x, pb[j + 1].y)
			var n := (v01 - v00).cross(v10 - v00)
			if n.length_squared() < 1e-8:
				continue
			n = n.normalized()
			var uv00 := Vector2(pa[j].x, ss[i])
			var uv01 := Vector2(pa[j + 1].x, ss[i])
			var uv10 := Vector2(pb[j].x, ss[i + 1])
			var uv11 := Vector2(pb[j + 1].x, ss[i + 1])
			if key == "wall":
				var u0 := fposmod(ss[i], 200.0)
				var u1 := u0 + (ss[i + 1] - ss[i])
				uv00 = Vector2(u0, arc_a[j]); uv01 = Vector2(u0, arc_a[j + 1])
				uv10 = Vector2(u1, arc_b[j]); uv11 = Vector2(u1, arc_b[j + 1])
			for pair in [[v00, uv00], [v10, uv10], [v01, uv01], [v01, uv01], [v10, uv10], [v11, uv11]]:
				st.set_normal(n)
				st.set_uv(pair[1])
				st.add_vertex(pair[0])
	if key in ["road", "wall", "hill", "verge"]:
		st.generate_tangents()   # för normalkartorna
	st.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, _mats[key])


# ---------------------------------------------------------------- dekorationer

## Markhöjd på vänster sida (vägkant -> stupkant -> klippan) vid sträcka s och lateral lat < 0.
## (Samma punkter som "cliff" + "verge" i _profiles, men bara den övre delen som gräset använder.)
func _left_height(s: float, lat: float) -> float:
	return _prof_y(_left_prof(s), lat)


## Vänstra sidans profil (lateral, höjd) vid sträckan s, från klippan in till muren.
func _left_prof(s: float) -> PackedVector2Array:
	var n1 := sin(s * 0.11) * 1.4 + sin(s * 0.047 + 2.0) * 2.0
	var n2 := sin(s * 0.19 + 1.0) * 0.6
	var e := edge_x()
	var w0 := ROAD_HALF + WALL_W
	var d: float = path.sea_depth(s)
	return PackedVector2Array([
		Vector2(-(e + 16.0 + n1), maxf(-70.0, -(d + 8.0))),
		Vector2(-(e + 4.0 + n1 * 0.5), maxf(-10.0 + n2, -(d + 3.0))),
		Vector2(-(e + 0.8 + n2 * 0.3), -1.4),
		Vector2(-e, -0.35), Vector2(-(w0 + 1.0), -0.12), Vector2(-w0, 0.0)])


func _ground_y(s: float, lat: float) -> float:
	if lat > 0.0:
		return _hill_at(s, lat) - 0.05
	return _left_height(s, lat) - 0.03


func _in_house(s: float, lat: float) -> bool:
	if _alley and ALLEY.in_corridor(_aidx, s, lat, 0.35):
		return true
	for r in _footprints:
		if r.has_point(Vector2(s, lat)):
			return true
	return false


func _under_water(s: float, lat: float) -> bool:
	return _ground_y(s, lat) < 0.25 - path.sea_depth(s)


## Vajande grästuvor och vildblommor på slänterna. Byggs i portioner (grass_step) så att en ny
## vägbit inte fryser bilden: road_generator ger varje bildruta en liten tidsbudget.
var grass_pending := false
var _g_rng := RandomNumberGenerator.new()
var _g_bands: Array = []
var _g_band := 0
var _g_phase := 0
var _g_i := 0
var _g_tufts := PackedFloat32Array()
var _g_flowers := PackedFloat32Array()
var _g_nt := 0
var _g_nf := 0
# Vägens läge, högerriktning och högra profilen vid varje SAMPLE_STEP (samma rader som terrängen),
# så att gräset kan placeras med billig interpolation i stället för hela vägberäkningen.
var _rows_p := PackedVector3Array()
var _rows_r := PackedVector3Array()
var _rows_prof: Array[PackedVector2Array] = []
var _rows_left: Array[PackedVector2Array] = []
var _rows_sea := PackedFloat32Array()


func _build_grass(index: int) -> void:
	_grass_begin(index)
	grass_step(Time.get_ticks_usec() + 60_000_000)


func _grass_begin(index: int) -> void:
	GRASS.ensure()
	_g_rng.seed = hash(index * 3571 + 5)
	var e := edge_x()
	var w0 := ROAD_HALF + WALL_W
	var h0 := ROAD_HALF + SIDEWALK_W
	# (inre lateral, yttre lateral, tuvor per m², blommor per m², material, storlek)
	_g_bands = [
		[w0 + 0.12, e, 7.0, 2.2, "verge", 1.1],
		[e - 0.6, e + 5.0, 6.0, 2.0, "cliff", 1.6],
		[e + 5.0, e + 15.0, 1.8, 0.4, "cliff", 1.4],
		# Högra slänten, mellan och bakom husen (inte inne i dem).
		[-(h0 + 0.2), -(h0 + 13.0), 4.5, 0.5, "hill", 1.0],
		[-(h0 + 13.0), -(h0 + 34.0), 1.4, 0.2, "hill", 1.1],
	]
	var dens := PLATFORM.grass_density()
	if dens < 1.0:
		for b in _g_bands:
			b[2] *= dens
			b[3] *= dens
	_g_band = 0
	_g_phase = 0
	_g_i = 0
	_g_reset_band()
	_prep_rows()
	grass_pending = true


func _prep_rows() -> void:
	var steps := int(CHUNK_LENGTH / SAMPLE_STEP)
	_rows_p.resize(steps + 1)
	_rows_r.resize(steps + 1)
	_rows_sea.resize(steps + 1)
	_rows_prof.clear()
	_rows_left.clear()
	for i in steps + 1:
		var s := s0 + i * SAMPLE_STEP
		_rows_p[i] = path.local(s, _origin)
		_rows_r[i] = path.right(s)
		_rows_prof.append(_hill_prof(s))
		_rows_left.append(_left_prof(s))
		_rows_sea[i] = path.sea_depth(s)


func _g_reset_band() -> void:
	_g_tufts = PackedFloat32Array()
	_g_flowers = PackedFloat32Array()
	_g_nt = 0
	_g_nf = 0


static func _prof_y(pts: PackedVector2Array, lat: float) -> float:
	for i in pts.size() - 1:
		if lat <= pts[i + 1].x:
			var t := inverse_lerp(pts[i].x, pts[i + 1].x, lat)
			return lerpf(pts[i].y, pts[i + 1].y, clampf(t, 0.0, 1.0))
	return pts[pts.size() - 1].y


## Markpunkt för gräs (samma som _sample(s, lat, _ground_y(s, lat)), men via de förberäknade raderna).
## Returnerar NAN i y om punkten ligger under vattnet.
func _grass_point(s: float, lat: float) -> Vector3:
	var f := (s - s0) / SAMPLE_STEP
	var i := clampi(int(f), 0, _rows_p.size() - 2)
	var t := clampf(f - i, 0.0, 1.0)
	var y: float
	if lat > 0.0:
		y = lerpf(_prof_y(_rows_prof[i], lat), _prof_y(_rows_prof[i + 1], lat), t) - 0.05
	else:
		y = lerpf(_prof_y(_rows_left[i], lat), _prof_y(_rows_left[i + 1], lat), t) - 0.03
	if y < 0.25 - lerpf(_rows_sea[i], _rows_sea[i + 1], t):
		return Vector3(0.0, NAN, 0.0)
	return _rows_p[i].lerp(_rows_p[i + 1], t) + _rows_r[i].lerp(_rows_r[i + 1], t).normalized() * lat + Vector3.UP * y


static func _push(buf: PackedFloat32Array, bas: Basis, pos: Vector3, c: Color) -> void:
	buf.append_array([bas.x.x, bas.y.x, bas.z.x, pos.x, bas.x.y, bas.y.y, bas.z.y, pos.y,
			bas.x.z, bas.y.z, bas.z.z, pos.z, c.r, c.g, c.b, c.a])


## Bygger vidare på gräset tills deadline (Time.get_ticks_usec). Returnerar true när allt är klart.
func grass_step(deadline: int) -> bool:
	var rng := _g_rng
	while _g_band < _g_bands.size():
		var b: Array = _g_bands[_g_band]
		var area: float = absf(float(b[1]) - float(b[0])) * CHUNK_LENGTH
		if _g_phase == 0:
			var n := int(area * b[2])
			while _g_i < n:
				_g_i += 1
				var s := s0 + rng.randf() * CHUNK_LENGTH
				var lat: float = -(b[0] + rng.randf() * (b[1] - b[0]))
				# Slumptalen dras alltid i samma ordning, så gräset blir likadant varje gång.
				var sc: float = rng.randf_range(0.7, 1.35) * float(b[5])
				var yaw := rng.randf() * TAU
				var sy := rng.randf_range(0.8, 1.25)
				var v := rng.randf_range(0.9, 1.08)
				var cg := rng.randf_range(0.97, 1.04)
				var cb := rng.randf_range(0.9, 1.0)
				if not _in_house(s, lat):
					var pos := _grass_point(s, lat)
					if not is_nan(pos.y):
						_push(_g_tufts, Basis(Vector3.UP, yaw).scaled(Vector3(sc, sc * sy, sc)), pos, Color(v, v * cg, v * cb, 1.0))
						_g_nt += 1
				if (_g_i & 127) == 0 and Time.get_ticks_usec() > deadline:
					return false
			_g_phase = 1
			_g_i = 0
		# Blommor i små klungor, som i en vild blomsteräng.
		var n_flowers := int(area * b[3])
		while _g_i < n_flowers:
			var cs := s0 + rng.randf() * CHUNK_LENGTH
			var clat: float = b[0] + rng.randf() * (b[1] - b[0])
			var col: Color = GRASS.FLOWER_COLORS[rng.randi() % GRASS.FLOWER_COLORS.size()]
			for k in rng.randi_range(3, 8):
				var s := clampf(cs + rng.randf_range(-0.8, 0.8), s0, s0 + CHUNK_LENGTH)
				var lat: float = -clampf(clat + rng.randf_range(-0.5, 0.5), minf(b[0], b[1]), maxf(b[0], b[1]))
				var sc: float = rng.randf_range(0.75, 1.2) * minf(float(b[5]), 1.3)
				var yaw := rng.randf() * TAU
				var c := col.lightened(rng.randf_range(-0.05, 0.08))
				c.a = 0.0
				_g_i += 1
				if _in_house(s, lat):
					continue
				var pos := _grass_point(s, lat)
				if is_nan(pos.y):
					continue
				_push(_g_flowers, Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), pos, c)
				_g_nf += 1
			if Time.get_ticks_usec() > deadline:
				return false
		var mat: Material = GRASS.materials[b[4]]
		if _g_nt > 0:
			var g := GRASS.make_buffer(GRASS.tuft_mesh, mat)
			g.name = "Grass"
			add_child(g)
			GRASS.fill(g, _g_tufts, _g_nt)
		if _g_nf > 0:
			var f := GRASS.make_buffer(GRASS.flower_mesh, mat)
			f.name = "Wildflowers"
			add_child(f)
			GRASS.fill(f, _g_flowers, _g_nf)
		_g_band += 1
		_g_phase = 0
		_g_i = 0
		_g_reset_band()
	grass_pending = false
	return true


func _build_props(index: int) -> void:
	_jobs = _props_jobs(index)
	_run_jobs()


var _p_rng := RandomNumberGenerator.new()


## Husen och sakerna längs vägbiten, uppdelade i portioner (samma slumpordning som i ett svep).
func _props_jobs(index: int) -> Array[Callable]:
	var out: Array[Callable] = [_props_edge.bind(index), _props_houses.bind(0), _props_houses.bind(1), _props_trees]
	if _village:
		out.append_array([_build_village, _build_village_harbour])
	if _alley:
		out.append_array([_build_alley, _build_alley_decor])
	out.append(_props_finish)
	return out


## Elstolpar, räcken och blombuskar längs muren.
func _props_edge(index: int) -> void:
	ENV.ensure()
	var rng := _p_rng
	rng.seed = hash(index * 7919 + 17)
	var L := CHUNK_LENGTH

	# Elstolpar med mörka ledningar längs stenmuren (som i referensbilden).
	var ps := ceilf(s0 / POLE_SPACING) * POLE_SPACING
	while ps < s0 + L:
		_place_pole(ps)
		ps += POLE_SPACING

	# Räcken (rundrör på stolpar) längs trottoaren – att grinda på.
	for r in rails_for(index):
		_place_rail(r.x, r.y)

	if _village:
		_plan_crowds()
	# Fylliga blombuskar tätt längs vänster stenmur, några ute vid stupkanten.
	var bs := s0 + rng.randf_range(0.0, 1.0)
	while bs < s0 + L:
		var lat := -(ROAD_HALF + WALL_W + rng.randf_range(0.25, 1.0))
		_place_bush(_sample(bs, lat, -0.12), rng, bs, not _near_left_crowd(bs))
		if rng.randf() < 0.45:
			var lat2 := -(edge_x() - rng.randf_range(0.2, 0.9))
			# Bara hälften av buskarna vid stupkanten – där tar ängen över. (Slumptalen dras
			# ändå, så att husens placering längre ner blir densamma.)
			var keep := fposmod(bs * 7.31, 1.0) < 0.5
			_place_bush(_sample(bs + rng.randf_range(-0.5, 0.5), lat2, -0.3), rng, bs, keep)
		bs += rng.randf_range(1.1, 2.2)


## Kusthus: row 0 närmast vägen, row 1 högre upp i sluttningen.
func _props_houses(row: int) -> void:
	var rng := _p_rng
	# Kusthus längs höger vägkant i små grupper med trädgårdar emellan: höga trähus,
	# låga plåtskjul och färgglada radhus om vartannat, på olika höjd och avstånd.
	if _village:
		# Byn: tät rad av färgglada butikshus mot gatan, med skyltar och parkerade bilar.
		if row == 0:
			_place_houses(rng, ROAD_HALF + SIDEWALK_W + 0.1, Vector2(0.0, 0.5), 1.0,
					{"shack": 0.05, "wood": 0.25, "town": 0.7})
		else:
			_place_houses(rng, ROAD_HALF + SIDEWALK_W + 10.0, Vector2(0.0, 4.0), 0.8,
					{"shack": 0.15, "wood": 0.3, "town": 0.55})
	elif row == 0:
		_place_houses(rng, ROAD_HALF + SIDEWALK_W + 0.1, Vector2(0.0, 1.4), 1.0,
				{"shack": 0.4, "wood": 0.32, "town": 0.28})
	else:
		# Glesare hus högre upp i sluttningen.
		_place_houses(rng, ROAD_HALF + SIDEWALK_W + (13.9 if _alley else 11.0), Vector2(0.0, 6.0), 0.55 if not _alley else 0.9,
				{"shack": 0.45, "wood": 0.2, "town": 0.35})


## Träd och palmer högre upp i sluttningen.
func _props_trees() -> void:
	var rng := _p_rng
	var L := CHUNK_LENGTH
	for i in rng.randi_range(4, 8):
		var s := s0 + rng.randf_range(0.0, L)
		var lat := ROAD_HALF + SIDEWALK_W + rng.randf_range(24.0, 70.0)
		var scene := PALM if rng.randf() < 0.3 else TREE
		if s > _house_end:
			continue
		var t: Node3D = scene.instantiate()
		t.position = _sample(s, lat, _hill_at(s, lat) - 0.2)
		t.rotation.y = rng.randf_range(0, TAU)
		t.scale = Vector3.ONE * rng.randf_range(0.9, 1.5)
		_props.add_child(t)


func _props_finish() -> void:
	_flush_bushes()
	if PLATFORM.is_mobile():
		_mobile_trim()


## Mobil: småsaker kastar inga skuggor och ritas bara på nära håll (tunga mobil-GPU:er).
func _mobile_trim() -> void:
	for n in _props.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		var size := gi.get_aabb().size * gi.global_basis.get_scale() if gi.is_inside_tree() else gi.get_aabb().size
		var big := maxf(size.x, maxf(size.y, size.z))
		if big < 3.5:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if big < 1.6 and not (gi is MultiMeshInstance3D):
			gi.visibility_range_end = 70.0
		elif big < 14.0:
			gi.visibility_range_end = 190.0    # hus och träd längre bort än så syns knappt i dimman


## Lägger hus i grupper om 1–3 längs vägen med trädgårdar/gränder emellan. Varje hus står
## på sin egen höjd (uppför-hörnet i marknivå, stensockeln fyller ut nedför), ibland på en
## upphöjd terrass, med varierat avstånd från vägen, lite storleks- och vridningsvariation.
func _place_houses(rng: RandomNumberGenerator, lat0: float, setback: Vector2, density: float, weights: Dictionary) -> void:
	var s := s0 + rng.randf_range(0.0, 4.0)
	while true:
		for g in rng.randi_range(1, 3):
			var e := ENV.pick_house(rng, weights)
			var sc := rng.randf_range(0.92, 1.08)
			var w: float = e["width"] * sc
			if s + w > minf(s0 + CHUNK_LENGTH, _house_end):
				return
			if rng.randf() < density:
				var lat := lat0 + rng.randf_range(setback.x, setback.y)
				if e["kind"] == "shack":
					lat += rng.randf_range(0.3, 2.0)   # skjulen ligger ofta lite indragna
				if _alley and _blocks_alley(s, w, lat, e["depth"] * sc):
					s += w + rng.randf_range(0.05, 0.7)
					continue
				var ground := maxf(0.0, _hill_at(s, lat) - SIDEWALK_H - 0.4)
				var terrace := rng.randf_range(0.5, 1.8) if rng.randf() < 0.35 else 0.0
				var sc_mid := s + w * 0.5
				var pos := _sample(sc_mid, lat, 0.0)
				pos.y = _sample(s, lat, SIDEWALK_H + ground + terrace).y
				var x_axis: Vector3 = (-path.right(sc_mid)).rotated(Vector3.UP, rng.randf_range(-0.07, 0.07))
				var basis_h := Basis(x_axis, Vector3.UP, x_axis.cross(Vector3.UP)).scaled(Vector3.ONE * sc)
				var house := ENV.make(e)
				house.transform = Transform3D(basis_h, pos)
				var depth: float = e["depth"] * sc
				_footprints.append(Rect2(s - 0.3, lat - 0.6, w + 0.6, depth + 0.9))
				_props.add_child(house)
				if lat0 < ROAD_HALF + SIDEWALK_W + 1.0:
					_place_pots(s, w, lat)
					if _village and e["kind"] != "shack" and _vrng.randf() < 0.75:
						_place_shop_sign(s + w * _vrng.randf_range(0.3, 0.7), lat, pos.y)
			s += w + rng.randf_range(0.05, 0.7)
		# Trädgård eller gränd mellan grupperna – grönska och solstrimmor över vägen.
		var gap := rng.randf_range(3.0, 9.0)
		if s + gap > _house_end:
			return
		_place_garden(rng, s, gap, lat0)
		if _village and lat0 < ROAD_HALF + SIDEWALK_W + 1.0 and gap > 5.2:
			_place_car(s + gap * 0.5, lat0 + 1.3)
		s += gap


## Blomkrukor vid husväggen ut mot vägen. Egen slumpgenerator, så husens placering
## inte ändras av krukorna.
func _place_pots(s: float, w: float, lat: float) -> void:
	var prng := RandomNumberGenerator.new()
	prng.seed = hash(int(s * 10.0))
	if ENV.pots.is_empty() or prng.randf() > 0.65:
		return
	var n := prng.randi_range(1, 3)
	var ps := s + prng.randf_range(0.3, 1.2)
	for k in n:
		if ps > s + w - 0.3:
			break
		var plat := lat - prng.randf_range(0.28, 0.45)
		var py := maxf(SIDEWALK_H, _hill_at(ps, plat) - 0.05)
		var pot := ENV.make(ENV.pots[prng.randi() % ENV.pots.size()])
		pot.position = _sample(ps, plat, py)
		pot.rotation.y = prng.randf_range(0.0, TAU)
		pot.scale = Vector3.ONE * prng.randf_range(0.9, 1.15)
		_props.add_child(pot)
		ps += prng.randf_range(0.5, 1.6)


func _place_garden(rng: RandomNumberGenerator, s: float, gap: float, lat0: float) -> void:
	for i in rng.randi_range(2, 4):
		var bs := s + rng.randf_range(0.3, maxf(0.4, gap - 0.3))
		var lat := lat0 + rng.randf_range(0.6, 3.5)
		_place_bush(_sample(bs, lat, _hill_at(bs, lat) - 0.12), rng, bs, not (_alley and ALLEY.in_corridor(_aidx, bs, lat, 0.8)))
	if gap > 4.0 and rng.randf() < 0.75:
		var ts := s + gap * rng.randf_range(0.35, 0.65)
		var lat := lat0 + rng.randf_range(2.0, 5.0)
		var t: Node3D = (PALM if rng.randf() < 0.35 else TREE).instantiate()
		if _alley and ALLEY.in_corridor(_aidx, ts, lat, 1.6):
			t.free()
			return
		t.position = _sample(ts, lat, _hill_at(ts, lat) - 0.2)
		t.rotation.y = rng.randf_range(0, TAU)
		t.scale = Vector3.ONE * rng.randf_range(0.75, 1.15)
		_props.add_child(t)


func _pole_transform(s: float) -> Transform3D:
	var lat := -(ROAD_HALF + WALL_W + 1.1)
	var x_axis: Vector3 = path.right(s)   # tvärslån tvärs över vägen
	return Transform3D(Basis(x_axis, Vector3.UP, x_axis.cross(Vector3.UP)), _sample(s, lat, -0.15))


func _place_pole(s: float) -> void:
	var t := _pole_transform(s)
	var pole := ENV.make(ENV.pole)
	pole.transform = t
	_props.add_child(pole)
	# Tre mörka ledningar till nästa stolpe, som hänger i en mjuk båge.
	var t2 := _pole_transform(s + POLE_SPACING)
	for p in ENV.POLE_ATTACH:
		var a: Vector3 = t * p
		var b: Vector3 = t2 * p
		var prev := a
		for k in range(1, WIRE_SEGMENTS + 1):
			var f := float(k) / WIRE_SEGMENTS
			var q := a.lerp(b, f) + Vector3.DOWN * WIRE_SAG * 4.0 * f * (1.0 - f)
			_place_wire(prev, q)
			prev = q


## Räckessträckor i en vägbit: Vector2(s_start, s_slut). Samma slump varje gång,
## så att spelaren (road_generator.grind_lines) vet exakt var de står.
static func rails_for(index: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if index < 1 or index >= VILLAGE_CHUNK or ALLEY.covering(index) >= 0:   # i byn står publiken på trottoaren
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(index * 31337 + 5)
	var a := index * CHUNK_LENGTH
	var s := a + rng.randf_range(3.0, 16.0)
	while s < a + CHUNK_LENGTH - 12.0:
		if rng.randf() < 0.6:
			var e := minf(s + rng.randf_range(14.0, 28.0), a + CHUNK_LENGTH - 1.0)
			out.append(Vector2(s, e))
			s = e + rng.randf_range(8.0, 18.0)
		else:
			s += rng.randf_range(10.0, 22.0)
	return out


func _place_rail(a: float, b: float) -> void:
	# Röret: ett svept rör längs vägkurvan, böjt ner till trottoaren i båda ändar.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 8
	var pts: Array[Vector3] = []
	var bend := 0.45
	pts.append(_sample(a - 0.05, RAIL_LAT, SIDEWALK_H))
	pts.append(_sample(a + bend * 0.25, RAIL_LAT, RAIL_H - RAIL_R - 0.12))
	var n := int(ceil((b - a - 2.0 * bend) / 1.0))
	for i in n + 1:
		pts.append(_sample(a + bend + (b - a - 2.0 * bend) * float(i) / n, RAIL_LAT, RAIL_H - RAIL_R))
	pts.append(_sample(b - bend * 0.25, RAIL_LAT, RAIL_H - RAIL_R - 0.12))
	pts.append(_sample(b + 0.05, RAIL_LAT, SIDEWALK_H))
	var right: Vector3 = path.right((a + b) * 0.5)
	for i in pts.size():
		var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var u := t.cross(right).normalized()
		var r := u.cross(t).normalized()
		for k in sides + 1:
			var ang := TAU * k / sides
			var nrm := r * cos(ang) + u * sin(ang)
			st.set_normal(nrm)
			st.set_uv(Vector2(float(k) / sides, i))
			st.add_vertex(pts[i] + nrm * RAIL_R)
	for i in pts.size() - 1:
		for k in sides:
			var p0 := i * (sides + 1) + k
			var p1 := p0 + sides + 1
			st.add_index(p0)
			st.add_index(p1)
			st.add_index(p0 + 1)
			st.add_index(p0 + 1)
			st.add_index(p1)
			st.add_index(p1 + 1)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mats["rail"]
	_props.add_child(mi)
	# Stolpar ner i trottoaren.
	var ps := a + bend + 0.6
	while ps < b - bend - 0.3:
		var post := MeshInstance3D.new()
		post.mesh = _meshes["rail_post"]
		post.material_override = _mats["rail"]
		var h := RAIL_H - SIDEWALK_H
		post.transform = Transform3D(Basis().scaled(Vector3(1.0, h, 1.0)), _sample(ps, RAIL_LAT, SIDEWALK_H + h * 0.5 - RAIL_R))
		_props.add_child(post)
		ps += RAIL_POST_SPACING


func _place_wire(a: Vector3, b: Vector3) -> void:
	var d := b - a
	var w := MeshInstance3D.new()
	w.mesh = _meshes["wire"]
	w.material_override = _mats["wire"]
	w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var xform_basis := Basis(Quaternion(Vector3.UP, d.normalized()))
	w.transform = Transform3D(xform_basis.scaled_local(Vector3(1.0, d.length() + 0.04, 1.0)), (a + b) * 0.5)
	_props.add_child(w)


func _place_bush(pos: Vector3, rng: RandomNumberGenerator, s: float, keep := true) -> void:
	var e: Dictionary = ENV.bushes[rng.randi() % ENV.bushes.size()]
	var sc := rng.randf_range(0.85, 1.35)
	# Buskarna ligger mest längs muren (längs vägen), lite slumpvis vridna.
	var yaw: float = -path.heading(s) + rng.randf_range(-0.5, 0.5)
	var sy := rng.randf_range(0.85, 1.15)
	if not keep:
		return
	# Samlas per busktyp och ritas som en MultiMesh i slutet av _build_props
	# (hundratals buskar per vägbit blev annars tusentals ritanrop).
	var key: String = e["name"]
	if not _bush_batch.has(key):
		_bush_batch[key] = [e, []]
	_bush_batch[key][1].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(sc, sc * sy, sc)), pos))


var _bush_batch := {}


func _flush_bushes() -> void:
	for key in _bush_batch:
		var e: Dictionary = _bush_batch[key][0]
		var xf: Array = _bush_batch[key][1]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = ENV.batch_mesh(e)
		mm.instance_count = xf.size()
		for i in xf.size():
			mm.set_instance_transform(i, xf[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		_props.add_child(mmi)
	_bush_batch.clear()


# ---------------------------------------------------------------- byn

## Basis som pekar lokal -Z framåt längs vägen (X åt höger).
func _road_basis(s: float) -> Basis:
	var x: Vector3 = path.right(s)
	return Basis(x, Vector3.UP, x.cross(Vector3.UP))


## Var publikgrupperna står: ungefär var 20:e meter, omväxlande trottoaren och vänster vägren.
func _plan_crowds() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = hash(_index * 2203 + 1)
	_crowd_plan.clear()
	var s := s0 + r.randf_range(4.0, 12.0)
	var left := _index % 2 == 0
	while s < s0 + CHUNK_LENGTH - 3.0 and s < COURSE.PIER_S - 3.0:
		_crowd_plan.append([s, left, r.randi_range(4, 7), r.randf_range(3.5, 6.0)])
		if left:
			_left_crowds.append(s)
		left = not left if r.randf() < 0.8 else left
		s += r.randf_range(15.0, 24.0)


var _crowd_plan: Array = []


func _near_left_crowd(s: float) -> bool:
	for c in _left_crowds:
		if absf(s - c) < 4.0:
			return true
	return false


func _build_village() -> void:
	VILLAGE.ensure()
	# Infarten: zonen som startar sorlet och "Byn – Sista spurten!".
	if _index == VILLAGE_CHUNK:
		var z: Node3D = VILLAGE_ZONE.instantiate()
		z.transform = Transform3D(_road_basis(s0 + 2.0), _sample(s0 + 2.0, 0.0, 0.0))
		_props.add_child(z)
	# Publiken längs gatan. Lokalt -Z pekar mot vägen, X längs vägen.
	for c in _crowd_plan:
		var cs: float = c[0]
		var on_left: bool = c[1]
		var g: Node3D = CROWD.instantiate()
		g.set("count", c[2])
		g.set("length", c[3])
		g.set("depth", 0.5)
		g.set("seed_value", int(cs * 13.0) + 1)
		var fwd: Vector3 = path.forward_flat(cs)
		var right: Vector3 = path.right(cs)
		if on_left:
			g.transform = Transform3D(Basis(-fwd, Vector3.UP, -right), _sample(cs, -(ROAD_HALF + WALL_W + 0.35), -0.1))
			g.set("reach", 6.5)
		else:
			g.transform = Transform3D(Basis(fwd, Vector3.UP, right), _sample(cs, ROAD_HALF + 0.45, SIDEWALK_H))
			g.set("reach", 6.5)
		_props.add_child(g)


## Båtar i hamnen och vimpelgirlanger över gatan.
func _build_village_harbour() -> void:
	# Båtar i hamnen nedanför stenmuren.
	var depth_mid: float = path.sea_depth(s0 + CHUNK_LENGTH * 0.5)
	if depth_mid < 17.0:
		for i in _vrng.randi_range(3, 5):
			var bs := s0 + _vrng.randf_range(2.0, CHUNK_LENGTH - 2.0)
			var lat := -(edge_x() + _vrng.randf_range(13.0, 42.0))
			_place_boat(bs, lat, -path.sea_depth(bs))
	# Vimpelgirlanger tvärs över gatan.
	var gs := s0 + _vrng.randf_range(4.0, 10.0)
	while gs < s0 + CHUNK_LENGTH - 2.0 and gs < COURSE.PIER_S - QUAY_TAPER:
		_place_bunting(gs)
		gs += _vrng.randf_range(14.0, 20.0)


## Utstickande butiksskylt på konsol från fasaden, läsbar för den som kommer åkande.
func _place_shop_sign(s: float, lat: float, base_y: float) -> void:
	var shop_name: String = SHOPS[(_index * 3 + _shop_i) % SHOPS.size()]
	_shop_i += 1
	var root := Node3D.new()
	root.name = "ShopSign"
	var p := _sample(s, lat - 0.75, 0.0)
	p.y = base_y + 2.55
	# +Z pekar bakåt mot den som kommer åkande (högerhänt bas, annars blir texten spegelvänd).
	var right: Vector3 = path.right(s)
	root.transform = Transform3D(Basis(right, Vector3.UP, -path.forward_flat(s)), p)
	var board := MeshInstance3D.new()
	board.mesh = _meshes["sign_board"]
	board.material_override = _mats["sign"][_shop_i % _mats["sign"].size()]
	root.add_child(board)
	var arm := MeshInstance3D.new()
	arm.mesh = _meshes["sign_arm"]
	arm.material_override = _mats["wire"]
	arm.position = Vector3(0.0, 0.42, 0.0)
	root.add_child(arm)
	for side in [1.0, -1.0]:
		var l := Label3D.new()
		l.text = shop_name
		l.font_size = 64
		l.pixel_size = 0.0042
		l.outline_size = 0
		l.modulate = Color(1.0, 0.97, 0.9)
		l.width = 260.0
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.double_sided = false            # annars syns baksidans text spegelvänd igenom
		l.position = Vector3(0.0, 0.0, 0.045 * side)
		if side < 0.0:
			l.rotation.y = PI
		root.add_child(l)
	_props.add_child(root)


func _place_car(s: float, lat: float) -> void:
	var car := VILLAGE.make_car(_vrng)
	var y := maxf(SIDEWALK_H, _hill_at(s, lat)) - 0.02
	# Bilen står längs vägen (Blender +Y = framåt -> Godot -Z), nosen åt slumpvis håll.
	var b := _road_basis(s)
	if _vrng.randf() < 0.5:
		b = b.rotated(Vector3.UP, PI)
	car.transform = Transform3D(b.rotated(Vector3.UP, _vrng.randf_range(-0.05, 0.05)), _sample(s, lat, y))
	_props.add_child(car)


func _place_boat(s: float, lat: float, water_y: float) -> void:
	var kinds := ["BoatFish", "BoatSail", "BoatRow", "BoatRow", "BoatFish"]
	var boat := VILLAGE.make(kinds[_vrng.randi() % kinds.size()])
	var yaw := _vrng.randf_range(-0.6, 0.6) + (PI if _vrng.randf() < 0.5 else 0.0)
	boat.transform = Transform3D(_road_basis(s).rotated(Vector3.UP, yaw), _sample(s, lat, water_y))
	_props.add_child(boat)
	_bob(boat, _vrng.randf_range(2.6, 3.8), _vrng.randf())


## Båtarna gungar sakta på dyningen.
func _bob(n: Node3D, period: float, phase: float) -> void:
	var y0 := n.position.y
	var tw := n.create_tween().set_loops()
	tw.tween_interval(phase * period)   # olika fas, så de inte gungar i takt
	tw.tween_property(n, "position:y", y0 + 0.07, period * 0.5).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(n, "rotation:z", n.rotation.z + 0.035, period * 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(n, "position:y", y0 - 0.05, period * 0.5).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(n, "rotation:z", n.rotation.z - 0.03, period * 0.5).set_trans(Tween.TRANS_SINE)


## Ett snöre med färgglada vimplar från elstolpssidan över gatan till husraden.
func _place_bunting(s: float) -> void:
	var a := _sample(s, -(ROAD_HALF + WALL_W + 0.3), 4.6)
	var b := _sample(s + 2.0, ROAD_HALF + SIDEWALK_W + 0.2, 4.9)
	for end: Vector3 in [a, b]:
		var post := MeshInstance3D.new()
		post.mesh = _meshes["rail_post"]
		post.material_override = _mats["rail"]
		var h := end.y - _sample(s, 0.0, 0.0).y + 0.15
		post.transform = Transform3D(Basis().scaled(Vector3(1.3, h, 1.3)), end - Vector3.UP * h * 0.5)
		_props.add_child(post)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 16
	var prev := a
	var flag_i := 0
	for k in range(1, n + 1):
		var f := float(k) / n
		var q := a.lerp(b, f) + Vector3.DOWN * 0.7 * 4.0 * f * (1.0 - f)
		_place_wire(prev, q)
		# Två vimplar per snörbit.
		for m in 2:
			var u0 := (m * 0.5 + 0.05)
			var p0 := prev.lerp(q, u0)
			var p1 := prev.lerp(q, u0 + 0.38)
			var tip := (p0 + p1) * 0.5 + Vector3.DOWN * 0.32
			var col: Color = VILLAGE.SHIRTS[flag_i % VILLAGE.SHIRTS.size()]
			flag_i += 1
			for tri in [[p0, p1, tip], [p1, p0, tip]]:   # dubbelsidig
				var nrm: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized()
				for v in tri:
					st.set_color(col)
					st.set_normal(nrm)
					st.add_vertex(v)
		prev = q
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mats["bunting"]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_props.add_child(mi)


# ---------------------------------------------------------------- bryggan

## Sista vägbiten: en träbrygga ut i hamnen med mållinjen, publik och en ramp längst ut
## som kastar ut åkaren över vattnet. Ett stenkajkrön där vägen tar slut.
const PIER_HALF := 3.8


## Bryggans plankdäck.
func _pier_deck() -> void:
	VILLAGE.ensure()
	var half := PIER_HALF
	var plank_w := 0.3
	var count := int((COURSE.END_S - COURSE.PIER_S) / plank_w)
	# Plankorna (en MultiMesh, lite olika nyans per planka).
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3(half * 2.0, 0.08, plank_w - 0.025)
	mm.mesh = bm
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "PierDeck"
	mmi.multimesh = mm
	mmi.material_override = _mats["pier"]
	_props.add_child(mmi)
	# Data efter att noden satts i trädet (annars väntar motorn in grafikkortet, se GRASS.make_buffer).
	mm.instance_count = count
	var r := RandomNumberGenerator.new()
	r.seed = 77
	for i in count:
		var s := COURSE.PIER_S + (i + 0.5) * plank_w
		mm.set_instance_transform(i, Transform3D(_road_basis(s), _sample(s, r.randf_range(-0.05, 0.05), -0.04)))
		var v := r.randf_range(0.86, 1.08)
		mm.set_instance_color(i, Color(v, v * r.randf_range(0.97, 1.02), v * r.randf_range(0.94, 1.0)))


## Bärlinor, pålar, pollare och kajkrönet.
func _pier_posts() -> void:
	var half := PIER_HALF
	var water := -COURSE.PIER_H
	# Bärlinor längs kanterna och pålar ner i vattnet.
	var mid := (COURSE.PIER_S + COURSE.END_S) * 0.5
	var length := COURSE.END_S - COURSE.PIER_S
	for side in [-1.0, 1.0]:
		_box(Vector3(0.2, 0.3, length), Transform3D(_road_basis(mid), _sample(mid, side * (half - 0.1), -0.23)), _mats["pier_dark"])
	var ps := COURSE.PIER_S + 1.0
	while ps < COURSE.END_S:
		for lat in [-half + 0.15, 0.0, half - 0.15]:
			var h := -water + 1.5
			_box(Vector3(0.24, h, 0.24), Transform3D(_road_basis(ps), _sample(ps, lat, -0.1 - h * 0.5)), _mats["pier_dark"])
		# Pollare längs kanten.
		if fmod(ps - COURSE.PIER_S, 9.0) < 3.0:
			for side in [-1.0, 1.0]:
				_box(Vector3(0.22, 0.4, 0.22), Transform3D(_road_basis(ps), _sample(ps, side * (half - 0.25), 0.2)), _mats["wire"])
		ps += 3.0
	# Kajkrönet där vägen slutar och bryggan börjar (sten ner i vattnet).
	var e := edge_x()
	var h0 := ROAD_HALF + SIDEWALK_W
	var qw := e + h0 + 8.6
	var qh := -water + 3.0
	_box(Vector3(qw, qh, 1.2), Transform3D(_road_basis(COURSE.PIER_S), _sample(COURSE.PIER_S - 0.6, (h0 + 8.6 - e) * 0.5, -qh * 0.5 - 0.02)), _mats["wall"])


func _pier_finish() -> void:
	# Mållinjen med publik, konfetti och plask (FinishLine.tscn).
	var fin: Node3D = FINISH.instantiate()
	fin.transform = Transform3D(_road_basis(COURSE.FINISH_S), _sample(COURSE.FINISH_S, 0.0, 0.0))
	_props.add_child(fin)


## Förtöjda båtar längs bryggan.
func _pier_boats() -> void:
	var half := PIER_HALF
	var water := -COURSE.PIER_H
	_vrng.seed = 4242
	for i in 5:
		var bs := COURSE.PIER_S + 4.0 + i * 9.0 + _vrng.randf_range(-1.5, 1.5)
		var side := -1.0 if i % 2 == 0 else 1.0
		var boat := VILLAGE.make(["BoatFish", "BoatRow", "BoatSail", "BoatRow", "BoatFish"][i])
		var yaw := 0.0 if _vrng.randf() < 0.5 else PI
		boat.transform = Transform3D(_road_basis(bs).rotated(Vector3.UP, yaw + _vrng.randf_range(-0.08, 0.08)),
				_sample(bs, side * (half + 1.6), water))
		_props.add_child(boat)
		_bob(boat, _vrng.randf_range(2.8, 3.6), _vrng.randf())


func _build_ramp() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := ROAD_HALF
	var a := COURSE.RAMP_S
	var b := COURSE.END_S
	var steps := 6
	for i in steps:
		var sa := a + (b - a) * i / steps
		var sb := a + (b - a) * (i + 1) / steps
		var ha := COURSE.RAMP_H * (sa - a) / (b - a)
		var hb := COURSE.RAMP_H * (sb - a) / (b - a)
		var stripes := 6
		for k in stripes:
			var l0 := -w + 2.0 * w * k / stripes
			var l1 := -w + 2.0 * w * (k + 1) / stripes
			var col := Color(0.88, 0.30, 0.26) if k % 2 == 0 else Color(0.97, 0.95, 0.9)
			_quad(st, _sample(sa, l0, ha), _sample(sa, l1, ha), _sample(sb, l0, hb), _sample(sb, l1, hb), col)
		# Sidorna.
		for side in [-1.0, 1.0]:
			var c := Color(0.55, 0.42, 0.3)
			var p0 := _sample(sa, side * w, 0.0)
			var p1 := _sample(sb, side * w, 0.0)
			var p2 := _sample(sa, side * w, ha)
			var p3 := _sample(sb, side * w, hb)
			if side < 0.0:
				_quad(st, p1, p0, p3, p2, c)
			else:
				_quad(st, p0, p1, p2, p3, c)
	# Bakkanten (rampens höga ände).
	_quad(st, _sample(b, w, 0.0), _sample(b, -w, 0.0), _sample(b, w, COURSE.RAMP_H), _sample(b, -w, COURSE.RAMP_H), Color(0.55, 0.42, 0.3))
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Ramp"
	mi.mesh = st.commit()
	mi.material_override = _mats["bunting"]
	_props.add_child(mi)


## Fyrhörning v00-v01 (tvärs) / v10-v11 (framåt) med uppåtvänd framsida.
static func _quad(st: SurfaceTool, v00: Vector3, v01: Vector3, v10: Vector3, v11: Vector3, col: Color) -> void:
	for v in [v00, v10, v01, v01, v10, v11]:
		st.set_color(col)
		st.add_vertex(v)


func _box(size: Vector3, xf: Transform3D, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.transform = xf
	_props.add_child(mi)


# ---------------------------------------------------------------- gränden

## Sant om ett hus (sträcka s..s+w, sidled lat..lat+depth) skulle stå i grändens korridor.
func _blocks_alley(s: float, w: float, lat: float, depth: float) -> bool:
	var a := s - 0.4
	while a <= s + w + 0.4:
		var c: float = ALLEY.center(_aidx, a)
		var hw: float = ALLEY.half(_aidx, a) + 0.7
		if a > ALLEY.start_s(_aidx) - 2.0 and a < ALLEY.end_s(_aidx) + 2.0 and lat - 0.6 < c + hw and lat + depth + 0.3 > c - hw:
			return true
		a += 0.8
	return false


func _alley_pt(s: float, off: float, h: float) -> Vector3:
	return _sample(s, ALLEY.center(_aidx, s) + off, ALLEY.ground(_aidx, s) + h)


## Kullerstensgränden: en smal stenlagd gata med låga stenkanter, som följer kullarna.
func _build_alley() -> void:
	# Gränden går över två vägbitar: bygg den del som ligger i den här.
	var a0 := maxf(s0, ALLEY.start_s(_aidx))
	var a1 := minf(s0 + CHUNK_LENGTH, ALLEY.end_s(_aidx))
	var top := SurfaceTool.new()
	top.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side := SurfaceTool.new()
	side.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 0.5
	var a := a0
	while a < a1 - 0.001:
		var b := minf(a + step, a1)
		var ca: float = ALLEY.center(_aidx, a)
		var cb: float = ALLEY.center(_aidx, b)
		var ha: float = ALLEY.half(_aidx, a)
		var hb: float = ALLEY.half(_aidx, b)
		var ga: float = ALLEY.ground(_aidx, a) + 0.025
		var gb: float = ALLEY.ground(_aidx, b) + 0.025
		var l0 := _sample(a, ca - ha, ga)
		var r0 := _sample(a, ca + ha, ga)
		var l1 := _sample(b, cb - hb, gb)
		var r1 := _sample(b, cb + hb, gb)
		_tri_uv(top, [l0, l1, r0], [Vector2(-ha, a), Vector2(-hb, b), Vector2(ha, a)])
		_tri_uv(top, [r0, l1, r1], [Vector2(ha, a), Vector2(-hb, b), Vector2(hb, b)])
		# Stenkanterna ner i marken på båda sidor.
		for e in [[l0, l1, -1.0], [r0, r1, 1.0]]:
			var p0: Vector3 = e[0]
			var p1: Vector3 = e[1]
			var d0 := p0 + Vector3.DOWN * (ga + 0.6)
			var d1 := p1 + Vector3.DOWN * (gb + 0.6)
			if e[2] < 0.0:
				_tri_uv(side, [p0, d0, p1], [Vector2(a, 0.0), Vector2(a, -ga - 0.6), Vector2(b, 0.0)])
				_tri_uv(side, [p1, d0, d1], [Vector2(b, 0.0), Vector2(a, -ga - 0.6), Vector2(b, -gb - 0.6)])
			else:
				_tri_uv(side, [p0, p1, d0], [Vector2(a, 0.0), Vector2(b, 0.0), Vector2(a, -ga - 0.6)])
				_tri_uv(side, [p1, d1, d0], [Vector2(b, 0.0), Vector2(b, -gb - 0.6), Vector2(a, -ga - 0.6)])
		a = b
	top.generate_tangents()
	side.generate_tangents()
	var mesh := ArrayMesh.new()
	top.commit(mesh)
	mesh.surface_set_material(0, _mats["cobble"])
	side.commit(mesh)
	mesh.surface_set_material(1, _mats["wall"])
	var mi := MeshInstance3D.new()
	mi.name = "Alley"
	mi.mesh = mesh
	add_child(mi)


## Grändens skylt, ljusslingor, tvättlinor, krukor och katter.
func _build_alley_decor() -> void:
	if _index == _aidx:
		_place_alley_sign()
	_place_alley_lights()
	_place_washing_lines()
	for o: Dictionary in ALLEY.decorations(_aidx):
		if float(o["s"]) < s0 or float(o["s"]) >= s0 + CHUNK_LENGTH:
			continue
		if o["kind"] == "cat":
			_place_sleeping_cat(o)
		else:
			_place_alley_pot(o)


static func _tri_uv(st: SurfaceTool, v: Array, uv: Array) -> void:
	var n: Vector3 = (v[1] - v[0]).cross(v[2] - v[0])
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	if n.y < -0.2:
		n = -n
	for k in 3:
		st.set_normal(n)
		st.set_uv(uv[k])
		st.add_vertex(v[k])


## Liten träskylt vid öppningen, vänd mot den som kommer åkande.
func _place_alley_sign() -> void:
	var s := ALLEY.start_s(_aidx) - 3.5
	var root := Node3D.new()
	root.name = "AlleySign"
	root.transform = Transform3D(_road_basis(s).rotated(Vector3.UP, 0.25), _sample(s, ROAD_HALF + SIDEWALK_W * 0.6, SIDEWALK_H))
	_props.add_child(root)
	var post := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.09, 1.75, 0.09)
	post.mesh = pm
	post.material_override = _mats["wood_dark"]
	post.position = Vector3(0.0, 0.87, 0.0)
	root.add_child(post)
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.15, 0.42, 0.06)
	board.mesh = bm
	board.material_override = _mats["wood"]
	board.position = Vector3(0.2, 1.45, 0.05)
	root.add_child(board)
	# Pilformad spets åt höger.
	var tip := MeshInstance3D.new()
	var tm := PrismMesh.new()
	tm.size = Vector3(0.42, 0.24, 0.06)
	tip.mesh = tm
	tip.material_override = _mats["wood"]
	tip.transform = Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3(0.895, 1.45, 0.05))
	root.add_child(tip)
	var l := Label3D.new()
	l.text = "Gränden"
	l.font_size = 72
	l.pixel_size = 0.0040
	l.outline_size = 0
	l.modulate = Color(0.24, 0.14, 0.07)
	l.double_sided = false
	l.position = Vector3(0.2, 1.45, 0.085)
	root.add_child(l)
	# Ljusslinga från skylten in över öppningen.
	var from := root.transform * Vector3(0.0, 1.78, 0.0)
	var to := _alley_pt(ALLEY.start_s(_aidx) + 9.0, ALLEY.half(_aidx, ALLEY.start_s(_aidx) + 9.0) + 0.35, 4.7)
	_post_at(to)
	_light_string(from, to, 0.35)


## Tunn stolpe från marken upp till en upphängningspunkt.
func _post_at(top: Vector3) -> void:
	var post := MeshInstance3D.new()
	post.mesh = _meshes["rail_post"]
	post.material_override = _mats["wire"]
	var h := 5.8
	post.transform = Transform3D(Basis().scaled(Vector3(1.4, h, 1.4)), top - Vector3.UP * (h * 0.5 - 0.05))
	_props.add_child(post)


## En slinga med varma glödlampor som hänger i en båge mellan två punkter.
func _light_string(a: Vector3, b: Vector3, sag: float) -> void:
	var n := 6
	var prev := a
	var bulbs: Array[Vector3] = []
	for k in range(1, n + 1):
		var f := float(k) / n
		var q := a.lerp(b, f) + Vector3.DOWN * sag * 4.0 * f * (1.0 - f)
		_place_wire(prev, q)
		for m in 2:
			bulbs.append(prev.lerp(q, 0.25 + 0.5 * m) + Vector3.DOWN * 0.06)
		prev = q
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _meshes["bulb"]
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mats["bulb"]
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_props.add_child(mmi)          # i trädet först, sedan data (se GRASS.make_buffer)
	mm.instance_count = bulbs.size()
	for i in bulbs.size():
		mm.set_instance_transform(i, Transform3D(Basis(), bulbs[i]))
		mm.set_instance_color(i, BULB_COLORS[i % BULB_COLORS.size()])


const BULB_COLORS := [Color(1.0, 0.86, 0.55), Color(1.0, 0.78, 0.45), Color(1.0, 0.92, 0.7), Color(1.0, 0.6, 0.45)]


## Ljusslingor i sicksack över gränden, fästa i stolpar längs kanterna.
func _place_alley_lights() -> void:
	# Sicksacken räknas från grändens början, så att de två vägbitarna möts sömlöst.
	var a := ALLEY.start_s(_aidx) + 9.0
	var side := 1.0
	var prev := _alley_pt(a, (ALLEY.half(_aidx, a) + 0.35) * side, 4.7)
	while true:
		var b := a + 6.0
		if b > ALLEY.end_s(_aidx) - 6.0:
			break
		side = -side
		var q := _alley_pt(b, (ALLEY.half(_aidx, b) + 0.35) * side, 4.7)
		if b >= s0 and b < s0 + CHUNK_LENGTH:
			_post_at(q)
			_light_string(prev, q, 0.3)
		prev = q
		a = b


## Tvättlinor tvärs över gränden med kläder på tork.
func _place_washing_lines() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(_aidx * 2213 + 1)
	var base := _aidx * CHUNK_LENGTH
	for a in [base + 43.0 + rng.randf_range(-2.0, 2.0), base + 82.0 + rng.randf_range(-1.0, 2.0)]:
		if a < s0 or a >= s0 + CHUNK_LENGTH:
			continue
		var hw: float = ALLEY.half(_aidx, a) + 0.35
		var p0 := _alley_pt(a, -hw, 5.1)
		var p1 := _alley_pt(a + 0.6, hw, 5.1)
		_post_at(p0)
		_post_at(p1)
		var n := 8
		var prev := p0
		var pts: Array[Vector3] = [p0]
		for k in range(1, n + 1):
			var f := float(k) / n
			var q := p0.lerp(p1, f) + Vector3.DOWN * 0.35 * 4.0 * f * (1.0 - f)
			_place_wire(prev, q)
			pts.append(q)
			prev = q
		var along := (p1 - p0).normalized()
		var bas := Basis(along, Vector3.UP, along.cross(Vector3.UP))
		var u := rng.randf_range(0.12, 0.2)
		while u < 0.88:
			var wdt := rng.randf_range(0.32, 0.6)
			var hgt := rng.randf_range(0.38, 0.75)
			var f := u * n
			var i := mini(int(f), n - 1)
			var hang: Vector3 = pts[i].lerp(pts[i + 1], f - i)
			var cloth := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(wdt, hgt, 0.02)
			cloth.mesh = bm
			cloth.material_override = _mats["cloth"][rng.randi() % _mats["cloth"].size()]
			cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cloth.transform = Transform3D(bas.rotated(along, rng.randf_range(-0.06, 0.06)), hang + Vector3.DOWN * hgt * 0.5)
			_props.add_child(cloth)
			u += (wdt + rng.randf_range(0.08, 0.25)) / (hw * 2.0)


func _place_alley_pot(o: Dictionary) -> void:
	if ENV.pots.is_empty():
		return
	var pot := ENV.make(ENV.pots[int(o["s"] * 7.0) % ENV.pots.size()])
	pot.position = _alley_pt(o["s"], o["off"], -0.02)
	pot.rotation.y = o["yaw"]
	pot.scale = Vector3.ONE * 1.45
	_props.add_child(pot)


## En hoprullad, sovande katt (andas sakta, ett litet "z" stiger ibland).
func _place_sleeping_cat(o: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "SleepingCat"
	root.position = _alley_pt(o["s"], o["off"], 0.0)
	root.rotation.y = o["yaw"]
	_props.add_child(root)
	var fur: Material = _mats["cat"][int(o["s"]) % _mats["cat"].size()]
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 14
	sm.rings = 8
	body.mesh = sm
	body.material_override = fur
	body.transform = Transform3D(Basis().scaled(Vector3(0.36, 0.2, 0.28)), Vector3(0.0, 0.085, 0.0))
	root.add_child(body)
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.075
	hm.height = 0.14
	hm.radial_segments = 12
	hm.rings = 6
	head.mesh = hm
	head.material_override = fur
	head.position = Vector3(0.12, 0.08, -0.1)
	root.add_child(head)
	for e in [-1.0, 1.0]:
		var ear := MeshInstance3D.new()
		var em := PrismMesh.new()
		em.size = Vector3(0.05, 0.055, 0.025)
		ear.mesh = em
		ear.material_override = fur
		ear.transform = Transform3D(Basis(Vector3.BACK, e * 0.35), Vector3(0.12 + e * 0.04, 0.15, -0.11))
		root.add_child(ear)
	var tail := MeshInstance3D.new()
	var tm := CapsuleMesh.new()
	tm.radius = 0.03
	tm.height = 0.36
	tail.mesh = tm
	tail.material_override = fur
	tail.transform = Transform3D(Basis(Vector3.UP, 0.45) * Basis(Vector3.BACK, PI * 0.5), Vector3(-0.02, 0.035, -0.15))
	root.add_child(tail)
	# Andning.
	var tw := body.create_tween().set_loops()
	tw.tween_property(body, "scale", Vector3(0.36, 0.215, 0.29), 1.4).set_trans(Tween.TRANS_SINE)
	tw.tween_property(body, "scale", Vector3(0.36, 0.2, 0.28), 1.4).set_trans(Tween.TRANS_SINE)
	var z := Label3D.new()
	z.text = "z"
	z.font_size = 64
	z.pixel_size = 0.004
	z.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	z.modulate = Color(1.0, 1.0, 1.0, 0.0)
	z.outline_size = 8
	z.outline_modulate = Color(0.2, 0.25, 0.35, 0.0)
	z.position = Vector3(0.15, 0.25, -0.1)
	root.add_child(z)
	var zt := z.create_tween().set_loops()
	zt.tween_property(z, "position:y", 0.25, 0.0)
	zt.parallel().tween_property(z, "modulate:a", 0.9, 0.5)
	zt.parallel().tween_property(z, "outline_modulate:a", 0.6, 0.5)
	zt.tween_property(z, "position:y", 0.55, 1.6).set_trans(Tween.TRANS_SINE)
	zt.parallel().tween_property(z, "modulate:a", 0.0, 1.6)
	zt.parallel().tween_property(z, "outline_modulate:a", 0.0, 1.6)
	zt.tween_interval(1.2)


# ---------------------------------------------------------------- material

## Målad gräsmarkstextur (bakad i Blender) på en markyta med UV = (lateral, sträcka) i meter.
static func _grass_ground(m: ShaderMaterial) -> void:
	m.set_shader_parameter("use_albedo_texture", true)
	m.set_shader_parameter("albedo_texture", GRASS_ALBEDO)
	m.set_shader_parameter("texture_gain", 1.16)
	m.set_shader_parameter("use_normal_texture", true)
	m.set_shader_parameter("normal_texture", GRASS_NORMAL)
	m.set_shader_parameter("normal_depth", 1.2)
	m.set_shader_parameter("uv_scale", 1.0 / 3.0)          # 3 m per upprepning
	m.set_shader_parameter("offset_per_object", false)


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
	_mats["cliff"] = _toon(Color(0.44, 0.60, 0.33), Color(0.66, 0.56, 0.44), 0.55, 0.07, 0.12)
	_mats["verge"] = _toon(Color(0.47, 0.66, 0.33), Color(0.62, 0.72, 0.38), 0.4, 0.3)
	var wall := _toon(Color(1.0, 0.98, 0.95), Color(), 0.0, 0.6, 0.03)
	wall.set_shader_parameter("use_albedo_texture", true)
	wall.set_shader_parameter("albedo_texture", STONE_ALBEDO)
	wall.set_shader_parameter("use_normal_texture", true)
	wall.set_shader_parameter("normal_texture", STONE_NORMAL)
	wall.set_shader_parameter("use_roughness_texture", true)
	wall.set_shader_parameter("roughness_texture", STONE_ROUGH)
	wall.set_shader_parameter("uv_scale", 0.5)          # 2 m stenmönster
	wall.set_shader_parameter("offset_per_object", false)
	wall.set_shader_parameter("toon_specular", 0.08)
	_mats["wall"] = wall
	var road := ShaderMaterial.new()
	road.shader = ROAD_SHADER
	road.set_shader_parameter("road_albedo", ROAD_ALBEDO)
	road.set_shader_parameter("road_normal", ROAD_NORMAL)
	road.set_shader_parameter("road_roughness", ROAD_ROUGH)
	road.set_shader_parameter("toon_specular", 0.12)
	_mats["road"] = road
	_mats["sidewalk"] = _toon(Color(0.86, 0.81, 0.71), Color(0.78, 0.73, 0.65), 0.3, 0.4, 0.05)
	_mats["hill"] = _toon(Color(0.45, 0.66, 0.35), Color(0.64, 0.73, 0.40), 0.35, 0.05, 0.04)
	_grass_ground(_mats["hill"])
	_grass_ground(_mats["verge"])
	_mats["wire"] = _toon(Color(0.15, 0.14, 0.17), Color(), 0.0, 0.08, 0.0)
	# Räcken: målat i havsgrönt, lite nött och rostfläckigt.
	var rail := _toon(Color(0.24, 0.56, 0.58), Color(0.62, 0.46, 0.32), 0.18, 0.9, 0.05)
	rail.set_shader_parameter("toon_specular", 0.5)
	_mats["rail"] = rail
	var post := CylinderMesh.new()
	post.top_radius = 0.028
	post.bottom_radius = 0.032
	post.height = 1.0
	post.radial_segments = 8
	post.rings = 1
	_meshes["rail_post"] = post

	var wire := CylinderMesh.new()
	wire.top_radius = 0.028
	wire.bottom_radius = 0.028
	wire.height = 1.0
	wire.radial_segments = 4
	wire.rings = 1
	_meshes["wire"] = wire

	# Byn och bryggan.
	var pier := _toon(Color(0.66, 0.52, 0.38), Color(0.56, 0.44, 0.33), 0.35, 0.5, 0.08)
	pier.set_shader_parameter("use_vertex_color", true)
	_mats["pier"] = pier
	_mats["pier_dark"] = _toon(Color(0.36, 0.28, 0.22), Color(0.3, 0.24, 0.2), 0.3, 0.5, 0.06)
	var bunting := _toon(Color(1, 1, 1), Color(), 0.0, 0.08, 0.03)
	bunting.set_shader_parameter("use_vertex_color", true)
	_mats["bunting"] = bunting
	_mats["sign"] = [_toon(Color(0.17, 0.33, 0.45)), _toon(Color(0.55, 0.22, 0.2)),
			_toon(Color(0.2, 0.4, 0.3)), _toon(Color(0.32, 0.25, 0.38))]
	var board := BoxMesh.new()
	board.size = Vector3(1.25, 0.55, 0.06)
	_meshes["sign_board"] = board
	var arm := BoxMesh.new()
	arm.size = Vector3(1.4, 0.04, 0.04)
	_meshes["sign_arm"] = arm

	# Gränden.
	var cobble := _toon(Color(0.93, 0.88, 0.8), Color(), 0.0, 0.6, 0.03)
	cobble.set_shader_parameter("use_albedo_texture", true)
	cobble.set_shader_parameter("albedo_texture", STONE_ALBEDO)
	cobble.set_shader_parameter("use_normal_texture", true)
	cobble.set_shader_parameter("normal_texture", STONE_NORMAL)
	cobble.set_shader_parameter("use_roughness_texture", true)
	cobble.set_shader_parameter("roughness_texture", STONE_ROUGH)
	cobble.set_shader_parameter("uv_scale", 1.1)         # mindre stenar än i muren
	cobble.set_shader_parameter("offset_per_object", false)
	cobble.set_shader_parameter("toon_specular", 0.1)
	_mats["cobble"] = cobble
	_mats["wood"] = _toon(Color(0.74, 0.55, 0.35), Color(0.62, 0.45, 0.29), 0.4, 0.5, 0.12)
	_mats["wood_dark"] = _toon(Color(0.42, 0.29, 0.19), Color(), 0.0, 0.08, 0.1)
	var bulb := _toon(Color(1.0, 0.95, 0.8), Color(), 0.0, 0.08, 0.0)
	bulb.set_shader_parameter("use_vertex_color", true)
	bulb.set_shader_parameter("emission_color", Color(1.0, 0.8, 0.5))
	bulb.set_shader_parameter("emission_energy", 1.6)
	_mats["bulb"] = bulb
	var bm := SphereMesh.new()
	bm.radius = 0.05
	bm.height = 0.1
	bm.radial_segments = 8
	bm.rings = 4
	_meshes["bulb"] = bm
	_mats["cloth"] = [_toon(Color(0.95, 0.94, 0.9)), _toon(Color(0.55, 0.72, 0.86)), _toon(Color(0.93, 0.62, 0.6)),
			_toon(Color(0.98, 0.85, 0.45)), _toon(Color(0.62, 0.8, 0.62)), _toon(Color(0.36, 0.45, 0.66))]
	_mats["cat"] = [_toon(Color(0.92, 0.58, 0.26), Color(0.8, 0.46, 0.2), 0.45, 0.12, 0.05),
			_toon(Color(0.52, 0.53, 0.56), Color(0.42, 0.43, 0.46), 0.35, 0.12, 0.05),
			_toon(Color(0.16, 0.15, 0.16), Color(), 0.0, 0.1, 0.04)]
