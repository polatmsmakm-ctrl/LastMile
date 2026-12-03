class_name CharacterRig
extends Node3D
## A rigged character GLB (the owner's Mixamo-skeleton characters) with the Mixamo clips from
## assets/anims retargeted onto it in place (rotation tracks + the hips' vertical bob, no root motion).

const ANIMS := ["idle", "walk", "run", "sprint", "crouchwalk", "crawl", "dying", "injured", "injured_walk",
	"repair", "hit", "attack", "reach_help", "standup", "hide", "fall", "struggle"]
const ONCE := ["hit", "attack", "standup", "fall"]

static var _scenes := {}
static var _libs := {}

var model: Node3D
var skeleton: Skeleton3D
var player := AnimationPlayer.new()
var current := ""
var anim_every := 1
var _acc := 0.0
var _n := 0

static func scene_of(path: String) -> PackedScene:
	if _scenes.has(path): return _scenes[path]
	if not ResourceLoader.exists(path): return null
	var ps := load(path) as PackedScene
	_scenes[path] = ps
	return ps

func setup(char_name: String, anims: Array = ANIMS) -> bool:
	var body_path := "res://assets/chars/%s.glb" % char_name
	var ps := scene_of(body_path)
	if ps == null:
		body_path = "res://assets/chars/survivor2.glb"
		ps = scene_of(body_path)
		if ps == null: return false
	model = ps.instantiate() as Node3D
	add_child(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in (m.mesh.get_surface_count() if m.mesh else 0):
			var mat := m.get_active_material(s) as BaseMaterial3D
			if mat: mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var sks := model.find_children("*", "Skeleton3D", true, false)
	if sks.is_empty(): return false
	skeleton = sks[0]
	player.name = "Anim"
	model.add_child(player)
	player.root_node = player.get_path_to(model)
	var lib_key := "%s|%s" % [body_path, ",".join(anims)]
	if _libs.has(lib_key):
		player.add_animation_library("", _libs[lib_key])
		play("idle")
		return true
	var lib := build_library(skeleton, model, anims)
	_libs[lib_key] = lib
	player.add_animation_library("", lib)
	play("idle")
	return true

## Retargets each clip in assets/anims onto `skel` (paths relative to `root`).
static func build_library(skel: Skeleton3D, root: Node, anims: Array) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	var skel_path := str(root.get_path_to(skel))
	var hb := skel.find_bone("mixamorig_Hips")
	var char_rest := skel.get_bone_rest(hb).origin if hb >= 0 else Vector3.ZERO
	for a in anims:
		var path := "res://assets/anims/%s.glb" % a
		if not ResourceLoader.exists(path): continue
		var res = load(path)
		if not (res is PackedScene): continue
		var inst: Node = (res as PackedScene).instantiate()
		var aps := inst.find_children("*", "AnimationPlayer", true, false)
		if aps.is_empty():
			inst.free()
			continue
		var src_player: AnimationPlayer = aps[0]
		var src: Animation = src_player.get_animation(src_player.get_animation_list()[0])
		var anim_hips := inst.find_child("mixamorig_Hips", true, false) as Node3D
		var ratio := 1.0
		var anim_rest := Vector3.ZERO
		if anim_hips and anim_hips.position.length() > 0.0001:
			anim_rest = anim_hips.position
			ratio = char_rest.length() / anim_rest.length()
		var out := Animation.new()
		out.length = src.length
		out.loop_mode = Animation.LOOP_NONE if a in ONCE else Animation.LOOP_LINEAR
		for t in src.get_track_count():
			var p := str(src.track_get_path(t))
			var bone := p.get_slice("/", p.get_slice_count("/") - 1).get_slice(":", 0)
			if skel.find_bone(bone) < 0: continue
			var ty := src.track_get_type(t)
			var is_hips := bone == "mixamorig_Hips"
			if ty == Animation.TYPE_POSITION_3D and not is_hips: continue
			if ty == Animation.TYPE_SCALE_3D: continue
			var nt := out.add_track(ty)
			out.track_set_path(nt, NodePath("%s:%s" % [skel_path, bone]))
			for k in src.track_get_key_count(t):
				var time := src.track_get_key_time(t, k)
				var v = src.track_get_key_value(t, k)
				if ty == Animation.TYPE_POSITION_3D:
					v = char_rest + Vector3(0, 0, ((v as Vector3).z - anim_rest.z) * ratio)
				out.track_insert_key(nt, time, v)
		lib.add_animation(a, out)
		inst.free()
	return lib

func has(anim: String) -> bool:
	return player.has_animation(anim)

func set_anim_rate(every: int) -> void:
	every = maxi(every, 1)
	if every == anim_every: return
	anim_every = every
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if every > 1 else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	_acc = 0.0
	_n = 0

func _process(dt: float) -> void:
	if anim_every <= 1: return
	_acc += dt
	_n += 1
	if _n >= anim_every:
		player.advance(_acc)
		_acc = 0.0
		_n = 0

func play(anim: String, speed := 1.0, blend := 0.25) -> void:
	if current == anim and is_equal_approx(player.speed_scale, speed): return
	if not player.has_animation(anim):
		if anim == "injured_walk" and player.has_animation("walk"): anim = "walk"
		elif anim == "sprint" and player.has_animation("run"): anim = "run"
		elif not player.has_animation(anim): return
	current = anim
	player.speed_scale = speed
	player.play(anim, blend)

func bone_pos(bone: String) -> Vector3:
	if skeleton == null: return global_position
	var b := skeleton.find_bone(bone)
	if b < 0: return global_position
	return skeleton.global_transform * skeleton.get_bone_global_pose(b).origin
