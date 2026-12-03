class_name UIKit
extends RefCounted
## The interface look: Cairo for Arabic, one dark theme, amber accent, glassy panels.

static var _font: Font
static var _theme: Theme

static func font() -> Font:
	if _font: return _font
	var ar := "res://assets/fonts/cairo-ar.woff2"
	var lat := "res://assets/fonts/cairo-lat.woff2"
	if not ResourceLoader.exists(ar): return null
	var f := load(ar) as FontFile
	if f == null: return null
	if ResourceLoader.exists(lat):
		var fl := load(lat) as FontFile
		if fl: f.fallbacks = [fl]
	_font = f
	return _font

static func theme() -> Theme:
	if _theme: return _theme
	var t := Theme.new()
	var f := font()
	if f: t.default_font = f
	t.default_font_size = 22
	var acc := G.ACCENT
	t.set_stylebox("normal", "Button", panel_box(Color(0.06, 0.06, 0.07, 0.82), Color(1, 1, 1, 0.09), 14))
	t.set_stylebox("hover", "Button", panel_box(Color(0.1, 0.09, 0.08, 0.9), acc * Color(1, 1, 1, 0.6), 14))
	t.set_stylebox("pressed", "Button", panel_box(Color(0.16, 0.12, 0.08, 0.95), acc, 14))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("disabled", "Button", panel_box(Color(0.05, 0.05, 0.05, 0.6), Color(1, 1, 1, 0.04), 14))
	t.set_color("font_color", "Button", Color(0.9, 0.88, 0.84))
	t.set_color("font_hover_color", "Button", Color(1, 0.95, 0.85))
	t.set_color("font_pressed_color", "Button", acc.lightened(0.2))
	t.set_color("font_disabled_color", "Button", Color(0.5, 0.5, 0.5))
	t.set_color("font_color", "Label", Color(0.9, 0.88, 0.84))
	t.set_stylebox("panel", "PanelContainer", panel_box(Color(0.04, 0.04, 0.05, 0.86), Color(1, 1, 1, 0.07), 20))
	t.set_stylebox("normal", "LineEdit", panel_box(Color(0.03, 0.03, 0.035, 0.9), Color(1, 1, 1, 0.12), 12))
	t.set_stylebox("focus", "LineEdit", panel_box(Color(0.03, 0.03, 0.035, 0.95), acc, 12))
	t.set_color("font_color", "LineEdit", Color(0.95, 0.93, 0.9))
	t.set_color("caret_color", "LineEdit", acc)
	t.set_stylebox("slider", "HSlider", panel_box(Color(1, 1, 1, 0.12), Color(0, 0, 0, 0), 4, 3))
	t.set_stylebox("grabber_area", "HSlider", panel_box(acc * Color(1, 1, 1, 0.8), Color(0, 0, 0, 0), 4, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", panel_box(acc, Color(0, 0, 0, 0), 4, 3))
	var grab := _circle(22, acc.lightened(0.15))
	t.set_icon("grabber", "HSlider", grab)
	t.set_icon("grabber_highlight", "HSlider", grab)
	t.set_stylebox("panel", "TabContainer", StyleBoxEmpty.new())
	t.set_stylebox("scroll", "VScrollBar", panel_box(Color(1, 1, 1, 0.03), Color(0, 0, 0, 0), 4))
	t.set_stylebox("grabber", "VScrollBar", panel_box(Color(1, 1, 1, 0.18), Color(0, 0, 0, 0), 4))
	_theme = t
	return t

static func panel_box(bg: Color, border: Color, radius := 16, pad := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1 if border.a > 0.0 else 0)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 8 if bg.a > 0.5 else 0
	s.anti_aliasing = true
	return s

static func _circle(sz: int, c: Color) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var r := sz * 0.5
	for y in sz:
		for x in sz:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a := clampf(r - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
	return ImageTexture.create_from_image(img)

static func label(text: String, size := 22, color := Color(0.9, 0.88, 0.84), align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

static func button(text: String, cb: Callable, size := 24, min_w := 260, min_h := 62) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.add_theme_font_size_override("font_size", size)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func():
		Sfx.click()
		G.vibrate(10, 0.3)
		cb.call())
	return b

static func accent_button(text: String, cb: Callable, size := 26, min_w := 300, min_h := 70) -> Button:
	var b := button(text, cb, size, min_w, min_h)
	b.add_theme_stylebox_override("normal", panel_box(Color(0.3, 0.2, 0.1, 0.9), G.ACCENT, 16))
	b.add_theme_stylebox_override("hover", panel_box(Color(0.38, 0.25, 0.12, 0.95), G.ACCENT.lightened(0.2), 16))
	b.add_theme_stylebox_override("pressed", panel_box(Color(0.45, 0.3, 0.14, 1.0), G.ACCENT.lightened(0.3), 16))
	b.add_theme_color_override("font_color", Color(1, 0.94, 0.84))
	return b

static func slider(minv: float, maxv: float, val: float, step: float, cb: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = val
	s.custom_minimum_size = Vector2(300, 36)
	s.focus_mode = Control.FOCUS_NONE
	s.value_changed.connect(cb)
	return s

static func toggle(text: String, on: bool, cb: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = on
	c.focus_mode = Control.FOCUS_NONE
	c.add_theme_font_size_override("font_size", 22)
	c.toggled.connect(cb)
	return c

## The safe area (notch / Dynamic Island / home bar) in viewport units.
static func safe_rect(vp: Viewport) -> Rect2:
	var full := vp.get_visible_rect()
	var ws := DisplayServer.window_get_size()
	if ws.x <= 0 or not G.is_mobile(): return full.grow(-12)
	var sa := DisplayServer.get_display_safe_area()
	var k := full.size.x / float(ws.x)
	var r := Rect2(Vector2(sa.position) * k, Vector2(sa.size) * k)
	if r.size.x < 10: return full.grow(-12)
	return r.grow(-6)
