extends Node3D
## Betesvägarnas egna hinder (alpvägen, alley.gd) – andra än kustgrändernas pöl/låda/kicker:
##  - Färist (a ≈ 30 m in): stålrör tvärs över grusvägen. Som gruset: manual glider över,
##    annars tappar man fästet (alpine_tricks.on_rough_ground("färisten")).
##  - Höbal (a ≈ 50, före kullen): en liggande rundbal på ena halvan. Hoppa över den
##    (Höbalshopp, hoppet blir extra högt när en bal står rakt fram) eller styr runt.
##    Rakt in = snubbel, ingen vurpa.
##  - Bom (a ≈ 96, i svängen tillbaka): en rödvit bom på knähöjd över hela vägen. Huka under
##    den (Under bommen!) eller hoppa över (Över bommen!); annars snubbel.
## Skapas av hazards.gd på alpvägen; place(idx) när en Betesväg närmar sig. Allt i vägens
## koordinater (s, sidoläge från betesvägens mitt), varje hinder är en mesh med hörnfärger.

const ALLEY := preload("res://scripts/alley.gd")
const COWS := preload("res://scripts/cows.gd")
const TOON := preload("res://shaders/toon.gdshader")

const GRID_A := 30.0
const BALE_A := 50.0
const BOOM_A := 96.0
const BALE_R := 0.5           ## Balens radie (ligger ner: toppen 1 m upp).
const BOOM_H := 1.05          ## Bommens höjd över marken.
@export var bale_clear := 0.55     ## Så här högt (över marken) räcker för att komma över balen.
@export var boom_clear := 1.2      ## ...och över bommen.
@export var bale_points := 300
@export var boom_points := 300

var _road: Node
var _player: Node
var _game: Node
var _mat: ShaderMaterial
var _rng := RandomNumberGenerator.new()
var items: Array = []          # {kind, idx, s, off, node, done}
var _prev_ps := 0.0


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
	_mat.set_shader_parameter("paint_strength", 0.05)
	_mat.set_shader_parameter("rim_strength", 0.25)


func reset() -> void:
	for it in items:
		(it["node"] as Node).queue_free()
	items.clear()
	_prev_ps = 0.0


## Hindren på Betesvägen idx.
func place(idx: int) -> void:
	var base := float(idx) * ALLEY.CHUNK
	_add("grid", idx, base + GRID_A, 0.0, _grid_parts(idx, base + GRID_A))
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var off := side * (ALLEY.HALF - BALE_R - 0.15)
	_add("bale", idx, base + BALE_A, off, _bale_parts())
	_add("boom", idx, base + BOOM_A, 0.0, _boom_parts(idx, base + BOOM_A))


func _add(kind: String, idx: int, s: float, off: float, parts: Array) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = COWS._merge(parts)
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var it := {"kind": kind, "idx": idx, "s": s, "off": off, "node": mi, "done": false}
	_place(it)
	items.append(it)


## Ställ hindret på grusvägen, vänt längs den (x = tvärs över, -z = framåt).
func _place(it: Dictionary) -> void:
	var idx: int = it["idx"]
	var s: float = it["s"]
	var p := _pt(idx, s, it["off"])
	var fwd := (_pt(idx, s + 0.5, it["off"]) - _pt(idx, s - 0.5, it["off"])).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd)
	(it["node"] as Node3D).global_transform = Transform3D(Basis(right, up, -fwd), p)   # hazards.gd flyttar sig själv vid origin shift
	(it["node"] as Node3D).reset_physics_interpolation()


func _pt(idx: int, s: float, off: float) -> Vector3:
	return _road.world_point(s, ALLEY.center(idx, s) + off, ALLEY.ground(idx, s))


# ---------------------------------------------------------------- former

func _grid_parts(idx: int, s: float) -> Array:
	var w := ALLEY.half(idx, s) * 2.0 + 0.5
	var pit := BoxMesh.new()
	pit.size = Vector3(w, 0.04, 2.2)
	var edge := BoxMesh.new()
	edge.size = Vector3(w, 0.12, 0.22)
	var bar := CylinderMesh.new()
	bar.top_radius = 0.045
	bar.bottom_radius = 0.045
	bar.height = w
	bar.radial_segments = 6
	bar.rings = 1
	var across := Basis(Vector3.BACK, PI * 0.5)
	var parts := [
		[pit, Transform3D(Basis(), Vector3(0, 0.0, 0)), Color(0.16, 0.15, 0.15)],
		[edge, Transform3D(Basis(), Vector3(0, 0.04, -1.15)), Color(0.72, 0.70, 0.66)],
		[edge, Transform3D(Basis(), Vector3(0, 0.04, 1.15)), Color(0.72, 0.70, 0.66)],
	]
	for k in 8:
		parts.append([bar, Transform3D(across, Vector3(0, 0.07, -0.95 + k * 0.27)), Color(0.62, 0.64, 0.68)])
	return parts


func _bale_parts() -> Array:
	var bale := CylinderMesh.new()
	bale.top_radius = BALE_R
	bale.bottom_radius = BALE_R
	bale.height = 1.0
	bale.radial_segments = 14
	bale.rings = 1
	var band := CylinderMesh.new()
	band.top_radius = BALE_R + 0.01
	band.bottom_radius = BALE_R + 0.01
	band.height = 0.08
	band.radial_segments = 14
	band.rings = 1
	var across := Basis(Vector3.BACK, PI * 0.5)
	return [
		[bale, Transform3D(across, Vector3(0, BALE_R, 0)), Color(0.88, 0.75, 0.42)],
		[band, Transform3D(across, Vector3(-0.25, BALE_R, 0)), Color(0.80, 0.62, 0.30)],
		[band, Transform3D(across, Vector3(0.25, BALE_R, 0)), Color(0.80, 0.62, 0.30)],
	]


func _boom_parts(idx: int, s: float) -> Array:
	var hw := ALLEY.half(idx, s) + 0.35
	var post := BoxMesh.new()
	post.size = Vector3(0.16, BOOM_H + 0.35, 0.16)
	var seg := CylinderMesh.new()
	seg.top_radius = 0.065
	seg.bottom_radius = 0.065
	seg.height = hw * 2.0 / 7.0
	seg.radial_segments = 8
	seg.rings = 1
	var across := Basis(Vector3.BACK, PI * 0.5)
	var parts := []
	for side in [-1.0, 1.0]:
		parts.append([post, Transform3D(Basis(), Vector3(side * hw, (BOOM_H + 0.35) * 0.5, 0)), Color(0.50, 0.37, 0.25)])
	for k in 7:
		var x := -hw + seg.height * (k + 0.5)
		parts.append([seg, Transform3D(across, Vector3(x, BOOM_H, 0)), Color(0.86, 0.22, 0.18) if k % 2 == 0 else Color(0.97, 0.95, 0.90)])
	return parts


# ---------------------------------------------------------------- regler

## En höbal rakt fram på Betesvägen (alpine_tricks hoppar då högre)?
func obstacle_ahead(s: float, lat: float, dist: float) -> bool:
	for it in items:
		if it["kind"] != "bale" or it["done"]:
			continue
		var d: float = it["s"] - s
		if d > 0.0 and d < dist and absf(lat - (ALLEY.center(it["idx"], it["s"]) + it["off"])) < 1.2:
			return true
	return false


func _physics_process(_delta: float) -> void:
	if _road == null or _player == null:
		return
	var ps: float = _road.player_s()
	var active: bool = _player.get("active") and not _player.get("is_crashed")
	var aidx: int = _player.get("alley_idx")
	var tricks = _player.get("alpine_tricks")
	for i in range(items.size() - 1, -1, -1):
		var it: Dictionary = items[i]
		if it["s"] < ps - 40.0:
			(it["node"] as Node).queue_free()
			items.remove_at(i)
			continue
		if it["done"] or not active or tricks == null:
			continue
		var s: float = it["s"]
		if aidx != it["idx"]:
			continue
		var air: float = float(_player.get("air_height")) - float(_player.get("ground_height"))
		match it["kind"]:
			"grid":
				if ps > s - 1.0 and ps < s + 1.0 and air < 0.15:
					it["done"] = true
					tricks.on_rough_ground("färisten")
			"bale":
				if _prev_ps < s and ps >= s:
					it["done"] = true
					var lat := ALLEY.center(it["idx"], s) + float(it["off"])
					if absf(float(_player.get("lateral")) - lat) < BALE_R + 0.45:
						if air > bale_clear:
							tricks.on_obstacle_passed("Höbalshopp", bale_points)
						else:
							tricks.on_obstacle_hit("Rakt in i höbalen!")
			"boom":
				if _prev_ps < s and ps >= s:
					it["done"] = true
					if air > boom_clear:
						tricks.on_obstacle_passed("Över bommen", boom_points)
					elif _player.get("tucking"):
						tricks.on_obstacle_passed("Under bommen", boom_points)
					else:
						tricks.on_obstacle_hit("Bommen! Huka nästa gång")
	_prev_ps = ps
