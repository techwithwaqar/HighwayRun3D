extends Node3D

const LANE_X: Array[float] = [-3.4, 0.0, 3.4]
const CHUNK_LEN: float = 24.0
const NUM_CHUNKS: int = 11
const BASE_SPEED: float = 34.0
const MAX_SPEED: float = 76.0
const SAVE_PATH: String = "user://highscore.save"

enum GameState { MENU, PLAYING, GAME_OVER }

var state: GameState = GameState.MENU
var cam: Camera3D
var cam_base_pos: Vector3 = Vector3(0.0, 5.2, 10.5)

var rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Gameplay state (kept synced for SFX autoload)
var target_lane: int = 1
var speed: float = BASE_SPEED
var distance_score: float = 0.0
var bonus_score: int = 0
var coins_collected: int = 0
var high_score: int = 0
var shake_amount: float = 0.0
var spawn_timer: float = 0.0
var coin_timer: float = 0.0
var popup_timer: float = 0.0
var elapsed_time: float = 0.0

# Input tracking
var touch_active: bool = false
var touch_start: Vector2 = Vector2.ZERO
var swipe_used: bool = false

# 3D containers & objects
var road_chunks: Array[Node3D] = []
var traffic_list: Array[Dictionary] = []
var coin_list: Array[Dictionary] = []
var debris_list: Array[Dictionary] = []
var player_car: Node3D
var player_wheels: Array[Node3D] = []
var exhaust_flames: Array[Node3D] = []

# Shared materials
var mat_asphalt: StandardMaterial3D
var mat_grass: StandardMaterial3D
var mat_line_white: StandardMaterial3D
var mat_line_amber: StandardMaterial3D
var mat_neon_cyan: StandardMaterial3D
var mat_neon_magenta: StandardMaterial3D
var mat_guardrail: StandardMaterial3D
var mat_pole: StandardMaterial3D
var mat_lamp: StandardMaterial3D
var mat_glass: StandardMaterial3D
var mat_tire: StandardMaterial3D
var mat_rim: StandardMaterial3D
var mat_headlight: StandardMaterial3D
var mat_taillight: StandardMaterial3D
var mat_coin: StandardMaterial3D
var mat_orange: StandardMaterial3D
var mat_white_stripe: StandardMaterial3D
var mat_trunk: StandardMaterial3D
var mat_foliage: StandardMaterial3D
var mat_bush: StandardMaterial3D
var mat_flame: StandardMaterial3D
var mat_bldg_fallback: StandardMaterial3D
var car_colors: Array[Color] = [
	Color(0.08, 0.48, 0.98),
	Color(0.95, 0.72, 0.08),
	Color(0.08, 0.85, 0.65),
	Color(0.70, 0.76, 0.84),
	Color(0.62, 0.22, 0.96),
	Color(0.98, 0.36, 0.08),
]

# UI references
var ui_menu: Control
var ui_hud: Control
var ui_gameover: Control
var lbl_menu_best: Label
var lbl_score: Label
var lbl_coins: Label
var lbl_speed: Label
var lbl_popup: Label
var lbl_go_score: Label
var lbl_go_best: Label
var lbl_go_coins: Label
var lbl_go_badge: Label


func _ready() -> void:
	rng.randomize()
	high_score = _load_high_score()
	cam = get_node_or_null("Camera3D") as Camera3D
	if cam:
		cam_base_pos = cam.position

	_create_materials()
	_build_road()
	_build_player_car()
	_build_ui()
	_show_menu()


func _process(delta: float) -> void:
	elapsed_time += delta
	_update_popup(delta)
	_update_debris(delta)
	_update_exhaust_flames()

	if state == GameState.MENU:
		var cruise: float = 22.0
		_scroll_road(cruise, delta)
		_spin_wheels(cruise, delta)
		player_car.position.x = lerpf(player_car.position.x, sin(elapsed_time * 0.9) * 1.1, delta * 3.0)
		player_car.rotation.z = -cos(elapsed_time * 0.9) * 0.04
		if cam:
			cam.position = cam_base_pos + Vector3(sin(elapsed_time * 0.5) * 0.3, 0.0, 0.0)
			cam.fov = 68.0
		return

	if state == GameState.GAME_OVER:
		speed = maxf(0.0, speed - 35.0 * delta)
		_scroll_road(speed, delta)
		_update_camera_shake(delta)
		return

	# PLAYING state
	speed = minf(MAX_SPEED, speed + delta * 1.25)
	distance_score += speed * delta * 0.42

	_scroll_road(speed, delta)
	_spin_wheels(speed, delta)

	# Smooth lane movement + body banking tilt
	var tx: float = LANE_X[target_lane]
	var dx: float = tx - player_car.position.x
	player_car.position.x = lerpf(player_car.position.x, tx, minf(1.0, delta * 14.0))
	player_car.rotation.z = lerpf(player_car.rotation.z, clampf(-dx * 0.09, -0.22, 0.22), minf(1.0, delta * 12.0))
	player_car.rotation.y = lerpf(player_car.rotation.y, clampf(-dx * 0.04, -0.10, 0.10), minf(1.0, delta * 10.0))

	if cam:
		var target_fov: float = 68.0 + ((speed - BASE_SPEED) / (MAX_SPEED - BASE_SPEED)) * 12.0
		cam.fov = lerpf(cam.fov, target_fov, delta * 4.0)
		_update_camera_shake(delta)

	spawn_timer -= delta
	if spawn_timer <= 0.0:
		_spawn_traffic_wave()
		var ratio: float = (speed - BASE_SPEED) / (MAX_SPEED - BASE_SPEED)
		spawn_timer = lerpf(1.38, 0.62, ratio) + rng.randf_range(-0.08, 0.14)

	coin_timer -= delta
	if coin_timer <= 0.0:
		_spawn_coin_line()
		coin_timer = rng.randf_range(1.6, 2.7)

	_update_traffic(delta)
	_update_coins(delta)
	_update_hud()


func _input(event: InputEvent) -> void:
	if state != GameState.PLAYING:
		return

	if event is InputEventScreenTouch:
		var te: InputEventScreenTouch = event as InputEventScreenTouch
		if te.pressed:
			touch_active = true
			swipe_used = false
			touch_start = te.position
		else:
			if touch_active and not swipe_used:
				var dist: float = te.position.distance_to(touch_start)
				if dist < 35.0:
					var vw: float = get_viewport().get_visible_rect().size.x
					if te.position.x < vw * 0.5:
						_change_lane(-1)
					else:
						_change_lane(1)
			touch_active = false
	elif event is InputEventScreenDrag and touch_active and not swipe_used:
		var de: InputEventScreenDrag = event as InputEventScreenDrag
		var dx: float = de.position.x - touch_start.x
		if absf(dx) >= 42.0:
			_change_lane(-1 if dx < 0.0 else 1)
			swipe_used = true
	elif event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_LEFT or ke.keycode == KEY_A:
				_change_lane(-1)
			elif ke.keycode == KEY_RIGHT or ke.keycode == KEY_D:
				_change_lane(1)


func _change_lane(dir: int) -> void:
	target_lane = clampi(target_lane + dir, 0, 2)


func _start_game() -> void:
	_clear_dynamic_entities()
	target_lane = 1
	speed = BASE_SPEED
	distance_score = 0.0
	bonus_score = 0
	coins_collected = 0
	shake_amount = 0.0
	spawn_timer = 0.7
	coin_timer = 1.2
	popup_timer = 0.0
	lbl_popup.text = ""

	player_car.visible = true
	player_car.position = Vector3(LANE_X[1], 0.0, 0.0)
	player_car.rotation = Vector3.ZERO

	state = GameState.PLAYING
	ui_menu.visible = false
	ui_gameover.visible = false
	ui_hud.visible = true
	_update_hud()


func _show_menu() -> void:
	state = GameState.MENU
	_clear_dynamic_entities()
	player_car.visible = true
	player_car.position = Vector3(0.0, 0.0, 0.0)
	lbl_menu_best.text = "BEST SCORE: %d" % high_score
	ui_menu.visible = true
	ui_hud.visible = false
	ui_gameover.visible = false


func _trigger_crash() -> void:
	if state != GameState.PLAYING:
		return
	state = GameState.GAME_OVER
	shake_amount = 0.95
	_spawn_explosion(player_car.position + Vector3(0.0, 1.0, 0.0))

	var final_score: int = _get_total_score()
	var is_new_best: bool = false
	if final_score > high_score:
		high_score = final_score
		_save_high_score(high_score)
		is_new_best = true

	lbl_go_score.text = "%d" % final_score
	lbl_go_best.text = "BEST: %d" % high_score
	lbl_go_coins.text = "COINS: %d" % coins_collected
	lbl_go_badge.visible = is_new_best

	ui_hud.visible = false
	ui_gameover.visible = true


func _get_total_score() -> int:
	return int(distance_score) + bonus_score


func _update_hud() -> void:
	lbl_score.text = "%d" % _get_total_score()
	lbl_coins.text = "● %d" % coins_collected
	lbl_speed.text = "%d KM/H" % int(speed * 3.1)


func _show_popup(msg: String, color: Color) -> void:
	lbl_popup.text = msg
	lbl_popup.add_theme_color_override("font_color", color)
	popup_timer = 0.95


func _update_popup(delta: float) -> void:
	if popup_timer > 0.0:
		popup_timer -= delta
		lbl_popup.modulate.a = clampf(popup_timer / 0.35, 0.0, 1.0)
		if popup_timer <= 0.0:
			lbl_popup.text = ""


func _update_camera_shake(delta: float) -> void:
	if not cam:
		return
	if shake_amount > 0.01:
		cam.position = cam_base_pos + Vector3(
			rng.randf_range(-shake_amount, shake_amount),
			rng.randf_range(-shake_amount, shake_amount) * 0.6,
			0.0
		)
		shake_amount = maxf(0.0, shake_amount - delta * 2.5)
	else:
		cam.position = cam.position.lerp(cam_base_pos, delta * 8.0)


# -------------------- SAFE ASSET LOADERS & MATERIALS --------------------

func _load_tex_any(paths: Array[String]) -> Texture2D:
	for p in paths:
		if ResourceLoader.exists(p):
			var t: Texture2D = load(p) as Texture2D
			if t != null:
				return t
	return null


func _make_mat(color: Color, rough: float = 0.5, metal: float = 0.0, emit: Color = Color(0, 0, 0), emit_energy: float = 0.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if emit_energy > 0.0:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_energy
	return m


func _create_materials() -> void:
	# Smooth dark highway tarmac texture (makes pearl-white Audi R8 pop!)
	var road_tex: Texture2D = _load_tex_any(["res://assets/road_asphalt.png", "res://assets/road_asphalt.jpg"])
	mat_asphalt = StandardMaterial3D.new()
	if road_tex:
		mat_asphalt.albedo_texture = road_tex
		mat_asphalt.albedo_color = Color(0.50, 0.54, 0.65)
		mat_asphalt.uv1_scale = Vector3(1.0, 2.0, 1.0)
		mat_asphalt.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	else:
		mat_asphalt.albedo_color = Color(0.11, 0.12, 0.17)
	mat_asphalt.roughness = 0.34
	mat_asphalt.metallic = 0.22

	# Lush dark roadside grass texture
	var grass_tex: Texture2D = _load_tex_any(["res://assets/grass.png", "res://assets/grass.jpg"])
	mat_grass = StandardMaterial3D.new()
	if grass_tex:
		mat_grass.albedo_texture = grass_tex
		mat_grass.albedo_color = Color(0.72, 0.84, 0.74)
		mat_grass.uv1_scale = Vector3(5.0, 3.2, 1.0)
		mat_grass.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	else:
		mat_grass.albedo_color = Color(0.06, 0.22, 0.12)
	mat_grass.roughness = 0.88
	mat_grass.metallic = 0.0

	mat_line_white = _make_mat(Color(0.90, 0.92, 0.98), 0.32, 0.0, Color(0.65, 0.78, 1.0), 0.35)
	mat_line_amber = _make_mat(Color(1.0, 0.75, 0.12), 0.3, 0.0, Color(1.0, 0.68, 0.08), 1.45)
	mat_neon_cyan = _make_mat(Color(0.05, 0.94, 1.0), 0.15, 0.1, Color(0.05, 0.94, 1.0), 2.7)
	mat_neon_magenta = _make_mat(Color(1.0, 0.14, 0.68), 0.15, 0.1, Color(1.0, 0.14, 0.68), 2.5)
	mat_guardrail = _make_mat(Color(0.18, 0.20, 0.28), 0.34, 0.76)
	mat_pole = _make_mat(Color(0.14, 0.16, 0.22), 0.42, 0.76)
	mat_lamp = _make_mat(Color(0.92, 0.95, 1.0), 0.1, 0.0, Color(0.55, 0.85, 1.0), 3.2)
	mat_glass = _make_mat(Color(0.03, 0.05, 0.10), 0.08, 0.94)
	mat_tire = _make_mat(Color(0.04, 0.04, 0.05), 0.88, 0.0)
	mat_rim = _make_mat(Color(0.75, 0.80, 0.90), 0.18, 0.92)
	mat_headlight = _make_mat(Color(1.0, 0.98, 0.88), 0.1, 0.0, Color(1.0, 0.94, 0.76), 3.5)
	mat_taillight = _make_mat(Color(1.0, 0.08, 0.18), 0.1, 0.0, Color(1.0, 0.08, 0.18), 3.8)
	mat_coin = _make_mat(Color(1.0, 0.78, 0.10), 0.16, 0.92, Color(1.0, 0.72, 0.06), 1.45)
	mat_orange = _make_mat(Color(0.98, 0.34, 0.06), 0.42, 0.1, Color(1.0, 0.28, 0.05), 0.85)
	mat_white_stripe = _make_mat(Color(0.84, 0.86, 0.92), 0.42, 0.1)
	mat_trunk = _make_mat(Color(0.24, 0.15, 0.10), 0.92, 0.0)
	mat_foliage = _make_mat(Color(0.06, 0.30, 0.16), 0.82, 0.0)
	mat_bush = _make_mat(Color(0.05, 0.26, 0.13), 0.86, 0.0)
	mat_flame = _make_mat(Color(0.18, 0.88, 1.0), 0.1, 0.0, Color(0.12, 0.78, 1.0), 4.0)
	mat_bldg_fallback = _make_mat(Color(0.08, 0.11, 0.20), 0.45, 0.55)


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_cyl(parent: Node3D, radius: float, height: float, pos: Vector3, mat: StandardMaterial3D, segs: int = 12) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = segs
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _collect_model_aabb(node: Node, cur_xform: Transform3D, box_state: Dictionary, disable_shadows: bool = true) -> void:
	var next_xform: Transform3D = cur_xform
	if node is Node3D and node != box_state["root"]:
		next_xform = cur_xform * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			if disable_shadows:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var aabb: AABB = mi.mesh.get_aabb()
			for ix in [0.0, 1.0]:
				for iy in [0.0, 1.0]:
					for iz in [0.0, 1.0]:
						var pt: Vector3 = next_xform * Vector3(
							aabb.position.x + aabb.size.x * ix,
							aabb.position.y + aabb.size.y * iy,
							aabb.position.z + aabb.size.z * iz
						)
						if not box_state["init"]:
							box_state["aabb"] = AABB(pt, Vector3.ZERO)
							box_state["init"] = true
						else:
							box_state["aabb"] = (box_state["aabb"] as AABB).expand(pt)
	for child in node.get_children():
		_collect_model_aabb(child, next_xform, box_state, disable_shadows)


# -------------------- ROAD, GRASS & REAL 3D BUILDINGS --------------------

func _extract_building_prototypes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	if not ResourceLoader.exists("res://assets/building_1.glb"):
		return out
	var scene: PackedScene = load("res://assets/building_1.glb") as PackedScene
	if scene == null:
		return out
	var root: Node3D = scene.instantiate() as Node3D
	if root == null:
		return out

	# Unwrap single-child container nodes from Blender/Sketchfab exports
	var container: Node = root
	while container.get_child_count() == 1 and not (container.get_child(0) is MeshInstance3D):
		container = container.get_child(0)

	if container.get_child_count() >= 2:
		for ch in container.get_children():
			if ch is Node3D:
				out.append(ch as Node3D)
	else:
		out.append(root)
	return out


func _spawn_building_instance(proto: Node3D, is_row_pack: bool, side: float, z_pos: float) -> Node3D:
	var holder: Node3D = Node3D.new()
	var inst: Node3D = proto.duplicate() as Node3D
	var box_state: Dictionary = {"init": false, "aabb": AABB(), "root": inst}
	_collect_model_aabb(inst, Transform3D.IDENTITY, box_state, true)
	if not box_state["init"]:
		inst.queue_free()
		return holder

	var b: AABB = box_state["aabb"]
	var center: Vector3 = b.position + b.size * 0.5
	var s: float = 1.0
	var pivot: Node3D = Node3D.new()

	if is_row_pack:
		# Scale whole row of skyscrapers neatly to run parallel along 2 highway chunks (~46m)
		var row_span: float = maxf(b.size.x, b.size.z)
		s = 46.0 / maxf(row_span, 0.01)
		inst.scale = Vector3.ONE * s
		inst.position = -Vector3(center.x, b.position.y, center.z) * s
		pivot.add_child(inst)
		# Orient long row axis along Z (parallel to highway)
		if b.size.x > b.size.z:
			pivot.rotation.y = PI * 0.5
		if side < 0.0:
			pivot.rotation.y += PI
		holder.position = Vector3(side * 20.5, 0.0, z_pos)
	else:
		# Individual skyscraper building
		var target_h: float = rng.randf_range(18.0, 29.0)
		s = target_h / maxf(b.size.y, 0.01)
		# Clamp footprint so no building ever clips near the road/grass verge
		var max_horiz: float = maxf(b.size.x, b.size.z) * s
		if max_horiz > 13.0:
			s *= 13.0 / max_horiz
		inst.scale = Vector3.ONE * s
		inst.position = -Vector3(center.x, b.position.y, center.z) * s
		pivot.add_child(inst)
		pivot.rotation.y = 0.0 if side < 0.0 else PI
		var half_w: float = minf(b.size.x, b.size.z) * s * 0.5
		holder.position = Vector3(side * (16.5 + half_w), 0.0, z_pos)

	holder.add_child(pivot)
	return holder


func _build_tree(parent: Node3D, pos: Vector3, scale_f: float) -> void:
	var tree: Node3D = Node3D.new()
	tree.position = pos
	tree.scale = Vector3.ONE * scale_f
	_add_cyl(tree, 0.22, 2.2, Vector3(0.0, 1.1, 0.0), mat_trunk, 8)
	var c1: MeshInstance3D = _add_cyl(tree, 1.45, 2.2, Vector3(0.0, 2.8, 0.0), mat_foliage, 8)
	(c1.mesh as CylinderMesh).top_radius = 0.45
	var c2: MeshInstance3D = _add_cyl(tree, 1.05, 1.9, Vector3(0.0, 4.1, 0.0), mat_foliage, 8)
	(c2.mesh as CylinderMesh).top_radius = 0.12
	parent.add_child(tree)


func _build_road() -> void:
	var bldg_protos: Array[Node3D] = _extract_building_prototypes()
	var is_row_pack: bool = (bldg_protos.size() == 1)

	for i in range(NUM_CHUNKS):
		var chunk: Node3D = Node3D.new()
		chunk.position = Vector3(0.0, 0.0, 16.0 - float(i) * CHUNK_LEN)

		# Dark wet tarmac road deck
		_add_box(chunk, Vector3(11.6, 0.4, CHUNK_LEN + 0.1), Vector3(0.0, -0.2, 0.0), mat_asphalt)

		# Lush green grass terrain on both sides of the highway
		_add_box(chunk, Vector3(44.0, 0.4, CHUNK_LEN + 0.1), Vector3(-27.8, -0.24, 0.0), mat_grass)
		_add_box(chunk, Vector3(44.0, 0.4, CHUNK_LEN + 0.1), Vector3(27.8, -0.24, 0.0), mat_grass)

		# Dual-color neon curbs, guardrails, street lamps, bushes, trees & real 3D buildings
		for side in [-1.0, 1.0]:
			var curb_mat: StandardMaterial3D = mat_neon_cyan if side < 0.0 else mat_neon_magenta
			_add_box(chunk, Vector3(0.24, 0.16, CHUNK_LEN + 0.05), Vector3(side * 5.65, 0.06, 0.0), curb_mat)
			_add_box(chunk, Vector3(0.35, 0.72, CHUNK_LEN + 0.05), Vector3(side * 6.25, 0.36, 0.0), mat_guardrail)
			_add_box(chunk, Vector3(0.12, 0.08, CHUNK_LEN + 0.05), Vector3(side * 6.08, 0.62, 0.0), mat_neon_cyan if i % 2 == 0 else mat_neon_magenta)

			# Street light pole
			var pole_x: float = side * 6.85
			_add_box(chunk, Vector3(0.18, 6.4, 0.18), Vector3(pole_x, 3.2, 0.0), mat_pole)
			_add_box(chunk, Vector3(2.3, 0.14, 0.16), Vector3(pole_x - side * 1.05, 6.3, 0.0), mat_pole)
			_add_box(chunk, Vector3(0.95, 0.14, 0.32), Vector3(pole_x - side * 1.85, 6.18, 0.0), mat_lamp)

			# Low trimmed grass hedges / bushes along guardrail
			for bz in [-7.5, 0.5, 8.5]:
				_add_box(chunk, Vector3(1.15, 0.65, 3.4), Vector3(side * 7.65, 0.28, bz), mat_bush)

			# Multi-tier lush trees along grass strip
			_build_tree(chunk, Vector3(side * rng.randf_range(9.5, 11.8), 0.0, rng.randf_range(-9.0, -3.0)), rng.randf_range(0.85, 1.25))
			_build_tree(chunk, Vector3(side * rng.randf_range(9.5, 11.8), 0.0, rng.randf_range(3.0, 9.0)), rng.randf_range(0.85, 1.25))

			# Real 3D Lowpoly Skyscrapers (from assets/building_1.glb)
			if bldg_protos.size() > 0:
				if is_row_pack:
					if i % 2 == 0:
						var row_node: Node3D = _spawn_building_instance(bldg_protos[0], true, side, -6.0 if side < 0.0 else 0.0)
						chunk.add_child(row_node)
				else:
					var idx1: int = (i + (0 if side < 0.0 else 1)) % bldg_protos.size()
					var idx2: int = (i + (2 if side < 0.0 else 3)) % bldg_protos.size()
					chunk.add_child(_spawn_building_instance(bldg_protos[idx1], false, side, -6.0))
					chunk.add_child(_spawn_building_instance(bldg_protos[idx2], false, side, 6.0))
			else:
				var bh: float = rng.randf_range(14.0, 26.0)
				_add_box(chunk, Vector3(6.5, bh, 7.0), Vector3(side * 19.5, bh * 0.5, 0.0), mat_bldg_fallback)

		# Overhead Cyber Highway Gantry Arch every 3 chunks
		if i % 3 == 1:
			_add_box(chunk, Vector3(0.45, 7.6, 0.45), Vector3(-6.45, 3.8, -6.0), mat_guardrail)
			_add_box(chunk, Vector3(0.45, 7.6, 0.45), Vector3(6.45, 3.8, -6.0), mat_guardrail)
			_add_box(chunk, Vector3(13.4, 0.52, 0.52), Vector3(0.0, 7.55, -6.0), mat_guardrail)
			_add_box(chunk, Vector3(11.6, 0.20, 0.22), Vector3(0.0, 7.26, -5.75), mat_neon_cyan if i % 2 == 0 else mat_neon_magenta)

		# Crisp dashed lane markings
		for lx in [-1.7, 1.7]:
			for dz in [-8.0, 0.0, 8.0]:
				_add_box(chunk, Vector3(0.16, 0.04, 3.6), Vector3(lx, 0.02, dz), mat_line_white)

		add_child(chunk)
		road_chunks.append(chunk)


func _scroll_road(cur_speed: float, delta: float) -> void:
	for chunk in road_chunks:
		chunk.position.z += cur_speed * delta
		if chunk.position.z > 28.0:
			chunk.position.z -= float(NUM_CHUNKS) * CHUNK_LEN


# -------------------- PLAYER CAR (AUDI R8 — REAR FACING CAMERA!) --------------------

func _build_player_car() -> void:
	player_car = Node3D.new()
	player_wheels.clear()
	exhaust_flames.clear()

	var loaded_car: bool = false
	if ResourceLoader.exists("res://assets/race_car.glb"):
		var glb_scene: PackedScene = load("res://assets/race_car.glb") as PackedScene
		if glb_scene != null:
			var model: Node3D = glb_scene.instantiate() as Node3D
			if model != null:
				var box_state: Dictionary = {"init": false, "aabb": AABB(), "root": model}
				_collect_model_aabb(model, Transform3D.IDENTITY, box_state, true)
				if box_state["init"]:
					var b: AABB = box_state["aabb"]
					var raw_len: float = maxf(b.size.x, b.size.z)
					if raw_len > 0.001:
						var scale_f: float = 4.35 / raw_len
						var center: Vector3 = b.position + b.size * 0.5
						var car_pivot: Node3D = Node3D.new()
						model.scale = Vector3.ONE * scale_f
						model.position = -Vector3(center.x, b.position.y, center.z) * scale_f
						car_pivot.add_child(model)
						# Rotated 180 deg so Audi R8 rear faces camera & front faces highway (-Z)
						if b.size.x > b.size.z:
							car_pivot.rotation.y = PI * 0.5 + PI
						else:
							car_pivot.rotation.y = PI
						player_car.add_child(car_pivot)

						# Sleek lightweight shadow proxy hugging the Audi R8
						var shadow_box: MeshInstance3D = _add_box(player_car, Vector3(1.65, 0.45, 3.65), Vector3(0.0, 0.35, 0.0), mat_guardrail)
						shadow_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
						loaded_car = true

	if not loaded_car:
		var body_mat: StandardMaterial3D = _make_mat(Color(0.92, 0.06, 0.20), 0.16, 0.84)
		_add_box(player_car, Vector3(1.90, 0.52, 4.10), Vector3(0.0, 0.54, 0.0), body_mat)
		_add_box(player_car, Vector3(1.50, 0.44, 1.85), Vector3(0.0, 1.00, 0.16), mat_glass)

	# Twin exhaust nitro flames (now firing out the rear exhaust pipes!)
	for fx in [-0.46, 0.46]:
		var flame: MeshInstance3D = _add_cyl(player_car, 0.10, 0.62, Vector3(fx, 0.36, 2.38), mat_flame, 8)
		(flame.mesh as CylinderMesh).top_radius = 0.02
		flame.rotation.x = PI * 0.5
		exhaust_flames.append(flame)

	# Cyan neon underglow reflecting onto smooth dark tarmac
	var underglow: OmniLight3D = OmniLight3D.new()
	underglow.position = Vector3(0.0, 0.30, 0.0)
	underglow.light_color = Color(0.05, 0.92, 1.0)
	underglow.light_energy = 1.9
	underglow.omni_range = 4.6
	underglow.shadow_enabled = false
	player_car.add_child(underglow)

	# Headlight beam lighting the road ahead
	var road_beam: OmniLight3D = OmniLight3D.new()
	road_beam.position = Vector3(0.0, 1.2, -5.6)
	road_beam.light_color = Color(0.92, 0.96, 1.0)
	road_beam.light_energy = 2.6
	road_beam.omni_range = 14.0
	road_beam.shadow_enabled = false
	player_car.add_child(road_beam)

	add_child(player_car)


func _update_exhaust_flames() -> void:
	var visible_flame: bool = (state == GameState.PLAYING or state == GameState.MENU)
	var ratio: float = clampf((speed - BASE_SPEED) / (MAX_SPEED - BASE_SPEED), 0.0, 1.0)
	var pulse: float = 0.85 + absf(sin(elapsed_time * 38.0)) * 0.45
	var len_scale: float = lerpf(0.65, 1.75, ratio) * pulse
	for fl in exhaust_flames:
		fl.visible = visible_flame
		fl.scale = Vector3(1.0, len_scale, 1.0)
		fl.position.z = 2.12 + 0.30 * len_scale


func _spin_wheels(cur_speed: float, delta: float) -> void:
	var spin: float = cur_speed * delta * 2.4
	for w in player_wheels:
		w.rotation.x -= spin


# -------------------- TRAFFIC VEHICLES --------------------

func _build_sedan(color: Color) -> Node3D:
	var root: Node3D = Node3D.new()
	var bmat: StandardMaterial3D = _make_mat(color, 0.18, 0.78)
	_add_box(root, Vector3(1.82, 0.56, 3.90), Vector3(0.0, 0.56, 0.0), bmat)
	_add_box(root, Vector3(1.48, 0.50, 1.95), Vector3(0.0, 1.04, 0.12), mat_glass)
	_add_box(root, Vector3(0.42, 0.12, 0.08), Vector3(-0.56, 0.60, 1.95), mat_taillight)
	_add_box(root, Vector3(0.42, 0.12, 0.08), Vector3(0.56, 0.60, 1.95), mat_taillight)
	_add_box(root, Vector3(0.42, 0.12, 0.08), Vector3(-0.56, 0.60, -1.95), mat_headlight)
	_add_box(root, Vector3(0.42, 0.12, 0.08), Vector3(0.56, 0.60, -1.95), mat_headlight)
	for wp in [Vector3(-0.92, 0.34, -1.2), Vector3(0.92, 0.34, -1.2), Vector3(-0.92, 0.34, 1.2), Vector3(0.92, 0.34, 1.2)]:
		var t: MeshInstance3D = _add_cyl(root, 0.34, 0.24, wp, mat_tire, 10)
		t.rotation.z = PI * 0.5
	return root


func _build_truck(color: Color) -> Node3D:
	var root: Node3D = Node3D.new()
	var cab_mat: StandardMaterial3D = _make_mat(color, 0.24, 0.68)
	var cargo_mat: StandardMaterial3D = _make_mat(Color(0.32, 0.36, 0.44), 0.40, 0.55)
	_add_box(root, Vector3(2.08, 1.95, 4.35), Vector3(0.0, 1.55, 0.72), cargo_mat)
	_add_box(root, Vector3(2.12, 0.22, 4.37), Vector3(0.0, 1.55, 0.72), mat_neon_cyan)
	_add_box(root, Vector3(1.94, 1.25, 1.45), Vector3(0.0, 1.05, -2.18), cab_mat)
	_add_box(root, Vector3(1.66, 0.54, 0.12), Vector3(0.0, 1.32, -2.90), mat_glass)
	_add_box(root, Vector3(0.46, 0.16, 0.10), Vector3(-0.72, 0.78, 2.90), mat_taillight)
	_add_box(root, Vector3(0.46, 0.16, 0.10), Vector3(0.72, 0.78, 2.90), mat_taillight)
	_add_box(root, Vector3(0.30, 0.14, 0.10), Vector3(-0.84, 2.42, 2.90), mat_line_amber)
	_add_box(root, Vector3(0.30, 0.14, 0.10), Vector3(0.84, 2.42, 2.90), mat_line_amber)
	for wp in [Vector3(-1.02, 0.42, -2.1), Vector3(1.02, 0.42, -2.1), Vector3(-1.02, 0.42, 1.75), Vector3(1.02, 0.42, 1.75)]:
		var t: MeshInstance3D = _add_cyl(root, 0.42, 0.30, wp, mat_tire, 10)
		t.rotation.z = PI * 0.5
	return root


func _build_barrier() -> Node3D:
	var root: Node3D = Node3D.new()
	_add_box(root, Vector3(2.4, 0.52, 0.65), Vector3(0.0, 0.72, 0.0), mat_orange)
	_add_box(root, Vector3(2.42, 0.16, 0.67), Vector3(0.0, 0.72, 0.0), mat_white_stripe)
	_add_box(root, Vector3(0.22, 0.95, 0.28), Vector3(-0.95, 0.48, 0.0), mat_guardrail)
	_add_box(root, Vector3(0.22, 0.95, 0.28), Vector3(0.95, 0.48, 0.0), mat_guardrail)
	_add_box(root, Vector3(0.32, 0.22, 0.16), Vector3(-0.72, 1.12, 0.0), mat_line_amber)
	_add_box(root, Vector3(0.32, 0.22, 0.16), Vector3(0.72, 1.12, 0.0), mat_line_amber)
	return root


func _spawn_traffic_wave() -> void:
	var lanes: Array[int] = [0, 1, 2]
	lanes.shuffle()
	var count: int = 2 if rng.randf() < 0.42 else 1

	for i in range(count):
		var lane_idx: int = lanes[i]
		var roll: float = rng.randf()
		var node: Node3D
		var half_len: float = 1.95
		var rel_speed: float = 0.72

		if roll < 0.58:
			node = _build_sedan(car_colors[rng.randi() % car_colors.size()])
			half_len = 1.95
			rel_speed = rng.randf_range(0.62, 0.80)
		elif roll < 0.82:
			node = _build_truck(car_colors[rng.randi() % car_colors.size()])
			half_len = 2.95
			rel_speed = rng.randf_range(0.70, 0.86)
		else:
			node = _build_barrier()
			half_len = 0.55
			rel_speed = 1.0

		node.position = Vector3(LANE_X[lane_idx], 0.0, -195.0 - float(i) * rng.randf_range(0.0, 14.0))
		add_child(node)
		traffic_list.append({
			"node": node,
			"half_len": half_len,
			"rel_speed": rel_speed,
			"near_missed": false,
		})


func _update_traffic(delta: float) -> void:
	for i in range(traffic_list.size() - 1, -1, -1):
		var item: Dictionary = traffic_list[i]
		var node: Node3D = item["node"]
		var half_len: float = item["half_len"]
		var rel_speed: float = item["rel_speed"]
		node.position.z += speed * rel_speed * delta

		var dx: float = absf(player_car.position.x - node.position.x)
		var dz: float = absf(node.position.z - player_car.position.z)
		if dx < 1.55 and dz < (half_len + 1.75):
			_trigger_crash()
			return

		if not item["near_missed"] and node.position.z > 2.2 and node.position.z < 5.2 and dx > 1.55 and dx < 3.9:
			item["near_missed"] = true
			bonus_score += 25
			_show_popup("NEAR MISS! +25", Color(0.15, 0.98, 1.0))

		if node.position.z > 22.0:
			node.queue_free()
			traffic_list.remove_at(i)


# -------------------- COINS --------------------

func _spawn_coin_line() -> void:
	var lane_idx: int = rng.randi() % 3
	var num_coins: int = rng.randi_range(3, 5)
	var start_z: float = -195.0

	for i in range(num_coins):
		var coin: MeshInstance3D = MeshInstance3D.new()
		var cm: CylinderMesh = CylinderMesh.new()
		cm.top_radius = 0.56
		cm.bottom_radius = 0.56
		cm.height = 0.16
		cm.radial_segments = 16
		coin.mesh = cm
		coin.material_override = mat_coin
		coin.rotation.z = PI * 0.5
		coin.position = Vector3(LANE_X[lane_idx], 1.15, start_z - float(i) * 4.4)
		add_child(coin)
		coin_list.append({
			"node": coin,
			"phase": float(i) * 0.5,
		})


func _update_coins(delta: float) -> void:
	for i in range(coin_list.size() - 1, -1, -1):
		var item: Dictionary = coin_list[i]
		var coin: Node3D = item["node"]
		coin.position.z += speed * delta
		coin.rotation.y += delta * 4.2
		coin.position.y = 1.15 + sin(elapsed_time * 5.0 + float(item["phase"])) * 0.18

		var dx: float = absf(player_car.position.x - coin.position.x)
		var dz: float = absf(coin.position.z - player_car.position.z)
		if dx < 1.75 and dz < 2.25:
			coins_collected += 1
			bonus_score += 10
			_show_popup("COIN +10", Color(1.0, 0.86, 0.18))
			coin.queue_free()
			coin_list.remove_at(i)
			continue

		if coin.position.z > 20.0:
			coin.queue_free()
			coin_list.remove_at(i)


# -------------------- EXPLOSION DEBRIS --------------------

func _spawn_explosion(origin: Vector3) -> void:
	var fire_colors: Array[Color] = [
		Color(1.0, 0.18, 0.10),
		Color(1.0, 0.58, 0.08),
		Color(1.0, 0.90, 0.22),
		Color(0.20, 0.22, 0.28),
	]
	for i in range(24):
		var c: Color = fire_colors[i % fire_colors.size()]
		var m: StandardMaterial3D = _make_mat(c, 0.4, 0.2, c, 2.8 if i % 4 != 3 else 0.0)
		var s: float = rng.randf_range(0.22, 0.52)
		var piece: MeshInstance3D = _add_box(self, Vector3(s, s, s), origin, m)
		var vel: Vector3 = Vector3(
			rng.randf_range(-10.0, 10.0),
			rng.randf_range(5.0, 16.0),
			rng.randf_range(-8.0, 10.0)
		)
		debris_list.append({
			"node": piece,
			"vel": vel,
			"life": rng.randf_range(0.9, 1.8),
		})


func _update_debris(delta: float) -> void:
	for i in range(debris_list.size() - 1, -1, -1):
		var d: Dictionary = debris_list[i]
		var n: Node3D = d["node"]
		var v: Vector3 = d["vel"]
		v.y -= 28.0 * delta
		d["vel"] = v
		n.position += v * delta
		n.rotation += Vector3(delta * 5.0, delta * 4.0, delta * 6.0)
		d["life"] = float(d["life"]) - delta
		if float(d["life"]) <= 0.0:
			n.queue_free()
			debris_list.remove_at(i)


func _clear_dynamic_entities() -> void:
	for t in traffic_list:
		(t["node"] as Node3D).queue_free()
	traffic_list.clear()
	for c in coin_list:
		(c["node"] as Node3D).queue_free()
	coin_list.clear()
	for d in debris_list:
		(d["node"] as Node3D).queue_free()
	debris_list.clear()


# -------------------- HIGH SCORE SAVE --------------------

func _load_high_score() -> int:
	if FileAccess.file_exists(SAVE_PATH):
		var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
		if f:
			var val: int = f.get_32()
			f.close()
			return val
	return 0


func _save_high_score(val: int) -> void:
	var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_32(val)
		f.close()


# -------------------- UI --------------------

func _make_style(bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = 18, border_w: int = 0) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	return sb


func _make_btn(text: String, bg: Color, pressed_bg: Color, size_y: int = 76) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, size_y)
	b.add_theme_font_size_override("font_size", 32)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", _make_style(bg, Color(0.05, 0.94, 1.0, 0.78), 22, 3))
	b.add_theme_stylebox_override("hover", _make_style(bg.lightened(0.1), Color.WHITE, 22, 3))
	b.add_theme_stylebox_override("pressed", _make_style(pressed_bg, Color.WHITE, 22, 3))
	return b


func _build_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)

	# --- MENU OVERLAY ---
	ui_menu = Control.new()
	ui_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(ui_menu)

	var m_vbox: VBoxContainer = VBoxContainer.new()
	m_vbox.set_anchors_preset(Control.PRESET_CENTER)
	m_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	m_vbox.add_theme_constant_override("separation", 22)
	m_vbox.grow_horizontal = Control.GROW_DIRECTION_BOTH
	m_vbox.grow_vertical = Control.GROW_DIRECTION_BOTH
	ui_menu.add_child(m_vbox)

	var title: Label = Label.new()
	title.text = "HIGHWAY\nRUN 3D"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 74)
	title.add_theme_color_override("font_color", Color(0.15, 0.96, 1.0))
	title.add_theme_color_override("font_shadow_color", Color(1.0, 0.08, 0.55, 0.9))
	title.add_theme_constant_override("shadow_offset_y", 6)
	m_vbox.add_child(title)

	lbl_menu_best = Label.new()
	lbl_menu_best.text = "BEST SCORE: 0"
	lbl_menu_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_menu_best.add_theme_font_size_override("font_size", 26)
	lbl_menu_best.add_theme_color_override("font_color", Color(1.0, 0.86, 0.18))
	m_vbox.add_child(lbl_menu_best)

	var btn_play: Button = _make_btn("▶  PLAY", Color(0.95, 0.10, 0.42), Color(0.72, 0.06, 0.28), 84)
	btn_play.pressed.connect(_start_game)
	m_vbox.add_child(btn_play)

	var hint: Label = Label.new()
	hint.text = "SWIPE OR TAP LEFT / RIGHT"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 20)
	hint.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.85))
	m_vbox.add_child(hint)

	var credit: Label = Label.new()
	credit.text = "3D Credits (CC BY 4.0):\nAudi R8 by IPfuentes (skfb.ly/6yuI9)\nBuildings by Sohail Danish (skfb.ly/oE88E)"
	credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	credit.add_theme_font_size_override("font_size", 14)
	credit.add_theme_color_override("font_color", Color(0.75, 0.82, 0.95, 0.65))
	m_vbox.add_child(credit)

	# --- HUD OVERLAY ---
	ui_hud = Control.new()
	ui_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui_hud)

	var top_bar: PanelContainer = PanelContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_left = 18
	top_bar.offset_right = -18
	top_bar.offset_top = 42
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.add_theme_stylebox_override("panel", _make_style(Color(0.03, 0.04, 0.11, 0.72), Color(0.05, 0.94, 1.0, 0.65), 18, 2))
	ui_hud.add_child(top_bar)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 18)
	top_bar.add_child(hbox)

	lbl_score = Label.new()
	lbl_score.text = "0"
	lbl_score.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_score.add_theme_font_size_override("font_size", 42)
	lbl_score.add_theme_color_override("font_color", Color.WHITE)
	hbox.add_child(lbl_score)

	lbl_coins = Label.new()
	lbl_coins.text = "● 0"
	lbl_coins.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_coins.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_coins.add_theme_font_size_override("font_size", 32)
	lbl_coins.add_theme_color_override("font_color", Color(1.0, 0.85, 0.18))
	hbox.add_child(lbl_coins)

	lbl_speed = Label.new()
	lbl_speed.text = "105 KM/H"
	lbl_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl_speed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_speed.add_theme_font_size_override("font_size", 26)
	lbl_speed.add_theme_color_override("font_color", Color(0.18, 0.95, 1.0))
	hbox.add_child(lbl_speed)

	lbl_popup = Label.new()
	lbl_popup.text = ""
	lbl_popup.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_popup.set_anchors_preset(Control.PRESET_TOP_WIDE)
	lbl_popup.offset_top = 158
	lbl_popup.offset_bottom = 220
	lbl_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl_popup.add_theme_font_size_override("font_size", 34)
	lbl_popup.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	lbl_popup.add_theme_constant_override("shadow_offset_y", 4)
	ui_hud.add_child(lbl_popup)

	# --- GAME OVER OVERLAY ---
	ui_gameover = Control.new()
	ui_gameover.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(ui_gameover)

	var card: PanelContainer = PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.custom_minimum_size = Vector2(460, 0)
	card.add_theme_stylebox_override("panel", _make_style(Color(0.03, 0.04, 0.12, 0.92), Color(1.0, 0.14, 0.62, 0.88), 26, 3))
	ui_gameover.add_child(card)

	var gv: VBoxContainer = VBoxContainer.new()
	gv.alignment = BoxContainer.ALIGNMENT_CENTER
	gv.add_theme_constant_override("separation", 16)
	card.add_child(gv)

	var go_title: Label = Label.new()
	go_title.text = "CRASHED!"
	go_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_title.add_theme_font_size_override("font_size", 50)
	go_title.add_theme_color_override("font_color", Color(1.0, 0.22, 0.45))
	gv.add_child(go_title)

	lbl_go_badge = Label.new()
	lbl_go_badge.text = "★ NEW BEST SCORE! ★"
	lbl_go_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_go_badge.add_theme_font_size_override("font_size", 24)
	lbl_go_badge.add_theme_color_override("font_color", Color(1.0, 0.86, 0.18))
	lbl_go_badge.visible = false
	gv.add_child(lbl_go_badge)

	lbl_go_score = Label.new()
	lbl_go_score.text = "0"
	lbl_go_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_go_score.add_theme_font_size_override("font_size", 68)
	lbl_go_score.add_theme_color_override("font_color", Color.WHITE)
	gv.add_child(lbl_go_score)

	lbl_go_best = Label.new()
	lbl_go_best.text = "BEST: 0"
	lbl_go_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_go_best.add_theme_font_size_override("font_size", 26)
	lbl_go_best.add_theme_color_override("font_color", Color(0.18, 0.95, 1.0))
	gv.add_child(lbl_go_best)

	lbl_go_coins = Label.new()
	lbl_go_coins.text = "COINS: 0"
	lbl_go_coins.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_go_coins.add_theme_font_size_override("font_size", 24)
	lbl_go_coins.add_theme_color_override("font_color", Color(1.0, 0.86, 0.18))
	gv.add_child(lbl_go_coins)

	var btn_retry: Button = _make_btn("↻  PLAY AGAIN", Color(0.08, 0.72, 0.95), Color(0.05, 0.50, 0.70), 78)
	btn_retry.pressed.connect(_start_game)
	gv.add_child(btn_retry)
