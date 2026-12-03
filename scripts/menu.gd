class_name Menu
extends Node3D
## The menus, over a 3D backdrop: the car stopped on the forest road at night, headlights on,
## the four friends standing by it. Everything is in Arabic; no account, only a name.

signal play_solo(char_id: String)

var ui: CanvasLayer
var root: Control
var panel: VBoxContainer
var page := ""
var cam: Camera3D
var chars := {}           # char id -> CharacterRig
var spot: SpotLight3D
var sel_char := ""
var _t := 0.0
var _fig: Node3D
var _invites: Array = []
var _toast: Label
var _toast_t := 0.0
var _friend_edit: LineEdit

func _ready() -> void:
	sel_char = G.char_id
	_backdrop()
	ui = CanvasLayer.new()
	add_child(ui)
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UIKit.theme()
	ui.add_child(root)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.0)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)
	_toast = UIKit.label("", 22, G.ACCENT.lightened(0.2))
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.position = Vector2(-400, 20)
	_toast.size = Vector2(800, 50)
	root.add_child(_toast)
	Net.room_changed.connect(_on_room)
	Net.status_changed.connect(_refresh)
	Net.invited.connect(_on_invited)
	Net.presence_changed.connect(func(_o): _refresh())
	Net.note.connect(func(t): _note(t))

func _note(t: String) -> void:
	_toast.text = t
	_toast_t = 3.5

# ---------------------------------------------------------------- 3D backdrop
func _backdrop() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.005, 0.006, 0.01)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.36, 0.5)
	env.ambient_light_energy = 0.12
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1 * G.brightness
	env.fog_enabled = true
	env.fog_light_color = Color(0.04, 0.05, 0.07)
	env.fog_density = 0.035
	if G.quality >= 1:
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.03
		env.volumetric_fog_albedo = Color(0.6, 0.65, 0.7)
		env.volumetric_fog_length = 40.0
	env.glow_enabled = true
	env.glow_intensity = 0.4
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.64, 0.86)
	moon.light_energy = 0.12
	moon.rotation_degrees = Vector3(-40, 160, 0)
	add_child(moon)
	# ground and road
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(160, 160)
	g.mesh = pm
	g.material_override = Mats.ground_shader()
	add_child(g)
	var road := MeshInstance3D.new()
	var rm := PlaneMesh.new()
	rm.size = Vector2(10, 160)
	road.mesh = rm
	var rmat := Mats.road_shader()
	road.material_override = rmat
	road.position.y = 0.02
	add_child(road)
	# a ring of trees
	var w := World.new()
	var tm := [w._tree_mesh(0, true), w._tree_mesh(1, true), w._tree_mesh(2, true)]
	w.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 90:
		var x := rng.randf_range(-45, 45)
		var z := rng.randf_range(-60, 30)
		if absf(x) < 8.0: continue
		var mi := MeshInstance3D.new()
		mi.mesh = tm[rng.randi_range(0, 2)]
		mi.position = Vector3(x, -0.2, z)
		mi.rotation.y = rng.randf() * TAU
		mi.scale = Vector3.ONE * rng.randf_range(0.8, 1.2)
		add_child(mi)
	# the car, lights on
	var car := Car.new()
	add_child(car)
	car.setup()
	car.position = Vector3(1.9, 0.05, 0)
	car.rotation.y = PI
	car.set_physics_process(false)
	car.lights_on = true
	car.set_station(0)
	car.engine_snd.volume_db = -30.0
	car._visuals(0.016)
	# the four friends
	var xs := [-1.4, -0.4, 0.6, 1.6]
	for i in G.CHARS.size():
		var c: String = G.CHARS[i]
		var r := CharacterRig.new()
		add_child(r)
		r.setup(c, ["idle", "injured"])
		r.position = Vector3(-1.2 + xs[i] * 0.0 - 0.3, 0, 2.2 + i * 1.15)
		r.position = Vector3(-0.9 - (i % 2) * 0.5, 0.0, 3.2 - i * 1.25)
		r.rotation.y = PI * 0.5 + 0.25
		chars[c] = r
		var lb := Label3D.new()
		lb.text = G.char_name(c)
		lb.position = Vector3(0, 2.1, 0)
		lb.pixel_size = 0.004
		lb.font_size = 44
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.modulate = Color(0.95, 0.9, 0.8, 0.0)
		var f := UIKit.font()
		if f: lb.font = f
		lb.name = "Tag"
		r.add_child(lb)
	spot = SpotLight3D.new()
	spot.light_color = Color(1.0, 0.85, 0.65)
	spot.light_energy = 3.0
	spot.spot_range = 8.0
	spot.spot_angle = 18.0
	spot.shadow_enabled = true
	add_child(spot)
	# something stands far behind, between the trees
	var fig := Node3D.new()
	add_child(fig)
	fig.position = Vector3(-14, 0, -26)
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.18
	cm.height = 2.5
	body.mesh = cm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.5, 0.48, 0.44)
	fm.roughness = 0.8
	body.material_override = fm
	body.position.y = 1.25
	fig.add_child(body)
	_fig = fig
	cam = Camera3D.new()
	cam.fov = 55.0
	cam.current = true
	add_child(cam)
	cam.position = Vector3(-6.5, 1.6, 7.5)
	cam.look_at(Vector3(-0.5, 1.0, 1.0))
	var amb := AudioStreamPlayer.new()
	amb.stream = Sfx.loop("wind_loop")
	amb.bus = "Ambience"
	amb.volume_db = -14.0
	add_child(amb)
	amb.play()
	var cr := AudioStreamPlayer.new()
	cr.stream = Sfx.loop("crickets_loop")
	cr.bus = "Ambience"
	cr.volume_db = -18.0
	add_child(cr)
	cr.play()

func _process(dt: float) -> void:
	_t += dt
	cam.position = Vector3(-6.5 + sin(_t * 0.08) * 0.6, 1.6 + sin(_t * 0.13) * 0.08, 7.5 + cos(_t * 0.07) * 0.4)
	var focus := Vector3(-0.5, 1.0, 1.0)
	if page in ["solo", "lobby"] and chars.has(sel_char):
		var r: CharacterRig = chars[sel_char]
		focus = r.global_position + Vector3(0, 1.1, 0)
		spot.global_position = r.global_position + Vector3(-2.5, 3.5, 1.0)
		spot.look_at(r.global_position + Vector3(0, 1.0, 0))
		spot.light_energy = lerpf(spot.light_energy, 4.0, dt * 3.0)
	else:
		spot.light_energy = lerpf(spot.light_energy, 0.0, dt * 3.0)
	var want := cam.global_transform.looking_at(focus, Vector3.UP)
	cam.global_basis = cam.global_basis.slerp(want.basis, minf(1.0, dt * 2.0)).orthonormalized()
	for c in chars:
		var tag := (chars[c] as Node3D).get_node("Tag") as Label3D
		var shown: bool = page in ["solo", "lobby"] and (c == sel_char or page == "lobby")
		tag.modulate.a = lerpf(tag.modulate.a, 0.9 if shown else 0.0, dt * 4.0)
	_fig.visible = fmod(_t, 23.0) > 15.0 and fmod(_t, 23.0) < 19.0
	_toast_t = maxf(0.0, _toast_t - dt)
	_toast.modulate.a = clampf(_toast_t, 0.0, 1.0)

# ---------------------------------------------------------------- pages
func open(p: String) -> void:
	if G.username.strip_edges() == "": p = "name"
	page = p
	if panel: panel.get_parent().queue_free()
	var holder := PanelContainer.new()
	holder.add_theme_stylebox_override("panel", UIKit.panel_box(Color(0.02, 0.02, 0.025, 0.78), Color(1, 1, 1, 0.06), 22, 26))
	root.add_child(holder)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(560, 600)
	holder.add_child(scroll)
	panel = VBoxContainer.new()
	panel.add_theme_constant_override("separation", 12)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(panel)
	match p:
		"name": _page_name()
		"main": _page_main()
		"solo": _page_solo()
		"online": _page_online()
		"lobby": _page_lobby()
		"settings": _page_settings()
		"help": _page_help()
	_place.call_deferred(holder)

func _place(holder: Control) -> void:
	var s := UIKit.safe_rect(get_viewport())
	holder.reset_size()
	holder.position = Vector2(s.end.x - holder.size.x - 20, s.get_center().y - holder.size.y * 0.5)

func _refresh() -> void:
	if page in ["online", "lobby"]: open(page)

func _title(t: String, sub := "") -> void:
	panel.add_child(UIKit.label(t, 40, G.ACCENT))
	if sub != "": panel.add_child(UIKit.label(sub, 18, Color(0.75, 0.72, 0.66)))

func _btn(t: String, cb: Callable, accent := false) -> Button:
	var b := UIKit.accent_button(t, cb, 24, 480, 64) if accent else UIKit.button(t, cb, 22, 480, 58)
	panel.add_child(b)
	return b

func _page_name() -> void:
	_title("LAST MILE", "الميل الأخير")
	panel.add_child(UIKit.label("شنو اسمك؟ أصدقاؤك يدعونك فيه.\n(بدون حساب ولا تسجيل)", 20))
	var e := LineEdit.new()
	e.placeholder_text = "اسمك"
	e.max_length = 20
	e.custom_minimum_size = Vector2(480, 60)
	e.add_theme_font_size_override("font_size", 24)
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(e)
	var done := func():
		var n := e.text.strip_edges()
		if n == "": return
		G.username = n
		G.save_settings()
		DisplayServer.virtual_keyboard_hide()
		open("main")
	e.text_submitted.connect(func(_t): done.call())
	_btn("تم", done, true)

func _page_main() -> void:
	_title("LAST MILE", "الميل الأخير")
	_btn("العب وحدك", func(): open("solo"), true)
	_btn("العب مع الربع (أونلاين)", func():
		Net.connect_server()
		open("online"))
	_btn("الإعدادات", func(): open("settings"))
	_btn("طريقة اللعب", func(): open("help"))
	var st := "نجوت %d من %d  ·  النهايات: %d / 5" % [G.escapes, G.games, G.endings_seen.size()]
	if G.best_time > 0.0: st += "  ·  أسرع هروب: " + G.clock(G.best_time)
	panel.add_child(UIKit.label(st, 16, Color(0.65, 0.62, 0.56)))

func _char_row() -> void:
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 8)
	panel.add_child(hb)
	for c in G.CHARS:
		var b := UIKit.button(G.char_name(c), func():
			sel_char = c
			G.char_id = c
			G.save_settings()
			if not Net.room.is_empty(): Net.set_char(c)
			open(page), 20, 110, 54)
		if c == sel_char:
			b.add_theme_stylebox_override("normal", UIKit.panel_box(Color(0.3, 0.2, 0.1, 0.9), G.ACCENT, 14))
		hb.add_child(b)

func _page_solo() -> void:
	_title("اختر شخصيتك")
	_char_row()
	panel.add_child(UIKit.label("الساعة ٢:١٧ الفجر. الطريق فاضي… والسيارة تسوي أصوات غريبة.", 18, Color(0.8, 0.77, 0.7)))
	_btn("ابدأ", func(): play_solo.emit(sel_char), true)
	_btn("رجوع", func(): open("main"))

func _page_online() -> void:
	_title("مع الربع")
	var st := {"off": "غير متصل", "connecting": "يتصل بالسيرفر…", "online": "متصل باسم: " + Net.me, "error": "ما قدرت أتصل — تأكد من الإنترنت وعنوان السيرفر"}
	panel.add_child(UIKit.label(st.get(Net.state, Net.state), 18, Color(0.6, 0.9, 0.65) if Net.state == "online" else Color(0.95, 0.7, 0.5)))
	if Net.state == "error": _btn("أعد المحاولة", func():
		Net.state = "off"
		Net.connect_server()
		open("online"))
	if not Net.room.is_empty():
		_btn("ارجع للغرفة", func(): open("lobby"), true)
	elif Net.state == "online":
		_btn("سوّ غرفة خاصة", func():
			Net.create_room()
			open("lobby"), true)
	# invites waiting
	for inv in _invites:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		panel.add_child(row)
		row.add_child(UIKit.label(str(inv[0]) + " يدعوك", 20))
		row.add_child(UIKit.button("انضم", func():
			Net.join(str(inv[1]), str(inv[0]))
			_invites.erase(inv)
			open("lobby"), 20, 120, 50))
	_friends_block(false)
	_btn("رجوع", func():
		if Net.room.is_empty(): Net.disconnect_server()
		open("main"))

func _friends_block(inviting: bool) -> void:
	panel.add_child(UIKit.label("الأصدقاء", 24, G.ACCENT))
	if G.friends.is_empty():
		panel.add_child(UIKit.label("أضف أصدقاءك بأسمائهم اللي حطوها في اللعبة.", 17, Color(0.7, 0.68, 0.62)))
	for f in G.friends:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		panel.add_child(row)
		var pres: Dictionary = Net.friends_online.get(f, {})
		var on := not pres.is_empty()
		var status := "متصل" if on else "غير متصل"
		if on and pres.get("room") != null: status = "في غرفة" if str(pres.get("state", "")) == "lobby" else "يلعب"
		var l := UIKit.label("%s — %s" % [f, status], 19, Color(0.6, 0.95, 0.65) if on else Color(0.6, 0.58, 0.55), HORIZONTAL_ALIGNMENT_RIGHT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		if inviting and on:
			row.add_child(UIKit.button("ادعُ", func(): Net.invite(f), 18, 90, 46))
		elif on and pres.get("room") != null and str(pres.get("state", "")) == "lobby" and Net.room.is_empty():
			row.add_child(UIKit.button("انضم", func():
				Net.join(str(pres.get("room")), f)
				open("lobby"), 18, 90, 46))
		row.add_child(UIKit.button("حذف", func():
			var arr := Array(G.friends)
			arr.erase(f)
			G.friends = PackedStringArray(arr)
			G.save_settings()
			open(page), 16, 70, 46))
	var add := HBoxContainer.new()
	add.add_theme_constant_override("separation", 8)
	panel.add_child(add)
	_friend_edit = LineEdit.new()
	_friend_edit.placeholder_text = "اسم صديق"
	_friend_edit.custom_minimum_size = Vector2(300, 52)
	_friend_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add.add_child(_friend_edit)
	var do_add := func():
		var n := _friend_edit.text.strip_edges()
		DisplayServer.virtual_keyboard_hide()
		if n == "" or n == G.username or n in G.friends: return
		G.friends.append(n)
		G.save_settings()
		Net._raw({"t": "friends", "list": Array(G.friends)})
		open(page)
	_friend_edit.text_submitted.connect(func(_t): do_add.call())
	add.add_child(UIKit.button("أضف", do_add, 18, 100, 52))

func _on_invited(from: String, room_id: String) -> void:
	_invites.append([from, room_id])
	_note(from + " يدعوك للعب")
	G.vibrate(80, 0.5)
	if page in ["online", "main"]: open("online")

func _on_room() -> void:
	if not Net.room.is_empty():
		for m in Net.room.get("members", []):
			if str(m.name) == Net.me: sel_char = str(m.get("char", sel_char))
		if page != "lobby": open("lobby")
		else: open("lobby")
	elif page == "lobby":
		open("online")

func _page_lobby() -> void:
	if Net.room.is_empty():
		_title("الغرفة")
		panel.add_child(UIKit.label("جاري التجهيز…", 18))
		_btn("رجوع", func(): open("online"))
		return
	var host := str(Net.room.get("host", ""))
	_title("الغرفة الخاصة", "المضيف: " + host)
	var all_ready := true
	var my_ready := false
	for m in Net.room.get("members", []):
		var rdy: bool = m.get("ready", false) or str(m.name) == host
		if not rdy: all_ready = false
		if str(m.name) == Net.me: my_ready = bool(m.get("ready", false))
		var txt := "%s  ·  %s  ·  %s" % [m.name, G.char_name(str(m.get("char", ""))), ("المضيف" if str(m.name) == host else ("جاهز ✓" if rdy else "مو جاهز"))]
		panel.add_child(UIKit.label(txt, 20, Color(0.6, 0.95, 0.65) if rdy else Color(0.9, 0.86, 0.8), HORIZONTAL_ALIGNMENT_RIGHT))
	panel.add_child(UIKit.label("شخصيتك:", 18))
	_char_row()
	if host == Net.me:
		var b := _btn("ابدأ اللعبة", func(): Net.start(), true)
		b.disabled = not all_ready
		if not all_ready: panel.add_child(UIKit.label("ننتظر الكل يجهز…", 16, Color(0.7, 0.68, 0.62)))
	else:
		_btn("مو جاهز" if my_ready else "جاهز", func(): Net.set_ready(not my_ready), not my_ready)
	_friends_block(true)
	_btn("اطلع من الغرفة", func():
		Net.leave_room()
		open("online"))

func _page_settings() -> void:
	_title("الإعدادات")
	var name_e := LineEdit.new()
	name_e.text = G.username
	name_e.max_length = 20
	name_e.custom_minimum_size = Vector2(480, 52)
	panel.add_child(UIKit.label("اسمك", 18))
	panel.add_child(name_e)
	name_e.text_changed.connect(func(t): G.username = t.strip_edges(); G.save_settings())
	name_e.text_submitted.connect(func(_t): DisplayServer.virtual_keyboard_hide())
	panel.add_child(UIKit.button("تم", func():
		name_e.release_focus()
		DisplayServer.virtual_keyboard_hide(), 18, 120, 46))
	var row := func(label: String, ctrl: Control) -> void:
		panel.add_child(UIKit.label(label, 18, Color(0.85, 0.82, 0.76), HORIZONTAL_ALIGNMENT_RIGHT))
		panel.add_child(ctrl)
	row.call("حساسية النظر", UIKit.slider(0.3, 2.5, G.look_sens, 0.05, func(v): G.look_sens = v; G.save_settings()))
	panel.add_child(UIKit.toggle("اعكس النظر العمودي", G.invert_y, func(on): G.invert_y = on; G.save_settings()))
	row.call("الإضاءة (لو الظلام قوي)", UIKit.slider(0.6, 1.6, G.brightness, 0.05, func(v): G.brightness = v; G.save_settings()))
	row.call("الصوت العام", UIKit.slider(0.0, 1.0, G.vol_master, 0.05, func(v): G.vol_master = v; G.save_settings()))
	row.call("المؤثرات", UIKit.slider(0.0, 1.0, G.vol_sfx, 0.05, func(v): G.vol_sfx = v; G.save_settings()))
	row.call("الأجواء", UIKit.slider(0.0, 1.0, G.vol_ambience, 0.05, func(v): G.vol_ambience = v; G.save_settings()))
	row.call("أصوات اللاعبين", UIKit.slider(0.0, 1.5, G.vol_voice, 0.05, func(v): G.vol_voice = v; G.save_settings()))
	panel.add_child(UIKit.toggle("المحادثة الصوتية", G.voice_enabled, func(on): G.voice_enabled = on; G.save_settings()))
	panel.add_child(UIKit.toggle("المايك مفتوح دائماً (بدل اضغط وتكلّم)", G.open_mic, func(on): G.open_mic = on; G.save_settings()))
	panel.add_child(UIKit.toggle("يقلّد صوتي (المخلوق يستخدم صوتي)", G.mimic_consent, func(on): G.mimic_consent = on; G.save_settings()))
	panel.add_child(UIKit.label("لو شغّلتها: المخلوق يقدر يعيد مقاطع قصيرة من صوتك لأصدقائك خلال الجولة فقط. ما ينحفظ شي ولا يطلع من اللعبة.", 15, Color(0.65, 0.62, 0.58)))
	var q := OptionButton.new()
	for t in ["خفيفة (أجهزة أقدم)", "عالية", "فائقة"]: q.add_item(t)
	q.selected = G.quality
	q.custom_minimum_size = Vector2(480, 52)
	q.item_selected.connect(func(i): G.quality = i; G.save_settings())
	row.call("جودة الرسوميات", q)
	panel.add_child(UIKit.toggle("الاهتزاز", G.haptics, func(on): G.haptics = on; G.save_settings()))
	panel.add_child(UIKit.toggle("الترجمة النصية", G.subtitles, func(on): G.subtitles = on; G.save_settings()))
	var srv := LineEdit.new()
	srv.text = G.server_url
	srv.custom_minimum_size = Vector2(480, 52)
	srv.text_changed.connect(func(t): G.server_url = t.strip_edges(); G.save_settings())
	srv.text_submitted.connect(func(_t): DisplayServer.virtual_keyboard_hide())
	row.call("عنوان السيرفر", srv)
	panel.add_child(UIKit.label("نسخة احتياطية", 22, G.ACCENT))
	_btn("انسخ نسخة احتياطية (للحافظة)", func():
		G.export_backup()
		_note("انسخت — الصقها في الملاحظات أو الملفات"))
	_btn("استرجع من الحافظة", func():
		if G.import_backup(DisplayServer.clipboard_get()):
			_note("تم الاسترجاع")
			open("settings")
		else: _note("ما لقيت نسخة صحيحة في الحافظة"))
	_btn("رجوع", func(): open("main"), true)

func _page_help() -> void:
	_title("طريقة اللعب")
	var txt := """• يسار الشاشة: اسحب للمشي. يمين الشاشة: اسحب للنظر.
• «تفاعل» يتغيّر حسب اللي قدامك: افتح، خذ، اركب، ركّب… بعض الأشياء تحتاج تضغط مطوّل.
• المصباح يساعدك، والضوء يطرد المخلوق لو سلّطته عليه… بس البطارية تخلص.
• الركض صوته عالي. الانحناء أهدى. المخلوق يسمع ويشوف.
• تقدر تختبي في الدواليب والخزائن وتحت الأسرّة.
• إذا انصبت بشدة، صديقك يقدر يسعفك. إذا مسكك المخلوق، الضوء عليه أو صديق قريب يفكّك.
• الهدف: صلّحوا السيارة، افتحوا الحاجز، واهربوا. فيه أكثر من نهاية."""
	var l := UIKit.label(txt, 19, Color(0.88, 0.85, 0.8), HORIZONTAL_ALIGNMENT_RIGHT)
	l.custom_minimum_size = Vector2(500, 0)
	panel.add_child(l)
	_btn("رجوع", func(): open("main"), true)
