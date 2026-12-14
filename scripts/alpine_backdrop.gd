extends Node3D
## Alpvägens 2.5D-miljö (scenes/AlpineBackdrop.tscn): målade bilder i flera djup runt den
## smala 3D-vägen. Allt är oskuggat och billigt (en textur per bild, inga skuggor), så att
## mobilen orkar 60 FPS – djupet kommer från lagren, parallaxen och dimman.
##
##   Valley    dalbotten (valley_map.jpg, speglad upprepning i shaders/valley.gdshader) som
##             ett stort, lätt lutande plan ~110 m under vägen. Följer spelaren med parallax (rör sig bara med en del av farten), så
##             den känns långt borta. Den vanliga dimman tonar den mot himlen.
##   Wings     kulisser längs vägen: klippremsan (cliff_strip.png) på bergsidan till höger,
##             kullremsorna (hill_strip_1/2.png) på dalsidan till vänster, i tre djuplager.
##             Remsorna har mjukt tonade sidor och står omlott, så de flyter ihop till ett
##             sammanhängande landskap. Bild, spegling och höjd varierar per kuliss, så samma
##             motiv inte återkommer i takt. De står på riktiga platser längs vägen (äkta
##             parallax) och flyttas fram när man åkt förbi.
##   Far       bergskedjan (mountain_panorama.png) och molnen långt fram, som följer kameran på
##             fast avstånd (man kommer aldrig närmare horisonten). Molnen driver långsamt.

const COURSE := preload("res://scripts/course.gd")
const ROAD_PATH := preload("res://scripts/road_path.gd")
const PLATFORM := preload("res://scripts/platform.gd")

@export var camera_path: NodePath
@export var road_path: NodePath
@export_group("Dalbotten")
@export var valley_depth := 110.0           ## Under vägen där spelaren är.
@export var valley_tilt_deg := 9.0          ## Planet lutar nedåt framåt (vägen lutar ~16°).
@export var valley_parallax := 0.5          ## 0 = står still i världen, 1 = följer helt med.
@export var valley_ahead := 520.0           ## Planets mitt ligger så här långt fram vid start.
@export_group("Horisonten")
@export var far_distance := 3000.0          ## Berget står så här långt fram (−Z).
@export var far_drop := 720.0               ## Bergskedjans fot under vägen (går över i dis).
@export var far_side := 0.0
@export var cloud_drift := 2.6              ## Molnens fart i sidled (m/s på flera km avstånd).
@export var cloud_span := 5600.0
@export_group("Kulisser")
@export var cliff_textures: Array[Texture2D] = []    ## Bergsidan (höger).
@export var hill_textures: Array[Texture2D] = []     ## Dalsidan (vänster).
@export var wings_ahead := 900.0            ## Kulisser läggs ut så här långt fram.

## Kulisslagren: [sida (+1 höger/-1 vänster), sidoläge (m), avstånd mellan (m), bredd (m),
## fot under vägen (m), vridning in mot vägen (grader)]. Närmast först.
## Avståndet är kortare än bredden: grannarna överlappar, och de tonade sidorna döljer skarven.
const LAYERS := [
	[1.0, 110.0, 170.0, 280.0, 20.0, 26.0],
	[1.0, 200.0, 280.0, 460.0, 60.0, 18.0],
	[1.0, 330.0, 420.0, 720.0, 120.0, 12.0],
	[-1.0, 100.0, 170.0, 280.0, 120.0, 26.0],
	[-1.0, 200.0, 290.0, 480.0, 170.0, 16.0],
	[-1.0, 340.0, 430.0, 760.0, 240.0, 10.0],
]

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
var _wing_looks := {}                 # sida -> [[material, mesh], ...]
var _layer_next: Array[float] = []    # nästa sträcka att ställa en kuliss på, per lager
var _wings: Array = []                # {node, s}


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
		_layer_next.append(-140.0 + float(i) * 17.0)
	if PLATFORM.is_mobile():
		wings_ahead = 700.0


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


# ---------------------------------------------------------------- kulisser

func _build_wing_materials() -> void:
	for side in [1.0, -1.0]:
		var looks := []
		for tex: Texture2D in (cliff_textures if side > 0.0 else hill_textures):
			if tex == null:
				continue
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_texture = tex
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.texture_repeat = false
			# Tonas bort på nära håll: en målad kuliss som kameran kommer nära blir annars en
			# suddig, jättelik bild. Från ~170 m och längre bort syns den helt.
			m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
			m.distance_fade_min_distance = 70.0
			m.distance_fade_max_distance = 170.0
			var q := QuadMesh.new()
			var aspect := float(tex.get_height()) / float(tex.get_width())
			q.size = Vector2(1.0, aspect)
			q.center_offset = Vector3(0.0, aspect * 0.5, 0.0)   # foten i nodens origo
			looks.append([m, q])
		_wing_looks[side] = looks


func _update_wings(ps: float) -> void:
	# Ta bort kulisser långt bakom spelaren.
	for i in range(_wings.size() - 1, -1, -1):
		if _wings[i]["s"] < ps - 160.0:
			(_wings[i]["node"] as Node).queue_free()
			_wings.remove_at(i)
	var horizon := minf(ps + wings_ahead, COURSE.LAST_CHUNK * COURSE.CHUNK + 400.0)
	var placed := 0
	for i in LAYERS.size():
		while _layer_next[i] < horizon and placed < 3:     # högst några per bildruta
			_place_wing(i, _layer_next[i])
			var l: Array = LAYERS[i]
			# Lite oregelbundet avstånd, så lagren inte bildar ett mönster.
			_layer_next[i] += l[2] * (0.8 + 0.4 * _hash01(i * 977 + int(_layer_next[i])))
			placed += 1


func _place_wing(layer: int, s: float) -> void:
	var l: Array = LAYERS[layer]
	var side: float = l[0]
	var looks: Array = _wing_looks.get(side, [])
	if looks.is_empty():
		return
	var rnd := _hash01(layer * 131 + int(s))
	var width: float = l[3] * (0.85 + 0.3 * rnd)
	var lat: float = l[1] * (0.9 + 0.2 * _hash01(layer * 71 + int(s) * 3))
	# Vägen slingrar: flytta ut kulissen om vägen längre fram eller bakåt skulle gå igenom den.
	lat = _clear_of_road(s, side, lat, width * 0.5)
	var p: Vector3 = _road.call("world_point", s, side * lat, -float(l[4]) * (0.9 + 0.2 * rnd))
	var f := ROAD_PATH.forward_flat(s)
	var r := ROAD_PATH.right(s)
	# Framsidan vänd bakåt längs vägen (mot den som kommer åkande), vriden in mot vägen.
	var a := deg_to_rad(float(l[5]))
	var normal := (-f * cos(a) - r * side * sin(a)).normalized()
	var x_axis := Vector3.UP.cross(normal).normalized()
	# Variation: vilken bild, spegelvänd eller inte och lite olika höjd.
	var look: Array = looks[int(_hash01(layer * 389 + int(s) * 7) * looks.size()) % looks.size()]
	var flip := -1.0 if _hash01(layer * 53 + int(s) * 11) < 0.5 else 1.0
	var tall := 0.85 + 0.4 * _hash01(layer * 17 + int(s) * 5)
	var mi := MeshInstance3D.new()
	mi.mesh = look[1]
	mi.material_override = look[0]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(Basis(x_axis * width * flip, Vector3.UP * width * tall, normal * width), p)
	_wings_root.add_child(mi)
	_wings.append({"node": mi, "s": s})


## Minsta sidoläge som håller kulissen (mitt + halva bredden) borta från vägen även där den
## slingrar tillbaka längre fram eller bakåt.
func _clear_of_road(s: float, side: float, lat: float, half_w: float) -> float:
	for _iter in 6:
		var c: Vector3 = _road.call("world_point", s, side * lat, 0.0)
		var nearest := INF
		var k := -300.0
		while k <= 300.0:
			var q: Vector3 = _road.call("world_point", s + k, 0.0, 0.0)
			nearest = minf(nearest, Vector2(q.x - c.x, q.z - c.z).length())
			k += 15.0
		var need := half_w * 0.55 + 14.0
		if nearest >= need:
			break
		lat += need - nearest + 4.0
	return lat


static func _hash01(n: int) -> float:
	return float(absi(hash(n * 2654435761)) % 10007) / 10007.0


func shift_origin(shift: Vector3) -> void:
	_valley_anchor -= shift
	for w in _wings:
		(w["node"] as Node3D).position -= shift
