extends SceneTree
## Issue #9：持ち運びの質量・筋力物理、物体間衝突の運動量保存、熱平衡クランプ、身体的操作抵抗と左右対称性の検証。

const FirstPersonScript = preload("res://player/first_person.gd")

var failed := false

func expect(ok: bool, msg: String) -> void:
	if not ok:
		push_error("FAILED: " + msg)
		failed = true

func _initialize() -> void:
	call_deferred("run_tests")

func run_tests() -> void:
	var dt := 1.0 / 60.0

	# 1. 持ち運び物理：軽い物体 vs 重い物体、高筋力 vs 低筋力で加速度と疲労に物理差が出る
	var w_light := MeadowWorld.new()
	w_light.traits.apply_dev_override({"body_force": 1.0, "stamina": 10.0})
	var m_light := MaterialDef.new()
	m_light.density = 0.6
	m_light.size = Vector3(0.25, 0.25, 0.25)
	var b_light := w_light.spawn_body(m_light, Vector3(0.0, 0.5, -3.0))

	var w_heavy := MeadowWorld.new()
	w_heavy.traits.apply_dev_override({"body_force": 1.0, "stamina": 10.0})
	var m_heavy := MaterialDef.new()
	m_heavy.density = 14.0
	m_heavy.size = Vector3(0.9, 0.9, 0.9)
	var b_heavy := w_heavy.spawn_body(m_heavy, Vector3(0.0, 0.5, -3.0))

	var hold_pos := Vector3(0.0, 1.4, -1.45)
	for _i in 20:
		w_light.apply_carry_force(b_light, hold_pos, dt)
		w_heavy.apply_carry_force(b_heavy, hold_pos, dt)
		b_light.position += b_light.velocity * dt
		b_heavy.position += b_heavy.velocity * dt
	expect(b_light.position.distance_to(hold_pos) < b_heavy.position.distance_to(hold_pos), "lighter body accelerates closer to hold_pos than heavy body")
	expect(w_heavy.traits.fatigue > w_light.traits.fatigue, "carrying heavier body builds more physical fatigue")

	# 同じ重い物体でも筋力(body_force)が高い方が速く持ち上がる
	var w_weak := MeadowWorld.new()
	w_weak.traits.apply_dev_override({"body_force": 0.45, "stamina": 10.0})
	var b_weak := w_weak.spawn_body(m_heavy, Vector3(0.0, 0.5, -3.0))
	var w_strong := MeadowWorld.new()
	w_strong.traits.apply_dev_override({"body_force": 1.8, "stamina": 10.0})
	var b_strong := w_strong.spawn_body(m_heavy, Vector3(0.0, 0.5, -3.0))
	for _i in 20:
		w_weak.apply_carry_force(b_weak, hold_pos, dt)
		w_strong.apply_carry_force(b_strong, hold_pos, dt)
		b_weak.position += b_weak.velocity * dt
		b_strong.position += b_strong.velocity * dt
	expect(b_strong.position.distance_to(hold_pos) < b_weak.position.distance_to(hold_pos), "higher body_force lifts heavy body faster")

	# 2. 物体間衝突の運動量保存と非発散（Newton's 3rd Law）
	var w_col := MeadowWorld.new()
	w_col.wind_strength = 0.0
	var ma := MaterialDef.new()
	ma.density = 2.0
	ma.size = Vector3(0.5, 0.5, 0.5)
	var mb := MaterialDef.new()
	mb.density = 4.0
	mb.size = Vector3(0.5, 0.5, 0.5)
	var ba := w_col.spawn_body(ma, Vector3(0.0, 10.0, 0.0))
	var bb := w_col.spawn_body(mb, Vector3(0.2, 10.0, 0.0))
	ba.velocity = Vector3(3.0, 0.0, 0.0)
	bb.velocity = Vector3(-1.0, 0.0, 0.0)
	var p_before_x: float = ba.mass() * ba.velocity.x + bb.mass() * bb.velocity.x
	var ke_before: float = 0.5 * ba.mass() * ba.velocity.x * ba.velocity.x + 0.5 * bb.mass() * bb.velocity.x * bb.velocity.x
	w_col.step(0.01)
	var p_after_x: float = ba.mass() * ba.velocity.x + bb.mass() * bb.velocity.x
	var ke_after: float = 0.5 * ba.mass() * ba.velocity.x * ba.velocity.x + 0.5 * bb.mass() * bb.velocity.x * bb.velocity.x
	expect(absf(p_after_x - p_before_x) < 0.001, "collision conserves horizontal linear momentum")
	expect(ke_after <= ke_before + 0.001, "inelastic collision does not create kinetic energy")
	expect(bb.velocity.x > -1.0 and ba.velocity.x < 3.0, "collision transfers velocity between colliding bodies")

	# 3. 接触熱交換の第2法則（小質量・高熱伝導・大dtでも平衡温度を飛び越えない）
	var w_th := MeadowWorld.new()
	w_th.wind_strength = 0.0
	var m_hot := MaterialDef.new()
	m_hot.density = 0.2
	m_hot.size = Vector3(0.2, 0.2, 0.2)
	m_hot.thermal_cond = 50.0
	m_hot.ambient_cooling = 0.0
	var b_hot := w_th.spawn_body(m_hot, Vector3(0.0, 10.0, 0.0))
	var b_cold := w_th.spawn_body(m_hot, Vector3(0.05, 10.0, 0.0))
	b_hot.temp_c = 500.0
	b_cold.temp_c = 20.0
	var total_t_before: float = b_hot.temp_c + b_cold.temp_c
	w_th.step(0.05)
	expect(b_hot.temp_c >= b_cold.temp_c - 0.001, "heat exchange never overshoots equilibrium (hot stays >= cold)")
	expect(absf((b_hot.temp_c + b_cold.temp_c) - total_t_before) < 0.01, "contact heat exchange conserves thermal energy")

	# 4. 身体的操作抵抗と左右手の基準対称性
	var fp = FirstPersonScript.new()
	root.add_child(fp)
	await process_frame
	var ev_w := InputEventKey.new()
	ev_w.keycode = KEY_W
	ev_w.physical_keycode = KEY_W
	ev_w.pressed = true
	Input.parse_input_event(ev_w)
	Input.flush_buffered_events()
	fp.move(dt, 0.0, 0.0)
	var speed_fresh: float = Vector2(fp.velocity.x, fp.velocity.z).length()
	fp.move(dt, 0.9, 0.8)
	var speed_tired_heavy: float = Vector2(fp.velocity.x, fp.velocity.z).length()
	var ev_w_up := InputEventKey.new()
	ev_w_up.keycode = KEY_W
	ev_w_up.physical_keycode = KEY_W
	ev_w_up.pressed = false
	Input.parse_input_event(ev_w_up)
	Input.flush_buffered_events()
	expect(speed_tired_heavy < speed_fresh * 0.7, "fatigue and heavy carry reduce movement speed naturally")
	expect(speed_tired_heavy > speed_fresh * 0.4, "movement resistance stays playable (not immobilized)")

	# 左右手の基準姿勢対称性（待機時）
	fp.update_hands(dt, false, false, 0.0, 0.55, 0.0, 1.0, Vector3.ZERO)
	expect(is_equal_approx(fp.left_hand.rotation.y, -fp.right_hand.rotation.y), "left and right hand baseline yaw are symmetric")
	expect(is_equal_approx((fp.left_hand.get_node("Finger0") as Node3D).rotation.x, (fp.right_hand.get_node("Finger0") as Node3D).rotation.x), "left and right finger baseline pitch are symmetric")

	fp.queue_free()
	print("Liora physics and body feel tests ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
