shader_type spatial;
// Alpvägens sidoberg: en målad remsa (klippor, kullar) som ett obrutet band längs vägen.
// Bilden upprepas speglad (varannan gång spegelvänd), så kanterna alltid möts utan skarv och
// bandet aldrig tar slut eller byts ut. Oskuggad; den vanliga dimman ger avståndsdiset.
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float energy = 1.0;

void fragment() {
	// UV.x räknas i bildbredder längs vägen. Gradienten tas från den obrutna koordinaten, så
	// mipmappen inte hoppar där spegelvändningen sker.
	float m = 1.0 - abs(mod(UV.x, 2.0) - 1.0);
	vec4 c = textureGrad(tex, vec2(m, UV.y), dFdx(UV), dFdy(UV));
	ALBEDO = c.rgb * energy;
	ALPHA = c.a;
}
