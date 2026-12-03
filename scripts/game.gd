class_name Game
extends Node3D
## One session: builds the world, the car, the creature, the local player and the others, routes
## touches to actions, network messages to the match, and plays the story's cinematic moments.

signal finished(kind: String)

const ENDINGS := {
	"escape": ["نجوتم", "الحاجز خلفكم والطريق ينفتح قدامكم… ولأول مرة الليلة، ما في شي في المراية."],
	"lost": ["ضايعين", "هربتم… بس مو كلكم. في المراية الخلفية كان واقف عند الأشجار، ومعه أحد يلوّح لكم."],
	"loop": ["الحلقة", "سقتوا ساعة كاملة. اللوحة على اليمين: «المدينة ٤٢ كم». نفس اللوحة. نفس الطريق. الساعة ٢:١٧."],
	"secret": ["ما كان إنسان", "بطاقة الحارس في يدكم: سالم العتيبي — توفي ١٩٩٤. الصوت اللي كلّمكم في اللاسلكي… ما كان صوت إنسان. والحين يعرف أصواتكم كلها."],
	"fail": ["الطريق الأخير", "الغابة هادية من جديد. السيارة واقفة على جنب الطريق، أبوابها مفتوحة… والراديو شغّال."],
}

var world: World
var car: Car
var creature: Creature
var match_: Match
var player: Player
var hud: HUD
var ui_layer: CanvasLayer
var avatars := {}           # name -> Avatar
var item_nodes := {}        # item id -> Node3D
var flare_nodes: Array = []
var me := ""
var seed := 1
var roster: Array = []
var is_host := true
var built := false
var focus := {}             # the action under the crosshair
var hold_t := 0.0
var hold_snd: AudioStreamPlayer
var _st_t := 0.0
var _car_t := 0.0
var ending := ""
var _amb := {}
var _amb_t := 20.0
var _heart: AudioStreamPlayer
var _drone: AudioStreamPlayer
var journal: PanelContainer
var reader: PanelContainer
var pause_menu: PanelContainer
var results: Control
var _kb_look := false
var spectate_cam: Camera3D
var spectate_i := 0
var _intro_done := false
var _start_ms := 0
var _last_hp := "healthy"
var test_mode := false      # headless tests drive the game without touches

func start(seed_: int, roster_: Array, me_: String, host: bool) -> void:
	seed = seed_
	roster = roster_
	me = me_
	is_host = host
	_start_ms = Time.get_ticks_msec()

func _ready() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 5
	add_child(ui_layer)
	hud = HUD.new()
	hud.theme = UIKit.theme()
	ui_layer.add_child(hud)
	hud.mode = "off"
	hud.dark = 1.0
	hud.big("جاري التحميل…")
	hud.pressed.connect(_on_pressed)
	hud.released.connect(_on_released)
	hud.slot_tapped.connect(_on_slot)
	_build.call_deferred()

func _build() -> void:
	world = World.new()
	add_child(world)
	Sfx.root3d = world
	if test_mode: world.build_now(seed, G.quality)
	else: await world.build(seed, G.quality)
	world.set_brightness(G.brightness)
	car = Car.new()
	car.name = "Car"
	world.add_child(car)
	car.setup()
	place_car_on_road(World.CAR_START.z)
	creature = Creature.new()
	creature.name = "Wanderer"
	world.add_child(creature)
	creature.setup(world)
	match_ = Match.new()
	match_.name = "Match"
	add_child(match_)
	match_.world = world
	match_.car = car
	match_.creature = creature
	match_.me = me
	match_.is_host = is_host
	match_.event.connect(_on_event)
	match_.send.connect(_on_match_send)
	if is_host:
		match_.setup_host(seed, roster)
		creature.authority = true
	else:
		for i in roster.size():
			var r: Dictionary = roster[i]
			match_._add_player(str(r.name), str(r.char), i)
		for id in world.doors: match_.doors[id] = {"open": false, "locked": (world.doors[id] as Door).locked}
	world.set_clue(match_.clue_text() if is_host else "؟ ؟ ؟ ؟")
	# the local player
	player = Player.new()
	player.name = "Me"
	world.add_child(player)
	var my_char := G.char_id
	for r in roster:
		if str(r.name) == me: my_char = str(r.char)
	player.setup(world, my_char)
	player.car = car
	player.noise.connect(_on_noise)
	var mp: Dictionary = match_.players.get(me, {})
	player.seat = int(mp.get("seat", 0)) if not mp.is_empty() else 0
	player.yaw = PI
	car.show_inside(true)
	for r in roster:
		if str(r.name) != me: _add_avatar(str(r.name), str(r.char))
	_spawn_item_nodes()
	_ambience()
	Net.message.connect(_on_net)
	Net.peer_left.connect(_on_peer_left)
	Net.peer_joined.connect(_on_peer_joined)
	Net.host_changed.connect(_on_host_changed)
	Voice.game = self
	_make_panels()
	built = true
	if not is_host: Net.send_host({"t": "req", "d": {"k": "hello"}})
	_intro()

func _add_avatar(n: String, c: String) -> void:
	if avatars.has(n): return
	var a := Avatar.new()
	a.name = "P_" + n
	world.add_child(a)
	a.setup(n, c)
	avatars[n] = a

func place_car_on_road(z: float) -> void:
	var d := World.road_dir(z)
	var right := Vector3(-d.z, 0, d.x).normalized() * -1.0
	var p := Vector3(World.road_x(z), 0.0, z) + right * 1.9
	p.y = 0.2
	car.global_position = p
	car.rotation.y = atan2(d.x, d.z)

# ================================================================ ambience
func _ambience() -> void:
	for e in [["wind", "wind_loop", -10.0], ["leaves", "leaves_loop", -16.0], ["crickets", "crickets_loop", -14.0],
			["night", "amb_night", -12.0], ["tunnel", "tunnel_loop", -60.0]]:
		var p := AudioStreamPlayer.new()
		p.stream = Sfx.loop(e[1])
		p.bus = "Ambience"
		p.volume_db = e[2]
		add_child(p)
		if p.stream: p.play()
		_amb[e[0]] = [p, e[2]]
	_heart = AudioStreamPlayer.new()
	_heart.stream = Sfx.loop("heart_fast")
	_heart.bus = "SFX"
	_heart.volume_db = -60.0
	add_child(_heart)
	if _heart.stream: _heart.play()
	_drone = AudioStreamPlayer.new()
	_drone.stream = Sfx.loop("drone_loop")
	_drone.bus = "Ambience"
	_drone.volume_db = -60.0
	add_child(_drone)
	if _drone.stream: _drone.play()
	hold_snd = AudioStreamPlayer.new()
	hold_snd.bus = "SFX"
	add_child(hold_snd)

func _ambience_tick(dt: float) -> void:
	var p := player.global_position
	var under := world.is_underground(p)
	var indoor := world.is_indoor(p)
	if player.seat >= 0: indoor = 0.6
	Sfx.indoor = indoor
	var cd := 999.0
	if creature.fade > 0.2: cd = creature.global_position.distance_to(p)
	var near := clampf(1.0 - (cd - 6.0) / 30.0, 0.0, 1.0)
	var hunted := (creature.state == Creature.S.HUNTING or creature.state == Creature.S.ATTACKING) and creature.fade > 0.3 and cd < 40.0
	for k in _amb:
		var pl: AudioStreamPlayer = _amb[k][0]
		var base: float = _amb[k][1]
		var want := base
		if k in ["wind", "leaves", "night"]: want = base - 14.0 * indoor - (30.0 if under else 0.0)
		if k == "crickets": want = (base - 20.0 * indoor - 40.0 * near) if not under else -60.0
		if k == "tunnel": want = -8.0 if under else -60.0
		pl.volume_db = lerpf(pl.volume_db, want, minf(1.0, dt * 1.5))
	var fear := maxf(near, 1.0 if hunted else 0.0)
	_heart.volume_db = lerpf(_heart.volume_db, lerpf(-40.0, -2.0, fear) if fear > 0.05 else -60.0, minf(1.0, dt * 2.0))
	_drone.volume_db = lerpf(_drone.volume_db, lerpf(-30.0, -6.0, fear) if fear > 0.02 else -60.0, minf(1.0, dt))
	hud.fear = lerpf(hud.fear, fear * 0.6, minf(1.0, dt * 2.0))
	# distant animals now and then
	_amb_t -= dt
	if _amb_t <= 0.0 and not under:
		_amb_t = randf_range(25.0, 70.0)
		var a := randf() * TAU
		var at := p + Vector3(cos(a), 0, sin(a)) * randf_range(40.0, 90.0) + Vector3(0, 6, 0)
		Sfx.play3d(["owl", "howl", "raven", "crow", "house_creak1"][randi() % 5], at, -4.0, randf_range(0.9, 1.05), 140.0, "Ambience")

# ================================================================ intro & cinematics
func _intro() -> void:
	hud.big("")
	hud.mode = "off"
	hud.dark = 1.0
	var t := create_tween()
	hud.center_label.text = "٢:١٧ صباحاً\nطريق الغابة القديم"
	hud.center_label.modulate.a = 0.0
	t.tween_property(hud.center_label, "modulate:a", 1.0, 1.2)
	t.tween_interval(2.0)
	t.tween_property(hud.center_label, "modulate:a", 0.0, 1.0)
	t.tween_property(hud, "dark", 0.0, 2.0)
	t.tween_callback(func():
		_intro_done = true
		hud.center_label.text = ""
		hud.center_label.modulate.a = 1.0
		hud.say("«" + _intro_line() + "»", 5.0)
		Sfx.play3d("radio_on", car.global_position + Vector3(0, 1, 0), -6.0, 1.0, 10.0))

func _intro_line() -> String:
	var me_p: Dictionary = match_.players.get(me, {})
	if me_p.get("seat", 0) == 0: return "أنت تسوق. الطريق طويل، خلّ عينك على الطريق."
	return "أصدقاؤك نايمين نص نوم… الراديو يشتغل بصوت واطي."

# ================================================================ main loop
func _process(dt: float) -> void:
	if not built: return
	_net_tick(dt)
	if is_host: match_.host_tick(dt)
	_sync_local()
	_update_avatars()
	_update_items()
	_update_flares(dt)
	_ambience_tick(dt)
	if ending != "": return
	_controls(dt)
	_focus_tick(dt)
	_hud_tick()
	_spectate(dt)

func _sync_local() -> void:
	var mp: Dictionary = match_.players.get(me, {})
	if mp.is_empty(): return
	var hp: String = mp.hp
	if hp != _last_hp:
		_on_my_hp(_last_hp, hp)
		_last_hp = hp
	player.hp = hp
	player.has_flashlight = bool(mp.flash)
	if player.has_flashlight and player.battery <= 0.0 and float(mp.battery) > 0.5: player.battery = float(mp.battery)
	var seat: int = mp.seat
	if seat != player.seat:
		if seat >= 0:
			player.seat = seat
			car.show_inside(true)
		else:
			player.seat = -1
			car.show_inside(false)
			var at: Vector3 = mp.pos
			player.teleport(at)
	var hide: String = mp.hide
	if hide != player.hide_id:
		player.hide_id = hide
		player.hide_spot = world.hides.get(hide, {})
		if hide != "":
			player.yaw = float(player.hide_spot.get("yaw", player.yaw))
			Sfx.play2d("locker" if "locker" in hide or "wardrobe" in hide else "drop", -6.0, 1.2)
		else:
			var hs: Dictionary = world.hides.get(_prev_hide, {})
			if not hs.is_empty(): player.teleport(hs.pos + Vector3(0, 0.05, 0))
		_prev_hide = hide
	if hp == "grabbed":
		player.global_position = player.global_position.lerp(mp.pos as Vector3, 0.3)
	# held item and inventory
	var inv: Array = mp.inv
	player.set_held(match_.held_kind(me))
	for i in 4:
		hud.slots[i] = str(match_.items[inv[i]].kind) if i < inv.size() and match_.items.has(inv[i]) else ""
	hud.sel = int(mp.sel)
	# my state to the authority
	_st_t -= get_process_delta_time()
	if _st_t <= 0.0:
		_st_t = 1.0 / 15.0
		var pos := player.global_position
		var st := {"k": "st", "p": [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(pos.z, 0.01)], "y": snappedf(player.yaw, 0.01),
			"x": snappedf(player.pitch, 0.01), "a": player.anim, "l": player.light_on, "c": player.crouching, "s": snappedf(player._speed_now, 0.1),
			"b": snappedf(player.battery, 0.01)}
		_req(st)
		if player.seat == 0 and car.driver_local and not is_host:
			var cp := car.global_position
			_req({"k": "car", "p": [cp.x, cp.y, cp.z], "y": car.rotation.y, "s": car.speed, "st": car.steer})

var _prev_hide := ""

func _req(d: Dictionary) -> void:
	if is_host: match_.request(me, d)
	else: Net.send_host({"t": "req", "d": d})

func _update_avatars() -> void:
	for n in match_.players:
		if n == me: continue
		var p: Dictionary = match_.players[n]
		if not avatars.has(n): _add_avatar(n, str(p.char))
		var a: Avatar = avatars[n]
		a.apply(p.pos, float(p.yaw), float(p.pitch), str(p.anim), str(p.hp), int(p.seat), str(p.hide), bool(p.light), str(p.get("held", match_.held_kind(n))), car)
		a.visible = a.visible and bool(p.conn)

func _spawn_item_nodes() -> void:
	for id in match_.items:
		_ensure_item(id)

func _ensure_item(id: String) -> void:
	if item_nodes.has(id) or not match_.items.has(id): return
	var it: Dictionary = match_.items[id]
	var n := Items.mesh(str(it.kind))
	n.name = "Item_" + id
	world.add_child(n)
	n.global_position = it.pos
	n.rotation.y = hash(id) % 628 / 100.0
	item_nodes[id] = n

func _update_items() -> void:
	for id in match_.items:
		if not item_nodes.has(id): _ensure_item(id)
		var n: Node3D = item_nodes[id]
		var it: Dictionary = match_.items[id]
		var h := str(it.holder)
		n.visible = h == "" or h == "#car"
		if h == "#car":
			n.global_position = car.global_transform * Vector3(0.9, 0.05, 2.6)
			n.global_position.y = world.height(n.global_position.x, n.global_position.z) + 0.02
		elif h == "":
			n.global_position = it.pos

func _update_flares(dt: float) -> void:
	for f in flare_nodes.duplicate():
		var node: Node3D = f[0]
		f[1] = float(f[1]) - dt
		var l := node.get_child(0) as OmniLight3D
		if l: l.light_energy = 2.4 + sin(Time.get_ticks_msec() / 60.0) * 0.4 + randf() * 0.3
		if float(f[1]) <= 0.0:
			node.queue_free()
			flare_nodes.erase(f)

# ================================================================ controls
func _controls(dt: float) -> void:
	if not _intro_done:
		player.move_in = Vector2.ZERO
		return
	var mp: Dictionary = match_.players.get(me, {})
	var hp: String = mp.get("hp", "healthy")
	# keyboard + mouse (desktop testing)
	var kb := Vector2(Input.get_axis("ui_left", "ui_right"), Input.get_axis("ui_up", "ui_down"))
	if Input.is_physical_key_pressed(KEY_A): kb.x -= 1
	if Input.is_physical_key_pressed(KEY_D): kb.x += 1
	if Input.is_physical_key_pressed(KEY_W): kb.y -= 1
	if Input.is_physical_key_pressed(KEY_S): kb.y += 1
	var mv := hud.move if hud.move.length() > 0.05 else kb.limit_length(1.0)
	player.look_in += hud.look * 1.0
	hud.look = Vector2.ZERO
	player.want_sprint = hud.held.has("sprint") or Input.is_physical_key_pressed(KEY_SHIFT)
	if player.seat >= 0:
		player.move_in = Vector2.ZERO
		if player.seat == 0 and (match_.engine_state == "running" or match_.engine_state == "failing"):
			var gas := 1.0 if hud.held.has("gas") or Input.is_physical_key_pressed(KEY_W) else 0.0
			var brk := 1.0 if hud.held.has("brake") or Input.is_physical_key_pressed(KEY_S) else 0.0
			if test_mode: gas = _test_gas
			var steer := clampf(mv.x, -1.0, 1.0)
			if not _intro_done: gas = 0.0
			car.drive(dt, gas, brk, steer)
		elif player.seat == 0:
			car.drive(dt, 0.0, 1.0, 0.0)
		elif is_host and car.driver == "":
			pass
	else:
		player.move_in = mv
	if test_mode: player.move_in = _test_move

var _test_gas := 0.0
var _test_move := Vector2.ZERO

func _input(ev: InputEvent) -> void:
	if not built or ending != "": return
	if ev is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not G.is_mobile():
		player.look_in += (ev as InputEventMouseMotion).relative
	if ev is InputEventKey and (ev as InputEventKey).pressed and not (ev as InputEventKey).echo:
		match (ev as InputEventKey).physical_keycode:
			KEY_E: _on_pressed("act")
			KEY_F: _on_pressed("flash")
			KEY_C: _on_pressed("crouch")
			KEY_SPACE: _on_pressed("jump")
			KEY_Q: _on_pressed("drop")
			KEY_R: _on_pressed("use")
			KEY_TAB: _on_pressed("journal")
			KEY_ESCAPE: _on_pressed("pause")
			KEY_H: _on_pressed("horn")
			KEY_X: _on_pressed("exit")
			KEY_T: _on_pressed("radio")
			KEY_1, KEY_2, KEY_3, KEY_4: _on_slot((ev as InputEventKey).physical_keycode - KEY_1)
	if ev is InputEventKey and not (ev as InputEventKey).pressed and (ev as InputEventKey).physical_keycode == KEY_E:
		_on_released("act")

func _on_slot(i: int) -> void:
	_req({"k": "sel", "slot": i})
	var mp: Dictionary = match_.players.get(me, {})
	if not mp.is_empty() and not is_host: mp.sel = i
	Sfx.play2d("pickup", -14.0, 1.4)

func _on_pressed(id: String) -> void:
	if not _intro_done and id != "pause": return
	var mp: Dictionary = match_.players.get(me, {})
	match id:
		"act":
			if focus.is_empty(): return
			if float(focus.get("hold", 0.0)) <= 0.0:
				_do_action(focus)
			else:
				hold_t = 0.0
				_start_hold_sound(focus)
				if focus.get("id", "") == "revive": _req({"k": "revive", "who": focus.who, "done": false})
		"flash":
			if not player.has_flashlight:
				hud.note("ما عندك مصباح")
				return
			if player.battery <= 0.0:
				hud.note("البطارية خلصت — دوّر على بطارية")
				Sfx.play2d("torch_off", -6.0)
				return
			player.set_flash(not player.light_on)
		"crouch":
			player.crouching = not player.crouching
		"jump": player.jump_req = true
		"use":
			_req({"k": "use", "slot": int(mp.get("sel", 0))})
		"drop":
			var at := player.global_position + player.look_dir() * 0.7
			at.y = player.global_position.y + 0.05
			_req({"k": "drop", "slot": int(mp.get("sel", 0)), "at": [at.x, at.y, at.z]})
		"journal": _toggle_journal()
		"pause": _toggle_pause()
		"horn": _req({"k": "horn"})
		"lights":
			car.lights_on = not car.lights_on
			Sfx.play2d("breaker", -14.0, 1.6)
		"radio":
			if car.power < 0.3 or match_.engine_state == "dead":
				hud.note("الراديو ما يشتغل")
				return
			_req({"k": "radio_st", "i": (car.radio_station + 1) % Car.STATIONS.size()})
		"exit":
			if match_.phase == 1 and match_.engine_state != "dead":
				hud.note("مو الحين… خلّك في السيارة")
				return
			_req({"k": "seat", "seat": -1})
		"ignite": _req({"k": "act", "id": "ignite"})
		"unhide": _req({"k": "unhide"})
		"struggle":
			_req({"k": "struggle"})
			player.shake(0.4)
			G.vibrate(30, 0.6)
		"talk": Voice.ptt(true, false)
		"walkie": Voice.ptt(true, true)

func _on_released(id: String) -> void:
	match id:
		"act":
			hold_t = 0.0
			hud.hold_prog = 0.0
			hold_snd.stop()
		"talk": Voice.ptt(false, false)
		"walkie": Voice.ptt(false, true)

func _start_hold_sound(f: Dictionary) -> void:
	var s := ""
	match str(f.get("snd", "")):
		"ratchet": s = "ratchet_loop"
		"pour": s = "pour_loop"
		"cloth": s = "drag_loop"
		"radio": s = "static_loop"
		"pull": s = "crank_loop"
	if s != "":
		hold_snd.stream = Sfx.loop(s)
		hold_snd.volume_db = -6.0
		hold_snd.play()

func _do_action(f: Dictionary) -> void:
	var r: Dictionary = f.get("req", {})
	match str(f.get("local", "")):
		"note":
			_open_note(str(f.note))
			_req({"k": "note", "id": f.note})
			return
		"clue":
			var txt := match_.clue_text() if (is_host or match_.solution.size() == 4) else "؟"
			_open_reader("لوحة الترتيب", "مكتوب بالطباشير على اللوحة:\n\n" + txt + "\n\n(⬆ فوق — ⬇ تحت، ثم اسحب الذراع)")
			return
	if r.is_empty(): return
	player.reach(f.pos, 0.55)
	_req(r)

# ================================================================ what is under the crosshair
func _focus_tick(dt: float) -> void:
	var mp: Dictionary = match_.players.get(me, {})
	if mp.is_empty(): return
	var able: bool = mp.hp == "healthy" or mp.hp == "injured"
	var cands := _candidates(mp) if able else []
	var eye := player.eye_pos()
	var look := player.look_dir()
	var best := {}
	var best_s := -999.0
	for c in cands:
		var pos: Vector3 = c.pos
		var to := pos - eye
		var d := to.length()
		var r: float = c.get("r", 1.8)
		if d > r: continue
		var dot := look.dot(to.normalized()) if d > 0.05 else 1.0
		if dot < (0.6 if d > 1.0 else 0.2): continue
		var s := dot * 2.0 - d * 0.3 + float(c.get("prio", 0.0))
		if s > best_s:
			if d > 0.9 and not c.get("no_los", false) and not _los(eye, pos): continue
			best_s = s
			best = c
	if best.get("key", "") != focus.get("key", ""):
		hold_t = 0.0
		hold_snd.stop()
	focus = best
	hud.prompt = str(best.get("label", ""))
	# holding
	if not focus.is_empty() and float(focus.get("hold", 0.0)) > 0.0 and (hud.held.has("act") or Input.is_physical_key_pressed(KEY_E) or _test_hold):
		hold_t += dt
		player.busy = 0.2
		hud.hold_prog = clampf(hold_t / float(focus.hold), 0.0, 1.0)
		if hold_t >= float(focus.hold):
			hold_t = 0.0
			hud.hold_prog = 0.0
			hold_snd.stop()
			var f := focus.duplicate()
			if f.get("id", "") == "revive": _req({"k": "revive", "who": f.who, "done": true})
			else: _do_action(f)
			hud.held.erase("act")
	else:
		hud.hold_prog = 0.0

var _test_hold := false

func _los(eye: Vector3, pos: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(eye, pos, World.L_WORLD | World.L_DOOR)
	q.exclude = [player.get_rid()]
	var hit := world.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty(): return true
	return eye.distance_to(hit.position) > eye.distance_to(pos) - 0.45

func _candidates(mp: Dictionary) -> Array:
	var out := []
	var in_car: bool = int(mp.seat) >= 0
	var n := me
	if in_car:
		if not match_.glovebox_used:
			out.append({"key": "glove", "pos": car.seat_eye(int(mp.seat)) + car.fwd() * 0.5, "r": 3.0, "label": "افتح درج السيارة", "req": {"k": "act", "id": "glovebox"}, "no_los": true})
		if int(mp.seat) == 0 and match_.engine_state == "dead" and match_.phase >= 2:
			out.append({"key": "ignite", "pos": car.seat_eye(0) + car.fwd() * 0.6, "r": 3.0, "label": "شغّل المحرك", "req": {"k": "act", "id": "ignite"}, "no_los": true, "prio": 1.0})
		return out
	if match_.hide_of(n) != "": return out
	# doors, hiding places, notes and machines
	for id in world.interactables:
		var ia: Dictionary = world.interactables[id]
		var kind: String = ia.kind
		var pos: Vector3 = ia.pos
		if pos.distance_to(player.global_position) > 4.0: continue
		match kind:
			"door":
				var did: String = ia.data.door
				var d: Door = world.doors[did]
				var st: Dictionary = match_.doors.get(did, {})
				var label := "سكّر الباب" if st.get("open", false) else "افتح الباب"
				if st.get("locked", false):
					label = "مقفل — " + Items.label(d.key) if match_.has_kind(n, d.key) == "" else "افتح بـ" + Items.label(d.key)
				out.append({"key": id, "pos": d.center(), "r": 2.2, "label": label, "req": {"k": "door", "id": did}})
			"hide":
				var hid: String = ia.data.hide
				if match_.hide_taken(hid): continue
				out.append({"key": id, "pos": pos + Vector3(0, 0.8, 0), "r": 2.0, "label": ia.label, "req": {"k": "hide", "id": hid}})
			"note":
				out.append({"key": id, "pos": pos, "r": 1.8, "label": ia.label, "local": "note", "note": ia.data.note, "prio": 0.2})
			"clue":
				out.append({"key": id, "pos": pos, "r": 2.0, "label": "اقرأ اللوحة", "local": "clue"})
			"generator":
				if match_.generator_on: continue
				out.append({"key": id, "pos": pos, "r": 2.4, "label": "شغّل المولّد (اسحب الحبل)", "hold": 2.5, "snd": "pull", "req": {"k": "act", "id": "generator"}})
			"radio_set":
				if match_.radio_restored: continue
				out.append({"key": id, "pos": pos, "r": 1.8, "label": "اضبط جهاز اللاسلكي", "hold": 4.0, "snd": "radio", "req": {"k": "act", "id": "radio_set"}})
			"pump":
				var empty := false
				for iid in mp.inv:
					if match_.items.has(iid) and match_.items[iid].kind == "fuel_can" and not match_.items[iid].full: empty = true
				if not empty: continue
				out.append({"key": id, "pos": pos, "r": 2.0, "label": "املأ الجالون", "hold": 4.0, "snd": "pour", "req": {"k": "act", "id": "pump%d" % int(ia.data.i)}})
			"switch":
				if match_.barrier_open: continue
				var i: int = ia.data.i
				out.append({"key": id, "pos": pos, "r": 1.5, "label": "المفتاح %d: %s" % [i + 1, "فوق" if match_.switches[i] else "تحت"], "req": {"k": "act", "id": "switch%d" % i}})
			"lever":
				if match_.barrier_open: continue
				out.append({"key": id, "pos": pos, "r": 1.7, "label": "اسحب الذراع الرئيسي", "hold": 1.5, "snd": "pull", "req": {"k": "act", "id": "lever"}})
	# items on the ground
	for id in match_.items:
		var it: Dictionary = match_.items[id]
		if str(it.holder) != "": continue
		var ip: Vector3 = it.pos
		if ip.distance_to(player.global_position) > 3.0: continue
		var lbl := "خذ: " + Items.label(str(it.kind))
		if str(it.kind) == "fuel_can": lbl += " (مليان)" if it.full else " (فاضي)"
		out.append({"key": "pick:" + id, "pos": ip + Vector3(0, 0.08, 0), "r": 2.0, "label": lbl, "req": {"k": "pick", "id": id}, "prio": 0.3})
	# the car
	if match_.phase >= 2 and car.global_position.distance_to(player.global_position) < 6.0:
		for s in 4:
			if match_.seat_taken(s): continue
			out.append({"key": "seat%d" % s, "pos": car.seat_door(s) + Vector3(0, 1.1, 0), "r": 1.9, "label": "اركب (السوّاق)" if s == 0 else "اركب السيارة", "req": {"k": "seat", "seat": s}, "no_los": true})
		var hood := car.hood_pos()
		if match_.engine_state != "running":
			out.append({"key": "hood", "pos": hood, "r": 2.2, "label": "سكّر غطاء المحرك" if car.hood_open else "افتح غطاء المحرك", "req": {"k": "act", "id": "hood"}, "no_los": true})
		if not match_.tools_at_car and match_.has_kind(n, "toolbox") != "":
			out.append({"key": "tools", "pos": hood + Vector3(0, -0.3, 0), "r": 2.6, "label": "حط العدّة عند السيارة", "req": {"k": "act", "id": "tools"}, "no_los": true, "prio": 0.5})
		var tools_ok := match_.tools_at_car or match_.has_kind(n, "toolbox") != ""
		for part in ["car_battery", "engine_part"]:
			if match_.req.get(part, false) and not match_.inst.get(part, false) and match_.has_kind(n, part) != "" and car.hood_open:
				if tools_ok: out.append({"key": "inst_" + part, "pos": hood, "r": 2.3, "label": "ركّب " + Match.PART_NAMES[part], "hold": 4.5, "snd": "ratchet", "req": {"k": "act", "id": part}, "no_los": true, "prio": 1.0})
				else: out.append({"key": "need_tools", "pos": hood, "r": 2.3, "label": "تحتاج عدّة التصليح", "no_los": true})
		if match_.req.get("fuse", false) and not match_.inst.get("fuse", false) and match_.has_kind(n, "fuse") != "":
			if tools_ok: out.append({"key": "inst_fuse", "pos": car.fuse_pos(), "r": 2.2, "label": "ركّب الفيوز", "hold": 2.5, "snd": "ratchet", "req": {"k": "act", "id": "fuse"}, "no_los": true, "prio": 1.0})
		if match_.req.get("fuel", false) and not match_.inst.get("fuel", false):
			for iid in mp.inv:
				if match_.items.has(iid) and match_.items[iid].kind == "fuel_can" and match_.items[iid].full:
					out.append({"key": "fuel", "pos": car.fuel_pos(), "r": 2.2, "label": "عبّي الوقود", "hold": 6.0, "snd": "pour", "req": {"k": "act", "id": "fuel"}, "no_los": true, "prio": 1.0})
					break
	# teammates on the ground
	for o in match_.players.values():
		if o.name == me or o.hp != "downed": continue
		if (o.pos as Vector3).distance_to(player.global_position) < 2.5:
			out.append({"key": "rev_" + o.name, "id": "revive", "who": o.name, "pos": (o.pos as Vector3) + Vector3(0, 0.3, 0), "r": 2.5, "label": "أسعف " + o.name, "hold": Match.REVIVE_TIME, "snd": "cloth", "no_los": true, "prio": 2.0})
	return out

# ================================================================ HUD state
func _hud_tick() -> void:
	var mp: Dictionary = match_.players.get(me, {})
	if mp.is_empty() or not _intro_done: return
	var hp: String = mp.hp
	if hp == "taken": hud.mode = "off" if spectate_cam == null else "off"
	elif hp == "grabbed": hud.mode = "grab"
	elif hp == "downed": hud.mode = "down"
	elif int(mp.seat) >= 0: hud.mode = "drive" if int(mp.seat) == 0 else "car"
	elif str(mp.hide) != "": hud.mode = "hide"
	else: hud.mode = "foot"
	hud.set_ignite(int(mp.seat) == 0 and match_.engine_state == "dead" and match_.phase >= 2)
	hud.battery = player.battery if player.has_flashlight else -1.0
	hud.set_flags(player.light_on, player.crouching)
	hud.stamina = player.stamina / Player.STAMINA
	hud.hurt = lerpf(hud.hurt, 0.8 if hp == "downed" or hp == "grabbed" else (0.45 if hp == "injured" else 0.0), 0.1)
	hud.bleed = float(mp.bleed) if hp == "downed" else -1.0
	hud.grab = float(mp.grab) if hp == "grabbed" else -1.0
	hud.objective = Match.PHASE_TEXT.get(match_.phase, "")
	hud.radio_on = match_.has_kind(me, "walkie") != ""
	hud.mic_on = Voice.transmitting
	hud.talking = Voice.talking_names()
	if int(mp.seat) >= 0:
		hud.speed_kmh = int(absf(car.speed) * 3.6) if int(mp.seat) == 0 else -1
		hud.station = car.station_name() if car.power > 0.3 and match_.engine_state != "dead" else ""
	else:
		hud.speed_kmh = -1
		hud.station = ""
	car.power = match_.car_power if match_.phase >= 2 else 1.0

func _on_my_hp(old: String, hp: String) -> void:
	match hp:
		"injured":
			if old == "healthy":
				player.shake(1.0)
				G.vibrate(220, 1.0)
				Sfx.play2d("male_pain" if player.male else "oof1", -2.0)
				hud.note("انجرحت! دوّر على إسعافات")
			elif old == "downed" or old == "grabbed":
				hud.note("قمت من جديد… بس انتبه")
		"downed":
			player.shake(1.2)
			G.vibrate(400, 1.0)
			Sfx.play2d("body_fall", 0.0)
			player.crouching = false
			player.set_flash(false)
		"grabbed":
			G.vibrate(600, 1.0)
			Sfx.play2d("scream1" if not player.male else "struggle_m1", 0.0)
		"healthy":
			if old == "injured": hud.note("حالتك أحسن الحين")
		"taken":
			player.set_flash(false)
			hud.note("أخذك…", 5.0)
			_start_spectate()

# ================================================================ spectating after being taken
func _start_spectate() -> void:
	spectate_cam = Camera3D.new()
	spectate_cam.fov = 70.0
	world.add_child(spectate_cam)
	spectate_cam.current = true
	hud.mode = "off"

func _spectate(dt: float) -> void:
	if spectate_cam == null: return
	var alive_list := []
	for n in avatars:
		var p: Dictionary = match_.players.get(n, {})
		if not p.is_empty() and match_.alive(p) and p.hp != "taken": alive_list.append(n)
	if alive_list.is_empty(): return
	var a: Avatar = avatars[alive_list[spectate_i % alive_list.size()]]
	var behind := a.global_position - a.global_transform.basis.z * 3.0 + Vector3(0, 2.2, 0)
	spectate_cam.global_position = spectate_cam.global_position.lerp(behind, minf(1.0, dt * 3.0))
	spectate_cam.look_at(a.global_position + Vector3(0, 1.4, 0))
	hud.say("تشاهد: " + a.pname, 0.5)

# ================================================================ events from the match
func _on_event(ev: Dictionary) -> void:
	var k: String = str(ev.get("k", ""))
	var mine: bool = str(ev.get("by", "")) == me or str(ev.get("who", "")) == me
	match k:
		"pick":
			_ensure_item(ev.id)
			var at: Vector3 = match_.items[ev.id].pos
			Sfx.play3d("pickup", at, -4.0, 1.0, 12.0)
			if mine:
				hud.note("أخذت: " + Items.label(str(ev.kind)))
				if str(ev.kind) == "walkie": hud.say("اضغط زر «لاسلكي» عشان تكلّم الفريق من بعيد", 4.0)
		"drop":
			_ensure_item(ev.id)
			Sfx.play3d("drop", match_.items[ev.id].pos, -4.0, randf_range(0.9, 1.1), 18.0)
		"evidence":
			Sfx.play3d("page", match_.items[ev.id].pos, 0.0, 1.0, 10.0)
			hud.note("دليل %d / 3" % int(ev.n), 3.5)
			var txt := {"ev_photos": "ألبوم صور قديم: في كل صورة عائلية، فيه شخص طويل واقف وراهم بين الأشجار. محد يطالعه.",
				"ev_tape": "شريط تسجيل: «…هو يتعلّم أصواتنا. اليوم كلّمني بصوت زوجتي من الغابة. إذا سمعتوني أطلب مساعدة على اللاسلكي… لا تصدقون.»",
				"ev_badge": "بطاقة حارس الغابة: سالم العتيبي. مكتوب وراها بخط اليد: «توفي في الحادث — ١٩٩٤»."}
			if mine: _open_reader(Items.label(str(ev.kind)), txt.get(str(ev.kind), ""))
		"flashlight":
			if mine:
				hud.note("لقيت مصباح! (زر «مصباح»)")
				player.has_flashlight = true
				player.battery = maxf(player.battery, 0.75)
			Sfx.play3d("pickup", player.global_position, -6.0)
		"glovebox":
			Sfx.play3d("locker", car.global_position + Vector3(0, 1, 0), -8.0, 1.4, 8.0)
			if mine:
				hud.note("لقيت مصباح في الدرج")
				player.has_flashlight = true
				player.battery = 0.7
		"door":
			var d: Door = world.doors.get(ev.id)
			if d:
				if str(ev.get("by", "")) == "#slam":
					Sfx.play3d("door_close", d.center(), 6.0, 0.8, 50.0)
					d._speed = 9.0
					get_tree().create_timer(0.6).timeout.connect(func(): d._speed = 2.2)
				else:
					Sfx.play3d("creak%d" % randi_range(1, 2) if ev.open else "door_close", d.center(), -2.0, randf_range(0.9, 1.1), 25.0)
				if mine: player.reach(d.center(), 0.5)
		"locked":
			var d2: Door = world.doors.get(ev.id)
			if d2: Sfx.play3d("locked", d2.center(), -2.0, 1.0, 12.0)
			if mine: hud.note("مقفل… يحتاج " + Items.label(d2.key) if d2 else "مقفل")
		"unlock":
			var d3: Door = world.doors.get(ev.id)
			if d3: Sfx.play3d("unlock", d3.center(), -2.0, 1.0, 12.0)
		"seat":
			Sfx.play3d("car_door", car.global_position + Vector3(0, 1, 0), -2.0, randf_range(0.95, 1.05), 30.0)
		"hit":
			var hp: Vector3 = match_.players[ev.who].pos if match_.players.has(ev.who) else Vector3.ZERO
			Sfx.play3d("impact", hp + Vector3(0, 1, 0), 0.0, 1.0, 30.0)
		"grabbed":
			if not mine: hud.say("«" + str(ev.who) + "» انمسك! سلّطوا الضوء عليه أو روحوا له!", 5.0)
		"released":
			Sfx.play3d("shriek", creature.global_position + Vector3(0, 2, 0), 2.0, 1.0, 60.0)
		"revived":
			Sfx.play3d("heal_other", match_.players[ev.who].pos, -4.0, 1.0, 12.0)
			if str(ev.who) == me: hud.note("أسعفك " + str(ev.by))
		"healed":
			if mine: Sfx.play2d("healed", -4.0)
		"reviving":
			if str(ev.who) == me: hud.note(str(ev.by) + " يسعفك…")
		"taken":
			if str(ev.who) != me:
				hud.say("«" + str(ev.who) + "» اختفى في الظلام…", 5.0)
				Sfx.play3d("scream2", match_.players[ev.who].pos, 4.0, 1.0, 120.0)
		"battery":
			if mine:
				player.battery = 1.0
				Sfx.play2d("battery", -4.0)
				hud.note("بطارية جديدة")
		"flare":
			var at2 := Match._v3(ev.at)
			var node := Node3D.new()
			world.add_child(node)
			node.global_position = at2 + Vector3(0, 0.1, 0)
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.25, 0.12)
			l.omni_range = 14.0
			l.light_energy = 2.5
			l.shadow_enabled = true
			l.light_volumetric_fog_energy = 2.0
			node.add_child(l)
			var fm := Items.mesh("flare")
			node.add_child(fm)
			var spark := Sfx.emitter("flare_loop", node, -4.0, 20.0)
			spark.play()
			Sfx.play3d("flare_ignite", at2, 0.0, 1.0, 25.0)
			flare_nodes.append([node, float(ev.until)])
		"tools_at_car":
			Sfx.play3d("clank", car.hood_pos(), 0.0, 1.0, 20.0)
			hud.note("العدّة صارت عند السيارة")
		"install":
			Sfx.play3d("clank", car.hood_pos(), 0.0, 1.0, 20.0)
			var nm: String = "الوقود" if ev.part == "fuel" else Match.PART_NAMES.get(ev.part, "")
			hud.note("تم: " + nm + (" — باقي: " + "، ".join(match_.missing_parts()) if not match_.all_parts_in() else " — كل شي جاهز! شغّلوا السيارة"), 4.0)
			if ev.part == "car_battery":
				car.power = 1.0
		"hood":
			Sfx.play3d("creak2", car.hood_pos(), -2.0, 0.7, 20.0)
		"generator":
			Sfx.play3d("gen_done", world.generator_pos, 2.0, 1.0, 60.0)
			var g := Sfx.emitter("gen_run", world, 0.0, 45.0)
			g.global_position = world.generator_pos + Vector3(0, 0.8, 0)
			g.play()
			var hum := Sfx.emitter("power_hum", world, -8.0, 14.0)
			hum.global_position = Vector3(-33, 2.5, -139)
			hum.play()
			hud.say("المولّد اشتغل… صوته عالي. أكيد شي سمعه.", 4.0)
		"gen_fail":
			Sfx.play3d("sputter", world.generator_pos, 0.0, 1.3, 40.0)
			hud.note("ما اشتغل… جرّب مرة ثانية")
		"radio":
			_ranger_broadcast()
		"switch":
			Sfx.play3d("breaker", world.interactables["switch%d" % int(ev.i)].pos, -4.0, 1.0, 15.0)
		"barrier":
			Sfx.play3d("breaker", world.interactables["lever"].pos, 2.0, 0.8, 20.0)
			Sfx.play3d("barrier_motor", Vector3(0, 1.5, World.BARRIER_Z), 6.0, 1.0, 120.0)
			Sfx.play3d("power_hum", world.interactables["lever"].pos, 0.0, 1.0, 20.0)
			hud.say("صوت محرك بعيد… الحاجز على الطريق انفتح.", 5.0)
		"spark":
			Sfx.play3d("spark", world.interactables["lever"].pos, 4.0, 1.0, 50.0)
			hud.note("ترتيب غلط! شرارة… وصوت عالي")
			if player.global_position.distance_to(world.interactables["lever"].pos) < 4.0: player.shake(0.6)
		"breakdown":
			_breakdown_fx()
		"phase":
			hud.say(Match.PHASE_TEXT.get(int(ev.p), ""), 6.0)
			if int(ev.p) == 5: Sfx.play2d("sting", -4.0)
		"crank":
			if not bool(ev.ok):
				var miss: Array = ev.get("missing", [])
				hud.note("ما اشتغلت…" + (" ناقص: " + "، ".join(miss) if miss.size() > 0 else ""), 4.0)
			else:
				hud.say("اشتغلت!! سوقوا… الحين!", 4.0)
		"station":
			Sfx.play3d("tune_sweep", car.global_position + Vector3(0, 1.1, 0), -10.0, 1.0, 10.0)
		"hide":
			if not mine and match_.players.has(ev.who): pass
		"found":
			if mine:
				player.shake(1.5)
				Sfx.play2d("scare", 0.0)
		"csound": _creature_sound(ev)
		"scare_house":
			Sfx.play3d("whisper%d" % randi_range(1, 4), Vector3(47, 1.5, -24), 4.0, 0.9, 30.0)
			Sfx.play3d("house_creak2", Vector3(44, 2.5, -20), 2.0, 0.8, 30.0)
			for f in world.flicker:
				var l2: Light3D = f[0]
				if is_instance_valid(l2) and World.HOUSE_RECT.grow(4.0).has_point(Vector2(l2.global_position.x, l2.global_position.z)):
					f[1] = 0.0
			if World.HOUSE_RECT.grow(2.0).has_point(Vector2(player.global_position.x, player.global_position.z)):
				player.shake(0.5)
				player.flicker = 2.5
		"msg":
			if str(ev.get("to", "")) == me: hud.note(str(ev.text), 3.5)
		"end": _ending(str(ev.kind), ev)

func _creature_sound(ev: Dictionary) -> void:
	var at := Match._v3(ev.at)
	match str(ev.s):
		"knock": Sfx.play3d("knock", at, 6.0, randf_range(0.9, 1.05), 40.0)
		"knock_metal": Sfx.play3d("knock_metal", at, 4.0, 1.0, 30.0)
		"growl": Sfx.play3d("growl%d" % randi_range(1, 2), at, 4.0, 1.0, 60.0)
		"shriek": Sfx.play3d("shriek", at, 6.0, randf_range(0.9, 1.1), 90.0)
		"click": Sfx.play3d("click%d" % randi_range(1, 3), at, 0.0, 1.0, 30.0)
		"whisper": Sfx.play3d("whisper%d" % randi_range(1, 4), at, 0.0, 1.0, 35.0)
		"creak": Sfx.play3d("house_creak%d" % randi_range(1, 2), at, 0.0, 1.0, 40.0)
		"distant": Sfx.play3d(["scream_beast", "groan1", "groan2", "groan3"][randi() % 4], at, -4.0, randf_range(0.8, 0.95), 120.0)
		"hit":
			Sfx.play3d("impact", at, 4.0, 0.9, 30.0)
			if str(ev.who) == me: Sfx.play2d("sting", -6.0)
		"rip":
			Sfx.play3d("locker", at, 6.0, 0.7, 30.0)
			Sfx.play3d("shriek", at, 6.0, 1.0, 60.0)
		"mimic":
			Voice.play_mimic(str(ev.get("who", "")), at, _char_of(str(ev.get("who", ""))))

func _char_of(n: String) -> String:
	var p: Dictionary = match_.players.get(n, {})
	return str(p.get("char", "survivor2"))

func _breakdown_fx() -> void:
	hud.say("…شنو صاير للسيارة؟", 3.0)
	G.vibrate(150, 0.5)
	get_tree().create_timer(3.0).timeout.connect(func():
		if creature.fade > 0.5: hud.say("فيه أحد واقف على الطريق!", 3.0)
		Sfx.play2d("sting", -6.0))
	get_tree().create_timer(6.5).timeout.connect(func():
		hud.say("المحرك مات. انزلوا وشوفوا شنو صاير.", 5.0))

func _ranger_broadcast() -> void:
	var lines := [
		"«…هنا مركز حراسة الغابة… إذا أحد يسمعني رد…»",
		"«الطريق مسكّر بالحاجز. يفتح من غرفة التحكم في نفق الصيانة… شرق الطريق.»",
		"«مفتاح غرفة التحكم في مكتب المحطة. والترتيب مكتوب في غرفة الصيانة.»",
		"«ولا تصدقون أي صوت ينادي من الغابة… حتى لو كان صوت واحد منكم.»",
	]
	var at := world.radio_pos
	var p := Sfx.emitter("station_talk_loop", world, 0.0, 25.0)
	p.global_position = at
	p.bus = "Radio"
	p.play()
	var i := 0
	for l in lines:
		get_tree().create_timer(1.0 + i * 4.5).timeout.connect(func(): hud.say(l, 4.4))
		i += 1
	get_tree().create_timer(1.0 + lines.size() * 4.5).timeout.connect(func(): p.queue_free())

func _on_noise(pos: Vector3, radius: float) -> void:
	if radius < 6.0: return
	_noise_t -= 0.0
	if Time.get_ticks_msec() - _last_noise_ms < 700: return
	_last_noise_ms = Time.get_ticks_msec()
	_req({"k": "noise", "at": [pos.x, pos.y, pos.z], "r": radius})

var _noise_t := 0.0
var _last_noise_ms := 0

# ================================================================ endings
func _ending(kind: String, ev: Dictionary) -> void:
	if ending != "": return
	ending = kind
	hud.release_all()
	hud.mode = "off"
	var secs := float(ev.get("time", 0.0))
	var mp: Dictionary = match_.players.get(me, {})
	var escaped: bool = kind != "fail" and mp.get("hp", "") != "taken" and int(mp.get("seat", -1)) >= 0
	G.record_ending(kind, escaped, secs)
	var t := create_tween()
	if kind == "loop":
		t.tween_property(hud, "dark", 1.0, 2.5)
		t.tween_callback(func():
			place_car_on_road(World.CAR_START.z - 60.0)
			car.engine = "running"
			car.speed = 12.0)
		t.tween_property(hud, "dark", 0.0, 2.0)
		t.tween_interval(4.0)
	elif kind == "fail":
		t.tween_interval(2.5)
	else:
		t.tween_interval(1.5)
	t.tween_property(hud, "dark", 1.0, 2.5)
	t.tween_callback(func(): _show_results(kind, ev))

func _show_results(kind: String, ev: Dictionary) -> void:
	results = Control.new()
	results.set_anchors_preset(Control.PRESET_FULL_RECT)
	results.theme = UIKit.theme()
	ui_layer.add_child(results)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	results.add_child(bg)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.custom_minimum_size = Vector2(900, 0)
	v.position = Vector2(-450, -280)
	v.add_theme_constant_override("separation", 18)
	results.add_child(v)
	var e: Array = ENDINGS.get(kind, ["", ""])
	var title := UIKit.label(e[0], 54, G.ACCENT if kind != "fail" else G.DANGER)
	v.add_child(title)
	var story := UIKit.label(e[1], 24, Color(0.88, 0.85, 0.8))
	story.custom_minimum_size = Vector2(900, 120)
	v.add_child(story)
	var rows: Array = ev.get("rows", [])
	var stat := "الوقت: %s    —    الأدلة: %d / 3" % [G.clock(float(ev.get("time", 0.0))), int(ev.get("evidence", 0))]
	v.add_child(UIKit.label(stat, 20, Color(0.7, 0.68, 0.62)))
	var names := []
	for r in rows:
		var st: String = {"escaped": "نجا", "taken": "اختفى", "healthy": "بقي في الغابة", "injured": "بقي في الغابة", "downed": "بقي في الغابة", "grabbed": "اختفى"}.get(str(r.hp), str(r.hp))
		names.append("%s: %s" % [r.name, st])
	v.add_child(UIKit.label("   ·   ".join(names), 20, Color(0.8, 0.78, 0.72)))
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 20)
	v.add_child(hb)
	hb.add_child(UIKit.accent_button("القائمة الرئيسية", func(): finished.emit(kind)))
	results.modulate.a = 0.0
	create_tween().tween_property(results, "modulate:a", 1.0, 1.5)
	Sfx.play2d("final", -6.0)

# ================================================================ panels: journal, reader, pause
func _make_panels() -> void:
	journal = _panel(Vector2(620, 520))
	reader = _panel(Vector2(700, 420))
	pause_menu = _panel(Vector2(560, 560))

func _panel(sz: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme = UIKit.theme()
	p.custom_minimum_size = sz
	p.visible = false
	ui_layer.add_child(p)
	return p

func _center(p: Control) -> void:
	var vp := get_viewport().get_visible_rect().size
	p.reset_size()
	p.position = (vp - p.size) * 0.5

func _clear(p: Control) -> VBoxContainer:
	for c in p.get_children(): c.queue_free()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	return v

func _toggle_journal() -> void:
	if journal.visible:
		journal.visible = false
		return
	var v := _clear(journal)
	v.add_child(UIKit.label("المهام", 30, G.ACCENT))
	v.add_child(UIKit.label(Match.PHASE_TEXT.get(match_.phase, ""), 20, Color(0.85, 0.82, 0.75)))
	if match_.phase >= 2:
		for row in match_.checklist():
			var l := UIKit.label(str(row[0]), 20, Color(0.55, 0.85, 0.6) if row[1] else Color(0.9, 0.88, 0.84), HORIZONTAL_ALIGNMENT_RIGHT)
			v.add_child(l)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(hb)
	hb.add_child(UIKit.button("إغلاق", func(): journal.visible = false, 22, 200, 54))
	journal.visible = true
	_center.call_deferred(journal)

func _open_note(id: String) -> void:
	var n: Dictionary = world.notes.get(id, {})
	Sfx.play2d("page", -4.0)
	_open_reader(str(n.get("title", "")), str(n.get("text", "")))

func _open_reader(title: String, text: String) -> void:
	var v := _clear(reader)
	v.add_child(UIKit.label(title, 28, G.ACCENT))
	var body := UIKit.label(text, 22, Color(0.9, 0.87, 0.8))
	body.custom_minimum_size = Vector2(640, 200)
	v.add_child(body)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(hb)
	hb.add_child(UIKit.button("تم", func(): reader.visible = false, 22, 200, 54))
	reader.visible = true
	_center.call_deferred(reader)

func _toggle_pause() -> void:
	if pause_menu.visible:
		pause_menu.visible = false
		return
	var v := _clear(pause_menu)
	v.add_child(UIKit.label("متوقف مؤقتاً" if not Net.online else "القائمة (اللعبة مستمرة)", 28, G.ACCENT))
	v.add_child(UIKit.label("حساسية النظر", 18))
	v.add_child(UIKit.slider(0.3, 2.5, G.look_sens, 0.05, func(x): G.look_sens = x; G.save_settings()))
	v.add_child(UIKit.label("الإضاءة", 18))
	v.add_child(UIKit.slider(0.6, 1.6, G.brightness, 0.05, func(x):
		G.brightness = x
		world.set_brightness(x)
		G.save_settings()))
	v.add_child(UIKit.label("الصوت", 18))
	v.add_child(UIKit.slider(0.0, 1.0, G.vol_master, 0.05, func(x): G.vol_master = x; G.save_settings()))
	v.add_child(UIKit.button("كمّل", func(): pause_menu.visible = false, 22, 420, 56))
	v.add_child(UIKit.button("اطلع من اللعبة", func():
		pause_menu.visible = false
		finished.emit("quit"), 22, 420, 56))
	pause_menu.visible = true
	if not Net.online: get_tree().paused = false
	_center.call_deferred(pause_menu)

# ================================================================ network
func _on_match_send(msg: Dictionary) -> void:
	if not Net.online: return
	Net.broadcast(msg)

func _net_tick(dt: float) -> void:
	pass

func _on_net(from: String, msg: Dictionary) -> void:
	if not built: return
	var t: String = str(msg.get("t", ""))
	match t:
		"req":
			if is_host:
				var d: Dictionary = msg.get("d", {})
				if str(d.get("k", "")) == "hello":
					if not match_.players.has(from):
						var c := "survivor1"
						for r in Net.roster:
							if str(r.name) == from: c = str(r.char)
						match_.add_late_player(from, c)
					else:
						match_.players[from].conn = true
					Net.send_to(from, {"t": "full", "d": match_.snapshot_full()})
					return
				match_.request(from, d)
		"snap":
			if not is_host:
				var d2: Dictionary = msg.get("d", {})
				match_.apply_fast(d2)
				if d2.has("c"): creature.apply_row(d2.c)
				if d2.has("car") and not (player.seat == 0 and car.driver_local):
					var cr: Array = d2.car
					car.follow(Vector3(float(cr[0]), float(cr[1]), float(cr[2])), float(cr[3]), float(cr[4]), 0.0)
					car.steer = float(cr[5])
					car.lights_on = int(cr[6]) == 1
				car.engine = match_.engine_state if match_.engine_state != "cranking" else car.engine
		"full":
			if not is_host:
				match_.apply_full(msg.get("d", {}))
		"ev":
			if not is_host:
				match_.apply_event(msg.get("d", {}))

func _on_peer_left(n: String) -> void:
	if match_ and match_.players.has(n):
		match_.players[n].conn = false
		if is_host:
			var p: Dictionary = match_.players[n]
			if p.hp == "grabbed": match_.release_player(n, "left")
			match_._drop_all(p)
		hud.note(n + " طلع من اللعبة", 3.0)

func _on_peer_joined(n: String) -> void:
	if match_ and match_.players.has(n):
		match_.players[n].conn = true
		hud.note(n + " رجع", 3.0)

## The host left: if I am the new host I take over from the last full state I had.
func _on_host_changed(new_host: String) -> void:
	if new_host != me or is_host: return
	is_host = true
	match_.is_host = true
	creature.authority = true
	match_.started = true
	hud.note("صرت أنت المضيف", 3.0)
