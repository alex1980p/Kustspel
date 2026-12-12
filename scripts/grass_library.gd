extends RefCounted
## Stiliserade grästuvor och vildblommor för den vänstra slänten. Meshar och material
## byggs en gång och delas av alla vägbitar (MultiMeshInstance3D per vägbit).
## UV.y = höjd längs strået (0..1), UV.x = 1 på blomkronor. Vinden sköts i grass.gdshader.

const SHADER := preload("res://shaders/grass.gdshader")
const FLOWER_COLORS := [
	Color(1.0, 0.86, 0.30), Color(1.0, 0.92, 0.45),     # gula
	Color(0.99, 0.98, 0.94), Color(0.96, 0.95, 0.90),   # vita
	Color(1.0, 0.62, 0.22), Color(0.98, 0.52, 0.20),    # orange
]

static var tuft_mesh: ArrayMesh
static var flower_mesh: ArrayMesh
static var materials := {}   # "verge" / "cliff" -> ShaderMaterial


static func ensure() -> void:
	if tuft_mesh:
		return
	tuft_mesh = _build_tuft()
	flower_mesh = _build_flower()
	materials["verge"] = _material(Color(0.47, 0.66, 0.33), Color(0.62, 0.72, 0.38), 0.4, 0.3)
	materials["cliff"] = _material(Color(0.44, 0.60, 0.33), Color(0.66, 0.56, 0.44), 0.55, 0.07)
	materials["hill"] = _material(Color(0.45, 0.66, 0.35), Color(0.64, 0.73, 0.40), 0.35, 0.05)
	materials["hill"].set_shader_parameter("tip_color", Color(0.60, 0.80, 0.38))
	materials["hill"].set_shader_parameter("dry_tip", Color(0.78, 0.84, 0.46))


static func _material(ground: Color, patch: Color, amount: float, scale: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("ground_color", ground)
	m.set_shader_parameter("ground_patch", patch)
	m.set_shader_parameter("patch_amount", amount)
	m.set_shader_parameter("patch_scale", scale)
	m.set_shader_parameter("cast_shadow_amount", 0.45)   # mjuka skuggor i gräset
	m.set_shader_parameter("shadow_light", 0.5)
	m.set_shader_parameter("rim_strength", 0.2)
	return m


## Ett böjt, avsmalnande strå som tre trianglar (rot, mitt, spets).
static func _blade(st: SurfaceTool, root: Vector3, yaw: float, height: float, width: float, lean: float) -> void:
	var out := Vector3(cos(yaw), 0.0, sin(yaw))
	var side := Vector3(-out.z, 0.0, out.x) * width * 0.5
	var mid := root + Vector3.UP * height * 0.55 + out * lean * 0.35
	var tip := root + Vector3.UP * height + out * lean
	var pts := [root - side, root + side, mid - side * 0.65, mid + side * 0.65, tip]
	var hs := [0.0, 0.0, 0.55, 0.55, 1.0]
	for tri in [[0, 1, 2], [1, 3, 2], [2, 3, 4]]:
		for k in tri:
			st.set_uv(Vector2(0.0, hs[k]))
			st.set_normal(Vector3.UP)
			st.add_vertex(pts[k])


static func _build_tuft() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in 7:
		var yaw := i / 7.0 * TAU + rng.randf_range(-0.3, 0.3)
		var r := rng.randf_range(0.0, 0.07)
		var root := Vector3(cos(yaw) * r, 0.0, sin(yaw) * r)
		_blade(st, root, yaw, rng.randf_range(0.28, 0.5), rng.randf_range(0.05, 0.075), rng.randf_range(0.08, 0.2))
	return st.commit()


## Blomma: två strån, en stjälk och en platt femuddig krona (UV.x = 1 på kronan).
static func _build_flower() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_blade(st, Vector3.ZERO, 0.4, 0.26, 0.06, 0.1)
	_blade(st, Vector3.ZERO, 2.9, 0.22, 0.06, 0.12)
	_blade(st, Vector3.ZERO, 1.6, 0.46, 0.025, 0.04)   # stjälk
	var c := Vector3(0.04 * cos(1.6), 0.46, 0.04 * sin(1.6))
	var r := 0.1
	for k in 5:
		var a0 := k / 5.0 * TAU
		var a1 := a0 + TAU / 10.0
		var a2 := a0 + TAU / 5.0
		var p0 := c + Vector3(cos(a0), 0.15, sin(a0)) * r
		var p1 := c + Vector3(cos(a1), 0.05, sin(a1)) * r * 0.45
		var p2 := c + Vector3(cos(a2), 0.15, sin(a2)) * r
		for p in [c, p0, p1, c, p1, p2]:
			st.set_uv(Vector2(1.0, 1.0))
			st.set_normal(Vector3.UP)
			st.add_vertex(p)
	return st.commit()


## Skapar en MultiMeshInstance3D av transforms och färger.
static func make(mesh: Mesh, xforms: Array, colors: Array, mat: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 220.0
	return mmi


## Som make(), men från en färdig buffert (12 transform-flyttal + 4 färg-flyttal per instans),
## vilket är mycket snabbare än att sätta varje instans för sig. Lägg noden i trädet FÖRST och
## fyll den sedan med fill(): kopplas en MultiMesh med data in i en scen som renderas väntar
## motorn in grafikkortet (~1 bildruta), men att fylla en som redan sitter i trädet är billigt.
static func make_buffer(mesh: Mesh, mat: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 220.0
	return mmi


static func fill(mmi: MultiMeshInstance3D, buf: PackedFloat32Array, count: int) -> void:
	mmi.multimesh.instance_count = count
	mmi.multimesh.buffer = buf
