extends SceneTree
## 段階A 2件目：両手同時入力・片手解除・中断/復帰時の入力残留および誤放出検証テスト。
## 本体は変更せず、simulation/hand_flow.gd と main.tscn の挙動を独立検証する。

const HandFlowScript = preload("res://simulation/hand_flow.gd")
const MainScene = preload("res://main.tscn")

var failed := false

func expect(ok: bool, msg: String) -> void:
	if not ok:
		push_error("FAILED: " + msg)
		failed = true

func _initialize() -> void:
	call_deferred("run_tests")

func run_tests() -> void:
	var dt := 1.0 / 60.0

	# 1. 両手同時入力 → 左手のみ解除（右手チャージ継続・右手誤放出なし）
	var f1 = HandFlowScript.new()
	var t1 := CharacterTraits.new()
	for _i in 30:
		var o: Vector2 = f1.advance(t1, true, true, 0.8, dt)
		expect(o == Vector2.ZERO, "no premature release while holding both hands")
	var right_before_left_release: float = f1.palm.y
	var shot_l: Vector2 = f1.advance(t1, false, true, 0.8, dt)
	expect(shot_l.x > 0.0 and shot_l.y == 0.0, "releasing left fires only left")
	expect(f1.palm.x == 0.0 and f1.palm.y >= right_before_left_release, "right keeps charging when left releases")
	# さらに数フレーム右手を保持しても右から誤放出されない
	for _i in 10:
		var o_cont: Vector2 = f1.advance(t1, false, true, 0.8, dt)
		expect(o_cont.y == 0.0, "right does not misfire while still held")
	expect(f1.palm.y > right_before_left_release, "right charge increases while held alone")

	# 2. 両手同時入力 → 右手のみ解除（左手チャージ継続・左手誤放出なし）
	var f2 = HandFlowScript.new()
	var t2 := CharacterTraits.new()
	for _i in 30:
		f2.advance(t2, true, true, 0.8, dt)
	var left_before_right_release: float = f2.palm.x
	var shot_r: Vector2 = f2.advance(t2, true, false, 0.8, dt)
	expect(shot_r.y > 0.0 and shot_r.x == 0.0, "releasing right fires only right")
	expect(f2.palm.y == 0.0 and f2.palm.x >= left_before_right_release, "left keeps charging when right releases")
	for _i in 10:
		var o_cont2: Vector2 = f2.advance(t2, true, false, 0.8, dt)
		expect(o_cont2.x == 0.0, "left does not misfire while still held")

	# 3. 急な中断（cancel）→ 押しっぱなし復帰で誤放出なし → 完全解放後にのみ再入力可
	var f3 = HandFlowScript.new()
	var t3 := CharacterTraits.new()
	for _i in 40:
		f3.advance(t3, true, true, 1.0, dt)
	# 左だけ離して pulse が残る状態を作ってから中断
	f3.advance(t3, false, true, 1.0, dt)
	f3.cancel(t3)
	expect(f3.palm == Vector2.ZERO and f3.pulse == Vector2.ZERO, "cancel clears both palm and pulse")
	expect(not f3.held[0] and not f3.held[1] and f3.locked, "cancel clears held flags and locks input")
	# 押しっぱなし復帰（両手・片手それぞれ）では誤放出・誤チャージともにゼロ
	for _i in 15:
		var o_hold_both: Vector2 = f3.advance(t3, true, true, 1.0, dt)
		expect(o_hold_both == Vector2.ZERO and f3.palm == Vector2.ZERO, "held both after cancel emits and charges nothing")
	for _i in 10:
		var o_hold_one: Vector2 = f3.advance(t3, false, true, 1.0, dt)
		expect(o_hold_one == Vector2.ZERO and f3.palm == Vector2.ZERO, "held single hand after cancel stays locked")
	# 一度両手を完全解放するとロック解除
	var o_unlock: Vector2 = f3.advance(t3, false, false, 1.0, dt)
	expect(o_unlock == Vector2.ZERO and not f3.locked, "releasing all inputs unlocks without misfire")
	# ロック解除後の新規入力は正常に溜まり放出できる
	for _i in 15:
		f3.advance(t3, true, false, 0.7, dt)
	expect(f3.palm.x > 0.0 and f3.palm.y == 0.0, "fresh left press charges cleanly after unlock")
	var o_after: Vector2 = f3.advance(t3, false, false, 0.7, dt)
	expect(o_after.x > 0.0 and o_after.y == 0.0, "fresh left release fires cleanly after unlock")

	# 4. 描画・持ち上げ相当の連続 cancel 後に押しっぱなしでも誤放出なし
	var f4 = HandFlowScript.new()
	var t4 := CharacterTraits.new()
	for _i in 20:
		f4.advance(t4, true, false, 0.9, dt)
	for _i in 5:
		f4.cancel(t4)
		var o_mid: Vector2 = f4.advance(t4, true, false, 0.9, dt)
		expect(o_mid == Vector2.ZERO, "no output during repeated cancel frames")
	# 中断終了直後、押しっぱなしのまま通常フレームへ戻っても誤放出しない
	var o_resume_held: Vector2 = f4.advance(t4, true, false, 0.9, dt)
	var o_resume_rel: Vector2 = f4.advance(t4, false, false, 0.9, dt)
	expect(o_resume_held == Vector2.ZERO and o_resume_rel == Vector2.ZERO, "no accidental shot when releasing after cancel")

	# 5. 短周期の左右交互連打・中断混在でもエネルギー保存則と上限を維持
	var f5 = HandFlowScript.new()
	var t5 := CharacterTraits.new()
	for i in 600:
		if i % 97 == 0:
			f5.cancel(t5)
		var l: bool = (i % 17) < 9
		var r: bool = (i % 23) < 11
		var o: Vector2 = f5.advance(t5, l, r, 0.85, dt)
		expect(o.x >= 0.0 and o.y >= 0.0 and o.x + o.y <= t5.output_cap + 0.0005, "output within cap under rapid alternation")
		var conserved: float = t5.reserve + f5.palm.x + f5.palm.y + f5.pulse.x + f5.pulse.y + f5.released - f5.generated
		expect(absf(conserved - t5.capacity) < 0.002, "mana conserved across rapid alternation and cancels")

	# 6. main.tscn 実シーン上でのポーズ・フォーカス喪失（NOTIFICATION_APPLICATION_FOCUS_OUT）検証
	var game = MainScene.instantiate()
	var save := "user://liora_input_residual_test_%d.json" % Time.get_ticks_usec()
	game.world.save_path = save
	root.add_child(game)
	await process_frame
	await process_frame
	# 両手チャージ＋持ち上げ＋描画途中状態を擬似的に作成
	for _i in 20:
		game.flow.advance(game.world.traits, true, true, 0.8, dt)
	game.carrying_uid = game.world.bodies[0].uid
	game.draw_stroke.append(Vector3(0.0, 0.0, -2.0))
	expect(game.flow.palm.x > 0.0 and game.flow.palm.y > 0.0, "scene has active dual charge before focus out")
	# フォーカス喪失通知を送る
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	expect(game.paused, "focus out pauses game")
	expect(game.flow.palm == Vector2.ZERO and game.flow.pulse == Vector2.ZERO, "focus out clears palm and pulse")
	expect(game.flow.locked and not game.flow.held[0] and not game.flow.held[1], "focus out locks flow and clears held")
	expect(game.carrying_uid == -1 and game.draw_stroke.is_empty(), "focus out clears carrying and draw_stroke")
	# 再開後も押しっぱなし入力では放出されない
	game._resume()
	expect(not game.paused, "resume unpauses game")
	var o_scene_held: Vector2 = game.flow.advance(game.world.traits, true, true, 0.8, dt)
	expect(o_scene_held == Vector2.ZERO, "resuming with held buttons does not misfire in scene")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(save))
	game.queue_free()

	print("Liora-A1 hand input residual tests ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
