// Stare Bloom: psychedelic blooms that grow from wherever the player stares.
// Drawn on an inside-out sphere centred on the head, over passthrough.
// Each bloom: direction (world, from the head) + strength, style, colour
// family, seed. Strength grows the longer you stare: bigger and trippier.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, depth_test_disabled, blend_mix, fog_disabled, shadows_disabled;

const int MAX_BLOOMS = 8;
uniform int bloom_count = 0;
uniform vec4 bloom_dir[MAX_BLOOMS];    // xyz = direction, w = strength (0..~4)
uniform vec4 bloom_params[MAX_BLOOMS]; // x = style 0-4, y = colour family 0-5, z = age (s), w = seed

varying vec3 v_dir;

void vertex() {
	v_dir = (MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

// Colour families: each bloom picks one, so every new spot looks different.
vec3 family(float t, int f) {
	if (f == 0) return 0.5 + 0.5 * cos(6.28318 * (t + vec3(0.0, 0.33, 0.67)));          // rainbow
	if (f == 1) return 0.5 + 0.5 * cos(6.28318 * (t * 0.5 + vec3(0.0, 0.12, 0.25)));    // lava: reds, oranges, golds
	if (f == 2) return 0.5 + 0.5 * cos(6.28318 * (t * 0.7 + vec3(0.55, 0.62, 0.72)));   // ocean: teals and blues
	if (f == 3) return 0.5 + 0.5 * cos(6.28318 * (t + vec3(0.85, 0.95, 0.35)));         // neon: hot pink and lime
	if (f == 4) return vec3(0.62, 0.38, 0.95) * (0.55 + 0.45 * cos(6.28318 * t)) + vec3(0.1, 0.05, 0.15); // violet shades
	return 0.5 + 0.5 * cos(6.28318 * (t * 0.8 + vec3(0.3, 0.2, 0.1)));                // candy: peach, mint, lilac
}

void fragment() {
	vec3 d = normalize(v_dir);
	vec3 acc = vec3(0.0);
	float acc_a = 0.0;
	float t = TIME;

	for (int i = 0; i < MAX_BLOOMS; i++) {
		if (i >= bloom_count) break;
		vec3 c = normalize(bloom_dir[i].xyz);
		float s = bloom_dir[i].w;
		float cd = dot(d, c);
		if (cd < 0.15 || s <= 0.0) continue;

		vec3 up = abs(c.y) > 0.98 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
		vec3 right = normalize(cross(c, up));
		vec3 upv = cross(right, c);
		vec2 p = vec2(dot(d, right), dot(d, upv)) / cd;   // tangent-plane coords (~tan of angle)

		int style = int(bloom_params[i].x + 0.5);
		int fam = int(bloom_params[i].y + 0.5);
		float age = bloom_params[i].z;
		float seed = bloom_params[i].w;
		float trip = clamp(s, 0.0, 4.0);

		float r = length(p);
		float ang = atan(p.y, p.x);
		float R = 0.02 + 0.22 * s;   // radius grows with stare strength
		// Wobbly, breathing edge.
		float edge = R * (1.0 + 0.3 * (fbm(vec2(ang * 1.5 + seed * 17.0, t * 0.4)) - 0.5) * (1.0 + trip));

		float mask = 0.0;
		vec3 col = vec3(0.0);

		if (style == 0) {
			// RAINBOW DRIP: a blob with paint drips running down from it.
			float colx = p.x * 22.0;
			float lane = floor(colx);
			float drip_len = (0.2 + 0.8 * vnoise(vec2(lane * 1.3, seed * 31.0))) * R * (0.4 + 1.2 * s) * (0.85 + 0.15 * sin(t * 1.5 + lane));
			float lane_shape = smoothstep(0.5, 0.15, abs(fract(colx) - 0.5));
			float body_bottom = -sqrt(max(edge * edge - p.x * p.x, 0.0));
			float in_drip = step(p.y, 0.0) * step(abs(p.x), edge * 0.95) * lane_shape
					* smoothstep(body_bottom - drip_len, body_bottom - drip_len + 0.01, p.y);
			mask = max(smoothstep(edge, edge * 0.85, r), in_drip);
			col = family(r * 3.0 + p.y * 1.5 - t * 0.35 + seed, fam);
		} else if (style == 1) {
			// TWIRL: a spiral that winds tighter the longer you stare.
			float twist = (1.0 - smoothstep(0.0, edge, r)) * (2.0 + 5.0 * trip);
			float a2 = ang + twist + t * (0.4 + 0.3 * trip);
			float bands = 0.5 + 0.5 * sin(a2 * 5.0 + r * 25.0);
			mask = smoothstep(edge, edge * 0.8, r);
			col = family(bands * 0.6 + r * 2.0 + t * 0.1 + seed, fam) * (0.55 + 0.45 * bands);
		} else if (style == 2) {
			// RIPPLES: concentric waves pulsing outward.
			float rings = 0.5 + 0.5 * sin(r * (45.0 + 25.0 * trip) - t * (4.0 + trip));
			mask = smoothstep(edge, edge * 0.8, r) * (0.35 + 0.65 * rings);
			col = family(r * 4.0 - t * 0.4 + seed, fam);
		} else if (style == 3) {
			// KALEIDOSCOPE: mirrored noise in 8 slices, slowly turning.
			float seg = 6.28318 / 8.0;
			float ka = abs(mod(ang + t * 0.15, seg) - seg * 0.5);
			vec2 kp = vec2(cos(ka), sin(ka)) * r;
			float n = fbm(kp * (10.0 + 8.0 * trip) + vec2(t * 0.25, seed * 9.0));
			mask = smoothstep(edge, edge * 0.8, r);
			col = family(n * 2.2 + r * 2.0 + t * 0.12, fam);
		} else {
			// MELT: warped plasma whose edge oozes outward.
			vec2 q = p * (7.0 + 5.0 * trip);
			q += vec2(fbm(q + t * 0.35), fbm(q - t * 0.3 + 5.2)) * (1.0 + trip);
			float n = fbm(q + seed * 4.0);
			mask = smoothstep(edge, edge * 0.7, r + (n - 0.5) * 0.12 * (1.0 + trip));
			col = family(n * 3.0 + t * 0.15, fam);
		}

		// Fade in quickly at birth; opacity rises with strength.
		float a = mask * clamp(s * 2.5, 0.0, 0.92) * clamp(age * 3.0, 0.0, 1.0);
		acc = col * a + acc * (1.0 - a);   // premultiplied "over"
		acc_a = a + acc_a * (1.0 - a);
	}

	ALBEDO = acc_a > 0.0001 ? acc / acc_a : vec3(0.0);
	ALPHA = acc_a;
}
