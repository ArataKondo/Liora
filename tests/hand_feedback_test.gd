extends SceneTree
const HandFeedbackScript = preload("res://player/hand_feedback.gd")

var failed := false

func expect(ok: bool, msg: String) -> void:
	if not ok:
		push_error("FAILED: " + msg)
		failed = true

func _make_bare_hand_with_fingers() -> Node3D:
	var hand := Node3D.new()
	for i in 4:
		var f := Node3D.new()
		f.name = "Finger%d" % i
		f.rotation = Vector3(1.17, (1.5 - float(i)) * 0.15, 0.0)
		hand.add_child(f)
	return hand

func _reset_hand_base(hand: Node3D, side: int) -> void:
	var s := -1.0 if side < 0 else 1.0
	hand.position = Vector3(s * 0.24, -0.34, -0.34)
	hand.rotation = Vector3(0.0, s * 0.12, -s * 0.14)
	for i in 4:
		var f := hand.get_node_or_null("Finger%d" % i) as Node3D
		if f != null:
			f.rotation = Vector3(1.17, (1.5 - float(i)) * 0.15, 0.0)

func _is_finite_vec3(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)

func _initialize() -> void:
	call_deferred("run_tests")

func run_tests() -> void:
	# 1. 待機状態（load=0, release=0）では基準姿勢を一切動かさない
	var fb_idle = HandFeedbackScript.new()
	var h_idle := _make_bare_hand_with_fingers()
	_reset_hand_base(h_idle, 1)
	var base_pos := h_idle.position
	var base_rot := h_idle.rotation
	var base_f0 := (h_idle.get_node("Finger0") as Node3D).rotation
	for _i in 10:
		_reset_hand_base(h_idle, 1)
		fb_idle.apply(h_idle, 1, 0.0, 0.0, 1.0 / 60.0)
	expect(h_idle.position.is_equal_approx(base_pos), "idle keeps baseline position")
	expect(h_idle.rotation.is_equal_approx(base_rot), "idle keeps baseline rotation")
	expect((h_idle.get_node("Finger0") as Node3D).rotation.is_equal_approx(base_f0), "idle keeps baseline fingers")

	# 2. 高負荷で緊張・指の握り込み・フレーム間の微細震えが生じる
	var fb_load = HandFeedbackScript.new()
	var h_load := _make_bare_hand_with_fingers()
	var samples: Array[Vector3] = []
	for _i in 24:
		_reset_hand_base(h_load, 1)
		fb_load.apply(h_load, 1, 0.9, 0.0, 1.0 / 60.0)
		samples.append(h_load.position)
	var tense_pos := samples[-1]
	var tense_f0 := (h_load.get_node("Finger0") as Node3D).rotation
	expect(fb_load.get_tension() > 0.7, "tension rises under high load")
	expect(tense_pos.x < base_pos.x - 0.008, "right hand pulls inward under tension")
	expect(tense_pos.z > base_pos.z + 0.008, "hand braces slightly back under tension")
	expect(tense_f0.x > base_f0.x + 0.15, "fingers curl inward under tension")
	var max_delta := 0.0
	for i in range(12, samples.size()):
		max_delta = maxf(max_delta, samples[i].distance_to(samples[i - 1]))
	expect(max_delta > 0.0005, "high load produces frame-to-frame micro tremor")

	# 3. 放出で緊張が解け、手が前へ押し出され指が開く。停止後は基準姿勢へ戻る
	var tension_before_release: float = fb_load.get_tension()
	for _i in 20:
		_reset_hand_base(h_load, 1)
		fb_load.apply(h_load, 1, 0.9, 0.95, 1.0 / 60.0)
	var release_pos := h_load.position
	var release_f0 := (h_load.get_node("Finger0") as Node3D).rotation
	expect(fb_load.get_tension() < tension_before_release * 0.45, "release relieves built-up tension")
	expect(release_pos.z < base_pos.z - 0.025, "release extends hand forward")
	expect(release_f0.x < tense_f0.x - 0.25, "release opens fingers from tense curl")
	for _i in 90:
		_reset_hand_base(h_load, 1)
		fb_load.apply(h_load, 1, 0.0, 0.0, 1.0 / 60.0)
	expect(h_load.position.distance_to(base_pos) < 0.001, "hand returns to baseline after stopping")

	# 4. 左右独立・カメラ無影響（カメラ配下の左右手ノード構成で検証）
	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 1.62, 0.0)
	cam.rotation = Vector3(-0.22, 0.0, 0.0)
	var fp_left := _make_bare_hand_with_fingers()
	var fp_right := _make_bare_hand_with_fingers()
	_reset_hand_base(fp_left, -1)
	_reset_hand_base(fp_right, 1)
	cam.add_child(fp_left)
	cam.add_child(fp_right)
	root.add_child(cam)
	await process_frame
	var left_fb = HandFeedbackScript.new()
	var right_fb = HandFeedbackScript.new()
	var cam_pos_before: Vector3 = cam.position
	var cam_rot_before: Vector3 = cam.rotation
	var right_base_pos: Vector3 = fp_right.position
	var right_base_rot: Vector3 = fp_right.rotation
	var left_base_pos: Vector3 = fp_left.position
	for _i in 18:
		fp_left.position = left_base_pos
		fp_left.rotation = Vector3.ZERO
		fp_right.position = right_base_pos
		fp_right.rotation = right_base_rot
		left_fb.apply(fp_left, -1, 0.95, 0.0, 1.0 / 60.0)
		right_fb.apply(fp_right, 1, 0.0, 0.0, 1.0 / 60.0)
	expect(fp_left.position.distance_to(left_base_pos) > 0.01, "left hand responds to left load")
	expect(fp_right.position.is_equal_approx(right_base_pos), "right hand untouched when only left is active")
	expect(fp_right.rotation.is_equal_approx(right_base_rot), "right hand rotation untouched when only left is active")
	expect(cam.position.is_equal_approx(cam_pos_before), "camera position untouched")
	expect(cam.rotation.is_equal_approx(cam_rot_before), "camera rotation untouched")

	# 5. 左右対称性（side=-1 と side=1 で内側への引き込み方向が逆になる）
	var fb_l = HandFeedbackScript.new()
	var fb_r = HandFeedbackScript.new()
	var hl := _make_bare_hand_with_fingers()
	var hr := _make_bare_hand_with_fingers()
	for _i in 20:
		hl.position = Vector3.ZERO
		hl.rotation = Vector3.ZERO
		hr.position = Vector3.ZERO
		hr.rotation = Vector3.ZERO
		fb_l.apply(hl, -1, 0.7, 0.0, 1.0 / 60.0)
		fb_r.apply(hr, 1, 0.7, 0.0, 1.0 / 60.0)
	expect(hl.position.x > 0.005 and hr.position.x < -0.005, "left and right pull inward symmetrically")

	# 6. 強度差（弱負荷 vs 強負荷の連続的な差）
	var fb_low = HandFeedbackScript.new()
	var fb_high = HandFeedbackScript.new()
	var h_low := _make_bare_hand_with_fingers()
	var h_high := _make_bare_hand_with_fingers()
	for _i in 20:
		h_low.position = Vector3.ZERO
		h_high.position = Vector3.ZERO
		fb_low.apply(h_low, 1, 0.25, 0.0, 1.0 / 60.0)
		fb_high.apply(h_high, 1, 0.85, 0.0, 1.0 / 60.0)
	expect(h_high.position.length() > h_low.position.length() * 2.0, "higher load produces stronger hand tension")

	# 7. 異常値・指なしノード・null・dt=0 の安全性
	var fb_safe = HandFeedbackScript.new()
	fb_safe.apply(null, 1, 0.5, 0.5, 0.016)
	var bare := Node3D.new()
	fb_safe.apply(bare, 1, -2.0, 3.0, 0.0)
	fb_safe.apply(bare, -1, NAN, NAN, -1.0)
	fb_safe.apply(bare, 1, 5.0, 5.0, 1.0)
	expect(_is_finite_vec3(bare.position) and _is_finite_vec3(bare.rotation), "safe against null, missing fingers, NaN, out-of-range")
	fb_safe.reset()
	expect(fb_safe.get_tension() == 0.0 and fb_safe.get_release() == 0.0, "reset clears state")

	cam.queue_free()
	h_idle.free()
	h_load.free()
	hl.free()
	hr.free()
	h_low.free()
	h_high.free()
	bare.free()

	print("Liora-Hand feedback tests ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
