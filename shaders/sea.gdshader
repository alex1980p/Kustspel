shader_type spatial;
// Levande hav: turkos-blå gradient från kusten och ut, mjuka vågor, glitter
// och vitt skum där vattnet möter klippan och klipporna (via djupbufferten).

render_mode cull_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

uniform vec3 clear_color : source_color = vec3(0.55, 0.94, 0.86);    // klart, ljust turkos närmast klipporna
uniform vec3 shallow_color : source_color = vec3(0.22, 0.80, 0.80);  // turkos vid kusten
uniform vec3 mid_color : source_color = vec3(0.08, 0.50, 0.72);
uniform vec3 deep_color : source_color = vec3(0.03, 0.27, 0.58);     // djupblått längre ut
uniform vec3 foam_color : source_color = vec3(1.0, 0.98, 0.94);
uniform float depth_mid = 30.0;        // djup (längs synlinjen) där vattnet blir mellanblått
uniform float depth_deep = 220.0;      // ... och djupblått
uniform float foam_width = 5.0;        // skumkant mot klippor/strand (meter längs synlinjen)
uniform float surf_reach = 45.0;       // hur långt ut bränningsfläckarna når
uniform float foam_glow = 0.35;        // svagt egenljus i skummet
uniform float wave_height = 0.45;
uniform float wave_speed = 0.8;
uniform float ripple_strength = 0.035;
uniform float clear_reach = 9.0;       // hur långt ut det klara turkosa vattnet syns
uniform float foam_lines_reach = 26.0; // hur långt ut skumlinjerna börjar
uniform float foam_line_speed = 0.55;  // hur fort linjerna rullar in mot land
uniform vec3 glitter_color : source_color = vec3(1.0, 0.92, 0.74);
uniform float glitter_strength = 2.2;  // solglitter (HDR, fångas mjukt av glow)
uniform float sun_path = 0.45;          // bred, mjuk solgata

varying vec3 world_pos;
varying vec3 world_normal;
varying float wave_h;
varying float foam_v;
varying float near_fade;   // 1 nära, 0 långt ut (krusningar och glitter tonas bort -> inga streck)

float h21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float n2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), u.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Värdebrus med analytisk gradient: (värde, d/dx, d/dy).
vec3 n2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	vec2 du = 6.0 * f * (1.0 - f);
	float a = h21(i);
	float b = h21(i + vec2(1.0, 0.0));
	float c = h21(i + vec2(0.0, 1.0));
	float d = h21(i + vec2(1.0, 1.0));
	float k = a - b - c + d;
	return vec3(a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y,
			du * (vec2(b - a, c - a) + k * u.yx));
}

// Oregelbundna, vinddrivna krusningar: fem lager brus i olika riktningar och skalor som
// glider åt olika håll. Varje lager tonas bort när det blir för litet för pixeln (fw),
// så ytan lever även långt ut utan att flimra eller bilda rutmönster.
// Returnerar lutningen (dh/dx, dh/dz).
vec2 chop(vec2 p, float t, float fw) {
	vec2 g = vec2(0.0);
	float amp = 1.0;
	float freq = 0.07;
	float ang = 0.4;
	for (int i = 0; i < 5; i++) {
		mat2 rot = mat2(vec2(cos(ang), sin(ang)), vec2(-sin(ang), cos(ang)));
		vec2 dir = vec2(cos(ang), sin(ang));
		vec2 q = rot * p * freq + vec2(t * (0.35 + 0.12 * float(i)), 0.0) + float(i) * 17.3;
		vec3 nd = n2d(q);
		// Toppiga vågor: |brus - 0.5| ger smala kammar och breda dalar.
		float sgn = sign(nd.x - 0.5);
		vec2 grad = transpose(rot) * (-sgn * nd.yz * freq);
		float lod = 1.0 - smoothstep(0.25, 0.7, fw * freq);
		g += grad * amp * lod / freq * 0.07;
		amp *= 0.62;
		freq *= 2.03;
		ang += 1.7;
	}
	return g;
}

// Summa av tre mjuka dyningar. Returnerar (höjd, dh/dx, dh/dz).
vec3 swell(vec2 p, float t) {
	vec3 r = vec3(0.0);
	// Fem dyningar med "ojämna" våglängder och riktningar, och en fasförskjutning som
	// varierar över ytan (brus) -> vågkammarna böjer sig och bildar inget rutmönster.
	vec2 dirs[5] = { normalize(vec2(-1.0, 0.25)), normalize(vec2(-0.7, -0.7)), normalize(vec2(-0.2, 1.0)),
			normalize(vec2(-0.93, -0.31)), normalize(vec2(-0.45, 0.6)) };
	float lens[5] = { 41.3, 23.7, 15.1, 9.7, 6.3 };
	float amps[5] = { 1.0, 0.55, 0.32, 0.18, 0.1 };
	for (int i = 0; i < 5; i++) {
		float k = 6.2831 / lens[i];
		float warp = 3.0 * n2(p * (0.011 + 0.004 * float(i)) + float(i) * 7.7 + t * 0.03);
		float ph = dot(dirs[i], p) * k + warp + t * (0.6 + 0.21 * float(i));
		float a = amps[i] * wave_height;
		r.x += a * sin(ph);
		r.yz += a * k * cos(ph) * dirs[i];
	}
	return r;
}

void vertex() {
	// Planets yttersta rand dras ut tiotals km, så havet når ända ut i horisontdiset
	// i stället för att sluta i en synlig kant.
	float r = max(abs(VERTEX.x), abs(VERTEX.z));
	if (r > 1590.0) {
		VERTEX.xz *= 25.0;
	}
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Dyningarna planar ut mot randen, så de utdragna trianglarna där blir helt släta.
	// Vågorna kommer i grupper: amplituden varierar över stora, långsamt drivande områden.
	float groups = 0.55 + 0.9 * n2(world_pos.xz * 0.012 + vec2(TIME * 0.02, 0.0));
	vec3 w = swell(world_pos.xz, TIME * wave_speed) * groups * (1.0 - smoothstep(900.0, 1580.0, r));
	VERTEX.y += w.x;
	world_pos.y += w.x;
	wave_h = w.x / max(wave_height, 0.001);
	world_normal = normalize(vec3(-w.y, 1.0, -w.z));
}

// Cellbrus (Worley) med långsamt rörliga punkter: ger spetsmönster i skummet och kaustiska nät.
vec2 h22(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float worley(vec2 p, float t) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float md = 1.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = h22(i + g);
			o = 0.5 + 0.42 * sin(t + 6.2831 * o);
			md = min(md, length(g + o - f));
		}
	}
	return md;
}

void fragment() {
	float t = TIME * wave_speed;
	vec2 p = world_pos.xz;
	near_fade = 1.0 - smoothstep(250.0, 1200.0, length(VERTEX));

	// Normal: dyningar + krusningar + fin, krabb detaljvåg nära kameran.
	vec3 n = world_normal;
	// Vindfläckar: stora områden där vinden rör upp ytan (mörkare, krusigare) och blanka,
	// lugna stråk emellan. De driver långsamt över havet.
	vec2 wp = p * 0.0045 + vec2(TIME * 0.006, TIME * 0.003);
	float wind = n2(wp + 0.6 * vec2(n2(wp * 2.3 + 5.0), n2(wp * 2.3 - 3.0)));
	wind = smoothstep(0.2, 0.8, wind);
	float slick = 1.0 - smoothstep(0.12, 0.3, n2(p * 0.011 + vec2(-TIME * 0.004, 7.0)) * 0.6 + wind * 0.4);
	float fw = length(fwidth(p));
	vec2 cg = chop(p, TIME * wave_speed, fw);
	n.xz -= cg * ripple_strength * 9.0 * mix(0.4, 1.3, wind) * (1.0 - slick * 0.8);
	float detail = (1.0 - smoothstep(30.0, 140.0, length(VERTEX))) * 0.09;
	vec2 dp = p * 2.2 + vec2(t * 0.9, -t * 0.6);
	n.x += detail * (n2(dp + vec2(0.3, 0.0)) - n2(dp - vec2(0.3, 0.0))) * 1.6;
	n.z += detail * (n2(dp + vec2(0.0, 0.3)) - n2(dp - vec2(0.0, 0.3))) * 1.6;
	n = normalize(mix(vec3(0.0, 1.0, 0.0), n, mix(0.35, 1.0, near_fade)));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// Vad som ligger under/bakom vattenytan (botten, strand, klippa, sten).
	float depth_raw = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// OpenGL (webb/mobil): djupet ligger i 0..1 och måste till -1..1.
	vec4 view = INV_PROJECTION_MATRIX * vec4(vec3(SCREEN_UV, depth_raw) * 2.0 - 1.0, 1.0);
#else
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth_raw, 1.0);
#endif
	vec3 vpos = view.xyz / view.w;
	float diff = -vpos.z - (-VERTEX.z);                       // längs synlinjen (klippväggar)
	vec3 floor_w = (INV_VIEW_MATRIX * vec4(vpos, 1.0)).xyz;
	float vdepth = max(world_pos.y - floor_w.y, 0.0);         // lodrätt vattendjup (stränder)
	// Kustmått: lodrätt djup på flacka stränder, synlinje mot branta klippor.
	float shore = min(vdepth * 3.0, diff);

	// Färg efter djup: klart turkos i strandkanten, turkos på grundet, djupblått ute.
	vec3 water = mix(clear_color, shallow_color, smoothstep(0.3, clear_reach * 0.45, shore));
	water = mix(water, mid_color, smoothstep(clear_reach * 0.45, depth_mid, shore));
	water = mix(water, deep_color, smoothstep(depth_mid, depth_deep, shore));
	water = mix(water, shallow_color * 1.08, smoothstep(0.5, 1.5, wave_h) * 0.18 * n2(p * 0.04 + t * 0.05));
	// Vindfläckar mörkare och blåare, lugna stråk ljusare och silvrigare.
	float open_sea = smoothstep(depth_mid * 0.5, depth_mid * 2.0, shore);
	water *= mix(1.0, mix(1.1, 0.8, wind), open_sea);
	water = mix(water, mix(mid_color, vec3(0.66, 0.80, 0.88), 0.5), slick * 0.5 * open_sea);
	// Lång, mjuk färgvariation (djupare och grundare partier).
	water *= mix(0.92, 1.08, n2(p * 0.0016 + vec2(3.0, TIME * 0.002)));

	// Vita gäss: glesa skumtoppar som slår upp, lever en stund och löses upp,
	// fler där det blåser. Varje cell har egen tid, plats och form.
	float caps = 0.0;
	{
		vec2 cp = p * 0.11;
		vec2 ci = floor(cp);
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec2 c = ci + vec2(float(x), float(y));
				vec2 rnd = h22(c);
				float life = fract(TIME * (0.07 + 0.06 * rnd.y) + rnd.x * 9.0);
				vec2 ctr = c + 0.2 + 0.6 * rnd + vec2(life * 0.25, 0.0);
				vec2 dv = (cp - ctr) * vec2(1.0, 2.2);
				float rad = 0.32 * smoothstep(0.0, 0.12, life) * (1.0 - life * 0.4);
				float wob = (n2(cp * 9.0 + rnd * 40.0) - 0.5) * 0.25;
				float shape = 1.0 - smoothstep(rad * 0.4, rad, length(dv) + wob);
				float fade = (1.0 - smoothstep(0.15, 0.9, life)) * step(0.8 - wind * 0.25, rnd.y);
				caps = max(caps, shape * fade);
			}
		}
		caps *= open_sea * (1.0 - smoothstep(0.6, 3.0, fw * 0.66));
	}

	float fn = n2(p * 0.12 + vec2(t * 0.05, -t * 0.03));
	float fn2 = n2(p * 0.35 - vec2(t * 0.1, t * 0.06));

	// Kaustiska ljusnät på grunt vatten (solljus som bryts mot botten).
	float shallow_w = (1.0 - smoothstep(0.5, 4.0, vdepth)) * near_fade;
	float caus = worley(p * 0.55, TIME * 0.9);
	caus = smoothstep(0.62, 0.95, caus) * shallow_w;
	water += vec3(0.55, 0.75, 0.62) * caus * 0.35;

	// --- Vågor som sköljer upp på stranden och drar sig tillbaka.
	float along = dot(p, vec2(0.018, 0.013)) + fn * 2.2;
	float cyc = fract(TIME * 0.11 + along * 0.15);                 // 0..1 per sköljvåg
	// Snabbt uppsköljning, långsam tillbakadragning.
	float surge = cyc < 0.3 ? smoothstep(0.0, 0.3, cyc) : 1.0 - smoothstep(0.3, 1.0, cyc);
	float front = 0.12 + 0.75 * surge;                             // hur långt upp vattnet når (m djup-ekv.)
	float lace_fine = smoothstep(0.18, 0.42, worley(p * 1.3 + vec2(0.0, TIME * 0.15), TIME * 1.3));
	float lace_big = smoothstep(0.25, 0.5, worley(p * 0.45, TIME * 0.5));
	// Tunt skumtäcke innanför fronten, med hål (spets), och en tjock vit framkant.
	float sheet = (1.0 - smoothstep(front * 0.55, front, vdepth)) * lace_fine;
	float front_line = (1.0 - smoothstep(0.0, 0.1 + 0.08 * fn2, abs(vdepth - front))) * (0.6 + 0.4 * lace_big);
	// Kvarlämnat skum från förra vågen (dras ut i tunna slingor).
	float trail = (1.0 - smoothstep(0.0, 0.07, abs(vdepth - front * 1.6 - 0.15))) * lace_big * (1.0 - surge) * 0.6;
	float swash = clamp(sheet * 0.85 + front_line + trail, 0.0, 1.0) * (1.0 - smoothstep(2.5, 4.0, vdepth));

	// --- Brytande vågrader som rullar in över grundet (fasen ökar -> de rör sig mot land).
	float phase = vdepth * 1.15 + TIME * foam_line_speed * 2.4 + fn * 2.5;
	float band = abs(fract(phase / 6.2831) - 0.5) * 2.0;
	float shoal = smoothstep(0.6, 1.4, vdepth) * (1.0 - smoothstep(2.5, 7.0, vdepth));
	float lines = (1.0 - smoothstep(0.05, 0.16 + 0.12 * shoal, band)) * shoal * smoothstep(0.2, 0.5, lace_big * 0.7 + fn2 * 0.5);
	lines += (1.0 - smoothstep(0.0, 0.35, band)) * shoal * 0.15;   // ljusare stråk bakom raderna

	// --- Skum mot branta klippor och stenar (synlinje-djupet).
	float edge_w = foam_width * (0.3 + 0.6 * fn2) * (0.6 + 0.7 * surge);
	float edge = (1.0 - smoothstep(0.0, edge_w, diff)) * (0.35 + 0.75 * lace_fine);
	edge += (1.0 - smoothstep(0.0, 0.08 * foam_width, abs(diff - edge_w * 1.4))) * lace_big * 0.8;   // ring som pulserar ut
	float cliff_lines = (1.0 - smoothstep(0.05, 0.14, abs(fract((diff * 0.42 + TIME * foam_line_speed * 2.6 + fn * 3.0) / 6.2831) - 0.5) * 2.0))
			* (1.0 - smoothstep(foam_width * 0.6, foam_lines_reach, diff)) * smoothstep(0.3, 0.62, fn2) * step(3.0, vdepth);
	// Glesa bränningsfläckar och vågkammar ute på öppet vatten.
	float surf = smoothstep(0.66, 0.82, fn * 0.6 + fn2 * 0.5) * (1.0 - smoothstep(foam_width, surf_reach, diff)) * lace_big;
	float crest = smoothstep(1.15, 1.5, wave_h) * smoothstep(0.55, 0.8, n2(p * 0.9 + t * 0.2)) * 0.4;
	crest += caps * 0.9;

	float foam_raw = swash + lines * 0.85 + edge + cliff_lines * 0.7 + surf * 0.8 + crest;
	// Målade, skarpa skumformer: tydlig kant, plus en svag genomskinlig slöja runt dem.
	float foam = smoothstep(0.42, 0.58, foam_raw) * 0.95 + smoothstep(0.1, 0.42, foam_raw) * 0.18;
	foam = clamp(foam, 0.0, 1.0);
	// Vattnet blir genomskinligt ljust (sand syns igenom) precis i strandkanten.
	water = mix(water, vec3(0.80, 0.92, 0.82), (1.0 - smoothstep(0.0, 0.35, vdepth)) * 0.5);

	ALBEDO = mix(water, foam_color, foam);
	foam_v = foam;
	EMISSION = foam_color * foam * foam_glow;  // skummet lyser svagt så det syns i diset
	ROUGHNESS = mix(0.12, 0.9, foam);
	SPECULAR = mix(0.15, 0.0, foam);
	ALPHA = 1.0;  // gör havet till ett transparent pass så att djupbufferten kan läsas
}

// Egen belysning: mjuk diffus + solgata och glittrande solblänk (som små stjärnor) på krusningarna.
void light() {
	float ndl = dot(NORMAL, LIGHT);
	DIFFUSE_LIGHT += LIGHT_COLOR * (0.55 + 0.45 * clamp(ndl, 0.0, 1.0)) / PI;
	vec3 r = reflect(-LIGHT, NORMAL);
	float rv = max(dot(r, VIEW), 0.0);
	// Bred, mjuk solgata.
	float path_glow = pow(rv, 60.0) * sun_path;
	// Glitter: celler på ytan som blinkar till när de vänds mot solen.
	vec2 gp = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * world_pos.xz * 1.6;
	gp += vec2(n2(gp * 0.21), n2(gp * 0.21 + 9.0)) * 2.0;   // skeva celler -> inget rutnät
	vec2 cell = floor(gp);
	float rnd = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
	float twinkle = step(0.86, fract(rnd * 7.0 + TIME * (0.6 + rnd * 1.4)));
	// Glittret samlas i drivande stråk (där krusningarna råkar vända sig mot solen).
	float cluster = smoothstep(0.45, 0.85, n2(world_pos.xz * 0.035 + vec2(TIME * 0.12, -TIME * 0.07)));
	float glint = smoothstep(0.92, 0.995, pow(rv, 3.0)) * twinkle * near_fade * cluster;
	float wide = pow(rv, 6.0);
	SPECULAR_LIGHT += glitter_color * LIGHT_COLOR * (1.0 - foam_v) * (path_glow + glint * wide * glitter_strength) ;
}
