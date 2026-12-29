extends RefCounted
## 生得的な先天差。通常はランダム決定、検証時のみ開発者設定（CLI引数またはJSON）で上書き可能。
## 通常プレイ中の画面には一切の数値を出さない。
class_name CharacterTraits

var capacity := 5.0
var reserve := 5.0
var output_cap: float = 1.6      # 瞬間最大出力
var focus_precision: float = 0.72 # 集中精度（手元のブレの少なさ・最小絞り）
var stamina: float = 10.0        # 連続操作の持久力
var mana_recovery: float = 1.6   # 回復速度
var body_force: float = 1.0      # 持ち上げ・押し出しの筋力

# 動的状態（永続しない）
var fatigue: float = 0.0         # 0..stamina

func randomize_innate(rng: RandomNumberGenerator = null) -> void:
	var r := rng if rng != null else RandomNumberGenerator.new()
	if rng == null:
		r.randomize()
	# 現実の個人差を模した裾の広い分布（均等・帳尻合わせなし）
	capacity = clampf(_bell(r,5,1),3,8)
	reserve = capacity
	output_cap = clampf(_bell(r, 1.8, 0.72), 0.55, 4.2)
	focus_precision = clampf(_bell(r, 0.68, 0.18), 0.25, 1.0)
	stamina = clampf(_bell(r, 9.5, 3.2), 3.0, 20.0)
	mana_recovery = clampf(_bell(r, 1.6, 0.55), 0.45, 3.8)
	body_force = clampf(_bell(r, 1.0, 0.26), 0.45, 1.95)
	fatigue = 0.0

static func _bell(r: RandomNumberGenerator, mean: float, sd: float) -> float:
	# Box-Muller 近似
	var u1 := maxf(0.0001, r.randf())
	var u2 := r.randf()
	var z := sqrt(-2.0 * log(u1)) * cos(TAU * u2)
	return mean + z * sd

func effective_output(requested_ratio: float) -> float:
	var reserve := clampf(1.0 - fatigue / maxf(1.0, stamina), 0.22, 1.0)
	return output_cap * clampf(requested_ratio, 0.08, 1.0) * reserve

func exert(power: float, dt: float) -> void:
	fatigue = clampf(fatigue + power * dt * 0.55, 0.0, stamina)

func recover(dt: float) -> void:
	fatigue = maxf(0.0, fatigue - mana_recovery * dt)

func apply_dev_override(d: Dictionary) -> void:
	if d.has("output_cap"):
		output_cap = float(d.output_cap)
	if d.has("focus_precision"):
		focus_precision = clampf(float(d.focus_precision), 0.1, 1.0)
	if d.has("stamina"):
		stamina = maxf(1.0, float(d.stamina))
	if d.has("mana_recovery"):
		mana_recovery = maxf(0.1, float(d.mana_recovery))
	if d.has("body_force"):
		body_force = maxf(0.1, float(d.body_force))

func to_dict() -> Dictionary:
	return {
		"output_cap": output_cap,
		"capacity": capacity, "reserve": reserve,
		"focus_precision": focus_precision,
		"stamina": stamina,
		"mana_recovery": mana_recovery,
		"body_force": body_force,
	}

static func from_dict(d: Dictionary) -> CharacterTraits:
	var t := CharacterTraits.new()
	t.output_cap = float(d.get("output_cap", 1.6))
	t.focus_precision = clampf(float(d.get("focus_precision", 0.72)), 0.1, 1.0)
	t.stamina = maxf(1.0, float(d.get("stamina", 10.0)))
	t.mana_recovery = maxf(0.1, float(d.get("mana_recovery", 1.6)))
	t.body_force = maxf(0.1, float(d.get("body_force", 1.0)))
	t.capacity = maxf(1,d.get("capacity",5.0))
	t.reserve = clampf(d.get("reserve",t.capacity),0,t.capacity)
	return t
