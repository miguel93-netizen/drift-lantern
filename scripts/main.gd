extends Node2D

enum GameState {
	TITLE,
	PLAYING,
	GAME_OVER,
}

# --- Gameplay & Feel Tuning ---
@export var finger_offset_y: float = -112.0
@export var spring_stiffness: float = 54.0
@export var spring_damping: float = 11.4
@export var max_lantern_speed: float = 1120.0
@export var base_scroll_speed: float = 215.0
@export var max_scroll_speed: float = 415.0
@export var lantern_collision_radius: float = 13.5
@export var firefly_pickup_radius: float = 44.0

# --- Palette ---
const COLOR_SKY_TOP: Color = Color(0.105882, 0.149020, 0.231373, 1.0)      # #1B263B
const COLOR_SKY_MID: Color = Color(0.254902, 0.352941, 0.466667, 1.0)      # #415A77
const COLOR_SKY_HORIZON: Color = Color(0.878431, 0.623529, 0.243137, 1.0)  # #E09F3E
const COLOR_EMBER: Color = Color(1.000000, 0.952941, 0.690196, 1.0)        # #FFF3B0
const COLOR_TEXT_MAIN: Color = Color(1.000000, 0.972549, 0.905882, 1.0)    # #FFF8E7
const COLOR_TEXT_SUB: Color = Color(0.905882, 0.847059, 0.725490, 1.0)     # #E7D8B9
const COLOR_BRANCH_FILL: Color = Color(0.050980, 0.074510, 0.121569, 1.0)  # #0D131F
const COLOR_BRANCH_RIM: Color = Color(0.172549, 0.243137, 0.345098, 1.0)   # #2C3E58

# --- Audio Constants ---
const AUDIO_MIX_RATE: float = 22050.0
const PENTATONIC_HZ: Array = [
	587.33,   # D5
	659.25,   # E5
	739.99,   # F#5
	880.00,   # A5
	987.77,   # B5
	1174.66,  # D6
	1318.51,  # E6
	1479.98,  # F#6
	1760.00,  # A6
]

# --- Parallax Constants ---
const MOUNTAIN_PERIOD: float = 1280.0

# --- Scene Nodes ---
@onready var camera: Camera2D = $Camera2D
@onready var sky_sprite: Sprite2D = $SkySprite
@onready var mountains_far: Polygon2D = $MountainsFar
@onready var mountains_mid: Polygon2D = $MountainsMid
@onready var mountains_near: Polygon2D = $MountainsNear
@onready var ember_particles: CPUParticles2D = $EmberParticles
@onready var lantern_node: Node2D = $Lantern
@onready var chime_player: AudioStreamPlayer = $ChimePlayer

@onready var score_label: Label = $HUD/ScoreLabel
@onready var multiplier_label: Label = $HUD/MultiplierLabel
@onready var mute_button: Button = $HUD/MuteButton
@onready var title_overlay: Control = $HUD/TitleOverlay
@onready var title_label: Label = $HUD/TitleOverlay/TitleLabel
@onready var prompt_label: Label = $HUD/TitleOverlay/PromptLabel
@onready var game_over_overlay: Control = $HUD/GameOverOverlay
@onready var end_title_label: Label = $HUD/GameOverOverlay/EndTitleLabel
@onready var end_score_label: Label = $HUD/GameOverOverlay/EndScoreLabel
@onready var restart_label: Label = $HUD/GameOverOverlay/RestartLabel

# --- Runtime State ---
var state: GameState = GameState.TITLE
var view_size: Vector2 = Vector2(720.0, 1280.0)
var world_time: float = 0.0
var run_time: float = 0.0
var scroll_speed: float = 215.0
var score_float: float = 0.0
var score: int = 0
var best_score: int = 0
var multiplier: int = 1
var multiplier_pop: float = 0.0

# --- Lantern State ---
var lantern_pos: Vector2 = Vector2(360.0, 790.0)
var lantern_vel: Vector2 = Vector2.ZERO
var lantern_tilt: float = 0.0
var lantern_flicker: float = 1.0
var lantern_dim: float = 1.0
var is_dragging: bool = false
var pointer_pos: Vector2 = Vector2(360.0, 900.0)

# --- Wind & Atmosphere ---
var wind_x: float = 0.0
var mountain_scroll_far: float = 0.0
var mountain_scroll_mid: float = 0.0
var mountain_scroll_near: float = 0.0
var stars: Array[Dictionary] = []
var wind_wisps: Array[Dictionary] = []

# --- Entities ---
var branches: Array[Dictionary] = []
var fireflies: Array[Dictionary] = []
var effects: Array[Dictionary] = []
var spawn_distance_accum: float = 0.0
var next_spawn_distance: float = 290.0
var last_branch_side: int = 1

# --- Camera Shake & Transitions ---
var shake_strength: float = 0.0
var restart_lockout: float = 0.0
var overlay_seq: int = 0
var title_tween: Tween = null
var game_over_tween: Tween = null

# --- Procedural Assets ---
var sky_texture: GradientTexture2D = null
var glow_texture: GradientTexture2D = null
var ember_texture: GradientTexture2D = null
var lantern_body_outer: PackedVector2Array = PackedVector2Array()
var lantern_body_inner: PackedVector2Array = PackedVector2Array()

# --- Procedural Audio ---
var chime_playback: AudioStreamGeneratorPlayback = null
var active_voices: Array[Dictionary] = []
var chime_step: int = 0
var is_muted: bool = false


func _ready() -> void:
	randomize()
	view_size = get_viewport_rect().size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		view_size = Vector2(720.0, 1280.0)

	_build_procedural_textures()
	_build_lantern_geometry()
	_setup_sky()
	_setup_mountains()
	_setup_embers()
	_setup_stars()
	_setup_wind_wisps()
	_setup_hud()
	_setup_audio()

	lantern_pos = Vector2(view_size.x * 0.5, view_size.y * 0.62)
	pointer_pos = lantern_pos - Vector2(0.0, finger_offset_y)
	lantern_node.position = lantern_pos
	ember_particles.position = lantern_pos + Vector2(0.0, 24.0)

	_spawn_ambient_fireflies()

	get_viewport().size_changed.connect(_on_viewport_resized)
	lantern_node.draw.connect(_on_lantern_draw)
	mute_button.pressed.connect(_on_mute_pressed)
	mute_button.draw.connect(_on_mute_button_draw)

	_update_hud_labels()
	queue_redraw()
	lantern_node.queue_redraw()


func _on_viewport_resized() -> void:
	var new_size: Vector2 = get_viewport_rect().size
	if new_size.x <= 0.0 or new_size.y <= 0.0:
		return
	view_size = new_size
	_layout_sky()
	_rebuild_mountain_polygons()
	_setup_stars()
	lantern_pos.x = clampf(lantern_pos.x, 48.0, view_size.x - 48.0)
	lantern_pos.y = clampf(lantern_pos.y, 110.0, view_size.y - 96.0)


func _build_procedural_textures() -> void:
	# Twilight sky vertical gradient
	var sky_grad := Gradient.new()
	sky_grad.offsets = PackedFloat32Array([0.0, 0.52, 1.0])
	sky_grad.colors = PackedColorArray([COLOR_SKY_TOP, COLOR_SKY_MID, COLOR_SKY_HORIZON])
	sky_texture = GradientTexture2D.new()
	sky_texture.gradient = sky_grad
	sky_texture.width = 64
	sky_texture.height = 512
	sky_texture.fill = GradientTexture2D.FILL_LINEAR
	sky_texture.fill_from = Vector2(0.5, 0.0)
	sky_texture.fill_to = Vector2(0.5, 1.0)

	# Smooth radial glow texture (white core -> transparent edge for clean tinting)
	var radial_grad := Gradient.new()
	radial_grad.offsets = PackedFloat32Array([0.0, 0.35, 0.72, 1.0])
	radial_grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.55),
		Color(1.0, 1.0, 1.0, 0.14),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	glow_texture = GradientTexture2D.new()
	glow_texture.gradient = radial_grad
	glow_texture.width = 128
	glow_texture.height = 128
	glow_texture.fill = GradientTexture2D.FILL_RADIAL
	glow_texture.fill_from = Vector2(0.5, 0.5)
	glow_texture.fill_to = Vector2(0.5, 0.0)

	# Soft radial dot for CPUParticles2D embers
	var ember_grad := Gradient.new()
	ember_grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	ember_grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.6),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	ember_texture = GradientTexture2D.new()
	ember_texture.gradient = ember_grad
	ember_texture.width = 24
	ember_texture.height = 24
	ember_texture.fill = GradientTexture2D.FILL_RADIAL
	ember_texture.fill_from = Vector2(0.5, 0.5)
	ember_texture.fill_to = Vector2(0.5, 0.0)


func _build_lantern_geometry() -> void:
	lantern_body_outer = _make_lantern_contour(21.0, 27.0)
	lantern_body_inner = _make_lantern_contour(14.5, 20.5)


func _make_lantern_contour(rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var segments: int = 24
	for i in range(segments):
		var angle: float = TAU * float(i) / float(segments)
		var sin_a: float = sin(angle)
		var cos_a: float = cos(angle)
		# Gently taper the bottom narrower than the rounded upper lantern dome
		var taper: float = lerpf(0.76, 1.06, clampf((-sin_a + 1.0) * 0.5, 0.0, 1.0))
		pts.append(Vector2(cos_a * rx * taper, sin_a * ry))
	return pts


func _setup_sky() -> void:
	sky_sprite.texture = sky_texture
	sky_sprite.centered = false
	_layout_sky()


func _layout_sky() -> void:
	if sky_texture == null:
		return
	var margin: float = 48.0
	sky_sprite.position = Vector2(-margin, -margin)
	sky_sprite.scale = Vector2(
		(view_size.x + margin * 2.0) / float(sky_texture.width),
		(view_size.y + margin * 2.0) / float(sky_texture.height)
	)


func _setup_mountains() -> void:
	mountains_far.color = Color(0.165, 0.224, 0.333, 0.74)
	mountains_mid.color = Color(0.114, 0.157, 0.243, 0.88)
	mountains_near.color = Color(0.067, 0.094, 0.153, 0.96)
	_rebuild_mountain_polygons()


func _rebuild_mountain_polygons() -> void:
	mountains_far.polygon = _create_mountain_polygon(
		view_size.y * 0.73, 74.0, 0.4, 1.8, 3.1
	)
	mountains_mid.polygon = _create_mountain_polygon(
		view_size.y * 0.81, 62.0, 1.9, 0.6, 4.4
	)
	mountains_near.polygon = _create_mountain_polygon(
		view_size.y * 0.89, 48.0, 3.5, 2.7, 0.9
	)


func _create_mountain_polygon(
	base_y: float,
	amp: float,
	phase1: float,
	phase2: float,
	phase3: float
) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var total_width: float = MOUNTAIN_PERIOD * 3.0
	var step: float = 24.0
	var count: int = int(total_width / step) + 1
	var bottom_y: float = view_size.y + 140.0

	pts.append(Vector2(0.0, bottom_y))
	for i in range(count):
		var x: float = float(i) * step
		var t: float = TAU * x / MOUNTAIN_PERIOD
		var ridge: float = (
			sin(t + phase1) * 0.50
			+ sin(t * 2.0 + phase2) * 0.28
			+ sin(t * 3.0 + phase3) * 0.15
			+ sin(t * 5.0 + phase1 * 1.7) * 0.07
		)
		pts.append(Vector2(x, base_y - ridge * amp))
	pts.append(Vector2(total_width, bottom_y))
	return pts


func _setup_embers() -> void:
	ember_particles.texture = ember_texture
	ember_particles.emitting = true
	ember_particles.amount = 28
	ember_particles.lifetime = 1.35
	ember_particles.lifetime_randomness = 0.35
	ember_particles.local_coords = false
	ember_particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	ember_particles.emission_sphere_radius = 9.0
	ember_particles.direction = Vector2(0.0, 1.0)
	ember_particles.spread = 26.0
	ember_particles.gravity = Vector2(0.0, 72.0)
	ember_particles.initial_velocity_min = 24.0
	ember_particles.initial_velocity_max = 62.0
	ember_particles.damping_min = 6.0
	ember_particles.damping_max = 16.0
	ember_particles.scale_amount_min = 0.22
	ember_particles.scale_amount_max = 0.52

	var size_curve := Curve.new()
	size_curve.add_point(Vector2(0.0, 0.85))
	size_curve.add_point(Vector2(0.3, 1.0))
	size_curve.add_point(Vector2(1.0, 0.0))
	ember_particles.scale_amount_curve = size_curve

	var ember_grad := Gradient.new()
	ember_grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	ember_grad.colors = PackedColorArray([
		Color(COLOR_EMBER.r, COLOR_EMBER.g, COLOR_EMBER.b, 0.95),
		Color(0.957, 0.635, 0.380, 0.62),
		Color(0.878, 0.478, 0.373, 0.0),
	])
	ember_particles.color_ramp = ember_grad


func _setup_stars() -> void:
	stars.clear()
	for _i in range(42):
		var norm_y: float = randf_range(0.02, 0.56)
		stars.append({
			"pos": Vector2(randf_range(16.0, view_size.x - 16.0), norm_y * view_size.y),
			"radius": randf_range(0.9, 2.1),
			"phase": randf_range(0.0, TAU),
			"speed": randf_range(1.2, 3.1),
			"base_alpha": lerpf(0.75, 0.14, norm_y / 0.56),
		})


func _setup_wind_wisps() -> void:
	wind_wisps.clear()
	for _i in range(9):
		wind_wisps.append({
			"pos": Vector2(randf_range(0.0, view_size.x), randf_range(80.0, view_size.y - 140.0)),
			"length": randf_range(75.0, 155.0),
			"phase": randf_range(0.0, TAU),
			"speed_mult": randf_range(0.75, 1.35),
			"alpha": randf_range(0.08, 0.18),
		})


func _setup_hud() -> void:
	var serif_font := SystemFont.new()
	serif_font.font_names = PackedStringArray([
		"Georgia",
		"Noto Serif",
		"Droid Serif",
		"Times New Roman",
		"DejaVu Serif",
		"serif",
	])

	var shadow_color := Color(0.04, 0.06, 0.11, 0.55)

	_style_label(title_label, serif_font, 60, COLOR_TEXT_MAIN, shadow_color)
	_style_label(prompt_label, serif_font, 22, COLOR_TEXT_SUB, shadow_color)
	_style_label(score_label, serif_font, 40, COLOR_TEXT_MAIN, shadow_color)
	_style_label(multiplier_label, serif_font, 23, COLOR_EMBER, shadow_color)
	_style_label(end_title_label, serif_font, 44, COLOR_TEXT_MAIN, shadow_color)
	_style_label(end_score_label, serif_font, 26, COLOR_TEXT_SUB, shadow_color)
	_style_label(restart_label, serif_font, 22, COLOR_EMBER, shadow_color)

	score_label.modulate.a = 0.0
	multiplier_label.modulate.a = 0.0
	title_overlay.visible = true
	title_overlay.modulate.a = 1.0
	game_over_overlay.visible = false
	game_over_overlay.modulate.a = 0.0


func _style_label(
	label: Label,
	font: Font,
	font_size: int,
	text_color: Color,
	shadow_color: Color
) -> void:
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", text_color)
	label.add_theme_color_override("font_shadow_color", shadow_color)
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 2)


func _setup_audio() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = AUDIO_MIX_RATE
	gen.buffer_length = 0.14
	chime_player.stream = gen
	chime_player.volume_db = -3.0
	chime_player.play()
	chime_playback = chime_player.get_stream_playback() as AudioStreamGeneratorPlayback


func _ensure_audio_started() -> void:
	if not chime_player.playing:
		chime_player.play()
	if chime_playback == null:
		chime_playback = chime_player.get_stream_playback() as AudioStreamGeneratorPlayback


func _on_mute_pressed() -> void:
	is_muted = not is_muted
	if is_muted:
		active_voices.clear()
	else:
		_ensure_audio_started()
		_play_pentatonic_chime(0)
	mute_button.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_ensure_audio_started()
			pointer_pos = mb.position
			if state == GameState.TITLE:
				is_dragging = true
				_start_run()
			elif state == GameState.PLAYING:
				is_dragging = true
			elif state == GameState.GAME_OVER and restart_lockout <= 0.0:
				is_dragging = true
				_start_run()
		else:
			is_dragging = false
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if is_dragging:
			pointer_pos = mm.position


func _start_run() -> void:
	var from_game_over: bool = (state == GameState.GAME_OVER)
	state = GameState.PLAYING
	run_time = 0.0
	scroll_speed = base_scroll_speed
	score_float = 0.0
	score = 0
	multiplier = 1
	multiplier_pop = 0.0
	chime_step = 0
	shake_strength = 0.0
	camera.offset = Vector2.ZERO
	lantern_dim = 1.0

	branches.clear()
	fireflies.clear()
	effects.clear()
	spawn_distance_accum = 0.0
	next_spawn_distance = 170.0
	last_branch_side = 1 if randf() > 0.5 else -1

	if from_game_over or not is_dragging:
		lantern_pos = Vector2(view_size.x * 0.5, view_size.y * 0.66)
		lantern_vel = Vector2.ZERO
		lantern_tilt = 0.0
		lantern_node.position = lantern_pos
		lantern_node.rotation = 0.0
		ember_particles.position = lantern_pos + Vector2(0.0, 24.0)
		ember_particles.restart()
	ember_particles.emitting = true

	_update_hud_labels()
	_fade_to_playing_ui()


func _fade_to_playing_ui() -> void:
	overlay_seq += 1
	var seq: int = overlay_seq

	if title_tween != null and title_tween.is_valid():
		title_tween.kill()
	if game_over_tween != null and game_over_tween.is_valid():
		game_over_tween.kill()

	var hud_tween := create_tween().set_parallel(true)
	hud_tween.tween_property(score_label, "modulate:a", 1.0, 0.38).set_trans(Tween.TRANS_SINE)
	hud_tween.tween_property(multiplier_label, "modulate:a", 1.0, 0.38).set_trans(Tween.TRANS_SINE)

	if title_overlay.visible:
		_fade_out_title(seq)

	if game_over_overlay.visible:
		_fade_out_game_over(seq)


func _fade_out_title(seq: int) -> void:
	title_tween = create_tween()
	title_tween.tween_property(title_overlay, "modulate:a", 0.0, 0.42).set_trans(Tween.TRANS_SINE)
	await title_tween.finished
	if overlay_seq == seq and state == GameState.PLAYING:
		title_overlay.visible = false


func _fade_out_game_over(seq: int) -> void:
	game_over_tween = create_tween()
	game_over_tween.tween_property(game_over_overlay, "modulate:a", 0.0, 0.22).set_trans(Tween.TRANS_SINE)
	await game_over_tween.finished
	if overlay_seq == seq and state == GameState.PLAYING:
		game_over_overlay.visible = false


func _trigger_game_over() -> void:
	if state != GameState.PLAYING:
		return
	state = GameState.GAME_OVER
	is_dragging = false
	restart_lockout = 0.26
	shake_strength = 13.5
	best_score = maxi(best_score, score)
	lantern_dim = 0.58
	lantern_vel = Vector2(-lantern_vel.x * 0.3, 45.0)
	ember_particles.emitting = false

	_spawn_impact_burst(lantern_pos)
	_play_collision_tone()

	end_score_label.text = "Score %d   ·   Best %d" % [score, best_score]

	overlay_seq += 1
	if game_over_tween != null and game_over_tween.is_valid():
		game_over_tween.kill()
	game_over_overlay.visible = true
	game_over_overlay.modulate.a = 0.0
	game_over_tween = create_tween()
	game_over_tween.tween_property(game_over_overlay, "modulate:a", 1.0, 0.32).set_trans(Tween.TRANS_SINE)


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	world_time += dt

	# Safety guard in case pointer release occurred over UI controls
	if is_dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		is_dragging = false

	if restart_lockout > 0.0:
		restart_lockout = maxf(0.0, restart_lockout - dt)

	# Gentle shifting twilight breeze
	wind_x = sin(world_time * 0.42) * 86.0 + sin(world_time * 1.13 + 1.4) * 38.0

	# Soft organic candle flicker
	lantern_flicker = (
		0.935
		+ 0.042 * sin(world_time * 8.7)
		+ 0.023 * sin(world_time * 17.3 + 0.9)
	)

	if state == GameState.TITLE:
		_update_title_state(dt)
	elif state == GameState.PLAYING:
		_update_playing_state(dt)
	else:
		_update_game_over_state(dt)

	_update_parallax_mountains(dt)
	_update_wind_wisps(dt)
	_update_effects(dt)
	_update_camera_shake(dt)
	_sync_lantern_visuals(dt)
	_fill_audio_buffer()

	queue_redraw()
	lantern_node.queue_redraw()


func _update_title_state(dt: float) -> void:
	var idle_target := Vector2(
		view_size.x * 0.5 + sin(world_time * 0.72) * 34.0,
		view_size.y * 0.62 + sin(world_time * 1.35) * 16.0
	)
	var diff: Vector2 = idle_target - lantern_pos
	var accel: Vector2 = diff * 18.0 - lantern_vel * 6.5
	lantern_vel += accel * dt
	lantern_pos += lantern_vel * dt

	# Gentle pulse on the title prompt
	prompt_label.modulate.a = 0.58 + 0.36 * (0.5 + 0.5 * sin(world_time * 2.4))

	# Drift ambient fireflies on the live title screen
	for f in fireflies:
		f["base_y"] += 26.0 * dt
		if f["base_y"] > view_size.y + 40.0:
			f["base_y"] = -30.0
			f["base_x"] = randf_range(50.0, view_size.x - 50.0)


func _update_playing_state(dt: float) -> void:
	run_time += dt
	var difficulty: float = clampf(run_time / 75.0, 0.0, 1.0)
	scroll_speed = lerpf(base_scroll_speed, max_scroll_speed, difficulty)

	# Spring-damped one-handed steering with thumb offset & wind drift
	if is_dragging:
		var target := Vector2(
			clampf(pointer_pos.x, 42.0, view_size.x - 42.0),
			clampf(pointer_pos.y + finger_offset_y, 96.0, view_size.y - 84.0)
		)
		var diff: Vector2 = target - lantern_pos
		var spring_accel: Vector2 = diff * spring_stiffness - lantern_vel * spring_damping
		var wind_accel := Vector2(wind_x * 1.35, 0.0)
		lantern_vel += (spring_accel + wind_accel) * dt
	else:
		# Serene buoyant float when finger is lifted
		var rest_y: float = view_size.y * 0.65
		var buoyancy_y: float = clampf((rest_y - lantern_pos.y) * 4.5, -180.0, 180.0)
		lantern_vel += Vector2(wind_x * 1.15, buoyancy_y) * dt
		lantern_vel *= exp(-3.4 * dt)

	if lantern_vel.length() > max_lantern_speed:
		lantern_vel = lantern_vel.normalized() * max_lantern_speed

	lantern_pos += lantern_vel * dt

	# Soft viewport boundary cushion
	var min_x: float = 36.0
	var max_x: float = view_size.x - 36.0
	var min_y: float = 84.0
	var max_y: float = view_size.y - 72.0
	if lantern_pos.x < min_x:
		lantern_pos.x = min_x
		lantern_vel.x = maxf(0.0, lantern_vel.x)
	elif lantern_pos.x > max_x:
		lantern_pos.x = max_x
		lantern_vel.x = minf(0.0, lantern_vel.x)
	if lantern_pos.y < min_y:
		lantern_pos.y = min_y
		lantern_vel.y = maxf(0.0, lantern_vel.y)
	elif lantern_pos.y > max_y:
		lantern_pos.y = max_y
		lantern_vel.y = minf(0.0, lantern_vel.y)

	# Continuous ascent score scaled by multiplier
	score_float += (scroll_speed * 0.042) * float(multiplier) * dt
	var new_score: int = int(score_float)
	if new_score != score:
		score = new_score
		_update_hud_labels()

	if multiplier_pop > 0.0:
		multiplier_pop = maxf(0.0, multiplier_pop - dt * 3.8)
		var pop_scale: float = 1.0 + multiplier_pop * 0.34
		multiplier_label.scale = Vector2(pop_scale, pop_scale)
	else:
		multiplier_label.scale = Vector2.ONE

	# Spawn branches & fireflies based on vertical travel distance
	var step_y: float = scroll_speed * dt
	spawn_distance_accum += step_y
	if spawn_distance_accum >= next_spawn_distance:
		spawn_distance_accum = 0.0
		_spawn_wave(difficulty)
		next_spawn_distance = lerpf(315.0, 225.0, difficulty) + randf_range(-24.0, 28.0)

	# Scroll branches & test forgiving collisions
	var i: int = branches.size() - 1
	while i >= 0:
		var b: Dictionary = branches[i]
		b["y"] += step_y
		if _check_branch_collision(b):
			_trigger_game_over()
			return
		if b["y"] > view_size.y + 180.0:
			branches.remove_at(i)
		i -= 1

	# Scroll fireflies & test pickup
	var j: int = fireflies.size() - 1
	while j >= 0:
		var f: Dictionary = fireflies[j]
		f["base_y"] += step_y * 0.92
		var f_pos: Vector2 = _get_firefly_pos(f)
		if f_pos.distance_to(lantern_pos) <= firefly_pickup_radius:
			_collect_firefly(f_pos)
			fireflies.remove_at(j)
		elif f["base_y"] > view_size.y + 90.0:
			fireflies.remove_at(j)
		j -= 1


func _update_game_over_state(dt: float) -> void:
	lantern_vel *= exp(-3.2 * dt)
	lantern_vel.y += 18.0 * dt
	lantern_pos += lantern_vel * dt
	lantern_pos.y = minf(lantern_pos.y, view_size.y - 72.0)

	# Gently slow world drift
	scroll_speed = lerpf(scroll_speed, 22.0, dt * 3.5)
	for b in branches:
		b["y"] += scroll_speed * dt
	for f in fireflies:
		f["base_y"] += scroll_speed * dt

	restart_label.modulate.a = 0.62 + 0.34 * (0.5 + 0.5 * sin(world_time * 3.0))


func _update_parallax_mountains(dt: float) -> void:
	var flow_mult: float = 1.0 if state == GameState.PLAYING else 0.45
	var wind_push: float = wind_x * 0.08
	mountain_scroll_far += (10.0 + wind_push * 0.35) * flow_mult * dt
	mountain_scroll_mid += (22.0 + wind_push * 0.65) * flow_mult * dt
	mountain_scroll_near += (39.0 + wind_push) * flow_mult * dt

	var lantern_offset: float = (lantern_pos.x - view_size.x * 0.5)
	mountains_far.position.x = -fposmod(mountain_scroll_far + lantern_offset * 0.04, MOUNTAIN_PERIOD)
	mountains_mid.position.x = -fposmod(mountain_scroll_mid + lantern_offset * 0.09, MOUNTAIN_PERIOD)
	mountains_near.position.x = -fposmod(mountain_scroll_near + lantern_offset * 0.16, MOUNTAIN_PERIOD)


func _update_wind_wisps(dt: float) -> void:
	var vertical_drift: float = (scroll_speed * 0.24) if state == GameState.PLAYING else 20.0
	for w in wind_wisps:
		var pos: Vector2 = w["pos"]
		pos.x += (wind_x * 1.45 + 32.0) * float(w["speed_mult"]) * dt
		pos.y += vertical_drift * float(w["speed_mult"]) * dt
		if pos.x > view_size.x + 180.0:
			pos.x = -180.0
			pos.y = randf_range(60.0, view_size.y - 120.0)
		elif pos.x < -180.0:
			pos.x = view_size.x + 180.0
			pos.y = randf_range(60.0, view_size.y - 120.0)
		if pos.y > view_size.y + 80.0:
			pos.y = -60.0
			pos.x = randf_range(0.0, view_size.x)
		w["pos"] = pos


func _update_effects(dt: float) -> void:
	var i: int = effects.size() - 1
	while i >= 0:
		var e: Dictionary = effects[i]
		e["age"] += dt
		if e["age"] >= e["duration"]:
			effects.remove_at(i)
		i -= 1


func _update_camera_shake(dt: float) -> void:
	if shake_strength > 0.1:
		camera.offset = Vector2(
			randf_range(-shake_strength, shake_strength),
			randf_range(-shake_strength, shake_strength)
		)
		shake_strength = lerpf(shake_strength, 0.0, clampf(dt * 11.0, 0.0, 1.0))
	else:
		shake_strength = 0.0
		camera.offset = Vector2.ZERO


func _sync_lantern_visuals(dt: float) -> void:
	var idle_sway: float = sin(world_time * 2.15) * 0.075
	var velocity_tilt: float = clampf(lantern_vel.x * 0.00052, -0.32, 0.32)
	var target_tilt: float = idle_sway + velocity_tilt
	lantern_tilt = lerpf(lantern_tilt, target_tilt, clampf(dt * 9.0, 0.0, 1.0))

	lantern_node.position = lantern_pos
	lantern_node.rotation = lantern_tilt

	var bottom_offset := Vector2(0.0, 24.0).rotated(lantern_tilt)
	ember_particles.position = lantern_pos + bottom_offset
	ember_particles.gravity = Vector2(wind_x * 1.1, 72.0 + (scroll_speed * 0.25 if state == GameState.PLAYING else 0.0))


func _spawn_ambient_fireflies() -> void:
	fireflies.clear()
	for _i in range(6):
		fireflies.append({
			"base_x": randf_range(70.0, view_size.x - 70.0),
			"base_y": randf_range(120.0, view_size.y - 220.0),
			"phase": randf_range(0.0, TAU),
			"bob_x": randf_range(16.0, 32.0),
			"bob_y": randf_range(8.0, 18.0),
			"speed": randf_range(1.5, 2.5),
		})


func _spawn_wave(difficulty: float) -> void:
	var spawn_y: float = -110.0
	var gap_width: float = lerpf(248.0, 184.0, difficulty)
	var dual_chance: float = lerpf(0.24, 0.56, difficulty)

	if randf() < dual_chance and view_size.x > gap_width + 160.0:
		# Paired branches from both edges leaving a guaranteed navigable corridor
		var min_gap_center: float = 110.0 + gap_width * 0.5
		var max_gap_center: float = view_size.x - 110.0 - gap_width * 0.5
		var gap_center: float = randf_range(min_gap_center, max_gap_center)
		var left_len: float = maxf(95.0, gap_center - gap_width * 0.5)
		var right_len: float = maxf(95.0, view_size.x - (gap_center + gap_width * 0.5))

		branches.append(_make_branch(-1, spawn_y, left_len))
		branches.append(_make_branch(1, spawn_y + randf_range(-28.0, 28.0), right_len))

		if randf() < 0.85:
			_spawn_firefly_at(
				gap_center + randf_range(-gap_width * 0.2, gap_width * 0.2),
				spawn_y + randf_range(-20.0, 48.0)
			)
	else:
		# Single sweeping branch alternating sides mostly, with natural variation
		var side: int = -last_branch_side if randf() < 0.78 else last_branch_side
		last_branch_side = side
		var max_len: float = clampf(view_size.x - gap_width - 52.0, 220.0, view_size.x * 0.68)
		var min_len: float = clampf(view_size.x * 0.34, 160.0, max_len - 20.0)
		var branch_len: float = randf_range(min_len, max_len)
		branches.append(_make_branch(side, spawn_y, branch_len))

		# Place a firefly in the open lane beside or just below the branch
		if randf() < 0.88:
			var open_x: float
			if side < 0:
				open_x = randf_range(branch_len + 58.0, view_size.x - 64.0)
			else:
				open_x = randf_range(64.0, view_size.x - branch_len - 58.0)
			_spawn_firefly_at(open_x, spawn_y + randf_range(-34.0, 56.0))


func _make_branch(side: int, y_pos: float, length: float) -> Dictionary:
	# side == -1 grows from left edge rightward; side == 1 grows from right edge leftward
	var start_x: float = -34.0 if side < 0 else (view_size.x + 34.0)
	var dir: float = 1.0 if side < 0 else -1.0
	var total_len: float = length + 34.0
	var bend: float = randf_range(-26.0, 34.0)
	var mid_bend: float = randf_range(-18.0, 22.0)

	var spine: Array[Vector2] = []
	var radii: Array[float] = []
	var steps: int = 5
	var base_radius: float = randf_range(26.0, 35.0)
	var tip_radius: float = randf_range(7.0, 10.5)

	for s in range(steps + 1):
		var t: float = float(s) / float(steps)
		var px: float = start_x + dir * total_len * t
		var py: float = sin(t * PI) * mid_bend + (t * t) * bend
		spine.append(Vector2(px, py))
		radii.append(lerpf(base_radius, tip_radius, pow(t, 0.85)))

	# Build tapered silhouette polygon & top twilight rim curve (local to branch y)
	var upper_pts := PackedVector2Array()
	var lower_pts := PackedVector2Array()
	for s in range(steps + 1):
		var p: Vector2 = spine[s]
		var tangent: Vector2
		if s == 0:
			tangent = (spine[1] - spine[0]).normalized()
		elif s == steps:
			tangent = (spine[steps] - spine[steps - 1]).normalized()
		else:
			tangent = (spine[s + 1] - spine[s - 1]).normalized()
		var normal := Vector2(-tangent.y, tangent.x)
		if normal.y > 0.0:
			normal = -normal
		var r: float = radii[s]
		upper_pts.append(p + normal * r)
		lower_pts.append(p - normal * r)

	var poly := PackedVector2Array()
	for pt in upper_pts:
		poly.append(pt)
	for k in range(lower_pts.size() - 1, -1, -1):
		poly.append(lower_pts[k])

	# Decorative twigs & leaf tufts (non-colliding for forgiving feel)
	var twigs: Array[Dictionary] = []
	for t_idx in range(2):
		var anchor_idx: int = 1 + t_idx * 2
		if anchor_idx < spine.size() - 1:
			var origin: Vector2 = spine[anchor_idx]
			var up_sign: float = -1.0 if ((t_idx + (0 if side < 0 else 1)) % 2 == 0) else 1.0
			var twig_end: Vector2 = origin + Vector2(
				dir * randf_range(34.0, 62.0),
				up_sign * randf_range(26.0, 52.0)
			)
			twigs.append({
				"a": origin,
				"b": twig_end,
				"width": randf_range(4.2, 6.4),
				"leaf_r": randf_range(9.0, 14.0),
			})

	return {
		"y": y_pos,
		"spine": spine,
		"radii": radii,
		"poly": poly,
		"rim": upper_pts,
		"twigs": twigs,
	}


func _spawn_firefly_at(x_pos: float, y_pos: float) -> void:
	fireflies.append({
		"base_x": clampf(x_pos, 56.0, view_size.x - 56.0),
		"base_y": y_pos,
		"phase": randf_range(0.0, TAU),
		"bob_x": randf_range(14.0, 26.0),
		"bob_y": randf_range(8.0, 16.0),
		"speed": randf_range(2.0, 3.1),
	})


func _get_firefly_pos(f: Dictionary) -> Vector2:
	var t: float = world_time * float(f["speed"]) + float(f["phase"])
	return Vector2(
		float(f["base_x"]) + sin(t) * float(f["bob_x"]),
		float(f["base_y"]) + cos(t * 1.35) * float(f["bob_y"])
	)


func _check_branch_collision(branch: Dictionary) -> bool:
	var by: float = float(branch["y"])
	# Quick vertical bounding reject
	if absf(lantern_pos.y - by) > 125.0:
		return false

	var spine: Array[Vector2] = branch["spine"]
	var radii: Array[float] = branch["radii"]
	# Test inner segments with slightly forgiving radius scaling (0.68x visual thickness)
	var seg_count: int = spine.size() - 1
	for s in range(seg_count):
		var a: Vector2 = spine[s] + Vector2(0.0, by)
		var b: Vector2 = spine[s + 1] + Vector2(0.0, by)
		# Pull the very tip slightly inward so grazing branch ends is forgiving
		if s == seg_count - 1:
			b = a.lerp(b, 0.86)
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(lantern_pos, a, b)
		var seg_len_sq: float = a.distance_squared_to(b)
		var t: float = 0.0
		if seg_len_sq > 0.001:
			t = clampf((closest - a).dot(b - a) / seg_len_sq, 0.0, 1.0)
		var local_r: float = lerpf(radii[s], radii[s + 1], t) * 0.68
		if lantern_pos.distance_to(closest) < lantern_collision_radius + local_r:
			return true
	return false


func _collect_firefly(pos: Vector2) -> void:
	multiplier = mini(multiplier + 1, 12)
	score_float += 25.0 * float(multiplier)
	score = int(score_float)
	multiplier_pop = 1.0
	_update_hud_labels()

	_play_pentatonic_chime(chime_step)
	chime_step = (chime_step + 1) % PENTATONIC_HZ.size()

	# Pickup expanding ripple & sparkle ring
	effects.append({
		"type": "ring",
		"pos": pos,
		"age": 0.0,
		"duration": 0.48,
		"max_radius": 58.0,
		"color": COLOR_EMBER,
	})
	for k in range(6):
		var angle: float = TAU * float(k) / 6.0 + randf_range(-0.25, 0.25)
		effects.append({
			"type": "spark",
			"pos": pos,
			"vel": Vector2.from_angle(angle) * randf_range(55.0, 120.0),
			"age": 0.0,
			"duration": randf_range(0.32, 0.52),
			"color": COLOR_EMBER,
		})


func _spawn_impact_burst(pos: Vector2) -> void:
	effects.append({
		"type": "ring",
		"pos": pos,
		"age": 0.0,
		"duration": 0.42,
		"max_radius": 78.0,
		"color": Color("#F4A261"),
	})
	for k in range(12):
		var angle: float = TAU * float(k) / 12.0 + randf_range(-0.2, 0.2)
		effects.append({
			"type": "spark",
			"pos": pos,
			"vel": Vector2.from_angle(angle) * randf_range(70.0, 190.0),
			"age": 0.0,
			"duration": randf_range(0.38, 0.68),
			"color": COLOR_EMBER if k % 2 == 0 else Color("#F4A261"),
		})


func _update_hud_labels() -> void:
	score_label.text = str(score)
	multiplier_label.text = "x%d" % multiplier
	if multiplier >= 4:
		multiplier_label.add_theme_color_override("font_color", Color("#FFE082"))
	else:
		multiplier_label.add_theme_color_override("font_color", COLOR_EMBER)


# --- Procedural Pentatonic Audio ---

func _play_pentatonic_chime(step_index: int) -> void:
	if is_muted:
		return
	_ensure_audio_started()
	var idx: int = clampi(step_index, 0, PENTATONIC_HZ.size() - 1)
	var freq: float = float(PENTATONIC_HZ[idx])
	active_voices.append({
		"freq": freq,
		"freq_end": freq,
		"phase": 0.0,
		"phase2": 0.0,
		"harmonic_ratio": 2.0,
		"harmonic_gain": 0.24,
		"age": 0.0,
		"duration": 0.92,
		"decay": 4.4,
		"amp": 0.24,
	})
	# Subtle airy shimmer harmonic a fifth / octave up on higher streaks
	if multiplier >= 3:
		var shimmer_freq: float = freq * 1.5
		active_voices.append({
			"freq": shimmer_freq,
			"freq_end": shimmer_freq,
			"phase": 0.0,
			"phase2": 0.0,
			"harmonic_ratio": 2.0,
			"harmonic_gain": 0.12,
			"age": 0.0,
			"duration": 0.55,
			"decay": 6.4,
			"amp": 0.09,
		})
	# Keep polyphony bounded for clean, warm mixing
	while active_voices.size() > 8:
		active_voices.pop_front()


func _play_collision_tone() -> void:
	if is_muted:
		return
	_ensure_audio_started()
	active_voices.append({
		"freq": 148.0,
		"freq_end": 54.0,
		"phase": 0.0,
		"phase2": 0.0,
		"harmonic_ratio": 1.5,
		"harmonic_gain": 0.18,
		"age": 0.0,
		"duration": 0.24,
		"decay": 12.5,
		"amp": 0.26,
	})


func _fill_audio_buffer() -> void:
	if chime_playback == null:
		return
	var frames_available: int = chime_playback.get_frames_available()
	if frames_available <= 0:
		return

	if is_muted or active_voices.is_empty():
		var silent := PackedVector2Array()
		silent.resize(frames_available)
		chime_playback.push_buffer(silent)
		if is_muted:
			active_voices.clear()
		return

	var inv_rate: float = 1.0 / AUDIO_MIX_RATE
	var buf := PackedVector2Array()
	buf.resize(frames_available)

	for i in range(frames_available):
		var mix: float = 0.0
		for v in active_voices:
			var age: float = float(v["age"])
			var dur: float = float(v["duration"])
			if age < dur:
				var attack: float = minf(age / 0.01, 1.0)
				var decay: float = float(v["decay"])
				var env1: float = attack * exp(-age * decay)
				var env2: float = attack * exp(-age * decay * 1.9)
				var t_norm: float = clampf(age / dur, 0.0, 1.0)
				var cur_freq: float = lerpf(float(v["freq"]), float(v["freq_end"]), t_norm)
				var p1: float = float(v["phase"])
				var p2: float = float(v["phase2"])
				var s: float = sin(p1) * env1 + sin(p2) * env2 * float(v["harmonic_gain"])
				mix += s * float(v["amp"])
				v["phase"] = fmod(p1 + TAU * cur_freq * inv_rate, TAU)
				v["phase2"] = fmod(p2 + TAU * cur_freq * float(v["harmonic_ratio"]) * inv_rate, TAU)
				v["age"] = age + inv_rate
		mix = clampf(mix, -0.82, 0.82)
		buf[i] = Vector2(mix, mix)

	chime_playback.push_buffer(buf)

	var v_idx: int = active_voices.size() - 1
	while v_idx >= 0:
		if float(active_voices[v_idx]["age"]) >= float(active_voices[v_idx]["duration"]):
			active_voices.remove_at(v_idx)
		v_idx -= 1


# --- Procedural Drawing ---

func _draw() -> void:
	_draw_stars()
	_draw_wind_wisps()
	_draw_branches()
	_draw_fireflies()
	_draw_effects()


func _draw_stars() -> void:
	for s in stars:
		var twinkle: float = 0.55 + 0.45 * sin(world_time * float(s["speed"]) + float(s["phase"]))
		var col := Color(1.0, 0.97, 0.88, float(s["base_alpha"]) * twinkle)
		draw_circle(s["pos"], float(s["radius"]), col)


func _draw_wind_wisps() -> void:
	for w in wind_wisps:
		var base_pos: Vector2 = w["pos"]
		var wisp_len: float = float(w["length"])
		var phase: float = float(w["phase"])
		var pts := PackedVector2Array()
		var segments: int = 8
		for k in range(segments + 1):
			var t: float = float(k) / float(segments)
			var wx: float = base_pos.x + (t - 0.5) * wisp_len
			var wy: float = base_pos.y + sin(t * PI * 2.0 + world_time * 2.0 + phase) * 7.0
			pts.append(Vector2(wx, wy))
		var col := Color(0.96, 0.91, 0.78, float(w["alpha"]))
		draw_polyline(pts, col, 1.6, true)


func _draw_branches() -> void:
	for b in branches:
		var offset := Vector2(0.0, float(b["y"]))
		var poly: PackedVector2Array = b["poly"]
		var shifted_poly := PackedVector2Array()
		shifted_poly.resize(poly.size())
		for i in range(poly.size()):
			shifted_poly[i] = poly[i] + offset
		draw_colored_polygon(shifted_poly, COLOR_BRANCH_FILL)

		# Subtle dusk rim highlight along the top edge of the branch
		var rim: PackedVector2Array = b["rim"]
		var shifted_rim := PackedVector2Array()
		shifted_rim.resize(rim.size())
		for i in range(rim.size()):
			shifted_rim[i] = rim[i] + offset
		draw_polyline(shifted_rim, COLOR_BRANCH_RIM, 2.0, true)

		# Decorative offshoot twigs & leaf silhouettes
		var twigs: Array = b["twigs"]
		for twig in twigs:
			var a: Vector2 = twig["a"] + offset
			var end_pt: Vector2 = twig["b"] + offset
			draw_line(a, end_pt, COLOR_BRANCH_FILL, float(twig["width"]), true)
			var leaf_r: float = float(twig["leaf_r"])
			draw_circle(end_pt, leaf_r, COLOR_BRANCH_FILL)
			draw_circle(end_pt + Vector2(-leaf_r * 0.6, -leaf_r * 0.45), leaf_r * 0.72, COLOR_BRANCH_FILL)


func _draw_fireflies() -> void:
	for f in fireflies:
		var pos: Vector2 = _get_firefly_pos(f)
		var pulse: float = 0.72 + 0.28 * sin(world_time * 5.2 + float(f["phase"]))
		var halo_r: float = 28.0 * (0.9 + 0.14 * pulse)
		if glow_texture != null:
			var halo_rect := Rect2(pos - Vector2(halo_r, halo_r), Vector2(halo_r * 2.0, halo_r * 2.0))
			draw_texture_rect(glow_texture, halo_rect, false, Color(0.95, 0.96, 0.56, 0.42 * pulse))
		draw_circle(pos, 6.0 * pulse, Color(1.0, 0.95, 0.69, 0.55))
		draw_circle(pos, 3.2, Color(1.0, 0.99, 0.88, 0.98))


func _draw_effects() -> void:
	for e in effects:
		var t: float = clampf(float(e["age"]) / float(e["duration"]), 0.0, 1.0)
		var col: Color = e["color"]
		var pos: Vector2 = e["pos"]
		if e["type"] == "ring":
			var radius: float = lerpf(10.0, float(e["max_radius"]), 1.0 - pow(1.0 - t, 2.0))
			var alpha: float = (1.0 - t) * 0.75
			draw_arc(pos, radius, 0.0, TAU, 28, Color(col.r, col.g, col.b, alpha), 2.2, true)
		elif e["type"] == "spark":
			var vel: Vector2 = e["vel"]
			var spark_pos: Vector2 = pos + vel * float(e["age"]) * (1.0 - 0.35 * t)
			var alpha: float = 1.0 - t
			var r: float = lerpf(3.4, 0.8, t)
			draw_circle(spark_pos, r, Color(col.r, col.g, col.b, alpha))


func _on_lantern_draw() -> void:
	var intensity: float = lantern_flicker * lantern_dim

	# Layered radial glow halos
	if glow_texture != null:
		var outer_r: float = 132.0 * (0.96 + 0.06 * lantern_flicker)
		lantern_node.draw_texture_rect(
			glow_texture,
			Rect2(Vector2(-outer_r, -outer_r), Vector2(outer_r * 2.0, outer_r * 2.0)),
			false,
			Color(0.95, 0.62, 0.32, 0.24 * intensity)
		)
		var mid_r: float = 74.0 * (0.97 + 0.05 * lantern_flicker)
		lantern_node.draw_texture_rect(
			glow_texture,
			Rect2(Vector2(-mid_r, -mid_r), Vector2(mid_r * 2.0, mid_r * 2.0)),
			false,
			Color(1.0, 0.82, 0.42, 0.38 * intensity)
		)
		var core_r: float = 38.0
		lantern_node.draw_texture_rect(
			glow_texture,
			Rect2(Vector2(-core_r, -core_r), Vector2(core_r * 2.0, core_r * 2.0)),
			false,
			Color(1.0, 0.95, 0.69, 0.62 * intensity)
		)

	# Hanging tassel beneath the lantern rim (sways gently in the wind)
	var tassel_sway: float = sin(world_time * 3.8) * 3.5 + clampf(wind_x * 0.04, -5.0, 5.0)
	lantern_node.draw_line(
		Vector2(0.0, 26.0),
		Vector2(tassel_sway, 39.0),
		Color(0.82, 0.45, 0.26, 0.85 * lantern_dim),
		2.0,
		true
	)

	# Outer warm translucent paper shell
	var outer_color := Color(0.93, 0.56, 0.28, 0.96).lerp(Color(0.45, 0.32, 0.26, 0.9), 1.0 - lantern_dim)
	lantern_node.draw_colored_polygon(lantern_body_outer, outer_color)

	# Inner glowing parchment layer
	var inner_color := Color(1.0, 0.88, 0.54, 0.92 * intensity)
	lantern_node.draw_colored_polygon(lantern_body_inner, inner_color)

	# Warm candle core near lower-center
	lantern_node.draw_circle(
		Vector2(0.0, 6.0),
		9.5 * (0.92 + 0.1 * lantern_flicker),
		Color(1.0, 0.98, 0.85, 0.92 * intensity)
	)

	# Delicate curved bamboo ribs
	var rib_color := Color(0.60, 0.30, 0.16, 0.38)
	var left_rib := PackedVector2Array([
		Vector2(-7.0, -24.0),
		Vector2(-11.5, -8.0),
		Vector2(-10.5, 9.0),
		Vector2(-6.0, 23.0),
	])
	var right_rib := PackedVector2Array([
		Vector2(7.0, -24.0),
		Vector2(11.5, -8.0),
		Vector2(10.5, 9.0),
		Vector2(6.0, 23.0),
	])
	lantern_node.draw_polyline(left_rib, rib_color, 1.3, true)
	lantern_node.draw_polyline(right_rib, rib_color, 1.3, true)

	# Soft outer rim outline
	var outline := PackedVector2Array(lantern_body_outer)
	outline.append(lantern_body_outer[0])
	lantern_node.draw_polyline(outline, Color(0.75, 0.39, 0.20, 0.55), 1.4, true)

	# Top & bottom lacquered caps + tiny bail loop
	var cap_color := Color("#231A18")
	lantern_node.draw_rect(Rect2(Vector2(-12.5, -28.0), Vector2(25.0, 4.5)), cap_color, true)
	lantern_node.draw_rect(Rect2(Vector2(-11.0, 23.5), Vector2(22.0, 4.5)), cap_color, true)
	lantern_node.draw_arc(Vector2(0.0, -28.5), 4.2, PI, TAU, 12, cap_color, 1.6, true)


func _on_mute_button_draw() -> void:
	var center: Vector2 = mute_button.size * 0.5
	var badge_alpha: float = 0.58 if (mute_button.is_hovered() or mute_button.button_pressed) else 0.42
	# Subtle translucent dusk badge
	mute_button.draw_circle(center, 23.0, Color(0.08, 0.11, 0.18, badge_alpha))
	mute_button.draw_arc(center, 23.0, 0.0, TAU, 28, Color(1.0, 0.96, 0.88, 0.28), 1.3, true)

	var icon_col := Color(COLOR_TEXT_MAIN.r, COLOR_TEXT_MAIN.g, COLOR_TEXT_MAIN.b, 0.52 if is_muted else 0.92)
	# Minimal speaker body polygon
	var speaker := PackedVector2Array([
		center + Vector2(-10.0, -4.0),
		center + Vector2(-4.5, -4.0),
		center + Vector2(1.5, -9.5),
		center + Vector2(1.5, 9.5),
		center + Vector2(-4.5, 4.0),
		center + Vector2(-10.0, 4.0),
	])
	mute_button.draw_colored_polygon(speaker, icon_col)

	if is_muted:
		# Crisp mute slash
		mute_button.draw_line(
			center + Vector2(5.5, -5.0),
			center + Vector2(12.5, 5.0),
			Color(0.95, 0.56, 0.42, 0.92),
			2.0,
			true
		)
		mute_button.draw_line(
			center + Vector2(12.5, -5.0),
			center + Vector2(5.5, 5.0),
			Color(0.95, 0.56, 0.42, 0.92),
			2.0,
			true
		)
	else:
		# Soft sound wave arcs
		mute_button.draw_arc(center + Vector2(2.0, 0.0), 6.2, -0.78, 0.78, 12, icon_col, 1.8, true)
		mute_button.draw_arc(center + Vector2(2.0, 0.0), 10.6, -0.82, 0.82, 14, Color(icon_col.r, icon_col.g, icon_col.b, 0.65), 1.6, true)
