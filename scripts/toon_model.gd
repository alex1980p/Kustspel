extends Node3D
## Byter alla importerade (glb-)material under den här noden mot spelets toon-shader,
## med samma grundfärg (och bakad färgtextur om materialet har en). Matta, rena färger utan plastglans – som resten av världen.

const TOON := preload("res://shaders/toon.gdshader")

@export var paint_strength := 0.04   ## Lite penseldrag i färgen (0 = helt platt).
@export var rim_strength := 0.18     ## Ljus kant mot himlen så figuren lyfter från bakgrunden.
## Solbränd hudton för ansiktet (materialet Char_Skin). Armar, ben och nacke har samma ton
## inmålad i character_Tex_Body/Head.png (originalen ligger i blender/texture_backup).
const SKIN_TONE := Color(0.76, 0.53, 0.38)

var _cache := {}


func _ready() -> void:
	for mi in find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for i in m.mesh.get_surface_count():
			var src := m.get_active_material(i)
			if src is BaseMaterial3D:
				m.set_surface_override_material(i, _toon_for(src))


func _toon_for(src: BaseMaterial3D) -> ShaderMaterial:
	if _cache.has(src):
		return _cache[src]
	var t := ShaderMaterial.new()
	t.shader = TOON
	t.set_shader_parameter("albedo", SKIN_TONE if src.resource_name == "Char_Skin" else src.albedo_color)
	t.set_shader_parameter("patch_amount", 0.0)
	t.set_shader_parameter("paint_strength", paint_strength)
	t.set_shader_parameter("rim_strength", rim_strength)
	if src.albedo_texture:
		# Bakade, målade texturer (karaktären): färgen ligger i bilden.
		t.set_shader_parameter("use_albedo_texture", true)
		t.set_shader_parameter("albedo_texture", src.albedo_texture)
		t.set_shader_parameter("uv_scale", 1.0)
		t.set_shader_parameter("offset_per_object", false)
		t.set_shader_parameter("paint_strength", paint_strength * 0.5)
	_cache[src] = t
	return t
