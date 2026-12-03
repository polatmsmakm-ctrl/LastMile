class_name HUD
extends Control
## Touch controls and on-screen information. Every finger is tracked on its own (move with one,
## look with another, press buttons with a third), so nothing here relies on emulated mouse clicks.

signal pressed(id: String)
signal released(id: String)
signal slot_tapped(i: int)

var move := Vector2.ZERO
var look := Vector2.ZERO        # accumulated drag, read and cleared by the game
var held := {}                  # button id -> true while a finger holds it
var buttons := {}               # id -> {c: Vector2, r: float, text: String, show: bool, on: bool, prog: float, col: Color}
var slots: Array = ["", "", "", ""]
var sel := 0
var fingers := {}               # index -> {kind, id, origin, pos}
var mode := "foot"              # foot / car / hide / down / grab / off
var prompt := ""
var prompt_hold := false
var hold_prog := 0.0
var objective := ""
var subtitle := ""
var _sub_t := 0.0
var toast := ""
var _toast_t := 0.0
var hurt := 0.0                 # 0..1 red vignette
var dark := 0.0                 # 0..1 black fade
var battery := -1.0
var stamina := 1.0
var bleed := -1.0
var grab := -1.0
var talking: Array = []
var mic_on := false
var radio_on := false
var speed_kmh := -1
var station := ""
var fear := 0.0
var _stick_c := Vector2.ZERO
var _safe := Rect2()
var _font: Font
var obj_label: Label
var sub_label: Label
var prompt_label: Label
var toast_label: Label
var center_label: Label

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = UIKit.font()
	obj_label = _mk_label(20, Color(0.92, 0.88, 0.8, 0.95), HORIZONTAL_ALIGNMENT_RIGHT)
	sub_label = _mk_label(24, Color(1, 0.97, 0.9), HORIZONTAL_ALIGNMENT_CENTER)
	prompt_label = _mk_label(22, Color(1, 0.95, 0.85), HORIZONTAL_ALIGNMENT_CENTER)
	toast_label = _mk_label(22, G.ACCENT.lightened(0.25), HORIZONTAL_ALIGNMENT_CENTER)
	center_label = _mk_label(34, Color(0.95, 0.9, 0.82), HORIZONTAL_ALIGNMENT_CENTER)
	for l in [sub_label, prompt_label, toast_label]:
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
		l.add_theme_constant_override("shadow_offset_x", 0)
		l.add_theme_constant_override("shadow_offset_y", 2)
		l.add_theme_constant_override("shadow_outline_size", 6)
	_define()

func _mk_label(sz: int, col: Color, align: int) -> Label:
	var l := UIKit.label("", sz, col, align)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l

func _define() -> void:
	var b := func(id: String, text: String, r: float, col := Color(1, 1, 1)) -> void:
		buttons[id] = {"c": Vector2.ZERO, "r": r, "text": text, "show": false, "on": false, "prog": 0.0, "col": col}
	b.call("act", "تفاعل", 58.0, G.ACCENT)
	b.call("sprint", "ركض", 40.0)
	b.call("crouch", "انحناء", 38.0)
	b.call("jump", "قفز", 34.0)
	b.call("flash", "مصباح", 38.0)
	b.call("use", "استخدم", 36.0)
	b.call("drop", "ارمِ", 30.0)
	b.call("talk", "تكلّم", 36.0)
	b.call("walkie", "لاسلكي", 36.0)
	b.call("journal", "المهام", 30.0)
	b.call("pause", "II", 26.0)
	b.call("gas", "بنزين", 56.0, Color(0.5, 0.9, 0.5))
	b.call("brake", "فرامل", 50.0, Color(0.95, 0.5, 0.4))
	b.call("horn", "هرن", 32.0)
	b.call("lights", "أنوار", 32.0)
	b.call("radio", "راديو", 32.0)
	b.call("exit", "انزل", 36.0)
	b.call("ignite", "شغّل", 44.0, G.ACCENT)
	b.call("unhide", "اطلع", 46.0)
	b.call("struggle", "قاوم!", 70.0, G.DANGER)
	buttons.ignite.show_force = false

func _layout() -> void:
	_safe = UIKit.safe_rect(get_viewport())
	var s := _safe
	var R := s.end
	var L := s.position
	var set_c := func(id: String, c: Vector2) -> void: buttons[id].c = c
	set_c.call("act", Vector2(R.x - 105, R.y - 190))
	set_c.call("sprint", Vector2(R.x - 230, R.y - 95))
	set_c.call("crouch", Vector2(R.x - 70, R.y - 68))
	set_c.call("jump", Vector2(R.x - 165, R.y - 300))
	set_c.call("flash", Vector2(R.x - 55, R.y - 320))
	set_c.call("use", Vector2(R.x - 245, R.y - 220))
	set_c.call("drop", Vector2(R.x - 330, R.y - 70))
	set_c.call("talk", Vector2(L.x + 60, L.y + 190))
	set_c.call("walkie", Vector2(L.x + 60, L.y + 280))
	set_c.call("journal", Vector2(R.x - 120, L.y + 40))
	set_c.call("pause", Vector2(R.x - 40, L.y + 40))
	set_c.call("gas", Vector2(R.x - 90, R.y - 110))
	set_c.call("brake", Vector2(R.x - 220, R.y - 80))
	set_c.call("horn", Vector2(R.x - 250, R.y - 210))
	set_c.call("lights", Vector2(R.x - 170, R.y - 260))
	set_c.call("radio", Vector2(R.x - 80, R.y - 280))
	set_c.call("exit", Vector2(R.x - 330, R.y - 200))
	set_c.call("ignite", Vector2(R.x - 110, R.y - 120))
	set_c.call("unhide", Vector2(R.x - 110, R.y - 150))
	set_c.call("struggle", Vector2(R.x - 160, R.y - 170))
	var vis := {}
	match mode:
		"foot": vis = {"act": true, "sprint": true, "crouch": true, "jump": true, "flash": true, "use": true, "drop": true, "journal": true, "pause": true}
		"car": vis = {"act": true, "journal": true, "pause": true, "horn": true, "lights": true, "radio": true, "exit": true, "flash": false}
		"drive": vis = {"gas": true, "brake": true, "horn": true, "lights": true, "radio": true, "exit": true, "journal": true, "pause": true, "act": true}
		"hide": vis = {"unhide": true, "journal": true, "pause": true}
		"down": vis = {"journal": true, "pause": true, "use": true}
		"grab": vis = {"struggle": true, "pause": true}
		_: vis = {"pause": true}
	if mode == "car" or mode == "drive":
		buttons.act.c = Vector2(R.x - 330, R.y - 330)
		buttons.ignite.c = Vector2(R.x - 90, R.y - 110)
	for id in buttons:
		var keep: bool = vis.get(id, false)
		if id == "talk": keep = Net.online and G.voice_enabled and mode != "off"
		if id == "walkie": keep = radio_on and mode != "off"
		if id == "act": keep = keep and prompt != ""
		if id == "ignite": keep = mode == "drive" and buttons.ignite.show_force
		if id == "use": keep = keep and slots[sel] != "" and Items.use_label(slots[sel]) != ""
		if id == "drop": keep = keep and slots[sel] != ""
		if id in ["gas", "brake"] and buttons.ignite.show_force: keep = false
		buttons[id].show = keep
	buttons.flash.text = "مصباح" if battery >= 0.0 else ""
	if battery < 0.0: buttons.flash.show = false
	buttons.talk.on = mic_on

func _process(dt: float) -> void:
	_layout()
	_sub_t = maxf(0.0, _sub_t - dt)
	_toast_t = maxf(0.0, _toast_t - dt)
	if _sub_t <= 0.0: subtitle = ""
	if _toast_t <= 0.0: toast = ""
	var s := _safe
	obj_label.text = objective
	obj_label.position = Vector2(s.end.x - 560, s.position.y + 70)
	obj_label.size = Vector2(540, 80)
	sub_label.text = subtitle
	sub_label.position = Vector2(s.get_center().x - 420, s.end.y - 210)
	sub_label.size = Vector2(840, 90)
	prompt_label.text = prompt
	prompt_label.position = Vector2(s.get_center().x - 300, s.get_center().y + 60)
	prompt_label.size = Vector2(600, 50)
	toast_label.text = toast
	toast_label.position = Vector2(s.get_center().x - 400, s.position.y + 120)
	toast_label.size = Vector2(800, 60)
	center_label.position = Vector2(s.get_center().x - 450, s.get_center().y - 120)
	center_label.size = Vector2(900, 200)
	queue_redraw()

func say(text: String, secs := 4.0) -> void:
	if not G.subtitles and not text.begins_with("«"): return
	subtitle = text
	_sub_t = secs

func note(text: String, secs := 2.8) -> void:
	toast = text
	_toast_t = secs

func big(text: String) -> void:
	center_label.text = text

func set_ignite(on: bool) -> void:
	buttons.ignite.show_force = on

# ---------------------------------------------------------------- touch
func _input(ev: InputEvent) -> void:
	if not visible or mode == "off": return
	if ev is InputEventScreenTouch:
		var t := ev as InputEventScreenTouch
		var p := _to_ui(t.position)
		if t.pressed: _down(t.index, p)
		else: _up(t.index)
	elif ev is InputEventScreenDrag:
		var d := ev as InputEventScreenDrag
		var p2 := _to_ui(d.position)
		var f: Dictionary = fingers.get(d.index, {})
		if f.is_empty(): return
		if f.kind == "stick":
			var v: Vector2 = (p2 - f.origin) / 70.0
			if v.length() > 1.0: v = v.normalized()
			move = v
			f.pos = p2
		elif f.kind == "look":
			look += _from_ui_delta(d.relative)
		f.pos = p2

func _to_ui(p: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * p

func _from_ui_delta(d: Vector2) -> Vector2:
	var k := get_global_transform_with_canvas().affine_inverse().get_scale()
	return d * k

func _hit_button(p: Vector2) -> String:
	for id in buttons:
		var b: Dictionary = buttons[id]
		if b.show and p.distance_to(b.c) <= float(b.r) + 10.0: return id
	return ""

func _slot_rect(i: int) -> Rect2:
	var w := 92.0
	var gap := 10.0
	var total := w * 4 + gap * 3
	var x0 := _safe.get_center().x - total * 0.5
	return Rect2(x0 + i * (w + gap), _safe.end.y - 72, w, 62)

func _down(idx: int, p: Vector2) -> void:
	var id := _hit_button(p)
	if id != "":
		fingers[idx] = {"kind": "btn", "id": id, "origin": p, "pos": p}
		held[id] = true
		G.vibrate(8, 0.25)
		pressed.emit(id)
		return
	if mode == "foot" or mode == "down":
		for i in 4:
			if slots[i] != "" and _slot_rect(i).has_point(p):
				slot_tapped.emit(i)
				fingers[idx] = {"kind": "none", "id": "", "origin": p, "pos": p}
				return
	var steer_mode := mode == "drive"
	if p.x < _safe.position.x + _safe.size.x * 0.42 and (mode in ["foot", "down", "drive"]):
		fingers[idx] = {"kind": "stick", "id": "", "origin": p, "pos": p}
		_stick_c = p
		move = Vector2.ZERO
		return
	fingers[idx] = {"kind": "look", "id": "", "origin": p, "pos": p}

func _up(idx: int) -> void:
	var f: Dictionary = fingers.get(idx, {})
	fingers.erase(idx)
	if f.is_empty(): return
	if f.kind == "btn":
		held.erase(f.id)
		released.emit(f.id)
	elif f.kind == "stick":
		move = Vector2.ZERO

func release_all() -> void:
	for idx in fingers.keys(): _up(idx)
	fingers.clear()
	move = Vector2.ZERO

# ---------------------------------------------------------------- drawing
func _draw() -> void:
	var vp := get_viewport_rect().size
	if hurt > 0.01: _vignette(Color(0.45, 0.0, 0.0, 0.55 * hurt))
	if fear > 0.01: _vignette(Color(0.0, 0.0, 0.0, 0.5 * fear))
	if mode == "off":
		if dark > 0.001: draw_rect(Rect2(Vector2.ZERO, vp), Color(0, 0, 0, dark))
		return
	# the move stick
	for f in fingers.values():
		if f.kind == "stick":
			draw_circle(f.origin, 70.0, Color(1, 1, 1, 0.06))
			draw_arc(f.origin, 70.0, 0, TAU, 48, Color(1, 1, 1, 0.18), 2.0, true)
			var knob: Vector2 = f.origin + move * 70.0
			draw_circle(knob, 30.0, Color(1, 1, 1, 0.22))
	if (mode == "foot" or mode == "drive" or mode == "down") and not _stick_active():
		var hint := Vector2(_safe.position.x + 150, _safe.end.y - 150)
		draw_arc(hint, 60.0, 0, TAU, 40, Color(1, 1, 1, 0.08), 2.0, true)
	# buttons
	for id in buttons:
		var b: Dictionary = buttons[id]
		if not b.show: continue
		var c: Vector2 = b.c
		var r: float = b.r
		var down: bool = held.has(id)
		var col: Color = b.col
		var on: bool = b.on or (id == "flash" and battery >= 0.0 and _flash_on) or (id == "crouch" and _crouch_on) or (id == "sprint" and down)
		draw_circle(c, r, Color(0.04, 0.04, 0.05, 0.55 if not down else 0.75))
		draw_arc(c, r, 0, TAU, 48, Color(col.r, col.g, col.b, 0.85 if on or down else 0.35), 2.5 if on else 1.5, true)
		if id == "act" and hold_prog > 0.0:
			draw_arc(c, r + 6, -PI * 0.5, -PI * 0.5 + TAU * hold_prog, 48, G.ACCENT, 5.0, true)
		if id == "flash" and battery >= 0.0:
			var bc := Color(0.4, 0.9, 0.5) if battery > 0.3 else (Color(0.95, 0.75, 0.3) if battery > 0.12 else G.DANGER)
			draw_arc(c, r + 5, -PI * 0.5, -PI * 0.5 + TAU * battery, 40, bc, 3.0, true)
		if id == "struggle":
			draw_arc(c, r + 8, -PI * 0.5, -PI * 0.5 + TAU * clampf(grab / Match.GRAB_TIME, 0.0, 1.0), 48, G.DANGER, 6.0, true)
		var txt: String = b.text
		var fs := 18 if r < 40.0 else 21
		if _font: _centered(txt, c, fs, Color(1, 0.96, 0.9, 0.95))
	# inventory
	if mode == "foot" or mode == "down" or mode == "hide":
		for i in 4:
			var rr := _slot_rect(i)
			var has_item: bool = slots[i] != ""
			var sb := UIKit.panel_box(Color(0.03, 0.03, 0.04, 0.55 if has_item else 0.25), (G.ACCENT if i == sel and has_item else Color(1, 1, 1, 0.12)), 12)
			draw_style_box(sb, rr)
			if has_item and _font:
				_centered(Items.label(slots[i]), rr.get_center(), 15, Color(0.95, 0.92, 0.85))
	# stamina (only when used)
	if stamina < 0.99 and mode == "foot":
		var w := 180.0
		var x := _safe.get_center().x - w * 0.5
		var y := _safe.end.y - 86
		draw_rect(Rect2(x, y, w, 4), Color(1, 1, 1, 0.12))
		draw_rect(Rect2(x, y, w * stamina, 4), Color(0.9, 0.88, 0.8, 0.5))
	# car: speed and station
	if speed_kmh >= 0 and _font:
		_centered("%d كم/س" % speed_kmh, Vector2(_safe.get_center().x, _safe.end.y - 40), 22, Color(0.95, 0.7, 0.35))
		if station != "": _centered(station, Vector2(_safe.get_center().x, _safe.end.y - 70), 16, Color(0.85, 0.8, 0.7, 0.8))
	# downed: the time left
	if bleed >= 0.0 and _font:
		_centered("أنت مصاب بشدة — انتظر أحد يسعفك  %d" % int(bleed), Vector2(_safe.get_center().x, _safe.position.y + 200), 22, Color(1, 0.6, 0.55))
	# who is talking
	var ty := _safe.position.y + 30
	for n in talking:
		if _font: draw_string(_font, Vector2(_safe.position.x + 20, ty + 18), "● " + str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.5, 1.0, 0.6, 0.9))
		ty += 26
	# hold bar in the middle
	if hold_prog > 0.0:
		var w2 := 220.0
		var c2 := Vector2(_safe.get_center().x, _safe.get_center().y + 120)
		draw_rect(Rect2(c2.x - w2 * 0.5, c2.y, w2, 6), Color(1, 1, 1, 0.15))
		draw_rect(Rect2(c2.x - w2 * 0.5, c2.y, w2 * hold_prog, 6), G.ACCENT)
	# crosshair dot
	if mode == "foot":
		draw_circle(get_viewport_rect().size * 0.5, 2.0, Color(1, 1, 1, 0.35 if prompt == "" else 0.8))
	if dark > 0.001: draw_rect(Rect2(Vector2.ZERO, vp), Color(0, 0, 0, dark))

var _flash_on := false
var _crouch_on := false
func set_flags(flash_on: bool, crouch_on: bool) -> void:
	_flash_on = flash_on
	_crouch_on = crouch_on

func _stick_active() -> bool:
	for f in fingers.values():
		if f.kind == "stick": return true
	return false

func _centered(text: String, c: Vector2, size: int, col: Color) -> void:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var asc := _font.get_ascent(size)
	var desc := _font.get_descent(size)
	draw_string(_font, Vector2(c.x - w * 0.5, c.y + (asc - desc) * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

func _vignette(c: Color) -> void:
	var vp := get_viewport_rect().size
	var steps := 10
	for i in steps:
		var f := float(i) / steps
		var inset := f * minf(vp.x, vp.y) * 0.22
		var a := c.a * (1.0 - f) * 0.35
		var col := Color(c.r, c.g, c.b, a)
		var th := minf(vp.x, vp.y) * 0.022
		draw_rect(Rect2(inset, inset, vp.x - inset * 2, th), col)
		draw_rect(Rect2(inset, vp.y - inset - th, vp.x - inset * 2, th), col)
		draw_rect(Rect2(inset, inset, th, vp.y - inset * 2), col)
		draw_rect(Rect2(vp.x - inset - th, inset, th, vp.y - inset * 2), col)
