class_name Player
extends CharacterBody3D
## The local first-person survivor: movement, camera, flashlight, hands, footsteps, breathing.
## Health states come from the match authority; this node only moves and shows them.

signal noise(pos: Vector3, radius: float)

const EYE := 1.62
const EYE_CROUCH := 1.05
const EYE_DOWN := 0.42
const WALK := 1.75
const RUN := 3.3
const SPRINT := 5.2
const CROUCH := 1.05
const CRAWL := 0.55
const ACCEL := 9.0
const DECEL := 11.0
const JUMP := 4.0
const GRAV := 15.0
const STAMINA := 9.0
const BATTERY_SECS := 260.0

var world: World
var cam: Camera3D
var head: Node3D
var flash: SpotLight3D
var flash_pivot: Node3D
var hands: Node3D
var right_hand: Node3D
var left_hand: Node3D
var held_mesh: Node3D
var held_kind := ""
var yaw := PI
var pitch := 0.0
var move_in := Vector2.ZERO
var look_in := Vector2.ZERO
var want_sprint := false
var crouching := false
var jump_req := false
var stamina := STAMINA
var has_flashlight := false
var light_on := false
var battery := 0.6
var hp := "healthy"
var seat := -1
var car: Car
var hide_id := ""
var hide_spot := {}
var frozen := false        # cutscenes
var busy := 0.0            # seconds of an action (no walking)
var anim := "idle"
var surface := "grass"
var _step_acc := 0.0
var _bob_t := 0.0
var _land_dip := 0.0
var _eye_h := EYE
var _fov_base := 72.0
var _shake := 0.0
var _breath: AudioStreamPlayer
var _breath_hurt: AudioStreamPlayer
var _was_air := false
var _flash_lag := Basis()
var _reach_t := -1.0
var _reach_target := Vector3.ZERO
var _reach_dur := 0.6
var _grab_t := 0.0
var _speed_now := 0.0
var male := true
var flicker := 0.0

func setup(w: World, char_id: String) -> void:
	world = w
	male = char_id in G.MALE
	collision_layer = World.L_PLAYER
	collision_mask = World.L_WORLD | World.L_TREES | World.L_CAR | World.L_DOOR
	floor_max_angle = deg_to_rad(48.0)
	floor_snap_length = 0.4
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	add_child(cs)
	head = Node3D.new()
	head.position.y = EYE
	add_child(head)
	cam = Camera3D.new()
	cam.fov = _fov_base
	cam.near = 0.04
	cam.far = 400.0
	cam.current = true
	head.add_child(cam)
	var attr := CameraAttributesPractical.new()
	attr.auto_exposure_enabled = false
	cam.attributes = attr
	flash_pivot = Node3D.new()
	add_child(flash_pivot)
	flash = SpotLight3D.new()
	flash.light_color = Color(1.0, 0.93, 0.8)
	flash.light_energy = 0.0
	flash.spot_range = 26.0
	flash.spot_angle = 24.0
	flash.spot_angle_attenuation = 0.9
	flash.spot_attenuation = 0.8
	flash.shadow_enabled = true
	flash.shadow_bias = 0.04
	flash.light_volumetric_fog_energy = 0.7
	flash.light_projector = _cookie()
	flash.position = Vector3(0.18, -0.22, -0.1)
	flash_pivot.add_child(flash)
	_hands()
	_breath = AudioStreamPlayer.new()
	_breath.stream = Sfx.loop("breath_m" if male else "breath")
	_breath.bus = "SFX"
	_breath.volume_db = -60.0
	add_child(_breath)
	_breath.play()
	_breath_hurt = AudioStreamPlayer.new()
	_breath_hurt.stream = Sfx.loop("breath_hurt_m" if male else "breath_hurt")
	_breath_hurt.bus = "SFX"
	_breath_hurt.volume_db = -60.0
	add_child(_breath_hurt)
	_breath_hurt.play()

## The flashlight's cookie: a hot centre, a soft ring and the faint edge of a cheap reflector.
func _cookie() -> ImageTexture:
	var S := 128
	var img := Image.create(S, S, false, Image.FORMAT_L8)
	for y in S:
		for x in S:
			var d := Vector2(x + 0.5 - S * 0.5, y + 0.5 - S * 0.5).length() / (S * 0.5)
			var v := 0.0
			if d < 1.0:
				v = 0.55 * (1.0 - smoothstep(0.0, 0.35, d)) + 0.45
				v += 0.18 * exp(-pow((d - 0.42) / 0.05, 2.0))
				v -= 0.12 * exp(-pow((d - 0.7) / 0.08, 2.0))
				v *= 1.0 - smoothstep(0.82, 1.0, d)
			img.set_pixel(x, y, Color(v, v, v))
	return ImageTexture.create_from_image(img)

func _skin() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.4, 0.32) if male else Color(0.62, 0.47, 0.4)
	m.roughness = 0.6
	m.subsurf_scatter_enabled = false
	return m

func _hands() -> void:
	hands = Node3D.new()
	cam.add_child(hands)
	var sleeve := StandardMaterial3D.new()
	sleeve.albedo_color = Color(0.09, 0.1, 0.12)
	sleeve.roughness = 0.95
	var skin := _skin()
	right_hand = _arm(sleeve, skin, true)
	right_hand.position = Vector3(0.2, -0.24, -0.32)
	hands.add_child(right_hand)
	# the torch in the right hand
	var torch := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.022
	cm.bottom_radius = 0.018
	cm.height = 0.2
	torch.mesh = cm
	torch.material_override = Mats.get_mat("black_plastic")
	torch.rotation.x = -PI * 0.5
	torch.position = Vector3(0.0, 0.03, -0.1)
	torch.name = "Torch"
	right_hand.add_child(torch)
	var lens := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = 0.026
	lm.bottom_radius = 0.026
	lm.height = 0.01
	lens.mesh = lm
	lens.material_override = Mats.emissive(Color(1.0, 0.95, 0.8), 0.0)
	lens.position = Vector3(0, 0.105, 0)
	lens.name = "Lens"
	torch.add_child(lens)
	left_hand = _arm(sleeve, skin, false)
	left_hand.position = Vector3(-0.22, -0.5, -0.28)
	hands.add_child(left_hand)
	held_mesh = Node3D.new()
	held_mesh.position = Vector3(0.0, 0.02, -0.12)
	left_hand.add_child(held_mesh)
	for n in hands.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(n as MeshInstance3D).layers = 2

func _arm(sleeve: Material, skin: Material, right: bool) -> Node3D:
	var root := Node3D.new()
	var fore := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.038
	cm.bottom_radius = 0.05
	cm.height = 0.34
	fore.mesh = cm
	fore.material_override = sleeve
	fore.rotation.x = -PI * 0.5 + 0.15
	fore.position = Vector3(0.02 if right else -0.02, -0.02, 0.17)
	root.add_child(fore)
	var hand := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.075, 0.035, 0.09)
	hand.mesh = bm
	hand.material_override = skin
	hand.position = Vector3(0, 0, -0.03)
	root.add_child(hand)
	for i in 4:
		var f := MeshInstance3D.new()
		var fb := BoxMesh.new()
		fb.size = Vector3(0.015, 0.016, 0.06)
		f.mesh = fb
		f.material_override = skin
		f.position = Vector3(-0.026 + i * 0.017, 0.0, -0.095)
		f.rotation.x = 0.9
		f.position.y = -0.02
		root.add_child(f)
	var thumb := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.018, 0.018, 0.05)
	thumb.mesh = tb
	thumb.material_override = skin
	thumb.position = Vector3(-0.045 if right else 0.045, 0.01, -0.05)
	thumb.rotation.y = 0.6 if right else -0.6
	root.add_child(thumb)
	return root

func set_held(kind: String) -> void:
	if kind == held_kind: return
	held_kind = kind
	for c in held_mesh.get_children(): c.queue_free()
	if kind == "": return
	var m := Items.mesh(kind)
	if m:
		m.scale = Vector3.ONE * Items.hand_scale(kind)
		held_mesh.add_child(m)
		for n in m.find_children("*", "MeshInstance3D", true, false) + ([m] if m is MeshInstance3D else []):
			(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			(n as MeshInstance3D).layers = 2

## A short reach toward a point (pick up, open, repair): the left hand goes out and back.
func reach(target: Vector3, dur := 0.6) -> void:
	_reach_target = target
	_reach_t = 0.0
	_reach_dur = dur

func eye_pos() -> Vector3:
	return cam.global_position

func look_dir() -> Vector3:
	return -cam.global_transform.basis.z

func set_flash(on: bool) -> void:
	if on and (not has_flashlight or battery <= 0.0): on = false
	if on == light_on: return
	light_on = on
	Sfx.play2d("torch_on" if on else "torch_off", -4.0)

func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)

func teleport(p: Vector3, y := INF) -> void:
	global_position = p
	velocity = Vector3.ZERO
	if y != INF: yaw = y

# ----------------------------------------------------------------- per frame
func _physics_process(dt: float) -> void:
	if world == null: return
	# look
	var sens := 0.0042 * G.look_sens
	yaw -= look_in.x * sens
	pitch = clampf(pitch - look_in.y * sens * (-1.0 if G.invert_y else 1.0), -1.35, 1.35)
	look_in = Vector2.ZERO
	if seat >= 0 and car:
		_in_car(dt)
		return
	if hide_id != "":
		_hidden(dt)
		return
	if hp == "taken" or hp == "escaped":
		velocity = Vector3.ZERO
		return
	var downed := hp == "downed"
	var grabbed := hp == "grabbed"
	var want_eye := EYE_DOWN if downed or grabbed else (EYE_CROUCH if crouching else EYE)
	_eye_h = move_toward(_eye_h, want_eye, dt * 3.0)
	head.position.y = _eye_h
	var cs := get_node("Shape") as CollisionShape3D
	var cap := cs.shape as CapsuleShape3D
	var want_h := 0.6 if downed else (1.15 if crouching else 1.75)
	cap.height = want_h
	cs.position.y = want_h * 0.5
	# movement
	var spd := WALK
	var stick := move_in.length()
	if stick > 0.62: spd = RUN
	var sprinting := want_sprint and stick > 0.3 and stamina > 0.0 and not crouching and not downed and hp != "injured"
	if sprinting: spd = SPRINT
	if crouching: spd = CROUCH
	if hp == "injured": spd *= 0.72
	if downed: spd = CRAWL
	if grabbed or frozen or busy > 0.0: spd = 0.0
	if sprinting and stick > 0.3: stamina = maxf(0.0, stamina - dt)
	else: stamina = minf(STAMINA, stamina + dt * (0.8 if hp == "healthy" else 0.45))
	var basis_y := Basis(Vector3.UP, yaw)
	var dir := basis_y * Vector3(move_in.x, 0, move_in.y)
	if dir.length() > 1.0: dir = dir.normalized()
	var target := dir * spd * clampf(stick * 1.4, 0.0, 1.0)
	var hv := Vector3(velocity.x, 0, velocity.z)
	hv = hv.move_toward(target, (ACCEL if target.length() > hv.length() else DECEL) * dt * maxf(spd, 1.0))
	velocity.x = hv.x
	velocity.z = hv.z
	if is_on_floor():
		if _was_air:
			_land_dip = clampf(-velocity.y * 0.012, 0.0, 0.08)
			_footstep(1.5)
		_was_air = false
		if jump_req and not downed and not crouching and hp == "healthy" and busy <= 0.0:
			velocity.y = JUMP
			noise.emit(global_position, 6.0)
		else:
			velocity.y = -0.5
	else:
		_was_air = true
		velocity.y -= GRAV * dt
	jump_req = false
	move_and_slide()
	busy = maxf(0.0, busy - dt)
	_speed_now = Vector2(velocity.x, velocity.z).length()
	# footsteps
	if is_on_floor() and _speed_now > 0.4:
		var stride := 0.75 if downed else (1.9 if sprinting else (1.55 if spd >= RUN else 1.15))
		_step_acc += _speed_now * dt
		if _step_acc >= stride:
			_step_acc = 0.0
			_footstep(1.0 if not sprinting else 1.6)
	# animation name for the others
	if downed: anim = "crawl" if _speed_now > 0.2 else "dying"
	elif grabbed: anim = "struggle"
	elif busy > 0.0: anim = "repair"
	elif _speed_now < 0.2: anim = "idle" if hp != "injured" else "injured"
	elif crouching: anim = "crouchwalk"
	elif hp == "injured": anim = "injured_walk"
	elif sprinting: anim = "sprint"
	elif _speed_now > 2.4: anim = "run"
	else: anim = "walk"
	_camera_fx(dt, sprinting)
	_flash_update(dt)
	_breathing(dt, sprinting)

func _footstep(loud: float) -> void:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.3, 0), global_position + Vector3(0, -0.6, 0), World.L_WORLD | World.L_DOOR)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	surface = "grass"
	if hit and hit.collider and (hit.collider as Object).has_meta("surface"):
		surface = str((hit.collider as Object).get_meta("surface"))
	var snd := surface
	if snd == "asphalt" and absf(global_position.x - World.road_x(global_position.z)) > World.ROAD_HALF: snd = "gravel"
	var vol := -12.0 if crouching else (-3.0 * (2.0 - loud))
	if hp == "downed": vol = -14.0
	Sfx.play3d("step_%s%d" % [snd, randi_range(1, 4)], global_position + Vector3(0, 0.05, 0), vol, randf_range(0.92, 1.08), 25.0)
	var radius := 2.5 if crouching else (5.0 if _speed_now < 2.4 else (11.0 if _speed_now < 4.0 else 20.0))
	if surface in ["wood", "metal"]: radius *= 1.3
	noise.emit(global_position, radius * loud * 0.8)

func _camera_fx(dt: float, sprinting: bool) -> void:
	_bob_t += dt * _speed_now * 1.9
	var amp := 0.012 + _speed_now * 0.006
	if hp == "downed": amp = 0.02
	var bob := Vector3(sin(_bob_t) * amp * 0.6, -absf(cos(_bob_t)) * amp, 0) if _speed_now > 0.3 and is_on_floor() else Vector3.ZERO
	_land_dip = move_toward(_land_dip, 0.0, dt * 0.4)
	var breath := sin(Time.get_ticks_msec() / 1000.0 * (1.6 if stamina < STAMINA * 0.5 else 0.9)) * 0.004
	_shake = move_toward(_shake, 0.0, dt * 1.5)
	var sh := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake * 0.03
	cam.position = bob + Vector3(0, breath - _land_dip, 0) + sh
	head.rotation = Vector3(pitch, yaw, 0)
	var roll := -move_in.x * 0.012 + (sin(_bob_t * 0.5) * 0.006 if _speed_now > 2.0 else 0.0)
	if hp == "downed": roll += 0.25
	if hp == "injured": roll += sin(Time.get_ticks_msec() / 900.0) * 0.015
	cam.rotation.z = lerpf(cam.rotation.z, roll, minf(1.0, dt * 5.0))
	cam.fov = lerpf(cam.fov, _fov_base + (5.0 if sprinting else 0.0), minf(1.0, dt * 3.0))
	# hands sway behind the view
	var sway := Vector3(-look_in.x * 0.0002, look_in.y * 0.0002, 0)
	hands.position = hands.position.lerp(sway + Vector3(bob.x * 0.6, bob.y * 0.6, 0), minf(1.0, dt * 8.0))
	right_hand.visible = has_flashlight and hp != "downed" and hp != "grabbed"
	# the left hand's reach
	if _reach_t >= 0.0:
		_reach_t += dt
		var f := _reach_t / _reach_dur
		var k := sin(clampf(f, 0.0, 1.0) * PI)
		var local_t := cam.global_transform.affine_inverse() * _reach_target
		var rest := Vector3(-0.22, -0.5, -0.28) if held_kind == "" else Vector3(-0.2, -0.28, -0.34)
		var out := rest.lerp(Vector3(clampf(local_t.x, -0.3, 0.2), clampf(local_t.y, -0.35, 0.1), clampf(local_t.z, -0.55, -0.3)), k)
		left_hand.position = out
		left_hand.rotation.x = -k * 0.5
		if f >= 1.0: _reach_t = -1.0
	else:
		var rest2 := Vector3(-0.22, -0.5, -0.28) if held_kind == "" else Vector3(-0.2, -0.28, -0.34)
		if busy > 0.0:  # working with both hands
			rest2 = Vector3(-0.12, -0.3 + sin(Time.get_ticks_msec() / 120.0) * 0.015, -0.42)
		left_hand.position = left_hand.position.lerp(rest2, minf(1.0, dt * 6.0))
		left_hand.rotation.x = lerpf(left_hand.rotation.x, 0.0, minf(1.0, dt * 6.0))

func _flash_update(dt: float) -> void:
	# the beam lags a little behind the view, like a hand
	flash_pivot.global_position = cam.global_position
	var want := cam.global_transform.basis
	_flash_lag = _flash_lag.slerp(want, minf(1.0, dt * 12.0)).orthonormalized()
	flash_pivot.global_basis = _flash_lag
	if light_on:
		battery = maxf(0.0, battery - dt / BATTERY_SECS)
		if battery <= 0.0:
			light_on = false
			Sfx.play2d("torch_off", -4.0)
	var e := 0.0
	if light_on:
		e = 4.2 * clampf(0.35 + battery * 1.2, 0.35, 1.0)
		if battery < 0.15 or flicker > 0.0:
			if randf() < 0.12: e *= randf_range(0.0, 0.4)
		flicker = maxf(0.0, flicker - dt)
	flash.light_energy = e
	var lens := right_hand.get_node("Torch/Lens") as MeshInstance3D
	if lens: (lens.material_override as StandardMaterial3D).emission_energy_multiplier = 4.0 if e > 0.0 else 0.0

func _breathing(dt: float, sprinting: bool) -> void:
	var tired := 1.0 - stamina / STAMINA
	var want := -60.0
	if tired > 0.25: want = lerpf(-24.0, -6.0, tired)
	_breath.volume_db = lerpf(_breath.volume_db, want, minf(1.0, dt * 2.0))
	var hurt := -60.0
	if hp == "injured": hurt = -10.0
	if hp == "downed" or hp == "grabbed": hurt = -3.0
	_breath_hurt.volume_db = lerpf(_breath_hurt.volume_db, hurt, minf(1.0, dt * 2.0))

func _in_car(dt: float) -> void:
	velocity = Vector3.ZERO
	var eye := car.seat_eye(seat)
	global_position = eye - Vector3(0, EYE, 0)
	head.position.y = EYE
	var car_yaw := car.rotation.y + PI
	var rel := wrapf(yaw - car_yaw, -PI, PI)
	rel = clampf(rel, -2.2, 2.2)
	yaw = car_yaw + rel
	pitch = clampf(pitch, -0.9, 0.7)
	head.rotation = Vector3(pitch, yaw, 0)
	cam.position = Vector3(0, sin(Time.get_ticks_msec() / 1000.0 * 20.0) * 0.0015 * absf(car.speed) / 10.0, 0)
	cam.rotation.z = lerpf(cam.rotation.z, -car.steer * absf(car.speed) * 0.002, minf(1.0, dt * 3.0))
	anim = "idle"
	_flash_update(dt)
	_breathing(dt, false)
	right_hand.visible = false

func _hidden(dt: float) -> void:
	velocity = Vector3.ZERO
	var eye: Vector3 = hide_spot.get("eye", global_position + Vector3(0, EYE, 0))
	global_position = eye - Vector3(0, EYE, 0)
	head.position.y = EYE
	var base: float = hide_spot.get("yaw", 0.0)
	var rel := clampf(wrapf(yaw - base, -PI, PI), -0.7, 0.7)
	yaw = base + rel
	pitch = clampf(pitch, -0.4, 0.4)
	head.rotation = Vector3(pitch, yaw, 0)
	cam.position = Vector3.ZERO
	anim = "hide"
	_flash_update(dt)
	_breathing(dt, false)
	right_hand.visible = false
