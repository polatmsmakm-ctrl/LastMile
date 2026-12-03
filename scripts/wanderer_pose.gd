class_name WandererPose
extends SkeletonModifier3D
## On top of whatever clip plays: a slight hunch, the head tilted too far to one side, arms hanging
## low, and small wrong twitches of the neck and fingers.

var tilt := 0.0        # 0..1 how far the head leans over (watching)
var agitated := 0.0    # 0..1 when it hunts: faster, sharper twitches
var _ids := {}
var _left := Vector3.RIGHT
var _fwd := Vector3.FORWARD
var _t := 0.0
var _twitch := 0.0
var _twitch_t := 0.0
var _tw_axis := Vector3.UP
var _tilt_now := 0.0

func _setup(sk: Skeleton3D) -> void:
	for n in ["Spine", "Spine1", "Spine2", "Neck", "Head", "LeftArm", "RightArm", "LeftHand", "RightHand", "LeftShoulder", "RightShoulder"]:
		_ids[n] = sk.find_bone("mixamorig_" + n)
	var g := func(n: String) -> Vector3: return sk.get_bone_global_rest(sk.find_bone("mixamorig_" + n)).origin
	_left = (g.call("LeftUpLeg") - g.call("RightUpLeg")).normalized()
	var up: Vector3 = (g.call("Neck") - g.call("Hips")).normalized()
	_fwd = _left.cross(up).normalized()

func _rot(sk: Skeleton3D, bone: String, axis: Vector3, ang: float) -> void:
	var b: int = _ids.get(bone, -1)
	if b < 0: return
	var gp := sk.get_bone_global_pose(b)
	gp.basis = Basis(axis.normalized(), ang) * gp.basis
	sk.set_bone_global_pose(b, gp)

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null: return
	if _ids.is_empty(): _setup(sk)
	var dt := get_process_delta_time() if is_inside_tree() else 0.016
	_t += dt
	_tilt_now = move_toward(_tilt_now, tilt, dt * 0.6)
	tilt = move_toward(tilt, 0.0, dt * 0.15)
	_twitch_t -= dt
	if _twitch_t <= 0.0:
		_twitch_t = randf_range(0.6, 3.5) * (0.4 if agitated > 0.5 else 1.0)
		_twitch = randf_range(0.25, 0.6)
		_tw_axis = [_left, _fwd, _left.cross(_fwd)][randi() % 3]
	_twitch = move_toward(_twitch, 0.0, dt * 6.0)
	_rot(sk, "Spine1", _left, 0.16)
	_rot(sk, "Spine2", _left, 0.12)
	_rot(sk, "Neck", _left, -0.1)
	_rot(sk, "Head", _fwd, 0.35 + 0.45 * _tilt_now + sin(_t * 0.7) * 0.05)
	_rot(sk, "Head", _tw_axis, _twitch * (1.0 + agitated))
	_rot(sk, "LeftShoulder", _fwd, -0.12)
	_rot(sk, "RightShoulder", _fwd, 0.12)
	_rot(sk, "LeftHand", _left, 0.3 + sin(_t * 9.0) * 0.04 * agitated)
	_rot(sk, "RightHand", _left, 0.3 + cos(_t * 8.0) * 0.04 * agitated)
