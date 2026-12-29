extends SceneTree
const Scene = preload("res://main.tscn")
var failed := false

func expect(ok: bool, msg: String) -> void:
	if not ok:
		push_error("FAILED: " + msg)
		failed = true

func _initialize() -> void:
	call_deferred("run_tests")

func set_key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func check_hands(game) -> void:
	var player: FirstPerson = game.player
	var left := player.left_hand
	var right := player.right_hand
	var left_finger := left.get_node("Finger0") as Node3D
	var right_finger := right.get_node("Finger0") as Node3D
	var dt := 1.0 / 60.0
	game.world.traits.output_cap = 2.0
	game._physics_process(dt)
	var body_pose := player.transform
	var view := player.camera.transform
	var left_idle := left.transform
	var right_idle := right.transform
	var left_open := left_finger.rotation
	var right_open := right_finger.rotation

	set_key(KEY_F, true)
	for tick in 60:
		game._physics_process(dt)
	expect(left_finger.rotation.x > left_open.x + 0.05, "left fingers curl while charging")
	expect(right.transform.is_equal_approx(right_idle), "left input leaves right hand idle")
	set_key(KEY_G, true)
	for tick in 60:
		game._physics_process(dt)
	expect(right_finger.rotation.x > right_open.x + 0.05, "right fingers curl during dual charge")
	expect(left_finger.rotation.x < left_open.x + 0.35, "finger offsets do not accumulate")
	expect(left.position.x > left_idle.origin.x and right.position.x < right_idle.origin.x, "both hands pull inward")

	set_key(KEY_F, false)
	for tick in 12:
		game._physics_process(dt)
	expect(left.position.z < left_idle.origin.z and left_finger.rotation.x < left_open.x, "left hand extends and opens")
	expect(right_finger.rotation.x > right_open.x and game.flow.palm.y > 0.0, "right hand keeps charging")
	expect(player.transform.is_equal_approx(body_pose), "feedback preserves body pose")
	expect(player.camera.transform.is_equal_approx(view), "feedback preserves camera pose")

	var released: float = game.flow.released
	game._set_paused(true)
	game._resume()
	game._physics_process(dt)
	set_key(KEY_G, false)
	game._physics_process(dt)
	expect(game.flow.released == released, "resume and key-up cause no extra discharge")
	expect(left.transform.is_equal_approx(left_idle) and right.transform.is_equal_approx(right_idle), "both hands reset")
	expect(left_finger.rotation.is_equal_approx(left_open) and right_finger.rotation.is_equal_approx(right_open), "both fingers reset")

	set_key(KEY_G, true)
	for tick in 40:
		game._physics_process(dt)
	set_key(KEY_G, false)
	for tick in 10:
		game._physics_process(dt)
	expect(right.position.z < right_idle.origin.z and right_finger.rotation.x < right_open.x, "right hand extends and opens")
	expect(left.transform.is_equal_approx(left_idle), "right release leaves left hand idle")
	released = game.flow.released
	set_key(KEY_C, true)
	game._physics_process(dt)
	expect(game.drawing and is_equal_approx(right.rotation.x, 0.28), "drawing replaces the release pose")
	expect(right_finger.rotation.is_equal_approx(right_open), "drawing clears finger feedback")
	set_key(KEY_C, false)
	game._physics_process(dt)
	expect(game.flow.released == released and right.transform.is_equal_approx(right_idle), "drawing cancels the pulse")

func check_body_audio(game) -> void:
	var sound = game.body_audio
	var traits: CharacterTraits = game.world.traits
	var dt := 1.0 / 60.0
	expect(not sound.breath.playing and not sound.heartbeat.playing, "quiet on launch")
	var core_audio := OS.has_feature("macos") and AudioServer.get_driver_name() == "CoreAudio"
	expect((game.audio_output != null) == core_audio, "only macOS CoreAudio needs an open output")
	if core_audio:
		expect(game.audio_output.playing and game.audio_output.stream is AudioStreamPolyphonic, "output ready on launch")
	traits.stamina = 4.0
	traits.output_cap = 2.0
	set_key(KEY_F, true)
	for tick in 34:
		game._physics_process(dt)
	expect(sound.breath.playing and sound.heartbeat.playing, "exertion starts both sounds")
	var quiet_breath: float = sound.breath.volume_linear
	var quiet_beat: float = sound.heartbeat.volume_linear
	traits.fatigue = traits.stamina
	for tick in 24:
		game._physics_process(dt)
	expect(sound.breath.volume_linear > quiet_breath and sound.heartbeat.volume_linear > quiet_beat, "fatigue raises volume")
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	expect(not sound.breath.playing and not sound.heartbeat.playing, "focus loss silences both sounds")
	if core_audio:
		expect(not game.audio_output.playing, "focus loss releases output")
	set_key(KEY_F, false)
	game._resume()
	if core_audio:
		expect(game.audio_output.playing, "resume reopens output")
	for tick in 24:
		game._physics_process(dt)
	expect(sound.breath.playing and sound.heartbeat.playing, "resume reflects remaining fatigue")
	traits.fatigue = 0.0
	for tick in 150:
		sound.update(dt, 0.0)
	expect(not sound.breath.playing and not sound.heartbeat.playing, "recovery returns to silence")

	# 模擬時間で前の音を終え、高負荷でのみ次の一拍・一息が早まることを確認する。
	for ratio in [0.04, 1.0]:
		sound.reset()
		for tick in 36:
			sound.update(dt, ratio)
		sound.breath.stop()
		sound.heartbeat.stop()
		for tick in 24:
			sound.update(dt, ratio)
		expect(sound.heartbeat.playing == (ratio == 1.0), "heartbeat interval follows fatigue")
		for tick in 84:
			sound.update(dt, ratio)
		expect(sound.breath.playing == (ratio == 1.0), "breath interval follows fatigue")
	traits.fatigue = traits.stamina
	game._reset_meadow()
	game._physics_process(dt)
	expect(traits.fatigue == 0.0 and not sound.breath.playing and not sound.heartbeat.playing, "reset clears fatigue and audio")

func run_tests() -> void:
	var game = Scene.instantiate()
	var save := "user://liora_meadow_scene_test_%d.json" % Time.get_ticks_usec()
	game.world.save_path = save
	root.add_child(game)
	await process_frame
	await process_frame
	# 原則6：通常画面にはパネル・ボタン・数値・誘導文字がない
	expect(not game.pause_panel.visible, "no menu on launch")
	expect(game.world.bodies.size() == 5, "5 initial meadow materials")
	expect(game.world.save_path != "user://liora_experiment_v1.json", "independent save path")
	check_body_audio(game)
	check_hands(game)
	# 回路の自由描画ノード追加と描画更新
	var stroke: Array[Vector3] = [Vector3(-1.5, 0.0, -3.2), Vector3(-1.1, 0.0, -3.2), Vector3(-0.7, 0.0, -3.2)]
	game.world.circuit.add_stroke(stroke)
	game.world.circuit.inject_at(stroke[0], 1.5, 0.25)
	for i in 10:
		game.world.step(0.05)
	game._sync_all_visuals(0.05)
	expect(game.circuit_vis.mesh_inst.mesh != null, "circuit rendered")
	# 一時停止・リセット
	game._set_paused(true)
	expect(game.pause_panel.visible and not game.dot.visible, "pause panel toggles cleanly")
	game._reset_meadow()
	expect(not game.paused and game.world.circuit.edges.is_empty(), "reset clears circuit and resumes")
	if game.audio_output != null:
		expect(game.audio_output.playing, "reset restores output")
		# 終了前にミキサーが再生参照を解放するのを待つ。
		game._set_paused(true)
		await create_timer(0.2).timeout
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save))
	print("Liora-Meadow scene tests ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
