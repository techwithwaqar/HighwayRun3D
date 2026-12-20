extends CanvasLayer

var root: Control
var logo_holder: Control
var lbl_powered: Label
var lbl_brand: Label
var bar_fill: ColorRect
var bar_bg: ColorRect
var t: float = 0.0
var skipping: bool = false
var fade_out_t: float = 0.0

const HOLD_END: float = 2.0
const FADE_DUR: float = 0.50


class LogoEmblem extends Control:
	var pulse: float = 0.0

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var cyan: Color = Color(0.05, 0.94, 1.0)
		var magenta: Color = Color(1.0, 0.14, 0.62)
		var gold: Color = Color(1.0, 0.84, 0.22)
		var dark_core: Color = Color(0.03, 0.05, 0.14)

		# Soft glowing aura rings
		draw_circle(c, 118.0 + pulse * 6.0, Color(0.05, 0.94, 1.0, 0.08))
		draw_circle(c, 96.0 + pulse * 4.0, Color(1.0, 0.14, 0.62, 0.10))

		# Outer sharp hexagon
		var outer: PackedVector2Array = PackedVector2Array()
		var inner: PackedVector2Array = PackedVector2Array()
		for i in range(7):
			var ang: float = deg_to_rad(float(i % 6) * 60.0 - 90.0)
			outer.append(c + Vector2(cos(ang), sin(ang)) * 96.0)
			inner.append(c + Vector2(cos(ang), sin(ang)) * 78.0)

		var fill_pts: PackedVector2Array = PackedVector2Array()
		for i in range(6):
			fill_pts.append(outer[i])
		draw_colored_polygon(fill_pts, dark_core)
		draw_polyline(outer, cyan, 6.0, true)
		draw_polyline(inner, magenta, 3.0, true)

		# Side speed wings
		var lw: PackedVector2Array = PackedVector2Array([
			c + Vector2(-98, -14), c + Vector2(-148, -28), c + Vector2(-132, -2), c + Vector2(-102, 4)
		])
		var rw: PackedVector2Array = PackedVector2Array([
			c + Vector2(98, -14), c + Vector2(148, -28), c + Vector2(132, -2), c + Vector2(102, 4)
		])
		draw_colored_polygon(lw, cyan)
		draw_colored_polygon(rw, cyan)

		# Stylized lightning bolt / apex A emblem inside hex
		var apex: PackedVector2Array = PackedVector2Array([
			c + Vector2(0, -54),
			c + Vector2(44, 34),
			c + Vector2(22, 34),
			c + Vector2(0, -14),
			c + Vector2(-22, 34),
			c + Vector2(-44, 34),
		])
		draw_colored_polygon(apex, Color.WHITE)
		# Golden core bar across apex
		draw_line(c + Vector2(-24, 10), c + Vector2(24, 10), gold, 7.0, true)
		# Glowing bottom chevron
		var chev: PackedVector2Array = PackedVector2Array([
			c + Vector2(-26, 46), c + Vector2(0, 62), c + Vector2(26, 46)
		])
		draw_polyline(chev, gold, 5.0, true)


func _ready() -> void:
	layer = 100

	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)

	# Deep midnight studio background
	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.02, 0.03, 0.09, 1.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)

	# Center vertical stack
	var vb: VBoxContainer = VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_CENTER)
	vb.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vb.grow_vertical = Control.GROW_DIRECTION_BOTH
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 18)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vb)

	# Vector logo container
	logo_holder = LogoEmblem.new()
	logo_holder.custom_minimum_size = Vector2(320, 240)
	logo_holder.pivot_offset = Vector2(160, 120)
	logo_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(logo_holder)

	lbl_powered = Label.new()
	lbl_powered.text = "POWERED BY"
	lbl_powered.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_powered.add_theme_font_size_override("font_size", 22)
	lbl_powered.add_theme_color_override("font_color", Color(0.68, 0.78, 0.96))
	vb.add_child(lbl_powered)

	lbl_brand = Label.new()
	lbl_brand.text = "AJM app Labs"
	lbl_brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_brand.add_theme_font_size_override("font_size", 52)
	lbl_brand.add_theme_color_override("font_color", Color(0.08, 0.95, 1.0))
	lbl_brand.add_theme_color_override("font_shadow_color", Color(1.0, 0.14, 0.62, 0.9))
	lbl_brand.add_theme_constant_override("shadow_offset_y", 4)
	vb.add_child(lbl_brand)

	# Neon charging bar
	var bar_wrap: CenterContainer = CenterContainer.new()
	bar_wrap.custom_minimum_size = Vector2(360, 24)
	vb.add_child(bar_wrap)

	bar_bg = ColorRect.new()
	bar_bg.custom_minimum_size = Vector2(280, 6)
	bar_bg.color = Color(0.12, 0.16, 0.30, 1.0)
	bar_wrap.add_child(bar_bg)

	bar_fill = ColorRect.new()
	bar_fill.position = Vector2.ZERO
	bar_fill.size = Vector2(0, 6)
	bar_fill.color = Color(0.08, 0.95, 1.0, 1.0)
	bar_bg.add_child(bar_fill)


func _input(event: InputEvent) -> void:
	if t > 0.35 and not skipping:
		if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
			skipping = true
		elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			skipping = true


func _process(delta: float) -> void:
	t += delta

	# Smooth entrance scale & pulse
	var intro_p: float = clampf(t / 0.45, 0.0, 1.0)
	var ease_out: float = 1.0 - pow(1.0 - intro_p, 3.0)
	logo_holder.scale = Vector2.ONE * lerpf(0.72, 1.0, ease_out)
	logo_holder.modulate.a = intro_p
	lbl_powered.modulate.a = clampf((t - 0.18) / 0.35, 0.0, 1.0)
	lbl_brand.modulate.a = clampf((t - 0.25) / 0.38, 0.0, 1.0)

	(logo_holder as LogoEmblem).pulse = sin(t * 6.0) * 0.5 + 0.5
	logo_holder.queue_redraw()

	var prog: float = clampf(t / (HOLD_END - 0.2), 0.0, 1.0)
	bar_fill.size.x = 280.0 * prog

	if t >= HOLD_END or skipping:
		fade_out_t += delta
		var a: float = clampf(1.0 - (fade_out_t / FADE_DUR), 0.0, 1.0)
		root.modulate.a = a
		if fade_out_t >= FADE_DUR:
			queue_free()
