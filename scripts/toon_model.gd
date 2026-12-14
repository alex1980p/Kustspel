extends Node3D
## Byter alla importerade (glb-)material under den här noden mot spelets toon-shader,
## med samma grundfärg (och bakad färgtextur om materialet har en). Matta, rena färger utan plastglans – som resten av världen.
##
## outfit väljer andra kläder på samma modell (samma animationer och skelett): omfärgade
## texturer (tools/make_alpine_outfit.py), plagg som döljs och "pösiga" plagg som blåses upp
## en aning längs normalen i shadern.

const TOON := preload("res://shaders/toon.gdshader")

@export var paint_strength := 0.04   ## Lite penseldrag i färgen (0 = helt platt).
@export var rim_strength := 0.18     ## Ljus kant mot himlen så figuren lyfter från bakgrunden.
## "" = standardkläderna (kustvägen). "alpine" = pösig grön vindjacka, ljusa shorts,
## mörkblått hår och luva, bruna kängor – och rullskridskor (character_animation.gd).
@export var outfit := ""
## Solbränd hudton för ansiktet (materialet Char_Skin). Armar, ben och nacke har samma ton
## inmålad i character_Tex_Body/Head.png (originalen ligger i blender/texture_backup).
const SKIN_TONE := Color(0.76, 0.53, 0.38)

const OUTFITS := {
	"alpine": {
		# Texturerna laddas först när outfiten används (kustvägen ska inte bära dem i minnet).
		"textures": {
			"CharTex_CharShirt": "res://models/outfit_alpine/character_Tex_Shirt.png",
			"CharTex_CharShirtDetail": "res://models/outfit_alpine/character_Tex_ShirtDetail.png",
			"CharTex_CharTee": "res://models/outfit_alpine/character_Tex_Tee.png",
			"CharTex_CharShorts": "res://models/outfit_alpine/character_Tex_Shorts.png",
			"CharTex_CharShortsDetail": "res://models/outfit_alpine/character_Tex_ShortsDetail.png",
			"CharTex_CharHair": "res://models/outfit_alpine/character_Tex_Hair.png",
			"CharTex_CharCap": "res://models/outfit_alpine/character_Tex_Cap.png",
			"CharTex_CharShoes": "res://models/outfit_alpine/character_Tex_Shoes.png",
		},
		"colors": {"Char_HairDark": Color(0.12, 0.14, 0.26)},   # ögonbrynen matchar håret
		# Vindjackan är pösig: tröjan och dess detaljer trycks ut lite (meter).
		"inflate": {"CharTex_CharShirt": 0.03, "CharTex_CharShirtDetail": 0.032, "CharTex_CharTee": 0.016},
		"hide": ["CharPack"],
	},
}

var _cache := {}


func _ready() -> void:
	var look: Dictionary = OUTFITS.get(outfit, {})
	for mi in find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.name in look.get("hide", []):
			m.visible = false
			continue
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for i in m.mesh.get_surface_count():
			var src := m.get_active_material(i)
			if src is BaseMaterial3D:
				m.set_surface_override_material(i, _toon_for(src, look))


func _toon_for(src: BaseMaterial3D, look := {}) -> ShaderMaterial:
	if _cache.has(src):
		return _cache[src]
	var t := ShaderMaterial.new()
	t.shader = TOON
	var col: Color = SKIN_TONE if src.resource_name == "Char_Skin" else src.albedo_color
	col = look.get("colors", {}).get(src.resource_name, col)
	t.set_shader_parameter("albedo", col)
	t.set_shader_parameter("patch_amount", 0.0)
	t.set_shader_parameter("paint_strength", paint_strength)
	t.set_shader_parameter("rim_strength", rim_strength)
	t.set_shader_parameter("inflate", float(look.get("inflate", {}).get(src.resource_name, 0.0)))
	var tex: Texture2D = src.albedo_texture
	if look.get("textures", {}).has(src.resource_name):
		tex = load(look["textures"][src.resource_name])
	if tex:
		# Bakade, målade texturer (karaktären): färgen ligger i bilden.
		t.set_shader_parameter("use_albedo_texture", true)
		t.set_shader_parameter("albedo_texture", tex)
		t.set_shader_parameter("uv_scale", 1.0)
		t.set_shader_parameter("offset_per_object", false)
		t.set_shader_parameter("paint_strength", paint_strength * 0.5)
	_cache[src] = t
	return t
