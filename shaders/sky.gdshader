shader_type sky;
// Målad anime-himmel: djupblå zenit, varmt gyllene dis vid horisonten som smälter ihop
// med havet, en bank av stora fluffiga cumulusmoln längs horisonten (solbelysta toppar,
// lavendelskuggade bottnar, gyllene kanter mot solen) och tunna slöjmoln högre upp.
// Inga TIME-beroenden, så omgivningsljuset (radiance) behöver inte räknas om varje bild.

uniform vec3 top_color : source_color = vec3(0.33, 0.58, 0.92);
uniform vec3 mid_color : source_color = vec3(0.60, 0.77, 0.95);
uniform vec3 horizon_color : source_color = vec3(1.0, 0.86, 0.70);
uniform vec3 haze_color : source_color = vec3(1.0, 0.80, 0.56);     // gyllene dis
uniform float haze_strength = 0.85;
uniform vec3 below_color : source_color = vec3(0.62, 0.74, 0.80);
uniform vec3 sun_glow_color : source_color = vec3(1.0, 0.78, 0.50);
uniform float sun_glow = 0.6;
uniform vec3 cloud_light : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 cloud_shade : source_color = vec3(0.72, 0.68, 0.86);   // lavendel
uniform vec3 cloud_sunlit : source_color = vec3(1.0, 0.82, 0.60);
uniform float bank_height = 0.3;        // hur högt molnbanken tornar upp (i sin(höjdvinkel))
uniform float bank_coverage : hint_range(0.0, 1.0) = 0.7;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.38;   // slöjmoln högre upp
uniform float cloud_scale = 0.9;

float h31(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float n3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(h31(i), h31(i + vec3(1, 0, 0)), u.x), mix(h31(i + vec3(0, 1, 0)), h31(i + vec3(1, 1, 0)), u.x), u.y);
	float b = mix(mix(h31(i + vec3(0, 0, 1)), h31(i + vec3(1, 0, 1)), u.x), mix(h31(i + vec3(0, 1, 1)), h31(i + vec3(1, 1, 1)), u.x), u.y);
	return mix(a, b, u.z);
}

float fbm3(vec3 p, int oct) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < oct; i++) {
		v += a * n3(p);
		p = p * 2.03 + vec3(11.3, 5.7, 3.1);
		a *= 0.5;
	}
	return v;
}

// Molnbankens täthet i riktningen (azimut-vektor az, höjd h). rel = hur högt upp i molnet
// punkten ligger (0 botten, 1 topp), edge = närhet till molnets kant.
float bank(vec2 az, float h, out float rel, out float edge) {
	// Varje molntorn har sin egen höjd; låga partier mellan tornen.
	float towers = fbm3(vec3(az * 3.2, 0.0), 3);
	float top = bank_height * pow(smoothstep(1.0 - bank_coverage, 1.0, towers + 0.2), 0.8) + 0.02;
	// Runda, bulliga kanter: stora bucklor (låg frekvens) + små bucklor ovanpå.
	float billow = fbm3(vec3(az * 10.0, h * 20.0), 3) * 0.75 + fbm3(vec3(az * 34.0, h * 70.0), 2) * 0.25;
	float shape = top * (0.62 + 0.62 * billow);
	rel = clamp(h / max(shape, 1e-3), 0.0, 1.0);
	float d = shape - h;
	edge = 1.0 - smoothstep(0.0, 0.025, d);
	// Platt, mjuk botten som löses upp i diset.
	return smoothstep(0.0, 0.006, d) * smoothstep(-0.01, 0.025, h);
}

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 sun_dir = LIGHT0_ENABLED ? LIGHT0_DIRECTION : vec3(0.0, 1.0, 0.0);
	float sd = max(dot(d, sun_dir), 0.0);
	vec2 az = normalize(d.xz + vec2(1e-5));
	vec2 sun_az = normalize(sun_dir.xz + vec2(1e-5));
	float toward_sun = dot(az, sun_az) * 0.5 + 0.5;

	vec3 col;
	if (h >= 0.0) {
		col = mix(horizon_color, mid_color, smoothstep(0.0, 0.25, h));
		col = mix(col, top_color, smoothstep(0.22, 0.8, h));
	} else {
		col = mix(horizon_color, below_color, smoothstep(0.0, 0.3, -h));
	}
	// Gyllene dis längs horisonten, starkast mot solen. Löser upp gränsen mot havet.
	float haze = exp(-abs(h) * 14.0) * haze_strength * (0.55 + 0.45 * toward_sun);
	col = mix(col, haze_color, clamp(haze, 0.0, 1.0));

	col += sun_glow_color * (pow(sd, 5.0) * sun_glow + pow(sd, 48.0) * 0.55);
	col = mix(col, vec3(1.0, 0.97, 0.9), smoothstep(0.9993, 0.9997, sd));

	if (!AT_CUBEMAP_PASS) {
		// --- Cumulusbank vid horisonten.
		if (h > -0.02 && h < bank_height * 1.6) {
			float rel;
			float edge;
			float c = bank(az, h, rel, edge);
			if (c > 0.0) {
				// Målad tvåtonsskuggning: varje buckla har en ljus, solbelyst översida och
				// en lavendelskuggad undersida, med mjuk men tydlig gräns.
				float puff = fbm3(vec3(az * 16.0, h * 34.0), 3);
				float lightness = smoothstep(0.42, 0.62, puff * 0.7 + rel * 0.55);
				vec3 cc = mix(cloud_shade, cloud_light, lightness);
				cc = mix(cc, cloud_shade * 0.92, (1.0 - smoothstep(0.0, 0.35, rel)) * 0.6);   // mörkare bas
				// Solsidan värms upp, kanterna får en gyllene bård (silverkant).
				cc = mix(cc, cloud_sunlit, toward_sun * 0.4 * lightness);
				cc += cloud_sunlit * edge * lightness * (0.2 + 0.5 * pow(toward_sun, 3.0));
				// Avlägsna moln smälter in i diset nertill.
				cc = mix(cc, haze_color, (1.0 - smoothstep(0.0, 0.05, h)) * 0.5);
				col = mix(col, cc, c);
			}
		}
		// --- Tunna slöjmoln högre upp.
		if (h > 0.05) {
			vec2 uv = d.xz / (h + 0.15) * cloud_scale;
			float n = fbm3(vec3(uv * vec2(1.0, 2.2), 0.5), 5);
			float e = 1.0 - cloud_coverage;
			float c = smoothstep(e, e + 0.2, n) * smoothstep(0.05, 0.3, h) * 0.55;
			vec3 cc = mix(cloud_light, cloud_sunlit, pow(sd, 3.0) * 0.6);
			col = mix(col, cc, c);
		}
	} else if (h > 0.0) {
		col = mix(col, cloud_light, 0.18 * smoothstep(0.0, 0.2, h));
	}

	COLOR = col;
}
