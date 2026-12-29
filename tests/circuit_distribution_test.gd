extends SceneTree
## Issue #6：回路の距離別分配・配列順非依存性・複数節点＆過負荷収支・保存後再現性・実シーンC/V操作の検証。
## 比較元（main 091b622）と修正版（codex/dev c603e49）の両方で同条件実行可能。

const MainScene = preload("res://main.tscn")

var failed := false

func expect(ok: bool, msg: String) -> void:
	if not ok:
		push_error("FAILED: " + msg)
		failed = true

func _make_mat() -> MaterialDef:
	var m := MaterialDef.new()
	m.mana_cond = 0.85
	return m

func _send_key(keycode: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _run_order_trial(reversed_order: bool) -> Dictionary:
	var g := CircuitGraph.new()
	g.add_stroke([Vector3(0.0, 0.0, 0.0), Vector3(0.5, 0.0, 0.0)])
	g.mana[0] = 1.8
	g.mana[1] = 0.0
	var m := _make_mat()
	var b_near := PhysicsBody.new()
	b_near.setup(1, m, Vector3(0.0, 0.0, 0.25))
	var b_mid := PhysicsBody.new()
	b_mid.setup(2, m, Vector3(0.0, 0.0, 0.65))
	var b_far := PhysicsBody.new()
	b_far.setup(3, m, Vector3(0.0, 0.0, 2.5))

	var arr: Array = [b_far, b_mid, b_near] if reversed_order else [b_near, b_mid, b_far]
	for _i in 12:
		g.step(0.05, arr)
	return {
		"near_temp": b_near.temp_c,
		"mid_temp": b_mid.temp_c,
		"far_temp": b_far.temp_c,
		"near_vel": b_near.velocity.length(),
		"mid_vel": b_mid.velocity.length(),
		"far_vel": b_far.velocity.length(),
		"far_flux": b_far.mana_flux_recent,
		"mana_left": g.total_mana(),
	}

func _initialize() -> void:
	call_deferred("run_tests")

func run_tests() -> void:
	# 1. 配列順の正順・逆順比較＋距離別配分＋範囲外ゼロ
	var fwd := _run_order_trial(false)
	var rev := _run_order_trial(true)
	var diff_near: float = absf(fwd.near_temp - rev.near_temp)
	var diff_mid: float = absf(fwd.mid_temp - rev.mid_temp)
	var diff_mana: float = absf(fwd.mana_left - rev.mana_left)
	print("ORDER_CHECK | near_fwd=%.4f near_rev=%.4f diff=%.6f | mid_fwd=%.4f mid_rev=%.4f diff=%.6f | mana_diff=%.6f" % [
		fwd.near_temp, rev.near_temp, diff_near, fwd.mid_temp, rev.mid_temp, diff_mid, diff_mana
	])
	expect(diff_near < 0.0001 and diff_mid < 0.0001 and diff_mana < 0.0001, "order-independent supply for near and mid bodies")
	expect(fwd.near_temp > fwd.mid_temp, "closer body receives more thermal energy than farther body")
	expect(is_equal_approx(fwd.far_temp, 18.0) and fwd.far_vel == 0.0 and fwd.far_flux == 0.0, "out-of-range body receives zero supply")

	# 2. 複数節点→1物体 と 過負荷（残量超過）時の全体放出収支（自然減衰・拡散考慮）
	var dt := 0.05
	var g_multi_ref := CircuitGraph.new()
	g_multi_ref.add_stroke([Vector3(-0.2, 0.0, 0.0), Vector3(0.0, 0.0, 0.0), Vector3(0.2, 0.0, 0.0)])
	g_multi_ref.mana[0] = 1.2
	g_multi_ref.mana[1] = 1.2
	g_multi_ref.mana[2] = 1.2
	g_multi_ref.step(dt, [])
	var multi_after_decay_and_diff := g_multi_ref.total_mana()

	var g_multi := CircuitGraph.new()
	g_multi.add_stroke([Vector3(-0.2, 0.0, 0.0), Vector3(0.0, 0.0, 0.0), Vector3(0.2, 0.0, 0.0)])
	g_multi.mana[0] = 1.2
	g_multi.mana[1] = 1.2
	g_multi.mana[2] = 1.2
	var m_multi := _make_mat()
	var single_body := PhysicsBody.new()
	single_body.setup(10, m_multi, Vector3(0.0, 0.0, 0.25))
	g_multi.step(dt, [single_body])
	var multi_emitted := multi_after_decay_and_diff - g_multi.total_mana()
	# 単一ステップで3節点から合計放出された量が残量を超えず、ピーク値 mana_flux_recent * dt より大きい（複数節点合算）
	print("MULTI_NODE | after_decay=%.4f left=%.4f emitted=%.4f peak_flux_dt=%.4f temp=%.4f" % [
		multi_after_decay_and_diff, g_multi.total_mana(), multi_emitted, single_body.mana_flux_recent * dt, single_body.temp_c
	])
	expect(multi_emitted > 0.0 and multi_emitted <= multi_after_decay_and_diff + 0.0001, "multi-node total emission bounded by post-decay mana")
	expect(multi_emitted > single_body.mana_flux_recent * dt, "multi-node total emission exceeds single-node peak flux*dt")
	expect(single_body.temp_c > 18.0, "multi-node emission heats target body")

	# 過負荷（40物体密集）で各節点が負にならず、全体放出が自然減衰後残量以下（上限張り付き）
	var g_over_ref := CircuitGraph.new()
	g_over_ref.add_stroke([Vector3(0.0, 0.0, 0.0), Vector3(0.4, 0.0, 0.0)])
	g_over_ref.mana[0] = 0.8
	g_over_ref.mana[1] = 0.8
	g_over_ref.step(dt, [])
	var over_after_decay := g_over_ref.total_mana()

	var g_over := CircuitGraph.new()
	g_over.add_stroke([Vector3(0.0, 0.0, 0.0), Vector3(0.4, 0.0, 0.0)])
	g_over.mana[0] = 0.8
	g_over.mana[1] = 0.8
	var crowd: Array[PhysicsBody] = []
	for i in 40:
		var cb := PhysicsBody.new()
		cb.setup(100 + i, m_multi, Vector3(0.2, 0.0, 0.2))
		crowd.append(cb)
	g_over.step(dt, crowd)
	var over_emitted := over_after_decay - g_over.total_mana()
	var sum_flux_dt := 0.0
	for cb in crowd:
		sum_flux_dt += cb.mana_flux_recent * dt
	print("OVERLOAD | after_decay=%.4f left=%.4f emitted=%.4f sum_peak_dt=%.4f" % [
		over_after_decay, g_over.total_mana(), over_emitted, sum_flux_dt
	])
	expect(g_over.total_mana() >= -0.0001 and over_emitted <= over_after_decay + 0.0001, "overload never emits more than available mana")
	expect(over_emitted >= over_after_decay * 0.99, "overload drains available mana up to cap")

	# 3. 保存・再読込前後での同一入力再現性
	var save := "user://liora_circuit_dist_test_%d.json" % Time.get_ticks_usec()
	var w_a := MeadowWorld.new()
	w_a.save_path = save
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	w_a.init_new_meadow(rng)
	var b0_pos: Vector3 = w_a.bodies[0].position
	w_a.circuit.add_stroke([
		b0_pos + Vector3(-0.35, 0.0, 0.0),
		b0_pos + Vector3(0.0, 0.0, 0.35),
		b0_pos + Vector3(0.35, 0.0, 0.0),
		b0_pos + Vector3(-0.35, 0.0, 0.0),
	])
	w_a.circuit.inject_at(b0_pos, 1.8, 0.3)
	w_a.save_state()

	var w_b := MeadowWorld.new()
	w_b.save_path = save
	expect(w_b.load_state(), "saved world loads cleanly")
	for _i in 20:
		w_a.step(0.05)
		w_b.step(0.05)
	var mana_save_diff: float = absf(w_a.circuit.total_mana() - w_b.circuit.total_mana())
	var temp_save_diff: float = absf(w_a.bodies[0].temp_c - w_b.bodies[0].temp_c)
	var pos_save_diff: float = w_a.bodies[0].position.distance_to(w_b.bodies[0].position)
	print("SAVE_REPRO | mana_diff=%.6f temp_diff=%.6f pos_diff=%.6f" % [mana_save_diff, temp_save_diff, pos_save_diff])
	expect(mana_save_diff < 0.001 and temp_save_diff < 0.001 and pos_save_diff < 0.001, "save/load reproduces circuit mana, temperature, and body motion")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save))

	# 4. 実シーン（main.tscn）での C 描画・注入・V 消去
	var scene_save := "user://liora_circuit_scene_test_%d.json" % Time.get_ticks_usec()
	var game = MainScene.instantiate()
	game.world.save_path = scene_save
	root.add_child(game)
	await process_frame
	await process_frame
	game.world.circuit.clear()
	# 地面を見下ろして C を押しながら視点を横に振り回路を描く
	game.player.pitch = -0.65
	game.player.camera.rotation.x = -0.65
	_send_key(KEY_C, true)
	for step_i in 8:
		game.player.yaw = -0.25 + float(step_i) * 0.07
		game.player.rotation.y = game.player.yaw
		await physics_frame
	_send_key(KEY_C, false)
	await physics_frame
	var drawn_edges: int = game.world.circuit.edges.size()
	expect(drawn_edges > 0, "holding C and sweeping view draws circuit edges")
	# 描いた回路へ魔力を注入
	var injected: bool = game.world.circuit.inject_at(game.world.circuit.nodes[0], 2.0, 0.25)
	expect(injected and game.world.circuit.total_mana() > 0.0, "mana injects into drawn circuit")
	# V キーで回路全消去
	_send_key(KEY_V, true)
	await process_frame
	_send_key(KEY_V, false)
	await process_frame
	expect(game.world.circuit.edges.is_empty() and game.world.circuit.nodes.is_empty(), "pressing V clears drawn circuit")
	print("SCENE_CV | drawn_edges=%d injected=%s cleared=%s" % [drawn_edges, str(injected), str(game.world.circuit.edges.is_empty())])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(scene_save))
	game.queue_free()

	print("Liora circuit distribution tests ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
