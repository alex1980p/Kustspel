// Delad toon-belysning + "penseldrag"-brus för Kustspels målerisk stil.
// Inkluderas av toon.gdshader och road.gdshader.

uniform vec3 shadow_tint : source_color = vec3(0.80, 0.62, 0.70); // varma rosa-lavendel eftermiddagsskuggor
uniform float shadow_light = 0.40;   // hur mycket (tonat) solljus som ändå når skuggsidan
uniform float band_center = 0.05;    // var ljus/skugga-gränsen går (dot(N, L))
uniform float band_softness = 0.22;  // mjuk, handmålad övergång i stället för hård kant
uniform float rim_strength = 0.12;   // svag varm kantljus mot solen
// Mikrodjup: hur mycket normalkartan (takpannor, sten, puts) får skugga/lysa upp i solen,
// utöver det mjuka toon-bandet. Toon-bandet räknas på den släta geometrinormalen.
uniform float micro_depth = 1.4;
// Blänk från solen, styrt av ROUGHNESS (roughness-kartan): blank plåt och glaserat tegel glänser.
uniform float toon_specular = 0.0;
// Hur tydligt kastade skuggor syns (1 = skarpa solskuggor, lägre = mjukare, t.ex. för gräs).
uniform float cast_shadow_amount = 1.0;
uniform vec3 specular_tint : source_color = vec3(1.0, 0.93, 0.80);

// Geometrinormalen innan normalkartan läggs på (sätts i fragment(), läses i light()).
varying vec3 geo_normal;

float toon_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float toon_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(toon_hash(i), toon_hash(i + vec2(1.0, 0.0)), u.x),
			   mix(toon_hash(i + vec2(0.0, 1.0)), toon_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float toon_fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * toon_noise(p);
		p = p * 2.03 + vec2(17.0, 9.0);
		a *= 0.5;
	}
	return v;
}

void light() {
	float ndl_geo = dot(geo_normal, LIGHT);
	float ndl = dot(NORMAL, LIGHT);
	float lit = smoothstep(band_center - band_softness, band_center + band_softness, mix(ndl, ndl_geo, 0.7));
	// Kastade skuggor blir också mjuka och tonade, inte svarta.
	lit *= mix(1.0, smoothstep(0.38, 0.62, ATTENUATION), cast_shadow_amount);  // skarpa, tydliga solskuggor
	vec3 tone = mix(shadow_tint * shadow_light, vec3(1.0), lit);
	// Små ytdetaljer från normalkartan: lutning mot/från solen ger ljusa kanter och mörka fogar.
	float micro = clamp((ndl - ndl_geo) * micro_depth, -0.45, 0.35);
	tone *= 1.0 + micro * (0.35 + 0.65 * lit);
	DIFFUSE_LIGHT += tone * LIGHT_COLOR / PI;

	if (toon_specular > 0.0) {
		vec3 h = normalize(LIGHT + VIEW);
		float shin = exp2(mix(8.0, 2.5, ROUGHNESS));
		float s = pow(max(dot(NORMAL, h), 0.0), shin);
		s = mix(s, smoothstep(0.35, 0.65, s), 0.5);   // lite "målat" avgränsat blänk
		SPECULAR_LIGHT += specular_tint * s * toon_specular * (1.0 - ROUGHNESS * 0.75) * lit * LIGHT_COLOR / PI;
	}

	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	SPECULAR_LIGHT += rim * lit * rim_strength * LIGHT_COLOR / PI;
}
