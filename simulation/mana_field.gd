extends RefCounted
## 統一された魔力・物理干渉法則。
## 直接操作（手からの照射）と、自由描画した魔法陣／回路からの放出の両方が
## 完全に同一の apply_mana() を呼び出す。素材名(label)は一切参照しない。
class_name ManaField

## 1ステップ分の魔力干渉を body に適用する。
## direction: ワールド空間の単位方向ベクトル
## power:     注入エネルギー強度（>0）
## focus:     集中度（0.25=広域 〜 1.0=一点集中）
## contact_offset: body中心からの相対接触点
## dt:        ステップ時間（秒）
## 戻り値: 破断が発生した場合は破片生成リクエスト辞書、なければ {}
static func apply_mana(
	body: PhysicsBody,
	direction: Vector3,
	power: float,
	focus: float,
	contact_offset: Vector3,
	dt: float
) -> Dictionary:
	if body == null or power <= 0.0 or dt <= 0.0:
		return {}
	var dir := direction.normalized() if direction.length_squared() > 0.0001 else Vector3.FORWARD
	var f := clampf(focus, 0.25, 1.0)
	var m := body.mat
	body.last_force_dir = dir

	# 1. 伝導・蓄積・抵抗発熱（集中度が高いほど局所エネルギー密度が高い）
	var density_factor := 0.55 + 0.95 * f
	var energy := power * dt
	var intake := energy * m.mana_cond * density_factor
	var resistive_loss := energy * (m.mana_loss * density_factor + 0.14 * (1.0 - m.mana_cond))

	var raw_mana := body.mana_stored + intake * 0.72
	var overflow := maxf(0.0, raw_mana - m.mana_cap)
	body.mana_stored = clampf(raw_mana, 0.0, m.mana_cap)
	body.mana_flux_recent = maxf(body.mana_flux_recent, power * m.mana_cond)

	# 抵抗熱 + 過飽和漏れによる熱化（緩やかで観察しやすい上昇カーブ）
	var heat_joules := (resistive_loss + overflow * 0.85) * 32.0
	var heat_cap := maxf(0.15, m.specific_heat * body.mass())
	body.temp_c = minf(1600.0, body.temp_c + heat_joules / heat_cap)

	# 2. 光学変換・蓄光（透明度の高い物質ほど魔力を光として保持）
	var light_gain := intake * m.optical_trans * (0.65 + 0.55 * f)
	body.light_stored = clampf(body.light_stored + light_gain, 0.0, 2.5)

	# 3. 力・モーメントによる移動と曲げ変形（向き・接触位置・集中度に依存）
	var force_mag := power * (0.35 + 1.05 * f) * 5.2
	var force := dir * force_mag
	body.velocity += (force / body.mass()) * dt

	# 接触点が中心からズレているほどトルク・曲げ応力が大きくなる
	var lever := contact_offset
	if lever.length_squared() < 0.002:
		# 中央を当てた場合も、向きが長軸に直交していればわずかにたわむ
		lever = Vector3(m.size.x * 0.25, 0.0, 0.0)
	var torque_vec := lever.cross(dir) * force_mag
	var eff_mod := maxf(0.4, m.effective_modulus(body.temp_c))
	var bend_delta := Vector2(torque_vec.z, torque_vec.x) / eff_mod * (dt * 12.0)
	# わずかな純圧縮・直交押しでも曲げが発生する
	var ortho := Vector2(dir.y, dir.z) * (force_mag / eff_mod) * (dt * 1.1)
	body.elastic_bend += bend_delta + ortho
	var strain := body.elastic_bend.length()
	body.stress_recent = maxf(body.stress_recent, strain)

	# 弾性限界を超えると永久変形（塑性）として残り続ける
	if strain > m.yield_strain:
		var excess := strain - m.yield_strain
		var bend_dir := body.elastic_bend.normalized()
		var transfer := minf(excess * 0.85, strain)
		body.plastic_bend += bend_dir * transfer
		body.elastic_bend -= bend_dir * (transfer * 0.55)
		body.plastic_bend = body.plastic_bend.limit_length(1.15)
		# 塑性加工による内部発熱
		body.temp_c = minf(1600.0, body.temp_c + transfer * 18.0 / heat_cap)

	# 破断限界を超え、まだ割れていなければ2つに割れる（不可逆）
	var total_strain := (body.elastic_bend + body.plastic_bend).length()
	if not body.fractured and (strain >= m.fracture_strain or total_strain >= m.fracture_strain):
		body.fractured = true
		body.elastic_bend *= 0.25
		body.plastic_bend *= 0.5
		return {
			"type": "fracture",
			"impulse": dir * (0.8 + 0.3 * power),
			"torque_axis": torque_vec.normalized() if torque_vec.length_squared() > 0.001 else Vector3.UP,
		}

	# 角運動量（押し方によって転がる・回る）
	body.angular_vel += (torque_vec / maxf(0.1, body.mass())) * dt * 2.2
	return {}
