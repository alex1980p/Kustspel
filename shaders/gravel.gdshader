shader_type spatial;
// Gruskant på alpvägen: små stenar i varma grå/beige toner som tunnas ut mot kanten.
// Hörnfärgen styr: COLOR.a = grus (1 i mitten, 0 vid kanten). Billig: inga texturer.
render_mode blend_mix, depth_draw_never, cull_disabled;

uniform vec3 base_color : source_color = vec3(0.56, 0.50, 0.43);
uniform vec3 stone_light : source_color = vec3(0.82, 0.77, 0.69);
uniform vec3 stone_dark : source_color = vec3(0.38, 0.33, 0.29);
uniform float stone_size = 0.07;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p = wpos.xz / stone_size;
	vec2 id = floor(p);
	vec2 f = fract(p);
	float h = hash(id);
	vec2 c = vec2(hash(id + 3.1), hash(id + 7.7)) * 0.5 + 0.25;
	float d = length(f - c) / (0.28 + 0.22 * h);
	float stone = 1.0 - smoothstep(0.75, 1.0, d);
	vec3 sc = mix(stone_dark, stone_light, hash(id + 1.3));
	vec3 col = mix(base_color, sc, stone * 0.85);
	// Mjuk skugga i underkanten av varje sten (ljuset uppifrån-bakifrån).
	col *= 1.0 - 0.25 * smoothstep(0.5, 1.0, d) * step(c.y, f.y) * stone;
	float edge = COLOR.a;
	float n = hash(floor(wpos.xz / (stone_size * 2.5)));
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
	ALPHA = smoothstep(0.0, 0.55, edge - (1.0 - stone) * 0.25 * (1.0 - edge) - n * 0.12);
}
