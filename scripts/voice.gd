extends Node
## Voice chat (autoload "Voice"), all in Godot: the microphone is captured, cut to 11-12 kHz,
## μ-law coded and sent through the relay. Each player is heard from their own body in the world
## (3D, quieter with distance); with a walkie-talkie both ends hear each other anywhere, thin and
## crackly. The host also reads how loud everyone talks: loud voices are noises the creature hears.
##
## The creature's voice imitation uses a player's real voice ONLY if that player turned on
## «يقلّد صوتي» in Settings; the short clips stay in memory for the session and are never saved.
## Without consent it uses designed sounds.

var game: Node = null
var transmitting := false
var radio_tx := false
var _mic: AudioStreamPlayer
var _cap: AudioEffectCapture
var _accum := PackedByteArray()
var _accum_loud := 0.0
var _accum_n := 0
var _rate := 11025
var _decim := 4
var _gens := {}              # name -> {prox: AudioStreamGeneratorPlayback, radio: AudioStreamGeneratorPlayback, rate, radio_player}
var _talk := {}              # name -> seconds left showing "talking"
var _mimic_buf := {}         # name -> PackedFloat32Array (consenting players only, memory only)
var _consent := {}           # name -> bool
var _my_buf := PackedFloat32Array()
var _vad_hold := 0.0
static var _ulaw_dec := PackedFloat32Array()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_tables()
	Net.voice_in.connect(_on_voice)

func _build_tables() -> void:
	if _ulaw_dec.size() == 256: return
	_ulaw_dec.resize(256)
	for i in 256:
		var u := ~i & 0xFF
		var sign := u & 0x80
		var exponent := (u >> 4) & 0x07
		var mantissa := u & 0x0F
		var sample := ((mantissa << 3) + 0x84) << exponent
		sample -= 0x84
		_ulaw_dec[i] = (-sample if sign != 0 else sample) / 32768.0

static func _ulaw_enc(x: float) -> int:
	var s := int(clampf(x, -1.0, 1.0) * 32767.0)
	var sign := 0
	if s < 0:
		sign = 0x80
		s = -s
	s = mini(s, 32635) + 0x84
	var exponent := 7
	var mask := 0x4000
	while exponent > 0 and (s & mask) == 0:
		exponent -= 1
		mask >>= 1
	var mantissa := (s >> (exponent + 3)) & 0x0F
	return ~(sign | (exponent << 4) | mantissa) & 0xFF

func _mic_on(on: bool) -> void:
	if on and _mic == null:
		var idx := AudioServer.get_bus_index("Mic")
		if idx < 0: return
		_cap = AudioServer.get_bus_effect(idx, 0) as AudioEffectCapture
		_mic = AudioStreamPlayer.new()
		_mic.stream = AudioStreamMicrophone.new()
		_mic.bus = "Mic"
		add_child(_mic)
		_mic.play()
		var mr := AudioServer.get_mix_rate()
		_decim = maxi(1, int(round(mr / 11025.0)))
		_rate = int(mr / _decim)
	elif not on and _mic != null:
		_mic.stop()
		_mic.queue_free()
		_mic = null
		_cap = null

func ptt(on: bool, radio: bool) -> void:
	if radio:
		radio_tx = on
		Sfx.play2d("squelch_on" if on else "squelch_off", -8.0, 1.0, "Radio")
	if not G.open_mic: transmitting = on
	elif radio: transmitting = on or G.open_mic

func talking_names() -> Array:
	var out := []
	for n in _talk:
		if float(_talk[n]) > 0.0: out.append(n)
	if transmitting and Net.me != "": out.append(Net.me + (" (لاسلكي)" if radio_tx else ""))
	return out

func _process(dt: float) -> void:
	for n in _talk.keys(): _talk[n] = maxf(0.0, float(_talk[n]) - dt)
	var want_mic := Net.online and Net.in_game and G.voice_enabled
	_mic_on(want_mic)
	if _cap == null: return
	var n := _cap.get_frames_available()
	if n <= 0: return
	var buf := _cap.get_buffer(n)
	var sum := 0.0
	var acc := 0.0
	var k := 0
	var out := PackedByteArray()
	var raw := PackedFloat32Array()
	for i in buf.size():
		acc += (buf[i].x + buf[i].y) * 0.5
		k += 1
		if k >= _decim:
			var s := acc / k
			acc = 0.0
			k = 0
			sum += s * s
			out.append(_ulaw_enc(s * 1.6))
			raw.append(s)
	var loud := sqrt(sum / maxf(1.0, raw.size()))
	# open mic: a simple voice gate
	var send := transmitting
	if G.open_mic:
		if loud > 0.02: _vad_hold = 0.4
		_vad_hold = maxf(0.0, _vad_hold - dt)
		send = send or _vad_hold > 0.0
	if G.mimic_consent and loud > 0.04:
		_my_buf.append_array(raw)
		if _my_buf.size() > _rate * 2: _my_buf = _my_buf.slice(_my_buf.size() - _rate * 2)
	if not send:
		_accum.clear()
		_accum_n = 0
		return
	_accum.append_array(out)
	_accum_loud = maxf(_accum_loud, loud)
	if _accum.size() >= int(_rate * 0.1):
		Net.send_voice(_accum, radio_tx, _accum_loud, _rate, G.mimic_consent)
		_mic_noise(Net.me, _accum_loud)
		_accum = PackedByteArray()
		_accum_loud = 0.0

func _player_for(n: String, radio: bool, rate: int) -> AudioStreamGeneratorPlayback:
	var g: Dictionary = _gens.get(n, {})
	if g.is_empty() or int(g.rate) != rate:
		g = {"rate": rate}
		_gens[n] = g
	var key := "radio" if radio else "prox"
	if g.has(key) and g[key] != null and is_instance_valid(g[key + "_p"]): return g[key]
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = rate
	gen.buffer_length = 0.6
	var p: Node
	if radio:
		var p2 := AudioStreamPlayer.new()
		p2.bus = "Radio"
		p2.stream = gen
		add_child(p2)
		p2.play()
		p = p2
		g[key] = p2.get_stream_playback()
	else:
		var av = game.avatars.get(n) if game else null
		if av == null: return null
		var p3: AudioStreamPlayer3D = av.voice
		p3.stream = gen
		p3.play()
		p = p3
		g[key] = p3.get_stream_playback()
	g[key + "_p"] = p
	return g[key]

func _on_voice(from: String, data: PackedByteArray, radio: bool, loud: float, rate: int, mc: bool) -> void:
	_consent[from] = mc
	if not G.voice_enabled or game == null: return
	_talk[from] = 0.4
	var av = game.avatars.get(from)
	if av: av.talking = 0.4
	var i_have_radio: bool = game.match_ != null and game.match_.has_kind(Net.me, "walkie") != ""
	var via_radio := radio and i_have_radio
	var pb := _player_for(from, via_radio, rate)
	if pb == null: return
	var frames := PackedVector2Array()
	frames.resize(data.size())
	for i in data.size():
		var s := _ulaw_dec[data[i]]
		if via_radio:
			s = s * 1.3 + randf_range(-0.03, 0.03)
			if randf() < 0.002: s = 0.0
		frames[i] = Vector2(s, s)
	if pb.can_push_buffer(frames.size()): pb.push_buffer(frames)
	if via_radio and randf() < 0.05: Sfx.play2d("static_burst", -20.0, 1.0, "Radio")
	# remember a few loud seconds of players who allow the creature to use their voice
	if _consent.get(from, false) and loud > 0.04:
		var b: PackedFloat32Array = _mimic_buf.get(from, PackedFloat32Array())
		for i in data.size(): b.append(_ulaw_dec[data[i]])
		if b.size() > rate * 2: b = b.slice(b.size() - rate * 2)
		_mimic_buf[from] = b
	_mic_noise(from, loud)

func set_consent(n: String, on: bool) -> void:
	_consent[n] = on

## Talking is a noise: the host turns loud voices into something the creature can hear.
func _mic_noise(n: String, loud: float) -> void:
	if game == null or not game.is_host or game.match_ == null: return
	if loud < 0.06: return
	var p: Dictionary = game.match_.players.get(n, {})
	if p.is_empty() or int(p.seat) >= 0: return
	game.match_._noise(p.pos, clampf(loud * 90.0, 4.0, 18.0))

## The creature calls out from the dark with `who`'s voice — only if they allowed it.
func play_mimic(who: String, at: Vector3, char_id: String) -> void:
	var clip := PackedFloat32Array()
	if who == Net.me and G.mimic_consent: clip = _my_buf
	elif _consent.get(who, false): clip = _mimic_buf.get(who, PackedFloat32Array())
	if clip.size() > int(_rate * 0.6):
		var start := maxi(0, clip.size() - int(_rate * 1.4))
		var part := clip.slice(start)
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = _rate
		wav.stereo = false
		var bytes := PackedByteArray()
		bytes.resize(part.size() * 2)
		for i in part.size():
			var v := int(clampf(part[i] * 1.4, -1.0, 1.0) * 32767.0)
			bytes.encode_s16(i * 2, v)
		wav.data = bytes
		if Sfx.root3d:
			var p := AudioStreamPlayer3D.new()
			p.stream = wav
			p.pitch_scale = 0.9
			p.bus = "SFX"
			Sfx.setup3d(p, 45.0)
			Sfx.root3d.add_child(p)
			p.global_position = at
			p.play()
			p.finished.connect(p.queue_free)
			return
	var male := char_id in G.MALE
	var name := ("mimic_m%d" if male else "mimic_f%d") % randi_range(1, 2)
	if randf() < 0.15: name = "mimic_child"
	Sfx.play3d(name, at, 2.0, 1.0, 50.0)
