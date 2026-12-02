class_name RacerShaders
extends RefCounted
## Shader sources for Lane Racer's three looks (cel / ps1 / rain).
## All of them compile in both Forward+ and Compatibility.
##
## Conventions shared with RacerCity:
##  - Ground ribbons carry track coordinates: UV = (lane-space x, distance s),
##    UV2 = (fork split amount in metres, baked street-lamp light 0..1).
##  - `light_dir` is the moon direction in view space of the scrolling world;
##    RacerStyle.set_light_yaw() rotates it as the track turns.

# ------------------------------------------------------------------ CEL

const CEL := """
shader_type spatial;
render_mode unshaded;
uniform vec4 albedo : source_color = vec4(1.0);
uniform float lit = 1.0;
uniform float gloss = 0.0;
uniform float windows = 0.0;
uniform float seed = 0.0;
uniform vec3 fog_color : source_color = vec3(0.1, 0.05, 0.25);
uniform vec3 light_dir = vec3(-0.45, 0.85, 0.3);
varying vec3 wn;
varying vec3 wp;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233)) + seed * 17.0) * 43758.5453); }
void vertex() {
	wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 n = normalize(wn);
	vec3 col = albedo.rgb;
	float fogk = 0.5;
	if (lit > 0.5) {
		fogk = 0.9;
		vec3 L = normalize(light_dir);
		float d = dot(n, L);
		float band = d > 0.6 ? 1.0 : (d > 0.1 ? 0.5 : 0.0);
		col = mix(col * vec3(0.30, 0.26, 0.58), col, band);
		// Pink rim from the opposite side.
		if (dot(n, normalize(vec3(-L.x * 1.9, 0.25, -L.z * 0.7))) > 0.7) col += vec3(0.9, 0.15, 0.55) * 0.2;
		if (gloss > 0.0) {
			vec3 V = normalize(CAMERA_POSITION_WORLD - wp);
			vec3 H = normalize(L + V);
			if (dot(n, H) > 1.0 - 0.035 * gloss) col = mix(col, vec3(1.0), 0.7);
		}
		if (windows > 0.5 && abs(n.y) < 0.5) {
			vec2 g = UV / vec2(1.9, 3.1);
			vec2 cell = floor(g);
			vec2 f = fract(g);
			float win = step(0.18, f.x) * step(f.x, 0.82) * step(0.25, f.y) * step(f.y, 0.78);
			float h = hash(cell);
			vec3 wc = h > 0.9 ? vec3(0.35, 0.95, 1.0) : (h > 0.84 ? vec3(1.0, 0.4, 0.7) : vec3(1.0, 0.86, 0.3));
			col = mix(col, h > 0.6 ? wc : col * 0.55, win);
		}
	}
	float dist = length(wp - CAMERA_POSITION_WORLD);
	col = mix(col, fog_color, smoothstep(90.0, 480.0, dist) * fogk);
	ALBEDO = col;
}
"""

const CEL_ROAD := """
shader_type spatial;
render_mode unshaded;
uniform vec3 fog_color : source_color = vec3(0.1, 0.05, 0.25);
varying vec3 wp;
float hash(float p) { return fract(sin(p * 91.3458) * 47453.5453); }
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float x = UV.x;
	float s = UV.y;
	float split = UV2.x;
	vec3 col = vec3(0.14, 0.12, 0.27);
	if (abs(x) > 7.6) col = vec3(0.10, 0.09, 0.21);
	// Hard-edged pools of lamp light (lamps every 40 m).
	float lz = mod(s, 40.0) - 20.0;
	float r = length(vec2((abs(x) - 7.6) / 4.6, lz / 8.0));
	if (r < 1.0) col = mix(col, vec3(0.95, 0.5, 0.2), 0.16);
	if (r < 0.55) col = mix(col, vec3(1.0, 0.7, 0.3), 0.25);
	// Comic speed streaks.
	float cx = floor(x * 1.4);
	float st = step(0.8, fract(s / 30.0 + hash(cx))) * step(0.45, hash(cx + 3.0)) * step(abs(fract(x * 1.4) - 0.5), 0.07);
	col += vec3(0.10, 0.10, 0.2) * st;
	float aa = fwidth(x) + 0.0001;
	float dash = step(mod(s, 12.0), 6.0);
	for (int i = -1; i <= 1; i++) {
		float lx = float(i) * 3.6;
		float on = (i == 0 && split > 0.3) ? 0.0 : dash;
		col = mix(col, vec3(0.95, 0.95, 0.85), on * (1.0 - smoothstep(0.09 - aa, 0.09 + aa, abs(x - lx))));
	}
	col = mix(col, vec3(1.0, 0.85, 0.2), 1.0 - smoothstep(0.1 - aa, 0.1 + aa, abs(abs(x) - 7.4)));
	if (split > 0.3) col = mix(col, vec3(1.0, 0.85, 0.2), 1.0 - smoothstep(0.1 - aa, 0.1 + aa, abs(abs(x) - 0.3)));
	float dist = length(wp - CAMERA_POSITION_WORLD);
	col = mix(col, fog_color, smoothstep(90.0, 480.0, dist) * 0.9);
	ALBEDO = col;
}
"""

## Full-screen ink outlines from the depth buffer (second derivative of 1/z:
## zero on flat surfaces, large at silhouettes). Fades out with distance so
## far-away lines don't shimmer in the headset.
const OUTLINE := """
shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, fog_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float thickness = 1.6;
uniform float lo = 0.02;
uniform float hi = 0.06;
void vertex() { POSITION = vec4(VERTEX.xy * 2.0, 0.5, 1.0); }
float inv_lin(vec2 uv, mat4 ip) {
	float d = texture(depth_tex, uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 v = ip * vec4(uv * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
#else
	vec4 v = ip * vec4(uv * 2.0 - 1.0, d, 1.0);
#endif
	return -v.w / v.z;
}
void fragment() {
	vec2 px = thickness / VIEWPORT_SIZE;
	float c = inv_lin(SCREEN_UV, INV_PROJECTION_MATRIX);
	float l = inv_lin(SCREEN_UV - vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	float r = inv_lin(SCREEN_UV + vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	float u = inv_lin(SCREEN_UV - vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	float d = inv_lin(SCREEN_UV + vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	float lap = (abs(l + r - 2.0 * c) + abs(u + d - 2.0 * c)) / max(c, 1e-6);
	float edge = smoothstep(lo, hi, lap);
	float z = 1.0 / max(c, 1e-6);
	edge *= 1.0 - smoothstep(90.0, 260.0, z);
	ALBEDO = vec3(0.02, 0.0, 0.06);
	ALPHA = edge;
}
"""

## Banded night sky with stars and a moon. Environment.sky_rotation turns it with the track.
const CEL_SKY := """
shader_type sky;
uniform vec3 fog_color : source_color = vec3(0.16, 0.07, 0.3);
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void sky() {
	vec3 d = normalize(EYEDIR);
	float el = asin(clamp(d.y, -1.0, 1.0));
	float az = atan(d.x, -d.z);
	float q = floor(clamp(el / 0.5, 0.0, 1.0) * 6.0) / 6.0;
	vec3 col = mix(vec3(0.62, 0.16, 0.55), vec3(0.035, 0.03, 0.14), pow(q, 0.55));
	if (el < 0.0) col = fog_color;
	vec2 g = vec2(az, el) * 55.0;
	vec2 f = fract(g) - 0.5;
	if (hash(floor(g)) > 0.985 && length(f) < 0.2 && q > 0.3) col = vec3(1.0, 0.95, 0.8);
	vec3 md = normalize(vec3(0.16, 0.32, -1.0));
	float ma = acos(clamp(dot(d, md), -1.0, 1.0));
	if (ma < 0.062) col = mix(col, vec3(1.0, 0.75, 0.9), 0.25);
	if (ma < 0.05) {
		col = vec3(1.0, 0.95, 0.72);
		if (acos(clamp(dot(d, normalize(md + vec3(0.016, 0.01, 0.0))), -1.0, 1.0)) < 0.043) col = vec3(0.93, 0.83, 0.62);
	}
	COLOR = col;
}
"""

# ------------------------------------------------------------------ PS1 (VR-safe)
## Full resolution, no vertex snapping, no affine warp (both swim differently in
## each eye). What stays: low-poly models, nearest-filtered pixel textures,
## per-vertex (Gouraud) lighting, linear fog, and colour banding whose dither is
## anchored to texels, so it doesn't crawl when the head moves.
const PS1 := """
shader_type spatial;
render_mode unshaded;
uniform sampler2D tex : source_color, filter_nearest, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 tex_res = vec2(16.0);
uniform float emit = 0.0;
uniform float road = 0.0;
uniform float fog_amt = 1.0;
uniform vec3 fog_color : source_color = vec3(0.08, 0.05, 0.16);
uniform vec3 light_dir = vec3(-0.45, 0.85, 0.3);
varying vec3 vcol;
varying float vfog;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() {
	vec3 n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 light = vec3(0.26, 0.26, 0.42);
	light += vec3(0.5, 0.48, 0.6) * max(dot(n, normalize(light_dir)), 0.0);
	light += vec3(1.3, 0.75, 0.3) * UV2.y;          // baked street lamps
	vcol = mix(light, vec3(1.0), emit) * tint.rgb;
	vec3 vp = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vfog = clamp((length(vp) - 35.0) / 250.0, 0.0, 1.0) * fog_amt;
}
void fragment() {
	vec3 c;
	vec2 cell;
	if (road > 0.5) {
		// Procedural road with 31 cm texels, in track coordinates.
		cell = floor(UV * 3.2);
		vec2 t = (cell + 0.5) / 3.2;
		float x = t.x;
		float s = t.y;
		float v = 0.17 + 0.08 * hash(cell);
		c = vec3(v, v, v * 1.15);
		if (abs(x) > 7.6) c *= vec3(0.75, 0.75, 1.0);
		bool dash = mod(s, 12.0) < 6.0;
		if (dash && (abs(x - 3.6) < 0.17 || abs(x + 3.6) < 0.17)) c = vec3(0.85, 0.85, 0.8);
		if (UV2.x < 0.3) { if (dash && abs(x) < 0.17) c = vec3(0.85, 0.85, 0.8); }
		else if (abs(abs(x) - 0.3) < 0.17) c = vec3(0.85, 0.72, 0.2);
		if (abs(abs(x) - 7.4) < 0.17) c = vec3(0.85, 0.72, 0.2);
	} else {
		vec2 uv = UV * uv_scale;
		cell = floor(uv * tex_res);
		c = texture(tex, uv).rgb;
	}
	c *= vcol;
	c = floor(c * 24.0 + hash(cell + 7.0)) / 24.0;   // 15-bit-style banding
	ALBEDO = mix(c, fog_color, vfog);
}
"""

# ------------------------------------------------------------------ RAIN

const RAIN_BUILDING := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec4 albedo : source_color = vec4(0.1, 0.1, 0.14, 1.0);
uniform float seed = 0.0;
uniform float glow = 2.0;
uniform float wall = 1.0;
uniform vec3 light_dir = vec3(-0.45, 0.85, 0.3);
varying vec3 wn;
varying vec3 wp;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233)) + seed * 17.0) * 43758.5453); }
void vertex() {
	wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 n = normalize(wn);
	vec3 col = albedo.rgb * (0.4 + 0.5 * max(dot(n, normalize(light_dir)), 0.0)) * wall;
	col += vec3(0.30, 0.06, 0.24) * exp(-abs(wp.y) / 7.0) * 0.22 * wall;   // neon bounce near the street
	if (abs(n.y) < 0.5) {
		vec2 g = UV / vec2(1.9, 3.1);
		vec2 cell = floor(g);
		vec2 f = fract(g);
		float win = step(0.18, f.x) * step(f.x, 0.82) * step(0.25, f.y) * step(f.y, 0.78);
		float h = hash(cell);
		vec3 wc = h > 0.92 ? vec3(0.4, 0.8, 1.0) : (h > 0.88 ? vec3(1.0, 0.3, 0.6) : vec3(1.0, 0.72, 0.38));
		col = mix(col, h > 0.68 ? wc * glow * (0.5 + 0.5 * hash(cell + 9.0)) : vec3(0.012, 0.016, 0.03) * wall, win);
	}
	ALBEDO = col;
}
"""

## Wet asphalt. A mirrored copy of the emissive parts of the city sits under the
## road; this samples the screen there with a little noise warp and a vertical
## smear, sharper in puddles. Stereo-correct (real geometry), no SSR.
const RAIN_ROAD := """
shader_type spatial;
render_mode unshaded;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
varying vec3 wp;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float x = UV.x;
	float s = UV.y;
	float split = UV2.x;
	vec2 tp = vec2(x, mod(s, 512.0));
	vec3 V = normalize(CAMERA_POSITION_WORLD - wp);
	float puddle = smoothstep(0.42, 0.62, vnoise(tp * vec2(0.5, 0.16)) * 0.7 + vnoise(tp * 1.7) * 0.3);
	float grain = vnoise(tp * 9.0);
	vec3 base = vec3(0.022, 0.023, 0.032) * (0.7 + 0.6 * grain);
	float aa = fwidth(x) + 0.0001;
	float dash = step(mod(s, 12.0), 6.0);
	float ln = 0.0;
	for (int i = -1; i <= 1; i++) {
		float lx = float(i) * 3.6;
		float on = (i == 0 && split > 0.3) ? 0.0 : dash;
		ln = max(ln, on * (1.0 - smoothstep(0.09 - aa, 0.09 + aa, abs(x - lx))));
	}
	ln = max(ln, 1.0 - smoothstep(0.1 - aa, 0.1 + aa, abs(abs(x) - 7.4)));
	if (split > 0.3) ln = max(ln, 1.0 - smoothstep(0.1 - aa, 0.1 + aa, abs(abs(x) - 0.3)));
	base = mix(base, vec3(0.34, 0.34, 0.36), ln * (0.9 - 0.5 * puddle));
	vec2 warp = (vec2(vnoise(tp * vec2(14.0, 5.0)), vnoise(tp * vec2(14.0, 5.0) + 31.0)) - 0.5) * vec2(0.004, 0.007) * (1.0 - 0.8 * puddle);
	float smear = mix(0.026, 0.006, puddle);
	float lod = mix(2.6, 0.0, puddle);
	vec3 refl = vec3(0.0);
	float wsum = 0.0;
	for (int i = -3; i <= 3; i++) {
		float wt = 1.0 - abs(float(i)) / 4.0;
		refl += textureLod(screen_tex, SCREEN_UV + warp + vec2(0.0, float(i) * smear), lod).rgb * wt;
		wsum += wt;
	}
	refl /= wsum;
	float fres = mix(0.35, 1.0, pow(1.0 - max(V.y, 0.0), 3.0));
	float k = fres * mix(0.55, 0.95, puddle);
	ALBEDO = base * (1.0 - 0.5 * k) + refl * k;
}
"""

## Sparse rain streaks (MultiMesh): each instance falls and wraps on its own.
const RAIN_STREAKS := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, world_vertex_coords, fog_disabled, depth_draw_never;
uniform vec4 albedo : source_color = vec4(0.65, 0.75, 1.0, 0.2);
uniform float fall_speed = 24.0;
uniform float height = 13.0;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float y = mod(o.y - TIME * fall_speed + o.x * 7.31 + o.z * 3.17, height);
	VERTEX.y += y - o.y;
}
void fragment() {
	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
}
"""

# ------------------------------------------------------------------ INK (level 2: Koi River)
## Ink-wash look with no post-processing: every surface is "paper x ink". The
## paper grain is a world-space noise (it fades with distance), so nothing is
## locked to the screen and nothing swims in the headset. Distance fades to
## bare paper (mist). The paper tone is deliberately not white.
const INK_LIB := """
uniform vec3 paper : source_color = vec3(0.78, 0.75, 0.67);
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
vec3 paper_at(vec3 p, float dist) {
	float g = vnoise(p.xz * 0.9 + p.y * 0.7) * 0.6 + vnoise(p.xz * 9.0 + p.y * 6.0) * 0.4 * (1.0 - smoothstep(12.0, 60.0, dist));
	return paper * (0.95 + 0.08 * g);
}
vec3 mist(vec3 c, float dist, float amount) { return mix(c, paper, smoothstep(70.0, 380.0, dist) * amount); }
"""

## The river (ground ribbons: UV = lane-space x and distance s, UV2.x = fork split).
## Lanes are brush strokes that swell, thin and run dry; far away they get wider
## and fainter instead of thinner (no shimmer).
const INK_WATER := """
shader_type spatial;
render_mode unshaded;
""" + INK_LIB + """
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float x = UV.x;
	float s = UV.y;
	float split = UV2.x;
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float aa = fwidth(x) * 1.3 + 0.0001;
	vec3 col = vec3(0.95, 0.97, 1.0);
	for (int i = -1; i <= 1; i++) {
		if (i == 0 && split > 0.3) continue;
		float fi = float(i);
		// One brush stroke per 17 m: it starts fat and wet, wanders, thins and runs dry.
		float u = fract(s / 17.0 + fi * 0.31) / 0.74;
		float lx = fi * 3.6 + 0.22 * (vnoise(vec2(s * 0.22, fi * 5.0)) - 0.5) + 0.05 * (vnoise(vec2(s * 2.3, fi)) - 0.5);
		float w = (0.05 + 0.2 * pow(max(1.0 - u, 0.0), 1.6) + 0.06 * vnoise(vec2(s * 0.7, fi * 7.0 + 1.0))) * step(u, 1.0) * smoothstep(0.0, 0.05, u);
		float we = max(w, aa);
		float dry = mix(1.0, smoothstep(0.3, 0.55, vnoise(vec2(s * 2.6, x * 9.0 + fi * 3.0))), smoothstep(0.35, 0.9, u));
		float core = 1.0 - smoothstep(we * 0.45, we, abs(x - lx));
		float halo = 1.0 - smoothstep(we, we * 2.6 + 0.05, abs(x - lx));
		col = mix(col, vec3(0.62, 0.64, 0.7), halo * 0.3 * step(u, 1.0) * (w / we));
		col = mix(col, vec3(0.2, 0.21, 0.25), core * dry * 0.85 * (w / we));
	}
	// Faint outer strokes where the lanes end, and solid ones along the island in the fork.
	float ew = max(0.05, aa);
	col = mix(col, vec3(0.45, 0.46, 0.5), (1.0 - smoothstep(ew * 0.5, ew, abs(abs(x) - 7.35))) * 0.5 * (0.05 / ew));
	if (split > 0.3) {
		float iw = max(0.16, aa);
		col = mix(col, vec3(0.12), (1.0 - smoothstep(iw * 0.5, iw, abs(abs(x) - 0.3))) * (0.16 / iw));
	}
	// A darker wash in the shallows along each bank.
	col *= mix(1.0, 0.86, smoothstep(8.2, 9.9, abs(x)) * (0.6 + 0.4 * vnoise(vec2(s * 0.2, x))));
	// Little wave marks near the viewer.
	vec2 g = vec2(x / 2.4, s / 5.0);
	vec2 f = fract(g);
	if (abs(x) < 9.4 && hash(floor(g)) > 0.62 && f.x > 0.2 && f.x < 0.8) {
		float d = abs(f.y - 0.5 - 0.1 * sin(f.x * 3.14159));
		col = mix(col, vec3(0.6, 0.62, 0.66), (1.0 - smoothstep(0.012, 0.03, d)) * 0.55 * (1.0 - smoothstep(40.0, 110.0, dist)));
	}
	ALBEDO = mist(paper_at(wp, dist) * col, dist, 1.0);
}
"""

## Any solid thing: flat ink tone, a little lighter on top (dry brush), brush variation in world space.
const INK_WASH := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 ink : source_color = vec3(0.2);
uniform float top = 0.3;
uniform float mist_amt = 1.0;
""" + INK_LIB + """
varying vec3 wp;
varying vec3 wn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = MODEL_NORMAL_MATRIX * NORMAL;
}
void fragment() {
	float dist = length(wp - CAMERA_POSITION_WORLD);
	vec3 c = ink;
	c = mix(c, mix(c, vec3(1.0), 0.5), smoothstep(0.35, 0.95, normalize(wn).y) * top);
	c *= 0.88 + 0.24 * vnoise(wp.xz * 1.3 + wp.y * 2.1);
	ALBEDO = mist(paper_at(wp, dist) * c, dist, mist_amt);
}
"""

## Mountains and canyon walls: dark at the crest, dissolving into mist at the foot (UV.y = height 0..1).
const INK_RIDGE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float ink = 0.4;
""" + INK_LIB + """
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float h = pow(smoothstep(0.0, 0.9, UV.y), 1.4);
	float tex = 0.75 + 0.5 * vnoise(vec2(wp.x * 0.11 + wp.z * 0.07, wp.y * 0.03));
	ALBEDO = paper_at(wp, dist) * vec3(1.0 - ink * h * tex);
}
"""

## Fish. The mesh runs along Z (head at -half_len); UV = (around the body 0..1
## with 0.25 = the back, along the body 0..1), UV.x > 1.5 marks fins. The body
## and tail sway in the vertex shader: `phase` is driven by the game for the
## player (faster with speed); traffic uses TIME.
const INK_FISH := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 body : source_color = vec3(0.3);
uniform vec3 patch : source_color = vec3(0.1);
uniform float patches = 0.0;      // 1 = koi pattern (patch colour blobs on the back), 0 = darker back
uniform float bright = 1.0;       // > 1 lifts the body above the paper tone (a white koi)
uniform float half_len = 2.2;
uniform float phase = 0.0;
uniform float self_rate = 4.0;    // sway speed from TIME (0 for the player)
uniform float amp = 0.2;
uniform float seed = 0.0;
""" + INK_LIB + """
varying vec3 wp;
varying vec3 wn;
void vertex() {
	float t = phase + TIME * self_rate + seed * 1.7;
	float w = smoothstep(-0.9, 1.0, VERTEX.z / half_len);
	VERTEX.x += sin(VERTEX.z * (2.6 / half_len) - t) * amp * (0.1 + 0.9 * w * w);
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = MODEL_NORMAL_MATRIX * NORMAL;
}
void fragment() {
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float up = normalize(wn).y;
	vec3 col = body * bright;
	if (UV.x > 1.5) {
		// Fins: a thin wash with rays.
		float ray = 0.82 + 0.18 * step(0.5, fract(UV.y * 9.0));
		col = mix(vec3(0.8), mix(body * bright, patch, 0.35), 0.6) * ray;
	} else {
		float s = UV.y;
		float a = abs(UV.x - 0.25);
		if (patches > 0.5) {
			float n = vnoise(vec2(s * 7.0 + seed * 3.0, UV.x * 9.0)) - 0.5;
			// Kohaku: a red cap and two islands of red on the back, each off to one side.
			float cap = 1.0 - smoothstep(0.09, 0.13, s + n * 0.05);
			float b1 = smoothstep(0.24, 0.29, s + n * 0.12) * (1.0 - smoothstep(0.42, 0.48, s + n * 0.12));
			float b2 = smoothstep(0.58, 0.63, s - n * 0.1) * (1.0 - smoothstep(0.76, 0.82, s - n * 0.1));
			float a1 = abs(UV.x - 0.21);
			float a2 = abs(UV.x - 0.30);
			float m1 = 1.0 - smoothstep(0.10, 0.15, a1 + n * 0.08);
			float m2 = 1.0 - smoothstep(0.09, 0.14, a2 + n * 0.08);
			col = mix(col, patch, max(cap * (1.0 - smoothstep(0.16, 0.22, a)), max(b1 * m1, b2 * m2)));
		} else {
			col = mix(col, patch, (1.0 - smoothstep(0.06, 0.2, a)) * 0.75);
			col *= 0.9 + 0.2 * step(0.5, fract(s * 22.0 + UV.x * 16.0));      // a hint of scales
		}
		// Seen from above the flanks turn away: that is the ink outline.
		col = mix(vec3(0.07), col, smoothstep(0.22, 0.55, up));
	}
	ALBEDO = mist(paper_at(wp, dist) * col, dist, 0.85);
}
"""
