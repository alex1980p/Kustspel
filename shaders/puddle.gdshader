shader_type spatial;
// Vattenpöl: blank, spegelglatt vatten med små krusningar och en mörk, blöt kant runt om.
// Hörnfärgen styr: COLOR.a = vatten (1 i mitten, 0 vid kanten), COLOR.r = blöt asfalt runt pölen.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform vec3 water_color : source_color = vec3(0.10, 0.16, 0.23);
uniform vec3 sky_tint : source_color = vec3(0.66, 0.80, 0.93);
uniform vec3 wet_color : source_color = vec3(0.30, 0.22, 0.15);
uniform float wet_alpha = 0.32;
uniform float ripple = 0.03;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float water = smoothstep(0.0, 0.6, COLOR.a);
	float wet = COLOR.r;
	vec2 p = wpos.xz;
	float t = TIME;
	vec2 g = vec2(sin(p.x * 7.0 + t * 1.7) + sin((p.x + p.y) * 5.3 - t * 1.3),
				  cos(p.y * 6.1 - t * 1.5) + sin((p.x - p.y) * 4.7 + t * 1.1));
	vec3 n_world = normalize(vec3(g.x * ripple, 1.0, g.y * ripple));
	vec3 n_view = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, n_view, water));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(wet_color, water_color, water);
	ROUGHNESS = mix(0.55, 0.02, water);
	METALLIC = 0.0;
	SPECULAR = mix(0.3, 1.0, water);
	// Himlen speglas i ytan – mer ju flackare man ser den.
	EMISSION = sky_tint * (0.22 + 0.75 * fres) * water;
	ALPHA = max(water * 0.94, wet * wet_alpha);
}
