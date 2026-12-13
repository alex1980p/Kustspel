extends Node3D
## Fjärran kustby långt fram och nedanför vägen: en bukt med sandstrand, en grön halvö,
## hundratals små färgglada hus och klippor i vattnet (havets djupskum ger vita vågor runt dem).
## Noden följer med spelaren på avstånd (road_generator.gd), med origo i havsytans nivå.
## Lokala koordinater: -Z = framåt, -X = ut mot havet (vänster), +X = land.

const TOON := preload("res://shaders/toon.gdshader")

@export var size_x := 1100.0
@export var z_near := 200.0
@export var z_far := -1000.0
@export var cell := 10.0
@export var house_count := 750
@export var rock_count := 45
@export var seed_value := 2024

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = seed_value
	_build_terrain()
	_build_town()
	_build_rocks()


# ------------------------------------------------------------ form

static func _ss(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Strandlinjens x för ett visst z: först vägens stupkust, sedan en bukt som viker in
## åt höger och fortsätter inåt land längst bort (bakom ligger de målade bergen).
static func coast_x(z: float) -> float:
	# (Halvön längst bort är borttagen: där är det öppet hav upp till de målade bergen.)
	return -60.0 + 135.0 * _ss(-90.0, -320.0, z) + 40.0 * _ss(-430.0, -720.0, z) + 12.0 * sin(z * 0.031)


static func _noise(x: float, z: float) -> float:
	return sin(x * 0.021 + z * 0.013) * 0.5 + sin(x * 0.047 - z * 0.031 + 1.7) * 0.3 + sin(z * 0.071 + 0.4) * 0.2


func height(x: float, z: float) -> float:
	var d := x - coast_x(z)
	if d < 0.0:
		# Havsbotten: grunt nära stranden, sedan brant ner mot djupt vatten.
		# Mjukt sluttande (ingen tvär kant), så turkosa grundet tonar jämnt över i djupblått.
		var bed := -2.5 + d * 0.3 - _ss(15.0, 170.0, -d) * 220.0
		# Tona ner botten mot buktens närmaste kant så ingen kant syns i vattnet.
		bed -= _ss(z_near - 220.0, z_near, z) * 300.0
		return maxf(bed, -420.0)
	var h: float
	if d < 24.0:
		h = 0.2 + d * 0.07         # sandstrand
	else:
		h = 1.9 + (d - 24.0) * 0.30
		h += _noise(x, z) * 7.0 * minf((d - 24.0) / 40.0, 1.0)
	# Låga strandkullar: bakom dem reser sig de målade bergen (HorizonBackdrop.tscn), så
	# landet planar ut i stället för att bli en egen hög ås vid horisonten.
	# (Den gröna halvö-kullen längst bort är borttagen – där står nu bergens klippor.)
	if h > 12.0:
		h = 12.0 + (h - 12.0) * 0.12
	return minf(h, 26.0)


# ------------------------------------------------------------ terräng

func _build_terrain() -> void:
	var nx := int(size_x / cell)
	var nz := int((z_near - z_far) / cell)
	var x0 := -size_x * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in nz + 1:
		for ix in nx + 1:
			var x := x0 + ix * cell
			var z := z_near - iz * cell
			var h := height(x, z)
			var slope := absf(height(x + 2.0, z) - h) + absf(height(x, z - 2.0) - h)
			st.set_color(_ground_color(x, z, h, slope * 0.5))
			st.add_vertex(Vector3(x, h, z))
	for iz in nz:
		for ix in nx:
			var a := iz * (nx + 1) + ix
			var b := a + 1
			var c := a + nx + 1
			var d := c + 1
			st.add_index(a)
			st.add_index(b)
			st.add_index(c)
			st.add_index(b)
			st.add_index(d)
			st.add_index(c)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = st.commit()
	mi.material_override = _toon_vc(0.1, 0.06)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _ground_color(x: float, z: float, h: float, slope: float) -> Color:
	var d := x - coast_x(z)
	if h < 0.0:
		return Color(0.80, 0.74, 0.60)
	if d < 26.0 and h < 3.0:
		return Color(0.96, 0.87, 0.67)   # sand
	var n := _noise(x * 1.7, z * 1.7) * 0.5 + 0.5
	var green := Color(0.38, 0.58, 0.29).lerp(Color(0.56, 0.68, 0.34), n)
	if slope > 1.2:
		return green.lerp(Color(0.64, 0.57, 0.48), clampf((slope - 1.2) / 1.5, 0.0, 0.8))
	return green


# ------------------------------------------------------------ by

func _build_town() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var roof := PrismMesh.new()
	roof.size = Vector3.ONE
	var walls := _multimesh(box, house_count)
	var roofs := _multimesh(roof, house_count)

	var wall_cols := [Color(0.98, 0.96, 0.90), Color(0.95, 0.90, 0.80), Color(0.99, 0.88, 0.70),
		Color(0.86, 0.90, 0.94), Color(0.92, 0.80, 0.72)]
	var roof_cols := [Color(0.88, 0.45, 0.25), Color(0.80, 0.36, 0.22), Color(0.38, 0.55, 0.80),
		Color(0.30, 0.48, 0.70), Color(0.40, 0.66, 0.62), Color(0.70, 0.74, 0.40), Color(0.92, 0.62, 0.30)]

	var placed := 0
	var tries := 0
	while placed < house_count and tries < house_count * 12:
		tries += 1
		var z := _rng.randf_range(-60.0, -860.0)
		var x := coast_x(z) + _rng.randf_range(18.0, 280.0)
		var h := height(x, z)
		if h < 2.2 or h > 85.0:
			continue
		var slope := absf(height(x + 4.0, z) - h) + absf(height(x, z - 4.0) - h)
		if slope > 3.2:
			continue
		# Tätare bebyggelse närmare vattnet, glesare högre upp.
		if _rng.randf() > 1.15 - h / 80.0:
			continue
		var w := _rng.randf_range(5.0, 10.0)
		var dpt := _rng.randf_range(5.0, 9.0)
		var hh := _rng.randf_range(3.5, 8.0)
		var yaw := _rng.randf_range(-0.35, 0.35) + (PI * 0.5 if _rng.randf() < 0.3 else 0.0)
		var xform_basis := Basis(Vector3.UP, yaw)
		var base := Vector3(x, h - 1.0, z)
		walls.set_instance_transform(placed, Transform3D(xform_basis.scaled_local(Vector3(w, hh + 1.0, dpt)), base + Vector3.UP * (hh + 1.0) * 0.5))
		walls.set_instance_color(placed, wall_cols[_rng.randi() % wall_cols.size()])
		var rh := _rng.randf_range(1.5, 3.0)
		roofs.set_instance_transform(placed, Transform3D(xform_basis.scaled_local(Vector3(w * 1.12, rh, dpt * 1.08)), base + Vector3.UP * (hh + 1.0 + rh * 0.5)))
		roofs.set_instance_color(placed, roof_cols[_rng.randi() % roof_cols.size()])
		placed += 1
	walls.visible_instance_count = placed
	roofs.visible_instance_count = placed
	_add_multimesh("HouseWalls", walls, 0.05)
	_add_multimesh("HouseRoofs", roofs, 0.08)


func _build_rocks() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 8
	sphere.rings = 5
	var rocks := _multimesh(sphere, rock_count)
	for i in rock_count:
		var z := _rng.randf_range(80.0, -900.0)
		var x := coast_x(z) - _rng.randf_range(3.0, 45.0)
		var s := _rng.randf_range(4.0, 14.0)
		var xform_basis := Basis(Vector3.UP, _rng.randf_range(0, TAU)).scaled_local(Vector3(s * 1.3, s * 0.8, s))
		rocks.set_instance_transform(i, Transform3D(xform_basis, Vector3(x, -s * 0.12, z)))
		rocks.set_instance_color(i, Color(0.60, 0.55, 0.50).lerp(Color(0.48, 0.45, 0.43), _rng.randf()))
	_add_multimesh("Rocks", rocks, 0.12)


func _multimesh(mesh: Mesh, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	return mm


func _add_multimesh(n: String, mm: MultiMesh, paint: float) -> void:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = n
	mmi.multimesh = mm
	mmi.material_override = _toon_vc(paint, 0.0)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _toon_vc(paint: float, _unused: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", Color(1, 1, 1))
	m.set_shader_parameter("use_vertex_color", true)
	m.set_shader_parameter("paint_strength", paint)
	return m
