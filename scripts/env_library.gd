extends RefCounted
## Delat bibliotek för miljömodellerna från Blender (hus, blombuskar, elstolpe).
## Läser meshar ur glb-filerna en gång, byter materialen mot toon-shadern
## och delar dem mellan alla vägbitar.

const HOUSE_SCENES := [
	preload("res://models/houses/house_module_a.glb"),
	preload("res://models/houses/house_module_b.glb"),
	preload("res://models/houses/house_module_c.glb"),
	preload("res://models/houses/house_module_d.glb"),
	preload("res://models/houses/house_module_e.glb"),
]
const BUSH_SCENE := preload("res://models/props/flower_bushes.glb")
const POLE_SCENE := preload("res://models/props/power_pole.glb")
const POTS_SCENE := preload("res://models/props/flower_pots.glb")
## Roughness-kartor (bakade i Blender) och hur mycket solblänk varje materialgrupp får.
const SURFACE := {
	"Env_Wall": [preload("res://textures/plaster_roughness.png"), 0.06],
	"Env_Tile": [preload("res://textures/roof_tiles_roughness.png"), 0.35],
	"Env_Metal": [preload("res://textures/roof_metal_roughness.png"), 0.55],
}
const TOON := preload("res://shaders/toon.gdshader")

## Ledningsfästen på stolpens isolatorer (stolpens lokala koordinater, tvärslån längs X).
const POLE_ATTACH := [Vector3(-0.8, 8.32, 0.0), Vector3(0.8, 8.32, 0.0), Vector3(0.0, 8.62, 0.0)]

## Husenheter: {name, mesh, mats, width, kind}. Fasad mot +X, bredd längs Z, marken på y = 0.
## kind: "town" (färgglada radhus A–C), "wood" (höga trähus D), "shack" (låga plåtskjul E).
static var houses: Array = []
static var by_kind := {}
## Blombuskar: {name, mesh, mats}.
static var bushes: Array = []
## Elstolpen: {name, mesh, mats}.
static var pole: Dictionary = {}
## Blomkrukor att ställa vid husväggarna: {name, mesh, mats}.
static var pots: Array = []

static var _mat_cache := {}


static func ensure() -> void:
	if not houses.is_empty():
		return
	for scene in HOUSE_SCENES:
		for e in _collect(scene):
			# Taköverhänget sticker ut ~0,1 m på var sida om själva huskroppen.
			e["width"] = e["mesh"].get_aabb().size.z - 0.22
			e["depth"] = e["mesh"].get_aabb().size.x
			var n: String = e["name"]
			e["kind"] = "wood" if n.begins_with("HouseD") else ("shack" if n.begins_with("HouseE") else "town")
			houses.append(e)
			if not by_kind.has(e["kind"]):
				by_kind[e["kind"]] = []
			by_kind[e["kind"]].append(e)
	bushes = _collect(BUSH_SCENE)
	pole = _collect(POLE_SCENE)[0]
	pots = _collect(POTS_SCENE)


## Slumpa en husenhet efter vikter per typ, t.ex. {"shack": 0.4, "wood": 0.3, "town": 0.3}.
static func pick_house(rng: RandomNumberGenerator, weights: Dictionary) -> Dictionary:
	var total := 0.0
	for k in weights:
		total += weights[k]
	var r := rng.randf() * total
	for k in weights:
		r -= weights[k]
		if r <= 0.0:
			var list: Array = by_kind[k]
			return list[rng.randi() % list.size()]
	return houses[rng.randi() % houses.size()]


static func make(entry: Dictionary, shadows := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = entry["mesh"]
	var mats: Array = entry["mats"]
	for i in mats.size():
		mi.set_surface_override_material(i, mats[i])
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Detaljer (luckor, markiser, blomlådor) ligger som barn till huset i glb-filen.
	for ex in entry.get("extras", []):
		var c := make(ex, shadows)
		c.transform = ex["xform"]
		mi.add_child(c)
	return mi


## En kopia av meshen med toon-materialen inbakade, för MultiMesh (som inte kan byta material per yta).
static func batch_mesh(entry: Dictionary) -> Mesh:
	if entry.has("batch_mesh"):
		return entry["batch_mesh"]
	var src: Mesh = entry["mesh"]
	var m := ArrayMesh.new()
	for i in src.get_surface_count():
		m.add_surface_from_arrays(src.surface_get_primitive_type(i), src.surface_get_arrays(i))
		m.surface_set_material(i, entry["mats"][i])
	entry["batch_mesh"] = m
	return m


static func _collect(scene: PackedScene) -> Array:
	var inst := scene.instantiate()
	var out := []
	for node in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.get_parent() is MeshInstance3D:
			continue   # detalj under ett hus – följer med huset nedan
		var e := _entry(mi)
		var extras := []
		for child in mi.get_children():
			if child is MeshInstance3D:
				var ex := _entry(child)
				ex["xform"] = (child as MeshInstance3D).transform
				extras.append(ex)
		e["extras"] = extras
		out.append(e)
	inst.free()
	out.sort_custom(func(a, b): return a["name"] < b["name"])
	return out


static func _entry(mi: MeshInstance3D) -> Dictionary:
	var mesh: Mesh = mi.mesh
	var mats := []
	for i in mesh.get_surface_count():
		mats.append(_toon_for(mesh.surface_get_material(i)))
	return {"name": String(mi.name), "mesh": mesh, "mats": mats}


static func _toon_for(src: Material) -> Material:
	if not (src is BaseMaterial3D):
		return src
	var key := String(src.resource_name)
	if _mat_cache.has(key):
		return _mat_cache[key]
	var col: Color = (src as BaseMaterial3D).albedo_color
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", col)
	var is_wall := key.begins_with("Env_Wall") or key.begins_with("Env_Plank") or key.begins_with("Env_Panel") or key.begins_with("Env_Metal") or key == "Env_Stone"
	var is_leaf := key.begins_with("Env_Leaf")
	# Väggar och blad får lite målad fläckighet, detaljer hålls rena.
	m.set_shader_parameter("patch_color", col.darkened(0.08) if is_wall else (col.lightened(0.12) if is_leaf else col))
	m.set_shader_parameter("patch_amount", 0.45 if is_wall else (0.5 if is_leaf else 0.0))
	m.set_shader_parameter("patch_scale", 0.35 if is_wall else 1.2)
	m.set_shader_parameter("paint_strength", 0.07 if (is_wall or is_leaf) else 0.03)
	m.set_shader_parameter("rim_strength", 0.22)   # solen glöder runt huskanterna (fångas av bloom)
	# Bakade, målade texturer från Blender (puts, tegel, plåt).
	var bm := src as BaseMaterial3D
	if bm.albedo_texture:
		m.set_shader_parameter("use_albedo_texture", true)
		m.set_shader_parameter("albedo_texture", bm.albedo_texture)
		# Texturen bär nu fläckigheten – dra ner det procedurella bruset.
		m.set_shader_parameter("patch_amount", 0.3 if is_wall else 0.0)
		m.set_shader_parameter("patch_scale", 0.18)
		m.set_shader_parameter("paint_strength", 0.03)
	if bm.normal_enabled and bm.normal_texture:
		m.set_shader_parameter("use_normal_texture", true)
		m.set_shader_parameter("normal_texture", bm.normal_texture)
		m.set_shader_parameter("normal_depth", bm.normal_scale)
	if key.begins_with("Env_Wall"):
		m.set_shader_parameter("ground_shade", 0.4)
	for prefix in SURFACE:
		if key.begins_with(prefix) and bm.albedo_texture:
			m.set_shader_parameter("use_roughness_texture", true)
			m.set_shader_parameter("roughness_texture", SURFACE[prefix][0])
			m.set_shader_parameter("toon_specular", SURFACE[prefix][1])
	if key == "Env_Glass":
		m.set_shader_parameter("roughness", 0.15)
		m.set_shader_parameter("toon_specular", 0.5)
	_mat_cache[key] = m
	return m
