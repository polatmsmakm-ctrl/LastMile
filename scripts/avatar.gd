class_name Avatar
extends Node3D
## Another player as everyone else sees them: their character, animation, torch, voice and name.

var pname := ""
var char_id := ""
var rig: CharacterRig
var flash: SpotLight3D
var voice: AudioStreamPlayer3D
var name_tag: Label3D
var held: Node3D
var held_kind := ""
var _to := Vector3.INF
var _yaw := 0.0
var hp := "healthy"
var seat := -1
var hide := ""
var _hand: BoneAttachment3D
var talking := 0.0

func setup(n: String, c: String) -> void:
	pname = n
	char_id = c
	rig = CharacterRig.new()
	add_child(rig)
	rig.setup(c)
	flash = SpotLight3D.new()
	flash.light_color = Color(1.0, 0.93, 0.8)
	flash.spot_range = 22.0
	flash.spot_angle = 24.0
	flash.spot_angle_attenuation = 0.9
	flash.light_energy = 0.0
	flash.shadow_enabled = false
	flash.light_volumetric_fog_energy = 0.8
	flash.position = Vector3(0.18, 1.35, 0.25)
	add_child(flash)
	name_tag = Label3D.new()
	name_tag.text = n
	name_tag.position.y = 2.15
	name_tag.pixel_size = 0.004
	name_tag.font_size = 40
	name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_tag.modulate = Color(0.95, 0.9, 0.8, 0.0)
	name_tag.outline_size = 8
	name_tag.outline_modulate = Color(0, 0, 0, 0.6)
	name_tag.no_depth_test = false
	var f := UIKit.font()
	if f: name_tag.font = f
	add_child(name_tag)
	voice = AudioStreamPlayer3D.new()
	voice.bus = "Voice"
	voice.position.y = 1.6
	Sfx.setup3d(voice, 32.0)
	voice.unit_size = 4.0
	add_child(voice)
	if rig.skeleton:
		_hand = BoneAttachment3D.new()
		_hand.bone_name = "mixamorig_LeftHand"
		rig.skeleton.add_child(_hand)
		held = Node3D.new()
		_hand.add_child(held)
		held.scale = Vector3.ONE * 100.0  # the skeleton works in centimetres

func set_held(kind: String) -> void:
	if kind == held_kind or held == null: return
	held_kind = kind
	for c in held.get_children(): c.queue_free()
	if kind == "": return
	var m := Items.mesh(kind)
	m.scale = Vector3.ONE * 0.8
	held.add_child(m)

## One snapshot row from the authority.
func apply(pos: Vector3, yaw: float, pitch: float, anim: String, hp_: String, seat_: int, hide_: String, light: bool, held_: String, car: Car) -> void:
	hp = hp_
	seat = seat_
	hide = hide_
	if _to == Vector3.INF or pos.distance_to(global_position) > 6.0: global_position = pos
	_to = pos
	_yaw = yaw + PI
	visible = hp != "taken" and hide == "" and hp != "escaped"
	if seat >= 0 and car:
		visible = car.show_cabin or true
		rig.play("idle")
		var spot := car.seat_eye(seat) - Vector3(0, 1.45, 0) + car.global_transform.basis.z * 0.1
		_to = spot
		_yaw = car.rotation.y
		rig.scale = Vector3.ONE * 0.78
	else:
		rig.scale = Vector3.ONE
	match hp:
		"downed": anim = "crawl" if anim == "crawl" else "dying"
		"grabbed": anim = "struggle"
	if seat < 0: rig.play(anim)
	flash.light_energy = 3.5 if light and visible and hp != "downed" else 0.0
	flash.rotation = Vector3(-pitch, 0, 0)
	set_held(held_)

func _process(dt: float) -> void:
	if _to != Vector3.INF:
		global_position = global_position.lerp(_to, minf(1.0, dt * 10.0))
		rotation.y = lerp_angle(rotation.y, _yaw, minf(1.0, dt * 10.0))
	talking = maxf(0.0, talking - dt)
	var cam := get_viewport().get_camera_3d()
	if cam and name_tag:
		var d := cam.global_position.distance_to(global_position)
		var a := clampf(1.0 - (d - 4.0) / 10.0, 0.0, 1.0) * (1.0 if visible else 0.0)
		if talking > 0.0: a = maxf(a, 0.9)
		name_tag.modulate.a = a * 0.85
		name_tag.text = ("• " if talking > 0.0 else "") + pname + ("  ⚠" if hp == "downed" else "")
		rig.set_anim_rate(1 if d < 25.0 else (2 if d < 50.0 else 4))
