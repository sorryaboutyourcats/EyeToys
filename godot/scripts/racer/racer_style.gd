class_name RacerStyle
extends RefCounted
## One of Lane Racer's three looks. Builders ask it for materials by role
## (lit paint, emissive, glass, building, road...) and never touch shaders
## directly, so switching style = make a new RacerStyle and rebuild the visuals.
##   cel  : toon bands, flat colours, ink outlines that fade with distance.
##   ps1  : low-poly, pixel textures, vertex lighting, fog, banding. VR-safe:
##          full resolution, no vertex snapping, no affine warp.
##   rain : wet asphalt that reflects the emissive parts of the city, bloom,
##          halos, sparse rain.
##   ink  : level 2 (Koi River) only. Ink wash on rice paper, no post pass:
##          every material is paper x ink with world-space grain and mist.
##   meadow: level 3 (cats mowing catnip) only. Flat faceted colours in late
##          afternoon light, a peach sky with clouds, no post pass. Its colours
##          come from the level's `palette` (RacerLevel), set in `palette`
##          before the style is made.

const STYLES := ["cel", "ps1", "rain"]
const NAMES := {"cel": "CEL", "ps1": "PS1", "rain": "RAIN"}
const LIGHT := Vector3(-0.45, 0.85, 0.3)
const PAPER := Color(0.78, 0.75, 0.67)     # ink look: the paper tone (toned down so it does not glare in the headset)
## Environment properties a style may change; the game saves and restores them.
const ENV_PROPS := ["background_mode", "background_color", "sky", "sky_rotation", "ambient_light_source",
	"ambient_light_color", "ambient_light_energy", "tonemap_mode", "glow_enabled", "glow_intensity",
	"glow_bloom", "glow_hdr_threshold", "glow_blend_mode", "fog_enabled", "fog_light_color", "fog_density",
	"fog_sky_affect"]

## Level 3's defaults; the level definition overrides any of them.
const MEADOW := {
	"sky_top": Color(0.4, 0.55, 0.85), "sky_hor": Color(1.0, 0.85, 0.66), "cloud_lit": Color(1.0, 0.92, 0.8), "cloud_shade": Color(0.86, 0.68, 0.64),
	"cloud_scale": 0.45, "cloud_cover": 0.66, "cloud_soft": 0.06,
	"grass": [Color(0.33, 0.4, 0.2), Color(0.37, 0.44, 0.22)],
	"nips": [Color(0.36, 0.56, 0.36), Color(0.3, 0.52, 0.46)], "flowers": [Color(0.56, 0.68, 0.42), Color(0.5, 0.68, 0.56)],
	"rim": Color(0.2, 0.13, 0.0), "bed": 0.6, "zoom": Color(0.9, 0.86, 0.6),
	"swath": [Color(0.6, 0.46, 0.32), Color(0.66, 0.51, 0.35)], "cue": Color(0.3, 1.0, 0.45),
	"baby": Color(0.7, 0.92, 0.4), "baby_tip": Color(1.0, 0.62, 0.78), "baby_bed": Color(0.42, 0.52, 0.2),
	"water": [Color(0.3, 0.5, 0.68), Color(0.36, 0.56, 0.72)], "foam": Color(0.9, 0.93, 0.95),
	"tint": Vector3(1.1, 0.98, 0.84), "amb": 0.6, "sun": 0.55, "fog": Vector2(90.0, 650.0), "blade_fade": Vector2(40.0, 60.0),
}

static var _shaders := {}
static var palette := {}                   # the current level's palette (meadow look)
static var _texs := {}
static var _font: Font

var id := "cel"
var fog_col := Color(0.16, 0.07, 0.3)
var halos := false
var cache := {}                            # for builders: reusable geometry made with this style's materials
var _mats := {}
var _mirrors := {}                         # Material -> mirrored-copy Material (rain)
var _lit_shader_mats: Array[ShaderMaterial] = []
var _halo_mat: Material
var _halo_mesh: QuadMesh


static func next_id(cur: String) -> String:
	return STYLES[(STYLES.find(cur) + 1) % STYLES.size()]


func _init(p_id: String) -> void:
	id = p_id if (p_id in STYLES or p_id == "ink" or p_id == "meadow") else "cel"
	match id:
		"ink": fog_col = PAPER
		"meadow":
			fog_col = pal("sky_hor")
			MowCat.reset({"tint": pal("tint"), "amb": pal("amb"), "sun": pal("sun"), "fog_col": fog_col, "fog_range": pal("fog")})
		"cel": fog_col = Color(0.16, 0.07, 0.3)
		"ps1": fog_col = Color(0.09, 0.06, 0.2)
		_: fog_col = Color(0.05, 0.03, 0.09)
	halos = id == "rain"
	if _font == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["Inter", "Arial Black", "Impact", "Arial", "sans-serif"])
		sf.font_weight = 800
		_font = sf


## A colour or number of the meadow look: the level's palette, else the default.
static func pal(key: String) -> Variant:
	return palette.get(key, MEADOW[key])


# ---------------------------------------------------------------- environment

func apply_environment(env: Environment) -> void:
	env.sky = null
	env.sky_rotation = Vector3.ZERO
	env.background_mode = Environment.BG_COLOR
	env.background_color = fog_col
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.8)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = false
	env.fog_enabled = false
	match id:
		"ink":
			env.background_color = PAPER
		"meadow":
			var sky := Sky.new()
			sky.sky_material = _sm("MEADOW_SKY", {"top": pal("sky_top"), "hor": pal("sky_hor"), "c_lit": pal("cloud_lit"), "c_shade": pal("cloud_shade"),
				"scale": pal("cloud_scale"), "cover": pal("cloud_cover"), "soft": pal("cloud_soft")})
			sky.radiance_size = Sky.RADIANCE_SIZE_32
			env.sky = sky
			env.background_mode = Environment.BG_SKY
			env.ambient_light_color = Color(1, 1, 1)
			env.ambient_light_energy = 1.0
		"cel":
			var sky := Sky.new()
			sky.sky_material = _sm("CEL_SKY", {"fog_color": fog_col})
			sky.radiance_size = Sky.RADIANCE_SIZE_32
			env.sky = sky
			env.background_mode = Environment.BG_SKY
		"rain":
			var sky := Sky.new()
			var sm := ProceduralSkyMaterial.new()
			sm.sky_top_color = Color(0.025, 0.025, 0.06)
			sm.sky_horizon_color = Color(0.32, 0.11, 0.34)
			sm.sky_curve = 0.10
			sm.ground_bottom_color = Color(0.01, 0.01, 0.025)
			sm.ground_horizon_color = Color(0.12, 0.06, 0.17)
			sm.sun_angle_max = 0.0
			sky.sky_material = sm
			sky.radiance_size = Sky.RADIANCE_SIZE_64
			env.sky = sky
			env.background_mode = Environment.BG_SKY
			env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
			env.ambient_light_energy = 1.35
			env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
			env.glow_enabled = true
			env.glow_intensity = 0.35
			env.glow_bloom = 0.0
			env.glow_hdr_threshold = 1.35
			env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
			env.fog_enabled = true
			env.fog_light_color = Color(0.14, 0.09, 0.22)
			env.fog_density = 0.0028
			env.fog_sky_affect = 0.25


## Rotate the moonlight with the scrolling world (yaw = world node's rotation.y).
func set_light_yaw(yaw: float) -> void:
	var l := Basis(Vector3.UP, yaw) * LIGHT
	for m in _lit_shader_mats:
		m.set_shader_parameter("light_dir", l)
	if id == "meadow":
		MowCat.set_light(Basis(Vector3.UP, yaw) * Vector3(-0.45, 0.8, 0.5))


# ---------------------------------------------------------------- materials

static func shader(shader_name: String) -> Shader:
	if not _shaders.has(shader_name):
		var s := Shader.new()
		s.code = (RacerShaders as Script).get_script_constant_map()[shader_name]
		_shaders[shader_name] = s
	return _shaders[shader_name]


func _sm(shader_name: String, params: Dictionary, track_light := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader(shader_name)
	for k in params:
		m.set_shader_parameter(k, params[k])
	if track_light:
		_lit_shader_mats.append(m)
	return m


static func scaled(c: Color, k: float) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, c.a)


## Lit surface. gloss > 0 = car paint / glassy.
func lit(c: Color, gloss := 0.0, tex := "grain", uvs := Vector2(0.5, 0.5)) -> Material:
	var key := "L%s%.2f%s%s" % [c.to_html(), gloss, tex, uvs]
	if _mats.has(key):
		return _mats[key]
	var m: Material
	match id:
		"ink":
			m = _sm("INK_WASH", {"ink": c, "paper": PAPER})
		"meadow":
			m = MowCat.solid(c)
		"cel":
			m = _sm("CEL", {"albedo": c, "lit": 1.0, "gloss": gloss, "fog_color": fog_col}, true)
		"ps1":
			var t := tex_get(tex)
			m = _sm("PS1", {"tint": c, "tex": t, "uv_scale": uvs, "tex_res": Vector2(t.get_size()), "fog_color": fog_col}, true)
		_:
			var s := StandardMaterial3D.new()
			s.albedo_color = c
			if gloss > 0.0:
				s.metallic = 0.22
				s.roughness = 0.26
				s.emission_enabled = true
				s.emission = c
				s.emission_energy_multiplier = 0.24
			else:
				s.metallic = 0.12
				s.roughness = 0.5
			m = s
	_mats[key] = m
	return m


## Self-lit surface (lamps, signs, tail lights). In rain it glows and is reflected by the road.
func emit(c: Color, energy := 1.0) -> Material:
	var key := "E%s%.2f" % [c.to_html(), energy]
	if _mats.has(key):
		return _mats[key]
	var m: Material
	match id:
		"ink":      # an accent (vermilion, indigo): flat, and it survives the mist a little longer
			m = _sm("INK_WASH", {"ink": c, "paper": PAPER, "top": 0.0, "mist_amt": 0.6})
		"meadow":   # flat and bright (paint, cues), untinted by the afternoon light
			m = MowCat.solid(c, {"amb": 0.95 * energy, "sun": 0.1, "tint": Vector3(1, 1, 1)})
		"cel":
			m = _sm("CEL", {"albedo": c, "lit": 0.0, "fog_color": fog_col})
		"ps1":
			m = _sm("PS1", {"tint": c, "tex": tex_get("white"), "emit": 1.0, "fog_color": fog_col, "fog_amt": 0.8})
		_:
			var s := StandardMaterial3D.new()
			s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			s.albedo_color = scaled(c, 1.3 * energy)
			m = s
			if c.get_luminance() * energy > 0.12:
				var r := s.duplicate() as StandardMaterial3D
				r.cull_mode = BaseMaterial3D.CULL_DISABLED
				_mirrors[m] = r
	_mats[key] = m
	return m


func glass() -> Material:
	if id == "rain":
		if not _mats.has("glass"):
			var s := StandardMaterial3D.new()
			s.albedo_color = Color(0.02, 0.03, 0.05)
			s.metallic = 0.9
			s.roughness = 0.06
			_mats["glass"] = s
		return _mats["glass"]
	return lit(Color(0.07, 0.1, 0.2), 1.0)


## Building wall with lit windows (drawn in the shader / a pixel texture: no window geometry).
func building(i: int, far := false) -> Material:
	var key := "B%d%s" % [i % 12, far]
	if _mats.has(key):
		return _mats[key]
	var m: Material
	match id:
		"cel":
			var pal := [Color(0.16, 0.22, 0.55), Color(0.38, 0.17, 0.55), Color(0.1, 0.38, 0.5), Color(0.55, 0.2, 0.35), Color(0.24, 0.24, 0.45), Color(0.5, 0.32, 0.18)]
			var c: Color = pal[i % pal.size()]
			if far:
				c = c.lerp(fog_col, 0.35)
			m = _sm("CEL", {"albedo": c, "lit": 1.0, "windows": 1.0, "seed": float(i % 12) * 1.37, "fog_color": fog_col}, true)
		"ps1":
			m = _sm("PS1", {"tint": Color(1, 1, 1), "tex": tex_get("bld%d" % (i % 4)), "uv_scale": Vector2(0.1, 0.1), "tex_res": Vector2(32, 32),
				"fog_color": fog_col, "fog_amt": 0.85 if far else 1.0, "emit": 0.5 if far else 0.0}, true)
		_:
			var pal2 := [Color(0.17, 0.19, 0.28), Color(0.24, 0.17, 0.28), Color(0.14, 0.21, 0.25), Color(0.22, 0.2, 0.2)]
			var p := {"albedo": pal2[i % pal2.size()], "seed": float(i % 12) * 1.37, "glow": 1.15 if far else 1.55}
			m = _sm("RAIN_BUILDING", p, true)
			if not far:
				# Reflection: windows only (walls black), so the road mirrors just the lights.
				var r := _sm("RAIN_BUILDING", p)
				r.set_shader_parameter("wall", 0.0)
				_mirrors[m] = r
	_mats[key] = m
	return m


func road() -> Material:
	if not _mats.has("road"):
		match id:
			"ink": _mats["road"] = _sm("INK_WATER", {"paper": PAPER})
			"cel": _mats["road"] = _sm("CEL_ROAD", {"fog_color": fog_col})
			"ps1": _mats["road"] = _sm("PS1", {"road": 1.0, "tex": tex_get("white"), "fog_color": fog_col}, true)
			_:
				var m := _sm("RAIN_ROAD", {})
				m.render_priority = -5
				_mats["road"] = m
	return _mats["road"]


func walk() -> Material:
	if not _mats.has("walk"):
		match id:
			"ink": _mats["walk"] = _sm("INK_WASH", {"ink": Color(0.74, 0.74, 0.72), "paper": PAPER, "top": 0.0})
			"cel": _mats["walk"] = lit(Color(0.42, 0.4, 0.5))
			"ps1": _mats["walk"] = lit(Color(1, 1, 1), 0.0, "walk", Vector2(1, 1))
			_:
				var s := StandardMaterial3D.new()
				s.albedo_color = Color(0.09, 0.09, 0.11)
				s.roughness = 0.28
				s.metallic = 0.3
				_mats["walk"] = s
	return _mats["walk"]


func ground() -> Material:
	if id == "ink":
		if not _mats.has("ground"):
			_mats["ground"] = _sm("INK_WASH", {"ink": Color(0.9, 0.9, 0.88), "paper": PAPER, "top": 0.0})
		return _mats["ground"]
	return lit(Color(0.05, 0.05, 0.09))


func curb() -> Material:
	if id == "ink":
		return lit(Color(0.1, 0.1, 0.11))      # the shoreline: one dark stroke
	return lit(Color(0.6, 0.6, 0.68) if id != "rain" else Color(0.16, 0.16, 0.18))


## Ink look: mountains / canyon walls that fade into mist at the foot (mesh UV.y = height 0..1).
func ridge(ink: float) -> Material:
	var key := "ridge%.2f" % ink
	if not _mats.has(key):
		_mats[key] = _sm("INK_RIDGE", {"ink": ink, "paper": PAPER})
	return _mats[key]


## Ink look: a fish. `patches` = koi pattern; `unique` = its own material (the
## player's, whose sway phase the game drives).
func fish(body: Color, patch: Color, half_len: float, o := {}) -> ShaderMaterial:
	var key := "fish%s%s%.2f%s" % [body.to_html(), patch.to_html(), half_len, o]
	if _mats.has(key) and not o.get("unique", false):
		return _mats[key]
	var m := _sm("INK_FISH", {"body": body, "patch": patch, "half_len": half_len, "paper": PAPER,
		"patches": o.get("patches", 0.0), "bright": o.get("bright", 1.0), "amp": o.get("amp", 0.2),
		"self_rate": o.get("rate", 4.0), "seed": o.get("seed", 0.0)})
	if not o.get("unique", false):
		_mats[key] = m
	return m


## Meadow look: the special surfaces. "ground", "bed" (a lane's catnip bed, with
## the mowed swaths), "catnip" (the clumps), "water", "shadow".
func meadow(kind: String, params := {}) -> ShaderMaterial:
	var key := "M%s%s" % [kind, params]
	if _mats.has(key):
		return _mats[key]
	var p := {"fog_col": fog_col, "fog_range": pal("fog")}
	var sw: Array = pal("swath")
	var nips: Array = pal("nips")
	var grass: Array = pal("grass")
	match kind:
		"ground":
			p.merge({"c1": grass[0], "c2": grass[1]})
		"bed":
			var beds: Array[Color] = []
			for n: Color in nips:
				var b: Color = (grass[0] as Color).lerp(n, 0.3) * float(pal("bed"))
				b.a = 1.0
				beds.append(b)
			p.merge({"bed_a": beds[0], "bed_b": beds[1], "sw1": sw[0], "sw2": sw[1], "cue": pal("cue"), "baby_bed": pal("baby_bed")})
		"catnip":
			p.merge({"rim": pal("rim"), "zoom_col": pal("zoom"), "fade": pal("blade_fade"), "baby": pal("baby"), "baby_tip": pal("baby_tip")})
		"water":
			var w: Array = pal("water")
			p.merge({"c_a": w[0], "c_b": w[1], "c_foam": pal("foam")})
		"shadow":
			p = {}
	p.merge(params, true)
	var m := _sm("MEADOW_" + kind.to_upper(), p)
	_mats[key] = m
	return m


func road_paint() -> Material:
	return lit(Color(0.85, 0.85, 0.8) if id != "rain" else Color(0.32, 0.32, 0.34))


## Additive glow plane (underglow, headlight throw, lane marker).
func add(c: Color, tex := "radial") -> StandardMaterial3D:
	var key := "A%s%s" % [c.to_html(), tex]
	if _mats.has(key):
		return _mats[key]
	var s := StandardMaterial3D.new()
	s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	s.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	s.albedo_color = c
	if tex != "":
		s.albedo_texture = tex_get(tex)
	s.cull_mode = BaseMaterial3D.CULL_DISABLED
	s.disable_fog = true
	_mats[key] = s
	return s


## Vertex-coloured ribbons the game rebuilds every frame: "trail" (the car's light
## trail) and "picker" (the lane-picking zone painted on the road).
func ribbon(kind: String) -> StandardMaterial3D:
	var key := "R" + kind
	if _mats.has(key):
		return _mats[key]
	var s := StandardMaterial3D.new()
	s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	s.vertex_color_use_as_albedo = true
	s.cull_mode = BaseMaterial3D.CULL_DISABLED
	s.disable_fog = true
	s.render_priority = 10
	if id == "rain":
		s.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		s.albedo_color = Color(2.4, 2.4, 2.4) if kind == "trail" else Color(1.3, 1.3, 1.3)
	_mats[key] = s
	return s


## How the lane-pick pads are painted: [your lane fill, bar, hovered lane fill, bar, other lanes fill, bar].
func pick_colors() -> Array[Color]:
	if id == "ink":      # indigo washes; vermilion for the lane you are looking at
		return [Color(0.16, 0.24, 0.6, 0.5), Color(0.1, 0.16, 0.5, 0.95), Color(0.8, 0.22, 0.12, 0.4), Color(0.75, 0.16, 0.1, 0.95),
			Color(0.2, 0.28, 0.6, 0.16), Color(0.16, 0.24, 0.55, 0.6)]
	if id == "meadow":   # stronger: the pads float over pale catnip in daylight
		return [Color(0.2, 0.95, 1.0, 0.6), Color(0.3, 1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0, 0.55), Color(1.0, 1.0, 1.0, 1.0),
			Color(0.2, 0.95, 1.0, 0.24), Color(0.25, 1.0, 1.0, 0.85)]
	return [Color(0.2, 0.9, 1.0, 0.38), Color(0.35, 1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0, 0.3), Color(1.0, 1.0, 1.0, 0.95),
		Color(0.2, 0.9, 1.0, 0.12), Color(0.2, 0.9, 1.0, 0.55)]


## The trail behind the player. Cars: two ribbons of light at tail-light height,
## facing the viewer. Ink: a V-shaped wake lying on the water.
func trail_spec() -> Dictionary:
	if id == "meadow":      # no trail: the mowed swath is the trail
		return {"offsets": [], "height": 0.0, "flat": true, "spread": 0.0, "w0": 0.0, "w1": 0.0, "time": 0.1, "max": 1.0, "alpha": 0.0}
	if id == "ink":
		return {"offsets": [-0.55, 0.55], "height": 0.05, "flat": true, "spread": 1.5, "w0": 0.14, "w1": 0.05, "time": 0.22, "max": 6.0, "alpha": 0.7}
	return {"offsets": [-0.63, 0.63], "height": 0.72, "flat": false, "spread": 0.0, "w0": 0.1, "w1": 0.02, "time": 0.12, "max": 3.0, "alpha": 0.9}


## A trail painted on the ground wherever the player has been (ink look), or {} for none:
## kept for `len` metres behind, fading over the last `fade`.
func paint_spec() -> Dictionary:
	if id == "ink":
		return {"len": 150.0, "fade": 60.0, "step": 1.6, "w": 0.3, "y": 0.045, "color": Color(0.1, 0.1, 0.15, 0.78)}
	return {}


## The recharge ring of the leap (ink look) or the boost (meadow look) (its own material; the game sets `fill` 0..1).
func cool_ring() -> ShaderMaterial:
	if id == "meadow":      # cream while it fills, gold when ready
		return _sm("INK_COOL", {"ink": Color(0.96, 0.92, 0.78), "ready": Color(1.0, 0.78, 0.25)})
	return _sm("INK_COOL", {})


## Light-trail colours [at the car, at the far end].
func trail_colors() -> Array[Color]:
	match id:
		"ink": return [Color(0.2, 0.22, 0.3), Color(0.45, 0.47, 0.55)]
		"cel": return [Color(1.0, 0.3, 0.6), Color(0.55, 0.25, 1.0)]
		"ps1": return [Color(1.0, 0.15, 0.1), Color(0.85, 0.0, 0.35)]
		_: return [Color(1.0, 0.1, 0.25), Color(0.35, 0.2, 1.0)]


func halo_material() -> Material:
	if _halo_mat == null:
		var s := StandardMaterial3D.new()
		s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		s.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		s.albedo_color = Color(0.55, 0.55, 0.55, 1.0)
		s.albedo_texture = tex_get("radial")
		s.vertex_color_use_as_albedo = true
		s.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		s.billboard_keep_scale = true
		s.disable_fog = true
		_halo_mat = s
	return _halo_mat


func halo_mesh() -> QuadMesh:
	if _halo_mesh == null:
		_halo_mesh = QuadMesh.new()
		_halo_mesh.size = Vector2(1, 1)
	return _halo_mesh


func reflects(m: Material) -> bool:
	return _mirrors.has(m)


func mirror_of(m: Material) -> Material:
	return _mirrors[m]


# ---------------------------------------------------------------- text

func label(text: String, h: float, col: Color, outline := false) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = _font
	if id == "ps1":
		# Few, fat pixels.
		l.font_size = 20
		l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		l.visibility_range_end = 170.0
	else:
		l.font_size = 96
		l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		l.visibility_range_end = 300.0
	l.pixel_size = h / l.font_size
	l.modulate = scaled(col, 1.5) if id == "rain" else col
	l.outline_size = 0
	if outline:
		l.outline_size = 16 if id != "ps1" else 4
		l.outline_modulate = Color(0.05, 0.02, 0.12)
	l.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	l.shaded = false
	l.double_sided = false
	return l


# ---------------------------------------------------------------- textures

static func tex_get(tex_name: String) -> Texture2D:
	if _texs.has(tex_name):
		return _texs[tex_name]
	var r := RandomNumberGenerator.new()
	r.seed = hash(tex_name)
	var img: Image
	if tex_name == "beam":
		img = Image.create(32, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 32:
				var u := (x + 0.5) / 32.0 * 2.0 - 1.0
				var v := (y + 0.5) / 64.0
				var spread := lerpf(1.0, 0.55, v)
				img.set_pixel(x, y, Color(1, 1, 1, pow(v, 1.6) * clampf(1.0 - pow(absf(u) / spread, 2.0), 0.0, 1.0)))
	elif tex_name == "radial":
		img = Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
				var a := clampf(1.0 - d, 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, a * a * 0.45 + (0.55 * clampf(1.0 - d / 0.18, 0.0, 1.0))))
	elif tex_name == "white":
		img = Image.create(2, 2, false, Image.FORMAT_RGB8)
		img.fill(Color(1, 1, 1))
	elif tex_name == "grain":
		img = Image.create(16, 16, false, Image.FORMAT_RGB8)
		for y in 16:
			for x in 16:
				var v := r.randf_range(0.82, 1.0)
				img.set_pixel(x, y, Color(v, v, v))
	elif tex_name == "walk":
		img = Image.create(16, 16, false, Image.FORMAT_RGB8)
		for y in 16:
			for x in 16:
				var v := r.randf_range(0.42, 0.52)
				if x == 0 or y == 0:
					v = 0.25
				img.set_pixel(x, y, Color(v, v, v * 1.08))
	else:   # "bld0".."bld3": wall with a 4 x 3 grid of windows
		var idx := int(tex_name.substr(3))
		var walls := [Color(0.34, 0.2, 0.2), Color(0.25, 0.27, 0.34), Color(0.16, 0.24, 0.32), Color(0.32, 0.28, 0.2)]
		var wall: Color = walls[idx % 4]
		img = Image.create(32, 32, false, Image.FORMAT_RGB8)
		for y in 32:
			for x in 32:
				img.set_pixel(x, y, scaled(wall, 0.6 if y % 10 == 9 else r.randf_range(0.8, 1.05)))
		for wy in 3:
			for wxi in 4:
				var on := r.randf() > 0.5
				var wc := Color(0.07, 0.08, 0.14)
				if on:
					wc = Color(1.0, 0.85, 0.45) if r.randf() > 0.25 else Color(0.5, 0.85, 1.0)
				for py in 5:
					for px in 5:
						img.set_pixel(wxi * 8 + 2 + px, wy * 10 + 2 + py, scaled(wc, 0.7) if (on and py > 2 and r.randf() > 0.6) else wc)
	var t := ImageTexture.create_from_image(img)
	_texs[tex_name] = t
	return t
