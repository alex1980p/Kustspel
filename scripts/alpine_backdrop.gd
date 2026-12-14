extends Node3D
## Alpvägens 2.5D-miljö (scenes/AlpineBackdrop.tscn): målade bilder i flera djup runt den
## smala 3D-vägen. Allt är oskuggat och billigt (en textur per bild, inga skuggor), så att
## mobilen orkar 60 FPS – djupet kommer från lagren, parallaxen och dimman.
##
##   Valley    dalbotten (valley_map.jpg, speglad upprepning i shaders/valley.gdshader) som
##             ett stort, lätt lutande plan ~110 m under vägen. Följer spelaren med parallax
##             (rör sig bara med en del av farten), så den känns långt borta.
##   Wings     sidobergen: obrutna band längs vägen, i tre djup på bergsidan till höger
##             (cliff_strip.png). Dalsidan till vänster är öppen: bara dalbotten och horisonten.
##             Bilden upprepas speglad (shaders/painted_strip.gdshader), så bandet byts aldrig
##             ut. Längst fram sjunker bandet mjukt ner i dalbotten (inget tvärt slut). Banden
##             följer en utjämnad version av vägen (inga tvära kurvor) och står på riktiga
##             platser: äkta parallax.
##   Ring      bergskedjan (mountain_panorama.png) runt hela horisonten, på insidan av en
##             cylinder som följer kameran (shaders/horizon_ring.gdshader).
##   Far       berget med byn (alpine_mountain.png) mitt fram och molnen, som följer kameran
##             på fast avstånd (man kommer aldrig närmare horisonten). Molnen driver långsamt.

const COURSE := preload("res://scripts/course.gd")
const ROAD_PATH := preload("res://scripts/road_path.gd")
const PLATFORM := preload("res://scripts/platform.gd")

@export var camera_path: NodePath
@export var road_path: NodePath
@export_group("Dalbotten")
@export var valley_depth := 110.0           ## Under vägen där spelaren är.
@export var valley_tilt_deg := 9.0          ## Planet lutar nedåt framåt (vägen lutar ~16°).
@export var valley_parallax := 0.5          ## 0 = står still i världen, 1 = följer helt med.
@export var valley_ahead := 2500.0          ## Planets mitt så här långt fram: det når förbi bergen,
                                            ## så bergen står på dalbotten i stället för att sväva.
@export_group("Horisonten")
@export var far_distance := 2900.0          ## Byberget står så här långt fram (−Z).
@export var far_drop := 520.0               ## Bybergets fot under vägen (byn vid dalens horisont).
@export var far_side := 0.0
@export var cloud_drift := 2.6              ## Molnens fart i sidled (m/s på flera km avstånd).
@export var cloud_span := 5600.0
@export var ring_texture: Texture2D
@export var ring_radius := 3000.0           ## Bergsringen runt kameran (bakom byberget).
@export var ring_drop := 640.0              ## Ringens fot under vägen (går över i dis).
@export var ring_tiles := 2                 ## Panoramat varvet runt: färre = större (närmare) berg.
@export_group("Kulisser")
@export var cliff_textures: Array[Texture2D] = []    ## Bergsidan (höger).
@export var hill_textures: Array[Texture2D] = []     ## Dalsidan (vänster), används inte nu.
@export var wings_ahead := 1700.0           ## Sidobergen byggs ut så här långt fram.
@export var wings_taper := 650.0            ## Så här långt före slutet börjar bandet sjunka ner i dalen.

## Sidobergens band: [sida (+1 höger/-1 vänster), sidoläge från den utjämnade vägen (m),
## bildbredd längs vägen (m), fot under vägen (m), bild (index i cliff/hill_textures)].
## Foten ligger alltid under dalbotten (som är minst valley_depth under vägen), så banden
## står på dalen och bildens nederkant syns aldrig. Längre bort: större bild, så att bortre
## band sticker upp bakom de närmare.
const LAYERS := [
	[1.0, 190.0, 800.0, 125.0, 0],
	[1.0, 330.0, 1250.0, 135.0, 0],
	[1.0, 520.0, 1800.0, 150.0, 0],
	# Dalsidan (vänster) har inga band: utsikten över dalbotten ska vara fri.
]
const SEG_LEN := 240.0      # ett bandstycke (en mesh) per så här många meter
const STEP := 10.0          # punkter längs bandet
const SMOOTH := 240.0       # vägen utjämnas över ±så här många meter

var _camera: Node3D
var _road: Node
var _valley: MeshInstance3D
var _far: Node3D
var _wings_root: Node3D
var _clouds: Array[Node3D] = []
var _cloud_x: Array[float] = []
var _cloud_speed: Array[float] = []
var _valley_anchor := Vector3.ZERO
var _anchor_set := false
var _ring: MeshInstance3D
var _layer_mats: Array = []           # ShaderMaterial (eller null) per band
var _layer_aspect: Array[float] = []
var _layer_next: Array[float] = []    # nästa bandstyckes början, per band
var _wings: Array = []                # {node, s_end}
var _frame_cache := {}                # int(s / STEP) -> [utjämnad vägpunkt, höger]


func _ready() -> void:
	add_to_group("origin_shift")
	_camera = get_node_or_null(camera_path)
	_road = get_node_or_null(road_path)
	_valley = $Valley
	_far = $Far
	_wings_root = $Wings
	for c in $Far/Clouds.get_children():
		_clouds.append(c)
		_cloud_x.append((c as Node3D).position.x)
		_cloud_speed.append(cloud_drift * (0.6 + 0.4 * clampf((c as Node3D).position.y / 1200.0, 0.0, 1.5)))
	# Compatibility-grafiken (webb/mobil) har lägre exponering, se platform.gd.
	var energy := 1.3 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 1.0
	for mi in $Far.find_children("*", "GeometryInstance3D", true, false):
		var m := (mi as GeometryInstance3D).material_override as ShaderMaterial
		if m:
			m.set_shader_parameter("energy", energy * float(m.get_meta("energy", 1.0)))
	_build_wing_materials()
	for i in LAYERS.size():
		_layer_next.append(-240.0)
	_build_ring(energy)
	if PLATFORM.is_mobile():
		wings_ahead = 1400.0


func _process(delta: float) -> void:
	if _road == null or not _road.is_node_ready():
		return
	var ps: float = _road.call("player_s")
	var center: Vector3 = _road.call("world_point", ps, 0.0, 0.0)
	_follow_valley(center)
	_follow_far(center)
	_update_wings(ps)
	for i in _clouds.size():
		_cloud_x[i] += _cloud_speed[i] * delta
		if _cloud_x[i] > cloud_span * 0.5:
			_cloud_x[i] -= cloud_span
		_clouds[i].position.x = _cloud_x[i]


# ---------------------------------------------------------------- dalbotten

func _follow_valley(center: Vector3) -> void:
	if not _anchor_set:
		_valley_anchor = center
		_anchor_set = true
	# Sidled och framåt: bara en del av spelarens rörelse (parallax). Höjden följer vägen.
	var d := center - _valley_anchor
	var p := _valley_anchor + Vector3(d.x, 0.0, d.z) * valley_parallax
	_valley.global_position = Vector3(p.x, center.y - valley_depth, p.z - valley_ahead)
	_valley.rotation = Vector3(deg_to_rad(-90.0 - valley_tilt_deg), 0.0, 0.0)
	# Planet lutar: framkanten högre upp mot berget. Mitten flyttas ner så att lutningen
	# börjar där spelaren är (planet ligger valley_depth under vägen rakt nedanför).
	_valley.global_position.y -= tan(deg_to_rad(valley_tilt_deg)) * valley_ahead


# ---------------------------------------------------------------- horisonten

func _follow_far(center: Vector3) -> void:
	var cam := _camera.global_position if _camera else center
	# Kameran: följer nästan helt (en aning parallax i sidled, som horisonten vid kusten).
	var x := cam.x - (cam.x - center.x) * 0.06
	var z := cam.z - (cam.z - center.z) * 0.06
	_far.global_position = Vector3(x + far_side, center.y - far_drop, z - far_distance)
	if _ring:
		_ring.global_position = Vector3(x, center.y - ring_drop, z)


## Cylindern för bergsringen: insidan mot kameran, panoramat ring_tiles gånger varvet runt.
## Varvet börjar och slutar rakt fram (−Z), bakom byberget: där möts panoramats två låga
## ändar (med udda antal kopior är de olika ändar, men skarven syns aldrig bakom byberget).
## Med tre kopior står ringens höga toppar snett åt sidorna (±60°) och rakt bakåt.
func _build_ring(energy: float) -> void:
	if ring_texture == null:
		return
	var arc := TAU * ring_radius / float(ring_tiles)
	var h := arc * float(ring_texture.get_height()) / float(ring_texture.get_width())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 96
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		var p0 := Vector3(sin(a0), 0.0, -cos(a0)) * ring_radius
		var p1 := Vector3(sin(a1), 0.0, -cos(a1)) * ring_radius
		var u0 := float(i) / n * ring_tiles
		var u1 := float(i + 1) / n * ring_tiles
		var up := Vector3.UP * h
		for v in [[p0, u0, 1.0], [p1, u1, 1.0], [p1 + up, u1, 0.0], [p0, u0, 1.0], [p1 + up, u1, 0.0], [p0 + up, u0, 0.0]]:
			st.set_uv(Vector2(v[1], v[2]))
			st.add_vertex(v[0])
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/horizon_ring.gdshader")
	m.set_shader_parameter("tex", ring_texture)
	m.set_shader_parameter("energy", energy)
	m.render_priority = -3          # bakom byberget och molnen
	_ring = MeshInstance3D.new()
	_ring.name = "Ring"
	_ring.mesh = st.commit()
	_ring.material_override = m
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.extra_cull_margin = ring_radius
	add_child(_ring)


# ---------------------------------------------------------------- sidobergen

func _build_wing_materials() -> void:
	for l: Array in LAYERS:
		var list: Array[Texture2D] = cliff_textures if l[0] > 0.0 else hill_textures
		var tex: Texture2D = list[int(l[4]) % list.size()] if not list.is_empty() else null
		if tex == null:
			_layer_mats.append(null)
			_layer_aspect.append(0.0)
			continue
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/painted_strip.gdshader")
		m.set_shader_parameter("tex", tex)
		m.set_shader_parameter("taper", wings_taper)
		_layer_mats.append(m)
		_layer_aspect.append(float(tex.get_height()) / float(tex.get_width()))


func _update_wings(ps: float) -> void:
	for i in range(_wings.size() - 1, -1, -1):
		if _wings[i]["s_end"] < ps - 220.0:
			(_wings[i]["node"] as Node).queue_free()
			_wings.remove_at(i)
	var horizon := minf(ps + wings_ahead, COURSE.LAST_CHUNK * COURSE.CHUNK + 2000.0)
	# Bandets slut följer med framför spelaren: där sjunker berget ner i dalbotten.
	for m in _layer_mats:
		if m:
			(m as ShaderMaterial).set_shader_parameter("end_s", horizon - 40.0)
	var built := 0
	# Start från en checkpoint: hoppa över bandstyckena långt bakom spelaren.
	var behind := floorf(ps / SEG_LEN) * SEG_LEN - SEG_LEN
	for i in LAYERS.size():
		_layer_next[i] = maxf(_layer_next[i], behind)
		while _layer_next[i] < horizon and built < 2:     # högst några per bildruta
			_build_band(i, _layer_next[i])
			_layer_next[i] += SEG_LEN
			built += 1


## Ett bandstycke: en målad remsa som står upp längs den utjämnade vägen, från s0 till s0+SEG_LEN.
## Allt räknas från s (aldrig från förra stycket), så styckena möts exakt.
func _build_band(layer: int, s0: float) -> void:
	var mat: ShaderMaterial = _layer_mats[layer]
	if mat == null:
		return
	var l: Array = LAYERS[layer]
	var side: float = l[0]
	var tile: float = l[2]
	var height := tile * _layer_aspect[layer]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := int(SEG_LEN / STEP)
	var prev := []
	for c in cols + 1:
		var s := s0 + float(c) * STEP
		var fr: Array = _frame(s)
		var foot: Vector3 = fr[0] + fr[1] * side * float(l[1]) + Vector3.DOWN * float(l[3])
		# Lugn variation i höjd längs bandet, så bergsryggen inte blir en linjal.
		var hv := 1.0 + 0.12 * sin(s / 190.0 + layer * 1.7) + 0.06 * sin(s / 77.0 + layer)
		var top := foot + Vector3.UP * height * hv
		var u := s / tile + layer * 0.37
		var cur := [_wings_root.to_local(foot), _wings_root.to_local(top), u, s]
		if not prev.is_empty():
			# UV2: vägläget s och hur djupt bandet kan sjunka (shadern sänker slutet).
			var ps_: float = prev[3]
			for v in [[prev[0], prev[2], 1.0, ps_], [cur[0], u, 1.0, s], [cur[1], u, 0.0, s], [prev[0], prev[2], 1.0, ps_], [cur[1], u, 0.0, s], [prev[1], prev[2], 0.0, ps_]]:
				st.set_uv(Vector2(v[1], v[2]))
				st.set_uv2(Vector2(v[3], height * 1.3))
				st.add_vertex(v[0])
		prev = cur
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wings_root.add_child(mi)
	_wings.append({"node": mi, "s_end": s0 + SEG_LEN})


## Utjämnad vägpunkt och höger-riktning vid s: medel över ±SMOOTH meter, så banden följer
## vägens stora drag utan dess tvära kurvor (de skulle annars vika sig och korsa vägen).
func _frame(s: float) -> Array:
	var key := int(roundf(s / STEP))
	if _frame_cache.has(key):
		return _frame_cache[key]
	var p := Vector3.ZERO
	var r := Vector3.ZERO
	var n := 0
	var k := -SMOOTH
	while k <= SMOOTH + 0.1:
		var c: Vector3 = _road.call("world_point", s + k, 0.0, 0.0)
		p += c
		r += (_road.call("world_point", s + k, 1.0, 0.0) as Vector3) - c
		n += 1
		k += 40.0
	r.y = 0.0
	var fr := [p / float(n), r.normalized()]
	_frame_cache[key] = fr
	if _frame_cache.size() > 400:
		_frame_cache.erase(_frame_cache.keys()[0])
	return fr


func shift_origin(shift: Vector3) -> void:
	_valley_anchor -= shift
	_frame_cache.clear()
	for w in _wings:
		(w["node"] as Node3D).position -= shift
