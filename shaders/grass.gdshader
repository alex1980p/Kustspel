shader_type spatial;
// Stiliserade grästuvor och vildblommor (MultiMesh) som vajar i brisen.
// UV.y = höjd längs strået (0 vid roten, 1 i toppen). UV.x = 1 på blomkronor, annars 0.
// Roten får exakt markens målade färg (samma fläckbrus som toon-marken), så gräset
// smälter ihop med slänten; toppen blir ljusare och varmare. Mjuk belysning utan hårda skuggor.

render_mode cull_disabled;

#include "res://shaders/toon_common.gdshaderinc"

uniform vec3 ground_color : source_color = vec3(0.47, 0.66, 0.33);
uniform vec3 ground_patch : source_color = vec3(0.62, 0.72, 0.38);
uniform float patch_amount = 0.4;
uniform float patch_scale = 0.3;
uniform vec3 tip_color : source_color = vec3(0.74, 0.84, 0.44);
uniform vec3 dry_tip : source_color = vec3(0.90, 0.84, 0.52);   // några solblekta toppar
uniform float wind_strength = 0.16;
uniform float wind_speed = 1.4;
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float gust_scale = 0.045;

varying vec3 world_pos;
varying float h;
varying vec3 tint;
varying float tip_tint;
varying float petal;

void vertex() {
	h = UV.y;
	petal = UV.x;
	tint = COLOR.rgb;   // per-instans: färgvariation (tuvor, alfa 1) eller blomfärg (blommor, alfa 0)
	tip_tint = COLOR.a;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 root = MODEL_MATRIX[3].xyz;
	// Mjuka vindbyar som drar över slänten + lite fladder per tuva.
	float gust = sin(dot(root.xz, wind_dir) * gust_scale * 6.2831 - TIME * wind_speed * 0.55);
	gust = 0.55 + 0.45 * gust;
	float flutter = sin(TIME * wind_speed * 2.3 + root.x * 1.7 + root.z * 1.3);
	float bend = (gust * 0.85 + flutter * 0.25) * wind_strength * h * h;
	vec3 disp = vec3(wind_dir.x, 0.0, wind_dir.y) * bend;
	disp.y = -bend * bend * 1.2;   // böjda strån blir lite kortare
	// Pyttesmå kopior (shader-uppvärmningen) svajar inte: vinden räknas i meter och skulle
	// annars rita långa streck över bilden. Vanligt gräs (skala långt över 0.05) påverkas inte.
	disp *= clamp(length(MODEL_MATRIX[1].xyz) * 20.0, 0.0, 1.0);
	VERTEX += (inverse(MODEL_MATRIX) * vec4(disp, 0.0)).xyz;
	world_pos = wp + disp;
	// Normalen pekar uppåt så att gräset belyses som marken (inga ljusa/mörka strån).
	NORMAL = (inverse(MODEL_MATRIX) * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
}

void fragment() {
	geo_normal = NORMAL;
	vec2 p = world_pos.xz + vec2(world_pos.y * 0.7);
	vec3 base = ground_color;
	float patches = smoothstep(0.35, 0.7, toon_fbm(p * patch_scale));
	base = mix(base, ground_patch, patches * patch_amount);
	vec3 tip = mix(tip_color, dry_tip, smoothstep(0.55, 0.9, toon_noise(p * 0.7))) * mix(vec3(1.0), tint, tip_tint);
	vec3 col = mix(base, tip, smoothstep(0.05, 1.0, h));
	// Blomkronor: instansens färg, lite ljusare i mitten.
	col = mix(col, tint, petal);
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	// Mörkare ner mot roten = mjuk kontaktskugga in i tuvan.
	AO = mix(0.75, 1.0, h);
	AO_LIGHT_AFFECT = 0.4;
}
