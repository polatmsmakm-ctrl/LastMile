class_name World
extends Node3D
## The map, built in code from a seed (identical on every phone of a session):
## the forest road, the abandoned house, the gas station, the forest, the underground tunnel and
## the road barrier — plus the creature's navigation graph, item spots, doors and hiding places.

signal built

# ---- layout (metres; the road runs along Z, the car drives toward -Z) ----
const ROAD_START_Z := 1080.0
const ROAD_END_Z := -500.0
const ROAD_HALF := 3.75
const X0 := -160.0
const X1 := 160.0
const Z0 := -520.0
const Z1 := 1140.0
const CELL := 5.0
const BREAK_Z := 70.0
const BARRIER_Z := -330.0
const ESCAPE_Z := -385.0
const CAR_START := Vector3(1.9, 0.0, 1030.0)
const HOUSE_RECT := Rect2(34, -26, 16, 12)      # x, z, w, d
const SHOP_RECT := Rect2(-41, -145, 14, 10)
const SHOP_WS_RECT := Rect2(-41, -156, 10, 11)
const CANOPY_RECT := Rect2(-20, -147, 10, 14)
const LOT_RECT := Rect2(-47, -162, 41, 38)
const TUNNEL_Y := -6.0
const TUNNEL_X := 40.0
const RAMP_A := Rect2(37.0, -241.0, 6.0, 16.0)
const RAMP_B := Rect2(37.0, -315.0, 6.0, 16.0)
const TUNNEL_RECT := Rect2(28, -316, 26, 92)

# physics layers
const L_WORLD := 1
const L_TREES := 2
const L_PLAYER := 4
const L_CREATURE := 8
const L_CAR := 16
const L_DOOR := 32

var seed := 1
var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()
var quality := 1
var ready_built := false

var interactables := {}   # id -> {id, kind, pos, label, r, data}
var doors := {}           # id -> Door
var hides := {}           # id -> {id, pos, eye, yaw, crouch, label, door}
var spots := {}           # area -> Array[Vector3]
var notes := {}           # id -> {title, text}
var solids: Array[Rect2] = []   # building footprints the graph must not cross
var graph := AStar3D.new()
var graph_doors := {}     # graph point id -> door id
var _gid := 0
var _tree_hash := {}      # "cx,cz" -> Array[Vector2]
var flicker := []         # [light, base energy, speed, phase, mesh material or null]
var env: Environment
var moon: DirectionalLight3D
var world_env: WorldEnvironment
# things the match turns on and off
var barrier_gate: Node3D
var barrier_lamp: OmniLight3D
var barrier_open := 0.0
var _barrier_target := 0.0
var station_lights: Array = []     # [OmniLight3D/SpotLight3D, emissive material]
var generator_pos := Vector3.ZERO
var generator_snd: AudioStreamPlayer3D
var radio_pos := Vector3.ZERO
var radio_light: OmniLight3D
var pump_pos: Array = []
var switch_nodes: Array = []       # the four breaker switch handles in the control room
var lever_node: Node3D
var panel_lamp: OmniLight3D
var tunnel_lights: Array = []
var car_ruins: Array = []
var road_signs: Array = []
var hitch_pos := Vector3(-5.2, 0, 640)  # where a figure stands by the road during the drive

func _init() -> void:
	name = "World"

# ===================================================================== heights
static func road_x(z: float) -> float:
	if z < 140.0: return 0.0
	var k := clampf((z - 140.0) / 160.0, 0.0, 1.0)
	return 18.0 * sin((z - 140.0) / 330.0 * PI) * k * k * (3.0 - 2.0 * k)

static func road_dir(z: float) -> Vector3:
	var dx := road_x(z - 1.0) - road_x(z + 1.0)
	return Vector3(dx, 0, -2.0).normalized()

func _flat_k(x: float, z: float, r: Rect2, margin: float) -> float:
	var dx := maxf(maxf(r.position.x - x, x - r.end.x), 0.0)
	var dz := maxf(maxf(r.position.y - z, z - r.end.y), 0.0)
	var d := sqrt(dx * dx + dz * dz)
	return 1.0 - smoothstep(0.0, margin, d)

func height(x: float, z: float) -> float:
	var h := noise.get_noise_2d(x, z) * 3.2 + noise.get_noise_2d(x * 3.3 + 100.0, z * 3.3) * 0.45
	if z > ROAD_END_Z - 30.0 and z < ROAD_START_Z + 60.0:
		var d := absf(x - road_x(z))
		var k := smoothstep(6.5, 24.0, d)
		h = lerpf(-0.06, h, k)
		h -= 0.45 * exp(-pow((d - 6.4) / 0.9, 2.0)) # drainage ditch beside the road
	for f in [[HOUSE_RECT, 0.0, 14.0], [LOT_RECT, 0.0, 10.0], [TUNNEL_RECT, 0.0, 12.0], [Rect2(-12, -350, 24, 40), 0.0, 10.0]]:
		var kk := _flat_k(x, z, f[0], f[2])
		if kk > 0.0: h = lerpf(h, f[1], kk)
	return h

func in_hole(x: float, z: float) -> bool:
	return RAMP_A.has_point(Vector2(x, z)) or RAMP_B.has_point(Vector2(x, z))

# ===================================================================== build
func build(seed_: int, quality_: int = 1) -> void:
	seed = seed_
	quality = quality_
	rng.seed = seed
	noise.seed = 9137
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 3
	solids = [HOUSE_RECT.grow(0.2), SHOP_RECT.grow(0.2), SHOP_WS_RECT.grow(0.2)]
	_environment()
	_terrain()
	await get_tree().process_frame
	_road()
	_house()
	await get_tree().process_frame
	_station()
	await get_tree().process_frame
	_tunnel()
	await get_tree().process_frame
	_barrier()
	_roadside()
	await get_tree().process_frame
	_forest()
	await get_tree().process_frame
	_undergrowth()
	await get_tree().process_frame
	_bounds()
	_graph()
	_hitch()
	ready_built = true
	built.emit()

## Build everything synchronously (headless tests).
func build_now(seed_: int, quality_: int = 1) -> void:
	seed = seed_
	quality = quality_
	rng.seed = seed
	noise.seed = 9137
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 3
	solids = [HOUSE_RECT.grow(0.2), SHOP_RECT.grow(0.2), SHOP_WS_RECT.grow(0.2)]
	_environment(); _terrain(); _road(); _house(); _station(); _tunnel(); _barrier(); _roadside()
	_forest(); _undergrowth(); _bounds(); _graph(); _hitch()
	ready_built = true

# ===================================================================== environment
func _environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := PanoramaSkyMaterial.new()
	if ResourceLoader.exists("res://assets/sky/milkyway.jpg"):
		sm.panorama = load("res://assets/sky/milkyway.jpg")
	sm.energy_multiplier = 0.06
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.34, 0.41, 0.58)
	env.ambient_light_energy = 0.2
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.2 * G.brightness
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.05, 0.06, 0.08)
	env.fog_density = 0.022
	env.fog_sky_affect = 0.9
	env.fog_aerial_perspective = 0.0
	if quality >= 1:
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.018
		env.volumetric_fog_albedo = Color(0.55, 0.6, 0.66)
		env.volumetric_fog_emission = Color(0.004, 0.005, 0.008)
		env.volumetric_fog_length = 60.0
		env.volumetric_fog_anisotropy = 0.5
		env.volumetric_fog_ambient_inject = 0.15
		env.volumetric_fog_temporal_reprojection_enabled = true
		env.ssao_enabled = true
		env.ssao_radius = 1.2
		env.ssao_intensity = 1.6
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.4
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.82
	env.adjustment_contrast = 1.06
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	moon = DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.64, 0.86)
	moon.light_energy = 0.34
	moon.rotation_degrees = Vector3(-38, 155, 0)
	moon.shadow_enabled = quality >= 1
	moon.directional_shadow_max_distance = 45.0
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.light_volumetric_fog_energy = 0.6
	add_child(moon)

func set_brightness(b: float) -> void:
	if env: env.tonemap_exposure = 1.2 * b

# ===================================================================== helpers
func box(parent: Node, size: Vector3, pos: Vector3, mat: Material, collide := true, surface := "concrete", rot_y := 0.0, layer := L_WORLD) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation.y = rot_y
	parent.add_child(mi)
	if collide:
		var sb := StaticBody3D.new()
		sb.collision_layer = layer
		sb.collision_mask = 0
		sb.set_meta("surface", surface)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		sb.add_child(cs)
		mi.add_child(sb)
	return mi

func cyl(parent: Node, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, collide := false, segs := 10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	if collide:
		var sb := StaticBody3D.new()
		sb.collision_layer = L_WORLD
		sb.set_meta("surface", "metal")
		var cs := CollisionShape3D.new()
		var s := CylinderShape3D.new()
		s.radius = maxf(r_top, r_bot)
		s.height = h
		cs.shape = s
		sb.add_child(cs)
		mi.add_child(sb)
	return mi

## A wall along X (axis "x": runs from a to b at fixed z) or along Z, with openings [center, width, top].
func wall(parent: Node, axis: String, fixed: float, a: float, b: float, y0: float, h: float, thick: float, mat: Material, openings: Array = [], surface := "wood") -> void:
	var lo := minf(a, b)
	var hi := maxf(a, b)
	var cuts := openings.duplicate()
	cuts.sort_custom(func(p, q): return p[0] < q[0])
	var cur := lo
	for o in cuts:
		var c: float = o[0]
		var w: float = o[1]
		var top: float = o[2] if o.size() > 2 else 2.1
		var bottom: float = o[3] if o.size() > 3 else 0.0
		var s0 := c - w * 0.5
		var s1 := c + w * 0.5
		if s0 > cur + 0.01: _wall_piece(parent, axis, fixed, cur, s0, y0, h, thick, mat, surface)
		if top < h - 0.01: _wall_piece(parent, axis, fixed, s0, s1, y0 + top, h - top, thick, mat, surface)
		if bottom > 0.01: _wall_piece(parent, axis, fixed, s0, s1, y0, bottom, thick, mat, surface)
		cur = s1
	if hi > cur + 0.01: _wall_piece(parent, axis, fixed, cur, hi, y0, h, thick, mat, surface)

func _wall_piece(parent: Node, axis: String, fixed: float, a: float, b: float, y0: float, h: float, thick: float, mat: Material, surface: String) -> void:
	var len := b - a
	var mid := (a + b) * 0.5
	if axis == "x": box(parent, Vector3(len, h, thick), Vector3(mid, y0 + h * 0.5, fixed), mat, true, surface)
	else: box(parent, Vector3(thick, h, len), Vector3(fixed, y0 + h * 0.5, mid), mat, true, surface)

func add_ia(id: String, kind: String, pos: Vector3, label: String, r := 1.8, data := {}) -> Dictionary:
	var d := {"id": id, "kind": kind, "pos": pos, "label": label, "r": r, "data": data}
	interactables[id] = d
	return d

func add_spot(area: String, p: Vector3) -> void:
	if not spots.has(area): spots[area] = []
	spots[area].append(p)

func add_door(id: String, parent: Node, hinge: Vector3, rot_y: float, w: float, h: float, mat: Material, swing := 1.6, key := "", metal := false, gid := -1) -> Door:
	var d := Door.new()
	d.id = id
	d.name = "Door_" + id
	d.position = hinge
	d.rotation.y = rot_y
	d.swing = swing
	d.key = key
	d.locked = key != ""
	parent.add_child(d)
	d.build(w, h, mat, 0.06 if not metal else 0.08, metal)
	doors[id] = d
	add_ia("door:" + id, "door", d.center(), "باب", 1.9, {"door": id})
	return d

func add_hide(id: String, pos: Vector3, eye: Vector3, yaw: float, label: String, crouch := false) -> void:
	hides[id] = {"id": id, "pos": pos, "eye": eye, "yaw": yaw, "crouch": crouch, "label": label}
	add_ia("hide:" + id, "hide", pos, label, 1.7, {"hide": id})

func add_light(parent: Node, pos: Vector3, color: Color, energy: float, rng_m: float, shadow := false, flick := 0.0) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng_m
	l.omni_attenuation = 1.6
	l.shadow_enabled = shadow and quality >= 1
	l.light_volumetric_fog_energy = 1.2
	parent.add_child(l)
	if flick > 0.0: flicker.append([l, energy, flick, rng.randf() * 10.0, null])
	return l

func bulb(parent: Node, pos: Vector3, color: Color, energy: float, rng_m: float, flick := 0.0, shadow := false) -> OmniLight3D:
	var l := add_light(parent, pos, color, energy, rng_m, shadow, 0.0)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	mi.mesh = sm
	var em := Mats.emissive(color, 3.0)
	mi.material_override = em
	mi.position = pos
	parent.add_child(mi)
	if flick > 0.0: flicker.append([l, energy, flick, rng.randf() * 10.0, em])
	return l

func label3d(parent: Node, text: String, pos: Vector3, rot_y: float, size := 64, color := Color(0.8, 0.78, 0.7), font_px := 0.006) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.rotation.y = rot_y
	l.font_size = size
	l.pixel_size = font_px
	l.modulate = color
	l.outline_size = 0
	l.shaded = true
	l.double_sided = false
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var f := UIKit.font()
	if f: l.font = f
	parent.add_child(l)
	return l

func prop(path: String, pos: Vector3, rot_y: float, scale := 1.0, collide_size := Vector3.ZERO, surface := "metal") -> Node3D:
	if not ResourceLoader.exists(path): return null
	var ps := load(path) as PackedScene
	if ps == null: return null
	var n := ps.instantiate() as Node3D
	n.position = pos
	n.rotation.y = rot_y
	n.scale = Vector3.ONE * scale
	add_child(n)
	if collide_size != Vector3.ZERO:
		var sb := StaticBody3D.new()
		sb.collision_layer = L_WORLD
		sb.set_meta("surface", surface)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = collide_size
		cs.shape = bs
		cs.position = Vector3(0, collide_size.y * 0.5, 0)
		sb.add_child(cs)
		sb.position = pos
		sb.rotation.y = rot_y
		add_child(sb)
	return n

# ===================================================================== terrain
func _terrain() -> void:
	var mat := Mats.ground_shader()
	var nx := int((X1 - X0) / CELL)
	var nz := int((Z1 - Z0) / CELL)
	var hs := PackedFloat32Array()
	hs.resize((nx + 1) * (nz + 1))
	for j in nz + 1:
		for i in nx + 1:
			hs[j * (nx + 1) + i] = height(X0 + i * CELL, Z0 + j * CELL)
	var CH := 16
	var body := StaticBody3D.new()
	body.name = "Ground"
	body.collision_layer = L_WORLD
	body.set_meta("surface", "grass")
	add_child(body)
	for cj in range(0, nz, CH):
		for ci in range(0, nx, CH):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var faces := PackedVector3Array()
			for j in range(cj, mini(cj + CH, nz)):
				for i in range(ci, mini(ci + CH, nx)):
					var x0 := X0 + i * CELL
					var z0 := Z0 + j * CELL
					if in_hole(x0 + CELL * 0.5, z0 + CELL * 0.5): continue
					var a := Vector3(x0, hs[j * (nx + 1) + i], z0)
					var b := Vector3(x0 + CELL, hs[j * (nx + 1) + i + 1], z0)
					var c := Vector3(x0, hs[(j + 1) * (nx + 1) + i], z0 + CELL)
					var d := Vector3(x0 + CELL, hs[(j + 1) * (nx + 1) + i + 1], z0 + CELL)
					for v in [a, b, c, b, d, c]:
						st.add_vertex(v)
						faces.append(v)
			if faces.is_empty(): continue
			st.generate_normals()
			var mi := MeshInstance3D.new()
			mi.mesh = st.commit()
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			var cs := CollisionShape3D.new()
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = true
			shape.set_faces(faces)
			cs.shape = shape
			body.add_child(cs)
	# the ramps' holes are cut at cell size: fill the gap between the hole edge and the ramp walls
	for r in [RAMP_A, RAMP_B]:
		var rr: Rect2 = r
		var cx0 := floorf((rr.position.x - X0) / CELL) * CELL + X0
		var cx1 := ceilf((rr.end.x - X0) / CELL) * CELL + X0
		var cz0 := floorf((rr.position.y - Z0) / CELL) * CELL + Z0
		var cz1 := ceilf((rr.end.y - Z0) / CELL) * CELL + Z0
		var dirt := Mats.get_mat("dirt")
		# strips around the ramp opening at ground level
		box(self, Vector3(rr.position.x - cx0, 0.3, cz1 - cz0), Vector3((cx0 + rr.position.x) * 0.5, -0.15, (cz0 + cz1) * 0.5), dirt, true, "grass")
		box(self, Vector3(cx1 - rr.end.x, 0.3, cz1 - cz0), Vector3((cx1 + rr.end.x) * 0.5, -0.15, (cz0 + cz1) * 0.5), dirt, true, "grass")
		box(self, Vector3(rr.size.x, 0.3, rr.position.y - cz0), Vector3(rr.get_center().x, -0.15, (cz0 + rr.position.y) * 0.5), dirt, true, "grass")
		box(self, Vector3(rr.size.x, 0.3, cz1 - rr.end.y), Vector3(rr.get_center().x, -0.15, (cz1 + rr.end.y) * 0.5), dirt, true, "grass")

# ===================================================================== road
func _road() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var W := ROAD_HALF + 1.3
	var step := 4.0
	var z := ROAD_START_Z + 40.0
	var along := 0.0
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_along := 0.0
	var first := true
	while z >= ROAD_END_Z - 0.01:
		var cx := road_x(z)
		var dir := road_dir(z)
		var side := Vector3(-dir.z, 0, dir.x).normalized()
		var l := Vector3(cx, 0.03, z) - side * W
		var r := Vector3(cx, 0.03, z) + side * W
		if not first:
			var quad := [[prev_l, Vector2(-W, prev_along)], [l, Vector2(-W, along)], [prev_r, Vector2(W, prev_along)],
				[prev_r, Vector2(W, prev_along)], [l, Vector2(-W, along)], [r, Vector2(W, along)]]
			for q in quad:
				st.set_normal(Vector3.UP)
				st.set_uv(q[1])
				st.add_vertex(q[0])
				faces.append(q[0])
		first = false
		prev_l = l
		prev_r = r
		prev_along = along
		z -= step
		along += step
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := Mats.road_shader()
	mat.set_shader_parameter("half_w", ROAD_HALF)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var body := StaticBody3D.new()
	body.collision_layer = L_WORLD
	body.set_meta("surface", "asphalt")
	var cs := CollisionShape3D.new()
	var sh := ConcavePolygonShape3D.new()
	sh.backface_collision = true
	sh.set_faces(faces)
	cs.shape = sh
	body.add_child(cs)
	add_child(body)
	# the fallen tree behind the start: there is no going back
	var log_mat := Mats.get_mat("bark")
	var lg := cyl(self, 0.45, 0.55, 16.0, Vector3(road_x(ROAD_START_Z + 30.0), 0.5, ROAD_START_Z + 30.0), log_mat, false)
	lg.rotation = Vector3(0, 0.2, PI * 0.5)
	box(self, Vector3(16, 1.6, 1.2), Vector3(road_x(ROAD_START_Z + 30.0), 0.8, ROAD_START_Z + 30.0), Mats.get_mat("void"), true, "wood", 0.2).visible = false

# ===================================================================== the house
func _house() -> void:
	var root := Node3D.new()
	root.name = "House"
	add_child(root)
	var fy := 0.4       # floor height (on a low foundation)
	var H := 2.75
	var r := HOUSE_RECT
	var x0 := r.position.x
	var x1 := r.end.x
	var z0 := r.position.y
	var z1 := r.end.y
	var ext := Mats.get_mat("wood_old")
	var paper := Mats.get_mat("wallpaper")
	var paper2 := Mats.get_mat("wallpaper2")
	var floor_m := Mats.get_mat("wood")
	# foundation + floor
	box(root, Vector3(r.size.x, fy, r.size.y), Vector3(r.get_center().x, fy * 0.5, r.get_center().y), Mats.get_mat("concrete_dark"), true, "concrete")
	box(root, Vector3(r.size.x - 0.1, 0.06, r.size.y - 0.1), Vector3(r.get_center().x, fy + 0.03, r.get_center().y), floor_m, true, "wood")
	# porch on the road side (west)
	box(root, Vector3(3.0, 0.3, 8.0), Vector3(x0 - 1.5, 0.25, -20.0), Mats.get_mat("wood_old"), true, "wood")
	box(root, Vector3(1.0, 0.15, 2.0), Vector3(x0 - 3.5, 0.08, -22.5), Mats.get_mat("wood_old"), true, "wood")
	for pz in [-23.8, -16.2]:
		box(root, Vector3(0.14, 2.6, 0.14), Vector3(x0 - 2.8, 1.6, pz), ext, true, "wood")
	box(root, Vector3(3.4, 0.12, 8.6), Vector3(x0 - 1.4, 3.0, -20.0), Mats.get_mat("roof"), false)
	# exterior walls (with windows and doors)
	var win := [2.3, 1.1]   # windows: opening with a sill at 0.9
	wall(root, "z", x0, z0, z1, fy, H, 0.18, ext, [[-22.5, 1.0, 2.1], [-25.0, 1.1, 2.0, 0.95], [-16.5, 1.1, 2.0, 0.95]])
	wall(root, "z", x1, z0, z1, fy, H, 0.18, ext, [[-24.0, 1.1, 2.0, 0.95], [-16.0, 1.1, 2.0, 0.95]])
	wall(root, "x", z0, x0, x1, fy, H, 0.18, ext, [[38.0, 1.1, 2.0, 0.95], [47.0, 1.1, 2.0, 0.95]])
	wall(root, "x", z1, x0, x1, fy, H, 0.18, ext, [[38.0, 0.95, 2.1], [47.0, 1.1, 2.0, 0.95]])
	# boards over the windows
	for wp in [[Vector3(x0, 0, -25.0), 0.0], [Vector3(x0, 0, -16.5), 0.0], [Vector3(x1, 0, -24.0), 0.0], [Vector3(x1, 0, -16.0), 0.0],
			[Vector3(38.0, 0, z0), 1.0], [Vector3(47.0, 0, z0), 1.0], [Vector3(47.0, 0, z1), 1.0]]:
		var p: Vector3 = wp[0]
		var along_x: bool = wp[1] > 0.5
		for k in 3:
			if rng.randf() < 0.3: continue
			var by := fy + 1.1 + k * 0.32
			var bm := box(root, Vector3(1.3 if along_x else 0.05, 0.16, 0.05 if along_x else 1.3), Vector3(p.x, by, p.z), Mats.get_mat("wood_old"), false)
			bm.rotation.z = rng.randf_range(-0.12, 0.12) if along_x else 0.0
			bm.rotation.x = 0.0 if along_x else rng.randf_range(-0.12, 0.12)
		box(root, Vector3(1.1 if along_x else 0.02, 1.0, 0.02 if along_x else 1.1), Vector3(p.x, fy + 1.45, p.z), Mats.get_mat("glass_dirty"), false)
	# interior walls
	wall(root, "z", 42.0, z0, z1, fy, H, 0.1, paper, [[-22.5, 0.9], [-16.5, 0.9]])
	wall(root, "z", 44.0, z0, z1, fy, H, 0.1, paper2, [[-23.5, 0.9], [-19.5, 0.9], [-16.0, 0.9]])
	wall(root, "x", -19.0, x0, 42.0, fy, H, 0.1, paper, [[38.0, 1.6, 2.3]])
	wall(root, "x", -21.0, 44.0, x1, fy, H, 0.1, paper2, [])
	wall(root, "x", -18.0, 44.0, x1, fy, H, 0.1, paper2, [])
	# ceiling + roof
	box(root, Vector3(r.size.x, 0.1, r.size.y), Vector3(r.get_center().x, fy + H + 0.05, r.get_center().y), Mats.get_mat("plaster"), true, "wood")
	var roof := Mats.get_mat("roof")
	for s in [-1.0, 1.0]:
		var rb := box(root, Vector3(r.size.x + 0.8, 0.14, r.size.y * 0.56), Vector3(r.get_center().x, fy + H + 1.0, r.get_center().y + s * r.size.y * 0.25), roof, false)
		rb.rotation.x = -s * 0.42
	# doors
	var dm := Mats.get_mat("wood")
	add_door("h_front", root, Vector3(x0, fy, -22.05), -PI * 0.5, 0.95, 2.05, dm, 1.7)
	add_door("h_back", root, Vector3(37.55, fy, z1), 0.0, 0.9, 2.05, dm, -1.6)
	add_door("h_living", root, Vector3(42.0, fy, -22.05), -PI * 0.5, 0.9, 2.05, dm, -1.6)
	add_door("h_kitchen", root, Vector3(42.0, fy, -16.05), -PI * 0.5, 0.9, 2.05, dm, 1.6)
	add_door("h_bed1", root, Vector3(44.0, fy, -23.05), -PI * 0.5, 0.9, 2.05, dm, 1.6)
	add_door("h_bath", root, Vector3(44.0, fy, -19.05), -PI * 0.5, 0.9, 2.05, dm, 1.6)
	add_door("h_bed2", root, Vector3(44.0, fy, -15.55), -PI * 0.5, 0.9, 2.05, dm, -1.6)
	# ---- furniture
	var fab := Mats.get_mat("fabric")
	var wood := Mats.get_mat("wood_old")
	# living room
	box(root, Vector3(0.9, 0.45, 2.2), Vector3(35.0, fy + 0.22, -24.5), fab, true, "wood")       # sofa seat
	box(root, Vector3(0.25, 0.9, 2.2), Vector3(34.6, fy + 0.45, -24.5), fab, true, "wood")       # sofa back
	box(root, Vector3(1.0, 0.45, 0.6), Vector3(36.6, fy + 0.22, -24.5), wood, true, "wood")      # coffee table
	box(root, Vector3(0.5, 0.55, 1.2), Vector3(41.5, fy + 0.27, -24.8), wood, true, "wood")      # TV stand
	box(root, Vector3(0.12, 0.5, 0.8), Vector3(41.6, fy + 0.8, -24.8), Mats.get_mat("black_plastic"), false)
	box(root, Vector3(0.4, 1.9, 1.6), Vector3(41.75, fy + 0.95, -20.2), wood, true, "wood")      # bookshelf
	var chair := box(root, Vector3(0.5, 0.9, 0.5), Vector3(39.5, fy + 0.45, -21.0), wood, true, "wood", 0.7)
	chair.rotation.z = 1.4  # knocked over
	chair.position.y = fy + 0.25
	# kitchen
	box(root, Vector3(4.0, 0.9, 0.6), Vector3(37.0, fy + 0.45, -14.5), Mats.get_mat("painted_white"), true, "wood")
	box(root, Vector3(0.6, 0.9, 2.5), Vector3(34.4, fy + 0.45, -16.0), Mats.get_mat("painted_white"), true, "wood")
	box(root, Vector3(0.75, 1.8, 0.7), Vector3(41.4, fy + 0.9, -14.5), Mats.get_mat("painted_white"), true, "metal")  # fridge
	box(root, Vector3(1.4, 0.75, 0.9), Vector3(38.5, fy + 0.37, -17.0), wood, true, "wood")       # table
	box(root, Vector3(1.6, 0.05, 1.0), Vector3(38.5, fy + 0.77, -17.0), wood, false)
	# bedroom 1 (south-east)
	box(root, Vector3(2.0, 0.12, 1.5), Vector3(47.5, fy + 0.55, -25.0), Mats.get_mat("mattress"), true, "wood")
	for bx in [46.6, 48.4]:
		for bz in [-25.6, -24.4]:
			box(root, Vector3(0.08, 0.5, 0.08), Vector3(bx, fy + 0.25, bz), wood, false)
	box(root, Vector3(0.6, 2.1, 1.4), Vector3(49.6, fy + 1.05, -22.0), wood, true, "wood")       # wardrobe
	add_hide("h_wardrobe1", Vector3(49.0, fy, -22.0), Vector3(49.55, fy + 1.55, -22.0), PI * 0.5, "اختبئ في الدولاب")
	add_hide("h_bed1", Vector3(47.5, fy, -23.9), Vector3(47.5, fy + 0.22, -25.0), PI, "اختبئ تحت السرير", true)
	# bathroom
	box(root, Vector3(1.6, 0.55, 0.75), Vector3(49.0, fy + 0.27, -20.4), Mats.get_mat("painted_white"), true, "metal")
	box(root, Vector3(0.45, 0.4, 0.55), Vector3(45.0, fy + 0.2, -20.5), Mats.get_mat("painted_white"), true, "metal")
	box(root, Vector3(0.02, 0.6, 0.5), Vector3(44.1, fy + 1.5, -19.6), Mats.get_mat("glass"), false)
	# bedroom 2 (north-east), the child's room
	box(root, Vector3(1.6, 0.12, 1.0), Vector3(48.5, fy + 0.45, -14.7), Mats.get_mat("mattress"), true, "wood")
	box(root, Vector3(0.6, 2.0, 1.2), Vector3(49.6, fy + 1.0, -17.2), wood, true, "wood")
	add_hide("h_wardrobe2", Vector3(49.0, fy, -17.2), Vector3(49.55, fy + 1.5, -17.2), PI * 0.5, "اختبئ في الدولاب")
	add_hide("h_bed2", Vector3(48.5, fy, -15.6), Vector3(48.5, fy + 0.2, -14.7), 0.0, "اختبئ تحت السرير", true)
	box(root, Vector3(0.5, 0.5, 0.5), Vector3(45.0, fy + 0.25, -14.6), Mats.get_mat("painted_red"), true, "wood")
	# hallway shelf + mirror
	box(root, Vector3(0.35, 0.8, 1.2), Vector3(43.0, fy + 0.4, -20.5), wood, true, "wood")
	# photographs on the walls (dark frames with a faded print)
	for ph in [[Vector3(41.93, fy + 1.6, -21.5), -PI * 0.5], [Vector3(34.12, fy + 1.6, -17.5), PI * 0.5], [Vector3(43.93, fy + 1.7, -25.0), -PI * 0.5], [Vector3(49.88, fy + 1.6, -15.0), -PI * 0.5]]:
		_photo(root, ph[0], ph[1])
	# lights: one dead bulb that flickers in the living room, a porch bulb that still glows
	bulb(root, Vector3(x0 - 1.4, 2.7, -20.0), Color(1.0, 0.72, 0.42), 0.9, 7.0, 3.0)
	bulb(root, Vector3(38.0, fy + 2.55, -22.0), Color(1.0, 0.7, 0.45), 0.35, 5.0, 9.0)
	# item spots
	for p in [Vector3(36.6, fy + 0.5, -24.4), Vector3(38.3, fy + 0.82, -17.1), Vector3(35.0, fy + 0.95, -14.5), Vector3(41.6, fy + 0.58, -24.4),
			Vector3(43.0, fy + 0.85, -20.3), Vector3(47.2, fy + 0.65, -25.0), Vector3(49.0, fy + 0.6, -20.4), Vector3(46.0, fy + 0.05, -16.5),
			Vector3(45.6, fy + 0.05, -24.0), Vector3(39.4, fy + 0.05, -25.2), Vector3(36.0, fy + 0.05, -16.2), Vector3(48.8, fy + 0.6, -14.6)]:
		add_spot("house", p)
	add_spot("porch", Vector3(x0 - 1.0, 0.45, -18.0))
	add_spot("porch", Vector3(x0 - 2.0, 0.45, -23.0))
	# notes
	_note_ia("note_house1", Vector3(38.7, fy + 0.83, -16.8), "مذكرة على الطاولة",
		"«لا تفتحوا الباب إذا سمعتم صوت أحد منّا من برّا. هو يعرف أصواتنا. أمي نادتني أمس من الغابة… وأمي ماتت من سنتين.»")
	_note_ia("note_house2", Vector3(47.5, fy + 0.65, -24.6), "صفحة من دفتر يوميات",
		"«14 نوفمبر — الطويل واقف عند الأشجار من جديد. ما يقرّب إذا النور عليه. البطاريات خلصت تقريباً. أبوي قال بنروح للمحطة بكرة الفجر.»")
	# the driveway (dirt) from the road to the porch
	var dirt := Mats.get_mat("dirt")
	for i in 7:
		var dz := -22.5 + sin(i * 0.9) * 0.6
		box(root, Vector3(4.6, 0.04, 3.4), Vector3(6.0 + i * 3.9, 0.02, dz), dirt, false)

func _photo(parent: Node, pos: Vector3, rot_y: float) -> void:
	var frame := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.42, 0.52, 0.03)
	frame.mesh = bm
	frame.material_override = Mats.get_mat("wood")
	frame.position = pos
	frame.rotation.y = rot_y
	frame.rotation.z = rng.randf_range(-0.08, 0.08)
	parent.add_child(frame)
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.34, 0.44)
	q.mesh = qm
	var m := StandardMaterial3D.new()
	m.albedo_texture = _photo_tex(rng.randi())
	m.roughness = 0.6
	q.material_override = m
	q.position = Vector3(0, 0, 0.017)
	frame.add_child(q)

## A faded family photo: a few blurred silhouettes on a sepia field, one of them too tall.
func _photo_tex(s: int) -> ImageTexture:
	var r := RandomNumberGenerator.new()
	r.seed = s
	var img := Image.create(64, 84, false, Image.FORMAT_RGB8)
	var base := Color(0.42, 0.36, 0.27)
	for y in 84:
		for x in 64:
			var v := base * (0.8 + 0.25 * sin(x * 0.2 + y * 0.13 + s)) + Color(r.randf(), r.randf(), r.randf()) * 0.03
			img.set_pixel(x, y, v)
	var people := r.randi_range(2, 4)
	for p in people:
		var cx := 10 + p * (44 / maxi(people - 1, 1))
		var tall := p == people - 1 and r.randf() < 0.6
		var top := 18 if tall else 34
		for y in range(top, 84):
			var w := 4 if y < top + 8 else 7
			if tall and y > top + 8: w = 3
			for x in range(cx - w, cx + w):
				if x >= 0 and x < 64: img.set_pixel(x, y, img.get_pixel(x, y).darkened(0.55 if not tall else 0.25))
	return ImageTexture.create_from_image(img)

func _note_ia(id: String, pos: Vector3, title: String, text: String) -> void:
	notes[id] = {"title": title, "text": text}
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.21, 0.29)
	q.mesh = qm
	q.material_override = Mats.get_mat("paper")
	q.position = pos + Vector3(0, 0.005, 0)
	q.rotation = Vector3(-PI * 0.5, rng.randf() * TAU, 0)
	add_child(q)
	add_ia("note:" + id, "note", pos, "اقرأ: " + title, 1.6, {"note": id})

# ===================================================================== gas station
func _station() -> void:
	var root := Node3D.new()
	root.name = "Station"
	add_child(root)
	var lot := LOT_RECT
	box(root, Vector3(lot.size.x, 0.1, lot.size.y), Vector3(lot.get_center().x, 0.0, lot.get_center().y), Mats.get_mat("asphalt_lot"), true, "concrete")
	var cw := Mats.get_mat("concrete")
	var pw := Mats.get_mat("plaster")
	var H := 3.2
	var s := SHOP_RECT
	var w := SHOP_WS_RECT
	box(root, Vector3(s.size.x, 0.12, s.size.y), Vector3(s.get_center().x, 0.08, s.get_center().y), Mats.get_mat("tile"), true, "concrete")
	box(root, Vector3(w.size.x, 0.12, w.size.y), Vector3(w.get_center().x, 0.08, w.get_center().y), Mats.get_mat("concrete_dark"), true, "concrete")
	# shop walls: front (east, x = -27) is mostly glass
	wall(root, "z", s.end.x, s.position.y, s.end.y, 0.1, H, 0.2, cw, [[-140.0, 1.2, 2.2], [-143.0, 2.6, 2.3, 0.9], [-137.0, 2.6, 2.3, 0.9]], "concrete")
	box(root, Vector3(0.04, 1.4, 2.6), Vector3(s.end.x, 1.7, -143.0), Mats.get_mat("glass_dirty"), false)
	box(root, Vector3(0.04, 1.4, 2.6), Vector3(s.end.x, 1.7, -137.0), Mats.get_mat("glass"), false)
	wall(root, "z", s.position.x, s.position.y, s.end.y, 0.1, H, 0.2, cw, [], "concrete")
	wall(root, "x", s.end.y, s.position.x, s.end.x, 0.1, H, 0.2, cw, [[-34.0, 1.2, 2.0, 1.0]], "concrete")
	wall(root, "x", s.position.y, s.position.x, s.end.x, 0.1, H, 0.2, cw, [[-33.0, 1.0, 2.1]], "concrete")   # shop | workshop
	# office inside the shop (north-west corner)
	wall(root, "z", -36.0, -140.0, s.end.y, 0.1, H, 0.12, pw, [[-137.0, 0.9]])
	wall(root, "x", -140.0, s.position.x, -36.0, 0.1, H, 0.12, pw, [])
	box(root, Vector3(s.size.x, 0.15, s.size.y), Vector3(s.get_center().x, H + 0.15, s.get_center().y), Mats.get_mat("concrete_dark"), true, "concrete")
	# workshop walls (roll door on the east side, closed)
	wall(root, "z", w.end.x, w.position.y, w.end.y, 0.1, H + 0.6, 0.2, cw, [[-150.5, 3.4, 3.0]], "concrete")
	var roll := box(root, Vector3(0.1, 3.0, 3.4), Vector3(w.end.x + 0.05, 1.6, -150.5), Mats.get_mat("rust"), true, "metal")
	roll.set_meta("roll", true)
	wall(root, "z", w.position.x, w.position.y, w.end.y, 0.1, H + 0.6, 0.2, cw, [], "concrete")
	wall(root, "x", w.position.y, w.position.x, w.end.x, 0.1, H + 0.6, 0.2, cw, [[-36.0, 1.1, 2.0, 1.2]], "concrete")
	box(root, Vector3(w.size.x, 0.15, w.size.y), Vector3(w.get_center().x, H + 0.75, w.get_center().y), Mats.get_mat("rust"), true, "metal")
	# doors
	add_door("s_front", root, Vector3(s.end.x, 0.12, -140.55), -PI * 0.5, 1.1, 2.1, Mats.get_mat("glass_dirty"), 1.5, "", true)
	add_door("s_office", root, Vector3(-36.0, 0.12, -137.45), -PI * 0.5, 0.9, 2.05, Mats.get_mat("wood"), -1.6)
	add_door("s_workshop", root, Vector3(-33.5, 0.12, s.position.y), 0.0, 1.0, 2.05, Mats.get_mat("metal"), -1.6, "key_workshop", true)
	# shop interior: counter (hide under it), shelves, a fallen rack
	box(root, Vector3(0.7, 1.0, 3.2), Vector3(-30.5, 0.6, -137.5), Mats.get_mat("wood"), true, "wood")
	box(root, Vector3(0.9, 0.06, 3.4), Vector3(-30.5, 1.13, -137.5), Mats.get_mat("concrete"), false)
	add_hide("s_counter", Vector3(-31.6, 0.14, -137.5), Vector3(-31.2, 0.75, -137.5), PI * 0.5, "اختبئ خلف الكاونتر", true)
	for sz in [-143.6, -141.8]:
		box(root, Vector3(4.0, 1.7, 0.5), Vector3(-33.5, 0.95, sz), Mats.get_mat("metal"), true, "metal")
	var rack := box(root, Vector3(3.0, 1.7, 0.5), Vector3(-37.5, 0.4, -143.0), Mats.get_mat("metal"), true, "metal")
	rack.rotation.x = 1.3
	box(root, Vector3(0.8, 1.9, 0.7), Vector3(-40.5, 1.05, -143.8), Mats.get_mat("painted_white"), true, "metal")  # drinks fridge
	# office: desk with the radio set, a locker to hide in, filing cabinet
	box(root, Vector3(1.4, 0.75, 0.7), Vector3(-39.8, 0.5, -138.0), Mats.get_mat("wood"), true, "wood")
	box(root, Vector3(0.5, 1.3, 0.6), Vector3(-37.0, 0.75, -135.6), Mats.get_mat("metal"), true, "metal")
	radio_pos = Vector3(-39.8, 0.98, -138.1)
	var rset := box(root, Vector3(0.55, 0.28, 0.32), radio_pos, Mats.get_mat("black_plastic"), false)
	var dial := MeshInstance3D.new()
	var dq := QuadMesh.new()
	dq.size = Vector2(0.3, 0.09)
	dial.mesh = dq
	dial.material_override = Mats.emissive(Color(0.9, 0.55, 0.15), 0.0)
	dial.position = Vector3(0, 0.03, 0.161)
	rset.add_child(dial)
	rset.set_meta("dial", dial)
	radio_light = add_light(root, radio_pos + Vector3(0, 0.3, 0.3), Color(1.0, 0.6, 0.25), 0.0, 3.0)
	cyl(root, 0.01, 0.01, 1.1, radio_pos + Vector3(0.2, 0.7, -0.1), Mats.get_mat("metal"))
	add_ia("radio_set", "radio_set", radio_pos, "جهاز اللاسلكي", 1.6)
	if ResourceLoader.exists("res://assets/props/locker.glb"):
		prop("res://assets/props/locker.glb", Vector3(-40.6, 0.14, -136.0), PI * 0.5, 1.0, Vector3(0.6, 1.9, 0.6))
	else:
		box(root, Vector3(0.6, 1.9, 0.6), Vector3(-40.6, 1.05, -136.0), Mats.get_mat("metal"), true, "metal")
	add_hide("s_locker", Vector3(-39.9, 0.14, -136.0), Vector3(-40.6, 1.6, -136.0), -PI * 0.5, "اختبئ في الخزانة")
	_note_ia("note_station", Vector3(-39.5, 0.89, -137.8), "سجل الحارس",
		"«سجل المناوبة — الليلة الثالثة. الحاجز على الطريق نزل من نفسه. التحكم فيه من غرفة التحكم تحت الأرض، والمفتاح في المكتب. إذا سمعت أحد ينادي من الغابة لا ترد.»")
	# workshop: lift, bench, drums, shelves
	box(root, Vector3(3.0, 0.9, 0.8), Vector3(-39.8, 0.55, -153.0), Mats.get_mat("wood"), true, "wood")
	box(root, Vector3(0.5, 2.2, 2.5), Vector3(-40.5, 1.2, -149.0), Mats.get_mat("metal"), true, "metal")
	for d in [Vector3(-32.0, 0.55, -155.0), Vector3(-32.8, 0.55, -155.2)]:
		cyl(root, 0.3, 0.3, 0.9, d, Mats.get_mat("rust"), true)
	box(root, Vector3(0.25, 0.2, 4.0), Vector3(-35.6, 0.2, -151.0), Mats.get_mat("painted_yellow"), true, "metal")
	box(root, Vector3(0.25, 0.2, 4.0), Vector3(-33.2, 0.2, -151.0), Mats.get_mat("painted_yellow"), true, "metal")
	add_hide("s_pit", Vector3(-34.4, 0.14, -149.0), Vector3(-34.4, 0.35, -151.0), PI, "اختبئ تحت الرافعة", true)
	# canopy + pumps
	var c := CANOPY_RECT
	box(root, Vector3(c.size.x, 0.5, c.size.y), Vector3(c.get_center().x, 4.8, c.get_center().y), Mats.get_mat("painted_white"), true, "metal")
	box(root, Vector3(c.size.x + 0.1, 0.35, c.size.y + 0.1), Vector3(c.get_center().x, 4.9, c.get_center().y), Mats.get_mat("painted_red"), false)
	for px in [c.position.x + 0.5, c.end.x - 0.5]:
		for pz in [c.position.y + 0.5, c.end.y - 0.5]:
			box(root, Vector3(0.3, 4.6, 0.3), Vector3(px, 2.35, pz), Mats.get_mat("painted_white"), true, "metal")
	pump_pos = []
	for pz in [-137.0, -143.0]:
		box(root, Vector3(1.4, 0.2, 2.6), Vector3(-15.0, 0.15, pz), Mats.get_mat("concrete"), true, "concrete")
		var pump := box(root, Vector3(0.6, 1.7, 1.0), Vector3(-15.0, 1.1, pz), Mats.get_mat("painted_red"), true, "metal")
		var scr := MeshInstance3D.new()
		var sq := QuadMesh.new()
		sq.size = Vector2(0.5, 0.25)
		scr.mesh = sq
		scr.material_override = Mats.emissive(Color(0.2, 0.9, 0.4), 0.0)
		scr.position = Vector3(0.301, 0.45, 0)
		scr.rotation.y = PI * 0.5
		pump.add_child(scr)
		pump.set_meta("screen", scr)
		pump_pos.append(Vector3(-14.4, 0.9, pz))
		add_ia("pump%d" % pump_pos.size(), "pump", Vector3(-14.3, 1.0, pz), "مضخة الوقود", 1.8, {"i": pump_pos.size() - 1})
	# canopy lights: dead until the generator runs
	for lz in [-144.0, -140.0, -136.0]:
		var sl := SpotLight3D.new()
		sl.position = Vector3(-15.0, 4.5, lz)
		sl.rotation_degrees = Vector3(-90, 0, 0)
		sl.light_color = Color(0.85, 0.92, 1.0)
		sl.light_energy = 0.0
		sl.spot_range = 9.0
		sl.spot_angle = 60.0
		sl.shadow_enabled = false
		sl.light_volumetric_fog_energy = 1.5
		root.add_child(sl)
		var panel := box(root, Vector3(1.2, 0.05, 0.3), Vector3(-15.0, 4.53, lz), Mats.emissive(Color(0.85, 0.92, 1.0), 0.0), false)
		station_lights.append([sl, panel.material_override, 6.0])
	# the shop's own strip light (flickers when powered)
	var shop_l := add_light(root, Vector3(-33.0, 2.9, -139.0), Color(0.8, 0.95, 0.85), 0.0, 9.0)
	station_lights.append([shop_l, null, 1.2])
	# generator outside (north-west)
	generator_pos = Vector3(-44.0, 0.05, -131.0)
	if ResourceLoader.exists("res://assets/props/generator.glb"):
		prop("res://assets/props/generator.glb", generator_pos, PI * 0.5, 1.0, Vector3(1.6, 1.2, 1.0))
	else:
		box(root, Vector3(1.6, 1.1, 1.0), generator_pos + Vector3(0, 0.55, 0), Mats.get_mat("painted_yellow"), true, "metal")
	add_ia("generator", "generator", generator_pos + Vector3(1.0, 0.8, 0), "المولّد", 2.0)
	# a sign pole
	var pole := cyl(root, 0.15, 0.15, 7.0, Vector3(-8.0, 3.5, -128.0), Mats.get_mat("metal"), true)
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	box(root, Vector3(0.3, 1.6, 3.2), Vector3(-8.0, 7.4, -128.0), Mats.get_mat("painted_white"), false)
	label3d(root, "محطة الصحراء\n٢٤ ساعة", Vector3(-7.83, 7.4, -128.0), PI * 0.5, 120, Color(0.25, 0.08, 0.05))
	# street lamp with a sick bulb by the road
	cyl(root, 0.08, 0.1, 6.0, Vector3(-6.5, 3.0, -152.0), Mats.get_mat("metal"), true)
	bulb(root, Vector3(-5.6, 5.9, -152.0), Color(1.0, 0.75, 0.45), 1.4, 14.0, 4.0, true)
	# item spots
	for p in [Vector3(-30.5, 1.17, -136.4), Vector3(-30.5, 1.17, -138.6), Vector3(-33.5, 1.85, -143.6), Vector3(-33.0, 0.16, -142.7),
			Vector3(-38.5, 0.16, -144.2), Vector3(-39.5, 0.89, -138.3), Vector3(-37.0, 1.42, -135.6)]:
		add_spot("shop", p)
	for p in [Vector3(-39.6, 1.02, -153.0), Vector3(-38.6, 1.02, -152.8), Vector3(-40.4, 1.5, -149.6), Vector3(-32.0, 1.02, -153.5), Vector3(-36.5, 0.16, -147.5)]:
		add_spot("workshop", p)
	for p in [Vector3(-12.0, 0.1, -133.0), Vector3(-44.0, 0.1, -134.5), Vector3(-25.0, 0.1, -158.0), Vector3(-17.0, 0.1, -147.5)]:
		add_spot("lot", p)
	solids.append(Rect2(-41.0, -145.0, 0.0, 0.0))

# ===================================================================== the tunnel
func _tunnel() -> void:
	var root := Node3D.new()
	root.name = "Tunnel"
	add_child(root)
	var y := TUNNEL_Y
	var H := 3.2
	var cw := Mats.get_mat("concrete")
	var cd := Mats.get_mat("concrete_dark")
	var cx := TUNNEL_X
	var half := 1.6
	# ---- ramps
	_ramp(root, RAMP_A, true)
	_ramp(root, RAMP_B, false)
	# ---- main corridor (from the foot of ramp A at z=-241 to the foot of ramp B at z=-299)
	var za := -241.0
	var zb := -299.0
	box(root, Vector3(2 * half + 0.4, 0.2, za - zb), Vector3(cx, y - 0.1, (za + zb) * 0.5), cd, true, "concrete")
	box(root, Vector3(2 * half + 0.4, 0.25, za - zb), Vector3(cx, y + H + 0.12, (za + zb) * 0.5), cd, true, "concrete")
	wall(root, "z", cx + half, zb, za, y, H, 0.25, cw, [[-257.0, 1.2, 2.2], [-288.0, 1.2, 2.2]], "concrete")
	wall(root, "z", cx - half, zb, za, y, H, 0.25, cw, [[-271.0, 1.2, 2.2], [-290.0, 2.4, 2.4]], "concrete")
	# ---- storage (east, lockers)
	var st := Rect2(cx + half, -262.0, 8.0, 10.0)
	_room(root, st, y, H, [["x0", -257.0, 1.2]])
	for i in 3:
		var lz := -260.5 + i * 1.2
		if ResourceLoader.exists("res://assets/props/locker.glb"):
			prop("res://assets/props/locker.glb", Vector3(st.end.x - 0.4, y, lz), -PI * 0.5, 1.0, Vector3(0.6, 1.9, 0.6))
		else:
			box(root, Vector3(0.6, 1.9, 0.6), Vector3(st.end.x - 0.4, y + 0.95, lz), Mats.get_mat("metal"), true, "metal")
		add_hide("t_locker%d" % i, Vector3(st.end.x - 1.1, y, lz), Vector3(st.end.x - 0.4, y + 1.6, lz), PI * 0.5, "اختبئ في الخزانة")
	box(root, Vector3(2.4, 1.8, 0.5), Vector3(cx + 4.0, y + 0.9, -253.0), Mats.get_mat("metal"), true, "metal")
	add_door("t_storage", root, Vector3(cx + half, y, -256.45), -PI * 0.5, 1.1, 2.1, Mats.get_mat("rust"), -1.5, "", true)
	# ---- maintenance room (west)
	var mt := Rect2(cx - half - 8.0, -276.0, 8.0, 10.0)
	_room(root, mt, y, H, [["x1", -271.0, 1.2]])
	box(root, Vector3(0.8, 0.9, 3.0), Vector3(mt.position.x + 0.6, y + 0.45, -272.0), Mats.get_mat("wood"), true, "wood")
	for i in 2:
		cyl(root, 0.35, 0.35, 1.0, Vector3(mt.position.x + 1.0 + i * 0.9, y + 0.5, -267.0), Mats.get_mat("rust"), true)
	box(root, Vector3(0.5, 2.2, 3.0), Vector3(mt.position.x + 0.3, y + 1.1, -275.0 + 1.5), Mats.get_mat("metal"), true, "metal")
	add_door("t_maint", root, Vector3(cx - half, y, -270.45), -PI * 0.5, 1.1, 2.1, Mats.get_mat("rust"), 1.5, "", true)
	# ---- control room (east, locked: the key is in the gas station office)
	var cr := Rect2(cx + half, -294.0, 10.0, 12.0)
	_room(root, cr, y, H, [["x0", -288.0, 1.2]])
	add_door("t_control", root, Vector3(cx + half, y, -287.45), -PI * 0.5, 1.1, 2.1, Mats.get_mat("metal"), -1.5, "key_control", true)
	# breaker panel on the far wall + main lever
	var pw := cr.end.x - 0.15
	box(root, Vector3(0.15, 1.6, 3.0), Vector3(pw, y + 1.5, -288.0), Mats.get_mat("metal"), true, "metal")
	switch_nodes = []
	for i in 4:
		var sz := -289.1 + i * 0.75
		var base := box(root, Vector3(0.12, 0.35, 0.22), Vector3(pw - 0.12, y + 1.55, sz), Mats.get_mat("black_plastic"), false)
		var handle := Node3D.new()
		handle.position = Vector3(pw - 0.18, y + 1.55, sz)
		root.add_child(handle)
		var hm := MeshInstance3D.new()
		var hb := BoxMesh.new()
		hb.size = Vector3(0.12, 0.2, 0.05)
		hm.mesh = hb
		hm.material_override = Mats.get_mat("painted_red")
		hm.position = Vector3(-0.04, 0.08, 0)
		handle.add_child(hm)
		handle.rotation.z = 0.5
		switch_nodes.append(handle)
		label3d(root, str(i + 1), Vector3(pw - 0.09, y + 1.92, sz), -PI * 0.5, 48, Color(0.85, 0.8, 0.6), 0.004)
		add_ia("switch%d" % i, "switch", Vector3(pw - 0.3, y + 1.55, sz), "مفتاح %d" % (i + 1), 1.4, {"i": i})
	lever_node = Node3D.new()
	lever_node.position = Vector3(pw - 0.2, y + 1.2, -286.0)
	root.add_child(lever_node)
	var lv := MeshInstance3D.new()
	var lc := CylinderMesh.new()
	lc.top_radius = 0.03
	lc.bottom_radius = 0.03
	lc.height = 0.7
	lv.mesh = lc
	lv.material_override = Mats.get_mat("painted_yellow")
	lv.position = Vector3(-0.0, 0.3, 0)
	lever_node.add_child(lv)
	lever_node.rotation.z = 0.6
	add_ia("lever", "lever", Vector3(pw - 0.4, y + 1.3, -286.0), "ذراع التشغيل الرئيسي", 1.5)
	panel_lamp = add_light(root, Vector3(pw - 0.6, y + 2.4, -288.0), Color(1.0, 0.25, 0.15), 0.6, 5.0)
	box(root, Vector3(1.6, 0.8, 0.8), Vector3(cx + 6.5, y + 0.4, -284.0), Mats.get_mat("metal"), true, "metal")   # desk
	box(root, Vector3(0.7, 1.2, 2.0), Vector3(cx + 9.0, y + 0.6, -292.5), Mats.get_mat("metal"), true, "metal")
	# ---- collapsed passage (west, rubble you cannot pass)
	for i in 9:
		var rb := box(root, Vector3(rng.randf_range(0.6, 1.4), rng.randf_range(0.4, 1.0), rng.randf_range(0.6, 1.4)),
			Vector3(cx - half - 1.2 - rng.randf() * 1.6, y + 0.3 + rng.randf() * 0.6, -290.0 + rng.randf_range(-1.0, 1.0)), Mats.get_mat("rock"), true, "concrete")
		rb.rotation = Vector3(rng.randf(), rng.randf(), rng.randf())
	box(root, Vector3(3.0, H, 3.0), Vector3(cx - half - 2.6, y + H * 0.5, -290.0), cd, true, "concrete")
	# ---- pipes along the corridor ceiling, cables, puddles
	for side in [-1.0, 1.0]:
		var pipe := cyl(root, 0.09, 0.09, za - zb, Vector3(cx + side * (half - 0.25), y + H - 0.3, (za + zb) * 0.5), Mats.get_mat("rust"))
		pipe.rotation.x = PI * 0.5
	for i in 4:
		var pud := MeshInstance3D.new()
		var pq := QuadMesh.new()
		pq.size = Vector2(rng.randf_range(0.8, 1.8), rng.randf_range(1.0, 2.5))
		pud.mesh = pq
		var wm := StandardMaterial3D.new()
		wm.albedo_color = Color(0.02, 0.025, 0.03)
		wm.roughness = 0.05
		wm.metallic = 0.4
		pud.material_override = wm
		pud.rotation.x = -PI * 0.5
		pud.position = Vector3(cx + rng.randf_range(-0.8, 0.8), y + 0.012, rng.randf_range(zb + 3, za - 3))
		root.add_child(pud)
	# ---- emergency lights (some dead, some flickering)
	tunnel_lights = []
	for i in 7:
		var lz := za - 4.0 - i * 8.0
		var on := rng.randf() < 0.65
		var l := bulb(root, Vector3(cx + half - 0.3, y + H - 0.2, lz), Color(1.0, 0.35, 0.2), 0.7 if on else 0.0, 7.0, 2.5 if on and rng.randf() < 0.5 else 0.0, false)
		tunnel_lights.append(l)
	bulb(root, Vector3(st.get_center().x, y + H - 0.2, st.get_center().y), Color(1.0, 0.85, 0.6), 0.25, 6.0, 6.0)
	# notes and spots
	_note_ia("note_tunnel", Vector3(cx + 6.4, y + 0.82, -284.2), "تقرير الصيانة",
		"«الحاجز يرفع لما تكون المفاتيح الأربعة على الترتيب الصحيح ثم يُسحب الذراع. الترتيب مكتوب على اللوحة في غرفة الصيانة. ترتيب خاطئ = شرارة وصوت عالي. لا تكرّرها كثيراً، هو يسمع.»")
	for p in [Vector3(cx + 4.0, y + 1.82, -253.0), Vector3(cx + 6.5, y + 0.05, -259.0), Vector3(mt.position.x + 0.6, y + 0.92, -271.5),
			Vector3(mt.position.x + 0.6, y + 0.92, -273.0), Vector3(mt.position.x + 3.0, y + 0.05, -275.0), Vector3(cx + 0.6, y + 0.05, -280.0),
			Vector3(cx + 9.0, y + 1.22, -292.5), Vector3(cx - 0.8, y + 0.05, -262.0)]:
		add_spot("tunnel", p)
	# the puzzle clue board in the maintenance room (its text is set by the match)
	var board := box(root, Vector3(0.05, 0.9, 1.4), Vector3(mt.position.x + 0.15, y + 1.7, -269.0), Mats.get_mat("wood"), false)
	var clue := label3d(root, "؟ ؟ ؟ ؟", Vector3(mt.position.x + 0.19, y + 1.7, -269.0), PI * 0.5, 72, Color(0.9, 0.85, 0.7), 0.005)
	clue.name = "ClueLabel"
	board.set_meta("clue", clue)
	add_ia("clue_board", "clue", Vector3(mt.position.x + 0.5, y + 1.6, -269.0), "لوحة الترتيب", 1.8)

func _ramp(root: Node, r: Rect2, down_to_south: bool) -> void:
	var y := TUNNEL_Y
	var top_z := r.end.y if down_to_south else r.position.y
	var bot_z := r.position.y if down_to_south else r.end.y
	var run := absf(top_z - bot_z)
	var ang := atan2(-y, run)
	var cx := r.get_center().x
	var cd := Mats.get_mat("concrete_dark")
	var cw := Mats.get_mat("concrete")
	var slab := box(root, Vector3(r.size.x - 0.6, 0.3, sqrt(run * run + y * y) + 0.4), Vector3(cx, y * 0.5 - 0.15, (top_z + bot_z) * 0.5), cd, true, "concrete")
	slab.rotation.x = -ang if down_to_south else ang
	# side walls from the floor to a parapet above ground
	for sx in [r.position.x + 0.15, r.end.x - 0.15]:
		box(root, Vector3(0.3, -y + 1.0, run), Vector3(sx, (y + 1.0) * 0.5, (top_z + bot_z) * 0.5), cw, true, "concrete")
	# head wall over the bottom
	box(root, Vector3(r.size.x, -y - 2.8 + 0.4, 0.4), Vector3(cx, (-2.8 + 0.4) * 0.5 + 0.0, bot_z + (0.2 if down_to_south else -0.2)), cw, true, "concrete")
	# parapet on the open end (behind the top)
	box(root, Vector3(r.size.x, 1.0, 0.3), Vector3(cx, 0.5, top_z + (0.15 if not down_to_south else -0.15) + (r.size.y if false else 0.0)), cw, false)
	# a rusted gate frame and a dim lamp at the top
	box(root, Vector3(0.15, 2.6, 0.15), Vector3(r.position.x + 0.4, 1.3, top_z), Mats.get_mat("rust"), true, "metal")
	box(root, Vector3(0.15, 2.6, 0.15), Vector3(r.end.x - 0.4, 1.3, top_z), Mats.get_mat("rust"), true, "metal")
	box(root, Vector3(r.size.x - 0.6, 0.15, 0.15), Vector3(cx, 2.55, top_z), Mats.get_mat("rust"), false)
	label3d(root, "خطر — نفق صيانة", Vector3(cx, 2.85, top_z + (0.1 if down_to_south else -0.1)), 0.0 if down_to_south else PI, 64, Color(0.75, 0.55, 0.15))
	add_spot("forest_near_tunnel", Vector3(cx + 6.0, 0.0, top_z + (6.0 if down_to_south else -6.0)))

func _room(root: Node, r: Rect2, y: float, H: float, doors_: Array) -> void:
	var cw := Mats.get_mat("concrete")
	var cd := Mats.get_mat("concrete_dark")
	box(root, Vector3(r.size.x, 0.2, r.size.y), Vector3(r.get_center().x, y - 0.1, r.get_center().y), cd, true, "concrete")
	box(root, Vector3(r.size.x + 0.4, 0.25, r.size.y + 0.4), Vector3(r.get_center().x, y + H + 0.12, r.get_center().y), cd, true, "concrete")
	var ops_x0 := []
	var ops_x1 := []
	for d in doors_:
		if d[0] == "x0": ops_x0.append([d[1], d[2], 2.2])
		elif d[0] == "x1": ops_x1.append([d[1], d[2], 2.2])
	# the corridor wall already has the openings; only the far walls are built here
	if ops_x0.is_empty(): wall(root, "z", r.position.x, r.position.y, r.end.y, y, H, 0.25, cw, [], "concrete")
	if ops_x1.is_empty(): wall(root, "z", r.end.x, r.position.y, r.end.y, y, H, 0.25, cw, [], "concrete")
	wall(root, "x", r.position.y, r.position.x, r.end.x, y, H, 0.25, cw, [], "concrete")
	wall(root, "x", r.end.y, r.position.x, r.end.x, y, H, 0.25, cw, [], "concrete")

func _hitch() -> void:
	var z := 640.0
	var d := road_dir(z)
	var left := Vector3(-d.z, 0, d.x).normalized()
	hitch_pos = Vector3(road_x(z), 0, z) + left * 6.0
	hitch_pos.y = height(hitch_pos.x, hitch_pos.z)

func is_underground(p: Vector3) -> bool:
	return p.y < -2.0 and TUNNEL_RECT.grow(4.0).has_point(Vector2(p.x, p.z))

func is_indoor(p: Vector3) -> float:
	if is_underground(p): return 1.0
	var v := Vector2(p.x, p.z)
	if HOUSE_RECT.has_point(v) or SHOP_RECT.has_point(v) or SHOP_WS_RECT.has_point(v): return 0.7
	return 0.0

# ===================================================================== barrier
func _barrier() -> void:
	var root := Node3D.new()
	root.name = "Barrier"
	add_child(root)
	var z := BARRIER_Z
	var cw := Mats.get_mat("concrete")
	# concrete posts each side of the road
	for sx in [-5.6, 5.6]:
		box(root, Vector3(1.0, 1.6, 1.0), Vector3(sx, 0.8, z), cw, true, "concrete")
	# the gate: a heavy steel frame that slides sideways (+x) when the mechanism runs
	barrier_gate = Node3D.new()
	barrier_gate.position = Vector3(0, 0, z)
	root.add_child(barrier_gate)
	var gm := Mats.get_mat("rust")
	box(barrier_gate, Vector3(10.4, 0.25, 0.25), Vector3(0, 1.9, 0), gm, false)
	box(barrier_gate, Vector3(10.4, 0.25, 0.25), Vector3(0, 0.35, 0), gm, false)
	for i in 11:
		box(barrier_gate, Vector3(0.12, 1.6, 0.12), Vector3(-5.0 + i * 1.0, 1.12, 0), gm, false)
	var stripe := box(barrier_gate, Vector3(10.4, 0.35, 0.05), Vector3(0, 1.2, 0.15), Mats.get_mat("painted_yellow"), false)
	stripe.name = "Stripe"
	var gb := StaticBody3D.new()
	gb.collision_layer = L_WORLD
	gb.set_meta("surface", "metal")
	var gcs := CollisionShape3D.new()
	var gbs := BoxShape3D.new()
	gbs.size = Vector3(10.4, 2.2, 0.5)
	gcs.shape = gbs
	gcs.position = Vector3(0, 1.1, 0)
	gb.add_child(gcs)
	barrier_gate.add_child(gb)
	label3d(root, "الطريق مغلق", Vector3(0, 2.6, z + 0.2), 0.0, 120, Color(0.85, 0.2, 0.12))
	barrier_lamp = add_light(root, Vector3(5.6, 2.0, z + 0.4), Color(1.0, 0.2, 0.1), 1.2, 9.0)
	var lamp_mesh := MeshInstance3D.new()
	var lsm := SphereMesh.new()
	lsm.radius = 0.12
	lsm.height = 0.24
	lamp_mesh.mesh = lsm
	lamp_mesh.material_override = Mats.emissive(Color(1.0, 0.2, 0.1), 4.0)
	lamp_mesh.position = Vector3(5.6, 1.75, z)
	lamp_mesh.name = "BarrierLamp"
	root.add_child(lamp_mesh)
	flicker.append([barrier_lamp, 1.2, 1.4, 0.0, lamp_mesh.material_override])
	# a log fence across the forest on both sides so the car has no way round
	var bark := Mats.get_mat("bark")
	for side in [-1.0, 1.0]:
		var x0: float = side * 6.2
		var x1: float = side * 70.0
		var cx: float = (x0 + x1) * 0.5
		var len: float = absf(x1 - x0)
		var lg := cyl(root, 0.32, 0.36, len, Vector3(cx, 0.45, z), bark, false, 8)
		lg.rotation.z = PI * 0.5
		var lg2 := cyl(root, 0.28, 0.3, len, Vector3(cx, 1.05, z + 0.1), bark, false, 8)
		lg2.rotation.z = PI * 0.5
		box(root, Vector3(len, 1.5, 0.8), Vector3(cx, 0.75, z), Mats.get_mat("void"), true, "wood", 0.0, L_TREES).visible = false
		for i in int(len / 4.0):
			cyl(root, 0.1, 0.12, 1.7, Vector3(x0 + side * (2.0 + i * 4.0), 0.85, z - 0.35), bark)
	# a fallen tree half across the shoulder
	var ft := cyl(root, 0.35, 0.5, 13.0, Vector3(9.0, 0.5, z + 3.0), bark, false, 8)
	ft.rotation = Vector3(0, 0.5, PI * 0.5)
	add_spot("barrier", Vector3(7.5, 0.1, z + 4.0))

func set_barrier_open(on: bool, instant := false) -> void:
	_barrier_target = 1.0 if on else 0.0
	if instant: barrier_open = _barrier_target
	if barrier_gate: barrier_gate.position.x = barrier_open * 10.6
	if on and barrier_lamp:
		barrier_lamp.light_color = Color(0.2, 1.0, 0.35)
		var lm := get_node_or_null("Barrier/BarrierLamp") as MeshInstance3D
		if lm: (lm.material_override as StandardMaterial3D).emission = Color(0.2, 1.0, 0.35)

# ===================================================================== roadside
func _roadside() -> void:
	var root := Node3D.new()
	root.name = "Roadside"
	add_child(root)
	# telephone poles with sagging wires along the east side
	var poles: Array[Vector3] = []
	var z := ROAD_START_Z
	var wood := Mats.get_mat("bark")
	while z > ROAD_END_Z:
		var p := Vector3(road_x(z) + 8.2, 0, z)
		p.y = height(p.x, p.z)
		var pole := cyl(root, 0.13, 0.17, 8.5, p + Vector3(0, 4.25, 0), wood, false, 6)
		pole.rotation.z = rng.randf_range(-0.04, 0.04)
		box(root, Vector3(1.6, 0.12, 0.12), p + Vector3(0, 7.9, 0), wood, false)
		var sb := StaticBody3D.new()
		sb.collision_layer = L_TREES
		sb.set_meta("surface", "wood")
		var cs := CollisionShape3D.new()
		var cy := CylinderShape3D.new()
		cy.radius = 0.2
		cy.height = 6.0
		cs.shape = cy
		sb.position = p + Vector3(0, 3.0, 0)
		sb.add_child(cs)
		root.add_child(sb)
		poles.append(p)
		z -= 36.0
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.02, 0.02, 0.02)
	wm.roughness = 0.6
	for i in poles.size() - 1:
		if poles[i].distance_to(poles[i + 1]) > 50.0: continue
		if rng.randf() < 0.06: continue  # a broken span
		for wx in [-0.65, 0.65]:
			var a := poles[i] + Vector3(wx, 7.9, 0)
			var b := poles[i + 1] + Vector3(wx, 7.9, 0)
			var segs := 6
			var prev := a
			for s in range(1, segs + 1):
				var f := float(s) / segs
				var q := a.lerp(b, f) - Vector3(0, 0.9 * sin(f * PI), 0)
				var mi := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.015
				cm.bottom_radius = 0.015
				cm.height = prev.distance_to(q)
				cm.radial_segments = 3
				cm.rings = 1
				mi.mesh = cm
				mi.material_override = wm
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.visibility_range_end = 80.0
				root.add_child(mi)
				mi.look_at_from_position((prev + q) * 0.5, q, Vector3.UP if absf((q - prev).normalized().y) < 0.99 else Vector3.RIGHT)
				mi.rotate_object_local(Vector3.RIGHT, PI * 0.5)
				prev = q
	# road signs
	_sign(root, 980.0, -1, "المدينة  ٤٢ كم\nAL MADINA 42 km", Color(0.12, 0.35, 0.18))
	_sign(root, 760.0, -1, "حيوانات برية\nلمسافة ١٥ كم", Color(0.55, 0.42, 0.08))
	_sign(root, 420.0, -1, "السرعة ٨٠", Color(0.55, 0.55, 0.52))
	_sign(root, 120.0, 1, "محطة وقود\n٢٠٠ م", Color(0.12, 0.25, 0.5))
	_sign(root, -260.0, -1, "طريق مغلق\nللصيانة", Color(0.6, 0.12, 0.08))
	_sign(root, -420.0, -1, "المدينة  ٣٨ كم", Color(0.12, 0.35, 0.18))
	# abandoned vehicles
	var ruins := [[Vector3(7.8, 0, 540), 0.25], [Vector3(-7.5, 0, 230), 2.9], [Vector3(-8.4, 0, -60), 3.4], [Vector3(-24.0, 0, -158), 1.2],
		[Vector3(8.0, 0, -215), 0.15], [Vector3(-9.0, 0, -300), 2.6]]
	for rr in ruins:
		var p: Vector3 = rr[0]
		p.x += road_x(p.z)
		p.y = height(p.x, p.z)
		var n := prop("res://assets/props/car_ruin.glb", p, rr[1], 1.0, Vector3(1.9, 1.4, 4.3))
		if n == null:
			box(self, Vector3(1.8, 1.3, 4.2), p + Vector3(0, 0.65, 0), Mats.get_mat("rust"), true, "metal", rr[1])
		car_ruins.append(p)
		add_spot("roadside", p + Vector3(1.6, 0.1, 0).rotated(Vector3.UP, rr[1]))
	# a mailbox and a shrine of candles by the house turn-off (old memorial)
	box(root, Vector3(0.4, 0.3, 0.5), Vector3(5.2, 1.1, -21.0), Mats.get_mat("rust"), false)
	cyl(root, 0.04, 0.04, 1.0, Vector3(5.2, 0.5, -21.0), Mats.get_mat("wood"), false)

func _sign(root: Node, z: float, side: int, text: String, col: Color) -> void:
	var x := road_x(z) + side * 5.2
	var y := height(x, z)
	cyl(root, 0.05, 0.05, 2.6, Vector3(x, y + 1.3, z), Mats.get_mat("metal"), false, 6)
	var face := box(root, Vector3(1.6, 1.0, 0.04), Vector3(x, y + 2.5, z + 0.03), Mats.get_mat("painted_white"), false)
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.4
	m.metallic = 0.2
	face.material_override = m
	label3d(root, text, Vector3(x, y + 2.5, z + 0.06), 0.0, 52, Color(0.92, 0.9, 0.85), 0.005)
	road_signs.append(Vector3(x, y, z))

# ===================================================================== forest
func _clear(x: float, z: float) -> bool:
	var rx := road_x(z)
	if absf(x - rx) < 9.5 and z > ROAD_END_Z - 20.0: return true
	var v := Vector2(x, z)
	for r in [HOUSE_RECT.grow(5.0), LOT_RECT.grow(3.0), TUNNEL_RECT.grow(2.0), Rect2(0, -26, 34, 9), Rect2(-13, -345, 26, 30)]:
		if (r as Rect2).has_point(v): return true
	# trails: house -> tunnel, gas station -> forest
	if _near_poly(v, [Vector2(44, -26), Vector2(47, -90), Vector2(43, -160), Vector2(40, -224)], 2.6): return true
	if _near_poly(v, [Vector2(40, -316), Vector2(30, -322), Vector2(8, -326)], 2.6): return true
	return false

func _near_poly(v: Vector2, pts: Array, r: float) -> bool:
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var ab := b - a
		var t := clampf((v - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		if v.distance_to(a + ab * t) < r: return true
	return false

func _tree_mesh(variant: int, hi: bool) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = 100 + variant
	var hgt := r.randf_range(13.0, 19.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.07
	trunk.bottom_radius = 0.32
	trunk.height = hgt
	trunk.radial_segments = 9 if hi else 5
	trunk.rings = 2 if hi else 1
	st.append_from(trunk, 0, Transform3D(Basis(), Vector3(0, hgt * 0.5 - 0.3, 0)))
	var mesh := st.commit()
	mesh.surface_set_material(0, Mats.get_mat("bark"))
	if variant == 2:   # a dead tree: bare branches only
		var sb := SurfaceTool.new()
		sb.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in (9 if hi else 5):
			var br := CylinderMesh.new()
			br.top_radius = 0.01
			br.bottom_radius = 0.07
			br.height = r.randf_range(1.8, 3.6)
			br.radial_segments = 4
			br.rings = 1
			var yy := r.randf_range(hgt * 0.35, hgt * 0.9)
			var bs := Basis(Vector3.UP, r.randf() * TAU) * Basis(Vector3.RIGHT, r.randf_range(0.7, 1.2))
			sb.append_from(br, 0, Transform3D(bs, Vector3(0, yy, 0) + bs * Vector3(0, br.height * 0.5, 0)))
		sb.commit(mesh)
		mesh.surface_set_material(1, Mats.get_mat("bark"))
		return mesh
	var sf := SurfaceTool.new()
	sf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var layers := 8 if hi else 4
	for i in layers:
		var f := float(i) / float(layers - 1)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = lerpf(2.9, 0.6, f) * r.randf_range(0.8, 1.1)
		cone.height = lerpf(3.4, 1.6, f)
		cone.radial_segments = 9 if hi else 6
		cone.rings = 1
		cone.cap_bottom = false
		var bs := Basis(Vector3.UP, r.randf() * TAU) * Basis(Vector3.RIGHT, r.randf_range(-0.08, 0.08))
		sf.append_from(cone, 0, Transform3D(bs, Vector3(r.randf_range(-0.15, 0.15), lerpf(hgt * 0.38, hgt - 0.7, f), r.randf_range(-0.15, 0.15))))
	sf.generate_normals()
	sf.commit(mesh)
	mesh.surface_set_material(1, Mats.get_mat("foliage") if variant < 3 else Mats.get_mat("foliage_dead"))
	return mesh

func _forest() -> void:
	var meshes := []
	for v in 4:
		meshes.append([_tree_mesh(v, true), _tree_mesh(v, false)])
	var CH := 48.0
	var buckets := {}
	var bodies := {}
	var trunk_shape := CylinderShape3D.new()
	trunk_shape.radius = 0.36
	trunk_shape.height = 7.0
	var sp := 6.6
	var nx := int((X1 - X0) / sp)
	var nz := int((Z1 - Z0) / sp)
	var dens := FastNoiseLite.new()
	dens.seed = 77
	dens.frequency = 0.02
	for j in nz:
		for i in nx:
			var x := X0 + 4.0 + i * sp + rng.randf_range(-2.4, 2.4)
			var z := Z0 + 4.0 + j * sp + rng.randf_range(-2.4, 2.4)
			if x < X0 + 2.0 or x > X1 - 2.0: continue
			if _clear(x, z): continue
			# the drive section: forest only near the road
			if z > 170.0 and absf(x - road_x(z)) > 85.0: continue
			if dens.get_noise_2d(x, z) < -0.45 and rng.randf() < 0.7: continue  # small clearings
			var y := height(x, z) - 0.15
			var variant := 0 if rng.randf() < 0.45 else 1
			if rng.randf() < 0.08: variant = 2
			elif rng.randf() < 0.1: variant = 3
			var sc := rng.randf_range(0.75, 1.25)
			var cx := int(floor((x - X0) / CH))
			var cz := int(floor((z - Z0) / CH))
			var key := "%d_%d_%d" % [cx, cz, variant]
			if not buckets.has(key): buckets[key] = []
			var center := Vector3(X0 + (cx + 0.5) * CH, 0, Z0 + (cz + 0.5) * CH)
			buckets[key].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(x, y, z) - center))
			var bkey := "%d_%d" % [cx, cz]
			if not bodies.has(bkey):
				var b := StaticBody3D.new()
				b.collision_layer = L_TREES
				b.set_meta("surface", "grass")
				add_child(b)
				bodies[bkey] = b
			var cs := CollisionShape3D.new()
			cs.shape = trunk_shape
			cs.position = Vector3(x, y + 3.2, z)
			(bodies[bkey] as StaticBody3D).add_child(cs)
			var hk := "%d,%d" % [int(floor(x / 8.0)), int(floor(z / 8.0))]
			if not _tree_hash.has(hk): _tree_hash[hk] = []
			_tree_hash[hk].append(Vector2(x, z))
	var near_end := 55.0 if quality >= 1 else 38.0
	var far_end := 120.0 if quality >= 1 else 85.0
	for key in buckets:
		var parts: PackedStringArray = key.split("_")
		var center := Vector3(X0 + (int(parts[0]) + 0.5) * CH, 0, Z0 + (int(parts[1]) + 0.5) * CH)
		var list: Array = buckets[key]
		for lod in 2:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = meshes[int(parts[2])][lod]
			mm.instance_count = list.size()
			for k in list.size(): mm.set_instance_transform(k, list[k])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.position = center
			if lod == 0:
				mmi.visibility_range_end = near_end
				mmi.visibility_range_end_margin = 4.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			else:
				mmi.visibility_range_begin = near_end
				mmi.visibility_range_end = far_end
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)

func tree_near(p: Vector2, r: float) -> bool:
	var cx := int(floor(p.x / 8.0))
	var cz := int(floor(p.y / 8.0))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var k := "%d,%d" % [cx + dx, cz + dz]
			if not _tree_hash.has(k): continue
			for t in _tree_hash[k]:
				if (t as Vector2).distance_to(p) < r: return true
	return false

func _undergrowth() -> void:
	# bushes (low blobs) and grass tufts near the playable area, logs and rocks
	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.8
	bush_mesh.height = 1.0
	bush_mesh.radial_segments = 8
	bush_mesh.rings = 4
	bush_mesh.material = Mats.get_mat("bush")
	var grass := _grass_mesh()
	var CH := 32.0
	var r := RandomNumberGenerator.new()
	r.seed = seed + 5
	var zmin := -480.0
	var zmax := 260.0
	var cz := zmin
	while cz < zmax:
		var cx := -140.0
		while cx < 140.0:
			var center := Vector3(cx + CH * 0.5, 0, cz + CH * 0.5)
			var bl: Array[Transform3D] = []
			var gl: Array[Transform3D] = []
			for i in (14 if quality >= 1 else 8):
				var x := cx + r.randf() * CH
				var z := cz + r.randf() * CH
				if _clear(x, z) and not (absf(x - road_x(z)) > 7.5 and absf(x - road_x(z)) < 10.0): continue
				var s := r.randf_range(0.6, 1.4)
				bl.append(Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(s * 1.3, s * 0.8, s)), Vector3(x, height(x, z) + 0.15, z) - center))
			for i in (90 if quality >= 1 else 40):
				var x := cx + r.randf() * CH
				var z := cz + r.randf() * CH
				var rx := absf(x - road_x(z))
				if rx < 5.4: continue
				if HOUSE_RECT.grow(0.5).has_point(Vector2(x, z)) or LOT_RECT.has_point(Vector2(x, z)) or TUNNEL_RECT.has_point(Vector2(x, z)): continue
				var s := r.randf_range(0.7, 1.5)
				gl.append(Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(x, height(x, z), z) - center))
			for pair in [[bush_mesh, bl, 60.0], [grass, gl, 32.0]]:
				var lst: Array = pair[1]
				if lst.is_empty(): continue
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = pair[0]
				mm.instance_count = lst.size()
				for k in lst.size(): mm.set_instance_transform(k, lst[k])
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.position = center
				mmi.visibility_range_end = pair[2]
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mmi)
			cx += CH
		cz += CH
	# fallen logs and rocks with collision
	for i in 45:
		var x := r.randf_range(-130, 130)
		var z := r.randf_range(-470, 200)
		if _clear(x, z): continue
		var y := height(x, z)
		if r.randf() < 0.5:
			var lg := cyl(self, 0.25, 0.32, r.randf_range(3.0, 6.0), Vector3(x, y + 0.25, z), Mats.get_mat("bark"), false, 7)
			lg.rotation = Vector3(0, r.randf() * TAU, PI * 0.5)
			var sb := StaticBody3D.new()
			sb.collision_layer = L_TREES
			sb.set_meta("surface", "wood")
			var cs := CollisionShape3D.new()
			var cap := CylinderShape3D.new()
			cap.radius = 0.3
			cap.height = (lg.mesh as CylinderMesh).height
			cs.shape = cap
			sb.add_child(cs)
			lg.add_child(sb)
		else:
			var rk := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = r.randf_range(0.5, 1.2)
			sm.height = sm.radius * 1.3
			sm.radial_segments = 8
			sm.rings = 4
			rk.mesh = sm
			rk.material_override = Mats.get_mat("rock")
			rk.position = Vector3(x, y, z)
			rk.rotation = Vector3(r.randf(), r.randf(), r.randf())
			add_child(rk)

func _grass_mesh() -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = 9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for b in 7:
		var bs := Basis(Vector3.UP, r.randf() * TAU)
		var off := Vector3(r.randf_range(-0.25, 0.25), 0, r.randf_range(-0.25, 0.25))
		var h := r.randf_range(0.35, 0.7)
		var lean := r.randf_range(0.0, 0.2)
		var p := [Vector3(-0.035, 0, 0), Vector3(0.035, 0, 0), Vector3(-0.02, h * 0.5, lean * 0.4), Vector3(0.02, h * 0.5, lean * 0.4), Vector3(0, h, lean)]
		var col := [Color(0.04, 0.05, 0.025), Color(0.04, 0.05, 0.025), Color(0.07, 0.09, 0.04), Color(0.07, 0.09, 0.04), Color(0.11, 0.12, 0.06)]
		for k in [0, 1, 2, 1, 3, 2, 2, 3, 4]:
			st.set_color(col[k])
			st.add_vertex(bs * p[k] + off)
	var m := st.commit()
	m.surface_set_material(0, Mats.get_mat("grass"))
	return m

func _bounds() -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = L_WORLD | L_TREES
	sb.set_meta("surface", "grass")
	add_child(sb)
	var walls := [[Vector3(X0 + 6, 20, (Z0 + Z1) * 0.5), Vector3(1, 60, Z1 - Z0)], [Vector3(X1 - 6, 20, (Z0 + Z1) * 0.5), Vector3(1, 60, Z1 - Z0)],
		[Vector3(0, 20, Z0 + 6), Vector3(X1 - X0, 60, 1)], [Vector3(0, 20, Z1 - 6), Vector3(X1 - X0, 60, 1)]]
	for w in walls:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = w[1]
		cs.shape = bs
		cs.position = w[0]
		sb.add_child(cs)

# ===================================================================== navigation graph (the creature)
func _gp(p: Vector3) -> int:
	_gid += 1
	graph.add_point(_gid, p)
	return _gid

func _seg_clear(a: Vector3, b: Vector3) -> bool:
	var n := int(a.distance_to(b) / 1.0) + 1
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		var v := Vector2(p.x, p.z)
		if p.y > -1.0:
			for s in solids:
				if s.has_point(v): return false
			if tree_near(v, 0.75): return false
			if in_hole(v.x, v.y) and p.y > -0.5: return false
	return true

func _link(a: int, b: int) -> void:
	if a != b and not graph.are_points_connected(a, b): graph.connect_points(a, b)

func _graph() -> void:
	graph.clear()
	_gid = 0
	# forest grid
	var S := 14.0
	var grid := {}
	var gx := -140.0
	while gx <= 140.0:
		var gz := -470.0
		while gz <= 260.0:
			var x := gx
			var z := gz
			var v := Vector2(x, z)
			var bad := false
			for s in solids:
				if s.grow(1.0).has_point(v): bad = true
			if in_hole(x, z) or tree_near(v, 1.2): bad = true
			if not bad:
				grid[Vector2i(int(gx), int(gz))] = _gp(Vector3(x, height(x, z), z))
			gz += S
		gx += S
	for k in grid:
		var kk: Vector2i = k
		for d in [Vector2i(int(S), 0), Vector2i(0, int(S)), Vector2i(int(S), int(S)), Vector2i(int(S), -int(S))]:
			var o: Vector2i = kk + d
			if grid.has(o) and _seg_clear(graph.get_point_position(grid[kk]), graph.get_point_position(grid[o])):
				_link(grid[kk], grid[o])
	# road nodes on both shoulders
	var prev := [-1, -1]
	var z2 := 260.0
	while z2 >= -480.0:
		var ids := []
		for side in [-1.0, 1.0]:
			var p := Vector3(road_x(z2) + side * 5.0, 0.0, z2)
			p.y = height(p.x, p.z)
			ids.append(_gp(p))
		_link(ids[0], ids[1])
		if prev[0] >= 0:
			_link(prev[0], ids[0])
			_link(prev[1], ids[1])
		prev = ids
		z2 -= 12.0
	# house: porch, rooms, doorways
	var fy := 0.45
	var hp := {}
	for e in [["porch", Vector3(32.0, 0.3, -21.0)], ["front", Vector3(33.0, fy, -22.5)], ["living", Vector3(38.0, fy, -22.5)], ["kitchen", Vector3(38.0, fy, -16.5)],
			["hall_s", Vector3(43.0, fy, -23.0)], ["hall_m", Vector3(43.0, fy, -19.5)], ["hall_n", Vector3(43.0, fy, -16.0)],
			["bed1", Vector3(47.0, fy, -23.5)], ["bath", Vector3(46.5, fy, -19.5)], ["bed2", Vector3(47.0, fy, -16.0)], ["back", Vector3(38.0, fy, -12.8)]]:
		hp[e[0]] = _gp(e[1])
	for e in [["porch", "front", ""], ["front", "living", "h_front"], ["living", "kitchen", ""], ["living", "hall_s", "h_living"], ["kitchen", "hall_n", "h_kitchen"],
			["hall_s", "hall_m", ""], ["hall_m", "hall_n", ""], ["hall_s", "bed1", "h_bed1"], ["hall_m", "bath", "h_bath"], ["hall_n", "bed2", "h_bed2"], ["kitchen", "back", "h_back"]]:
		_link(hp[e[0]], hp[e[1]])
		if e[2] != "": graph_doors[hp[e[1]] if e[1] != "front" else hp[e[0]]] = e[2]
	graph_doors[hp["front"]] = "h_front"
	graph_doors[hp["back"]] = "h_back"
	# gas station
	var sp := {}
	for e in [["front", Vector3(-25.5, 0.15, -140.0)], ["shop", Vector3(-32.0, 0.15, -140.0)], ["office", Vector3(-38.5, 0.15, -137.5)], ["ws_door", Vector3(-33.5, 0.15, -144.0)], ["ws", Vector3(-36.0, 0.15, -150.0)]]:
		sp[e[0]] = _gp(e[1])
	_link(sp["front"], sp["shop"]); _link(sp["shop"], sp["office"]); _link(sp["shop"], sp["ws_door"]); _link(sp["ws_door"], sp["ws"])
	graph_doors[sp["shop"]] = "s_front"
	graph_doors[sp["office"]] = "s_office"
	graph_doors[sp["ws"]] = "s_workshop"
	# tunnel
	var y := TUNNEL_Y
	var tp := {}
	for e in [["a_top", Vector3(40.0, 0.0, -223.0)], ["a_bot", Vector3(40.0, y, -242.0)], ["c1", Vector3(40.0, y, -257.0)], ["c2", Vector3(40.0, y, -271.0)],
			["c3", Vector3(40.0, y, -288.0)], ["b_bot", Vector3(40.0, y, -298.0)], ["b_top", Vector3(40.0, 0.0, -317.0)],
			["storage", Vector3(45.5, y, -257.0)], ["maint", Vector3(34.0, y, -271.0)], ["control", Vector3(46.5, y, -288.0)]]:
		tp[e[0]] = _gp(e[1])
	for e in [["a_top", "a_bot"], ["a_bot", "c1"], ["c1", "c2"], ["c2", "c3"], ["c3", "b_bot"], ["b_bot", "b_top"], ["c1", "storage"], ["c2", "maint"], ["c3", "control"]]:
		_link(tp[e[0]], tp[e[1]])
	graph_doors[tp["storage"]] = "t_storage"
	graph_doors[tp["maint"]] = "t_maint"
	graph_doors[tp["control"]] = "t_control"
	# tie the sites to the forest/road graph
	for id in [hp["porch"], hp["back"], sp["front"], tp["a_top"], tp["b_top"]]:
		_tie(id, 3)

func _tie(id: int, n: int) -> void:
	var p := graph.get_point_position(id)
	var best := []
	for other in graph.get_point_ids():
		if other == id or graph.get_point_connections(other).size() == 0 and other > id: continue
		var q := graph.get_point_position(other)
		if q.y < -2.0: continue
		var d := p.distance_to(q)
		if d < 30.0 and d > 0.5: best.append([d, other])
	best.sort_custom(func(a, b): return a[0] < b[0])
	var made := 0
	for b in best:
		if made >= n: break
		if _seg_clear(p + Vector3(0, 0.5, 0), graph.get_point_position(b[1]) + Vector3(0, 0.5, 0)) or b[0] < 6.0:
			_link(id, b[1])
			made += 1
	if made == 0 and best.size() > 0: _link(id, best[0][1])

func nearest_node(p: Vector3) -> int:
	return graph.get_closest_point(p)

func path(a: Vector3, b: Vector3) -> PackedVector3Array:
	var ia := graph.get_closest_point(a)
	var ib := graph.get_closest_point(b)
	if ia < 0 or ib < 0: return PackedVector3Array([b])
	var pts := graph.get_point_path(ia, ib)
	pts.append(b)
	return pts

## Doors that must be open for the creature's path (locked doors close their graph node).
func refresh_graph_doors() -> void:
	for gid in graph_doors:
		var d: Door = doors.get(graph_doors[gid])
		graph.set_point_disabled(gid, d != null and d.locked)

# ===================================================================== per-frame
func _process(dt: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for f in flicker:
		var l: Light3D = f[0]
		if not is_instance_valid(l): continue
		var base: float = f[1]
		var sp: float = f[2]
		var ph: float = f[3]
		var n := sin(t * sp + ph) * 0.5 + sin(t * sp * 2.7 + ph * 3.1) * 0.35 + sin(t * sp * 7.3) * 0.15
		var on := 1.0 if n > -0.35 else 0.0
		if base > 0.0: l.light_energy = base * on * (0.75 + 0.25 * n)
		if f[4] != null: (f[4] as StandardMaterial3D).emission_energy_multiplier = 3.0 * on
	if absf(barrier_open - _barrier_target) > 0.0001:
		barrier_open = move_toward(barrier_open, _barrier_target, dt * 0.2)
		if barrier_gate: barrier_gate.position.x = barrier_open * 10.6

func set_station_power(on: bool) -> void:
	for s in station_lights:
		var l: Light3D = s[0]
		l.light_energy = s[2] if on else 0.0
		if s[1] != null: (s[1] as StandardMaterial3D).emission_energy_multiplier = 3.5 if on else 0.0
		if on and s[1] == null: flicker.append([l, s[2], 5.0, 0.5, null])
	for n in get_tree().get_nodes_in_group("_none"): pass
	var st := get_node_or_null("Station")
	if st:
		for c in st.get_children():
			if c.has_meta("screen"):
				((c.get_meta("screen") as MeshInstance3D).material_override as StandardMaterial3D).emission_energy_multiplier = 2.0 if on else 0.0

func set_radio_on(on: bool) -> void:
	if radio_light: radio_light.light_energy = 0.8 if on else 0.0
	var st := get_node_or_null("Station")
	if st == null: return
	for c in st.get_children():
		if c.has_meta("dial"):
			((c.get_meta("dial") as MeshInstance3D).material_override as StandardMaterial3D).emission_energy_multiplier = 2.5 if on else 0.0

func set_switch(i: int, up: bool) -> void:
	if i < switch_nodes.size(): (switch_nodes[i] as Node3D).rotation.z = -0.5 if up else 0.5

func set_lever(down: bool) -> void:
	if lever_node: lever_node.rotation.z = -0.6 if down else 0.6

func set_clue(text: String) -> void:
	var l := find_child("ClueLabel", true, false) as Label3D
	if l: l.text = text

func set_tunnel_power(on: bool) -> void:
	for l in tunnel_lights:
		(l as OmniLight3D).light_energy = 0.9 if on else (l as OmniLight3D).light_energy
	if panel_lamp: panel_lamp.light_color = Color(0.2, 1.0, 0.35) if on else Color(1.0, 0.25, 0.15)
