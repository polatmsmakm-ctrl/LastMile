class_name Car
extends CharacterBody3D
## The friends' car (the owner's Land Cruiser model + its cabin). Four seats, driven on the
## driver's phone and followed everywhere else. It breaks down on cue and is the way out:
## the parts go in under the hood, the fuel at the cap, the fuse under the dash.

signal crank_done(ok: bool)

const SCALE := 0.9
const CABIN_AT := Vector3(0.0, 0.5, 0.15)
const SEAT_EYES := [Vector3(0.42, 1.5, -0.32), Vector3(-0.42, 1.5, -0.32), Vector3(0.42, 1.52, -1.22), Vector3(-0.42, 1.52, -1.22)]
const SEAT_DOORS := [Vector3(1.6, 0.0, -0.2), Vector3(-1.6, 0.0, -0.2), Vector3(1.6, 0.0, -1.2), Vector3(-1.6, 0.0, -1.2)]
const HOOD := Vector3(0.0, 1.0, 2.75)
const FUEL_CAP := Vector3(-1.05, 1.0, -1.5)
const FUSE_BOX := Vector3(1.25, 0.9, 0.55)
const TOP := [17.0, 23.0]   # m/s: the breakdown zone caps it lower
const ACCEL := 4.2
const BRAKE := 11.0
const COAST := 1.6
const TURN := 0.75
const WHEEL_R := 0.41

var speed := 0.0
var steer := 0.0
var engine := "running"   # running / failing / dead / cranking
var lights_on := true
var interior_on := false
var hood_open := false
var radio_station := 1    # 0 off, 1.. stations
var driver := ""          # who drives ("" = nobody)
var seats := ["", "", "", ""]
var driver_local := false
var show_cabin := false
var power := 1.0          # 0 dead battery .. 1 fine (lights, radio, dash)
var fail_t := -1.0
var max_speed := 17.0
var model: Node3D
var body_node: Node3D
var inside: Node3D
var steer_node: Node3D
var wheels := []
var spin := 0.0
var lean := Vector2.ZERO
var bob := 0.0
var bob_v := 0.0
var _prev_speed := 0.0
var lights: Array[SpotLight3D] = []
var lamp_mat: StandardMaterial3D
var tail_mat: StandardMaterial3D
var dome: OmniLight3D
var dash_label: Label3D
var dash_glow: OmniLight3D
var engine_snd: AudioStreamPlayer3D
var radio_snd: AudioStreamPlayer3D
var static_snd: AudioStreamPlayer3D
var door_node: Node3D
var door_open := 0.0
var _door_target := 0.0
var hood_node: Node3D
var _rx_at := Vector3.INF
var _rx_yaw := 0.0
var _rx_v := Vector3.ZERO
var _rx_t := 0.0
var _t := 0.0
var _flick := 0.0
var installed := {}       # part -> true (visual bits under the hood)
var _part_nodes := {}

const STATIONS := [["", ""], ["FM 91.3", "radio"], ["FM 104.7", "station_pad_loop"], ["AM 612", "station_talk_loop"], ["FM 88.0", "static_loop"]]

func setup() -> void:
	collision_layer = World.L_CAR
	collision_mask = World.L_WORLD | World.L_TREES
	floor_snap_length = 0.6
	floor_max_angle = deg_to_rad(40.0)
	safe_margin = 0.04
	for sx in [-0.55, 0.55]:
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.4
		cap.height = 4.0
		cs.shape = cap
		cs.rotation.x = PI / 2.0
		cs.position = Vector3(sx, 0.42, 0.0)
		add_child(cs)
	var cab := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.75, 1.1, 4.0)
	cab.shape = bs
	cab.position = Vector3(0, 1.3, 0)
	add_child(cab)
	model = Node3D.new()
	add_child(model)
	var ps := load("res://assets/props/car_drive.glb") as PackedScene if ResourceLoader.exists("res://assets/props/car_drive.glb") else null
	if ps:
		body_node = ps.instantiate() as Node3D
		body_node.scale = Vector3.ONE * SCALE
		model.add_child(body_node)
		for nm in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
			var w := body_node.find_child(nm, true, false) as Node3D
			if w: wheels.append([w, nm.begins_with("wheel_f")])
		door_node = body_node.find_child("door_l", true, false) as Node3D
	else:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.8, 1.4, 4.3)
		mi.mesh = bm
		mi.material_override = Mats.get_mat("painted_red")
		mi.position.y = 1.0
		model.add_child(mi)
	inside = Node3D.new()
	inside.visible = false
	model.add_child(inside)
	if ResourceLoader.exists("res://assets/props/cabin.glb"):
		var cab_m := (load("res://assets/props/cabin.glb") as PackedScene).instantiate() as Node3D
		cab_m.position = CABIN_AT
		inside.add_child(cab_m)
		steer_node = cab_m.find_child("steer", true, false) as Node3D
	_trim()
	_lamps()
	_dash()
	_hood()
	engine_snd = Sfx.emitter("engine", model, -6.0, 45.0)
	engine_snd.position = Vector3(0, 0.8, 1.8)
	engine_snd.play()
	radio_snd = AudioStreamPlayer3D.new()
	radio_snd.bus = "SFX"
	Sfx.setup3d(radio_snd, 14.0)
	radio_snd.position = Vector3(0, 1.1, 0.5)
	radio_snd.volume_db = -8.0
	model.add_child(radio_snd)
	static_snd = Sfx.emitter("static_loop", model, -14.0, 10.0)
	static_snd.position = Vector3(0, 1.1, 0.5)
	set_station(1)

func _trim() -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.07, 0.065, 0.06)
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var parts := [
		[Vector3(1.62, 0.03, 2.2), Vector3(0, 1.66, -0.6), 0.0],
		[Vector3(0.07, 0.6, 0.09), Vector3(0.78, 1.43, 0.63), -0.65],
		[Vector3(0.07, 0.6, 0.09), Vector3(-0.78, 1.43, 0.63), -0.65],
		[Vector3(0.07, 0.7, 0.13), Vector3(0.8, 1.32, -0.78), 0.0],
		[Vector3(0.07, 0.7, 0.13), Vector3(-0.8, 1.32, -0.78), 0.0],
		[Vector3(1.6, 0.06, 0.08), Vector3(0, 1.64, 0.46), 0.0],
		[Vector3(1.5, 0.5, 0.12), Vector3(0, 0.85, -0.95), 0.0],   # back of the front seats
		[Vector3(1.5, 0.12, 0.6), Vector3(0, 0.75, -1.3), 0.0],    # rear bench
		[Vector3(1.5, 0.6, 0.12), Vector3(0, 1.05, -1.62), -0.15],
	]
	for e in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = e[0]
		bm.material = m
		mi.mesh = bm
		mi.position = e[1]
		mi.rotation.x = e[2]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inside.add_child(mi)

func _soft_tex() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	return gt

func _glow_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = _soft_tex()
	m.albedo_color = c
	return m

func _lamps() -> void:
	for sx in [-0.62, 0.62]:
		var l := SpotLight3D.new()
		l.position = Vector3(sx, 0.9, 2.5)
		l.rotation = Vector3(-0.09, PI, 0)
		l.light_color = Color(1.0, 0.93, 0.8)
		l.spot_range = 48.0
		l.spot_angle = 32.0
		l.spot_angle_attenuation = 0.7
		l.light_energy = 9.0
		l.shadow_enabled = sx > 0.0
		l.light_volumetric_fog_energy = 1.2
		model.add_child(l)
		lights.append(l)
	lamp_mat = _glow_mat(Color(1.0, 0.95, 0.82, 0.9))
	tail_mat = _glow_mat(Color(1.0, 0.08, 0.05, 0.8))
	for sx in [-1.0, 1.0]:
		for e in [[lamp_mat, Vector3(sx * 0.68, 0.92, 2.42), 0.5], [tail_mat, Vector3(sx * 0.74, 1.02, -2.42), 0.4]]:
			var mi := MeshInstance3D.new()
			var q := QuadMesh.new()
			q.size = Vector2(e[2], e[2])
			q.material = e[0]
			mi.mesh = q
			mi.position = e[1]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			model.add_child(mi)
	dome = OmniLight3D.new()
	dome.position = Vector3(0, 1.55, -0.5)
	dome.light_color = Color(1.0, 0.82, 0.6)
	dome.omni_range = 2.4
	dome.light_energy = 0.0
	model.add_child(dome)

func _dash() -> void:
	dash_label = Label3D.new()
	dash_label.position = Vector3(0.42, 1.08, 0.42)
	dash_label.rotation = Vector3(-0.5, PI, 0)
	dash_label.pixel_size = 0.0006
	dash_label.font_size = 40
	dash_label.modulate = Color(0.95, 0.65, 0.3)
	dash_label.outline_size = 0
	dash_label.shaded = false
	dash_label.no_depth_test = false
	var f := UIKit.font()
	if f: dash_label.font = f
	inside.add_child(dash_label)
	dash_glow = OmniLight3D.new()
	dash_glow.position = Vector3(0.3, 1.25, 0.35)
	dash_glow.light_color = Color(1.0, 0.6, 0.3)
	dash_glow.omni_range = 0.9
	dash_glow.light_energy = 0.25
	inside.add_child(dash_glow)

func _hood() -> void:
	# a dark lid over the engine bay that lifts when the hood is opened, and slots for the parts
	hood_node = Node3D.new()
	hood_node.position = Vector3(0, 1.22, 1.35)
	model.add_child(hood_node)
	var lid := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.6, 0.04, 1.3)
	lid.mesh = bm
	lid.material_override = Mats.get_mat("black_plastic")
	lid.position = Vector3(0, 0.0, 0.65)
	lid.visible = false
	hood_node.add_child(lid)
	var bay := Node3D.new()
	bay.position = Vector3(0, 1.05, 1.9)
	bay.name = "Bay"
	model.add_child(bay)
	var defs := {"battery": [Vector3(0.45, 0.0, 0.0), Vector3(0.3, 0.22, 0.2), "black_plastic"],
		"engine_part": [Vector3(-0.2, 0.0, 0.25), Vector3(0.5, 0.06, 0.06), "rubber"],
		"fuse": [Vector3(0.6, 0.12, -0.25), Vector3(0.05, 0.05, 0.08), "painted_red"]}
	for k in defs:
		var d: Array = defs[k]
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = d[1]
		mi.mesh = b
		mi.material_override = Mats.get_mat(d[2])
		mi.position = d[0]
		mi.visible = false
		bay.add_child(mi)
		_part_nodes[k] = mi

func set_installed(part: String) -> void:
	installed[part] = true
	if _part_nodes.has(part): (_part_nodes[part] as Node3D).visible = true

func set_hood(open: bool) -> void:
	hood_open = open
	var lid := hood_node.get_child(0) as Node3D
	lid.visible = open
	hood_node.rotation.x = -1.1 if open else 0.0

func set_station(i: int) -> void:
	radio_station = clampi(i, 0, STATIONS.size() - 1)
	if radio_station == 0 or power < 0.3:
		radio_snd.stop()
		return
	var s := Sfx.loop(STATIONS[radio_station][1])
	if s and radio_snd.stream != s:
		radio_snd.stream = s
	if s and not radio_snd.playing: radio_snd.play()

func next_station() -> void:
	Sfx.play3d("tune_sweep", global_position + Vector3(0, 1.1, 0), -10.0, 1.0, 10.0)
	set_station((radio_station + 1) % STATIONS.size())

func station_name() -> String:
	return "الراديو مطفي" if radio_station == 0 else STATIONS[radio_station][0]

func fwd() -> Vector3:
	return global_transform.basis.z

func seat_eye(i: int) -> Vector3:
	return model.global_transform * SEAT_EYES[clampi(i, 0, 3)]

func seat_door(i: int) -> Vector3:
	return global_transform * SEAT_DOORS[clampi(i, 0, 3)]

func hood_pos() -> Vector3:
	return global_transform * HOOD

func fuel_pos() -> Vector3:
	return global_transform * FUEL_CAP

func fuse_pos() -> Vector3:
	return global_transform * FUSE_BOX

func show_inside(on: bool) -> void:
	show_cabin = on
	inside.visible = on

# ----------------------------------------------------------------- driving (driver's phone)
func drive(dt: float, throttle: float, brake: float, steer_in: float) -> void:
	driver_local = true
	var can := engine == "running" or engine == "failing"
	var top := max_speed
	if engine == "failing": top = minf(top, maxf(2.0, speed - 0.0))
	if can and throttle > 0.0:
		speed = minf(speed + ACCEL * throttle * dt, top)
	elif brake > 0.0:
		if speed > 0.1: speed = maxf(0.0, speed - BRAKE * brake * dt)
		elif can: speed = maxf(speed - 2.0 * dt, -4.0)
		else: speed = move_toward(speed, 0.0, BRAKE * dt)
	else:
		speed = move_toward(speed, 0.0, COAST * dt * (3.0 if not can else 1.0))
	if engine == "failing": speed = move_toward(speed, 0.0, dt * 2.4)
	steer = move_toward(steer, steer_in, dt * 2.0)
	var turn := steer * TURN * clampf(absf(speed) / 5.0, 0.0, 1.0) * signf(speed if absf(speed) > 0.05 else 1.0)
	rotate_y(-turn * dt * 1.6)
	var v := fwd() * speed
	velocity.x = v.x
	velocity.z = v.z
	if is_on_floor(): velocity.y = -0.5
	else: velocity.y -= 18.0 * dt
	move_and_slide()
	if get_slide_collision_count() > 0:
		for i in get_slide_collision_count():
			var c := get_slide_collision(i)
			if absf(c.get_normal().y) < 0.5 and absf(speed) > 3.0:
				speed *= 0.3
				Sfx.play3d("drop", global_position, 4.0, 0.6, 30.0)
				G.vibrate(60, 0.8)
				break

## Other phones: follow the driver's reports with dead reckoning.
func follow(pos: Vector3, yaw: float, spd: float, dt: float) -> void:
	driver_local = false
	if _rx_at != Vector3.INF and pos.distance_to(_rx_at) > 0.001:
		var age := maxf(_rx_t, 0.03)
		_rx_v = (pos - _rx_at) / age
	if pos != _rx_at:
		_rx_at = pos
		_rx_yaw = yaw
		_rx_t = 0.0
	speed = spd

func _physics_process(dt: float) -> void:
	_t += dt
	if not driver_local and _rx_at != Vector3.INF:
		_rx_t += dt
		var want := _rx_at + _rx_v * minf(_rx_t, 0.25)
		if global_position.distance_to(want) > 6.0: global_position = want
		else: global_position = global_position.lerp(want, minf(1.0, dt * 10.0))
		rotation.y = lerp_angle(rotation.y, _rx_yaw, minf(1.0, dt * 10.0))
	_visuals(dt)

func _visuals(dt: float) -> void:
	spin += speed * dt / (WHEEL_R * SCALE)
	for w in wheels:
		var n: Node3D = w[0]
		n.rotation = Vector3(spin, steer * 0.5 if w[1] else 0.0, 0)
	if steer_node: steer_node.rotation.z = -steer * 2.2
	# suspension: a damped spring on the body, lean in turns and dip under braking
	var acc := (speed - _prev_speed) / maxf(dt, 0.001)
	_prev_speed = speed
	var want_lean := Vector2(clampf(-steer * absf(speed) * 0.006, -0.05, 0.05), clampf(-acc * 0.004, -0.05, 0.05))
	lean = lean.lerp(want_lean, minf(1.0, dt * 4.0))
	var road_n := sin(global_position.z * 0.9) * 0.5 + sin(global_position.z * 2.3 + 1.0) * 0.5
	var force := -bob * 90.0 - bob_v * 9.0 + road_n * absf(speed) * 0.08
	bob_v += force * dt
	bob += bob_v * dt
	bob = clampf(bob, -0.06, 0.06)
	if body_node:
		body_node.position.y = bob
		body_node.rotation = Vector3(lean.y, 0, lean.x)
	inside.position.y = bob
	inside.rotation = Vector3(lean.y, 0, lean.x)
	# engine pitch and volume
	if engine == "running" or engine == "failing":
		engine_snd.pitch_scale = 0.75 + absf(speed) / 22.0 * 0.9
		engine_snd.volume_db = -6.0 + absf(speed) * 0.25
		if engine == "failing":
			engine_snd.pitch_scale *= 0.85 + 0.25 * sin(_t * 9.0) * sin(_t * 3.1)
		if not engine_snd.playing: engine_snd.play()
	elif engine == "cranking":
		pass
	else:
		if engine_snd.playing: engine_snd.stop()
	# lights (flicker while it fails, dead without power)
	var lit := lights_on and power > 0.05 and engine != "dead"
	var e := 9.0 * power
	if engine == "failing":
		_flick -= dt
		if _flick <= 0.0: _flick = randf_range(0.04, 0.3)
		lit = lit and _flick > 0.08
	for l in lights:
		l.light_energy = e if lit else (0.6 * power if lights_on and power > 0.05 and engine == "dead" else 0.0)
	lamp_mat.albedo_color.a = 0.9 if lit else 0.0
	tail_mat.albedo_color.a = 0.8 if lit else 0.0
	dome.light_energy = 0.5 * power if interior_on else 0.0
	dash_glow.light_energy = 0.25 * power if engine != "dead" else 0.04 * power
	var kmh := int(absf(speed) * 3.6)
	if power > 0.2 and engine != "dead":
		dash_label.text = "%d\nكم/س" % kmh if engine == "running" else "%d\n⚠" % kmh
	else:
		dash_label.text = ""
	# radio: static while failing / no power
	if radio_station > 0 and power > 0.3 and engine != "dead":
		radio_snd.volume_db = -8.0
		static_snd.volume_db = -14.0 if radio_station == 4 else -60.0
		if engine == "failing":
			static_snd.volume_db = -4.0
			radio_snd.volume_db = -8.0 - randf() * 20.0
		if not static_snd.playing: static_snd.play()
	else:
		radio_snd.stop()
		static_snd.stop()
	if door_node:
		door_open = move_toward(door_open, _door_target, dt * 3.0)
		door_node.rotation.y = -door_open * 1.0

func open_door(dur := 1.0) -> void:
	_door_target = 1.0
	Sfx.play3d("car_door", global_position + global_transform.basis * Vector3(1, 1, 0), -2.0, 1.0, 25.0)
	get_tree().create_timer(dur).timeout.connect(func(): _door_target = 0.0)

## The engine dies: a scripted sequence of a few seconds (every phone plays it).
func start_breakdown() -> void:
	if engine != "running": return
	engine = "failing"
	Sfx.play3d("static_burst", global_position + Vector3(0, 1, 0), 0.0, 1.0, 12.0)
	get_tree().create_timer(5.5).timeout.connect(_die)

func _die() -> void:
	engine = "dead"
	Sfx.play3d("engine_fail", global_position + global_transform.basis * Vector3(0, 0.8, 1.8), 2.0, 1.0, 40.0)
	G.vibrate(120, 0.7)

## Turn the key: success decided by the match (all parts in), the sound is the same everywhere.
func crank(ok: bool) -> void:
	engine = "cranking"
	var p := Sfx.emitter("crank_loop", model, 0.0, 30.0)
	p.position = Vector3(0, 0.8, 1.8)
	p.play()
	var dur := 2.2 if ok else 2.6
	get_tree().create_timer(dur).timeout.connect(func():
		p.queue_free()
		if ok:
			engine = "running"
			Sfx.play3d("car_start", global_position, 0.0, 1.0, 50.0)
		else:
			engine = "dead"
			Sfx.play3d("sputter", global_position + global_transform.basis * Vector3(0, 0.8, 1.8), 2.0, 1.0, 40.0)
		crank_done.emit(ok))

func horn() -> void:
	if power > 0.2: Sfx.play3d("horn", global_position + global_transform.basis * Vector3(0, 1, 2), 4.0, 1.0, 90.0)

func state_row() -> Array:
	return [snappedf(global_position.x, 0.01), snappedf(global_position.y, 0.01), snappedf(global_position.z, 0.01), snappedf(rotation.y, 0.001), snappedf(speed, 0.01), snappedf(steer, 0.01), 1 if lights_on else 0]
