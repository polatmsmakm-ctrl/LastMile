extends Node
## Sound library and audio buses (autoload "Sfx").
## Every sound is looked up by name in assets/sfx (ogg, then mp3, then wav), so any synthesized
## file can be replaced by a real recording with the same name and no code change.

const DIR := "res://assets/sfx/"
const MUSIC_DIR := "res://assets/music/"
## Old names -> the owner's NightFall3D recordings (nothing synthesized where he has a real sound).
const ALIAS := {
	"shriek": "scream_beast", "growl1": "groan1", "growl2": "groan2", "growl3": "groan3",
	"owl": "raven", "howl": "dog_bark", "sting": "hook_sting", "drone_loop": "terror",
	"spark": "gen_boom", "barrier_motor": "gate", "heartbeat": "heart", "drag_loop": "heal_other",
	"tunnel_loop": "amb_garage", "wind_loop": "amb_cold", "night_loop": "amb_night",
}
var _cache := {}
var _music: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_name := ""
var _loops := {}
var root3d: Node3D        # where one-shot 3D players are parked (the game world)
var indoor := 0.0         # 0 outside .. 1 inside a building / the tunnel (reverb)
var _reverb: AudioEffectReverb
var _radio_dist: AudioEffectDistortion
var _bus_ready := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_make_buses()
	apply_volumes()

func _make_buses() -> void:
	if _bus_ready: return
	_bus_ready = true
	for b in ["SFX", "Ambience", "Voice", "Radio", "Mic", "Music"]:
		if AudioServer.get_bus_index(b) >= 0: continue
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, b)
		AudioServer.set_bus_send(i, "Master")
	var sfx := AudioServer.get_bus_index("SFX")
	_reverb = AudioEffectReverb.new()
	_reverb.room_size = 0.55
	_reverb.damping = 0.6
	_reverb.wet = 0.0
	_reverb.dry = 1.0
	AudioServer.add_bus_effect(sfx, _reverb)
	# walkie-talkie: thin band, a little crunch
	var radio := AudioServer.get_bus_index("Radio")
	var bpf := AudioEffectBandPassFilter.new()
	bpf.cutoff_hz = 1700.0
	bpf.resonance = 0.6
	AudioServer.add_bus_effect(radio, bpf)
	var hpf := AudioEffectHighPassFilter.new()
	hpf.cutoff_hz = 450.0
	AudioServer.add_bus_effect(radio, hpf)
	_radio_dist = AudioEffectDistortion.new()
	_radio_dist.mode = AudioEffectDistortion.MODE_CLIP
	_radio_dist.drive = 0.35
	_radio_dist.pre_gain = 4.0
	_radio_dist.post_gain = -6.0
	AudioServer.add_bus_effect(radio, _radio_dist)
	# the microphone: captured, never heard locally
	var mic := AudioServer.get_bus_index("Mic")
	AudioServer.add_bus_effect(mic, AudioEffectCapture.new())
	AudioServer.set_bus_mute(mic, true)
	var master := AudioServer.get_bus_index("Master")
	var lim := AudioEffectHardLimiter.new()
	AudioServer.add_bus_effect(master, lim)

func apply_volumes() -> void:
	_make_buses()
	_set_vol("Master", G.vol_master)
	_set_vol("SFX", G.vol_sfx)
	_set_vol("Ambience", G.vol_ambience)
	_set_vol("Voice", G.vol_voice)
	_set_vol("Radio", G.vol_voice)
	_set_vol("Music", G.vol_music)

func _set_vol(bus: String, v: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i < 0: return
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
	AudioServer.set_bus_mute(i, v <= 0.001)

func _process(dt: float) -> void:
	if _reverb:
		_reverb.wet = move_toward(_reverb.wet, indoor * 0.32, dt * 0.6)
		_reverb.room_size = 0.5 + indoor * 0.3

func has(name: String) -> bool:
	return stream(name) != null

func stream(name: String) -> AudioStream:
	if _cache.has(name): return _cache[name]
	var real: String = ALIAS.get(name, name)
	var s: AudioStream = null
	for ext in ["ogg", "mp3", "wav"]:
		var p: String = DIR + real + "." + str(ext)
		if not ResourceLoader.exists(p): p = MUSIC_DIR + real + "." + str(ext)
		if ResourceLoader.exists(p):
			s = load(p) as AudioStream
			if s: break
	_cache[name] = s
	return s

## The same sound set to loop (a copy, so the one-shot stays a one-shot).
func loop(name: String) -> AudioStream:
	if _loops.has(name): return _loops[name]
	var s := stream(name)
	if s == null:
		_loops[name] = null
		return null
	var c: AudioStream = s.duplicate()
	if c is AudioStreamOggVorbis: (c as AudioStreamOggVorbis).loop = true
	elif c is AudioStreamMP3: (c as AudioStreamMP3).loop = true
	elif c is AudioStreamWAV:
		var w := c as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
	_loops[name] = c
	return c

func pick(prefix: String, count: int) -> String:
	return "%s%d" % [prefix, randi_range(1, count)]

func play2d(name: String, vol_db := 0.0, pitch := 1.0, bus := "SFX") -> AudioStreamPlayer:
	var s := stream(name)
	if s == null: return null
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.bus = bus
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
	return p

func play3d(name: String, pos: Vector3, vol_db := 0.0, pitch := 1.0, max_dist := 60.0, bus := "SFX") -> AudioStreamPlayer3D:
	var s := stream(name)
	if s == null or root3d == null or not is_instance_valid(root3d): return null
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.bus = bus
	setup3d(p, max_dist)
	root3d.add_child(p)
	p.global_position = pos
	p.play()
	p.finished.connect(p.queue_free)
	return p

## Distance behaviour shared by every positional sound: inverse falloff, and far sounds lose their
## highs (a sound behind trees 40 m away is dull, a sound next to you is sharp).
static func setup3d(p: AudioStreamPlayer3D, max_dist: float) -> void:
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.unit_size = clampf(max_dist / 8.0, 2.0, 14.0)
	p.max_distance = max_dist
	p.attenuation_filter_cutoff_hz = 6000.0
	p.attenuation_filter_db = -18.0
	p.panning_strength = 1.2

## A looping 3D emitter attached to a node (engine, generator, flare...).
func emitter(name: String, parent: Node3D, vol_db := 0.0, max_dist := 40.0, bus := "SFX") -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = loop(name)
	p.volume_db = vol_db
	p.bus = bus
	setup3d(p, max_dist)
	parent.add_child(p)
	return p

func click() -> void:
	play2d("ui_click", -6.0)

## Music on its own bus, crossfaded: "ambient" (menu), "chase" (hunted), "doom" (the last run), "" = silence.
func music(name: String, vol_db := -6.0, fade := 2.0) -> void:
	if name == _music_name: 
		if _music and name != "": _music.volume_db = move_toward(_music.volume_db, vol_db, 1.0)
		return
	_music_name = name
	if _music_b and is_instance_valid(_music_b): _music_b.queue_free()
	if _music:
		_music_b = _music
		var old := _music_b
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -60.0, fade)
		tw.tween_callback(old.queue_free)
		_music = null
	if name == "": return
	var s := loop(name)
	if s == null: return
	_music = AudioStreamPlayer.new()
	_music.stream = s
	_music.bus = "Music"
	_music.volume_db = -50.0
	add_child(_music)
	_music.play()
	create_tween().tween_property(_music, "volume_db", vol_db, fade)
