shader_type spatial;
// Alpvägens bergsring: bergspanoramat på insidan av en cylinder runt kameran, upprepat
// speglat hela varvet runt. Hur långt kameran än vrider sig finns det berg vid horisonten.
// Som de andra horisontbilderna: oskuggad, utan dimma, i stället tonad mot diset nertill.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 haze_color : source_color = vec3(0.72, 0.83, 0.94);
uniform float haze : hint_range(0.0, 1.0) = 0.12;
uniform float haze_bottom : hint_range(0.0, 1.0) = 0.35;
uniform float haze_height : hint_range(0.01, 1.0) = 0.45;
uniform float energy = 1.0;

void fragment() {
	float m = 1.0 - abs(mod(UV.x, 2.0) - 1.0);
	vec4 c = textureGrad(tex, vec2(m, UV.y), dFdx(UV), dFdy(UV));
	float low = 1.0 - smoothstep(0.0, haze_height, 1.0 - UV.y);
	ALBEDO = mix(c.rgb, haze_color, clamp(haze + haze_bottom * low, 0.0, 1.0)) * energy;
	ALPHA = c.a;
}
