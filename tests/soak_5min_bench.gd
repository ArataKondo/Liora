extends SceneTree
## Issue #3：1280x720実描画で 待機・両手操作・持ち運び・解除 を5分間繰り返し、
## 冒頭（0〜60秒）と末尾（240〜300秒）の平均・p95フレーム時間・メモリ使用量・音響状態を比較する計測スクリプト。

const MainScene = preload("res://main.tscn")

func _send_key(keycode: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _aim_at(game: Node, target: Vector3) -> void:
	var origin: Vector3 = game.player.camera.global_position
	var delta := target - origin
	var horiz := Vector2(delta.x, delta.z).length()
	var yaw := atan2(-delta.x, -delta.z)
	var pitch := clampf(atan2(delta.y, maxf(0.001, horiz)), -1.25, 1.25)
	game.player.yaw = yaw
	game.player.pitch = pitch
	game.player.rotation.y = yaw
	game.player.camera.rotation.x = pitch

func _summarize(label: String, times: Array[float], mem_samples: Array[float], vram_samples: Array[float], dc_samples: Array[int]) -> void:
	if times.is_empty():
		print("SUMMARY %s | empty" % label)
		return
	var sorted := times.duplicate()
	sorted.sort()
	var total := 0.0
	for v in sorted:
		total += v
	var avg := total / float(sorted.size())
	var p95_idx := clampi(int(ceil(float(sorted.size()) * 0.95)) - 1, 0, sorted.size() - 1)
	var p95: float = sorted[p95_idx]
	var max_v: float = sorted[-1]
	var avg_mem := 0.0
	for m in mem_samples:
		avg_mem += m
	avg_mem /= float(max(1, mem_samples.size()))
	var avg_vram := 0.0
	for v in vram_samples:
		avg_vram += v
	avg_vram /= float(max(1, vram_samples.size()))
	var avg_dc := 0.0
	for d in dc_samples:
		avg_dc += float(d)
	avg_dc /= float(max(1, dc_samples.size()))
	print("SUMMARY %s | frames=%d avg=%.2fms p95=%.2fms max=%.2fms est_fps=%.1f static_mem=%.2fMB vram=%.2fMB avg_draw_calls=%.1f" % [
		label, sorted.size(), avg, p95, max_v, 1000.0 / maxf(0.001, avg), avg_mem, avg_vram, avg_dc
	])

func _initialize() -> void:
	call_deferred("run_soak")

func run_soak() -> void:
	var duration_sec := 300.0
	var window_sec := 60.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--soak-sec="):
			duration_sec = maxf(10.0, float(a.substr("--soak-sec=".length())))
			window_sec = minf(60.0, duration_sec * 0.25)

	var game = MainScene.instantiate()
	var save := "user://liora_soak_bench_%d.json" % Time.get_ticks_usec()
	game.world.save_path = save
	root.add_child(game)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for _i in 20:
		await process_frame
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	print("SOAK_START | duration=%.0fs window=%.0fs renderer=%s version=%s" % [
		duration_sec, window_sec, RenderingServer.get_video_adapter_name(), Engine.get_version_info().string
	])

	var head_times: Array[float] = []
	var head_mem: Array[float] = []
	var head_vram: Array[float] = []
	var head_dc: Array[int] = []

	var tail_times: Array[float] = []
	var tail_mem: Array[float] = []
	var tail_vram: Array[float] = []
	var tail_dc: Array[int] = []

	var start_usec := Time.get_ticks_usec()
	var prev_usec := start_usec
	var last_phase := -1
	var cycles := 0
	var carry_hits := 0
	var audio_breath_triggers := 0
	var audio_beat_triggers := 0
	var prev_breath := false
	var prev_beat := false

	while true:
		await process_frame
		if game.paused:
			game._resume()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var now_usec := Time.get_ticks_usec()
		var elapsed := float(now_usec - start_usec) / 1000000.0
		var dt_ms := float(now_usec - prev_usec) / 1000.0
		prev_usec = now_usec
		if elapsed >= duration_sec:
			break

		# 9秒サイクル：0-2.5s待機 / 2.5-4.5s両手チャージ / 4.5-6.0s両手放出 / 6.0-8.0s持ち運び / 8.0-9.0s解除
		var t_mod := fmod(elapsed, 9.0)
		var phase := 0
		if t_mod < 2.5:
			phase = 0
		elif t_mod < 4.5:
			phase = 1
		elif t_mod < 6.0:
			phase = 2
		elif t_mod < 8.0:
			phase = 3
		else:
			phase = 4

		if phase != last_phase:
			if phase == 0:
				_send_key(KEY_R, false)
				_send_key(KEY_F, false)
				_send_key(KEY_G, false)
				if last_phase == 4:
					cycles += 1
			elif phase == 1:
				_send_key(KEY_F, true)
				_send_key(KEY_G, true)
			elif phase == 2:
				_send_key(KEY_F, false)
				_send_key(KEY_G, false)
			elif phase == 3:
				var body = game.world.bodies[0]
				var p: Vector3 = game.player.global_position + Vector3(0.0, 0.0, -3.0)
				var gy := MeadowWorld.ground_height(p.x, p.z)
				body.position = Vector3(p.x, gy + body.mat.size.y * 0.5, p.z)
				body.velocity = Vector3.ZERO
				body.angular_vel = Vector3.ZERO
				_aim_at(game, body.position)
				_send_key(KEY_R, true)
			elif phase == 4:
				if game.carrying_uid != -1:
					carry_hits += 1
				_send_key(KEY_R, false)
			last_phase = phase

		if "body_audio" in game and game.body_audio != null:
			var bp: bool = game.body_audio.breath.playing
			var hp: bool = game.body_audio.heartbeat.playing
			if bp and not prev_breath:
				audio_breath_triggers += 1
			if hp and not prev_beat:
				audio_beat_triggers += 1
			prev_breath = bp
			prev_beat = hp

		var mem_mb := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)
		var vram_mb := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / (1024.0 * 1024.0)
		var dc := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))

		if elapsed < window_sec:
			head_times.append(dt_ms)
			head_mem.append(mem_mb)
			head_vram.append(vram_mb)
			head_dc.append(dc)
		elif elapsed >= duration_sec - window_sec:
			tail_times.append(dt_ms)
			tail_mem.append(mem_mb)
			tail_vram.append(vram_mb)
			tail_dc.append(dc)

	_send_key(KEY_R, false)
	_send_key(KEY_F, false)
	_send_key(KEY_G, false)

	_summarize("HEAD_0_60s", head_times, head_mem, head_vram, head_dc)
	_summarize("TAIL_240_300s", tail_times, tail_mem, tail_vram, tail_dc)
	print("SOAK_STATS | cycles=%d carry_hits=%d breath_triggers=%d beat_triggers=%d" % [
		cycles, carry_hits, audio_breath_triggers, audio_beat_triggers
	])
	if "body_audio" in game and game.body_audio != null:
		print("AUDIO_END_CHECK | child_count=%d breath_playing=%s beat_playing=%s" % [
			game.body_audio.get_child_count(), str(game.body_audio.breath.playing), str(game.body_audio.heartbeat.playing)
		])

	DirAccess.remove_absolute(ProjectSettings.globalize_path(save))
	game.queue_free()
	quit(0)
