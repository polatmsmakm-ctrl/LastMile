class_name Creature
extends CharacterBody3D
## THE WANDERER. A tall, pale, almost faceless thing with limbs that are too long.
## The body is built here on the Mixamo skeleton of the owner's characters: the bones are stretched
## and a pale skinned mesh is generated over them, so every Mixamo clip drives it.
## The brain (`brain()`) runs only on the authority; every other phone shows `apply_row()`.

enum S { DORMANT, OBSERVING, STALKING, INVESTIGATING, HUNTING, ATTACKING, SEARCHING, RETREATING, DISAPPEARING, CIRCLING, DRAGGING }
const STATE_NAMES := ["dormant", "observing", "stalking", "investigating", "hunting", "attacking", "searching", "retreating", "disappearing", "circling", "dragging"]
const ANIMS := ["idle", "walk", "injured_walk", "run", "sprint", "attack", "crawl", "hit", "crouchwalk"]
const EYE_H := 2.25

var world: World
var model: Node3D
var skeleton: Skeleton3D
var anim_player := AnimationPlayer.new()
var skin_mat: ShaderMaterial
var pose_mod: WandererPose
var cur_anim := ""
var fade := 0.0               # 0 invisible .. 1 solid
var shown := false
var breath: AudioStreamPlayer3D
var _step_acc := 0.0
var _rx := Vector3.INF
var _rx_yaw := 0.0

# ---- brain state (authority only)
var state: int = S.DORMANT
var st_t := 0.0               # seconds in this state
var target := ""
var target_pos := Vector3.ZERO
var path := PackedVector3Array()
var path_i := 0
var speed := 0.0
var aware := {}               # player -> 0..1
var lit_on := 0.0             # seconds of torchlight on it while hunting
var cooldown := 20.0          # silence before the next act
var attack_cd := 0.0
var hidden_seen := {}         # player -> hide id they were seen entering
var phase := 1
var _percept_t := 0.0
var _stuck_t := 0.0
var _stuck_at := Vector3.ZERO
var _act_t := 0.0
var _look_t := 0.0
var _cue_done := {}
var _circle_a := 0.0
var _knock_t := 0.0
var rng := RandomNumberGenerator.new()
var _sound_t := 3.0
var _mimic_t := 60.0

func setup(w: World) -> void:
	world = w
	rng.seed = w.seed + 99
	collision_layer = World.L_CREATURE
	collision_mask = World.L_WORLD | World.L_CAR | World.L_DOOR
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(50.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 2.3
	cs.shape = cap
	cs.position.y = 1.15
	add_child(cs)
	_build_body()
	breath = Sfx.emitter("creature_breath_loop", self, -60.0, 22.0)
	breath.position.y = 2.1
	breath.play()
	_set_visible(0.0)
	global_position = Vector3(0, -50, 0)

# ================================================================ body
func _build_body() -> void:
	var path := "res://assets/chars/survivor3.glb"
	if not ResourceLoader.exists(path): path = "res://assets/chars/survivor2.glb"
	model = (load(path) as PackedScene).instantiate() as Node3D
	model.scale = Vector3(1.12, 1.27, 1.12)
	add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	for mi in model.find_children("*", "MeshInstance3D", true, false): mi.queue_free()
	_stretch()
	_make_mesh()
	anim_player.name = "Anim"
	model.add_child(anim_player)
	anim_player.root_node = anim_player.get_path_to(model)
	var lib := CharacterRig.build_library(skeleton, model, ANIMS)
	anim_player.add_animation_library("", lib)
	pose_mod = WandererPose.new()
	skeleton.add_child(pose_mod)
	play("idle")

## Longer limbs, a longer neck, longer fingers; the hips rise so the feet stay on the ground.
func _stretch() -> void:
	var k := {"LeftForeArm": 1.45, "RightForeArm": 1.45, "LeftHand": 1.55, "RightHand": 1.55,
		"LeftLeg": 1.22, "RightLeg": 1.22, "LeftFoot": 1.3, "RightFoot": 1.3, "Neck": 1.2, "Head": 1.7,
		"Spine1": 1.12, "Spine2": 1.12, "LeftArm": 1.1, "RightArm": 1.1}
	var hips := skeleton.find_bone("mixamorig_Hips")
	var leg_before := _len("LeftUpLeg", "LeftLeg") + _len("LeftLeg", "LeftFoot")
	for i in skeleton.get_bone_count():
		var n := skeleton.get_bone_name(i).replace("mixamorig_", "")
		var f := 1.0
		if k.has(n): f = k[n]
		elif "Hand" in n and ("Index" in n or "Middle" in n or "Ring" in n or "Pinky" in n or "Thumb" in n): f = 1.7
		if f == 1.0: continue
		var r := skeleton.get_bone_rest(i)
		r.origin *= f
		skeleton.set_bone_rest(i, r)
	var leg_after := _len("LeftUpLeg", "LeftLeg") + _len("LeftLeg", "LeftFoot")
	var hr := skeleton.get_bone_rest(hips)
	var hips_y := (_skel_xf() * hr).origin.y
	if hips_y > 0.01:
		hr.origin *= (hips_y + (leg_after - leg_before)) / hips_y
		skeleton.set_bone_rest(hips, hr)
	skeleton.reset_bone_poses()

func _skel_xf() -> Transform3D:
	var xf := Transform3D()
	var n: Node = skeleton
	while n != null and n != model:
		if n is Node3D: xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf

func _len(a: String, b: String) -> float:
	var ia := skeleton.find_bone("mixamorig_" + a)
	var ib := skeleton.find_bone("mixamorig_" + b)
	if ia < 0 or ib < 0: return 0.0
	var xf := _skel_xf()
	return ((xf * skeleton.get_bone_global_rest(ia)).origin - (xf * skeleton.get_bone_global_rest(ib)).origin).length()

func _radius(bone: String) -> Vector2:
	# radius at the start and the end of the segment from `bone` to its child (metres)
	if "Thumb" in bone or "Index" in bone or "Middle" in bone or "Ring" in bone or "Pinky" in bone: return Vector2(0.011, 0.007)
	match bone:
		"Hips": return Vector2(0.1, 0.085)
		"Spine": return Vector2(0.1, 0.105)
		"Spine1": return Vector2(0.11, 0.13)
		"Spine2": return Vector2(0.13, 0.07)
		"Neck": return Vector2(0.042, 0.05)
		"Head": return Vector2(0.1, 0.075)
		"LeftShoulder", "RightShoulder": return Vector2(0.05, 0.045)
		"LeftArm", "RightArm": return Vector2(0.042, 0.032)
		"LeftForeArm", "RightForeArm": return Vector2(0.032, 0.02)
		"LeftHand", "RightHand": return Vector2(0.024, 0.02)
		"LeftUpLeg", "RightUpLeg": return Vector2(0.07, 0.04)
		"LeftLeg", "RightLeg": return Vector2(0.038, 0.026)
		"LeftFoot", "RightFoot": return Vector2(0.03, 0.022)
		"LeftToeBase", "RightToeBase": return Vector2(0.02, 0.012)
	return Vector2(0.02, 0.015)

func _make_mesh() -> void:
	var xf := _skel_xf()
	var sk_inv := xf.affine_inverse()   # model space -> skeleton space
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var idx := PackedInt32Array()
	var RS := 9
	var RINGS := 5
	var top := 2.6
	for b in skeleton.get_bone_count():
		var par := skeleton.get_bone_parent(b)
		if par < 0: continue
		var pname := skeleton.get_bone_name(par).replace("mixamorig_", "")
		var a := (xf * skeleton.get_bone_global_rest(par)).origin
		var e := (xf * skeleton.get_bone_global_rest(b)).origin
		if a.distance_to(e) < 0.005: continue
		var rad := _radius(pname)
		var bname := skeleton.get_bone_name(b).replace("mixamorig_", "")
		if pname == "Spine2" and ("Shoulder" in bname): rad = Vector2(0.09, 0.06)
		if pname == "Hips" and "UpLeg" in bname: rad = Vector2(0.09, 0.075)
		var gpar := skeleton.get_bone_parent(par)
		var dir := (e - a).normalized()
		var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.9 else Vector3.FORWARD
		var side := dir.cross(up).normalized()
		var up2 := side.cross(dir).normalized()
		var flat := 1.0
		if pname in ["Spine1", "Spine2", "Spine"]: flat = 0.7
		var base := verts.size()
		for ri in RINGS + 1:
			var tt := float(ri) / RINGS
			var c := a.lerp(e, tt)
			var r := lerpf(rad.x, rad.y, tt) * (1.0 + 0.12 * sin(tt * PI))
			var w_parent := 0.0
			if gpar >= 0 and tt < 0.25: w_parent = 0.5 * (1.0 - tt / 0.25)
			for si in RS:
				var ang := TAU * si / RS
				var off := side * cos(ang) * r + up2 * sin(ang) * r * flat
				var p := c + off
				verts.append(sk_inv * p)
				norms.append((sk_inv.basis * off.normalized()).normalized())
				uvs.append(Vector2(float(si) / RS, tt + b * 0.37))
				uv2s.append(Vector2(clampf(p.y / top, 0.0, 1.0), 0))
				bones.append_array([par, gpar if gpar >= 0 else par, 0, 0])
				weights.append_array([1.0 - w_parent, w_parent, 0.0, 0.0])
		for ri in RINGS:
			for si in RS:
				var i0 := base + ri * RS + si
				var i1 := base + ri * RS + (si + 1) % RS
				var i2 := base + (ri + 1) * RS + si
				var i3 := base + (ri + 1) * RS + (si + 1) % RS
				idx.append_array([i0, i2, i1, i1, i2, i3])
		_sphere(a, rad.x * 1.02, par, verts, norms, uvs, uv2s, bones, weights, idx, sk_inv, top, 1.0)
	# the head: an elongated egg, two shallow dark hollows for eyes
	var hb := skeleton.find_bone("mixamorig_Head")
	if hb >= 0:
		var hp := (xf * skeleton.get_bone_global_rest(hb)).origin
		_sphere(hp + Vector3(0, 0.13, 0.01), 0.1, hb, verts, norms, uvs, uv2s, bones, weights, idx, sk_inv, top, 1.55)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2s
	arr[Mesh.ARRAY_BONES] = bones
	arr[Mesh.ARRAY_WEIGHTS] = weights
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	skin_mat = Mats.creature_skin()
	mesh.surface_set_material(0, skin_mat)
	var skin := Skin.new()
	for b in skeleton.get_bone_count():
		skin.add_bind(b, skeleton.get_bone_global_rest(b).affine_inverse())
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = mesh
	mi.skin = skin
	skeleton.add_child(mi)
	mi.skeleton = mi.get_path_to(skeleton)
	# eye hollows (dark, on the head bone)
	if hb >= 0:
		var hp2 := (xf * skeleton.get_bone_global_rest(hb)).origin
		var k := xf.basis.get_scale().x
		for sx in [-0.035, 0.035]:
			var ba := BoneAttachment3D.new()
			ba.bone_name = "mixamorig_Head"
			skeleton.add_child(ba)
			var eye := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.016
			sm.height = 0.022
			eye.mesh = sm
			var em := StandardMaterial3D.new()
			em.albedo_color = Color(0.01, 0.01, 0.01)
			em.roughness = 0.2
			eye.material_override = em
			ba.add_child(eye)
			var model_pos: Vector3 = hp2 + Vector3(sx, 0.16, 0.095)
			eye.position = skeleton.get_bone_global_rest(hb).affine_inverse() * (sk_inv * model_pos)
			eye.scale = Vector3.ONE / maxf(k, 0.0001)

func _sphere(c: Vector3, r: float, bone: int, verts: PackedVector3Array, norms: PackedVector3Array, uvs: PackedVector2Array, uv2s: PackedVector2Array,
		bones: PackedInt32Array, weights: PackedFloat32Array, idx: PackedInt32Array, sk_inv: Transform3D, top: float, stretch_y: float) -> void:
	var LAT := 6
	var LON := 9
	var base := verts.size()
	for la in LAT + 1:
		var th := PI * la / LAT
		for lo in LON:
			var ph := TAU * lo / LON
			var n := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
			var p := c + Vector3(n.x * r, n.y * r * stretch_y, n.z * r)
			verts.append(sk_inv * p)
			norms.append((sk_inv.basis * n).normalized())
			uvs.append(Vector2(float(lo) / LON, float(la) / LAT))
			uv2s.append(Vector2(clampf(p.y / top, 0.0, 1.0), 0))
			bones.append_array([bone, 0, 0, 0])
			weights.append_array([1.0, 0.0, 0.0, 0.0])
	for la in LAT:
		for lo in LON:
			var i0 := base + la * LON + lo
			var i1 := base + la * LON + (lo + 1) % LON
			var i2 := base + (la + 1) * LON + lo
			var i3 := base + (la + 1) * LON + (lo + 1) % LON
			idx.append_array([i0, i1, i2, i1, i3, i2])

func play(anim: String, spd := 1.0) -> void:
	if anim == cur_anim and is_equal_approx(anim_player.speed_scale, spd): return
	if not anim_player.has_animation(anim): return
	cur_anim = anim
	anim_player.speed_scale = spd
	anim_player.play(anim, 0.3)

func _set_visible(f: float) -> void:
	fade = clampf(f, 0.0, 1.0)
	if skin_mat: skin_mat.set_shader_parameter("fade", fade)
	model.visible = fade > 0.01

func hold_point() -> Vector3:
	return global_position + global_transform.basis.z * 0.6 + Vector3(0, 0.3, 0)

func eye() -> Vector3:
	return global_position + Vector3(0, EYE_H, 0)

func fwd() -> Vector3:
	return global_transform.basis.z

# ================================================================ every phone
func row() -> Array:
	return [snappedf(global_position.x, 0.01), snappedf(global_position.y, 0.01), snappedf(global_position.z, 0.01), snappedf(rotation.y, 0.01),
		cur_anim, state, int(fade * 100.0), snappedf(anim_player.speed_scale, 0.05)]

func apply_row(r: Array) -> void:
	var p := Vector3(float(r[0]), float(r[1]), float(r[2]))
	if _rx == Vector3.INF or p.distance_to(global_position) > 8.0: global_position = p
	_rx = p
	_rx_yaw = float(r[3])
	play(str(r[4]), float(r[7]) if r.size() > 7 else 1.0)
	state = int(r[5])
	var want := float(r[6]) / 100.0
	if absf(want - fade) > 0.5: _set_visible(want)
	shown = want > 0.01
	_fade_want = want

var _fade_want := 0.0
var authority := false

func _process(dt: float) -> void:
	if not authority and _rx != Vector3.INF:
		global_position = global_position.lerp(_rx, minf(1.0, dt * 9.0))
		rotation.y = lerp_angle(rotation.y, _rx_yaw, minf(1.0, dt * 9.0))
	var want := _fade_want
	if absf(fade - want) > 0.001: _set_visible(move_toward(fade, want, dt * 1.8))
	# sound: breathing louder when it hunts, footsteps when it moves and can be seen
	var hunting := state == S.HUNTING or state == S.ATTACKING or state == S.DRAGGING
	var bv := -60.0
	if fade > 0.3: bv = -2.0 if hunting else -10.0
	breath.volume_db = lerpf(breath.volume_db, bv, minf(1.0, dt * 3.0))
	if fade > 0.3 and cur_anim in ["walk", "injured_walk", "run", "sprint", "crouchwalk"]:
		_step_acc += dt * (2.2 if cur_anim in ["run", "sprint"] else 1.0) * anim_player.speed_scale
		if _step_acc > 0.55:
			_step_acc = 0.0
			Sfx.play3d("steps_beast" if hunting else "step_grass%d" % randi_range(1, 4), global_position, -2.0 if hunting else -8.0, randf_range(0.7, 0.85), 30.0)
	if pose_mod: pose_mod.agitated = 1.0 if hunting else 0.0

# ================================================================ cues from the story (authority)
func cue(kind: String, at: Vector3) -> void:
	if _cue_done.has(kind): return
	_cue_done[kind] = true
	match kind:
		"hitch":
			# standing by the roadside in the headlights, facing the road, then gone
			_place(at)
			look_toward(Vector3(World.road_x(at.z), 0, at.z - 30.0))
			_enter(S.OBSERVING)
			_act_t = 7.0
			_fade_want = 1.0
			_set_visible(1.0)
		"breakdown":
			var p := at
			p.y = world.height(p.x, p.z)
			_place(p)
			look_toward(p + Vector3(0, 0, 10))
			_enter(S.OBSERVING)
			_act_t = 4.5
			_fade_want = 1.0
			_set_visible(1.0)
			cooldown = 30.0
		"knock_house":
			_sound_event("knock", at)

func _sound_event(kind: String, at: Vector3, who := "") -> void:
	if _m: _m.creature_event({"k": "csound", "s": kind, "at": [at.x, at.y, at.z], "who": who})

func on_phase(p: int) -> void:
	phase = p
	if p >= 5:
		cooldown = minf(cooldown, 6.0)

func saw_hide(n: String, id: String) -> void:
	# it knows where you went if it could see you do it
	if fade > 0.5 and _m:
		var p: Dictionary = _m.players.get(n, {})
		if not p.is_empty() and _can_see_point((p.pos as Vector3) + Vector3(0, 1.0, 0), 30.0):
			hidden_seen[n] = id

# ================================================================ the brain (authority)
var _m: Match

func _place(p: Vector3) -> void:
	global_position = p
	velocity = Vector3.ZERO
	path = PackedVector3Array()

func look_toward(p: Vector3) -> void:
	var d := p - global_position
	d.y = 0
	if d.length() > 0.01: rotation.y = atan2(d.x, d.z)

func _enter(s: int) -> void:
	state = s
	st_t = 0.0
	path = PackedVector3Array()
	path_i = 0

func brain(dt: float, m: Match) -> void:
	_m = m
	authority = true
	st_t += dt
	cooldown = maxf(0.0, cooldown - dt)
	attack_cd = maxf(0.0, attack_cd - dt)
	_percept_t -= dt
	if _percept_t <= 0.0:
		_percept_t = 0.2
		_perceive(m, 0.2)
	# flares drive it off
	for f in m.flares:
		if (f[0] as Vector3).distance_to(global_position) < 7.0 and state in [S.HUNTING, S.ATTACKING, S.STALKING, S.INVESTIGATING, S.DRAGGING]:
			if state == S.DRAGGING and target != "": m.release_player(target, "flare")
			_retreat()
	match state:
		S.DORMANT: _dormant(dt, m)
		S.OBSERVING: _observing(dt, m)
		S.STALKING: _stalking(dt, m)
		S.INVESTIGATING: _investigating(dt, m)
		S.HUNTING: _hunting(dt, m)
		S.ATTACKING: _attacking(dt, m)
		S.SEARCHING: _searching(dt, m)
		S.RETREATING: _retreating(dt, m)
		S.DISAPPEARING: _disappearing(dt, m)
		S.CIRCLING: _circling(dt, m)
		S.DRAGGING: _dragging(dt, m)
	_ambient_sounds(dt, m)

func _players(m: Match) -> Array:
	var out := []
	for p in m.players.values():
		if m.alive(p) and p.hp != "grabbed": out.append(p)
	return out

func _aggression() -> float:
	return [0.0, 0.0, 0.25, 0.5, 0.7, 0.95][clampi(phase, 0, 5)]

func _perceive(m: Match, dt: float) -> void:
	if state == S.DORMANT or state == S.DISAPPEARING or state == S.RETREATING or phase < 2: return
	var best := ""
	var best_a := 0.0
	for p in _players(m):
		if p.seat >= 0 or p.hide != "": continue
		var pos: Vector3 = p.pos
		var d := pos.distance_to(global_position)
		var lit: bool = p.light
		var range_ := 42.0 if lit else (8.0 if p.crouch else 14.0)
		if float(p.spd) > 3.0: range_ *= 1.25
		if p.hp == "downed": range_ *= 0.6
		if world.is_indoor(pos) > 0.5 and world.is_indoor(global_position) < 0.5: range_ *= 0.5
		if d > range_:
			aware[p.name] = maxf(0.0, float(aware.get(p.name, 0.0)) - dt * 0.3)
			continue
		var to := (pos - global_position)
		to.y = 0
		var ang := fwd().angle_to(to.normalized()) if to.length() > 0.1 else 0.0
		if d > 3.0 and ang > deg_to_rad(75.0): continue
		if not _can_see_point(pos + Vector3(0, 0.5 if p.hp == "downed" or p.crouch else 1.3, 0), range_ + 2.0): continue
		var rate := (1.6 if lit else 0.9) * (1.0 - d / (range_ + 1.0)) + 0.25 + _aggression() * 0.6
		var a := minf(1.5, float(aware.get(p.name, 0.0)) + rate * dt * 2.0)
		aware[p.name] = a
		if a > best_a:
			best_a = a
			best = p.name
	if best != "" and best_a >= 1.0 and state != S.ATTACKING and state != S.DRAGGING:
		if state == S.OBSERVING and phase <= 2 and rng.randf() < 0.6:
			return  # early on it mostly just watches
		if state != S.HUNTING or target != best:
			_hunt(best)
		target_pos = m.players[best].pos
		_lost_t = 0.0
	# hearing
	if state in [S.STALKING, S.OBSERVING, S.SEARCHING, S.INVESTIGATING, S.CIRCLING]:
		var loud := -1.0
		var at := Vector3.ZERO
		for nz in m.noises:
			var npos: Vector3 = nz[0]
			var r: float = nz[1]
			var dd := npos.distance_to(global_position)
			var heard := r * (1.0 + _aggression() * 0.6) - dd
			if heard > loud and heard > 0.0:
				loud = heard
				at = npos
		if loud > 0.0 and (state != S.INVESTIGATING or at.distance_to(target_pos) > 6.0):
			if cooldown <= 0.0 or loud > 10.0:
				target_pos = at
				_enter(S.INVESTIGATING)
				if _fade_want < 0.5: _appear_near(at, 25.0)

var _lost_t := 0.0

func _can_see_point(p: Vector3, max_d: float) -> bool:
	var e := eye()
	if e.distance_to(p) > max_d: return false
	var q := PhysicsRayQueryParameters3D.create(e, p, World.L_WORLD | World.L_TREES | World.L_DOOR | World.L_CAR)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty()

func _hunt(n: String) -> void:
	target = n
	_enter(S.HUNTING)
	_fade_want = 1.0
	if fade < 0.5: _set_visible(1.0)
	_sound_event("growl", global_position + Vector3(0, 2, 0))
	lit_on = 0.0

func _retreat() -> void:
	_enter(S.RETREATING)
	target = ""
	_sound_event("shriek", global_position + Vector3(0, 2, 0))
	var away := global_position
	var best_d := 0.0
	for i in 8:
		var cand := world.graph.get_point_position(world.graph.get_point_ids()[rng.randi_range(0, world.graph.get_point_count() - 1)])
		var d := _min_player_dist(_m, cand)
		if d > best_d and d < 120.0:
			best_d = d
			away = cand
	_go(away)

func _min_player_dist(m: Match, p: Vector3) -> float:
	var best := 9999.0
	if m == null: return best
	for o in _players(m): best = minf(best, (o.pos as Vector3).distance_to(p))
	return best

func _go(to: Vector3) -> void:
	path = world.path(global_position, to)
	path_i = 0
	# do not walk back to the node behind us: start from the first one that leads on
	while path_i + 1 < path.size():
		var a := path[path_i]
		var b := path[path_i + 1]
		if global_position.distance_to(b) <= a.distance_to(b) + 0.5: path_i += 1
		else: break

## Walk along the path; true when the end is reached.
func _follow(dt: float, spd: float, anim: String, anim_spd := 1.0) -> bool:
	if path.is_empty():
		velocity = Vector3.ZERO
		play("idle")
		return true
	while path_i < path.size() and Vector2(path[path_i].x, path[path_i].z).distance_to(Vector2(global_position.x, global_position.z)) < 0.8:
		path_i += 1
	if path_i >= path.size():
		velocity = Vector3(0, velocity.y, 0)
		play("idle")
		return true
	var to := path[path_i] - global_position
	to.y = 0
	_move(dt, to.normalized() * spd)
	play(anim, anim_spd)
	_door_check()
	# stuck: it is not of this world; when nobody sees it, it simply is further along
	_stuck_t += dt
	if _stuck_t > 2.0:
		if global_position.distance_to(_stuck_at) < 0.5 and not _seen_by_any():
			global_position = path[path_i] + Vector3(0, 0.2, 0)
		_stuck_at = global_position
		_stuck_t = 0.0
	return false

func _move(dt: float, v: Vector3) -> void:
	velocity.x = v.x
	velocity.z = v.z
	if is_on_floor(): velocity.y = -1.0
	else: velocity.y -= 18.0 * dt
	move_and_slide()
	if global_position.y < -20.0: global_position = path[mini(path_i, path.size() - 1)] if not path.is_empty() else Vector3(0, 1, 0)
	var h := Vector2(v.x, v.z)
	if h.length() > 0.05: rotation.y = lerp_angle(rotation.y, atan2(v.x, v.z), minf(1.0, dt * 6.0))

func _door_check() -> void:
	for id in world.doors:
		var d: Door = world.doors[id]
		if d.open or d.locked: continue
		if d.center().distance_to(global_position + Vector3(0, 1, 0)) < 1.6:
			_m.set_door(id, true, "#creature")
			_m._noise(d.center(), 4.0)

func _seen_by_any() -> bool:
	if _m == null: return false
	for p in _players(_m):
		var pos: Vector3 = p.pos
		var d := pos.distance_to(global_position)
		if d > 50.0: continue
		var look := Basis(Vector3.UP, float(p.yaw)) * Vector3(0, 0, -1)
		var to := (global_position + Vector3(0, 1.4, 0) - pos).normalized()
		if look.dot(Vector3(to.x, 0, to.z).normalized()) > 0.5: return true
	return false

## Somewhere out of sight of everyone, `dist` metres around `near`.
func _appear_near(near: Vector3, dist: float) -> void:
	var best := Vector3.INF
	for i in 14:
		var a := rng.randf() * TAU
		var c := near + Vector3(cos(a), 0, sin(a)) * dist * rng.randf_range(0.8, 1.2)
		var id := world.graph.get_closest_point(c)
		if id < 0: continue
		var p := world.graph.get_point_position(id)
		if world.graph.get_point_connections(id).size() == 0: continue
		if _min_player_dist(_m, p) < 12.0: continue
		var watched := false
		for pl in _players(_m):
			var look := Basis(Vector3.UP, float(pl.yaw)) * Vector3(0, 0, -1)
			var to := (p - (pl.pos as Vector3)).normalized()
			if look.dot(to) > 0.4 and (pl.pos as Vector3).distance_to(p) < 45.0: watched = true
		if watched: continue
		best = p
		break
	if best == Vector3.INF: return
	_place(best + Vector3(0, 0.1, 0))

func _vanish() -> void:
	_fade_want = 0.0
	_enter(S.DISAPPEARING)
	_sound_event("click", global_position + Vector3(0, 2, 0))
	cooldown = lerpf(55.0, 14.0, _aggression()) * rng.randf_range(0.8, 1.3)

# ---- the states
func _dormant(dt: float, m: Match) -> void:
	velocity = Vector3.ZERO
	if phase >= 2 and cooldown <= 0.0: _decide(m)

func _observing(dt: float, m: Match) -> void:
	velocity = Vector3.ZERO
	play("idle", 0.6)
	_act_t -= dt
	# face the nearest player, very still
	var near := ""
	var nd := 999.0
	for p in _players(m):
		var d := (p.pos as Vector3).distance_to(global_position)
		if d < nd:
			nd = d
			near = p.name
	if near != "": look_toward(m.players[near].pos)
	if pose_mod: pose_mod.tilt = 1.0
	# looked at directly: it is not there any more
	for p in _players(m):
		var pos: Vector3 = p.pos
		var eye_p: Vector3 = pos + Vector3(0, 1.6, 0)
		if p.seat >= 0 and m.car: eye_p = m.car.seat_eye(int(p.seat))
		var look := Basis(Vector3.UP, float(p.yaw)) * Basis(Vector3.RIGHT, float(p.pitch)) * Vector3(0, 0, -1)
		var to := (global_position + Vector3(0, 1.8, 0) - eye_p)
		var d := to.length()
		if d < 60.0 and look.dot(to.normalized()) > (0.985 if d > 15.0 else 0.94):
			_look_t += dt
		if nd < 9.0: _look_t += dt * 2.0
	if _look_t > 0.45 or _act_t <= 0.0 or (nd < 6.0 and phase >= 3):
		_look_t = 0.0
		if nd < 6.0 and phase >= 3 and attack_cd <= 0.0 and near != "": _hunt(near)
		else: _vanish()

func _stalking(dt: float, m: Match) -> void:
	if not m.players.has(target) or not m.alive(m.players[target]):
		_vanish()
		return
	var tp: Vector3 = m.players[target].pos
	# keep 18-28 m behind the target, out of the beam
	if path.is_empty() or st_t > 4.0 and fmod(st_t, 4.0) < dt:
		var look := Basis(Vector3.UP, float(m.players[target].yaw)) * Vector3(0, 0, -1)
		_go(tp - look * 22.0)
	_follow(dt, 2.0 + _aggression(), "walk", 0.9)
	if global_position.distance_to(tp) < 9.0 and _aggression() >= 0.5 and attack_cd <= 0.0 and m.players[target].hide == "":
		_hunt(target)
	elif st_t > rng.randf_range(18.0, 30.0):
		if _aggression() >= 0.5 and rng.randf() < 0.5: _hunt(target)
		else: _vanish()

func _investigating(dt: float, m: Match) -> void:
	if path.is_empty() and st_t < 0.3: _go(target_pos)
	var arrived := _follow(dt, 1.8 + _aggression() * 1.4, "walk" if _aggression() < 0.5 else "injured_walk", 1.1)
	if arrived or st_t > 25.0:
		_enter(S.SEARCHING)
		_act_t = rng.randf_range(5.0, 9.0)

func _hunting(dt: float, m: Match) -> void:
	if not m.players.has(target):
		_vanish()
		return
	var p: Dictionary = m.players[target]
	if not m.alive(p) or p.seat >= 0 or p.hp == "grabbed":
		if p.seat >= 0 and m.car and m.engine_state != "running":
			_enter(S.CIRCLING)
			return
		_enter(S.SEARCHING)
		_act_t = 6.0
		return
	if p.hide != "":
		if hidden_seen.get(target, "") == p.hide:
			target_pos = world.hides[p.hide].pos
			_go(target_pos)
			_enter(S.SEARCHING)
			_act_t = 10.0
			return
		_enter(S.SEARCHING)
		_act_t = 8.0
		return
	var tp: Vector3 = p.pos
	var d := tp.distance_to(global_position)
	var sees := _can_see_point(tp + Vector3(0, 1.0, 0), 50.0)
	if sees:
		target_pos = tp
		_lost_t = 0.0
	else:
		_lost_t += dt
		if _lost_t > 3.5:
			_enter(S.SEARCHING)
			_act_t = 10.0
			return
	# the torch in its face: it flinches, and after a while it backs off
	var lit := _torch_on_me(m)
	if lit: lit_on += dt
	else: lit_on = maxf(0.0, lit_on - dt * 0.5)
	if lit_on > 2.2:
		_retreat()
		return
	var spd := lerpf(4.3, 5.4, _aggression()) * (0.55 if lit else 1.0)
	if d < 1.6 and attack_cd <= 0.0:
		_enter(S.ATTACKING)
		play("attack", 1.2)
		_sound_event("shriek", global_position + Vector3(0, 2, 0))
		return
	if sees and d < 30.0:
		var to := tp - global_position
		to.y = 0
		_move(dt, to.normalized() * spd)
		play("sprint" if spd > 4.5 else "run", 1.0)
		_door_check()
	else:
		if path.is_empty() or fmod(st_t, 1.0) < dt: _go(target_pos)
		_follow(dt, spd, "run", 1.0)

func _torch_on_me(m: Match) -> bool:
	for p in _players(m):
		if not p.light: continue
		var pos: Vector3 = p.pos
		var eye_p := pos + Vector3(0, 1.5, 0)
		var look := Basis(Vector3.UP, float(p.yaw)) * Basis(Vector3.RIGHT, float(p.pitch)) * Vector3(0, 0, -1)
		var to := global_position + Vector3(0, 1.6, 0) - eye_p
		if to.length() < 18.0 and look.dot(to.normalized()) > 0.93: return true
	return false

func _attacking(dt: float, m: Match) -> void:
	velocity = Vector3(0, velocity.y, 0)
	if st_t > 0.55 and st_t - dt <= 0.55:
		var p: Dictionary = m.players.get(target, {})
		if not p.is_empty() and (p.pos as Vector3).distance_to(global_position) < 2.3 and p.seat < 0:
			var was: String = p.hp
			m.hit_player(target)
			m.creature_event({"k": "csound", "s": "hit", "at": [p.pos.x, p.pos.y + 1, p.pos.z], "who": target})
			attack_cd = 4.5 - _aggression() * 1.5
			if was == "injured" and m.players[target].hp == "downed":
				# down: it takes them, unless the others are close and it is early
				if m.grab_player(target):
					_enter(S.DRAGGING)
					_go(_drag_point(m))
					return
	if st_t > 1.1:
		var p2: Dictionary = m.players.get(target, {})
		if not p2.is_empty() and p2.hp == "downed" and m.grab_player(target):
			_enter(S.DRAGGING)
			_go(_drag_point(m))
			return
		if _aggression() < 0.6 or rng.randf() < 0.4: _retreat()
		else: _enter(S.HUNTING)

func _drag_point(m: Match) -> Vector3:
	var best := global_position
	var bd := 0.0
	for i in 10:
		var c := global_position + Vector3(rng.randf_range(-40, 40), 0, rng.randf_range(-40, 40))
		var id := world.graph.get_closest_point(c)
		if id < 0: continue
		var p := world.graph.get_point_position(id)
		var d := _min_player_dist(m, p)
		if d > bd:
			bd = d
			best = p
	return best

func _dragging(dt: float, m: Match) -> void:
	var p: Dictionary = m.players.get(target, {})
	if p.is_empty() or p.hp != "grabbed":
		_retreat()
		return
	# light on it long enough sets the victim free
	if _torch_on_me(m):
		p.rescue = float(p.rescue) + dt
		if float(p.rescue) > 1.6:
			m.release_player(target, "light")
			_retreat()
			return
	# a teammate right next to it pulls them free
	for o in _players(m):
		if o.name != target and (o.pos as Vector3).distance_to(global_position) < 2.2:
			p.rescue = float(p.rescue) + dt * 0.9
			if float(p.rescue) > 1.6:
				m.release_player(target, "pulled")
				_retreat()
				return
	_follow(dt, 1.4, "walk", 0.7)

func _searching(dt: float, m: Match) -> void:
	_act_t -= dt
	# check a hiding place it saw someone use, or one near the last known spot
	for n in hidden_seen.keys():
		var hid: String = hidden_seen[n]
		if not world.hides.has(hid): continue
		var hp: Vector3 = world.hides[hid].pos
		if hp.distance_to(global_position) < 1.8:
			hidden_seen.erase(n)
			var who := ""
			for p in m.players.values():
				if p.hide == hid: who = p.name
			if who != "":
				m.creature_event({"k": "csound", "s": "rip", "at": [hp.x, hp.y + 1, hp.z], "who": who})
				m.pull_from_hide(who)
				target = who
				_enter(S.HUNTING)
				attack_cd = 1.5
			return
		if path.is_empty() or path_i >= path.size(): _go(hp)
	if path.is_empty() or path_i >= path.size():
		# follow the trail the last target left
		var trail: Array = m.breadcrumbs.get(target, [])
		var nxt := target_pos + Vector3(rng.randf_range(-8, 8), 0, rng.randf_range(-8, 8))
		for i in trail.size():
			if (trail[i] as Vector3).distance_to(global_position) < 4.0 and i + 1 < trail.size():
				nxt = trail[i + 1]
		# a quick look in a nearby hiding place
		if rng.randf() < 0.25:
			for hid in world.hides:
				var hp2: Vector3 = world.hides[hid].pos
				if hp2.distance_to(global_position) < 10.0:
					nxt = hp2
					for p in m.players.values():
						if p.hide == hid and rng.randf() < 0.5: hidden_seen[p.name] = hid
					break
		_go(nxt)
	_follow(dt, 1.6 + _aggression(), "walk", 0.9)
	if _act_t <= 0.0: _vanish()

func _retreating(dt: float, m: Match) -> void:
	var done := _follow(dt, 5.0, "sprint", 1.0)
	if done or st_t > 6.0 or (not _seen_by_any() and st_t > 2.0): _vanish()

func _disappearing(dt: float, m: Match) -> void:
	velocity = Vector3.ZERO
	if fade < 0.02 and st_t > 1.0:
		_place(Vector3(0, -50, 0))
		_enter(S.DORMANT)

func _circling(dt: float, m: Match) -> void:
	# someone shut themselves in the car: it walks slowly round it and knocks on the glass
	if m.car == null:
		_vanish()
		return
	var c := m.car.global_position
	if st_t < 0.1:
		_circle_a = atan2(global_position.x - c.x, global_position.z - c.z)
		if global_position.distance_to(c) > 12.0:
			_place(c + Vector3(sin(_circle_a), 0, cos(_circle_a)) * 6.0)
			_fade_want = 1.0
	_circle_a += dt * 0.18
	var goal := c + Vector3(sin(_circle_a), 0, cos(_circle_a)) * 4.2
	goal.y = world.height(goal.x, goal.z)
	var to := goal - global_position
	to.y = 0
	_move(dt, to.normalized() * minf(1.2, to.length() * 2.0))
	play("injured_walk", 0.7)
	look_toward(c)
	_knock_t -= dt
	if _knock_t <= 0.0:
		_knock_t = rng.randf_range(4.0, 7.0)
		_sound_event("knock_metal", c + Vector3(0, 1.2, 0))
	var anyone_in := false
	for p in _players(m):
		if p.seat >= 0: anyone_in = true
	if not anyone_in or st_t > 24.0 or m.engine_state == "running": _vanish()

## What to do after a silence.
func _decide(m: Match) -> void:
	var ps := _players(m)
	if ps.is_empty(): return
	# prefer whoever is alone (it tries to split them up)
	var lone := ""
	var lone_d := -1.0
	for p in ps:
		var nearest := 999.0
		for o in ps:
			if o.name != p.name: nearest = minf(nearest, (o.pos as Vector3).distance_to(p.pos))
		if ps.size() == 1: nearest = 50.0
		if nearest > lone_d:
			lone_d = nearest
			lone = p.name
	var tp: Dictionary = m.players[lone]
	var tpos: Vector3 = tp.pos
	if tp.seat >= 0 and m.car and m.engine_state != "running":
		target = lone
		_enter(S.CIRCLING)
		return
	var ag := _aggression()
	var r := rng.randf()
	if world.is_indoor(tpos) > 0.5 and r < 0.35:
		_knock_near(tpos)
		cooldown = rng.randf_range(12.0, 22.0)
		return
	if ps.size() > 1 and lone_d < 10.0 and r < 0.3:
		# they are together: lure one away with a voice from the dark
		_mimic(m, tpos)
		cooldown = rng.randf_range(15.0, 28.0)
		return
	if r < 0.55 - ag * 0.35:
		# watch from between the trees, in front of them, far
		var look := Basis(Vector3.UP, float(tp.yaw)) * Vector3(0, 0, -1)
		var spot := tpos + look * rng.randf_range(22.0, 38.0) + look.cross(Vector3.UP) * rng.randf_range(-10.0, 10.0)
		var id := world.graph.get_closest_point(spot)
		if id >= 0:
			var p := world.graph.get_point_position(id)
			if p.distance_to(tpos) > 14.0:
				_place(p)
				look_toward(tpos)
				_enter(S.OBSERVING)
				_act_t = rng.randf_range(6.0, 14.0)
				_fade_want = 1.0
				return
	target = lone
	_appear_near(tpos, lerpf(34.0, 22.0, ag))
	_fade_want = 1.0
	if ag >= 0.5 and rng.randf() < ag * 0.6:
		_enter(S.INVESTIGATING)
		target_pos = tpos
	else:
		_enter(S.STALKING)

func _knock_near(p: Vector3) -> void:
	var best := ""
	var bd := 999.0
	for id in world.doors:
		var d: Door = world.doors[id]
		var dd := d.center().distance_to(p)
		if dd < bd and not d.open:
			bd = dd
			best = id
	if best == "" or bd > 25.0:
		_sound_event("knock", p + Vector3(randf_range(-3, 3), 1.0, randf_range(-3, 3)))
		return
	var dc: Vector3 = (world.doors[best] as Door).center()
	_sound_event("knock" if not (world.doors[best] as Door).metal else "knock_metal", dc)

func _mimic(m: Match, near: Vector3) -> void:
	var ps := _players(m)
	var who := ""
	if ps.size() > 0:
		var p: Dictionary = ps[rng.randi_range(0, ps.size() - 1)]
		who = p.name
	var dir := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized()
	var at := near + dir * rng.randf_range(18.0, 28.0)
	at.y = world.height(at.x, at.z) + 1.5
	m.creature_event({"k": "csound", "s": "mimic", "at": [at.x, at.y, at.z], "who": who})
	m._noise(at, 0.1)

func _ambient_sounds(dt: float, m: Match) -> void:
	if phase < 2: return
	_sound_t -= dt
	if _sound_t > 0.0: return
	_sound_t = rng.randf_range(25.0, 50.0)
	var ps := _players(m)
	if ps.is_empty(): return
	var p: Dictionary = ps[rng.randi_range(0, ps.size() - 1)]
	var pos: Vector3 = p.pos
	var a := rng.randf() * TAU
	var at := pos + Vector3(cos(a), 0, sin(a)) * rng.randf_range(15.0, 35.0)
	at.y = world.height(at.x, at.z) + 1.5
	var r := rng.randf()
	var kind := "whisper"
	if r < 0.2: kind = "click"
	elif r < 0.45: kind = "creak"
	elif r < 0.6: kind = "distant"
	elif r < 0.7 and state == S.DORMANT and phase >= 3:
		_mimic(m, pos)
		return
	m.creature_event({"k": "csound", "s": kind, "at": [at.x, at.y, at.z], "who": ""})
