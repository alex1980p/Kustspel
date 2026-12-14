shader_type spatial;
// Varm, solblekt betongväg i målerisk stil, toon-belyst.
// UV.x = avstånd från vägens mitt (m), UV.y = sträcka längs vägen (m).

render_mode cull_disabled;

#include "res://shaders/toon_common.gdshaderinc"

uniform vec3 road_color : source_color = vec3(0.86, 0.79, 0.64);
uniform vec3 road_patch : source_color = vec3(0.78, 0.70, 0.58);
uniform vec3 line_color : source_color = vec3(0.98, 0.95, 0.86);
uniform float half_width = 2.5;
uniform float center_line : hint_range(0.0, 1.0) = 0.0;  // ingen mittlinje på en smal byväg
uniform float dash_length = 6.0;
uniform float edge_shade = 0.12;                           // lite mörkare/slitet längs kanterna
// Alpvägen: gul mittlinje och heldragna vita kantlinjer (av som standard: kustvägen har inga).
uniform vec3 center_color : source_color = vec3(0.98, 0.95, 0.86);
uniform float edge_lines : hint_range(0.0, 1.0) = 0.0;
uniform float edge_line_inset = 0.22;                      // kantlinjens avstånd från vägkanten (m)
uniform float edge_line_width = 0.13;
// Målad vägtextur bakad i Blender: 5 m bred (hela vägen) x 10 m lång, sömlös längs vägen.
uniform sampler2D road_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float texture_length = 10.0;
uniform float normal_depth = 1.0;
uniform sampler2D road_roughness : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float lat = UV.x;
	float s = UV.y;
	float ax = abs(lat);

	vec2 p = vec2(lat, s);
	geo_normal = NORMAL;
	vec2 tuv = vec2(lat / (2.0 * half_width) + 0.5, s / texture_length);
	vec3 tex = texture(road_albedo, tuv).rgb;
	vec3 col = mix(road_color, road_patch, smoothstep(0.35, 0.8, toon_fbm(p * vec2(0.5, 0.12))) * 0.5);
	col *= tex;
	NORMAL_MAP = texture(road_normal, tuv).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
	// Penseldrag längs vägen + plattfogar var 4:e meter.
	col *= 1.0 + (toon_noise(vec2(lat * 3.0, s * 0.7)) - 0.5) * 0.08;
	float joint = smoothstep(0.03, 0.0, abs(fract(s / 4.0) - 0.5) - 0.47) * 0.0;
	col *= 1.0 - joint;
	col *= 1.0 - edge_shade * smoothstep(half_width - 0.6, half_width, ax);

	float wobble = (toon_noise(vec2(s * 0.8, 3.0)) - 0.5) * 0.03;
	float center = smoothstep(0.1, 0.07, ax + wobble) * step(fract(s / dash_length), 0.5) * center_line;
	col = mix(col, center_color, center * 0.92);
	float edge_c = half_width - edge_line_inset - edge_line_width * 0.5;
	float edge = smoothstep(edge_line_width * 0.5 + 0.02, edge_line_width * 0.5 - 0.01, abs(ax - edge_c) + wobble * 0.5);
	// Lite sliten färg: målningen bleknar fläckvis, som på en gammal bergsväg.
	edge *= edge_lines * (0.75 + 0.25 * toon_noise(vec2(s * 0.35, lat)));
	col = mix(col, line_color, edge * 0.9);

	ALBEDO = col;
	ROUGHNESS = texture(road_roughness, tuv).r;
	SPECULAR = 0.0;
}
