extends RefCounted
## 左右の手それぞれに独立した緊張・微細震え・解放姿勢を加える表示部品。
## 毎フレーム呼び出し元が基準姿勢を設定した後に apply() を呼ぶ前提。
## 視点・入力・本体状態・発光表現には一切触れない。
class_name HandFeedback

var _phase := 0.0
var _tension := 0.0
var _release := 0.0
var _prev_release := 0.0
var _snap := 0.0

func reset() -> void:
	_phase = 0.0
	_tension = 0.0
	_release = 0.0
	_prev_release = 0.0
	_snap = 0.0

func get_tension() -> float:
	return _tension

func get_release() -> float:
	return _release

func apply(hand: Node3D, side: int, load_ratio: float, release_ratio: float, dt: float) -> void:
	if hand == null:
		return

	var s := -1.0 if side < 0 else 1.0
	var load_v := 0.0 if is_nan(load_ratio) else clampf(load_ratio, 0.0, 1.0)
	var rel_v := 0.0 if is_nan(release_ratio) else clampf(release_ratio, 0.0, 1.0)
	var step := 0.0 if is_nan(dt) else clampf(dt, 0.0, 0.25)

	# 放出が入ると緊張は素早く解け、負荷のみなら緊張が立ち上がる
	var target_tension := load_v * (1.0 - rel_v * 0.85)
	var tension_rate := 9.0 if target_tension > _tension else (11.5 if rel_v > 0.05 else 6.5)
	var rel_rate := 18.0 if rel_v > _release else 8.5

	if step > 0.0:
		_tension = lerpf(_tension, target_tension, 1.0 - exp(-step * tension_rate))
		_release = lerpf(_release, rel_v, 1.0 - exp(-step * rel_rate))
		var rel_delta := maxf(0.0, rel_v - _prev_release)
		_snap = clampf(_snap + rel_delta * 0.85, 0.0, 1.0) * exp(-step * 12.0)
		_prev_release = rel_v
		if _tension > 0.001 or _release > 0.001:
			var freq := 24.0 + _tension * 18.0 + (1.7 if side < 0 else 0.0)
			_phase = fmod(_phase + step * freq, TAU * 64.0)
	else:
		_prev_release = rel_v

	# 待機時の微小残差を切り捨てて完全静止を保つ
	if load_v <= 0.0001 and rel_v <= 0.0001 and _tension < 0.0005 and _release < 0.0005 and _snap < 0.0005:
		_tension = 0.0
		_release = 0.0
		_snap = 0.0
		return

	# 高負荷ほど強まり、放出で収まる微細震え
	var shake_amp := pow(_tension, 1.6) * 0.011 * (1.0 - _release * 0.7)
	var tx := (sin(_phase) + 0.35 * sin(_phase * 2.13 + s)) * shake_amp
	var ty := (cos(_phase * 0.89 + s * 0.7) + 0.30 * cos(_phase * 1.91)) * shake_amp
	var tz := sin(_phase * 1.37 - s * 0.5) * shake_amp * 0.45

	# 緊張：内側・手前へ引き締める / 解放：前へ押し出し外へ開く
	var pos_offset := Vector3(
		-s * _tension * 0.024 + s * (_release * 0.016 + _snap * 0.008) + tx,
		_tension * 0.020 + _release * 0.018 - _snap * 0.006 + ty,
		_tension * 0.026 - (_release * 0.052 + _snap * 0.018) + tz
	)
	var rot_offset := Vector3(
		-_tension * 0.14 + _release * 0.18 + _snap * 0.08 + ty * 1.8,
		-s * _tension * 0.09 + s * _release * 0.07,
		s * _tension * 0.16 - s * _release * 0.14 + tx * 2.4
	)

	hand.position += pos_offset
	hand.rotation += rot_offset

	# 指ノード（Finger0〜Finger3）があれば握り込み（緊張）と開き（解放）を反映
	for i in 4:
		var finger := hand.get_node_or_null("Finger%d" % i) as Node3D
		if finger == null:
			continue
		var spread_sign := 1.5 - float(i)
		var finger_shake := sin(_phase * 1.25 + float(i) * 0.9) * shake_amp * 3.0
		finger.rotation.x += _tension * 0.28 - _release * 0.22 - _snap * 0.08 + finger_shake
		finger.rotation.y += spread_sign * (-_tension * 0.05 + _release * 0.11 + _snap * 0.04)
