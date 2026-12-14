extends Node3D
## Checkpoint-portarna längs vägen (COURSE.CHECKPOINTS): två stolpar, en banderoll med
## "CHECKPOINT n" och en rutig linje över asfalten. Varje port är en sammanslagen mesh med
## hörnfärger (ett draw call) + en Label3D, och syns bara när spelaren är i närheten.
## Själva logiken (tid, poäng, fortsätt härifrån efter en vurpa) ligger i game.gd, som anropar
## mark(i, in_time) när spelaren passerar: banderollen blir grön (i tid) eller grå (för sent).

const RC := preload("res://scripts/road_chunk.gd")
const COURSE := preload("res://scripts/course.gd")
const COWS := preload("res://scripts/cows.gd")
const TOON := preload("res://shaders/toon.gdshader")

const POLE_LAT := RC.ROAD_HALF + 0.9
const BANNER_Y := 3.9
const ORANGE := Color(1.0, 0.58, 0.28)
const CREAM := Color(1.0, 0.96, 0.88)
const GREEN := Color(0.45, 0.78, 0.32)
const GREY := Color(0.62, 0.62, 0.64)

var _road: Node
var _player: Node
var _gates: Array = []          # {s, node, label, banner (MeshInstance3D)}
var _mat: ShaderMaterial


func setup(road: Node, player: Node) -> void:
	_road = road
	_player = player


func _ready() -> void:
	add_to_group("origin_shift")
	_mat = ShaderMaterial.new()
	_mat.shader = TOON
	_mat.set_shader_parameter("albedo", Color.WHITE)
	_mat.set_shader_parameter("use_vertex_color", true)
	_mat.set_shader_parameter("patch_amount", 0.0)
	_mat.set_shader_parameter("paint_strength", 0.04)
	_mat.set_shader_parameter("rim_strength", 0.2)
	var list: Array[float] = COURSE.CHECKPOINTS
	for i in list.size():
		_gates.append(_build_gate(i, list[i]))


func _build_gate(i: int, s: float) -> Dictionary:
	var root := Node3D.new()
	root.name = "Checkpoint%d" % (i + 1)
	add_child(root)
	_place(root, s)
	var pole := CylinderMesh.new()
	pole.top_radius = 0.07
	pole.bottom_radius = 0.09
	pole.height = BANNER_Y + 5.0           # sticker ner i marken (stupet/dalen nedanför kanten)
	pole.radial_segments = 8
	pole.rings = 1
	var ball := SphereMesh.new()
	ball.radius = 0.14
	ball.height = 0.28
	ball.radial_segments = 8
	ball.rings = 4
	var flag := PrismMesh.new()
	flag.size = Vector3(0.7, 0.5, 0.03)
	var square := BoxMesh.new()
	square.size = Vector3(0.5, 0.02, 0.5)
	var parts := []
	for side in [-1.0, 1.0]:
		var x: float = side * POLE_LAT
		parts.append([pole, Transform3D(Basis(), Vector3(x, BANNER_Y + 0.6 - pole.height * 0.5, 0)), CREAM])
		parts.append([ball, Transform3D(Basis(), Vector3(x, BANNER_Y + 0.75, 0)), ORANGE])
		# En liten vimpel på stolpens topp, pekar utåt.
		var fb := Basis(Vector3.BACK, -side * PI * 0.5)
		parts.append([flag, Transform3D(fb, Vector3(x + side * 0.3, BANNER_Y + 0.45, 0)), ORANGE])
	# Rutig linje över vägen (två rader).
	var n := int(RC.ROAD_HALF * 2.0 / 0.5)
	for row in 2:
		for k in n:
			var col := CREAM if (k + row) % 2 == 0 else Color(0.18, 0.2, 0.26)
			parts.append([square, Transform3D(Basis(), Vector3(-RC.ROAD_HALF + 0.25 + k * 0.5, 0.03, (row - 0.5) * 0.5)), col])
	var mi := MeshInstance3D.new()
	mi.mesh = COWS._merge(parts)
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	# Banderollen: egen mesh så att färgen kan bytas när man passerat.
	var cloth := BoxMesh.new()
	cloth.size = Vector3(POLE_LAT * 2.0, 0.85, 0.06)
	var edge := BoxMesh.new()
	edge.size = Vector3(POLE_LAT * 2.0, 0.1, 0.08)
	var bparts := [
		[cloth, Transform3D(Basis(), Vector3(0, BANNER_Y, 0)), Color.WHITE],
		[edge, Transform3D(Basis(), Vector3(0, BANNER_Y + 0.45, 0)), CREAM.darkened(0.1)],
		[edge, Transform3D(Basis(), Vector3(0, BANNER_Y - 0.45, 0)), CREAM.darkened(0.1)],
	]
	var banner := MeshInstance3D.new()
	banner.mesh = COWS._merge(bparts)
	var bm := _mat.duplicate() as ShaderMaterial
	bm.set_shader_parameter("albedo", ORANGE)
	banner.material_override = bm
	banner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(banner)
	var label := Label3D.new()
	label.text = "CHECKPOINT %d" % (i + 1)
	label.font_size = 96
	label.outline_size = 18
	label.modulate = CREAM
	label.outline_modulate = Color(0.45, 0.22, 0.08, 0.85)
	label.pixel_size = 0.006
	label.position = Vector3(0, BANNER_Y, 0.05)      # på banderollens framsida (mot åkaren)
	label.double_sided = false
	label.shaded = false
	root.add_child(label)
	root.visible = false
	return {"s": s, "node": root, "label": label, "banner": banner, "pop": 0.0}


## Ställ porten på vägen vid s, tvärs över vägen.
func _place(n: Node3D, s: float) -> void:
	var p: Vector3 = _road.world_point(s, 0.0, 0.0)
	var right: Vector3 = (_road.world_point(s, 1.0, 0.0) - p).normalized()
	var back := right.cross(Vector3.UP).normalized()
	n.global_transform = Transform3D(Basis(right, Vector3.UP, back), p)


func shift_origin(shift: Vector3) -> void:
	for g in _gates:
		(g["node"] as Node3D).global_position -= shift
		(g["node"] as Node3D).reset_physics_interpolation()


func _process(delta: float) -> void:
	if _road == null:
		return
	var ps: float = _road.player_s()
	for g in _gates:
		var s: float = g["s"]
		(g["node"] as Node3D).visible = s > ps - 40.0 and s < ps + 420.0
		if g["pop"] > 0.0:
			g["pop"] = maxf(g["pop"] - delta * 1.6, 0.0)
			var k: float = g["pop"]
			(g["label"] as Node3D).scale = Vector3.ONE * (1.0 + 0.35 * sin(k * PI) * k)


## Spelaren passerade checkpoint i: grön banderoll i tid, grå för sent.
func mark(i: int, in_time: bool) -> void:
	if i < 0 or i >= _gates.size():
		return
	var g: Dictionary = _gates[i]
	((g["banner"] as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("albedo", GREEN if in_time else GREY)
	g["pop"] = 1.0


## Redan passerade (start från en checkpoint): visa dem som klarade.
func mark_done(upto: int) -> void:
	for i in mini(upto + 1, _gates.size()):
		((_gates[i]["banner"] as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("albedo", GREEN)
