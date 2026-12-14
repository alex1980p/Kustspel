shader_type spatial;
// Målade kulisser långt bort (berg med kustby, moln): en platt bild som alltid vänder sig
// mot kameran runt Y-axeln (Y-billboard), oskuggad och med mjuk alfakant. Den vanliga
// dimman är avstängd – i stället tonas bilden själv mot horisontens dis, mest nertill, så
// att bergens fot smälter ihop med havet och himlen. Billig på mobil: en textur, ingen ljussättning.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 haze_color : source_color = vec3(0.74, 0.84, 0.93);
uniform float haze : hint_range(0.0, 1.0) = 0.18;          // dis över hela bilden (avstånd)
uniform float haze_bottom : hint_range(0.0, 1.0) = 0.45;   // extra dis nertill
uniform float haze_height : hint_range(0.01, 1.0) = 0.35;  // hur högt upp det extra diset når
uniform float bottom_fade : hint_range(0.0, 0.5) = 0.0;    // alfa tonas ut i nedersta delen
uniform float energy = 1.0;                                 // ljushet (kompenserar exponeringen)
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
// Målningen är beskuren i vänster kant: den tonas bort längs en sluttning ner mot havet
// (ju högre upp, desto längre från kanten börjar toningen) och går över i dis.
uniform float side_fade = 0.0;
uniform float side_slope = 0.0;
uniform float side_haze = 0.0;
// Spegelvänd bilden (samma berg en gång till i en bergskedja utan att det syns).
uniform bool flip_h = false;

void vertex() {
	// Y-billboard: behåll objektets uppåtriktning och skala, vänd framsidan mot kameran.
	vec3 up = MODEL_MATRIX[1].xyz;
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz;
	vec3 right = normalize(cross(normalize(up), to_cam)) * length(MODEL_MATRIX[0].xyz);
	vec3 fwd = normalize(cross(right, up)) * length(MODEL_MATRIX[2].xyz);
	mat4 bb = mat4(vec4(right, 0.0), vec4(up, 0.0), vec4(fwd, 0.0), MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 uv = flip_h ? vec2(1.0 - UV.x, UV.y) : UV;
	vec4 c = texture(tex, uv);
	float low = 1.0 - smoothstep(0.0, haze_height, 1.0 - UV.y);   // 1 vid foten, 0 högre upp
	float edge = UV.x;    // bara vänster kant: den högra är formad i själva bilden
	float h = clamp(haze + haze_bottom * low + side_haze * (1.0 - smoothstep(0.0, 0.25, edge)), 0.0, 1.0);
	ALBEDO = mix(c.rgb, haze_color, h) * energy;
	float a = c.a * opacity;
	if (bottom_fade > 0.0) {
		a *= smoothstep(0.0, bottom_fade, 1.0 - UV.y);
	}
	if (side_fade > 0.0) {
		a *= smoothstep(0.0, side_fade, edge - side_slope * (1.0 - UV.y));
	}
	ALPHA = a;
}
