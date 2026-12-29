extends Node3D
## Liora-Meadow（草原での魔法実験・独立版）
## 原則6徹底：通常画面には数値・ヒント・チュートリアル・名前札・誘導UIを一切表示しない。

const MeadowScene = preload("res://world/meadow_scene.gd")
const SpecimenVisual = preload("res://world/specimen_visual.gd")
const CircuitVisual = preload("res://world/circuit_visual.gd")
const FirstPerson = preload("res://player/first_person.gd")

var world: MeadowWorld = MeadowWorld.new()
var meadow: MeadowScene
var circuit_vis: CircuitVisual
var player: FirstPerson
var body_audio := preload("res://player/body_audio.gd").new()
var audio_output: AudioStreamPlayer
var visuals: Dictionary = {}   # uid -> SpecimenVisual

var flow = preload("res://simulation/hand_flow.gd").new()
var paused := false
var power_ratio := 0.55        # ホイール / [ ] で調整（非表示）
var focus := 0.55              # Q / E で調整（非表示）
var carrying_uid := -1
var draw_stroke: Array[Vector3] = []
var channeling := false
var drawing := false
var save_timer := 0.0

var hud_layer: CanvasLayer
var pause_panel: Panel
var dot: ColorRect

func _ready() -> void:
	_load_or_init()
	_apply_dev_cli_overrides()

	meadow = MeadowScene.new()
	add_child(meadow)
	circuit_vis = CircuitVisual.new()
	add_child(circuit_vis)
	player = FirstPerson.new()
	add_child(player)
	# Macでは無音後のCoreAudio復帰が最初の呼吸を約46ms止める。
	# プレイ中だけ空のストリームで出力を維持し、ポーズ中は休止を許す。
	if OS.has_feature("macos") and AudioServer.get_driver_name() == "CoreAudio":
		audio_output = AudioStreamPlayer.new()
		audio_output.stream = AudioStreamPolyphonic.new()
		add_child(audio_output)
		audio_output.play()
	add_child(body_audio)
	_sync_all_visuals(0.016)
	_build_minimal_ui()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _load_or_init() -> void:
	if not world.load_state():
		world.init_new_meadow()
		world.save_state()

## 検証時のみ CLI 引数 --dev-traits=/path/to/traits.json または --fresh で動作上書き
func _apply_dev_cli_overrides() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a == "--fresh":
			world.init_new_meadow()
		elif a.begins_with("--dev-traits="):
			var p := a.substr("--dev-traits=".length())
			if FileAccess.file_exists(p):
				var parsed = JSON.parse_string(FileAccess.get_file_as_string(p))
				if typeof(parsed) == TYPE_DICTIONARY:
					world.traits.apply_dev_override(parsed)

func _build_minimal_ui() -> void:
	hud_layer = CanvasLayer.new()
	add_child(hud_layer)
	# ごく薄い中央の照準点のみ（文字・数値・パネルなし）
	dot = ColorRect.new()
	dot.color = Color(1.0, 1.0, 1.0, 0.32)
	dot.size = Vector2(3, 3)
	dot.anchor_left = 0.5
	dot.anchor_top = 0.5
	dot.anchor_right = 0.5
	dot.anchor_bottom = 0.5
	dot.offset_left = -1.5
	dot.offset_top = -1.5
	dot.offset_right = 1.5
	dot.offset_bottom = 1.5
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(dot)
	dot.hide()

	# Esc 時だけ出る最小限の停止メニュー（ヒント・数値なし）
	pause_panel = Panel.new()
	pause_panel.anchor_left = 0.5
	pause_panel.anchor_top = 0.5
	pause_panel.anchor_right = 0.5
	pause_panel.anchor_bottom = 0.5
	pause_panel.offset_left = -140
	pause_panel.offset_top = -100
	pause_panel.offset_right = 140
	pause_panel.offset_bottom = 100
	pause_panel.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.12, 0.14, 0.86)
	sb.set_corner_radius_all(10)
	pause_panel.add_theme_stylebox_override("panel", sb)
	hud_layer.add_child(pause_panel)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 24
	vbox.offset_top = 24
	vbox.offset_right = -24
	vbox.offset_bottom = -24
	vbox.add_theme_constant_override("separation", 12)
	pause_panel.add_child(vbox)

	for item in [["再開", _resume], ["最初からやり直す", _reset_meadow], ["終了", _quit]]:
		var btn := Button.new()
		btn.text = item[0]
		btn.custom_minimum_size = Vector2(0, 42)
		btn.pressed.connect(item[1])
		vbox.add_child(btn)

func _physics_process(delta: float) -> void:
	if paused or delta <= 0.0:
		return
	var dt := minf(delta, 0.05)
	var pre_fatigue := world.traits.fatigue / maxf(1.0, world.traits.stamina)
	var carried_body: PhysicsBody = _find_body(carrying_uid) if carrying_uid != -1 else null
	var carry_load := world.carry_load_for(carried_body)
	player.move(dt, pre_fatigue, carry_load)

	var cam := player.camera
	var origin := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var hit_body: Dictionary = _ray_body(origin, fwd, 9.5)
	var hit_ground: Vector3 = _ray_ground(origin, fwd, 14.0)
	var target_world: Vector3 = hit_body.point if not hit_body.is_empty() else hit_ground

	# 持ち運び中の物質は質量・筋力に応じた力で手前へ物理追従
	if carried_body != null:
		var hold_pos := origin + fwd * 1.45 - Vector3.UP * 0.16
		world.apply_carry_force(carried_body, hold_pos, dt)

	# 自由描画（C キー押下中）
	drawing = Input.is_key_pressed(KEY_C) and carrying_uid == -1
	if drawing and hit_ground != Vector3.INF:
		if draw_stroke.is_empty() or draw_stroke[draw_stroke.size() - 1].distance_to(hit_ground) >= 0.085:
			draw_stroke.append(hit_ground)
			# リアルタイムで導線ノードを追加して視覚確認可能に
			if draw_stroke.size() >= 2:
				var seg: Array[Vector3] = [draw_stroke[draw_stroke.size() - 2], draw_stroke[draw_stroke.size() - 1]]
				world.circuit.add_stroke(seg)
	elif not draw_stroke.is_empty():
		draw_stroke.clear()

	if drawing or carrying_uid != -1:
		_cancel_flow()
	var out: Vector2 = flow.advance(world.traits,
		Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_key_pressed(KEY_F),
		Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_key_pressed(KEY_G),power_ratio,dt)
	var power := out.x+out.y
	channeling = power>0
	var effort := 1.0-exp(-power)
	if channeling and target_world.is_finite():
		meadow.pressure = target_world
		meadow.force = lerpf(meadow.force,effort,1.0-exp(-dt*15.0))
		world.pressure_at(target_world,fwd,power,focus,dt)
	else:
		meadow.force *= exp(-dt*6.0)

	world.step(dt)
	_sync_all_visuals(dt)
	var fatigue_ratio := world.traits.fatigue / maxf(1.0, world.traits.stamina)
	body_audio.update(dt, fatigue_ratio)
	player.update_hands(
		dt,
		false,
		drawing,
		effort,
		focus,
		fatigue_ratio,
		world.traits.focus_precision,
		target_world if target_world != Vector3.INF else origin + fwd * 4.0
	)

	var cap := world.traits.output_cap
	player.apply_hand_feedback(dt, flow.palm, out / cap if cap > 0.0 else Vector2.ZERO)
	save_timer += dt
	if save_timer >= 4.0:
		save_timer = 0.0
		_save_flow()

func _sync_all_visuals(dt: float) -> void:
	for b in world.bodies:
		if not visuals.has(b.uid):
			var v := SpecimenVisual.new()
			add_child(v)
			v.setup(b)
			visuals[b.uid] = v
		visuals[b.uid].sync(dt)
	circuit_vis.sync(world.circuit)

func _find_body(uid: int) -> PhysicsBody:
	for b in world.bodies:
		if b.uid == uid:
			return b
	return null

func _ray_body(origin: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	var best_t := max_dist
	var best := {}
	for b in world.bodies:
		if b.uid == carrying_uid:
			continue
		var r := b.bounding_radius()
		var local := Basis.from_euler(b.rotation).inverse()
		var half := b.mat.size * 0.5 + Vector3.ONE * 0.018
		var point = AABB(-half,half*2.0).intersects_ray(local*(origin-b.position),local*dir)
		if point == null: continue
		var oc := b.position - origin
		var proj := oc.dot(dir)
		if proj < 0.0 or proj > best_t:
			continue
		var d2 := oc.length_squared() - proj * proj
		if d2 <= r * r:
			var t := (local*(origin-b.position)).distance_to(point)
			if t < best_t:
				best_t = t
				best = {"body": b, "point": origin + dir * t}
	return best

func _ray_ground(origin: Vector3, dir: Vector3, max_dist: float) -> Vector3:
	if dir.y >= -0.02:
		return Vector3.INF
	var step := 0.25
	var t := 0.4
	var prev_p := origin + dir * t
	while t <= max_dist:
		t += step
		var p := origin + dir * t
		var gy := MeadowWorld.ground_height(p.x, p.z)
		if p.y <= gy:
			var denom := maxf(0.0001, (prev_p.y - MeadowWorld.ground_height(prev_p.x, prev_p.z)) + (gy - p.y))
			var frac := (prev_p.y - MeadowWorld.ground_height(prev_p.x, prev_p.z)) / denom
			var hit := prev_p.lerp(p, clampf(frac, 0.0, 1.0))
			hit.y = MeadowWorld.ground_height(hit.x, hit.z)
			return hit
		prev_p = p
	return Vector3.INF

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if key == KEY_ESCAPE:
			_set_paused(not paused)
			return
		if paused:
			return
		match key:
			KEY_SPACE: player.jump()
			KEY_Q: focus = clampf(focus - 0.15, 0.25, 1.0)
			KEY_E: focus = clampf(focus + 0.15, 0.25, 1.0)
			KEY_BRACKETLEFT: power_ratio = clampf(power_ratio - 0.12, 0.12, 1.0)
			KEY_BRACKETRIGHT: power_ratio = clampf(power_ratio + 0.12, 0.12, 1.0)
			KEY_V: world.circuit.clear()
		return
	if paused:
		return
	if event is InputEventMouseMotion:
		player.look(event.relative)
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			power_ratio = clampf(power_ratio + 0.1, 0.12, 1.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			power_ratio = clampf(power_ratio - 0.1, 0.12, 1.0)

func _input(event: InputEvent) -> void:
	if paused or not event is InputEventKey or event.echo or event.physical_keycode != KEY_R:
		return
	carrying_uid = -1
	if event.pressed and not drawing:
		var hit := _ray_body(player.camera.global_position,-player.camera.global_transform.basis.z,5.5)
		if not hit.is_empty():
			carrying_uid = hit.body.uid
			_cancel_flow()

func _cancel_flow() -> void:
	flow.cancel(world.traits)
	player.reset_hand_feedback()

func _save_flow() -> void:
	var original := world.traits.reserve
	world.traits.reserve += flow.palm.x+flow.palm.y+flow.pulse.x+flow.pulse.y
	world.save_state()
	world.traits.reserve = original

func _set_paused(v: bool) -> void:
	paused = v
	pause_panel.visible = v
	dot.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if v else Input.MOUSE_MODE_CAPTURED
	if audio_output != null:
		if v:
			audio_output.stop()
		elif not audio_output.playing:
			audio_output.play()
	if v:
		body_audio.reset()
		_cancel_flow()
		carrying_uid = -1
		draw_stroke.clear()
		world.save_state()

func _resume() -> void:
	_set_paused(false)

func _reset_meadow() -> void:
	body_audio.reset()
	_cancel_flow()
	for k in visuals:
		if is_instance_valid(visuals[k]):
			visuals[k].queue_free()
	visuals.clear()
	carrying_uid = -1
	world.init_new_meadow()
	world.save_state()
	_sync_all_visuals(0.016)
	_set_paused(false)

func _quit() -> void:
	_save_flow()
	get_tree().quit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		_set_paused(true)
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_node_ready():
		_save_flow()
