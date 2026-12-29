extends SceneTree
## Issue #11：蓄魔力物体同士の接触伝導・保存則・平衡クランプ・順序非依存性・蓄魔力持ち運び負荷の検証。

var failed := false

func expect(ok: bool, msg: String) -> void:
	if not ok:
		push_error("FAILED: " + msg)
		failed = true

func _make_mat(cond: float, cap: float, loss: float, opt: float) -> MaterialDef:
	var m := MaterialDef.new()
	m.density = 2.0
	m.size = Vector3(0.4, 0.4, 0.4)
	m.mana_cond = cond
	m.mana_cap = cap
	m.mana_loss = loss
	m.mana_decay = 0.0
	m.ambient_cooling = 0.0
	m.thermal_cond = 0.0
	m.optical_trans = opt
	return m

func _initialize() -> void:
	call_deferred("run_tests")

func run_tests() -> void:
	var dt := 0.05

	# 1. 電位差による接触伝導・平衡クランプ・エネルギー損失の熱変換
	var w := MeadowWorld.new()
	w.wind_strength = 0.0
	var ma := _make_mat(0.9, 2.0, 0.4, 0.1)
	var mb := _make_mat(0.9, 2.0, 0.4, 0.1)
	var ba := w.spawn_body(ma, Vector3(0.0, 10.0, 0.0))
	var bb := w.spawn_body(mb, Vector3(0.1, 10.0, 0.0))
	ba.mana_stored = 1.8
	bb.mana_stored = 0.0
	var sum_before: float = ba.mana_stored + bb.mana_stored
	w.step(dt)
	expect(bb.mana_stored > 0.05 and ba.mana_stored < 1.8, "mana conducts from higher potential to lower potential body")
	expect(ba.mana_stored / ma.mana_cap >= bb.mana_stored / mb.mana_cap - 0.0001, "conduction never overshoots potential equilibrium")
	expect(ba.mana_stored + bb.mana_stored < sum_before, "resistive loss reduces total stored mana")
	expect(ba.temp_c > PhysicsBody.AMBIENT_TEMP and bb.temp_c > PhysicsBody.AMBIENT_TEMP, "resistive loss converts to heat on both bodies")

	# 2. 配列順非依存性（a, b を逆順に登録しても結果一致）
	var w_rev := MeadowWorld.new()
	w_rev.wind_strength = 0.0
	var bb2 := w_rev.spawn_body(mb, Vector3(0.1, 10.0, 0.0))
	var ba2 := w_rev.spawn_body(ma, Vector3(0.0, 10.0, 0.0))
	ba2.mana_stored = 1.8
	bb2.mana_stored = 0.0
	w_rev.step(dt)
	expect(absf(ba.mana_stored - ba2.mana_stored) < 0.0001 and absf(bb.mana_stored - bb2.mana_stored) < 0.0001, "contact mana conduction is order-independent")
	expect(absf(ba.temp_c - ba2.temp_c) < 0.001 and absf(bb.temp_c - bb2.temp_c) < 0.001, "contact resistive heating is order-independent")

	# 3. 絶縁体（mana_cond = 0）とは伝導しない
	var w_ins := MeadowWorld.new()
	w_ins.wind_strength = 0.0
	var m_ins := _make_mat(0.0, 2.0, 0.2, 0.0)
	var b_src := w_ins.spawn_body(ma, Vector3(0.0, 10.0, 0.0))
	var b_ins := w_ins.spawn_body(m_ins, Vector3(0.1, 10.0, 0.0))
	b_src.mana_stored = 1.5
	w_ins.step(dt)
	expect(is_equal_approx(b_src.mana_stored, 1.5) and is_equal_approx(b_ins.mana_stored, 0.0), "zero-conductivity insulator blocks contact mana flow")

	# 4. 蓄魔力物体の持ち運びは通常物体より身体疲労が大きい
	var w_dry := MeadowWorld.new()
	w_dry.traits.apply_dev_override({"body_force": 1.0, "stamina": 10.0})
	var b_dry := w_dry.spawn_body(ma, Vector3(0.0, 0.5, -2.5))
	var w_chg := MeadowWorld.new()
	w_chg.traits.apply_dev_override({"body_force": 1.0, "stamina": 10.0})
	var b_chg := w_chg.spawn_body(ma, Vector3(0.0, 0.5, -2.5))
	b_chg.mana_stored = 1.8
	var hold := Vector3(0.0, 1.4, -1.45)
	for _i in 20:
		w_dry.apply_carry_force(b_dry, hold, 1.0 / 60.0)
		w_chg.apply_carry_force(b_chg, hold, 1.0 / 60.0)
	expect(w_chg.traits.fatigue > w_dry.traits.fatigue, "carrying mana-saturated body builds more physical fatigue")

	print("Liora mana conduction tests ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
