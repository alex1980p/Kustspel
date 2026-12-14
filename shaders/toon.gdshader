shader_type spatial;
// Målerisk toon-shader för gräs, klippor, hus, träd, spelare m.m.
// albedo + valfri "patch"-färg som blandas in med mjukt brus, som akvarellfläckar.

render_mode cull_disabled;

#include "res://shaders/toon_common.gdshaderinc"

uniform vec3 albedo : source_color = vec3(0.8);
uniform vec3 patch_color : source_color = vec3(0.8);
uniform float patch_amount : hint_range(0.0, 1.0) = 0.0;  // 0 = ingen fläckvariation
uniform float patch_scale = 0.08;                         // fläckarnas storlek i världen
uniform float paint_strength : hint_range(0.0, 0.3) = 0.06; // fint penseldragsbrus
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform bool use_vertex_color = false;  // hörnfärger / MultiMesh-färger (kustbyn) multipliceras in
// Målade texturer bakade i Blender (puts, tegel, plåt): multipliceras med albedo.
uniform float inflate = 0.0;            // trycker ut ytan längs normalen (meter)
uniform bool use_albedo_texture = false;
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float texture_strength : hint_range(0.0, 1.5) = 1.0;
uniform float texture_gain = 1.0;        // lyfter ljusheten igen när texturen är mörkare än 1
uniform bool use_normal_texture = false;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_depth = 1.0;
uniform bool use_roughness_texture = false;
uniform sampler2D roughness_texture : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float roughness = 1.0;
uniform float uv_scale = 1.0;            // UV-enheter per textur-upprepning
uniform bool offset_per_object = true;   // slumpa texturens läge per objekt (hus), inte för vägbitar
// Mörkare, varmare ton nertill på väggarna (smuts och studsljus vid grunden), i modellens höjd.
uniform float ground_shade : hint_range(0.0, 0.6) = 0.0;
uniform float ground_height = 1.8;

varying vec3 world_pos;
varying float model_y;
varying vec2 tex_offset;

void vertex() {
	VERTEX += NORMAL * inflate;   // "pösiga" plagg (alpbanans vindjacka); 0 för allt annat
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	model_y = VERTEX.y;
	// Varje hus får sin egen förskjutning av texturen, så grannar inte ser likadana ut.
	vec3 o = MODEL_MATRIX[3].xyz;
	tex_offset = offset_per_object ? fract(vec2(o.x * 0.137 + o.z * 0.071, o.z * 0.113 - o.x * 0.059)) : vec2(0.0);
}

void fragment() {
	geo_normal = NORMAL;
	vec2 tuv = UV * uv_scale + tex_offset;
	vec2 p = world_pos.xz + vec2(world_pos.y * 0.7);
	vec3 col = albedo;
	if (use_vertex_color) {
		col *= pow(COLOR.rgb, vec3(2.2));  // hörnfärger anges i sRGB
	}
	if (use_albedo_texture) {
		vec3 tex = texture(albedo_texture, tuv).rgb;
		col *= mix(vec3(1.0), tex * texture_gain, texture_strength);
	}
	if (use_normal_texture) {
		NORMAL_MAP = texture(normal_texture, tuv).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
	if (ground_shade > 0.0) {
		float g = 1.0 - smoothstep(0.0, ground_height, model_y);
		col *= mix(vec3(1.0), vec3(0.72, 0.62, 0.58), g * g * ground_shade / 0.6);
	}
	if (patch_amount > 0.0) {
		float patches = smoothstep(0.35, 0.7, toon_fbm(p * patch_scale));
		col = mix(col, patch_color, patches * patch_amount);
	}
	// Riktat brus (avlånga "drag") så ytan känns penselmålad.
	float strokes = toon_noise(vec2(p.x * 1.6, p.y * 0.45)) - 0.5;
	col *= 1.0 + strokes * paint_strength * 2.0;

	ALBEDO = col;
	ROUGHNESS = use_roughness_texture ? texture(roughness_texture, tuv).r : roughness;
	SPECULAR = 0.0;
	EMISSION = emission_color * emission_energy;
}
