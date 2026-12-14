shader_type spatial;
// Alpvägens dalbotten: kartbilden (valley_map.jpg, målad rakt ovanifrån) upprepad med
// spegling, så att kanterna alltid möts (floden och vägarna fortsätter in i nästa ruta)
// i stället för att sluta i en skarv. Oskuggad; den vanliga dimman tonar den mot himlen.
render_mode unshaded, cull_disabled, shadows_disabled;

uniform sampler2D map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 tiles = vec2(5.0, 4.0);    // hur många kartrutor planet täcker
uniform float energy = 1.0;

void fragment() {
	vec2 t = UV * tiles;
	// Speglad upprepning: 0→1, 1→0, 0→1 … Gradienten tas från den obrutna koordinaten, så
	// mipmappen inte hoppar (och ritar en tunn linje) där spegelvändningen sker.
	vec2 m = 1.0 - abs(mod(t, 2.0) - 1.0);
	ALBEDO = textureGrad(map, m, dFdx(t), dFdy(t)).rgb * energy;
}
