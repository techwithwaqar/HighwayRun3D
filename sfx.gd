extends Node

const MIX_RATE: int = 22050

var muted: bool = false
var engine_player: AudioStreamPlayer
var sfx_pool: Array[AudioStreamPlayer] = []
var pool_idx: int = 0

var wav_whoosh: AudioStreamWAV
var wav_coin: AudioStreamWAV
var wav_nearmiss: AudioStreamWAV
var wav_crash: AudioStreamWAV
var wav_click: AudioStreamWAV
var wav_engine: AudioStreamWAV

var btn_mute: Button
var last_state: int = -1
var last_lane: int = 1
var last_coins: int = 0
var last_bonus: int = 0
var initialized_scene: bool = false


func _ready() -> void:
	# Guarantee Master audio bus is unmuted and at full level on Android
	var master_idx: int = AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, false)
		AudioServer.set_bus_volume_db(master_idx, 0.0)

	_generate_all_sounds()

	for i in range(6):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		sfx_pool.append(p)

	engine_player = AudioStreamPlayer.new()
	engine_player.bus = "Master"
	engine_player.stream = wav_engine
	engine_player.volume_db = -8.0
	add_child(engine_player)

	_build_mute_button()


func _process(delta: float) -> void:
	var main: Node = get_tree().current_scene
	if main == null or not ("state" in main) or not ("speed" in main):
		return

	var cur_state: int = int(main.get("state"))
	var cur_lane: int = int(main.get("target_lane"))
	var cur_coins: int = int(main.get("coins_collected"))
	var cur_bonus: int = int(main.get("bonus_score"))
	var cur_speed: float = float(main.get("speed"))

	if not initialized_scene:
		last_state = cur_state
		last_lane = cur_lane
		last_coins = cur_coins
		last_bonus = cur_bonus
		initialized_scene = true
		return

	# State transitions (Start / Crash)
	if cur_state != last_state:
		if cur_state == 1: # PLAYING
			_play_sfx(wav_click, -1.0, 1.08)
			last_lane = cur_lane
			last_coins = cur_coins
			last_bonus = cur_bonus
		elif cur_state == 2 and last_state == 1: # GAME_OVER
			_play_sfx(wav_crash, 2.0, 1.0)
		last_state = cur_state

	# Dynamic sports car engine loop (loud & punchy on phone speakers)
	if cur_state == 1 and not muted:
		if not engine_player.playing:
			engine_player.play()
		var t: float = clampf((cur_speed - 34.0) / 42.0, 0.0, 1.0)
		engine_player.pitch_scale = lerpf(engine_player.pitch_scale, lerpf(0.85, 1.95, t), minf(1.0, delta * 8.0))
		engine_player.volume_db = lerpf(engine_player.volume_db, lerpf(-9.5, -3.5, t), minf(1.0, delta * 6.0))
	else:
		if engine_player.playing:
			engine_player.stop()

	# Gameplay SFX triggers
	if cur_state == 1:
		if cur_lane != last_lane:
			_play_sfx(wav_whoosh, -1.5, randf_range(0.94, 1.08))
			last_lane = cur_lane

		var coin_diff: int = cur_coins - last_coins
		if coin_diff > 0:
			_play_sfx(wav_coin, 0.0, randf_range(0.98, 1.12))
			last_coins = cur_coins

		var bonus_diff: int = cur_bonus - last_bonus
		if bonus_diff > 0:
			var non_coin_bonus: int = bonus_diff - (max(0, coin_diff) * 10)
			if non_coin_bonus >= 20:
				_play_sfx(wav_nearmiss, 0.5, 1.02)
			last_bonus = cur_bonus
	else:
		last_coins = cur_coins
		last_bonus = cur_bonus
		last_lane = cur_lane


func _play_sfx(wav: AudioStreamWAV, vol_db: float = 0.0, pitch: float = 1.0) -> void:
	if muted or wav == null:
		return
	var p: AudioStreamPlayer = sfx_pool[pool_idx]
	pool_idx = (pool_idx + 1) % sfx_pool.size()
	p.stream = wav
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.play()


func _make_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var n: int = samples.size()
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(n * 2)
	for i in range(n):
		var v: int = clampi(int(samples[i] * 32767.0), -32768, 32767)
		buf.encode_s16(i * 2, v)
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = buf
	if loop and n > 1:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n - 1
	return wav


func _generate_all_sounds() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 42

	# 1. Lane switch whoosh
	var n_whoosh: int = int(MIX_RATE * 0.12)
	var s_whoosh: PackedFloat32Array = PackedFloat32Array()
	s_whoosh.resize(n_whoosh)
	var phase: float = 0.0
	for i in range(n_whoosh):
		var t: float = float(i) / float(n_whoosh)
		var env: float = sin(t * PI)
		var freq: float = lerpf(620.0, 220.0, t)
		phase += TAU * freq / float(MIX_RATE)
		s_whoosh[i] = clampf((sin(phase) * 0.72 + rng.randf_range(-0.35, 0.35)) * env * 0.85, -1.0, 1.0)
	wav_whoosh = _make_wav(s_whoosh)

	# 2. Coin pickup chime (bright double-ding)
	var n_coin: int = int(MIX_RATE * 0.22)
	var s_coin: PackedFloat32Array = PackedFloat32Array()
	s_coin.resize(n_coin)
	phase = 0.0
	for i in range(n_coin):
		var t: float = float(i) / float(n_coin)
		var env: float = pow(1.0 - t, 1.35)
		var freq: float = 1046.5 if t < 0.28 else 1568.0
		phase += TAU * freq / float(MIX_RATE)
		s_coin[i] = clampf((sin(phase) * 0.82 + sin(phase * 2.0) * 0.22) * env * 0.88, -1.0, 1.0)
	wav_coin = _make_wav(s_coin)

	# 3. Near-miss turbo zap
	var n_nm: int = int(MIX_RATE * 0.22)
	var s_nm: PackedFloat32Array = PackedFloat32Array()
	s_nm.resize(n_nm)
	phase = 0.0
	for i in range(n_nm):
		var t: float = float(i) / float(n_nm)
		var env: float = sin(t * PI)
		var freq: float = lerpf(320.0, 1320.0, t * t)
		phase += TAU * freq / float(MIX_RATE)
		s_nm[i] = clampf((sin(phase) * 0.78 + sin(phase * 1.5) * 0.28) * env * 0.88, -1.0, 1.0)
	wav_nearmiss = _make_wav(s_nm)

	# 4. Crash boom / explosion
	var n_crash: int = int(MIX_RATE * 0.48)
	var s_crash: PackedFloat32Array = PackedFloat32Array()
	s_crash.resize(n_crash)
	phase = 0.0
	var lp: float = 0.0
	for i in range(n_crash):
		var t: float = float(i) / float(n_crash)
		var env: float = pow(1.0 - t, 1.65)
		var freq: float = lerpf(165.0, 38.0, t)
		phase += TAU * freq / float(MIX_RATE)
		var raw: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, raw, 0.40)
		s_crash[i] = clampf((sin(phase) * 0.88 + lp * 0.92) * env, -1.0, 1.0)
	wav_crash = _make_wav(s_crash)

	# 5. Crisp UI click
	var n_clk: int = int(MIX_RATE * 0.06)
	var s_clk: PackedFloat32Array = PackedFloat32Array()
	s_clk.resize(n_clk)
	phase = 0.0
	for i in range(n_clk):
		var t: float = float(i) / float(n_clk)
		var env: float = pow(1.0 - t, 2.0)
		phase += TAU * lerpf(920.0, 1480.0, t) / float(MIX_RATE)
		s_clk[i] = clampf(sin(phase) * env * 0.85, -1.0, 1.0)
	wav_click = _make_wav(s_clk)

	# 6. Seamless looping sports car engine hum (exact 4 cycles of 70Hz)
	var n_eng: int = 1260
	var s_eng: PackedFloat32Array = PackedFloat32Array()
	s_eng.resize(n_eng)
	for i in range(n_eng):
		var ang: float = TAU * float(i) / 315.0
		var v: float = sin(ang) * 0.52 + sin(ang * 2.0) * 0.32 + sin(ang * 3.0) * 0.16 + sin(ang * 4.0) * 0.08
		s_eng[i] = clampf(v * 0.78, -0.95, 0.95)
	wav_engine = _make_wav(s_eng, true)


func _build_mute_button() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 10
	add_child(layer)

	btn_mute = Button.new()
	btn_mute.text = "SFX ON"
	btn_mute.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	btn_mute.offset_left = -146
	btn_mute.offset_right = -20
	btn_mute.offset_top = -78
	btn_mute.offset_bottom = -24
	btn_mute.add_theme_font_size_override("font_size", 20)
	btn_mute.add_theme_color_override("font_color", Color.WHITE)

	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.16, 0.78)
	sb.border_color = Color(0.05, 0.94, 1.0, 0.7)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	btn_mute.add_theme_stylebox_override("normal", sb)
	btn_mute.add_theme_stylebox_override("hover", sb)
	btn_mute.add_theme_stylebox_override("pressed", sb)
	btn_mute.pressed.connect(_toggle_mute)
	layer.add_child(btn_mute)


func _toggle_mute() -> void:
	muted = not muted
	btn_mute.text = "MUTED" if muted else "SFX ON"
	if muted and engine_player.playing:
		engine_player.stop()
	elif not muted:
		_play_sfx(wav_coin, 0.0, 1.0)
