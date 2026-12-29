extends SceneTree
## MSG-6 必須検証：
## 1. 同一条件での再現性（完全決定論）
## 2. 素材名(label)だけを変えた場合の結果の完全一致
## 3. 未知素材を物性データだけで追加可能（コード分岐ゼロ）
## 4. 向き・強さ・時間・集中度で結果が変わること
## 5. 手を離した後も状態（熱・塑性曲げ・破断・水分・燃焼・蓄光）が残ること
## 6. 直接操作と自由描画した回路が同一の ManaField.apply_mana() で処理されること
## 7. 保存・再読込で永続状態が保持されること

var failed := false

func expect(ok: bool, msg: String) -> void:
	if not ok:
		push_error("FAILED: " + msg)
		failed = true

func _make_world(seed_val: int) -> MeadowWorld:
	var w := MeadowWorld.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	w.init_new_meadow(rng)
	# 開発者設定で決定論的に検証
	w.traits.apply_dev_override({"output_cap": 2.4, "focus_precision": 0.9, "stamina": 30.0, "mana_recovery": 1.0})
	return w

func _check_circuit_supply() -> void:
	var dt := 0.05
	var graph := CircuitGraph.new()
	graph.add_stroke([Vector3.ZERO, Vector3.RIGHT * 4.0])
	graph.line_cond = 0.0
	graph.mana[0] = 1.0
	# 同じ回路を空で1ステップ進め、自然減衰を除いた放出量を測る。
	graph.step(dt, [])
	var after_leak := graph.total_mana()
	var material := MaterialDef.new()
	material.mana_cond = 1.0
	for count in [1, 2, 40]:
		graph.mana[0] = 1.0
		var targets: Array[PhysicsBody] = []
		for i in count:
			var target := PhysicsBody.new()
			target.setup(i, material, Vector3.FORWARD * 0.4)
			targets.append(target)
		graph.step(dt, targets)
		var received := 0.0
		var falloff := 1.0 - 0.4 / (graph.contact_radius + targets[0].bounding_radius())
		var single_power := after_leak * graph.emit_rate * falloff * 0.72
		var expected_power := minf(single_power, after_leak / (dt * count))
		for target in targets:
			# 伝導率1の新しい物体では flux が今回の入力パワーに等しい。
			received += target.mana_flux_recent * dt
			expect(is_equal_approx(target.mana_flux_recent, expected_power), "circuit power per target (%d bodies)" % count)
		expect(received > 0.0 and is_equal_approx(received, after_leak - graph.total_mana()), "circuit pays for all emitted power")
		if count == 40:
			expect(is_zero_approx(graph.total_mana()), "overloaded node distributes at most its remaining supply")
	print("Circuit supply and equal sharing OK")

func _init() -> void:
	_check_circuit_supply()
	# 1. 再現性：同じシード・同じ操作を2回行い完全一致を確認
	var w1 := _make_world(12345)
	var w2 := _make_world(12345)
	for tick in 120:
		w1.apply_direct_mana(w1.bodies[0], Vector3(0.0, 0.85, -0.52), 0.75, 0.85, Vector3(0.3, 0.0, 0.0), 0.05)
		w2.apply_direct_mana(w2.bodies[0], Vector3(0.0, 0.85, -0.52), 0.75, 0.85, Vector3(0.3, 0.0, 0.0), 0.05)
		w1.step(0.05)
		w2.step(0.05)
	var b1 := w1.bodies[0]
	var b2 := w2.bodies[0]
	expect(is_equal_approx(b1.temp_c, b2.temp_c), "reproducibility temp")
	expect(b1.plastic_bend.is_equal_approx(b2.plastic_bend), "reproducibility plastic_bend")
	expect(b1.position.is_equal_approx(b2.position), "reproducibility position")
	print("[1] Reproducibility OK: temp=%.2f bend=%s" % [b1.temp_c, str(b1.plastic_bend)])

	# 2. 素材名だけを変えた場合の一致（シミュレーションが label を一切見ていない証明）
	var wn := _make_world(12345)
	wn.bodies[0].mat.label = "completely_renamed_xyz_999"
	for tick in 120:
		wn.apply_direct_mana(wn.bodies[0], Vector3(0.0, 0.85, -0.52), 0.75, 0.85, Vector3(0.3, 0.0, 0.0), 0.05)
		wn.step(0.05)
	expect(is_equal_approx(b1.temp_c, wn.bodies[0].temp_c), "label-invariant temp")
	expect(b1.plastic_bend.is_equal_approx(wn.bodies[0].plastic_bend), "label-invariant bend")
	expect(b1.position.is_equal_approx(wn.bodies[0].position), "label-invariant pos")
	print("[2] Label invariance OK")

	# 3. 向き・強さ・時間・集中度で結果が変わる
	var w_weak := _make_world(77)
	var w_strong := _make_world(77)
	var w_short := _make_world(77)
	var w_long := _make_world(77)
	var w_up := _make_world(77)
	var w_fwd := _make_world(77)
	for t in 30:
		w_weak.apply_direct_mana(w_weak.bodies[0], Vector3.FORWARD, 0.25, 0.5, Vector3(0.25, 0, 0), 0.05)
		w_strong.apply_direct_mana(w_strong.bodies[0], Vector3.FORWARD, 0.95, 0.5, Vector3(0.25, 0, 0), 0.05)
		w_up.apply_direct_mana(w_up.bodies[0], Vector3.UP, 0.85, 0.9, Vector3(0.3, 0, 0), 0.05)
		w_fwd.apply_direct_mana(w_fwd.bodies[0], Vector3.FORWARD, 0.85, 0.9, Vector3(0.3, 0, 0), 0.05)
		w_weak.step(0.05)
		w_strong.step(0.05)
		w_up.step(0.05)
		w_fwd.step(0.05)
	for t in 10:
		w_short.apply_direct_mana(w_short.bodies[0], Vector3.FORWARD, 0.8, 0.8, Vector3(0.25, 0, 0), 0.05)
		w_short.step(0.05)
	for t in 60:
		w_long.apply_direct_mana(w_long.bodies[0], Vector3.FORWARD, 0.8, 0.8, Vector3(0.25, 0, 0), 0.05)
		w_long.step(0.05)
	expect(w_strong.bodies[0].temp_c > w_weak.bodies[0].temp_c + 15.0, "power changes temp")
	expect(w_long.bodies[0].temp_c > w_short.bodies[0].temp_c + 15.0, "duration changes temp")
	expect(w_up.bodies[0].position.y > w_fwd.bodies[0].position.y or w_up.bodies[0].plastic_bend != w_fwd.bodies[0].plastic_bend, "direction changes response")
	print("[3] Power/Duration/Direction variance OK")

	# 4. 手を離した後も状態が残り、自然に冷却・減衰する
	var temp_peak := b1.temp_c
	var bend_peak := b1.plastic_bend
	expect(temp_peak > 40.0, "heated above ambient")
	expect(bend_peak.length() > 0.0, "permanently bent after sustained side push")
	for tick in 100:
		w1.step(0.05)
	expect(b1.temp_c < temp_peak and b1.temp_c > PhysicsBody.AMBIENT_TEMP + 1.0, "cools gradually after release")
	expect(b1.plastic_bend.is_equal_approx(bend_peak), "plastic bend persists after release")
	print("[4] Post-release persistence OK: peak=%.1f -> cooled=%.1f bend=%s" % [temp_peak, b1.temp_c, str(b1.plastic_bend)])

	# 5. 未知素材を物性データだけで追加（シミュレーション無変更）
	var wu := _make_world(42)
	var unknown := MaterialDef.new()
	unknown.label = "frost_wax_sample"
	unknown.shape = "blob"
	unknown.size = Vector3(0.32, 0.24, 0.32)
	unknown.density = 1.0
	unknown.specific_heat = 0.8
	unknown.mana_cond = 0.7
	unknown.mana_loss = 0.55
	unknown.initial_moisture = 0.65
	unknown.boil_point = 85.0
	unknown.optical_trans = 0.75
	unknown.light_decay = 0.08
	var ub := wu.spawn_body(unknown, Vector3(0.0, MeadowWorld.ground_height(0.0, -5.0) + 0.12, -5.0))
	for tick in 180:
		wu.apply_direct_mana(ub, Vector3.UP, 0.95, 0.9, Vector3.ZERO, 0.05)
		wu.step(0.05)
	expect(ub.temp_c >= 80.0, "unknown material heated")
	expect(ub.moisture < 0.65, "unknown material boiled and lost moisture")
	expect(ub.light_stored > 0.1, "unknown material stored light")
	print("[5] Unknown material OK: temp=%.1f moisture=%.3f light=%.2f" % [ub.temp_c, ub.moisture, ub.light_stored])

	# 6. 結晶の過大応力破断（実際に2片に分裂）
	var wf := _make_world(99)
	var initial_count := wf.bodies.size()
	var crystal := wf.bodies[2]
	var broke := false
	for tick in 80:
		if wf.apply_direct_mana(crystal, Vector3(1.0, 0.3, 0.0), 1.0, 1.0, Vector3(0.0, 0.28, 0.0), 0.05):
			broke = true
		wf.step(0.05)
	expect(broke and wf.bodies.size() == initial_count + 1, "brittle body fractures into 2 bodies")
	print("[6] Fracture into 2 physical bodies OK: count %d -> %d" % [initial_count, wf.bodies.size()])

	# 7. 自由描画回路（開いた線 vs 閉じた輪）が同じ ManaField で物質へ干渉
	var w_open := _make_world(55)
	var w_loop := _make_world(55)
	var metal_pos_open := w_open.bodies[0].position
	var metal_pos_loop := w_loop.bodies[0].position
	# 開いた直線
	var line: Array[Vector3] = []
	for i in 10:
		line.append(metal_pos_open + Vector3(-2.0 + i * 0.22, 0.0, 0.0))
	w_open.circuit.add_stroke(line)
	w_open.circuit.inject_at(metal_pos_open + Vector3(-2.0, 0.0, 0.0), 2.5, 0.4)
	# 閉じた輪（周囲を囲む自由曲線）
	var ring: Array[Vector3] = []
	for i in 15:
		var ang := TAU * float(i) / 14.0
		ring.append(metal_pos_loop + Vector3(cos(ang) * 0.65, 0.0, sin(ang) * 0.65))
	w_loop.circuit.add_stroke(ring)
	for i in 4:
		w_loop.circuit.inject_at(ring[i * 3], 1.2, 0.25)
	var t_open_before := w_open.bodies[0].temp_c
	var t_loop_before := w_loop.bodies[0].temp_c
	for tick in 140:
		w_open.step(0.05)
		w_loop.step(0.05)
	expect(w_loop.circuit.is_closed_loop_count() >= 1, "closed stroke forms cycle")
	expect(w_open.bodies[0].temp_c > t_open_before, "open circuit conducts and heats body")
	expect(w_loop.bodies[0].temp_c > t_loop_before, "closed loop heats body via same ManaField")
	expect(w_loop.bodies[0].temp_c > w_open.bodies[0].temp_c, "closed loop retains/transfers more energy than open leak line")
	print("[7] Freehand circuit physics OK: open_dT=%.2f loop_dT=%.2f" % [w_open.bodies[0].temp_c - t_open_before, w_loop.bodies[0].temp_c - t_loop_before])

	# 8. 保存・再読込（別パス、旧Lioraセーブと無干渉）
	var save_path := "user://liora_meadow_test_%d.json" % Time.get_ticks_usec()
	w1.save_path = save_path
	expect(w1.save_state(), "save meadow state")
	var wr := MeadowWorld.new()
	wr.save_path = save_path
	expect(wr.load_state(), "reload meadow state")
	expect(is_equal_approx(wr.bodies[0].temp_c, b1.temp_c), "persisted temp")
	expect(wr.bodies[0].plastic_bend.is_equal_approx(b1.plastic_bend), "persisted bend")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	print("[8] Save/Load OK")

	print("\nLiora-Meadow law tests ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
