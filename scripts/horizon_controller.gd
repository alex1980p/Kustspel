extends Node3D
## Horisontens målade kulisser: bergskedjan med kustbyn och molnen på himlen.
##
## Noden följer kameran på ett fast avstånd i världens -Z-riktning (dit banan och kusten
## leder, som kustbyn i bay_backdrop.gd), med foten i havsytans nivå. Man kan alltså aldrig
## åka förbi eller in i horisonten. En svag parallax: när kameran rör sig i sidled i förhållande
## till vägen följer kulisserna bara med till största delen, så de glider en aning – som
## något som verkligen ligger långt bort. Molnen står bakom bergen (och ritas före dem, så
## bergen alltid hamnar framför), högt nog att aldrig vila på vattenkanten, och driver
## mycket långsamt i sidled.
##
## Billigt på mobil: ett fåtal platta bilder (backdrop.gdshader), ingen ljussättning, inga skuggor.

@export var camera_path: NodePath
@export var road_path: NodePath
@export var distance := 1500.0        ## Så långt fram (−Z) bergen står.
@export var side_offset := 460.0      ## Sidled: + = åt land (höger), så klipporna börjar mitt i bild.
@export var parallax := 0.06          ## 0 = följer exakt, 1 = står still i världen.
@export var cloud_drift := 2.2        ## Molnens fart i sidled (meter/sekund på flera km avstånd).
@export var cloud_span := 5200.0      ## Molnen vandrar inom ±hälften av detta och börjar om.

var _camera: Node3D
var _road: Node
var _clouds: Array[Node3D] = []
var _cloud_x: Array[float] = []
var _speed: Array[float] = []


func _ready() -> void:
	_camera = get_node_or_null(camera_path)
	_road = get_node_or_null(road_path)
	for c in $Clouds.get_children():
		_clouds.append(c)
		_cloud_x.append((c as Node3D).position.x)
		# Högre/större moln driver lite fortare (enkel djupkänsla), alla åt samma håll.
		_speed.append(cloud_drift * (0.6 + 0.4 * clampf((c as Node3D).position.y / 900.0, 0.0, 1.5)))
	# Ljusheten: Compatibility-grafiken (webb/mobil) har lägre exponering, se platform.gd.
	var energy := 1.35 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 1.0
	for mi in find_children("*", "GeometryInstance3D", true, false):
		var m := (mi as GeometryInstance3D).material_override as ShaderMaterial
		if m:
			m.set_shader_parameter("energy", energy * float(m.get_meta("energy", 1.0)))
	_follow()


func _process(delta: float) -> void:
	_follow()
	for i in _clouds.size():
		_cloud_x[i] += _speed[i] * delta
		if _cloud_x[i] > cloud_span * 0.5:
			_cloud_x[i] -= cloud_span
		_clouds[i].position.x = _cloud_x[i]


func _follow() -> void:
	if _camera == null:
		return
	var cam := _camera.global_position
	var sea_y := cam.y - 150.0
	var center := cam
	if _road:
		if not _road.is_node_ready():
			return        # vägen (och spelaren den följer) är inte klar än
		sea_y = _road.call("sea_level")
		center = _road.call("world_point", _road.call("player_s"), 0.0, 0.0)
	# Kamerans avvikelse från vägens mitt följs bara till (1 - parallax).
	var x := cam.x - (cam.x - center.x) * parallax
	var z := cam.z - (cam.z - center.z) * parallax
	global_position = Vector3(x + side_offset, sea_y, z - distance)
