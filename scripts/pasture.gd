extends Node3D
## Betesvägarnas egna hinder (alpvägen, alley.gd) – andra än kustgrändernas pöl/låda/kicker:
##  - Färist (a ≈ 30 m in): stålrör tvärs över grusvägen. Som gruset: manual glider över,
##    annars tappar man fästet (alpine_tricks.on_rough_ground("färisten")).
##  - Höbal (a ≈ 50, före kullen): en liggande rundbal på ena halvan. Hoppa över den
##    (Höbalshopp, hoppet blir extra högt när en bal står rakt fram) eller styr runt.
##    Rakt in = vurpa: kroppen tumlar över balen (den har en krockyta för ragdollen).
##  - Bom (a ≈ 96, i svängen tillbaka): en rödvit bom på höfthöjd över hela vägen. Huka under
##    den (Under bommen!) eller hoppa över (Över bommen!); annars vurpa, och bommen bryts
##    loss och flyger iväg.
## (Undantag från "hinder ger inga vurpor": användaren ville att balen och bommen fäller en.)
## Skapas av hazards.gd på alpvägen; place(idx) när en Betesväg närmar sig. Allt i vägens
## koordinater (s, sidoläge från betesvägens mitt), varje hinder är en mesh med hörnfärger.

const ALLEY := preload("res://scripts/alley.gd")
const COWS := preload("res://scripts/cows.gd")
const TOON := preload("res://shaders/toon.gdshader")
const RAGDOLL := preload("res://scripts/ragdoll.gd")

const GRID_A := 30.0
const BALE_A := 50.0
const BOOM_A := 96.0
const BALE_R := 0.5           ## Balens radie (ligger ner: toppen 1 m upp).
const BOOM_H := 1.05          ## Bommens höjd över marken.
@export var bale_clear := 0.55     ## Så här högt (över marken) räcker för att komma över balen.
@export var boom_clear := 1.2      ## ...och över bommen.
@export var bale_points := 300
@export var boom_points := 300
@export var boom_fly_time := 6.0   ## Så länge den lossbrutna bommen finns kvar.

var _road: Node
var _player: Node
var _game: Node
var _mat: ShaderMaterial
var _rng := RandomNumberGenerator.new()
var items: Array = []          # {kind, idx, s, off, node, done, (bar)}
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
		var rb = it.get("flying")
		if rb != null and is_instance_valid(rb):
			(rb as Node).queue_free()
	items.clear()
	_prev_ps = 0.0


## Hindren på Betesvägen idx.
func place(idx: int) -> void:
	var base := float(idx) * ALLEY.CHUNK
	_add("grid", idx, base + GRID_A, 0.0, _grid_parts(idx, base + GRID_A))
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var off := side * (ALLEY.HALF - BALE_R - 0.15)
	var bale := _add("bale", idx, base + BALE_A, off, _bale_parts())
	_add_bale_body(bale["node"])
	var boom := _add("boom", idx, base + BOOM_A, 0.0, _boom_parts(idx, base + BOOM_A, false))
	# Själva bommen är en egen mesh: den kan brytas loss och flyga iväg.
	var bar := _mesh(_boom_parts(idx, base + BOOM_A, true))
	boom["node"].add_child(bar)
	boom["bar"] = bar


func _mesh(parts: Array) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = COWS._merge(parts)
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _add(kind: String, idx: int, s: float, off: float, parts: Array) -> Dictionary:
	var mi := _mesh(parts)
	add_child(mi)
	var it := {"kind": kind, "idx": idx, "s": s, "off": off, "node": mi, "done": false}
	_place(it)
	items.append(it)
	return it


## Balen får en krockyta som bara ragdollen känner (kraschmarkens lager): vid en vurpa
## slår kroppen i balen och tumlar över den i stället för att glida rakt igenom.
func _add_bale_body(node: Node3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = RAGDOLL.GROUND_LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = BALE_R
	cyl.height = 1.0
	cs.shape = cyl
	cs.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0, BALE_R, 0))
	body.add_child(cs)
	node.add_child(body)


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


## bar = false: stolparna, true: bara själva bommen (rödvita bitar).
func _boom_parts(idx: int, s: float, bar: bool) -> Array:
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
	if not bar:
		for side in [-1.0, 1.0]:
			parts.append([post, Transform3D(Basis(), Vector3(side * hw, (BOOM_H + 0.35) * 0.5, 0)), Color(0.50, 0.37, 0.25)])
		return parts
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
				# Framsidan av balen: står man kvar på marken är det en vurpa direkt (kroppen
				# slår i balen). Är man på väg upp avgörs det mitt över balen.
				var lat := ALLEY.center(it["idx"], s) + float(it["off"])
				var lat_d := float(_player.get("lateral")) - lat
				if absf(lat_d) >= BALE_R + 0.45:
					if _prev_ps < s and ps >= s:
						it["done"] = true        # förbi vid sidan om
					continue
				var front := s - BALE_R - 0.25
				if _prev_ps < front and ps >= front and air < bale_clear * 0.5:
					it["done"] = true
					tricks.on_obstacle_crash(1.0 if lat_d >= 0.0 else -1.0)
				elif _prev_ps < s and ps >= s:
					it["done"] = true
					if air > bale_clear:
						tricks.on_obstacle_passed("Höbalshopp", bale_points)
					else:
						tricks.on_obstacle_crash(1.0 if lat_d >= 0.0 else -1.0)
			"boom":
				var front := s - 0.35
				if _prev_ps < front and ps >= front:
					it["done"] = true
					if air > boom_clear:
						tricks.on_obstacle_passed("Över bommen", boom_points)
					elif _player.get("tucking"):
						tricks.on_obstacle_passed("Under bommen", boom_points)
					else:
						_break_boom(it)
						tricks.on_obstacle_crash(1.0 if _rng.randf() < 0.5 else -1.0)
	_prev_ps = ps


## Bommen bryts loss: den blir ett eget fysikobjekt som far iväg framåt och snurrar, landar på
## kraschmarken (samma lager som ragdollen) och försvinner efter en stund.
func _break_boom(it: Dictionary) -> void:
	var bar: MeshInstance3D = it.get("bar")
	if bar == null or not is_instance_valid(bar):
		return
	it["bar"] = null
	var xf := bar.global_transform
	var rb := RigidBody3D.new()
	rb.collision_layer = 0
	rb.collision_mask = RAGDOLL.GROUND_LAYER
	rb.mass = 4.0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.7
	pm.bounce = 0.25
	rb.physics_material_override = pm
	var hw := ALLEY.half(it["idx"], it["s"]) + 0.35
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(hw * 2.0, 0.13, 0.13)
	cs.shape = box
	cs.position = Vector3(0, BOOM_H, 0)
	rb.add_child(cs)
	add_child(rb)
	rb.global_transform = xf
	bar.get_parent().remove_child(bar)
	rb.add_child(bar)
	bar.transform = Transform3D()
	var basis := xf.basis.orthonormalized()
	var fwd := -basis.z
	var speed := maxf(float(_player.get("forward_speed")), 4.0)
	rb.linear_velocity = fwd * speed * 0.8 + Vector3.UP * (2.5 + speed * 0.12)
	rb.angular_velocity = basis.y * _rng.randf_range(-3.0, 3.0) + fwd * _rng.randf_range(-6.0, 6.0) \
			+ basis.x * _rng.randf_range(-4.0, 4.0)
	it["flying"] = rb
	get_tree().create_timer(boom_fly_time).timeout.connect(func() -> void:
		if is_instance_valid(rb):
			rb.queue_free())
