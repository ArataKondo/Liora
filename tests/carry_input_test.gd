extends SceneTree
## Issue #3：Rキーでの持ち運び・両手チャージ中断後の押しっぱなし・ポーズ/フォーカス喪失解除の検証。
## 比較元（e0acada）と音響版（7d4d640）の両方で実行可能。本体は変更しない。

const MainScene = preload("res://main.tscn")

var failed := false

func expect(ok: bool, msg: String) -> void:
	if not ok:
		push_error("FAILED: " + msg)
		failed = true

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

func _place_and_aim_body(game: Node, body: PhysicsBody) -> void:
	var p: Vector3 = game.player.global_position + Vector3(0.0, 0.0, -3.0)
	var gy := MeadowWorld.ground_height(p.x, p.z)
	body.position = Vector3(p.x, gy + body.mat.size.y * 0.5, p.z)
	body.velocity = Vector3.ZERO
	body.angular_vel = Vector3.ZERO
	_aim_at(game, body.position)
func _initialize() -> void:
	call_deferred("run_tests")

func run_tests() -> void:
	var game = MainScene.instantiate()
	var save := "user://liora_carry_input_test_%d.json" % Time.get_ticks_usec()
	game.world.save_path = save
	root.add_child(game)
	await process_frame
	await process_frame

	# 1. 対象に照準を合わせてR押下 → 取得・追従・R解除
	var body = game.world.bodies[0]
	_place_and_aim_body(game, body)
	await process_frame
	var start_pos: Vector3 = body.position
	_send_key(KEY_R, true)
	await process_frame
	expect(game.carrying_uid == body.uid, "R press while aimed at body starts carrying")
	for _i in 15:
		await physics_frame
	var hold_pos: Vector3 = game.player.camera.global_position + (-game.player.camera.global_transform.basis.z) * 1.45 - Vector3.UP * 0.16
	expect(body.position.distance_to(hold_pos) < start_pos.distance_to(hold_pos) - 0.3, "carried body moves toward hold_pos")
	_send_key(KEY_R, false)
	await process_frame
	expect(game.carrying_uid == -1, "R release drops carried body")

	# 2. 照準が外れた状態（空向き）でR押下 → 取得されない
	game.player.pitch = 0.65
	game.player.camera.rotation.x = 0.65
	await process_frame
	_send_key(KEY_R, true)
	await process_frame
	expect(game.carrying_uid == -1, "R press when aimed off target does not carry")
	_send_key(KEY_R, false)
	await process_frame

	# 3. 両手チャージ中にRで持ち運び開始 → R解除後もF+G押し続け → 両手解放まで再チャージ・誤放出なし → 次押下で再開
	_place_and_aim_body(game, body)
	await process_frame
	_send_key(KEY_F, true)
	_send_key(KEY_G, true)
	for _i in 20:
		await physics_frame
	expect(game.flow.palm.x > 0.0 and game.flow.palm.y > 0.0, "both hands charge before carry")

	_place_and_aim_body(game, body)
	_send_key(KEY_R, true)
	await process_frame
	expect(game.carrying_uid == body.uid, "R starts carry during dual charge")
	expect(game.flow.palm == Vector2.ZERO and game.flow.pulse == Vector2.ZERO and game.flow.locked, "carry cancels charge and locks flow")

	# Rを離してもF+G押し続けの間は再チャージ・誤放出しない
	_send_key(KEY_R, false)
	for _i in 15:
		await physics_frame
		expect(game.carrying_uid == -1, "carry remains cleared after R release")
		expect(game.flow.palm == Vector2.ZERO and not game.channeling, "no recharge or misfire while F+G still held after R release")

	# 片手(F)だけ離してもロック維持
	_send_key(KEY_F, false)
	for _i in 5:
		await physics_frame
		expect(game.flow.locked and game.flow.palm == Vector2.ZERO and not game.channeling, "still locked while one hand (G) remains held")

	# もう片手(G)も離すと誤放出なくロック解除
	_send_key(KEY_G, false)
	await physics_frame
	await physics_frame
	expect(not game.flow.locked and not game.channeling, "releasing both hands unlocks without misfire")

	# 次の押下で正常に再チャージ・放出できる
	_send_key(KEY_F, true)
	_send_key(KEY_G, true)
	for _i in 15:
		await physics_frame
	expect(game.flow.palm.x > 0.0 and game.flow.palm.y > 0.0, "fresh F+G press resumes charging cleanly")
	_send_key(KEY_F, false)
	_send_key(KEY_G, false)
	await physics_frame
	await physics_frame
	expect(game.channeling, "releasing resumed F+G fires cleanly")
	for _i in 20:
		await physics_frame

	# 4. 一時停止とフォーカス喪失で持ち運びが解除される
	_place_and_aim_body(game, body)
	await process_frame
	_send_key(KEY_R, true)
	await process_frame
	expect(game.carrying_uid == body.uid, "carry active before pause")
	game._set_paused(true)
	await process_frame
	expect(game.paused and game.carrying_uid == -1, "pause cancels carry")
	_send_key(KEY_R, false)
	game._resume()
	await physics_frame

	_place_and_aim_body(game, body)
	await process_frame
	_send_key(KEY_R, true)
	await process_frame
	expect(game.carrying_uid == body.uid, "carry active before focus out")
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await process_frame
	expect(game.paused and game.carrying_uid == -1, "focus out pauses and cancels carry")
	_send_key(KEY_R, false)
	game._resume()
	await physics_frame

	# 5. 音響版（body_audio存在時）のポーズ・復帰・リセット時の重複・鳴り残り検証
	if "body_audio" in game and game.body_audio != null:
		var ba = game.body_audio
		game.world.traits.fatigue = game.world.traits.stamina * 0.85
		for _i in 45:
			await physics_frame
		expect(ba.get_child_count() == 2, "body_audio has exactly 2 players (no duplication)")
		expect(ba.breath.playing or ba.heartbeat.playing, "body_audio plays under fatigue")
		game._set_paused(true)
		await process_frame
		expect(not ba.breath.playing and not ba.heartbeat.playing and ba._effort == 0.0, "pause stops breath and heartbeat cleanly")
		game.world.traits.fatigue = 0.0
		game._resume()
		for _i in 10:
			await physics_frame
		expect(not ba.breath.playing and not ba.heartbeat.playing, "resume at zero fatigue does not leave lingering audio")
		game.world.traits.fatigue = game.world.traits.stamina * 0.85
		for _i in 45:
			await physics_frame
		game._reset_meadow()
		await process_frame
		expect(not ba.breath.playing and not ba.heartbeat.playing and ba._effort == 0.0 and ba.get_child_count() == 2, "reset clears body_audio without duplication or lingering playback")
		print("Audio interruption checks passed")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(save))
	game.queue_free()
	print("Liora carry input tests ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
