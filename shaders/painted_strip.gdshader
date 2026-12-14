shader_type spatial;
// Alpvägens sidoberg: en målad remsa (klippor, kullar) som ett obrutet band längs vägen.
// Bilden upprepas speglad (varannan gång spegelvänd), så kanterna alltid möts utan skarv och
// bandet aldrig tar slut eller byts ut. Oskuggad; den vanliga dimman ger avståndsdiset.
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float energy = 1.0;
// Bandets slut framför spelaren (vägläge s, uppdateras varje bildruta): sista `taper` metrarna
// sjunker bandet mjukt ner under dalbotten, så berget sluttar ner i dalen i stället för att
// sluta tvärt. UV2 = (vägläge s, hur djupt det kan sjunka).
uniform float end_s = 1.0e9;
uniform float taper = 600.0;

void vertex() {
	float k = smoothstep(end_s - taper, end_s, UV2.x);
	VERTEX.y -= UV2.y * k;
}

void fragment() {
	// UV.x räknas i bildbredder längs vägen. Gradienten tas från den obrutna koordinaten, så
	// mipmappen inte hoppar där spegelvändningen sker.
	float m = 1.0 - abs(mod(UV.x, 2.0) - 1.0);
	vec4 c = textureGrad(tex, vec2(m, UV.y), dFdx(UV), dFdy(UV));
	ALBEDO = c.rgb * energy;
	// Där bandet ses från kanten (det går rakt bort från kameran i en kurva) blir bilden en
	// tunn, utdragen strimma: tona bort den. Normalen tas från ytans egen lutning.
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	float facing = abs(dot(n, normalize(-VERTEX)));
	ALPHA = c.a * smoothstep(0.12, 0.32, facing);
}
