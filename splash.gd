extends CanvasLayer

var root: Control
var logo_rect: TextureRect
var laser_line: ColorRect
var lbl_powered: Label
var lbl_brand: Label
var bar_bg: ColorRect
var bar_fill: ColorRect
var bar_spark: ColorRect

var t: float = 0.0
var skipping: bool = false
var fade_out_t: float = 0.0

const HOLD_END: float = 2.65
const FADE_DUR: float = 0.45
const BAR_W: float = 360.0
const LASER_MAX_W: float = 420.0


func _ready() -> void:
	layer = 100

	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)

	# Seamless pure black background matching 1:1 ajm_splash.png
	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.0, 0.0, 0.0, 1.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)

	# Center vertical stack
	var vb: VBoxContainer = VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_CENTER)
	vb.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vb.grow_vertical = Control.GROW_DIRECTION_BOTH
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 12)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vb)

	# User's real 1:1 AJM logo
	logo_rect = TextureRect.new()
	logo_rect.custom_minimum_size = Vector2(620, 620)
	logo_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists("res://assets/ajm_splash.png"):
		logo_rect.texture = load("res://assets/ajm_splash.png") as Texture2D
	vb.add_child(logo_rect)

	# Expanding neon cyan laser divider
	var laser_wrap: Control = Control.new()
	laser_wrap.custom_minimum_size = Vector2(640, 8)
	laser_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(laser_wrap)

	laser_line = ColorRect.new()
	laser_line.color = Color(0.08, 0.96, 1.0, 1.0)
	laser_line.size = Vector2(0, 3)
	laser_line.position = Vector2(320, 2)
	laser_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	laser_wrap.add_child(laser_line)

	# "P O W E R E D   B Y" animated slide-up container
	var pow_wrap: Control = Control.new()
	pow_wrap.custom_minimum_size = Vector2(640, 36)
	pow_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(pow_wrap)

	lbl_powered = Label.new()
	lbl_powered.text = "P O W E R E D   B Y"
	lbl_powered.size = Vector2(640, 36)
	lbl_powered.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_powered.add_theme_font_size_override("font_size", 22)
	lbl_powered.add_theme_color_override("font_color", Color(0.78, 0.88, 1.0))
	lbl_powered.modulate.a = 0.0
	lbl_powered.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pow_wrap.add_child(lbl_powered)

	# "AJM App Labs" stylish neon animated brand container
	var brand_wrap: Control = Control.new()
	brand_wrap.custom_minimum_size = Vector2(640, 80)
	brand_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(brand_wrap)

	lbl_brand = Label.new()
	lbl_brand.text = "AJM App Labs"
	lbl_brand.size = Vector2(640, 80)
	lbl_brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_brand.add_theme_font_size_override("font_size", 56)
	lbl_brand.add_theme_color_override("font_color", Color(0.10, 0.96, 1.0))
	lbl_brand.add_theme_color_override("font_shadow_color", Color(1.0, 0.12, 0.65, 0.95))
	lbl_brand.add_theme_constant_override("shadow_offset_x", 0)
	lbl_brand.add_theme_constant_override("shadow_offset_y", 5)
	lbl_brand.modulate.a = 0.0
	lbl_brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand_wrap.add_child(lbl_brand)

	# Sleek neon loading bar with golden spark tip
	var bar_wrap: CenterContainer = CenterContainer.new()
	bar_wrap.custom_minimum_size = Vector2(640, 26)
	bar_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(bar_wrap)

	bar_bg = ColorRect.new()
	bar_bg.custom_minimum_size = Vector2(BAR_W, 5)
	bar_bg.color = Color(0.12, 0.14, 0.24, 1.0)
	bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_wrap.add_child(bar_bg)

	bar_fill = ColorRect.new()
	bar_fill.position = Vector2.ZERO
	bar_fill.size = Vector2(0, 5)
	bar_fill.color = Color(0.08, 0.94, 1.0, 1.0)
	bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_bg.add_child(bar_fill)

	bar_spark = ColorRect.new()
	bar_spark.position = Vector2(-4, -3)
	bar_spark.size = Vector2(12, 11)
	bar_spark.color = Color(1.0, 0.86, 0.18, 1.0)
	bar_spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_bg.add_child(bar_spark)


func _input(event: InputEvent) -> void:
	if t > 0.5 and not skipping:
		if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
			skipping = true
		elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			skipping = true


func _process(delta: float) -> void:
	t += delta

	# Gentle logo zoom-in + alive breathing pulse
	logo_rect.pivot_offset = logo_rect.size * 0.5
	var logo_in: float = clampf(t / 0.45, 0.0, 1.0)
	var ease_logo: float = 1.0 - pow(1.0 - logo_in, 3.0)
	var breathe: float = sin(t * 3.8) * 0.012
	logo_rect.scale = Vector2.ONE * (lerpf(0.92, 1.0, ease_logo) + breathe)

	# Expanding neon laser line from center
	var l_p: float = clampf((t - 0.12) / 0.55, 0.0, 1.0)
	var l_ease: float = 1.0 - pow(1.0 - l_p, 3.0)
	var lw: float = LASER_MAX_W * l_ease
	laser_line.size.x = lw
	laser_line.position.x = 320.0 - lw * 0.5
	var pulse: float = 0.5 + 0.5 * sin(t * 6.5)
	laser_line.color = Color(0.08, 0.96, 1.0).lerp(Color(1.0, 0.18, 0.70), pulse * 0.45)

	# "POWERED BY" smooth slide-up & fade-in
	var p_in: float = clampf((t - 0.22) / 0.42, 0.0, 1.0)
	var p_ease: float = 1.0 - pow(1.0 - p_in, 3.0)
	lbl_powered.modulate.a = p_ease
	lbl_powered.position.y = lerpf(22.0, 0.0, p_ease)

	# "AJM App Labs" stylish slide-up + scale pop + shimmer glow
	var b_in: float = clampf((t - 0.42) / 0.48, 0.0, 1.0)
	var b_ease: float = 1.0 - pow(1.0 - b_in, 3.0)
	lbl_brand.pivot_offset = lbl_brand.size * 0.5
	lbl_brand.modulate.a = b_ease
	lbl_brand.position.y = lerpf(28.0, 0.0, b_ease)
	lbl_brand.scale = Vector2.ONE * lerpf(0.86, 1.0, b_ease)
	var shimmer: float = 0.5 + 0.5 * sin(t * 5.2)
	lbl_brand.add_theme_color_override("font_color", Color(0.08, 0.95, 1.0).lerp(Color(0.76, 1.0, 1.0), shimmer * 0.55))

	# Progress bar fill + golden spark leading tip
	var prog: float = clampf(t / (HOLD_END - 0.20), 0.0, 1.0)
	var fw: float = BAR_W * prog
	bar_fill.size.x = fw
	bar_spark.position.x = fw - 6.0
	bar_spark.visible = prog < 0.99

	# Smooth fade-out straight into game menu
	if t >= HOLD_END or skipping:
		fade_out_t += delta
		root.modulate.a = clampf(1.0 - (fade_out_t / FADE_DUR), 0.0, 1.0)
		if fade_out_t >= FADE_DUR:
			queue_free()
