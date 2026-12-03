class_name Mats
extends RefCounted
## Every material of the world, made once in code (no texture files): noise-driven albedo,
## roughness and normal maps, triplanar in world space so boxes of any size share one scale.

static var _m := {}

static func noise_tex(seed: int, freq: float, normal := false, size := 512, octaves := 5, kind := FastNoiseLite.TYPE_SIMPLEX_SMOOTH) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.noise_type = kind
	n.frequency = freq
	n.fractal_octaves = octaves
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.noise = n
	if normal:
		t.as_normal_map = true
		t.bump_strength = 6.0
	return t

static func grad_tex(seed: int, freq: float, a: Color, b: Color, size := 512, kind := FastNoiseLite.TYPE_SIMPLEX_SMOOTH, stretch := Vector2.ONE) -> NoiseTexture2D:
	var t := noise_tex(seed, freq, false, size, 5, kind)
	var g := Gradient.new()
	g.set_color(0, a)
	g.set_color(1, b)
	t.color_ramp = g
	if stretch != Vector2.ONE:
		(t.noise as FastNoiseLite).domain_warp_enabled = false
		t.width = int(size * stretch.x)
		t.height = int(size * stretch.y)
	return t

static func make(name: String, a: Color, b: Color, rough := 0.85, freq := 0.02, scale := 0.25, metal := 0.0, seed := 1) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = grad_tex(seed, freq, a, b)
	m.roughness = rough
	m.metallic = metal
	m.normal_enabled = true
	m.normal_texture = noise_tex(seed + 50, freq * 2.0, true)
	m.normal_scale = 0.6
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_m[name] = m
	return m

static func get_mat(name: String) -> Material:
	if _m.is_empty(): _build()
	return _m.get(name, _m["concrete"])

static func _build() -> void:
	make("concrete", Color(0.32, 0.31, 0.3), Color(0.5, 0.49, 0.46), 0.92, 0.03, 0.3, 0.0, 3)
	make("concrete_dark", Color(0.16, 0.16, 0.16), Color(0.3, 0.29, 0.27), 0.95, 0.04, 0.3, 0.0, 4)
	make("wood", Color(0.2, 0.13, 0.08), Color(0.36, 0.24, 0.15), 0.8, 0.05, 0.6, 0.0, 5)
	make("wood_old", Color(0.17, 0.14, 0.11), Color(0.32, 0.28, 0.22), 0.9, 0.06, 0.5, 0.0, 6)
	make("wallpaper", Color(0.34, 0.3, 0.24), Color(0.5, 0.45, 0.35), 0.9, 0.08, 0.5, 0.0, 7)
	make("wallpaper2", Color(0.22, 0.26, 0.24), Color(0.37, 0.4, 0.35), 0.9, 0.08, 0.5, 0.0, 8)
	make("plaster", Color(0.42, 0.4, 0.36), Color(0.6, 0.57, 0.5), 0.9, 0.05, 0.4, 0.0, 9)
	make("tile", Color(0.4, 0.42, 0.42), Color(0.62, 0.64, 0.62), 0.45, 0.2, 1.0, 0.0, 10)
	make("metal", Color(0.3, 0.31, 0.32), Color(0.46, 0.47, 0.48), 0.55, 0.05, 0.4, 0.75, 11)
	make("rust", Color(0.25, 0.12, 0.06), Color(0.45, 0.28, 0.16), 0.85, 0.06, 0.4, 0.35, 12)
	make("roof", Color(0.12, 0.11, 0.11), Color(0.22, 0.2, 0.19), 0.85, 0.08, 0.6, 0.0, 13)
	make("fabric", Color(0.2, 0.17, 0.16), Color(0.33, 0.27, 0.24), 0.95, 0.1, 1.0, 0.0, 14)
	make("fabric2", Color(0.12, 0.15, 0.2), Color(0.22, 0.26, 0.32), 0.95, 0.1, 1.0, 0.0, 15)
	make("mattress", Color(0.45, 0.42, 0.36), Color(0.6, 0.56, 0.46), 0.95, 0.08, 0.8, 0.0, 16)
	make("asphalt_lot", Color(0.1, 0.1, 0.1), Color(0.2, 0.2, 0.19), 0.9, 0.08, 0.5, 0.0, 17)
	make("dirt", Color(0.13, 0.1, 0.07), Color(0.26, 0.2, 0.14), 0.97, 0.05, 0.3, 0.0, 18)
	make("bark", Color(0.09, 0.07, 0.05), Color(0.22, 0.17, 0.12), 0.95, 0.12, 0.8, 0.0, 19)
	make("rock", Color(0.2, 0.2, 0.19), Color(0.38, 0.37, 0.35), 0.9, 0.05, 0.5, 0.0, 20)
	make("painted_red", Color(0.35, 0.06, 0.05), Color(0.5, 0.12, 0.08), 0.6, 0.05, 0.5, 0.2, 21)
	make("painted_yellow", Color(0.55, 0.42, 0.08), Color(0.7, 0.55, 0.15), 0.6, 0.05, 0.5, 0.1, 22)
	make("painted_white", Color(0.55, 0.55, 0.52), Color(0.72, 0.72, 0.68), 0.7, 0.05, 0.5, 0.0, 23)
	make("paper", Color(0.62, 0.58, 0.48), Color(0.78, 0.74, 0.62), 0.95, 0.3, 2.0, 0.0, 24)
	make("black_plastic", Color(0.04, 0.04, 0.04), Color(0.09, 0.09, 0.09), 0.5, 0.1, 1.0, 0.0, 25)
	make("rubber", Color(0.03, 0.03, 0.03), Color(0.07, 0.07, 0.07), 0.9, 0.1, 1.0, 0.0, 26)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.12, 0.15, 0.16, 0.35)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.08
	glass.metallic = 0.3
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	_m["glass"] = glass
	var dirty_glass := glass.duplicate() as StandardMaterial3D
	dirty_glass.albedo_color = Color(0.2, 0.2, 0.17, 0.6)
	dirty_glass.roughness = 0.5
	_m["glass_dirty"] = dirty_glass
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.0, 0.0, 0.0)
	black.roughness = 1.0
	_m["void"] = black
	var foliage := StandardMaterial3D.new()
	foliage.albedo_texture = grad_tex(30, 0.08, Color(0.02, 0.05, 0.03), Color(0.07, 0.12, 0.06))
	foliage.roughness = 0.95
	foliage.uv1_triplanar = true
	foliage.uv1_world_triplanar = true
	foliage.uv1_scale = Vector3.ONE * 0.6
	foliage.cull_mode = BaseMaterial3D.CULL_DISABLED
	foliage.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	_m["foliage"] = foliage
	var dead := foliage.duplicate() as StandardMaterial3D
	dead.albedo_texture = grad_tex(31, 0.08, Color(0.06, 0.05, 0.03), Color(0.14, 0.11, 0.07))
	_m["foliage_dead"] = dead
	var bush := foliage.duplicate() as StandardMaterial3D
	bush.albedo_texture = grad_tex(32, 0.1, Color(0.03, 0.05, 0.025), Color(0.09, 0.11, 0.05))
	_m["bush"] = bush
	var grass := StandardMaterial3D.new()
	grass.vertex_color_use_as_albedo = true
	grass.albedo_color = Color(0.09, 0.12, 0.06)
	grass.roughness = 1.0
	grass.cull_mode = BaseMaterial3D.CULL_DISABLED
	grass.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	_m["grass"] = grass

static func emissive(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m

## The ground: grass, dirt and fallen leaves blended by world-space noise.
static func ground_shader() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_lambert_wrap;
uniform sampler2D n1 : repeat_enable, filter_linear_mipmap;
uniform sampler2D n2 : repeat_enable, filter_linear_mipmap;
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float big = texture(n1, wp.xz * 0.012).r;
	float mid = texture(n2, wp.xz * 0.07).r;
	float fine = texture(n2, wp.xz * 0.45).r;
	vec3 grass = mix(vec3(0.035, 0.05, 0.025), vec3(0.075, 0.09, 0.04), fine);
	vec3 dirt = mix(vec3(0.07, 0.055, 0.04), vec3(0.14, 0.11, 0.075), fine);
	vec3 leaves = mix(vec3(0.09, 0.05, 0.025), vec3(0.17, 0.1, 0.045), mid);
	float d = smoothstep(0.45, 0.62, big + (mid - 0.5) * 0.35);
	float l = smoothstep(0.55, 0.7, mid + (big - 0.5) * 0.3);
	vec3 c = mix(grass, dirt, d);
	c = mix(c, leaves, l * 0.8);
	c *= (0.8 + fine * 0.4) * 1.45;
	ALBEDO = c;
	ROUGHNESS = 0.96;
	NORMAL_MAP = texture(nrm, wp.xz * 0.25).rgb;
	NORMAL_MAP_DEPTH = 0.9;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("n1", noise_tex(41, 0.01, false, 512))
	m.set_shader_parameter("n2", noise_tex(42, 0.03, false, 512))
	m.set_shader_parameter("nrm", noise_tex(43, 0.05, true, 512))
	return m

## Asphalt with cracks, worn edge lines and a dashed centre line (uv.x across, uv.y along in metres).
static func road_shader() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform sampler2D n1 : repeat_enable, filter_linear_mipmap;
uniform sampler2D n2 : repeat_enable, filter_linear_mipmap;
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform float half_w = 3.75;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float x = UV.x;      // metres from the centre line
	float y = UV.y;      // metres along the road
	float g = texture(n1, wp.xz * 0.05).r;
	float f = texture(n2, wp.xz * 0.6).r;
	vec3 c = mix(vec3(0.045), vec3(0.085), f) * (0.85 + g * 0.3);
	float crack = smoothstep(0.495, 0.5, texture(n2, wp.xz * 0.11).r) * smoothstep(0.505, 0.5, texture(n2, wp.xz * 0.11).r);
	c *= 1.0 - crack * 0.6;
	float wear = smoothstep(0.3, 0.7, texture(n1, vec2(y * 0.03, x * 0.2)).r);
	float dash = step(fract(y / 9.0), 0.45) * (1.0 - smoothstep(0.07, 0.1, abs(x)));
	float edge = (1.0 - smoothstep(0.06, 0.09, abs(abs(x) - (half_w - 0.35))));
	vec3 yellow = vec3(0.5, 0.38, 0.08);
	vec3 white = vec3(0.55);
	c = mix(c, yellow, dash * 0.85 * wear);
	c = mix(c, white, edge * 0.7 * wear);
	float shoulder = smoothstep(half_w - 0.1, half_w + 0.2, abs(x));
	c = mix(c, vec3(0.1, 0.09, 0.075) * (0.7 + f * 0.6), shoulder);
	ALBEDO = c;
	ROUGHNESS = mix(0.82, 0.95, shoulder) - g * 0.15;
	NORMAL_MAP = texture(nrm, wp.xz * 0.3).rgb;
	NORMAL_MAP_DEPTH = 0.6;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("n1", noise_tex(51, 0.02, false, 512))
	m.set_shader_parameter("n2", noise_tex(52, 0.04, false, 512, 4, FastNoiseLite.TYPE_CELLULAR))
	m.set_shader_parameter("nrm", noise_tex(53, 0.06, true, 512))
	return m

## Pale, dirty, featureless skin for the Wanderer.
static func creature_skin() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_lambert_wrap;
uniform sampler2D n1 : repeat_enable, filter_linear_mipmap;
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform float fade = 1.0;
void fragment() {
	vec2 uv = UV * vec2(3.0, 6.0);
	float m = texture(n1, uv * 0.4).r;
	float fine = texture(n1, uv * 3.0).r;
	vec3 pale = vec3(0.62, 0.6, 0.55);
	vec3 bruise = vec3(0.36, 0.33, 0.33);
	vec3 dirt = vec3(0.16, 0.13, 0.1);
	vec3 c = mix(pale, bruise, smoothstep(0.45, 0.75, m));
	float low = clamp(1.0 - UV2.x * 3.0, 0.0, 1.0);
	c = mix(c, dirt, clamp(low * 0.8 + smoothstep(0.6, 0.8, fine) * 0.4, 0.0, 0.85));
	ALBEDO = c * 0.8;
	ROUGHNESS = 0.55 + fine * 0.3;
	SSS_STRENGTH = 0.3;
	NORMAL_MAP = texture(nrm, uv).rgb;
	NORMAL_MAP_DEPTH = 1.2;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA = step(texture(n1, uv * 1.7).r * 0.98, fade);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("n1", noise_tex(61, 0.05, false, 256))
	m.set_shader_parameter("nrm", noise_tex(62, 0.08, true, 256))
	return m
